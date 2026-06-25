---============================================================
--- SpiritGuardiansCondition - 灵体守卫 (PHB5R)
--- 施法者周围 15尺(3格) 内敌人回合开始时受到光耀/黯蚀伤害
--- 注意：此 Condition 挂在施法者身上，使用 TURN interest
--- 监听所有实体回合开始，对范围内敌人造成伤害
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    -- target == source (施法者对自己施放)
    local cond = ConditionBase.new("spirit_guardians", target, source, {
        interest = CI.TURN,
        duration = params.duration,
        data = params.data,
    })

    -- 基础伤害 3d8，每升一级 +1d8
    cond.damageDice = 3 + (params.data and params.data.upcastLevels or 0)
    cond.damageType = "radiant" -- 善良阵营光耀，邪恶阵营黯蚀

    -- 回合开始时对范围内敌人造成伤害（由外部系统驱动）
    -- 此处仅提供数据，实际伤害在 TurnManager/AoE 系统中处理
    function cond:onTurnStart(entity)
        -- 仅在施法者自己的回合扣减持续时间
        if entity.instanceId == self.target.instanceId then
            if self.duration then
                self.duration = self.duration - 1
                if self.duration <= 0 then
                    self.isExpired = true
                end
            end
        end
    end

    --- 获取光环伤害数据（供外部系统调用）
    ---@return table {diceCount:number, diceSides:number, damageType:string, range:number}
    function cond:getAuraData()
        return {
            diceCount = self.damageDice,
            diceSides = 8,
            damageType = self.damageType,
            range = 3,  -- 15尺 = 3格
            saveAbility = "WIS",
            caster = self.target,
        }
    end

    return cond
end

ConditionRegistry.register("spirit_guardians", create)

return create
