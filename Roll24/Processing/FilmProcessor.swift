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
            image = drawDateStamp(on: image, date: dateStamp)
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
        let graded = look.steps.reduce(input) { image, step in
            apply(step, to: image).cropped(to: extent)
        }
        return applyFilmGrain(to: graded, intensity: look.grainIntensity)
            .applyingFilter("CIVignette", parameters: [
                "inputIntensity": look.vignetteIntensity,
                "inputRadius": look.vignetteRadius
            ])
            .cropped(to: extent)
    }

    private func apply(_ step: FilmStep, to image: CIImage) -> CIImage {
        switch step {
        case .toneCurve(let y):
            return image.applyingFilter("CIToneCurve", parameters: [
                "inputPoint0": CIVector(x: 0.00, y: y[0]),
                "inputPoint1": CIVector(x: 0.25, y: y[1]),
                "inputPoint2": CIVector(x: 0.50, y: y[2]),
                "inputPoint3": CIVector(x: 0.75, y: y[3]),
                "inputPoint4": CIVector(x: 1.00, y: y[4])
            ])
        case .colorMatrix(let r, let g, let b, let bias):
            return image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: r[0], y: r[1], z: r[2], w: 0),
                "inputGVector": CIVector(x: g[0], y: g[1], z: g[2], w: 0),
                "inputBVector": CIVector(x: b[0], y: b[1], z: b[2], w: 0),
                "inputBiasVector": CIVector(x: bias[0], y: bias[1], z: bias[2], w: 0)
            ])
        case .colorControls(let saturation, let contrast, let brightness):
            return image.applyingFilter("CIColorControls", parameters: [
                "inputSaturation": saturation,
                "inputContrast": contrast,
                "inputBrightness": brightness
            ])
        case .temperature(let kelvin, let tint):
            return image.applyingFilter("CITemperatureAndTint", parameters: [
                "inputNeutral": CIVector(x: kelvin, y: tint),
                "inputTargetNeutral": CIVector(x: 6500, y: 0)
            ])
        case .halation(let threshold, let opacity):
            return halation(image, threshold: threshold, opacity: opacity)
        case .sharpenLuminance(let sharpness, let radius):
            return image.clampedToExtent().applyingFilter("CISharpenLuminance", parameters: [
                "inputSharpness": sharpness,
                "inputRadius": radius
            ])
        }
    }

    /// Thresholds the highlights, tints them red-orange, blurs them and screens them back on top.
    private func halation(_ image: CIImage, threshold: Double, opacity: Double) -> CIImage {
        let extent = image.extent
        let glow = image
            .applyingFilter("CIColorThreshold", parameters: ["inputThreshold": threshold])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1.0, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0.22, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0.05, y: 0, z: 0, w: 0)
            ])
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": extent.width * 0.012])
            .cropped(to: extent)
            // Scaling the glow is equivalent to screening it at this opacity.
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: opacity, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: opacity, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: opacity, w: 0)
            ])

        return glow.applyingFilter("CIScreenBlendMode", parameters: ["inputBackgroundImage": image])
    }

    /// Soft monochrome noise whose alpha is the stock's grain intensity, overlaid on the image.
    private func applyFilmGrain(to image: CIImage, intensity: Double) -> CIImage {
        guard intensity > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return image }
        let extent = image.extent

        let grain = noise
            // A random offset gives every frame its own grain pattern.
            .transformed(by: CGAffineTransform(translationX: CGFloat.random(in: -4000...0),
                                               y: CGFloat.random(in: -4000...0)))
            .cropped(to: extent)
            .applyingFilter("CIColorControls", parameters: ["inputSaturation": 0.0])
            .clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": 0.65])
            .cropped(to: extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: intensity)
            ])

        return grain
            .applyingFilter("CIOverlayBlendMode", parameters: ["inputBackgroundImage": image])
            .cropped(to: extent)
    }

    // MARK: - Analog date stamp

    private func drawDateStamp(on image: UIImage, date: Date) -> UIImage {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "''yy MM dd"
        let text = formatter.string(from: date) as NSString

        let size = image.size
        let fontSize = size.height * 0.026
        let glow = NSShadow()
        glow.shadowColor = UIColor(red: 1.0, green: 0.2, blue: 0.0, alpha: 0.65)
        glow.shadowBlurRadius = 4.0
        glow.shadowOffset = .zero

        let attributes: [NSAttributedString.Key: Any] = [
            .font: UIFont(name: "Menlo-Bold", size: fontSize)
                ?? UIFont.monospacedSystemFont(ofSize: fontSize, weight: .bold),
            .foregroundColor: UIColor(red: 1.0, green: 0.34, blue: 0.08, alpha: 0.92),
            .shadow: glow
        ]
        let textSize = text.size(withAttributes: attributes)
        let origin = CGPoint(x: size.width - textSize.width - size.width * 0.045,
                             y: size.height - textSize.height - size.height * 0.045)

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
