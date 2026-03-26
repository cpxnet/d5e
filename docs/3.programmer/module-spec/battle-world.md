# BattleWorld 模块规范

> 对应原始设计：`core_class_description.md` §2, `battle_mainloop.md`

---

## 1. 定位

BattleWorld 是战斗域的**顶层调度器**与**唯一主循环入口**。

**负责**：
- 按固定 Phase 顺序驱动各子系统
- 维护逻辑帧号 `frameId`
- 管理战斗状态（Running / WaitingPresentation / BattleEnding）
- 提供实体查询接口

**不负责**：
- 不生成 Command（由 CommandInputSystem / CommandSource 生成）
- 不执行规则（交给 RuleEngine）
- 不做反制裁决（交给 CommandSystem.adjudicate）
- 不订阅事件做游戏逻辑

---

## 2. 数据结构

```lua
---@class BattleWorld
---@field instanceId number
---@field frameId number             -- 逻辑帧号，每次 update() 递增
---@field state string               -- "running" | "waitingPresentation" | "ending"
---@field entities Entity[]
---@field gridMap GridMap             -- 战场网格（复用现有 BattleGrid）
---@field rng BattleRNG              -- 确定性随机数
---@field logger BattleLogger
---@field eventBus EventBus
---@field turnManager TurnManager
---@field commandInput CommandInputSystem
---@field commandSystem CommandSystem
---@field ruleEngine RuleEngine
```

---

## 3. 五阶段主循环

```lua
function BattleWorld:update()
    if self.state ~= "running" then return end

    self.frameId = self.frameId + 1

    -- Phase 1: CommandInputPhase
    --   从 Player/AI Controller 收集命令，注入 CommandSystem
    self.commandInput:tick(self, self.frameId)

    -- Phase 2: CommandExecutePhase
    --   执行本帧快照批次的命令
    --   DeclareCommand 在此 Declaring → Pending 并发布 DeclareEvent
    self.commandSystem:executeFrameBatch(self)

    -- Phase 3: EventPhase
    --   派发缓冲事件，Controller 可能产生反制命令
    self.eventBus:dispatchBuffered(self)

    -- Phase 4: AdjudicationPhase
    --   裁决 Pending 声明，Approved / Rejected
    self.commandSystem:adjudicate(self)

    -- Phase 5: RulePhase
    --   执行本帧快照批次的 RuleStep
    self.ruleEngine:executeFrameBatch(self)

    -- 帧末：回合推进检查
    self.turnManager:tryAdvance(self.ruleEngine, self.commandSystem)

    -- 帧末：战斗结束检查
    self:checkBattleEnd()
end
```

### Phase 详细说明

| Phase | 入口 | 输入 | 输出 |
|-------|------|------|------|
| P1 CommandInput | `commandInput:tick()` | Controller 决策 | 命令入队 CommandSystem |
| P2 CommandExecute | `commandSystem:executeFrameBatch()` | CommandQueue 快照 | Pending 声明 + DeclareEvent |
| P3 Event | `eventBus:dispatchBuffered()` | 缓冲事件 | 反制命令入队 |
| P4 Adjudication | `commandSystem:adjudicate()` | Pending 声明 + Counter | Approved/Rejected |
| P5 Rule | `ruleEngine:executeFrameBatch()` | RuleStep 快照 | 组件数据变更 |

---

## 4. 状态管理

```lua
local WorldState = {
    RUNNING               = "running",
    WAITING_PRESENTATION  = "waitingPresentation",  -- 等待表现层演出完毕
    ENDING                = "ending",               -- 战斗结束
}
```

- `running`：正常推进主循环
- `waitingPresentation`：逻辑帧暂停，等待表现层回调 `world:resumeFromPresentation()`
- `ending`：战斗结束，不再推进

**表现层同步机制**：

```lua
-- 逻辑帧执行完毕后，检查是否有待演出的事件
function BattleWorld:update()
    -- ... 五阶段 ...

    -- 如果本帧产生了需要演出的事件，暂停等待
    if self.eventBus:hasPendingPresentation() then
        self.state = WorldState.WAITING_PRESENTATION
    end
end

-- 表现层演出完毕后调用
function BattleWorld:resumeFromPresentation()
    if self.state == WorldState.WAITING_PRESENTATION then
        self.state = WorldState.RUNNING
    end
end
```

---

## 5. 实体查询接口

BattleWorld 提供**只读**查询，避免外部直接遍历 entities：

```lua
function BattleWorld:findEntityById(instanceId) -> Entity|nil
function BattleWorld:getEntitiesInRange(gridPos, range) -> Entity[]
function BattleWorld:getTeamEntities(team) -> Entity[]
function BattleWorld:getAllEntities() -> Entity[]  -- 只读副本
function BattleWorld:getPlayerController() -> PlayerControllerComp|nil
```

**写操作**必须通过 Command → RuleEngine → RuleStep 路径。

---

## 6. 工厂函数

```lua
function BattleWorld.new(config)
    local world = {
        _type = "BattleWorld",
        instanceId = BattleBase.nextId(),
        frameId = 0,
        state = WorldState.RUNNING,
        entities = {},
        gridMap = config.gridMap,
        rng = BattleRNG.new(config.seed),
        logger = BattleLogger.new(),
        eventBus = EventBus.new(),
        turnManager = TurnManager.new(),
        commandInput = CommandInputSystem.new(),
        commandSystem = CommandSystem.new(),
        ruleEngine = RuleEngine.new(),
    }
    -- 方法绑定...
    return world
end
```

---

## 7. 与现有代码的关系

| 现有模块 | 对应新模块 | 处理方式 |
|---------|-----------|---------|
| BattleManager.lua (UpdateAI) | BattleWorld + CommandSystem | 替换 |
| BattleGrid.lua | GridMap（保留复用） | 包装 |
| DnDRules.lua | 被 RuleStep 内部调用 | 保留 |
| ReactionSystem.lua | DeclareCommand + CounterCommand + Adjudicate | 替换 |
| StatusEffects.lua | ConditionComp + 具体 Condition | 替换 |
| BattleVFX.lua / BattleUI.lua | 表现层，订阅 EventBus | 适配 |

---

## 8. 约束

1. **BattleWorld.update() 必须是确定性的**：同一 seed + 同一命令序列 → 同一结果
2. **Phase 顺序不可变**：P1 → P2 → P3 → P4 → P5，不可跳过或重排
3. **BattleWorld 不做具体规则**：不出现 "if spell == fireball" 之类的代码
4. **单例模式**：一场战斗只有一个 BattleWorld 实例

---

*最后更新: 2026-03-02*
