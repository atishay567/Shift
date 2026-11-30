// Utilities/TargetSizeHelper.swift
// Shift
// Computes target-size conversion parameters by running real in-memory encodes
// through the exact same encoding pipeline used for output files.

import Foundation
import PDFKit
import os

private nonisolated let targetLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app", category: "TargetSize")

// MARK: - Unit
enum TargetSizeUnit: String, CaseIterable, Identifiable, Sendable {
    case kb = "KB"
    case mb = "MB"
    case gb = "GB"

    var id: String { rawValue }

    nonisolated var bytesMultiplier: Double {
        switch self {
        case .kb: return 1024
        case .mb: return 1024 * 1024
        case .gb: return 1024 * 1024 * 1024
        }
    }
}

// MARK: - Plan Result
struct TargetSizePlan: Sendable {
    let estimatedBytes: Int64
    let resolvedOptions: ActionOptions
    let hintMessage: String?
    let isAlreadySmaller: Bool
    let isUnreachable: Bool
}

// MARK: - TargetSizeHelper
nonisolated enum TargetSizeHelper {

    private static let maxTotalIterations = 10
    private static let maxSearchSeconds: Double = 20.0
    private static let minImageScale: Double = 0.1

    /// Keeps only ASCII digits and at most one decimal point.
    static func sanitizeNumericInput(_ raw: String) -> String {
        var seenDot = false
        var result = ""
        for ch in raw {
            if ch.isASCII && ch.isNumber {
                result.append(ch)
            } else if ch == "." && !seenDot {
                seenDot = true
                if result.isEmpty { result = "0" }
                result.append(ch)
            }
        }
        return result
    }

    /// Converts typed text + unit to target bytes. Returns nil if empty or <= 0.
    static func parseTargetBytes(text: String, unit: TargetSizeUnit) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Double(trimmed), value > 0 else { return nil }
        let bytes = value * unit.bytesMultiplier
        guard bytes.isFinite, bytes >= 1 else { return nil }
        return Int64(bytes)
    }

    /// Searches encoding parameters against `targetBytes` using the real encoding path.
    /// Enforces a hard cap of 10 iterations and 20 seconds.
    static func calculatePlan(
        file: FileItem,
        targetBytes: Int64,
        imageFormat: ImageFormat,
        stripMetadata: Bool,
        audioFormat: AudioFormat,
        pdfFormat: PDFOutputFormat,
        defaultOptions: ActionOptions
    ) throws -> TargetSizePlan {
        try Task.checkCancellation()
        let startTime = ContinuousClock.now

        targetLogger.info("Target-size search started: input=\(file.url.lastPathComponent, privacy: .public), category=\(file.category.rawValue, privacy: .public), originalBytes=\(file.fileSizeBytes), targetBytes=\(targetBytes)")

        // Validation: skip shrinking if original is already smaller or equal
        if file.fileSizeBytes > 0 && targetBytes >= file.fileSizeBytes {
            let estimated: Int64
            if file.category == .image {
                estimated = try ImageConverter.estimateEncodedSize(input: file.url, options: defaultOptions)
            } else {
                estimated = file.fileSizeBytes
            }
            targetLogger.info("Target-size search finished immediately: Already smaller than target (\(file.fileSizeBytes) <= \(targetBytes)). Final estimatedBytes=\(estimated)")
            return TargetSizePlan(
                estimatedBytes: estimated,
                resolvedOptions: defaultOptions,
                hintMessage: "Already smaller than that",
                isAlreadySmaller: true,
                isUnreachable: false
            )
        }

        let plan: TargetSizePlan
        switch file.category {
        case .image:
            plan = try searchImageTarget(
                url: file.url,
                targetBytes: targetBytes,
                format: imageFormat,
                stripMetadata: stripMetadata,
                startTime: startTime
            )

        case .audio:
            plan = calculateAudioTarget(
                durationSeconds: file.durationSeconds ?? 0,
                targetBytes: targetBytes,
                selectedFormat: audioFormat
            )

        case .pdf:
            if pdfFormat == .pdf {
                plan = try searchPDFTarget(url: file.url, targetBytes: targetBytes, startTime: startTime)
            } else {
                plan = TargetSizePlan(
                    estimatedBytes: targetBytes,
                    resolvedOptions: defaultOptions,
                    hintMessage: nil,
                    isAlreadySmaller: false,
                    isUnreachable: false
                )
            }

        case .video:
            plan = calculateVideoTarget(
                durationSeconds: file.durationSeconds ?? 0,
                targetBytes: targetBytes
            )

        case .unsupported:
            throw ConverterError.unsupportedInputType
        }

        targetLogger.info("Target-size search finished: finalEstimatedBytes=\(plan.estimatedBytes), unreachable=\(plan.isUnreachable), hint=\(plan.hintMessage ?? "none", privacy: .public)")
        return plan
    }

    private static func isTimedOut(since start: ContinuousClock.Instant) -> Bool {
        let elapsed = start.duration(to: .now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        return seconds >= maxSearchSeconds
    }

    // MARK: - Image Search

    private static func searchImageTarget(
        url: URL,
        targetBytes: Int64,
        format: ImageFormat,
        stripMetadata: Bool,
        startTime: ContinuousClock.Instant
    ) throws -> TargetSizePlan {
        if format.isLossy {
            return try searchLossyImage(url: url, targetBytes: targetBytes, format: format, stripMetadata: stripMetadata, startTime: startTime)
        } else {
            return try searchLosslessImage(url: url, targetBytes: targetBytes, format: format, stripMetadata: stripMetadata, startTime: startTime)
        }
    }

    private static func searchLossyImage(
        url: URL,
        targetBytes: Int64,
        format: ImageFormat,
        stripMetadata: Bool,
        startTime: ContinuousClock.Instant
    ) throws -> TargetSizePlan {
        let tolerance = max(1024, targetBytes / 20) // ~5%
        var iteration = 0

        var bestUnderTargetOpts: ActionOptions?
        var bestUnderTargetBytes: Int64 = Int64.max
        var smallestOpts: ActionOptions = .imageConvert(format: format, quality: 0.05, stripMetadata: stripMetadata, scale: 1.0)
        var smallestBytes: Int64 = Int64.max

        func runEncode(quality: Double, scale: Double) throws -> Int64 {
            try Task.checkCancellation()
            iteration += 1
            let opts: ActionOptions = .imageConvert(format: format, quality: quality, stripMetadata: stripMetadata, scale: scale)
            let bytes = Int64(try ImageConverter.encodeImageData(input: url, options: opts).data.count)
            targetLogger.info("Target-size iteration \(iteration)/\(maxTotalIterations): format=\(format.rawValue, privacy: .public), quality=\(String(format: "%.2f", quality), privacy: .public), scale=\(String(format: "%.2f", scale), privacy: .public) -> \(bytes) bytes")

            if bytes < smallestBytes {
                smallestBytes = bytes
                smallestOpts = opts
            }
            if bytes <= targetBytes {
                if bestUnderTargetOpts == nil || bytes > bestUnderTargetBytes {
                    bestUnderTargetBytes = bytes
                    bestUnderTargetOpts = opts
                }
            }
            return bytes
        }

        // Phase 1: Binary search quality (0.05...1.0) at scale = 1.0 (up to 7 iterations)
        var lo = 0.05
        var hi = 1.0
        for _ in 0..<7 {
            if iteration >= maxTotalIterations || isTimedOut(since: startTime) { break }
            let mid = (lo + hi) / 2.0
            let bytes = try runEncode(quality: mid, scale: 1.0)
            if bytes <= targetBytes {
                lo = mid
                if targetBytes - bytes <= tolerance {
                    return TargetSizePlan(
                        estimatedBytes: bytes,
                        resolvedOptions: .imageConvert(format: format, quality: mid, stripMetadata: stripMetadata, scale: 1.0),
                        hintMessage: nil,
                        isAlreadySmaller: false,
                        isUnreachable: false
                    )
                }
            } else {
                hi = mid
            }
        }

        if let bestOpts = bestUnderTargetOpts {
            return TargetSizePlan(
                estimatedBytes: bestUnderTargetBytes,
                resolvedOptions: bestOpts,
                hintMessage: nil,
                isAlreadySmaller: false,
                isUnreachable: false
            )
        }

        // Phase 2: Quality alone wasn't enough; step down pixel scale within remaining budget
        let fallbackScales = [0.75, 0.5, 0.3, minImageScale]
        for scale in fallbackScales {
            if scale < minImageScale { break }
            if iteration >= maxTotalIterations || isTimedOut(since: startTime) { break }
            let bytes = try runEncode(quality: 0.25, scale: scale)
            if bytes <= targetBytes {
                return TargetSizePlan(
                    estimatedBytes: bytes,
                    resolvedOptions: .imageConvert(format: format, quality: 0.25, stripMetadata: stripMetadata, scale: scale),
                    hintMessage: nil,
                    isAlreadySmaller: false,
                    isUnreachable: false
                )
            }
            if iteration >= maxTotalIterations || isTimedOut(since: startTime) { break }
            let minBytes = try runEncode(quality: 0.05, scale: scale)
            if minBytes <= targetBytes {
                return TargetSizePlan(
                    estimatedBytes: minBytes,
                    resolvedOptions: .imageConvert(format: format, quality: 0.05, stripMetadata: stripMetadata, scale: scale),
                    hintMessage: nil,
                    isAlreadySmaller: false,
                    isUnreachable: false
                )
            }
        }

        // Return best/smallest result found so far
        if let bestOpts = bestUnderTargetOpts {
            return TargetSizePlan(
                estimatedBytes: bestUnderTargetBytes,
                resolvedOptions: bestOpts,
                hintMessage: nil,
                isAlreadySmaller: false,
                isUnreachable: false
            )
        }

        return TargetSizePlan(
            estimatedBytes: smallestBytes,
            resolvedOptions: smallestOpts,
            hintMessage: "Smallest possible: \(SizeEstimator.formattedSize(smallestBytes))",
            isAlreadySmaller: false,
            isUnreachable: true
        )
    }

    private static func searchLosslessImage(
        url: URL,
        targetBytes: Int64,
        format: ImageFormat,
        stripMetadata: Bool,
        startTime: ContinuousClock.Instant
    ) throws -> TargetSizePlan {
        var iteration = 0
        var lo = minImageScale
        var hi = 0.95
        var bestUnderOpts: ActionOptions?
        var bestUnderBytes: Int64 = Int64.max
        var smallestOpts: ActionOptions = .imageConvert(format: format, quality: 1.0, stripMetadata: stripMetadata, scale: minImageScale)
        var smallestBytes: Int64 = Int64.max

        // Binary search scale between minImageScale (0.1) and 0.95, capped at maxTotalIterations
        for _ in 0..<maxTotalIterations {
            if isTimedOut(since: startTime) { break }
            try Task.checkCancellation()
            iteration += 1

            let mid = max(minImageScale, min(0.95, (lo + hi) / 2.0))
            let opts: ActionOptions = .imageConvert(format: format, quality: 1.0, stripMetadata: stripMetadata, scale: mid)
            let bytes = Int64(try ImageConverter.encodeImageData(input: url, options: opts).data.count)
            targetLogger.info("Target-size lossless iteration \(iteration)/\(maxTotalIterations): format=\(format.rawValue, privacy: .public), scale=\(String(format: "%.3f", mid), privacy: .public) -> \(bytes) bytes")

            if bytes < smallestBytes {
                smallestBytes = bytes
                smallestOpts = opts
            }

            if bytes <= targetBytes {
                if bestUnderOpts == nil || bytes > bestUnderBytes {
                    bestUnderBytes = bytes
                    bestUnderOpts = opts
                }
                lo = mid
                if targetBytes - bytes <= max(1024, targetBytes / 20) {
                    break
                }
            } else {
                hi = mid
                if mid <= minImageScale + 0.005 {
                    break
                }
            }
        }

        // Ensure we tried minImageScale if nothing fit yet and budget remains
        if bestUnderOpts == nil && iteration < maxTotalIterations && !isTimedOut(since: startTime) {
            try Task.checkCancellation()
            iteration += 1
            let opts: ActionOptions = .imageConvert(format: format, quality: 1.0, stripMetadata: stripMetadata, scale: minImageScale)
            let bytes = Int64(try ImageConverter.encodeImageData(input: url, options: opts).data.count)
            targetLogger.info("Target-size lossless min-scale check iteration \(iteration)/\(maxTotalIterations): scale=\(minImageScale) -> \(bytes) bytes")
            if bytes < smallestBytes {
                smallestBytes = bytes
                smallestOpts = opts
            }
            if bytes <= targetBytes {
                bestUnderBytes = bytes
                bestUnderOpts = opts
            }
        }

        if let bestOpts = bestUnderOpts {
            let hint = format == .png
                ? "PNG is lossless, so it resizes the image to reach the target"
                : "Lossless format resizes the image to reach the target"
            return TargetSizePlan(
                estimatedBytes: bestUnderBytes,
                resolvedOptions: bestOpts,
                hintMessage: hint,
                isAlreadySmaller: false,
                isUnreachable: false
            )
        }

        return TargetSizePlan(
            estimatedBytes: smallestBytes,
            resolvedOptions: smallestOpts,
            hintMessage: "Smallest possible: \(SizeEstimator.formattedSize(smallestBytes))",
            isAlreadySmaller: false,
            isUnreachable: true
        )
    }

    // MARK: - Audio Target

    private static func calculateAudioTarget(
        durationSeconds: Double,
        targetBytes: Int64,
        selectedFormat: AudioFormat
    ) -> TargetSizePlan {
        guard durationSeconds > 0 else {
            return TargetSizePlan(
                estimatedBytes: targetBytes,
                resolvedOptions: .audioConvert(format: .m4a, bitrate: 128),
                hintMessage: nil,
                isAlreadySmaller: false,
                isUnreachable: false
            )
        }

        let neededBps = (Double(targetBytes) * 8.0) / durationSeconds
        let neededKbps = Int((neededBps / 1000.0).rounded(.down))
        let clampedKbps = max(32, min(320, neededKbps))
        let estimatedBytes = Int64((Double(clampedKbps) * 1000.0 * durationSeconds) / 8.0)
        let unreachable = neededKbps < 32

        targetLogger.info("Audio target bitrate computed: neededKbps=\(neededKbps), clampedKbps=\(clampedKbps), estimatedBytes=\(estimatedBytes)")

        let hint: String? = unreachable
            ? "Smallest possible: \(SizeEstimator.formattedSize(estimatedBytes))"
            : (selectedFormat != .m4a ? "Encoding as AAC (M4A) at \(clampedKbps) kbps to match target" : nil)

        return TargetSizePlan(
            estimatedBytes: estimatedBytes,
            resolvedOptions: .audioConvert(format: .m4a, bitrate: clampedKbps),
            hintMessage: hint,
            isAlreadySmaller: false,
            isUnreachable: unreachable
        )
    }

    // MARK: - PDF Target

    private static func searchPDFTarget(
        url: URL,
        targetBytes: Int64,
        startTime: ContinuousClock.Instant
    ) throws -> TargetSizePlan {
        guard let doc = PDFDocument(url: url) else {
            throw ConverterError.readFailure("Cannot open PDF.")
        }

        let tolerance = max(2048, targetBytes / 20)
        let scales = [1.5, 1.0, 0.75, 0.5, 0.35]
        var iteration = 0
        var smallestBytes: Int64 = Int64.max
        var smallestOpts: ActionOptions = .pdfCompressCustom(scale: 0.35, jpegQuality: 0.12)

        for scale in scales {
            if iteration >= maxTotalIterations || isTimedOut(since: startTime) { break }
            try Task.checkCancellation()
            iteration += 1
            let minQData = try PDFConverter.encodeCompressedPDFData(doc: doc, scale: CGFloat(scale), jpegQuality: 0.12)
            let minBytes = Int64(minQData.count)
            targetLogger.info("PDF target iteration \(iteration)/\(maxTotalIterations): scale=\(scale), quality=0.12 -> \(minBytes) bytes")

            if minBytes < smallestBytes {
                smallestBytes = minBytes
                smallestOpts = .pdfCompressCustom(scale: scale, jpegQuality: 0.12)
            }

            if minBytes <= targetBytes {
                var lo = 0.12
                var hi = 0.85
                var bestBytes = minBytes
                var bestOpts = ActionOptions.pdfCompressCustom(scale: scale, jpegQuality: 0.12)

                while iteration < maxTotalIterations && !isTimedOut(since: startTime) {
                    try Task.checkCancellation()
                    iteration += 1
                    let mid = (lo + hi) / 2.0
                    let data = try PDFConverter.encodeCompressedPDFData(doc: doc, scale: CGFloat(scale), jpegQuality: mid)
                    let bytes = Int64(data.count)
                    targetLogger.info("PDF target iteration \(iteration)/\(maxTotalIterations): scale=\(scale), quality=\(String(format: "%.2f", mid), privacy: .public) -> \(bytes) bytes")

                    if bytes <= targetBytes {
                        bestBytes = bytes
                        bestOpts = .pdfCompressCustom(scale: scale, jpegQuality: mid)
                        lo = mid
                        if targetBytes - bytes <= tolerance { break }
                    } else {
                        hi = mid
                    }
                    if hi - lo < 0.05 { break }
                }

                return TargetSizePlan(
                    estimatedBytes: bestBytes,
                    resolvedOptions: bestOpts,
                    hintMessage: nil,
                    isAlreadySmaller: false,
                    isUnreachable: false
                )
            }
        }

        return TargetSizePlan(
            estimatedBytes: smallestBytes,
            resolvedOptions: smallestOpts,
            hintMessage: "Smallest possible: \(SizeEstimator.formattedSize(smallestBytes))",
            isAlreadySmaller: false,
            isUnreachable: true
        )
    }

    // MARK: - Video Target

    private static func calculateVideoTarget(
        durationSeconds: Double,
        targetBytes: Int64
    ) -> TargetSizePlan {
        guard durationSeconds > 0 else {
            return TargetSizePlan(
                estimatedBytes: targetBytes,
                resolvedOptions: .videoConvert(format: .mp4, targetBytes: targetBytes, targetBitrateBps: nil),
                hintMessage: nil,
                isAlreadySmaller: false,
                isUnreachable: false
            )
        }

        let neededBps = Int((Double(targetBytes) * 8.0) / durationSeconds)
        let minBps = 150_000
        let minBytes = Int64((Double(minBps) * durationSeconds) / 8.0)

        targetLogger.info("Video target bitrate computed: neededBps=\(neededBps), minBps=\(minBps), targetBytes=\(targetBytes)")

        if neededBps < minBps {
            return TargetSizePlan(
                estimatedBytes: minBytes,
                resolvedOptions: .videoConvert(format: .mp4, targetBytes: minBytes, targetBitrateBps: minBps),
                hintMessage: "Smallest possible: \(SizeEstimator.formattedSize(minBytes))",
                isAlreadySmaller: false,
                isUnreachable: true
            )
        }

        return TargetSizePlan(
            estimatedBytes: targetBytes,
            resolvedOptions: .videoConvert(format: .mp4, targetBytes: targetBytes, targetBitrateBps: neededBps),
            hintMessage: nil,
            isAlreadySmaller: false,
            isUnreachable: false
        )
    }
}
