### Nội dung cập nhật v1.0.38 (Build 39)
- Nâng cấp toàn diện luồng mở app thanh toán VIP:
  - Bổ sung đầy đủ tham số `bn` (tên chủ tài khoản) và `url` (tham số bắt buộc kích hoạt Autofill của `dl.vietqr.io`) cho **5 ngân hàng hỗ trợ tự điền sẵn đến màn hình xác nhận chuyển khoản** (**MB Bank**, **BIDV**, **VietinBank**, **ACB**, **OCB**) — hiển thị nhãn xanh **Tự điền sẵn**.
  - Với toàn bộ **ngân hàng chưa hỗ trợ Autofill** (VCB, Techcombank, Agribank, TPBank, VPBank, HDBank, SHB, VIB, Cake, Timo...) và **ví điện tử** (Viettel Money, MoMo, ZaloPay, VNPT Money, ShopeePay): tự động lưu ảnh mã VietQR vào thư viện rồi mở thẳng app tương ứng (không đẩy qua trình duyệt trung gian).
- Giữ nguyên toàn bộ tính năng v1.0.37 (cache Gradle + tự thử lại 3 lần trên GitHub Actions), v1.0.35 (5 chế độ hiển thị mục nhân viên tế nhị trên hóa đơn + đổi tên dịch vụ ngay lúc in), và v1.0.33 (chống treo tải cập nhật bắt buộc).
