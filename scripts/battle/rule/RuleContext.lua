---============================================================
--- RuleContext - 规则上下文基类
--- 提供 schedule 机制：Condition.modify() 可通过 ctx:schedule()
--- 提交后续 RuleStep（下一帧执行）
---============================================================

local BattleBase = require("battle.BattleBase")

local RuleContext = {}

--- 创建基础 Context
---@param contextType string
---@return table
function RuleContext.new(contextType)
    local ctx = {
        _type = contextType,
        instanceId = BattleBase.nextId(),
        isCancelled = false,
        _scheduled = {},  -- {step, submitterId}[]
    }

    --- 提交后续 Step（下一帧执行）
    ---@param step table IRuleStep
    ---@param submitterId number|nil
    function ctx:schedule(step, submitterId)
        table.insert(self._scheduled, {
            step = step,
            submitterId = submitterId,
        })
    end

    --- 获取已提交的后续 Step 列表
    ---@return table[]
    function ctx:getScheduled()
        return self._scheduled
    end

    return ctx
end

return RuleContext
