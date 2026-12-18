import Foundation
import Testing
@testable import PayDay
import PayDayCore

@Suite("XRechnung export")
struct XRechnungExportTests {
    private func germanInvoice() -> Invoice {
        Invoice(
            id: "doc-x", type: .invoice, status: .draft, number: "RE-2027/001",
            issueDate: CalendarDate(year: 2027, month: 1, day: 15), dueDate: CalendarDate(year: 2027, month: 2, day: 14),
            seller: Party(id: "business", legalName: "Brandt Design GmbH", contactName: "Jana Brandt",
                          email: "rechnung@brandt.example", phone: "+49 30 1234567",
                          address: PostalAddress(line1: "Torstraße 42", city: "Berlin", postalCode: "10119", countryCode: "DE"),
                          vatID: "DE123456789"),
            buyer: Party(id: "client", legalName: "Hafenblick AG", email: "ap@hafenblick.example",
                         address: PostalAddress(line1: "Am Sandtorkai 7", city: "Hamburg", postalCode: "20457", countryCode: "DE")),
            lines: [LineItem(id: "1", name: "Webdesign", quantity: 10, unit: .hour, unitPrice: 85,
                             vatCategory: .standard, vatRatePercent: 19)],
            paymentMeans: PaymentMeans(method: .creditTransfer, iban: "DE02120300000000202051"),
            buyerReference: "04011000-12345-34")
    }

    @Test("Offered for an invoice with a German seller or buyer, never for an estimate or elsewhere")
    func offered() {
        var invoice = germanInvoice()
        #expect(XRechnungExport.isOffered(for: invoice))
        invoice.seller.address.countryCode = "FI"
        #expect(XRechnungExport.isOffered(for: invoice))
        invoice.buyer.address.countryCode = "FR"
        #expect(!XRechnungExport.isOffered(for: invoice))
        var estimate = germanInvoice()
        estimate.type = .estimate
        #expect(!XRechnungExport.isOffered(for: estimate))
    }

    @Test("A complete invoice becomes a named XRechnung file")
    func file() throws {
        guard case .file(let name, let data) = XRechnungExport.make(germanInvoice(), baseName: "RE-2027-001") else {
            Issue.record("expected a file")
            return
        }
        #expect(name == "RE-2027-001-xrechnung.xml")
        let xml = try #require(String(data: data, encoding: .utf8))
        #expect(xml.contains("urn:xeinkauf.de:kosit:xrechnung_3.0"))
        #expect(xml.contains("<ram:BuyerReference>04011000-12345-34</ram:BuyerReference>"))
    }

    @Test("A missing Leitweg-ID blocks the file and names the rule")
    func blocked() {
        var invoice = germanInvoice()
        invoice.buyerReference = ""
        guard case .blocked(let issues) = XRechnungExport.make(invoice, baseName: "x") else {
            Issue.record("expected the export to be blocked")
            return
        }
        #expect(issues.map(\.rule) == ["BR-DE-15"])
        #expect(Localized.message(issues[0]).contains("Leitweg-ID"))
    }
}
