import Foundation
import MotionKit

// 社区服务器返回的数据（JSON 下划线命名自动转驼峰）。时间统一为 Unix 秒。

struct CUser: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var avatar: String?
    var bio: String?
    var friendCode: String?
    var gender: String?
    var birthYear: Int?
    var heightCm: Double?
    var bodyWeightKg: Double?
    var createdAt: Double?
    var isFriend: Bool?
    var exercises: [Exercise]?

    var avatarText: String { (avatar?.isEmpty == false ? avatar : nil) ?? "💪" }
}

struct Exercise: Codable, Identifiable, Hashable {
    struct LastLog: Codable, Hashable { var kg: Double; var reps: Int; var sets: Int; var performedAt: Double }
    var id: String
    var userId: String
    var name: String
    var equipment: String
    var muscle: String
    var defaultKg: Double?
    var defaultReps: Int?
    var defaultSets: Int?
    var notes: String
    var createdAt: Double
    var updatedAt: Double
    var bestKg: Double?
    var lastLog: LastLog?
    var standardCount: Int

    var plan: String {
        var parts: [String] = []
        if let kg = defaultKg { parts.append("\(Fmt.kg(kg)) kg") }
        if let r = defaultReps { parts.append("\(r) 次") }
        if let s = defaultSets { parts.append("\(s) 组") }
        return parts.isEmpty ? "未设置重量" : parts.joined(separator: " × ")
    }

    var equipmentSymbol: String { Exercise.symbol(for: equipment) }

    static func symbol(for equipment: String) -> String {
        switch equipment {
        case "杠铃": return "figure.strengthtraining.traditional"
        case "哑铃": return "dumbbell.fill"
        case "绳索": return "cable.connector"
        case "固定器械": return "gearshape.2.fill"
        case "壶铃": return "scalemass.fill"
        case "自重": return "figure.core.training"
        default: return "figure.mixed.cardio"
        }
    }
}

struct ExerciseLog: Codable, Identifiable, Hashable {
    var id: String
    var exerciseId: String
    var kg: Double
    var reps: Int
    var sets: Int
    var sessionId: String?
    var notes: String
    var performedAt: Double
}

struct ExercisePreset: Codable, Hashable, Identifiable {
    var id: String { name }
    var name: String
    var equipment: String
    var muscle: String
}

/// 标准动作：手表录下的一次“标准”动作，用作以后对比的参考。
struct Standard: Codable, Identifiable, Hashable {
    var id: String
    var userId: String
    var exerciseId: String?
    var name: String
    var kg: Double?
    var createdAt: Double
    var metrics: [String: Double]
    var source: String?
    var trajectory: [Vec3]?
    var axis: Vec3?
    var velocity: [Double]?

    func metric(_ k: String) -> Double? { metrics[k] }
}

/// 分享到朋友圈的训练摘要。
struct WorkoutSummary: Codable, Hashable {
    var title: String
    var kind: String
    var start: Double
    var duration: Double
    var sets: Int?
    var reps: Int?
    var handTravel: Double?
    var peakExplosiveness: Double?
    var distance: Double?
    var pace: Double?
    var steps: Int?
    var avgHr: Double?
    var kcal: Double?
    var sessionId: String?

    var dict: [String: Any] {
        var d: [String: Any] = ["title": title, "kind": kind, "start": start, "duration": duration]
        if let sets { d["sets"] = sets }
        if let reps { d["reps"] = reps }
        if let handTravel { d["hand_travel"] = handTravel }
        if let peakExplosiveness { d["peak_explosiveness"] = peakExplosiveness }
        if let distance { d["distance"] = distance }
        if let pace { d["pace"] = pace }
        if let steps { d["steps"] = steps }
        if let avgHr { d["avg_hr"] = avgHr }
        if let kcal { d["kcal"] = kcal }
        if let sessionId { d["session_id"] = sessionId }
        return d
    }

    init(report: SessionReport) {
        let m = report.meta
        title = m.activityName
        kind = m.resolvedKind.rawValue
        start = m.startDate.timeIntervalSince1970
        duration = m.duration
        steps = m.steps
        avgHr = m.averageHeartRate
        kcal = m.activeEnergyKcal
        sessionId = m.id.uuidString
        if m.resolvedKind == .route {
            distance = m.distanceMeters
            pace = m.distanceMeters > 10 ? m.duration / m.distanceMeters * 1000 : nil
        } else {
            sets = report.sets.count
            reps = report.totalReps
            handTravel = report.totalHandTravel
            peakExplosiveness = report.peakExplosiveness
        }
    }
}

struct PostComment: Codable, Identifiable, Hashable {
    var id: String
    var text: String
    var createdAt: Double
    var user: CUser
}

struct Post: Codable, Identifiable, Hashable {
    struct Liker: Codable, Hashable { var id: String; var name: String }
    var id: String
    var author: CUser
    var text: String
    var images: [String]
    var workout: WorkoutSummary?
    var standard: Standard?
    var createdAt: Double
    var likes: [Liker]
    var liked: Bool
    var comments: [PostComment]
    var mine: Bool
}

struct ServerHealth: Codable { var ok: Bool; var name: String; var version: String; var users: Int }
struct AuthResult: Codable { var user: CUser; var token: String }
struct MediaResult: Codable { var url: String }

/// 请求体里的可选值：没有就传 null（服务器会清空该字段）。
func orNull<T>(_ v: T?) -> Any { v.map { $0 as Any } ?? NSNull() }

extension Fmt {
    static func kg(_ v: Double) -> String {
        v.rounded() == v ? String(format: "%.0f", v) : String(format: "%.1f", v)
    }

    static func ago(_ t: Double) -> String {
        let d = Date().timeIntervalSince1970 - t
        if d < 60 { return "刚刚" }
        if d < 3600 { return "\(Int(d / 60)) 分钟前" }
        if d < 86400 { return "\(Int(d / 3600)) 小时前" }
        if d < 86400 * 7 { return "\(Int(d / 86400)) 天前" }
        return Date(timeIntervalSince1970: t).formatted(.dateTime.month().day())
    }
}
