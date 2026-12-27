# Yui 0.2.3 · Android

Yui giúp sinh viên HUTECH xem lịch học và quản lý công việc khi trực điều phối. Ứng dụng Flutter lưu dữ liệu trong SQLite trên điện thoại. Bạn có thể tạo lịch, nhập ảnh thời khóa biểu, quản lý ca, theo dõi vụ việc và soạn báo cáo ngay cả khi bật chế độ máy bay.

## Cài và dùng

1. Tải **Yui_0.2.3.apk** từ [GitHub Releases](https://github.com/noichungla2003-commits/Yui/releases/tag/v0.2.3) về điện thoại Android 7.0 trở lên. Mở APK, chọn cài đặt hoặc cập nhật.
2. Mở **Yui 0.2.3**. Cho phép gửi thông báo nếu muốn nhận lời nhắc. Bạn có thể dùng lịch và nhập tin thủ công khi từ chối quyền này.
3. Vào **Lịch cá nhân → ☰ → Điều chỉnh lịch** để thêm buổi học, nhập ảnh hoặc đặt giờ theo tiết. Đọc lại ngày, tên môn, tiết và phòng trước khi lưu từng buổi. OCR có thể bỏ sót hoặc đọc sai chữ trên ảnh mờ và bố cục lạ.
4. Vào **Công việc → ☰ → Ca làm** để thêm ca lặp hoặc ca qua đêm. Tại đây bạn cũng có thể chuyển múi giờ, xem lịch sử và quản lý hẹn giờ.

Chỉ cần APK để dùng Yui. Bạn có thể tắt PC, rút cáp USB và dùng app mà không cần Python, Tesseract hay Android Studio. Nếu khởi động lại điện thoại hoặc buộc dừng ứng dụng, hãy mở lại Yui để đặt lại các hẹn còn hạn. Thời điểm hiện thông báo có thể bị ảnh hưởng bởi chế độ tiết kiệm pin.

## Chuyển dữ liệu 0.2.2 nếu cần

Bản 0.2.2 lưu dữ liệu ở PC. Việc cài đè APK giữ cùng mã gói `vn.demo.yui.workdesk.v022` và yêu cầu cùng chữ ký. Dữ liệu cũ trên PC chỉ chuyển sang máy khi bạn chủ động nhập.

1. Trước khi tạo dữ liệu mới, dừng server cũ và sao chép tệp `server/demo.sqlite` của bạn sang điện thoại. Giữ lại bản gốc và chỉ dùng tệp tin cậy, tối đa 32 MB.
2. Vào **☰ → Nhập dữ liệu 0.2.2 → Chọn tệp**. Tùy chọn chỉ hiện khi chưa có lịch, ca, vụ việc và hẹn giờ. Yui giữ các cài đặt đã có, bỏ qua đường dẫn ảnh nền trên PC và hoàn tác toàn bộ nếu nhập lỗi.
3. Kiểm tra lịch, ca, vụ việc, báo cáo và hẹn giờ sau khi nhập. Bạn có thể xóa bản sao tạm trong mục tải xuống của điện thoại sau khi kiểm tra.

Dữ liệu mới nằm trong thư mục riêng của Yui trên thiết bị. Gỡ ứng dụng hoặc xóa dữ liệu ứng dụng có thể làm mất các bản ghi. Bản này chưa có đồng bộ giữa thiết bị. Không đưa tệp cơ sở dữ liệu hoặc ảnh riêng tư lên GitHub.

## Thử luồng điều phối

Vào **Công việc → Nhập tin nhắn**. Chọn Quo, nhập tài xế Alex và nội dung “Mechanic ETA in 25 minutes”. Giữ giờ nhận hiện tại rồi chọn **Tạo vụ**. Kiểm tra giờ gợi ý, chọn **Đặt hẹn** rồi đóng và mở lại app. Mở vụ để bổ sung tin, đặt nhắc theo dõi, sửa nháp và xem báo cáo. Khi đóng vụ, Yui hủy các hẹn liên quan và giữ lịch sử.

- **Mở Quo** và **Mở Google Chat** mở ứng dụng hoặc trang tương ứng. Đọc, gửi tin và đăng nhập vẫn thực hiện trong dịch vụ gốc. Các dịch vụ đó có thể cần mạng.
- **Chọn thông báo Android** cần quyền đọc thông báo tùy chọn. Quyền này có phạm vi rộng. Khi bạn yêu cầu, Yui lọc thông báo còn hiện của Quo hoặc Google Chat độc lập, bỏ qua Gmail. Bản xem trước có thể bị ẩn, gộp hoặc cắt. Kiểm tra nguồn, nội dung và giờ trước khi xác nhận lưu. Bạn có thể thu hồi quyền trong cài đặt Android.
- **Gợi ý report**, soạn trả lời, tin cho quản lý, chỉnh tiếng Anh cơ bản và gợi ý theo dõi dùng mẫu và quy tắc trên máy. Hãy duyệt nội dung trước khi sử dụng. **Nộp vào demo** ghi thời điểm theo giờ Thái Bình Dương vào SQLite. **Chép 3 ô O–Q** phục vụ dán thủ công vào Sheet.
- APK phát hành chưa cấu hình AI trực tuyến. Nếu có dịch vụ HTTPS tương thích Chat Completions được phép sử dụng, nhà phát triển có thể truyền `--dart-define=YUI_MODEL_URL=<URL-đầy-đủ>` và `--dart-define=YUI_MODEL=<tên-mô-hình>` lúc build. Khi chọn gửi, Yui hỏi xác nhận trước khi chuyển tên tài xế, trạng thái, tin nhắn và bản nháp của vụ đến dịch vụ đó. Không nhúng khóa API hoặc thông tin đăng nhập vào APK.

## Mã nguồn và kiểm thử

Luồng tạo vụ đi từ biểu mẫu Flutter đến `YuiStore.importMessage()`. SQLite lưu vụ và tin trong cùng giao dịch. `Planner.etaOptions()` đọc mốc giờ hoặc số phút trong tin. Sau khi bạn xác nhận, Yui lưu hẹn và dùng MethodChannel gọi AlarmManager của Android.

| Tệp | Trách nhiệm |
| --- | --- |
| [main.dart](lib/main.dart) và [motion.dart](lib/motion.dart) | Giao diện, chuyển động, lịch, công việc và đặt lại lời nhắc |
| [store.dart](lib/store.dart) và [legacy_import.dart](lib/legacy_import.dart) | SQLite, kiểm tra dữ liệu, giao dịch và nhập bản cũ |
| [planner.dart](lib/planner.dart) | Ca lặp, múi giờ, lịch sử và ETA |
| [schedule_ocr.dart](lib/schedule_ocr.dart) | Tách kết quả đọc ảnh thành các buổi học |
| [message_import.dart](lib/message_import.dart) và [assistant.dart](lib/assistant.dart) | Duyệt tin, soạn nháp và gợi ý |
| [platform_android.dart](lib/platform_android.dart) và [Kotlin](android/app/src/main/kotlin/vn/demo/yui/) | Chọn tệp, ML Kit đóng gói trong APK, thông báo và mở ứng dụng |

Để phát triển từ mã nguồn, dùng Flutter 3.35.7, Android SDK 36 và JDK 17. Từ thư mục gốc, chạy các lệnh sau.

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

APK nằm trong `build/app/outputs/flutter-apk/app-release.apk`. Dùng `flutter run` để thử trên máy ảo hoặc điện thoại kết nối với máy phát triển. Bản thử nghiệm ký bằng khóa debug cục bộ. APK tự build trên máy khác có thể khác chữ ký với bản tải xuống. Hãy tránh gỡ bản đang có dữ liệu để xử lý lỗi chữ ký.

Bản 0.2.3 đã vượt qua 41 bài kiểm thử Flutter. Trên máy ảo Android API 37 ở chế độ máy bay, Yui đã nhập dữ liệu 0.2.2, đọc đủ 6 buổi của ảnh lịch mẫu, lưu vụ và báo cáo, khôi phục hẹn ETA khi mở lại và hủy hẹn khi đóng vụ. Kết quả nhận dạng có thể thay đổi theo từng ảnh.

Các bài kiểm thử dùng dữ liệu mẫu, SQLite thật và thông báo giả lập. Cần kiểm tra thông báo thực trên thiết bị có tài khoản được phép sử dụng. Yui dùng [phông Roboto](assets/fonts/Roboto_LICENSE.txt).
