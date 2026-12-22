import Foundation
import PayDayCore

/// An XRechnung made up on the phone, so anyone can see what opening one looks like before the first one arrives.
enum ExampleEInvoice {
    static func file(
        from seller: Party = carpenter, to buyer: Party = DemoData.sampleBuyer(),
        paidInto account: PaymentMeans = carpenterAccount, vatRate: Decimal = 19, today: CalendarDate = Format.today()
    ) -> EInvoiceFile? {
        let invoice = invoice(from: seller, to: buyer, paidInto: account, vatRate: vatRate, today: today)
        guard let xml = try? CIIInvoiceWriter(profile: .xrechnung).xml(for: invoice) else { return nil }
        return try? EInvoiceFile(data: Data(xml.utf8), name: "\(invoice.number).xml")
    }

    private static func invoice(
        from seller: Party, to buyer: Party, paidInto account: PaymentMeans, vatRate: Decimal, today: CalendarDate
    ) -> Invoice {
        let issued = today.adding(days: -2)
        let year = String(issued.year)
        return Invoice(
            id: "example", type: .invoice, status: .sent, number: "R-\(year)-118",
            issueDate: issued, dueDate: issued.adding(days: 30), currency: .eur, seller: seller, buyer: buyer,
            lines: [
                line("1", String(localized: "example.fitting", defaultValue: "Kitchen fitting", comment: "Item on the example invoice of a carpenter"),
                     String(localized: "example.fitting.details", defaultValue: "Two fitters, two days", comment: "Details of an item on the example invoice of a carpenter"),
                     32, .hour, 62, vatRate),
                line("2", String(localized: "example.worktop", defaultValue: "Oak worktop", comment: "Item on the example invoice of a carpenter"),
                     String(localized: "example.worktop.details", defaultValue: "Cut to size, sanded and oiled", comment: "Details of an item on the example invoice of a carpenter"),
                     Decimal(string: "3.2") ?? 3, .metre, 245, vatRate),
                line("3", String(localized: "example.delivery", defaultValue: "Delivery", comment: "Item on the example invoice of a carpenter"),
                     "", 1, .lumpSum, 48, vatRate),
            ],
            paymentMeans: account,
            paymentTerms: String(localized: "example.terms", defaultValue: "Payable within 30 days.", comment: "Payment terms on the example invoice of a carpenter")
                + "\n#SKONTO#TAGE=10#PROZENT=2.00#\n",
            buyerReference: "04011000-12345-34", deliveryDate: issued.adding(days: -4))
    }

    private static func line(
        _ id: String, _ name: String, _ details: String, _ quantity: Decimal, _ unit: UnitCode, _ price: Decimal, _ vatRate: Decimal
    ) -> LineItem {
        LineItem(id: id, name: name, details: details, quantity: quantity, unit: unit, unitPrice: price,
                 vatCategory: .standard, vatRatePercent: vatRate)
    }

    private static let carpenter = Party(
        id: "example-seller", legalName: "Tischlerei Holm GmbH", tradingName: "Tischlerei Holm", contactName: "Ute Holm",
        email: "rechnung@tischlerei-holm.example", phone: "+49 431 5550118",
        address: PostalAddress(line1: "Werftweg 3", city: "Kiel", postalCode: "24103", countryCode: "DE"),
        vatID: "DE136695976", legalRegistrationID: "HRB 20118 KI")

    private static let carpenterAccount = PaymentMeans(
        method: .creditTransfer, iban: "DE02 1203 0000 0000 2020 51", bic: "BYLADEM1001", accountName: "Tischlerei Holm GmbH")
}
