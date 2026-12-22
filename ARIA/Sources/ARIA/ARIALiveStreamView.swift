import SwiftUI

/// Real-time device feed over the handheld's `/ws` WebSocket. Start/stop the stream,
/// watch new devices arrive, and export the on-phone `live_session.json` log.
struct ARIALiveStreamView: View {
    @StateObject private var ws: WebSocketManager
    @State private var showShare = false

    init() {
        // Point the socket at whatever host the HTTP client is using (default 192.168.4.1).
        _ws = StateObject(wrappedValue: WebSocketManager(baseURL: ARIAClient().baseURL))
    }

    var body: some View {
        VStack(spacing: 8) {
            statusCard
            controls
            if ws.highValueCount > 0 {
                Text("⚠️ \(ws.highValueCount) high-value target\(ws.highValueCount == 1 ? "" : "s") this session")
                    .font(FinchTheme.monoSmall.bold())
                    .foregroundStyle(FinchTheme.alpr)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
            }
            feed
        }
        .background(FinchTheme.background.ignoresSafeArea())
        .navigationTitle("Live Stream")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showShare) { ShareSheet(items: [LiveSessionLogger.fileURL]) }
        .onDisappear { ws.stop() }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(ws.isConnected ? FinchTheme.ok : FinchTheme.muted)
                    .frame(width: 8, height: 8)
                Text(ws.statusMessage)
                    .font(FinchTheme.monoSmall)
                    .foregroundStyle(FinchTheme.textSecondary)
                    .lineLimit(1)
            }
            Text("\(ws.totalReceived) received · \(ws.liveDevices.count) shown")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(FinchTheme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(FinchCardBackground())
        .padding(.horizontal, 10)
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Button(ws.isConnected ? "Stop Live Stream" : "Start Live Stream") {
                ws.isConnected ? ws.stop() : ws.start()
            }
            .buttonStyle(FinchOutlineButtonStyle())

            Button {
                showShare = true
            } label: {
                Label("Share Log", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(FinchOutlineButtonStyle())
            .disabled(!ws.logger.hasLog)
        }
        .padding(.horizontal, 10)
    }

    private var feed: some View {
        Group {
            if ws.liveDevices.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "dot.radiowaves.left.and.right")
                        .font(.largeTitle).foregroundStyle(FinchTheme.muted)
                    Text(ws.isConnected
                         ? "Waiting for the handheld to detect a new device…"
                         : "Tap Start Live Stream. Join ARIA-Setup Wi-Fi first.")
                        .font(FinchTheme.monoSmall)
                        .foregroundStyle(FinchTheme.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                List(ws.liveDevices) { device in
                    LiveDeviceRow(device: device)
                        .listRowBackground(FinchTheme.surface)
                }
                .scrollContentBackground(.hidden)
            }
        }
    }
}

private struct LiveDeviceRow: View {
    let device: ARIALiveDevice

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(device.mac)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(FinchTheme.textPrimary)
                    if let hv = device.highValueLabel {
                        Text(hv.uppercased())
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(FinchTheme.alpr.opacity(0.25)))
                            .foregroundStyle(FinchTheme.alpr)
                    }
                }
                Text("\(device.displayType) · \(device.vendor.isEmpty ? "unknown vendor" : device.vendor)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(FinchTheme.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(device.rssi) dBm")
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(FinchTheme.accent)
                Text(device.band.uppercased())
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(FinchTheme.muted)
            }
        }
        .padding(.vertical, 2)
    }
}
