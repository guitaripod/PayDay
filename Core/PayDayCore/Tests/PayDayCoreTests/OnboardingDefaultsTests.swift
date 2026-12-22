import Testing
import Foundation
@testable import PayDayCore

@Suite("Sample seller recognition")
struct SampleSellerTests {
    @Test("The seeded seller is recognised, including after an untouched re-save")
    func untouchedIsSample() {
        #expect(DemoData.isSampleSeller(DemoData.sampleSeller()))
        var resaved = DemoData.sampleSeller()
        resaved.id = "business"
        resaved.vatID = " fi 1234 5678 "
        resaved.legalName = "Aurora Studio Oy "
        resaved.email = ""
        #expect(DemoData.isSampleSeller(resaved))
    }

    @Test("Changing any identifying field makes it the user's own business",
          arguments: ["legalName", "vatID", "legalRegistrationID", "taxNumber"])
    func editedIsNotSample(_ field: String) {
        var party = DemoData.sampleSeller()
        switch field {
        case "legalName": party.legalName = "Mine"
        case "vatID": party.vatID = "BE0123456789"
        case "legalRegistrationID": party.legalRegistrationID = "0123456789"
        default: party.taxNumber = "30/123/45678"
        }
        #expect(!DemoData.isSampleSeller(party))
    }

    @Test("A changed address is the user's own business")
    func editedAddress() {
        var party = DemoData.sampleSeller()
        party.address.countryCode = "BE"
        #expect(!DemoData.isSampleSeller(party))
    }

    @Test("A blank seller is not the sample")
    func blankIsNotSample() {
        #expect(!DemoData.isSampleSeller(Party(id: "business", legalName: "")))
    }
}

@Suite("Regional defaults")
struct RegionalDefaultsTests {
    @Test("Finland bills in euro at 25.5 % with the EN 16931 profile")
    func finland() {
        let fi = RegionalDefaults.forCountry(" fi ")
        #expect(fi?.countryCode == "FI")
        #expect(fi?.currencyCode == "EUR")
        #expect(fi?.standardVATRatePercent == Decimal(string: "25.5"))
        #expect(fi?.eInvoiceProfile == .en16931)
    }

    @Test("Non-euro member states keep their own currency")
    func nonEuro() {
        #expect(RegionalDefaults.forCountry("PL")?.currencyCode == "PLN")
        #expect(RegionalDefaults.forCountry("SE")?.currencyCode == "SEK")
        #expect(RegionalDefaults.forCountry("HU")?.standardVATRatePercent == 27)
    }

    @Test("Every EU member state and every mandate country has defaults")
    func coversMandates() {
        for code in EInvoicingMandates.unionMemberStates.union(EInvoicingMandates.catalogue.keys) {
            #expect(RegionalDefaults.forCountry(code) != nil, "missing \(code)")
        }
        #expect(RegionalDefaults.supportedCountryCodes == RegionalDefaults.supportedCountryCodes.sorted())
    }

    @Test("A text that names no country has none", arguments: ["", "  ", "Korea", "XX", "EU", "UN", "AQ", "K1"])
    func unknown(_ text: String) {
        #expect(RegionalDefaults.forCountry(text) == nil)
    }

    @Test("A seller anywhere can set up, in their own currency")
    func everyCountry() throws {
        let codes = RegionalDefaults.supportedCountryCodes
        #expect(codes.count > 230)
        for code in codes {
            let defaults = try #require(RegionalDefaults.forCountry(code), "missing \(code)")
            #expect(defaults.currencyCode.count == 3, "\(code)")
            #expect((0...27).contains(defaults.standardVATRatePercent), "\(code)")
        }
    }

    @Test("Each country starts from its own tax, number and way to be paid", arguments: [
        ("KR", "KRW", "10", RegionalDefaults.SalesTax.vat, "사업자등록번호", RegionalDefaults.PaymentStyle.details),
        ("BR", "BRL", "0", .other, "CNPJ / CPF", .pix),
        ("TW", "TWD", "5", .businessTax, "統一編號", .details),
        ("JP", "JPY", "10", .consumptionTax, "登録番号", .details),
        ("US", "USD", "0", .other, "EIN", .details),
        ("AU", "AUD", "10", .acronym("GST"), "ABN", .details),
        ("MX", "MXN", "16", .vat, "RFC", .details),
        ("TR", "TRY", "20", .acronym("KDV"), "VKN", .iban),
    ])
    func abroad(
        _ code: String, _ currency: String, _ rate: String, _ tax: RegionalDefaults.SalesTax, _ number: String,
        _ payment: RegionalDefaults.PaymentStyle
    ) throws {
        let defaults = try #require(RegionalDefaults.forCountry(code))
        #expect(defaults.currencyCode == currency)
        #expect(defaults.standardVATRatePercent == Decimal(string: rate))
        #expect(defaults.salesTax == tax)
        #expect(defaults.businessNumberName == number)
        #expect(defaults.paymentStyle == payment)
        #expect(!RegionalDefaults.isEuropean(code))
    }

    @Test("European sellers keep the VAT ID and the IBAN")
    func european() throws {
        let german = try #require(RegionalDefaults.forCountry("de"))
        #expect(german.salesTax == .vat)
        #expect(german.businessNumberName == nil)
        #expect(german.paymentStyle == .iban)
        #expect(RegionalDefaults.isEuropean("de") && RegionalDefaults.isEuropean(""))
    }

    @Test("A Brazilian number is a CPF or a CNPJ by its length, letters included")
    func brazilianNumber() {
        let brazil = RegionalDefaults.forCountry("BR")
        #expect(brazil?.businessNumberName(for: "123.456.789-09") == "CPF")
        #expect(brazil?.businessNumberName(for: "12.345.678/0001-95") == "CNPJ")
        #expect(brazil?.businessNumberName(for: "12.ABC.345/01DE-35") == "CNPJ")
        #expect(RegionalDefaults.forCountry("KR")?.businessNumberName(for: "123-45-67890") == "사업자등록번호")
    }

    @Test("The e-invoice rules hold for European invoices only")
    func rules() {
        var invoice = DemoData.sampleInvoice()
        #expect(invoice.followsEInvoiceRules)
        invoice.seller.address.countryCode = "KR"
        #expect(!invoice.followsEInvoiceRules)
        #expect(!DemoData.sampleEstimate().followsEInvoiceRules)
    }
}
