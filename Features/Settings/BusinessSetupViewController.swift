import UIKit
import PayDayCore
import MidgarCore

/// The few facts a first document needs, asked once: in the welcome, and before a new document while the business is
/// still the example one. Everything else waits in Settings.
final class BusinessSetupViewController: UIViewController {
    /// Called once the person saves (`true`) or defers (`false`).
    var onFinish: ((_ saved: Bool) -> Void)?

    private var profile = BusinessProfile()
    private lazy var fields = BusinessFields(host: self)
    private lazy var continueButton = DesignSystem.primaryButton(String(localized: "Continue"))
    private let intro = DesignSystem.label(font: DesignSystem.Typography.body(), color: DesignSystem.Color.secondary)
    private let defaultsLine = DesignSystem.label(font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        build()
        load()
    }

    private func build() {
        let form = FormColumn(in: view)
        let heading = DesignSystem.label(String(localized: "Your business"), font: DesignSystem.Typography.largeTitle())
        heading.accessibilityTraits.insert(.header)
        form.stack.addArrangedSubview(heading)
        form.stack.setCustomSpacing(DesignSystem.Spacing.s, after: heading)
        form.stack.addArrangedSubview(intro)
        form.stack.setCustomSpacing(DesignSystem.Spacing.l, after: intro)
        for row in [fields.nameRow, fields.countryRow, defaultsLine, fields.numberRow, fields.phoneRow, fields.pixRow, fields.ibanRow, fields.detailsRow] {
            form.stack.addArrangedSubview(row)
        }
        form.stack.setCustomSpacing(6, after: fields.countryRow)
        form.stack.setCustomSpacing(DesignSystem.Spacing.l, after: fields.detailsRow)

        fields.name.addAction(UIAction { [weak self] _ in self?.refreshContinue() }, for: .editingChanged)
        fields.onCountryChange = { [weak self] in self?.refreshCountry() }
        continueButton.accessibilityIdentifier = "setup.continue"
        continueButton.addAction(UIAction { [weak self] _ in self?.commit() }, for: .touchUpInside)
        let later = UIButton(type: .system)
        later.setTitle(String(localized: "Set up later", comment: "Skips business setup; the dashboard keeps reminding"), for: .normal)
        later.titleLabel?.font = DesignSystem.Typography.scaledSystem(16, .medium, relativeTo: .callout)
        later.titleLabel?.adjustsFontForContentSizeCategory = true
        later.addAction(UIAction { [weak self] _ in
            MidgarLog.info("business setup deferred", category: .ui)
            self?.view.endEditing(true)
            self?.onFinish?(false)
        }, for: .touchUpInside)
        form.stack.addArrangedSubview(continueButton)
        form.stack.setCustomSpacing(DesignSystem.Spacing.s, after: continueButton)
        form.stack.addArrangedSubview(later)
        refreshCountry()
    }

    private func load() {
        Task {
            profile = ((try? await BusinessRepository.shared.load()) ?? BusinessProfile()).editable
            fields.show(profile)
            refreshCountry()
        }
    }

    private func commit() {
        guard canContinue else { return }
        fields.read(into: &profile)
        continueButton.isEnabled = false
        Task {
            let isSaved = await profile.keep(from: self)
            refreshContinue()
            if isSaved { onFinish?(true) }
        }
    }

    private var canContinue: Bool { !fields.name.trimmed.isEmpty && fields.country.defaults != nil }

    private func refreshContinue() { continueButton.isEnabled = canContinue }

    private func refreshCountry() {
        intro.text = fields.country.isEuropean
            ? String(localized: "Your name and bank account go on every invoice you send. Add your VAT ID, address and contact details any time in Settings.",
                     comment: "Business setup intro during onboarding")
            : String(localized: "This goes on every estimate and invoice you send. Only the name and the country are needed; add your logo and the rest any time in Settings.",
                     comment: "Business setup intro outside Europe")
        fields.numberRow.isHidden = fields.country.isEuropean
        fields.phoneRow.isHidden = fields.country.isEuropean
        fields.detailsRow.isHidden = fields.country.defaults?.paymentStyle != .details
        defaultsLine.text = Self.defaultsLine(in: fields.country)
        defaultsLine.isHidden = defaultsLine.text == nil
        refreshContinue()
    }

    /// The currency and the tax that come with a country, while one is chosen.
    private static func defaultsLine(in country: SellerCountry) -> String? {
        guard let defaults = country.defaults else { return nil }
        guard !defaults.standardVATRatePercent.isZero else {
            return String(localized: "Prices in \(defaults.currencyCode), no tax added. You can change both in Settings.",
                          comment: "Business setup: what a chosen country starts from where no tax is added; a currency code")
        }
        let rate = (defaults.standardVATRatePercent / 100).formatted(.percent.precision(.fractionLength(0...1)))
        return country.isEuropean
            ? String(localized: "Invoices in \(defaults.currencyCode) with \(rate) standard VAT. You can change both in Settings.",
                     comment: "Business setup: the defaults derived from the chosen country; a currency code and a percentage")
            : String(localized: "Prices in \(defaults.currencyCode) plus \(country.taxName) \(rate). You can change both in Settings.",
                     comment: "Business setup outside Europe: what a chosen country starts from; a currency code, the name of its tax on sales, and the rate")
    }
}
