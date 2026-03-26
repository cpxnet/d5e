---============================================================
--- StartTurnContext - 回合开始上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local StartTurnContext = {}

---@param entity table Entity
---@return table
function StartTurnContext.new(entity)
    local ctx = RuleContext.new("StartTurnContext")
    ctx.entity = entity
    return ctx
end

return StartTurnContext
