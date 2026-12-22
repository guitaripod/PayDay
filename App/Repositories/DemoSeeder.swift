import Foundation
import GRDB
import PayDayCore
import MidgarCore

/// Seeds worked examples on first launch, so a new user (and App Review) sees
/// real output before typing anything. In Europe that is an example business
/// with two invoices and a quote; it stays recognisable
/// (`BusinessProfile.isDemo`), so it never pre-fills a real invoice and is
/// replaced by the user's own on setup. Elsewhere it is one quote or receipt in
/// the person's language and currency, with the seller's place left empty.
///
/// Runs **synchronously in a single transaction before any UI is built**: the
/// dashboard/list load on `viewDidLoad`/`viewWillAppear`, so an async seed would
/// race them and the screen would show empty until the next reload.
@MainActor
enum DemoSeeder {
    static func seedIfNeeded(
        dbQueue: DatabaseQueue = DatabaseManager.shared.dbQueue, country: SellerCountry = .ofDevice, today: CalendarDate = Format.today()
    ) {
        guard !AppSettings.didSeedDemo else { return }
        do {
            try dbQueue.write { db in
                if country.leadsWithWriting {
                    try DocumentRecord(ExampleTrade.document(in: country, today: today)).insert(db)
                } else {
                    try seedStudio(in: db, today: today)
                }
            }
            AppSettings.didSeedDemo = true
            MidgarLog.info("seeded demo data", category: .db)
        } catch {
            MidgarLog.error("demo seed failed: \(error)", category: .db)
        }
    }

    private static func seedStudio(in db: Database, today: CalendarDate) throws {
        try BusinessRecord(BusinessProfile.demo()).insert(db)
        let documents = [DemoData.sampleInvoice(), DemoData.sampleIntraCommunityInvoice(), DemoData.sampleEstimate()]
        for (index, document) in documents.enumerated() {
            try ClientRecord(document.buyer).insert(db)
            try DocumentRecord(document.dated(today.adding(days: index - documents.count))).insert(db)
        }
        try SequenceRecord(NumberSequence(
            type: .invoice, template: NumberSequence.defaultTemplate(for: .invoice), nextValue: 9)).insert(db)
        try SequenceRecord(NumberSequence(
            type: .estimate, template: NumberSequence.defaultTemplate(for: .estimate), nextValue: 4)).insert(db)
    }
}

private extension Invoice {
    /// The same document written on `date`, with as long to pay it as before.
    func dated(_ date: CalendarDate) -> Invoice {
        var moved = self
        moved.issueDate = date
        moved.dueDate = date.adding(days: issueDate.days(until: dueDate))
        return moved
    }
}
