// Views/AudioPlayerCard.swift
// Shift
// Audio preview & playback card shown in FileDetailsStateView for .audio files.

import SwiftUI
import AppKit

// MARK: - Palette (matches ContentView)
private enum AudioCardPalette {
    static let creamLight   = Color(red: 0xEF / 255.0, green: 0xE6 / 255.0, blue: 0xD2 / 255.0)
    static let espressoText = Color(red: 0x24 / 255.0, green: 0x1D / 255.0, blue: 0x17 / 255.0)
}

// MARK: - Pressable Button Style (scale 0.92 on press)
private struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - AudioPlayerCard

struct AudioPlayerCard: View {
    let file: FileItem
    let secondaryLine: String
    let isCalculatingEstimate: Bool
    let estimateSummaryText: String?

    @ObservedObject var playerVM: AudioPlayerViewModel

    @State private var keyMonitor: Any?

    var body: some View {
        VStack(spacing: 16) {
            // 1. Artwork area (120 x 120, 20 pt radius)
            artworkView

            // 2. File name + single caption line (type, size, duration)
            VStack(spacing: 4) {
                Text(file.displayName)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AudioCardPalette.creamLight)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(secondaryLine)
                    .font(.system(size: 12))
                    .foregroundStyle(AudioCardPalette.creamLight.opacity(0.60))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            if playerVM.isUnavailable {
                Text("Preview unavailable")
                    .font(.caption)
                    .foregroundStyle(AudioCardPalette.creamLight.opacity(0.60))
                    .padding(.vertical, 8)
            } else {
                // 3. Scrub slider + elapsed / remaining time
                AudioScrubSlider(
                    currentTime: $playerVM.currentTime,
                    duration: playerVM.duration,
                    isDragging: $playerVM.isDraggingSlider,
                    onSeek: { newTime in
                        playerVM.seek(to: newTime)
                    }
                )

                // 4 & 5. Transport controls (centered, 24 pt spacing) + speed pill on right
                ZStack {
                    HStack(spacing: 24) {
                        Button {
                            playerVM.skip(by: -10)
                        } label: {
                            Image(systemName: "gobackward.10")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(AudioCardPalette.creamLight.opacity(0.92))
                                .frame(minWidth: 36, minHeight: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .help("Back 10 seconds (Left Arrow)")

                        Button {
                            playerVM.togglePlay()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(AudioCardPalette.creamLight)
                                    .frame(width: 44, height: 44)
                                    .shadow(color: .black.opacity(0.28), radius: 8, y: 3)

                                Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(AudioCardPalette.espressoText)
                                    .offset(x: playerVM.isPlaying ? 0 : 1)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .help(playerVM.isPlaying ? "Pause (Space)" : "Play (Space)")

                        Button {
                            playerVM.skip(by: 10)
                        } label: {
                            Image(systemName: "goforward.10")
                                .font(.system(size: 17, weight: .medium))
                                .foregroundStyle(AudioCardPalette.creamLight.opacity(0.92))
                                .frame(minWidth: 36, minHeight: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(ScalePressButtonStyle())
                        .help("Forward 10 seconds (Right Arrow)")
                    }

                    // Playback speed pill pinned to the right edge of the row
                    HStack {
                        Spacer()
                        speedMenu
                    }
                }
            }

            // Live estimated output size line
            HStack(spacing: 6) {
                if isCalculatingEstimate {
                    ProgressView().controlSize(.mini)
                    Text("Calculating…")
                        .font(.system(size: 12))
                        .foregroundStyle(AudioCardPalette.creamLight.opacity(0.75))
                } else if let summary = estimateSummaryText {
                    Text(summary)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AudioCardPalette.creamLight.opacity(0.88))
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else {
                    Text(file.typeDescription)
                        .font(.system(size: 12))
                        .foregroundStyle(AudioCardPalette.creamLight.opacity(0.60))
                }
            }
            .frame(height: 18)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .padding(.horizontal, 20)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(AudioCardPalette.creamLight.opacity(0.16), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .onAppear {
            installKeyMonitor()
        }
        .onDisappear {
            removeKeyMonitor()
        }
    }

    // MARK: - Artwork View

    @ViewBuilder
    private var artworkView: some View {
        Group {
            if let artwork = playerVM.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 120, height: 120)
                    .overlay {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(AudioCardPalette.creamLight.opacity(0.16), lineWidth: 1)
                    }
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 38, weight: .medium))
                            .foregroundStyle(AudioCardPalette.creamLight.opacity(0.82))
                    }
            }
        }
        .shadow(color: .black.opacity(0.32), radius: 12, y: 6)
    }

    // MARK: - Speed Menu

    private var speedMenu: some View {
        Menu {
            ForEach(AudioPlayerViewModel.availableRates, id: \.self) { option in
                Button {
                    playerVM.setSpeed(option)
                } label: {
                    HStack {
                        Text(AudioPlayerViewModel.formatRate(option))
                        if abs(playerVM.selectedRate - option) < 0.01 {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            Text(AudioPlayerViewModel.formatRate(playerVM.selectedRate))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(
                    abs(playerVM.selectedRate - 1.0) > 0.01
                        ? AudioCardPalette.creamLight
                        : AudioCardPalette.creamLight.opacity(0.85)
                )
                .padding(.horizontal, 10)
                .frame(minWidth: 36, minHeight: 28)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(
                        abs(playerVM.selectedRate - 1.0) > 0.01
                            ? AudioCardPalette.creamLight.opacity(0.45)
                            : AudioCardPalette.creamLight.opacity(0.20),
                        lineWidth: 1
                    )
                }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(!playerVM.isReadyToPlay)
        .help("Playback speed")
    }

    // MARK: - Keyboard Shortcuts (Space, Left, Right)

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // Ignore when a text field / NSTextView is focused
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return event
            }
            guard !playerVM.isUnavailable else { return event }
            // Ignore if command/control/option modifiers are held
            let mods = event.modifierFlags.intersection([.command, .control, .option])
            guard mods.isEmpty else { return event }

            switch event.keyCode {
            case 49: // Space
                Task { @MainActor in playerVM.togglePlay() }
                return nil
            case 123: // Left Arrow
                Task { @MainActor in playerVM.skip(by: -10) }
                return nil
            case 124: // Right Arrow
                Task { @MainActor in playerVM.skip(by: 10) }
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

// MARK: - Custom Slim Scrub Slider

private struct AudioScrubSlider: View {
    @Binding var currentTime: Double
    let duration: Double
    @Binding var isDragging: Bool
    let onSeek: (Double) -> Void

    @State private var isHovering = false
    @State private var dragFraction: Double? = nil

    private var effectiveDuration: Double {
        duration.isFinite && duration > 0 ? duration : 0.01
    }

    private var progress: Double {
        if let dragFraction { return max(0, min(1, dragFraction)) }
        let clampedTime = max(0, min(currentTime.isFinite ? currentTime : 0, effectiveDuration))
        return max(0, min(1, clampedTime / effectiveDuration))
    }

    private var displayedTime: Double {
        if let dragFraction {
            return max(0, min(1, dragFraction)) * effectiveDuration
        }
        return max(0, min(currentTime.isFinite ? currentTime : 0, effectiveDuration))
    }

    private var remainingTime: Double {
        let validDuration = duration.isFinite && duration > 0 ? duration : 0
        return max(validDuration - displayedTime, 0)
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let thumbDiameter: CGFloat = (isDragging || isHovering) ? 14 : 10
                let fillWidth = max(0, min(width, width * progress))

                ZStack(alignment: .leading) {
                    // Track background
                    Capsule()
                        .fill(Color.white.opacity(0.16))
                        .frame(height: 4)

                    // Cream progress fill
                    Capsule()
                        .fill(AudioCardPalette.creamLight)
                        .frame(width: fillWidth, height: 4)

                    // Round thumb
                    Circle()
                        .fill(AudioCardPalette.creamLight)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                        .offset(x: max(0, min(width - thumbDiameter, fillWidth - thumbDiameter / 2)))
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovering)
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isDragging)
                }
                .frame(height: 20)
                .contentShape(Rectangle())
                .onHover { hovering in
                    isHovering = hovering
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !isDragging { isDragging = true }
                            let fraction = max(0, min(1, value.location.x / width))
                            dragFraction = fraction
                            if duration > 0 {
                                currentTime = fraction * duration
                            }
                        }
                        .onEnded { value in
                            let fraction = max(0, min(1, value.location.x / width))
                            let target = duration > 0 ? fraction * duration : 0
                            dragFraction = nil
                            isDragging = false
                            onSeek(target)
                        }
                )
            }
            .frame(height: 20)

            HStack {
                Text(AudioPlayerViewModel.formatTime(displayedTime))
                Spacer()
                Text("-\(AudioPlayerViewModel.formatTime(remainingTime))")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(AudioCardPalette.creamLight.opacity(0.65))
        }
    }
}
