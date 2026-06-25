---============================================================
--- BestowCurseCondition - 降咒 (PHB5R)
--- 多种诅咒效果（简化实现：攻击/豁免劣势 + 额外坏疽伤害）
--- params.data.curseType 选择效果:
---   "ability"  - 指定属性检定和豁免劣势
---   "attack"   - 被施法者攻击时额外 1d8 坏疽伤害
---   "action"   - 每回合WIS豁免，失败则浪费动作
---   "default"  - (缺省) 攻击检定劣势
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local curseType = params.data and params.data.curseType or "default"

    local interest = CI.ATTACK + CI.SAVE + CI.DAMAGE
    local cond = ConditionBase.new("bestow_curse", target, source, {
        interest = interest,
        duration = params.duration,
        data = params.data,
    })
    cond.curseType = curseType
    cond.curseAbility = params.data and params.data.curseAbility or nil

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if self.curseType == "default" and ctx.attacker == self.target then
                -- 默认：攻击检定劣势
                ctx.hasDisadvantage = true
            end
        elseif ctx._type == "SavingThrowContext" then
            if self.curseType == "ability" and ctx.target == self.target then
                if self.curseAbility and ctx.ability == self.curseAbility then
                    ctx.hasDisadvantage = true
                end
            end
        elseif ctx._type == "DamageContext" then
            if self.curseType == "attack" and ctx.target == self.target then
                if ctx.source and ctx.source.instanceId == self.source.instanceId then
                    -- 施法者攻击时额外 1d8 坏疽伤害
                    local bonusDmg = math.random(1, 8)
                    table.insert(ctx.damages, {
                        type = "necrotic",
                        amount = bonusDmg,
                    })
                end
            end
        end
    end

    return cond
end

ConditionRegistry.register("bestow_curse", create)

return create
