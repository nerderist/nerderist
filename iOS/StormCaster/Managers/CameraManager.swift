import Foundation
import AVFoundation
import CoreImage
import UIKit
import Combine

// MARK: - Camera Manager
final class CameraManager: NSObject, ObservableObject {
    // MARK: - Published State
    @Published var isRunning = false
    @Published var currentSettings = CameraSettings()
    @Published var isFlashAvailable = false
    @Published var isTorchAvailable = false
    @Published var error: String?

    // MARK: - Capture Session
    let captureSession = AVCaptureSession()
    private var videoInput: AVCaptureDeviceInput?
    private var audioInput: AVCaptureDeviceInput?
    let videoOutput = AVCaptureVideoDataOutput()
    let audioOutput = AVCaptureAudioDataOutput()

    // MARK: - Processing
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let videoProcessingQueue = DispatchQueue(label: "live.stormcaster.videoProcessing", qos: .userInteractive)
    private let audioProcessingQueue = DispatchQueue(label: "live.stormcaster.audioProcessing", qos: .userInteractive)

    // MARK: - Delegates
    weak var sampleBufferDelegate: AVCaptureVideoDataOutputSampleBufferDelegate?
    weak var audioSampleBufferDelegate: AVCaptureAudioDataOutputSampleBufferDelegate?

    // MARK: - Current Device
    private(set) var currentDevice: AVCaptureDevice?

    // MARK: - Zoom gesture
    private var beginZoomFactor: CGFloat = 1.0

    // MARK: - Setup
    func setup(completion: @escaping (Bool) -> Void) {
        Task {
            let videoGranted = await AVCaptureDevice.requestAccess(for: .video)
            let audioGranted = await AVCaptureDevice.requestAccess(for: .audio)
            guard videoGranted && audioGranted else {
                await MainActor.run {
                    self.error = "Camera and microphone access required."
                    completion(false)
                }
                return
            }
            await MainActor.run {
                self.configureSession()
                completion(true)
            }
        }
    }

    private func configureSession() {
        captureSession.beginConfiguration()
        captureSession.sessionPreset = currentSettings.isUsingFrontCamera
            ? .hd1280x720
            : AppSettings().streamQuality.resolution.capturePreset

        // Video input
        let position: AVCaptureDevice.Position = currentSettings.isUsingFrontCamera ? .front : .back
        guard let videoDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else {
            captureSession.commitConfiguration()
            error = "No camera available"
            return
        }
        do {
            let input = try AVCaptureDeviceInput(device: videoDevice)
            if captureSession.canAddInput(input) {
                captureSession.addInput(input)
                videoInput = input
                currentDevice = videoDevice
            }
        } catch {
            captureSession.commitConfiguration()
            self.error = error.localizedDescription
            return
        }

        // Audio input
        if let audioDevice = AVCaptureDevice.default(for: .audio) {
            if let input = try? AVCaptureDeviceInput(device: audioDevice),
               captureSession.canAddInput(input) {
                captureSession.addInput(input)
                audioInput = input
            }
        }

        // Video output
        videoOutput.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        videoOutput.alwaysDiscardsLateVideoFrames = false
        if captureSession.canAddOutput(videoOutput) {
            captureSession.addOutput(videoOutput)
        }
        videoOutput.setSampleBufferDelegate(sampleBufferDelegate, queue: videoProcessingQueue)

        // Audio output
        if captureSession.canAddOutput(audioOutput) {
            captureSession.addOutput(audioOutput)
        }
        audioOutput.setSampleBufferDelegate(audioSampleBufferDelegate, queue: audioProcessingQueue)

        // Stabilization
        if let connection = videoOutput.connection(with: .video) {
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = currentSettings.stabilizationEnabled ? .auto : .off
            }
        }

        captureSession.commitConfiguration()
        isFlashAvailable = videoDevice.hasFlash
        isTorchAvailable = videoDevice.hasTorch

        // Apply initial settings
        applyDeviceSettings()
    }

    // MARK: - Start / Stop
    func startSession() {
        guard !captureSession.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            self.captureSession.startRunning()
            DispatchQueue.main.async { self.isRunning = true }
        }
    }

    func stopSession() {
        guard captureSession.isRunning else { return }
        DispatchQueue.global(qos: .background).async {
            self.captureSession.stopRunning()
            DispatchQueue.main.async { self.isRunning = false }
        }
    }

    // MARK: - Camera Switch
    func switchCamera() {
        currentSettings.isUsingFrontCamera.toggle()
        reconfigureVideoInput()
    }

    private func reconfigureVideoInput() {
        captureSession.beginConfiguration()
        if let old = videoInput {
            captureSession.removeInput(old)
        }
        let position: AVCaptureDevice.Position = currentSettings.isUsingFrontCamera ? .front : .back
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position),
              let input = try? AVCaptureDeviceInput(device: device),
              captureSession.canAddInput(input) else {
            captureSession.commitConfiguration()
            return
        }
        captureSession.addInput(input)
        videoInput = input
        currentDevice = device

        if let connection = videoOutput.connection(with: .video) {
            if connection.isVideoStabilizationSupported {
                connection.preferredVideoStabilizationMode = currentSettings.stabilizationEnabled ? .auto : .off
            }
            connection.isVideoMirrored = currentSettings.isUsingFrontCamera
        }

        captureSession.commitConfiguration()
        isFlashAvailable = device.hasFlash
        isTorchAvailable = device.hasTorch
        applyDeviceSettings()
    }

    // MARK: - Apply Settings
    func applyDeviceSettings() {
        guard let device = currentDevice else { return }
        device.safeSet { dev in
            // Zoom
            let clampedZoom = currentSettings.zoomFactor.clamped(to: dev.minAvailableVideoZoomFactor...dev.maxAvailableVideoZoomFactor)
            dev.videoZoomFactor = clampedZoom

            // Exposure
            switch currentSettings.exposureMode {
            case .continuousAutoExposure, .autoExpose:
                if dev.isExposureModeSupported(.continuousAutoExposure) {
                    dev.exposureMode = .continuousAutoExposure
                }
            case .custom:
                if dev.isExposureModeSupported(.custom) {
                    let iso = currentSettings.iso == 0
                        ? AVCaptureDevice.currentISO
                        : currentSettings.iso.clamped(to: dev.activeFormat.minISO...dev.activeFormat.maxISO)
                    dev.setExposureModeCustom(
                        duration: currentSettings.shutterSpeed == .invalid
                            ? AVCaptureDevice.currentExposureDuration
                            : currentSettings.shutterSpeed,
                        iso: iso
                    )
                }
            default:
                break
            }
            if dev.isExposurePointOfInterestSupported {
                dev.exposurePointOfInterest = currentSettings.focusPointOfInterest
            }
            dev.setExposureTargetBias(currentSettings.exposureBias)

            // White Balance
            if currentSettings.whiteBalanceMode == .auto {
                if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    dev.whiteBalanceMode = .continuousAutoWhiteBalance
                }
            } else {
                if dev.isWhiteBalanceModeSupported(.locked) {
                    let gains = dev.deviceWhiteBalanceGains(for:
                        AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                            temperature: currentSettings.colorTemperature,
                            tint: currentSettings.tint
                        )
                    )
                    let clampedGains = clampWhiteBalanceGains(gains, for: dev)
                    dev.setWhiteBalanceModeLocked(with: clampedGains)
                }
            }

            // Focus
            if dev.isFocusModeSupported(currentSettings.focusMode.avFocusMode) {
                dev.focusMode = currentSettings.focusMode.avFocusMode
            }
            if currentSettings.focusMode == .manual && dev.isLockingFocusWithCustomLensPositionSupported {
                dev.setFocusModeLocked(lensPosition: currentSettings.lensPosition)
            }
            if dev.isFocusPointOfInterestSupported {
                dev.focusPointOfInterest = currentSettings.focusPointOfInterest
            }

            // Torch
            if dev.hasTorch {
                if currentSettings.torchEnabled {
                    try? dev.setTorchModeOn(level: currentSettings.torchLevel)
                } else {
                    dev.torchMode = .off
                }
            }

            // HDR
            if dev.activeFormat.isVideoHDRSupported {
                dev.automaticallyAdjustsVideoHDREnabled = !currentSettings.hdrEnabled
                dev.isVideoHDREnabled = currentSettings.hdrEnabled
            }
        }

        currentSettings.minZoomFactor = device.minAvailableVideoZoomFactor
        currentSettings.maxZoomFactor = min(device.maxAvailableVideoZoomFactor, Constants.Camera.maxZoom)
    }

    private func clampWhiteBalanceGains(_ gains: AVCaptureDevice.WhiteBalanceGains, for device: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
        let maxGain = device.maxWhiteBalanceGain
        return AVCaptureDevice.WhiteBalanceGains(
            redGain: gains.redGain.clamped(to: 1.0...maxGain),
            greenGain: gains.greenGain.clamped(to: 1.0...maxGain),
            blueGain: gains.blueGain.clamped(to: 1.0...maxGain)
        )
    }

    // MARK: - Zoom Gesture Handling
    func beginZoom() { beginZoomFactor = currentSettings.zoomFactor }

    func updateZoom(scale: CGFloat) {
        let newZoom = (beginZoomFactor * scale).clamped(
            to: currentSettings.minZoomFactor...currentSettings.maxZoomFactor
        )
        currentSettings.zoomFactor = newZoom
        currentDevice?.safeSet { dev in
            dev.videoZoomFactor = newZoom
        }
    }

    // MARK: - Focus Tap
    func focus(at point: CGPoint, in viewSize: CGSize) {
        guard let device = currentDevice else { return }
        let focusPoint = CGPoint(
            x: point.y / viewSize.height,
            y: 1.0 - point.x / viewSize.width
        )
        currentSettings.focusPointOfInterest = focusPoint
        device.safeSet { dev in
            if dev.isFocusPointOfInterestSupported && dev.isFocusModeSupported(.autoFocus) {
                dev.focusPointOfInterest = focusPoint
                dev.focusMode = .autoFocus
            }
            if dev.isExposurePointOfInterestSupported && dev.isExposureModeSupported(.autoExpose) {
                dev.exposurePointOfInterest = focusPoint
                dev.exposureMode = .autoExpose
            }
        }
    }

    // MARK: - Frame Rate
    func setFrameRate(_ fps: FrameRate) {
        guard let device = currentDevice else { return }
        let duration = CMTime(value: 1, timescale: CMTimeScale(fps.rawValue))
        device.safeSet { dev in
            for range in dev.activeFormat.videoSupportedFrameRateRanges {
                if range.minFrameRate <= Double(fps.rawValue) && Double(fps.rawValue) <= range.maxFrameRate {
                    dev.activeVideoMinFrameDuration = duration
                    dev.activeVideoMaxFrameDuration = duration
                    break
                }
            }
        }
    }

    // MARK: - Resolution Change
    func setResolution(_ resolution: VideoResolution) {
        captureSession.beginConfiguration()
        captureSession.sessionPreset = resolution.capturePreset
        captureSession.commitConfiguration()
    }

    // MARK: - Post-Processing Filter
    func applyFilters(to pixelBuffer: CVPixelBuffer) -> CVPixelBuffer {
        var ciImage = CIImage(cvPixelBuffer: pixelBuffer)

        // Sharpness (unsharp mask)
        if abs(currentSettings.sharpness) > 0.01 {
            let sharpness = Double(currentSettings.sharpness) * 2.5
            if let filter = CIFilter(name: "CISharpenLuminance") {
                filter.setValue(ciImage, forKey: kCIInputImageKey)
                filter.setValue(sharpness, forKey: kCIInputSharpnessKey)
                if let output = filter.outputImage { ciImage = output }
            }
        }

        // Noise Reduction
        if currentSettings.noiseReduction > 0.01 {
            if let filter = CIFilter(name: "CINoiseReduction") {
                filter.setValue(ciImage, forKey: kCIInputImageKey)
                filter.setValue(Double(currentSettings.noiseReduction) * 0.05, forKey: "inputNoiseLevel")
                filter.setValue(Double(currentSettings.noiseReduction) * 0.4, forKey: "inputSharpness")
                if let output = filter.outputImage { ciImage = output }
            }
        }

        // Color controls (saturation, brightness, contrast)
        if abs(currentSettings.saturation - 1.0) > 0.01
            || abs(currentSettings.brightness) > 0.01
            || abs(currentSettings.contrast - 1.0) > 0.01 {
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(ciImage, forKey: kCIInputImageKey)
                filter.setValue(Double(currentSettings.saturation), forKey: kCIInputSaturationKey)
                filter.setValue(Double(currentSettings.brightness), forKey: kCIInputBrightnessKey)
                filter.setValue(Double(currentSettings.contrast), forKey: kCIInputContrastKey)
                if let output = filter.outputImage { ciImage = output }
            }
        }

        // Film Grain
        if currentSettings.grain > 0.01 {
            if let filter = CIFilter(name: "CIRandomGenerator"),
               let noiseImage = filter.outputImage,
               let blendFilter = CIFilter(name: "CIScreenBlendMode") {
                let grain = ciImage.extent
                let croppedNoise = noiseImage.cropped(to: grain)
                    .applyingFilter("CIColorMatrix", parameters: [
                        "inputRVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(currentSettings.grain) * 0.15),
                        "inputGVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(currentSettings.grain) * 0.15),
                        "inputBVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat(currentSettings.grain) * 0.15)
                    ])
                blendFilter.setValue(ciImage, forKey: kCIInputBackgroundImageKey)
                blendFilter.setValue(croppedNoise, forKey: kCIInputImageKey)
                if let output = blendFilter.outputImage { ciImage = output }
            }
        }

        // Render back to pixel buffer
        var outputBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            CVPixelBufferGetWidth(pixelBuffer),
            CVPixelBufferGetHeight(pixelBuffer),
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &outputBuffer
        )
        if let output = outputBuffer {
            ciContext.render(ciImage, to: output)
            return output
        }
        return pixelBuffer
    }
}
