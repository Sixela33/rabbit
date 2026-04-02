import Foundation
import AVFoundation

/// Manages a persistent WebSocket connection to the Gemini Live API.
///
/// Handles three concurrent pipelines:
///   1. Mic → 16kHz PCM → WebSocket (continuous)
///   2. Video frames → JPEG → WebSocket (1 frame/sec, driven by AgentViewModel)
///   3. WebSocket → PCM audio → AVAudioPlayerNode (Gemini's voice)
///
/// Gemini handles speech synthesis — no TTS or BackgroundAudioKeepAlive needed.
/// The AVAudioEngine running keeps the app alive in the background natively.
class LiveSession: ObservableObject {
    @Published var isConnected = false
    @Published var isConnecting = false
    @Published var isModelSpeaking = false
    @Published var transcript: [TranscriptEntry] = []
    @Published var connectionError: String?

    private let config = AgentConfig.shared
    private var webSocketTask: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?

    // Audio engine — mic input + Gemini voice output
    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()

    // MARK: - Connect / Disconnect

    func connect() async {
        guard !isConnected, !isConnecting else { return }
        setMain(\.isConnecting, true)
        setMain(\.connectionError, nil)

        guard !config.apiKey.isEmpty else {
            setMain(\.connectionError, "API key missing — open Settings.")
            setMain(\.isConnecting, false)
            return
        }

        let urlString = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent?key=\(config.apiKey)"
        guard let url = URL(string: urlString) else {
            setMain(\.connectionError, "Invalid URL. Check your model ID in Settings.")
            setMain(\.isConnecting, false)
            return
        }

        do {
            let task = URLSession(configuration: .default).webSocketTask(with: url)
            task.resume()
            webSocketTask = task

            try await sendSetup(task: task)
            try await waitForSetupComplete(task: task)

            setupAudioPlayback()
            startMicCapture(wsTask: task)
            try engine.start()

            setMain(\.isConnected, true)
            setMain(\.isConnecting, false)

            receiveTask = Task { [weak self] in await self?.receiveLoop(task: task) }

        } catch {
            setMain(\.connectionError, error.localizedDescription)
            setMain(\.isConnecting, false)
            cleanup()
        }
    }

    func disconnect() {
        cleanup()
        setMain(\.isConnected, false)
        setMain(\.isConnecting, false)
        setMain(\.isModelSpeaking, false)
    }

    // MARK: - Send video frame (called by AgentViewModel every ~1s)

    func sendVideoFrame(_ data: Data) {
        guard let task = webSocketTask else { return }
        sendJSON(task: task, [
            "realtimeInput": [
                "mediaChunks": [[
                    "mimeType": "image/jpeg",
                    "data": data.base64EncodedString()
                ]]
            ]
        ])
    }

    // MARK: - Setup

    private func sendSetup(task: URLSessionWebSocketTask) async throws {
        let msg: [String: Any] = [
            "setup": [
                "model": "models/\(config.modelId)",
                "generationConfig": [
                    "responseModalities": ["AUDIO"],
                    "mediaResolution": "MEDIA_RESOLUTION_MEDIUM",
                    "speechConfig": [
                        "voiceConfig": [
                            "prebuiltVoiceConfig": [
                                "voiceName": config.voice
                            ]
                        ]
                    ]
                ],
                "systemInstruction": [
                    "parts": [["text": config.systemPrompt]]
                ],
                "contextWindowCompression": [
                    "triggerTokens": 104857,
                    "slidingWindow": ["targetTokens": 52428]
                ]
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: msg)
        guard let text = String(data: data, encoding: .utf8) else { throw LiveError.encodingFailed }
        try await task.send(.string(text))
    }

    private func waitForSetupComplete(task: URLSessionWebSocketTask) async throws {
        for _ in 0..<20 {
            let msg = try await task.receive()
            if case .string(let s) = msg,
               let d = s.data(using: .utf8),
               let json = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
               json["setupComplete"] != nil {
                return
            }
        }
        throw LiveError.setupTimeout
    }

    // MARK: - Receive loop

    private func receiveLoop(task: URLSessionWebSocketTask) async {
        while !Task.isCancelled {
            do {
                let msg = try await task.receive()
                if case .string(let text) = msg {
                    handleServerMessage(text)
                }
            } catch {
                if !Task.isCancelled {
                    setMain(\.connectionError, "Connection lost: \(error.localizedDescription)")
                    setMain(\.isConnected, false)
                }
                break
            }
        }
    }

    private func handleServerMessage(_ text: String) {
        guard
            let data = text.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let serverContent = json["serverContent"] as? [String: Any]
        else { return }

        if let modelTurn = serverContent["modelTurn"] as? [String: Any],
           let parts = modelTurn["parts"] as? [[String: Any]] {
            for part in parts {
                // Gemini voice audio — play directly
                if let inlineData = part["inlineData"] as? [String: Any],
                   let b64 = inlineData["data"] as? String,
                   let audioData = Data(base64Encoded: b64) {
                    setMain(\.isModelSpeaking, true)
                    playPCMAudio(audioData)
                }
                // Text transcript (subtitle/log for the screen)
                if let txt = part["text"] as? String, !txt.isEmpty {
                    let entry = TranscriptEntry(role: .model, text: txt)
                    DispatchQueue.main.async { [weak self] in
                        self?.transcript.append(entry)
                    }
                }
            }
        }

        if (serverContent["turnComplete"] as? Bool) == true {
            setMain(\.isModelSpeaking, false)
        }
    }

    // MARK: - Audio: playback (Gemini's voice)

    private func setupAudioPlayback() {
        engine.attach(playerNode)
        // Gemini sends 24kHz mono PCM
        let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
        engine.connect(playerNode, to: engine.mainMixerNode, format: format)
    }

    private func playPCMAudio(_ data: Data) {
        let sampleCount = data.count / 2
        guard sampleCount > 0 else { return }

        let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(sampleCount)) else { return }
        buffer.frameLength = AVAudioFrameCount(sampleCount)

        // Convert Int16 → Float32 for AVAudioPlayerNode
        let floatPtr = buffer.floatChannelData![0]
        data.withUnsafeBytes { raw in
            let int16Ptr = raw.bindMemory(to: Int16.self)
            for i in 0..<sampleCount {
                floatPtr[i] = Float(int16Ptr[i]) / 32768.0
            }
        }

        playerNode.scheduleBuffer(buffer)
        if !playerNode.isPlaying { playerNode.play() }
    }

    // MARK: - Audio: mic capture → Gemini

    private func startMicCapture(wsTask: URLSessionWebSocketTask) {
        let inputNode = engine.inputNode
        let nativeFormat = inputNode.outputFormat(forBus: 0)
        let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16000,
            channels: 1,
            interleaved: true
        )!
        guard let converter = AVAudioConverter(from: nativeFormat, to: targetFormat) else {
            print("[LiveSession] Could not create mic converter")
            return
        }

        // wsTask and converter are captured directly — no self access on the audio thread
        inputNode.installTap(onBus: 0, bufferSize: 4096, format: nativeFormat) { [wsTask, converter, targetFormat] buffer, _ in
            let ratio = targetFormat.sampleRate / nativeFormat.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
            guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

            var consumed = false
            converter.convert(to: out, error: nil) { _, status in
                if consumed { status.pointee = .noDataNow; return nil }
                status.pointee = .haveData
                consumed = true
                return buffer
            }

            guard out.frameLength > 0, let int16Ptr = out.int16ChannelData?[0] else { return }
            let audioData = Data(bytes: int16Ptr, count: Int(out.frameLength) * 2)

            guard
                let jsonData = try? JSONSerialization.data(withJSONObject: [
                    "realtimeInput": [
                        "mediaChunks": [[
                            "mimeType": "audio/pcm;rate=16000",
                            "data": audioData.base64EncodedString()
                        ]]
                    ]
                ]),
                let jsonText = String(data: jsonData, encoding: .utf8)
            else { return }

            // URLSessionWebSocketTask.send(completionHandler:) is thread-safe
            wsTask.send(.string(jsonText)) { _ in }
        }
    }

    // MARK: - Helpers

    private func sendJSON(task: URLSessionWebSocketTask, _ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else { return }
        task.send(.string(text)) { _ in }
    }

    private func cleanup() {
        receiveTask?.cancel()
        receiveTask = nil
        if engine.isRunning {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        playerNode.stop()
        webSocketTask?.cancel(with: .goingAway, reason: nil)
        webSocketTask = nil
    }

    private func setMain<T>(_ keyPath: ReferenceWritableKeyPath<LiveSession, T>, _ value: T) {
        DispatchQueue.main.async { [weak self] in self?[keyPath: keyPath] = value }
    }
}

// MARK: - Supporting types

struct TranscriptEntry: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let role: Role
    let text: String

    enum Role { case model }
}

enum LiveError: LocalizedError {
    case notConnected
    case setupTimeout
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .notConnected:   return "Not connected to Gemini Live."
        case .setupTimeout:   return "Timed out waiting for setup confirmation from Gemini."
        case .encodingFailed: return "Failed to encode message."
        }
    }
}
