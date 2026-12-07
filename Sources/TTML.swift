import UIKit

/// Chọn file .ttml/.xml và nạp lời cho bài đang phát (singleton giữ completion
/// như LocalImporter — delegate của picker là weak nên không cần associated object).
/// Parse dùng TTMLParser có sẵn trong LyricsSources.swift.
final class TTMLImporter: NSObject, UIDocumentPickerDelegate {
    static let shared = TTMLImporter()
    private var videoId = ""
    private var onDone: ((Bool) -> Void)?
    private override init() { super.init() }

    static func present(from presenter: UIViewController, videoId: String,
                        onDone: @escaping (Bool) -> Void) {
        // public.data để bắt cả .ttml (iOS không có UTI riêng cho nó); nội dung
        // vẫn được kiểm tra là XML <tt> trước khi nhận.
        let picker = UIDocumentPickerViewController(documentTypes: ["public.data"], in: .import)
        shared.videoId = videoId
        shared.onDone = onDone
        picker.delegate = shared
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first,
              let xml = try? String(contentsOf: url, encoding: .utf8),
              xml.contains("<tt") else {
            onDone?(false)
            onDone = nil
            return
        }
        let ok = LyricsService.shared.importTTML(xml, for: videoId) != nil
        onDone?(ok)
        onDone = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onDone?(false)
        onDone = nil
    }
}
