import Foundation
import PayDayCore

/// The work of a small renovation business, in the person's own language and at the prices of their country: the example
/// document the app starts with where people come to write one.
enum ExampleTrade {
    enum Job: CaseIterable { case kitchen, bathroom, painting, floor }

    /// A finished document to look at before writing the first one, of the kind people there come for. It names no
    /// seller, so it can't be sent as it is, and its number says what it is.
    static func document(in country: SellerCountry, today: CalendarDate) -> Invoice {
        let currency = Currency(country.defaults?.currencyCode ?? AppSettings.defaultCurrencyCode)
        let rate = country.defaults?.standardVATRatePercent ?? 0
        let isReceipt = country.kinds[0] == .receipt
        return Invoice(
            id: isReceipt ? "example-receipt" : "example-quote", type: country.kinds[0], status: isReceipt ? .paid : .draft, number: number,
            issueDate: today, dueDate: isReceipt ? today : today.adding(days: 14), currency: currency,
            seller: Party(id: "example-seller", legalName: "", address: PostalAddress(line1: "", city: "", postalCode: "", countryCode: country.code)),
            buyer: Party(
                id: "example-client",
                legalName: String(localized: "trade.client", defaultValue: "Jane Doe", comment: "The client on the example document: the name your country uses for a person who stands for anybody, like Erika Mustermann in Germany"),
                address: PostalAddress(line1: "", city: "", postalCode: "", countryCode: country.code)),
            lines: lines(for: .kitchen, in: country, currency: currency, taxRate: rate), paymentMeans: PaymentMeans(method: isReceipt ? .card : .creditTransfer),
            subject: subject(of: .kitchen), paymentTerms: isReceipt ? "" : terms, note: isReceipt ? "" : note)
    }

    /// Whether nobody has made this document their own yet: it is the example, or one by the example business.
    static func isExample(_ document: Invoice) -> Bool {
        document.number == number || DemoData.isSampleSeller(document.seller)
    }

    /// What the example has in place of a number, until it goes out under one of the person's own.
    static var number: String {
        String(localized: "trade.number", defaultValue: "Example", comment: "Shown as the number of the example document a new user finds in the app")
    }

    static func subject(of job: Job) -> String {
        switch job {
        case .kitchen: return String(localized: "trade.kitchen", defaultValue: "Kitchen renovation", comment: "Title of an example quote by a renovation business")
        case .bathroom: return String(localized: "trade.bathroom", defaultValue: "Bathroom renovation", comment: "Title of an example quote by a renovation business")
        case .painting: return String(localized: "trade.painting", defaultValue: "Painting, three rooms", comment: "Title of an example quote by a renovation business")
        case .floor: return String(localized: "trade.floor", defaultValue: "New wooden floor", comment: "Title of an example quote by a renovation business")
        }
    }

    static func lines(for job: Job, in country: SellerCountry, currency: Currency, taxRate: Decimal) -> [LineItem] {
        let work: [(item: Item, quantity: Decimal)]
        switch job {
        case .kitchen: work = [(.removal, 1), (.tiles, 12), (.connections, 1), (.fitting, 16), (.painting, 38)]
        case .bathroom: work = [(.removal, 1), (.tiles, 24), (.connections, 1), (.fitting, 10)]
        case .painting: work = [(.painting, 96)]
        case .floor: work = [(.removal, 1), (.floor, 42)]
        }
        return work.enumerated().map { index, part in
            let isInFeet = country.measuresInFeet && part.item.unit == .squareMetre
            return LineItem(
                id: "l\(index + 1)", name: part.item.name, details: part.item.details(inFeet: isInFeet),
                quantity: isInFeet ? part.quantity * squareFeetPerMetre : part.quantity, unit: isInFeet ? .squareFoot : part.item.unit,
                unitPrice: price(part.item.dollars, in: currency) / (isInFeet ? squareFeetPerMetre : 1),
                vatCategory: .standard, vatRatePercent: taxRate)
        }
    }

    static var note: String { String(localized: "trade.note", defaultValue: "Materials are included. The work takes five days.", comment: "Note on an example quote by a renovation business") }
    static var terms: String { String(localized: "trade.terms", defaultValue: "Half on order, the rest when the work is done.", comment: "Payment terms on an example quote by a renovation business") }

    /// Rounded, so that the numbers of the example stay round.
    private static let squareFeetPerMetre: Decimal = 10

    private enum Item {
        case removal, tiles, connections, fitting, painting, floor

        var name: String {
            switch self {
            case .removal: return String(localized: "trade.removal", defaultValue: "Removal and disposal", comment: "Work on an example quote by a renovation business: taking out the old kitchen or bathroom")
            case .tiles: return String(localized: "trade.tiles", defaultValue: "Wall tiles, laid", comment: "Work on an example quote by a renovation business, priced per square metre")
            case .connections: return String(localized: "trade.connections", defaultValue: "Water and waste connections", comment: "Work on an example quote by a renovation business: plumbing")
            case .fitting: return String(localized: "trade.fitting", defaultValue: "Fitting of cabinets and fixtures", comment: "Work on an example quote by a renovation business, priced per hour")
            case .painting: return String(localized: "trade.wallPaint", defaultValue: "Painting of walls and ceiling", comment: "Work on an example quote by a renovation business, priced per square metre")
            case .floor: return String(localized: "trade.oak", defaultValue: "Oak floor, laid", comment: "Work on an example quote by a renovation business, priced per square metre")
            }
        }

        func details(inFeet: Bool) -> String {
            switch self {
            case .removal: return String(localized: "trade.removal.details", defaultValue: "Old fittings, tiles and waste", comment: "Under Removal and disposal on an example quote: what is taken away")
            case .tiles where inFeet: return String(localized: "trade.tiles.details.inches", defaultValue: "White, 4 × 8 in", comment: "Under Wall tiles on an example quote, where tiles are measured in inches")
            case .tiles: return String(localized: "trade.tiles.details", defaultValue: "White, 10 × 20 cm", comment: "Under Wall tiles on an example quote")
            case .painting: return String(localized: "trade.wallPaint.details", defaultValue: "Two coats", comment: "Under Painting on an example quote")
            case .connections, .fitting, .floor: return ""
            }
        }

        var unit: UnitCode {
            switch self {
            case .removal, .connections: return .lumpSum
            case .tiles, .painting, .floor: return .squareMetre
            case .fitting: return .hour
            }
        }

        var dollars: Double {
            switch self {
            case .removal: return 900
            case .tiles: return 85
            case .connections: return 650
            case .fitting: return 75
            case .painting: return 14
            case .floor: return 95
            }
        }
    }

    /// What an American price comes to in `currency` at the price level of its country, in round numbers.
    private static func price(_ dollars: Double, in currency: Currency) -> Decimal {
        let local = dollars * (priceLevels[currency.code] ?? 1)
        let step = pow(10, floor(log10(local)) - 1)
        return Decimal(string: String(format: "%.3f", (local / step).rounded() * step)) ?? 0
    }

    /// Roughly how much of a currency buys what a dollar buys in the United States.
    private static let priceLevels: [String: Double] = [
        "AED": 2.2, "ARS": 700, "AUD": 1.4, "BDT": 33, "BHD": 0.19, "BOB": 2.6, "BRL": 2.5, "CAD": 1.2, "CHF": 0.95, "CLP": 470,
        "CNY": 3.5, "COP": 1500, "CRC": 330, "CZK": 13, "DKK": 6.6, "DOP": 24, "DZD": 45, "EGP": 9, "EUR": 0.8, "GBP": 0.7,
        "GEL": 1, "GHS": 5, "GTQ": 3.4, "HKD": 5.7, "HNL": 11, "HUF": 190, "IDR": 4900, "ILS": 3.6, "INR": 21, "IQD": 700,
        "ISK": 150, "JOD": 0.3, "JPY": 110, "KES": 45, "KHR": 1500, "KRW": 900, "KWD": 0.18, "KZT": 190, "LAK": 5500, "LBP": 40000,
        "LKR": 90, "MAD": 3.9, "MMK": 900, "MNT": 1200, "MXN": 10, "MYR": 1.5, "NGN": 280, "NIO": 13, "NOK": 9, "NPR": 35,
        "NZD": 1.5, "OMR": 0.2, "PAB": 0.5, "PEN": 1.9, "PHP": 20, "PKR": 70, "PLN": 2, "PYG": 2700, "QAR": 2.3, "RON": 1.9,
        "RSD": 45, "RUB": 30, "RWF": 400, "SAR": 1.9, "SEK": 8.8, "SGD": 1, "THB": 11, "TND": 1, "TRY": 17, "TWD": 20,
        "TZS": 850, "UAH": 12, "UGX": 1300, "UYU": 30, "UZS": 3500, "VND": 7500, "XAF": 220, "XOF": 220, "ZAR": 7.5,
    ]
}
