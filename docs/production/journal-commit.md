# Lymma 手机日记修订裁决与验证

**第 02 项已实现，手机事务仍有真机验收缺口。** 2026-12-19 合并后复查了[原规格和初次失败记录](../specs/pb-journal-decision.md)、[共享包裁决](../../packages/training-core/Sources/TrainingCore/Rules/JournalDecision.swift)、[14 条断言](../../packages/training-core/Tests/TrainingCoreTests/JournalDecisionTests.swift)与[手机落盘实现](../../apps/ios/Adapters/Journal/LocalJournal.swift)。以下样例保留为最小复现，后续以仓库中的 Swift 和测试为准。

运行 `swift test --package-path packages/training-core --filter journalDecision` 复验裁决，运行 PhoneTests 中的 [JournalTests](../../apps/ios/Tests/Adapters/JournalTests.swift) 复验同 ID 竞争、重开与损坏保护。完整执行结果见[生产规格 R1](../specs/production-readiness-v1.md)。

## 共同约束

- iOS 18+、watchOS 11+。共享包只依赖 Swift 标准库和 Foundation。测试数据全部合成。
- 手机拥有最终组记录。本人确认且本地保存成功后才更新汇总、奖励和正式休息。重复事件只处理一次。
- 同一个 `setID` 内首次写入传 0，成功得到 1。修改按当前修订加一。删除留下更高修订，禁止沿用原 ID 复活。
- `LocalJournal` 在同一 actor 上读取、比较草稿、裁决、原子替换。纯函数自身不访问文件、时钟或网络。

## 优先复核的五种输入

1. 同一修订丢响应，完全相同的重试得到重放结果。
2. 陈旧写入更换了次数，即使客户端还保留原 ID 也要冲突。
3. 当前为删除标记，重试删除幂等，旧确认或新确认均不能复活。
4. 零次、负修订、删除不存在的组不能制造记录。
5. 修订达到整数上限时拒绝递增，已提交的相同操作仍能识别。

---

## 裁决样例

**输入**为最近一次已持久化的操作 `JournalWrite?` 与本次请求 `JournalWrite`。两者均属于同一组。输入中的 `expected` 是该操作执行前的修订。新组的最近操作为 `nil`。手机适配器先按已保存的不可变草稿核对 `setID`、会话、动作及版本、完成时间和识别数，不同则拒绝，不得仅比较次数。删除标记只保留 ID、修订及必要的删除元数据。已存修订 v 可重建其操作的 `expected = v - 1`。

**输出**为 `decideJournalWrite(last:request:) -> JournalDecision`。本函数决定能否写，`apply` 仍需成功落盘。将来允许编辑负重或其他字段时，须先扩展操作等值定义与测试。

```swift
import Testing
@testable import TrainingCore

@Test func journalDecision() {
    let first = JournalWrite(expected: 0, operation: .confirm(8))
    let edit = JournalWrite(expected: 1, operation: .confirm(9))
    let remove = JournalWrite(expected: 2, operation: .delete)
    #expect(decideJournalWrite(last: nil, request: first) == .apply(1))
    #expect(decideJournalWrite(last: first, request: first) == .replay)
    #expect(decideJournalWrite(last: first, request: edit) == .apply(2))
    #expect(decideJournalWrite(last: first, request: .init(expected: 0, operation: .confirm(9))) == .conflict)
    #expect(decideJournalWrite(last: edit, request: first) == .conflict)
    #expect(decideJournalWrite(last: edit, request: remove) == .apply(3))
    #expect(decideJournalWrite(last: remove, request: remove) == .replay)
    #expect(decideJournalWrite(last: remove, request: edit) == .conflict)
    #expect(decideJournalWrite(last: remove, request: .init(expected: 3, operation: .confirm(8))) == .conflict)
    #expect(decideJournalWrite(last: nil, request: .init(expected: 0, operation: .confirm(0))) == .invalid)
    #expect(decideJournalWrite(last: nil, request: .init(expected: -1, operation: .confirm(1))) == .invalid)
    #expect(decideJournalWrite(last: nil, request: .init(expected: 0, operation: .delete)) == .conflict)
    let full = JournalWrite(expected: Int.max - 1, operation: .confirm(8))
    #expect(decideJournalWrite(last: full, request: full) == .replay)
    #expect(decideJournalWrite(last: full, request: .init(expected: Int.max, operation: .delete)) == .conflict)
}
```

```swift
public struct JournalWrite: Equatable, Sendable {
    public enum Operation: Equatable, Sendable {
        case confirm(Int)
        case delete
    }
    public let expected: Int
    public let operation: Operation

    public init(expected: Int, operation: Operation) {
        self.expected = expected
        self.operation = operation
    }
}

public enum JournalDecision: Equatable, Sendable {
    case apply(Int)
    case replay
    case invalid
    case conflict
}

public func decideJournalWrite(last: JournalWrite?, request: JournalWrite) -> JournalDecision {
    guard request.expected >= 0 else { return .invalid }
    if case .confirm(let n) = request.operation, n <= 0 { return .invalid }
    if let last {
        guard last.expected >= 0, last.expected < Int.max else { return .conflict }
        if last == request { return .replay }
        guard last.operation != .delete, last.expected + 1 == request.expected else {
            return .conflict
        }
    } else {
        guard request.expected == 0, request.operation != .delete else { return .conflict }
    }
    guard request.expected < Int.max else { return .conflict }
    return .apply(request.expected + 1)
}
```

## 调用结果与剩余验收

| 结果 | LocalJournal 行为 |
| --- | --- |
| invalid | 返回 invalidInput，不写盘 |
| conflict | 返回 staleRevision，调用方重新读取 |
| replay | 返回原记录或幂等结束删除，不新增待发事件 |
| apply(v) | 将修订与适用的待发事件纳入同一次替换，成功后返回 |

已测同 ID 异草稿、20 次并发确认、两次竞争编辑、删除后重放及重开。仍须在替换前、替换后和回执前实际终止进程，检查磁盘故障、锁屏、升级和回退。详见[提交点与恢复](client.md)和[PRD01–03](verification.md)。
