### Nội dung cập nhật v1.0.24 (Build 25)
- **Tăng cường bảo mật chống bẻ khóa / dùng chùa VIP toàn diện**:
  - **Chống chỉnh lùi đồng hồ & tắt mạng**: lưu mốc thời gian chuẩn từ máy chủ (`serverTime`) kết hợp mốc thời gian tăng dần (high-water mark) và giới hạn tối đa **72 giờ dùng ngoại tuyến**; nếu phát hiện chỉnh lùi giờ hoặc quá 72 giờ chưa xác thực mạng, hệ thống tự hạ về Free cho đến khi xác thực lại với máy chủ.
  - **Chống sửa dữ liệu cục bộ (Root / ADB Backup)**: ký chữ ký toàn vẹn cho bộ nhớ đệm VIP trong `SharedPreferences` và tắt `android:allowBackup="false"` trong `AndroidManifest.xml`.
  - **Tự động xác thực lại VIP mỗi 15 phút & mỗi khi mở lại ứng dụng**, giúp thu hồi VIP có hiệu lực gần như ngay lập tức.
  - **Khóa chặt ở tầng Dịch vụ & Cơ sở dữ liệu** (`DatabaseService`, `PrinterService`, `ReportExportService`, `DriveSyncService`), đồng thời khóa **Đồng bộ Google Drive** theo đúng quyền lợi gói VIP.
  - **Chống phát lại giao dịch SePay** theo mã giao dịch (`sepay_tx:<id>`) trong `cloudflare/worker.js`.
- Sửa lỗi hiển thị trùng 2 nút **Lưu cài đặt** trên tab Cài đặt.
