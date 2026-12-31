import AppKit
import Pier06Core

func printStatus(_ snapshot: Snapshot) {
    for source in Source.allCases where snapshot.metrics.platforms.contains(source.platform) {
        if source == .ide, snapshot.feeds[source] == .missing { continue }
        let records = snapshot.agents.filter { $0.source == source }
        let counts = Dictionary(grouping: records, by: \.phase).map { "\($0.key.localizedTitle) \($0.value.count)" }
            .sorted()
        print(
            source.localizedName, snapshot.feeds[source]?.localizedTitle ?? "—", counts.joined(separator: " · "),
            L("status.children", String(records.filter(\.isChild).count)))
    }
}

let args = CommandLine.arguments
if args.contains("--status") {
    Localization.select(AppLanguage.read(UserDefaults.standard))
    let plan = ConnectionPlan.load(UserDefaults.standard)
    let reader = Reader(keepRecent: true, plan: plan)
    var snapshot = autoreleasepool { reader.snapshot() }
    for _ in 0..<200 where !snapshot.metrics.pending.isEmpty { snapshot = autoreleasepool { reader.snapshot() } }
    printStatus(snapshot)
    for source in snapshot.metrics.platforms {
        let available = snapshot.metrics.today[source] != nil && !snapshot.metrics.pending.contains(source)
        print(
            source.localizedName, L("status.output"), available ? L("status.read") : L("status.none"),
            snapshot.metrics.incomplete.contains(source) ? L("status.missing") : "")
    }
    if snapshot.metrics.platforms.contains(.codex) { print(L("status.windows"), snapshot.metrics.codexLimits.filter { $0.used != nil }.count) }
    exit(0)
}

if args.count >= 3 && (args[1] == "--preview" || args[1] == "--icon") {
    _ = NSApplication.shared
    if args[1] == "--icon" {
        try renderIcon(args[2], size: args.count >= 4 ? min(1024, max(16, Int(args[3]) ?? 1024)) : 1024)
    } else {
        let width = args.count >= 4 ? Int(args[3]) ?? 624 : 624
        let tick = args.count >= 5 ? Int(args[4]) ?? 0 : 0
        try renderPreview(
            args[2], width: width == Int(PicturePlacement.size.width) ? width : min(3072, max(width, 300)),
            tick: max(tick, 0),
            scenario: args.count >= 6 ? args[5] : "default",
            scale: args.count >= 7 ? min(3, max(1, Int(args[6]) ?? 1)) : 1)
    }
    exit(0)
}

do {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let check = args.contains("--check-window")
    let plan = check ? ConnectionPlan() : ConnectionPlan.load(UserDefaults.standard)
    let delegate = Desktop(plan: plan, verify: check)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
