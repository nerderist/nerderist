import Foundation
import AVFoundation
import SwiftUI
import Combine

// MARK: - Stream ViewModel
// Orchestrates all streaming, recording, and monitoring components.
@MainActor
final class StreamViewModel: NSObject, ObservableObject {
    // MARK: - Published State
    @Published var isStreaming: Bool = false
    @Published var destinationStates: [UUID: StreamConnectionState] = [:]
    @Published var bandwidth: BandwidthInfo = .unknown
    @Published var overlayState: LiveOverlayState = LiveOverlayState()
    @Published var recordingState: RecordingState = .idle
    @Published var isMuted: Bool = false
    @Published var mutedReason: String = ""
    @Published var streamDuration: TimeInterval = 0
    @Published var anyLive: Bool = false
    @Published var activeDestinationCount: Int = 0
    @Published var recentFlags: [ContentFlag] = []

    // MARK: - Sub-managers
    let streamManager = StreamManager()
    let recordingManager = RecordingManager()
    let locationManager = LocationManager()
    let bandwidthMonitor = BandwidthMonitor()
    let contentModerationManager = ContentModerationManager()
    let overlayManager = OverlayManager()

    private var settings: AppSettings = AppSettings()
    private var durationTimer: Timer?
    private var overlayUpdateTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Init
    override init() {
        super.init()
        setup()
    }

    private func setup() {
        settings = UserDefaults.stormCaster.loadSettings()

        streamManager.settings = settings
        streamManager.overlayManager = overlayManager
        streamManager.bandwidthMonitor = bandwidthMonitor
        recordingManager.overlayManager = overlayManager
        recordingManager.recordBothVersions = settings.recordBothVersions

        overlayManager.appSettings = settings
        overlayManager.overlayState.username = settings.username

        contentModerationManager.isMusicMuteEnabled = settings.musicMuteEnabled
        contentModerationManager.isProfanityFilterEnabled = settings.profanityFilterEnabled
        contentModerationManager.isNudityFilterEnabled = settings.nudityFilterEnabled
        contentModerationManager.isViolenceFilterEnabled = settings.violenceFilterEnabled
        contentModerationManager.onMuteChanged = { [weak self] muted, reason in
            Task { @MainActor in
                self?.isMuted = muted
                self?.mutedReason = reason
                self?.streamManager.audioMuted = muted
                self?.overlayState.isMuted = muted
            }
        }
        contentModerationManager.onFlagDetected = { [weak self] flag in
            Task { @MainActor in
                self?.recentFlags.append(flag)
                if self?.recentFlags.count ?? 0 > 20 { self?.recentFlags.removeFirst() }
            }
        }

        bindStreamManager()
        bindBandwidthMonitor()
        bindLocationManager()
        bindRecordingManager()

        locationManager.requestPermissions()
        bandwidthMonitor.startMonitoring()
        contentModerationManager.setup()

        startOverlayUpdateTimer()
    }

    // MARK: - Bindings
    private func bindStreamManager() {
        streamManager.$anyLive
            .receive(on: DispatchQueue.main)
            .assign(to: \.anyLive, on: self)
            .store(in: &cancellables)

        streamManager.$activeDestinationCount
            .receive(on: DispatchQueue.main)
            .assign(to: \.activeDestinationCount, on: self)
            .store(in: &cancellables)

        streamManager.$destinationStates
            .receive(on: DispatchQueue.main)
            .assign(to: \.destinationStates, on: self)
            .store(in: &cancellables)
    }

    private func bindBandwidthMonitor() {
        bandwidthMonitor.$bandwidth
            .receive(on: DispatchQueue.main)
            .sink { [weak self] bw in
                self?.bandwidth = bw
                self?.overlayState.bandwidth = bw
            }
            .store(in: &cancellables)
    }

    private func bindLocationManager() {
        locationManager.$locationInfo
            .receive(on: DispatchQueue.main)
            .sink { [weak self] info in
                self?.overlayState.location = info
            }
            .store(in: &cancellables)

        locationManager.$compass
            .receive(on: DispatchQueue.main)
            .sink { [weak self] compass in
                self?.overlayState.compass = compass
            }
            .store(in: &cancellables)
    }

    private func bindRecordingManager() {
        recordingManager.$state
            .receive(on: DispatchQueue.main)
            .assign(to: \.recordingState, on: self)
            .store(in: &cancellables)
    }

    // MARK: - Overlay Update Timer
    private func startOverlayUpdateTimer() {
        overlayUpdateTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.overlayState.time = OverlayTimeInfo.current
                self?.overlayManager.overlayState = self?.overlayState ?? LiveOverlayState()
            }
        }
    }

    // MARK: - Start Streaming
    func startStreaming(cameraViewModel: CameraViewModel) {
        guard !isStreaming else { return }
        isStreaming = true
        streamDuration = 0
        overlayState.isRecording = true

        // Hook up camera sample buffer delegate
        cameraViewModel.cameraManager.sampleBufferDelegate = self
        cameraViewModel.cameraManager.audioSampleBufferDelegate = self

        let enabledDestinations = settings.destinations.filter { $0.isEnabled }
        Task {
            await streamManager.startStreaming(to: enabledDestinations)
        }

        if settings.recordingEnabled && recordingManager.hasEnoughStorage {
            recordingManager.startRecording()
        }

        startDurationTimer()
    }

    // MARK: - Stop Streaming
    func stopStreaming() {
        guard isStreaming else { return }
        isStreaming = false
        streamDuration = 0
        overlayState.isRecording = false

        streamManager.stopAll()
        stopDurationTimer()

        if recordingState.isActive {
            recordingManager.stopRecording()
        }
    }

    // MARK: - Duration Timer
    private func startDurationTimer() {
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.streamDuration += 1
                self?.overlayState.streamDuration = self?.streamDuration ?? 0
            }
        }
    }

    private func stopDurationTimer() {
        durationTimer?.invalidate()
        durationTimer = nil
    }

    // MARK: - Settings Reload
    func reloadSettings() {
        settings = UserDefaults.stormCaster.loadSettings()
        streamManager.settings = settings
        overlayManager.appSettings = settings
        overlayState.username = settings.username
        recordingManager.recordBothVersions = settings.recordBothVersions
    }

    func updateUsername(_ username: String) {
        settings.username = InputSanitizer.sanitizeUsername(username)
        overlayState.username = settings.username
        UserDefaults.stormCaster.storeSettings(settings)
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate
extension StreamViewModel: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput,
                                   didOutput sampleBuffer: CMSampleBuffer,
                                   from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)

        // Apply camera post-processing (filters)
        // Note: cameraManager reference would be needed here; typically passed via initialization
        // or the camera manager's delegate calls this

        // Send to stream
        streamManager.sendVideoFrame(pixelBuffer, pts: pts)

        // Record
        recordingManager.appendVideoFrame(pixelBuffer, at: pts)

        // Content moderation (video)
        if contentModerationManager.isNudityFilterEnabled || contentModerationManager.isViolenceFilterEnabled {
            contentModerationManager.processVideoFrame(pixelBuffer)
        }
    }
}

// MARK: - AVCaptureAudioDataOutputSampleBufferDelegate
extension StreamViewModel: AVCaptureAudioDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput,
                                   didOutput sampleBuffer: CMSampleBuffer,
                                   from connection: AVCaptureConnection) {
        // Content moderation (audio)
        contentModerationManager.processAudioBuffer(sampleBuffer)

        // Send to stream (moderation manager may mute)
        streamManager.sendAudioBuffer(sampleBuffer)

        // Record audio (always — moderation only affects stream)
        recordingManager.appendAudioBuffer(sampleBuffer)
    }
}
