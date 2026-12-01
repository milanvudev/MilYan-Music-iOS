# Release notes

## 0.18.21.x (kênh dev)

- **Tìm kiếm**: gộp Deezer + YouTube Music (truy vấn tiếng Việt ưu tiên YouTube);
  nâng giới hạn kết quả (Deezer 100, YouTube thêm trang 2, Spotify 50, Tidal 100).
- **Phát nhạc**: nguồn ngoài (Deezer/Tidal/Spotify) tự fallback về YouTube Music
  khi không lấy được link; hàng đợi khôi phục ở trạng thái tạm dừng (chống crash-loop).
- **Lời bài hát**: Apple Music làm nguồn chính (syllable timing từng từ),
  LRCLIB/lyricsfile xuống phụ; thêm parser định dạng `.lyricsfile.yaml`.
- **Crash fix**: trùng `videoId` trong probe Music Haptics làm văng app khi search.
- **Nguồn nhạc**: Spotify catalog (Client ID/Secret nhúng sẵn — cần tài khoản
  developer có Premium mới dùng được), Deezer ẩn danh không cần đăng nhập.
- Giao diện: màu nhấn tuỳ chọn, EQ, Reverb (DSP Rust), hiệu ứng kính, video nền.
- Đổi tên Mochy → MilYan, bỏ tính năng tự cập nhật.
