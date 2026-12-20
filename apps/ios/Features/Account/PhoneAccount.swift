import Foundation

enum AccountIssue: String, Error {
    case email = "请输入有效的邮箱地址"
    case password = "请输入密码"
    case shortPassword = "密码至少需要 8 位"
    case confirmation = "两次输入的密码不一致"
    case existing = "此邮箱已注册，请直接登录"
    case credentials = "账号或密码不正确"
    case unavailable = "暂时无法访问钥匙串，请解锁 iPhone 后重试。"
}

enum PhoneIdentity: Equatable, Codable, Sendable {
    case email(String)
    #if DEBUG
    case demo
    #endif

    var isBuiltIn: Bool {
        #if DEBUG
        self == .demo
        #else
        false
        #endif
    }

    var name: String {
        switch self {
        case .email(let address): address
        #if DEBUG
        case .demo: "Jason"
        #endif
        }
    }
}

struct AccountDraft: Equatable {
    var registering = false
    var email = ""
    var password = ""
    var confirmation = ""

    var address: String { email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    #if DEBUG
    var usesDemo: Bool { !registering && address == PhoneIdentity.demo.name.lowercased() }
    #endif

    var issue: AccountIssue? {
        #if DEBUG
        if usesDemo { return password.isEmpty ? .password : nil }
        #endif
        guard Self.validEmail(address) else { return .email }
        if password.isEmpty { return .password }
        if registering, password.count < 8 { return .shortPassword }
        if registering, confirmation != password { return .confirmation }
        return nil
    }

    static func validEmail(_ address: String) -> Bool {
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && !address.contains(where: \.isWhitespace)
            && parts[1].contains(".") && !parts[1].hasPrefix(".") && !parts[1].hasSuffix(".")
            && !address.contains("..")
    }

    mutating func clearPasswords() {
        password = ""
        confirmation = ""
    }

    mutating func switchMode() {
        registering.toggle()
        clearPasswords()
    }
}

@MainActor @Observable
final class PhoneAccount {
    enum State: Equatable {
        case checking, unavailable, signedOut, signedIn(PhoneSession)
    }

    private(set) var state: State = .checking
    var presenting = false
    private let store: LocalSignIn
    private let defaults: UserDefaults
    private static let markerKey = "lymma.loginGeneration.v1"
    private var busy = false
    @ObservationIgnored weak var currentConversation: MochiConversation?
    @ObservationIgnored private var watchRuntime: PhoneWatchRuntime?

    func startWatch(_ runtime: PhoneWatchRuntime, for sessionID: UUID) async {
        guard session?.id == sessionID, watchRuntime == nil else { return }
        watchRuntime = runtime
        await runtime.start()
    }

    init(vault: any AccountVault = AccountKeychain(service: "lymma.phone.local.v1"),
         defaults: UserDefaults = .standard) {
        store = LocalSignIn(vault: vault)
        self.defaults = defaults
    }

    var session: PhoneSession? {
        if case .signedIn(let session) = state { return session }
        return nil
    }

    var identity: PhoneIdentity? { session?.identity }

    func restore(now: Date = .now) async {
        guard !busy, state == .checking || state == .unavailable else { return }
        guard let value = defaults.string(forKey: Self.markerKey), let marker = UUID(uuidString: value) else {
            state = .signedOut
            return
        }
        busy = true
        defer { busy = false }
        state = .checking
        do {
            if let current = try await store.restore(marker: marker, now: now) {
                state = .signedIn(current)
            } else {
                await clearSession()
            }
        } catch {
            state = .unavailable
        }
    }

    func submit(_ form: AccountDraft) async -> AccountIssue? {
        guard !busy, state == .signedOut else { return .unavailable }
        busy = true
        defer { busy = false }
        do {
            let current = try await store.authenticate(form)
            guard !Task.isCancelled else {
                await store.cancel(current, registered: form.registering)
                return .unavailable
            }
            defaults.set(current.id.uuidString, forKey: Self.markerKey)
            state = .signedIn(current)
            return nil
        } catch let issue as AccountIssue {
            return issue
        } catch {
            return .unavailable
        }
    }

    func expireIfNeeded(now: Date = .now) async {
        if let session, !session.isValid(at: now) { await signOut() }
    }

    func signOut() async {
        guard !busy, session != nil else { return }
        busy = true
        defer { busy = false }
        await clearSession()
    }

    private func clearSession() async {
        if let id = session?.accountID { MochiReminderLink.cancel(id) }
        currentConversation?.endService()
        currentConversation = nil
        defaults.removeObject(forKey: Self.markerKey)
        presenting = false
        state = .checking
        await watchRuntime?.stop()
        watchRuntime = nil
        await store.discardSession()
        state = .signedOut
    }

    #if DEBUG
    func useIsolatedFixture(_ id: UUID) {
        state = .signedIn(PhoneSession(id: UUID(), identity: .email("runner@example.org"),
                                       accountID: id, issued: .now))
    }
    #endif
}
