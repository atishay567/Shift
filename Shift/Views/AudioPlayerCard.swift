// Views/AudioPlayerCard.swift
// Shift
// Compact audio preview & playback content shown inside the 236 pt preview card for .audio files.

import SwiftUI
import AppKit

// MARK: - Pressable Button Style (scale 0.92 on press)
private struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - AudioPlayerCard

struct AudioPlayerCard<Footer: View>: View {
    @ObservedObject var playerVM: AudioPlayerViewModel
    @ViewBuilder let footer: () -> Footer

    @State private var keyMonitor: Any?

    var body: some View {
        ZStack(alignment: .bottom) {
            Theme.cardBackgroundGradient
            WindowDragHandle()

            VStack(spacing: 0) {
                Spacer(minLength: 8)
                artworkView
                    .allowsHitTesting(false)
                Spacer(minLength: 6)

                // Lower part: on soft dark fade — scrubber, transport row, and size/pill footer
                VStack(spacing: 6) {
                    if playerVM.isUnavailable {
                        Text("Preview unavailable")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.creamLight.opacity(0.60))
                            .padding(.vertical, 6)
                    } else {
                        AudioScrubSlider(
                            currentTime: $playerVM.currentTime,
                            duration: playerVM.duration,
                            isDragging: $playerVM.isDraggingSlider,
                            onSeek: { newTime in
                                playerVM.seek(to: newTime)
                            }
                        )

                        ZStack {
                            HStack(spacing: Metrics.audioTransportSpacing) {
                                Button {
                                    playerVM.skip(by: -10)
                                } label: {
                                    Image(systemName: "gobackward.10")
                                        .font(.system(size: Metrics.audioSkipIconSize, weight: .regular))
                                        .foregroundStyle(Theme.creamLight.opacity(0.92))
                                        .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(ScalePressButtonStyle())
                                .help("Back 10 seconds (Left Arrow)")

                                Button {
                                    playerVM.togglePlay()
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(Theme.creamLight)
                                            .frame(width: Metrics.audioPlayButtonSize, height: Metrics.audioPlayButtonSize)
                                            .shadow(color: .black.opacity(0.24), radius: 6, y: 2)

                                        Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                                            .font(.system(size: 13, weight: .regular))
                                            .foregroundStyle(Theme.espressoText)
                                            .offset(x: playerVM.isPlaying ? 0 : 1)
                                            .contentTransition(.symbolEffect(.replace))
                                    }
                                    .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(ScalePressButtonStyle())
                                .help(playerVM.isPlaying ? "Pause (Space)" : "Play (Space)")

                                Button {
                                    playerVM.skip(by: 10)
                                } label: {
                                    Image(systemName: "goforward.10")
                                        .font(.system(size: Metrics.audioSkipIconSize, weight: .regular))
                                        .foregroundStyle(Theme.creamLight.opacity(0.92))
                                        .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(ScalePressButtonStyle())
                                .help("Forward 10 seconds (Right Arrow)")
                            }

                            HStack {
                                Spacer()
                                speedMenu
                            }
                        }
                    }

                    footer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 18)
                .background(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.55), .black.opacity(0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            installKeyMonitor()
        }
        .onDisappear {
            removeKeyMonitor()
        }
    }

    // MARK: - Artwork View (56 × 56 pt)

    @ViewBuilder
    private var artworkView: some View {
        Group {
            if let artwork = playerVM.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: Metrics.audioArtworkSize, height: Metrics.audioArtworkSize)
                    .clipShape(RoundedRectangle(cornerRadius: Metrics.audioArtworkRadius, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: Metrics.audioArtworkRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .frame(width: Metrics.audioArtworkSize, height: Metrics.audioArtworkSize)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(Theme.creamLight.opacity(0.85))
                    }
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 8, y: 4)
    }

    // MARK: - Speed Menu (11 pt medium, 24x24 hit target)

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
                .font(Theme.secondaryFont.monospacedDigit())
                .foregroundStyle(
                    abs(playerVM.selectedRate - 1.0) > 0.01
                        ? Theme.creamLight
                        : Theme.creamLight.opacity(0.75)
                )
                .frame(minWidth: Metrics.minHitTarget, minHeight: Metrics.minHitTarget)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Playback speed")
    }

    // MARK: - Keyboard Shortcuts (Space, Left/Right Arrows)

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let responder = NSApp.keyWindow?.firstResponder,
               responder is NSTextView || responder is NSText {
                return event
            }
            guard !playerVM.isUnavailable else { return event }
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

// MARK: - Custom Slim Scrub Slider (3 pt track, 8 pt thumb)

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
        VStack(spacing: 2) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let thumbDiameter: CGFloat = (isDragging || isHovering)
                    ? Metrics.audioScrubThumbHoverSize
                    : Metrics.audioScrubThumbSize
                let fillWidth = max(0, min(width, width * progress))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: Metrics.audioScrubTrackHeight)

                    Capsule()
                        .fill(Theme.creamLight)
                        .frame(width: fillWidth, height: Metrics.audioScrubTrackHeight)

                    Circle()
                        .fill(Theme.creamLight)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(0.30), radius: 3, y: 1)
                        .offset(x: max(0, min(width - thumbDiameter, fillWidth - thumbDiameter / 2)))
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovering)
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isDragging)
                }
                .frame(height: Metrics.minHitTarget)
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
            .frame(height: 16)

            HStack {
                Text(AudioPlayerViewModel.formatTime(displayedTime))
                Spacer()
                Text("-\(AudioPlayerViewModel.formatTime(remainingTime))")
            }
            .font(Theme.captionFont)
            .foregroundStyle(Theme.creamLight.opacity(0.60))
        }
    }
}
