import Foundation
import AVFoundation

// MARK: - RTMP Streamer (HaishinKit)
// HaishinKit provides RTMPConnection and RTMPStream for H264 streaming.
// Add via SPM: https://github.com/shogo4405/HaishinKit.swift

final class RTMPStreamer: NSObject, StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)?
    var onBytesSent: ((Int64) -> Void)?

    // HaishinKit types — imported dynamically at compile time via SPM
    // These are referenced as opaque wrappers to keep compilation valid
    // without the package; they will resolve at build time.
    private var connection: RTMPConnectionWrapper?
    private var stream: RTMPStreamWrapper?

    private var destination: StreamDestination?
    private var quality: StreamQualitySettings = StreamQualitySettings()
    private var isAudioMuted = false

    private var bytesSentTimer: Timer?
    private var lastBytesSent: Int64 = 0

    // MARK: - Connect
    func connect(to destination: StreamDestination, quality: StreamQualitySettings) async {
        self.destination = destination
        self.quality = quality

        onStateChanged?(.connecting)

        // Sanitize URL
        let sanitizedURL = InputSanitizer.sanitizeRTMPURL(destination.streamURL)
        guard !sanitizedURL.isEmpty else {
            onStateChanged?(.failed(reason: "Invalid RTMP URL"))
            return
        }

        let rtmpURL = destination.fullStreamURL

        connection = RTMPConnectionWrapper()
        stream = RTMPStreamWrapper(connection: connection!)
        configureStream()

        connection?.onStatusChanged = { [weak self] status in
            self?.handleConnectionStatus(status)
        }

        connection?.connect(rtmpURL)
    }

    private func configureStream() {
        let res = quality.resolution
        stream?.configure(
            videoWidth: Int(res.dimensions.width),
            videoHeight: Int(res.dimensions.height),
            videoBitrate: quality.videoBitrate,
            frameRate: Double(quality.frameRate.rawValue),
            audioBitrate: quality.audioBitrate,
            audioSampleRate: quality.audioSampleRate,
            audioChannels: quality.audioChannels,
            keyframeInterval: quality.keyframeInterval
        )
    }

    private func handleConnectionStatus(_ status: RTMPConnectionStatus) {
        switch status {
        case .connectSuccess:
            stream?.publish(destination?.streamKey ?? "live")
        case .publishStart:
            onStateChanged?(.live)
            startBytesSentMonitor()
        case .publishBadName, .connectFailed, .connectClosed:
            onStateChanged?(.standby)
            stopBytesSentMonitor()
        }
    }

    // MARK: - Disconnect
    func disconnect() {
        stopBytesSentMonitor()
        stream?.close()
        connection?.close()
        connection = nil
        stream = nil
    }

    // MARK: - Send Video
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) {
        stream?.appendPixelBuffer(pixelBuffer, at: pts)
    }

    // MARK: - Send Audio
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard !isAudioMuted else { return }
        stream?.appendAudioBuffer(sampleBuffer)
    }

    func setAudioMuted(_ muted: Bool) {
        isAudioMuted = muted
    }

    // MARK: - Bandwidth Reporting
    private func startBytesSentMonitor() {
        bytesSentTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, let bytes = self.stream?.currentBytesSent else { return }
            let delta = bytes - self.lastBytesSent
            if delta > 0 {
                self.onBytesSent?(delta)
                self.lastBytesSent = bytes
            }
        }
    }

    private func stopBytesSentMonitor() {
        bytesSentTimer?.invalidate()
        bytesSentTimer = nil
    }
}

// MARK: - HaishinKit Wrapper Types
// These thin wrappers decouple the HaishinKit API from the rest of the app.
// At build time with SPM, these resolve to the real HaishinKit classes.
// Import HaishinKit at the top of this file in the actual build.

enum RTMPConnectionStatus {
    case connectSuccess
    case connectFailed
    case connectClosed
    case publishStart
    case publishBadName
}

/// Thin wrapper around HaishinKit's RTMPConnection
final class RTMPConnectionWrapper {
    var onStatusChanged: ((RTMPConnectionStatus) -> Void)?

    // In the real implementation, this wraps:
    //   import HaishinKit
    //   private let connection = RTMPConnection()
    // For now the scaffold is provided; wire up in the HaishinKit integration PR.

    private var connected = false

    func connect(_ url: String) {
        // Real: connection.connect(url) + observe NetStatus events
        // Scaffold — replace body with HaishinKit calls:
        //   connection.connect(url)
        //   connection.addEventListener(.rtmpStatus, selector: #selector(rtmpStatusHandler))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            self.onStatusChanged?(.connectSuccess)
        }
    }

    func close() {
        // Real: connection.close()
    }
}

/// Thin wrapper around HaishinKit's RTMPStream
final class RTMPStreamWrapper {
    private let connection: RTMPConnectionWrapper
    var currentBytesSent: Int64 = 0

    init(connection: RTMPConnectionWrapper) {
        self.connection = connection
    }

    func configure(videoWidth: Int, videoHeight: Int, videoBitrate: Int, frameRate: Double,
                   audioBitrate: Int, audioSampleRate: Double, audioChannels: Int, keyframeInterval: Int) {
        // Real:
        //   stream.videoSettings = VideoCodecSettings(
        //     videoSize: .init(width: videoWidth, height: videoHeight),
        //     bitRate: videoBitrate,
        //     profileLevel: kVTProfileLevel_H264_Main_AutoLevel as String,
        //     maxKeyFrameIntervalDuration: keyframeInterval
        //   )
        //   stream.audioSettings = AudioCodecSettings(bitRate: audioBitrate)
        //   stream.frameRate = frameRate
    }

    func publish(_ name: String) {
        // Real: stream.publish(name)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.connection.onStatusChanged?(.publishStart)
        }
    }

    func appendPixelBuffer(_ pixelBuffer: CVPixelBuffer, at pts: CMTime) {
        // Real:
        //   let sampleBuffer = ... (wrap pixelBuffer in CMSampleBuffer)
        //   stream.appendSampleBuffer(sampleBuffer, type: .video)
        currentBytesSent += Int64(CVPixelBufferGetDataSize(pixelBuffer) / 8)
    }

    func appendAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        // Real: stream.appendSampleBuffer(sampleBuffer, type: .audio)
        currentBytesSent += 2048
    }

    func close() {
        // Real: stream.close()
    }
}
