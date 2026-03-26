---============================================================
--- AIActionResolver - AI 动作解析器
--- 将策略中的 action 配置转换为具体的 Command 对象
--- 包含目标选择逻辑
---============================================================

local BattleBase = require("battle.BattleBase")
local DeclareCommand = require("battle.command.DeclareCommand")
local AttackCommand = require("battle.command.AttackCommand")
local CastSpellCommand = require("battle.command.CastSpellCommand")
local MoveCommand = require("battle.command.MoveCommand")
local EndTurnCommand = require("battle.command.EndTurnCommand")
local AIConditionChecker = require("battle.ai.AIConditionChecker")

local gridDistance = AIConditionChecker.gridDistance

local AIActionResolver = {}

--------------------------------------------------------------
--- 目标选择器
--------------------------------------------------------------
local targetSelectors = {}

--- 最近的敌人
targetSelectors["nearest_enemy"] = function(world, entity, config)
    local enemies = world:getAliveEnemies(entity.team)
    local best, bestDist = nil, 999
    for _, e in ipairs(enemies) do
        local d = gridDistance(entity, e)
        if d < bestDist then
            bestDist = d
            best = e
        end
    end
    return best
end

--- HP 最低的敌人
targetSelectors["lowest_hp_enemy"] = function(world, entity, config)
    local enemies = world:getAliveEnemies(entity.team)
    local best, bestHp = nil, 99999
    for _, e in ipairs(enemies) do
        local hp = e:health()
        if hp and hp.hpLeft < bestHp then
            bestHp = hp.hpLeft
            best = e
        end
    end
    return best
end

--- 自身
targetSelectors["self"] = function(world, entity, config)
    return entity
end

--- 范围内没有指定状态的最近敌人
targetSelectors["nearest_enemy_missing_condition"] = function(world, entity, config)
    local condType = config.conditionType
    local range = config.range or 999
    local enemies = world:getAliveEnemies(entity.team)
    local best, bestDist = nil, 999
    for _, e in ipairs(enemies) do
        local d = gridDistance(entity, e)
        if d <= range then
            local hasCond = false
            local condComp = e:conditions()
            if condComp then
                for _, c in ipairs(condComp.activeConditions) do
                    if c.conditionType == condType and not c.isExpired then
                        hasCond = true
                        break
                    end
                end
            end
            if not hasCond and d < bestDist then
                bestDist = d
                best = e
            end
        end
    end
    return best
end

--- 拥有指定状态的最近敌人
targetSelectors["nearest_enemy_with_condition"] = function(world, entity, config)
    local condType = config.conditionType
    local enemies = world:getAliveEnemies(entity.team)
    local best, bestDist = nil, 999
    for _, e in ipairs(enemies) do
        local condComp = e:conditions()
        if condComp then
            for _, c in ipairs(condComp.activeConditions) do
                if c.conditionType == condType and not c.isExpired then
                    local d = gridDistance(entity, e)
                    if d < bestDist then
                        bestDist = d
                        best = e
                    end
                    break
                end
            end
        end
    end
    return best
end

--- 拥有增益效果的敌人（用于驱散魔法目标选择）
targetSelectors["enemy_with_buff"] = function(world, entity, config)
    local buffTypes = { "blessed", "mage_armor", "shield", "invisible", "shield_of_faith" }
    local enemies = world:getAliveEnemies(entity.team)
    for _, e in ipairs(enemies) do
        local condComp = e:conditions()
        if condComp then
            for _, c in ipairs(condComp.activeConditions) do
                for _, bt in ipairs(buffTypes) do
                    if c.conditionType == bt and not c.isExpired then
                        return e
                    end
                end
            end
        end
    end
    return nil
end

--- HP 最低的友军（用于治疗）
targetSelectors["lowest_hp_ally"] = function(world, entity, config)
    local allies = world:getTeamEntities(entity.team)
    local best, bestRatio = nil, 2.0
    for _, a in ipairs(allies) do
        if a.isAlive then
            local hp = a:health()
            if hp then
                local ratio = hp.hpLeft / hp.hpMax
                if ratio < bestRatio then
                    bestRatio = ratio
                    best = a
                end
            end
        end
    end
    return best
end

--- 选择目标
---@param world table BattleWorld
---@param entity table Entity
---@param actionConfig table 动作配置
---@return table|nil Entity
local function selectTarget(world, entity, actionConfig)
    local selectType = actionConfig.targetSelect or "nearest_enemy"
    local selector = targetSelectors[selectType]
    if selector then
        return selector(world, entity, actionConfig)
    end
    -- 回退到最近敌人
    return targetSelectors["nearest_enemy"](world, entity, actionConfig)
end

--------------------------------------------------------------
--- 动作解析
--------------------------------------------------------------

--- 解析主动动作 → Command
---@param world table BattleWorld
---@param entity table Entity
---@param actionConfig table {type, spellId, targetSelect, castLevel, ...}
---@return table|nil Command
function AIActionResolver.resolve(world, entity, actionConfig)
    local actionType = actionConfig.type

    if actionType == "attack" then
        local target = selectTarget(world, entity, actionConfig)
        if not target then return nil end
        local weapon = actionConfig.weapon  -- nil = 使用默认武器
        local cmd = AttackCommand.new(entity, target, weapon)
        return DeclareCommand.new(entity, cmd)

    elseif actionType == "cast_spell" then
        local spells = require("battle.data.spells")
        local spellData = spells[actionConfig.spellId]
        if not spellData then
            print(string.format("[AIActionResolver] 未知法术: %s", tostring(actionConfig.spellId)))
            return nil
        end

        -- 确定施法环位
        local castLevel = actionConfig.castLevel or spellData.level

        -- 选择目标
        local targets
        if actionConfig.targetSelect == "self" then
            targets = { entity }
        elseif spellData.targetType == "self" then
            targets = { entity }
        else
            local target = selectTarget(world, entity, actionConfig)
            if not target then return nil end
            targets = { target }
        end

        local cmd = CastSpellCommand.new(entity, spellData, targets, castLevel)
        return DeclareCommand.new(entity, cmd)

    elseif actionType == "end_turn" then
        return EndTurnCommand.new(entity)
    end

    print(string.format("[AIActionResolver] 未知动作类型: %s", tostring(actionType)))
    return nil
end

--- 解析反应动作 → Command（用于反制等）
---@param world table BattleWorld
---@param entity table Entity
---@param reactionConfig table 反应配置
---@param event table DeclareEvent
---@return table|nil Command
function AIActionResolver.resolveReaction(world, entity, reactionConfig, event)
    local actionType = reactionConfig.type or reactionConfig.action and reactionConfig.action.type

    if actionType == "counter_spell" then
        local CounterSpellCommand = require("battle.command.counter.CounterSpellCommand")
        local castLevel = reactionConfig.castLevel or 3
        local counterCmd = CounterSpellCommand.new(entity, event.declareCommand, castLevel)
        return DeclareCommand.new(entity, counterCmd)
    end

    return nil
end

--------------------------------------------------------------
--- 移动计算
--------------------------------------------------------------

--- 计算朝向目标移动的目标格位
---@param entity table Entity
---@param target table Entity
---@param maxSteps number 最大移动步数
---@return number|nil gridX, number|nil gridY
function AIActionResolver.calcMoveToward(entity, target, maxSteps)
    local pos = entity:position()
    local tPos = target:position()
    if not pos or not tPos then return nil, nil end

    local dx = tPos.gridX - pos.gridX
    local dy = tPos.gridY - pos.gridY
    local dist = math.max(math.abs(dx), math.abs(dy))
    if dist <= 0 then return nil, nil end

    -- 归一化方向
    local stepX = dx ~= 0 and (dx > 0 and 1 or -1) or 0
    local stepY = dy ~= 0 and (dy > 0 and 1 or -1) or 0

    local steps = math.min(maxSteps or 6, dist)
    return pos.gridX + stepX * steps, pos.gridY + stepY * steps
end

--- 计算远离目标移动的目标格位
---@param entity table Entity
---@param awayFrom table Entity
---@param steps number
---@return number|nil gridX, number|nil gridY
function AIActionResolver.calcMoveAway(entity, awayFrom, steps)
    local pos = entity:position()
    local tPos = awayFrom:position()
    if not pos or not tPos then return nil, nil end

    local dx = pos.gridX - tPos.gridX
    local dy = pos.gridY - tPos.gridY

    -- 归一化方向（远离）
    local stepX = dx ~= 0 and (dx > 0 and 1 or -1) or 0
    local stepY = dy ~= 0 and (dy > 0 and 1 or -1) or 0

    -- 如果在同一位置，随机方向
    if stepX == 0 and stepY == 0 then
        stepX = 1
    end

    return pos.gridX + stepX * steps, pos.gridY + stepY * steps
end

--- 计算移动到首选距离的目标格位
---@param entity table Entity
---@param target table Entity
---@param prefMin number 首选最小距离
---@param prefMax number 首选最大距离
---@param maxSteps number 最大移动步数
---@return number|nil gridX, number|nil gridY
function AIActionResolver.calcMoveToRange(entity, target, prefMin, prefMax, maxSteps)
    local dist = gridDistance(entity, target)
    maxSteps = maxSteps or 6

    if dist < prefMin then
        -- 太近，远离
        local retreatSteps = math.min(maxSteps, prefMin - dist)
        return AIActionResolver.calcMoveAway(entity, target, retreatSteps)
    elseif dist > prefMax then
        -- 太远，靠近
        local approachSteps = math.min(maxSteps, dist - prefMax)
        return AIActionResolver.calcMoveToward(entity, target, approachSteps)
    end

    -- 已在首选范围内
    return nil, nil
end

return AIActionResolver
