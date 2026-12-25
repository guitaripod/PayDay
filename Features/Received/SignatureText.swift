import Foundation
import PayDayCore

/// Everything a signature says to a person, in the interface language.
enum SignatureText {
    /// Who signed, each name once: the same person often signs a file twice.
    static func title(_ signatures: [SignedFile.Signature]) -> String {
        let names = signatures.compactMap(name).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        guard !names.isEmpty else {
            return String(localized: "Signed, but the file doesn't say by whom", comment: "Title of the card about a file's digital signature when it names nobody")
        }
        return String(localized: "Signed by \(names.formatted(.list(type: .and)))", comment: "Title of the card about a file's digital signature; the argument is one or more names")
    }

    static func name(_ signature: SignedFile.Signature) -> String? {
        [signature.certificate?.name, signature.certificate?.organization].compactMap(\.self).first { !$0.isEmpty }
    }

    static func state(_ state: SignedFile.Signature.State) -> String {
        switch state {
        case .intact: return String(localized: "Unchanged since it was signed", comment: "The digital signature of a file matches it")
        case .altered: return String(localized: "Changed after it was signed", comment: "The digital signature of a file no longer matches it")
        case .unchecked: return String(localized: "This kind of signature can't be checked here", comment: "The digital signature of a file was made in a way the app does not know")
        }
    }

    static func symbol(_ state: SignedFile.Signature.State) -> String {
        switch state {
        case .intact: return "checkmark.seal.fill"
        case .altered: return "exclamationmark.triangle.fill"
        case .unchecked: return "seal"
        }
    }

    /// What the signatures say together: one that no longer matches outweighs all others.
    static func state(of signatures: [SignedFile.Signature]) -> SignedFile.Signature.State {
        let states = signatures.map(\.state)
        return states.contains(.altered) ? .altered : states.contains(.unchecked) ? .unchecked : .intact
    }

    static func summary(_ signatures: [SignedFile.Signature]) -> String {
        let date = signatures.compactMap { $0.signedAt ?? $0.stampedAt }.max().map(day)
        return [state(state(of: signatures)), date].compactMap(\.self).joined(separator: " · ")
    }

    static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }

    static func moment(_ date: Date) -> String {
        date.formatted(date: .numeric, time: .shortened)
    }

    /// The first and the last day of a certificate, short enough to share a line.
    static func span(_ days: [Date]) -> String {
        days.map { $0.formatted(date: .numeric, time: .omitted) }.joined(separator: " – ")
    }

    /// What the check covers and what it leaves to the issuer of the certificate.
    static var limits: String {
        String(localized: "Pay Day compares the file with its signature on this device. It doesn't ask the issuer whether the certificate was withdrawn.",
               comment: "Small print under the details of a file's digital signature")
    }
}

extension SignedFile.Signature {
    /// Whether it was signed on a day the certificate was not valid, by the clock of the signer or of the time stamp.
    var isOutsideValidity: Bool {
        guard let moment = stampedAt ?? signedAt, let certificate else { return false }
        return certificate.validFrom.map { moment < $0 } ?? false || certificate.validUntil.map { moment > $0 } ?? false
    }
}
