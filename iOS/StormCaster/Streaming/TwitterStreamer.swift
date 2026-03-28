import Foundation
import AVFoundation

// MARK: - X (Twitter) Live Streamer
// Twitter/X uses Periscope ingest (rtmp://ingest.pscp.tv:80/x/<streamKey>)
// Twitter API v2 can be used to create broadcast and get stream key.
final class TwitterStreamer: NSObject, StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)?
    var onBytesSent: ((Int64) -> Void)?

    private let rtmpStreamer = RTMPStreamer()
    private var destination: StreamDestination?
    private var apiSession: URLSession?
    private let broadcastBase = "https://proxsee.pscp.tv/api/v2"

    init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        apiSession = URLSession(configuration: config, delegate: NetworkSecurityDelegate.shared, delegateQueue: nil)
    }

    // MARK: - Connect
    func connect(to destination: StreamDestination, quality: StreamQualitySettings) async {
        self.destination = destination
        rtmpStreamer.onStateChanged = onStateChanged
        rtmpStreamer.onBytesSent = onBytesSent

        if !destination.twitterBearerToken.isEmpty {
            if let streamKey = await createTwitterBroadcast(destination: destination) {
                var updatedDest = destination
                updatedDest.streamKey = streamKey
                await rtmpStreamer.connect(to: updatedDest, quality: quality)
                return
            }
        }

        await rtmpStreamer.connect(to: destination, quality: quality)
    }

    // MARK: - Twitter Broadcast API
    private func createTwitterBroadcast(destination: StreamDestination) async -> String? {
        guard let url = URL(string: "\(broadcastBase)/authorizePublishBroadcast") else { return nil }

        let body: [String: Any] = [
            "cookie": destination.twitterBearerToken,
            "broadcast_data": [
                "title": "StormCaster Live",
                "is_360": false,
                "should_not_tweet": false
            ]
        ]

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, _) = try await apiSession!.data(for: req)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let broadcast = json["broadcast"] as? [String: Any],
               let streamKey = broadcast["stream_name"] as? String {
                return streamKey
            }
        } catch {
            print("Twitter broadcast error: \(error)")
        }
        return nil
    }

    // MARK: - Forwarding
    func disconnect() { rtmpStreamer.disconnect() }
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) { rtmpStreamer.sendVideoFrame(pixelBuffer, pts: pts) }
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) { rtmpStreamer.sendAudioBuffer(sampleBuffer) }
    func setAudioMuted(_ muted: Bool) { rtmpStreamer.setAudioMuted(muted) }
}
