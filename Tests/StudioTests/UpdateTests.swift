import Foundation
import Pier06Core
import XCTest
@testable import Pier06

final class UpdateTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func configuration() throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent("Scripts/Info.plist"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    func testUpdateFeedAndDirectDownloadShareOneRelease() throws {
        let info = try configuration()
        let feed = try XCTUnwrap(info["SUFeedURL"] as? String)
        XCTAssertTrue(feed.hasPrefix("https://github.com/"))
        XCTAssertTrue(feed.hasSuffix("/releases/latest/download/appcast.xml"))
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        XCTAssertTrue(readme.contains(feed.replacingOccurrences(of: "appcast.xml", with: "Pier06-macOS.zip")))
        XCTAssertEqual(info["CFBundleIdentifier"] as? String, StudioBrand.bundleIdentifier)
        let build = try XCTUnwrap(info["CFBundleVersion"] as? String)
        XCTAssertGreaterThan(try XCTUnwrap(Int(build)), 0)
    }

    func testDownloadsRequireSignedFeedAndArchive() throws {
        let info = try configuration()
        let key = try XCTUnwrap(info["SUPublicEDKey"] as? String)
        XCTAssertEqual(Data(base64Encoded: key)?.count, 32)
        for flag in ["SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed", "SURequireFeedBundleIdentifier"] {
            XCTAssertEqual(info[flag] as? Bool, true, flag)
        }
        XCTAssertEqual(info["SUSignedFeedFailureExpirationInterval"] as? Int, 0)
        XCTAssertEqual(info["SUAllowsPackageUpdates"] as? Bool, false)
    }

    func testScheduledChecksRequireConfirmationBeforeDownload() throws {
        let info = try configuration()
        XCTAssertEqual(info["SUEnableAutomaticChecks"] as? Bool, true)
        XCTAssertEqual(info["SUScheduledCheckInterval"] as? Int, 6 * 60 * 60)
        XCTAssertEqual(info["SUAllowsAutomaticUpdates"] as? Bool, false)
        XCTAssertEqual(info["SUEnableSystemProfiling"] as? Bool, false)
    }

    @MainActor func testChannelOptInPersistsAndCanBeRevoked() throws {
        let info = try configuration()
        let prefs = MemoryPreferences()
        let updates = AppUpdates(prefs)
        XCTAssertEqual(updates.channel, .stable)
        XCTAssertTrue(updates.channel.allowedChannels.isEmpty)
        XCTAssertNil(updates.channel.feedOverride(in: info))
        updates.setChannel(.preview)
        let relaunched = AppUpdates(prefs)
        XCTAssertEqual(relaunched.channel.allowedChannels, ["alpha"])
        let url = try XCTUnwrap(relaunched.channel.feedOverride(in: info))
        XCTAssertTrue(url.hasPrefix("https://raw.githubusercontent.com/"))
        XCTAssertTrue(url.hasSuffix("/updates/appcast.xml"))
        relaunched.setChannel(.stable)
        XCTAssertEqual(AppUpdates(prefs).channel, .stable)
    }

    func testAlphaVersionIncludesSequenceAndBuild() {
        var info: [String: Any] = ["CFBundleShortVersionString": "1.1.0", "CFBundleVersion": "50"]
        XCTAssertEqual(AppUpdates.version(in: info), "1.1.0 (50)")
        info["Pier06Alpha"] = 1
        XCTAssertEqual(AppUpdates.version(in: info), "1.1.0-alpha.1 (50)")
    }

    @MainActor func testUnitTestsDoNotStartUpdater() {
        let updates = AppUpdates(MemoryPreferences())
        updates.start()
        XCTAssertFalse(updates.enabled)
        XCTAssertFalse(updates.canCheck)
        XCTAssertNil(updates.lastCheck)
    }
}
