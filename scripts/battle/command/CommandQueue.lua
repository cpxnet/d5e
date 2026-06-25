---============================================================
--- CommandQueue - 命令队列
--- 快照边界分帧执行
---============================================================

local BattleBase = require("battle.BattleBase")

local CommandQueue = {}

---@return table
function CommandQueue.new()
    local queue = {
        _type = "CommandQueue",
        instanceId = BattleBase.nextId(),
        _queue = {},  -- IBattleCommand[]
    }

    --- 入队
    ---@param cmd table IBattleCommand
    function queue:enqueue(cmd)
        table.insert(self._queue, cmd)
    end

    --- 查看队首
    ---@return table|nil
    function queue:peek()
        return self._queue[1]
    end

    --- 是否为空
    ---@return boolean
    function queue:isEmpty()
        return #self._queue == 0
    end

    --- 快照边界执行：只执行本帧已有的命令
    ---@param world table BattleWorld
    ---@param logger table BattleLogger
    function queue:executeFrameBatch(world, logger)
        local batchCount = #self._queue
        for i = 1, batchCount do
            local cmd = table.remove(self._queue, 1)
            local ok, err = pcall(cmd.execute, cmd, world, logger)
            if not ok then
                print(string.format("[CommandQueue] ERROR executing %s: %s",
                    cmd._type or "Command", tostring(err)))
            end
        end
    end

    --- 队列长度
    ---@return number
    function queue:size()
        return #self._queue
    end

    --- 获取队列中所有命令（只读，用于 adjudicate 遍历）
    ---@return table[]
    function queue:getAll()
        return self._queue
    end

    return queue
end

return CommandQueue
