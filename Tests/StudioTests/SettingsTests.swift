import AppKit
import Pier06Core
import ServiceManagement
import XCTest

@testable import Pier06

@MainActor final class SettingsTests: XCTestCase {
    private final class LoginStub: LoginService {
        var status: SMAppService.Status = .notRegistered
        var onRegister: SMAppService.Status = .enabled
        var denyRemoval = false

        func register() { status = onRegister }
        func unregister() throws {
            if denyRemoval { throw CocoaError(.fileWriteNoPermission) }
            status = .notRegistered
        }
    }

    func testLoginItemFollowsSystemSettingsWithoutChangingRegistrationOnOpen() {
        let service = LoginStub()
        let item = LoginItem(service: service)
        item.refresh()
        XCTAssertEqual(service.status, .notRegistered)
        item.setEnabled(true)
        XCTAssertEqual(item.status, .enabled)
        service.denyRemoval = true
        item.setEnabled(false)
        XCTAssertEqual(item.status, .enabled)
        XCTAssertNotNil(item.failure)
        service.denyRemoval = false
        item.setEnabled(false)
        XCTAssertEqual(service.status, .notRegistered)
        XCTAssertNil(item.failure)
        service.onRegister = .requiresApproval
        item.setEnabled(true)
        XCTAssertEqual(item.status, .requiresApproval)
        service.status = .enabled
        item.refresh()
        XCTAssertEqual(item.status, .enabled)
        service.status = .notRegistered
        item.refresh()
        XCTAssertEqual(item.status, .notRegistered)
    }

    func testAntigravityStatusCombinesEntrancesInSettingsAndMonitor() {
        let state = ConnectionState(plan: ConnectionPlan())
        XCTAssertEqual(state.status(.antigravity).0, "检测中")
        state.feeds = [.app: .missing, .cli: .incompatible, .ide: .direct, .codex: .ready]
        XCTAssertEqual(state.feeds.status(for: .antigravity), .direct)
        XCTAssertEqual(state.status(.antigravity).0, Feed.direct.rawValue)
        state.feeds[.ide] = .unavailable
        XCTAssertEqual(state.status(.antigravity).0, Feed.incompatible.rawValue)
        state.plan.enabled.remove(.antigravity)
        XCTAssertEqual(state.status(.antigravity).0, "未开启")
    }

    func testPreviewDirectoryLabelsDoNotExposeCustomPaths() {
        var plan = ConnectionPlan()
        plan.locations[.codex] = "/example/alternate"
        let preview = ConnectionState(plan: plan, preview: true)
        XCTAssertEqual(preview.directoryLabel(.codex), "~/.codex")
        XCTAssertTrue(Platform.allCases.allSatisfy { preview.directoryLabel($0).hasPrefix("~/") })
        let normal = ConnectionState(plan: plan)
        XCTAssertEqual(normal.directoryLabel(.codex), "/example/alternate")
        normal.concealed = true
        XCTAssertEqual(normal.directoryLabel(.codex), "自定义目录")
    }

    private func isolatedSettings() -> StudioSettings {
        StudioSettings(MemoryPreferences())
    }

    func testMenuReadoutPersistsAndListsOnlyEnabledClients() {
        let settings = isolatedSettings()
        XCTAssertEqual(settings.menuReadout, .tasks)
        XCTAssertTrue(settings.flag(.showMenuIcon).wrappedValue)
        XCTAssertTrue(settings.flag(.showSpeedUnit).wrappedValue)
        settings.flag(.showMenuIcon).wrappedValue = false
        settings.flag(.showSpeedUnit).wrappedValue = false
        let restored = StudioSettings(settings.prefs)
        XCTAssertFalse(restored.flag(.showMenuIcon).wrappedValue)
        XCTAssertFalse(restored.flag(.showSpeedUnit).wrappedValue)
        var plan = ConnectionPlan()
        plan.enabled = [.claude, .geminiCLI]
        plan.save(settings.prefs)
        let choices = MenuReadout.choices(plan)
        XCTAssertEqual(choices, [.tasks, .speed(nil), .speed(.claude), .speed(.geminiCLI)])
        settings.flag(.showTotal).wrappedValue = false
        settings.flag(.showSources).wrappedValue = false
        for choice in choices {
            settings.menuReadout = choice
            XCTAssertEqual(StudioSettings(settings.prefs).menuReadout, choice)
        }
        plan.enabled.removeAll()
        XCTAssertEqual(MenuReadout.choices(plan), [.tasks, .speed(nil)])
    }

    func testOfflinePreferencesAreIsolatedAndFallBackToRegisteredDefaults() {
        let first = isolatedSettings()
        first.width = 960
        first.flag(.showTotal).wrappedValue = false
        let second = isolatedSettings()
        XCTAssertEqual(second.width, 624)
        XCTAssertTrue(second.flag(.showTotal).wrappedValue)
        XCTAssertEqual(StudioSettings(first.prefs).width, 960)
        XCTAssertFalse(first.flag(.showTotal).wrappedValue)
        first.prefs.removeObject(forKey: "width")
        first.prefs.set(nil, forKey: "showTotal")
        XCTAssertEqual(first.width, 624)
        XCTAssertTrue(first.flag(.showTotal).wrappedValue)
    }

    func testSettingsShareExistingKeysWithDesktop() {
        let settings = isolatedSettings()
        let prefs = settings.prefs
        XCTAssertEqual(settings.width, 624)
        XCTAssertEqual(settings.mode, .smart)
        for key in [SettingSwitch.showTotal, .showSources, .showAverage, .showToday] {
            XCTAssertTrue(settings.flag(key).wrappedValue)
        }
        prefs.set(false, forKey: "showAverage")
        prefs.set(768, forKey: "width")
        prefs.set(true, forKey: "hiddenNames")
        prefs.set(false, forKey: "showTotal")
        let restored = StudioSettings(prefs)
        XCTAssertFalse(restored.flag(.showAverage).wrappedValue)
        XCTAssertEqual(restored.width, 768)
        XCTAssertTrue(restored.flag(.hiddenNames).wrappedValue)
        XCTAssertFalse(restored.flag(.showTotal).wrappedValue)
        var changes = 0
        restored.onChange = { changes += 1 }
        restored.width = 900
        XCTAssertEqual(restored.width, 768)
        restored.width = 960
        restored.flag(.showAverage).wrappedValue = true
        restored.flag(.showToday).wrappedValue = false
        restored.flag(.pinned).wrappedValue = true
        XCTAssertEqual(changes, 4)
        let options = DisplayOptions(prefs)
        XCTAssertEqual(settings.width, 960)
        XCTAssertTrue(options.showAverage)
        XCTAssertTrue(prefs.bool(forKey: "pinned"))
        XCTAssertTrue(options.showSources && options.concealed)
        XCTAssertFalse(options.showToday || options.showTotal)
    }

    func testGroupingPersistsIndependentlyWithDistinctSeatKeys() {
        let settings = isolatedSettings()
        XCTAssertEqual(settings.employeeMode, .session)
        XCTAssertEqual(EmployeeMode.session.seatsKey, "deskPositions")
        XCTAssertEqual(Set(EmployeeMode.allCases.map(\.seatsKey)).count, 3)
        var changes = 0
        settings.onChange = { changes += 1 }
        for mode in [EmployeeMode.project, .client, .session] {
            settings.employeeMode = mode
            settings.employeeMode = mode
            XCTAssertEqual(StudioSettings(settings.prefs).employeeMode, mode)
            XCTAssertEqual(DisplayOptions(settings.prefs).employeeMode, mode)
        }
        XCTAssertEqual(changes, 3)
        settings.prefs.set("unknown", forKey: "employeeMode")
        XCTAssertEqual(settings.employeeMode, .session)
    }

    func testFirstCustomSelectionInheritsVisibleRowsButRespectsAnEmptySelection() throws {
        let settings = isolatedSettings()
        let scene = Sample().scene(try Artwork(), width: 624, scenario: "default")
        settings.refresh(scene)
        XCTAssertNil(settings.prefs.object(forKey: "quotas"))
        XCTAssertEqual(settings.choices.count, 4)
        XCTAssertEqual(scene.visibleLimits.count, 2)
        settings.mode = .custom
        XCTAssertEqual(DisplayOptions(settings.prefs).custom, Set(scene.visibleLimits.map(\.id)))
        for row in scene.visibleLimits { settings.chosen(row).wrappedValue = false }
        settings.mode = .smart
        let restored = StudioSettings(settings.prefs)
        restored.refresh(scene)
        restored.mode = .custom
        XCTAssertEqual(settings.prefs.stringArray(forKey: "quotas"), [])
        XCTAssertTrue(restored.choices.allSatisfy { !restored.chosen($0).wrappedValue })
    }

    func testQuotaResetAndUnavailableSelectedGroup() throws {
        let settings = isolatedSettings()
        let scene = Studio(art: try Artwork())
        let now = Date()
        let reset = now.addingTimeInterval(60)
        let window = Limit(.antigravity, group: "Claude/GPT", period: "5h", used: 32, reset: reset)
        var snapshot = Snapshot()
        snapshot.metrics.platforms = [.antigravity]
        snapshot.metrics.antigravityLimits = [window]
        settings.chosen(window).wrappedValue = true
        scene.update(snapshot, at: now)
        settings.refresh(scene)
        XCTAssertEqual(settings.choices, [window])
        scene.advanceClock(reset)
        settings.refresh(scene)
        XCTAssertEqual(settings.choices, [window.empty])
        snapshot.metrics.platforms = [.codex]
        snapshot.metrics.antigravityLimits = []
        scene.update(snapshot, at: reset)
        settings.refresh(scene)
        XCTAssertFalse(settings.choices.contains { $0.platform == .antigravity })
        snapshot.metrics.platforms = [.antigravity]
        scene.update(snapshot, at: reset)
        settings.refresh(scene)
        XCTAssertEqual(settings.choices, [window.empty])
        XCTAssertTrue(settings.chosen(window).wrappedValue)
        settings.chosen(window).wrappedValue = false
        settings.refresh(scene)
        XCTAssertTrue(settings.choices.isEmpty)
    }
}
