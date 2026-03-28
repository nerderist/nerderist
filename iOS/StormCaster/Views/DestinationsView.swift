import SwiftUI

// MARK: - Destinations Manager View
struct DestinationsView: View {
    @EnvironmentObject var settingsVM: SettingsViewModel
    @EnvironmentObject var streamVM: StreamViewModel
    @State private var showAddSheet = false
    @State private var editingDestination: StreamDestination?
    @State private var showOverlayConfig: StreamDestination?

    var body: some View {
        NavigationView {
            ZStack {
                Color.darkBG.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(settingsVM.destinations) { dest in
                            DestinationCard(
                                destination: dest,
                                state: streamVM.destinationStates[dest.id] ?? .idle,
                                onToggle: { settingsVM.toggleDestination(dest.id) },
                                onEdit: { editingDestination = dest },
                                onOverlayConfig: { showOverlayConfig = dest }
                            )
                        }
                        .onMove(perform: settingsVM.moveDestination)
                        .onDelete { indexSet in
                            indexSet.forEach { settingsVM.removeDestination(settingsVM.destinations[$0]) }
                        }

                        // Add button
                        Button {
                            showAddSheet = true
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundColor(.stormOrange)
                                Text("Add Destination")
                                    .foregroundColor(.stormOrange)
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(Color.stormOrange.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                            )
                        }
                        .padding(.top, 4)
                    }
                    .padding()
                }
            }
            .navigationTitle("Destinations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                        .foregroundColor(.stormOrange)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showAddSheet) {
            DestinationEditView(destination: nil) { dest in
                settingsVM.addDestination(dest)
            }
        }
        .sheet(item: $editingDestination) { dest in
            DestinationEditView(destination: dest) { updated in
                settingsVM.updateDestination(updated)
            }
        }
        .sheet(item: $showOverlayConfig) { dest in
            DestinationOverlayConfigView(destination: dest) { updated in
                settingsVM.updateDestination(updated)
            }
        }
    }
}

// MARK: - Destination Card
struct DestinationCard: View {
    let destination: StreamDestination
    let state: StreamConnectionState
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onOverlayConfig: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                // Platform icon
                ZStack {
                    Circle()
                        .fill(destination.platform.accentColor.opacity(0.15))
                        .frame(width: 44, height: 44)
                    Image(systemName: destination.platform.icon)
                        .foregroundColor(destination.platform.accentColor)
                        .font(.system(size: 18))
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(destination.name)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(.white)
                        Spacer()
                        statePill
                    }
                    Text(destination.platform.rawValue)
                        .font(.system(size: 12))
                        .foregroundColor(.gray)
                }

                Toggle("", isOn: .constant(destination.isEnabled))
                    .labelsHidden()
                    .tint(.stormOrange)
                    .onTapGesture { onToggle() }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider().background(Color.white.opacity(0.08))

            // Actions row
            HStack {
                Button {
                    onOverlayConfig()
                } label: {
                    Label("Overlays", systemImage: "square.stack.3d.up")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.skyBlue)
                }

                Spacer()

                Button {
                    onEdit()
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.stormOrange)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .background(Color.cardBG)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(state.isStreaming ? Color.green.opacity(0.4) : Color.clear, lineWidth: 1)
        )
        .opacity(destination.isEnabled ? 1.0 : 0.5)
    }

    private var statePill: some View {
        Text(state.label)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .foregroundColor(state.color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(state.color.opacity(0.15))
            .cornerRadius(4)
    }
}

// MARK: - Destination Edit View
struct DestinationEditView: View {
    @Environment(\.dismiss) var dismiss
    @State private var destination: StreamDestination
    let onSave: (StreamDestination) -> Void
    private let isNew: Bool

    init(destination: StreamDestination?, onSave: @escaping (StreamDestination) -> Void) {
        self.isNew = destination == nil
        _destination = State(initialValue: destination ?? .defaultRTMP)
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color.darkBG.ignoresSafeArea()
                Form {
                    Section("Platform") {
                        Picker("Platform", selection: $destination.platform) {
                            ForEach(PlatformType.allCases) { platform in
                                Label(platform.rawValue, systemImage: platform.icon)
                                    .tag(platform)
                            }
                        }
                        .pickerStyle(.menu)

                        TextField("Name", text: $destination.name)
                    }
                    .listRowBackground(Color.cardBG)

                    Section("Connection") {
                        if destination.platform == .rtmp || destination.platform == .rtsp || destination.platform == .website {
                            TextField("Stream URL", text: $destination.streamURL)
                                .autocapitalization(.none)
                                .keyboardType(.URL)
                        }
                        if destination.platform != .rtsp {
                            SecureField("Stream Key", text: $destination.streamKey)
                                .autocapitalization(.none)
                        }
                    }
                    .listRowBackground(Color.cardBG)

                    if destination.platform == .youtube {
                        Section("YouTube API (Optional)") {
                            TextField("API Key", text: $destination.youtubeAPIKey)
                                .autocapitalization(.none)
                            TextField("Channel ID", text: $destination.youtubeChannelID)
                                .autocapitalization(.none)
                        }
                        .listRowBackground(Color.cardBG)
                    }

                    if destination.platform == .facebook {
                        Section("Facebook API (Optional)") {
                            SecureField("Access Token", text: $destination.facebookAccessToken)
                                .autocapitalization(.none)
                            TextField("Page ID", text: $destination.facebookPageID)
                                .autocapitalization(.none)
                        }
                        .listRowBackground(Color.cardBG)
                    }

                    if destination.platform == .twitter {
                        Section("X (Twitter) API (Optional)") {
                            SecureField("Bearer Token", text: $destination.twitterBearerToken)
                                .autocapitalization(.none)
                        }
                        .listRowBackground(Color.cardBG)
                    }

                    Section("Behavior") {
                        Toggle("Auto-Reconnect on Drop", isOn: $destination.reconnectOnDrop)
                        Stepper("Reconnect Interval: \(destination.reconnectIntervalSeconds)s",
                                value: $destination.reconnectIntervalSeconds, in: 5...60, step: 5)
                        Stepper("Max Attempts: \(destination.maxReconnectAttempts)",
                                value: $destination.maxReconnectAttempts, in: 1...20)
                    }
                    .listRowBackground(Color.cardBG)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(isNew ? "Add Destination" : "Edit Destination")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.gray)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        onSave(destination)
                        dismiss()
                    }
                    .foregroundColor(.stormOrange)
                    .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Overlay Config Per Destination
struct DestinationOverlayConfigView: View {
    @Environment(\.dismiss) var dismiss
    @State private var destination: StreamDestination
    let onSave: (StreamDestination) -> Void

    init(destination: StreamDestination, onSave: @escaping (StreamDestination) -> Void) {
        _destination = State(initialValue: destination)
        self.onSave = onSave
    }

    var body: some View {
        NavigationView {
            ZStack {
                Color.darkBG.ignoresSafeArea()
                Form {
                    Section {
                        Text("Choose which overlays appear on the \(destination.name) stream.")
                            .font(.subheadline)
                            .foregroundColor(.gray)
                    }
                    .listRowBackground(Color.cardBG)

                    Section("Overlays") {
                        Toggle("Watermark", isOn: $destination.overlayConfig.showWatermark)
                        Toggle("Compass / Direction", isOn: $destination.overlayConfig.showCompass)
                        Toggle("County & State", isOn: $destination.overlayConfig.showCountyState)
                        Toggle("UTC Time", isOn: $destination.overlayConfig.showUTCTime)
                        Toggle("Local Time", isOn: $destination.overlayConfig.showLocalTime)
                        Toggle("Username", isOn: $destination.overlayConfig.showUsername)
                        Toggle("Bandwidth Indicator", isOn: $destination.overlayConfig.showBandwidth)
                        Toggle("GPS Coordinates", isOn: $destination.overlayConfig.showCoordinates)
                    }
                    .listRowBackground(Color.cardBG)
                    .tint(.stormOrange)

                    Section("Presets") {
                        Button("Enable All") {
                            destination.overlayConfig = .all
                        }
                        .foregroundColor(.stormOrange)
                        Button("Disable All") {
                            destination.overlayConfig = .none
                        }
                        .foregroundColor(.red)
                    }
                    .listRowBackground(Color.cardBG)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Overlays — \(destination.platform.rawValue)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }.foregroundColor(.gray)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        onSave(destination)
                        dismiss()
                    }
                    .foregroundColor(.stormOrange)
                    .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
