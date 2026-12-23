import Photos
import SwiftUI
import UIKit

struct NoteEditorSheet: View {
    let asset: PHAsset
    let initialText: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @EnvironmentObject private var libraryService: PhotoLibraryService
    @State private var draftText: String
    @State private var thumbnail: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID
    @FocusState private var isEditorFocused: Bool

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    init(
        asset: PHAsset,
        initialText: String,
        onSave: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.asset = asset
        self.initialText = initialText
        self.onSave = onSave
        self.onCancel = onCancel
        _draftText = State(initialValue: initialText)
    }

    private var trimmedDraft: String {
        draftText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                // Compact photo context header
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.secondary.opacity(0.2))
                        if let thumbnail {
                            Image(uiImage: thumbnail)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                        } else {
                            Image(systemName: "photo")
                                .foregroundColor(.secondary)
                        }
                    }
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        if let date = asset.creationDate {
                            Text(Self.dateFormatter.string(from: date))
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                        } else {
                            Text("当前照片")
                                .font(.subheadline.weight(.semibold))
                        }
                        Text("仅存纯文本索引 · 不复制原图、不影响 iCloud 空间")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                // Multiline editor with placeholder
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(Color(uiColor: .secondarySystemGroupedBackground))

                    if draftText.isEmpty {
                        Text("写下几句备注或批注（例如：地点、人物、用途、关键词）…")
                            .font(.body)
                            .foregroundColor(.secondary.opacity(0.75))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $draftText)
                        .font(.body)
                        .focused($isEditorFocused)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                }
                .frame(minHeight: 150, maxHeight: .infinity)
                .padding(.horizontal, 16)

                HStack {
                    if !initialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button(role: .destructive) {
                            onSave("")
                        } label: {
                            Label("清空备注", systemImage: "trash")
                                .font(.subheadline.weight(.medium))
                        }
                    }

                    Spacer()

                    Text("\(trimmedDraft.count) 字")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(initialText.isEmpty ? "添加照片备注" : "编辑照片备注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        onCancel()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draftText)
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                loadPreview()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    isEditorFocused = true
                }
            }
            .onDisappear {
                if requestID != PHInvalidImageRequestID {
                    libraryService.imageManager.cancelImageRequest(requestID)
                    requestID = PHInvalidImageRequestID
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func loadPreview() {
        requestID = libraryService.requestThumbnail(
            for: asset,
            targetSize: CGSize(width: 140, height: 140),
            contentMode: .aspectFill
        ) { img in
            if let img {
                self.thumbnail = img
            }
        }
    }
}
