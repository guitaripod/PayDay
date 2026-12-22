import Foundation
import Testing
@testable import PayDayCore

@Suite("Reading e-invoices")
struct EInvoiceReaderTests {
    private func read(_ xml: String, isEmbedded: Bool = false) throws -> ReceivedInvoice {
        try EInvoiceReader.read(Data(xml.utf8), isEmbedded: isEmbedded)
    }

    @Test("What Pay Day writes, it reads back: parties, lines, amounts, dates and payment",
          arguments: EInvoiceSampleExportTests.profiles)
    func roundTrip(profile: EInvoiceProfile) throws {
        for sample in GermanSamples.all() {
            let written = sample.invoice
            let received = try read(CIIInvoiceWriter(profile: profile).xml(for: written))
            let totals = written.totals()
            #expect(received.syntax == .cii, "\(sample.name)")
            #expect(received.number == written.number)
            #expect(received.kind == (written.type == .creditNote ? .creditNote : .invoice))
            #expect(received.issueDate == written.issueDate)
            #expect(received.seller.name == written.seller.legalName)
            #expect(received.seller.vatID == written.seller.vatID.normalizedVATID)
            #expect(received.seller.taxNumber == written.seller.taxNumber)
            #expect(received.buyer.name == written.buyer.legalName)
            #expect(received.buyer.city == written.buyer.address.city)
            #expect(received.buyer.addressLines == [written.buyer.address.line1])
            #expect(received.references.buyer == written.buyerReference)
            #expect(received.lines.map(\.name) == written.lines.map(\.name))
            #expect(received.lines.map(\.quantity) == written.lines.map(\.quantity))
            #expect(received.lines.map(\.vatCategory) == written.lines.map(\.vatCategory))
            #expect(received.totals.payable == totals.summary.payableAmount)
            #expect(received.totals.net == totals.summary.taxExclusiveTotal)
            #expect(received.totals.tax == totals.summary.taxTotal)
            #expect(received.transfer?.iban ?? "" == (written.paymentMeans.method == .creditTransfer ? written.paymentMeans.normalizedIBAN : ""))
            #expect(received.findings.isEmpty, "\(sample.name): \(received.findings)")
        }
    }

    @Test("A UBL XRechnung with a discount for early payment, a sub-total per rate and an attachment")
    func ubl() throws {
        let invoice = try read(Self.ublInvoice)
        #expect(invoice.syntax == .ubl)
        #expect(invoice.format == .xrechnung(version: "3.0"))
        #expect(invoice.format.name == "XRechnung 3.0")
        #expect(invoice.kind == .invoice)
        #expect(invoice.number == "R-2027/18")
        #expect(invoice.dueDate == CalendarDate(year: 2027, month: 2, day: 3))
        #expect(invoice.seller.name == "Tischlerei Holm e.K.")
        #expect(try read(Self.ublInvoice.replacingOccurrences(of: "Tischlerei Holm", with: "Tischlerei\n      Holm")).seller.name
            == "Tischlerei Holm e.K.")
        #expect(invoice.seller.vatID == "DE136695976")
        #expect(invoice.seller.taxNumber == "12/345/67890")
        #expect(invoice.seller.email == "buero@holm.example")
        #expect(invoice.seller.postalLines == ["Werftweg 3", "24103 Kiel"])
        #expect(invoice.lines.count == 2)
        #expect(invoice.lines[0].quantity == Decimal(string: "7.5"))
        #expect(invoice.lines[0].unitCode == "HUR")
        #expect(invoice.lines[1].priceQuantity == 100)
        #expect(invoice.taxes.map(\.rate) == [19, 7])
        #expect(invoice.totals.payable == Money(minorUnits: 60_214, currency: .eur))
        #expect(invoice.terms == "Zahlbar bis 3. Februar 2027.")
        #expect(invoice.earlyPayments == [.init(days: 14, percent: 2, base: nil)])
        #expect(invoice.payable(with: invoice.earlyPayments[0]) == Money(minorUnits: 59_010, currency: .eur))
        #expect(invoice.lastDay(of: invoice.earlyPayments[0]) == CalendarDate(year: 2027, month: 1, day: 18))
        #expect(invoice.attachments.map(\.fileName) == ["stunden.csv"])
        #expect(invoice.attachments[0].data == Data("Tag;Stunden\n".utf8))
        #expect(invoice.findings.isEmpty)
    }

    @Test("A UBL credit note is money back, however it is written")
    func creditNote() throws {
        let xml = Self.ublInvoice
            .replacingOccurrences(of: "<Invoice ", with: "<CreditNote ").replacingOccurrences(of: "</Invoice>", with: "</CreditNote>")
            .replacingOccurrences(of: "InvoiceTypeCode>380", with: "CreditNoteTypeCode>381")
            .replacingOccurrences(of: "</cbc:InvoiceTypeCode>", with: "</cbc:CreditNoteTypeCode>")
            .replacingOccurrences(of: "InvoiceLine>", with: "CreditNoteLine>")
            .replacingOccurrences(of: "InvoicedQuantity", with: "CreditedQuantity")
        let note = try read(xml)
        #expect(note.kind == .creditNote)
        #expect(note.isRefund)
        #expect(!note.isPayable)
        #expect(note.lines.count == 2)
        #expect(GiroCode.payload(for: note) == nil)
    }

    @Test("A ZUGFeRD 1 file reads like the ones after it, and is named for what it is")
    func zugferd1() throws {
        let invoice = try read(Self.zugferd1, isEmbedded: true)
        #expect(invoice.format == .zugferd1(.comfort))
        #expect(!invoice.format.countsAsEInvoiceInGermany)
        #expect(invoice.number == "471102")
        #expect(invoice.issueDate == CalendarDate(year: 2024, month: 3, day: 5))
        #expect(invoice.seller.vatID == "DE123456789")
        #expect(invoice.lines.map(\.name) == ["Trennblätter A4"])
        #expect(invoice.lines[0].vatRate == 19)
        #expect(invoice.totals.payable == Money(minorUnits: 23_562, currency: .eur))
        #expect(invoice.findings == [.notAnEInvoiceInGermany])
    }

    @Test("The specification identifier names the format", arguments: [
        ("urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0", false, EInvoiceFormat.xrechnung(version: "3.0")),
        ("urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0#conformant#urn:xeinkauf.de:kosit:extension:xrechnung_3.0", false, .xrechnung(version: "3.0")),
        ("urn:cen.eu:en16931:2017#compliant#urn:xoev-de:kosit:standard:xrechnung_2.3", false, .xrechnung(version: "2.3")),
        ("urn:cen.eu:en16931:2017", false, .en16931),
        ("urn:cen.eu:en16931:2017", true, .zugferd(.en16931)),
        ("urn:cen.eu:en16931:2017#compliant#urn:factur-x.eu:1p0:basic", true, .zugferd(.basic)),
        ("urn:cen.eu:en16931:2017#conformant#urn:factur-x.eu:1p0:extended", true, .zugferd(.extended)),
        ("urn:factur-x.eu:1p0:basicwl", true, .zugferd(.basicWL)),
        ("urn:factur-x.eu:1p0:minimum", true, .zugferd(.minimum)),
        ("urn:zugferd.de:2p0:minimum", true, .zugferd(.minimum)),
        ("urn:cen.eu:en16931:2017#compliant#urn:fdc:peppol.eu:2017:poacc:billing:3.0", false, .peppol),
        ("urn:ferd:CrossIndustryDocument:invoice:1p0:extended", true, .zugferd1(.extended)),
        ("something else", false, .unknown),
    ])
    func formats(id: String, isEmbedded: Bool, expected: EInvoiceFormat) {
        #expect(EInvoiceFormat(specification: id, isEmbedded: isEmbedded) == expected)
    }

    @Test("Blank lines before the declaration, a byte order mark and a Latin-1 file are all read")
    func encodings() throws {
        #expect(try read("\n\n  " + Self.ublInvoice).number == "R-2027/18")
        #expect(try EInvoiceReader.read(Data([0xEF, 0xBB, 0xBF]) + Data(Self.ublInvoice.utf8)).number == "R-2027/18")
        let latin = Self.ublInvoice.replacingOccurrences(of: "encoding=\"UTF-8\"", with: "encoding=\"ISO-8859-1\"")
            .replacingOccurrences(of: "Tischlerei Holm e.K.", with: "Tischlerei Höhn e.K.")
        #expect(try EInvoiceReader.read(try #require(latin.data(using: .isoLatin1))).seller.name == "Tischlerei Höhn e.K.")
    }

    @Test("What is no invoice is refused, and says which way it failed")
    func refusals() {
        #expect(throws: EInvoiceReader.Failure.unreadable) { try read("") }
        #expect(throws: EInvoiceReader.Failure.unreadable) { try read("%PDF-1.7") }
        #expect(throws: EInvoiceReader.Failure.unreadable) { try read(String(Self.ublInvoice.dropLast(200))) }
        #expect(throws: EInvoiceReader.Failure.notAnInvoice) { try read("<rss><channel/></rss>") }
        #expect(throws: EInvoiceReader.Failure.notAnInvoice) { try read("<Invoice><ID>1</ID></Invoice>") }
        #expect(throws: EInvoiceReader.Failure.tooLarge) {
            try read(String(repeating: "<a>", count: 5_000) + String(repeating: "</a>", count: 5_000))
        }
    }

    @Test("A file cut or damaged anywhere is refused or read, never a crash")
    func damagedFiles() {
        var generator = SeededGenerator(seed: 20_270_101)
        let bytes = Array(Self.ublInvoice.utf8)
        for _ in 0..<1_500 {
            var damaged = bytes
            for _ in 0..<Int.random(in: 1...6, using: &generator) {
                damaged[Int.random(in: damaged.indices, using: &generator)] = UInt8.random(in: 32...126, using: &generator)
            }
            guard let invoice = try? EInvoiceReader.read(Data(damaged)) else { continue }
            _ = invoice.findings
            _ = GiroCode.payload(for: invoice)
            _ = invoice.earlyPayments.map { invoice.payable(with: $0) }
        }
    }

    @Test("Amounts beyond any invoice are dropped instead of overflowing")
    func hugeAmounts() throws {
        let huge = Self.ublInvoice.replacingOccurrences(of: "602.14", with: "1e40").replacingOccurrences(of: "412.50", with: "-9e99")
        let invoice = try read(huge)
        #expect(invoice.totals.payable == nil)
        #expect(!invoice.isPayable)
        #expect(EInvoiceValue.decimal("12,50") == nil)
        #expect(EInvoiceValue.decimal("NaN") == nil)
        #expect(CalendarDate(iso8601: "2027-02-03") == CalendarDate(year: 2027, month: 2, day: 3))
        #expect(CalendarDate(iso8601: "2027-13-03") == nil)
        #expect(CalendarDate(iso8601: "soon") == nil)
        #expect(EInvoiceValue.date("20271301") == nil)
        #expect(EInvoiceValue.date("2027-01-15T00:00:00+01:00") == CalendarDate(year: 2027, month: 1, day: 15))
    }

    @Test("Each contradiction in the numbers is named with both amounts")
    func findings() throws {
        func finding(_ change: (String, String)) throws -> [ReceivedInvoiceFinding] {
            try read(Self.ublInvoice.replacingOccurrences(of: change.0, with: change.1)).findings
        }
        func eur(_ cents: Int) -> Money { Money(minorUnits: cents, currency: .eur) }
        #expect(try finding(("LineExtensionAmount currencyID=\"EUR\">412.50", "LineExtensionAmount currencyID=\"EUR\">512.50"))
            == [.linesDoNotAddUp(stated: eur(51_250), expected: eur(61_250))])
        #expect(try finding(("TaxInclusiveAmount currencyID=\"EUR\">602.14", "TaxInclusiveAmount currencyID=\"EUR\">620.14"))
            == [.totalDoesNotAddUp(stated: eur(62_014), expected: eur(60_214)),
                .amountDueDoesNotAddUp(stated: eur(60_214), expected: eur(62_014))])
        #expect(try finding((">78.38<", ">87.38<"))
            == [.vatDoesNotAddUp(rate: 19, stated: eur(8_738), expected: eur(7_838))])
        #expect(try finding(("DE02120300000000202051", "DE02120300000000202015")) == [.invalidIBAN("DE02120300000000202015")])
        #expect(try finding(("78.38", "78.39")).isEmpty)
    }

    @Test("An amount due that asks for nothing, or that a MINIMUM file cannot explain, is no contradiction")
    func amountDue() throws {
        let xml = try CIIInvoiceWriter(profile: .en16931).xml(for: try #require(GermanSamples.all().first).invoice)
        func findings(due: String, guideline: String = "urn:cen.eu:en16931:2017") throws -> [ReceivedInvoiceFinding] {
            let changed = xml.replacing(/<ram:DuePayableAmount>[^<]*/, with: "<ram:DuePayableAmount>\(due)")
                .replacing("urn:cen.eu:en16931:2017", with: guideline)
            return try read(changed).findings
        }
        #expect(try findings(due: "1.00").count == 1)
        #expect(try findings(due: "0.00").isEmpty)
        #expect(try findings(due: "1.00", guideline: "urn:factur-x.eu:1p0:minimum") == [.notAnEInvoiceInGermany])
    }

    @Test("Sub-lines explain the line above them and are not counted twice")
    func subLines() throws {
        let nested = Self.ublInvoice.replacingOccurrences(of: "</cac:Price></cac:InvoiceLine>", with: """
        </cac:Price><cac:SubInvoiceLine><cbc:ID>1.1</cbc:ID><cbc:LineExtensionAmount currencyID="EUR">400.00</cbc:LineExtensionAmount>\
        <cac:Item><cbc:Name>Anfahrt</cbc:Name></cac:Item></cac:SubInvoiceLine></cac:InvoiceLine>
        """)
        let invoice = try read(nested)
        #expect(invoice.lines.map(\.level) == [0, 1, 0, 1])
        #expect(invoice.findings.isEmpty)
    }

    @Test("A direct debit is collected, not paid")
    func directDebit() throws {
        let invoice = try read(Self.ublInvoice.replacingOccurrences(of: ">58<", with: ">59<"))
        #expect(invoice.transfer == nil)
        #expect(invoice.directDebit != nil)
        #expect(GiroCode.payload(for: invoice) == nil)
    }

    @Test("Reads every file in the folder PAYDAY_EINVOICE_CORPUS names and reports the ones it refuses")
    func corpus() throws {
        guard let folder = ProcessInfo.processInfo.environment["PAYDAY_EINVOICE_CORPUS"], !folder.isEmpty else { return }
        let files = try #require(FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: nil))
        var read = 0
        for case let url as URL in files where url.pathExtension.lowercased() == "xml" {
            do {
                let invoice = try EInvoiceReader.read(Data(contentsOf: url), isEmbedded: false)
                read += 1
                let lines = invoice.lines.count
                print("OK \(url.lastPathComponent) | \(invoice.format.name ?? "?") | \(invoice.number) | \(invoice.seller.displayName) | \(lines) lines | \(invoice.totals.payable?.canonicalString ?? "-") \(invoice.currency.code) | \(invoice.findings)")
            } catch {
                print("NO \(url.path.replacingOccurrences(of: folder, with: "")) | \(error)")
            }
        }
        print("corpus: \(read) read")
    }
}

@Suite("GiroCode and IBAN")
struct GiroCodeTests {
    @Test("An IBAN is checked, grouped and found on a page")
    func iban() {
        #expect(IBAN.isValid("DE02 1203 0000 0000 2020 51"))
        #expect(IBAN.isValid("fi2112345600000785"))
        #expect(!IBAN.isValid("DE02 1203 0000 0000 2020 15"))
        #expect(!IBAN.isValid("DE"))
        #expect(!IBAN.isValid(""))
        #expect(IBAN.grouped("DE02120300000000202051") == "DE02 1203 0000 0000 2020 51")
        #expect(IBAN.found(in: "Bitte auf DE02 1203 0000 0000 2020 51 (BIC BYLADEM1001) überweisen, nicht auf FI2112345600000785.")
            == ["DE02120300000000202051", "FI2112345600000785"])
        #expect(IBAN.found(in: "USt-IdNr. DE123456789, Rechnung RE-2027-001, Kunde AB12 CDEF").isEmpty)
    }

    @Test("A number that only passes the checksum is no IBAN: the country's length and the check digits count too", arguments: [
        "DE1212345678123456789", "DE000134648460000000000000", "DE12123456781234567890",
    ])
    func lookalikes(number: String) {
        #expect(!IBAN.isValid(number))
        #expect(IBAN.found(in: "Konto \(number)").isEmpty)
    }

    @Test("Every country's own example passes, and an account broken over two lines of a page is still seen")
    func countries() {
        for iban in [
            "AT61 1904 3002 3457 3201", "BE68 5390 0754 7034", "CH93 0076 2011 6238 5295 7", "DE89 3704 0044 0532 0130 00",
            "ES91 2100 0418 4502 0005 1332", "FI21 1234 5600 0007 85", "FR14 2004 1010 0505 0001 3M02 606", "GB29 NWBK 6016 1331 9268 19",
            "IE29 AIBK 9311 5212 3456 78", "IT60 X054 2811 1010 0000 0123 456", "MT84 MALT 0110 0001 2345 MTLC AST0 01S",
            "NL91 ABNA 0417 1643 00", "NO93 8601 1117 947", "PL61 1090 1014 0000 0712 1981 2874", "SE45 5000 0000 0583 9825 7466",
        ] {
            #expect(IBAN.isValid(iban), "\(iban)")
            #expect(IBAN.found(in: "An \(iban) zahlen") == [IBAN.normalized(iban)], "\(iban)")
        }
        #expect(IBAN.isWritten("DE89370400440532013000", in: "IBAN: DE89 3704 0044\n0532 0130 00"))
        #expect(!IBAN.isWritten("DE89370400440532013000", in: "IBAN: DE02 1203 0000 0000 2020 51"))
        #expect(!IBAN.isWritten("", in: "IBAN"))
    }

    @Test("The payload is the eleven lines banking apps read")
    func payload() {
        let amount = Money(minorUnits: 60_214, currency: .eur)
        #expect(GiroCode.payload(name: "Tischlerei Holm e.K.", iban: "DE02 1203 0000 0000 2020 51", bic: "BYLADEM1001",
                                 amount: amount, reference: "R-2027/18")
            == "BCD\n002\n1\nSCT\nBYLADEM1001\nTischlerei Holm e.K.\nDE02120300000000202051\nEUR602.14\n\n\nR-2027/18")
        #expect(GiroCode.payload(name: "A", iban: "DE02120300000000202051", bic: "", amount: amount, reference: "RF18 5390 0754 7034")
            == "BCD\n002\n1\nSCT\n\nA\nDE02120300000000202051\nEUR602.14\n\nRF18539007547034")
        #expect(GiroCode.payload(name: "A", iban: "DE02120300000000202051", bic: "", amount: Money(minorUnits: 100, currency: .usd), reference: "") == nil)
        #expect(GiroCode.payload(name: "A", iban: "DE02120300000000202015", bic: "", amount: amount, reference: "") == nil)
        #expect(GiroCode.payload(name: "", iban: "DE02120300000000202051", bic: "", amount: amount, reference: "") == nil)
    }
}

/// A small deterministic generator, so a failing run can be repeated.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return (state ^ (state >> 33)) &* 0xff51_afd7_ed55_8ccd
    }
}

extension EInvoiceReaderTests {
    static let ublInvoice = """
    <?xml version="1.0" encoding="UTF-8"?>
    <Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2" xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2" xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
    <cbc:CustomizationID>urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0</cbc:CustomizationID>
    <cbc:ProfileID>urn:fdc:peppol.eu:2017:poacc:billing:01:1.0</cbc:ProfileID>
    <cbc:ID>R-2027/18</cbc:ID><cbc:IssueDate>2027-01-04</cbc:IssueDate><cbc:DueDate>2027-02-03</cbc:DueDate>
    <cbc:InvoiceTypeCode>380</cbc:InvoiceTypeCode><cbc:Note>Vielen Dank für Ihren Auftrag.</cbc:Note>
    <cbc:DocumentCurrencyCode>EUR</cbc:DocumentCurrencyCode><cbc:BuyerReference>04011000-12345-34</cbc:BuyerReference>
    <cac:AdditionalDocumentReference><cbc:ID>Stundenzettel</cbc:ID><cac:Attachment><cbc:EmbeddedDocumentBinaryObject mimeCode="text/csv" filename="stunden.csv">VGFnO1N0dW5kZW4K</cbc:EmbeddedDocumentBinaryObject></cac:Attachment></cac:AdditionalDocumentReference>
    <cac:AccountingSupplierParty><cac:Party><cbc:EndpointID schemeID="EM">rechnung@holm.example</cbc:EndpointID>
    <cac:PartyName><cbc:Name>Holm</cbc:Name></cac:PartyName>
    <cac:PostalAddress><cbc:StreetName>Werftweg 3</cbc:StreetName><cbc:CityName>Kiel</cbc:CityName><cbc:PostalZone>24103</cbc:PostalZone><cac:Country><cbc:IdentificationCode>DE</cbc:IdentificationCode></cac:Country></cac:PostalAddress>
    <cac:PartyTaxScheme><cbc:CompanyID>DE136695976</cbc:CompanyID><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme>
    <cac:PartyTaxScheme><cbc:CompanyID>12/345/67890</cbc:CompanyID><cac:TaxScheme><cbc:ID>FC</cbc:ID></cac:TaxScheme></cac:PartyTaxScheme>
    <cac:PartyLegalEntity><cbc:RegistrationName>Tischlerei Holm e.K.</cbc:RegistrationName><cbc:CompanyID>HRA 1234</cbc:CompanyID></cac:PartyLegalEntity>
    <cac:Contact><cbc:Name>Ute Holm</cbc:Name><cbc:Telephone>+49 431 555000</cbc:Telephone><cbc:ElectronicMail>buero@holm.example</cbc:ElectronicMail></cac:Contact></cac:Party></cac:AccountingSupplierParty>
    <cac:AccountingCustomerParty><cac:Party><cac:PostalAddress><cbc:StreetName>Am Sandtorkai 7</cbc:StreetName><cbc:CityName>Hamburg</cbc:CityName><cbc:PostalZone>20457</cbc:PostalZone><cac:Country><cbc:IdentificationCode>DE</cbc:IdentificationCode></cac:Country></cac:PostalAddress>
    <cac:PartyLegalEntity><cbc:RegistrationName>Hafenblick Logistik AG</cbc:RegistrationName></cac:PartyLegalEntity></cac:Party></cac:AccountingCustomerParty>
    <cac:PaymentMeans><cbc:PaymentMeansCode>58</cbc:PaymentMeansCode><cbc:PaymentID>R-2027/18</cbc:PaymentID><cac:PayeeFinancialAccount><cbc:ID>DE02120300000000202051</cbc:ID><cbc:Name>Ute Holm</cbc:Name></cac:PayeeFinancialAccount></cac:PaymentMeans>
    <cac:PaymentTerms><cbc:Note>Zahlbar bis 3. Februar 2027.
    #SKONTO#TAGE=14#PROZENT=2.00#
    </cbc:Note></cac:PaymentTerms>
    <cac:TaxTotal><cbc:TaxAmount currencyID="EUR">89.64</cbc:TaxAmount>
    <cac:TaxSubtotal><cbc:TaxableAmount currencyID="EUR">412.50</cbc:TaxableAmount><cbc:TaxAmount currencyID="EUR">78.38</cbc:TaxAmount><cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>19</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory></cac:TaxSubtotal>
    <cac:TaxSubtotal><cbc:TaxableAmount currencyID="EUR">100.00</cbc:TaxableAmount><cbc:TaxAmount currencyID="EUR">7.00</cbc:TaxAmount><cac:TaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>7</cbc:Percent><cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme></cac:TaxCategory></cac:TaxSubtotal></cac:TaxTotal>
    <cac:LegalMonetaryTotal><cbc:LineExtensionAmount currencyID="EUR">512.50</cbc:LineExtensionAmount><cbc:TaxExclusiveAmount currencyID="EUR">512.50</cbc:TaxExclusiveAmount><cbc:TaxInclusiveAmount currencyID="EUR">602.14</cbc:TaxInclusiveAmount><cbc:PayableAmount currencyID="EUR">602.14</cbc:PayableAmount></cac:LegalMonetaryTotal>
    <cac:InvoiceLine><cbc:ID>1</cbc:ID><cbc:InvoicedQuantity unitCode="HUR">7.5</cbc:InvoicedQuantity><cbc:LineExtensionAmount currencyID="EUR">412.50</cbc:LineExtensionAmount><cac:Item><cbc:Description>Zwei Türen gekürzt</cbc:Description><cbc:Name>Montage</cbc:Name><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>19</cbc:Percent></cac:ClassifiedTaxCategory></cac:Item><cac:Price><cbc:PriceAmount currencyID="EUR">55.00</cbc:PriceAmount></cac:Price></cac:InvoiceLine>
    <cac:InvoiceLine><cbc:ID>2</cbc:ID><cbc:InvoicedQuantity unitCode="H87">500</cbc:InvoicedQuantity><cbc:LineExtensionAmount currencyID="EUR">100.00</cbc:LineExtensionAmount><cac:Item><cbc:Name>Pflegehefte</cbc:Name><cac:ClassifiedTaxCategory><cbc:ID>S</cbc:ID><cbc:Percent>7</cbc:Percent></cac:ClassifiedTaxCategory></cac:Item><cac:Price><cbc:PriceAmount currencyID="EUR">20.00</cbc:PriceAmount><cbc:BaseQuantity unitCode="H87">100</cbc:BaseQuantity></cac:Price></cac:InvoiceLine>
    </Invoice>
    """

    static let zugferd1 = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rsm:CrossIndustryDocument xmlns:rsm="urn:ferd:CrossIndustryDocument:invoice:1p0" xmlns:ram="urn:un:unece:uncefact:data:standard:ReusableAggregateBusinessInformationEntity:12" xmlns:udt="urn:un:unece:uncefact:data:standard:UnqualifiedDataType:15">
    <rsm:SpecifiedExchangedDocumentContext><ram:GuidelineSpecifiedDocumentContextParameter><ram:ID>urn:ferd:CrossIndustryDocument:invoice:1p0:comfort</ram:ID></ram:GuidelineSpecifiedDocumentContextParameter></rsm:SpecifiedExchangedDocumentContext>
    <rsm:HeaderExchangedDocument><ram:ID>471102</ram:ID><ram:Name>RECHNUNG</ram:Name><ram:TypeCode>380</ram:TypeCode><ram:IssueDateTime><udt:DateTimeString format="102">20240305</udt:DateTimeString></ram:IssueDateTime></rsm:HeaderExchangedDocument>
    <rsm:SpecifiedSupplyChainTradeTransaction>
    <ram:ApplicableSupplyChainTradeAgreement><ram:SellerTradeParty><ram:Name>Lieferant GmbH</ram:Name><ram:PostalTradeAddress><ram:PostcodeCode>80333</ram:PostcodeCode><ram:LineOne>Lieferantenstraße 20</ram:LineOne><ram:CityName>München</ram:CityName><ram:CountryID>DE</ram:CountryID></ram:PostalTradeAddress><ram:SpecifiedTaxRegistration><ram:ID schemeID="VA">DE123456789</ram:ID></ram:SpecifiedTaxRegistration></ram:SellerTradeParty><ram:BuyerTradeParty><ram:Name>Kunden AG</ram:Name><ram:PostalTradeAddress><ram:CountryID>DE</ram:CountryID></ram:PostalTradeAddress></ram:BuyerTradeParty></ram:ApplicableSupplyChainTradeAgreement>
    <ram:ApplicableSupplyChainTradeDelivery/>
    <ram:ApplicableSupplyChainTradeSettlement><ram:InvoiceCurrencyCode>EUR</ram:InvoiceCurrencyCode>
    <ram:ApplicableTradeTax><ram:CalculatedAmount currencyID="EUR">37.62</ram:CalculatedAmount><ram:TypeCode>VAT</ram:TypeCode><ram:BasisAmount currencyID="EUR">198.00</ram:BasisAmount><ram:CategoryCode>S</ram:CategoryCode><ram:ApplicablePercent>19.00</ram:ApplicablePercent></ram:ApplicableTradeTax>
    <ram:SpecifiedTradeSettlementMonetarySummation><ram:LineTotalAmount currencyID="EUR">198.00</ram:LineTotalAmount><ram:TaxBasisTotalAmount currencyID="EUR">198.00</ram:TaxBasisTotalAmount><ram:TaxTotalAmount currencyID="EUR">37.62</ram:TaxTotalAmount><ram:GrandTotalAmount currencyID="EUR">235.62</ram:GrandTotalAmount></ram:SpecifiedTradeSettlementMonetarySummation></ram:ApplicableSupplyChainTradeSettlement>
    <ram:IncludedSupplyChainTradeLineItem><ram:AssociatedDocumentLineDocument><ram:LineID>1</ram:LineID></ram:AssociatedDocumentLineDocument><ram:SpecifiedSupplyChainTradeAgreement><ram:NetPriceProductTradePrice><ram:ChargeAmount currencyID="EUR">9.9000</ram:ChargeAmount></ram:NetPriceProductTradePrice></ram:SpecifiedSupplyChainTradeAgreement><ram:SpecifiedSupplyChainTradeDelivery><ram:BilledQuantity unitCode="C62">20.0000</ram:BilledQuantity></ram:SpecifiedSupplyChainTradeDelivery><ram:SpecifiedSupplyChainTradeSettlement><ram:ApplicableTradeTax><ram:TypeCode>VAT</ram:TypeCode><ram:CategoryCode>S</ram:CategoryCode><ram:ApplicablePercent>19.00</ram:ApplicablePercent></ram:ApplicableTradeTax><ram:SpecifiedTradeSettlementMonetarySummation><ram:LineTotalAmount currencyID="EUR">198.00</ram:LineTotalAmount></ram:SpecifiedTradeSettlementMonetarySummation></ram:SpecifiedSupplyChainTradeSettlement><ram:SpecifiedTradeProduct><ram:Name>Trennblätter A4</ram:Name></ram:SpecifiedTradeProduct></ram:IncludedSupplyChainTradeLineItem>
    </rsm:SpecifiedSupplyChainTradeTransaction></rsm:CrossIndustryDocument>
    """
}
