package vn.dnt.karaoke.karaoke_pro_dnt

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobParameters
import android.app.job.JobService
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors

class KaraokeUpdateJobService : JobService() {

    companion object {
        const val JOB_ID = 9053
        private const val REPO = "ngoctusl/Karaoke-Pro-DNT"
        private const val FLUTTER_PREFS = "FlutterSharedPreferences"
        private const val KEY_AUTO_DL = "flutter.auto_download_update"
        private const val KEY_ETAG = "flutter.upd_github_etag"
        private const val KEY_CACHED_JSON = "flutter.upd_github_json"
        private const val KEY_READY_VER = "flutter.upd_ready_version"
        private const val KEY_READY_NOTES = "flutter.upd_ready_notes"
        private const val KEY_READY_APK = "flutter.upd_ready_apk_path"
        private const val KEY_READY_URL = "flutter.upd_ready_url"
        private const val KEY_READY_SIZE = "flutter.upd_ready_size"
        private const val KEY_READY_SHA = "flutter.upd_ready_sha256"
        private const val READY_CHANNEL_ID = "karaoke_update_ready"
        private const val READY_NOTIF_ID = 9003
    }

    private val bgExecutor = Executors.newSingleThreadExecutor()
    @Volatile
    private var cancelled = false

    private data class ReleaseMeta(
        val tagName: String,
        val cleanVersion: String,
        val apkUrl: String,
        val size: Long,
        val sha256: String,
        val notes: String
    )

    override fun onStartJob(params: JobParameters?): Boolean {
        cancelled = false
        bgExecutor.execute {
            try {
                runCheckAndDownload()
            } catch (_: Throwable) {
            } finally {
                try {
                    jobFinished(params, false)
                } catch (_: Throwable) {}
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        cancelled = true
        return false
    }

    private fun runCheckAndDownload() {
        val prefs = applicationContext.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
        if (!prefs.getBoolean(KEY_AUTO_DL, true)) return

        val meta = fetchLatestRelease(prefs) ?: return
        if (!isNewerThanInstalled(meta.tagName)) return

        val updatesDir = File(applicationContext.filesDir, "updates")
        if (!updatesDir.exists()) updatesDir.mkdirs()
        val safeVer = meta.cleanVersion.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val targetFile = File(updatesDir, "Karaoke-Pro-DNT-$safeVer.apk")
        val partFile = File("${targetFile.absolutePath}.part")

        // Avoid conflict if foreground Flutter downloader is actively writing .part
        if (partFile.exists() && (System.currentTimeMillis() - partFile.lastModified()) < 60_000L) {
            return
        }

        if (targetFile.exists()) {
            val existingCheck = ApkIntegrityVerifier.verify(
                applicationContext, targetFile, meta.size, meta.sha256
            )
            if (existingCheck.ok) {
                saveReadyState(prefs, meta, targetFile.absolutePath, existingCheck.sha256, existingCheck.size)
                return
            } else {
                try { targetFile.delete() } catch (_: Exception) {}
            }
        }

        val ok = downloadVerifiedApk(meta, partFile, targetFile)
        if (ok && !cancelled) {
            cleanupOldApks(updatesDir, targetFile.absolutePath)
            val finalCheck = ApkIntegrityVerifier.verify(
                applicationContext, targetFile, meta.size, meta.sha256
            )
            if (finalCheck.ok) {
                saveReadyState(prefs, meta, targetFile.absolutePath, finalCheck.sha256, finalCheck.size)
                showReadyNotification(meta.cleanVersion, targetFile.absolutePath)
            } else {
                try { targetFile.delete() } catch (_: Exception) {}
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun isNewerThanInstalled(remoteTag: String): Boolean {
        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            applicationContext.packageManager.getPackageInfo(
                applicationContext.packageName,
                PackageManager.PackageInfoFlags.of(0)
            )
        } else {
            applicationContext.packageManager.getPackageInfo(applicationContext.packageName, 0)
        }
        val localVer = parseSemver(pkgInfo.versionName ?: "0.0.0")
        val remoteVer = parseSemver(remoteTag)
        for (i in 0..2) {
            if (remoteVer[i] > localVer[i]) return true
            if (remoteVer[i] < localVer[i]) return false
        }
        return false
    }

    private fun parseSemver(raw: String): IntArray {
        var s = raw.trim().removePrefix("v").removePrefix("V")
        val dash = s.indexOf('-')
        if (dash >= 0) s = s.substring(0, dash)
        val plus = s.indexOf('+')
        if (plus >= 0) s = s.substring(0, plus)
        val parts = s.split(".")
        return IntArray(3) { i ->
            if (i < parts.size) parts[i].replace(Regex("[^0-9]"), "").toIntOrNull() ?: 0 else 0
        }
    }

    private fun fetchLatestRelease(prefs: android.content.SharedPreferences): ReleaseMeta? {
        var conn: HttpURLConnection? = null
        try {
            val savedEtag = prefs.getString(KEY_ETAG, null)
            val savedJson = prefs.getString(KEY_CACHED_JSON, null)
            conn = (URL("https://api.github.com/repos/$REPO/releases/latest").openConnection() as HttpURLConnection).apply {
                connectTimeout = 12_000
                readTimeout = 15_000
                setRequestProperty("Accept", "application/vnd.github+json")
                setRequestProperty("User-Agent", "KaraokeProDNT/JobService")
                if (!savedEtag.isNullOrBlank()) {
                    setRequestProperty("If-None-Match", savedEtag)
                }
            }
            val code = conn.responseCode
            if (code == 304 && !savedJson.isNullOrBlank()) {
                return parseReleaseJson(savedJson)
            }
            if (code == 200) {
                val body = conn.inputStream.bufferedReader().use { it.readText() }
                val etag = conn.getHeaderField("ETag")
                prefs.edit().apply {
                    if (!etag.isNullOrBlank()) putString(KEY_ETAG, etag)
                    putString(KEY_CACHED_JSON, body)
                    apply()
                }
                return parseReleaseJson(body)
            }
            if (code == 403 || code == 429) {
                return fetchFallbackViaRedirect()
            }
            return null
        } catch (_: Exception) {
            return fetchFallbackViaRedirect()
        } finally {
            conn?.disconnect()
        }
    }

    private fun parseReleaseJson(jsonText: String): ReleaseMeta? {
        val obj = JSONObject(jsonText)
        val tagName = obj.optString("tag_name", "").trim()
        if (tagName.isEmpty()) return null
        val cleanVer = tagName.removePrefix("v").removePrefix("V").substringBefore("-")
        val notes = obj.optString("body", "")
        val assets = obj.optJSONArray("assets") ?: return null
        var picked: JSONObject? = null
        for (i in 0 until assets.length()) {
            val a = assets.getJSONObject(i)
            val name = a.optString("name", "").lowercase()
            if (!name.endsWith(".apk")) continue
            if (name.contains("arm64") || name.contains("universal")) {
                picked = a
                break
            }
            if (picked == null) picked = a
        }
        val asset = picked ?: return null
        val url = asset.optString("browser_download_url", "").trim()
        if (url.isEmpty()) return null
        val size = asset.optLong("size", 0L)
        val digest = asset.optString("digest", "").trim().lowercase().removePrefix("sha256:")
        val validSha = if (Regex("^[0-9a-f]{64}$").matches(digest)) digest else ""
        return ReleaseMeta(tagName, cleanVer, url, size, validSha, notes)
    }

    private fun fetchFallbackViaRedirect(): ReleaseMeta? {
        var conn: HttpURLConnection? = null
        try {
            conn = (URL("https://github.com/$REPO/releases/latest").openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 12_000
                readTimeout = 12_000
                setRequestProperty("User-Agent", "Mozilla/5.0 (Android; KaraokeProDNT)")
            }
            val loc = conn.getHeaderField("Location") ?: return null
            val match = Regex("/releases/tag/([^/?#]+)").find(loc) ?: return null
            val tag = match.groupValues[1]
            val cleanVer = tag.removePrefix("v").removePrefix("V").substringBefore("-")
            val apkUrl = "https://github.com/$REPO/releases/download/$tag/Karaoke-Pro-DNT-v$cleanVer-universal.apk"
            val size = headContentLength(apkUrl)
            return ReleaseMeta(tag, cleanVer, apkUrl, size, "", "Bản cập nhật mới v$cleanVer đã sẵn sàng cài đặt.")
        } catch (_: Exception) {
            return null
        } finally {
            conn?.disconnect()
        }
    }

    private fun headContentLength(url: String): Long {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "HEAD"
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("User-Agent", "KaraokeProDNT/JobService")
            }
            if (conn.responseCode in 200..299) conn.contentLengthLong.coerceAtLeast(0L) else 0L
        } catch (_: Exception) {
            0L
        } finally {
            conn?.disconnect()
        }
    }

    private fun looksLikeErrorPrefix(buf: ByteArray, len: Int): Boolean {
        if (len < 4) return false
        val s = String(buf, 0, minOf(len, 16), Charsets.UTF_8).trimStart().lowercase()
        return s.startsWith("<!doc") || s.startsWith("<html") || s.startsWith("<?xml") || s.startsWith("{\"")
    }

    private fun hasZipMagic(buf: ByteArray, len: Int): Boolean {
        return len >= 4 &&
            buf[0] == 0x50.toByte() &&
            buf[1] == 0x4B.toByte() &&
            buf[2] == 0x03.toByte() &&
            buf[3] == 0x04.toByte()
    }

    private fun downloadVerifiedApk(meta: ReleaseMeta, partFile: File, targetFile: File): Boolean {
        for (attempt in 1..3) {
            if (cancelled) return false
            var conn: HttpURLConnection? = null
            try {
                var existing = if (partFile.exists()) partFile.length() else 0L
                if (meta.size > 0L && existing >= meta.size) {
                    partFile.delete()
                    existing = 0L
                }
                conn = (URL(meta.apkUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 15_000
                    readTimeout = 25_000
                    setRequestProperty("User-Agent", "KaraokeProDNT/JobService")
                    if (existing > 0L) setRequestProperty("Range", "bytes=$existing-")
                }
                val code = conn.responseCode
                if (code == 416) {
                    partFile.delete()
                    throw IllegalStateException("HTTP 416")
                }
                if (code != 200 && code != 206) {
                    partFile.delete()
                    throw IllegalStateException("HTTP $code")
                }
                val ctype = (conn.contentType ?: "").lowercase()
                if (ctype.startsWith("text/") || ctype.contains("application/json")) {
                    partFile.delete()
                    throw IllegalStateException("Invalid Content-Type: $ctype")
                }
                val isPartial = (code == 206 && existing > 0L)
                if (!isPartial && existing > 0L) {
                    partFile.delete()
                    existing = 0L
                }
                val respLen = conn.contentLengthLong
                if (meta.size > 0L && respLen > 0L && (existing + respLen) != meta.size) {
                    partFile.delete()
                    throw IllegalStateException("Size mismatch in header")
                }

                val md = MessageDigest.getInstance("SHA-256")
                if (isPartial) {
                    partFile.inputStream().use { ins ->
                        val b = ByteArray(64 * 1024)
                        var checked = false
                        while (true) {
                            val r = ins.read(b)
                            if (r <= 0) break
                            if (!checked) {
                                if (!hasZipMagic(b, r) || looksLikeErrorPrefix(b, r)) {
                                    throw IllegalStateException("Corrupt partial header")
                                }
                                checked = true
                            }
                            md.update(b, 0, r)
                        }
                    }
                }

                var received = existing
                var checkedFirst = isPartial
                FileOutputStream(partFile, isPartial).use { fos ->
                    conn.inputStream.use { ins ->
                        val buf = ByteArray(64 * 1024)
                        while (!cancelled) {
                            val r = ins.read(buf)
                            if (r <= 0) break
                            if (!checkedFirst) {
                                if (looksLikeErrorPrefix(buf, r) || !hasZipMagic(buf, r)) {
                                    throw IllegalStateException("Invalid APK magic bytes")
                                }
                                checkedFirst = true
                            }
                            received += r
                            if (meta.size > 0L && received > meta.size) {
                                throw IllegalStateException("Stream exceeded expected size")
                            }
                            fos.write(buf, 0, r)
                            md.update(buf, 0, r)
                        }
                    }
                    fos.flush()
                }
                if (cancelled) return false

                val computedSha = md.digest().joinToString("") { "%02x".format(it) }
                if (meta.sha256.isNotEmpty() && computedSha != meta.sha256) {
                    partFile.delete()
                    throw IllegalStateException("SHA-256 mismatch")
                }

                val verify = ApkIntegrityVerifier.verify(applicationContext, partFile, meta.size, meta.sha256)
                if (!verify.ok) {
                    partFile.delete()
                    throw IllegalStateException(verify.reason)
                }

                if (targetFile.exists()) targetFile.delete()
                if (!partFile.renameTo(targetFile)) {
                    partFile.copyTo(targetFile, overwrite = true)
                    partFile.delete()
                }
                return true
            } catch (_: Exception) {
                try { partFile.delete() } catch (_: Exception) {}
                if (attempt < 3 && !cancelled) {
                    try { Thread.sleep(if (attempt == 1) 1500L else 3000L) } catch (_: Exception) {}
                }
            } finally {
                conn?.disconnect()
            }
        }
        return false
    }

    private fun cleanupOldApks(dir: File, keepPath: String) {
        dir.listFiles()?.forEach { f ->
            if (f.isFile && f.absolutePath != keepPath && (f.name.endsWith(".apk") || f.name.endsWith(".apk.part"))) {
                try { f.delete() } catch (_: Exception) {}
            }
        }
    }

    private fun saveReadyState(
        prefs: android.content.SharedPreferences,
        meta: ReleaseMeta,
        apkPath: String,
        sha256: String,
        size: Long
    ) {
        prefs.edit()
            .putString(KEY_READY_VER, meta.cleanVersion)
            .putString(KEY_READY_NOTES, meta.notes)
            .putString(KEY_READY_APK, apkPath)
            .putString(KEY_READY_URL, meta.apkUrl)
            .putLong(KEY_READY_SIZE, size)
            .putString(KEY_READY_SHA, sha256)
            .apply()
    }

    private fun showReadyNotification(version: String, apkPath: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(applicationContext, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val manager = applicationContext.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val ch = NotificationChannel(
                READY_CHANNEL_ID,
                "Cập nhật ứng dụng",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Thông báo khi bản cập nhật mới đã tải xong và sẵn sàng cài đặt"
            }
            manager.createNotificationChannel(ch)
        }
        val intent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(MainActivity.EXTRA_INSTALL_APK_PATH, apkPath)
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(applicationContext, READY_NOTIF_ID, intent, piFlags)
        val notif = NotificationCompat.Builder(applicationContext, READY_CHANNEL_ID)
            .setSmallIcon(applicationContext.applicationInfo.icon)
            .setContentTitle("Đã tải xong bản cập nhật v$version")
            .setContentText("Chạm để cài đặt ngay")
            .setStyle(NotificationCompat.BigTextStyle().bigText("Đã tải xong bản cập nhật v$version — Chạm để cài đặt ngay"))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        manager.notify(READY_NOTIF_ID, notif)
    }
}
