import Foundation

/// What the codes of Italy's and Mexico's tax offices stand for, in the words of the offices themselves. People there
/// know the names, the files carry only the codes.
enum OfficialNames {
    static func described(_ code: String?, in names: [String: String]) -> String? {
        code.map { code in names[code].map { "\(code): \($0)" } ?? code }
    }

    static let italianDocumentTypes = [
        "TD01": "Fattura", "TD02": "Acconto/anticipo su fattura", "TD03": "Acconto/anticipo su parcella", "TD04": "Nota di credito",
        "TD05": "Nota di debito", "TD06": "Parcella", "TD07": "Fattura semplificata", "TD08": "Nota di credito semplificata",
        "TD09": "Nota di debito semplificata", "TD16": "Integrazione fattura reverse charge interno",
        "TD17": "Integrazione/autofattura per acquisto servizi dall'estero", "TD18": "Integrazione per acquisto di beni intracomunitari",
        "TD19": "Integrazione/autofattura per acquisto di beni ex art. 17 c. 2 DPR 633/72",
        "TD20": "Autofattura per regolarizzazione e integrazione delle fatture", "TD21": "Autofattura per splafonamento",
        "TD22": "Estrazione beni da deposito IVA", "TD23": "Estrazione beni da deposito IVA con versamento dell'IVA",
        "TD24": "Fattura differita (art. 21 c. 4 lett. a)", "TD25": "Fattura differita (art. 21 c. 4 lett. b)",
        "TD26": "Cessione di beni ammortizzabili e per passaggi interni",
        "TD27": "Fattura per autoconsumo o per cessioni gratuite senza rivalsa", "TD28": "Acquisti da San Marino con IVA",
    ]

    static let italianTaxRegimes = [
        "RF01": "Ordinario", "RF02": "Contribuenti minimi", "RF04": "Agricoltura e attività connesse e pesca",
        "RF05": "Vendita sali e tabacchi", "RF06": "Commercio fiammiferi", "RF07": "Editoria", "RF08": "Gestione servizi telefonia pubblica",
        "RF09": "Rivendita documenti di trasporto pubblico e di sosta", "RF10": "Intrattenimenti, giochi e altre attività",
        "RF11": "Agenzie viaggi e turismo", "RF12": "Agriturismo", "RF13": "Vendite a domicilio",
        "RF14": "Rivendita beni usati, oggetti d'arte, d'antiquariato o da collezione",
        "RF15": "Agenzie di vendite all'asta di oggetti d'arte, antiquariato o da collezione", "RF16": "IVA per cassa P.A.",
        "RF17": "IVA per cassa", "RF18": "Altro", "RF19": "Forfettario",
    ]

    /// Why a line carries no VAT.
    static let italianExemptions = [
        "N1": "Escluse ex art. 15", "N2.1": "Non soggette ad IVA ai sensi degli artt. da 7 a 7-septies del DPR 633/72",
        "N2.2": "Non soggette - altri casi", "N3.1": "Non imponibili - esportazioni", "N3.2": "Non imponibili - cessioni intracomunitarie",
        "N3.3": "Non imponibili - cessioni verso San Marino",
        "N3.4": "Non imponibili - operazioni assimilate alle cessioni all'esportazione",
        "N3.5": "Non imponibili - a seguito di dichiarazioni d'intento",
        "N3.6": "Non imponibili - altre operazioni che non concorrono alla formazione del plafond", "N4": "Esenti",
        "N5": "Regime del margine / IVA non esposta in fattura",
        "N6.1": "Inversione contabile - cessione di rottami e altri materiali di recupero",
        "N6.2": "Inversione contabile - cessione di oro e argento", "N6.3": "Inversione contabile - subappalto nel settore edile",
        "N6.4": "Inversione contabile - cessione di fabbricati", "N6.5": "Inversione contabile - cessione di telefoni cellulari",
        "N6.6": "Inversione contabile - cessione di prodotti elettronici",
        "N6.7": "Inversione contabile - prestazioni comparto edile e settori connessi",
        "N6.8": "Inversione contabile - operazioni settore energetico", "N6.9": "Inversione contabile - altri casi",
        "N7": "IVA assolta in altro stato UE",
    ]

    static let italianPayments = [
        "MP01": "Contanti", "MP02": "Assegno", "MP03": "Assegno circolare", "MP04": "Contanti presso Tesoreria", "MP05": "Bonifico",
        "MP06": "Vaglia cambiario", "MP07": "Bollettino bancario", "MP08": "Carta di pagamento", "MP09": "RID", "MP10": "RID utenze",
        "MP11": "RID veloce", "MP12": "RIBA", "MP13": "MAV", "MP14": "Quietanza erario", "MP15": "Giroconto su conti di contabilità speciale",
        "MP16": "Domiciliazione bancaria", "MP17": "Domiciliazione postale", "MP18": "Bollettino di c/c postale", "MP19": "SEPA Direct Debit",
        "MP20": "SEPA Direct Debit CORE", "MP21": "SEPA Direct Debit B2B", "MP22": "Trattenuta su somme già riscosse", "MP23": "PagoPA",
    ]

    static let mexicanDocumentTypes = ["I": "Ingreso", "E": "Egreso", "T": "Traslado", "N": "Nómina", "P": "Pago"]

    static let mexicanPayments = [
        "01": "Efectivo", "02": "Cheque nominativo", "03": "Transferencia electrónica de fondos", "04": "Tarjeta de crédito",
        "05": "Monedero electrónico", "06": "Dinero electrónico", "08": "Vales de despensa", "12": "Dación en pago",
        "13": "Pago por subrogación", "14": "Pago por consignación", "15": "Condonación", "17": "Compensación", "23": "Novación",
        "24": "Confusión", "25": "Remisión de deuda", "26": "Prescripción o caducidad", "27": "A satisfacción del acreedor",
        "28": "Tarjeta de débito", "29": "Tarjeta de servicios", "30": "Aplicación de anticipos", "31": "Intermediario pagos",
        "99": "Por definir",
    ]

    static let mexicanPaymentPlans = ["PUE": "Pago en una sola exhibición", "PPD": "Pago en parcialidades o diferido"]

    static let mexicanUses = [
        "G01": "Adquisición de mercancías", "G02": "Devoluciones, descuentos o bonificaciones", "G03": "Gastos en general",
        "I01": "Construcciones", "I02": "Mobiliario y equipo de oficina por inversiones", "I03": "Equipo de transporte",
        "I04": "Equipo de cómputo y accesorios", "I05": "Dados, troqueles, moldes, matrices y herramental",
        "I06": "Comunicaciones telefónicas", "I07": "Comunicaciones satelitales", "I08": "Otra maquinaria y equipo",
        "D01": "Honorarios médicos, dentales y gastos hospitalarios", "D02": "Gastos médicos por incapacidad o discapacidad",
        "D03": "Gastos funerales", "D04": "Donativos", "D05": "Intereses reales pagados por créditos hipotecarios",
        "D06": "Aportaciones voluntarias al SAR", "D07": "Primas por seguros de gastos médicos",
        "D08": "Gastos de transportación escolar obligatoria", "D09": "Depósitos en cuentas para el ahorro y planes de pensiones",
        "D10": "Pagos por servicios educativos (colegiaturas)", "S01": "Sin efectos fiscales", "CP01": "Pagos", "CN01": "Nómina",
        "P01": "Por definir",
    ]

    static let mexicanTaxRegimes = [
        "601": "General de Ley Personas Morales", "603": "Personas Morales con Fines no Lucrativos",
        "605": "Sueldos y Salarios e Ingresos Asimilados a Salarios", "606": "Arrendamiento",
        "607": "Enajenación o Adquisición de Bienes", "608": "Demás ingresos",
        "610": "Residentes en el Extranjero sin Establecimiento Permanente en México", "611": "Ingresos por Dividendos",
        "612": "Personas Físicas con Actividades Empresariales y Profesionales", "614": "Ingresos por intereses",
        "615": "Ingresos por obtención de premios", "616": "Sin obligaciones fiscales",
        "620": "Sociedades Cooperativas de Producción que optan por diferir sus ingresos", "621": "Incorporación Fiscal",
        "622": "Actividades Agrícolas, Ganaderas, Silvícolas y Pesqueras", "623": "Opcional para Grupos de Sociedades",
        "624": "Coordinados", "625": "Actividades Empresariales con ingresos a través de Plataformas Tecnológicas",
        "626": "Régimen Simplificado de Confianza",
    ]
}
