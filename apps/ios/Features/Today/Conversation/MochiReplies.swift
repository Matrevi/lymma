import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum MochiReplies {
    static func answer(_ context: [MochiMessage]) async -> String {
        guard !Task.isCancelled else { return "" }
        #if canImport(FoundationModels)
        if #available(iOS 26, *), SystemLanguageModel.default.isAvailable,
           SystemLanguageModel.default.supportsLocale(Locale(identifier: "zh-Hans")) {
            let chat = LanguageModelSession(instructions: """
                你是 Lymma 的运动伙伴墨驰。用简体中文自然回应最后一句，每次最多三句。
                只能依据本次对话，不猜测身体情况，不作医疗建议，不声称已修改计划或写入数据。
                """)
            let prompt = context.map { ($0.mine ? "我：" : "墨驰：") + $0.displayText.prefix(350) }.joined(separator: "\n")
            if let response = try? await chat.respond(to: prompt) {
                let answer = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !answer.isEmpty { return answer }
            }
        }
        #endif
        return local(context)
    }

    static func local(_ context: [MochiMessage]) -> String {
        let text = context.last?.text ?? ""
        let recent = context.suffix(4).filter(\.mine).map(\.text).joined()
        if text.contains("休息") || text.contains("累") { return "今天可以留给自己休息。想聊聊明天的安排吗？" }
        if text.contains("跑") || text.contains("有氧") { return "想出门跑一圈，还是在室内做有氧？可以从你熟悉的节奏开始。" }
        if text.contains("喝水") || text.contains("饮水") { return "在「健康」里能记录饮水。点开饮水计划，还能调整喝水时间。" }
        if text.contains("分钟") || text.contains("小时") || text.localizedCaseInsensitiveContains("min") {
            if recent.contains("哑铃") { return "可以先活动肩背，再把时间分给哑铃划船和弯举，最后留一点时间放松。需要我帮你换个动作吗？" }
            return "可以把时间留给热身、一个喜欢的主项和放松。你手边有什么器械？"
        }
        if text.contains("哑铃") { return "那就用哑铃。今天有多久？" }
        if text.contains("在家") || text.contains("健身房") { return "你手边有哑铃或弹力带吗？也可以选徒手训练。" }
        if text.contains("计划") || text.contains("训练") { return "你想练力量还是做有氧？告诉我场地和时间，我们一起安排。" }
        if text.contains("你好") || text.contains("墨驰") { return "我在。今天想在家练，还是去健身房？" }
        return "我可以陪你安排运动。说说今天想练什么，或者有多少时间？"
    }
}
