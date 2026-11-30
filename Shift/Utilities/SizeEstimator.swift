// Utilities/SizeEstimator.swift
// Shift
// Formats file sizes and reads actual output file sizes from disk.

import Foundation

nonisolated enum SizeEstimator {

    static func formattedSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func actualFileSize(at url: URL) -> Int64? {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
            return nil
        }
        if isDir.boolValue {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.fileSizeKey],
                options: [.skipsHiddenFiles]
            ) else {
                return nil
            }
            let total = files.reduce(Int64(0)) { sum, fileURL in
                let size = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return sum + Int64(size)
            }
            return total
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let sizeNumber = attrs[.size] as? NSNumber else {
            return nil
        }
        return sizeNumber.int64Value
    }

    static func comparisonText(originalBytes: Int64, estimatedBytes: Int64) -> String {
        let origStr = formattedSize(originalBytes)
        let estStr = formattedSize(estimatedBytes)
        if originalBytes > 0 && estimatedBytes < originalBytes {
            let pct = Int(round(Double(originalBytes - estimatedBytes) / Double(originalBytes) * 100.0))
            return "Original: \(origStr) → Estimated: \(estStr) (about \(pct)% smaller)"
        }
        return "Original: \(origStr) → Estimated: \(estStr)"
    }
}
