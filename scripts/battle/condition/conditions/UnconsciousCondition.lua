---============================================================
--- UnconsciousCondition - 昏迷
--- PHB5R:
---   - 具有失能和倒地状态效果
---   - 速度为0，无法增加
---   - 对你发起的攻击检定具有优势
---   - 力量和敏捷豁免检定自动失败
---   - 5尺内命中的攻击自动暴击
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("unconscious", target, source, {
        interest = CI.ATTACK + CI.SAVE + CI.TURN,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 昏迷者不能攻击（失能）
                ctx.isCancelled = true
            elseif ctx.defender == self.target then
                -- 攻击昏迷者有优势
                ctx.hasAdvantage = true
                -- 5尺内命中自动暴击（近战自动暴击）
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

    -- 昏迷时不能行动（失能），速度为0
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

ConditionRegistry.register("unconscious", create)

return create
