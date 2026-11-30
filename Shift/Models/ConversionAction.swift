// Models/ConversionAction.swift
// Shift
// Defines formats, options, and the action taxonomy for all converters.

import Foundation
import SwiftUI
import ImageIO

// MARK: - Action Options
enum ActionOptions: Sendable {
    case imageConvert(format: ImageFormat, quality: Double, stripMetadata: Bool, scale: Double = 1.0)
    case imageResize(mode: ResizeMode, value: Double, quality: Double)
    case audioConvert(format: AudioFormat, bitrate: Int)
    case pdfToImages(format: ImageFormat, dpi: Int)
    case pdfMerge
    case pdfCompress(quality: PDFQuality)
    case pdfCompressCustom(scale: Double, jpegQuality: Double)
    case videoConvert(format: VideoFormat, targetBytes: Int64?, targetBitrateBps: Int?)
}

// MARK: - Image Format
enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg = "JPEG"
    case png  = "PNG"
    case heic = "HEIC"
    case tiff = "TIFF"
    case webp = "WebP"

    nonisolated var id: String { rawValue }

    nonisolated var uti: String {
        switch self {
        case .jpeg: return "public.jpeg"
        case .png:  return "public.png"
        case .heic: return "public.heic"
        case .tiff: return "public.tiff"
        case .webp: return "org.webm.webp"
        }
    }

    nonisolated var ext: String {
        switch self {
        case .jpeg: return "jpg"
        case .png:  return "png"
        case .heic: return "heic"
        case .tiff: return "tiff"
        case .webp: return "webp"
        }
    }

    nonisolated var isLossy: Bool {
        self == .jpeg || self == .heic || self == .webp
    }

    /// Formats the current macOS ImageIO subsystem can write.
    static var writableCases: [ImageFormat] {
        let supported = Set((CGImageDestinationCopyTypeIdentifiers() as? [String]) ?? [])
        return allCases.filter { supported.contains($0.uti) }
    }
}

// MARK: - Audio Format
enum AudioFormat: String, CaseIterable, Identifiable, Sendable {
    case m4a  = "M4A"
    case wav  = "WAV"
    case aiff = "AIFF"
    case caf  = "CAF"
    case mp3  = "MP3"

    nonisolated var id: String { rawValue }

    nonisolated var ext: String {
        switch self {
        case .m4a:  return "m4a"
        case .wav:  return "wav"
        case .aiff: return "aiff"
        case .caf:  return "caf"
        case .mp3:  return "mp3"
        }
    }

    /// MP3 is only shown when a bundled encoder (e.g. ffmpeg) is present in the app bundle.
    nonisolated static var isMP3EncoderAvailable: Bool {
        Bundle.main.path(forResource: "ffmpeg", ofType: nil) != nil
    }

    nonisolated static var availableCases: [AudioFormat] {
        isMP3EncoderAvailable ? allCases : [.m4a, .wav, .aiff, .caf]
    }
}

// MARK: - Video Format
enum VideoFormat: String, CaseIterable, Identifiable, Sendable {
    case mp4 = "MP4"

    nonisolated var id: String { rawValue }
    nonisolated var ext: String { "mp4" }
}

// MARK: - PDF Output Format
enum PDFOutputFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf       = "PDF"
    case pngPages  = "PNG pages"
    case jpegPages = "JPEG pages"

    nonisolated var id: String { rawValue }
}

enum ResizeMode: String, CaseIterable, Identifiable, Sendable {
    case percentage   = "Percentage"
    case maxDimension = "Max Dimension"
    nonisolated var id: String { rawValue }
}

enum PDFQuality: String, CaseIterable, Identifiable, Sendable {
    case screen = "Screen (small)"
    case ebook  = "eBook"
    case print  = "Print"
    nonisolated var id: String { rawValue }
}

// MARK: - ConversionAction
struct ConversionAction: Identifiable {
    let id: String
    let title: String
    let description: String
    let sfSymbol: String
    let category: FileCategory
    let defaultOptions: ActionOptions

    static let allActions: [ConversionAction] = [
        ConversionAction(
            id: "img.convert",
            title: "Convert Format",
            description: "Change to JPEG, PNG, HEIC, TIFF, or WebP",
            sfSymbol: "arrow.2.squarepath",
            category: .image,
            defaultOptions: .imageConvert(format: .jpeg, quality: 0.85, stripMetadata: false, scale: 1.0)
        ),
        ConversionAction(
            id: "img.compress",
            title: "Compress",
            description: "Reduce file size",
            sfSymbol: "square.and.arrow.down.fill",
            category: .image,
            defaultOptions: .imageConvert(format: .jpeg, quality: 0.6, stripMetadata: false, scale: 1.0)
        ),
        ConversionAction(
            id: "img.resize",
            title: "Resize",
            description: "Scale by percentage or max dimension",
            sfSymbol: "arrow.up.left.and.arrow.down.right",
            category: .image,
            defaultOptions: .imageResize(mode: .percentage, value: 50, quality: 0.85)
        ),
        ConversionAction(
            id: "audio.convert",
            title: "Convert Format",
            description: "M4A, WAV, AIFF, or CAF",
            sfSymbol: "waveform.badge.plus",
            category: .audio,
            defaultOptions: .audioConvert(format: .m4a, bitrate: 192)
        ),
        ConversionAction(
            id: "video.convert",
            title: "Convert to MP4",
            description: "Export video as MP4",
            sfSymbol: "film",
            category: .video,
            defaultOptions: .videoConvert(format: .mp4, targetBytes: nil, targetBitrateBps: nil)
        ),
        ConversionAction(
            id: "pdf.toImages",
            title: "Export as Images",
            description: "Render each page to PNG or JPEG",
            sfSymbol: "photo.stack",
            category: .pdf,
            defaultOptions: .pdfToImages(format: .png, dpi: 150)
        ),
        ConversionAction(
            id: "pdf.merge",
            title: "Merge PDFs",
            description: "Combine PDFs into one",
            sfSymbol: "doc.on.doc",
            category: .pdf,
            defaultOptions: .pdfMerge
        ),
        ConversionAction(
            id: "pdf.compress",
            title: "Compress PDF",
            description: "Reduce PDF size",
            sfSymbol: "arrow.down.doc",
            category: .pdf,
            defaultOptions: .pdfCompress(quality: .screen)
        ),
    ]

    static func actions(for category: FileCategory) -> [ConversionAction] {
        allActions.filter { $0.category == category }
    }
}
