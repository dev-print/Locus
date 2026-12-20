import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    var isEmbeddedTab: Bool = false

    @EnvironmentObject private var pairing: PairingStore
    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss

    @State private var showImporter = false
    @State private var showPairOnDevice = false
    @State private var showNameEasterEgg = false
    @State private var tunnelIP = TunnelConfig.targetIP
    @State private var localDevVPNInstalled = LocalDevVPN.isInstalled
    @StateObject private var updater = UpdateChecker.shared
    @State private var showUpdateSheet = false
    @Environment(\.scenePhase) private var scenePhase

    private var supportsOnDevicePairing: Bool {
        if #available(iOS 27.0, *) { return true }
        return false
    }

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        return build.isEmpty ? short : "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    Picker("Theme", selection: $session.appearance) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Map style", selection: $session.mapStyleIndex) {
                        Text("Standard").tag(0)
                        Text("Hybrid").tag(1)
                        Text("Satellite").tag(2)
                    }
                }

                Section("Simulation") {
                    Toggle("Natural GPS drift", isOn: $session.driftEnabled)
                    if session.driftEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Drift radius")
                                Spacer()
                                Text(String(format: "%.1f m", session.driftRadiusMeters))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Slider(value: $session.driftRadiusMeters, in: 1...20, step: 0.5)
                                .tint(LocusTheme.accent)
                        }
                    }

                    Toggle("Smooth glide on teleport", isOn: $session.glideOnTeleport)
                    Toggle("Loop routes by default", isOn: $session.loopRoute)
                }

                Section {
                    Label {
                        Text(pairing.hasPairingFile ? "RPPairing file installed" : "No pairing file")
                    } icon: {
                        Image(systemName: pairing.hasPairingFile ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(pairing.hasPairingFile ? LocusTheme.statusGood : LocusTheme.statusWarn)
                    }

                    if supportsOnDevicePairing {
                        Button {
                            showPairOnDevice = true
                        } label: {
                            Label("Pair on this iPhone", systemImage: "iphone.gen3.radiowaves.left.and.right")
                        }
                    }

                    Button("Import RPPairing file…") { showImporter = true }
                    Button("Paste RPPairing from clipboard") {
                        do {
                            try pairing.importPairingFromClipboard()
                        } catch {
                            session.lastError = error.localizedDescription
                        }
                    }
                    if pairing.hasPairingFile {
                        Button("Remove pairing file", role: .destructive) {
                            try? pairing.removePairing()
                        }
                    }
                } header: {
                    Text("Developer pairing")
                } footer: {
                    Text(supportsOnDevicePairing
                         ? "On iOS 27, use Pair on this iPhone — no computer. Locus advertises a pairable host; confirm the 6-digit code under Settings › Privacy & Security › Developer Mode › Pair with Host. On older iOS, import an RPPairing file from idevice_pair (not a SideStore lockdown .mobiledevicepairing)."
                         : "Import an RPPairing file from idevice_pair (not a SideStore lockdown .mobiledevicepairing). If the file picker fails in LiveContainer, use Paste / Share → LiveContainer → Locus.")
                }

                Section {
                    TextField("Device tunnel IP", text: $tunnelIP)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit {
                            TunnelConfig.setTargetIP(tunnelIP)
                        }
                    LabeledContent("Status") {
                        Text(LocalDevVPN.isConnected ? "Connected" : "Not connected")
                            .foregroundStyle(LocalDevVPN.isConnected ? LocusTheme.statusGood : LocusTheme.statusWarn)
                    }
                    Button("Save tunnel IP") {
                        TunnelConfig.setTargetIP(tunnelIP)
                    }
                    Button {
                        if localDevVPNInstalled {
                            LocalDevVPN.openInstalled()
                        } else {
                            LocalDevVPN.openAppStore()
                        }
                    } label: {
                        Label(
                            localDevVPNInstalled ? "Open LocalDevVPN" : "Get LocalDevVPN (App Store)",
                            systemImage: localDevVPNInstalled ? "lock.shield.fill" : "arrow.down.app.fill"
                        )
                    }
                } header: {
                    Text("Tunnel")
                } footer: {
                    Text("Connect LocalDevVPN before teleporting. Default tunnel IP is 10.7.0.1. Start a spoof on Wi‑Fi first; it can keep working on cellular afterward.")
                }

                Section("Privacy") {
                    Text("Fully on-device. Favorites, recents, and simulation settings stay in UserDefaults. No accounts, no subscriptions, nothing uploaded.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Updates") {
                    HStack {
                        Text("Current version")
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            await updater.checkForUpdates(manual: true)
                            if updater.availableRelease != nil {
                                showUpdateSheet = true
                            }
                        }
                    } label: {
                        HStack {
                            Label(
                                updater.isChecking ? "Checking GitHub…" : "Check for updates",
                                systemImage: "arrow.triangle.2.circlepath.circle"
                            )
                            Spacer()
                            if updater.isChecking {
                                ProgressView()
                            } else if updater.availableRelease != nil {
                                Text("Update")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(LocusTheme.accent))
                            }
                        }
                    }
                    .disabled(updater.isChecking)

                    if let statusMessage = updater.statusMessage {
                        Text(statusMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("About") {
                    LabeledContent("Version", value: appVersion)
                    LabeledContent("Engine", value: "idevice DVT location simulation")
                    Text("Locus is free and open source (MIT). Every feature is unlocked with no Pro tier.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    VStack(spacing: 6) {
                        Button {
                            showNameEasterEgg = true
                        } label: {
                            Text("locus, n. — a place. From the Latin for where you are.")
                                .font(.footnote.italic())
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .buttonStyle(.plain)

                        Text("the2use")
                            .font(.caption2.weight(.semibold))
                            .tracking(1.6)
                            .foregroundStyle(LocusTheme.textSecondary.opacity(0.65))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                if !isEmbeddedTab {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            TunnelConfig.setTargetIP(tunnelIP)
                            dismiss()
                        }
                    }
                }
            }
            .sheet(isPresented: $showImporter) {
                PairingDocumentPicker(
                    onPick: { url in
                        showImporter = false
                        do {
                            try pairing.importPairing(from: url)
                        } catch {
                            session.lastError = error.localizedDescription
                        }
                    },
                    onCancel: { showImporter = false }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $showPairOnDevice) {
                PairOnDeviceView()
                    .environmentObject(pairing)
            }
            .fullScreenCover(isPresented: $showNameEasterEgg) {
                LocusEasterEggView()
            }
            .sheet(isPresented: $showUpdateSheet) {
                if let release = updater.availableRelease {
                    UpdateOnboardingSheet(release: release) {
                        updater.skip(version: release.version)
                        showUpdateSheet = false
                    }
                }
            }
            .onAppear {
                localDevVPNInstalled = LocalDevVPN.isInstalled
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    localDevVPNInstalled = LocalDevVPN.isInstalled
                }
            }
        }
    }
}

struct PlacesView: View {
    var isEmbeddedTab: Bool = false
    var onSelectPlace: (() -> Void)? = nil

    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore
    @Environment(\.dismiss) private var dismiss

    @State private var placeToRename: SavedPlace?
    @State private var renameText = ""
    @State private var filterText = ""

    private var filteredFavorites: [SavedPlace] {
        guard !filterText.isEmpty else { return session.favorites }
        return session.favorites.filter { $0.name.localizedCaseInsensitiveContains(filterText) }
    }

    private var filteredRecents: [SavedPlace] {
        guard !filterText.isEmpty else { return session.recents }
        return session.recents.filter { $0.name.localizedCaseInsensitiveContains(filterText) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let pin = session.pin {
                    Section {
                        Button {
                            let name = session.suggestedFavoriteName(for: pin)
                            session.addFavorite(name: name, coordinate: pin)
                        } label: {
                            Label("Save current pin to Favorites", systemImage: "star.circle.fill")
                                .foregroundStyle(LocusTheme.accent)
                        }
                    }
                }

                Section("Favorites") {
                    if filteredFavorites.isEmpty {
                        Text(filterText.isEmpty ? "Star a pin from Teleport to save it." : "No matching favorites.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filteredFavorites) { place in
                        placeButton(place)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    session.removeFavorite(place)
                                } label: {
                                    Label("Delete", systemImage: "trash.fill")
                                }
                                Button {
                                    placeToRename = place
                                    renameText = place.name
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                .tint(.gray)
                            }
                    }
                }

                Section("Recents") {
                    if filteredRecents.isEmpty {
                        Text(filterText.isEmpty ? "Teleports show up here." : "No matching recents.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(filteredRecents) { place in
                        placeButton(place)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    session.removeRecent(place)
                                } label: {
                                    Label("Delete", systemImage: "trash.fill")
                                }
                            }
                    }
                }
            }
            .navigationTitle("Places")
            .searchable(text: $filterText, prompt: "Filter saved places")
            .toolbar {
                if !isEmbeddedTab {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
            .alert("Rename Favorite", isPresented: Binding(
                get: { placeToRename != nil },
                set: { if !$0 { placeToRename = nil } }
            )) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {
                    placeToRename = nil
                }
                Button("Save") {
                    if let place = placeToRename {
                        session.renameFavorite(place, to: renameText)
                    }
                    placeToRename = nil
                }
            } message: {
                Text("Choose a name you’ll recognize later.")
            }
        }
    }

    private func placeButton(_ place: SavedPlace) -> some View {
        Button {
            session.pin = place.coordinate
            session.requestCameraFocus(on: place.coordinate)
            if pairing.hasPairingFile {
                session.teleport(to: place.coordinate, pairing: pairing)
            }
            if isEmbeddedTab {
                onSelectPlace?()
            } else {
                dismiss()
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(place.name)
                    .foregroundStyle(LocusTheme.textPrimary)
                Text(String(format: "%.5f, %.5f", place.latitude, place.longitude))
                    .font(.caption.monospaced())
                    .foregroundStyle(LocusTheme.textSecondary)
            }
        }
    }
}

// MARK: - GitHub Release Update Checker & Onboarding

struct GitHubReleaseInfo: Identifiable, Equatable {
    var id: String { tagName }
    let tagName: String
    let version: String
    let title: String
    let body: String
    let publishedAt: String
    let htmlURL: URL
    let ipaURL: URL?

    var highlights: [String] {
        body
            .components(separatedBy: .newlines)
            .map { line in
                line.trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: #"^[-*•]\s*"#, with: "", options: .regularExpression)
            }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .prefix(8)
            .map { $0 }
    }
}

@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published var isChecking = false
    @Published var availableRelease: GitHubReleaseInfo?
    @Published var statusMessage: String?

    private let repo = "dev-print/Locus"
    private let skippedVersionKey = "locus.update.skippedVersion"

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }

    func checkForUpdates(manual: Bool = false) async {
        guard !isChecking else { return }
        isChecking = true
        if manual { statusMessage = nil }
        defer { isChecking = false }

        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return }
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                if manual { statusMessage = "No published release found yet." }
                return
            }
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = json["tag_name"] as? String,
                  let htmlString = json["html_url"] as? String,
                  let htmlURL = URL(string: htmlString) else {
                if manual { statusMessage = "Unable to read release info." }
                return
            }

            let remoteVersion = tag.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
            let title = (json["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = (json["body"] as? String) ?? ""
            let publishedAt = (json["published_at"] as? String) ?? ""

            var ipaURL: URL?
            if let assets = json["assets"] as? [[String: Any]] {
                for asset in assets {
                    if let name = asset["name"] as? String,
                       name.lowercased().hasSuffix(".ipa"),
                       let dl = asset["browser_download_url"] as? String,
                       let parsed = URL(string: dl) {
                        ipaURL = parsed
                        break
                    }
                }
            }

            let info = GitHubReleaseInfo(
                tagName: tag,
                version: remoteVersion,
                title: (title?.isEmpty == false ? title! : "Locus \(tag)"),
                body: body,
                publishedAt: String(publishedAt.prefix(10)),
                htmlURL: htmlURL,
                ipaURL: ipaURL
            )

            if Self.isVersion(remoteVersion, newerThan: currentVersion) {
                let skipped = UserDefaults.standard.string(forKey: skippedVersionKey)
                if manual || skipped != remoteVersion {
                    availableRelease = info
                    statusMessage = "New update \(tag) available."
                }
            } else {
                availableRelease = nil
                if manual {
                    statusMessage = "You're up to date (\(currentVersion))."
                }
            }
        } catch {
            if manual {
                statusMessage = "Couldn't check for updates right now."
            }
        }
    }

    func skip(version: String) {
        UserDefaults.standard.set(version, forKey: skippedVersionKey)
        availableRelease = nil
    }

    private static func isVersion(_ lhs: String, newerThan rhs: String) -> Bool {
        let a = lhs.split(separator: ".").compactMap { Int($0) }
        let b = rhs.split(separator: ".").compactMap { Int($0) }
        let count = max(a.count, b.count)
        for i in 0..<count {
            let av = i < a.count ? a[i] : 0
            let bv = i < b.count ? b[i] : 0
            if av != bv { return av > bv }
        }
        return false
    }
}

struct UpdateOnboardingSheet: View {
    let release: GitHubReleaseInfo
    var onSkip: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    ZStack {
                        Circle()
                            .fill(LocusTheme.accent.opacity(0.14))
                            .frame(width: 76, height: 76)
                        Image(systemName: "arrow.down.app.fill")
                            .font(.system(size: 36, weight: .semibold))
                            .foregroundStyle(LocusTheme.accent)
                    }
                    .padding(.top, 12)

                    VStack(spacing: 6) {
                        Text("Update Available")
                            .font(.title2.bold())
                            .foregroundStyle(LocusTheme.textPrimary)
                        Text(release.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(LocusTheme.accent)
                        if !release.publishedAt.isEmpty {
                            Text("Released \(release.publishedAt)")
                                .font(.caption)
                                .foregroundStyle(LocusTheme.textSecondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("What's New")
                            .font(.headline)
                            .foregroundStyle(LocusTheme.textPrimary)

                        if release.highlights.isEmpty {
                            Text("Includes bug fixes, performance improvements, and the latest IPA build from GitHub.")
                                .font(.subheadline)
                                .foregroundStyle(LocusTheme.textSecondary)
                        } else {
                            ForEach(release.highlights, id: \.self) { item in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(LocusTheme.accent)
                                        .font(.subheadline)
                                        .padding(.top, 2)
                                    Text(item)
                                        .font(.subheadline)
                                        .foregroundStyle(LocusTheme.textPrimary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .locusGlass(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(spacing: 10) {
                        Button {
                            openURL(release.ipaURL ?? release.htmlURL)
                        } label: {
                            Label(
                                release.ipaURL != nil ? "Download & Install IPA" : "Open Release on GitHub",
                                systemImage: "arrow.down.circle.fill"
                            )
                        }
                        .buttonStyle(LocusPrimaryButtonStyle())

                        if release.ipaURL != nil {
                            Button("View release notes on GitHub") {
                                openURL(release.htmlURL)
                            }
                            .buttonStyle(LocusSecondaryButtonStyle())
                        }

                        Button("Skip this version", role: .cancel) {
                            onSkip()
                        }
                        .font(.subheadline)
                        .foregroundStyle(LocusTheme.textSecondary)
                        .padding(.top, 4)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Later") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Post-Install / Post-Update "What's New" Sheet

struct WhatsNewItem: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let detail: String
}

enum WhatsNewStore {
    private static let key = "locus.app.lastSeenVersion"

    static var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3"
    }

    static var shouldShow: Bool {
        UserDefaults.standard.string(forKey: key) != currentVersion
    }

    static func markSeen() {
        UserDefaults.standard.set(currentVersion, forKey: key)
    }

    static let currentHighlights: [WhatsNewItem] = [
        WhatsNewItem(
            icon: "circle.lefthalf.filled",
            title: "Dark Mode & Liquid Glass",
            detail: "Choose System, Light, or Dark appearance in Settings with adaptive Liquid Glass styling."
        ),
        WhatsNewItem(
            icon: "map.fill",
            title: "Satellite Zoom Fixed",
            detail: "Smooth pinch-to-zoom and panning now work properly in Standard, Hybrid, and Satellite map modes."
        ),
        WhatsNewItem(
            icon: "point.topleft.down.to.point.bottomright.curvepath",
            title: "Dedicated Route Settings",
            detail: "Preview map taps before adding points, set custom route speeds, pause at waypoints, loop, or snap to roads."
        ),
        WhatsNewItem(
            icon: "location.fill",
            title: "Smart Real Location & Joystick",
            detail: "Starts at your real location, preserves map state across tabs, and walks off your current position."
        ),
        WhatsNewItem(
            icon: "arrow.down.app.fill",
            title: "In-App GitHub Updater",
            detail: "Automatically notifies you when a new IPA release is published on GitHub."
        )
    ]
}

struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        ZStack {
                            Circle()
                                .fill(LocusTheme.accent.opacity(0.14))
                                .frame(width: 72, height: 72)
                            Image(systemName: "sparkles")
                                .font(.system(size: 32, weight: .semibold))
                                .foregroundStyle(LocusTheme.accent)
                        }
                        Text("What's New in v\(WhatsNewStore.currentVersion)")
                            .font(.title2.bold())
                            .foregroundStyle(LocusTheme.textPrimary)
                        Text("Here’s what changed in this version of Locus.")
                            .font(.subheadline)
                            .foregroundStyle(LocusTheme.textSecondary)
                    }
                    .padding(.top, 12)

                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(WhatsNewStore.currentHighlights) { item in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: item.icon)
                                    .font(.title3)
                                    .foregroundStyle(LocusTheme.accent)
                                    .frame(width: 28)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(LocusTheme.textPrimary)
                                    Text(item.detail)
                                        .font(.footnote)
                                        .foregroundStyle(LocusTheme.textSecondary)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .locusGlass(.regular, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                    Button("Continue") {
                        WhatsNewStore.markSeen()
                        dismiss()
                    }
                    .buttonStyle(LocusPrimaryButtonStyle())
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .interactiveDismissDisabled()
        .presentationDetents([.large])
    }
}
