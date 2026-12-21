import Photos
import SwiftUI
import UIKit

struct AlbumPickerSheet: View {
    let onSelectAlbum: (PhotoAlbumItem) -> Void
    let onCreateAlbum: (String) -> Void
    let onCancel: () -> Void

    @EnvironmentObject private var libraryService: PhotoLibraryService
    @State private var searchText: String = ""
    @State private var isCreatingNewAlbum: Bool = false
    @State private var newAlbumTitle: String = ""
    @FocusState private var isTitleFocused: Bool

    private var filteredAlbums: [PhotoAlbumItem] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return libraryService.albums }
        return libraryService.albums.filter {
            $0.title.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if isCreatingNewAlbum {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: "folder.badge.plus")
                                    .font(.title3)
                                    .foregroundColor(.accentColor)
                                TextField("输入新相簿名称（如：旅行、美食）", text: $newAlbumTitle)
                                    .focused($isTitleFocused)
                                    .submitLabel(.done)
                                    .onSubmit {
                                        submitNewAlbum()
                                    }
                            }

                            HStack(spacing: 10) {
                                Button("取消") {
                                    withAnimation {
                                        isCreatingNewAlbum = false
                                        newAlbumTitle = ""
                                    }
                                }
                                .buttonStyle(.bordered)
                                .tint(.secondary)

                                Button {
                                    submitNewAlbum()
                                } label: {
                                    Text("创建并归入此照片")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(newAlbumTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                        }
                        .padding(.vertical, 6)
                    } else {
                        Button {
                            withAnimation {
                                isCreatingNewAlbum = true
                            }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                isTitleFocused = true
                            }
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.18))
                                        .frame(width: 48, height: 48)
                                    Image(systemName: "plus")
                                        .font(.title3.weight(.semibold))
                                        .foregroundColor(.accentColor)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("新建相簿")
                                        .font(.headline)
                                        .foregroundColor(.accentColor)
                                    Text("创建一个新相簿并立刻放入这张照片")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section(header: Text("已有相簿（\(filteredAlbums.count)）")) {
                    if filteredAlbums.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.title2)
                                .foregroundColor(.secondary)
                            Text(searchText.isEmpty ? "还没有自定义相簿，点击上方「新建相簿」吧" : "未找到匹配的相簿")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    } else {
                        ForEach(filteredAlbums) { album in
                            Button {
                                onSelectAlbum(album)
                            } label: {
                                HStack(spacing: 14) {
                                    AlbumCoverThumbnail(asset: album.coverAsset)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(album.title)
                                            .font(.body.weight(.medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)
                                        Text("\(album.assetCount) 张照片")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary.opacity(0.6))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("归类到相簿")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索已有相簿")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        onCancel()
                    }
                }
            }
            .onAppear {
                libraryService.loadAlbums()
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submitNewAlbum() {
        let trimmed = newAlbumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onCreateAlbum(trimmed)
    }
}

private struct AlbumCoverThumbnail: View {
    let asset: PHAsset?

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
        .frame(width: 48, height: 48)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onAppear {
            guard let asset else { return }
            requestID = libraryService.requestThumbnail(
                for: asset,
                targetSize: CGSize(width: 144, height: 144),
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
