# Command 系统模块规范

> 对应原始设计：`core_class_description.md` §3（CommandInputSystem）, §4（Command 系统）, `case3.md`（反制链时序）

---

## 1. 概述

Command 系统是**决策层**，负责：
- 收集命令（CommandInputSystem）
- 排队执行（CommandQueue + 快照分帧）
- 两阶段提交（DeclareCommand）
- 反制链裁决（AdjudicationPhase）

核心哲学：**所有主动能力必须先 Declare，确保可反制/可仲裁。**

---

## 2. IBattleCommand 约定

所有 Command 都是 table，满足以下约定：

```lua
---@class IBattleCommand
---@field _type string
---@field instanceId number
---@field execute fun(self, world: BattleWorld, logger: BattleLogger)
```

**Command.execute() 规则**：
- 可以向 RuleEngine 提交 RuleStep
- 可以向 CommandSystem 提交新 Command（下一帧执行）
- **禁止**直接修改 Component 数据
- **禁止**递归执行同批次命令

---

## 3. CommandQueue

```lua
---@class CommandQueue
---@field _queue IBattleCommand[]

function CommandQueue.new()
    return {
        _type = "CommandQueue",
        _queue = {},
    }
end

function CommandQueue:enqueue(cmd)
    table.insert(self._queue, cmd)
end

function CommandQueue:peek()
    return self._queue[1]
end

function CommandQueue:isEmpty()
    return #self._queue == 0
end

-- 快照边界执行：只执行本帧已有的命令
function CommandQueue:executeFrameBatch(world, logger)
    local batchCount = #self._queue
    for i = 1, batchCount do
        local cmd = table.remove(self._queue, 1)
        cmd:execute(world, logger)
    end
end
```

**快照边界**保证：执行过程中新入队的命令自动延迟到下一帧。

---

## 4. CommandSystem

```lua
---@class CommandSystem
---@field queue CommandQueue

function CommandSystem.new()
    return {
        _type = "CommandSystem",
        queue = CommandQueue.new(),
    }
end

function CommandSystem:enqueue(cmd)
    self.queue:enqueue(cmd)
end

function CommandSystem:executeFrameBatch(world)
    self.queue:executeFrameBatch(world, world.logger)
end

function CommandSystem:adjudicate(world)
    -- 见 §7 AdjudicationPhase
end
```

---

## 5. DeclareCommand（两阶段提交）

```lua
---@class DeclareCommand : IBattleCommand
---@field content IBattleCommand  -- 真正要执行的内容
---@field state string            -- "declaring"|"pending"|"approved"|"rejected"
---@field sourceEntity Entity     -- 发起者
---@field root DeclareCommand|nil -- 反制链根节点

function DeclareCommand.new(sourceEntity, contentCmd)
    local decl = {
        _type = "DeclareCommand",
        instanceId = BattleBase.nextId(),
        content = contentCmd,
        state = "declaring",
        sourceEntity = sourceEntity,
        root = nil,
    }
    decl.root = decl  -- 默认自己就是根

    decl.execute = function(self, world, logger)
        if self.state == "declaring" then
            -- 广播 DeclareEvent
            world.eventBus:publish(DeclareEvent.new(self))
            self.state = "pending"
            -- 重新入队等待裁决
            world.commandSystem:enqueue(self)

        elseif self.state == "pending" then
            -- 还没被裁决，继续等待
            world.commandSystem:enqueue(self)

        elseif self.state == "approved" then
            -- 已批准，执行内容
            logger:log("Declare approved: " .. self.content._type)
            self.content:execute(world, logger)

        elseif self.state == "rejected" then
            -- 被反制，丢弃
            logger:log("Declare rejected: " .. self.content._type)
            world.eventBus:publish(DeclareRejectedEvent.new(self))
        end
    end

    return decl
end
```

### 状态流转

```
Declaring ──(P2: execute)──► Pending ──(P4: adjudicate)──► Approved ──(下一帧 P2)──► Content.Execute
                                                       └──► Rejected ──(下一帧 P2)──► 丢弃
```

### 反制窗口

反制窗口 = DeclareCommand 从 Declaring 转为 Pending 的那一帧的 EventPhase（P3）。
Controller 在 P3 收到 DeclareEvent 后，可以发起 CounterDeclare。

---

## 6. 具体 Command 类型

### AttackCommand

```lua
function AttackCommand.new(attacker, defender, weapon)
    return {
        _type = "AttackCommand",
        instanceId = BattleBase.nextId(),
        attacker = attacker,
        defender = defender,
        weapon = weapon,
        execute = function(self, world, logger)
            -- 消耗动作资源
            world.ruleEngine:enqueue(
                ResourceConsumeStep.new(self.attacker, "action", 1),
                self.instanceId
            )
            -- 提交攻击步骤
            world.ruleEngine:enqueue(
                AttackStep.new(self.attacker, self.defender, self.weapon),
                self.instanceId
            )
        end,
    }
end
```

### CastSpellCommand

```lua
function CastSpellCommand.new(caster, spellData, targets, castLevel)
    return {
        _type = "CastSpellCommand",
        instanceId = BattleBase.nextId(),
        caster = caster,
        spellData = spellData,
        targets = targets,       -- Entity | Entity[] | {gridX, gridY}
        castLevel = castLevel,   -- 实际施法环位
        execute = function(self, world, logger)
            -- 消耗法术位
            if self.castLevel > 0 then
                world.ruleEngine:enqueue(
                    ResourceConsumeStep.new(self.caster, "spellSlot", self.castLevel),
                    self.instanceId
                )
            end
            -- 消耗动作类型
            local actionType = self.spellData.castTime or "action"
            world.ruleEngine:enqueue(
                ResourceConsumeStep.new(self.caster, actionType, 1),
                self.instanceId
            )
            -- 根据法术类型提交不同的 RuleStep
            -- （由 SpellResolver 模块根据 spellData 生成步骤序列）
            SpellResolver.resolve(world, self)
        end,
    }
end
```

### MoveCommand

```lua
function MoveCommand.new(mover, targetGridX, targetGridY)
    return {
        _type = "MoveCommand",
        instanceId = BattleBase.nextId(),
        mover = mover,
        targetGridX = targetGridX,
        targetGridY = targetGridY,
        execute = function(self, world, logger)
            world.ruleEngine:enqueue(
                MoveStep.new(self.mover, self.targetGridX, self.targetGridY),
                self.instanceId
            )
        end,
    }
end
```

### EndTurnCommand

```lua
function EndTurnCommand.new(entity)
    return {
        _type = "EndTurnCommand",
        instanceId = BattleBase.nextId(),
        entity = entity,
        execute = function(self, world, logger)
            world.turnManager:requestTurnEnd(self.entity)
        end,
    }
end
```

---

## 7. 反制链

### CounterCommand

```lua
---@class CounterCommand : IBattleCommand
---@field counteredDecl DeclareCommand  -- 被反制的声明
---@field root DeclareCommand           -- 反制链根

function CounterCommand.new(counteredDecl)
    return {
        _type = "CounterCommand",
        instanceId = BattleBase.nextId(),
        counteredDecl = counteredDecl,
        root = counteredDecl.root,
        execute = function(self, world, logger)
            -- 成功反制：将目标标记为 Rejected
            self.counteredDecl.state = "rejected"
            logger:log("Counter success: " .. self.counteredDecl.content._type)
        end,
    }
end
```

### CounterSpellCommand

```lua
function CounterSpellCommand.new(caster, counteredDecl, castLevel)
    local base = CounterCommand.new(counteredDecl)
    base._type = "CounterSpellCommand"
    base.caster = caster
    base.castLevel = castLevel

    local origExecute = base.execute
    base.execute = function(self, world, logger)
        -- 消耗反应
        world.ruleEngine:enqueue(
            ResourceConsumeStep.new(self.caster, "reaction", 1),
            self.instanceId
        )
        -- 消耗法术位
        if self.castLevel > 0 then
            world.ruleEngine:enqueue(
                ResourceConsumeStep.new(self.caster, "spellSlot", self.castLevel),
                self.instanceId
            )
        end
        -- 判定是否需要检定（高环自动成功，低环需要检定）
        -- 简化：先直接成功，后续可加 AbilityCheckStep
        origExecute(self, world, logger)
    end

    return base
end
```

---

## 8. AdjudicationPhase 裁决逻辑

```lua
function CommandSystem:adjudicate(world)
    -- 遍历队列中所有命令
    -- 1. 收集所有 state=="declaring" 的 DeclareCommand(CounterCommand)
    -- 2. 对每个 state=="pending" 的 DeclareCommand:
    --    - 检查是否有对应的 declaring Counter 指向它
    --    - 没有 → state = "approved"
    --    - 有 → 不操作，等 Counter 自身被裁决
    -- 3. rejected 状态的不操作

    local declaringCounters = {}  -- 正在 declaring 的反制命令

    -- 第一遍：收集 declaring 状态的 Counter
    for _, cmd in ipairs(self.queue._queue) do
        if cmd._type == "DeclareCommand" and cmd.state == "declaring" then
            if cmd.content._type == "CounterSpellCommand"
                or cmd.content._type == "CounterCommand" then
                declaringCounters[cmd.content.counteredDecl.instanceId] = cmd
            end
        end
    end

    -- 第二遍：裁决 pending 状态的 Declare
    for _, cmd in ipairs(self.queue._queue) do
        if cmd._type == "DeclareCommand" and cmd.state == "pending" then
            if not declaringCounters[cmd.instanceId] then
                cmd.state = "approved"
            end
            -- 有 counter 正在 declaring → 不操作，等下一帧
        end
    end
end
```

### 反制链时序（参考 case3.md）

```
F1: A 施法 → DeclareCommand(CastSpell).state = pending
    B 反制 A → DeclareCommand(Counter→A).state = declaring
F2: B 的 Counter → pending → C 反制 B → DeclareCommand(Counter→B).state = declaring
F3: C 的 Counter → pending → 无人反制 → approved
F4: C 的 Counter execute → B.state = rejected
    A 的 Declare 无 counter → approved
F5: A 的 CastSpell execute → 提交 RuleStep
```

---

## 9. CommandInputSystem

```lua
---@class CommandInputSystem
---@field sources ICommandSource[]

function CommandInputSystem.new()
    return {
        _type = "CommandInputSystem",
        sources = {},
    }
end

function CommandInputSystem:addSource(source)
    table.insert(self.sources, source)
end

function CommandInputSystem:tick(world, frameId)
    local activeEntity = world.turnManager:currentEntity()
    if not activeEntity then return end

    for _, source in ipairs(self.sources) do
        local commands = source:collectCommands(world, activeEntity, frameId)
        for _, cmd in ipairs(commands) do
            world.commandSystem:enqueue(cmd)
        end
    end
end
```

**注意**：CommandInputSystem 只做"收集 + 入队"，不做 Declare 包装。
Declare 由 Controller 自己负责（Controller 知道哪些能力需要 Declare）。

---

## 10. 约束

1. **所有主动能力必须 Declare**：包括攻击、施法、使用能力
2. **移动不需要 Declare**：移动是非声明性行为（除非 DM 特别规定）
3. **Command.execute 禁止直接改组件**：必须通过 RuleEngine.enqueue(RuleStep)
4. **反制窗口仅一帧**：Declaring → Pending 的那一帧 EventPhase
5. **CommandQueue 快照边界**：本帧新入队的命令下一帧执行

---

*最后更新: 2026-03-02*
