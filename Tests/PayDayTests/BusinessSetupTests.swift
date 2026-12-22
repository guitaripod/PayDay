import Testing
import UIKit
@testable import PayDay
import PayDayCore

/// The example business seeded on first launch must never read as the user's
/// own, and must never survive onto a document the user delivers.
@Suite("Business setup")
@MainActor
struct BusinessSetupTests {
    @Test("The seeded profile is the demo and is not configured")
    func seededIsDemo() {
        let demo = BusinessProfile.demo()
        #expect(demo.isDemo)
        #expect(!demo.isConfigured)
    }

    @Test("An existing install's demo profile, re-saved untouched through Settings, is still the demo")
    func resavedDemoIsDemo() {
        var resaved = BusinessProfile.demo()
        resaved.paymentMeans.iban = resaved.paymentMeans.normalizedIBAN
        resaved.seller.vatID = resaved.seller.vatID.normalizedVATID
        resaved.defaultVATRatePercent = 24
        #expect(resaved.isDemo)
        #expect(!resaved.isConfigured)
    }

    @Test("Editing the name or the IBAN alone makes it the user's business")
    func partialEditIsConfigured() {
        var renamed = BusinessProfile.demo()
        renamed.seller.legalName = "Studio Lumen BV"
        #expect(renamed.isConfigured)
        var rebanked = BusinessProfile.demo()
        rebanked.paymentMeans.iban = "BE68 5390 0754 7034"
        #expect(rebanked.isConfigured)
    }

    @Test("A blank profile is neither the demo nor configured")
    func blankProfile() {
        #expect(!BusinessProfile().isDemo)
        #expect(!BusinessProfile().isConfigured)
    }

    @Test("Starting in a country takes its currency and tax rate", arguments: [("pl", "PLN", 23.0), ("US", "USD", 0), ("KR", "KRW", 10), ("br", "BRL", 0)])
    func regionalStart(country: String, currency: String, rate: Double) {
        let profile = BusinessProfile.starting(in: country)
        #expect(profile.seller.address.countryCode == country.uppercased())
        #expect(profile.defaultCurrencyCode == currency)
        #expect(profile.defaultVATRatePercent == rate)
        #expect(profile.defaultEInvoiceProfile == .en16931)
    }

    @Test("A place that is no country leaves the currency as it was")
    func unknownStart() {
        #expect(BusinessProfile.starting(in: "ZZ").defaultCurrencyCode == BusinessProfile().defaultCurrencyCode)
    }

    @Test("The business form gives back what it was filled with, in every kind of country", arguments: ["DE", "BR", "KR", "US", "AU"])
    func formRoundTrip(country: String) {
        let form = BusinessFields(host: UIViewController())
        form.choose(country)
        form.name.text = "  Boa Vista  "
        form.number.text = country == "DE" ? "de 123456789" : "12.345.678/0001-95"
        form.street.text = "Rua das Acácias 215"
        form.city.text = "São Paulo"
        form.postalCode.text = "05429-000"
        form.state.text = "SP"
        form.pixKey.text = "contato@boavista.example"
        form.paymentDetails.text = "Banco 001, conta 12345-6"
        var filled = BusinessProfile()
        form.read(into: &filled)
        #expect(filled.seller.legalName == "Boa Vista")
        #expect(filled.seller.vatID == (country == "DE" ? "DE123456789" : ""))
        #expect(filled.seller.taxNumber == (country == "DE" ? "" : "12.345.678/0001-95"))
        #expect(filled.seller.address.region == (["BR", "US", "AU"].contains(country) ? "SP" : ""))
        #expect(filled.paymentMeans.pixKey == (country == "BR" ? "contato@boavista.example" : ""))
        #expect(filled.defaultCurrencyCode == RegionalDefaults.forCountry(country)?.currencyCode)

        let shown = BusinessFields(host: UIViewController())
        shown.show(filled)
        var readBack = filled
        shown.read(into: &readBack)
        #expect(readBack == filled)
    }

    @Test("A sample or seller-less document is held back; the user's own goes out")
    func deliveryGate() {
        #expect(!BusinessSetupGate.canDeliver(DemoData.sampleInvoice()))
        var blank = DemoData.sampleInvoice()
        blank.seller = Party(id: "business", legalName: "  ")
        #expect(!BusinessSetupGate.canDeliver(blank))
        var own = DemoData.sampleInvoice()
        own.seller.legalName = "Studio Lumen BV"
        #expect(BusinessSetupGate.canDeliver(own))
    }

    @Test("Reissuing replaces the example seller and bank account and drops its remittance reference")
    func reissueSample() {
        var profile = BusinessProfile.starting(in: "BE")
        profile.seller.legalName = "Studio Lumen BV"
        profile.paymentMeans = PaymentMeans(iban: "BE68539007547034", accountName: "Studio Lumen BV")
        let reissued = BusinessSetupGate.reissue(DemoData.sampleInvoice(), as: profile)
        #expect(reissued.seller == profile.seller)
        #expect(reissued.paymentMeans.iban == "BE68539007547034")
        #expect(reissued.paymentMeans.remittanceReference.isEmpty)
        #expect(reissued.lines == DemoData.sampleInvoice().lines)
        #expect(BusinessSetupGate.canDeliver(reissued))
    }

    @Test("Reissuing the user's own document keeps its remittance reference")
    func reissueOwn() {
        var invoice = DemoData.sampleInvoice()
        invoice.seller = Party(id: "business", legalName: "Old Name Oy")
        invoice.paymentMeans.remittanceReference = "RF18 0042"
        var profile = BusinessProfile()
        profile.seller.legalName = "New Name Oy"
        #expect(BusinessSetupGate.reissue(invoice, as: profile).paymentMeans.remittanceReference == "RF18 0042")
    }
}
