---============================================================
--- CasterResComp - 施法者资源组件
--- 管理法术位（1-9 环）
---============================================================

local BattleBase = require("battle.BattleBase")

local CasterResComp = {}

---@param slotMax number[]|nil 各环最大法术位数
---@return table
function CasterResComp.new(slotMax)
    local maxSlots = slotMax or {}
    local slots = {}
    for i = 1, 9 do
        slots[i] = maxSlots[i] or 0
    end
    -- 深拷贝 slotMax
    local maxCopy = {}
    for i = 1, 9 do
        maxCopy[i] = slots[i]
    end
    return {
        _type = "CasterResComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        slotLeft = slots,
        slotMax = maxCopy,
    }
end

return CasterResComp
