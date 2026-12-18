import Foundation
import MidgarCore
import PayDayCore

/// Worker-backed VAT validation. Conforms to the Kit protocol so view models
/// depend on the abstraction, not the transport. Always advisory — any failure
/// degrades to `unreachable` and never blocks issuing.
final class VATValidationService: VATValidating {
    private let client: WorkerClient
    init(client: WorkerClient = .shared) { self.client = client }

    private struct Body: Encodable, Sendable { let vatID: String }

    func validate(vatID: String) async throws -> VATValidationResult {
        do {
            return try await client.post("v1/vat/validate", body: Body(vatID: vatID), as: VATValidationResult.self)
        } catch {
            MidgarLog.notice("VAT validation unreachable: \(error)", category: .vat)
            return .unreachable(vatID)
        }
    }
}

/// Worker-backed ECB exchange rates, display-only.
final class ExchangeRateService: ExchangeRateProviding {
    private let client: WorkerClient
    init(client: WorkerClient = .shared) { self.client = client }

    private struct RateResponse: Decodable { let rate: Double }

    func rate(from base: String, to quote: String) async throws -> Decimal {
        let response = try await client.get(
            "v1/fx/rates",
            query: [URLQueryItem(name: "base", value: base), URLQueryItem(name: "quote", value: quote)],
            as: RateResponse.self)
        return Decimal(response.rate)
    }
}
