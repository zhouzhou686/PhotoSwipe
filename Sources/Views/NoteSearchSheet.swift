import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NoteSearchSheet: View {
    let initialQuery: String
    let onApplySearch: (String, String?) -> Void
    let onCancel: () -> Void

    @EnvironmentObject private var libraryService: PhotoLibraryService
    @State private var query: String
    @State private var isExportingBackup: Bool = false
    @State private var isImportingBackup: Bool = false
    @State private var backupDocument: PhotoNotesBackupDocument?

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    init(
        initialQuery: String = "",
        onApplySearch: @escaping (String, String?) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initialQuery = initialQuery
        self.onApplySearch = onApplySearch
        self.onCancel = onCancel
        _query = State(initialValue: initialQuery)
    }

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var results: [(asset: PHAsset, note: PhotoNoteEntry)] {
        libraryService.matchingNotedAssets(for: query)
    }

    var body: some View {
        NavigationStack {
            List {
                // Storage transparency & backup summary
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "externaldrive.badge.checkmark")
                            .foregroundColor(.green)
                        Text(libraryService.notesStorageSummary())
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    if !trimmedQuery.isEmpty && !results.isEmpty {
                        Button {
                            onApplySearch(trimmedQuery, nil)
                        } label: {
                            HStack {
                                Image(systemName: "rectangle.stack")
                                Text("在主界面滑动整理这 \(results.count) 张匹配照片")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "arrow.right")
                                    .font(.caption.weight(.bold))
                            }
                            .foregroundColor(.accentColor)
                        }
                    }
                }

                Section(header: Text(trimmedQuery.isEmpty ? "全部有备注的照片（\(results.count)）" : "搜索结果（\(results.count)）")) {
                    if results.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: trimmedQuery.isEmpty ? "note.text" : "magnifyingglass")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text(trimmedQuery.isEmpty
                                 ? "还没有写过备注。浏览照片时点右下角「备注」即可记录几句话。"
                                 : "没有找到包含「\(trimmedQuery)」的备注")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                    } else {
                        ForEach(results, id: \.asset.localIdentifier) { item in
                            Button {
                                onApplySearch(trimmedQuery, item.asset.localIdentifier)
                            } label: {
                                HStack(alignment: .top, spacing: 12) {
                                    NoteSearchThumbnail(asset: item.asset)

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(item.note.text)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(3)
                                            .multilineTextAlignment(.leading)

                                        if let date = item.asset.creationDate {
                                            Text(Self.dateFormatter.string(from: date))
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }

                                    Spacer(minLength: 4)

                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary.opacity(0.6))
                                        .padding(.top, 4)
                                }
                                .padding(.vertical, 3)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("按关键词搜备注")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(
                text: $query,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: "输入关键词（空格可分隔多个词）"
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        onCancel()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            backupDocument = libraryService.makeNotesBackupDocument()
                            isExportingBackup = true
                        } label: {
                            Label("导出备注备份 (.json)", systemImage: "square.and.arrow.up")
                        }

                        Button {
                            isImportingBackup = true
                        } label: {
                            Label("从备份恢复备注 (.json)", systemImage: "square.and.arrow.down")
                        }
                    } label: {
                        Label("备份", systemImage: "ellipsis.circle")
                    }
                }
            }
            .fileExporter(
                isPresented: $isExportingBackup,
                document: backupDocument,
                contentType: .json,
                defaultFilename: "PhotoSwipe-notes-backup"
            ) { result in
                if case .failure = result {
                    // User cancelled or system error; no crash.
                }
            }
            .fileImporter(
                isPresented: $isImportingBackup,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let firstURL = urls.first {
                    _ = libraryService.importNotesBackup(from: firstURL)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct NoteSearchThumbnail: View {
    let asset: PHAsset

    @EnvironmentObject private var libraryService: PhotoLibraryService
    @State private var thumbnail: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.secondary.opacity(0.2))

            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "photo")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
        }
        .frame(width: 54, height: 54)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear {
            requestID = libraryService.requestThumbnail(
                for: asset,
                targetSize: CGSize(width: 162, height: 162),
                contentMode: .aspectFill
            ) { image in
                if let image {
                    self.thumbnail = image
                }
            }
        }
        .onDisappear {
            if requestID != PHInvalidImageRequestID {
                libraryService.imageManager.cancelImageRequest(requestID)
                requestID = PHInvalidImageRequestID
            }
        }
    }
}
