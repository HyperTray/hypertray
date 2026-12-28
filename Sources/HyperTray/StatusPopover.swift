import SwiftUI

private struct MonitorHeading: View {
    let automation: Automation
    let detail: String

    var body: some View {
        let color = Color(nsColor: NSColor(hex: automation.color))
        HStack(spacing: 12) {
            Glyph(name: automation.icon, size: 23)
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(automation.name).font(.headline).lineLimit(1)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
    }
}

private struct DeviceStatusRow: View {
    let device: DeviceCheck

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: device.connected ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(device.connected ? Color.green : Color.secondary)
            Text(device.name).lineLimit(1)
            Spacer(minLength: 4)
            Text(device.connected ? "On" : "Off").fontWeight(.medium).foregroundStyle(.secondary)
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct StatusPopover: View {
    @EnvironmentObject var store: Store
    let id: UUID
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let automation = store.automations.first(where: { $0.id == id }) {
                if automation.kind == .ping {
                    let samples = store.history.pingSamples(host: automation.host)
                    MonitorHeading(automation: automation, detail: store.results[id]?.detail ?? automation.host)
                    PingDetails(samples: samples, color: Color(nsColor: NSColor(hex: automation.color)), threshold: automation.thresholdMode ? automation.threshold : nil)
                } else if automation.kind == .usb {
                    let checks = store.results[id]?.deviceChecks ?? []
                    MonitorHeading(automation: automation, detail: checks.isEmpty ? "No devices selected" : "\(checks.filter(\.connected).count) of \(checks.count) devices connected")
                    if checks.isEmpty {
                        emptyState("No devices", description: "Add USB devices to start monitoring.")
                    } else {
                        ScrollView {
                            VStack(spacing: 6) {
                                ForEach(checks) { device in
                                    DeviceStatusRow(device: device)
                                }
                            }
                        }.frame(height: min(224, CGFloat(checks.count * 38)))
                    }
                } else {
                    let checks = store.results[id]?.siteChecks ?? []
                    MonitorHeading(automation: automation, detail: checks.isEmpty ? "No sites added" : "\(checks.filter(\.ok).count)/\(checks.count) up · last 24h")
                    if checks.isEmpty {
                        emptyState("No sites", description: "Add websites to start tracking uptime.")
                    } else {
                        ScrollView {
                            VStack(spacing: 4) {
                                ForEach(checks) { check in
                                    HStack {
                                        Circle().fill(check.ok ? .green : .red).frame(width: 8, height: 8)
                                        Text(SiteInput.displayLabel(check.url)).lineLimit(1).truncationMode(.middle)
                                        Spacer(minLength: 8)
                                        Text(store.history.availability(url: check.url).map { String(format: "%.1f%%", $0) } ?? "—").monospacedDigit().foregroundStyle(.secondary)
                                    }.font(.callout).frame(height: 18)
                                }
                            }
                        }.frame(height: min(224, CGFloat(checks.count * 22)))
                    }
                }
            } else { Text("Automation not found") }
        }.padding(16).frame(width: 320, alignment: .leading)
            .background(StatusPopoverWindowConfigurator())
    }
    private func emptyState(_ title: String, description: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout.weight(.medium))
            Text(description).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }
 }

/// Styled content hosted inside an NSMenuItem so the USB control keeps the
/// native status-item menu's full-screen behavior while matching the old card.
struct USBStatusMenuContent: View {
    @EnvironmentObject private var store: Store
    let id: UUID

    private var automation: Automation? { store.automations.first(where: { $0.id == id }) }
    private var checks: [DeviceCheck] { store.results[id]?.deviceChecks ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let automation {
                MonitorHeading(automation: automation, detail: checks.isEmpty ? "No devices selected" : "\(checks.filter(\.connected).count) of \(checks.count) devices connected")

                if checks.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("No devices").font(.callout.weight(.medium))
                        Text("Add USB devices to start monitoring.").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
                } else {
                    VStack(spacing: 6) {
                        ForEach(checks) { device in
                            DeviceStatusRow(device: device)
                        }
                    }
                }
            } else {
                Text("Monitor not found")
            }
        }
        .padding(12)
        .background(Color.clear)
        .padding(6)
    }
}

/// Configure the window as soon as AppKit attaches the popover content, before
/// it is displayed. This lets a status-item popover join another app's full-screen space.
struct StatusPopoverWindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowObserver { WindowObserver() }
    func updateNSView(_ view: WindowObserver, context: Context) { view.configureWindow() }

    static func configure(_ window: NSWindow) {
        var behavior = window.collectionBehavior
        behavior.remove([.primary, .auxiliary, .fullScreenPrimary, .fullScreenNone, .moveToActiveSpace])
        behavior.insert([.canJoinAllSpaces, .canJoinAllApplications, .fullScreenAuxiliary])
        window.collectionBehavior = behavior
        window.level = .popUpMenu
    }

    static func show(_ popover: NSPopover, from anchor: NSView) {
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
        if let window = popover.contentViewController?.view.window {
            // AppKit can reset the level while showing the popover.
            configure(window)
            window.orderFrontRegardless()
        }
    }

    final class WindowObserver: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configureWindow()
        }
        func configureWindow() {
            guard let window else { return }
            StatusPopoverWindowConfigurator.configure(window)
        }
    }
}
struct PingDetails: View {
    let samples: [PingSample]
    let color: Color
    let threshold: Double?
    var body: some View {
        let values = samples.compactMap(\.milliseconds)
        VStack(alignment: .leading, spacing: 10) {
            if samples.isEmpty {
                Text("Collecting data…").font(.callout.weight(.medium))
                Text("Latency samples appear here as they're measured (every 15 seconds).").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack {
                    metric("Now", values.last)
                    metric("Min", values.min())
                    metric("Avg", values.isEmpty ? nil : values.reduce(0, +) / Double(values.count))
                    metric("Max", values.max())
                }
                PingChart(samples: samples, color: color, threshold: threshold).frame(height: 96)
            }
        }
    }
    private func metric(_ title: String, _ value: Double?) -> some View {
        VStack(alignment: .leading) {
            Text(title).foregroundStyle(.secondary)
            Text(value.map { String(format: "%.0f ms", $0) } ?? "—")
                .font(.body.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }.font(.caption).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PingChart: View {
    let samples: [PingSample]
    let color: Color
    let threshold: Double?
    var body: some View {
        Canvas { context, size in
            let values = samples.compactMap(\.milliseconds)
            guard !samples.isEmpty else { return }
            let maximum = values.max() ?? 20
            let ceiling = max(20, ceil(max(maximum, threshold ?? 0) * 1.2 / 10) * 10)
            let chartHeight = max(0, size.height - 12)
            for step in 1...3 {
                let y = size.height * CGFloat(step) / 4
                var grid = Path()
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(grid, with: .color(.secondary.opacity(0.16)), lineWidth: 0.5)
            }
            if let threshold {
                var line = Path(); let y = 6 + chartHeight * (1 - threshold / ceiling)
                line.move(to: CGPoint(x: 0, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
                context.stroke(line, with: .color(.orange), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            }
            let start = Date().addingTimeInterval(-900).timeIntervalSince1970
            var path = Path()
            var last: CGPoint?
            for sample in samples {
                guard let value = sample.milliseconds else { last = nil; continue }
                let point = CGPoint(x: max(0, min(size.width, size.width * (sample.time.timeIntervalSince1970 - start) / 900)), y: 6 + chartHeight * (1 - value / ceiling))
                if last != nil { path.addLine(to: point) } else { path.move(to: point) }
                last = point
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let last {
                context.fill(Path(ellipseIn: CGRect(x: last.x - 6, y: last.y - 6, width: 12, height: 12)), with: .color(color.opacity(0.2)))
                context.fill(Path(ellipseIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)), with: .color(color))
            }
        }
        .padding(.horizontal, 6)
        .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
            .accessibilityLabel("Ping latency over the last 15 minutes")
    }
}
