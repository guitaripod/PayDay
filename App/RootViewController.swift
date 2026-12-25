import PayDayCore
import UIKit

/// The app's tab shell: Dashboard, Invoices, Clients, Settings. The list-shaped
/// tabs are list-and-detail splits that fold onto a plain navigation stack in a
/// narrow window; the dashboard is a navigation stack of its own.
final class RootViewController: UITabBarController, AppRoot {
    enum Tab: Int { case dashboard, invoices, clients, settings }

    let invoicesSplit = ListDetailSplitViewController(
        list: InvoiceListViewController(kind: SellerCountry.ofDevice.kinds[0]), placeholderSymbol: "doc.text")
    let clientsSplit = ListDetailSplitViewController(
        list: ClientListViewController(), placeholderSymbol: "person.2")
    let settingsSplit = ListDetailSplitViewController(
        list: SettingsViewController(), placeholderSymbol: "gearshape")

    init() {
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        tabBar.tintColor = DesignSystem.Color.accent
        viewControllers = [
            wrap(DashboardViewController(), title: String(localized: "Home"), symbol: "house.fill"),
            tabItem(invoicesSplit, title: documentsTitle, symbol: "doc.text.fill"),
            tabItem(clientsSplit, title: String(localized: "Clients"), symbol: "person.2.fill"),
            tabItem(settingsSplit, title: String(localized: "Settings"), symbol: "gearshape.fill"),
        ]
    }

    /// The room for documents is named after invoices where those are what people write, and after no kind elsewhere.
    private var documentsTitle: String {
        SellerCountry.ofDevice.leadsWithWriting
            ? String(localized: "Documents", comment: "Tab with the quotes, invoices and receipts a business wrote") : Localized.plural(.invoice)
    }

    /// Brings `document` forward among the documents of its kind, and leaves the screen it was made from.
    func show(_ document: Invoice) {
        (viewControllers?.first as? UINavigationController)?.popToRootViewController(animated: false)
        list(of: document.type)?.show(document)
    }

    /// Brings the documents of `kind` forward and starts a new one there.
    func start(_ kind: DocumentType) {
        list(of: kind)?.create(kind)
    }

    /// The list has the kinds only, so invoices that wait for money are among the invoices.
    func open(_ shelf: DocumentShelf) {
        list(of: shelf.newKind(in: .ofDevice))
    }

    @discardableResult
    private func list(of kind: DocumentType) -> InvoiceListViewController? {
        selectedIndex = Tab.invoices.rawValue
        let list = invoicesSplit.primaryList as? InvoiceListViewController
        list?.selectKind(kind)
        return list
    }

    private func wrap(_ vc: UIViewController, title: String, symbol: String) -> UINavigationController {
        vc.title = title
        vc.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), selectedImage: nil)
        let nav = UINavigationController(rootViewController: vc)
        nav.navigationBar.prefersLargeTitles = true
        return nav
    }

    private func tabItem(_ split: ListDetailSplitViewController, title: String, symbol: String) -> UIViewController {
        split.primaryList?.title = title
        split.tabBarItem = UITabBarItem(title: title, image: UIImage(systemName: symbol), selectedImage: nil)
        return split
    }
}
