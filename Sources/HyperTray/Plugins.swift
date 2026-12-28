import Foundation

struct PluginField: Codable, Equatable {
  let key: String
  let label: String
  var value: String
}

struct PluginSettings: Codable, Equatable {
  let source: String
  let version: String
  let xbar: Bool
  var fields: [PluginField]

  var environment: [String: String] {
    var result = [String: String]()
    for field in fields where field.key.wholeMatch(of: #/(HT_|VAR_)[A-Za-z0-9_]+/#) != nil {
      result[field.key] = field.value
    }
    if xbar {
      result["XBAR"] = "true"
      result["BitBar"] = "true"
      result["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    }
    return result
  }
}

struct Plugin: Decodable, Identifiable {
  let id, name, description, version, entry: String
  let interval: Int
  let actions, files: [String: String]
  var parameters: [PluginField]
  var isXbar: Bool { id.hasPrefix("xbar:") }

  func validate() throws {
    guard isXbar || id.wholeMatch(of: #/[a-z0-9-]+/#) != nil,
      (30...86400).contains(interval), !name.isEmpty,
      actions.count <= 8, actions.keys.allSatisfy(ScriptMenuContent.Action.validID),
      Set(files.keys) == Set([entry] + actions.values),
      files.keys.allSatisfy({ $0.wholeMatch(of: #/[a-z0-9_-]+\.[a-z0-9]+/#) != nil }),
      files.values.allSatisfy({ !$0.isEmpty && !$0.utf8.contains(0) && $0.utf8.count <= 131072 }),
      Set(parameters.map(\.key)).count == parameters.count,
      parameters.allSatisfy({
        $0.key.hasPrefix(isXbar ? "VAR_" : "HT_") && $0.key.wholeMatch(of: #/[A-Za-z0-9_]+/#) != nil
          && !$0.value.utf8.contains(0)
      })
    else { throw Monitor.error("Invalid plugin package: \(name)") }
  }

  func install(in root: URL) throws -> Automation {
    try validate()
    guard isXbar || parameters.allSatisfy({ !$0.value.isEmpty }) else {
      throw Monitor.error("Fill in all settings.")
    }
    var a = Automation(kind: .script)
    let dir = root.appendingPathComponent(a.id.uuidString)
    let fm = FileManager.default
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    try fm.createDirectory(
      at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    do {
      for (file, code) in files {
        let url = dir.appendingPathComponent(file)
        try Data(code.utf8).write(to: url, options: .withoutOverwriting)
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
      }
    } catch {
      try? fm.removeItem(at: dir)
      throw error
    }
    a.name = name
    a.interval = Double(interval)
    a.scriptPath = dir.appendingPathComponent(entry).path
    a.scriptActions = actions.mapValues { dir.appendingPathComponent($0).path }
    a.plugin = PluginSettings(source: id, version: version, xbar: isXbar, fields: parameters)
    return a
  }
}

enum PluginLibrary {
  struct Catalog: Decodable {
    let schema: Int
    let plugins: [Plugin]
    func checked() throws -> [Plugin] {
      guard schema == 1, Set(plugins.map(\.id)).count == plugins.count,
        !plugins.contains(where: \.isXbar)
      else { throw Monitor.error("Unsupported catalog.") }
      try plugins.forEach { try $0.validate() }
      return plugins
    }
  }

  struct Tree: Decodable {
    struct File: Decodable, Identifiable {
      let path, type, sha: String
      var id: String { path }
      var supported: Bool {
        type == "blob" && !path.hasPrefix(".")
          && ["sh", "bash", "zsh", "py", "rb", "pl", "js", "swift", "php", "fish"].contains(
            (path as NSString).pathExtension.lowercased())
      }
      func load() async throws -> Plugin {
        struct Blob: Decodable { let content: String }
        let blob: Blob = try await fetch(
          "https://api.github.com/repos/matryer/xbar-plugins/git/blobs/\(sha)")
        guard let data = Data(base64Encoded: blob.content, options: .ignoreUnknownCharacters) else {
          throw Monitor.error("Unreadable xbar file.")
        }
        return try Xbar.package(path: path, data: data)
      }
    }
    let tree: [File]
  }

  static func fetch<T: Decodable>(_ url: String) async throws -> T {
    guard let address = URL(string: url) else { throw Monitor.error("Invalid catalog URL.") }
    let (bytes, response) = try await URLSession.shared.bytes(
      for: URLRequest(url: address, timeoutInterval: 20))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else {
      throw Monitor.error(
        "GitHub could not load this resource. Try again later or import a local xbar file.")
    }
    var data = Data()
    for try await byte in bytes {
      guard data.count < 4_000_000 else { throw Monitor.error("Download too large.") }
      data.append(byte)
    }
    return try JSONDecoder().decode(T.self, from: data)
  }
}
