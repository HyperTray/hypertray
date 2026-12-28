import XCTest

@testable import HyperTray

final class PluginTests: XCTestCase {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  override func tearDown() { try? FileManager.default.removeItem(at: root) }

  func testXbarInstallAndRun() async throws {
    let code = """
      #!/bin/sh
      # <bitbar.title>Clock</bitbar.title>
      # <xbar.var>string(VAR_ZONE="UTC"): Time zone</xbar.var>
      printf '%s | color=green\\n---\\nTime | shell=/bin/false\\n--Details\\n' "$VAR_ZONE"
      """
    let plugin = try Xbar.package(path: "Time/clock.5s.sh", data: Data(code.utf8))
    XCTAssertEqual(plugin.name, "Clock")
    XCTAssertEqual(plugin.interval, 30)
    XCTAssertEqual(plugin.parameters.first?.value, "UTC")
    let automation = try plugin.install(in: root)
    let result = await Monitor.check(automation)
    XCTAssertEqual(result.text, "UTC", result.detail)
    XCTAssertEqual(result.color, "#34C759")
    XCTAssertEqual(result.scriptMenu?.items?.map(\.title), ["Time", "↳ Details"])
    XCTAssertEqual(result.scriptMenu?.actions, [])
    XCTAssertEqual(
      try JSONDecoder().decode(Automation.self, from: JSONEncoder().encode(automation)), automation)
  }

  func testNativeInstallAndAction() async throws {
    let plugin = Plugin(
      id: "test", name: "Test", description: "", version: "1.0.0",
      entry: "run.sh", interval: 60, actions: ["check": "action.sh"],
      files: [
        "run.sh": #"printf '{"text":"%s"}' "$HT_MSG""#,
        "action.sh": #"echo "status: $HT_MSG""#,
      ],
      parameters: [.init(key: "HT_MSG", label: "Message", value: "$(exit 1)")])
    let first = try plugin.install(in: root)
    let second = try plugin.install(in: root)
    XCTAssertNotEqual(first.scriptPath, second.scriptPath)
    let result = await Monitor.check(first)
    XCTAssertEqual(result.text, "$(exit 1)", result.detail)
    let action = try XCTUnwrap(first.scriptActions?["check"])
    XCTAssertEqual(
      ScriptActionStatus.execute(path: action, variables: first.plugin!.environment),
      .result("$(exit 1)"))
  }

  func testInvalidPackages() throws {
    for name in ["../bad.sh", "/tmp/bad.sh", "a/b.sh"] {
      let plugin = Plugin(
        id: "test", name: "test", description: "", version: "1",
        entry: name, interval: 60, actions: [:], files: [name: "echo"], parameters: [])
      XCTAssertThrowsError(try plugin.install(in: root))
    }
    XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
    XCTAssertThrowsError(try Xbar.package(path: "a.sh", data: Data("echo test".utf8)))
    XCTAssertThrowsError(try Xbar.parse("---\nonly menu"))
    XCTAssertThrowsError(try PluginLibrary.Catalog(schema: 2, plugins: []).checked())
  }
}
