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

    /// Keeps every invoice in `file`, once however often it is opened, and says what that told about the one `file` is at.
    func keep(_ file: EInvoiceFile, now: Date = Date()) throws -> Kept {
        let kept = try dbQueue.write { db in
            let records = try file.invoices.indices.map { position in
                let invoice = file.at(position)
                var record = try ReceivedRecord.filter(Column("digest") == invoice.digest).fetchOne(db)
                    ?? ReceivedRecord(invoice, addedAt: now)
                record.addedAt = now
                try record.save(db)
                return record
            }
            let record = records[file.position]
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
            let data = record.file.isEmpty ? try Self.holder(of: record, in: db)?.file : record.file
            let file = try EInvoiceFile(data: data ?? Data(), name: record.fileName).at(record.position)
            return (file, Kept(id: id, isPaid: record.paidAt != nil, findings: try Self.history(of: record, in: db)))
        }
    }

    /// A file with several invoices is stored once, with the first of them. This is the record that has it.
    private static func holder(of record: ReceivedRecord, in db: Database) throws -> ReceivedRecord? {
        try siblings(of: record).filter(sql: "length(file) > 0").fetchOne(db)
    }

    /// The other invoices out of the same file.
    private static func siblings(of record: ReceivedRecord) -> QueryInterfaceRequest<ReceivedRecord> {
        ReceivedRecord.filter(sql: "substr(digest, 1, 64) = ? AND id != ?", arguments: [String(record.digest.prefix(64)), record.id])
    }

    func setPaid(_ isPaid: Bool, id: String, now: Date = Date()) throws {
        try dbQueue.write { db in
            try db.execute(sql: "UPDATE received SET paidAt = ? WHERE id = ?", arguments: [isPaid ? now : nil, id])
        }
        announceChange()
    }

    /// Deletes one invoice. When it held the file for others out of the same one, the next of them takes the file over.
    func delete(id: String) throws {
        try dbQueue.write { db in
            guard let record = try ReceivedRecord.fetchOne(db, key: id) else { return }
            try record.delete(db)
            guard !record.file.isEmpty, var heir = try Self.siblings(of: record).order(Column("position")).fetchOne(db) else { return }
            heir.file = record.file
            try heir.update(db)
        }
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
    /// The file as it arrived. Empty for the second and later invoices of a file, which is stored with the first.
    var file: Data
    /// Which invoice of its file this is.
    var position: Int

    static let databaseTableName = "received"

    /// An invoice that says it was paid, or that never asks for money, is settled from the start.
    init(_ file: EInvoiceFile, addedAt: Date) {
        let invoice = file.invoice
        id = UUID().uuidString
        digest = file.digest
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
        paidAt = invoice.isPayable || invoice.isRefund ? nil : addedAt
        self.file = file.position == 0 ? file.data : Data()
        position = file.position
    }
}
