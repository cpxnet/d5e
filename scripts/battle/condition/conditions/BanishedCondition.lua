---============================================================
--- BanishedCondition - 放逐 (PHB5R)
--- 目标被放逐到另一位面：失能，无法行动，不在战场上
--- 集中维持结束后返回
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("banished", target, source, {
        interest = CI.ATTACK + CI.TURN,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 被放逐者不能攻击
                ctx.isCancelled = true
            elseif ctx.defender == self.target then
                -- 不能被攻击（不在战场上）
                ctx.isCancelled = true
            end
        end
    end

    -- 被放逐时不能行动
    function cond:onTurnStart(entity)
        if entity.instanceId == self.target.instanceId then
            local res = entity:battleRes()
            if res then
                res.actionLeft = 0
                res.bonusActionLeft = 0
                res.reactionLeft = 0
                res.moveDistanceLeft = 0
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

ConditionRegistry.register("banished", create)

return create
