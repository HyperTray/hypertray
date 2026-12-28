import AppKit
import SwiftUI
import ApplicationServices
import Darwin

func runProcess(_ executable: String, _ arguments: [String], timeout: TimeInterval = 5, variables: [String: String] = [:], input: String? = nil, maxOutput: Int = 1_048_576, allowNonzeroWithOutput: Bool = false, truncateOutput: Bool = false, shouldCancel: () -> Bool = { false }) throws -> String {
    let output = try ProcessStream(limit: maxOutput, keepTail: false)
    let errors = try ProcessStream(limit: 2048, keepTail: true)
    let inputURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { if input != nil { try? FileManager.default.removeItem(at: inputURL) } }
    var inputFile: FileHandle?
    defer { try? inputFile?.close() }
    if let input {
        guard FileManager.default.createFile(atPath: inputURL.path, contents: Data(input.utf8), attributes: [.posixPermissions: 0o600]) else {
            throw NSError(domain: "HyperTray", code: 4, userInfo: [NSLocalizedDescriptionKey: "Could not prepare command input."])
        }
        inputFile = try FileHandle(forReadingFrom: inputURL)
    } else { inputFile = try FileHandle(forReadingFrom: URL(fileURLWithPath: "/dev/null")) }

    // A separate process group lets cancellation stop the CLI or script and its children.
    var actions: posix_spawn_file_actions_t?; var attributes: posix_spawnattr_t?
    var errorCode = posix_spawn_file_actions_init(&actions)
    guard errorCode == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)) }
    defer { posix_spawn_file_actions_destroy(&actions) }
    errorCode = posix_spawnattr_init(&attributes)
    guard errorCode == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)) }
    defer { posix_spawnattr_destroy(&attributes) }
    for (source, target) in [(inputFile!.fileDescriptor, STDIN_FILENO), (output.writer, STDOUT_FILENO), (errors.writer, STDERR_FILENO)] {
        errorCode = posix_spawn_file_actions_adddup2(&actions, source, target)
        guard errorCode == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)) }
    }
    errorCode = posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT))
    guard errorCode == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)) }
    errorCode = posix_spawnattr_setpgroup(&attributes, 0)
    guard errorCode == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)) }
    let argv = ([executable] + arguments).map { strdup($0) } + [nil]
    defer { for pointer in argv { free(pointer) } }
    let environment = ProcessInfo.processInfo.environment.merging(variables) { _, value in value }.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer { for pointer in environment { free(pointer) } }
    var pid: pid_t = 0
    errorCode = argv.withUnsafeBufferPointer { buffer in
        environment.withUnsafeBufferPointer { env in
            posix_spawn(&pid, executable, &actions, &attributes, UnsafeMutablePointer(mutating: buffer.baseAddress!), UnsafeMutablePointer(mutating: env.baseAddress!))
        }
    }
    guard errorCode == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode)) }
    // Keep the parent writers open until waitpid finishes. This avoids spinning
    // on POLLHUP if a child closes its output before it exits.
    let deadline = ProcessInfo.processInfo.systemUptime + timeout
    var status: Int32 = 0
    var descriptors = [output.pollDescriptor, errors.pollDescriptor]
    var buffer = [UInt8](repeating: 0, count: 65536)
    do {
        while true {
            let waited = waitpid(pid, &status, WNOHANG)
            if waited == pid { break }
            if waited < 0 && errno != EINTR { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            if shouldCancel() { throw CancellationError() }
            if ProcessInfo.processInfo.systemUptime >= deadline {
                throw NSError(domain: "HyperTray", code: 2, userInfo: [NSLocalizedDescriptionKey: "Command timed out."])
            }
            let ready = poll(&descriptors, 2, 25)
            if ready < 0 && errno != EINTR { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            if ready > 0 {
                // Both streams get a turn, even if one is continuously writable.
                try output.readAvailable(into: &buffer)
                try errors.readAvailable(into: &buffer)
            }
        }
    } catch {
        _ = Darwin.kill(-pid, SIGKILL)
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        throw error
    }
    // Drain queued bytes without waiting for descendants to close inherited FDs.
    try output.readAvailable(into: &buffer)
    try errors.readAvailable(into: &buffer)
    let terminationStatus = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
    let data = output.data
    guard truncateOutput || !output.overflowed else { throw NSError(domain: "HyperTray", code: 3, userInfo: [NSLocalizedDescriptionKey: "Command output is too large."]) }
    let text = String(decoding: data, as: UTF8.self)
    if terminationStatus != 0 && !(allowNonzeroWithOutput && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
        let lines = String(decoding: errors.data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        let description = lines.isEmpty ? "Command failed (exit \(terminationStatus))." : "Command failed (exit \(terminationStatus)): \(lines)"
        throw NSError(domain: "HyperTray", code: Int(terminationStatus), userInfo: [NSLocalizedDescriptionKey: description])
    }
    return text
}

/// Retain a bounded stdout prefix or stderr suffix while draining both pipes.
private final class ProcessStream {
    private let pipe = Pipe()
    private let limit: Int
    private let keepTail: Bool
    // Array shifts the remaining bytes in place. Data.removeFirst can keep
    // growing its backing storage even when the visible suffix stays small.
    private(set) var data: [UInt8] = []
    private(set) var overflowed = false
    private var reader: Int32 { pipe.fileHandleForReading.fileDescriptor }
    var writer: Int32 { pipe.fileHandleForWriting.fileDescriptor }
    var pollDescriptor: pollfd { pollfd(fd: reader, events: Int16(POLLIN), revents: 0) }

    init(limit: Int, keepTail: Bool) throws {
        self.limit = limit
        self.keepTail = keepTail
        guard fcntl(reader, F_SETFL, O_NONBLOCK) != -1 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    func readAvailable(into buffer: inout [UInt8]) throws {
        // More than a full Darwin pipe, but finite even for a nonstop writer.
        for _ in 0..<8 {
            let count = buffer.withUnsafeMutableBytes { Darwin.read(reader, $0.baseAddress, $0.count) }
            if count == 0 || (count < 0 && errno == EAGAIN) { return }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
            let remaining = limit - data.count
            if count > remaining { overflowed = true }
            if keepTail {
                let retained = min(count, limit)
                if retained == limit { data.removeAll(keepingCapacity: true) }
                else if retained > remaining { data.removeFirst(retained - remaining) }
                data.append(contentsOf: buffer[(count - retained)..<count])
            } else if remaining > 0 {
                data.append(contentsOf: buffer.prefix(min(count, remaining)))
            }
        }
    }
}

enum Monitor {
    private struct PingProbe: Sendable {
        let milliseconds: Double?
        let error: String?
    }
    private static let sharedPings = SharedProbe<PingProbe>()
    private static let sharedSites = SharedProbe<SiteProbeResult>()
    static func invalidateProbeCache() async {
        await sharedPings.invalidateCompleted()
        await sharedSites.invalidateCompleted()
    }
    static func check(_ a: Automation) async -> ResultState {
        do {
            switch a.kind {
            case .script:
                guard !a.scriptPath.isEmpty else { return ResultState(detail: "Set a script path to start", summary: "No script selected") }
                let result: String
                do {
                    let xbar = a.plugin?.xbar == true
                    result = try runProcess(xbar ? a.scriptPath : "/bin/bash", xbar ? [] : [a.scriptPath],
                                            variables: a.plugin?.environment ?? [:],
                                            allowNonzeroWithOutput: true, shouldCancel: { Task.isCancelled })
                }
                catch { return ResultState(detail: error.localizedDescription, icon: "circle-x", color: "#FF3B30", summary: error.localizedDescription) }
                do {
                    let output = try a.plugin?.xbar == true ? Xbar.parse(result) : ScriptOutput.parse(Data(result.utf8))
                    let summary = output.text.map { "Output: \($0)" } ?? "Ran successfully"
                    return ResultState(text: output.text ?? "", detail: summary, good: true, icon: output.icon,
                                       color: output.iconColor, level: .all, summary: summary, scriptMenu: output.menu)
                } catch {
                    let summary = "Invalid output — \(error.localizedDescription)"
                    return ResultState(detail: summary, icon: "circle-alert", color: "#FF9500", level: .partial, summary: summary)
                }
            case .ping:
                let host = a.host.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !host.isEmpty, host.range(of: "^[A-Za-z0-9.:_-]{1,253}$", options: .regularExpression) != nil, !host.hasPrefix("-") else { throw error("Enter a valid host name or IP address.") }
                let probe = await sharedPings.value(for: host) {
                    do {
                        let output = try runProcess("/sbin/ping", ["-c", "1", "-W", "2000", host], timeout: 4, shouldCancel: { Task.isCancelled })
                        let pattern = try NSRegularExpression(pattern: "time[=<]([0-9.]+)\\s*ms")
                        guard let match = pattern.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)), let range = Range(match.range(at: 1), in: output), let ms = Double(output[range]) else { return PingProbe(milliseconds: nil, error: "Host did not respond.") }
                        return PingProbe(milliseconds: ms, error: nil)
                    } catch { return PingProbe(milliseconds: nil, error: error.localizedDescription) }
                }
                guard let ms = probe.value.milliseconds else { return ResultState(text: a.thresholdMode ? "" : "—", detail: probe.value.error ?? "Host did not respond.", pingProbeID: probe.id) }
                return ResultState(text: a.thresholdMode ? "" : String(format: "%.0f ms", ms), detail: String(format: "%@ · %.1f ms", host, ms), good: !a.thresholdMode || ms <= a.threshold, pingMilliseconds: ms, pingProbeID: probe.id, level: (!a.thresholdMode || ms <= a.threshold) ? .all : .none)
            case .sites:
                var seen = Set<String>()
                let entries = a.sites.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(6)
                guard !entries.isEmpty else { throw error("Add at least one URL.") }
                let results = await withTaskGroup(of: (Int, SiteProbeResult, UUID).self, returning: [(SiteProbeResult, UUID)].self) { group in
                    for (index, entry) in entries.enumerated() {
                        group.addTask {
                            let result = await sharedSites.value(for: entry) { await SiteProbe.check([entry])[0] }
                            return (index, result.value, result.id)
                        }
                    }
                    var values: [(Int, SiteProbeResult, UUID)] = []
                    for await result in group { values.append(result) }
                    return values.sorted { $0.0 < $1.0 }.map { ($0.1, $0.2) }
                }
                let checks = results.map { result, id in var check = result.check; check.probeID = id; return check }
                let up = checks.filter(\.ok).count
                return ResultState(detail: results.map { $0.0.detail }.joined(separator: "\n"), good: up == entries.count, siteChecks: checks, level: up == 0 ? .none : (up == entries.count ? .all : .partial), summary: "\(up)/\(entries.count) up")
            case .usb:
                let available = try USBScanner.scan(shouldCancel: { Task.isCancelled })
                let checks = USBStatus.checks(available: available, selected: a.selectedDevices ?? [], legacyNames: a.devices)
                guard !checks.isEmpty else { throw error("Select at least one USB device.") }
                let count = checks.filter(\.connected).count
                return ResultState(detail: checks.map { "\($0.name): \($0.connected ? "connected" : "not found")" }.joined(separator: "\n"), good: count == checks.count, deviceChecks: checks, level: count == 0 ? .none : (count == checks.count ? .all : .partial), summary: "\(count)/\(checks.count) connected")
            case .notifications:
                guard AXIsProcessTrusted() else { throw error("Enable Accessibility access in System Settings to read Dock badges.") }
                guard !a.appName.isEmpty else { throw error("Enter a Dock app name.") }
                let script = """
                tell application "System Events" to tell process "Dock"
                  set rows to ""
                  repeat with tile in (UI elements of list 1)
                    try
                      set n to name of tile as string
                      set b to ""
                      try
                        set b to value of attribute "AXStatusLabel" of tile as string
                      end try
                      set rows to rows & n & tab & b & linefeed
                    end try
                  end repeat
                  return rows
                end tell
                """
                let output = try runProcess("/usr/bin/osascript", ["-e", script], shouldCancel: { Task.isCancelled })
                guard let row = output.components(separatedBy: .newlines).first(where: { $0.components(separatedBy: "\t").first?.caseInsensitiveCompare(a.appName) == .orderedSame }) else { throw error("App not found in the Dock.") }
                let badge = row.components(separatedBy: "\t").dropFirst().first ?? ""
                let lit = !badge.isEmpty && badge != "0"
                let summary = lit ? "\(a.appName): \(badge)" : "\(a.appName): clear"
                return ResultState(text: a.badgeCounter ? (lit ? badge : "0") : "", detail: summary, good: lit, level: lit ? .all : .none, summary: summary)
            }
        } catch { return ResultState(text: a.kind == .ping && !a.thresholdMode ? "—" : "", detail: error.localizedDescription) }
    }
    static func error(_ message: String) -> NSError { NSError(domain: "HyperTray", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

/// Reads only USB device nodes, not unrelated registry properties.
enum USBScanner {
    static func scan(shouldCancel: () -> Bool = { false }) throws -> [USBDevice] {
        let output = try runProcess("/usr/sbin/ioreg", ["-p", "IOUSB", "-a", "-l", "-w", "0"], timeout: 10, maxOutput: 8 * 1_048_576, shouldCancel: shouldCancel)
        return try parse(Data(output.utf8))
    }
    static func parse(_ data: Data) throws -> [USBDevice] {
        let root = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        var devices: [String: USBDevice] = [:]
        func visit(_ value: Any) {
            guard let node = value as? [String: Any] else { return }
            let type = node["IOObjectClass"] as? String ?? ""
            if type == "IOUSBHostDevice" || type == "IOUSBDevice" {
                let rawName = (node["USB Product Name"] as? String) ?? (node["kUSBProductString"] as? String) ?? (node["IORegistryEntryName"] as? String) ?? "Unknown USB Device"
                let name = rawName.replacingOccurrences(of: "@[0-9A-Fa-f]+$", with: "", options: .regularExpression)
                let vendor = (node["idVendor"] as? NSNumber)?.intValue
                let product = (node["idProduct"] as? NSNumber)?.intValue
                let serial = (node["USB Serial Number"] as? String) ?? (node["kUSBSerialNumberString"] as? String)
                let location = (node["locationID"] as? NSNumber)?.stringValue ?? ""
                let id = "\(vendor.map { String(format: "0x%04x", $0) } ?? "")|\(product.map { String(format: "0x%04x", $0) } ?? "")|\(serial.flatMap { $0.isEmpty ? nil : $0 } ?? location)"
                let manufacturer = (node["USB Vendor Name"] as? String) ?? (node["kUSBVendorString"] as? String)
                devices[id] = USBDevice(id: id, name: name, manufacturer: manufacturer)
            }
            for child in node["IORegistryEntryChildren"] as? [Any] ?? [] { visit(child) }
        }
        if let roots = root as? [Any] { roots.forEach(visit) } else { visit(root) }
        return devices.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Includes name-only monitors created by early Swift builds without discarding them.
enum USBStatus {
    static func legacyNames(_ value: String) -> [String] {
        var seen = Set<String>()
        return value.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
    static func checks(available: [USBDevice], selected: [USBDevice], legacyNames: String) -> [DeviceCheck] {
        let ids = Set(available.map(\.id))
        let names = Set(available.map { $0.name.lowercased() })
        let modern = selected.map { DeviceCheck(id: $0.id, name: $0.name, connected: ids.contains($0.id)) }
        let legacy = self.legacyNames(legacyNames).map { DeviceCheck(id: "legacy:" + $0.lowercased(), name: $0, connected: names.contains($0.lowercased())) }
        return modern + legacy
    }
}
