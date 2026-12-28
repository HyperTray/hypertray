import Foundation

enum Xbar {
  static func package(path: String, data: Data) throws -> Plugin {
    guard data.count <= 131072, let code = String(data: data, encoding: .utf8), code.hasPrefix("#!")
    else {
      throw Monitor.error("Choose a UTF-8 script with an interpreter line (#!), up to 128 KiB.")
    }
    var tags = [String: String]()
    var fields = [PluginField]()
    for line in code.split(whereSeparator: \.isNewline) {
      guard
        let m = line.firstMatch(of: #/<(?:xbar|bitbar)\.([a-z]+)>(.*?)<\/(?:xbar|bitbar)\.[a-z]+>/#)
      else { continue }
      let value = String(m.2).trimmingCharacters(in: .whitespaces)
      tags[String(m.1)] = value
      if m.1 == "var", let v = value.firstMatch(of: #/^\w+\((VAR_\w+)(?:=(.*?))?\):\s*(.*)$/#) {
        let raw = String(v.2 ?? "")
        let initial = (try? JSONDecoder().decode(String.self, from: Data(raw.utf8))) ?? raw
        fields.append(PluginField(key: String(v.1), label: String(v.3), value: initial))
      }
    }
    let file = (path as NSString).lastPathComponent
    var seconds = 60
    if let m = file.firstMatch(of: #/\.(\d+)([smhd])\./#), let n = Int(m.1) {
      seconds = min(
        86400,
        max(30, min(n, 86400) * (["s": 1, "m": 60, "h": 3600, "d": 86400][String(m.2)] ?? 1)))
    }
    let description = [
      tags["desc"], tags["author"].map { "By \($0)" },
      tags["dependencies"].map { "Requires \($0)" },
    ].compactMap { $0 }.joined(separator: "\n")
    let plugin = Plugin(
      id: "xbar:" + path, name: tags["title"] ?? file, description: description,
      version: tags["version"] ?? "unversioned", entry: "plugin.xbar", interval: seconds,
      actions: [:], files: ["plugin.xbar": code], parameters: fields)
    try plugin.validate()
    return plugin
  }

  static func parse(_ raw: String) throws -> ScriptOutput {
    var title: String?
    var color: String?
    var rows = [[String: String]]()
    var inMenu = false
    for line in raw.split(whereSeparator: \.isNewline) {
      if rows.count == 30 { break }
      let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
      let label = parts[0].trimmingCharacters(in: .whitespaces)
      if label == "---" {
        inMenu = true
        continue
      }
      guard !label.isEmpty else { continue }
      if title == nil && !inMenu {
        title = label
        if parts.count == 2, let m = parts[1].firstMatch(of: #/(?:^|\s)color=['"]?([^'"\s]+)/#) {
          let c = String(m.1).lowercased()
          color =
            [
              "red": "#FF3B30", "green": "#34C759", "blue": "#007AFF", "orange": "#FF9500",
              "yellow": "#FFCC00",
            ][c] ?? c
        }
      } else {
        rows.append(["title": label.hasPrefix("--") ? "↳ " + label.dropFirst(2) : label])
      }
    }
    guard let title else { throw Monitor.error("Missing xbar status line.") }
    // Never translate output attributes into executable commands or URLs.
    var json: [String: Any] = ["text": title, "menu": ["items": rows]]
    if let color { json["icon_color"] = color }
    return try ScriptOutput.parse(JSONSerialization.data(withJSONObject: json))
  }
}
