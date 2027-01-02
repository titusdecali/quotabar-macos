import Foundation
import Testing
@testable import QuotaBar

@Test func codexWeeklyInPrimaryOmitsFiveHour() throws {
    let data = Data("""
    {"id":1,"result":{}}
    {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":31,"windowDurationMins":10080},"secondary":null}}}
    """.utf8)
    let compact = try QuotaReader.codex(data).compact
    #expect(compact.map(\.window) == [.weekly])
    #expect(compact.first?.remaining == 69)
}

@Test func codexUsesReportedWindowDuration() throws {
    let data = Data("""
    {"id":2,"result":{"rateLimits":{"primary":{"usedPercent":100,"windowDurationMins":300},"secondary":{"usedPercent":12,"windowDurationMins":15}}}}
    """.utf8)
    let compact = try QuotaReader.codex(data).compact
    #expect(compact.map(\.window) == [.fiveHour])
    #expect(compact.first?.percentLabel == "0%")
}

@Test func antigravityUsesLowestRemainingPerWindowAcrossGroups() throws {
    let data = Data("""
    {"status":"SUCCESS","command":{"data":{"groups":[
        {"name":"Gemini","buckets":[
            {"window":"weekly","remaining_fraction":0.8},
            {"window":"5h","remaining_fraction":0.125,"reset_time":"2030-07-20T14:00:00Z"}]},
        {"name":"Claude and GPT","buckets":[{"window":"weekly","remaining_fraction":0.333}]}
    ]}}}
    """.utf8)
    let snapshot = try QuotaReader.antigravity(data)
    #expect(snapshot.groups.count == 2)
    #expect(snapshot.groups.last?.quotas.count == 1)
    #expect(snapshot.compact.map(\.percentLabel) == ["13%", "33%"])
    #expect(snapshot.compact.first?.resetsAt != nil)
}

@Test func claudeWithNoSessionLimitPrefersOverallWeeklyQuota() throws {
    let data = Data(#"{"is_error":false,"num_turns":0,"duration_api_ms":0,"local_command":"usage","result":"Current week (all models): 37% used · resets Jul 20 at 2pm (UTC)\nCurrent week (Opus): 81% used\n  Top models: 5% used"}"#.utf8)
    let snapshot = try QuotaReader.claude(data)
    #expect(snapshot.compact.map(\.window) == [.weekly])
    #expect(snapshot.compact.first?.percentLabel == "63%")
    #expect(snapshot.compact.first?.resetLabel == "Jul 20 at 2pm (UTC)")
    #expect(snapshot.groups.last?.title == "Opus")
}

@Test func claudeRejectsAnOrdinaryModelResult() {
    let data = Data(#"{"is_error":false,"num_turns":1,"duration_api_ms":100,"result":"Current session: 44% used"}"#.utf8)
    #expect(throws: ReadError.self) { try QuotaReader.claude(data) }
}

@Test func grokReportsWeeklyRemainingAndReset() throws {
    let data = Data(#"{"status":"ok","period":"weekly","usedPercent":31.25,"resetsAt":"2030-07-20T14:00:00.250Z","partialFailure":null}"#.utf8)
    let limits = try QuotaReader.grok(data).compact
    #expect(limits.map(\.window) == [.weekly])
    #expect(limits.first?.remaining == 68.75)
    #expect(limits.first?.resetsAt != nil)
}

@Test func grokOmitsMonthlyAndDistinguishesExhaustedWeekly() throws {
    let monthly = Data(#"{"status":"ok","period":"monthly","usedPercent":31}"#.utf8)
    let weekly = Data(#"{"status":"ok","period":"weekly","usedPercent":100}"#.utf8)
    #expect(try QuotaReader.grok(monthly).compact.isEmpty)
    #expect(try QuotaReader.grok(weekly).compact.first?.percentLabel == "0%")
}

@Test func grokRejectsPartialResultsAndReportsSignIn() {
    let partial = Data(#"{"status":"ok","period":"weekly","usedPercent":31,"partialFailure":"unavailable"}"#.utf8)
    #expect(throws: ReadError.self) { try QuotaReader.grok(partial) }

    let signIn = Data("Run grok login to authenticate.".utf8)
    do {
        _ = try QuotaReader.grok(signIn)
        Issue.record("A signed-out CLI should ask for sign-in")
    } catch ReadError.login(.grok) {
    } catch {
        Issue.record(error)
    }
}

@MainActor
@Test func disablingAllServicesPersistsAcrossLaunches() throws {
    let domain = "QuotaBarTests.\(UUID().uuidString)"
    let preferences = try #require(UserDefaults(suiteName: domain))
    defer { preferences.removePersistentDomain(forName: domain) }

    let store = UsageStore(defaults: preferences)
    #expect(store.enabled == Set(Provider.allCases))
    for provider in Provider.allCases { store.setEnabled(false, for: provider) }
    #expect(UsageStore(defaults: preferences).enabled.isEmpty)
}

@Test func codexShowsReportedModelBucketWithSharedQuota() throws {
    let data = Data("""
    {"id":2,"result":{
        "rateLimits":{"limitId":"codex","primary":{"usedPercent":32,"windowDurationMins":10080}},
        "rateLimitsByLimitId":{
            "codex":{"limitId":"codex","primary":{"usedPercent":32,"windowDurationMins":10080}},
            "astra":{"limitId":"astra","limitName":"Astra","primary":{"usedPercent":60,"windowDurationMins":10080}},
            "burst":{"limitId":"burst","primary":{"usedPercent":15,"windowDurationMins":15}}
        }
    }}
    """.replacingOccurrences(of: "\n", with: "").utf8)
    let snapshot = try QuotaReader.codex(data)
    #expect(snapshot.groups.count == 2)
    #expect(snapshot.groups.last?.title == "Astra")
    #expect(snapshot.groups.last?.quotas.first?.remaining == 40)
    #expect(snapshot.compact.first?.remaining == 68)
}
