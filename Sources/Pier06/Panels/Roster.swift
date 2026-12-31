import AppKit
import Pier06Core
import SwiftUI

final class Directory: ObservableObject {
    @Published private(set) var snapshot = Snapshot()
    @Published var selected: String?
    @Published var concealed = false
    @Published private(set) var showingToday = false
    @Published var filter = MemberFilter.all
    @Published var includeOffDuty = false
    @Published var query = ""
    @Published var searching = false
    @Published var now = Date()
    private(set) var lighting = StudioLighting.day
    @Published var scrollRequest = UUID()
    @Published private(set) var groupID: String?
    private(set) var mode: EmployeeMode = .session
    private(set) var groups = [String: EmployeeGroup]()
    private var employees = [Agent]()
    var group: EmployeeGroup? { groupID.flatMap { groups[$0] } }
    var showingGroups: Bool { mode != .session && groupID == nil && filter == .all }
    private(set) var actions: [String: String] = [:]
    private(set) var present = Set<String>()
    private(set) var queue = Set<String>()
    var close: (() -> Void)?
    var layout: (() -> Void)?
    func update(_ scene: Studio) {
        let switched = mode != scene.options.employeeMode
        if switched || snapshot.agents != scene.snapshot.agents {
            mode = scene.options.employeeMode
            groups = scene.groups
            employees = groups.values.map(\.employee).sorted {
                if $0.holdsSeat != $1.holdsSeat { return $0.holdsSeat }
                if $0.updated != $1.updated { return $0.updated > $1.updated }
                return $0.id < $1.id
            }
            if switched || (groupID != nil && group == nil) {
                groupID = nil
                selected = nil
                query = ""
                includeOffDuty = false
                scrollRequest = UUID()
            }
        }
        actions = Dictionary(uniqueKeysWithValues: scene.actors.map { ($0.id, $0.subtitle) })
        present = scene.seating.present
        queue = Set(scene.seating.queue)
        if concealed != scene.options.concealed {
            query = ""
            concealed = scene.options.concealed
        }
        if snapshot != scene.snapshot { snapshot = scene.snapshot }
        lighting = scene.lighting
        now = scene.now
    }
    func select(_ member: String? = nil, filter: MemberFilter = .all, today: Bool = false) {
        showingToday = today
        query = ""
        searching = false
        self.filter = filter
        groupID = member.flatMap { groups[$0] != nil ? $0 : nil }
        selected = groupID == nil ? member : nil
        includeOffDuty = member.map { !present.contains($0) } ?? false
        scrollRequest = UUID()
        layout?()
    }
    func count(_ kind: MemberFilter) -> Int {
        if let group { return group.sessions.filter(kind.includes).count }
        if mode != .session && kind == .all { return groups.count }
        return snapshot.count(kind)
    }
    func label(_ a: Agent) -> String {
        groups[a.id]?.label(concealed: concealed, mode: mode) ?? Display.shortProject(a, concealed: concealed)
    }
    func title(_ a: Agent) -> String {
        if concealed { return L("roster.session") + " #" + a.shortID }
        return a.formattedTitle(session: L("roster.session"), collaboration: L("place.support"))
    }
    func action(_ a: Agent) -> String { actions[a.id] ?? a.localizedAction }
    var rows: [Agent] {
        let pool = showingGroups ? employees : (group?.sessions ?? snapshot.agents)
        func matches(_ a: Agent) -> Bool {
            [
                label(a), title(a), action(a), a.shortID, a.source.localizedName, a.phase.localizedTitle, a.model,
                concealed ? "" : a.name,
            ].contains {
                $0.localizedCaseInsensitiveContains(query)
            }
        }
        return pool.filter { a in
            guard filter.includes(a) else { return false }
            return query.isEmpty || matches(a) || groups[a.id]?.sessions.contains(where: matches) == true
        }
    }
}

func c(_ ink: Ink) -> Color { Color(nsColor: color(ink)) }

struct LinkStyle: ButtonStyle {
    var active = false
    var ink: Ink = mist
    func makeBody(configuration: Configuration) -> some View {
        if active {
            PanelKey().makeBody(configuration: configuration)
        } else {
            Styled(content: configuration.label, ink: ink, pressed: configuration.isPressed)
        }
    }
    private struct Styled<Content: View>: View {
        let content: Content
        let ink: Ink
        let pressed: Bool
        @State private var hovered = false
        var body: some View {
            content
                .contentShape(Rectangle())
                .foregroundStyle(c(ink))
                .background(c(ink).opacity(pressed ? 0.16 : (hovered ? 0.08 : 0)),
                            in: RoundedRectangle(cornerRadius: 6))
                .onHover { hovered = $0 }
        }
    }
}

struct SourceBadge: View {
    let platform: Platform
    var onPaper = false
    var body: some View {
        let dark = onPaper && (platform == .codex || platform == .antigravity)
        let fill: Ink = dark ? (platform == .codex ? 0x096858 : 0x9b4616) : platform.ink
        Text(platform.badge)
            .font(.system(size: 10, weight: .heavy)).foregroundStyle(c(dark ? foam : deep))
            .frame(width: 14, height: 14).background(c(fill), in: RoundedRectangle(cornerRadius: 3.5))
            .overlay(RoundedRectangle(cornerRadius: 3.5).strokeBorder(c(deep).opacity(0.18), lineWidth: 0.6))
    }
}

struct Roster: View {
    @ObservedObject var model: Directory

    private var paper: ResetCardLighting { ResetCardLighting(light: model.lighting) }

    var body: some View {
        VStack(spacing: model.showingToday ? 8 : 11) {
            HStack(spacing: 8) {
                if let group = model.group {
                    Button { model.select() } label: {
                        Image(systemName: "chevron.left").frame(width: 22, height: 25)
                    }.buttonStyle(LinkStyle(ink: paper.title)).help(L("roster.back"))
                    Text(model.label(group.employee)).font(.system(size: 15, weight: .bold)).lineLimit(1).foregroundStyle(c(paper.title))
                    Text(L("count.sessions", String(group.sessions.count))).font(.system(size: 11)).foregroundStyle(c(paper.title))
                    Text(rateLabel(group.rate(in: model.snapshot, mode: model.mode)))
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(c(paper.anchor))
                } else {
                    Text(model.showingToday ? L("usage.today") : L("roster.title"))
                        .font(.system(size: 15, weight: .heavy)).foregroundStyle(c(model.showingToday ? foam : paper.title))
                    if model.showingToday {
                        Text(L("usage.since")).font(.system(size: 11)).foregroundStyle(c(mist))
                    }
                    if !model.showingToday {
                        Text(L("count.present", String(model.present.count))).font(.system(size: 11, weight: .semibold)).foregroundStyle(c(paper.title))
                        if model.mode != .session { Text(model.mode.title).foregroundStyle(c(paper.anchor)) }
                    }
                }
                if model.concealed {
                    Image(systemName: "eye.slash").foregroundStyle(c(model.showingToday ? amber : paper.title)).help(L("roster.private"))
                }
                Spacer()
                if !model.showingToday {
                    Button {
                        model.searching.toggle()
                        if !model.searching { model.query = "" }
                    } label: {
                        Image(systemName: "magnifyingglass").frame(width: 25, height: 25)
                    }.buttonStyle(LinkStyle(active: model.searching, ink: paper.title)).help(L("roster.find"))
                }
                Button {
                    model.close?()
                } label: {
                    Text(L("roster.done")).frame(width: 50, height: 23)
                }.buttonStyle(PanelKey(copper: true)).keyboardShortcut(.cancelAction)
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            .padding(.leading, model.group == nil ? 26 : 5)
            .padding(.trailing, 6).frame(height: 25)
            if model.showingToday { today } else { directory }
        }
        .font(.system(size: 12, weight: .medium))
        .monospacedDigit()
        .foregroundStyle(c(model.showingToday ? foam : paper.ink))
        .padding(.top, model.showingToday ? 15 : 8)
        .padding(.bottom, model.showingToday ? 15 : 12)
        .padding(.horizontal, model.showingToday ? 20 : 15)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(DetailBackdrop(light: model.lighting, today: model.showingToday, group: model.group != nil))
        .environment(\.locale, Localization.current.locale)
        .environment(\.colorScheme, model.showingToday || model.lighting.night > 0.55 ? .dark : .light)
    }

    private var directory: some View {
        let rows = model.rows
        let split = model.mode == .session || model.showingGroups
        let on = split ? rows.filter { model.present.contains($0.id) } : rows
        let off = split ? rows.filter { !model.present.contains($0.id) } : []
        return VStack(spacing: 5) {
            HStack(spacing: 2) {
                ForEach(MemberFilter.allCases, id: \.self) { kind in
                    let n = model.count(kind)
                    if kind != .failure || n > 0 || model.filter == .failure {
                        Button {
                            model.filter = kind
                            model.selected = nil
                            model.includeOffDuty = false
                            model.scrollRequest = UUID()
                            if model.mode != .session { model.layout?() }
                        } label: {
                            HStack(spacing: 5) {
                                Text(kind == .all && model.mode != .session && model.group == nil ? L("roster.staff") : kind.localizedTitle)
                                Text(String(n)).fontWeight(.bold)
                            }.lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, minHeight: 28)
                        }.buttonStyle(LinkStyle(active: model.filter == kind, ink: paper.ink))
                    }
                }
            }
            if model.searching {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").foregroundStyle(c(paper.caption))
                    TextField(model.concealed ? L("roster.searchPrivate") : L("roster.search"), text: $model.query)
                        .textFieldStyle(.plain)
                    if !model.query.isEmpty {
                        Button {
                            model.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }.buttonStyle(.plain)
                    }
                }.padding(7).background(c(paper.caption).opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        Color.clear.frame(height: 1).id("top")
                        if rows.isEmpty {
                            Text(emptyReason).foregroundStyle(c(paper.caption)).padding(.vertical, 25)
                        }
                        ForEach(on) { a in row(a, offDuty: false).id(a.id) }
                        if !off.isEmpty {
                            if model.filter == .all && model.query.isEmpty {
                                Button {
                                    model.includeOffDuty.toggle()
                                    if model.includeOffDuty { model.layout?() }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: model.includeOffDuty ? "chevron.down" : "chevron.right")
                                            .font(.system(size: 10, weight: .bold))
                                        Text(L("roster.off"))
                                        Text("\(off.count)")
                                        Spacer()
                                    }.padding(.horizontal, 6).frame(height: 32)
                                }.buttonStyle(LinkStyle(ink: paper.caption))
                            }
                            if model.includeOffDuty || model.filter != .all || !model.query.isEmpty {
                                ForEach(off) { a in row(a, offDuty: true).id(a.id) }
                            }
                        }
                    }
                }
                .scrollIndicators(.automatic)
                .onAppear {
                    if let id = model.selected { DispatchQueue.main.async { proxy.scrollTo(id, anchor: .center) } }
                }
                .onChange(of: model.scrollRequest) { _, _ in
                    DispatchQueue.main.async {
                        proxy.scrollTo(model.selected ?? "top", anchor: model.selected == nil ? .top : .center)
                    }
                }
            }
        }
    }
    private var emptyReason: String {
        if !model.query.isEmpty { return L("roster.noResults") }
        if model.filter == .all {
            if model.snapshot.metrics.platforms.isEmpty { return L("roster.enable") }
            return model.snapshot.feeds.values.contains(where: \.readable)
                ? L("roster.empty") : L("roster.noSessions")
        }
        switch model.filter {
        case .waiting: return L("roster.noWaiting")
        case .failure: return L("roster.noFailures")
        case .collaboration: return L("roster.noCollaboration")
        default: return L("roster.noMain")
        }
    }
    @ViewBuilder private func row(_ a: Agent, offDuty: Bool) -> some View {
        if let group = model.groups[a.id] {
            Button { model.select(a.id) } label: {
                HStack(spacing: 7) {
                    SourceBadge(platform: a.source.platform, onPaper: true)
                    Text(model.label(a)).fontWeight(.semibold).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(L("count.sessions", String(group.sessions.count))).foregroundStyle(c(paper.caption))
                    if group.waiting > 0 { Text(L("count.waiting", String(group.waiting))).foregroundStyle(c(paper.antigravity)) }
                    if group.failures > 0 { Text(L("count.errors", String(group.failures))).foregroundStyle(c(paper.alert)) }
                    if group.running > 0 {
                        Text(L("count.running", String(group.running))).foregroundStyle(c(paper.codex))
                    } else if group.alert == nil {
                        Text(offDuty ? L("roster.off") : a.phase.localizedTitle).foregroundStyle(c(paper.caption))
                    }
                    Text(rateLabel(group.rate(in: model.snapshot, mode: model.mode)))
                        .frame(minWidth: 58, alignment: .trailing)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                }.lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 7).frame(minHeight: 38)
            }.buttonStyle(LinkStyle(ink: paper.caption))
            c(paper.rule).frame(height: 0.65)
        } else {
            member(a, offDuty: offDuty)
        }
    }
    private func member(_ a: Agent, offDuty: Bool) -> some View {
        let expanded = model.selected == a.id
        let state =
            offDuty && a.phase != .failed
            ? L("place.exit") : (a.phase == .busy ? (a.isChild ? L("place.support") : L("filter.main")) : a.phase.localizedTitle)
        let tone: Ink = switch a.phase {
        case .busy: a.isChild ? paper.collaboration : paper.codex
        case .done: paper.codex
        case .waiting: paper.antigravity
        case .failed: paper.alert
        default: paper.caption
        }
        return VStack(spacing: 0) {
            Button {
                model.selected = expanded ? nil : a.id
                if !expanded { model.scrollRequest = UUID() }
            } label: {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        SourceBadge(platform: a.source.platform, onPaper: true)
                        Text(model.label(a)).fontWeight(.semibold).foregroundStyle(c(paper.ink)).lineLimit(1)
                    }.frame(width: 77, alignment: .leading)
                    Text(model.title(a)).font(.system(size: 13, weight: .medium)).foregroundStyle(c(paper.ink))
                        .lineLimit(expanded ? nil : 2).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true).frame(
                            maxWidth: .infinity, alignment: .leading)
                    Text(offDuty && a.phase != .failed ? L("roster.left") : model.action(a)).font(.system(size: 11.5))
                        .lineLimit(1).minimumScaleFactor(0.78)
                        .frame(width: Localization.current.needsMoreSpace ? 136 : 86, alignment: .leading)
                        .help(offDuty && a.phase != .failed ? L("roster.left") : model.action(a))
                    HStack(spacing: 5) {
                        Circle().fill(c(tone)).frame(width: 7, height: 7)
                            .overlay(Circle().fill(c(foam).opacity(0.65)).frame(width: 2, height: 2).offset(x: -1, y: -1))
                        Text(state).foregroundStyle(c(tone)).fontWeight(.semibold)
                    }.lineLimit(1).minimumScaleFactor(0.72)
                        .frame(width: Localization.current.needsMoreSpace ? 92 : 50, alignment: .leading)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").font(
                        .system(size: 10, weight: .bold)
                    ).frame(width: 10)
                }.padding(.horizontal, 7).padding(.vertical, 4).frame(minHeight: 34)
            }.buttonStyle(LinkStyle(ink: paper.caption))
            if expanded { facts(a, offDuty: offDuty) }
            c(paper.rule).frame(height: 0.65)
        }.background(expanded ? c(paper.codex).opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 7))
    }

    private func facts(_ a: Agent, offDuty: Bool) -> some View {
        let time = a.durations(at: model.now)
        let data = model.snapshot.metrics
        let own = data.members[a.id] ?? (model.snapshot.shownRate(a.source.platform) == nil ? nil : Rate())
        let identity =
            model.concealed
            ? [a.source.localizedName, "#" + a.shortID] : [a.source.localizedName, a.project, a.name, "#" + a.shortID]
        let extra = model.queue.contains(a.id) ? L("roster.queue") : (a.isChild ? L("roster.temp") : (offDuty ? L("roster.off") : ""))
        return VStack(alignment: .leading, spacing: 7) {
            c(paper.rule).frame(height: 0.65)
            Text((identity + [extra]).filter { !$0.isEmpty }.joined(separator: "  ·  "))
                .foregroundStyle(c(paper.caption)).font(.system(size: 11)).lineLimit(3)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    fact(L("roster.model"), a.model.isEmpty ? "--" : a.model)
                    Spacer(minLength: 1)
                    fact(L("roster.work"), Display.duration(time.working))
                    if let wait = time.waiting { fact(L("roster.wait"), Display.duration(wait)) }
                    fact(L("roster.speed"), rateLabel(own), accent: paper.codex)
                }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 6) {
                    fact(L("roster.model"), a.model.isEmpty ? "--" : a.model)
                    HStack(spacing: 12) {
                        fact(L("roster.work"), Display.duration(time.working))
                        if let wait = time.waiting { fact(L("roster.wait"), Display.duration(wait)) }
                        fact(L("roster.speed"), rateLabel(own), accent: paper.codex)
                    }
                }
            }
        }.padding(.horizontal, 8).padding(.bottom, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func fact(_ title: String, _ value: String, accent: Ink? = nil) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(c(paper.caption)).font(.system(size: 11))
            Text(value).foregroundStyle(c(accent ?? paper.ink)).font(.system(size: 12, weight: .semibold))
        }.lineLimit(2)
    }
    private func rateLabel(_ rate: Rate?) -> String {
        Display.speed(rate) + " tok/s"
    }

    private var today: some View {
        let metrics = model.snapshot.metrics
        return ScrollView {
            VStack(spacing: 0) {
                DailyUsageTable(snapshot: model.snapshot)
                if !metrics.pending.isEmpty { note(L("usage.pending"), color: amber) }
                if !metrics.incomplete.isEmpty {
                    let names = metrics.incomplete.map(\.localizedName).sorted().formatted(.list(type: .and).locale(Localization.current.locale))
                    note(L("usage.incomplete", names), color: amber)
                }
            }
        }
    }

    private func note(_ value: String, color: Ink = mist) -> some View {
        Text(value).font(.system(size: 11)).foregroundStyle(c(color)).frame(
            maxWidth: .infinity, alignment: .leading
        )
        .padding(.horizontal, 7).padding(.vertical, 6)
    }
}
