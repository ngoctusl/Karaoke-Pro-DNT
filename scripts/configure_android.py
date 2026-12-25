import shutil
#!/usr/bin/env python3
"""
Configure Android platform files after `flutter create --platforms=android`.
- Patches AndroidManifest.xml with Bluetooth, Notification, Internet, Install Packages permissions, FileProvider & App label
- Creates res/xml/file_paths.xml for APK FileProvider installation
- Configures permanent 25-year release signing keystore (keystore/karaoke_pro_dnt_release.jks) and minSdk >= 23
- Disables lintVitalAnalyzeRelease across root subprojects (fixes :google_sign_in_android:lintVitalAnalyzeRelease AGP crash) and sets app lint checkReleaseBuilds=false
- Increases Gradle JVM heap in android/gradle.properties
- Writes native Kotlin MainActivity.kt with MethodChannel for Bluetooth ESC/POS printing, Android Notifications & in-app APK install
"""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ANDROID_DIR = ROOT / "android"
MANIFEST_PATH = ANDROID_DIR / "app" / "src" / "main" / "AndroidManifest.xml"
RES_XML_DIR = ANDROID_DIR / "app" / "src" / "main" / "res" / "xml"
GRADLE_GROOVY = ANDROID_DIR / "app" / "build.gradle"
GRADLE_KTS = ANDROID_DIR / "app" / "build.gradle.kts"
ROOT_GRADLE_GROOVY = ANDROID_DIR / "build.gradle"
ROOT_GRADLE_KTS = ANDROID_DIR / "build.gradle.kts"
GRADLE_PROPERTIES = ANDROID_DIR / "gradle.properties"

PERMISSIONS_BLOCK = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
"""

FILE_PROVIDER_BLOCK = """        <provider
            android:name="androidx.core.content.FileProvider"
            android:authorities="${applicationId}.fileprovider"
            android:exported="false"
            android:grantUriPermissions="true">
            <meta-data
                android:name="android.support.FILE_PROVIDER_PATHS"
                android:resource="@xml/file_paths" />
        </provider>
        <service
            android:name=".KaraokeUpdateJobService"
            android:permission="android.permission.BIND_JOB_SERVICE"
            android:exported="false" />
"""

BANK_QUERIES_ENTRIES = """        <package android:name="com.mbmobile" />
        <package android:name="com.VCB" />
        <package android:name="vn.com.techcombank.bb.app" />
        <package android:name="com.vnpay.bidv" />
        <package android:name="com.vietinbank.ipay" />
        <package android:name="com.vnpay.Agribank3g" />
        <package android:name="mobile.acb.com.vn" />
        <package android:name="com.tpb.mb.gprsandroid" />
        <package android:name="com.vnpay.vpbankonline" />
        <package android:name="src.com.sacombank" />
        <package android:name="com.sacombank.ewallet" />
        <package android:name="com.vib.myvib2" />
        <package android:name="com.vnpay.hdbank" />
        <package android:name="vn.shb.mbanking" />
        <package android:name="vn.com.ocb.awe" />
        <package android:name="vn.com.msb.smartBanking" />
        <package android:name="vn.com.seabank.mb1" />
        <package android:name="com.lpb.lienviet24h" />
        <package android:name="com.vnpay.eximbank" />
        <package android:name="xyz.be.cake" />
        <package android:name="io.lifestyle.plus" />
        <package android:name="com.mservice.momotransfer" />
        <package android:name="vn.com.vng.zalopay" />
        <package android:name="com.bplus.vtpay" />
        <package android:name="com.vnptit.vnptpay" />
        <package android:name="com.beeasy.toppay" />
"""

FILE_PATHS_XML = """<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <cache-path name="cache" path="." />
    <external-cache-path name="external_cache" path="." />
    <files-path name="files" path="." />
    <external-files-path name="external_files" path="." />
    <root-path name="root" path="." />
</paths>
"""

APK_INTEGRITY_VERIFIER_KT = r"""package vn.dnt.karaoke.karaoke_pro_dnt

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

data class ApkVerifyResult(
    val ok: Boolean,
    val reason: String,
    val sha256: String = "",
    val size: Long = 0L
)

object ApkIntegrityVerifier {
    const val MIN_VALID_APK_BYTES: Long = 5L * 1024L * 1024L

    @Suppress("DEPRECATION")
    fun verify(
        context: Context,
        file: File,
        expectedSize: Long = 0L,
        expectedSha256: String = ""
    ): ApkVerifyResult {
        try {
            if (!file.exists() || !file.isFile) {
                return ApkVerifyResult(false, "Tệp APK không tồn tại.")
            }
            val actualSize = file.length()
            if (actualSize < MIN_VALID_APK_BYTES) {
                return ApkVerifyResult(false, "Tệp APK quá nhỏ (< 5 MB).", size = actualSize)
            }
            if (expectedSize > 0L && actualSize != expectedSize) {
                return ApkVerifyResult(
                    false,
                    "Dung lượng APK không khớp ($actualSize / $expectedSize byte).",
                    size = actualSize
                )
            }

            // Streaming SHA-256 + PK\x03\x04 magic check
            val md = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { ins ->
                val buf = ByteArray(64 * 1024)
                var checkedMagic = false
                while (true) {
                    val read = ins.read(buf)
                    if (read <= 0) break
                    if (!checkedMagic) {
                        if (read < 4 ||
                            buf[0] != 0x50.toByte() ||
                            buf[1] != 0x4B.toByte() ||
                            buf[2] != 0x03.toByte() ||
                            buf[3] != 0x04.toByte()
                        ) {
                            return ApkVerifyResult(false, "Tệp không có chữ ký ZIP/APK hợp lệ.", size = actualSize)
                        }
                        checkedMagic = true
                    }
                    md.update(buf, 0, read)
                }
            }
            val actualSha = md.digest().joinToString("") { "%02x".format(it) }
            val cleanExpectedSha = expectedSha256.trim().lowercase().removePrefix("sha256:")
            if (cleanExpectedSha.length == 64 && actualSha != cleanExpectedSha) {
                return ApkVerifyResult(
                    false,
                    "Mã kiểm tra SHA-256 không khớp bản phát hành.",
                    sha256 = actualSha,
                    size = actualSize
                )
            }

            // ZipFile structure + AndroidManifest.xml check
            ZipFile(file).use { zip ->
                if (zip.getEntry("AndroidManifest.xml") == null) {
                    return ApkVerifyResult(
                        false,
                        "Gói APK thiếu AndroidManifest.xml.",
                        sha256 = actualSha,
                        size = actualSize
                    )
                }
            }

            // PackageManager archive info check
            val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.packageManager.getPackageArchiveInfo(
                    file.absolutePath,
                    PackageManager.PackageInfoFlags.of(0)
                )
            } else {
                context.packageManager.getPackageArchiveInfo(file.absolutePath, 0)
            }
            if (pkgInfo == null) {
                return ApkVerifyResult(
                    false,
                    "Android không đọc được thông tin gói cài đặt APK.",
                    sha256 = actualSha,
                    size = actualSize
                )
            }

            return ApkVerifyResult(true, "OK", sha256 = actualSha, size = actualSize)
        } catch (e: Exception) {
            return ApkVerifyResult(false, "Lỗi xác thực APK: ${e.message}")
        }
    }
}
"""

KARAOKE_UPDATE_JOB_SERVICE_KT = r"""package vn.dnt.karaoke.karaoke_pro_dnt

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
"""

MAIN_ACTIVITY_KT = r"""package vn.dnt.karaoke.karaoke_pro_dnt

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import android.app.job.JobInfo
import android.app.job.JobScheduler
import android.content.ComponentName
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class MainActivity : FlutterActivity() {
    companion object {
        const val EXTRA_INSTALL_APK_PATH = "extra_install_apk_path"
        private const val UPDATE_WORK_NAME = "karaoke_auto_update_worker"
        private const val PROGRESS_CHANNEL_ID = "karaoke_update_progress"
        private const val READY_CHANNEL_ID = "karaoke_update_ready"
        private const val PROGRESS_NOTIF_ID = 9002
        private const val READY_NOTIF_ID = 9003
    }

    private val CHANNEL = "vn.dnt.karaoke/native"
    private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val OVERTIME_CHANNEL_ID = "karaoke_overtime_alerts"
    private val executor = Executors.newSingleThreadExecutor()
    private val REQ_DEVICE_AUTH = 2027
    private var pendingAuthResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleInstallIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleInstallIntent(intent)
    }

    private fun handleInstallIntent(intent: Intent?) {
        val apkPath = intent?.getStringExtra(EXTRA_INSTALL_APK_PATH) ?: return
        intent.removeExtra(EXTRA_INSTALL_APK_PATH)
        if (apkPath.isBlank()) return
        executor.execute {
            val file = File(apkPath)
            val check = ApkIntegrityVerifier.verify(this, file)
            if (check.ok) {
                runOnUiThread {
                    launchApkInstallerDirect(file)
                }
            } else {
                try { file.delete() } catch (_: Exception) {}
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannels()

        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        setAutoUpdateWorkerEnabled(prefs.getBoolean("flutter.auto_download_update", true))

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestPermissions" -> {
                    requestRuntimePermissions()
                    result.success(true)
                }
                "getPairedBluetoothDevices" -> {
                    getPairedBluetoothDevices(result)
                }
                "openBluetoothSettings" -> {
                    openBluetoothSettings()
                    result.success(true)
                }
                "printBluetoothBytes" -> {
                    val address = call.argument<String>("address")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (address.isNullOrBlank() || bytes == null || bytes.isEmpty()) {
                        result.error("INVALID_ARGS", "Thiếu địa chỉ máy in hoặc dữ liệu in.", null)
                    } else {
                        printBluetoothBytes(address, bytes, result)
                    }
                }
                "showOvertimeNotification" -> {
                    val id = call.argument<Int>("id") ?: 1001
                    val title = call.argument<String>("title") ?: "Thông báo Karaoke Pro"
                    val body = call.argument<String>("body") ?: ""
                    showOvertimeNotification(id, title, body)
                    result.success(true)
                }
                "installApk" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Thiếu đường dẫn tệp APK.", null)
                    } else {
                        installApk(path, result)
                    }
                }
                "getFilesDirPath" -> {
                    result.success(filesDir.absolutePath)
                }
                "verifyApkIntegrity" -> {
                    val path = call.argument<String>("path") ?: ""
                    val expectedSize = (call.argument<Number>("expectedSize"))?.toLong() ?: 0L
                    val expectedSha256 = call.argument<String>("expectedSha256") ?: ""
                    executor.execute {
                        val res = ApkIntegrityVerifier.verify(this, File(path), expectedSize, expectedSha256)
                        runOnUiThread {
                            result.success(
                                mapOf(
                                    "ok" to res.ok,
                                    "reason" to res.reason,
                                    "sha256" to res.sha256,
                                    "size" to res.size
                                )
                            )
                        }
                    }
                }
                "showDownloadProgressNotification" -> {
                    val version = call.argument<String>("version") ?: ""
                    val progress = call.argument<Int>("progress") ?: 0
                    val indeterminate = call.argument<Boolean>("indeterminate") ?: false
                    showDownloadProgressNotification(version, progress, indeterminate)
                    result.success(true)
                }
                "cancelDownloadProgressNotification" -> {
                    cancelDownloadProgressNotification()
                    result.success(true)
                }
                "showUpdateReadyNotification" -> {
                    val version = call.argument<String>("version") ?: ""
                    val apkPath = call.argument<String>("apkPath") ?: ""
                    showUpdateReadyNotification(version, apkPath)
                    result.success(true)
                }
                "setAutoUpdateWorkerEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: true
                    setAutoUpdateWorkerEnabled(enabled)
                    result.success(true)
                }
                "saveImageToGallery" -> {
                    val fileName = call.argument<String>("fileName") ?: "qr_vietqr.png"
                    val bytes = call.argument<ByteArray>("bytes")
                    if (bytes == null || bytes.isEmpty()) {
                        result.error("INVALID_ARGS", "Dữ liệu ảnh trống.", null)
                    } else {
                        saveImageToGallery(fileName, bytes, result)
                    }
                }
                "openExternalUrl" -> {
                    val url = call.argument<String>("url")
                    if (url.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Thiếu liên kết cần mở.", null)
                    } else {
                        openExternalUrl(url, result)
                    }
                }
                "authenticateDeviceLock" -> {
                    val title = call.argument<String>("title") ?: "Xác thực Chủ sở hữu"
                    val description = call.argument<String>("description") ?: "Mở khóa màn hình để tiếp tục"
                    authenticateDeviceLock(title, description, result)
                }
                "getInstalledPackages" -> {
                    val pkgs = call.argument<List<String>>("packages") ?: emptyList()
                    result.success(getInstalledPackages(pkgs))
                }
                "launchPackage" -> {
                    val pkgs = call.argument<List<String>>("packages") ?: emptyList()
                    result.success(launchPackage(pkgs))
                }
                "verifyAppSignature" -> {
                    result.success(verifyAppSignature())
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun setAutoUpdateWorkerEnabled(enabled: Boolean) {
        try {
            val scheduler = getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
            if (enabled) {
                val existing = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    scheduler.getPendingJob(KaraokeUpdateJobService.JOB_ID)
                } else {
                    scheduler.allPendingJobs.firstOrNull { it.id == KaraokeUpdateJobService.JOB_ID }
                }
                if (existing == null) {
                    val info = JobInfo.Builder(
                        KaraokeUpdateJobService.JOB_ID,
                        ComponentName(this, KaraokeUpdateJobService::class.java)
                    )
                        .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                        .setPeriodic(TimeUnit.MINUTES.toMillis(15))
                        .build()
                    scheduler.schedule(info)
                }
            } else {
                scheduler.cancel(KaraokeUpdateJobService.JOB_ID)
            }
        } catch (_: Throwable) {}
    }

    private fun launchApkInstallerDirect(file: File): String {
        if (!file.exists()) return "FILE_NOT_FOUND"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            val permIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(permIntent)
            return "NEED_PERMISSION"
        }
        val apkUri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.fileprovider",
            file
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
        return "OK"
    }

    private fun installApk(filePath: String, result: MethodChannel.Result) {
        try {
            val file = File(filePath)
            val status = launchApkInstallerDirect(file)
            if (status == "FILE_NOT_FOUND") {
                result.error("FILE_NOT_FOUND", "Không tìm thấy tệp cài đặt APK.", null)
            } else {
                result.success(status)
            }
        } catch (e: Exception) {
            result.error("INSTALL_ERROR", "Không mở được trình cài đặt APK: ${e.message}", null)
        }
    }

    private fun requestRuntimePermissions() {
        val perms = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED) {
                perms.add(Manifest.permission.BLUETOOTH_CONNECT)
            }
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_SCAN) != PackageManager.PERMISSION_GRANTED) {
                perms.add(Manifest.permission.BLUETOOTH_SCAN)
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                perms.add(Manifest.permission.POST_NOTIFICATIONS)
            }
        }
        if (perms.isNotEmpty()) {
            ActivityCompat.requestPermissions(this, perms.toTypedArray(), 2026)
        }
    }

    private fun saveImageToGallery(fileName: String, bytes: ByteArray, result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Images.Media.DISPLAY_NAME, fileName)
                    put(MediaStore.Images.Media.MIME_TYPE, "image/png")
                    put(MediaStore.Images.Media.RELATIVE_PATH, Environment.DIRECTORY_PICTURES + "/KaraokeProDNT")
                    put(MediaStore.Images.Media.IS_PENDING, 1)
                }
                val resolver = contentResolver
                val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                    ?: throw IOException("Không tạo được mục ảnh trong thư viện.")
                resolver.openOutputStream(uri)?.use { out ->
                    out.write(bytes)
                } ?: throw IOException("Không mở được luồng ghi ảnh.")
                values.clear()
                values.put(MediaStore.Images.Media.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                result.success("Pictures/KaraokeProDNT/$fileName")
            } else {
                val dir = File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES), "KaraokeProDNT")
                if (!dir.exists()) dir.mkdirs()
                val outFile = File(dir, fileName)
                outFile.writeBytes(bytes)
                result.success(outFile.absolutePath)
            }
        } catch (e: Exception) {
            result.error("SAVE_ERROR", "Không lưu được ảnh QR: ${e.message}", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun authenticateDeviceLock(title: String, description: String, result: MethodChannel.Result) {
        try {
            val km = getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager
            if (km == null || !km.isDeviceSecure) {
                result.error("NO_SCREEN_LOCK", "Thiết bị chưa thiết lập khóa màn hình.", null)
                return
            }
            val intent = km.createConfirmDeviceCredentialIntent(title, description)
            if (intent == null) {
                result.error("NO_SCREEN_LOCK", "Không thể mở màn hình xác thực khóa thiết bị.", null)
                return
            }
            pendingAuthResult?.success(false)
            pendingAuthResult = result
            startActivityForResult(intent, REQ_DEVICE_AUTH)
        } catch (e: Exception) {
            pendingAuthResult = null
            result.error("AUTH_ERROR", "Lỗi xác thực khóa màn hình: ${e.message}", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_DEVICE_AUTH) {
            val res = pendingAuthResult
            pendingAuthResult = null
            res?.success(resultCode == Activity.RESULT_OK)
        }
    }

    @Suppress("DEPRECATION")
    private fun verifyAppSignature(): Boolean {
        try {
            if ((applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0) {
                return true
            }
            val expectedSha256 = "CAFD4EC59CD0D19E4D1E67DB39575DA29537E589CE6E8C2AD5C3EF8B48C3F534"
            val certs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                )
                val signingInfo = info.signingInfo ?: return false
                if (signingInfo.hasMultipleSigners()) {
                    signingInfo.apkContentsSigners
                } else {
                    signingInfo.signingCertificateHistory
                }
            } else {
                val info = packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES)
                info.signatures
            } ?: return false

            val md = MessageDigest.getInstance("SHA-256")
            for (cert in certs) {
                val digest = md.digest(cert.toByteArray())
                val hex = digest.joinToString("") { "%02X".format(it) }
                if (hex == expectedSha256) return true
            }
            return false
        } catch (_: Exception) {
            return false
        }
    }

    @Suppress("DEPRECATION")
    private fun getInstalledPackages(packages: List<String>): List<String> {
        val installed = mutableListOf<String>()
        for (pkg in packages) {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
                } else {
                    packageManager.getPackageInfo(pkg, 0)
                }
                installed.add(pkg)
            } catch (_: Exception) {
            }
        }
        return installed
    }

    private fun launchPackage(packages: List<String>): Boolean {
        for (pkg in packages) {
            try {
                val launchIntent = packageManager.getLaunchIntentForPackage(pkg)
                if (launchIntent != null) {
                    launchIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(launchIntent)
                    return true
                }
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun openExternalUrl(url: String, result: MethodChannel.Result) {
        try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (e: Exception) {
            result.error("OPEN_URL_ERROR", "Không mở được liên kết: ${e.message}", null)
        }
    }

    private fun openBluetoothSettings() {
        try {
            val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Exception) {}
    }

    private fun getBluetoothAdapter(): BluetoothAdapter? {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter
    }

    private fun getPairedBluetoothDevices(result: MethodChannel.Result) {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
            ) {
                requestRuntimePermissions()
                result.error("PERMISSION_DENIED", "Vui lòng cấp quyền Bluetooth cho ứng dụng rồi thử lại.", null)
                return
            }
            val adapter = getBluetoothAdapter()
            if (adapter == null) {
                result.error("NO_BLUETOOTH", "Thiết bị không hỗ trợ Bluetooth.", null)
                return
            }
            if (!adapter.isEnabled) {
                result.error("BLUETOOTH_OFF", "Bluetooth đang tắt. Vui lòng bật Bluetooth trước.", null)
                return
            }
            val devices = adapter.bondedDevices?.map { device ->
                mapOf(
                    "name" to (device.name ?: "Thiết bị không tên"),
                    "address" to (device.address ?: ""),
                    "majorClass" to (device.bluetoothClass?.majorDeviceClass ?: 0)
                )
            } ?: emptyList()
            result.success(devices)
        } catch (e: SecurityException) {
            result.error("SECURITY_ERROR", "Không có quyền truy cập Bluetooth: ${e.message}", null)
        } catch (e: Exception) {
            result.error("BT_ERROR", "Lỗi đọc danh sách Bluetooth: ${e.message}", null)
        }
    }

    private fun printBluetoothBytes(address: String, bytes: ByteArray, result: MethodChannel.Result) {
        executor.execute {
            var socket: BluetoothSocket? = null
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) != PackageManager.PERMISSION_GRANTED
                ) {
                    runOnUiThread {
                        result.error("PERMISSION_DENIED", "Chưa cấp quyền kết nối Bluetooth.", null)
                    }
                    return@execute
                }
                val adapter = getBluetoothAdapter()
                if (adapter == null || !adapter.isEnabled) {
                    runOnUiThread {
                        result.error("BLUETOOTH_OFF", "Bluetooth chưa được bật.", null)
                    }
                    return@execute
                }
                val device: BluetoothDevice = adapter.getRemoteDevice(address)
                try {
                    adapter.cancelDiscovery()
                } catch (_: Exception) {}

                socket = device.createRfcommSocketToServiceRecord(SPP_UUID)
                socket.connect()
                val out = socket.outputStream
                val chunkSize = 512
                var offset = 0
                while (offset < bytes.size) {
                    val len = minOf(chunkSize, bytes.size - offset)
                    out.write(bytes, offset, len)
                    out.flush()
                    offset += len
                    Thread.sleep(25)
                }
                Thread.sleep(250)
                runOnUiThread { result.success(true) }
            } catch (e: IOException) {
                runOnUiThread {
                    result.error("PRINT_IO_ERROR", "Không kết nối được máy in Bluetooth: ${e.message}", null)
                }
            } catch (e: Exception) {
                runOnUiThread {
                    result.error("PRINT_ERROR", "Lỗi in Bluetooth: ${e.message}", null)
                }
            } finally {
                try {
                    socket?.close()
                } catch (_: Exception) {}
            }
        }
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val overtimeCh = NotificationChannel(
                OVERTIME_CHANNEL_ID,
                "Thông báo Karaoke Pro",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Cảnh báo quá giờ phòng và nhân viên"
                enableVibration(true)
            }
            val progressCh = NotificationChannel(
                PROGRESS_CHANNEL_ID,
                "Tiến trình tải cập nhật",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "Hiển thị thanh tiến trình tải bản cập nhật ở nền (im lặng)"
                setShowBadge(false)
            }
            val readyCh = NotificationChannel(
                READY_CHANNEL_ID,
                "Cập nhật ứng dụng",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Thông báo khi bản cập nhật mới đã tải xong và sẵn sàng cài đặt"
            }
            manager.createNotificationChannel(overtimeCh)
            manager.createNotificationChannel(progressCh)
            manager.createNotificationChannel(readyCh)
        }
    }

    private fun canPostNotifications(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
    }

    private fun showOvertimeNotification(id: Int, title: String, body: String) {
        if (!canPostNotifications()) return
        val builder = NotificationCompat.Builder(this, OVERTIME_CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(id, builder.build())
    }

    private fun showDownloadProgressNotification(version: String, progress: Int, indeterminate: Boolean) {
        if (!canPostNotifications()) return
        val title = if (version.isNotBlank()) "Đang tải Karaoke Pro v$version" else "Đang tải bản cập nhật"
        val builder = NotificationCompat.Builder(this, PROGRESS_CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(title)
            .setContentText(if (indeterminate) "Đang kết nối máy chủ..." else "$progress%")
            .setProgress(100, progress.coerceIn(0, 100), indeterminate)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(PROGRESS_NOTIF_ID, builder.build())
    }

    private fun cancelDownloadProgressNotification() {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(PROGRESS_NOTIF_ID)
    }

    private fun showUpdateReadyNotification(version: String, apkPath: String) {
        if (!canPostNotifications()) return
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            putExtra(EXTRA_INSTALL_APK_PATH, apkPath)
        }
        val piFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }
        val pi = PendingIntent.getActivity(this, READY_NOTIF_ID, intent, piFlags)
        val builder = NotificationCompat.Builder(this, READY_CHANNEL_ID)
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle("Đã tải xong bản cập nhật v$version")
            .setContentText("Chạm để cài đặt ngay")
            .setStyle(NotificationCompat.BigTextStyle().bigText("Đã tải xong bản cập nhật v$version — Chạm để cài đặt ngay"))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setAutoCancel(true)
            .setContentIntent(pi)
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.notify(READY_NOTIF_ID, builder.build())
    }
}
"""

def write_file_paths():
    RES_XML_DIR.mkdir(parents=True, exist_ok=True)
    target = RES_XML_DIR / "file_paths.xml"
    target.write_text(FILE_PATHS_XML, encoding="utf-8")
    print(f"Wrote {target}")


def patch_manifest():
    if not MANIFEST_PATH.exists():
        print("AndroidManifest.xml not found!")
        return
    text = MANIFEST_PATH.read_text(encoding="utf-8")
    if "REQUEST_INSTALL_PACKAGES" not in text:
        text = text.replace("<application", PERMISSIONS_BLOCK + "    <application", 1)
    if "androidx.core.content.FileProvider" not in text:
        text = text.replace("</application>", FILE_PROVIDER_BLOCK + "    </application>", 1)
    if "com.mbmobile" not in text:
        if "</queries>" in text:
            text = text.replace("</queries>", BANK_QUERIES_ENTRIES + "    </queries>", 1)
        else:
            text = text.replace("</manifest>", "    <queries>\n" + BANK_QUERIES_ENTRIES + "    </queries>\n</manifest>", 1)
    text = re.sub(r'android:label="[^"]*"', 'android:label="Karaoke Pro - DNT"', text, count=1)
    if 'android:allowBackup=' in text:
        text = re.sub(r'android:allowBackup="[^"]*"', 'android:allowBackup="false"', text, count=1)
    else:
        text = text.replace("<application", '<application android:allowBackup="false"', 1)
    MANIFEST_PATH.write_text(text, encoding="utf-8")
    print("Patched AndroidManifest.xml")


def patch_root_gradle():
    """Disable lintVital tasks across all subprojects (prevents :google_sign_in_android:lintVitalAnalyzeRelease AGP crash)."""
    if ROOT_GRADLE_KTS.exists():
        text = ROOT_GRADLE_KTS.read_text(encoding="utf-8")
        if "lintVital" not in text:
            text += (
                "\nsubprojects {\n"
                "    tasks.matching { it.name.contains(\"lintVital\", ignoreCase = true) }.configureEach {\n"
                "        enabled = false\n"
                "    }\n"
                "}\n"
            )
            ROOT_GRADLE_KTS.write_text(text, encoding="utf-8")
            print("Patched root android/build.gradle.kts (disabled subproject lintVital)")

    if ROOT_GRADLE_GROOVY.exists():
        text = ROOT_GRADLE_GROOVY.read_text(encoding="utf-8")
        if "lintVital" not in text and "lintvital" not in text:
            text += (
                "\nsubprojects {\n"
                "    tasks.matching { it.name.toLowerCase().contains('lintvital') }.configureEach {\n"
                "        enabled = false\n"
                "    }\n"
                "}\n"
            )
            ROOT_GRADLE_GROOVY.write_text(text, encoding="utf-8")
            print("Patched root android/build.gradle (disabled subproject lintVital)")


def patch_gradle_properties():
    if not GRADLE_PROPERTIES.exists():
        return
    text = GRADLE_PROPERTIES.read_text(encoding="utf-8")
    if re.search(r"^org\.gradle\.jvmargs=", text, re.M):
        text = re.sub(
            r"^org\.gradle\.jvmargs=.*$",
            "org.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:ReservedCodeCacheSize=512m",
            text,
            flags=re.M,
        )
    else:
        text += "\norg.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=1G -XX:ReservedCodeCacheSize=512m\n"
    if "systemProp.org.gradle.internal.http.connectionTimeout" not in text:
        text += (
            "\nsystemProp.org.gradle.internal.http.connectionTimeout=60000\n"
            "systemProp.org.gradle.internal.http.socketTimeout=60000\n"
        )
    GRADLE_PROPERTIES.write_text(text, encoding="utf-8")
    print("Patched android/gradle.properties")


def patch_app_gradle():
    keystore_exists = (ROOT / "keystore" / "karaoke_pro_dnt_release.jks").exists()

    if GRADLE_KTS.exists():
        text = GRADLE_KTS.read_text(encoding="utf-8")
        text = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 23', text)
        if 'multiDexEnabled' not in text:
            text = re.sub(r'(minSdk[^\n]*\n)', r'\1        multiDexEnabled = true\n', text, count=1)
        if 'checkReleaseBuilds' not in text:
            lint_block = (
                "    lint {\n"
                "        checkReleaseBuilds = false\n"
                "        abortOnError = false\n"
                "    }\n\n"
                "    buildTypes {"
            )
            text = text.replace("    buildTypes {", lint_block, 1)
        if keystore_exists and 'karaoke_pro_dnt_release.jks' not in text:
            signing_block = """    signingConfigs {
        create("release") {
            storeFile = file("../../keystore/karaoke_pro_dnt_release.jks")
            storePassword = "KaraokeDnt2026!"
            keyAlias = "karaoke_dnt_key"
            keyPassword = "KaraokeDnt2026!"
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                'signingConfig = signingConfigs.getByName("debug")',
                'signingConfig = signingConfigs.getByName("release")',
            )
        GRADLE_KTS.write_text(text, encoding="utf-8")
        print("Patched android/app/build.gradle.kts")

    if GRADLE_GROOVY.exists():
        text = GRADLE_GROOVY.read_text(encoding="utf-8")
        text = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 23', text)
        text = re.sub(r'minSdk\s+flutter\.minSdkVersion', 'minSdk 23', text)
        if 'multiDexEnabled' not in text:
            text = re.sub(r'(minSdk[^\n]*\n)', r'\1        multiDexEnabled true\n', text, count=1)
        if 'checkReleaseBuilds' not in text:
            lint_block = (
                "    lint {\n"
                "        checkReleaseBuilds false\n"
                "        abortOnError false\n"
                "    }\n\n"
                "    buildTypes {"
            )
            text = text.replace("    buildTypes {", lint_block, 1)
        if keystore_exists and 'karaoke_pro_dnt_release.jks' not in text:
            signing_block = """    signingConfigs {
        release {
            storeFile file('../../keystore/karaoke_pro_dnt_release.jks')
            storePassword 'KaraokeDnt2026!'
            keyAlias 'karaoke_dnt_key'
            keyPassword 'KaraokeDnt2026!'
        }
    }

    buildTypes {"""
            text = text.replace("    buildTypes {", signing_block, 1)
            text = text.replace(
                "signingConfig signingConfigs.debug",
                "signingConfig signingConfigs.release",
            )
            text = text.replace(
                "signingConfig = signingConfigs.debug",
                "signingConfig = signingConfigs.release",
            )
        GRADLE_GROOVY.write_text(text, encoding="utf-8")
        print("Patched android/app/build.gradle")

def write_main_activity():
    kotlin_dir = ANDROID_DIR / "app" / "src" / "main" / "kotlin" / "vn" / "dnt" / "karaoke" / "karaoke_pro_dnt"
    kotlin_dir.mkdir(parents=True, exist_ok=True)
    for fname, content in [
        ("ApkIntegrityVerifier.kt", APK_INTEGRITY_VERIFIER_KT),
        ("KaraokeUpdateJobService.kt", KARAOKE_UPDATE_JOB_SERVICE_KT),
        ("MainActivity.kt", MAIN_ACTIVITY_KT),
    ]:
        target = kotlin_dir / fname
        target.write_text(content, encoding="utf-8")
        print(f"Wrote {target}")



def install_launcher_icons():
    src_root = ROOT / "assets" / "android_icons"
    if not src_root.exists():
        print("No assets/android_icons found, skipping icon copy.")
        return
    res_root = ANDROID_DIR / "app" / "src" / "main" / "res"
    for sub in sorted(src_root.iterdir()):
        if not sub.is_dir():
            continue
        dst_dir = res_root / sub.name
        dst_dir.mkdir(parents=True, exist_ok=True)
        for f in sorted(sub.iterdir()):
            if f.is_file():
                shutil.copyfile(f, dst_dir / f.name)

    # Adaptive icon XMLs for Android 8+ (rounded square, circle, squircle launchers)
    anydpi_dir = res_root / "mipmap-anydpi-v26"
    anydpi_dir.mkdir(parents=True, exist_ok=True)
    adaptive_xml = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
</adaptive-icon>
"""
    (anydpi_dir / "ic_launcher.xml").write_text(adaptive_xml, encoding="utf-8")
    (anydpi_dir / "ic_launcher_round.xml").write_text(adaptive_xml, encoding="utf-8")

    # Ensure AndroidManifest references roundIcon too
    if MANIFEST_PATH.exists():
        m = MANIFEST_PATH.read_text(encoding="utf-8")
        if 'android:roundIcon=' not in m and 'android:icon=' in m:
            m = m.replace(
                'android:icon="@mipmap/ic_launcher"',
                'android:icon="@mipmap/ic_launcher"\n        android:roundIcon="@mipmap/ic_launcher_round"',
                1,
            )
            MANIFEST_PATH.write_text(m, encoding="utf-8")
    print("Installed custom Karaoke Pro - DNT launcher icons (legacy + round + adaptive).")


if __name__ == "__main__":
    write_file_paths()
    patch_manifest()
    install_launcher_icons()
    patch_root_gradle()
    patch_gradle_properties()
    patch_app_gradle()
    write_main_activity()
    print("Android configuration complete.")
