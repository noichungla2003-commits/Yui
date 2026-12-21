# Yui · Android

Yui giúp sinh viên theo dõi lịch học HUTECH và quản lý vụ việc khi trực điều phối. Ứng dụng dùng Flutter, Dart và Kotlin. Kho này chỉ phát triển giao diện Android từ bản 0.2.2.

**Hiện cần máy tính chạy API Python** để lưu dữ liệu SQLite, xử lý lịch và tính ETA. Điện thoại dùng USB hoặc máy ảo Android. Chưa có chế độ lưu ngoại tuyến độc lập trên điện thoại.

## Chức năng

- Xem lịch theo tuần, thêm, sửa và xóa buổi học. Nhập ảnh thời khóa biểu rồi duyệt kết quả OCR.
- Quản lý ca lặp, ca qua đêm, múi giờ, vụ tồn và lịch sử.
- Tạo vụ từ tin nhập tay hoặc bản xem trước thông báo Android. Bổ sung tin, sửa báo cáo, đặt hẹn và đóng vụ.
- Mở Quo và Google Chat để đọc hoặc gửi tin trong ứng dụng gốc. Nộp báo cáo trong bản demo chỉ ghi thời điểm vào SQLite.

## Chạy thử

Dùng Flutter 3.35.7, Android SDK 36, JDK 17 và Python 3.10 trở lên. Mở hai terminal tại thư mục gốc.

1. Trên PC, chạy `python server/app.py` hoặc nhấp đúp `start_server.bat` trên Windows. Giữ server chạy trong khi sử dụng. Nếu cần đọc ảnh lịch, cài Tesseract OCR trên PC và thêm vào PATH.
2. Với máy ảo Android Studio, khởi động máy ảo. Yui tự thử địa chỉ 10.0.2.2:8765. Với điện thoại, bật USB debugging, kết nối PC tin cậy và xác nhận trên điện thoại. Chạy `adb -d reverse tcp:8765 tcp:8765` hoặc `Ket_noi_Android_USB.bat`. Kết nối lại khi rút cáp.
3. Từ terminal thứ hai, chạy các lệnh sau.

```sh
flutter pub get
flutter devices
flutter run
```

Nếu có nhiều thiết bị, dùng `flutter run -d <device-id>`. Để tạo APK thử nghiệm, chạy `flutter build apk --release`. APK dùng khóa debug cục bộ. Nếu máy báo khác chữ ký với bản đã cài, hãy dùng máy ảo mới để giữ dữ liệu của bản cũ.

**Ví dụ** — Vào Công việc → Nhập tin nhắn, chọn Quo, nhập tên Alex và nội dung “Mechanic ETA in 25 minutes”. Giữ giờ nhận hiện tại rồi bấm Tạo vụ. Kiểm tra giờ đề xuất trước khi đặt hẹn. Đóng vụ sẽ hủy các hẹn còn chờ gắn với vụ.

## Dữ liệu và quyền riêng tư

- Server chỉ lắng nghe tại 127.0.0.1:8765, dành cho một người dùng và không có xác thực riêng. Không công khai cổng này. Dữ liệu nằm ở `server/demo.sqlite`. Dừng server trước khi sao lưu.
- Quyền đọc thông báo Android là tùy chọn và có phạm vi rộng. Khi bạn bấm chọn, Yui lọc thông báo còn hiện của Quo hoặc Google Chat độc lập, bỏ qua Gmail. Nội dung có thể bị ẩn hoặc gộp. Kiểm tra tài khoản, nội dung và giờ trước khi lưu. Có thể thu hồi quyền trong cài đặt Android.
- Yui không tự đồng bộ hộp thư. Chỉ dùng dữ liệu được phép lưu. Tính năng AI là tùy chọn và có thể gửi thông tin vụ việc tới dịch vụ đã cấu hình khi sử dụng. Không đưa thông tin đăng nhập, dữ liệu nội bộ hay ảnh lịch cá nhân lên GitHub.

## Mã nguồn và kiểm thử

| Tệp | Vai trò |
| --- | --- |
| lib/main.dart | Lịch, ca, vụ việc, báo cáo và lời nhắc |
| lib/message_import.dart | Duyệt tin trước khi lưu |
| lib/platform_android.dart | HTTP và MethodChannel |
| android/app/src/main/kotlin/vn/demo/yui/ | Thông báo, báo thức và mở ứng dụng |
| server/app.py | API, SQLite và OCR |
| server/planner.py | Múi giờ, ca làm và ETA |

```sh
flutter analyze
flutter test
python -m unittest discover -s server -v
```

Bộ test Flutter dùng thông báo giả lập. Cần kiểm tra thêm với thiết bị và tài khoản được phép sử dụng.

## Tài nguyên đi kèm

Phông Roboto có [giấy phép](assets/fonts/Roboto_LICENSE.txt). Dữ liệu OCR tiếng Việt của Tesseract có [giấy phép](server/data/LICENSE.txt). Server dùng dữ liệu múi giờ IANA trong server/data/zones.
