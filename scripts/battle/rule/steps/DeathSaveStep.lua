---============================================================
--- DeathSaveStep - 死亡豁免检定 (PHB5R)
--- DC10 d20; 自然1=2次失败; 自然20=恢复1HP+脱离濒死;
--- 3次成功=稳定; 3次失败=死亡
---============================================================

local BattleBase = require("battle.BattleBase")

local DeathSaveStep = {}

---@param entity table Entity (处于濒死状态)
---@return table IRuleStep
function DeathSaveStep.new(entity)
    local step = {
        _type = "DeathSaveStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        local health = entity:health()
        if not health then return end

        -- 已经稳定或已死亡，跳过
        if entity.isAlive or health.hpLeft > 0 then return end
        if health.deathSaveFailures >= 3 then return end
        if health.deathSaveSuccesses >= 3 then return end

        local roll = world.rng:roll(20)

        logger:info(string.format(
            "%s 进行死亡豁免检定: d20=%d",
            entity.name, roll
        ))

        if roll == 20 then
            -- 自然20：恢复1HP，脱离濒死
            health.hpLeft = 1
            health.deathSaveSuccesses = 0
            health.deathSaveFailures = 0
            entity.isAlive = true

            -- 移除 Unconscious 状态
            local condComp = entity:conditions()
            if condComp then
                local uncCond = condComp:findByType("unconscious")
                if uncCond then
                    uncCond.isExpired = true
                    condComp:removeExpired()
                end
            end

            logger:info(string.format(
                "%s 自然20! 恢复1HP，脱离濒死!",
                entity.name
            ))
            world:log(string.format("%s 死亡豁免: d20=%d → 自然20! 恢复1HP，脱离濒死!",
                entity.name, roll))

            world.eventBus:publish({
                _type = "DeathSaveEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                roll = roll,
                result = "revived",
                successes = 0,
                failures = 0,
                needsPresentation = true,
            })

        elseif roll == 1 then
            -- 自然1：算2次失败
            health.deathSaveFailures = health.deathSaveFailures + 2
            logger:info(string.format(
                "%s 自然1! 死亡豁免失败+2 (累计%d次)",
                entity.name, health.deathSaveFailures
            ))
            world:log(string.format("%s 死亡豁免: d20=%d → 大失败! 失败+2 (累计%d)",
                entity.name, roll, health.deathSaveFailures))

            world.eventBus:publish({
                _type = "DeathSaveEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                roll = roll,
                result = "critical_failure",
                successes = health.deathSaveSuccesses,
                failures = health.deathSaveFailures,
                needsPresentation = true,
            })

        elseif roll >= 10 then
            -- 成功
            health.deathSaveSuccesses = health.deathSaveSuccesses + 1
            logger:info(string.format(
                "%s 死亡豁免成功 (%d/3)",
                entity.name, health.deathSaveSuccesses
            ))
            world:log(string.format("%s 死亡豁免: d20=%d → 成功 (%d/3)",
                entity.name, roll, health.deathSaveSuccesses))

            world.eventBus:publish({
                _type = "DeathSaveEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                roll = roll,
                result = "success",
                successes = health.deathSaveSuccesses,
                failures = health.deathSaveFailures,
                needsPresentation = true,
            })
        else
            -- 失败
            health.deathSaveFailures = health.deathSaveFailures + 1
            logger:info(string.format(
                "%s 死亡豁免失败 (%d/3)",
                entity.name, health.deathSaveFailures
            ))
            world:log(string.format("%s 死亡豁免: d20=%d → 失败 (%d/3)",
                entity.name, roll, health.deathSaveFailures))

            world.eventBus:publish({
                _type = "DeathSaveEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                roll = roll,
                result = "failure",
                successes = health.deathSaveSuccesses,
                failures = health.deathSaveFailures,
                needsPresentation = true,
            })
        end

        -- 3次失败 → 真正死亡
        if health.deathSaveFailures >= 3 then
            entity.isAlive = false
            logger:info(string.format("%s 死亡豁免3次失败，死亡!", entity.name))
            world:log(string.format("%s 死亡豁免3次失败，死亡!", entity.name))
            world.eventBus:publish({
                _type = "EntityDeathEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                killer = nil,
                needsPresentation = true,
            })
        end

        -- 3次成功 → 稳定（仍0HP，不再掷骰）
        if health.deathSaveSuccesses >= 3 then
            logger:info(string.format(
                "%s 死亡豁免3次成功，伤势稳定!",
                entity.name
            ))
            world:log(string.format("%s 死亡豁免3次成功，伤势稳定!", entity.name))
            world.eventBus:publish({
                _type = "StabilizedEvent",
                instanceId = BattleBase.nextId(),
                entity = entity,
                needsPresentation = true,
            })
        end
    end

    return step
end

return DeathSaveStep
