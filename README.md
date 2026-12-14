# MrT Tube

Ứng dụng xem YouTube **không quảng cáo** cho **Windows** và **Android** (một mã nguồn Flutter).

## Vì sao không có quảng cáo?
Ứng dụng không dùng trình phát của YouTube. Nó lấy trực tiếp luồng video + âm thanh gốc
(thư viện `youtube_explode_dart`) rồi phát bằng `media_kit` (libmpv). Quảng cáo của YouTube
nằm trong trình phát của họ, nên ở đây không có gì để chèn.

## Tính năng
- Tìm kiếm video (cuộn để tải thêm), hoặc dán link YouTube / youtu.be / shorts / live.
- Phát tới 4K, chọn chất lượng (đổi chất lượng giữ nguyên vị trí đang xem).
- Chế độ **chỉ âm thanh** (nghe nhạc, tiết kiệm dữ liệu).
- Xem trực tiếp (livestream, HLS).
- Lịch sử xem lưu trên máy, chất lượng mặc định.
- Phím tắt trên PC: Space (dừng/phát), ←/→ (tua), F (toàn màn hình), ↑/↓ (âm lượng).

## Cấu trúc
| File | Vai trò |
|---|---|
| `lib/yt_search.dart` | Tìm kiếm qua InnerTube API (không cần API key) |
| `lib/streams.dart` | Chọn luồng video/âm thanh phù hợp |
| `lib/player_page.dart` | Màn hình phát |
| `lib/home_page.dart` | Tìm kiếm, lịch sử |
| `lib/store.dart` | Lưu lịch sử / cài đặt |
| `tool/probe.dart` | Kiểm tra nhanh tìm kiếm + lấy luồng: `dart run tool/probe.dart` |

## Build
Cần Flutter (`C:\dev\flutter\bin` trong PATH).

```powershell
# Windows (cần Visual Studio 2022 + "Desktop development with C++", bật Developer Mode)
flutter build windows --release
# -> build\windows\x64\runner\Release\adfree_tube.exe (chép cả thư mục Release đi là chạy)

# Android (cần Android SDK, ANDROID_HOME=C:\dev\android)
flutter build apk --release --split-per-abi
# -> build\app\outputs\flutter-apk\app-arm64-v8a-release.apk  (hầu hết điện thoại)
```

Cài lên điện thoại: chép file `.apk` sang máy, mở và cho phép "Cài ứng dụng không rõ nguồn gốc".

## Khi YouTube thay đổi và app ngừng phát được
YouTube thỉnh thoảng đổi cách trả luồng. Cập nhật thư viện rồi build lại:
```powershell
flutter pub upgrade youtube_explode_dart
```
