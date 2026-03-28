import Foundation
import UIKit

// MARK: - App Constants
enum Constants {
    enum App {
        static let name = "StormCaster"
        static let version = "1.0.0"
        static let buildNumber = "1"
        static let bundleID = "live.stormcaster.app"
        static let websiteURL = "https://stormcaster.live"
        static let websiteIngestURL = "rtmp://ingest.stormcaster.live/live"
        static let websiteAPIBaseURL = "https://api.stormcaster.live/v1"
        static let websiteWSURL = "wss://api.stormcaster.live/ws"
    }

    enum Streaming {
        static let defaultAudioBitrate = 128_000
        static let defaultAudioSampleRate = 44100.0
        static let defaultAudioChannels = 2
        static let defaultKeyframeInterval = 2  // seconds
        static let reconnectBaseInterval: TimeInterval = 5.0
        static let maxReconnectAttempts = 10
        static let standbyFrameRate = 1  // 1 fps for standby screen
        static let bandwidthCheckInterval: TimeInterval = 2.0
        static let connectionTimeoutSeconds: TimeInterval = 10.0
        static let bufferSize = 4096
    }

    enum Camera {
        static let minZoom: CGFloat = 1.0
        static let maxZoom: CGFloat = 10.0
        static let minExposureBias: Float = -3.0
        static let maxExposureBias: Float = 3.0
        static let minTint: Float = -150.0
        static let maxTint: Float = 150.0
        static let minColorTemp: Float = 2000.0
        static let maxColorTemp: Float = 8000.0
        static let shutterAutoString = "Auto"
    }

    enum ContentModeration {
        static let musicDetectionConfidenceThreshold: Float = 0.85
        static let speechDetectionConfidenceThreshold: Float = 0.70
        static let musicDurationThresholdSeconds: TimeInterval = 2.0
        static let nudityConfidenceThreshold: Float = 0.80
        static let violenceConfidenceThreshold: Float = 0.80
        static let analysisWindowSeconds: TimeInterval = 1.0
        static let muteFadeOutSeconds: TimeInterval = 0.3
        static let muteFadeInSeconds: TimeInterval = 0.5
    }

    enum Overlay {
        static let defaultFontSize: CGFloat = 14.0
        static let largeFontSize: CGFloat = 18.0
        static let smallFontSize: CGFloat = 11.0
        static let defaultPadding: CGFloat = 8.0
        static let cornerRadius: CGFloat = 6.0
        static let backgroundOpacity: Double = 0.55
        static let textColor = UIColor.white
        static let shadowOpacity: Float = 0.8
        static let shadowRadius: CGFloat = 2.0
        static let watermarkMaxWidthRatio: CGFloat = 0.25
        static let watermarkMaxHeightRatio: CGFloat = 0.1
    }

    enum Recording {
        static let maxRecordingDurationHours: Double = 6.0
        static let minimumFreeSpaceGB: Double = 1.0
        static let chunkDurationMinutes: Double = 60.0 // Split into 1-hour chunks
    }

    enum UI {
        static let animationDuration: Double = 0.3
        static let hapticFeedbackEnabled = true
        static let idleTimerDisabledWhileStreaming = true
        static let primaryColor = "#FF6B00"    // Storm orange
        static let accentColor  = "#00C8FF"    // Sky blue
        static let dangerColor  = "#FF3B30"
        static let warningColor = "#FF9500"
    }

    enum Security {
        static let keychainService = "live.stormcaster.keychain"
        static let keychainAccessGroup: String? = nil
        static let encryptionKeySize = 256
        static let saltLength = 32
        static let pbkdf2Iterations = 100_000
        static let certificatePinningEnabled = true
        static let maxLoginAttempts = 5
        static let sessionTimeoutSeconds: TimeInterval = 3600 * 24  // 24 hours
    }

    enum ProfanityFilter {
        // Basic profanity list — extend via server-side config
        static let blockedWords: Set<String> = [
            "fuck", "shit", "bitch", "asshole", "cunt", "dick", "cock", "pussy",
            "nigger", "nigga", "faggot", "fag", "retard", "whore", "slut",
            "bastard", "piss", "damn", "crap", "ass", "motherfucker", "fucker"
        ]
        static let hateTerms: Set<String> = [
            "nigger", "nigga", "faggot", "fag", "chink", "spic", "kike", "wetback",
            "gook", "towelhead", "raghead", "cracker", "honky", "tranny"
        ]
    }
}

// MARK: - Notification Names
extension Notification.Name {
    static let appWillResignActive   = Notification.Name("appWillResignActive")
    static let appDidBecomeActive    = Notification.Name("appDidBecomeActive")
    static let streamDidStart        = Notification.Name("streamDidStart")
    static let streamDidStop         = Notification.Name("streamDidStop")
    static let streamDidDrop         = Notification.Name("streamDidDrop")
    static let streamDidReconnect    = Notification.Name("streamDidReconnect")
    static let recordingDidStart     = Notification.Name("recordingDidStart")
    static let recordingDidStop      = Notification.Name("recordingDidStop")
    static let bandwidthDidUpdate    = Notification.Name("bandwidthDidUpdate")
    static let locationDidUpdate     = Notification.Name("locationDidUpdate")
    static let contentFlagRaised     = Notification.Name("contentFlagRaised")
}
