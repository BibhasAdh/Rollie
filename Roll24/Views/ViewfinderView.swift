import AVFoundation
import SwiftData
import SwiftUI
import UIKit

struct ViewfinderView: View {
    let camera: FilmCameraManager
    /// True while this tab is selected.
    let isVisible: Bool

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @Query(filter: #Predicate<FilmRoll> { $0.statusRaw != "developed" }, sort: \FilmRoll.createdAt)
    private var activeRolls: [FilmRoll]

    @State private var showLoadSheet = false
    @State private var showRewindAlert = false

    private var roll: FilmRoll? { activeRolls.first }
    private var isLive: Bool { isVisible && scenePhase == .active }

    var body: some View {
        VStack(spacing: 18) {
            topBar
            viewfinderWindow
            bottomBar
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(white: 0.055).ignoresSafeArea())
        .task(id: isLive) {
            if isLive {
                await camera.start()
            } else {
                camera.stop()
            }
        }
        .sheet(isPresented: $showLoadSheet) { LoadRollSheet() }
        .alert("Rewind & Save Unfinished Roll?", isPresented: $showRewindAlert) {
            Button("Rewind & Save") {
                if let roll { camera.rewind(roll, context: context) }
            }
            Button("Keep Shooting", role: .cancel) {}
        } message: {
            if roll?.exposures.isEmpty == true {
                Text("No frames have been shot, so the film will just be unloaded.")
            } else {
                Text("The frames shot so far will be developed and saved to the Archive. You can't add more to this roll.")
            }
        }
        .alert("Camera", isPresented: Binding(get: { camera.errorMessage != nil },
                                              set: { if !$0 { camera.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(camera.errorMessage ?? "")
        }
    }

    // MARK: Top HUD

    private var topBar: some View {
        HStack(spacing: 12) {
            CanisterBadge(stock: roll?.stock)
            Spacer(minLength: 0)

            Button {
                camera.flash = camera.flash.next
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: camera.flash.symbol)
                    Text(camera.flash.label)
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                }
                .foregroundStyle(camera.flash == .off ? Color.gray : Color.yellow)
                .frame(width: 46, height: 42)
                .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel("Flash \(camera.flash.label)")

            if roll != nil {
                Menu {
                    Button("Rewind & Save Unfinished Roll", systemImage: "backward.end.fill") {
                        showRewindAlert = true
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.gray)
                        .frame(width: 42, height: 42)
                        .background(Color(white: 0.13), in: RoundedRectangle(cornerRadius: 9))
                }
                .disabled(roll.map { !camera.canRewind($0) } ?? true)
            }
        }
    }

    // MARK: Viewfinder

    private var viewfinderWindow: some View {
        Color.black
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .overlay { preview }
            .overlay {
                if roll == nil { emptyChamber }
            }
            .overlay {
                // Shutter blackout while the frame is being exposed.
                Color.black.opacity(camera.isCapturing ? 0.9 : 0)
                    .animation(.easeOut(duration: 0.12), value: camera.isCapturing)
                    .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay {
                RoundedRectangle(cornerRadius: 18).strokeBorder(Color(white: 0.22), lineWidth: 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var preview: some View {
        if camera.access == .denied {
            VStack(spacing: 12) {
                Text("Camera access is off.")
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.bordered)
            }
        } else if camera.cameraUnavailable {
            Text("No camera available.")
        } else {
            #if targetEnvironment(simulator)
            Text("SIMULATOR TEST SCENE")
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.gray)
            #else
            CameraPreview(session: camera.session, isRunning: camera.isRunning)
            #endif
        }
    }

    private var emptyChamber: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            Color.black.opacity(0.55)
            VStack(spacing: 20) {
                Text("NO FILM LOADED")
                    .font(.system(.title2, design: .monospaced).weight(.heavy))
                    .tracking(3)
                    .foregroundStyle(.white.opacity(0.75))
                Button {
                    showLoadSheet = true
                } label: {
                    Label("Load Film Roll", systemImage: "film")
                        .font(.system(.headline, design: .monospaced))
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Color.orange, in: Capsule())
                        .foregroundStyle(.black)
                }
            }
        }
    }

    // MARK: Bottom controls

    private var bottomBar: some View {
        let count = roll.map { camera.frameCount(for: $0) } ?? 0
        let enabled = roll.map { camera.canShoot($0) } ?? false

        return HStack {
            FrameCounter(count: count)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                if let roll { camera.shoot(roll: roll, context: context) }
            } label: {
                EmptyView()
            }
            .buttonStyle(ShutterButtonStyle(onPress: { camera.prepareShutter() }))
            .disabled(!enabled)
            .accessibilityLabel(roll == nil ? "No film loaded" : "Shutter")

            Text(roll?.dateStampEnabled == true ? "DATE\nSTAMP" : "")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: 92)
    }
}

// MARK: - HUD components

struct CanisterBadge: View {
    let stock: FilmStock?

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2)
                .fill(stock?.accentColor ?? Color(white: 0.25))
                .frame(width: 8, height: 28)
            Text(stock.map { "\($0.badgeLabel) • LOCKED" } ?? "EMPTY")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(stock == nil ? Color.gray : Color.white)
            if stock != nil {
                Image(systemName: "lock.fill").font(.system(size: 10)).foregroundStyle(.gray)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 42)
        .background(stock?.secondaryColor.opacity(0.55) ?? Color(white: 0.1), in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Color(white: 0.3), lineWidth: 1.5) }
    }
}

private struct FrameCounter: View {
    let count: Int

    var body: some View {
        VStack(spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(String(format: "%02d", count))
                    .font(.system(size: 28, weight: .bold, design: .monospaced))
                    .contentTransition(.numericText(value: Double(count)))
                    .animation(.snappy, value: count)
                Text("/ \(FilmRoll.capacity)")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.gray)
            }
            Text("EXPOSURES")
                .font(.system(size: 8, weight: .bold, design: .monospaced))
                .foregroundStyle(.gray)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Color(white: 0.25), lineWidth: 2) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of \(FilmRoll.capacity) exposures")
    }
}

private struct ShutterButtonStyle: ButtonStyle {
    let onPress: @MainActor () -> Void

    func makeBody(configuration: Configuration) -> some View {
        ShutterFace(isPressed: configuration.isPressed, onPress: onPress)
    }
}

private struct ShutterFace: View {
    let isPressed: Bool
    let onPress: @MainActor () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.7), Color(white: 0.2)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 88, height: 88)
            Circle()
                .fill(isEnabled ? Color(red: 0.86, green: 0.22, blue: 0.14) : Color(white: 0.3))
                .frame(width: 70, height: 70)
                .shadow(color: .black.opacity(0.6), radius: isPressed ? 1 : 6, y: isPressed ? 1 : 5)
                .scaleEffect(isPressed ? 0.92 : 1)
                .offset(y: isPressed ? 2 : 0)
        }
        .opacity(isEnabled ? 1 : 0.6)
        .contentShape(Circle())
        .animation(.easeOut(duration: 0.08), value: isPressed)
        .onChange(of: isPressed) { _, pressed in
            if pressed { onPress() }
        }
    }
}

// MARK: - Darkroom transition

struct DevelopingOverlay: View {
    @State private var progress = 0.0
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [Color.red.opacity(0.55), .clear], center: .top,
                           startRadius: 0, endRadius: 600)
                .opacity(pulse ? 1 : 0.65)
            VStack(spacing: 26) {
                Image(systemName: "film.stack")
                    .font(.system(size: 54))
                Text("DEVELOPING ROLL...")
                    .font(.system(.title3, design: .monospaced).weight(.heavy))
                    .tracking(2)
                    .opacity(pulse ? 1 : 0.5)
                ProgressView(value: progress)
                    .tint(.red)
                    .frame(width: 220)
            }
            .foregroundStyle(Color(red: 1, green: 0.35, blue: 0.3))
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.easeInOut(duration: 2)) { progress = 1 }
            withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) { pulse = true }
            UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        }
    }
}

// MARK: - Camera preview

/// Plain preview layer with no gesture recognisers, so there is no way to zoom.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    let isRunning: Bool

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            if let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
    }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        // The connection only exists once the session is configured.
        if isRunning { view.setNeedsLayout() }
    }
}
