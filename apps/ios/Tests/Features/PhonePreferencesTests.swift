import Foundation
import Testing
@testable import LymmaPhone

@MainActor @Test func phonePreferencesRoundTripWithoutChangingTrainingOrDietFilter() throws {
    let id = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    let session = FrontendSession(defaults: store)
    #expect(session.preferences == PhonePreferences())
    var goals = session.goals
    goals.calories = 675
    session.saveGoals(goals)
    session.excludeSoy = true
    session.preferences = PhonePreferences(startup: .exercise, haptics: false, appearance: .dark,
                                           weather: false, character: false, frontCamera: true,
                                           startMuted: true, servings: 4, community: .friends, singleColumn: true)
    let restored = FrontendSession(defaults: store)
    #expect(restored.preferences == session.preferences)
    #expect(!restored.excludeSoy)
    session.preferences = PhonePreferences()
    #expect(session.excludeSoy)
    let reset = FrontendSession(defaults: store)
    #expect(reset.goals == goals)
    #expect(reset.preferences == PhonePreferences())
}

@MainActor @Test func invalidPhonePreferencesUseDefaults() throws {
    let id = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    for size in [0, 7] {
        let invalid = PhonePreferences(appearance: .dark, servings: size)
        store.set(try JSONEncoder().encode(invalid), forKey: PhonePreferences.key)
        #expect(FrontendSession(defaults: store).preferences == PhonePreferences())
    }
    store.set(Data("broken".utf8), forKey: PhonePreferences.key)
    #expect(FrontendSession(defaults: store).preferences == PhonePreferences())
    let isolated = FrontendSession()
    isolated.preferences.startup = .profile
    #expect(FrontendSession().preferences.startup == .home)
}
