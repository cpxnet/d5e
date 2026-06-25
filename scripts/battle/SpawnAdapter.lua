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

--- 将波次数据展开为角色 ID 列表
--- 每个 monster {id, count} 展开为 count 个 charId
---@param wave table 单个波次 { spawnPoint, spawnRound, monsters }
---@return string[] charIds 展开后的角色 ID 列表
local function expandWaveMonsters(wave)
    local ids = {}
    if not wave.monsters then return ids end
    for _, m in ipairs(wave.monsters) do
        for _ = 1, (m.count or 1) do
            table.insert(ids, m.id)
        end
    end
    return ids
end

--- 分配波次系统遭遇战中所有角色到地图出生点
--- 支持 v2 enemyWaves 格式；若检测到 v1 格式自动回退到 assign()
---
---@param encounter table encounters.lua 中的遭遇战数据
---@param map table maps.lua 中的地图数据
---@param playerCharIds string[] 实际参战的玩家角色 ID 列表
---@return table result
---   result.playerPlacements = { {charId, x, y}, ... }
---   result.initialEnemyPlacements = { {charId, x, y}, ... }  -- round 0 的敌人
---   result.pendingWaves = { {spawnRound, placements={{charId,x,y},...}}, ... }  -- 延迟波次
function SpawnAdapter.assignWaves(encounter, map, playerCharIds)
    -- v1 回退：仍优先使用外部传入的 playerCharIds
    if not encounter.enemyWaves then
        local occupied = {}
        local cols = map.cols or 10
        local rows = map.rows or 14

        -- 玩家：优先使用参数传入的 playerCharIds，否则回退到 encounter.playerParty
        local pIds = playerCharIds and #playerCharIds > 0
            and playerCharIds or (encounter.playerParty or {})
        local playerPlacements = assignToSpawns(pIds, map.playerSpawns, occupied, cols, rows)

        -- 敌人：沿用 encounter.enemyParty
        local enemyPlacements = assignToSpawns(
            encounter.enemyParty or {},
            map.enemySpawns, occupied, cols, rows
        )

        return {
            playerPlacements = playerPlacements,
            initialEnemyPlacements = enemyPlacements,
            pendingWaves = {},
        }
    end

    local occupied = {}
    local cols = map.cols or 10
    local rows = map.rows or 14

    -- 1) 分配玩家
    local playerPlacements = assignToSpawns(
        playerCharIds,
        map.playerSpawns,
        occupied,
        cols, rows
    )

    -- 2) 分拣波次：round 0 = 初始，>0 = 延迟
    local initialEnemyPlacements = {}
    local pendingWaves = {}

    for _, wave in ipairs(encounter.enemyWaves) do
        local charIds = expandWaveMonsters(wave)
        if #charIds == 0 then goto continue end

        -- 确定该波次使用的出生点：仅使用 spawnPoint 指定的那个点
        -- 多余怪物通过 BFS 在该点附近寻找空格，不会散布到其他出生点
        local spIdx = wave.spawnPoint or 1
        local spawns = {}
        if map.enemySpawns and map.enemySpawns[spIdx] then
            table.insert(spawns, map.enemySpawns[spIdx])
        elseif map.enemySpawns and #map.enemySpawns > 0 then
            -- spawnPoint 越界时回退到第一个出生点
            table.insert(spawns, map.enemySpawns[1])
        end

        local round = wave.spawnRound or 0

        if round == 0 then
            -- 立即放置
            local placements = assignToSpawns(charIds, spawns, occupied, cols, rows)
            for _, p in ipairs(placements) do
                table.insert(initialEnemyPlacements, p)
            end
        else
            -- 延迟波次：预计算出生点但不标记 occupied（战斗时再标记）
            local wavePlacements = assignToSpawns(charIds, spawns, {}, cols, rows)
            table.insert(pendingWaves, {
                spawnRound = round,
                placements = wavePlacements,
            })
        end

        ::continue::
    end

    -- 延迟波次按回合排序
    table.sort(pendingWaves, function(a, b) return a.spawnRound < b.spawnRound end)

    return {
        playerPlacements = playerPlacements,
        initialEnemyPlacements = initialEnemyPlacements,
        pendingWaves = pendingWaves,
    }
end

return SpawnAdapter
