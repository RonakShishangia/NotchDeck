import Foundation
import Testing

@testable import NotchDeck

@Suite("Meeting links")
struct MeetingLinkTests {
    private func isMeeting(_ string: String) -> Bool { URL(string: string).map(MeetingLink.isMeeting) ?? false }

    @Test(arguments: [
        "https://zoom.us/j/123456789?pwd=abc", "https://acme.zoom.us/j/123456789", "https://meet.google.com/abc-defg-hij",
        "https://teams.microsoft.com/l/meetup-join/19%3ameeting", "https://teams.live.com/meet/9312", "https://acme.webex.com/meet/sam",
        "https://acme.webex.com/acme/j.php?MTID=m1", "https://zoom.us/my/sam.lee",
        "https://teams.microsoft.com/l/meetup-join/19%3am_x%40thread.v2/0?context=%7b%7d",
        "https://facetime.apple.com/join#v=1&p=x", "https://whereby.com/acme",
    ])
    func knownServicesAreRecognised(link: String) {
        #expect(isMeeting(link))
    }

    @Test(arguments: [
        "http://zoom.us/j/123", "https://zoom.us.evil.com/j/123", "https://evilzoom.us/j/123", "https://zoom.us@evil.com/j/123",
        "https://zoom.us/u/abc", "https://meet.google.com/tel/123", "https://teams.microsoft.com/meetingOptions/?x=1",
        "https://user@zoom.us/j/123", "https://zoom.us:8443/j/123", "https://example.com/zoom.us/j/1", "file:///j/1",
        "https://zoom.us/j/../signin", "https://zoom.us/j/%2e%2e/signin",
        "https://zoom.us/j/1%2f..%2fsignin", "https://meet.google.com/lookup/../tel/1", "https://acme.webex.com/x/y/meet/../z",
    ])
    func everythingElseIsNot(link: String) {
        #expect(!isMeeting(link))
    }

    @Test func theLinkIsFoundInNotesPastOtherLinks() {
        let notes = """
            Agenda: https://docs.example.com/agenda
            Join: https://us02web.zoom.us/j/8812?pwd=x1
            Find your number: https://us02web.zoom.us/u/kb
            """
        #expect(MeetingLink.find(url: nil, location: "Room 4", notes: notes)?.absoluteString == "https://us02web.zoom.us/j/8812?pwd=x1")
        #expect(MeetingLink.find(url: URL(string: "https://example.com"), location: nil, notes: nil) == nil)
    }
}

@Suite("Meeting plan")
struct MeetingPlanTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func event(_ id: String, inMinutes minutes: Double, lasting: Double = 30, meeting: Bool = true) -> UpcomingEvent {
        let start = now + minutes * 60
        return UpcomingEvent(id: id, title: id, start: start, end: start + lasting * 60, link: nil, isMeeting: meeting)
    }

    @Test func anEmptyCalendarShowsNothing() {
        let plan = MeetingPlan(events: [], now: now)
        #expect(plan.next == nil && plan.countdown == nil && plan.nextChange == nil)
    }

    @Test func aLaterMeetingWaitsForItsHeadsUp() {
        let plan = MeetingPlan(events: [event("b", inMinutes: 90), event("a", inMinutes: 30)], now: now)
        #expect(plan.next?.id == "a")
        #expect(plan.countdown == nil)
        #expect(plan.nextChange == now + 25 * 60)
    }

    @Test func theCountdownRunsFromFiveMinutesUntilTheStart() {
        #expect(MeetingPlan(events: [event("a", inMinutes: 5)], now: now).countdown?.id == "a")
        #expect(MeetingPlan(events: [event("a", inMinutes: 0.1)], now: now).countdown?.id == "a")
        let started = MeetingPlan(events: [event("a", inMinutes: 0)], now: now)
        #expect(started.countdown == nil)
        #expect(started.next?.id == "a", "Join stays for people who are late")
        #expect(started.nextChange == now + 10 * 60)
        #expect(MeetingPlan(events: [event("a", inMinutes: -10)], now: now).next == nil)
    }

    @Test func timeForYourselfHasNoCountdown() {
        let plan = MeetingPlan(events: [event("focus", inMinutes: 3, meeting: false)], now: now)
        #expect(plan.countdown == nil)
        #expect(plan.next?.id == "focus")
    }

    @Test func theMeetingAboutToStartWinsOverTheOneThatHas() {
        let plan = MeetingPlan(events: [event("now", inMinutes: -4), event("next", inMinutes: 4)], now: now)
        #expect(plan.next?.id == "next")
    }

    @Test func timingReadsNaturally() {
        #expect(event("a", inMinutes: -2).timing(now: now) == "Now")
        #expect(event("a", inMinutes: 4.5).timing(now: now) == "In 5 min")
        #expect(!event("a", inMinutes: 90).timing(now: now).hasPrefix("In"))
    }

    @Test func aMeetingWinsTheClosedNotch() {
        #expect(LiveActivity.resolve(playback: nil, timerRunning: true, meetingSoon: true, enabled: true, fullScreenApps: []) == .meeting)
        #expect(LiveActivity.resolve(playback: nil, timerRunning: true, meetingSoon: true, enabled: false, fullScreenApps: []) == .none)
    }
}
