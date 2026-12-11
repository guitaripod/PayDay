import MidgarCommerce
import Testing
import UIKit
@testable import PayDay

@MainActor
struct ReviewPromptTests {
    @Test func aDocumentSentToSomeoneIsAGoodMoment() {
        #expect(ReviewPrompt.shareMoment(.mail) == .good(.completion))
        #expect(ReviewPrompt.shareMoment(.message) == .good(.completion))
        #expect(ReviewPrompt.shareMoment(.airDrop) == .good(.completion))
        #expect(ReviewPrompt.shareMoment(UIActivity.ActivityType("net.whatsapp.WhatsApp.ShareExtension")) == .good(.completion))
    }

    @Test func aDocumentOnlySavedPrintedOrCopiedAddsToTheMomentum() {
        #expect(ReviewPrompt.shareMoment(.print) == .minor(.keep))
        #expect(ReviewPrompt.shareMoment(.copyToPasteboard) == .minor(.keep))
        #expect(ReviewPrompt.shareMoment(.markupAsPDF) == .minor(.keep))
        #expect(ReviewPrompt.shareMoment(UIActivity.ActivityType("com.apple.DocumentManagerUICore.SaveToFiles")) == .minor(.keep))
        #expect(ReviewPrompt.shareMoment(nil) == .minor(.keep))
    }
}
