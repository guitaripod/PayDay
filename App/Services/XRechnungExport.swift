import Foundation
import MidgarCore
import PayDayCore

/// The XRechnung file for a document: the German CIUS as plain CII XML, which German public buyers require and many
/// businesses' accounting reads by itself. Built only when the document passes every XRechnung rule, so a file that
/// leaves the app is one KoSIT accepts.
enum XRechnungExport {
    enum Outcome: Equatable {
        case file(name: String, data: Data)
        case blocked([ValidationIssue])
    }

    /// Whether the document is offered as XRechnung: an invoice or credit note with a German seller or buyer.
    static func isOffered(for invoice: Invoice) -> Bool {
        invoice.type.isEInvoiceable
            && (invoice.seller.address.countryCode == "DE" || invoice.buyer.address.countryCode == "DE")
    }

    static func make(_ invoice: Invoice, baseName: String) -> Outcome {
        let issues = InvoiceValidator.validate(invoice, profile: .xrechnung).filter { $0.severity == .error }
        guard issues.isEmpty else { return .blocked(issues) }
        do {
            let xml = try CIIInvoiceWriter(profile: .xrechnung).xml(for: invoice)
            MidgarLog.info("built XRechnung for \(invoice.id)", category: .einvoice)
            return .file(name: "\(baseName)-xrechnung.xml", data: Data(xml.utf8))
        } catch EInvoiceError.validationFailed(let issues) {
            return .blocked(issues)
        } catch {
            MidgarLog.error("XRechnung writer failed: \(error)", category: .einvoice)
            return .blocked([])
        }
    }
}
