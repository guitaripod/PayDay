import Foundation

/// Reads the structured invoice of KSeF, Poland's national e-invoice exchange, in its versions FA(1) to FA(3).
struct KSeFInvoiceReader {
    private let root: XMLTree

    init(root: XMLTree) {
        self.root = root
    }

    func invoice() -> ReceivedInvoice? {
        guard let body = root.child("Fa") else { return nil }
        let currency = EInvoiceValue.currency(body.text("KodWaluty") ?? "PLN")
        var invoice = ReceivedInvoice(
            syntax: .ksef, format: .ksef(version: root.descendant("Naglowek", "KodFormularza")?.attributes["kodSystemowy"]),
            kind: kind(body), currency: currency)
        invoice.number = body.words("P_2") ?? ""
        invoice.issueDate = EInvoiceValue.date(body.text("P_1"))
        invoice.deliveryDate = EInvoiceValue.date(body.text("P_6"))
        invoice.period = period(body.child("OkresFa"))
        invoice.seller = participant(root.child("Podmiot1"))
        invoice.buyer = participant(root.child("Podmiot2"))
        invoice.payee = participant(root.children("Podmiot3").first { $0.text("Rola") == "1" })
        invoice.references = references(body)
        invoice.officialCodes = officialCodes(body)
        invoice.lines = body.children("FaWiersz").map { line($0, currency: currency) }
        if invoice.lines.isEmpty { invoice.lines = (body.child("Zamowienie")?.children("ZamowienieWiersz") ?? []).map { orderLine($0, currency: currency) } }
        invoice.taxes = taxes(body, lines: invoice.lines, currency: currency)
        invoice.adjustments = settlement(body, currency: currency)
        invoice.totals = totals(body, taxes: invoice.taxes, adjustments: invoice.adjustments, currency: currency)
        invoice.statesPaid = body.text("Platnosc", "Zaplacono") == "1"
        invoice.payments = payments(body)
        invoice.dueDate = (body.child("Platnosc")?.children("TerminPlatnosci") ?? []).compactMap { EInvoiceValue.date($0.text("Termin")) }.min()
        invoice.terms = terms(body)
        invoice.notes = notes(body)
        return invoice
    }

    private func kind(_ body: XMLTree) -> ReceivedInvoice.Kind {
        switch body.text("RodzajFaktury") {
        case "KOR", "KOR_ZAL", "KOR_ROZ": return .correction
        case "ZAL": return .prepayment
        default: return body.text("Adnotacje", "P_17") == "1" ? .selfBilled : .invoice
        }
    }

    private func period(_ element: XMLTree?) -> ReceivedInvoice.Period? {
        let period = ReceivedInvoice.Period(start: EInvoiceValue.date(element?.text("P_6_Od")), end: EInvoiceValue.date(element?.text("P_6_Do")))
        return period.start == nil && period.end == nil ? nil : period
    }

    /// Addresses come as two free lines, the second one usually with the postal code and the place.
    private func participant(_ element: XMLTree?) -> ReceivedInvoice.Participant {
        guard let element else { return .init() }
        var party = ReceivedInvoice.Participant()
        let identity = element.child("DaneIdentyfikacyjne")
        party.name = identity?.words("Nazwa") ?? identity?.words("PelnaNazwa")
            ?? [identity?.words("ImiePierwsze"), identity?.words("Nazwisko")].compactMap(\.self).joined(separator: " ")
        party.tradingName = identity?.words("NazwaHandlowa") ?? ""
        party.taxNumber = identity?.words("NIP") ?? identity?.words("NrID") ?? ""
        party.vatID = identity?.words("NrVatUE").map { (identity?.words("KodUE") ?? "") + $0 } ?? ""
        if let address = element.child("Adres") {
            party.addressLines = [address.words("AdresL1"), address.words("AdresL2")].compactMap(\.self)
            party.countryCode = address.words("KodKraju") ?? ""
        }
        party.phone = element.words("DaneKontaktowe", "Telefon") ?? ""
        party.email = element.words("DaneKontaktowe", "Email") ?? ""
        return party
    }

    private func references(_ body: XMLTree) -> ReceivedInvoice.References {
        var references = ReceivedInvoice.References()
        let conditions = body.child("WarunkiTransakcji")
        references.order = (conditions?.children("Zamowienia") ?? []).compactMap { $0.words("NrZamowienia") }.joined(separator: ", ")
        references.contract = (conditions?.children("Umowy") ?? []).compactMap { $0.words("NrUmowy") }.joined(separator: ", ")
        references.deliveryNote = body.children("WZ").map(\.text).filter { !$0.isEmpty }.joined(separator: ", ")
        references.buyer = root.words("Podmiot2", "NrKlienta") ?? ""
        references.precedingInvoices = body.children("DaneFaKorygowanej").compactMap { $0.words("NrFaKorygowanej") }
            + body.children("FakturaZaliczkowa").compactMap { $0.words("NrFaZaliczkowej") ?? $0.words("NrKSeFFaZaliczkowej") }
        return references
    }

    private func officialCodes(_ body: XMLTree) -> [ReceivedInvoice.OfficialCode] {
        let registers = root.descendant("Stopka", "Rejestry")
        let codes: [(String, String?)] = [
            ("KRS", registers?.words("KRS")), ("REGON", registers?.words("REGON")), ("BDO", registers?.words("BDO")),
        ]
        let marks = [
            ("P_16", "Metoda kasowa"), ("P_17", "Samofakturowanie"), ("P_18", "Odwrotne obciążenie"), ("P_18A", "Mechanizm podzielonej płatności"),
        ].filter { body.text("Adnotacje", $0.0) == "1" }.map(\.1)
        return codes.compactMap { code in code.1.map { .init(name: code.0, value: $0) } }
            + (marks.isEmpty ? [] : [.init(name: "Adnotacje", value: marks.joined(separator: ", "))])
    }

    /// A line carries its price and value without VAT, or both with it.
    private func line(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        line.id = element.text("NrWierszaFa") ?? ""
        line.name = element.words("P_7") ?? ""
        line.articleNumber = element.words("Indeks") ?? ""
        line.quantity = EInvoiceValue.decimal(element.text("P_8B"))
        line.unitCode = element.words("P_8A") ?? ""
        line.unitPrice = EInvoiceValue.decimal(element.text("P_9A") ?? element.text("P_9B"))
        line.total = EInvoiceValue.money(element.text("P_11") ?? element.text("P_11A"), in: currency)
        (line.vatCategory, line.vatRate) = Self.vat(element.text("P_12"))
        line.isBeforeCorrection = element.text("StanPrzed") == "1"
        line.isCounted = !line.isBeforeCorrection
        if let discount = EInvoiceValue.money(element.text("P_10"), in: currency), !discount.isZero {
            line.adjustments = [.init(isCharge: false, reason: "", percent: nil, amount: discount)]
        }
        return line
    }

    /// An invoice for a payment in advance lists what was ordered, not what is invoiced.
    private func orderLine(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        line.id = element.text("NrWierszaZam") ?? ""
        line.name = element.words("P_7Z") ?? ""
        line.quantity = EInvoiceValue.decimal(element.text("P_8BZ"))
        line.unitCode = element.words("P_8AZ") ?? ""
        line.unitPrice = EInvoiceValue.decimal(element.text("P_9AZ"))
        line.total = EInvoiceValue.money(element.text("P_11NettoZ"), in: currency)
        (line.vatCategory, line.vatRate) = Self.vat(element.text("P_12Z"))
        line.isBeforeCorrection = element.text("StanPrzedZ") == "1"
        line.isCounted = false
        return line
    }

    /// Rates are written as a number or as the letters Polish invoices use where there is none.
    private static func vat(_ rate: String?) -> (VATCategory?, Decimal?) {
        switch rate {
        case nil: return (nil, nil)
        case "0 KR", "0": return (.zeroRated, 0)
        case "0 WDT": return (.intraCommunity, 0)
        case "0 EX": return (.export, 0)
        case "zw": return (.exempt, nil)
        case "oo": return (.reverseCharge, nil)
        case "np I", "np II", "np": return (.outsideScope, nil)
        case let rate?: return (.standard, EInvoiceValue.decimal(rate))
        }
    }

    /// Every rate has numbered fields of its own, which do not name the rate where the law has changed it over the years.
    private func taxes(_ body: XMLTree, lines: [ReceivedInvoice.Line], currency: Currency) -> [ReceivedInvoice.Tax] {
        func tax(_ field: String, rates: [Decimal] = [], category: VATCategory) -> ReceivedInvoice.Tax? {
            guard let base = EInvoiceValue.money(body.text("P_13_\(field)"), in: currency) else { return nil }
            let amount = EInvoiceValue.money(body.text("P_14_\(field)"), in: currency)
            guard !base.isZero || !(amount?.isZero ?? true) else { return nil }
            let rate = rates.first { rate in lines.contains { $0.vatRate == rate } } ?? rates.first
            return .init(category: category, rate: rate, base: base, amount: amount, exemptionReason: category == .exempt ? exemption(body) : "")
        }
        return [
            tax("1", rates: [23, 22], category: .standard), tax("2", rates: [8, 7], category: .standard), tax("3", rates: [5], category: .standard),
            tax("4", rates: [4, 3], category: .standard), tax("5", category: .outsideScope),
            tax("6_1", category: .zeroRated), tax("6_2", category: .intraCommunity), tax("6_3", category: .export),
            tax("7", category: .exempt), tax("8", category: .outsideScope), tax("9", category: .outsideScope),
            tax("10", category: .reverseCharge), tax("11", category: .outsideScope),
        ].compactMap(\.self)
    }

    private func exemption(_ body: XMLTree) -> String {
        let reasons = body.descendant("Adnotacje", "Zwolnienie")
        return reasons?.words("P_19A") ?? reasons?.words("P_19B") ?? reasons?.words("P_19C") ?? ""
    }

    /// What the seller adds to the invoice or takes off it outside of VAT, such as interest or an earlier overpayment.
    private func settlement(_ body: XMLTree, currency: Currency) -> [ReceivedInvoice.Adjustment] {
        let settlement = body.child("Rozliczenie")
        func adjustments(_ name: String, isCharge: Bool) -> [ReceivedInvoice.Adjustment] {
            (settlement?.children(name) ?? []).compactMap { element in
                guard let amount = EInvoiceValue.money(element.text("Kwota"), in: currency), !amount.isZero else { return nil }
                return .init(isCharge: isCharge, reason: element.words("Powod") ?? "", percent: nil, amount: amount, step: .payable)
            }
        }
        return adjustments("Obciazenia", isCharge: true) + adjustments("Odliczenia", isCharge: false)
    }

    private func totals(
        _ body: XMLTree, taxes: [ReceivedInvoice.Tax], adjustments: [ReceivedInvoice.Adjustment], currency: Currency
    ) -> ReceivedInvoice.Totals {
        var totals = ReceivedInvoice.Totals()
        totals.net = EInvoiceValue.sum(taxes.compactMap { $0.base?.amount }, in: currency)
        totals.tax = EInvoiceValue.sum(taxes.compactMap { $0.amount?.amount }, in: currency)
        totals.gross = EInvoiceValue.money(body.text("P_15"), in: currency)
        let paid = (body.child("Platnosc")?.children("ZaplataCzesciowa") ?? []).compactMap { EInvoiceValue.decimal($0.text("KwotaZaplatyCzesciowej")) }
        totals.prepaid = EInvoiceValue.sum(paid, in: currency)
        let settled = EInvoiceValue.decimal(body.text("Rozliczenie", "DoZaplaty")) ?? EInvoiceValue.decimal(body.text("Rozliczenie", "DoRozliczenia")).map { -$0 }
        totals.thirdParty = settled.flatMap { due in totals.gross.map { Money(rounding: due - $0.amount, in: currency) } }.flatMap { $0.isZero ? nil : $0 }
        totals.payable = (settled ?? totals.gross?.amount).map { Money(rounding: $0 - paid.reduce(0, +), in: currency) }
        return totals
    }

    /// Poland writes its account numbers without the country in front, which turns them into an IBAN.
    private func payments(_ body: XMLTree) -> [ReceivedInvoice.Payment] {
        guard let payment = body.child("Platnosc") else { return [] }
        let method = Self.method(payment.text("FormaPlatnosci"))
        let description = payment.words("OpisPlatnosci") ?? payment.text("FormaPlatnosci").flatMap { Self.methodNames[$0] } ?? ""
        let accounts = payment.children("RachunekBankowyFaktora") + payment.children("RachunekBankowy")
        guard !accounts.isEmpty else { return description.isEmpty ? [] : [.init(method: method, description: description)] }
        return accounts.map { account in
            let number = IBAN.normalized(account.text("NrRB") ?? "")
            return .init(
                method: method == .other ? .transfer : method, description: description,
                iban: number.count == 26 && number.allSatisfy(\.isNumber) ? "PL\(number)" : number,
                bic: account.words("SWIFT") ?? "", accountName: "")
        }
    }

    private static func method(_ code: String?) -> ReceivedInvoice.Payment.Method {
        switch code {
        case "1": return .cash
        case "2": return .card
        case "6": return .transfer
        default: return .other
        }
    }

    private static let methodNames = [
        "1": "Gotówka", "2": "Karta", "3": "Bon", "4": "Czek", "5": "Kredyt", "6": "Przelew", "7": "Mobilna",
    ]

    private func terms(_ body: XMLTree) -> String {
        let payment = body.child("Platnosc")
        let deadlines = (payment?.children("TerminPlatnosci") ?? []).compactMap { deadline -> String? in
            guard let text = deadline.child("TerminOpis") else { return nil }
            let parts = [text.words("Ilosc"), text.words("Jednostka"), text.words("ZdarzeniePoczatkowe")].compactMap(\.self)
            return parts.isEmpty ? text.text : parts.joined(separator: " ")
        }
        let discount = [payment?.words("Skonto", "WysokoscSkonta"), payment?.words("Skonto", "WarunkiSkonta")].compactMap(\.self).joined(separator: ", ")
        return (deadlines + [discount]).filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private func notes(_ body: XMLTree) -> [String] {
        let details = body.children("DodatkowyOpis").compactMap { note -> String? in
            [note.words("Klucz"), note.words("Wartosc")].compactMap(\.self).joined(separator: ": ")
        }
        let reason = body.words("PrzyczynaKorekty")
        let footer = (root.child("Stopka")?.children("Informacje") ?? []).compactMap { $0.text("StopkaFaktury") }
        return ([reason].compactMap(\.self) + details + footer).filter { !$0.isEmpty }
    }
}
