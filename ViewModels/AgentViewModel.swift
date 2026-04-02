import SwiftUI

/// Bridges WearablesViewModel and LiveSession.
/// Drives the 1-second video frame loop and exposes connect/disconnect to the UI.
@MainActor
class AgentViewModel: ObservableObject {
    let liveSession = LiveSession()

    private var wearables: WearablesViewModel?
    private var frameTask: Task<Void, Never>?

    func setup(wearables: WearablesViewModel) {
        self.wearables = wearables
    }

    // MARK: - Connect / Disconnect

    func connect() {
        Task {
            await liveSession.connect()
            if liveSession.isConnected { startFrameLoop() }
        }
    }

    func disconnect() {
        frameTask?.cancel()
        frameTask = nil
        liveSession.disconnect()
    }

    // MARK: - Frame loop

    /// Samples the latest glasses frame every second and sends it to Gemini Live.
    private func startFrameLoop() {
        frameTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000) // 1s
                guard
                    let self,
                    self.liveSession.isConnected,
                    let frameData = self.wearables?.latestFrameData
                else { continue }
                self.liveSession.sendVideoFrame(frameData)
            }
        }
    }

    // MARK: - Trigger: Scene change detection
    //
    // TODO: Subscribe to wearables.videoFramePublisher and detect scene changes.
    //       When the diff between consecutive grayscale frames exceeds ~0.15,
    //       call liveSession.sendVideoFrame(frameData) immediately (don't wait for the 1s timer).
    //       Suggested file: Services/SceneChangeDetector.swift using vImage mean abs diff.

    // MARK: - Trigger: Voice command
    //
    // The Live API already listens to the mic — the user can just speak naturally.
    // Gemini will respond when it hears something directed at it.
    // No separate wake-word detection needed unless you want a push-to-talk model.
}
