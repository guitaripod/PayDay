import Foundation
import PayDayCore

/// One set of documents a person looks at together: a kind, the invoices that wait for money, or one client's.
enum DocumentShelf: Hashable {
    case kind(DocumentType)
    case unpaid
    case overdue
    case client(id: String, name: String)

    /// The shelves of the Documents room, the kinds a country's people come for first.
    static func all(in country: SellerCountry) -> [DocumentShelf] {
        country.kinds.map(DocumentShelf.kind) + [.unpaid, .overdue]
    }

    var title: String {
        switch self {
        case .kind(let kind): return Localized.plural(kind)
        case .unpaid: return String(localized: "Unpaid", comment: "Sidebar row and list title: invoices that were sent and still wait for money")
        case .overdue: return String(localized: "Overdue")
        case .client(_, let name): return name
        }
    }

    var symbol: String {
        switch self {
        case .kind(let kind): return Localized.symbol(kind)
        case .unpaid: return "clock"
        case .overdue: return "exclamationmark.circle"
        case .client: return "person"
        }
    }

    /// What names the shelf among the sidebar's tabs.
    var identifier: String {
        switch self {
        case .kind(let kind): return "documents.\(kind.rawValue)"
        case .unpaid: return "documents.unpaid"
        case .overdue: return "documents.overdue"
        case .client(let id, _): return "client.\(id)"
        }
    }

    func holds(_ document: Invoice) -> Bool {
        switch self {
        case .kind(let kind): return document.type == kind
        case .unpaid: return document.isAwaitingPayment
        case .overdue: return document.type == .invoice && document.status == .overdue
        case .client(let id, _): return document.buyer.id == id
        }
    }

    /// The shelf's documents in the order they matter: what is owed longest first where money waits, else the newest.
    func arrange(_ documents: [Invoice]) -> [Invoice] {
        let held = documents.filter(holds)
        switch self {
        case .unpaid, .overdue:
            return held.enumerated().sorted { ($0.element.dueDate.iso8601, $0.offset) < ($1.element.dueDate.iso8601, $1.offset) }.map(\.element)
        case .kind, .client: return held
        }
    }

    /// The kind a new document gets when it is started here.
    func newKind(in country: SellerCountry) -> DocumentType {
        switch self {
        case .kind(let kind): return kind
        case .unpaid, .overdue: return .invoice
        case .client: return country.kinds[0]
        }
    }
}

extension Invoice {
    /// An invoice that is out with its client and not settled yet.
    var isAwaitingPayment: Bool {
        type == .invoice && [.sent, .viewed, .partiallyPaid, .overdue].contains(status)
    }

    /// Whether the person's words turn up in the number, the client, the subject, a line or the amount.
    func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return true }
        let amount = totals().summary.payableAmount
        let text = ([number, buyer.displayName, buyer.legalName, subject, note, amount.canonicalString, Format.money(amount)] + lines.map(\.name))
            .joined(separator: "\n")
        return words.allSatisfy { text.localizedStandardContains($0) }
    }
}
