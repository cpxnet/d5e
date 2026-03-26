---============================================================
--- PositionComp - 位置组件
---============================================================

local BattleBase = require("battle.BattleBase")

local PositionComp = {}

---@param gx number 网格坐标 X
---@param gy number 网格坐标 Y
---@return table
function PositionComp.new(gx, gy)
    return {
        _type = "PositionComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        gridX = gx or 0,
        gridY = gy or 0,
        worldPos = nil, -- 由表现层同步
    }
end

return PositionComp
