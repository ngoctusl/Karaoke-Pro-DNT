### Nội dung cập nhật v1.0.25 (Build 26)
- **Tăng cường lớp bảo vệ chống bổ xẻ & ký lại APK (Anti-Tamper)**:
  - Bật làm rối mã biên dịch (`--obfuscate --split-debug-info`) trên GitHub Actions để ẩn toàn bộ tên lớp/tên hàm nhạy cảm trong thư viện nhị phân `libapp.so`.
  - Bổ sung kiểm tra **chữ ký số APK (SHA-256)** ở tầng Kotlin gốc đối chiếu với keystore 25 năm chính chủ: nếu APK bị giải nén, chỉnh sửa và ký lại bằng chứng chỉ khác, ứng dụng sẽ tự động khóa tính năng VIP.
- Không ảnh hưởng đến quá trình cập nhật tự động hay chỉnh sửa mã nguồn về sau.
- Giữ nguyên toàn bộ cải tiến v1.0.24 (chống lùi giờ, giới hạn 72 giờ ngoại tuyến, chữ ký toàn vẹn bộ nhớ đệm, tắt `allowBackup`, khóa VIP ở tầng dịch vụ & Google Drive).
