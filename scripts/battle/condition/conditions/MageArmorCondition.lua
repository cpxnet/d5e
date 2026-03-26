---============================================================
--- MageArmorCondition - 法师护甲
--- DnD 5e: 基础 AC 变为 13 + DEX 修正
--- 持续 8 小时（战斗中视为永久，直到解除）
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("mage_armor", target, source, {
        interest = CI.ATTACK,  -- 影响防御方 AC
        duration = params.duration,  -- nil = 战斗持续
        data = params.data,
    })

    -- 施加时调整 AC
    local charComp = target:character()
    if charComp then
        local dexMod = charComp.attribModifiers[BattleBase.AbilityIndex.DEX]
        local newAC = 13 + dexMod
        if newAC > charComp.ac then
            cond.data.oldAC = charComp.ac
            charComp.ac = newAC
            cond.data.applied = true
        end
    end

    function cond:modify(ctx)
        -- AC 已在施加时修改，无需每次修饰
    end

    -- 过期/移除时恢复 AC
    local origOnTurnStart = cond.onTurnStart
    function cond:onTurnStart(entity)
        origOnTurnStart(self, entity)
        if self.isExpired and self.data.applied then
            local char = self.target:character()
            if char and self.data.oldAC then
                char.ac = self.data.oldAC
            end
        end
    end

    return cond
end

ConditionRegistry.register("mage_armor", create)

return create
