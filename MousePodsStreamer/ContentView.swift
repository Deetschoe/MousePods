import SwiftUI

struct ContentView: View {
    @StateObject private var streamer = MotionStreamer()

    var body: some View {
        NavigationStack {
            Form {
                Section("Mac Target") {
                    HStack {
                        Image(systemName: "desktopcomputer")
                            .foregroundColor(.secondary)
                        TextField("Mac IP address (e.g. 192.168.1.5)", text: $streamer.targetIP)
                            .keyboardType(.decimalPad)
                            .autocorrectionDisabled()
                    }
                    Text("Port: \(MotionStreamer.port)  — check MousePods menu bar on Mac for its IP")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Section("AirPods") {
                    HStack {
                        Circle()
                            .fill(streamer.isConnected ? Color.green : Color.gray)
                            .frame(width: 10, height: 10)
                        Text(streamer.airPodsStatus)
                            .font(.subheadline)
                    }
                }

                Section("Stream") {
                    if streamer.isStreaming {
                        HStack {
                            Image(systemName: "waveform")
                                .foregroundColor(.green)
                            Text("Streaming — \(streamer.packetCount) packets sent")
                                .font(.subheadline)
                        }

                        Button("Stop") {
                            streamer.stopStreaming()
                        }
                        .foregroundColor(.red)
                    } else {
                        Button("Start Streaming") {
                            streamer.startStreaming()
                        }
                        .disabled(streamer.targetIP.trimmingCharacters(in: .whitespaces).isEmpty)
                        .buttonStyle(.borderedProminent)
                    }
                }

                Section("Debug") {
                    Text(streamer.clickDebug)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(streamer.clickDebug.contains("sent") ? .green : .secondary)
                    Button("Test Click (tap to verify Mac receives it)") {
                        streamer.sendClick()
                    }
                    .disabled(!streamer.isStreaming)
                    Text(streamer.caseDebug)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Section("How it works") {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Put AirPods Pro in your ears", systemImage: "airpodspro")
                        Label("Enter your Mac's IP (shown in MousePods menu)", systemImage: "network")
                        Label("Tap Start — your head controls the Mac cursor", systemImage: "cursorarrow.motionlines")
                        Label("Press AirPods Pro stem once = left click", systemImage: "hand.point.up")
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                }
            }
            .navigationTitle("MousePods Streamer")
            .navigationBarTitleDisplayMode(.large)
        }
    }
}

#Preview {
    ContentView()
}
