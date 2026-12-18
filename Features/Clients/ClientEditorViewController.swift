import UIKit
import PayDayCore
import MidgarCore

/// Create or edit a client, including the VAT id (with a live VIES check) and
/// the reference (a German public buyer's Leitweg-ID) its invoices must carry.
final class ClientEditorViewController: UIViewController {
    private var party: Party
    private let onSave: (Party) -> Void
    private let vatService = VATValidationService()

    private let nameField = ClientEditorViewController.field(String(localized: "Legal name"))
    private let emailField = ClientEditorViewController.field(String(localized: "Email"), keyboard: .emailAddress)
    private let line1Field = ClientEditorViewController.field(String(localized: "Street address"))
    private let cityField = ClientEditorViewController.field(String(localized: "City"))
    private let postalField = ClientEditorViewController.field(String(localized: "Postal code"))
    private let countryField = ClientEditorViewController.field(String(localized: "Country code (e.g. DE)", comment: "Placeholder for the ISO 3166 two-letter country code"))
    private let vatField = ClientEditorViewController.field(String(localized: "VAT ID (e.g. DE123456789)", comment: "Placeholder for the buyer VAT identifier, EN 16931 BT-48"))
    private let referenceField = ClientEditorViewController.field(
        String(localized: "Leitweg-ID or reference (optional)", comment: "Placeholder for the buyer reference this client asks every invoice to carry, EN 16931 BT-10"),
        capitalization: .none)
    private let vatStatusLabel = UILabel()
    private let barFoot = BarFoot()

    init(party: Party?, onSave: @escaping (Party) -> Void) {
        self.party = party ?? Party(id: UUID().uuidString, legalName: "")
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The form's one press at the foot of the bar, under the thumb, for the same
    /// reason the bar carries every screen's primary action there.
    private func refreshBarFoot() {
        let save = UIBarButtonItem.foot(String(localized: "Save"), "checkmark.circle") { [weak self] in
            self?.commit()
        }
        VerticalBar.rank(save, .keep)
        barFoot.update([save])
        updateNavigationSave()
    }

    /// Save rides in the navigation bar only while the bar crosses the top; a
    /// vertical bar already carries it at the foot.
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

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Client")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .save, primaryAction: UIAction { [weak self] _ in self?.commit() })
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        populate()
        build()
        configureFieldChaining()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if nameField.text?.isEmpty ?? true { nameField.becomeFirstResponder() }
    }

    private var orderedFields: [UITextField] {
        [nameField, emailField, line1Field, cityField, postalField, countryField, vatField, referenceField]
    }

    private func configureFieldChaining() {
        let fields = orderedFields
        for (i, field) in fields.enumerated() {
            field.delegate = self
            field.returnKeyType = i == fields.count - 1 ? .done : .next
        }
    }

    private func populate() {
        nameField.text = party.legalName
        emailField.text = party.email
        line1Field.text = party.address.line1
        cityField.text = party.address.city
        postalField.text = party.address.postalCode
        countryField.text = party.address.countryCode
        vatField.text = party.vatID
        referenceField.text = party.buyerReference
        vatField.addAction(UIAction { [weak self] _ in self?.checkVAT() }, for: .editingDidEnd)
    }

    private func build() {
        vatStatusLabel.font = .systemFont(ofSize: 12, weight: .medium)
        vatStatusLabel.textColor = DesignSystem.Color.secondary

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let stack = UIStackView(arrangedSubviews: [
            nameField, emailField, line1Field, cityField, postalField, countryField, vatField, vatStatusLabel, referenceField,
        ])
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.pinEdges(toSafeAreaOf: view)
        scroll.embedColumn(stack, maxWidth: ColumnWidth.form, insets: UIEdgeInsets(
            top: DesignSystem.Spacing.l, left: DesignSystem.Spacing.m,
            bottom: DesignSystem.Spacing.l, right: DesignSystem.Spacing.m))
    }

    private func checkVAT() {
        let vatID = vatField.text ?? ""
        guard !vatID.isEmpty else { vatStatusLabel.text = nil; return }
        vatStatusLabel.text = String(localized: "Checking VAT…")
        Task { [weak self] in
            let result = try? await self?.vatService.validate(vatID: vatID)
            await MainActor.run {
                guard let self else { return }
                guard let result else { self.vatStatusLabel.text = nil; return }
                if !result.reachable {
                    self.vatStatusLabel.text = String(localized: "Couldn't reach VIES — you can still issue.", comment: "VIES is the EU VAT Information Exchange System; keep the acronym")
                    self.vatStatusLabel.textColor = DesignSystem.Color.secondary
                } else if result.valid {
                    self.vatStatusLabel.text = result.name.map {
                        String(localized: "✓ Valid VAT number · \($0)", comment: "Successful VIES check followed by the registered company name")
                    } ?? String(localized: "✓ Valid VAT number")
                    self.vatStatusLabel.textColor = DesignSystem.Color.paid
                } else {
                    self.vatStatusLabel.text = String(localized: "✗ Not a valid VAT number")
                    self.vatStatusLabel.textColor = DesignSystem.Color.overdue
                }
            }
        }
    }

    private func commit() {
        guard navigationItem.rightBarButtonItem?.isEnabled != false else { return }
        party.legalName = nameField.text ?? ""
        party.email = (emailField.text ?? "").normalizedEmail
        party.address = PostalAddress(
            line1: line1Field.text ?? "", city: cityField.text ?? "",
            postalCode: postalField.text ?? "", countryCode: countryField.text ?? "")
        party.vatID = (vatField.text ?? "").normalizedVATID
        party.buyerReference = (referenceField.text ?? "").trimmed
        let saved = party
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await ClientRepository.shared.save(saved)
                self.onSave(saved)
                self.navigationController?.popViewController(animated: true)
            } catch {
                MidgarLog.error("client save failed: \(error)", category: .db)
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                let alert = UIAlertController(title: String(localized: "Couldn't Save"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private static func field(_ placeholder: String, keyboard: UIKeyboardType = .default,
                              capitalization: UITextAutocapitalizationType? = nil) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.keyboardType = keyboard
        field.autocapitalizationType = capitalization ?? (keyboard == .emailAddress ? .none : .words)
        field.font = DesignSystem.Typography.body()
        field.adjustsFontForContentSizeCategory = true
        return field
    }
}

extension ClientEditorViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let fields = orderedFields
        if let i = fields.firstIndex(of: textField), i + 1 < fields.count {
            fields[i + 1].becomeFirstResponder()
        } else {
            textField.resignFirstResponder()
            commit()
        }
        return true
    }
}
