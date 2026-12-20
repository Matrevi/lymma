import SwiftUI
import Synchronization
import Testing
@testable import LymmaPhone

@Suite @MainActor struct PhoneAccessTests {
    @Test func coldOnlyAndWarmResume() {
        let launch = PhoneLaunch()
        launch.update(.background, scheme: .light, reduceMotion: false)
        #expect(launch.stage == .waiting)
        launch.update(.active, scheme: .dark, reduceMotion: false)
        #expect(launch.stage == .playing(.dark))
        launch.update(.inactive, scheme: .light, reduceMotion: false)
        launch.update(.active, scheme: .light, reduceMotion: false)
        #expect(launch.stage == .playing(.dark))
        launch.update(.background, scheme: .light, reduceMotion: false)
        launch.update(.active, scheme: .dark, reduceMotion: false)
        #expect(launch.stage == .finished)
    }

    @Test func skipFinishAndMotionAreFinal() {
        for reduce in [false, true] {
            let launch = PhoneLaunch()
            launch.update(.active, scheme: .light, reduceMotion: reduce)
            #expect(launch.stage == (reduce ? .finished : .playing(.light)))
            launch.finish()
            launch.finish()
            launch.update(.active, scheme: .dark, reduceMotion: false)
            #expect(launch.stage == .finished)
        }
        let launch = PhoneLaunch()
        launch.update(.active, scheme: .dark, reduceMotion: false)
        launch.update(.active, scheme: .dark, reduceMotion: true)
        #expect(launch.stage == .finished)
    }

    @Test func bothWatchClipsArePackaged() throws {
        for (scheme, bytes) in [(ColorScheme.light, 184185), (.dark, 176137)] {
            let url = try #require(PhoneLaunch.movie(scheme))
            #expect(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == bytes)
        }
    }

    @Test func registrationValidatesFields() {
        var form = AccountDraft(registering: true, email: "wrong", password: "123", confirmation: "")
        #expect(form.issue == .email)
        form.email = "  Runner@Example.org "
        #expect(form.address == "runner@example.org")
        #expect(form.issue == .shortPassword)
        form.password = "Track-194"
        #expect(form.issue == .confirmation)
        form.confirmation = form.password
        #expect(form.issue == nil)
        form.switchMode()
        #expect(!form.registering && form.password.isEmpty && form.confirmation.isEmpty)
        #expect(form.address == "runner@example.org")
        #expect(form.issue == .password)
    }

    #if DEBUG
    @Test func builtInAccountKeepsItsLocalJournalAfterSigningInAgain() async throws {
        let fixture = LoginFixture()
        let account = await fixture.open()
        var form = AccountDraft(email: " Jason ", password: "123450")
        #expect(await account.submit(form) == .credentials)
        #expect(account.state == .signedOut)
        form.password = "123456"
        form.registering = true
        #expect(await account.submit(form) == .email)
        form.registering = false
        #expect(await account.submit(form) == nil)
        #expect(account.identity == .demo)
        let first = try #require(account.session)
        defer { fixture.removeContent(first.accountID) }
        let content = PhoneData.device.content(for: first)
        let runtime = try #require(content.runtime)
        #expect(content.cameraCounter === runtime.counter)
        #expect(runtime.phoneLink != nil)
        #expect((content.journal as? LocalJournal) === runtime.journal)
        #expect(!content.session.previewContent && content.session.nickname == "Jason")
        #expect(content.session.posts(in: .recommended).count == 10)
        #expect(TrainingCircle.browsable.count == 4)
        for circle in TrainingCircle.browsable {
            #expect(content.session.posts(in: .circle(circle)).count >= 8)
        }
        #expect(content.session.posts.allSatisfy { !$0.author.isLocal })
        #expect(content.session.posts(in: .following).count == 32)
        #expect(content.session.followedAuthors.count == 9 && content.session.joinedCircles.count == 3)
        #expect(content.session.profileBadges(live: .empty).earnedCount == 7)
        #expect(content.session.profileDays.count == 121)
        let inbox = content.session.communityChat
        #expect(inbox.conversations.count == 8 && inbox.pendingCount == 5 && inbox.hasStrangerAlert)
        let friend = try #require(inbox.conversations.first)
        #expect(friend.unread == 2)
        inbox.markRead(friend.id)
        inbox.markSeen()
        let invite = try #require(inbox.requests.first)
        let other = try #require(inbox.requests.last)
        inbox.accept(invite.id)
        inbox.accept(invite.id)
        inbox.decline(other.id)
        #expect(inbox.conversations.count == 9 && inbox.pendingCount == 3)
        content.session.followedAuthors.removeAll()
        content.session.joinedCircles.remove(.running)
        #expect(content.session.conversation.messages.isEmpty)
        #expect(content.session.food.water == 0 && content.session.food.total.kcal == 0)
        #expect(!content.session.hasGoals && content.session.additionalEnergy(on: .now) == nil)
        let range = DateInterval(start: .distantPast, end: .distantFuture)
        #expect(try await content.journal.sets(in: range).isEmpty)
        let draft = historicalSetDraft("bodyweight-squat")
        _ = try await content.journal.confirm(draft, reps: 3, expectedRevision: 0)
        #expect(await fixture.open().session == first)
        await account.signOut()
        #expect(account.state == .signedOut)
        form.email = "jason"
        #expect(await account.submit(form) == nil)
        let second = try #require(account.session)
        #expect(first.accountID == second.accountID && first.id != second.id)
        let restored = PhoneData.device.content(for: second)
        let history = try await restored.journal.sets(in: range)
        #expect(history.map(\.draft.setID) == [draft.setID])
        #expect(restored.session.posts(in: .recommended).count == 10)
        #expect(restored.session.posts(in: .following).isEmpty)
        #expect(restored.session.joinedCircles == [.cycling, .strength])
        #expect(restored.session.profileDays == content.session.profileDays)
        let reopened = restored.session.communityChat
        #expect(!reopened.hasStrangerAlert && reopened.pendingCount == 3)
        #expect(reopened.conversations.count == 9 && reopened.conversations.first?.person == invite.person)
        #expect(reopened.conversations.first { $0.person == friend.person }?.unread == 0)
        #expect(reopened.requests.last?.status == .declined)
        #expect(PhoneData.isolated(UUID(), preview: true).content(for: second).runtime == nil)
        await account.signOut()
        form.email = "jason@example.org"
        #expect(await account.submit(form) == .credentials)
        #expect(await account.submit(fixture.registration) == nil)
        let regular = try #require(account.session)
        defer { fixture.removeContent(regular.accountID) }
        #expect(regular.accountID != first.accountID)
        let separate = PhoneData.device.content(for: regular)
        #expect(try await separate.journal.sets(in: range).isEmpty)
        #expect(separate.session.communityChat.conversations.isEmpty && separate.session.communityChat.requests.isEmpty)
        #expect(separate.session.followedAuthors.isEmpty && separate.session.joinedCircles.isEmpty)
        #expect(separate.session.profileDays.isEmpty && separate.session.profileBadges(live: nil).earned.isEmpty)
    }

    @Test func existingJasonSessionAdoptsItsDeviceAccountWithoutSigningOut() async throws {
        let vault = TestVault()
        let store = LocalSignIn(vault: vault)
        let old = PhoneSession(id: UUID(), identity: .demo, accountID: UUID(), issued: .now)
        try vault.write(JSONEncoder().encode(old), key: LocalSignIn.sessionKey, replacing: true)
        #expect(try await store.restore(marker: UUID(), now: .now) == nil)
        #expect(try await store.restore(marker: old.id, now: .now) == old)
        let restored = try await LocalSignIn(vault: vault).restore(marker: old.id, now: .now)
        #expect(restored?.accountID == old.accountID)
        let cloud = PhoneData.resolvedCloudConfiguration(for: .demo)
        #expect(cloud.communityBaseURL == nil && cloud.inferenceBaseURL == nil)
        let isolated = PhoneData.isolated(UUID(), preview: false).content(for: old)
        #expect(isolated.runtime == nil && isolated.cameraCounter == nil)
        #expect(isolated.session.previewContent)
    }

    @Test func demoDataIsDisposableAndSeparate() async throws {
        let guest = FrontendSession()
        guest.food.drink(250)
        let now = Date.now
        let demo = PhoneContent.demo(preferences: guest.preferences, now: now)
        let interval = DateInterval(start: .distantPast, end: now)
        #expect(demo.runtime == nil)
        let history = try await demo.journal.sets(in: interval)
        let titles = Set(history.map { Exercise.recordTitle(for: $0.draft.exerciseID) })
        #expect(titles.count > 5 && !titles.contains("本机训练"))
        #expect(demo.session.nickname == "Jason" && !demo.space.signature.isEmpty)
        #expect(demo.session.food.total.kcal == 926 && demo.session.food.water == 1250)
        let demoDay = HealthDiary(today: now, session: demo.session, records: history).day(now)
        #expect(demoDay.energy == 335 && demo.session.hasGoals)
        #expect(!demo.session.joinedCircles.isEmpty && !demo.session.followedAuthors.isEmpty)
        let entry = try #require(history.first)
        try await demo.journal.delete(setID: entry.draft.setID, expectedRevision: entry.revision)
        #expect(try await demo.journal.sets(in: interval).count == history.count - 1)
        demo.session.food.drink(250)
        #expect(guest.food.water == 250 && guest.nickname.isEmpty)
        let reset = PhoneContent.demo(preferences: guest.preferences, now: now)
        #expect(reset.session.food.water == 1250)
        #expect(try await reset.journal.sets(in: interval).count == history.count)
    }

    #endif

    @Test func registrationRelaunchSignOutAndReentry() async throws {
        let fixture = LoginFixture()
        var account = await fixture.open()
        #expect(account.state == .signedOut)
        var form = AccountDraft(email: "Runner@example.org", password: "TrailPass1")
        #expect(await account.submit(form) == .credentials)
        form.registering = true
        form.confirmation = form.password
        #expect(await account.submit(form) == nil)
        let session = try #require(account.session)
        #expect(session.identity == .email(form.address))
        #expect(fixture.vault.items.withLock { $0.data.values.allSatisfy { $0.range(of: Data(form.password.utf8)) == nil } })
        account = await fixture.open()
        #expect(account.session == session)
        account.presenting = true
        await account.signOut()
        #expect(!account.presenting && account.state == .signedOut)
        account = await fixture.open()
        #expect(account.state == .signedOut)
        #expect(await account.submit(form) == .existing)
        form.registering = false
        form.password = "TrailPass2"
        #expect(await account.submit(form) == .credentials)
        #expect(account.state == .signedOut)
        form.password = "TrailPass1"
        #expect(await account.submit(form) == nil)
        #expect(account.session?.accountID == session.accountID)
        #expect(account.session?.id != session.id)
    }

    @Test func cancellationCannotCreateAnAccount() async {
        let fixture = LoginFixture()
        let account = await fixture.open()
        let form = AccountDraft(registering: true, email: "a@example.org", password: "TestRun9", confirmation: "TestRun9")
        let attempt = Task { await account.submit(form) }
        attempt.cancel()
        _ = await attempt.value
        #expect(account.state == .signedOut)
        #expect(await account.submit(form) == nil)
    }

    @Test func expiredOrFutureSessionsCannotOpenTheApp() async throws {
        let fixture = LoginFixture()
        let account = await fixture.open()
        #expect(await account.submit(fixture.registration) == nil)
        let session = try #require(account.session)
        #expect(session.isValid(at: session.issued))
        #expect(!session.isValid(at: session.issued.addingTimeInterval(-1)))
        let before = await fixture.open(now: session.expires.addingTimeInterval(-1))
        #expect(before.session == session)
        await before.expireIfNeeded(now: session.expires)
        #expect(before.state == .signedOut)
        let expired = await fixture.open()
        #expect(expired.state == .signedOut)
        var form = fixture.registration
        form.registering = false
        #expect(await expired.submit(form) == nil)
        let next = try #require(expired.session)
        let late = await fixture.open(now: next.expires)
        #expect(late.state == .signedOut)
    }

    @Test func lostMarkerOrCorruptRecordCannotRestore() async throws {
        let fixture = LoginFixture()
        let account = await fixture.open()
        #expect(await account.submit(fixture.registration) == nil)
        let session = try #require(account.session)
        let reinstall = LoginFixture(vault: fixture.vault)
        #expect(await reinstall.open().state == .signedOut)
        let unrelated = PhoneSession(id: session.id, identity: session.identity, accountID: UUID(), issued: .now)
        try fixture.vault.write(JSONEncoder().encode(unrelated), key: LocalSignIn.sessionKey, replacing: true)
        #expect(await fixture.open().state == .signedOut)
        await account.signOut()
        var login = fixture.registration
        login.registering = false
        #expect(await account.submit(login) == nil)
        try fixture.vault.write(Data("invalid".utf8), key: LocalSignIn.sessionKey, replacing: true)
        #expect(await fixture.open().state == .signedOut)
    }

    @Test func keychainFailureDoesNotExposeOrReviveAnAccount() async throws {
        let fixture = LoginFixture()
        let account = await fixture.open()
        fixture.vault.items.withLock { $0.failWrite = true }
        #expect(await account.submit(fixture.registration) == .unavailable)
        #expect(account.state == .signedOut)
        fixture.vault.items.withLock { $0.failWrite = false }
        #expect(await account.submit(fixture.registration) == nil)
        fixture.vault.items.withLock { $0.failRead = true }
        let locked = await fixture.open()
        #expect(locked.state == .unavailable && locked.identity == nil)
        fixture.vault.items.withLock { $0.failRead = false }
        await locked.restore()
        #expect(locked.identity == account.identity)
        fixture.vault.items.withLock { $0.failDelete = true }
        await locked.signOut()
        #expect(try fixture.vault.read(LocalSignIn.sessionKey) != nil)
        #expect(await fixture.open().state == .signedOut)
    }

    @Test func simultaneousRegistrationCommitsOnce() async {
        let fixture = LoginFixture()
        let account = await fixture.open()
        let first = Task { await account.submit(fixture.registration) }
        let second = Task { await account.submit(fixture.registration) }
        let attempts = await [first.value, second.value]
        #expect(attempts.filter { $0 == nil }.count == 1)
        #expect(await fixture.open().identity == .email(fixture.registration.address))
    }

    @Test func differentAccountsHaveSeparateDeviceContent() async throws {
        let fixture = LoginFixture()
        let account = await fixture.open()
        var form = fixture.registration
        #expect(await account.submit(form) == nil)
        let first = try #require(account.session)
        defer { fixture.removeContent(first.accountID) }
        let content = PhoneData.device.content(for: first)
        let runtime = try #require(content.runtime)
        #expect((content.journal as? LocalJournal) === runtime.journal)
        #expect(PhoneData.isolated(UUID(), preview: true).content(for: first).runtime == nil)
        #expect(PhoneData.review.content(for: first).runtime == nil)
        try content.space.setSignature("第一位跑者")
        content.session.preferences.startup = .health
        let draft = historicalSetDraft("bodyweight-squat")
        _ = try await content.journal.confirm(draft, reps: 8, expectedRevision: 0)
        await account.signOut()
        form.email = "second@example.org"
        #expect(await account.submit(form) == nil)
        let second = try #require(account.session)
        defer { fixture.removeContent(second.accountID) }
        let separate = PhoneData.device.content(for: second)
        let range = DateInterval(start: .distantPast, end: .distantFuture)
        let other = try #require(separate.runtime)
        #expect(other.journal !== runtime.journal)
        #expect(other.watchStore !== runtime.watchStore)
        #expect(try await other.journal.sets(in: range).isEmpty)
        #expect(separate.space.signature.isEmpty && separate.session.preferences.startup == .home)
        #expect(try await separate.journal.sets(in: range).isEmpty)
        let restored = PhoneData.device.content(for: first)
        #expect(restored.space.signature == "第一位跑者" && restored.session.preferences.startup == .health)
        #expect(try await restored.journal.sets(in: range).count == 1)
    }
}

private final class TestVault: AccountVault {
    struct Storage {
        var data = [String: Data]()
        var failRead = false
        var failWrite = false
        var failDelete = false
    }
    let items = Mutex(Storage())

    func read(_ key: String) throws -> Data? {
        try items.withLock {
            if $0.failRead { throw AccountIssue.unavailable }
            return $0.data[key]
        }
    }

    func write(_ data: Data, key: String, replacing: Bool) throws {
        try items.withLock {
            if $0.failWrite { throw AccountIssue.unavailable }
            if !replacing && $0.data[key] != nil { throw AccountIssue.existing }
            $0.data[key] = data
        }
    }

    func remove(_ key: String) throws {
        try items.withLock {
            if $0.failDelete { throw AccountIssue.unavailable }
            $0.data[key] = nil
        }
    }
}

@MainActor private final class LoginFixture {
    let name = "lymma.session.tests." + UUID().uuidString
    let registration = AccountDraft(registering: true, email: "one@example.org",
                                    password: "Sample123", confirmation: "Sample123")
    let vault: TestVault
    init(vault: TestVault = TestVault()) { self.vault = vault }
    deinit { UserDefaults.standard.removePersistentDomain(forName: name) }

    func open(now: Date = .now) async -> PhoneAccount {
        let account = PhoneAccount(vault: vault, defaults: UserDefaults(suiteName: name)!)
        await account.restore(now: now)
        return account
    }

    func removeContent(_ id: UUID) {
        let folder = URL.applicationSupportDirectory.appending(path: "Accounts").appending(path: id.uuidString)
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: "lymma.account." + id.uuidString)
    }
}
