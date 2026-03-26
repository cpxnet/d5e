# Case1(多帧示例)：玩家战士攻击怪物（从攻击到伤害结算）
## UPDATE (2026-03-02, code-aligned)
- DeclareCommand is created by controllers (PlayerControllerComp / AIControllerComp), not by CommandInputSystem.

## 场景
- 玩家控制的战士 P，对怪物 M 发起一次普通近战攻击。
- 攻击需要：命中检定 → 伤害结算（可能包含豁免/暴击等扩展）。

## 时序图（每帧一个泳道）
```mermaid
sequenceDiagram
autonumber
participant F1 as Frame F1
participant F2 as Frame F2

rect rgb(235,245,255)
Note over F1: F1 - CommandInputPhase
F1->>F1: PlayerSource 产生命令\nEnqueue DeclareCommand(AttackCommand P->M)

Note over F1: F1 - CommandExecutePhase
F1->>F1: ExecuteFrameBatch(CommandQueue snapshot)
F1->>F1: Execute DeclareCommand\nState: Declaring->Pending\nPublish DeclareEvent(P attacks M)\nAdd to pendingDeclarations

Note over F1: F1 - EventPhase
F1->>F1: Controllers receive DeclareEvent\n(此例无反应)

Note over F1: F1 - AdjudicationPhase
F1->>F1: AdjudicateDeclarations\nDeclareCommand Approved

Note over F1: F1 - RulePhase
F1->>F1: RuleEngine.ExecuteFrameBatch\nExecute AttackStep(P,M)\nBuild AttackContext\nApply Conditions Modify(ctx)\nIf Hit: ctx.Schedule(DamageStep(P,M), submitter=AttackStep)
end

rect rgb(245,255,235)
Note over F2: F2 - RulePhase（继续结算）
F2->>F2: RuleEngine.ExecuteFrameBatch\nExecute DamageStep(P,M)\nBuild DamageContext\nApply Conditions Modify(ctx)\nApply HP changes
end
```

说明：
- AttackStep 在 F1 执行，命中后通过 ctx.Schedule 提交 DamageStep → F2 执行
- 这样天然分帧，便于插入演出（命中提示、动作动画等）
- 若有豁免（SavingThrowStep），可由 AttackStep schedule 到下一帧，再由 SavingThrowStep schedule DamageStep

# Case2: 多帧示例：艾嘉西斯之铠触发反伤（近战命中）
## UPDATE (2026-03-02, code-aligned)
- ArmorOfAgathys condition is not implemented in current code. This case is conceptual only.
- Current conditions include MageArmor and Shield (see Assets/Scripts/Core/Condition/Conditions/Phase1Conditions.cs).

## 场景
- 目标 T 身上有 ArmorOfAgathys（提供临时 HP 和反伤）。
- 攻击者 A 用近战命中 T。
- 结果：
  - T 受到本次伤害
  - 若 T 仍有临时 HP：A 受到 5 冷冻伤害（反伤）
  - 若临时 HP 被打没：ArmorOfAgathys 结束

## 时序图（每帧一个泳道）
```mermaid
sequenceDiagram
autonumber
participant F1 as Frame F1
participant F2 as Frame F2
participant F3 as Frame F3

rect rgb(235,245,255)
Note over F1: F1 - 命中判定
F1->>F1: AttackStep(A,T)\nHit confirmed
F1->>F1: ctx.Schedule(DamageStep(A,T), submitter=AttackStep)
end

rect rgb(245,255,235)
Note over F2: F2 - 目标受伤 & Condition 介入
F2->>F2: DamageStep(A,T)\nBuild DamageContext
F2->>F2: Iterate T.Conditions\nArmorOfAgathys.Modify(DamageContext)
F2->>F2: If melee hit && T.tempHp>0:\nctx.Schedule(DamageStep(T,A,Cold=5,Reactive), submitter=ArmorOfAgathys)
F2->>F2: Apply damage to T\nUpdate tempHp/hp
F2->>F2: If tempHp == 0:\nctx.Schedule(RemoveConditionStep(ArmorOfAgathys), submitter=DamageStep)
end

rect rgb(255,245,235)
Note over F3: F3 - 反伤与移除结算
F3->>F3: DamageStep(T,A,Cold=5)\nFull damage pipeline applies\n(modifiers/resistances/other conditions)
F3->>F3: RemoveConditionStep(ArmorOfAgathys)\n(if scheduled)
end
```

关键点：
- 反伤必须是一个新的 DamageStep，才能吃到所有增伤/减伤/抗性/触发链
- Condition 只在 Modify(ctx) 中 schedule 后续步骤，不直接改组件