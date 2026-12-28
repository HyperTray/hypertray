import Foundation

enum Kind: String, Codable, CaseIterable, Identifiable {
    case usb, notifications, ping, sites, script
    var id: String { rawValue }
    var label: String { switch self { case .usb: return "USB Monitor"; case .notifications: return "Dock Badge"; case .ping: return "Ping"; case .sites: return "Uptime"; case .script: return "Custom Script" } }
    var symbol: String { switch self { case .usb: return "usb"; case .notifications: return "bell"; case .ping: return "waves"; case .sites: return "globe"; case .script: return "terminal" } }
}
struct Automation: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: Kind
    var enabled = true
    var icon = ""
    var color = "#34C759"
    var offColor = "#8E8E93"
    var interval = 30.0
    var host = "1.1.1.1"
    var threshold = 200.0
    var thresholdMode = false
    var sites = ""
    var devices = "" // Legacy name-based selections.
    var selectedDevices: [USBDevice]? = nil
    var appName = ""
    var badgeCounter = true
    var scriptPath = ""
    var plugin: PluginSettings?
    var scriptActions: [String: String]?
    init(kind: Kind) {
        self.kind = kind; self.name = kind.label; self.icon = "circle"
        switch kind { case .usb, .notifications: interval = 4; case .ping: interval = 15; case .sites: interval = 30; case .script: interval = 60 }
    }
}
struct ScriptOutput: Decodable, Equatable {
    var icon: String?
    var text: String?
    var iconColor: String?
    var menu: ScriptMenuContent?
    enum CodingKeys: String, CodingKey { case icon, text, menu; case iconColor = "icon_color" }
    static func parse(_ data: Data) throws -> ScriptOutput {
        var output = try JSONDecoder().decode(Self.self, from: data)
        output.icon = ScriptMenuContent.clean(output.icon, limit: 80)
        output.text = ScriptMenuContent.clean(output.text, limit: 10)
        guard !(output.icon ?? "").isEmpty || !(output.text ?? "").isEmpty else { throw NSError(domain: "HyperTray", code: 1, userInfo: [NSLocalizedDescriptionKey: "Set at least an icon or text."]) }
        output.iconColor = output.iconColor.flatMap(normalizeScriptColor)
        if var menu = output.menu {
            menu.text = ScriptMenuContent.clean(menu.text, limit: 600, multiline: true)
            menu.items = Array((menu.items ?? []).lazy.compactMap { item -> ScriptMenuContent.Item? in
                guard let title = ScriptMenuContent.clean(item.title, limit: 100) else { return nil }
                return .init(title: title, detail: ScriptMenuContent.clean(item.detail, limit: 240),
                             icon: ScriptMenuContent.clean(item.icon, limit: 80),
                             timestamp: ScriptMenuContent.clean(item.timestamp, limit: 40))
            }.prefix(30))
            output.menu = menu.text == nil && menu.items?.isEmpty != false && menu.actions.isEmpty ? nil : menu
        }
        return output
    }
}
struct ScriptMenuContent: Decodable, Equatable {
    struct Item: Decodable, Equatable {
        var title: String
        var detail: String?
        var icon: String?
        var timestamp: String? = nil
    }

    struct Action: Decodable, Equatable {
        let id: String
        let title: String

        static func validID(_ id: String) -> Bool {
            id.wholeMatch(of: #/[A-Za-z0-9_-]{1,64}/#) != nil
        }
    }

    var text: String?
    var items: [Item]?
    let actions: [Action]

    private enum CodingKeys: CodingKey { case text, items, actions }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        text = try fields.decodeIfPresent(String.self, forKey: .text)
        items = try fields.decodeIfPresent([Item].self, forKey: .items)
        // Bad optional buttons must not hide a valid status or its history.
        var buttons: [Action] = []
        if var list = try? fields.nestedUnkeyedContainer(forKey: .actions) {
            while !list.isAtEnd && buttons.count < 8 {
                let entry = try list.superDecoder()
                guard let action = try? Action(from: entry), Action.validID(action.id),
                      !buttons.contains(where: { $0.id == action.id }),
                      let title = Self.clean(action.title, limit: 60) else { continue }
                buttons.append(Action(id: action.id, title: title))
            }
        }
        actions = buttons
    }

    static func clean(_ input: String?, limit: Int, multiline: Bool = false) -> String? {
        guard let input else { return nil }
        // A single visible character may contain thousands of combining marks.
        // Bound work before asking Swift or AppKit to lay out grapheme clusters.
        var text = String(input.unicodeScalars.drop(while: { $0.properties.isWhitespace }).prefix(limit * 16))
        if text.contains("\u{1B}") {
            text = text.replacingOccurrences(of: #"\x1B\[[0-?]*[ -/]*[@-~]"#, with: "", options: .regularExpression)
        }
        var result = ""
        for scalar in text.unicodeScalars {
            if multiline && scalar == "\n" {
                result.append("\n")
            } else if scalar.properties.isBidiControl || scalar.properties.generalCategory == .control ||
                        scalar == "\u{2028}" || scalar == "\u{2029}" {
                result.append(" ")
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(limit).map { $0.unicodeScalars.count > 16 ? "�" : $0 })
    }
}
func normalizeScriptColor(_ color: String) -> String? {
    let value = color.trimmingCharacters(in: .whitespacesAndNewlines)
    let hex = value.hasPrefix("#") ? String(value.dropFirst()) : value
    if (hex.count == 3 || hex.count == 6), hex.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdefABCDEF").contains($0) }) {
        let expanded = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex
        return "#" + expanded.uppercased()
    }
    let pattern = #"^(?:rgb\(\s*)?(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*\)?$"#
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]), let match = regex.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else { return nil }
    let components = (1...3).compactMap { index -> Int? in guard let range = Range(match.range(at: index), in: value), let number = Int(value[range]) else { return nil }; return min(number, 255) }
    guard components.count == 3 else { return nil }
    return String(format: "#%02X%02X%02X", components[0], components[1], components[2])
}
enum StatusLevel { case none, partial, all }
struct DeviceCheck: Identifiable { let id: String; let name: String; let connected: Bool }
struct ResultState {
    var text = ""
    var detail = "Waiting for first check"
    var good = false
    var icon: String? = nil
    var color: String? = nil
    var pingMilliseconds: Double? = nil
    var pingProbeID: UUID? = nil
    var siteChecks: [SiteCheck] = []
    var deviceChecks: [DeviceCheck] = []
    var level: StatusLevel = .none
    var summary: String? = nil
    var scriptMenu: ScriptMenuContent? = nil
}

struct USBDevice: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var manufacturer: String? = nil
}

struct SiteCheck: Equatable, Identifiable, Sendable {
    var id: String { url }
    var url: String
    var ok: Bool
    var probeID: UUID? = nil
}
struct PingSample: Identifiable {
    let id = UUID()
    let time: Date
    let milliseconds: Double?
}
struct SiteSample {
    let time: Date
    let ok: Bool
}
struct History {
    private(set) var pings: [String: [PingSample]] = [:]
    private(set) var sites: [String: [SiteSample]] = [:]
    private var lastPingProbes: [String: UUID] = [:]
    private var lastSiteProbes: [String: UUID] = [:]
    mutating func retainMonitoredTargets(_ automations: [Automation]) {
        let hosts = Set(automations.filter { $0.kind == .ping }.map(\.host))
        let urls = Set(automations.filter { $0.kind == .sites }.flatMap { automation in
            automation.sites.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        })
        pings = pings.filter { hosts.contains($0.key) }
        sites = sites.filter { urls.contains($0.key) }
        lastPingProbes = lastPingProbes.filter { hosts.contains($0.key) }
        lastSiteProbes = lastSiteProbes.filter { urls.contains($0.key) }
    }
    mutating func recordPing(host: String, milliseconds: Double?, probeID: UUID? = nil, at now: Date = Date()) {
        if let probeID, lastPingProbes[host] == probeID { return }
        if let probeID { lastPingProbes[host] = probeID }
        var samples = pings[host, default: []].filter { $0.time >= now.addingTimeInterval(-900) }
        samples.append(PingSample(time: now, milliseconds: milliseconds))
        pings[host] = samples
    }
    mutating func recordSites(_ checks: [SiteCheck], at now: Date = Date()) {
        for check in checks {
            if let probeID = check.probeID, lastSiteProbes[check.url] == probeID { continue }
            if let probeID = check.probeID { lastSiteProbes[check.url] = probeID }
            var samples = sites[check.url, default: []].filter { $0.time >= now.addingTimeInterval(-86400) }
            samples.append(SiteSample(time: now, ok: check.ok))
            sites[check.url] = samples
        }
    }
    func pingSamples(host: String, at now: Date = Date()) -> [PingSample] { pings[host, default: []].filter { $0.time >= now.addingTimeInterval(-900) } }
    func availability(url: String, at now: Date = Date()) -> Double? {
        let samples = sites[url, default: []].filter { $0.time >= now.addingTimeInterval(-86400) }
        guard !samples.isEmpty else { return nil }
        return 100 * Double(samples.filter(\.ok).count) / Double(samples.count)
    }
}

struct TrayPresentation {
    let icon: String?
    let title: String
    let tint: String?
    static func make(automation: Automation, result: ResultState) -> TrayPresentation {
        if automation.kind == .script {
            let name = result.icon.flatMap { Lucide.image($0) == nil ? nil : $0 }
            return TrayPresentation(icon: name, title: result.text, tint: result.color)
        }
        if automation.kind == .notifications && automation.badgeCounter && result.summary != nil {
            return TrayPresentation(icon: nil, title: result.text, tint: nil)
        }
        let tint: String
        switch result.level { case .all: tint = automation.color; case .partial: tint = "#FF9500"; case .none: tint = automation.offColor }
        return TrayPresentation(icon: automation.icon, title: result.text, tint: tint)
    }
}
