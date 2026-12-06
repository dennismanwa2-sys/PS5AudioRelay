import SwiftUI
import AVKit

struct OutputPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView(); view.prioritizesVideoDevices = false; return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct RelayView: View {
    @ObservedObject var model: RelayModel
    @ObservedObject var discovery: ConsoleDiscoveryStore
    @ObservedObject var store: RegisteredConsoleStore
    @State private var linking: DiscoveredConsole?
    @State private var address = ""
    @State private var scanning = false
    @State private var loginPIN = ""
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(model.status, systemImage: model.active ? "waveform" : "speaker.wave.2")
                        .font(.headline).accessibilityAddTraits(.updatesFrequently)
                    LabeledContent("Output", value: model.output)
                    HStack {
                        Text("Choose audio output"); Spacer(); OutputPicker().frame(width: 44, height: 44)
                    }
                    Text("Pair your soundbar in iPad Settings → Bluetooth. The app follows the iPad’s selected output.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if model.active { Button("Disconnect", role: .destructive) { model.disconnect() } }
                    if model.needsLoginPIN {
                        SecureField("PS5 user login passcode", text: $loginPIN).keyboardType(.numberPad)
                        Button("Send passcode") { model.sendLoginPIN(loginPIN); loginPIN = "" }.disabled(loginPIN.isEmpty)
                    }
                }
                Section("Audio stability") {
                    LabeledContent("Minimum buffer", value: "\(Int(model.bufferMS)) ms")
                    Slider(value: $model.bufferMS, in: 40...250, step: 10).accessibilityLabel("Audio buffer milliseconds")
                        .onChange(of: model.bufferMS) { _, _ in model.applyBuffer() }
                    Toggle("Increase buffer after interruptions", isOn: $model.adaptive)
                        .onChange(of: model.adaptive) { _, _ in model.applyBuffer() }
                    Text("Start at 80 ms. Raise the buffer if audio breaks up. A larger buffer adds delay. Adaptive buffering rises by 20 ms after an underrun, up to 250 ms.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Live diagnostics") {
                    LabeledContent("Buffered audio", value: "\(Int(model.bufferedMS)) ms")
                    LabeledContent("Effective buffer target", value: "\(Int(model.effectiveBufferMS)) ms")
                    LabeledContent("Local latency estimate", value: model.active ? "\(Int(model.localLatencyMS)) ms" : "—")
                    LabeledContent("Unrecovered audio frame loss", value: model.audioLoss.map { String(format: "%.2f%%", $0) } ?? "—")
                    LabeledContent("Playback underruns", value: String(model.underruns))
                    Text("Latency includes queued PCM, the 30 ms output queue, and Apple’s output latency estimate. Network and PS5 encoding delay are additional. Loss counts concealed audio frames after packet recovery, rather than raw Wi-Fi packet loss. Bluetooth may add substantial delay.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("Your consoles") {
                    ForEach(store.consoles) { console in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(console.nickname).font(.headline)
                            Text(console.address).font(.caption).foregroundStyle(.secondary)
                            HStack {
                                Button("Connect") { model.connect(console) }.disabled(model.active)
                                Spacer()
                                Button("Wake") { notice = discovery.wake(console) ?? "Wake request sent." }
                                Button("Forget", role: .destructive) { store.remove(console) }.disabled(model.active)
                            }.buttonStyle(.bordered)
                        }
                    }
                    if store.consoles.isEmpty { Text("Link the secondary account you already use for Remote Play.") }
                    if let error = store.storageError { Text(error).foregroundStyle(.red) }
                }
                Section("Find and link PS5") {
                    Button(scanning ? "Searching…" : "Find PS5 on Wi-Fi") { scan() }.disabled(scanning || model.active)
                    ForEach(discovery.consoles) { console in
                        Button("Link \(console.name) · \(console.address)") { linking = console }.disabled(model.active)
                    }
                    if let error = discovery.errorMessage { Text(error).foregroundStyle(.red) }
                    TextField("Or enter PS5 IP address", text: $address)
                        .keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Link this address") {
                        let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
                        linking = DiscoveredConsole(id: host, name: "PS5", address: host, systemVersion: "", runningAppName: nil,
                            isPS5: true, target: 1_000_100, state: .unknown)
                    }.disabled(address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.active)
                    Text("Keep PS5 and iPad on the same LAN. If discovery is unavailable, enter the address shown in PS5 Settings → Network → Connection Status. Guest Wi-Fi may block local devices.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section("About") {
                    Text("Native audio receiver • No video decoding or rendering • Background audio enabled")
                    Text("Version 0.1.0 • Built on TP Play, chiaki-ng, Chiaki and Opus. GNU AGPL v3 with upstream OpenSSL permission. Not affiliated with Sony.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Video is dropped before decoding. A 360p/30, 1 Mbps video profile is requested because these implementations do not expose a verified server-side audio-only mode.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("PS5 Audio Relay")
            .sheet(item: $linking) { console in LinkConsoleView(console: console, store: store) }
            .alert("PS5 Audio Relay", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("OK") { notice = nil }
            } message: { Text(notice ?? "") }
            .task { if store.consoles.isEmpty { scan() } }
        }
    }
    private func scan() {
        scanning = true; discovery.start()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            discovery.stopDiscovery(); scanning = false
        }
    }
}

struct LinkConsoleView: View {
    let console: DiscoveredConsole
    @ObservedObject var store: RegisteredConsoleStore
    @StateObject private var registration = ConsoleRegistration()
    @StateObject private var resolver = PSNAccountIDResolver()
    @State private var account = ""
    @State private var pin = ""
    @State private var redirect = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    private var accountData: Data? {
        guard let data = Data(base64Encoded: account.trimmingCharacters(in: .whitespacesAndNewlines)), data.count == 8 else { return nil }
        return data
    }
    private var validPIN: UInt32? {
        guard pin.count == 8, pin.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return UInt32(pin)
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Link \(console.name)") {
                    Text("On PS5 open Settings → System → Remote Play → Link Device. Enter the 8-digit code below. Use the secondary PSN account so your main account can keep playing with its controller.")
                    TextField("PSN account ID (Base64, 8 decoded bytes)", text: $account)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("8-digit link code", text: $pin).keyboardType(.numberPad)
                    Button("Link console") {
                        guard let data = accountData, let code = validPIN else { return }
                        registration.start(console: console, accountID: data, pin: code, store: store)
                        pin = ""
                    }.disabled(accountData == nil || validPIN == nil || registration.state == .registering)
                    switch registration.state {
                    case .registering: ProgressView("Registering…")
                    case .succeeded: Label("Linked. Keys saved in iPad Keychain.", systemImage: "checkmark.circle"); Button("Done") { dismiss() }
                    case .failed(let error): Text(error).foregroundStyle(.red)
                    case .canceled: Text("Canceled")
                    case .idle: EmptyView()
                    }
                }
                Section("Find your account ID") {
                    Text("If you already have the Base64 account ID from Chiaki, enter it above. Otherwise sign in with Sony in Safari and paste the final redirect URL here. This URL contains a temporary authorization code; keep it on this iPad.")
                    Button("Open Sony sign-in") { openURL(PSNAccountIDResolver.loginURL) }
                    SecureField("Final redirect URL", text: $redirect).textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Get account ID") {
                        Task { if let value = await resolver.resolve(from: redirect) { account = value }; redirect = "" }
                    }.disabled(redirect.isEmpty || resolver.isLoading)
                    if resolver.isLoading { ProgressView() }
                    if let error = resolver.errorMessage { Text(error).foregroundStyle(.red) }
                    Text("Sony receives the sign-in and lookup requests. Passwords are entered only on Sony’s site. The app stores console keys in Keychain and does not store Sony tokens or your password.").font(.footnote)
                }
            }.navigationTitle("Link PS5").toolbar { Button("Close") { registration.cancel(); dismiss() } }
        }.interactiveDismissDisabled(registration.state == .registering)
    }
}
