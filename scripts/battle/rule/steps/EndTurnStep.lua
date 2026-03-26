---============================================================
--- EndTurnStep - 回合结束规则步骤
--- Condition 回合结束效果
---============================================================

local BattleBase = require("battle.BattleBase")
local EndTurnContext = require("battle.rule.contexts.EndTurnContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest

local EndTurnStep = {}

---@param entity table Entity
---@return table
function EndTurnStep.new(entity)
    local step = {
        _type = "EndTurnStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        local ctx = EndTurnContext.new(entity)
        ConditionUtils.applyConditionModifiers(entity, CI.TURN, ctx)

        logger:info(string.format("=== %s 的回合结束 ===", entity.name))

        world.eventBus:publish({
            _type = "TurnEndEvent",
            instanceId = BattleBase.nextId(),
            entity = entity,
            needsPresentation = false,
        })

        engine:flushScheduled(ctx)
    end

    return step
end

return EndTurnStep
