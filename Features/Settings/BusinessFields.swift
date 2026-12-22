import UIKit
import PayDayCore

/// The fields a business is described with. The setup shows the few a first document needs and the settings show all of
/// them; both fill them from the same profile and read them back into it. What a field is called, and whether it is
/// there at all, follows the country.
@MainActor
final class BusinessFields {
    let name = FormField(String(localized: "Legal name"), content: .organizationName)
    let number = FormField()
    let taxNumber = FormField()
    let registration = FormField()
    let contact = FormField(content: .name)
    let email = FormField(keyboard: .emailAddress, content: .emailAddress)
    let phone = FormField(keyboard: .phonePad, content: .telephoneNumber)
    let street = FormField(content: .fullStreetAddress)
    let city = FormField(content: .addressCity)
    let postalCode = FormField(content: .postalCode)
    let state = FormField(content: .addressState)
    let iban = FormField()
    let bic = FormField()
    let pixKey = FormField()
    let paymentDetails = FormField()
    let taxRate = FormField(keyboard: .decimalPad)
    let terms = FormField()
    let countryField = ChoiceField(String(localized: "Choose your country", comment: "Country picker placeholder in business setup"))
    let currencyField = ChoiceField(String(localized: "Currency"))

    lazy var nameRow = CaptionedField(String(localized: "Business name", comment: "Caption above the field for the name on every document"), name)
    lazy var countryRow = CaptionedField(String(localized: "Country"), countryField)
    lazy var numberRow = CaptionedField("", number)
    lazy var taxNumberRow = CaptionedField("", taxNumber)
    lazy var registrationRow = CaptionedField(String(localized: "Company registration no.", comment: "Seller legal registration identifier, EN 16931 BT-30"), registration)
    lazy var phoneRow = CaptionedField(String(localized: "Phone"), phone)
    lazy var stateRow = CaptionedField(String(localized: "State or region", comment: "Part of an address, e.g. California or São Paulo"), state)
    lazy var ibanRow = CaptionedField(String(localized: "IBAN", comment: "International Bank Account Number; keep the acronym"), iban)
    lazy var bicRow = CaptionedField(String(localized: "BIC", comment: "Bank Identifier Code (SWIFT); keep the acronym"), bic)
    lazy var pixRow = CaptionedField(String(localized: "Pix key", comment: "The key a Brazilian seller receives Pix payments with: an e-mail, a phone number, CPF, CNPJ or a random key"), pixKey)
    lazy var detailsRow = CaptionedField(String(localized: "How clients pay you", comment: "Caption above a free text for account details or a payment app, printed on quotes and invoices"), paymentDetails)
    lazy var taxRateRow = CaptionedField("", taxRate)

    /// Called once the country changes, for what a form shows beside these fields.
    var onCountryChange: (() -> Void)?
    private(set) var country = SellerCountry("")
    private(set) var currencyCode = "EUR"
    private weak var host: UIViewController?

    init(host: UIViewController) {
        self.host = host
        for field in [number, taxNumber, registration, iban, bic] { field.autocapitalizationType = .allCharacters }
        for field in [number, taxNumber, registration, iban, bic, pixKey, paymentDetails] { field.autocorrectionType = .no }
        for field in [pixKey, paymentDetails, terms] { field.autocapitalizationType = .none }
        terms.autocapitalizationType = .sentences
        paymentDetails.placeholder = String(localized: "Bank and account number, or a payment app", comment: "Placeholder of the field for how clients pay")
        countryField.addAction(UIAction { [weak self] _ in self?.chooseCountry() }, for: .touchUpInside)
        currencyField.addAction(UIAction { [weak self] _ in self?.chooseCurrency() }, for: .touchUpInside)
        apply(country)
    }

    func show(_ profile: BusinessProfile) {
        let seller = profile.seller, means = profile.paymentMeans
        apply(SellerCountry(seller.address.countryCode))
        name.text = seller.legalName
        number.text = country.isEuropean || seller.taxNumber.trimmed.isEmpty ? seller.vatID : seller.taxNumber
        taxNumber.text = seller.taxNumber
        registration.text = seller.legalRegistrationID
        contact.text = seller.contactName
        email.text = seller.email
        phone.text = seller.phone
        street.text = seller.address.line1
        city.text = seller.address.city
        postalCode.text = seller.address.postalCode
        state.text = seller.address.region
        iban.text = means.iban
        bic.text = means.bic
        pixKey.text = means.pixKey
        paymentDetails.text = means.details
        terms.text = profile.defaultPaymentTerms
        showDefaults(currency: profile.defaultCurrencyCode, rate: Decimal(profile.defaultVATRatePercent))
        refreshVisibility()
    }

    /// Writes the fields into `profile`. A seller outside Europe has one business number, kept apart from the VAT ID the
    /// e-invoice rules read.
    func read(into profile: inout BusinessProfile) {
        profile.seller.legalName = name.trimmed
        profile.seller.vatID = country.isEuropean ? number.trimmed.normalizedVATID : ""
        profile.seller.taxNumber = country.isEuropean ? taxNumber.trimmed : number.trimmed
        profile.seller.legalRegistrationID = registration.trimmed
        profile.seller.contactName = contact.trimmed
        profile.seller.email = email.trimmed.normalizedEmail
        profile.seller.phone = phone.trimmed
        profile.seller.address = PostalAddress(
            line1: street.trimmed, line2: profile.seller.address.line2, city: city.trimmed, postalCode: postalCode.trimmed,
            region: country.addressesNameStates ? state.trimmed : "", countryCode: country.code)
        let account = PaymentMeans(iban: iban.trimmed).normalizedIBAN
        profile.paymentMeans = PaymentMeans(
            method: .creditTransfer, iban: account, bic: account.isEmpty ? "" : bic.trimmed, accountName: name.trimmed,
            pixKey: country.code == "BR" ? pixKey.trimmed : "", details: paymentDetails.trimmed)
        profile.defaultCurrencyCode = currencyCode
        profile.defaultVATRatePercent = DecimalInput.parse(taxRate.text).map { NSDecimalNumber(decimal: $0).doubleValue } ?? profile.defaultVATRatePercent
        profile.defaultPaymentTerms = terms.trimmed
    }

    /// Changes the country as the person would by choosing it, with the currency and the tax that go with it.
    func choose(_ code: String) {
        apply(SellerCountry(code))
        if let defaults = country.defaults {
            showDefaults(currency: defaults.currencyCode, rate: defaults.standardVATRatePercent)
        }
        refreshVisibility()
        onCountryChange?()
    }

    private func chooseCountry() {
        guard let host else { return }
        host.view.endEditing(true)
        ChoiceListViewController.countries(selected: country.code) { [weak self] in self?.choose($0) }.present(over: host)
    }

    private func chooseCurrency() {
        guard let host else { return }
        host.view.endEditing(true)
        ChoiceListViewController.currencies(selected: currencyCode, home: country.defaults?.currencyCode) { [weak self] code in
            self?.currencyCode = code
            self?.currencyField.value = Self.currencyTitle(code)
        }.present(over: host)
    }

    private func showDefaults(currency: String, rate: Decimal) {
        currencyCode = currency
        currencyField.value = Self.currencyTitle(currency)
        taxRate.text = DecimalInput.text(rate)
    }

    private static func currencyTitle(_ code: String) -> String {
        guard let name = Locale.current.localizedString(forCurrencyCode: code), name != code else { return code }
        return "\(name) (\(code))"
    }

    private func apply(_ country: SellerCountry) {
        self.country = country
        countryField.value = country.defaults == nil ? "" : country.name
        numberRow.caption = country.numberName()
        taxNumberRow.caption = ["DE", "AT"].contains(country.code)
            ? String(localized: "Tax number (Steuernummer)", comment: "Seller tax registration number with the local tax office, EN 16931 BT-32")
            : String(localized: "Tax ID", comment: "A business's tax number, in a country whose own name for it the app does not know")
        taxRateRow.caption = "\(country.taxName) %"
    }

    /// Keeps a field on screen that already holds something, whatever the country asks for.
    private func refreshVisibility() {
        let usesIBAN = country.defaults?.paymentStyle != .details && country.code != "BR"
        taxNumberRow.isHidden = !country.isEuropean
        registrationRow.isHidden = !country.isEuropean && registration.trimmed.isEmpty
        stateRow.isHidden = !country.addressesNameStates
        pixRow.isHidden = country.code != "BR"
        ibanRow.isHidden = !usesIBAN && iban.trimmed.isEmpty
        bicRow.isHidden = ibanRow.isHidden
    }
}
