---============================================================
--- SavingThrowContext - 豁免检定上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local SavingThrowContext = {}

---@param source table Entity 施法者
---@param target table Entity 豁免者
---@param ability string "STR"|"DEX"|"CON"|"INT"|"WIS"|"CHA"
---@param dc number 豁免 DC
---@return table
function SavingThrowContext.new(source, target, ability, dc)
    local ctx = RuleContext.new("SavingThrowContext")

    ctx.source = source
    ctx.target = target
    ctx.ability = ability
    ctx.dc = dc

    -- 检定结果（execute 中填充）
    ctx.saveRoll = 0
    ctx.saveBonus = 0
    ctx.isSuccess = false

    -- Condition 可修饰
    ctx.hasAdvantage = false
    ctx.hasDisadvantage = false
    ctx.bonusModifier = 0  -- 额外加值（如 Bless +1d4）

    return ctx
end

return SavingThrowContext
