### Nội dung cập nhật v1.0.37 (Build 38)
- Khắc phục lỗi build GitHub Actions Run #28 (`Could not get resource https://plugins.gradle.org/m2/org/jetbrains/kotlin/kotlin-gradle-plugins-bom/...`):
  - Bổ sung bộ nhớ đệm Gradle (`actions/cache@v4` cho `~/.gradle/caches` và `~/.gradle/wrapper`) trong `.github/workflows/build.yml` để không phải tải lại toàn bộ plugin Kotlin/Gradle mỗi lần build.
  - Bổ sung cơ chế **tự động thử lại 3 lần** (giãn cách 15 giây) ở bước `Build Release APK (arm64-v8a)` khi `plugins.gradle.org` nghẽn mạng tạm thời.
  - Tăng giới hạn thời gian chờ HTTP của Gradle lên 60 giây trong `scripts/configure_android.py` (`android/gradle.properties`).
- Giữ nguyên toàn bộ tính năng v1.0.36 (tự lưu ảnh VietQR & mở thẳng ví điện tử Viettel Money / MoMo / ZaloPay / VNPT Money / ShopeePay), v1.0.35 (5 chế độ hiển thị mục nhân viên tế nhị trên hóa đơn + đổi tên dịch vụ ngay lúc in), và v1.0.33 (chống treo tải cập nhật bắt buộc).
