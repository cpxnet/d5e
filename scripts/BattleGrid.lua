-- ============================================================================
-- BattleGrid.lua — 战场网格系统（数据驱动，支持多地图）
-- 根据 maps.lua 的 mapId 动态生成地形、装饰和环境
-- ============================================================================

local Grid = {}

local maps = require("battle.data.maps")
local AoEShapes = require("battle.AoEShapes")

-- ============================================================================
-- 常量
-- ============================================================================

Grid.COLS = 10       -- X 方向 (列)
Grid.ROWS = 14       -- Z 方向 (行)
Grid.TILE_SIZE = 1.0 -- 每格世界尺寸(米)
Grid.SQRT2 = 1.414   -- 斜向移动因子

-- 地形类型
Grid.TERRAIN = {
    VOID      = "void",       -- 空洞: 无地砖，不可通行，不可放置
    DRY       = "dry",        -- 干燥地面: 移动代价 1.0
    GRASS     = "grass",      -- 草地:     移动代价 1.0
    SHALLOW   = "shallow",    -- 浅沼泽:   移动代价 2.0 (困难地形)
    DEEP      = "deep",       -- 深沼泽:   移动代价 3.0 (极困难)
    BUSH      = "bush",       -- 灌木丛:   移动代价 1.5, 半掩护 +2 AC
    BOULDER   = "boulder",    -- 巨石:     不可通行, 3/4掩护 +5 AC
    PILLAR    = "pillar",     -- 仪式石柱: 不可通行, 半掩护 +2 AC
    ALTAR     = "altar",      -- 诅咒祭坛: 移动代价 1.0, 每3回合 2d6 黑蚀伤害
    DIRT      = "dirt",       -- 泥地(训练场): 移动代价 1.0
}

-- 地形移动代价 (乘以基础代价)
Grid.MOVE_COST = {
    void    = math.huge,  -- 空洞: 不可通行
    dry     = 1.0,
    grass   = 1.0,
    shallow = 2.0,
    deep    = 3.0,
    bush    = 1.5,
    boulder = math.huge,  -- 不可通行
    pillar  = math.huge,  -- 不可通行
    altar   = 1.0,
    dirt    = 1.0,
}

-- 地形 AC 掩护加值
Grid.COVER_BONUS = {
    void    = 0,
    dry     = 0,
    grass   = 0,
    shallow = 0,
    deep    = 0,
    bush    = 2,  -- 半掩护 +2 AC
    boulder = 5,  -- 3/4 掩护 +5 AC
    pillar  = 2,  -- 半掩护 +2 AC
    altar   = 0,
    dirt    = 0,
}

-- 特殊物件默认阻挡路径 (true = 角色不能经过也不能停留)
Grid.DEFAULT_BLOCKS_PATH = {
    bush    = true,
    boulder = true,
    pillar  = true,
    altar   = true,
}

-- 当前地图 ID
Grid.currentMapId = nil

-- ============================================================================
-- 状态
-- ============================================================================

-- 网格数据 [x][z] = { terrain, occupant, coverBonus }
Grid.cells = {}
-- 高亮节点列表
Grid.highlights = {}
-- 地面 tile 节点 [x][z] = node
Grid.tileNodes = {}
-- 装饰节点列表 (石柱/祭坛等)
Grid.decorNodes = {}
-- 场景引用
Grid.scene = nil
-- 祭坛格子列表
Grid.altarTiles = {}
-- 石柱位置列表
Grid.pillarTiles = {}

-- ============================================================================
-- 坐标转换
-- ============================================================================

---网格坐标转世界坐标(返回格子中心)
---@param gx number 网格X (1-COLS)
---@param gz number 网格Z (1-ROWS)
---@return Vector3
function Grid.GridToWorld(gx, gz)
    local wx = (gx - 1) * Grid.TILE_SIZE
    local wz = (gz - 1) * Grid.TILE_SIZE
    return Vector3(wx, 0, wz)
end

---世界坐标转网格坐标
---@param worldPos Vector3
---@return number gx, number gz
function Grid.WorldToGrid(worldPos)
    local gx = math.floor(worldPos.x / Grid.TILE_SIZE + 0.5) + 1
    local gz = math.floor(worldPos.z / Grid.TILE_SIZE + 0.5) + 1
    gx = math.max(1, math.min(Grid.COLS, gx))
    gz = math.max(1, math.min(Grid.ROWS, gz))
    return gx, gz
end

---获取网格中心的世界坐标
---@return number centerX, number centerZ
function Grid.GetWorldCenter()
    local cx = (Grid.COLS - 1) * Grid.TILE_SIZE / 2
    local cz = (Grid.ROWS - 1) * Grid.TILE_SIZE / 2
    return cx, cz
end

---计算两格间的欧几里得距离 (格数)
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@return number
function Grid.Distance(x1, z1, x2, z2)
    local dx = x1 - x2
    local dz = z1 - z2
    return math.sqrt(dx * dx + dz * dz)
end

---检查目标是否在指定范围内 (欧几里得距离 + 半格容差)
---D&D 网格规则: "N 格范围内" 包含对角线邻居 (√2≈1.414 ≤ 1+0.5)
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@param range number 范围(格数)
---@return boolean
function Grid.InRange(x1, z1, x2, z2, range)
    return Grid.Distance(x1, z1, x2, z2) <= range + 0.5
end

-- ============================================================================
-- 地图布局定义（数据驱动）
-- ============================================================================

-- ============================================================================
-- 地形主题 → 基础地形映射
-- ============================================================================
local THEME_BASE_TERRAIN = {
    swamp   = Grid.TERRAIN.GRASS,
    forest  = Grid.TERRAIN.GRASS,
    dry     = Grid.TERRAIN.DRY,
    cave    = Grid.TERRAIN.DRY,
    dungeon = Grid.TERRAIN.DIRT,
}

-- per-cell 地形值 → Grid.TERRAIN 映射
-- 支持编辑器三类（normal/difficult/blocked）和直接地形类型字符串
local EDITOR_TERRAIN_MAP = {
    -- 编辑器简化类型
    normal    = nil,                    -- 使用主题基础地形
    difficult = Grid.TERRAIN.SHALLOW,   -- 困难地形
    blocked   = Grid.TERRAIN.VOID,      -- 空（挖洞，无地砖）
    -- 直接地形类型（数据文件使用）
    void      = Grid.TERRAIN.VOID,
    dry       = Grid.TERRAIN.DRY,
    grass     = Grid.TERRAIN.GRASS,
    shallow   = Grid.TERRAIN.SHALLOW,
    deep      = Grid.TERRAIN.DEEP,
    bush      = Grid.TERRAIN.BUSH,
    boulder   = Grid.TERRAIN.BOULDER,
    pillar    = Grid.TERRAIN.PILLAR,
    altar     = Grid.TERRAIN.ALTAR,
    dirt      = Grid.TERRAIN.DIRT,
}

-- specialTile type → Grid.TERRAIN 映射
local SPECIAL_TILE_MAP = {
    bush    = Grid.TERRAIN.BUSH,
    boulder = Grid.TERRAIN.BOULDER,
    altar   = Grid.TERRAIN.ALTAR,
    pillar  = Grid.TERRAIN.PILLAR,
}

-- ============================================================================
-- 数据驱动地形布局生成（统一入口）
-- ============================================================================

--- 根据 mapData 的地形主题、per-cell 地形、specialTiles 生成布局
---@param mapData table  地图数据（来自 maps.lua 或 MapDataStore）
---@return table layout [x][z] = terrainType
local function BuildDataDrivenLayout(mapData)
    local T = Grid.TERRAIN
    local cols = mapData.cols or Grid.COLS
    local rows = mapData.rows or Grid.ROWS

    -- 1. 根据主题确定基础地形
    local themeTerrain = T.DRY
    if mapData.environment and mapData.environment.terrain then
        themeTerrain = THEME_BASE_TERRAIN[mapData.environment.terrain] or T.DRY
    end

    -- 初始化全部为基础地形
    local layout = {}
    for x = 1, cols do
        layout[x] = {}
        for z = 1, rows do
            layout[x][z] = themeTerrain
        end
    end

    -- 2. 叠加 per-cell 地形覆盖（编辑器的 terrain 字段）
    if mapData.terrain then
        for key, cellTerrain in pairs(mapData.terrain) do
            local sx, sy = key:match("(%d+),(%d+)")
            local x = tonumber(sx)
            local y = tonumber(sy)
            if x and y then
                -- 编辑器坐标从 0 开始，Grid 坐标从 1 开始
                local gx = x + 1
                local gz = y + 1
                if gx >= 1 and gx <= cols and gz >= 1 and gz <= rows then
                    local mapped = EDITOR_TERRAIN_MAP[cellTerrain]
                    if mapped then
                        layout[gx][gz] = mapped
                    end
                    -- "normal" → nil → 保持基础地形，不覆盖
                end
            end
        end
    end

    -- 3. 叠加 specialTiles（障碍物/特殊地块）
    -- 同时构建 blocksPath 覆盖表
    local blocksMap = {}  -- [x][z] = true/false
    if mapData.environment and mapData.environment.specialTiles then
        for _, tile in ipairs(mapData.environment.specialTiles) do
            local gx = tile.x + 1  -- 编辑器坐标 0-based → Grid 1-based
            local gz = tile.y + 1
            if gx >= 1 and gx <= cols and gz >= 1 and gz <= rows then
                local mapped = SPECIAL_TILE_MAP[tile.type]
                if mapped then
                    layout[gx][gz] = mapped
                end
                -- blocksPath: 优先读 tile 数据, 否则用默认值
                if tile.blocksPath ~= nil then
                    if not blocksMap[gx] then blocksMap[gx] = {} end
                    blocksMap[gx][gz] = tile.blocksPath
                end
            end
        end
    end

    return layout, blocksMap
end

--- 根据 mapData 生成地形布局（完全数据驱动，唯一入口）
---@param mapId string
---@param mapData table|nil  地图数据
---@return table layout [x][z] = terrainType
local function BuildTerrainLayout(mapId, mapData)
    if mapData then
        print(string.format("[Grid] 数据驱动地形: mapId='%s'", mapId or "?"))
        local layout, blocksMap = BuildDataDrivenLayout(mapData)
        return layout, blocksMap
    end

    -- 无地图数据：回退到全干燥地面
    print(string.format("[Grid] 警告: mapId '%s' 无地图数据, 使用默认平坦地形", mapId or "nil"))
    local T = Grid.TERRAIN
    local layout = {}
    for x = 1, Grid.COLS do
        layout[x] = {}
        for z = 1, Grid.ROWS do
            layout[x][z] = T.DRY
        end
    end
    return layout
end

-- ============================================================================
-- 材质工厂
-- ============================================================================

---创建 PBR 材质
---@param r number
---@param g number
---@param b number
---@param alpha number|nil
---@param metallic number|nil
---@param roughness number|nil
---@return Material
local function CreateMaterial(r, g, b, alpha, metallic, roughness)
    alpha = alpha or 1.0
    metallic = metallic or 0.0
    roughness = roughness or 0.8

    local mat = Material:new()
    if alpha < 1.0 then
        mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTextureAlpha.xml"))
    else
        mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    end
    mat:SetShaderParameter("MatDiffColor", Variant(Color(r, g, b, alpha)))
    mat:SetShaderParameter("Metallic", Variant(metallic))
    mat:SetShaderParameter("Roughness", Variant(roughness))
    return mat
end

-- 缓存材质 (延迟创建)
local matCache = {}

local function GetTerrainMaterial(terrain, isLight)
    local key = terrain .. (isLight and "_L" or "_D")
    if matCache[key] then return matCache[key] end

    local mat
    if terrain == "dry" then
        -- 干燥泥土: 暖棕色棋盘格
        if isLight then
            mat = CreateMaterial(0.52, 0.42, 0.30)
        else
            mat = CreateMaterial(0.44, 0.36, 0.25)
        end
    elseif terrain == "grass" then
        -- 草地: 鲜绿色棋盘格
        if isLight then
            mat = CreateMaterial(0.30, 0.52, 0.22)
        else
            mat = CreateMaterial(0.24, 0.44, 0.18)
        end
    elseif terrain == "shallow" then
        -- 浅沼泽/浓密矮树丛: 暗绿棋盘格
        if isLight then
            mat = CreateMaterial(0.28, 0.40, 0.25)
        else
            mat = CreateMaterial(0.22, 0.34, 0.20)
        end
    elseif terrain == "deep" then
        -- 深沼泽: 深蓝绿色, 略带金属感模拟水面
        if isLight then
            mat = CreateMaterial(0.12, 0.22, 0.28, 1.0, 0.1, 0.4)
        else
            mat = CreateMaterial(0.08, 0.18, 0.24, 1.0, 0.1, 0.4)
        end
    elseif terrain == "bush" then
        -- 灌木丛: 深绿色，比草地暗
        if isLight then
            mat = CreateMaterial(0.18, 0.38, 0.15)
        else
            mat = CreateMaterial(0.14, 0.32, 0.12)
        end
    elseif terrain == "boulder" then
        -- 巨石: 灰色石头
        if isLight then
            mat = CreateMaterial(0.50, 0.48, 0.44)
        else
            mat = CreateMaterial(0.42, 0.40, 0.37)
        end
    elseif terrain == "altar" then
        -- 诅咒祭坛: 暗紫红
        if isLight then
            mat = CreateMaterial(0.35, 0.15, 0.25)
        else
            mat = CreateMaterial(0.28, 0.10, 0.20)
        end
    elseif terrain == "pillar" then
        -- 石柱地面: 灰色石板
        if isLight then
            mat = CreateMaterial(0.45, 0.45, 0.42)
        else
            mat = CreateMaterial(0.38, 0.38, 0.35)
        end
    elseif terrain == "dirt" then
        -- 泥地(训练场): 偏黄的沙土色
        if isLight then
            mat = CreateMaterial(0.58, 0.50, 0.36)
        else
            mat = CreateMaterial(0.50, 0.43, 0.30)
        end
    else
        -- fallback
        mat = CreateMaterial(0.5, 0.5, 0.5)
    end

    matCache[key] = mat
    return mat
end

-- ============================================================================
-- 网格创建
-- ============================================================================

---创建整个战场网格（根据 mapId 生成对应地形）
---@param scene Scene
---@param mapId string|nil  地图ID（如 "swamp_altar"），nil 则回退到 "swamp_altar"
function Grid.Create(scene, mapId)
    mapId = mapId or "swamp_altar"
    Grid.currentMapId = mapId
    Grid.scene = scene
    Grid.cells = {}
    Grid.tileNodes = {}
    Grid.decorNodes = {}
    Grid.highlights = {}
    Grid.altarTiles = {}
    Grid.pillarTiles = {}
    Grid.bushTiles = {}
    Grid.boulderTiles = {}
    matCache = {}

    local mapData = maps[mapId]

    -- 重置为默认尺寸，再用地图数据覆盖
    Grid.COLS = 10
    Grid.ROWS = 14
    if mapData and mapData.cols then Grid.COLS = mapData.cols end
    if mapData and mapData.rows then Grid.ROWS = mapData.rows end

    local layout, blocksMap = BuildTerrainLayout(mapId, mapData)
    blocksMap = blocksMap or {}

    -- 创建地面容器节点
    local groundParent = scene:CreateChild("Ground")

    for x = 1, Grid.COLS do
        Grid.cells[x] = {}
        Grid.tileNodes[x] = {}
        for z = 1, Grid.ROWS do
            local terrain = layout[x][z]
            -- blocksPath: 优先使用地图数据中的显式设置, 否则用默认表
            local blocks = nil
            if blocksMap[x] and blocksMap[x][z] ~= nil then
                blocks = blocksMap[x][z]
            elseif Grid.DEFAULT_BLOCKS_PATH[terrain] then
                blocks = true
            end
            Grid.cells[x][z] = {
                terrain    = terrain,
                occupant   = nil,
                blocksPath = blocks,
            }

            -- 记录特殊格子
            if terrain == Grid.TERRAIN.ALTAR then
                table.insert(Grid.altarTiles, {x = x, z = z})
            elseif terrain == Grid.TERRAIN.PILLAR then
                table.insert(Grid.pillarTiles, {x = x, z = z})
            elseif terrain == Grid.TERRAIN.BUSH then
                table.insert(Grid.bushTiles, {x = x, z = z})
            elseif terrain == Grid.TERRAIN.BOULDER then
                table.insert(Grid.boulderTiles, {x = x, z = z})
            end

            -- VOID 地形：空洞，不创建地砖、不创建物理体
            if terrain == Grid.TERRAIN.VOID then
                Grid.tileNodes[x][z] = nil
            else
                -- 创建地面 tile (Box 0.1高)
                local tileNode = groundParent:CreateChild("Tile_" .. x .. "_" .. z)
                local worldPos = Grid.GridToWorld(x, z)

                -- 深沼泽下沉一点，营造深水视觉
                local tileY = -0.05
                if terrain == "deep" then
                    tileY = -0.12
                end

                tileNode.position = Vector3(worldPos.x, tileY, worldPos.z)
                tileNode.scale = Vector3(Grid.TILE_SIZE * 0.96, 0.1, Grid.TILE_SIZE * 0.96)

                local tileModel = tileNode:CreateComponent("StaticModel")
                tileModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))

                -- 棋盘格颜色
                local isLight = (x + z) % 2 == 0
                tileModel:SetMaterial(GetTerrainMaterial(terrain, isLight))

                -- 物理体用于射线检测
                local body = tileNode:CreateComponent("RigidBody")
                body.mass = 0
                body.collisionLayer = 1
                local shape = tileNode:CreateComponent("CollisionShape")
                shape:SetBox(Vector3.ONE)

                Grid.tileNodes[x][z] = tileNode
            end
        end
    end

    -- 创建装饰物（根据地图类型）
    if #Grid.pillarTiles > 0 then
        Grid.CreatePillars(scene)
    end
    if #Grid.altarTiles > 0 then
        Grid.CreateAltar(scene)
    end
    if #Grid.bushTiles > 0 then
        Grid.CreateBushes(scene)
    end
    if #Grid.boulderTiles > 0 then
        Grid.CreateBoulders(scene)
    end

    local mapName = mapData and mapData.name or mapId
    print(string.format("[Grid] %dx%d %s 战场创建完成", Grid.COLS, Grid.ROWS, mapName))
    print(string.format("  祭坛格: %d, 石柱: %d, 灌木: %d, 巨石: %d",
        #Grid.altarTiles, #Grid.pillarTiles, #Grid.bushTiles, #Grid.boulderTiles))
end

---创建仪式石柱装饰
---@param scene Scene
function Grid.CreatePillars(scene)
    local pillarMat  = CreateMaterial(0.50, 0.48, 0.44, 1.0, 0.0, 0.6)
    local pillarGlow = CreateMaterial(0.3, 0.8, 0.4, 0.7, 0.0, 0.3)

    for _, pos in ipairs(Grid.pillarTiles) do
        local worldPos = Grid.GridToWorld(pos.x, pos.z)
        local parent = scene:CreateChild("Pillar_" .. pos.x .. "_" .. pos.z)
        parent.position = Vector3(worldPos.x, 0, worldPos.z)

        -- 石柱主体 (Cylinder, 高 1.5m, 半径 0.15m)
        local pillar = parent:CreateChild("PillarBody")
        pillar.position = Vector3(0, 0.75, 0)
        pillar.scale = Vector3(0.3, 1.5, 0.3)
        local pModel = pillar:CreateComponent("StaticModel")
        pModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
        pModel:SetMaterial(pillarMat)
        pModel.castShadows = true

        -- 柱顶发光球 (Sphere, 小型)
        local orb = parent:CreateChild("PillarOrb")
        orb.position = Vector3(0, 1.6, 0)
        orb.scale = Vector3(0.18, 0.18, 0.18)
        local oModel = orb:CreateComponent("StaticModel")
        oModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
        oModel:SetMaterial(pillarGlow)

        table.insert(Grid.decorNodes, parent)
    end
end

---创建诅咒祭坛装饰 (3x3 中心区域上方的悬浮结构)
---@param scene Scene
function Grid.CreateAltar(scene)
    if #Grid.altarTiles == 0 then return end

    -- 计算祭坛中心
    local sumX, sumZ = 0, 0
    for _, t in ipairs(Grid.altarTiles) do
        sumX = sumX + t.x
        sumZ = sumZ + t.z
    end
    local cx = sumX / #Grid.altarTiles
    local cz = sumZ / #Grid.altarTiles
    local worldCenter = Grid.GridToWorld(cx, cz)

    local altarParent = scene:CreateChild("CursedAltar")
    altarParent.position = Vector3(worldCenter.x, 0, worldCenter.z)

    -- 中央浮空基座 (扁平 Box)
    local base = altarParent:CreateChild("AltarBase")
    base.position = Vector3(0, 0.3, 0)
    base.scale = Vector3(1.2, 0.15, 1.2)
    local bModel = base:CreateComponent("StaticModel")
    bModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    bModel:SetMaterial(CreateMaterial(0.20, 0.08, 0.15, 1.0, 0.2, 0.5))
    bModel.castShadows = true

    -- 浮空水晶 (Pyramid 倒置)
    local crystal = altarParent:CreateChild("AltarCrystal")
    crystal.position = Vector3(0, 0.9, 0)
    crystal.scale = Vector3(0.3, 0.5, 0.3)
    crystal.rotation = Quaternion(180, Vector3.FORWARD) -- 倒置
    local cModel = crystal:CreateComponent("StaticModel")
    cModel:SetModel(cache:GetResource("Model", "Models/Pyramid.mdl"))
    cModel:SetMaterial(CreateMaterial(0.6, 0.1, 0.6, 0.8, 0.3, 0.2))
    cModel.castShadows = true

    table.insert(Grid.decorNodes, altarParent)
end

---创建灌木丛装饰（密林小径）
---@param scene Scene
function Grid.CreateBushes(scene)
    local bushMat = CreateMaterial(0.15, 0.35, 0.12, 1.0, 0.0, 0.9)

    for _, pos in ipairs(Grid.bushTiles) do
        local worldPos = Grid.GridToWorld(pos.x, pos.z)
        local parent = scene:CreateChild("Bush_" .. pos.x .. "_" .. pos.z)
        parent.position = Vector3(worldPos.x, 0, worldPos.z)

        -- 灌木主体（用 Sphere 模拟灌木丛）
        local bush = parent:CreateChild("BushBody")
        bush.position = Vector3(0, 0.25, 0)
        bush.scale = Vector3(0.7, 0.5, 0.7)
        local bModel = bush:CreateComponent("StaticModel")
        bModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
        bModel:SetMaterial(bushMat)
        bModel.castShadows = true

        table.insert(Grid.decorNodes, parent)
    end
end

---创建巨石装饰（密林小径）
---@param scene Scene
function Grid.CreateBoulders(scene)
    local boulderMat = CreateMaterial(0.45, 0.43, 0.40, 1.0, 0.0, 0.7)

    for _, pos in ipairs(Grid.boulderTiles) do
        local worldPos = Grid.GridToWorld(pos.x, pos.z)
        local parent = scene:CreateChild("Boulder_" .. pos.x .. "_" .. pos.z)
        parent.position = Vector3(worldPos.x, 0, worldPos.z)

        -- 巨石主体（用 Sphere 略扁模拟石头）
        local rock = parent:CreateChild("BoulderBody")
        rock.position = Vector3(0, 0.3, 0)
        rock.scale = Vector3(0.8, 0.55, 0.7)
        local rModel = rock:CreateComponent("StaticModel")
        rModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
        rModel:SetMaterial(boulderMat)
        rModel.castShadows = true

        table.insert(Grid.decorNodes, parent)
    end
end

-- ============================================================================
-- 占位管理
-- ============================================================================

---放置单位到网格
---@param character table
---@param gx number
---@param gz number
function Grid.PlaceUnit(character, gx, gz)
    -- 移除旧位置
    if character.gridX and character.gridX > 0 and character.gridZ and character.gridZ > 0 then
        local oldCell = Grid.cells[character.gridX] and Grid.cells[character.gridX][character.gridZ]
        if oldCell then
            oldCell.occupant = nil
        end
    end
    -- 设置新位置
    character.gridX = gx
    character.gridZ = gz
    if Grid.cells[gx] and Grid.cells[gx][gz] then
        Grid.cells[gx][gz].occupant = character
    end
    -- 更新3D位置
    if character.node then
        local worldPos = Grid.GridToWorld(gx, gz)
        character.node.position = Vector3(worldPos.x, 0, worldPos.z)
    end
end

---移除格子上的单位
---@param gx number
---@param gz number
function Grid.RemoveUnit(gx, gz)
    if Grid.cells[gx] and Grid.cells[gx][gz] then
        Grid.cells[gx][gz].occupant = nil
    end
end

---获取格子上的单位
---@param gx number
---@param gz number
---@return table|nil
function Grid.GetUnitAt(gx, gz)
    if gx < 1 or gx > Grid.COLS or gz < 1 or gz > Grid.ROWS then
        return nil
    end
    return Grid.cells[gx][gz].occupant
end

---获取格子地形类型
---@param gx number
---@param gz number
---@return string|nil
function Grid.GetTerrain(gx, gz)
    if gx < 1 or gx > Grid.COLS or gz < 1 or gz > Grid.ROWS then
        return nil
    end
    return Grid.cells[gx][gz].terrain
end

---获取格子的 AC 掩护加值 (检查相邻石柱)
---@param gx number
---@param gz number
---@param attackerX number 攻击者位置X
---@param attackerZ number 攻击者位置Z
---@return number coverBonus
function Grid.GetCoverBonus(gx, gz, attackerX, attackerZ)
    -- 检查从攻击者到目标方向上是否有石柱相邻
    local bestCover = 0

    for dx = -1, 1 do
        for dz = -1, 1 do
            if dx ~= 0 or dz ~= 0 then
                local nx, nz = gx + dx, gz + dz
                if nx >= 1 and nx <= Grid.COLS and nz >= 1 and nz <= Grid.ROWS then
                    local terrain = Grid.cells[nx][nz].terrain
                    local bonus = Grid.COVER_BONUS[terrain] or 0
                    if bonus > 0 then
                        -- 简化判断: 石柱在目标和攻击者之间
                        local toAttDist = Grid.Distance(nx, nz, attackerX, attackerZ)
                        local defToAttDist = Grid.Distance(gx, gz, attackerX, attackerZ)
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

---格子是否可通行
---@param gx number
---@param gz number
---@return boolean
function Grid.IsPassable(gx, gz)
    if gx < 1 or gx > Grid.COLS or gz < 1 or gz > Grid.ROWS then
        return false
    end
    local cell = Grid.cells[gx][gz]
    if cell.blocksPath then return false end
    local cost = Grid.MOVE_COST[cell.terrain] or 1.0
    return cost < math.huge and cell.occupant == nil
end

---格子是否可通行（D&D规则：同阵营可穿越，异阵营不可穿越，死亡单位不占格）
--- 用于寻路中间格判断（可以穿越友军格子，但不能穿越敌军格子）
---@param gx number
---@param gz number
---@param moverTeam string|nil 移动者阵营 "player"/"enemy"，nil时等同于IsPassable
---@return boolean
function Grid.IsPassableForTeam(gx, gz, moverTeam)
    if gx < 1 or gx > Grid.COLS or gz < 1 or gz > Grid.ROWS then
        return false
    end
    local cell = Grid.cells[gx][gz]
    if cell.blocksPath then return false end
    local cost = Grid.MOVE_COST[cell.terrain] or 1.0
    if cost >= math.huge then return false end
    if cell.occupant == nil then return true end
    -- 同阵营可穿越（D&D 5e规则：可以穿过友军占据的空间）
    if moverTeam and cell.occupant.team == moverTeam then return true end
    return false
end

---格子是否可行走（不考虑占位者，仅看地形是否可通行）
---@param gx number
---@param gz number
---@return boolean
function Grid.IsWalkable(gx, gz)
    if gx < 1 or gx > Grid.COLS or gz < 1 or gz > Grid.ROWS then
        return false
    end
    local cell = Grid.cells[gx][gz]
    if cell.blocksPath then return false end
    local cost = Grid.MOVE_COST[cell.terrain] or 1.0
    return cost < math.huge
end

---获取格子的移动代价乘数
---@param gx number
---@param gz number
---@return number
function Grid.GetMoveCost(gx, gz)
    if gx < 1 or gx > Grid.COLS or gz < 1 or gz > Grid.ROWS then
        return math.huge
    end
    local cell = Grid.cells[gx][gz]
    if cell.blocksPath then return math.huge end
    return Grid.MOVE_COST[cell.terrain] or 1.0
end

---检查一个角色是否站在祭坛上
---@param gx number
---@param gz number
---@return boolean
function Grid.IsOnAltar(gx, gz)
    local terrain = Grid.GetTerrain(gx, gz)
    return terrain == Grid.TERRAIN.ALTAR
end

-- ============================================================================
-- Dijkstra 寻路 (地形代价感知)
-- ============================================================================

---获取从起点可达的所有格子 (Dijkstra, 地形代价)
---斜向移动代价 √2 × terrainCost，直向移动代价 1.0 × terrainCost
---@param sx number 起始X
---@param sz number 起始Z
---@param maxDist number 最大移动距离(浮点, 5英尺=1格)
---@param moverTeam string|nil 移动者阵营，用于D&D规则：可穿过友军但不可穿过敌军
---@return table reachable {{gx, gz, cost}, ...} 仅含可停留的空格（无占位者）
function Grid.GetReachableTiles(sx, sz, maxDist, moverTeam)
    local dist = {}
    local queue = {}
    local startKey = sx .. "," .. sz
    dist[startKey] = 0
    table.insert(queue, {sx, sz, 0})

    local result = {}

    while #queue > 0 do
        -- 取最小代价节点
        local minIdx = 1
        for i = 2, #queue do
            if queue[i][3] < queue[minIdx][3] then minIdx = i end
        end
        local cur = table.remove(queue, minIdx)
        local cx, cz, cost = cur[1], cur[2], cur[3]
        local curKey = cx .. "," .. cz

        if cost > (dist[curKey] or 999) then goto continue end

        -- 只将无占位者的格子加入可停留结果（不能停在任何人的格子上）
        if cost > 0 then
            local cell = Grid.cells[cx] and Grid.cells[cx][cz]
            if cell and cell.occupant == nil then
                table.insert(result, {gx = cx, gz = cz, cost = cost})
            end
        end

        -- 8 方向扩展（用IsPassableForTeam：可穿越友军格，不可穿越敌军格）
        for dx = -1, 1 do
            for dz = -1, 1 do
                if dx ~= 0 or dz ~= 0 then
                    local nx, nz = cx + dx, cz + dz
                    if Grid.IsPassableForTeam(nx, nz, moverTeam) then
                        local terrainCost = Grid.GetMoveCost(nx, nz)
                        local stepBase = (dx ~= 0 and dz ~= 0) and Grid.SQRT2 or 1.0
                        local stepCost = stepBase * terrainCost
                        local newCost = cost + stepCost
                        local nKey = nx .. "," .. nz
                        if newCost <= maxDist and newCost < (dist[nKey] or 999) then
                            dist[nKey] = newCost
                            table.insert(queue, {nx, nz, newCost})
                        end
                    end
                end
            end
        end

        ::continue::
    end

    return result
end

---Dijkstra 寻找最短路径 (地形代价感知)
---@param sx number 起始X
---@param sz number 起始Z
---@param tx number 目标X
---@param tz number 目标Z
---@param moverTeam string|nil 移动者阵营，用于D&D规则：可穿过友军但不可穿过敌军
---@return table|nil path {{gx,gz}, ...} 不含起点；或 nil(不可达)
function Grid.FindPath(sx, sz, tx, tz, moverTeam)
    if sx == tx and sz == tz then return {} end

    local dist = {}
    local parent = {}
    local queue = {}

    local startKey = sx .. "," .. sz
    dist[startKey] = 0
    table.insert(queue, {sx, sz, 0})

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
                table.insert(path, 1, {gx = pk[1], gz = pk[2]})
                k = pk[1] .. "," .. pk[2]
            end
            -- 加入终点
            table.insert(path, {gx = tx, gz = tz})
            return path
        end

        for dx = -1, 1 do
            for dz = -1, 1 do
                if dx ~= 0 or dz ~= 0 then
                    local nx, nz = cx + dx, cz + dz
                    local nKey = nx .. "," .. nz
                    -- 中间格：可穿越友军，不可穿越敌军；终点：必须无占位者（不能重叠）
                    local isTarget = (nx == tx and nz == tz)
                    local passable
                    if isTarget then
                        -- 目的地必须无人占据（不允许重叠）
                        passable = Grid.IsWalkable(nx, nz) and Grid.GetUnitAt(nx, nz) == nil
                    else
                        passable = Grid.IsPassableForTeam(nx, nz, moverTeam)
                    end
                    if passable then
                        local terrainCost = Grid.GetMoveCost(nx, nz)
                        if terrainCost >= math.huge then goto nextDir end
                        local stepBase = (dx ~= 0 and dz ~= 0) and Grid.SQRT2 or 1.0
                        local stepCost = stepBase * terrainCost
                        local newCost = cost + stepCost
                        if newCost < (dist[nKey] or 999) then
                            dist[nKey] = newCost
                            parent[nKey] = {cx, cz}
                            table.insert(queue, {nx, nz, newCost})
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

-- ============================================================================
-- 视觉高亮
-- ============================================================================

---清除所有高亮
function Grid.ClearHighlights()
    for _, node in ipairs(Grid.highlights) do
        if node then
            node:Remove()
        end
    end
    Grid.highlights = {}
end

---高亮可移动范围 (蓝色)
---@param tiles table 可达格子列表
function Grid.ShowMovementRange(tiles)
    Grid.ClearHighlights()
    local mat = CreateMaterial(0.2, 0.5, 1.0, 0.35)
    for _, tile in ipairs(tiles) do
        local node = Grid.CreateHighlightPlane(tile.gx, tile.gz, mat)
        table.insert(Grid.highlights, node)
    end
end

---高亮攻击/法术范围 (红色)
---@param centerX number 中心格X
---@param centerZ number 中心格Z
---@param range number 射程(格数, 欧式距离)
---@param targetTeam string|nil 目标队伍过滤 ("enemy"/"player"), nil 不过滤
function Grid.ShowAttackRange(centerX, centerZ, range, targetTeam)
    Grid.ClearHighlights()
    local mat = CreateMaterial(1.0, 0.2, 0.2, 0.30)
    local targetMat = CreateMaterial(1.0, 0.1, 0.1, 0.55)

    for x = 1, Grid.COLS do
        for z = 1, Grid.ROWS do
            if Grid.InRange(centerX, centerZ, x, z, range) and not (x == centerX and z == centerZ) then
                local unit = Grid.GetUnitAt(x, z)
                if unit and unit.alive then
                    if targetTeam == nil or unit.team == targetTeam then
                        local node = Grid.CreateHighlightPlane(x, z, targetMat)
                        table.insert(Grid.highlights, node)
                    end
                elseif not unit then
                    local node = Grid.CreateHighlightPlane(x, z, mat)
                    table.insert(Grid.highlights, node)
                end
            end
        end
    end
end

---高亮传送可达范围 (青紫色, 仅空格子)
---@param centerX number 施法者位置X
---@param centerZ number 施法者位置Z
---@param range number 传送距离(格数)
function Grid.ShowTeleportRange(centerX, centerZ, range)
    Grid.ClearHighlights()
    local mat = CreateMaterial(0.4, 0.2, 0.9, 0.35)
    for x = 1, Grid.COLS do
        for z = 1, Grid.ROWS do
            if Grid.InRange(centerX, centerZ, x, z, range) and not (x == centerX and z == centerZ) then
                local unit = Grid.GetUnitAt(x, z)
                if not unit and Grid.IsWalkable(x, z) then
                    local node = Grid.CreateHighlightPlane(x, z, mat)
                    table.insert(Grid.highlights, node)
                end
            end
        end
    end
end

---高亮 AoE 效果区域 (橙色)
---@param centerX number
---@param centerZ number
---@param radius number AoE 半径 (格数)
function Grid.ShowAoERange(centerX, centerZ, radius)
    local aoeMat = CreateMaterial(1.0, 0.6, 0.1, 0.40)
    for x = 1, Grid.COLS do
        for z = 1, Grid.ROWS do
            if Grid.InRange(centerX, centerZ, x, z, radius) then
                local node = Grid.CreateHighlightPlane(x, z, aoeMat)
                table.insert(Grid.highlights, node)
            end
        end
    end
end

-- AoE 预览高亮 (独立于 highlights, 不干扰射程高亮)
Grid.aoePreview = {}
Grid.aoePreviewGX = -1
Grid.aoePreviewGZ = -1

---清除 AoE 预览高亮
function Grid.ClearAoEPreview()
    for _, node in ipairs(Grid.aoePreview) do
        if node then node:Remove() end
    end
    Grid.aoePreview = {}
    Grid.aoePreviewGX = -1
    Grid.aoePreviewGZ = -1
    Grid._aoePreviewHash = ""
end

--- 上次预览的 shapeParams 哈希 (用于跳过相同预览的重建)
Grid._aoePreviewHash = ""

--- 构建形状参数哈希 (用于判断预览是否需要重建)
local function BuildPreviewHash(shapeParams)
    -- 简单拼接关键字段
    return string.format("%s_%d_%d_%d_%d_%s_%s_%s",
        shapeParams.shape or "?",
        shapeParams.cx or 0, shapeParams.cz or 0,
        shapeParams.tx or 0, shapeParams.tz or 0,
        tostring(shapeParams.radius or ""),
        tostring(shapeParams.length or ""),
        tostring(shapeParams.sideLength or ""))
end

---显示 AoE 效果预览 (橙色半透明, 独立于射程高亮)
---支持多形状: 通过 shapeParams 传入完整形状参数
---@param centerX number 鼠标悬停/中心格 X
---@param centerZ number 鼠标悬停/中心格 Z
---@param radiusOrParams number|table 半径(格数，向后兼容) 或 shapeParams table
---@return boolean 是否在射程内 (由调用者判断)
function Grid.ShowAoEPreview(centerX, centerZ, radiusOrParams)
    -- 构建 shapeParams
    local shapeParams
    if type(radiusOrParams) == "table" then
        shapeParams = radiusOrParams
    else
        -- 向后兼容: 纯圆形
        shapeParams = {
            shape = "sphere",
            cx = centerX,
            cz = centerZ,
            radius = radiusOrParams or 4,
        }
    end

    -- 确保 AoEShapes 边界同步
    AoEShapes.SetBounds(Grid.COLS, Grid.ROWS)

    -- 检查是否需要重建
    local hash = BuildPreviewHash(shapeParams)
    if hash == Grid._aoePreviewHash then
        return true
    end

    Grid.ClearAoEPreview()
    Grid.aoePreviewGX = centerX
    Grid.aoePreviewGZ = centerZ
    Grid._aoePreviewHash = hash

    -- 用 AoEShapes 模块获取所有受影响格子
    local tiles = AoEShapes.GetAffectedTiles(shapeParams)

    local aoeMat = CreateMaterial(1.0, 0.55, 0.1, 0.35)
    local hitMat = CreateMaterial(1.0, 0.2, 0.0, 0.55) -- 有单位的格子更亮
    for _, tile in ipairs(tiles) do
        local x, z = tile.x, tile.z
        local unit = Grid.GetUnitAt(x, z)
        local mat = (unit and unit.alive) and hitMat or aoeMat
        local node = Grid.CreateHighlightPlane(x, z, mat)
        table.insert(Grid.aoePreview, node)
    end
    return true
end

---高亮友方目标 (绿色, 用于治疗/增益)
---@param centerX number
---@param centerZ number
---@param range number
---@param friendlyTeam string 队友队伍
function Grid.ShowFriendlyRange(centerX, centerZ, range, friendlyTeam)
    Grid.ClearHighlights()
    local mat = CreateMaterial(0.2, 0.8, 0.3, 0.35)
    local targetMat = CreateMaterial(0.1, 1.0, 0.2, 0.55)

    for x = 1, Grid.COLS do
        for z = 1, Grid.ROWS do
            if Grid.InRange(centerX, centerZ, x, z, range) and not (x == centerX and z == centerZ) then
                local unit = Grid.GetUnitAt(x, z)
                if unit and unit.alive and unit.team == friendlyTeam then
                    local node = Grid.CreateHighlightPlane(x, z, targetMat)
                    table.insert(Grid.highlights, node)
                elseif not unit then
                    local node = Grid.CreateHighlightPlane(x, z, mat)
                    table.insert(Grid.highlights, node)
                end
            end
        end
    end
end

---高亮单个格子 (黄色选中)
---@param gx number
---@param gz number
function Grid.ShowSelectedTile(gx, gz)
    local mat = CreateMaterial(1.0, 0.9, 0.2, 0.45)
    local node = Grid.CreateHighlightPlane(gx, gz, mat)
    table.insert(Grid.highlights, node)
end

---创建高亮平面节点
---@param gx number
---@param gz number
---@param material Material
---@return Node
function Grid.CreateHighlightPlane(gx, gz, material)
    local worldPos = Grid.GridToWorld(gx, gz)
    local node = Grid.scene:CreateChild("Highlight")
    node.position = Vector3(worldPos.x, 0.06, worldPos.z)
    node.scale = Vector3(Grid.TILE_SIZE * 0.9, 1, Grid.TILE_SIZE * 0.9)

    local model = node:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Plane.mdl"))
    model:SetMaterial(material)

    return node
end

-- ============================================================================
-- 查询工具
-- ============================================================================

---获取所有站在祭坛上的角色
---@return table characters
function Grid.GetCharactersOnAltar()
    local result = {}
    for _, t in ipairs(Grid.altarTiles) do
        local unit = Grid.GetUnitAt(t.x, t.z)
        if unit and unit.alive then
            table.insert(result, unit)
        end
    end
    return result
end

---获取指定区域内的所有角色 (欧式距离, 向后兼容)
---@param cx number 中心X
---@param cz number 中心Z
---@param radius number 半径(格数)
---@param team string|nil 队伍过滤, nil=全部
---@return table characters
function Grid.GetCharactersInRadius(cx, cz, radius, team)
    local result = {}
    for x = 1, Grid.COLS do
        for z = 1, Grid.ROWS do
            if Grid.InRange(cx, cz, x, z, radius) then
                local unit = Grid.GetUnitAt(x, z)
                if unit and unit.alive then
                    if team == nil or unit.team == team then
                        table.insert(result, unit)
                    end
                end
            end
        end
    end
    return result
end

---获取 AOE 形状覆盖区域内的所有角色 (支持多形状)
---@param shapeParams table AoEShapes.GetAffectedTiles 参数
---@param team string|nil 队伍过滤, nil=全部
---@return table characters
function Grid.GetCharactersInAoE(shapeParams, team)
    AoEShapes.SetBounds(Grid.COLS, Grid.ROWS)
    local tiles = AoEShapes.GetAffectedTiles(shapeParams)
    local result = {}
    local seen = {}  -- 防重复 (同一角色不会出现两次)
    for _, tile in ipairs(tiles) do
        local unit = Grid.GetUnitAt(tile.x, tile.z)
        if unit and unit.alive and not seen[unit] then
            if team == nil or unit.team == team then
                result[#result + 1] = unit
                seen[unit] = true
            end
        end
    end
    return result
end

---获取指定队伍所有存活角色的位置列表
---@param team string "player" 或 "enemy"
---@return table positions {{char=char, x=gx, z=gz}, ...}
function Grid.GetTeamPositions(team)
    local result = {}
    for x = 1, Grid.COLS do
        for z = 1, Grid.ROWS do
            local unit = Grid.GetUnitAt(x, z)
            if unit and unit.alive and unit.team == team then
                table.insert(result, {char = unit, x = x, z = z})
            end
        end
    end
    return result
end

return Grid
