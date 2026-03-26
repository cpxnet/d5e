---============================================================
--- SpawnAdapter.lua — 出生点分配器（第三层）
--- 将角色列表分配到地图的出生点位置
---
--- 核心职责：
---   1. 按优先级将角色分配到 map 的 SpawnPoints
---   2. 角色数 > 出生点数时，BFS 搜索相邻空格溢出放置
---   3. 返回带 startX/startY 的角色 ID + 位置列表
---
--- 使用方式：
---   local SpawnAdapter = require("battle.SpawnAdapter")
---   local result = SpawnAdapter.assign(encounter, map)
---   -- result.playerPlacements = { {charId="xxx", x=3, y=2}, ... }
---   -- result.enemyPlacements  = { {charId="xxx", x=4, y=12}, ... }
---============================================================

local SpawnAdapter = {}

--- BFS 搜索从已有出生点出发的最近空闲格子
---@param occupied table<string, boolean> "x,y" => true 已占用格集合
---@param spawns table[] 已有出生点列表
---@param cols number 地图列数
---@param rows number 地图行数
---@return number|nil, number|nil 找到的空格坐标
local function bfsFindNearestFree(occupied, spawns, cols, rows)
    -- BFS 队列
    local queue = {}
    local visited = {}

    -- 从所有已用出生点开始 BFS
    for _, sp in ipairs(spawns) do
        local key = sp.x .. "," .. sp.y
        table.insert(queue, { x = sp.x, y = sp.y })
        visited[key] = true
    end

    local dirs = {
        { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 },
        { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 },
    }

    local head = 1
    while head <= #queue do
        local cur = queue[head]
        head = head + 1

        for _, d in ipairs(dirs) do
            local nx, ny = cur.x + d[1], cur.y + d[2]
            local nk = nx .. "," .. ny

            if nx >= 0 and nx < cols and ny >= 0 and ny < rows and not visited[nk] then
                visited[nk] = true

                if not occupied[nk] then
                    return nx, ny
                end

                table.insert(queue, { x = nx, y = ny })
            end
        end
    end

    return nil, nil
end

--- 将角色列表分配到出生点
---@param charIds string[] 角色 ID 列表
---@param spawns table[] 出生点列表 { {x, y}, ... }
---@param occupied table<string, boolean> 已占用格集合（会被修改）
---@param cols number 地图列数
---@param rows number 地图行数
---@return table[] placements { {charId, x, y}, ... }
local function assignToSpawns(charIds, spawns, occupied, cols, rows)
    local placements = {}

    for i, charId in ipairs(charIds) do
        local x, y

        if i <= #spawns then
            -- 优先使用预定义出生点
            local sp = spawns[i]
            local key = sp.x .. "," .. sp.y

            if not occupied[key] then
                x, y = sp.x, sp.y
            else
                -- 出生点被占了，BFS 找最近空格
                x, y = bfsFindNearestFree(occupied, spawns, cols, rows)
            end
        else
            -- 角色数超出出生点数，BFS 溢出
            x, y = bfsFindNearestFree(occupied, spawns, cols, rows)
        end

        if x and y then
            local key = x .. "," .. y
            occupied[key] = true
            table.insert(placements, { charId = charId, x = x, y = y })
        else
            -- 实在找不到空格（地图太小），警告并放在 (0,0)
            print(string.format("[SpawnAdapter] 警告: 无法为 '%s' 找到出生点, 放置在 (0,0)", charId))
            table.insert(placements, { charId = charId, x = 0, y = 0 })
        end
    end

    return placements
end

--- 分配遭遇战中所有角色到地图出生点
---@param encounter table encounters.lua 中的遭遇战数据
---@param map table maps.lua 中的地图数据
---@return table result { playerPlacements, enemyPlacements }
function SpawnAdapter.assign(encounter, map)
    local occupied = {}
    local cols = map.cols or 10
    local rows = map.rows or 14

    -- 先分配玩家（通常人数少，优先选位）
    local playerPlacements = assignToSpawns(
        encounter.playerParty,
        map.playerSpawns,
        occupied,
        cols, rows
    )

    -- 再分配敌人
    local enemyPlacements = assignToSpawns(
        encounter.enemyParty,
        map.enemySpawns,
        occupied,
        cols, rows
    )

    return {
        playerPlacements = playerPlacements,
        enemyPlacements = enemyPlacements,
    }
end

return SpawnAdapter
