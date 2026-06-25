-- ============================================================================
-- CharLibraryScreen.lua — 角色库画面
-- 显示已保存的角色列表，支持新建、编辑、删除、复制
-- 预设角色为只读模板，仅可复制
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local SaveManager = require("charbuilder.SaveManager")
local Classes = require("charbuilder.data.classes")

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
--- 当前弹出升级选择的角色ID（nil=无弹出）
---@type string|nil
local upgradeTarget_ = nil
--- 弹出面板挂载在root上的引用
---@type table|nil
local popupWidget_ = nil
--- 点击空白关闭弹框的遮罩
---@type table|nil
local backdrop_ = nil

--- 职业图标映射
local CLASS_ICONS = {
    fighter = "⚔",
    wizard  = "🔮",
    cleric  = "✝",
    rogue   = "🗡",
}

--- 关闭弹出面板和遮罩（不重建列表）
local function CloseUpgradePopup()
    upgradeTarget_ = nil
    if popupWidget_ and root_ then
        root_:RemoveChild(popupWidget_)
        popupWidget_ = nil
    end
    if backdrop_ and root_ then
        root_:RemoveChild(backdrop_)
        backdrop_ = nil
    end
end

-- ============================================================================
-- 角色卡片
-- ============================================================================

--- 在 root_ 上显示升级职业弹出面板（absolute 定位，始终在最上层）
---@param charId string
---@param comp table BCC instance
---@param anchorBtn table 触发弹出的按钮 widget（用于获取屏幕位置）
local function ShowUpgradePopup(charId, comp, anchorBtn)
    -- 清理旧弹出和遮罩
    CloseUpgradePopup()
    upgradeTarget_ = charId

    -- 添加全屏遮罩
    backdrop_ = UI.Panel {
        position = "absolute",
        top = 0, left = 0,
        width = "100%", height = "100%",
        cursor = "pointer",
        onClick = function(self)
            CloseUpgradePopup()
        end,
    }
    root_:AddChild(backdrop_)

    local upgrades = comp:getAvailableUpgradeClasses()
    local items = {}
    for _, info in ipairs(upgrades) do
        local icon = CLASS_ICONS[info.classId] or "◆"
        local label
        if info.isNew then
            label = string.format("%s %s (新→1)", icon, info.classData.name)
        else
            label = string.format("%s %s (%d→%d)", icon, info.classData.name,
                info.currentLevel, info.newLevel)
        end
        items[#items + 1] = UI.Panel {
            width = "100%",
            paddingTop = 8, paddingBottom = 8,
            paddingLeft = 14, paddingRight = 14,
            backgroundColor = C.BG_MID,
            borderBottomWidth = 1, borderColor = C.BORDER,
            cursor = "pointer",
            onClick = function(self)
                upgradeTarget_ = nil
                CharLibraryScreen.RefreshList()
                SM.switchTo("LevelUp", {
                    charId = charId,
                    classId = info.classId,
                    newClassLevel = info.newLevel,
                    isNewClass = info.isNew,
                })
            end,
            children = {
                UI.Label { text = label, fontSize = 14, fontColor = C.TEXT },
            },
        }
    end

    -- 空列表兜底
    if #items == 0 then
        items[1] = UI.Panel {
            width = "100%", padding = 12, alignItems = "center",
            children = { UI.Label { text = "已达等级上限", fontSize = 12, fontColor = C.TEXT_DIM } },
        }
    end

    -- 计算锚点位置（基于按钮的屏幕坐标，考虑 ScrollView 滚动偏移）
    local hitLayout = anchorBtn:GetAbsoluteLayoutForHitTest()
    local ax, ay, ah = hitLayout.x, hitLayout.y, hitLayout.h
    local _, rootH = root_:GetComputedSize()

    local popupW = 200
    local popupMaxH = 260
    local popupX = ax
    -- 按按钮中心点在屏幕上/下半部分决定弹框方向
    local btnCenterY = ay + ah * 0.5
    local expandDown = btnCenterY < rootH * 0.5

    popupWidget_ = UI.Panel {
        position = "absolute",
        left = popupX,
        -- 上半屏：top 锚定按钮下方，向下展开
        -- 下半屏：bottom 锚定按钮上方，向上生长
        top = expandDown and (ay + ah + 2) or nil,
        bottom = (not expandDown) and (rootH - ay + 2) or nil,
        width = popupW,
        maxHeight = popupMaxH,
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        borderWidth = 1,
        borderColor = C.GOLD,
        overflow = "hidden",
        onClick = function(self) end, -- 阻止穿透
        children = {
            UI.ScrollView {
                maxHeight = popupMaxH,
                children = items,
            },
        },
    }

    -- 添加到 root_ 最后 → 渲染在最上层
    root_:AddChild(popupWidget_)
end

--- 构建单个角色卡片
---@param entry table meta entry
---@param cardIndex number 卡片在列表中的序号 (1-based)
---@param totalCards number 卡片总数
---@return table UI widget
local function CreateCharCard(entry, cardIndex, totalCards)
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
                upgradeTarget_ = nil
                CharLibraryScreen.RefreshList()
            end
        end,
    }

    if not isPreset then
        -- 升级（等级 < 5 时显示）
        if summary.level < 5 then
            actionButtons[#actionButtons + 1] = UI.Button {
                text = "升级",
                variant = "primary",
                height = 32, fontSize = 13, paddingHorizontal = 16,
                backgroundColor = {60, 140, 60, 255},
                onClick = function(self)
                    if upgradeTarget_ == entry.id then
                        CloseUpgradePopup()
                    else
                        -- 直接弹出面板（挂在 root_ 上），不重建列表
                        ShowUpgradePopup(entry.id, comp, self)
                    end
                end,
            }
        end
        -- 角色信息（所有角色可用）
        actionButtons[#actionButtons + 1] = UI.Button {
            text = "角色信息",
            variant = "secondary",
            height = 32, fontSize = 13, paddingHorizontal = 12,
            backgroundColor = {60, 90, 140, 255},
            onClick = function(self)
                SM.switchTo("CharInfo", { charId = entry.id })
            end,
        }
        -- 编辑（仅用户角色）
        actionButtons[#actionButtons + 1] = UI.Button {
            text = "编辑",
            variant = "secondary",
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
                        upgradeTarget_ = nil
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
                    UI.Label { text = string.format("%d级", summary.level), fontSize = 14, fontColor = C.TEXT_DIM },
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
                                    UI.Label { text = string.format("生命值 %d", summary.hp), fontSize = 12, fontColor = C.HP_GREEN },
                                    UI.Label { text = string.format("护甲 %d", summary.ac), fontSize = 12, fontColor = C.AC_BLUE },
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
    if not listContainer_ or not root_ then return end
    listContainer_:ClearChildren()

    -- 列表重建时，清理可能残留的弹出面板和遮罩
    CloseUpgradePopup()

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
        local total = #characters
        for i, entry in ipairs(characters) do
            listContainer_:AddChild(CreateCharCard(entry, i, total))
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
                onScroll = function(self, sx, sy)
                    if upgradeTarget_ then
                        CloseUpgradePopup()
                    end
                end,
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
    upgradeTarget_ = nil
    popupWidget_ = nil
    backdrop_ = nil
    print("[CharLibraryScreen] 角色库画面已卸载")
end

return CharLibraryScreen
