---============================================================
--- MoveStep - 移动规则步骤
--- 路径计算 + 距离检查 + 位置更新
---============================================================

local BattleBase = require("battle.BattleBase")
local MoveContext = require("battle.rule.contexts.MoveContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest

local MoveStep = {}

---@param mover table Entity
---@param toX number 目标网格 X
---@param toY number 目标网格 Y
---@return table
function MoveStep.new(mover, toX, toY)
    local step = {
        _type = "MoveStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        local pos = mover:position()
        if not pos then
            logger:warn(mover.name .. " 没有 PositionComp")
            return
        end

        local ctx = MoveContext.new(mover, pos.gridX, pos.gridY, toX, toY)

        -- Condition 修饰
        ConditionUtils.applyConditionModifiers(mover, CI.MOVE, ctx)

        if ctx.isCancelled then
            logger:info(string.format("%s 移动被阻止!", mover.name))
            engine:flushScheduled(ctx)
            return
        end

        -- 简单距离计算（曼哈顿距离）
        local distance = math.abs(toX - pos.gridX) + math.abs(toY - pos.gridY)
        distance = math.ceil(distance / ctx.speedMultiplier)

        local res = mover:battleRes()
        if not res then
            logger:warn(mover.name .. " 没有 BattleResComp")
            return
        end

        if distance <= res.moveDistanceLeft then
            local fromX, fromY = pos.gridX, pos.gridY
            pos.gridX = toX
            pos.gridY = toY
            res.moveDistanceLeft = res.moveDistanceLeft - distance

            logger:info(string.format(
                "%s 移动 (%d,%d) → (%d,%d) 消耗%d格 (剩余%d格)",
                mover.name, fromX, fromY, toX, toY,
                distance, res.moveDistanceLeft
            ))

            world.eventBus:publish({
                _type = "MoveEvent",
                instanceId = BattleBase.nextId(),
                mover = mover,
                fromX = fromX,
                fromY = fromY,
                toX = toX,
                toY = toY,
                distance = distance,
                needsPresentation = true,
            })
        else
            logger:warn(string.format(
                "%s 移动距离不足: 需要%d格, 剩余%d格",
                mover.name, distance, res.moveDistanceLeft
            ))
        end

        engine:flushScheduled(ctx)
    end

    return step
end

return MoveStep
