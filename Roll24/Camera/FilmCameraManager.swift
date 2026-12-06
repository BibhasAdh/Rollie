@preconcurrency import AVFoundation
import Observation
import SwiftData
import UIKit

enum FlashSetting: String, CaseIterable, Sendable {
    case off, auto, on

    var next: FlashSetting {
        switch self {
        case .off: .auto
        case .auto: .on
        case .on: .off
        }
    }

    var label: String { rawValue.uppercased() }

    var symbol: String {
        switch self {
        case .off: "bolt.slash.fill"
        case .auto: "bolt.badge.automatic.fill"
        case .on: "bolt.fill"
        }
    }

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: .off
        case .auto: .auto
        case .on: .on
        }
    }
}

struct CapturedPhoto: Sendable {
    let data: Data
    let flashFired: Bool
}

enum CameraError: LocalizedError {
    case unavailable
    case noData

    var errorDescription: String? {
        switch self {
        case .unavailable: "The camera is not ready."
        case .noData: "The frame could not be captured."
        }
    }
}

// MARK: - Capture engine

/// Owns every AVFoundation object. Mutable state is only touched on `queue`.
final class CaptureEngine: @unchecked Sendable {
    let session = AVCaptureSession()

    private let queue = DispatchQueue(label: "roll24.camera.session", qos: .userInitiated)
    private let output = AVCapturePhotoOutput()
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var delegates: [Int64: PhotoDelegate] = [:]
    private var isConfigured = false

    func start() async -> Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return await withCheckedContinuation { continuation in
            queue.async {
                if !self.isConfigured { self.isConfigured = self.configure() }
                if self.isConfigured && !self.session.isRunning { self.session.startRunning() }
                continuation.resume(returning: self.isConfigured)
            }
        }
        #endif
    }

    func stop() {
        queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    /// Uses only the physical 1x wide lens, so there is no lens switching and no zoom.
    private func configure() -> Bool {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input),
              session.canAddOutput(output) else { return false }

        session.addInput(input)
        session.addOutput(output)
        output.maxPhotoQualityPrioritization = .balanced

        if (try? device.lockForConfiguration()) != nil {
            device.videoZoomFactor = 1.0
            if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.unlockForConfiguration()
        }

        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        return true
    }

    func capture(flash: FlashSetting) async throws -> CapturedPhoto {
        #if targetEnvironment(simulator)
        return try Self.simulatedPhoto(flash: flash)
        #else
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard self.session.isRunning,
                      let connection = self.output.connection(with: .video),
                      connection.isActive else {
                    continuation.resume(throwing: CameraError.unavailable)
                    return
                }

                // Keeps landscape shots landscape even though the UI is portrait-only.
                if let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture,
                   connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }

                let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
                settings.photoQualityPrioritization = .balanced
                if self.output.supportedFlashModes.contains(flash.avMode) {
                    settings.flashMode = flash.avMode
                }

                let id = settings.uniqueID
                let delegate = PhotoDelegate(continuation: continuation) { [weak self] in
                    guard let self else { return }
                    self.queue.async { self.delegates[id] = nil }
                }
                self.delegates[id] = delegate
                self.output.capturePhoto(with: settings, delegate: delegate)
            }
        }
        #endif
    }

    #if targetEnvironment(simulator)
    /// Synthetic test scene so the whole roll lifecycle can be exercised without a camera.
    private static func simulatedPhoto(flash: FlashSetting) throws -> CapturedPhoto {
        let size = CGSize(width: 1512, height: 2016)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let hue = CGFloat.random(in: 0...1)
        let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
            for step in 0..<24 {
                UIColor(hue: hue, saturation: 0.5, brightness: 0.15 + CGFloat(step) / 32, alpha: 1).setFill()
                context.fill(CGRect(x: 0, y: CGFloat(step) * 84, width: size.width, height: 84))
            }
            for (index, color) in [UIColor.red, .green, .blue, .white, .gray, .black].enumerated() {
                color.setFill()
                context.fill(CGRect(x: 100 + CGFloat(index) * 220, y: 1500, width: 200, height: 200))
            }
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: .random(in: 200...1000), y: 300, width: 260, height: 260))
        }
        return CapturedPhoto(data: data, flashFired: flash == .on)
    }
    #endif
}

/// Bridges the delegate callbacks to a continuation that is resumed exactly once.
private final class PhotoDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private var continuation: CheckedContinuation<CapturedPhoto, Error>?
    private var data: Data?
    private let onFinish: @Sendable () -> Void

    init(continuation: CheckedContinuation<CapturedPhoto, Error>, onFinish: @escaping @Sendable () -> Void) {
        self.continuation = continuation
        self.onFinish = onFinish
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        if error == nil { data = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let data {
            continuation?.resume(returning: CapturedPhoto(data: data, flashFired: resolvedSettings.isFlashEnabled))
        } else {
            continuation?.resume(throwing: error ?? CameraError.noData)
        }
        continuation = nil
        onFinish()
    }
}

// MARK: - Camera manager

@MainActor
@Observable
final class FilmCameraManager {
    enum Access { case unknown, granted, denied }

    private(set) var access: Access = .unknown
    private(set) var isRunning = false
    private(set) var cameraUnavailable = false
    private(set) var isCapturing = false
    private(set) var isDeveloping = false
    /// Set when a roll finishes developing, so the UI can jump to the archive.
    private(set) var developedRollID: UUID?
    var errorMessage: String?
    var flash: FlashSetting = .off

    /// Frame numbers that have been shot but are still being processed, per roll.
    private var pending: [UUID: Set<Int>] = [:]

    @ObservationIgnored private let engine = CaptureEngine()
    @ObservationIgnored private var wantsRunning = false
    @ObservationIgnored private var discarded: Set<UUID> = []
    @ObservationIgnored private var developing: Set<UUID> = []
    @ObservationIgnored private let shutterHaptic = UIImpactFeedbackGenerator(style: .rigid)
    @ObservationIgnored private let advanceHaptic = UIImpactFeedbackGenerator(style: .light)

    var session: AVCaptureSession { engine.session }

    // MARK: Session

    func start() async {
        wantsRunning = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            access = .granted
        case .notDetermined:
            access = await AVCaptureDevice.requestAccess(for: .video) ? .granted : .denied
        default:
            access = .denied
        }
        #if targetEnvironment(simulator)
        access = .granted
        #endif
        guard access == .granted, wantsRunning else { return }

        let success = await engine.start()
        cameraUnavailable = !success
        isRunning = success && wantsRunning
    }

    func stop() {
        wantsRunning = false
        isRunning = false
        engine.stop()
    }

    // MARK: Shooting

    /// Exposures taken so far, including those still being processed.
    func frameCount(for roll: FilmRoll) -> Int {
        let saved = Set(roll.exposures.map(\.frameNumber))
        return saved.union(pending[roll.id] ?? []).count
    }

    func canShoot(_ roll: FilmRoll) -> Bool {
        isRunning && !isCapturing && !isDeveloping
            && roll.status == .loaded
            && frameCount(for: roll) < FilmRoll.capacity
    }

    func prepareShutter() {
        shutterHaptic.prepare()
    }

    func shoot(roll: FilmRoll, context: ModelContext) {
        guard canShoot(roll) else { return }

        let rollID = roll.id
        let used = Set(roll.exposures.map(\.frameNumber)).union(pending[rollID] ?? [])
        guard let frame = (1...FilmRoll.capacity).first(where: { !used.contains($0) }) else { return }

        // Reserve the frame immediately so rapid taps can never pass 24.
        pending[rollID, default: []].insert(frame)
        isCapturing = true
        shutterHaptic.impactOccurred(intensity: 1.0)

        let stock = roll.stock
        let stampEnabled = roll.dateStampEnabled
        let directory = roll.directoryURL
        let flashSetting = flash

        Task {
            do {
                let photo = try await engine.capture(flash: flashSetting)
                let capturedAt = Date.now
                isCapturing = false
                // Don't touch a roll that was rewound during the exposure.
                guard !discarded.contains(rollID) else { return }
                advanceHaptic.impactOccurred()

                // The darkroom takes over as soon as the last frame is exposed.
                if frameCount(for: roll) >= FilmRoll.capacity { isDeveloping = true }

                let processed = try await Task.detached(priority: .userInitiated) {
                    try FilmProcessor.shared.process(photoData: photo.data,
                                                     stock: stock,
                                                     dateStamp: stampEnabled ? capturedAt : nil,
                                                     frameNumber: frame,
                                                     directory: directory)
                }.value

                // The roll may have been rewound while this frame was processing.
                guard !discarded.contains(rollID) else {
                    RollStorage.deleteDirectory(for: rollID)
                    return
                }

                roll.exposures.append(FilmExposure(frameNumber: frame,
                                                   capturedAt: capturedAt,
                                                   fileName: processed.fileName,
                                                   thumbFileName: processed.thumbFileName,
                                                   flashFired: photo.flashFired))
                pending[rollID]?.remove(frame)
                try context.save()

                if roll.exposures.count >= FilmRoll.capacity {
                    await develop(roll, context: context)
                }
            } catch {
                isCapturing = false
                isDeveloping = !developing.isEmpty
                pending[rollID]?.remove(frame)
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: Development

    /// Finishes any roll that reached 24 frames but was interrupted before developing.
    func resumeInterruptedDevelopment(context: ModelContext) async {
        let descriptor = FetchDescriptor<FilmRoll>(predicate: #Predicate { $0.statusRaw != "developed" })
        guard let rolls = try? context.fetch(descriptor) else { return }
        for roll in rolls where roll.exposures.count >= FilmRoll.capacity {
            await develop(roll, context: context)
        }
    }

    private func develop(_ roll: FilmRoll, context: ModelContext) async {
        let rollID = roll.id
        guard !developing.contains(rollID), roll.status != .developed else { return }
        developing.insert(rollID)
        isDeveloping = true

        roll.markDeveloping()
        try? context.save()

        let input = ContactSheetInput(
            title: roll.title,
            dateRange: roll.dateRange,
            stock: roll.stock,
            frames: roll.sortedExposures.map {
                ContactSheetInput.Frame(number: $0.frameNumber, url: roll.directoryURL.appending(path: $0.fileName))
            },
            outputURL: roll.contactSheetURL)

        let clock = ContinuousClock()
        let darkroomEnd = clock.now.advanced(by: .seconds(2))
        let rendered = await Task.detached(priority: .userInitiated) {
            (try? FilmProcessor.shared.renderContactSheet(input)) != nil
        }.value
        try? await clock.sleep(until: darkroomEnd)

        // If the sheet failed to render, the archive retries when the roll is opened.
        roll.markDeveloped(contactSheetFileName: rendered ? RollStorage.contactSheetName : nil)
        do {
            try context.save()
        } catch {
            errorMessage = error.localizedDescription
        }

        pending[rollID] = nil
        developing.remove(rollID)
        isDeveloping = !developing.isEmpty
        developedRollID = rollID
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    // MARK: Rewind

    func discard(_ roll: FilmRoll, context: ModelContext) {
        let rollID = roll.id
        discarded.insert(rollID)
        pending[rollID] = nil
        context.delete(roll)
        do {
            try context.save()
            RollStorage.deleteDirectory(for: rollID)
        } catch {
            errorMessage = error.localizedDescription
        }
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
