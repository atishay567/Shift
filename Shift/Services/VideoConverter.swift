// Services/VideoConverter.swift
// Shift
// Handles video conversion to MP4 via AVFoundation.

import Foundation
import AVFoundation
import UniformTypeIdentifiers

final class VideoConverter: Converter {

    var supportedInputTypes: [UTType] {
        [.movie, .video, .mpeg4Movie, .quickTimeMovie,
         UTType("com.apple.quicktime-movie") ?? .movie]
            .compactMap { $0 }
    }

    var availableActions: [ConversionAction] {
        ConversionAction.actions(for: .video)
    }

    func convert(
        input: URL,
        action: ConversionAction,
        options: ActionOptions,
        outputDirectory: URL,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> URL {
        guard case .videoConvert(let format, let targetBytes, let targetBitrateBps) = options else {
            throw ConverterError.unsupportedAction
        }

        progress(0.05)
        let asset = AVURLAsset(url: input)

        let preset = choosePreset(for: targetBitrateBps)
        let baseName = input.deletingPathExtension().lastPathComponent
        let isSameFormat = input.pathExtension.lowercased() == format.ext
        let destURL = FileNameHelper.uniqueURL(
            directory: outputDirectory,
            baseName: baseName + (isSameFormat ? AppSettings.resizedSuffix : AppSettings.convertedSuffix),
            ext: format.ext
        )

        if #available(macOS 15.0, *) {
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
                throw ConverterError.exportFailed("Cannot create AVAssetExportSession for this video.")
            }
            session.shouldOptimizeForNetworkUse = true
            if let limit = targetBytes, limit > 0 {
                session.fileLengthLimit = limit
            }

            let progressTask = Task {
                for await state in session.states(updateInterval: 0.1) {
                    if case .exporting(let exportProgress) = state {
                        let fraction = min(max(exportProgress.fractionCompleted, 0.0), 0.99)
                        progress(0.05 + fraction * 0.94)
                    }
                }
            }
            defer { progressTask.cancel() }

            do {
                try await session.export(to: destURL, as: .mp4)
            } catch {
                throw ConverterError.exportFailed(error.localizedDescription)
            }

            progress(1.0)
            return destURL
        } else {
            throw ConverterError.exportFailed("Video MP4 export without deprecated APIs requires macOS 15.0 or newer.")
        }
    }

    private func choosePreset(for targetBitrateBps: Int?) -> String {
        guard let bps = targetBitrateBps else {
            return AVAssetExportPresetHighestQuality
        }
        switch bps {
        case 5_000_000...:
            return AVAssetExportPresetHighestQuality
        case 1_500_000..<5_000_000:
            return AVAssetExportPreset1280x720
        case 600_000..<1_500_000:
            return AVAssetExportPreset960x540
        default:
            return AVAssetExportPreset640x480
        }
    }
}
