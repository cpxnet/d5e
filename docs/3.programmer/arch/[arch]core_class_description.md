# 1. IBattleBase 作用 & EC（Entity-Component）结构设计（非 ECS）

## IBattleBase 的作用
IBattleBase 是战斗域内**所有核心对象的统一身份基类**，提供唯一的 `InstanceId`。

它的价值不在“继承层级美学”，而在工程能力：
- **Debug/Trace**：任何一次调度（Command、IRuleStep、Condition.Schedule）都能记录 `submitterInstanceId`，将因果链串起来。
- **回放/录制**：日志中只记录 `InstanceId + Payload`，避免跨帧/跨系统对象引用失效。
- **生命周期差异适配**：Entity/Component/Condition/Command/RuleStep/Context/Event 生命周期不同，直接引用不可靠；InstanceId 是稳定键。

IBattleBase 覆盖对象：
- Entity
- IComponent
- ICondition
- IBattleCommand
- IRuleStep
- IRuleContext
- IBattleEvent

> 设计约束：InstanceId 必须可在 Debug 输出中稳定定位对象（例如 EntityId/ConditionId/CommandId）。

---

## EC（Entity-Component）结构（不是 ECS）
本项目使用 **EC**（Entity + Component）结构，而不是 Unity DOTS/ECS。

### Entity
- 战斗中的基础对象：角色、怪物、召唤物、地面效果、机关等。
- Entity 是**纯数据容器**：通过组件组合能力，不承载业务逻辑（逻辑通过 Command/Rule/Condition 驱动）。

### Component（IComponent）
- 组件是数据分区：Position、Health、Resources、CharacterStats、ConditionComp、ControllerComp 等。
- Component **不主动 tick**，不订阅事件，不做规则推导（防止分散逻辑导致不可控）。

### ConditionComp
- 作为组件挂在 Entity 上，保存 `List<ICondition>`。
- Condition 不是组件；Condition 是“附着在实体上的规则修饰器/效果实例”。

### ControllerComp
- PlayerControllerComp / AIControllerComp 是“决策能力”的标记/入口数据。
- 实际决策由 CommandInputSystem 驱动（保证录制/回放一致）。

---

## 与 ECS 的差异（为何选择 EC）
- EC：更易与 Unity GameObject/动画/特效/可视化编辑融合。
- 规则执行在 RuleEngine 中集中调度，避免 ECS 下系统过多、同步复杂。
- 对 Debug/Replay 更友好：主循环可控，所有副作用通过 Command/RuleStep 明确表达。

# 2. BattleWorld 定位与功能

## 定位
BattleWorld 是战斗域的**顶层调度器**与**唯一主循环入口**。
它不做具体规则推导、不做 AI 策略、不做 UI 输入解析，而是：
- 按固定 Phase 顺序驱动各系统
- 维护战斗帧 `frameId`
- 管理战斗暂停/回放模式切换（如果需要）

BattleWorld 持有的核心子系统：
- TurnManager（行动权/回合顺序）
- CommandInputSystem（命令生产/回放注入）
- CommandSystem（命令队列 + 声明/反制裁决）
- EventBus（战斗事件通知）
- RuleEngine（规则执行队列）

---

## BattleWorld 的职责边界
### BattleWorld 负责
- 执行主循环 phases（见流程文档）
- 更新 frameId
- 统一的暂停控制点（例如：玩家 UI 选择期间暂停推进）
- 统一的 Debug / Replay 开关入口（委托给 CommandInputSystem / CommandLog）

### BattleWorld 不负责
- 不直接生成 Command（由 CommandInputSystem/CommandSources 生成）
- 不直接执行规则（交给 RuleEngine）
- 不做“反应裁决”（交给 CommandSystem.AdjudicateDeclarations）
- 不订阅事件做游戏逻辑（避免“上帝对象”）

---

## 数据访问建议
BattleWorld 可以提供只读查询接口，避免各处直接遍历 entities：
- `FindEntityById(...)`
- `GetEntitiesInRange(...)`
- `GetTeamEntities(...)`

但写操作应通过：
- Command → RuleEngine.Enqueue(IRuleStep)
- RuleStep 执行时受控修改组件数据

---

## 重要设计原则：主循环必须是确定性的
BattleWorld 的 Phase 顺序必须固定，且同一帧内：
- CommandQueue.ExecuteFrameBatch 使用快照边界
- RuleEngine.ExecuteFrameBatch 使用快照边界
保证：
- 不递归爆栈
- 规则与命令推进可预测
- 录制/回放一致

# 3. CommandInputSystem：命令收集与注入

## 定位
CommandInputSystem 是 **CommandInputPhase 的唯一入口**，负责从已注册的 IControllerComp 收集命令并注入 CommandSystem。

它的核心点：
- 只做“收集 + 入队”，不负责 Declare 包装
- sources 由实体上的 Controller 组件注册（PlayerControllerComp / AIControllerComp）

---

## 输入来源抽象：ICommandSource
当前实现中，ICommandSource 由 IControllerComp 实现，且与 Entity 绑定。

接口：
- CollectCommands(world, activeEntity, frameId) -> IEnumerable<IBattleCommand>

约束：
- CommandSource 不直接 Enqueue；只返回命令，由 CommandInputSystem 统一入队。
- 主动能力的 Declare 包装由 Controller 完成。
# 4. Command 系统：Command 定义、CommandSystem/CommandQueue 分帧、反应链与 AdjudicationPhase

## Command(IBattleCommand) 是什么
Command 是“**决策层原子行为**”：
- 由 Controller（玩家/AI/脚本/回放）产生
- 表达“意图”（移动、攻击、施法、使用反应、结束回合等）
- 不直接执行复杂规则推导，而是：
  - 提交声明（Declare）
  - 或向 RuleEngine 提交 IRuleStep

> 核心哲学：所有主动能力都必须先 Declare（两阶段提交），确保可反制/可仲裁。

---

## CommandSystem：职责

Current implementation note (2026-03-02):
- No pendingDeclarations list.
- P4 AdjudicateDeclarations scans CommandQueue.Peek() and approves Pending declares if no Declaring counter is queued.
CommandSystem 封装决策层核心机制：
- CommandQueue：存放待执行命令
- pendingDeclarations：存放状态为 Pending 的 DeclareCommand
- AdjudicateDeclarations：裁决声明与反制链，最终批准/拒绝声明

BattleWorld 在 CommandExecutePhase 驱动：
- `commandSystem.ExecuteFrameBatch(world)`
在 AdjudicationPhase 驱动：
- `commandSystem.AdjudicateDeclarations(world)`

---

## CommandQueue 的分帧（ExecuteFrameBatch）
CommandQueue 使用“快照边界”保证：
- 本帧只执行“帧开始时已存在的命令”
- 本帧执行过程中新增的命令自动延迟到下一帧

伪码：
- `frameBatchCount = commands.Count`
- 循环 frameBatchCount 次：
  - Dequeue
  - Execute

这样可以：
- 防止单帧爆炸（递归入队导致无限执行）
- 保持确定性与可调试性

---

## DeclareCommand：两阶段提交（必须）
DeclareCommand 是所有主动能力的统一入口（包括反应类能力本身也需要 Declare）。

核心字段：
- Content：真正要执行的内容 Command（AttackCommand / CastSpellCommand / etc.）
- State：Declaring / Pending / Approved / Rejected
- RootId：反制链根（便于 AI 评估）

行为：
- Declaring：
  - 发布 DeclareEvent（告知可反制窗口）
  - State → Pending
  - 加入 pendingDeclarations
  - 重新入队（等待裁决）
- Pending：
  - 不执行 Content，等待 Adjudicate
- Approved：
  - 执行 Content.Execute（或提交为“已批准的内容命令”进入后续队列）
- Rejected：
  - 丢弃

> 反制窗口：只在 Declaring → Pending 的那一帧（一个 EventPhase）开放。

---

## ReactionCommand / CounterCommand / CounterSpellCommand
继承链：
- ReactionCommand：所有反应动作的基类（借机攻击、护盾、元素吸收等）
- CounterCommand：否决型反应（用于反制链），目标是一个 DeclareCommand
- CounterSpellCommand：具体能力实现（法术反制）

关键约束：
- AdjudicationPhase 只关心 DeclareCommand 和 CounterCommand
- 普通 ReactionCommand（如借机攻击）不进入裁决链（除非它也是对声明的否决）

CounterCommand 数据：
- counteredCmd：直接否决的 DeclareCommand
- rootCmd：反制链根（用于价值评估/日志）
- TryCounter()：成功判定（资源消耗/检定等）

CounterCommand 执行效果：
- 成功 → counteredCmd.State = Rejected

---

## AdjudicationPhase：AdjudicateDeclarations 工作机制
输入：
- pendingDeclarations（所有 Pending Declare）
- CounterCommands（通常由 EventPhase 触发生成的 Declare/Content）

目标：
- 解析“声明-反制”有向关系
- 得出最终 Approved/Rejected
- 将 Approved 的声明内容推进执行（如将 Content 放入 CommandQueue 或直接执行）

裁决的关键规则（简化）：
- 如果某 DeclareCommand 没有被任何成功 CounterCommand 否决 → Approved
- 如果被成功否决 → Rejected
- 若存在反制链（A 反制 B，C 反制 A）：
  - 从链尾开始判断，最终只有“最后一个未被反制成功”的 Counter 生效

> 裁决不涉及 RuleEngine，不产生 IRuleStep，只决定哪些声明可以进入执行。

---

## 执行顺序建议（同帧内）
- CommandExecutePhase：执行 Declare（产生 Pending）与其他命令
- EventPhase：Controllers 根据 DeclareEvent 产生命令（例如 CounterDeclare）
- AdjudicationPhase：裁决 Pending 声明，批准/拒绝
- RulePhase：执行本帧批准后的内容命令所提交的 IRuleStep

# 4. Command 系统：Command 定义、CommandSystem/CommandQueue 分帧、反应链与 AdjudicationPhase

## Command 是什么
Command 是“**决策层原子行为**”：
- 由 Controller（玩家/AI/脚本/回放）产生
- 表达“意图”（移动、攻击、施法、使用反应、结束回合等）
- 不直接执行复杂规则推导，而是：
  - 提交声明（Declare）
  - 或向 RuleEngine 提交 IRuleStep

> 核心哲学：所有主动能力都必须先 Declare（两阶段提交），确保可反制/可仲裁。

---

## CommandSystem：职责
CommandSystem 封装决策层核心机制：
- CommandQueue：存放待执行命令
- pendingDeclarations：存放状态为 Pending 的 DeclareCommand
- AdjudicateDeclarations：裁决声明与反制链，最终批准/拒绝声明

BattleWorld 在 CommandExecutePhase 驱动：
- `commandSystem.ExecuteFrameBatch(world)`
在 AdjudicationPhase 驱动：
- `commandSystem.AdjudicateDeclarations(world)`

---

## CommandQueue 的分帧（ExecuteFrameBatch）
CommandQueue 使用“快照边界”保证：
- 本帧只执行“帧开始时已存在的命令”
- 本帧执行过程中新增的命令自动延迟到下一帧

伪码：
- `frameBatchCount = commands.Count`
- 循环 frameBatchCount 次：
  - Dequeue
  - Execute

这样可以：
- 防止单帧爆炸（递归入队导致无限执行）
- 保持确定性与可调试性

---

## DeclareCommand：两阶段提交（必须）
DeclareCommand 是所有主动能力的统一入口（包括反应类能力本身也需要 Declare）。

核心字段：
- Content：真正要执行的内容 Command（AttackCommand / CastSpellCommand / etc.）
- State：Declaring / Pending / Approved / Rejected
- RootId：反制链根（便于 AI 评估）

行为：
- Declaring：
  - 发布 DeclareEvent（告知可反制窗口）
  - State → Pending
  - 加入 pendingDeclarations
  - 重新入队（等待裁决）
- Pending：
  - 不执行 Content，等待 Adjudicate
- Approved：
  - 执行 Content.Execute（或提交为“已批准的内容命令”进入后续队列）
- Rejected：
  - 丢弃

> 反制窗口：只在 Declaring → Pending 的那一帧（一个 EventPhase）开放。

---

## ReactionCommand / CounterCommand / CounterSpellCommand
继承链：
- ReactionCommand：所有反应动作的基类（借机攻击、护盾、元素吸收等）
- CounterCommand：否决型反应（用于反制链），目标是一个 DeclareCommand
- CounterSpellCommand：具体能力实现（法术反制）

关键约束：
- AdjudicationPhase 只关心 DeclareCommand 和 CounterCommand
- 普通 ReactionCommand（如借机攻击）不进入裁决链（除非它也是对声明的否决）

CounterCommand 数据：
- counteredCmd：直接否决的 DeclareCommand
- rootCmd：反制链根（用于价值评估/日志）
- TryCounter()：成功判定（资源消耗/检定等）

CounterCommand 执行效果：
- 成功 → counteredCmd.State = Rejected

---

## AdjudicationPhase：AdjudicateDeclarations 工作机制
输入：
- pendingDeclarations（所有 Pending Declare）
- CounterCommands（通常由 EventPhase 触发生成的 Declare/Content）

目标：
- 解析“声明-反制”有向关系
- 得出最终 Approved/Rejected
- 将 Approved 的声明内容推进执行（如将 Content 放入 CommandQueue 或直接执行）

裁决的关键规则（简化）：
- 如果某 DeclareCommand 没有被任何成功 CounterCommand 否决 → Approved
- 如果被成功否决 → Rejected
- 若存在反制链（A 反制 B，C 反制 A）：
  - 从链尾开始判断，最终只有“最后一个未被反制成功”的 Counter 生效

> 裁决不涉及 RuleEngine，不产生 IRuleStep，只决定哪些声明可以进入执行。

---

## 执行顺序建议（同帧内）
- CommandExecutePhase：执行 Declare（产生 Pending）与其他命令
- EventPhase：Controllers 根据 DeclareEvent 产生命令（例如 CounterDeclare）
- AdjudicationPhase：裁决 Pending 声明，批准/拒绝
- RulePhase：执行本帧批准后的内容命令所提交的 IRuleStep

# 5. Rule 系统：IRuleStep 是什么，与 Command 的区别

## RuleEngine 定位

Current implementation note (2026-03-02):
- IRuleContext only has IsCancelled, Schedule, and GetScheduled.
- RuleEngine.FlushScheduled(ctx) enqueues scheduled steps for next frame.
RuleEngine 是“**纯规则执行引擎**”，负责：
- 执行 IRuleStep 队列
- 以 ExecuteFrameBatch 快照边界分帧推进
- 保证规则执行的确定性、可调试性

RuleEngine 不负责：
- 决策（不生成 Command）
- 反制裁决（不处理 Declare/Counter）
- UI / 输入 / 暂停

---

## IRuleStep 是什么
IRuleStep 是“规则层原子步骤”，表达一次可验证的规则变更，例如：
- AttackStep：攻击检定/命中判定
- SavingThrowStep：豁免检定
- DamageStep：伤害结算
- ApplyConditionStep：施加状态
- ResourceConsumeStep：消耗行动/法术位等
- MoveStep：移动规则处理

IRuleStep 的特点：
- **必须可分帧**：任何复杂行为拆成多个 Step，避免同一步骤做完所有事
- **不得直接做决策**：不弹 UI、不询问玩家、不选择目标
- **不得直接订阅事件**：规则执行由队列驱动
- **受控写组件**：写组件只能通过 engine/world 的受控接口（避免散落写导致不可追踪）

---

## IRuleContext 与 ctx.Schedule
IRuleContext 是 Step 执行时携带的上下文数据（如 AttackContext、DamageContext）。

ctx.Schedule 的意义：
- 允许 Condition/Step 在 Modify(ctx) 或 Execute 中**提交后续规则步骤**
- 由于 RuleEngine.ExecuteFrameBatch 的快照边界，Schedule 的 step 自动进入下一帧
- Schedule 记录 submitterInstanceId（来自 IBattleBase.InstanceId），用于 Trace

为什么不用直接 followupDamages：
- followup 会导致 Context 不断膨胀
- 新增内容更倾向于新增 Condition/Step 局部实现
- 新的 DamageStep 必须走完整增伤/减伤链路与触发链

---

## Command 与 IRuleStep 的区别（关键）
| 对比项 | Command | IRuleStep |
|---|---|---|
| 层级 | 决策层 | 规则层 |
| 产生者 | Controller / 回放 / 脚本 | Command / Step / Condition |
| 是否 Declare | 主动能力必须 Declare | 不适用 |
| 是否可被反制 | 通过 Declare/Counter | 不直接反制 |
| 是否可暂停等待玩家 | 可以（由 BattleWorld 控制） | 不可以 |
| 执行目标 | 提交规则/声明/资源意图 | 修改规则状态、应用结果 |

> 一句话：Command 决定“做什么”；RuleStep 执行“规则怎么结算”。

# 6. BattleEvent（暂定方案）

## 当前定位（先用着）
BattleEvent 是战斗系统的“消息通知”机制，主要用于：
- Controller 感知关键时机（例如 DeclareEvent、离开近战范围）
- UI/日志/表现层同步（未来可以扩展）
- 触发式输入（由 CommandInputSystem / ReactiveCommandSource 解读）

当前决定：不立即拆分 CoreEventBus / BattleEventBus。
因此我们采用“暂定策略”：
- 先保留一个 EventBus
- 仅在必要的核心点发布事件（尤其是 DeclareEvent）
- 约束订阅者：核心裁决逻辑不依赖 UI，UI 不应反向驱动规则

## 为什么仍然需要 BattleEvent
- Declare 的反制窗口需要广播信号
- 借机攻击、准备动作等触发，需要从“世界状态变化”得到通知
- Debug/日志需要可观察性

## 使用约束（避免变脏）
- RuleEngine/IRuleStep 尽量不要订阅事件（由队列驱动）
- CommandInputSystem/Controllers 可以订阅事件以产生命令
- TurnManager 不订阅事件（避免行动权与事件耦合）

> 后续若事件类型变多，再考虑引入分类/前缀树/多总线结构。

# 7. Condition：定位、职责、快速筛选与 RuleContext 交互

## 定位
Condition 是“Buff 概念的超集”，更精确地说是：
- **附着在实体上的规则修饰器/效果实例**
- 在规则执行时对 Context 进行修改，或提交后续规则步骤

Condition 不属于决策层：
- 不询问玩家
- 不选择目标（除非它已拥有明确目标/半径等参数）
- 不产生 Command（Command 由 Controller/CommandInputSystem 负责）

---

## 基础字段
- Owner：只读
- Duration：持续规则（回合数/到某个时机/一次性触发等）
- Stacks：层数
- Modify(IRuleContext ctx)：唯一入口

---

## 与 RuleContext 的交互
Condition 能做两件事：

1) **修改 Context（同步修饰）**
- 例如 Bless 修改 AttackBonus
- Frightened 修改 HasDisadvantage
- Rage 修改伤害加值等

2) **提交后续规则步骤（分帧副作用）**
通过：
- `ctx.Schedule(step, submitterInstanceId)`

典型：ArmorOfAgathys 在命中时 schedule 一次反伤 DamageStep。

约束：
- Schedule 产生的 step 一定进入下一帧（由 RuleEngine.ExecuteFrameBatch 快照边界保证）
- Schedule 必须携带 submitterInstanceId 便于 Trace

---

## 不允许做的事
- 不订阅事件（事件触发的决策应由 CommandInputSystem/Controller 完成）
- 不操作 BattleWorld（避免越权调度）
- 不直接改组件（写组件必须通过规则步骤/受控接口）

---

## 如何在 RuleEngine 中快速筛选 Condition（性能关键）
真实项目中 Condition 数量会增长，不能每次规则都遍历所有实体的所有 Condition。

建议策略：
1) **按 Owner 取 Condition**
- AttackContext：只需要 Attacker/Defender 两者的 Condition
- DamageContext：只需要 Source/Target 两者的 Condition
- MoveContext：只需要 mover 与相关范围 Aura（可选）

2) **按“关心的 Context 类型”进行索引（可选优化）**
Condition 可以声明它关心哪些 context：
- `InterestMask = Attack | Damage | Save | Move`
ConditionComp 内维护多个列表：
- attackConditions
- damageConditions
- saveConditions
- moveConditions

这样 DamageStep 不会遍历与 Damage 无关的 Condition。

3) **按 Tag/EffectType 做快速过滤（可选）**
例如只在 `ctx.IsMeleeHit` 时才进入某类 Condition。

> 先实现 (1)，再按性能压力逐步加 (2)(3)。

---

## 持续/回合触发
回合开始/结束这类时机，不应让 Condition 自己 tick。
建议由 RulePhase（或回合推进时的专用 RuleStep）统一触发：
- StartTurnStep / EndTurnStep
在这些 step 中构造对应 context，让 Owner 的 Condition.Modify(ctx) 生效，并 schedule 后续效果。

# 8. TurnManager：定位与功能

## 定位

Current implementation note (2026-03-02):
- TurnManager uses only Active and Ending in code; PostEnding is unused.
TurnManager 只负责“行动权与回合序列”。

它不参与：
- 反应决策（Reaction / Counter）
- Declare 裁决
- 规则执行（RuleEngine）
- UI 输入解析

---

## 核心职责
- 维护行动顺序 activeSequence（按先攻排序等）
- currentActiveIdx：当前行动者索引
- TurnState：Active / Ending / PostEnding
- PostEnding：传奇动作窗口（一个时间点只能有一个执行传奇动作的实体）

---

## 与主循环的关系
BattleWorld 每帧在 phases 执行后，可以查询 TurnManager：
- 当前行动者是否还能继续输入
- 是否已进入 Ending
- 是否需要进入 PostEnding 窗口
- 是否需要切换到下一个行动者

TurnManager 不推进 RuleEngine，也不直接 enqueue 命令。
它只提供“允许谁行动”的信息。

---

## 典型接口
- `CurrentActor()`：返回当前行动者实体
- `EndTurn()`：标记回合结束（可能进入 Ending/PostEnding）
- `EnterPostEnding(entity)`：进入传奇动作窗口



