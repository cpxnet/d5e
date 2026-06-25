-- ============================================================================
-- BattleSelectScreen.lua — 选择遭遇界面
-- 关联文档: docs/2.designer/07_选择遭遇.md
-- 功能: 以卡片列表展示所有遭遇，点击整卡进入队伍选择
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local Theme = require("screens.Theme")
local MapDataStore = require("battle.data.MapDataStore")

local C = Theme.C
local BattleSelectScreen = {}

-- ============================================================================
-- 遭遇卡片
-- ============================================================================

--- 构建单个遭遇卡片（整卡可点击）
-- 关联文档: 07_选择遭遇.md §5.3.2 遭遇条目卡片
---@param encId string
---@param enc table
---@param maps table
---@return table UI 节点
local function CreateEncounterCard(encId, enc, maps)
    -- v2: recommendedPlayers + enemyWaves；v1: playerParty + enemyParty
    local playerCount = enc.recommendedPlayers
        or (enc.playerParty and #enc.playerParty or 0)
    local enemyCount = 0
    if enc.enemyWaves then
        for _, wave in ipairs(enc.enemyWaves) do
            for _, m in ipairs(wave.monsters or {}) do
                enemyCount = enemyCount + (m.count or 1)
            end
        end
    elseif enc.enemyParty then
        enemyCount = #enc.enemyParty
    end
    local map = enc.mapId and maps[enc.mapId]
    local mapName = (map and map.name) or "地图缺失"

    return UI.Panel {
        width = "100%",
        backgroundColor = C.BG_MID,
        borderRadius = 6,
        borderWidth = 1,
        borderColor = C.BORDER,
        padding = 16,
        marginBottom = 8,
        cursor = "pointer",
        onClick = function(self)
            SM.switchTo("PartySelect", { encounterId = encId })
        end,
        children = {
            -- 第一行：遭遇名（左）+ N vs M（右）
            UI.Panel {
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                marginBottom = 6,
                children = {
                    UI.Label {
                        text = enc.name or encId,
                        fontSize = 18,
                        fontColor = C.GOLD,
                    },
                    UI.Label {
                        text = string.format("%d vs %d", playerCount, enemyCount),
                        fontSize = 14,
                        fontColor = C.TEXT_DIM,
                    },
                },
            },
            -- 第二行：遭遇简述
            UI.Label {
                text = enc.description or "",
                fontSize = 12,
                fontColor = C.TEXT_DIM,
                marginBottom = 6,
            },
            -- 第三行：地图名
            UI.Label {
                text = "地图: " .. mapName,
                fontSize = 11,
                fontColor = C.TEXT_DIM,
            },
        },
    }
end

-- ============================================================================
-- 构建完整画面
-- ============================================================================

local function buildScreen()
    local encounters = MapDataStore.GetEncounters()
    local maps = MapDataStore.GetMaps()

    -- 收集并排序遭遇 ID
    local encIds = {}
    for id, _ in pairs(encounters) do
        encIds[#encIds + 1] = id
    end
    table.sort(encIds)

    -- 构建卡片列表
    local cards = {}
    for _, id in ipairs(encIds) do
        cards[#cards + 1] = CreateEncounterCard(id, encounters[id], maps)
    end

    -- 空列表提示
    if #cards == 0 then
        cards[1] = UI.Panel {
            width = "100%",
            padding = 40,
            alignItems = "center",
            children = {
                UI.Label {
                    text = "暂无可用遭遇，请在关卡编辑器中创建",
                    fontSize = 14,
                    fontColor = C.TEXT_DIM,
                },
            },
        }
    end

    local root = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = C.BG_DARK,
        children = {
            -- 关联文档: 07_选择遭遇.md §5.3.1 顶部状态条
            Theme.TopBar("选择遭遇", "Hub"),

            -- 遭遇列表（可滚动）
            UI.ScrollView {
                flexGrow = 1,
                flexBasis = 0,
                padding = 20,
                paddingLeft = 40,
                paddingRight = 40,
                children = cards,
            },
        },
    }

    UI.SetRoot(root, true)
    print("[BattleSelectScreen] 选择遭遇画面已加载")
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function BattleSelectScreen.Init(params)
    SM.restoreBackgroundViewport()

    -- 关联文档: 07_选择遭遇.md §6.3 异常处理 — 数据加载
    if MapDataStore.IsLoaded() then
        buildScreen()
    else
        local loadingRoot = UI.Panel {
            width = "100%", height = "100%",
            backgroundColor = C.BG_DARK,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "加载中...", fontSize = 16, fontColor = C.GOLD },
            },
        }
        UI.SetRoot(loadingRoot, true)

        MapDataStore.Load(function()
            buildScreen()
        end)
    end
end

function BattleSelectScreen.Shutdown()
    print("[BattleSelectScreen] 选择遭遇画面已卸载")
end

return BattleSelectScreen
