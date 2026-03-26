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
            -- 攻击检定 +1d4（由 RNG 在 AttackStep 中掷骰）
            if ctx.attacker == self.target then
                -- 简化：固定 +2（平均值 2.5 的近似）
                -- 完整实现可在 ctx 中标记需要额外掷 1d4
                ctx.attackBonus = ctx.attackBonus + 2
            end
        elseif ctx._type == "SavingThrowContext" then
            -- 豁免检定 +1d4
            if ctx.target == self.target then
                ctx.bonusModifier = (ctx.bonusModifier or 0) + 2
            end
        end
    end

    return cond
end

ConditionRegistry.register("blessed", create)

return create
