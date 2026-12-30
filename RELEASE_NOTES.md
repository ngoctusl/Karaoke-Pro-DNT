## v1.0.55+56
- **Tối ưu tốc độ build GitHub Actions (Turbo CI)**:
  - Tách sẵn toàn bộ thư mục `android/` (3 tệp Kotlin, `AndroidManifest.xml`, XML tài nguyên, 12 icon mipmap/adaptive dựng sẵn, khóa ký số cố định `karaoke_pro_dnt_release.jks`, `key.properties`, `gradle.properties`).
  - Tắt R8 `isMinifyEnabled`/`isShrinkResources` và tắt Android Lint khi build Release để tăng tốc đóng gói và tránh lỗi R8.
  - Bật Gradle Daemon + `UseParallelGC` + `vfs.watch=false` + Kotlin `in-process`, chuyển sang `gradle/actions/setup-gradle@v4`, cache khung Gradle theo phiên bản Flutter SDK (bỏ qua `flutter create` khi trúng cache), thêm `--android-skip-build-dependency-validation` và rút gọn `scripts/configure_android.py`.

## v1.0.54+55
- **Sửa dứt điểm lỗi văng app khi mở trên v1.0.53**:
  - Khắc phục lỗi cấu hình `build.gradle.kts` trong `scripts/configure_android.py` (đảm bảo giữ đủ `minSdk = 23`, `multiDexEnabled = true` và cấu hình ký release chuẩn).
  - Chuyển tác vụ tự cập nhật nền từ `WorkManager` (thư viện ngoài dễ xung đột R8/AndroidX lúc khởi động) sang **`JobScheduler` (`KaraokeUpdateJobService`)** thuần Android SDK không phụ thuộc thư viện ngoài.
  - Bọc bảo vệ toàn bộ bước khởi tạo cập nhật lúc mở app để không bao giờ cản trở khởi chạy giao diện.

## v1.0.53+54
- **Nâng cấp toàn diện hệ thống Tự cập nhật (In-App Self-Updater)**:
  - Kiểm tra phiên bản qua GitHub Releases dùng `ETag` + cache JSON tiết kiệm quota, tự động dự phòng qua redirect `releases/latest` + `HEAD` khi gặp lỗi 403/Rate Limit.
  - Tải tệp an toàn vào thư mục bền vững `filesDir` dạng `.apk.part`, hỗ trợ tải nối `Range`, tự xử lý HTTP 416 và thử lại tối đa 3 lần (luôn xóa sạch file lỗi trước khi tải lại).
  - Kiểm tra **Fail-Fast** ngay trong lúc tải (chặn `text/*`/`application/json`, kiểm tra kích thước header, chữ ký `PK\x03\x04` ở gói đầu tiên, tính SHA-256 trực tiếp trên luồng tải) và xác thực toàn vẹn APK cấp hệ thống (`ZipFile` + `AndroidManifest.xml` + `PackageManager`).
  - Hỗ trợ tải nền bằng `WorkManager` + thanh tiến trình thông báo im lặng, bấm **Thu gọn** để dùng app bình thường và thông báo **1 chạm cài đặt ngay** khi tải xong.
  - Bổ sung công tắc **Tự động tải phiên bản mới** (mặc định BẬT) và nút **Kiểm tra phiên bản mới** ngay trong màn hình Cài đặt.

## v1.0.52+53
- **Cấp quyền tường minh cho bước tạo GitHub Release**:
  - Bổ sung `permissions: contents: write` ở cấp job `build` và truyền tường minh `token: ${{ secrets.GITHUB_TOKEN }}` vào `softprops/action-gh-release@v2` trong `.github/workflows/build.yml` để khắc phục lỗi `Resource not accessible by integration`.

## v1.0.51+52
- **Sửa lỗi GitHub Actions đầy dung lượng Artifact (`storage quota has been hit`)**:
  - Gỡ bỏ bước `Upload APK Artifact` dư thừa trong `.github/workflows/build.yml` và chỉ phát hành trực tiếp file APK lên **GitHub Releases** (không tốn hạn mức 500 MB Actions Artifact, tránh lỗi build khi tài khoản đầy quota).

## v1.0.50+51
- **Cảnh báo riêng khi Google Drive đầy dung lượng (`storageQuotaExceeded`)**:
  - Tự động phát hiện lỗi Google Drive hết bộ nhớ (HTTP 403) cả khi đồng bộ ngầm lẫn đồng bộ thủ công.
  - Hiển thị biểu tượng đám mây đỏ trên thanh tiêu đề cùng thanh cảnh báo kèm nút **Dọn Drive** mở nhanh trang quản lý dung lượng Google, và tự ẩn ngay khi đồng bộ thành công trở lại.

## v1.0.49+50
- **Tải bản cập nhật ngầm thực thụ qua Android DownloadManager**:
  - Chuyển cơ chế tải APK sang dịch vụ `DownloadManager` của hệ điều hành Android thay vì tải trực tiếp trong tiến trình Dart.
  - Sửa dứt điểm lỗi mất kết nối/báo lỗi khi thoát ra màn hình chính, chuyển ứng dụng khác hoặc tắt màn hình lúc đang tải cập nhật.
  - Tự động hiển thị tiến trình tải trên thanh thông báo Android và đồng bộ ngay trạng thái **Sẵn sàng cài đặt** khi bạn mở lại ứng dụng.

## v1.0.48+49
- **Nhập giờ vào ngay khi mở phòng hoặc thêm nhân viên**:
  - Thêm khung chọn **Giờ vào phòng** trực tiếp trong hộp thoại mở phòng (mặc định *Bây giờ*, hỗ trợ chọn ngày/giờ bất kỳ hoặc nút nhanh `-30p`, `-15p`, `-10p`, `-5p`, `+5p`, `+10p`, `+15p`, áp dụng cho cả phòng và nhân viên đi kèm).
  - Thêm khung chọn **Giờ vào nhân viên** ngay khi gọi thêm nhân viên trong chi tiết phòng hoặc điều động nhân viên từ tab Nhân viên.
  - Tự động ẩn/hiện theo công tắc **Cho phép sửa giờ phòng & nhân viên** trong Cài đặt.

## v1.0.47+48
- **Chống ấn nhầm khi sửa giờ phòng & nhân viên**:
  - Hộp thoại chỉnh giờ hiển thị rõ **Giờ cũ → Giờ mới**, khóa chạm ngoài (`barrierDismissible: false`), chỉ bật nút **Xác nhận** khi thời gian thực sự thay đổi.
  - Thêm bước hộp thoại **Xác nhận / Hủy** đối chiếu trực tiếp giờ cũ và giờ mới trước khi lưu giờ phòng và giờ nhân viên.

## v1.0.46+47
- **Thêm tùy chọn bật/tắt sửa giờ phòng & nhân viên trong Cài đặt**:
  - Thêm công tắc **"Cho phép sửa giờ phòng & nhân viên"** (`allowEditSessionTime`, đồng bộ Google Drive) trong mục Cài đặt tính tiền.
  - Khi tắt, toàn bộ nút sửa giờ vào phòng, sửa giờ nhân viên và sửa giờ trong hộp thoại thanh toán sẽ được ẩn gọn để tránh nhân viên tự ý chỉnh giờ.

## v1.0.45+46
- **Sửa lỗi tính tiền theo phút/giây & thêm tùy chọn làm tròn tiền trong Cài đặt**:
  - Bỏ ép cứng làm tròn 1.000đ để chế độ **Theo giây** và **Theo phút** nhảy tiền chính xác từng đồng mượt mà.
  - Thêm mục **Làm tròn tiền thanh toán (tối thiểu 1.000đ)** trong Cài đặt (bật/tắt tùy ý, cho phép tự nhập mức làm tròn như 1.000đ, 2.000đ, 5.000đ, 10.000đ và đồng bộ Google Drive).
- **Cho phép chủ quán sửa thời gian linh hoạt (Phòng, Nhân viên & Thanh toán)**:
  - Sửa **Giờ bắt đầu** trực tiếp cho cả **Phòng** và **Nhân viên** (hỗ trợ chỉnh lùi khi quên mở giờ hoặc chỉnh sau hiện tại để làm tròn giờ bắt đầu; nhân viên đã chốt ca sửa được cả giờ vào/ra).
  - Cho phép sửa **Giờ vào** và **Giờ ra (chốt tiền)** ngay trong hộp thoại **Thanh toán** (kèm nút trừ nhanh `-30p`, `-15p`, `-10p`, `-5p`, `Bây giờ`) và tự tính lại tiền tức thì.

## v1.0.44+45
- **Chốt cứng thời điểm thanh toán (`checkoutTime`)**: Hóa đơn in ra khớp 100% số tiền và thời lượng hiển thị trên hộp thoại thanh toán, không còn bị nhảy thêm giờ/block khi thu ngân dừng nhập thông tin.
- **Chuẩn hóa nhập tiền kiểu Việt Nam (`parseVndInput`)**: Hỗ trợ gõ dấu chấm hoặc dấu phẩy phân cách hàng nghìn (ví dụ `50.000`, `1.500.000`) cho Giảm giá, Phụ thu, Giá phòng/nhân viên/đồ ăn và chặn số âm.
- **Chống bấm đúp tạo trùng phiên / trùng hóa đơn**: Kiểm tra trạng thái `active` ngay trong SQLite transaction khi mở phòng và chốt thanh toán, đồng thời khóa nút khi đang xử lý.

## v1.0.43+44
- **Đổi tiêu đề & thông báo cập nhật thân thiện hơn**: Sửa *"Buộc cập nhật ứng dụng"* thành **"Cập nhật ứng dụng"** trên màn hình cập nhật và thông báo hệ thống.
- **Chỉ hiển thị thay đổi mới nhất**: Tự động lọc nội dung cập nhật trong app và trên GitHub Release để chỉ hiện phần thay đổi của phiên bản mới nhất, không hiển thị dài danh sách các bản cũ.

## v1.0.42+43
- **Sửa lỗi cú pháp YAML GitHub Actions Run #33 (`.github/workflows/build.yml:54`)**:
  - Sửa tên bước `Build Release APK (Universal: ...)` (dấu `: ` không ngoặc kép khiến YAML parser lỗi trước khi chạy job) thành `Build Release APK (Universal - arm64-v8a, armeabi-v7a, x86_64)`, đồng thời giữ nguyên cấu hình đóng gói **Universal APK** cho mọi dòng máy Android 32-bit/64-bit/x86_64.

## v1.0.41+42
- **Đóng gói APK đa nền tảng (Universal APK) trên GitHub Actions**:
  - Cập nhật `.github/workflows/build.yml` sang build 1 tệp **Universal APK** (`Karaoke-Pro-DNT-v1.0.41-universal.apk`) hỗ trợ đầy đủ cả 3 kiến trúc CPU: **arm64-v8a** (máy 64-bit đời mới), **armeabi-v7a** (máy 32-bit đời cũ/giá rẻ, máy bảng) và **x86_64** (giả lập/Chromebook), từ Android 6.0 trở lên.
  - Tương thích tuyệt đối với cơ chế tự động cập nhật trong app (mọi máy đều tự tải đúng 1 tệp duy nhất mà không lo sai chip).

## v1.0.40+41
- **Tinh gọn giao diện thanh toán VietQR (`VipUpgradeScreen`)**:
  - Bỏ nút thừa **"Tôi đã chuyển khoản — Kiểm tra ngay"** (vì hệ thống đã tự động kiểm tra giao dịch liên tục mỗi 3 giây và tự kích hoạt ngầm qua Webhook).
  - Đóng khung gọn gàng khối thông tin chuyển khoản (có đường kẻ phân tách rõ ràng, nút sao chép 1 chạm) và nâng cấp thanh trạng thái tự động kiểm tra phía dưới (thêm chú thích rõ *"VIP vẫn tự động kích hoạt ngay cả khi bạn thoát màn hình này"*).

### Nội dung cập nhật v1.0.39 (Build 40)
- Gỡ bỏ hoàn toàn nút và hộp thoại **Mở App Ngân hàng / Ví (VietQR)** trên màn hình Nâng cấp VIP (`lib/screens/vip_upgrade_screen.dart`), giữ giao diện thanh toán gọn gàng với mã VietQR, nút **Lưu ảnh QR**, **Chia sẻ QR** và sao chép nhanh thông tin chuyển khoản.
- Giữ nguyên toàn bộ tính năng v1.0.37 (cache Gradle + tự thử lại 3 lần trên GitHub Actions), v1.0.35 (5 chế độ hiển thị mục nhân viên tế nhị trên hóa đơn + đổi tên dịch vụ ngay lúc in), và v1.0.33 (chống treo tải cập nhật bắt buộc).
