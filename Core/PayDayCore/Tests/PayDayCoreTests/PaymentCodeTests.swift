import Testing
import Foundation
@testable import PayDayCore

@Suite("Pix codes")
struct PixCodeTests {
    @Test("Matches the example of the central bank's manual")
    func manual() {
        let payload = PixCode.payload(
            key: "123e4567-e12b-12d1-a456-426655440000", name: "Fulano de Tal", city: "BRASILIA", amount: nil, reference: "")
        #expect(payload == "00020126580014br.gov.bcb.pix0136123e4567-e12b-12d1-a456-4266554400005204000053039865802BR"
            + "5913Fulano de Tal6008BRASILIA62070503***63041D3D")
    }

    @Test("An invoice in reais is encoded with its amount, its number and a receiver without accents")
    func invoice() throws {
        let fields = Self.fields(of: try #require(PixCode.payload(for: Self.brazilian())))
        #expect(Self.fields(of: try #require(fields["26"])) == ["00": "br.gov.bcb.pix", "01": "pix@boavista.exemplo.br"])
        #expect(fields["53"] == "986" && fields["54"] == "150.00" && fields["58"] == "BR")
        #expect(fields["59"] == "Joao Reformas e Cia Ltda")
        #expect(fields["60"] == "Sao Paulo")
        #expect(fields["62"] == "0511REC20260001")
        #expect(fields["63"]?.count == 4)
    }

    @Test("Nothing to pay, another currency, a quote or no key leaves no code")
    func none() {
        var quote = Self.brazilian()
        quote.type = .estimate
        var paid = Self.brazilian()
        paid.prepaidMinorUnits = 15000
        var euros = Self.brazilian()
        euros.currency = .eur
        var keyless = Self.brazilian()
        keyless.paymentMeans.pixKey = "see below"
        for invoice in [quote, paid, euros, keyless] { #expect(PixCode.payload(for: invoice) == nil) }
    }

    @Test("Keys are brought to the form the central bank keeps", arguments: [
        ("Pix@Boavista.Exemplo.BR", "pix@boavista.exemplo.br"),
        ("529.982.247-25", "52998224725"),
        ("52998224725", "52998224725"),
        ("12.345.678/0001-95", "12345678000195"),
        ("12.abc.345/01de-35", "12ABC34501DE35"),
        ("(11) 98888-7777", "+5511988887777"),
        ("11988887777", "+5511988887777"),
        ("+55 11 98888-7777", "+5511988887777"),
        ("5511988887777", "+5511988887777"),
        ("123E4567-E12B-12D1-A456-426655440000", "123e4567-e12b-12d1-a456-426655440000"),
    ])
    func keys(_ typed: String, _ registered: String) {
        #expect(PixCode.registeredKey(typed) == registered)
    }

    @Test("What is no key is refused", arguments: ["", "Banco do Brasil", "12345", "a@b", "@b.com", "00000000000000000", "+12"])
    func noKeys(_ typed: String) {
        #expect(PixCode.registeredKey(typed) == nil)
    }

    /// The fields of a payload by their tags, read the way a banking app walks them.
    private static func fields(of payload: String) -> [String: String] {
        var fields: [String: String] = [:]
        var rest = Substring(payload)
        while let length = Int(rest.dropFirst(2).prefix(2)) {
            fields[String(rest.prefix(2))] = String(rest.dropFirst(4).prefix(length))
            rest = rest.dropFirst(4 + length)
        }
        return fields
    }

    private static func brazilian() -> Invoice {
        Invoice(
            id: "br", type: .invoice, number: "REC-2026-0001", issueDate: CalendarDate(year: 2026, month: 12, day: 22),
            dueDate: CalendarDate(year: 2027, month: 1, day: 5), currency: Currency("BRL"),
            seller: Party(id: "s", legalName: "João Reformas e Cia Ltda ME", address: PostalAddress(city: "São Paulo", countryCode: "BR")),
            buyer: Party(id: "b", legalName: "Ana"),
            lines: [LineItem(id: "l", name: "Pintura", unitPrice: 150, vatRatePercent: 0)],
            paymentMeans: PaymentMeans(pixKey: " pix@boavista.exemplo.br"))
    }
}

@Suite("Own payment details")
struct OwnPaymentTests {
    @Test("An own invoice in euro carries the GiroCode of its account")
    func giroCode() throws {
        let invoice = DemoData.sampleInvoice()
        let lines = try #require(GiroCode.payload(for: invoice)).components(separatedBy: "\n")
        #expect(lines[3] == "SCT")
        #expect(lines[5] == "Aurora Studio Oy")
        #expect(lines[6] == "FI2112345600000785")
        #expect(lines[7] == "EUR" + invoice.totals().summary.payableAmount.canonicalString)
        #expect(GiroCode.payload(for: DemoData.sampleEstimate()) == nil)
    }

    @Test("Payment details stored before Pix and free text existed stay readable")
    func olderRow() throws {
        let stored = Data(#"{"method":"58","iban":"FI21 1234 5600 0007 85","bic":"OKOYFIHH","accountName":"A","remittanceReference":""}"#.utf8)
        let means = try JSONDecoder().decode(PaymentMeans.self, from: stored)
        #expect(means.iban == "FI21 1234 5600 0007 85")
        #expect(means.pixKey.isEmpty && means.details.isEmpty)
    }

    @Test("Amounts carry the decimals their country writes", arguments: [
        ("KRW", 0), ("JPY", 0), ("TWD", 0), ("CLP", 0), ("VND", 0), ("BRL", 2), ("MXN", 2), ("EUR", 2), ("KWD", 3), ("TND", 3),
    ])
    func decimals(_ code: String, _ digits: Int) {
        #expect(Currency(code).minorUnitDigits == digits)
        #expect(Currency(code.lowercased()).code == code)
    }
}

@Suite("Documents that follow from one another")
struct FollowingDocumentTests {
    private let today = CalendarDate(year: 2026, month: 12, day: 22)

    @Test("A quote becomes an invoice for the same work")
    func invoice() {
        var quote = DemoData.sampleEstimate()
        quote.subject = "App redesign"
        let invoice = quote.followed(by: .invoice, number: "INV-1", on: today, dueInDays: 14)
        #expect(invoice.id != quote.id)
        #expect(invoice.type == .invoice && invoice.status == .draft && invoice.number == "INV-1")
        #expect(invoice.issueDate == today && invoice.dueDate == today.adding(days: 14))
        #expect(invoice.lines == quote.lines && invoice.buyer == quote.buyer && invoice.subject == "App redesign")
        #expect(invoice.totals() == quote.totals())
    }

    @Test("A receipt confirms the whole amount, names what was paid and asks for nothing")
    func receipt() {
        var invoice = DemoData.sampleInvoice()
        invoice.prepaidMinorUnits = 5000
        let receipt = invoice.followed(by: .receipt, number: "REC-1", on: today, dueInDays: 14)
        #expect(receipt.type == .receipt && receipt.status == .paid && !receipt.type.isEInvoiceable)
        #expect(receipt.precedingInvoiceNumber == invoice.number)
        #expect(receipt.dueDate == today && receipt.paymentTerms.isEmpty && receipt.paymentMeans.method == .other)
        #expect(receipt.totals().summary.payableAmount == invoice.totals().summary.taxInclusiveTotal)
        #expect(NumberSequence(type: .receipt, template: NumberSequence.defaultTemplate(for: .receipt)).peek(on: today) == "REC-2026-0001")
    }

    @Test("The same work written up again is a new draft with as long to pay and nothing paid yet")
    func copy() {
        var invoice = DemoData.sampleInvoice()
        invoice.status = .paid
        invoice.prepaidMinorUnits = 5000
        invoice.deliveryDate = invoice.issueDate
        let copy = invoice.copied(number: "INV-2", on: today)
        #expect(copy.id != invoice.id && copy.status == .draft && copy.number == "INV-2")
        #expect(copy.issueDate == today && copy.dueDate == today.adding(days: 14))
        #expect(copy.deliveryDate == nil && copy.prepaidMinorUnits == 0 && copy.paymentMeans.remittanceReference.isEmpty)
        #expect(copy.lines == invoice.lines && copy.buyer == invoice.buyer)
        #expect(today.days(until: today.adding(days: -40)) == -40)
    }

    @Test("What an invoice is about travels in its XML, before the note")
    func subject() throws {
        var invoice = DemoData.sampleInvoice()
        invoice.subject = "Brand identity"
        let xml = try CIIInvoiceWriter(profile: .en16931).xml(for: invoice)
        let subject = try #require(xml.range(of: "Brand identity<"))
        let note = try #require(xml.range(of: invoice.note))
        #expect(subject.lowerBound < note.lowerBound)
    }
}
