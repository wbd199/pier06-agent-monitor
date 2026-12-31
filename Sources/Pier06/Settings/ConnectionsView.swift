import AppKit
import Pier06Core
import SwiftUI

final class ConnectionState: ObservableObject {
    @Published var plan: ConnectionPlan {
        didSet { if plan != oldValue { onChange?(plan) } }
    }
    @Published var feeds = [Source: Feed]()
    @Published var concealed = false
    var onChange: ((ConnectionPlan) -> Void)?
    weak var panel: NSPanel?
    private let preview: Bool

    init(plan: ConnectionPlan, preview: Bool = false) {
        self.plan = plan
        self.preview = preview
    }

    func directoryLabel(_ platform: Platform) -> String {
        if concealed { return plan.locations[platform] == nil ? L("client.default") : L("client.custom") }
        return preview ? platform.defaultDirectory : plan.displayPath(platform)
    }

    @MainActor func chooseFolder(_ platform: Platform) {
        guard !preview, let panel else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = false
        picker.allowsMultipleSelection = false
        picker.showsHiddenFiles = true
        picker.prompt = L("client.use")
        let expected = (platform.defaultDirectory as NSString).lastPathComponent
        picker.message = platform.localizedLabel + " · " + L("client.expected", expected)
        picker.directoryURL = plan.root(platform)
        picker.beginSheetModal(for: panel) { [weak self] result in
            guard result == .OK, let path = picker.url?.standardizedFileURL.path, path != "/" else { return }
            self?.plan.locations[platform] = path
        }
    }
    func status(_ p: Platform) -> (String, Color) {
        guard plan.enabled.contains(p) else { return (L("client.off"), .secondary) }
        guard let state = feeds.status(for: p) else { return (L("client.checking"), .secondary) }
        return (state.localizedTitle, state.readable ? .green : .orange)
    }
}

struct ConnectionsView: View {
    @ObservedObject var state: ConnectionState
    let artwork: Artwork
    let models: Bool
    @Binding var characterStyle: CharacterStyle
    private var count: Int { models ? state.plan.models.count : state.plan.enabled.count }
    private var maximum: Int { models ? ModelFamily.allCases.count : Platform.allCases.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if models {
                HStack {
                    Text(L("character.title")).fontWeight(.semibold)
                    Spacer()
                    Picker(L("character.title"), selection: $characterStyle) {
                        ForEach(CharacterStyle.allCases, id: \.self) { style in
                            Text(L("character." + style.rawValue)).tag(style)
                        }
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 260)
                }
            }
            HStack(spacing: 7) {
                Text(models ? L("client.families") : L("client.local")).font(.system(size: 16, weight: .bold))
                Spacer()
                Text(L("count.selected", String(count), String(maximum))).font(.system(size: 12)).foregroundStyle(.secondary)
                Button(L("client.all")) {
                    if models { selectAllModels(true) }
                    else { state.plan.enabled = Set(Platform.allCases) }
                }
                divider
                Button(L("client.none")) {
                    if models { selectAllModels(false) }
                    else { state.plan.enabled.removeAll() }
                }
            }.buttonStyle(.link)
            Text(models ? L("client.modelHint")
                 : L("client.hint"))
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if models { families } else { clients }
            HStack(spacing: 6) {
                Image(systemName: "lock.shield").foregroundStyle(.secondary)
                Text(models ? L("client.fallback") : L("client.quota"))
                    .foregroundStyle(.secondary)
                Spacer()
                if !models {
                    Button(L("client.pair")) { state.plan.enabled = [.codex, .antigravity] }
                        .buttonStyle(.link)
                }
            }.font(.system(size: 11.5))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func selectAllModels(_ all: Bool) {
        var next = state.plan
        next.models = all ? Set(ModelFamily.allCases) : []
        next.includeOther = all
        state.plan = next
    }

    private var divider: some View { Divider().frame(height: 12) }

    private var clients: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Platform.allCases, id: \.self) { p in
                    client(p)
                    if p != Platform.allCases.last { Divider().padding(.leading, 48) }
                }
            }.padding(.horizontal, 10)
        }.settingsBox()
    }

    private func client(_ p: Platform) -> some View {
        let on = state.plan.enabled.contains(p)
        let status = state.status(p)
        let customized = state.plan.locations[p] != nil
        return HStack(spacing: 10) {
            Text(p.badge).font(.system(size: 14, weight: .heavy, design: .rounded))
                .foregroundStyle(on ? Color.accentColor : .secondary)
                .frame(width: 28, height: 28)
                .background((on ? Color.accentColor : .secondary).opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 3) {
                Text(p.localizedLabel).font(.system(size: 13, weight: .semibold))
                Text(state.directoryLabel(p)).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Circle().fill(status.1).frame(width: 7, height: 7)
                Text(status.0).font(.system(size: 11)).foregroundStyle(on ? Color.primary : .secondary)
            }
            Menu {
                Button(L("client.select")) { state.chooseFolder(p) }
                Button(L("client.restore")) { state.plan.locations[p] = nil }.disabled(!customized)
            } label: {
                Image(systemName: customized ? "folder.fill" : "folder")
                    .foregroundStyle(customized ? Color.accentColor : .secondary).frame(width: 24, height: 24)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(L("client.directory", p.localizedLabel)).help(L("client.folderHint"))
            Toggle(p.localizedLabel, isOn: Binding(get: { state.plan.enabled.contains(p) }, set: { enabled in
                if enabled { state.plan.enabled.insert(p) } else { state.plan.enabled.remove(p) }
            })).toggleStyle(.switch).labelsHidden()
        }.padding(.horizontal, 4).frame(height: 50)
    }

    private var families: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(ModelFamily.allCases, id: \.self) { family in
                    let on = state.plan.models.contains(family)
                    let role = family.artwork ?? .studio
                    let image = characterStyle == .cats
                        ? artwork.cats.image(role, outfit: 0, pose: .portrait)
                        : artwork[role].settingsPreview
                    Button {
                        if on { state.plan.models.remove(family) } else { state.plan.models.insert(family) }
                    } label: {
                        VStack(spacing: 3) {
                            Image(decorative: image, scale: 1).resizable().scaledToFit()
                                .frame(height: CharacterKit.previewHeight)
                            Text(family.rawValue).font(.system(size: 13, weight: .semibold))
                        }.frame(maxWidth: .infinity).frame(height: 120)
                        .settingsBox(selected: on)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? Color.accentColor : .secondary).font(.system(size: 15)).padding(9)
                        }.opacity(on ? 1 : 0.55)
                    }.buttonStyle(.plain).accessibilityValue(on ? L("client.on") : L("client.disabled"))
                }
            }.padding(1)
            Toggle(L("client.other"), isOn: $state.plan.includeOther).toggleStyle(.checkbox)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
        }
    }
}
