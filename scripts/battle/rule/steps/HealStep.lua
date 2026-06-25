---============================================================
--- HealStep - 治疗结算规则步骤
--- 构建 HealContext → Condition 修饰 → 恢复 HP → 发布事件
---============================================================

local BattleBase = require("battle.BattleBase")
local RuleContext = require("battle.rule.RuleContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local RemoveConditionStep = require("battle.rule.steps.RemoveConditionStep")
local CI = BattleBase.ConditionInterest

local HealStep = {}

---@param source table|nil Entity 治疗者
---@param target table Entity 被治疗者
---@param healAmount number 治疗量
---@param healType string|nil 治疗类型描述（如 "cure_wounds"）
---@return table IRuleStep
function HealStep.new(source, target, healAmount, healType)
    local step = {
        _type = "HealStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 1. 构建 HealContext
        local ctx = RuleContext.new("HealContext")
        ctx.source = source
        ctx.target = target
        ctx.healAmount = healAmount
        ctx.healType = healType or "healing"
        ctx.healMultiplier = 1.0

        -- 2. Condition 修饰
        ConditionUtils.applyConditionModifiers(target, CI.HEAL, ctx)
        if source and source.isAlive then
            ConditionUtils.applyConditionModifiers(source, CI.HEAL, ctx)
        end

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 3. 计算最终治疗量
        local finalHeal = math.floor(ctx.healAmount * ctx.healMultiplier)
        finalHeal = math.max(0, finalHeal)

        -- 4. 恢复 HP
        local health = target:health()
        if not health then
            logger:warn(target.name .. " 没有 HealthComp")
            engine:flushScheduled(ctx)
            return
        end

        local oldHp = health.hpLeft
        health.hpLeft = math.min(health.hpMax, health.hpLeft + finalHeal)
        local actualHeal = health.hpLeft - oldHp

        -- 4b. 濒死恢复: 从 0HP 被治疗 → 恢复存活 + 重置死亡豁免 + 移除 unconscious
        local wasRevived = false
        if not target.isAlive and health.hpLeft > 0 and target.team == "player" then
            target.isAlive = true
            health.deathSaveSuccesses = 0
            health.deathSaveFailures = 0
            wasRevived = true
            logger:info(string.format("%s 从濒死中恢复!", target.name))
            world:log(string.format("%s 从濒死中恢复!", target.name))
            -- 移除 unconscious 状态
            ctx:schedule(RemoveConditionStep.new(target, nil, "unconscious"))
        end

        -- 5. 日志
        logger:info(string.format(
            "%s 治疗 %s %d 点 → HP %d/%d",
            source and source.name or "效果",
            target.name, actualHeal,
            health.hpLeft, health.hpMax
        ))
        world:log(string.format("%s 治疗 %s %d 点 → HP %d/%d",
            source and source.name or "效果", target.name, actualHeal,
            health.hpLeft, health.hpMax))

        -- 6. 发布事件
        world.eventBus:publish({
            _type = "HealEvent",
            instanceId = BattleBase.nextId(),
            source = source,
            target = target,
            healAmount = actualHeal,
            healType = ctx.healType,
            targetHpLeft = health.hpLeft,
            targetHpMax = health.hpMax,
            wasRevived = wasRevived,  -- 从濒死状态治愈时为 true，需要触发站起动画
            needsPresentation = true,
        })

        -- 7. flush
        engine:flushScheduled(ctx)
    end

    return step
end

return HealStep
