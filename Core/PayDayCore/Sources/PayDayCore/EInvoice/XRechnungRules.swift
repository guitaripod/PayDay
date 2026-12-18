import Foundation

/// The German CIUS rules (XRechnung 3.0, `BR-DE-*`) that EN 16931 leaves optional and the KoSIT validator rejects.
/// Checked only for the `xrechnung` profile, after the EN 16931 rules, so a German buyer's system never refuses a file
/// Pay Day produced.
enum XRechnungRules {
    static func issues(_ invoice: Invoice, totals: ComputedTotals) -> [ValidationIssue] {
        var issues: [ValidationIssue] = []
        func error(_ rule: String, _ message: String) {
            issues.append(ValidationIssue(severity: .error, rule: rule, message: message))
        }
        let seller = invoice.seller
        let buyer = invoice.buyer

        if invoice.buyerReference.trimmed.isEmpty {
            error("BR-DE-15", "XRechnung needs the buyer reference (BT-10): the Leitweg-ID for a public buyer, otherwise the reference your client gave you.")
        }
        if seller.address.city.trimmed.isEmpty {
            error("BR-DE-3", "XRechnung needs your city (BT-37).")
        }
        if seller.address.postalCode.trimmed.isEmpty {
            error("BR-DE-4", "XRechnung needs your postcode (BT-38).")
        }
        if seller.contactName.trimmed.isEmpty {
            error("BR-DE-5", "XRechnung needs a contact person (BT-41).")
        }
        if seller.phone.filter(\.isNumber).count < 3 {
            error("BR-DE-6", "XRechnung needs your phone number (BT-42).")
        }
        if !isPlausibleEmail(seller.email) {
            error("BR-DE-7", "XRechnung needs your email address (BT-43).")
            error("PEPPOL-EN16931-R020", "XRechnung needs your email address as your electronic address (BT-34).")
        }
        if buyer.address.city.trimmed.isEmpty {
            error("BR-DE-8", "XRechnung needs the client's city (BT-52).")
        }
        if buyer.address.postalCode.trimmed.isEmpty {
            error("BR-DE-9", "XRechnung needs the client's postcode (BT-53).")
        }
        if !isPlausibleEmail(buyer.email) {
            error("PEPPOL-EN16931-R010", "XRechnung needs the client's email address as its electronic address (BT-49).")
        }
        if !seller.hasVATID && !seller.hasTaxNumber && totals.breakdowns.contains(where: { $0.category != .outsideScope }) {
            error("BR-DE-16", "XRechnung needs your VAT ID (BT-31) or tax number (BT-32).")
        }
        switch invoice.paymentMeans.method {
        case .creditTransfer where invoice.paymentMeans.normalizedIBAN.isEmpty:
            error("BR-DE-1", "XRechnung needs payment instructions: add the IBAN the client pays into (BT-84).")
        case .directDebit:
            error("BR-DE-25-a", "XRechnung needs the SEPA mandate for a direct debit. Ask for a bank transfer instead.")
            error("PEPPOL-EN16931-R061", "XRechnung needs the mandate reference for a direct debit (BT-89).")
        default:
            break
        }
        return issues
    }

    /// The shape XRechnung's BR-DE-28 accepts: one `@`, text either side and a dot in the domain.
    private static func isPlausibleEmail(_ email: String) -> Bool {
        let parts = email.trimmed.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix(".") else {
            return false
        }
        return !email.contains(where: \.isWhitespace)
    }
}
