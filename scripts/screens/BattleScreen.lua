-- ============================================================================
-- BattleScreen.lua — 战斗画面
-- 包装现有战斗逻辑: 3D场景 + 相机 + 角色模型 + BattleUI + BattleManager
-- 从 main.lua 提取, 封装为 Init/Shutdown 生命周期
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local Grid = require("BattleGrid")
local BM = require("BattleManager")
local BattleUI = require("BattleUI")
local VFX = require("BattleVFX")
local Chars = require("Characters")
local FT = require("FloatingText")
local encounters = require("battle.data.encounters")
local maps = require("battle.data.maps")
require("battle.data.MapDataStore")  -- 确保内置数据已注入 maps/encounters 表
local SpawnAdapter = require("battle.SpawnAdapter")
local BccAdapter = require("battle.BccToBattleAdapter")

local BattleScreen = {}

-- ============================================================================
-- 模块状态 (Init 时创建, Shutdown 时清理)
-- ============================================================================
---@type Scene|nil
local scene_ = nil
---@type Node|nil
local cameraNode_ = nil
---@type Camera|nil
local camera_ = nil

-- 相机控制参数
local cameraPanSpeed_ = 12.0
local cameraZoomSpeed_ = 0.0015
local cameraMinFOV_ = 20.0
local cameraMaxFOV_ = 70.0
local cameraAngle_ = 45.0
local cameraYaw_ = 180.0
local cameraMinPitch_ = 15.0
local cameraMaxPitch_ = 85.0

-- 相机平滑移动
local cameraFocusX_ = nil
local cameraFocusZ_ = nil
local cameraTargetFocusX_ = nil
local cameraTargetFocusZ_ = nil
local cameraMoveSpeed_ = 8.0
local cameraDistance_ = 18.0

-- 左键拖拽平移
local isDragging_ = false
local dragDidMove_ = false
local dragStartWorldX_ = 0
local dragStartWorldZ_ = 0
local DRAG_THRESHOLD_ = 4
local dragStartMouseX_ = 0
local dragStartMouseY_ = 0

-- 右键环绕旋转
local isOrbiting_ = false
local orbitStartMouseX_ = 0
local orbitStartMouseY_ = 0
local orbitStartYaw_ = 0
local orbitStartPitch_ = 0
local orbitSensitivity_ = 0.3
local orbitPivotX_ = 0
local orbitPivotZ_ = 0
local orbitPivotDist_ = 0

-- 角色列表
local playerChars_ = {}
local enemyChars_ = {}

-- 当前回合指示器
local turnIndicatorNode_ = nil
local turnIndicatorMat_ = nil

-- 当前遭遇战 ID
local currentEncounterId_ = nil

-- ============================================================================
-- 材质工具
-- ============================================================================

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
    roughness = roughness or 0.7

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

---@return Material
local function CreateGlowMaterial(r, g, b, er, eg, eb)
    local mat = CreateMaterial(r, g, b, 1.0, 0.0, 0.2)
    mat:SetShaderParameter("MatEmissiveColor", Variant(Color(er or r * 0.5, eg or g * 0.5, eb or b * 0.5)))
    return mat
end

-- ============================================================================
-- 人形基础
-- ============================================================================

local SKIN_COLOR = {0.85, 0.72, 0.60}

local function AddHead(parent, yPos, scale, skinR, skinG, skinB)
    local head = parent:CreateChild("Head")
    head.position = Vector3(0, yPos, 0)
    head.scale = Vector3(scale, scale, scale)
    local m = head:CreateComponent("StaticModel")
    m:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    m:SetMaterial(CreateMaterial(skinR or SKIN_COLOR[1], skinG or SKIN_COLOR[2], skinB or SKIN_COLOR[3]))
    m.castShadows = true
    return head
end

local function AddTeamIndicator(node, team)
    local indicator = node:CreateChild("TeamIndicator")
    indicator.position = Vector3(0, 0.02, 0)
    indicator.scale = Vector3(0.6, 0.04, 0.6)
    local m = indicator:CreateComponent("StaticModel")
    m:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    if team == "player" then
        m:SetMaterial(CreateMaterial(0.2, 0.5, 1.0, 0.8))
    else
        m:SetMaterial(CreateMaterial(1.0, 0.2, 0.2, 0.8))
    end
end

-- ============================================================================
-- 角色模型工厂
-- ============================================================================

local function CreateWizardModel(node)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.45, 0)
    body.scale = Vector3(0.4, 0.9, 0.4)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.15, 0.25, 0.65))
    bm.castShadows = true

    AddHead(node, 1.05, 0.32)

    local hat = node:CreateChild("Hat")
    hat.position = Vector3(0, 1.38, 0)
    hat.scale = Vector3(0.35, 0.4, 0.35)
    local hm = hat:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    hm:SetMaterial(CreateMaterial(0.10, 0.15, 0.55))
    hm.castShadows = true

    local staff = node:CreateChild("Staff")
    staff.position = Vector3(0.3, 0.6, 0)
    staff.scale = Vector3(0.06, 1.2, 0.06)
    local sm = staff:CreateComponent("StaticModel")
    sm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    sm:SetMaterial(CreateMaterial(0.45, 0.30, 0.15))
    sm.castShadows = true

    local orb = node:CreateChild("WardOrb")
    orb.position = Vector3(0.3, 1.25, 0)
    orb.scale = Vector3(0.14, 0.14, 0.14)
    local om = orb:CreateComponent("StaticModel")
    om:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    om:SetMaterial(CreateGlowMaterial(0.3, 0.7, 1.0, 0.2, 0.5, 0.9))
end

local function CreateWarlockModel(node)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.5, 0)
    body.scale = Vector3(0.42, 1.0, 0.42)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.25, 0.12, 0.35))
    bm.castShadows = true

    AddHead(node, 1.10, 0.30, 0.82, 0.70, 0.58)

    local hood = node:CreateChild("Hood")
    hood.position = Vector3(0, 1.25, -0.05)
    hood.scale = Vector3(0.38, 0.30, 0.35)
    local hm = hood:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hm:SetMaterial(CreateMaterial(0.20, 0.08, 0.28))
    hm.castShadows = true

    local sword = node:CreateChild("PactBlade")
    sword.position = Vector3(-0.35, 0.5, 0.15)
    sword.rotation = Quaternion(15, Vector3.FORWARD)
    sword.scale = Vector3(0.05, 1.0, 0.12)
    local sm = sword:CreateComponent("StaticModel")
    sm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    sm:SetMaterial(CreateMaterial(0.50, 0.50, 0.55, 1.0, 0.8, 0.15))
    sm.castShadows = true

    local glow = node:CreateChild("HexGlow")
    glow.position = Vector3(-0.35, 1.05, 0.15)
    glow.scale = Vector3(0.08, 0.08, 0.08)
    local gm = glow:CreateComponent("StaticModel")
    gm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    gm:SetMaterial(CreateGlowMaterial(0.2, 1.0, 0.4, 0.1, 0.8, 0.3))
end

local function CreateClericModel(node)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.5, 0)
    body.scale = Vector3(0.48, 1.0, 0.48)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.80, 0.75, 0.65, 1.0, 0.4, 0.35))
    bm.castShadows = true

    AddHead(node, 1.12, 0.33)

    local crown = node:CreateChild("Crown")
    crown.position = Vector3(0, 1.32, 0)
    crown.scale = Vector3(0.30, 0.06, 0.30)
    local cm = crown:CreateComponent("StaticModel")
    cm:SetModel(cache:GetResource("Model", "Models/Torus.mdl"))
    cm:SetMaterial(CreateGlowMaterial(0.9, 0.8, 0.3, 0.6, 0.5, 0.1))

    local shield = node:CreateChild("Shield")
    shield.position = Vector3(0.35, 0.6, 0)
    shield.scale = Vector3(0.08, 0.50, 0.35)
    local shm = shield:CreateComponent("StaticModel")
    shm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    shm:SetMaterial(CreateMaterial(0.70, 0.70, 0.75, 1.0, 0.5, 0.25))
    shm.castShadows = true

    local hammer = node:CreateChild("Hammer")
    hammer.position = Vector3(-0.35, 0.65, 0.1)
    hammer.scale = Vector3(0.06, 0.9, 0.06)
    local hmm = hammer:CreateComponent("StaticModel")
    hmm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    hmm:SetMaterial(CreateMaterial(0.45, 0.35, 0.20))
    hmm.castShadows = true

    local hamHead = node:CreateChild("HammerHead")
    hamHead.position = Vector3(-0.35, 1.15, 0.1)
    hamHead.scale = Vector3(0.18, 0.14, 0.14)
    local hhm = hamHead:CreateComponent("StaticModel")
    hhm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    hhm:SetMaterial(CreateMaterial(0.65, 0.65, 0.70, 1.0, 0.6, 0.2))
end

local function CreateGreenHagModel(node)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.45, 0.05)
    body.scale = Vector3(0.42, 0.9, 0.38)
    body.rotation = Quaternion(-5, Vector3.RIGHT)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.15, 0.30, 0.10))
    bm.castShadows = true

    local head = node:CreateChild("Head")
    head.position = Vector3(0, 1.0, 0.08)
    head.scale = Vector3(0.35, 0.32, 0.30)
    local hm = head:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hm:SetMaterial(CreateMaterial(0.25, 0.45, 0.15))
    hm.castShadows = true

    local nose = node:CreateChild("Nose")
    nose.position = Vector3(0, 0.95, 0.22)
    nose.rotation = Quaternion(70, Vector3.RIGHT)
    nose.scale = Vector3(0.07, 0.18, 0.07)
    local nm = nose:CreateComponent("StaticModel")
    nm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    nm:SetMaterial(CreateMaterial(0.28, 0.50, 0.18))

    local clawL = node:CreateChild("ClawL")
    clawL.position = Vector3(-0.30, 0.35, 0.15)
    clawL.rotation = Quaternion(-30, Vector3.RIGHT)
    clawL.scale = Vector3(0.05, 0.25, 0.12)
    local clm = clawL:CreateComponent("StaticModel")
    clm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    clm:SetMaterial(CreateMaterial(0.20, 0.38, 0.12))

    local clawR = node:CreateChild("ClawR")
    clawR.position = Vector3(0.30, 0.35, 0.15)
    clawR.rotation = Quaternion(-30, Vector3.RIGHT)
    clawR.scale = Vector3(0.05, 0.25, 0.12)
    local crm = clawR:CreateComponent("StaticModel")
    crm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    crm:SetMaterial(CreateMaterial(0.20, 0.38, 0.12))
end

local function CreateSeaHagModel(node)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.40, 0)
    body.scale = Vector3(0.40, 0.80, 0.38)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.20, 0.30, 0.38, 1.0, 0.15, 0.4))
    bm.castShadows = true

    local head = node:CreateChild("Head")
    head.position = Vector3(0, 0.90, 0)
    head.scale = Vector3(0.36, 0.28, 0.30)
    local hm = head:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hm:SetMaterial(CreateMaterial(0.30, 0.38, 0.42))
    hm.castShadows = true

    local fin = node:CreateChild("DorsalFin")
    fin.position = Vector3(0, 1.05, -0.15)
    fin.scale = Vector3(0.04, 0.30, 0.20)
    local fm = fin:CreateComponent("StaticModel")
    fm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    fm:SetMaterial(CreateMaterial(0.18, 0.28, 0.35, 0.9))

    local seaweed = node:CreateChild("Seaweed")
    seaweed.position = Vector3(0, 0.70, 0)
    seaweed.scale = Vector3(0.50, 0.10, 0.50)
    local sm = seaweed:CreateComponent("StaticModel")
    sm:SetModel(cache:GetResource("Model", "Models/Torus.mdl"))
    sm:SetMaterial(CreateMaterial(0.10, 0.35, 0.15, 0.7))

    local clawL = node:CreateChild("ClawL")
    clawL.position = Vector3(-0.28, 0.30, 0.12)
    clawL.rotation = Quaternion(-25, Vector3.RIGHT)
    clawL.scale = Vector3(0.05, 0.22, 0.10)
    local clm = clawL:CreateComponent("StaticModel")
    clm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    clm:SetMaterial(CreateMaterial(0.25, 0.35, 0.40))
end

local function CreateNightHagModel(node)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.55, 0)
    body.scale = Vector3(0.45, 1.1, 0.42)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.18, 0.10, 0.22))
    bm.castShadows = true

    local head = node:CreateChild("Head")
    head.position = Vector3(0, 1.20, 0)
    head.scale = Vector3(0.34, 0.34, 0.34)
    local hm = head:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hm:SetMaterial(CreateMaterial(0.30, 0.22, 0.35))
    hm.castShadows = true

    local hornL = node:CreateChild("HornL")
    hornL.position = Vector3(-0.15, 1.42, 0)
    hornL.rotation = Quaternion(-20, Vector3.FORWARD)
    hornL.scale = Vector3(0.06, 0.22, 0.06)
    local hlm = hornL:CreateComponent("StaticModel")
    hlm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    hlm:SetMaterial(CreateMaterial(0.10, 0.05, 0.12))

    local hornR = node:CreateChild("HornR")
    hornR.position = Vector3(0.15, 1.42, 0)
    hornR.rotation = Quaternion(20, Vector3.FORWARD)
    hornR.scale = Vector3(0.06, 0.22, 0.06)
    local hrm = hornR:CreateComponent("StaticModel")
    hrm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    hrm:SetMaterial(CreateMaterial(0.10, 0.05, 0.12))

    local heartstone = node:CreateChild("Heartstone")
    heartstone.position = Vector3(0, 0.80, 0.22)
    heartstone.scale = Vector3(0.10, 0.10, 0.05)
    local hsm = heartstone:CreateComponent("StaticModel")
    hsm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hsm:SetMaterial(CreateGlowMaterial(0.6, 0.1, 0.8, 0.5, 0.05, 0.7))

    local aura = node:CreateChild("DarkAura")
    aura.position = Vector3(0, 0.05, 0)
    aura.scale = Vector3(0.70, 0.03, 0.70)
    local am = aura:CreateComponent("StaticModel")
    am:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    am:SetMaterial(CreateMaterial(0.4, 0.1, 0.5, 0.5, 0.0, 0.2))
end

local function CreateFighterModel(node)
    -- 重甲身体
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.5, 0)
    body.scale = Vector3(0.50, 1.0, 0.45)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.55, 0.55, 0.60, 1.0, 0.6, 0.25))
    bm.castShadows = true

    AddHead(node, 1.12, 0.32)

    -- 盾牌
    local shield = node:CreateChild("Shield")
    shield.position = Vector3(0.38, 0.55, 0.05)
    shield.scale = Vector3(0.08, 0.45, 0.35)
    local shm = shield:CreateComponent("StaticModel")
    shm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    shm:SetMaterial(CreateMaterial(0.45, 0.45, 0.50, 1.0, 0.5, 0.3))
    shm.castShadows = true

    -- 长剑
    local sword = node:CreateChild("Sword")
    sword.position = Vector3(-0.35, 0.55, 0.15)
    sword.rotation = Quaternion(10, Vector3.FORWARD)
    sword.scale = Vector3(0.05, 0.9, 0.10)
    local sm = sword:CreateComponent("StaticModel")
    sm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    sm:SetMaterial(CreateMaterial(0.65, 0.65, 0.70, 1.0, 0.7, 0.15))
    sm.castShadows = true
end

local function CreateGoblinModel(node)
    -- 矮小身体
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.28, 0)
    body.scale = Vector3(0.30, 0.55, 0.28)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.35, 0.30, 0.18))
    bm.castShadows = true

    -- 大头
    local head = node:CreateChild("Head")
    head.position = Vector3(0, 0.68, 0)
    head.scale = Vector3(0.28, 0.25, 0.25)
    local hm = head:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hm:SetMaterial(CreateMaterial(0.45, 0.55, 0.25))
    hm.castShadows = true

    -- 尖耳朵（左）
    local earL = node:CreateChild("EarL")
    earL.position = Vector3(-0.18, 0.72, 0)
    earL.rotation = Quaternion(30, Vector3.FORWARD)
    earL.scale = Vector3(0.04, 0.12, 0.06)
    local elm = earL:CreateComponent("StaticModel")
    elm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    elm:SetMaterial(CreateMaterial(0.42, 0.52, 0.22))

    -- 尖耳朵（右）
    local earR = node:CreateChild("EarR")
    earR.position = Vector3(0.18, 0.72, 0)
    earR.rotation = Quaternion(-30, Vector3.FORWARD)
    earR.scale = Vector3(0.04, 0.12, 0.06)
    local erm = earR:CreateComponent("StaticModel")
    erm:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    erm:SetMaterial(CreateMaterial(0.42, 0.52, 0.22))

    -- 弯刀
    local weapon = node:CreateChild("Weapon")
    weapon.position = Vector3(-0.22, 0.25, 0.10)
    weapon.rotation = Quaternion(-20, Vector3.RIGHT)
    weapon.scale = Vector3(0.03, 0.40, 0.08)
    local wm = weapon:CreateComponent("StaticModel")
    wm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    wm:SetMaterial(CreateMaterial(0.50, 0.48, 0.42, 1.0, 0.5, 0.3))
    wm.castShadows = true
end

local function CreateGoblinBossModel(node)
    CreateGoblinModel(node)
    -- 头目额外装饰: 小王冠
    local crown = node:CreateChild("Crown")
    crown.position = Vector3(0, 0.82, 0)
    crown.scale = Vector3(0.18, 0.04, 0.18)
    local cm = crown:CreateComponent("StaticModel")
    cm:SetModel(cache:GetResource("Model", "Models/Torus.mdl"))
    cm:SetMaterial(CreateGlowMaterial(0.8, 0.6, 0.1, 0.5, 0.4, 0.05))
end

-- ============================================================================
-- 模型分派表
-- ============================================================================

local MODEL_BUILDERS = {
    wizard     = CreateWizardModel,
    warlock    = CreateWarlockModel,
    cleric     = CreateClericModel,
    fighter    = CreateFighterModel,
    green_hag  = CreateGreenHagModel,
    sea_hag    = CreateSeaHagModel,
    night_hag  = CreateNightHagModel,
    goblin     = CreateGoblinModel,
    goblin_boss = CreateGoblinBossModel,
}

---创建角色3D模型节点
---@param character table
---@param sceneRef Scene
---@return Node
local function CreateCharacterNode(character, sceneRef)
    local node = sceneRef:CreateChild(character.name)

    local builder = MODEL_BUILDERS[character.color]
    if builder then
        builder(node)
    else
        local body = node:CreateChild("Body")
        body.position = Vector3(0, 0.4, 0)
        body.scale = Vector3(0.35, 0.8, 0.35)
        local bm = body:CreateComponent("StaticModel")
        bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
        bm:SetMaterial(CreateMaterial(0.5, 0.5, 0.5))
        bm.castShadows = true
    end

    AddTeamIndicator(node, character.team)
    character.node = node
    return node
end

-- ============================================================================
-- 场景创建
-- ============================================================================

-- 根据地图环境返回灯光/雾效配置
local function GetEnvironmentConfig(mapId, environment)
    local env = environment or {}
    local lighting = env.lighting or "normal"
    local terrain = env.terrain or "dry"

    if mapId == "swamp_altar" or terrain == "swamp" then
        -- 沼泽：昏暗、绿色雾气
        return {
            ambientColor = Color(0.25, 0.28, 0.22),
            fogColor     = Color(0.18, 0.22, 0.15, 1.0),
            fogStart     = 12.0,
            fogEnd       = 35.0,
        }
    elseif mapId == "forest_path" or terrain == "forest" then
        -- 森林：明亮、绿色调、远雾
        return {
            ambientColor = Color(0.35, 0.38, 0.28),
            fogColor     = Color(0.30, 0.38, 0.22, 1.0),
            fogStart     = 18.0,
            fogEnd       = 45.0,
        }
    elseif mapId == "training_ground" or terrain == "dry" then
        -- 训练场：明亮、暖色调、几乎无雾
        return {
            ambientColor = Color(0.40, 0.38, 0.32),
            fogColor     = Color(0.50, 0.48, 0.40, 1.0),
            fogStart     = 25.0,
            fogEnd       = 60.0,
        }
    else
        -- 默认
        return {
            ambientColor = Color(0.35, 0.35, 0.35),
            fogColor     = Color(0.40, 0.40, 0.40, 1.0),
            fogStart     = 20.0,
            fogEnd       = 50.0,
        }
    end
end

---@param mapId string
---@param environment table|nil  来自 maps.lua 的 environment 字段
local function CreateScene(mapId, environment)
    scene_ = Scene()
    scene_:CreateComponent("Octree")
    scene_:CreateComponent("DebugRenderer")

    local physicsWorld = scene_:CreateComponent("PhysicsWorld")
    physicsWorld:SetGravity(Vector3(0, -9.81, 0))

    local lightGroupFile = cache:GetResource("XMLFile", "LightGroup/Daytime.xml")
    local lightGroup = scene_:CreateChild("LightGroup")
    lightGroup:LoadXML(lightGroupFile:GetRoot())

    Grid.Create(scene_, mapId)

    local envCfg = GetEnvironmentConfig(mapId, environment)
    local zoneNode = scene_:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-5, -5, -5), Vector3(15, 20, 20))
    zone.ambientColor = envCfg.ambientColor
    zone.fogColor = envCfg.fogColor
    zone.fogStart = envCfg.fogStart
    zone.fogEnd = envCfg.fogEnd

    turnIndicatorNode_ = scene_:CreateChild("TurnIndicator")
    turnIndicatorNode_.scale = Vector3(0.2, 0.3, 0.2)
    turnIndicatorNode_.rotation = Quaternion(180, Vector3.FORWARD)
    local indModel = turnIndicatorNode_:CreateComponent("StaticModel")
    indModel:SetModel(cache:GetResource("Model", "Models/Cone.mdl"))
    turnIndicatorMat_ = CreateMaterial(0.2, 0.8, 0.3, 0.9, 0.0, 0.3)
    turnIndicatorMat_:SetShaderParameter("MatEmissiveColor", Variant(Color(0.2, 0.8, 0.3)))
    indModel:SetMaterial(turnIndicatorMat_)
    turnIndicatorNode_.position = Vector3(0, -10, 0)

    print("[BattleScreen] 场景创建完成")
end

-- ============================================================================
-- 回合指示器
-- ============================================================================

local function UpdateTurnIndicator(character)
    if not turnIndicatorNode_ then return end
    if not character or not character.alive or not character.node then
        turnIndicatorNode_.position = Vector3(0, -10, 0)
        return
    end

    local pos = character.node.position
    local bobY = math.sin(os.clock() * 3.0) * 0.05
    turnIndicatorNode_.position = Vector3(pos.x, 1.8 + bobY, pos.z)

    local isPlayer = (character.team == "player")
    local r, g, b = 0.2, 0.8, 0.3
    if not isPlayer then r, g, b = 1.0, 0.2, 0.2 end
    turnIndicatorMat_:SetShaderParameter("MatDiffColor", Variant(Color(r, g, b, 0.9)))
    turnIndicatorMat_:SetShaderParameter("MatEmissiveColor", Variant(Color(r * 0.8, g * 0.8, b * 0.8)))
end

-- ============================================================================
-- 相机
-- ============================================================================

local function UpdateCameraPosition()
    if not cameraFocusX_ or not cameraFocusZ_ then return end
    local pitchRad = math.rad(cameraAngle_)
    local yawRad = math.rad(cameraYaw_)

    local y = cameraDistance_ * math.sin(pitchRad)
    local horizontalDist = cameraDistance_ * math.cos(pitchRad)

    local offsetX = -horizontalDist * math.sin(yawRad)
    local offsetZ = -horizontalDist * math.cos(yawRad)

    cameraNode_.position = Vector3(cameraFocusX_ + offsetX, y, cameraFocusZ_ + offsetZ)
    cameraNode_:LookAt(Vector3(cameraFocusX_, 0, cameraFocusZ_), Vector3.UP)
end

local function SetupCamera()
    cameraNode_ = scene_:CreateChild("Camera")

    local centerX, centerZ = Grid.GetWorldCenter()
    cameraFocusX_ = centerX
    cameraFocusZ_ = centerZ

    camera_ = cameraNode_:CreateComponent("Camera")
    camera_.orthographic = false
    camera_.fov = 45.0
    camera_.nearClip = 0.5
    camera_.farClip = 200.0

    UpdateCameraPosition()

    local viewport = Viewport:new(scene_, camera_)
    renderer:SetViewport(0, viewport)
    renderer.hdrRendering = true

    print("[BattleScreen] 相机设置完成")
end

---将相机平滑移动到某角色的地面位置
---@param character table
local function CenterCameraOnCharacter(character)
    if not character or not character.node then return end
    local worldPos = character.node.position
    cameraTargetFocusX_ = worldPos.x
    cameraTargetFocusZ_ = worldPos.z
end

-- 暴露给全局 (BattleUI 回调需要)
function BattleScreen.CenterCameraOnCharacter(character)
    CenterCameraOnCharacter(character)
end

---射线与 Y=0 地面平面求交
---@param screenX number
---@param screenY number
---@return number|nil, number|nil
local function ScreenToGroundPoint(screenX, screenY)
    local physW = graphics:GetWidth()
    local physH = graphics:GetHeight()
    local nx = screenX / physW
    local ny = screenY / physH
    local ray = camera_:GetScreenRay(nx, ny)
    local dirY = ray.direction.y
    if math.abs(dirY) < 1e-6 then return nil, nil end
    local t = -ray.origin.y / dirY
    if t < 0 then return nil, nil end
    local hitX = ray.origin.x + t * ray.direction.x
    local hitZ = ray.origin.z + t * ray.direction.z
    return hitX, hitZ
end

-- ============================================================================
-- 角色创建
-- ============================================================================

---@param enc table 遭遇战数据
---@param customParty table|nil BCC toBattleTemplate() 输出数组（可选）
local function CreateCharacterModels(enc, customParty)
    playerChars_ = {}
    enemyChars_ = {}

    -- 三层解耦：通过 SpawnAdapter 分配出生点
    local map = maps[enc.mapId]
    if not map then
        print(string.format("[BattleScreen] 错误: 未找到地图 '%s'", enc.mapId or "nil"))
        return
    end

    -- 自定义队伍: 覆盖 encounter 的 playerParty, 构建 BCC 查找表
    local effectiveEnc = enc
    local bccLookup = {}

    if customParty and #customParty > 0 then
        local customIds = {}
        for _, tmpl in ipairs(customParty) do
            local key = tmpl._bccId or tmpl.name
            bccLookup[key] = tmpl
            customIds[#customIds + 1] = key
        end
        effectiveEnc = {
            playerParty = customIds,
            enemyParty = enc.enemyParty,
            mapId = enc.mapId,
        }
        print(string.format("[BattleScreen] 使用自定义队伍: %d 人", #customParty))
    end

    local result = SpawnAdapter.assign(effectiveEnc, map)

    -- 创建玩家角色
    for _, placement in ipairs(result.playerPlacements) do
        local charData
        local bccTemplate = bccLookup[placement.charId]
        if bccTemplate then
            -- BCC 存档角色 → 通过适配器转换为旧格式
            charData = BccAdapter.toOldFormat(bccTemplate)
        else
            -- 传统角色工厂
            charData = Chars.CreateByCharId(placement.charId)
        end

        if charData then
            -- 地图数据统一使用 0-based 坐标，Grid 使用 1-based，需 +1
            charData.startX = placement.x + 1
            charData.startY = placement.y + 1
            CreateCharacterNode(charData, scene_)
            table.insert(playerChars_, charData)
        end
    end

    -- 创建敌方角色（始终使用传统工厂）
    for _, placement in ipairs(result.enemyPlacements) do
        local charData = Chars.CreateByCharId(placement.charId)
        if charData then
            -- 地图数据统一使用 0-based 坐标，Grid 使用 1-based，需 +1
            charData.startX = placement.x + 1
            charData.startY = placement.y + 1
            CreateCharacterNode(charData, scene_)
            table.insert(enemyChars_, charData)
        end
    end

    print(string.format("[BattleScreen] 角色创建完成: %d 位冒险者, %d 位敌人 (地图: %s)",
        #playerChars_, #enemyChars_, map.name))
end

-- ============================================================================
-- AoE 预览
-- ============================================================================

local function UpdateAoEPreview()
    if BM.state ~= BM.STATE.CHOOSE_TARGET then
        if Grid.aoePreviewGX ~= -1 then
            Grid.ClearAoEPreview()
        end
        return
    end

    local spell = BM.selectedSpell
    if not spell or spell.type ~= "aoe_save" then
        if Grid.aoePreviewGX ~= -1 then
            Grid.ClearAoEPreview()
        end
        return
    end

    if UI.IsPointerOverUI() then return end

    local mousePos = input.mousePosition
    local physW = graphics:GetWidth()
    local physH = graphics:GetHeight()
    local nx = mousePos.x / physW
    local ny = mousePos.y / physH
    local ray = camera_:GetScreenRay(nx, ny)
    local physicsWorld = scene_:GetComponent("PhysicsWorld")
    local result = physicsWorld:RaycastSingle(ray, 100.0, 1)

    if result.body == nil then
        Grid.ClearAoEPreview()
        return
    end

    local hitPos = result.position
    local gx, gz = Grid.WorldToGrid(hitPos)

    local c = BM.currentCharacter
    if not Grid.InRange(c.gridX, c.gridZ, gx, gz, spell.range) then
        Grid.ClearAoEPreview()
        return
    end

    local aoeRadius = spell.aoeRadius or 4
    Grid.ShowAoEPreview(gx, gz, aoeRadius)
end

-- ============================================================================
-- 相机控制: WASD + 滚轮 + 拖拽 + 环绕
-- ============================================================================

---@param dt number
local function UpdateCamera(dt)
    -- 左键/中键拖拽平移
    if input:GetMouseButtonDown(MOUSEB_LEFT) or input:GetMouseButtonDown(MOUSEB_MIDDLE) then
        if UI.IsPointerOverUI() then
            -- UI 上不拖拽
        elseif not isDragging_ then
            isDragging_ = true
            dragDidMove_ = false
            dragStartMouseX_ = input.mousePosition.x
            dragStartMouseY_ = input.mousePosition.y
            local wx, wz = ScreenToGroundPoint(dragStartMouseX_, dragStartMouseY_)
            if wx then
                dragStartWorldX_ = wx
                dragStartWorldZ_ = wz
            else
                dragStartWorldX_ = cameraFocusX_
                dragStartWorldZ_ = cameraFocusZ_
            end
            cameraTargetFocusX_ = nil
            cameraTargetFocusZ_ = nil
        else
            local dmx = input.mousePosition.x - dragStartMouseX_
            local dmy = input.mousePosition.y - dragStartMouseY_
            if not dragDidMove_ then
                if math.abs(dmx) > DRAG_THRESHOLD_ or math.abs(dmy) > DRAG_THRESHOLD_ then
                    dragDidMove_ = true
                end
            end

            if dragDidMove_ then
                local curWX, curWZ = ScreenToGroundPoint(input.mousePosition.x, input.mousePosition.y)
                if curWX then
                    local deltaX = dragStartWorldX_ - curWX
                    local deltaZ = dragStartWorldZ_ - curWZ
                    cameraFocusX_ = cameraFocusX_ + deltaX
                    cameraFocusZ_ = cameraFocusZ_ + deltaZ
                    UpdateCameraPosition()
                end
            end
        end
    else
        isDragging_ = false
    end

    -- 右键环绕旋转
    if input:GetMouseButtonDown(MOUSEB_RIGHT) then
        if not isOrbiting_ then
            isOrbiting_ = true
            orbitStartMouseX_ = input.mousePosition.x
            orbitStartMouseY_ = input.mousePosition.y

            local px, pz = ScreenToGroundPoint(input.mousePosition.x, input.mousePosition.y)
            if px then
                orbitPivotX_ = px
                orbitPivotZ_ = pz
            else
                orbitPivotX_ = cameraFocusX_
                orbitPivotZ_ = cameraFocusZ_
            end

            local camPos = cameraNode_.position
            local dx = camPos.x - orbitPivotX_
            local dy = camPos.y
            local dz = camPos.z - orbitPivotZ_
            orbitPivotDist_ = math.sqrt(dx * dx + dy * dy + dz * dz)
            if orbitPivotDist_ < 0.1 then orbitPivotDist_ = cameraDistance_ end

            local horizDist = math.sqrt(dx * dx + dz * dz)
            orbitStartPitch_ = math.deg(math.atan(dy, horizDist))
            if horizDist > 0.01 then
                orbitStartYaw_ = math.deg(math.atan(-dx, -dz))
            else
                orbitStartYaw_ = cameraYaw_
            end
        else
            local dmx = input.mousePosition.x - orbitStartMouseX_
            local dmy = input.mousePosition.y - orbitStartMouseY_
            local newYaw = orbitStartYaw_ + dmx * orbitSensitivity_
            local newPitch = orbitStartPitch_ + dmy * orbitSensitivity_
            newPitch = math.max(cameraMinPitch_, math.min(cameraMaxPitch_, newPitch))

            local pitchRad = math.rad(newPitch)
            local yawRad = math.rad(newYaw)
            local y = orbitPivotDist_ * math.sin(pitchRad)
            local hDist = orbitPivotDist_ * math.cos(pitchRad)
            local offX = -hDist * math.sin(yawRad)
            local offZ = -hDist * math.cos(yawRad)

            cameraNode_.position = Vector3(orbitPivotX_ + offX, y, orbitPivotZ_ + offZ)
            cameraNode_:LookAt(Vector3(orbitPivotX_, 0, orbitPivotZ_), Vector3.UP)

            cameraYaw_ = newYaw
            cameraAngle_ = newPitch
            cameraDistance_ = orbitPivotDist_
            cameraFocusX_ = orbitPivotX_
            cameraFocusZ_ = orbitPivotZ_
        end
    else
        isOrbiting_ = false
    end

    -- WASD / 方向键平移
    local moveX = 0
    local moveZ = 0

    if input:GetKeyDown(KEY_W) or input:GetKeyDown(KEY_UP) then moveZ = moveZ + 1 end
    if input:GetKeyDown(KEY_S) or input:GetKeyDown(KEY_DOWN) then moveZ = moveZ - 1 end
    if input:GetKeyDown(KEY_A) or input:GetKeyDown(KEY_LEFT) then moveX = moveX - 1 end
    if input:GetKeyDown(KEY_D) or input:GetKeyDown(KEY_RIGHT) then moveX = moveX + 1 end

    if moveX ~= 0 or moveZ ~= 0 then
        cameraTargetFocusX_ = nil
        cameraTargetFocusZ_ = nil
        local speed = cameraPanSpeed_ * dt
        local yawRad = math.rad(cameraYaw_)
        local cosY = math.cos(yawRad)
        local sinY = math.sin(yawRad)
        local worldMoveX = (moveX * cosY - moveZ * sinY) * speed
        local worldMoveZ = (moveX * sinY + moveZ * cosY) * speed
        cameraFocusX_ = cameraFocusX_ + worldMoveX
        cameraFocusZ_ = cameraFocusZ_ + worldMoveZ
        UpdateCameraPosition()
    end

    -- 平滑自动移动
    if cameraTargetFocusX_ and cameraTargetFocusZ_ then
        local dx = cameraTargetFocusX_ - cameraFocusX_
        local dz = cameraTargetFocusZ_ - cameraFocusZ_
        local dist = math.sqrt(dx * dx + dz * dz)
        if dist < 0.05 then
            cameraFocusX_ = cameraTargetFocusX_
            cameraFocusZ_ = cameraTargetFocusZ_
            cameraTargetFocusX_ = nil
            cameraTargetFocusZ_ = nil
        else
            local t = math.min(1.0, cameraMoveSpeed_ * dt)
            cameraFocusX_ = cameraFocusX_ + dx * t
            cameraFocusZ_ = cameraFocusZ_ + dz * t
        end
        UpdateCameraPosition()
    end

    -- 滚轮缩放
    local wheel = input.mouseMoveWheel
    if wheel ~= 0 then
        local newFOV = camera_.fov - wheel * cameraZoomSpeed_ * camera_.fov
        camera_.fov = math.max(cameraMinFOV_, math.min(cameraMaxFOV_, newFOV))
    end
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function BattleScreen.Init(params)
    math.randomseed(os.time())

    currentEncounterId_ = params and params.encounterId or "hag_coven"
    local enc = encounters[currentEncounterId_]
    if not enc then
        print("[BattleScreen] 错误: 未找到遭遇战 " .. currentEncounterId_)
        SM.switchTo("Hub")
        return
    end

    -- 重置相机状态
    cameraAngle_ = 45.0
    cameraYaw_ = 180.0
    cameraDistance_ = 18.0
    isDragging_ = false
    isOrbiting_ = false

    -- 获取地图数据，传递给场景创建
    local map = maps[enc.mapId]
    local environment = map and map.environment or nil

    -- 自定义队伍（从 PartySelectScreen 传入的 BCC 模板）
    local customParty = params and params.customParty or nil

    -- 创建 3D 场景（传入 mapId 和环境配置）
    CreateScene(enc.mapId, environment)
    SetupCamera()
    CreateCharacterModels(enc, customParty)

    -- 初始化战斗 UI (不含 UI.Init, 由 main.lua 负责)
    BattleUI.CreateBattle()

    -- 初始化 VFX 和浮动文本
    VFX.Init(scene_)
    FT.Init(camera_)

    -- 初始化战斗管理器
    BM.Init(playerChars_, enemyChars_, enc.specialRules)
    BM.RollAllInitiative()

    print(string.format("[BattleScreen] 战斗开始: %s", enc.name))
end

function BattleScreen.Shutdown()
    -- 清理战斗 UI (不调用 UI.Shutdown)
    BattleUI.ShutdownBattle()

    -- 清理引用
    playerChars_ = {}
    enemyChars_ = {}
    turnIndicatorNode_ = nil
    turnIndicatorMat_ = nil

    -- 销毁 3D 场景
    if scene_ then
        scene_:Remove()
        scene_ = nil
    end
    cameraNode_ = nil
    camera_ = nil

    print("[BattleScreen] 战斗画面已卸载")
end

---@param dt number
function BattleScreen.Update(dt)
    if not scene_ then return end

    UpdateCamera(dt)
    UpdateAoEPreview()
    UpdateTurnIndicator(BM.currentCharacter)
    VFX.Update(dt)
    FT.Update(dt)
    BM.UpdateAI(dt)
    BattleUI.Update(dt)
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function BattleScreen.OnMouseUp(eventType, eventData)
    if not scene_ then return end

    local button = eventData["Button"]:GetInt()
    if button ~= MOUSEB_LEFT then return end

    if dragDidMove_ then return end

    if UI.IsPointerOverUI() then return end

    local mousePos = input.mousePosition
    local physW = graphics:GetWidth()
    local physH = graphics:GetHeight()

    local nx = mousePos.x / physW
    local ny = mousePos.y / physH

    local ray = camera_:GetScreenRay(nx, ny)
    local physicsWorld = scene_:GetComponent("PhysicsWorld")

    local result = physicsWorld:RaycastSingle(ray, 100.0, 1)

    if result.body ~= nil then
        local hitPos = result.position
        local gx, gz = Grid.WorldToGrid(hitPos)

        if BM.state == BM.STATE.SELECT_ACTION or
           BM.state == BM.STATE.ENEMY_THINKING or
           BM.state == BM.STATE.ANIMATING then
            local unit = Grid.GetUnitAt(gx, gz)
            if unit and unit.alive then
                if BM.state ~= BM.STATE.SELECT_ACTION then
                    CenterCameraOnCharacter(unit)
                    BattleUI.RefreshCharInfo(unit)
                    BattleUI.ShowViewingHint(unit)
                    return
                else
                    if unit ~= BM.currentCharacter then
                        CenterCameraOnCharacter(unit)
                        BattleUI.RefreshCharInfo(unit)
                        BattleUI.SetViewingCharacter(unit)
                        BattleUI.ShowViewingHint(unit)
                        return
                    end
                end
            end
        end

        BM.OnTileClicked(gx, gz)
    end
end

return BattleScreen
