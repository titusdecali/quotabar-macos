import Foundation
import Testing
@testable import QuotaBar

@Test func resetCountdown() {
    let now = Date.now
    for (seconds, label) in [(180000, "Resets in 2d 2h"), (3900, "Resets in 1h 5m"),
                             (120, "Resets in 2m"), (15, "Resets in <1m"), (0, "Reset due")] {
        #expect(Timing.countdown(to: now.addingTimeInterval(Double(seconds)), from: now) == label)
    }
}

@Test func monthlyDates() throws {
    let zone = TimeZone.gmt
    let now = try Date("2028-02-10T18:00:00Z", strategy: .iso8601)
    #expect(Timing.renewal(day: 0, from: now, zone: zone) == nil)
    for (day, date) in [(31, "2028-02-29"), (10, "2028-02-10"), (4, "2028-03-04")] {
        #expect(Timing.renewal(day: day, from: now, zone: zone)?.ISO8601Format() == date + "T00:00:00Z")
    }
}

@Test func claudeYearAndZone() throws {
    let now = try Date("2028-12-31T22:00:00Z", strategy: .iso8601)
    #expect(Timing.claudeReset("Jan 2 at 2pm (UTC)", from: now)?.ISO8601Format() == "2029-01-02T14:00:00Z")
    #expect(Timing.claudeReset("Jan 2 at 2:35pm (Asia/Seoul)", from: now)?.ISO8601Format() == "2029-01-02T05:35:00Z")
    #expect(Timing.claudeReset("1am (UTC)", from: now)?.ISO8601Format() == "2029-01-01T01:00:00Z")
    #expect(Timing.claudeReset("unknown", from: now) == nil)
}

@MainActor @Test func renewalPreferences() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = UsageStore(defaults: defaults)
    store.setRenewalDay(24, for: .codex)
    #expect(UsageStore(defaults: defaults).renewalDays[.codex] == 24)
    #expect(store.renewalDays[.claude] == 0)
    store.setRenewalDay(0, for: .codex)
    #expect(UsageStore(defaults: defaults).renewalDays[.codex] == 0)
}
