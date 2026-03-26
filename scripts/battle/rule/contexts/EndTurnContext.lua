---============================================================
--- EndTurnContext - 回合结束上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local EndTurnContext = {}

---@param entity table Entity
---@return table
function EndTurnContext.new(entity)
    local ctx = RuleContext.new("EndTurnContext")
    ctx.entity = entity
    return ctx
end

return EndTurnContext
