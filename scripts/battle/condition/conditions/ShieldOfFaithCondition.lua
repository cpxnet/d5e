---============================================================
--- ShieldOfFaithCondition - 信仰护盾 (PHB5R)
--- AC +2，集中维持
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("shield_of_faith", target, source, {
        interest = CI.ATTACK,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.defender == self.target then
                -- 被攻击时 AC +2
                ctx.acBonus = (ctx.acBonus or 0) + 2
            end
        end
    end

    return cond
end

ConditionRegistry.register("shield_of_faith", create)

return create
