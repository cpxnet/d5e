---============================================================
--- GridData - 网格数据模型（纯数据层，无引擎依赖）
--- 管理地形、占位、移动代价、掩护等网格数据
--- 可独立于 3D 渲染层进行逻辑测试
---============================================================

local GridData = {}

-- 地形类型常量
GridData.TERRAIN = {
    VOID      = "void",
    DRY       = "dry",
    GRASS     = "grass",
    SHALLOW   = "shallow",
    DEEP      = "deep",
    BUSH      = "bush",
    BOULDER   = "boulder",
    PILLAR    = "pillar",
    ALTAR     = "altar",
    DIRT      = "dirt",
}

-- 地形移动代价
GridData.MOVE_COST = {
    void    = math.huge,
    dry     = 1.0,
    grass   = 1.0,
    shallow = 2.0,
    deep    = 3.0,
    bush    = 1.5,
    boulder = math.huge,
    pillar  = math.huge,
    altar   = 1.0,
    dirt    = 1.0,
}

-- 地形掩护加值
GridData.COVER_BONUS = {
    void    = 0,
    dry     = 0,
    grass   = 0,
    shallow = 0,
    deep    = 0,
    bush    = 2,
    boulder = 5,
    pillar  = 2,
    altar   = 0,
    dirt    = 0,
}

-- 默认阻挡路径
GridData.DEFAULT_BLOCKS_PATH = {
    bush    = true,
    boulder = true,
    pillar  = true,
    altar   = true,
}

-- 斜向移动代价因子
GridData.SQRT2 = 1.414

-- 地形主题 → 基础地形映射
local THEME_BASE_TERRAIN = {
    swamp   = GridData.TERRAIN.GRASS,
    forest  = GridData.TERRAIN.GRASS,
    dry     = GridData.TERRAIN.DRY,
    cave    = GridData.TERRAIN.DRY,
    dungeon = GridData.TERRAIN.DIRT,
}

-- 编辑器地形值映射
local EDITOR_TERRAIN_MAP = {
    normal    = nil,
    difficult = GridData.TERRAIN.SHALLOW,
    blocked   = GridData.TERRAIN.VOID,
    void      = GridData.TERRAIN.VOID,
    dry       = GridData.TERRAIN.DRY,
    grass     = GridData.TERRAIN.GRASS,
    shallow   = GridData.TERRAIN.SHALLOW,
    deep      = GridData.TERRAIN.DEEP,
    bush      = GridData.TERRAIN.BUSH,
    boulder   = GridData.TERRAIN.BOULDER,
    pillar    = GridData.TERRAIN.PILLAR,
    altar     = GridData.TERRAIN.ALTAR,
    dirt      = GridData.TERRAIN.DIRT,
}

-- specialTile type 映射
local SPECIAL_TILE_MAP = {
    bush    = GridData.TERRAIN.BUSH,
    boulder = GridData.TERRAIN.BOULDER,
    altar   = GridData.TERRAIN.ALTAR,
    pillar  = GridData.TERRAIN.PILLAR,
}

--------------------------------------------------------------
--- 创建网格数据实例
---@param cols number 列数
---@param rows number 行数
---@return table GridData 实例
--------------------------------------------------------------
function GridData.new(cols, rows)
    local grid = {
        cols = cols or 10,
        rows = rows or 14,
        cells = {},         -- [x][z] = { terrain, occupant, blocksPath, coverBonus }
        altarTiles = {},    -- 祭坛格子列表
        pillarTiles = {},   -- 石柱位置列表
    }

    -- 初始化空网格
    for x = 1, grid.cols do
        grid.cells[x] = {}
        for z = 1, grid.rows do
            grid.cells[x][z] = {
                terrain = GridData.TERRAIN.DRY,
                occupant = nil,
                blocksPath = false,
                coverBonus = 0,
            }
        end
    end

    --------------------------------------------------------------
    --- 从地图数据初始化地形
    ---@param mapData table 地图数据（来自 maps.lua 或编辑器）
    --------------------------------------------------------------
    function grid:initFromMapData(mapData)
        if not mapData then return end

        -- 更新网格尺寸
        self.cols = mapData.cols or self.cols
        self.rows = mapData.rows or self.rows

        -- 1. 根据主题确定基础地形
        local baseTerrain = GridData.TERRAIN.DRY
        if mapData.environment and mapData.environment.terrain then
            baseTerrain = THEME_BASE_TERRAIN[mapData.environment.terrain] or GridData.TERRAIN.DRY
        end

        -- 重新初始化
        self.cells = {}
        self.altarTiles = {}
        self.pillarTiles = {}
        for x = 1, self.cols do
            self.cells[x] = {}
            for z = 1, self.rows do
                self.cells[x][z] = {
                    terrain = baseTerrain,
                    occupant = nil,
                    blocksPath = false,
                    coverBonus = 0,
                }
            end
        end

        -- 2. 叠加 per-cell 地形覆盖
        if mapData.terrain then
            for key, cellTerrain in pairs(mapData.terrain) do
                local sx, sy = key:match("(%d+),(%d+)")
                local x = tonumber(sx)
                local y = tonumber(sy)
                if x and y then
                    local gx = x + 1  -- 编辑器 0-based → Grid 1-based
                    local gz = y + 1
                    if gx >= 1 and gx <= self.cols and gz >= 1 and gz <= self.rows then
                        local mapped = EDITOR_TERRAIN_MAP[cellTerrain]
                        if mapped then
                            self.cells[gx][gz].terrain = mapped
                        end
                    end
                end
            end
        end

        -- 3. 叠加 specialTiles
        if mapData.environment and mapData.environment.specialTiles then
            for _, tile in ipairs(mapData.environment.specialTiles) do
                local gx = tile.x + 1
                local gz = tile.y + 1
                if gx >= 1 and gx <= self.cols and gz >= 1 and gz <= self.rows then
                    local mapped = SPECIAL_TILE_MAP[tile.type]
                    if mapped then
                        self.cells[gx][gz].terrain = mapped
                        if tile.blocksPath ~= nil then
                            self.cells[gx][gz].blocksPath = tile.blocksPath
                        else
                            self.cells[gx][gz].blocksPath = GridData.DEFAULT_BLOCKS_PATH[tile.type] or false
                        end
                    end
                    -- 记录特殊位置
                    if tile.type == "altar" then
                        table.insert(self.altarTiles, { x = gx, z = gz })
                    elseif tile.type == "pillar" then
                        table.insert(self.pillarTiles, { x = gx, z = gz })
                    end
                end
            end
        end

        -- 4. 计算掩护加值
        for x = 1, self.cols do
            for z = 1, self.rows do
                self.cells[x][z].coverBonus = GridData.COVER_BONUS[self.cells[x][z].terrain] or 0
            end
        end
    end

    --------------------------------------------------------------
    --- 坐标有效性检查
    --------------------------------------------------------------
    function grid:isValid(x, z)
        return x >= 1 and x <= self.cols and z >= 1 and z <= self.rows
    end

    --------------------------------------------------------------
    --- 格子是否可通行（地形可走且无占位者）
    --------------------------------------------------------------
    function grid:isPassable(x, z)
        if not self:isValid(x, z) then return false end
        local cell = self.cells[x][z]
        if cell.blocksPath then return false end
        local cost = GridData.MOVE_COST[cell.terrain] or 1.0
        return cost < math.huge and cell.occupant == nil
    end

    --------------------------------------------------------------
    --- 格子地形是否可行走（不考虑占位者）
    --------------------------------------------------------------
    function grid:isWalkable(x, z)
        if not self:isValid(x, z) then return false end
        local cell = self.cells[x][z]
        if cell.blocksPath then return false end
        local cost = GridData.MOVE_COST[cell.terrain] or 1.0
        return cost < math.huge
    end

    --------------------------------------------------------------
    --- 获取移动代价
    --------------------------------------------------------------
    function grid:getMoveCost(x, z)
        if not self:isValid(x, z) then return math.huge end
        local cell = self.cells[x][z]
        if cell.blocksPath then return math.huge end
        return GridData.MOVE_COST[cell.terrain] or 1.0
    end

    --------------------------------------------------------------
    --- 获取地形类型
    --------------------------------------------------------------
    function grid:getTerrain(x, z)
        if not self:isValid(x, z) then return nil end
        return self.cells[x][z].terrain
    end

    --------------------------------------------------------------
    --- 获取掩护加值（考虑攻击者方向上的相邻掩体）
    --------------------------------------------------------------
    function grid:getCoverBonus(x, z, attackerX, attackerZ)
        local bestCover = 0
        for dx = -1, 1 do
            for dz = -1, 1 do
                if dx ~= 0 or dz ~= 0 then
                    local nx, nz = x + dx, z + dz
                    if self:isValid(nx, nz) then
                        local bonus = GridData.COVER_BONUS[self.cells[nx][nz].terrain] or 0
                        if bonus > 0 then
                            local toAttDist = GridData.distance(nx, nz, attackerX, attackerZ)
                            local defToAttDist = GridData.distance(x, z, attackerX, attackerZ)
                            if toAttDist < defToAttDist then
                                bestCover = math.max(bestCover, bonus)
                            end
                        end
                    end
                end
            end
        end
        return bestCover
    end

    --------------------------------------------------------------
    --- 放置单位
    ---@param entity table 实体（需有 gridX, gridY 或由外部设置位置）
    ---@param x number 网格 X
    ---@param z number 网格 Z
    --------------------------------------------------------------
    function grid:placeUnit(entity, x, z)
        -- 移除旧位置
        local pos = entity.position and entity:position() or nil
        if pos and pos.gridX > 0 and pos.gridY > 0 then
            if self:isValid(pos.gridX, pos.gridY) then
                self.cells[pos.gridX][pos.gridY].occupant = nil
            end
        end
        -- 设置新占位
        if self:isValid(x, z) then
            self.cells[x][z].occupant = entity
        end
    end

    --------------------------------------------------------------
    --- 移除指定格子上的单位
    --------------------------------------------------------------
    function grid:removeUnit(x, z)
        if self:isValid(x, z) then
            self.cells[x][z].occupant = nil
        end
    end

    --------------------------------------------------------------
    --- 获取格子上的单位
    --------------------------------------------------------------
    function grid:getUnitAt(x, z)
        if not self:isValid(x, z) then return nil end
        return self.cells[x][z].occupant
    end

    --------------------------------------------------------------
    --- 检查格子是否为祭坛
    --------------------------------------------------------------
    function grid:isOnAltar(x, z)
        return self:getTerrain(x, z) == GridData.TERRAIN.ALTAR
    end

    --------------------------------------------------------------
    --- 获取指定格子列表上的所有占位实体
    ---@param tiles table { {x=, z=}, ... }
    ---@param teamFilter string|nil 可选队伍过滤
    ---@return table Entity[]
    --------------------------------------------------------------
    function grid:getEntitiesOnTiles(tiles, teamFilter)
        local result = {}
        for _, t in ipairs(tiles) do
            local tx, tz = t.x, t.z or t.y
            if self:isValid(tx, tz) then
                local occ = self.cells[tx][tz].occupant
                if occ then
                    if not teamFilter or (occ.team == teamFilter) then
                        table.insert(result, occ)
                    end
                end
            end
        end
        return result
    end

    --------------------------------------------------------------
    --- 获取半径内的实体
    ---@param cx number 中心 X
    ---@param cz number 中心 Z
    ---@param radius number 范围（格）
    ---@param teamFilter string|nil 可选队伍过滤
    ---@return table Entity[]
    --------------------------------------------------------------
    function grid:getEntitiesInRadius(cx, cz, radius, teamFilter)
        local result = {}
        for x = 1, self.cols do
            for z = 1, self.rows do
                if GridData.inRange(cx, cz, x, z, radius) then
                    local occ = self.cells[x][z].occupant
                    if occ then
                        if not teamFilter or (occ.team == teamFilter) then
                            table.insert(result, occ)
                        end
                    end
                end
            end
        end
        return result
    end

    return grid
end

--------------------------------------------------------------
--- 静态工具函数
--------------------------------------------------------------

--- 欧几里得距离
function GridData.distance(x1, z1, x2, z2)
    local dx = x1 - x2
    local dz = z1 - z2
    return math.sqrt(dx * dx + dz * dz)
end

--- D&D 网格范围判断（含 0.5 格容差）
function GridData.inRange(x1, z1, x2, z2, range)
    return GridData.distance(x1, z1, x2, z2) <= range + 0.5
end

return GridData
