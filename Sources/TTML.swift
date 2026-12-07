import Foundation
import UIKit

/// Đọc file TTML (Timed Text Markup Language — định dạng phụ đề của Apple)
/// thành lời bài hát có timing. Hỗ trợ:
/// - `<p begin end>`: một dòng lời, thời gian clock "hh:mm:ss.mmm" / "mm:ss.mmm" / "ss.mmm"
///   hoặc "hh:mm:ss:ff" (frames, theo ttp:frameRate, mặc định 30fps)
/// - `<span begin end>` con trong <p>: timing từng từ (karaoke word-level)
/// - <p> không có span: tự chia đều các từ trong khoảng begin→end
/// - offset âm/`ttp:timeOffset` không hỗ trợ — hiếm gặp trong file lời.
enum TTML {

    static func parse(_ xml: String) -> LyricsResult? {
        let delegate = Parser()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        guard parser.parse() else { return nil }
        let lines = delegate.lines
        guard !lines.isEmpty else { return nil }
        return LyricsResult(synced: lines, plain: nil, source: "TTML")
    }

    /// "hh:mm:ss(.mmm)?", "mm:ss(.mmm)?", "ss(.mmm)?" hoặc "hh:mm:ss:ff".
    static func time(_ raw: String?, frameRate: Double) -> Double? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let body = raw.hasPrefix("-") ? String(raw.dropFirst()) : raw
        let sign: Double = raw.hasPrefix("-") ? -1 : 1
        let parts = body.split(separator: ":", omittingEmptySubsequences: false)
        func num(_ s: Substring) -> Double? {
            let t = s.trimmingCharacters(in: .whitespaces)
            return Double(t)
        }
        switch parts.count {
        case 4:   // hh:mm:ss:ff
            guard let h = num(parts[0]), let m = num(parts[1]),
                  let s = num(parts[2]), let f = num(parts[3]) else { return nil }
            return sign * (h * 3600 + m * 60 + s + f / max(1, frameRate))
        case 3:   // hh:mm:ss(.mmm)
            guard let h = num(parts[0]), let m = num(parts[1]), let s = num(parts[2]) else { return nil }
            return sign * (h * 3600 + m * 60 + s)
        case 2:   // mm:ss(.mmm)
            guard let m = num(parts[0]), let s = num(parts[1]) else { return nil }
            return sign * (m * 60 + s)
        case 1:   // ss(.mmm)
            guard let s = num(parts[0]) else { return nil }
            return sign * s
        default:
            return nil
        }
    }
}

private final class Parser: NSObject, XMLParserDelegate {
    var lines: [LyricLine] = []
    private var frameRate: Double = 30
    private var inP = false
    private var pBegin: Double?
    private var pEnd: Double?
    private var pText = ""
    private var spans: [(s: Double, e: Double, t: String)] = []
    private var inSpan = false
    private var spanBegin: Double?
    private var spanEnd: Double?
    private var spanText = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        switch elementName {
        case "tt":
            if let fr = attributeDict["ttp:frameRate"], let v = Double(fr), v > 0 { frameRate = v }
        case "p":
            inP = true
            pBegin = TTML.time(attributeDict["begin"], frameRate: frameRate)
            pEnd = TTML.time(attributeDict["end"], frameRate: frameRate)
            pText = ""
            spans = []
        case "span" where inP && !inSpan:
            inSpan = true
            spanBegin = TTML.time(attributeDict["begin"], frameRate: frameRate)
            spanEnd = TTML.time(attributeDict["end"], frameRate: frameRate)
            spanText = ""
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inP else { return }
        if inSpan { spanText += string } else { pText += string }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "span" where inSpan:
            inSpan = false
            let t = spanText.trimmingCharacters(in: .whitespacesAndNewlines)
            if let s = spanBegin, let e = spanEnd, !t.isEmpty {
                spans.append((s, e, t))
            }
        case "p" where inP:
            inP = false
            emit()
        default:
            break
        }
    }

    private func emit() {
        let plain = pText.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard let begin = pBegin, begin >= 0 else { return }
        var words: [LyricWord] = []
        var text = plain
        if !spans.isEmpty {
            // Timing từng từ từ <span>.
            words = spans.map { LyricWord(text: $0.t, start: $0.s, end: $0.e) }
            text = spans.map { $0.t }.joined(separator: " ")
            if text.isEmpty { text = plain }
        } else {
            guard !plain.isEmpty else { return }
            // Chia đều các từ trong begin→end (end thiếu thì lấy +4s).
            let end = pEnd ?? begin + 4
            words = LyricCell.synthesizeWords(plain, start: begin, end: max(end, begin + 0.5))
        }
        guard !text.isEmpty else { return }
        lines.append(LyricLine(time: begin, text: text, words: words))
    }
}

/// Chọn file .ttml/.xml và nạp lời cho bài đang phát (singleton giữ completion
/// như LocalImporter — delegate của picker là weak nên không cần associated object).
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
