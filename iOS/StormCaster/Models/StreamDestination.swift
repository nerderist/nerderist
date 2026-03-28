import Foundation
import SwiftUI

// MARK: - Platform Type
enum PlatformType: String, Codable, CaseIterable, Identifiable {
    case youtube    = "YouTube"
    case facebook   = "Facebook"
    case twitter    = "X (Twitter)"
    case rtmp       = "RTMP"
    case rtsp       = "RTSP"
    case website    = "Website"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .youtube:  return "play.rectangle.fill"
        case .facebook: return "person.2.fill"
        case .twitter:  return "bird"
        case .rtmp:     return "antenna.radiowaves.left.and.right"
        case .rtsp:     return "dot.radiowaves.left.and.right"
        case .website:  return "globe"
        }
    }

    var accentColor: Color {
        switch self {
        case .youtube:  return Color(red: 1.0, green: 0.0, blue: 0.0)
        case .facebook: return Color(red: 0.23, green: 0.35, blue: 0.60)
        case .twitter:  return Color(red: 0.0, green: 0.0, blue: 0.0)
        case .rtmp:     return Color(red: 0.95, green: 0.60, blue: 0.07)
        case .rtsp:     return Color(red: 0.20, green: 0.78, blue: 0.35)
        case .website:  return Color(red: 0.40, green: 0.60, blue: 1.0)
        }
    }

    var defaultRTMPPort: Int {
        switch self {
        case .youtube, .facebook, .twitter, .rtmp, .website: return 1935
        case .rtsp: return 554
        }
    }
}

// MARK: - Destination Overlay Config
struct DestinationOverlayConfig: Codable, Equatable {
    var showWatermark: Bool = true
    var showCompass: Bool = true
    var showCountyState: Bool = true
    var showUTCTime: Bool = true
    var showLocalTime: Bool = true
    var showUsername: Bool = true
    var showBandwidth: Bool = false
    var showCoordinates: Bool = false

    static var all: DestinationOverlayConfig {
        DestinationOverlayConfig(
            showWatermark: true, showCompass: true,
            showCountyState: true, showUTCTime: true,
            showLocalTime: true, showUsername: true,
            showBandwidth: false, showCoordinates: false
        )
    }

    static var none: DestinationOverlayConfig {
        DestinationOverlayConfig(
            showWatermark: false, showCompass: false,
            showCountyState: false, showUTCTime: false,
            showLocalTime: false, showUsername: false,
            showBandwidth: false, showCoordinates: false
        )
    }
}

// MARK: - Stream Destination
struct StreamDestination: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var platform: PlatformType
    var streamURL: String        // RTMP/RTSP base URL
    var streamKey: String        // Stream key (encrypted at rest)
    var isEnabled: Bool = true
    var isActive: Bool = false
    var overlayConfig: DestinationOverlayConfig = .all
    var reconnectOnDrop: Bool = true
    var reconnectIntervalSeconds: Int = 5
    var maxReconnectAttempts: Int = 10

    // YouTube-specific
    var youtubeAPIKey: String = ""
    var youtubeChannelID: String = ""

    // Facebook-specific
    var facebookAccessToken: String = ""
    var facebookPageID: String = ""

    // X/Twitter-specific
    var twitterAPIKey: String = ""
    var twitterAPISecret: String = ""
    var twitterBearerToken: String = ""

    // Computed full URL
    var fullStreamURL: String {
        switch platform {
        case .youtube:
            return "rtmp://a.rtmp.youtube.com/live2/\(streamKey)"
        case .facebook:
            return "rtmps://live-api-s.facebook.com:443/rtmp/\(streamKey)"
        case .twitter:
            return "rtmp://ingest.pscp.tv:80/x/\(streamKey)"
        case .rtmp, .website:
            return streamURL.hasSuffix("/") ? "\(streamURL)\(streamKey)" : "\(streamURL)/\(streamKey)"
        case .rtsp:
            return streamURL
        }
    }

    var statusColor: Color {
        isActive ? .green : (isEnabled ? .yellow : .gray)
    }

    var statusLabel: String {
        isActive ? "LIVE" : (isEnabled ? "READY" : "OFF")
    }

    // MARK: - Default Destinations
    static var defaultYouTube: StreamDestination {
        StreamDestination(
            name: "YouTube Live",
            platform: .youtube,
            streamURL: "rtmp://a.rtmp.youtube.com/live2",
            streamKey: ""
        )
    }

    static var defaultFacebook: StreamDestination {
        StreamDestination(
            name: "Facebook Live",
            platform: .facebook,
            streamURL: "rtmps://live-api-s.facebook.com:443/rtmp",
            streamKey: ""
        )
    }

    static var defaultTwitter: StreamDestination {
        StreamDestination(
            name: "X Live",
            platform: .twitter,
            streamURL: "rtmp://ingest.pscp.tv:80/x",
            streamKey: ""
        )
    }

    static var defaultRTMP: StreamDestination {
        StreamDestination(
            name: "Custom RTMP",
            platform: .rtmp,
            streamURL: "rtmp://",
            streamKey: ""
        )
    }

    static var defaultRTSP: StreamDestination {
        StreamDestination(
            name: "Custom RTSP",
            platform: .rtsp,
            streamURL: "rtsp://",
            streamKey: ""
        )
    }

    static var defaultWebsite: StreamDestination {
        StreamDestination(
            name: "StormCaster.live",
            platform: .website,
            streamURL: "rtmp://ingest.stormcaster.live/live",
            streamKey: ""
        )
    }
}

// MARK: - Stream Connection State
enum StreamConnectionState: Equatable {
    case idle
    case connecting
    case live
    case standby
    case reconnecting(attempt: Int)
    case failed(reason: String)
    case stopped

    var label: String {
        switch self {
        case .idle:                       return "IDLE"
        case .connecting:                 return "CONNECTING"
        case .live:                       return "LIVE"
        case .standby:                    return "STANDBY"
        case .reconnecting(let attempt):  return "RECONNECTING (\(attempt))"
        case .failed(let reason):         return "FAILED: \(reason)"
        case .stopped:                    return "STOPPED"
        }
    }

    var color: Color {
        switch self {
        case .live:          return .green
        case .connecting:    return .yellow
        case .standby:       return .orange
        case .reconnecting:  return .orange
        case .failed:        return .red
        case .idle, .stopped: return .gray
        }
    }

    var isStreaming: Bool {
        if case .live = self { return true }
        return false
    }
}
