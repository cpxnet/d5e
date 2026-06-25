---============================================================
--- MoveStep - 移动规则步骤
--- 路径计算 + 距离检查 + 位置更新
--- 内置借机攻击检测：沿路径逐步检测是否离开敌方威胁范围，
--- 若触发则在威胁范围内最后一格停下，结算借机攻击后再继续。
---============================================================

local BattleBase = require("battle.BattleBase")
local MoveContext = require("battle.rule.contexts.MoveContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest
local Grid = require("BattleGrid")

--- 同步Grid格子占位：从fromX/fromY移除，在toX/toY放置mover
local function syncGridOccupant(mover, fromX, fromY, toX, toY)
    if Grid.cells[fromX] and Grid.cells[fromX][fromY] then
        Grid.cells[fromX][fromY].occupant = nil
    end
    if Grid.cells[toX] and Grid.cells[toX][toY] then
        Grid.cells[toX][toY].occupant = mover
    end
end

local MoveStep = {}

--------------------------------------------------------------
--- AoO 辅助函数
--------------------------------------------------------------

local function gridDist(x1, y1, x2, y2)
    local dx = x1 - x2
    local dy = y1 - y2
    return math.sqrt(dx * dx + dy * dy)
end

local function getReach(entity)
    local char = entity:character()
    if char and char.weaponId then
        local weapons = require("battle.data.weapons")
        local weapon = weapons[char.weaponId]
        if weapon and weapon.reach then
            return weapon.reach
        end
    end
    return 1
end

local function getMeleeWeapon(entity)
    local char = entity:character()
    if not char then return nil end
    if char.weaponId then
        local weapons = require("battle.data.weapons")
        local weapon = weapons[char.weaponId]
        if weapon and weapon.range == "melee" then
            return weapon
        end
    end
    if char.damageDice then
        return { name = "徒手攻击", range = "melee", damage = char.damageDice }
    end
    return nil
end

local function isIncapacitated(entity)
    local conditions = entity:conditions()
    if not conditions then return false end
    local incapTypes = { "Incapacitated", "Stunned", "Paralyzed", "Unconscious", "Petrified" }
    for _, condType in ipairs(incapTypes) do
        if conditions:findByType(condType) then return true end
    end
    return false
end

local function hasDisengage(mover)
    local conditions = mover:conditions()
    if not conditions then return false end
    return conditions:findByType("Disengage") ~= nil
end

--- 沿路径检测第一个 AoO 触发点
--- @return integer|nil triggerIndex 路径节点索引，该步从"在范围内"变为"出范围"
--- @return table[]|nil aooList { {entity, weapon, x, y, reach}, ... }
local function findFirstAoOAlongPath(mover, startX, startY, path, world)
    if hasDisengage(mover) then return nil end

    local potentialAttackers = {}
    for _, entity in ipairs(world:getAliveEntities()) do
        if entity.instanceId ~= mover.instanceId
            and entity.team ~= mover.team
            and not isIncapacitated(entity) then
            local res = entity:battleRes()
            if res and res.reactionLeft > 0 then
                local meleeWeapon = getMeleeWeapon(entity)
                if meleeWeapon then
                    local ePos = entity:position()
                    if ePos then
                        table.insert(potentialAttackers, {
                            entity = entity,
                            weapon = meleeWeapon,
                            x = ePos.gridX,
                            y = ePos.gridY,
                            reach = getReach(entity),
                        })
                    end
                end
            end
        end
    end

    if #potentialAttackers == 0 then return nil end

    local prevX, prevY = startX, startY
    for i, node in ipairs(path) do
        local curX, curY = node.gx, node.gz
        local triggeredHere = {}

        for _, atk in ipairs(potentialAttackers) do
            local threshold = atk.reach + 0.5
            local distBefore = gridDist(atk.x, atk.y, prevX, prevY)
            local distAfter = gridDist(atk.x, atk.y, curX, curY)

            if distBefore <= threshold and distAfter > threshold then
                table.insert(triggeredHere, atk)
            end
        end

        if #triggeredHere > 0 then
            return i, triggeredHere
        end

        prevX, prevY = curX, curY
    end

    return nil
end

--- 计算子路径移动代价
local function calcSegmentCost(startX, startY, pathNodes, fromIdx, toIdx, speedMultiplier)
    local cost = 0
    local prevX, prevY = startX, startY
    for i = fromIdx, toIdx do
        local node = pathNodes[i]
        local terrainCost = Grid.GetMoveCost(node.gx, node.gz)
        local dx = math.abs(node.gx - prevX)
        local dz = math.abs(node.gz - prevY)
        local stepBase = (dx ~= 0 and dz ~= 0) and Grid.SQRT2 or 1.0
        cost = cost + stepBase * terrainCost
        prevX, prevY = node.gx, node.gz
    end
    return cost / speedMultiplier
end

--------------------------------------------------------------
--- MoveStep 构造
--------------------------------------------------------------

---@param mover table Entity
---@param toX number 目标网格 X
---@param toY number 目标网格 Y
---@param opts table|nil { skipAoOCheck = bool }
---@return table
function MoveStep.new(mover, toX, toY, opts)
    opts = opts or {}
    local step = {
        _type = "MoveStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 死亡检查：AoO 可能已杀死移动者
        if not mover.isAlive then
            logger:info(string.format("%s 已倒下，无法继续移动", mover.name))
            return
        end

        local pos = mover:position()
        if not pos then
            logger:warn(mover.name .. " 没有 PositionComp")
            return
        end

        if pos.gridX == toX and pos.gridY == toY then
            return
        end

        local ctx = MoveContext.new(mover, pos.gridX, pos.gridY, toX, toY)
        ConditionUtils.applyConditionModifiers(mover, CI.MOVE, ctx)

        if ctx.isCancelled then
            logger:info(string.format("%s 移动被阻止!", mover.name))
            engine:flushScheduled(ctx)
            return
        end

        -- 路径计算（传入阵营：同阵营可穿越，异阵营阻挡，死亡单位已从格中移除）
        local path = Grid.FindPath(pos.gridX, pos.gridY, toX, toY, mover.team)
        -- path == nil 表示寻路失败（目标格被占或不可达），直接拒绝移动
        if path == nil then
            logger:warn(string.format(
                "%s 无法到达目标格(%d,%d)（格子被占用或不可达），移动取消",
                mover.name, toX, toY
            ))
            engine:flushScheduled(ctx)
            return
        end

        local distance
        if #path > 0 then
            distance = calcSegmentCost(pos.gridX, pos.gridY, path, 1, #path, ctx.speedMultiplier)
        else
            -- 空路径（起终点相同，上面已拦截，保底处理）
            return
        end

        local res = mover:battleRes()
        if not res then
            logger:warn(mover.name .. " 没有 BattleResComp")
            return
        end

        if distance > res.moveDistanceLeft then
            logger:warn(string.format(
                "%s 移动距离不足: 需要%.1f格, 剩余%.1f格",
                mover.name, distance, res.moveDistanceLeft
            ))
            engine:flushScheduled(ctx)
            return
        end

        -- ============================================================
        -- AoO 检测
        -- ============================================================
        if path and #path > 0 and not opts.skipAoOCheck then
            local triggerIdx, aooList = findFirstAoOAlongPath(
                mover, pos.gridX, pos.gridY, path, world
            )

            if triggerIdx then
                -- -------------------------------------------------------
                -- 停留位置 = 威胁范围内的最后一格
                --   triggerIdx 是"踏出范围"的那一步
                --   triggerIdx-1 是"还在范围内"的最后一格（0 表示起点）
                -- -------------------------------------------------------
                local stopIdx = triggerIdx - 1  -- 0 = 不需要移动，留在原地

                if stopIdx >= 1 then
                    -- 有第一段移动：走到 path[stopIdx]
                    local stopNode = path[stopIdx]
                    local stopX, stopY = stopNode.gx, stopNode.gz

                    local seg1Cost = calcSegmentCost(
                        pos.gridX, pos.gridY, path, 1, stopIdx, ctx.speedMultiplier
                    )
                    local seg1Path = {}
                    for i = 1, stopIdx do
                        table.insert(seg1Path, path[i])
                    end

                    local fromX, fromY = pos.gridX, pos.gridY
                    pos.gridX = stopX
                    pos.gridY = stopY
                    res.moveDistanceLeft = res.moveDistanceLeft - seg1Cost
                    -- 同步Grid格子占位
                    syncGridOccupant(mover, fromX, fromY, stopX, stopY)

                    logger:info(string.format(
                        "%s 移动 (%d,%d) → (%d,%d) 消耗%.1f格 (剩余%.1f格) [AoO前停留]",
                        mover.name, fromX, fromY, stopX, stopY,
                        seg1Cost, res.moveDistanceLeft
                    ))
                    world:log(string.format("%s 移动到 (%d,%d) 停下 [即将离开威胁范围]",
                        mover.name, stopX, stopY))

                    world.eventBus:publish({
                        _type = "MoveEvent",
                        instanceId = BattleBase.nextId(),
                        mover = mover,
                        fromX = fromX,
                        fromY = fromY,
                        toX = stopX,
                        toY = stopY,
                        path = seg1Path,
                        distance = seg1Cost,
                        needsPresentation = true,
                        aoOHandled = true,
                    })
                end
                -- stopIdx == 0: 起点就在威胁范围边缘，不需要额外移动

                -- -------------------------------------------------------
                -- 入队借机攻击步骤
                -- -------------------------------------------------------
                local AttackStep = require("battle.rule.steps.AttackStep")
                local ResourceConsumeStep = require("battle.rule.steps.ResourceConsumeStep")

                for _, atk in ipairs(aooList) do
                    logger:info(string.format(
                        "⚔ 借机攻击: %s 对即将离开威胁范围的 %s 发起借机攻击",
                        atk.entity.name, mover.name
                    ))
                    world:log(string.format("借机攻击! %s 对 %s 发起攻击",
                        atk.entity.name, mover.name))

                    world.eventBus:publish({
                        _type = "OpportunityAttackEvent",
                        instanceId = BattleBase.nextId(),
                        attacker = atk.entity,
                        target = mover,
                        needsPresentation = true,
                    })

                    engine:enqueue(
                        ResourceConsumeStep.new(atk.entity, "reaction", 1),
                        step.instanceId
                    )
                    engine:enqueue(
                        AttackStep.new(atk.entity, mover, atk.weapon),
                        step.instanceId
                    )
                end

                -- -------------------------------------------------------
                -- 屏障步骤：延迟一个批次后再入队剩余移动
                -- 确保 AoO 的 DamageStep 先结算（可能击杀移动者）
                -- -------------------------------------------------------
                local barrierStep = {
                    _type = "AoOContinueMoveBarrier",
                    instanceId = BattleBase.nextId(),
                }
                function barrierStep:execute(eng, w, log)
                    if not mover.isAlive then
                        log:info(string.format(
                            "%s 借机攻击后倒下，无法继续移动", mover.name))
                        w:log(string.format(
                            "%s 被借机攻击击倒，无法继续移动", mover.name))
                        return
                    end
                    -- 入队剩余移动（从当前位置到最终目的地）
                    -- skipAoOCheck = false: 剩余路径上可能还有其他敌人的 AoO
                    -- 但已消耗反应的敌人不会再触发（reactionLeft == 0）
                    eng:enqueue(
                        MoveStep.new(mover, toX, toY, { skipAoOCheck = false }),
                        self.instanceId
                    )
                end

                engine:enqueue(barrierStep, step.instanceId)

                engine:flushScheduled(ctx)
                return
            end
        end

        -- ============================================================
        -- 无 AoO 触发：执行完整移动
        -- ============================================================
        local fromX, fromY = pos.gridX, pos.gridY
        pos.gridX = toX
        pos.gridY = toY
        res.moveDistanceLeft = res.moveDistanceLeft - distance
        -- 同步Grid格子占位
        syncGridOccupant(mover, fromX, fromY, toX, toY)

        logger:info(string.format(
            "%s 移动 (%d,%d) → (%d,%d) 消耗%.1f格 (剩余%.1f格)",
            mover.name, fromX, fromY, toX, toY,
            distance, res.moveDistanceLeft
        ))
        world:log(string.format("%s 移动 (%d,%d)→(%d,%d) 消耗%.1f格",
            mover.name, fromX, fromY, toX, toY, distance))

        world.eventBus:publish({
            _type = "MoveEvent",
            instanceId = BattleBase.nextId(),
            mover = mover,
            fromX = fromX,
            fromY = fromY,
            toX = toX,
            toY = toY,
            path = path,
            distance = distance,
            needsPresentation = true,
            aoOHandled = true,
        })

        engine:flushScheduled(ctx)
    end

    return step
end

return MoveStep
