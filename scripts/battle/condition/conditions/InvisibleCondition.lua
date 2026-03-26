---============================================================
--- InvisibleCondition - 隐身
--- DnD 5e: 攻击检定优势，敌方攻击劣势
--- 攻击或施法时隐身结束
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("invisible", target, source, {
        interest = CI.ATTACK,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 隐身者攻击时有优势
                ctx.hasAdvantage = true
                -- 攻击后隐身结束
                self.isExpired = true
            elseif ctx.defender == self.target then
                -- 攻击隐身者有劣势
                ctx.hasDisadvantage = true
            end
        end
    end

    return cond
end

ConditionRegistry.register("invisible", create)

return create
