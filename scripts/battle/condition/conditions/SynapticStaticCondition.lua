---============================================================
--- SynapticStaticCondition - 突触静电 (PHB5R)
--- 攻击检定和豁免检定 -1d6，持续 1 分钟
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("synaptic_static", target, source, {
        interest = CI.ATTACK + CI.SAVE,
        duration = params.duration or 10,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 攻击检定 -1d6
                local penalty = math.random(1, 6)
                ctx.attackBonus = (ctx.attackBonus or 0) - penalty
            end
        elseif ctx._type == "SavingThrowContext" then
            if ctx.target == self.target then
                -- 豁免检定 -1d6
                local penalty = math.random(1, 6)
                ctx.saveBonus = (ctx.saveBonus or 0) - penalty
            end
        end
    end

    return cond
end

ConditionRegistry.register("synaptic_static", create)

return create
