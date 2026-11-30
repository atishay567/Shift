// Views/ContentView.swift
// Shift
// 4-state widget-style UI: Idle → Loading → File Details → Converting / Done.
//
// Bug fixes applied here:
//  BUG 1 – Window drag: DragHandleView (full background) + top-56-pt strip
//           custom close/minimize buttons (WindowControlsView).
//  BUG 2 – Square corners: .clipShape on root; window background is .clear;
//           no strokeBorder that extends outside the clip.
//  BUG 3 – Cluttered UI: 28 pt horizontal padding, 24 pt section gaps,
//           single combined secondary info line, format bar above card (no
//           overlap), target-size bar + Convert button full-width 52 pt.

import SwiftUI
import UniformTypeIdentifiers
import AppKit

// MARK: - Cream & Palette Constants
private enum ShiftPalette {
    static let brownTopLeft     = Color(red: 0x2A / 255.0, green: 0x22 / 255.0, blue: 0x1B / 255.0)
    static let taupeMiddle      = Color(red: 0x8A / 255.0, green: 0x7F / 255.0, blue: 0x6E / 255.0)
    static let oliveBottomRight = Color(red: 0x2E / 255.0, green: 0x3A / 255.0, blue: 0x2B / 255.0)

    static let creamLight       = Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0)
    static let creamDark        = Color(red: 0xD9 / 255.0, green: 0xCD / 255.0, blue: 0xB4 / 255.0)
    static let espressoText     = Color(red: 0x24 / 255.0, green: 0x1D / 255.0, blue: 0x17 / 255.0)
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
            // This is the bottommost layer. Interactive controls sit above it
            // in ZStack order and win hit-testing naturally (frontmost first).
            // Do NOT use .allowsHitTesting(false) here — the view must receive
            // mouseDown to call window.performDrag(with:).
            WindowDragHandle()
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    // Drop is handled here on the background so the drag handle
                    // layer receives it; the full-ZStack .onDrop is removed to
                    // prevent it from swallowing mouse-down before the drag handle.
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
                        .foregroundStyle(ShiftPalette.creamLight)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay {
                            Capsule().strokeBorder(ShiftPalette.creamLight.opacity(0.22), lineWidth: 1)
                        }
                        .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                        .padding(.bottom, 16)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .allowsHitTesting(false)
            }

            // ── Layer 4: 64-pt top drag strip (full width, above state content) ──
            // Sits above state content so the top bar is always draggable.
            // WindowControlsView and "Choose another file" sit ABOVE this in Layer 5.
            // No .allowsHitTesting(false) — it must receive mouseDown.
            VStack {
                WindowDragHandle()
                    .frame(height: 64)
                Spacer()
            }

            // ── Layer 5 (TOPMOST): custom window controls & top-right back button ──
            // Placed ABOVE the 64-pt drag strip so buttons capture clicks first.
            VStack {
                HStack {
                    WindowControlsView()
                    Spacer()
                    if vm.phase == .details {
                        Button {
                            vm.reset()
                        } label: {
                            Image(systemName: "arrow.uturn.left.circle.fill")
                                .font(.title3)
                                .foregroundStyle(ShiftPalette.creamLight.opacity(0.70))
                                .symbolRenderingMode(.hierarchical)
                        }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.escape, modifiers: [])
                        .help("Choose another file")
                        .padding(.top, 16)
                        .padding(.trailing, 28)
                    }
                }
                Spacer()
            }
        }
        .frame(width: vm.targetWindowSize.width, height: vm.targetWindowSize.height)
        .ignoresSafeArea(.all)
        // WindowAccessor drives the actual NSWindow frame.
        .background(
            WindowAccessor(targetSize: vm.targetWindowSize) { window in
                vm.mainWindow = window
            }
        )
        // isDropTargeted observer (binding fed to Layer 0's .onDrop above)
        .onChange(of: isDropTargeted) { _, newValue in
            vm.isDragOver = newValue
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            // Only stop when the main Shift window itself closes (not popup Menus or panels)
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

// MARK: - Custom Window Controls (Fix BUG 1)

private struct WindowControlsView: View {

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 8) {
            // Close button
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

            // Minimize button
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
                    .init(color: ShiftPalette.brownTopLeft.opacity(0.92),     location: 0.0),
                    .init(color: ShiftPalette.taupeMiddle.opacity(0.76),      location: 0.50),
                    .init(color: ShiftPalette.oliveBottomRight.opacity(0.92), location: 1.0)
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

            // Glass pill: "Drop a file or Browse"
            HStack(spacing: 5) {
                Text("Drop a file or")
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.82))

                Button {
                    vm.openBrowsePanel()
                } label: {
                    Text("Browse")
                        .fontWeight(.semibold)
                        .foregroundStyle(ShiftPalette.creamLight)
                        .underline(true, color: ShiftPalette.creamLight.opacity(0.45))
                }
                .buttonStyle(.plain)
                .keyboardShortcut("o", modifiers: .command)
            }
            .font(.subheadline)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay {
                Capsule().strokeBorder(ShiftPalette.creamLight.opacity(0.22), lineWidth: 1)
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
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.75))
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

// MARK: - STATE 3: FILE DETAILS (440 × 700 / 760)

private struct FileDetailsStateView: View {
    @EnvironmentObject var vm: DropViewModel
    @ObservedObject private var folderManager = OutputFolderManager.shared
    @Namespace private var chipNamespace

    private var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    // Combined secondary info line: "PNG · 2.4 MB · 3024×4032"
    private var secondaryLine: String {
        guard let file = vm.currentFile else { return "" }
        var parts: [String] = [file.typeDescription, file.formattedSize]
        parts += file.detailTags.filter { $0 != file.typeDescription && $0 != file.formattedSize }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(spacing: 0) {

            // ── Top bar spacer (actual back button sits above drag strip in Layer 7) ──
            HStack {
                Spacer()
                Image(systemName: "arrow.uturn.left.circle.fill")
                    .font(.title3)
                    .hidden()
            }
            .padding(.top, 16)
            .padding(.horizontal, 28)

            // ── Format bar (glass pill, NOT overlapping card) ──────────────
            floatingFormatBar
                .padding(.top, 12)
                .padding(.horizontal, 28)

            // ── Preview card (Audio player for .audio files, standard card otherwise) ──
            if let file = vm.currentFile, file.utType.conforms(to: .audio) {
                AudioPlayerCard(
                    file: file,
                    secondaryLine: secondaryLine,
                    isCalculatingEstimate: vm.isCalculatingEstimate,
                    estimateSummaryText: vm.estimateSummaryText,
                    playerVM: vm.audioPlayer
                )
                .id(file.url)
                .padding(.top, 16)
                .padding(.horizontal, 28)
            } else {
                previewCard
                    .padding(.top, 16)
                    .padding(.horizontal, 28)
            }

            // ── Shrink row ─────────────────────────────────────────────────
            HStack(spacing: 12) {
                Text("Want to shrink it too?")
                    .font(.subheadline)
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.82))

                Spacer()

                Picker("", selection: $vm.wantsShrink) {
                    Text("No").tag(false)
                    Text("Yes").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 112)
            }
            .padding(.top, 24)
            .padding(.horizontal, 28)

            // ── Target-size bar (only when Yes) ───────────────────────────
            if vm.wantsShrink {
                targetSizeBar
                    .padding(.top, 16)
                    .padding(.horizontal, 28)
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
            }

            Spacer(minLength: 24)

            // ── Convert button (full-width, 52 pt) ────────────────────────
            Button {
                vm.startConversion()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                    Text("Convert")
                        .fontWeight(.semibold)
                }
                .font(.body)
                .foregroundStyle(ShiftPalette.espressoText)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(
                    LinearGradient(
                        colors: [ShiftPalette.creamLight, ShiftPalette.creamDark],
                        startPoint: .top,
                        endPoint:   .bottom
                    ),
                    in: Capsule()
                )
                .shadow(color: .black.opacity(0.32), radius: 12, y: 5)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .padding(.horizontal, 28)

            // ── "Saving to" caption ────────────────────────────────────────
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
            .foregroundStyle(ShiftPalette.creamLight.opacity(0.60))
            .padding(.top, 8)
            .padding(.horizontal, 28)
            .padding(.bottom, 28)
        }
        .animation(
            reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.85),
            value: vm.wantsShrink
        )
    }

    // MARK: Format Bar

    @ViewBuilder
    private var floatingFormatBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Text("Convert to")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.65))
                    .padding(.leading, 6)
                    .padding(.trailing, 2)

                if let file = vm.currentFile {
                    switch file.category {
                    case .image:
                        ForEach(vm.availableImageFormats) { fmt in
                            let isCurrent = (vm.currentImageSourceFormat == fmt)
                            formatChip(
                                title:      isCurrent ? "\(fmt.rawValue) •" : fmt.rawValue,
                                isSelected: vm.selectedImageFormat == fmt
                            ) { vm.selectedImageFormat = fmt }
                        }
                    case .pdf:
                        ForEach(vm.availablePDFFormats) { fmt in
                            formatChip(title: fmt.rawValue,
                                       isSelected: vm.selectedPDFFormat == fmt
                            ) { vm.selectedPDFFormat = fmt }
                        }
                    case .audio:
                        ForEach(vm.availableAudioFormats) { fmt in
                            formatChip(title: fmt.rawValue,
                                       isSelected: vm.selectedAudioFormat == fmt
                            ) { vm.selectedAudioFormat = fmt }
                        }
                    case .video:
                        ForEach(vm.availableVideoFormats) { fmt in
                            formatChip(title: fmt.rawValue,
                                       isSelected: vm.selectedVideoFormat == fmt
                            ) { vm.selectedVideoFormat = fmt }
                        }
                    case .unsupported:
                        EmptyView()
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .frame(height: 52)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay {
            Capsule().strokeBorder(ShiftPalette.creamLight.opacity(0.24), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }

    @ViewBuilder
    private func formatChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.35, dampingFraction: 0.82)) {
                action()
            }
        } label: {
            Text(title)
                .font(.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? ShiftPalette.espressoText : ShiftPalette.creamLight.opacity(0.88))
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(ShiftPalette.creamLight)
                            .matchedGeometryEffect(id: "formatChip", in: chipNamespace)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    // MARK: Preview Card

    private var previewCard: some View {
        VStack(spacing: 12) {
            if let file = vm.currentFile {
                // Thumbnail
                Group {
                    if let thumb = file.thumbnail {
                        Image(nsImage: thumb)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 160, maxHeight: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    } else {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.white.opacity(0.08))
                            .frame(width: 120, height: 120)
                            .overlay {
                                Image(systemName: file.category.sfSymbol)
                                    .font(.largeTitle)
                                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.7))
                            }
                    }
                }
                .shadow(color: .black.opacity(0.35), radius: 12, y: 6)

                // File name (17 pt semibold)
                Text(file.displayName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(ShiftPalette.creamLight)
                    .lineLimit(1)
                    .truncationMode(.middle)

                // Combined secondary line (12 pt, 60 % opacity)
                Text(secondaryLine)
                    .font(.system(size: 12))
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.60))
                    .lineLimit(1)
                    .truncationMode(.middle)

                // Estimate line
                HStack(spacing: 6) {
                    if vm.isCalculatingEstimate {
                        ProgressView().controlSize(.mini)
                        Text("Calculating…")
                            .font(.system(size: 12))
                            .foregroundStyle(ShiftPalette.creamLight.opacity(0.75))
                    } else if let summary = vm.estimateSummaryText {
                        Text(summary)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(ShiftPalette.creamLight.opacity(0.88))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else {
                        Text(file.typeDescription)
                            .font(.system(size: 12))
                            .foregroundStyle(ShiftPalette.creamLight.opacity(0.60))
                    }
                }
                .frame(height: 18)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
        .padding(.horizontal, 20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(ShiftPalette.creamLight.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
    }

    // MARK: Target-Size Bar

    private var targetSizeBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                TextField("Target size", text: $vm.targetSizeText)
                    .textFieldStyle(.plain)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(ShiftPalette.creamLight)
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
                    .strokeBorder(ShiftPalette.creamLight.opacity(0.20), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.20), radius: 8, y: 3)

            if let hint = vm.estimateHintText {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.78))
                    .padding(.horizontal, 4)
            }
        }
    }
}

// MARK: - STATE 4: CONVERTING & DONE (440 × 460)

private struct ConvertingAndDoneView: View {
    @EnvironmentObject var vm: DropViewModel

    @State private var spinStartDate: Date  = .now
    @State private var settledRotation: Double = 0
    @State private var ringScale: CGFloat   = 1.0
    @State private var arrowScale: CGFloat  = 1.0
    @State private var glow: Double         = 0.35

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
                            .foregroundStyle(ShiftPalette.creamLight)

                        if let p = vm.conversionProgress {
                            Text("\(Int(p * 100))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(ShiftPalette.creamLight.opacity(0.75))
                        } else {
                            ProgressView().controlSize(.small)
                        }
                    }
                } else if vm.phase == .done {
                    VStack(spacing: 8) {
                        Text(vm.outputURL?.lastPathComponent ?? "Done")
                            .font(.headline)
                            .foregroundStyle(ShiftPalette.creamLight)
                            .lineLimit(1)
                            .truncationMode(.middle)

                        sizeComparisonText
                    }
                } else if let errorMsg = vm.phase.failureMessage {
                    VStack(spacing: 8) {
                        Text("Conversion Failed")
                            .font(.headline)
                            .foregroundStyle(ShiftPalette.creamLight)

                        Text(errorMsg)
                            .font(.caption)
                            .foregroundStyle(Color.red.opacity(0.95))
                            .multilineTextAlignment(.center)
                            .lineLimit(3)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(ShiftPalette.creamLight.opacity(0.18), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.28), radius: 14, y: 6)

            // Action buttons
            if vm.phase == .done {
                HStack(spacing: 10) {
                    Button {
                        vm.showInFinder()
                    } label: {
                        Label("Show in Finder", systemImage: "folder")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ShiftPalette.creamLight)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(ShiftPalette.creamLight.opacity(0.22), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)

                    Button {
                        vm.openOutput()
                    } label: {
                        Label("Open", systemImage: "arrow.up.forward.app")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(ShiftPalette.creamLight)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(.ultraThinMaterial, in: Capsule())
                            .overlay {
                                Capsule().strokeBorder(ShiftPalette.creamLight.opacity(0.22), lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        vm.reset()
                    } label: {
                        Text("Convert another")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ShiftPalette.espressoText)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(ShiftPalette.creamLight, in: Capsule())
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
                            .foregroundStyle(ShiftPalette.creamLight)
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
                            .foregroundStyle(ShiftPalette.espressoText)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 9)
                            .background(ShiftPalette.creamLight, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .onAppear {
            if vm.phase == .converting { startConvertingAnimation() }
            else if vm.phase == .done  { lockIntoSuccess() }
        }
        .onChange(of: vm.phase) { _, newPhase in
            if newPhase == .done           { lockIntoSuccess() }
            else if newPhase == .converting { startConvertingAnimation() }
            else if newPhase.isFailed      { stopOnFailure() }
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
                .foregroundStyle(ShiftPalette.creamLight.opacity(0.88))

            if let targetBytes = vm.lastTargetBytes {
                Text("Target was \(SizeEstimator.formattedSize(targetBytes))")
                    .font(.caption)
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.68))
            }

            if let hint = vm.estimateHintText {
                Text(hint)
                    .font(.caption2)
                    .foregroundStyle(ShiftPalette.creamLight.opacity(0.72))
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
