import SwiftUI
import NetworkExtension

struct RootView: View {
    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @StateObject private var updater = UpdateChecker.shared
    @State private var selectedTab: AppTab = .teleport
    @State private var showUpdateOnboarding = false
    @State private var showWhatsNew = false

    private var isMapTab: Bool {
        selectedTab == .teleport || selectedTab == .joystick || selectedTab == .route
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                // Keep MapHomeView mounted at all times so switching to Places or Settings
                // never resets the camera, waypoints, routes, or search state.
                MapHomeView(activeTab: selectedTab)
                    .opacity(isMapTab ? 1 : 0)
                    .allowsHitTesting(isMapTab)

                if selectedTab == .places {
                    PlacesView(isEmbeddedTab: true) {
                        selectedTab = .teleport
                    }
                    .transition(.opacity)
                }

                if selectedTab == .settings {
                    SettingsView(isEmbeddedTab: true)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, isMapTab ? 0 : 72)

            LocusTabBar(selectedTab: $selectedTab)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .onChange(of: selectedTab) { _, newTab in
            if newTab != .joystick && session.joystickActive {
                session.stopJoystick()
            }
        }
        .onAppear {
            if WhatsNewStore.shouldShow {
                showWhatsNew = true
            }
        }
        .sheet(isPresented: $showWhatsNew) {
            WhatsNewSheet()
        }
        .task {
            await updater.checkForUpdates(manual: false)
            if !showWhatsNew && updater.availableRelease != nil {
                showUpdateOnboarding = true
            }
        }
        .sheet(isPresented: $showUpdateOnboarding) {
            if let release = updater.availableRelease {
                UpdateOnboardingSheet(release: release) {
                    updater.skip(version: release.version)
                    showUpdateOnboarding = false
                }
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
        HStack(spacing: 0) {
            ForEach(AppTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        tabIcon(for: tab, selected: isSelected)
                            .frame(height: 22)
                        Text(tab.title)
                            .font(.caption2.weight(isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? LocusTheme.accent : LocusTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(LocusTheme.accent.opacity(0.12))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 3)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
        .locusGlass(.regular, in: Capsule())
    }

    @ViewBuilder
    private func tabIcon(for tab: AppTab, selected: Bool) -> some View {
        switch tab {
        case .teleport:
            Image(systemName: selected ? "mappin.circle.fill" : "mappin.and.ellipse")
                .font(.system(size: 20, weight: .semibold))
        case .joystick:
            ZStack {
                Circle()
                    .stroke(selected ? LocusTheme.accent : LocusTheme.textSecondary, lineWidth: selected ? 2.4 : 2.0)
                    .frame(width: 20, height: 20)
                Circle()
                    .fill(selected ? LocusTheme.accent : LocusTheme.textSecondary)
                    .frame(width: 5.5, height: 5.5)
            }
        case .route:
            Image(systemName: "car.fill")
                .font(.system(size: 19, weight: .semibold))
        case .places:
            Image(systemName: "star.fill")
                .font(.system(size: 19, weight: .semibold))
        case .settings:
            Image(systemName: selected ? "gearshape.fill" : "gearshape")
                .font(.system(size: 19, weight: .semibold))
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
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .locusGlass(.clear, in: Capsule())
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
                .frame(width: 38, height: 38)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .locusGlass(.interactive, in: Circle())
        .foregroundStyle(LocusTheme.textPrimary)
    }
}
