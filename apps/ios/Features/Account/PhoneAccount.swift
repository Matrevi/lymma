import Foundation
#if DEBUG
import CommonCrypto
#endif

enum AccountIssue: String {
    case email = "请输入有效的邮箱地址"
    case password = "请输入密码"
    case shortPassword = "密码至少需要 8 位"
    case confirmation = "两次输入的密码不一致"
    case existing = "此邮箱已注册，请直接登录"
    case credentials = "账号或密码不正确"
    case unavailable = "账号服务暂未开放，你仍可使用本机功能。"
}

enum PhoneIdentity: Equatable {
    case email(String)
    #if DEBUG
    case demo
    #endif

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
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !address.contains(where: \.isWhitespace),
              parts[1].contains("."), !parts[1].hasPrefix("."), !parts[1].hasSuffix("."),
              !address.contains("..") else { return .email }
        if password.isEmpty { return .password }
        if registering, password.count < 8 { return .shortPassword }
        if registering, confirmation != password { return .confirmation }
        return nil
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
    private(set) var identity: PhoneIdentity?
    var presenting = false
    var bannerDismissed = false
    var isGuest: Bool { identity == nil }
    var showBanner: Bool { isGuest && !bannerDismissed }

    #if DEBUG
    @ObservationIgnored private var accounts: [String: TemporaryAccount] = [:]
    #endif

    func signOut() { identity = nil }

    /// 仅校验本地调试身份，不接管本机训练或授予任何服务权限。
    func submit(_ form: AccountDraft) async -> AccountIssue? {
        if let issue = form.issue { return issue }
        #if DEBUG
        let email = form.address
        let existing = form.usesDemo ? TemporaryAccount.demo : accounts[email]
        if form.registering, existing != nil { return .existing }
        if !form.registering, existing == nil { return .credentials }
        let salt = existing?.salt ?? (0..<16).map { _ in UInt8.random(in: .min ... .max) }
        guard !Task.isCancelled,
              let attempt = await TemporaryAccount.derive(form.password, salt: salt),
              !Task.isCancelled else { return .unavailable }
        if form.registering {
            guard accounts[email] == nil else { return .existing }
            accounts[email] = attempt
        } else if existing?.verifier != attempt.verifier {
            return .credentials
        }
        identity = form.usesDemo ? .demo : .email(email)
        return nil
        #else
        return .unavailable
        #endif
    }
}

#if DEBUG
private struct TemporaryAccount: Sendable {
    let salt: [UInt8]
    let verifier: [UInt8]

    // 公开体验账号的固定测试向量，只在 Debug 中使用，与临时邮箱账号走同一校验流程。
    static let demo = Self(
        salt: Array("lymma-demo-ios-1".utf8),
        verifier: [115, 252, 197, 247, 111, 39, 229, 248, 69, 179, 197, 178, 118, 105, 91, 92,
                   37, 68, 181, 143, 247, 53, 162, 113, 126, 20, 108, 103, 215, 20, 106, 173]
    )

    nonisolated static func derive(_ password: String, salt: [UInt8]) async -> Self? {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { text in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), text, password.utf8.count,
                                salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                                600_000, &bytes, 32)
        }
        return status == kCCSuccess ? Self(salt: salt, verifier: bytes) : nil
    }
}
#endif
