import Combine
import UIKit
import PayDayCore
import MidgarCore

/// Every e-invoice opened so far: what is still to pay on top, soonest first, and what is settled below.
final class ReceivedListViewController: UIViewController {
    private enum Section: Int { case open, settled }

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var received: [String: ReceivedSummary] = [:]
    private var cancellables = Set<AnyCancellable>()

    private lazy var dataSource = Source(tableView: tableView) { [weak self] tableView, indexPath, id in
        let cell = tableView.dequeueReusableCell(withIdentifier: InvoiceCell.reuseID, for: indexPath)
        guard let self, let invoiceCell = cell as? InvoiceCell, let summary = received[id] else { return cell }
        invoiceCell.configure(with: InvoiceRowModel(summary, today: Format.today()))
        invoiceCell.accessibilityCustomActions = accessibilityActions(for: summary)
        return invoiceCell
    }

    private final class Source: UITableViewDiffableDataSource<Section, String> {
        override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
            switch sectionIdentifier(for: section) {
            case .open: return String(localized: "To pay", comment: "Received invoices that are not paid yet: a list section and a status")
            case .settled: return String(localized: "Settled", comment: "List section of received invoices that are paid or need no payment")
            case nil: return nil
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "E-invoices you received", comment: "Title of the dashboard card and the list of received e-invoices")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        let add = UIBarButtonItem(systemItem: .add, primaryAction: UIAction { [weak self] _ in EInvoiceOpener.shared.pick(from: self) })
        add.accessibilityLabel = String(localized: "Open E-Invoice", comment: "Button that picks a received e-invoice file to read")
        navigationItem.rightBarButtonItem = add
        tableView.delegate = self
        tableView.register(InvoiceCell.self, forCellReuseIdentifier: InvoiceCell.reuseID)
        tableView.estimatedRowHeight = 68
        view.addSubview(tableView)
        tableView.pinEdges(to: view)
        dataSource.defaultRowAnimation = .fade
        NotificationCenter.default.publisher(for: .receivedDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.load() }
            .store(in: &cancellables)
        load()
    }

    private func load() {
        Task { [weak self] in
            let all = (try? await ReceivedRepository.shared.all()) ?? []
            self?.apply(all)
        }
    }

    private func apply(_ all: [ReceivedSummary]) {
        let previous = received
        received = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var snapshot = NSDiffableDataSourceSnapshot<Section, String>()
        for (section, summaries) in [(Section.open, all.filter(\.isOpen)), (.settled, all.filter { !$0.isOpen })] where !summaries.isEmpty {
            snapshot.appendSections([section])
            snapshot.appendItems(summaries.map(\.id), toSection: section)
        }
        snapshot.reconfigureItems(all.filter { previous[$0.id] != nil && previous[$0.id] != $0 }.map(\.id))
        dataSource.apply(snapshot, animatingDifferences: tableView.window != nil)
        contentUnavailableConfiguration = all.isEmpty ? emptyConfiguration() : nil
    }

    private func emptyConfiguration() -> UIContentUnavailableConfiguration {
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: "tray")
        configuration.imageProperties.tintColor = DesignSystem.Color.accent
        configuration.text = String(localized: "No e-invoices yet", comment: "Title of the empty list of received e-invoices")
        configuration.secondaryText = String(localized: "Open one here, or share it to Pay Day from Mail or Files.", comment: "Text of the empty list of received e-invoices")
        configuration.button = .prominentGlassCompat()
        configuration.button.title = String(localized: "Open E-Invoice", comment: "Button that picks a received e-invoice file to read")
        configuration.button.baseBackgroundColor = DesignSystem.Color.accent
        configuration.button.baseForegroundColor = .black
        configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in EInvoiceOpener.shared.pick(from: self) }
        configuration.secondaryButton = .plain()
        configuration.secondaryButton.title = ReceivedText.exampleTitle
        configuration.secondaryButtonProperties.primaryAction = UIAction { [weak self] _ in EInvoiceOpener.shared.openExample(over: self) }
        return configuration
    }

    private func setPaid(_ isPaid: Bool, _ summary: ReceivedSummary) {
        if isPaid { Haptics.success() } else { Haptics.tap() }
        Task { try? await ReceivedRepository.shared.setPaid(isPaid, id: summary.id) }
    }

    private func delete(_ summary: ReceivedSummary) {
        Haptics.warning()
        Task { try? await ReceivedRepository.shared.delete(id: summary.id) }
    }

    /// The switch between paid and unpaid, for the invoices that ask for money at all.
    private func paidAction(for summary: ReceivedSummary) -> (title: String, symbol: String, run: () -> Void)? {
        guard !summary.isRefund, summary.payableMinor > 0 else { return nil }
        let isPaid = summary.paidAt != nil
        return (
            isPaid ? ReceivedText.markUnpaid : ReceivedText.markPaid,
            isPaid ? "arrow.uturn.backward" : "checkmark.circle.fill",
            { [weak self] in self?.setPaid(!isPaid, summary) })
    }

    private func accessibilityActions(for summary: ReceivedSummary) -> [UIAccessibilityCustomAction] {
        var actions: [UIAccessibilityCustomAction] = []
        if let paid = paidAction(for: summary) {
            actions.append(UIAccessibilityCustomAction(name: paid.title) { _ in paid.run(); return true })
        }
        actions.append(UIAccessibilityCustomAction(name: String(localized: "Delete")) { [weak self] _ in self?.delete(summary); return true })
        return actions
    }

    private func summary(at indexPath: IndexPath) -> ReceivedSummary? {
        dataSource.itemIdentifier(for: indexPath).flatMap { received[$0] }
    }
}

extension ReceivedListViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard let summary = summary(at: indexPath) else { return }
        Haptics.tap()
        EInvoiceOpener.shared.open(id: summary.id, over: self)
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let summary = summary(at: indexPath), let paid = paidAction(for: summary) else { return nil }
        let action = UIContextualAction(style: .normal, title: paid.title) { _, _, done in paid.run(); done(true) }
        action.image = UIImage(systemName: paid.symbol)
        action.backgroundColor = DesignSystem.Color.paid
        return UISwipeActionsConfiguration(actions: [action])
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let summary = summary(at: indexPath) else { return nil }
        let action = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            self?.delete(summary)
            done(true)
        }
        action.image = UIImage(systemName: "trash")
        return UISwipeActionsConfiguration(actions: [action])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let summary = summary(at: indexPath) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            var actions: [UIMenuElement] = []
            if let paid = paidAction(for: summary) {
                actions.append(UIAction(title: paid.title, image: UIImage(systemName: paid.symbol)) { _ in paid.run() })
            }
            actions.append(UIAction(title: String(localized: "Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.delete(summary)
            })
            return UIMenu(children: actions)
        }
    }
}

extension InvoiceRowModel {
    /// A received invoice in the row the person's own documents use: the seller, the number with its due date, and
    /// whether it waits for money.
    init(_ received: ReceivedSummary, today: CalendarDate) {
        let isOverdue = received.isOverdue(on: today)
        let due = received.dueDate.flatMap(CalendarDate.init(iso8601:)).map { Format.date($0) }
        id = received.id
        number = received.seller
        client = [received.number, received.isOpen ? due : nil].compactMap(\.self).filter { !$0.isEmpty }.joined(separator: " · ")
        amount = Format.money(received.payable)
        if received.isRefund {
            (statusRaw, statusTitle) = ("accepted", Localized.name(DocumentType.creditNote))
        } else if isOverdue {
            (statusRaw, statusTitle) = ("overdue", Localized.name(DocumentStatus.overdue))
        } else if received.isOpen {
            (statusRaw, statusTitle) = ("awaiting", String(localized: "To pay", comment: "Received invoices that are not paid yet: a list section and a status"))
        } else {
            (statusRaw, statusTitle) = ("paid", Localized.name(DocumentStatus.paid))
        }
        accessibilityLabel = "\(number), \(client)"
        accessibilityValue = String(localized: "\(amount), \(statusTitle)", comment: "VoiceOver value for a document row: payable amount, document status")
    }
}
