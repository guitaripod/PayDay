#if DEBUG
import MidgarBoardUI
import UIKit
import PayDayCore
import MidgarPortal
import MidgarUI

/// Deterministic screen routing for App Store screenshot capture and layout
/// checks. `PAYDAY_DEMO=<screen>` picks the screen; `PAYDAY_DEMO_DOC` (a document
/// number suffix) and `PAYDAY_DEMO_CLIENT` (a name fragment) pick the record;
/// `PAYDAY_DEMO_KIND` (`invoice`, `estimate` or `receipt`) picks what the list
/// shows; `PAYDAY_DEMO_APPEARANCE` (`light` or `dark`) picks the appearance;
/// `PAYDAY_DEMO_RECEIVED=none` leaves out the e-invoices from suppliers, and
/// `changed` adds `4602`, whose bank account is not its sender's last one;
/// `PAYDAY_DEMO_SHEET=signatures` opens the details of a received file's signatures.
/// `PAYDAY_DEMO_PRO=1` is someone who has Pro, and `PAYDAY_DEMO_POSED=1` leaves the bug report out of the iPad's sidebar
/// for the App Store's pictures.
@MainActor
enum DemoRouting {
    static func root(for screen: String) -> UIViewController? {
        AppSettings.hasOnboarded = true
        if UIDevice.current.userInterfaceIdiom == .pad, screen != "onboarding" { return PadRootViewController() }
        switch screen {
        case "dashboard", "received", "receivedlist": return tabs(.dashboard)
        case "list", "editor", "preview", "reminder", "line": return tabs(.invoices)
        case "clients", "client": return tabs(.clients)
        case "settings", "business", "paywall", "setup": return tabs(.settings)
        case "onboarding": return OnboardingViewController.makeFlow { _, _ in }
        default: return nil
        }
    }

    /// Opens the record or presents the sheet the screen is about, once the
    /// root is on screen and has settled into its column layout.
    static func settle(_ root: UIViewController?, screen: String) {
        if let pad = root?.appRoot as? PadRootViewController { return settle(pad, screen: screen) }
        guard let tabs = root as? RootViewController else { return }
        dress(tabs)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            switch screen {
            case "list": DemoWorld.launchValue("PAYDAY_DEMO_KIND").flatMap(DocumentType.init(rawValue:)).map { kind in
                (tabs.invoicesSplit.primaryList as? InvoiceListViewController)?.selectKind(kind)
            }
            case "editor": showEditor(in: tabs)
            case "preview": showPreview(in: tabs)
            case "reminder":
                let preview = showPreview(in: tabs)
                let tone = DemoWorld.launchValue("PAYDAY_DEMO_TONE").flatMap(ReminderTone.init(rawValue:))
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { preview?.startReminderForDemo(tone: tone) }
            case "line": presentLine(in: tabs)
            case "client": showClient(in: tabs)
            case "business": showBusiness(in: tabs.settingsSplit)
            case "paywall": present(PaywallViewController(), over: tabs)
            case "setup": present(BusinessSetupViewController(), over: tabs)
            case "received": showReceived(over: tabs)
            case "receivedlist":
                (tabs.viewControllers?.first as? UINavigationController)?.pushViewController(ReceivedListViewController(), animated: false)
            default: break
            }
            measure(screen, in: tabs)
        }
    }

    /// The iPad's screens: `gallery` or `list` with `PAYDAY_DEMO_KIND` (also `unpaid`, `overdue` or `client`),
    /// `editor` and `preview` with the page beside the form, and the rooms by their own names.
    private static func settle(_ pad: PadRootViewController, screen: String) {
        dress(pad)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            switch screen {
            case "list", "gallery": pad.open(shelf())
            case "editor", "preview", "reminder", "line": open(document(), in: pad, screen: screen)
            case "clients": pad.go(to: .clients)
            case "client":
                pad.go(to: .clients)
                DemoWorld.client(named: DemoWorld.launchValue("PAYDAY_DEMO_CLIENT")).map { (pad.clientsSplit.primaryList as? ClientListViewController)?.edit($0) }
            case "settings": pad.go(to: .settings)
            case "business":
                pad.go(to: .settings)
                showBusiness(in: pad.settingsSplit)
            case "paywall": present(PaywallViewController(), over: pad)
            case "credits": CreditStorePresenter.present(from: pad)
            case "setup": present(BusinessSetupViewController(), over: pad)
            case "received": showReceived(in: pad)
            case "receivedlist": pad.go(to: .received)
            case "new": pad.start(SellerCountry.ofDevice.kinds[0])
            default: break
            }
            measure(screen, in: pad)
        }
    }

    private static func shelf() -> DocumentShelf {
        switch DemoWorld.launchValue("PAYDAY_DEMO_KIND") {
        case "unpaid": .unpaid
        case "overdue": .overdue
        case let kind: .kind(kind.flatMap(DocumentType.init(rawValue:)) ?? SellerCountry.ofDevice.kinds[0])
        }
    }

    /// Opens a document on its shelf. `preview` shows its page as Pro makes it, `line` a line's sheet and `reminder` the
    /// reminder in the tone asked for.
    private static func open(_ document: Invoice?, in pad: PadRootViewController, screen: String) {
        guard let document else { return }
        InvoiceEditorViewController.showsProForDemo = screen == "preview" || screen == "reminder"
        pad.show(document)
        DispatchQueue.main.async { DispatchQueue.main.async { openSheet(of: screen, on: document, in: pad) } }
    }

    /// Opens the received file `PAYDAY_DEMO_DOC` names beside the list, or a file from disk the way a picked one opens.
    private static func showReceived(in pad: PadRootViewController) {
        guard DemoWorld.launchValue("PAYDAY_DEMO_FILE") == nil else { return showReceived(over: pad) }
        pad.go(to: .received)
        Task {
            let part = DemoWorld.launchValue("PAYDAY_DEMO_DOC")
            guard let all = try? await ReceivedRepository.shared.all(),
                  let id = (part.flatMap { part in all.first { $0.number.contains(part) } } ?? all.first)?.id,
                  let (file, kept) = try? await ReceivedRepository.shared.file(id: id) else { return }
            pad.showReceived(file, kept: kept)
        }
    }

    private static func openSheet(of screen: String, on document: Invoice, in pad: PadRootViewController) {
        guard let editor = pad.documentsNavigation.topViewController as? InvoiceEditorViewController else { return }
        if screen == "reminder" {
            let tone = DemoWorld.launchValue("PAYDAY_DEMO_TONE").flatMap(ReminderTone.init(rawValue:))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { editor.startReminderForDemo(tone: tone) }
        } else if screen == "line", let line = document.lines.first {
            let sheet = LineItemEditorViewController(
                line: line, currency: document.currency, country: SellerCountry(document.seller.address.countryCode), onSave: { _ in }, onDelete: {})
            present(sheet, over: pad)
        }
    }

    /// Shows the demo in the appearance `PAYDAY_DEMO_APPEARANCE` names, whatever
    /// the device and the app's own setting say.
    private static func dress(_ root: UIViewController) {
        switch DemoWorld.launchValue("PAYDAY_DEMO_APPEARANCE") {
        case "light": root.view.window?.overrideUserInterfaceStyle = .light
        case "dark": root.view.window?.overrideUserInterfaceStyle = .dark
        default: break
        }
    }

    /// Times one measured run: the launch stretch ends once the screen has
    /// settled, a list scrolls one screenful halfway through the dwell, and the
    /// stretch that ends with the dwell is named after the screen the runner
    /// screenshots next.
    private static func measure(_ screen: String, in root: UIViewController) {
        guard let dwell = DemoWorld.launchValue("PAYDAY_DEMO_DWELL").flatMap(TimeInterval.init) else { return }
        MidgarFrameWatch.shared.report("launch to \(screen)")
        DispatchQueue.main.asyncAfter(deadline: .now() + dwell / 2) {
            scrollOnce(in: root)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + dwell) {
            MidgarFrameWatch.shared.report(screen)
            MidgarFrameWatch.shared.stop()
        }
    }

    /// Scrolls the first scrollable view on screen by about a screenful, so the
    /// whole measured stretch has to lay out rows that were not on screen.
    private static func scrollOnce(in root: UIViewController) {
        guard let scroll = firstScrollable(in: root.view) else { return }
        let target = min(scroll.contentOffset.y + scroll.bounds.height * 0.9, max(0, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom))
        scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: true)
    }

    private static func firstScrollable(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView, view.window != nil,
           scroll.contentSize.height > scroll.bounds.height + 24 {
            return scroll
        }
        for subview in view.subviews {
            if let found = firstScrollable(in: subview) { return found }
        }
        return nil
    }

    private static func tabs(_ tab: RootViewController.Tab) -> RootViewController {
        let tabs = RootViewController()
        tabs.selectedIndex = tab.rawValue
        return tabs
    }

    private static func document() -> Invoice? {
        DemoWorld.document(numbered: DemoWorld.launchValue("PAYDAY_DEMO_DOC"))
    }

    private static func showEditor(in tabs: RootViewController) {
        guard let invoice = document() else { return }
        show([InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(existing: invoice))], of: invoice, in: tabs)
    }

    /// Puts screens about a document beside the list of its kind, with its row lit.
    private static func show(_ screens: [UIViewController], of invoice: Invoice, in tabs: RootViewController) {
        let list = tabs.invoicesSplit.primaryList as? InvoiceListViewController
        list?.selectKind(invoice.type)
        tabs.invoicesSplit.showDetail(screens)
        list?.markShown(id: invoice.id)
    }

    @discardableResult
    private static func showPreview(in tabs: RootViewController) -> InvoicePreviewViewController? {
        guard let invoice = document() else { return nil }
        let editor = InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(existing: invoice))
        let preview = InvoicePreviewViewController(invoice: invoice, demoForceCompliant: true)
        show([editor, preview], of: invoice, in: tabs)
        return preview
    }

    private static func presentLine(in tabs: RootViewController) {
        guard let invoice = document(), let line = invoice.lines.first else { return }
        showEditor(in: tabs)
        let editor = LineItemEditorViewController(
            line: line, currency: invoice.currency, country: SellerCountry(invoice.seller.address.countryCode), onSave: { _ in }, onDelete: {})
        let nav = UINavigationController(rootViewController: editor)
        tabs.present(nav, animated: false)
    }

    /// Opens the business form. Beside it the settings start at the business's own rows, without the cards of Midgar's
    /// other apps, the bug board and the rating, which say nothing about Pay Day in a store picture and would shine through the bar.
    private static func showBusiness(in split: ListDetailSplitViewController) {
        split.showDetail([BusinessSettingsViewController()])
        guard !DemoWorld.isPosing, let settings = split.primaryList, let list = first(UITableView.self, in: settings.view), list.numberOfSections > 1 else { return }
        list.layoutIfNeeded()
        first(MidgarEntryView.self, in: list)?.isHidden = true
        first(MidgarFeedbackView.self, in: list)?.isHidden = true
        list.setContentOffset(CGPoint(x: 0, y: list.rect(forSection: 1).minY - list.adjustedContentInset.top), animated: false)
    }

    private static func showClient(in tabs: RootViewController) {
        guard let client = DemoWorld.client(named: DemoWorld.launchValue("PAYDAY_DEMO_CLIENT")),
              let list = tabs.clientsSplit.primaryList as? ClientListViewController else { return }
        list.edit(client)
    }

    /// Opens the kept invoice whose number has `PAYDAY_DEMO_DOC` in it, or the first one, scrolled to
    /// `PAYDAY_DEMO_SCROLL` points when that is set. `PAYDAY_DEMO_FILE` names a file to open instead.
    private static func showReceived(over tabs: UIViewController) {
        if let path = DemoWorld.launchValue("PAYDAY_DEMO_FILE") {
            EInvoiceOpener.shared.open(URL(fileURLWithPath: path), over: tabs)
            return showSignatures(over: tabs)
        }
        Task {
            let all = (try? await ReceivedRepository.shared.all()) ?? []
            let part = DemoWorld.launchValue("PAYDAY_DEMO_DOC")
            guard let id = (part.flatMap { part in all.first { $0.number.contains(part) } } ?? all.first)?.id,
                  let (file, kept) = try? await ReceivedRepository.shared.file(id: id) else { return }
            let screen = ReceivedInvoiceViewController.screen(for: file, kept: kept)
            tabs.present(screen, animated: false)
            showSignatures(over: tabs)
            guard let offset = DemoWorld.launchValue("PAYDAY_DEMO_SCROLL").flatMap(Double.init) else { return }
            try? await Task.sleep(for: .milliseconds(400))
            firstScrollable(in: screen.view)?.setContentOffset(CGPoint(x: 0, y: offset), animated: false)
        }
    }

    /// Presses the row that names a received file's signers, once the file is on screen, when
    /// `PAYDAY_DEMO_SHEET=signatures` asks for it.
    private static func showSignatures(over tabs: UIViewController) {
        guard DemoWorld.launchValue("PAYDAY_DEMO_SHEET") == "signatures" else { return }
        Task {
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(200))
                guard let received = tabs.presentedViewController, !received.isBeingPresented, let row = first(SignatureRow.self, in: received.view) else { continue }
                return row.sendActions(for: .touchUpInside)
            }
        }
    }

    private static func first<View: UIView>(_ type: View.Type, in view: UIView) -> View? {
        (view as? View) ?? view.subviews.lazy.compactMap { first(type, in: $0) }.first
    }

    private static func present(_ screen: UIViewController, over tabs: UIViewController) {
        tabs.present(UINavigationController(rootViewController: screen), animated: false)
    }
}
#endif
