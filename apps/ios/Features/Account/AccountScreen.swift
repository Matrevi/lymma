import SwiftUI

struct AccountScreen: View {
    let identity: PhoneIdentity?
    @Environment(PhoneAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var confirmingSignOut = false
    @State private var attempt: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    BrandLockup().frame(width: 156)
                    if let identity {
                        Text("我的账号").font(.largeTitle.bold())
                        Label(identity.name, systemImage: identity.name.contains("@") ? "envelope" : "person")
                            .font(.headline).textSelection(.enabled)
                            .accessibilityIdentifier("accountEmail")
                        Button("退出登录", role: .destructive) { confirmingSignOut = true }
                            .buttonStyle(.bordered).controlSize(.large)
                            .accessibilityIdentifier("signOut")
                    } else {
                        AccountForm(attempt: $attempt)
                    }
                }
                .frame(maxWidth: 480, alignment: .leading)
                .padding(.horizontal, 22).padding(.vertical, 28)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.homeCanvas.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") {
                        attempt?.cancel()
                        dismiss()
                    }
                        .accessibilityIdentifier("closeAccount")
                }
            }
            .confirmationDialog("退出这个账号？", isPresented: $confirmingSignOut, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) {
                    account.signOut()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                #if DEBUG
                if identity == .demo {
                    Text("退出后将恢复本机记录，本次体验的修改不会保留。")
                } else {
                    Text("本机训练记录和个人资料会保留。")
                }
                #else
                Text("本机训练记录和个人资料会保留。")
                #endif
            }
        }
    }
}

private struct AccountForm: View {
    enum Field: Hashable { case email, password, confirmation }

    @Environment(PhoneAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Field?
    @State private var form = AccountDraft()
    @State private var revealed: Set<Field> = []
    @State private var issue: AccountIssue?
    @Binding var attempt: Task<Void, Never>?

    private var acceptsUsername: Bool {
        #if DEBUG
        !form.registering
        #else
        false
        #endif
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Text(form.registering ? "创建账号" : "欢迎回来")
                .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 12) {
                        symbol(acceptsUsername ? "person" : "envelope")
                        TextField(acceptsUsername ? "用户名或邮箱" : "邮箱", text: $form.email)
                            .keyboardType(.emailAddress).textContentType(acceptsUsername ? .username : .emailAddress)
                            .focused($focus, equals: .email)
                            .submitLabel(.next).onSubmit { focus = .password }
                            .accessibilityIdentifier("loginEmail")
                    }
                    .frame(minHeight: 60)
                    error(for: .email)
                    Divider().padding(.leading, 36)
                    passwordRow(.password, text: $form.password,
                                prompt: form.registering ? "密码，至少 8 位" : "密码")
                    if form.registering {
                        Divider().padding(.leading, 36)
                        passwordRow(.confirmation, text: $form.confirmation, prompt: "确认密码")
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.leading, 16).padding(.trailing, 10)
                .background(Palette.group, in: .rect(cornerRadius: 22))
                if issue == .unavailable { FailureNotice(message: AccountIssue.unavailable.rawValue) }
            }
            VStack(spacing: 12) {
                Button(action: submit) {
                    if attempt == nil {
                        Text(form.registering ? "注册" : "登录")
                    } else {
                        ProgressView().tint(Palette.ink)
                    }
                }
                .buttonStyle(PrimaryAction())
                .accessibilityIdentifier("submitAccount")
                Button {
                    focus = nil
                    revealed.removeAll()
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.23)) {
                        form.switchMode()
                        issue = nil
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(form.registering ? "已有账号？" : "还没有账号？")
                            .foregroundStyle(Palette.muted)
                        Text(form.registering ? "登录" : "注册")
                            .fontWeight(.semibold)
                            .foregroundStyle(scheme == .dark ? Palette.sun : Palette.amber)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("switchAccountMode")
                #if DEBUG
                if form.registering {
                    Text("注册的账号仅在本次运行有效，请勿使用常用密码。")
                        .font(.footnote).foregroundStyle(Palette.muted)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
                #endif
            }
        }
        .disabled(attempt != nil)
        .onChange(of: form) { issue = nil }
        .onChange(of: phase) { if phase == .background { resetSecrets() } }
        .onDisappear { resetSecrets() }
    }

    private func symbol(_ icon: String) -> some View {
        Image(systemName: icon)
            .font(.title3).foregroundStyle(Palette.muted)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .frame(width: 24).accessibilityHidden(true)
    }

    @ViewBuilder private func passwordRow(_ field: Field, text: Binding<String>, prompt: String) -> some View {
        let visible = revealed.contains(field)
        let next = form.registering && field == .password
        HStack(spacing: 12) {
            symbol("lock")
            Group {
                if visible { TextField(prompt, text: text) }
                else { SecureField(prompt, text: text) }
            }
            .focused($focus, equals: field)
            .submitLabel(next ? .next : .done)
            .onSubmit {
                if next { focus = .confirmation }
                else { submit() }
            }
            .accessibilityIdentifier(field == .password ? "loginPassword" : "repeatPassword")
            Button {
                if visible { revealed.remove(field) } else { revealed.insert(field) }
                focus = field
            } label: {
                Image(systemName: visible ? "eye.slash" : "eye")
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(Palette.muted).frame(width: 44, height: 44)
            }
            .accessibilityLabel((visible ? "隐藏" : "显示") + (field == .password ? "密码" : "确认密码"))
        }
        .frame(minHeight: 60)
        error(for: field)
    }

    @ViewBuilder private func error(for field: Field) -> some View {
        if let issue, issue != .unavailable, issue.field == field {
            FailureNotice(message: issue.rawValue)
                .padding(.leading, 36).padding(.bottom, 12)
        }
    }

    private func submit() {
        guard attempt == nil else { return }
        if let problem = form.issue {
            issue = problem
            focus = problem.field
            return
        }
        focus = nil
        revealed.removeAll()
        attempt = Task { [form] in
            let result = await account.submit(form)
            guard !Task.isCancelled else { return }
            attempt = nil
            if let result { issue = result }
            else { dismiss() }
        }
    }

    private func resetSecrets() {
        attempt?.cancel()
        attempt = nil
        focus = nil
        revealed.removeAll()
        form.clearPasswords()
    }
}

private extension AccountIssue {
    var field: AccountForm.Field {
        switch self {
        case .email, .existing: .email
        case .password, .shortPassword, .credentials, .unavailable: .password
        case .confirmation: .confirmation
        }
    }
}
