### Nội dung cập nhật v1.0.36 (Build 37)
- Sửa lỗi `"Mã ứng dụng viettelmoney chưa có trong danh sách hỗ trợ trên Android"` khi thanh toán VIP bằng ví điện tử (**Viettel Money**, **MoMo**, **ZaloPay**, **VNPT Money**, **ShopeePay**):
  - Bổ sung lệnh native `launchPackage` trong `MainActivity.kt` và `NativeBridge.launchAppPackages(...)`.
  - Khi người dùng chọn ví điện tử trên màn hình Nâng cấp VIP, ứng dụng **tự động lưu ảnh mã VietQR vào thư viện ảnh rồi mở thẳng app ví** (không đẩy sang trang báo lỗi `dl.vietqr.io`), chỉ cần bấm Quét mã → Chọn ảnh từ thư viện.
  - Các app ngân hàng (MB, VCB, BIDV, VietinBank, Techcombank, Agribank, ACB, TPBank, OCB...) vẫn mở thẳng qua deeplink VietQR và tự dự phòng lưu QR + mở app nếu deeplink lỗi.
- Giữ nguyên toàn bộ tính năng v1.0.35 (5 chế độ hiển thị mục nhân viên tế nhị trên hóa đơn + đổi tên dịch vụ ngay lúc in, chống treo tải cập nhật bắt buộc + kiểm tra toàn vẹn APK).
