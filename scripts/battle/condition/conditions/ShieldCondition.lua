---============================================================
--- ShieldCondition - 护盾术
--- DnD 5e: AC +5 直到下一个回合开始
--- 反应施放，持续到你的下一回合开始
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("shield", target, source, {
        interest = CI.ATTACK + CI.TURN,
        duration = 1,  -- 持续到下一回合开始
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            -- 防御方 AC +5
            if ctx.defender == self.target then
                ctx.defenderACBonus = ctx.defenderACBonus + 5
            end
        end
    end

    -- 自己的回合开始时过期
    function cond:onTurnStart(entity)
        if entity.instanceId == self.target.instanceId then
            self.isExpired = true
        end
    end

    return cond
end

ConditionRegistry.register("shield", create)

return create
