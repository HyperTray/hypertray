import SwiftUI
import AppKit
import ApplicationServices

private let palette = ["#FF3B30", "#FF9500", "#FFCC00", "#34C759", "#00C7BE", "#30B0C7", "#32ADE6", "#007AFF", "#5856D6", "#AF52DE", "#FF2D55", "#A2845E", "#8E8E93"]

struct MainView: View {
    @EnvironmentObject var store: Store
    @State private var creation: Automation?
    @State private var browsing = false
    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 190, ideal: 235, max: 320)
        } detail: {
            Group {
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
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $browsing) { PluginBrowser() }
        .onChange(of: store.selected) { selection in if selection != nil { creation = nil } }
        .overlay(alignment: .bottom) { if !store.message.isEmpty { Label(store.message, systemImage: "exclamationmark.triangle.fill").padding(12).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12)).padding() } }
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
        VStack(spacing: 0) {
            // Clicking empty space in the list shouldn't discard an open draft.
            List(selection: Binding(get: { store.selected }, set: { if let id = $0 { store.selected = id } })) {
                Section("Automations") {
                    ForEach(store.automations) { automation in
                        let result = store.results[automation.id]
                        let icon = automation.kind == .script ? (result?.icon ?? "terminal") : automation.icon
                        HStack(spacing: 10) {
                            Glyph(name: icon, size: 18)
                                .foregroundColor(sidebarColor(automation))
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(automation.name).fontWeight(.medium).lineLimit(2)
                                let status = result?.summary ?? result?.detail.components(separatedBy: "\n").first ?? "Waiting"
                                Text("\(automation.kind.shortLabel) · \(automation.enabled ? status : "Paused")")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if !automation.enabled {
                                Image(systemName: "pause.fill").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 5)
                        .tag(automation.id)
                    }
                }
            }
            .listStyle(.sidebar)
            .overlay {
                if store.automations.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "menubar.rectangle").font(.largeTitle).foregroundStyle(.tertiary)
                        Text("No Automations").font(.headline)
                        Text("Your automations will appear here.").font(.callout).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.center).padding()
                }
            }
            Button { browsing = true } label: {
                Label("Community Plugins…", systemImage: "puzzlepiece.extension")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .padding(12)
        }
    }
}

extension Kind {
    var shortLabel: String { switch self { case .usb: return "USB"; case .ping: return "Ping"; case .sites: return "Uptime"; case .script: return "Script"; case .notifications: return "Notifications" } }
    var cardTitle: String {
        switch self {
        case .usb: return "USB Device Monitor"
        case .ping: return "Ping & Latency"
        case .sites: return "Uptime Monitor"
        case .script: return "Custom Script"
        case .notifications: return "Notifications"
        }
    }
    var description: String {
        switch self {
        case .usb: return "Check connected USB devices."
        case .ping: return "Track network response times."
        case .sites: return "See which websites are online."
        case .script: return "Display results from a Bash script."
        case .notifications: return "Mirror an app’s Dock badge in your menu bar."
        }
    }
    var systemImage: String {
        switch self {
        case .usb: return "cable.connector"
        case .ping: return "waveform.path.ecg"
        case .sites: return "globe"
        case .script: return "terminal"
        case .notifications: return "bell.fill"
        }
    }
    var tint: Color { switch self { case .usb: return .green; case .ping: return .blue; case .sites: return .indigo; case .script: return .orange; case .notifications: return .pink } }
}

struct HomeView: View {
    var create: (Kind) -> Void
    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 625
            let logoSize: CGFloat = compact ? 54 : 78
            ScrollView {
                VStack(spacing: compact ? 18 : 28) {
                    VStack(spacing: 8) {
                        AnimatedLogo()
                            .frame(width: logoSize, height: logoSize)
                            .clipShape(RoundedRectangle(cornerRadius: logoSize / 4, style: .continuous))
                            .shadow(color: .black.opacity(0.15), radius: 5, y: 3)
                            .accessibilityLabel("HyperTray")
                            .background {
                                ZStack {
                                    Circle().fill(RadialGradient(colors: [.mint.opacity(0.21), .clear], center: .center, startRadius: 0, endRadius: 154))
                                        .offset(x: -38, y: -16)
                                    Circle().fill(RadialGradient(colors: [.green.opacity(0.14), .clear], center: .center, startRadius: 0, endRadius: 154))
                                        .offset(x: 38, y: -16)
                                }.frame(width: 310, height: 310).allowsHitTesting(false)
                            }
                            .padding(.bottom, compact ? 2 : 8)
                        Text("New Automation").font(.system(size: compact ? 24 : 30, weight: .bold))
                        Text("Choose what to monitor in your menu bar.").foregroundStyle(.secondary)
                    }
                    Grid(horizontalSpacing: 14, verticalSpacing: 14) {
                        GridRow {
                            card(.usb)
                            card(.ping)
                        }
                        GridRow {
                            card(.sites)
                            card(.script)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    CopySetupPromptButton()
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                }
                .frame(maxWidth: 620)
                .padding(compact ? 16 : 28)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor).ignoresSafeArea())
        .toolbarBackground(.hidden, for: .windowToolbar)
    }

    private func card(_ kind: Kind) -> some View {
        Button { create(kind) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    AutomationIcon(kind: kind)
                    Spacer()
                    Image(systemName: "chevron.right").font(.body.bold()).foregroundStyle(.tertiary)
                }.padding(.bottom, 5)
                Text(kind.cardTitle).font(.title3.weight(.semibold))
                Text(kind.description).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 142, alignment: .topLeading)
            .contentShape(Rectangle())
        }.buttonStyle(AutomationCardStyle(tint: kind.tint))
    }
}

private struct AutomationIcon: View {
    let kind: Kind

    private var colors: [Color] {
        switch kind {
        case .usb: return [.mint, .green, Color(red: 0, green: 0.62, blue: 0.33)]
        case .ping: return [.cyan, .blue, Color(red: 0.1, green: 0.32, blue: 0.96)]
        case .sites: return [.purple, .indigo, Color(red: 0.29, green: 0.19, blue: 0.81)]
        case .script: return [.yellow, .orange, Color(red: 1, green: 0.32, blue: 0.08)]
        case .notifications: return [.pink, .red]
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Image(systemName: kind.systemImage)
            .font(.system(size: 24, weight: .medium))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.16), radius: 1, y: 1)
            .frame(width: 46, height: 46)
            .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing), in: shape)
            .overlay(shape.strokeBorder(.linearGradient(colors: [.white.opacity(0.55), .clear, .white.opacity(0.15)], startPoint: .top, endPoint: .bottom)))
            .shadow(color: kind.tint.opacity(0.24), radius: 5, y: 3)
            .accessibilityHidden(true)
    }
}

private struct AutomationCardStyle: ButtonStyle {
    let tint: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        configuration.label
            .background {
                shape.fill(scheme == .dark ? Color.white.opacity(0.065) : .white)
                    .overlay(shape.fill(.linearGradient(colors: [tint.opacity(hovered ? 0.16 : 0.055), .clear], startPoint: .topLeading, endPoint: .center)))
                    .overlay(shape.fill(tint.opacity(configuration.isPressed ? 0.16 : 0)))
                    .overlay(shape.strokeBorder(hovered ? tint.opacity(0.75) : Color.primary.opacity(0.09)))
                    .shadow(color: .black.opacity(hovered ? 0.09 : 0.04), radius: hovered ? 8 : 3, y: 2)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.15), value: hovered)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct EditorButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let destructive = configuration.role == .destructive
        let color = destructive ? Color.red : Color.primary
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 14)
            .frame(minHeight: 32)
            .background(color.opacity(configuration.isPressed ? 0.18 : hovered ? 0.12 : 0.07), in: Capsule())
            .contentShape(Capsule())
            .opacity(isEnabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

struct EditorFieldStyle: TextFieldStyle {
    @FocusState private var focused: Bool

    func _body(configuration: TextField<Self._Label>) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration
            .textFieldStyle(.plain)
            .focused($focused)
            .padding(.horizontal, 11)
            .frame(minHeight: 32)
            .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: shape)
            .overlay(shape.strokeBorder(focused ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: focused ? 2 : 1))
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
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 16) {
                    Glyph(name: previewIcon, size: 36)
                        .foregroundColor(previewColor)
                        .frame(width: 60, height: 60)
                        .background(previewColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
                    VStack(alignment: .leading, spacing: 3) {
                        Label(draft.kind.cardTitle, systemImage: draft.kind.systemImage)
                            .font(.callout).foregroundStyle(.secondary)
                        Text(draft.name.isEmpty ? automation.name : draft.name).font(.title.bold())
                        Text(previewSummary).font(.callout)
                            .foregroundStyle(previewLevel == .all ? Color.green : (previewLevel == .partial ? Color.orange : Color.secondary))
                    }
                }.padding(.vertical, 4)
                section("General") {
                    settingRow("Name") {
                        TextField("Name", text: $draft.name).labelsHidden().frame(maxWidth: 300)
                    }
                    if draft.kind == .script, let plugin = draft.plugin {
                        settingRow(plugin.xbar ? "xbar Plugin" : "Community Plugin", subtitle: plugin.source + " · " + plugin.version) {
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: draft.scriptPath)])
                            } label: {
                                Label("Show Files in Finder", systemImage: "folder")
                            }
                        }
                    }
                    if draft.kind != .script {
                        settingRow("Icon", subtitle: "Shown in the menu bar.") {
                            Button { showIcons = true } label: {
                                HStack { Glyph(name: draft.icon, size: 15); Text("Choose Icon…") }
                            }
                        }
                        settingRow("On color", subtitle: "Active portion of the icon.") { ColorSwatches(value: $draft.color, label: "On color") }
                        settingRow("Off color", subtitle: "Inactive portion of the icon.") { ColorSwatches(value: $draft.offColor, label: "Off color") }
                    }
                }
                configuration
                if !isNew {
                    settingRow("Delete Automation", subtitle: "Removes the menu-bar icon and configuration.") {
                        Button(role: .destructive) { confirmDelete = true } label: {
                            Label("Delete…", systemImage: "trash")
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
            .buttonStyle(EditorButtonStyle())
            .textFieldStyle(EditorFieldStyle())
            .frame(maxWidth: 700, alignment: .leading)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button(action: back) { Label("Automations", systemImage: "chevron.backward") }
                    .help("Automations")
            }
            ToolbarItem(placement: .navigation) {
                Text(isNew ? "New Automation" : "Edit Automation").font(.headline).padding(.trailing, 10)
            }
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                ToolbarSpacer(.flexible, placement: .primaryAction)
            }
            #endif
            ToolbarItem(placement: .primaryAction) {
                HStack(spacing: 6) {
                    Text("Enabled")
                    Toggle("Enabled", isOn: $draft.enabled).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }.padding(.horizontal, 6)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Save", action: saveDraft).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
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
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title3.weight(.semibold))
                if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
            }
            VStack(alignment: .leading, spacing: 20, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func settingRow<Content: View>(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        let label = VStack(alignment: .leading, spacing: 4) {
            Text(title).fontWeight(.medium)
            if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
        }.fixedSize(horizontal: false, vertical: true)

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 20) {
                label.frame(minWidth: 128, idealWidth: 160, maxWidth: .infinity, alignment: .leading)
                content().layoutPriority(1)
            }
            VStack(alignment: .leading, spacing: 10) {
                label
                content()
            }
        }
    }

    @ViewBuilder private var configuration: some View {
        switch draft.kind {
        case .ping:
            section("Ping", subtitle: "Ping a host every \(Int(draft.interval.isFinite ? max(4, min(draft.interval, 86_400)) : 15)) seconds and show its reachability or latency.") {
                settingRow("Host", subtitle: "A hostname or IP address, e.g. 1.1.1.1 or example.com.") { TextField("1.1.1.1", text: $draft.host).labelsHidden().frame(width: 220) }
                settingRow("Mode", subtitle: draft.thresholdMode ? "Light up the icon when latency is under the threshold." : "Show the round-trip time as text in the menu bar.") { Picker("Mode", selection: $draft.thresholdMode) { Text("Show ms").tag(false); Text("Below threshold").tag(true) }.labelsHidden().pickerStyle(.segmented).frame(width: 220) }
                if draft.thresholdMode { settingRow("Threshold (ms)", subtitle: "Latency at or below this counts as good.") { TextField("Threshold", value: $draft.threshold, format: .number).labelsHidden().frame(width: 100) } }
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
                            Image(systemName: "globe").foregroundStyle(.secondary)
                            TextField("https://example.com", text: $row.value).labelsHidden()
                            Button { siteRows.removeAll { $0.id == row.id } } label: { Image(systemName: "trash") }.buttonStyle(.borderless).help("Remove website")
                        }
                    }
                    Button { siteRows.append(SiteRow(value: "")) } label: { Label("Add Site", systemImage: "plus") }.disabled(siteRows.count >= SiteInput.maximum)
                    if siteRows.count >= SiteInput.maximum { Text("Site limit reached.").font(.caption).foregroundStyle(.secondary) }
                }
            }
            if !isNew, let checks = result?.siteChecks, !checks.isEmpty {
                section("Uptime (last 24 hours)") {
                    VStack(spacing: 10) {
                        ForEach(checks) { check in
                            HStack {
                                Image(systemName: "globe").foregroundStyle(check.ok ? Color.green : Color.secondary)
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
                            Image(systemName: "cable.connector").foregroundStyle(connected ? Color.green : Color.secondary)
                            Text(device.name); Spacer()
                            Text(connected ? "Connected" : "Disconnected").font(.caption.weight(.semibold)).foregroundStyle(connected ? Color.green : Color.secondary)
                            Button { toggleUSB(device, enabled: false) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).help("Stop monitoring \(device.name)")
                        }.padding(.vertical, 6)
                    }
                    ForEach(USBStatus.legacyNames(draft.devices), id: \.self) { name in
                        let connected = availableUSB.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                        HStack {
                            Image(systemName: "cable.connector").foregroundStyle(connected ? Color.green : Color.secondary)
                            Text(name); Spacer()
                            Text(connected ? "Connected" : "Disconnected").font(.caption.weight(.semibold)).foregroundStyle(connected ? Color.green : Color.secondary)
                            Button { removeLegacyUSB(name) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.borderless).help("Stop monitoring \(name)")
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
                settingRow("Dock app name") { TextField("App name", text: $draft.appName).labelsHidden().frame(width: 220) }
                settingRow("Show badge text") { Toggle("Show badge text", isOn: $draft.badgeCounter).labelsHidden() }
                Button("Request Accessibility access") { let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary; _ = AXIsProcessTrustedWithOptions(options) }
            }
        case .script:
            if let plugin = draft.plugin, !plugin.fields.isEmpty {
                section("Plugin Settings") {
                    PluginFields(fields: Binding(get: { draft.plugin?.fields ?? [] }, set: { draft.plugin?.fields = $0 }))
                }
            }
            section("Script") {
                if draft.plugin == nil {
                    HStack {
                        Text("Run a Bash script on a timer and show its JSON output in the menu bar.")
                        Link("Scripting docs", destination: URL(string: "https://hypertray.app/docs/scripts")!)
                    }.font(.callout).foregroundStyle(.secondary)
                    settingRow("Script path") {
                        HStack {
                            TextField("/Users/you/status.sh", text: $draft.scriptPath).labelsHidden()
                            Button("Choose…") {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = false
                                if panel.runModal() == .OK { draft.scriptPath = panel.url?.path ?? "" }
                            }
                        }.frame(maxWidth: 300)
                    }
                }
                settingRow("Configure from a prompt", subtitle: "Copy instructions to create or edit monitors.") {
                    CopySetupPromptButton()
                }
                settingRow("Run every", subtitle: "Minimum 30 seconds.") {
                    HStack(spacing: 8) {
                        TextField("Interval", value: $draft.interval, format: .number)
                            .labelsHidden().multilineTextAlignment(.center).monospacedDigit().frame(width: 80)
                        Text("seconds").foregroundStyle(.secondary)
                    }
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
                            TextField("Action ID", text: $actionID).labelsHidden()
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
        HStack(spacing: 6) {
            ForEach(palette, id: \.self) { hex in
                let selected = value.uppercased() == hex
                let color = Color(nsColor: NSColor(hex: hex))
                Button { value = hex } label: {
                    Circle().fill(color).frame(width: 18, height: 18)
                        .overlay(Circle().strokeBorder(.black.opacity(0.08)))
                        .overlay {
                            if selected {
                                Circle().stroke(color, lineWidth: 1.5).padding(-2)
                                Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.4), radius: 1)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(hex)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(hex)
            }
            ColorPicker(label, selection: Binding(get: { Color(nsColor: NSColor(hex: value)) }, set: { color in if let rgb = NSColor(color).usingColorSpace(.sRGB) { value = String(format: "#%02X%02X%02X", Int(rgb.redComponent * 255), Int(rgb.greenComponent * 255), Int(rgb.blueComponent * 255)) } }), supportsOpacity: false).labelsHidden().controlSize(.small).frame(width: 36).padding(.leading, 6)
        }
    }
}
struct LibrarySearchField: View {
    let title: String
    @Binding var query: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(title, text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.5), in: Capsule())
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
            LibrarySearchField(title: "Search icons", query: $query).onSubmit { if let first = filtered.first { choose(first) } }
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
                                    if Lucide.canonical(selection) == name { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint).accessibilityHidden(true) }
                                }.padding(.horizontal, 10).padding(.vertical, 8).contentShape(Rectangle())
                                    .background(Lucide.canonical(selection) == name ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain).accessibilityLabel(name)
                        }
                    }
                }
            }
            HStack { Text("\(filtered.count) icons").font(.caption).foregroundStyle(.secondary); Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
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
            Label(copied ? "Prompt Copied" : "Copy Setup Prompt", systemImage: copied ? "checkmark" : "doc.on.doc")
        }
    }
}
