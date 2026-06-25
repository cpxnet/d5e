---============================================================
--- AIEvaluator - AI 策略评估主逻辑
--- 读取策略配置 → 按优先级评估条件 → 生成行动计划
---
--- 行动计划格式:
---   { commands = {cmd1, cmd2, ..., EndTurnCommand} }
---============================================================

local AIConditionChecker = require("battle.ai.AIConditionChecker")
local AIActionResolver = require("battle.ai.AIActionResolver")
local MoveCommand = require("battle.command.MoveCommand")
local EndTurnCommand = require("battle.command.EndTurnCommand")
local ConditionBase = require("battle.condition.ConditionBase")

local gridDistance = AIConditionChecker.gridDistance

local AIEvaluator = {}

--------------------------------------------------------------
--- 移动评估
--- 根据策略的 movement 配置决定是否需要移动
--------------------------------------------------------------

---@param world table BattleWorld
---@param entity table Entity
---@param movementConfig table|nil {preferredRange, fallback}
---@return table|nil MoveCommand
local function evaluateMovement(world, entity, movementConfig)
    if not movementConfig then return nil end

    local res = entity:battleRes()
    if not res or res.moveDistanceLeft <= 0 then return nil end

    local maxSteps = res.moveDistanceLeft

    -- 首选距离模式：维持与最近敌人的距离
    if movementConfig.preferredRange then
        local pref = movementConfig.preferredRange
        local nearest = nil
        local nearestDist = 999
        local enemies = world:getAliveEnemies(entity.team)
        for _, e in ipairs(enemies) do
            local d = gridDistance(entity, e)
            if d < nearestDist then
                nearestDist = d
                nearest = e
            end
        end

        if nearest then
            local gx, gy = AIActionResolver.calcMoveToRange(
                entity, nearest,
                pref.min or 1, pref.max or 1,
                maxSteps,
                movementConfig.keepMaxDistance
            )
            if gx and gy then
                return MoveCommand.new(entity, gx, gy)
            end
        end
    end

    -- 兜底移动模式
    if movementConfig.fallback then
        local fallback = movementConfig.fallback
        if fallback == "move_toward_nearest" then
            local enemies = world:getAliveEnemies(entity.team)
            local nearest, nearestDist = nil, 999
            for _, e in ipairs(enemies) do
                local d = gridDistance(entity, e)
                if d < nearestDist then
                    nearestDist = d
                    nearest = e
                end
            end
            if nearest and nearestDist > 1 then
                local gx, gy = AIActionResolver.calcMoveToward(entity, nearest, maxSteps)
                if gx and gy then
                    return MoveCommand.new(entity, gx, gy)
                end
            end
        elseif fallback == "move_toward_lowest_hp" then
            local enemies = world:getAliveEnemies(entity.team)
            local target, lowestHp = nil, 99999
            for _, e in ipairs(enemies) do
                local hp = e:health()
                if hp and hp.hpLeft < lowestHp then
                    lowestHp = hp.hpLeft
                    target = e
                end
            end
            if target then
                local d = gridDistance(entity, target)
                if d > 1 then
                    local gx, gy = AIActionResolver.calcMoveToward(entity, target, maxSteps)
                    if gx and gy then
                        return MoveCommand.new(entity, gx, gy)
                    end
                end
            end
        elseif fallback == "move_away" then
            local enemies = world:getAliveEnemies(entity.team)
            local nearest, nearestDist = nil, 999
            for _, e in ipairs(enemies) do
                local d = gridDistance(entity, e)
                if d < nearestDist then
                    nearestDist = d
                    nearest = e
                end
            end
            if nearest then
                local gx, gy = AIActionResolver.calcMoveAway(entity, nearest, maxSteps)
                if gx and gy then
                    return MoveCommand.new(entity, gx, gy)
                end
            end
        end
    end

    return nil
end

--------------------------------------------------------------
--- 主评估逻辑
--------------------------------------------------------------

--- 评估策略并生成行动计划
---@param world table BattleWorld
---@param entity table Entity
---@param strategy table 策略配置
---@return table plan { commands = Command[] }
function AIEvaluator.evaluate(world, entity, strategy)
    local commands = {}

    if not strategy then
        -- 没有策略，直接结束回合
        table.insert(commands, EndTurnCommand.new(entity))
        return { commands = commands }
    end

    -- 1. 评估移动
    local moveCmd = evaluateMovement(world, entity, strategy.movement)

    -- 2. 评估动作（使用移动后的假设位置，以便正确判断攻击射程）
    --    临时将实体位置设置为移动目标格，评估完成后恢复
    local pos = entity:position()
    local origX, origY
    if moveCmd and pos then
        origX, origY = pos.gridX, pos.gridY
        pos.gridX = moveCmd.targetGridX
        pos.gridY = moveCmd.targetGridY
    end

    local actionCmd = nil
    local matchedBonusAction = nil
    if strategy.priorities then
        for _, priority in ipairs(strategy.priorities) do
            if AIConditionChecker.checkAll(world, entity, priority.conditions) then
                actionCmd = AIActionResolver.resolve(world, entity, priority.action)
                if actionCmd then
                    matchedBonusAction = priority.bonusAction
                    world.logger:debug(string.format(
                        "AI [%s] 选择动作: %s",
                        entity.name, priority.name or priority.action.type
                    ))
                    break  -- 第一个匹配的优先级
                end
            end
        end
    end

    -- 3. 如果没有匹配的动作，检查是否有兜底行为
    if not actionCmd and strategy.fallbackAction then
        actionCmd = AIActionResolver.resolve(world, entity, strategy.fallbackAction)
    end

    -- 恢复实体位置（评估完毕，命令执行时会由 MoveStep 真正更新位置）
    if origX then
        pos.gridX = origX
        pos.gridY = origY
    end

    -- 3.1 疾走(Dash)：没有可用动作时，用动作点换取额外移动距离
    --     条件：策略开启 dashWhenIdle、仍有动作点、没有匹配到实质攻击/施法动作
    --     注意：end_turn 类型的 fallbackAction 不算"有用动作"，不阻止疾走
    local usedDashAction = false
    local hasRealAction = actionCmd and actionCmd._type ~= "EndTurnCommand"
    if not hasRealAction and strategy.movement and strategy.movement.dashWhenIdle then
        local res = entity:battleRes()
        if res and res.actionLeft > 0 then
            -- 检查是否还需要移动（距目标还有距离）
            local needsMoreMove = false
            local enemies = world:getAliveEnemies(entity.team)
            if #enemies > 0 then
                local nearest, nearestDist = nil, 999
                for _, e in ipairs(enemies) do
                    local d = gridDistance(entity, e)
                    if d < nearestDist then
                        nearestDist = d
                        nearest = e
                    end
                end

                if nearest then
                    local moveCfg = strategy.movement
                    if moveCfg.preferredRange then
                        local pref = moveCfg.preferredRange
                        -- 距离不在首选范围内，需要更多移动
                        if nearestDist > (pref.max or 1) or nearestDist < (pref.min or 1) then
                            needsMoreMove = true
                        end
                    elseif moveCfg.fallback == "move_toward_nearest"
                        or moveCfg.fallback == "move_toward_lowest_hp" then
                        -- 近战还没贴到目标身边（距离 > 1）
                        if nearestDist > 1 then
                            needsMoreMove = true
                        end
                    elseif moveCfg.fallback == "move_away" then
                        -- 远程被近身，需要拉开距离
                        if nearestDist < 3 then
                            needsMoreMove = true
                        end
                    end
                end
            end

            if needsMoreMove then
                -- 消耗动作点，获得额外移动距离
                local char = entity:character()
                local extraMove = char and char.speed or 6
                res.moveDistanceLeft = res.moveDistanceLeft + extraMove
                res.actionLeft = res.actionLeft - 1
                usedDashAction = true
                -- 疾走消耗了动作点，清除 fallbackAction 产生的 end_turn
                if actionCmd and actionCmd._type == "EndTurnCommand" then
                    actionCmd = nil
                end
                world.logger:debug(string.format(
                    "AI [%s] 使用动作: 疾走 (Dash) → 额外移动 %d 格",
                    entity.name, extraMove
                ))

                -- 重新评估移动（用新增的移动距离继续移动）
                local dashMoveCmd = evaluateMovement(world, entity, strategy.movement)
                if dashMoveCmd then
                    if moveCmd then
                        -- 已有第一段移动，追加第二段
                        table.insert(commands, moveCmd)
                        moveCmd = dashMoveCmd
                    else
                        moveCmd = dashMoveCmd
                    end
                end
            end
        end
    end

    -- 3.5 执行附赠动作（立即生效，不走 Command 队列）
    if matchedBonusAction then
        local res = entity:battleRes()
        if res and res.bonusActionLeft > 0 then
            local baType = matchedBonusAction.type
            if baType == "disengage" then
                -- 灵巧脱身: 添加 Disengage 条件, 本回合移动不触发 AoO
                local conditions = entity:conditions()
                if conditions then
                    local disengageCond = ConditionBase.new("Disengage", entity, entity, {
                        duration = 1,
                    })
                    conditions:add(disengageCond)
                end
                res.bonusActionLeft = res.bonusActionLeft - 1
                world.logger:debug(string.format(
                    "AI [%s] 附赠动作: 脱离 (Disengage)", entity.name
                ))
            elseif baType == "dash" then
                -- 疾走: 本回合移动距离翻倍
                if res then
                    local char = entity:character()
                    local extraMove = char and char.speed or 6
                    res.moveDistanceLeft = res.moveDistanceLeft + extraMove
                end
                res.bonusActionLeft = res.bonusActionLeft - 1
                world.logger:debug(string.format(
                    "AI [%s] 附赠动作: 疾走 (Dash)", entity.name
                ))
            elseif baType == "hide" then
                -- 躲藏: 添加 Invisible 条件
                local conditions = entity:conditions()
                if conditions then
                    local hideCond = ConditionBase.new("Invisible", entity, entity, {
                        duration = 1,
                    })
                    conditions:add(hideCond)
                end
                res.bonusActionLeft = res.bonusActionLeft - 1
                world.logger:debug(string.format(
                    "AI [%s] 附赠动作: 躲藏 (Hide)", entity.name
                ))
            end
        end
    end

    -- 4. 组装命令序列：移动 → 动作 → 结束
    if moveCmd then
        table.insert(commands, moveCmd)
    end
    if actionCmd then
        table.insert(commands, actionCmd)
    end
    table.insert(commands, EndTurnCommand.new(entity))

    return { commands = commands }
end

--- 评估反应策略（收到 DeclareEvent 时调用）
---@param world table BattleWorld
---@param entity table Entity
---@param strategy table 策略配置
---@param event table DeclareEvent
---@return table|nil Command 反应命令
function AIEvaluator.evaluateReaction(world, entity, strategy, event)
    if not strategy or not strategy.reactions then return nil end

    for _, reaction in ipairs(strategy.reactions) do
        -- 检查触发器匹配
        if reaction.trigger == "enemy_casts_spell" then
            if event.contentType ~= "CastSpellCommand" then
                goto continue
            end
        end

        -- 检查条件
        if AIConditionChecker.checkAll(world, entity, reaction.conditions) then
            local cmd = AIActionResolver.resolveReaction(
                world, entity, reaction.action, event
            )
            if cmd then
                world.logger:debug(string.format(
                    "AI [%s] 触发反应: %s",
                    entity.name, reaction.name or reaction.action.type
                ))
                return cmd
            end
        end

        ::continue::
    end

    return nil
end

return AIEvaluator
