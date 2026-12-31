import AppKit
import Pier06Core

enum StudioBrand {
    static let bundleIdentifier = "local.pier06.studio"
    static let name = "Pier 06"
    static var signName: String { L("sign.name") }
    static var title: String {
        Localization.current.isChinese ? name + " · " + signName : name
    }

    @MainActor static let menuIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { box in
            drawAnchor(x: box.midX, y: box.midY, metal: 0, eye: nil)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = title
        return image
    }()
}

enum MenuReadout: Hashable {
    case tasks
    case speed(Platform?)

    static func choices(_ plan: ConnectionPlan) -> [Self] {
        [.tasks, .speed(nil)] + plan.platforms.map { .speed($0) }
    }

    var title: String {
        switch self {
        case .tasks: return L("reading.tasks")
        case .speed(let platform): return L("reading.speed") + " · " + (platform?.localizedName ?? L("reading.all"))
        }
    }

    var key: String {
        switch self {
        case .tasks: return "tasks"
        case .speed(let platform): return platform?.rawValue ?? "total"
        }
    }
}

enum Target: Equatable {
    case background
    case clock, resetCard, resetPin
    case actor(String)
    case seat(Int)
    case members(MemberFilter)
    case monitor, monitorCard, monitorPin, previousPage, nextPage, today

    var onMonitor: Bool {
        switch self {
        case .monitor, .monitorCard, .monitorPin, .previousPage, .nextPage, .today: return true
        default: return false
        }
    }
    var onClock: Bool { self == .clock || self == .resetCard || self == .resetPin }
}

enum CharacterStyle: String, CaseIterable {
    case girls, cats

    static func read(_ prefs: PreferenceStore) -> Self {
        Self(rawValue: prefs.string(forKey: "characterStyle") ?? "") ?? .girls
    }
}

struct DisplayOptions: Equatable {
    var employeeMode = EmployeeMode.session
    var characterStyle = CharacterStyle.girls
    var mode = QuotaMode.smart
    var custom: Set<String> = []
    var showTotal = true
    var showSources = true
    var showToday = true
    var showAverage = true
    var monitorPinned = false
    var resetPinned = false
    var concealed = false
    var reduced = false
    init() {}
    init(_ defaults: PreferenceStore) {
        employeeMode = EmployeeMode.read(defaults)
        characterStyle = CharacterStyle.read(defaults)
        mode = QuotaMode(rawValue: defaults.string(forKey: "quotaMode") ?? "") ?? .smart
        custom = Set(defaults.stringArray(forKey: "quotas") ?? [])
        showTotal = defaults.bool(forKey: "showTotal")
        showSources = defaults.bool(forKey: "showSources")
        showToday = defaults.bool(forKey: "showToday")
        showAverage = defaults.bool(forKey: "showAverage")
        monitorPinned = defaults.bool(forKey: "monitorPinned")
        resetPinned = defaults.bool(forKey: "resetPinned")
        concealed = defaults.bool(forKey: "hiddenNames")
        reduced = defaults.bool(forKey: "still") || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

extension EmployeeMode {
    var title: String { L("group." + rawValue) }
    static func read(_ prefs: PreferenceStore) -> Self {
        Self(rawValue: prefs.string(forKey: "employeeMode") ?? "") ?? .session
    }
    var seatsKey: String { self == .session ? "deskPositions" : "deskPositions." + rawValue }
    var hint: String {
        switch self {
        case .session: return L("group.sessionHint")
        case .project: return L("group.projectHint")
        case .client: return L("group.clientHint")
        }
    }
}

extension EmployeeGroup {
    func label(concealed: Bool, mode: EmployeeMode) -> String {
        if mode == .client { return employee.source.platform.localizedName }
        if !concealed, employee.id.hasPrefix("unassigned/") { return L("group.unassigned") }
        return Display.shortProject(employee, concealed: concealed)
    }
    func rate(in snapshot: Snapshot, mode: EmployeeMode) -> Rate? {
        if mode == .client { return snapshot.shownRate(employee.source.platform) }
        let rates = sessions.compactMap { snapshot.metrics.members[$0.id] }
        if rates.isEmpty && !sessions.contains(where: { snapshot.shownRate($0.source.platform) != nil }) {
            return nil
        }
        return rates.reduce(Rate(), +)
    }
}

enum Display {
    static func summary(_ snapshot: Snapshot, includeZeroErrors: Bool = true) -> String {
        let errors = snapshot.count(.failure)
        var values = [L("count.running", String(snapshot.running)), L("count.waiting", String(snapshot.waiting))]
        if errors > 0 || includeZeroErrors { values.append(L("count.errors", String(errors))) }
        return values.joined(separator: " · ")
    }

    static func speed(_ rate: Rate?) -> String {
        guard let rate, rate.value.isFinite, rate.value >= 0 else { return "--" }
        return rate.value < 10_000 ? String(Int(rate.value.rounded())) : compact(Int(min(1e15, rate.value)))
    }
    static func number(_ output: Int?) -> String {
        guard let output else { return "--" }
        return output.formatted(.number.locale(Localization.current.locale))
    }
    static func compact(_ output: Int?) -> String {
        guard let output else { return "--" }
        for (base, letter) in [(1_000_000_000, "B"), (1_000_000, "M"), (1000, "k")] where output >= base {
            let value = Double(output) / Double(base)
            return value.formatted(.number.locale(Localization.current.locale)
                .grouping(.never).precision(.fractionLength(0...(value >= 100 ? 0 : 1)))) + letter
        }
        return String(output)
    }
    static func duration(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--" }
        let s = Int(min(seconds, 1e10))
        if s >= 86400 { return String(s / 86400) + L("time.day") + " " + String(s / 3600 % 24) + L("time.hour") }
        if s >= 3600 { return String(format: "%d%@ %02d%@", s / 3600, L("time.hour"), s / 60 % 60, L("time.minute")) }
        if s >= 60 { return String(format: "%d%@ %02d%@", s / 60, L("time.minute"), s % 60, L("time.second")) }
        return String(s) + L("time.second")
    }
    static func percent(_ percent: Double?) -> String {
        guard let value = percent else { return "--" }
        if value > 0 && value < 1 { return "<1%" }
        if value < 100 && value > 99 { return ">99%" }
        return "\(Int(value.rounded()))%"
    }
    static func reset(_ date: Date?, now: Date) -> String {
        guard let date, date > now else { return "--" }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: date)).day
        let d = cal.dateComponents([.month, .day, .hour, .minute], from: date)
        let label: String
        switch days {
        case 0: label = L("time.today")
        case 1: label = L("time.tomorrow")
        default: label = date.formatted(.dateTime.locale(Localization.current.locale).month(.defaultDigits).day())
        }
        return label + String(format: " %02d:%02d", d.hour ?? 0, d.minute ?? 0)
    }
    static func shortProject(_ agent: Agent, concealed: Bool) -> String {
        if concealed || agent.project.isEmpty { return String(agent.shortID.suffix(4)) }
        return agent.project
    }
}

extension Dictionary where Key == Source, Value == Feed {
    /// Antigravity has three entrances. A working one takes precedence on both surfaces.
    func status(for platform: Platform) -> Feed? {
        let states = compactMap { $0.key.platform == platform ? $0.value : nil }
        return [.ready, .direct, .incompatible, .unavailable, .missing].first(where: states.contains)
    }
}

extension Snapshot {
    func readable(_ platform: Platform) -> Bool {
        feeds.contains { $0.key.platform == platform && $0.value.readable }
    }
    func shownRate(_ platform: Platform? = nil) -> Rate? {
        if let platform {
            if let rate = metrics.speeds[platform] { return rate }
            if !readable(platform) || metrics.pending.contains(platform) || metrics.incomplete.contains(platform) {
                return nil
            }
            return Rate()
        }
        let valid = metrics.platforms.compactMap { shownRate($0) }
        return valid.isEmpty ? nil : valid.reduce(Rate(), +)
    }
    /// Idle readable clients have zero totals. Don't use those zeros to fill in absent details.
    func shownUsage(_ platform: Platform? = nil) -> DailyUsage? {
        let selection = platform.map { [$0] } ?? metrics.platforms
        guard metrics.pending.isDisjoint(with: selection) else { return nil }
        let rows = selection.compactMap { metrics.daily[$0] }
        if !rows.isEmpty { return rows.reduce(DailyUsage(), +) }
        return selection.contains { readable($0) && !metrics.incomplete.contains($0) }
            ? DailyUsage(TokenUsage(input: 0, output: 0)) : nil
    }

    func shownOutput(_ platform: Platform? = nil) -> Int? {
        shownUsage(platform)?.output.value
    }
}

struct Dashboard {
    var miniature: Bool { room.width == PicturePlacement.size.width }
    let room: CGRect
    let size: CGSize
    let dock: CGRect
    let status: [(MemberFilter, CGRect)]
    let statusScale: CGFloat
    var scale: CGFloat { room.width / Stage.bounds.width }
    var wall: CGRect { convert(Stage.wall) }
    var tagSize: CGFloat { min(14, scale * 25.6) }
    func tagBox(_ seat: Int) -> CGRect { convert(Stage.aprons[seat]) }
    var labels: [CGPoint] {
        Stage.aprons.map { let face = convert($0); return CGPoint(x: face.midX, y: face.midY) }
    }
    func convert(_ rect: CGRect) -> CGRect {
        CGRect(
            room.minX + rect.minX * scale, room.minY + rect.minY * scale, rect.width * scale, rect.height * scale)
    }
    func location(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - room.minX) / scale, y: (point.y - room.minY) / scale)
    }

    init(width requested: CGFloat, maxSize: CGSize, failure: Bool) {
        let width = floor(min(requested, maxSize.width, maxSize.height * 1.5) / 3) * 3
        let w = requested == PicturePlacement.size.width ? requested : max(240, width)
        let canvas = CGRect(0, 0, w, w / 1.5)
        room = canvas
        size = canvas.size

        // 前梁的上下边分别让开救生圈和桩脚。木牌与水面、家具共用原画坐标。
        let scale = w / Stage.bounds.width
        let beam = Stage.pierSign
        let strip = CGRect(beam.minX * scale, beam.minY * scale, beam.width * scale, beam.height * scale)
        dock = strip
        let slots: [(MemberFilter, CGFloat)] =
            [(.all, 77), (.main, 61), (.collaboration, 61), (.waiting, 61)]
            + (failure ? [(.failure, 53)] : [])
        let total = slots.reduce(CGFloat(0)) { $0 + $1.1 }
        let end = 26 * scale
        let factor = (strip.width - end * 2) / total
        statusScale = factor
        var x = strip.minX + end
        // 小窗口里也保留足够的点击高度，热区不越过画布或延伸到躺椅。
        let height = max(23, strip.height)
        status = slots.map { kind, value in
            let width = factor * value
            defer { x += width }
            return (kind, CGRect(x, strip.midY - height / 2, width, height))
        }
    }
}
