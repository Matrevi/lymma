import SwiftUI

@main
struct PhoneApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var foregroundSyncTask: Task<Void, Never>?
    private let journal: any PhoneJournal
    private let watchLink = PhoneConnectivityAdapter.shared
    private let isUITestIsolated: Bool
    private let preferences: UserDefaults?
    private var previewContent = false
    @State private var launch: PhoneLaunch
    @State private var account = PhoneAccount()

    init() {
        let sequence = PhoneLaunch()
        _launch = State(initialValue: sequence)
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-review") {
            sequence.finish()
            journal = JournalStub()
            isUITestIsolated = true
            preferences = nil
            return
        }
        if let index = args.firstIndex(of: "-test-journal"), index + 1 < args.count,
           let id = UUID(uuidString: args[index + 1]) {
            if !args.contains("-test-brand-launch") { sequence.finish() }
            previewContent = args.contains("-preview-content")
            journal = LocalJournal(folder: URL.temporaryDirectory.appending(path: id.uuidString))
            isUITestIsolated = true
            preferences = nil
            return
        }
        #endif
        journal = LocalJournal()
        isUITestIsolated = false
        let link = watchLink
        Task {
            await link.activate()
        }
        preferences = .standard
    }

    var body: some Scene {
        WindowGroup {
            PhoneEntry(launch: launch, appearance: PhonePreferences.load(from: preferences).appearance) { ready in
                PhoneRoot(journal: journal, preferences: preferences, account: account,
                          ready: ready, previewContent: previewContent,
                          watchLink: isUITestIsolated ? nil : watchLink)
            }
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
