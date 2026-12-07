<div align="center">

# 🎵 MilYan

**Ứng dụng nghe nhạc cho iOS — Swift/UIKit, mã nguồn mở**

[![Build](https://github.com/milanvudev/MilYan-Music-iOS/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/milanvudev/MilYan-Music-iOS/actions/workflows/build.yml)
[![License: GPL-3.0](https://img.shields.io/badge/License-GPL--3.0-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/iOS-12%2B-black.svg)](#)
[![Language](https://img.shields.io/badge/Swift-UIKit-orange.svg)](#)
[![Release](https://img.shields.io/github/v/release/milanvudev/MilYan-Music-iOS?label=IPA&color=red)](https://github.com/milanvudev/MilYan-Music-iOS/releases)

<img src="poster.png" alt="MilYan poster" width="100%">

</div>

Ứng dụng nghe nhạc cho iOS, viết bằng Swift/UIKit — bắt đầu từ fork của
[Mochy Music](https://github.com/realidkroo/mochy-music) (github.com/realidkroo/mochy-music).
Dựa trên Mochy Music by realidkroo, giấy phép GPL-3.0.

---

## ✨ Tính năng

- 🔀 **Tìm kiếm gộp nhiều nguồn** — Deezer + YouTube Music chạy song song, khử trùng;
  truy vấn tiếng Việt ưu tiên kết quả YouTube (nhiều nhạc Việt/remix hơn).
- 🌐 **Nguồn phát linh hoạt** — YouTube Music (mặc định), Deezer ẩn danh (MP3, FLAC nếu tài khoản HiFi),
  Tidal (tới Hi-Res tuỳ quyền app), Spotify làm catalog rồi khớp audio sang nguồn khác.
  Nguồn ngoài tự fallback về YouTube Music khi không lấy được link phát.
- 📝 **Lời bài hát đa nguồn** — Apple Music (timing từng từ), Musixmatch, NetEase, QQ Music,
  KuGou (KRC word-level), LRCLIB, Genius… kèm tự căn giờ theo giọng hát và dịch lời.
- 🎧 **Xử lý âm thanh** — Equalizer, Reverb (DSP viết bằng Rust — `milyan-core`),
  Music Haptics (rung theo nhạc trên iOS 18+), karaoke tô từng từ.
- 📚 **Thư viện cá nhân** — Yêu thích, đã tải xuống, playlist, lịch sử nghe,
  đồng bộ tài khoản MilYan (Supabase), sao lưu dữ liệu.
- 🎨 **Giao diện Airy Glass** — sáng/tối, màu nhấn theo bài hát, mini-player, now playing đầy đủ.

## 📦 Cài đặt

IPA build ra là **unsigned** — cần sign trước khi cài:

- **ESign / Sideloadly / AltStore** trên iPhone (cách phổ biến nhất), hoặc
- file `.deb` cho máy đã jailbreak.

👉 **[Tải bản mới nhất](https://github.com/milanvudev/MilYan-Music-iOS/releases)** (tag `dev`)

## 🔨 Build

Workflow **Build and release** trên GitHub Actions (macos-latest) tự build
Swift + Rust (`milyan-core`, target `aarch64-apple-ios`) rồi đóng gói IPA/deb
và đẩy lên release `dev`. Chạy tay: Actions → Build and release → Run workflow.

---

## 🙏 Credits

- **Mochy Music** — realidkroo — https://github.com/realidkroo/mochy-music (GPL-3.0, dự án gốc)
- **MilYan** — MilanVu (github.com/milanvudev), Minhhozhang
- Nguồn bên thứ ba mà app kết nối tới: YouTube Music, Deezer, Tidal, Spotify,
  Apple Music, LRCLIB, Musixmatch, NetEase, QQ Music, KuGou, Genius, YouLy+, SimpMusic.
  MilYan không lưu trữ hay phân phối nội dung của các dịch vụ này.

MilYan là dự án không chính thức, không liên kết với YouTube, Google, Apple
hay bất kỳ dịch vụ nào nó kết nối tới.
