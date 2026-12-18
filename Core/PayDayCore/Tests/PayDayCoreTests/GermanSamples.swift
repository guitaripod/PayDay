import Foundation
@testable import PayDayCore

/// German invoices that cover what a German seller issues: 19 % and 7 % VAT, a seller with only a Steuernummer,
/// domestic reverse charge, an intra-Community supply, a Kleinunternehmer under § 19 UStG, discounts and a credit note.
/// `EInvoiceSampleExportTests` writes each one in every profile for `scripts/einvoice-validate.sh`.
enum GermanSamples {
    static func all() -> [(name: String, invoice: Invoice)] {
        [
            ("de-standard", standard()),
            ("de-mixed-rates-discounts", mixedRatesWithDiscounts()),
            ("de-tax-number-only", taxNumberOnly()),
            ("de-reverse-charge", reverseCharge()),
            ("de-intra-community", intraCommunity()),
            ("de-kleinunternehmer", kleinunternehmer()),
            ("de-credit-note", creditNote()),
            ("de-prepaid", prepaid()),
            ("de-outside-scope", outsideScope()),
            ("de-cash", cash()),
        ]
    }

    /// Invoices each missing one thing a German buyer's system refuses. The app must refuse every one of them with the
    /// same rules the KoSIT validator reports, so a user hears about a problem before the client's system does.
    static func refused() -> [(name: String, invoice: Invoice)] {
        var noBuyerEmail = standard(); noBuyerEmail.buyer.email = ""
        var noSellerEmail = standard(); noSellerEmail.seller.email = ""
        var noBuyerReference = standard(); noBuyerReference.buyerReference = ""
        var noPhone = standard(); noPhone.seller.phone = ""
        var noIBAN = standard(); noIBAN.paymentMeans.iban = ""
        var unidentified = standard(); unidentified.seller.vatID = ""; unidentified.seller.legalRegistrationID = ""
        var directDebit = standard(); directDebit.paymentMeans.method = .directDebit
        var noBuyerPostcode = standard(); noBuyerPostcode.buyer.address.postalCode = ""
        var noSellerCity = standard(); noSellerCity.seller.address.city = ""
        var outsideScopeWithVATID = outsideScope(); outsideScopeWithVATID.buyer.vatID = "DE987654321"
        return [
            ("no-buyer-email", noBuyerEmail),
            ("no-seller-email", noSellerEmail),
            ("no-buyer-reference", noBuyerReference),
            ("no-phone", noPhone),
            ("no-iban", noIBAN),
            ("unidentified-seller", unidentified),
            ("direct-debit", directDebit),
            ("no-buyer-postcode", noBuyerPostcode),
            ("no-seller-city", noSellerCity),
            ("outside-scope-with-vat-id", outsideScopeWithVATID),
        ]
    }

    static func seller() -> Party {
        Party(
            id: "seller-de",
            legalName: "Brandt Design GmbH",
            tradingName: "Brandt Design",
            contactName: "Jana Brandt",
            email: "rechnung@brandt-design.example",
            phone: "+49 30 1234567",
            address: PostalAddress(line1: "Torstraße 42", city: "Berlin", postalCode: "10119", countryCode: "DE"),
            vatID: "DE123456789",
            legalRegistrationID: "HRB 123456 B")
    }

    static func buyer() -> Party {
        Party(
            id: "buyer-de",
            legalName: "Hafenblick Logistik AG",
            contactName: "Tim Koch",
            email: "eingangsrechnung@hafenblick.example",
            address: PostalAddress(line1: "Am Sandtorkai 7", city: "Hamburg", postalCode: "20457", countryCode: "DE"),
            vatID: "DE987654321")
    }

    static func paymentMeans() -> PaymentMeans {
        PaymentMeans(
            method: .creditTransfer, iban: "DE02 1203 0000 0000 2020 51", bic: "BYLADEM1001",
            accountName: "Brandt Design GmbH")
    }

    static func base(number: String, lines: [LineItem]) -> Invoice {
        Invoice(
            id: "doc-\(number)",
            type: .invoice,
            status: .sent,
            number: number,
            issueDate: CalendarDate(year: 2027, month: 1, day: 15),
            dueDate: CalendarDate(year: 2027, month: 2, day: 14),
            currency: .eur,
            seller: seller(),
            buyer: buyer(),
            lines: lines,
            paymentMeans: paymentMeans(),
            paymentTerms: "Zahlbar innerhalb von 30 Tagen ohne Abzug.",
            buyerReference: "04011000-12345-34")
    }

    static func standard() -> Invoice {
        var invoice = base(number: "RE-2027-001", lines: [
            LineItem(id: "1", name: "Webdesign", details: "Startseite und vier Unterseiten",
                     quantity: 24, unit: .hour, unitPrice: 85, vatCategory: .standard, vatRatePercent: 19),
        ])
        invoice.deliveryDate = CalendarDate(year: 2027, month: 1, day: 8)
        return invoice
    }

    static func mixedRatesWithDiscounts() -> Invoice {
        var invoice = base(number: "RE-2027-002", lines: [
            LineItem(id: "1", name: "Fotoshooting", quantity: 1, unit: .lumpSum, unitPrice: 1200,
                     discountPercent: 15, vatCategory: .standard, vatRatePercent: 19),
            LineItem(id: "2", name: "Fotobuch", quantity: 3, unit: .piece, unitPrice: 39.9,
                     vatCategory: .standard, vatRatePercent: 7),
        ])
        invoice.adjustments = [
            DocumentAdjustment(id: "a1", isCharge: false, reason: "Treuerabatt", amount: 50,
                               vatCategory: .standard, vatRatePercent: 19),
            DocumentAdjustment(id: "a2", isCharge: true, reason: "Versand", amount: 6.5,
                               vatCategory: .standard, vatRatePercent: 7),
        ]
        invoice.purchaseOrderReference = "B-7781"
        return invoice
    }

    static func taxNumberOnly() -> Invoice {
        var invoice = standard()
        invoice.number = "RE-2027-003"
        invoice.seller.legalName = "Jana Brandt"
        invoice.seller.tradingName = ""
        invoice.seller.vatID = ""
        invoice.seller.legalRegistrationID = ""
        invoice.seller.taxNumber = "30/123/45678"
        return invoice
    }

    static func reverseCharge() -> Invoice {
        base(number: "RE-2027-004", lines: [
            LineItem(id: "1", name: "Montage Trockenbau", quantity: 40, unit: .hour, unitPrice: 55,
                     vatCategory: .reverseCharge, vatRatePercent: 0),
        ])
    }

    static func intraCommunity() -> Invoice {
        var invoice = base(number: "RE-2027-005", lines: [
            LineItem(id: "1", name: "Markenstrategie", quantity: 1, unit: .lumpSum, unitPrice: 4800,
                     vatCategory: .intraCommunity, vatRatePercent: 0),
        ])
        invoice.buyer = Party(
            id: "buyer-fr",
            legalName: "Atelier Lumière SAS",
            contactName: "Claire Martin",
            email: "factures@atelier-lumiere.example",
            address: PostalAddress(line1: "12 rue Oberkampf", city: "Paris", postalCode: "75011", countryCode: "FR"),
            vatID: "FR40303265045")
        return invoice
    }

    static func kleinunternehmer() -> Invoice {
        var invoice = base(number: "RE-2027-006", lines: [
            LineItem(id: "1", name: "Nachhilfe Mathematik", quantity: 10, unit: .hour, unitPrice: 30,
                     vatCategory: .exempt, vatRatePercent: 0),
        ])
        invoice.seller.legalName = "Jana Brandt"
        invoice.seller.tradingName = ""
        invoice.seller.vatID = ""
        invoice.seller.legalRegistrationID = ""
        invoice.seller.taxNumber = "30/123/45678"
        invoice.seller.usesSmallBusinessScheme = true
        return invoice
    }

    static func outsideScope() -> Invoice {
        var invoice = base(number: "RE-2027-008", lines: [
            LineItem(id: "1", name: "Vortrag", quantity: 1, unit: .lumpSum, unitPrice: 900,
                     vatCategory: .outsideScope, vatRatePercent: 0),
        ])
        invoice.seller.vatID = ""
        invoice.seller.legalRegistrationID = ""
        invoice.seller.taxNumber = "30/123/45678"
        invoice.buyer.vatID = ""
        return invoice
    }

    static func cash() -> Invoice {
        var invoice = standard()
        invoice.number = "RE-2027-009"
        invoice.paymentMeans = PaymentMeans(method: .cash)
        return invoice
    }

    static func creditNote() -> Invoice {
        var invoice = standard()
        invoice.type = .creditNote
        invoice.number = "GS-2027-001"
        invoice.precedingInvoiceNumber = "RE-2027-001"
        invoice.lines = [
            LineItem(id: "1", name: "Gutschrift Webdesign", quantity: 4, unit: .hour, unitPrice: 85,
                     vatCategory: .standard, vatRatePercent: 19),
        ]
        return invoice
    }

    static func prepaid() -> Invoice {
        var invoice = standard()
        invoice.number = "RE-2027-007"
        invoice.prepaidMinorUnits = 50_000
        return invoice
    }
}
