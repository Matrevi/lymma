import SwiftUI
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
    @Test func builtInDemoOnlyAcceptsItsOwnLogin() async {
        let account = PhoneAccount()
        var form = AccountDraft(email: " Jason ", password: "123450")
        #expect(await account.submit(form) == .credentials)
        #expect(account.isGuest)
        form.password = "123456"
        form.registering = true
        #expect(await account.submit(form) == .email)
        form.registering = false
        #expect(await account.submit(form) == nil)
        #expect(account.identity == .demo && !account.showBanner)
        account.signOut()
        #expect(account.isGuest && account.showBanner)
        form.email = "jason"
        #expect(await PhoneAccount().submit(form) == nil)
        form.email = "jason@example.org"
        #expect(await account.submit(form) == .credentials)
    }

    @Test func demoDataIsDisposableAndSeparate() async throws {
        let guest = FrontendSession()
        guest.food.drink(250)
        let now = Date.now
        let demo = PhoneContent.demo(preferences: guest.preferences, now: now)
        let interval = DateInterval(start: .distantPast, end: now)
        let history = try await demo.journal.sets(in: interval)
        let titles = Set(history.map { Exercise.recordTitle(for: $0.draft.exerciseID) })
        #expect(titles.count > 5 && !titles.contains("本机训练"))
        #expect(demo.session.nickname == "Jason" && !demo.space.signature.isEmpty)
        #expect(demo.session.food.total.kcal == 926 && demo.session.food.water == 1250)
        #expect(demo.session.energy.value(on: now) == 335 && demo.session.hasGoals)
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

    @Test func guestRegistrationSignOutAndReentry() async {
        let account = PhoneAccount()
        #expect(account.showBanner)
        var form = AccountDraft(registering: false, email: "runner@example.org", password: "TrailPass1")
        #expect(await account.submit(form) == .credentials)
        #expect(account.isGuest)
        form.registering = true
        form.confirmation = form.password
        #expect(await account.submit(form) == nil)
        #expect(account.identity == .email(form.address) && !account.showBanner)
        account.signOut()
        #expect(account.showBanner)
        account.bannerDismissed = true
        #expect(await account.submit(form) == .existing)
        form.registering = false
        form.password = "TrailPass2"
        #expect(await account.submit(form) == .credentials)
        #expect(account.isGuest)
        form.password = "TrailPass1"
        #expect(await account.submit(form) == nil)
        account.signOut()
        #expect(!account.showBanner)
        #expect(await PhoneAccount().submit(form) == .credentials)
    }

    @Test func cancellationCannotCreateAnAccount() async {
        let account = PhoneAccount()
        let form = AccountDraft(registering: true, email: "a@example.org", password: "TestRun9", confirmation: "TestRun9")
        let attempt = Task { await account.submit(form) }
        attempt.cancel()
        _ = await attempt.value
        #expect(account.isGuest)
        #expect(await account.submit(form) == nil)
    }
    #endif
}
