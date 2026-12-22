import Foundation
import GRDB
import PayDayCore

extension Notification.Name {
    static let documentsDidChange = Notification.Name("payday.documentsDidChange")
}

/// Async access to stored documents. An actor so concurrent screens (dashboard,
/// list, editor) never race on the database queue.
actor InvoiceRepository {
    static let shared = InvoiceRepository()

    private let dbQueue: DatabaseQueue

    init(dbQueue: DatabaseQueue = DatabaseManager.shared.dbQueue) {
        self.dbQueue = dbQueue
    }

    func all() throws -> [Invoice] {
        try dbQueue.read { db in
            try DocumentRecord
                .order(Column("issueDate").desc, Column("updatedAt").desc)
                .fetchAll(db)
                .compactMap(\.invoice)
        }
    }

    func documents(ofType type: DocumentType) throws -> [Invoice] {
        try dbQueue.read { db in
            try DocumentRecord
                .filter(Column("type") == type.rawValue)
                .order(Column("issueDate").desc, Column("updatedAt").desc)
                .fetchAll(db)
                .compactMap(\.invoice)
        }
    }

    func fetch(id: String) throws -> Invoice? {
        try dbQueue.read { db in
            try DocumentRecord.fetchOne(db, key: id)?.invoice
        }
    }

    @discardableResult
    func save(_ invoice: Invoice) throws -> Invoice {
        try dbQueue.write { db in
            try DocumentRecord(invoice).save(db)
        }
        announceChange()
        return invoice
    }

    func delete(id: String) throws {
        _ = try dbQueue.write { db in
            try DocumentRecord.deleteOne(db, key: id)
        }
        announceChange()
    }

    private nonisolated func announceChange() {
        NotificationCenter.default.post(name: .documentsDidChange, object: nil)
    }

    /// Outstanding receivables: sum of payable amounts on issued, unpaid invoices
    /// in a single currency (summing mixed currencies would be meaningless).
    func outstandingMinorUnits(currencyCode: String) throws -> Int {
        let unpaid: Set<String> = ["sent", "viewed", "partiallyPaid", "overdue"]
        return try dbQueue.read { db in
            try Int.fetchOne(
                db,
                DocumentRecord
                    .filter(Column("type") == DocumentType.invoice.rawValue)
                    .filter(Column("currency") == currencyCode)
                    .filter(unpaid.contains(Column("status")))
                    .select(sum(Column("payableMinor")))) ?? 0
        }
    }

    func count(ofType type: DocumentType) throws -> Int {
        try dbQueue.read { db in
            try DocumentRecord.filter(Column("type") == type.rawValue).fetchCount(db)
        }
    }

    /// Mark a draft document as sent. A no-op for any other status so a share or
    /// transmission can never regress a paid/overdue invoice back to `sent`.
    @discardableResult
    func markSent(id: String) throws -> Invoice? {
        let sent = try dbQueue.write { db -> Invoice? in
            guard var invoice = try DocumentRecord.fetchOne(db, key: id)?.invoice,
                  invoice.status == .draft else { return nil }
            invoice.status = .sent
            try DocumentRecord(invoice).update(db)
            return invoice
        }
        if sent != nil { announceChange() }
        return sent
    }

    /// Sets where a stored document stands.
    func mark(id: String, as status: DocumentStatus) throws {
        let changed = try dbQueue.write { db -> Bool in
            guard var document = try DocumentRecord.fetchOne(db, key: id)?.invoice, document.status != status else { return false }
            document.status = status
            try DocumentRecord(document).update(db)
            return true
        }
        if changed { announceChange() }
    }

    /// Flip issued-but-unpaid invoices whose due date has passed to `overdue`.
    /// Idempotent; safe to call on every foreground.
    @discardableResult
    func refreshOverdue(today: CalendarDate) throws -> Int {
        try dbQueue.write { db in
            let candidates = try DocumentRecord
                .filter(Column("type") == DocumentType.invoice.rawValue)
                .filter([DocumentStatus.sent.rawValue, DocumentStatus.viewed.rawValue, DocumentStatus.partiallyPaid.rawValue].contains(Column("status")))
                .filter(Column("dueDate") < today.iso8601)
                .fetchAll(db)
            var changed = 0
            for record in candidates {
                guard var invoice = record.invoice else { continue }
                invoice.status = .overdue
                try DocumentRecord(invoice).update(db)
                changed += 1
            }
            return changed
        }
    }

    /// Stores the document that follows from `source`: the invoice for a quote, which counts as accepted from then on,
    /// or the receipt for a payment, which settles the invoice it is for.
    func follow(_ source: Invoice, by type: DocumentType, number: String, today: CalendarDate, dueInDays days: Int) throws -> Invoice {
        let next = source.followed(by: type, number: number, on: today, dueInDays: days)
        var settled = source
        switch source.type {
        case .estimate: settled.status = .accepted
        case .invoice where type == .receipt: settled.status = .paid
        default: break
        }
        try dbQueue.write { db in
            try DocumentRecord(settled).save(db)
            try DocumentRecord(next).save(db)
        }
        announceChange()
        return next
    }

    /// The lines of the person's earlier documents, the newest first and each once, for writing the same work again.
    func earlierLines(limit: Int = 200) throws -> [LineItem] {
        var seen: Set<String> = []
        return try all().filter { !ExampleTrade.isExample($0) }.prefix(300).flatMap(\.lines)
            .filter { !$0.name.trimmed.isEmpty && seen.insert($0.name.trimmed.lowercased()).inserted }
            .prefix(limit)
            .map { line in
                var line = line
                line.id = UUID().uuidString
                return line
            }
    }
}
