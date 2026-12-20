### Nội dung cập nhật v1.0.23 (Build 24)
- Khắc phục triệt để lỗi **"Không kiểm tra được máy chủ (mã 403)"** khi kiểm tra cập nhật trên mạng 4G/5G hoặc kiểm tra nhiều lần:
  - Lưu bộ nhớ đệm `ETag` (`If-None-Match`) để GitHub trả về `304` không tốn hạn mức API và giãn chu kỳ kiểm tra nền sang 10 phút.
  - Tự động chuyển sang dự phòng trực tiếp qua trang GitHub Releases (`releases/latest` + `expanded_assets`, không giới hạn lượt truy cập) mỗi khi GitHub API báo lỗi 403/429.
- Giữ nguyên toàn bộ cải tiến v1.0.22 (thẻ phiên bản & Zalo `0345511996` thiết kế lại gọn đẹp có nút Mở Zalo trực tiếp, quét app ngân hàng & ví điện tử trên máy, quản trị VIP thủ công có khóa màn hình).
