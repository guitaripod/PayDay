import CoreImage
import PDFKit
import Testing
import UIKit
@testable import PayDay
import PayDayCore

/// The page a client reads, made for sellers in different countries and read back out of the PDF.
@Suite("The page of a quote, an invoice and a receipt")
struct DocumentPageTests {
    private func quote(_ country: String, _ type: DocumentType = .estimate, lines: Int = 5) -> Invoice {
        let seller = SellerCountry(country), defaults = seller.defaults
        let currency = Currency(defaults?.currencyCode ?? "EUR")
        let issued = CalendarDate(year: 2026, month: 12, day: 22)
        return Invoice(
            id: "page", type: type, status: type == .receipt ? .paid : .sent, number: "DOC-2026-0018", issueDate: issued, dueDate: issued.adding(days: 14), currency: currency,
            seller: Party(
                id: "seller", legalName: "Reforma Boa Vista Ltda", contactName: "Camila Andrade", email: "hello@boavista.example", phone: "+1 555 0142",
                address: PostalAddress(line1: "Rua das Acácias 215", city: "São Paulo", postalCode: "05429-000", region: "SP", countryCode: country),
                vatID: seller.isEuropean ? "\(country)318204775" : "", legalRegistrationID: "", taxNumber: seller.isEuropean ? "" : "12.345.678/0001-95"),
            buyer: Party(
                id: "buyer", legalName: "Juliana Martins", email: "client@mail.example",
                address: PostalAddress(line1: "Rua Harmonia 320", city: "São Paulo", postalCode: "05435-000", region: "SP", countryCode: country)),
            lines: (0..<lines).map {
                LineItem(id: "l\($0)", name: "Work number \($0 + 1)", details: $0.isMultiple(of: 2) ? "With everything that belongs to it" : "", quantity: 12,
                         unit: .hour, unitPrice: 85, vatRatePercent: defaults?.standardVATRatePercent ?? 0)
            },
            paymentMeans: PaymentMeans(
                iban: country == "DE" ? "DE89370400440532013000" : "", bic: "", accountName: "Reforma Boa Vista",
                pixKey: country == "BR" ? "contato@boavista.example" : "", details: country == "KR" ? "1234-567-890123" : ""),
            subject: "Kitchen renovation", paymentTerms: "Half on order, the rest when the work is done.", note: "Materials are included.")
    }

    private func picture(_ name: String, _ size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            NSAttributedString(string: name, attributes: [.font: UIFont.systemFont(ofSize: size.height * 0.6, weight: .heavy)]).draw(at: .zero)
        }
    }

    private func pages(_ invoice: Invoice, style: InvoicePDFRenderer.Style = .init()) throws -> PDFDocument {
        try #require(PDFDocument(data: InvoicePDFRenderer(style: style).render(invoice)))
    }

    /// The text of every QR code on the first page.
    private func codes(on invoice: Invoice) throws -> [String] {
        let document = try #require(PDFPicture.document(in: InvoicePDFRenderer().render(invoice)))
        return try codes(in: try #require(PDFPicture.page(1, of: document, width: 1654)))
    }

    private func codes(in image: CGImage) throws -> [String] {
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        return detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
    }

    @Test("A quote with a logo, a signature and everything filled in fits one page of the paper its country prints on", arguments: [
        ("MX", 612.0), ("US", 612), ("BR", 595.2), ("KR", 595.2), ("JP", 595.2), ("DE", 595.2),
    ])
    func onePage(country: String, width: Double) throws {
        let style = InvoicePDFRenderer.Style(logo: picture("Boa Vista", CGSize(width: 520, height: 120)), signature: picture("Camila", CGSize(width: 420, height: 160)), showsCredit: false)
        let document = try pages(quote(country), style: style)
        #expect(document.pageCount == 1)
        #expect(abs((document.page(at: 0)?.bounds(for: .mediaBox).width ?? 0) - width) < 1)
    }

    @Test("A long invoice runs over several numbered pages and loses no line")
    func pageFlow() throws {
        let document = try pages(quote("BR", .invoice, lines: 60))
        let text = document.string ?? ""
        #expect(document.pageCount > 1)
        for number in 1...60 { #expect(text.contains("Work number \(number)")) }
        for page in 1...document.pageCount { #expect(document.page(at: page - 1)?.string?.contains("\(page) / \(document.pageCount)") == true) }
    }

    @Test("The code on a Brazilian invoice pays by Pix, the one on a German invoice by SEPA transfer")
    func paymentCodes() throws {
        let brazil = quote("BR", .invoice), germany = quote("DE", .invoice)
        #expect(try codes(on: brazil) == [try #require(PixCode.payload(for: brazil))])
        #expect(try codes(on: germany) == [try #require(GiroCode.payload(for: germany))])
    }

    @Test("The code of a received invoice, shared as a picture, still pays the same transfer")
    func sharedCode() throws {
        let payload = try #require(GiroCode.payload(for: quote("DE", .invoice)))
        let picture = try #require(QRCode(payload)?.picture().cgImage)
        #expect(picture.width == picture.height && picture.width > 500)
        #expect(try codes(in: picture) == [payload])
    }

    @Test("A quote, a receipt and a settled invoice carry no code to pay with")
    func noCode() throws {
        var paid = quote("BR", .invoice)
        paid.status = .paid
        #expect(try codes(on: paid).isEmpty)
        #expect(try codes(on: quote("BR", .estimate)).isEmpty)
        #expect(try codes(on: quote("BR", .receipt)).isEmpty)
    }

    @Test("A page outside Europe never speaks of e-invoice rules, and only the free one names the app", arguments: ["KR", "BR", "US", "TW"])
    func plainPage(country: String) throws {
        let free = try #require(pages(quote(country)).string)
        #expect(free.contains("Generated by Pay Day"))
        for word in ["EN 16931", "BT-", "e-invoice", "VAT ID"] { #expect(!free.contains(word)) }
        let own = try #require(pages(quote(country), style: .init(showsCredit: false)).string)
        #expect(!own.contains("Pay Day"))
    }

    @Test("What was paid already is taken off the sum, and the page says so")
    func prepaid() throws {
        var invoice = quote("US", .invoice, lines: 1)
        invoice.prepaidMinorUnits = 50000
        let text = try #require(pages(invoice).string)
        #expect(text.contains("Already paid"))
        #expect(text.contains(Format.money(Money(minorUnits: 52000, currency: Currency("USD")))))
    }

    @Test("A receipt says from whom, how much and for which document")
    func receipt() throws {
        var receipt = quote("US", .receipt, lines: 1)
        receipt.precedingInvoiceNumber = "INV-2026-0053"
        receipt.paymentMeans.method = .cash
        let text = try #require(pages(receipt).string)
        for words in ["Juliana Martins", "INV-2026-0053", "Cash", "For:", "Kitchen renovation", Format.money(Money(minorUnits: 102000, currency: Currency("USD")))] { #expect(text.contains(words), "\(words)") }
    }

    @Test("Two tax rates are told apart by the country's word for the tax, each with the sum it is charged on", arguments: [("JP", "Consumption tax"), ("KR", "VAT"), ("DE", "VAT")])
    func taxRates(country: String, tax: String) throws {
        var receipt = quote(country, .receipt, lines: 2)
        receipt.lines[1].vatRatePercent = 8
        let page = try #require(pages(receipt).string)
        let text = String(page.unicodeScalars.filter { !(0x2066...0x2069).contains($0.value) })
        #expect(text.contains("\(tax) 8% on"), "\(text)")
        #expect(!text.contains("Standard rate"))
        #expect(text.contains("VAT BREAKDOWN") == SellerCountry(country).isEuropean)
    }

    @Test("A document becomes one picture per page, in its order")
    func pictures() throws {
        let one = PDFPicture.files(of: InvoicePDFRenderer().render(quote("KR")), named: "DOC")
        #expect(one.map(\.name) == ["DOC.png"])
        let image = try #require(UIImage(data: one[0].data))
        #expect(image.size.width * image.scale == 1654)
        let many = PDFPicture.files(of: InvoicePDFRenderer().render(quote("KR", .invoice, lines: 60)), named: "DOC")
        #expect(many.count > 1 && many.map(\.name) == (1...many.count).map { "DOC-\($0).png" })
        #expect(PDFPicture.files(of: Data("no pdf".utf8), named: "DOC").isEmpty)
    }

    @Test("Files shared together arrive together, and the next ones replace them")
    func sharedFiles() throws {
        let first = try #require(TemporaryFile.write([("a.png", Data([1])), ("b.png", Data([2]))], for: .sending))
        #expect(first.map(\.lastPathComponent) == ["a.png", "b.png"])
        #expect(try first.map { try Data(contentsOf: $0) } == [Data([1]), Data([2])])
        let second = try #require(TemporaryFile.write([("c.pdf", Data([3]))], for: .sending))
        #expect(!FileManager.default.fileExists(atPath: first[0].path) && FileManager.default.fileExists(atPath: second[0].path))
    }
}

/// The logo and the signature live in one folder of the app, so these run one after the other and leave it as it was.
@Suite("Logo and signature", .serialized)
struct BrandImagesTests {
    /// A dark stroke on greyish paper, as a phone sees it.
    private func photo() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1500), format: format).image { context in
            UIColor(white: 0.86, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2000, height: 1500))
            UIColor(red: 0.05, green: 0.08, blue: 0.4, alpha: 1).setFill()
            context.fill(CGRect(x: 700, y: 600, width: 600, height: 60))
        }
    }

    private func startingEmpty(_ body: () throws -> Void) throws {
        let before = BrandImages.Kind.allCases.map { (kind: $0, image: BrandImages.image($0)) }
        BrandImages.removeAll()
        defer {
            BrandImages.removeAll()
            for picture in before { if let image = picture.image { try? BrandImages.save(image, as: picture.kind) } }
        }
        try body()
    }

    @Test("A picture is kept opaque and no larger than a page can show, and goes when it is removed")
    func keeping() throws {
        try startingEmpty {
            try BrandImages.save(photo(), as: .logo)
            let kept = try #require(BrandImages.image(.logo)?.cgImage)
            #expect(max(kept.width, kept.height) == 900)
            #expect([.none, .noneSkipLast, .noneSkipFirst].contains(kept.alphaInfo))
            #expect(BrandImages.image(.signature) == nil)
            BrandImages.remove(.logo)
            #expect(BrandImages.image(.logo) == nil)
        }
    }

    @Test("A photo of a signature is cut down to the ink, and the paper around it turns white")
    func ink() throws {
        let ink = try #require(BrandImages.inkOnly(photo()).cgImage)
        #expect(ink.width < 400 && ink.height < 120 && ink.width > ink.height * 3)
    }

    @Test("Only Pro puts the signature on a page and takes the app's name off it")
    func proStyle() throws {
        try startingEmpty {
            try BrandImages.save(photo(), as: .logo)
            try BrandImages.save(photo(), as: .signature)
            let free = InvoicePDFRenderer.Style.own(isPro: false), pro = InvoicePDFRenderer.Style.own(isPro: true)
            #expect(free.logo != nil && free.signature == nil && free.showsCredit)
            #expect(pro.logo != nil && pro.signature != nil && !pro.showsCredit)
        }
    }
}
