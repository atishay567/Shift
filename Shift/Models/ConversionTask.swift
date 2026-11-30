// Models/ConversionTask.swift
// Shift
// Tracks the runtime state of a single conversion job.

import Foundation
import Combine

// MARK: - Task State
enum ConversionState: Equatable {
    case idle
    case converting(progress: Double?)   // nil = indeterminate, 0.0–1.0 = determinate
    case success(outputURL: URL)
    case failed(message: String)

    static func == (lhs: ConversionState, rhs: ConversionState) -> Bool {
        switch (lhs, rhs) {
        case (.idle, .idle):                         return true
        case (.converting(let a), .converting(let b)): return a == b
        case (.success(let a), .success(let b)):     return a == b
        case (.failed(let a), .failed(let b)):       return a == b
        default: return false
        }
    }
}

// MARK: - ConversionTask
@MainActor
final class ConversionTask: ObservableObject, Identifiable {
    let id: UUID
    let fileItem: FileItem
    let action: ConversionAction
    var options: ActionOptions

    @Published var state: ConversionState = .idle
    @Published var outputFileSizeBytes: Int64? = nil

    init(fileItem: FileItem, action: ConversionAction, options: ActionOptions) {
        self.id       = UUID()
        self.fileItem = fileItem
        self.action   = action
        self.options  = options
    }
}
