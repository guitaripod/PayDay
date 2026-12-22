import Foundation
import UniformTypeIdentifiers
import MidgarCore

/// The one file being previewed or shared right now. Each write clears the one before, so nothing piles up between the
/// system's own cleanings of the temporary folder.
enum TemporaryFile {
    private static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("received", isDirectory: true)

    static func write(_ data: Data, named name: String, mimeType: String) -> URL? {
        let url = folder.appendingPathComponent(fileName(name, mimeType: mimeType))
        do {
            try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url)
            return url
        } catch {
            MidgarLog.error("temporary file write failed: \(error)", category: .einvoice)
            return nil
        }
    }

    /// The sender's own name for the file, made safe to use as one: no folders, no control characters, and an ending
    /// that lets the system show it.
    static func fileName(_ name: String, mimeType: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        let safe = String(name.unicodeScalars.map { forbidden.contains($0) ? "-" : Character($0) }.suffix(120))
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let base = safe.isEmpty ? "file" : safe
        guard (base as NSString).pathExtension.isEmpty, let ending = UTType(mimeType: mimeType)?.preferredFilenameExtension
        else { return base }
        return "\(base).\(ending)"
    }
}
