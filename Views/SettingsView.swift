import SwiftUI

struct SettingsView: View {
    @ObservedObject private var config = AgentConfig.shared
    @Environment(\.dismiss) private var dismiss

    private let voices = ["Zephyr", "Puck", "Charon", "Kore", "Fenrir", "Aoede"]

    var body: some View {
        NavigationView {
            Form {
                Section {
                    SecureField("API Key", text: $config.apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()

                    TextField("Model ID", text: $config.modelId)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Gemini Live API")
                } footer: {
                    Text("Get your API key at aistudio.google.com. Model: gemini-3.1-flash-live-preview")
                }

                Section("Voice") {
                    Picker("Voice", selection: $config.voice) {
                        ForEach(voices, id: \.self) { Text($0).tag($0) }
                    }
                    .pickerStyle(.menu)
                }

                Section {
                    TextEditor(text: $config.systemPrompt)
                        .frame(minHeight: 140)
                } header: {
                    Text("System Prompt")
                } footer: {
                    Text("Changes take effect on the next connection.")
                }

                Section {
                    Button("Reset to defaults", role: .destructive) {
                        config.apiKey = ""
                        config.modelId = "gemini-3.1-flash-live-preview"
                        config.voice = "Zephyr"
                        config.systemPrompt = """
                            You are a helpful AI assistant embedded in smart glasses. \
                            You observe the world through the camera and provide brief, conversational commentary. \
                            Be proactive — point out interesting, useful, or relevant things you see. \
                            Keep responses short and natural, as if talking to someone on a walk.
                            """
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}
