---============================================================
--- MoveCommand - 移动命令
--- 移动不需要 Declare（非声明性行为）
---============================================================

local BattleBase = require("battle.BattleBase")
local MoveStep = require("battle.rule.steps.MoveStep")

local MoveCommand = {}

---@param mover table Entity
---@param targetGridX number
---@param targetGridY number
---@return table IBattleCommand
function MoveCommand.new(mover, targetGridX, targetGridY)
    local cmd = {
        _type = "MoveCommand",
        instanceId = BattleBase.nextId(),
        mover = mover,
        targetGridX = targetGridX,
        targetGridY = targetGridY,
    }

    function cmd:execute(world, logger)
        world.ruleEngine:enqueue(
            MoveStep.new(self.mover, self.targetGridX, self.targetGridY),
            self.instanceId
        )
    end

    return cmd
end

return MoveCommand
