import UIKit
import PayDayCore
import MidgarCore

/// Edits the business behind every document: its name and numbers, its logo and signature, how it is paid, and what new
/// documents start from. The one form that pays off on every quote and invoice.
final class BusinessSettingsViewController: UIViewController {
    /// The part of the form a person came for.
    enum Part { case brand, identity, payment, defaults }

    private let part: Part
    private var headings: [Part: UIView] = [:]
    private weak var form: FormColumn?
    private var profile = BusinessProfile()
    private lazy var fields = BusinessFields(host: self)
    private let smallBusinessSwitch = UISwitch()
    private lazy var smallBusinessRow = makeSmallBusinessRow()
    private let barFoot = BarFoot()
    private var opened: BusinessProfile?
    private lazy var unsaved = UnsavedWork(
        on: self, isUnsaved: { [weak self] in self?.hasChanges ?? false }, save: { [weak self] in self?.commit() },
        keep: { [weak self] in self?.keep() })

    init(opening part: Part = .brand) {
        self.part = part
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Business")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        build()
        load()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        unsaved.formDisappeared()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
        unsaved.formAppears()
    }

    private func build() {
        let form = FormColumn(in: view)
        self.form = form
        headings[.brand] = form.add(String(localized: "On your documents", comment: "Business settings section with the logo and the signature"), [
            FormColumn.pair(BrandImageWell(.logo, host: self), BrandImageWell(.signature, host: self)),
        ])
        headings[.identity] = form.add(String(localized: "Identity"), [
            fields.nameRow, fields.countryRow, fields.numberRow, fields.taxNumberRow, fields.registrationRow,
        ])
        form.add(String(localized: "Contact", comment: "Business settings section: the person, email and phone on every invoice"), [
            CaptionedField(String(localized: "Contact person", comment: "Seller contact point, EN 16931 BT-41"), fields.contact),
            CaptionedField(String(localized: "Email"), fields.email), fields.phoneRow,
        ])
        form.add(String(localized: "Address"), [
            CaptionedField(String(localized: "Street address"), fields.street),
            FormColumn.pair(
                CaptionedField(String(localized: "Postal code"), fields.postalCode), CaptionedField(String(localized: "City"), fields.city)),
            fields.stateRow,
        ])
        headings[.payment] = form.add(String(localized: "Getting paid"), [fields.pixRow, fields.ibanRow, fields.bicRow, fields.detailsRow])
        headings[.defaults] = form.add(String(localized: "Defaults"), [
            FormColumn.pair(CaptionedField(String(localized: "Currency"), fields.currencyField), fields.taxRateRow),
            CaptionedField(String(localized: "Payment terms"), fields.terms), smallBusinessRow,
        ])
        fields.onCountryChange = { [weak self] in self?.refreshSmallBusinessRow() }
    }

    private func load() {
        Task {
            let loaded = (try? await BusinessRepository.shared.load()) ?? BusinessProfile()
            profile = loaded.editable
            fields.show(profile)
            smallBusinessSwitch.isOn = profile.seller.usesSmallBusinessScheme
            refreshSmallBusinessRow()
            opened = written
            if part != .brand, let heading = headings[part] { form?.scroll(to: heading) }
        }
    }

    /// The form's one press, at the foot of the bar: saving is what makes this screen worth opening, and it sits under
    /// the thumb where the phone's own Save would.
    private func refreshBarFoot() {
        let save = UIBarButtonItem.foot(String(localized: "Save"), "checkmark.circle") { [weak self] in
            self?.commit()
        }
        VerticalBar.rank(save, .keep)
        barFoot.update([save])
        updateNavigationSave()
    }

    /// Save rides in the navigation bar only while the bar crosses the top.
    private func updateNavigationSave() {
        guard VerticalBar.isPresent(in: traitCollection) else {
            if navigationItem.rightBarButtonItem == nil {
                navigationItem.rightBarButtonItem = UIBarButtonItem(
                    systemItem: .save, primaryAction: UIAction { [weak self] _ in self?.commit() })
            }
            return
        }
        navigationItem.rightBarButtonItem = nil
    }

    private var hasChanges: Bool { opened.map { $0 != written } ?? false }

    /// The business as the form describes it now.
    private var written: BusinessProfile {
        var profile = profile
        fields.read(into: &profile)
        profile.seller.usesSmallBusinessScheme = smallBusinessSwitch.isOn && isGerman
        return profile
    }

    /// Stores the business of a form that is already gone.
    private func keep() {
        let kept = written
        Task { await kept.keep(from: nil) }
    }

    /// Back to the settings. Beside them there is nothing to go back to, so the button itself says that it is saved.
    private func leaveAfterSaving() {
        guard navigationController?.viewControllers.first !== self else { return confirmSavedInBar() }
        navigationController?.popViewController(animated: true)
    }

    private func commit() {
        profile = written
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task {
            let isSaved = await profile.keep(from: self)
            navigationItem.rightBarButtonItem?.isEnabled = true
            guard isSaved else { return }
            opened = profile
            leaveAfterSaving()
        }
    }

    /// The German small-business switch (Kleinunternehmerregelung, § 19 UStG), shown only for a German business: on,
    /// new lines charge no VAT and every invoice states the exemption.
    private func makeSmallBusinessRow() -> UIView {
        let title = String(localized: "Kleinunternehmer (§ 19 UStG)", comment: "Switch for the German small-business VAT exemption; keep the legal term")
        let detail = DesignSystem.label(
            String(localized: "New lines charge no VAT, and every invoice says why.", comment: "Detail under the Kleinunternehmer switch"),
            font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
        let text = UIStackView(arrangedSubviews: [DesignSystem.label(title, font: DesignSystem.Typography.body()), detail])
        text.axis = .vertical
        text.spacing = 2
        smallBusinessSwitch.accessibilityLabel = title
        let row = UIStackView(arrangedSubviews: [text, smallBusinessSwitch])
        row.alignment = .center
        row.spacing = DesignSystem.Spacing.m
        return row
    }

    private var isGerman: Bool { fields.country.code == "DE" }

    private func refreshSmallBusinessRow() { smallBusinessRow.isHidden = !isGerman }
}

extension BusinessProfile {
    /// The profile a form starts from. The example business is never edited in place: the form starts blank, on the
    /// device region's defaults, so saving can't leave any of its details on the person's documents.
    @MainActor var editable: BusinessProfile {
        isDemo ? .starting(in: SellerCountry.ofDevice.code) : self
    }

    /// Stores the business and what new documents start from, or says on `host` why it could not.
    @MainActor @discardableResult func keep(from host: UIViewController?) async -> Bool {
        do {
            try await BusinessRepository.shared.save(self)
        } catch {
            MidgarLog.error("business profile save failed: \(error)", category: .db)
            let alert = UIAlertController(title: String(localized: "Couldn't Save"), message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
            host?.present(alert, animated: true)
            return false
        }
        AppSettings.defaultVATRatePercent = defaultVATRatePercent
        AppSettings.defaultCurrencyCode = defaultCurrencyCode
        AppSettings.defaultEInvoiceProfile = defaultEInvoiceProfile.rawValue
        MidgarLog.info("business saved (\(seller.address.countryCode))", category: .ui)
        return true
    }
}
