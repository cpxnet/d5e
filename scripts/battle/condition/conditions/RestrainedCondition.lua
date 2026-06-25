---============================================================
--- RestrainedCondition - 束缚
--- PHB5R:
---   - 速度为0，无法增加
---   - 攻击检定具有劣势
---   - 对你发起的攻击检定具有优势
---   - 敏捷豁免检定具有劣势
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("restrained", target, source, {
        interest = CI.ATTACK + CI.SAVE + CI.MOVE + CI.TURN,
        duration = params.duration,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 束缚者攻击劣势
                ctx.hasDisadvantage = true
            elseif ctx.defender == self.target then
                -- 攻击束缚者有优势
                ctx.hasAdvantage = true
            end
        elseif ctx._type == "SavingThrowContext" then
            -- DEX 豁免劣势
            if ctx.target == self.target and ctx.ability == "DEX" then
                ctx.hasDisadvantage = true
            end
        elseif ctx._type == "MoveContext" then
            -- 速度为0，不能移动
            if ctx.mover == self.target then
                ctx.speedZero = true
            end
        end
    end

    -- 束缚时速度为0
    function cond:onTurnStart(entity)
        if entity.instanceId == self.target.instanceId then
            local res = entity:battleRes()
            if res then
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

ConditionRegistry.register("restrained", create)

return create
