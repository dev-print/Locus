import CoreLocation
import SwiftUI

struct RoutePlannerSheet: View {
    @Binding var waypoints: [CLLocationCoordinate2D]
    @Binding var routeCoords: [CLLocationCoordinate2D]
    @Binding var isRouting: Bool
    @Binding var exportFormat: RouteExportFormat
    var onBuild: () -> Void
    var onPlay: () -> Void
    var onImport: () -> Void
    var onExport: () -> Void
    var onReverse: () -> Void
    var onClear: () -> Void

    @EnvironmentObject private var session: SpoofSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Route settings") {
                    Picker("Route mode", selection: $session.routeTravelMode) {
                        ForEach(TravelMode.allCases) { mode in
                            Label(mode.title, systemImage: mode.icon).tag(mode)
                        }
                    }

                    Toggle("Custom route speed", isOn: $session.routeUseOwnSpeed)

                    HStack {
                        Text("Speed")
                        Spacer()
                        Text("\(session.displayRouteSpeedKmh) km/h")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(
                        value: Binding(
                            get: { session.routeSpeedKmh },
                            set: {
                                session.routeUseOwnSpeed = true
                                session.routeSpeedKmh = $0
                            }
                        ),
                        in: 1...300,
                        step: 1
                    )
                    .tint(LocusTheme.accent)

                    Toggle("Natural speed variation", isOn: $session.routeSpeedVariation)
                    Toggle("Snap to roads & footpaths", isOn: $session.routeSnapToRoads)
                    Toggle("Pause at waypoints", isOn: $session.routePauseAtWaypoints)
                    if session.routePauseAtWaypoints {
                        HStack {
                            Text("Waypoint pause")
                            Spacer()
                            Text("\(Int(session.routeWaypointDwellSeconds)) s")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $session.routeWaypointDwellSeconds, in: 1...30, step: 1)
                            .tint(LocusTheme.accent)
                    }
                    Toggle("Loop route", isOn: $session.loopRoute)
                }

                Section("Waypoints (\(waypoints.count))") {
                    if waypoints.isEmpty {
                        Text("Tap the map on the Route tab or search to add waypoints.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(Array(waypoints.enumerated()), id: \.offset) { index, coord in
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(dotColor(index: index))
                                    .frame(width: 10, height: 10)
                                Text(SpoofSession.coordinateLabel(coord))
                                    .font(.caption.monospaced())
                                Spacer()
                                Button {
                                    waypoints.remove(at: index)
                                    routeCoords.removeAll()
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                        .foregroundStyle(LocusTheme.danger)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Button {
                        onBuild()
                    } label: {
                        if isRouting {
                            ProgressView()
                        } else {
                            Label("Build route on roads", systemImage: "road.lanes")
                        }
                    }
                    .disabled(waypoints.count < 2 || isRouting)

                    Button(action: onPlay) {
                        Label("Start route", systemImage: "play.fill")
                    }
                    .disabled(waypoints.count < 2 && routeCoords.count < 2)

                    if waypoints.count >= 2 {
                        Button(action: onReverse) {
                            Label("Reverse route", systemImage: "arrow.up.arrow.down")
                        }
                        Button(role: .destructive, action: onClear) {
                            Label("Clear waypoints", systemImage: "trash")
                        }
                    }
                }

                Section("Track recording") {
                    if session.isRecording {
                        Button(role: .destructive) {
                            session.stopRecording()
                        } label: {
                            Label("Stop recording (\(session.recordedTrack.count) pts)", systemImage: "stop.circle.fill")
                        }
                    } else {
                        Button {
                            session.startRecording()
                        } label: {
                            Label("Record movement track", systemImage: "record.circle")
                        }
                    }

                    if session.recordedTrack.count >= 2 {
                        Button {
                            routeCoords = session.recordedTrack
                            waypoints = [session.recordedTrack.first!, session.recordedTrack.last!]
                        } label: {
                            Label("Load recorded track onto map", systemImage: "map")
                        }
                    }
                }

                Section("Import / Export (GPX, KML, GeoJSON, CSV)") {
                    Button(action: onImport) {
                        Label("Import route file", systemImage: "square.and.arrow.down")
                    }
                    Picker("Export format", selection: $exportFormat) {
                        ForEach(RouteExportFormat.allCases) { fmt in
                            Text(fmt.rawValue).tag(fmt)
                        }
                    }
                    Button(action: onExport) {
                        Label("Export as \(exportFormat.rawValue)", systemImage: "square.and.arrow.up")
                    }
                }
            }
            .navigationTitle("Route Options")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func dotColor(index: Int) -> Color {
        if index == 0 { return LocusTheme.routeStart }
        if index == waypoints.count - 1 { return LocusTheme.routeEnd }
        return LocusTheme.routeMid
    }
}
