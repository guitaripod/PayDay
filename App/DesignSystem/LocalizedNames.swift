import Foundation
import PayDayCore

/// Localized presentation names for `PayDayCore`'s domain enums. The Kit stays
/// English-only so it keeps compiling and testing on Linux; every one of its
/// names that a person reads is resolved here, at the app seam. Keys are
/// symbolic because the plain English words collide with unrelated keys that
/// already carry a different sense (the "Invoice" swipe action is a verb, the
/// "Draft" AI action is a verb, the "Overdue" dashboard tile is a plural).
enum Localized {
    static func name(_ type: DocumentType) -> String {
        switch type {
        case .invoice: return String(localized: "documentType.invoice", comment: "Document kind: a sales invoice")
        case .estimate: return String(localized: "documentType.estimate", comment: "Document kind: a quote / estimate")
        case .creditNote: return String(localized: "documentType.creditNote", comment: "Document kind: an EN 16931 credit note")
        case .receipt: return String(localized: "documentType.receipt", defaultValue: "Receipt", comment: "Document kind: confirms a payment that was made")
        }
    }

    /// The heading over a list of such documents.
    static func plural(_ type: DocumentType) -> String {
        switch type {
        case .invoice, .creditNote: return String(localized: "Invoices")
        case .estimate: return String(localized: "Estimates")
        case .receipt: return String(localized: "Receipts", comment: "Heading over the receipts a business wrote for its clients")
        }
    }

    /// The button that starts one.
    static func newTitle(_ type: DocumentType) -> String {
        switch type {
        case .invoice, .creditNote: return String(localized: "New Invoice")
        case .estimate: return String(localized: "New Estimate")
        case .receipt: return String(localized: "New Receipt")
        }
    }

    static func symbol(_ type: DocumentType) -> String {
        switch type {
        case .invoice, .creditNote: return "doc.text"
        case .estimate: return "doc.plaintext"
        case .receipt: return "checkmark.rectangle.portrait"
        }
    }

    /// How the document heads the business that writes it.
    static var sellerTitle: String {
        String(localized: "page.seller", defaultValue: "From", comment: "Heading on an estimate, an invoice or a receipt above the business that writes it")
    }

    /// How the document heads the person it is for.
    static func buyerTitle(_ type: DocumentType) -> String {
        switch type {
        case .invoice, .creditNote: return String(localized: "Bill to", comment: "Invoice section header for the buyer party")
        case .estimate: return String(localized: "page.client", defaultValue: "Client", comment: "Heading on an estimate above the name of the client it is for")
        case .receipt: return String(localized: "Received from", comment: "Heading on a receipt above the person who paid")
        }
    }

    /// What the row is called that says what the document is about.
    static func subjectTitle(_ type: DocumentType) -> String {
        type == .receipt
            ? String(localized: "Paid for", comment: "Row label on a receipt, above Paid by: what the money was for, e.g. Bathroom renovation")
            : String(localized: "Subject", comment: "Row label: what a quote or an invoice is about, e.g. Bathroom renovation")
    }

    /// What the document's second date means.
    static func dueTitle(_ type: DocumentType) -> String {
        type == .estimate
            ? String(localized: "Valid until", comment: "Caption on a quote: the last day the client can accept it")
            : String(localized: "Due", comment: "Row label for the payment due date")
    }

    /// What the document's sum means.
    static func totalTitle(_ type: DocumentType) -> String {
        switch type {
        case .invoice, .creditNote: return String(localized: "Total due", comment: "Invoice PDF total: amount due for payment, EN 16931 BT-115")
        case .estimate: return String(localized: "Total", comment: "The sum of a quote")
        case .receipt: return String(localized: "Amount received", comment: "The sum a receipt confirms")
        }
    }

    static func name(_ method: PaymentMeans.Method) -> String {
        switch method {
        case .creditTransfer: return String(localized: "Bank transfer", comment: "How a receipt was paid")
        case .card: return String(localized: "Card", comment: "How a receipt was paid: by credit or debit card")
        case .directDebit: return String(localized: "Direct debit", comment: "How a receipt was paid")
        case .cash: return String(localized: "Cash", comment: "How a receipt was paid")
        case .pix: return "Pix"
        case .other: return String(localized: "Not stated", comment: "Shown instead of how a receipt was paid while nothing is chosen")
        }
    }

    /// Where a document stands, as its pill says it. In many languages the words follow the gender of the document, so a
    /// quote that was sent has a word of its own; a receipt says how the money came.
    static func state(of document: Invoice) -> String {
        switch (document.type, document.status) {
        case (.estimate, .sent): return String(localized: "documentStatus.sent.quote", defaultValue: "Sent", comment: "Quote status pill: delivered to the client")
        case (.receipt, .paid) where document.paymentMeans.method == .other:
            return String(localized: "documentStatus.paid.receipt", defaultValue: "Received", comment: "Receipt status pill: the money has arrived")
        case (.receipt, .paid): return name(document.paymentMeans.method)
        default: return name(document.status)
        }
    }

    static func name(_ status: DocumentStatus) -> String {
        switch status {
        case .draft: return String(localized: "documentStatus.draft", comment: "Document status pill: not issued yet")
        case .sent: return String(localized: "documentStatus.sent", comment: "Document status pill: delivered to the client")
        case .viewed: return String(localized: "documentStatus.viewed", comment: "Document status pill: opened by the client")
        case .partiallyPaid: return String(localized: "documentStatus.partiallyPaid", comment: "Document status pill: part of the amount is settled")
        case .paid: return String(localized: "documentStatus.paid", comment: "Document status pill: settled in full")
        case .overdue: return String(localized: "documentStatus.overdue", comment: "Document status pill: past the due date")
        case .void: return String(localized: "documentStatus.void", comment: "Document status pill: cancelled, no longer payable")
        case .accepted: return String(localized: "documentStatus.accepted", comment: "Estimate status pill: the client accepted the quote")
        case .declined: return String(localized: "documentStatus.declined", comment: "Estimate status pill: the client rejected the quote")
        }
    }

    static func name(_ category: VATCategory) -> String {
        switch category {
        case .standard: return String(localized: "vatCategory.standard", comment: "EN 16931 VAT category S: the standard national rate")
        case .zeroRated: return String(localized: "vatCategory.zeroRated", comment: "EN 16931 VAT category Z: zero rated goods")
        case .exempt: return String(localized: "vatCategory.exempt", comment: "EN 16931 VAT category E: exempt from VAT")
        case .reverseCharge: return String(localized: "vatCategory.reverseCharge", comment: "EN 16931 VAT category AE: the buyer accounts for the VAT")
        case .intraCommunity: return String(localized: "vatCategory.intraCommunity", comment: "EN 16931 VAT category K: intra-Community supply")
        case .export: return String(localized: "vatCategory.export", comment: "EN 16931 VAT category G: export outside the EU")
        case .outsideScope: return String(localized: "vatCategory.outsideScope", comment: "EN 16931 VAT category O: outside the scope of VAT")
        }
    }

    /// A validation issue's message in the interface language. Rules whose wording carries amounts (the summation
    /// and VAT breakdown checks) keep the Kit's English message.
    static func message(_ issue: ValidationIssue) -> String {
        switch issue.rule {
        case "BR-02": return String(localized: "validation.BR-02", defaultValue: "An invoice must have an invoice number (BT-1).", comment: "EN 16931 validation message for rule BR-02; keep the BT/BG numbers")
        case "BR-06": return String(localized: "validation.BR-06", defaultValue: "An invoice must have the seller name (BT-27).", comment: "EN 16931 validation message for rule BR-06; keep the BT/BG numbers")
        case "BR-CO-26": return String(localized: "validation.BR-CO-26.taxNumber", defaultValue: "The seller must be identifiable by a VAT identifier (BT-31), a legal registration (BT-30) or a tax number (BT-32).", comment: "EN 16931 validation message for rule BR-CO-26; keep the BT/BG numbers")
        case "BR-07": return String(localized: "validation.BR-07", defaultValue: "An invoice must have the buyer name (BT-44).", comment: "EN 16931 validation message for rule BR-07; keep the BT/BG numbers")
        case "BR-09": return String(localized: "validation.BR-09", defaultValue: "The seller address must contain a country code (BT-40).", comment: "EN 16931 validation message for rule BR-09; keep the BT/BG numbers")
        case "BR-11": return String(localized: "validation.BR-11", defaultValue: "The buyer address must contain a country code (BT-55).", comment: "EN 16931 validation message for rule BR-11; keep the BT/BG numbers")
        case "BR-16": return String(localized: "validation.BR-16", defaultValue: "An invoice must have at least one invoice line (BG-25).", comment: "EN 16931 validation message for rule BR-16; keep the BT/BG numbers")
        case "BR-05": return String(localized: "validation.BR-05", defaultValue: "The invoice must have a valid 3-letter currency code (BT-5).", comment: "EN 16931 validation message for rule BR-05; keep the BT/BG numbers")
        case "BR-CO-25": return String(localized: "validation.BR-CO-25", defaultValue: "The payment due date (BT-9) is before the issue date (BT-2).", comment: "EN 16931 validation message for rule BR-CO-25; keep the BT/BG numbers")
        case "BR-S-02": return String(localized: "validation.BR-S-02", defaultValue: "A standard-rated invoice requires the seller VAT identifier (BT-31) or tax number (BT-32).", comment: "EN 16931 validation message for rule BR-S-02; keep the BT/BG numbers")
        case "BR-O-02": return String(localized: "validation.BR-O-02", defaultValue: "An invoice with a line outside the scope of VAT must not carry a VAT identifier (BT-31, BT-48).", comment: "EN 16931 validation message for rule BR-O-02; keep the BT/BG numbers")
        case "BR-DE-1": return String(localized: "validation.BR-DE-1", defaultValue: "XRechnung needs payment instructions: add the IBAN the client pays into (BT-84).", comment: "XRechnung validation message for rule BR-DE-1; keep the BT/BG numbers")
        case "BR-DE-3": return String(localized: "validation.BR-DE-3", defaultValue: "XRechnung needs your city (BT-37).", comment: "XRechnung validation message for rule BR-DE-3; keep the BT/BG numbers")
        case "BR-DE-4": return String(localized: "validation.BR-DE-4", defaultValue: "XRechnung needs your postcode (BT-38).", comment: "XRechnung validation message for rule BR-DE-4; keep the BT/BG numbers")
        case "BR-DE-5": return String(localized: "validation.BR-DE-5", defaultValue: "XRechnung needs a contact person (BT-41).", comment: "XRechnung validation message for rule BR-DE-5; keep the BT/BG numbers")
        case "BR-DE-6": return String(localized: "validation.BR-DE-6", defaultValue: "XRechnung needs your phone number (BT-42).", comment: "XRechnung validation message for rule BR-DE-6; keep the BT/BG numbers")
        case "BR-DE-7": return String(localized: "validation.BR-DE-7", defaultValue: "XRechnung needs your email address (BT-43).", comment: "XRechnung validation message for rule BR-DE-7; keep the BT/BG numbers")
        case "BR-DE-8": return String(localized: "validation.BR-DE-8", defaultValue: "XRechnung needs the client's city (BT-52).", comment: "XRechnung validation message for rule BR-DE-8; keep the BT/BG numbers")
        case "BR-DE-9": return String(localized: "validation.BR-DE-9", defaultValue: "XRechnung needs the client's postcode (BT-53).", comment: "XRechnung validation message for rule BR-DE-9; keep the BT/BG numbers")
        case "BR-DE-15": return String(localized: "validation.BR-DE-15", defaultValue: "XRechnung needs the buyer reference (BT-10): the Leitweg-ID for a public buyer, otherwise the reference your client gave you.", comment: "XRechnung validation message for rule BR-DE-15; keep the BT/BG numbers")
        case "BR-DE-16": return String(localized: "validation.BR-DE-16", defaultValue: "XRechnung needs your VAT ID (BT-31) or tax number (BT-32).", comment: "XRechnung validation message for rule BR-DE-16; keep the BT/BG numbers")
        case "BR-DE-25-a": return String(localized: "validation.BR-DE-25-a", defaultValue: "XRechnung needs the SEPA mandate for a direct debit. Ask for a bank transfer instead.", comment: "XRechnung validation message for rule BR-DE-25-a; keep the BT/BG numbers")
        case "PEPPOL-EN16931-R010": return String(localized: "validation.R010.xrechnung", defaultValue: "XRechnung needs the client's email address as its electronic address (BT-49).", comment: "XRechnung validation message for rule PEPPOL-EN16931-R010; keep the BT/BG numbers")
        case "PEPPOL-EN16931-R020": return String(localized: "validation.R020.xrechnung", defaultValue: "XRechnung needs your email address as your electronic address (BT-34).", comment: "XRechnung validation message for rule PEPPOL-EN16931-R020; keep the BT/BG numbers")
        case "PEPPOL-EN16931-R061": return String(localized: "validation.R061.xrechnung", defaultValue: "XRechnung needs the mandate reference for a direct debit (BT-89).", comment: "XRechnung validation message for rule PEPPOL-EN16931-R061; keep the BT/BG numbers")
        default: return issue.message
        }
    }

    /// A unit of measure as a person reads it on an invoice line; the UN/ECE code stays on the wire.
    static func name(_ unit: UnitCode) -> String {
        switch unit {
        case .piece: return String(localized: "unit.piece", defaultValue: "piece", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 piece")
        case .set: return String(localized: "unit.set", defaultValue: "set", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 set")
        case .box: return String(localized: "unit.box", defaultValue: "box", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 box")
        case .hour: return String(localized: "unit.hour", defaultValue: "hour", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 hour")
        case .day: return String(localized: "unit.day", defaultValue: "day", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 day")
        case .week: return String(localized: "unit.week", defaultValue: "week", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 week")
        case .month: return String(localized: "unit.month", defaultValue: "month", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 month")
        case .kilogram: return String(localized: "unit.kilogram", defaultValue: "kg", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 kg")
        case .litre: return String(localized: "unit.litre", defaultValue: "litre", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 litre")
        case .metre: return String(localized: "unit.metre", defaultValue: "metre", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 metre")
        case .squareMetre: return String(localized: "unit.squareMetre", defaultValue: "m²", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 m²")
        case .cubicMetre: return "m³"
        case .foot: return "ft"
        case .squareFoot: return String(localized: "unit.squareFoot", defaultValue: "sq ft", comment: "Unit of measure after a quantity on an invoice line: square foot")
        case .kilometre: return String(localized: "unit.kilometre", defaultValue: "km", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 km")
        case .lumpSum: return String(localized: "unit.lumpSum", defaultValue: "lump sum", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 lump sum")
        case .word: return String(localized: "unit.word", defaultValue: "word", comment: "Unit of measure after a quantity on an invoice line, e.g. 3 word")
        }
    }
}
