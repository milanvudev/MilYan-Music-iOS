/// File này được build server ghi đè trước khi build (GitHub Secret GROQ_API_KEY).
/// Trong repo chỉ chứa chuỗi rỗng — key thật không bao giờ được commit.
enum BundledSecrets {
    static let groqAPIKey = ""
}
