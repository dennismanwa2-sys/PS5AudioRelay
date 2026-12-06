import SwiftUI

@main
struct PS5AudioRelayApp: App {
    @StateObject private var relay = RelayModel()
    var body: some Scene {
        WindowGroup { RelayView(model: relay, discovery: relay.discovery, store: relay.store) }
    }
}
