import Foundation
import SwiftUI
import CoreLocation

// MARK: - Compass Direction
struct CompassReading {
    var degrees: Double           // 0-360
    var cardinal: String          // N, NE, E, etc.
    var accuracy: Double          // degrees of accuracy

    static var unknown: CompassReading {
        CompassReading(degrees: 0, cardinal: "N", accuracy: -1)
    }

    init(degrees: Double, cardinal: String = "", accuracy: Double = -1) {
        self.degrees = degrees
        self.accuracy = accuracy
        if cardinal.isEmpty {
            self.cardinal = CompassReading.cardinalDirection(for: degrees)
        } else {
            self.cardinal = cardinal
        }
    }

    static func cardinalDirection(for degrees: Double) -> String {
        let directions = ["N","NNE","NE","ENE","E","ESE","SE","SSE",
                          "S","SSW","SW","WSW","W","WNW","NW","NNW"]
        let index = Int((degrees + 11.25) / 22.5) % 16
        return directions[index]
    }
}

// MARK: - Location Info
struct LocationInfo {
    var coordinate: CLLocationCoordinate2D
    var altitude: Double
    var speed: Double              // m/s
    var heading: Double            // degrees
    var county: String
    var state: String
    var country: String
    var horizontalAccuracy: Double

    var speedMPH: Double { speed * 2.23694 }
    var speedKPH: Double { speed * 3.6 }
    var altitudeFeet: Double { altitude * 3.28084 }

    static var unknown: LocationInfo {
        LocationInfo(
            coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0),
            altitude: 0, speed: 0, heading: 0,
            county: "", state: "", country: "",
            horizontalAccuracy: -1
        )
    }
}

// MARK: - Overlay Time
struct OverlayTimeInfo {
    var utcTime: String
    var localTime: String
    var date: String
    var utcDate: String

    static var current: OverlayTimeInfo {
        let now = Date()
        let localFormatter = DateFormatter()
        localFormatter.dateFormat = "HH:mm:ss"
        localFormatter.timeZone = TimeZone.current

        let utcFormatter = DateFormatter()
        utcFormatter.dateFormat = "HH:mm:ss"
        utcFormatter.timeZone = TimeZone(identifier: "UTC")

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        dateFormatter.timeZone = TimeZone.current

        let utcDateFormatter = DateFormatter()
        utcDateFormatter.dateFormat = "yyyy-MM-dd"
        utcDateFormatter.timeZone = TimeZone(identifier: "UTC")

        return OverlayTimeInfo(
            utcTime: utcFormatter.string(from: now),
            localTime: localFormatter.string(from: now),
            date: dateFormatter.string(from: now),
            utcDate: utcDateFormatter.string(from: now)
        )
    }
}

// MARK: - Bandwidth Info
struct BandwidthInfo {
    var uploadKbps: Double
    var downloadKbps: Double
    var signalStrength: Int        // 0-4 bars
    var networkType: String        // "5G", "LTE", "WiFi", etc.

    var uploadMbps: Double { uploadKbps / 1000.0 }

    var qualityColor: Color {
        switch uploadKbps {
        case 5000...:   return .green
        case 2500..<5000: return Color(red: 0.5, green: 1.0, blue: 0)
        case 1000..<2500: return .yellow
        case 500..<1000:  return .orange
        default:           return .red
        }
    }

    var qualityLabel: String {
        switch uploadKbps {
        case 5000...:     return "Excellent"
        case 2500..<5000: return "Good"
        case 1000..<2500: return "Fair"
        case 500..<1000:  return "Poor"
        default:           return "Critical"
        }
    }

    var formattedUpload: String {
        if uploadKbps >= 1000 {
            return String(format: "%.1f Mbps", uploadMbps)
        } else {
            return String(format: "%.0f Kbps", uploadKbps)
        }
    }

    static var unknown: BandwidthInfo {
        BandwidthInfo(uploadKbps: 0, downloadKbps: 0, signalStrength: 0, networkType: "Unknown")
    }
}

// MARK: - Live Overlay State (all data for rendering overlays)
struct LiveOverlayState {
    var location: LocationInfo = .unknown
    var compass: CompassReading = .unknown
    var bandwidth: BandwidthInfo = .unknown
    var time: OverlayTimeInfo = .current
    var username: String = ""
    var isRecording: Bool = false
    var isMuted: Bool = false
    var streamDuration: TimeInterval = 0

    var formattedDuration: String {
        let h = Int(streamDuration) / 3600
        let m = Int(streamDuration) % 3600 / 60
        let s = Int(streamDuration) % 60
        if h > 0 {
            return String(format: "%02d:%02d:%02d", h, m, s)
        } else {
            return String(format: "%02d:%02d", m, s)
        }
    }
}
