import Combine
import MidgarCommerce
import MidgarCore
import MidgarStage
import UIKit

/// Pay Day Pro paywall. Says what Pro is in the person's country (``PaywallPitch``) with the post-3.1.2 pattern:
/// selectable plan cards where the billed price + full term dominate, the plan
/// that is paid for once first and chosen (D76), a single dynamic CTA, and
/// Terms/Privacy/Restore in the first screenful. Real prices come from StoreKit
/// through `ProAccess`; a DEBUG fallback renders the decided prices so the page is
/// complete for screenshots before StoreKit products resolve.
final class PaywallViewController: UIViewController {
    private struct PlanVM {
        let id: String
        let title: String
        let price: String
        /// The billing term after the price, or nil for the plan that is paid for once.
        let term: String?
        let badge: String?
        let footnote: String?
        let cta: String

        var headline: String {
            guard let term else { return price }
            return String(localized: "\(price) / \(term)", comment: "Plan card headline: localized price then the billing term, e.g. €39.99 / year")
        }
    }

    private let reason: String?
    private let placement: MidgarSignal.Placement
    private var hasNotedShown = false
    private let access = ProAccess.shared
    private var cancellables = Set<AnyCancellable>()
    private let cardsStack = UIStackView()
    private let disclosure = DesignSystem.label(
        font: DesignSystem.Typography.scaledSystem(11, .regular, relativeTo: .caption2), color: DesignSystem.Color.secondary)
    private let ctaButton = DesignSystem.primaryButton(String(localized: "Continue"))
    private var plans: [PlanVM] = []
    private var selectedIndex = 0
    private var cardViews: [UIControl] = []
    private var hasCelebrated = false
    private let scroll = UIScrollView()
    private let hero = MidgarHeroView(label: "Paywall hero", look: PaywallStage.look)
    private lazy var heroHeight = hero.heightAnchor.constraint(equalToConstant: PaywallStage.height(leftOf: 0))
    private let content = UIStackView()
    private let headline = DesignSystem.label("", font: DesignSystem.Typography.largeTitle())
    private let summary = DesignSystem.label("", font: DesignSystem.Typography.body(), color: DesignSystem.Color.secondary)
    private let reasonStack = UIStackView()
    private var pitch: PaywallPitch

    /// - Parameter reason: What brought the person here, instead of what Pro is in general.
    init(reason: String? = nil, placement: MidgarSignal.Placement = .feature) {
        self.reason = reason
        self.placement = placement
        pitch = PaywallPitch(country: .ofDevice)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        noteShownOnce()
    }

    /// Reports the paywall once per presentation, not again when a sheet over it closes.
    private func noteShownOnce() {
        guard !hasNotedShown else { return }
        hasNotedShown = true
        MidgarPaywallMoments.noteShown(placement: placement)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        title = String(localized: "Pay Day Pro")
        preferredContentSize = Self.sheet
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: String(localized: "Restore"), primaryAction: UIAction { [weak self] _ in self?.restore() })
        build()
        showPitch()
        Task { await adoptBusinessCountry() }
        bindStore()
        // Never show fabricated prices in release — they could drift from App
        // Store Connect (3.1.2). DEBUG renders decided prices for screenshots;
        // release shows a loading state until the store's real plans arrive.
        #if DEBUG
        plans = Self.fallbackPlans
        #endif
        renderCards()
        Task { await loadPlans() }
        Task { [weak self] in
            let cards = await PaywallStage.cards()
            self?.hero.show(cards)
        }
        NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.plans.isEmpty else { return }
                Task { await self.loadPlans() }
            }
            .store(in: &cancellables)
    }

    private func showPitch() {
        headline.text = pitch.headline
        summary.text = reason ?? pitch.summary
        reasonStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for reason in pitch.reasons {
            reasonStack.addArrangedSubview(benefitRow(symbol: reason.symbol, title: reason.title, detail: reason.detail))
        }
    }

    /// A business that is not where its phone is gets the reasons that count in its own country.
    private func adoptBusinessCountry() async {
        guard let profile = try? await BusinessRepository.shared.load(), profile.isConfigured else { return }
        let own = PaywallPitch(country: SellerCountry(DashboardViewModel.countryCode(for: profile.seller)))
        guard own != pitch else { return }
        pitch = own
        showPitch()
        view.setNeedsLayout()
    }

    /// The iPad's sheet, tall enough for the three plans and every reason above the button. A smaller window shortens it.
    private static let sheet = CGSize(width: 600, height: 860)

    private static var isOfflineDemo: Bool {
        #if DEBUG
        return DemoWorld.isActive
        #else
        return false
        #endif
    }

    private func loadPlans() async {
        guard !Self.isOfflineDemo else { return }
        if plans.isEmpty { renderCards() }
        await access.loadPlans()
        if access.plans.isEmpty && plans.isEmpty { renderPlansLoadFailure() }
    }

    private func renderPlansLoadFailure() {
        cardsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cardViews = []
        let message = DesignSystem.label(
            String(localized: "Couldn't load plans. Check your connection."),
            font: DesignSystem.Typography.body(),
            color: DesignSystem.Color.secondary)
        let retry = UIButton(type: .system)
        retry.setTitle(String(localized: "Try Again"), for: .normal)
        retry.titleLabel?.font = DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .callout)
        retry.titleLabel?.adjustsFontForContentSizeCategory = true
        retry.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            Task { await self.loadPlans() }
        }, for: .touchUpInside)
        cardsStack.addArrangedSubview(message)
        cardsStack.addArrangedSubview(retry)
    }

    private func build() {
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.delegate = self
        content.axis = .vertical
        content.spacing = DesignSystem.Spacing.l
        content.translatesAutoresizingMaskIntoConstraints = false

        hero.bleed = PaywallStage.bleed
        heroHeight.isActive = true
        content.addArrangedSubview(hero)
        content.setCustomSpacing(PaywallStage.gap, after: hero)
        content.addArrangedSubview(headline)
        content.setCustomSpacing(DesignSystem.Spacing.s, after: headline)
        content.addArrangedSubview(summary)

        cardsStack.axis = .vertical
        cardsStack.spacing = DesignSystem.Spacing.s
        content.addArrangedSubview(cardsStack)

        reasonStack.axis = .vertical
        reasonStack.spacing = DesignSystem.Spacing.m
        content.addArrangedSubview(reasonStack)

        ctaButton.addAction(UIAction { [weak self] _ in self?.purchaseSelected() }, for: .touchUpInside)
        let footer = purchaseFooter()
        view.addSubview(scroll)
        view.addSubview(footer)
        NSLayoutConstraint.activate([
            footer.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            footer.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            footer.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: footer.topAnchor),
        ])
        scroll.embedColumn(content, maxWidth: ColumnWidth.form, insets: UIEdgeInsets(
            top: DesignSystem.Spacing.l, left: DesignSystem.Spacing.m,
            bottom: DesignSystem.Spacing.l, right: DesignSystem.Spacing.m))
    }

    /// The price cards scroll; what the purchase needs on screen at once does
    /// not. The button, the renewal words and the legal links stay pinned above
    /// the home indicator, so a short outer display never hides the way to buy.
    private func purchaseFooter() -> UIView {
        disclosure.textAlignment = .center
        let footer = UIView()
        footer.translatesAutoresizingMaskIntoConstraints = false
        footer.backgroundColor = DesignSystem.Color.background
        let stack = UIStackView(arrangedSubviews: [ctaButton, disclosure, legalFooter()])
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        footer.addSubview(stack)
        let wide = stack.widthAnchor.constraint(equalTo: footer.widthAnchor, constant: -2 * DesignSystem.Spacing.m)
        wide.priority = .defaultHigh
        wide.isActive = true
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: footer.topAnchor, constant: DesignSystem.Spacing.s),
            stack.bottomAnchor.constraint(equalTo: footer.bottomAnchor, constant: -DesignSystem.Spacing.s),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: footer.leadingAnchor, constant: DesignSystem.Spacing.m),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: footer.trailingAnchor, constant: -DesignSystem.Spacing.m),
            stack.centerXAnchor.constraint(equalTo: footer.centerXAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.form),
        ])
        return footer
    }

    private func bindStore() {
        access.$plans
            .receive(on: DispatchQueue.main)
            .sink { [weak self] storePlans in
                guard let self, !storePlans.isEmpty else { return }
                let savings = ProPlan.annualSavingsPercent(in: storePlans)
                self.plans = storePlans.map { Self.map($0, annualSavingsPercent: savings) }
                self.selectedIndex = 0
                self.renderCards()
            }
            .store(in: &cancellables)
        closeWhenProUnlocks()
    }

    /// Closes the paywall when Pro turns on, which is also how an Ask to Buy plan closes it once approved. `$isPro` replays
    /// its current value on subscribe, so the first value is dropped: an already-Pro person opening the paywall (from
    /// Settings, say) must not see it dismiss instantly.
    private func closeWhenProUnlocks() {
        access.$isPro
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isPro in if isPro { self?.celebrateThenClose() } }
            .store(in: &cancellables)
    }

    /// Lights the hero up for the purchase, scrolled back into sight, and closes the paywall once that has been
    /// seen. The plans and the button take no tap meanwhile, so the plan just bought cannot be bought again.
    /// Where the hero does not move the paywall closes at once.
    private func celebrateThenClose() {
        guard !hasCelebrated else { return }
        hasCelebrated = true
        guard hero.isRunning, let watched = MidgarHeroView.celebrationWorthWatching else {
            dismiss(animated: true)
            return
        }
        scroll.isUserInteractionEnabled = false
        ctaButton.isUserInteractionEnabled = false
        scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
        hero.celebrate()
        Task { [weak self] in
            try? await Task.sleep(for: watched)
            guard let self, self.viewIfLoaded?.window != nil else { return }
            self.dismiss(animated: true)
        }
    }

    /// How much of the paywall shows before it scrolls. The scroll area runs up under the navigation bar, so the
    /// hero's light can rise through the bar to the top of the sheet, and the bar's height is not room.
    private var roomToShow: CGFloat {
        scroll.bounds.height - scroll.adjustedContentInset.top
    }

    /// What everything but the hero needs, in this language, at this text size and width.
    private var roomForWords: CGFloat {
        let fitting = content.systemLayoutSizeFitting(
            CGSize(width: content.bounds.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return fitting.height - heroHeight.constant + DesignSystem.Spacing.l * 2
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard content.bounds.width > 0 else { return }
        let height = PaywallStage.height(leftOf: roomToShow - roomForWords)
        if heroHeight.constant != height { heroHeight.constant = height }
    }

    private func renderCards() {
        cardsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        cardViews = []
        guard !plans.isEmpty else {
            let loading = DesignSystem.label(String(localized: "Loading plans…"), font: DesignSystem.Typography.body(), color: DesignSystem.Color.secondary)
            cardsStack.addArrangedSubview(loading)
            ctaButton.isEnabled = false
            ctaButton.alpha = 0.5
            return
        }
        ctaButton.isEnabled = true
        ctaButton.alpha = 1
        for (index, plan) in plans.enumerated() {
            let card = planCard(plan, selected: index == selectedIndex)
            card.addAction(UIAction { [weak self] _ in self?.select(index) }, for: .touchUpInside)
            cardsStack.addArrangedSubview(card)
            cardViews.append(card)
        }
        updateCTA()
    }

    private func select(_ index: Int) {
        guard index != selectedIndex else { return }
        Haptics.selection()
        selectedIndex = index
        hero.pulse()
        UIView.transition(with: cardsStack, duration: 0.2, options: .transitionCrossDissolve) {
            self.renderCards()
        }
    }

    private func updateCTA() {
        guard plans.indices.contains(selectedIndex) else { return }
        showTerms(of: plans[selectedIndex])
        ctaButton.configuration?.attributedTitle = AttributedString(
            plans[selectedIndex].cta,
            attributes: AttributeContainer([.font: DesignSystem.Typography.scaledSystem(17, .semibold)]))
    }

    private func planCard(_ plan: PlanVM, selected: Bool) -> UIControl {
        let card = UIControl()
        card.backgroundColor = DesignSystem.Color.surface
        card.layer.cornerRadius = DesignSystem.Radius.card
        card.layer.cornerCurve = .continuous
        card.layer.borderWidth = selected ? 2 : 1
        let borderColor = selected ? DesignSystem.Color.accent : DesignSystem.Color.separator
        card.layer.borderColor = borderColor.resolvedColor(with: card.traitCollection).cgColor
        card.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (card: UIControl, _) in
            card.layer.borderColor = borderColor.resolvedColor(with: card.traitCollection).cgColor
        }

        let priceLabel = DesignSystem.label(
            plan.headline,
            font: DesignSystem.Typography.scaledSystem(20, .bold, relativeTo: .title3))
        let titleLabel = DesignSystem.label(plan.title, font: DesignSystem.Typography.scaledSystem(13, .medium, relativeTo: .footnote), color: DesignSystem.Color.secondary)
        let left = UIStackView(arrangedSubviews: [priceLabel, titleLabel])
        left.axis = .vertical
        left.spacing = 2

        let right = UIStackView()
        right.axis = .vertical
        right.alignment = .trailing
        right.spacing = 4
        if let badge = plan.badge {
            right.addArrangedSubview(DesignSystem.statusPill("paid", title: badge))
        }
        let check = UIImageView(image: UIImage(systemName: selected ? "checkmark.circle.fill" : "circle"))
        check.tintColor = selected ? DesignSystem.Color.accent : DesignSystem.Color.tertiary
        right.addArrangedSubview(check)

        let row = UIStackView(arrangedSubviews: [left, right])
        row.axis = .horizontal
        row.alignment = .center
        let column = UIStackView(arrangedSubviews: [row])
        column.axis = .vertical
        column.spacing = 4
        if let footnote = plan.footnote {
            column.addArrangedSubview(DesignSystem.label(
                footnote,
                font: DesignSystem.Typography.scaledSystem(11, .regular, relativeTo: .caption2),
                color: DesignSystem.Color.secondary))
        }
        column.translatesAutoresizingMaskIntoConstraints = false
        column.isUserInteractionEnabled = false
        card.addSubview(column)
        column.pinEdges(to: card, insets: UIEdgeInsets(top: 14, left: 16, bottom: 14, right: 16))

        card.isAccessibilityElement = true
        card.accessibilityTraits = selected ? [.button, .selected] : [.button]
        card.accessibilityLabel = accessibilityLabel(for: plan)
        return card
    }

    private func accessibilityLabel(for plan: PlanVM) -> String {
        var parts = [plan.term.map {
            String(localized: "\(plan.title), \(plan.price) per \($0)", comment: "VoiceOver label for a plan card: plan title, price, billing term")
        } ?? "\(plan.price), \(plan.title)"]
        if let footnote = plan.footnote { parts.append(footnote) }
        return parts.joined(separator: ". ")
    }

    /// What the chosen plan means for later: a subscription renews, the other one never asks again.
    private func showTerms(of plan: PlanVM) {
        disclosure.text = plan.term == nil
            ? String(localized: "One payment, no subscription. It works on your iPhone and your iPad.",
                     comment: "Small line under the paywall's button while the plan that is paid for once is chosen")
            : String(localized: "Subscriptions auto-renew unless cancelled at least 24h before the period ends. Manage in Apple ID settings.")
    }

    private func legalFooter() -> UIView {
        let links = UIStackView()
        links.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        links.spacing = 16
        links.alignment = .center
        links.distribution = .equalSpacing
        links.registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (links: UIStackView, _) in
            links.axis = links.traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        }
        for (title, url) in [(String(localized: "Terms of Use"), LegalLinks.terms),
                             (String(localized: "Privacy Policy"), LegalLinks.privacy),
                             (String(localized: "Restore"), "")] {
            let b = UIButton(type: .system)
            b.setTitle(title, for: .normal)
            b.titleLabel?.font = DesignSystem.Typography.scaledSystem(11, .medium, relativeTo: .caption2)
            b.titleLabel?.adjustsFontForContentSizeCategory = true
            b.addAction(UIAction { [weak self] _ in
                if url.isEmpty { self?.restore() }
                else if let u = URL(string: url) { self?.openLink(u) }
            }, for: .touchUpInside)
            links.addArrangedSubview(b)
        }
        return links
    }

    private func openLink(_ url: URL) {
        UIApplication.shared.open(url, options: [:]) { [weak self] success in
            guard !success else { return }
            self?.presentAlert(String(localized: "Couldn't open the link"), message: String(localized: "Please try again in a moment."))
        }
    }

    private func purchaseSelected() {
        guard plans.indices.contains(selectedIndex) else { return }
        let id = plans[selectedIndex].id
        guard let plan = access.plans.first(where: { $0.id == id }) else {
            presentAlert(String(localized: "Plans are still loading"), message: String(localized: "Try again in a moment."))
            return
        }
        setPurchasing(true)
        Task { [weak self] in
            guard let self else { return }
            let outcome = await self.access.purchase(plan)
            self.setPurchasing(false)
            self.show(outcome)
        }
    }

    /// A failure is a sentence, a pending approval says Pro unlocks by itself, and a cancel or a purchase that closed the
    /// paywall shows nothing.
    private func show(_ outcome: ProPurchaseOutcome) {
        switch outcome {
        case .failed(let message):
            guard presentedViewController == nil, !Self.isOfflineDemo else { return }
            presentAlert(String(localized: "Purchase Failed"), message: message)
        case .pending:
            presentAlert(
                String(localized: "Waiting for Approval"),
                message: String(localized: "Pay Day Pro unlocks as soon as the purchase is approved."))
        case .purchased, .cancelled:
            break
        }
    }

    private func setPurchasing(_ purchasing: Bool) {
        ctaButton.isEnabled = !purchasing && !plans.isEmpty
        ctaButton.configuration?.showsActivityIndicator = purchasing
        cardViews.forEach { $0.isEnabled = !purchasing }
    }

    private func presentAlert(_ title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    private func restore() {
        setPurchasing(true)
        Task { [weak self] in
            guard let self else { return }
            let outcome = await self.access.restore()
            self.setPurchasing(false)
            switch outcome {
            case .restored:
                break
            case .nothingToRestore:
                self.presentAlert(
                    String(localized: "No Purchases to Restore"),
                    message: String(localized: "This Apple Account has not bought Pay Day Pro.", comment: "Alert message after Restore Purchases found nothing"))
            case .failed(let message):
                self.presentAlert(String(localized: "Purchase Failed"), message: message)
            }
        }
    }

    private func benefitRow(symbol: String, title: String, detail: String) -> UIView {
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.widthAnchor.constraint(equalToConstant: 28).isActive = true
        let titleLabel = DesignSystem.label(title, font: DesignSystem.Typography.scaledSystem(16, .semibold, relativeTo: .callout))
        let detailLabel = DesignSystem.label(detail, font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
        let text = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        text.axis = .vertical
        text.spacing = 2
        let row = UIStackView(arrangedSubviews: [icon, text])
        row.axis = .horizontal
        row.spacing = DesignSystem.Spacing.m
        row.alignment = .top
        return row
    }

    private static func map(_ plan: ProPlan, annualSavingsPercent: Int?) -> PlanVM {
        let term = planTerm(plan.period)
        let trialDays = plan.trialEligible ? plan.trialDays.flatMap { $0 > 0 ? $0 : nil } : nil
        let trial = trialDays.flatMap { days in
            term.map { String(localized: "\(days) days free, then \(plan.localizedPrice)/\($0). Auto-renews. Cancel anytime.") }
        }
        return PlanVM(id: plan.id, title: planTitle(plan.period), price: plan.localizedPrice, term: term,
                      badge: badge(of: plan.period, annualSavingsPercent: annualSavingsPercent), footnote: trial,
                      cta: callToAction(plan, trialDays: trialDays))
    }

    private static func badge(of period: ProPlan.Period, annualSavingsPercent: Int?) -> String? {
        switch period {
        case .lifetime: return String(localized: "Pay once", comment: "Badge on the paywall's plan that is not a subscription; keep it short")
        case .annual: return annualSavingsPercent.map { String(localized: "Save \($0)%") }
        case .monthly: return nil
        }
    }

    private static func callToAction(_ plan: ProPlan, trialDays: Int?) -> String {
        if plan.period == .lifetime {
            return String(localized: "Buy Pro for \(plan.localizedPrice)", comment: "Paywall button for the plan that is paid for once; the argument is the localized price")
        }
        guard plan.period == .annual, let trialDays else { return String(localized: "Upgrade to Pro") }
        return String(localized: "Start \(trialDays)-day free trial")
    }

    private static func planTitle(_ period: ProPlan.Period) -> String {
        switch period {
        case .monthly: return String(localized: "Billed monthly")
        case .annual: return String(localized: "Billed annually")
        case .lifetime: return String(localized: "Yours for good", comment: "Under the price of the paywall's plan that is paid for once")
        }
    }

    private static let fallbackPlans: [PlanVM] = {
        let plans = [
            ProPlan(id: PayDayPacks.proLifetimeProductID, localizedPrice: "$9.99", price: 9.99, period: .lifetime, trialDays: nil, trialEligible: false),
            ProPlan(id: PayDayPacks.proAnnualProductID, localizedPrice: "$4.99", price: 4.99, period: .annual, trialDays: nil, trialEligible: false),
            ProPlan(id: PayDayPacks.proMonthlyProductID, localizedPrice: "$0.99", price: 0.99, period: .monthly, trialDays: nil, trialEligible: false),
        ]
        return plans.map { map($0, annualSavingsPercent: ProPlan.annualSavingsPercent(in: plans)) }
    }()

    private static func planTerm(_ period: ProPlan.Period) -> String? {
        switch period {
        case .annual: return String(localized: "year", comment: "Billing term shown after a price, e.g. €39.99 / year")
        case .monthly: return String(localized: "month", comment: "Billing term shown after a price, e.g. €4.99 / month")
        case .lifetime: return nil
        }
    }
}

extension PaywallViewController: UIScrollViewDelegate {
    /// The hero draws nothing once it has scrolled out of sight.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let frame = hero.convert(hero.bounds, to: scrollView)
        hero.isOutOfSight = frame.maxY + hero.bleed.bottom < scrollView.bounds.minY
    }
}
