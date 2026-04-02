import SwiftUI
import MWDATCore
import MWDATCamera

/// Manages registration with Meta AI, device observation, and the always-on StreamSession.
/// Exposes `latestFrameData` — a JPEG snapshot of the most recent video frame — for LiveSession.
@MainActor
class WearablesViewModel: ObservableObject {
    @Published var registrationState: String = "Unknown"
    @Published var hasDevices = false
    @Published var isStreaming = false

    /// Most recent frame from the glasses as JPEG, updated at video frame rate (~7fps).
    /// Read by AgentViewModel every 1s — not @Published to avoid unnecessary SwiftUI re-renders.
    private(set) var latestFrameData: Data?

    private let wearables = Wearables.shared
    private var session: StreamSession?
    private var stateToken: Any?
    private var frameToken: Any?

    init() {
        Task { await observeRegistration() }
        Task { await observeDevices() }
        startStream()
    }

    // MARK: - Registration

    func register() {
        try? wearables.startRegistration()
    }

    private func observeRegistration() async {
        for await state in wearables.registrationStateStream() {
            self.registrationState = "\(state)"
        }
    }

    private func observeDevices() async {
        for await devices in wearables.devicesStream() {
            self.hasDevices = !devices.isEmpty
        }
    }

    // MARK: - Stream

    func startStream() {
        let config = StreamSessionConfig(
            videoCodec: .raw,
            resolution: .medium,    // 504×896
            frameRate: 7
        )
        let selector = AutoDeviceSelector(wearables: wearables)
        let s = StreamSession(streamSessionConfig: config, deviceSelector: selector)
        self.session = s

        stateToken = s.statePublisher.listen { [weak self] state in
            Task { @MainActor in
                self?.isStreaming = (state == .streaming)
            }
        }

        // Keep the latest JPEG frame available for the Live API's 1s sampling loop
        frameToken = s.videoFramePublisher.listen { [weak self] frame in
            guard let image = frame.makeUIImage(),
                  let jpeg = image.jpegData(compressionQuality: 0.7) else { return }
            Task { @MainActor in self?.latestFrameData = jpeg }
        }

        Task { await s.start() }
    }
}
