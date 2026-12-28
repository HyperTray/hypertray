import SwiftUI
import ServiceManagement

enum AppearanceChoice: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String { switch self { case .system: return "Auto"; case .light: return "Light"; case .dark: return "Dark" } }
    var colorScheme: ColorScheme? { switch self { case .system: return nil; case .light: return .light; case .dark: return .dark } }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = AppearanceChoice.system.rawValue
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var errorMessage: String?

    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceChoice.allCases) { choice in Text(choice.label).tag(choice.rawValue) }
            }.pickerStyle(.segmented).frame(maxWidth: 420)
            Toggle(isOn: Binding(get: { loginStatus == .enabled || loginStatus == .requiresApproval }, set: updateLoginItem)) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Open at Login")
                    Text("Launch HyperTray automatically when you sign in.").font(.caption).foregroundStyle(.secondary)
                }
            }.toggleStyle(.switch).accessibilityLabel("Open at Login")
            if loginStatus == .requiresApproval {
                HStack {
                    Text("Allow HyperTray in Login Items to finish enabling it.").font(.caption).foregroundStyle(.secondary)
                    Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                }
            }
            if let errorMessage { Text(errorMessage).foregroundStyle(.red).font(.caption).textSelection(.enabled) }
        }.formStyle(.grouped).frame(width: 480, height: 200)
        .onAppear(perform: refreshLoginStatus)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshLoginStatus() }
    }
    private func refreshLoginStatus() { loginStatus = SMAppService.mainApp.status }
    private func updateLoginItem(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            errorMessage = nil
        } catch { errorMessage = error.localizedDescription }
        refreshLoginStatus()
    }
}
