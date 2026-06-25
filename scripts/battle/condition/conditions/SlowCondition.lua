---============================================================
--- SlowCondition - 减速 (PHB5R)
--- - AC -2
--- - DEX 豁免 -2
--- - 移动速度减半
--- - 不能使用反应动作
--- - 每回合只能使用动作或附赠动作（非两者皆可）
--- - 施法时间为 1 动作的法术，有 50% 概率延迟到下回合
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("slow", target, source, {
        interest = CI.ATTACK + CI.SAVE + CI.TURN,
        duration = params.duration or 10,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.defender == self.target then
                -- AC -2
                ctx.acBonus = (ctx.acBonus or 0) - 2
            end
        elseif ctx._type == "SavingThrowContext" then
            if ctx.target == self.target and ctx.ability == "DEX" then
                -- DEX 豁免 -2
                ctx.saveBonus = (ctx.saveBonus or 0) - 2
            end
        end
    end

    function cond:onTurnStart(entity)
        if entity.instanceId == self.target.instanceId then
            local res = entity:battleRes()
            if res then
                -- 移动速度减半
                res.moveDistanceLeft = math.floor(res.moveDistanceLeft / 2)
                -- 不能使用反应动作
                res.reactionLeft = 0
            end
            if self.duration then
                self.duration = self.duration - 1
                if self.duration <= 0 then
                    self.isExpired = true
                end
            end
        end
    end

    return cond
end

ConditionRegistry.register("slow", create)

return create
