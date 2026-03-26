```mermaid
---
title: Battle Architecture (vNext+ - IBattleBase + Schedule/Trace)
config:
  layout: elk
  class:
    hideEmptyMembersBox: true
---
classDiagram
direction TB

%% ======================
%% Common Base (Identity)
%% ======================

class IBattleBase {
  +int InstanceId
}

note for IBattleBase "统一身份基类：用于 Debug/Trace/Replay 关联
不同对象生命周期不同，因此跨系统关联用 InstanceId（而非直接持引用）"

%% ======================
%% Battle Core
%% ======================

class BattleWorld {
    -List~Entity~ entities
    -GridMap gridMap
    -BattleRNG rng
    -BattleLogger logger
    -EventBus eventBus
    -TurnManager turnManager
    -CommandInputSystem commandInput
    -CommandSystem commandSystem
    -RuleEngine ruleEngine
    -BattleWorldState state
    -int frameId
    +StartBattle()
    +Reset()
    +Update()
    +GetPlayerController() PlayerControllerComp
}

note for BattleWorld "顶层调度器（主循环）
Phase：CommandInputPhase → CommandExecutePhase → EventPhase → AdjudicationPhase → RulePhase"

BattleWorld o-- TurnManager
BattleWorld o-- EventBus
BattleWorld o-- CommandInputSystem
note for CommandSystem "当前实现：不维护 pendingDeclarations 列表。P4 扫描 CommandQueue.Peek()，若 Pending 的声明没有处于 Declaring 的反制声明排队，则直接批准。"
BattleWorld o-- CommandSystem
BattleWorld o-- RuleEngine
BattleWorld o-- Entity

class TurnManager {
    -List~Entity~ activeSequence
    -int currentIdx
    -TurnState state
    -int roundNumber
    -Entity currentEntityConfirmed
    +Entity CurrentEntity
    +void Reset(...)
    +void TryAdvance(RuleEngine, CommandSystem)
    +void ConfirmTurnStart(Entity e)
    +void RequestTurnEnd(Entity e)
    +IReadOnlyList~Entity~ GetTurnOrder()
}

note for TurnManager "仅管理行动权：Active / Ending / PostEnding
不参与反应与规则执行"

note for TurnManager "当前实现仅使用 TurnState.Active / TurnState.Ending；PostEnding 仅在枚举中预留，尚未启用。"

%% ======================
%% Entity / Component
%% ======================

class Entity {
    -List~IComponent~ components
}

note for Entity "战斗基础单元：纯数据容器
（继承 IBattleBase 提供 InstanceId）"

IBattleBase <|-- Entity

class IComponent

IBattleBase <|-- IComponent
Entity o-- IComponent

class ConditionComp {
    -List~ICondition~ activeConditions
    +AddCondition(ICondition c)
    +RemoveCondition(ICondition c)
    +RemoveExpired()
    +GetByInterest(ConditionInterest interest) IEnumerable~ICondition~
}

IComponent <|-- ConditionComp

class PositionComp {
    -Vector2I gridPos
    -Vector3 worldPos
}
class CharacterComp {
    -int[6] attributes
    -int[6] attribModifiers
    -int[6] saveModifiers
    -int initiatives
    -int passivePerception
    -CharacterSizeType size
    -HashSet~Tag~ tags
}
class HealthComp {
    -int hpMax
    -int hpLeft
    -int tempHp
}
class BattleResComp {
    -int[ActionType.Max] actionLeft
    -int moveDistanceLeft
}
class CasterResComp {
    -int[9] slotLeft
}
class AIControllerComp
class PlayerControllerComp

IComponent <|-- PositionComp
IComponent <|-- CharacterComp
IComponent <|-- HealthComp
IComponent <|-- BattleResComp
IComponent <|-- CasterResComp
IComponent <|-- AIControllerComp
IComponent <|-- PlayerControllerComp
ICommandSource <|-- PlayerControllerComp
ICommandSource <|-- AIControllerComp

%% ======================
%% Command Input (Debug/Replay)
%% ======================

class CommandInputSystem {
    -List~ICommandSource~ sources
    +AddSource(ICommandSource source)
    +Clear()
    +TickCommandInputPhase(BattleWorld world, int frameId)
}

note for CommandInputSystem "命令生产与回放入口
Live：Tick sources 产生命令并记录
Replay：按 frameId 从 log 读取并注入命令"

note for CommandInputSystem "当前实现：无输入模式/回放/CommandLog。sources 为 IControllerComp，必须返回已包好的命令（Declare 由 Controller 负责）。"
class ICommandSource {
    +CollectCommands(BattleWorld world, Entity activeEntity, int frameId) IEnumerable~IBattleCommand~
}

CommandInputSystem o-- ICommandSource

%% ======================
%% Command System (Queue + Declarations)
%% ======================

class CommandSystem {
    -CommandQueue queue
    +Enqueue(IBattleCommand cmd)
    +ExecuteFrameBatch(BattleWorld world)
    +AdjudicateDeclarations(BattleWorld world)
}

note for CommandSystem "决策层封装
- CommandQueue：本帧批执行 ExecuteFrameBatch
- pendingDeclarations：Pending 声明集合（两阶段提交）
- AdjudicateDeclarations：解析反制链，标记 Approved/Rejected，并提交 Approved 内容命令"

BattleWorld o-- CommandSystem
CommandSystem o-- CommandQueue

class IBattleCommand {
    +Execute(BattleWorld world, BattleLogger logger)
}

IBattleBase <|-- IBattleCommand
CommandQueue --> IBattleCommand

note for IBattleCommand "命令（决策层原子行为）
Command.Execute 禁止再“直接”递归执行同批次命令（依赖 ExecuteFrameBatch 快照边界）"

class CommandQueue {
    -Queue~IBattleCommand~ commands
    -int frameBatchCount
    +Enqueue(IBattleCommand cmd)
    +ExecuteFrameBatch(BattleWorld world)
}

note for CommandQueue "执行本帧快照批次：frameBatchCount = Count
循环 frameBatchCount 次 Dequeue+Execute
本帧新入队命令自动留到下一帧"

IBattleCommand <|-- DeclareCommand
IBattleCommand <|-- AttackCommand
IBattleCommand <|-- CastSpellCommand
IBattleCommand <|-- MoveCommand
IBattleCommand <|-- ReactionCommand
IBattleCommand <|-- LegendaryActionCommand

%% ======================
%% Declaration / Counter Chain
%% ======================

class DeclareCommand {
    +IBattleCommand Content
    +DeclarationState State  %% Declaring/Pending/Approved/Rejected
    +DeclareCommand Root
    +OnDeclaring()  %% publish DeclareEvent
}

note for DeclareCommand "所有主动能力统一先 Declare（两阶段提交）
Declaring：发布 DeclareEvent → State=Pending → 加入 pendingDeclarations → 重新入队
Pending：等待裁决
Approved：执行 Content.Execute（或提交给系统继续执行）
Rejected：丢弃"

class ReactionCommand {
    +ReactionType Type
}

class CounterCommand {
    +DeclareCommand Target
    +DeclareCommand Root
}

class CounterSpellCommand

ReactionCommand <|-- CounterCommand
CounterCommand <|-- CounterSpellCommand

note for CounterCommand "否决型反应（反制链的一环）
目标是 DeclareCommand（counteredCmd），成功则将其 State=Rejected
AdjudicationPhase 只关心 DeclareCommand 与 CounterCommand"

%% ======================
%% Rule System
%% ======================

class RuleEngine {
    -Queue~IRuleStep~ steps
    -int frameBatchCount
    +Enqueue(IRuleStep step, int submitterInstanceId)
    +ExecuteFrameBatch(BattleWorld world)
    +FlushScheduled(IRuleContext ctx)
}

note for RuleEngine "纯规则执行器（无决策）
单 FIFO + ExecuteFrameBatch 快照边界
Step 在执行过程中新增的 Step 自动延迟到下一帧"

BattleWorld o-- RuleEngine
RuleEngine --> IRuleStep

class IRuleStep {
    +Execute(RuleEngine engine, BattleWorld world, BattleLogger logger)
}

IRuleStep -- IRuleContext
IBattleBase <|-- IRuleStep

note for IRuleStep "规则原子步骤（执行器）
禁止直接操作组件；应通过 engine 的受控接口
如需产生后续效果：通过 ctx.Schedule(...) 提交 Step（下一帧）"

IRuleStep <|-- AttackStep
IRuleStep <|-- SavingThrowStep
IRuleStep <|-- DamageStep
IRuleStep <|-- ApplyConditionStep
IRuleStep <|-- ResourceConsumeStep
IRuleStep <|-- MoveStep

%% ======================
%% Rule Context + Schedule
%% ======================

class IRuleContext {
    +bool IsCancelled
    +Schedule(IRuleStep step, int submitterInstanceId)
    +GetScheduled() IReadOnlyList
}

IBattleBase <|-- IRuleContext

note for IRuleContext "规则上下文（数据载体）
- Schedule(step, submitterId)：提交后续 Step（由 batch 边界保证下一帧执行）
- submitterInstanceId：用于 Trace/Replay 关联提交者（Condition/Step/Command 等）
- OriginKey：用于因果链追踪（可先用 FrameId+Seq 生成）"

note for IRuleContext "当前实现：IRuleContext 没有 Engine/FrameId/OriginKey，也没有 Cancel()，只保留 Schedule 与 IsCancelled。"
class AttackContext {
    +Entity Attacker
    +Entity Defender
    +int AttackBonus
    +int DefenderACBonus
    +WeaponData Weapon
    +bool IsSpellAttack
    +bool HasAdvantage
    +bool HasDisAdvantage
    +int AttackRoll
    +bool IsHit
    +bool IsCritical
}
class DamageContext {
    +Entity Source
    +Entity Target
    +bool IsReactive
    +bool IsMeleeHit
    +bool IsCritical
    +List~DamageEntry~ Damages
}
class SavingThrowContext {
    +Entity Source
    +Entity Target
    +AbilityType Ability
    +int DC
    +int SaveBonus
    +int SaveRoll
    +bool IsSuccess
}
class MoveContext {
    +Entity Mover
    +int FromX
    +int FromY
    +int ToX
    +int ToY
}
class HealContext {
    +Entity Source
    +Entity Target
    +int HealAmount
}
class StartTurnContext {
    +Entity Entity
}
class EndTurnContext {
    +Entity Entity
}

IRuleContext <|-- AttackContext
IRuleContext <|-- DamageContext
IRuleContext <|-- SavingThrowContext
IRuleContext <|-- MoveContext

class DamageEntry {
    +DamageType Type
    +int Amount
}
DamageContext --> DamageEntry

%% ======================
%% Condition (Rule Modifier)
%% ======================

class ICondition {
    +Entity Owner
    +DurationSpec Duration
    +int Stacks
    +ConditionInterest Interest
    +bool IsExpired
    +Modify(IRuleContext ctx)
}

IBattleBase <|-- ICondition

note for ICondition "Condition = Buff 超集（规则修饰器）
- 只读 Owner
- Duration/Stacks
- Modify(ctx)：可修改 ctx，也可通过 ctx.Schedule(...) 提交后续 Step（下一帧）
- 不订阅事件，不操作 BattleWorld，不直接改组件"

ICondition <|-- MageArmorCondition
ICondition <|-- ShieldCondition

ConditionComp o-- ICondition

%% ======================
%% Event System (暂搁置细分)
%% ======================

class IBattleEvent {
    +DescribeLog(BattleWorld world) string
}

IBattleBase <|-- IBattleEvent

class EventBus {
    +Publish(IBattleEvent e)
    +DispatchBuffered(BattleWorld world)
    +Subscribe(IEventListener l)
    +Clear()
}

class IEventListener {
    +OnEvent(IBattleEvent e)
}

BattleWorld o-- EventBus
EventBus -- IBattleEvent
IEventListener -- IBattleEvent
```