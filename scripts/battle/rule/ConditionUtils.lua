---============================================================
--- ConditionUtils - Condition 修饰工具函数
--- 通用的 applyConditionModifiers 模式
---============================================================

local BattleBase = require("battle.BattleBase")

local ConditionUtils = {}

--- 收集 entity 上关心 interestFlag 的 Condition，逐一 modify Context
--- 如果任一 Condition 将 ctx.isCancelled 设为 true，立即停止
---@param entity table Entity
---@param interestFlag number ConditionInterest 位掩码
---@param ctx table IRuleContext
function ConditionUtils.applyConditionModifiers(entity, interestFlag, ctx)
    local condComp = entity:conditions()
    if not condComp then return end
    local conditions = condComp:getByInterest(interestFlag)
    for _, cond in ipairs(conditions) do
        if cond.modify then
            cond:modify(ctx)
        end
        if ctx.isCancelled then break end
    end
end

return ConditionUtils
