import Combine
import UIKit
import PayDayCore
import MidgarCore

/// First-run welcome. Sells the wedge in one screen, asks for the few business
/// details a first document needs (or lets the user defer them), then drops the
/// user into a pre-seeded app (demo invoice + clients), so there is no empty
/// cold start. In Europe it leads with the files a business is sent, elsewhere
/// with the document it has to write.
final class OnboardingViewController: UIViewController {
    /// Where the welcome leaves off: in the app, in the app with the file picker open for someone who came to read
    /// a file they were sent, or in a first document of the kind they came to write.
    enum Next: Equatable { case home, openFile, write(DocumentType) }

    var onFinish: ((Next) -> Void)?
    private let country = SellerCountry.ofDevice
    private var lineDraftingRow: UIView?
    private var cancellables = Set<AnyCancellable>()

    /// The whole first-run flow — welcome, then business essentials — calling
    /// `onFinish` once the user saves or defers their business, or goes straight to a received e-invoice.
    static func makeFlow(onFinish: @escaping (_ window: UIWindow?, _ next: Next) -> Void) -> UIViewController {
        let welcome = OnboardingViewController()
        welcome.onFinish = { [weak welcome] next in onFinish(welcome?.navigationController?.view.window, next) }
        let nav = UINavigationController(rootViewController: welcome)
        nav.navigationBar.prefersLargeTitles = false
        return nav
    }

    /// The first run as the app starts it: it ends in the tabs, with the file picker open when that is what the
    /// person asked for.
    static func makeFirstRun() -> UIViewController {
        makeFlow { window, next in
            AppSettings.hasOnboarded = true
            let root = RootViewController()
            window?.rootViewController = root
            switch next {
            case .home: break
            case .openFile: EInvoiceOpener.shared.pick(from: root)
            case .write(let kind): root.start(kind)
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.backButtonDisplayMode = .minimal
        build()
        ModelFeatures.changes
            .sink { [weak self] features in self?.lineDraftingRow?.isHidden = !features.showsLineItemDrafting }
            .store(in: &cancellables)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        navigationController?.setNavigationBarHidden(false, animated: animated)
    }

    private func showBusinessSetup() {
        guard let navigationController else { return finish(savedBusiness: false) }
        let setup = BusinessSetupViewController()
        setup.onFinish = { [weak self] saved in self?.finish(savedBusiness: saved) }
        navigationController.pushViewController(setup, animated: true)
    }

    private func finish(savedBusiness: Bool) {
        MidgarLog.info("onboarding finished, business \(savedBusiness ? "saved" : "deferred")", category: .ui)
        onFinish?(savedBusiness && country.leadsWithWriting ? .write(country.kinds[0]) : .home)
    }

    private func finishToOpenFile() {
        MidgarLog.info("onboarding finished to open a file", category: .ui)
        onFinish?(.openFile)
    }

    private func build() {
        let icon = UIImageView(image: UIImage(systemName: "banknote.fill"))
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true

        let title = DesignSystem.label(String(localized: "Pay Day", comment: "App name shown on the welcome screen"), font: DesignSystem.Typography.largeTitle())
        title.textAlignment = .center
        let subtitle = DesignSystem.label(subtitle, font: DesignSystem.Typography.body(), color: DesignSystem.Color.secondary)
        subtitle.textAlignment = .center

        let mandateLine = makeMandateLine()

        let lineDrafting = feature("sparkles", String(localized: "Draft line items from a photo or a sentence"))
        lineDrafting.isHidden = !ModelFeatures.current.showsLineItemDrafting
        lineDraftingRow = lineDrafting
        let features = UIStackView(arrangedSubviews: (country.leadsWithWriting ? writingFeatures() : readingFeatures()) + [lineDrafting])
        features.axis = .vertical
        features.spacing = DesignSystem.Spacing.m

        let buttons = UIStackView(arrangedSubviews: country.leadsWithWriting
            ? [writeButton(isPrimary: true), openButton(isPrimary: false)] : [openButton(isPrimary: true), writeButton(isPrimary: false)])
        buttons.axis = .vertical
        buttons.spacing = DesignSystem.Spacing.s
        buttons.translatesAutoresizingMaskIntoConstraints = false

        let stack = UIStackView(arrangedSubviews: [icon, title, subtitle, mandateLine, features].compactMap { $0 })
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.l
        stack.setCustomSpacing(DesignSystem.Spacing.xl, after: mandateLine ?? subtitle)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        view.addSubview(buttons)
        scrollView.addSubview(stack)

        let content = scrollView.contentLayoutGuide
        let frame = scrollView.frameLayoutGuide
        let fillHeight = content.heightAnchor.constraint(equalTo: frame.heightAnchor)
        fillHeight.priority = .defaultLow
        let fillWidth = stack.widthAnchor.constraint(equalTo: frame.widthAnchor, constant: -DesignSystem.Spacing.l * 2)
        fillWidth.priority = UILayoutPriority(850)
        let wideButton = buttons.widthAnchor.constraint(equalToConstant: ColumnWidth.form)
        wideButton.priority = UILayoutPriority(849)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -DesignSystem.Spacing.m),
            buttons.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            buttons.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: DesignSystem.Spacing.l),
            buttons.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -DesignSystem.Spacing.l),
            buttons.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.form),
            wideButton,
            buttons.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -DesignSystem.Spacing.m),
            content.widthAnchor.constraint(equalTo: frame.widthAnchor),
            stack.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.form),
            fillWidth,
            stack.topAnchor.constraint(greaterThanOrEqualTo: content.topAnchor, constant: DesignSystem.Spacing.l),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -DesignSystem.Spacing.l),
            stack.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            fillHeight,
        ])
    }

    /// What the app is for, the kind of document people there come for named first.
    private var subtitle: String {
        guard country.leadsWithWriting else {
            return String(localized: "Open the e-invoices you get, check them and write your own.", comment: "Welcome screen subtitle")
        }
        return country.kinds[0] == .receipt
            ? String(localized: "Write receipts, invoices and estimates, and send them as a PDF or a picture.", comment: "Welcome screen subtitle where most people come to write a receipt")
            : String(localized: "Write estimates, invoices and receipts, and send them as a PDF or a picture.", comment: "Welcome screen subtitle outside Europe")
    }

    private func openButton(isPrimary: Bool) -> UIButton {
        let button = isPrimary
            ? DesignSystem.primaryButton(ReceivedText.openTitle, symbol: "doc.viewfinder")
            : DesignSystem.secondaryButton(ReceivedText.openTitle, symbol: "doc.viewfinder")
        button.accessibilityIdentifier = "onboarding.open"
        button.addAction(UIAction { [weak self] _ in self?.finishToOpenFile() }, for: .touchUpInside)
        return button
    }

    private func writeButton(isPrimary: Bool) -> UIButton {
        let button = isPrimary
            ? DesignSystem.primaryButton(writeTitle, symbol: "square.and.pencil") : DesignSystem.secondaryButton(writeTitle, symbol: "square.and.pencil")
        button.accessibilityIdentifier = "onboarding.write"
        button.addAction(UIAction { [weak self] _ in self?.showBusinessSetup() }, for: .touchUpInside)
        return button
    }

    private var writeTitle: String {
        switch country.kinds[0] {
        case .estimate: return String(localized: "Write an Estimate", comment: "Welcome screen button outside Europe: sets up the business and starts a quote")
        case .receipt: return String(localized: "Write a Receipt", comment: "Welcome screen button where most people come to write a receipt: sets up the business and starts one")
        case .invoice, .creditNote: return String(localized: "Write an Invoice", comment: "Welcome screen button for someone who came to write invoices, not to read one")
        }
    }

    /// What someone in Europe gets, who has files to read.
    private func readingFeatures() -> [UIView] {
        let market = EInvoiceMarket.current
        return [
            feature("tray.and.arrow.down.fill", String(localized: "Open \(market.formats) and any other XML or PDF, see if it adds up and copy the bank details",
                                                       comment: "Welcome screen feature line; the argument names the file formats of the person's country, such as XRechnung, ZUGFeRD")),
            feature("checkmark.seal.fill", Self.proof(in: market)),
            feature("doc.text.fill", String(localized: "Unlimited invoices & estimates, your logo, any currency")),
        ]
    }

    /// What someone gets who has a document to write.
    private func writingFeatures() -> [UIView] {
        var features = [
            feature("doc.text.fill", String(localized: "As many as you need, with your logo, in any currency", comment: "Welcome screen feature line, below a sentence that names estimates, invoices and receipts")),
            feature("arrow.right.circle.fill", String(localized: "Turn an estimate into an invoice or a receipt in one press", comment: "Welcome screen feature line")),
        ]
        if country.code == "BR" {
            features.append(feature("qrcode", String(localized: "A Pix code on your invoices, so clients can pay on the spot", comment: "Welcome screen feature line in Brazil")))
        }
        if country.code == "JP" {
            features.append(feature("number", String(localized: "Your registration number and the tax for each rate, as the invoice system asks", comment: "Welcome screen feature line in Japan; the number is the 登録番号 of the qualified invoice system, インボイス制度")))
        }
        return features
    }

    /// What the app checks a file against where the person lives.
    private static func proof(in market: EInvoiceMarket) -> String {
        if let authority = market.authority {
            return String(localized: "Check an invoice with \(authority) in one press",
                          comment: "Welcome screen feature line; the argument is the tax office's system, KSeF in Poland or SAT in Mexico")
        }
        guard market == .germany else {
            return String(localized: "See who signed a file and whether it was changed since", comment: "Welcome screen feature line about digital signatures")
        }
        return String(localized: "XRechnung files checked against the official rules", comment: "Welcome screen feature line")
    }

    /// The device region's e-invoicing deadline, when there is one worth leading
    /// with — the first thing a Belgian or French freelancer needs to hear.
    private func makeMandateLine() -> UIView? {
        let region = DashboardViewModel.countryCode(for: nil)
        guard let text = MandateCopy.welcomeLine(countryCode: region) else { return nil }
        let card = DesignSystem.card()
        card.backgroundColor = DesignSystem.Color.accentSoft
        let label = DesignSystem.label(text, font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline))
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(label)
        label.pinEdges(to: card, insets: UIEdgeInsets(top: 12, left: 16, bottom: 12, right: 16))
        return card
    }

    private func feature(_ symbol: String, _ text: String) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.widthAnchor.constraint(equalToConstant: 26).isActive = true
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let label = DesignSystem.label(text, font: DesignSystem.Typography.body())
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.axis = .horizontal
        row.spacing = DesignSystem.Spacing.m
        row.alignment = .center
        return row
    }
}
