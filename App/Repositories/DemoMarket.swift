#if DEBUG
import Foundation
import PayDayCore

/// The fictional renovation business a capture shows in one country, and the people it works for there.
struct DemoMarket {
    let country: String
    let seller: Party
    let payment: PaymentMeans
    /// The first is the client of the documents a capture opens, so it has a whole address.
    let clients: [Party]
    /// What the business stamps beside its name, column by column from the right, where that is the custom.
    var seal: [String] = []

    static func forRegion(_ region: String?) -> DemoMarket {
        all.first { $0.country == region } ?? all[0]
    }

    private init(
        _ country: String, name: String, short: String, contact: String, street: String, postal: String, city: String, state: String = "",
        vatID: String = "", registration: String = "", number: String = "", phone: String, domain: String,
        iban: String = "", bic: String = "", pix: String = "", details: String = "",
        client: (name: String, street: String, postal: String, city: String, state: String), others: [String], seal: [String] = []
    ) {
        self.country = country
        seller = Party(
            id: "demo-seller", legalName: name, tradingName: short, contactName: contact, email: "hello@\(domain).example", phone: phone,
            address: PostalAddress(line1: street, city: city, postalCode: postal, region: state, countryCode: country),
            vatID: vatID, legalRegistrationID: registration, taxNumber: number)
        payment = PaymentMeans(method: .creditTransfer, iban: iban, bic: bic, accountName: name, pixKey: pix, details: details)
        let first = Party(
            id: "demo-client-0", legalName: client.name, email: "client@mail.example",
            address: PostalAddress(line1: client.street, city: client.city, postalCode: client.postal, region: client.state, countryCode: country))
        clients = [first] + others.enumerated().map { index, name in
            Party(id: "demo-client-\(index + 1)", legalName: name, address: PostalAddress(line1: "", city: city, postalCode: "", countryCode: country))
        }
        self.seal = seal
    }

    private static let all: [DemoMarket] = europe + elsewhere

    private static let europe: [DemoMarket] = [
        .init("DE", name: "Lindenhof Ausbau GmbH", short: "Lindenhof Ausbau", contact: "Mara Hoffmann", street: "Sophienstraße 14", postal: "10178", city: "Berlin",
              vatID: "DE318204775", registration: "HRB 204118", phone: "+49 30 2758 1940", domain: "lindenhof",
              iban: "DE89 3704 0044 0532 0130 00", bic: "COBADEFFXXX",
              client: ("Lena Brandt", "Kastanienallee 52", "10119", "Berlin", ""),
              others: ["Café Morgenrot", "Praxis Dr. Seidel", "Jonas Keller", "Hausverwaltung Nordend", "Buchhandlung Tausend", "Petra Lorenz", "Kita Sonnenhof"]),
        .init("FR", name: "Lumen Rénovation EURL", short: "Lumen Rénovation", contact: "Hélène Marchand", street: "8 rue des Tanneurs", postal: "69002", city: "Lyon",
              vatID: "FR27552081317", registration: "552 081 317", phone: "+33 4 55 50 01 42", domain: "lumen-renovation",
              iban: "FR76 3000 6000 0112 3456 7890 189", bic: "AGRIFRPP",
              client: ("Camille Roux", "12 cours Gambetta", "69003", "Lyon", ""),
              others: ["Café des Lices", "Cabinet Perrin", "Julien Morel", "Syndic Rive Gauche", "Librairie Page Douze", "Nadia Benali", "Crèche Les Lutins"]),
        .init("IT", name: "Edilizia Greco S.r.l.s.", short: "Edilizia Greco", contact: "Matteo Greco", street: "Via dei Mille 21", postal: "40121", city: "Bologna", state: "BO",
              vatID: "IT04817520968", registration: "BO-1482207", phone: "+39 051 555 0142", domain: "edilizia-greco",
              iban: "IT60 X054 2811 1010 0000 0123 456", bic: "BCITITMM",
              client: ("Giulia Ferrante", "Via Saragozza 48", "40123", "Bologna", "BO"),
              others: ["Bar Portico", "Studio dott. Rinaldi", "Paolo Conti", "Condominio Aurora", "Libreria Nove", "Elena Marchetti", "Asilo Il Girasole"]),
        .init("ES", name: "Reformas Nómada S.L.", short: "Reformas Nómada", contact: "Lucía Navarro", street: "Calle de Alcalá 120", postal: "28009", city: "Madrid",
              vatID: "ESB84522017", registration: "B84522017", phone: "+34 915 550 142", domain: "reformas-nomada",
              iban: "ES91 2100 0418 4502 0005 1332", bic: "CAIXESBB",
              client: ("Marta Ibáñez", "Calle de Goya 17", "28001", "Madrid", ""),
              others: ["Café Comercio Norte", "Clínica Dra. Sanz", "Javier Ortega", "Comunidad Retiro 8", "Librería Séptima", "Ana Beltrán", "Escuela Los Olmos"]),
        .init("NL", name: "Kade Verbouwingen B.V.", short: "Kade Verbouwingen", contact: "Sanne de Vries", street: "Prinsengracht 233", postal: "1015 DT", city: "Amsterdam",
              vatID: "NL862514093B01", registration: "68251409", phone: "+31 20 555 0142", domain: "kade-verbouwingen",
              iban: "NL91 ABNA 0417 1643 00", bic: "ABNANL2A",
              client: ("Joost van der Linden", "Haarlemmerdijk 63", "1013 KB", "Amsterdam", ""),
              others: ["Café De Punt", "Praktijk Bakker", "Femke Visser", "VvE Westerdok", "Boekhandel Kaft", "Karim El Amrani", "Kinderopvang Zon"]),
        .init("PL", name: "Zorza Remonty Sp. z o.o.", short: "Zorza Remonty", contact: "Agnieszka Wrona", street: "ul. Piękna 24/26", postal: "00-549", city: "Warszawa",
              vatID: "PL5252871309", registration: "0000481562", phone: "+48 22 555 01 42", domain: "zorza-remonty",
              iban: "PL61 1090 1014 0000 0712 1981 2874", bic: "WBKPPLPP",
              client: ("Katarzyna Zielińska", "ul. Mokotowska 47", "00-542", "Warszawa", ""),
              others: ["Kawiarnia Poranek", "Gabinet dr Nowak", "Tomasz Lis", "Wspólnota Piękna 12", "Księgarnia Zakładka", "Ewa Kowalczyk", "Przedszkole Słonko"]),
        .init("FI", name: "Kelo Remontit Oy", short: "Kelo Remontit", contact: "Aino Virtanen", street: "Annankatu 31", postal: "00100", city: "Helsinki",
              vatID: "FI28471935", registration: "2847193-5", phone: "+358 9 555 0142", domain: "kelo-remontit",
              iban: "FI21 1234 5600 0007 85", bic: "NDEAFIHH",
              client: ("Mikko Laine", "Fredrikinkatu 33", "00120", "Helsinki", ""),
              others: ["Kahvila Aamu", "Hammaslääkäri Salo", "Anneli Koskinen", "As Oy Kallionkulma", "Kirjakauppa Sivu", "Ville Niemi", "Päiväkoti Aurinko"]),
        .init("SE", name: "Fjärilen Bygg AB", short: "Fjärilen Bygg", contact: "Elsa Lindqvist", street: "Götgatan 22", postal: "118 46", city: "Stockholm",
              vatID: "SE559214806701", registration: "559214-8067", phone: "+46 8 555 01 42", domain: "fjarilen-bygg",
              iban: "SE45 5000 0000 0583 9825 7466", bic: "ESSESESS",
              client: ("Erik Sandberg", "Hornsgatan 48", "118 21", "Stockholm", ""),
              others: ["Kafé Morgon", "Tandläkare Ek", "Sara Holm", "Brf Utsikten", "Bokhandeln Kapitel", "Ahmed Nilsson", "Förskolan Solen"]),
        .init("DK", name: "Vindfang Byg ApS", short: "Vindfang Byg", contact: "Freja Nielsen", street: "Jægersborggade 18", postal: "2200", city: "København N",
              vatID: "DK41736259", registration: "41736259", phone: "+45 55 50 01 42", domain: "vindfang-byg",
              iban: "DK50 0040 0440 1162 43", bic: "DABADKKK",
              client: ("Mads Kjær", "Nørrebrogade 62", "2200", "København N", ""),
              others: ["Café Morgen", "Tandlæge Friis", "Sofie Lund", "E/F Solgården", "Boghandlen Side 9", "Emil Thomsen", "Børnehaven Solen"]),
        .init("NO", name: "Fjellsol Bygg AS", short: "Fjellsol Bygg", contact: "Ingrid Haugen", street: "Thorvald Meyers gate 40", postal: "0555", city: "Oslo",
              vatID: "NO927184303MVA", registration: "927 184 303", phone: "+47 55 50 01 42", domain: "fjellsol-bygg",
              iban: "NO93 8601 1117 947", bic: "DNBANOKK",
              client: ("Kari Solberg", "Markveien 28", "0554", "Oslo", ""),
              others: ["Kafé Morgen", "Tannlege Dahl", "Jonas Berg", "Borettslaget Utsikten", "Bokhandelen Kapittel", "Amina Hansen", "Solstrålen barnehage"]),
        .init("GB", name: "Fernhill Renovations Ltd", short: "Fernhill Renovations", contact: "Imogen Clarke", street: "14 Queen Square", postal: "BS1 4NT", city: "Bristol",
              vatID: "GB284716103", registration: "09481527", phone: "+44 117 496 0142", domain: "fernhill-renovations",
              iban: "GB29 NWBK 6016 1331 9268 19", bic: "NWBKGB2L",
              client: ("Oliver Hayes", "22 Corn Street", "BS1 1HT", "Bristol", ""),
              others: ["Daybreak Café", "Clifton Dental", "Grace Morgan", "Harbourside Flats", "Page Nine Books", "Samuel Reed", "Sunny Bank Nursery"]),
    ]

    private static let elsewhere: [DemoMarket] = [
        .init("US", name: "Harbor Street Renovations LLC", short: "Harbor Street Renovations", contact: "Dana Whitfield", street: "218 Harbor Street", postal: "04101", city: "Portland", state: "ME",
              phone: "(207) 555-0142", domain: "harborstreet", details: "ACH or check, payable to Harbor Street Renovations LLC",
              client: ("Rachel Nguyen", "47 Pine Street", "04102", "Portland", "ME"),
              others: ["Daybreak Café", "Bayview Dental", "Andre Bell", "Eastern Prom Condos", "Page Nine Books", "Elena Torres", "Sunny Bank Preschool"]),
        .init("KR", name: "한빛인테리어", short: "한빛인테리어", contact: "김도윤", street: "마포구 월드컵로 120", postal: "04001", city: "서울특별시",
              number: "123-45-67890", phone: "02-555-0142", domain: "hanbit", details: "계좌이체 1234-567-890123 (예금주 김도윤)",
              client: ("이서연", "마포구 성미산로 88", "03985", "서울특별시", ""),
              others: ["모닝카페", "서울밝은치과", "박준호", "한강빌라 관리사무소", "책방 아홉쪽", "최유진", "햇살어린이집"], seal: ["김도", "윤인"]),
        .init("JP", name: "あおぞら工務店", short: "あおぞら工務店", contact: "佐藤 美咲", street: "高円寺南2-14-8", postal: "166-0003", city: "杉並区", state: "東京都",
              number: "T1234567890123", phone: "03-5555-0142", domain: "aozora", details: "みどり銀行 杉並支店 普通 1234567 アオゾラコウムテン",
              client: ("田中 恵", "代沢5-18-3", "155-0032", "世田谷区", "東京都"),
              others: ["喫茶あさひ", "みどり歯科", "鈴木 健一", "メゾン杉並管理組合", "本屋 九頁", "高橋 葵", "ひだまり保育園"], seal: ["あおぞ", "ら工務", "店之印"]),
        .init("TW", name: "向陽室內裝修有限公司", short: "向陽室內裝修", contact: "陳怡君", street: "和平東路二段106號", postal: "106", city: "台北市大安區",
              number: "12345675", phone: "02-5555-0142", domain: "sunnyside", details: "銀行轉帳 1234-567-890123",
              client: ("林雅婷", "松仁路88號", "110", "台北市信義區", ""),
              others: ["晨光咖啡", "明亮牙醫診所", "張志豪", "和平大廈管委會", "第九頁書店", "黃詩涵", "小太陽幼兒園"], seal: ["向陽室", "內裝修", "公司印"]),
        .init("BR", name: "Reforma Boa Vista Ltda", short: "Reforma Boa Vista", contact: "Camila Andrade", street: "Rua das Acácias 215", postal: "05429-000", city: "São Paulo", state: "SP",
              number: "12.345.678/0001-95", phone: "(11) 95555-0142", domain: "reformaboavista", pix: "contato@reformaboavista.example",
              client: ("Juliana Martins", "Rua Harmonia 320", "05435-000", "São Paulo", "SP"),
              others: ["Café Amanhecer", "Clínica Dra. Souza", "Rafael Lima", "Condomínio Jardim Sul", "Livraria Página Nove", "Beatriz Rocha", "Escola Raio de Sol"]),
        .init("MX", name: "Remodelaciones La Ceiba", short: "Remodelaciones La Ceiba", contact: "Diego Salgado", street: "Av. Álvaro Obregón 145", postal: "06700", city: "Ciudad de México", state: "CDMX",
              number: "RCE180412AB3", phone: "55 5555 0142", domain: "laceiba", details: "CLABE 0123 4567 8901 2345 67",
              client: ("Fernanda Castillo", "Calle Orizaba 88", "06700", "Ciudad de México", "CDMX"),
              others: ["Café Amanecer", "Clínica Dra. Rivas", "Luis Herrera", "Condominio Las Lomas", "Librería Página Nueve", "Andrea Flores", "Jardín de Niños Sol"]),
        .init("SG", name: "晨光装修", short: "晨光装修", contact: "林佳颖", street: "12 Jalan Besar #03-08", postal: "208787", city: "Singapore",
              number: "201812345K", phone: "+65 5555 0142", domain: "chenguang", details: "PayNow UEN 201812345K",
              client: ("陈美玲", "88 Tiong Bahru Road #05-12", "160088", "Singapore", ""),
              others: ["早安咖啡", "明亮牙科", "黄伟杰", "碧山阁管委会", "第九页书店", "林诗雨", "小太阳幼儿园"], seal: ["晨光", "装修"]),
    ]
}
#endif
