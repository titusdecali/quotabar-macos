import Foundation

enum Timing {
    static func countdown(to date: Date, from now: Date) -> String {
        let seconds = date.timeIntervalSince(now)
        guard seconds > 0 else { return "Reset due" }
        guard seconds >= 60 else { return "Resets in <1m" }
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        if hours >= 24 { return "Resets in \(hours / 24)d \(hours % 24)h" }
        if hours > 0 { return "Resets in \(hours)h \(minutes % 60)m" }
        return "Resets in \(minutes)m"
    }

    static func renewal(day: Int, from now: Date, zone: TimeZone = .current) -> Date? {
        guard (1...31).contains(day) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        guard let start = calendar.dateInterval(of: .month, for: now)?.start else { return nil }
        for offset in 0...1 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: start),
                  let days = calendar.range(of: .day, in: .month, for: month),
                  let date = calendar.date(byAdding: .day, value: min(day, days.count) - 1, to: month),
                  date >= calendar.startOfDay(for: now) else { continue }
            return date
        }
        return nil
    }

    // Resolve Claude's yearless dates once, when the response arrives.
    static func claudeReset(_ label: String, from now: Date) -> Date? {
        let parts = label.components(separatedBy: " (")
        var calendar = Calendar(identifier: .gregorian)
        if parts.count > 1 {
            let name = String(parts[1].prefix { $0 != ")" })
            guard let zone = TimeZone(identifier: name) ?? TimeZone(abbreviation: name) else { return nil }
            calendar.timeZone = zone
        }
        let value = parts[0].replacingOccurrences(of: " at ", with: " ")
            .replacing(/\s+(?=[aApP][mM])/, with: "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        let year = calendar.component(.year, from: now)
        for format in ["MMM d h:mma", "MMM d ha", "MMM d HH:mm", "h:mma", "ha", "HH:mm"] {
            formatter.dateFormat = "yyyy " + format
            for candidate in year...(year + 1) {
                guard let date = formatter.date(from: "\(candidate) " + value) else { continue }
                if !format.hasPrefix("MMM") {
                    return calendar.nextDate(after: now, matching: calendar.dateComponents([.hour, .minute], from: date), matchingPolicy: .nextTime)
                }
                if date >= now.addingTimeInterval(-60), date.timeIntervalSince(now) < 8 * 86400 { return date }
            }
        }
        return nil
    }
}
