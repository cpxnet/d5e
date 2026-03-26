---============================================================
--- ParalyzedCondition - 麻痹
--- DnD 5e:
---   - 失能（不能行动或反应）
---   - STR 和 DEX 豁免自动失败
---   - 攻击此目标有优势
---   - 5尺内的攻击命中自动暴击
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("paralyzed", target, source, {
        interest = CI.ATTACK + CI.SAVE + CI.TURN,
        duration = params.duration or 1,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 麻痹者不能攻击
                ctx.isCancelled = true
            elseif ctx.defender == self.target then
                -- 攻击麻痹者有优势
                ctx.hasAdvantage = true
                -- 标记近战自动暴击（由 AttackStep 检查）
                ctx.autoMeleeCrit = true
            end
        elseif ctx._type == "SavingThrowContext" then
            -- STR 和 DEX 豁免自动失败
            if ctx.target == self.target then
                if ctx.ability == "STR" or ctx.ability == "DEX" then
                    ctx.autoFail = true
                end
            end
        end
    end

    -- 麻痹时不能行动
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

ConditionRegistry.register("paralyzed", create)

return create
