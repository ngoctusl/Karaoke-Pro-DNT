# Karaoke Pro - DNT (Android App)

Ứng dụng quản lý quán Karaoke dành cho Android (Flutter + Kotlin), hỗ trợ đăng nhập tài khoản Google, tính giờ phòng & nhân viên độc lập, đặt thêm/bớt đồ ăn và nhân viên trong lúc phòng hoạt động, in hóa đơn máy in nhiệt ESC/POS (Bluetooth & LAN), báo cáo tổng kết và cảnh báo quá giờ.

## Tính năng chính
1. **Đăng nhập bằng tài khoản Google** (hỗ trợ cả chế độ dùng ngay trên máy khi chưa cấu hình OAuth SHA-1).
2. **Tab 1 - Phòng**:
   - Phía trên: Danh sách **Phòng trống**, bấm để mở phòng (có thể chọn ngay nhân viên và đồ ăn lúc mở).
   - Phía dưới: Danh sách **Phòng đang hoạt động** kèm nhân viên đang phục vụ, đồng hồ tính giờ chạy trực tiếp, cảnh báo quá giờ. Bấm vào để xem chi tiết, gọi thêm/bớt đồ ăn, gọi thêm/chốt ca bớt nhân viên, hoặc thanh toán.
3. **Tab 2 - Nhân viên**:
   - Phía trên: Danh sách **Nhân viên đang rảnh** (bấm để gán nhanh vào phòng đang hoạt động).
   - Phía dưới: Danh sách **Nhân viên đang hoạt động** kèm tên phòng và thời gian chạy trực tiếp, bấm để xem chi tiết hoặc kết thúc ca sớm.
4. **Tab 3 - Danh mục**:
   - Khai báo, thêm, sửa, xóa tên, giá, đơn vị tính và số lượng tồn kho cho **Phòng**, **Nhân viên**, **Đồ ăn / Đồ dùng**.
5. **Tab 4 - Báo cáo & Hóa đơn**:
   - Lưu toàn bộ lịch sử hóa đơn và chi tiết giờ vào/ra.
   - Lọc theo **Hôm nay, Tuần này, Tháng này, Năm nay** hoặc **Khoảng thời gian cụ thể**.
   - Báo cáo chi tiết theo **Phòng**, **Nhân viên**, và **Đồ dùng tiêu thụ**.
   - Xuất báo cáo **CSV (Excel)**, **PDF**, và **Chia sẻ** trực tiếp qua Zalo, Gmail...
6. **Cài đặt**:
   - Cấu hình máy in nhiệt **Bluetooth** hoặc **Mạng LAN (IP:9100)**, khổ giấy **58mm / 80mm**, tùy chỉnh tên quán, địa chỉ, SĐT, tiêu đề, lời cảm ơn và nút **In thử**.
   - Bật/tắt và tùy chỉnh **Cảnh báo nhắc nhở quá số giờ quy định** riêng cho Phòng và Nhân viên.
   - Chọn chế độ làm tròn giờ tính tiền (chính xác từng phút, làm tròn 15 phút, 30 phút, tối thiểu 1 giờ).
   - Sao lưu & khôi phục dữ liệu JSON.

## Cách build file APK tự động bằng GitHub Actions
1. Giải nén thư mục `Karaoke-Pro-DNT` và đẩy toàn bộ mã nguồn lên một repository GitHub mới (nhánh `main`).
2. Vào tab **Actions** trên GitHub — workflow `Build Android APK (arm64-v8a)` sẽ tự động chạy, tạo dự án Android, cấu hình Kotlin/Gradle và xuất file `Karaoke-Pro-DNT-v1.0.0-arm64.apk` ở mục **Releases** và **Artifacts**.

## Cấu hình Đăng nhập Google trên Android (Tùy chọn để bật Google Sign-In thật)
1. Vào [Google Cloud Console](https://console.cloud.google.com/) (hoặc Firebase Console) tạo dự án mới.
2. Tạo **OAuth 2.0 Client ID** loại **Android** với:
   - Package name: `vn.dnt.karaoke.karaoke_pro_dnt`
   - SHA-1 fingerprint: lấy từ keystore ký APK của bạn (`keytool -list -v -keystore ...`).
3. Nếu dùng Firebase, đặt file `google-services.json` vào `android/app/google-services.json`.
4. Trong thời gian chưa cấu hình SHA-1, bạn vẫn có thể bấm **"Dùng chế độ nội bộ trên máy"** tại màn hình đăng nhập để sử dụng đầy đủ 100% tính năng.

## Tự động cập nhật trong ứng dụng (v1.0.1+)
- Ứng dụng tích hợp sẵn khóa ký phát hành cố định 25 năm (`keystore/karaoke_pro_dnt_release.jks`), cho phép **cập nhật đè trực tiếp không cần gỡ app và không mất dữ liệu**.
- Mặc định bật **Tự động tải bản cập nhật mới** từ GitHub Releases (có thể bật/tắt trong Cài đặt). Khi có bản mới, app sẽ tự tải ngầm, thông báo và hiển thị nút **Cập nhật** ngay trên thanh tiêu đề để bạn chạm cài đặt.
- **SHA-1 cố định cho Google Sign-In**: `41:85:76:28:4B:19:60:C2:8C:EF:37:BD:DF:E8:9E:5B:45:AD:79:AA`

## Đồng bộ & Khôi phục dữ liệu Google Drive (v1.0.3+)
- Khi đăng nhập Google, ứng dụng xin quyền lưu trữ riêng tư (`drive.appdata`) để tự động sao lưu toàn bộ phòng, nhân viên, đồ ăn và lịch sử hóa đơn lên Google Drive của bạn sau mỗi lần thanh toán hoặc chỉnh sửa danh mục.
- Khi đổi máy hoặc cài lại app, chỉ cần đăng nhập lại đúng tài khoản Google, ứng dụng sẽ tự phát hiện bản sao lưu trên Drive và hỏi khôi phục 1 chạm (hoặc vào **Cài đặt → Đồng bộ Google Drive → Khôi phục Drive** bất cứ lúc nào).
- **Lưu ý cấu hình trên Google Cloud Console**: Ngoài việc tạo Android OAuth Client ID với package `vn.dnt.karaoke.karaoke_pro_dnt` và SHA-1 cố định ở trên, hãy vào **APIs & Services → Library** và bấm **Enable** cho **Google Drive API**.
