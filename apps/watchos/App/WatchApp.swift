import SwiftUI

@main
struct WatchApp: App {
    private let timer = ForegroundTimer()

    var body: some Scene {
        WindowGroup { WorkoutView(training: timer) }
    }
}
