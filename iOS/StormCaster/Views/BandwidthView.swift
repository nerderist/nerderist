import SwiftUI

// MARK: - Bandwidth Indicator
struct BandwidthView: View {
    let bandwidth: BandwidthInfo
    var compact: Bool = false

    var body: some View {
        if compact {
            compactView
        } else {
            fullView
        }
    }

    private var compactView: some View {
        HStack(spacing: 4) {
            signalBars
            Text(bandwidth.formattedUpload)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundColor(bandwidth.qualityColor)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.black.opacity(0.7))
        .cornerRadius(4)
    }

    private var fullView: some View {
        HStack(spacing: 8) {
            signalBars

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.circle.fill")
                        .foregroundColor(bandwidth.qualityColor)
                        .font(.system(size: 11))
                    Text(bandwidth.formattedUpload)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundColor(bandwidth.qualityColor)
                }
                Text("\(bandwidth.networkType) · \(bandwidth.qualityLabel)")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(.gray)
            }
        }
        .padding(8)
        .background(Color.cardBG)
        .cornerRadius(8)
    }

    private var signalBars: some View {
        HStack(spacing: 2) {
            ForEach(1..<5) { bar in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(bar <= bandwidth.signalStrength ? bandwidth.qualityColor : Color.gray.opacity(0.3))
                    .frame(width: 4, height: CGFloat(bar) * 3 + 4)
            }
        }
    }
}

// MARK: - Bandwidth Bar Indicator (for overlay on stream)
struct BandwidthBarView: View {
    let bandwidth: BandwidthInfo

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Color.black.opacity(0.5))
                    .frame(height: 4)
                    .cornerRadius(2)

                Rectangle()
                    .fill(bandwidth.qualityColor)
                    .frame(width: barWidth(totalWidth: geo.size.width), height: 4)
                    .cornerRadius(2)
                    .animation(.easeInOut(duration: 0.3), value: bandwidth.uploadKbps)
            }
        }
        .frame(height: 4)
    }

    private func barWidth(totalWidth: CGFloat) -> CGFloat {
        let maxKbps: Double = 10_000  // 10 Mbps = full bar
        let ratio = min(bandwidth.uploadKbps / maxKbps, 1.0)
        return totalWidth * CGFloat(ratio)
    }
}

#Preview {
    VStack(spacing: 20) {
        BandwidthView(bandwidth: BandwidthInfo(uploadKbps: 6500, downloadKbps: 0, signalStrength: 4, networkType: "5G"))
        BandwidthView(bandwidth: BandwidthInfo(uploadKbps: 2800, downloadKbps: 0, signalStrength: 3, networkType: "LTE"))
        BandwidthView(bandwidth: BandwidthInfo(uploadKbps: 800, downloadKbps: 0, signalStrength: 2, networkType: "LTE"))
        BandwidthView(bandwidth: BandwidthInfo(uploadKbps: 200, downloadKbps: 0, signalStrength: 1, networkType: "LTE"), compact: true)
    }
    .padding()
    .background(Color.darkBG)
    .preferredColorScheme(.dark)
}
