import SwiftData
import SwiftUI

struct ContentView: View {
    private enum AppTab: Hashable { case camera, archive }

    @Environment(\.modelContext) private var context
    @State private var camera = FilmCameraManager()
    @State private var tab: AppTab = .camera

    var body: some View {
        TabView(selection: $tab) {
            ViewfinderView(camera: camera, isVisible: tab == .camera)
                .tabItem { Label("Camera", systemImage: "camera.fill") }
                .tag(AppTab.camera)
            ArchiveView()
                .tabItem { Label("Archive", systemImage: "square.grid.3x3.fill") }
                .tag(AppTab.archive)
        }
        .tint(.orange)
        .overlay {
            if camera.isDeveloping {
                DevelopingOverlay().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: camera.isDeveloping)
        .onChange(of: camera.developedRollID) { _, id in
            if id != nil { tab = .archive }
        }
        .task { await camera.resumeInterruptedDevelopment(context: context) }
        .preferredColorScheme(.dark)
    }
}
