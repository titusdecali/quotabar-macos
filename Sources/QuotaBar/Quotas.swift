import CoreFoundation
import Foundation

enum Provider: String, CaseIterable, Sendable {
    case codex, antigravity, claude, grok

    var title: String {
        switch self {
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .claude: "Claude"
        case .grok: "Grok"
        }
    }

    var symbol: String {
        switch self {
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .antigravity: "paperplane.fill"
        case .claude: "asterisk"
        case .grok: "circle.lefthalf.filled"
        }
    }

    var commandName: String {
        self == .antigravity ? "agy" : rawValue
    }

    var setup: String {
        switch self {
        case .codex: "Install ChatGPT or the Codex CLI, then sign in with ChatGPT."
        case .antigravity: "Install the Antigravity CLI with Homebrew, then run agy login."
        case .claude: "Open the Code tab in Claude Desktop or install a current Claude Code CLI."
        case .grok: "Install the Grok Build CLI, then run grok login."
        }
    }

    var setupURL: URL {
        switch self {
        case .codex: URL(string: "https://learn.chatgpt.com/docs/quickstart")!
        case .antigravity: URL(string: "https://antigravity.google/docs/getting-started/?tab=cli")!
        case .claude: URL(string: "https://code.claude.com/docs/en/quickstart")!
        case .grok: URL(string: "https://docs.grok.com/build/overview")!
        }
    }
}

enum Window: String, CaseIterable, Codable, Sendable {
    case fiveHour, weekly

    var label: String { self == .fiveHour ? "5-hour" : "Weekly" }
    var shortLabel: String { self == .fiveHour ? "5h" : "7d" }
}

struct Quota: Codable, Sendable {
    var window: Window
    var remaining: Double
    var resetsAt: Date? = nil
    var resetLabel: String? = nil

    var percentLabel: String {
        if remaining > 0 && remaining < 1 { return "<1%" }
        if remaining < 100 && remaining > 99 { return ">99%" }
        return "\(Int(remaining.rounded()))%"
    }
}

struct QuotaGroup: Codable, Sendable {
    var title: String?
    var quotas: [Quota]
}

struct Snapshot: Codable, Sendable {
    var groups: [QuotaGroup]
    var updatedAt = Date()

    var compact: [Quota] {
        Window.allCases.compactMap { window in
            if let overall = groups.first(where: { $0.title == nil })?.quotas.first(where: { $0.window == window }) {
                return overall
            }
            return groups.flatMap(\.quotas)
                .filter { $0.window == window }
                .min { $0.remaining < $1.remaining }
        }
    }
}

enum ReadError: LocalizedError {
    case missing(Provider)
    case login(Provider)
    case timeout(Provider)
    case unsupported(Provider)
    case failed(Provider)

    var errorDescription: String? {
        switch self {
        case .missing(let provider): "\(provider.commandName) was not found. \(provider.setup)"
        case .login(.codex): "Sign in with ChatGPT in Codex."
        case .login(.antigravity): "Run agy login in Terminal to connect Antigravity."
        case .login(.claude): "Run claude auth login in Terminal to connect Claude."
        case .login(.grok): "Run grok login in Terminal to connect Grok."
        case .timeout(let provider): "\(provider.title) took too long to respond."
        case .unsupported(let provider): "\(provider.title) did not return readable limits. Check your plan and CLI version."
        case .failed(let provider): "Couldn’t read usage from \(provider.title)."
        }
    }
}

enum QuotaReader {
    private struct CodexReply: Decodable {
        struct Limit: Decodable {
            var usedPercent: Double
            var windowDurationMins: Int?
            var resetsAt: Double?

            var quota: Quota? {
                let window: Window
                switch windowDurationMins {
                case 300: window = .fiveHour
                case 10_080: window = .weekly
                default: return nil
                }
                guard (0...100).contains(usedPercent) else { return nil }
                return Quota(window: window, remaining: 100 - usedPercent,
                             resetsAt: resetsAt.map(Date.init(timeIntervalSince1970:)))
            }
        }

        struct Result: Decodable {
            struct Limits: Decodable {
                var limitId: String?
                var limitName: String?
                var primary: Limit?
                var secondary: Limit?

                var quotas: [Quota] { [primary, secondary].compactMap { $0?.quota } }
            }
            var rateLimits: Limits
            var rateLimitsByLimitId: [String: Limits]?
        }

        var id: Int?
        var result: Result?
        var error: [String: Message]?

        struct Message: Decodable {
            var value: String?
            init(from decoder: Decoder) throws {
                value = try? decoder.singleValueContainer().decode(String.self)
            }
        }
    }

    static func codex(_ data: Data) throws -> Snapshot {
        let replies = String(decoding: data, as: UTF8.self).split(separator: "\n")
        let reply = replies.lazy.compactMap { try? JSONDecoder().decode(CodexReply.self, from: Data($0.utf8)) }
            .first { $0.id == 2 }
        if let error = reply?.error?["message"]?.value {
            throw failure(.codex, message: error)
        }
        guard let result = reply?.result else { throw ReadError.unsupported(.codex) }
        let overall = result.rateLimits
        let overallID = overall.limitId ?? "codex"
        let buckets = result.rateLimitsByLimitId ?? [:]
        let details: [QuotaGroup] = buckets.keys.sorted().compactMap { key in
            guard let bucket = buckets[key], key != overallID, bucket.limitId != overallID else { return nil }
            return QuotaGroup(title: bucket.limitName ?? key, quotas: bucket.quotas)
        }
        return snapshot([QuotaGroup(title: nil, quotas: overall.quotas)] + details)
    }

    private struct AntigravityReply: Decodable {
        struct Command: Decodable {
            struct Payload: Decodable {
                struct Group: Decodable {
                    struct Bucket: Decodable {
                        var window: String
                        var remainingFraction: Double?
                        var resetTime: String?

                        var quota: Quota? {
                            let window: Window
                            switch self.window {
                            case "5h": window = .fiveHour
                            case "weekly": window = .weekly
                            default: return nil
                            }
                            guard let remainingFraction, (0...1).contains(remainingFraction) else { return nil }
                            return Quota(window: window, remaining: remainingFraction * 100,
                                         resetsAt: resetTime.flatMap(QuotaReader.isoDate))
                        }
                    }
                    var name: String
                    var buckets: [Bucket]
                }
                var groups: [Group]
            }
            var data: Payload?
        }
        var status: String?
        var response: String?
        var command: Command?
    }

    static func antigravity(_ data: Data) throws -> Snapshot {
        guard let reply = try? snakeCaseDecoder().decode(AntigravityReply.self, from: data) else {
            throw ReadError.unsupported(.antigravity)
        }
        guard let payload = reply.command?.data else {
            if let response = reply.response, reply.status != "SUCCESS" {
                throw failure(.antigravity, message: response)
            }
            throw ReadError.unsupported(.antigravity)
        }
        return snapshot(payload.groups.map { QuotaGroup(title: $0.name, quotas: $0.buckets.compactMap(\.quota)) })
    }

    private struct ClaudeReply: Decodable {
        var isError: Bool
        var durationApiMs: Int
        var numTurns: Int
        var result: String?
        var localCommand: String?
    }

    static func claude(_ data: Data) throws -> Snapshot {
        guard let reply = try? snakeCaseDecoder().decode(ClaudeReply.self, from: data),
              let result = reply.result else { throw ReadError.unsupported(.claude) }
        if reply.isError { throw failure(.claude, message: result) }
        guard reply.localCommand == "usage", reply.numTurns == 0, reply.durationApiMs == 0 else {
            throw ReadError.unsupported(.claude)
        }

        let pattern = /^\s*(Current session|Current week(?: \(([^)]+)\))?)\s*:\s*(\d+(?:\.\d+)?)%\s+used\b(.*)$/
        var all: [Quota] = []
        var modelGroups: [QuotaGroup] = []
        for line in result.split(whereSeparator: \.isNewline) {
            guard let match = line.wholeMatch(of: pattern),
                  let used = Double(match.3), (0...100).contains(used) else { continue }
            let window: Window = match.1 == "Current session" ? .fiveHour : .weekly
            let resetLabel = match.4.range(of: "resets ", options: .caseInsensitive)
                .map { String(match.4[$0.upperBound...]).trimmingCharacters(in: .whitespaces) }
            let quota = Quota(window: window, remaining: 100 - used,
                              resetsAt: resetLabel.flatMap { Timing.claudeReset($0, from: .now) },
                              resetLabel: resetLabel)
            if let group = match.2, group.lowercased() != "all models" {
                modelGroups.append(QuotaGroup(title: String(group), quotas: [quota]))
            } else {
                all.append(quota)
            }
        }
        if all.isEmpty && modelGroups.isEmpty,
           result.localizedCaseInsensitiveContains("sign in") || result.localizedCaseInsensitiveContains("log in") {
            throw ReadError.login(.claude)
        }
        let groups = all.isEmpty ? modelGroups : [QuotaGroup(title: nil, quotas: all)] + modelGroups
        return snapshot(groups)
    }

    static func grok(_ data: Data) throws -> Snapshot {
        let message = String(decoding: data, as: UTF8.self)
        guard let reply = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let status = reply["status"] as? String else {
            let error = failure(.grok, message: message)
            if case .login = error { throw error }
            throw ReadError.unsupported(.grok)
        }
        if status == "modelEndpoint" { return snapshot([]) }
        guard status == "ok", reply["partialFailure"] == nil || reply["partialFailure"] is NSNull else {
            throw ReadError.failed(.grok)
        }
        guard reply["period"] as? String == "weekly" else { return snapshot([]) }
        guard let used = reply["usedPercent"] as? NSNumber,
              CFGetTypeID(used) != CFBooleanGetTypeID(),
              (0...100).contains(used.doubleValue) else { throw ReadError.unsupported(.grok) }
        let resetsAt = (reply["resetsAt"] as? String).flatMap(isoDate)
        let quota = Quota(window: .weekly, remaining: 100 - used.doubleValue, resetsAt: resetsAt)
        return snapshot([QuotaGroup(title: nil, quotas: [quota])])
    }

    private static func snapshot(_ groups: [QuotaGroup]) -> Snapshot {
        Snapshot(groups: groups.filter { !$0.quotas.isEmpty }.map { group in
            let ordered = Window.allCases.flatMap { window in group.quotas.filter { $0.window == window } }
            return QuotaGroup(title: group.title, quotas: ordered)
        })
    }

    private static func snakeCaseDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }

    private static func isoDate(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: value)
    }

    static func failure(_ provider: Provider, message: String) -> ReadError {
        let value = message.lowercased()
        let loginMarkers = ["log in", "login", "sign in", "signed in", "unauthenticated", "unauthorized", "401"]
        return loginMarkers.contains(where: value.contains) ? .login(provider) : .failed(provider)
    }
}
