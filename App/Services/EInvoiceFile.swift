import CryptoKit
import Foundation
import PDFKit
import PayDayCore

/// An e-invoice file someone sent, opened: the invoices inside it and the file as it arrived.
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
        /// A signature that travels apart from the file it signs, so there is nothing to read in it.
        case signatureOnly
        /// A file only the person it was encrypted for can open.
        case encrypted
    }

    let envelope: FileEnvelope
    /// Every invoice in the file. Only Italy's format sends more than one.
    let invoices: [ReceivedInvoice]
    /// Which of `invoices` this is about.
    let position: Int
    /// The accounts a person reads on the pages of the PDF. Empty for an XML file, and for pages that are pictures.
    let accountsOnPages: [String]

    var name: String { envelope.name }
    var data: Data { envelope.data }
    var isPDF: Bool { envelope.isPDF }
    var invoice: ReceivedInvoice { invoices[position] }

    init(data: Data, name: String) throws(Failure) {
        try self.init(FileEnvelope(data: data, name: name))
    }

    init(_ envelope: FileEnvelope) throws(Failure) {
        if envelope.isPDF {
            guard let document = PDFDocument(data: envelope.content) else { throw .unreadable }
            guard !document.isLocked, let pages = document.documentRef else { throw .lockedPDF }
            let invoice = try Self.invoice(attachedTo: pages)
            self.init(envelope: envelope, invoices: [invoice], position: 0, accountsOnPages: Self.accounts(on: document, of: invoice))
        } else {
            let invoices: [ReceivedInvoice]
            do { invoices = try EInvoiceReader.readAll(envelope.content) } catch { throw Failure(error) }
            self.init(envelope: envelope, invoices: invoices, position: 0, accountsOnPages: [])
        }
    }

    private init(envelope: FileEnvelope, invoices: [ReceivedInvoice], position: Int, accountsOnPages: [String]) {
        self.envelope = envelope
        self.invoices = invoices
        self.position = position
        self.accountsOnPages = accountsOnPages
    }

    /// The same file, about another of its invoices.
    func at(_ position: Int) -> EInvoiceFile {
        EInvoiceFile(
            envelope: envelope, invoices: invoices, position: min(max(0, position), invoices.count - 1), accountsOnPages: accountsOnPages)
    }

    /// What identifies this exact file, so opening it twice keeps it once.
    var fileDigest: String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// ``fileDigest``, and which of the file's invoices it is after the first.
    var digest: String {
        position == 0 ? fileDigest : "\(fileDigest)#\(position)"
    }

    /// What the invoice contradicts within itself, between its data and its pages, and between the file and its signature.
    var findings: [ReceivedInvoiceFinding] {
        let ownFindings = (envelope.isAltered ? [.changedAfterSigning] : []) + invoice.findings
        guard let account = invoice.transfer?.iban, let onPage = accountsOnPages.first, !accountsOnPages.contains(account)
        else { return ownFindings }
        return ownFindings + [.otherIBANOnPage(onPage)]
    }

    /// The page of the country's tax office that says whether it has this invoice, where there is one.
    var officialCheck: URL? {
        invoice.officialCheck(digest: SHA256.hash(data: envelope.content))
    }

    /// The account the invoice data names, when the pages show it too, before any other they show.
    private static func accounts(on document: PDFDocument, of invoice: ReceivedInvoice) -> [String] {
        let text = document.string ?? ""
        let found = IBAN.found(in: text)
        guard let account = invoice.transfer?.iban, !found.contains(account), IBAN.isWritten(account, in: text) else { return found }
        return [account] + found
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
