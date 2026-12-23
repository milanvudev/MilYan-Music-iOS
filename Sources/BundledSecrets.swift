/// File này được build server ghi đè trước khi build (GitHub Secret SPICY_LYRICS_KEY).
/// Trong repo chỉ chứa chuỗi rỗng — key thật không bao giờ được commit.
enum BundledSecrets {
    static let spicyLyricsKey = ""
}
