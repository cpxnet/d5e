---============================================================
--- StartTurnStep - 回合开始规则步骤
--- 重置回合资源 + Condition 回合开始效果 + 移除过期 Condition
---============================================================

local BattleBase = require("battle.BattleBase")
local StartTurnContext = require("battle.rule.contexts.StartTurnContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local DeathSaveStep = require("battle.rule.steps.DeathSaveStep")
local CI = BattleBase.ConditionInterest

local StartTurnStep = {}

---@param entity table Entity
---@return table
function StartTurnStep.new(entity)
    local step = {
        _type = "StartTurnStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 濒死状态：调度死亡豁免，跳过正常回合
        local health = entity:health()
        local condComp = entity:conditions()
        local isDying = health and health.hpLeft <= 0
            and condComp and condComp:findByType("unconscious")

        if isDying then
            logger:info(string.format("=== %s 的回合开始（濒死） ===", entity.name))
            world:log(string.format("--- %s 的回合（濒死）---", entity.name))
            world.eventBus:publish({
                _type = "TurnStartEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                isDying = true,
                needsPresentation = true,
            })
            local deathSave = DeathSaveStep.new(entity)
            deathSave:execute(engine, world, logger)
            return
        end

        -- 重置回合资源
        local res = entity:battleRes()
        local char = entity:character()
        if res and char then
            res.actionLeft = 1
            res.bonusActionLeft = 1
            res.reactionLeft = 1
            res.moveDistanceLeft = char.speed
            res.usedSpellSlotThisTurn = false -- PHB5R: 每回合重置
            res.freeInteractionUsed = false  -- 自由互动每回合重置
            char._sneakAttackUsedThisTurn = false -- 偷袭每回合重置
        end

        -- 构建 Context，让 Condition 处理回合开始效果
        local ctx = StartTurnContext.new(entity)
        ConditionUtils.applyConditionModifiers(entity, CI.TURN, ctx)

        -- 移除过期 Condition
        condComp = entity:conditions()
        if condComp then
            condComp:removeExpired()
        end

        logger:info(string.format("=== %s 的回合开始 ===", entity.name))
        world:log(string.format("--- %s 的回合开始 ---", entity.name))

        -- 发布事件
        world.eventBus:publish({
            _type = "TurnStartEvent",
            instanceId = BattleBase.nextId(),
            entity = entity,
            needsPresentation = true,
        })

        engine:flushScheduled(ctx)
    end

    return step
end

return StartTurnStep
