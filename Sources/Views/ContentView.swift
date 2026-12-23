import Photos
import SwiftUI
import UIKit

struct ContentView: View {
    @EnvironmentObject private var libraryService: PhotoLibraryService

    @State private var dragOffset: CGSize = .zero
    @State private var hasTriggeredHaptic: Bool = false
    @State private var isShowingAlbumPicker: Bool = false
    @State private var isShowingMonthPicker: Bool = false
    @State private var isShowingNoteEditor: Bool = false
    @State private var isShowingNoteSearch: Bool = false
    @State private var isAnimatingOut: Bool = false

    private let horizontalThreshold: CGFloat = 100
    private let verticalThreshold: CGFloat = 110

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if !libraryService.hasAccess {
                permissionView
            } else if libraryService.isLoading {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.2)
                    Text("正在按时间倒序加载相册...")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.75))
                }
            } else {
                organizerShellView
            }

            // Floating feedback toast banner
            if let banner = libraryService.banner {
                VStack {
                    bannerView(banner)
                        .padding(.top, 96)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .allowsHitTesting(false)
            }
        }
        .task {
            await libraryService.requestAccessAndLoad()
        }
        .sheet(isPresented: $isShowingAlbumPicker, onDismiss: {
            if !isAnimatingOut {
                resetCardPosition()
            }
        }) {
            AlbumPickerSheet(
                onSelectAlbum: { album in
                    handleSelectAlbum(album)
                },
                onCreateAlbum: { title in
                    handleCreateAlbum(title: title)
                },
                onCancel: {
                    isShowingAlbumPicker = false
                    resetCardPosition()
                }
            )
            .environmentObject(libraryService)
        }
        .sheet(isPresented: $isShowingMonthPicker) {
            MonthPickerSheet(
                onSelectMonth: { bucket in
                    isShowingMonthPicker = false
                    dragOffset = .zero
                    libraryService.selectFilter(.month(id: bucket.id, title: bucket.title))
                },
                onSelectAll: {
                    isShowingMonthPicker = false
                    dragOffset = .zero
                    libraryService.selectFilter(.all)
                },
                onCancel: {
                    isShowingMonthPicker = false
                }
            )
            .environmentObject(libraryService)
        }
        .sheet(isPresented: $isShowingNoteEditor) {
            if let currentAsset = libraryService.currentAsset {
                NoteEditorSheet(
                    asset: currentAsset,
                    initialText: libraryService.noteText(for: currentAsset),
                    onSave: { newText in
                        isShowingNoteEditor = false
                        libraryService.saveNote(newText, for: currentAsset)
                    },
                    onCancel: {
                        isShowingNoteEditor = false
                    }
                )
                .environmentObject(libraryService)
            }
        }
        .sheet(isPresented: $isShowingNoteSearch) {
            let activeQuery: String = {
                if case .noteSearch(let q) = libraryService.selectedFilter {
                    return q
                }
                return ""
            }()
            NoteSearchSheet(
                initialQuery: activeQuery,
                onApplySearch: { query, targetAssetID in
                    isShowingNoteSearch = false
                    dragOffset = .zero
                    libraryService.openNoteSearchInDeck(query: query, startingAt: targetAssetID)
                },
                onCancel: {
                    isShowingNoteSearch = false
                }
            )
            .environmentObject(libraryService)
        }
    }

    // MARK: - Main Organizer Shell (Header + Quick Filter Bar + Deck/Empty)

    private var underCardAsset: PHAsset? {
        if currentIntent == .previous, let prev = libraryService.previousAsset {
            return prev
        }
        return libraryService.nextAsset
    }

    private var organizerShellView: some View {
        VStack(spacing: 10) {
            headerBar
            quickFilterBar

            if libraryService.authorizationStatus == .limited {
                limitedAccessBanner
            }

            if let currentAsset = libraryService.currentAsset {
                // Photo card deck
                ZStack {
                    if let peekAsset = underCardAsset {
                        PhotoCardView(
                            asset: peekAsset,
                            intent: .none,
                            progress: 0,
                            isInteractive: false,
                            canGoBack: libraryService.canGoBack,
                            noteText: libraryService.noteText(for: peekAsset),
                            onTapNote: nil
                        )
                        .id("peek-\(peekAsset.localIdentifier)")
                        .scaleEffect(0.94 + min(0.06, swipeProgress * 0.06))
                        .opacity(0.55 + min(0.45, Double(swipeProgress) * 0.45))
                        .allowsHitTesting(false)
                    }

                    PhotoCardView(
                        asset: currentAsset,
                        intent: currentIntent,
                        progress: swipeProgress,
                        isInteractive: true,
                        canGoBack: libraryService.canGoBack,
                        noteText: libraryService.noteText(for: currentAsset),
                        onTapNote: {
                            isShowingNoteEditor = true
                        }
                    )
                    .id(currentAsset.localIdentifier)
                    .offset(dragOffset)
                    .rotationEffect(.degrees(Double(dragOffset.width / 22)))
                    .gesture(swipeGesture)
                    .disabled(libraryService.isProcessingAction || isAnimatingOut)
                }
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                bottomControlBar
            } else {
                Spacer()
                completedView
                Spacer()
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 12)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("相册整理")
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)

                if libraryService.assets.isEmpty {
                    Text("\(libraryService.selectedFilter.displayLabel) · 0 张")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.65))
                } else {
                    Text("第 \(libraryService.currentPositionNumber)/\(libraryService.assets.count) 张 · 剩余 \(libraryService.totalRemainingCount) 张")
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.white.opacity(0.68))
                }
            }

            Spacer()

            // Session counters
            HStack(spacing: 7) {
                statPill(icon: "trash.fill", count: libraryService.deletedCount, color: .red)
                statPill(icon: "folder.fill", count: libraryService.organizedCount, color: .blue)
                statPill(icon: "arrow.left", count: libraryService.skippedCount, color: .orange)
            }
        }
        .padding(.horizontal, 18)
    }

    private var quickFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(
                    title: "全部",
                    count: libraryService.allPhotosCount,
                    isSelected: libraryService.selectedFilter == .all
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    dragOffset = .zero
                    libraryService.selectFilter(.all)
                }

                filterChip(
                    title: "仅截屏",
                    count: libraryService.screenshotsCount,
                    icon: "camera.viewfinder",
                    isSelected: libraryService.selectedFilter == .screenshots
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    dragOffset = .zero
                    libraryService.selectFilter(.screenshots)
                }

                filterChip(
                    title: "有备注",
                    count: libraryService.notedPhotosCount,
                    icon: "note.text",
                    activeTint: .yellow,
                    activeForeground: .black,
                    isSelected: libraryService.selectedFilter == .noted
                ) {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    dragOffset = .zero
                    libraryService.selectFilter(.noted)
                }

                noteSearchChip
                monthFilterChip

                if libraryService.canGoBack {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        dragOffset = .zero
                        libraryService.jumpToNewest()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.to.line")
                                .font(.caption2.weight(.bold))
                            Text("回到最新")
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundColor(.cyan)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color.cyan.opacity(0.14), in: Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.cyan.opacity(0.35), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
        .disabled(libraryService.isProcessingAction || isAnimatingOut)
    }

    private var noteSearchChip: some View {
        let activeQuery: String? = {
            if case .noteSearch(let q) = libraryService.selectedFilter {
                return q
            }
            return nil
        }()

        return HStack(spacing: 4) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                isShowingNoteSearch = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption2.weight(.bold))
                    Text(activeQuery.map { "「\($0)」" } ?? "搜备注")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .buttonStyle(.plain)

            if activeQuery != nil {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    dragOffset = .zero
                    libraryService.selectFilter(.all)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundColor(.black.opacity(0.65))
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundColor(activeQuery != nil ? .black : .white.opacity(0.85))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(
            activeQuery != nil ? Color.yellow : Color.white.opacity(0.1),
            in: Capsule()
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    activeQuery != nil ? Color.yellow : Color.white.opacity(0.14),
                    lineWidth: 1
                )
        )
    }

    private var monthFilterChip: some View {
        let isMonthActive: Bool
        let label: String
        if case .month(_, let title) = libraryService.selectedFilter {
            isMonthActive = true
            label = title
        } else {
            isMonthActive = false
            label = "按月份"
        }

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            isShowingMonthPicker = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .font(.caption2.weight(.semibold))
                Text(label)
                    .font(.caption.weight(.semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundColor(isMonthActive ? .white : .white.opacity(0.8))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                isMonthActive ? Color.accentColor : Color.white.opacity(0.1),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isMonthActive ? Color.accentColor.opacity(0.9) : Color.white.opacity(0.14),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func filterChip(
        title: String,
        count: Int,
        icon: String? = nil,
        activeTint: Color = .accentColor,
        activeForeground: Color = .white,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.caption2.weight(.semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                Text("\(count)")
                    .font(.caption2.monospacedDigit().weight(.medium))
                    .foregroundColor(isSelected ? activeForeground.opacity(0.82) : .white.opacity(0.52))
            }
            .foregroundColor(isSelected ? activeForeground : .white.opacity(0.8))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                isSelected ? activeTint : Color.white.opacity(0.1),
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        isSelected ? activeTint.opacity(0.9) : Color.white.opacity(0.14),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private func statPill(icon: String, count: Int, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2.weight(.bold))
                .foregroundColor(color)
            Text("\(count)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundColor(.white.opacity(0.9))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.white.opacity(0.1), in: Capsule())
    }

    private var limitedAccessBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundColor(.yellow)
            Text("当前仅授权了部分照片")
                .font(.caption)
                .foregroundColor(.white.opacity(0.9))
            Spacer()
            Button("去授权全部") {
                openAppSettings()
            }
            .font(.caption.weight(.semibold))
            .foregroundColor(.yellow)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.yellow.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
    }

    private var bottomControlBar: some View {
        HStack(spacing: 18) {
            actionButton(
                icon: "arrow.left",
                label: "左滑跳过",
                tint: .orange
            ) {
                triggerSkipAction()
            }

            actionButton(
                icon: "trash.fill",
                label: "上滑删除",
                tint: .red,
                isPrimary: true
            ) {
                triggerDeleteAction()
            }

            actionButton(
                icon: "folder.badge.plus",
                label: "下滑归类",
                tint: .blue,
                isPrimary: true
            ) {
                triggerOrganizeAction()
            }

            actionButton(
                icon: "arrow.uturn.backward",
                label: "右滑上一张",
                tint: .green,
                isEnabled: libraryService.canGoBack
            ) {
                triggerPreviousAction()
            }
        }
        .padding(.horizontal, 16)
        .disabled(libraryService.isProcessingAction || isAnimatingOut)
    }

    private func actionButton(
        icon: String,
        label: String,
        tint: Color,
        isPrimary: Bool = false,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: isPrimary ? 21 : 18, weight: .semibold))
                    .foregroundColor(isEnabled ? tint : .white.opacity(0.28))
                    .frame(width: isPrimary ? 56 : 50, height: isPrimary ? 56 : 50)
                    .background((isEnabled ? tint : Color.white).opacity(isEnabled ? 0.16 : 0.06), in: Circle())
                    .overlay(
                        Circle()
                            .strokeBorder((isEnabled ? tint : Color.white).opacity(isEnabled ? 0.42 : 0.14), lineWidth: 1.2)
                    )
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(.white.opacity(isEnabled ? 0.78 : 0.35))
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Gesture Handling

    private var currentIntent: SwipeIntent {
        let dx = dragOffset.width
        let dy = dragOffset.height

        if dy < -28 && abs(dy) > abs(dx) * 1.15 {
            return .delete
        }
        if dy > 28 && abs(dy) > abs(dx) * 1.15 {
            return .organize
        }
        if dx < -28 && abs(dx) >= abs(dy) {
            return .skip
        }
        if dx > 28 && abs(dx) >= abs(dy) {
            return .previous
        }
        return .none
    }

    private var swipeProgress: CGFloat {
        switch currentIntent {
        case .delete, .organize:
            return min(1, abs(dragOffset.height) / verticalThreshold)
        case .skip, .previous:
            return min(1, abs(dragOffset.width) / horizontalThreshold)
        case .none:
            return 0
        }
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                guard !libraryService.isProcessingAction, !isAnimatingOut else { return }
                let adjustedX: CGFloat
                if value.translation.width > 0 && !libraryService.canGoBack {
                    adjustedX = value.translation.width * 0.35
                } else {
                    adjustedX = value.translation.width
                }
                dragOffset = CGSize(width: adjustedX, height: value.translation.height)

                if swipeProgress >= 1.0 && !hasTriggeredHaptic {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    hasTriggeredHaptic = true
                } else if swipeProgress < 0.85 && hasTriggeredHaptic {
                    hasTriggeredHaptic = false
                }
            }
            .onEnded { value in
                guard !libraryService.isProcessingAction, !isAnimatingOut else { return }
                hasTriggeredHaptic = false

                let predictedWidth = value.predictedEndTranslation.width
                let predictedHeight = value.predictedEndTranslation.height

                switch currentIntent {
                case .delete where abs(dragOffset.height) >= verticalThreshold || predictedHeight <= -verticalThreshold * 1.7:
                    triggerDeleteAction()

                case .organize where dragOffset.height >= verticalThreshold || predictedHeight >= verticalThreshold * 1.7:
                    triggerOrganizeAction()

                case .skip where abs(dragOffset.width) >= horizontalThreshold || predictedWidth <= -horizontalThreshold * 1.7:
                    triggerSkipAction()

                case .previous where dragOffset.width >= horizontalThreshold || predictedWidth >= horizontalThreshold * 1.7:
                    triggerPreviousAction()

                default:
                    if currentIntent == .previous && !libraryService.canGoBack && value.translation.width > 75 {
                        UINotificationFeedbackGenerator().notificationOccurred(.warning)
                        libraryService.notifyAlreadyNewest()
                    }
                    resetCardPosition()
                }
            }
    }

    // MARK: - Actions

    private func triggerDeleteAction() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            dragOffset = CGSize(width: 0, height: -150)
        }

        Task {
            if let deletedAsset = await libraryService.performDeleteCurrentAsset() {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                isAnimatingOut = true
                withAnimation(.easeIn(duration: 0.18)) {
                    dragOffset = CGSize(width: 0, height: -760)
                }
                try? await Task.sleep(nanoseconds: 180_000_000)
                libraryService.commitDeletion(of: deletedAsset)
                dragOffset = .zero
                isAnimatingOut = false
            } else {
                resetCardPosition()
            }
        }
    }

    private func triggerSkipAction() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isAnimatingOut = true
        withAnimation(.easeIn(duration: 0.2)) {
            dragOffset = CGSize(width: -560, height: 18)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            libraryService.skipCurrentAsset()
            dragOffset = .zero
            isAnimatingOut = false
        }
    }

    private func triggerPreviousAction() {
        guard libraryService.canGoBack else {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            libraryService.notifyAlreadyNewest()
            resetCardPosition()
            return
        }

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isAnimatingOut = true
        withAnimation(.easeIn(duration: 0.2)) {
            dragOffset = CGSize(width: 560, height: 18)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            libraryService.goBackToPrevious()
            dragOffset = .zero
            isAnimatingOut = false
        }
    }

    private func triggerOrganizeAction() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            dragOffset = CGSize(width: 0, height: 110)
        }
        isShowingAlbumPicker = true
    }

    private func handleSelectAlbum(_ album: PhotoAlbumItem) {
        isAnimatingOut = true
        isShowingAlbumPicker = false

        Task {
            let success = await libraryService.performAddCurrentAsset(to: album)
            if success {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(.easeIn(duration: 0.2)) {
                    dragOffset = CGSize(width: 0, height: 760)
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
                libraryService.commitOrganize(
                    bannerMessage: "已归入「\(album.title)」",
                    icon: "folder.fill.badge.plus"
                )
                dragOffset = .zero
            } else {
                resetCardPosition()
            }
            isAnimatingOut = false
        }
    }

    private func handleCreateAlbum(title: String) {
        isAnimatingOut = true
        isShowingAlbumPicker = false

        Task {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let success = await libraryService.performCreateAlbumAndAddCurrentAsset(title: trimmed)
            if success {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                withAnimation(.easeIn(duration: 0.2)) {
                    dragOffset = CGSize(width: 0, height: 760)
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
                libraryService.commitOrganize(
                    bannerMessage: "已新建相簿「\(trimmed)」并归入",
                    icon: "rectangle.stack.badge.plus"
                )
                dragOffset = .zero
            } else {
                resetCardPosition()
            }
            isAnimatingOut = false
        }
    }

    private func resetCardPosition() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
            dragOffset = .zero
        }
    }

    // MARK: - Auxiliary Views

    private func bannerView(_ banner: ActionBanner) -> some View {
        let tint: Color = {
            switch banner.style {
            case .deleted: return .red
            case .skipped: return .orange
            case .previous: return .green
            case .organized: return .blue
            case .info: return .cyan
            case .error: return .yellow
            }
        }()

        return HStack(spacing: 8) {
            Image(systemName: banner.icon)
                .foregroundColor(tint)
            Text(banner.message)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(tint.opacity(0.4), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
    }

    private var permissionView: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.stack.fill")
                .font(.system(size: 56))
                .foregroundColor(.accentColor)

            Text("需要访问您的照片图库")
                .font(.title2.weight(.bold))
                .foregroundColor(.white)

            Text("打开即可按时间倒序整理照片，并自动记住上次进度：\n上滑删除 · 左滑跳过 · 右滑看上一张 · 下滑归入相簿")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)

            if libraryService.authorizationStatus == .denied || libraryService.authorizationStatus == .restricted {
                Button {
                    openAppSettings()
                } label: {
                    Text("前往系统设置开启权限")
                        .font(.headline)
                        .frame(maxWidth: 260)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button {
                    Task {
                        await libraryService.requestAccessAndLoad()
                    }
                } label: {
                    Text("授权访问照片")
                        .font(.headline)
                        .frame(maxWidth: 260)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    private var completedView: some View {
        VStack(spacing: 20) {
            Image(systemName: libraryService.assets.isEmpty ? "photo.on.rectangle.angled" : "checkmark.seal.fill")
                .font(.system(size: 58))
                .foregroundColor(libraryService.assets.isEmpty ? .secondary : .green)

            Text(completedHeadline)
                .font(.title3.weight(.bold))
                .foregroundColor(.white)
                .multilineTextAlignment(.center)

            HStack(spacing: 14) {
                summaryBox(title: "已删除", value: libraryService.deletedCount, color: .red)
                summaryBox(title: "已归类", value: libraryService.organizedCount, color: .blue)
                summaryBox(title: "已跳过", value: libraryService.skippedCount, color: .orange)
            }
            .padding(.horizontal, 24)

            VStack(spacing: 10) {
                if libraryService.canGoBack {
                    Button {
                        libraryService.goBackToPrevious()
                    } label: {
                        Text("返回上一张照片")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: 260)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.bordered)
                    .tint(.green)
                }

                if !libraryService.assets.isEmpty {
                    Button {
                        libraryService.restartReview()
                    } label: {
                        Text("从最新重新浏览（\(libraryService.assets.count) 张）")
                            .font(.headline)
                            .frame(maxWidth: 260)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                } else if libraryService.selectedFilter != .all {
                    Button {
                        libraryService.selectFilter(.all)
                    } label: {
                        Text("切换回「全部照片」")
                            .font(.headline)
                            .frame(maxWidth: 260)
                            .padding(.vertical, 10)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    libraryService.reloadAll()
                } label: {
                    Text("刷新相册")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: 260)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
        }
        .padding()
    }

    private var completedHeadline: String {
        if libraryService.assets.isEmpty {
            switch libraryService.selectedFilter {
            case .all:
                return "相册里暂时没有照片"
            case .screenshots:
                return "当前没有截屏照片"
            case .noted:
                return "还没有带备注的照片"
            case .noteSearch(let query):
                return "没有找到包含「\(query)」的备注照片"
            case .month(_, let title):
                return "\(title) 的照片已全部清空"
            }
        }
        return "「\(libraryService.selectedFilter.displayLabel)」已全部看完！"
    }

    private func summaryBox(title: String, value: Int, color: Color) -> some View {
        VStack(spacing: 6) {
            Text("\(value)")
                .font(.title2.monospacedDigit().weight(.bold))
                .foregroundColor(color)
            Text(title)
                .font(.caption)
                .foregroundColor(.white.opacity(0.75))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
