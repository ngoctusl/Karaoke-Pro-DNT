### Nội dung cập nhật v1.0.9 (Build 10)
- Sửa triệt để lỗi **nháy màn hình và nhảy chữ khi tải bản cập nhật**:
  - Giới hạn tần suất cập nhật tiến độ tải APK (chỉ cập nhật theo từng % nguyên, tối thiểu 120ms/lần thay vì liên tục theo từng gói dữ liệu mạng).
  - Tách riêng phần thanh tiến độ & số `%` bằng chữ số đều (`tabularFigures`), không còn vẽ lại toàn màn hình hay làm giật/nhảy dòng chữ và icon.
  - Lưu file APK cập nhật vào bộ nhớ bền vững (`filesDir/updates`) tránh bị Android tự xóa trước khi cài đặt.
- Tối ưu thanh tiêu đề **HomeScreen** gọn gàng hơn: không còn bị cắt chữ **`Phòng K...`**, hiển thị đẹp cả huy hiệu **VIP / Free** và phiên bản **v1.0.9**.
- Tự động làm mới trạng thái **VIP** ngay khi mở màn hình chính để đảm bảo tài khoản chủ sở hữu và khách đã thanh toán hiển thị đúng tức thì.
