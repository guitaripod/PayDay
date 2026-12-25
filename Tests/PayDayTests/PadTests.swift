import CoreGraphics
import Foundation
import Testing
import PayDayCore
@testable import PayDay

/// The iPad's decisions: what stands on a shelf, what the sidebar counts, and how a window is shared out.
@Suite("The iPad's rooms")
struct PadTests {
    private static func document(
        _ type: DocumentType, _ number: String, _ status: DocumentStatus, client: String = "Juliana", day: Int = 1, price: Decimal = 150, currency: Currency = .eur
    ) -> Invoice {
        let issued = CalendarDate(year: 2026, month: 12, day: day)
        return Invoice(
            id: number, type: type, status: status, number: number, issueDate: issued, dueDate: issued.adding(days: 14), currency: currency,
            seller: Party(id: "seller", legalName: "Boa Vista"), buyer: Party(id: client, legalName: client),
            lines: [LineItem(id: "l", name: "Painting", quantity: 2, unitPrice: price)], subject: "Kitchen", note: "Five days")
    }

    private static let shelf = [
        document(.invoice, "INV-4", .sent, client: "Anna", day: 20), document(.invoice, "INV-3", .overdue, day: 9), document(.estimate, "EST-1", .sent, client: "Bruno", day: 8),
        document(.invoice, "INV-2", .paid, client: "Anna", day: 5), document(.invoice, "INV-1", .partiallyPaid, day: 2), document(.invoice, "INV-0", .draft, day: 1),
    ]

    @Test func unpaidHoldsWhatIsOutAndNotSettledLongestOwedFirst() {
        #expect(DocumentShelf.unpaid.arrange(Self.shelf).map(\.number) == ["INV-1", "INV-3", "INV-4"])
        #expect(DocumentShelf.overdue.arrange(Self.shelf).map(\.number) == ["INV-3"])
        #expect(DocumentShelf.kind(.invoice).arrange(Self.shelf).map(\.number) == ["INV-4", "INV-3", "INV-2", "INV-1", "INV-0"])
        #expect(DocumentShelf.client(id: "Anna", name: "Anna").arrange(Self.shelf).map(\.number) == ["INV-4", "INV-2"])
    }

    @Test func aNewDocumentIsOfTheShelfsKind() {
        let country = SellerCountry("DE")
        #expect(DocumentShelf.kind(.receipt).newKind(in: country) == .receipt)
        #expect(DocumentShelf.unpaid.newKind(in: country) == .invoice)
        #expect(DocumentShelf.client(id: "a", name: "A").newKind(in: country) == country.kinds[0])
    }

    @Test func everyShelfHasANameOfItsOwnAmongTheTabs() {
        for code in ["DE", "US", "JP", "BR"] {
            let shelves = DocumentShelf.all(in: SellerCountry(code))
            #expect(Set(shelves.map(\.identifier)).count == shelves.count)
            #expect(shelves.suffix(2) == [.unpaid, .overdue])
        }
    }

    @Test func aSearchFindsEveryWordWhereverItStands() {
        let invoice = Self.document(.invoice, "INV-2026-0042", .sent, client: "Café Morgenrot")
        for hit in ["0042", "cafe", "morgenrot 0042", "painting", "300", "KITCHEN", "", "  "] { #expect(invoice.matches(hit), "\(hit)") }
        #expect(!invoice.matches("cafe 0043"))
    }

    @MainActor @Test func theSidebarCountsTheShelvesAndWhatEachRecentClientOwes() {
        let snapshot = PadLedger.read(Self.shelf, in: SellerCountry("DE"))

        #expect(snapshot.counts[.kind(.invoice)] == 5)
        #expect(snapshot.counts[.kind(.estimate)] == 1)
        #expect(snapshot.counts[.unpaid] == 3)
        #expect(snapshot.counts[.overdue] == 1)
        #expect(snapshot.recentClients.map(\.name) == ["Anna", "Juliana", "Bruno"])
        #expect(snapshot.recentClients.map(\.owes) == [
            Format.money(Money(minorUnits: 30000, currency: .eur)), Format.money(Money(minorUnits: 60000, currency: .eur)), nil,
        ])
    }

    @MainActor @Test func sumsInTwoCurrenciesAreNotAddedUp() {
        let mixed = [Self.document(.invoice, "A", .sent, day: 9), Self.document(.invoice, "B", .sent, day: 8, currency: Currency("USD"))]
        #expect(PadLedger.read(mixed, in: SellerCountry("DE")).recentClients.first?.owes == Format.money(Money(minorUnits: 30000, currency: .eur)))
    }

    @Test(arguments: [(375, nil), (592, nil), (739, nil), (740, 340), (834, 350), (920, 386), (1194, 460), (1376, 460)] as [(CGFloat, CGFloat?)])
    func thePageStandsBesideTheFormOnlyWhereBothCanBeRead(width: CGFloat, form: CGFloat?) {
        #expect(EditorColumns.formWidth(in: width) == form)
        if let form { #expect(width - form >= EditorColumns.page) }
    }

    @Test(arguments: [320, 375, 540, 592, 756, 834, 920, 1158, 1194, 1376] as [CGFloat])
    func pagesFillTheRowWithoutRunningOver(width: CGFloat) {
        let columns = CGFloat(DocumentGalleryLayout.columns(in: width)), page = DocumentGalleryLayout.pageWidth(in: width)
        let row = columns * page + (columns - 1) * DocumentGalleryLayout.spacing + 2 * DocumentGalleryLayout.sideMargin(in: width)
        #expect(columns >= 2)
        #expect(row <= width && row > width - columns)
    }

    @Test func aNarrowWindowListsRowsUntilThePersonAsksForPages() {
        #expect(!DocumentGalleryLayout.showsPages(in: 375, wish: nil))
        #expect(DocumentGalleryLayout.showsPages(in: 592, wish: nil))
        #expect(DocumentGalleryLayout.showsPages(in: 375, wish: true))
        #expect(!DocumentGalleryLayout.showsPages(in: 1194, wish: false))
    }

    @Test func aDateOfThisYearLeavesTheYearOut() {
        let today = CalendarDate(year: 2026, month: 12, day: 25), english = Locale(identifier: "en_US")
        #expect(Format.shortDate(CalendarDate(year: 2026, month: 3, day: 7), today: today, locale: english) == "Mar 7")
        #expect(Format.shortDate(CalendarDate(year: 2025, month: 3, day: 7), today: today, locale: english) == "Mar 7, 2025")
    }

    @MainActor @Test func theFormTakesOverWhatSharingDidAndKeepsWhatWasWritten() {
        let stored = Self.document(.invoice, "INV-1", .draft)
        let model = InvoiceEditorViewModel(existing: stored)
        #expect(!model.hasUnsavedChanges)
        model.setSubject("Bathroom")
        #expect(model.hasUnsavedChanges)
        var sent = stored
        sent.status = .sent

        model.adopt(sent)

        #expect(model.invoice.status == .sent)
        #expect(model.invoice.subject == "Bathroom")
        #expect(model.hasUnsavedChanges)
        model.adopt(Self.document(.invoice, "INV-2", .paid))
        #expect(model.invoice.number == "INV-1")
    }
}
