---============================================================
--- GuidingBoltCondition - 指引箭矢标记 (PHB5R)
--- 下一次对目标的攻击检定具有优势，触发后移除
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("guiding_bolt", target, source, {
        interest = CI.ATTACK,
        duration = params.duration or 1,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.defender == self.target then
                -- 下次对目标的攻击有优势
                ctx.hasAdvantage = true
                -- 一次性效果
                self.isExpired = true
            end
        end
    end

    return cond
end

ConditionRegistry.register("guiding_bolt", create)

return create
