import SwiftData
import SwiftUI

@main
struct Roll24App: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [FilmRoll.self, FilmExposure.self])
    }
}
