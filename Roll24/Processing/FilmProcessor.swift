import CoreImage
import ImageIO
import UIKit

enum FilmProcessingError: Error {
    case decodeFailed
    case renderFailed
    case encodeFailed
}

struct ProcessedFrame: Sendable {
    let fileName: String
    let thumbFileName: String
}

struct ContactSheetInput: Sendable {
    struct Frame: Sendable {
        let number: Int
        let url: URL
    }

    let title: String
    let dateRange: String
    let stock: FilmStock
    let frames: [Frame]
    let outputURL: URL
}

extension UIImage {
    /// Redraws the pixels so that orientation is `.up`, optionally limiting the long edge.
    /// Core Image ignores `imageOrientation`, so this must run before any filtering.
    func normalizedUp(maxDimension: CGFloat) -> UIImage {
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        let ratio = min(1, maxDimension / max(pixelSize.width, pixelSize.height))
        if imageOrientation == .up && ratio == 1 { return self }

        let target = CGSize(width: (pixelSize.width * ratio).rounded(),
                            height: (pixelSize.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}

/// Stateless apart from a thread-safe `CIContext`, so it can be used from any task.
final class FilmProcessor: @unchecked Sendable {
    static let shared = FilmProcessor()

    private let maxDimension: CGFloat = 3024
    private let context: CIContext

    private init() {
        // A gamma-encoded working space makes the curves and blend modes behave like a photo editor.
        context = CIContext(options: [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            .cacheIntermediates: false
        ])
    }

    // MARK: - Frame processing

    func process(photoData: Data,
                 stock: FilmStock,
                 dateStamp: Date?,
                 frameNumber: Int,
                 directory: URL) throws -> ProcessedFrame {
        guard let decoded = UIImage(data: photoData),
              let upright = decoded.normalizedUp(maxDimension: maxDimension).cgImage else {
            throw FilmProcessingError.decodeFailed
        }

        let input = CIImage(cgImage: upright)
        let output = apply(stock.look, to: input)
        guard let rendered = context.createCGImage(output,
                                                   from: input.extent,
                                                   format: .RGBA8,
                                                   colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw FilmProcessingError.renderFailed
        }

        var image = UIImage(cgImage: rendered)
        if let dateStamp {
            image = stamp(image, date: dateStamp)
        }

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = String(format: "frame_%02d.jpg", frameNumber)
        let thumbName = String(format: "thumb_%02d.jpg", frameNumber)

        guard let full = image.jpegData(compressionQuality: 0.92),
              let thumb = image.normalizedUp(maxDimension: 480).jpegData(compressionQuality: 0.85) else {
            throw FilmProcessingError.encodeFailed
        }
        try full.write(to: directory.appending(path: fileName), options: .atomic)
        try thumb.write(to: directory.appending(path: thumbName), options: .atomic)
        return ProcessedFrame(fileName: fileName, thumbFileName: thumbName)
    }

    // MARK: - Core Image pipeline

    private func apply(_ look: FilmLook, to input: CIImage) -> CIImage {
        let extent = input.extent
        let pixelScale = max(extent.width, extent.height) / maxDimension

        var image = mixChannels(input, look.channelMix)

        if look.warmth != 0 {
            image = image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: 6500 + look.warmth, y: 0),
                "inputTargetNeutral": CIVector(x: 6500, y: 0)
            ])
        }

        image = image.applyingFilter("CIColorControls", parameters: [
            "inputSaturation": look.saturation,
            "inputContrast": look.contrast,
            "inputBrightness": look.brightness
        ])

        image = image.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesData": curvesData(look),
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputColorSpace": CGColorSpace(name: CGColorSpace.sRGB)!
        ])

        if look.microContrastAmount > 0 {
            image = image.clampedToExtent()
                .applyingFilter("CIUnsharpMask", parameters: [
                    "inputRadius": look.microContrastRadius * pixelScale,
                    "inputIntensity": look.microContrastAmount
                ])
                .cropped(to: extent)
        }

        if look.halationStrength > 0 {
            image = halation(image, look: look, pixelScale: pixelScale)
        }

        image = grain(over: image, amount: look.grainAmount, size: look.grainSize * pixelScale)

        return image
            .applyingFilter("CIVignette", parameters: [
                "inputIntensity": look.vignetteIntensity,
                "inputRadius": look.vignetteRadius
            ])
            .cropped(to: extent)
    }

    private func mixChannels(_ image: CIImage, _ mix: [[Double]]) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: mix[0][0], y: mix[0][1], z: mix[0][2], w: 0),
            "inputGVector": CIVector(x: mix[1][0], y: mix[1][1], z: mix[1][2], w: 0),
            "inputBVector": CIVector(x: mix[2][0], y: mix[2][1], z: mix[2][2], w: 0)
        ])
    }

    /// Isolates bright areas, tints them red-orange, blooms them and screens them back on top.
    private func halation(_ image: CIImage, look: FilmLook, pixelScale: CGFloat) -> CIImage {
        let extent = image.extent
        let gain = 1 / max(0.05, 1 - look.halationThreshold)
        let luma = CIVector(x: 0.2126 * gain, y: 0.7152 * gain, z: 0.0722 * gain, w: 0)
        let bias = -look.halationThreshold * gain

        let mask = image
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": luma,
                "inputGVector": luma,
                "inputBVector": luma,
                "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 0)
            ])
            .applyingFilter("CIColorClamp", parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
            ])

        let tinted = mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: look.halationStrength, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: look.halationStrength * 0.22, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: look.halationStrength * 0.08, w: 0)
        ])

        let glow = tinted
            .clampedToExtent()
            .applyingFilter("CIBloom", parameters: [
                "inputRadius": 30 * pixelScale,
                "inputIntensity": 1.0
            ])
            .applyingGaussianBlur(sigma: 16 * pixelScale)
            .cropped(to: extent)

        return glow
            .applyingFilter("CIScreenBlendMode", parameters: ["inputBackgroundImage": image])
            .cropped(to: extent)
    }

    /// Procedural monochrome grain centred on 50% grey, blended with soft light.
    private func grain(over image: CIImage, amount: Double, size: CGFloat) -> CIImage {
        guard amount > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let extent = image.extent
        let channel = CIVector(x: 0, y: amount * 2, z: 0, w: 0)
        let bias = 0.5 - amount

        let layer = noise
            // A random offset gives every frame its own grain pattern.
            .transformed(by: CGAffineTransform(translationX: CGFloat.random(in: -4000...0),
                                               y: CGFloat.random(in: -4000...0)))
            .transformed(by: CGAffineTransform(scaleX: max(1, size), y: max(1, size)))
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": channel,
                "inputGVector": channel,
                "inputBVector": channel,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: bias, y: bias, z: bias, w: 1)
            ])
            .applyingGaussianBlur(sigma: max(0.4, size * 0.3))
            .cropped(to: extent)

        return layer
            .applyingFilter("CISoftLightBlendMode", parameters: ["inputBackgroundImage": image])
            .cropped(to: extent)
    }

    // MARK: - Tone curves

    private func curvesData(_ look: FilmLook) -> Data {
        let count = 64
        var values: [Float] = []
        values.reserveCapacity(count * 3)
        for index in 0..<count {
            let x = Float(index) / Float(count - 1)
            values.append(interpolate(look.redCurve, at: x))
            values.append(interpolate(look.greenCurve, at: x))
            values.append(interpolate(look.blueCurve, at: x))
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    /// Monotone cubic (Fritsch–Carlson) interpolation over evenly spaced control points.
    private func interpolate(_ points: [Float], at x: Float) -> Float {
        let segments = points.count - 1
        let step = 1 / Float(segments)
        let slopes = (0..<segments).map { (points[$0 + 1] - points[$0]) / step }

        func tangent(_ i: Int) -> Float {
            if i == 0 { return slopes[0] }
            if i == segments { return slopes[segments - 1] }
            let a = slopes[i - 1], b = slopes[i]
            return a * b <= 0 ? 0 : 2 * a * b / (a + b)
        }

        let i = min(segments - 1, max(0, Int(x / step)))
        let t = (x - Float(i) * step) / step
        let t2 = t * t, t3 = t2 * t
        let value = (2 * t3 - 3 * t2 + 1) * points[i]
            + (t3 - 2 * t2 + t) * step * tangent(i)
            + (-2 * t3 + 3 * t2) * points[i + 1]
            + (t3 - t2) * step * tangent(i + 1)
        return min(1, max(0, value))
    }

    // MARK: - Analog date stamp

    private func stamp(_ image: UIImage, date: Date) -> UIImage {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "''yy MM dd"
        let text = formatter.string(from: date) as NSString

        let size = image.size
        let shortEdge = min(size.width, size.height)
        let glow = NSShadow()
        glow.shadowColor = UIColor(red: 1, green: 0.32, blue: 0, alpha: 0.9)
        glow.shadowBlurRadius = shortEdge * 0.012
        glow.shadowOffset = .zero

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: shortEdge * 0.042, weight: .bold),
            .foregroundColor: UIColor(red: 1, green: 0.54, blue: 0.12, alpha: 0.94),
            .kern: shortEdge * 0.003,
            .shadow: glow
        ]
        let textSize = text.size(withAttributes: attributes)
        let origin = CGPoint(x: size.width - textSize.width - shortEdge * 0.065,
                             y: size.height - textSize.height - shortEdge * 0.05)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(at: .zero)
            text.draw(at: origin, withAttributes: attributes)
        }
    }

    // MARK: - Contact sheet

    /// Renders a 4×6 inch sheet (3600×5400) with four frames on each of six film strips.
    func renderContactSheet(_ input: ContactSheetInput) throws {
        let size = CGSize(width: 3600, height: 5400)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard

        let amber = UIColor(red: 0.95, green: 0.66, blue: 0.22, alpha: 1)
        let sleeve = UIColor(red: 0.070, green: 0.063, blue: 0.063, alpha: 1)
        let film = UIColor(red: 0.030, green: 0.024, blue: 0.022, alpha: 1)
        let hole = UIColor(red: 0.23, green: 0.21, blue: 0.19, alpha: 1)

        let margin: CGFloat = 120
        let headerHeight: CGFloat = 430
        let stripWidth = size.width - margin * 2
        let stripHeight: CGFloat = 770
        let stripGap: CGFloat = 36
        let cellWidth = stripWidth / 4
        let band: CGFloat = 92
        let framesByNumber = Dictionary(input.frames.map { ($0.number, $0.url) }, uniquingKeysWith: { first, _ in first })

        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.92) { renderer in
            let cg = renderer.cgContext
            sleeve.setFill()
            cg.fill(CGRect(origin: .zero, size: size))

            draw(input.title.uppercased(),
                 in: CGRect(x: margin, y: 90, width: stripWidth, height: 140),
                 size: 110, weight: .heavy, color: UIColor(white: 0.93, alpha: 1))
            draw("\(input.stock.edgePrint)  •  \(input.frames.count) EXP  •  ISO \(input.stock.iso)",
                 in: CGRect(x: margin, y: 245, width: stripWidth, height: 70),
                 size: 52, weight: .bold, color: amber)
            draw(input.dateRange.uppercased(),
                 in: CGRect(x: margin, y: 325, width: stripWidth, height: 60),
                 size: 42, weight: .regular, color: UIColor(white: 0.62, alpha: 1))

            for row in 0..<6 {
                let top = headerHeight + CGFloat(row) * (stripHeight + stripGap)
                let strip = CGRect(x: margin, y: top, width: stripWidth, height: stripHeight)
                film.setFill()
                UIBezierPath(roundedRect: strip, cornerRadius: 10).fill()

                // Sprocket holes along both long edges of the strip.
                hole.setFill()
                var x = strip.minX + 22
                while x + 38 < strip.maxX {
                    for y in [strip.minY + 12, strip.maxY - 44] {
                        UIBezierPath(roundedRect: CGRect(x: x, y: y, width: 38, height: 32), cornerRadius: 8).fill()
                    }
                    x += 75
                }

                for column in 0..<4 {
                    let number = row * 4 + column + 1
                    let cellX = strip.minX + CGFloat(column) * cellWidth
                    let window = CGRect(x: cellX + 18, y: strip.minY + band,
                                        width: cellWidth - 36, height: stripHeight - band * 2)

                    UIColor(white: 0.055, alpha: 1).setFill()
                    cg.fill(window)

                    autoreleasepool {
                        if let url = framesByNumber[number], let image = Self.thumbnail(at: url, maxPixel: 900) {
                            image.draw(in: aspectFit(image.size, in: window))
                        }
                    }

                    draw(String(format: "▸ %02d", number),
                         in: CGRect(x: window.minX, y: strip.minY + 50, width: window.width, height: 38),
                         size: 30, weight: .bold, color: amber)
                    draw(input.stock.edgePrint,
                         in: CGRect(x: window.minX, y: window.maxY + 6, width: window.width, height: 36),
                         size: 26, weight: .semibold, color: amber.withAlphaComponent(0.8))
                }
            }

            draw("ROLL24  •  DEVELOPED ON DEVICE",
                 in: CGRect(x: margin, y: size.height - 100, width: stripWidth, height: 50),
                 size: 34, weight: .medium, color: UIColor(white: 0.45, alpha: 1))
        }

        try FileManager.default.createDirectory(at: input.outputURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: input.outputURL, options: .atomic)
    }

    private func draw(_ text: String, in rect: CGRect, size: CGFloat, weight: UIFont.Weight, color: UIColor) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        (text as NSString).draw(in: rect, withAttributes: [
            .font: UIFont.monospacedSystemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
    }

    private func aspectFit(_ size: CGSize, in rect: CGRect) -> CGRect {
        let ratio = min(rect.width / size.width, rect.height / size.height)
        let fitted = CGSize(width: size.width * ratio, height: size.height * ratio)
        return CGRect(x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2,
                      width: fitted.width, height: fitted.height)
    }

    /// Memory-efficient downsampled decode that honours EXIF orientation.
    static func thumbnail(at url: URL, maxPixel: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
