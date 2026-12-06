import Foundation
import SwiftData
import SwiftUI

// MARK: - Film look parameters

/// Numeric recipe for one film simulation. All colour math runs in gamma-encoded sRGB.
struct FilmLook: Sendable {
    /// Output values at input 0, 0.25, 0.5, 0.75 and 1.
    var redCurve: [Float]
    var greenCurve: [Float]
    var blueCurve: [Float]
    /// 3x3 channel mixer, rows are the output R, G, B. Rows summing to 1 keep neutrals neutral.
    var channelMix: [[Double]]
    var saturation: Double
    var contrast: Double
    var brightness: Double
    /// Positive warms, negative cools (Kelvin offset).
    var warmth: Double
    /// Radius is in pixels at a 3024 px long edge.
    var microContrastRadius: Double = 0
    var microContrastAmount: Double = 0
    var halationStrength: Double = 0
    var halationThreshold: Double = 0.75
    var grainAmount: Double
    var grainSize: Double
    var vignetteIntensity: Double
    var vignetteRadius: Double
}

// MARK: - Film stocks

enum FilmStock: String, Codable, CaseIterable, Identifiable, Sendable {
    case portra400
    case cinestill800T
    case superia400
    case hp5
    case gold200

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .portra400: "Kodak Portra 400"
        case .cinestill800T: "CineStill 800T"
        case .superia400: "Fujifilm Superia 400"
        case .hp5: "Ilford HP5 Plus 400"
        case .gold200: "Kodak Gold 200"
        }
    }

    var badgeLabel: String {
        switch self {
        case .portra400: "PORTRA 400"
        case .cinestill800T: "CINESTILL 800T"
        case .superia400: "SUPERIA 400"
        case .hp5: "HP5 PLUS 400"
        case .gold200: "GOLD 200"
        }
    }

    var edgePrint: String { displayName.uppercased() }

    var iso: Int {
        switch self {
        case .cinestill800T: 800
        case .gold200: 200
        case .portra400, .superia400, .hp5: 400
        }
    }

    var tagline: String {
        switch self {
        case .portra400: "Warm color negative. Creamy highlights, matte shadows, pastel greens and reds."
        case .cinestill800T: "Tungsten night film. Cyan shadows, amber lights and red halation."
        case .superia400: "Vivid daylight. Punchy greens and magentas with crisp contrast."
        case .hp5: "Classic black & white. Deep tonal range and honest silver grain."
        case .gold200: "Sunny vintage. Golden-amber cast and 90s disposable contrast."
        }
    }

    var accentColor: Color {
        switch self {
        case .portra400: Color(red: 0.93, green: 0.76, blue: 0.45)
        case .cinestill800T: Color(red: 0.86, green: 0.20, blue: 0.22)
        case .superia400: Color(red: 0.12, green: 0.62, blue: 0.36)
        case .hp5: Color(red: 0.88, green: 0.88, blue: 0.86)
        case .gold200: Color(red: 0.98, green: 0.72, blue: 0.08)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .portra400: Color(red: 0.48, green: 0.22, blue: 0.40)
        case .cinestill800T: Color(red: 0.08, green: 0.14, blue: 0.24)
        case .superia400: Color(red: 0.05, green: 0.24, blue: 0.16)
        case .hp5: Color(red: 0.14, green: 0.14, blue: 0.15)
        case .gold200: Color(red: 0.55, green: 0.10, blue: 0.08)
        }
    }

    var look: FilmLook {
        switch self {
        case .portra400:
            FilmLook(
                redCurve: [0.065, 0.280, 0.540, 0.785, 0.975],
                greenCurve: [0.058, 0.262, 0.515, 0.765, 0.960],
                blueCurve: [0.062, 0.255, 0.480, 0.720, 0.920],
                channelMix: [[0.96, 0.04, 0.00], [0.04, 0.92, 0.04], [0.00, 0.05, 0.95]],
                saturation: 0.94, contrast: 0.97, brightness: 0.008, warmth: 350,
                halationStrength: 0.08, halationThreshold: 0.82,
                grainAmount: 0.14, grainSize: 1.5,
                vignetteIntensity: 0.35, vignetteRadius: 1.6)
        case .cinestill800T:
            FilmLook(
                redCurve: [0.020, 0.205, 0.505, 0.805, 1.000],
                greenCurve: [0.045, 0.255, 0.505, 0.755, 0.965],
                blueCurve: [0.085, 0.315, 0.525, 0.710, 0.900],
                channelMix: [[1.00, 0.00, 0.00], [0.00, 0.96, 0.04], [0.00, 0.06, 0.94]],
                saturation: 1.02, contrast: 1.05, brightness: 0.0, warmth: -1100,
                halationStrength: 0.85, halationThreshold: 0.72,
                grainAmount: 0.24, grainSize: 1.9,
                vignetteIntensity: 0.55, vignetteRadius: 1.5)
        case .superia400:
            FilmLook(
                redCurve: [0.015, 0.220, 0.510, 0.790, 0.985],
                greenCurve: [0.025, 0.240, 0.525, 0.790, 0.980],
                blueCurve: [0.030, 0.235, 0.500, 0.765, 0.975],
                channelMix: [[1.10, -0.10, 0.00], [-0.08, 1.14, -0.06], [0.04, -0.12, 1.08]],
                saturation: 1.18, contrast: 1.07, brightness: 0.0, warmth: -150,
                grainAmount: 0.19, grainSize: 1.7,
                vignetteIntensity: 0.40, vignetteRadius: 1.6)
        case .hp5:
            FilmLook(
                redCurve: [0.020, 0.200, 0.510, 0.800, 0.975],
                greenCurve: [0.020, 0.200, 0.510, 0.800, 0.975],
                blueCurve: [0.020, 0.200, 0.510, 0.800, 0.975],
                channelMix: [[0.36, 0.50, 0.14], [0.36, 0.50, 0.14], [0.36, 0.50, 0.14]],
                saturation: 0.0, contrast: 1.08, brightness: 0.0, warmth: 0,
                microContrastRadius: 28, microContrastAmount: 0.55,
                grainAmount: 0.42, grainSize: 2.2,
                vignetteIntensity: 0.55, vignetteRadius: 1.5)
        case .gold200:
            FilmLook(
                redCurve: [0.050, 0.265, 0.565, 0.830, 1.000],
                greenCurve: [0.030, 0.235, 0.510, 0.775, 0.965],
                blueCurve: [0.015, 0.180, 0.415, 0.665, 0.880],
                channelMix: [[1.04, -0.04, 0.00], [0.00, 1.00, 0.00], [0.00, 0.04, 0.96]],
                saturation: 1.10, contrast: 1.09, brightness: 0.005, warmth: 750,
                halationStrength: 0.10, halationThreshold: 0.80,
                grainAmount: 0.22, grainSize: 1.8,
                vignetteIntensity: 0.70, vignetteRadius: 1.4)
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

    var stock: FilmStock { FilmStock(rawValue: stockRaw) ?? .portra400 }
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
