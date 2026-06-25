---============================================================
--- BlessedCondition - 祝福术
--- DnD 5e: 攻击检定和豁免检定 +1d4
--- 集中维持
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("blessed", target, source, {
        interest = CI.ATTACK + CI.SAVE,
        duration = params.duration or 10,  -- 祝福术持续1分钟=10回合
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            -- 攻击检定 +1d4
            if ctx.attacker == self.target then
                local bonus = ctx.rng and ctx.rng:roll(4) or math.random(1, 4)
                ctx.attackBonus = ctx.attackBonus + bonus
            end
        elseif ctx._type == "SavingThrowContext" then
            -- 豁免检定 +1d4
            if ctx.target == self.target then
                local bonus = ctx.rng and ctx.rng:roll(4) or math.random(1, 4)
                ctx.bonusModifier = (ctx.bonusModifier or 0) + bonus
            end
        end
    end

    return cond
end

ConditionRegistry.register("blessed", create)

return create
