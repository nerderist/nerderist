import SwiftUI
import AVFoundation

// MARK: - Advanced Camera Controls Drawer
struct ControlsView: View {
    @EnvironmentObject var cameraVM: CameraViewModel
    @State private var selectedPanel: ControlPanel? = nil
    @State private var showAllControls = false

    enum ControlPanel: String, CaseIterable, Identifiable {
        case exposure = "Exposure"
        case whiteBalance = "WB"
        case focus = "Focus"
        case shutter = "Shutter"
        case image = "Image"
        case quality = "Quality"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Control panel tabs
            controlPanelTabs

            // Active panel
            if let panel = selectedPanel {
                controlPanel(for: panel)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .background(Color.panelBG.opacity(0.95))
        .cornerRadius(16)
    }

    // MARK: - Tabs Row
    private var controlPanelTabs: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(ControlPanel.allCases) { panel in
                    Button {
                        withAnimation(.spring(response: 0.3)) {
                            selectedPanel = selectedPanel == panel ? nil : panel
                        }
                    } label: {
                        Text(panel.rawValue)
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selectedPanel == panel ? Color.stormOrange : Color.clear)
                            .foregroundColor(selectedPanel == panel ? .white : .gray)
                            .cornerRadius(8)
                    }
                }

                // Camera flip
                Button {
                    cameraVM.switchCamera()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .padding(8)
                        .background(Color.cardBG)
                        .cornerRadius(8)
                }

                // Torch
                if cameraVM.isTorchAvailable {
                    Button {
                        cameraVM.setTorch(!cameraVM.torchEnabled)
                    } label: {
                        Image(systemName: cameraVM.torchEnabled ? "flashlight.on.fill" : "flashlight.off.fill")
                            .font(.system(size: 16))
                            .foregroundColor(cameraVM.torchEnabled ? .yellow : .white)
                            .padding(8)
                            .background(Color.cardBG)
                            .cornerRadius(8)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Panel Views
    @ViewBuilder
    private func controlPanel(for panel: ControlPanel) -> some View {
        switch panel {
        case .exposure:  exposurePanel
        case .whiteBalance: whiteBalancePanel
        case .focus:     focusPanel
        case .shutter:   shutterPanel
        case .image:     imagePanel
        case .quality:   qualityPanel
        }
    }

    // MARK: - Exposure
    private var exposurePanel: some View {
        VStack(spacing: 10) {
            ControlSliderRow(
                label: "EV",
                value: Binding(get: { Double(cameraVM.exposureBias) },
                               set: { cameraVM.setExposureBias(Float($0)) }),
                range: -3.0...3.0,
                step: 0.1,
                unit: "EV",
                format: "%+.1f"
            )
        }
        .padding(12)
    }

    // MARK: - White Balance
    private var whiteBalancePanel: some View {
        VStack(spacing: 10) {
            // WB Mode picker
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WhiteBalanceMode.allCases) { mode in
                        Button {
                            cameraVM.setWhiteBalance(mode)
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(cameraVM.whiteBalanceMode == mode ? Color.skyBlue : Color.cardBG)
                                .foregroundColor(cameraVM.whiteBalanceMode == mode ? .black : .white)
                                .cornerRadius(6)
                        }
                    }
                }
            }

            if cameraVM.whiteBalanceMode == .custom {
                ControlSliderRow(
                    label: "Temp",
                    value: Binding(get: { Double(cameraVM.colorTemperature) },
                                   set: { cameraVM.setWhiteBalance(.custom, temperature: Float($0)) }),
                    range: 2000...8000,
                    step: 100,
                    unit: "K",
                    format: "%.0f"
                )
                ControlSliderRow(
                    label: "Tint",
                    value: Binding(get: { Double(cameraVM.tint) },
                                   set: { cameraVM.setTint(Float($0)) }),
                    range: -150...150,
                    step: 1,
                    unit: "",
                    format: "%+.0f"
                )
            }
        }
        .padding(12)
    }

    // MARK: - Focus
    private var focusPanel: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(FocusMode.allCases) { mode in
                        Button {
                            cameraVM.setFocus(mode)
                        } label: {
                            Text(mode.rawValue)
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(cameraVM.focusMode == mode ? Color.stormOrange : Color.cardBG)
                                .foregroundColor(cameraVM.focusMode == mode ? .white : .gray)
                                .cornerRadius(6)
                        }
                    }
                }
            }

            if cameraVM.focusMode == .manual {
                ControlSliderRow(
                    label: "Focus",
                    value: Binding(get: { Double(cameraVM.lensPosition) },
                                   set: { cameraVM.setFocus(.manual, lensPos: Float($0)) }),
                    range: 0.0...1.0,
                    step: 0.01,
                    unit: "",
                    format: "%.2f"
                )
            }
        }
        .padding(12)
    }

    // MARK: - Shutter
    private var shutterPanel: some View {
        VStack(spacing: 8) {
            Text("Shutter Speed")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.gray)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(CameraViewModel.shutterSpeedOptions, id: \.label) { option in
                        Button {
                            cameraVM.setShutterSpeed(label: option.label, time: option.time)
                        } label: {
                            Text(option.label)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(cameraVM.shutterSpeedLabel == option.label ? Color.stormOrange : Color.cardBG)
                                .foregroundColor(cameraVM.shutterSpeedLabel == option.label ? .white : .gray)
                                .cornerRadius(6)
                        }
                    }
                }
            }
        }
        .padding(12)
    }

    // MARK: - Image Processing
    private var imagePanel: some View {
        VStack(spacing: 10) {
            ControlSliderRow(
                label: "Sharp",
                value: Binding(get: { Double(cameraVM.sharpness) },
                               set: { cameraVM.setSharpness(Float($0)) }),
                range: -1.0...1.0, step: 0.05, unit: "", format: "%+.2f"
            )
            ControlSliderRow(
                label: "NR",
                value: Binding(get: { Double(cameraVM.noiseReduction) },
                               set: { cameraVM.setNoiseReduction(Float($0)) }),
                range: 0.0...1.0, step: 0.05, unit: "", format: "%.2f"
            )
            ControlSliderRow(
                label: "Grain",
                value: Binding(get: { Double(cameraVM.grain) },
                               set: { cameraVM.setGrain(Float($0)) }),
                range: 0.0...1.0, step: 0.05, unit: "", format: "%.2f"
            )
            ControlSliderRow(
                label: "Sat",
                value: Binding(get: { Double(cameraVM.saturation) },
                               set: { cameraVM.setSaturation(Float($0)) }),
                range: 0.0...2.0, step: 0.05, unit: "x", format: "%.2f"
            )
            ControlSliderRow(
                label: "Con",
                value: Binding(get: { Double(cameraVM.contrast) },
                               set: { cameraVM.setContrast(Float($0)) }),
                range: 0.5...1.5, step: 0.05, unit: "x", format: "%.2f"
            )
        }
        .padding(12)
    }

    // MARK: - Quality
    private var qualityPanel: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Resolution")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.gray)
                Spacer()
                Picker("", selection: Binding(
                    get: { cameraVM.resolution },
                    set: { cameraVM.setResolution($0) }
                )) {
                    ForEach(VideoResolution.allCases) { res in
                        Text(res.rawValue).tag(res)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 160)
            }

            HStack {
                Text("Frame Rate")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.gray)
                Spacer()
                Picker("", selection: Binding(
                    get: { cameraVM.frameRate },
                    set: { cameraVM.setFrameRate($0) }
                )) {
                    ForEach(FrameRate.allCases) { fps in
                        Text(fps.label).tag(fps)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }

            Toggle("Stabilization", isOn: Binding(
                get: { cameraVM.stabilizationEnabled },
                set: { cameraVM.setStabilization($0) }
            ))
            .font(.system(size: 12, weight: .medium))
            .tint(.stormOrange)

            Toggle("HDR", isOn: Binding(
                get: { cameraVM.hdrEnabled },
                set: { cameraVM.setHDR($0) }
            ))
            .font(.system(size: 12, weight: .medium))
            .tint(.stormOrange)
        }
        .padding(12)
    }
}

// MARK: - Reusable Slider Row
struct ControlSliderRow: View {
    let label: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: String
    let format: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(.gray)
                .frame(width: 40, alignment: .leading)

            Slider(value: $value, in: range, step: step)
                .tint(.stormOrange)

            Text(String(format: format, value) + unit)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundColor(.white)
                .frame(width: 50, alignment: .trailing)
        }
    }
}
