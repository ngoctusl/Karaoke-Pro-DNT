### Nội dung cập nhật v1.0.32 (Build 33)
- Sửa dứt điểm lỗi build GitHub Actions Run #23 (`Analyze Dart code`): khôi phục đầy đủ lớp `AppUser` trong `lib/models/models.dart` (bị thiếu dẫn đến lỗi `undefined_method` / `non_type_as_type_argument` ở `lib/services/auth_service.dart`, `lib/main.dart`, `lib/screens/login_screen.dart`).
- Dọn dẹp cảnh báo import thừa trong `lib/services/overtime_monitor.dart`.
- Giữ nguyên toàn bộ tính năng v1.0.31 (đồng bộ đơn vị tính Danh mục `giờ/phút/block/lượt`, avatar Gmail ở đầu Cài đặt, tính chi phí gốc & lãi cụ thể, 3 mục thông tin khách đặt phòng `Khách / Liên hệ / Ghi chú`, tùy chỉnh mẫu hóa đơn chuyên sâu).
