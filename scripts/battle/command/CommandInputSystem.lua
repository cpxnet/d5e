---============================================================
--- CommandInputSystem - 命令收集系统
--- 从 Player/AI Controller 收集命令，注入 CommandSystem
---============================================================

local BattleBase = require("battle.BattleBase")

local CommandInputSystem = {}

---@return table
function CommandInputSystem.new()
    local sys = {
        _type = "CommandInputSystem",
        instanceId = BattleBase.nextId(),
        _sources = {},  -- ICommandSource[]
    }

    --- 添加命令源（Controller）
    ---@param source table 必须实现 collectCommands(world, activeEntity, frameId) → Command[]
    function sys:addSource(source)
        table.insert(self._sources, source)
    end

    --- 每帧收集命令（Phase 1 调用）
    ---@param world table BattleWorld
    ---@param frameId number
    function sys:tick(world, frameId)
        local activeEntity = world.turnManager:currentEntity()
        if not activeEntity then return end
        if not activeEntity.isAlive then return end

        for _, source in ipairs(self._sources) do
            local commands = source:collectCommands(world, activeEntity, frameId)
            if commands then
                for _, cmd in ipairs(commands) do
                    world.commandSystem:enqueue(cmd)
                end
            end
        end
    end

    return sys
end

return CommandInputSystem
