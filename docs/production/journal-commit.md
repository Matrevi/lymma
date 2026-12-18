# Lymma 手机日记修订裁决实施计划

> 执行代理按 `superpowers:executing-plans` 逐项完成。若明确委派并行开发，可使用 `superpowers:subagent-driven-development`。每项用复选框记录进度。

**目标**是为[路线图第 02 项](README.md)交付一项可独立验证的规则，区分可提交、已提交、输入无效和版本冲突。

**架构**由手机适配负责人（PB）在共享包实现纯函数，手表适配负责人（WB）复核。手机 `LocalStore` 在同一串行提交段中读取当前组、比较规范化操作、调用函数，再决定是否替换文件。函数无磁盘、时钟、网络或发奖副作用。

**技术栈**采用 Swift、Swift Testing、Swift Package Manager。在 G0 阶段由手机适配负责人接入 `TrainingCore` 与 `TrainingCoreTests` 目标。

**规格**见[生产规格 R1](../specs/production-readiness-v1.md)和[提交点与恢复](client.md)。本卡仅交付 PRD02 中的裁决逻辑。落盘、真机恢复和回执按[PRD01–05](verification.md)分别验收。

## 共同约束

- iOS 18+、watchOS 11+。共享包只依赖 Swift 标准库和 Foundation。测试数据全部合成。
- 手机拥有最终组记录。本人确认且本地保存成功后才更新汇总、奖励和正式休息。重复事件只处理一次。
- 同一个 `setID` 内首次写入传 0，成功得到 1。修改按当前修订加一。删除留下更高修订，禁止沿用原 ID 复活。
- 先创建 `docs/specs/pb-journal-decision.md`，涉及范围 `packages/training-core`。将下方输入和结果写入验收条件。合并前按[开发规则](../../AGENTS.md)回填真实结果。

## 优先复核的五种输入

1. 同一修订丢响应，完全相同的重试得到重放结果。
2. 陈旧写入更换了次数，即使客户端还保留原 ID 也要冲突。
3. 当前为删除标记，重试删除幂等，旧确认或新确认均不能复活。
4. 零次、负修订、删除不存在的组不能制造记录。
5. 修订达到整数上限时拒绝递增，已提交的相同操作仍能识别。

---

## 任务一 · 实现并交接纯裁决函数

**文件**为新建的 `packages/training-core/Sources/TrainingCore/Rules/JournalDecision.swift` 与 `packages/training-core/Tests/TrainingCoreTests/JournalDecisionTests.swift`，以及本卡 Spec。沿用已有包清单。

**输入**为最近一次已持久化的操作 `JournalWrite?` 与本次请求 `JournalWrite`。两者均属于同一组。输入中的 `expected` 是该操作执行前的修订。新组的最近操作为 `nil`。手机适配器先按已保存的不可变草稿核对 `setID`、会话、动作及版本、完成时间和识别数，不同则拒绝，不得仅比较次数。删除标记只保留 ID、修订及必要的删除元数据。已存修订 v 可重建其操作的 `expected = v - 1`。

**输出**为 `decideJournalWrite(last:request:) -> JournalDecision`。本函数决定能否写，`apply` 仍需成功落盘。将来允许编辑负重或其他字段时，须先扩展操作等值定义与测试。

- [ ] 在仓库根执行 `make spec NAME=pb-journal-decision TITLE="手机日记修订裁决" SCOPE=packages/training-core`，填写上述范围和验收条件，再新建测试文件。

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

- [ ] 执行 `swift test --package-path packages/training-core --filter journalDecision`，确认缺少 `JournalWrite` 或裁决函数。若缺包清单，先完成路线图第 01 项，不能将环境错误作为业务测试失败证据。
- [ ] 新建实现文件。已落盘的非法修订或不一致操作应在解码时被适配器隔离，不能降格成 `nil`。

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

- [ ] 重跑相同的 `swift test` 命令，预期 `journalDecision` 中 14 条断言全部通过。再执行 `python3 -m tools.repo job --job B`，完整共享包不能有回归。
- [ ] PB 对照 `PhoneJournal.confirm` 和 `delete` 核对映射。`invalid` 返回 `invalidInput`，`conflict` 返回 `staleRevision` 并重读。`replay` 返回原结果，删除重放直接完成，均不发事件。`apply(v)` 将新版本及适用事件送入同一原子提交。把此映射和结果写回本卡 Spec。
- [ ] 运行 `make check`、`make ci BASE=origin/main`，分开记录 B/C/F 与 E 的证据。工具报告 E 受阻时按[真机流程](../verification.md)补齐人工验收。仅暂存上述三份文件，核对差异后按[共同作者要求](../../AGENTS.md)提交给 WB 复核。

```bash
git add docs/specs/pb-journal-decision.md \
  packages/training-core/Sources/TrainingCore/Rules/JournalDecision.swift \
  packages/training-core/Tests/TrainingCoreTests/JournalDecisionTests.swift
git diff --cached --check
git diff --cached
git commit -m "feat(training-core) 区分组写入、重放和修订冲突" \
  -m "Co-authored-by: Codex <noreply@openai.com>"
```

## 完成边界

调用方仍需在 `JournalTests.swift` 实测同 ID 异草稿、写入失败重试、替换后中断与已删除组重开。若未实现，保持 PRD01–03 的产品证据为空缺。裁决函数通过不能证明文件原子性。
