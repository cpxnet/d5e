-- ============================================================================
-- BattleScreen.lua — 战斗画面
-- 3D场景 + 相机 + 角色模型 + BattleUI + BattleController(新框架)
-- BattleWorld/Entity/TurnManager 驱动战斗, BC 提供兼容接口给 BattleUI
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local Grid = require("BattleGrid")
local BC = require("battle.BattleController")
local BattleUI = require("BattleUI")
local VFX = require("BattleVFX")
local FT = require("FloatingText")
local encounters = require("battle.data.encounters")
local maps = require("battle.data.maps")
require("battle.data.MapDataStore")  -- 确保内置数据已注入 maps/encounters 表
local SpawnAdapter = require("battle.SpawnAdapter")
local BccAdapter = require("battle.BccToBattleAdapter")

-- 新框架依赖
local BattleWorld = require("battle.BattleWorld")
local Entity = require("battle.Entity")
local Presentation = require("battle.presentation.Presentation")
local GridData = require("battle.grid.GridData")
local GridRenderer = require("battle.grid.GridRenderer")
local PlayerCommandSource = require("battle.input.PlayerCommandSource")
local AICommandSource = require("battle.ai.AICommandSource")
local AIControllerComp = require("battle.components.AIControllerComp")
local charDataTable = require("battle.data.characters")

--- 从新格式 characters.lua 数据创建旧格式 charData
--- 复用 BccAdapter.toOldFormat 做字段转换，补上 aiStrategy/features
---@param charId string 角色ID（如 "elven_wizard", "goblin_1"）
---@return table|nil charData 旧格式角色数据
local function CreateCharFromNewData(charId)
    local data = charDataTable[charId]
    if not data then
        print(string.format("[BattleScreen] 警告: 未知角色ID '%s'", charId))
        return nil
    end
    local charData = BccAdapter.toOldFormat(data)
    -- toOldFormat 不复制 aiStrategy，手动补上
    charData.aiStrategy = data.aiStrategy
    -- toOldFormat 的 features 走 BCC classes.lua 查找，
    -- characters.lua 的 features 已是完整对象，直接覆盖
    if data.features and #data.features > 0 then
        charData.features = data.features
    end
    -- 清除 BCC 来源标记（这不是来自角色构建器）
    charData._fromBcc = nil
    charData._bccId = nil
    return charData
end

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
local pendingWaves_ = {}  -- 延迟波次（assignWaves 产出）

-- 当前回合指示器
local turnIndicatorNode_ = nil
local turnIndicatorMat_ = nil

-- 当前遭遇战 ID
local currentEncounterId_ = nil

-- ============================================================================
-- 新框架并行层状态
-- ============================================================================
---@type table|nil BattleWorld 实例
local world_ = nil
---@type table|nil Presentation 实例
local presentation_ = nil
---@type table|nil PlayerCommandSource 实例
local playerSource_ = nil
---@type table|nil GridData 实例
local gridData_ = nil
---@type table|nil GridRenderer 实例
local gridRenderer_ = nil
---@type table<string, table> charId/name → Entity 映射
local entityMap_ = {}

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

local function CreateRogueModel(node)
    -- 轻甲身体 (深灰皮甲)
    local body = node:CreateChild("Body")
    body.position = Vector3(0, 0.45, 0)
    body.scale = Vector3(0.38, 0.9, 0.36)
    local bm = body:CreateComponent("StaticModel")
    bm:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    bm:SetMaterial(CreateMaterial(0.22, 0.20, 0.22, 1.0, 0.1, 0.55))
    bm.castShadows = true

    AddHead(node, 1.05, 0.30)

    -- 兜帽
    local hood = node:CreateChild("Hood")
    hood.position = Vector3(0, 1.18, -0.06)
    hood.scale = Vector3(0.36, 0.28, 0.32)
    local hm = hood:CreateComponent("StaticModel")
    hm:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    hm:SetMaterial(CreateMaterial(0.18, 0.16, 0.18))
    hm.castShadows = true

    -- 左手匕首
    local daggerL = node:CreateChild("DaggerL")
    daggerL.position = Vector3(-0.28, 0.38, 0.12)
    daggerL.rotation = Quaternion(-25, Vector3.FORWARD)
    daggerL.scale = Vector3(0.03, 0.45, 0.06)
    local dlm = daggerL:CreateComponent("StaticModel")
    dlm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    dlm:SetMaterial(CreateMaterial(0.60, 0.60, 0.65, 1.0, 0.7, 0.2))
    dlm.castShadows = true

    -- 右手匕首
    local daggerR = node:CreateChild("DaggerR")
    daggerR.position = Vector3(0.28, 0.38, 0.12)
    daggerR.rotation = Quaternion(25, Vector3.FORWARD)
    daggerR.scale = Vector3(0.03, 0.45, 0.06)
    local drm = daggerR:CreateComponent("StaticModel")
    drm:SetModel(cache:GetResource("Model", "Models/Box.mdl"))
    drm:SetMaterial(CreateMaterial(0.60, 0.60, 0.65, 1.0, 0.7, 0.2))
    drm.castShadows = true

    -- 腰带
    local belt = node:CreateChild("Belt")
    belt.position = Vector3(0, 0.32, 0)
    belt.scale = Vector3(0.40, 0.05, 0.38)
    local blm = belt:CreateComponent("StaticModel")
    blm:SetModel(cache:GetResource("Model", "Models/Torus.mdl"))
    blm:SetMaterial(CreateMaterial(0.35, 0.22, 0.10, 1.0, 0.15, 0.5))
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
    rogue      = CreateRogueModel,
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
    pendingWaves_ = {}

    -- 三层解耦：通过 SpawnAdapter 分配出生点
    local map = maps[enc.mapId]
    if not map then
        print(string.format("[BattleScreen] 错误: 未找到地图 '%s'", enc.mapId or "nil"))
        return
    end

    -- 自定义队伍: 构建 BCC 查找表 + 玩家 ID 列表
    local bccLookup = {}
    local playerCharIds = {}

    if customParty and #customParty > 0 then
        for _, tmpl in ipairs(customParty) do
            local key = tmpl._bccId or tmpl.name
            bccLookup[key] = tmpl
            playerCharIds[#playerCharIds + 1] = key
        end
        print(string.format("[BattleScreen] 使用自定义队伍: %d 人", #customParty))
    elseif enc.playerParty then
        -- v1 兼容：直接使用 playerParty
        for _, cid in ipairs(enc.playerParty) do
            playerCharIds[#playerCharIds + 1] = cid
        end
    end

    -- 使用波次分配器（自动处理 v1/v2 格式）
    local result = SpawnAdapter.assignWaves(enc, map, playerCharIds)

    -- 创建玩家角色
    for _, placement in ipairs(result.playerPlacements) do
        local charData
        local bccTemplate = bccLookup[placement.charId]
        if bccTemplate then
            charData = BccAdapter.toOldFormat(bccTemplate)
        else
            charData = CreateCharFromNewData(placement.charId)
        end

        if charData then
            charData.startX = placement.x + 1
            charData.startY = placement.y + 1
            CreateCharacterNode(charData, scene_)
            -- 放置到网格: 设置 gridX/gridZ、注册占位、设置 3D 节点位置
            Grid.PlaceUnit(charData, charData.startX, charData.startY)
            table.insert(playerChars_, charData)
        end
    end

    -- 创建初始敌方角色（round 0 波次）
    for _, placement in ipairs(result.initialEnemyPlacements) do
        local charData = CreateCharFromNewData(placement.charId)
        if charData then
            charData.startX = placement.x + 1
            charData.startY = placement.y + 1
            CreateCharacterNode(charData, scene_)
            -- 放置到网格: 设置 gridX/gridZ、注册占位、设置 3D 节点位置
            Grid.PlaceUnit(charData, charData.startX, charData.startY)
            table.insert(enemyChars_, charData)
        end
    end

    -- 保存延迟波次供运行时刷怪使用
    pendingWaves_ = result.pendingWaves or {}

    print(string.format("[BattleScreen] 角色创建完成: %d 位冒险者, %d 位初始敌人, %d 个延迟波次 (地图: %s)",
        #playerChars_, #result.initialEnemyPlacements, #pendingWaves_, map.name))
end

--- 运行时刷怪：波次触发时调用此函数创建 3D 模型
---@param charId string 角色模板 ID
---@param gx number Grid X (1-based)
---@param gz number Grid Z (1-based)
---@return table|nil charData 创建的角色数据
function BattleScreen.SpawnEnemyRuntime(charId, gx, gz)
    if not scene_ then return nil end
    local charData = CreateCharFromNewData(charId)
    if not charData then
        print(string.format("[BattleScreen] 警告: 运行时刷怪失败, 未知角色 '%s'", charId))
        return nil
    end
    charData.startX = gx
    charData.startY = gz
    CreateCharacterNode(charData, scene_)
    Grid.PlaceUnit(charData, gx, gz)
    table.insert(enemyChars_, charData)

    -- 注册到新框架并行层（world_ 已初始化时）
    if world_ then
        local data = charDataTable[charId]
        local entity = Entity.fromTemplate({
            name   = data and data.name or charData.name,
            team   = "enemy",
            hpMax  = data and data.hpMax or (charData.maxHP or 10),
            ac     = data and data.ac or (charData.ac or 10),
            speed  = data and data.speed or (charData.speed or 6),
            startX = gx,
            startY = gz,
            attributes        = data and data.attributes or { 10, 10, 10, 10, 10, 10 },
            proficiencyBonus  = data and data.proficiencyBonus or 2,
            attackBonus       = data and data.attackBonus or 0,
            damageDice        = data and data.damageDice,
            saveProficiencies = data and data.saveProficiencies or {},
            spellSlots        = data and data.spellSlots,
            weaponMasteries   = data and data.weaponMasteries or {},
            passiveTags       = data and data.passiveTags or {},
        })
        entity.node = charData.node

        -- AI 控制器
        local strategyId = (data and data.aiStrategy) or charData.aiStrategy or "goblin"
        entity:addComponent(AIControllerComp.new(strategyId))

        -- 注册到 BattleWorld
        world_:addEntity(entity)
        entityMap_[charData.name] = entity
        charData._entity = entity

        -- 加入先攻顺序（本轮末行动）
        world_.turnManager:addToOrder(entity)

        -- 更新 BMS 角色列表 + 回合条 UI
        table.insert(BC.characters, charData)
        table.insert(BC.turnOrder, charData)
        if BC.onTurnOrderUpdate then
            BC.onTurnOrderUpdate(BC.turnOrder, BC.currentTurnIndex)
        end

        print(string.format("[BattleScreen] 运行时刷怪: %s 注册新框架 (gx=%d, gz=%d)",
            charData.name, gx, gz))
    end

    return charData
end

--- 检查并触发下一个待发波次（当当前波敌人全灭时由 world_.onWaveCleared 回调调用）
--- @return boolean true=已刷出新敌人（战斗继续），false=无更多波次（可结束战斗）
local function _trySpawnNextWave()
    if #pendingWaves_ == 0 then
        return false
    end

    local wave = table.remove(pendingWaves_, 1)
    local count = 0

    for _, placement in ipairs(wave.placements or {}) do
        local spawned = BattleScreen.SpawnEnemyRuntime(placement.charId, placement.x, placement.y)
        if spawned then count = count + 1 end
    end

    if count > 0 then
        BC.Log(string.format("=== 增援抵达！%d 名敌人从侧翼涌入！===", count))
        print(string.format("[BattleScreen] 波次触发完成: 刷出 %d 个敌人，剩余 %d 波",
            count, #pendingWaves_))
        return true
    else
        -- 本波刷怪失败，继续尝试下一波
        print("[BattleScreen] 警告: 本波刷怪失败，尝试下一波")
        return _trySpawnNextWave()
    end
end

-- ============================================================================
-- AoE 预览
-- ============================================================================

local function UpdateAoEPreview()
    if BC.state ~= BC.STATE.CHOOSE_TARGET then
        if Grid.aoePreviewGX ~= -1 then
            Grid.ClearAoEPreview()
        end
        return
    end

    local spell = BC.selectedSpell
    if not spell or spell.type ~= "aoe_save" then
        if Grid.aoePreviewGX ~= -1 then
            Grid.ClearAoEPreview()
        end
        return
    end

    local c = BC.currentCharacter

    -- 施法者中心 AOE (雷鸣波/发散): 固定以施法者为中心显示预览
    if spell.casterCentered then
        local shapeParams = BC.BuildAoEShapeParams(spell, c.gridX, c.gridZ, c.gridX, c.gridZ)
        Grid.ShowAoEPreview(c.gridX, c.gridZ, shapeParams)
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

    -- 锥形/线形: 从施法者出发(range=0), 鼠标位置仅决定方向, 不检查射程
    local isCasterOrigin = (spell.aoeShape == "cone" or spell.aoeShape == "line")

    if not isCasterOrigin then
        if not Grid.InRange(c.gridX, c.gridZ, gx, gz, spell.range) then
            Grid.ClearAoEPreview()
            return
        end
    end

    -- 构建形状参数: 锥形/线形需要施法者→鼠标方向, 球形/柱形以鼠标为中心
    local shapeParams = BC.BuildAoEShapeParams(spell, c.gridX, c.gridZ, gx, gz)
    if isCasterOrigin then
        Grid.ShowAoEPreview(c.gridX, c.gridZ, shapeParams)
    else
        Grid.ShowAoEPreview(gx, gz, shapeParams)
    end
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

    -- 右键旋转：围绕当前 focus 点旋转 yaw/pitch，不改变 focus 和 distance
    if input:GetMouseButtonDown(MOUSEB_RIGHT) then
        if not isOrbiting_ then
            isOrbiting_ = true
            orbitStartMouseX_ = input.mousePosition.x
            orbitStartMouseY_ = input.mousePosition.y
            orbitStartYaw_ = cameraYaw_
            orbitStartPitch_ = cameraAngle_
            -- 取消自动平移目标，避免干扰
            cameraTargetFocusX_ = nil
            cameraTargetFocusZ_ = nil
        else
            local dmx = input.mousePosition.x - orbitStartMouseX_
            local dmy = input.mousePosition.y - orbitStartMouseY_
            cameraYaw_ = orbitStartYaw_ + dmx * orbitSensitivity_
            cameraAngle_ = orbitStartPitch_ + dmy * orbitSensitivity_
            cameraAngle_ = math.max(cameraMinPitch_, math.min(cameraMaxPitch_, cameraAngle_))
            UpdateCameraPosition()
        end
    else
        if isOrbiting_ then
            isOrbiting_ = false
        end
    end

    -- orbit 期间跳过所有其他相机位置更新
    if not isOrbiting_ then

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

    end -- not isOrbiting_

    -- 滚轮缩放
    local wheel = input.mouseMoveWheel
    if wheel ~= 0 then
        local newFOV = camera_.fov - wheel * cameraZoomSpeed_ * camera_.fov
        camera_.fov = math.max(cameraMinFOV_, math.min(cameraMaxFOV_, newFOV))
    end
end

-- ============================================================================
-- 新框架并行层初始化
-- ============================================================================

--- 从旧格式角色数据创建 Entity（兼容 Characters.lua 和 BccAdapter 输出）
---@param charData table 旧格式角色数据（含 .node）
---@return table Entity
local function OldCharToEntity(charData)
    -- 构建兼容 Entity.fromTemplate 的模板
    local template = {
        name = charData.name,
        team = charData.team or "player",
        hpMax = charData.maxHP or charData.currentHP or 10,
        ac = charData.ac or 10,
        speed = charData.speed or 6,
        startX = (charData.gridX and charData.gridX > 0) and charData.gridX or (charData.startX or 1),
        startY = (charData.gridZ and charData.gridZ > 0) and charData.gridZ or (charData.startY or 1),
        -- 六大属性
        attributes = {
            charData.str or 10, charData.dex or 10, charData.con or 10,
            charData.int or 10, charData.wis or 10, charData.cha or 10,
        },
        proficiencyBonus = charData.profBonus or charData.proficiencyBonus or 2,
        attackBonus = charData.weapons and charData.weapons[1]
            and charData.weapons[1].attackMod or 0,
        damageDice = charData.weapons and charData.weapons[1] and {
            count = charData.weapons[1].damageCount or 1,
            sides = charData.weapons[1].damageDice or 4,
            bonus = charData.weapons[1].damageMod or 0,
            type = charData.weapons[1].damageType or "钝击",
        } or nil,
        -- 施法属性
        spellcastingAbility = charData.spellcastingAbility,
        spellSaveDC = charData.spellSaveDC or 0,
        spellAttackMod = charData.spellAttackMod or 0,
        -- 豁免熟练（旧格式已有命名 key，转为索引形式）
        saveProficiencies = {},
        -- 被动标签
        passiveTags = charData.passiveTags or {},
        -- 主武器 ID
        weaponId = charData.weaponId or (charData.weapons and charData.weapons[1] and charData.weapons[1].weaponId) or nil,
        -- 武器精通列表
        weaponMasteries = charData.weaponMasteries or {},
    }

    -- 转换旧格式豁免 {str=true,...} → {[1]=true,...}
    local abilNames = { "str", "dex", "con", "int", "wis", "cha" }
    if charData.saveProficiencies then
        for idx, name in ipairs(abilNames) do
            if charData.saveProficiencies[name] then
                template.saveProficiencies[idx] = true
            end
        end
    end

    -- 法术位（旧格式已是 DnD.CreateSpellSlots 输出，取 max 重建数组）
    if charData.spellSlots and #charData.spellSlots > 0 then
        template.spellSlots = {}
        for i, slot in ipairs(charData.spellSlots) do
            if type(slot) == "table" then
                template.spellSlots[i] = slot.max or slot.current or 0
            else
                template.spellSlots[i] = slot
            end
        end
    end

    local entity = Entity.fromTemplate(template)

    -- 挂载 3D 节点（与旧框架共享同一 node）
    if charData.node then
        entity.node = charData.node
        -- 验证 metatable 代理是否生效
        local posComp = entity:position()
        if not entity.node or (posComp and not posComp.node) then
            print(string.format("[BattleScreen] WARN: OldCharToEntity node 代理异常: %s entity.node=%s posComp.node=%s",
                charData.name or "?", tostring(entity.node), tostring(posComp and posComp.node or "NIL")))
        end
    else
        print(string.format("[BattleScreen] WARN: OldCharToEntity %s: charData.node is NIL!", charData.name or "?"))
    end

    return entity
end

--- 从 characters.lua 数据表创建 Entity（用于怪物等有新格式数据的角色）
---@param charId string 角色 ID
---@param startX number
---@param startY number
---@param node Node 3D 场景节点
---@return table|nil Entity
local function CharDataToEntity(charId, startX, startY, node)
    local data = charDataTable[charId]
    if data then
        -- characters.lua 格式兼容 Entity.fromTemplate
        local entity = Entity.fromTemplate({
            name = data.name,
            team = data.team or "enemy",
            hpMax = data.hpMax or 10,
            ac = data.ac or 10,
            speed = data.speed or 6,
            startX = startX,
            startY = startY,
            attributes = data.attributes or { 10, 10, 10, 10, 10, 10 },
            proficiencyBonus = data.proficiencyBonus or 2,
            attackBonus = data.attackBonus or 0,
            damageDice = data.damageDice,
            spellcastingAbility = data.spellcastingAbility,
            spellSaveDC = data.spellSaveDC or 0,
            spellAttackMod = data.spellAttackMod or 0,
            saveProficiencies = data.saveProficiencies or {},
            spellSlots = data.spellSlots,
            weaponMasteries = data.weaponMasteries or {},
            passiveTags = data.passiveTags or {},
        })
        entity.node = node
        return entity
    end
    return nil
end

--- 初始化新框架并行层
---@param enc table 遭遇战数据
---@param map table 地图数据
---@param customParty table|nil 自定义队伍
local function InitNewFramework(enc, map, customParty)
    entityMap_ = {}

    -- 1. 创建 BattleWorld
    world_ = BattleWorld.new({ seed = os.time(), logLevel = 2 })

    -- 2. 创建 GridData（纯数据，用于寻路等逻辑）
    local mapId = enc.mapId or "swamp_altar"
    local mapData = map or maps[mapId]
    gridData_ = GridData.new(mapData.cols or 10, mapData.rows or 14)
    gridData_:initFromMapData(mapData)

    -- 3. 为每个旧格式角色创建对应的 Entity, 共享 3D node
    for _, charData in ipairs(playerChars_) do
        local entity = OldCharToEntity(charData)
        world_:addEntity(entity)
        entityMap_[charData.name] = entity
        -- 双向引用：旧角色可以找到对应 Entity
        charData._entity = entity
        print(string.format("[NewFramework] 玩家 Entity: %s (gx=%d, gy=%d)",
            entity.name, entity:position().gridX, entity:position().gridY))
    end

    for _, charData in ipairs(enemyChars_) do
        local entity = OldCharToEntity(charData)
        -- 挂载 AI 控制器组件（根据角色的 aiStrategy 字段）
        local strategyId = charData.aiStrategy or "default"
        local aiComp = AIControllerComp.new(strategyId)
        entity:addComponent(aiComp)
        world_:addEntity(entity)
        entityMap_[charData.name] = entity
        charData._entity = entity
        print(string.format("[NewFramework] 敌方 Entity: %s (gx=%d, gy=%d) ai=%s",
            entity.name, entity:position().gridX, entity:position().gridY, strategyId))
    end

    -- 4. 创建 PlayerCommandSource + AICommandSource 并注册
    playerSource_ = PlayerCommandSource.new()
    world_.commandInput:addSource(playerSource_)
    local aiSource = AICommandSource.new()
    world_.commandInput:addSource(aiSource)

    -- 5. 初始化 BattleWorld（先攻排序等）
    world_.combatLog = BC.Log   -- 桥接 UI 战斗日志
    world_.onWaveCleared = _trySpawnNextWave  -- 多波次触发回调
    world_:init()

    -- 6. 创建 Presentation 层（桥接 VFX/FT，动画已激活）
    presentation_ = Presentation.new(world_, {
        vfx = VFX,
        ft = FT,
        skipAnimations = false,
    })

    -- 7. GridRenderer（暂仍用旧 Grid 渲染，后续切换）
    -- gridRenderer_ = GridRenderer.new(scene_, gridData_)
    -- gridRenderer_:createTerrain()

    print(string.format("[NewFramework] BattleWorld 初始化完成: %d 个实体, 先攻顺序已排定",
        #world_.entities))
end

--- 清理新框架并行层
local function ShutdownNewFramework()
    if presentation_ then
        presentation_:destroy()
        presentation_ = nil
    end
    if gridRenderer_ then
        gridRenderer_:destroy()
        gridRenderer_ = nil
    end
    world_ = nil
    playerSource_ = nil
    gridData_ = nil
    entityMap_ = {}
end

-- ============================================================================
-- 新框架公开接口（供外部查询）
-- ============================================================================

--- 获取 BattleWorld 实例
---@return table|nil
function BattleScreen.GetWorld()
    return world_
end

--- 获取 PlayerCommandSource 实例
---@return table|nil
function BattleScreen.GetPlayerSource()
    return playerSource_
end

--- 根据旧角色名查找对应 Entity
---@param name string
---@return table|nil
function BattleScreen.GetEntity(name)
    return entityMap_[name]
end

--- 获取 GridData 实例
---@return table|nil
function BattleScreen.GetGridData()
    return gridData_
end

--- 获取 GridRenderer 实例
---@return table|nil
function BattleScreen.GetGridRenderer()
    return gridRenderer_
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

    -- ================================================================
    -- [新框架] 创建 BattleWorld + Entity, BattleController 驱动战斗
    -- ================================================================
    print(string.format("[BS·INIT] 开始初始化新框架: enc=%s mapId=%s players=%d enemies=%d",
        currentEncounterId_, enc.mapId or "?", #playerChars_, #enemyChars_))
    InitNewFramework(enc, map, customParty)
    print("[BS·INIT] InitNewFramework 完成, 开始初始化 BC")

    -- 初始化 BattleController（战斗控制器）
    BC.Init({
        world        = world_,
        playerSource = playerSource_,
        gridData     = gridData_,
        grid         = Grid,
        presentation = presentation_,
        vfx          = VFX,
        ft           = FT,
        playerChars  = playerChars_,
        enemyChars   = enemyChars_,
    })
    print("[BS·INIT] BC.Init 完成, 开始 RollAllInitiative")
    BC.RollAllInitiative()

    print(string.format("[BS·INIT] 战斗初始化完成: %s (state=%s, currentChar=%s)",
        enc.name, BC.state, BC.currentCharacter and BC.currentCharacter.name or "nil"))
end

function BattleScreen.Shutdown()
    print("[BS·SHUTDOWN] 开始卸载战斗画面")
    -- 清理战斗 UI (不调用 UI.Shutdown)
    BattleUI.ShutdownBattle()

    -- 清理 BattleController
    BC.Shutdown()

    -- 清理新框架层
    ShutdownNewFramework()

    -- 清理引用
    playerChars_ = {}
    enemyChars_ = {}
    pendingWaves_ = {}
    turnIndicatorNode_ = nil
    turnIndicatorMat_ = nil

    -- 销毁 3D 场景
    if scene_ then
        scene_:Remove()
        scene_ = nil
    end
    cameraNode_ = nil
    camera_ = nil

    print("[BS·SHUTDOWN] 战斗画面已卸载")
end

---@param dt number
function BattleScreen.Update(dt)
    if not scene_ then return end

    -- ESC 取消当前操作
    if input:GetKeyPress(KEY_ESCAPE) then
        BC.CancelAction()
    end

    UpdateCamera(dt)

    local ok, err
    ok, err = pcall(UpdateAoEPreview)
    if not ok then print("[BattleScreen] ERROR UpdateAoEPreview: " .. tostring(err)) end

    ok, err = pcall(UpdateTurnIndicator, BC.currentCharacter)
    if not ok then print("[BattleScreen] ERROR UpdateTurnIndicator: " .. tostring(err)) end

    VFX.Update(dt)
    FT.Update(dt)
    BattleUI.Update(dt)

    -- 新框架驱动: world → presentation → BC 状态机
    if world_ then
        local wOk, wErr = pcall(function() world_:update() end)
        if not wOk then
            print("[BS·UPDATE] ERROR world:update(): " .. tostring(wErr))
        end
    end
    if presentation_ then
        local pOk, pErr = pcall(function() presentation_:update(dt) end)
        if not pOk then
            print("[BS·UPDATE] ERROR presentation:update(): " .. tostring(pErr))
        end
    end
    local bOk, bErr = pcall(function() BC.Update(dt) end)
    if not bOk then
        print("[BS·UPDATE] ERROR BC.Update(): " .. tostring(bErr))
    end
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function BattleScreen.OnMouseUp(eventType, eventData)
    if not scene_ then return end

    local button = eventData["Button"]:GetInt()
    print(string.format("[BS·MOUSE] OnMouseUp button=%d state=%s", button, BC.state))
    -- 右键: 多目标模式下撤销上一个, 其他状态取消操作
    if button == MOUSEB_RIGHT then
        if BC.state == BC.STATE.CHOOSE_MULTI_TARGET then
            BC.UndoLastMultiTarget()
        else
            BC.CancelAction()
        end
        return
    end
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
        print(string.format("[BS·MOUSE] Raycast命中: world=(%.1f,%.1f,%.1f) grid=(%d,%d)",
            hitPos.x, hitPos.y, hitPos.z, gx, gz))

        if BC.state == BC.STATE.SELECT_ACTION or
           BC.state == BC.STATE.ENEMY_THINKING or
           BC.state == BC.STATE.ANIMATING then
            local unit = Grid.GetUnitAt(gx, gz)
            if unit and unit.alive then
                if BC.state ~= BC.STATE.SELECT_ACTION then
                    CenterCameraOnCharacter(unit)
                    BattleUI.RefreshCharInfo(unit)
                    BattleUI.ShowViewingHint(unit)
                    return
                else
                    if unit ~= BC.currentCharacter then
                        CenterCameraOnCharacter(unit)
                        BattleUI.RefreshCharInfo(unit)
                        BattleUI.SetViewingCharacter(unit)
                        BattleUI.ShowViewingHint(unit)
                        return
                    end
                end
            end
        end

        BC.OnTileClicked(gx, gz)
    end
end

return BattleScreen
