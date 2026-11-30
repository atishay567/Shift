// Views/ContentView.swift
// Shift
// 4-state widget-style UI: Idle → Loading → File Details → Converting / Done.
//
// Restyle (2024): FileDetailsStateView now uses a large glass PREVIEW CARD with:
//   – X-button (glass circle, top-left of preview image)
//   – File-type badge (glass rounded square, top-right of preview image)
//   – Bold coral/amber "4.3MB → 887KB" size line
//   – Dimension pill (dark capsule)
//   – Format chips row that OVERLAPS the card's bottom edge by 16 pt
//
// All existing features remain: audio player, target-size, Show in Finder / Open,
// security-scoped bookmarks, never-overwrite rename, error handling, window drag,
// rounded corners via system only (no layer.cornerRadius), resize animations.

import SwiftUI
import UniformTypeIdentifiers
import AppKit

// MARK: - ShimmerModifier
/// Pulsing opacity 0.4 → 0.9 → 0.4, used while estimate is calculating.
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
    @AppStorage("defaultImageQuality")  private var defaultQuality: Double = 0.85
    @AppStorage("stripMetadataDefault") private var stripMetadata: Bool    = false

    @State private var isDropTargeted = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ZStack {
            // ── Layer 0: full-window drag handle (MUST receive hit tests) ──
            WindowDragHandle()
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    vm.handleDrop(providers: providers)
                    return true
                }

            // ── Layer 1: warm translucent background ──
            WidgetBackgroundView()
                .allowsHitTesting(false)

            // ── Layer 2: state content ──
            Group {
                switch vm.phase {
                case .idle:
                    IdleStateView(isDragOver: isDropTargeted)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))

                case .loading:
                    LoadingStateView()
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))

                case .details:
                    FileDetailsStateView()
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))

                case .converting, .done, .failed:
                    ConvertingAndDoneView()
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }
            .animation(
                reduceMotion ? .easeInOut(duration: 0.25) : .spring(response: 0.5, dampingFraction: 0.85),
                value: vm.phase
            )

            // ── Layer 3: toast ──
            if let toast = vm.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Theme.creamLight)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(Theme.creamLight.opacity(0.22), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        .padding(.bottom, 16)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .allowsHitTesting(false)
            }

            // ── Layer 4: 64-pt top drag strip (always draggable) ──
            VStack {
                WindowDragHandle()
                    .frame(height: 64)
                Spacer()
            }

            // ── Layer 5 (TOPMOST): custom window controls ──
            VStack {
                HStack {
                    WindowControlsView()
                    Spacer()
                }
                Spacer()
            }
        }
        .frame(width: vm.targetWindowSize.width, height: vm.targetWindowSize.height)
        .ignoresSafeArea(.all)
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
            vm.defaultImageQuality = defaultQuality
            vm.stripMetadata = stripMetadata
        }
        .onChange(of: defaultQuality) { _, v in vm.defaultImageQuality = v }
        .onChange(of: stripMetadata)  { _, v in vm.stripMetadata = v }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Custom Window Controls

private struct WindowControlsView: View {

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isHovering
                      ? Color(red: 0.98, green: 0.37, blue: 0.35)
                      : Color.white.opacity(0.22))
                .frame(width: 12, height: 12)
                .overlay {
                    if isHovering {
                        Image(systemName: "xmark")
                            .font(.system(size: 6, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.6))
                    }
                }
                .onTapGesture { NSApp.keyWindow?.close() }

            Circle()
                .fill(isHovering
                      ? Color(red: 0.98, green: 0.75, blue: 0.19)
                      : Color.white.opacity(0.22))
                .frame(width: 12, height: 12)
                .overlay {
                    if isHovering {
                        Image(systemName: "minus")
                            .font(.system(size: 6, weight: .bold))
                            .foregroundStyle(Color.black.opacity(0.6))
                    }
                }
                .onTapGesture { NSApp.keyWindow?.miniaturize(nil) }
        }
        .padding(.top, 16)
        .padding(.leading, 16)
        .onHover { isHovering = $0 }
        .animation(.easeInOut(duration: 0.15), value: isHovering)
    }
}

// MARK: - Warm Translucent Background

private struct WidgetBackgroundView: View {
    var body: some View {
        ZStack {
            VisualEffectMaterialView()

            LinearGradient(
                stops: [
                    .init(color: Theme.backgroundTopLeft.opacity(0.92),     location: 0.0),
                    .init(color: Theme.backgroundMid.opacity(0.76),         location: 0.50),
                    .init(color: Theme.backgroundBottomRight.opacity(0.92), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint:   .bottomTrailing
            )

            RadialGradient(
                colors: [.clear, .black.opacity(0.28)],
                center:      .center,
                startRadius: 90,
                endRadius:   340
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea(.all)
    }
}

private struct VisualEffectMaterialView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material     = .hudWindow
        view.blendingMode = .behindWindow
        view.state        = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

// MARK: - STATE 1: IDLE (360 × 360)

private struct IdleStateView: View {
    @EnvironmentObject var vm: DropViewModel
    let isDragOver: Bool

    @State private var breathing = false

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            ShiftSymbol(
                ringRotation: 0,
                arrowOffset:  0,
                arrowScale:   isDragOver ? 1.06 : (breathing ? 1.03 : 1.0),
                ringScale:    isDragOver ? 1.06 : (breathing ? 1.03 : 1.0),
                glow:         isDragOver ? 1.0  : (breathing ? 0.22 : 0.06),
                ringSpread:   isDragOver ? 8 : 0
            )
            .frame(width: 198, height: 198)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: isDragOver)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 3.0).repeatForever(autoreverses: true)) {
                    breathing = true
                }
            }

            HStack(spacing: 5) {
                Text("Drop a file or")
                    .foregroundStyle(Theme.creamLight.opacity(0.82))

                Button {
                    vm.openBrowsePanel()
                } label: {
                    Text("Browse")
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.creamLight)
                        .underline(true, color: Theme.creamLight.opacity(0.45))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("o", modifiers: .command)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Theme.creamLight.opacity(0.22), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)

            Spacer()
        }
        .padding(28)
    }
}

// MARK: - STATE 2: LOADING (360 × 360)

private struct LoadingStateView: View {
    @EnvironmentObject var vm: DropViewModel

    @State private var startDate: Date    = .now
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

            VStack(spacing: 20) {
                Spacer()

                ShiftSymbol(
                    ringRotation: rotation,
                    arrowOffset:  arrowOffset,
                    arrowScale:   arrowScale,
                    ringScale:    ringScale,
                    glow:         glow
                )
                .frame(width: 198, height: 198)
                .opacity(reduceMotion ? (fadePulse ? 0.55 : 1.0) : 1.0)

                Text("Inspecting file…")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.creamLight.opacity(0.75))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: Capsule())

                Spacer()
            }
            .padding(28)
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
                arrowScale = 1.04; arrowOffset = 8
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.75)) {
                arrowScale = 1.0; arrowOffset = 0
            }
        }
    }
}

// MARK: - STATE 3: FILE DETAILS (440 × 730 / 806)

private struct FileDetailsStateView: View {
    @EnvironmentObject var vm: DropViewModel
    @ObservedObject private var folderManager = OutputFolderManager.shared
    @Namespace private var chipNamespace

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // Combined secondary info line used in audio card
    private var secondaryLine: String {
        guard let file = vm.currentFile else { return "" }
        var parts: [String] = [file.typeDescription, file.formattedSize]
        parts += file.detailTags.filter { $0 != file.typeDescription && $0 != file.formattedSize }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {

            // ── Preview Card (glass card, full width minus outer padding) ──────
            PreviewCardView(secondaryLine: secondaryLine, chipNamespace: chipNamespace)
                .padding(.horizontal, Theme.outerPadding)
                .padding(.top, 44)   // leave room below window controls row

            // ── Format chips row: overlaps card bottom by chipOverlap ─────────
            FormatChipsRow(chipNamespace: chipNamespace)
                .padding(.horizontal, Theme.outerPadding)
                .offset(y: -Theme.chipOverlap)
                .zIndex(1)

            // ── Shrink row ────────────────────────────────────────────────────
            HStack(spacing: 12) {
                Text("Want to shrink it too?")
                    .font(.subheadline)
                    .foregroundStyle(Theme.creamLight.opacity(0.82))

                Spacer()

                Picker("", selection: $vm.wantsShrink) {
                    Text("No").tag(false)
                    Text("Yes").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
            }
            .padding(.horizontal, Theme.outerPadding)
            // compensate offset so gap between chips and shrink row stays 8 pt
            .padding(.top, Theme.itemGap - Theme.chipOverlap)

            // ── Target-size bar (only when Yes) ───────────────────────────────
            if vm.wantsShrink {
                TargetSizeBarView()
                    .padding(.horizontal, Theme.outerPadding)
                    .padding(.top, 16)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            Spacer(minLength: 20)

            // ── Convert button ────────────────────────────────────────────────
            Button {
                vm.startConversion()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                    Text("Convert")
                        .fontWeight(.semibold)
                }
                .font(.body)
                .foregroundStyle(Theme.espressoText)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Theme.creamGradient, in: Capsule())
                .shadow(color: .black.opacity(0.32), radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .padding(.horizontal, Theme.outerPadding)

            // ── "Saving to" caption ───────────────────────────────────────────
            HStack(spacing: 4) {
                Image(systemName: "folder")
                    .font(.caption2)
                Text("Saving to: \(folderManager.savedFolderName ?? "Ask on first convert")")
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Button("Change") {
                    folderManager.promptForOutputFolder()
                }
                .buttonStyle(.plain)
            }
            .font(.caption2)
            .foregroundStyle(Theme.creamLight.opacity(0.60))
            .padding(.top, 8)
            .padding(.horizontal, Theme.outerPadding)
            .padding(.bottom, 24)
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.85),
            value: vm.wantsShrink
        )
    }
}

// MARK: - Preview Card

private struct PreviewCardView: View {
    @EnvironmentObject var vm: DropViewModel
    let secondaryLine: String
    var chipNamespace: Namespace.ID

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Main glass card
            VStack(spacing: 0) {
                // ── Top preview area ──────────────────────────────────────────
                ZStack(alignment: .top) {
                    previewOrAudioContent
                        .padding(12)

                    // X button (top-left, calls vm.reset())
                    HStack {
                        closeButton
                        Spacer()
                        typeBadge
                    }
                    .padding(12)
                }

                // ── Size line + dimension pill ────────────────────────────────
                VStack(spacing: 8) {
                    sizeLine
                    if let dimStr = dimensionString {
                        dimensionPill(dimStr)
                    }
                }
                .padding(.vertical, 16)
                .padding(.horizontal, 20)
                // Extra bottom space so overlapping chips don't cover the pill
                .padding(.bottom, Theme.chipOverlap)
            }
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.40), radius: 24, y: 12)
        }
    }

    // MARK: Close button (glass circle, X icon)
    private var closeButton: some View {
        Button {
            vm.reset()
        } label: {
            ZStack {
                Circle()
                    .fill(.ultraThinMaterial)
                    .frame(width: 32, height: 32)
                    .overlay {
                        Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    }
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.creamLight)
            }
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.escape, modifiers: [])
        .help("Choose another file")
    }

    // MARK: Type badge (glass rounded square, SF Symbol)
    private var typeBadge: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.ultraThinMaterial)
                .frame(width: 32, height: 32)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                }
            Image(systemName: vm.currentFile?.category.sfSymbol ?? "doc")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Theme.creamLight)
        }
    }

    // MARK: Preview or audio content
    @ViewBuilder
    private var previewOrAudioContent: some View {
        if let file = vm.currentFile, file.utType.conforms(to: .audio) {
            // Audio: embed the player card content (without its outer container)
            AudioPlayerCard(
                file: file,
                secondaryLine: secondaryLine,
                isCalculatingEstimate: vm.isCalculatingEstimate,
                estimateSummaryText: vm.estimateSummaryText,
                playerVM: vm.audioPlayer
            )
            .id(file.url)
        } else {
            // Image / PDF / Video: thumbnail
            thumbnailView
        }
    }

    @ViewBuilder
    private var thumbnailView: some View {
        if let file = vm.currentFile {
            Group {
                if let thumb = file.thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.previewRadius, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: Theme.previewRadius, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                        .frame(maxWidth: .infinity)
                        .frame(height: 200)
                        .overlay {
                            Image(systemName: file.category.sfSymbol)
                                .font(.system(size: 48))
                                .foregroundStyle(Theme.creamLight.opacity(0.55))
                        }
                }
            }
            .shadow(color: .black.opacity(0.35), radius: 12, y: 6)
        }
    }

    // MARK: Size line "4.3MB → 887KB"
    @ViewBuilder
    private var sizeLine: some View {
        HStack(spacing: 10) {
            // Original size — coral gradient
            Text(vm.originalSizeString)
                .foregroundStyle(Theme.coralGradient)

            Image(systemName: "arrow.right")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.creamLight.opacity(0.55))

            // Estimated / output size — amber gradient (or cream if larger)
            if vm.isCalculatingEstimate {
                Text("—")
                    .modifier(ShimmerModifier())
                    .foregroundStyle(Theme.creamLight.opacity(0.6))
            } else {
                let str = vm.estimatedOutputSizeString
                if vm.estimateIsLarger {
                    Text(str)
                        .foregroundStyle(Theme.creamLight.opacity(0.75))
                        .contentTransition(.numericText())
                } else {
                    Text(str)
                        .foregroundStyle(Theme.amberGradient)
                        .contentTransition(.numericText())
                }
            }
        }
        .font(Theme.sizeLabelFont)
        .animation(
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                ? .easeInOut(duration: 0.25)
                : .spring(response: 0.4, dampingFraction: 0.85),
            value: vm.estimateSummaryText
        )
    }

    // MARK: Dimension pill
    private func dimensionPill(_ text: String) -> some View {
        Text(text)
            .font(Theme.pillFont)
            .foregroundStyle(Theme.creamLight)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Theme.dimensionPillBg, in: Capsule())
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

// MARK: - Format Chips Row

private struct FormatChipsRow: View {
    @EnvironmentObject var vm: DropViewModel
    var chipNamespace: Namespace.ID

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if let file = vm.currentFile {
                    switch file.category {
                    case .image:
                        ForEach(vm.availableImageFormats) { fmt in
                            let isCurrent = (vm.currentImageSourceFormat == fmt)
                            formatChip(
                                title:      fmt.rawValue,
                                isDot:      isCurrent,
                                isSelected: vm.selectedImageFormat == fmt
                            ) { vm.selectedImageFormat = fmt }
                        }
                    case .pdf:
                        ForEach(vm.availablePDFFormats) { fmt in
                            formatChip(title: fmt.rawValue, isDot: false,
                                       isSelected: vm.selectedPDFFormat == fmt)
                            { vm.selectedPDFFormat = fmt }
                        }
                    case .audio:
                        ForEach(vm.availableAudioFormats) { fmt in
                            formatChip(title: fmt.rawValue, isDot: false,
                                       isSelected: vm.selectedAudioFormat == fmt)
                            { vm.selectedAudioFormat = fmt }
                        }
                    case .video:
                        ForEach(vm.availableVideoFormats) { fmt in
                            formatChip(title: fmt.rawValue, isDot: false,
                                       isSelected: vm.selectedVideoFormat == fmt)
                            { vm.selectedVideoFormat = fmt }
                        }
                    case .unsupported:
                        EmptyView()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
        .frame(height: 44)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.30), radius: 10, y: 4)
    }

    @ViewBuilder
    private func formatChip(title: String, isDot: Bool, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.82)) {
                action()
            }
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(Theme.chipFont.weight(isSelected ? .semibold : .medium))
                if isDot {
                    Circle()
                        .frame(width: 4, height: 4)
                        .opacity(0.7)
                }
            }
            .foregroundStyle(isSelected ? Theme.creamLight : Theme.espressoText.opacity(0.85))
            .padding(.horizontal, 12)
            .frame(height: 30)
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
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Target Size Bar

private struct TargetSizeBarView: View {
    @EnvironmentObject var vm: DropViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                TextField("Target size", text: $vm.targetSizeText)
                    .textFieldStyle(.plain)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(Theme.creamLight)
                    .frame(maxWidth: .infinity)

                Picker("", selection: $vm.targetSizeUnit) {
                    ForEach(TargetSizeUnit.allCases) { unit in
                        Text(unit.rawValue).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 140)
            }
            .padding(.horizontal, 16)
            .frame(height: 52)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.creamLight.opacity(0.20), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.20), radius: 8, y: 3)

            if let hint = vm.estimateHintText {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(Theme.creamLight.opacity(0.78))
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - STATE 4: CONVERTING & DONE (440 × 460)

private struct ConvertingAndDoneView: View {
    @EnvironmentObject var vm: DropViewModel

    @State private var spinStartDate: Date     = .now
    @State private var settledRotation: Double = 0
    @State private var ringScale: CGFloat      = 1.0
    @State private var arrowScale: CGFloat     = 1.0
    @State private var glow: Double            = 0.35

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            // Symbol card
            VStack(spacing: 18) {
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
                        ringRotation:         activeRotation,
                        arrowOffset:          0,
                        arrowScale:           arrowScale,
                        ringScale:            ringScale,
                        glow:                 glow,
                        isSuccessCheck:       vm.phase == .done,
                        determinateProgress:  vm.phase == .converting ? vm.conversionProgress : nil
                    )
                    .frame(width: 108, height: 108)
                }

                if vm.phase == .converting {
                    VStack(spacing: 8) {
                        Text("Converting…")
                            .font(.headline)
                            .foregroundStyle(Theme.creamLight)

                        if let p = vm.conversionProgress {
                            Text("\(Int(p * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.creamLight.opacity(0.75))
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                } else if vm.phase == .done {
                    VStack(spacing: 8) {
                        Text(vm.outputURL?.lastPathComponent ?? "Done")
                            .font(.headline)
                            .foregroundStyle(Theme.creamLight)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        sizeComparisonText
                    }
                } else if vm.phase.isFailed {
                    Text(vm.phase.failureMessage ?? "Conversion failed")
                        .font(.subheadline)
                        .foregroundStyle(Theme.creamLight.opacity(0.88))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.20), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.35), radius: 20, y: 10)
            .padding(.horizontal, Theme.outerPadding)

            // Action buttons
            if vm.phase == .done {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Button {
                            vm.showInFinder()
                        } label: {
                            Label("Show in Finder", systemImage: "folder")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Theme.creamLight)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(.ultraThinMaterial, in: Capsule())
                                .overlay {
                                    Capsule().strokeBorder(Theme.creamLight.opacity(0.22), lineWidth: 1)
                                }
                        }
                        .buttonStyle(.plain)

                        Button {
                            vm.openOutput()
                        } label: {
                            Label("Open", systemImage: "arrow.up.right.square")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.espressoText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(Theme.creamGradient, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    Button {
                        vm.reset()
                    } label: {
                        Text("Convert another")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.espressoText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(Theme.creamLight, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                }

                if let openError = vm.openErrorMessage {
                    Text(openError)
                        .font(.caption)
                        .foregroundStyle(Color.red.opacity(0.95))
                        .multilineTextAlignment(.center)
                }
            } else if vm.phase.isFailed {
                HStack(spacing: 12) {
                    Button {
                        vm.reset()
                    } label: {
                        Text("Convert another")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.creamLight)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])

                    Spacer()

                    Button {
                        vm.startConversion()
                    } label: {
                        Label("Try again", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.espressoText)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(Theme.creamLight, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()
        }
        .padding(.horizontal, Theme.outerPadding)
        .padding(.vertical, 24)
        .onAppear {
            if vm.phase == .converting { startConvertingAnimation() }
            else if vm.phase == .done  { lockIntoSuccess() }
        }
        .onChange(of: vm.phase) { _, newPhase in
            if newPhase == .done            { lockIntoSuccess() }
            else if newPhase == .converting { startConvertingAnimation() }
            else if newPhase.isFailed       { stopOnFailure() }
        }
    }

    @ViewBuilder
    private var sizeComparisonText: some View {
        let origBytes = vm.currentFile?.fileSizeBytes ?? 0
        let origStr   = SizeEstimator.formattedSize(origBytes)
        let finalStr  = vm.outputFileSizeBytes.map(SizeEstimator.formattedSize) ?? "—"

        VStack(spacing: 4) {
            Text("\(origStr) → \(finalStr)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Theme.creamLight.opacity(0.88))

            if let targetBytes = vm.lastTargetBytes {
                Text("Target was \(SizeEstimator.formattedSize(targetBytes))")
                    .font(.caption)
                    .foregroundStyle(Theme.creamLight.opacity(0.68))
            }

            if let hint = vm.estimateHintText {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(Theme.creamLight.opacity(0.72))
            }
        }
    }

    private func startConvertingAnimation() {
        spinStartDate   = .now
        settledRotation = 0
        ringScale       = 1.0
        arrowScale      = 1.0
        glow            = 0.4
    }

    private func lockIntoSuccess() {
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.45, dampingFraction: 0.72)) {
            settledRotation = 0
            ringScale       = 1.04
            arrowScale      = 1.08
            glow            = 0.85
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                ringScale  = 1.0
                arrowScale = 1.0
                glow       = 0.25
            }
        }
    }

    private func stopOnFailure() {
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
