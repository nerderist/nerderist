import SwiftUI

// MARK: - Settings View
struct SettingsView: View {
    @EnvironmentObject var settingsVM: SettingsViewModel
    @EnvironmentObject var streamVM: StreamViewModel
    @Environment(\.dismiss) var dismiss
    @State private var showRecordings = false

    var body: some View {
        NavigationView {
            ZStack {
                Color.darkBG.ignoresSafeArea()

                Form {
                    // Profile
                    Section("Profile") {
                        HStack {
                            Label("Username", systemImage: "person.fill")
                                .foregroundColor(.white)
                            Spacer()
                            TextField("@username", text: $settingsVM.settings.username)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(.stormOrange)
                                .autocapitalization(.none)
                        }
                    }
                    .listRowBackground(Color.cardBG)

                    // Watermark
                    Section("Watermark") {
                        HStack {
                            Label("Text", systemImage: "textformat")
                                .foregroundColor(.white)
                            Spacer()
                            TextField("StormCaster", text: $settingsVM.settings.watermarkText)
                                .multilineTextAlignment(.trailing)
                                .foregroundColor(.stormOrange)
                        }

                        Toggle(isOn: $settingsVM.settings.watermarkLogoEnabled) {
                            Label("Show Logo", systemImage: "photo")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)

                        VStack(alignment: .leading, spacing: 4) {
                            Label("Position", systemImage: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left")
                                .foregroundColor(.white)
                            Picker("", selection: $settingsVM.settings.watermarkPosition) {
                                ForEach(WatermarkPosition.allCases) { pos in
                                    Text(pos.rawValue).tag(pos)
                                }
                            }
                            .pickerStyle(.segmented)
                        }

                        HStack {
                            Label("Opacity", systemImage: "slider.horizontal.3")
                                .foregroundColor(.white)
                            Slider(value: $settingsVM.settings.watermarkOpacity, in: 0.1...1.0)
                                .tint(.stormOrange)
                            Text("\(Int(settingsVM.settings.watermarkOpacity * 100))%")
                                .foregroundColor(.gray)
                                .frame(width: 36)
                        }
                    }
                    .listRowBackground(Color.cardBG)

                    // Stream Quality
                    Section("Stream Quality") {
                        HStack {
                            Label("Resolution", systemImage: "rectangle.on.rectangle")
                                .foregroundColor(.white)
                            Spacer()
                            Picker("", selection: $settingsVM.settings.streamQuality.resolution) {
                                ForEach(VideoResolution.allCases) { res in
                                    Text(res.rawValue).tag(res)
                                }
                            }
                            .pickerStyle(.menu)
                            .foregroundColor(.stormOrange)
                        }

                        HStack {
                            Label("Frame Rate", systemImage: "film")
                                .foregroundColor(.white)
                            Spacer()
                            Picker("", selection: $settingsVM.settings.streamQuality.frameRate) {
                                ForEach(FrameRate.allCases) { fps in
                                    Text(fps.label).tag(fps)
                                }
                            }
                            .pickerStyle(.menu)
                            .foregroundColor(.stormOrange)
                        }

                        HStack {
                            Label("Video Bitrate", systemImage: "waveform.path")
                                .foregroundColor(.white)
                            Spacer()
                            Text("\(settingsVM.settings.streamQuality.videoBitrate / 1000) Kbps")
                                .foregroundColor(.gray)
                        }
                    }
                    .listRowBackground(Color.cardBG)

                    // Recording
                    Section("Recording") {
                        Toggle(isOn: $settingsVM.settings.recordingEnabled) {
                            Label("Record Streams", systemImage: "record.circle")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)

                        Toggle(isOn: $settingsVM.settings.recordBothVersions) {
                            Label("Save Raw + Watermarked", systemImage: "doc.on.doc")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)
                        .disabled(!settingsVM.settings.recordingEnabled)

                        Button {
                            showRecordings = true
                        } label: {
                            Label("View Recordings", systemImage: "folder.fill")
                                .foregroundColor(.stormOrange)
                        }
                    }
                    .listRowBackground(Color.cardBG)

                    // Content Safety
                    Section("Content Safety") {
                        Toggle(isOn: $settingsVM.settings.musicMuteEnabled) {
                            Label("Mute Background Music", systemImage: "music.note.list")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)

                        Toggle(isOn: $settingsVM.settings.profanityFilterEnabled) {
                            Label("Profanity Filter", systemImage: "mouth.fill")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)

                        Toggle(isOn: $settingsVM.settings.nudityFilterEnabled) {
                            Label("Nudity Detection", systemImage: "eye.slash.fill")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)

                        Toggle(isOn: $settingsVM.settings.violenceFilterEnabled) {
                            Label("Violence Detection", systemImage: "exclamationmark.shield.fill")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)
                    }
                    .listRowBackground(Color.cardBG)

                    // Connection
                    Section("Connection") {
                        Toggle(isOn: $settingsVM.settings.autoReconnect) {
                            Label("Auto-Reconnect on Drop", systemImage: "arrow.clockwise")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)

                        Toggle(isOn: $settingsVM.settings.standbyImageEnabled) {
                            Label("Show Standby Screen", systemImage: "pause.circle.fill")
                                .foregroundColor(.white)
                        }
                        .tint(.stormOrange)
                    }
                    .listRowBackground(Color.cardBG)

                    // About
                    Section("About") {
                        HStack {
                            Label("Version", systemImage: "info.circle")
                                .foregroundColor(.white)
                            Spacer()
                            Text("\(Constants.App.version) (\(Constants.App.buildNumber))")
                                .foregroundColor(.gray)
                        }
                        HStack {
                            Label("Website", systemImage: "globe")
                                .foregroundColor(.white)
                            Spacer()
                            Text(Constants.App.websiteURL)
                                .foregroundColor(.skyBlue)
                        }
                    }
                    .listRowBackground(Color.cardBG)

                    // Save
                    Section {
                        Button {
                            settingsVM.save()
                            streamVM.reloadSettings()
                        } label: {
                            HStack {
                                Spacer()
                                if settingsVM.isSaving {
                                    ProgressView()
                                        .tint(.white)
                                } else {
                                    Text(settingsVM.saveMessage.isEmpty ? "Save Settings" : settingsVM.saveMessage)
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                }
                                Spacer()
                            }
                        }
                        .listRowBackground(settingsVM.saveMessage.isEmpty ? Color.stormOrange : Color.green)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                        .foregroundColor(.stormOrange)
                        .fontWeight(.bold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showRecordings) {
            RecordingsView()
                .environmentObject(streamVM)
        }
    }
}

// MARK: - Recordings Library View
struct RecordingsView: View {
    @EnvironmentObject var streamVM: StreamViewModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationView {
            ZStack {
                Color.darkBG.ignoresSafeArea()

                if streamVM.recordingManager.sessions.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "film")
                            .font(.system(size: 48))
                            .foregroundColor(.gray)
                        Text("No recordings yet")
                            .foregroundColor(.gray)
                    }
                } else {
                    List {
                        ForEach(streamVM.recordingManager.sessions) { session in
                            RecordingRow(session: session)
                        }
                        .onDelete { indexSet in
                            indexSet.forEach { i in
                                streamVM.recordingManager.deleteRecording(
                                    streamVM.recordingManager.sessions[i]
                                )
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Recordings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }.foregroundColor(.stormOrange)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct RecordingRow: View {
    let session: RecordingSession

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.cardBG)
                .frame(width: 64, height: 36)
                .overlay(
                    Image(systemName: "video.fill")
                        .foregroundColor(.gray)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(session.formattedStartTime)
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white)
                HStack(spacing: 8) {
                    Text(session.formattedDuration)
                        .font(.system(size: 11))
                        .foregroundColor(.gray)
                    Text(session.formattedFileSize)
                        .font(.system(size: 11))
                        .foregroundColor(.gray)
                    Text(session.resolution.rawValue)
                        .font(.system(size: 11))
                        .foregroundColor(.stormOrange)
                }
            }
            Spacer()

            VStack(spacing: 4) {
                if session.rawURL != nil {
                    Text("RAW")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.3))
                        .foregroundColor(.blue)
                        .cornerRadius(3)
                }
                if session.watermarkedURL != nil {
                    Text("WM")
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Color.stormOrange.opacity(0.3))
                        .foregroundColor(.stormOrange)
                        .cornerRadius(3)
                }
            }
        }
        .listRowBackground(Color.cardBG)
    }
}
