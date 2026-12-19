import Foundation

/// 可注入测试替身的天气数据获取端口（实际接入 WeatherKit 或受控气象 API 时实现此协议）。
protocol WeatherSnapshotSource: Sendable {
    func fetchCurrentWeather() async -> LocalWeatherSnapshot?
}

/// 默认未配置气象供应商时的安全空实现（直接返回 `nil`，绝不伪造天气读数）。
struct UnavailableWeatherSource: WeatherSnapshotSource {
    func fetchCurrentWeather() async -> LocalWeatherSnapshot? { nil }
}

/// 首页只读天气适配器（带 TTL 内存缓存；关闭开关、无授权或拉取失败一律返回 `nil`）。
actor WeatherAdapter: PhoneWeatherProvider {
    private let source: any WeatherSnapshotSource
    private let cacheTTLSeconds: TimeInterval
    private let now: @Sendable () -> Date
    private var cached: LocalWeatherSnapshot?

    init(
        source: any WeatherSnapshotSource = UnavailableWeatherSource(),
        cacheTTLSeconds: TimeInterval = 30 * 60,
        now: @escaping @Sendable () -> Date = { .now }
    ) {
        self.source = source
        self.cacheTTLSeconds = max(0, cacheTTLSeconds)
        self.now = now
    }

    func currentWeather(enabled: Bool) async -> LocalWeatherSnapshot? {
        guard enabled else { return nil }
        let current = now()
        if let cached, current.timeIntervalSince(cached.fetchedAt) >= 0,
           current.timeIntervalSince(cached.fetchedAt) < cacheTTLSeconds {
            return cached
        }
        guard let fresh = await source.fetchCurrentWeather() else {
            return nil
        }
        cached = fresh
        return fresh
    }

    func invalidateCache() {
        cached = nil
    }
}
