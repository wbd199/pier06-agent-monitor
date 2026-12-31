import Foundation
import Pier06Core
import os

enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case simplified = "zh-Hans", traditional = "zh-Hant"
    case english = "en", japanese = "ja", korean = "ko"
    case french = "fr", german = "de", spanish = "es", italian = "it", portuguese = "pt-BR", russian = "ru"

    static func read(_ prefs: PreferenceStore) -> Self {
        prefs.string(forKey: "language").flatMap(Self.init(rawValue:)) ?? .system
    }

    var title: String {
        switch self {
        case .system: return L("language.system")
        case .simplified: return "简体中文"
        case .traditional: return "繁體中文"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        case .italian: return "Italiano"
        case .portuguese: return "Português (Brasil)"
        case .russian: return "Русский"
        }
    }

    func resolved(preferences: [String] = Locale.preferredLanguages) -> Self {
        guard self == .system else { return self }
        for identifier in preferences {
            let language = Locale.Language(identifier: identifier)
            guard let code = language.languageCode?.identifier else { continue }
            if code == "zh" { return language.script?.identifier == "Hant" ? .traditional : .simplified }
            if code == "pt" { return .portuguese }
            if let match = Self(rawValue: code), match != .system { return match }
        }
        return .english
    }
}

/// AppKit、SwiftUI 和手绘场景共用本次选择，不更改系统语言或会话数据。
struct Localization: Sendable {
    let language: AppLanguage
    let locale: Locale
    private let bundle: Bundle?
    var isChinese: Bool { language == .simplified || language == .traditional }
    var needsMoreSpace: Bool { !isChinese }

    init(_ preference: AppLanguage) {
        let selected = preference.resolved()
        language = selected
        locale = Locale(identifier: selected.rawValue)
        let directory = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.resourceURL : StudioResources.sourceRoot?.appendingPathComponent("Resources")
        bundle = directory.flatMap { Bundle(url: $0.appendingPathComponent(selected.rawValue + ".lproj")) }
    }

    // 窗口自检与离线样例使用固定语言。正常启动时由偏好设置选择语言。
    private static let active = OSAllocatedUnfairLock(initialState: Localization(.simplified))
    static var current: Self { active.withLock { $0 } }

    @MainActor static func select(_ language: AppLanguage) {
        let next = Localization(language)
        active.withLock { $0 = next }
    }

    func string(_ key: String) -> String {
        bundle?.localizedString(forKey: key, value: nil, table: nil) ?? key
    }
}

func L(_ key: String, _ values: String...) -> String {
    let format = Localization.current.string(key)
    return values.isEmpty ? format : String(format: format, arguments: values)
}

enum StudioResources {
    // SwiftPM 测试和预览直接读取源码树中的素材，安装版从应用包加载。
    static let sourceRoot: URL? = {
        let files = FileManager.default
        let cwd = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
        for root in [cwd, Bundle.main.executableURL?.deletingLastPathComponent()].compactMap({ $0 }) {
            var folder = root.standardizedFileURL
            while folder.path != "/" {
                let artwork = folder.appendingPathComponent("Artwork/Runtime", isDirectory: true)
                if files.fileExists(atPath: folder.appendingPathComponent("Package.swift").path),
                    files.fileExists(atPath: artwork.appendingPathComponent("Island.png").path) {
                    return folder
                }
                folder.deleteLastPathComponent()
            }
        }
        return nil
    }()
}
