import SwiftData
import SwiftUI

@main
struct MonkeyWriteHomeApp: App {
    var body: some Scene {
        WindowGroup {
            HomeView()
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
        // Finished results, for personal bests (see `ResultStore`).
        .modelContainer(for: SavedResult.self)
    }
}
