import Foundation

/// A signed file (`.p7m`, `.tsd`) opened: what is inside once every signature around it is taken off, and who signed.
///
/// Italian invoices, contracts and court papers travel like this. The signature is a wrapper no ordinary app opens, so
/// the file inside stays hidden until the wrapper is off. Nothing is sent anywhere to do it.
public struct SignedFile: Sendable, Equatable {
    public enum Failure: Error, Sendable, Equatable {
        /// The file is a signature, but breaks off or contradicts itself.
        case damaged
        /// The signature travels apart from what it signs, so there is nothing to show.
        case detached
        /// The file is encrypted for someone, not signed.
        case encrypted
    }

    public struct Signature: Sendable, Equatable {
        public enum State: Sendable, Equatable {
            /// The file is the one that was signed, to the last byte.
            case intact
            /// The file or the signature was changed afterwards.
            case altered
            /// The signature is made in a way this device cannot check.
            case unchecked
        }

        public var certificate: SignerCertificate?
        /// When the signer says they signed.
        public var signedAt: Date?
        /// When a time-stamping authority saw the signature.
        public var stampedAt: Date?
        public var state: State
    }

    public let content: Data
    /// Everyone who signed, the innermost signature first.
    public let signatures: [Signature]

    /// A file signed again and again wraps one signature around the other.
    private static let mostLayers = 12

    /// Opens every signature around `data`, or returns nil when there is none.
    public static func open(_ data: Data) throws(Failure) -> SignedFile? {
        var content = data
        var signatures: [Signature] = []
        var isSigned = false
        for _ in 0..<mostLayers {
            guard let envelope = try SignatureEnvelope.open(content) else { break }
            isSigned = true
            content = envelope.content
            signatures = envelope.signatures + signatures
        }
        return isSigned ? SignedFile(content: content, signatures: signatures) : nil
    }
}
