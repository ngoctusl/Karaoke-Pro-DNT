### Nội dung cập nhật v1.0.20 (Build 21)
- Bổ sung màn hình **Quản trị VIP thủ công** (chỉ hiển thị riêng cho tài khoản Chủ sở hữu trong **Cài đặt → Gói dịch vụ**):
  - **Bảo vệ 2 lớp**: bắt buộc xác thực **khóa màn hình thiết bị** (PIN / Hình vẽ / Mật khẩu / Vân tay) trước khi mở màn hình quản trị và trước khi xóa VIP, đồng thời xác thực token Google OAuth của Chủ sở hữu trên máy chủ Cloudflare Worker (không lưu khóa bí mật trong ứng dụng).
  - Hỗ trợ **Kiểm tra trạng thái VIP**, **Cấp / Gia hạn VIP thủ công** (7 / 30 / 90 / 365 ngày hoặc số ngày tùy chọn, cộng dồn hoặc tính lại từ hôm nay) và **Xóa / Thu hồi VIP** về bản Miễn phí.
  - Kèm tệp `cloudflare/worker.js` hoàn chỉnh để cập nhật endpoint `/api/admin/vip` lên Cloudflare Worker.
- Giữ nguyên toàn bộ cải tiến v1.0.19 (cảnh báo giữ nguyên nội dung chuyển khoản, mở App Ngân hàng VietQR, lưu/chia sẻ ảnh QR).
