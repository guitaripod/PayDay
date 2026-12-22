import Foundation
import PayDayCore

/// What a file turned out to be: an invoice, or something else worth reading.
enum OpenedFile: Sendable {
    case invoice(EInvoiceFile)
    case document(OpenedDocument)

    /// Reads a file another app or the Files app handed over, which may still have to come down from iCloud. The wait
    /// happens on a plain queue, because a blocked thread of Swift's own pool can stall every other task.
    static func open(_ url: URL) async -> Result<OpenedFile, EInvoiceFile.Failure> {
        await offTheMainThread { () throws(EInvoiceFile.Failure) in
            let data = try contents(of: url)
            discardHandedCopy(at: url)
            return try open(data, name: url.lastPathComponent)
        }
    }

    /// ``enclosed(_:name:)`` without keeping the screen waiting.
    static func openEnclosed(_ data: Data, name: String) async -> Result<OpenedFile, EInvoiceFile.Failure> {
        await offTheMainThread { () throws(EInvoiceFile.Failure) in try enclosed(data, name: name) }
    }

    /// Reads a file that came inside another one. A picture or an office document counts too: the system can show it.
    static func enclosed(_ data: Data, name: String) throws(EInvoiceFile.Failure) -> OpenedFile {
        let failure: EInvoiceFile.Failure
        do { return try open(data, name: name) } catch { failure = error }
        guard failure == .unreadable else { throw failure }
        return .document(OpenedDocument(envelope: try FileEnvelope(data: data, name: name), content: .other, reason: nil))
    }

    private static func offTheMainThread(
        _ read: @escaping @Sendable () throws(EInvoiceFile.Failure) -> OpenedFile
    ) async -> Result<OpenedFile, EInvoiceFile.Failure> {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Result { () throws(EInvoiceFile.Failure) in try read() })
            }
        }
    }

    /// A file that is no invoice still opens when a person can read it: a contract with its signature, a PDF, an e-mail,
    /// or the answer of a tax office in XML. Only what holds nothing to show is refused.
    static func open(_ data: Data, name: String) throws(EInvoiceFile.Failure) -> OpenedFile {
        let envelope = try FileEnvelope(data: data, name: name)
        let failure: EInvoiceFile.Failure
        do { return .invoice(try EInvoiceFile(envelope)) } catch { failure = error }
        switch failure {
        case .plainPDF, .lockedPDF:
            return .document(OpenedDocument(envelope: envelope, content: .pdf, reason: failure))
        case .notAnInvoice:
            guard let tree = try? XMLTree.read(envelope.content) else { throw failure }
            return .document(OpenedDocument(envelope: envelope, content: .xml(tree), reason: failure))
        case .unreadable where !envelope.isPDF && !envelope.content.isEmpty:
            if let message = MailMessage.read(envelope.content) {
                return .document(OpenedDocument(envelope: envelope, content: .message(message), reason: nil))
            }
            guard envelope.isWrapped else { throw failure }
            return .document(OpenedDocument(envelope: envelope, content: .other, reason: nil))
        default:
            throw failure
        }
    }

    /// Deletes the copy the system puts into this app's own inbox when another app hands a file over. It has been read by
    /// now, and nobody expects their contract or their e-mail to stay behind. A file anywhere else is the person's own.
    private static func discardHandedCopy(at url: URL) {
        let folder = url.deletingLastPathComponent().resolvingSymlinksInPath()
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).resolvingSymlinksInPath()
        guard folder.path.hasPrefix(home.path + "/"), folder.lastPathComponent.hasSuffix("Inbox") else { return }
        try? FileManager.default.removeItem(at: url)
    }

    private static func contents(of url: URL) throws(EInvoiceFile.Failure) -> Data {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        var outcome = Result<Data, EInvoiceFile.Failure>.failure(.inaccessible)
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readable in
            let size = (try? readable.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= FileEnvelope.largestFile else { return outcome = .failure(.tooLarge) }
            if let data = try? Data(contentsOf: readable) { outcome = .success(data) }
        }
        return try outcome.get()
    }
}

/// A file that is no invoice, shown for what it is.
struct OpenedDocument: Sendable {
    enum Content: Sendable {
        case pdf
        case xml(XMLTree)
        case message(MailMessage)
        /// A picture, a text, an office document: the system's own preview knows what to do with it.
        case other
    }

    let envelope: FileEnvelope
    let content: Content
    /// Why it is not laid out as an invoice.
    let reason: EInvoiceFile.Failure?
}
