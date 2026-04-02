import SwiftUI

struct ContentView: View {
    @EnvironmentObject var wearables: WearablesViewModel
    @EnvironmentObject var agent: AgentViewModel

    @State private var showSettings = false

    private var session: LiveSession { agent.liveSession }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Glasses connection status
                StatusBarView()
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(Color(.systemGroupedBackground))

                Divider()

                // Speaking indicator
                if session.isConnected {
                    SpeakingIndicator(isActive: session.isModelSpeaking)
                        .padding(.vertical, 12)
                }

                // Transcript or empty state
                if session.transcript.isEmpty {
                    emptyState
                } else {
                    transcriptList
                }

                // Error banner
                if let err = session.connectionError {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.white)
                        .padding(10)
                        .frame(maxWidth: .infinity)
                        .background(Color.red.opacity(0.85))
                }

                // Connect / Disconnect button
                ConnectButton()
                    .padding([.horizontal, .bottom])
                    .padding(.top, 8)
            }
            .navigationTitle("Rabbit")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: session.isConnected ? "waveform" : "waveform.slash")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text(emptyStateLabel)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Spacer()
        }
    }

    private var emptyStateLabel: String {
        if session.isConnecting { return "Connecting to Gemini…" }
        if session.isConnected  { return "Listening — just speak, or look around" }
        if !wearables.isStreaming { return "Waiting for glasses to connect" }
        return "Tap \"Start Agent\" to begin"
    }

    // MARK: - Transcript

    private var transcriptList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(session.transcript) { entry in
                        TranscriptRow(entry: entry)
                    }
                }
                .padding()
            }
            .onChange(of: session.transcript.count) { _ in
                if let last = session.transcript.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
    }
}

// MARK: - Status bar

private struct StatusBarView: View {
    @EnvironmentObject var wearables: WearablesViewModel

    var body: some View {
        HStack(spacing: 12) {
            StatusPill(label: wearables.registrationState, color: regColor)
            StatusPill(
                label: wearables.isStreaming ? "Streaming" : "Not streaming",
                color: wearables.isStreaming ? .green : .orange
            )
            Spacer()
            if !wearables.hasDevices {
                Button("Register") { wearables.register() }
                    .font(.caption.bold())
            }
        }
        .font(.caption)
    }

    private var regColor: Color {
        let s = wearables.registrationState.lowercased()
        if s.contains("registered") && !s.contains("un") { return .green }
        if s.contains("registering") { return .yellow }
        return .red
    }
}

private struct StatusPill: View {
    let label: String
    let color: Color
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(color.opacity(0.15))
        .clipShape(Capsule())
    }
}

// MARK: - Speaking indicator

private struct SpeakingIndicator: View {
    let isActive: Bool
    @State private var animating = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<5) { i in
                Capsule()
                    .fill(isActive ? Color.blue : Color.secondary.opacity(0.4))
                    .frame(width: 4, height: isActive ? CGFloat.random(in: 8...28) : 8)
                    .animation(
                        isActive
                            ? .easeInOut(duration: 0.35).repeatForever().delay(Double(i) * 0.07)
                            : .default,
                        value: animating
                    )
            }
        }
        .frame(height: 32)
        .onChange(of: isActive) { active in animating = active }
        .onAppear { animating = isActive }
    }
}

// MARK: - Connect button

private struct ConnectButton: View {
    @EnvironmentObject var wearables: WearablesViewModel
    @EnvironmentObject var agent: AgentViewModel

    private var session: LiveSession { agent.liveSession }

    var body: some View {
        Button {
            if session.isConnected {
                agent.disconnect()
            } else {
                agent.connect()
            }
        } label: {
            HStack(spacing: 10) {
                if session.isConnecting {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: session.isConnected ? "stop.circle.fill" : "play.circle.fill")
                }
                Text(buttonLabel)
                    .fontWeight(.semibold)
            }
            .font(.title3)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(buttonColor)
            .cornerRadius(16)
        }
        .disabled(session.isConnecting || !wearables.isStreaming)
    }

    private var buttonLabel: String {
        if session.isConnecting { return "Connecting…" }
        if session.isConnected  { return "Stop Agent" }
        return "Start Agent"
    }

    private var buttonColor: Color {
        guard wearables.isStreaming else { return .gray }
        if session.isConnecting { return .blue.opacity(0.6) }
        return session.isConnected ? .red : .blue
    }
}

// MARK: - Transcript row

private struct TranscriptRow: View {
    let entry: TranscriptEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(entry.timestamp, style: .time)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text(entry.text)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .background(Color(.secondarySystemGroupedBackground))
                .cornerRadius(10)
        }
        .id(entry.id)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
