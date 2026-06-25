---============================================================
--- PlayerCommandSource - 玩家输入命令源
--- ICommandSource 实现：将 UI 提交的命令转发给 CommandInputSystem
--- UI 通过 submit() 提交命令，collectCommands() 按帧取出
---============================================================

local BattleBase = require("battle.BattleBase")

local PlayerCommandSource = {}

---创建玩家命令源
---@return table ICommandSource
function PlayerCommandSource.new()
    local source = {
        _type = "PlayerCommandSource",
        instanceId = BattleBase.nextId(),
        _pendingCommands = {},  -- 玩家从 UI 提交的命令队列
        _activeEntity = nil,    -- 当前轮到的玩家实体（仅 player 回合有值）
    }

    -------------------------------------------------------
    --- ICommandSource 接口实现
    --- 在 CommandInputSystem.tick() 每帧调用
    ---@param world table BattleWorld
    ---@param activeEntity table 当前行动实体
    ---@param frameId number
    ---@return table Command[]
    -------------------------------------------------------
    function source:collectCommands(world, activeEntity, frameId)
        -- 只在玩家回合收集
        if activeEntity.team ~= "player" then
            self._activeEntity = nil
            return {}
        end

        self._activeEntity = activeEntity

        -- 取出并清空待处理命令
        local cmds = self._pendingCommands
        self._pendingCommands = {}
        return cmds
    end

    -------------------------------------------------------
    --- UI 调用此方法提交命令
    ---@param command table Command 实例
    -------------------------------------------------------
    function source:submit(command)
        table.insert(self._pendingCommands, command)
    end

    -------------------------------------------------------
    --- 查询当前是否轮到玩家操作
    ---@return boolean
    -------------------------------------------------------
    function source:isPlayerTurn()
        return self._activeEntity ~= nil
    end

    -------------------------------------------------------
    --- 获取当前行动的玩家实体
    ---@return table|nil Entity
    -------------------------------------------------------
    function source:getActiveEntity()
        return self._activeEntity
    end

    -------------------------------------------------------
    --- 清空未提交的命令（切换状态时调用）
    -------------------------------------------------------
    function source:clearPending()
        self._pendingCommands = {}
    end

    return source
end

return PlayerCommandSource
