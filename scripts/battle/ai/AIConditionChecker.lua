---============================================================
--- AIConditionChecker - AI 条件评估器
--- 数据驱动：策略中的 conditions 数组由此模块统一评估
--- 每个条件是 {type = "xxx", ...参数}，全部满足才通过
---============================================================

local AIConditionChecker = {}

--------------------------------------------------------------
--- 辅助函数
--------------------------------------------------------------

--- 网格距离（切比雪夫距离，对角线=1）
---@param entityA table Entity
---@param entityB table Entity
---@return number
local function gridDistance(entityA, entityB)
    local posA = entityA:position()
    local posB = entityB:position()
    if not posA or not posB then return 999 end
    local dx = math.abs(posA.gridX - posB.gridX)
    local dy = math.abs(posA.gridY - posB.gridY)
    return math.max(dx, dy)
end

--------------------------------------------------------------
--- 条件检查器注册表（dispatch table）
--- 签名: function(world, entity, cond) → boolean
--------------------------------------------------------------
local checkers = {}

-- HP 低于百分比
checkers["hp_below_percent"] = function(world, entity, cond)
    local hp = entity:health()
    if not hp then return false end
    return (hp.hpLeft / hp.hpMax * 100) < cond.value
end

-- HP 高于百分比
checkers["hp_above_percent"] = function(world, entity, cond)
    local hp = entity:health()
    if not hp then return false end
    return (hp.hpLeft / hp.hpMax * 100) >= cond.value
end

-- 有主动动作
checkers["has_action"] = function(world, entity, cond)
    local res = entity:battleRes()
    return res and res.actionLeft > 0
end

-- 有附赠动作
checkers["has_bonus_action"] = function(world, entity, cond)
    local res = entity:battleRes()
    return res and res.bonusActionLeft > 0
end

-- 有反应
checkers["has_reaction"] = function(world, entity, cond)
    local res = entity:battleRes()
    return res and res.reactionLeft > 0
end

-- 有指定环位的法术位
checkers["has_spell_slot"] = function(world, entity, cond)
    local caster = entity:casterRes()
    if not caster then return false end
    local level = cond.level or 1
    return caster.slotLeft[level] and caster.slotLeft[level] > 0
end

-- 有任意 >= 指定环位的法术位
checkers["has_spell_slot_gte"] = function(world, entity, cond)
    local caster = entity:casterRes()
    if not caster then return false end
    local minLevel = cond.level or 1
    for i = minLevel, 9 do
        if caster.slotLeft[i] and caster.slotLeft[i] > 0 then
            return true
        end
    end
    return false
end

-- 有剩余移动距离
checkers["has_movement"] = function(world, entity, cond)
    local res = entity:battleRes()
    return res and res.moveDistanceLeft > 0
end

--------------------------------------------------------------
--- 范围相关条件
--------------------------------------------------------------

-- 有敌人在指定范围内
checkers["enemy_in_range"] = function(world, entity, cond)
    local range = cond.range or 1
    local enemies = world:getAliveEnemies(entity.team)
    for _, e in ipairs(enemies) do
        if gridDistance(entity, e) <= range then
            return true
        end
    end
    return false
end

-- 没有敌人在指定范围内
checkers["no_enemy_in_range"] = function(world, entity, cond)
    local range = cond.range or 1
    local enemies = world:getAliveEnemies(entity.team)
    for _, e in ipairs(enemies) do
        if gridDistance(entity, e) <= range then
            return false
        end
    end
    return true
end

-- 指定范围内的敌人数量 >= minCount
checkers["enemy_count_in_range"] = function(world, entity, cond)
    local range = cond.range or 6
    local minCount = cond.minCount or 2
    local count = 0
    local enemies = world:getAliveEnemies(entity.team)
    for _, e in ipairs(enemies) do
        if gridDistance(entity, e) <= range then
            count = count + 1
        end
    end
    return count >= minCount
end

--------------------------------------------------------------
--- 状态效果条件
--------------------------------------------------------------

-- 自身拥有指定状态
checkers["self_has_condition"] = function(world, entity, cond)
    local condComp = entity:conditions()
    if not condComp then return false end
    for _, c in ipairs(condComp.activeConditions) do
        if c.conditionType == cond.conditionType and not c.isExpired then
            return true
        end
    end
    return false
end

-- 自身没有指定状态
checkers["self_missing_condition"] = function(world, entity, cond)
    local condComp = entity:conditions()
    if not condComp then return true end
    for _, c in ipairs(condComp.activeConditions) do
        if c.conditionType == cond.conditionType and not c.isExpired then
            return false
        end
    end
    return true
end

-- 有任意敌人拥有指定状态
checkers["any_enemy_has_condition"] = function(world, entity, cond)
    local enemies = world:getAliveEnemies(entity.team)
    for _, e in ipairs(enemies) do
        local condComp = e:conditions()
        if condComp then
            for _, c in ipairs(condComp.activeConditions) do
                if c.conditionType == cond.conditionType and not c.isExpired then
                    return true
                end
            end
        end
    end
    return false
end

-- 有任意敌人缺少指定状态（且在范围内）
checkers["any_enemy_missing_condition_in_range"] = function(world, entity, cond)
    local range = cond.range or 999
    local enemies = world:getAliveEnemies(entity.team)
    for _, e in ipairs(enemies) do
        if gridDistance(entity, e) <= range then
            local condComp = e:conditions()
            local hasCond = false
            if condComp then
                for _, c in ipairs(condComp.activeConditions) do
                    if c.conditionType == cond.conditionType and not c.isExpired then
                        hasCond = true
                        break
                    end
                end
            end
            if not hasCond then
                return true
            end
        end
    end
    return false
end

--------------------------------------------------------------
--- 战斗状态条件
--------------------------------------------------------------

-- 当前回合轮次
checkers["round_lte"] = function(world, entity, cond)
    return world.turnManager:getRoundNumber() <= (cond.value or 1)
end

checkers["round_gte"] = function(world, entity, cond)
    return world.turnManager:getRoundNumber() >= (cond.value or 1)
end

checkers["round_is"] = function(world, entity, cond)
    return world.turnManager:getRoundNumber() == (cond.value or 1)
end

-- 队友存活数量 >= N（用于巫婆集团检查）
checkers["allies_alive_gte"] = function(world, entity, cond)
    local count = 0
    local allies = world:getTeamEntities(entity.team)
    for _, a in ipairs(allies) do
        if a.isAlive and a.instanceId ~= entity.instanceId then
            count = count + 1
        end
    end
    return count >= (cond.value or 1)
end

-- 队友存活数量 < N
checkers["allies_alive_lt"] = function(world, entity, cond)
    local count = 0
    local allies = world:getTeamEntities(entity.team)
    for _, a in ipairs(allies) do
        if a.isAlive and a.instanceId ~= entity.instanceId then
            count = count + 1
        end
    end
    return count < (cond.value or 1)
end

-- 恒真（用于默认/兜底优先级）
checkers["always"] = function(world, entity, cond)
    return true
end

--------------------------------------------------------------
--- 公开 API
--------------------------------------------------------------

--- 检查单个条件
---@param world table BattleWorld
---@param entity table Entity
---@param condition table {type, ...}
---@return boolean
function AIConditionChecker.check(world, entity, condition)
    local fn = checkers[condition.type]
    if not fn then
        -- 未知条件类型，打印警告，返回 false
        print(string.format("[AIConditionChecker] 未知条件类型: %s", tostring(condition.type)))
        return false
    end
    return fn(world, entity, condition)
end

--- 检查所有条件（AND 逻辑）
---@param world table BattleWorld
---@param entity table Entity
---@param conditions table[] 条件数组
---@return boolean
function AIConditionChecker.checkAll(world, entity, conditions)
    if not conditions or #conditions == 0 then
        return true  -- 无条件 = 恒真
    end
    for _, cond in ipairs(conditions) do
        if not AIConditionChecker.check(world, entity, cond) then
            return false
        end
    end
    return true
end

--- 暴露 gridDistance 供其他 AI 模块使用
AIConditionChecker.gridDistance = gridDistance

return AIConditionChecker
