import SwiftUI
import AVFoundation

// MARK: - Main Stream View
// The primary screen of StormCaster — camera preview with all HUD elements.
struct MainStreamView: View {
    @EnvironmentObject var streamVM: StreamViewModel
    @EnvironmentObject var cameraVM: CameraViewModel
    @EnvironmentObject var settingsVM: SettingsViewModel

    @State private var showControls = false
    @State private var showDestinations = false
    @State private var showSettings = false
    @State private var showStandby = false
    @State private var standbyDestination: StreamDestination?
    @State private var isInitialized = false
    @State private var showStartConfirm = false
    @State private var zoomGestureScale: CGFloat = 1.0

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                // Camera Preview (landscape fill)
                CameraPreviewView(
                    cameraManager: cameraVM.cameraManager,
                    onTap: { point, size in
                        cameraVM.focus(at: point, in: size)
                    }
                )
                .ignoresSafeArea()
                .gesture(magnificationGesture)

                // Overlay HUD
                OverlayView(
                    state: streamVM.overlayState,
                    settings: settingsVM.settings,
                    isStreaming: streamVM.isStreaming,
                    destinationStates: streamVM.destinationStates,
                    destinations: settingsVM.destinations
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                // Mute indicator (center-top)
                if streamVM.isMuted {
                    VStack {
                        MuteIndicatorView(reason: streamVM.mutedReason)
                            .padding(.top, 60)
                        Spacer()
                    }
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .animation(.easeInOut, value: streamVM.isMuted)
                }

                // Standby screen overlay (per destination)
                if showStandby, let dest = standbyDestination {
                    StandbyView(destinationName: dest.name)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }

                // Controls drawer (bottom)
                VStack {
                    Spacer()
                    VStack(spacing: 0) {
                        // Advanced camera controls
                        if showControls {
                            ControlsView()
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }

                        // Main action bar
                        mainActionBar
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: showControls)

                // Loading overlay
                if !isInitialized {
                    loadingOverlay
                }
            }
        }
        .ignoresSafeArea()
        .onAppear {
            setupCamera()
        }
        .onDisappear {
            cameraVM.stopSession()
        }
        .onChange(of: streamVM.destinationStates) { states in
            checkForStandby(states: states)
        }
        .sheet(isPresented: $showDestinations) {
            DestinationsView()
                .environmentObject(settingsVM)
                .environmentObject(streamVM)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(settingsVM)
                .environmentObject(streamVM)
        }
        .alert("Start Streaming?", isPresented: $showStartConfirm) {
            Button("Start", role: .none) {
                streamVM.startStreaming(cameraViewModel: cameraVM)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            let enabled = settingsVM.destinations.filter { $0.isEnabled }
            Text("Broadcasting to \(enabled.count) destination\(enabled.count == 1 ? "" : "s")")
        }
    }

    // MARK: - Main Action Bar
    private var mainActionBar: some View {
        HStack(spacing: 0) {
            // Left section: settings + destinations
            HStack(spacing: 8) {
                circleButton(icon: "gearshape.fill", color: .white) {
                    showSettings = true
                }
                circleButton(icon: "antenna.radiowaves.left.and.right", color: .skyBlue) {
                    showDestinations = true
                }
            }
            .padding(.leading, 16)

            Spacer()

            // Center: Record / Stream button
            streamButton

            Spacer()

            // Right: controls toggle + zoom
            HStack(spacing: 8) {
                circleButton(
                    icon: showControls ? "chevron.down" : "slider.horizontal.3",
                    color: showControls ? .stormOrange : .white
                ) {
                    withAnimation { showControls.toggle() }
                }

                // Zoom display
                zoomBadge
            }
            .padding(.trailing, 16)
        }
        .padding(.vertical, 12)
        .background(
            LinearGradient(
                colors: [Color.clear, Color.black.opacity(0.7)],
                startPoint: .top, endPoint: .bottom
            )
        )
    }

    // MARK: - Stream Button
    private var streamButton: some View {
        Button {
            if streamVM.isStreaming {
                streamVM.stopStreaming()
            } else {
                showStartConfirm = true
            }
        } label: {
            ZStack {
                Circle()
                    .stroke(streamVM.isStreaming ? Color.liveRed : Color.stormOrange, lineWidth: 3)
                    .frame(width: 72, height: 72)

                if streamVM.isStreaming {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.liveRed)
                        .frame(width: 22, height: 22)
                } else {
                    Circle()
                        .fill(Color.stormOrange)
                        .frame(width: 56, height: 56)
                }
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(streamVM.isStreaming ? 1.05 : 1.0)
        .animation(.easeInOut(duration: 1.5).repeatForever(autoreverses: true),
                   value: streamVM.isStreaming)
        .glowEffect(color: streamVM.isStreaming ? .liveRed : .stormOrange,
                    radius: streamVM.isStreaming ? 12 : 6)
    }

    // MARK: - Zoom Badge
    private var zoomBadge: some View {
        Text(String(format: "%.1fx", cameraVM.zoomFactor))
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.7))
            .cornerRadius(8)
    }

    // MARK: - Circle Button
    private func circleButton(icon: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(color)
                .frame(width: 44, height: 44)
                .background(Color.black.opacity(0.5))
                .clipShape(Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Loading Overlay
    private var loadingOverlay: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 56, weight: .black))
                    .foregroundColor(.stormOrange)
                    .glowEffect(color: .stormOrange)
                Text("STORMCASTER")
                    .font(.system(size: 28, weight: .black))
                    .foregroundColor(.white)
                ProgressView()
                    .tint(.stormOrange)
            }
        }
        .transition(.opacity)
    }

    // MARK: - Magnification Gesture (Zoom)
    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { scale in
                cameraVM.updateZoom(scale: scale)
            }
            .onEnded { _ in
                cameraVM.beginZoom()
            }
    }

    // MARK: - Setup
    private func setupCamera() {
        cameraVM.setup { success in
            if success {
                cameraVM.startSession()
                withAnimation(.easeOut(duration: 0.5)) {
                    isInitialized = true
                }
            }
        }
    }

    // MARK: - Standby Detection
    private func checkForStandby(states: [UUID: StreamConnectionState]) {
        // Show standby overlay if ALL enabled destinations have dropped
        let enabledDests = settingsVM.destinations.filter { $0.isEnabled }
        let allDropped = enabledDests.allSatisfy { dest in
            if let state = states[dest.id] {
                switch state {
                case .standby, .reconnecting, .failed: return true
                default: return false
                }
            }
            return false
        }

        if allDropped && streamVM.isStreaming && !enabledDests.isEmpty {
            standbyDestination = enabledDests.first
            withAnimation { showStandby = true }
        } else if streamVM.anyLive {
            withAnimation { showStandby = false }
        }
    }
}
