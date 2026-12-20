### Nội dung cập nhật v1.0.11 (Build 12)
- Sửa lỗi không mở được trình cài đặt APK (`FileProvider Failed to find configured root ... app_flutter/updates`): chuyển lưu APK sang `filesDir/updates` và bổ sung đầy đủ quyền đường dẫn `file_paths.xml`.
- Làm sạch ký hiệu Markdown khi hiển thị nội dung cập nhật trong app.
- Áp dụng chặt giới hạn gói Miễn phí (Free) kể cả khi danh mục có sẵn nhiều dữ liệu hoặc khi hết hạn VIP:
  - Tab Phòng hát chỉ hiển thị & cho phép mở 1 phòng đầu tiên (dữ liệu phòng khác vẫn giữ an toàn, nâng cấp VIP là mở lại hết).
  - Tab Nhân viên và hộp thoại thêm nhân viên trong phòng chỉ hiển thị & cho phép điều động 1 nhân viên đầu tiên.
  - Tab Danh mục đánh dấu Khóa (VIP) cho phòng/nhân viên từ thứ 2 trở đi.
- Giữ nguyên toàn bộ cải tiến v1.0.10 (tách riêng cơ sở dữ liệu & đồng bộ Drive theo từng Gmail, tải cập nhật mượt không nháy màn hình, thanh tiêu đề gọn đẹp).
