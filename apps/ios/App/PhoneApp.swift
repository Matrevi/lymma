import SwiftUI

@main
struct PhoneApp: App {
    private let journal: any PhoneJournal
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
            preferences = nil
            return
        }
        if let index = args.firstIndex(of: "-test-journal"), index + 1 < args.count,
           let id = UUID(uuidString: args[index + 1]) {
            if !args.contains("-test-brand-launch") { sequence.finish() }
            previewContent = args.contains("-preview-content")
            journal = LocalJournal(folder: URL.temporaryDirectory.appending(path: id.uuidString))
            preferences = nil
            return
        }
        #endif
        journal = LocalJournal()
        preferences = .standard
    }

    var body: some Scene {
        WindowGroup {
            PhoneEntry(launch: launch, appearance: PhonePreferences.load(from: preferences).appearance) { ready in
                PhoneRoot(journal: journal, preferences: preferences, account: account,
                          ready: ready, previewContent: previewContent)
            }
        }
    }
}
