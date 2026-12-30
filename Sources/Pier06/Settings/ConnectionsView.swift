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
        if concealed { return plan.locations[platform] == nil ? "默认目录" : "自定义目录" }
        return preview ? platform.defaultDirectory : plan.displayPath(platform)
    }

    func chooseFolder(_ platform: Platform) {
        guard !preview, let panel else { return }
        let picker = NSOpenPanel()
        picker.canChooseDirectories = true
        picker.canChooseFiles = false
        picker.canCreateDirectories = false
        picker.allowsMultipleSelection = false
        picker.showsHiddenFiles = true
        picker.prompt = "选用此目录"
        let expected = (platform.defaultDirectory as NSString).lastPathComponent
        picker.message = platform.label + " · 请选择 " + expected + " 目录。只读取本地会话。"
        picker.directoryURL = plan.root(platform)
        picker.beginSheetModal(for: panel) { [weak self] result in
            guard result == .OK, let path = picker.url?.standardizedFileURL.path, path != "/" else { return }
            self?.plan.locations[platform] = path
        }
    }
    func status(_ p: Platform) -> (String, Color) {
        guard plan.enabled.contains(p) else { return ("未开启", .secondary) }
        let states = plan.sources.filter { $0.platform == p }.compactMap { feeds[$0] }
        if states.contains(.ready) { return ("可读取", .green) }
        if states.contains(.direct) { return ("仅会话", .green) }
        if states.contains(.incompatible) { return ("格式有变", .orange) }
        if states.contains(.unavailable) { return ("暂不可读", .orange) }
        return states.isEmpty ? ("检测中", .secondary) : ("未发现", .orange)
    }
}

struct ConnectionsView: View {
    @ObservedObject var state: ConnectionState
    let artwork: Artwork
    let models: Bool
    private var count: Int { models ? state.plan.models.count : state.plan.enabled.count }
    private var maximum: Int { models ? ModelFamily.allCases.count : Platform.allCases.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Text(models ? "模型系列" : "本机客户端").font(.system(size: 16, weight: .bold))
                Spacer()
                Text("已选 \(count) / \(maximum)").font(.system(size: 12)).foregroundStyle(.secondary)
                Button("全选") {
                    if models { selectAllModels(true) }
                    else { state.plan.enabled = Set(Platform.allCases) }
                }
                divider
                Button("全关") {
                    if models { selectAllModels(false) }
                    else { state.plan.enabled.removeAll() }
                }
            }.buttonStyle(.link)
            Text(models ? "按实际模型分配角色。取消勾选后，该模型的成员、速度和今日输出都会隐藏。"
                 : "只读取已开启客户端的本机会话。点文件夹图标可更换目录。")
                .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if models { families } else { clients }
            HStack(spacing: 6) {
                Image(systemName: "lock.shield").foregroundStyle(.secondary)
                Text(models ? "未记录模型时沿用客户端默认角色。" : "额度和重置时间支持 Codex 与 Antigravity。")
                    .foregroundStyle(.secondary)
                Spacer()
                if !models {
                    Button("仅 Codex 与 Antigravity") { state.plan.enabled = [.codex, .antigravity] }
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
                Text(p.label).font(.system(size: 13, weight: .semibold))
                Text(state.directoryLabel(p)).font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Circle().fill(status.1).frame(width: 7, height: 7)
                Text(status.0).font(.system(size: 11)).foregroundStyle(on ? Color.primary : .secondary)
            }
            Menu {
                Button("选择会话目录…") { state.chooseFolder(p) }
                Button("恢复默认目录") { state.plan.locations[p] = nil }.disabled(!customized)
            } label: {
                Image(systemName: customized ? "folder.fill" : "folder")
                    .foregroundStyle(customized ? Color.accentColor : .secondary).frame(width: 24, height: 24)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel(p.label + " 会话目录").help("选择会话目录或恢复默认位置")
            Toggle(p.label, isOn: Binding(get: { state.plan.enabled.contains(p) }, set: { enabled in
                if enabled { state.plan.enabled.insert(p) } else { state.plan.enabled.remove(p) }
            })).toggleStyle(.switch).labelsHidden()
        }.padding(.horizontal, 4).frame(height: 50)
    }

    private var families: some View {
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(ModelFamily.allCases, id: \.self) { family in
                    let on = state.plan.models.contains(family)
                    let image = artwork[family.artwork ?? .studio].moving[11]
                    Button {
                        if on { state.plan.models.remove(family) } else { state.plan.models.insert(family) }
                    } label: {
                        VStack(spacing: 3) {
                            Image(decorative: image, scale: 1).resizable().scaledToFit().frame(height: 98)
                            Text(family.rawValue).font(.system(size: 13, weight: .semibold))
                        }.frame(maxWidth: .infinity).frame(height: 132)
                        .settingsBox(selected: on)
                        .overlay(alignment: .topTrailing) {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(on ? Color.accentColor : .secondary).font(.system(size: 15)).padding(9)
                        }.opacity(on ? 1 : 0.55)
                    }.buttonStyle(.plain).accessibilityValue(on ? "已开启" : "已关闭")
                }
            }.padding(1)
            Toggle("包含未识别的其他模型", isOn: $state.plan.includeOther).toggleStyle(.checkbox)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 6)
        }
    }
}
