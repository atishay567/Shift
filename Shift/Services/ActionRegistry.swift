// Services/ActionRegistry.swift
// Shift
// Central registry that maps a UTType to its available actions and converter.

import Foundation
import UniformTypeIdentifiers

@MainActor
final class ActionRegistry {

    // MARK: - Singleton
    static let shared = ActionRegistry()

    // MARK: - Converters
    private let imageConverter = ImageConverter()
    private let audioConverter = AudioConverter()
    private let pdfConverter   = PDFConverter()
    private let videoConverter = VideoConverter()

    private init() {}

    // MARK: - Public API

    /// Returns all available actions for a given UTType.
    func actions(for utType: UTType) -> [ConversionAction] {
        let category = FileCategory.classify(utType)
        return ConversionAction.actions(for: category)
    }

    /// Returns the converter that handles a given category.
    func converter(for category: FileCategory) -> Converter? {
        switch category {
        case .image:       return imageConverter
        case .audio:       return audioConverter
        case .pdf:         return pdfConverter
        case .video:       return videoConverter
        case .unsupported: return nil
        }
    }

    /// Returns the PDFConverter directly (for merge operation).
    var pdfConverterInstance: PDFConverter { pdfConverter }
}
