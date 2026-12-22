import UIKit
import PayDayCore

/// A received e-invoice as an A4 PDF anyone can read, print or file: an XRechnung alone is a page of code.
///
/// The page is laid out from markup because a long table breaks cleanly across pages by itself. Every value from the
/// file is escaped, so nothing the sender wrote is read as markup.
@MainActor
enum ReceivedInvoicePDF {
    static func render(_ invoice: ReceivedInvoice) -> Data {
        let renderer = Pages(footer: footer(invoice))
        renderer.addPrintFormatter(UIMarkupTextPrintFormatter(markupText: markup(invoice)), startingAtPageAt: 0)
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, Pages.paper, [
            kCGPDFContextTitle as String: "\(ReceivedText.kind(invoice.kind)) \(invoice.number)",
            kCGPDFContextAuthor as String: invoice.seller.displayName,
            kCGPDFContextCreator as String: "Pay Day",
        ])
        let pages = max(1, renderer.numberOfPages)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: pages))
        for page in 0..<pages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: page, in: Pages.paper)
        }
        UIGraphicsEndPDFContext()
        return data as Data
    }

    private final class Pages: UIPrintPageRenderer {
        static let paper = CGRect(x: 0, y: 0, width: 595.2, height: 841.8)
        private let footer: String

        init(footer: String) {
            self.footer = footer
            super.init()
            footerHeight = 28
        }

        override var paperRect: CGRect { Self.paper }
        override var printableRect: CGRect { Self.paper.insetBy(dx: 46, dy: 40) }

        override func drawFooterForPage(at pageIndex: Int, in footerRect: CGRect) {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 8), .foregroundColor: UIColor(white: 0.45, alpha: 1),
            ]
            let count = "\(pageIndex + 1) / \(max(1, numberOfPages))" as NSString
            let width = count.size(withAttributes: attributes).width
            let y = printableRect.maxY - 12
            count.draw(at: CGPoint(x: printableRect.maxX - width, y: y), withAttributes: attributes)
            (footer as NSString).draw(
                with: CGRect(x: printableRect.minX, y: y, width: printableRect.width - width - 16, height: 12),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], attributes: attributes, context: nil)
        }
    }

    private static func footer(_ invoice: ReceivedInvoice) -> String {
        String(
            localized: "Made readable by Pay Day from the \(invoice.format.name ?? invoice.syntax.rawValue) file. The file is the original.",
            comment: "Foot of the PDF made from a received e-invoice; the argument is the name of a file format")
    }

    private static func markup(_ invoice: ReceivedInvoice) -> String {
        """
        <html><head><meta charset="utf-8"><style>
        body { font-family: -apple-system, Helvetica, sans-serif; font-size: 10pt; color: #111; }
        h1 { font-size: 19pt; margin: 0 0 3pt 0; }
        h2 { font-size: 11pt; margin: 16pt 0 4pt 0; }
        p { margin: 0 0 4pt 0; }
        table { width: 100%; border-collapse: collapse; }
        th { font-size: 8pt; color: #666; text-align: left; font-weight: 600; border-bottom: 1px solid #888; padding: 3pt 6pt 3pt 0; }
        td { vertical-align: top; padding: 4pt 6pt 4pt 0; }
        tr.line td { border-bottom: 1px solid #ddd; }
        .r { text-align: right; white-space: nowrap; padding-right: 0; }
        .s { color: #666; font-size: 9pt; }
        .due td { font-weight: 700; font-size: 12pt; border-top: 1.5px solid #111; }
        </style></head><body>
        <h1>\(escaped(ReceivedText.kind(invoice.kind))) \(escaped(invoice.number))</h1>
        \(parties(invoice))\(facts(invoice))\(lines(invoice))\(totals(invoice))\(payment(invoice))\(texts(invoice))
        </body></html>
        """
    }

    private static func parties(_ invoice: ReceivedInvoice) -> String {
        """
        <table style="margin-top: 14pt"><tr>
        <td width="50%">\(party(String(localized: "From", comment: "Invoice PDF caption above the seller party block"), invoice.seller))</td>
        <td width="50%">\(party(String(localized: "Bill to", comment: "Invoice PDF caption above the buyer party block"), invoice.buyer))</td>
        </tr></table>
        """
    }

    private static func party(_ title: String, _ party: ReceivedInvoice.Participant) -> String {
        let country = party.countryCode.isEmpty ? [] : [ReceivedText.country(party.countryCode)]
        let ids = [
            party.vatID.isEmpty ? "" : String(localized: "VAT \(party.vatID)", comment: "Invoice PDF line showing a party VAT identifier"),
            party.taxNumber.isEmpty ? "" : String(localized: "Tax no. \(party.taxNumber)", comment: "Invoice PDF line showing the seller's tax number (German Steuernummer)"),
            party.contactName, party.phone, party.email,
        ].filter { !$0.isEmpty }
        return "<p class=\"s\">\(escaped(title))</p><p><b>\(escaped(party.displayName))</b><br>"
            + (party.postalLines + country).map(escaped).joined(separator: "<br>") + "</p>"
            + "<p class=\"s\">" + ids.map(escaped).joined(separator: "<br>") + "</p>"
    }

    private static func facts(_ invoice: ReceivedInvoice) -> String {
        let references = invoice.references
        let facts: [(String, String)] = [
            (String(localized: "Invoice date", comment: "Date a received invoice was written"), invoice.issueDate.map { Format.date($0) } ?? ""),
            (String(localized: "Date of supply", comment: "Invoice PDF meta caption for the date of supply (Leistungsdatum)"), invoice.deliveryDate.map { Format.date($0) } ?? ""),
            (String(localized: "Period", comment: "The time a received invoice covers"), invoice.period.map(ReceivedText.period) ?? ""),
            (String(localized: "Due", comment: "Invoice PDF meta caption for the payment due date"), invoice.dueDate.map { Format.date($0) } ?? ""),
            (String(localized: "Order", comment: "Order number on a received invoice"), references.order),
            (String(localized: "Buyer reference", comment: "The reference the buyer gave the seller; in Germany the Leitweg-ID"), references.buyer),
            (String(localized: "Contract", comment: "Contract number on a received invoice"), references.contract),
            (String(localized: "Project", comment: "Project number or name on a received invoice"), references.project),
            (String(localized: "Delivery note", comment: "Delivery note number on a received invoice"), references.deliveryNote),
            (String(localized: "Earlier invoice", comment: "Number of the invoice a credit note or correction refers to"), references.precedingInvoices.joined(separator: ", ")),
        ]
        return pairs(facts.filter { !$0.1.isEmpty })
    }

    private static func pairs(_ values: [(String, String)]) -> String {
        guard !values.isEmpty else { return "" }
        let rows = values.map { "<tr><td width=\"32%\" class=\"s\">\(escaped($0.0))</td><td>\(escaped($0.1))</td></tr>" }
        return "<table>\(rows.joined())</table>"
    }

    private static func lines(_ invoice: ReceivedInvoice) -> String {
        guard !invoice.lines.isEmpty else { return "" }
        let rows = invoice.lines.map { line -> String in
            let adjustments = line.adjustments.map { "\(ReceivedText.adjustment($0)) \(ReceivedText.signed($0))" }
            let details = ([line.name.isEmpty ? "" : line.details, line.period.map(ReceivedText.period) ?? ""] + adjustments + [line.note])
                .filter { !$0.isEmpty }.map(escaped).joined(separator: "<br>")
            let name = line.name.isEmpty ? line.details : line.name
            return """
            <tr class="line"><td class="s">\(escaped(line.id))</td><td style="padding-left: \(line.level * 12)pt"><b>\(escaped(name))</b>\
            \(details.isEmpty ? "" : "<br><span class=\"s\">\(details)</span>")</td>
            <td>\(escaped(ReceivedText.quantity(line, currency: invoice.currency) ?? ""))</td>
            <td>\(escaped(ReceivedText.vat(rate: line.vatRate, category: line.vatCategory) ?? ""))</td>
            <td class="r">\(escaped(line.total.map { Format.money($0) } ?? ""))</td></tr>
            """
        }
        return """
        <h2>\(escaped(String(localized: "Items", comment: "Title over the lines of a received invoice")))</h2>
        <table>\(rows.joined())</table>
        """
    }

    private static func totals(_ invoice: ReceivedInvoice) -> String {
        let totals = invoice.totals
        var rows: [(String, String)] = invoice.adjustments.map { (ReceivedText.adjustment($0), ReceivedText.signed($0)) }
        if let net = totals.net { rows.append((String(localized: "Net", comment: "Sum of a received invoice before VAT"), Format.money(net))) }
        for tax in invoice.taxes {
            guard let amount = tax.amount else { continue }
            let name = ReceivedText.vat(rate: tax.rate, category: tax.category) ?? String(localized: "VAT", comment: "Value added tax")
            rows.append((tax.exemptionReason.isEmpty ? name : "\(name): \(tax.exemptionReason)", Format.money(amount)))
        }
        if let prepaid = totals.prepaid, !prepaid.isZero, let gross = totals.gross {
            rows.append((String(localized: "Total with VAT", comment: "Sum of a received invoice including VAT, before subtracting what was paid"), Format.money(gross)))
            rows.append((String(localized: "Already paid", comment: "Amount of a received invoice that was paid before"), Format.money(-prepaid)))
        }
        if let rounding = totals.rounding, !rounding.isZero {
            rows.append((String(localized: "Rounding", comment: "Rounding difference on a received invoice"), Format.money(rounding)))
        }
        let body = rows.map { "<tr><td>\(escaped($0.0))</td><td class=\"r\">\(escaped($0.1))</td></tr>" }.joined()
        let due = (totals.payable ?? totals.gross).map {
            "<tr class=\"due\"><td>\(escaped(String(localized: "Total", comment: "Title over the sums of a received invoice")))</td><td class=\"r\">\(escaped(Format.money($0)))</td></tr>"
        } ?? ""
        return "<table style=\"width: 60%; margin-left: 40%; margin-top: 12pt\">\(body)\(due)</table>"
    }

    private static func payment(_ invoice: ReceivedInvoice) -> String {
        guard let transfer = invoice.transfer else { return "" }
        let payee = [transfer.accountName, invoice.payee.displayName, invoice.seller.displayName].first { !$0.isEmpty } ?? ""
        let title = String(localized: "Pay", comment: "Title of the card with the bank details of a received invoice")
        return "<h2>\(escaped(title))</h2>" + pairs([
            (String(localized: "Recipient", comment: "Bank transfer field: who gets the money"), payee),
            ("IBAN", IBAN.grouped(transfer.iban)), ("BIC", transfer.bic),
            (String(localized: "Reference", comment: "Bank transfer field: the text the recipient sees (Verwendungszweck)"), transfer.reference.isEmpty ? invoice.number : transfer.reference),
        ].filter { !$0.1.isEmpty })
    }

    private static func texts(_ invoice: ReceivedInvoice) -> String {
        let early = invoice.earlyPayments.compactMap { ReceivedText.early($0, in: invoice) }
        return (early + [invoice.terms] + invoice.notes).filter { !$0.isEmpty }
            .map { "<p style=\"margin-top: 8pt\">\(escaped($0))</p>" }.joined()
    }

    private static func escaped(_ text: String) -> String {
        XMLBuilder.escapeText(text).replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "\n", with: "<br>")
    }
}
