# RuleEngine 模块规范

> 对应原始设计：`core_class_description.md` §5（Rule 系统）, `case1.md`（攻击结算）, `case2.md`（反伤）

---

## 1. 定位

RuleEngine 是**纯规则执行引擎**：
- 执行 IRuleStep 队列
- 快照边界分帧推进
- 保证确定性、可调试

**不负责**：决策、反制裁决、UI 输入、暂停

---

## 2. RuleEngine 结构

```lua
---@class RuleEngine
---@field _queue IRuleStep[]

function RuleEngine.new()
    return {
        _type = "RuleEngine",
        _queue = {},
    }
end

-- 入队（附带提交者 InstanceId 用于 Trace）
function RuleEngine:enqueue(step, submitterId)
    step._submitterId = submitterId
    table.insert(self._queue, step)
end

-- 快照边界执行
function RuleEngine:executeFrameBatch(world)
    local batchCount = #self._queue
    for i = 1, batchCount do
        local step = table.remove(self._queue, 1)
        step:execute(self, world, world.logger)
    end
end

-- 将 Context 中 scheduled 的 step 入队（下一帧执行）
function RuleEngine:flushScheduled(ctx)
    for _, entry in ipairs(ctx:getScheduled()) do
        self:enqueue(entry.step, entry.submitterId)
    end
end
```

---

## 3. IRuleStep 约定

```lua
---@class IRuleStep
---@field _type string
---@field instanceId number
---@field _submitterId number|nil  -- 由 RuleEngine.enqueue 设置
---@field execute fun(self, engine: RuleEngine, world: BattleWorld, logger: BattleLogger)
```

**规则**：
- **必须可分帧**：复杂行为拆成多个 Step
- **不做决策**：不弹 UI、不询问玩家、不选择目标
- **不订阅事件**：由队列驱动
- **受控写组件**：通过明确的修改调用，不散落写

---

## 4. IRuleContext 约定

```lua
---@class IRuleContext
---@field _type string
---@field instanceId number
---@field isCancelled boolean
---@field _scheduled table[]  -- {step, submitterId}

function RuleContext.new(contextType)
    return {
        _type = contextType,
        instanceId = BattleBase.nextId(),
        isCancelled = false,
        _scheduled = {},
    }
end

-- 提交后续 Step（下一帧执行）
function RuleContext:schedule(step, submitterId)
    table.insert(self._scheduled, {
        step = step,
        submitterId = submitterId,
    })
end

function RuleContext:getScheduled()
    return self._scheduled
end
```

---

## 5. Condition 修饰流程

每个 RuleStep 执行时，需要让相关 Entity 的 Condition 修饰 Context：

```lua
-- 通用模式：收集 Condition → 逐一 modify → 检查取消 → 应用结果
local function applyConditionModifiers(entity, interestFlag, ctx)
    local condComp = entity:conditions()
    if not condComp then return end
    local conditions = condComp:getByInterest(interestFlag)
    for _, cond in ipairs(conditions) do
        cond:modify(ctx)
        if ctx.isCancelled then break end
    end
end
```

---

## 6. 具体 RuleStep

### 6.1 AttackStep

```lua
---@class AttackStep : IRuleStep
---@field attacker Entity
---@field defender Entity
---@field weapon WeaponData
---@field isSpellAttack boolean

function AttackStep.new(attacker, defender, weapon, isSpellAttack)
    local step = {
        _type = "AttackStep",
        instanceId = BattleBase.nextId(),
    }

    step.execute = function(self, engine, world, logger)
        -- 1. 构建 AttackContext
        local ctx = AttackContext.new(attacker, defender, weapon, isSpellAttack)

        -- 2. Condition 修饰（攻击方 + 防御方）
        applyConditionModifiers(attacker, ConditionInterest.ATTACK, ctx)
        applyConditionModifiers(defender, ConditionInterest.ATTACK, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 3. 攻击检定（使用 DnDRules）
        ctx.attackRoll = world.rng:roll(20)
        local totalAttack = ctx.attackRoll + ctx.attackBonus
        ctx.isCritical = (ctx.attackRoll == 20)
        ctx.isHit = ctx.isCritical or (totalAttack >= defender:character().ac + ctx.defenderACBonus)

        -- 4. 发布事件（表现层用）
        world.eventBus:publish(AttackResultEvent.new(ctx))

        -- 5. 命中 → schedule DamageStep
        if ctx.isHit then
            local damages = DnDRules.rollWeaponDamage(weapon, ctx.isCritical)
            ctx:schedule(
                DamageStep.new(attacker, defender, damages, {
                    isMeleeHit = (weapon.range == "melee"),
                    isCritical = ctx.isCritical,
                }),
                self.instanceId
            )
        end

        -- 6. flush scheduled steps
        engine:flushScheduled(ctx)
    end

    return step
end
```

### 6.2 DamageStep

```lua
function DamageStep.new(source, target, damages, opts)
    opts = opts or {}
    local step = {
        _type = "DamageStep",
        instanceId = BattleBase.nextId(),
    }

    step.execute = function(self, engine, world, logger)
        -- 1. 构建 DamageContext
        local ctx = DamageContext.new(source, target, damages)
        ctx.isReactive = opts.isReactive or false
        ctx.isMeleeHit = opts.isMeleeHit or false
        ctx.isCritical = opts.isCritical or false

        -- 2. Condition 修饰（来源方 + 目标方）
        applyConditionModifiers(source, ConditionInterest.DAMAGE, ctx)
        applyConditionModifiers(target, ConditionInterest.DAMAGE, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 3. 计算最终伤害并应用
        local totalDamage = 0
        for _, entry in ipairs(ctx.damages) do
            totalDamage = totalDamage + entry.amount
        end

        local health = target:health()
        -- 先扣 tempHp
        if health.tempHp > 0 then
            local absorbed = math.min(health.tempHp, totalDamage)
            health.tempHp = health.tempHp - absorbed
            totalDamage = totalDamage - absorbed
        end
        health.hpLeft = math.max(0, health.hpLeft - totalDamage)

        -- 4. 发布事件
        world.eventBus:publish(DamageEvent.new(ctx, totalDamage))

        -- 5. flush（Condition 可能 schedule 了反伤、移除自身等）
        engine:flushScheduled(ctx)
    end

    return step
end
```

### 6.3 SavingThrowStep

```lua
function SavingThrowStep.new(source, target, ability, dc, onSuccess, onFailure)
    local step = {
        _type = "SavingThrowStep",
        instanceId = BattleBase.nextId(),
    }

    step.execute = function(self, engine, world, logger)
        local ctx = SavingThrowContext.new(source, target, ability, dc)

        -- Condition 修饰
        applyConditionModifiers(target, ConditionInterest.SAVE, ctx)

        -- 检定
        ctx.saveRoll = world.rng:roll(20)
        local charComp = target:character()
        local abilityIdx = AbilityIndex[ability]
        ctx.saveBonus = charComp.saveModifiers[abilityIdx] or 0
        ctx.isSuccess = (ctx.saveRoll + ctx.saveBonus >= dc)

        -- 发布事件
        world.eventBus:publish(SavingThrowEvent.new(ctx))

        -- 根据结果 schedule 后续步骤
        if ctx.isSuccess and onSuccess then
            onSuccess(ctx, self.instanceId)
        elseif not ctx.isSuccess and onFailure then
            onFailure(ctx, self.instanceId)
        end

        engine:flushScheduled(ctx)
    end

    return step
end
```

### 6.4 ApplyConditionStep

```lua
function ApplyConditionStep.new(target, conditionFactory, params)
    local step = {
        _type = "ApplyConditionStep",
        instanceId = BattleBase.nextId(),
    }

    step.execute = function(self, engine, world, logger)
        local condition = conditionFactory(target, params)
        local condComp = target:conditions()
        condComp:add(condition)
        world.eventBus:publish(ConditionAppliedEvent.new(target, condition))
    end

    return step
end
```

### 6.5 ResourceConsumeStep

```lua
function ResourceConsumeStep.new(entity, resourceType, amount)
    local step = {
        _type = "ResourceConsumeStep",
        instanceId = BattleBase.nextId(),
    }

    step.execute = function(self, engine, world, logger)
        local res = entity:battleRes()
        if resourceType == "action" then
            res.actionLeft = res.actionLeft - amount
        elseif resourceType == "bonusAction" then
            res.bonusActionLeft = res.bonusActionLeft - amount
        elseif resourceType == "reaction" then
            res.reactionLeft = res.reactionLeft - amount
        elseif resourceType == "movement" then
            res.moveDistanceLeft = res.moveDistanceLeft - amount
        elseif resourceType == "spellSlot" then
            local caster = entity:casterRes()
            if caster and caster.slotLeft[amount] then
                caster.slotLeft[amount] = caster.slotLeft[amount] - 1
            end
        end
    end

    return step
end
```

### 6.6 MoveStep

```lua
function MoveStep.new(mover, toX, toY)
    local step = {
        _type = "MoveStep",
        instanceId = BattleBase.nextId(),
    }

    step.execute = function(self, engine, world, logger)
        local pos = mover:position()
        local ctx = MoveContext.new(mover, pos.gridX, pos.gridY, toX, toY)

        applyConditionModifiers(mover, ConditionInterest.MOVE, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 计算路径和消耗
        local path = world.gridMap:findPath(pos.gridX, pos.gridY, toX, toY)
        local distance = #path
        local res = mover:battleRes()

        if distance <= res.moveDistanceLeft then
            pos.gridX = toX
            pos.gridY = toY
            res.moveDistanceLeft = res.moveDistanceLeft - distance
            world.eventBus:publish(MoveEvent.new(ctx, path))
        end

        engine:flushScheduled(ctx)
    end

    return step
end
```

### 6.7 StartTurnStep / EndTurnStep

```lua
function StartTurnStep.new(entity)
    local step = { _type = "StartTurnStep", instanceId = BattleBase.nextId() }
    step.execute = function(self, engine, world, logger)
        -- 重置回合资源
        local res = entity:battleRes()
        local char = entity:character()
        res.actionLeft = 1
        res.bonusActionLeft = 1
        res.reactionLeft = 1
        res.moveDistanceLeft = char.speed

        -- 构建 Context，让 Condition 处理回合开始效果
        local ctx = StartTurnContext.new(entity)
        applyConditionModifiers(entity, ConditionInterest.TURN, ctx)

        -- 移除过期 Condition
        entity:conditions():removeExpired()

        world.eventBus:publish(TurnStartEvent.new(entity))
        engine:flushScheduled(ctx)
    end
    return step
end

function EndTurnStep.new(entity)
    local step = { _type = "EndTurnStep", instanceId = BattleBase.nextId() }
    step.execute = function(self, engine, world, logger)
        local ctx = EndTurnContext.new(entity)
        applyConditionModifiers(entity, ConditionInterest.TURN, ctx)
        world.eventBus:publish(TurnEndEvent.new(entity))
        engine:flushScheduled(ctx)
    end
    return step
end
```

---

## 7. Step 执行流程总结

```
Command.execute()
  └─► RuleEngine.enqueue(RuleStep)
        └─► RuleStep.execute()
              ├─ 构建 Context
              ├─ applyConditionModifiers() → Condition.modify(ctx)
              │                                └─ ctx:schedule(后续Step)
              ├─ 计算结果 / 修改组件
              ├─ eventBus:publish(Event)
              └─ engine:flushScheduled(ctx) → 后续 Step 入队下一帧
```

---

## 8. 约束

1. **RuleStep 不做决策**：不弹 UI、不选目标
2. **RuleStep 不订阅事件**：由队列驱动
3. **快照边界**：本帧新 enqueue 的 Step 下一帧执行
4. **受控写**：只修改 Step 明确涉及的组件字段
5. **Condition 通过 schedule 产生后续**：不直接改组件

---

*最后更新: 2026-03-02*
