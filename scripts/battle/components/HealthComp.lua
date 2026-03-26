---============================================================
--- HealthComp - 生命值组件
---============================================================

local BattleBase = require("battle.BattleBase")

local HealthComp = {}

---@param hpMax number
---@return table
function HealthComp.new(hpMax)
    return {
        _type = "HealthComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        hpMax = hpMax,
        hpLeft = hpMax,
        tempHp = 0,
    }
end

return HealthComp
