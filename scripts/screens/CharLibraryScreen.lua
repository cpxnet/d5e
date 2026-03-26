-- ============================================================================
-- CharLibraryScreen.lua — 角色库画面
-- 显示已保存的角色列表，支持新建、编辑、删除、复制
-- 预设角色为只读模板，仅可复制
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local SaveManager = require("charbuilder.SaveManager")

local CharLibraryScreen = {}

-- BG3 暗色主题色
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
    HP_GREEN   = {80, 180, 80, 255},
    AC_BLUE    = {100, 160, 220, 255},
    TEMPLATE   = {120, 100, 160, 255},
}

---@type table|nil
local root_ = nil
---@type table|nil
local listContainer_ = nil

-- ============================================================================
-- 角色卡片
-- ============================================================================

--- 构建单个角色卡片
---@param entry table meta entry
---@return table UI widget
local function CreateCharCard(entry)
    local isPreset = entry._preset == true
    local comp = SaveManager.LoadCharacter(entry.id)
    if not comp then return UI.Panel { height = 0 } end

    local summary = comp:getSummary()
    -- 操作按钮
    local actionButtons = {}

    -- 复制按钮（所有角色都有）
    actionButtons[#actionButtons + 1] = UI.Button {
        text = "复制",
        variant = "secondary",
        height = 32, fontSize = 13, paddingHorizontal = 12,
        onClick = function(self)
            local newComp = SaveManager.CopyCharacter(entry.id)
            if newComp then
                CharLibraryScreen.RefreshList()
            end
        end,
    }

    if not isPreset then
        -- 编辑（仅用户角色）
        actionButtons[#actionButtons + 1] = UI.Button {
            text = "编辑",
            variant = "primary",
            height = 32, fontSize = 13, paddingHorizontal = 16,
            onClick = function(self)
                SM.switchTo("CharBuilder", { charId = entry.id })
            end,
        }
        -- 删除（仅用户角色）
        actionButtons[#actionButtons + 1] = UI.Button {
            text = "删除",
            variant = "danger",
            height = 32, fontSize = 13, paddingHorizontal = 12,
            onClick = function(self)
                UI.Modal.Confirm({
                    title = "删除 " .. summary.name .. "？",
                    message = "此操作不可撤销。",
                    confirmText = "删除",
                    cancelText = "取消",
                    onConfirm = function()
                        SaveManager.DeleteCharacter(entry.id)
                        CharLibraryScreen.RefreshList()
                    end,
                })
            end,
        }
    end

    -- 名称行
    local nameChildren = {}
    if isPreset then
        nameChildren[#nameChildren + 1] = UI.Panel {
            backgroundColor = C.TEMPLATE, borderRadius = 3,
            paddingHorizontal = 6, paddingVertical = 2, marginRight = 8,
            children = {
                UI.Label { text = "模板", fontSize = 10, fontColor = {255,255,255,255} },
            },
        }
    end
    nameChildren[#nameChildren + 1] = UI.Label {
        text = summary.name,
        fontSize = 20,
        fontColor = isPreset and C.TEXT_DIM or C.GOLD,
    }

    return UI.Panel {
        width = "100%",
        backgroundColor = C.BG_MID,
        borderRadius = 6, borderWidth = 1,
        borderColor = isPreset and {80,70,100,150} or C.BORDER,
        padding = 16, marginBottom = 10,
        children = {
            -- 顶部: 名字 + 等级
            UI.Panel {
                flexDirection = "row", justifyContent = "space-between",
                alignItems = "center", marginBottom = 8,
                children = {
                    UI.Panel { flexDirection = "row", alignItems = "center", children = nameChildren },
                    UI.Label { text = string.format("Lv.%d", summary.level), fontSize = 14, fontColor = C.TEXT_DIM },
                },
            },
            -- 下部: 信息 + 按钮 (单行)
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                children = {
                    -- 左侧信息区 (撑满剩余空间)
                    UI.Panel {
                        flexDirection = "row", alignItems = "center",
                        flexGrow = 1, flexShrink = 1,
                        children = {
                            UI.Label {
                                text = summary.subtitle,
                                fontSize = 13, fontColor = C.TEXT_DIM, marginRight = 16,
                            },
                            UI.Panel {
                                flexDirection = "row", gap = 6, marginRight = 16,
                                children = (function()
                                    local labels = { "力", "敏", "体", "智", "感", "魅" }
                                    local items = {}
                                    for i = 1, 6 do
                                        local v = summary.abilities and summary.abilities[i] or 8
                                        items[#items + 1] = UI.Label {
                                            text = labels[i] .. v,
                                            fontSize = 11, fontColor = C.TEXT_DIM,
                                        }
                                    end
                                    return items
                                end)(),
                            },
                            UI.Panel {
                                flexDirection = "row", gap = 10,
                                children = {
                                    UI.Label { text = string.format("HP %d", summary.hp), fontSize = 12, fontColor = C.HP_GREEN },
                                    UI.Label { text = string.format("AC %d", summary.ac), fontSize = 12, fontColor = C.AC_BLUE },
                                },
                            },
                        },
                    },
                    -- 右侧按钮区
                    UI.Panel { flexDirection = "row", gap = 8, children = actionButtons },
                },
            },
        },
    }
end

-- ============================================================================
-- 列表刷新 (同步, 从缓存)
-- ============================================================================

function CharLibraryScreen.RefreshList()
    if not listContainer_ then return end
    listContainer_:ClearChildren()

    local characters = SaveManager.ListCharacters()

    if #characters == 0 then
        listContainer_:AddChild(UI.Panel {
            width = "100%", height = 200,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "暂无角色", fontSize = 16, fontColor = C.TEXT_DIM, marginBottom = 8 },
                UI.Label { text = "点击下方按钮创建你的第一个角色", fontSize = 13, fontColor = C.TEXT_DIM },
            },
        })
    else
        for _, entry in ipairs(characters) do
            listContainer_:AddChild(CreateCharCard(entry))
        end
    end
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function CharLibraryScreen.Init(params)
    SM.restoreBackgroundViewport()

    listContainer_ = UI.Panel { width = "100%" }

    root_ = UI.Panel {
        width = "100%", height = "100%",
        backgroundColor = C.BG_DARK,
        children = {
            -- 顶部导航栏
            UI.Panel {
                flexDirection = "row", alignItems = "center",
                padding = 12, paddingLeft = 20, paddingRight = 20,
                backgroundColor = C.BG_MID, borderBottomWidth = 1, borderColor = C.BORDER,
                children = {
                    UI.Button {
                        text = "< 返回", variant = "secondary", height = 32, fontSize = 13,
                        onClick = function(self) SM.switchTo("Hub") end,
                    },
                    UI.Label { text = "角色库", fontSize = 20, fontColor = C.GOLD, marginLeft = 16 },
                },
            },
            -- 角色列表 (可滚动)
            UI.ScrollView {
                flexGrow = 1, flexBasis = 0,
                padding = 20, paddingLeft = 40, paddingRight = 40,
                children = { listContainer_ },
            },
            -- 底部: 新建按钮
            UI.Panel {
                flexDirection = "row", justifyContent = "center",
                padding = 16, backgroundColor = C.BG_MID,
                borderTopWidth = 1, borderColor = C.BORDER,
                children = {
                    UI.Button {
                        text = "+ 新建角色", variant = "primary",
                        width = 260, height = 44, fontSize = 16,
                        onClick = function(self)
                            SM.switchTo("CharBuilder", { charId = nil })
                        end,
                    },
                },
            },
        },
    }

    UI.SetRoot(root_, true)

    -- 显示加载中, 等待 SaveManager 初始化
    listContainer_:AddChild(UI.Panel {
        width = "100%", height = 100,
        justifyContent = "center", alignItems = "center",
        children = { UI.Label { text = "加载中...", fontSize = 14, fontColor = C.TEXT_DIM } },
    })

    SaveManager.Init(function()
        CharLibraryScreen.RefreshList()
    end)

    print("[CharLibraryScreen] 角色库画面已加载")
end

function CharLibraryScreen.Shutdown()
    root_ = nil
    listContainer_ = nil
    print("[CharLibraryScreen] 角色库画面已卸载")
end

return CharLibraryScreen
