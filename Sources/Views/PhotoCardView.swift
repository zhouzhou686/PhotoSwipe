import Photos
import SwiftUI
import UIKit

enum SwipeIntent {
    case none
    case delete    // 上滑：移入回收站
    case skip      // 左滑：暂不处理，下一张
    case previous  // 右滑：查看上一张
    case organize  // 下滑：归入/新建相簿
}

struct PhotoCardView: View {
    let asset: PHAsset
    let intent: SwipeIntent
    let progress: CGFloat
    let isInteractive: Bool
    let canGoBack: Bool
    let noteText: String
    let onTapNote: (() -> Void)?

    @EnvironmentObject private var libraryService: PhotoLibraryService
    @State private var image: UIImage?
    @State private var requestID: PHImageRequestID = PHInvalidImageRequestID

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 HH:mm"
        return formatter
    }()

    private var hasNote: Bool {
        !noteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color(white: 0.1)

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: geometry.size.width, maxHeight: geometry.size.height)
                } else {
                    ProgressView()
                        .tint(.white.opacity(0.8))
                        .scaleEffect(1.2)
                }

                // Bottom metadata gradient overlay
                VStack {
                    Spacer()
                    LinearGradient(
                        colors: [.clear, .black.opacity(hasNote ? 0.82 : 0.7)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: hasNote ? 170 : 118)
                }
                .allowsHitTesting(false)

                // Note 2-line preview + Metadata + Bottom-right Note button
                VStack(alignment: .leading, spacing: 10) {
                    Spacer()

                    if hasNote {
                        Button {
                            onTapNote?()
                        } label: {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "note.text")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.yellow)
                                    .padding(.top, 2)
                                Text(noteText)
                                    .font(.footnote.weight(.medium))
                                    .foregroundColor(.white.opacity(0.95))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(Color.yellow.opacity(0.35), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(!isInteractive)
                    }

                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            if let date = asset.creationDate {
                                Text(Self.dateFormatter.string(from: date))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.white)
                            }
                            HStack(spacing: 8) {
                                Text("\(asset.pixelWidth) × \(asset.pixelHeight)")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.white.opacity(0.75))

                                if asset.mediaSubtypes.contains(.photoLive) {
                                    Label("实况", systemImage: "livephoto")
                                        .font(.caption2.weight(.medium))
                                        .foregroundColor(.white.opacity(0.9))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }

                                if asset.mediaSubtypes.contains(.photoScreenshot) {
                                    Text("截屏")
                                        .font(.caption2.weight(.medium))
                                        .foregroundColor(.white.opacity(0.9))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(.ultraThinMaterial, in: Capsule())
                                }

                                if asset.isFavorite {
                                    Image(systemName: "heart.fill")
                                        .font(.caption)
                                        .foregroundColor(.pink)
                                }
                            }
                        }

                        Spacer(minLength: 8)

                        // Bottom-right Note Button
                        if isInteractive {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onTapNote?()
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: hasNote ? "pencil" : "note.text.badge.plus")
                                        .font(.caption.weight(.semibold))
                                    Text(hasNote ? "编辑备注" : "备注")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundColor(hasNote ? .black : .white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    hasNote ? Color.yellow : Color.black.opacity(0.55),
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            hasNote ? Color.yellow : Color.white.opacity(0.28),
                                            lineWidth: 1
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)

                // Directional swipe feedback overlay
                if isInteractive && intent != .none && progress > 0.08 {
                    swipeOverlay
                        .opacity(min(1, Double(progress * 1.25)))
                        .allowsHitTesting(false)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: isInteractive && progress > 0.15 ? 2.5 : 1)
            )
            .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 10)
            .onAppear {
                loadImage(for: geometry.size)
            }
            .onChange(of: asset.localIdentifier) { _ in
                image = nil
                loadImage(for: geometry.size)
            }
            .onDisappear {
                cancelPendingRequest()
            }
        }
    }

    private var borderColor: Color {
        guard isInteractive, progress > 0.15 else {
            return Color.white.opacity(0.12)
        }
        switch intent {
        case .delete:
            return Color.red.opacity(min(0.95, Double(progress)))
        case .skip:
            return Color.orange.opacity(min(0.9, Double(progress)))
        case .previous:
            return (canGoBack ? Color.green : Color.gray).opacity(min(0.9, Double(progress)))
        case .organize:
            return Color.blue.opacity(min(0.95, Double(progress)))
        case .none:
            return Color.white.opacity(0.12)
        }
    }

    @ViewBuilder
    private var swipeOverlay: some View {
        switch intent {
        case .delete:
            ZStack {
                Color.red.opacity(0.22 * Double(progress))
                VStack(spacing: 10) {
                    Image(systemName: "trash.fill")
                        .font(.system(size: 38, weight: .bold))
                    Text("松手移入回收站")
                        .font(.headline.weight(.bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .background(Color.red.opacity(0.88), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .red.opacity(0.4), radius: 12)
            }

        case .skip:
            ZStack(alignment: .topTrailing) {
                Color.orange.opacity(0.12 * Double(progress))
                HStack(spacing: 8) {
                    Image(systemName: "arrow.left")
                        .font(.headline.weight(.bold))
                    Text("暂不处理")
                        .font(.headline.weight(.bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.9), in: Capsule())
                .padding(20)
            }

        case .previous:
            ZStack(alignment: .topLeading) {
                (canGoBack ? Color.green : Color.gray).opacity(0.14 * Double(progress))
                HStack(spacing: 8) {
                    Image(systemName: canGoBack ? "arrow.uturn.backward" : "nosign")
                        .font(.headline.weight(.bold))
                    Text(canGoBack ? "看上一张" : "已是最新一张")
                        .font(.headline.weight(.bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background((canGoBack ? Color.green : Color.gray).opacity(0.9), in: Capsule())
                .padding(20)
            }

        case .organize:
            ZStack {
                Color.blue.opacity(0.20 * Double(progress))
                VStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 38, weight: .bold))
                    Text("松手归入相簿")
                        .font(.headline.weight(.bold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 18)
                .background(Color.blue.opacity(0.9), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .blue.opacity(0.4), radius: 12)
            }

        case .none:
            EmptyView()
        }
    }

    private func loadImage(for viewSize: CGSize) {
        cancelPendingRequest()
        let scale = UIScreen.main.scale
        let pixelWidth = max(viewSize.width * scale, 600)
        let pixelHeight = max(viewSize.height * scale, 800)
        let targetSize = CGSize(width: pixelWidth, height: pixelHeight)

        requestID = libraryService.requestThumbnail(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit
        ) { loaded in
            if let loaded {
                self.image = loaded
            }
        }
    }

    private func cancelPendingRequest() {
        if requestID != PHInvalidImageRequestID {
            libraryService.imageManager.cancelImageRequest(requestID)
            requestID = PHInvalidImageRequestID
        }
    }
}
