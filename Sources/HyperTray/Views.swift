import SwiftUI
import AppKit
import ApplicationServices

private let pageColor = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.06, green: 0.06, blue: 0.06, alpha: 1) : NSColor(srgbRed: 0.98, green: 0.98, blue: 0.98, alpha: 1)
})
private let panelColor = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(srgbRed: 0.09, green: 0.09, blue: 0.09, alpha: 1) : .white
})
private let palette = ["#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#00C7BE", "#30B0C7", "#32ADE6", "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#A2845E", "#8E8E93"]

struct MainView: View {
    @EnvironmentObject var store: Store
    @State private var creation: Automation?
    @State private var browsing = false
    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: 16)
            Divider()
            HStack(spacing: 0) {
            sidebar.frame(width: 200)
            Divider()
            VStack(spacing: 0) {
                if let draft = creation {
                    EditorView(automation: draft, result: nil, isNew: true, save: { updated, _ in
                        guard store.saveAutomation(updated) else { return false }
                        creation = nil; store.selected = nil; return true
                    }, back: { creation = nil }, delete: { creation = nil }).id(draft.id)
                } else if let id = store.selected, let automation = store.automations.first(where: { $0.id == id }) {
                    EditorView(automation: automation, result: store.results[id], isNew: false, save: { updated, original in
                        guard store.saveAutomation(updated, expecting: original) else { return false }
                        store.selected = nil; return true
                    }, back: { store.selected = nil }, delete: { store.delete(id) }).id(id)
                } else { HomeView(create: { beginCreation($0) }) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.background(pageColor)
        .sheet(isPresented: $browsing) { PluginBrowser() }
        .onChange(of: store.selected) { selection in if selection != nil { creation = nil } }
        .overlay(alignment: .bottom) { if !store.message.isEmpty { Text(store.message).foregroundStyle(.red).padding().background(.regularMaterial) } }
    }
    private func sidebarColor(_ automation: Automation) -> Color {
        guard automation.enabled else { return .secondary }
        if automation.kind == .script {
            return store.results[automation.id]?.color.map { Color(nsColor: NSColor(hex: $0)) } ?? .secondary
        }
        return Color(nsColor: NSColor(hex: automation.color))
    }
    private func beginCreation(_ kind: Kind) { store.selected = nil; creation = Automation(kind: kind) }
    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 40)
            if store.automations.isEmpty {
                VStack(alignment: .leading, spacing: 4) { Text("No automations").font(.callout.weight(.medium)); Text("Create one to drive a menu-bar icon.").font(.caption).foregroundStyle(.secondary) }.padding(16)
            }
            ScrollView {
                VStack(spacing: 3) {
                    ForEach(store.automations) { a in
                        let result = store.results[a.id]
                        Button { creation = nil; store.selected = a.id } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Glyph(name: a.kind == .script ? (result?.icon ?? "terminal") : a.icon, size: 16)
                                    .foregroundColor(sidebarColor(a))
                                    .padding(.top, 3)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(a.name)
                                        .multilineTextAlignment(.leading)
                                        .fixedSize(horizontal: false, vertical: true)
                                    HStack(spacing: 6) {
                                        Text(a.kind.shortLabel).foregroundStyle(.secondary).fixedSize()
                                        if a.enabled {
                                            Text("·").foregroundStyle(.secondary).accessibilityHidden(true)
                                            Text(result?.summary ?? result?.detail.components(separatedBy: "\n").first ?? "Waiting")
                                                .foregroundStyle(.secondary)
                                        } else {
                                            Text("Paused")
                                                .font(.caption2.weight(.medium))
                                                .fixedSize()
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 2)
                                                .background(.quaternary, in: Capsule())
                                        }
                                    }
                                    .font(.caption)
                                    .lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(store.selected == a.id ? Color.primary.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                        }.buttonStyle(.plain)
                    }
                }.padding(10)
            }
            Divider()
            Button { browsing = true } label: {
                Label("Community Plugins…", systemImage: "puzzlepiece.extension")
            }.buttonStyle(.plain).padding(14)
        }.background(panelColor)
    }
}
extension Kind {
    var shortLabel: String { switch self { case .usb: return "USB"; case .ping: return "Ping"; case .sites: return "Uptime"; case .script: return "Script"; case .notifications: return "Notifications" } }
    var cardTitle: String { switch self { case .usb: return "USB Device Monitor"; case .ping: return "Ping / Latency"; case .sites: return "Uptime Monitor"; case .script: return "Custom Script"; case .notifications: return "Notifications" } }
    var description: String { switch self { case .usb: return "Show connected USB devices in your menu bar."; case .ping: return "Monitor a host or service latency. See results at a glance."; case .sites: return "Check if a website or service is up. See results at a glance."; case .script: return "Run your own script and display its JSON output."; case .notifications: return "Mirror an app’s Dock badge in your menu bar." } }
    var tint: Color { switch self { case .usb: return .green; case .ping: return .cyan; case .sites: return .purple; case .script: return .orange; case .notifications: return .pink } }
}
struct HomeView: View {
    var create: (Kind) -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                VStack(spacing: 8) {
                    AnimatedLogo().frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 21)).accessibilityLabel("HyperTray")
                    Text("Create a new automation").font(.system(size: 25, weight: .bold))
                    Text("A tray automation drives a menu-bar icon from live system status. Choose a type to get started.").foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach([Kind.usb, .ping, .sites, .script], id: \.self) { kind in
                        VStack(alignment: .leading, spacing: 12) {
                            Button { create(kind) } label: {
                                VStack(alignment: .leading, spacing: 14) {
                                    HStack { Glyph(name: kind.symbol, size: 20).foregroundStyle(kind.tint).frame(width: 40, height: 40).background(kind.tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 9)); Spacer(); Glyph(name: "chevron-right", size: 16).foregroundStyle(.tertiary) }
                                    VStack(alignment: .leading, spacing: 3) { Text(kind.cardTitle).font(.headline); Text(kind.description).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if kind == .script {
                                CopySetupPromptButton().padding(10).background(Color.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                            }
                            Spacer(minLength: 0)
                        }.padding(16).frame(maxWidth: .infinity, minHeight: 145, alignment: .topLeading).background(panelColor, in: RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.12)))
                    }
                }
            }.frame(maxWidth: 672).padding(.horizontal, 32).padding(.vertical, 64).frame(maxWidth: .infinity)
        }
    }
}
struct EditorView: View {
    @EnvironmentObject private var store: Store
    let automation: Automation
    let result: ResultState?
    let isNew: Bool
    let save: (Automation, Automation) -> Bool
    let back: () -> Void
    let delete: () -> Void
    @State private var draft: Automation
    @State private var original: Automation
    @State private var showIcons = false
    @State private var confirmDelete = false
    @State private var siteRows: [SiteRow]
    @State private var validationMessage: String?
    @State private var availableUSB: [USBDevice] = []
    @State private var actionID = ""
    @State private var usbError = ""
    init(automation: Automation, result: ResultState?, isNew: Bool, save: @escaping (Automation, Automation) -> Bool, back: @escaping () -> Void, delete: @escaping () -> Void) {
        self.automation = automation; self.result = result; self.isNew = isNew; self.save = save; self.back = back; self.delete = delete; _draft = State(initialValue: automation); _original = State(initialValue: automation); _siteRows = State(initialValue: automation.sites.components(separatedBy: .newlines).filter { !$0.isEmpty }.map { SiteRow(value: $0) })
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button(action: back) { Glyph(name: "chevron-left", size: 18).padding(7).background(Circle().stroke(.primary.opacity(0.12))) }.buttonStyle(.plain).help("Automations")
                Text(isNew ? "New Automation" : "Edit Automation").font(.title3.weight(.semibold)); Spacer()
                Text("Enabled").foregroundStyle(.secondary); Toggle("Enabled", isOn: $draft.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                Button("Save") { saveDraft() }.buttonStyle(.bordered).controlSize(.large).clipShape(Capsule()).keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    HStack(spacing: 25) {
                        Glyph(name: previewIcon, size: 78).foregroundColor(previewColor).frame(width: 90, height: 90)
                        VStack(alignment: .leading, spacing: 7) {
                            HStack { Glyph(name: draft.kind.symbol, size: 15); Text(draft.kind.shortLabel) }.font(.caption).foregroundStyle(.secondary)
                            Text(draft.name).font(.title2.bold())
                            Text(previewSummary).font(.caption.weight(.semibold)).foregroundStyle(previewLevel == .all ? Color.green : (previewLevel == .partial ? Color.orange : Color.secondary)).padding(.horizontal, 8).padding(.vertical, 4).background(.primary.opacity(0.07), in: Capsule())
                        }
                    }
                    section("General") {
                        settingRow("Name") { TextField("Name", text: $draft.name).textFieldStyle(.roundedBorder).controlSize(.large).frame(maxWidth: 220) }
                        if draft.kind != .script {
                            Divider()
                            settingRow("Icon", subtitle: "Glyph shown in the menu bar.") { Button { showIcons = true } label: { HStack { Glyph(name: draft.icon, size: 17); Text("Choose icon…") } }.buttonStyle(.borderless) }
                            settingRow("On color", subtitle: "Fills the icon as the status becomes active.") { ColorSwatches(value: $draft.color, label: "On color") }
                            settingRow("Off color", subtitle: "Shown for the unfilled portion.") { ColorSwatches(value: $draft.offColor, label: "Off color") }
                        }
                    }
                    configuration
                    if !isNew {
                        section("Danger Zone") {
                            HStack { VStack(alignment: .leading, spacing: 4) { Text("Delete this automation"); Text("Removes its menu-bar icon and configuration.").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("Delete", role: .destructive) { confirmDelete = true } }
                        }
                    }
                }.frame(maxWidth: 630, alignment: .leading).padding(32).frame(maxWidth: .infinity)
            }
        }
        .task(id: draft.kind) {
            guard draft.kind == .usb else { return }
            while !Task.isCancelled {
                await scanUSB()
                try? await Task.sleep(nanoseconds: 4_000_000_000)
            }
        }
        .sheet(isPresented: $showIcons) { IconPicker(selection: $draft.icon) }
        .confirmationDialog("Delete this automation?", isPresented: $confirmDelete) { Button("Delete", role: .destructive, action: delete) }
        .alert("Check websites", isPresented: Binding(get: { validationMessage != nil }, set: { if !$0 { validationMessage = nil } })) { Button("OK") { validationMessage = nil } } message: { Text(validationMessage ?? "") }
    }
    private var previewLevel: StatusLevel {
        guard draft.enabled else { return .none }
        if draft.kind == .usb {
            let checks = USBStatus.checks(available: availableUSB, selected: draft.selectedDevices ?? [], legacyNames: draft.devices)
            let connected = checks.filter(\.connected).count
            return connected == 0 ? .none : (connected == checks.count ? .all : .partial)
        }
        return result?.level ?? .none
    }
    private var previewIcon: String {
        if !draft.enabled { return "pause" }
        if draft.kind == .script { return result?.icon.flatMap { Lucide.names.contains($0) ? $0 : nil } ?? "terminal" }
        return draft.icon
    }
    private var previewColor: Color {
        if !draft.enabled { return .secondary }
        if draft.kind == .script { return result?.color.map { Color(nsColor: NSColor(hex: $0)) } ?? .secondary }
        switch previewLevel { case .none: return Color(nsColor: NSColor(hex: draft.offColor)); case .partial: return .orange; case .all: return Color(nsColor: NSColor(hex: draft.color)) }
    }
    private var previewSummary: String {
        if !draft.enabled { return "Paused" }
        if draft.kind == .usb {
            let checks = USBStatus.checks(available: availableUSB, selected: draft.selectedDevices ?? [], legacyNames: draft.devices)
            return checks.isEmpty ? "No devices selected" : "\(checks.filter(\.connected).count)/\(checks.count) connected"
        }
        return isNew ? "Save to start monitoring" : (result?.summary ?? result?.detail.components(separatedBy: "\n").first ?? "Checking…")
    }
    private func saveDraft() {
        if let plugin = draft.plugin, !plugin.xbar, plugin.fields.contains(where: { $0.value.isEmpty }) {
            validationMessage = "Fill in all plugin settings."
            return
        }
        if draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { draft.name = automation.name }
        if draft.kind == .script { draft.interval = min(86_400, max(30, draft.interval.isFinite ? draft.interval : 60)) }
        if draft.kind == .ping {
            draft.threshold = min(10_000, max(10, draft.threshold.isFinite ? draft.threshold.rounded() : 200))
            let host = draft.host.trimmingCharacters(in: .whitespacesAndNewlines)
            draft.host = host.isEmpty ? "1.1.1.1" : host
        }
        if draft.kind == .sites {
            do {
                let normalized = try SiteInput.normalize(siteRows.map(\.value))
                draft.sites = normalized.joined(separator: "\n")
                siteRows = normalized.map { SiteRow(value: $0) }
            } catch { validationMessage = error.localizedDescription; return }
        }
        _ = save(draft, original)
    }
    private func section<Content: View>(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) { VStack(alignment: .leading, spacing: 4) { Text(title).font(.headline); if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) } }; VStack(spacing: 0, content: content).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(panelColor, in: RoundedRectangle(cornerRadius: 12)) }
    }
    private func settingRow<Content: View>(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 14) {
                settingLabel(title, subtitle: subtitle).frame(width: 160, alignment: .leading)
                Spacer(minLength: 0)
                content()
            }
            VStack(alignment: .leading, spacing: 10) { settingLabel(title, subtitle: subtitle); content() }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(.vertical, 12)
    }
    private func settingLabel(_ title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) { Text(title); if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) } }
    }
    @ViewBuilder private var configuration: some View {
        switch draft.kind {
        case .ping:
            section("Ping", subtitle: "Ping a host every \(Int(draft.interval.isFinite ? max(4, min(draft.interval, 86_400)) : 15)) seconds and show its reachability or latency.") {
                settingRow("Host", subtitle: "A hostname or IP address, e.g. 1.1.1.1 or example.com.") { TextField("1.1.1.1", text: $draft.host).textFieldStyle(.roundedBorder).controlSize(.large).frame(width: 220) }
                Divider()
                settingRow("Mode", subtitle: draft.thresholdMode ? "Light up the icon when latency is under the threshold." : "Show the round-trip time as text in the menu bar.") { Picker("Mode", selection: $draft.thresholdMode) { Text("Show ms").tag(false); Text("Below threshold").tag(true) }.labelsHidden().pickerStyle(.segmented).frame(width: 220) }
                if draft.thresholdMode { settingRow("Threshold (ms)", subtitle: "Latency at or below this counts as good.") { TextField("Threshold", value: $draft.threshold, format: .number).textFieldStyle(.roundedBorder).frame(width: 100) } }
            }
            if !isNew {
                section("Latency (last 15 minutes)") {
                    PingDetails(samples: store.history.pingSamples(host: automation.host), color: Color(nsColor: NSColor(hex: draft.color)), threshold: draft.thresholdMode ? draft.threshold : nil)
                }
            }
        case .sites:
            section("Websites (\(siteRows.count)/\(SiteInput.maximum))") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The icon shows how many of these sites respond.").font(.caption).foregroundStyle(.secondary)
                    if siteRows.isEmpty { Text("No sites added").font(.callout.weight(.medium)); Text("Add a website URL to start checking its availability.").font(.caption).foregroundStyle(.secondary) }
                    ForEach($siteRows) { $row in
                        HStack {
                            Glyph(name: "globe", size: 16).foregroundStyle(.secondary)
                            TextField("https://example.com", text: $row.value).textFieldStyle(.roundedBorder)
                            Button { siteRows.removeAll { $0.id == row.id } } label: { Glyph(name: "trash-2", size: 16) }.buttonStyle(.borderless).help("Remove website")
                        }
                    }
                    Button { siteRows.append(SiteRow(value: "")) } label: { HStack { Glyph(name: "plus", size: 14); Text("Add Site") } }.disabled(siteRows.count >= SiteInput.maximum)
                    if siteRows.count >= SiteInput.maximum { Text("Site limit reached.").font(.caption).foregroundStyle(.secondary) }
                }
            }
            if !isNew, let checks = result?.siteChecks, !checks.isEmpty {
                section("Uptime (last 24 hours)") {
                    VStack(spacing: 10) {
                        ForEach(checks) { check in
                            HStack {
                                Glyph(name: "globe", size: 16).foregroundStyle(check.ok ? Color.green : Color.secondary)
                                Text(check.url).lineLimit(1); Spacer()
                                Text(store.history.availability(url: check.url).map { String(format: "%.1f%%", $0) } ?? "—").monospacedDigit().foregroundStyle(.secondary)
                                Text(check.ok ? "Up" : "Down").font(.caption.weight(.semibold)).foregroundStyle(check.ok ? Color.green : Color.secondary)
                            }
                        }
                    }
                }
            }
        case .usb:
            section("Monitored Devices (\((draft.selectedDevices ?? []).count + USBStatus.legacyNames(draft.devices).count))") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("The icon turns on once every selected device is connected.").font(.caption).foregroundStyle(.secondary)
                    if (draft.selectedDevices ?? []).isEmpty && USBStatus.legacyNames(draft.devices).isEmpty {
                        Text("No devices monitored yet").font(.callout.weight(.medium))
                        Text("Select USB devices below.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(draft.selectedDevices ?? []) { device in
                        let connected = availableUSB.contains { $0.id == device.id }
                        HStack {
                            Glyph(name: "usb", size: 17).foregroundStyle(connected ? Color.green : Color.secondary)
                            Text(device.name); Spacer()
                            Text(connected ? "Connected" : "Disconnected").font(.caption.weight(.semibold)).foregroundStyle(connected ? Color.green : Color.secondary)
                            Button { toggleUSB(device, enabled: false) } label: { Glyph(name: "x", size: 15) }.buttonStyle(.borderless).help("Stop monitoring \(device.name)")
                        }.padding(.vertical, 6)
                    }
                    ForEach(USBStatus.legacyNames(draft.devices), id: \.self) { name in
                        let connected = availableUSB.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                        HStack {
                            Glyph(name: "usb", size: 17).foregroundStyle(connected ? Color.green : Color.secondary)
                            Text(name); Spacer()
                            Text(connected ? "Connected" : "Disconnected").font(.caption.weight(.semibold)).foregroundStyle(connected ? Color.green : Color.secondary)
                            Button { removeLegacyUSB(name) } label: { Glyph(name: "x", size: 15) }.buttonStyle(.borderless).help("Stop monitoring \(name)")
                        }.padding(.vertical, 6)
                    }
                }
            }
            section("Available USB Devices") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Connect a device and check it to start monitoring.").font(.caption).foregroundStyle(.secondary)
                    if !usbError.isEmpty { Text(usbError).foregroundStyle(.red) }
                    if availableUSB.isEmpty && usbError.isEmpty {
                        Text("No USB devices detected").font(.callout.weight(.medium))
                        Text("Plug in a USB device and it will appear here automatically.").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(availableUSB) { device in
                        let checked = isMonitoringUSB(device)
                        Toggle(isOn: Binding(get: { isMonitoringUSB(device) }, set: { toggleUSB(device, enabled: $0) })) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(device.name)
                                    if let manufacturer = device.manufacturer, !manufacturer.isEmpty { Text(manufacturer).font(.caption).foregroundStyle(.secondary) }
                                }
                                Spacer()
                                if checked { Text("Monitored").font(.caption.weight(.semibold)).foregroundStyle(.green) }
                            }
                        }.toggleStyle(.checkbox).padding(.vertical, 5)
                    }
                    Button("Scan USB Devices") { Task { await scanUSB() } }
                }
            }
        case .notifications:
            section("Notification Settings") {
                settingRow("Dock app name") { TextField("App name", text: $draft.appName).textFieldStyle(.roundedBorder).frame(width: 220) }
                settingRow("Show badge text") { Toggle("Show badge text", isOn: $draft.badgeCounter).labelsHidden() }
                Button("Request Accessibility access") { let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary; _ = AXIsProcessTrustedWithOptions(options) }
            }
        case .script:
            if let plugin = draft.plugin {
                section(plugin.xbar ? "xbar compatibility" : "Community plugin", subtitle: plugin.source + " · " + plugin.version) {
                    PluginFields(fields: Binding(get: { draft.plugin?.fields ?? [] }, set: { draft.plugin?.fields = $0 }))
                    Button("Show files in Finder") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: draft.scriptPath)]) }
                }
            }
            section("Script") {
                VStack(alignment: .leading, spacing: 8) {
                    if draft.plugin == nil {
                        HStack { Text("Run any bash script on a timer — its JSON output drives the menu bar."); Link("See the scripting docs", destination: URL(string: "https://hypertray.app/docs/scripts")!) }.font(.caption).foregroundStyle(.secondary)
                        settingRow("Script path", subtitle: "Absolute path to a bash script.") { HStack { TextField("/Users/you/status.sh", text: $draft.scriptPath).textFieldStyle(.roundedBorder); Button("Choose…") { let panel = NSOpenPanel(); panel.canChooseDirectories = false; if panel.runModal() == .OK { draft.scriptPath = panel.url?.path ?? "" } } }.frame(maxWidth: 300) }
                        Divider()
                    }
                    settingRow("Configure from a prompt", subtitle: "Copy instructions for creating or editing monitors in the configuration file.") {
                        CopySetupPromptButton()
                    }
                    Divider()
                    settingRow("Run every", subtitle: "How often to run the script. Minimum 30 seconds.") { HStack { TextField("Interval", value: $draft.interval, format: .number).textFieldStyle(.roundedBorder).frame(width: 90); Text("seconds").foregroundStyle(.secondary) } }
                }
            }
            if draft.plugin?.xbar != true {
                section("Menu actions", subtitle: "Only link Bash files you trust. Use the same ID in menu.actions.") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach((draft.scriptActions ?? [:]).keys.sorted(), id: \.self) { id in
                            HStack {
                                Text(id).fontWeight(.medium)
                                Text(draft.scriptActions?[id] ?? "").lineLimit(1).truncationMode(.middle)
                                    .foregroundStyle(.secondary).textSelection(.enabled)
                                Spacer()
                                Button("Remove") { draft.scriptActions?.removeValue(forKey: id) }
                            }
                        }
                        HStack {
                            TextField("Action ID", text: $actionID).textFieldStyle(.roundedBorder)
                            Button("Choose script…") {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = false
                                guard panel.runModal() == .OK, let url = panel.url else { return }
                                var paths = draft.scriptActions ?? [:]
                                paths[actionID] = url.path
                                draft.scriptActions = paths
                                actionID = ""
                            }
                            .disabled(!ScriptMenuContent.Action.validID(actionID) || draft.scriptActions?[actionID] != nil)
                        }
                        Text("Use a unique ID of 1–64 letters (A–Z, a–z), digits, underscores or hyphens.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
    private func isMonitoringUSB(_ device: USBDevice) -> Bool {
        (draft.selectedDevices ?? []).contains { $0.id == device.id } || USBStatus.legacyNames(draft.devices).contains { $0.caseInsensitiveCompare(device.name) == .orderedSame }
    }
    private func toggleUSB(_ device: USBDevice, enabled: Bool) {
        var selected = draft.selectedDevices ?? []
        selected.removeAll { $0.id == device.id }
        if enabled { selected.append(USBDevice(id: device.id, name: device.name)) }
        removeLegacyUSB(device.name)
        draft.selectedDevices = selected
    }
    private func removeLegacyUSB(_ name: String) {
        draft.devices = USBStatus.legacyNames(draft.devices).filter { $0.caseInsensitiveCompare(name) != .orderedSame }.joined(separator: "\n")
    }
    private func scanUSB() async {
        let worker = Task.detached { try USBScanner.scan(shouldCancel: { Task.isCancelled }) }
        do {
            let devices = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            availableUSB = devices; usbError = ""
        } catch { if !Task.isCancelled { usbError = "Could not scan USB devices: \(error.localizedDescription)" } }
    }

}
struct ColorSwatches: View {
    @Binding var value: String
    let label: String
    var body: some View {
        HStack(spacing: 5) {
            ForEach(palette, id: \.self) { hex in
                Button { value = hex } label: { ZStack { Circle().fill(Color(nsColor: NSColor(hex: hex))); if value.uppercased() == hex { Glyph(name: "check", size: 14).foregroundStyle(.white) } }.frame(width: 24, height: 24).overlay(Circle().stroke(value.uppercased() == hex ? Color.white : .clear, lineWidth: 2)) }.buttonStyle(.plain).help(hex)
            }
            ColorPicker(label, selection: Binding(get: { Color(nsColor: NSColor(hex: value)) }, set: { color in if let rgb = NSColor(color).usingColorSpace(.sRGB) { value = String(format: "#%02X%02X%02X", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255)) } }), supportsOpacity: false).labelsHidden().controlSize(.small).frame(width: 28)
        }
    }
}
struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: String
    @State private var query = ""
    private var filtered: [String] { Lucide.search(query) }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose Icon").font(.title2.bold())
            Text("Search the icon library.").foregroundStyle(.secondary)
            TextField("Search icons…", text: $query).textFieldStyle(.roundedBorder).onSubmit { if let first = filtered.first { choose(first) } }
            ScrollView {
                if filtered.isEmpty {
                    Text("No icons found.").foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(20)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(filtered, id: \.self) { name in
                            Button { choose(name) } label: {
                                HStack(spacing: 12) {
                                    Glyph(name: name, size: 17).accessibilityHidden(true)
                                    Text(name); Spacer()
                                    if Lucide.canonical(selection) == name { Glyph(name: "check", size: 16).accessibilityHidden(true) }
                                }.padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle())
                                    .background(Lucide.canonical(selection) == name ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain).accessibilityLabel(name)
                        }
                    }
                }
            }
            HStack { Text("\(filtered.count) icons").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Cancel") { dismiss() } }
        }.padding(20).frame(width: 520, height: 480)
    }
    private func choose(_ name: String) { selection = name; dismiss() }
}

struct CopySetupPromptButton: View {
    @EnvironmentObject private var store: Store
    @State private var copied = false
    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            copied = NSPasteboard.general.setString(ConfigurationPrompt.make(file: store.configurationURL), forType: .string)
        } label: {
            HStack { Glyph(name: copied ? "check" : "copy", size: 16); Text(copied ? "Prompt copied" : "Copy setup prompt").font(.callout.weight(.semibold)); Spacer(minLength: 0) }
        }.buttonStyle(.plain).foregroundStyle(.purple)
    }
}
