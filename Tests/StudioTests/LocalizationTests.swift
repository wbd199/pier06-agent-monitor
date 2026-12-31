import Foundation
import Pier06Core
import XCTest

@testable import Pier06

@MainActor final class LocalizationTests: XCTestCase {
    func testSystemUsesFirstSupportedLanguageAndRespectsScript() {
        for (identifier, expected) in [("zh-TW", AppLanguage.traditional), ("zh-HK", .traditional),
                                       ("zh-Hans-HK", .simplified), ("zh-CN", .simplified),
                                       ("pt-PT", .portuguese), ("fr-CA", .french), ("ja-JP", .japanese)] {
            XCTAssertEqual(AppLanguage.system.resolved(preferences: ["nl", identifier, "en"]), expected)
        }
        XCTAssertEqual(AppLanguage.system.resolved(preferences: ["nl", "fi"]), .english)
        XCTAssertEqual(AppLanguage.korean.resolved(preferences: ["en"]), .korean)
    }

    func testSettingsPersistChoiceAndLeaveSessionDataAlone() throws {
        let prefs = MemoryPreferences()
        let settings = StudioSettings(prefs)
        XCTAssertEqual(settings.language, .system)
        settings.language = .english
        XCTAssertEqual(StudioSettings(prefs).language, .english)
        let previous = Localization.current.language
        defer { Localization.select(previous) }
        let now = Date()
        let parent = Agent(key: "main", source: .codex, phase: .busy, action: "部署",
                           updated: now, title: "会话 #ABC")
        let child = Agent(key: "sub", source: .codex, parent: "main", phase: .busy, updated: now)
        let snapshot = Snapshot([parent, child])
        let directory = Directory()
        let helper = try XCTUnwrap(snapshot.agents.first(where: \.isChild))
        Localization.select(settings.language)
        XCTAssertEqual(directory.title(parent), "会话 #ABC")
        XCTAssertEqual(directory.title(helper), "会话 #ABC · Helper 01")
        XCTAssertEqual(directory.action(parent), "Deploying")
        XCTAssertTrue(parent.workingAtServer)
        directory.concealed = true
        XCTAssertEqual(directory.title(parent), "Session #MAIN")
        Localization.select(.german)
        XCTAssertEqual(Display.dailyAverage(output: 3, elapsed: 2), "1,50")
        XCTAssertEqual(Display.compact(1500), "1,5k")
        XCTAssertEqual(directory.title(parent), "Sitzung #MAIN")
        XCTAssertEqual(parent.title, "会话 #ABC")
        settings.language = .system
        XCTAssertEqual(StudioSettings(prefs).language, .system)
    }

    func testEveryTranslationHasMatchingKeysAndPlaceholders() throws {
        let root = try XCTUnwrap(StudioResources.sourceRoot).appendingPathComponent("Resources")
        func table(_ language: AppLanguage, _ name: String) throws -> [String: String] {
            let path = root.appendingPathComponent(language.rawValue + ".lproj/" + name + ".strings")
            let data = try Data(contentsOf: path)
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        }
        let source = try table(.english, "Localizable")
        for region in SunCity.regions {
            XCTAssertNotNil(source["region." + region.name])
            for city in region.cities { XCTAssertNotNil(source["city." + city.name]) }
        }
        for language in AppLanguage.allCases where language != .system {
            let entries = try table(language, "Localizable")
            let bundle = Localization(language)
            XCTAssertEqual(Set(source.keys), Set(entries.keys), language.rawValue)
            for (key, value) in entries {
                let label = language.rawValue + " " + key
                XCTAssertFalse(value.isEmpty, label)
                XCTAssertEqual(bundle.string(key), value, label)
                XCTAssertEqual(value.components(separatedBy: "%@").count,
                               source[key]?.components(separatedBy: "%@").count, label)
            }
            let info = try table(language, "InfoPlist")
            XCTAssertFalse(try XCTUnwrap(info["NSLocationUsageDescription"]).isEmpty)
        }
    }
}
