import Foundation
import GRDB
import MidgarCore

/// It is `@unchecked Sendable` because `dbQueue` is assigned once in `init` and GRDB's `DatabaseQueue` serializes every
/// read and write, so no state of this type changes after construction.
final class DatabaseManager: @unchecked Sendable {
    static let shared = DatabaseManager()

    let dbQueue: DatabaseQueue

    /// Opens the on-disk store. A corrupt store, a failed migration or a sandbox problem degrades to an in-memory
    /// database, which cannot fail to open, so the app still launches instead of crash-looping; the failure is logged.
    private init() {
        do {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let dir = support.appendingPathComponent("payday", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let path = dir.appendingPathComponent("payday.sqlite").path
            let queue = try DatabaseQueue(path: path)
            try Self.runMigrations(queue)
            dbQueue = queue
            MidgarLog.info("database opened at \(path)", category: .db)
        } catch {
            MidgarLog.error("database open failed, falling back to in-memory: \(error)", category: .db)
            // swiftlint:disable:next force_try
            let queue = try! DatabaseQueue()
            try? Self.runMigrations(queue)
            dbQueue = queue
        }
    }

    init(inMemoryName: String) throws {
        dbQueue = try DatabaseQueue(named: inMemoryName)
        try Self.runMigrations(dbQueue)
    }

    /// Wipe all on-device business data — used by account deletion. The schema
    /// (tables + migrations) is kept; only rows are removed.
    func eraseAllData() throws {
        try dbQueue.write { db in
            for table in ["documents", "clients", "business", "sequences", "received"] {
                try db.execute(sql: "DELETE FROM \(table)")
            }
        }
    }

    private static func runMigrations(_ db: DatabaseQueue) throws {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "documents") { t in
                t.primaryKey("id", .text)
                t.column("type", .text).notNull()
                t.column("status", .text).notNull().indexed()
                t.column("number", .text).notNull()
                t.column("clientId", .text).notNull()
                t.column("clientName", .text).notNull()
                t.column("issueDate", .text).notNull()
                t.column("dueDate", .text).notNull()
                t.column("currency", .text).notNull()
                t.column("payableMinor", .integer).notNull().defaults(to: 0)
                t.column("updatedAt", .datetime).notNull()
                t.column("payload", .blob).notNull()
            }
            try db.create(table: "clients") { t in
                t.primaryKey("id", .text)
                t.column("name", .text).notNull().indexed()
                t.column("countryCode", .text).notNull()
                t.column("vatID", .text).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.column("payload", .blob).notNull()
            }
            try db.create(table: "business") { t in
                t.primaryKey("id", .integer)
                t.column("payload", .blob).notNull()
            }
            try db.create(table: "sequences") { t in
                t.primaryKey("type", .text)
                t.column("template", .text).notNull()
                t.column("nextValue", .integer).notNull().defaults(to: 1)
            }
        }
        migrator.registerMigration("v2") { db in
            try db.create(table: "received") { t in
                t.primaryKey("id", .text)
                t.column("digest", .text).notNull().unique()
                t.column("seller", .text).notNull()
                t.column("sellerKey", .text).notNull().indexed()
                t.column("number", .text).notNull()
                t.column("iban", .text).notNull()
                t.column("issueDate", .text)
                t.column("dueDate", .text)
                t.column("currency", .text).notNull()
                t.column("payableMinor", .integer).notNull()
                t.column("isRefund", .boolean).notNull()
                t.column("fileName", .text).notNull()
                t.column("addedAt", .datetime).notNull()
                t.column("paidAt", .datetime)
                t.column("file", .blob).notNull()
            }
        }
        migrator.registerMigration("v3") { db in
            try db.alter(table: "received") { t in
                t.add(column: "position", .integer).notNull().defaults(to: 0)
            }
        }
        try migrator.migrate(db)
    }
}
