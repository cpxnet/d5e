---============================================================
--- DamageStep - 伤害结算规则步骤
--- 构建 DamageContext → Condition 修饰 → 扣减 HP → 发布事件
---============================================================

local BattleBase = require("battle.BattleBase")
local DamageContext = require("battle.rule.contexts.DamageContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest

local DamageStep = {}

---@param source table Entity
---@param target table Entity
---@param damages table[] {type:string, amount:number}[]
---@param opts table|nil {isReactive, isMeleeHit, isCritical}
---@return table
function DamageStep.new(source, target, damages, opts)
    opts = opts or {}
    local step = {
        _type = "DamageStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 1. 构建 Context
        local ctx = DamageContext.new(source, target, damages)
        ctx.isReactive = opts.isReactive or false
        ctx.isMeleeHit = opts.isMeleeHit or false
        ctx.isCritical = opts.isCritical or false

        -- 2. Condition 修饰（来源方 + 目标方）
        if source and source.isAlive then
            ConditionUtils.applyConditionModifiers(source, CI.DAMAGE, ctx)
        end
        ConditionUtils.applyConditionModifiers(target, CI.DAMAGE, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 3. 计算最终伤害
        local totalDamage = 0
        for _, entry in ipairs(ctx.damages) do
            totalDamage = totalDamage + entry.amount
        end
        -- 应用倍率（抗性/易伤）
        totalDamage = math.floor(totalDamage * ctx.damageMultiplier)
        totalDamage = math.max(0, totalDamage)

        -- 4. 扣减 HP
        local health = target:health()
        local absorbed = 0
        -- 先扣 tempHp
        if health.tempHp > 0 then
            absorbed = math.min(health.tempHp, totalDamage)
            health.tempHp = health.tempHp - absorbed
            totalDamage = totalDamage - absorbed
        end
        local actualDamage = math.min(health.hpLeft, totalDamage)
        health.hpLeft = health.hpLeft - actualDamage

        -- 5. 日志
        local dmgTypes = {}
        for _, entry in ipairs(ctx.damages) do
            table.insert(dmgTypes, string.format("%d %s", entry.amount, entry.type))
        end
        local totalApplied = absorbed + actualDamage
        logger:info(string.format(
            "%s 对 %s 造成 %d 点伤害 (%s)%s → HP %d/%d",
            source and source.name or "效果",
            target.name,
            totalApplied,
            table.concat(dmgTypes, "+"),
            absorbed > 0 and string.format(" (临时HP吸收%d)", absorbed) or "",
            health.hpLeft, health.hpMax
        ))

        -- 6. 发布事件
        world.eventBus:publish({
            _type = "DamageEvent",
            instanceId = BattleBase.nextId(),
            source = source,
            target = target,
            damages = ctx.damages,
            totalDamage = totalApplied,
            isCritical = ctx.isCritical,
            targetHpLeft = health.hpLeft,
            targetHpMax = health.hpMax,
            needsPresentation = true,
        })

        -- 7. 死亡检测
        if health.hpLeft <= 0 then
            target.isAlive = false
            logger:info(string.format("%s 倒下了!", target.name))
            world.eventBus:publish({
                _type = "EntityDeathEvent",
                instanceId = BattleBase.nextId(),
                entity = target,
                killer = source,
                needsPresentation = true,
            })
        end

        -- 8. flush（Condition 可能 schedule 了反伤等）
        engine:flushScheduled(ctx)
    end

    return step
end

return DamageStep
