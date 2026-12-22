import Foundation
import GRDB
import PayDayCore

extension Notification.Name {
    static let receivedDidChange = Notification.Name("payday.receivedDidChange")
}

/// One received e-invoice as the list shows it, without the file itself.
struct ReceivedSummary: Decodable, FetchableRecord, Sendable, Equatable {
    let id: String
    let seller: String
    let number: String
    let dueDate: String?
    let currency: String
    let payableMinor: Int
    let isRefund: Bool
    let paidAt: Date?

    var payable: Money { Money(minorUnits: payableMinor, currency: Currency(currency)) }

    /// Whether the person still has to pay it.
    var isOpen: Bool { paidAt == nil && !isRefund && payableMinor > 0 }

    func isOverdue(on today: CalendarDate) -> Bool {
        guard isOpen, let dueDate else { return false }
        return dueDate < today.iso8601
    }
}

/// The e-invoices a person opened, kept with their original files so each can be read and paid again, and so a new one
/// can be compared with what the same seller sent before.
actor ReceivedRepository {
    static let shared = ReceivedRepository()

    /// What keeping a file told about it.
    struct Kept: Sendable, Equatable {
        let id: String
        let isPaid: Bool
        let findings: [ReceivedInvoiceFinding]
    }

    private let dbQueue: DatabaseQueue

    init(dbQueue: DatabaseQueue = DatabaseManager.shared.dbQueue) {
        self.dbQueue = dbQueue
    }

    /// Keeps `file`, once however often it is opened.
    func keep(_ file: EInvoiceFile, now: Date = Date()) throws -> Kept {
        let kept = try dbQueue.write { db in
            let digest = file.digest
            var record = try ReceivedRecord.filter(Column("digest") == digest).fetchOne(db)
                ?? ReceivedRecord(file, digest: digest, addedAt: now)
            record.addedAt = now
            try record.save(db)
            return Kept(id: record.id, isPaid: record.paidAt != nil, findings: try Self.history(of: record, in: db))
        }
        announceChange()
        return kept
    }

    /// Open invoices first, the ones due soonest on top; what is settled follows, newest first.
    func all() throws -> [ReceivedSummary] {
        let summaries = try dbQueue.read { db in
            try ReceivedSummary.fetchAll(db, sql: """
                SELECT id, seller, number, dueDate, currency, payableMinor, isRefund, paidAt FROM received ORDER BY addedAt DESC
                """)
        }
        let open = summaries.filter(\.isOpen).enumerated().sorted {
            ($0.element.dueDate ?? "9999", $0.offset) < ($1.element.dueDate ?? "9999", $1.offset)
        }
        return open.map(\.element) + summaries.filter { !$0.isOpen }
    }

    /// The kept file with `id`, read again from its original bytes.
    func file(id: String) throws -> (file: EInvoiceFile, kept: Kept)? {
        try dbQueue.read { db in
            guard let record = try ReceivedRecord.fetchOne(db, key: id) else { return nil }
            let file = try EInvoiceFile(data: record.file, name: record.fileName)
            return (file, Kept(id: id, isPaid: record.paidAt != nil, findings: try Self.history(of: record, in: db)))
        }
    }

    func setPaid(_ isPaid: Bool, id: String, now: Date = Date()) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE received SET paidAt = ? WHERE id = ?", arguments: [isPaid ? now : nil, id])
        }
        announceChange()
    }

    func delete(id: String) throws {
        _ = try dbQueue.write { db in try ReceivedRecord.deleteOne(db, key: id) }
        announceChange()
    }

    /// Compares an invoice with the same seller's others: an account that changed since the one before is how invoice
    /// fraud looks, and a number seen before with other contents is a correction or a mistake.
    private static func history(of record: ReceivedRecord, in db: Database) throws -> [ReceivedInvoiceFinding] {
        guard !record.sellerKey.isEmpty else { return [] }
        let others = ReceivedRecord.filter(Column("sellerKey") == record.sellerKey && Column("id") != record.id)
        var findings: [ReceivedInvoiceFinding] = []
        if !record.iban.isEmpty {
            let previous = try String.fetchOne(db, others
                .filter(Column("iban") != "" && Column("issueDate") <= (record.issueDate ?? "9999"))
                .order(Column("issueDate").desc, Column("addedAt").desc)
                .select(Column("iban")))
            if let previous, previous != record.iban { findings.append(.changedIBAN(previous: previous)) }
        }
        if !record.number.isEmpty, try others.filter(Column("number") == record.number).fetchCount(db) > 0 {
            findings.append(.numberSeenBefore)
        }
        return findings
    }

    private nonisolated func announceChange() {
        NotificationCenter.default.post(name: .receivedDidChange, object: nil)
    }
}

struct ReceivedRecord: Codable, FetchableRecord, PersistableRecord, Sendable {
    var id: String
    var digest: String
    var seller: String
    /// The seller's VAT ID, or its name when it has none: what makes two invoices come from the same business.
    var sellerKey: String
    var number: String
    var iban: String
    var issueDate: String?
    var dueDate: String?
    var currency: String
    var payableMinor: Int
    var isRefund: Bool
    var fileName: String
    var addedAt: Date
    var paidAt: Date?
    var file: Data

    static let databaseTableName = "received"

    init(_ file: EInvoiceFile, digest: String, addedAt: Date) {
        let invoice = file.invoice
        id = UUID().uuidString
        self.digest = digest
        seller = invoice.seller.displayName
        sellerKey = invoice.seller.vatID.isEmpty
            ? invoice.seller.displayName.lowercased()
            : invoice.seller.vatID.normalizedVATID
        number = invoice.number
        iban = invoice.transfer?.iban ?? ""
        issueDate = invoice.issueDate?.iso8601
        dueDate = invoice.dueDate?.iso8601
        currency = invoice.currency.code
        payableMinor = abs(invoice.totals.payable?.minorUnits ?? 0)
        isRefund = invoice.isRefund
        fileName = file.name
        self.addedAt = addedAt
        self.file = file.data
    }
}
