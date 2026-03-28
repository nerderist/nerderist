import Foundation
import AVFoundation

// MARK: - Video Resolution
enum VideoResolution: String, Codable, CaseIterable, Identifiable {
    case hd720  = "720p"
    case hd1080 = "1080p"

    var id: String { rawValue }

    var dimensions: CMVideoDimensions {
        switch self {
        case .hd720:  return CMVideoDimensions(width: 1280, height: 720)
        case .hd1080: return CMVideoDimensions(width: 1920, height: 1080)
        }
    }

    var capturePreset: AVCaptureSession.Preset {
        switch self {
        case .hd720:  return .hd1280x720
        case .hd1080: return .hd1920x1080
        }
    }

    var bitrate: Int {
        switch self {
        case .hd720:  return 2_500_000   // 2.5 Mbps
        case .hd1080: return 4_500_000   // 4.5 Mbps
        }
    }

    var recordingBitrate: Int {
        switch self {
        case .hd720:  return 8_000_000   // 8 Mbps for recording
        case .hd1080: return 16_000_000  // 16 Mbps for recording
        }
    }
}

// MARK: - Frame Rate
enum FrameRate: Int, Codable, CaseIterable, Identifiable {
    case fps24 = 24
    case fps30 = 30
    case fps60 = 60

    var id: Int { rawValue }
    var label: String { "\(rawValue) fps" }
}

// MARK: - White Balance Mode
enum WhiteBalanceMode: String, Codable, CaseIterable, Identifiable {
    case auto       = "Auto"
    case daylight   = "Daylight"
    case cloudy     = "Cloudy"
    case shade      = "Shade"
    case tungsten   = "Tungsten"
    case fluorescent = "Fluorescent"
    case flash      = "Flash"
    case custom     = "Custom"

    var id: String { rawValue }

    var temperature: Float {
        switch self {
        case .auto:          return 0      // System controlled
        case .daylight:      return 5500
        case .cloudy:        return 6500
        case .shade:         return 7500
        case .tungsten:      return 3200
        case .fluorescent:   return 4000
        case .flash:         return 5500
        case .custom:        return 5500
        }
    }
}

// MARK: - Focus Mode
enum FocusMode: String, Codable, CaseIterable, Identifiable {
    case auto       = "Auto"
    case continuous = "Continuous"
    case manual     = "Manual"
    case locked     = "Locked"

    var id: String { rawValue }

    var avFocusMode: AVCaptureDevice.FocusMode {
        switch self {
        case .auto:       return .autoFocus
        case .continuous: return .continuousAutoFocus
        case .manual:     return .autoFocus   // We set lensPosition manually
        case .locked:     return .locked
        }
    }
}

// MARK: - Watermark Position
enum WatermarkPosition: String, Codable, CaseIterable, Identifiable {
    case topLeft     = "Top Left"
    case topRight    = "Top Right"
    case bottomLeft  = "Bottom Left"
    case bottomRight = "Bottom Right"
    case center      = "Center"

    var id: String { rawValue }
}

// MARK: - Stream Quality Settings
struct StreamQualitySettings: Codable, Equatable {
    var resolution: VideoResolution = .hd1080
    var frameRate: FrameRate = .fps30
    var videoBitrate: Int = VideoResolution.hd1080.bitrate
    var audioBitrate: Int = 128_000
    var audioSampleRate: Double = 44100
    var audioChannels: Int = 2
    var keyframeInterval: Int = 2   // Seconds
    var useHardwareEncoding: Bool = true
    var h264Profile: H264Profile = .main
}

enum H264Profile: String, Codable {
    case baseline = "Baseline"
    case main     = "Main"
    case high     = "High"
}

// MARK: - Camera Settings
struct CameraSettings: Codable, Equatable {
    var isUsingFrontCamera: Bool = false
    var zoomFactor: CGFloat = 1.0
    var minZoomFactor: CGFloat = 1.0
    var maxZoomFactor: CGFloat = 10.0

    // Exposure
    var exposureMode: AVCaptureDevice.ExposureMode = .continuousAutoExposure
    var exposureBias: Float = 0.0        // EV -3 to +3
    var iso: Float = 0                    // 0 = auto
    var shutterSpeed: CMTime = .invalid   // .invalid = auto

    // White Balance
    var whiteBalanceMode: WhiteBalanceMode = .auto
    var colorTemperature: Float = 5500
    var tint: Float = 0.0                 // -150 to +150

    // Focus
    var focusMode: FocusMode = .continuous
    var lensPosition: Float = 0.5         // 0.0 (near) to 1.0 (far)
    var focusPointOfInterest: CGPoint = CGPoint(x: 0.5, y: 0.5)

    // Post-processing
    var sharpness: Float = 0.0            // -1.0 to 1.0
    var noiseReduction: Float = 0.5       // 0.0 to 1.0
    var grain: Float = 0.0               // 0.0 to 1.0 (film grain)
    var saturation: Float = 1.0          // 0.0 to 2.0
    var contrast: Float = 1.0            // 0.5 to 1.5
    var brightness: Float = 0.0          // -1.0 to 1.0
    var stabilizationEnabled: Bool = true
    var hdrEnabled: Bool = false

    // Torch
    var torchEnabled: Bool = false
    var torchLevel: Float = 1.0          // 0.0 to 1.0

    enum CodingKeys: String, CodingKey {
        case isUsingFrontCamera, zoomFactor, minZoomFactor, maxZoomFactor
        case exposureBias, iso, colorTemperature, tint
        case lensPosition, focusPointOfInterest
        case sharpness, noiseReduction, grain, saturation, contrast, brightness
        case stabilizationEnabled, hdrEnabled, torchEnabled, torchLevel
        case whiteBalanceMode, focusMode
        // Skip non-Codable AVFoundation types - handled via custom init/encode
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isUsingFrontCamera = try container.decodeIfPresent(Bool.self, forKey: .isUsingFrontCamera) ?? false
        zoomFactor = try container.decodeIfPresent(CGFloat.self, forKey: .zoomFactor) ?? 1.0
        minZoomFactor = try container.decodeIfPresent(CGFloat.self, forKey: .minZoomFactor) ?? 1.0
        maxZoomFactor = try container.decodeIfPresent(CGFloat.self, forKey: .maxZoomFactor) ?? 10.0
        exposureBias = try container.decodeIfPresent(Float.self, forKey: .exposureBias) ?? 0.0
        iso = try container.decodeIfPresent(Float.self, forKey: .iso) ?? 0
        colorTemperature = try container.decodeIfPresent(Float.self, forKey: .colorTemperature) ?? 5500
        tint = try container.decodeIfPresent(Float.self, forKey: .tint) ?? 0.0
        lensPosition = try container.decodeIfPresent(Float.self, forKey: .lensPosition) ?? 0.5
        let fpx = try container.decodeIfPresent(Double.self, forKey: .focusPointOfInterest) ?? 0.5
        focusPointOfInterest = CGPoint(x: fpx, y: fpx)
        sharpness = try container.decodeIfPresent(Float.self, forKey: .sharpness) ?? 0.0
        noiseReduction = try container.decodeIfPresent(Float.self, forKey: .noiseReduction) ?? 0.5
        grain = try container.decodeIfPresent(Float.self, forKey: .grain) ?? 0.0
        saturation = try container.decodeIfPresent(Float.self, forKey: .saturation) ?? 1.0
        contrast = try container.decodeIfPresent(Float.self, forKey: .contrast) ?? 1.0
        brightness = try container.decodeIfPresent(Float.self, forKey: .brightness) ?? 0.0
        stabilizationEnabled = try container.decodeIfPresent(Bool.self, forKey: .stabilizationEnabled) ?? true
        hdrEnabled = try container.decodeIfPresent(Bool.self, forKey: .hdrEnabled) ?? false
        torchEnabled = try container.decodeIfPresent(Bool.self, forKey: .torchEnabled) ?? false
        torchLevel = try container.decodeIfPresent(Float.self, forKey: .torchLevel) ?? 1.0
        whiteBalanceMode = try container.decodeIfPresent(WhiteBalanceMode.self, forKey: .whiteBalanceMode) ?? .auto
        focusMode = try container.decodeIfPresent(FocusMode.self, forKey: .focusMode) ?? .continuous
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isUsingFrontCamera, forKey: .isUsingFrontCamera)
        try container.encode(zoomFactor, forKey: .zoomFactor)
        try container.encode(minZoomFactor, forKey: .minZoomFactor)
        try container.encode(maxZoomFactor, forKey: .maxZoomFactor)
        try container.encode(exposureBias, forKey: .exposureBias)
        try container.encode(iso, forKey: .iso)
        try container.encode(colorTemperature, forKey: .colorTemperature)
        try container.encode(tint, forKey: .tint)
        try container.encode(lensPosition, forKey: .lensPosition)
        try container.encode(Double(focusPointOfInterest.x), forKey: .focusPointOfInterest)
        try container.encode(sharpness, forKey: .sharpness)
        try container.encode(noiseReduction, forKey: .noiseReduction)
        try container.encode(grain, forKey: .grain)
        try container.encode(saturation, forKey: .saturation)
        try container.encode(contrast, forKey: .contrast)
        try container.encode(brightness, forKey: .brightness)
        try container.encode(stabilizationEnabled, forKey: .stabilizationEnabled)
        try container.encode(hdrEnabled, forKey: .hdrEnabled)
        try container.encode(torchEnabled, forKey: .torchEnabled)
        try container.encode(torchLevel, forKey: .torchLevel)
        try container.encode(whiteBalanceMode, forKey: .whiteBalanceMode)
        try container.encode(focusMode, forKey: .focusMode)
    }
}

// MARK: - App Settings
struct AppSettings: Codable {
    var username: String = ""
    var watermarkText: String = "StormCaster"
    var watermarkLogoEnabled: Bool = true
    var watermarkPosition: WatermarkPosition = .topLeft
    var watermarkOpacity: Double = 0.85
    var streamQuality: StreamQualitySettings = StreamQualitySettings()
    var camera: CameraSettings = CameraSettings()
    var destinations: [StreamDestination] = [
        .defaultYouTube, .defaultFacebook, .defaultTwitter,
        .defaultRTMP, .defaultRTSP, .defaultWebsite
    ]
    var contentModerationEnabled: Bool = true
    var profanityFilterEnabled: Bool = true
    var musicMuteEnabled: Bool = true
    var nudityFilterEnabled: Bool = true
    var violenceFilterEnabled: Bool = true
    var autoReconnect: Bool = true
    var standbyImageEnabled: Bool = true
    var recordingEnabled: Bool = true
    var recordBothVersions: Bool = true  // Raw + watermarked
}
