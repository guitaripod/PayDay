import Foundation

/// Reads Mexico's invoice, the CFDI, in its versions 3.2 to 4.0. Everything it says stands in attributes.
struct CFDIInvoiceReader {
    private let root: XMLTree

    init(root: XMLTree) {
        self.root = root
    }

    func invoice() -> ReceivedInvoice? {
        guard root.child("Emisor") != nil, value("Total") != nil else { return nil }
        let currency = EInvoiceValue.currency(value("Moneda").flatMap { $0 == "XXX" ? "MXN" : $0 } ?? "MXN")
        var invoice = ReceivedInvoice(syntax: .cfdi, format: .cfdi(version: value("Version")), kind: kind, currency: currency)
        invoice.number = [value("Serie"), value("Folio")].compactMap(\.self).joined(separator: " ")
        if invoice.number.isEmpty { invoice.number = stamp.map { Self.value("UUID", of: $0) ?? "" } ?? "" }
        invoice.issueDate = EInvoiceValue.date(value("Fecha"))
        invoice.seller = participant(root.child("Emisor"), postalCode: value("LugarExpedicion"))
        invoice.buyer = participant(root.child("Receptor"), postalCode: nil)
        invoice.references.precedingInvoices = root.children("CfdiRelacionados").flatMap { $0.children("CfdiRelacionado") }
            .compactMap { Self.value("UUID", of: $0) }
        let receipts = receivedPayments
        invoice.lines = receipts.isEmpty ? (root.child("Conceptos")?.children("Concepto") ?? []).map { line($0, currency: currency) } : receipts
        invoice.taxes = taxes(currency)
        invoice.adjustments = discount(currency)
        invoice.totals = totals(currency)
        if let paid = Self.sum(receipts), let currency = receipts.first?.total?.currency { (invoice.totals, invoice.currency) = (.init(payable: paid), currency) }
        invoice.payments = payment
        invoice.statesPaid = value("MetodoPago") == "PUE" && kind == .invoice
        invoice.officialCodes = officialCodes
        invoice.satCheck = satCheck
        invoice.terms = value("CondicionesDePago") ?? ""
        return invoice
    }

    /// Attributes changed their first letter from small to capital between the versions.
    private static func value(_ name: String, of element: XMLTree) -> String? {
        let found = element.attributes[name] ?? element.attributes[name.prefix(1).lowercased() + name.dropFirst()]
        return found.map(\.trimmed).flatMap { $0.isEmpty ? nil : $0 }
    }

    private func value(_ name: String) -> String? { Self.value(name, of: root) }

    private var stamp: XMLTree? { root.descendant("Complemento", "TimbreFiscalDigital") }

    /// State and city taxes, such as the one on hotel nights, stand in a supplement of their own.
    private var localTaxes: XMLTree? { root.descendant("Complemento", "ImpuestosLocales") }

    /// The receipt of a payment states zero as its total. What was paid, and for which invoices, stands in a supplement.
    private var receivedPayments: [ReceivedInvoice.Line] {
        (root.descendant("Complemento", "Pagos")?.children("Pago") ?? []).flatMap { payment -> [ReceivedInvoice.Line] in
            let day = EInvoiceValue.date(Self.value("FechaPago", of: payment))
            return payment.children("DoctoRelacionado").map { document in
                var line = ReceivedInvoice.Line()
                let number = [Self.value("Serie", of: document), Self.value("Folio", of: document)].compactMap(\.self).joined(separator: " ")
                let identifier = Self.value("IdDocumento", of: document) ?? ""
                (line.name, line.note) = number.isEmpty ? (identifier, "") : (number, identifier)
                line.period = day.map { .init(start: $0, end: nil) }
                line.total = EInvoiceValue.money(
                    Self.value("ImpPagado", of: document) ?? Self.value("Monto", of: payment),
                    in: EInvoiceValue.currency(Self.value("MonedaDR", of: document) ?? Self.value("MonedaP", of: payment) ?? "MXN"))
                return line
            }
        }
    }

    private static func sum(_ lines: [ReceivedInvoice.Line]) -> Money? {
        guard let currency = lines.first?.total?.currency, lines.allSatisfy({ $0.total?.currency == currency }) else { return nil }
        return EInvoiceValue.sum(lines.compactMap { $0.total?.amount }, in: currency)
    }

    /// `N` is a pay slip, `P` the receipt of a payment and `T` goods on their way: none of them asks for money.
    private var kind: ReceivedInvoice.Kind {
        switch value("TipoDeComprobante")?.lowercased() {
        case "e", "egreso": return .creditNote
        case "n", "p", "t", "nomina", "traslado": return .receipt
        default: return .invoice
        }
    }

    private func participant(_ element: XMLTree?, postalCode: String?) -> ReceivedInvoice.Participant {
        guard let element else { return .init() }
        var party = ReceivedInvoice.Participant()
        party.name = Self.value("Nombre", of: element) ?? Self.value("Rfc", of: element) ?? ""
        party.taxNumber = Self.value("Rfc", of: element) ?? ""
        party.postalCode = Self.value("DomicilioFiscalReceptor", of: element) ?? postalCode.flatMap { $0.count == 5 ? $0 : nil } ?? ""
        party.countryCode = "MX"
        return party
    }

    private func line(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        line.name = (Self.value("Descripcion", of: element) ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        line.articleNumber = Self.value("NoIdentificacion", of: element) ?? ""
        line.quantity = EInvoiceValue.decimal(Self.value("Cantidad", of: element))
        line.unitCode = Self.value("Unidad", of: element) ?? Self.value("ClaveUnidad", of: element) ?? ""
        line.unitPrice = EInvoiceValue.decimal(Self.value("ValorUnitario", of: element))
        line.total = EInvoiceValue.money(Self.value("Importe", of: element), in: currency)
        let vat = element.descendant("Impuestos", "Traslados")?.children("Traslado").first { Self.value("Impuesto", of: $0) == "002" }
        line.vatRate = vat.flatMap(Self.rate)
        if let discount = EInvoiceValue.money(Self.value("Descuento", of: element), in: currency), !discount.isZero {
            line.adjustments = [.init(isCharge: false, reason: "", percent: nil, amount: discount)]
        }
        return line
    }

    private static func rate(_ tax: XMLTree) -> Decimal? {
        (EInvoiceValue.decimal(value("TasaOCuota", of: tax)) ?? EInvoiceValue.decimal(value("Tasa", of: tax)).map { $0 / 100 }).map { $0 * 100 }
    }

    /// Value added tax is `002` and needs no name; the special tax on fuel, drinks and tobacco and local taxes have theirs.
    private func taxes(_ currency: Currency) -> [ReceivedInvoice.Tax] {
        let local = (localTaxes?.children("TrasladosLocales") ?? []).map { tax in
            ReceivedInvoice.Tax(
                name: Self.value("ImpLocTrasladado", of: tax) ?? "", category: .standard,
                rate: EInvoiceValue.decimal(Self.value("TasadeTraslado", of: tax)), base: nil,
                amount: EInvoiceValue.money(Self.value("Importe", of: tax), in: currency))
        }
        return local + (root.child("Impuestos")?.child("Traslados")?.children("Traslado") ?? []).map { tax in
            let name = Self.value("Impuesto", of: tax) ?? ""
            let isQuota = Self.value("TipoFactor", of: tax) == "Cuota"
            return .init(
                name: name == "003" || name == "IEPS" ? "IEPS" : "", category: .standard, rate: isQuota ? nil : Self.rate(tax),
                base: EInvoiceValue.money(Self.value("Base", of: tax), in: currency),
                amount: EInvoiceValue.money(Self.value("Importe", of: tax), in: currency))
        }
    }

    private func discount(_ currency: Currency) -> [ReceivedInvoice.Adjustment] {
        guard let amount = EInvoiceValue.money(value("Descuento"), in: currency), !amount.isZero else { return [] }
        return [.init(isCharge: false, reason: "", percent: nil, amount: amount)]
    }

    private func totals(_ currency: Currency) -> ReceivedInvoice.Totals {
        var totals = ReceivedInvoice.Totals()
        let taxes = root.child("Impuestos")
        totals.lines = EInvoiceValue.money(value("SubTotal"), in: currency)
        totals.allowances = EInvoiceValue.money(value("Descuento"), in: currency)
        totals.net = totals.lines.map { Money(rounding: $0.amount - (totals.allowances?.amount ?? 0), in: currency) }
        func total(_ federal: String, _ group: String, _ entry: String, local: String) -> Money {
            let parts = taxes?.child(group)?.children(entry).compactMap { EInvoiceValue.decimal(Self.value("Importe", of: $0)) } ?? []
            let stated = taxes.flatMap { EInvoiceValue.decimal(Self.value(federal, of: $0)) } ?? parts.reduce(0, +)
            return Money(rounding: stated + (localTaxes.flatMap { EInvoiceValue.decimal(Self.value(local, of: $0)) } ?? 0), in: currency)
        }
        totals.tax = total("TotalImpuestosTrasladados", "Traslados", "Traslado", local: "TotaldeTraslados")
        let withheld = total("TotalImpuestosRetenidos", "Retenciones", "Retencion", local: "TotaldeRetenciones")
        totals.withheld = withheld.isZero ? nil : withheld
        totals.payable = EInvoiceValue.money(value("Total"), in: currency)
        totals.gross = totals.payable.map { Money(rounding: $0.amount + (totals.withheld?.amount ?? 0), in: currency) }
        return totals
    }

    private var payment: [ReceivedInvoice.Payment] {
        guard let code = value("FormaPago"), kind != .receipt else { return [] }
        let method: ReceivedInvoice.Payment.Method = switch code {
        case "01": .cash
        case "03": .transfer
        case "04", "28", "29": .card
        default: .other
        }
        return [.init(method: method, description: OfficialNames.mexicanPayments[code] ?? code)]
    }

    /// The address the QR code on a printed CFDI leads to: who sent it, to whom, how much, and the end of the seal.
    private var satCheck: URL? {
        guard let folio = stamp.flatMap({ Self.value("UUID", of: $0) }), let total = value("Total"), let seal = value("Sello"),
              let sender = root.child("Emisor").flatMap({ Self.value("Rfc", of: $0) }),
              let recipient = root.child("Receptor").flatMap({ Self.value("Rfc", of: $0) })
        else { return nil }
        let query = [("id", folio), ("re", sender), ("rr", recipient), ("tt", total), ("fe", String(seal.suffix(8)))].compactMap { name, value in
            value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.intersection(.init(charactersIn: "\u{0}"..."\u{7F}")).union(.init(charactersIn: "-.")))
                .map { "\(name)=\($0)" }
        }
        return URL(string: "https://verificacfdi.facturaelectronica.sat.gob.mx/default.aspx?" + query.joined(separator: "&"))
    }

    private var officialCodes: [ReceivedInvoice.OfficialCode] {
        let type = value("TipoDeComprobante").map { $0.count == 1 ? $0.uppercased() : $0 }
        let use = root.child("Receptor").flatMap { Self.value("UsoCFDI", of: $0) }
        let regime = root.child("Emisor").flatMap { Self.value("RegimenFiscal", of: $0) }
        let codes: [(String, String?)] = [
            ("Folio fiscal", stamp.flatMap { Self.value("UUID", of: $0) }),
            ("Tipo de comprobante", OfficialNames.described(type, in: OfficialNames.mexicanDocumentTypes)),
            ("Uso CFDI", OfficialNames.described(use, in: OfficialNames.mexicanUses)),
            ("Método de pago", OfficialNames.described(value("MetodoPago"), in: OfficialNames.mexicanPaymentPlans)),
            ("Régimen fiscal", OfficialNames.described(regime, in: OfficialNames.mexicanTaxRegimes)),
            ("Lugar de expedición", value("LugarExpedicion")),
        ]
        return codes.compactMap { code in code.1.map { .init(name: code.0, value: $0) } }
    }
}
