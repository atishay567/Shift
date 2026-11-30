// Services/ImageConverter.swift
// Shift
// Handles all image conversion, compression, and resizing via ImageIO.

import Foundation
import UniformTypeIdentifiers
import ImageIO
import CoreGraphics
import AppKit
import os

private let imageLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app", category: "ImageConverter")

final class ImageConverter: Converter {

    // MARK: - Protocol
    var supportedInputTypes: [UTType] {
        [.jpeg, .png, .heic, .tiff, .bmp, .gif, .webP,
         UTType("public.heif") ?? .heic]
            .compactMap { $0 }
    }

    var availableActions: [ConversionAction] {
        ConversionAction.actions(for: .image)
    }

    // MARK: - Convert
    func convert(
        input: URL,
        action: ConversionAction,
        options: ActionOptions,
        outputDirectory: URL,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> URL {
        let encoded = try Self.encodeImageData(input: input, options: options)
        imageLogger.info("Image encode finished: bytes=\(encoded.data.count), format=\(encoded.format.rawValue, privacy: .public)")

        let baseName = input.deletingPathExtension().lastPathComponent
        let destURL = FileNameHelper.uniqueURL(
            directory: outputDirectory,
            baseName: baseName + encoded.suffix,
            ext: encoded.format.ext
        )
        imageLogger.info("Image output URL chosen: \(destURL.path, privacy: .public)")

        do {
            try encoded.data.write(to: destURL, options: .atomic)
            imageLogger.info("Image file written to disk: \(destURL.path, privacy: .public)")
        } catch {
            imageLogger.error("Image write failed: \(error.localizedDescription, privacy: .public)")
            throw ConverterError.writeFailure(error.localizedDescription)
        }

        progress(1.0)
        return destURL
    }

    // MARK: - Shared Real-Encode Pipeline (used by both conversion and size estimation)

    /// Encodes the input image in memory using the exact same ImageIO CGImageDestination,
    /// format, quality, resize, and metadata-stripping settings as the real conversion.
    nonisolated static func encodeImageData(
        input: URL,
        options: ActionOptions,
        maxEstimatePixelDimension: Int? = nil
    ) throws -> (data: Data, format: ImageFormat, suffix: String) {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil) else {
            throw ConverterError.readFailure("Cannot create image source.")
        }

        let metadata = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let cgImage = try loadCGImage(from: source, metadata: metadata, maxDimension: maxEstimatePixelDimension)

        let targetImage: CGImage
        let targetFormat: ImageFormat
        let targetQuality: Double
        let metadataToWrite: [CFString: Any]?
        let suffix: String

        switch options {
        case .imageConvert(let format, let quality, let strip, let scale):
            let clampedScale = max(0.05, min(1.0, scale))
            targetImage = clampedScale < 0.999
                ? try resize(cgImage, mode: .percentage, value: clampedScale * 100.0)
                : cgImage
            targetFormat = format
            targetQuality = quality
            metadataToWrite = strip ? nil : metadata
            suffix = (format == imageFormat(for: input)) ? AppSettings.resizedSuffix : AppSettings.convertedSuffix

        case .imageResize(let mode, let value, let quality):
            targetImage = try resize(cgImage, mode: mode, value: value)
            targetFormat = imageFormat(for: input)
            targetQuality = quality
            metadataToWrite = metadata
            suffix = AppSettings.resizedSuffix


        default:
            throw ConverterError.unsupportedAction
        }

        let mutableData = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            mutableData,
            targetFormat.uti as CFString,
            1,
            nil
        ) else {
            throw ConverterError.writeFailure("Cannot create image destination.")
        }

        var props: [CFString: Any] = [:]
        if let md = metadataToWrite {
            props[kCGImageDestinationMergeMetadata] = true
            props[kCGImageMetadataShouldExcludeGPS] = false
            for (k, v) in md {
                props[k] = v
            }
        }

        // Lossy quality applies to JPEG, HEIC, and WebP; PNG/TIFF ignore it.
        if targetFormat.isLossy {
            props[kCGImageDestinationLossyCompressionQuality] = targetQuality
        }

        CGImageDestinationAddImage(dest, targetImage, props as CFDictionary)

        guard CGImageDestinationFinalize(dest) else {
            throw ConverterError.writeFailure("CGImageDestinationFinalize failed.")
        }

        return (mutableData as Data, targetFormat, suffix)
    }

    /// Estimates the exact encoded output size in bytes using the shared ImageIO encoding path.
    nonisolated static func estimateEncodedSize(input: URL, options: ActionOptions) throws -> Int64 {
        // Only downsample for speed if the image is huge (> 6000 px on its longest side).
        let encoded = try encodeImageData(input: input, options: options, maxEstimatePixelDimension: 6000)
        return Int64(encoded.data.count)
    }

    // MARK: - Helpers

    private nonisolated static func loadCGImage(
        from source: CGImageSource,
        metadata: [CFString: Any]?,
        maxDimension: Int?
    ) throws -> CGImage {
        if let maxDim = maxDimension,
           let width = metadata?[kCGImagePropertyPixelWidth] as? Int,
           let height = metadata?[kCGImagePropertyPixelHeight] as? Int,
           max(width, height) > maxDim {
            let thumbOptions: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDim,
                kCGImageSourceCreateThumbnailWithTransform: true
            ]
            if let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
                return thumb
            }
        }

        guard let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ConverterError.readFailure("Cannot decode image pixels.")
        }
        return cgImage
    }

    nonisolated static func imageFormat(for url: URL) -> ImageFormat {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg":  return .jpeg
        case "png":          return .png
        case "heic", "heif": return .heic
        case "tiff", "tif":  return .tiff
        case "webp":         return .webp
        default:             return .jpeg
        }
    }

    private nonisolated static func resize(_ image: CGImage, mode: ResizeMode, value: Double) throws -> CGImage {
        let origW = Double(image.width)
        let origH = Double(image.height)
        var newW: Int
        var newH: Int

        switch mode {
        case .percentage:
            let factor = max(0.01, min(1.0, value / 100.0))
            newW = max(1, Int(origW * factor))
            newH = max(1, Int(origH * factor))
        case .maxDimension:
            let maxDim = max(1.0, value)
            let scale  = min(maxDim / origW, maxDim / origH)
            if scale >= 1.0 { return image }   // already smaller
            newW = max(1, Int(origW * scale))
            newH = max(1, Int(origH * scale))
        }

        guard let ctx = CGContext(
            data: nil,
            width: newW, height: newH,
            bitsPerComponent: image.bitsPerComponent,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: image.bitmapInfo.rawValue
        ) else {
            throw ConverterError.encodingFailure("Cannot create resize context.")
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        guard let result = ctx.makeImage() else {
            throw ConverterError.encodingFailure("Resize context produced no image.")
        }
        return result
    }
}
