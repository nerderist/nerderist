import SwiftUI
import AVFoundation
import UIKit

// MARK: - Camera Preview (UIViewRepresentable)
struct CameraPreviewView: UIViewRepresentable {
    let cameraManager: CameraManager
    var onTap: ((CGPoint, CGSize) -> Void)?

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.setup(session: cameraManager.captureSession)
        view.onTap = onTap
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        uiView.onTap = onTap
    }
}

// MARK: - Camera Preview UIView
final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    var onTap: ((CGPoint, CGSize) -> Void)?

    func setup(session: AVCaptureSession) {
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.connection?.videoOrientation = .landscapeRight
        backgroundColor = .black

        // Tap to focus gesture
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        addGestureRecognizer(tap)

        // Pinch to zoom gesture
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        addGestureRecognizer(pinch)
    }

    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        onTap?(point, bounds.size)

        // Focus indicator animation
        let indicator = FocusIndicatorView(frame: CGRect(x: point.x - 30, y: point.y - 30, width: 60, height: 60))
        addSubview(indicator)
        indicator.animate()
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        // Handled via CameraViewModel directly
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
    }
}

// MARK: - Focus Indicator
final class FocusIndicatorView: UIView {
    init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        layer.borderColor = UIColor(red: 1.0, green: 0.42, blue: 0.0, alpha: 1.0).cgColor
        layer.borderWidth = 1.5
        layer.cornerRadius = 2
    }
    required init?(coder: NSCoder) { fatalError() }

    func animate() {
        layer.transform = CATransform3DMakeScale(1.4, 1.4, 1.0)
        UIView.animate(withDuration: 0.3, animations: {
            self.layer.transform = CATransform3DIdentity
        }) { _ in
            UIView.animate(withDuration: 0.3, delay: 0.5) {
                self.alpha = 0
            } completion: { _ in
                self.removeFromSuperview()
            }
        }
    }
}
