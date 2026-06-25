---============================================================
--- DamageStep - 伤害结算规则步骤
--- 构建 DamageContext → Condition 修饰 → 抗性/易伤/免疫 →
--- 扣减 HP → 濒死/即死判定 → 专注检定 → 发布事件
---============================================================

local BattleBase = require("battle.BattleBase")
local DamageContext = require("battle.rule.contexts.DamageContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local SavingThrowStep = require("battle.rule.steps.SavingThrowStep")
local ApplyConditionStep = require("battle.rule.steps.ApplyConditionStep")
local DamageTypes = require("battle.data.damage_types")
local Grid = require("BattleGrid")
local CI = BattleBase.ConditionInterest

--- 实体死亡时清除其格子占位，使其他单位可通行（死亡单位不占格）
local function clearDeadOccupant(entity)
    local pos = entity:position()
    if pos then
        Grid.RemoveUnit(pos.gridX, pos.gridY)
    end
end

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
        ctx.rng = world.rng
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

        -- 3. 抗性/易伤/免疫 (PHB5R: 按伤害类型逐条判定)
        local charComp = target:character()
        local resistances = charComp and charComp.resistances or {}
        local resistLog = {}
        for _, dmg in ipairs(ctx.damages) do
            local r = resistances[dmg.type]
            local cnType = DamageTypes.toCN(dmg.type)
            if r == "immune" then
                table.insert(resistLog, string.format("%s免疫", cnType))
                dmg.amount = 0
            elseif r == "resistant" then
                table.insert(resistLog, string.format("%s抗性", cnType))
                dmg.amount = math.floor(dmg.amount / 2)
            elseif r == "vulnerable" then
                table.insert(resistLog, string.format("%s易伤", cnType))
                dmg.amount = dmg.amount * 2
            end
        end

        -- 4. 计算最终伤害
        local totalDamage = 0
        for _, entry in ipairs(ctx.damages) do
            totalDamage = totalDamage + entry.amount
        end
        -- 应用 Condition 倍率（如 Condition 额外修饰的全局倍率）
        totalDamage = math.floor(totalDamage * ctx.damageMultiplier)
        totalDamage = math.max(0, totalDamage)

        -- 5. 濒死状态下受击的特殊处理 (PHB5R)
        local health = target:health()
        local condComp = target:conditions()
        local isDying = condComp and condComp:findByType("unconscious")
            and health.hpLeft <= 0

        if isDying then
            -- 濒死状态受击：记死亡豁免失败（暴击=2次）
            local failCount = ctx.isCritical and 2 or 1
            health.deathSaveFailures = (health.deathSaveFailures or 0) + failCount
            logger:info(string.format(
                "%s 在濒死状态下受到伤害! 死亡豁免失败+%d (累计%d次)",
                target.name, failCount, health.deathSaveFailures
            ))
            world:log(string.format("%s 濒死状态受击! 死亡豁免失败+%d (累计%d)",
                target.name, failCount, health.deathSaveFailures))
            -- 溢出即死：伤害 >= HP上限 → 直接死亡
            if totalDamage >= health.hpMax then
                health.deathSaveFailures = 3
                logger:info(string.format(
                    "%s 受到的伤害(%d)≥生命值上限(%d)，直接死亡!",
                    target.name, totalDamage, health.hpMax
                ))
                world:log(string.format("%s 伤害(%d)≥HP上限(%d)，即死!",
                    target.name, totalDamage, health.hpMax))
            end
            if health.deathSaveFailures >= 3 then
                target.isAlive = false
                clearDeadOccupant(target)  -- 死亡单位不再占格，其他单位可通行
                logger:info(string.format("%s 死亡!", target.name))
                world:log(string.format("%s 死亡!", target.name))
                world.eventBus:publish({
                    _type = "EntityDeathEvent",
                    instanceId = BattleBase.nextId(),
                    entity = target,
                    killer = source,
                    needsPresentation = true,
                })
            end
            world.eventBus:publish({
                _type = "DamageEvent",
                instanceId = BattleBase.nextId(),
                source = source,
                target = target,
                damages = ctx.damages,
                totalDamage = totalDamage,
                isCritical = ctx.isCritical,
                targetHpLeft = health.hpLeft,
                targetHpMax = health.hpMax,
                isDying = true,
                needsPresentation = true,
            })
            engine:flushScheduled(ctx)
            return
        end

        -- 6. 正常扣减 HP
        -- 保存用于飘字显示的原始伤害（抗性/易伤处理后、HP截断前）
        local displayDamage = totalDamage
        local absorbed = 0
        -- 先扣 tempHp
        if health.tempHp > 0 then
            absorbed = math.min(health.tempHp, totalDamage)
            health.tempHp = health.tempHp - absorbed
            totalDamage = totalDamage - absorbed
        end
        local actualDamage = math.min(health.hpLeft, totalDamage)
        health.hpLeft = health.hpLeft - actualDamage

        -- 7. 日志
        local dmgTypes = {}
        for _, entry in ipairs(ctx.damages) do
            table.insert(dmgTypes, string.format("%d %s", entry.amount, entry.type))
        end
        local totalApplied = absorbed + actualDamage
        local resistStr = #resistLog > 0
            and string.format(" [%s]", table.concat(resistLog, ", ")) or ""
        logger:info(string.format(
            "%s 对 %s 造成 %d 点伤害 (%s)%s%s → HP %d/%d",
            source and source.name or "效果",
            target.name,
            totalApplied,
            table.concat(dmgTypes, "+"),
            resistStr,
            absorbed > 0 and string.format(" (临时HP吸收%d)", absorbed) or "",
            health.hpLeft, health.hpMax
        ))
        -- UI 日志：显示造成的伤害总量（不受HP截断），括号内显示伤害类型（中文）
        local totalDealt = 0
        local dmgTypeNames = {}
        for _, entry in ipairs(ctx.damages) do
            totalDealt = totalDealt + entry.amount
            local cnType = DamageTypes.toCN(entry.type)
            if not dmgTypeNames[cnType] then
                dmgTypeNames[cnType] = true
            end
        end
        local typeList = {}
        for t, _ in pairs(dmgTypeNames) do table.insert(typeList, t) end
        local absorbStr = absorbed > 0 and string.format(" (临时HP吸收%d)", absorbed) or ""
        world:log(string.format("%s 受到 %d 点%s伤害%s%s → HP %d/%d",
            target.name, totalDealt, table.concat(typeList, "/"),
            resistStr, absorbStr, health.hpLeft, health.hpMax))

        -- 8. 发布伤害事件
        world.eventBus:publish({
            _type = "DamageEvent",
            instanceId = BattleBase.nextId(),
            source = source,
            target = target,
            damages = ctx.damages,
            totalDamage = totalApplied,
            displayDamage = displayDamage,  -- 用于飘字：HP截断前的原始输出伤害
            isCritical = ctx.isCritical,
            targetHpLeft = health.hpLeft,
            targetHpMax = health.hpMax,
            needsPresentation = true,
        })

        -- 9. 死亡/濒死判定 (PHB5R)
        if health.hpLeft <= 0 then
            local overflow = math.abs(health.hpLeft)
            health.hpLeft = 0

            -- 溢出即死：剩余伤害 >= HP 上限 → 直接死亡（无论阵营）
            if overflow >= health.hpMax then
                target.isAlive = false
                clearDeadOccupant(target)  -- 死亡单位不再占格，其他单位可通行
                logger:info(string.format(
                    "%s 受到溢出伤害(%d)≥生命值上限(%d)，即死!",
                    target.name, overflow, health.hpMax
                ))
                world:log(string.format("%s 溢出伤害(%d)≥HP上限(%d)，即死!",
                    target.name, overflow, health.hpMax))
                world.eventBus:publish({
                    _type = "EntityDeathEvent",
                    instanceId = BattleBase.nextId(),
                    entity = target,
                    killer = source,
                    needsPresentation = true,
                })
            elseif target.team == "player" then
                -- 玩家角色：进入濒死状态
                target.isAlive = false
                health.deathSaveSuccesses = 0
                health.deathSaveFailures = 0
                logger:info(string.format("%s 陷入濒死状态!", target.name))
                world:log(string.format("%s 陷入濒死状态!", target.name))
                -- 调度 Unconscious Condition
                ctx:schedule(ApplyConditionStep.new(
                    nil, target, "unconscious", { duration = nil }
                ))
                world.eventBus:publish({
                    _type = "EntityDyingEvent",
                    instanceId = BattleBase.nextId(),
                    entity = target,
                    killer = source,
                    needsPresentation = true,
                })
            else
                -- 怪物/NPC：直接死亡
                target.isAlive = false
                clearDeadOccupant(target)  -- 死亡单位不再占格，其他单位可通行
                logger:info(string.format("%s 倒下了!", target.name))
                world:log(string.format("%s 被击败!", target.name))
                world.eventBus:publish({
                    _type = "EntityDeathEvent",
                    instanceId = BattleBase.nextId(),
                    entity = target,
                    killer = source,
                    needsPresentation = true,
                })
            end
        end

        -- 10. 专注检定（PHB5R: 受伤时 CON 豁免 DC=max(10, damage/2)）
        if ctx._concentrationChecks and #ctx._concentrationChecks > 0 then
            for _, check in ipairs(ctx._concentrationChecks) do
                if check.caster.isAlive then
                    -- 失败回调: 移除关联效果 + 专注状态本身
                    local concCond = check.conditionInstance
                    local linkedCond = check.linkedCondition
                    local effTarget = check.effectTarget
                    world:log(string.format("%s 需进行专注检定(CON DC%d)",
                        check.caster.name, check.dc))
                    local savingStep = SavingThrowStep.new(
                        source, check.caster, "CON", check.dc,
                        nil, -- onSuccess: 无需处理
                        function(saveCtx, stepId) -- onFailure: 打断专注
                            if linkedCond and not linkedCond.isExpired then
                                linkedCond.isExpired = true
                                logger:info(string.format(
                                    "%s 专注中断! %s 效果消散",
                                    check.caster.name,
                                    linkedCond.condType or "未知"
                                ))
                                world:log(string.format("%s 专注中断! %s 效果消散",
                                    check.caster.name, linkedCond.condType or "未知"))
                            end
                            if concCond and not concCond.isExpired then
                                concCond.isExpired = true
                            end
                        end
                    )
                    ctx:schedule(savingStep)
                else
                    -- 死亡/濒死: 专注自动中断
                    if check.linkedCondition and not check.linkedCondition.isExpired then
                        check.linkedCondition.isExpired = true
                    end
                    if check.conditionInstance and not check.conditionInstance.isExpired then
                        check.conditionInstance.isExpired = true
                    end
                    logger:info(string.format(
                        "%s 倒下，专注自动中断",
                        check.caster.name
                    ))
                    world:log(string.format("%s 倒下，专注自动中断", check.caster.name))
                end
            end
        end

        -- 11. flush（Condition 可能 schedule 了反伤、专注检定等）
        engine:flushScheduled(ctx)
    end

    return step
end

return DamageStep
