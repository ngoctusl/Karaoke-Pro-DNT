### Nội dung cập nhật v1.0.10 (Build 11)
- **Tách riêng hoàn toàn dữ liệu theo từng tài khoản Google**:
  - Mỗi Gmail có một cơ sở dữ liệu SQLite riêng biệt (`karaoke_pro_<email>.db`) và trạng thái đồng bộ Google Drive riêng biệt.
  - Khi đăng xuất và đăng nhập Gmail khác, ứng dụng đóng hoàn toàn dữ liệu tài khoản cũ, nạp dữ liệu riêng của tài khoản mới (tài khoản mới tinh ở gói Free sẽ chỉ có **1 phòng** và **1 nhân viên**, không còn dính dữ liệu của tài khoản trước).
  - Gắn `ValueKey` theo email cho màn hình chính để làm mới sạch toàn bộ danh sách phòng, nhân viên, thực đơn và báo cáo khi đổi tài khoản.
  - Giữ an toàn toàn bộ dữ liệu cũ (`karaoke_pro_dnt.db`) cho tài khoản chủ sở hữu `ngoctuk50@gmail.com`.
- Giữ nguyên toàn bộ cải tiến v1.0.9 (tải cập nhật mượt không nháy màn hình/nhảy chữ, thanh tiêu đề gọn không cắt chữ, hệ thống gói Free/VIP tự động qua SePay VietQR).
