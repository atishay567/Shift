// Services/ConverterProtocol.swift
// Shift
// Core Converter protocol that all format converters must conform to.

import Foundation
import Combine
import UniformTypeIdentifiers

// MARK: - Converter Protocol
protocol Converter: Sendable {
    /// UTTypes this converter can read.
    var supportedInputTypes: [UTType] { get }

    /// Actions this converter can perform.
    var availableActions: [ConversionAction] { get }

    /// Perform the conversion. Must NOT run on MainActor.
    /// - Parameters:
    ///   - input: Source file URL.
    ///   - action: The action to perform.
    ///   - options: Typed options bundle.
    ///   - outputDirectory: Where to write the result.
    ///   - progress: Closure called 0.0 → 1.0 on background thread.
    /// - Returns: URL of the output file.
    func convert(
        input: URL,
        action: ConversionAction,
        options: ActionOptions,
        outputDirectory: URL,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> URL
}

// MARK: - Converter Errors
enum ConverterError: LocalizedError {
    case unsupportedAction
    case unsupportedInputType
    case readFailure(String)
    case writeFailure(String)
    case encodingFailure(String)
    case exportFailed(String)
    case fileNotFound

    var errorDescription: String? {
        switch self {
        case .unsupportedAction:        return "This action is not supported for the given file."
        case .unsupportedInputType:     return "The file type is not supported."
        case .readFailure(let m):       return "Could not read file: \(m)"
        case .writeFailure(let m):      return "Could not write output: \(m)"
        case .encodingFailure(let m):   return "Encoding failed: \(m)"
        case .exportFailed(let m):      return "Export failed: \(m)"
        case .fileNotFound:             return "The file could not be found."
        }
    }
}
