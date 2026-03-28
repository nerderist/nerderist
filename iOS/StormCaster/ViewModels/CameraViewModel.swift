import Foundation
import AVFoundation
import SwiftUI
import Combine

// MARK: - Camera ViewModel
@MainActor
final class CameraViewModel: ObservableObject {
    @Published var zoomFactor: CGFloat = 1.0
    @Published var exposureBias: Float = 0.0
    @Published var iso: Float = 0
    @Published var whiteBalanceMode: WhiteBalanceMode = .auto
    @Published var colorTemperature: Float = 5500
    @Published var tint: Float = 0.0
    @Published var focusMode: FocusMode = .continuous
    @Published var lensPosition: Float = 0.5
    @Published var sharpness: Float = 0.0
    @Published var noiseReduction: Float = 0.5
    @Published var grain: Float = 0.0
    @Published var saturation: Float = 1.0
    @Published var contrast: Float = 1.0
    @Published var brightness: Float = 0.0
    @Published var stabilizationEnabled: Bool = true
    @Published var hdrEnabled: Bool = false
    @Published var torchEnabled: Bool = false
    @Published var torchLevel: Float = 1.0
    @Published var isUsingFrontCamera: Bool = false
    @Published var resolution: VideoResolution = .hd1080
    @Published var frameRate: FrameRate = .fps30
    @Published var minZoom: CGFloat = 1.0
    @Published var maxZoom: CGFloat = 10.0
    @Published var isFlashAvailable: Bool = false
    @Published var isTorchAvailable: Bool = false

    // Shutter speed as a human-readable string
    @Published var shutterSpeedLabel: String = "Auto"
    private var shutterSpeed: CMTime = .invalid

    let cameraManager = CameraManager()
    private var cancellables = Set<AnyCancellable>()

    init() {
        bindCameraManager()
    }

    private func bindCameraManager() {
        cameraManager.$currentSettings
            .receive(on: DispatchQueue.main)
            .sink { [weak self] settings in
                guard let self = self else { return }
                self.zoomFactor = settings.zoomFactor
                self.exposureBias = settings.exposureBias
                self.whiteBalanceMode = settings.whiteBalanceMode
                self.colorTemperature = settings.colorTemperature
                self.tint = settings.tint
                self.focusMode = settings.focusMode
                self.lensPosition = settings.lensPosition
                self.sharpness = settings.sharpness
                self.noiseReduction = settings.noiseReduction
                self.grain = settings.grain
                self.saturation = settings.saturation
                self.contrast = settings.contrast
                self.brightness = settings.brightness
                self.stabilizationEnabled = settings.stabilizationEnabled
                self.hdrEnabled = settings.hdrEnabled
                self.torchEnabled = settings.torchEnabled
                self.torchLevel = settings.torchLevel
                self.isUsingFrontCamera = settings.isUsingFrontCamera
                self.minZoom = settings.minZoomFactor
                self.maxZoom = settings.maxZoomFactor
            }
            .store(in: &cancellables)

        cameraManager.$isFlashAvailable
            .receive(on: DispatchQueue.main)
            .assign(to: \.isFlashAvailable, on: self)
            .store(in: &cancellables)

        cameraManager.$isTorchAvailable
            .receive(on: DispatchQueue.main)
            .assign(to: \.isTorchAvailable, on: self)
            .store(in: &cancellables)
    }

    // MARK: - Camera Controls
    func setup(completion: @escaping (Bool) -> Void) {
        cameraManager.setup(completion: completion)
    }

    func startSession() { cameraManager.startSession() }
    func stopSession() { cameraManager.stopSession() }
    func switchCamera() { cameraManager.switchCamera() }

    func setZoom(_ factor: CGFloat) {
        zoomFactor = factor
        cameraManager.currentSettings.zoomFactor = factor
        cameraManager.applyDeviceSettings()
    }

    func setExposureBias(_ ev: Float) {
        exposureBias = ev
        cameraManager.currentSettings.exposureBias = ev
        cameraManager.applyDeviceSettings()
    }

    func setWhiteBalance(_ mode: WhiteBalanceMode, temperature: Float? = nil) {
        whiteBalanceMode = mode
        if let temp = temperature { colorTemperature = temp }
        cameraManager.currentSettings.whiteBalanceMode = mode
        if let temp = temperature { cameraManager.currentSettings.colorTemperature = temp }
        cameraManager.applyDeviceSettings()
    }

    func setTint(_ value: Float) {
        tint = value
        cameraManager.currentSettings.tint = value
        cameraManager.applyDeviceSettings()
    }

    func setFocus(_ mode: FocusMode, lensPos: Float? = nil) {
        focusMode = mode
        if let pos = lensPos { lensPosition = pos }
        cameraManager.currentSettings.focusMode = mode
        if let pos = lensPos { cameraManager.currentSettings.lensPosition = pos }
        cameraManager.applyDeviceSettings()
    }

    func setSharpness(_ value: Float) {
        sharpness = value
        cameraManager.currentSettings.sharpness = value
    }

    func setNoiseReduction(_ value: Float) {
        noiseReduction = value
        cameraManager.currentSettings.noiseReduction = value
    }

    func setGrain(_ value: Float) {
        grain = value
        cameraManager.currentSettings.grain = value
    }

    func setSaturation(_ value: Float) {
        saturation = value
        cameraManager.currentSettings.saturation = value
    }

    func setContrast(_ value: Float) {
        contrast = value
        cameraManager.currentSettings.contrast = value
    }

    func setBrightness(_ value: Float) {
        brightness = value
        cameraManager.currentSettings.brightness = value
    }

    func setStabilization(_ enabled: Bool) {
        stabilizationEnabled = enabled
        cameraManager.currentSettings.stabilizationEnabled = enabled
        cameraManager.applyDeviceSettings()
    }

    func setHDR(_ enabled: Bool) {
        hdrEnabled = enabled
        cameraManager.currentSettings.hdrEnabled = enabled
        cameraManager.applyDeviceSettings()
    }

    func setTorch(_ enabled: Bool, level: Float = 1.0) {
        torchEnabled = enabled
        torchLevel = level
        cameraManager.currentSettings.torchEnabled = enabled
        cameraManager.currentSettings.torchLevel = level
        cameraManager.applyDeviceSettings()
    }

    func setResolution(_ res: VideoResolution) {
        resolution = res
        cameraManager.setResolution(res)
    }

    func setFrameRate(_ fps: FrameRate) {
        frameRate = fps
        cameraManager.setFrameRate(fps)
    }

    func setShutterSpeed(label: String, time: CMTime) {
        shutterSpeedLabel = label
        shutterSpeed = time
        cameraManager.currentSettings.shutterSpeed = time
        if time == .invalid {
            cameraManager.currentSettings.exposureMode = .continuousAutoExposure
        } else {
            cameraManager.currentSettings.exposureMode = .custom
        }
        cameraManager.applyDeviceSettings()
    }

    func focus(at point: CGPoint, in viewSize: CGSize) {
        cameraManager.focus(at: point, in: viewSize)
    }

    func beginZoom() { cameraManager.beginZoom() }
    func updateZoom(scale: CGFloat) {
        cameraManager.updateZoom(scale: scale)
        zoomFactor = cameraManager.currentSettings.zoomFactor
    }

    // MARK: - Shutter Speed Options
    static let shutterSpeedOptions: [(label: String, time: CMTime)] = [
        ("Auto", .invalid),
        ("1/30", CMTime(value: 1, timescale: 30)),
        ("1/60", CMTime(value: 1, timescale: 60)),
        ("1/120", CMTime(value: 1, timescale: 120)),
        ("1/250", CMTime(value: 1, timescale: 250)),
        ("1/500", CMTime(value: 1, timescale: 500)),
        ("1/1000", CMTime(value: 1, timescale: 1000)),
        ("1/2000", CMTime(value: 1, timescale: 2000)),
        ("1/4000", CMTime(value: 1, timescale: 4000)),
    ]
}
