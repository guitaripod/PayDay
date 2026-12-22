import Foundation
import PayDayCore

/// A carpenter's e-invoice made up for the country the person is in, so anyone can see what opening one looks like
/// before the first one arrives.
enum ExampleEInvoice {
    static func file(for market: EInvoiceMarket, today: CalendarDate = Format.today()) -> EInvoiceFile? {
        switch market {
        case .italy: return italian()
        case .poland: return written("pl", as: "FV-118.xml", today: today)
        case .mexico: return written("mx", as: "A118.xml", today: today)
        case .peppol: return written("peppol", as: "\(today.adding(days: -age).year)-0118.xml", today: today)
        case .france: return file(from: .lambert, today: today)
        case .germany, .other: return file(from: .holm, today: today)
        }
    }

    /// How many days ago the example was written.
    private static let age = 2

    /// The one example that is signed, as every invoice from Italy's exchange can be. A signature covers every byte, so
    /// its dates stay what they are, and it names no day to pay by that could pass.
    private static func italian() -> EInvoiceFile? {
        resource("it.xml.p7m").flatMap { try? EInvoiceFile(data: $0, name: "IT01234567897_00118.xml.p7m") }
    }

    /// An example kept as a file, with the last few days put in for its dates and its items in the person's language.
    private static func written(_ name: String, as fileName: String, today: CalendarDate) -> EInvoiceFile? {
        guard let text = resource("\(name).xml").flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
        let issued = today.adding(days: -age)
        let values = [
            "issued": issued.iso8601, "due": issued.adding(days: 30).iso8601, "delivered": issued.adding(days: -4).iso8601,
            "year": String(issued.year), "terms": Words.terms, "fitting": Words.fitting, "fittingDetails": Words.fittingDetails,
            "worktop": Words.worktop, "worktopDetails": Words.worktopDetails, "delivery": Words.delivery,
        ]
        let filled = values.reduce(text) { $0.replacingOccurrences(of: "{{\($1.key)}}", with: XMLBuilder.escapeText($1.value)) }
        return try? EInvoiceFile(data: Data(filled.utf8), name: fileName)
    }

    private static func resource(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: nil).flatMap { try? Data(contentsOf: $0) }
    }

    /// The example in the format this app writes itself.
    static func file(from carpenter: Carpenter, to buyer: Party = DemoData.sampleBuyer(), today: CalendarDate = Format.today()) -> EInvoiceFile? {
        let invoice = invoice(from: carpenter, to: buyer, today: today)
        guard let xml = try? CIIInvoiceWriter(profile: carpenter.profile).xml(for: invoice) else { return nil }
        return try? EInvoiceFile(data: Data(xml.utf8), name: "\(invoice.number).xml")
    }

    private static func invoice(from carpenter: Carpenter, to buyer: Party, today: CalendarDate) -> Invoice {
        let issued = today.adding(days: -age)
        return Invoice(
            id: "example", type: .invoice, status: .sent, number: "\(carpenter.prefix)-\(issued.year)-118",
            issueDate: issued, dueDate: issued.adding(days: 30), currency: .eur, seller: carpenter.party, buyer: buyer,
            lines: [
                line("1", Words.fitting, Words.fittingDetails, 32, .hour, 62, carpenter.vatRate),
                line("2", Words.worktop, Words.worktopDetails, Decimal(string: "3.2") ?? 3, .metre, 245, carpenter.vatRate),
                line("3", Words.delivery, "", 1, .lumpSum, 48, carpenter.vatRate),
            ],
            paymentMeans: carpenter.account, paymentTerms: Words.terms + carpenter.earlyPayment,
            buyerReference: carpenter.buyerReference, deliveryDate: issued.adding(days: -4))
    }

    private static func line(
        _ id: String, _ name: String, _ details: String, _ quantity: Decimal, _ unit: UnitCode, _ price: Decimal, _ vatRate: Decimal
    ) -> LineItem {
        LineItem(id: id, name: name, details: details, quantity: quantity, unit: unit, unitPrice: price,
                 vatCategory: .standard, vatRatePercent: vatRate)
    }

    private enum Words {
        static var fitting: String { String(localized: "example.fitting", defaultValue: "Kitchen fitting", comment: "Item on the example invoice of a carpenter") }
        static var fittingDetails: String { String(localized: "example.fitting.details", defaultValue: "Two fitters, two days", comment: "Details of an item on the example invoice of a carpenter") }
        static var worktop: String { String(localized: "example.worktop", defaultValue: "Oak worktop", comment: "Item on the example invoice of a carpenter") }
        static var worktopDetails: String { String(localized: "example.worktop.details", defaultValue: "Cut to size, sanded and oiled", comment: "Details of an item on the example invoice of a carpenter") }
        static var delivery: String { String(localized: "example.delivery", defaultValue: "Delivery", comment: "Item on the example invoice of a carpenter") }
        static var terms: String { String(localized: "example.terms", defaultValue: "Payable within 30 days.", comment: "Payment terms on the example invoice of a carpenter") }
    }

    /// Who writes the example, and how invoices are written where they work.
    struct Carpenter: Sendable {
        let party: Party
        let account: PaymentMeans
        let vatRate: Decimal
        let profile: EInvoiceProfile
        let prefix: String
        /// Germany's coded line for a discount on early payment.
        var earlyPayment = ""
        var buyerReference = ""

        static let holm = Carpenter(
            party: Party(
                id: "example-seller", legalName: "Tischlerei Holm GmbH", tradingName: "Tischlerei Holm", contactName: "Ute Holm",
                email: "rechnung@tischlerei-holm.example", phone: "+49 431 5550118",
                address: PostalAddress(line1: "Werftweg 3", city: "Kiel", postalCode: "24103", countryCode: "DE"),
                vatID: "DE136695976", legalRegistrationID: "HRB 20118 KI"),
            account: PaymentMeans(method: .creditTransfer, iban: "DE02 1203 0000 0000 2020 51", bic: "BYLADEM1001", accountName: "Tischlerei Holm GmbH"),
            vatRate: 19, profile: .xrechnung, prefix: "R", earlyPayment: "\n#SKONTO#TAGE=10#PROZENT=2.00#\n", buyerReference: "04011000-12345-34")

        static let lambert = Carpenter(
            party: Party(
                id: "example-seller", legalName: "Menuiserie Lambert SARL", tradingName: "Menuiserie Lambert", contactName: "Odile Lambert",
                email: "factures@menuiserie-lambert.example", phone: "+33 4 55 50 01 18",
                address: PostalAddress(line1: "3 quai Saint-Vincent", city: "Lyon", postalCode: "69001", countryCode: "FR"),
                vatID: "FR75000000118", legalRegistrationID: "000 000 118"),
            account: PaymentMeans(method: .creditTransfer, iban: "FR76 3000 6000 0112 3456 7890 189", bic: "AGRIFRPP", accountName: "Menuiserie Lambert SARL"),
            vatRate: 20, profile: .en16931, prefix: "F")
    }
}
