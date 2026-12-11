import MidgarCommerce
import MidgarCommerceUI
import UIKit

/// Asks for a rating at the end of a good moment, through the shared Midgar review framework (`docs/review-moments.md` in
/// the monorepo).
///
/// Pay Day's peak is an invoice delivered over Peppol, once the Delivered note is closed. An invoice or a payment reminder
/// sent to someone through the share sheet (mail, a message, AirDrop or another app) is a good moment; one only saved,
/// printed or copied adds to the momentum. When the Pro offer follows a share, the offer speaks for that ending and
/// nothing is reported.
@MainActor
enum ReviewPrompt {
    nonisolated static let policy: MidgarReviewPolicy = {
        let storage = MidgarReviewFileStorage(appID: PayDayMidgar.appID)
        LegacyReviewState.migrate(from: .standard, into: storage)
        return MidgarReviewPolicy(storage: storage)
    }()

    private static let prompter = MidgarReviewPrompter(policy: policy)

    /// The share sheet's ways out that keep the document on this side instead of sending it to anyone.
    private static let keepsOnly: Set<UIActivity.ActivityType> = [
        .print, .copyToPasteboard, .saveToCameraRoll, .markupAsPDF, .addToReadingList, .openInIBooks, .assignToContact,
        UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles"),
    ]

    /// Counts this launch and every return to the app as visits. Call it once at launch.
    static func start() {
        prompter.start()
    }

    /// Reports a purchase that failed, which holds the prompt back for a week.
    nonisolated static func notePurchaseFailure() {
        policy.notePurchaseFailure()
    }

    /// Reports a moment as its episode ends, from the screen it ended on.
    static func note(_ moment: MidgarReviewMoment, from anchor: UIViewController?) {
        prompter.note(moment, from: anchor)
    }

    /// What a completed share of an invoice or a reminder leaves for the prompt.
    static func shareMoment(_ activity: UIActivity.ActivityType?) -> MidgarReviewMoment {
        guard let activity, !keepsOnly.contains(activity) else { return .minor(.keep) }
        return .good(.completion)
    }
}
