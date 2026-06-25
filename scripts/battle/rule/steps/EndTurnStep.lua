---============================================================
--- EndTurnStep - 回合结束规则步骤
--- Condition 回合结束效果
---============================================================

local BattleBase = require("battle.BattleBase")
local EndTurnContext = require("battle.rule.contexts.EndTurnContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest
local AI = BattleBase.AbilityIndex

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

        -- repeatSave: 回合结束重骰豁免（如 hold_person、hold_monster）
        local condComp = entity:conditions()
        if condComp then
            local SavingThrowStep = require("battle.rule.steps.SavingThrowStep")
            local RemoveConditionStep = require("battle.rule.steps.RemoveConditionStep")

            for _, cond in ipairs(condComp.activeConditions) do
                if cond.repeatSave and not cond.isExpired then
                    local rs = cond.repeatSave
                    -- 重新计算施法者的法术 DC
                    local dc = 10
                    if cond.source then
                        local srcChar = cond.source:character()
                        if srcChar then
                            local abilIdx = AI[rs.dcAbility] or AI.INT
                            local abilMod = srcChar.attribModifiers[abilIdx] or 0
                            dc = 8 + srcChar.proficiencyBonus + abilMod
                        end
                    end

                    local condRef = cond
                    local onSuccess = function(saveCtx, stepId)
                        saveCtx:schedule(
                            RemoveConditionStep.new(entity, condRef.instanceId),
                            stepId
                        )
                    end

                    ctx:schedule(
                        SavingThrowStep.new(cond.source or entity, entity, rs.ability, dc, onSuccess, nil),
                        self.instanceId
                    )
                end
            end
        end

        logger:info(string.format("=== %s 的回合结束 ===", entity.name))
        world:log(string.format("--- %s 的回合结束 ---", entity.name))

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
