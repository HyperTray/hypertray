import SwiftUI

struct PluginFields: View {
  @Binding var fields: [PluginField]

  var body: some View {
    if !fields.isEmpty {
      ForEach($fields, id: \.key) { $field in
        VStack(alignment: .leading) {
          Text(field.label).font(.callout.weight(.medium))
          TextField(field.key, text: $field.value).labelsHidden().textFieldStyle(EditorFieldStyle())
        }
      }
      Text("Settings are saved in plain text. Don’t enter passwords or tokens.")
        .font(.caption).foregroundStyle(.secondary)
    }
  }
}

struct PluginBrowser: View {
  @EnvironmentObject private var store: Store
  @Environment(\.dismiss) private var dismiss
  @State private var xbar = false
  @State private var query = ""
  @State private var catalog = [Plugin]()
  @State private var files = [PluginLibrary.Tree.File]()
  @State private var selected: Plugin?
  @State private var loading = false
  @State private var message = ""
  @State private var trusted = false
  @State private var request = UUID()

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        if selected != nil {
          Button("Back") {
            selected = nil
            trusted = false
            message = ""
          }
        }
        Label("Community Plugins", systemImage: "puzzlepiece.extension.fill").font(.title2.bold())
        Spacer()
        Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Divider()
      if let plugin = selected {
        details(plugin)
      } else {
        HStack {
          Picker("Library", selection: $xbar) {
            Text("HyperTray").tag(false)
            Text("xbar").tag(true)
          }.labelsHidden().pickerStyle(.segmented).frame(width: 220)
          Spacer()
          Button("Import xbar File…", action: importFile)
          Button("Reload") { load() }
        }.disabled(loading)
        LibrarySearchField(title: xbar ? "Search xbar by filename or category" : "Search plugins", query: $query)
        if loading {
          ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
          results
        }
      }
      if !message.isEmpty { Text(message).foregroundStyle(.red).textSelection(.enabled) }
    }
    .padding(22).frame(width: 580, height: 515)
    .onAppear { load() }
    .onChange(of: xbar) { _ in
      query = ""
      load()
    }
    .onDisappear { request = UUID() }
  }

  private var results: some View {
    let matches = catalog.filter {
      query.isEmpty || ($0.name + " " + $0.description).localizedCaseInsensitiveContains(query)
    }
    let paths = files.filter { query.isEmpty || $0.path.localizedCaseInsensitiveContains(query) }
    return List {
      if xbar {
        ForEach(paths) { file in
          row((file.path as NSString).lastPathComponent, file.path) { load(file) }
        }
      } else {
        ForEach(matches) { plugin in
          row(plugin.name, plugin.description) {
            message = ""
            selected = plugin
          }
        }
      }
      if xbar ? paths.isEmpty : matches.isEmpty {
        Text("No matching plugins").foregroundStyle(.secondary)
      }
    }.listStyle(.inset).clipShape(RoundedRectangle(cornerRadius: 12))
  }

  private func row(_ title: String, _ detail: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: xbar ? "terminal" : "puzzlepiece.extension.fill")
          .font(.title3).foregroundStyle(.tint)
          .frame(width: 34, height: 34)
          .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        VStack(alignment: .leading, spacing: 4) {
          Text(title).font(.headline)
          Text(detail).font(.callout).foregroundStyle(.secondary)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.callout.bold()).foregroundStyle(.tertiary)
      }.padding(.vertical, 6).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  private func details(_ plugin: Plugin) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          Text(plugin.name).font(.title.bold())
          Text(plugin.id + " · " + plugin.version + " · Every \(plugin.interval)s").foregroundStyle(
            .secondary)
          Text(plugin.description)
          if plugin.isXbar {
            Text(
              "Single-file xbar script. Install its dependencies separately. Menu commands and links are disabled."
            ).foregroundStyle(.orange)
          }
          PluginFields(
            fields: Binding(get: { selected?.parameters ?? [] }, set: { selected?.parameters = $0 })
          )
          ForEach(plugin.files.keys.sorted(), id: \.self) { file in
            DisclosureGroup(file == plugin.entry ? "Monitor · \(file)" : "Action · \(file)") {
              Text(verbatim: plugin.files[file] ?? "").font(.system(.caption, design: .monospaced))
                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
      }
      Divider()
      Text(
        "Scripts run with your permissions and can access files and the network. Review the source before installing."
      )
      HStack {
        Toggle("I trust these scripts", isOn: $trusted)
        Spacer()
        Button("Install & Run") { install(plugin) }.buttonStyle(.borderedProminent)
          .disabled(!trusted || (!plugin.isXbar && plugin.parameters.contains { $0.value.isEmpty }))
      }
    }
  }

  private func install(_ plugin: Plugin) {
    do {
      let root = store.configurationURL.deletingLastPathComponent().appendingPathComponent(
        "Plugins")
      let a = try plugin.install(in: root)
      guard store.saveAutomation(a) else {
        try? FileManager.default.removeItem(at: root.appendingPathComponent(a.id.uuidString))
        message = store.message
        return
      }
      store.selected = a.id
      dismiss()
    } catch { message = error.localizedDescription }
  }

  private func importFile() {
    let panel = NSOpenPanel()
    guard panel.runModal() == .OK, let url = panel.url else { return }
    do {
      let handle = try FileHandle(forReadingFrom: url)
      defer { try? handle.close() }
      selected = try Xbar.package(
        path: url.lastPathComponent, data: handle.read(upToCount: 131073) ?? Data())
      message = ""
    } catch { message = error.localizedDescription }
  }

  private func load(_ file: PluginLibrary.Tree.File? = nil) {
    let token = UUID()
    request = token
    loading = true
    message = ""
    Task {
      defer { if token == request { loading = false } }
      do {
        if let file {
          let plugin = try await file.load()
          if token == request { selected = plugin }
        } else if xbar {
          let tree: PluginLibrary.Tree = try await PluginLibrary.fetch(
            "https://api.github.com/repos/matryer/xbar-plugins/git/trees/main?recursive=1")
          if token == request { files = tree.tree.filter(\.supported) }
        } else {
          let index: PluginLibrary.Catalog = try await PluginLibrary.fetch(
            "https://raw.githubusercontent.com/HyperTray/plugins/main/catalog.json")
          if token == request { catalog = try index.checked() }
        }
      } catch { if token == request { message = error.localizedDescription } }
    }
  }
}
