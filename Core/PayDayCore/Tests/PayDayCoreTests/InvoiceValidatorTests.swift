import Testing
import Foundation
@testable import PayDayCore

@Suite("EN 16931 validator")
struct InvoiceValidatorTests {
    @Test("Both sample invoices are compliant")
    func samplesPass() {
        #expect(InvoiceValidator.isCompliant(DemoData.sampleInvoice()))
        #expect(InvoiceValidator.isCompliant(DemoData.sampleIntraCommunityInvoice()))
    }

    @Test("Missing invoice number fails BR-02")
    func missingNumber() {
        var doc = DemoData.sampleInvoice()
        doc.number = ""
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-02" && $0.severity == .error })
        #expect(!InvoiceValidator.isCompliant(doc))
    }

    @Test("Standard rate without seller VAT fails BR-S-02")
    func standardNeedsSellerVAT() {
        var doc = DemoData.sampleInvoice()
        doc.seller.vatID = ""
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-S-02" && $0.severity == .error })
    }

    @Test("Standard rate must be greater than zero")
    func standardNeedsPositiveRate() {
        var doc = DemoData.sampleInvoice()
        doc.lines = doc.lines.map {
            var l = $0; l.vatRatePercent = 0; return l
        }
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-S-05" && $0.severity == .error })
    }

    @Test("Intra-community requires both VAT identifiers")
    func intraCommunityNeedsBothVAT() {
        var doc = DemoData.sampleIntraCommunityInvoice()
        doc.buyer.vatID = ""
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-K-03" && $0.severity == .error })
    }

    @Test("Missing country code fails BR-09 / BR-11")
    func missingCountry() {
        var doc = DemoData.sampleInvoice()
        doc.seller.address.countryCode = ""
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-09" && $0.severity == .error })
    }

    @Test("Due date before issue date is a warning, not a block")
    func dueBeforeIssue() {
        var doc = DemoData.sampleInvoice()
        doc.dueDate = CalendarDate(year: 2026, month: 5, day: 1)
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-CO-25" && $0.severity == .warning })
        #expect(InvoiceValidator.isCompliant(doc))
    }

    @Test("Seller with no VAT id, registration or tax number fails BR-CO-26")
    func sellerMustBeIdentifiable() {
        var doc = DemoData.sampleInvoice()
        doc.seller.vatID = ""
        doc.seller.legalRegistrationID = ""
        let issues = InvoiceValidator.validate(doc)
        #expect(issues.contains { $0.rule == "BR-CO-26" && $0.severity == .error })
        #expect(!InvoiceValidator.isCompliant(doc))
    }

    @Test("A seller with only a tax number is identifiable and may charge standard VAT")
    func taxNumberIdentifiesSeller() {
        var doc = DemoData.sampleInvoice()
        doc.seller.vatID = ""
        doc.seller.legalRegistrationID = ""
        doc.seller.taxNumber = "30/123/45678"
        let issues = InvoiceValidator.validate(doc)
        #expect(!issues.contains { $0.rule == "BR-CO-26" || $0.rule == "BR-S-02" })
        #expect(InvoiceValidator.isCompliant(doc))
    }

    @Test("A missing buyer reference is fine in EN 16931 and blocks XRechnung (BR-DE-15)")
    func buyerReferenceOnlyForXRechnung() {
        var doc = GermanSamples.standard()
        doc.buyerReference = ""
        #expect(InvoiceValidator.isCompliant(doc))
        let issues = InvoiceValidator.validate(doc, profile: .xrechnung)
        #expect(issues.contains { $0.rule == "BR-DE-15" && $0.severity == .error })
    }

    @Test("XRechnung needs the seller contact, both addresses and an IBAN for a transfer")
    func xrechnungContactAndAddresses() {
        var doc = GermanSamples.standard()
        doc.seller.contactName = ""
        doc.seller.phone = "12"
        doc.seller.email = "nobody"
        doc.seller.address.city = ""
        doc.seller.address.postalCode = ""
        doc.buyer.address.city = ""
        doc.buyer.address.postalCode = ""
        doc.paymentMeans.iban = ""
        let rules = Set(InvoiceValidator.validate(doc, profile: .xrechnung).map(\.rule))
        for rule in ["BR-DE-1", "BR-DE-3", "BR-DE-4", "BR-DE-5", "BR-DE-6", "BR-DE-7", "BR-DE-8", "BR-DE-9"] {
            #expect(rules.contains(rule), "\(rule)")
        }
        #expect(InvoiceValidator.isCompliant(doc))
    }

    @Test("XRechnung refuses a direct debit without its SEPA mandate")
    func xrechnungDirectDebit() {
        var doc = GermanSamples.standard()
        doc.paymentMeans.method = .directDebit
        #expect(!InvoiceValidator.isCompliant(doc, profile: .xrechnung))
    }

    @Test("A line outside the scope of VAT forbids VAT identifiers (BR-O-02)")
    func outsideScopeWithoutVATIDs() {
        var doc = GermanSamples.outsideScope()
        #expect(InvoiceValidator.isCompliant(doc))
        doc.buyer.vatID = "DE987654321"
        #expect(InvoiceValidator.validate(doc).contains { $0.rule == "BR-O-02" })
    }
}
