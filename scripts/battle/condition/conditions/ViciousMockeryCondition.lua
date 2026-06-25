---============================================================
--- ViciousMockeryCondition - 恶毒嘲讽 (PHB5R)
--- 目标下次攻击检定具有劣势，触发一次后移除
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("vicious_mockery", target, source, {
        interest = CI.ATTACK,
        duration = params.duration or 1,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                ctx.hasDisadvantage = true
                -- 一次性效果，触发后移除
                self.isExpired = true
            end
        end
    end

    return cond
end

ConditionRegistry.register("vicious_mockery", create)

return create
