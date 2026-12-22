import Foundation
import Testing
import UniformTypeIdentifiers
import UIKit
@testable import PayDay
import PayDayCore

/// Files made for these tests out of the signed Italian example.
enum SignedFiles {
    static func invoice() throws -> EInvoiceFile {
        try #require(ExampleEInvoice.file(for: .italy))
    }

    /// The example with one digit changed after it was signed.
    static func altered() throws -> Data {
        try replacing("<Numero>118/2026<", with: "<Numero>119/2026<", in: invoice().data)
    }

    /// The unsigned example with a second and a third invoice in it.
    static func batch() throws -> Data {
        let xml = try #require(String(data: invoice().envelope.content, encoding: .utf8))
        let start = try #require(xml.range(of: "<FatturaElettronicaBody>")).lowerBound
        let end = try #require(xml.range(of: "</FatturaElettronicaBody>")).upperBound
        let body = String(xml[start..<end])
        let more = ["119/2026", "120/2026"].map { body.replacingOccurrences(of: "118/2026", with: $0) }.joined()
        return Data(xml.replacingOccurrences(of: body, with: body + more).utf8)
    }

    static func replacing(_ old: String, with new: String, in data: Data) throws -> Data {
        var data = data
        data.replaceSubrange(try #require(data.range(of: Data(old.utf8))), with: Data(new.utf8))
        return data
    }
}

@Suite("Opening any file")
struct OpenedFileTests {
    private func document(_ data: Data, _ name: String) throws -> OpenedDocument? {
        guard case .document(let document) = try OpenedFile.open(data, name: name) else { return nil }
        return document
    }

    @Test("A signed invoice opens as an invoice, and says who signed it and that nothing changed since")
    func signedInvoice() throws {
        let file = try SignedFiles.invoice()
        #expect(file.envelope.isWrapped)
        #expect(file.envelope.contentName == "IT01234567897_00118.xml")
        #expect(file.envelope.mimeType == "application/xml")
        #expect(file.envelope.signatures.map(\.state) == [.intact])
        #expect(SignatureText.name(file.envelope.signatures[0]) == "Marco Colombo")
        #expect(!file.envelope.signatures[0].isOutsideValidity)
        #expect(file.invoice.number == "118/2026")
        #expect(file.findings.isEmpty)
    }

    @Test("The copy another app hands over is gone once it has been read, and a file kept elsewhere stays")
    func handedCopy() async throws {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let handed = home.appendingPathComponent("Documents/Inbox/contratto.xml.p7m")
        let own = home.appendingPathComponent("Documents/OpenedFileTests/contratto.xml.p7m")
        for url in [handed, own] {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try SignedFiles.invoice().data.write(to: url)
            guard case .invoice = try await OpenedFile.open(url).get() else { return #expect(Bool(false), "it is an invoice") }
        }
        #expect(!FileManager.default.fileExists(atPath: handed.path))
        #expect(FileManager.default.fileExists(atPath: own.path))
        try FileManager.default.removeItem(at: own.deletingLastPathComponent())
    }

    @Test("A signed invoice changed afterwards still opens, with the warning first")
    func alteredInvoice() throws {
        guard case .invoice(let file) = try OpenedFile.open(SignedFiles.altered(), name: "a.xml.p7m") else { return #expect(Bool(false), "it is an invoice") }
        #expect(file.invoice.number == "119/2026")
        #expect(file.findings == [.changedAfterSigning])
        #expect(SignatureText.state(of: file.envelope.signatures) == .altered)
    }

    @Test("A PDF without invoice data, XML of another kind and a locked PDF open for what they are")
    func documents() throws {
        let plain = InvoicePDFRenderer().render(DemoData.sampleInvoice())
        let pdf = try #require(try document(plain, "menu.pdf"))
        #expect(pdf.reason == .plainPDF)
        #expect(pdf.envelope.contentName == "menu.pdf")
        let receipt = try #require(try document(Data("<RicevutaConsegna><NomeFile>a.xml</NomeFile></RicevutaConsegna>".utf8), "RC_001.xml"))
        guard case .xml(let tree) = receipt.content else { return #expect(Bool(false), "it is XML") }
        #expect(tree.name == "RicevutaConsegna")
        #expect(receipt.reason == .notAnInvoice)
        #expect(try document(EInvoiceFileTests.lockedPDF(), "a.pdf")?.reason == .lockedPDF)
    }

    @Test("An e-mail opens with its words and its files, and a file in it opens like any other")
    func messages() throws {
        let invoice = try SignedFiles.invoice().data
        let mail = """
            From: =?utf-8?Q?Societ=C3=A0_Alfa?= <alfa@example.com>
            Subject: Fattura
            Content-Type: multipart/mixed; boundary=b

            --b
            Content-Type: text/plain; charset=utf-8

            Buongiorno
            --b
            Content-Type: application/pkcs7-mime; name=fattura.xml.p7m
            Content-Transfer-Encoding: base64

            \(invoice.base64EncodedString())
            --b--
            """
        let opened = try #require(try document(Data(mail.utf8), "postacert.eml"))
        guard case .message(let message) = opened.content else { return #expect(Bool(false), "it is a message") }
        #expect(message.from == "Società Alfa <alfa@example.com>")
        #expect(message.text == "Buongiorno")
        #expect(opened.envelope.mimeType == "message/rfc822")
        #expect(opened.envelope.contentName == "postacert.eml")
        #expect(opened.reason == nil)
        let attachment = try #require(message.attachments.first)
        guard case .invoice(let file) = try OpenedFile.enclosed(attachment.data, name: attachment.name) else { return #expect(Bool(false), "it is an invoice") }
        #expect(file.invoice.number == "118/2026")
    }

    @Test("A picture inside an e-mail is left to the system, a broken signature is not")
    func enclosedFiles() throws {
        guard case .document(let picture) = try OpenedFile.enclosed(Data([0x89, 0x50, 0x4E, 0x47]), name: "a.png") else { return #expect(Bool(false), "it is a picture") }
        guard case .other = picture.content else { return #expect(Bool(false), "the system shows it") }
        #expect(throws: EInvoiceFile.Failure.tooLarge) { try OpenedFile.enclosed(Data(count: FileEnvelope.largestFile + 1), name: "a.png") }
    }

    @Test("What holds nothing to read is refused, and says why")
    func refusals() {
        #expect(throws: EInvoiceFile.Failure.unreadable) { try OpenedFile.open(Data("Buongiorno".utf8), name: "a.txt") }
        #expect(throws: EInvoiceFile.Failure.unreadable) { try OpenedFile.open(Data(), name: "a.xml") }
        #expect(throws: EInvoiceFile.Failure.tooLarge) { try OpenedFile.open(Data(count: FileEnvelope.largestFile + 1), name: "a.xml") }
    }

    @Test("The name of what is inside loses the endings of the signatures and keeps one other apps know", arguments: [
        ("fattura.xml.p7m", "fattura.xml"), ("fattura.xml.P7M.p7m", "fattura.xml"), ("fattura.p7m", "fattura.xml"),
        ("fattura.xml (2).p7m", "fattura.xml (2).xml"), ("fattura.tsd", "fattura.xml"),
    ])
    func contentNames(name: String, expected: String) throws {
        #expect(try FileEnvelope(data: SignedFiles.invoice().data, name: name).contentName == expected)
    }

    @Test("The file picker offers signed files and e-mails beside XML and PDF")
    @MainActor
    func readableTypes() {
        let types = EInvoiceOpener.readableTypes
        for ending in ["xml", "pdf", "eml"] + FileEnvelope.signedEndings {
            #expect(types.contains { UTType(filenameExtension: ending)?.conforms(to: $0) ?? false }, "\(ending)")
        }
        #expect(UTType(filenameExtension: "p7m")?.identifier == "com.guitaripod.payday.signed-file")
    }

    @Test("Every failure an alert explains has its own words")
    @MainActor
    func explanations() {
        let failures: [EInvoiceFile.Failure] = [.unreadable, .tooLarge, .inaccessible, .signatureOnly, .encrypted]
        #expect(Set(failures.map { EInvoiceOpener.explanation(of: $0).title }).count == failures.count)
        #expect(EInvoiceOpener.explanation(of: .tooLarge).message.contains("60"))
    }
}

@Suite("The example invoices")
struct ExampleEInvoiceTests {
    @Test("Every country's example opens in its own format, adds up and warns of nothing", arguments: [
        (EInvoiceMarket.germany, "XRechnung 3.0"), (.france, "EN 16931"), (.italy, "FatturaPA FPR12"), (.poland, "KSeF FA (3)"),
        (.mexico, "CFDI 4.0"), (.peppol, "Peppol BIS Billing 3.0"), (.other, "XRechnung 3.0"),
    ])
    func formats(market: EInvoiceMarket, format: String) throws {
        let file = try #require(ExampleEInvoice.file(for: market))
        #expect(file.invoice.format.name == format)
        #expect(file.findings.isEmpty, "\(file.findings)")
        #expect(file.invoice.hasComparableTotals)
        #expect(file.invoice.lines.count == 3)
        #expect(!String(describing: file.invoice).contains("{{"))
        #expect(file.invoice.isPayable == (market != .mexico))
        #expect(file.invoice.dueDate.map { $0 > Format.today() } ?? true)
        let total = try #require(ReceivedTotals(file.invoice).result)
        #expect(total.amount == file.invoice.totals.payable)
    }

    @Test("Every country has names of its own to look for")
    func names() {
        #expect(Set(EInvoiceMarket.allCases.map(\.formats)).count == EInvoiceMarket.allCases.count)
        #expect(EInvoiceMarket(region: "SM") == .italy)
        #expect(EInvoiceMarket(region: "BE") == .peppol)
        #expect(EInvoiceMarket(region: "US") == .other)
        #expect(EInvoiceMarket(region: "") == .other)
    }
}

@Suite("The sums of a received invoice")
struct ReceivedTotalsTests {
    private func italian(_ edits: [(String, String)]) throws -> ReceivedInvoice {
        let data = try edits.reduce(SignedFiles.invoice().envelope.content) { try SignedFiles.replacing($1.0, with: $1.1, in: $0) }
        return try EInvoiceReader.read(data)
    }

    private func euros(_ cents: Int) -> Money { Money(minorUnits: cents, currency: .eur) }

    @Test("A plain invoice is net, VAT and total")
    func plain() throws {
        let totals = ReceivedTotals(try italian([]))
        #expect(totals.rows.map(\.amount) == [euros(166_000), euros(36_520)])
        #expect(totals.result?.amount == euros(202_520))
    }

    @Test("Tax kept back leads from the total to a smaller amount due, and stamp duty is listed where it counts")
    func deductions() throws {
        let invoice = try italian([
            ("<Divisa>EUR</Divisa>", "<Divisa>EUR</Divisa><DatiRitenuta><TipoRitenuta>RT01</TipoRitenuta><ImportoRitenuta>332.00</ImportoRitenuta><AliquotaRitenuta>20.00</AliquotaRitenuta></DatiRitenuta><DatiBollo><BolloVirtuale>SI</BolloVirtuale><ImportoBollo>2.00</ImportoBollo></DatiBollo>"),
            ("<ImportoTotaleDocumento>2025.20<", "<ImportoTotaleDocumento>2027.20<"), ("<ImportoPagamento>2025.20<", "<ImportoPagamento>1695.20<"),
        ])
        let totals = ReceivedTotals(invoice)
        #expect(totals.rows.map(\.amount) == [euros(166_000), euros(36_520), euros(200), euros(202_720), euros(-33_200)])
        #expect(totals.result?.amount == euros(169_520))
        #expect(totals.result?.name != ReceivedTotals(try italian([])).result?.name)
        #expect(invoice.findings.isEmpty, "\(invoice.findings)")
    }

    @Test("What was paid before and what the sender settles besides stand between the total and the amount due")
    func settlements() throws {
        let example = try #require(ExampleEInvoice.file(for: .poland))
        let xml = try #require(String(data: example.envelope.content, encoding: .utf8))
        let settled = xml.replacingOccurrences(
            of: "<Platnosc>", with: "<Rozliczenie><Obciazenia><Kwota>10.00</Kwota><Powod>Odsetki</Powod></Obciazenia><DoZaplaty>8811.88</DoZaplaty></Rozliczenie><Platnosc>")
        let totals = ReceivedTotals(try EInvoiceReader.read(Data(settled.utf8)))
        #expect(totals.rows.last?.name == "Odsetki")
        #expect(totals.rows.map(\.amount.minorUnits) == [715_600, 164_588, 880_188, 1_000])
        #expect(totals.result?.amount.minorUnits == 881_188)
    }
}

@Suite("Any XML file as rows")
struct XMLOutlineTests {
    private func outline(_ xml: String) throws -> XMLOutline {
        XMLOutline(try XMLTree.read(Data(xml.utf8)))
    }

    @Test("Attributes come before children, and stand behind a value that has nothing below it")
    func rows() throws {
        let outline = try outline("<a z=\"2\" b=\"1\"><c id=\"EUR\">5</c><d><e/></d></a>")
        #expect(outline.rows.map(\.name) == ["a", "@b", "@z", "c", "d", "e"])
        #expect(outline.rows[0].children == 1..<5)
        #expect(outline.rows[3].value == "5")
        #expect(outline.rows[3].remark == "id EUR")
        #expect(outline.rows[4].children == 5..<6)
        #expect(outline.path(of: 5) == ["a", "d"])
        #expect(outline.path(of: 0).isEmpty)
    }

    @Test("Whole levels are open at first, as many as fit")
    func openedAtFirst() throws {
        let leaves = String(repeating: "<l>1</l>", count: 30)
        let outline = try outline("<a><b>\(leaves)</b><c>\(leaves)</c></a>")
        #expect(outline.openedAtFirst(fitting: 40) == [0])
        #expect(outline.openedAtFirst(fitting: 63) == [0, 1, 2])
        #expect(try self.outline("<a>\(String(repeating: leaves, count: 4))</a>").openedAtFirst() == [0])
        #expect(try self.outline("<a/>").openedAtFirst().isEmpty)
    }

    @Test("A search finds names and values, whatever their case and accents, and stops at its limit")
    func search() throws {
        let outline = try outline("<fattura><Comune>Forlì</Comune><comune>Roma</comune><x>FORLI</x></fattura>")
        #expect(outline.found("forli") == [1, 3])
        #expect(outline.found("COMUNE") == [1, 2])
        #expect(outline.found("comune", limit: 1) == [1])
        #expect(outline.found("Milano").isEmpty)
    }
}
