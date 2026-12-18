/// 在 macOS 上运行，不需要模拟器、工程签名或个人数据。
@main
struct ReadoutChecks {
    static func main() {
        let current = LymmaProgress(value: 335, goal: 500)
        precondition(current.fraction == 0.67 && current.readout == "335/500")
        let extra = LymmaProgress(value: 620, goal: 500)
        precondition(extra.fraction == 1 && extra.readout == "620/500")
        let zero = LymmaProgress(value: 0, goal: 3)
        precondition(zero.fraction == 0 && zero.readout == "0/3")
        let absent = LymmaProgress(value: nil, goal: 3)
        precondition(absent.fraction == nil && absent.readout == "—/3")
        precondition(LymmaProgress(value: 2, goal: 0).fraction == nil)
        precondition(LymmaProgress(value: -1, goal: nil).readout == "—/—")
        precondition(LymmaElapsed(seconds: 3599).clock == "59:59")
        precondition(LymmaElapsed(seconds: 3600).clock == "1:00:00")
        precondition(LymmaElapsed(seconds: 360001).clock == "100:00:01")
        precondition(LymmaElapsed(seconds: nil).clock == "—")
        precondition(LymmaElapsed(seconds: -1).clock == "—")
        precondition(absent.spoken(unit: "天") == "暂无读数，目标 3 天")
        precondition(extra.spoken(unit: "大卡") == "当前 620 大卡，目标 500 大卡")
        precondition(LymmaElapsed(seconds: 3600).spoken == "1 小时 0 分 0 秒")
        precondition(LymmaElapsed(seconds: nil).spoken == "暂无读数")
        print("Lymma readouts passed")
    }
}
