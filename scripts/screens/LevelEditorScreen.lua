-- ============================================================================
-- LevelEditorScreen.lua — 地图 & 遭遇编辑器
-- 支持：地图网格编辑（地形/出生点/特殊地块）、遭遇配置（阵容/规则）
-- 兼容现有 maps.lua / encounters.lua 数据格式
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local MapDataStore = require("battle.data.MapDataStore")
local characters = require("battle.data.characters")

-- 运行时引用（指向与 maps.lua / encounters.lua 相同的内存 table）
local maps = MapDataStore.GetMaps()
local encounters = MapDataStore.GetEncounters()

local LevelEditorScreen = {}

-- ============================================================================
-- 主题色 (BG3 暗色)
-- ============================================================================
local C = {
    BG_DARK    = {18, 14, 22, 255},
    BG_MID     = {30, 25, 38, 240},
    BG_LIGHT   = {45, 38, 55, 220},
    BORDER     = {65, 55, 80, 200},
    GOLD       = {220, 185, 100, 255},
    TEXT       = {230, 225, 215, 255},
    TEXT_DIM   = {160, 155, 145, 200},
    ACCENT     = {80, 140, 220, 255},
    DANGER     = {200, 60, 60, 255},
    SUCCESS    = {80, 180, 80, 255},
    PLAYER_BG  = {35, 65, 110, 220},
    ENEMY_BG   = {110, 35, 35, 220},
    TAB_ACTIVE = {80, 140, 220, 255},
    TAB_INACTIVE = {65, 55, 80, 200},
    -- 地形颜色
    TERRAIN_NORMAL    = {60, 55, 70, 255},
    TERRAIN_DIFFICULT = {120, 100, 40, 255},
    TERRAIN_VOID      = {0, 0, 0, 0},          -- 空：完全透明
    TERRAIN_VOID_BORDER = {40, 35, 50, 60},    -- 空：极淡边框
    -- 出生点颜色
    SPAWN_PLAYER = {60, 120, 220, 255},
    SPAWN_ENEMY  = {220, 60, 60, 255},
    -- 特殊地块
    SPECIAL_TILE = {60, 160, 80, 255},
    -- 工具选中
    TOOL_ACTIVE  = {120, 180, 255, 255},
}

-- ============================================================================
-- 状态
-- ============================================================================
local state_ = {
    tab = "maps",             -- "maps" | "encounters"
    -- 地图编辑
    selectedMapId = nil,      -- 当前选中的 mapId
    editingMap = nil,         -- 正在编辑的地图数据（深拷贝）
    tool = "terrain_normal",  -- 当前工具
    isPainting = false,       -- 是否正在拖拽绘制
    -- 遭遇编辑
    selectedEncId = nil,
    editingEnc = nil,         -- 正在编辑的遭遇数据（深拷贝）
    -- 验证
    saveErrors = nil,         -- string[]|nil 保存时的验证错误
}

-- ============================================================================
-- 工具类
-- ============================================================================

--- 深拷贝 table
local function deepCopy(orig)
    if type(orig) ~= "table" then return orig end
    local copy = {}
    for k, v in pairs(orig) do
        copy[k] = deepCopy(v)
    end
    return copy
end

--- 生成唯一ID
local function generateId(prefix, registry)
    local i = 1
    while true do
        local id = string.format("%s_%03d", prefix, i)
        if not registry[id] then return id end
        i = i + 1
    end
end

--- 获取有序ID列表
local function getSortedKeys(tbl)
    local keys = {}
    for k in pairs(tbl) do
        table.insert(keys, k)
    end
    table.sort(keys)
    return keys
end

--- 获取地形类型
local function getTerrainAt(mapData, x, y)
    if not mapData.terrain then return "normal" end
    local key = x .. "," .. y
    return mapData.terrain[key] or "normal"
end

--- 设置地形类型
local function setTerrainAt(mapData, x, y, terrainType)
    if not mapData.terrain then mapData.terrain = {} end
    local key = x .. "," .. y
    if terrainType == "normal" then
        mapData.terrain[key] = nil
    else
        mapData.terrain[key] = terrainType
    end
end

--- 查找出生点索引
local function findSpawnIndex(spawns, x, y)
    for i, sp in ipairs(spawns) do
        if sp.x == x and sp.y == y then return i end
    end
    return nil
end

--- 查找特殊地块索引
local function findSpecialTileIndex(tiles, x, y)
    for i, t in ipairs(tiles) do
        if t.x == x and t.y == y then return i end
    end
    return nil
end

--- 移除越界的出生点和特殊地块
local function trimOutOfBounds(mapData)
    local cols = mapData.cols or 10
    local rows = mapData.rows or 14
    -- 出生点
    for _, key in ipairs({"playerSpawns", "enemySpawns"}) do
        local filtered = {}
        for _, sp in ipairs(mapData[key] or {}) do
            if sp.x >= 0 and sp.x < cols and sp.y >= 0 and sp.y < rows then
                table.insert(filtered, sp)
            end
        end
        mapData[key] = filtered
    end
    -- 特殊地块
    if mapData.environment and mapData.environment.specialTiles then
        local filtered = {}
        for _, t in ipairs(mapData.environment.specialTiles) do
            if t.x >= 0 and t.x < cols and t.y >= 0 and t.y < rows then
                table.insert(filtered, t)
            end
        end
        mapData.environment.specialTiles = filtered
    end
    -- 地形
    if mapData.terrain then
        local newTerrain = {}
        for key, val in pairs(mapData.terrain) do
            local x, y = key:match("(%d+),(%d+)")
            x, y = tonumber(x), tonumber(y)
            if x and y and x >= 0 and x < cols and y >= 0 and y < rows then
                newTerrain[key] = val
            end
        end
        mapData.terrain = newTerrain
    end
end

-- ============================================================================
-- 数据验证
-- ============================================================================

--- 验证地图数据完整性
---@param mapData table
---@return boolean valid, string[] errors
local function validateMap(mapData)
    if not mapData then return true, {} end
    local errors = {}
    if not mapData.name or mapData.name == "" then
        table.insert(errors, "地图名称不能为空")
    end
    if not mapData.playerSpawns or #mapData.playerSpawns == 0 then
        table.insert(errors, "至少需要 1 个玩家出生点")
    end
    if not mapData.enemySpawns or #mapData.enemySpawns == 0 then
        table.insert(errors, "至少需要 1 个敌方出生点")
    end
    return #errors == 0, errors
end

--- 验证遭遇数据完整性
---@param encData table
---@return boolean valid, string[] errors
local function validateEncounter(encData)
    if not encData then return true, {} end
    local errors = {}
    if not encData.name or encData.name == "" then
        table.insert(errors, "遭遇名称不能为空")
    end
    if not encData.mapId or encData.mapId == "" or not maps[encData.mapId] then
        table.insert(errors, "必须选择有效地图")
    end
    if not encData.playerParty or #encData.playerParty == 0 then
        table.insert(errors, "玩家阵容至少需要 1 个角色")
    end
    if not encData.enemyParty or #encData.enemyParty == 0 then
        table.insert(errors, "敌方阵容至少需要 1 个角色")
    end
    return #errors == 0, errors
end

-- ============================================================================
-- UI 构建：地图列表区
-- ============================================================================

local function rebuildUI()
    -- 前置声明, 在底部定义
end

--- 地图列表项
local function MapListItem(mapId, mapData, isSelected)
    return UI.Panel {
        width = "100%",
        backgroundColor = isSelected and C.TAB_ACTIVE or C.BG_MID,
        borderRadius = 4,
        padding = 8,
        marginBottom = 4,
        cursor = "pointer",
        onClick = function()
            state_.selectedMapId = mapId
            state_.editingMap = deepCopy(mapData)
            state_.editingMap.editorVersion = state_.editingMap.editorVersion or 1
            state_.tool = "terrain_normal"
            rebuildUI()
        end,
        children = {
            UI.Label {
                text = mapData.name or mapId,
                fontSize = 13,
                fontColor = isSelected and {255,255,255,255} or C.TEXT,
            },
            UI.Label {
                text = string.format("%d x %d", mapData.cols or 0, mapData.rows or 0),
                fontSize = 10,
                fontColor = isSelected and {200,200,200,255} or C.TEXT_DIM,
            },
        },
    }
end

--- 遭遇列表项
local function EncounterListItem(encId, encData, isSelected)
    local playerCount = encData.playerParty and #encData.playerParty or 0
    local enemyCount = encData.enemyParty and #encData.enemyParty or 0
    return UI.Panel {
        width = "100%",
        backgroundColor = isSelected and C.TAB_ACTIVE or C.BG_MID,
        borderRadius = 4,
        padding = 8,
        marginBottom = 4,
        cursor = "pointer",
        onClick = function()
            state_.selectedEncId = encId
            state_.editingEnc = deepCopy(encData)
            rebuildUI()
        end,
        children = {
            UI.Label {
                text = encData.name or encId,
                fontSize = 13,
                fontColor = isSelected and {255,255,255,255} or C.TEXT,
            },
            UI.Label {
                text = string.format("%dv%d", playerCount, enemyCount),
                fontSize = 10,
                fontColor = isSelected and {200,200,200,255} or C.TEXT_DIM,
            },
        },
    }
end

-- ============================================================================
-- 地图编辑 — 工具栏
-- ============================================================================

local TOOLS = {
    { id = "terrain_normal",   label = "普通",  group = "terrain" },
    { id = "terrain_difficult", label = "困难",  group = "terrain" },
    { id = "terrain_blocked",  label = "空", group = "terrain" },
    { id = "spawn_player",     label = "玩家出生点", group = "spawn" },
    { id = "spawn_enemy",      label = "敌方出生点", group = "spawn" },
    { id = "special_bush",     label = "灌木",  group = "special" },
    { id = "special_boulder",  label = "巨石",  group = "special" },
    { id = "special_altar",    label = "祭坛",  group = "special" },
    { id = "eraser",           label = "橡皮擦", group = "eraser" },
}

local function ToolButton(tool)
    local isActive = (state_.tool == tool.id)
    return UI.Button {
        text = tool.label,
        variant = isActive and "primary" or "secondary",
        height = 28,
        fontSize = 11,
        paddingLeft = 8,
        paddingRight = 8,
        onClick = function()
            state_.tool = tool.id
            rebuildUI()
        end,
    }
end

local function BuildToolbar()
    local terrainTools = {}
    local spawnTools = {}
    local specialTools = {}
    local eraserTools = {}

    for _, tool in ipairs(TOOLS) do
        local btn = ToolButton(tool)
        if tool.group == "terrain" then
            table.insert(terrainTools, btn)
        elseif tool.group == "spawn" then
            table.insert(spawnTools, btn)
        elseif tool.group == "special" then
            table.insert(specialTools, btn)
        else
            table.insert(eraserTools, btn)
        end
    end

    return UI.Panel {
        width = "100%",
        backgroundColor = C.BG_MID,
        borderRadius = 4,
        padding = 8,
        marginBottom = 8,
        gap = 6,
        children = {
            -- 地形行
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 4,
                children = {
                    UI.Label { text = "地形:", fontSize = 11, fontColor = C.TEXT_DIM, width = 60 },
                    table.unpack(terrainTools),
                },
            },
            -- 出生点行
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 4,
                children = {
                    UI.Label { text = "标记:", fontSize = 11, fontColor = C.TEXT_DIM, width = 60 },
                    table.unpack(spawnTools),
                },
            },
            -- 特殊地块 + 橡皮擦行
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                gap = 4,
                children = {
                    UI.Label { text = "特殊:", fontSize = 11, fontColor = C.TEXT_DIM, width = 60 },
                    specialTools[1], specialTools[2], specialTools[3],
                    UI.Panel { width = 16 },  -- 间隔
                    eraserTools[1],
                },
            },
        },
    }
end

-- ============================================================================
-- 地图编辑 — 网格画布
-- ============================================================================

--- 应用工具到格子
local function applyToolToCell(x, y)
    local m = state_.editingMap
    if not m then return end
    if x < 0 or x >= m.cols or y < 0 or y >= m.rows then return end

    local tool = state_.tool

    if tool == "terrain_normal" then
        setTerrainAt(m, x, y, "normal")
    elseif tool == "terrain_difficult" then
        setTerrainAt(m, x, y, "difficult")
    elseif tool == "terrain_blocked" then
        setTerrainAt(m, x, y, "blocked")
    elseif tool == "spawn_player" then
        if not findSpawnIndex(m.playerSpawns, x, y) then
            table.insert(m.playerSpawns, { x = x, y = y })
        end
    elseif tool == "spawn_enemy" then
        if not findSpawnIndex(m.enemySpawns, x, y) then
            table.insert(m.enemySpawns, { x = x, y = y })
        end
    elseif tool == "special_bush" then
        if not m.environment then m.environment = { specialTiles = {} } end
        if not m.environment.specialTiles then m.environment.specialTiles = {} end
        local idx = findSpecialTileIndex(m.environment.specialTiles, x, y)
        if idx then
            m.environment.specialTiles[idx] = { x = x, y = y, type = "bush", effect = "half_cover" }
        else
            table.insert(m.environment.specialTiles, { x = x, y = y, type = "bush", effect = "half_cover" })
        end
    elseif tool == "special_boulder" then
        if not m.environment then m.environment = { specialTiles = {} } end
        if not m.environment.specialTiles then m.environment.specialTiles = {} end
        local idx = findSpecialTileIndex(m.environment.specialTiles, x, y)
        if idx then
            m.environment.specialTiles[idx] = { x = x, y = y, type = "boulder", effect = "three_quarter_cover" }
        else
            table.insert(m.environment.specialTiles, { x = x, y = y, type = "boulder", effect = "three_quarter_cover" })
        end
    elseif tool == "special_altar" then
        if not m.environment then m.environment = { specialTiles = {} } end
        if not m.environment.specialTiles then m.environment.specialTiles = {} end
        local idx = findSpecialTileIndex(m.environment.specialTiles, x, y)
        if idx then
            m.environment.specialTiles[idx] = { x = x, y = y, type = "altar", effect = "dark_pulse" }
        else
            table.insert(m.environment.specialTiles, { x = x, y = y, type = "altar", effect = "dark_pulse" })
        end
    elseif tool == "eraser" then
        -- 清除出生点
        local pi = findSpawnIndex(m.playerSpawns, x, y)
        if pi then table.remove(m.playerSpawns, pi) end
        local ei = findSpawnIndex(m.enemySpawns, x, y)
        if ei then table.remove(m.enemySpawns, ei) end
        -- 清除特殊地块
        if m.environment and m.environment.specialTiles then
            local si = findSpecialTileIndex(m.environment.specialTiles, x, y)
            if si then table.remove(m.environment.specialTiles, si) end
        end
        -- 清除地形为普通
        setTerrainAt(m, x, y, "normal")
    end
end

--- 获取格子的背景色和边框色
---@return table bgColor, table|nil borderColor  (borderColor 为 nil 时用默认)
local function getCellColors(mapData, x, y)
    local terrain = getTerrainAt(mapData, x, y)
    if terrain == "difficult" then
        return C.TERRAIN_DIFFICULT, nil
    elseif terrain == "blocked" then
        return C.TERRAIN_VOID, C.TERRAIN_VOID_BORDER
    end
    return C.TERRAIN_NORMAL, nil
end

--- 获取格子的叠加层文本和颜色
local function getCellOverlay(mapData, x, y)
    -- 玩家出生点
    local pi = findSpawnIndex(mapData.playerSpawns or {}, x, y)
    if pi then
        return tostring(pi), C.SPAWN_PLAYER
    end
    -- 敌方出生点
    local ei = findSpawnIndex(mapData.enemySpawns or {}, x, y)
    if ei then
        return tostring(ei), C.SPAWN_ENEMY
    end
    -- 特殊地块
    if mapData.environment and mapData.environment.specialTiles then
        local si = findSpecialTileIndex(mapData.environment.specialTiles, x, y)
        if si then
            local tile = mapData.environment.specialTiles[si]
            local abbr = "?"
            if tile.type == "bush" then abbr = "B"
            elseif tile.type == "boulder" then abbr = "R"
            elseif tile.type == "altar" then abbr = "A"
            end
            return abbr, C.SPECIAL_TILE
        end
    end
    return nil, nil
end

--- 构建网格画布
local function BuildGridCanvas()
    local m = state_.editingMap
    if not m then
        return UI.Panel {
            flexGrow = 1,
            justifyContent = "center",
            alignItems = "center",
            children = {
                UI.Label { text = "选择一个地图开始编辑", fontSize = 14, fontColor = C.TEXT_DIM },
            },
        }
    end

    local cols = m.cols or 10
    local rows = m.rows or 14

    -- 计算格子大小：使用固定大小，让 ScrollView 处理溢出
    local cellSize = 32

    -- 构建行
    local gridRows = {}

    -- 列号标题行
    local colHeaders = { UI.Panel { width = 24, height = 20 } }  -- 左上角空白
    for x = 0, cols - 1 do
        table.insert(colHeaders, UI.Panel {
            width = cellSize,
            height = 20,
            justifyContent = "center",
            alignItems = "center",
            children = {
                UI.Label { text = tostring(x), fontSize = 9, fontColor = C.TEXT_DIM },
            },
        })
    end
    table.insert(gridRows, UI.Panel {
        flexDirection = "row",
        children = colHeaders,
    })

    -- 数据行
    for y = 0, rows - 1 do
        local rowCells = {}
        -- 行号标签
        table.insert(rowCells, UI.Panel {
            width = 24,
            height = cellSize,
            justifyContent = "center",
            alignItems = "center",
            children = {
                UI.Label { text = tostring(y), fontSize = 9, fontColor = C.TEXT_DIM },
            },
        })

        for x = 0, cols - 1 do
            local bgColor, customBorder = getCellColors(m, x, y)
            local overlayText, overlayColor = getCellOverlay(m, x, y)

            local cellChildren = {}
            if overlayText then
                table.insert(cellChildren, UI.Label {
                    text = overlayText,
                    fontSize = 10,
                    fontColor = overlayColor,
                })
            end

            -- 捕获 x, y 到闭包
            local cx, cy = x, y
            table.insert(rowCells, UI.Panel {
                width = cellSize,
                height = cellSize,
                backgroundColor = bgColor,
                borderWidth = 1,
                borderColor = customBorder or {50, 45, 60, 150},
                justifyContent = "center",
                alignItems = "center",
                cursor = "pointer",
                onPointerDown = function(event, widget)
                    state_.isPainting = true
                    applyToolToCell(cx, cy)
                    rebuildUI()
                end,
                onPointerUp = function(event, widget)
                    state_.isPainting = false
                end,
                onPointerEnter = function(event, widget)
                    if state_.isPainting then
                        applyToolToCell(cx, cy)
                        rebuildUI()
                    end
                end,
                children = cellChildren,
            })
        end

        table.insert(gridRows, UI.Panel {
            flexDirection = "row",
            children = rowCells,
        })
    end

    return UI.ScrollView {
        flexGrow = 1,
        flexBasis = 0,
        scrollX = true,
        scrollY = true,
        padding = 8,
        children = {
            UI.Panel {
                children = gridRows,
            },
        },
    }
end

-- ============================================================================
-- 地图编辑 — 属性面板
-- ============================================================================

local function BuildMapPropertyPanel()
    local m = state_.editingMap
    if not m then return UI.Panel {} end

    local lightingOptions = {
        { value = "normal", label = "正常" },
        { value = "dim", label = "昏暗" },
        { value = "dark", label = "黑暗" },
    }

    local themeOptions = {
        { value = "swamp", label = "沼泽" },
        { value = "forest", label = "森林" },
        { value = "dry", label = "干燥" },
        { value = "cave", label = "洞穴" },
        { value = "dungeon", label = "地牢" },
    }

    local env = m.environment or {}
    local currentLighting = env.lighting or "normal"
    local currentTheme = env.terrain or "dry"

    return UI.Panel {
        width = 200,
        padding = 12,
        gap = 10,
        children = {
            UI.Label { text = "地图属性", fontSize = 14, fontColor = C.GOLD, marginBottom = 4 },

            -- 名称
            UI.Label { text = "名称", fontSize = 11, fontColor = C.TEXT_DIM },
            UI.TextField {
                value = m.name or "",
                placeholder = "地图名称",
                fontSize = 12,
                onChange = function(self, val)
                    m.name = val
                    if m.environment then m.environment.name = val end
                end,
            },

            -- 列数
            UI.Label { text = "列数", fontSize = 11, fontColor = C.TEXT_DIM },
            UI.Stepper {
                value = m.cols or 10,
                min = 3, max = 50, step = 1,
                onChange = function(self, val)
                    m.cols = val
                    trimOutOfBounds(m)
                    rebuildUI()
                end,
            },

            -- 行数
            UI.Label { text = "行数", fontSize = 11, fontColor = C.TEXT_DIM },
            UI.Stepper {
                value = m.rows or 14,
                min = 3, max = 50, step = 1,
                onChange = function(self, val)
                    m.rows = val
                    trimOutOfBounds(m)
                    rebuildUI()
                end,
            },

            -- 光照
            UI.Label { text = "光照", fontSize = 11, fontColor = C.TEXT_DIM },
            UI.Dropdown {
                options = lightingOptions,
                value = currentLighting,
                fontSize = 12,
                onChange = function(self, val)
                    if not m.environment then m.environment = {} end
                    m.environment.lighting = val
                end,
            },

            -- 地形主题
            UI.Label { text = "主题", fontSize = 11, fontColor = C.TEXT_DIM },
            UI.Dropdown {
                options = themeOptions,
                value = currentTheme,
                fontSize = 12,
                onChange = function(self, val)
                    if not m.environment then m.environment = {} end
                    m.environment.terrain = val
                end,
            },

            -- 操作按钮
            UI.Panel { height = 12 },
            UI.Button {
                text = "保存地图",
                variant = "primary",
                width = "100%",
                height = 36,
                fontSize = 13,
                onClick = function()
                    if state_.selectedMapId and state_.editingMap then
                        local valid, errors = validateMap(state_.editingMap)
                        if not valid then
                            state_.saveErrors = errors
                            rebuildUI()
                            return
                        end
                        state_.saveErrors = nil
                        -- 标记为编辑器产出（坐标 0-based）
                        state_.editingMap.editorVersion = 1
                        MapDataStore.SaveMap(state_.selectedMapId, state_.editingMap, function(ok)
                            print("[LevelEditor] 地图云端保存: " .. (ok and "成功" or "失败"))
                        end)
                        state_.editingMap = deepCopy(state_.editingMap)
                        rebuildUI()
                    end
                end,
            },
            UI.Button {
                text = "取消修改",
                variant = "secondary",
                width = "100%",
                height = 32,
                fontSize = 12,
                onClick = function()
                    if state_.selectedMapId and maps[state_.selectedMapId] then
                        state_.editingMap = deepCopy(maps[state_.selectedMapId])
                        rebuildUI()
                    end
                end,
            },
            UI.Button {
                text = "删除地图",
                variant = "danger",
                width = "100%",
                height = 32,
                fontSize = 12,
                onClick = function()
                    if state_.selectedMapId then
                        -- 检查是否有遭遇引用此地图
                        local refs = {}
                        for eid, enc in pairs(encounters) do
                            if enc.mapId == state_.selectedMapId then
                                table.insert(refs, enc.name or eid)
                            end
                        end
                        if #refs > 0 then
                            print("[LevelEditor] 警告: 以下遭遇引用了此地图: " .. table.concat(refs, ", "))
                        end
                        MapDataStore.DeleteMap(state_.selectedMapId)
                        state_.selectedMapId = nil
                        state_.editingMap = nil
                        rebuildUI()
                    end
                end,
            },
        },
    }
end

-- ============================================================================
-- 地图编辑面板（工具栏 + 网格 + 属性）
-- ============================================================================

local function BuildMapEditPanel()
    if not state_.editingMap then
        return UI.Panel {
            flexGrow = 1,
            justifyContent = "center",
            alignItems = "center",
            children = {
                UI.Label { text = "从左侧列表选择或新建一个地图", fontSize = 14, fontColor = C.TEXT_DIM },
            },
        }
    end

    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        children = {
            -- 工具栏
            BuildToolbar(),
            -- 网格 + 属性
            UI.Panel {
                flexDirection = "row",
                flexGrow = 1,
                flexBasis = 0,
                children = {
                    -- 网格画布
                    BuildGridCanvas(),
                    -- 属性面板
                    BuildMapPropertyPanel(),
                },
            },
        },
    }
end

-- ============================================================================
-- 遭遇编辑 — 角色选择器
-- ============================================================================

--- 角色小卡片（遭遇编辑中的阵容卡片）
local function CharMiniCard(charId, charData, onRemove)
    local classStr = charData.class or "?"
    return UI.Panel {
        width = 120,
        backgroundColor = (charData.team == "player") and C.PLAYER_BG or C.ENEMY_BG,
        borderRadius = 4,
        padding = 8,
        children = {
            UI.Panel {
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    UI.Label {
                        text = charData.name or charId,
                        fontSize = 12,
                        fontColor = C.GOLD,
                        flexShrink = 1,
                    },
                    UI.Button {
                        text = "x",
                        variant = "danger",
                        height = 20,
                        width = 20,
                        fontSize = 10,
                        paddingLeft = 0,
                        paddingRight = 0,
                        onClick = function()
                            if onRemove then onRemove() end
                        end,
                    },
                },
            },
            UI.Label {
                text = string.format("%s Lv%d", classStr, charData.level or 0),
                fontSize = 10,
                fontColor = C.TEXT_DIM,
                marginTop = 2,
            },
        },
    }
end

--- 构建阵容编辑区
local function BuildPartyEditor(partyKey, teamFilter, label, labelColor)
    local enc = state_.editingEnc
    if not enc then return UI.Panel {} end

    local party = enc[partyKey] or {}
    local cards = {}

    for i, charId in ipairs(party) do
        local charData = characters[charId]
        if charData then
            local idx = i  -- 闭包捕获
            table.insert(cards, CharMiniCard(charId, charData, function()
                table.remove(enc[partyKey], idx)
                rebuildUI()
            end))
        else
            -- 角色不存在的警告卡片
            local idx = i
            table.insert(cards, UI.Panel {
                width = 120,
                backgroundColor = {80, 40, 40, 220},
                borderRadius = 4,
                padding = 8,
                children = {
                    UI.Label { text = charId, fontSize = 11, fontColor = C.DANGER },
                    UI.Label { text = "角色缺失", fontSize = 9, fontColor = C.TEXT_DIM },
                    UI.Button {
                        text = "移除",
                        variant = "danger",
                        height = 20,
                        fontSize = 9,
                        onClick = function()
                            table.remove(enc[partyKey], idx)
                            rebuildUI()
                        end,
                    },
                },
            })
        end
    end

    -- 添加角色按钮
    -- 收集可选角色列表
    local availableChars = {}
    for cid, cdata in pairs(characters) do
        if cdata.team == teamFilter then
            table.insert(availableChars, { id = cid, data = cdata })
        end
    end
    table.sort(availableChars, function(a, b) return a.id < b.id end)

    local addOptions = {}
    for _, c in ipairs(availableChars) do
        table.insert(addOptions, {
            value = c.id,
            label = string.format("%s (%s Lv%d)", c.data.name, c.data.class or "?", c.data.level or 0),
        })
    end

    table.insert(cards, UI.Panel {
        width = 120,
        children = {
            UI.Dropdown {
                options = addOptions,
                placeholder = "+ 添加",
                fontSize = 11,
                onChange = function(self, val)
                    if val and val ~= "" then
                        if not enc[partyKey] then enc[partyKey] = {} end
                        table.insert(enc[partyKey], val)
                        rebuildUI()
                    end
                end,
            },
        },
    })

    return UI.Panel {
        flexGrow = 1,
        flexBasis = 0,
        children = {
            UI.Label { text = label, fontSize = 13, fontColor = labelColor, marginBottom = 6 },
            UI.Panel {
                flexDirection = "row",
                flexWrap = "wrap",
                gap = 6,
                children = cards,
            },
        },
    }
end

-- ============================================================================
-- 遭遇编辑 — 特殊规则面板
-- ============================================================================

local function BuildSpecialRulesPanel()
    local enc = state_.editingEnc
    if not enc then return UI.Panel {} end

    local rules = enc.specialRules or {}
    local covenActive = rules.covenActive or false

    local ruleWidgets = {
        UI.Label { text = "特殊规则", fontSize = 13, fontColor = C.GOLD, marginBottom = 6 },
        UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            children = {
                UI.Toggle {
                    checked = covenActive,
                    onChange = function(self, checked)
                        if not enc.specialRules then enc.specialRules = {} end
                        enc.specialRules.covenActive = checked
                        rebuildUI()
                    end,
                },
                UI.Label { text = "集会模式", fontSize = 12, fontColor = C.TEXT },
            },
        },
    }

    -- 仅在集会激活时显示集会选项
    if covenActive then
        table.insert(ruleWidgets, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            marginTop = 4,
            children = {
                UI.Toggle {
                    checked = rules.covenBreakOnDeath or false,
                    onChange = function(self, checked)
                        enc.specialRules.covenBreakOnDeath = checked
                    end,
                },
                UI.Label { text = "击杀破坏集会", fontSize = 12, fontColor = C.TEXT },
            },
        })
        table.insert(ruleWidgets, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            marginTop = 4,
            children = {
                UI.Label { text = "集会DC:", fontSize = 12, fontColor = C.TEXT, width = 70 },
                UI.Stepper {
                    value = rules.covenSpellDC or 14,
                    min = 8, max = 25, step = 1,
                    onChange = function(self, val)
                        enc.specialRules.covenSpellDC = val
                    end,
                },
            },
        })
        table.insert(ruleWidgets, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            marginTop = 4,
            children = {
                UI.Label { text = "集会距离:", fontSize = 12, fontColor = C.TEXT, width = 70 },
                UI.Stepper {
                    value = rules.covenBondRange or 6,
                    min = 1, max = 20, step = 1,
                    onChange = function(self, val)
                        enc.specialRules.covenBondRange = val
                    end,
                },
            },
        })
        table.insert(ruleWidgets, UI.Panel {
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            marginTop = 4,
            children = {
                UI.Label { text = "脉冲回合:", fontSize = 12, fontColor = C.TEXT, width = 70 },
                UI.Stepper {
                    value = rules.altarPulseRound or 3,
                    min = 1, max = 10, step = 1,
                    onChange = function(self, val)
                        enc.specialRules.altarPulseRound = val
                    end,
                },
            },
        })
    end

    return UI.Panel {
        width = "100%",
        backgroundColor = C.BG_MID,
        borderRadius = 4,
        padding = 12,
        marginTop = 8,
        gap = 4,
        children = ruleWidgets,
    }
end

-- ============================================================================
-- 遭遇编辑面板
-- ============================================================================

local function BuildEncounterEditPanel()
    local enc = state_.editingEnc
    if not enc then
        return UI.Panel {
            flexGrow = 1,
            justifyContent = "center",
            alignItems = "center",
            children = {
                UI.Label { text = "从左侧列表选择或新建一个遭遇", fontSize = 14, fontColor = C.TEXT_DIM },
            },
        }
    end

    -- 地图选项
    local mapOptions = {}
    for mid, mdata in pairs(maps) do
        table.insert(mapOptions, {
            value = mid,
            label = string.format("%s (%dx%d)", mdata.name or mid, mdata.cols or 0, mdata.rows or 0),
        })
    end
    table.sort(mapOptions, function(a, b) return a.value < b.value end)

    local mapValid = enc.mapId and maps[enc.mapId]

    return UI.ScrollView {
        flexGrow = 1,
        flexBasis = 0,
        padding = 16,
        children = {
            -- 基本信息
            UI.Panel {
                width = "100%",
                backgroundColor = C.BG_MID,
                borderRadius = 4,
                padding = 12,
                gap = 8,
                marginBottom = 8,
                children = {
                    UI.Label { text = "基本信息", fontSize = 14, fontColor = C.GOLD, marginBottom = 4 },
                    -- 名称
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 8,
                        children = {
                            UI.Label { text = "名称:", fontSize = 12, fontColor = C.TEXT, width = 60 },
                            UI.Panel {
                                flexGrow = 1,
                                children = {
                                    UI.TextField {
                                        value = enc.name or "",
                                        placeholder = "遭遇名称",
                                        fontSize = 12,
                                        onChange = function(self, val)
                                            enc.name = val
                                        end,
                                    },
                                },
                            },
                        },
                    },
                    -- 描述
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 8,
                        children = {
                            UI.Label { text = "描述:", fontSize = 12, fontColor = C.TEXT, width = 60 },
                            UI.Panel {
                                flexGrow = 1,
                                children = {
                                    UI.TextField {
                                        value = enc.description or "",
                                        placeholder = "遭遇战故事描述...",
                                        fontSize = 12,
                                        onChange = function(self, val)
                                            enc.description = val
                                        end,
                                    },
                                },
                            },
                        },
                    },
                    -- 地图
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 8,
                        children = {
                            UI.Label { text = "地图:", fontSize = 12, fontColor = mapValid and C.TEXT or C.DANGER, width = 60 },
                            UI.Panel {
                                flexGrow = 1,
                                children = {
                                    UI.Dropdown {
                                        options = mapOptions,
                                        value = enc.mapId,
                                        placeholder = "选择地图...",
                                        fontSize = 12,
                                        onChange = function(self, val)
                                            enc.mapId = val
                                            rebuildUI()
                                        end,
                                    },
                                },
                            },
                        },
                    },
                },
            },

            -- 阵容配置
            UI.Panel {
                width = "100%",
                flexDirection = "row",
                gap = 12,
                marginBottom = 8,
                children = {
                    -- 玩家阵容
                    UI.Panel {
                        flexGrow = 1,
                        flexBasis = 0,
                        backgroundColor = C.BG_MID,
                        borderRadius = 4,
                        padding = 12,
                        children = {
                            BuildPartyEditor("playerParty", "player", "玩家阵容", C.ACCENT),
                        },
                    },
                    -- 敌方阵容
                    UI.Panel {
                        flexGrow = 1,
                        flexBasis = 0,
                        backgroundColor = C.BG_MID,
                        borderRadius = 4,
                        padding = 12,
                        children = {
                            BuildPartyEditor("enemyParty", "enemy", "敌方阵容", C.DANGER),
                        },
                    },
                },
            },

            -- 特殊规则
            BuildSpecialRulesPanel(),

            -- 操作栏
            UI.Panel {
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                gap = 8,
                marginTop = 16,
                children = {
                    UI.Button {
                        text = "删除遭遇",
                        variant = "danger",
                        height = 36,
                        fontSize = 13,
                        paddingLeft = 16,
                        paddingRight = 16,
                        onClick = function()
                            if state_.selectedEncId then
                                MapDataStore.DeleteEncounter(state_.selectedEncId)
                                state_.selectedEncId = nil
                                state_.editingEnc = nil
                                rebuildUI()
                            end
                        end,
                    },
                    UI.Button {
                        text = "取消修改",
                        variant = "secondary",
                        height = 36,
                        fontSize = 13,
                        paddingLeft = 16,
                        paddingRight = 16,
                        onClick = function()
                            if state_.selectedEncId and encounters[state_.selectedEncId] then
                                state_.editingEnc = deepCopy(encounters[state_.selectedEncId])
                                rebuildUI()
                            end
                        end,
                    },
                    UI.Button {
                        text = "保存遭遇",
                        variant = "primary",
                        height = 36,
                        fontSize = 13,
                        paddingLeft = 16,
                        paddingRight = 16,
                        onClick = function()
                            if state_.selectedEncId and state_.editingEnc then
                                local valid, errors = validateEncounter(state_.editingEnc)
                                if not valid then
                                    state_.saveErrors = errors
                                    rebuildUI()
                                    return
                                end
                                state_.saveErrors = nil
                                MapDataStore.SaveEncounter(state_.selectedEncId, state_.editingEnc, function(ok)
                                    print("[LevelEditor] 遭遇云端保存: " .. (ok and "成功" or "失败"))
                                end)
                                state_.editingEnc = deepCopy(state_.editingEnc)
                                rebuildUI()
                            end
                        end,
                    },
                    UI.Button {
                        text = "测试战斗 >",
                        variant = "primary",
                        height = 36,
                        fontSize = 13,
                        paddingLeft = 16,
                        paddingRight = 16,
                        onClick = function()
                            if state_.selectedEncId and state_.editingEnc then
                                local valid, errors = validateEncounter(state_.editingEnc)
                                if not valid then
                                    state_.saveErrors = errors
                                    rebuildUI()
                                    return
                                end
                                state_.saveErrors = nil
                                -- 先保存到内存+云端
                                MapDataStore.SaveEncounter(state_.selectedEncId, state_.editingEnc)
                                state_.editingEnc = deepCopy(state_.editingEnc)
                                -- 跳转战斗
                                SM.switchTo("PartySelect", { encounterId = state_.selectedEncId })
                            end
                        end,
                    },
                },
            },
        },
    }
end

-- ============================================================================
-- 主界面构建
-- ============================================================================

function rebuildUI()
    SM.restoreBackgroundViewport()

    local isMapTab = (state_.tab == "maps")

    -- 计算各 tab 页验证状态（用于圆点指示器）
    local mapEditValid = true
    if state_.editingMap then
        mapEditValid = validateMap(state_.editingMap)
    end
    local encEditValid = true
    if state_.editingEnc then
        encEditValid = validateEncounter(state_.editingEnc)
    end

    -- 圆点颜色: 有编辑项时显示红/绿, 无编辑项不显示
    -- nil = 不显示圆点（未选择编辑项）
    local mapDotColor = state_.editingMap and (mapEditValid and C.SUCCESS or C.DANGER) or nil
    local encDotColor = state_.editingEnc and (encEditValid and C.SUCCESS or C.DANGER) or nil

    -- 构建列表
    local listItems = {}
    if isMapTab then
        local mapIds = getSortedKeys(maps)
        for _, mid in ipairs(mapIds) do
            table.insert(listItems, MapListItem(mid, maps[mid], mid == state_.selectedMapId))
        end
    else
        local encIds = getSortedKeys(encounters)
        for _, eid in ipairs(encIds) do
            table.insert(listItems, EncounterListItem(eid, encounters[eid], eid == state_.selectedEncId))
        end
    end

    -- 新建按钮
    table.insert(listItems, UI.Button {
        text = isMapTab and "+ 新建地图" or "+ 新建遭遇",
        variant = "secondary",
        width = "100%",
        height = 32,
        fontSize = 12,
        marginTop = 8,
        onClick = function()
            if isMapTab then
                local newId = generateId("map", maps)
                local newMap = {
                    name = "新地图",
                    cols = 10,
                    rows = 10,
                    editorVersion = 1,  -- 标记: 编辑器产出，坐标 0-based
                    playerSpawns = {},
                    enemySpawns = {},
                    environment = {
                        name = "新地图",
                        lighting = "normal",
                        terrain = "dry",
                        specialTiles = {},
                    },
                }
                MapDataStore.SaveMap(newId, newMap)
                state_.selectedMapId = newId
                state_.editingMap = deepCopy(newMap)
                state_.tool = "terrain_normal"
            else
                local newId = generateId("enc", encounters)
                local newEnc = {
                    name = "新遭遇",
                    description = "",
                    mapId = "",
                    playerParty = {},
                    enemyParty = {},
                    specialRules = { covenActive = false },
                }
                MapDataStore.SaveEncounter(newId, newEnc)
                state_.selectedEncId = newId
                state_.editingEnc = deepCopy(newEnc)
            end
            rebuildUI()
        end,
    })

    -- 编辑区
    local editPanel
    if isMapTab then
        editPanel = BuildMapEditPanel()
    else
        editPanel = BuildEncounterEditPanel()
    end

    -- 图例（地图模式底部）
    local statusText = ""
    if isMapTab and state_.editingMap then
        local m = state_.editingMap
        local pCount = m.playerSpawns and #m.playerSpawns or 0
        local eCount = m.enemySpawns and #m.enemySpawns or 0
        local sCount = (m.environment and m.environment.specialTiles) and #m.environment.specialTiles or 0
        statusText = string.format("尺寸: %dx%d | 玩家出生点: %d | 敌方出生点: %d | 特殊地块: %d",
            m.cols or 0, m.rows or 0, pCount, eCount, sCount)
    elseif not isMapTab and state_.editingEnc then
        local enc = state_.editingEnc
        local pCount = enc.playerParty and #enc.playerParty or 0
        local eCount = enc.enemyParty and #enc.enemyParty or 0
        local mapName = "未选择"
        if enc.mapId and maps[enc.mapId] then
            mapName = maps[enc.mapId].name or enc.mapId
        end
        statusText = string.format("遭遇: %s | 阵容: %dv%d | 地图: %s",
            state_.selectedEncId or "?", pCount, eCount, mapName)
    end

    local root = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = C.BG_DARK,
        children = {
            -- 顶部导航栏
            UI.Panel {
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                padding = 10,
                paddingLeft = 16,
                paddingRight = 16,
                backgroundColor = C.BG_MID,
                borderBottomWidth = 1,
                borderColor = C.BORDER,
                children = {
                    -- 左侧: 返回 + 标题
                    UI.Panel {
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 12,
                        children = {
                            UI.Button {
                                text = "< Back",
                                variant = "secondary",
                                height = 30,
                                fontSize = 12,
                                onClick = function()
                                    SM.switchTo("Hub")
                                end,
                            },
                            UI.Label {
                                text = "Level Editor",
                                fontSize = 18,
                                fontColor = C.GOLD,
                            },
                        },
                    },
                    -- 右侧: Tab 切换（带验证圆点指示器）
                    UI.Panel {
                        flexDirection = "row",
                        gap = 4,
                        children = {
                            -- Maps tab
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                paddingLeft = 12,
                                paddingRight = 14,
                                height = 30,
                                borderRadius = 4,
                                backgroundColor = isMapTab and C.TAB_ACTIVE or C.TAB_INACTIVE,
                                cursor = "pointer",
                                onClick = function()
                                    state_.saveErrors = nil
                                    state_.tab = "maps"
                                    rebuildUI()
                                end,
                                children = (function()
                                    local ch = {}
                                    if mapDotColor then
                                        table.insert(ch, UI.Panel {
                                            width = 8, height = 8,
                                            borderRadius = 4,
                                            backgroundColor = mapDotColor,
                                        })
                                    end
                                    table.insert(ch, UI.Label {
                                        text = "Maps",
                                        fontSize = 12,
                                        fontColor = isMapTab and {255,255,255,255} or C.TEXT,
                                    })
                                    return ch
                                end)(),
                            },
                            -- Encounters tab
                            UI.Panel {
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                paddingLeft = 12,
                                paddingRight = 14,
                                height = 30,
                                borderRadius = 4,
                                backgroundColor = (not isMapTab) and C.TAB_ACTIVE or C.TAB_INACTIVE,
                                cursor = "pointer",
                                onClick = function()
                                    state_.saveErrors = nil
                                    state_.tab = "encounters"
                                    rebuildUI()
                                end,
                                children = (function()
                                    local ch = {}
                                    if encDotColor then
                                        table.insert(ch, UI.Panel {
                                            width = 8, height = 8,
                                            borderRadius = 4,
                                            backgroundColor = encDotColor,
                                        })
                                    end
                                    table.insert(ch, UI.Label {
                                        text = "Encounters",
                                        fontSize = 12,
                                        fontColor = (not isMapTab) and {255,255,255,255} or C.TEXT,
                                    })
                                    return ch
                                end)(),
                            },
                        },
                    },
                },
            },

            -- 主体 (列表 + 编辑区)
            UI.Panel {
                flexDirection = "row",
                flexGrow = 1,
                flexBasis = 0,
                children = {
                    -- 左侧列表
                    UI.Panel {
                        width = 160,
                        backgroundColor = C.BG_LIGHT,
                        borderRightWidth = 1,
                        borderColor = C.BORDER,
                        children = {
                            UI.ScrollView {
                                flexGrow = 1,
                                flexBasis = 0,
                                padding = 8,
                                children = listItems,
                            },
                        },
                    },
                    -- 右侧编辑区
                    editPanel,
                },
            },

            -- 验证错误提示条（仅在有错误时显示）
            state_.saveErrors and UI.Panel {
                width = "100%",
                backgroundColor = {80, 25, 25, 240},
                borderTopWidth = 1,
                borderColor = C.DANGER,
                paddingLeft = 16,
                paddingRight = 16,
                paddingTop = 8,
                paddingBottom = 8,
                flexDirection = "row",
                alignItems = "center",
                gap = 12,
                children = {
                    UI.Panel {
                        flexShrink = 1,
                        flexGrow = 1,
                        children = {
                            UI.Label {
                                text = "无法保存，请先完成以下必填项:",
                                fontSize = 12,
                                fontColor = C.DANGER,
                                marginBottom = 4,
                            },
                            UI.Label {
                                text = table.concat(state_.saveErrors, " | "),
                                fontSize = 11,
                                fontColor = {255, 180, 180, 255},
                            },
                        },
                    },
                    UI.Button {
                        text = "x",
                        variant = "danger",
                        width = 24, height = 24,
                        fontSize = 11,
                        paddingLeft = 0, paddingRight = 0,
                        onClick = function()
                            state_.saveErrors = nil
                            rebuildUI()
                        end,
                    },
                },
            } or nil,

            -- 底部状态栏
            UI.Panel {
                width = "100%",
                height = 28,
                backgroundColor = C.BG_MID,
                borderTopWidth = 1,
                borderColor = C.BORDER,
                justifyContent = "center",
                paddingLeft = 16,
                children = {
                    UI.Label {
                        text = statusText,
                        fontSize = 10,
                        fontColor = C.TEXT_DIM,
                    },
                },
            },
        },
    }

    UI.SetRoot(root, true)
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function LevelEditorScreen.Init(params)
    SM.restoreBackgroundViewport()

    -- 从参数恢复状态
    if params and params.tab then
        state_.tab = params.tab
    end

    --- 内部：云端数据就绪后初始化编辑器
    local function onDataReady()
        if params and params.selectedId then
            if state_.tab == "maps" then
                state_.selectedMapId = params.selectedId
                if maps[params.selectedId] then
                    state_.editingMap = deepCopy(maps[params.selectedId])
                end
            else
                state_.selectedEncId = params.selectedId
                if encounters[params.selectedId] then
                    state_.editingEnc = deepCopy(encounters[params.selectedId])
                end
            end
        end
        rebuildUI()
        print("[LevelEditorScreen] 编辑器已加载")
    end

    -- 确保 MapDataStore 已从云端加载（首次进入时触发，后续立即返回）
    if MapDataStore.IsLoaded() then
        onDataReady()
    else
        -- 显示加载提示
        local loadingRoot = UI.Panel {
            width = "100%", height = "100%",
            backgroundColor = C.BG_DARK,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "Loading editor data...", fontSize = 16, fontColor = C.GOLD },
            },
        }
        UI.SetRoot(loadingRoot, true)

        MapDataStore.Load(function()
            onDataReady()
        end)
    end
end

function LevelEditorScreen.Shutdown()
    state_.isPainting = false
    print("[LevelEditorScreen] 编辑器已卸载")
end

return LevelEditorScreen
