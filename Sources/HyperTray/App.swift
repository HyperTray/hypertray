import SwiftUI
import AppKit
import Sparkle

@MainActor final class Store: ObservableObject {
    @Published var automations: [Automation] = []
    @Published var results: [UUID: ResultState] = [:]
    @Published var history = History()
    @Published var selected: UUID?
    @Published var message = ""
    private var items: [UUID: NSStatusItem] = [:]
    private var popoverHandlers: [UUID: StatusPopoverHandler] = [:]
    private var statusMenus: [UUID: MonitorStatusMenuProvider] = [:]
    fileprivate var scriptActions: [UUID: ScriptActions] = [:]
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var scheduled: [UUID: Automation] = [:]
    private var retiring: [UUID: Task<Void, Never>] = [:]
    private var retirementTokens: [UUID: UUID] = [:]
    private let scheduleStart = ProcessInfo.processInfo.systemUptime
    private let repository: ConfigurationRepository
    private var configTimer: Timer?
    var configurationURL: URL { repository.file }
    init() {
        let dir = ProcessInfo.processInfo.environment["HYPERTRAY_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("HyperTray", isDirectory: true)
        repository = ConfigurationRepository(file: dir.appendingPathComponent("automations.json"))
        do {
            automations = try repository.load()
            do {
                let migration = try LegacyAutomationMigration.importNewAutomations(from: LegacyAutomationMigration.sourceFile, current: automations, into: repository)
                automations = migration.automations
                if migration.added > 0 {
                    message = "Imported \(migration.added) automation(s) from your previous setup. They are paused; review them before enabling."
                }
            } catch {
                message = "Could not import automations from your previous setup: \(error.localizedDescription). Your current configuration has not been changed."
            }
        } catch { message = "Could not read saved automations: \(error.localizedDescription). Your existing file has not been changed." }
        refresh()
        configTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reloadExternalChanges() }
        }
    }
    private func reloadExternalChanges() {
        do {
            let loaded = try repository.loadIfChanged()
            if message.hasPrefix("Could not reload configuration:") { message = "" }
            guard let updated = loaded else { return }
            automations = updated
            history.retainMonitoredTargets(updated)
            if let selected, !updated.contains(where: { $0.id == selected }) { self.selected = nil }
            refresh()
        } catch { message = "Could not reload configuration: \(error.localizedDescription). The last valid configuration remains active." }
    }
    @discardableResult func saveAutomation(_ automation: Automation, expecting original: Automation? = nil) -> Bool {
        var updated = automations
        if let original, updated.first(where: { $0.id == original.id }) != original {
            message = "This automation changed in the configuration file. Reopen it to review the latest version before saving."
            return false
        }
        if let index = updated.firstIndex(where: { $0.id == automation.id }) { updated[index] = automation }
        else { updated.append(automation) }
        do { try commit(updated); return true }
        catch { message = "Could not save: \(error.localizedDescription)"; return false }
    }
    func delete(_ id: UUID) {
        do {
            try commit(automations.filter { $0.id != id })
            selected = nil
        } catch { message = "Could not delete: \(error.localizedDescription)" }
    }
    private func commit(_ updated: [Automation]) throws {
        try repository.save(updated)
        automations = updated
        history.retainMonitoredTargets(updated)
        message = ""
        refresh()
    }
    func refresh() {
        var desired: [UUID: Automation] = [:]
        for automation in automations where automation.enabled { desired[automation.id] = automation }
        let diff = ScheduleDiff(current: scheduled, desired: desired)
        for id in diff.removed.union(diff.changed) {
            // Manual refresh clears scheduled first and keeps in-flight actions.
            if scheduled[id] != nil { scriptActions.removeValue(forKey: id)?.invalidate() }
            retireMonitor(id)
            popoverHandlers.removeValue(forKey: id)?.popover.close()
            statusMenus.removeValue(forKey: id)
            if let item = items.removeValue(forKey: id) { NSStatusBar.system.removeStatusItem(item) }
            results.removeValue(forKey: id)
            scheduled.removeValue(forKey: id)
        }
        for automation in automations where diff.changed.contains(automation.id) && desired[automation.id] != nil {
            let id = automation.id
            // A duplicate ID in a damaged store cannot start two monitors.
            guard scheduled[id] == nil, desired[id] == automation else { continue }
            scheduled[id] = automation
            if automation.kind == .script, scriptActions[id] == nil {
                scriptActions[id] = ScriptActions(paths: automation.scriptActions ?? [:], variables: automation.plugin?.environment ?? [:])
            }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength); items[id] = item
            if automation.kind == .usb || automation.kind == .script {
                let provider = MonitorStatusMenuProvider(store: self, id: id)
                statusMenus[id] = provider
                let menu = NSMenu()
                menu.autoenablesItems = false
                menu.delegate = provider
                item.menu = menu
            } else if automation.kind == .ping || automation.kind == .sites {
                let handler = StatusPopoverHandler(store: self, id: id)
                popoverHandlers[id] = handler
                item.button?.target = handler; item.button?.action = #selector(StatusPopoverHandler.toggle(_:))
                item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            update(automation, ResultState())
            let previous = retiring.removeValue(forKey: id)
            retirementTokens.removeValue(forKey: id)
            tasks[id] = Task { [weak self] in
                // Let the old check stop before running its replacement.
                if let previous { await previous.value }
                while !Task.isCancelled {
                    let started = ProcessInfo.processInfo.systemUptime
                    let worker = Task.detached { await Monitor.check(automation) }
                    let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
                    guard !Task.isCancelled, let self else { return }
                    self.scriptActions[id]?.update(result.scriptMenu?.actions ?? [])
                    self.results[id] = result
                    if automation.kind == .ping { self.history.recordPing(host: automation.host, milliseconds: result.pingMilliseconds, probeID: result.pingProbeID) }
                    if automation.kind == .sites { self.history.recordSites(result.siteChecks) }
                    self.update(automation, result)
                    let now = ProcessInfo.processInfo.systemUptime
                    let delay: Double
                    if automation.kind == .ping || automation.kind == .sites {
                        delay = ScheduleDiff.alignedDelay(interval: automation.interval, kind: automation.kind, elapsedSinceStart: now - self.scheduleStart)
                    } else {
                        delay = ScheduleDiff.delay(interval: automation.interval, kind: automation.kind, elapsed: now - started)
                    }
                    try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                }
            }
        }
    }
    private func retireMonitor(_ id: UUID) {
        guard let task = tasks.removeValue(forKey: id) else { return }
        task.cancel()
        retiring[id] = task
        let token = UUID()
        retirementTokens[id] = token
        Task { [weak self] in
            await task.value
            guard let self, self.retirementTokens[id] == token else { return }
            self.retiring.removeValue(forKey: id)
            self.retirementTokens.removeValue(forKey: id)
        }
    }
    func refreshNow() {
        Task {
            await Monitor.invalidateProbeCache()
            restartMonitors()
        }
    }
    private func restartMonitors() {
        for id in Array(scheduled.keys) {
            retireMonitor(id)
            popoverHandlers.removeValue(forKey: id)?.popover.close()
            statusMenus.removeValue(forKey: id)
            if let item = items.removeValue(forKey: id) { NSStatusBar.system.removeStatusItem(item) }
            scheduled.removeValue(forKey: id)
        }
        refresh()
    }
    func openAutomation(_ id: UUID) {
        guard automations.contains(where: { $0.id == id }) else { return }
        selected = id
        (NSApp.delegate as? AppDelegate)?.showWindow()
    }
    func pauseAutomation(_ id: UUID) {
        guard var automation = automations.first(where: { $0.id == id }) else { return }
        automation.enabled = false
        saveAutomation(automation)
    }
    func update(_ a: Automation, _ result: ResultState) {
        guard let item = items[a.id], let button = item.button else { return }
        let presentation = TrayPresentation.make(automation: a, result: result)
        let symbol = presentation.icon.flatMap { Lucide.statusImage($0, color: presentation.tint.map { NSColor(hex: $0) }) }
        button.image = symbol
        button.contentTintColor = nil
        let statusTitle = presentation.title.isEmpty ? "" : (symbol == nil ? presentation.title : " " + presentation.title)
        button.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        if a.plugin?.xbar == true, let tint = presentation.tint {
            button.attributedTitle = NSAttributedString(string: statusTitle, attributes: [.foregroundColor: NSColor(hex: tint)])
        } else {
            button.title = statusTitle
        }
        button.toolTip = "\(a.name) — \(result.summary ?? result.detail)"
        if a.kind == .usb || a.kind == .script { return }
        guard a.kind != .ping && a.kind != .sites else { return }
        let menu = NSMenu(); let title = NSMenuItem(title: a.name, action: nil, keyEquivalent: ""); title.isEnabled = false; menu.addItem(title)
        for line in result.detail.components(separatedBy: .newlines) { let row = NSMenuItem(title: line, action: nil, keyEquivalent: ""); row.isEnabled = false; menu.addItem(row) }
        menu.addItem(.separator()); let open = NSMenuItem(title: "Open HyperTray", action: #selector(AppDelegate.showWindow), keyEquivalent: ""); open.target = NSApp.delegate; menu.addItem(open)
        item.menu = menu
    }
}

/// USB and script status use AppKit's native status-item menu. The system owns its
/// presentation, which keeps it in the active full-screen Space.
@MainActor final class MonitorStatusMenuProvider: NSObject, NSMenuDelegate {
    private weak var store: Store?
    private let id: UUID

    init(store: Store, id: UUID) {
        self.store = store
        self.id = id
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let store, let automation = store.automations.first(where: { $0.id == id }) else { return }

        if automation.kind == .script {
            Self.scriptItems(automation: automation, result: store.results[id], actions: store.scriptActions[id]).forEach { menu.addItem($0) }
        } else {
            addUSBCard(to: menu, store: store, automation: automation)
        }

        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open HyperTray", action: #selector(AppDelegate.showWindow), keyEquivalent: "")
        open.target = NSApp.delegate
        open.isEnabled = true
        menu.addItem(open)
    }

    private func addUSBCard(to menu: NSMenu, store: Store, automation: Automation) {
        let checks = store.results[id]?.deviceChecks ?? []
        let content = USBStatusMenuContent(id: id).environmentObject(store)
            .frame(width: 320)
            .fixedSize(horizontal: false, vertical: true)
        let hostedView = NSHostingView(rootView: content)
        hostedView.sizingOptions = []
        let rowHeight: CGFloat = checks.isEmpty ? 58 : CGFloat(checks.count * 30 + max(0, checks.count - 1) * 6)
        let minimumHeight = 44 + 12 + rowHeight + 36
        hostedView.frame = NSRect(origin: .zero, size: NSSize(width: 320, height: max(hostedView.fittingSize.height, minimumHeight)))
        let card = NSMenuItem(title: automation.name, action: nil, keyEquivalent: "")
        card.view = hostedView
        menu.addItem(card)
    }

    static func scriptItems(automation: Automation, result: ResultState?, actions: ScriptActions? = nil) -> [NSMenuItem] {
        let content = result?.scriptMenu
        let summary = result?.summary ?? (automation.scriptPath.isEmpty ? "No script selected" : "Waiting for first run…")
        var items = [hostedItem(title: automation.name, view: ScriptMenuHeader(
            name: automation.name, summary: content == nil ? summary : content?.text
        ))]
        if let actions {
            for action in actions.available {
                items.append(hostedItem(title: action.title, view: ScriptActionButton(actions: actions, action: action)))
            }
        }
        if actions?.available.isEmpty == false, content?.items?.isEmpty == false {
            items.append(.separator())
        }
        let openedAt = Date()
        for item in content?.items ?? [] {
            items.append(hostedItem(title: item.title, view: ScriptMenuRow(item: item, openedAt: openedAt)))
        }
        return items
    }

    private static func hostedItem<Content: View>(title: String, view: Content) -> NSMenuItem {
        let hosted = NSHostingView(rootView: view)
        hosted.frame = NSRect(origin: .zero, size: hosted.fittingSize)
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.view = hosted
        return item
    }
}

struct ScriptMenuHeader: View {
    let name: String
    let summary: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.headline).lineLimit(1)
            if let summary {
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(5)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: 336, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct ScriptMenuRow: View {
    let item: ScriptMenuContent.Item
    let openedAt: Date

    var body: some View {
        HStack(spacing: 8) {
            if let icon = item.icon {
                Glyph(name: icon, size: 15).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 8) {
                    Text(item.title).font(.callout).lineLimit(1)
                    if let time = Self.timeLabel(item.timestamp, relativeTo: openedAt) {
                        Spacer(minLength: 0)
                        Text(time).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1).layoutPriority(1)
                    }
                }
                if let detail = item.detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 336, height: 34, alignment: .leading)
    }

    static func timeLabel(_ timestamp: String?, relativeTo now: Date, locale: Locale = .current) -> String? {
        guard let timestamp else { return nil }
        let seconds = Date.ISO8601FormatStyle()
        let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        guard let date = (try? fractional.parse(timestamp)) ?? (try? seconds.parse(timestamp)) else { return nil }
        if abs(now.timeIntervalSince(date)) >= 7 * 24 * 60 * 60 {
            return date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
        }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.unitsStyle = .full
        return formatter.localizedString(for: date, relativeTo: now)
    }
}
extension JSONEncoder { static var pretty: JSONEncoder { let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]; return encoder } }
extension NSColor { convenience init(hex: String) { let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")); let n = UInt64(s, radix: 16) ?? 0x8e8e93; self.init(srgbRed: CGFloat((n >> 16) & 255)/255, green: CGFloat((n >> 8) & 255)/255, blue: CGFloat(n & 255)/255, alpha: 1) } }

@main struct HyperTrayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject var store = Store()
    @AppStorage("appearance") private var appearance = AppearanceChoice.system.rawValue
    private var colorScheme: ColorScheme? { (AppearanceChoice(rawValue: appearance) ?? .system).colorScheme }
    var body: some Scene {
        WindowGroup("HyperTray") { MainView().environmentObject(store).frame(minWidth: 760, minHeight: 520).preferredColorScheme(colorScheme) }
            .windowToolbarStyle(.unified(showsTitle: false))
            .defaultSize(width: 1050, height: 740)
            .commands {
                CommandGroup(replacing: .newItem) {}
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") {
                        NSApp.sendAction(#selector(AppDelegate.checkForUpdates(_:)), to: NSApp.delegate, from: nil)
                    }
                }
            }
        Settings { SettingsView().preferredColorScheme(colorScheme) }
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var updaterController: SPUStandardUpdaterController?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    @MainActor func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let pending = ScriptActions.cancelAll()
        guard !pending.isEmpty else { return .terminateNow }
        Task {
            for worker in pending { await worker.value }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }
    @objc func checkForUpdates(_ sender: Any?) { updaterController?.checkForUpdates(sender) }
    @objc func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        let window = NSApp.windows.first { $0.title == "HyperTray" && $0.canBecomeKey } ?? NSApp.windows.first { $0.canBecomeKey }
        window?.makeKeyAndOrderFront(nil)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { if !flag { showWindow() }; return true }
}

@MainActor final class StatusPopoverHandler: NSObject {
    let popover = NSPopover()
    private weak var store: Store?
    private let id: UUID
    init(store: Store, id: UUID) {
        self.store = store
        self.id = id
        super.init()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: StatusPopover(id: id).environmentObject(store))
    }
    @objc func toggle(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            popover.performClose(sender)
            contextMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
            return
        }
        if popover.isShown { popover.performClose(sender) }
        else { StatusPopoverWindowConfigurator.show(popover, from: sender) }
    }
    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        guard let store, let automation = store.automations.first(where: { $0.id == id }) else { return menu }
        let heading = NSMenuItem(title: automation.name, action: nil, keyEquivalent: "")
        heading.isEnabled = false; menu.addItem(heading)
        menu.addItem(.separator())
        let detail = store.results[id]?.detail ?? "Waiting for first check"
        for line in detail.components(separatedBy: .newlines) where !line.isEmpty {
            let item = NSMenuItem(title: line, action: nil, keyEquivalent: "")
            item.isEnabled = false; menu.addItem(item)
        }
        menu.addItem(.separator())
        let detailTitle: String
        switch automation.kind {
        case .ping: detailTitle = "Open latency graph (15 min)"
        case .sites: detailTitle = "Open uptime details"
        case .usb: detailTitle = "Open device list"
        default: detailTitle = "Open in HyperTray"
        }
        addItem(detailTitle, action: #selector(openAutomation), to: menu)
        addItem("Open in HyperTray", action: #selector(openAutomation), to: menu)
        addItem("Refresh Now", action: #selector(refreshNow), to: menu)
        addItem("Pause", action: #selector(pauseAutomation), to: menu)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit HyperTray", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp; menu.addItem(quit)
        return menu
    }
    private func addItem(_ title: String, action: Selector, to menu: NSMenu) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self; menu.addItem(item)
    }
    @objc private func openAutomation() { store?.openAutomation(id) }
    @objc private func refreshNow() { store?.refreshNow() }
    @objc private func pauseAutomation() { store?.pauseAutomation(id) }
}
