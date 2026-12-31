import XCTest

@testable import Pier06Core

final class SeatingTests: XCTestCase {
    let clock = Date(timeIntervalSince1970: 1_800_000_000)
    func agent(_ i: Int, _ phase: Phase, _ age: Int = 0, _ source: Source = .codex, parent: String? = nil) -> Agent
    {
        Agent(
            key: "s\(i)", source: source, project: "Demo", parent: parent, phase: phase,
            updated: clock.addingTimeInterval(-Double(age)),
            began: clock.addingTimeInterval(-Double(120 + age)), turn: "t1")
    }
    private var resting: [Agent] { (0..<20).map { agent($0, .idle, $0) } }
    private var working: [Agent] { (0..<6).map { agent($0, .busy, 30 - $0) } }
    func testSixMostRecentAndEvictionOfLongestIdle() {
        var seats = Seating()
        var rows = resting
        seats.update(Snapshot(rows), now: clock)
        let initial = seats.seats
        XCTAssertEqual(initial.compactMap { $0 }, rows.prefix(6).map(\.id))
        rows[16] = agent(16, .busy)
        seats.update(Snapshot(rows), now: clock)
        XCTAssertEqual(seats.seats[5], rows[16].id)
        XCTAssertEqual(Array(initial.prefix(5)), Array(seats.seats.prefix(5)))
        rows[3].phase = .waiting
        rows[3].updated = clock.addingTimeInterval(-999)
        rows[9] = agent(9, .busy)
        seats.update(Snapshot(rows), now: clock)
        XCTAssertEqual(seats.seats[3], rows[3].id)
        XCTAssertEqual(seats.seats[4], rows[9].id)
        XCTAssertEqual(seats.present.count, 6)
        XCTAssertTrue(seats.queue.isEmpty)
    }
    func testOverflowIsFIFOAndFirstCompletionHandsOff() {
        var seats = Seating()
        var rows = working
        rows[0].phase = .waiting
        seats.update(Snapshot(rows), now: clock)
        let first = seats.seats
        rows.append(agent(7, .busy, 2))
        seats.update(Snapshot(rows), now: clock)
        rows.append(agent(8, .busy, 5))
        seats.update(Snapshot(rows), now: clock)
        XCTAssertEqual(seats.seats, first)
        XCTAssertEqual(seats.queue, [rows[6].id, rows[7].id])
        XCTAssertEqual(seats.present.count, 8)
        rows[2].phase = .done
        seats.update(Snapshot(rows), now: clock)
        XCTAssertEqual(seats.seats[2], rows[6].id)
        XCTAssertEqual(seats.queue, [rows[7].id])
        XCTAssertFalse(seats.present.contains(rows[2].id))
        rows[0].phase = .busy
        rows[4].phase = .failed
        seats.update(Snapshot(rows), now: clock)
        XCTAssertEqual(seats.seats[4], rows[7].id)
        XCTAssertEqual(seats.seats[0], rows[0].id)
        XCTAssertTrue(seats.queue.isEmpty)
    }
    func testFinishingWhileQueuedDoesNotDisplaceOwner() {
        var room = Seating()
        var rows = working + [agent(9, .busy)]
        room.update(Snapshot(rows), now: clock)
        let before = room.seats
        rows[6].phase = .done
        room.update(Snapshot(rows), now: clock)
        XCTAssertEqual(room.seats, before)
        XCTAssertTrue(room.queue.isEmpty)
        XCTAssertTrue(room.present.contains(rows[6].id))
        rows[0].phase = .idle
        room.update(Snapshot(rows), now: clock.addingTimeInterval(7))
        XCTAssertEqual(room.seats, before)
        XCTAssertFalse(room.present.contains(rows[6].id))
        rows[6].phase = .busy
        room.update(Snapshot(rows), now: clock.addingTimeInterval(8))
        XCTAssertEqual(room.seats[0], rows[6].id)
    }
    func testIdleRetentionNewTurnAndBriefSourceFailure() {
        var seats = Seating()
        var rows = resting
        seats.update(Snapshot(rows))
        rows[8].updated = clock.addingTimeInterval(50)
        seats.update(Snapshot(rows))
        XCTAssertFalse(seats.present.contains(rows[8].id))
        rows[8].turn = "t2"
        seats.update(Snapshot(rows))
        XCTAssertEqual(seats.seats[5], rows[8].id)
        rows[3].uncertain = true
        rows[3].phase = .unknown
        rows[3].updated = clock.addingTimeInterval(-90)
        rows[10].phase = .busy
        seats.update(Snapshot(rows))
        XCTAssertEqual(seats.seats[3], rows[3].id)
        XCTAssertTrue(seats.present.contains(rows[10].id))
        XCTAssertFalse(seats.present.contains(rows[4].id))
    }
    func testChildrenDoNotReserveSeatsOrEnterQueue() {
        let children = (60..<95).map { agent($0, .busy, 0, .codex, parent: "s0") }
        var room = Seating()
        room.update(Snapshot(working + children), now: clock)
        XCTAssertEqual(room.seats.compactMap { $0 }, working.map(\.id))
        XCTAssertTrue(room.queue.isEmpty)
        XCTAssertEqual(room.present.count, 41)
        let snapshot = Snapshot(
            working
                + children.map {
                    var child = $0
                    child.phase = .done
                    return child
                })
        room.update(snapshot, now: clock)
        XCTAssertEqual(room.present.count, 6)
        XCTAssertEqual(snapshot.count(.collaboration), 0)
    }
    func testLateParentMetadataRemovesMemberFromSeatQueue() {
        var room = Seating()
        let extra = agent(7, .busy)
        room.update(Snapshot(working + [extra]), now: clock)
        XCTAssertEqual(room.queue, [extra.id])

        // The direct log can arrive before the index identifies a child session.
        var child = agent(7, .busy, parent: "s0")
        room.update(Snapshot(working + [child]), now: clock)
        XCTAssertTrue(room.queue.isEmpty)
        XCTAssertEqual(room.cast.filter { $0.id == extra.id }.count, 1)
        XCTAssertFalse(room.seats.contains(extra.id))
        child.phase = .done
        room.update(Snapshot(working + [child]), now: clock)
        XCTAssertTrue(room.queue.isEmpty)
        XCTAssertNil(room.departures[extra.id])
        XCTAssertFalse(room.present.contains(extra.id))
    }
    func testEmptyLoadingSnapshotDoesNotDiscardSeats() {
        var room = Seating()
        let saved = working.reversed().map { String(memberNumber($0.id), radix: 16) }
        room = Seating(savedSeats: saved)
        room.update(Snapshot())
        room.update(Snapshot(working))
        XCTAssertEqual(saved, room.savedSeats)
        let previous = room.seats
        var rows = working
        rows[1].action = "部署"
        rows[2].action = "协作"
        room.update(Snapshot(rows))
        XCTAssertEqual(previous, room.seats)
    }
    func testOriginalOutfitPerModelAndStableFallback() {
        var wardrobe = Wardrobe()
        let codex = (0..<Wardrobe.variants).map { agent($0, .busy) }
        let entries = codex + [agent(0, .idle, 0, .app), agent(1, .busy, 0, .cli)]
        wardrobe.arrange(entries)
        let original = wardrobe.outfits
        XCTAssertEqual(Set(codex.compactMap { original[$0.id] }).count, Wardrobe.variants)
        XCTAssertEqual(original.values.filter { $0 == 0 }.count, 2)
        wardrobe.arrange(entries.reversed())
        XCTAssertEqual(wardrobe.outfits, original)
        wardrobe.arrange(entries + [agent(98, .busy)])
        XCTAssertEqual(wardrobe.outfits.values.filter { $0 == 0 }.count, 2)
        XCTAssertGreaterThan(wardrobe.outfits[agent(98, .busy).id] ?? 0, 0)
        var restored = Wardrobe(remembered: wardrobe.remembered)
        restored.arrange(entries)
        XCTAssertEqual(restored.outfits, original)
        XCTAssertTrue(restored.remembered.keys.allSatisfy { !$0.contains("/") && !$0.contains("Demo") })
    }
    func testEachModelFamilyHasDistinctArtwork() {
        XCTAssertEqual(ModelFamily.allCases.count, 9)
        XCTAssertEqual(Set(ModelFamily.allCases.compactMap(\.artwork)).count, 9)
        for family in ModelFamily.allCases {
            XCTAssertEqual(ModelFamily.identify("provider/" + family.rawValue + "-new"), family)
        }
        var a = agent(9, .busy, 0, .app)
        a.model = "claude-test"
        XCTAssertEqual(a.family, .claude)
        XCTAssertEqual(a.role, .claude)
        XCTAssertEqual(QuotaFocus(agent: a).group, "Claude/GPT")
        a.model = "unknown"
        XCTAssertNil(a.family)
        XCTAssertEqual(a.role, .iris)
    }
    func testModelAndSourceAreIndependent() {
        var a = agent(1, .busy, 0, .cli)
        XCTAssertEqual(a.role, .iris)
        XCTAssertEqual(a.source.platform.badge, "A")
        a.model = "OpenAI GPT-5.4"
        XCTAssertEqual(a.role, .pearl)
        XCTAssertEqual(a.source.platform.badge, "A")
        var b = agent(2, .busy)
        b.model = "gemini-pro"
        XCTAssertEqual(b.role, .iris)
        XCTAssertEqual(b.source.platform.badge, "G")
        var w = Wardrobe()
        w.arrange([a, b])
        XCTAssertEqual(w.outfits.values.filter { $0 == 0 }.count, 2)
    }
    func testDeduplicationTitlesAndExclusiveFilters() {
        var parent = agent(1, .busy)
        parent.title = "检查"
        let child = agent(2, .busy, 0, .codex, parent: "s1")
        let child2 = agent(3, .waiting, 0, .codex, parent: "s1")
        let busy = agent(1, .busy, 30, .cli)
        let recent = agent(1, .waiting, 0, .app)
        let failed = agent(4, .failed)
        let s = Snapshot([parent, child2, child, busy, recent, failed])
        XCTAssertEqual(s.agents.count, 5)
        XCTAssertEqual(s.count(.main), 1)
        XCTAssertEqual(s.count(.collaboration), 1)
        XCTAssertEqual(s.count(.waiting), 2)
        XCTAssertEqual(s.count(.failure), 1)
        XCTAssertEqual(s.running, 2)
        XCTAssertEqual(s.agents.first { $0.id == child2.id }?.title, "检查 · 协作 02")
        XCTAssertEqual(s.agents.first { $0.id == child.id }?.title, "检查 · 协作 01")
        XCTAssertEqual(s.agents.first { $0.id == recent.id }?.title, "会话 #S1")
    }
    func testWaitingIsSeparateFromWorkingTime() {
        var a = agent(1, .waiting)
        a.waitSeconds = 15
        a.waitingSince = clock.addingTimeInterval(-25)
        let elapsed = a.durations(at: clock)
        XCTAssertEqual(elapsed.working, 80)
        XCTAssertEqual(elapsed.waiting, 40)
        a.waitingSince = nil
        a.waitSeconds = 0
        a.ended = clock.addingTimeInterval(-18)
        a.phase = .done
        XCTAssertEqual(a.durations(at: clock).working, 102)
        XCTAssertNil(a.durations(at: clock).waiting)
        a.began = nil
        XCTAssertNil(a.durations(at: clock).working)
    }
    func testConservativeStatus() {
        XCTAssertEqual(Phase.busy.aged(seconds: 601), .unknown)
        XCTAssertEqual(Phase.done.aged(seconds: 91), .idle)
        XCTAssertEqual(Phase.waiting.aged(seconds: 100000), .waiting)
        XCTAssertEqual(Reader.antigravityPhase("CASCADE_RUN_STATUS_IDLE", unfinished: true, killed: false), .unknown)
        XCTAssertEqual(Reader.antigravityPhase("FUTURE", unfinished: false, killed: false), .unknown)
        XCTAssertEqual(Reader.codexPhase("newValue"), .unknown)
    }

    func testAntigravityCopiesAndInvalidParentCycles() {
        let key = "ACE5E7D6-3828-47B0-9196-123456789ABC"
        let copy = Agent(key: key, source: .app, phase: .busy, updated: clock)
        let main = Agent(key: key.lowercased(), source: .cli, phase: .waiting, updated: clock, title: "Task")
        let child = agent(4, .busy, 0, .ide, parent: key)
        let snapshot = Snapshot([copy, main, child])
        XCTAssertEqual(snapshot.agents.count, 2)
        XCTAssertEqual(snapshot.waiting, 1)
        XCTAssertEqual(snapshot.agents.first(where: \.isChild)?.title, "Task · 协作 01")
        let cycle = Snapshot([agent(1, .busy, parent: "s2"), agent(2, .busy, parent: "s1"),
                              agent(3, .busy, parent: "s3")])
        XCTAssertEqual(cycle.count(.main), 2)
        XCTAssertEqual(cycle.count(.collaboration), 1)
        var seats = Seating()
        seats.update(cycle, now: clock)
        XCTAssertEqual(seats.seats.compactMap { $0 }.count, 2)
    }
}
