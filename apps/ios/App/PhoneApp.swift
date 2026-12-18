import SwiftUI

@main
struct PhoneApp: App {
    private let journal: any PhoneJournal

    init() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-test-review") {
            journal = JournalStub()
            return
        }
        if let index = args.firstIndex(of: "-test-journal"), index + 1 < args.count,
           let id = UUID(uuidString: args[index + 1]) {
            journal = LocalJournal(folder: URL.temporaryDirectory.appending(path: id.uuidString))
            return
        }
        #endif
        journal = LocalJournal()
    }

    var body: some Scene {
        WindowGroup { PhoneRoot(journal: journal) }
    }
}
