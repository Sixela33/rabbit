import SwiftUI
import MWDATCore
import AVFoundation

@main
struct RabbitApp: App {
    @StateObject private var wearables = WearablesViewModel()
    @StateObject private var agent = AgentViewModel()

    init() {
        // playAndRecord: we both capture mic (→ Gemini) and play Gemini's voice
        // defaultToSpeaker: routes output to the loudspeaker, not the earpiece
        // allowBluetooth: supports AirPods and Bluetooth headsets
        do {
            try AVAudioSession.sharedInstance().setCategory(
                .playAndRecord,
                mode: .default,
                options: [.defaultToSpeaker, .allowBluetooth, .mixWithOthers]
            )
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            print("[Audio] Session setup failed: \(error)")
        }

        do {
            try Wearables.configure()
        } catch {
            assertionFailure("Wearables SDK configuration failed: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(wearables)
                .environmentObject(agent)
                .onOpenURL { url in
                    Task { _ = try? await Wearables.shared.handleUrl(url) }
                }
                .task {
                    agent.setup(wearables: wearables)
                }
        }
    }
}
