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

MAIN_ACTIVITY_KT = r"""package vn.dnt.karaoke.karaoke_pro_dnt

import android.Manifest
import android.app.Activity
import android.app.DownloadManager
import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.ContentValues
import android.content.Context
import android.os.Environment
import android.provider.MediaStore
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import java.security.MessageDigest
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val CHANNEL = "vn.dnt.karaoke/native"
    private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    private val OVERTIME_CHANNEL_ID = "karaoke_overtime_alerts"
    private val executor = Executors.newSingleThreadExecutor()
    private val REQ_DEVICE_AUTH = 2027
    private var pendingAuthResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createNotificationChannel()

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
                "startBackgroundApkDownload" -> {
                    val url = call.argument<String>("url")
                    val fileName = call.argument<String>("fileName")
                    val version = call.argument<String>("version") ?: ""
                    if (url.isNullOrBlank() || fileName.isNullOrBlank()) {
                        result.error("INVALID_ARGS", "Thiếu đường dẫn tải hoặc tên tệp APK.", null)
                    } else {
                        startBackgroundApkDownload(url, fileName, version, result)
                    }
                }
                "getBackgroundApkDownloadStatus" -> {
                    val downloadId = (call.argument<Number>("downloadId"))?.toLong() ?: -1L
                    if (downloadId <= 0L) {
                        result.success(mapOf("status" to "NOT_FOUND"))
                    } else {
                        getBackgroundApkDownloadStatus(downloadId, result)
                    }
                }
                "cancelBackgroundApkDownload" -> {
                    val downloadId = (call.argument<Number>("downloadId"))?.toLong() ?: -1L
                    cancelBackgroundApkDownload(downloadId)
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

    private fun isValidLocalApk(file: File): Boolean {
        return try {
            if (!file.exists() || file.length() < 1024L * 1024L) return false
            file.inputStream().use { ins ->
                val header = ByteArray(4)
                val read = ins.read(header)
                read == 4 &&
                    header[0] == 0x50.toByte() &&
                    header[1] == 0x4B.toByte() &&
                    header[2] == 0x03.toByte() &&
                    header[3] == 0x04.toByte()
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun startBackgroundApkDownload(
        url: String,
        fileName: String,
        version: String,
        result: MethodChannel.Result
    ) {
        try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager
            if (dm == null) {
                result.error("NO_DM", "DownloadManager không khả dụng.", null)
                return
            }
            val downloadDir = getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)
            if (downloadDir == null) {
                result.error("NO_DIR", "Không truy cập được thư mục tải xuống.", null)
                return
            }
            if (!downloadDir.exists()) downloadDir.mkdirs()

            val targetFile = File(downloadDir, fileName)
            if (isValidLocalApk(targetFile)) {
                result.success(
                    mapOf(
                        "status" to "SUCCESSFUL",
                        "downloadId" to -1L,
                        "localPath" to targetFile.absolutePath
                    )
                )
                return
            }
            if (targetFile.exists()) {
                try { targetFile.delete() } catch (_: Exception) {}
            }

            val req = DownloadManager.Request(Uri.parse(url)).apply {
                setTitle(if (version.isNotBlank()) "Cập nhật Karaoke Pro v$version" else "Cập nhật Karaoke Pro")
                setDescription("Đang tải bản cập nhật trong nền...")
                setMimeType("application/vnd.android.package-archive")
                setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                setAllowedOverMetered(true)
                setAllowedOverRoaming(true)
                addRequestHeader("User-Agent", "KaraokeProDNT/$version")
                setDestinationInExternalFilesDir(this@MainActivity, Environment.DIRECTORY_DOWNLOADS, fileName)
            }
            val id = dm.enqueue(req)
            result.success(
                mapOf(
                    "status" to "RUNNING",
                    "downloadId" to id,
                    "localPath" to targetFile.absolutePath
                )
            )
        } catch (e: Exception) {
            result.error("DM_START_ERROR", "Không khởi chạy được tải nền: ${e.message}", null)
        }
    }

    private fun getBackgroundApkDownloadStatus(downloadId: Long, result: MethodChannel.Result) {
        try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager
            if (dm == null) {
                result.success(mapOf("status" to "NOT_FOUND"))
                return
            }
            val query = DownloadManager.Query().setFilterById(downloadId)
            dm.query(query)?.use { cursor ->
                if (!cursor.moveToFirst()) {
                    result.success(mapOf("status" to "NOT_FOUND"))
                    return
                }
                val statusInt = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                val downloaded = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                val total = cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                val reason = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
                val localUriIdx = cursor.getColumnIndex(DownloadManager.COLUMN_LOCAL_URI)
                val localUri = if (localUriIdx >= 0) cursor.getString(localUriIdx) else null
                val localPath = if (!localUri.isNullOrBlank()) {
                    try { Uri.parse(localUri).path ?: "" } catch (_: Exception) { "" }
                } else {
                    ""
                }
                val statusStr = when (statusInt) {
                    DownloadManager.STATUS_PENDING -> "PENDING"
                    DownloadManager.STATUS_RUNNING -> "RUNNING"
                    DownloadManager.STATUS_PAUSED -> "PAUSED"
                    DownloadManager.STATUS_SUCCESSFUL -> "SUCCESSFUL"
                    DownloadManager.STATUS_FAILED -> "FAILED"
                    else -> "NOT_FOUND"
                }
                result.success(
                    mapOf(
                        "status" to statusStr,
                        "bytesDownloaded" to downloaded,
                        "bytesTotal" to total,
                        "reason" to reason,
                        "localPath" to localPath
                    )
                )
                return
            }
            result.success(mapOf("status" to "NOT_FOUND"))
        } catch (e: Exception) {
            result.error("DM_STATUS_ERROR", "Lỗi kiểm tra tiến trình tải nền: ${e.message}", null)
        }
    }

    private fun cancelBackgroundApkDownload(downloadId: Long) {
        if (downloadId <= 0L) return
        try {
            val dm = getSystemService(Context.DOWNLOAD_SERVICE) as? DownloadManager
            dm?.remove(downloadId)
        } catch (_: Exception) {}
    }

    private fun installApk(filePath: String, result: MethodChannel.Result) {
        try {
            val file = File(filePath)
            if (!file.exists()) {
                result.error("FILE_NOT_FOUND", "Không tìm thấy tệp cài đặt APK.", null)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                val permIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                    data = Uri.parse("package:$packageName")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                result.success("NEED_PERMISSION")
                return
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
            result.success("OK")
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
                // Not installed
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
                // Try next candidate package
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
            result.error("OPEN_URL_ERROR", "Không mở được ứng dụng ngân hàng: ${e.message}", null)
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

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                OVERTIME_CHANNEL_ID,
                "Thông báo Karaoke Pro",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "Cảnh báo quá giờ phòng/nhân viên và thông báo cập nhật ứng dụng"
                enableVibration(true)
            }
            val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            manager.createNotificationChannel(channel)
        }
    }

    private fun showOvertimeNotification(id: Int, title: String, body: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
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
    target = kotlin_dir / "MainActivity.kt"
    target.write_text(MAIN_ACTIVITY_KT, encoding="utf-8")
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
