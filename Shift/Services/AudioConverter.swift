// Services/AudioConverter.swift
// Shift
// Handles audio format conversion via AVAudioFile.
//
// MP3 encoding: not supported by AVFoundation natively.
// To add MP3 encoding in a future version, bundle a compiled FFmpeg binary
// and invoke it via Process():
//   let task = Process()
//   task.launchPath = Bundle.main.path(forResource: "ffmpeg", ofType: nil)
//   task.arguments = ["-i", inputPath, "-b:a", "\(bitrate)k", outputPath]

import Foundation
import AVFoundation
import UniformTypeIdentifiers

final class AudioConverter: Converter {

    // MARK: - Protocol
    var supportedInputTypes: [UTType] {
        [.audio, .mpeg4Audio, .aiff, .wav,
         UTType("com.apple.coreaudio-format") ?? .audio,
         UTType("public.mp3") ?? .audio]
            .compactMap { $0 }
    }

    var availableActions: [ConversionAction] {
        ConversionAction.actions(for: .audio)
    }

    // MARK: - Convert
    func convert(
        input: URL,
        action: ConversionAction,
        options: ActionOptions,
        outputDirectory: URL,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> URL {
        guard case .audioConvert(let format, let bitrate) = options else {
            throw ConverterError.unsupportedAction
        }
        if format == .mp3 && !AudioFormat.isMP3EncoderAvailable {
            throw ConverterError.unsupportedAction
        }

        progress(0.05)

        let baseName = input.deletingPathExtension().lastPathComponent
        let isSameFormat = input.pathExtension.lowercased() == format.ext
        let destURL  = FileNameHelper.uniqueURL(
            directory: outputDirectory,
            baseName: baseName + (isSameFormat ? AppSettings.resizedSuffix : AppSettings.convertedSuffix),
            ext: format.ext
        )

        try await AudioEncoderActor.shared.encode(
            input: input,
            to: destURL,
            format: format,
            bitrate: bitrate,
            progress: progress
        )

        progress(1.0)
        return destURL
    }
}

// MARK: - Isolated Audio Encoder Actor
private actor AudioEncoderActor {
    static let shared = AudioEncoderActor()

    func encode(
        input: URL,
        to destURL: URL,
        format: AudioFormat,
        bitrate: Int,
        progress: (Double) -> Void
    ) throws {
        let sourceFile: AVAudioFile
        do {
            sourceFile = try AVAudioFile(forReading: input)
        } catch {
            throw ConverterError.readFailure(error.localizedDescription)
        }

        let processingFormat = sourceFile.processingFormat
        let totalFrames = sourceFile.length
        let outputSettings = audioSettings(
            format: format,
            bitrate: bitrate,
            sampleRate: processingFormat.sampleRate,
            channels: processingFormat.channelCount
        )

        let destFile: AVAudioFile
        do {
            destFile = try AVAudioFile(
                forWriting: destURL,
                settings: outputSettings,
                commonFormat: processingFormat.commonFormat,
                interleaved: processingFormat.isInterleaved
            )
        } catch {
            throw ConverterError.writeFailure(error.localizedDescription)
        }

        let chunkSize: AVAudioFrameCount = 8192
        guard let buffer = AVAudioPCMBuffer(pcmFormat: processingFormat, frameCapacity: chunkSize) else {
            throw ConverterError.encodingFailure("Cannot allocate audio buffer.")
        }

        var framesRead: AVAudioFramePosition = 0
        while framesRead < totalFrames {
            let remaining = totalFrames - framesRead
            let framesToRead = AVAudioFrameCount(min(AVAudioFramePosition(chunkSize), remaining))

            do {
                try sourceFile.read(into: buffer, frameCount: framesToRead)
            } catch {
                throw ConverterError.readFailure(error.localizedDescription)
            }

            if buffer.frameLength == 0 {
                break
            }

            do {
                try destFile.write(from: buffer)
            } catch {
                throw ConverterError.writeFailure(error.localizedDescription)
            }

            framesRead += AVAudioFramePosition(buffer.frameLength)
            if totalFrames > 0 {
                let pct = min(Double(framesRead) / Double(totalFrames), 0.99)
                progress(0.05 + pct * 0.94)
            }
        }
    }

    private func audioSettings(
        format: AudioFormat,
        bitrate: Int,
        sampleRate: Double,
        channels: AVAudioChannelCount
    ) -> [String: Any] {
        switch format {
        case .m4a:
            return [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVEncoderBitRateKey: bitrate * 1000
            ]
        case .wav:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
        case .aiff:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: true
            ]
        case .caf, .mp3:
            return [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: sampleRate,
                AVNumberOfChannelsKey: channels,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false
            ]
        }
    }
}
