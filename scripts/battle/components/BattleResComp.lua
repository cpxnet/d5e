---============================================================
--- BattleResComp - 战斗资源组件
--- 管理动作、附赠动作、反应、移动距离
---============================================================

local BattleBase = require("battle.BattleBase")

local BattleResComp = {}

---@param speed number 移动速度（格数）
---@return table
function BattleResComp.new(speed)
    return {
        _type = "BattleResComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        actionLeft = 1,
        bonusActionLeft = 1,
        reactionLeft = 1,
        moveDistanceLeft = speed or 6,
        usedSpellSlotThisTurn = false, -- PHB5R: 每回合仅能消耗一个法术位
        freeInteractionUsed = false,  -- 本回合是否已使用自由互动（用于武器组切换）
    }
end

return BattleResComp
