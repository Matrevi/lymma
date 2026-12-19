import SwiftUI

struct ProfileAccountLink: View {
    @Environment(PhoneAccount.self) private var account
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button { account.presenting = true } label: {
            HStack(spacing: 6) {
                Text("我的账号")
                    .font(.body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            .foregroundStyle(scheme == .dark ? Palette.sun : Palette.amber)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("我的账号")
        .accessibilityIdentifier("profileAccount")
    }
}
