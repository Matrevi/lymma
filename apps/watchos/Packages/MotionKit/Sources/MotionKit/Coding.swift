import Foundation

public extension JSONEncoder {
    /// 项目统一的 JSON 编码（ISO8601 日期）。
    static var lucky: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

public extension JSONDecoder {
    static var lucky: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
