import Combine
import MidgarBoardUI
import MidgarPortal
import MidgarUI
import UIKit
import MidgarCore

/// Settings: the Midgar portal card on top of MidgarUI's settings list with Pay Day's sections, hosted as a child so
/// the screen can sit in the Settings split view's primary column. The sections hold the business profile, defaults,
/// appearance, Pro status, credit balance, and the legal/support links App Review expects.
///
/// Rows read their values when built, so a change is shown by building them again with ``refreshList()``.
final class SettingsViewController: UIViewController {
    static let appStoreID = "6779927672"
    static let appStoreURL = URL(string: "https://apps.apple.com/app/id\(appStoreID)")!
    static let writeReviewURL = URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")!

    var isPremium = ProAccess.shared.isPro
    var balance = CreditsModel.shared.balance
    private var cancellables = Set<AnyCancellable>()
    private let barFoot = BarFoot()

    private(set) lazy var list = MidgarSettingsViewController(
        title: String(localized: "Settings"),
        sections: makeSections(),
        portalCards: Self.makePortalCards(),
        theme: .payDay
    )

    private static func makePortalCards() -> [UIView] {
        #if DEBUG
        if DemoWorld.isPosing { return [] }
        #endif
        return [MidgarEntryView(config: PayDayMidgar.shared.portalConfig), MidgarFeedbackView(appStoreID: Self.appStoreID)]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Settings")
        view.backgroundColor = DesignSystem.Color.background
        embedList()
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        bind()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("settings")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
        Task { await ProAccess.shared.refresh() }
        refreshList()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        showBusinessDetailIfRoomForIt()
    }

    /// Builds every row again from the current state.
    func refreshList() {
        list.sections = makeSections()
        refreshBarFoot()
    }

    /// Settings' own rooms under the thumb: the business form every invoice
    /// depends on, and the one commercial step worth taking — the upgrade while
    /// there is one to make, the credit balance once there is not.
    private func refreshBarFoot() {
        let business = UIBarButtonItem.foot(String(localized: "Business"), "building.2") { [weak self] in
            self?.showDetailScreen(BusinessSettingsViewController())
        }
        let action: UIBarButtonItem
        if isPremium {
            action = UIBarButtonItem.foot(String(localized: "Credits"), "bolt") { [weak self] in
                guard let self else { return }
                CreditStorePresenter.present(from: self)
            }
        } else {
            action = UIBarButtonItem.foot(String(localized: "Upgrade"), "seal") { [weak self] in
                guard let self else { return }
                present(UINavigationController(rootViewController: PaywallViewController(placement: .settings)), animated: true)
            }
        }
        VerticalBar.rank(action, .keep)
        barFoot.update([business, action])
    }

    private func embedList() {
        addChild(list)
        list.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(list.view)
        NSLayoutConstraint.activate([
            list.view.topAnchor.constraint(equalTo: view.topAnchor),
            list.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            list.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            list.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        list.didMove(toParent: self)
    }

    /// With room for a detail column, opens the business form beside the list so the column is never an empty page.
    private func showBusinessDetailIfRoomForIt() {
        guard let split = listDetailSplit, !split.isCollapsed, split.showsPlaceholder else { return }
        split.showDetail([BusinessSettingsViewController()], isAutomatic: true)
    }

    private func bind() {
        ProAccess.shared.$isPro
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isPremium = $0; self?.refreshList() }
            .store(in: &cancellables)
        CreditsModel.shared.balanceChanges
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.balance = $0; self?.refreshList() }
            .store(in: &cancellables)
        ModelFeatures.changes
            .sink { [weak self] _ in self?.refreshList() }
            .store(in: &cancellables)
    }
}
