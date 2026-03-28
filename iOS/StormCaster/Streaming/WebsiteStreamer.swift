import Foundation
import AVFoundation

// MARK: - Website Streamer
// Streams to StormCaster's own media server and registers the user's stream
// with the backend API so it appears on the live map and stream listing.
final class WebsiteStreamer: NSObject, StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)?
    var onBytesSent: ((Int64) -> Void)?

    private let rtmpStreamer = RTMPStreamer()
    private var destination: StreamDestination?
    private var streamID: String?
    private var apiSession: URLSession?
    private var heartbeatTimer: Timer?

    init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        apiSession = URLSession(configuration: config, delegate: NetworkSecurityDelegate.shared, delegateQueue: nil)
    }

    // MARK: - Connect
    func connect(to destination: StreamDestination, quality: StreamQualitySettings) async {
        self.destination = destination
        rtmpStreamer.onStateChanged = { [weak self] state in
            self?.onStateChanged?(state)
            if case .live = state {
                self?.registerStreamOnline()
            } else if case .stopped = state {
                self?.unregisterStream()
            }
        }
        rtmpStreamer.onBytesSent = onBytesSent

        await rtmpStreamer.connect(to: destination, quality: quality)
    }

    // MARK: - Backend Registration
    private func registerStreamOnline() {
        guard let authToken = KeychainManager.shared.retrieveAuthToken() else { return }

        Task {
            guard let url = URL(string: "\(Constants.App.websiteAPIBaseURL)/streams/register") else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")

            let body: [String: Any] = [
                "streamKey": destination?.streamKey ?? "",
                "quality": destination.map { "\($0.overlayConfig.showCountyState)" } ?? ""
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: body)

            if let (data, _) = try? await apiSession!.data(for: req),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let id = json["streamId"] as? String {
                streamID = id
                startHeartbeat(token: authToken, streamID: id)
            }
        }
    }

    private func unregisterStream() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        guard let id = streamID,
              let authToken = KeychainManager.shared.retrieveAuthToken(),
              let url = URL(string: "\(Constants.App.websiteAPIBaseURL)/streams/\(id)/end") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "DELETE"
        req.setValue("Bearer \(authToken)", forHTTPHeaderField: "Authorization")
        URLSession.shared.dataTask(with: req).resume()
        streamID = nil
    }

    // MARK: - Heartbeat (keeps stream listed as live)
    private func startHeartbeat(token: String, streamID: String) {
        heartbeatTimer?.invalidate()
        heartbeatTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.sendHeartbeat(token: token, streamID: streamID)
        }
    }

    private func sendHeartbeat(token: String, streamID: String) {
        guard let url = URL(string: "\(Constants.App.websiteAPIBaseURL)/streams/\(streamID)/heartbeat") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        apiSession?.dataTask(with: req).resume()
    }

    // MARK: - Forwarding
    func disconnect() {
        unregisterStream()
        rtmpStreamer.disconnect()
    }
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) { rtmpStreamer.sendVideoFrame(pixelBuffer, pts: pts) }
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) { rtmpStreamer.sendAudioBuffer(sampleBuffer) }
    func setAudioMuted(_ muted: Bool) { rtmpStreamer.setAudioMuted(muted) }
}
