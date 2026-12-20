import UIKit

/// Một thẻ tâm trạng/thể loại từ YouTube Music (browseId "FEmusic_moods_and_genres") —
/// cùng nguồn dữ liệu SimpMusic dùng cho phần gợi ý trang chủ.
struct MoodEntry {
    let title: String
    let browseId: String
    let params: String?
    /// Màu nhấn YouTube trả về (ARGB). 0 = không có → dùng màu mặc định của app.
    let stripeColor: UInt32

    var uiColor: UIColor {
        guard stripeColor != 0 else { return Theme.accent }
        let r = CGFloat((stripeColor >> 16) & 0xFF) / 255
        let g = CGFloat((stripeColor >> 8) & 0xFF) / 255
        let b = CGFloat(stripeColor & 0xFF) / 255
        let a = CGFloat((stripeColor >> 24) & 0xFF) / 255
        return UIColor(red: r, green: g, blue: b, alpha: a > 0 ? a : 1)
    }
}

/// Một hàng thẻ mood (YouTube chia theo nhóm: "Tâm trạng", "Thể loại", "Khoảnh khắc"…).
struct MoodGroup: Codable {
    let title: String
    let items: [MoodEntryCodable]
}

/// Bản Codable của MoodEntry để cache xuống UserDefaults.
struct MoodEntryCodable: Codable {
    let title: String
    let browseId: String
    let params: String?
    let stripeColor: UInt32

    var entry: MoodEntry {
        MoodEntry(title: title, browseId: browseId, params: params, stripeColor: stripeColor)
    }
}

extension InnerTube {
    /// Tâm trạng & thể loại — cùng endpoint SimpMusic gọi (browseId FEmusic_moods_and_genres,
    /// client WEB_REMIX). Trả về các nhóm thẻ màu theo đúng thứ tự YouTube gửi.
    func moodsAndGenres(completion: @escaping (Result<[MoodGroup], Error>) -> Void) {
        music("browse", extra: ["browseId": "FEmusic_moods_and_genres"]) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                // Client/version khác nhau có thể xếp sectionListRenderer ở path khác nhau —
                // duyệt cả cây, gom mọi node có gridRenderer (mỗi node = 1 nhóm thẻ mood).
                var grids: [[String: Any]] = []
                InnerTube.collectGrids(json, into: &grids)
                var groups: [MoodGroup] = []
                for grid in grids {
                    guard let itemsNode = grid["items"] as? [[String: Any]] else { continue }
                    let title = InnerTube.runsText(InnerTube.dig(grid, ["header", "gridHeaderRenderer", "title"]))
                    var items: [MoodEntryCodable] = []
                    for node in itemsNode {
                        guard let r = node["musicNavigationButtonRenderer"] as? [String: Any],
                              let endpoint = InnerTube.dig(r, ["clickCommand", "browseEndpoint"]) as? [String: Any],
                              let browseId = endpoint["browseId"] as? String, !browseId.isEmpty else { continue }
                        let title = InnerTube.runsText(r["buttonText"])
                        guard !title.isEmpty else { continue }
                        let color = (InnerTube.dig(r, ["solid", "leftStripeColor"]) as? NSNumber)?.uint32Value ?? 0
                        items.append(MoodEntryCodable(title: title, browseId: browseId,
                                                      params: endpoint["params"] as? String,
                                                      stripeColor: color))
                    }
                    if !items.isEmpty {
                        groups.append(MoodGroup(title: title, items: items))
                    }
                }
                if groups.isEmpty {
                    completion(.failure(MochyError.badResponse(L("Không đọc được mục tâm trạng"))))
                } else {
                    completion(.success(groups))
                }
            }
        }
    }

    /// Mở một thẻ mood: browse theo browseId+params rồi dựng các kệ bài hát.
    /// Trả shelves; nếu trang chỉ có list bài (không chia kệ) thì gói thành 1 shelf.
    func moodPage(browseId: String, params: String?, completion: @escaping (Result<(title: String, shelves: [Shelf]), Error>) -> Void) {
        var extra: [String: Any] = ["browseId": browseId]
        if let params = params, !params.isEmpty { extra["params"] = params }
        music("browse", extra: extra) { result in
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let json):
                var title = ""
                if let header = InnerTube.findHeader(json) { title = InnerTube.runsText(header["title"]) }
                var shelves = InnerTube.parseShelves(json)
                if shelves.isEmpty {
                    let songs = InnerTube.parseSongs(json)
                    if !songs.isEmpty {
                        shelves = [Shelf(title: title.isEmpty ? L("Bài hát") : title, songs: songs)]
                    }
                }
                if shelves.isEmpty {
                    completion(.failure(MochyError.badResponse(L("Không có bài nào trong mục này"))))
                } else {
                    completion(.success((title, shelves)))
                }
            }
        }
    }
}

/// Gộp mọi nhóm mood thành danh sách phẳng (khử trùng browseId+params) — hàng chip chọn nhanh.
extension Array where Element == MoodGroup {
    func flattenedMoodEntries(limit: Int = 24) -> [MoodEntry] {
        var seen = Set<String>()
        var out: [MoodEntry] = []
        for group in self {
            for item in group.items {
                let e = item.entry
                let key = e.browseId + "|" + (e.params ?? "")
                if seen.insert(key).inserted {
                    out.append(e)
                    if out.count >= limit { return out }
                }
            }
        }
        return out
    }
}

/// Cache nhóm mood trong UserDefaults — vẽ ngay lần mở sau, refresh nền sau.
enum MoodCache {
    private static let key = "moods.genres.v1"

    static func load() -> [MoodGroup] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let groups = try? JSONDecoder().decode([MoodGroup].self, from: data) else { return [] }
        return groups
    }

    static func save(_ groups: [MoodGroup]) {
        guard let data = try? JSONEncoder().encode(groups) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
