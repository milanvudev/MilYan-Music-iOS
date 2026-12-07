# MilYan

![MilYan](poster.png)

Ứng dụng nghe nhạc cho iOS, viết bằng Swift/UIKit — bắt đầu từ fork của
[Mochy Music](https://github.com/realidkroo/mochy-music) (github.com/realidkroo/mochy-music).
Dựa trên Mochy Music by realidkroo, giấy phép GPL-3.0.

## Tính năng

- **Tìm kiếm gộp 2 nguồn**: Deezer + YouTube Music chạy song song, khử trùng;
  truy vấn tiếng Việt ưu tiên kết quả YouTube (nhiều nhạc Việt/remix hơn).
- **Nguồn phát**: YouTube Music (mặc định), Deezer ẩn danh (MP3, FLAC nếu tài khoản HiFi),
  Tidal (tới Hi-Res tuỳ quyền app), Spotify làm catalog rồi khớp audio sang nguồn khác.
  Nguồn ngoài tự fallback về YouTube Music khi không lấy được link phát.
- **Lời bài hát đa nguồn**: Apple Music (timing từng từ) là chính, sau đó
  Musixmatch, NetEase, QQ Music, KuGou, LRCLIB (định dạng lyricsfile), Genius...
- **Xử lý âm thanh**: Equalizer, Reverb (DSP viết bằng Rust — `milyan-core`),
  Music Haptics (rung theo nhạc trên iOS 18+), karaoke tô từng từ.
- Phát tiếp, hàng đợi, tải xuống, playlist import, đồng bộ tài khoản MilYan.

## Cài đặt

IPA build ra là **unsigned** — cần sign trước khi cài:

- **ESign / Sideloadly / AltStore** trên iPhone (cách phổ biến nhất), hoặc
- file `.deb` cho máy đã jailbreak.

Bản mới nhất nằm ở mục **Releases** (tag `dev`).

## Build

Workflow **Build and release** trên GitHub Actions (macos-latest) tự build
Swift + Rust (`milyan-core`, target `aarch64-apple-ios`) rồi đóng gói IPA/deb
và đẩy lên release `dev`. Chạy tay: Actions → Build and release → Run workflow.

## Credits

- **Mochy Music** — realidkroo — https://github.com/realidkroo/mochy-music (GPL-3.0, dự án gốc)
- **MilYan** — MilanVu (github.com/milanvudev), Minhhozhang
- Nguồn bên thứ ba mà app kết nối tới: YouTube Music, Deezer, Tidal, Spotify,
  Apple Music, LRCLIB, Musixmatch, NetEase, QQ Music, KuGou, Genius, YouLy+, SimpMusic.
  MilYan không lưu trữ hay phân phối nội dung của các dịch vụ này.

MilYan là dự án không chính thức, không liên kết với YouTube, Google, Apple
hay bất kỳ dịch vụ nào nó kết nối tới.
