import Foundation

enum Sky: String, CaseIterable {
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

/// 前端示例与手动输入共用同一份本地文案。无定位与外部服务依赖。
struct LocalWeather: Equatable {
    var temperature = 18
    var condition = Sky.sunny

    private var clearDay: (clothing: String, activity: String) {
        switch temperature {
        case ..<5: ("保暖内搭，加厚外套", "可选室内力量训练")
        case 5..<15: ("长袖，搭配薄外套", "先热身，再快走")
        case 15..<22: ("薄长袖，备一件外套", "适合户外慢跑")
        case 22..<30: ("速干短袖，轻便长裤", "可在树荫下快走")
        default: ("轻薄短袖，透气短裤", "选凉爽时段或室内")
        }
    }

    var clothing: String {
        switch condition {
        case .rain: temperature < 15 ? "保暖内搭，防雨外套" : "轻薄雨衣，防滑鞋"
        case .snow: "保暖外套，防滑鞋"
        case .wind: temperature < 15 ? "抓绒内搭，防风外套" : "薄款防风上衣"
        case .sunny, .cloudy: clearDay.clothing
        }
    }

    var activity: String {
        switch condition {
        case .rain: "室内练习，避开湿滑路面"
        case .snow: "可在室内做徒手训练"
        case .wind: "适合室内骑行"
        case .cloudy where (15..<30).contains(temperature): "适合户外快走"
        default: clearDay.activity
        }
    }
}
