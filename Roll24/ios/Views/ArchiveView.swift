import Photos
import SwiftData
import SwiftUI
import UIKit

// MARK: - Photo library export

enum PhotoExportError: LocalizedError {
    case denied

    var errorDescription: String? {
        "Allow Roll24 to add photos in Settings."
    }
}

enum PhotoLibraryExporter {
    static func save(_ urls: [URL]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw PhotoExportError.denied }
        try await PHPhotoLibrary.shared().performChanges {
            for url in urls {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
            }
        }
    }
}

/// Runs an export and reports the result as a short message.
@MainActor
private func export(_ urls: [URL], success: String, report: (String) -> Void) async {
    do {
        try await PhotoLibraryExporter.save(urls)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        report(success)
    } catch {
        report("Save failed: \(error.localizedDescription)")
    }
}

private struct ToastModifier: ViewModifier {
    @Binding var message: String?

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.footnote.bold())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 70)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: message)
            .task(id: message) {
                guard message != nil else { return }
                try? await Task.sleep(for: .seconds(2.5))
                if !Task.isCancelled { message = nil }
            }
    }
}

/// Decodes a downsampled image off the main thread.
private struct FileImage: View {
    let url: URL
    let maxPixel: Int
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable()
            } else {
                Rectangle().fill(Color(white: 0.1))
            }
        }
        .task(id: url) {
            let url = url
            let maxPixel = maxPixel
            image = await Task.detached(priority: .userInitiated) {
                FilmProcessor.thumbnail(at: url, maxPixel: maxPixel)
            }.value
        }
    }
}

// MARK: - Archive list

struct ArchiveView: View {
    @Environment(\.modelContext) private var context

    @Query(filter: #Predicate<FilmRoll> { $0.statusRaw == "developed" },
           sort: \FilmRoll.completedAt, order: .reverse)
    private var rolls: [FilmRoll]

    @State private var rollToDelete: FilmRoll?

    var body: some View {
        NavigationStack {
            Group {
                if rolls.isEmpty {
                    ContentUnavailableView(
                        "Nothing Developed Yet",
                        systemImage: "film.stack",
                        description: Text("Photos appear here after a roll is finished or rewound."))
                } else {
                    List(rolls) { roll in
                        NavigationLink {
                            RollDetailView(roll: roll)
                        } label: {
                            RollRow(roll: roll)
                        }
                        .swipeActions {
                            Button("Delete") { rollToDelete = roll }.tint(.red)
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Lightbox")
            .toolbar {
                NavigationLink {
                    AppIconExportView()
                } label: {
                    Label("App Icon", systemImage: "app.badge")
                }
            }
            .alert("Delete this roll?", isPresented: Binding(get: { rollToDelete != nil },
                                                             set: { if !$0 { rollToDelete = nil } })) {
                Button("Delete", role: .destructive, action: deleteRoll)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its frames and contact sheet are removed from Roll24. Copies saved to Photos are kept.")
            }
        }
    }

    private func deleteRoll() {
        guard let roll = rollToDelete else { return }
        let id = roll.id
        context.delete(roll)
        if (try? context.save()) != nil {
            RollStorage.deleteDirectory(for: id)
        }
        rollToDelete = nil
    }
}

private struct RollRow: View {
    let roll: FilmRoll

    var body: some View {
        HStack(spacing: 14) {
            FileImage(url: roll.contactSheetURL, maxPixel: 400)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .frame(width: 64)
                .clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 4) {
                Text(roll.title).font(.headline)
                Text(roll.stock.badgeLabel)
                    .font(.system(.caption, design: .monospaced).bold())
                    .foregroundStyle(roll.stock.accentColor)
                Text(roll.dateRange).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

// MARK: - Roll detail

private struct LightboxSelection: Identifiable {
    let id: Int
}

struct RollDetailView: View {
    let roll: FilmRoll

    @State private var sheetReady = false
    @State private var lightbox: LightboxSelection?
    @State private var toast: String?
    @State private var isExporting = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)

    private var frameURLs: [URL] {
        roll.sortedExposures.map { roll.directoryURL.appending(path: $0.fileName) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("\(roll.stock.edgePrint)  •  \(roll.dateRange)")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(roll.stock.accentColor)

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(Array(roll.sortedExposures.enumerated()), id: \.element.frameNumber) { index, exposure in
                        Button {
                            lightbox = LightboxSelection(id: index)
                        } label: {
                            VStack(spacing: 3) {
                                Color.black
                                    .aspectRatio(3.0 / 4.0, contentMode: .fit)
                                    .overlay {
                                        FileImage(url: roll.directoryURL.appending(path: exposure.thumbFileName),
                                                  maxPixel: 480)
                                            .scaledToFit()
                                    }
                                Text(String(format: "%02d", exposure.frameNumber))
                                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.orange)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Frame \(exposure.frameNumber)")
                    }
                }

                contactSheetSection
            }
            .padding(10)
        }
        .navigationTitle(roll.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Export", systemImage: "square.and.arrow.up") {
                    if sheetReady {
                        ShareLink("Share Contact Sheet", item: roll.contactSheetURL)
                        Button("Save Contact Sheet to Photos", systemImage: "photo.badge.plus") {
                            run([roll.contactSheetURL], success: "Contact sheet saved")
                        }
                    }
                    Button("Export All \(frameURLs.count) to Photos", systemImage: "square.and.arrow.down.on.square") {
                        run(frameURLs, success: "All frames saved")
                    }
                }
                .disabled(isExporting)
            }
        }
        .task { await ensureContactSheet() }
        .fullScreenCover(item: $lightbox) { selection in
            LightboxView(roll: roll, startIndex: selection.id)
        }
        .modifier(ToastModifier(message: $toast))
    }

    @ViewBuilder
    private var contactSheetSection: some View {
        if sheetReady {
            VStack(spacing: 12) {
                FileImage(url: roll.contactSheetURL, maxPixel: 1500)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                Button {
                    run([roll.contactSheetURL], success: "Contact sheet saved")
                } label: {
                    Label("Save Contact Sheet", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .disabled(isExporting)
                ShareLink(item: roll.contactSheetURL) {
                    Label("Share", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
        } else {
            ProgressView("Printing contact sheet…")
        }
    }

    private func ensureContactSheet() async {
        if FileManager.default.fileExists(atPath: roll.contactSheetURL.path) {
            sheetReady = true
            return
        }
        let input = ContactSheetInput(
            title: roll.title,
            dateRange: roll.dateRange,
            stock: roll.stock,
            frames: roll.sortedExposures.map {
                ContactSheetInput.Frame(number: $0.frameNumber, url: roll.directoryURL.appending(path: $0.fileName))
            },
            outputURL: roll.contactSheetURL)
        sheetReady = await Task.detached(priority: .userInitiated) {
            (try? FilmProcessor.shared.renderContactSheet(input)) != nil
        }.value
        if !sheetReady { toast = "Could not render the contact sheet" }
    }

    private func run(_ urls: [URL], success: String) {
        isExporting = true
        Task {
            await export(urls, success: success) { toast = $0 }
            isExporting = false
        }
    }
}

// MARK: - Lightbox

private struct LightboxView: View {
    let roll: FilmRoll

    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var toast: String?

    init(roll: FilmRoll, startIndex: Int) {
        self.roll = roll
        _index = State(initialValue: startIndex)
    }

    var body: some View {
        let exposures = roll.sortedExposures

        VStack {
            HStack {
                Button("Close", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly)
                Spacer()
                if exposures.indices.contains(index) {
                    Text(String(format: "▸ %02d  %@", exposures[index].frameNumber, roll.stock.badgeLabel))
                        .font(.system(.footnote, design: .monospaced).bold())
                        .foregroundStyle(.orange)
                }
                Spacer()
                if exposures.indices.contains(index) {
                    ShareLink(item: url(for: exposures[index])) {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
            }
            .padding()

            TabView(selection: $index) {
                ForEach(Array(exposures.enumerated()), id: \.element.frameNumber) { offset, exposure in
                    FileImage(url: url(for: exposure), maxPixel: 2400)
                        .scaledToFit()
                        .tag(offset)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                guard exposures.indices.contains(index) else { return }
                let file = url(for: exposures[index])
                Task { await export([file], success: "Frame saved") { toast = $0 } }
            }
            .buttonStyle(.bordered)
            .padding()
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .modifier(ToastModifier(message: $toast))
    }

    private func url(for exposure: FilmExposure) -> URL {
        roll.directoryURL.appending(path: exposure.fileName)
    }
}
