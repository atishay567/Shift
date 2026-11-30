// ViewModels/AudioPlayerViewModel.swift
// Shift
// Manages AVPlayer playback, periodic time observation, speed/rate persistence,
// embedded artwork extraction, and security-scoped resource lifecycle for audio files.

import Foundation
import AVFoundation
import AppKit
import Combine
import os

private let audioLogger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app",
    category: "AudioPlayer"
)

@MainActor
final class AudioPlayerViewModel: ObservableObject {

    // MARK: - Published State
    @Published var isPlaying: Bool = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var selectedRate: Float = 1.0
    @Published var artwork: NSImage? = nil
    @Published var isUnavailable: Bool = false
    @Published var isReadyToPlay: Bool = false
    @Published var isDraggingSlider: Bool = false

    static let availableRates: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

    // MARK: - Private Playback State
    private var player: AVPlayer?
    private var playerItem: AVPlayerItem?
    private var timeObserverToken: Any?
    private var endObserver: NSObjectProtocol?
    private var statusObservation: NSKeyValueObservation?
    private var timeControlObservation: NSKeyValueObservation?
    private var loadTask: Task<Void, Never>?
    private var lastLoggedSecond: Int = -1

    // Security-scoped access tracking
    private var scopedURL: URL?
    private var hasSecurityScope = false

    // MARK: - Lifecycle

    init() {
        audioLogger.info("AudioPlayerViewModel init")
    }

    deinit {
        audioLogger.info("AudioPlayerViewModel deinit")
    }

    func load(url: URL, fallbackDuration: Double? = nil) {
        stopAndRelease()

        isUnavailable = false
        isReadyToPlay = false
        isPlaying = false
        currentTime = 0
        if let fallbackDuration, fallbackDuration.isFinite && fallbackDuration > 0 {
            duration = fallbackDuration
        } else {
            duration = 0
        }
        artwork = nil
        lastLoggedSecond = -1

        hasSecurityScope = url.startAccessingSecurityScopedResource()
        scopedURL = url

        let asset = AVURLAsset(url: url)

        loadTask = Task { [weak self] in
            guard let self else { return }

            do {
                let (isPlayable, cmDuration, metadata) = try await asset.load(
                    .isPlayable,
                    .duration,
                    .commonMetadata
                )
                guard !Task.isCancelled else { return }

                guard isPlayable else {
                    audioLogger.error("Asset not playable: \(url.lastPathComponent, privacy: .public)")
                    self.isUnavailable = true
                    return
                }

                let loadedDuration = CMTimeGetSeconds(cmDuration)
                if loadedDuration.isFinite && loadedDuration > 0 {
                    self.duration = loadedDuration
                    audioLogger.info("Duration loaded from asset: \(loadedDuration, format: .fixed(precision: 2))s")
                }

                // Extract embedded album artwork if available
                let artItems = AVMetadataItem.metadataItems(
                    from: metadata,
                    filteredByIdentifier: .commonIdentifierArtwork
                )
                if let artItem = artItems.first,
                   let data = try? await artItem.load(.dataValue),
                   let image = NSImage(data: data) {
                    guard !Task.isCancelled else { return }
                    self.artwork = image
                }

                guard !Task.isCancelled else { return }
                self.setupPlayer(with: asset)
            } catch {
                guard !Task.isCancelled else { return }
                audioLogger.error("Asset load failed: \(error.localizedDescription, privacy: .public)")
                self.isUnavailable = true
            }
        }
    }

    private func setupPlayer(with asset: AVURLAsset) {
        let item = AVPlayerItem(asset: asset)
        // Must be set BEFORE attaching to AVPlayer
        item.audioTimePitchAlgorithm = .timeDomain
        self.playerItem = item

        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.automaticallyWaitsToMinimizeStalling = false
        avPlayer.defaultRate = selectedRate
        self.player = avPlayer

        // Single source of truth for isPlaying: AVPlayer.timeControlStatus
        timeControlObservation = avPlayer.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] observedPlayer, _ in
            let status = observedPlayer.timeControlStatus
            Task { @MainActor [weak self] in
                guard let self else { return }
                let playing = (status == .playing)
                self.isPlaying = playing
                audioLogger.info("timeControlStatus changed -> \(status.rawValue) (isPlaying=\(playing)) | rate=\(observedPlayer.rate) | defaultRate=\(observedPlayer.defaultRate)")
            }
        }

        // Observe AVPlayerItem.status for readyToPlay / duration / failure
        statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
            let status = observedItem.status
            let itemDuration = CMTimeGetSeconds(observedItem.duration)
            let errMsg = observedItem.error?.localizedDescription
            Task { @MainActor [weak self] in
                guard let self else { return }
                audioLogger.info("AVPlayerItem.status -> \(status.rawValue)")
                switch status {
                case .readyToPlay:
                    self.isReadyToPlay = true
                    if itemDuration.isFinite && itemDuration > 0 {
                        self.duration = itemDuration
                        audioLogger.info("Duration confirmed on readyToPlay: \(itemDuration, format: .fixed(precision: 2))s")
                    }
                case .failed:
                    self.isReadyToPlay = false
                    self.isUnavailable = true
                    audioLogger.error("AVPlayerItem failed: \(errMsg ?? "unknown", privacy: .public)")
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }

        // Periodic time observer (every 0.05 s)
        let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
        timeObserverToken = avPlayer.addPeriodicTimeObserver(
            forInterval: interval,
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isDraggingSlider else { return }
                guard time.isNumeric else { return }
                let secs = CMTimeGetSeconds(time)
                guard secs.isFinite && secs >= 0 else { return }

                let clamped = self.duration > 0 ? min(secs, self.duration) : secs
                self.currentTime = clamped

                let wholeSecond = Int(clamped)
                if wholeSecond != self.lastLoggedSecond {
                    self.lastLoggedSecond = wholeSecond
                    audioLogger.debug("currentTime=\(clamped, format: .fixed(precision: 2))s / \(self.duration, format: .fixed(precision: 2))s")
                }
            }
        }

        // End-of-track observer
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                audioLogger.info("Reached end of track")
                self.player?.pause()
                self.seek(to: 0)
            }
        }
    }

    func stopAndRelease() {
        loadTask?.cancel()
        loadTask = nil

        if let token = timeObserverToken, let player {
            player.removeTimeObserver(token)
        }
        timeObserverToken = nil

        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil

        statusObservation?.invalidate()
        statusObservation = nil

        timeControlObservation?.invalidate()
        timeControlObservation = nil

        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        playerItem = nil

        isPlaying = false
        isReadyToPlay = false
        currentTime = 0
        duration = 0
        artwork = nil
        isDraggingSlider = false
        lastLoggedSecond = -1

        if hasSecurityScope, let scopedURL {
            scopedURL.stopAccessingSecurityScopedResource()
        }
        hasSecurityScope = false
        scopedURL = nil
    }

    // MARK: - Transport Controls

    func play() {
        guard let player, !isUnavailable else { return }
        if duration > 0 && currentTime >= duration - 0.05 {
            seek(to: 0)
        }
        player.defaultRate = selectedRate
        player.playImmediately(atRate: selectedRate)
        audioLogger.info("play() called with selectedRate=\(self.selectedRate)")
    }

    func pause() {
        player?.pause()
        audioLogger.info("pause() called")
    }

    func togglePlay() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func seek(to seconds: Double) {
        let upper = duration > 0 ? duration : 0
        let clamped = max(0, min(seconds.isFinite ? seconds : 0, upper))
        currentTime = clamped

        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func skip(by delta: Double) {
        seek(to: currentTime + delta)
    }

    func setSpeed(_ newRate: Float) {
        audioLogger.info("setSpeed(\(newRate), isPlaying=\(self.isPlaying)) BEFORE: currentTime=\(self.currentTime, format: .fixed(precision: 2))s, duration=\(self.duration, format: .fixed(precision: 2))s")

        guard isReadyToPlay, !isUnavailable, let player else {
            audioLogger.info("setSpeed(\(newRate)) ignored — item not readyToPlay")
            return
        }

        selectedRate = newRate
        if player.timeControlStatus == .playing {
            player.defaultRate = selectedRate
            player.rate = selectedRate
            audioLogger.info("Rate updated while playing -> rate=\(player.rate), defaultRate=\(player.defaultRate)")
        } else {
            // While paused, ONLY update defaultRate; never touch player.rate
            player.defaultRate = selectedRate
            audioLogger.info("Rate updated while paused -> defaultRate=\(player.defaultRate) (player.rate untouched)")
        }

        audioLogger.info("setSpeed(\(newRate), isPlaying=\(self.isPlaying)) AFTER: currentTime=\(self.currentTime, format: .fixed(precision: 2))s, duration=\(self.duration, format: .fixed(precision: 2))s")
    }

    func setRate(_ newRate: Float) {
        setSpeed(newRate)
    }

    // MARK: - Formatting Helpers

    static func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }

    static func formatRate(_ rate: Float) -> String {
        if rate == Float(Int(rate)) {
            return "\(Int(rate))x"
        }
        let formatted = String(format: "%.2g", rate)
        return "\(formatted)x"
    }
}
