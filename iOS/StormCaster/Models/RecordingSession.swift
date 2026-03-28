import Foundation
import AVFoundation

// MARK: - Recording Session
struct RecordingSession: Identifiable {
    let id: UUID = UUID()
    let startTime: Date
    var endTime: Date?
    var rawURL: URL?
    var watermarkedURL: URL?
    var thumbnailURL: URL?
    var durationSeconds: Double = 0
    var fileSizeBytes: Int64 = 0
    var resolution: VideoResolution = .hd1080

    var isComplete: Bool { endTime != nil }

    var formattedDuration: String {
        let h = Int(durationSeconds) / 3600
        let m = Int(durationSeconds) % 3600 / 60
        let s = Int(durationSeconds) % 60
        if h > 0 {
            return String(format: "%dh %02dm %02ds", h, m, s)
        }
        return String(format: "%dm %02ds", m, s)
    }

    var formattedFileSize: String {
        let gb = Double(fileSizeBytes) / 1_000_000_000.0
        if gb >= 1.0 {
            return String(format: "%.2f GB", gb)
        }
        let mb = Double(fileSizeBytes) / 1_000_000.0
        return String(format: "%.1f MB", mb)
    }

    var formattedStartTime: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: startTime)
    }
}

// MARK: - Recording State
enum RecordingState {
    case idle
    case preparing
    case recording
    case finalizing
    case completed(session: RecordingSession)
    case failed(error: Error)

    var isActive: Bool {
        switch self {
        case .recording, .preparing: return true
        default: return false
        }
    }
}

// MARK: - Recording Configuration
struct RecordingConfiguration {
    var resolution: VideoResolution = .hd1080  // Always 1080 for recordings
    var videoBitrate: Int = VideoResolution.hd1080.recordingBitrate
    var audioBitrate: Int = 192_000
    var audioSampleRate: Double = 48000
    var audioChannels: Int = 2
    var fileType: AVFileType = .mp4
    var outputDirectory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("StormCaster/Recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func generateFilename(suffix: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let timestamp = formatter.string(from: Date())
        return outputDirectory.appendingPathComponent("SC_\(timestamp)_\(suffix).mp4")
    }
}
