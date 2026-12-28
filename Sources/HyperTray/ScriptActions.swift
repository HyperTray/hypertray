import SwiftUI

enum ScriptActionStatus: Equatable {
    case running, success, result(String), failure(String)

    static func execute(path: String, timeout: TimeInterval = 5, variables: [String: String] = [:]) -> Self {
        do {
            try Task.checkCancellation()
            guard path.hasPrefix("/"), !path.utf8.contains(0),
                  try FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType == .typeRegular
            else { return .failure("Choose a regular Bash file by absolute path.") }
            try Task.checkCancellation()
            let output = try runProcess("/bin/bash", ["--", path], timeout: timeout, variables: variables,
                                        maxOutput: 1024, truncateOutput: true, shouldCancel: { Task.isCancelled })
            // Only explicitly marked output is safe to show in a shared menu.
            let prefix = "status:"
            guard output.hasPrefix(prefix) else { return .success }
            let line = output.dropFirst(prefix.count).prefix { !$0.isNewline }
            guard let text = singleLine(String(line)) else { return .success }
            return .result(String(text.prefix(80)))
        } catch {
            let message = singleLine(error.localizedDescription) ?? "Command failed."
            // Keep the exit code and the final diagnostic even after a verbose log.
            if message.count > 100 {
                return .failure(String(message.prefix(50)) + "…" + String(message.suffix(49)))
            }
            return .failure(message)
        }
    }

    private static func singleLine(_ text: String) -> String? {
        ScriptMenuContent.clean(text, limit: 2200)?.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// One instance per monitor. Menu views are short-lived and can be rebuilt mid-run.
@MainActor final class ScriptActions: ObservableObject {
    private let paths: [String: String]
    private let variables: [String: String]
    @Published private(set) var available: [ScriptMenuContent.Action] = []
    @Published private(set) var statuses: [String: ScriptActionStatus] = [:]
    private var runs: [String: UUID] = [:]
    // Keep retiring workers reachable until their process groups have stopped,
    // including actions whose monitor was just removed.
    private static var workers: [UUID: Task<Void, Never>] = [:]

    static func cancelAll() -> [Task<Void, Never>] {
        let pending = Array(workers.values)
        pending.forEach { $0.cancel() }
        return pending
    }

    init(paths: [String: String], variables: [String: String] = [:]) {
        self.paths = paths
        self.variables = variables
    }

    func update(_ actions: [ScriptMenuContent.Action]) {
        available = actions.filter { paths[$0.id] != nil }
        statuses = statuses.filter { id, status in
            status == .running || available.contains { $0.id == id }
        }
    }

    func invalidate() {
        available = []
        runs.values.forEach { Self.workers[$0]?.cancel() }
        runs.removeAll()
        statuses.removeAll()
    }

    func run(_ action: ScriptMenuContent.Action) {
        let id = action.id
        guard available.contains(action), let path = paths[id], runs[id] == nil else { return }
        let token = UUID()
        runs[id] = token
        statuses[id] = .running
        Self.workers[token] = Task.detached { [weak self, variables] in
            let result = ScriptActionStatus.execute(path: path, variables: variables)
            // AppKit runs a nested tracking loop while the status menu is open.
            RunLoop.main.perform(inModes: [.default, .eventTracking]) { [weak self] in
                MainActor.assumeIsolated {
                    Self.workers.removeValue(forKey: token)
                    guard let self, self.runs[id] == token else { return }
                    self.runs.removeValue(forKey: id)
                    self.statuses[id] = self.available.contains { $0.id == id } ? result : nil
                }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }
}

struct ScriptActionButton: View {
    @ObservedObject var actions: ScriptActions
    let action: ScriptMenuContent.Action

    var body: some View {
        let status = actions.statuses[action.id]
        Button { actions.run(action) } label: {
            ScriptActionLabel(title: action.title, status: status)
        }
        .buttonStyle(ScriptActionStyle())
        .disabled(status == .running || !actions.available.contains(action))
        .help(tooltip)
    }

    private var tooltip: String {
        switch actions.statuses[action.id] {
        case .failure(let message), .result(let message): return message
        default: return action.id
        }
    }
}

struct ScriptActionLabel: View {
    let title: String
    let status: ScriptActionStatus?
    @Environment(\.colorScheme) private var scheme

    private var successColor: Color { scheme == .dark ? .green : Color(red: 0.02, green: 0.46, blue: 0.20) }

    var body: some View {
        HStack(spacing: 9) {
            Group {
                switch status {
                case .running: Image(systemName: "hourglass").foregroundStyle(Color.accentColor)
                case .success, .result: Image(systemName: "checkmark.circle.fill").foregroundStyle(successColor)
                case .failure: Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.red)
                case nil: Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(Color.accentColor)
                }
            }
            .font(.system(size: 15))
            .frame(width: 16)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium)).lineLimit(1)
                switch status {
                case .failure(let message), .result(let message):
                    Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                default: EmptyView()
                }
            }
            Spacer(minLength: 0)
            Group {
                switch status {
                case .running: Text("Running…").foregroundStyle(.secondary)
                case .success: Text("Success").foregroundStyle(successColor)
                default: EmptyView()
                }
            }
            .font(.system(size: 11, weight: .medium))
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(width: 320, height: 38)
        .clipped()
        .contentShape(Rectangle())
    }
}

struct ScriptActionStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.16 : hovering ? 0.11 : 0.055))
            }
            .onHover { hovering = $0 }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
    }
}
