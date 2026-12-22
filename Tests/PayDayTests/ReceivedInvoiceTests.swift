import Foundation
import GRDB
import PDFKit
import Testing
import UIKit
@testable import PayDay
import PayDayCore

@Suite("Opening received e-invoices")
struct EInvoiceFileTests {
    static func hybrid(of invoice: Invoice, showing shown: Invoice? = nil) -> Data {
        FacturXEmbedder(profile: .en16931)
            .embed(invoice: invoice, visualPDF: InvoicePDFRenderer().render(shown ?? invoice)).pdf
    }

    @Test("A ZUGFeRD PDF gives up the invoice inside it")
    func hybridPDF() throws {
        let sent = DemoData.sampleInvoice()
        let file = try EInvoiceFile(data: Self.hybrid(of: sent), name: "rechnung.pdf")
        #expect(file.isPDF)
        #expect(file.invoice.number == sent.number)
        #expect(file.invoice.format == .zugferd(.en16931))
        #expect(file.invoice.totals.payable == sent.totals().summary.payableAmount)
        #expect(file.accountsOnPages == [sent.paymentMeans.normalizedIBAN])
        #expect(file.invoice.attachments.isEmpty)
        #expect(file.findings.isEmpty)
    }

    @Test("A page that names another account than the data is called out")
    func tamperedPage() throws {
        let sent = DemoData.sampleInvoice()
        var shown = sent
        shown.paymentMeans.iban = "DE89 3704 0044 0532 0130 00"
        let file = try EInvoiceFile(data: Self.hybrid(of: sent, showing: shown), name: "rechnung.pdf")
        #expect(file.findings == [.otherIBANOnPage("DE89370400440532013000")])
    }

    @Test("What is no e-invoice says why")
    func refusals() throws {
        let plain = InvoicePDFRenderer().render(DemoData.sampleInvoice())
        #expect(throws: EInvoiceFile.Failure.plainPDF) { try EInvoiceFile(data: plain, name: "a.pdf") }
        #expect(throws: EInvoiceFile.Failure.lockedPDF) { try EInvoiceFile(data: Self.lockedPDF(), name: "a.pdf") }
        #expect(throws: EInvoiceFile.Failure.unreadable) { try EInvoiceFile(data: Data("%PDF-1.7 nothing".utf8), name: "a.pdf") }
        #expect(throws: EInvoiceFile.Failure.unreadable) { try EInvoiceFile(data: Data(), name: "a.xml") }
        #expect(throws: EInvoiceFile.Failure.notAnInvoice) { try EInvoiceFile(data: Data("<note/>".utf8), name: "a.xml") }
        #expect(throws: EInvoiceFile.Failure.tooLarge) {
            try EInvoiceFile(data: Data(count: FileEnvelope.largestFile + 1), name: "a.xml")
        }
    }

    static func lockedPDF() -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextUserPassword as String: "secret", kCGPDFContextOwnerPassword as String: "secret"]
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200), format: format).pdfData { $0.beginPage() }
    }

    @Test("A file handed over by another app is read from where it is")
    func handedOver() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).xml")
        let example = try #require(ExampleEInvoice.file(for: .germany))
        try example.data.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        guard case .invoice(let file) = try await OpenedFile.open(url).get() else { return #expect(Bool(false), "the example is an invoice") }
        #expect(file.invoice == example.invoice)
        let missing = await OpenedFile.open(url.appendingPathExtension("gone"))
        #expect(throws: EInvoiceFile.Failure.inaccessible) { try missing.get() }
    }

    @Test("The example is a full XRechnung with a discount still open and nothing to complain about")
    func example() throws {
        let file = try #require(ExampleEInvoice.file(for: .germany))
        #expect(file.invoice.format == .xrechnung(version: "3.0"))
        #expect(file.findings.isEmpty)
        let early = try #require(file.invoice.earlyPayments.first)
        #expect(try #require(file.invoice.lastDay(of: early)) >= Format.today())
        #expect(!file.invoice.terms.contains("#"))
        #expect(GiroCode.payload(for: file.invoice) != nil)
    }

    @Test("A sender's file name becomes a safe one", arguments: [
        ("../../secret.pdf", "application/pdf", "-..-secret.pdf"),
        ("Stundenzettel", "application/pdf", "Stundenzettel.pdf"),
        ("", "text/csv", "file.csv"),
        ("a:b/c.xml", "", "a-b-c.xml"),
    ])
    func fileNames(name: String, mimeType: String, expected: String) {
        #expect(TemporaryFile.fileName(name, mimeType: mimeType) == expected)
    }
}

@Suite("Received e-invoices as a PDF")
@MainActor
struct ReceivedInvoicePDFTests {
    @Test("The readable PDF holds the seller, the sums, the account and the items")
    func contents() throws {
        let file = try #require(ExampleEInvoice.file(for: .germany))
        let document = try #require(PDFDocument(data: ReceivedInvoicePDF.render(file.invoice)))
        let text = try #require(document.string).replacingOccurrences(of: "\u{00A0}", with: " ")
        #expect(document.pageCount == 1)
        for needle in ["Tischlerei Holm GmbH", file.invoice.number, "DE02 1203 0000 0000 2020 51", "DE136695976"] {
            #expect(text.contains(needle), "\(needle)")
        }
        #expect(IBAN.found(in: text) == ["DE02120300000000202051"])
    }

    @Test("Markup in a sender's words stays words, and a long invoice runs over several pages")
    func hostileAndLong() throws {
        var sent = DemoData.sampleInvoice()
        sent.seller.legalName = "<img src=x> & \"Söhne\""
        sent.lines = (1...160).map {
            LineItem(id: "\($0)", name: "Item \($0)", details: "<b>bold</b>", quantity: 1, unit: .piece, unitPrice: 10,
                     vatCategory: .standard, vatRatePercent: 25.5)
        }
        let xml = try CIIInvoiceWriter(profile: .en16931).xml(for: sent)
        let file = try EInvoiceFile(data: Data(xml.utf8), name: "a.xml")
        let document = try #require(PDFDocument(data: ReceivedInvoicePDF.render(file.invoice)))
        let text = try #require(document.string)
        #expect(document.pageCount >= 4)
        #expect(text.contains("<img src=x> & \"Söhne\""))
        #expect(text.contains("<b>bold</b>"))
        #expect(text.contains("Item 160"))
    }
}

@Suite("Keeping received e-invoices")
struct ReceivedRepositoryTests {
    private func repository() throws -> ReceivedRepository {
        ReceivedRepository(dbQueue: try DatabaseManager(inMemoryName: UUID().uuidString).dbQueue)
    }

    private func file(
        number: String, iban: String = "FI21 1234 5600 0007 85", issued: CalendarDate = CalendarDate(year: 2026, month: 6, day: 1),
        termDays: Int = 14, price: Decimal = 100
    ) throws -> EInvoiceFile {
        var invoice = DemoData.sampleInvoice()
        invoice.number = number
        invoice.issueDate = issued
        invoice.dueDate = issued.adding(days: termDays)
        invoice.paymentMeans.iban = iban
        invoice.lines = [LineItem(id: "1", name: "Work", quantity: 1, unit: .hour, unitPrice: price, vatCategory: .standard, vatRatePercent: 25.5)]
        return try EInvoiceFile(data: Data(try CIIInvoiceWriter(profile: .en16931).xml(for: invoice).utf8), name: "\(number).xml")
    }

    @Test("The same file is kept once, and comes back as it was")
    func once() async throws {
        let repository = try repository()
        let sent = try file(number: "A-1")
        let first = try await repository.keep(sent)
        let second = try await repository.keep(sent)
        #expect(first == second)
        #expect(first.findings.isEmpty)
        #expect(try await repository.all().count == 1)
        let reopened = try #require(try await repository.file(id: first.id))
        #expect(reopened.file.data == sent.data)
        #expect(reopened.file.invoice == sent.invoice)
    }

    @Test("A sender's new account and a number used twice are called out, on the later invoice only")
    func history() async throws {
        let repository = try repository()
        let old = try await repository.keep(file(number: "A-1"))
        let steady = try await repository.keep(file(number: "A-2", issued: CalendarDate(year: 2026, month: 7, day: 1)))
        let changed = try await repository.keep(file(
            number: "A-3", iban: "DE89 3704 0044 0532 0130 00", issued: CalendarDate(year: 2026, month: 8, day: 1)))
        let again = try await repository.keep(file(
            number: "A-3", iban: "DE89 3704 0044 0532 0130 00", issued: CalendarDate(year: 2026, month: 8, day: 2), price: 120))
        #expect(steady.findings.isEmpty)
        #expect(changed.findings == [.changedIBAN(previous: "FI2112345600000785")])
        #expect(again.findings == [.numberSeenBefore])
        #expect(try await repository.file(id: old.id)?.kept.findings.isEmpty == true)
    }

    @Test("Open invoices come first by due date, settled ones after, and paying moves one over")
    func order() async throws {
        let repository = try repository()
        let late = try await repository.keep(file(number: "late", termDays: 60))
        let soon = try await repository.keep(file(number: "soon", termDays: 7))
        #expect(try await repository.all().map(\.number) == ["soon", "late"])
        try await repository.setPaid(true, id: soon.id)
        let after = try await repository.all()
        #expect(after.map(\.number) == ["late", "soon"])
        #expect(after.map(\.isOpen) == [true, false])
        #expect(try await repository.keep(file(number: "soon", termDays: 7)).isPaid)
        try await repository.setPaid(false, id: soon.id)
        #expect(try await repository.all().first?.number == "soon")
        try await repository.delete(id: soon.id)
        try await repository.delete(id: late.id)
        #expect(try await repository.all().isEmpty)
    }

    @Test("A file with several invoices keeps each of them, and the file outlives the invoice it came with")
    func batch() async throws {
        let repository = try repository()
        let file = try EInvoiceFile(data: SignedFiles.batch(), name: "lotto.xml")
        #expect(file.invoices.count == 3)
        let first = try await repository.keep(file)
        let second = try await repository.keep(file.at(1))
        #expect(try await repository.all().map(\.number).sorted() == ["118/2026", "119/2026", "120/2026"])
        #expect(try await repository.keep(file) == first)
        #expect(try await repository.file(id: second.id)?.file.invoice.number == "119/2026")
        try await repository.delete(id: first.id)
        let reopened = try #require(try await repository.file(id: second.id)?.file)
        #expect(reopened.invoice.number == "119/2026")
        #expect(reopened.data == file.data)
        try await repository.delete(id: second.id)
        let last = try #require(try await repository.all().first)
        #expect(try await repository.file(id: last.id)?.file.invoice.number == "120/2026")
        try await repository.delete(id: last.id)
        #expect(try await repository.all().isEmpty)
    }

    @Test("An invoice that says it was paid is settled from the start")
    func paidAlready() async throws {
        let repository = try repository()
        let kept = try await repository.keep(#require(ExampleEInvoice.file(for: .mexico)))
        #expect(kept.isPaid)
        #expect(try await repository.all().map(\.isOpen) == [false])
    }

    @Test("A received invoice reads like a row: who, which one, how much, and whether it is late")
    func row() async throws {
        let repository = try repository()
        _ = try await repository.keep(file(number: "A-1"))
        let summary = try #require(try await repository.all().first)
        #expect(summary.seller == "Aurora Studio Oy")
        #expect(summary.payable == Money(minorUnits: 12_550, currency: .eur))
        #expect(InvoiceRowModel(summary, today: CalendarDate(year: 2026, month: 6, day: 15)).statusRaw == "awaiting")
        #expect(InvoiceRowModel(summary, today: CalendarDate(year: 2026, month: 6, day: 16)).statusRaw == "overdue")
    }

    @Test("Erasing all data takes the received invoices too")
    func erase() async throws {
        let manager = try DatabaseManager(inMemoryName: UUID().uuidString)
        let repository = ReceivedRepository(dbQueue: manager.dbQueue)
        _ = try await repository.keep(file(number: "A-1"))
        try manager.eraseAllData()
        #expect(try await repository.all().isEmpty)
    }
}
