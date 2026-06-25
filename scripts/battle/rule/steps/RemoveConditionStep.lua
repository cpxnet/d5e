---============================================================
--- RemoveConditionStep - 移除状态效果
--- 按 instanceId 或 conditionType 移除
---============================================================

local BattleBase = require("battle.BattleBase")

local RemoveConditionStep = {}

---@param target table Entity
---@param conditionId number|nil instanceId 精确移除
---@param conditionType string|nil 按类型移除（移除第一个匹配的）
---@return table IRuleStep
function RemoveConditionStep.new(target, conditionId, conditionType)
    local step = {
        _type = "RemoveConditionStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        local condComp = target:conditions()
        if not condComp then return end

        local removed = false
        local removedName = ""

        if conditionId then
            -- 精确移除
            for i = #condComp.activeConditions, 1, -1 do
                local cond = condComp.activeConditions[i]
                if cond.instanceId == conditionId then
                    removedName = cond.conditionType or cond._type
                    table.remove(condComp.activeConditions, i)
                    removed = true
                    break
                end
            end
        elseif conditionType then
            -- 按类型移除（第一个匹配）
            for i = #condComp.activeConditions, 1, -1 do
                local cond = condComp.activeConditions[i]
                if cond.conditionType == conditionType then
                    removedName = conditionType
                    conditionId = cond.instanceId
                    table.remove(condComp.activeConditions, i)
                    removed = true
                    break
                end
            end
        end

        if removed then
            logger:info(string.format(
                "%s 的 %s 被移除",
                target.name, removedName
            ))
            world:log(string.format("%s 的 %s 状态被移除", target.name, removedName))
            world.eventBus:publish({
                _type = "ConditionRemovedEvent",
                instanceId = BattleBase.nextId(),
                target = target,
                conditionId = conditionId,
                conditionType = removedName,
                needsPresentation = true,
            })
        end
    end

    return step
end

return RemoveConditionStep
