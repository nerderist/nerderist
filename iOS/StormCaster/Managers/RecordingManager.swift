import Foundation
import AVFoundation
import UIKit

// MARK: - Recording Manager
final class RecordingManager: ObservableObject {
    @Published var state: RecordingState = .idle
    @Published var currentSession: RecordingSession?
    @Published var sessions: [RecordingSession] = []

    private let config = RecordingConfiguration()

    // Raw recording (no overlay)
    private var rawWriter: AVAssetWriter?
    private var rawVideoInput: AVAssetWriterInput?
    private var rawAudioInput: AVAssetWriterInput?

    // Watermarked recording
    private var wmWriter: AVAssetWriter?
    private var wmVideoInput: AVAssetWriterInput?
    private var wmAudioInput: AVAssetWriterInput?

    // Pixel buffer adaptor
    private var rawAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var wmAdaptor: AVAssetWriterInputPixelBufferAdaptor?

    private var startPTS: CMTime = .invalid
    private var recordingStartDate = Date()
    private var durationTimer: Timer?
    private var elapsedSeconds: Double = 0

    var overlayManager: OverlayManager?
    var recordBothVersions: Bool = true

    // MARK: - Start Recording
    func startRecording() {
        guard !state.isActive else { return }
        state = .preparing

        let rawURL = config.generateFilename(suffix: "RAW")
        let wmURL  = config.generateFilename(suffix: "WM")

        do {
            // Raw writer
            rawWriter = try AVAssetWriter(outputURL: rawURL, fileType: config.fileType)
            setupVideoInput(for: rawWriter!, adaptor: &rawAdaptor, input: &rawVideoInput)
            setupAudioInput(for: rawWriter!, input: &rawAudioInput)
            rawWriter?.startWriting()

            // Watermarked writer
            if recordBothVersions {
                wmWriter = try AVAssetWriter(outputURL: wmURL, fileType: config.fileType)
                setupVideoInput(for: wmWriter!, adaptor: &wmAdaptor, input: &wmVideoInput)
                setupAudioInput(for: wmWriter!, input: &wmAudioInput)
                wmWriter?.startWriting()
            }

            startPTS = .invalid
            recordingStartDate = Date()

            var session = RecordingSession(startTime: recordingStartDate)
            session.rawURL = rawURL
            session.watermarkedURL = recordBothVersions ? wmURL : nil
            session.resolution = .hd1080
            currentSession = session

            state = .recording
            startDurationTimer()

        } catch {
            state = .failed(error: error)
        }
    }

    private func setupVideoInput(for writer: AVAssetWriter,
                                  adaptor: inout AVAssetWriterInputPixelBufferAdaptor?,
                                  input: inout AVAssetWriterInput?) {
        let res = VideoResolution.hd1080
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: res.dimensions.width,
            AVVideoHeightKey: res.dimensions.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: config.videoBitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 30,
                AVVideoAllowFrameReorderingKey: false
            ]
        ]
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        videoInput.expectsMediaDataInRealTime = true

        let sourceAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: res.dimensions.width,
            kCVPixelBufferHeightKey as String: res.dimensions.height
        ]
        let pixelAdaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: videoInput,
            sourcePixelBufferAttributes: sourceAttributes
        )

        if writer.canAdd(videoInput) {
            writer.add(videoInput)
        }
        input = videoInput
        adaptor = pixelAdaptor
    }

    private func setupAudioInput(for writer: AVAssetWriter, input: inout AVAssetWriterInput?) {
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: config.audioSampleRate,
            AVNumberOfChannelsKey: config.audioChannels,
            AVEncoderBitRateKey: config.audioBitrate
        ]
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
        audioInput.expectsMediaDataInRealTime = true
        if writer.canAdd(audioInput) {
            writer.add(audioInput)
        }
        input = audioInput
    }

    // MARK: - Append Frames
    func appendVideoFrame(_ pixelBuffer: CVPixelBuffer, at pts: CMTime) {
        guard state.isActive else { return }

        if startPTS == .invalid {
            startPTS = pts
            rawWriter?.startSession(atSourceTime: pts)
            wmWriter?.startSession(atSourceTime: pts)
        }

        // Raw
        if rawVideoInput?.isReadyForMoreMediaData == true {
            rawAdaptor?.append(pixelBuffer, withPresentationTime: pts)
        }

        // Watermarked - composite overlays
        if recordBothVersions, wmVideoInput?.isReadyForMoreMediaData == true {
            let wm = overlayManager?.composite(onto: pixelBuffer, overlayConfig: .all) ?? pixelBuffer
            wmAdaptor?.append(wm, withPresentationTime: pts)
        }
    }

    func appendAudioBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard state.isActive else { return }
        if rawAudioInput?.isReadyForMoreMediaData == true {
            rawAudioInput?.append(sampleBuffer)
        }
        if recordBothVersions, wmAudioInput?.isReadyForMoreMediaData == true {
            wmAudioInput?.append(sampleBuffer)
        }
    }

    // MARK: - Stop Recording
    func stopRecording(completion: ((RecordingSession?) -> Void)? = nil) {
        guard state.isActive else {
            completion?(nil)
            return
        }
        state = .finalizing
        stopDurationTimer()

        let group = DispatchGroup()
        group.enter()
        rawVideoInput?.markAsFinished()
        rawAudioInput?.markAsFinished()
        rawWriter?.finishWriting {
            group.leave()
        }

        if recordBothVersions {
            group.enter()
            wmVideoInput?.markAsFinished()
            wmAudioInput?.markAsFinished()
            wmWriter?.finishWriting {
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            guard let self = self else { return }
            var session = self.currentSession ?? RecordingSession(startTime: self.recordingStartDate)
            session.endTime = Date()
            session.durationSeconds = self.elapsedSeconds

            if let rawURL = session.rawURL {
                session.fileSizeBytes = (try? FileManager.default.attributesOfItem(
                    atPath: rawURL.path)[.size] as? Int64) ?? 0
            }

            self.sessions.insert(session, at: 0)
            self.currentSession = nil
            self.state = .completed(session: session)

            // Generate thumbnail
            if let rawURL = session.rawURL {
                self.generateThumbnail(from: rawURL) { thumbnailURL in
                    if let idx = self.sessions.firstIndex(where: { $0.id == session.id }) {
                        self.sessions[idx].thumbnailURL = thumbnailURL
                    }
                }
            }
            completion?(session)
        }
    }

    // MARK: - Thumbnail
    private func generateThumbnail(from url: URL, completion: @escaping (URL?) -> Void) {
        Task.detached {
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 320, height: 180)
            do {
                let cgImage = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600)).image
                let uiImage = UIImage(cgImage: cgImage)
                let thumbURL = url.deletingLastPathComponent()
                    .appendingPathComponent(url.deletingPathExtension().lastPathComponent + "_thumb.jpg")
                if let data = uiImage.jpegData(compressionQuality: 0.7) {
                    try? data.write(to: thumbURL)
                    await MainActor.run { completion(thumbURL) }
                } else {
                    await MainActor.run { completion(nil) }
                }
            } catch {
                await MainActor.run { completion(nil) }
            }
        }
    }

    // MARK: - Duration Timer
    private func startDurationTimer() {
        elapsedSeconds = 0
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.elapsedSeconds += 1
        }
    }

    private func stopDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
    }

    // MARK: - Delete Recording
    func deleteRecording(_ session: RecordingSession) {
        if let url = session.rawURL { try? FileManager.default.removeItem(at: url) }
        if let url = session.watermarkedURL { try? FileManager.default.removeItem(at: url) }
        if let url = session.thumbnailURL { try? FileManager.default.removeItem(at: url) }
        sessions.removeAll { $0.id == session.id }
    }

    // MARK: - Storage Check
    var availableStorageGB: Double {
        guard let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let freeSize = attrs[.systemFreeSize] as? NSNumber else { return 0 }
        return freeSize.doubleValue / 1_000_000_000.0
    }

    var hasEnoughStorage: Bool {
        availableStorageGB >= Constants.Recording.minimumFreeSpaceGB
    }
}
