import Combine
import Foundation
import PayDayCore
import MidgarCore

@MainActor
final class InvoiceListViewModel {
    let documentsPublisher = PassthroughSubject<[Invoice], Never>()

    var kind: DocumentType
    private let invoices: InvoiceRepository

    init(kind: DocumentType, invoices: InvoiceRepository = .shared) {
        self.kind = kind
        self.invoices = invoices
    }

    func load() {
        Task {
            do {
                if kind == .invoice { try? await invoices.refreshOverdue(today: Format.today()) }
                documentsPublisher.send(try await invoices.documents(ofType: kind))
            } catch {
                MidgarLog.error("list load failed: \(error)", category: .db)
                documentsPublisher.send([])
            }
        }
    }
}
