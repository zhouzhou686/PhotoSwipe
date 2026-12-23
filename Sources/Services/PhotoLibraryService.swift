import Foundation
import Photos
import SwiftUI
import UIKit

enum ActionFeedbackStyle {
    case deleted
    case skipped
    case previous
    case organized
    case info
    case error
}

struct ActionBanner: Equatable {
    let id = UUID()
    let message: String
    let icon: String
    let style: ActionFeedbackStyle
}

@MainActor
final class PhotoLibraryService: ObservableObject {
    @Published private(set) var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var assets: [PHAsset] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var albums: [PhotoAlbumItem] = []
    @Published private(set) var monthBuckets: [PhotoMonthBucket] = []
    @Published private(set) var selectedFilter: PhotoFilterMode = .all
    @Published private(set) var allPhotosCount: Int = 0
    @Published private(set) var screenshotsCount: Int = 0
    @Published private(set) var notedPhotosCount: Int = 0
    @Published private(set) var notes: [String: PhotoNoteEntry] = [:]
    @Published private(set) var isLoading: Bool = false
    @Published private(set) var isProcessingAction: Bool = false

    @Published private(set) var deletedCount: Int = 0
    @Published private(set) var organizedCount: Int = 0
    @Published private(set) var skippedCount: Int = 0
    @Published var banner: ActionBanner?

    let imageManager = PHCachingImageManager()
    private var allAssets: [PHAsset] = []
    private let progressStore = ResumeProgressStore()
    private let noteStore = PhotoNoteStore()
    private let calendar = Calendar.current
    private var preheatSize: CGSize = CGSize(width: 900, height: 1400)
    private var bannerDismissTask: Task<Void, Never>?

    init() {
        self.notes = noteStore.loadAll()
    }

    var currentAsset: PHAsset? {
        guard currentIndex >= 0, currentIndex < assets.count else { return nil }
        return assets[currentIndex]
    }

    var nextAsset: PHAsset? {
        let next = currentIndex + 1
        guard next >= 0, next < assets.count else { return nil }
        return assets[next]
    }

    var previousAsset: PHAsset? {
        let prev = currentIndex - 1
        guard prev >= 0, prev < assets.count else { return nil }
        return assets[prev]
    }

    var totalRemainingCount: Int {
        max(0, assets.count - currentIndex)
    }

    var currentPositionNumber: Int {
        min(currentIndex + 1, max(1, assets.count))
    }

    var canGoBack: Bool {
        currentIndex > 0
    }

    var hasAccess: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    // MARK: - Loading & Authorization

    func requestAccessAndLoad() async {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authorizationStatus = status

        switch status {
        case .notDetermined:
            let grantedStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            authorizationStatus = grantedStatus
            if grantedStatus == .authorized || grantedStatus == .limited {
                loadLibrary(restoreSavedFilter: true)
            }
        case .authorized, .limited:
            if allAssets.isEmpty {
                loadLibrary(restoreSavedFilter: true)
            }
        case .denied, .restricted:
            break
        @unknown default:
            break
        }
    }

    func reloadAll() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard hasAccess else { return }
        deletedCount = 0
        organizedCount = 0
        skippedCount = 0
        loadLibrary(restoreSavedFilter: false)
    }

    func loadLibrary(restoreSavedFilter: Bool = true) {
        isLoading = true
        imageManager.stopCachingImagesForAllAssets()

        self.notes = noteStore.loadAll()

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let fetchResult = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        var loadedAssets: [PHAsset] = []
        loadedAssets.reserveCapacity(fetchResult.count)
        fetchResult.enumerateObjects { asset, _, _ in
            loadedAssets.append(asset)
        }

        self.allAssets = loadedAssets
        rebuildMetadataIndex()

        if restoreSavedFilter {
            let savedFilter = progressStore.loadLastFilter()
            switch savedFilter {
            case .month(let id, _):
                if let bucket = monthBuckets.first(where: { $0.id == id }) {
                    selectedFilter = .month(id: bucket.id, title: bucket.title)
                } else {
                    selectedFilter = .all
                }
            default:
                selectedFilter = savedFilter
            }
        }

        applySelectedFilter(restoreProgress: true, notifyResume: restoreSavedFilter)
        self.isLoading = false

        loadAlbums()
    }

    // MARK: - Filters & Navigation

    /// Switches the active filter (All / Screenshots / Noted / Search / Specific Month).
    func selectFilter(_ filter: PhotoFilterMode) {
        guard !isProcessingAction else { return }
        if filter == selectedFilter {
            return
        }
        selectedFilter = filter
        progressStore.saveLastFilter(filter)
        applySelectedFilter(restoreProgress: true, notifyResume: true)
    }

    /// Filters the main card deck by a note keyword query and optionally jumps to a chosen photo.
    func openNoteSearchInDeck(query: String, startingAt assetID: String? = nil) {
        guard !isProcessingAction else { return }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetFilter: PhotoFilterMode = trimmed.isEmpty ? .noted : .noteSearch(query: trimmed)

        selectedFilter = targetFilter
        progressStore.saveLastFilter(targetFilter)
        applySelectedFilter(restoreProgress: false, notifyResume: false)

        if let assetID, let matchIndex = assets.firstIndex(where: { $0.localIdentifier == assetID }) {
            currentIndex = matchIndex
            persistCurrentProgress()
            preheatUpcomingAssets()
        }

        if !trimmed.isEmpty {
            showBanner(
                message: "找到 \(assets.count) 张匹配「\(trimmed)」的照片",
                icon: "magnifyingglass",
                style: .info
            )
        }
    }

    /// Jumps back to the very newest photo in the current filter and updates saved progress.
    func jumpToNewest() {
        guard !assets.isEmpty, !isProcessingAction else { return }
        currentIndex = 0
        persistCurrentProgress()
        preheatUpcomingAssets()
        showBanner(message: "已回到最新一张", icon: "arrow.up.to.line", style: .info)
    }

    // MARK: - Pure-Text Photo Notes & Keyword Search

    func noteText(for asset: PHAsset) -> String {
        notes[asset.localIdentifier]?.text ?? ""
    }

    func hasNote(for asset: PHAsset) -> Bool {
        guard let text = notes[asset.localIdentifier]?.text else { return false }
        return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Saves or clears a pure-text note for a photo without touching or copying the image file.
    func saveNote(_ rawText: String, for asset: PHAsset) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = asset.localIdentifier

        if trimmed.isEmpty {
            let existed = notes.removeValue(forKey: id) != nil
            if existed {
                noteStore.saveAll(notes)
                rebuildNotedCount()
                reconcileNoteFilterAfterEdit(editedAssetID: id)
                showBanner(message: "已清空备注", icon: "note.text", style: .info)
            }
            return
        }

        let entry = PhotoNoteEntry(
            assetIdentifier: id,
            text: trimmed,
            updatedAt: Date().timeIntervalSince1970,
            creationTimestamp: asset.creationDate?.timeIntervalSince1970
        )
        notes[id] = entry
        noteStore.saveAll(notes)
        rebuildNotedCount()
        reconcileNoteFilterAfterEdit(editedAssetID: id)
        showBanner(message: "已保存备注（仅纯文本，不占相册空间）", icon: "note.text", style: .info)
    }

    /// Searches all noted photos by keyword(s). Space-separated keywords use AND matching.
    func matchingNotedAssets(for query: String) -> [(asset: PHAsset, note: PhotoNoteEntry)] {
        let tokens = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0) }

        var results: [(asset: PHAsset, note: PhotoNoteEntry)] = []
        for asset in allAssets {
            guard let entry = notes[asset.localIdentifier], !entry.text.isEmpty else { continue }
            if tokens.isEmpty || tokens.allSatisfy({ entry.text.localizedCaseInsensitiveContains($0) }) {
                results.append((asset, entry))
            }
        }
        return results
    }

    func makeNotesBackupDocument() -> PhotoNotesBackupDocument {
        let payload = noteStore.makeBackupPayload(from: notes)
        return PhotoNotesBackupDocument(payload: payload)
    }

    func importNotesBackup(from url: URL) -> Bool {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let data = try Data(contentsOf: url)
            let importedEntries = try noteStore.decodeBackup(from: data)
            var mergedCount = 0

            for entry in importedEntries {
                let cleanText = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanText.isEmpty else { continue }
                if let existing = notes[entry.assetIdentifier] {
                    if entry.updatedAt >= existing.updatedAt {
                        notes[entry.assetIdentifier] = PhotoNoteEntry(
                            assetIdentifier: entry.assetIdentifier,
                            text: cleanText,
                            updatedAt: entry.updatedAt,
                            creationTimestamp: entry.creationTimestamp
                        )
                        mergedCount += 1
                    }
                } else {
                    notes[entry.assetIdentifier] = PhotoNoteEntry(
                        assetIdentifier: entry.assetIdentifier,
                        text: cleanText,
                        updatedAt: entry.updatedAt,
                        creationTimestamp: entry.creationTimestamp
                    )
                    mergedCount += 1
                }
            }

            noteStore.saveAll(notes)
            rebuildNotedCount()
            if case .noted = selectedFilter {
                applySelectedFilter(restoreProgress: true, notifyResume: false)
            } else if case .noteSearch = selectedFilter {
                applySelectedFilter(restoreProgress: false, notifyResume: false)
            }
            showBanner(message: "已导入 \(mergedCount) 条备注备份", icon: "square.and.arrow.down", style: .info)
            return true
        } catch {
            showBanner(message: "导入失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", style: .error)
            return false
        }
    }

    func notesStorageSummary() -> String {
        let bytes = noteStore.storageSizeBytes()
        let formattedSize = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return "共 \(notedPhotosCount) 条照片备注 · 仅占 \(formattedSize)（不复制原图）"
    }

    // MARK: - Albums & Core Swipe Operations

    func loadAlbums() {
        let collectionsResult = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .albumRegular,
            options: nil
        )

        var items: [PhotoAlbumItem] = []
        collectionsResult.enumerateObjects { collection, _, _ in
            items.append(PhotoAlbumItem(collection: collection))
        }

        // Order albums by most recent photo first, then by title.
        items.sort { lhs, rhs in
            let lDate = lhs.coverAsset?.creationDate ?? .distantPast
            let rDate = rhs.coverAsset?.creationDate ?? .distantPast
            if lDate != rDate {
                return lDate > rDate
            }
            return lhs.title.localizedCompare(rhs.title) == .orderedAscending
        }

        self.albums = items
    }

    /// Executes the iOS system delete confirmation dialog for the current photo.
    /// Does not mutate local arrays until `commitDeletion(of:)` runs after the fly-out animation.
    func performDeleteCurrentAsset() async -> PHAsset? {
        guard let asset = currentAsset, !isProcessingAction else { return nil }
        isProcessingAction = true
        defer { isProcessingAction = false }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets([asset] as NSArray)
            }
            return asset
        } catch let error as NSError {
            // PHPhotosError.userCancelled (code 3072) means the user tapped "Don't Allow / Cancel".
            if error.domain == PHPhotosErrorDomain && error.code == PHPhotosError.userCancelled.rawValue {
                return nil
            }
            showBanner(message: "删除失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", style: .error)
            return nil
        }
    }

    /// Commits a confirmed deletion to local state, cleans up its note, updates counts, and advances.
    func commitDeletion(of asset: PHAsset) {
        let targetID = asset.localIdentifier
        allAssets.removeAll { $0.localIdentifier == targetID }

        if notes.removeValue(forKey: targetID) != nil {
            noteStore.saveAll(notes)
        }

        if currentIndex < assets.count && assets[currentIndex].localIdentifier == targetID {
            assets.remove(at: currentIndex)
        } else if let idx = assets.firstIndex(where: { $0.localIdentifier == targetID }) {
            assets.remove(at: idx)
            if idx < currentIndex {
                currentIndex = max(0, currentIndex - 1)
            }
        }

        rebuildMetadataIndex()
        deletedCount += 1
        persistCurrentProgress()
        preheatUpcomingAssets()
        showBanner(message: "已移入「最近删除」", icon: "trash.fill", style: .deleted)
    }

    /// Skips the current photo without modifying it and moves to the next photo.
    func skipCurrentAsset() {
        guard currentAsset != nil, !isProcessingAction else { return }
        currentIndex += 1
        skippedCount += 1
        persistCurrentProgress()
        preheatUpcomingAssets()
        showBanner(message: "已跳过，暂不处理", icon: "arrow.left.circle.fill", style: .skipped)
    }

    /// Steps back to the previous photo (triggered by swiping right).
    func goBackToPrevious() {
        guard canGoBack, !isProcessingAction else { return }
        currentIndex -= 1
        persistCurrentProgress()
        preheatUpcomingAssets()
        showBanner(message: "已查看上一张", icon: "arrow.uturn.backward.circle.fill", style: .previous)
    }

    /// Shows a subtle hint when swiping right on the newest photo.
    func notifyAlreadyNewest() {
        showBanner(message: "已经是最新的一张照片了", icon: "info.circle.fill", style: .info)
    }

    /// Adds the current photo to an existing album in PhotoKit.
    /// Call `commitOrganize(bannerMessage:icon:)` after the card fly-out animation finishes.
    func performAddCurrentAsset(to album: PhotoAlbumItem) async -> Bool {
        guard let asset = currentAsset, !isProcessingAction else { return false }
        isProcessingAction = true
        defer { isProcessingAction = false }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                guard let request = PHAssetCollectionChangeRequest(for: album.collection) else { return }
                request.addAssets([asset] as NSArray)
            }
            return true
        } catch {
            showBanner(message: "归类失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", style: .error)
            return false
        }
    }

    /// Creates a new album and places the current photo inside it atomically.
    /// Call `commitOrganize(bannerMessage:icon:)` after the card fly-out animation finishes.
    func performCreateAlbumAndAddCurrentAsset(title: String) async -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let asset = currentAsset, !isProcessingAction else { return false }
        isProcessingAction = true
        defer { isProcessingAction = false }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                let createRequest = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: trimmed)
                createRequest.addAssets([asset] as NSArray)
            }
            return true
        } catch {
            showBanner(message: "新建相簿失败：\(error.localizedDescription)", icon: "exclamationmark.triangle.fill", style: .error)
            return false
        }
    }

    /// Advances to the next photo after an organize action completes its fly-out animation.
    func commitOrganize(bannerMessage: String, icon: String) {
        currentIndex += 1
        organizedCount += 1
        persistCurrentProgress()
        loadAlbums()
        preheatUpcomingAssets()
        showBanner(message: bannerMessage, icon: icon, style: .organized)
    }

    /// Restarts browsing from the newest photo of the current filter and resets its saved anchor.
    func restartReview() {
        currentIndex = 0
        skippedCount = 0
        progressStore.clearAnchor(for: selectedFilter)
        preheatUpcomingAssets()
    }

    func requestThumbnail(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFill,
        completion: @escaping (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        return imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: contentMode,
            options: options
        ) { image, _ in
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    // MARK: - Filtering & Resume Helpers

    private func rebuildMetadataIndex() {
        allPhotosCount = allAssets.count

        var screenshotTotal = 0
        var notedTotal = 0
        var orderedKeys: [String] = []
        var counts: [String: Int] = [:]
        var covers: [String: PHAsset] = [:]
        var yearMonths: [String: (year: Int?, month: Int?)] = [:]

        for asset in allAssets {
            if asset.mediaSubtypes.contains(.photoScreenshot) {
                screenshotTotal += 1
            }

            if let entry = notes[asset.localIdentifier], !entry.text.isEmpty {
                notedTotal += 1
            }

            let info = monthKeyAndComponents(for: asset.creationDate)
            if counts[info.key] == nil {
                orderedKeys.append(info.key)
                covers[info.key] = asset
                yearMonths[info.key] = (info.year, info.month)
            }
            counts[info.key, default: 0] += 1
        }

        screenshotsCount = screenshotTotal
        notedPhotosCount = notedTotal
        monthBuckets = orderedKeys.map { key in
            let ym = yearMonths[key] ?? (nil, nil)
            let title: String
            let shortTitle: String
            if let year = ym.year, let month = ym.month {
                title = "\(year)年\(month)月"
                shortTitle = "\(month)月"
            } else {
                title = "未知日期"
                shortTitle = "未知"
            }
            return PhotoMonthBucket(
                id: key,
                year: ym.year,
                month: ym.month,
                title: title,
                shortTitle: shortTitle,
                count: counts[key] ?? 0,
                coverAsset: covers[key]
            )
        }
    }

    private func rebuildNotedCount() {
        var total = 0
        for asset in allAssets {
            if let entry = notes[asset.localIdentifier], !entry.text.isEmpty {
                total += 1
            }
        }
        notedPhotosCount = total
    }

    private func reconcileNoteFilterAfterEdit(editedAssetID: String) {
        switch selectedFilter {
        case .noted:
            if notes[editedAssetID] == nil {
                removeAssetFromActiveDeck(assetID: editedAssetID)
            }
        case .noteSearch(let query):
            let stillMatches = matchesNoteQuery(assetID: editedAssetID, query: query)
            if !stillMatches {
                removeAssetFromActiveDeck(assetID: editedAssetID)
            }
        default:
            break
        }
    }

    private func removeAssetFromActiveDeck(assetID: String) {
        guard let idx = assets.firstIndex(where: { $0.localIdentifier == assetID }) else { return }
        assets.remove(at: idx)
        if idx < currentIndex {
            currentIndex = max(0, currentIndex - 1)
        } else if currentIndex >= assets.count {
            currentIndex = assets.count
        }
        persistCurrentProgress()
        preheatUpcomingAssets()
    }

    private func matchesNoteQuery(assetID: String, query: String) -> Bool {
        guard let text = notes[assetID]?.text, !text.isEmpty else { return false }
        let tokens = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0) }
        guard !tokens.isEmpty else { return true }
        return tokens.allSatisfy { text.localizedCaseInsensitiveContains($0) }
    }

    private func monthKeyAndComponents(for date: Date?) -> (key: String, year: Int?, month: Int?) {
        guard let date else {
            return ("unknown", nil, nil)
        }
        let comps = calendar.dateComponents([.year, .month], from: date)
        guard let year = comps.year, let month = comps.month else {
            return ("unknown", nil, nil)
        }
        let key = String(format: "%04d-%02d", year, month)
        return (key, year, month)
    }

    private func applySelectedFilter(restoreProgress: Bool, notifyResume: Bool) {
        imageManager.stopCachingImagesForAllAssets()

        let filtered: [PHAsset]
        switch selectedFilter {
        case .all:
            filtered = allAssets
        case .screenshots:
            filtered = allAssets.filter { $0.mediaSubtypes.contains(.photoScreenshot) }
        case .noted:
            filtered = allAssets.filter { hasNote(for: $0) }
        case .noteSearch(let query):
            filtered = allAssets.filter { matchesNoteQuery(assetID: $0.localIdentifier, query: query) }
        case .month(let id, _):
            filtered = allAssets.filter { monthKeyAndComponents(for: $0.creationDate).key == id }
        }

        self.assets = filtered

        var targetIndex = 0
        if restoreProgress, let anchor = progressStore.anchor(for: selectedFilter), !filtered.isEmpty {
            if let exactIndex = filtered.firstIndex(where: { $0.localIdentifier == anchor.assetIdentifier }) {
                targetIndex = exactIndex
            } else if let anchorTime = anchor.creationTimestamp {
                // If the saved photo was deleted outside the app, resume at the next older photo.
                if let fallbackIndex = filtered.firstIndex(where: { asset in
                    guard let date = asset.creationDate else { return false }
                    return date.timeIntervalSince1970 <= anchorTime
                }) {
                    targetIndex = fallbackIndex
                }
            }
        }

        self.currentIndex = targetIndex
        preheatUpcomingAssets()

        if notifyResume && targetIndex > 0 {
            showBanner(
                message: "已恢复上次进度（第 \(targetIndex + 1) 张）",
                icon: "clock.arrow.circlepath",
                style: .info
            )
        }
    }

    private func persistCurrentProgress() {
        if let asset = currentAsset {
            progressStore.saveAnchor(for: selectedFilter, asset: asset)
        } else {
            progressStore.clearAnchor(for: selectedFilter)
        }
    }

    private func preheatUpcomingAssets() {
        guard !assets.isEmpty, currentIndex < assets.count else { return }
        let start = max(0, currentIndex - 1)
        let endIndex = min(assets.count, currentIndex + 6)
        let upcoming = Array(assets[start..<endIndex])

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true

        imageManager.startCachingImages(
            for: upcoming,
            targetSize: preheatSize,
            contentMode: .aspectFit,
            options: options
        )
    }

    private func showBanner(message: String, icon: String, style: ActionFeedbackStyle) {
        bannerDismissTask?.cancel()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
            banner = ActionBanner(message: message, icon: icon, style: style)
        }
        bannerDismissTask = Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                banner = nil
            }
        }
    }
}
