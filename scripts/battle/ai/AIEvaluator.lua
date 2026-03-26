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
                maxSteps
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

    -- 2. 评估动作优先级
    local actionCmd = nil
    if strategy.priorities then
        for _, priority in ipairs(strategy.priorities) do
            if AIConditionChecker.checkAll(world, entity, priority.conditions) then
                actionCmd = AIActionResolver.resolve(world, entity, priority.action)
                if actionCmd then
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
