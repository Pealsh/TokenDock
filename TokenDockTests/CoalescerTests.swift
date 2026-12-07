import XCTest
@testable import TokenDock

@MainActor
final class CoalescerTests: XCTestCase {
    func test_burst_runs_action_once() {
        var pending: [@MainActor () -> Void] = []
        var runs = 0
        let coalescer = Coalescer(schedule: { pending.append($0) }, action: { runs += 1 })

        for _ in 0..<5 { coalescer.setNeedsRun() }

        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(runs, 0)
        pending.forEach { $0() }
        XCTAssertEqual(runs, 1)
    }

    func test_can_run_again_after_flush() {
        var pending: [@MainActor () -> Void] = []
        var runs = 0
        let coalescer = Coalescer(schedule: { pending.append($0) }, action: { runs += 1 })

        coalescer.setNeedsRun()
        pending.removeFirst()()
        coalescer.setNeedsRun()
        coalescer.setNeedsRun()

        XCTAssertEqual(pending.count, 1)
        pending.removeFirst()()
        XCTAssertEqual(runs, 2)
    }

    func test_default_schedule_runs_on_next_main_turn() {
        var runs = 0
        let coalescer = Coalescer { runs += 1 }
        let done = expectation(description: "ran")

        coalescer.setNeedsRun()
        coalescer.setNeedsRun()
        XCTAssertEqual(runs, 0)
        DispatchQueue.main.async { done.fulfill() }

        wait(for: [done], timeout: 1)
        XCTAssertEqual(runs, 1)
    }
}
