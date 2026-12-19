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
    session.preferences = PhonePreferences(startup: .health, haptics: false, appearance: .dark,
                                           weather: false, character: false, frontCamera: true,
                                           startMuted: true, servings: 4, community: .circles, singleColumn: true)
    let restored = FrontendSession(defaults: store)
    #expect(restored.preferences == session.preferences)
    #expect(!restored.excludeSoy)
    session.preferences = PhonePreferences()
    #expect(session.excludeSoy)
    let reset = FrontendSession(defaults: store)
    #expect(reset.goals == goals)
    #expect(reset.preferences == PhonePreferences())
}

@MainActor @Test func communityDefaultsMigrateWithoutResettingOtherSettings() throws {
    let id = UUID().uuidString
    let store = try #require(UserDefaults(suiteName: id))
    defer { store.removePersistentDomain(forName: id) }
    #expect(PhonePreferences().community == .recommended)
    for (key, scope) in [("好友", CommunityScope.following), ("社区", .recommended)] {
        let preferences = PhonePreferences(startup: .community, appearance: .dark, community: scope, singleColumn: true)
        let data = try JSONEncoder().encode(preferences)
        let encoded = String(decoding: data, as: UTF8.self)
        #expect(encoded.contains(scope.rawValue))
        let legacy = encoded.replacingOccurrences(of: scope.rawValue, with: key)
        store.set(Data(legacy.utf8), forKey: PhonePreferences.key)
        #expect(FrontendSession(defaults: store).preferences == preferences)
    }
    #expect(throws: DecodingError.self) {
        try JSONDecoder().decode(CommunityScope.self, from: Data("\"未知\"".utf8))
    }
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
    isolated.preferences.startup = .community
    #expect(FrontendSession().preferences.startup == .home)
}

@Test func legacyStartupKeepsUnrelatedPreferences() throws {
    let original = PhonePreferences(haptics: false, appearance: .dark, servings: 3, community: .circles)
    let json = String(decoding: try JSONEncoder().encode(original), as: UTF8.self)
    let destinations: [String: PhonePage] = ["home": .home, "exercise": .health, "nutrition": .health,
                                             "community": .community, "profile": .community]
    for (old, page) in destinations {
        var expected = original
        expected.startup = page
        let legacy = Data(json.replacingOccurrences(of: "\"home\"", with: "\"\(old)\"").utf8)
        #expect(try JSONDecoder().decode(PhonePreferences.self, from: legacy) == expected)
    }
}
