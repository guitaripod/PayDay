import Foundation
import PayDayCore

/// The client's name as a page addresses it. A page in Japanese or Korean puts a title after the name, one for a person
/// and another for an organisation, and a page without it reads as rude.
enum Addressee {
    static func name(of client: Party, in bundle: Bundle = .main) -> String {
        let name = client.legalName.trimmed
        guard !name.isEmpty, !titles.contains(where: name.hasSuffix) else { return name }
        return isOrganisation(client)
            ? String(localized: "page.addressee.organisation", defaultValue: "\(name)", bundle: bundle,
                     comment: "A client that is a company or an institution, as a document addresses it. Japanese and Korean put the title for one after the name; other languages leave the name as it is")
            : String(localized: "page.addressee.person", defaultValue: "\(name)", bundle: bundle,
                     comment: "A client who is a person, as a document addresses them. Japanese and Korean put the title for one after the name; other languages leave the name as it is")
    }

    /// The name without a title the person typed with it, for a sentence that brings its own.
    static func bareName(of client: Party) -> String {
        let name = client.legalName.trimmed
        guard let title = titles.first(where: name.hasSuffix) else { return name }
        return String(name.dropLast(title.count)).trimmed
    }

    static func isOrganisation(_ client: Party) -> Bool {
        let name = client.legalName.trimmed.lowercased()
        return client.hasVATID || client.hasTaxNumber || !client.legalRegistrationID.trimmed.isEmpty
            || marks.contains(where: name.contains) || endings.contains(where: name.hasSuffix)
    }

    /// The titles a person may type with the name, the longer of two alike first.
    private static let titles = ["御中", "様", "さま", "殿", "先生", "귀하", "귀중", "선생님", "님"]

    /// What the name of an organisation has anywhere in it.
    private static let marks = [
        "株式会社", "有限会社", "合同会社", "合資会社", "合名会社", "(株)", "（株）", "㈱", "(有)", "（有）", "法人", "組合", "協会", "銀行", "金庫",
        "事務所", "歯科", "医院", "病院", "クリニック", "工務店", "商店", "商会", "商事", "工業", "建設", "産業", "不動産", "学校", "大学", "学園", "幼稚園",
        "保育園", "役所", "役場", "センター", "研究所", "製作所", "営業部", "総務部", "経理部", "カフェ", "レストラン", "サロン", "ホテル", "スタジオ",
        "주식회사", "(주)", "㈜", "유한회사", "협회", "조합", "은행", "병원", "의원", "치과", "학교", "대학", "센터", "사무소", "건설", "산업", "카페", "식당",
        "호텔", "스튜디오", "교회", " inc", " llc", " ltd", " gmbh", " corp", " co.", "k.k.",
    ]

    /// What only an organisation's name ends with.
    private static let endings = ["店", "社", "会", "工場", "상사", "공업", "법인"]
}
