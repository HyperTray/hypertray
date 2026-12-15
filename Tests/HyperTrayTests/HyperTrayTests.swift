import XCTest
import SwiftUI
@testable import HyperTray

final class HyperTrayTests: XCTestCase {
    @MainActor func testStatusPopoverJoinsFullScreenSpaces() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        let observer = StatusPopoverWindowConfigurator.WindowObserver(frame: .zero)
        window.contentView?.addSubview(observer)
        XCTAssertTrue(window.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(window.collectionBehavior.contains(.canJoinAllApplications))
        XCTAssertTrue(window.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenPrimary))
        XCTAssertEqual(window.level, .popUpMenu)
        observer.removeFromSuperview()
    }
    @MainActor func testPopoverAppliesWindowBehaviorWhenShown() throws {
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 100, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
        let anchor = NSButton(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        window.contentView?.addSubview(anchor)
        window.orderFront(nil)
        let popover = NSPopover()
        let controller = NSHostingController(rootView: Text("Test").background(StatusPopoverWindowConfigurator()))
        popover.contentViewController = controller
        defer { popover.close(); window.orderOut(nil) }
        StatusPopoverWindowConfigurator.show(popover, from: anchor)
        let popupWindow = try XCTUnwrap(controller.view.window)
        XCTAssertTrue(popover.isShown)
        XCTAssertTrue(popupWindow.collectionBehavior.contains(.canJoinAllApplications))
        XCTAssertTrue(popupWindow.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertEqual(popupWindow.level, .popUpMenu)
    }
    @MainActor func testScriptMenuHeaderHasUsableSize() {
        let view = NSHostingView(rootView: ScriptMenuHeader(name: "Weather", summary: "Output: 21 °C"))
        XCTAssertEqual(view.fittingSize.width, 336)
        XCTAssertGreaterThan(view.fittingSize.height, 20)
    }
    @MainActor func testScriptMenuCreatesAnItemForEachLogEntry() throws {
        let rows = (1...15).map { index in
            index.isMultiple(of: 2)
                ? ["title": "Entry \(index)"]
                : ["title": "Entry \(index)", "detail": String(repeating: "A long reference ", count: 15),
                   "timestamp": "2026-12-06T10:00:00.001Z", "icon": "clock"]
        }
        let data = try JSONSerialization.data(withJSONObject: ["icon": "list", "menu": ["items": rows]])
        let output = try ScriptOutput.parse(data)
        let automation = Automation(kind: .script)
        let items = MonitorStatusMenuProvider.scriptItems(automation: automation, result: ResultState(scriptMenu: output.menu))
        XCTAssertEqual(items.map(\.title), [automation.name] + (1...15).map { "Entry \($0)" })
        XCTAssertEqual(items.dropFirst().compactMap { $0.view?.frame.height }, Array(repeating: 34, count: 15))
    }
    @MainActor func testScriptMenuFormatsRecentAndOlderTimestamps() throws {
        let now = try Date.ISO8601FormatStyle().parse("2026-12-06T12:00:00Z")
        let locale = Locale(identifier: "en_US")
        XCTAssertEqual(ScriptMenuRow.timeLabel("2026-12-06T11:55:00.000Z", relativeTo: now, locale: locale), "5 minutes ago")
        XCTAssertEqual(ScriptMenuRow.timeLabel("2026-12-06T11:50:00Z", relativeTo: now, locale: locale), "10 minutes ago")
        XCTAssertEqual(ScriptMenuRow.timeLabel("2026-11-29T12:00:00Z", relativeTo: now, locale: locale), "Nov 29, 2026")
        XCTAssertNil(ScriptMenuRow.timeLabel("invalid", relativeTo: now, locale: locale))
    }
    func testScriptMenuKeepsUsefulRowsAndCapsTheirNumber() throws {
        let rows = [["title": " "]] + (1...35).map { ["title": "Entry \($0)", "detail": "  More  "] }
        let data = try JSONSerialization.data(withJSONObject: ["text": "OK", "menu": ["text": "  Recent activity  ", "items": rows]])
        let menu = try XCTUnwrap(ScriptOutput.parse(data).menu)
        XCTAssertEqual(menu.text, "Recent activity")
        XCTAssertEqual(menu.items?.count, 30)
        XCTAssertEqual(menu.items?.first?.title, "Entry 1")
        XCTAssertEqual(menu.items?.first?.detail, "More")
        XCTAssertNil(try ScriptOutput.parse(Data(#"{"text":"OK","menu":{"text":" ","items":[]}}"#.utf8)).menu)
    }
    func testScriptOutputTruncatesTextAndPreservesFields() throws {
        let output = try ScriptOutput.parse(Data(##"{"text":" 123456789012 ","icon":"globe","icon_color":"#abcdef"}"##.utf8))
        XCTAssertEqual(output.text, "1234567890")
        XCTAssertEqual(output.icon, "globe")
        XCTAssertEqual(output.iconColor, "#ABCDEF")
    }
    func testScriptOutputRejectsEmptyAndWrongTypes() {
        XCTAssertThrowsError(try ScriptOutput.parse(Data(#"{"text":"  "}"#.utf8)))
        XCTAssertThrowsError(try ScriptOutput.parse(Data(#"{"text":42}"#.utf8)))
    }
    func testAutomationRoundTrips() throws {
        var automation = Automation(kind: .sites)
        automation.sites = "https://example.com\nhttps://example.org"
        let decoded = try JSONDecoder().decode(Automation.self, from: JSONEncoder().encode(automation))
        XCTAssertEqual(decoded, automation)
    }
    func testProcessTimeoutAndOutput() throws {
        XCTAssertEqual(try runProcess("/bin/echo", ["hello"]).trimmingCharacters(in: .whitespacesAndNewlines), "hello")
        XCTAssertThrowsError(try runProcess("/bin/sleep", ["2"], timeout: 0.1))
    }
    func testUSBRegistryParsesOnlyDeviceNodesAndUsesStableIdentity() throws {
        let tree: [String: Any] = ["IOObjectClass": "Root", "USB Product Name": "Not a device", "IORegistryEntryChildren": [
            ["IOObjectClass": "IOUSBHostDevice", "USB Product Name": "Camera", "USB Vendor Name": "Vendor", "idVendor": 1133, "idProduct": 42, "USB Serial Number": "serial", "locationID": 123],
            ["IOObjectClass": "IOUSBDevice", "kUSBProductString": "Keyboard", "idVendor": 12, "idProduct": 34, "locationID": 456],
            ["IOObjectClass": "Other", "USB Product Name": "Ignored"]
        ]]
        let data = try PropertyListSerialization.data(fromPropertyList: tree, format: .xml, options: 0)
        XCTAssertEqual(try USBScanner.parse(data), [USBDevice(id: "0x046d|0x002a|serial", name: "Camera", manufacturer: "Vendor"), USBDevice(id: "0x000c|0x0022|456", name: "Keyboard")])
    }
    func testProcessReportsStderrOnFailureEvenWithStdout() throws {
        XCTAssertThrowsError(try runProcess("/bin/bash", ["-c", "echo partial; echo useful-error >&2; exit 3"])) { error in
            XCTAssertTrue(error.localizedDescription.contains("useful-error"))
        }
        XCTAssertEqual(try runProcess("/bin/bash", ["-c", "echo ok; exit 3"], allowNonzeroWithOutput: true).trimmingCharacters(in: .whitespacesAndNewlines), "ok")
    }

    func testTimedOutProcessStopsItsChildren() throws {
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: marker) }
        XCTAssertThrowsError(try runProcess("/bin/bash", ["-c", "(sleep 1; printf done > \"$1\") & wait", "hypertray-test", marker.path], timeout: 0.2))
        Thread.sleep(forTimeInterval: 1.2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func testLiveUSBScanWhenRequested() throws {
        guard ProcessInfo.processInfo.environment["HYPERTRAY_TEST_LIVE_USB"] == "1" else { throw XCTSkip("Live USB registry access is opt-in") }
        let devices = try USBScanner.scan()
        XCTAssertEqual(Set(devices.map(\.id)).count, devices.count)
    }
    func testOlderAutomationWithoutUSBSelectionStillDecodes() throws {
        let a = Automation(kind: .usb)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(a)) as? [String: Any])
        object.removeValue(forKey: "selectedDevices")
        let loaded = try JSONDecoder().decode(Automation.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(loaded.selectedDevices)
    }

    func testHistoryWindowsAvailabilityAndUnreachablePing() throws {
        let now = Date(timeIntervalSince1970: 100_000)
        var history = History()
        history.recordPing(host: "one", milliseconds: 5, at: now.addingTimeInterval(-901))
        history.recordPing(host: "one", milliseconds: nil, at: now.addingTimeInterval(-30))
        history.recordPing(host: "one", milliseconds: 10, at: now)
        history.recordPing(host: "two", milliseconds: 20, at: now)
        let samples = history.pingSamples(host: "one", at: now)
        XCTAssertEqual(samples.count, 2)
        XCTAssertNil(samples[0].milliseconds)
        XCTAssertEqual(samples[1].milliseconds, 10)
        history.recordSites([SiteCheck(url: "a", ok: false)], at: now.addingTimeInterval(-86401))
        history.recordSites([SiteCheck(url: "a", ok: false), SiteCheck(url: "b", ok: true)], at: now.addingTimeInterval(-60))
        history.recordSites([SiteCheck(url: "a", ok: true)], at: now)
        XCTAssertEqual(history.availability(url: "a", at: now), 50)
        XCTAssertEqual(history.availability(url: "b", at: now), 100)
        XCTAssertNil(history.availability(url: "missing", at: now))
    }

    func testHistoryRetainsTargetsStillUsedByAnotherAutomation() {
        let now = Date()
        var history = History()
        history.recordPing(host: "shared", milliseconds: 10, at: now)
        history.recordPing(host: "removed", milliseconds: 20, at: now)
        history.recordSites([SiteCheck(url: "https://shared.example/", ok: true), SiteCheck(url: "https://removed.example/", ok: false)], at: now)
        var ping = Automation(kind: .ping); ping.host = "shared"; ping.enabled = false
        var site = Automation(kind: .sites); site.sites = "https://shared.example/"
        history.retainMonitoredTargets([ping, site])
        XCTAssertEqual(history.pingSamples(host: "shared", at: now).count, 1)
        XCTAssertTrue(history.pingSamples(host: "removed", at: now).isEmpty)
        XCTAssertEqual(history.availability(url: "https://shared.example/", at: now), 100)
        XCTAssertNil(history.availability(url: "https://removed.example/", at: now))
    }

    func testSharedProbesCoalesceAndRecordOnce() async {
        let shared = SharedProbe<Int>()
        let counter = SharedProbeCounter()
        let operation: @Sendable () async -> Int = {
            await counter.increment()
            try? await Task.sleep(nanoseconds: 100_000_000)
            return 42
        }
        async let a = shared.value(for: "target", operation: operation)
        async let b = shared.value(for: "target", operation: operation)
        let (first, second) = await (a, b)
        XCTAssertEqual(first.id, second.id)
        XCTAssertEqual(first.value, 42)
        let count = await counter.count
        XCTAssertEqual(count, 1)
        var history = History()
        history.recordPing(host: "target", milliseconds: 42, probeID: first.id)
        history.recordPing(host: "target", milliseconds: 42, probeID: second.id)
        XCTAssertEqual(history.pingSamples(host: "target").count, 1)
        let site = SiteCheck(url: "target", ok: true, probeID: first.id)
        history.recordSites([site]); history.recordSites([site])
        XCTAssertEqual(history.sites["target"]?.count, 1)
        await shared.invalidateCompleted()
        let refreshed = await shared.value(for: "target", operation: operation)
        XCTAssertNotEqual(first.id, refreshed.id)
        let refreshedCount = await counter.count
        XCTAssertEqual(refreshedCount, 2)
    }

    func testSharedProbeOneCancelledWaiterDoesNotCancelOther() async {
        let shared = SharedProbe<Int>()
        let operation: @Sendable () async -> Int = {
            do { try await Task.sleep(nanoseconds: 150_000_000); return 42 }
            catch { return -1 }
        }
        let first = Task { await shared.value(for: "target", operation: operation) }
        try? await Task.sleep(nanoseconds: 20_000_000)
        let second = Task { await shared.value(for: "target", operation: operation) }
        try? await Task.sleep(nanoseconds: 20_000_000)
        first.cancel()
        let result = await second.value
        XCTAssertEqual(result.value, 42)
        _ = await first.value
    }

    func testSharedProbeStopsWhenAllWaitersCancel() async {
        let shared = SharedProbe<Int>()
        let task = Task {
            await shared.value(for: "target") {
                do { try await Task.sleep(nanoseconds: 3_000_000_000); return 42 }
                catch { return -1 }
            }
        }
        try? await Task.sleep(nanoseconds: 40_000_000)
        let started = Date()
        task.cancel()
        let result = await task.value
        XCTAssertEqual(result.value, -1)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
        let next = await shared.value(for: "target") { 7 }
        XCTAssertEqual(next.value, 7)
        XCTAssertNotEqual(next.id, result.id)
    }

    func testBundledLucideLibraryIncludesOriginalNamesAndAliases() throws {
        XCTAssertGreaterThan(Lucide.names.count, 1800)
        XCTAssertNotNil(Lucide.image("webcam"))
        XCTAssertNotNil(Lucide.image("alarm-check"))
        XCTAssertNotNil(Lucide.image("bitcoin"))
        XCTAssertEqual(Lucide.search("  WEBCAM  "), ["webcam"])
        XCTAssertTrue(Lucide.search("not-a-real-icon-name").isEmpty)
        XCTAssertEqual(Lucide.canonical("cable.connector"), "usb")
    }

    func testStatusIconRetainsExplicitColorAndTemplateFallback() throws {
        let icon = try XCTUnwrap(Lucide.statusImage("sun", color: NSColor(hex: "#FF9500")))
        XCTAssertFalse(icon.isTemplate)
        XCTAssertEqual(icon.size, NSSize(width: 20, height: 20))
        let bitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(icon.tiffRepresentation)))
        var foundOrange = false
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.8 else { continue }
                if color.redComponent > 0.9 && color.greenComponent > 0.45 && color.greenComponent < 0.7 && color.blueComponent < 0.1 { foundOrange = true }
            }
        }
        XCTAssertTrue(foundOrange)
        let template = try XCTUnwrap(Lucide.statusImage("sun", color: nil))
        XCTAssertTrue(template.isTemplate)
        XCTAssertEqual(template.size, icon.size)
        let templateBitmap = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(template.tiffRepresentation)))
        XCTAssertEqual(templateBitmap.pixelsWide, bitmap.pixelsWide)
        XCTAssertEqual(templateBitmap.pixelsHigh, bitmap.pixelsHigh)
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                let tintedAlpha = try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent
                let templateAlpha = try XCTUnwrap(templateBitmap.colorAt(x: x, y: y)).alphaComponent
                XCTAssertEqual(templateAlpha, tintedAlpha, accuracy: 1 / 255)
            }
        }
    }

    func testOriginalScriptColorFormats() {
        XCTAssertEqual(normalizeScriptColor("#abc"), "#AABBCC")
        XCTAssertEqual(normalizeScriptColor("rgb(10, 20, 300)"), "#0A14FF")
        XCTAssertEqual(normalizeScriptColor("1,2,3"), "#010203")
        XCTAssertNil(normalizeScriptColor("not-a-color"))
    }

    func testTrayPresentationMatchesOriginalModes() {
        var usb = Automation(kind: .usb)
        usb.color = "#123456"; usb.offColor = "#654321"
        let partial = TrayPresentation.make(automation: usb, result: ResultState(level: .partial))
        XCTAssertEqual(partial.tint, "#FF9500")
        XCTAssertEqual(partial.title, "")
        XCTAssertEqual(TrayPresentation.make(automation: usb, result: ResultState(good: true, level: .all)).tint, "#123456")
        var badge = Automation(kind: .notifications); badge.badgeCounter = true
        let counter = TrayPresentation.make(automation: badge, result: ResultState(text: "0", summary: "clear"))
        XCTAssertNil(counter.icon); XCTAssertEqual(counter.title, "0")
        let script = Automation(kind: .script)
        let textOnly = TrayPresentation.make(automation: script, result: ResultState(text: "OK", good: true))
        XCTAssertNil(textOnly.icon); XCTAssertNil(textOnly.tint); XCTAssertEqual(textOnly.title, "OK")
        let failure = TrayPresentation.make(automation: script, result: ResultState(icon: "circle-x", color: "#FF3B30"))
        XCTAssertEqual(failure.icon, "circle-x"); XCTAssertEqual(failure.tint, "#FF3B30")
    }
    func testScriptMonitorDistinguishesInvalidOutputAndExecutionFailure() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("test.sh")
        var automation = Automation(kind: .script); automation.scriptPath = file.path
        try "echo not-json".write(to: file, atomically: true, encoding: .utf8)
        let invalid = await Monitor.check(automation)
        XCTAssertEqual(invalid.icon, "circle-alert"); XCTAssertEqual(invalid.color, "#FF9500")
        try "exit 3".write(to: file, atomically: true, encoding: .utf8)
        let failure = await Monitor.check(automation)
        XCTAssertEqual(failure.icon, "circle-x"); XCTAssertEqual(failure.color, "#FF3B30")
        try #"printf '%s' '{"text":"OK"}'"#.write(to: file, atomically: true, encoding: .utf8)
        let success = await Monitor.check(automation)
        XCTAssertEqual(success.text, "OK"); XCTAssertNil(success.icon)
        XCTAssertNil(success.scriptMenu)
        try #"printf '%s' '{"text":"OK","menu":{"text":"Backup complete","items":[{"title":"Mac mini"}]}}'"#.write(to: file, atomically: true, encoding: .utf8)
        let withMenu = await Monitor.check(automation)
        XCTAssertEqual(withMenu.scriptMenu?.text, "Backup complete")
        XCTAssertEqual(withMenu.scriptMenu?.items?.first?.title, "Mac mini")
    }

    func testProcessCancellationStopsCommand() {
        let start = Date()
        XCTAssertThrowsError(try runProcess("/bin/sleep", ["10"], shouldCancel: { true })) { error in
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 3)
    }

    func testProcessReceivesLargePromptThroughStandardInput() throws {
        let prompt = String(repeating: "HyperTray request\n", count: 6_000)
        XCTAssertEqual(try runProcess("/bin/cat", [], input: prompt), prompt)
    }

    func testLegacyAutomationImportPreservesConfigurationAndDoesNotOverwrite() throws {
        let pingID = UUID(), usbID = UUID(), scriptID = UUID(), sitesID = UUID(), unknownID = UUID()
        let json: [String: Any] = ["automations": [
            ["id": pingID.uuidString, "type": "ping", "name": "Latency", "enabled": true, "icon": "waves", "color": "#ABCDEF", "offColor": "#123456FF", "config": ["host": "example.com", "mode": "threshold", "thresholdMs": 150]],
            ["id": usbID.uuidString, "type": "usb", "name": "Camera", "config": ["selectedDevices": [["id": "usb-id", "name": "Camera"]]]],
            ["id": scriptID.uuidString, "type": "script", "name": "Weather", "config": ["scriptPath": "/tmp/weather.sh", "intervalSec": 45]],
            ["id": sitesID.uuidString, "type": "sites", "name": "Sites", "config": ["sites": [["url": "https://example.com"]]]],
            ["id": unknownID.uuidString, "type": "notifications", "config": [:]]
        ]]
        let plan = try LegacyAutomationImport.parse(JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(plan.automations.count, 4); XCTAssertEqual(plan.ignoredCount, 1)
        let ping = try XCTUnwrap(plan.automations.first { $0.id == pingID })
        XCTAssertTrue(ping.thresholdMode); XCTAssertEqual(ping.threshold, 150); XCTAssertEqual(ping.offColor, "#123456")
        XCTAssertEqual(plan.automations.first { $0.id == usbID }?.selectedDevices?.first?.id, "usb-id")
        XCTAssertEqual(plan.automations.first { $0.id == scriptID }?.scriptPath, "/tmp/weather.sh")
        XCTAssertEqual(plan.automations.first { $0.id == scriptID }?.interval, 45)
        XCTAssertEqual(plan.automations.first { $0.id == sitesID }?.sites, "https://example.com")
        var existing = ping; existing.name = "Keep my edits"
        let merged = LegacyAutomationImport.merge(existing: [existing], incoming: plan.automations, paused: true)
        XCTAssertEqual(merged.added, 3); XCTAssertEqual(merged.skipped, 1)
        XCTAssertEqual(merged.automations[0].name, "Keep my edits"); XCTAssertTrue(merged.automations[0].enabled)
        XCTAssertTrue(merged.automations.dropFirst().allSatisfy { !$0.enabled })
        XCTAssertEqual(LegacyAutomationImport.merge(existing: merged.automations, incoming: plan.automations, paused: false).added, 0)
    }
    func testLiveLegacyStoreWhenRequested() throws {
        guard let path = ProcessInfo.processInfo.environment["HYPERTRAY_TEST_LEGACY_STORE"] else { throw XCTSkip("Live legacy store access is opt-in") }
        let plan = try LegacyAutomationImport.parse(Data(contentsOf: URL(fileURLWithPath: path)))
        XCTAssertFalse(plan.automations.isEmpty)
    }

    func testScheduleDiffOnlyRestartsChangedAutomations() {
        let first = Automation(kind: .script)
        let second = Automation(kind: .ping)
        let current = [first.id: first, second.id: second]
        var renamed = second; renamed.name = "Updated"
        let plan = ScheduleDiff(current: current, desired: [first.id: first, renamed.id: renamed])
        XCTAssertEqual(plan.changed, [second.id]); XCTAssertTrue(plan.removed.isEmpty)
        let removed = ScheduleDiff(current: current, desired: [first.id: first])
        XCTAssertEqual(removed.removed, [second.id]); XCTAssertTrue(removed.changed.isEmpty)
        let unchanged = ScheduleDiff(current: current, desired: current)
        XCTAssertTrue(unchanged.changed.isEmpty); XCTAssertTrue(unchanged.removed.isEmpty)
    }

    func testPingAndSiteTicksAlignAcrossDifferentStartTimes() {
        let pingFirst = ScheduleDiff.alignedDelay(interval: 15, kind: .ping, elapsedSinceStart: 2)
        let pingLater = ScheduleDiff.alignedDelay(interval: 15, kind: .ping, elapsedSinceStart: 8)
        XCTAssertEqual(2 + pingFirst, 15)
        XCTAssertEqual(8 + pingLater, 15)
        XCTAssertEqual(ScheduleDiff.alignedDelay(interval: 30, kind: .sites, elapsedSinceStart: 31), 29)
        XCTAssertEqual(ScheduleDiff.alignedDelay(interval: 15, kind: .ping, elapsedSinceStart: 15), 15)
        XCTAssertEqual(ScheduleDiff.alignedDelay(interval: .nan, kind: .ping, elapsedSinceStart: 1), 3)
    }

    func testSiteInputNormalizesAndValidatesWebsites() throws {
        XCTAssertEqual(try SiteInput.normalize([" example.com ", "https://example.com/", "http://example.org/path", " "]), ["https://example.com/", "http://example.org/path"])
        XCTAssertThrowsError(try SiteInput.normalize(["ftp://example.com"]))
        XCTAssertThrowsError(try SiteInput.normalize(["https://bad host"]))
        XCTAssertThrowsError(try SiteInput.normalize(["."]))
        XCTAssertThrowsError(try SiteInput.normalize((1...7).map { "https://site\($0).example" }))
    }

    func testSiteDisplayLabelsMatchPopover() {
        XCTAssertEqual(SiteInput.displayLabel("https://example.com/"), "example.com")
        XCTAssertEqual(SiteInput.displayLabel("https://example.com:8443/a%20b?x=1"), "example.com:8443/a%20b")
        XCTAssertEqual(SiteInput.displayLabel("http://[::1]:8080/test"), "[::1]:8080/test")
        XCTAssertEqual(SiteInput.displayLabel("invalid"), "invalid")
    }

    func testSiteChecksRunConcurrentlyAndKeepInputOrder() async {
        let tracker = ProbeTracker()
        let results = await SiteProbe.check(["up.example", "down.example", "missing.example", "ftp://invalid.example"], fetch: { request in await tracker.respond(request) })
        XCTAssertEqual(results.map(\.check.url), ["up.example", "down.example", "missing.example", "ftp://invalid.example"])
        XCTAssertEqual(results.map(\.check.ok), [true, false, false, false])
        let maximum = await tracker.maximumActive
        let requests = await tracker.requests
        XCTAssertGreaterThan(maximum, 1)
        XCTAssertTrue(requests.allSatisfy { $0.httpMethod == "GET" && $0.value(forHTTPHeaderField: "User-Agent") == "HyperTray/1.0 (availability check)" && $0.timeoutInterval == 8 })
    }
    func testHeaderParserHandlesPartialRedirectAndInterimResponses() {
        var parser = HTTPHeaderParser()
        XCTAssertNil(parser.append(Data("HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 302 Found\r\nLoc".utf8)))
        XCTAssertNil(parser.append(Data("ation: /next\r\n\r\nHTTP/2 5".utf8)))
        XCTAssertEqual(parser.append(Data("03 Service Unavailable\r\nContent-Length: 0\r\n\r\n".utf8)), 503)
        var finalRedirect = HTTPHeaderParser()
        XCTAssertEqual(finalRedirect.append(Data("HTTP/1.1 304 Not Modified\r\n\r\n".utf8)), 304)
    }
    func testSchedulerAccountsForCheckDurationAndClampsInvalidIntervals() {
        XCTAssertEqual(ScheduleDiff.delay(interval: 30, kind: .sites, elapsed: 8), 22)
        XCTAssertEqual(ScheduleDiff.delay(interval: 30, kind: .sites, elapsed: 40), 0)
        XCTAssertEqual(ScheduleDiff.delay(interval: .nan, kind: .script, elapsed: 0), 30)
        XCTAssertEqual(ScheduleDiff.delay(interval: 100_000, kind: .ping, elapsed: 0), 86_400)
    }

    func testLocalHeaderProbeWhenRequested() async throws {
        guard let raw = ProcessInfo.processInfo.environment["HYPERTRAY_TEST_HTTP_URL"], let url = URL(string: raw) else { throw XCTSkip("Local HTTP test is opt-in") }
        let started = Date()
        let code = await HeaderProbe().fetch(URLRequest(url: url))
        XCTAssertEqual(code, 200)
        XCTAssertLessThan(Date().timeIntervalSince(started), 3)
        let redirect = url.appendingPathComponent("redirect")
        let redirectCode = await HeaderProbe().fetch(URLRequest(url: redirect))
        XCTAssertEqual(redirectCode, 503)
        let waiting = Task { await HeaderProbe().fetch(URLRequest(url: url.appendingPathComponent("stall"))) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        let cancelledAt = Date()
        waiting.cancel()
        let cancelled = await waiting.value
        XCTAssertNil(cancelled)
        XCTAssertLessThan(Date().timeIntervalSince(cancelledAt), 2)
    }

    func testUSBStatusPreservesLegacyNameSelectionsAlongsideDeviceIDs() {
        let available = [USBDevice(id: "one", name: "Camera"), USBDevice(id: "two", name: "Keyboard")]
        let checks = USBStatus.checks(available: available, selected: [USBDevice(id: "one", name: "Camera")], legacyNames: "Keyboard\n Missing \nkeyboard")
        XCTAssertEqual(checks.map(\.name), ["Camera", "Keyboard", "Missing"])
        XCTAssertEqual(checks.map(\.connected), [true, true, false])
    }

    func testUnreadableConfigurationCannotBeOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("automations.json")
        let damaged = Data("not valid JSON".utf8)
        try damaged.write(to: file)
        let repository = ConfigurationRepository(file: file)
        XCTAssertThrowsError(try repository.load())
        XCTAssertThrowsError(try repository.save([Automation(kind: .ping)]))
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }
    func testConfigurationDetectsExternalChanges() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("automations.json")
        let first = ConfigurationRepository(file: file), second = ConfigurationRepository(file: file)
        XCTAssertTrue(try first.load().isEmpty)
        let original = Automation(kind: .ping)
        try first.save([original])
        XCTAssertEqual(try second.load(), [original])
        var changed = original; changed.name = "Updated elsewhere"
        try second.save([changed])
        XCTAssertThrowsError(try first.save([]))
        XCTAssertEqual(try JSONDecoder().decode([Automation].self, from: Data(contentsOf: file)), [changed])
    }
    func testExternalConfigurationReloadPreservesLastGoodStateAndRecovers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("automations.json")
        let repository = ConfigurationRepository(file: file)
        XCTAssertTrue(try repository.load().isEmpty)
        let automation = Automation(kind: .ping)
        try JSONEncoder.pretty.encode([automation]).write(to: file, options: .atomic)
        XCTAssertEqual(try repository.loadIfChanged(), [automation])
        XCTAssertNil(try repository.loadIfChanged())
        try Data("[".utf8).write(to: file, options: .atomic)
        XCTAssertThrowsError(try repository.loadIfChanged())
        XCTAssertThrowsError(try repository.save([]))
        try JSONEncoder.pretty.encode([automation, automation]).write(to: file, options: .atomic)
        XCTAssertThrowsError(try repository.loadIfChanged())
        var modified = automation; modified.name = "Externally updated"
        try JSONEncoder.pretty.encode([modified]).write(to: file, options: .atomic)
        XCTAssertEqual(try repository.loadIfChanged(), [modified])
        try repository.save([modified])
    }
    func testSetupPromptContainsUsableCompleteExamples() throws {
        let file = URL(fileURLWithPath: "/tmp/HyperTray test/automations.json")
        let prompt = ConfigurationPrompt.make(file: file)
        XCTAssertTrue(prompt.contains(file.path))
        let start = try XCTUnwrap(prompt.range(of: "[\n"))
        let end = try XCTUnwrap(prompt.range(of: "\n]\n\nField details:", range: start.lowerBound..<prompt.endIndex))
        let examples = try JSONDecoder().decode([Automation].self, from: Data(prompt[start.lowerBound...prompt.index(after: end.lowerBound)].utf8))
        XCTAssertEqual(examples.map(\.kind), [.ping, .sites, .usb, .script])
        XCTAssertTrue(prompt.contains(".automations.lock"))
        XCTAssertTrue(prompt.contains("menu.actions"))
        XCTAssertTrue(examples.last?.scriptActions?["stamp"]?.hasSuffix("/HyperTrayScripts/stamp.sh") == true)
    }
    func testFailedConfigurationWriteCanBeRetried() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let parent = directory.appendingPathComponent("parent")
        let repository = ConfigurationRepository(file: parent.appendingPathComponent("automations.json"))
        XCTAssertTrue(try repository.load().isEmpty)
        try Data("blocker".utf8).write(to: parent)
        XCTAssertThrowsError(try repository.save([Automation(kind: .ping)]))
        try FileManager.default.removeItem(at: parent)
        let automation = Automation(kind: .ping)
        try repository.save([automation])
        XCTAssertEqual(try repository.load(), [automation])
    }

    func testAppearanceChoicesFollowSystemOrExplicitTheme() {
        XCTAssertNil(AppearanceChoice.system.colorScheme)
        XCTAssertEqual(AppearanceChoice.light.colorScheme, .light)
        XCTAssertEqual(AppearanceChoice.dark.colorScheme, .dark)
    }

}

private actor ProbeTracker {
    private var active = 0
    private(set) var maximumActive = 0
    private(set) var requests: [URLRequest] = []
    func respond(_ request: URLRequest) async -> Int? {
        active += 1
        maximumActive = max(maximumActive, active)
        requests.append(request)
        try? await Task.sleep(nanoseconds: 50_000_000)
        active -= 1
        switch request.url?.host { case "up.example": return 200; case "down.example": return 503; default: return nil }
    }
}

private actor SharedProbeCounter {
    private(set) var count = 0
    func increment() { count += 1 }
}
