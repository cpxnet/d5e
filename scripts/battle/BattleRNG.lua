---============================================================
--- BattleRNG - 确定性随机数生成器
--- 使用种子初始化，保证同一种子 + 同一调用序列 → 同一结果
---============================================================

local BattleBase = require("battle.BattleBase")

local BattleRNG = {}

---@param seed number|nil
---@return table
function BattleRNG.new(seed)
    local rng = {
        _type = "BattleRNG",
        instanceId = BattleBase.nextId(),
        _seed = seed or os.time(),
        _state = seed or os.time(),
    }

    --- 线性同余生成器（简单可复现）
    local function _next(self)
        -- LCG 参数 (Numerical Recipes)
        self._state = (self._state * 1664525 + 1013904223) % 4294967296
        return self._state
    end

    --- 掷骰子 roll(sides) → 1..sides
    ---@param sides number
    ---@return number
    function rng:roll(sides)
        return (_next(self) % sides) + 1
    end

    --- 掷多个骰子 rollMultiple(count, sides) → total, {each}
    ---@param count number
    ---@param sides number
    ---@return number total, number[] rolls
    function rng:rollMultiple(count, sides)
        local total = 0
        local rolls = {}
        for i = 1, count do
            local r = self:roll(sides)
            rolls[i] = r
            total = total + r
        end
        return total, rolls
    end

    --- 随机浮点数 [0, 1)
    ---@return number
    function rng:random()
        return _next(self) / 4294967296
    end

    --- 获取种子（用于存档/回放）
    ---@return number
    function rng:getSeed()
        return self._seed
    end

    return rng
end

return BattleRNG
