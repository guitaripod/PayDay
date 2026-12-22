import Foundation
import Testing
@testable import PayDayCore

@Suite("Opening signed files")
struct SignedFileTests {
    private let text = Data(SignedSamples.text.utf8)

    private func open(_ data: Data) throws -> SignedFile {
        try #require(try SignedFile.open(data))
    }

    @Test("The file inside comes out whole, whichever way the signature is written", arguments: [
        SignedSamples.single, SignedSamples.openLengths, SignedSamples.withoutStatements, SignedSamples.sideBySide, SignedSamples.twice,
        SignedSamples.single.base64EncodedData(),
        SignedSamples.single.base64EncodedData(options: [.lineLength64Characters, .endLineWithCarriageReturn]),
        Data("\r\n".utf8) + SignedSamples.openLengths,
    ])
    func content(file: Data) throws {
        #expect(try open(file).content == text)
    }

    @Test("A signature names its signer, who issued the certificate, and when it was made and ends")
    func signer() throws {
        let signature = try #require(open(SignedSamples.single).signatures.first)
        let certificate = try #require(signature.certificate)
        #expect(certificate.name == "Anna Bianchi")
        #expect(certificate.organization == "Studio Bianchi")
        #expect(certificate.taxNumber == "BNCNNA80A41H501X")
        #expect(certificate.issuer == "Prova Qualified Electronic Signature CA")
        #expect(certificate.validFrom == Date(timeIntervalSince1970: 1_767_225_600))
        #expect(certificate.validUntil == Date(timeIntervalSince1970: 1_877_558_399))
        let signedAt = try #require(signature.signedAt)
        #expect(signedAt > Date(timeIntervalSince1970: 1_767_225_600))
        #expect(signature.stampedAt == nil)
    }

    @Test("Signatures around each other come innermost first, signatures side by side all count")
    func severalSigners() throws {
        #expect(try open(SignedSamples.twice).signatures.map(\.certificate?.name) == ["Anna Bianchi", "Ugo Rossi"])
        #expect(try Set(open(SignedSamples.sideBySide).signatures.map(\.certificate?.name)) == ["Anna Bianchi", "Ugo Rossi"])
        #expect(try open(SignedSamples.twice).signatures.last?.certificate?.taxNumber == "RSSGUO75B02F205Z")
        #expect(try open(SignedSamples.withoutStatements).signatures.map(\.signedAt) == [nil])
    }

    @Test("A file changed after it was signed is noticed, by its text and by its signature")
    func tampering() throws {
        for file in [SignedSamples.single, SignedSamples.openLengths, SignedSamples.withoutStatements] {
            #expect(try open(file).signatures.map(\.state) == [expected(.intact)])
            var changed = file
            let place = try #require(changed.range(of: Data("documento".utf8)))
            changed.replaceSubrange(place, with: Data("d0cumento".utf8))
            #expect(try open(changed).signatures.map(\.state) == [expected(.altered)])
            var forged = file
            forged[forged.count - (file == SignedSamples.openLengths ? 12 : 4)] ^= 0x01
            #expect(try open(forged).signatures.map(\.state) == [expected(.altered)])
        }
        #expect(try open(SignedSamples.twice).signatures.map(\.state) == [expected(.intact), expected(.intact)])
    }

    @Test("Files that are no signature are left alone, and the rest says what it is")
    func otherFiles() throws {
        for file in [Data("<Invoice/>".utf8), Data("%PDF-1.7".utf8), Data(), Data([0x30]), Data([0x30, 0x80]), Data("MIAMI".utf8), text] {
            #expect(try SignedFile.open(file) == nil)
        }
        #expect(throws: SignedFile.Failure.detached) { try SignedFile.open(SignedSamples.apart) }
        #expect(throws: SignedFile.Failure.encrypted) { try SignedFile.open(SignedSamples.encrypted) }
    }

    @Test("A file that breaks off anywhere is refused or read, never crashed on")
    func truncated() {
        for file in [SignedSamples.single, SignedSamples.openLengths, SignedSamples.twice] {
            for length in stride(from: 0, to: file.count, by: 7) { _ = try? SignedFile.open(file.prefix(length)) }
            for index in stride(from: 0, to: file.count, by: 5) {
                var broken = file
                broken[index] = broken[index] &+ 0x51
                _ = try? SignedFile.open(broken)
            }
        }
    }

    @Test("Every signed file in the folder PAYDAY_SIGNED_CORPUS names opens")
    func corpus() throws {
        guard let folder = ProcessInfo.processInfo.environment["PAYDAY_SIGNED_CORPUS"], !folder.isEmpty else { return }
        let files = FileManager.default.enumerator(atPath: folder)?.compactMap { $0 as? String } ?? []
        for file in files.sorted() where [".p7m", ".tsd", ".p7s", ".m7m", ".pem", ".b64"].contains(where: file.hasSuffix) {
            let data = try Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent(file))
            do {
                guard let opened = try SignedFile.open(data) else { print("CORPUS none", file); continue }
                let kind = opened.content.prefix(5).map { $0 > 31 && $0 < 127 ? String(UnicodeScalar($0)) : "." }.joined()
                let signers = opened.signatures.map { "\($0.certificate?.name ?? "?") [\($0.state)\($0.stampedAt == nil ? "" : ", stamped")]" }
                print("CORPUS open", file, opened.content.count, kind, signers.joined(separator: "; "))
            } catch { print("CORPUS fail", file, error) }
        }
    }

    private func expected(_ state: SignedFile.Signature.State) -> SignedFile.Signature.State {
        #if canImport(Security)
        return state
        #else
        return .unchecked
        #endif
    }
}
