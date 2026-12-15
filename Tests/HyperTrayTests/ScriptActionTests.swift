import XCTest
import AppKit
import SwiftUI
@testable import HyperTray

final class ScriptActionTests: XCTestCase {
    typealias Action = ScriptMenuContent.Action
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func script(_ name: String, _ body: String) throws -> String {
        let file = directory.appendingPathComponent(name)
        try Data(body.utf8).write(to: file)
        return file.path
    }

    func testOptionalButtonsAreLossyAndBounded() throws {
        let json = #"""
        {"text":"OK","menu":{"items":[{"title":"History"}],"actions":[
          null,42,{"id":2},{"title":"x","command":"echo bad"},{"id":"../x","title":"x"},
          {"id":"x","title":" "},{"id":"ok_1-A","title":" One "},{"id":"ok_1-A","title":"Duplicate"}
        ]}}
        """#
        let menu = try XCTUnwrap(ScriptOutput.parse(Data(json.utf8)).menu)
        XCTAssertEqual(menu.items?.first?.title, "History")
        XCTAssertEqual(menu.actions, [Action(id: "ok_1-A", title: "One")])
        XCTAssertNil(try ScriptOutput.parse(Data(#"{"text":"OK","menu":{"actions":"bad"}}"#.utf8)).menu)
        let entries = (1...10).map { ["id": String($0), "title": String(repeating: "A", count: 100)] }
        let data = try JSONSerialization.data(withJSONObject: ["icon": "list", "menu": ["actions": entries]])
        let buttons = try XCTUnwrap(ScriptOutput.parse(data).menu?.actions)
        XCTAssertEqual(buttons.map(\.id), (1...8).map(String.init))
        XCTAssertEqual(buttons.first?.title.count, 60)
        XCTAssertFalse(Action.validID(String(repeating: "x", count: 65)))
    }

    func testDiskHistoryExamplePersistsOnlyFiveSamples() async throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("examples/disk-history.sh")
        let script = directory.appendingPathComponent("disk history.sh")
        try FileManager.default.copyItem(at: source, to: script)
        var monitor = Automation(kind: .script)
        monitor.scriptPath = script.path
        for run in 1...7 {
            let result = await Monitor.check(monitor)
            let rows = try XCTUnwrap(result.scriptMenu?.items)
            XCTAssertEqual(rows.count, min(run, 5))
            XCTAssertTrue(rows.allSatisfy { $0.timestamp.flatMap(ISO8601DateFormatter().date(from:)) != nil })
        }
    }

    func testExampleWithMonitor() async throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("examples/menu-actions")
        let demo = directory.appendingPathComponent("Demo folder")
        try FileManager.default.createDirectory(at: demo, withIntermediateDirectories: true)
        let ids = ["report", "disk", "toggle", "stamp", "timeout", "fail"]
        for file in (["status"] + ids).map({ $0 + ".sh" }) {
            try FileManager.default.copyItem(at: source.appendingPathComponent(file), to: demo.appendingPathComponent(file))
        }
        var monitor = Automation(kind: .script)
        monitor.scriptPath = demo.appendingPathComponent("status.sh").path
        let first = await Monitor.check(monitor)
        XCTAssertEqual(first.scriptMenu?.actions.map(\.id), ids)
        XCTAssertEqual(first.scriptMenu?.items?.first?.detail, "No clicks yet")
        XCTAssertEqual(ScriptActionStatus.execute(path: demo.appendingPathComponent("stamp.sh").path), .success)
        let toggle = demo.appendingPathComponent("toggle.sh").path
        XCTAssertEqual(ScriptActionStatus.execute(path: toggle), .result("Demo mode on"))
        XCTAssertEqual(ScriptActionStatus.execute(path: toggle), .result("Demo mode off"))
        guard case .result(let disk) = ScriptActionStatus.execute(path: demo.appendingPathComponent("disk.sh").path)
        else { return XCTFail("Missing disk status") }
        XCTAssertTrue(disk.hasSuffix("available on /"))
        let next = await Monitor.check(monitor)
        XCTAssertEqual(next.scriptMenu?.items?.first?.detail?.count, 19)
        XCTAssertEqual(ScriptActionStatus.execute(path: demo.appendingPathComponent("fail.sh").path),
                       .failure("Command failed (exit 7): Demo error"))
    }

    @MainActor func testCompletionWhileMenuTracksEvents() throws {
        let action = Action(id: "test", title: "Test")
        let actions = ScriptActions(paths: [action.id: try script("ok", "exit 0")])
        actions.update([action])
        actions.run(action)
        let deadline = Date().addingTimeInterval(2)
        while actions.statuses[action.id] == .running && Date() < deadline {
            RunLoop.main.run(mode: .eventTracking, before: Date().addingTimeInterval(0.02))
        }
        XCTAssertEqual(actions.statuses[action.id], .success)
    }

    @MainActor func testActionLayoutKeepsMenuSizeAcrossStates() {
        let statuses: [ScriptActionStatus?] = [nil, .running, .success, .result(String(repeating: "A", count: 80)), .failure(String(repeating: "Error ", count: 16))]
        for scheme in [ColorScheme.light, .dark] {
            for status in statuses {
                let button = Button {} label: {
                    ScriptActionLabel(title: String(repeating: "Long title ", count: 6), status: status)
                }.buttonStyle(ScriptActionStyle()).environment(\.colorScheme, scheme)
                XCTAssertEqual(NSHostingView(rootView: button).fittingSize, NSSize(width: 336, height: 42))
            }
        }
    }

    func testOldAndNewConfiguration() throws {
        var monitor = Automation(kind: .script)
        let old = try JSONEncoder().encode(monitor)
        XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("scriptActions"))
        XCTAssertNil(try JSONDecoder().decode(Automation.self, from: old).scriptActions)
        monitor.scriptActions = ["test": "/Users/me/my script.sh"]
        XCTAssertEqual(try JSONDecoder().decode(Automation.self, from: JSONEncoder().encode(monitor)), monitor)
    }

    func testOnlyExplicitSuccessfulFirstLineIsDisplayed() throws {
        func run(_ body: String) throws -> ScriptActionStatus {
            ScriptActionStatus.execute(path: try script("status", body))
        }
        XCTAssertEqual(try run("echo 'status:   Ready  ✅'; echo private"), .result("Ready ✅"))
        XCTAssertEqual(try run("echo private; echo 'status: hidden'"), .success)
        XCTAssertEqual(try run("echo 'status: '; echo private"), .success)
        XCTAssertEqual(try run("echo 'status: false'; exit 3"), .failure("Command failed (exit 3)."))
        XCTAssertEqual(try run("echo 'status: " + String(repeating: "x", count: 2000) + "'"),
                       .result(String(repeating: "x", count: 80)))
    }

    func testLiteralPathStrictExitAndTimeout() throws {
        let ok = try script("a ; exit 9.sh", "head -c 1200000 /dev/zero; exit 0")
        XCTAssertEqual(ScriptActionStatus.execute(path: ok), .success)
        let bad = try script("bad", "echo ignored; printf 'useful\\nerror ' >&2; printf '%200s' x >&2; exit 17")
        guard case .failure(let message) = ScriptActionStatus.execute(path: bad) else { return XCTFail() }
        XCTAssertTrue(message.contains("exit 17"))
        XCTAssertTrue(message.contains("useful error"))
        XCTAssertLessThanOrEqual(message.count, 100)
        let slow = try script("slow", "sleep 10")
        XCTAssertEqual(ScriptActionStatus.execute(path: slow, timeout: 0.1), .failure("Command timed out."))
        let link = directory.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: ok)
        for invalid in [link.path, directory.path, "-c", ok + "\0ignored", ok + ".missing"] {
            guard case .failure = ScriptActionStatus.execute(path: invalid) else { return XCTFail(invalid) }
        }
    }

    @MainActor func testBindingRebuildAndRepeatClicks() async throws {
        let json = #"""
        {"text":"OK","menu":{"items":[{"title":"History"}],"actions":[
            {"id":"unknown","title":"No"},{"id":"one","title":"Run","path":"/bin/false","command":"exit 5"},
            {"id":"two","title":"Other"}
        ]}}
        """#
        let menu = try XCTUnwrap(ScriptOutput.parse(Data(json.utf8)).menu)
        let path = try script("one", #"echo run >> "$0.log"; sleep 0.15"#)
        let actions = ScriptActions(paths: ["one": path, "two": try script("two", "exit 4")])
        actions.update(menu.actions)
        let monitor = Automation(kind: .script)
        let result = ResultState(scriptMenu: menu)
        let one = menu.actions[1], two = menu.actions[2]
        actions.run(menu.actions[0])
        XCTAssertTrue(actions.statuses.isEmpty)
        actions.run(one)
        actions.run(one)
        actions.run(two)
        XCTAssertEqual(actions.statuses, ["one": .running, "two": .running])
        actions.update([two, one])
        let rows = MonitorStatusMenuProvider.scriptItems(automation: monitor, result: result, actions: actions)
        XCTAssertEqual(rows.filter { !$0.isSeparatorItem }.map(\.title), [monitor.name, "Other", "Run", "History"])
        XCTAssertTrue(rows[3].isSeparatorItem)
        XCTAssertEqual(rows[1].view?.frame.size, NSSize(width: 336, height: 42))
        actions.run(one)
        for _ in 0..<150 where actions.statuses.values.contains(.running) {
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertEqual(actions.statuses["one"], .success)
        XCTAssertEqual(actions.statuses["two"], .failure("Command failed (exit 4)."))
        XCTAssertEqual(try String(contentsOfFile: path + ".log"), "run\n")
        actions.update([two])
        actions.run(one)
        XCTAssertNil(actions.statuses["one"])
        actions.run(two)
        XCTAssertEqual(actions.statuses["two"], .running)
        actions.invalidate()
        actions.run(two)
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertTrue(actions.statuses.isEmpty)
    }
}
