import Testing
import Foundation
@testable import PayDay
import PayDayCore

/// The dashboard card's country → copy resolution, pinned to a fixed date so the
/// phase logic cannot drift with the calendar.
@Suite("Mandate card copy")
@MainActor
struct MandateCopyTests {
    private let today = CalendarDate(year: 2026, month: 9, day: 16)
    private let english = Locale(identifier: "en_US")

    @Test("Belgium: urgent, informs, and never sells what Pay Day doesn't do")
    func belgium() {
        for isPro in [false, true] {
            let card = MandateCopy.card(countryCode: "BE", isPro: isPro, today: today, locale: english)
            #expect(card?.tone == .urgent)
            #expect(card?.title == "E-invoicing in Belgium")
            #expect(card?.action == .informationOnly)
            #expect(card?.actionTitle == nil)
            #expect(card?.body.contains("Pay Day doesn't send over Peppol") == true)
        }
    }

    @Test("France: phasing in with a dated next step, and no call to action without an accredited platform")
    func france() {
        let card = MandateCopy.card(countryCode: "fr", isPro: false, today: today, locale: english)
        #expect(card?.tone == .active)
        #expect(card?.deadline?.contains("2027") == true)
        #expect(card?.action == .informationOnly)
    }

    @Test("Germany: a free user is offered ZUGFeRD and XRechnung, a Pro user is ready")
    func germany() {
        let free = MandateCopy.card(countryCode: "DE", isPro: false, today: today, locale: english)
        #expect(free?.actionTitle == "Unlock ZUGFeRD and XRechnung")
        if case .unlockPro(let reason)? = free?.action {
            #expect(reason.contains("XRechnung"))
        } else {
            Issue.record("expected a paywall action")
        }
        #expect(free?.deadline?.contains("2027") == true)
        #expect(MandateCopy.card(countryCode: "DE", isPro: true, today: today, locale: english)?.action == .openBusinessSettings)
    }

    @Test("A national clearance platform gets no call to action")
    func nationalPlatform() {
        let card = MandateCopy.card(countryCode: "PL", isPro: false, today: today, locale: english)
        #expect(card?.action == .informationOnly)
        #expect(card?.actionTitle == nil)
        #expect(card?.body.contains("KSeF") == true)
    }

    @Test("Outside the EU there is no card and no welcome line")
    func outsideUnion() {
        #expect(MandateCopy.card(countryCode: "US", isPro: false, today: today, locale: english) == nil)
        #expect(MandateCopy.welcomeLine(countryCode: "US", today: today, locale: english) == nil)
        #expect(MandateCopy.welcomeLine(countryCode: "", today: today, locale: english) == nil)
    }

    @Test("The welcome line speaks only where Pay Day meets the mandate by itself")
    func welcomeLine() {
        #expect(MandateCopy.welcomeLine(countryCode: "DE", today: today, locale: english)?.contains("next deadline January 1, 2027") == true)
        for code in ["BE", "NO", "NL", "IT", "FR"] {
            #expect(MandateCopy.welcomeLine(countryCode: code, today: today, locale: english) == nil, "\(code)")
        }
    }
}
