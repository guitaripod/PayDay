import Combine
import UIKit
import PayDayCore
import MidgarCore

/// What the iPad's sidebar says about the business: its name and logo, what is still to come in, how many documents
/// stand on each shelf and who was written to last. Read again whenever any of it changes.
@MainActor
final class PadLedger {
    struct Client: Hashable {
        let id: String
        let name: String
        /// What the client still has to pay, or nil when that is nothing.
        let owes: String?
    }

    struct Snapshot: Equatable {
        var businessName = ""
        var logo: UIImage?
        var outstanding = ""
        var counts: [DocumentShelf: Int] = [:]
        var toPay = 0
        var recentClients: [Client] = []
    }

    let changes = PassthroughSubject<Snapshot, Never>()
    private(set) var snapshot = Snapshot()

    private let country: SellerCountry
    private var cancellables = Set<AnyCancellable>()
    private var loading: Task<Void, Never>?

    private static let shownClients = 5

    init(country: SellerCountry = .ofDevice) {
        self.country = country
    }

    func start() {
        let names: [Notification.Name] = [.documentsDidChange, .receivedDidChange, .businessDidChange, .brandDidChange, UIApplication.didBecomeActiveNotification]
        Publishers.MergeMany(names.map { NotificationCenter.default.publisher(for: $0) })
            .debounce(for: .milliseconds(60), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.load() }
            .store(in: &cancellables)
        load()
    }

    func load() {
        loading?.cancel()
        loading = Task { [weak self] in
            _ = try? await InvoiceRepository.shared.refreshOverdue(today: Format.today())
            let documents = (try? await InvoiceRepository.shared.all()) ?? []
            let received = (try? await ReceivedRepository.shared.all()) ?? []
            let profile = try? await BusinessRepository.shared.load()
            let owed = (try? await InvoiceRepository.shared.outstandingMinorUnits(currencyCode: AppSettings.defaultCurrencyCode)) ?? 0
            guard let self, !Task.isCancelled else { return }
            var next = Self.read(documents, in: country)
            next.outstanding = Format.money(Money(minorUnits: owed, currency: Currency(AppSettings.defaultCurrencyCode)))
            next.toPay = received.filter(\.isOpen).count
            if let profile, profile.isConfigured || Self.showsDemoAsOwn { next.businessName = profile.seller.displayName }
            next.logo = next.businessName.isEmpty ? nil : BrandImages.image(.logo)
            guard next != snapshot else { return }
            snapshot = next
            changes.send(next)
        }
    }

    /// The counts and the clients written to last, without the example's made-up one.
    static func read(_ documents: [Invoice], in country: SellerCountry) -> Snapshot {
        var snapshot = Snapshot()
        for shelf in DocumentShelf.all(in: country) { snapshot.counts[shelf] = documents.filter(shelf.holds).count }
        var seen: Set<String> = []
        snapshot.recentClients = documents
            .filter { !$0.buyer.id.isEmpty && !$0.buyer.displayName.trimmed.isEmpty && !ExampleTrade.isExample($0) }
            .filter { seen.insert($0.buyer.id).inserted }
            .prefix(shownClients)
            .map { Client(id: $0.buyer.id, name: $0.buyer.displayName, owes: owed(by: $0.buyer.id, in: documents)) }
        return snapshot
    }

    /// The sum of a client's unpaid invoices in the currency of the newest one; sums in two currencies do not add up.
    private static func owed(by client: String, in documents: [Invoice]) -> String? {
        let open = documents.filter { $0.buyer.id == client && $0.isAwaitingPayment }
        guard let currency = open.first?.currency else { return nil }
        let sum = open.filter { $0.currency == currency }.map { $0.totals().summary.payableAmount.minorUnits }.reduce(0, +)
        return sum > 0 ? Format.money(Money(minorUnits: sum, currency: currency)) : nil
    }

    private static var showsDemoAsOwn: Bool {
        #if DEBUG
        return DemoWorld.isActive
        #else
        return false
        #endif
    }
}
