---============================================================
--- HexedCondition - 妖术
--- DnD 5e: 目标受到施法者攻击时额外 1d6 黯蚀伤害
--- 指定一项属性检定劣势
--- 集中维持
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local hexAbility = params.data and params.data.ability or "WIS"

    local cond = ConditionBase.new("hexed", target, source, {
        interest = CI.DAMAGE + CI.SAVE,
        duration = params.duration or 10,  -- 1小时=战斗持续
        data = { ability = hexAbility, hexCaster = source },
    })

    function cond:modify(ctx)
        if ctx._type == "DamageContext" then
            -- 当 hex 施法者攻击此目标时，额外 1d6 黯蚀伤害
            if ctx.target == self.target and ctx.source == self.data.hexCaster then
                local dmg = ctx.rng and ctx.rng:roll(6) or math.random(1, 6)
                table.insert(ctx.damages, { type = "necrotic", amount = dmg })
            end
        elseif ctx._type == "SavingThrowContext" then
            -- 指定属性的豁免劣势
            if ctx.target == self.target then
                local abilityIdx = BattleBase.AbilityIndex[self.data.ability]
                if abilityIdx and ctx.ability == self.data.ability then
                    ctx.hasDisadvantage = true
                end
            end
        end
    end

    return cond
end

ConditionRegistry.register("hexed", create)

return create
