import Foundation
import Testing
@testable import PayDayCore

/// Messages as mail programs write them, line breaks included.
enum MailSamples {
    static func message(_ lines: String) -> Data {
        Data(lines.replacingOccurrences(of: "\n", with: "\r\n").utf8)
    }

    static func base64(_ text: String) -> String { Data(text.utf8).base64EncodedString() }

    static let letter = message("""
        Received: from mx.example.it (mx.example.it [192.0.2.1])
        \tby mail.example.com; Tue, 22 Dec 2026 10:11:13 +0100
        From: =?UTF-8?Q?Societ=C3=A0_Alfa_S=2Er=2El=2E?= <fatture@example.it>
        To: "Rossi, Anna" <anna@example.com>
        Subject: =?UTF-8?B?\(base64("Fattura n. 118 – attività"))?=
         =?UTF-8?Q?_di_dicembre?=
        Date: Tue, 22 Dec 2026 10:11:12 +0100 (CET)
        MIME-Version: 1.0
        Content-Type: multipart/mixed; boundary="=_b;1"

        This is a multi-part message in MIME format.
        --=_b;1
        Content-Type: multipart/alternative; boundary=inner

        --inner
        Content-Type: text/plain; charset=iso-8859-15
        Content-Transfer-Encoding: quoted-printable

        Buongiorno, in allegato la fattura di 1.200 =A4. La =
        prego di confermare.
        --inner
        Content-Type: text/html; charset=utf-8

        <html><body><p>Buongiorno</p></body></html>
        --inner--
        --=_b;1
        Content-Type: application/octet-stream
        Content-Disposition: attachment; filename*0*=utf-8''Fattura%20n.%20118;
         filename*1*=%20%C3%A8%20firmata.xml.p7m
        Content-Transfer-Encoding: base64

        \(base64("signed bytes"))
        --=_b;1--
        """)

    /// Certified mail: the operator signs a message that carries the real one.
    static let certified = message("""
        From: "Per conto di: studio@pec.example.it" <posta-certificata@pec.example.it>
        To: anna@pec.example.com
        Subject: POSTA CERTIFICATA: Contratto
        Date: Mon, 21 Dec 2026 09:00:00 +0100
        MIME-Version: 1.0
        Content-Type: multipart/signed; protocol="application/x-pkcs7-signature"; micalg=sha-256; boundary="outer"

        --outer
        Content-Type: multipart/mixed; boundary="mid"

        --mid
        Content-Type: text/plain; charset=utf-8

        Messaggio di posta certificata
        --mid
        Content-Type: application/xml; name="daticert.xml"
        Content-Disposition: inline; filename="daticert.xml"

        <postacert/>
        --mid
        Content-Type: message/rfc822; name="postacert.eml"
        Content-Disposition: inline; filename="postacert.eml"

        From: studio@pec.example.it
        To: anna@pec.example.com
        Subject: Contratto
        Date: Mon, 21 Dec 2026 08:59:58 +0100
        Content-Type: multipart/mixed; boundary="in"

        --in
        Content-Type: text/plain

        Le mando il contratto.
        --in
        Content-Type: application/pdf; name="contratto.pdf"
        Content-Transfer-Encoding: base64

        \(base64("%PDF-1.7"))
        --in--
        --mid--
        --outer
        Content-Type: application/x-pkcs7-signature; name="smime.p7s"
        Content-Transfer-Encoding: base64

        MIIB
        --outer--
        """)
}

@Suite("E-mail messages kept as files")
struct MailMessageTests {
    private func text(_ body: String, type: String = "text/html; charset=utf-8", encoding: String = "8bit") -> String? {
        MailMessage.read(MailSamples.message("Content-Type: \(type)\nContent-Transfer-Encoding: \(encoding)\n\n\(body)"))?.text
    }

    @Test("A letter with a file: names in any alphabet, the words as typed, and the file under its full name")
    func letter() throws {
        let message = try #require(MailMessage.read(MailSamples.letter))
        #expect(message.subject == "Fattura n. 118 – attività di dicembre")
        #expect(message.from == "Società Alfa S.r.l. <fatture@example.it>")
        #expect(message.to == "\"Rossi, Anna\" <anna@example.com>")
        #expect(message.date == Date(timeIntervalSince1970: 1_797_930_672))
        #expect(message.text == "Buongiorno, in allegato la fattura di 1.200 €. La prego di confermare.")
        #expect(message.attachments.map(\.name) == ["Fattura n. 118 è firmata.xml.p7m"])
        #expect(message.attachments.map(\.data) == [Data("signed bytes".utf8)])
    }

    @Test("Certified mail lists the letter it carries, not the operator's signature, and that letter opens in turn")
    func certifiedMail() throws {
        let message = try #require(MailMessage.read(MailSamples.certified))
        #expect(message.text == "Messaggio di posta certificata")
        #expect(message.attachments.map(\.name) == ["daticert.xml", "postacert.eml"])
        #expect(message.attachments[0].data == Data("<postacert/>".utf8))
        let inner = try #require(MailMessage.read(message.attachments[1].data))
        #expect(inner.subject == "Contratto")
        #expect(inner.text == "Le mando il contratto.")
        #expect(inner.attachments.map(\.name) == ["contratto.pdf"])
        #expect(inner.attachments.map(\.mimeType) == ["application/pdf"])
        #expect(inner.attachments.map(\.data) == [Data("%PDF-1.7".utf8)])
    }

    @Test("A signed part that left its envelope behind is a message too, whatever its line breaks")
    func signedPart() throws {
        let message = try #require(MailMessage.read(Data("Content-Type: text/plain; charset=utf-8\n\nHello\nthere\n".utf8)))
        #expect(message.text == "Hello\nthere")
        #expect(message.subject.isEmpty && message.from.isEmpty && message.date == nil && message.attachments.isEmpty)
    }

    @Test("A picture that only decorates the page is no attachment, and a message without a name is called by its subject")
    func partsWithoutNames() throws {
        let message = try #require(MailMessage.read(MailSamples.message("""
            Content-Type: multipart/mixed; boundary=a

            --a
            Content-Type: multipart/related; boundary=b

            --b
            Content-Type: text/html

            <p>Hi <img src="cid:logo"></p>
            --b
            Content-Type: image/png; name=logo.png
            Content-ID: <logo>

            png
            --b--
            --a
            Content-Type: message/rfc822

            Subject: =?iso-8859-1?Q?Gr=FC=DFe?=
            From: a@example.com

            Bye
            --a
            Content-Type: image/png

            photo
            --a--
            """)))
        #expect(message.text == "Hi")
        #expect(message.attachments.map(\.name) == ["Grüße.eml", "png"])
    }

    @Test("A web page becomes its words", arguments: [
        ("<style>p{color:red}</style><p>Dear&nbsp;Anna,</p>\r\n<p>the total is&#160;5&nbsp;&euro; &amp; <b>due</b>\r\ntoday.</p>", "Dear Anna,\n\nthe total is\u{A0}5 € & due today."),
        ("<ul><li>One</li><li>Two</li></ul>", "• One\n• Two"),
        ("<table><tr><td>Net</td><td>100</td></tr><tr><td>VAT</td><td>22</td></tr></table>", "Net 100\n\nVAT 22"),
        ("a<br>b<br/>c<!-- <p>no</p> -->d", "a\nb\ncd"),
        ("&lt;b&gt; R&D &unknown; &#x20AC;", "<b> R&D &unknown; €"),
        ("<head><title>No</title></head>Yes", "Yes"),
    ])
    func webPages(html: String, words: String) {
        #expect(text(html) == words)
    }

    @Test("Text in old alphabets, wrapped and flowed lines", arguments: [
        ("text/plain; charset=iso-8859-1", "quoted-printable", "Gr=FC=DFe =80", "Grüße €"),
        ("text/plain; charset=\"windows-1251\"", "quoted-printable", "=CF=F0=E8=E2=E5=F2", "Привет"),
        ("text/plain; charset=nonsense", "8bit", "Città", "Città"),
        ("text/plain; format=flowed", "7bit", "one \ntwo\n-- \nAnna", "one two\n-- \nAnna"),
        ("text/plain", "quoted-printable", "50=25 off=\n now =zz", "50% off now =zz"),
        ("text/plain", "base64", "SGVsbG8=", "Hello"),
    ])
    func alphabets(type: String, encoding: String, body: String, expected: String) {
        #expect(text(body, type: type, encoding: encoding) == expected)
    }

    @Test("A damaged message shows what is left of it")
    func leftovers() throws {
        let message = try #require(MailMessage.read(MailSamples.message("""
            From: <anna@example.com>
            To: bo@example.com
            this line lost its name
            Content-Type: multipart/mixed; boundary="other"

            --mark
            Hello
            """)))
        #expect(message.from == "anna@example.com")
        #expect(message.to == "bo@example.com")
        #expect(message.text == "--mark\nHello")
        #expect(MailPart(MailSamples.message("Content-Transfer-Encoding: base64\n\nA")).content == Data("A".utf8))
    }

    @Test("What is no message is not taken for one", arguments: [
        "Buongiorno", "", "\n", "<a>x: y</a>", "%PDF-1.7\nContent-Type: x", "Oggetto: prova\n\nCiao", "Note: buy milk\nand bread: two", "From: nobody",
    ])
    func otherText(text: String) {
        #expect(MailMessage.read(Data(text.utf8)) == nil)
    }

    @Test("Dates with and without the day, the seconds and the name of the zone", arguments: [
        "Tue, 22 Dec 2026 10:11:00 +0100 (CET)", "22 Dec 2026 10:11 +0100", "Tue, 22 Dec 2026 09:11:00 GMT", "22 Dec 26 10:11:00 +0100",
    ])
    func dates(text: String) {
        #expect(MailText.date(text) == Date(timeIntervalSince1970: 1_797_930_660))
    }

    @Test("A message cut anywhere, or with any byte changed, never stops the app")
    func damage() {
        for sample in [MailSamples.letter, MailSamples.certified] {
            for end in stride(from: 0, to: sample.count, by: 7) { _ = MailMessage.read(sample.prefix(end)) }
            for index in stride(from: 0, to: sample.count, by: 5) {
                var changed = sample
                changed[index] = changed[index] &+ 13
                _ = MailMessage.read(changed)
            }
        }
        let cut = MailMessage.read(MailSamples.certified.prefix(1_100))
        #expect(cut?.text == "Messaggio di posta certificata")
    }

    @Test("Parts within parts end somewhere")
    func nesting() throws {
        let deep = (0..<2_000).map { "Content-Type: multipart/mixed; boundary=b\($0)\n\n--b\($0)\n" }.joined()
        #expect(try #require(MailMessage.read(Data(deep.utf8))).attachments.isEmpty)
        let wide = "Content-Type: multipart/mixed; boundary=b\n\n" + String(repeating: "--b\nContent-Type: image/png\n\nx\n", count: 3_000)
        #expect(try #require(MailMessage.read(Data(wide.utf8))).attachments.count == 499)
    }
}
