import Foundation
import CoreGraphics
import CoreImage
import UIKit
import CoreText

// MARK: - Overlay Manager
final class OverlayManager {
    // MARK: - State (updated externally)
    var overlayState: LiveOverlayState = LiveOverlayState()
    var appSettings: AppSettings = AppSettings()
    var watermarkImage: UIImage?

    // MARK: - CIContext for rendering
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - Fonts
    private let monoFont = UIFont.monospacedSystemFont(ofSize: Constants.Overlay.defaultFontSize, weight: .medium)
    private let largeBoldFont = UIFont.monospacedSystemFont(ofSize: Constants.Overlay.largeFontSize, weight: .bold)
    private let smallFont = UIFont.monospacedSystemFont(ofSize: Constants.Overlay.smallFontSize, weight: .regular)

    // MARK: - Text Attributes
    private var overlayAttrs: [NSAttributedString.Key: Any] {
        [
            .font: monoFont,
            .foregroundColor: UIColor.white,
            .shadow: {
                let s = NSShadow()
                s.shadowBlurRadius = Constants.Overlay.shadowRadius
                s.shadowColor = UIColor.black.withAlphaComponent(Double(Constants.Overlay.shadowOpacity))
                s.shadowOffset = CGSize(width: 1, height: 1)
                return s
            }()
        ]
    }

    private var largeBoldAttrs: [NSAttributedString.Key: Any] {
        [
            .font: largeBoldFont,
            .foregroundColor: UIColor.white,
            .shadow: {
                let s = NSShadow()
                s.shadowBlurRadius = 3
                s.shadowColor = UIColor.black.withAlphaComponent(0.9)
                s.shadowOffset = CGSize(width: 1, height: 1)
                return s
            }()
        ]
    }

    // MARK: - Composite Overlay onto Pixel Buffer
    func composite(onto pixelBuffer: CVPixelBuffer, overlayConfig: DestinationOverlayConfig) -> CVPixelBuffer {
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let size = CGSize(width: width, height: height)

        UIGraphicsBeginImageContextWithOptions(size, true, 1.0)
        defer { UIGraphicsEndImageContext() }
        guard let ctx = UIGraphicsGetCurrentContext() else { return pixelBuffer }

        // Draw the base video frame
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        if let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) {
            ctx.draw(cgImage, in: CGRect(origin: .zero, size: size))
        }

        // Flip coordinate system for UIKit drawing
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        let padding: CGFloat = Constants.Overlay.defaultFontSize
        let lineH: CGFloat = Constants.Overlay.defaultFontSize + 6

        // Top-left block: location info
        var topLeftY: CGFloat = padding
        if overlayConfig.showCountyState {
            let countyState = overlayState.location.county.isEmpty ? "" : "\(overlayState.location.county), \(overlayState.location.state)"
            if !countyState.isEmpty {
                drawText(countyState, at: CGPoint(x: padding, y: topLeftY), in: ctx, size: size)
                topLeftY += lineH
            }
        }
        if overlayConfig.showCoordinates {
            let coords = String(format: "%.4f°N %.4f°W",
                               abs(overlayState.location.coordinate.latitude),
                               abs(overlayState.location.coordinate.longitude))
            drawText(coords, at: CGPoint(x: padding, y: topLeftY), in: ctx, size: size)
            topLeftY += lineH
        }

        // Top-right block: time
        var topRightY: CGFloat = padding
        let timeX = size.width - 180 - padding
        if overlayConfig.showUTCTime {
            let utcStr = "UTC \(overlayState.time.utcTime)"
            drawText(utcStr, at: CGPoint(x: timeX, y: topRightY), in: ctx, size: size, rightAlign: true)
            topRightY += lineH
        }
        if overlayConfig.showLocalTime {
            let localStr = "LOCAL \(overlayState.time.localTime)"
            drawText(localStr, at: CGPoint(x: timeX, y: topRightY), in: ctx, size: size, rightAlign: true)
            topRightY += lineH
        }

        // Bottom-left: bandwidth + mute indicator
        var bottomLeftY = size.height - padding - lineH * 3
        if overlayConfig.showBandwidth {
            let bw = overlayState.bandwidth.formattedUpload
            let bwStr = "↑ \(bw) | \(overlayState.bandwidth.networkType)"
            drawText(bwStr, at: CGPoint(x: padding, y: bottomLeftY), in: ctx, size: size)
            bottomLeftY += lineH
        }
        if overlayState.isMuted {
            drawText("🔇 AUDIO MUTED", at: CGPoint(x: padding, y: bottomLeftY), in: ctx, size: size, color: .orange)
            bottomLeftY += lineH
        }

        // Bottom-right: username + duration
        var bottomRightY = size.height - padding - lineH * 2
        if overlayConfig.showUsername && !overlayState.username.isEmpty {
            let user = "@\(overlayState.username)"
            drawText(user, at: CGPoint(x: timeX, y: bottomRightY), in: ctx, size: size, rightAlign: true)
            bottomRightY += lineH
        }
        let durStr = overlayState.formattedDuration
        drawText(durStr, at: CGPoint(x: timeX, y: bottomRightY), in: ctx, size: size, rightAlign: true)

        // Compass (top-center area)
        if overlayConfig.showCompass {
            drawCompass(in: ctx, at: CGPoint(x: size.width / 2, y: padding + 40), size: 70)
        }

        // LIVE badge (top-center)
        if overlayState.isRecording {
            drawLiveBadge(in: ctx, at: CGPoint(x: size.width / 2 - 25, y: padding), size: size)
        }

        // Watermark
        if overlayConfig.showWatermark {
            drawWatermark(in: ctx, size: size)
        }

        // Capture composited image and render back to pixel buffer
        guard let composited = UIGraphicsGetImageFromCurrentImageContext(),
              let cgImage = composited.cgImage else { return pixelBuffer }

        var outputBuffer: CVPixelBuffer?
        let attrs: [String: Any] = [kCVPixelBufferCGImageCompatibilityKey as String: true,
                                     kCVPixelBufferCGBitmapContextCompatibilityKey as String: true]
        CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &outputBuffer)
        if let out = outputBuffer {
            let ciOut = CIImage(cgImage: cgImage)
            ciContext.render(ciOut, to: out)
            return out
        }
        return pixelBuffer
    }

    // MARK: - Drawing Helpers
    private func drawText(_ text: String, at point: CGPoint, in ctx: CGContext, size: CGSize,
                          rightAlign: Bool = false, color: UIColor = .white) {
        var attrs = overlayAttrs
        attrs[.foregroundColor] = color
        let str = NSAttributedString(string: text, attributes: attrs)
        let textSize = str.size()
        let rect: CGRect
        if rightAlign {
            rect = CGRect(x: size.width - textSize.width - Constants.Overlay.defaultPadding,
                          y: point.y, width: textSize.width + 8, height: textSize.height + 4)
        } else {
            rect = CGRect(x: point.x, y: point.y, width: textSize.width + 8, height: textSize.height + 4)
        }
        // Background pill
        let bgRect = rect.insetBy(dx: -3, dy: -1)
        ctx.setFillColor(UIColor.black.withAlphaComponent(Constants.Overlay.backgroundOpacity).cgColor)
        let path = UIBezierPath(roundedRect: bgRect, cornerRadius: 3)
        ctx.addPath(path.cgPath)
        ctx.fillPath()

        str.draw(in: rect)
    }

    private func drawCompass(in ctx: CGContext, at center: CGPoint, size: CGFloat) {
        let r = size / 2
        let degrees = overlayState.compass.degrees
        let cardinal = overlayState.compass.cardinal

        // Background circle
        ctx.setFillColor(UIColor.black.withAlphaComponent(0.6).cgColor)
        ctx.fillEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: size, height: size))
        ctx.setStrokeColor(UIColor.white.withAlphaComponent(0.8).cgColor)
        ctx.setLineWidth(1.5)
        ctx.strokeEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: size, height: size))

        // Compass needle
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: CGFloat(degrees.degreesToRadians))

        // North (red)
        ctx.setFillColor(UIColor.red.cgColor)
        let northPath = UIBezierPath()
        northPath.move(to: CGPoint(x: 0, y: -(r - 8)))
        northPath.addLine(to: CGPoint(x: -5, y: 0))
        northPath.addLine(to: CGPoint(x: 5, y: 0))
        northPath.close()
        ctx.addPath(northPath.cgPath)
        ctx.fillPath()

        // South (white)
        ctx.setFillColor(UIColor.white.cgColor)
        let southPath = UIBezierPath()
        southPath.move(to: CGPoint(x: 0, y: r - 8))
        southPath.addLine(to: CGPoint(x: -5, y: 0))
        southPath.addLine(to: CGPoint(x: 5, y: 0))
        southPath.close()
        ctx.addPath(southPath.cgPath)
        ctx.fillPath()

        ctx.restoreGState()

        // Cardinal label
        let cardinalAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 11, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let str = NSAttributedString(string: cardinal, attributes: cardinalAttrs)
        let textSize = str.size()
        str.draw(at: CGPoint(x: center.x - textSize.width / 2, y: center.y + r + 4))
    }

    private func drawLiveBadge(in ctx: CGContext, at point: CGPoint, size: CGSize) {
        let badgeRect = CGRect(x: point.x, y: point.y, width: 50, height: 22)
        ctx.setFillColor(UIColor(red: 1, green: 0.18, blue: 0.18, alpha: 0.9).cgColor)
        let path = UIBezierPath(roundedRect: badgeRect, cornerRadius: 4)
        ctx.addPath(path.cgPath)
        ctx.fillPath()

        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 11, weight: .black),
            .foregroundColor: UIColor.white
        ]
        let str = NSAttributedString(string: "● LIVE", attributes: attrs)
        str.draw(at: CGPoint(x: point.x + 5, y: point.y + 4))
    }

    private func drawWatermark(in ctx: CGContext, size: CGSize) {
        let settings = appSettings
        let pos = settings.watermarkPosition
        let opacity = settings.watermarkOpacity

        // Draw logo if available
        if settings.watermarkLogoEnabled, let logo = watermarkImage {
            let maxW = size.width * Constants.Overlay.watermarkMaxWidthRatio
            let maxH = size.height * Constants.Overlay.watermarkMaxHeightRatio
            let scale = min(maxW / logo.size.width, maxH / logo.size.height)
            let w = logo.size.width * scale
            let h = logo.size.height * scale
            let x: CGFloat
            let y: CGFloat
            switch pos {
            case .topLeft:     x = 12; y = size.height - h - 12
            case .topRight:    x = size.width - w - 12; y = size.height - h - 12
            case .bottomLeft:  x = 12; y = 12
            case .bottomRight: x = size.width - w - 12; y = 12
            case .center:      x = (size.width - w) / 2; y = (size.height - h) / 2
            }
            ctx.setAlpha(opacity)
            logo.draw(in: CGRect(x: x, y: y, width: w, height: h))
            ctx.setAlpha(1.0)
        }

        // Draw text watermark
        if !settings.watermarkText.isEmpty {
            let wAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 16, weight: .bold),
                .foregroundColor: UIColor.white.withAlphaComponent(opacity)
            ]
            let str = NSAttributedString(string: settings.watermarkText, attributes: wAttrs)
            let textSize = str.size()
            let x: CGFloat
            let y: CGFloat
            switch pos {
            case .topLeft:     x = 12; y = 12 + (settings.watermarkLogoEnabled ? 40 : 0)
            case .topRight:    x = size.width - textSize.width - 12; y = 12 + (settings.watermarkLogoEnabled ? 40 : 0)
            case .bottomLeft:  x = 12; y = size.height - textSize.height - 12
            case .bottomRight: x = size.width - textSize.width - 12; y = size.height - textSize.height - 12
            case .center:      x = (size.width - textSize.width) / 2; y = (size.height - textSize.height) / 2
            }
            str.draw(at: CGPoint(x: x, y: y))
        }
    }

    // MARK: - Standby Frame Generation
    func generateStandbyFrame(size: CGSize, destinationName: String) -> CVPixelBuffer? {
        UIGraphicsBeginImageContextWithOptions(size, true, 1.0)
        defer { UIGraphicsEndImageContext() }
        guard let ctx = UIGraphicsGetCurrentContext() else { return nil }

        // Dark gradient background
        let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.08, blue: 0.12, alpha: 1).cgColor
            ] as CFArray,
            locations: [0.0, 1.0]
        )!
        ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])

        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)

        // Logo / App name
        let titleAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 36, weight: .black),
            .foregroundColor: UIColor(red: 1.0, green: 0.42, blue: 0.0, alpha: 1)
        ]
        let title = NSAttributedString(string: "⚡ STORMCASTER", attributes: titleAttrs)
        let titleSize = title.size()
        title.draw(at: CGPoint(x: (size.width - titleSize.width) / 2, y: size.height / 2 - 60))

        // STANDBY text
        let standbyAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 28, weight: .bold),
            .foregroundColor: UIColor.white
        ]
        let standby = NSAttributedString(string: "— STANDBY —", attributes: standbyAttrs)
        let standbySize = standby.size()
        standby.draw(at: CGPoint(x: (size.width - standbySize.width) / 2, y: size.height / 2))

        // Destination name
        if !destinationName.isEmpty {
            let destAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedSystemFont(ofSize: 16, weight: .regular),
                .foregroundColor: UIColor.lightGray
            ]
            let dest = NSAttributedString(string: "Reconnecting to \(destinationName)...", attributes: destAttrs)
            let destSize = dest.size()
            dest.draw(at: CGPoint(x: (size.width - destSize.width) / 2, y: size.height / 2 + 50))
        }

        // UTC Time
        let timeStr = Date().utcString
        let timeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: 14, weight: .regular),
            .foregroundColor: UIColor.gray
        ]
        let time = NSAttributedString(string: timeStr, attributes: timeAttrs)
        let timeSize = time.size()
        time.draw(at: CGPoint(x: (size.width - timeSize.width) / 2, y: size.height - 60))

        guard let image = UIGraphicsGetImageFromCurrentImageContext(),
              let cgImage = image.cgImage else { return nil }

        var pixelBuffer: CVPixelBuffer?
        CVPixelBufferCreate(kCFAllocatorDefault, Int(size.width), Int(size.height),
                            kCVPixelFormatType_32BGRA, nil, &pixelBuffer)
        if let pb = pixelBuffer {
            let ci = CIImage(cgImage: cgImage)
            ciContext.render(ci, to: pb)
        }
        return pixelBuffer
    }
}
