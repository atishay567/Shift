// Services/PDFConverter.swift
// Shift
// PDF → images, merge, and compress via PDFKit + ImageIO.

import Foundation
import PDFKit
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics
import AppKit

final class PDFConverter: Converter {

    // MARK: - Protocol
    var supportedInputTypes: [UTType] { [.pdf] }

    var availableActions: [ConversionAction] {
        ConversionAction.actions(for: .pdf)
    }

    // MARK: - Convert
    func convert(
        input: URL,
        action: ConversionAction,
        options: ActionOptions,
        outputDirectory: URL,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> URL {
        switch options {
        case .pdfToImages(let format, let dpi):
            return try await exportPagesToImages(
                input: input,
                format: format,
                dpi: dpi,
                outputDirectory: outputDirectory,
                progress: progress
            )
        case .pdfMerge:
            throw ConverterError.unsupportedAction  // merge handled at ViewModel level
        case .pdfCompress(let quality):
            return try compressPDF(
                input: input,
                quality: quality,
                outputDirectory: outputDirectory,
                progress: progress
            )
        case .pdfCompressCustom(let scale, let jpegQuality):
            return try compressPDFCustom(
                input: input,
                scale: scale,
                jpegQuality: jpegQuality,
                outputDirectory: outputDirectory,
                progress: progress
            )
        default:
            throw ConverterError.unsupportedAction
        }
    }

    // MARK: - Merge (called directly by ViewModel with multiple inputs)
    func mergePDFs(inputs: [URL], outputDirectory: URL, progress: @escaping (Double) -> Void) throws -> URL {
        let mergedDoc = PDFDocument()
        var pageIndex = 0

        let totalPages = inputs.compactMap { PDFDocument(url: $0)?.pageCount }.reduce(0, +)

        for fileURL in inputs {
            guard let doc = PDFDocument(url: fileURL) else {
                throw ConverterError.readFailure("Cannot open PDF: \(fileURL.lastPathComponent)")
            }
            for i in 0 ..< doc.pageCount {
                if let page = doc.page(at: i) {
                    mergedDoc.insert(page, at: mergedDoc.pageCount)
                }
                pageIndex += 1
                progress(Double(pageIndex) / Double(max(1, totalPages)))
            }
        }

        let destURL = FileNameHelper.uniqueURL(
            directory: outputDirectory,
            baseName: "merged",
            ext: "pdf"
        )
        guard mergedDoc.write(to: destURL) else {
            throw ConverterError.writeFailure("Could not write merged PDF.")
        }
        progress(1.0)
        return destURL
    }

    // MARK: - Private

    private func exportPagesToImages(
        input: URL,
        format: ImageFormat,
        dpi: Int,
        outputDirectory: URL,
        progress: @escaping (Double) -> Void
    ) async throws -> URL {
        guard let doc = PDFDocument(url: input) else {
            throw ConverterError.readFailure("Cannot open PDF.")
        }

        let pageCount = doc.pageCount
        guard pageCount > 0 else {
            throw ConverterError.readFailure("PDF has no pages.")
        }

        // For single-page output we place it at top-level;
        // for multi-page create a subfolder.
        let baseName = input.deletingPathExtension().lastPathComponent
        let folderURL: URL
        if pageCount == 1 {
            folderURL = outputDirectory
        } else {
            folderURL = outputDirectory.appendingPathComponent(baseName + "-pages", isDirectory: true)
            try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }

        let scale = Double(dpi) / 72.0

        for i in 0 ..< pageCount {
            guard let page = doc.page(at: i) else { continue }
            let rect  = page.bounds(for: .mediaBox)
            let size  = CGSize(width: rect.width * scale, height: rect.height * scale)

            guard let img = renderPage(page, size: size) else {
                throw ConverterError.encodingFailure("Failed to render page \(i + 1).")
            }

            let fileName = pageCount == 1 ? (baseName + "-page1") : "page-\(String(format: "%03d", i + 1))"
            let destURL  = FileNameHelper.uniqueURL(directory: folderURL, baseName: fileName, ext: format.ext)
            try writeImage(img, to: destURL, format: format)

            progress(Double(i + 1) / Double(pageCount))
        }

        progress(1.0)
        // Return folder for multi-page, or the single file for single-page
        if pageCount == 1 {
            let fileName = baseName + "-page1"
            return FileNameHelper.existingURL(directory: folderURL, baseName: fileName, ext: format.ext)
                ?? folderURL
        }
        return folderURL
    }

    private func renderPage(_ page: PDFPage, size: CGSize) -> CGImage? {
        Self.renderPDFPage(page, size: size)
    }

    nonisolated static func renderPDFPage(_ page: PDFPage, size: CGSize) -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: Int(size.width), height: Int(size.height),
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        // White background
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))

        let rect = page.bounds(for: .mediaBox)
        let scaleX = size.width  / rect.width
        let scaleY = size.height / rect.height
        ctx.scaleBy(x: scaleX, y: scaleY)
        ctx.translateBy(x: -rect.minX, y: -rect.minY)

        NSGraphicsContext.saveGraphicsState()
        let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.current = nsCtx
        page.draw(with: .mediaBox, to: ctx)
        NSGraphicsContext.restoreGraphicsState()

        return ctx.makeImage()
    }

    private func writeImage(_ image: CGImage, to url: URL, format: ImageFormat) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, format.uti as CFString, 1, nil) else {
            throw ConverterError.writeFailure("Cannot create image destination for \(url.lastPathComponent).")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw ConverterError.writeFailure("CGImageDestinationFinalize failed.")
        }
    }

    private func compressPDF(
        input: URL,
        quality: PDFQuality,
        outputDirectory: URL,
        progress: @escaping (Double) -> Void
    ) throws -> URL {
        guard let doc = PDFDocument(url: input) else {
            throw ConverterError.readFailure("Cannot open PDF.")
        }
        progress(0.2)

        let baseName = input.deletingPathExtension().lastPathComponent
        let destURL  = FileNameHelper.uniqueURL(
            directory: outputDirectory,
            baseName: baseName + AppSettings.resizedSuffix,
            ext: "pdf"
        )

        // (a) Try PDFKit's built-in image optimization options first.
        var writeOptions: [PDFDocumentWriteOption: Any] = [
            .saveImagesAsJPEGOption: true
        ]
        if quality == .screen || quality == .ebook {
            writeOptions[.optimizeImagesForScreenOption] = true
        }

        if doc.write(to: destURL, withOptions: writeOptions) {
            progress(1.0)
            return destURL
        }

        let (scale, jpegQuality): (CGFloat, Double) = {
            switch quality {
            case .screen: return (1.0, 0.45)
            case .ebook:  return (1.5, 0.65)
            case .print:  return (2.0, 0.85)
            }
        }()

        let data = try Self.encodeCompressedPDFData(
            doc: doc,
            scale: scale,
            jpegQuality: jpegQuality,
            progress: progress
        )
        try data.write(to: destURL, options: .atomic)
        progress(1.0)
        return destURL
    }

    private func compressPDFCustom(
        input: URL,
        scale: Double,
        jpegQuality: Double,
        outputDirectory: URL,
        progress: @escaping (Double) -> Void
    ) throws -> URL {
        guard let doc = PDFDocument(url: input) else {
            throw ConverterError.readFailure("Cannot open PDF.")
        }
        progress(0.1)

        let baseName = input.deletingPathExtension().lastPathComponent
        let destURL  = FileNameHelper.uniqueURL(
            directory: outputDirectory,
            baseName: baseName + AppSettings.resizedSuffix,
            ext: "pdf"
        )

        let data = try Self.encodeCompressedPDFData(
            doc: doc,
            scale: CGFloat(scale),
            jpegQuality: jpegQuality,
            progress: progress
        )
        try data.write(to: destURL, options: .atomic)
        progress(1.0)
        return destURL
    }

    /// Shared PDF compression encoder (used by both TargetSizeHelper and real conversion).
    nonisolated static func encodeCompressedPDFData(
        doc: PDFDocument,
        scale: CGFloat,
        jpegQuality: Double,
        progress: ((Double) -> Void)? = nil
    ) throws -> Data {
        let pageCount = doc.pageCount
        guard pageCount > 0 else {
            throw ConverterError.readFailure("PDF has no pages.")
        }

        let mutableData = NSMutableData()
        guard let consumer = CGDataConsumer(data: mutableData),
              let pdfContext = CGContext(consumer: consumer, mediaBox: nil, nil) else {
            throw ConverterError.writeFailure("Could not create compressed PDF context.")
        }

        for i in 0 ..< pageCount {
            guard let page = doc.page(at: i) else { continue }
            let mediaBox = page.bounds(for: .mediaBox)
            let renderSize = CGSize(width: max(1, mediaBox.width * scale), height: max(1, mediaBox.height * scale))

            guard let rendered = renderPDFPage(page, size: renderSize),
                  let jpegImage = jpegCompressedImage(rendered, quality: jpegQuality) else {
                pdfContext.closePDF()
                throw ConverterError.encodingFailure("Failed to compress page \(i + 1).")
            }

            pdfContext.beginPDFPage([kCGPDFContextMediaBox as String: NSValue(rect: mediaBox)] as CFDictionary)
            pdfContext.draw(jpegImage, in: CGRect(origin: .zero, size: mediaBox.size))
            pdfContext.endPDFPage()

            progress?(0.15 + 0.8 * (Double(i + 1) / Double(pageCount)))
        }

        pdfContext.closePDF()
        return mutableData as Data
    }

    private nonisolated static func jpegCompressedImage(_ image: CGImage, quality: Double) -> CGImage? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(dest, image, props as CFDictionary)
        guard CGImageDestinationFinalize(dest),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
