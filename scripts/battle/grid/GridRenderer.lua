---============================================================
--- GridRenderer - 3D 渲染层（引擎依赖）
--- 负责地砖创建、装饰物生成、高亮显示
--- 依赖 GridData 提供数据，依赖 UrhoX 引擎 API
---============================================================

local GridData = require("battle.grid.GridData")
local AoEShapes = require("battle.AoEShapes")

local GridRenderer = {}

-- 瓦片尺寸（米）
local TILE_SIZE = 1.0

--------------------------------------------------------------
--- PBR 材质工厂
---@param r number
---@param g number
---@param b number
---@param alpha number|nil
---@param metallic number|nil
---@param roughness number|nil
---@return Material
--------------------------------------------------------------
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

--------------------------------------------------------------
--- 地形材质缓存（按地形类型+明暗分别缓存）
--------------------------------------------------------------
local matCache = {}

local function GetTerrainMaterial(terrain, isLight)
    local key = terrain .. (isLight and "_L" or "_D")
    if matCache[key] then return matCache[key] end

    local mat
    if terrain == "dry" then
        if isLight then mat = CreateMaterial(0.52, 0.42, 0.30)
        else mat = CreateMaterial(0.44, 0.36, 0.25) end
    elseif terrain == "grass" then
        if isLight then mat = CreateMaterial(0.30, 0.52, 0.22)
        else mat = CreateMaterial(0.24, 0.44, 0.18) end
    elseif terrain == "shallow" then
        if isLight then mat = CreateMaterial(0.28, 0.40, 0.25)
        else mat = CreateMaterial(0.22, 0.34, 0.20) end
    elseif terrain == "deep" then
        if isLight then mat = CreateMaterial(0.12, 0.22, 0.28, 1.0, 0.1, 0.4)
        else mat = CreateMaterial(0.08, 0.18, 0.24, 1.0, 0.1, 0.4) end
    elseif terrain == "bush" then
        if isLight then mat = CreateMaterial(0.18, 0.38, 0.15)
        else mat = CreateMaterial(0.14, 0.32, 0.12) end
    elseif terrain == "boulder" then
        if isLight then mat = CreateMaterial(0.50, 0.48, 0.44)
        else mat = CreateMaterial(0.42, 0.40, 0.37) end
    elseif terrain == "altar" then
        if isLight then mat = CreateMaterial(0.35, 0.15, 0.25)
        else mat = CreateMaterial(0.28, 0.10, 0.20) end
    elseif terrain == "pillar" then
        if isLight then mat = CreateMaterial(0.45, 0.45, 0.42)
        else mat = CreateMaterial(0.38, 0.38, 0.35) end
    elseif terrain == "dirt" then
        if isLight then mat = CreateMaterial(0.58, 0.50, 0.36)
        else mat = CreateMaterial(0.50, 0.43, 0.30) end
    else
        mat = CreateMaterial(0.5, 0.5, 0.5)
    end

    matCache[key] = mat
    return mat
end

-- ============================================================
-- 坐标转换
-- ============================================================

---网格坐标转世界坐标（返回格子中心）
---@param gx number 网格 X (1-based)
---@param gz number 网格 Z (1-based)
---@return Vector3
function GridRenderer.gridToWorld(gx, gz)
    local wx = (gx - 1) * TILE_SIZE
    local wz = (gz - 1) * TILE_SIZE
    return Vector3(wx, 0, wz)
end

---世界坐标转网格坐标
---@param worldPos Vector3
---@param cols number 列数
---@param rows number 行数
---@return number gx, number gz
function GridRenderer.worldToGrid(worldPos, cols, rows)
    local gx = math.floor(worldPos.x / TILE_SIZE + 0.5) + 1
    local gz = math.floor(worldPos.z / TILE_SIZE + 0.5) + 1
    gx = math.max(1, math.min(cols, gx))
    gz = math.max(1, math.min(rows, gz))
    return gx, gz
end

---获取网格中心的世界坐标
---@param cols number
---@param rows number
---@return number centerX, number centerZ
function GridRenderer.getWorldCenter(cols, rows)
    local cx = (cols - 1) * TILE_SIZE / 2
    local cz = (rows - 1) * TILE_SIZE / 2
    return cx, cz
end

-- ============================================================
-- GridRenderer 实例
-- ============================================================

---创建渲染器实例
---@param scene Scene UrhoX 场景
---@param gridData table GridData 实例
---@return table renderer
function GridRenderer.new(scene, gridData)
    local self = {
        scene = scene,
        gridData = gridData,
        tileNodes = {},     -- [x][z] = Node
        decorNodes = {},    -- 装饰物节点列表
        highlights = {},    -- 高亮节点列表
        aoePreview = {},    -- AoE 预览节点
        aoePreviewHash = "",
    }

    -- ========================================================
    -- 地砖创建
    -- ========================================================

    ---创建整个战场地砖和装饰
    function self:createTerrain()
        matCache = {}
        self.tileNodes = {}
        self.decorNodes = {}
        self.highlights = {}
        self.aoePreview = {}
        self.aoePreviewHash = ""

        local gd = self.gridData
        local groundParent = self.scene:CreateChild("Ground")

        -- 收集特殊格子列表（从 gridData 已有数据补充 bush/boulder）
        local bushTiles = {}
        local boulderTiles = {}

        for x = 1, gd.cols do
            self.tileNodes[x] = {}
            for z = 1, gd.rows do
                local terrain = gd:getTerrain(x, z)

                -- 收集特殊格子
                if terrain == GridData.TERRAIN.BUSH then
                    table.insert(bushTiles, { x = x, z = z })
                elseif terrain == GridData.TERRAIN.BOULDER then
                    table.insert(boulderTiles, { x = x, z = z })
                end

                -- VOID：不创建地砖
                if terrain == GridData.TERRAIN.VOID then
                    self.tileNodes[x][z] = nil
                else
                    local tileNode = groundParent:CreateChild("Tile_" .. x .. "_" .. z)
                    local worldPos = GridRenderer.gridToWorld(x, z)

                    local tileY = -0.05
                    if terrain == "deep" then tileY = -0.12 end

                    tileNode.position = Vector3(worldPos.x, tileY, worldPos.z)
                    tileNode.scale = Vector3(TILE_SIZE * 0.96, 0.1, TILE_SIZE * 0.96)

                    local tileModel = tileNode:CreateComponent("StaticModel")
                    tileModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))

                    local isLight = (x + z) % 2 == 0
                    tileModel:SetMaterial(GetTerrainMaterial(terrain, isLight))

                    -- 物理体用于射线检测
                    local body = tileNode:CreateComponent("RigidBody")
                    body.mass = 0
                    body.collisionLayer = 1
                    local shape = tileNode:CreateComponent("CollisionShape")
                    shape:SetBox(Vector3.ONE)

                    self.tileNodes[x][z] = tileNode
                end
            end
        end

        -- 创建装饰物
        if #gd.pillarTiles > 0 then self:_createPillars() end
        if #gd.altarTiles > 0 then self:_createAltar() end
        if #bushTiles > 0 then self:_createBushes(bushTiles) end
        if #boulderTiles > 0 then self:_createBoulders(boulderTiles) end

        print(string.format("[GridRenderer] %dx%d 战场渲染完成", gd.cols, gd.rows))
        print(string.format("  祭坛: %d, 石柱: %d, 灌木: %d, 巨石: %d",
            #gd.altarTiles, #gd.pillarTiles, #bushTiles, #boulderTiles))
    end

    -- ========================================================
    -- 装饰物创建
    -- ========================================================

    ---创建仪式石柱
    function self:_createPillars()
        local pillarMat  = CreateMaterial(0.50, 0.48, 0.44, 1.0, 0.0, 0.6)
        local pillarGlow = CreateMaterial(0.3, 0.8, 0.4, 0.7, 0.0, 0.3)

        for _, pos in ipairs(self.gridData.pillarTiles) do
            local worldPos = GridRenderer.gridToWorld(pos.x, pos.z)
            local parent = self.scene:CreateChild("Pillar_" .. pos.x .. "_" .. pos.z)
            parent.position = Vector3(worldPos.x, 0, worldPos.z)

            -- 石柱主体 (Cylinder, 高 1.5m, 半径 0.15m)
            local pillar = parent:CreateChild("PillarBody")
            pillar.position = Vector3(0, 0.75, 0)
            pillar.scale = Vector3(0.3, 1.5, 0.3)
            local pModel = pillar:CreateComponent("StaticModel")
            pModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
            pModel:SetMaterial(pillarMat)
            pModel.castShadows = true

            -- 柱顶发光球
            local orb = parent:CreateChild("PillarOrb")
            orb.position = Vector3(0, 1.6, 0)
            orb.scale = Vector3(0.18, 0.18, 0.18)
            local oModel = orb:CreateComponent("StaticModel")
            oModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
            oModel:SetMaterial(pillarGlow)

            table.insert(self.decorNodes, parent)
        end
    end

    ---创建诅咒祭坛
    function self:_createAltar()
        local altarTiles = self.gridData.altarTiles
        if #altarTiles == 0 then return end

        local sumX, sumZ = 0, 0
        for _, t in ipairs(altarTiles) do
            sumX = sumX + t.x
            sumZ = sumZ + t.z
        end
        local cx = sumX / #altarTiles
        local cz = sumZ / #altarTiles
        local worldCenter = GridRenderer.gridToWorld(cx, cz)

        local altarParent = self.scene:CreateChild("CursedAltar")
        altarParent.position = Vector3(worldCenter.x, 0, worldCenter.z)

        -- 中央浮空基座
        local base = altarParent:CreateChild("AltarBase")
        base.position = Vector3(0, 0.3, 0)
        base.scale = Vector3(1.2, 0.15, 1.2)
        local bModel = base:CreateComponent("StaticModel")
        bModel:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
        bModel:SetMaterial(CreateMaterial(0.20, 0.08, 0.15, 1.0, 0.2, 0.5))
        bModel.castShadows = true

        -- 浮空水晶（倒置金字塔）
        local crystal = altarParent:CreateChild("AltarCrystal")
        crystal.position = Vector3(0, 0.9, 0)
        crystal.scale = Vector3(0.3, 0.5, 0.3)
        crystal.rotation = Quaternion(180, Vector3.FORWARD)
        local cModel = crystal:CreateComponent("StaticModel")
        cModel:SetModel(cache:GetResource("Model", "Models/Pyramid.mdl"))
        cModel:SetMaterial(CreateMaterial(0.6, 0.1, 0.6, 0.8, 0.3, 0.2))
        cModel.castShadows = true

        table.insert(self.decorNodes, altarParent)
    end

    ---创建灌木丛装饰
    ---@param bushTiles table { {x=, z=}, ... }
    function self:_createBushes(bushTiles)
        local bushMat = CreateMaterial(0.15, 0.35, 0.12, 1.0, 0.0, 0.9)

        for _, pos in ipairs(bushTiles) do
            local worldPos = GridRenderer.gridToWorld(pos.x, pos.z)
            local parent = self.scene:CreateChild("Bush_" .. pos.x .. "_" .. pos.z)
            parent.position = Vector3(worldPos.x, 0, worldPos.z)

            local bush = parent:CreateChild("BushBody")
            bush.position = Vector3(0, 0.25, 0)
            bush.scale = Vector3(0.7, 0.5, 0.7)
            local bModel = bush:CreateComponent("StaticModel")
            bModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
            bModel:SetMaterial(bushMat)
            bModel.castShadows = true

            table.insert(self.decorNodes, parent)
        end
    end

    ---创建巨石装饰
    ---@param boulderTiles table { {x=, z=}, ... }
    function self:_createBoulders(boulderTiles)
        local boulderMat = CreateMaterial(0.45, 0.43, 0.40, 1.0, 0.0, 0.7)

        for _, pos in ipairs(boulderTiles) do
            local worldPos = GridRenderer.gridToWorld(pos.x, pos.z)
            local parent = self.scene:CreateChild("Boulder_" .. pos.x .. "_" .. pos.z)
            parent.position = Vector3(worldPos.x, 0, worldPos.z)

            local rock = parent:CreateChild("BoulderBody")
            rock.position = Vector3(0, 0.3, 0)
            rock.scale = Vector3(0.8, 0.55, 0.7)
            local rModel = rock:CreateComponent("StaticModel")
            rModel:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
            rModel:SetMaterial(boulderMat)
            rModel.castShadows = true

            table.insert(self.decorNodes, parent)
        end
    end

    -- ========================================================
    -- 高亮系统
    -- ========================================================

    ---创建高亮平面节点
    ---@param gx number
    ---@param gz number
    ---@param material Material
    ---@return Node
    function self:_createHighlightPlane(gx, gz, material)
        local worldPos = GridRenderer.gridToWorld(gx, gz)
        local node = self.scene:CreateChild("Highlight")
        node.position = Vector3(worldPos.x, 0.06, worldPos.z)
        node.scale = Vector3(TILE_SIZE * 0.9, 1, TILE_SIZE * 0.9)

        local model = node:CreateComponent("StaticModel")
        model:SetModel(cache:GetResource("Model", "Models/Plane.mdl"))
        model:SetMaterial(material)

        return node
    end

    ---清除所有高亮
    function self:clearHighlights()
        for _, node in ipairs(self.highlights) do
            if node then node:Remove() end
        end
        self.highlights = {}
    end

    ---高亮可移动范围（蓝色）
    ---@param tiles table 可达格子列表 { {gx=, gz=}, ... }
    function self:showMovementRange(tiles)
        self:clearHighlights()
        local mat = CreateMaterial(0.2, 0.5, 1.0, 0.35)
        for _, tile in ipairs(tiles) do
            local node = self:_createHighlightPlane(tile.gx, tile.gz, mat)
            table.insert(self.highlights, node)
        end
    end

    ---高亮攻击/法术范围（红色）
    ---@param centerX number 中心格 X
    ---@param centerZ number 中心格 Z
    ---@param range number 射程（格数）
    ---@param targetTeam string|nil 目标队伍过滤
    function self:showAttackRange(centerX, centerZ, range, targetTeam)
        self:clearHighlights()
        local mat = CreateMaterial(1.0, 0.2, 0.2, 0.30)
        local targetMat = CreateMaterial(1.0, 0.1, 0.1, 0.55)
        local gd = self.gridData

        for x = 1, gd.cols do
            for z = 1, gd.rows do
                if GridData.inRange(centerX, centerZ, x, z, range) and not (x == centerX and z == centerZ) then
                    local unit = gd:getUnitAt(x, z)
                    if unit and unit.isAlive then
                        if targetTeam == nil or unit.team == targetTeam then
                            local node = self:_createHighlightPlane(x, z, targetMat)
                            table.insert(self.highlights, node)
                        end
                    elseif not unit then
                        local node = self:_createHighlightPlane(x, z, mat)
                        table.insert(self.highlights, node)
                    end
                end
            end
        end
    end

    ---高亮传送可达范围（青紫色，仅空格子）
    ---@param centerX number
    ---@param centerZ number
    ---@param range number
    function self:showTeleportRange(centerX, centerZ, range)
        self:clearHighlights()
        local mat = CreateMaterial(0.4, 0.2, 0.9, 0.35)
        local gd = self.gridData

        for x = 1, gd.cols do
            for z = 1, gd.rows do
                if GridData.inRange(centerX, centerZ, x, z, range) and not (x == centerX and z == centerZ) then
                    local unit = gd:getUnitAt(x, z)
                    if not unit and gd:isWalkable(x, z) then
                        local node = self:_createHighlightPlane(x, z, mat)
                        table.insert(self.highlights, node)
                    end
                end
            end
        end
    end

    ---高亮友方目标范围（绿色）
    ---@param centerX number
    ---@param centerZ number
    ---@param range number
    ---@param friendlyTeam string
    function self:showFriendlyRange(centerX, centerZ, range, friendlyTeam)
        self:clearHighlights()
        local mat = CreateMaterial(0.2, 0.8, 0.3, 0.35)
        local targetMat = CreateMaterial(0.1, 1.0, 0.2, 0.55)
        local gd = self.gridData

        for x = 1, gd.cols do
            for z = 1, gd.rows do
                if GridData.inRange(centerX, centerZ, x, z, range) and not (x == centerX and z == centerZ) then
                    local unit = gd:getUnitAt(x, z)
                    if unit and unit.isAlive and unit.team == friendlyTeam then
                        local node = self:_createHighlightPlane(x, z, targetMat)
                        table.insert(self.highlights, node)
                    elseif not unit then
                        local node = self:_createHighlightPlane(x, z, mat)
                        table.insert(self.highlights, node)
                    end
                end
            end
        end
    end

    ---高亮单个格子（黄色选中）
    ---@param gx number
    ---@param gz number
    function self:showSelectedTile(gx, gz)
        local mat = CreateMaterial(1.0, 0.9, 0.2, 0.45)
        local node = self:_createHighlightPlane(gx, gz, mat)
        table.insert(self.highlights, node)
    end

    -- ========================================================
    -- AoE 预览
    -- ========================================================

    ---清除 AoE 预览高亮
    function self:clearAoEPreview()
        for _, node in ipairs(self.aoePreview) do
            if node then node:Remove() end
        end
        self.aoePreview = {}
        self.aoePreviewHash = ""
    end

    --- 构建预览哈希（用于跳过相同预览的重建）
    local function buildPreviewHash(shapeParams)
        return string.format("%s_%d_%d_%d_%d_%s_%s_%s",
            shapeParams.shape or "?",
            shapeParams.cx or 0, shapeParams.cz or 0,
            shapeParams.tx or 0, shapeParams.tz or 0,
            tostring(shapeParams.radius or ""),
            tostring(shapeParams.length or ""),
            tostring(shapeParams.sideLength or ""))
    end

    ---显示 AoE 效果预览（橙色半透明，独立于射程高亮）
    ---@param centerX number 鼠标悬停/中心格 X
    ---@param centerZ number 鼠标悬停/中心格 Z
    ---@param radiusOrParams number|table 半径或 shapeParams
    ---@return boolean
    function self:showAoEPreview(centerX, centerZ, radiusOrParams)
        local shapeParams
        if type(radiusOrParams) == "table" then
            shapeParams = radiusOrParams
        else
            shapeParams = {
                shape = "sphere",
                cx = centerX,
                cz = centerZ,
                radius = radiusOrParams or 4,
            }
        end

        AoEShapes.SetBounds(self.gridData.cols, self.gridData.rows)

        local hash = buildPreviewHash(shapeParams)
        if hash == self.aoePreviewHash then
            return true
        end

        self:clearAoEPreview()
        self.aoePreviewHash = hash

        local tiles = AoEShapes.GetAffectedTiles(shapeParams)
        local gd = self.gridData

        local aoeMat = CreateMaterial(1.0, 0.55, 0.1, 0.35)
        local hitMat = CreateMaterial(1.0, 0.2, 0.0, 0.55)

        for _, tile in ipairs(tiles) do
            local x, z = tile.x, tile.z
            local unit = gd:getUnitAt(x, z)
            local mat = (unit and unit.isAlive) and hitMat or aoeMat
            local node = self:_createHighlightPlane(x, z, mat)
            table.insert(self.aoePreview, node)
        end
        return true
    end

    ---高亮 AoE 效果区域（橙色，直接高亮，非预览）
    ---@param centerX number
    ---@param centerZ number
    ---@param radius number
    function self:showAoERange(centerX, centerZ, radius)
        local aoeMat = CreateMaterial(1.0, 0.6, 0.1, 0.40)
        local gd = self.gridData
        for x = 1, gd.cols do
            for z = 1, gd.rows do
                if GridData.inRange(centerX, centerZ, x, z, radius) then
                    local node = self:_createHighlightPlane(x, z, aoeMat)
                    table.insert(self.highlights, node)
                end
            end
        end
    end

    -- ========================================================
    -- 清理
    -- ========================================================

    ---销毁所有渲染节点
    function self:destroy()
        self:clearHighlights()
        self:clearAoEPreview()
        for _, node in ipairs(self.decorNodes) do
            if node then node:Remove() end
        end
        self.decorNodes = {}
        for x = 1, self.gridData.cols do
            if self.tileNodes[x] then
                for z = 1, self.gridData.rows do
                    if self.tileNodes[x][z] then
                        self.tileNodes[x][z]:Remove()
                    end
                end
            end
        end
        self.tileNodes = {}
    end

    return self
end

return GridRenderer
