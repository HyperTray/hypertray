import AppKit
import XCTest
@testable import HyperTray

final class ScriptOutputStressTests: XCTestCase {
    private func execute(_ script: String, timeout: TimeInterval = 5) throws -> ScriptActionStatus {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data(script.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return ScriptActionStatus.execute(path: url.path, timeout: timeout)
    }

    func testFloodBothStreamsAndKeepExitCode() throws {
        let flood = """
        printf 'status: Ready\\n'
        head -c 16777216 /dev/zero >&2 &
        head -c 16777216 /dev/zero
        wait
        """
        XCTAssertEqual(try execute(flood), .result("Ready"))
        let failure = try execute(flood + "\nprintf 'final error' >&2; exit 42")
        guard case .failure(let message) = failure else { return XCTFail("Expected failure") }
        XCTAssertTrue(message.contains("exit 42"))
        XCTAssertTrue(message.contains("final error"))
        XCTAssertLessThanOrEqual(message.count, 100)
        let verbose = try execute("printf '%4096s' x | tr ' ' x >&2; echo 'disk full' >&2; exit 9")
        guard case .failure(let detail) = verbose else { return XCTFail("Expected failure") }
        XCTAssertEqual(detail.count, 100)
        XCTAssertTrue(detail.contains("exit 9"))
        XCTAssertTrue(detail.hasSuffix("disk full"))
    }

    func testTimeoutAndCancellationWithContinuousOutput() throws {
        let started = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(try execute("yes noise >&2 & yes flood", timeout: 0.2), .failure("Command timed out."))
        XCTAssertThrowsError(try runProcess("/usr/bin/yes", ["spam"], shouldCancel: {
            ProcessInfo.processInfo.systemUptime - started > 0.35
        })) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 3)
    }

    func testMalformedMonitorAndBackgroundWriterDoNotHang() throws {
        XCTAssertThrowsError(try ScriptOutput.parse(Data(#"{"text":"OK","menu":{"actions":[}"#.utf8)))
        let start = ProcessInfo.processInfo.systemUptime
        XCTAssertEqual(try execute("sleep 2 & echo 'status: Ready'"), .result("Ready"))
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 1.5)
    }

    func testExactMonitorLimitAndOversizeRejection() throws {
        let size = 1_048_576
        XCTAssertEqual(try runProcess("/usr/bin/head", ["-c", String(size), "/dev/zero"]).utf8.count, size)
        XCTAssertThrowsError(try runProcess("/usr/bin/head", ["-c", String(size + 1), "/dev/zero"])) {
            XCTAssertEqual($0.localizedDescription, "Command output is too large.")
        }
    }

    func testLeadingWhitespaceDoesNotConsumeCharacterBudget() throws {
        let padded = String(repeating: " ", count: 10_000) + "OK"
        let data = try JSONSerialization.data(withJSONObject: ["text": padded])
        XCTAssertEqual(try ScriptOutput.parse(data).text, "OK")
    }

    @MainActor func testQuitStopsRunningAndRetiringActions() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let button = ScriptMenuContent.Action(id: "run", title: "Test")
        var monitors: [ScriptActions] = []
        for id in ["one", "two"] {
            let url = directory.appendingPathComponent(id)
            let script = #"echo $$ > "$0.pid"; sleep 10"#
            try Data(script.utf8).write(to: url)
            let actions = ScriptActions(paths: [button.id: url.path])
            monitors.append(actions)
            actions.update([button])
            actions.run(button)
        }
        defer { monitors.forEach { $0.invalidate() } }
        var pids: [Int32] = []
        for _ in 0..<100 {
            pids = ["one.pid", "two.pid"].compactMap { name in
                guard let text = try? String(contentsOf: directory.appendingPathComponent(name)) else { return nil }
                return Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if pids.count == 2 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(pids.count, 2)
        monitors[0].invalidate()
        let pending = ScriptActions.cancelAll()
        XCTAssertGreaterThanOrEqual(pending.count, 2)
        for worker in pending { await worker.value }
        for pid in pids { XCTAssertEqual(kill(pid, 0), -1) }
    }

    func testBinaryDataControlsAndCombiningMarks() throws {
        XCTAssertEqual(try execute(#"printf 'status: \033[31mReady\033[0m\r\nprivate'"#), .result("Ready"))
        XCTAssertEqual(try execute(#"printf 'status: a\000b\377\n'"#), .result("a b�"))
        let marks = "a" + String(repeating: "\u{0301}", count: 100_000)
        let data = try JSONSerialization.data(withJSONObject: [
            "text": marks, "menu": ["actions": [["id": "test", "title": marks]]]
        ])
        let parsed = try ScriptOutput.parse(data)
        XCTAssertEqual(parsed.text, "�")
        XCTAssertEqual(parsed.menu?.actions.first?.title, "�")
        XCTAssertEqual(ScriptMenuContent.clean("A\u{202E}B\nC", limit: 60), "A B C")
        XCTAssertNil(ScriptMenuContent.clean("\u{0}\u{1B}[32m\n", limit: 60))
    }

    @MainActor func testOversizedMenuStaysWithinRows() throws {
        let label = String(repeating: "界🧑🏽‍💻", count: 400)
        let buttons = (1...40).map { ["id": "id\($0)", "title": label] }
        let rows = Array(repeating: ["title": label, "detail": label], count: 31)
        let data = try JSONSerialization.data(withJSONObject: [
            "text": "OK", "menu": ["text": label, "actions": buttons, "items": rows]
        ])
        XCTAssertLessThan(data.count, 1_048_576)
        let menu = try XCTUnwrap(ScriptOutput.parse(data).menu)
        let actions = ScriptActions(paths: Dictionary(uniqueKeysWithValues: menu.actions.map { ($0.id, "/unused") }))
        actions.update(menu.actions)
        let items = MonitorStatusMenuProvider.scriptItems(automation: Automation(kind: .script),
                                                         result: ResultState(scriptMenu: menu), actions: actions)
        XCTAssertEqual(items.count, 1 + 8 + 1 + 30)
        for item in items where !item.isSeparatorItem {
            let view = try XCTUnwrap(item.view)
            XCTAssertEqual(view.frame.width, 336)
            XCTAssertLessThanOrEqual(view.frame.height, 130)
        }
    }
}
