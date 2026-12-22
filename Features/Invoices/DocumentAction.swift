import UIKit
import PayDayCore

/// What a person can do with a document from its row. The list and the dashboard offer the same things in the same words.
enum DocumentAction: Hashable {
    case markPaid, markSent, markAccepted, markDeclined, makeInvoice, makeReceipt, duplicate, delete

    /// What `document` is ready for, the likeliest next step first.
    static func nextSteps(for document: Invoice) -> [DocumentAction] {
        var steps: [DocumentAction] = []
        switch document.type {
        case .invoice, .creditNote:
            if document.status != .paid { steps.append(.markPaid) }
            if document.status == .draft { steps.append(.markSent) }
            if document.type == .invoice { steps.append(.makeReceipt) }
        case .estimate:
            steps.append(.makeInvoice)
            if document.status == .draft { steps.append(.markSent) }
            if document.status != .accepted { steps.append(.markAccepted) }
            if ![.draft, .declined].contains(document.status) { steps.append(.markDeclined) }
            steps.append(.makeReceipt)
        case .receipt:
            break
        }
        return steps
    }

    var title: String {
        switch self {
        case .markPaid: return String(localized: "Mark Paid")
        case .markSent: return String(localized: "Mark Sent")
        case .markAccepted: return String(localized: "Mark Accepted", comment: "Menu item on a quote: the client said yes")
        case .markDeclined: return String(localized: "Mark Declined", comment: "Menu item on a quote: the client said no")
        case .makeInvoice: return String(localized: "Convert to Invoice")
        case .makeReceipt: return String(localized: "Create Receipt", comment: "Menu item and button: writes the receipt for a paid invoice or quote")
        case .duplicate: return String(localized: "Duplicate")
        case .delete: return String(localized: "Delete")
        }
    }

    /// The title where a swiped row has room for one word: what `document` will be afterwards.
    func shortTitle(for document: Invoice) -> String {
        if let state = nextState {
            var marked = document
            marked.status = state
            return Localized.state(of: marked)
        }
        switch self {
        case .makeInvoice: return Localized.name(.invoice)
        case .makeReceipt: return Localized.name(.receipt)
        default: return title
        }
    }

    /// Where the document stands once it is marked, or nil for an action that marks nothing.
    private var nextState: DocumentStatus? {
        switch self {
        case .markPaid: return .paid
        case .markSent: return .sent
        case .markAccepted: return .accepted
        case .markDeclined: return .declined
        case .makeInvoice, .makeReceipt, .duplicate, .delete: return nil
        }
    }

    var symbol: String {
        switch self {
        case .markPaid: return "checkmark.circle.fill"
        case .markSent: return "paperplane.fill"
        case .markAccepted: return "hand.thumbsup.fill"
        case .markDeclined: return "hand.thumbsdown.fill"
        case .makeInvoice: return "arrow.right.circle.fill"
        case .makeReceipt: return "checkmark.rectangle.portrait.fill"
        case .duplicate: return "plus.square.on.square"
        case .delete: return "trash"
        }
    }

    @MainActor var color: UIColor {
        switch self {
        case .markPaid, .markAccepted, .makeReceipt: return DesignSystem.Color.paid
        case .markSent, .duplicate: return DesignSystem.Color.sent
        case .makeInvoice: return DesignSystem.Color.accent
        case .markDeclined, .delete: return DesignSystem.Color.overdue
        }
    }

    @MainActor func playHaptic() {
        switch self {
        case .duplicate: Haptics.tap()
        case .delete, .markDeclined: Haptics.warning()
        default: Haptics.success()
        }
    }

    /// Carries it out, and returns the document that follows when it made one.
    func perform(
        on document: Invoice, in invoices: InvoiceRepository = .shared, business: BusinessRepository = .shared, today: CalendarDate
    ) async throws -> Invoice? {
        switch self {
        case .markSent: try await invoices.markSent(id: document.id)
        case .markPaid: try await invoices.mark(id: document.id, as: .paid)
        case .markAccepted: try await invoices.mark(id: document.id, as: .accepted)
        case .markDeclined: try await invoices.mark(id: document.id, as: .declined)
        case .delete: try await invoices.delete(id: document.id)
        case .duplicate:
            let number = try await Self.number(for: document.type, from: business, on: today)
            try await invoices.save(document.copied(number: number, on: today))
        case .makeInvoice, .makeReceipt:
            let type: DocumentType = self == .makeInvoice ? .invoice : .receipt
            let number = try await Self.number(for: type, from: business, on: today)
            return try await invoices.follow(
                document, by: type, number: number, today: today, dueInDays: AppSettings.defaultPaymentTermDays)
        }
        return nil
    }

    private static func number(for type: DocumentType, from business: BusinessRepository, on today: CalendarDate) async throws -> String {
        do {
            return try await business.nextNumber(for: type, on: today)
        } catch {
            throw NumberError()
        }
    }

    private struct NumberError: LocalizedError {
        var errorDescription: String? { String(localized: "Couldn't allocate a number. Try again.") }
    }
}

extension UIMenu {
    /// The menu of a document's row: open it, take the next step, write it again or delete it.
    @MainActor
    static func forDocument(_ document: Invoice, open: @escaping () -> Void, perform: @escaping (DocumentAction) -> Void) -> UIMenu {
        let first = UIAction(title: String(localized: "Open"), image: UIImage(systemName: "doc.text")) { _ in open() }
        let actions = (DocumentAction.nextSteps(for: document) + [.duplicate, .delete]).map { action in
            UIAction(title: action.title, image: UIImage(systemName: action.symbol), attributes: action == .delete ? .destructive : []) { _ in
                perform(action)
            }
        }
        return UIMenu(children: [first] + actions)
    }
}
