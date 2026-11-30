// Views/AudioPlayerCard.swift
// Shift
// Audio preview & playback content shown inside the 356x300 preview card for .audio files.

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

struct AudioPlayerCard: View {
    @ObservedObject var playerVM: AudioPlayerViewModel

    @State private var keyMonitor: Any?

    var body: some View {
        ZStack(alignment: .bottom) {
            // Subtle warm dark card backing
            LinearGradient(
                colors: [
                    Color.black.opacity(0.22),
                    Color.black.opacity(0.42)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            VStack(spacing: 0) {
                // Upper part: Artwork (or music-note glass square)
                Spacer(minLength: 16)
                artworkView
                Spacer(minLength: 12)

                // Lower part: on soft dark fade — thin scrubber + 1 transport row
                VStack(spacing: 12) {
                    if playerVM.isUnavailable {
                        Text("Preview unavailable")
                            .font(Theme.captionFont)
                            .foregroundStyle(Theme.creamLight.opacity(0.60))
                            .padding(.vertical, 16)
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
                            HStack(spacing: 24) {
                                Button {
                                    playerVM.skip(by: -10)
                                } label: {
                                    Image(systemName: "gobackward.10")
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(Theme.creamLight.opacity(0.92))
                                        .frame(minWidth: 32, minHeight: 32)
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
                                            .frame(width: 44, height: 44)
                                            .shadow(color: .black.opacity(0.28), radius: 8, y: 3)

                                        Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundStyle(Theme.espressoText)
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
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundStyle(Theme.creamLight.opacity(0.92))
                                        .frame(minWidth: 32, minHeight: 32)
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
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 22)
                .background(
                    LinearGradient(
                        colors: [.clear, .black.opacity(0.55), .black.opacity(0.75)],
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

    // MARK: - Artwork View

    @ViewBuilder
    private var artworkView: some View {
        Group {
            if let artwork = playerVM.artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .frame(width: 112, height: 112)
                    .overlay {
                        Image(systemName: "music.note")
                            .font(.system(size: 36, weight: .medium))
                            .foregroundStyle(Theme.creamLight.opacity(0.85))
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
                .font(Theme.captionFont.weight(.semibold))
                .foregroundStyle(
                    abs(playerVM.selectedRate - 1.0) > 0.01
                        ? Theme.creamLight
                        : Theme.creamLight.opacity(0.75)
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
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
        VStack(spacing: 4) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let thumbDiameter: CGFloat = (isDragging || isHovering) ? 14 : 10
                let fillWidth = max(0, min(width, width * progress))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 4)

                    Capsule()
                        .fill(Theme.creamLight)
                        .frame(width: fillWidth, height: 4)

                    Circle()
                        .fill(Theme.creamLight)
                        .frame(width: thumbDiameter, height: thumbDiameter)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                        .offset(x: max(0, min(width - thumbDiameter, fillWidth - thumbDiameter / 2)))
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isHovering)
                        .animation(.spring(response: 0.25, dampingFraction: 0.75), value: isDragging)
                }
                .frame(height: 18)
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
            .frame(height: 18)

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
