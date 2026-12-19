import SwiftUI

/// 可选的访客提醒。外层决定可用区域，胶囊只接收自身范围内的点击。
struct GuestLoginBanner: View {
    @Environment(PhoneAccount.self) private var account
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if account.showBanner {
            ViewThatFits(in: .horizontal) {
                if !type.isAccessibilitySize { capsule(status: true) }
                capsule(status: false)
            }
            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 6)))
        }
    }

    private func capsule(status: Bool) -> some View {
        HStack(spacing: 2) {
            HStack(spacing: 0) {
                if status {
                    Label("访客模式", systemImage: "person")
                        .font(.subheadline.weight(.medium))
                        .padding(.leading, 12).padding(.trailing, 16)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        // 截住状态和间隙内的轻点，避免系统将邻近触点转交给登录键或下层场景。
                        .gesture(TapGesture())
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("访客模式")
                        .accessibilityRemoveTraits(.isButton)
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityIdentifier("homeGuestStatus")
                }
                Button { account.presenting = true } label: {
                    Text(type.isAccessibilitySize ? "登录" : "登录 Lymma")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Palette.sun, in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .accessibilityLabel("登录 Lymma")
                .accessibilityIdentifier("homeLogin")
            }

            Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                    account.bannerDismissed = true
                }
            } label: {
                Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("关闭登录提示")
            .accessibilityIdentifier("dismissLoginBanner")
        }
        .buttonStyle(.plain)
        .padding(.leading, 8).padding(.vertical, 4).padding(.trailing, 4)
        .contentShape(Capsule())
        .actionSurface(overPhoto: true)
        .fixedSize()
    }
}

struct ProfileAccountLink: View {
    @Environment(PhoneAccount.self) private var account
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var type

    private var guest: Bool { account.isGuest }

    var body: some View {
        let layout = type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        Button { account.presenting = true } label: {
            layout {
                if guest {
                    DefaultProfileImage().frame(width: 92, height: 92)
                }
                VStack(alignment: .leading, spacing: 0) {
                    if guest { Text("未登录").font(.title.bold()) }
                    HStack(spacing: 6) {
                        Text(guest ? "登录 Lymma" : "我的账号")
                            .font(.body.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Image(systemName: "chevron.right").font(.caption.bold())
                    }
                    .foregroundStyle(scheme == .dark ? Palette.sun : Palette.amber)
                    .frame(minHeight: 44)
                }
            }
            .multilineTextAlignment(.leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(guest ? "未登录，登录 Lymma" : "我的账号")
        .accessibilityIdentifier("profileAccount")
    }
}
