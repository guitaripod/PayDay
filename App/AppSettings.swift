import Foundation
import PayDayCore

/// Raw values align with `UIUserInterfaceStyle` so a stored mode maps straight
/// onto a window override.
enum AppearanceMode: Int, CaseIterable {
    case system = 0
    case light = 1
    case dark = 2
}

enum AppSettings {
    private static var defaults: UserDefaults { .standard }

    private enum Key {
        static let appearance = "payday.appearance"
        static let hasOnboarded = "payday.hasOnboarded"
        static let didSeedDemo = "payday.didSeedDemo"
        static let defaultCurrency = "payday.defaultCurrency"
        static let defaultVATRate = "payday.defaultVATRate"
        static let defaultPaymentTermDays = "payday.defaultPaymentTermDays"
        static let defaultEInvoiceProfile = "payday.defaultEInvoiceProfile"
        static let showsDocumentPages = "payday.showsDocumentPages"
        static let aiConsentGranted = "payday.aiConsentGranted"
        static let aiConsentProvider = "payday.aiConsentProvider"
    }

    static var appearance: AppearanceMode {
        get { AppearanceMode(rawValue: defaults.integer(forKey: Key.appearance)) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: Key.appearance) }
    }

    static var hasOnboarded: Bool {
        get { defaults.bool(forKey: Key.hasOnboarded) }
        set { defaults.set(newValue, forKey: Key.hasOnboarded) }
    }

    static var didSeedDemo: Bool {
        get { defaults.bool(forKey: Key.didSeedDemo) }
        set { defaults.set(newValue, forKey: Key.didSeedDemo) }
    }

    static var defaultCurrencyCode: String {
        get { defaults.string(forKey: Key.defaultCurrency) ?? (Locale.current.currency?.identifier ?? "EUR") }
        set { defaults.set(newValue, forKey: Key.defaultCurrency) }
    }

    /// The seller's home standard VAT rate, used to pre-fill new lines; the device region's until a business is set up.
    static var defaultVATRatePercent: Double {
        get { (defaults.object(forKey: Key.defaultVATRate) as? Double) ?? regionalVATRatePercent }
        set { defaults.set(newValue, forKey: Key.defaultVATRate) }
    }

    private static var regionalVATRatePercent: Double {
        let rate = Locale.current.region.flatMap { RegionalDefaults.forCountry($0.identifier) }?.standardVATRatePercent
        return NSDecimalNumber(decimal: rate ?? 24).doubleValue
    }

    static var defaultPaymentTermDays: Int {
        get { (defaults.object(forKey: Key.defaultPaymentTermDays) as? Int) ?? 14 }
        set { defaults.set(newValue, forKey: Key.defaultPaymentTermDays) }
    }

    static var defaultEInvoiceProfile: String {
        get { defaults.string(forKey: Key.defaultEInvoiceProfile) ?? "en16931" }
        set { defaults.set(newValue, forKey: Key.defaultEInvoiceProfile) }
    }

    /// Whether the iPad shows documents as pages or as rows; nil until the person chooses, and the window decides.
    static var showsDocumentPages: Bool? {
        get { defaults.object(forKey: Key.showsDocumentPages) as? Bool }
        set { defaults.set(newValue, forKey: Key.showsDocumentPages) }
    }

    /// Whether the user has explicitly consented to Pay Day sending AI-drafting
    /// content to its third-party AI provider. Gates every AI call.
    static var aiConsentGranted: Bool {
        get { defaults.bool(forKey: Key.aiConsentGranted) && defaults.string(forKey: Key.aiConsentProvider) == aiProvider }
        set {
            defaults.set(newValue, forKey: Key.aiConsentGranted)
            defaults.set(aiProvider, forKey: Key.aiConsentProvider)
        }
    }

    private static let aiProvider = "anthropic"
}
