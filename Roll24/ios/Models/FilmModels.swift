import Foundation
import SwiftData
import SwiftUI

// MARK: - Film look parameters

/// One grading operation. All colour math runs in gamma-encoded sRGB.
enum FilmStep: Sendable {
    /// CIToneCurve outputs at inputs 0, 0.25, 0.5, 0.75 and 1.
    case toneCurve([Double])
    /// Output R, G, B rows of a CIColorMatrix plus its bias.
    case colorMatrix(r: [Double], g: [Double], b: [Double], bias: [Double])
    case colorControls(saturation: Double, contrast: Double, brightness: Double)
    /// `inputNeutral` of CITemperatureAndTint, adapted to a 6500 K target.
    case temperature(kelvin: Double, tint: Double)
    case halation(threshold: Double, opacity: Double)
    case sharpenLuminance(sharpness: Double, radius: Double)
}

/// The ordered recipe for one film simulation, followed by grain and vignette.
struct FilmLook: Sendable {
    let steps: [FilmStep]
    let grainIntensity: Double
    let vignetteIntensity: Double
    let vignetteRadius: Double
}

// MARK: - Film stocks

enum FilmStock: String, Codable, CaseIterable, Identifiable, Sendable {
    case portra400
    case cinestill800T
    case superia400
    case ilfordHP5
    case kodakGold200

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .portra400: "Kodak Portra 400"
        case .cinestill800T: "CineStill 800T"
        case .superia400: "Fujifilm Superia 400"
        case .ilfordHP5: "Ilford HP5 Plus 400"
        case .kodakGold200: "Kodak Gold 200"
        }
    }

    var badgeLabel: String {
        switch self {
        case .portra400: "PORTRA 400"
        case .cinestill800T: "CINESTILL 800T"
        case .superia400: "SUPERIA 400"
        case .ilfordHP5: "HP5 PLUS 400"
        case .kodakGold200: "GOLD 200"
        }
    }

    var edgePrint: String { displayName.uppercased() }

    var iso: Int {
        switch self {
        case .cinestill800T: 800
        case .kodakGold200: 200
        case .portra400, .superia400, .ilfordHP5: 400
        }
    }

    var tagline: String {
        switch self {
        case .portra400: "Warm color negative. Creamy highlights, matte shadows, pastel greens and reds."
        case .cinestill800T: "Tungsten night film. Cyan shadows, amber lights and red halation."
        case .superia400: "Vivid daylight. Punchy greens and magentas with crisp contrast."
        case .ilfordHP5: "Classic black & white. Deep tonal range and honest silver grain."
        case .kodakGold200: "Sunny vintage. Golden-amber cast and 90s disposable contrast."
        }
    }

    var accentColor: Color {
        switch self {
        case .portra400: Color(red: 0.93, green: 0.76, blue: 0.45)
        case .cinestill800T: Color(red: 0.86, green: 0.20, blue: 0.22)
        case .superia400: Color(red: 0.12, green: 0.62, blue: 0.36)
        case .ilfordHP5: Color(red: 0.88, green: 0.88, blue: 0.86)
        case .kodakGold200: Color(red: 0.98, green: 0.72, blue: 0.08)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .portra400: Color(red: 0.48, green: 0.22, blue: 0.40)
        case .cinestill800T: Color(red: 0.08, green: 0.14, blue: 0.24)
        case .superia400: Color(red: 0.05, green: 0.24, blue: 0.16)
        case .ilfordHP5: Color(red: 0.14, green: 0.14, blue: 0.15)
        case .kodakGold200: Color(red: 0.55, green: 0.10, blue: 0.08)
        }
    }

    var look: FilmLook {
        switch self {
        case .portra400:
            FilmLook(
                steps: [
                    .toneCurve([0.04, 0.27, 0.53, 0.78, 0.96]),
                    .colorMatrix(r: [1.05, 0.02, 0.00], g: [0.00, 1.01, 0.01], b: [0.00, 0.00, 0.93],
                                 bias: [0.015, 0.008, -0.010]),
                    .colorControls(saturation: 0.92, contrast: 0.96, brightness: 0.01),
                    .temperature(kelvin: 6100, tint: 0)
                ],
                grainIntensity: 0.035, vignetteIntensity: 0.25, vignetteRadius: 1.8)
        case .cinestill800T:
            FilmLook(
                steps: [
                    .toneCurve([0.02, 0.23, 0.51, 0.80, 0.98]),
                    .temperature(kelvin: 4600, tint: -6),
                    .colorMatrix(r: [1.02, 0.00, 0.00], g: [0.00, 1.02, 0.03], b: [0.00, 0.02, 1.08],
                                 bias: [-0.01, 0.005, 0.025]),
                    .halation(threshold: 0.85, opacity: 0.55),
                    .colorControls(saturation: 1.08, contrast: 1.12, brightness: 0)
                ],
                grainIntensity: 0.055, vignetteIntensity: 0.40, vignetteRadius: 1.6)
        case .superia400:
            FilmLook(
                steps: [
                    .toneCurve([0.01, 0.22, 0.51, 0.79, 0.99]),
                    .colorMatrix(r: [1.03, 0.00, 0.02], g: [0.00, 1.07, 0.02], b: [0.02, 0.01, 1.04],
                                 bias: [0.008, -0.006, 0.012]),
                    .colorControls(saturation: 1.16, contrast: 1.10, brightness: 0)
                ],
                grainIntensity: 0.045, vignetteIntensity: 0.30, vignetteRadius: 1.7)
        case .ilfordHP5:
            FilmLook(
                steps: [
                    .colorMatrix(r: [0.42, 0.46, 0.12], g: [0.42, 0.46, 0.12], b: [0.42, 0.46, 0.12],
                                 bias: [0, 0, 0]),
                    .toneCurve([0.03, 0.21, 0.52, 0.81, 0.97]),
                    .sharpenLuminance(sharpness: 0.45, radius: 1.5),
                    .colorControls(saturation: 0, contrast: 1.22, brightness: 0)
                ],
                grainIntensity: 0.075, vignetteIntensity: 0.45, vignetteRadius: 1.5)
        case .kodakGold200:
            FilmLook(
                steps: [
                    .toneCurve([0.03, 0.25, 0.54, 0.80, 0.96]),
                    .temperature(kelvin: 6600, tint: 8),
                    .colorMatrix(r: [1.08, 0.03, 0.00], g: [0.02, 1.03, 0.00], b: [0.00, 0.00, 0.86],
                                 bias: [0.020, 0.012, -0.015]),
                    .colorControls(saturation: 1.14, contrast: 1.06, brightness: 0)
                ],
                grainIntensity: 0.050, vignetteIntensity: 0.50, vignetteRadius: 1.4)
        }
    }
}

// MARK: - Roll storage

/// Private on-disk layout: Documents/Rolls/<roll id>/. Nothing here is visible to the Photos app.
enum RollStorage {
    static let contactSheetName = "contact_sheet.jpg"

    static func directory(for rollID: UUID) -> URL {
        URL.documentsDirectory
            .appending(path: "Rolls", directoryHint: .isDirectory)
            .appending(path: rollID.uuidString, directoryHint: .isDirectory)
    }

    static func deleteDirectory(for rollID: UUID) {
        try? FileManager.default.removeItem(at: directory(for: rollID))
    }
}

// MARK: - SwiftData models

enum RollStatus: String, Codable, Sendable {
    case loaded
    case developing
    case developed
}

@Model
final class FilmRoll {
    static let capacity = 24

    @Attribute(.unique) private(set) var id: UUID
    private(set) var name: String
    /// Set once at load time. There is deliberately no way to change it afterwards.
    private(set) var stockRaw: String
    private(set) var dateStampEnabled: Bool
    private(set) var createdAt: Date
    private(set) var completedAt: Date?
    private(set) var statusRaw: String
    private(set) var contactSheetFileName: String?

    @Relationship(deleteRule: .cascade, inverse: \FilmExposure.roll)
    var exposures: [FilmExposure] = []

    init(name: String, stock: FilmStock, dateStampEnabled: Bool) {
        self.id = UUID()
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.stockRaw = stock.rawValue
        self.dateStampEnabled = dateStampEnabled
        self.createdAt = .now
        self.statusRaw = RollStatus.loaded.rawValue
    }

    var stock: FilmStock {
        switch stockRaw {
        case "hp5": .ilfordHP5
        case "gold200": .kodakGold200
        default: FilmStock(rawValue: stockRaw) ?? .portra400
        }
    }
    var status: RollStatus { RollStatus(rawValue: statusRaw) ?? .loaded }
    var title: String { name.isEmpty ? "Untitled Roll" : name }
    var directoryURL: URL { RollStorage.directory(for: id) }
    var contactSheetURL: URL { directoryURL.appending(path: RollStorage.contactSheetName) }

    var sortedExposures: [FilmExposure] {
        exposures.sorted { $0.frameNumber < $1.frameNumber }
    }

    var dateRange: String {
        let dates = exposures.map(\.capturedAt).sorted()
        let style = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
        guard let first = dates.first, let last = dates.last else {
            return createdAt.formatted(style)
        }
        if Calendar.current.isDate(first, inSameDayAs: last) {
            return first.formatted(style)
        }
        return "\(first.formatted(style)) – \(last.formatted(style))"
    }

    func markDeveloping() {
        statusRaw = RollStatus.developing.rawValue
    }

    func markDeveloped(contactSheetFileName: String?) {
        statusRaw = RollStatus.developed.rawValue
        completedAt = completedAt ?? .now
        self.contactSheetFileName = contactSheetFileName
    }
}

@Model
final class FilmExposure {
    private(set) var frameNumber: Int
    private(set) var capturedAt: Date
    private(set) var fileName: String
    private(set) var thumbFileName: String
    private(set) var flashFired: Bool
    var roll: FilmRoll?

    init(frameNumber: Int, capturedAt: Date, fileName: String, thumbFileName: String, flashFired: Bool) {
        self.frameNumber = frameNumber
        self.capturedAt = capturedAt
        self.fileName = fileName
        self.thumbFileName = thumbFileName
        self.flashFired = flashFired
    }
}
