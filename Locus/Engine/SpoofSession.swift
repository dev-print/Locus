import CoreLocation
import Foundation
import MapKit
import SwiftUI
import UIKit
import UserNotifications

enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum AppTab: String, CaseIterable, Identifiable {
    case teleport
    case joystick
    case route
    case places
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .teleport: return "Teleport"
        case .joystick: return "Joystick"
        case .route: return "Route"
        case .places: return "Places"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .teleport: return "mappin.circle.fill"
        case .joystick: return "dot.circle"
        case .route: return "car.fill"
        case .places: return "star.fill"
        case .settings: return "target"
        }
    }
}

enum TravelMode: String, CaseIterable, Identifiable {
    case walk, run, cycle, drive, flight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .walk: return "Walk"
        case .run: return "Run"
        case .cycle: return "Cycle"
        case .drive: return "Drive"
        case .flight: return "Flight"
        }
    }

    var icon: String {
        switch self {
        case .walk: return "figure.walk"
        case .run: return "figure.run"
        case .cycle: return "bicycle"
        case .drive: return "car.fill"
        case .flight: return "airplane"
        }
    }

    /// Base meters per second before natural variation.
    var baseSpeed: CLLocationSpeed {
        switch self {
        case .walk: return 1.4      // ~5 km/h
        case .run: return 3.3       // ~12 km/h
        case .cycle: return 5.6     // ~20 km/h
        case .drive: return 7.78    // ~28 km/h
        case .flight: return 222.2  // ~800 km/h
        }
    }

    var defaultKmh: Double {
        baseSpeed * 3.6
    }

    var mkTransportType: MKDirectionsTransportType {
        switch self {
        case .walk, .run: return .walking
        case .cycle, .drive, .flight: return .automobile
        }
    }
}

enum SpoofStatus: Equatable {
    case idle
    case connecting
    case active
    case reconnecting
    case dropped(String)

    var label: String {
        switch self {
        case .idle: return "Not Spoofing"
        case .connecting: return "Starting…"
        case .active: return "Spoofing"
        case .reconnecting: return "Reconnecting…"
        case .dropped: return "Interrupted"
        }
    }

    var isDropped: Bool {
        if case .dropped = self { return true }
        return false
    }
}

@MainActor
final class SpoofSession: ObservableObject {
    @Published var status: SpoofStatus = .idle
    @Published var pin: CLLocationCoordinate2D? = nil
    @Published var simulated: CLLocationCoordinate2D?
    @Published var realCoordinatePublished: CLLocationCoordinate2D?
    @Published var focusCoordinate: CLLocationCoordinate2D?
    @Published var focusToken = UUID()
    @Published var travelMode: TravelMode = .drive {
        didSet {
            if !useCustomSpeed {
                customSpeedKmh = travelMode.defaultKmh
            }
        }
    }
    @Published var mapStyleIndex: Int = 0
    @Published var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: appearanceKey) }
    }
    @Published var lastError: String?
    @Published var isBusy = false
    @Published var joystickActive = false

    // Wander-style free simulation features (no Pro plans)
    @Published var driftEnabled: Bool {
        didSet { UserDefaults.standard.set(driftEnabled, forKey: driftEnabledKey) }
    }
    @Published var driftRadiusMeters: Double {
        didSet { UserDefaults.standard.set(driftRadiusMeters, forKey: driftRadiusKey) }
    }
    @Published var glideOnTeleport: Bool {
        didSet { UserDefaults.standard.set(glideOnTeleport, forKey: glideKey) }
    }
    @Published var loopRoute: Bool {
        didSet { UserDefaults.standard.set(loopRoute, forKey: loopRouteKey) }
    }
    @Published var useCustomSpeed = false
    @Published var customSpeedKmh: Double = 28.0

    // Dedicated route-only settings
    @Published var routeTravelMode: TravelMode {
        didSet {
            UserDefaults.standard.set(routeTravelMode.rawValue, forKey: routeModeKey)
            if !routeUseOwnSpeed {
                routeSpeedKmh = routeTravelMode.defaultKmh
            }
        }
    }
    @Published var routeUseOwnSpeed: Bool {
        didSet { UserDefaults.standard.set(routeUseOwnSpeed, forKey: routeUseOwnSpeedKey) }
    }
    @Published var routeSpeedKmh: Double {
        didSet { UserDefaults.standard.set(routeSpeedKmh, forKey: routeSpeedKey) }
    }
    @Published var routeSpeedVariation: Bool {
        didSet { UserDefaults.standard.set(routeSpeedVariation, forKey: routeVariationKey) }
    }
    @Published var routeSnapToRoads: Bool {
        didSet { UserDefaults.standard.set(routeSnapToRoads, forKey: routeSnapKey) }
    }
    @Published var routePauseAtWaypoints: Bool {
        didSet { UserDefaults.standard.set(routePauseAtWaypoints, forKey: routePauseKey) }
    }
    @Published var routeWaypointDwellSeconds: Double {
        didSet { UserDefaults.standard.set(routeWaypointDwellSeconds, forKey: routeDwellKey) }
    }

    @Published var isRoutePaused = false
    @Published var isRoutePlaying = false

    // Route recording
    @Published var isRecording = false
    @Published var recordedTrack: [CLLocationCoordinate2D] = []

    @Published var favorites: [SavedPlace] = []
    @Published var recents: [SavedPlace] = []

    private var resendTimer: Timer?
    private var healthTimer: Timer?
    private var joystickTimer: Timer?
    private var routeTask: Task<Void, Never>?
    private var glideTask: Task<Void, Never>?
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    private var joystickVector: CGVector = .zero
    private let locationKeeper = BackgroundKeepAlive()

    private let favoritesKey = "locus.favorites"
    private let recentsKey = "locus.recents"
    private let driftEnabledKey = "locus.drift.enabled"
    private let driftRadiusKey = "locus.drift.radius"
    private let glideKey = "locus.glide.enabled"
    private let loopRouteKey = "locus.route.loop"
    private let routeModeKey = "locus.route.mode"
    private let routeUseOwnSpeedKey = "locus.route.useOwnSpeed"
    private let routeSpeedKey = "locus.route.speedKmh"
    private let routeVariationKey = "locus.route.variation"
    private let routeSnapKey = "locus.route.snapToRoads"
    private let routePauseKey = "locus.route.pauseAtWaypoints"
    private let routeDwellKey = "locus.route.dwellSeconds"
    private let appearanceKey = "locus.appearance"

    init() {
        favorites = SavedPlace.load(key: favoritesKey)
        recents = SavedPlace.load(key: recentsKey)
        let savedAppearance = UserDefaults.standard.string(forKey: appearanceKey) ?? AppAppearance.system.rawValue
        appearance = AppAppearance(rawValue: savedAppearance) ?? .system
        driftEnabled = UserDefaults.standard.object(forKey: driftEnabledKey) as? Bool ?? true
        let savedRadius = UserDefaults.standard.double(forKey: driftRadiusKey)
        driftRadiusMeters = savedRadius > 0 ? savedRadius : 3.5
        glideOnTeleport = UserDefaults.standard.bool(forKey: glideKey)
        loopRoute = UserDefaults.standard.bool(forKey: loopRouteKey)
        customSpeedKmh = TravelMode.drive.defaultKmh

        let savedModeRaw = UserDefaults.standard.string(forKey: routeModeKey) ?? TravelMode.drive.rawValue
        let initialRouteMode = TravelMode(rawValue: savedModeRaw) ?? .drive
        routeTravelMode = initialRouteMode
        routeUseOwnSpeed = UserDefaults.standard.bool(forKey: routeUseOwnSpeedKey)
        let savedRouteSpeed = UserDefaults.standard.double(forKey: routeSpeedKey)
        routeSpeedKmh = savedRouteSpeed > 0 ? savedRouteSpeed : initialRouteMode.defaultKmh
        routeSpeedVariation = UserDefaults.standard.object(forKey: routeVariationKey) as? Bool ?? true
        routeSnapToRoads = UserDefaults.standard.object(forKey: routeSnapKey) as? Bool ?? true
        routePauseAtWaypoints = UserDefaults.standard.bool(forKey: routePauseKey)
        let savedDwell = UserDefaults.standard.double(forKey: routeDwellKey)
        routeWaypointDwellSeconds = savedDwell > 0 ? savedDwell : 5.0

        locationKeeper.onCoordinateUpdate = { [weak self] coord in
            Task { @MainActor in
                self?.realCoordinatePublished = coord
            }
        }
    }

    func requestCameraFocus(on coordinate: CLLocationCoordinate2D) {
        focusCoordinate = coordinate
        focusToken = UUID()
    }

    var effectiveSpeedMetersPerSecond: CLLocationSpeed {
        if useCustomSpeed {
            return max(0.5, customSpeedKmh / 3.6)
        }
        return travelMode.baseSpeed
    }

    var displaySpeedKmh: Int {
        Int(round(effectiveSpeedMetersPerSecond * 3.6))
    }

    var effectiveRouteSpeedMetersPerSecond: CLLocationSpeed {
        if routeUseOwnSpeed {
            return max(0.5, routeSpeedKmh / 3.6)
        }
        return routeTravelMode.baseSpeed
    }

    var displayRouteSpeedKmh: Int {
        Int(round(effectiveRouteSpeedMetersPerSecond * 3.6))
    }

    var isSpoofing: Bool {
        if case .active = status { return true }
        if case .reconnecting = status { return true }
        return false
    }

    func teleport(to coordinate: CLLocationCoordinate2D, pairing: PairingStore, glide: Bool? = nil) {
        guard pairing.hasPairingFile else {
            lastError = "Import an RPPairing file in Settings first."
            return
        }
        let shouldGlide = glide ?? glideOnTeleport
        pin = coordinate
        routeTask?.cancel()
        isRoutePlaying = false
        isRoutePaused = false

        if shouldGlide, let current = simulated {
            glideTo(coordinate, from: current, pairing: pairing)
        } else {
            glideTask?.cancel()
            apply(coordinate, pairing: pairing, markRecent: true, updatePin: true)
        }
    }

    private func glideTo(_ target: CLLocationCoordinate2D, from start: CLLocationCoordinate2D, pairing: PairingStore) {
        glideTask?.cancel()
        let speed = max(2.0, effectiveSpeedMetersPerSecond)
        glideTask = Task { [weak self] in
            guard let self else { return }
            let path = RouteBuilder.sample(coordinates: [start, target], every: max(4, min(20, speed * 0.5)))
            for coord in path {
                if Task.isCancelled { break }
                await MainActor.run {
                    self.apply(coord, pairing: pairing, markRecent: false)
                }
                let delay = max(0.15, min(0.5, 8.0 / speed))
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }
            if !Task.isCancelled {
                await MainActor.run {
                    self.pushRecent(target)
                }
            }
        }
    }

    func stop(pairing: PairingStore) {
        routeTask?.cancel()
        routeTask = nil
        glideTask?.cancel()
        glideTask = nil
        isRoutePlaying = false
        isRoutePaused = false
        stopJoystick()
        stopResend()
        stopHealth()
        isBusy = true
        let result = LocationEngine.clear()
        isBusy = false
        switch result {
        case .success:
            simulated = nil
            status = .idle
            endBackground()
            locationKeeper.start()
        case .failure(let error):
            lastError = error.localizedDescription
            status = .dropped(error.localizedDescription)
            postDropNotification(error.localizedDescription)
        }
    }

    /// Best-known real device coordinate (not the teleport pin).
    var realCoordinate: CLLocationCoordinate2D? {
        locationKeeper.lastKnownCoordinate
    }

    /// Start lightweight GPS updates for the map puck / locate button.
    func startLocationUpdates() {
        locationKeeper.start()
    }

    func startJoystick(pairing: PairingStore) {
        guard pairing.hasPairingFile else {
            lastError = "Import an RPPairing file in Settings first."
            return
        }
        // Cancel any running route/glide before taking manual control.
        routeTask?.cancel()
        routeTask = nil
        glideTask?.cancel()
        glideTask = nil
        isRoutePlaying = false
        isRoutePaused = false

        // Always walk from the active spoofed position or REAL device GPS first,
        // never jumping to a dropped teleport pin if the user has a real fix.
        let start = simulated ?? locationKeeper.lastKnownCoordinate ?? realCoordinatePublished ?? pin
        guard let start else {
            lastError = "Waiting for your current location. Allow Location access or teleport first."
            return
        }
        if simulated == nil {
            apply(start, pairing: pairing, markRecent: false, updatePin: false)
        }
        joystickActive = true
        joystickTimer?.invalidate()
        joystickTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tickJoystick(pairing: pairing)
            }
        }
    }

    func updateJoystick(vector: CGVector) {
        joystickVector = vector
    }

    func stopJoystick() {
        joystickActive = false
        joystickVector = .zero
        joystickTimer?.invalidate()
        joystickTimer = nil
    }

    func toggleRoutePause() {
        isRoutePaused.toggle()
    }

    func startRecording() {
        recordedTrack.removeAll()
        if let sim = simulated {
            recordedTrack.append(sim)
        }
        isRecording = true
    }

    func stopRecording() {
        isRecording = false
    }

    func followRoute(
        _ coordinates: [CLLocationCoordinate2D],
        waypoints: [CLLocationCoordinate2D] = [],
        pairing: PairingStore,
        loop: Bool? = nil
    ) {
        guard pairing.hasPairingFile, coordinates.count >= 2 else { return }
        routeTask?.cancel()
        glideTask?.cancel()
        stopJoystick()
        let shouldLoop = loop ?? loopRoute
        isRoutePlaying = true
        isRoutePaused = false

        routeTask = Task { [weak self] in
            guard let self else { return }
            repeat {
                var previous = coordinates[0]
                await MainActor.run {
                    self.apply(previous, pairing: pairing, markRecent: true)
                }
                for next in coordinates.dropFirst() {
                    if Task.isCancelled { break }
                    while await MainActor.run(body: { self.isRoutePaused }) && !Task.isCancelled {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                    }
                    if Task.isCancelled { break }

                    let distance = CLLocation(latitude: previous.latitude, longitude: previous.longitude)
                        .distance(from: CLLocation(latitude: next.latitude, longitude: next.longitude))
                    let (baseSpeed, varySpeed, pauseAtWP, dwellSeconds) = await MainActor.run {
                        (self.effectiveRouteSpeedMetersPerSecond, self.routeSpeedVariation, self.routePauseAtWaypoints, self.routeWaypointDwellSeconds)
                    }
                    let factor = varySpeed ? Double.random(in: 0.90...1.10) : 1.0
                    let speed = max(0.5, baseSpeed * factor)
                    let stepMeters: CLLocationDistance = min(25, max(4, speed * 0.5))
                    let steps = max(1, Int(ceil(distance / stepMeters)))
                    for i in 1...steps {
                        if Task.isCancelled { break }
                        while await MainActor.run(body: { self.isRoutePaused }) && !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 250_000_000)
                        }
                        if Task.isCancelled { break }
                        let t = Double(i) / Double(steps)
                        let coord = CLLocationCoordinate2D(
                            latitude: previous.latitude + (next.latitude - previous.latitude) * t,
                            longitude: previous.longitude + (next.longitude - previous.longitude) * t
                        )
                        let delay = max(0.15, stepMeters / speed)
                        try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                        await MainActor.run {
                            self.apply(coord, pairing: pairing, markRecent: false)
                        }
                    }

                    if pauseAtWP && dwellSeconds > 0 && !Task.isCancelled {
                        let nextLoc = CLLocation(latitude: next.latitude, longitude: next.longitude)
                        let hitWaypoint = waypoints.contains {
                            nextLoc.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude)) < 15
                        }
                        if hitWaypoint {
                            try? await Task.sleep(nanoseconds: UInt64(dwellSeconds * 1_000_000_000))
                        }
                    }
                    previous = next
                }
            } while shouldLoop && !Task.isCancelled

            await MainActor.run {
                if !Task.isCancelled {
                    self.isRoutePlaying = false
                    self.isRoutePaused = false
                }
            }
        }
    }

    func addFavorite(name: String, coordinate: CLLocationCoordinate2D) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = SavedPlace(
            name: trimmed.isEmpty ? Self.coordinateLabel(coordinate) : trimmed,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        if let existing = favorites.first(where: { $0.id == place.id }),
           Self.isGenericFavoriteName(place.name),
           !Self.isGenericFavoriteName(existing.name) {
            return
        }
        favorites.removeAll { $0.id == place.id }
        favorites.insert(place, at: 0)
        SavedPlace.save(favorites, key: favoritesKey)
    }

    func renameFavorite(_ place: SavedPlace, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = favorites.firstIndex(where: { $0.id == place.id }) else { return }
        favorites[index].name = trimmed
        SavedPlace.save(favorites, key: favoritesKey)
    }

    func removeFavorite(_ place: SavedPlace) {
        favorites.removeAll { $0.id == place.id }
        SavedPlace.save(favorites, key: favoritesKey)
    }

    func removeRecent(_ place: SavedPlace) {
        recents.removeAll { $0.id == place.id }
        SavedPlace.save(recents, key: recentsKey)
    }

    func suggestedFavoriteName(for coordinate: CLLocationCoordinate2D, fallback: String? = nil) -> String {
        if let fallback, !fallback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let favorite = favorites.first(where: { $0.id == SavedPlace(name: "", latitude: coordinate.latitude, longitude: coordinate.longitude).id }),
           !Self.isGenericFavoriteName(favorite.name) {
            return favorite.name
        }
        if let recent = recents.first(where: {
            abs($0.latitude - coordinate.latitude) < 0.00015 && abs($0.longitude - coordinate.longitude) < 0.00015
        }), !Self.isGenericFavoriteName(recent.name) {
            return recent.name
        }
        return Self.coordinateLabel(coordinate)
    }

    static func coordinateLabel(_ coordinate: CLLocationCoordinate2D) -> String {
        String(format: "%.5f, %.5f", coordinate.latitude, coordinate.longitude)
    }

    private static func isGenericFavoriteName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "Favorite" { return true }
        let parts = trimmed.split(separator: ",")
        if parts.count == 2,
           Double(parts[0].trimmingCharacters(in: .whitespaces)) != nil,
           Double(parts[1].trimmingCharacters(in: .whitespaces)) != nil {
            return true
        }
        return false
    }

    private func apply(_ coordinate: CLLocationCoordinate2D, pairing: PairingStore, markRecent: Bool, updatePin: Bool = false) {
        if status == .idle || status.isDropped {
            status = .connecting
        }
        isBusy = true
        let result = LocationEngine.set(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            pairingPath: pairing.pairingPath,
            deviceIP: TunnelConfig.targetIP
        )
        isBusy = false
        switch result {
        case .success:
            simulated = coordinate
            if updatePin {
                pin = coordinate
            }
            status = .active
            lastError = nil
            if isRecording {
                recordedTrack.append(coordinate)
            }
            beginBackground()
            locationKeeper.start()
            if resendTimer == nil {
                startResend(pairing: pairing)
            }
            if healthTimer == nil {
                startHealth(pairing: pairing)
            }
            if markRecent {
                pushRecent(coordinate)
            }
        case .failure(let error):
            lastError = error.localizedDescription
            if simulated != nil {
                status = .dropped(error.localizedDescription)
                postDropNotification(error.localizedDescription)
            } else {
                status = .idle
            }
        }
    }

    private func tickJoystick(pairing: PairingStore) {
        guard joystickActive, let current = simulated else { return }
        let magnitude = hypot(joystickVector.dx, joystickVector.dy)
        guard magnitude > 0.08 else { return }
        let nx = joystickVector.dx / magnitude
        let ny = -joystickVector.dy / magnitude
        let speed = effectiveSpeedMetersPerSecond * min(1.0, magnitude) * Double.random(in: 0.9...1.1)
        let dt = 0.25
        let meters = speed * dt
        let next = offset(coordinate: current, eastMeters: nx * meters, northMeters: ny * meters)
        apply(next, pairing: pairing, markRecent: false)
    }

    private func startResend(pairing: PairingStore) {
        resendTimer?.invalidate()
        resendTimer = Timer.scheduledTimer(withTimeInterval: 8, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let sim = self.simulated else { return }
                let target: CLLocationCoordinate2D
                if self.driftEnabled && !self.joystickActive && !self.isRoutePlaying {
                    let east = Double.random(in: -self.driftRadiusMeters...self.driftRadiusMeters)
                    let north = Double.random(in: -self.driftRadiusMeters...self.driftRadiusMeters)
                    target = self.offset(coordinate: sim, eastMeters: east, northMeters: north)
                } else {
                    target = sim
                }
                _ = LocationEngine.set(
                    latitude: target.latitude,
                    longitude: target.longitude,
                    pairingPath: pairing.pairingPath,
                    deviceIP: TunnelConfig.targetIP
                )
            }
        }
    }

    private func stopResend() {
        resendTimer?.invalidate()
        resendTimer = nil
    }

    private func startHealth(pairing: PairingStore) {
        healthTimer?.invalidate()
        healthTimer = Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, let sim = self.simulated else { return }
                if case .dropped = self.status {
                    self.status = .reconnecting
                    self.apply(sim, pairing: pairing, markRecent: false)
                } else if !LocationEngine.isSessionActive, self.isSpoofing {
                    self.status = .reconnecting
                    self.apply(sim, pairing: pairing, markRecent: false)
                }
            }
        }
    }

    private func stopHealth() {
        healthTimer?.invalidate()
        healthTimer = nil
    }

    private func pushRecent(_ coordinate: CLLocationCoordinate2D) {
        pushNamedRecent(
            name: Self.coordinateLabel(coordinate),
            coordinate: coordinate
        )
    }

    func pushNamedRecent(name: String, coordinate: CLLocationCoordinate2D) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = SavedPlace(
            name: trimmed.isEmpty ? Self.coordinateLabel(coordinate) : trimmed,
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
        recents.removeAll {
            abs($0.latitude - place.latitude) < 0.00015 && abs($0.longitude - place.longitude) < 0.00015
        }
        recents.insert(place, at: 0)
        if recents.count > 20 { recents = Array(recents.prefix(20)) }
        SavedPlace.save(recents, key: recentsKey)
    }

    private func beginBackground() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            self?.endBackground()
        }
    }

    private func endBackground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func postDropNotification(_ message: String) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        let content = UNMutableNotificationContent()
        content.title = "Locus spoof dropped"
        content.body = message
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func offset(coordinate: CLLocationCoordinate2D, eastMeters: Double, northMeters: Double) -> CLLocationCoordinate2D {
        let earth = 6378137.0
        let dLat = northMeters / earth * (180 / .pi)
        let dLon = eastMeters / (earth * cos(coordinate.latitude * .pi / 180)) * (180 / .pi)
        return CLLocationCoordinate2D(latitude: coordinate.latitude + dLat, longitude: coordinate.longitude + dLon)
    }
}
