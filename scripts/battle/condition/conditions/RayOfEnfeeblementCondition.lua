---============================================================
--- RayOfEnfeeblementCondition - 衰弱射线 (PHB5R)
--- 目标使用力量的武器攻击造成的伤害减半
--- 集中维持，每回合结束目标可 CON 豁免结束效果
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("ray_of_enfeeblement", target, source, {
        interest = CI.DAMAGE,
        duration = params.duration or 10,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "DamageContext" then
            -- 仅当来源是被衰弱的目标且为近战力量攻击时
            if ctx.source and ctx.source.instanceId == self.target.instanceId then
                if ctx.isMeleeHit then
                    -- STR 武器伤害减半
                    ctx.damageMultiplier = ctx.damageMultiplier * 0.5
                end
            end
        end
    end

    return cond
end

ConditionRegistry.register("ray_of_enfeeblement", create)

return create
