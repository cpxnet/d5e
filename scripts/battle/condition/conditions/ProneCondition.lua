---============================================================
--- ProneCondition - 倒地
--- PHB5R:
---   - 攻击检定具有劣势
---   - 5尺内攻击者有优势，5尺外攻击者有劣势
---   - 起身需消耗一半速度（由 MoveStep 检查 ctx.proneStandCost）
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("prone", target, source, {
        interest = CI.ATTACK + CI.MOVE,
        duration = params.duration, -- nil = 需要主动起身
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 倒地者攻击劣势
                ctx.hasDisadvantage = true
            elseif ctx.defender == self.target then
                -- 攻击倒地者: 5尺内优势, 5尺外劣势
                -- ctx.isMelee 由 AttackStep 设置
                if ctx.isMelee then
                    ctx.hasAdvantage = true
                else
                    ctx.hasDisadvantage = true
                end
            end
        elseif ctx._type == "MoveContext" then
            -- 标记倒地状态，由 MoveStep 处理起身消耗
            if ctx.mover == self.target then
                ctx.isProne = true
                ctx.proneCondition = self
            end
        end
    end

    -- 倒地不自动过期（需要主动起身），但如果有 duration 则正常递减
    function cond:onTurnStart(entity)
        if entity.instanceId == self.target.instanceId then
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

ConditionRegistry.register("prone", create)

return create
