import UIKit

extension SettingsViewController {
    func shareApp() {
        let pitch = SellerCountry.ofDevice.isEuropean
            ? String(localized: "Pay Day: free invoices, and German e-invoices (ZUGFeRD, XRechnung) on iPhone and iPad.", comment: "Text shared alongside the App Store link")
            : String(localized: "Pay Day: estimates, invoices and receipts as a PDF, made on iPhone and iPad.", comment: "Text shared alongside the App Store link, outside Europe")
        let sheet = UIActivityViewController(activityItems: [pitch, Self.appStoreURL], applicationActivities: nil)
        anchor(sheet, toRow: "share")
        present(sheet, animated: true)
    }

    /// Points a menu or a share sheet at the row that opened it, which the iPad shows as a bubble beside it.
    private func anchor(_ controller: UIViewController, toRow id: String) {
        guard let popover = controller.popoverPresentationController else { return }
        let source = list.sourceView(forRow: id) ?? view!
        popover.sourceView = source
        popover.sourceRect = source.bounds
    }

    /// Deletes the server-side account and every on-device record before re-rooting into first-run. The row has
    /// already confirmed. On failure nothing on the device is erased and the row reports the error, so the person can
    /// retry.
    func deleteAccount() async throws {
        try await AccountService.deleteAccount()
        resetAfterDeletion()
    }

    private func resetAfterDeletion() {
        AppSettings.hasOnboarded = false
        let credits = CreditsModel.shared
        credits.forget()
        Task { await credits.refresh() }
        guard let window = view.window else { return }
        let onboarding = OnboardingViewController.makeFirstRun()
        UIView.transition(with: window, duration: 0.3, options: .transitionCrossDissolve) {
            window.rootViewController = onboarding
        }
    }

    func presentAppearance() {
        let alert = UIAlertController(title: String(localized: "Appearance"), message: nil, preferredStyle: .actionSheet)
        for (title, mode) in [
            (String(localized: "System"), AppearanceMode.system),
            (String(localized: "Light"), .light),
            (String(localized: "Dark"), .dark),
        ] {
            alert.addAction(UIAlertAction(title: title, style: .default) { _ in
                AppSettings.appearance = mode
                self.view.window?.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: mode.rawValue) ?? .unspecified
            })
        }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        anchor(alert, toRow: "appearance")
        present(alert, animated: true)
    }

    /// Lets the user review the AI-drafting disclosure and grant or withdraw consent at any time, satisfying the
    /// "obtain permission" requirement with a persistent, reversible control.
    func presentAIConsent() {
        let granted = AppSettings.aiConsentGranted
        let consent = AIConsentViewController(showsDecline: !granted) { [weak self] decision in
            AppSettings.aiConsentGranted = decision
            self?.refreshList()
        }
        present(UINavigationController(rootViewController: consent), animated: true)
    }
}
