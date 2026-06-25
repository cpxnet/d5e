---============================================================
--- RuleEngine - 规则执行引擎
--- 快照边界分帧执行 RuleStep 队列
---============================================================

local BattleBase = require("battle.BattleBase")

local RuleEngine = {}

---@return table
function RuleEngine.new()
    local engine = {
        _type = "RuleEngine",
        instanceId = BattleBase.nextId(),
        _queue = {},  -- IRuleStep[]
    }

    --- 入队（附带提交者 InstanceId 用于 Trace）
    ---@param step table IRuleStep
    ---@param submitterId number|nil
    function engine:enqueue(step, submitterId)
        step._submitterId = submitterId
        table.insert(self._queue, step)
    end

    --- 快照边界执行：只执行本帧已有的 Step
    ---@param world table BattleWorld
    function engine:executeFrameBatch(world)
        local batchCount = #self._queue
        for i = 1, batchCount do
            local step = table.remove(self._queue, 1)
            local ok, err = pcall(step.execute, step, self, world, world.logger)
            if not ok then
                print(string.format("[RuleEngine] ERROR executing %s: %s",
                    step._type or "Step", tostring(err)))
            end
        end
    end

    --- 将 Context 中 scheduled 的 step 入队（下一帧执行）
    ---@param ctx table IRuleContext
    function engine:flushScheduled(ctx)
        for _, entry in ipairs(ctx:getScheduled()) do
            self:enqueue(entry.step, entry.submitterId)
        end
    end

    --- 队列是否为空
    ---@return boolean
    function engine:isEmpty()
        return #self._queue == 0
    end

    --- 队列长度
    ---@return number
    function engine:queueSize()
        return #self._queue
    end

    return engine
end

return RuleEngine
