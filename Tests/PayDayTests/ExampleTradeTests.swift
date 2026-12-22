import Testing
import Foundation
import GRDB
@testable import PayDay
import PayDayCore

@Suite("The example a new user finds")
@MainActor
struct ExampleTradeTests {
    private let today = CalendarDate(year: 2026, month: 12, day: 22)

    @Test("Every country gets an example of what people there come to write, in its own currency with round prices and a sum above zero")
    func everyCountry() {
        for code in RegionalDefaults.supportedCountryCodes {
            let country = SellerCountry(code)
            let example = ExampleTrade.document(in: country, today: today)
            #expect(example.type == country.kinds[0], "\(code)")
            #expect(example.currency.code == country.defaults?.currencyCode, "\(code)")
            #expect(example.lines.count == 5 && example.lines.allSatisfy { $0.unitPrice > 0 && $0.vatRatePercent == country.defaults?.standardVATRatePercent }, "\(code)")
            #expect(example.totals().summary.payableAmount.minorUnits > 0, "\(code)")
            #expect(ExampleTrade.isExample(example) && !BusinessSetupGate.canDeliver(example), "\(code)")
        }
    }

    @Test("Receipts lead where most people look for one, quotes elsewhere outside Europe and invoices in it", arguments: [
        ("US", DocumentType.receipt), ("JP", .receipt), ("AU", .receipt), ("BR", .estimate), ("KR", .estimate), ("IN", .estimate), ("DE", .invoice), ("GB", .invoice),
    ])
    func order(country: String, first: DocumentType) {
        let kinds = SellerCountry(country).kinds
        #expect(kinds[0] == first)
        #expect(Set(kinds) == [.receipt, .estimate, .invoice])
    }

    @Test("The example receipt is paid and asks for nothing more")
    func exampleReceipt() {
        let receipt = ExampleTrade.document(in: SellerCountry("US"), today: today)
        #expect(receipt.status == .paid && receipt.paymentMeans.method == .card)
        #expect(receipt.dueDate == today && receipt.paymentTerms.isEmpty && receipt.note.isEmpty)
    }

    @Test("Where builders measure in feet the walls do too, for the same money")
    func feet() {
        let metres = ExampleTrade.lines(for: .kitchen, in: SellerCountry("AU"), currency: Currency("USD"), taxRate: 0)
        let feet = ExampleTrade.lines(for: .kitchen, in: SellerCountry("US"), currency: Currency("USD"), taxRate: 0)
        #expect(metres.map(\.unit) == [.lumpSum, .squareMetre, .lumpSum, .hour, .squareMetre])
        #expect(feet.map(\.unit) == [.lumpSum, .squareFoot, .lumpSum, .hour, .squareFoot])
        #expect(zip(metres, feet).allSatisfy { $0.quantity * $0.unitPrice == $1.quantity * $1.unitPrice })
        #expect(feet[1].details != metres[1].details)
    }

    @Test("Outside Europe the app starts with one example and no invented business, in Europe with the example studio", arguments: [("KR", 1), ("US", 1), ("DE", 3)])
    func seeding(country: String, documents: Int) async throws {
        let database = try DatabaseManager(inMemoryName: UUID().uuidString).dbQueue
        let seeded = AppSettings.didSeedDemo
        defer { AppSettings.didSeedDemo = seeded }
        AppSettings.didSeedDemo = false
        DemoSeeder.seedIfNeeded(dbQueue: database, country: SellerCountry(country), today: today)
        let stored = try await InvoiceRepository(dbQueue: database).all()
        #expect(stored.count == documents)
        #expect(stored.allSatisfy(ExampleTrade.isExample))
        #expect(stored.allSatisfy { $0.issueDate <= today && $0.issueDate.days(until: today) < 10 })
        let business = try await BusinessRepository(dbQueue: database).load()
        #expect(!business.isConfigured)
        #expect(business.isDemo == (country == "DE"))

        DemoSeeder.seedIfNeeded(dbQueue: database, country: SellerCountry(country), today: today)
        #expect(try await InvoiceRepository(dbQueue: database).all().count == documents)
    }

    @Test("A search finds a country by a part of its name and lists it once")
    func search() {
        let brazil = ChoiceListViewController.Choice(id: "BR", title: "Brazil"), korea = ChoiceListViewController.Choice(id: "KR", title: "South Korea")
        let real = ChoiceListViewController.Choice(id: "BRL", title: "Brazilian Real", detail: "BRL")
        let groups = [[brazil], [brazil, korea]]
        #expect(ChoiceListViewController.matches(for: "kor", in: groups).map(\.id) == ["KR"])
        #expect(ChoiceListViewController.matches(for: "bra", in: groups).map(\.id) == ["BR"])
        #expect(ChoiceListViewController.matches(for: "brl", in: [[real]]).map(\.id) == ["BRL"])
        #expect(ChoiceListViewController.matches(for: "xyz", in: groups).isEmpty)
    }
}
