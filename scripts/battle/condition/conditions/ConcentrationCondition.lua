---============================================================
--- ConcentrationCondition - 集中维持
--- DnD 5e: 施法者受伤时需要 CON 豁免
--- DC = max(10, 伤害值/2)
--- 失败则集中中断，关联的效果 Condition 被移除
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

--- 工厂函数（不走 Registry，由 ApplyConditionStep 直接创建）
local ConcentrationCondition = {}

---@param caster table Entity 施法者
---@param linkedCondition table ICondition 关联的效果 Condition
---@param effectTarget table Entity 效果目标
---@return table ICondition
function ConcentrationCondition.new(caster, linkedCondition, effectTarget)
    local cond = ConditionBase.new("concentration", caster, nil, {
        interest = CI.DAMAGE,
        data = {
            linkedCondition = linkedCondition,
            effectTarget = effectTarget,
        },
    })

    function cond:modify(ctx)
        if ctx._type == "DamageContext" then
            -- 施法者受伤时，schedule 集中检定（由 DamageStep flush 后执行）
            if ctx.target == self.target then
                -- 计算总伤害
                local totalDmg = 0
                for _, d in ipairs(ctx.damages) do
                    totalDmg = totalDmg + d.amount
                end
                local dc = math.max(10, math.floor(totalDmg / 2))

                -- 标记在 ctx 中，由 DamageStep 结束后 schedule SavingThrowStep
                ctx._concentrationChecks = ctx._concentrationChecks or {}
                table.insert(ctx._concentrationChecks, {
                    caster = self.target,
                    dc = dc,
                    conditionInstance = self,
                    linkedCondition = self.data.linkedCondition,
                    effectTarget = self.data.effectTarget,
                })
            end
        end
    end

    -- 当关联的效果过期时，集中也过期
    local origOnTurnStart = cond.onTurnStart
    function cond:onTurnStart(entity)
        if self.data.linkedCondition.isExpired then
            self.isExpired = true
        end
    end

    return cond
end

-- 注册到 ConditionRegistry（适配标准工厂签名）
-- 标准签名: function(target, source, params)
-- params.linkedCondition, params.effectTarget
ConditionRegistry.register("concentration", function(target, source, params)
    return ConcentrationCondition.new(
        target,  -- caster = target (集中由施法者持有)
        params.linkedCondition,
        params.effectTarget
    )
end)

return ConcentrationCondition
