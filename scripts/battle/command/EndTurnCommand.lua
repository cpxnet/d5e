---============================================================
--- EndTurnCommand - 结束回合命令
---============================================================

local BattleBase = require("battle.BattleBase")

local EndTurnCommand = {}

---@param entity table Entity
---@return table IBattleCommand
function EndTurnCommand.new(entity)
    local cmd = {
        _type = "EndTurnCommand",
        instanceId = BattleBase.nextId(),
        entity = entity,
    }

    function cmd:execute(world, logger)
        world.turnManager:requestTurnEnd(self.entity)
    end

    return cmd
end

return EndTurnCommand
