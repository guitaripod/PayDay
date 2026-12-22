import Foundation

/// What Pro is to a business in one country: e-invoices where the European rules reach, and a page that is the business's
/// own everywhere.
struct PaywallPitch: Equatable {
    struct Reason: Equatable {
        let symbol: String
        let title: String
        let detail: String
    }

    let headline: String
    let summary: String
    let reasons: [Reason]

    init(country: SellerCountry) {
        if country.isEuropean {
            headline = String(localized: "Get paid, compliantly.")
            summary = String(localized: "Unlock e-invoices: ZUGFeRD PDFs and XRechnung files.", comment: "Default paywall reason")
            reasons = Self.eInvoices + [Self.ownPage]
        } else {
            headline = String(localized: "Your name, and only yours.", comment: "Paywall headline outside Europe: Pro puts the user's signature on a document and takes the app's name off it")
            summary = String(localized: "Estimates, invoices and receipts that look as good as your work.", comment: "Under the paywall headline outside Europe")
            reasons = Self.signedPages
        }
    }

    /// What a signature comes with, said when a person without Pro adds one.
    static var signing: String {
        String(
            localized: "Sign your estimates and invoices with your own signature or seal, and leave out the line that names Pay Day.",
            comment: "Paywall reason when a free user adds a signature")
    }

    private static var eInvoices: [Reason] {
        [
            Reason(
                symbol: "checkmark.seal.fill",
                title: String(localized: "ZUGFeRD e-invoices", comment: "Paywall benefit title"),
                detail: String(localized: "Every PDF you share carries the EN 16931 data your client's accounting reads by itself.",
                               comment: "Paywall benefit detail")),
            Reason(
                symbol: "doc.badge.arrow.up",
                title: String(localized: "XRechnung export", comment: "Paywall benefit title"),
                detail: String(localized: "The XML file public buyers require, checked against the official German rules before it leaves.",
                               comment: "Paywall benefit detail")),
        ]
    }

    private static var ownPage: Reason {
        Reason(
            symbol: "signature",
            title: String(localized: "A page of your own", comment: "Paywall benefit title: the document shows only the user's business"),
            detail: String(localized: "Your signature or seal on what you send, and no line that names Pay Day.", comment: "Paywall benefit detail"))
    }

    private static var signedPages: [Reason] {
        [
            Reason(
                symbol: "signature",
                title: String(localized: "Your signature or seal", comment: "Paywall benefit title"),
                detail: String(localized: "Draw it once or take a picture of it. It then stands on every estimate, invoice and receipt.",
                               comment: "Paywall benefit detail")),
            Reason(
                symbol: "doc.plaintext",
                title: String(localized: "A page of your own", comment: "Paywall benefit title: the document shows only the user's business"),
                detail: String(localized: "The small line at the foot that names Pay Day is gone.", comment: "Paywall benefit detail")),
        ]
    }
}
