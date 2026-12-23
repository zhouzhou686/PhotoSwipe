import Foundation
import Photos

/// Represents a calendar month group derived from the user's photo library.
struct PhotoMonthBucket: Identifiable, Hashable {
    /// Stable identifier in `YYYY-MM` format (or `"unknown"` if creationDate is missing).
    let id: String
    let year: Int?
    let month: Int?
    let title: String
    let shortTitle: String
    let count: Int
    let coverAsset: PHAsset?

    static func == (lhs: PhotoMonthBucket, rhs: PhotoMonthBucket) -> Bool {
        lhs.id == rhs.id && lhs.count == rhs.count
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Active quick-filter mode displayed at the top of the organizer.
enum PhotoFilterMode: Equatable, Hashable {
    case all
    case screenshots
    case noted
    case noteSearch(query: String)
    case month(id: String, title: String)

    /// Stable persistence key used to save/restore resume position per filter.
    var storageKey: String {
        switch self {
        case .all:
            return "all"
        case .screenshots:
            return "screenshots"
        case .noted:
            return "noted"
        case .noteSearch(let query):
            return "search_\(query.lowercased())"
        case .month(let id, _):
            return "month_\(id)"
        }
    }

    var displayLabel: String {
        switch self {
        case .all:
            return "全部"
        case .screenshots:
            return "仅截屏"
        case .noted:
            return "有备注"
        case .noteSearch(let query):
            return "搜索「\(query)」"
        case .month(_, let title):
            return title
        }
    }
}

/// Stores the exact photo where the user left off so the app can resume seamlessly.
struct ResumeAnchor: Codable, Equatable {
    let assetIdentifier: String
    let creationTimestamp: TimeInterval?
    let savedAt: TimeInterval
}

/// Persists resume anchors and last selected filter in UserDefaults.
final class ResumeProgressStore {
    private let defaults: UserDefaults
    private let anchorsKey = "PhotoSwipe.resumeAnchors.v1"
    private let lastFilterTypeKey = "PhotoSwipe.lastFilterType.v1"
    private let lastFilterMonthIDKey = "PhotoSwipe.lastFilterMonthID.v1"
    private let lastFilterMonthTitleKey = "PhotoSwipe.lastFilterMonthTitle.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func loadAllAnchors() -> [String: ResumeAnchor] {
        guard let data = defaults.data(forKey: anchorsKey),
              let decoded = try? JSONDecoder().decode([String: ResumeAnchor].self, from: data) else {
            return [:]
        }
        return decoded
    }

    func anchor(for filter: PhotoFilterMode) -> ResumeAnchor? {
        loadAllAnchors()[filter.storageKey]
    }

    func saveAnchor(for filter: PhotoFilterMode, asset: PHAsset?) {
        // Ephemeral search queries don't clutter permanent UserDefaults anchor history.
        if case .noteSearch = filter { return }

        var anchors = loadAllAnchors()
        if let asset {
            anchors[filter.storageKey] = ResumeAnchor(
                assetIdentifier: asset.localIdentifier,
                creationTimestamp: asset.creationDate?.timeIntervalSince1970,
                savedAt: Date().timeIntervalSince1970
            )
        } else {
            anchors.removeValue(forKey: filter.storageKey)
        }

        if let data = try? JSONEncoder().encode(anchors) {
            defaults.set(data, forKey: anchorsKey)
        }
    }

    func clearAnchor(for filter: PhotoFilterMode) {
        saveAnchor(for: filter, asset: nil)
    }

    func saveLastFilter(_ filter: PhotoFilterMode) {
        switch filter {
        case .all:
            defaults.set("all", forKey: lastFilterTypeKey)
        case .screenshots:
            defaults.set("screenshots", forKey: lastFilterTypeKey)
        case .noted:
            defaults.set("noted", forKey: lastFilterTypeKey)
        case .noteSearch:
            // Do not trap user inside an ephemeral keyword search on next app launch.
            break
        case .month(let id, let title):
            defaults.set("month", forKey: lastFilterTypeKey)
            defaults.set(id, forKey: lastFilterMonthIDKey)
            defaults.set(title, forKey: lastFilterMonthTitleKey)
        }
    }

    func loadLastFilter() -> PhotoFilterMode {
        let type = defaults.string(forKey: lastFilterTypeKey) ?? "all"
        switch type {
        case "screenshots":
            return .screenshots
        case "noted":
            return .noted
        case "month":
            if let id = defaults.string(forKey: lastFilterMonthIDKey),
               let title = defaults.string(forKey: lastFilterMonthTitleKey) {
                return .month(id: id, title: title)
            }
            return .all
        default:
            return .all
        }
    }
}
