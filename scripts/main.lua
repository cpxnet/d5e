-- ============================================================================
-- main.lua — DnD 5e Battle System 入口
-- UI 初始化 + ScreenManager 画面导航
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")

-- 注册所有画面
local HubScreen          = require("screens.HubScreen")
local BattleSelectScreen = require("screens.BattleSelectScreen")
local PartySelectScreen  = require("screens.PartySelectScreen")
local BattleScreen       = require("screens.BattleScreen")
local LevelEditorScreen  = require("screens.LevelEditorScreen")
local CharLibraryScreen  = require("screens.CharLibraryScreen")
local CharBuilderScreen  = require("screens.CharBuilderScreen")
local LevelUpScreen      = require("screens.LevelUpScreen")
local SpellManageScreen  = require("screens.SpellManageScreen")
local CharInfoScreen     = require("screens.CharInfoScreen")

SM.register("Hub",          HubScreen)
SM.register("BattleSelect", BattleSelectScreen)
SM.register("PartySelect",  PartySelectScreen)
SM.register("Battle",       BattleScreen)
SM.register("LevelEditor",  LevelEditorScreen)
SM.register("CharLibrary",  CharLibraryScreen)
SM.register("CharBuilder",  CharBuilderScreen)
SM.register("LevelUp",      LevelUpScreen)
SM.register("SpellManage",  SpellManageScreen)
SM.register("CharInfo",     CharInfoScreen)

-- ============================================================================
-- 生命周期
-- ============================================================================

function Start()
    math.randomseed(os.time())
    graphics.windowTitle = "DnD 5e Battle System"

    -- UI 系统全局初始化 (仅调用一次)
    UI.Init({
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/MiSans-Regular.ttf",
            } },
            { family = "fantasy", weights = {
                normal = "Fonts/EnglishTowne.ttf",
            } },
        },
        scale = UI.Scale.DEFAULT,
    })

    -- 创建背景场景 (非战斗画面使用的黑色背景)
    CreateBackgroundScene()

    -- 订阅全局事件
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("MouseButtonUp", "HandleMouseUp")

    -- 进入主界面
    SM.switchTo("Hub")

    print("=== DnD 5e Battle System 启动 ===")
end

function Stop()
    SM.switchTo(nil) -- 关闭当前画面
    UI.Shutdown()
end

-- ============================================================================
-- 背景场景 (纯黑, 用于非战斗画面)
-- ============================================================================

function CreateBackgroundScene()
    local bgScene = Scene()
    bgScene:CreateComponent("Octree")

    local zoneNode = bgScene:CreateChild("Zone")
    local zone = zoneNode:CreateComponent("Zone")
    zone.boundingBox = BoundingBox(Vector3(-100, -100, -100), Vector3(100, 100, 100))
    zone.ambientColor = Color(0.05, 0.04, 0.06)
    zone.fogColor = Color(0.05, 0.04, 0.06, 1.0)

    local camNode = bgScene:CreateChild("Camera")
    camNode.position = Vector3(0, 5, -10)
    camNode:LookAt(Vector3(0, 0, 0), Vector3.UP)
    local cam = camNode:CreateComponent("Camera")
    cam.fov = 45.0

    local viewport = Viewport:new(bgScene, cam)
    renderer:SetViewport(0, viewport)
    renderer.hdrRendering = true

    -- 存储到 ScreenManager 供画面切换时恢复
    SM.bgScene = bgScene
    SM.bgCamera = cam
end

-- ============================================================================
-- 全局事件 → ScreenManager 转发
-- ============================================================================

---@param eventType string
---@param eventData UpdateEventData
function HandleUpdate(eventType, eventData)
    local dt = eventData["TimeStep"]:GetFloat()
    SM.update(dt)
end

---@param eventType string
---@param eventData MouseButtonUpEventData
function HandleMouseUp(eventType, eventData)
    SM.onMouseUp(eventType, eventData)
end
