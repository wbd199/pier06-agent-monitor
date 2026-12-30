// From zoefix/agent-speed v1.13.2 (MIT). See ThirdParty/AgentSpeed.
import Foundation

/// `payload.rate_limits` of a Codex `token_count` line (QUOTAS 3), as far as the quota needs it.
struct CodexRateLimits: Equatable, Sendable {
    struct Slot: Equatable, Sendable {
        var usedPercent: Double?
        var windowMinutes: Double?
        var resetsAt: Double?
        var resetsInSeconds: Double?
    }

    /// `limit_id` is `"codex"`, null or absent; other buckets (`"premium"`) are not the account's limits.
    var isCodexBucket = true
    var primary: Slot?
    var secondary: Slot?
    /// `plan_type` as written (QUOTAS 10.2); newer builds write null.
    var planType: String?


}

extension CodexRateLimits {
    /// Scans the `rate_limits` value; nil when it is not an object.
    static func scan(_ scanner: inout JSONScanner) throws(JSONScanError) -> CodexRateLimits? {
        guard try scanner.beginObjectIfPresent() else { return nil }
        var limits = CodexRateLimits()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "limit_id") {
                if try scanner.readNull() {
                    limits.isCodexBucket = true
                } else {
                    limits.isCodexBucket = try scanner.readString() == "codex"
                }
            } else if scanner.key(key, is: "primary") {
                limits.primary = try scanSlot(&scanner)
            } else if scanner.key(key, is: "secondary") {
                limits.secondary = try scanSlot(&scanner)
            } else if scanner.key(key, is: "plan_type") {
                limits.planType = try scanner.readString()
            } else {
                try scanner.skipValue()
            }
        }
        return limits
    }

    private static func scanSlot(_ scanner: inout JSONScanner) throws(JSONScanError) -> Slot? {
        guard try scanner.beginObjectIfPresent() else { return nil }
        var slot = Slot()
        while let key = try scanner.nextMember() {
            if scanner.key(key, is: "used_percent") {
                slot.usedPercent = try scanner.readDouble()
            } else if scanner.key(key, is: "window_minutes") {
                slot.windowMinutes = try scanner.readDouble()
            } else if scanner.key(key, is: "resets_at") {
                slot.resetsAt = try scanner.readDouble()
            } else if scanner.key(key, is: "resets_in_seconds") {
                slot.resetsInSeconds = try scanner.readDouble()
            } else {
                try scanner.skipValue()
            }
        }
        return slot
    }
}
