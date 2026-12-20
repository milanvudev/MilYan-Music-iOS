import Foundation
import UIKit

/// Sao lưu tự động ra NGOÀI container app (Tệp / iCloud Drive) qua security-scoped bookmark.
/// iOS xoá toàn bộ dữ liệu app khi gỡ app — chỉ có file trong Tệp mới sống sót.
/// Người dùng chọn chỗ lưu một lần (Cài đặt → Sao lưu tự động lên Tệp); từ đó app tự
/// ghi đè file đó mỗi khi dữ liệu đổi, và tự khôi phục một lần sau khi cài lại app.
/// Lưu ý: cookie đăng nhập Google nằm trong Keychain nên KHÔNG được sao lưu —
/// sau khi cài lại vẫn phải đăng nhập lại một lần.
enum AutoBackup {
    private static let bookmarkKey = "autobackup.bookmark.v1"
    private static let restoredKey = "autobackup.restored.v1"
    private static let kcBookmarkKey = "autobackup.bookmark"
    private static let fileName = "MilYan-tu-dong.json"
    /// Chống ghi file quá dày — tối đa một lần mỗi 60 giây trong phiên chạy.
    private static var lastSync = Date.distantPast

    static var isEnabled: Bool {
        UserDefaults.standard.data(forKey: bookmarkKey) != nil
    }

    // MARK: - Truy cập file qua bookmark

    /// Mở file backup (nếu bookmark còn hiệu lực), chạy `body`, rồi đóng security scope.
    private static func withFile<T>(_ body: (URL) -> T?) -> T? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [],
                                 relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil }
        defer { url.stopAccessingSecurityScopedResource() }
        return body(url)
    }

    /// Ghi bản sao lưu hiện tại đè lên file trong Tệp. Trả false nếu chưa chọn chỗ lưu.
    @discardableResult
    static func sync() -> Bool {
        guard Date().timeIntervalSince(lastSync) > 60,
              let data = BackupManager.envelopeData() else { return false }
        let ok = withFile { url in
            try? data.write(to: url, options: .atomic)
            return true
        } ?? false
        if ok { lastSync = Date() }
        return ok
    }

    // MARK: - Chọn chỗ lưu

    /// Mở bộ chọn Tệp: user chọn nơi lưu (iCloud Drive / On My iPhone…). File kết quả
    /// trở thành bản sao lưu tự động — app ghi đè nó mỗi lần dữ liệu đổi.
    static func chooseLocation(from presenter: UIViewController, completion: @escaping (Bool) -> Void) {
        // Xuất một file tạm chứa backup hiện tại; picker "export" sẽ cho user đặt chỗ lưu.
        guard let data = BackupManager.envelopeData() else { completion(false); return }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        guard (try? data.write(to: tmp, options: .atomic)) != nil else { completion(false); return }

        // init(url:in:) + .moveToService: hộp "Di chuyển tới" cho user chọn
        // iCloud Drive / On My iPhone — API tương thích iOS 12 (forExporting chỉ có từ iOS 14).
        // File tmp bị move đi cũng không sao — app luôn ghi lại file mới mỗi lần sync.
        let picker = UIDocumentPickerViewController(url: tmp, in: .moveToService)
        let delegate = AutoBackupPicker { url in
            guard let url = url else { completion(false); return }
            completion(adopt(url))
        }
        picker.delegate = delegate
        // delegate của picker là weak — phải giữ sống tới khi picker đóng.
        objc_setAssociatedObject(picker, &AutoBackupPicker.retainKey, delegate, .OBJC_ASSOCIATION_RETAIN)
        if let popover = picker.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1, height: 1)
        }
        presenter.present(picker, animated: true)
    }

    /// Nhận file user vừa chọn làm bản sao lưu tự động: ghi bookmark + đẩy dữ liệu mới nhất vào.
    private static func adopt(_ url: URL) -> Bool {
        guard url.startAccessingSecurityScopedResource() else { return false }
        defer { url.stopAccessingSecurityScopedResource() }
        guard let data = BackupManager.envelopeData(),
              (try? data.write(to: url, options: .atomic)) != nil else { return false }
        guard let bookmark = try? url.bookmarkData(options: [],
                                                  includingResourceValuesForKeys: nil,
                                                  relativeTo: nil) else { return false }
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        // Keychain sống sót qua việc xoá app — UserDefaults thì không. Không có bước này
        // thì sau khi cài lại app mất bookmark → auto-restore không bao giờ chạy.
        Keychain.set(bookmark.base64EncodedString(), for: kcBookmarkKey)
        lastSync = Date()
        return true
    }

    /// Gọi lúc khởi động, trước restoreIfNeeded: app vừa cài lại thì UserDefaults trống,
    /// lấy bookmark từ Keychain về để auto-restore và auto-sync chạy tiếp.
    static func recoverBookmarkIfNeeded() {
        if let data = UserDefaults.standard.data(forKey: bookmarkKey) {
            // Bản cũ chỉ lưu bookmark trong UserDefaults — chép sang Keychain một lần
            // để lần cài lại app tới không mất chỗ lưu.
            if Keychain.get(kcBookmarkKey) == nil {
                Keychain.set(data.base64EncodedString(), for: kcBookmarkKey)
            }
            return
        }
        guard let encoded = Keychain.get(kcBookmarkKey),
              let data = Data(base64Encoded: encoded) else { return }
        UserDefaults.standard.set(data, forKey: bookmarkKey)
    }

    /// Tắt sao lưu tự động (giữ file trong Tệp, chỉ app ngừng ghi).
    static func disable() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        Keychain.set(nil, for: kcBookmarkKey)
    }

    // MARK: - Khôi phục sau khi cài lại app

    /// Gọi một lần mỗi lần cài app: nếu có bookmark và file backup còn đó thì gộp dữ liệu về.
    /// Chỉ thử khi cờ "đã khôi phục" chưa bật — cài lại app xoá cờ này nên sẽ tự chạy lại.
    static func restoreIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: restoredKey), isEnabled else { return }
        let restored = withFile { url -> Bool in
            // File trống/hỏng thì vẫn coi như xong — không retry mãi.
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return true }
            if case .success = BackupManager.restore(from: url) { return true }
            return false
        } ?? false
        if restored {
            UserDefaults.standard.set(true, forKey: restoredKey)
            NotificationCenter.default.post(name: .libraryChanged, object: nil)
        }
    }
}

/// Delegate giữ chỗ cho UIDocumentPickerViewController của AutoBackup.
private final class AutoBackupPicker: NSObject, UIDocumentPickerDelegate {
    static var retainKey: UInt8 = 0
    var onPick: (URL?) -> Void

    init(onPick: @escaping (URL?) -> Void) {
        self.onPick = onPick
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        onPick(urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        onPick(nil)
    }
}
