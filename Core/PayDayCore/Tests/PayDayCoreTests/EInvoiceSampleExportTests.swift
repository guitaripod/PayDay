import Foundation
import Testing
@testable import PayDayCore

@Suite("German e-invoice samples")
struct EInvoiceSampleExportTests {
    static let profiles: [EInvoiceProfile] = [.en16931, .xrechnung]

    @Test("Every German sample is compliant in every profile", arguments: profiles)
    func compliant(profile: EInvoiceProfile) throws {
        for sample in GermanSamples.all() {
            let issues = InvoiceValidator.validate(sample.invoice, profile: profile).filter { $0.severity == .error }
            #expect(issues.isEmpty, "\(sample.name) in \(profile.rawValue): \(issues.map(\.rule))")
        }
    }

    @Test("Writes every sample for the KoSIT validator when PAYDAY_EINVOICE_SAMPLES names a folder")
    func export() throws {
        guard let folder = ProcessInfo.processInfo.environment["PAYDAY_EINVOICE_SAMPLES"], !folder.isEmpty else { return }
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for profile in Self.profiles {
            for sample in GermanSamples.all() {
                let xml = try CIIInvoiceWriter(profile: profile).xml(for: sample.invoice)
                let file = directory.appendingPathComponent("\(sample.name).\(profile.rawValue).xml")
                try xml.write(to: file, atomically: true, encoding: .utf8)
            }
            for sample in GermanSamples.refused() {
                let rules = InvoiceValidator.validate(sample.invoice, profile: profile)
                    .filter { $0.severity == .error }.map(\.rule).sorted()
                let base = directory.appendingPathComponent("refused-\(sample.name).\(profile.rawValue)")
                try CIIInvoiceWriter(profile: profile).buildXML(for: sample.invoice).serialize()
                    .write(to: base.appendingPathExtension("xml"), atomically: true, encoding: .utf8)
                try rules.joined(separator: "\n").write(to: base.appendingPathExtension("rules"), atomically: true, encoding: .utf8)
            }
        }
    }
}
