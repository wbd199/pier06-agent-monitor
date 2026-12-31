import AppKit
import Pier06Core

/// 离线预览、设置中的读数示例和窗口自检使用独立样例，不启动数据监控。
struct Sample {
    let date: Date
    let snapshot: Snapshot
    let seating: Seating
    let positions: [String: Place]
    init(_ scenario: String = "default", lighting: String? = nil) {
        let timeOfDay: (Int, Int)
        switch lighting ?? scenario {
        case "dawn": timeOfDay = (6, 15)
        case "dusk": timeOfDay = (18, 0)
        case "night": timeOfDay = (22, 10)
        default: timeOfDay = (14, 30)
        }
        date = Calendar.current.date(from: DateComponents(
            year: 2026, month: 7, day: 2, hour: timeOfDay.0, minute: timeOfDay.1))!
        let leisure = scenario == "leisure" || scenario == "terrace"
        let rows: [(Source, String, String, String, Phase, Int)] = [
            (.codex, "星图", "详情页增加收藏按钮", "编写代码", .busy, 22),
            (.codex, "星图", "修复搜索历史的回归测试", "运行测试", .busy, 13),
            (.codex, "商城", "更新订单列表交互", "等待确认", .waiting, 31),
            (.app, "画板", "调整画布的快捷键", "", .idle, 80),
            (.codex, "笔记", "整理离线同步逻辑", "", .idle, 105),
            (.cli, "海岛", "审查桌面端的更新", "审查代码", .busy, 9),
            (.app, "云朵", "准备离线导出", "", .idle, 300),
            (.codex, "风车", "检查构建设置", "", .idle, 324),
        ]
        var metrics = Metrics()
        let time = date
        var locations = [String: Place]()
        var agents = rows.enumerated().map { i, row -> Agent in
            let began = time.addingTimeInterval(-Double(row.5) * 60)
            let phase: Phase
            if scenario == "idle" || leisure {
                phase = .idle
            } else if scenario == "crowd" || scenario == "full" {
                phase = (i == 2 ? .waiting : .busy)
            } else if scenario == "error" && i == 1 {
                phase = .failed
            } else {
                phase = row.4
            }
            let codex = row.0 == .codex
            let project =
                scenario == "wide"
                ? [StudioBrand.name, "很长的一个名字", "发票系统", "Project", "⌘ 项目", "海岛 + 多语言", "云朵", "风车"][i] : row.1
            let ended = phase.active ? nil : began.addingTimeInterval(325)
            return Agent(
                key: String(format: "SAMPLE-%05d", i + 1), source: row.0, project: project, phase: phase,
                action: row.3, updated: ended ?? time,
                model: codex ? "gpt-5.4" : "Gemini 3.1 Pro", title: row.2, began: began, ended: ended,
                waitingSince: phase == .waiting ? time.addingTimeInterval(-218) : nil)
        }
        if scenario == "models" {
            let crew: [(Source, ModelFamily)] = [
                (.claude, .claude), (.deepSeek, .deepSeek), (.kimi, .kimi),
                (.qwen, .qwen), (.zcode, .glm), (.grok, .grok),
                (.minimax, .miniMax), (.codex, .gpt), (.app, .gemini),
            ]
            agents = crew.enumerated().map { i, member in
                Agent(key: "CREW-0\(i)", source: member.0, project: rows[i % rows.count].1,
                      phase: .busy, action: i >= 6 ? "思考" : "编写代码", updated: time, model: member.1.rawValue,
                      began: time.addingTimeInterval(Double(i - crew.count) * 60))
            }
        }
        let saved = agents.prefix(6).map { String(memberNumber($0.id), radix: 16) }
        if leisure {
            let spots: [Place] = scenario == "leisure"
                ? [.reading, .stretch, .lounge, .arcade, .treadmill, .coffee]
                : [.arcade, .coffee, .fishing, .reading, .lounge, .treadmill]
            for (agent, place) in zip(agents, spots) { locations[agent.id] = place }
        } else if !["crowd", "full", "idle", "models"].contains(scenario) {
            locations[agents[3].id] = .coffee
            locations[agents[4].id] = .desk(4)
        }
        if scenario == "full" || scenario == "crowd" || scenario == "meeting" {
            agents[1].action = "部署"
            for i in 0..<(scenario == "crowd" ? 8 : 2) {
                let c = Agent(
                    key: "CHILD-\(i)", source: .codex, project: "星图", parent: agents[0].key,
                    phase: .busy, action: "检查参数", updated: time, model: "gpt-5.4",
                    began: time.addingTimeInterval(-182))
                metrics.members[c.id] = Rate(3.5)
                agents.append(c)
            }
        }
        if scenario != "idle" && !leisure {
            metrics.members[agents[0].id] = Rate(22)
            metrics.members[agents[1].id] = Rate(10)
            metrics.members[agents[5].id] = Rate(16)
            metrics.speeds = [.codex: Rate(32 + Double(max(0, agents.count - 8)) * 3.5), .antigravity: Rate(16)]
        }
        metrics.daily = [
            .codex: DailyUsage(TokenUsage(input: 186_240, cachedInput: 142_080, cacheWriteInput: 0,
                                          output: 12_254, reasoning: 4_812)),
            .antigravity: DailyUsage(TokenUsage(input: 84_560, cachedInput: 56_320,
                                                output: 6_346, reasoning: 2_194)),
        ]
        metrics.codexLimits = [
            Limit(.codex, group: "Codex", period: "5h", used: 24, reset: time.addingTimeInterval(7500)),
            Limit(.codex, group: "Codex", period: "7d", used: 62, reset: time.addingTimeInterval(108000)),
        ]
        metrics.antigravityLimits = [
            Limit(.antigravity, group: "Gemini", period: "5h", used: 35, reset: time.addingTimeInterval(47400)),
            Limit(.antigravity, group: "Claude/GPT", period: "7d", used: 71, reset: time.addingTimeInterval(110400)),
        ]
        if ["all", "wide", "error", "crowd", "reset-all", "boards"].contains(scenario) {
            metrics.antigravityLimits.insert(
                Limit(.antigravity, group: "Gemini", period: "7d", used: 11, reset: time.addingTimeInterval(385200)), at: 1)
            metrics.antigravityLimits.insert(Limit(.antigravity, group: "Claude/GPT", period: "5h", used: 0), at: 2)
        }
        metrics.antigravityStatus = .available
        var feeds: [Source: Feed] = [.codex: .ready, .app: .ready, .cli: .ready]
        if scenario == "models" {
            metrics = Metrics()
            metrics.platforms = agents.map { $0.source.platform }
            feeds = [:]
            for (i, agent) in agents.enumerated() {
                let speed = Rate(Double(21-i*2))
                metrics.speeds[agent.source.platform] = speed
                metrics.members[agent.id] = speed
                metrics.daily[agent.source.platform] = DailyUsage(TokenUsage(output: 2314 + 112*i))
                feeds[agent.source] = .ready
            }
        }
        snapshot =
            scenario == "empty"
            ? Snapshot(feeds: [.codex: .missing, .app: .missing, .cli: .missing])
            : Snapshot(agents, feeds: feeds, metrics: metrics)
        seating = Seating(savedSeats: saved)
        positions = locations
    }

    func scene(_ art: Artwork, width: CGFloat, scenario: String, style: CharacterStyle = .girls) -> Studio {
        let studio = Studio(art: art, seating: seating)
        var options = DisplayOptions()
        options.characterStyle = style
        if scenario == "projects" { options.employeeMode = .project }
        if scenario == "clients" { options.employeeMode = .client }
        if ["all", "wide", "error", "crowd", "reset-all", "boards"].contains(scenario) { options.mode = .all }
        options.resetPinned = scenario == "reset-all" || scenario == "boards"
        options.monitorPinned = scenario == "monitor-pinned" || scenario == "boards"
        if scenario == "privacy" { options.concealed = true }
        if scenario == "still" { options.reduced = true }
        if scenario == "quiet" {
            options.showTotal = false
            options.showSources = false
            options.showAverage = false
            options.showToday = false
            options.mode = .custom
        }
        studio.configure(options: options, width: width, maxSize: CGSize(width: 5000, height: 5000))
        studio.choreography.initialScene = positions
        studio.update(snapshot, at: date)
        if scenario == "shift" {
            options.employeeMode = .client
            studio.configure(options: options, width: width, maxSize: CGSize(width: 5000, height: 5000))
        }
        return studio
    }
}

func writePNG(_ image: NSBitmapImageRep, to path: String) throws {
    guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
}

func renderPreview(_ path: String, width: Int, tick: Int, scenario name: String = "default", scale: Int = 1) throws {
    let phase = ["dawn", "dusk", "night"].first { name.hasSuffix("-" + $0) }
    let base = phase.map { String(name.dropLast($0.count + 1)) } ?? name
    let style: CharacterStyle = base == "cats" || base.hasPrefix("cats-") ? .cats : .girls
    let scenario = style == .girls ? base : base == "cats" ? "default" : String(base.dropFirst(5))
    let content = scenario == "monitor-many" ? "models" : scenario
    let sample = Sample(content, lighting: phase)
    let studio = sample.scene(try Artwork(), width: CGFloat(width), scenario: scenario, style: style)
    // 导出实际无字底图，便于在原画坐标下核对木作、遮挡和照明。
    if scenario == "background" {
        let image = bitmap(width: width * scale, height: width * scale * 2 / 3, scale: CGFloat(scale)) {
            paint(studio.art.background, in: CGRect(0, 0, CGFloat(width), CGFloat(width) * 2 / 3))
        }
        return try writePNG(image, to: path)
    }
    for _ in 0..<min(36000, tick) { studio.advance(0.1) }
    if scenario == "hover" {
        studio.pointer = studio.layout.labels[0]
        studio.hover = .seat(0)
    }
    if scenario == "monitor" || scenario == "monitor-many" {
        let screen = studio.layout.wall
        studio.pointer = CGPoint(x: screen.midX, y: screen.midY)
        studio.hover = .monitor
    }
    if scenario == "reset" {
        let clock = studio.resetCard.clock
        studio.pointer = CGPoint(x: clock.midX, y: clock.midY)
        studio.hover = .clock
    }
    let bounds = studio.previewBounds
    let rendered = bitmap(width: Int(bounds.width) * scale, height: Int(bounds.height) * scale, scale: CGFloat(scale)) {
        NSGraphicsContext.pen.translateBy(x: -bounds.minX, y: -bounds.minY)
        studio.drawAll()
    }
    try writePNG(rendered, to: path)
}

func renderIcon(_ path: String, size: Int) throws {
    if let url = Bundle.main.url(forResource: "Pier06", withExtension: "icns"),
       let icon = NSImage(contentsOf: url) {
        let rep = bitmap(width: size, height: size) {
            icon.draw(in: CGRect(0, 0, CGFloat(size), CGFloat(size)), from: .zero, operation: .sourceOver,
                      fraction: 1, respectFlipped: true, hints: nil)
        }
        try writePNG(rep, to: path)
        return
    }
    let art = try Artwork.image("AppIcon", width: 1254, height: 1254)
    let rep = bitmap(width: size, height: size, scale: CGFloat(size) / 1024) {
        let frame = CGRect(100, 100, 824, 824)
        let outline = CGPath(roundedRect: frame, cornerWidth: 184, cornerHeight: 184, transform: nil)
        scope { ctx in
            ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 22, color: color(0x0c3243, 0.26).cgColor)
            fill(outline, 0x1d5462)
        }
        let ctx = NSGraphicsContext.pen
        ctx.addPath(outline)
        ctx.clip()
        paint(art, in: frame)
    }
    try writePNG(rep, to: path)
}
