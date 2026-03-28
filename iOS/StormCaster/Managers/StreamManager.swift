import Foundation
import AVFoundation
import Combine
import UIKit

// MARK: - Stream Manager
// Coordinates multiple simultaneous destinations using HaishinKit RTMP
final class StreamManager: NSObject, ObservableObject {
    @Published var destinationStates: [UUID: StreamConnectionState] = [:]
    @Published var anyLive: Bool = false
    @Published var isMuted: Bool = false
    @Published var activeDestinationCount: Int = 0

    // Per-destination streamers
    private var streamers: [UUID: AnyStreamer] = [:]
    private var reconnectTimers: [UUID: Timer] = [:]
    private var reconnectAttempts: [UUID: Int] = [:]

    // Dependencies
    var settings: AppSettings = AppSettings()
    weak var overlayManager: OverlayManager?
    weak var bandwidthMonitor: BandwidthMonitor?

    // Audio mute state (from ContentModerationManager)
    var audioMuted: Bool = false {
        didSet {
            streamers.values.forEach { $0.setAudioMuted(audioMuted) }
        }
    }

    // Standby state per destination
    private var standbyActive: [UUID: Bool] = [:]

    // MARK: - Start Streaming
    func startStreaming(to destinations: [StreamDestination]) async {
        for destination in destinations where destination.isEnabled {
            await startStream(to: destination)
        }
        updateAggregateState()
    }

    func startStream(to destination: StreamDestination) async {
        let streamer = makeStreamer(for: destination)
        streamers[destination.id] = streamer
        destinationStates[destination.id] = .connecting
        reconnectAttempts[destination.id] = 0
        standbyActive[destination.id] = false

        streamer.onStateChanged = { [weak self] state in
            DispatchQueue.main.async {
                self?.destinationStates[destination.id] = state
                self?.handleStateChange(state, for: destination)
                self?.updateAggregateState()
            }
        }
        streamer.onBytesSent = { [weak self] bytes in
            self?.bandwidthMonitor?.reportBytesSent(bytes)
        }

        await streamer.connect(to: destination, quality: settings.streamQuality)
    }

    // MARK: - Stop Streaming
    func stopAll() {
        for (id, streamer) in streamers {
            streamer.disconnect()
            destinationStates[id] = .stopped
            cancelReconnect(id)
        }
        streamers.removeAll()
        standbyActive.removeAll()
        updateAggregateState()
    }

    func stopStream(for destinationID: UUID) {
        streamers[destinationID]?.disconnect()
        streamers.removeValue(forKey: destinationID)
        destinationStates[destinationID] = .stopped
        cancelReconnect(destinationID)
        standbyActive[destinationID] = false
        updateAggregateState()
    }

    // MARK: - Send Video Frame
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) {
        for (id, streamer) in streamers {
            guard destinationStates[id] == .live || destinationStates[id] == .standby else { continue }

            let destination = settings.destinations.first(where: { $0.id == id })

            if standbyActive[id] == true {
                // Send standby frame instead of live feed
                if let dest = destination,
                   let sb = overlayManager?.generateStandbyFrame(size: CGSize(width: 1920, height: 1080), destinationName: dest.name) {
                    streamer.sendVideoFrame(sb, pts: pts)
                }
            } else if let dest = destination {
                // Composite per-destination overlays
                let composed = overlayManager?.composite(onto: pixelBuffer, overlayConfig: dest.overlayConfig) ?? pixelBuffer
                streamer.sendVideoFrame(composed, pts: pts)
            }
        }
    }

    // MARK: - Send Audio Buffer
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard !audioMuted else { return }
        streamers.values.forEach { $0.sendAudioBuffer(sampleBuffer) }
    }

    // MARK: - State Handling
    private func handleStateChange(_ state: StreamConnectionState, for destination: StreamDestination) {
        switch state {
        case .failed, .standby:
            if destination.reconnectOnDrop && settings.autoReconnect {
                standbyActive[destination.id] = true
                scheduleReconnect(for: destination)
            }
        case .live:
            standbyActive[destination.id] = false
            cancelReconnect(destination.id)
            reconnectAttempts[destination.id] = 0
            NotificationCenter.default.post(name: .streamDidReconnect, object: destination.id)
        case .stopped:
            cancelReconnect(destination.id)
        default:
            break
        }
    }

    private func updateAggregateState() {
        activeDestinationCount = destinationStates.values.filter { $0.isStreaming }.count
        anyLive = activeDestinationCount > 0
    }

    // MARK: - Reconnect Logic
    private func scheduleReconnect(for destination: StreamDestination) {
        let id = destination.id
        let attempt = (reconnectAttempts[id] ?? 0) + 1
        guard attempt <= destination.maxReconnectAttempts else {
            destinationStates[id] = .failed(reason: "Max reconnect attempts reached")
            standbyActive[id] = false
            return
        }
        reconnectAttempts[id] = attempt

        // Exponential backoff: 5s, 10s, 20s, 40s... capped at 60s
        let delay = min(Double(destination.reconnectIntervalSeconds) * pow(2.0, Double(attempt - 1)), 60.0)
        destinationStates[id] = .reconnecting(attempt: attempt)

        reconnectTimers[id]?.invalidate()
        reconnectTimers[id] = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            Task {
                await self.startStream(to: destination)
            }
        }
    }

    private func cancelReconnect(_ id: UUID) {
        reconnectTimers[id]?.invalidate()
        reconnectTimers.removeValue(forKey: id)
    }

    // MARK: - Factory
    private func makeStreamer(for destination: StreamDestination) -> AnyStreamer {
        switch destination.platform {
        case .youtube:
            return YouTubeStreamer()
        case .facebook:
            return FacebookStreamer()
        case .twitter:
            return TwitterStreamer()
        case .rtmp:
            return RTMPStreamer()
        case .rtsp:
            return RTSPStreamer()
        case .website:
            return WebsiteStreamer()
        }
    }
}

// MARK: - Streamer Protocol
protocol StreamerProtocol: AnyObject {
    var onStateChanged: ((StreamConnectionState) -> Void)? { get set }
    var onBytesSent: ((Int64) -> Void)? { get set }
    func connect(to destination: StreamDestination, quality: StreamQualitySettings) async
    func disconnect()
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime)
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer)
    func setAudioMuted(_ muted: Bool)
}

// Type-erased wrapper
final class AnyStreamer: StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)? {
        get { _base.onStateChanged }
        set { _base.onStateChanged = newValue }
    }
    var onBytesSent: ((Int64) -> Void)? {
        get { _base.onBytesSent }
        set { _base.onBytesSent = newValue }
    }

    private let _base: any StreamerProtocol

    init(_ base: any StreamerProtocol) { _base = base }

    func connect(to destination: StreamDestination, quality: StreamQualitySettings) async {
        await _base.connect(to: destination, quality: quality)
    }
    func disconnect() { _base.disconnect() }
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) { _base.sendVideoFrame(pixelBuffer, pts: pts) }
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) { _base.sendAudioBuffer(sampleBuffer) }
    func setAudioMuted(_ muted: Bool) { _base.setAudioMuted(muted) }
}
