import Foundation
import Testing
@testable import LymmaWatch

/// 表盘小组件 `lymma://` 深链解析：覆盖打开入口、路径与查询参数启动模式以及非法 URL 过滤。
@Test func deepLinkParsesOpenURL() throws {
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://open"))) == .open)
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://open/"))) == .open)
    #expect(WatchDeepLink.parse(try #require(URL(string: "LYMMA://OPEN"))) == .open)
}

@Test func deepLinkParsesStartModesByPathAndQuery() throws {
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start/strength"))) == .startMode("strength"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start/run"))) == .startMode("run"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start/free"))) == .startMode("free"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start?mode=strength"))) == .startMode("strength"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start?mode=run"))) == .startMode("run"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start?mode=free"))) == .startMode("free"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "LYMMA://Start/Strength"))) == .startMode("strength"))
    #expect(WatchDeepLink.parse(try #require(URL(string: "lymma://start?mode=RUN"))) == .startMode("run"))

    // 所有可路由模式 ID 均对应现有开始页模式。
    let knownModeIDs = Set(WorkoutMode.all.map(\.id))
    #expect(knownModeIDs.isSuperset(of: ["strength", "run", "free"]))
}

@Test func deepLinkRejectsInvalidURLs() throws {
    let invalid = [
        "https://example.com",
        "http://open",
        "lymma://",
        "lymma:///open",
        "lymma://unknown",
        "lymma://open/extra",
        "lymma://start",
        "lymma://start/",
        "lymma://start/swimming",
        "lymma://start/strength/extra",
        "lymma://start?mode=swimming",
        "lymma://start?other=strength",
    ]
    for raw in invalid {
        let url = try #require(URL(string: raw))
        #expect(WatchDeepLink.parse(url) == nil, "Expected nil for \(raw)")
    }
}
