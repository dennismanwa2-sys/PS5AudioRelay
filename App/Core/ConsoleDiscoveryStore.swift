import Foundation
import Combine

struct DiscoveredConsole: Identifiable, Equatable, Sendable {
    enum State: Sendable {
        case unknown
        case ready
        case standby
    }

    let id: String
    let name: String
    let address: String
    let systemVersion: String
    let runningAppName: String?
    let isPS5: Bool
    let target: Int32
    let state: State
}

@MainActor
final class ConsoleDiscoveryStore: ObservableObject {
    @Published private(set) var consoles: [DiscoveredConsole] = []
    @Published private(set) var errorMessage: String?
    private var scanning = false
    private let worker = DispatchQueue(label: "relay.unicast.discovery", qos: .utility)
    var coreVersion: String { String(cString: tp_play_core_version()) }
    func updateRegisteredConsoles(_ consoles: [RegisteredConsole]) {}
    func start() {
        guard !scanning else { return }
        scanning = true; consoles = []; errorMessage = nil
        worker.async { [self] in
            relay_discover_unicast(tpPlayDiscoveryCallback, Unmanaged.passUnretained(self).toOpaque())
            Task { @MainActor in self.scanning = false }
        }
    }
    func stopDiscovery() { scanning = false }
    func console(matching registered: RegisteredConsole) -> DiscoveredConsole? {
        consoles.first { console in
            let mac = console.id.lowercased().filter { $0.isHexDigit }
            return mac == registered.id.lowercased() || console.address == registered.address
        }
    }
    func discoverConsole(matching registered: RegisteredConsole, timeoutMilliseconds: UInt64 = 4_000) async -> DiscoveredConsole? {
        start()
        for _ in 0..<max(1, Int(timeoutMilliseconds / 100)) {
            if let console = console(matching: registered) { return console }
            guard !Task.isCancelled else { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return console(matching: registered)
    }
    func wake(_ console: RegisteredConsole) -> String? {
        let bytes = console.registrationKey.prefix { $0 != 0 }
        guard let text = String(data: Data(bytes), encoding: .utf8), let credential = UInt64(text, radix: 16) else {
            return "Saved wake credential is invalid. Link the console again."
        }
        let result = console.address.withCString { tp_play_console_wake($0, credential, true) }
        return result == 0 ? nil : "Wake request failed (core error \(result))."
    }
    fileprivate func receive(_ discovered: [DiscoveredConsole]) {
        for console in discovered where console.isPS5 {
            consoles.removeAll { $0.id == console.id }; consoles.append(console)
        }
    }
}

private let tpPlayDiscoveryCallback: @convention(c) (
    UnsafePointer<TPPlayHost>?,
    Int,
    UnsafeMutableRawPointer?
) -> Void = { hosts, count, context in
    guard let context else { return }

    var discovered: [DiscoveredConsole] = []
    if let hosts {
        discovered.reserveCapacity(count)
        for index in 0..<count {
            let host = hosts[index]
            let identifier = string(host.identifier)
            let address = string(host.address)
            let name = string(host.name)
            let runningApp = optionalString(host.running_app_name)
            let state: DiscoveredConsole.State
            switch host.state.rawValue {
            case 1: state = .ready
            case 2: state = .standby
            default: state = .unknown
            }

            discovered.append(
                DiscoveredConsole(
                    id: identifier.isEmpty ? address : identifier,
                    name: name.isEmpty ? (host.is_ps5 ? "PlayStation 5" : "PlayStation 4") : name,
                    address: address,
                    systemVersion: string(host.system_version),
                    runningAppName: runningApp,
                    isPS5: host.is_ps5,
                    target: Int32(host.target),
                    state: state
                )
            )
        }
    }

    let store = Unmanaged<ConsoleDiscoveryStore>.fromOpaque(context).takeUnretainedValue()
    Task { @MainActor in
        store.receive(discovered)
    }
}

private func string(_ value: UnsafePointer<CChar>?) -> String {
    value.map(String.init(cString:)) ?? ""
}

private func optionalString(_ value: UnsafePointer<CChar>?) -> String? {
    let result = string(value)
    return result.isEmpty ? nil : result
}
