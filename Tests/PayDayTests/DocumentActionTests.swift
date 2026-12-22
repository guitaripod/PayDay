import Testing
import Foundation
@testable import PayDay
import PayDayCore

/// Documents in a store of their own, for the tests of what follows from one.
private struct Desk {
    let invoices: InvoiceRepository
    let today = CalendarDate(year: 2026, month: 12, day: 22)

    init() throws {
        invoices = InvoiceRepository(dbQueue: try DatabaseManager(inMemoryName: UUID().uuidString).dbQueue)
    }

    static func document(_ type: DocumentType, _ number: String, status: DocumentStatus = .sent, work: [String] = ["Painting"], day: Int = 1) -> Invoice {
        let issued = CalendarDate(year: 2026, month: 12, day: day)
        return Invoice(
            id: number, type: type, status: status, number: number, issueDate: issued, dueDate: issued.adding(days: 14), currency: .eur,
            seller: Party(id: "seller", legalName: "Boa Vista"), buyer: Party(id: "buyer", legalName: "Juliana Martins"),
            lines: work.enumerated().map { LineItem(id: "l\($0.offset)", name: $0.element, quantity: 2, unitPrice: 150) },
            subject: "Kitchen", paymentTerms: "Half on order", note: "Five days")
    }
}

@Suite("What a document is ready for")
struct DocumentActionTests {
    @Test("A quote becomes an invoice first, an invoice is marked paid first, and a receipt has nothing left to do")
    func order() {
        #expect(DocumentAction.nextSteps(for: Desk.document(.estimate, "E1", status: .draft)) == [.makeInvoice, .markSent, .markAccepted, .makeReceipt])
        #expect(DocumentAction.nextSteps(for: Desk.document(.estimate, "E2", status: .accepted)) == [.makeInvoice, .markDeclined, .makeReceipt])
        #expect(DocumentAction.nextSteps(for: Desk.document(.estimate, "E3", status: .declined)) == [.makeInvoice, .markAccepted, .makeReceipt])
        #expect(DocumentAction.nextSteps(for: Desk.document(.invoice, "I1", status: .draft)) == [.markPaid, .markSent, .makeReceipt])
        #expect(DocumentAction.nextSteps(for: Desk.document(.invoice, "I2", status: .paid)) == [.makeReceipt])
        #expect(DocumentAction.nextSteps(for: Desk.document(.receipt, "R1", status: .paid)).isEmpty)
    }

    @Test("A swiped row says what the document will be, and a menu what to do")
    func titles() {
        let quote = Desk.document(.estimate, "E1", status: .draft)
        #expect(DocumentAction.markAccepted.shortTitle(for: quote) == Localized.name(.accepted))
        #expect(DocumentAction.markSent.shortTitle(for: quote) == String(localized: "documentStatus.sent.quote"))
        #expect(DocumentAction.markPaid.shortTitle(for: Desk.document(.invoice, "I1")) == Localized.name(.paid))
        #expect(DocumentAction.makeReceipt.shortTitle(for: quote) == Localized.name(.receipt))
        #expect(DocumentAction.markAccepted.title != DocumentAction.markAccepted.shortTitle(for: quote))
    }

    @Test("The invoice for a quote is a draft due in its own time, and the quote counts as accepted")
    func quoteToInvoice() async throws {
        let desk = try Desk(), quote = Desk.document(.estimate, "E1")
        try await desk.invoices.save(quote)
        let invoice = try await desk.invoices.follow(quote, by: .invoice, number: "I1", today: desk.today, dueInDays: 30)
        #expect(invoice.type == .invoice && invoice.status == .draft && invoice.id != quote.id)
        #expect(invoice.issueDate == desk.today && invoice.dueDate == desk.today.adding(days: 30))
        #expect(invoice.lines == quote.lines && invoice.subject == quote.subject && invoice.buyer == quote.buyer)
        #expect(try await desk.invoices.fetch(id: quote.id)?.status == .accepted)
        #expect(try await desk.invoices.fetch(id: invoice.id) == invoice)
    }

    @Test("The receipt for an invoice names it, confirms the whole sum and settles it")
    func invoiceToReceipt() async throws {
        let desk = try Desk()
        var invoice = Desk.document(.invoice, "I1", status: .partiallyPaid)
        invoice.prepaidMinorUnits = 10000
        try await desk.invoices.save(invoice)
        let receipt = try await desk.invoices.follow(invoice, by: .receipt, number: "R1", today: desk.today, dueInDays: 30)
        #expect(receipt.type == .receipt && receipt.status == .paid && receipt.precedingInvoiceNumber == "I1")
        #expect(receipt.dueDate == desk.today && receipt.paymentTerms.isEmpty && receipt.paymentMeans.method == .other)
        #expect(receipt.totals().summary.payableAmount.minorUnits == 30000)
        #expect(try await desk.invoices.fetch(id: "I1")?.status == .paid)
    }

    @Test("Marking changes the stored document, and sending never takes a paid one back")
    func marking() async throws {
        let desk = try Desk()
        try await desk.invoices.save(Desk.document(.estimate, "E1"))
        try await desk.invoices.mark(id: "E1", as: .declined)
        #expect(try await desk.invoices.fetch(id: "E1")?.status == .declined)
        try await desk.invoices.save(Desk.document(.invoice, "I1", status: .paid))
        #expect(try await desk.invoices.markSent(id: "I1") == nil)
        #expect(try await desk.invoices.fetch(id: "I1")?.status == .paid)
    }

    @Test("Work billed before is offered newest first, each once, and never the work of the examples")
    func earlierLines() async throws {
        let desk = try Desk()
        try await desk.invoices.save(Desk.document(.invoice, "I1", work: ["Painting", "Tiling"], day: 1))
        try await desk.invoices.save(Desk.document(.estimate, "E1", work: ["  ", "painting ", "New floor"], day: 5))
        try await desk.invoices.save(ExampleTrade.document(in: SellerCountry("BR"), today: desk.today))
        try await desk.invoices.save(DemoData.sampleInvoice())
        let lines = try await desk.invoices.earlierLines()
        #expect(lines.map(\.name) == ["painting ", "New floor", "Tiling"])
        #expect(Set(lines.map(\.id)).count == 3)
        #expect(try await desk.invoices.earlierLines(limit: 1).count == 1)
    }
}
