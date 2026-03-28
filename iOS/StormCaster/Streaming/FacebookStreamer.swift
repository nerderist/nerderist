import Foundation
import AVFoundation

// MARK: - Facebook Live Streamer
// Facebook Live uses RTMPS (RTMP over TLS on port 443).
final class FacebookStreamer: NSObject, StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)?
    var onBytesSent: ((Int64) -> Void)?

    private let rtmpStreamer = RTMPStreamer()
    private var destination: StreamDestination?
    private var apiSession: URLSession?
    private let graphAPIBase = "https://graph.facebook.com/v18.0"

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

        // If access token + page ID provided, create live video via Graph API
        if !destination.facebookAccessToken.isEmpty && !destination.facebookPageID.isEmpty {
            if let streamKey = await createFacebookLiveVideo(destination: destination) {
                var updatedDest = destination
                updatedDest.streamKey = streamKey
                await rtmpStreamer.connect(to: updatedDest, quality: quality)
                return
            }
        }

        await rtmpStreamer.connect(to: destination, quality: quality)
    }

    // MARK: - Facebook Graph API
    private func createFacebookLiveVideo(destination: StreamDestination) async -> String? {
        guard let url = URL(string: "\(graphAPIBase)/\(destination.facebookPageID)/live_videos") else { return nil }

        let body: [String: Any] = [
            "status": "LIVE_NOW",
            "title": "StormCaster Live",
            "description": "Live broadcast via StormCaster",
            "access_token": destination.facebookAccessToken
        ]

        do {
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, _) = try await apiSession!.data(for: req)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let streamURL = json["stream_url"] as? String {
                // Extract stream key from URL
                return URL(string: streamURL)?.lastPathComponent ?? ""
            }
        } catch {
            print("Facebook Live API error: \(error)")
        }
        return nil
    }

    // MARK: - Forwarding
    func disconnect() { rtmpStreamer.disconnect() }
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) { rtmpStreamer.sendVideoFrame(pixelBuffer, pts: pts) }
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) { rtmpStreamer.sendAudioBuffer(sampleBuffer) }
    func setAudioMuted(_ muted: Bool) { rtmpStreamer.setAudioMuted(muted) }
}
