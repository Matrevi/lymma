import Foundation

enum Sky: String {
    case sunny = "晴"
    case cloudy = "多云"
    case rain = "下雨"
    case snow = "下雪"
    case wind = "大风"

    var symbol: String {
        switch self {
        case .sunny: "sun.max.fill"
        case .cloudy: "cloud.sun.fill"
        case .rain: "cloud.rain.fill"
        case .snow: "cloud.snow.fill"
        case .wind: "wind"
        }
    }
}

/// 合成只读快照，独立于目标偏好和本机日记。
struct LocalWeather {
    static let today = LocalWeather(temperature: 18, condition: .sunny)
    let temperature: Int?
    let condition: Sky

    var degrees: String { temperature.map { "\($0)°" } ?? "—" }
    var spokenValue: String {
        temperature.map { "\(condition.rawValue)，\($0) 摄氏度" } ?? "\(condition.rawValue)，暂无气温"
    }
}
