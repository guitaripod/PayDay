import Foundation

/// Validates an EU VAT identifier against the authority (VIES), brokered by the
/// Worker. The app implementation performs the authenticated HTTPS round-trip.
/// Validation is always advisory — a freelancer offline must still issue.
public protocol VATValidating: Sendable {
    func validate(vatID: String) async throws -> VATValidationResult
}

/// The result of a VIES lookup. `reachable == false` means the service could
/// not be consulted (network/authority down), which must never block issuing.
public struct VATValidationResult: Sendable, Equatable, Hashable, Codable {
    public let vatID: String
    public let valid: Bool
    public let reachable: Bool
    public let name: String?
    public let address: String?

    public init(vatID: String, valid: Bool, reachable: Bool, name: String? = nil, address: String? = nil) {
        self.vatID = vatID
        self.valid = valid
        self.reachable = reachable
        self.name = name
        self.address = address
    }

    public static func unreachable(_ vatID: String) -> VATValidationResult {
        VATValidationResult(vatID: vatID, valid: false, reachable: false)
    }
}

/// Foreign-exchange reference rates (ECB), brokered by the Worker, for
/// presenting an invoice total in a second currency. Never used to alter the
/// invoice's own monetary terms — display only.
public protocol ExchangeRateProviding: Sendable {
    func rate(from base: String, to quote: String) async throws -> Decimal
}
