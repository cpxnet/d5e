---============================================================
--- HealthComp - 生命值组件
---============================================================

local BattleBase = require("battle.BattleBase")

local HealthComp = {}

---@param hpMax number
---@param opts table|nil  可选扩展参数 { hpMaxBase? }
---@return table
function HealthComp.new(hpMax, opts)
    opts = opts or {}
    return {
        _type = "HealthComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        hpMax = hpMax,
        hpMaxBase = opts.hpMaxBase or hpMax, -- 无临时加成时的原始最大HP
        hpLeft = hpMax,
        tempHp = 0,
        -- Death saves (D&D 5e: 3 successes = stabilize, 3 failures = death)
        deathSaveSuccesses = 0,
        deathSaveFailures = 0,
    }
end

return HealthComp
