---============================================================
--- ConditionComp - 状态容器组件
--- 管理实体身上的所有 Condition（buff/debuff/状态效果）
---============================================================

local BattleBase = require("battle.BattleBase")

local ConditionComp = {}

---@return table
function ConditionComp.new()
    local comp = {
        _type = "ConditionComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        activeConditions = {},
    }

    --- 添加 Condition
    ---@param condition table
    function comp:add(condition)
        table.insert(self.activeConditions, condition)
    end

    --- 移除 Condition（按 instanceId）
    ---@param conditionId number
    ---@return boolean 是否成功移除
    function comp:remove(conditionId)
        for i = #self.activeConditions, 1, -1 do
            if self.activeConditions[i].instanceId == conditionId then
                table.remove(self.activeConditions, i)
                return true
            end
        end
        return false
    end

    --- 按 Interest 位掩码筛选（返回关心该类型的 Condition 列表）
    ---@param interestFlag number
    ---@return table[]
    function comp:getByInterest(interestFlag)
        local result = {}
        for _, cond in ipairs(self.activeConditions) do
            if not cond.isExpired and (cond.interest & interestFlag) ~= 0 then
                table.insert(result, cond)
            end
        end
        return result
    end

    --- 移除已过期的 Condition
    function comp:removeExpired()
        for i = #self.activeConditions, 1, -1 do
            if self.activeConditions[i].isExpired then
                table.remove(self.activeConditions, i)
            end
        end
    end

    --- 检查是否有指定类型的 Condition
    ---@param condType string
    ---@return table|nil
    function comp:findByType(condType)
        for _, cond in ipairs(self.activeConditions) do
            if cond.conditionType == condType and not cond.isExpired then
                return cond
            end
        end
        return nil
    end

    return comp
end

return ConditionComp
