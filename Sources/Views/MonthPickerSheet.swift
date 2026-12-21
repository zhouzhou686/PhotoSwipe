import Photos
import SwiftUI
import UIKit

struct MonthPickerSheet: View {
    let onSelectMonth: (PhotoMonthBucket) -> Void
    let onSelectAll: () -> Void
    let onCancel: () -> Void

    @EnvironmentObject private var libraryService: PhotoLibraryService

    private var groupedByYear: [(yearLabel: String, buckets: [PhotoMonthBucket])] {
        var order: [String] = []
        var map: [String: [PhotoMonthBucket]] = [:]

        for bucket in libraryService.monthBuckets {
            let yearLabel = bucket.year.map { "\($0)年" } ?? "未知年份"
            if map[yearLabel] == nil {
                order.append(yearLabel)
            }
            map[yearLabel, default: []].append(bucket)
        }

        return order.map { ($0, map[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                if case .month = libraryService.selectedFilter {
                    Section {
                        Button {
                            onSelectAll()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "photo.on.rectangle.angled")
                                    .foregroundColor(.accentColor)
                                Text("查看全部照片（\(libraryService.allPhotosCount) 张）")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.accentColor)
                                Spacer()
                            }
                        }
                    }
                }

                if libraryService.monthBuckets.isEmpty {
                    Section {
                        Text("相册里还没有可按月份分组的照片")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 20)
                    }
                } else {
                    ForEach(groupedByYear, id: \.yearLabel) { group in
                        Section(header: Text(group.yearLabel)) {
                            ForEach(group.buckets) { bucket in
                                let isSelected: Bool = {
                                    if case .month(let id, _) = libraryService.selectedFilter {
                                        return id == bucket.id
                                    }
                                    return false
                                }()

                                Button {
                                    onSelectMonth(bucket)
                                } label: {
                                    HStack(spacing: 14) {
                                        MonthCoverThumbnail(asset: bucket.coverAsset)

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(bucket.title)
                                                .font(.body.weight(.medium))
                                                .foregroundColor(.primary)
                                            Text("\(bucket.count) 张照片")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }

                                        Spacer()

                                        if isSelected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundColor(.accentColor)
                                        } else {
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.semibold))
                                                .foregroundColor(.secondary.opacity(0.6))
                                        }
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("按月份跳转")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") {
                        onCancel()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct MonthCoverThumbnail: View {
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
                Image(systemName: "calendar")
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
