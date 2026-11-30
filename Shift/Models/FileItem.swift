// Models/FileItem.swift
// Shift
// Represents a dropped file, its UTType classification, QuickLook thumbnail, and metadata.

import Foundation
import UniformTypeIdentifiers
import AppKit
import ImageIO
import PDFKit
import AVFoundation
import QuickLookThumbnailing

// MARK: - File Category
enum FileCategory: String, CaseIterable {
    case image = "Image"
    case audio = "Audio"
    case video = "Video"
    case pdf   = "PDF"
    case unsupported = "Unsupported"

    var sfSymbol: String {
        switch self {
        case .image:       return "photo"
        case .audio:       return "waveform"
        case .video:       return "film"
        case .pdf:         return "doc.richtext"
        case .unsupported: return "questionmark.circle"
        }
    }

    static func classify(_ utType: UTType) -> FileCategory {
        if utType.conforms(to: .image) { return .image }
        if utType.conforms(to: .audio) { return .audio }
        if utType.conforms(to: .movie) || utType.conforms(to: .video) { return .video }
        if utType.conforms(to: .pdf)   { return .pdf }
        return .unsupported
    }
}

// MARK: - FileItem
struct FileItem: Identifiable {
    let id: UUID
    let url: URL
    let name: String
    let displayName: String
    let ext: String
    let utType: UTType
    let category: FileCategory
    let fileSizeBytes: Int64

    var thumbnail: NSImage?
    var pixelWidth: Int?
    var pixelHeight: Int?
    var pageCount: Int?
    var durationSeconds: Double?

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.name = url.deletingPathExtension().lastPathComponent
        self.displayName = url.lastPathComponent
        self.ext = url.pathExtension.lowercased()

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }

        if let detected = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            self.utType = detected
        } else {
            self.utType = UTType(filenameExtension: url.pathExtension) ?? .data
        }

        self.category = FileCategory.classify(self.utType)

        if let res = try? url.resourceValues(forKeys: [.fileSizeKey]),
           let size = res.fileSize {
            self.fileSizeBytes = Int64(size)
        } else {
            self.fileSizeBytes = 0
        }
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: fileSizeBytes, countStyle: .file)
    }

    var typeDescription: String {
        if let desc = utType.localizedDescription, !desc.isEmpty {
            return desc
        }
        return ext.isEmpty ? category.rawValue : ext.uppercased()
    }

    /// Uppercased canonical format label derived from UTType preferred extension / file extension.
    var originalFormatLabel: String {
        let rawExt = (utType.preferredFilenameExtension
            ?? UTType(filenameExtension: ext)?.preferredFilenameExtension
            ?? ext).lowercased()
        switch rawExt {
        case "jpg", "jpeg": return "JPEG"
        case "tif", "tiff": return "TIFF"
        case "":            return category.rawValue.uppercased()
        default:            return rawExt.uppercased()
        }
    }

    var detailTags: [String] {
        var tags = [ext.isEmpty ? typeDescription : ext.uppercased(), formattedSize]
        if let w = pixelWidth, let h = pixelHeight {
            tags.append("\(w) × \(h)")
        } else if let pages = pageCount {
            tags.append(pages == 1 ? "1 page" : "\(pages) pages")
        } else if let dur = durationSeconds, dur > 0 {
            tags.append(Self.formatDuration(dur))
        }
        return tags
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    /// Asynchronously loads a QuickLook thumbnail and category-specific metadata off the main thread.
    static func loadPreviewAndMetadata(for item: FileItem, scale: CGFloat = 2.0) async -> FileItem {
        var updated = item
        let url = item.url

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess { url.stopAccessingSecurityScopedResource() }
        }

        // 1. Thumbnail via QLThumbnailGenerator for any file type
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: 220, height: 220),
            scale: scale,
            representationTypes: .all
        )
        if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
            updated.thumbnail = rep.nsImage
        } else {
            updated.thumbnail = NSWorkspace.shared.icon(forFile: url.path)
        }

        // 2. Category-specific metadata
        switch item.category {
        case .image:
            if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
                updated.pixelWidth = props[kCGImagePropertyPixelWidth] as? Int
                updated.pixelHeight = props[kCGImagePropertyPixelHeight] as? Int
            }

        case .pdf:
            if let doc = PDFDocument(url: url) {
                updated.pageCount = doc.pageCount
            }

        case .audio, .video:
            let asset = AVURLAsset(url: url)
            if let cmDuration = try? await asset.load(.duration) {
                let secs = cmDuration.seconds
                if secs.isFinite && secs > 0 {
                    updated.durationSeconds = secs
                }
            }

        case .unsupported:
            break
        }

        return updated
    }
}
