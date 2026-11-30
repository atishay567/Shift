// ViewModels/DropViewModel.swift
// Shift
// Drives the 4-state Shift flow: Idle -> Loading -> File Details -> Converting / Done.

import Foundation
import SwiftUI
import Combine
import UniformTypeIdentifiers
import AppKit
import os

private nonisolated let shiftLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app", category: "ShiftVM")

// MARK: - App Phase
enum AppPhase: Equatable {
    case idle
    case loading
    case details
    case converting
    case success(outputURL: URL, originalBytes: Int64, finalBytes: Int64, fromFormat: String, toFormat: String, isResizeOnly: Bool)
    case failed(message: String)

    var isSuccess: Bool {
        if case .success = self { return true }
        return false
    }

    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }

    var failureMessage: String? {
        if case .failed(let msg) = self { return msg }
        return nil
    }

    var successData: (outputURL: URL, originalBytes: Int64, finalBytes: Int64, fromFormat: String, toFormat: String, isResizeOnly: Bool)? {
        if case let .success(url, orig, final, from, to, resizeOnly) = self {
            return (url, orig, final, from, to, resizeOnly)
        }
        return nil
    }
}

// MARK: - Balanced Security-Scoped Output Access Guard
private final class SecurityScopeGuard: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<(url: URL, active: Bool)?>(initialState: nil)

    var isActive: Bool {
        lock.withLock { $0?.active ?? false }
    }

    func begin(url: URL) {
        end()
        let started = url.startAccessingSecurityScopedResource()
        lock.withLock { $0 = (url, started) }
        shiftLogger.info("SecurityScopeGuard.begin: url=\(url.path, privacy: .public), started=\(started)")
    }

    func end() {
        let prev = lock.withLock { state -> (url: URL, active: Bool)? in
            let old = state
            state = nil
            return old
        }
        if let prev, prev.active {
            prev.url.stopAccessingSecurityScopedResource()
            shiftLogger.info("SecurityScopeGuard.end: stopped access for \(prev.url.path, privacy: .public)")
        }
    }

    deinit {
        end()
    }
}

@MainActor
final class DropViewModel: ObservableObject {

    // MARK: - Published State
    @Published var phase: AppPhase = .idle
    @Published var currentFile: FileItem? = nil
    @Published var isDragOver: Bool = false
    @Published var toastMessage: String? = nil

    // Format choices per category
    @Published var selectedImageFormat: ImageFormat = .jpeg {
        didSet { if phase == .details { scheduleEstimate() } }
    }
    @Published var selectedAudioFormat: AudioFormat = .m4a {
        didSet { if phase == .details { scheduleEstimate() } }
    }
    @Published var selectedPDFFormat: PDFOutputFormat = .pngPages {
        didSet { if phase == .details { scheduleEstimate() } }
    }
    @Published var selectedVideoFormat: VideoFormat = .mp4

    // Image defaults synced from Settings
    @Published var defaultImageQuality: Double = AppSettings.defaultImageQuality
    @Published var stripMetadata: Bool = AppSettings.stripMetadata

    // Target-size shrinking controls
    @Published var wantsShrink: Bool = false {
        didSet {
            if !wantsShrink {
                targetPlan = nil
                estimateHintText = nil
            }
            if phase == .details { scheduleEstimate() }
        }
    }
    @Published var targetSizeText: String = "" {
        didSet {
            let sanitized = TargetSizeHelper.sanitizeNumericInput(targetSizeText)
            if sanitized != targetSizeText {
                targetSizeText = sanitized
                return
            }
            if phase == .details && wantsShrink { scheduleEstimate() }
        }
    }
    @Published var targetSizeUnit: TargetSizeUnit = .kb {
        didSet { if phase == .details && wantsShrink { scheduleEstimate() } }
    }

    // Live estimate state (never modifies conversion phase)
    @Published var isCalculatingEstimate: Bool = false
    @Published var estimateSummaryText: String? = nil
    @Published var estimateHintText: String? = nil
    @Published var targetPlan: TargetSizePlan? = nil

    // Conversion / Result state
    @Published var conversionProgress: Double? = nil  // nil = indeterminate
    @Published var outputURL: URL? = nil
    @Published var outputFileSizeBytes: Int64? = nil
    @Published var convertedThumbnail: NSImage? = nil
    @Published var lastTargetBytes: Int64? = nil
    @Published var lastEstimatedBytes: Int64? = nil
    @Published var openErrorMessage: String? = nil
    @Published var showFirstLaunchCaption: Bool = false
    @Published var isDragSessionCard: Bool = false
    @Published var showReleaseToDropHint: Bool = false
    @Published var isPanelVisible: Bool = false

    // Audio preview player (stopped/released on reset, new file, convert, done, or window close)
    let audioPlayer = AudioPlayerViewModel()
    weak var mainWindow: NSWindow?
    var onAcceptDrop: (() -> Void)?
    var onRequestHide: (() -> Void)?
    var onRequestKeyWindow: (() -> Void)?
    private let outputScopeGuard = SecurityScopeGuard()

    // Separate task handles so estimate never cancels or interferes with conversion
    private var loadingTask: Task<Void, Never>?
    private var estimateTask: Task<Void, Never>?
    private var conversionTask: Task<Void, Never>?
    private var watchdogTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var autoCloseTask: Task<Void, Never>?
    private var activeConversionID: UUID?

    // MARK: - Window Sizing

    var isAudioDetails: Bool {
        phase == .details && (currentFile?.utType.conforms(to: .audio) ?? false)
    }

    var targetWindowSize: CGSize {
        let isAudio = currentFile?.utType.conforms(to: .audio) ?? false
        let m = Metrics.windowMargin * 2
        let detailsWidth = Metrics.detailsCardWidth + m

        switch phase {
        case .idle, .loading:
            return CGSize(
                width: Metrics.idleCardWidth + m,
                height: Metrics.idleCardHeight + m
            )
        case .details:
            let cardH = isAudio ? Metrics.audioCardHeight : Metrics.detailsCardHeight
            let belowCard = Metrics.chipOverlap
                + Metrics.actionButtonGap
                + Metrics.actionButtonSize
                + Metrics.captionGap + 14
                + Metrics.resizeGap
                + (wantsShrink ? (Metrics.resizeBarHeight + 18) : Metrics.minHitTarget)
            return CGSize(width: detailsWidth, height: cardH + belowCard + m)
        case .converting:
            let cardH = isAudio ? Metrics.audioCardHeight : Metrics.detailsCardHeight
            return CGSize(width: detailsWidth, height: cardH + m)
        case .success, .failed:
            let cardH = isAudio ? Metrics.audioCardHeight : Metrics.detailsCardHeight
            let belowCard: CGFloat = Metrics.actionButtonGap
                + Metrics.resultActionHeight
                + Metrics.captionGap + Metrics.minHitTarget
                + 18
            return CGSize(width: detailsWidth, height: cardH + belowCard + m)
        }
    }

    // MARK: - Original & Selected Format Helpers

    var originalFormatLabel: String {
        currentFile?.originalFormatLabel ?? ""
    }

    var selectedFormatLabel: String {
        guard let file = currentFile else { return "" }
        switch file.category {
        case .image: return selectedImageFormat.rawValue.uppercased()
        case .audio: return selectedAudioFormat.rawValue.uppercased()
        case .pdf:
            switch selectedPDFFormat {
            case .pdf:       return "PDF"
            case .pngPages:  return "PNG"
            case .jpegPages: return "JPEG"
            }
        case .video: return selectedVideoFormat.rawValue.uppercased()
        case .unsupported: return ""
        }
    }

    var isSameFormatSelected: Bool {
        guard let file = currentFile else { return false }
        switch file.category {
        case .image: return selectedImageFormat.rawValue.uppercased() == originalFormatLabel
        case .audio: return selectedAudioFormat.rawValue.uppercased() == originalFormatLabel
        case .pdf:   return selectedPDFFormat == .pdf
        case .video: return selectedVideoFormat.rawValue.uppercased() == originalFormatLabel
        case .unsupported: return false
        }
    }

    var hasValidTargetSize: Bool {
        wantsShrink && TargetSizeHelper.parseTargetBytes(text: targetSizeText, unit: targetSizeUnit) != nil
    }

    var isConvertDisabled: Bool {
        isSameFormatSelected && !hasValidTargetSize
    }

    var convertCaptionText: String {
        if isSameFormatSelected && !hasValidTargetSize {
            return "Same format — tap Resize to make it smaller"
        } else if isSameFormatSelected && hasValidTargetSize {
            return "Resize only — stays \(originalFormatLabel)"
        } else {
            return "\(originalFormatLabel) → \(selectedFormatLabel)"
        }
    }

    // MARK: - Size-line string helpers (for Theme-styled preview card)
    var originalSizeString: String {
        SizeEstimator.formattedSize(currentFile?.fileSizeBytes ?? 0)
    }

    var estimatedOutputSizeString: String {
        if let bytes = outputFileSizeBytes {
            return SizeEstimator.formattedSize(bytes)
        }
        // Parse estimate from summary text e.g. "Estimated output: 887 KB"
        if let summary = estimateSummaryText,
           let colonRange = summary.range(of: ": ") {
            return String(summary[colonRange.upperBound...])
        }
        return "—"
    }

    /// True when the estimated output is larger than the original (show cream instead of amber).
    var estimateIsLarger: Bool {
        guard let summaryBytes = extractEstimatedBytes() else { return false }
        return summaryBytes >= (currentFile?.fileSizeBytes ?? 0)
    }

    private func extractEstimatedBytes() -> Int64? {
        // Try lastEstimatedBytes first
        if let v = lastEstimatedBytes { return v }
        // Fall back to parsing estimateSummaryText
        return nil
    }

    // MARK: - Format Helpers

    var availableImageFormats: [ImageFormat] {
        ImageFormat.writableCases
    }

    var currentImageSourceFormat: ImageFormat? {
        guard let file = currentFile, file.category == .image else { return nil }
        return ImageConverter.imageFormat(for: file.url)
    }

    var availableAudioFormats: [AudioFormat] {
        AudioFormat.availableCases
    }

    var availablePDFFormats: [PDFOutputFormat] {
        PDFOutputFormat.allCases
    }

    var availableVideoFormats: [VideoFormat] {
        VideoFormat.allCases
    }

    // MARK: - Drop & Browse Handling

    func handleDrop(providers: [NSItemProvider]) {
        guard !providers.isEmpty else { return }
        if providers.count > 1 {
            showToast("One file at a time for now")
        }

        let firstProvider = providers[0]
        Task {
            guard let url = await loadURL(from: firstProvider) else { return }
            beginLoading(url: url)
        }
    }

    func handleDroppedURLs(_ urls: [URL]) {
        guard let first = urls.first else { return }
        if urls.count > 1 {
            showToast("One file at a time for now")
        }
        beginLoading(url: first)
    }

    func openBrowsePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a file to convert with Shift"

        if panel.runModal() == .OK, let url = panel.url {
            beginLoading(url: url)
        }
    }

    private func loadURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            let resumed = OSAllocatedUnfairLock(initialState: false)
            _ = provider.loadObject(ofClass: NSURL.self) { object, error in
                let shouldResume = resumed.withLock { alreadyResumed -> Bool in
                    if alreadyResumed { return false }
                    alreadyResumed = true
                    return true
                }
                guard shouldResume else { return }

                if let error {
                    shiftLogger.error("NSItemProvider loadObject error: \(error.localizedDescription, privacy: .public)")
                }
                if let nsURL = object as? NSURL, let url = nsURL as URL? {
                    cont.resume(returning: url)
                } else {
                    cont.resume(returning: nil)
                }
            }
        }
    }

    // MARK: - State 2: Loading

    private func beginLoading(url: URL) {
        cancelAutoClose()
        let item = FileItem(url: url)
        guard item.category != .unsupported else {
            showToast("Unsupported file type: \(item.ext.isEmpty ? "Unknown" : item.ext.uppercased())")
            return
        }

        cancelLoadingAndEstimate()
        cancelActiveConversion(reason: "New file loaded")
        audioPlayer.stopAndRelease()
        outputScopeGuard.end()
        openErrorMessage = nil

        currentFile = item
        configureDefaultFormats(for: item)
        wantsShrink = false
        targetSizeText = ""
        targetPlan = nil
        estimateSummaryText = nil
        estimateHintText = nil
        outputURL = nil
        outputFileSizeBytes = nil
        convertedThumbnail = nil
        lastTargetBytes = nil
        lastEstimatedBytes = nil

        transitionPhase(to: .loading)
        // Notify the panel controller that a real file drop was accepted
        // so it won't auto-hide after the drag is released.
        onAcceptDrop?()

        let minDelaySeconds = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.4 : 1.4

        loadingTask = Task { [weak self] in
            let start = ContinuousClock.now
            let loadedItem = await Task.detached(priority: .userInitiated) {
                await FileItem.loadPreviewAndMetadata(for: item)
            }.value

            let elapsed = start.duration(to: .now)
            let elapsedSeconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
            let remaining = max(0.0, minDelaySeconds - elapsedSeconds)
            if remaining > 0 {
                do {
                    try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
                } catch {
                    shiftLogger.info("loadingTask cancelled during sleep")
                    return
                }
            }

            guard !Task.isCancelled, let self else {
                shiftLogger.info("loadingTask cancelled before transitioning to details")
                return
            }
            self.currentFile = loadedItem
            if loadedItem.utType.conforms(to: .audio) {
                self.audioPlayer.load(url: loadedItem.url, fallbackDuration: loadedItem.durationSeconds)
            }
            self.transitionPhase(to: .details)
            self.scheduleEstimate()
        }
    }

    private func configureDefaultFormats(for item: FileItem) {
        switch item.category {
        case .image:
            let writable = availableImageFormats
            let sourceFmt = ImageConverter.imageFormat(for: item.url)
            if writable.contains(sourceFmt) {
                selectedImageFormat = sourceFmt == .jpeg ? (writable.contains(.heic) ? .heic : .jpeg) : .jpeg
            } else {
                selectedImageFormat = writable.first ?? .jpeg
            }
        case .audio:
            selectedAudioFormat = item.ext == "m4a" ? .wav : .m4a
        case .pdf:
            selectedPDFFormat = .pdf
        case .video:
            selectedVideoFormat = .mp4
        case .unsupported:
            break
        }
    }

    // MARK: - Live Estimate & Target-Size Search (Never touches conversion phase)

    func scheduleEstimate() {
        if estimateTask != nil {
            shiftLogger.info("Cancelling previous estimateTask")
            estimateTask?.cancel()
        }

        guard let file = currentFile, phase == .details else {
            isCalculatingEstimate = false
            return
        }

        let currentDefaultOptions = buildStandardOptions(for: file)

        if wantsShrink {
            guard let targetBytes = TargetSizeHelper.parseTargetBytes(text: targetSizeText, unit: targetSizeUnit) else {
                targetPlan = nil
                isCalculatingEstimate = false
                estimateSummaryText = nil
                estimateHintText = (file.category == .image && selectedImageFormat == .png)
                    ? "PNG is lossless, so it resizes the image to reach the target"
                    : nil
                return
            }

            isCalculatingEstimate = true
            estimateHintText = nil

            let imgFmt = selectedImageFormat
            let strip = stripMetadata
            let audFmt = selectedAudioFormat
            let pdfFmt = selectedPDFFormat

            estimateTask = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: 400_000_000)
                } catch {
                    shiftLogger.info("estimateTask cancelled during 400ms debounce")
                    return
                }
                guard !Task.isCancelled else {
                    shiftLogger.info("estimateTask cancelled after debounce")
                    return
                }

                let result: Result<TargetSizePlan, Error> = await Task.detached(priority: .userInitiated) {
                    let didAccess = file.url.startAccessingSecurityScopedResource()
                    defer {
                        if didAccess { file.url.stopAccessingSecurityScopedResource() }
                    }
                    do {
                        let plan = try TargetSizeHelper.calculatePlan(
                            file: file,
                            targetBytes: targetBytes,
                            imageFormat: imgFmt,
                            stripMetadata: strip,
                            audioFormat: audFmt,
                            pdfFormat: pdfFmt,
                            defaultOptions: currentDefaultOptions
                        )
                        return .success(plan)
                    } catch {
                        return .failure(error)
                    }
                }.value

                guard !Task.isCancelled, let self, self.phase == .details else {
                    shiftLogger.info("estimateTask discarded (cancelled or left details phase)")
                    return
                }
                self.isCalculatingEstimate = false

                switch result {
                case .success(let plan):
                    self.targetPlan = plan
                    self.lastEstimatedBytes = plan.estimatedBytes
                    self.estimateSummaryText = "Estimated output: \(SizeEstimator.formattedSize(plan.estimatedBytes))"
                    self.estimateHintText = plan.hintMessage
                case .failure(let error):
                    shiftLogger.error("estimateTask failed: \(error.localizedDescription, privacy: .public)")
                    self.targetPlan = nil
                    self.estimateHintText = error.localizedDescription
                }
            }
        } else {
            targetPlan = nil
            estimateHintText = nil

            guard file.category == .image else {
                isCalculatingEstimate = false
                estimateSummaryText = nil
                return
            }

            isCalculatingEstimate = true
            estimateSummaryText = nil

            estimateTask = Task { [weak self] in
                do {
                    try await Task.sleep(nanoseconds: 300_000_000)
                } catch {
                    shiftLogger.info("image estimateTask cancelled during 300ms debounce")
                    return
                }
                guard !Task.isCancelled else {
                    shiftLogger.info("image estimateTask cancelled after debounce")
                    return
                }

                let result: Result<Int64, Error> = await Task.detached(priority: .userInitiated) {
                    let didAccess = file.url.startAccessingSecurityScopedResource()
                    defer {
                        if didAccess { file.url.stopAccessingSecurityScopedResource() }
                    }
                    do {
                        let bytes = try ImageConverter.estimateEncodedSize(input: file.url, options: currentDefaultOptions)
                        return .success(bytes)
                    } catch {
                        return .failure(error)
                    }
                }.value

                guard !Task.isCancelled, let self, self.phase == .details else {
                    shiftLogger.info("image estimateTask discarded (cancelled or left details phase)")
                    return
                }
                self.isCalculatingEstimate = false
                switch result {
                case .success(let bytes):
                    self.lastEstimatedBytes = bytes
                    self.estimateSummaryText = SizeEstimator.comparisonText(
                        originalBytes: file.fileSizeBytes,
                        estimatedBytes: bytes
                    )
                case .failure(let error):
                    shiftLogger.error("image estimateTask failed: \(error.localizedDescription, privacy: .public)")
                    self.estimateSummaryText = nil
                }
            }
        }
    }

    private func buildStandardOptions(for file: FileItem) -> ActionOptions {
        switch file.category {
        case .image:
            return .imageConvert(
                format: selectedImageFormat,
                quality: defaultImageQuality,
                stripMetadata: stripMetadata,
                scale: 1.0
            )
        case .audio:
            return .audioConvert(format: selectedAudioFormat, bitrate: AppSettings.audioDefaultKbps)
        case .pdf:
            switch selectedPDFFormat {
            case .pdf:
                switch AppSettings.pdfCompression {
                case .balanced: return .pdfCompress(quality: .ebook)
                case .smaller:  return .pdfCompress(quality: .screen)
                case .maximum:  return .pdfCompressCustom(scale: 1.2, jpegQuality: 0.45)
                }
            case .pngPages:  return .pdfToImages(format: .png, dpi: 150)
            case .jpegPages: return .pdfToImages(format: .jpeg, dpi: 150)
            }
        case .video:
            return .videoConvert(format: selectedVideoFormat, targetBytes: nil, targetBitrateBps: nil)
        case .unsupported:
            return .pdfMerge
        }
    }

    private func selectedFormatDisplayName(for category: FileCategory) -> String {
        switch category {
        case .image: return selectedImageFormat.rawValue
        case .audio: return selectedAudioFormat.rawValue
        case .pdf:   return selectedPDFFormat.rawValue
        case .video: return selectedVideoFormat.rawValue
        case .unsupported: return "Unsupported"
        }
    }

    // MARK: - State 4: Conversion

    func startConversion() {
        guard let file = currentFile else {
            shiftLogger.error("Convert pressed with nil currentFile")
            return
        }
        guard let outputDir = OutputFolderManager.shared.getOrPromptOutputFolder() else {
            shiftLogger.info("Convert aborted: user cancelled output folder selection")
            return
        }

        // Cancel only estimate / previous run; give this conversion run a unique ID and separate handle.
        estimateTask?.cancel()
        cancelActiveConversion(reason: "Starting new conversion")
        audioPlayer.stopAndRelease()
        outputScopeGuard.begin(url: outputDir)
        openErrorMessage = nil

        let runID = UUID()
        activeConversionID = runID

        let targetBytes = wantsShrink
            ? TargetSizeHelper.parseTargetBytes(text: targetSizeText, unit: targetSizeUnit)
            : nil

        shiftLogger.info("Convert button pressed | runID=\(runID.uuidString, privacy: .public) | input=\(file.url.path, privacy: .public) | format=\(self.selectedFormatDisplayName(for: file.category), privacy: .public) | shrink=\(self.wantsShrink) | targetBytes=\(targetBytes ?? -1)")

        let actions = ConversionAction.actions(for: file.category)
        guard let action = matchingAction(for: file.category, from: actions),
              let converter = ActionRegistry.shared.converter(for: file.category) else {
            transitionPhase(to: .failed(message: "No converter available for \(file.category.rawValue)."))
            return
        }

        lastTargetBytes = targetBytes
        outputURL = nil
        outputFileSizeBytes = nil
        conversionProgress = (file.category == .image) ? nil : 0.0
        transitionPhase(to: .converting)

        let standardOptions = buildStandardOptions(for: file)
        let imgFmt = selectedImageFormat
        let strip = stripMetadata
        let audFmt = selectedAudioFormat
        let pdfFmt = selectedPDFFormat
        let existingPlan = targetPlan

        // Watchdog safety net (60 seconds)
        watchdogTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 60_000_000_000)
            } catch {
                shiftLogger.info("Watchdog task cancelled for runID=\(runID.uuidString, privacy: .public)")
                return
            }
            guard let self, self.activeConversionID == runID, self.phase == .converting else { return }
            shiftLogger.error("Watchdog timeout (60s) reached for runID=\(runID.uuidString, privacy: .public). Cancelling conversionTask.")
            self.conversionTask?.cancel()
            self.transitionPhase(to: .failed(message: "This is taking too long. Try a different format or a larger target size."))
        }

        conversionTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeConversionID == runID {
                    self.watchdogTask?.cancel()
                }
            }

            do {
                let usesIndeterminate = (file.category == .image)
                let progressHandler: @Sendable (Double) -> Void = { [weak self] p in
                    guard !usesIndeterminate else { return }
                    Task { @MainActor [weak self] in
                        guard let self, self.activeConversionID == runID, self.phase == .converting else { return }
                        self.conversionProgress = min(max(p, 0.0), 0.99)
                    }
                }

                // Run target-size search + conversion completely off the MainActor
                // Note: outputDir security-scoped access is kept alive by outputScopeGuard
                // until the user resets, picks another file, or closes/quits.
                let outcome = try await Task.detached(priority: .userInitiated) { () -> (url: URL, estimatedBytes: Int64?, hint: String?, actualBytes: Int64?) in
                    try Task.checkCancellation()

                    let didAccessInput = file.url.startAccessingSecurityScopedResource()
                    defer {
                        if didAccessInput { file.url.stopAccessingSecurityScopedResource() }
                    }

                    let resolvedOptions: ActionOptions
                    let estimatedBytes: Int64?
                    let hint: String?

                    if let targetBytes {
                        if let plan = existingPlan {
                            resolvedOptions = plan.resolvedOptions
                            estimatedBytes = plan.estimatedBytes
                            hint = plan.hintMessage
                            shiftLogger.info("Using precomputed target-size plan: estimatedBytes=\(plan.estimatedBytes)")
                        } else {
                            let computedPlan = try TargetSizeHelper.calculatePlan(
                                file: file,
                                targetBytes: targetBytes,
                                imageFormat: imgFmt,
                                stripMetadata: strip,
                                audioFormat: audFmt,
                                pdfFormat: pdfFmt,
                                defaultOptions: standardOptions
                            )
                            resolvedOptions = computedPlan.resolvedOptions
                            estimatedBytes = computedPlan.estimatedBytes
                            hint = computedPlan.hintMessage
                        }
                    } else {
                        resolvedOptions = standardOptions
                        estimatedBytes = nil
                        hint = nil
                    }

                    try Task.checkCancellation()

                    let savedURL = try await converter.convert(
                        input: file.url,
                        action: action,
                        options: resolvedOptions,
                        outputDirectory: outputDir,
                        progress: progressHandler
                    )

                    let exists = FileManager.default.fileExists(atPath: savedURL.path)
                    shiftLogger.info("Encode finished & verified: outputURL=\(savedURL.path, privacy: .public), fileExists=\(exists), isMainThread=\(Thread.isMainThread)")

                    guard exists else {
                        throw ConverterError.writeFailure("Output file could not be verified on disk.")
                    }

                    let actualBytes = SizeEstimator.actualFileSize(at: savedURL)
                    return (savedURL, estimatedBytes, hint, actualBytes)
                }.value

                guard self.activeConversionID == runID else {
                    shiftLogger.info("Conversion finished for stale runID=\(runID.uuidString, privacy: .public); ignoring.")
                    return
                }

                if let est = outcome.estimatedBytes ?? self.lastEstimatedBytes, let actual = outcome.actualBytes {
                    shiftLogger.info("Size sanity check for \(file.name, privacy: .public): estimated=\(est) bytes, actual=\(actual) bytes")
                }

                self.outputURL = outcome.url
                self.outputFileSizeBytes = outcome.actualBytes
                if let est = outcome.estimatedBytes {
                    self.lastEstimatedBytes = est
                }
                if let hint = outcome.hint {
                    self.estimateHintText = hint
                }
                self.conversionProgress = 1.0

                if file.category == .image {
                    self.convertedThumbnail = NSImage(contentsOf: outcome.url)
                } else if file.category == .audio {
                    self.audioPlayer.load(url: outcome.url, fallbackDuration: file.durationSeconds)
                }

                let finalBytes = outcome.actualBytes ?? file.fileSizeBytes
                let successPhase = AppPhase.success(
                    outputURL: outcome.url,
                    originalBytes: file.fileSizeBytes,
                    finalBytes: finalBytes,
                    fromFormat: self.originalFormatLabel,
                    toFormat: self.selectedFormatLabel,
                    isResizeOnly: self.isSameFormatSelected && self.hasValidTargetSize
                )
                self.transitionPhase(to: successPhase)
            } catch is CancellationError {
                shiftLogger.warning("conversionTask cancelled for runID=\(runID.uuidString, privacy: .public)")
                if self.activeConversionID == runID && self.phase == .converting {
                    self.transitionPhase(to: .failed(message: "Conversion was cancelled."))
                }
            } catch {
                shiftLogger.error("Caught conversion error for \(file.url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
                if self.activeConversionID == runID {
                    self.transitionPhase(to: .failed(message: error.localizedDescription))
                }
            }
        }
    }

    private func transitionPhase(to newPhase: AppPhase) {
        let onMain = Thread.isMainThread
        switch newPhase {
        case .success:
            shiftLogger.info("STATE -> success | isMainThread=\(onMain)")
            if AppSettings.hapticFeedback {
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            }
            if AppSettings.playCompletionSound {
                NSSound(named: "Glass")?.play()
            }
            if !NSApp.isActive {
                NSApp.requestUserAttention(.informationalRequest)
            }
            NSAccessibility.post(
                element: NSApp.mainWindow as Any,
                notification: .announcementRequested,
                userInfo: [.announcement: "Conversion complete"]
            )
            if AppSettings.revealInFinder, let url = outputURL {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            // Schedule auto-close of the panel if the user has set a delay
            if let seconds = AppSettings.autoCloseDuration.seconds {
                scheduleAutoClosePanelAfterSuccess(delay: seconds)
            }
        case .failed(let msg):
            shiftLogger.error("STATE -> failed (\(msg, privacy: .public)) | isMainThread=\(onMain)")
        default:
            shiftLogger.info("State transition -> \(String(describing: newPhase), privacy: .public) | isMainThread=\(onMain)")
        }

        if newPhase.isFailed || newPhase == .idle {
            audioPlayer.stopAndRelease()
        }
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) {
            self.phase = newPhase
        }
    }

    // MARK: - Auto-close panel after success

    private func scheduleAutoClosePanelAfterSuccess(delay: Double) {
        autoCloseTask?.cancel()
        autoCloseTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            } catch { return }
            guard !Task.isCancelled, let self, case .success = self.phase else { return }
            self.onRequestHide?()
        }
    }

    func cancelAutoClose() {
        autoCloseTask?.cancel()
        autoCloseTask = nil
    }

    private func cancelLoadingAndEstimate() {
        if loadingTask != nil {
            shiftLogger.info("Cancelling loadingTask")
            loadingTask?.cancel()
            loadingTask = nil
        }
        if estimateTask != nil {
            shiftLogger.info("Cancelling estimateTask")
            estimateTask?.cancel()
            estimateTask = nil
        }
    }

    private func cancelActiveConversion(reason: String) {
        if conversionTask != nil || watchdogTask != nil {
            shiftLogger.info("Cancelling active conversion & watchdog: \(reason, privacy: .public)")
        }
        activeConversionID = nil
        watchdogTask?.cancel()
        watchdogTask = nil
        conversionTask?.cancel()
        conversionTask = nil
    }

    private func matchingAction(for category: FileCategory, from actions: [ConversionAction]) -> ConversionAction? {
        switch category {
        case .image: return actions.first { $0.id == "img.convert" } ?? actions.first
        case .audio: return actions.first { $0.id == "audio.convert" } ?? actions.first
        case .video: return actions.first { $0.id == "video.convert" } ?? actions.first
        case .pdf:
            switch selectedPDFFormat {
            case .pdf: return actions.first { $0.id == "pdf.compress" }
            case .pngPages, .jpegPages: return actions.first { $0.id == "pdf.toImages" }
            }
        case .unsupported:
            return nil
        }
    }

    // MARK: - Navigation & Actions

    func reset() {
        cancelAutoClose()
        cancelLoadingAndEstimate()
        cancelActiveConversion(reason: "User reset")
        audioPlayer.stopAndRelease()
        outputScopeGuard.end()
        openErrorMessage = nil
        currentFile = nil
        wantsShrink = false
        targetSizeText = ""
        targetPlan = nil
        estimateSummaryText = nil
        estimateHintText = nil
        conversionProgress = nil
        outputURL = nil
        outputFileSizeBytes = nil
        convertedThumbnail = nil
        lastTargetBytes = nil
        lastEstimatedBytes = nil
        transitionPhase(to: .idle)
        // If hosted in a floating panel, tell it to hide after returning to idle.
        onRequestHide?()
    }

    func endOutputFolderAccess() {
        outputScopeGuard.end()
    }

    func showInFinder() {
        cancelAutoClose()
        guard let url = outputURL else { return }
        if !outputScopeGuard.isActive, let folder = OutputFolderManager.shared.resolveSavedFolder() {
            outputScopeGuard.begin(url: folder)
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func openOutput() {
        cancelAutoClose()
        guard let url = outputURL else { return }
        openErrorMessage = nil

        if !outputScopeGuard.isActive, let folder = OutputFolderManager.shared.resolveSavedFolder() {
            outputScopeGuard.begin(url: folder)
        }

        let scopeActive = outputScopeGuard.isActive
        let exists = FileManager.default.fileExists(atPath: url.path)
        shiftLogger.info("Open clicked | outputURL=\(url.path, privacy: .public) | folderScopeActive=\(scopeActive) | fileExists=\(exists)")

        guard exists else {
            openErrorMessage = "Couldn't open the file. Use Show in Finder instead."
            return
        }

        let opened = NSWorkspace.shared.open(url)
        shiftLogger.info("NSWorkspace.shared.open(url) returned \(opened)")

        if !opened {
            if let appURL = NSWorkspace.shared.urlForApplication(toOpen: url) {
                shiftLogger.info("Falling back to NSWorkspace.open with appURL=\(appURL.path, privacy: .public)")
                NSWorkspace.shared.open(
                    [url],
                    withApplicationAt: appURL,
                    configuration: NSWorkspace.OpenConfiguration()
                ) { [weak self] app, error in
                    Task { @MainActor [weak self] in
                        if let error {
                            shiftLogger.error("Fallback NSWorkspace.open error: \(error.localizedDescription, privacy: .public)")
                            self?.openErrorMessage = "Couldn't open the file. Use Show in Finder instead."
                        } else if app == nil {
                            shiftLogger.error("Fallback NSWorkspace.open returned nil app without error")
                            self?.openErrorMessage = "Couldn't open the file. Use Show in Finder instead."
                        } else {
                            shiftLogger.info("Fallback NSWorkspace.open succeeded")
                        }
                    }
                }
            } else {
                shiftLogger.error("No application found via urlForApplication(toOpen:) for \(url.path, privacy: .public)")
                openErrorMessage = "Couldn't open the file. Use Show in Finder instead."
            }
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 2_800_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                self?.toastMessage = nil
            }
        }
    }
}
