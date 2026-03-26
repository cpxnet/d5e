---============================================================
--- MoveContext - 移动上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local MoveContext = {}

---@param mover table Entity
---@param fromX number
---@param fromY number
---@param toX number
---@param toY number
---@return table
function MoveContext.new(mover, fromX, fromY, toX, toY)
    local ctx = RuleContext.new("MoveContext")

    ctx.mover = mover
    ctx.fromX = fromX
    ctx.fromY = fromY
    ctx.toX = toX
    ctx.toY = toY

    -- Condition 可修饰
    ctx.speedMultiplier = 1.0  -- 困难地形 = 0.5

    return ctx
end

return MoveContext
