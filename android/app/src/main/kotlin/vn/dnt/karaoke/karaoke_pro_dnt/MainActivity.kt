package vn.dnt.karaoke.karaoke_pro_dnt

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
