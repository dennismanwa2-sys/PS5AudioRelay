import AVFAudio
import Combine
import Foundation
import Network

final class RelayDriver: @unchecked Sendable {
    let audio = AudioPlayer()
    private let worker = DispatchQueue(label: "relay.session.lifecycle", qos: .userInitiated)
    private var handle: OpaquePointer?
    weak var model: RelayModel?
    init(model: RelayModel) { self.model = model }

    func start(_ console: RegisteredConsole, address: String, buffer: UInt32, adaptive: Bool) {
        audio.setBuffer(buffer, adaptive: adaptive)
        worker.async { [self] in
            var error: Int32 = 0
            handle = address.withCString { host in
                console.registrationKey.withUnsafeBytes { auth in
                    console.key.withUnsafeBytes { key in
                        tp_play_session_create(true, host, auth.bindMemory(to: UInt8.self).baseAddress, console.registrationKey.count,
                            key.bindMemory(to: UInt8.self).baseAddress, console.key.count,
                            640, 360, 30, 1000, 0, relayEvent, relayVideo, relaySettings, relayFrame,
                            Unmanaged.passUnretained(self).toOpaque(), &error)
                    }
                }
            }
            guard let handle else { report(9, error, "Cannot create session (\(error))."); return }
            let result = tp_play_session_start(handle)
            if result != 0 { report(9, result, "Cannot start session (\(result)).") }
        }
    }
    func stop() {
        worker.async { [self] in
            if let handle {
                tp_play_session_stop(handle)
                tp_play_session_destroy(handle) // joins protocol callbacks before freeing context
                self.handle = nil
            }
            audio.stop()
        }
    }
    func loginPIN(_ pin: String) {
        worker.async { [self] in
            guard let handle else { return }
            pin.withCString { _ = tp_play_session_set_login_pin(handle, $0) }
        }
    }
    func metrics() {
        worker.async { [self] in
            guard let handle else { return }
            var frames: UInt64 = 0, concealed: UInt64 = 0
            relay_session_metrics(handle, &frames, &concealed)
            let f = frames, c = concealed
            Task { @MainActor [weak self] in
                guard let self, let model = self.model, model.driver === self else { return }
                model.audioLoss = f == 0 ? nil : Double(c) * 100 / Double(f)
            }
        }
    }
    func report(_ type: Int32, _ value: Int32, _ message: String?) {
        Task { @MainActor [self] in
            guard let model, model.driver === self else { return }
            model.event(type, value, message)
        }
    }
}

private let relayEvent: @convention(c) (Int32, Int32, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = { type, value, message, context in
    guard let context else { return }
    let driver = Unmanaged<RelayDriver>.fromOpaque(context).takeUnretainedValue()
    // Core messages are deliberately excluded: they may contain session material.
    driver.report(type, value, nil)
}
private let relayVideo: @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutableRawPointer?) -> Bool = { _, _, _ in true }
private let relaySettings: @convention(c) (UInt32, UInt32, UnsafeMutableRawPointer?) -> Void = { channels, rate, context in
    guard let context else { return }
    Unmanaged<RelayDriver>.fromOpaque(context).takeUnretainedValue().audio.configure(channels: channels, sampleRate: rate)
}
private let relayFrame: @convention(c) (UnsafePointer<Int16>?, Int, UnsafeMutableRawPointer?) -> Void = { samples, count, context in
    guard let samples, let context else { return }
    Unmanaged<RelayDriver>.fromOpaque(context).takeUnretainedValue().audio.enqueue(samples, count)
}

@MainActor
final class RelayModel: ObservableObject {
    @Published var status = "Ready to link your PS5"
    @Published var output = "iPad"
    @Published var bufferMS = 80.0
    @Published var adaptive = true
    @Published var bufferedMS = 0.0
    @Published var effectiveBufferMS = 80.0
    @Published var localLatencyMS = 0.0
    @Published var audioLoss: Double?
    @Published var underruns: UInt64 = 0
    @Published var active = false
    @Published var needsLoginPIN = false
    fileprivate var driver: RelayDriver?
    let discovery = ConsoleDiscoveryStore()
    let store = RegisteredConsoleStore()
    private var selected: RegisteredConsole?
    private var wanted = false
    private var attempt = 0
    private var connectedAt = Date()
    private var retryTask: Task<Void, Never>?
    private var timer: AnyCancellable?
    private var notifications: [NSObjectProtocol] = []
    private let pathMonitor = NWPathMonitor()
    private var interrupted = false

    init() {
        guard relay_core_abi_compatible() else {
            status = "Protocol binary mismatch. Rebuild the app."
            return
        }
        if ProcessInfo.processInfo.arguments.contains("--core-self-test") {
            let passed = relay_core_self_test()
            UserDefaults.standard.set(passed, forKey: "coreSelfTestPassed")
            UserDefaults.standard.set(store.storageError == nil, forKey: "keychainReadPassed")
            UserDefaults.standard.synchronize()
            guard passed else { status = "Offline protocol lifecycle test failed"; return }
        }
        bufferMS = UserDefaults.standard.object(forKey: "bufferMS") as? Double ?? 80
        adaptive = UserDefaults.standard.object(forKey: "adaptive") as? Bool ?? true
        updateOutput()
        timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        for name in [AVAudioSession.routeChangeNotification, AVAudioSession.mediaServicesWereResetNotification] {
            let reset = name == AVAudioSession.mediaServicesWereResetNotification
            notifications.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    let previous = self.output
                    self.updateOutput()
                    if self.wanted && (reset || self.output != previous) { self.recover("Audio output changed") }
                }
            })
        }
        notifications.append(NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
            let resume = ((note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0) & AVAudioSession.InterruptionOptions.shouldResume.rawValue) != 0
            Task { @MainActor in
                guard let self else { return }
                self.interrupted = began
                if began { self.driver?.stop(); self.driver = nil; self.status = "Audio interrupted" }
                else if self.wanted && resume { self.recover("Resuming audio") }
                else if !began { self.disconnect(); self.status = "Interruption ended. Tap Connect to resume." }
            }
        })
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.wanted else { return }
                if available && self.driver == nil { self.recover("Wi-Fi available") }
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "relay.network"))
    }
    func connect(_ console: RegisteredConsole) {
        disconnect(); selected = console; wanted = true; active = true; attempt = 0
        begin()
    }
    private func begin() {
        guard wanted, !interrupted, let console = selected else { return }
        discovery.stopDiscovery()
        status = "Connecting to \(console.nickname)…"; needsLoginPIN = false
        connectedAt = Date(); audioLoss = nil
        let address = discovery.console(matching: console)?.address ?? console.address
        let driver = RelayDriver(model: self); self.driver = driver
        driver.start(console, address: address, buffer: UInt32(bufferMS), adaptive: adaptive)
    }
    func disconnect() {
        wanted = false; active = false; retryTask?.cancel(); retryTask = nil
        driver?.stop(); driver = nil; needsLoginPIN = false
        status = "Disconnected"; bufferedMS = 0; localLatencyMS = 0; audioLoss = nil
    }
    private func recover(_ reason: String) {
        guard wanted, !interrupted, retryTask == nil else { return }
        driver?.stop(); driver = nil
        attempt += 1
        let delay = min(15, 1 << min(attempt - 1, 4))
        status = "\(reason). Retrying in \(delay)s…"
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            // Bounded discovery updates addresses after DHCP changes.
            if let selected = self.selected {
                self.discovery.updateRegisteredConsoles(self.store.consoles)
                _ = await self.discovery.discoverConsole(matching: selected)
            }
            guard !Task.isCancelled else { return }
            self.retryTask = nil; self.begin()
        }
    }
    func applyBuffer() {
        UserDefaults.standard.set(bufferMS, forKey: "bufferMS")
        UserDefaults.standard.set(adaptive, forKey: "adaptive")
        driver?.audio.setBuffer(UInt32(bufferMS), adaptive: adaptive)
    }
    fileprivate func event(_ type: Int32, _ value: Int32, _ message: String?) {
        switch type {
        case 0: status = "Receiving game audio"; connectedAt = Date()
        case 1: needsLoginPIN = true; status = value == 0 ? "PS5 login passcode required" : "Incorrect login passcode"
        case 9: recover(message ?? "Remote Play ended (\(value))")
        default: break
        }
    }
    func sendLoginPIN(_ value: String) { driver?.loginPIN(value); needsLoginPIN = false; connectedAt = Date() }
    private func tick() {
        updateOutput()
        guard let driver, !interrupted else { return }
        let s = driver.audio.snapshot()
        bufferedMS = s.bufferedMS; effectiveBufferMS = s.targetMS; underruns = s.underruns
        localLatencyMS = s.bufferedMS + 30 + AVAudioSession.sharedInstance().outputLatency * 1000
        driver.metrics()
        if let error = s.error { recover(error); return }
        if s.staleSeconds < 2 && Date().timeIntervalSince(connectedAt) > 30 { attempt = 0 }
        if !needsLoginPIN && Date().timeIntervalSince(connectedAt) > 15 && s.staleSeconds > 5 {
            recover(s.error ?? "Audio stopped arriving")
        } else if !needsLoginPIN && Date().timeIntervalSince(connectedAt) > 15 && s.outputStaleSeconds > 3 {
            recover("Audio output stopped advancing")
        }
    }
    private func updateOutput() {
        output = AVAudioSession.sharedInstance().currentRoute.outputs.map(\.portName).joined(separator: ", ")
        if output.isEmpty { output = "System default" }
    }
}
