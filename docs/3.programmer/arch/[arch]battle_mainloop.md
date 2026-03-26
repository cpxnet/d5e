# UPDATE (2026-03-02, code-aligned)
- CommandInputPhase runs only when BattleWorld.State == Running (skipped in BattleEnding).
- EventPhase is buffered: EventBus.DispatchBuffered(world).
- After RulePhase, BattleWorld calls TurnManager.TryAdvance(...) and CheckBattleEnd().
# 1. BattleWorld 主循环（Phase）与职责划分

BattleWorld.Update() 在每帧按固定顺序执行以下 phases：

## Phase 1: CommandInputPhase
入口：CommandInputSystem.TickCommandInputPhase(world, frameId)

职责：
- 从 Player/AI/Script/Replay 等 CommandSources 收集 IBattleCommand
- 统一注入 CommandSystem（Enqueue）
- Live 模式下记录 CommandLog
- 触发式输入也在此产生（例如借机攻击决策器、准备动作触发器等）

输出：
- 本帧新增的命令进入 CommandQueue（下一 phase 执行）

---

## Phase 2: CommandExecutePhase
入口：CommandSystem.ExecuteFrameBatch(world)

职责：
- 执行本帧快照批次的命令（防止单帧爆炸）
- DeclareCommand 在此阶段会进入 Declaring → Pending 并发布 DeclareEvent
- 其他普通命令可提交 IRuleStep 到 RuleEngine（或包装成 Declare 统一提交）

输出：
- pendingDeclarations 填充
- 事件队列填充（DeclareEvent 等）
- RuleEngine 队列可能被提交了一批 step（通常来自已批准的内容命令）

---

## Phase 3: EventPhase
入口：EventBus 处理/派发本帧事件（实现可为 immediate 或 buffered）

职责：
- Controllers 监听 DeclareEvent 等关键事件
- 生成反应命令（例如 CounterSpellDeclare / 借机攻击等）
- 这些命令会 Enqueue 到 CommandQueue，但由于 ExecuteFrameBatch 快照边界，通常会留到下一帧执行（或作为声明参与裁决，取决于实现）

输出：
- 新命令入队（常见：反制声明、反应攻击声明）

---

## Phase 4: AdjudicationPhase
入口：CommandSystem.AdjudicateDeclarations(world)

职责：
- 解析 pendingDeclarations 与 CounterCommand 的否决关系
- 决定每个 DeclareCommand：Approved / Rejected
- 将 Approved 的 Content 推进执行（常见做法：把 Content 重新 Enqueue 到 CommandQueue，或直接执行 Content 以提交 RuleSteps）
- 清理本帧完成裁决的 pendingDeclarations

输出：
- 已批准能力进入规则执行通道（RuleEngine steps）

---

## Phase 5: RulePhase
入口：RuleEngine.ExecuteFrameBatch(world)

职责：
- 执行本帧快照批次的 IRuleStep
- IRuleStep 执行中会构造 IRuleContext，并调用相关实体的 Condition.Modify(ctx)
- Condition 可通过 ctx.Schedule(step, submitterId) 提交后续 step（自动延迟到下一帧）

输出：
- 修改组件数据（受控写）
- 新的 rule steps 入队（下一帧执行）

---

## Phase 末尾：TurnManager 检查
职责：
- 判断是否结束当前行动者回合
- 是否进入 PostEnding（传奇动作窗口）
- 是否切换到下一个行动者
