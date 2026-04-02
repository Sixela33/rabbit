import SwiftUI

/// Persistent configuration for the Rabbit agent (stored in UserDefaults via @AppStorage).
class AgentConfig: ObservableObject {
    static let shared = AgentConfig()

    @AppStorage("rabbit.apiKey")
    var apiKey: String = ""

    @AppStorage("rabbit.modelId")
    var modelId: String = "gemini-3.1-flash-live-preview"

    @AppStorage("rabbit.voice")
    var voice: String = "Zephyr"

    @AppStorage("rabbit.systemPrompt")
    var systemPrompt: String = """
        You are a helpful AI assistant embedded in smart glasses. \
        You observe the world through the camera and provide brief, conversational commentary. \
        Be proactive — point out interesting, useful, or relevant things you see. \
        Keep responses short and natural, as if talking to someone on a walk.
        """

    private init() {}
}
