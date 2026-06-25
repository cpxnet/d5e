---============================================================
--- Pathfinding - 寻路算法层（纯算法，无引擎依赖）
--- Dijkstra 寻路，支持地形代价和 8 方向移动
--- 输入：GridData 实例；输出：可达格子 / 最短路径
---============================================================

local Pathfinding = {}

local SQRT2 = 1.414

--------------------------------------------------------------
--- 获取从起点可达的所有格子（Dijkstra, 地形代价感知）
--- 斜向移动代价 √2 × terrainCost
---@param gridData table GridData 实例
---@param sx number 起始 X
---@param sz number 起始 Z
---@param maxDist number 最大移动距离
---@return table reachable { {gx=, gz=, cost=}, ... }
--------------------------------------------------------------
function Pathfinding.getReachableTiles(gridData, sx, sz, maxDist)
    local dist = {}
    local queue = {}
    local startKey = sx .. "," .. sz
    dist[startKey] = 0
    table.insert(queue, { sx, sz, 0 })

    local result = {}

    while #queue > 0 do
        -- 取最小代价节点（简单优先队列）
        local minIdx = 1
        for i = 2, #queue do
            if queue[i][3] < queue[minIdx][3] then minIdx = i end
        end
        local cur = table.remove(queue, minIdx)
        local cx, cz, cost = cur[1], cur[2], cur[3]
        local curKey = cx .. "," .. cz

        if cost > (dist[curKey] or 999) then goto continue end

        if cost > 0 then
            table.insert(result, { gx = cx, gz = cz, cost = cost })
        end

        -- 8 方向扩展
        for dx = -1, 1 do
            for dz = -1, 1 do
                if dx ~= 0 or dz ~= 0 then
                    local nx, nz = cx + dx, cz + dz
                    if gridData:isPassable(nx, nz) then
                        local terrainCost = gridData:getMoveCost(nx, nz)
                        local stepBase = (dx ~= 0 and dz ~= 0) and SQRT2 or 1.0
                        local stepCost = stepBase * terrainCost
                        local newCost = cost + stepCost
                        local nKey = nx .. "," .. nz
                        if newCost <= maxDist and newCost < (dist[nKey] or 999) then
                            dist[nKey] = newCost
                            table.insert(queue, { nx, nz, newCost })
                        end
                    end
                end
            end
        end

        ::continue::
    end

    return result
end

--------------------------------------------------------------
--- Dijkstra 寻找最短路径（地形代价感知）
--- 终点允许有占位者（用于接近敌人）
---@param gridData table GridData 实例
---@param sx number 起始 X
---@param sz number 起始 Z
---@param tx number 终点 X
---@param tz number 终点 Z
---@return table|nil path { {gx=, gz=}, ... } 不含起点，含终点；不可达返回 nil
--------------------------------------------------------------
function Pathfinding.findPath(gridData, sx, sz, tx, tz)
    if sx == tx and sz == tz then return {} end

    local dist = {}
    local parent = {}
    local queue = {}

    local startKey = sx .. "," .. sz
    dist[startKey] = 0
    table.insert(queue, { sx, sz, 0 })

    while #queue > 0 do
        local minIdx = 1
        for i = 2, #queue do
            if queue[i][3] < queue[minIdx][3] then minIdx = i end
        end
        local cur = table.remove(queue, minIdx)
        local cx, cz, cost = cur[1], cur[2], cur[3]
        local curKey = cx .. "," .. cz

        if cost > (dist[curKey] or 999) then goto continue end

        -- 到达目标
        if cx == tx and cz == tz then
            local path = {}
            local k = curKey
            while parent[k] do
                local pk = parent[k]
                if pk[1] == sx and pk[2] == sz then break end
                table.insert(path, 1, { gx = pk[1], gz = pk[2] })
                k = pk[1] .. "," .. pk[2]
            end
            table.insert(path, { gx = tx, gz = tz })
            return path
        end

        for dx = -1, 1 do
            for dz = -1, 1 do
                if dx ~= 0 or dz ~= 0 then
                    local nx, nz = cx + dx, cz + dz
                    local nKey = nx .. "," .. nz
                    -- 终点允许有占位者（用于接近敌人）
                    local passable = gridData:isPassable(nx, nz) or (nx == tx and nz == tz)
                    if passable then
                        local terrainCost = gridData:getMoveCost(nx, nz)
                        if terrainCost >= math.huge then goto nextDir end
                        local stepBase = (dx ~= 0 and dz ~= 0) and SQRT2 or 1.0
                        local stepCost = stepBase * terrainCost
                        local newCost = cost + stepCost
                        if newCost < (dist[nKey] or 999) then
                            dist[nKey] = newCost
                            parent[nKey] = { cx, cz }
                            table.insert(queue, { nx, nz, newCost })
                        end
                    end
                    ::nextDir::
                end
            end
        end

        ::continue::
    end

    return nil  -- 不可达
end

return Pathfinding
