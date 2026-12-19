import SwiftUI

@main
struct PhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var foregroundSyncTask: Task<Void, Never>?
    private let journal: any PhoneJournal
    private let watchLink = PhoneConnectivityAdapter.shared
    private let isUITestIsolated: Bool

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-review") {
            journal = JournalStub()
            isUITestIsolated = true
            return
        }
        if let index = args.firstIndex(of: "-test-journal"), index + 1 < args.count,
           let id = UUID(uuidString: args[index + 1]) {
            journal = LocalJournal(folder: URL.temporaryDirectory.appending(path: id.uuidString))
            isUITestIsolated = true
            return
        }
        #endif
        journal = LocalJournal()
        isUITestIsolated = false
        let link = watchLink
        Task {
            await link.activate()
        }
    }

    var body: some Scene {
        WindowGroup {
            PhoneRoot(journal: journal, watchLink: isUITestIsolated ? nil : watchLink)
                .onChange(of: scenePhase, initial: true) { _, phase in
                    guard !isUITestIsolated else { return }
                    let link = watchLink
                    let isActive = (phase == .active)
                    let generation = link.updateForegroundGateImmediately(isActive)
                    foregroundSyncTask?.cancel()
                    foregroundSyncTask = Task {
                        guard !Task.isCancelled else { return }
                        await link.setForegroundActive(isActive, generation: generation)
                    }
                }
        }
    }
}
