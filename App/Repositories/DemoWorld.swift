#if DEBUG
import Foundation
import GRDB
import PayDayCore
import MidgarCommerce
import MidgarCore

/// An offline, deterministic renovation business for App Store captures and
/// layout checks: a fictional seller in the device's country with its clients
/// there, its work in the interface language, and quotes, invoices and receipts
/// in every status. Switched on by `PAYDAY_DEMO`; wiped and reseeded in one
/// transaction on every launch, so relaunching can never crash or accumulate.
@MainActor
enum DemoWorld {
    nonisolated static var isActive: Bool { launchValue("PAYDAY_DEMO") != nil }

    /// Whether the App Store's iPad pictures are being taken, which show no card of Midgar's other apps or the bug board.
    nonisolated static var isPosing: Bool { launchValue("PAYDAY_DEMO_POSED") == "1" }

    nonisolated static func launchValue(_ key: String) -> String? {
        ProcessInfo.processInfo.environment[key].flatMap { $0.isEmpty ? nil : $0 }
    }

    static func reseed(dbQueue: DatabaseQueue = DatabaseManager.shared.dbQueue, today: CalendarDate = Format.today()) {
        let world = World(today: today, country: .ofDevice)
        do {
            try dbQueue.write { db in
                for table in ["documents", "clients", "business", "sequences", "received"] {
                    try db.execute(sql: "DELETE FROM \(table)")
                }
                try BusinessRecord(world.profile).insert(db)
                for (index, client) in world.clients.enumerated() {
                    try ClientRecord(client, updatedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))).insert(db)
                }
                for (index, document) in world.documents.enumerated() {
                    try DocumentRecord(document, updatedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(index))).insert(db)
                }
                for (type, next) in World.nextNumbers {
                    try SequenceRecord(NumberSequence(type: type, template: NumberSequence.defaultTemplate(for: type), nextValue: next)).insert(db)
                }
                let received = world.received(launchValue("PAYDAY_DEMO_RECEIVED"))
                for (index, file) in received.enumerated() {
                    var record = ReceivedRecord(file, addedAt: Date(timeIntervalSince1970: 1_700_000_000 - Double(index)))
                    if index == received.count - 1 { record.paidAt = Date(timeIntervalSince1970: 1_700_000_000) }
                    try record.insert(db)
                }
            }
            AppSettings.didSeedDemo = true
            AppSettings.defaultCurrencyCode = world.profile.defaultCurrencyCode
            AppSettings.defaultVATRatePercent = world.profile.defaultVATRatePercent
            DemoBrand.put(on: world.market)
            MidgarLog.info("seeded demo world", category: .db)
        } catch {
            MidgarLog.error("demo world seed failed: \(error)", category: .db)
        }
    }

    /// The seeded document whose number ends in `suffix`, or the newest one of the kind people write first here.
    static func document(numbered suffix: String?, dbQueue: DatabaseQueue = DatabaseManager.shared.dbQueue) -> Invoice? {
        let all = (try? dbQueue.read { db in
            try DocumentRecord.order(Column("issueDate").desc, Column("updatedAt").desc).fetchAll(db).compactMap(\.invoice)
        }) ?? []
        guard let suffix else { return all.first { $0.type == SellerCountry.ofDevice.kinds[0] } }
        return all.first { $0.number.hasSuffix(suffix) }
    }

    /// The seeded client whose name contains `fragment`, or the first one.
    static func client(named fragment: String?, dbQueue: DatabaseQueue = DatabaseManager.shared.dbQueue) -> Party? {
        let all = (try? dbQueue.read { db in
            try ClientRecord.order(Column("name")).fetchAll(db).compactMap(\.party)
        }) ?? []
        guard let fragment else { return all.first }
        return all.first { $0.displayName.localizedCaseInsensitiveContains(fragment) }
    }
}

private struct World {
    let market: DemoMarket
    let profile: BusinessProfile
    let clients: [Party]
    let documents: [Invoice]
    private let suppliers: [EInvoiceFile]
    private let changedAccount: EInvoiceFile?

    static let nextNumbers: [(DocumentType, Int)] = [(.invoice, 54), (.estimate, 19), (.receipt, 13)]

    init(today: CalendarDate, country: SellerCountry) {
        let market = DemoMarket.forRegion(country.code)
        let home = SellerCountry(market.country)
        let currency = Currency(home.defaults?.currencyCode ?? "EUR"), rate = home.defaults?.standardVATRatePercent ?? 0
        self.market = market
        clients = market.clients
        documents = Self.jobs.map { $0.document(for: market, in: home, currency: currency, taxRate: rate, today: today) }
        let received = EInvoiceMarket(region: country.code)
        suppliers = Supplier.files(for: market.seller, in: received, today: today)
        changedAccount = Supplier.changedAccount(for: market.seller, in: received, today: today)
        profile = BusinessProfile(
            seller: market.seller, defaultCurrencyCode: currency.code,
            defaultVATRatePercent: NSDecimalNumber(decimal: rate).doubleValue, defaultPaymentTermDays: 14,
            defaultEInvoiceProfile: .en16931, paymentMeans: market.payment)
    }

    /// The e-invoices suppliers sent: none of them for `none`, and for `changed` one more that asks for payment to
    /// another bank account than its sender's last.
    func received(_ choice: String?) -> [EInvoiceFile] {
        switch choice {
        case "none": []
        case "changed": [changedAccount].compactMap(\.self) + suppliers
        default: suppliers
        }
    }

    private struct Job {
        let type: DocumentType
        let number: Int
        let status: DocumentStatus
        let client: Int
        let work: ExampleTrade.Job
        let daysAgo: Int
        var termDays = 14
        var prepaidShare: Decimal = 0
        var paidWith = PaymentMeans.Method.creditTransfer
        /// The number of the invoice a receipt settles.
        var settles = ""

        func document(for market: DemoMarket, in home: SellerCountry, currency: Currency, taxRate: Decimal, today: CalendarDate) -> Invoice {
            let issued = today.adding(days: -daysAgo)
            let prefix = NumberSequence.defaultTemplate(for: type).prefix(4)
            var payment = market.payment
            payment.method = paidWith
            var document = Invoice(
                id: "demo-\(type.rawValue)-\(number)", type: type, status: status,
                number: prefix + String(format: "%04d-%04d", issued.year, number), issueDate: issued,
                dueDate: issued.adding(days: type == .receipt ? 0 : termDays), currency: currency, seller: market.seller,
                buyer: market.clients[client], lines: ExampleTrade.lines(for: work, in: home, currency: currency, taxRate: taxRate), paymentMeans: payment,
                subject: ExampleTrade.subject(of: work), paymentTerms: type == .estimate ? ExampleTrade.terms : "",
                note: type == .estimate ? ExampleTrade.note : "",
                precedingInvoiceNumber: settles.isEmpty ? "" : "INV-\(issued.year)-\(settles)")
            if prepaidShare > 0 {
                let payable = document.totals().summary.payableAmount.minorUnits
                document.prepaidMinorUnits = NSDecimalNumber(decimal: Decimal(payable) * prepaidShare).intValue
            }
            return document
        }
    }

    private static let jobs: [Job] = [
        Job(type: .estimate, number: 18, status: .sent, client: 0, work: .kitchen, daysAgo: 0),
        Job(type: .estimate, number: 17, status: .accepted, client: 2, work: .painting, daysAgo: 2),
        Job(type: .estimate, number: 16, status: .sent, client: 6, work: .bathroom, daysAgo: 3),
        Job(type: .estimate, number: 15, status: .draft, client: 1, work: .floor, daysAgo: 5),
        Job(type: .estimate, number: 14, status: .accepted, client: 5, work: .floor, daysAgo: 8),
        Job(type: .estimate, number: 13, status: .declined, client: 3, work: .kitchen, daysAgo: 12),
        Job(type: .estimate, number: 12, status: .accepted, client: 7, work: .painting, daysAgo: 15),
        Job(type: .invoice, number: 53, status: .sent, client: 0, work: .kitchen, daysAgo: 1, prepaidShare: 0.5),
        Job(type: .invoice, number: 52, status: .sent, client: 5, work: .floor, daysAgo: 2),
        Job(type: .invoice, number: 51, status: .draft, client: 7, work: .painting, daysAgo: 3),
        Job(type: .invoice, number: 50, status: .paid, client: 2, work: .bathroom, daysAgo: 10),
        Job(type: .invoice, number: 49, status: .overdue, client: 4, work: .painting, daysAgo: 21),
        Job(type: .invoice, number: 48, status: .paid, client: 1, work: .kitchen, daysAgo: 28),
        Job(type: .invoice, number: 47, status: .paid, client: 6, work: .floor, daysAgo: 35),
        Job(type: .invoice, number: 44, status: .overdue, client: 3, work: .bathroom, daysAgo: 40),
        Job(type: .invoice, number: 43, status: .paid, client: 4, work: .bathroom, daysAgo: 52),
        Job(type: .receipt, number: 12, status: .paid, client: 2, work: .bathroom, daysAgo: 4, paidWith: .card, settles: "0050"),
        Job(type: .receipt, number: 11, status: .paid, client: 1, work: .kitchen, daysAgo: 19, settles: "0048"),
        Job(type: .receipt, number: 10, status: .paid, client: 6, work: .floor, daysAgo: 30, paidWith: .cash, settles: "0047"),
        Job(type: .receipt, number: 9, status: .paid, client: 4, work: .bathroom, daysAgo: 44, settles: "0043"),
    ]
}

/// The e-invoices the demo business was sent: a carpenter's in the format of the country, and two that a program made.
private struct Supplier {
    let number: String
    let name: String
    let street: String
    let postalCode: String
    let city: String
    let vatID: String
    let item: String
    let price: Decimal
    let daysAgo: Int

    static func files(for buyer: Party, in market: EInvoiceMarket, today: CalendarDate) -> [EInvoiceFile] {
        let carpenter = market == .germany || market == .other
            ? ExampleEInvoice.file(from: .holm, to: buyer, today: today) : ExampleEInvoice.file(for: market, today: today)
        let land = Land.of(market)
        return ([carpenter] + land.suppliers.map { $0.file(for: buyer, in: land, today: today) }).compactMap(\.self)
    }

    /// A newer invoice from the first of them, `4602`, that asks for payment to another bank account than before.
    static func changedAccount(for buyer: Party, in market: EInvoiceMarket, today: CalendarDate) -> EInvoiceFile? {
        var land = Land.of(market)
        guard let first = land.suppliers.first, !land.otherIBAN.isEmpty else { return nil }
        land.iban = land.otherIBAN
        return Supplier(
            number: "4602", name: first.name, street: first.street, postalCode: first.postalCode, city: first.city, vatID: first.vatID,
            item: first.item, price: first.price, daysAgo: 1).file(for: buyer, in: land, today: today)
    }

    private struct Land {
        let country: String
        let currency: Currency
        let vatRate: Decimal
        var iban: String
        /// Another account that passes the checksum, for the invoice that asks for payment somewhere new.
        let otherIBAN: String
        let bic: String
        let suppliers: [Supplier]

        static func of(_ market: EInvoiceMarket) -> Land {
            switch market {
            case .italy:
                return Land(country: "IT", currency: .eur, vatRate: 22, iban: "IT60 X054 2811 1010 0000 0123 456", otherIBAN: "IT64 X054 2811 1010 0000 0987 654", bic: "BCITITMM", suppliers: [
                    .init(number: "417", name: "Luce Noleggi S.r.l.", street: "Via Emilia Ponente 88", postalCode: "40138", city: "Bologna", vatID: "IT02345678901", item: "Softbox, 2 pz.", price: 340, daysAgo: 18),
                    .init(number: "210", name: "Cartiera Brenta S.r.l.", street: "Via San Marco 41", postalCode: "35131", city: "Padova", vatID: "IT03456789012", item: "Biglietti da visita, 500 pz.", price: 129, daysAgo: 41),
                ])
            case .france:
                return Land(country: "FR", currency: .eur, vatRate: 20, iban: "FR76 3000 6000 0112 3456 7890 189", otherIBAN: "FR14 2004 1010 0505 0001 3M02 606", bic: "AGRIFRPP", suppliers: [
                    .init(number: "4417", name: "Lumière Location SAS", street: "22 rue de Créqui", postalCode: "69003", city: "Lyon", vatID: "FR00000000417", item: "Softbox, 2 pièces", price: 340, daysAgo: 18),
                    .init(number: "2210", name: "Papeterie Brunet SARL", street: "9 cours Berriat", postalCode: "38000", city: "Grenoble", vatID: "FR00000000210", item: "Cartes de visite, 500 ex.", price: 129, daysAgo: 41),
                ])
            case .poland:
                return Land(country: "PL", currency: Currency("PLN"), vatRate: 23, iban: "PL61 1090 1014 0000 0712 1981 2874", otherIBAN: "PL27 1140 2004 0000 3002 0135 5387", bic: "WBKPPLPP", suppliers: [
                    .init(number: "FV/4417", name: "Światło Rental Sp. z o.o.", street: "ul. Zwierzyniecka 14", postalCode: "30-302", city: "Kraków", vatID: "PL0000004417", item: "Softbox, 2 szt.", price: 1460, daysAgo: 18),
                    .init(number: "FV/2210", name: "Papiernia Brzoza Sp. z o.o.", street: "ul. Hetmańska 60", postalCode: "61-131", city: "Poznań", vatID: "PL0000002210", item: "Wizytówki, 500 szt.", price: 550, daysAgo: 41),
                ])
            case .mexico:
                return Land(country: "MX", currency: Currency("MXN"), vatRate: 16, iban: "", otherIBAN: "", bic: "", suppliers: [
                    .init(number: "B 4417", name: "LUZ RENTA DE EQUIPO", street: "Calle Durango 210", postalCode: "06700", city: "Ciudad de México", vatID: "", item: "Softbox, 2 piezas", price: 6800, daysAgo: 18),
                    .init(number: "F 2210", name: "PAPELERA BRENES", street: "Calle Reforma 507", postalCode: "68000", city: "Oaxaca", vatID: "", item: "Tarjetas de presentación, 500 piezas", price: 2600, daysAgo: 41),
                ])
            case .peppol:
                return Land(country: "BE", currency: .eur, vatRate: 21, iban: "BE68 5390 0754 7034", otherIBAN: "BE71 0961 2345 6769", bic: "GKCCBEBB", suppliers: [
                    .init(number: "4417", name: "Lichtpunt Verhuur BV", street: "Dok-Noord 5", postalCode: "9000", city: "Gent", vatID: "BE0000004417", item: "Softbox, 2 stuks", price: 340, daysAgo: 18),
                    .init(number: "2210", name: "Papierhandel Brems BV", street: "Plantin en Moretuslei 112", postalCode: "2018", city: "Antwerpen", vatID: "BE0000002210", item: "Visitekaartjes, 500 stuks", price: 129, daysAgo: 41),
                ])
            case .germany, .other:
                return Land(country: "DE", currency: .eur, vatRate: 19, iban: "DE89 3704 0044 0532 0130 00", otherIBAN: "DE02 1203 0000 0000 2020 51", bic: "COBADEFFXXX", suppliers: [
                    .init(number: "4417", name: "Lichtwerk Studioverleih GmbH", street: "Brooktorkai 11", postalCode: "20457", city: "Hamburg", vatID: "DE811204775", item: "Softbox, 2 Stk.", price: 340, daysAgo: 18),
                    .init(number: "2210", name: "Papierhaus Brenner KG", street: "Käthe-Kollwitz-Straße 36", postalCode: "04109", city: "Leipzig", vatID: "DE293847561", item: "Visitenkarten, 500 Stk.", price: 129, daysAgo: 41),
                ])
            }
        }
    }

    private func file(for buyer: Party, in land: Land, today: CalendarDate) -> EInvoiceFile? {
        let issued = today.adding(days: -daysAgo)
        let host = name.lowercased().prefix { $0.isASCII && $0.isLetter }
        let seller = Party(
            id: "supplier-\(number)", legalName: name, email: "office@\(host).example",
            address: PostalAddress(line1: street, city: city, postalCode: postalCode, countryCode: land.country), vatID: vatID)
        let invoice = Invoice(
            id: number, type: .invoice, status: .sent, number: "\(issued.year)-\(number)", issueDate: issued,
            dueDate: issued.adding(days: 14), currency: land.currency, seller: seller, buyer: buyer,
            lines: [LineItem(id: "1", name: item, quantity: 1, unit: .piece, unitPrice: price, vatCategory: .standard, vatRatePercent: land.vatRate)],
            paymentMeans: PaymentMeans(method: .creditTransfer, iban: land.iban, bic: land.bic, accountName: name),
            buyerReference: "04011000-12345-34")
        guard let xml = try? CIIInvoiceWriter(profile: .en16931).xml(for: invoice) else { return nil }
        return try? EInvoiceFile(data: Data(xml.utf8), name: "\(number).xml")
    }
}

/// A store whose owner has Pro and which sells nothing, so what Pro adds can be tried on every screen without a purchase.
struct DemoProStore: ProStoring {
    func isEntitled(to name: String) async -> Bool { true }
    func purchase(_ productID: String) async throws -> MidgarPurchaseResult { .cancelled }
    func restore() async throws {}
    func refresh() async {}
    func events() async -> AsyncStream<MidgarStoreEvent> { AsyncStream { $0.finish() } }
}
#endif
