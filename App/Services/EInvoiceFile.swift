import CryptoKit
import Foundation
import PDFKit
import PayDayCore

/// An e-invoice file someone sent, opened: the invoice inside it and the file as it arrived. Everything happens on the
/// phone; no part of the file is sent anywhere.
struct EInvoiceFile: Sendable {
    enum Failure: Error, Equatable {
        /// A PDF without invoice data: an invoice to look at, but no e-invoice.
        case plainPDF
        case lockedPDF
        /// XML that holds something else.
        case notAnInvoice
        case unreadable
        case tooLarge
        /// The file could not be fetched from where it is stored.
        case inaccessible
    }

    static let largestFile = 25_000_000

    let name: String
    let data: Data
    let isPDF: Bool
    let invoice: ReceivedInvoice
    /// The accounts a person reads on the pages of the PDF. Empty for an XML file, and for pages that are pictures.
    let accountsOnPages: [String]

    init(data: Data, name: String) throws(Failure) {
        guard data.count <= Self.largestFile else { throw .tooLarge }
        self.name = name
        self.data = data
        isPDF = Self.startsLikePDF(data)
        if isPDF {
            guard let document = PDFDocument(data: data) else { throw .unreadable }
            guard !document.isLocked, let pages = document.documentRef else { throw .lockedPDF }
            invoice = try Self.invoice(attachedTo: pages)
            accountsOnPages = Self.accounts(on: document, of: invoice)
        } else {
            do { invoice = try EInvoiceReader.read(data) } catch { throw Failure(error) }
            accountsOnPages = []
        }
    }

    /// What identifies this exact file, so opening it twice keeps it once.
    var digest: String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// What the invoice contradicts within itself, and between its data and its pages.
    var findings: [ReceivedInvoiceFinding] {
        guard let account = invoice.transfer?.iban, let onPage = accountsOnPages.first, !accountsOnPages.contains(account)
        else { return invoice.findings }
        return invoice.findings + [.otherIBANOnPage(onPage)]
    }

    /// Reads a file another app or the Files app handed over, which may still have to come down from iCloud. The wait
    /// happens on a plain queue, because a blocked thread of Swift's own pool can stall every other task.
    static func open(_ url: URL) async -> Result<EInvoiceFile, Failure> {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: Result { () throws(Failure) in try read(url) })
            }
        }
    }

    private static func read(_ url: URL) throws(Failure) -> EInvoiceFile {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        var outcome = Result<Data, Failure>.failure(.inaccessible)
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &coordinationError) { readable in
            let size = (try? readable.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
            guard size <= largestFile else { return outcome = .failure(.tooLarge) }
            if let data = try? Data(contentsOf: readable) { outcome = .success(data) }
        }
        return try EInvoiceFile(data: outcome.get(), name: url.lastPathComponent)
    }

    /// The account the invoice data names, when the pages show it too, before any other they show.
    private static func accounts(on document: PDFDocument, of invoice: ReceivedInvoice) -> [String] {
        let text = document.string ?? ""
        let found = IBAN.found(in: text)
        guard let account = invoice.transfer?.iban, !found.contains(account), IBAN.isWritten(account, in: text) else { return found }
        return [account] + found
    }

    /// The PDF header may stand anywhere in the first kilobyte.
    private static func startsLikePDF(_ data: Data) -> Bool {
        data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
    }

    private static let invoiceNames = ["factur-x.xml", "xrechnung.xml", "zugferd-invoice.xml"]

    /// The invoice in a PDF's attachments, looked for under the names the standards give it before any other XML. The
    /// other attachments are kept beside the ones the invoice itself carries.
    private static func invoice(attachedTo document: CGPDFDocument) throws(Failure) -> ReceivedInvoice {
        let files = PDFAttachments.files(in: document)
        let data = files.filter { $0.name.lowercased().hasSuffix(".xml") }
            .sorted { rank($0.name) < rank($1.name) }
        for file in data {
            guard var invoice = try? EInvoiceReader.read(file.data, isEmbedded: true) else { continue }
            invoice.attachments += files.filter { $0.name != file.name }.map {
                ReceivedInvoice.Attachment(fileName: $0.name, data: $0.data)
            }
            return invoice
        }
        throw .plainPDF
    }

    private static func rank(_ name: String) -> Int {
        invoiceNames.firstIndex(of: name.lowercased()) ?? invoiceNames.count
    }
}

private extension EInvoiceFile.Failure {
    init(_ failure: EInvoiceReader.Failure) {
        switch failure {
        case .unreadable: self = .unreadable
        case .notAnInvoice: self = .notAnInvoice
        case .tooLarge: self = .tooLarge
        }
    }
}
