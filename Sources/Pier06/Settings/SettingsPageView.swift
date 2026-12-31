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
    @ObservedObject var settings: StudioSettings
    let sources: ConnectionState
    let artwork: Artwork
    let updates: AppUpdates

    var body: some View {
        Group {
            switch page {
            case .clients, .models:
                ConnectionsView(state: sources, artwork: artwork, models: page == .models,
                                characterStyle: $settings.characterStyle)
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
        .environment(\.locale, Localization.current.locale)
        .id(settings.language)
    }
}

private struct UpdatePane: View {
    @ObservedObject var updates: AppUpdates

    var body: some View {
        SettingsGroup(title: L("update.version")) {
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
            SettingRow(title: L("update.auto"), hint: L("update.autoHint"),
                       icon: "arrow.triangle.2.circlepath",
                       enabled: Binding(get: { updates.automatic }, set: updates.setAutomatic))
                .disabled(!updates.enabled)
        }
        HStack {
            if !updates.enabled {
                Text(L("update.installed"))
            } else if let version = updates.availableVersion {
                Text(L("update.available", version))
            } else if let last = updates.lastCheck {
                Text(L("update.last", last.formatted(.dateTime.locale(Localization.current.locale)
                        .year().month().day().hour().minute())))
            } else {
                Text(L("update.never"))
            }
            Spacer()
            if let url = AppUpdates.releases { Link(L("update.github"), destination: url) }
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
        HStack(spacing: 12) {
            Image(systemName: "globe").font(.system(size: 16)).foregroundStyle(Color.accentColor).frame(width: 25)
            Text(L("language.title")).fontWeight(.semibold)
            Spacer()
            Picker(L("language.title"), selection: $settings.language) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(verbatim: language.title).tag(language)
                }
            }.labelsHidden().frame(width: 208)
        }.padding(.horizontal, 15).padding(.vertical, 12).settingsBox()
        SettingsGroup(title: L("group.title")) {
            Picker(L("group.title"), selection: $settings.employeeMode) {
                ForEach(EmployeeMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
            Text(settings.employeeMode.hint)
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8).padding(.bottom, 13)
        }
        SettingsGroup(title: L("window.size")) {
            SettingRow(title: L("window.pip"), hint: L("window.pipHint"),
                       icon: "pip", enabled: settings.flag(.pictureInPicture))
            Divider()
            Picker(settings.sizeTitle, selection: $settings.width) {
                ForEach(StudioSettings.widths, id: \.self) { width in
                    Text("\(width) pt").tag(width)
                }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
            Text(settings.pictureInPicture ? L("window.largeHint") : L("window.fit"))
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .padding(.top, 8).padding(.bottom, 13)
        }
        SettingsGroup(title: L("light.title")) {
            DaylightControls(model: settings.daylight)
        }
        SettingsGroup(title: L("window.start")) {
            LoginItemRow(item: settings.loginItem)
            Divider()
            SettingRow(title: L("window.dock"), hint: L("window.dockHint"),
                       icon: "sidebar.right", enabled: settings.flag(.hideAtEdge))
            Divider()
            SettingRow(title: L("window.pin"), hint: L("window.pinHint"),
                       icon: "pin.fill", enabled: settings.flag(.pinned))
            Divider()
            SettingRow(title: L("window.lock"), hint: L("window.lockHint"),
                       icon: "cursorarrow.click.2", enabled: settings.flag(.locked))
        }
        SettingsGroup(title: L("window.privacy")) {
            SettingRow(title: L("window.anon"), hint: L("window.anonHint"),
                       icon: "eye.slash", enabled: settings.flag(.hiddenNames))
            Divider()
            SettingRow(title: L("window.reduce"), hint: settings.systemReduced
                       ? L("window.systemMotion")
                       : L("window.reduceHint"),
                       icon: "water.waves", enabled: settings.flag(.still))
        }
    }
}

private struct LoginItemRow: View {
    @ObservedObject var item: LoginItem

    var body: some View {
        SettingRow(title: L("login.title"), hint: hint, icon: "power",
                   enabled: Binding(get: { item.status == .enabled }, set: item.setEnabled))
            .disabled(item.status == .requiresApproval)
            .onAppear { item.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
                if note.object is SettingsPanel { item.refresh() }
            }
        if item.status == .requiresApproval {
            Button(L("login.settings")) { SMAppService.openSystemSettingsLoginItems() }
                .padding(.leading, 37).padding(.bottom, 12)
        }
    }

    private var hint: String {
        if item.status == .requiresApproval { return L("login.approval") }
        if let failure = item.failure { return L("login.error", failure) }
        return L("login.hint")
    }
}

private struct DaylightControls: View {
    @ObservedObject var model: Daylight

    var body: some View {
        Picker(L("light.title"), selection: Binding(get: { model.mode }, set: model.select)) {
            ForEach(DaylightMode.allCases, id: \.self) { mode in
                Text(mode.localizedTitle).tag(mode)
            }
        }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
        HStack(spacing: 12) {
            if model.mode == .city {
                Menu {
                    ForEach(SunCity.regions, id: \.name) { region in
                        Menu(region.localizedName) {
                            ForEach(region.cities, id: \.name) { city in
                                Button {
                                    model.selectCity(city)
                                } label: {
                                    if model.city == city { Label(city.localizedName, systemImage: "checkmark") }
                                    else { Text(city.localizedName) }
                                }
                            }
                        }
                    }
                } label: { Text(model.city?.localizedName ?? L("light.choose")) }
                .frame(width: Localization.current.needsMoreSpace ? 174 : 125)
                .accessibilityLabel(L("light.choose"))
            }
            Text(model.status).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if model.canAuthorize { Button(L("light.allow"), action: model.authorize) }
        }.frame(minHeight: 22).padding(.top, 8).padding(.bottom, 11)
    }
}

private struct ReadoutPane: View {
    @ObservedObject var settings: StudioSettings
    @ObservedObject var sources: ConnectionState
    let artwork: Artwork

    var body: some View {
        SettingsGroup(title: L("reading.menu")) {
            HStack(spacing: 12) {
                Image(nsImage: StudioBrand.menuIcon).foregroundStyle(Color.accentColor).frame(width: 25)
                Text(L("reading.value")).fontWeight(.semibold)
                Spacer()
                Picker(L("reading.menu"), selection: $settings.menuReadout) {
                    ForEach(MenuReadout.choices(sources.plan), id: \.self) { reading in
                        Text(reading.title).tag(reading)
                    }
                }.labelsHidden().frame(width: Localization.current.needsMoreSpace ? 308 : 244)
            }.padding(.vertical, 12)
            Divider()
            HStack {
                Toggle(L("reading.icon"), isOn: settings.flag(.showMenuIcon))
                Spacer()
                Toggle(L("reading.units"), isOn: settings.flag(.showSpeedUnit))
                    .disabled(settings.menuReadout == .tasks)
            }.toggleStyle(.switch).padding(.vertical, 10)
        }
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L("reading.wall")).font(.system(size: 14, weight: .bold))
                Spacer()
                Text(L("reading.example")).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Image(decorative: preview(), scale: 2)
                .frame(maxWidth: .infinity).accessibilityHidden(true)
            Text(L("reading.instructions"))
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
        SettingsGroup(title: L("reading.fields")) {
            SettingRow(title: L("reading.total"), hint: L("reading.totalHint"),
                       icon: "bolt.fill", enabled: settings.flag(.showTotal))
            Divider()
            SettingRow(title: L("reading.speed"), hint: L("reading.speedHint"),
                       icon: "waveform.path.ecg", enabled: settings.flag(.showSources))
            Divider()
            SettingRow(title: L("reading.average"), hint: L("reading.averageHint"),
                       icon: "chart.bar.fill", enabled: settings.flag(.showAverage))
            Divider()
            SettingRow(title: L("reading.output"), hint: L("reading.outputHint"),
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
        case .smart: return L("quota.smartHint")
        case .all: return L("quota.allHint")
        case .custom: return L("quota.customHint")
        }
    }

    var body: some View {
        SettingsGroup(title: L("quota.title")) {
            Picker(L("quota.mode"), selection: $settings.mode) {
                ForEach(QuotaMode.allCases, id: \.self) { Text($0.localizedTitle).tag($0) }
            }.pickerStyle(.segmented).labelsHidden().padding(.top, 13)
            Text(description).font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(L("quota.hover"))
                .font(.system(size: 12)).foregroundStyle(.secondary).padding(.bottom, 13)
        }
        if settings.choices.isEmpty {
            Text(L("quota.enable"))
                .foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.top, 44)
        } else {
            ForEach([Platform.codex, .antigravity], id: \.self) { platform in
                let rows = settings.choices.filter { $0.platform == platform }
                if !rows.isEmpty {
                    SettingsGroup(title: platform.localizedName) {
                        ForEach(rows) { limit in
                            if limit.id != rows.first?.id { Divider() }
                            line(limit)
                        }
                    }
                }
            }
            if settings.choices.contains(where: \.carried) {
                Text(L("quota.carried")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func line(_ limit: Limit) -> some View {
        HStack(spacing: 10) {
            Text(limit.platform == .codex ? limit.period : limit.group + " · " + limit.period)
                .fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Text(L("quota.used") + " " + Display.percent(limit.used) + (limit.carried ? "*" : ""))
                .monospacedDigit().foregroundStyle(.primary)
            Text(L("quota.reset") + " " + Display.reset(limit.reset, now: settings.now))
                .monospacedDigit().foregroundStyle(.secondary)
                .frame(width: Localization.current.needsMoreSpace ? 192 : 139, alignment: .trailing)
            if settings.mode == .custom {
                Toggle(limit.label, isOn: settings.chosen(limit)).toggleStyle(.switch).labelsHidden()
                    .frame(width: 56, alignment: .trailing)
            } else {
                let shown = settings.visibleIDs.contains(limit.id)
                Text(shown ? L("quota.shown") : L("quota.hidden"))
                    .foregroundStyle(shown ? Color.accentColor : .secondary).frame(minWidth: 56, alignment: .trailing)
            }
        }.lineLimit(1).minimumScaleFactor(0.8).frame(height: 49)
    }
}
