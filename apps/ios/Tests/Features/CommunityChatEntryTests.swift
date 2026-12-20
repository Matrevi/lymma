import SwiftUI
import Testing
@testable import LymmaPhone

private struct ChatLayoutVault: AccountVault {
    func read(_ key: String) throws -> Data? { nil }
    func write(_ data: Data, key: String, replacing: Bool) throws { Issue.record("不应写入账号") }
    func remove(_ key: String) throws { Issue.record("不应删除账号") }
}

@MainActor @Test func circleChatAndJoinedFilterPreserveIndependentBindings() {
    @Bindable var reading = TabReading()
    reading.scope = .circles
    var showing = false
    let modal = Binding(get: { showing }, set: { showing = $0 })
    let entry = ChatEntryButton(chatting: modal)
    let directory = CircleDirectory(joinedOnly: $reading.joinedOnly)
    directory.toggleJoinedFilter()
    #expect(reading.joinedOnly && !showing)
    entry.openChat()
    #expect(showing && reading.joinedOnly && reading.scope == .circles)
    modal.wrappedValue = false
    #expect(!showing && reading.joinedOnly && reading.scope == .circles)
    directory.toggleJoinedFilter()
    #expect(!showing && !reading.joinedOnly)
}

@MainActor @Test func communityChatAppearsInAllScopesAndEmptyCircleDirectory() async throws {
    let session = FrontendSession(previewContent: true)
    let account = PhoneAccount(vault: ChatLayoutVault())
    let space = PersonalSpace()
    let chat = session.communityChat
    #expect(chat.hasStrangerAlert && session.joinedCircles.isEmpty)
    func page(_ scope: CommunityScope, joined: Bool = false) -> some View {
        NavigationStack {
            CommunityView(scope: .constant(scope), joinedOnly: .constant(joined))
                .navigationDestination(for: PhoneRoute.self) { _ in EmptyView() }
        }
        .environment(session).environment(chat).environment(account).environment(space)
    }
    try await IsolatedPhoneLayout.capture(page(.following), "Chat-Following", height: 640)
    try await IsolatedPhoneLayout.capture(page(.recommended), "Chat-Recommended", height: 640)
    let unread = try await IsolatedPhoneLayout.capture(page(.circles), "Chat-Circles", height: 640)
    let dark = try await IsolatedPhoneLayout.capture(page(.circles, joined: true)
        .environment(\.dynamicTypeSize, .accessibility1), "Chat-EmptyDark", width: 375, height: 760)
    #expect(chat.hasStrangerAlert)
    let detail = NavigationStack { CircleDetail(circle: .cycling) }
        .environment(session).environment(chat).environment(account).environment(space)
    try await IsolatedPhoneLayout.capture(detail, "Chat-CircleDetail", height: 640)
    #expect(chat.hasStrangerAlert)
    chat.markSeen()
    #expect(!session.communityChat.hasStrangerAlert && chat.pendingCount == 3)
    let read = try await IsolatedPhoneLayout.capture(page(.circles), "Chat-CirclesRead", height: 640)
    #expect(try hasChatDot(unread))
    #expect(try hasChatDot(dark))
    #expect(try !hasChatDot(read))
}

/// 只检查合成页面右上角聊天按钮所在区域，排除头像和下方帖子。
private func hasChatDot(_ image: UIImage) throws -> Bool {
    let area = CGRect(x: image.size.width - 118, y: 0, width: 54, height: 118)
    let cropped = try #require(image.cgImage?.cropping(to: area))
    var pixels = [UInt8](repeating: 0, count: cropped.width * cropped.height * 4)
    try pixels.withUnsafeMutableBytes { bytes in
        let context = try #require(CGContext(data: bytes.baseAddress, width: cropped.width, height: cropped.height,
            bitsPerComponent: 8, bytesPerRow: cropped.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
    }
    let redPixels = stride(from: 0, to: pixels.count, by: 4).filter {
        pixels[$0] > 200 && pixels[$0 + 1] < 105 && pixels[$0 + 2] < 105
    }
    return redPixels.count >= 12
}
