import Foundation
#if canImport(Security)
import CryptoKit
import Security
#endif

/// Checks a signature against the file it came with: that the file still has the fingerprint that was signed, and that
/// the signature was made with the key of the certificate. Whether the certificate was withdrawn since is something only
/// its issuer can tell, and is not asked.
enum SignatureCheck {
    #if canImport(Security)
    static func state(of signer: SignerInfo, content: Data) -> SignedFile.Signature.State {
        guard let fingerprint = Digest(identifier: signer.digestAlgorithm) else { return .unchecked }
        if signer.statements != nil {
            guard let digest = signer.digest else { return .altered }
            guard digest == fingerprint.value(of: content) else { return .altered }
        }
        guard let certificate = signer.certificate.flatMap({ SecCertificateCreateWithData(nil, $0.data as CFData) }),
              let key = SecCertificateCopyKey(certificate),
              let algorithm = algorithm(for: signer, fingerprint: fingerprint),
              SecKeyIsAlgorithmSupported(key, .verify, algorithm)
        else { return .unchecked }
        let signed = signer.statements.map { Data($0) } ?? content
        if SecKeyVerifySignature(key, algorithm, signed as CFData, Data(signer.signature) as CFData, nil) { return .intact }
        return contradictsItself(signer, fingerprint: fingerprint) ? .unchecked : .altered
    }

    /// Some programs name one fingerprint for the file and another in the signature. Which of the two they used is
    /// anyone's guess, so a failed check says nothing about the file.
    private static func contradictsItself(_ signer: SignerInfo, fingerprint: Digest) -> Bool {
        Digest(identifier: signer.signatureAlgorithm).map { $0 != fingerprint } ?? false
    }

    private enum Digest {
        case sha1, sha256, sha384, sha512

        init?(identifier: String) {
            switch identifier {
            case "1.3.14.3.2.26", "1.2.840.113549.1.1.5", "1.2.840.10045.4.1": self = .sha1
            case "2.16.840.1.101.3.4.2.1", "1.2.840.113549.1.1.11", "1.2.840.10045.4.3.2": self = .sha256
            case "2.16.840.1.101.3.4.2.2", "1.2.840.113549.1.1.12", "1.2.840.10045.4.3.3": self = .sha384
            case "2.16.840.1.101.3.4.2.3", "1.2.840.113549.1.1.13", "1.2.840.10045.4.3.4": self = .sha512
            default: return nil
            }
        }

        var length: Int {
            switch self {
            case .sha1: return Insecure.SHA1.byteCount
            case .sha256: return SHA256.byteCount
            case .sha384: return SHA384.byteCount
            case .sha512: return SHA512.byteCount
            }
        }

        func value(of data: Data) -> [UInt8] {
            switch self {
            case .sha1: return Array(Insecure.SHA1.hash(data: data))
            case .sha256: return Array(SHA256.hash(data: data))
            case .sha384: return Array(SHA384.hash(data: data))
            case .sha512: return Array(SHA512.hash(data: data))
            }
        }
    }

    /// The system's name for the way the signature was made, or nil for one it does not offer.
    private static func algorithm(for signer: SignerInfo, fingerprint: Digest) -> SecKeyAlgorithm? {
        switch signer.signatureAlgorithm {
        case "1.2.840.113549.1.1.10":
            guard let digest = Digest(identifier: signer.padding.digestAlgorithm), signer.padding.saltLength == digest.length else { return nil }
            switch digest {
            case .sha1: return .rsaSignatureMessagePSSSHA1
            case .sha256: return .rsaSignatureMessagePSSSHA256
            case .sha384: return .rsaSignatureMessagePSSSHA384
            case .sha512: return .rsaSignatureMessagePSSSHA512
            }
        case "1.2.840.113549.1.1.1", "1.2.840.113549.1.1.5", "1.2.840.113549.1.1.11", "1.2.840.113549.1.1.12", "1.2.840.113549.1.1.13":
            switch fingerprint {
            case .sha1: return .rsaSignatureMessagePKCS1v15SHA1
            case .sha256: return .rsaSignatureMessagePKCS1v15SHA256
            case .sha384: return .rsaSignatureMessagePKCS1v15SHA384
            case .sha512: return .rsaSignatureMessagePKCS1v15SHA512
            }
        case "1.2.840.10045.2.1", "1.2.840.10045.4.1", "1.2.840.10045.4.3.2", "1.2.840.10045.4.3.3", "1.2.840.10045.4.3.4":
            switch fingerprint {
            case .sha1: return .ecdsaSignatureMessageX962SHA1
            case .sha256: return .ecdsaSignatureMessageX962SHA256
            case .sha384: return .ecdsaSignatureMessageX962SHA384
            case .sha512: return .ecdsaSignatureMessageX962SHA512
            }
        default: return nil
        }
    }
    #else
    static func state(of signer: SignerInfo, content: Data) -> SignedFile.Signature.State { .unchecked }
    #endif
}
