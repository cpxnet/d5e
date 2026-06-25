---============================================================
--- PhantasmalKillerCondition - 幻影杀手 (PHB5R)
--- 目标恐惧 + 每回合结束时 WIS 豁免，失败受 4d10 心灵伤害
--- 集中维持
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("phantasmal_killer", target, source, {
        interest = CI.ATTACK + CI.TURN,
        duration = params.duration or 10,
        data = params.data,
    })

    -- 含恐惧效果
    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 恐惧：攻击检定劣势（如果能看到恐惧来源）
                ctx.hasDisadvantage = true
            end
        end
    end

    -- 回合结束时的伤害 + 重骰由 repeatSave 机制和外部系统处理
    -- 此处提供伤害数据
    function cond:onTurnEnd(entity)
        if entity.instanceId == self.target.instanceId then
            if self.duration then
                self.duration = self.duration - 1
                if self.duration <= 0 then
                    self.isExpired = true
                end
            end
        end
    end

    --- 获取回合结束伤害数据（供外部系统调用）
    ---@return table {diceCount:number, diceSides:number, damageType:string}
    function cond:getTurnEndDamage()
        return {
            diceCount = 4,
            diceSides = 10,
            damageType = "psychic",
        }
    end

    return cond
end

ConditionRegistry.register("phantasmal_killer", create)

return create
