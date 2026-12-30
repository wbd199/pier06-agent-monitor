// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
// Quota/Vendors/AntigravitySummary.swift and VendorValues.swift, CLI fields only.
// Uses Pier 06's Foundation decoder and Limit instead of the upstream JSON and presentation layers.
import Foundation

enum AntigravitySummary {
    /// Adapted from AntigravitySummary.keep. Only carry known windows across successful, nonempty replies.
    static func keep(_ previous: [Limit], _ windows: [Limit], at now: Date) -> [Limit] {
        guard !windows.isEmpty else { return previous.map(\.empty) }
        var output = windows.map { window in
            var fresh = window
            fresh.observedAt = now
            fresh.carried = false
            return fresh
        }
        var after = 0
        for window in previous {
            if !windows.contains(where: { $0.id == window.id }) {
                guard let seen = window.observedAt, seen <= now, window.valid(at: now).used != nil else { continue }
                var kept = window
                kept.carried = true
                let last = output.lastIndex { $0.group == window.group }
                output.insert(kept, at: last.map { $0 + 1 } ?? after)
            }
            after = (output.lastIndex { $0.group == window.group } ?? -1) + 1
        }
        return output
    }

    private typealias Object = [String: Any]

    /// A group's model family from its display name.
    private static func groupName(_ display: String?) -> String? {
        let folded = (display ?? "").lowercased()
        if folded.contains("gemini"), folded.contains("argon") { return "Gemini Argon" }
        if folded.contains("gemini") { return "Gemini" }
        if folded.contains("claude") || folded.contains("gpt") || folded.contains("third") { return "Claude/GPT" }
        return display.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static let cliBucketNames = [
        "bucketId": "id", "displayName": "name", "remainingFraction": "remaining_fraction",
        "resetTime": "reset_time",
    ]

    /// Each camel-case member the object lacks, from its snake-case name.
    private static func camelCase(_ members: Object, _ names: [String: String]) -> Object {
        var out = members
        for (camel, snake) in names where out[camel] == nil {
            if let value = members[snake] { out[camel] = value }
        }
        return out
    }

    private static func idName(_ bucket: Object) -> String? {
        guard let id = (bucket["bucketId"] as? String)?.lowercased() else { return nil }
        if id.hasPrefix("gemini") { return "Gemini" }
        return id.hasPrefix("3p") ? "Claude/GPT" : nil
    }

    private static func period(_ bucket: Object) -> String? {
        let text = ["window", "bucketId", "displayName"].compactMap { bucket[$0] as? String }.joined(separator: " ")
            .lowercased().replacingOccurrences(of: "_", with: "-")
        if ["week", "7d"].contains(where: text.contains) { return "7d" }
        if ["5h", "5-hour", "five-hour", "five hour", "session"].contains(where: text.contains) { return "5h" }
        // A model name alone does not establish a daily quota. Keep explicit daily windows.
        if text.split(separator: " ").contains(where: { $0 == "daily" || $0 == "24h" }) { return "1d" }
        return nil
    }

    private static func strictNumber(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue.isFinite
        else { return nil }
        return number.doubleValue
    }

    private static func remaining(_ bucket: Object) -> Double? {
        if let value = strictNumber(bucket["remainingFraction"]) { return value }
        let oneOf = bucket["remainingFraction"] as? Object ?? bucket
        if oneOf["case"] as? String == "remainingFraction", let value = strictNumber(oneOf["value"]) {
            return value
        }
        let remaining = bucket["remaining"] as? Object
        return strictNumber(remaining?["remainingFraction"]) ?? strictNumber(remaining?["value"])
    }

    /// `fromisoformat` of the reference: an offset or `Z`, else UTC; a date alone is its midnight.
    private static func isoMs(_ text: String) -> Int64? {
        if let parsed = Timestamp.parse(text) { return parsed }
        let bytes = Array(text.utf8)
        if bytes.count == 10 { return Timestamp.parse(text + "T00:00:00Z") }
        guard bytes.count >= 16, bytes.count <= 40 else { return nil }
        let tail = bytes[min(19, bytes.count)...]
        let zoned = tail.contains {
            $0 == UInt8(ascii: "Z") || $0 == UInt8(ascii: "z") || $0 == UInt8(ascii: "+") || $0 == UInt8(ascii: "-")
        }
        if zoned { return nil }
        let seconds = bytes.count == 16 ? text + ":00" : text
        return Timestamp.parse(seconds + "Z")
    }

    private static func reset(_ value: Any?) -> Date? {
        let text = (value as? String)?.trimmingCharacters(in: .whitespaces)
        let number = strictNumber(value) ?? strictNumber((value as? Object)?["seconds"])
        let ms: Int64?
        if let epoch = number ?? text.flatMap({ Double($0) }) {
            let time = epoch > 1e11 ? epoch : epoch * 1000
            ms = Int64(exactly: time.rounded(.towardZero))
        } else {
            ms = text.flatMap(isoMs)
        }
        guard let ms, (0...253_402_300_799_999).contains(ms) else { return nil }
        return Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    /// QUOTAS 9.4. A malformed item must not discard the rest of the array.
    static func cliWindows(_ stdout: Data) -> [Limit] {
        guard let report = try? JSONSerialization.jsonObject(with: stdout) as? Object,
            report["status"] as? String == "SUCCESS",
            report["num_turns"] == nil || strictNumber(report["num_turns"]) == 0,
            let command = report["command"] as? Object, command["name"] as? String == "usage",
            let summary = command["data"] as? Object
        else { return [] }
        let root = summary["response"] as? Object ?? summary
        var windows: [Limit] = []
        var seen = Set<String>()
        func appendBuckets(_ object: Object, name: String?) {
            for case let raw as Object in object["buckets"] as? [Any] ?? [] {
                let bucket = camelCase(raw, cliBucketNames)
                guard bucket["disabled"] as? Bool != true, let period = period(bucket),
                    let group = name ?? idName(bucket),
                    let fraction = remaining(bucket), (0...1).contains(fraction)
                else { continue }
                let limit = Limit(
                    .antigravity, group: String(group.prefix(30)), period: period,
                    used: (1 - fraction) * 100, reset: reset(bucket["resetTime"]))
                if seen.insert(limit.id).inserted { windows.append(limit) }
            }
        }
        for case let group as Object in root["groups"] as? [Any] ?? [] {
            let display = (group["displayName"] ?? group["name"]) as? String
            appendBuckets(group, name: groupName(display?.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        appendBuckets(root, name: nil)
        return windows
    }
}
