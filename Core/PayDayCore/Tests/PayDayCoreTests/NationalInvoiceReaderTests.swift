import Foundation
import Testing
@testable import PayDayCore

@Suite("Reading the invoices of Italy, Poland and Mexico")
struct NationalInvoiceReaderTests {
    private func read(_ xml: String, _ edits: [(String, String)] = []) throws -> ReceivedInvoice {
        try readAll(xml, edits)[0]
    }

    private func readAll(_ xml: String, _ edits: [(String, String)] = []) throws -> [ReceivedInvoice] {
        let edited = try edits.reduce(xml) { text, edit in
            try #require(text.contains(edit.0), "the sample has no \(edit.0)")
            return text.replacingOccurrences(of: edit.0, with: edit.1)
        }
        return try EInvoiceReader.readAll(Data(edited.utf8))
    }

    private func euros(_ cents: Int) -> Money { Money(minorUnits: cents, currency: .eur) }
    private func zlotys(_ cents: Int) -> Money { Money(minorUnits: cents, currency: Currency("PLN")) }
    private func pesos(_ cents: Int) -> Money { Money(minorUnits: cents, currency: Currency("MXN")) }

    @Test("An Italian professional's invoice: pension fund, stamp duty, and the tax the buyer keeps back")
    func italianProfessional() throws {
        let invoice = try read(NationalSamples.italianProfessional)
        #expect(invoice.syntax == .fatturaPA)
        #expect(invoice.format.name == "FatturaPA FPR12")
        #expect(invoice.kind == .invoice)
        #expect(invoice.number == "38/2026")
        #expect(invoice.issueDate == CalendarDate(year: 2026, month: 12, day: 15))
        #expect(invoice.dueDate == CalendarDate(year: 2027, month: 1, day: 14))
        #expect(invoice.seller.name == "Arch. Giulia Ferrante")
        #expect(invoice.seller.vatID == "IT01234567890")
        #expect(invoice.seller.taxNumber == "FRRGLI80A41L219X")
        #expect(invoice.seller.postalLines == ["Via dei Mille 14", "10123 Torino (TO)"])
        #expect(invoice.seller.email == "studio@ferrante.example")
        #expect(invoice.buyer.name == "Cantina Colle Alto S.r.l.")
        #expect(invoice.notes == ["Ristrutturazione della cantina\nseconda fase"])
        #expect(invoice.references.order == "ORD-77")
        #expect(invoice.lines.map(\.isCounted) == [true, true, false, true])
        #expect(invoice.lines[1].quantity == 8)
        #expect(invoice.lines[1].unitCode == "ore")
        #expect(invoice.lines[2].name == "Rif. incarico del 3 novembre 2026")
        #expect(invoice.lines[3].vatCategory == .outsideScope)
        #expect(invoice.taxes[1].exemptionReason == "N1: Escluse art. 15 DPR 633/72")
        #expect(invoice.adjustments == [.init(isCharge: true, reason: "Cassa previdenziale TC04", percent: 4, amount: euros(12_400))])
        #expect(invoice.totals.net == euros(331_400))
        #expect(invoice.totals.tax == euros(70_928))
        #expect(invoice.totals.stampDuty == euros(200))
        #expect(invoice.totals.isStampDutyCounted)
        #expect(invoice.totals.gross == euros(402_528))
        #expect(invoice.totals.withheld == euros(62_000))
        #expect(invoice.totals.payable == euros(340_528))
        #expect(invoice.installments.isEmpty)
        #expect(invoice.transfer?.iban == "IT60X0542811101000000123456")
        #expect(invoice.transfer?.description == "Bonifico")
        #expect(invoice.officialCodes.map(\.name) == ["Tipo documento", "Regime fiscale", "CIG", "CUP", "Codice destinatario"])
        #expect(invoice.officialCodes.map(\.value) == ["TD01: Fattura", "RF01: Ordinario", "Z1A2B3C4D5", "B31C26000010005", "ABC1234"])
        #expect(invoice.attachments == [.init(title: "Tavola 3", fileName: "tavola.pdf", mimeType: "application/pdf", data: Data("%PDF-1.7\n".utf8))])
        #expect(invoice.isPayable)
        #expect(invoice.findings.isEmpty)
    }

    @Test("What Italian senders count into the total differs, and none of it is an alarm", arguments: [
        [("<ImportoTotaleDocumento>4025.28<", "<ImportoTotaleDocumento>3405.28<")],
        [("<ImportoTotaleDocumento>4025.28<", "<ImportoTotaleDocumento>4023.28<")],
        [("<ImportoTotaleDocumento>4025.28<", "<ImportoTotaleDocumento>4023.28<"), ("<ImportoPagamento>3405.28<", "<ImportoPagamento>3403.28<")],
        [("<ImportoTotaleDocumento>4025.28</ImportoTotaleDocumento>", "")],
        [("<ImportoTotaleDocumento>4025.28</ImportoTotaleDocumento>", "<ImportoTotaleDocumento>4025.00</ImportoTotaleDocumento><Arrotondamento>-0.28</Arrotondamento>"),
         ("<ImportoPagamento>3405.28<", "<ImportoPagamento>3405.00<")],
        [("<ImportoTotaleDocumento>4025.28</ImportoTotaleDocumento>", "<ScontoMaggiorazione><Tipo>SC</Tipo><Importo>25.28</Importo></ScontoMaggiorazione><ImportoTotaleDocumento>4000.00</ImportoTotaleDocumento>"),
         ("<ImportoPagamento>3405.28<", "<ImportoPagamento>3380.00<")],
        [("<ImportoPagamento>3405.28<", "<ImportoPagamento>1405.28<")],
    ])
    func italianTotals(edits: [(String, String)]) throws {
        let invoice = try read(NationalSamples.italianProfessional, edits)
        #expect(invoice.findings.isEmpty, "\(invoice.findings)")
        #expect(invoice.totals.withheld == euros(62_000))
        #expect(invoice.isPayable)
    }

    @Test("A discount and a rounding after VAT are listed after it, and stamp duty nobody counted is not")
    func italianAfterTax() throws {
        let total = "<ImportoTotaleDocumento>4025.28</ImportoTotaleDocumento>"
        let discount = "<ScontoMaggiorazione><Tipo>SC</Tipo><Importo>23.28</Importo></ScontoMaggiorazione>"
        let invoice = try read(NationalSamples.italianProfessional, [
            (total, discount + "<ImportoTotaleDocumento>4000.20</ImportoTotaleDocumento><Arrotondamento>0.20</Arrotondamento>"),
            ("<ImportoPagamento>3405.28<", "<ImportoPagamento>3380.20<"),
        ])
        #expect(invoice.adjustments.map(\.step) == [.net, .gross, .gross])
        #expect(invoice.adjustments.dropFirst() == [
            .init(isCharge: false, reason: "", percent: nil, amount: euros(2_328), step: .gross),
            .init(isCharge: true, reason: "Arrotondamento", percent: nil, amount: euros(20), step: .gross),
        ])
        #expect(invoice.totals.afterTax == euros(-2_308))
        #expect(invoice.totals.stampDuty == euros(200))
        #expect(!invoice.totals.isStampDutyCounted)
        #expect(invoice.findings.isEmpty, "\(invoice.findings)")
    }

    @Test("A total that no rule explains is an alarm, and so is a sum above what is due")
    func italianAlarms() throws {
        let wrongTotal = try read(NationalSamples.italianProfessional, [("<ImportoTotaleDocumento>4025.28<", "<ImportoTotaleDocumento>4225.28<")])
        #expect(wrongTotal.findings.contains(.totalDoesNotAddUp(stated: euros(422_528), expected: euros(402_328))))
        let tooMuch = try read(NationalSamples.italianProfessional, [("<ImportoPagamento>3405.28<", "<ImportoPagamento>3905.28<")])
        #expect(tooMuch.findings == [.amountDueDoesNotAddUp(stated: euros(390_528), expected: euros(340_528))])
        let mistypedIBAN = try read(NationalSamples.italianProfessional, [("IT60X", "IT61X")])
        #expect(mistypedIBAN.findings == [.invalidIBAN("IT61X0542811101000000123456")])
    }

    @Test("Payments that make the total together are parts of it, equal ones that each make it are a choice")
    func italianInstallments() throws {
        func detail(_ amount: String, _ day: String) -> String {
            "<DettaglioPagamento><ModalitaPagamento>MP05</ModalitaPagamento><DataScadenzaPagamento>\(day)</DataScadenzaPagamento><ImportoPagamento>\(amount)</ImportoPagamento><IBAN>IT60X0542811101000000123456</IBAN></DettaglioPagamento>"
        }
        let original = try #require(NationalSamples.italianProfessional.range(of: "<DettaglioPagamento>.*</DettaglioPagamento>", options: .regularExpression))
        let detailText = String(NationalSamples.italianProfessional[original])
        let parts = try read(NationalSamples.italianProfessional, [(detailText, detail("1405.28", "2027-02-14") + detail("2000.00", "2027-01-14"))])
        #expect(parts.installments == [
            .init(dueDate: CalendarDate(year: 2027, month: 2, day: 14), amount: euros(140_528)),
            .init(dueDate: CalendarDate(year: 2027, month: 1, day: 14), amount: euros(200_000)),
        ])
        #expect(parts.totals.payable == euros(340_528))
        #expect(parts.dueDate == CalendarDate(year: 2027, month: 1, day: 14))
        #expect(parts.findings.isEmpty)
        let choice = try read(NationalSamples.italianProfessional, [(detailText, detail("3405.28", "2027-01-14") + detail("3405.28", "2027-01-14"))])
        #expect(choice.installments.isEmpty)
        #expect(choice.totals.payable == euros(340_528))
        #expect(choice.payments.count == 2)
        #expect(choice.findings.isEmpty)
    }

    @Test("Cash and cards without a later day were paid at the counter")
    func italianCounter() throws {
        let day = "<DataScadenzaPagamento>2027-01-14</DataScadenzaPagamento>"
        let paid = try read(NationalSamples.italianProfessional, [("MP05", "MP08"), (day, "")])
        #expect(paid.statesPaid)
        #expect(!paid.isPayable)
        #expect(try !read(NationalSamples.italianProfessional, [("MP05", "MP08")]).statesPaid)
        #expect(try !read(NationalSamples.italianProfessional, [(day, "")]).statesPaid)
    }

    @Test("One file can hold several invoices, a town hall pays the VAT itself, and a credit note below zero is money back")
    func italianBatch() throws {
        let invoices = try readAll(NationalSamples.italianPublicBatch)
        try #require(invoices.count == 2)
        #expect(invoices.map(\.number) == ["114/PA", "115/PA"])
        #expect(invoices.allSatisfy { $0.seller.name == "Officina Verdi S.n.c." && $0.buyer.taxNumber == "80000000381" })
        #expect(invoices[0].totals.gross == euros(122_000))
        #expect(invoices[0].totals.vatPaidByBuyer == euros(22_000))
        #expect(invoices[0].totals.payable == euros(100_000))
        #expect(invoices[0].dueDate == CalendarDate(year: 2026, month: 12, day: 31))
        #expect(invoices[1].kind == .creditNote)
        #expect(invoices[1].isRefund)
        #expect(!invoices[1].isPayable)
        #expect(invoices[1].references.precedingInvoices == ["98/PA"])
        #expect(invoices.flatMap(\.findings).isEmpty)
    }

    @Test("The simplified form names prices with their VAT and no total")
    func italianSimplified() throws {
        let invoice = try read(NationalSamples.italianSimplified)
        #expect(invoice.format.name == "FatturaPA FSM10")
        #expect(invoice.seller.name == "Bar Centrale di Neri Ugo")
        #expect(invoice.seller.postalLines == ["Piazza Grande 1", "41121 Modena (MO)"])
        #expect(invoice.buyer.vatID == "IT09876543210")
        #expect(invoice.lines.map(\.total) == [euros(6_600), euros(2_440)])
        #expect(invoice.taxes.map(\.amount) == [euros(600), euros(440)])
        #expect(invoice.totals.payable == euros(9_040))
        #expect(!invoice.hasComparableTotals)
        #expect(invoice.officialCodes.map(\.value) == ["TD07: Fattura semplificata", "RF01: Ordinario"])
        #expect(invoice.findings.isEmpty)
    }

    @Test("A Polish invoice from KSeF: two rates, a discount on a line, and what was paid on account")
    func polish() throws {
        let invoice = try read(NationalSamples.polish)
        #expect(invoice.syntax == .ksef)
        #expect(invoice.format.name == "KSeF FA (3)")
        #expect(invoice.kind == .invoice)
        #expect(invoice.number == "FV/2026/12/07")
        #expect(invoice.issueDate == CalendarDate(year: 2026, month: 12, day: 10))
        #expect(invoice.deliveryDate == CalendarDate(year: 2026, month: 12, day: 9))
        #expect(invoice.dueDate == CalendarDate(year: 2026, month: 12, day: 24))
        #expect(invoice.seller.name == "Pracownia Stolarska Dąb sp. z o.o.")
        #expect(invoice.seller.taxNumber == "1234563218")
        #expect(invoice.seller.postalLines == ["ul. Leśna 12", "30-001 Kraków"])
        #expect(invoice.references.buyer == "K-19")
        #expect(invoice.references.order == "ZAM/31")
        #expect(invoice.lines.map(\.vatRate) == [23, 8])
        #expect(invoice.lines[0].adjustments == [.init(isCharge: false, reason: "", percent: nil, amount: zlotys(10_000))])
        #expect(invoice.taxes.map(\.rate) == [23, 8])
        #expect(invoice.totals.net == zlotys(250_000))
        #expect(invoice.totals.tax == zlotys(50_000))
        #expect(invoice.totals.gross == zlotys(300_000))
        #expect(invoice.totals.prepaid == zlotys(100_000))
        #expect(invoice.totals.payable == zlotys(200_000))
        #expect(invoice.transfer?.iban == "PL61109010140000071219812874")
        #expect(invoice.transfer?.bic == "WBKPPLPP")
        #expect(invoice.officialCodes == [
            .init(name: "KRS", value: "0000123456"), .init(name: "REGON", value: "123456785"),
            .init(name: "Adnotacje", value: "Mechanizm podzielonej płatności"),
        ])
        #expect(invoice.notes == ["Zlecenie: Z-55", "Dziękujemy za zakupy"])
        #expect(invoice.isPayable)
        #expect(invoice.findings.isEmpty)
    }

    @Test("A Polish invoice that says it was paid asks for nothing, and a wrong VAT amount is an alarm")
    func polishPaid() throws {
        let paid = try read(NationalSamples.polish, [("<Platnosc>", "<Platnosc><Zaplacono>1</Zaplacono>")])
        #expect(paid.statesPaid)
        #expect(!paid.isPayable)
        let wrong = try read(NationalSamples.polish, [("<P_14_1>460.00<", "<P_14_1>480.00<")])
        #expect(wrong.findings.contains(.vatDoesNotAddUp(rate: 23, stated: zlotys(48_000), expected: zlotys(46_000))))
    }

    @Test("What a Polish seller settles besides the invoice changes only what is due")
    func polishSettlement() throws {
        let settlement = "<Rozliczenie><Obciazenia><Kwota>12.50</Kwota><Powod>Odsetki</Powod></Obciazenia><SumaObciazen>12.50</SumaObciazen>"
            + "<Odliczenia><Kwota>112.50</Kwota><Powod>Nadpłata</Powod></Odliczenia><SumaOdliczen>112.50</SumaOdliczen><DoZaplaty>2900.00</DoZaplaty></Rozliczenie>"
        let invoice = try read(NationalSamples.polish, [("<Platnosc>", settlement + "<Platnosc>")])
        #expect(invoice.adjustments == [
            .init(isCharge: true, reason: "Odsetki", percent: nil, amount: zlotys(1_250), step: .payable),
            .init(isCharge: false, reason: "Nadpłata", percent: nil, amount: zlotys(11_250), step: .payable),
        ])
        #expect(invoice.totals.gross == zlotys(300_000))
        #expect(invoice.totals.thirdParty == zlotys(-10_000))
        #expect(invoice.totals.payable == zlotys(190_000))
        #expect(invoice.findings.isEmpty, "\(invoice.findings)")
    }

    @Test("Poland's KSeF finds an invoice by its seller, its day and the fingerprint of its file")
    func polishCheck() throws {
        let digest = Data([0xFB, 0xEF, 0xBE] + Array(repeating: 0xFF, count: 29))
        let invoice = try read(NationalSamples.polish)
        #expect(invoice.officialCheck(digest: digest)?.absoluteString
            == "https://qr.ksef.mf.gov.pl/invoice/1234563218/10-12-2026/----______________________________________8")
        #expect(try read(NationalSamples.polish, [("<NIP>1234563218</NIP>", "<NrID>77</NrID>")]).officialCheck(digest: digest) == nil)
        #expect(try read(NationalSamples.italianProfessional).officialCheck(digest: digest) == nil)
    }

    @Test("A Polish correction shows the line before and after, and what comes back")
    func polishCorrection() throws {
        let correction = try read(NationalSamples.polishCorrection)
        #expect(correction.kind == .correction)
        #expect(correction.references.precedingInvoices == ["FV/2026/12/07"])
        #expect(correction.lines.map(\.isBeforeCorrection) == [true, false])
        #expect(correction.lines.map(\.isCounted) == [false, true])
        #expect(correction.notes == ["Rabat za opóźnienie"])
        #expect(correction.totals.payable == zlotys(-24_600))
        #expect(correction.isRefund)
        #expect(!correction.isPayable)
        #expect(correction.findings.isEmpty)
    }

    @Test("A Mexican invoice: the special tax, the state's tax, and income tax kept back")
    func mexican() throws {
        let invoice = try read(NationalSamples.mexican)
        #expect(invoice.syntax == .cfdi)
        #expect(invoice.format.name == "CFDI 4.0")
        #expect(invoice.number == "H 2107")
        #expect(invoice.issueDate == CalendarDate(year: 2026, month: 12, day: 12))
        #expect(invoice.seller.name == "HOTEL PATIO AZUL")
        #expect(invoice.seller.taxNumber == "HPA010101AA1")
        #expect(invoice.buyer.postalCode == "06700")
        #expect(invoice.lines.map(\.name) == ["Hospedaje, habitación doble", "Bebidas"])
        #expect(invoice.lines.map(\.unitCode) == ["Noche", "H87"])
        #expect(invoice.lines.map(\.vatRate) == [16, 16])
        #expect(invoice.taxes.map(\.name) == ["ISH", "IEPS", ""])
        #expect(invoice.taxes.map(\.rate) == [3, 8, 16])
        #expect(invoice.totals.net == pesos(310_000))
        #expect(invoice.totals.tax == pesos(59_528))
        #expect(invoice.totals.withheld == pesos(3_875))
        #expect(invoice.totals.gross == pesos(369_528))
        #expect(invoice.totals.payable == pesos(365_653))
        #expect(invoice.payments.map(\.description) == ["Por definir"])
        #expect(invoice.terms == "15 días")
        #expect(invoice.officialCodes.map(\.value) == [
            "AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE", "I: Ingreso", "G03: Gastos en general", "PPD: Pago en parcialidades o diferido",
            "626: Régimen Simplificado de Confianza", "68000",
        ])
        #expect(invoice.isPayable)
        #expect(invoice.findings.isEmpty)
        #expect(try read(NationalSamples.mexican, [("MetodoPago=\"PPD\"", "MetodoPago=\"PUE\"")]).statesPaid)
    }

    @Test("Mexico's tax office finds an invoice by its number, its two parties, its total and the end of its seal")
    func mexicanCheck() throws {
        let sealed = [("Version=\"4.0\" Serie", "Version=\"4.0\" Sello=\"abcdefGH12+/3w==\" Serie"), ("Rfc=\"DLM020202BB2\"", "Rfc=\"L&amp;Ñ020202BB2\"")]
        #expect(try read(NationalSamples.mexican, sealed).officialCheck(digest: [])?.absoluteString
            == "https://verificacfdi.facturaelectronica.sat.gob.mx/default.aspx?id=AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE"
            + "&re=HPA010101AA1&rr=L%26%C3%91020202BB2&tt=3656.53&fe=12%2B%2F3w%3D%3D")
        #expect(try read(NationalSamples.mexican).officialCheck(digest: []) == nil)
    }

    @Test("A Mexican credit note is money back, and a total nobody can explain is an alarm")
    func mexicanCreditNote() throws {
        let note = try read(NationalSamples.mexican, [("TipoDeComprobante=\"I\"", "TipoDeComprobante=\"E\"")])
        #expect(note.kind == .creditNote)
        #expect(note.isRefund)
        #expect(note.references.precedingInvoices == ["11111111-2222-4333-8444-555555555555"])
        let wrong = try read(NationalSamples.mexican, [("Total=\"3656.53\"", "Total=\"3956.53\"")])
        #expect(wrong.findings == [.totalDoesNotAddUp(stated: pesos(399_528), expected: pesos(369_528))])
    }

    @Test("The receipt of a Mexican payment lists the invoices it paid and asks for nothing")
    func mexicanReceipt() throws {
        let receipt = try read(NationalSamples.mexicanReceipt)
        #expect(receipt.kind == .receipt)
        #expect(receipt.currency == Currency("MXN"))
        #expect(receipt.lines.map(\.name) == ["H 2107", "FFFFFFFF-BBBB-4CCC-8DDD-EEEEEEEEEEEE"])
        #expect(receipt.lines.map(\.note) == ["AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE", ""])
        #expect(receipt.lines.map(\.total) == [pesos(365_653), pesos(34_347)])
        #expect(receipt.totals.payable == pesos(400_000))
        #expect(!receipt.isPayable)
        #expect(receipt.findings.isEmpty)
    }

    @Test("Mexico's invoices from before 2017 write their attributes with a small letter")
    func mexicanFromTheOldDays() throws {
        let invoice = try read(NationalSamples.mexicanFromTheOldDays)
        #expect(invoice.format.name == "CFDI 3.2")
        #expect(invoice.number == "12")
        #expect(invoice.seller.taxNumber == "HPA010101AA1")
        #expect(invoice.lines[0].quantity == 4)
        #expect(invoice.taxes.map(\.rate) == [16])
        #expect(invoice.totals.allowances == pesos(2_000))
        #expect(invoice.totals.payable == pesos(20_880))
        #expect(invoice.officialCodes.map(\.value) == ["ingreso", "Oaxaca"])
        #expect(invoice.findings.isEmpty)
    }

    @Test("Any XML file opens as a tree, with its attributes and its order")
    func anyFile() throws {
        let tree = try XMLTree.read(Data("\n<n:Ricevuta xmlns:n=\"urn:x\" versione=\"1.0\"><IdentificativoSdI> 77 </IdentificativoSdI><Lista><E/><E>b</E></Lista></n:Ricevuta>".utf8))
        #expect(tree.name == "Ricevuta")
        #expect(tree.attributes == ["versione": "1.0"])
        #expect(tree.children.map(\.name) == ["IdentificativoSdI", "Lista"])
        #expect(tree.children[0].text == "77")
        #expect(tree.children[1].children.map(\.text) == ["", "b"])
        #expect(throws: EInvoiceReader.Failure.unreadable) { try XMLTree.read(Data("Buongiorno".utf8)) }
    }

    @Test("Files of these countries with nothing of an invoice in them are refused", arguments: [
        "<FatturaElettronica><FatturaElettronicaHeader/></FatturaElettronica>", "<Faktura><Naglowek/></Faktura>", "<Comprobante/>",
        "<NotificaScarto><IdentificativoSdI>1</IdentificativoSdI></NotificaScarto>",
    ])
    func refused(xml: String) {
        #expect(throws: EInvoiceReader.Failure.notAnInvoice) { try EInvoiceReader.readAll(Data(xml.utf8)) }
    }
}
