import MapKit
import SwiftUI
import UniformTypeIdentifiers

struct MapHomeView: View {
    var activeTab: AppTab

    @EnvironmentObject private var session: SpoofSession
    @EnvironmentObject private var pairing: PairingStore

    @StateObject private var search = PlaceSearchCompleter()
    @State private var position: MapCameraPosition = .userLocation(fallback: .automatic)
    @State private var hasCenteredOnRealLocation = false
    @State private var searchText = ""
    @FocusState private var searchFocused: Bool

    @State private var waypoints: [CLLocationCoordinate2D] = []
    @State private var pendingRoutePoint: CLLocationCoordinate2D?
    @State private var routeCoords: [CLLocationCoordinate2D] = []
    @State private var isRouting = false
    @State private var showRouteSheet = false
    @State private var showFileImporter = false
    @State private var exportFormat: RouteExportFormat = .gpx
    @State private var pinSelected = false
    @State private var isDraggingPin = false
    @State private var suppressNextMapTap = false
    @State private var pinPlaceName: String?

    private var mapStyle: MapStyle {
        switch session.mapStyleIndex {
        case 1: return .hybrid(elevation: .realistic)
        case 2: return .imagery(elevation: .realistic)
        default: return .standard(elevation: .realistic)
        }
    }

    private var activeRoutePath: [CLLocationCoordinate2D] {
        if routeCoords.count > 1 { return routeCoords }
        if waypoints.count > 1 { return waypoints }
        return []
    }

    private var routePointCount: Int {
        max(waypoints.count, routeCoords.isEmpty ? 0 : waypoints.count)
    }

    private var estimatedMinutes: Int {
        let path = activeRoutePath
        guard path.count > 1 else { return 0 }
        return RouteBuilder.estimatedMinutes(
            for: path,
            speedMetersPerSecond: session.effectiveRouteSpeedMetersPerSecond
        )
    }

    var body: some View {
        ZStack {
            MapReader { proxy in
                Map(position: $position, interactionModes: .all) {
                    UserAnnotation()

                    if activeTab == .teleport, let pin = session.pin {
                        Annotation("", coordinate: pin, anchor: .bottom) {
                            MapDropPin(
                                selected: pinSelected,
                                isDragging: isDraggingPin,
                                onSelect: {
                                    searchFocused = false
                                    suppressNextMapTap = true
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                        pinSelected.toggle()
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                        suppressNextMapTap = false
                                    }
                                },
                                onRemove: {
                                    suppressNextMapTap = true
                                    withAnimation {
                                        session.pin = nil
                                        pinSelected = false
                                    }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                        suppressNextMapTap = false
                                    }
                                },
                                onDragBegan: {
                                    searchFocused = false
                                    suppressNextMapTap = true
                                    pinSelected = false
                                    isDraggingPin = true
                                },
                                onDragMoved: { globalPoint in
                                    if let coord = proxy.convert(globalPoint, from: .global) {
                                        session.pin = coord
                                    }
                                },
                                onDragEnded: {
                                    isDraggingPin = false
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        suppressNextMapTap = false
                                    }
                                }
                            )
                        }
                    }

                    if activeTab == .joystick, let current = session.simulated ?? session.realCoordinatePublished ?? session.realCoordinate {
                        Annotation("", coordinate: current) {
                            ZStack {
                                Circle()
                                    .fill(LocusTheme.accent.opacity(0.18))
                                    .frame(width: 40, height: 40)
                                Circle()
                                    .fill(LocusTheme.accent)
                                    .frame(width: 14, height: 14)
                                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
                            }
                        }
                    }

                    if activeTab == .route {
                        if activeRoutePath.count > 1 {
                            MapPolyline(coordinates: activeRoutePath)
                                .stroke(LocusTheme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }

                        ForEach(Array(waypoints.enumerated()), id: \.offset) { index, coord in
                            Annotation("", coordinate: coord) {
                                Circle()
                                    .fill(waypointColor(index: index, count: waypoints.count))
                                    .frame(width: 16, height: 16)
                                    .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                    .shadow(color: Color.black.opacity(0.22), radius: 3, y: 1)
                            }
                        }

                        if let pending = pendingRoutePoint {
                            Annotation("", coordinate: pending) {
                                ZStack {
                                    Circle()
                                        .fill(LocusTheme.accent.opacity(0.18))
                                        .frame(width: 28, height: 28)
                                    Circle()
                                        .stroke(LocusTheme.accent, style: StrokeStyle(lineWidth: 2.5, dash: [4, 3]))
                                        .frame(width: 28, height: 28)
                                    Circle()
                                        .fill(LocusTheme.accent)
                                        .frame(width: 9, height: 9)
                                }
                            }
                        }
                    }

                    if let sim = session.simulated, activeTab == .teleport {
                        Annotation("Spoof", coordinate: sim) {
                            Circle()
                                .fill(LocusTheme.accent.opacity(0.22))
                                .frame(width: 34, height: 34)
                                .overlay(
                                    Circle()
                                        .fill(LocusTheme.accent)
                                        .frame(width: 10, height: 10)
                                        .overlay(Circle().stroke(.white, lineWidth: 2))
                                )
                        }
                    }
                }
                .mapStyle(mapStyle)
                .mapControlVisibility(.hidden)
                .onTapGesture { point in
                    searchFocused = false
                    guard !suppressNextMapTap, !isDraggingPin else { return }
                    pinSelected = false
                    handleMapTap(at: point, proxy: proxy)
                }
            }

            VStack(spacing: 0) {
                topOverlay
                Spacer(minLength: 0)
                bottomCardOverlay
            }
        }
        .onAppear {
            session.startLocationUpdates()
            if !hasCenteredOnRealLocation, let real = session.realCoordinatePublished ?? session.realCoordinate {
                hasCenteredOnRealLocation = true
                centerMap(on: real, meters: 900)
            }
        }
        .onChange(of: session.realCoordinatePublished?.latitude) { _, _ in
            guard !hasCenteredOnRealLocation, !session.isSpoofing,
                  let real = session.realCoordinatePublished else { return }
            hasCenteredOnRealLocation = true
            centerMap(on: real, meters: 900)
        }
        .onChange(of: session.focusToken) { _, _ in
            if let target = session.focusCoordinate {
                hasCenteredOnRealLocation = true
                centerMap(on: target, meters: 1000)
            }
        }
        .onChange(of: session.pin?.latitude) { _, newValue in
            if newValue == nil { pinSelected = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: .locusImportGPX)) { note in
            guard let url = note.object as? URL else { return }
            importRouteFile(url)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.xml, .json, .commaSeparatedText, .data],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                importRouteFile(url)
            }
        }
        .sheet(isPresented: $showRouteSheet) {
            RoutePlannerSheet(
                waypoints: $waypoints,
                routeCoords: $routeCoords,
                isRouting: $isRouting,
                exportFormat: $exportFormat,
                onBuild: buildMultiWaypointRoute,
                onPlay: playRoute,
                onImport: { showFileImporter = true },
                onExport: exportRouteFile,
                onReverse: reverseRoute,
                onClear: clearRoute
            )
            .presentationDetents([.medium, .large])
        }
    }

    // MARK: - Top Overlay

    private var topOverlay: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(activeTab.title)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(LocusTheme.textPrimary)

            Spacer(minLength: 0)

            StatusBarView()

            if activeTab == .route {
                IconButton(systemName: "slider.horizontal.3") {
                    showRouteSheet = true
                }
            } else {
                IconButton(systemName: "location.fill") {
                    searchFocused = false
                    goToCurrentLocation()
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
    }

    // MARK: - Bottom Floating Card

    @ViewBuilder
    private var bottomCardOverlay: some View {
        VStack(spacing: 8) {
            if !searchText.isEmpty && !search.results.isEmpty && (activeTab == .teleport || activeTab == .route) {
                searchResultsList
            }

            Group {
                switch activeTab {
                case .teleport:
                    teleportCard
                case .joystick:
                    joystickCard
                case .route:
                    routeCard
                default:
                    EmptyView()
                }
            }
            .padding(14)
            .locusGlass(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 78)
    }

    private var teleportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchField(placeholder: "Search or paste coordinates")

            HStack {
                Text(currentPinText)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(LocusTheme.textPrimary)
                Spacer()
                if let pin = session.pin {
                    Button {
                        let name = session.suggestedFavoriteName(for: pin, fallback: pinPlaceName)
                        session.addFavorite(name: name, coordinate: pin)
                    } label: {
                        Image(systemName: "star")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(LocusTheme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Save to Places")
                }
            }
            .padding(.horizontal, 2)

            HStack(spacing: 10) {
                Button("Move here") {
                    searchFocused = false
                    if let parsed = CoordinateParser.parse(searchText) {
                        session.pin = parsed
                        centerMap(on: parsed)
                        searchText = ""
                        search.query = ""
                    } else if let pin = session.pin {
                        centerMap(on: pin)
                    }
                }
                .buttonStyle(LocusSecondaryButtonStyle())

                Button("Stop") {
                    session.stop(pairing: pairing)
                }
                .buttonStyle(LocusSecondaryButtonStyle())

                Button("Simulate") {
                    searchFocused = false
                    if let parsed = CoordinateParser.parse(searchText) {
                        session.teleport(to: parsed, pairing: pairing)
                        centerMap(on: parsed)
                        searchText = ""
                        search.query = ""
                    } else if let pin = session.pin {
                        session.teleport(to: pin, pairing: pairing)
                    } else {
                        session.lastError = "Tap the map or search a location first."
                    }
                }
                .buttonStyle(LocusPrimaryButtonStyle())
                .disabled(session.isBusy)
            }
        }
    }

    private var joystickCard: some View {
        HStack(spacing: 14) {
            JoystickPad { vector in
                if !session.joystickActive && (abs(vector.dx) > 0.08 || abs(vector.dy) > 0.08) {
                    session.startJoystick(pairing: pairing)
                }
                session.updateJoystick(vector: vector)
            }

            VStack(spacing: 10) {
                Text("\(session.displaySpeedKmh) km/h")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(LocusTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .center)

                HStack(spacing: 6) {
                    joystickModeButton(.walk)
                    joystickModeButton(.run)
                    joystickModeButton(.drive)
                }

                Button("Stop") {
                    session.stop(pairing: pairing)
                }
                .buttonStyle(LocusSecondaryButtonStyle())
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func joystickModeButton(_ mode: TravelMode) -> some View {
        let selected = session.travelMode == mode
        return Button(mode.title) {
            session.useCustomSpeed = false
            session.travelMode = mode
        }
        .buttonStyle(LocusSecondaryButtonStyle(isSelected: selected))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private var routeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            searchField(placeholder: "Search to add a point")

            HStack {
                if let pending = pendingRoutePoint {
                    Text("Selected: \(SpoofSession.coordinateLabel(pending))")
                        .font(.subheadline.weight(.medium).monospacedDigit())
                        .foregroundStyle(LocusTheme.accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else if routePointCount == 0 {
                    Text("Tap map, then press Add point")
                        .font(.subheadline)
                        .foregroundStyle(LocusTheme.textSecondary)
                } else {
                    Text("\(routePointCount) \(routePointCount == 1 ? "point" : "points") · \(session.displayRouteSpeedKmh) km/h · ≈ \(estimatedMinutes) min")
                        .font(.subheadline)
                        .foregroundStyle(LocusTheme.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                Spacer()
                if session.isRoutePlaying {
                    Button {
                        session.toggleRoutePause()
                    } label: {
                        Image(systemName: session.isRoutePaused ? "play.fill" : "pause.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(LocusTheme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 2)

            HStack(spacing: 10) {
                Button("Add point") {
                    searchFocused = false
                    if let parsed = CoordinateParser.parse(searchText) {
                        addWaypoint(parsed)
                        pendingRoutePoint = nil
                        searchText = ""
                        search.query = ""
                    } else if let pending = pendingRoutePoint {
                        addWaypoint(pending)
                        pendingRoutePoint = nil
                    } else {
                        showRouteSheet = true
                    }
                }
                .buttonStyle(LocusSecondaryButtonStyle(isSelected: pendingRoutePoint != nil))

                Button(isRouting ? "Building…" : "Preview") {
                    buildMultiWaypointRoute()
                }
                .buttonStyle(LocusSecondaryButtonStyle())
                .disabled(waypoints.count < 2 || isRouting)

                Button(session.isRoutePlaying ? "Stop" : "Drive") {
                    if session.isRoutePlaying {
                        session.stop(pairing: pairing)
                    } else {
                        playRoute()
                    }
                }
                .buttonStyle(LocusPrimaryButtonStyle(color: session.isRoutePlaying ? LocusTheme.danger : LocusTheme.accent))
            }
        }
    }

    // MARK: - Search UI

    private func searchField(placeholder: String) -> some View {
        HStack(spacing: 10) {
            TextField(placeholder, text: $searchText)
                .font(.subheadline)
                .foregroundStyle(LocusTheme.textPrimary)
                .textInputAutocapitalization(.words)
                .focused($searchFocused)
                .submitLabel(.search)
                .onSubmit {
                    submitSearch()
                }
                .onChange(of: searchText) { _, value in
                    // Skip network search when pasting numeric coordinates.
                    if CoordinateParser.parse(value) != nil {
                        search.query = ""
                        search.results = []
                    } else {
                        search.query = value
                    }
                }

            if !searchText.isEmpty {
                Button {
                    searchText = ""
                    search.query = ""
                    searchFocused = false
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(LocusTheme.textSecondary)
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(LocusTheme.textSecondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            Capsule()
                .fill(LocusTheme.surfaceMuted)
        )
    }

    private var searchResultsList: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(search.results.prefix(5), id: \.self) { item in
                Button {
                    select(completion: item)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(LocusTheme.textPrimary)
                        if !item.subtitle.isEmpty {
                            Text(item.subtitle)
                                .font(.caption)
                                .foregroundStyle(LocusTheme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().opacity(0.4)
            }
        }
        .locusGlass(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Helpers

    private var currentPinText: String {
        if let sim = session.simulated {
            return SpoofSession.coordinateLabel(sim)
        }
        if let pin = session.pin {
            return SpoofSession.coordinateLabel(pin)
        }
        return "Tap map to set pin"
    }

    private func waypointColor(index: Int, count: Int) -> Color {
        if index == 0 { return LocusTheme.routeStart }
        if index == count - 1 { return LocusTheme.routeEnd }
        return LocusTheme.routeMid
    }

    private func handleMapTap(at point: CGPoint, proxy: MapProxy) {
        guard let coord = proxy.convert(point, from: .local) else { return }
        if activeTab == .route {
            // Only place a pending pin — user confirms by tapping "Add point".
            pendingRoutePoint = coord
        } else {
            session.pin = coord
            pinPlaceName = nil
            pinSelected = false
        }
    }

    private func addWaypoint(_ coord: CLLocationCoordinate2D) {
        waypoints.append(coord)
        routeCoords.removeAll()
        centerMap(on: coord, meters: 1400)
    }

    private func submitSearch() {
        searchFocused = false
        if let parsed = CoordinateParser.parse(searchText) {
            if activeTab == .route {
                pendingRoutePoint = parsed
                centerMap(on: parsed, meters: 1400)
            } else {
                session.pin = parsed
                centerMap(on: parsed)
            }
            searchText = ""
            search.query = ""
        } else if let first = search.results.first {
            select(completion: first)
        }
    }

    private func select(completion: MKLocalSearchCompletion) {
        Task {
            let request = MKLocalSearch.Request(completion: completion)
            if let response = try? await MKLocalSearch(request: request).start(),
               let item = response.mapItems.first {
                let coord = item.placemark.coordinate
                let title = item.name ?? completion.title
                await MainActor.run {
                    if activeTab == .route {
                        pendingRoutePoint = coord
                        centerMap(on: coord, meters: 1400)
                    } else {
                        session.pin = coord
                        pinPlaceName = title
                        centerMap(on: coord, meters: 1200)
                        session.pushNamedRecent(name: title, coordinate: coord)
                    }
                    searchText = ""
                    search.query = ""
                    searchFocused = false
                }
            }
        }
    }

    private func centerMap(on coord: CLLocationCoordinate2D, meters: CLLocationDistance = 900) {
        withAnimation(.easeInOut(duration: 0.3)) {
            position = .region(MKCoordinateRegion(
                center: coord,
                latitudinalMeters: meters,
                longitudinalMeters: meters
            ))
        }
    }

    private func goToCurrentLocation() {
        if session.isSpoofing, let sim = session.simulated {
            centerMap(on: sim)
        } else if let real = session.realCoordinatePublished ?? session.realCoordinate {
            centerMap(on: real)
        } else {
            withAnimation(.easeInOut(duration: 0.3)) {
                position = .userLocation(followsHeading: false, fallback: .automatic)
            }
        }
    }

    private func buildMultiWaypointRoute() {
        guard waypoints.count >= 2 else {
            session.lastError = "Add at least 2 points to build a route."
            return
        }
        isRouting = true
        let snap = session.routeSnapToRoads
        let mode = session.routeTravelMode
        Task {
            do {
                let coords: [CLLocationCoordinate2D]
                if snap {
                    coords = try await RouteBuilder.multiWaypointRoute(waypoints: waypoints, mode: mode)
                } else {
                    coords = RouteBuilder.sample(coordinates: waypoints, every: 15)
                }
                await MainActor.run {
                    routeCoords = coords
                    isRouting = false
                }
            } catch {
                await MainActor.run {
                    isRouting = false
                    session.lastError = error.localizedDescription
                }
            }
        }
    }

    private func playRoute() {
        if routeCoords.count < 2 && waypoints.count >= 2 {
            let direct = RouteBuilder.sample(coordinates: waypoints, every: 12)
            routeCoords = direct
        }
        guard routeCoords.count >= 2 else {
            session.lastError = "Add at least 2 points first."
            return
        }
        showRouteSheet = false
        session.followRoute(routeCoords, waypoints: waypoints, pairing: pairing)
    }

    private func reverseRoute() {
        waypoints.reverse()
        routeCoords.reverse()
    }

    private func clearRoute() {
        waypoints.removeAll()
        routeCoords.removeAll()
        pendingRoutePoint = nil
    }

    private func importRouteFile(_ url: URL) {
        do {
            let coords = try GPXCodec.parse(url)
            let sampled = RouteBuilder.sample(coordinates: coords, every: 12)
            routeCoords = sampled
            if coords.count >= 2 {
                waypoints = [coords.first!, coords.last!]
                if coords.count > 2 {
                    waypoints.insert(coords[coords.count / 2], at: 1)
                }
            } else {
                waypoints = coords
            }
            if let first = coords.first {
                session.pin = first
                centerMap(on: first, meters: 1800)
            }
        } catch {
            session.lastError = error.localizedDescription
        }
    }

    private func exportRouteFile() {
        let path = routeCoords.isEmpty ? (session.recordedTrack.isEmpty ? waypoints : session.recordedTrack) : routeCoords
        guard !path.isEmpty else {
            session.lastError = "Nothing to export."
            return
        }
        let text = GPXCodec.export(path, format: exportFormat)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("Locus-Route.\(exportFormat.fileExtension)")
        do {
            try text.data(using: .utf8)?.write(to: url)
            let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
               let root = scene.keyWindow?.rootViewController {
                root.present(av, animated: true)
            }
        } catch {
            session.lastError = error.localizedDescription
        }
    }
}

private extension UIWindowScene {
    var keyWindow: UIWindow? { windows.first { $0.isKeyWindow } }
}

@MainActor
final class PlaceSearchCompleter: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    @Published var results: [MKLocalSearchCompletion] = []
    private let completer = MKLocalSearchCompleter()

    var query: String = "" {
        didSet {
            completer.queryFragment = query
        }
    }

    override init() {
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest]
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let items = completer.results
        Task { @MainActor in self.results = items }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.results = [] }
    }
}
