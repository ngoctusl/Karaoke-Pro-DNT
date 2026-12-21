## v1.0.43+44
- **Đổi tiêu đề & thông báo cập nhật thân thiện hơn**: Sửa *"Buộc cập nhật ứng dụng"* thành **"Cập nhật ứng dụng"** trên màn hình cập nhật và thông báo hệ thống.
- **Chỉ hiển thị thay đổi mới nhất**: Tự động lọc nội dung cập nhật trong app và trên GitHub Release để chỉ hiện phần thay đổi của phiên bản mới nhất, không hiển thị dài danh sách các bản cũ.

## v1.0.42+43
- **Sửa lỗi cú pháp YAML GitHub Actions Run #33 (`.github/workflows/build.yml:54`)**:
  - Sửa tên bước `Build Release APK (Universal: ...)` (dấu `: ` không ngoặc kép khiến YAML parser lỗi trước khi chạy job) thành `Build Release APK (Universal - arm64-v8a, armeabi-v7a, x86_64)`, đồng thời giữ nguyên cấu hình đóng gói **Universal APK** cho mọi dòng máy Android 32-bit/64-bit/x86_64.

## v1.0.41+42
- **Đóng gói APK đa nền tảng (Universal APK) trên GitHub Actions**:
  - Cập nhật `.github/workflows/build.yml` sang build 1 tệp **Universal APK** (`Karaoke-Pro-DNT-v1.0.41-universal.apk`) hỗ trợ đầy đủ cả 3 kiến trúc CPU: **arm64-v8a** (máy 64-bit đời mới), **armeabi-v7a** (máy 32-bit đời cũ/giá rẻ, máy bảng) và **x86_64** (giả lập/Chromebook), từ Android 6.0 trở lên.
  - Tương thích tuyệt đối với cơ chế tự động cập nhật trong app (mọi máy đều tự tải đúng 1 tệp duy nhất mà không lo sai chip).

## v1.0.40+41
- **Tinh gọn giao diện thanh toán VietQR (`VipUpgradeScreen`)**:
  - Bỏ nút thừa **"Tôi đã chuyển khoản — Kiểm tra ngay"** (vì hệ thống đã tự động kiểm tra giao dịch liên tục mỗi 3 giây và tự kích hoạt ngầm qua Webhook).
  - Đóng khung gọn gàng khối thông tin chuyển khoản (có đường kẻ phân tách rõ ràng, nút sao chép 1 chạm) và nâng cấp thanh trạng thái tự động kiểm tra phía dưới (thêm chú thích rõ *"VIP vẫn tự động kích hoạt ngay cả khi bạn thoát màn hình này"*).

### Nội dung cập nhật v1.0.39 (Build 40)
- Gỡ bỏ hoàn toàn nút và hộp thoại **Mở App Ngân hàng / Ví (VietQR)** trên màn hình Nâng cấp VIP (`lib/screens/vip_upgrade_screen.dart`), giữ giao diện thanh toán gọn gàng với mã VietQR, nút **Lưu ảnh QR**, **Chia sẻ QR** và sao chép nhanh thông tin chuyển khoản.
- Giữ nguyên toàn bộ tính năng v1.0.37 (cache Gradle + tự thử lại 3 lần trên GitHub Actions), v1.0.35 (5 chế độ hiển thị mục nhân viên tế nhị trên hóa đơn + đổi tên dịch vụ ngay lúc in), và v1.0.33 (chống treo tải cập nhật bắt buộc).
