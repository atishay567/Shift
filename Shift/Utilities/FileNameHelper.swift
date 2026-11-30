// Utilities/FileNameHelper.swift
// Shift
// Generates unique output file URLs and manages the sandbox-safe output folder bookmark.

import Foundation
import AppKit
import Combine
import os

private let folderLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.shift.app", category: "OutputFolder")

// MARK: - OutputFolderManager
@MainActor
final class OutputFolderManager: ObservableObject {
    static let shared = OutputFolderManager()

    private static let bookmarkKey = "outputFolderBookmark"

    @Published private(set) var savedFolderName: String?
    @Published private(set) var savedFolderPath: String?

    private init() {
        refreshDisplayMetadata()
    }

    /// Resolves the saved security-scoped bookmark, or returns nil if missing or stale.
    func resolveSavedFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: Self.bookmarkKey) else {
            folderLogger.info("No saved output folder bookmark found.")
            return nil
        }

        do {
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )

            if isStale {
                folderLogger.warning("Saved output folder bookmark is stale for \(url.path, privacy: .public). Clearing bookmark.")
                clearSavedFolder()
                return nil
            }

            savedFolderName = url.lastPathComponent
            savedFolderPath = url.path
            return url
        } catch {
            folderLogger.error("Failed to resolve output folder bookmark: \(error.localizedDescription, privacy: .public)")
            clearSavedFolder()
            return nil
        }
    }

    /// Returns a valid saved output folder URL, or prompts the user with NSOpenPanel if none is saved/valid.
    func getOrPromptOutputFolder() -> URL? {
        if let existing = resolveSavedFolder() {
            return existing
        }
        return promptForOutputFolder()
    }

    /// Prompts the user to pick an output folder and stores a security-scoped bookmark in UserDefaults.
    @discardableResult
    func promptForOutputFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Output Folder"
        panel.message = "Choose a folder where Shift will save converted files"
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first

        guard panel.runModal() == .OK, let url = panel.url else {
            folderLogger.info("User cancelled output folder selection.")
            return nil
        }

        do {
            let bookmarkData = try url.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmarkData, forKey: Self.bookmarkKey)
            savedFolderName = url.lastPathComponent
            savedFolderPath = url.path
            folderLogger.info("Saved security-scoped bookmark for output folder: \(url.path, privacy: .public)")
            return url
        } catch {
            folderLogger.error("Failed to create security-scoped bookmark for \(url.path, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func clearSavedFolder() {
        UserDefaults.standard.removeObject(forKey: Self.bookmarkKey)
        savedFolderName = nil
        savedFolderPath = nil
    }

    private func refreshDisplayMetadata() {
        _ = resolveSavedFolder()
    }
}

// MARK: - FileNameHelper
enum FileNameHelper {

    /// Returns a URL that does not yet exist, by appending a numeric suffix.
    static func uniqueURL(directory: URL, baseName: String, ext: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension(ext)
        var counter   = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = directory
                .appendingPathComponent("\(baseName) \(counter)")
                .appendingPathExtension(ext)
            counter += 1
        }
        return candidate
    }

    /// Returns an existing URL if found, nil otherwise (used for single-page PDF export).
    static func existingURL(directory: URL, baseName: String, ext: String) -> URL? {
        let url = directory.appendingPathComponent(baseName).appendingPathExtension(ext)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
