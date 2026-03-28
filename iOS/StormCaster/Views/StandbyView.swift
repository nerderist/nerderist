import SwiftUI

// MARK: - Standby Overlay View
// Shown on top of the camera preview when a stream destination drops.
struct StandbyView: View {
    let destinationName: String
    @State private var isAnimating = false
    @State private var dotCount = 0
    private let dotTimer = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            // Dark overlay
            Color.black.opacity(0.85)
                .ignoresSafeArea()

            VStack(spacing: 24) {
                // App name
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 28, weight: .black))
                        .foregroundColor(.stormOrange)
                        .glowEffect(color: .stormOrange)
                    Text("STORMCASTER")
                        .font(.system(size: 28, weight: .black, design: .default))
                        .foregroundColor(.stormOrange)
                        .glowEffect(color: .stormOrange)
                }
                .scaleEffect(isAnimating ? 1.02 : 1.0)
                .animation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true), value: isAnimating)

                Divider()
                    .background(Color.stormOrange.opacity(0.4))
                    .frame(width: 200)

                // STANDBY text with pulse
                Text("— STANDBY —")
                    .font(.system(size: 24, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.white.opacity(0.2), lineWidth: 1)
                            .padding(-8)
                    )

                // Reconnecting indicator
                VStack(spacing: 8) {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(Color.standbyAmber)
                            .frame(width: 8, height: 8)
                            .scaleEffect(isAnimating ? 1.3 : 0.8)
                            .animation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true), value: isAnimating)

                        Text("Reconnecting to \(destinationName)")
                            .font(.system(size: 14, weight: .medium, design: .monospaced))
                            .foregroundColor(.standbyAmber)

                        Text(dots)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundColor(.standbyAmber)
                            .frame(width: 24, alignment: .leading)
                    }
                }
                .padding(.top, 8)

                // UTC Time
                TimeDisplayView()
                    .padding(.top, 16)
            }
            .padding(40)
        }
        .onAppear { isAnimating = true }
        .onReceive(dotTimer) { _ in
            dotCount = (dotCount + 1) % 4
        }
    }

    private var dots: String {
        String(repeating: ".", count: dotCount)
    }
}

// MARK: - Time Display (UTC + Local)
struct TimeDisplayView: View {
    @State private var now = Date()
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 20) {
            VStack(spacing: 2) {
                Text("UTC")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                Text(now.utcString)
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .foregroundColor(.white)
            }

            Text("|")
                .foregroundColor(.gray)

            VStack(spacing: 2) {
                Text("LOCAL")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundColor(.gray)
                Text(now.localTimeString)
                    .font(.system(size: 15, weight: .medium, design: .monospaced))
                    .foregroundColor(.white)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color.black.opacity(0.5))
        .cornerRadius(8)
        .onReceive(timer) { t in now = t }
    }
}

#Preview {
    StandbyView(destinationName: "YouTube Live")
        .preferredColorScheme(.dark)
}
