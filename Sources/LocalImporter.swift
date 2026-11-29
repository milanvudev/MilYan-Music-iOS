import UIKit
import AVFoundation

/// Nhập file nhạc từ app Tệp: sao chép vào thư mục của app, đọc tên/nghệ sĩ/ảnh bìa từ thẻ ID3 và trả về các bài để phát offline.
final class LocalImporter: NSObject, UIDocumentPickerDelegate {
    static let shared = LocalImporter()
    private var completion: (([Song]) -> Void)?

    func present(from vc: UIViewController, completion: @escaping ([Song]) -> Void) {
        self.completion = completion
        let picker = UIDocumentPickerViewController(documentTypes: ["public.audio"], in: .import)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        vc.present(picker, animated: true, completion: nil)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        DispatchQueue.global(qos: .userInitiated).async {
            let songs = urls.compactMap { self.ingest($0) }
            DispatchQueue.main.async {
                self.completion?(songs)
                self.completion = nil
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        completion = nil
    }

    private func ingest(_ url: URL) -> Song? {
        let id = "local-" + UUID().uuidString.lowercased()
        let ext = url.pathExtension.isEmpty ? "m4a" : url.pathExtension.lowercased()
        let dest = Library.downloadsDirectory.appendingPathComponent(id + "." + ext)
        do { try FileManager.default.copyItem(at: url, to: dest) } catch { return nil }

        let asset = AVURLAsset(url: dest)
        var title = url.deletingPathExtension().lastPathComponent
        var artist = ""
        var art: Data?
        for item in asset.commonMetadata {
            guard let key = item.commonKey else { continue }
            if key == .commonKeyTitle, let v = item.stringValue, !v.isEmpty { title = v }
            else if key == .commonKeyArtist, let v = item.stringValue, !v.isEmpty { artist = v }
            else if key == .commonKeyArtwork, let d = item.dataValue { art = d }
        }
        let seconds = CMTimeGetSeconds(asset.duration)
        var durationText: String?
        if seconds.isFinite && seconds > 0 {
            let total = Int(seconds.rounded())
            durationText = String(format: "%d:%02d", total / 60, total % 60)
            DownloadStore.update(id) { $0.duration = seconds }
        }
        var thumb: URL?
        if let art = art, let image = UIImage(data: art), let jpeg = image.jpegData(compressionQuality: 0.85) {
            let coverURL = Library.downloadsDirectory.appendingPathComponent(id + ".jpg")
            if (try? jpeg.write(to: coverURL, options: .atomic)) != nil { thumb = coverURL }
        }
        let shownArtist = artist.isEmpty ? L("Nhạc đã nhập") : artist
        let subtitle = [shownArtist, durationText].compactMap { $0 }.joined(separator: " · ")
        return Song(videoId: id, title: title, artist: shownArtist, subtitle: subtitle, duration: durationText, thumbnailURL: thumb)
    }
}
