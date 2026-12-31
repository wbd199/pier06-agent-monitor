import XCTest

@testable import Pier06Core

final class EmployeeGroupTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testProjectsUseDirectoriesNotOnlyNames() throws {
        let entries = [
            Agent(key: "a", source: .codex, workspace: "/team/One/My Work", phase: .busy, updated: now),
            Agent(key: "b", source: .codex, workspace: "file:///team/One/My%20Work/", phase: .waiting, updated: now),
            Agent(key: "c", source: .codex, workspace: "/team/Two/My Work", phase: .busy, updated: now),
            Agent(key: "d", source: .codex, parent: "a", phase: .busy, updated: now),
            Agent(key: "e", source: .codex, parent: "d", phase: .idle, updated: now),
        ]
        let snapshot = Snapshot(entries)
        let groups = EmployeeGroup.make(snapshot, mode: .project)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(Set(groups.values.map(\.employee.label)).count, 2)
        let group = try XCTUnwrap(groups.values.first { $0.sessions.count == 4 })
        XCTAssertEqual(group.running, 2)
        XCTAssertEqual(group.waiting, 1)
        XCTAssertEqual(group.alert, .waiting)
        XCTAssertEqual(group.employee.phase, .busy)
        XCTAssertEqual(group.employee.action, "协作")
        XCTAssertFalse(group.employee.isChild)
        XCTAssertFalse(group.employee.id.contains("My Work"))
        XCTAssertFalse(group.employee.id.contains("team"))
        XCTAssertEqual(snapshot.agents.filter(\.isChild).count, 2)
        XCTAssertTrue(EmployeeGroup.make(snapshot, mode: .session).isEmpty)
    }

    func testAntigravityUsesFullNameForSessionsAndQuotaIDs() throws {
        XCTAssertEqual(Platform.antigravity.displayName, "Antigravity")
        XCTAssertEqual(Platform.antigravity.badge, "A")
        for source in [Source.app, .cli, .ide] {
            let agent = Agent(key: "session", source: source, phase: .busy, updated: now)
            XCTAssertEqual(agent.id, "Antigravity/session")
            XCTAssertTrue(source.rawValue.hasPrefix("Antigravity · "))
            XCTAssertTrue(agent.privateLabel.hasPrefix("Antigravity · "))
            XCTAssertTrue(agent.label.hasPrefix("Antigravity "))
        }
        let saved = try XCTUnwrap(Limit(placeholder: "Antigravity/Claude/GPT/5h"))
        XCTAssertEqual(saved.id, "Antigravity/Claude/GPT/5h")
        XCTAssertEqual(saved.label, "Antigravity Claude/GPT 5h")
        let parent = Agent(key: "root", source: .app, workspace: "/work/team", phase: .busy, updated: now)
        let child = Agent(key: "sub", source: .cli, parent: "root", phase: .busy, updated: now)
        let groups = EmployeeGroup.make(Snapshot([parent, child]), mode: .project)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.values.first?.sessions.count, 2)
    }

    func testClientMergesAntigravityEntrancesAfterDedupAndKeepsAlerts() throws {
        let sessions = [
            Agent(key: "one", source: .app, project: "A", phase: .busy, updated: now),
            Agent(key: "one", source: .cli, project: "A", phase: .waiting, updated: now),
            Agent(key: "two", source: .ide, project: "B", phase: .busy, action: "部署", updated: now),
            Agent(key: "three", source: .cli, phase: .failed, updated: now),
            Agent(key: "four", source: .geminiCLI, project: "A", phase: .busy, updated: now),
        ]
        let groups = EmployeeGroup.make(Snapshot(sessions), mode: .client)
        XCTAssertEqual(groups.count, 2)
        let antigravity = try XCTUnwrap(groups.values.first { $0.employee.project == "Antigravity" })
        XCTAssertEqual(antigravity.employee.id, "client/Antigravity")
        XCTAssertEqual(antigravity.sessions.count, 3)
        XCTAssertEqual(antigravity.waiting, 1)
        XCTAssertEqual(antigravity.failures, 1)
        XCTAssertEqual(antigravity.running, 1)
        XCTAssertTrue(antigravity.employee.workingAtServer)
        XCTAssertEqual(antigravity.alert, .waiting)
        let failed = try XCTUnwrap(EmployeeGroup.make(Snapshot([sessions[3]]), mode: .client).values.first)
        XCTAssertEqual(failed.alert, .failed)
        XCTAssertEqual(failed.employee.id, antigravity.employee.id)
    }

    func testSameWorkspaceInAnotherClientTakesTheOldestIdleSeat() throws {
        var agents = (0..<6).map { index in
            Agent(key: "a\(index)", source: .codex, workspace: "/team/p\(index)",
                  phase: index == 0 ? .busy : .idle, updated: now.addingTimeInterval(-Double(index)))
        }
        var seating = Seating()
        let initial = EmployeeGroup.make(Snapshot(agents), mode: .project)
        seating.update(members: initial.values.map(\.employee), now: now)
        let codex = try XCTUnwrap(initial.values.first { $0.employee.key == "a0" }?.employee)
        let oldest = try XCTUnwrap(initial.values.first { $0.employee.key == "a5" }?.employee)
        let original = try XCTUnwrap(seating.seats.firstIndex(of: codex.id))
        let available = try XCTUnwrap(seating.seats.firstIndex(of: oldest.id))

        agents.append(Agent(key: "a0", source: .app, workspace: "file:///team/p0/", phase: .busy, updated: now))
        let groups = EmployeeGroup.make(Snapshot(agents), mode: .project)
        seating.update(members: groups.values.map(\.employee), now: now)
        XCTAssertEqual(groups.count, 7)
        XCTAssertEqual(groups[codex.id]?.running, 1)
        let incoming = try XCTUnwrap(groups.values.first { $0.employee.source == .app })
        XCTAssertEqual(incoming.employee.label, codex.label)
        XCTAssertEqual(seating.seats[original], codex.id)
        XCTAssertEqual(seating.seats[available], incoming.employee.id)
        XCTAssertTrue(seating.queue.isEmpty)
    }

    func testProjectKeepsSeatUntilItsLastSessionFinishes() throws {
        var agents = (0..<7).map { index in
            Agent(key: "a\(index)", source: .codex, project: "p\(index)", phase: .busy,
                  updated: now, began: now.addingTimeInterval(Double(index) - 100))
        }
        agents.append(Agent(key: "b", source: .codex, project: "p0", phase: .busy, updated: now, began: now))
        var seating = Seating()
        func update() {
            let groups = EmployeeGroup.make(Snapshot(agents), mode: .project)
            seating.update(members: groups.values.map(\.employee), now: now)
        }
        update()
        XCTAssertEqual(seating.queue.count, 1)
        let original = try XCTUnwrap(seating.seats[0])
        let queued = try XCTUnwrap(seating.queue.first)
        agents[0].phase = .idle
        update()
        XCTAssertEqual(seating.seats[0], original)
        XCTAssertEqual(seating.queue, [queued])
        XCTAssertEqual(seating.cast.first { $0.id == original }?.key, "b")
        agents[7].phase = .idle
        update()
        XCTAssertEqual(seating.seats[0], queued)
        XCTAssertTrue(seating.queue.isEmpty)
    }

    func testMissingDirectoryUsesProjectNameOrUnassignedPerClient() {
        let snapshot = Snapshot([
            Agent(key: "one", source: .codex, phase: .idle, updated: now),
            Agent(key: "two", source: .codex, phase: .idle, updated: now),
            Agent(key: "one", source: .app, phase: .idle, updated: now),
            Agent(key: "foo", source: .codex, project: "Demo", phase: .busy, updated: now),
            Agent(key: "other", source: .codex, project: "Demo", phase: .idle, updated: now),
            Agent(key: "bar", source: .app, project: "Demo", phase: .waiting, updated: now),
        ])
        let groups = EmployeeGroup.make(snapshot, mode: .project)
        XCTAssertEqual(groups.count, 4)
        XCTAssertEqual(groups.values.filter { $0.employee.label == "未归属" }.count, 2)
        let named = groups.values.filter { $0.employee.label == "Demo" }
        XCTAssertEqual(named.first { $0.employee.source == .codex }?.sessions.count, 2)
        XCTAssertEqual(named.first { $0.employee.source == .app }?.alert, .waiting)
    }
}
