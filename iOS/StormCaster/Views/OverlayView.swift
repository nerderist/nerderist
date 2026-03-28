import SwiftUI
import CoreLocation

// MARK: - Live Overlay View (SwiftUI layer on top of camera preview)
// This renders the HUD overlays as SwiftUI views — used in the preview.
// The actual composited stream overlays are rendered via OverlayManager (CoreGraphics).
struct OverlayView: View {
    let state: LiveOverlayState
    let settings: AppSettings
    let isStreaming: Bool
    let destinationStates: [UUID: StreamConnectionState]
    let destinations: [StreamDestination]

    var body: some View {
        ZStack {
            // Top bar
            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomBar
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            // Compass center-top
            if settings.destinations.first?.overlayConfig.showCompass == true {
                VStack {
                    CompassHUDView(reading: state.compass)
                        .frame(width: 80, height: 80)
                        .padding(.top, 8)
                    Spacer()
                }
            }
        }
        .ignoresSafeArea()
    }

    // MARK: - Top Bar
    private var topBar: some View {
        HStack(alignment: .top, spacing: 8) {
            // Left: location info
            VStack(alignment: .leading, spacing: 3) {
                if !state.location.county.isEmpty || !state.location.state.isEmpty {
                    locationBadge
                }
            }

            Spacer()

            // Center: LIVE badge + duration
            VStack(spacing: 4) {
                if isStreaming {
                    HStack(spacing: 6) {
                        LiveBadge()
                        Text(state.formattedDuration)
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundColor(.white)
                            .overlayPanel()
                    }
                }
            }

            Spacer()

            // Right: Time
            VStack(alignment: .trailing, spacing: 3) {
                if settings.destinations.first?.overlayConfig.showUTCTime == true {
                    timeBadge("UTC", time: state.time.utcTime)
                }
                if settings.destinations.first?.overlayConfig.showLocalTime == true {
                    timeBadge("LOCAL", time: state.time.localTime)
                }
            }
        }
    }

    // MARK: - Bottom Bar
    private var bottomBar: some View {
        HStack(alignment: .bottom) {
            // Left: destination status dots + bandwidth
            VStack(alignment: .leading, spacing: 6) {
                destinationStatusRow
                BandwidthView(bandwidth: state.bandwidth, compact: true)
            }

            Spacer()

            // Right: Username
            if !state.username.isEmpty,
               settings.destinations.first?.overlayConfig.showUsername == true {
                Text("@\(state.username)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .overlayPanel()
            }
        }
    }

    // MARK: - Location Badge
    private var locationBadge: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !state.location.county.isEmpty {
                Text(state.location.county)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
            }
            if !state.location.state.isEmpty {
                Text(state.location.state)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundColor(.white.opacity(0.85))
            }
        }
        .overlayPanel()
    }

    private func timeBadge(_ label: String, time: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundColor(.gray)
            Text(time)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
        }
        .overlayPanel()
    }

    // MARK: - Destination Status Row
    private var destinationStatusRow: some View {
        HStack(spacing: 6) {
            ForEach(destinations.filter { $0.isEnabled }) { dest in
                DestinationStatusDot(
                    platform: dest.platform,
                    state: destinationStates[dest.id] ?? .idle
                )
            }
        }
    }
}

// MARK: - LIVE Badge (SwiftUI)
struct LiveBadge: View {
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.liveRed)
                .frame(width: 7, height: 7)
                .overlay(
                    Circle()
                        .stroke(Color.liveRed, lineWidth: 1.5)
                        .scaleEffect(pulse ? 2.0 : 1.0)
                        .opacity(pulse ? 0 : 0.8)
                )
                .animation(.easeOut(duration: 1.0).repeatForever(), value: pulse)

            Text("LIVE")
                .font(.system(size: 11, weight: .black))
                .foregroundColor(.liveRed)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.75))
        .cornerRadius(4)
        .onAppear { pulse = true }
    }
}

// MARK: - Destination Status Dot
struct DestinationStatusDot: View {
    let platform: PlatformType
    let state: StreamConnectionState
    @State private var blink = false

    var body: some View {
        HStack(spacing: 3) {
            Circle()
                .fill(state.color)
                .frame(width: 6, height: 6)
                .opacity(state.isStreaming ? (blink ? 0.4 : 1.0) : 1.0)
                .animation(state.isStreaming ? .easeInOut(duration: 1.5).repeatForever() : .default, value: blink)
            Text(platform.rawValue.prefix(2))
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(Color.black.opacity(0.65))
        .cornerRadius(3)
        .onAppear { if state.isStreaming { blink = true } }
        .onChange(of: state.isStreaming) { streaming in
            blink = streaming
        }
    }
}

// MARK: - Compass HUD (SwiftUI)
struct CompassHUDView: View {
    let reading: CompassReading
    @State private var animatedDegrees: Double = 0

    var body: some View {
        ZStack {
            // Outer ring
            Circle()
                .stroke(Color.white.opacity(0.15), lineWidth: 1)

            // Tick marks
            ForEach(0..<36) { i in
                Rectangle()
                    .fill(Color.white.opacity(i % 9 == 0 ? 0.8 : 0.3))
                    .frame(width: i % 9 == 0 ? 2 : 1, height: i % 9 == 0 ? 8 : 4)
                    .offset(y: -28)
                    .rotationEffect(.degrees(Double(i) * 10))
            }

            // North indicator
            Triangle()
                .fill(Color.red)
                .frame(width: 8, height: 14)
                .offset(y: -14)
                .rotationEffect(.degrees(-animatedDegrees))

            // Cardinal text
            Text(reading.cardinal)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
        }
        .background(Circle().fill(Color.black.opacity(0.6)))
        .onAppear { animatedDegrees = reading.degrees }
        .onChange(of: reading.degrees) { deg in
            withAnimation(.easeInOut(duration: 0.3)) {
                animatedDegrees = deg
            }
        }
    }
}

// MARK: - Triangle Shape
struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

// MARK: - Mute Indicator
struct MuteIndicatorView: View {
    let reason: String
    @State private var visible = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.slash.fill")
                .foregroundColor(.white)
            Text(reason.isEmpty ? "Audio Muted" : reason)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(hex: "#FF6B00").opacity(0.9))
        .cornerRadius(20)
        .shadow(color: .black.opacity(0.4), radius: 4)
    }
}
