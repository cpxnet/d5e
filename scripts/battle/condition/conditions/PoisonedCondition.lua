---============================================================
--- PoisonedCondition - 中毒
--- DnD 5e: 攻击检定和属性检定劣势
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("poisoned", target, source, {
        interest = CI.ATTACK,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            -- 中毒者攻击劣势
            if ctx.attacker == self.target then
                ctx.hasDisadvantage = true
            end
        end
    end

    return cond
end

ConditionRegistry.register("poisoned", create)

return create
