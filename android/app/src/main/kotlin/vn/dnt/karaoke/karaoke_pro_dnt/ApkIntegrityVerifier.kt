package vn.dnt.karaoke.karaoke_pro_dnt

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
