---============================================================
--- AttackStep - 攻击检定规则步骤
--- 构建 AttackContext → Condition 修饰 → 攻击检定 → 命中则 schedule DamageStep
---============================================================

local BattleBase = require("battle.BattleBase")
local AttackContext = require("battle.rule.contexts.AttackContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest

local AttackStep = {}

---@param attacker table Entity
---@param defender table Entity
---@param weapon table|nil 武器数据（阶段一简化）
---@param isSpellAttack boolean|nil
---@return table
function AttackStep.new(attacker, defender, weapon, isSpellAttack)
    local step = {
        _type = "AttackStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 1. 构建 Context
        local ctx = AttackContext.new(attacker, defender, weapon, isSpellAttack)

        -- 2. Condition 修饰（攻击方 + 防御方）
        ConditionUtils.applyConditionModifiers(attacker, CI.ATTACK, ctx)
        ConditionUtils.applyConditionModifiers(defender, CI.ATTACK, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 3. 攻击检定
        local roll1 = world.rng:roll(20)
        local roll2 = world.rng:roll(20)
        if ctx.hasAdvantage and not ctx.hasDisadvantage then
            ctx.attackRoll = math.max(roll1, roll2)
        elseif ctx.hasDisadvantage and not ctx.hasAdvantage then
            ctx.attackRoll = math.min(roll1, roll2)
        else
            ctx.attackRoll = roll1
        end

        local totalAttack = ctx.attackRoll + ctx.attackBonus
        local defenderAC = defender:character().ac + ctx.defenderACBonus
        ctx.isCritical = (ctx.attackRoll == 20)
        local isCritFail = (ctx.attackRoll == 1)
        ctx.isHit = not isCritFail and (ctx.isCritical or (totalAttack >= defenderAC))

        -- 4. 日志
        local hitStr = ctx.isHit and "命中" or "未命中"
        if ctx.isCritical then hitStr = "暴击!" end
        if isCritFail then hitStr = "大失败!" end
        logger:info(string.format(
            "%s 攻击 %s: d20=%d+%d=%d vs AC %d → %s",
            attacker.name, defender.name,
            ctx.attackRoll, ctx.attackBonus, totalAttack,
            defenderAC, hitStr
        ))

        -- 5. 发布事件
        world.eventBus:publish({
            _type = "AttackResultEvent",
            instanceId = BattleBase.nextId(),
            attacker = attacker,
            defender = defender,
            attackRoll = ctx.attackRoll,
            totalAttack = totalAttack,
            defenderAC = defenderAC,
            isHit = ctx.isHit,
            isCritical = ctx.isCritical,
            needsPresentation = true,
        })

        -- 6. 命中 → schedule DamageStep
        if ctx.isHit then
            local DamageStep = require("battle.rule.steps.DamageStep")
            local charComp = attacker:character()
            local dd = charComp.damageDice
            local diceCount = dd.count
            if ctx.isCritical then diceCount = diceCount * 2 end
            local total, rolls = world.rng:rollMultiple(diceCount, dd.sides)
            total = total + dd.bonus

            local damages = {
                { type = dd.type, amount = total },
            }

            ctx:schedule(
                DamageStep.new(attacker, defender, damages, {
                    isMeleeHit = true,
                    isCritical = ctx.isCritical,
                }),
                self.instanceId
            )
        end

        -- 7. flush scheduled steps
        engine:flushScheduled(ctx)
    end

    return step
end

return AttackStep
