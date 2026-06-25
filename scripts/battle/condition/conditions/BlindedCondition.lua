---============================================================
--- BlindedCondition - 目盲
--- PHB5R:
---   - 无法视物，需要视力的属性检定自动失败
---   - 攻击检定具有劣势
---   - 对你发起的攻击检定具有优势
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("blinded", target, source, {
        interest = CI.ATTACK,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 目盲者攻击劣势
                ctx.hasDisadvantage = true
            elseif ctx.defender == self.target then
                -- 攻击目盲者有优势
                ctx.hasAdvantage = true
            end
        end
    end

    return cond
end

ConditionRegistry.register("blinded", create)

return create
