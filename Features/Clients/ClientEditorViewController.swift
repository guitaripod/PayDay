import UIKit
import PayDayCore
import MidgarCore

/// Create or edit a client. The country decides what the business number is called and whether it can be checked: a VAT
/// ID is looked up in VIES, and only a European client has the reference (a German public buyer's Leitweg-ID) an
/// e-invoice must carry.
final class ClientEditorViewController: UIViewController {
    private var party: Party
    private let onSave: (Party) -> Void
    private let vatService = VATValidationService()

    private let nameField = FormField(String(localized: "Name of a person or a business", comment: "Placeholder of a new client's name"), content: .organizationName)
    private let contactField = FormField(content: .name)
    private let emailField = FormField(keyboard: .emailAddress, content: .emailAddress)
    private let phoneField = FormField(keyboard: .phonePad, content: .telephoneNumber)
    private let streetField = FormField(content: .fullStreetAddress)
    private let cityField = FormField(content: .addressCity)
    private let postalField = FormField(content: .postalCode)
    private let stateField = FormField(content: .addressState)
    private let numberField = FormField()
    private let referenceField = FormField(
        String(localized: "Leitweg-ID or reference (optional)", comment: "Placeholder for the buyer reference this client asks every invoice to carry, EN 16931 BT-10"))
    private lazy var countryField = ChoiceField(String(localized: "Country")) { [weak self] in self?.chooseCountry() }
    private lazy var numberRow = CaptionedField("", numberField)
    private lazy var stateRow = CaptionedField(String(localized: "State or region", comment: "Part of an address, e.g. California or São Paulo"), stateField)
    private lazy var referenceRow = CaptionedField(String(localized: "Buyer reference", comment: "Invoice row: the reference the client asks for (EN 16931 BT-10)"), referenceField)
    private let vatStatusLabel = DesignSystem.label(
        font: DesignSystem.Typography.scaledSystem(12, .medium, relativeTo: .caption1), color: DesignSystem.Color.secondary)
    private var country = SellerCountry("")
    private let barFoot = BarFoot()
    private var opened: Party?
    private var isSaving = false
    private let isNew: Bool
    private lazy var unsaved = UnsavedWork(
        on: self, isUnsaved: { [weak self] in self?.hasChanges ?? false }, save: { [weak self] in self?.commit() },
        keep: { [weak self] in self?.keep() })

    init(party: Party?, onSave: @escaping (Party) -> Void) {
        isNew = party == nil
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
        unsaved.formAppears()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Client")
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        build()
        populate()
        configureFieldChaining()
        opened = written
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        unsaved.formDisappeared()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if nameField.trimmed.isEmpty { nameField.becomeFirstResponder() }
    }

    private func configureFieldChaining() {
        let fields = [nameField, contactField, emailField, phoneField, streetField, postalField, cityField, stateField, numberField, referenceField]
        for field in fields {
            field.delegate = self
            field.returnKeyType = field === fields.last ? .done : .next
        }
        numberField.autocapitalizationType = .allCharacters
        numberField.autocorrectionType = .no
        referenceField.autocapitalizationType = .none
        numberField.addAction(UIAction { [weak self] _ in self?.checkVAT() }, for: .editingDidEnd)
    }

    private func build() {
        let form = FormColumn(in: view)
        vatStatusLabel.isHidden = true
        form.stack.addArrangedSubview(CaptionedField(String(localized: "Name", comment: "Caption above a client's name"), nameField))
        form.stack.addArrangedSubview(CaptionedField(String(localized: "Contact person", comment: "Seller contact point, EN 16931 BT-41"), contactField))
        form.stack.addArrangedSubview(CaptionedField(String(localized: "Email"), emailField))
        form.stack.addArrangedSubview(CaptionedField(String(localized: "Phone"), phoneField))
        form.add(String(localized: "Address"), [
            CaptionedField(String(localized: "Street address"), streetField),
            FormColumn.pair(
                CaptionedField(String(localized: "Postal code"), postalField), CaptionedField(String(localized: "City"), cityField)),
            stateRow, CaptionedField(String(localized: "Country"), countryField),
        ])
        form.add(String(localized: "On the invoice", comment: "Client form section: the business number and reference printed on invoices"), [
            numberRow, vatStatusLabel, referenceRow,
        ])
    }

    private func populate() {
        nameField.text = party.legalName
        contactField.text = party.contactName
        emailField.text = party.email
        phoneField.text = party.phone
        streetField.text = party.address.line1
        cityField.text = party.address.city
        postalField.text = party.address.postalCode
        stateField.text = party.address.region
        referenceField.text = party.buyerReference
        apply(SellerCountry(party.address.countryCode))
        numberField.text = country.isEuropean || party.taxNumber.trimmed.isEmpty ? party.vatID : party.taxNumber
        guard party.address.countryCode.isEmpty else { return }
        Task {
            let home = try? await BusinessRepository.shared.load()
            guard country.code.isEmpty else { return }
            let isUntouched = !hasChanges
            apply(SellerCountry(home?.editable.seller.address.countryCode ?? SellerCountry.ofDevice.code))
            if isUntouched { opened = written }
        }
    }

    private func chooseCountry() {
        view.endEditing(true)
        ChoiceListViewController.countries(selected: country.code) { [weak self] in self?.apply(SellerCountry($0)) }.present(over: self)
    }

    private func apply(_ country: SellerCountry) {
        self.country = country
        countryField.value = country.defaults == nil ? "" : country.name
        numberRow.caption = country.numberName()
        stateRow.isHidden = !country.addressesNameStates
        referenceRow.isHidden = !country.isEuropean && referenceField.trimmed.isEmpty
        if !country.isEuropean { showVATStatus(nil) }
    }

    private func checkVAT() {
        let vatID = numberField.trimmed
        guard country.isEuropean, !vatID.isEmpty else { return showVATStatus(nil) }
        showVATStatus(String(localized: "Checking VAT…"))
        Task {
            guard let result = try? await vatService.validate(vatID: vatID), country.isEuropean else { return showVATStatus(nil) }
            if !result.reachable {
                showVATStatus(String(localized: "Couldn't reach VIES. You can still issue.", comment: "VIES is the EU VAT Information Exchange System; keep the acronym"))
            } else if result.valid {
                showVATStatus(
                    result.name.map {
                        String(localized: "✓ Valid VAT number · \($0)", comment: "Successful VIES check followed by the registered company name")
                    } ?? String(localized: "✓ Valid VAT number"),
                    color: DesignSystem.Color.paid)
            } else {
                showVATStatus(String(localized: "✗ Not a valid VAT number"), color: DesignSystem.Color.overdue)
            }
        }
    }

    private func showVATStatus(_ text: String?, color: UIColor = DesignSystem.Color.secondary) {
        vatStatusLabel.text = text
        vatStatusLabel.textColor = color
        vatStatusLabel.isHidden = text == nil
    }

    private var hasChanges: Bool { opened.map { $0 != written } ?? false }

    /// The client as the form describes them now.
    private var written: Party {
        var party = party
        party.legalName = nameField.trimmed
        party.contactName = contactField.trimmed
        party.email = emailField.trimmed.normalizedEmail
        party.phone = phoneField.trimmed
        party.address = PostalAddress(
            line1: streetField.trimmed, line2: party.address.line2, city: cityField.trimmed, postalCode: postalField.trimmed,
            region: country.addressesNameStates ? stateField.trimmed : "", countryCode: country.code)
        party.vatID = country.isEuropean ? numberField.trimmed.normalizedVATID : ""
        party.taxNumber = country.isEuropean ? "" : numberField.trimmed
        party.buyerReference = referenceField.trimmed
        return party
    }

    /// Stores a client whose form is already gone, unless it has no name or was deleted meanwhile.
    private func keep() {
        let kept = written
        guard !kept.legalName.isEmpty else { return }
        Task { [onSave, isNew] in
            do {
                if !isNew, try await ClientRepository.shared.fetch(id: kept.id) == nil { return }
                try await ClientRepository.shared.save(kept)
                onSave(kept)
            } catch {
                MidgarLog.error("client save failed: \(error)", category: .db)
            }
        }
    }

    private func commit() {
        guard !isSaving else { return }
        isSaving = true
        party = written
        let saved = party
        navigationItem.rightBarButtonItem?.isEnabled = false
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await ClientRepository.shared.save(saved)
                self.opened = saved
                self.isSaving = false
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                self.onSave(saved)
                Haptics.success()
                self.leaveAfterSaving()
            } catch {
                MidgarLog.error("client save failed: \(error)", category: .db)
                self.isSaving = false
                self.navigationItem.rightBarButtonItem?.isEnabled = true
                let alert = UIAlertController(title: String(localized: "Couldn't Save"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
                self.present(alert, animated: true)
            }
        }
    }
}

private extension ClientEditorViewController {
    /// Back to the list. Beside it there is nothing to go back to, so the button itself says that the client is safe.
    func leaveAfterSaving() {
        guard navigationController?.viewControllers.first !== self else { return confirmSavedInBar() }
        navigationController?.popViewController(animated: true)
    }
}

extension ClientEditorViewController: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        let order = [nameField, contactField, emailField, phoneField, streetField, postalField, cityField, stateField, numberField, referenceField]
        let visible = order.filter { $0.superview?.isHidden == false }
        if let index = visible.firstIndex(where: { $0 === textField }), index + 1 < visible.count {
            visible[index + 1].becomeFirstResponder()
        } else {
            textField.resignFirstResponder()
            commit()
        }
        return true
    }
}
