import SwiftUI
import NetworkExtension

struct RootView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @State private var selectedTab: AppTab = .teleport

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                switch selectedTab {
                case .teleport, .joystick, .route:
                    MapHomeView(activeTab: selectedTab)
                case .places:
                    PlacesView(isEmbeddedTab: true) {
                        selectedTab = .teleport
                    }
                case .settings:
                    SettingsView(isEmbeddedTab: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            LocusTabBar(selectedTab: $selectedTab)
        }
        .background(Color.white.ignoresSafeArea())
        .onChange(of: selectedTab) { _, newTab in
            if newTab == .joystick && !session.joystickActive && pairing.hasPairingFile {
                // Keep joystick ready for instant dragging once user taps or drags.
            } else if newTab != .joystick && session.joystickActive {
                session.stopJoystick()
            }
        }
        .alert("Locus", isPresented: Binding(
            get: { session.lastError != nil },
            set: { if !$0 { session.lastError = nil } }
        )) {
            Button("OK", role: .cancel) { session.lastError = nil }
        } message: {
            Text(session.lastError ?? "")
        }
    }
}

struct LocusTabBar: View {
    @Binding var selectedTab: AppTab

    var body: some View {
        VStack(spacing: 0) {
            Divider()
                .overlay(Color.black.opacity(0.06))

            HStack(spacing: 0) {
                ForEach(AppTab.allCases) { tab in
                    let isSelected = selectedTab == tab
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 4) {
                            tabIcon(for: tab, selected: isSelected)
                                .frame(height: 24)
                            Text(tab.title)
                                .font(.caption2.weight(isSelected ? .semibold : .medium))
                        }
                        .foregroundStyle(isSelected ? LocusTheme.accent : LocusTheme.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 9)
                        .padding(.bottom, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Color.white)
        }
    }

    @ViewBuilder
    private func tabIcon(for tab: AppTab, selected: Bool) -> some View {
        switch tab {
        case .teleport:
            Image(systemName: selected ? "mappin.circle.fill" : "mappin.and.ellipse")
                .font(.system(size: 21, weight: .semibold))
        case .joystick:
            ZStack {
                Circle()
                    .stroke(selected ? LocusTheme.accent : LocusTheme.textSecondary, lineWidth: selected ? 2.5 : 2.2)
                    .frame(width: 21, height: 21)
                Circle()
                    .fill(selected ? LocusTheme.accent : LocusTheme.textSecondary)
                    .frame(width: 5.5, height: 5.5)
            }
        case .route:
            Image(systemName: "car.fill")
                .font(.system(size: 20, weight: .semibold))
        case .places:
            Image(systemName: "star.fill")
                .font(.system(size: 20, weight: .semibold))
        case .settings:
            Image(systemName: selected ? "gearshape.fill" : "gearshape")
                .font(.system(size: 20, weight: .semibold))
        }
    }
}

struct StatusBarView: View {
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.scenePhase) private var scenePhase

    @State private var tunnelConnected = LocalDevVPN.isConnected

    private var statusColor: Color {
        switch session.status {
        case .idle:
            return tunnelConnected ? LocusTheme.textSecondary : LocusTheme.statusWarn
        case .connecting, .reconnecting:
            return LocusTheme.statusWarn
        case .active:
            return LocusTheme.statusGood
        case .dropped:
            return LocusTheme.statusBad
        }
    }

    private var label: String {
        switch session.status {
        case .idle:
            return tunnelConnected ? "Ready" : "Connect VPN"
        case .connecting:
            return "Connecting"
        case .active:
            return "Active"
        case .reconnecting:
            return "Reconnecting"
        case .dropped:
            return "Dropped"
        }
    }

    var body: some View {
        Group {
            if case .idle = session.status, !tunnelConnected {
                Button(action: LocalDevVPN.openOrInstall) {
                    pill
                }
                .buttonStyle(.plain)
            } else {
                pill
            }
        }
        .onAppear { refreshTunnel() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshTunnel() }
        }
        .onChange(of: session.status) { _, _ in
            refreshTunnel()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NEVPNStatusDidChange)) { _ in
            refreshTunnel()
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                refreshTunnel()
            }
        }
    }

    private var pill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(LocusTheme.textPrimary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .locusGlass(.regular, in: Capsule())
    }

    private func refreshTunnel() {
        tunnelConnected = LocalDevVPN.isConnected
    }
}

struct IconButton: View {
    let systemName: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 40)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .locusGlass(.regular, in: Circle())
        .foregroundStyle(LocusTheme.textPrimary)
    }
}
