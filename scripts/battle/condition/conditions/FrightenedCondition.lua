---============================================================
--- FrightenedCondition - 恐惧状态
--- DnD 5e: 攻击检定和技能检定劣势（能看到恐惧来源时）
--- 不能自愿靠近恐惧来源
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("frightened", target, source, {
        interest = CI.ATTACK + CI.MOVE,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            -- 攻击时劣势
            if ctx.attacker == self.target then
                ctx.hasDisadvantage = true
            end
        elseif ctx._type == "MoveContext" then
            -- 不能自愿靠近恐惧来源（简化：标记，由 MoveStep 检查）
            if self.source and self.source.isAlive then
                ctx.frightenedSource = self.source
            end
        end
    end

    return cond
end

ConditionRegistry.register("frightened", create)

return create
