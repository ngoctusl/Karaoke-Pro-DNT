## v1.0.40+41
- **Tinh gọn giao diện thanh toán VietQR (`VipUpgradeScreen`)**:
  - Bỏ nút thừa **"Tôi đã chuyển khoản — Kiểm tra ngay"** (vì hệ thống đã tự động kiểm tra giao dịch liên tục mỗi 3 giây và tự kích hoạt ngầm qua Webhook).
  - Đóng khung gọn gàng khối thông tin chuyển khoản (có đường kẻ phân tách rõ ràng, nút sao chép 1 chạm) và nâng cấp thanh trạng thái tự động kiểm tra phía dưới (thêm chú thích rõ *"VIP vẫn tự động kích hoạt ngay cả khi bạn thoát màn hình này"*).

### Nội dung cập nhật v1.0.39 (Build 40)
- Gỡ bỏ hoàn toàn nút và hộp thoại **Mở App Ngân hàng / Ví (VietQR)** trên màn hình Nâng cấp VIP (`lib/screens/vip_upgrade_screen.dart`), giữ giao diện thanh toán gọn gàng với mã VietQR, nút **Lưu ảnh QR**, **Chia sẻ QR** và sao chép nhanh thông tin chuyển khoản.
- Giữ nguyên toàn bộ tính năng v1.0.37 (cache Gradle + tự thử lại 3 lần trên GitHub Actions), v1.0.35 (5 chế độ hiển thị mục nhân viên tế nhị trên hóa đơn + đổi tên dịch vụ ngay lúc in), và v1.0.33 (chống treo tải cập nhật bắt buộc).
