import AppKit
import Pier06Core
import ServiceManagement
import SwiftUI

extension View {
    func settingsBox(selected: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return background(Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(selected ? Color.accentColor : Color(nsColor: .separatorColor),
                                        lineWidth: selected ? 2 : 0.5))
    }
}

struct SettingsPageView: View {
    let page: SettingsPage
    let settings: StudioSettings
    let sources: ConnectionState
    let artwork: Artwork
    let updates: AppUpdates

    var body: some View {
        Group {
            switch page {
            case .clients, .models:
                ConnectionsView(state: sources, artwork: artwork, models: page == .models)
                    .padding(22)
            case .studio, .readouts, .quotas, .updates:
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch page {
                        case .studio: StudioPane(settings: settings)
                        case .readouts: ReadoutPane(settings: settings, sources: sources, artwork: artwork)
                        case .updates: UpdatePane(updates: updates)
                        default: QuotaPane(settings: settings)
                        }
                    }.padding(22)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .font(.system(size: 13))
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct UpdatePane: View {
    @ObservedObject var updates: AppUpdates

    var body: some View {
        SettingsGroup(title: "软件版本") {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 5) {
                    Text(StudioBrand.title).font(.headline)
                    Text(AppUpdates.version).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Button(updates.menuTitle) { updates.check() }
                    .disabled(!updates.canCheck)
            }.padding(.vertical, 14)
            Divider()
            SettingRow(title: "自动检查更新", hint: "每 6 小时检查一次。发现新版本时在菜单栏提示，确认后再下载。",
                       icon: "arrow.triangle.2.circlepath",
                       enabled: Binding(get: { updates.automatic }, set: updates.setAutomatic))
                .disabled(!updates.enabled)
        }
        HStack {
            if !updates.enabled {
                Text("在已安装的应用中可检查更新。")
            } else if let version = updates.availableVersion {
                Text("有新版本 \(version) 可用")
            } else if let last = updates.lastCheck {
                Text("上次检查　\(last.formatted(date: .abbreviated, time: .shortened))")
            } else {
                Text("尚未检查更新")
            }
            Spacer()
            if let url = AppUpdates.releases { Link("GitHub 发布页 ↗", destination: url) }
        }.font(.system(size: 12)).foregroundStyle(.secondary)
    }
}

private struct SettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.system(size: 14, weight: .bold))
            VStack(spacing: 0) { content }
                .padding(.horizontal, 15)
                .frame(maxWidth: .infinity, alignment: .leading)
                .settingsBox()
        }
    }
}

private struct SettingRow: View {
    let title: String
    let hint: String
    let icon: String
    @Binding var enabled: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 25)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).fontWeight(.semibold)
                Text(hint).font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle(title, isOn: $enabled).toggleStyle(.switch).labelsHidden()
        }.padding(.vertical, 12)
    }
}

private struct StudioPane: View {
    @ObservedObject var settings: StudioSettings

    var body: some View {
        SettingsGroup(title: "员工分组") {
            Picker("员工分组", selection: $settings.employeeMode) {
                ForEach(EmployeeMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
            Text(settings.employeeMode.hint)
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8).padding(.bottom, 13)
        }
        SettingsGroup(title: "工作室大小") {
            SettingRow(title: "画中画", hint: "以 192 × 128 点常驻。悬停展开，移开后缩回。",
                       icon: "pip", enabled: settings.flag(.pictureInPicture))
            Divider()
            Picker(settings.sizeTitle, selection: $settings.width) {
                ForEach(StudioSettings.widths, id: \.self) { width in
                    Text("\(width) pt").tag(width)
                }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
            Text(settings.pictureInPicture ? "选择悬停展开后的宽度。开启点击穿透后，小窗不响应悬停。" : "屏幕空间不足时，工作室会自动缩小。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .padding(.top, 8).padding(.bottom, 13)
        }
        SettingsGroup(title: "场景光线") {
            DaylightControls(model: settings.daylight)
        }
        SettingsGroup(title: "启动与窗口") {
            LoginItemRow(item: settings.loginItem)
            Divider()
            SettingRow(title: "贴边收纳", hint: "普通窗口和画中画共用。拖到屏幕左右边缘收成木牌，悬停展开。",
                       icon: "sidebar.right", enabled: settings.flag(.hideAtEdge))
            Divider()
            SettingRow(title: "始终置顶", hint: "让工作室和详情窗口保持在其他普通窗口上方。",
                       icon: "pin.fill", enabled: settings.flag(.pinned))
            Divider()
            SettingRow(title: "点击穿透并锁定位置", hint: "点击会传给下方窗口。可从菜单栏解除锁定。",
                       icon: "cursorarrow.click.2", enabled: settings.flag(.locked))
        }
        SettingsGroup(title: "隐私与动画") {
            SettingRow(title: "隐藏项目名、成员名和会话标题", hint: "用短编号区分成员，同时隐藏设置中的会话目录。",
                       icon: "eye.slash", enabled: settings.flag(.hiddenNames))
            Divider()
            SettingRow(title: "减少动画", hint: settings.systemReduced
                       ? "macOS 已开启减少动态效果，工作室会保持静态。"
                       : "角色和水面保持静止，任务状态与读数照常更新。",
                       icon: "water.waves", enabled: settings.flag(.still))
        }
    }
}

private struct LoginItemRow: View {
    @ObservedObject var item: LoginItem

    var body: some View {
        SettingRow(title: "登录时自动启动", hint: hint, icon: "power",
                   enabled: Binding(get: { item.status == .enabled }, set: item.setEnabled))
            .disabled(item.status == .requiresApproval)
            .onAppear { item.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
                if note.object is SettingsPanel { item.refresh() }
            }
        if item.status == .requiresApproval {
            Button("打开系统设置…") { SMAppService.openSystemSettingsLoginItems() }
                .padding(.leading, 37).padding(.bottom, 12)
        }
    }

    private var hint: String {
        if item.status == .requiresApproval { return "请在系统设置的「登录项」中允许六号码头自动启动。" }
        if let failure = item.failure { return "无法更改登录项。\(failure)" }
        return "登录 Mac 后自动打开六号码头。"
    }
}

private struct DaylightControls: View {
    @ObservedObject var model: Daylight

    var body: some View {
        Picker("场景光线", selection: Binding(get: { model.mode }, set: model.select)) {
            ForEach(DaylightMode.allCases, id: \.self) { mode in
                Text(mode.rawValue).tag(mode)
            }
        }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
        HStack(spacing: 12) {
            if model.mode == .city {
                Menu {
                    ForEach(SunCity.regions, id: \.name) { region in
                        Menu(region.name) {
                            ForEach(region.cities, id: \.name) { city in
                                Button {
                                    model.selectCity(city)
                                } label: {
                                    if model.city == city { Label(city.name, systemImage: "checkmark") }
                                    else { Text(city.name) }
                                }
                            }
                        }
                    }
                } label: { Text(model.city?.name ?? "选择城市") }
                .frame(width: 125)
                .accessibilityLabel("选择城市")
            }
            Text(model.status).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if model.canAuthorize { Button("允许定位…", action: model.authorize) }
        }.frame(minHeight: 22).padding(.top, 8).padding(.bottom, 11)
    }
}

private struct ReadoutPane: View {
    @ObservedObject var settings: StudioSettings
    @ObservedObject var sources: ConnectionState
    let artwork: Artwork

    var body: some View {
        SettingsGroup(title: "菜单栏显示") {
            HStack(spacing: 12) {
                Image(nsImage: StudioBrand.menuIcon).foregroundStyle(Color.accentColor).frame(width: 25)
                Text("菜单栏读数").fontWeight(.semibold)
                Spacer()
                Picker("菜单栏显示", selection: $settings.menuReadout) {
                    ForEach(MenuReadout.choices(sources.plan), id: \.self) { reading in
                        Text(reading.title).tag(reading)
                    }
                }.labelsHidden().frame(width: 244)
            }.padding(.vertical, 12)
            Divider()
            HStack {
                Toggle("显示锚图标", isOn: settings.flag(.showMenuIcon))
                Spacer()
                Toggle("显示速度单位 tok/s", isOn: settings.flag(.showSpeedUnit))
                    .disabled(settings.menuReadout == .tasks)
            }.toggleStyle(.switch).padding(.vertical, 10)
        }
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("数据大屏").font(.system(size: 14, weight: .bold))
                Spacer()
                Text("示例数据").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Image(decorative: preview(), scale: 2)
                .frame(maxWidth: .infinity).accessibilityHidden(true)
            Text("鼠标移到左上角的墙屏即可查看。点图钉常驻，点「今日输出」查看用量明细。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        SettingsGroup(title: "显示内容") {
            SettingRow(title: "墙屏总速度", hint: "常驻显示所有客户端合计的实时输出速度。",
                       icon: "bolt.fill", enabled: settings.flag(.showTotal))
            Divider()
            SettingRow(title: "实时速度", hint: "显示各客户端的实时 tok/s，名称下的灯条表示速度占比。",
                       icon: "waveform.path.ecg", enabled: settings.flag(.showSources))
            Divider()
            SettingRow(title: "今日平均", hint: "今日输出除以本地零点以来的秒数，包含空闲时间。",
                       icon: "chart.bar.fill", enabled: settings.flag(.showAverage))
            Divider()
            SettingRow(title: "今日输出", hint: "显示今日累计输出，点这一列查看输入、缓存和推理明细。",
                       icon: "calendar", enabled: settings.flag(.showToday))
        }
    }

    private func preview() -> CGImage {
        let scene = Sample().scene(artwork, width: 768, scenario: "default")
        var options = DisplayOptions(settings.prefs)
        options.employeeMode = .session
        options.monitorPinned = false
        options.resetPinned = false
        scene.configure(options: options, width: 768, maxSize: CGSize(width: 1600, height: 1200))
        let wall = scene.layout.wall
        let board = scene.monitorCard.frame
        return bitmap(width: 1140, height: 350, scale: 2) {
            scope { ctx in
                ctx.translateBy(x: 66 - wall.midX, y: 75 - wall.midY)
                ctx.addPath(CGPath(roundedRect: wall.inset(-3), cornerWidth: 10, cornerHeight: 10, transform: nil))
                ctx.clip()
                paint(artwork.background, in: scene.layout.room)
                scene.drawMonitor()
            }
            scope { ctx in
                ctx.translateBy(x: 354 - board.midX, y: 87 - board.midY)
                scene.drawMonitorCard()
            }
        }.cgImage!
    }
}

private struct QuotaPane: View {
    @ObservedObject var settings: StudioSettings

    private var description: String {
        switch settings.mode {
        case .smart: return "跟随最早开工的成员。全部空闲时，保留最后工作成员的额度组。"
        case .all: return "显示已接入客户端的全部额度。"
        case .custom: return "勾选挂钟上方要显示的额度周期。"
        }
    }

    var body: some View {
        SettingsGroup(title: "额度显示") {
            Picker("显示方式", selection: $settings.mode) {
                ForEach(QuotaMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
            Text(description).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text("鼠标移到右上角的挂钟可查看额度和重置时间，点「置顶」保持显示。")
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 13)
        }
        if settings.choices.isEmpty {
            Text("在「客户端」中开启 Codex 或 Antigravity 即可查看额度。")
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 44)
        } else {
            ForEach([Platform.codex, .antigravity], id: \.self) { platform in
                let rows = settings.choices.filter { $0.platform == platform }
                if !rows.isEmpty {
                    SettingsGroup(title: platform.displayName) {
                        ForEach(rows) { limit in
                            if limit.id != rows.first?.id { Divider() }
                            line(limit)
                        }
                    }
                }
            }
            if settings.choices.contains(where: \.carried) {
                Text("* 沿用最近一次读取的额度。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func line(_ limit: Limit) -> some View {
        HStack(spacing: 10) {
            Text(limit.platform == .codex ? limit.period : limit.group + " · " + limit.period)
                .fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Text("已用 " + Display.percent(limit.used) + (limit.carried ? "*" : ""))
                .monospacedDigit().foregroundStyle(.primary)
            Text("重置 " + Display.reset(limit.reset, now: settings.now))
                .monospacedDigit().foregroundStyle(.secondary).frame(width: 139, alignment: .trailing)
            if settings.mode == .custom {
                Toggle(limit.label, isOn: settings.chosen(limit)).toggleStyle(.switch).labelsHidden()
                    .frame(width: 56, alignment: .trailing)
            } else {
                let shown = settings.visibleIDs.contains(limit.id)
                Text(shown ? "显示中" : "未显示")
                    .foregroundStyle(shown ? Color.accentColor : .secondary).frame(width: 56, alignment: .trailing)
            }
        }.frame(height: 49)
    }
}
