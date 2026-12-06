import SwiftUI
import UIKit

enum AppIconVariant: String, CaseIterable, Identifiable {
    case light = "Light"
    case dark = "Dark"
    case tinted = "Tinted"

    var id: String { rawValue }
    var fileName: String { "AppIcon-\(rawValue).png" }
}

/// Retro disposable-camera icon on a 1024×1024 square. iOS applies the corner mask itself.
struct Roll24AppIconView: View {
    let variant: AppIconVariant

    private let center = CGPoint(x: 512, y: 610)

    var body: some View {
        Canvas { context, size in
            drawBody(&context, size: size)
            drawStripes(&context)
            drawViewfinder(&context)
            drawCounter(&context)
            drawLens(&context)
        }
        .frame(width: 1024, height: 1024)
    }

    // MARK: Colour helpers

    /// The tinted variant collapses every colour to its luminance.
    private func tone(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color {
        if variant == .tinted {
            let y = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
            return Color(.sRGB, red: y, green: y, blue: y, opacity: a)
        }
        return Color(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }

    private func gray(_ value: Double) -> Color { tone(value, value, value) }

    private func disc(_ radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r)
    }

    private func metal(_ context: inout GraphicsContext, radius: CGFloat, top: Double, bottom: Double) {
        context.fill(disc(radius), with: .linearGradient(
            Gradient(colors: [gray(top), gray(bottom)]),
            startPoint: CGPoint(x: center.x, y: center.y - radius),
            endPoint: CGPoint(x: center.x, y: center.y + radius)))
    }

    // MARK: Parts

    private func drawBody(_ context: inout GraphicsContext, size: CGSize) {
        let square = Path(CGRect(origin: .zero, size: size))
        switch variant {
        case .dark:
            return // Transparent: the system supplies the dark backdrop.
        case .tinted:
            context.fill(square, with: .color(gray(18)))
        case .light:
            context.fill(square, with: .color(tone(24, 24, 27)))
            // Deterministic speckle so every export is identical.
            var seed: UInt64 = 24
            func next() -> CGFloat {
                seed = seed &* 6_364_136_223_846_793_005 &+ 1
                return CGFloat((seed >> 33) % 1024)
            }
            for index in 0..<9000 {
                let x = next(), y = next()
                let color = index.isMultiple(of: 2) ? Color.black.opacity(0.24) : Color.white.opacity(0.055)
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 5, height: 5)), with: .color(color))
            }
        }
    }

    private func drawStripes(_ context: inout GraphicsContext) {
        context.fill(Path(CGRect(x: 0, y: 276, width: 1024, height: 74)), with: .color(tone(245, 166, 35)))
        context.fill(Path(CGRect(x: 0, y: 350, width: 1024, height: 36)), with: .color(tone(200, 32, 48)))
    }

    private func drawViewfinder(_ context: inout GraphicsContext) {
        context.fill(rounded(676, 88, 244, 156, 32), with: .color(tone(150, 150, 156)))
        context.fill(rounded(688, 100, 220, 132, 22), with: .color(tone(8, 8, 10)))
        context.fill(rounded(704, 114, 188, 104, 14), with: .linearGradient(
            Gradient(colors: [tone(70, 150, 160), tone(10, 24, 34)]),
            startPoint: CGPoint(x: 704, y: 112), endPoint: CGPoint(x: 892, y: 220)))

        var shine = Path()
        shine.addLines([CGPoint(x: 728, y: 114), CGPoint(x: 780, y: 114), CGPoint(x: 740, y: 218),
                        CGPoint(x: 704, y: 218), CGPoint(x: 704, y: 178)])
        shine.closeSubpath()
        context.fill(shine, with: .color(.white.opacity(0.18)))
    }

    private func drawCounter(_ context: inout GraphicsContext) {
        context.fill(rounded(104, 96, 232, 140, 30), with: .color(tone(120, 120, 126)))
        context.fill(rounded(114, 106, 212, 120, 22), with: .color(tone(6, 5, 4)))

        let digits = Text("24")
            .font(.system(size: 104, weight: .bold, design: .monospaced))
            .foregroundStyle(tone(255, 184, 60))
        context.drawLayer { layer in
            layer.addFilter(.shadow(color: tone(255, 130, 20), radius: 14))
            layer.draw(digits, at: CGPoint(x: 220, y: 166))
        }
    }

    private func drawLens(_ context: inout GraphicsContext) {
        context.fill(Path(ellipseIn: CGRect(x: 204, y: 318, width: 616, height: 616)),
                     with: .color(.black.opacity(0.35)))
        metal(&context, radius: 300, top: 214, bottom: 58)
        context.fill(disc(278), with: .color(tone(12, 12, 14)))
        metal(&context, radius: 264, top: 62, bottom: 30)
        context.fill(disc(214), with: .color(tone(12, 12, 14)))
        metal(&context, radius: 200, top: 70, bottom: 178)
        context.fill(disc(186), with: .color(tone(5, 6, 8)))

        context.fill(disc(166), with: .radialGradient(
            Gradient(colors: [tone(24, 92, 96), tone(6, 14, 22)]),
            center: center, startRadius: 0, endRadius: 166))
        context.fill(disc(108), with: .color(tone(8, 22, 30)))
        context.stroke(disc(108), with: .color(tone(60, 140, 140, 0.43)), lineWidth: 4)
        context.fill(disc(58), with: .color(tone(2, 4, 6)))

        reflection(&context, radius: 136, start: 196, sweep: 80, color: tone(52, 211, 153, 0.75), width: 26)
        reflection(&context, radius: 136, start: 18, sweep: 62, color: tone(34, 211, 238, 0.6), width: 18)
        reflection(&context, radius: 84, start: 205, sweep: 55, color: tone(110, 231, 183, 0.43), width: 12)
        context.fill(Path(ellipseIn: CGRect(x: 432, y: 530, width: 38, height: 38)),
                     with: .color(.white.opacity(0.82)))

        let label = Text("28mm  1:2.8")
            .font(.system(size: 30, weight: .bold, design: .monospaced))
            .foregroundStyle(tone(228, 228, 231))
        context.draw(label, at: CGPoint(x: 512, y: 849))
    }

    /// Angles are in degrees, clockwise from the positive x axis.
    private func reflection(_ context: inout GraphicsContext, radius: CGFloat, start: Double, sweep: Double,
                            color: Color, width: CGFloat) {
        var path = Path()
        path.addArc(center: center, radius: radius,
                    startAngle: .degrees(start), endAngle: .degrees(start + sweep), clockwise: false)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

// MARK: - Export

@MainActor
enum AppIconExporter {
    /// Writes the three 1024×1024 PNGs to a temporary folder and returns their URLs.
    static func export() throws -> [URL] {
        let folder = URL.temporaryDirectory.appending(path: "AppIcons", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        return try AppIconVariant.allCases.map { variant in
            let renderer = ImageRenderer(content: Roll24AppIconView(variant: variant))
            renderer.scale = 1
            renderer.proposedSize = ProposedViewSize(width: 1024, height: 1024)
            // Only the dark icon may carry transparency.
            renderer.isOpaque = variant != .dark
            guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
            let url = folder.appending(path: variant.fileName)
            try data.write(to: url, options: .atomic)
            return url
        }
    }
}

/// Previews the icons and shares them; choose "Save to Files" in the share sheet.
struct AppIconExportView: View {
    @State private var files: [URL] = []
    @State private var failed = false

    var body: some View {
        VStack(spacing: 20) {
            ForEach(AppIconVariant.allCases) { variant in
                VStack(spacing: 6) {
                    Roll24AppIconView(variant: variant)
                        .scaleEffect(150.0 / 1024.0)
                        .frame(width: 150, height: 150)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 33, style: .continuous))
                    Text(variant.rawValue).font(.caption).foregroundStyle(.secondary)
                }
            }
            if !files.isEmpty {
                ShareLink(items: files) {
                    Label("Export 1024×1024 App Icons to Files", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
            } else if failed {
                Text("Could not render the icons.").foregroundStyle(.red)
            }
        }
        .navigationTitle("App Icon")
        .task {
            do {
                files = try AppIconExporter.export()
            } catch {
                failed = true
            }
        }
    }
}

#Preview {
    NavigationStack { AppIconExportView() }
        .preferredColorScheme(.dark)
}
