// Views/ContentView.swift
// Shift
// Compact floating-card UI driven by Metrics and Theme: Idle / Loading -> Details -> Converting / Success / Failed.

import SwiftUI
import UniformTypeIdentifiers
import AppKit

// MARK: - ShimmerModifier
private struct ShimmerModifier: ViewModifier {
    @State private var bright = false

    func body(content: Content) -> some View {
        content
            .opacity(bright ? 0.9 : 0.4)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                    bright = true
                }
            }
    }
}

// MARK: - Root ContentView

struct ContentView: View {

    @EnvironmentObject var vm: DropViewModel

    @State private var isDropTargeted = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // ── Main content inside 16 pt transparent margin ──
            Group {
                switch vm.phase {
                case .idle:
                    IdleStateView(isDragOver: isDropTargeted, isDropTargetedBinding: $isDropTargeted)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))

                case .loading:
                    LoadingStateView(isDropTargetedBinding: $isDropTargeted)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))

                case .details:
                    FileDetailsStateView(isDropTargetedBinding: $isDropTargeted)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))

                case .converting, .success, .failed:
                    ConvertingAndDoneView()
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .padding(Metrics.windowMargin)
            .animation(
                reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.85),
                value: vm.phase
            )

            // ── Custom window controls in the transparent margin above card's top-left ──
            WindowControlsCornerView()

            // ── Floating toast ──
            if let toast = vm.toastMessage {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text(toast)
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.creamLight)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(.ultraThinMaterial, in: Capsule())
                            .background(Theme.floatingDarkFill, in: Capsule())
                            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)
                        Spacer()
                    }
                    .padding(.bottom, 6)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .allowsHitTesting(false)
            }
        }
        .frame(width: vm.targetWindowSize.width, height: vm.targetWindowSize.height)
        .background(Color.clear)
        .background(
            WindowAccessor(targetSize: vm.targetWindowSize) { window in
                vm.mainWindow = window
            }
        )
        .onChange(of: isDropTargeted) { _, newValue in
            vm.isDragOver = newValue
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            guard let closedWindow = note.object as? NSWindow,
                  closedWindow === vm.mainWindow else { return }
            vm.audioPlayer.stopAndRelease()
            vm.endOutputFolderAccess()
        }
        .onAppear {
            // Seed VM quality/strip from AppSettings so they stay live with UserDefaults
            vm.defaultImageQuality = AppSettings.defaultImageQuality
            vm.stripMetadata = AppSettings.stripMetadata
        }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            vm.defaultImageQuality = AppSettings.defaultImageQuality
            vm.stripMetadata = AppSettings.stripMetadata
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Window Controls (10 pt circles, fade in on hover over top-left margin)

private struct WindowControlsCornerView: View {

    @EnvironmentObject private var vm: DropViewModel
    @State private var isHoveringCorner = false

    var body: some View {
        HStack(spacing: 6) {
            Button {
                // In panel mode: hide the panel (and stop audio / release access).
                // In a regular window: close it.
                if vm.mainWindow is DropPanel {
                    vm.reset()           // resets to idle, fires onRequestHide → panel hides
                } else {
                    NSApp.keyWindow?.close()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: Metrics.windowControlSize, height: Metrics.windowControlSize)
                    Circle()
                        .fill(Color(red: 0.98, green: 0.37, blue: 0.35).opacity(0.85))
                        .frame(width: Metrics.windowControlSize, height: Metrics.windowControlSize)
                    Image(systemName: "xmark")
                        .font(.system(size: 5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.65))
                }
                .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("w", modifiers: .command)

            Button {
                // Panel doesn't support miniaturize — just hide it
                if vm.mainWindow is DropPanel {
                    vm.onRequestHide?()
                } else {
                    NSApp.keyWindow?.miniaturize(nil)
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(.ultraThinMaterial)
                        .frame(width: Metrics.windowControlSize, height: Metrics.windowControlSize)
                    Circle()
                        .fill(Color(red: 0.98, green: 0.75, blue: 0.19).opacity(0.85))
                        .frame(width: Metrics.windowControlSize, height: Metrics.windowControlSize)
                    Image(systemName: "minus")
                        .font(.system(size: 5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.65))
                }
                .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("m", modifiers: .command)
        }
        .opacity(isHoveringCorner ? 1.0 : 0.0)
        .padding(.leading, Metrics.windowMargin + 4)
        .padding(.top, 0)
        .frame(width: 72, height: 24, alignment: .topLeading)
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.18)) {
                isHoveringCorner = hovering
            }
        }
    }
}

// MARK: - Shared Card Surface Fill (Idle / Loading)

private struct CardGradientFill: View {
    var body: some View {
        ZStack {
            Theme.cardBackgroundGradient
            RadialGradient(
                colors: [.clear, .black.opacity(0.24)],
                center:      .center,
                startRadius: 40,
                endRadius:   150
            )
        }
    }
}

// MARK: - STATE 1: IDLE (200 × 150 pt card)

private struct IdleStateView: View {
    @EnvironmentObject var vm: DropViewModel
    let isDragOver: Bool
    @Binding var isDropTargetedBinding: Bool

    @AppStorage("optionAtCursor") private var optionAtCursor = true
    @AppStorage("escDismiss")     private var escDismiss     = true

    @State private var breathing = false
    @State private var isHoveringBrowse = false
    @State private var hintFadedIn = false
    @State private var hintFadeWorkItem: DispatchWorkItem?

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var dragHintText: String? {
        guard vm.isDragSessionCard else { return nil }
        if vm.showReleaseToDropHint {
            return "Release to drop"
        }
        switch (optionAtCursor, escDismiss) {
        case (true, true):   return "⌥ at cursor  ·  esc dismiss"
        case (true, false):  return "⌥ at cursor"
        case (false, true):  return "esc dismiss"
        case (false, false): return nil
        }
    }

    private var dragHintAccessibilityText: String {
        guard vm.isDragSessionCard else { return "" }
        if vm.showReleaseToDropHint {
            return "Release to drop"
        }
        switch (optionAtCursor, escDismiss) {
        case (true, true):   return "Hold Option to move card to cursor, or press Escape to dismiss."
        case (true, false):  return "Hold Option to move card to cursor."
        case (false, true):  return "Press Escape to dismiss."
        case (false, false): return ""
        }
    }

    private var isHintVisible: Bool {
        dragHintText != nil && hintFadedIn
    }

    var body: some View {
        ZStack {
            CardGradientFill()

            WindowDragHandle()
                .onDrop(of: [.fileURL], isTargeted: $isDropTargetedBinding) { providers in
                    vm.handleDrop(providers: providers)
                    return true
                }

            VStack(spacing: 10) {
                ShiftSymbol(
                    ringRotation: 0,
                    arrowOffset:  0,
                    arrowScale:   isDragOver ? 1.06 : (breathing ? 1.03 : 1.0),
                    ringScale:    isDragOver ? 1.06 : (breathing ? 1.03 : 1.0),
                    glow:         isDragOver ? 1.0  : (breathing ? 0.20 : 0.06),
                    ringSpread:   isDragOver ? 5 : 0
                )
                .frame(width: Metrics.idleSymbolSize, height: Metrics.idleSymbolSize)
                .offset(y: isHintVisible ? -6 : 0)
                .allowsHitTesting(false)
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isDragOver)
                .animation(.easeInOut(duration: 0.2), value: isHintVisible)
                .onAppear {
                    updateBreathing(visible: vm.isPanelVisible)
                }
                .onChange(of: vm.isPanelVisible) { _, visible in
                    updateBreathing(visible: visible)
                }

                // Caption + optional drag hint
                VStack(spacing: 6) {
                    Group {
                        if isDragOver {
                            Text("Drop to convert")
                                .font(Theme.secondaryRegularFont)
                                .foregroundStyle(Theme.creamLight.opacity(0.85))
                                .frame(minHeight: Metrics.minHitTarget)
                                .transition(.opacity)
                        } else {
                            HStack(spacing: 3) {
                                Text("Drop a file or")
                                    .font(Theme.secondaryRegularFont)
                                    .foregroundStyle(Theme.creamLight.opacity(0.70))

                                Button {
                                    vm.openBrowsePanel()
                                } label: {
                                    Text("Browse")
                                        .font(Theme.secondaryFont)
                                        .foregroundStyle(Theme.creamLight)
                                        .underline(isHoveringBrowse, color: Theme.creamLight.opacity(0.75))
                                        .frame(minHeight: Metrics.minHitTarget)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .keyboardShortcut("o", modifiers: .command)
                                .onHover { isHoveringBrowse = $0 }
                            }
                            .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: isDragOver)

                    if let hint = dragHintText {
                        Text(hint)
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(Theme.creamLight.opacity(0.55))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .opacity(hintFadedIn ? 1.0 : 0.0)
                            .animation(.easeInOut(duration: 0.2), value: hintFadedIn)
                            .animation(.easeInOut(duration: 0.15), value: hint)
                    }
                }
            }
            .padding(12)
        }
        .accessibilityHint(dragHintAccessibilityText)
        .onAppear {
            scheduleHintFadeInIfNeeded(active: vm.isDragSessionCard)
        }
        .onChange(of: vm.isDragSessionCard) { _, active in
            scheduleHintFadeInIfNeeded(active: active)
        }
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear {
                        print("[IdleCard] measured size: \(geo.size.width) x \(geo.size.height)")
                    }
            }
        )
        .frame(width: Metrics.idleCardWidth, height: Metrics.idleCardHeight)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(0.30), radius: 18, y: 10)
    }

    private func updateBreathing(visible: Bool) {
        guard visible, !reduceMotion else {
            // Stop the repeatForever animation immediately when hidden so CPU drops to 0%.
            withAnimation(.linear(duration: 0)) {
                breathing = false
            }
            return
        }
        breathing = false
        withAnimation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true)) {
            breathing = true
        }
    }

    private func scheduleHintFadeInIfNeeded(active: Bool) {
        hintFadeWorkItem?.cancel()
        hintFadeWorkItem = nil

        guard active else {
            hintFadedIn = false
            return
        }

        hintFadedIn = false
        let work = DispatchWorkItem {
            guard vm.isDragSessionCard else { return }
            withAnimation(.easeInOut(duration: 0.2)) {
                hintFadedIn = true
            }
        }
        hintFadeWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
}

// MARK: - STATE 2: LOADING (200 × 150 pt card)

private struct LoadingStateView: View {
    @EnvironmentObject var vm: DropViewModel
    @Binding var isDropTargetedBinding: Bool

    @State private var startDate: Date      = .now
    @State private var arrowOffset: CGFloat = 0
    @State private var arrowScale: CGFloat  = 1.0
    @State private var ringScale: CGFloat   = 1.0
    @State private var glow: Double         = 0.4
    @State private var fadePulse            = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0,
                                paused: vm.phase != .loading || reduceMotion)) { timeline in
            let elapsed = timeline.date.timeIntervalSince(startDate)
            let rotation: Double = {
                guard vm.phase == .loading, !reduceMotion else { return 0 }
                if elapsed < 1.0 {
                    let t = max(0, min(1, elapsed))
                    let eased = t * t * (3 - 2 * t)
                    return eased * 360.0
                } else {
                    return 360.0 + (elapsed - 1.0) * 140.0
                }
            }()

            ZStack {
                CardGradientFill()

                WindowDragHandle()
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargetedBinding) { providers in
                        vm.handleDrop(providers: providers)
                        return true
                    }

                VStack(spacing: 10) {
                    ShiftSymbol(
                        ringRotation: rotation,
                        arrowOffset:  arrowOffset,
                        arrowScale:   arrowScale,
                        ringScale:    ringScale,
                        glow:         glow
                    )
                    .frame(width: Metrics.idleSymbolSize, height: Metrics.idleSymbolSize)
                    .opacity(reduceMotion ? (fadePulse ? 0.55 : 1.0) : 1.0)

                    Text("Inspecting file…")
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.creamLight.opacity(0.70))
                }
                .allowsHitTesting(false)
            }
            .frame(width: Metrics.idleCardWidth, height: Metrics.idleCardHeight)
            .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .shadow(color: .black.opacity(0.30), radius: 18, y: 10)
        }
        .onAppear {
            startDate = .now
            runArrowPulse()
        }
    }

    private func runArrowPulse() {
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) {
                fadePulse = true
            }
            return
        }
        withAnimation(.easeIn(duration: 0.14)) { arrowScale = 0.9 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.55)) {
                arrowScale = 1.04; arrowOffset = 4
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.75)) {
                arrowScale = 1.0; arrowOffset = 0
            }
        }
    }
}

// MARK: - STATE 3: FILE DETAILS

private struct FileDetailsStateView: View {
    @EnvironmentObject var vm: DropViewModel
    @Binding var isDropTargetedBinding: Bool
    @Namespace private var chipNamespace

    @AppStorage("hasSeenResizeTip") private var hasSeenResizeTip = false
    @State private var showResizeTip = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        VStack(spacing: 0) {
            // 1. PREVIEW CARD + 2. FLOATING CHIPS STRADDLING BOTTOM EDGE
            ZStack(alignment: .bottom) {
                PreviewCardView(
                    dimmed: false,
                    badgeMode: .format(vm.originalFormatLabel),
                    isSuccessCard: false,
                    isDropTargetedBinding: $isDropTargetedBinding
                )

                FormatChipsRow(chipNamespace: chipNamespace)
                    .offset(y: Metrics.chipOverlap)
                    .zIndex(1)
            }
            .padding(.bottom, Metrics.chipOverlap)

            // 3. FLOATING CONVERT BUTTON (14 pt below chips)
            ConvertCircleButton(disabled: vm.isConvertDisabled) {
                vm.startConversion()
            }
            .padding(.top, Metrics.actionButtonGap)

            // Live format / resize-only caption (8 pt below button)
            Text(vm.convertCaptionText)
                .font(Theme.captionFont)
                .foregroundStyle(Theme.creamLight.opacity(0.60))
                .lineLimit(1)
                .padding(.top, Metrics.captionGap)

            // 4. FLOATING RESIZE CAPSULE + INFO BUTTON (8 pt below caption)
            ResizeSectionView(showResizeTip: $showResizeTip)
                .padding(.top, Metrics.resizeGap)
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.85),
            value: vm.wantsShrink
        )
        .onAppear {
            triggerResizeTipIfNeeded()
        }
        .onChange(of: vm.isSameFormatSelected) { _, isSame in
            if isSame { triggerResizeTipIfNeeded() }
        }
    }

    private func triggerResizeTipIfNeeded() {
        if vm.isSameFormatSelected && !hasSeenResizeTip {
            hasSeenResizeTip = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showResizeTip = true
            }
        }
    }
}

// MARK: - Preview Card Badge Mode

private enum CardBadgeMode {
    case format(String)
    case success
    case failure
}

// MARK: - Preview Card (236 × 170 / 206 for audio, 20 pt radius, no border)

private struct PreviewCardView: View {
    @EnvironmentObject var vm: DropViewModel

    let dimmed: Bool
    let badgeMode: CardBadgeMode
    let isSuccessCard: Bool
    @Binding var isDropTargetedBinding: Bool

    private var isAudio: Bool {
        vm.currentFile?.utType.conforms(to: .audio) ?? false
    }

    private var cardHeight: CGFloat {
        isAudio ? Metrics.audioCardHeight : Metrics.detailsCardHeight
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let file = vm.currentFile, isAudio {
                AudioPlayerCard(playerVM: vm.audioPlayer) {
                    if isSuccessCard, let data = vm.phase.successData {
                        SuccessSizeAndPillsBlock(data: data)
                    } else {
                        SizeAndDimensionBlock()
                    }
                }
                .id(file.url)
                .onDrop(of: [.fileURL], isTargeted: $isDropTargetedBinding) { providers in
                    vm.handleDrop(providers: providers)
                    return true
                }
                .opacity(dimmed ? 0.45 : 1.0)
            } else {
                ZStack(alignment: .bottom) {
                    edgeToEdgeThumbnail
                        .opacity(dimmed ? 0.45 : 1.0)

                    WindowDragHandle()
                        .onDrop(of: [.fileURL], isTargeted: $isDropTargetedBinding) { providers in
                            vm.handleDrop(providers: providers)
                            return true
                        }

                    // Shorter bottom fade (lower 45% of card) + Size line & pills
                    VStack(spacing: 4) {
                        Spacer(minLength: 0)
                        if isSuccessCard, let data = vm.phase.successData {
                            SuccessSizeAndPillsBlock(data: data)
                        } else {
                            SizeAndDimensionBlock()
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, isSuccessCard ? 10 : 18)
                    .frame(maxWidth: .infinity)
                    .frame(height: cardHeight * 0.45)
                    .background(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.62), .black.opacity(0.86)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .allowsHitTesting(false)
                    .opacity(dimmed ? 0.45 : 1.0)
                }
            }

            // Top-left X button & top-right badge (inset 8 pt from corner)
            VStack {
                HStack {
                    closeButton
                    Spacer()
                    topRightBadge
                }
                .padding(Metrics.badgeCornerInset)
                Spacer()
            }
        }
        .frame(width: Metrics.detailsCardWidth, height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
        .shadow(color: .black.opacity(0.30), radius: 18, y: 10)
    }

    @ViewBuilder
    private var edgeToEdgeThumbnail: some View {
        let displayThumb = isSuccessCard ? (vm.convertedThumbnail ?? vm.currentFile?.thumbnail) : vm.currentFile?.thumbnail
        if let thumb = displayThumb {
            Image(nsImage: thumb)
                .resizable()
                .scaledToFill()
                .frame(width: Metrics.detailsCardWidth, height: cardHeight)
                .clipped()
        } else {
            ZStack {
                CardGradientFill()
                Image(systemName: vm.currentFile?.category.sfSymbol ?? "doc")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(Theme.creamLight.opacity(0.45))
            }
            .frame(width: Metrics.detailsCardWidth, height: cardHeight)
        }
    }

    private var closeButton: some View {
        Button {
            vm.reset()
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: Metrics.badgeHeight, height: Metrics.badgeHeight)
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.creamLight)
            }
            .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.escape, modifiers: [])
        .help("Choose another file")
    }

    @ViewBuilder
    private var topRightBadge: some View {
        switch badgeMode {
        case .format(let formatText):
            HStack(spacing: 4) {
                Image(systemName: typeBadgeSymbol)
                    .font(.system(size: 11, weight: .regular))
                Text(formatText)
                    .font(Theme.captionMediumFont)
            }
            .foregroundStyle(Theme.creamLight)
            .padding(.horizontal, 8)
            .frame(height: Metrics.badgeHeight)
            .background(.ultraThinMaterial, in: Capsule())

        case .success:
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0x62 / 255.0, green: 0xC3 / 255.0, blue: 0x84 / 255.0),
                                Color(red: 0xA3 / 255.0, green: 0xDC / 255.0, blue: 0x9A / 255.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: Metrics.badgeHeight, height: Metrics.badgeHeight)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.espressoText)
            }

        case .failure:
            ZStack {
                Circle()
                    .fill(Theme.coral.opacity(0.85))
                    .frame(width: Metrics.badgeHeight, height: Metrics.badgeHeight)
                Image(systemName: "exclamationmark")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(.white)
            }
        }
    }

    private var typeBadgeSymbol: String {
        switch vm.currentFile?.category {
        case .image:              return "photo"
        case .pdf:                return "doc.richtext"
        case .audio:              return "waveform"
        case .video:              return "film"
        case .unsupported, .none: return "doc"
        }
    }
}

// MARK: - Size Line + Dimension Pill (Details)

private struct SizeAndDimensionBlock: View {
    @EnvironmentObject var vm: DropViewModel

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 5) {
                Text(vm.originalSizeString)
                    .foregroundStyle(Theme.coral)

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.creamLight.opacity(0.50))

                if vm.isCalculatingEstimate && vm.phase == .details {
                    Text("—")
                        .modifier(ShimmerModifier())
                        .foregroundStyle(Theme.creamLight.opacity(0.60))
                } else {
                    Text(vm.estimatedOutputSizeString)
                        .foregroundStyle(Theme.amber)
                        .contentTransition(.numericText())
                }
            }
            .font(Theme.primaryFont)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .animation(
                reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.4, dampingFraction: 0.85),
                value: vm.estimateSummaryText
            )

            if let dim = dimensionString {
                Text(dim)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.creamLight)
                    .padding(.horizontal, Metrics.dimensionPillHPadding)
                    .frame(height: Metrics.dimensionPillHeight)
                    .background(Theme.dimensionPillBg, in: Capsule())
            }
        }
    }

    private var dimensionString: String? {
        guard let file = vm.currentFile else { return nil }
        switch file.category {
        case .image:
            if let w = file.pixelWidth, let h = file.pixelHeight {
                return "\(w) × \(h)"
            }
            return nil
        case .pdf:
            if let pages = file.pageCount {
                return pages == 1 ? "1 page" : "\(pages) pages"
            }
            return nil
        case .audio:
            if let dur = file.durationSeconds, dur > 0 {
                return formatDuration(dur)
            }
            return nil
        case .video:
            var parts: [String] = []
            if let w = file.pixelWidth, let h = file.pixelHeight {
                parts.append("\(w) × \(h)")
            }
            if let dur = file.durationSeconds, dur > 0 {
                parts.append(formatDuration(dur))
            }
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        case .unsupported:
            return nil
        }
    }

    private func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let mins  = total / 60
        let secs  = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

// MARK: - Result Card Size Line + Saving & Format Pills (Success)

private struct SuccessSizeAndPillsBlock: View {
    let data: (outputURL: URL, originalBytes: Int64, finalBytes: Int64, fromFormat: String, toFormat: String, isResizeOnly: Bool)

    private var savingLabel: String {
        guard data.originalBytes > 0 else { return "Same size" }
        let delta = data.originalBytes - data.finalBytes
        let pct = Int((Double(abs(delta)) / Double(data.originalBytes) * 100.0).rounded())
        if pct < 1 {
            return "Same size"
        } else if delta > 0 {
            return "\(pct)% smaller"
        } else {
            return "\(pct)% larger"
        }
    }

    private var isSmaller: Bool {
        data.originalBytes > 0 && data.finalBytes < data.originalBytes &&
        Int((Double(data.originalBytes - data.finalBytes) / Double(data.originalBytes) * 100.0).rounded()) >= 1
    }

    private var formatLabel: String {
        data.isResizeOnly
            ? "Resized · \(data.fromFormat)"
            : "\(data.fromFormat) → \(data.toFormat)"
    }

    var body: some View {
        VStack(spacing: 4) {
            Text("Done")
                .font(Theme.primaryFont)
                .foregroundStyle(Theme.creamLight)

            HStack(spacing: 5) {
                Text(SizeEstimator.formattedSize(data.originalBytes))
                    .foregroundStyle(Theme.coral)

                Image(systemName: "arrow.right")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.creamLight.opacity(0.50))

                Text(SizeEstimator.formattedSize(data.finalBytes))
                    .foregroundStyle(Theme.amber)
            }
            .font(Theme.secondaryFont.monospacedDigit())
            .lineLimit(1)

            HStack(spacing: 4) {
                Text(savingLabel)
                    .font(Theme.captionFont)
                    .foregroundStyle(isSmaller ? Theme.creamLight : Theme.creamLight.opacity(0.75))
                    .padding(.horizontal, Metrics.dimensionPillHPadding)
                    .frame(height: Metrics.dimensionPillHeight)
                    .background(Theme.dimensionPillBg, in: Capsule())

                Text(formatLabel)
                    .font(Theme.captionFont)
                    .foregroundStyle(Theme.creamLight.opacity(0.85))
                    .padding(.horizontal, Metrics.dimensionPillHPadding)
                    .frame(height: Metrics.dimensionPillHeight)
                    .background(Theme.dimensionPillBg, in: Capsule())
            }
        }
    }
}

// MARK: - Floating Format Chips Row

private struct FormatChipsRow: View {
    @EnvironmentObject var vm: DropViewModel
    var chipNamespace: Namespace.ID

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Metrics.chipGap) {
                if let file = vm.currentFile {
                    switch file.category {
                    case .image:
                        ForEach(vm.availableImageFormats) { fmt in
                            let isCurrent = fmt.rawValue.uppercased() == vm.originalFormatLabel
                            FormatChipView(
                                title: fmt.rawValue,
                                isCurrentFormat: isCurrent,
                                isSelected: vm.selectedImageFormat == fmt,
                                chipNamespace: chipNamespace,
                                reduceMotion: reduceMotion
                            ) { vm.selectedImageFormat = fmt }
                        }
                    case .pdf:
                        ForEach(vm.availablePDFFormats) { fmt in
                            let isCurrent = (fmt == .pdf)
                            FormatChipView(
                                title: fmt.rawValue,
                                isCurrentFormat: isCurrent,
                                isSelected: vm.selectedPDFFormat == fmt,
                                chipNamespace: chipNamespace,
                                reduceMotion: reduceMotion
                            ) { vm.selectedPDFFormat = fmt }
                        }
                    case .audio:
                        ForEach(vm.availableAudioFormats) { fmt in
                            let isCurrent = fmt.rawValue.uppercased() == vm.originalFormatLabel
                            FormatChipView(
                                title: fmt.rawValue,
                                isCurrentFormat: isCurrent,
                                isSelected: vm.selectedAudioFormat == fmt,
                                chipNamespace: chipNamespace,
                                reduceMotion: reduceMotion
                            ) { vm.selectedAudioFormat = fmt }
                        }
                    case .video:
                        ForEach(vm.availableVideoFormats) { fmt in
                            let isCurrent = fmt.rawValue.uppercased() == vm.originalFormatLabel
                            FormatChipView(
                                title: fmt.rawValue,
                                isCurrentFormat: isCurrent,
                                isSelected: vm.selectedVideoFormat == fmt,
                                chipNamespace: chipNamespace,
                                reduceMotion: reduceMotion
                            ) { vm.selectedVideoFormat = fmt }
                        }
                    case .unsupported:
                        EmptyView()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minWidth: Metrics.detailsCardWidth)
        }
        .frame(width: Metrics.detailsCardWidth, height: Metrics.chipHeight + 12)
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.03),
                    .init(color: .black, location: 0.97),
                    .init(color: .clear, location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        )
        .padding(.vertical, -6)
    }
}

private struct FormatChipView: View {
    let title: String
    let isCurrentFormat: Bool
    let isSelected: Bool
    var chipNamespace: Namespace.ID
    let reduceMotion: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.82)) {
                action()
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(Theme.secondaryFont)
                if isCurrentFormat {
                    Circle()
                        .frame(width: 4, height: 4)
                        .opacity(0.75)
                }
            }
            .foregroundStyle(isSelected ? Theme.creamLight : Theme.espressoText)
            .padding(.horizontal, Metrics.chipHPadding)
            .frame(height: Metrics.chipHeight)
            .background {
                if isSelected {
                    Capsule()
                        .fill(Theme.chipSelectedFill)
                        .matchedGeometryEffect(id: "formatChip", in: chipNamespace)
                } else {
                    Capsule()
                        .fill(Theme.chipUnselectedFill)
                }
            }
            .shadow(color: .black.opacity(0.20), radius: 8, y: 4)
            .offset(y: (!reduceMotion && isHovered) ? -2 : 0)
        }
        .buttonStyle(.plain)
        .help(isCurrentFormat ? "Current format" : "")
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovered = hovering
            }
        }
    }
}

// MARK: - Convert Circle Button (40 pt cream circle + 15 pt chevron)

private struct ConvertCircleButton: View {
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(Theme.creamGradient)
                    .frame(width: Metrics.actionButtonSize, height: Metrics.actionButtonSize)
                    .shadow(color: .black.opacity(0.26), radius: 10, y: 5)

                ShiftChevronShape()
                    .stroke(
                        Theme.espressoText,
                        style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: Metrics.chevronWidth, height: Metrics.chevronHeight)
                    .offset(x: 1.5)
            }
            .opacity(disabled ? 0.45 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .keyboardShortcut(.return, modifiers: .command)
        .help(disabled ? "Tap Resize to enter a target size" : "Convert (⌘↩)")
    }
}

private struct ShiftChevronShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        return path
    }
}

// MARK: - Floating Dark Capsule Helper

private struct FloatingDarkCapsule<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .background(.ultraThinMaterial, in: Capsule())
            .background(Theme.floatingDarkFill, in: Capsule())
            .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
    }
}

// MARK: - Resize Section (22 pt capsule + 14 pt info button / 220 × 36 pt field bar)

private struct ResizeSectionView: View {
    @EnvironmentObject var vm: DropViewModel
    @Binding var showResizeTip: Bool

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        if vm.wantsShrink {
            VStack(spacing: 4) {
                FloatingDarkCapsule {
                    HStack(spacing: 6) {
                        TextField("Target", text: $vm.targetSizeText)
                            .textFieldStyle(.plain)
                            .font(Theme.resizeFieldFont)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)

                        Picker("", selection: $vm.targetSizeUnit) {
                            ForEach(TargetSizeUnit.allCases) { unit in
                                Text(unit.rawValue).tag(unit)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 98)

                        Button {
                            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.85)) {
                                vm.wantsShrink = false
                                vm.targetSizeText = ""
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Remove target size")
                    }
                    .padding(.leading, 12)
                    .padding(.trailing, 6)
                    .frame(width: Metrics.resizeBarWidth, height: Metrics.resizeBarHeight)
                }

                if let hint = vm.estimateHintText {
                    Text(hint)
                        .font(Theme.captionFont)
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(.ultraThinMaterial, in: Capsule())
                        .background(Theme.floatingDarkFill, in: Capsule())
                        .lineLimit(1)
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.94)))
        } else {
            HStack(spacing: 4) {
                Button {
                    withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.85)) {
                        vm.wantsShrink = true
                    }
                } label: {
                    FloatingDarkCapsule {
                        Text("Resize")
                            .font(Theme.secondaryFont)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12)
                            .frame(height: Metrics.resizeCapsuleHeight)
                    }
                    .frame(minHeight: Metrics.minHitTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Button {
                    showResizeTip.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(.system(size: Metrics.resizeInfoIconSize, weight: .regular))
                        .foregroundStyle(Theme.creamLight.opacity(0.60))
                        .frame(width: Metrics.minHitTarget, height: Metrics.minHitTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showResizeTip, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Only want to make it smaller?")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.creamLight)

                        Text("Keep your original format selected (marked with a dot), tap Resize, enter the size you want, then press Convert. The file stays the same type but gets smaller.")
                            .font(.system(size: 12, weight: .regular))
                            .foregroundStyle(Theme.creamLight.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)

                        Text("WAV and AIFF are uncompressed. To shrink them a lot, convert to M4A.")
                            .font(.system(size: 11, weight: .regular))
                            .foregroundStyle(Theme.creamLight.opacity(0.60))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(width: 260)
                }
            }
            .transition(.opacity)
        }
    }
}

// MARK: - STATE 4: CONVERTING, SUCCESS & FAILED

private struct ConvertingAndDoneView: View {
    @EnvironmentObject var vm: DropViewModel

    @State private var spinStartDate: Date       = .now
    @State private var settledRotation: Double   = 0
    @State private var ringScale: CGFloat        = 1.0
    @State private var arrowScale: CGFloat       = 1.0
    @State private var glow: Double              = 0.35
    @State private var ringCompletion: Double    = 0.0
    @State private var checkTrim: CGFloat        = 1.0
    @State private var showCompletionAnim        = false
    @State private var pulseScale: CGFloat       = 1.0
    @State private var pulseOpacity: Double      = 0.0
    @State private var symbolExitScale: CGFloat  = 1.0
    @State private var symbolExitOpacity: Double = 1.0
    @State private var dummyDropTarget           = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var showResultCard: Bool {
        vm.phase.isSuccess && !showCompletionAnim
    }

    private var badgeMode: CardBadgeMode {
        if showResultCard { return .success }
        if vm.phase.isFailed { return .failure }
        return .format(vm.originalFormatLabel)
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                PreviewCardView(
                    dimmed: vm.phase == .converting || showCompletionAnim || vm.phase.isFailed,
                    badgeMode: badgeMode,
                    isSuccessCard: showResultCard,
                    isDropTargetedBinding: $dummyDropTarget
                )
                .allowsHitTesting(showResultCard)

                if vm.phase == .converting || showCompletionAnim {
                    ZStack {
                        // Expanding soft cream pulse ring scaled to 64 pt symbol
                        Circle()
                            .stroke(Theme.creamLight.opacity(pulseOpacity), lineWidth: 2)
                            .frame(width: Metrics.convertingSymbolSize, height: Metrics.convertingSymbolSize)
                            .scaleEffect(pulseScale)

                        VStack(spacing: 8) {
                            TimelineView(.animation(minimumInterval: 1.0 / 60.0,
                                                    paused: vm.phase != .converting || reduceMotion)) { timeline in
                                let activeRotation: Double = {
                                    if vm.phase == .converting && !reduceMotion {
                                        let elapsed = timeline.date.timeIntervalSince(spinStartDate)
                                        return (elapsed * 180.0).truncatingRemainder(dividingBy: 360.0)
                                    }
                                    return settledRotation
                                }()

                                ShiftSymbol(
                                    ringRotation:        activeRotation,
                                    arrowOffset:         0,
                                    arrowScale:          arrowScale,
                                    ringScale:           ringScale,
                                    glow:                glow,
                                    isSuccessCheck:      showCompletionAnim,
                                    determinateProgress: vm.phase == .converting ? vm.conversionProgress : nil,
                                    ringCompletion:      ringCompletion,
                                    checkTrim:           checkTrim
                                )
                                .frame(width: Metrics.convertingSymbolSize, height: Metrics.convertingSymbolSize)
                            }

                            if vm.phase == .converting, let p = vm.conversionProgress {
                                Text("\(Int(p * 100))%")
                                    .font(Theme.captionFont)
                                    .foregroundStyle(Theme.creamLight.opacity(0.85))
                            }
                        }
                    }
                    .scaleEffect(symbolExitScale)
                    .opacity(symbolExitOpacity)
                    .allowsHitTesting(false)
                } else if case .failed(let message) = vm.phase {
                    VStack(spacing: 4) {
                        Text("Couldn't convert")
                            .font(Theme.primaryFont)
                            .foregroundStyle(Theme.creamLight)

                        Text(message)
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.creamLight.opacity(0.80))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                    }
                    .padding(.horizontal, 18)
                    .allowsHitTesting(false)
                }
            }

            // Floating bottom action capsules
            if case let .success(outputURL, _, _, _, _, _) = vm.phase, !showCompletionAnim {
                VStack(spacing: Metrics.captionGap) {
                    HStack(spacing: 8) {
                        Button {
                            vm.showInFinder()
                        } label: {
                            Text("Show in Finder")
                                .font(Theme.secondaryFont)
                                .foregroundStyle(Theme.espressoText)
                                .padding(.horizontal, 14)
                                .frame(height: Metrics.resultActionHeight)
                                .background(Theme.creamGradient, in: Capsule())
                                .shadow(color: .black.opacity(0.22), radius: 8, y: 4)
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.openOutput()
                        } label: {
                            FloatingDarkCapsule {
                                Text("Open")
                                    .font(Theme.secondaryFont)
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .frame(height: Metrics.resultActionHeight)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        vm.reset()
                    } label: {
                        Text("Convert another")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.creamLight.opacity(0.80))
                            .frame(minHeight: Metrics.minHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])

                    Text(outputURL.lastPathComponent)
                        .font(Theme.captionFont)
                        .foregroundStyle(Theme.creamLight.opacity(0.60))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: Metrics.detailsCardWidth)

                    if let openError = vm.openErrorMessage {
                        Text(openError)
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.coral)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.top, Metrics.actionButtonGap)
                .transition(.opacity)
            } else if vm.phase.isFailed {
                VStack(spacing: Metrics.captionGap) {
                    Button {
                        vm.startConversion()
                    } label: {
                        FloatingDarkCapsule {
                            Text("Try again")
                                .font(Theme.secondaryFont)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 18)
                                .frame(height: Metrics.resultActionHeight)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        vm.reset()
                    } label: {
                        Text("Choose another file")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.creamLight.opacity(0.80))
                            .frame(minHeight: Metrics.minHitTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                }
                .padding(.top, Metrics.actionButtonGap)
            }
        }
        .onAppear {
            if vm.phase == .converting { startConvertingAnimation() }
            else if vm.phase.isSuccess { runCompletionSequence() }
        }
        .onChange(of: vm.phase) { _, newPhase in
            if newPhase.isSuccess           { runCompletionSequence() }
            else if newPhase == .converting { startConvertingAnimation() }
            else if newPhase.isFailed       { stopOnFailure() }
        }
    }

    private func startConvertingAnimation() {
        showCompletionAnim = false
        spinStartDate      = .now
        settledRotation    = 0
        ringScale          = 1.0
        arrowScale         = 1.0
        glow               = 0.4
        ringCompletion     = 0.0
        checkTrim          = 1.0
        pulseScale         = 1.0
        pulseOpacity       = 0.0
        symbolExitScale    = 1.0
        symbolExitOpacity  = 1.0
    }

    private func runCompletionSequence() {
        if reduceMotion {
            showCompletionAnim = false
            return
        }

        // Phase A (0.0 s): stop revolving, snap arcs into full circle, draw checkmark, expand pulse ring
        showCompletionAnim = true
        checkTrim          = 0.0
        pulseScale         = 1.0
        pulseOpacity       = 0.65
        symbolExitScale    = 1.0
        symbolExitOpacity  = 1.0

        withAnimation(.spring(response: 0.42, dampingFraction: 0.76)) {
            settledRotation = 0
            ringCompletion  = 1.0
            ringScale       = 1.05
            arrowScale      = 1.08
            glow            = 0.85
        }

        withAnimation(.easeOut(duration: 0.40).delay(0.10)) {
            checkTrim = 1.0
        }

        withAnimation(.easeOut(duration: 0.70).delay(0.15)) {
            pulseScale   = 1.65
            pulseOpacity = 0.0
        }

        // Phase B (0.95 s): shrink and fade out symbol
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) {
            guard vm.phase.isSuccess else { return }
            withAnimation(.easeIn(duration: 0.35)) {
                symbolExitScale   = 0.75
                symbolExitOpacity = 0.0
            }
        }

        // Phase C (1.35 s): reveal result card
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.35) {
            guard vm.phase.isSuccess else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                showCompletionAnim = false
            }
        }
    }

    private func stopOnFailure() {
        showCompletionAnim = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            settledRotation = 0
            ringScale       = 1.0
            arrowScale      = 1.0
            glow            = 0.1
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(DropViewModel())
}
