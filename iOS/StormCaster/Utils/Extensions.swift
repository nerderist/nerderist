import Foundation
import SwiftUI
import AVFoundation
import CoreMedia

// MARK: - Color Extensions
extension Color {
    static let stormOrange  = Color(red: 1.0, green: 0.42, blue: 0.0)
    static let skyBlue      = Color(red: 0.0, green: 0.78, blue: 1.0)
    static let darkBG       = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let cardBG       = Color(red: 0.12, green: 0.12, blue: 0.15)
    static let panelBG      = Color(red: 0.10, green: 0.10, blue: 0.12)
    static let liveRed      = Color(red: 1.0, green: 0.18, blue: 0.18)
    static let standbyAmber = Color(red: 1.0, green: 0.6,  blue: 0.0)

    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3: (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6: (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8: (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default: (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}

// MARK: - View Extensions
extension View {
    func cardStyle(padding: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .background(Color.cardBG)
            .cornerRadius(12)
    }

    func overlayPanel(padding: CGFloat = 8) -> some View {
        self
            .padding(padding)
            .background(Color.black.opacity(Constants.Overlay.backgroundOpacity))
            .cornerRadius(Constants.Overlay.cornerRadius)
    }

    func glowEffect(color: Color = .stormOrange, radius: CGFloat = 8) -> some View {
        self
            .shadow(color: color.opacity(0.6), radius: radius)
            .shadow(color: color.opacity(0.3), radius: radius * 2)
    }

    func liveBadge() -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(Color.liveRed)
                .frame(width: 8, height: 8)
                .overlay(
                    Circle()
                        .stroke(Color.liveRed, lineWidth: 1)
                        .scaleEffect(1.5)
                        .opacity(0.5)
                )
            Text("LIVE")
                .font(.system(size: 11, weight: .black, design: .monospaced))
                .foregroundColor(.liveRed)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.black.opacity(0.7))
        .cornerRadius(4)
    }
}

// MARK: - UserDefaults Helpers
extension UserDefaults {
    static let stormCaster = UserDefaults(suiteName: "group.live.stormcaster") ?? .standard

    func storeSettings(_ settings: AppSettings) {
        if let data = try? JSONEncoder().encode(settings) {
            set(data, forKey: "appSettings")
        }
    }

    func loadSettings() -> AppSettings {
        guard let data = data(forKey: "appSettings"),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }
}

// MARK: - AVCaptureDevice Extensions
extension AVCaptureDevice {
    func safeSet(_ block: (AVCaptureDevice) -> Void) {
        do {
            try lockForConfiguration()
            block(self)
            unlockForConfiguration()
        } catch {
            print("Camera config error: \(error.localizedDescription)")
        }
    }
}

// MARK: - CMSampleBuffer Extensions
extension CMSampleBuffer {
    var presentationTimestamp: CMTime {
        CMSampleBufferGetPresentationTimeStamp(self)
    }

    var imageBuffer: CVImageBuffer? {
        CMSampleBufferGetImageBuffer(self)
    }
}

// MARK: - Double / Float Helpers
extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
    var degreesToRadians: Double { self * .pi / 180.0 }
}

extension Float {
    func clamped(to range: ClosedRange<Float>) -> Float {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

// MARK: - Date Helpers
extension Date {
    var utcString: String {
        let f = DateFormatter()
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "HH:mm:ss 'UTC'"
        return f.string(from: self)
    }

    var localTimeString: String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss z"
        return f.string(from: self)
    }
}

// MARK: - String Helpers
extension String {
    var isValidRTMPURL: Bool {
        hasPrefix("rtmp://") || hasPrefix("rtmps://")
    }

    var isValidRTSPURL: Bool {
        hasPrefix("rtsp://")
    }

    func censorProfanity() -> String {
        var result = self.lowercased()
        for word in Constants.ProfanityFilter.blockedWords {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let replacement = String(repeating: "*", count: word.count)
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: replacement
                )
            }
        }
        return result
    }

    var containsHateSpeech: Bool {
        let lower = self.lowercased()
        return Constants.ProfanityFilter.hateTerms.contains { lower.contains($0) }
    }

    var containsProfanity: Bool {
        let lower = self.lowercased()
        return Constants.ProfanityFilter.blockedWords.contains { lower.contains($0) }
    }
}
