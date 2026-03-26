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
    }
end

return BattleResComp
