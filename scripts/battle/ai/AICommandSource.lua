---============================================================
--- AICommandSource - AI 统一命令源
--- ICommandSource 实现：在 AI 实体回合时委托 AIControllerComp 生成命令
--- 注册到 CommandInputSystem，与 PlayerCommandSource 并列
---============================================================

local BattleBase = require("battle.BattleBase")

local AICommandSource = {}

---@return table ICommandSource
function AICommandSource.new()
    local source = {
        _type = "AICommandSource",
        instanceId = BattleBase.nextId(),
    }

    --- ICommandSource 接口实现
    ---@param world table BattleWorld
    ---@param activeEntity table 当前行动的实体
    ---@param frameId number
    ---@return table[] Command[]
    function source:collectCommands(world, activeEntity, frameId)
        -- 玩家回合不处理
        if activeEntity.team == "player" then
            return {}
        end

        -- 从当前行动实体上读取 AIControllerComp
        local aiComp = activeEntity:get("AIControllerComp")
        if not aiComp then
            -- 没有 AI 组件的非玩家实体：自动结束回合
            local EndTurnCommand = require("battle.command.EndTurnCommand")
            return { EndTurnCommand.new(activeEntity) }
        end

        -- 委托 AIControllerComp 生成命令
        return aiComp:collectCommands(world, activeEntity, frameId)
    end

    return source
end

return AICommandSource
