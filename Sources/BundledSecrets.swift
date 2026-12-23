/// File này được build server ghi đè trước khi build (GitHub Secrets SPICY_LYRICS_KEY, SPOTIFY_SP_DC).
/// Trong repo chỉ chứa chuỗi rỗng — key thật không bao giờ được commit.
enum BundledSecrets {
    static let spicyLyricsKey = ""
    static let spotifySpDc = ""
    /// Credential Tidal inject lúc build từ GitHub Secrets (rỗng = chưa cấu hình,
    /// runtime ưu tiên giá trị người dùng nhập trong Cài đặt → Keychain).
    static let tidalClientId = ""
    static let tidalClientSecret = ""
}
