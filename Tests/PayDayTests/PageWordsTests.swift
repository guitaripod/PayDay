import Testing
import Foundation
@testable import PayDay
import PayDayCore

/// The words a page is made of: counted units in every language, sums written out, states and addresses.
@Suite("Words on the page")
struct PageWordsTests {
    private static let units = ["piece", "set", "box", "hour", "day", "week", "month", "lumpSum", "word"]
    private static let languages = Bundle.main.localizations.filter { $0 != "Base" }.sorted()

    @Test("How much of something reads as a person writes it")
    func quantity() {
        #expect(Localized.quantity(1, .hour) == "1 hour")
        #expect(Localized.quantity(16, .hour) == "16 hours")
        #expect(Localized.quantity(Decimal(string: "1.5")!, .hour) == "\(DecimalInput.text(Decimal(string: "1.5")!)) hours")
        #expect(Localized.quantity(1, .lumpSum) == "1 lump sum")
        #expect(Localized.quantity(38, .squareMetre) == "38 m²")
        #expect(Localized.quantity(3, .litre) == "3 L")
    }

    @Test("Every language counts every unit without leaving a placeholder behind")
    func quantityInEveryLanguage() throws {
        #expect(Self.languages.count == 17)
        for language in Self.languages {
            let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init))
            for unit in Self.units {
                let format = bundle.localizedString(forKey: "quantity.\(unit)", value: nil, table: nil)
                for (text, count) in [("1", 1), ("2", 2), ("5", 5), ("1.5", 0), ("21", 21)] {
                    let words = String(format: format, locale: Locale(identifier: language), text, count)
                    let rest = words.dropFirst(text.count).trimmingCharacters(in: .whitespaces)
                    #expect(words.hasPrefix(text) && !rest.isEmpty && !rest.contains("%") && !rest.contains("@"), "\(language) \(unit): \(words)")
                    #expect(rest.rangeOfCharacter(from: .decimalDigits) == nil, "\(language) \(unit): \(words)")
                }
            }
        }
    }

    @Test("Polish and German count as their speakers do")
    func plurals() throws {
        func words(_ language: String, _ unit: String, _ count: Int) throws -> String {
            let bundle = try #require(Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init))
            return String(format: bundle.localizedString(forKey: "quantity.\(unit)", value: nil, table: nil), locale: Locale(identifier: language), "\(count)", count)
        }
        #expect(try words("de", "day", 1) == "1 Tag")
        #expect(try words("de", "day", 3) == "3 Tage")
        #expect(try words("pl", "word", 1) == "1 słowo")
        #expect(try words("pl", "word", 3) == "3 słowa")
        #expect(try words("pl", "word", 5) == "5 słów")
        #expect(try words("ko", "hour", 16) == "16시간")
        #expect(try words("ja", "lumpSum", 1) == "1式")
    }

    @Test("A fraction takes the plural of the number it is nearest to in speech")
    func pluralCount() {
        #expect(Localized.pluralCount(1) == 1)
        #expect(Localized.pluralCount(Decimal(string: "0.5")!) == 0)
        #expect(Localized.pluralCount(Decimal(string: "1.5")!) == 0)
        #expect(Localized.pluralCount(Decimal(string: "2.5")!) == 2)
        #expect(Localized.pluralCount(40) == 40)
    }

    @Test("A receipt's state is how it was paid, and a quote that was sent has its own word")
    func states() {
        var document = DemoData.sampleInvoice()
        document.type = .receipt
        document.status = .paid
        document.paymentMeans.method = .cash
        #expect(Localized.state(of: document) == "Cash")
        document.paymentMeans.method = .other
        #expect(Localized.state(of: document) == "Received")
        document.type = .estimate
        document.status = .sent
        #expect(Localized.state(of: document) == "Sent")
        document.type = .invoice
        document.status = .overdue
        #expect(Localized.state(of: document) == Localized.name(.overdue))
    }

    @Test("A Brazilian receipt spells its sum", arguments: [
        (150000, "mil e quinhentos reais"), (100, "um real"), (50, "cinquenta centavos"), (1, "um centavo"),
        (200000000, "dois milhões de reais"), (107900, "mil e setenta e nove reais"), (201, "dois reais e um centavo"),
    ])
    func reais(centavos: Int, words: String) {
        #expect(AmountInWords.text(Money(minorUnits: centavos, currency: Currency("BRL")), on: .receipt) == words)
    }

    @Test("A Korean quote and receipt spell theirs, and nothing else does")
    func won() {
        let sum = Money(minorUnits: 1500000, currency: Currency("KRW"))
        #expect(AmountInWords.text(sum, on: .estimate) == "일금 백오십만원정")
        #expect(AmountInWords.text(sum, on: .receipt) == "일금 백오십만원정")
        #expect(AmountInWords.text(sum, on: .invoice) == nil)
        #expect(AmountInWords.text(Money(minorUnits: 150000, currency: Currency("BRL")), on: .estimate) == nil)
        #expect(AmountInWords.text(Money(minorUnits: 150000, currency: .eur), on: .receipt) == nil)
        #expect(AmountInWords.text(Money(minorUnits: -100, currency: Currency("KRW")), on: .receipt) == nil)
    }

    @Test("An address stands in one line in its own country's order, and none says so")
    func addressLine() {
        let paulista = PostalAddress(line1: "Rua Harmonia 320", city: "São Paulo", postalCode: "05435-000", region: "SP", countryCode: "BR")
        let line = Format.addressLine(paulista) ?? ""
        #expect(line.hasPrefix("Rua Harmonia 320, ") && line.contains("São Paulo") && line.contains("05435-000") && !line.contains("\n"))
        let mapo = PostalAddress(line1: "마포구 성미산로 88", city: "서울특별시", postalCode: "03985", countryCode: "KR")
        let run = Format.addressLine(mapo) ?? ""
        #expect(run.contains("서울특별시 마포구 성미산로 88") && !run.contains(",") && !run.contains("\n"))
        #expect(Format.addressLine(PostalAddress(line1: "", city: " ", postalCode: "", countryCode: "BR")) == nil)
    }

    @Test("A unit price keeps the decimals it has, up to four, and a won has none")
    func unitPrice() {
        let english = Locale(identifier: "en_US")
        #expect(Format.unitPrice(Decimal(string: "0.0125")!, currency: Currency("USD"), locale: english) == "$0.0125")
        #expect(Format.unitPrice(8, currency: Currency("USD"), locale: english) == "$8.00")
        #expect(Format.unitPrice(77000, currency: Currency("KRW"), locale: english) == "₩77,000")
    }
}

@Suite("What Pro is, country by country")
struct PaywallPitchTests {
    @Test("Europe is offered e-invoices, everyone else a page of their own", arguments: ["DE", "IT", "PL", "GB"])
    func europe(country: String) {
        let pitch = PaywallPitch(country: SellerCountry(country))
        #expect(pitch.reasons.count == 3)
        #expect(pitch.reasons.contains { $0.title.contains("ZUGFeRD") })
    }

    @Test("No page outside Europe is sold with a European file format", arguments: ["BR", "KR", "TW", "JP", "US", "MX", "AU"])
    func elsewhere(country: String) {
        let pitch = PaywallPitch(country: SellerCountry(country))
        let words = ([pitch.headline, pitch.summary] + pitch.reasons.flatMap { [$0.title, $0.detail] }).joined(separator: " ")
        #expect(pitch.reasons.count == 2)
        for name in ["ZUGFeRD", "XRechnung", "EN 16931", "VAT"] { #expect(!words.contains(name)) }
    }
}
