import Foundation
import AVFoundation

// MARK: - YouTube Live Streamer
// YouTube Live uses RTMP under the hood.
// Optionally create/manage broadcasts via YouTube Data API v3.
final class YouTubeStreamer: NSObject, StreamerProtocol {
    var onStateChanged: ((StreamConnectionState) -> Void)?
    var onBytesSent: ((Int64) -> Void)?

    private let rtmpStreamer = RTMPStreamer()
    private var destination: StreamDestination?
    private var apiSession: URLSession?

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

        // If API key + channel ID provided, create/start broadcast automatically
        if !destination.youtubeAPIKey.isEmpty && !destination.youtubeChannelID.isEmpty {
            if let streamKey = await fetchOrCreateYouTubeBroadcast(destination: destination) {
                var updatedDest = destination
                updatedDest.streamKey = streamKey
                await rtmpStreamer.connect(to: updatedDest, quality: quality)
                return
            }
        }

        // Fall back to manual stream key
        await rtmpStreamer.connect(to: destination, quality: quality)
    }

    // MARK: - YouTube Data API v3
    private func fetchOrCreateYouTubeBroadcast(destination: StreamDestination) async -> String? {
        guard let apiKey = destination.youtubeAPIKey.isEmpty ? nil : destination.youtubeAPIKey else { return nil }

        // 1. List existing live broadcasts
        let listURL = URL(string: "https://www.googleapis.com/youtube/v3/liveBroadcasts?part=snippet,contentDetails,status&broadcastStatus=active&broadcastType=all&key=\(apiKey)")!

        do {
            var req = URLRequest(url: listURL)
            req.addValue("Bearer \(KeychainManager.shared.retrieve(key: "youtube_access_token") ?? "")", forHTTPHeaderField: "Authorization")
            let (data, _) = try await apiSession!.data(for: req)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = json["items"] as? [[String: Any]],
               let first = items.first,
               let contentDetails = first["contentDetails"] as? [String: Any],
               let boundStreamID = contentDetails["boundStreamId"] as? String {
                return await fetchStreamKey(streamID: boundStreamID, apiKey: apiKey)
            }
        } catch {
            print("YouTube API error: \(error)")
        }
        return nil
    }

    private func fetchStreamKey(streamID: String, apiKey: String) async -> String? {
        let url = URL(string: "https://www.googleapis.com/youtube/v3/liveStreams?part=cdn&id=\(streamID)&key=\(apiKey)")!
        do {
            var req = URLRequest(url: url)
            req.addValue("Bearer \(KeychainManager.shared.retrieve(key: "youtube_access_token") ?? "")", forHTTPHeaderField: "Authorization")
            let (data, _) = try await apiSession!.data(for: req)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let items = json["items"] as? [[String: Any]],
               let cdn = items.first?["cdn"] as? [String: Any],
               let ingestion = cdn["ingestionInfo"] as? [String: Any],
               let streamName = ingestion["streamName"] as? String {
                return streamName
            }
        } catch {
            print("YouTube stream key fetch error: \(error)")
        }
        return nil
    }

    // MARK: - Forwarding
    func disconnect() { rtmpStreamer.disconnect() }
    func sendVideoFrame(_ pixelBuffer: CVPixelBuffer, pts: CMTime) { rtmpStreamer.sendVideoFrame(pixelBuffer, pts: pts) }
    func sendAudioBuffer(_ sampleBuffer: CMSampleBuffer) { rtmpStreamer.sendAudioBuffer(sampleBuffer) }
    func setAudioMuted(_ muted: Bool) { rtmpStreamer.setAudioMuted(muted) }
}
