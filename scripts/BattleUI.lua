-- ============================================================================
-- BattleUI.lua — 战斗 UI (BG3 风格重构版)
-- 顶部行动条 + 右侧战斗日志抽屉 + 底部BG3角色面板
-- ============================================================================

local UI = require("urhox-libs/UI")
local BM = require("battle.BattleController")
local DnD = require("DnDRules")

local conditionTemplates = require("battle.data.condition_templates")

local BattleUI = {}

--- 相机居中辅助: 通过 BattleScreen 模块调用
---@param character table
local function CenterCameraOnCharacter(character)
    local ok, BS = pcall(require, "screens.BattleScreen")
    if ok and BS and BS.CenterCameraOnCharacter then
        BS.CenterCameraOnCharacter(character)
    end
end

-- ============================================================================
-- UI 引用
-- ============================================================================
local uiRoot_ = nil

-- 顶部栏
local turnInfoLabel_ = nil
local turnOrderPanel_ = nil
local covenLabel_ = nil

-- 底部 BG3 面板
local bottomBar_ = nil
-- 左: 角色肖像区
local portraitPanel_ = nil
local portraitNameLabel_ = nil
local portraitClassLabel_ = nil
local portraitHPLabel_ = nil
local portraitHPBar_ = nil
local portraitTempHPBar_ = nil
local portraitACLabel_ = nil
local portraitMoveLabel_ = nil
local actionColumnsPanel_ = nil  -- 行动分栏内容面板 (4区横排)
local statusPanel_ = nil

-- 法术操作栏 (替换整个操作栏)
local spellBarPanel_ = nil      -- 法术栏容器

-- 纵向弹框
local popupOverlay_ = nil       -- 全屏蒙版 (点击关闭)
local popupContent_ = nil       -- 弹框内容区 ScrollView

-- 右侧日志面板
local logContainer_ = nil    -- 整个日志面板容器 (可显隐)
local logPanel_ = nil        -- 日志条目容器
local logToggleBtn_ = nil
local logVisible_ = false    -- 日志面板是否可见

-- 法术反制 Modal
local reactionModal_ = nil
local reactionChainPanel_ = nil
local reactionActionsPanel_ = nil

-- 结果覆盖层
local resultOverlay_ = nil
local resultTextLabel_ = nil
local resultContentPanel_ = nil

-- 游戏菜单
local menuBtn_ = nil
local menuPanel_ = nil
local menuVisible_ = false

-- Toast 通知
local toastPanel_ = nil
local toastTimer_ = 0
local toastVisible_ = false

local logEntries_ = {}
local viewingCharacter_ = nil  -- 正在查看的非当前回合角色 (nil = 查看当前角色)
local MAX_LOG_ENTRIES = 80
local TURN_ORDER_SLOTS = 7  -- 行动序列条固定显示的头像槽数量

-- ============================================================================
-- 颜色常量 (BG3 深色主题)
-- ============================================================================
local C = {
    BG_DARK    = {18, 14, 22, 230},
    BG_MID     = {30, 25, 38, 220},
    BG_LIGHT   = {45, 38, 55, 200},
    BORDER     = {65, 55, 80, 200},
    GOLD       = {220, 185, 100, 255},
    TEXT       = {230, 225, 215, 255},
    TEXT_DIM   = {160, 155, 145, 200},
    TEXT_MUTED = {120, 115, 105, 160},
    HP_GREEN   = {80, 200, 80, 255},
    HP_YELLOW  = {220, 180, 50, 255},
    HP_RED     = {220, 60, 60, 255},
    ACTION_ON  = {70, 180, 70, 255},
    BONUS_ON   = {230, 160, 50, 255},
    REACT_ON   = {80, 170, 230, 255},
    MOVE_ON    = {100, 160, 230, 255},
    OFF        = {80, 65, 65, 180},
    PLAYER_BG  = {35, 65, 110, 220},
    ENEMY_BG   = {110, 35, 35, 220},
    CURRENT_BG = {50, 110, 190, 255},
    DEAD_BG    = {50, 50, 50, 150},
    COVEN_ON   = {180, 90, 230, 255},
    COVEN_OFF  = {100, 55, 55, 160},
    LOG_BG     = {15, 12, 20, 240},
    -- 日志颜色
    LOG_ATTACK = {230, 225, 215, 230},   -- 白色 - 攻击/命中
    LOG_DAMAGE = {220, 80, 80, 230},     -- 红色 - 伤害/击败
    LOG_HEAL   = {80, 200, 100, 230},    -- 绿色 - 治疗/恢复
    LOG_SPELL  = {180, 130, 230, 230},   -- 紫色 - 法术/施法
    LOG_SYSTEM = {160, 155, 145, 200},   -- 灰色 - 系统/回合信息
    LOG_SAVE   = {100, 180, 230, 220},   -- 蓝色 - 豁免/检定
    LOG_CRIT   = {255, 215, 0, 240},     -- 金色 - 暴击
}

-- ============================================================================
-- 辅助
-- ============================================================================

local function ReplaceChildren(container, children)
    container:ClearChildren()
    for _, child in ipairs(children) do
        container:AddChild(child)
    end
end

---创建一个带 Tooltip 的按钮
---@param text string
---@param tooltip string|nil
---@param variant string
---@param onClick function
---@param opts table|nil
local function ActionButton(text, tooltip, variant, onClick, opts)
    opts = opts or {}
    local btn = UI.Button {
        text = text,
        variant = variant or "secondary",
        height = opts.height or 34,
        fontSize = opts.fontSize or 11,
        disabled = opts.disabled or false,
        fontColor = opts.fontColor,
        onClick = function(self) onClick() end,
    }
    if tooltip and tooltip ~= "" then
        return UI.Tooltip {
            content = tooltip,
            position = "top",
            delay = 1.0,
            maxWidth = 280,
            children = { btn },
        }
    end
    return btn
end

-- ============================================================================
-- 初始化
-- ============================================================================

function BattleUI.Create()
    UI.Init({
        fonts = {
            { family = "sans", weights = {
                normal = "Fonts/MiSans-Regular.ttf",
            } }
        },
        scale = UI.Scale.DEFAULT,
    })

    BattleUI.BuildUI()
    BattleUI._SetupCallbacks()

    print("[UI] BG3 风格战斗 UI 创建完成")
end

--- 战斗画面用: 不含 UI.Init (由 main.lua 统一初始化)
function BattleUI.CreateBattle()
    BattleUI.BuildUI()
    BattleUI._SetupCallbacks()
    print("[UI] 战斗 UI 创建完成 (无 Init)")
end

--- 设置 BM 回调 (内部方法)
function BattleUI._SetupCallbacks()
    BM.onStateChange = BattleUI.OnStateChange
    BM.onCombatLog = BattleUI.OnCombatLog
    BM.onCharacterUpdate = BattleUI.OnCharacterUpdate
    BM.onTurnOrderUpdate = BattleUI.OnTurnOrderUpdate
    BM.onCovenStatusChange = BattleUI.OnCovenStatusChange
    BM.onCameraCenter = function(character)
        -- 优先使用 BattleScreen 的方法
        local ok, BattleScreen = pcall(require, "screens.BattleScreen")
        if ok and BattleScreen and BattleScreen.CenterCameraOnCharacter then
            BattleScreen.CenterCameraOnCharacter(character)
        elseif CenterCameraOnCharacter then
            CenterCameraOnCharacter(character)
        end
    end
    BM.onReactionChain = BattleUI.OnReactionChain
end

function BattleUI.BuildUI()
    uiRoot_ = UI.Panel {
        id = "battleUI",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = {
            BattleUI.CreateTopBar(),
            BattleUI.CreateBottomBar(),
            BattleUI.CreateLogPanel(),
            BattleUI.CreateLogToggle(),
            BattleUI.CreateGameMenu(),
            BattleUI.CreateReactionModal(),
            BattleUI.CreateToast(),
            BattleUI.CreateResultOverlay(),
        }
    }
    UI.SetRoot(uiRoot_)
end

-- ============================================================================
-- 顶部栏: 回合信息 + 行动条 + 集会状态
-- ============================================================================

function BattleUI.CreateTopBar()
    turnInfoLabel_ = UI.Label {
        text = "准备战斗...",
        fontSize = 13,
        fontColor = C.GOLD,
    }

    turnOrderPanel_ = UI.Panel {
        flexDirection = "row",
        gap = 6,
        flexShrink = 0,
        alignItems = "center",
        children = {},
    }

    covenLabel_ = UI.Label {
        text = "",
        fontSize = 10,
        fontColor = C.COVEN_ON,
    }

    -- 游戏菜单按钮
    menuBtn_ = UI.Button {
        text = "菜单",
        variant = "text",
        fontSize = 11,
        fontColor = C.TEXT_DIM,
        width = 40,
        height = 28,
        onClick = function(self)
            BattleUI.ToggleGameMenu()
        end,
    }

    return UI.Panel {
        position = "absolute",
        top = 6, left = 6, right = 6,
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        padding = 8,
        flexDirection = "column",
        gap = 4,
        children = {
            UI.Panel {
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = { turnInfoLabel_, covenLabel_, menuBtn_ },
            },
            turnOrderPanel_,
        }
    }
end

-- ============================================================================
-- 底部栏: BG3 风格 (角色肖像 | 资源 | 行动/法术栏 | 法术位)
-- ============================================================================

function BattleUI.CreateBottomBar()
    -- === 左下角独立角色信息面板 (设计文档 §3) ===
    portraitNameLabel_ = UI.Label {
        text = "-",
        fontSize = 14,
        fontColor = C.GOLD,
    }
    portraitClassLabel_ = UI.Label {
        text = "",
        fontSize = 10,
        fontColor = C.TEXT_DIM,
    }
    portraitHPLabel_ = UI.Label {
        text = "HP: -/-",
        fontSize = 11,
        fontColor = C.TEXT,
    }
    portraitHPBar_ = UI.ProgressBar {
        value = 1.0,
        variant = "success",
        height = 8,
        width = "100%",
    }
    portraitTempHPBar_ = UI.ProgressBar {
        value = 0,
        variant = "info",
        height = 5,
        width = "100%",
        visible = false,
    }
    portraitACLabel_ = UI.Label {
        text = "AC: -",
        fontSize = 10,
        fontColor = C.TEXT_DIM,
    }
    portraitMoveLabel_ = UI.Label {
        text = "移动: -/-",
        fontSize = 10,
        fontColor = C.TEXT_DIM,
    }

    -- 状态效果 — 面板外上方，左对齐
    statusPanel_ = UI.Panel {
        flexDirection = "row",
        gap = 3,
        flexWrap = "wrap",
        children = {},
    }

    portraitBox_ = UI.Panel {
        width = 160,
        flexDirection = "column",
        gap = 2,
        padding = 8,
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        children = {
            portraitNameLabel_,
            portraitClassLabel_,
            portraitTempHPBar_,
            portraitHPBar_,
            portraitHPLabel_,
            portraitACLabel_,
            portraitMoveLabel_,
        }
    }

    portraitPanel_ = UI.Panel {
        position = "absolute",
        bottom = 6, left = 6,
        width = 160,
        flexDirection = "column",
        gap = 4,
        children = {
            statusPanel_,
            portraitBox_,
        }
    }

    -- === 底部居中操作栏 (设计文档 §4) ===
    -- 横向扁条: [武器区] | [动作两行] | [附赠两行] | [结束回合]
    -- 高度约4倍字体高度 (~48px)

    actionColumnsPanel_ = UI.Panel {
        flexDirection = "row",
        gap = 4,
        alignItems = "stretch",
        children = {},
    }

    bottomBar_ = UI.Panel {
        position = "absolute",
        bottom = 6,
        alignSelf = "center",
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        paddingHorizontal = 8,
        paddingVertical = 4,
        flexDirection = "row",
        alignItems = "stretch",
        children = { actionColumnsPanel_ },
    }

    -- === 法术操作栏 (替换操作栏时显示) ===
    spellBarPanel_ = UI.Panel {
        position = "absolute",
        bottom = 6,
        left = "50%",
        translateX = -320,
        width = 640,
        flexDirection = "row",
        gap = 4,
        alignItems = "flex-end",
        visible = false,
        children = {},
    }

    -- === 纵向弹框蒙版 ===
    popupContent_ = UI.Panel {
        flexDirection = "column",
        gap = 2,
        width = "100%",
        children = {},
    }
    popupOverlay_ = UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        visible = false,
        -- 透明蒙版, 点击关闭
        onClick = function(self)
            BattleUI.ClosePopup()
        end,
        children = {
            -- 弹框容器 (绝对定位, 由 ShowPopup 动态设置位置)
            UI.Panel {
                id = "popupBox",
                position = "absolute",
                bottom = 60,
                left = "50%",
                translateX = -80,
                width = 170,
                maxHeight = 260,
                backgroundColor = C.BG_DARK,
                borderRadius = 6,
                borderWidth = 1,
                borderColor = C.BORDER,
                padding = 4,
                flexDirection = "column",
                -- 阻止点击穿透到蒙版
                onClick = function(self) end,
                children = {
                    UI.ScrollView {
                        width = "100%",
                        flex = 1,
                        flexShrink = 1,
                        scrollX = false,
                        scrollY = true,
                        showScrollbar = true,
                        children = { popupContent_ },
                    },
                },
            },
        }
    }

    return UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        pointerEvents = "box-none",
        children = {
            portraitPanel_,
            bottomBar_,
            spellBarPanel_,
            popupOverlay_,
        }
    }
end

--- 显示纵向弹框 (通用/职业能力/物品)
---@param items table[] 弹框内容按钮列表 {label, tip, variant, onClick, opts}
function BattleUI.ShowPopup(items)
    local children = {}
    for _, item in ipairs(items) do
        table.insert(children, ActionButton(
            item.label, item.tip, item.variant or "secondary",
            function()
                BattleUI.ClosePopup()
                if item.onClick then item.onClick() end
            end,
            item.opts or {height = 28, fontSize = 10}
        ))
    end
    ReplaceChildren(popupContent_, children)
    popupOverlay_:Show()
end

--- 关闭纵向弹框
function BattleUI.ClosePopup()
    popupOverlay_:Hide()
end

-- ============================================================================
-- 右侧抽屉: 战斗日志
-- ============================================================================

function BattleUI.CreateLogPanel()
    logPanel_ = UI.Panel {
        flexDirection = "column",
        gap = 2,
        width = "100%",
        children = {},
    }

    logVisible_ = false

    logContainer_ = UI.Panel {
        position = "absolute",
        top = 6,
        right = 6,
        bottom = 50,
        width = 250,
        backgroundColor = C.LOG_BG,
        borderRadius = 6,
        flexDirection = "column",
        visible = false,
        children = {
            -- 标题栏
            UI.Panel {
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                paddingHorizontal = 10,
                paddingVertical = 6,
                borderBottomWidth = 1,
                borderColor = {65, 55, 80, 150},
                children = {
                    UI.Label {
                        text = "战斗日志",
                        fontSize = 13,
                        fontColor = C.GOLD,
                    },
                    UI.Panel {
                        width = 24, height = 24,
                        borderRadius = 12,
                        justifyContent = "center",
                        alignItems = "center",
                        cursor = "pointer",
                        onClick = function(self)
                            BattleUI.ToggleLog()
                        end,
                        children = {
                            UI.Label {
                                text = "X",
                                fontSize = 12,
                                fontColor = C.TEXT_DIM,
                            },
                        },
                    },
                },
            },
            -- 日志内容 (可滚动)
            UI.ScrollView {
                width = "100%",
                flex = 1,
                flexShrink = 1,
                scrollX = false,
                scrollY = true,
                showScrollbar = true,
                padding = 6,
                children = { logPanel_ },
            },
        },
    }
    return logContainer_
end

function BattleUI.ToggleLog()
    logVisible_ = not logVisible_
    if logVisible_ then
        logContainer_:Show()
        BattleUI.RefreshCombatLog()
    else
        logContainer_:Hide()
    end
end

function BattleUI.CreateLogToggle()
    logToggleBtn_ = UI.Panel {
        position = "absolute",
        right = 6,
        bottom = 6,
        width = 38,
        height = 38,
        backgroundColor = C.BG_MID,
        borderRadius = 6,
        justifyContent = "center",
        alignItems = "center",
        cursor = "pointer",
        onClick = function(self)
            BattleUI.ToggleLog()
        end,
        children = {
            UI.Label {
                text = "LOG",
                fontSize = 10,
                fontColor = C.TEXT,
            },
        }
    }
    return logToggleBtn_
end

-- ============================================================================
-- 法术反制 Modal
-- ============================================================================

function BattleUI.CreateReactionModal()
    reactionChainPanel_ = UI.Panel {
        flexDirection = "column",
        gap = 4,
        width = "100%",
        children = {},
    }

    reactionActionsPanel_ = UI.Panel {
        flexDirection = "row",
        gap = 6,
        justifyContent = "center",
        flexWrap = "wrap",
        children = {},
    }

    reactionModal_ = UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = {0, 0, 0, 140},
        justifyContent = "center",
        alignItems = "center",
        visible = false,
        children = {
            UI.Panel {
                width = 360,
                maxHeight = "70%",
                backgroundColor = {25, 18, 35, 245},
                borderRadius = 10,
                padding = 14,
                flexDirection = "column",
                gap = 8,
                children = {
                    UI.Label {
                        id = "reactionModalTitle",
                        text = "法术反制？",
                        fontSize = 16,
                        fontColor = {200, 160, 255, 255},
                        textAlign = "center",
                        width = "100%",
                    },
                    UI.Divider { color = {80, 60, 120, 150} },
                    UI.ScrollView {
                        width = "100%",
                        maxHeight = 200,
                        scrollX = false,
                        scrollY = true,
                        showScrollbar = true,
                        children = { reactionChainPanel_ },
                    },
                    UI.Divider { color = {80, 60, 120, 150} },
                    reactionActionsPanel_,
                },
            }
        }
    }
    return reactionModal_
end

-- ============================================================================
-- Toast 通知
-- ============================================================================

-- ============================================================================
-- 游戏菜单浮层
-- ============================================================================

function BattleUI.CreateGameMenu()
    menuPanel_ = UI.Panel {
        position = "absolute",
        top = 44, right = 6,
        width = 140,
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        borderWidth = 1,
        borderColor = C.BORDER,
        padding = 6,
        flexDirection = "column",
        gap = 4,
        visible = false,
        children = {
            UI.Button {
                text = "退出战斗",
                variant = "outlined",
                fontSize = 13,
                width = "100%",
                height = 32,
                fontColor = {220, 160, 160, 255},
                onClick = function(self)
                    BattleUI.ToggleGameMenu()
                    local ok, SM = pcall(require, "screens.ScreenManager")
                    if ok and SM then
                        SM.switchTo("Hub")
                    end
                end,
            },
        }
    }
    return menuPanel_
end

function BattleUI.ToggleGameMenu()
    menuVisible_ = not menuVisible_
    if menuPanel_ then
        if menuVisible_ then
            menuPanel_:Show()
        else
            menuPanel_:Hide()
        end
    end
end

function BattleUI.CreateToast()
    toastPanel_ = UI.Panel {
        position = "absolute",
        top = 80,
        left = "50%",
        translateX = -150,
        width = 300,
        backgroundColor = {40, 30, 60, 230},
        borderRadius = 8,
        padding = 10,
        justifyContent = "center",
        alignItems = "center",
        visible = false,
        children = {
            UI.Label {
                id = "toastLabel",
                text = "",
                fontSize = 13,
                fontColor = {230, 200, 255, 255},
                textAlign = "center",
            },
        }
    }
    return toastPanel_
end

---显示 Toast 通知
---@param message string
---@param duration number|nil 显示时长(秒), 默认2.5
function BattleUI.ShowToast(message, duration)
    if not toastPanel_ then return end
    -- 更新文本
    local label = toastPanel_:GetChildren()[1]
    if label then label:SetText(message) end
    toastPanel_:Show()
    toastVisible_ = true
    toastTimer_ = duration or 2.5
end

---每帧更新 Toast 计时
---@param dt number
function BattleUI.UpdateToast(dt)
    if not toastVisible_ then return end
    toastTimer_ = toastTimer_ - dt
    if toastTimer_ <= 0 then
        toastPanel_:Hide()
        toastVisible_ = false
    end
end

-- ============================================================================
-- 结果覆盖层
-- ============================================================================

function BattleUI.CreateResultOverlay()
    resultTextLabel_ = UI.Label {
        text = "",
        fontSize = 36,
        fontColor = C.GOLD,
    }

    resultContentPanel_ = UI.Panel {
        flexDirection = "column",
        gap = 6,
        width = 380,
        padding = 20,
        backgroundColor = C.BG_DARK,
        borderRadius = 10,
        borderWidth = 2,
        borderColor = C.GOLD,
        alignItems = "center",
        children = {
            resultTextLabel_,
        }
    }

    resultOverlay_ = UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = {0, 0, 0, 180},
        justifyContent = "center",
        alignItems = "center",
        visible = false,
        children = {
            resultContentPanel_,
        }
    }
    return resultOverlay_
end

-- ============================================================================
-- 状态回调
-- ============================================================================

function BattleUI.OnStateChange(state, data)
    -- 状态变化时，如果正在查看其他角色且不是手动触发的，恢复当前角色视图
    if viewingCharacter_ and state ~= BM.STATE.SELECT_ACTION then
        viewingCharacter_ = nil
        BattleUI.RefreshCharInfo(BM.currentCharacter)
    end
    if state == BM.STATE.SELECT_ACTION then
        if viewingCharacter_ then return end -- 正在查看其他角色, 不覆盖
        BattleUI.ShowActionMenu()
    elseif state == BM.STATE.MOVE then
        BattleUI.ShowMoveHint()
    elseif state == BM.STATE.CHOOSE_WEAPON then
        BattleUI.ShowWeaponMenu(data)
    elseif state == BM.STATE.CHOOSE_SPELL then
        BattleUI.ShowSpellMenu(data)
    elseif state == BM.STATE.CHOOSE_SPELL_LEVEL then
        BattleUI.ShowSpellLevelMenu(data)
    elseif state == BM.STATE.CHOOSE_TARGET then
        BattleUI.ShowTargetHint()
    elseif state == BM.STATE.CHOOSE_MULTI_TARGET then
        BattleUI.ShowMultiTargetHint()
    elseif state == BM.STATE.ANIMATING then
        BattleUI.ShowAnimatingHint()
    elseif state == BM.STATE.AWAITING_REACTION then
        BattleUI.ShowAwaitingReaction()
    elseif state == BM.STATE.ENEMY_THINKING then
        BattleUI.ShowEnemyThinking()
    elseif state == BM.STATE.VICTORY then
        BattleUI.ShowResult("胜利!", {100, 255, 100, 255})
    elseif state == BM.STATE.DEFEAT then
        BattleUI.ShowResult("战败", {255, 80, 80, 255})
    end
end

function BattleUI.OnCombatLog(message)
    table.insert(logEntries_, message)
    if #logEntries_ > MAX_LOG_ENTRIES then
        table.remove(logEntries_, 1)
    end
    BattleUI.RefreshCombatLog()
end

function BattleUI.OnCharacterUpdate(character)
    if character == BM.currentCharacter then
        BattleUI.RefreshCharInfo(character)
    end
end

function BattleUI.OnTurnOrderUpdate(turnOrder, currentIndex)
    viewingCharacter_ = nil  -- 回合切换时重置查看状态
    BattleUI.RefreshTurnOrder(turnOrder, currentIndex)
    if currentIndex > 0 and currentIndex <= #turnOrder then
        local c = turnOrder[currentIndex]
        turnInfoLabel_:SetText(
            string.format("第 %d 轮 | %s 的回合", BM.roundNumber, c.name))
        -- 敌人回合: 隐藏角色信息面板; 玩家回合: 显示
        if c.team == "player" then
            if portraitPanel_ then portraitPanel_:Show() end
            BattleUI.RefreshCharInfo(c)
        else
            if portraitPanel_ then portraitPanel_:Hide() end
        end
    end
end

function BattleUI.OnCovenStatusChange(active, slots)
    if active then
        local slotInfo = ""
        if slots then
            for lv = 3, 5 do
                if slots[lv] then
                    slotInfo = slotInfo .. string.format(" %d环:%d/%d", lv, slots[lv].cur, slots[lv].max)
                end
            end
        end
        covenLabel_:SetText("集会活跃" .. slotInfo)
        covenLabel_:SetFontColor(C.COVEN_ON)
    else
        covenLabel_:SetText("集会断裂")
        covenLabel_:SetFontColor(C.COVEN_OFF)
    end
end

-- ============================================================================
-- 角色信息刷新 (底部肖像区)
-- ============================================================================

function BattleUI.RefreshCharInfo(c)
    if not c then return end

    -- 根据队伍设置颜色
    local isPlayer = (c.team == "player")
    local nameColor = isPlayer and {100, 200, 255, 255} or {255, 100, 100, 255}
    local panelBg = isPlayer and C.PLAYER_BG or C.ENEMY_BG

    -- 名称 (敌我不同颜色)
    portraitNameLabel_:SetText(c.name)
    portraitNameLabel_:SetFontColor(nameColor)

    -- 肖像面板背景色
    if portraitBox_ then
        portraitBox_:SetStyle({ backgroundColor = panelBg })
    end

    -- 职业
    local classNames = {
        Wizard = "法师", Warlock = "术士", Cleric = "牧师",
        GreenHag = "绿鬼婆", SeaHag = "海鬼婆", NightHag = "夜鬼婆",
    }
    local subNames = {
        Abjuration = "防护", Fiend = "邪魔", Knowledge = "知识",
    }
    local classZh = classNames[c.class] or c.class
    local subZh = c.subclass and (subNames[c.subclass] or c.subclass) or nil
    local classLabel = subZh and (subZh .. classZh) or classZh
    -- 怪物不显示等级
    if c.level and c.level > 0 then
        portraitClassLabel_:SetText(classLabel .. " Lv" .. c.level)
    else
        portraitClassLabel_:SetText(classLabel)
    end

    -- HP
    local hpRatio = c.currentHP / c.maxHP
    portraitHPLabel_:SetText(string.format("HP: %d/%d", c.currentHP, c.maxHP))
    portraitHPBar_:SetValue(hpRatio)
    if hpRatio > 0.5 then
        portraitHPBar_:SetVariant("success")
    elseif hpRatio > 0.25 then
        portraitHPBar_:SetVariant("warning")
    else
        portraitHPBar_:SetVariant("error")
    end

    -- 临时HP条 (灰蓝色, 在HP条上方)
    if c.tempHP and c.tempHP > 0 then
        local tempRatio = c.tempHP / math.max(c.maxHP, 1)
        if tempRatio > 1 then tempRatio = 1 end
        portraitTempHPBar_:SetValue(tempRatio)
        portraitTempHPBar_:Show()
    else
        portraitTempHPBar_:SetValue(0)
        portraitTempHPBar_:Hide()
    end

    -- AC + 额外信息
    local acParts = { "AC: " .. c.ac }
    if c.arcaneWard and c.arcaneWard > 0 then
        table.insert(acParts, "结界:" .. c.arcaneWard .. "/" .. (c.arcaneWardMax or 0))
    end
    if c.tempHP and c.tempHP > 0 then
        table.insert(acParts, "临时:" .. c.tempHP)
    end
    portraitACLabel_:SetText(table.concat(acParts, " | "))

    -- 资源指示器
    BattleUI.RefreshResources(c)
    -- 状态效果
    BattleUI.RefreshStatusEffects(c)
end

function BattleUI.RefreshResources(c)
    portraitMoveLabel_:SetText("移动: " .. math.floor(c.movementLeft) .. "/" .. c.speed)
    portraitMoveLabel_:SetFontColor(c.movementLeft >= 1 and C.MOVE_ON or C.OFF)
end



function BattleUI.RefreshStatusEffects(c)
    local children = {}
    local effects = BM.GetStatusEffects(c)
    if #effects > 0 then
        for _, effect in ipairs(effects) do
            -- ICondition 用 conditionType，旧格式用 type
            local effectType = effect.conditionType or effect.type
            local label = BM.GetStatusEffectName(effectType)
            local cat = BM.GetStatusEffectCategory(effectType)

            local chipColor = "default"
            if cat == "buff" then chipColor = "success"
            elseif cat == "debuff" then chipColor = "error"
            end

            -- 持续时间显示
            local durStr = ""
            if effect.duration and effect.duration > 0 then
                durStr = " " .. effect.duration .. "轮"
            end

            -- 专注标记：ICondition 自身无 concentration，从 condition_templates 查
            local concStr = ""
            local tmpl = effectType and conditionTemplates[effectType]
            if (tmpl and tmpl.concentration) or effect.concentration then
                concStr = " [专注]"
            end

            -- source：ICondition 的 source 是 Entity(table)，旧格式是 string
            local sourceName = "?"
            if effect.source then
                if type(effect.source) == "table" then
                    sourceName = effect.source.name or "?"
                else
                    sourceName = tostring(effect.source)
                end
            end

            table.insert(children, UI.Tooltip {
                content = label .. durStr .. concStr .. "\n来源: " .. sourceName,
                position = "top",
                delay = 0.5,
                maxWidth = 200,
                children = {
                    UI.Chip {
                        label = label .. durStr,
                        size = "sm",
                        color = chipColor,
                        variant = "soft",
                    },
                },
            })
        end
    end

    -- 专注指示
    local concOn = c._concentratingOn
    if concOn then
        table.insert(children, UI.Chip {
            label = "专注:" .. (BM.GetStatusEffectName(concOn) or concOn),
            size = "sm",
            color = "primary",
            variant = "outlined",
        })
    end

    ReplaceChildren(statusPanel_, children)
end

-- ============================================================================
-- 行动条刷新 (顶部, 带点击跳转)
-- ============================================================================

function BattleUI.RefreshTurnOrder(turnOrder, currentIndex)
    local children = {}
    local n = #turnOrder
    if n == 0 then
        ReplaceChildren(turnOrderPanel_, children)
        return
    end

    -- 构建从当前角色开始的循环显示列表（当前角色始终在最左）
    -- 跳过真正死亡的单位（alive=false 且 dying=false），濒死玩家（dying=true）仍保留
    local ordered = {}
    for offset = 0, n - 1 do
        local idx = ((currentIndex - 1 + offset) % n) + 1
        local c = turnOrder[idx]
        -- 当前行动者（offset=0）无论如何都显示；死亡且非濒死的跳过
        if offset == 0 or c.alive or c.dying then
            table.insert(ordered, c)
            if #ordered >= TURN_ORDER_SLOTS then break end
        end
    end

    local SLOT_HEIGHT = 32
    local SLOT_RADIUS = 6

    for slot, c in ipairs(ordered) do
        local isCurrent = (slot == 1)
        local isPlayer = (c.team == "player")
        local alive = c.alive

        -- 边框: 友方蓝、敌方红，当前角色加粗
        local borderCol, borderW
        if not alive then
            borderCol = {80, 80, 80, 150}
            borderW = 1
        elseif isCurrent then
            borderCol = isPlayer and {80, 180, 255, 255} or {255, 80, 80, 255}
            borderW = 2
        else
            borderCol = isPlayer and {60, 130, 200, 200} or {200, 60, 60, 200}
            borderW = 1
        end

        -- 背景: 队伍色调
        local bgColor
        if not alive then
            bgColor = C.DEAD_BG
        elseif isCurrent then
            bgColor = isPlayer and {40, 80, 150, 240} or {150, 40, 40, 240}
        elseif isPlayer then
            bgColor = {35, 65, 120, 200}
        else
            bgColor = {120, 35, 35, 200}
        end

        -- 角色名: 截断过长的名字
        local displayName = c.name or "?"
        if #displayName > 12 then
            -- UTF-8 安全截断
            local truncated = ""
            local byteIdx = 1
            local charCount = 0
            while byteIdx <= #displayName and charCount < 4 do
                local b = displayName:byte(byteIdx)
                local charLen = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or (b >= 0xC0 and 2) or 1
                truncated = truncated .. displayName:sub(byteIdx, byteIdx + charLen - 1)
                byteIdx = byteIdx + charLen
                charCount = charCount + 1
            end
            displayName = truncated .. ".."
        end

        -- Tooltip 内容: 名字 + HP + 状态
        local tipParts = { c.name }
        if alive then
            table.insert(tipParts, string.format("HP: %d/%d", c.currentHP, c.maxHP))
            local effects = BM.GetStatusEffects(c)
            if #effects > 0 then
                local names = {}
                for _, e in ipairs(effects) do
                    table.insert(names, BM.GetStatusEffectName(e.type))
                end
                table.insert(tipParts, "状态: " .. table.concat(names, ", "))
            end
        else
            table.insert(tipParts, "已阵亡")
        end
        local tipText = table.concat(tipParts, "\n")

        -- 捕获循环变量
        local charRef = c

        local slotPanel = UI.Panel {
            height = SLOT_HEIGHT,
            paddingHorizontal = 8,
            paddingVertical = 2,
            borderRadius = SLOT_RADIUS,
            backgroundColor = bgColor,
            borderWidth = borderW,
            borderColor = borderCol,
            justifyContent = "center",
            alignItems = "center",
            cursor = alive and "pointer" or "default",
            opacity = alive and 1.0 or 0.5,
            onClick = function(self)
                if not charRef.alive then return end
                if CenterCameraOnCharacter then
                    CenterCameraOnCharacter(charRef)
                end
                BattleUI.RefreshCharInfo(charRef)
                if charRef == BM.currentCharacter then
                    viewingCharacter_ = nil
                    BattleUI.OnStateChange(BM.state)
                else
                    viewingCharacter_ = charRef
                    BattleUI.ShowViewingHint(charRef)
                end
            end,
            children = {
                UI.Label {
                    text = displayName,
                    fontSize = isCurrent and 11 or 10,
                    fontColor = {255, 255, 255, alive and 255 or 100},
                },
            }
        }

        table.insert(children, UI.Tooltip {
            content = tipText,
            position = "bottom",
            delay = 0.3,
            maxWidth = 200,
            children = { slotPanel },
        })
    end
    ReplaceChildren(turnOrderPanel_, children)
end

-- ============================================================================
-- 战斗日志刷新
-- ============================================================================

--- 根据日志内容关键字推断颜色
local function getLogColor(msg)
    -- 暴击 (金色) — 最高优先级
    if msg:find("暴击") or msg:find("重击") then return C.LOG_CRIT end
    -- 伤害/击败 (红色)
    if msg:find("伤害") or msg:find("击败") or msg:find("倒下") or msg:find("死亡")
       or msg:find("濒死") or msg:find("失去%d") then return C.LOG_DAMAGE end
    -- 治疗/恢复 (绿色)
    if msg:find("治疗") or msg:find("恢复") or msg:find("稳定") then return C.LOG_HEAL end
    -- 法术/施法 (紫色)
    if msg:find("施放") or msg:find("法术") or msg:find("专注") or msg:find("术位") then return C.LOG_SPELL end
    -- 豁免/检定 (蓝色)
    if msg:find("豁免") or msg:find("检定") or msg:find("DC") then return C.LOG_SAVE end
    -- 攻击/命中 (白色)
    if msg:find("攻击") or msg:find("命中") or msg:find("未命中") or msg:find("AC") then return C.LOG_ATTACK end
    -- 默认 (灰色) — 系统信息、回合标记等
    return C.LOG_SYSTEM
end

function BattleUI.RefreshCombatLog()
    local startIdx = math.max(1, #logEntries_ - 30)
    local children = {}
    for i = startIdx, #logEntries_ do
        local msg = logEntries_[i]
        table.insert(children, UI.Label {
            text = msg,
            fontSize = 9,
            fontColor = getLogColor(msg),
            flexShrink = 1,
        })
    end
    ReplaceChildren(logPanel_, children)
end

-- ============================================================================
-- 辅助: 构建一个分类竖栏
-- ============================================================================

---创建一列分类栏 (标题 + 纵向按钮列表)
---@param title string 栏标题
---@param titleColor table 标题颜色
---@param buttons table[] 按钮列表 {label, tip, variant, onClick, opts}
---@param minWidth number|nil 最小宽度
local function MakeColumn(title, titleColor, buttons, minWidth)
    local children = {
        UI.Label {
            text = title,
            fontSize = 9,
            fontColor = titleColor or C.TEXT_MUTED,
            marginBottom = 2,
            textAlign = "center",
        },
    }
    for _, b in ipairs(buttons) do
        table.insert(children, ActionButton(
            b.label, b.tip, b.variant or "secondary",
            b.onClick, b.opts or {height = 28, fontSize = 10}
        ))
    end
    return UI.Panel {
        flexDirection = "column",
        gap = 3,
        minWidth = minWidth or 80,
        padding = 4,
        backgroundColor = C.BG_MID,
        borderRadius = 4,
        children = children,
    }
end

---创建一个带资源指示器的操作区域（已废弃，保留兼容）
local function MakeZone(title, indicator, indicatorColor, buttons, minWidth)
    return MakeColumn(title, C.TEXT_MUTED, buttons, minWidth)
end

---构建横向提示行 (用于 move hint / target hint / animating 等)
---@param text string
---@param textColor table
---@param showCancel boolean|nil
local function MakeHintColumn(text, textColor, showCancel)
    local children = {
        UI.Label {
            text = text,
            fontSize = 12,
            fontColor = textColor,
        },
    }
    if showCancel then
        table.insert(children, ActionButton("取消", nil, "text",
            function() BM.CancelAction() end,
            {height = 30, fontSize = 10, fontColor = C.TEXT_MUTED}))
    end
    return UI.Panel {
        flexDirection = "row",
        gap = 8,
        alignItems = "center",
        paddingHorizontal = 8,
        children = children,
    }
end

-- ============================================================================
-- 行动菜单 (BG3 风格分区: 武器 | 动作 | 附赠 | 结束回合)
-- ============================================================================

---构建操作区域: 上行按钮横排 + 下行指示器居中 (设计文档 §4 两行布局)
---@param buttons table[] 按钮定义列表
---@param indicator string|nil 资源指示符 (如 ●○、▲△)
---@param indicatorColor table|nil
local function MakeActionZone(buttons, indicator, indicatorColor)
    -- 上行: 按钮横排
    local btnChildren = {}
    for _, b in ipairs(buttons) do
        table.insert(btnChildren, ActionButton(
            b.label, b.tip, b.variant or "secondary",
            b.onClick, b.opts or {height = 24, fontSize = 10}
        ))
    end
    local topRow = UI.Panel {
        flexDirection = "row",
        gap = 2,
        alignItems = "center",
        flexWrap = "wrap",
        children = btnChildren,
    }

    -- 分隔线
    local divider = UI.Panel {
        height = 1,
        width = "100%",
        backgroundColor = C.BORDER,
        marginVertical = 2,
    }

    -- 下行: 指示器居中
    local bottomRow = UI.Panel {
        flexDirection = "row",
        justifyContent = "center",
        alignItems = "center",
        height = 14,
        children = indicator and {
            UI.Label {
                text = indicator,
                fontSize = 11,
                fontColor = indicatorColor or C.TEXT_DIM,
            },
        } or {},
    }

    return UI.Panel {
        flexDirection = "column",
        gap = 0,
        paddingHorizontal = 4,
        paddingVertical = 3,
        backgroundColor = C.BG_MID,
        borderRadius = 4,
        flexShrink = 0,
        justifyContent = "center",
        children = { topRow, divider, bottomRow },
    }
end

---构建武器区: 竖向布局 (主手名 / 副手名 / 切换按钮)
---@param children table[] 预构建的 UI 子节点列表
local function MakeWeaponZone(children)
    return UI.Panel {
        flexDirection = "column",
        gap = 1,
        paddingHorizontal = 4,
        paddingVertical = 2,
        backgroundColor = C.BG_MID,
        borderRadius = 4,
        flexShrink = 0,
        justifyContent = "center",
        minWidth = 60,
        children = children,
    }
end

--- 武器名文本标签 (带 tooltip)
local function WeaponLabel(text, tip, color)
    local label = UI.Label {
        text = text,
        fontSize = 9,
        fontColor = color or C.TEXT,
        textAlign = "center",
    }
    if tip and tip ~= "" then
        return UI.Tooltip {
            content = tip, position = "top", delay = 0.3, maxWidth = 280,
            children = { label },
        }
    end
    return label
end

--- 确认结束回合: 有剩余资源时弹出二次确认
local endTurnConfirming_ = false

function BattleUI.ShowActionMenu()
    endTurnConfirming_ = false
    -- 确保操作栏可见, 法术栏隐藏
    if bottomBar_ then bottomBar_:Show() end
    if spellBarPanel_ then spellBarPanel_:Hide() end

    local c = BM.currentCharacter
    if not c then return end

    local zones = {}
    local actions = BM.GetAvailableActions()

    -- 按 ID 建立快速查找表
    local actionById = {}
    for _, a in ipairs(actions) do actionById[a.id] = a end

    -- ====== ZONE 1: 武器区 (竖向: 主手名 / 副手名 / 切换按钮) ======

    --- 辅助: 构建武器 tooltip 文本
    local function buildWeaponTip(weapon)
        if not weapon then return "" end
        if weapon.isShield then return weapon.name .. " (AC+" .. (weapon.acBonus or 2) .. ")" end
        local tip = (weapon.damageCount or 1) .. "d" .. (weapon.damageDice or 4)
        if weapon.damageMod and weapon.damageMod ~= 0 then
            tip = tip .. string.format("%+d", weapon.damageMod)
        end
        tip = tip .. " " .. (weapon.damageType or "")
        if weapon.range and weapon.range > 1 then
            tip = tip .. ", 射程" .. weapon.range .. "格"
        end
        if weapon.properties and weapon.properties ~= "" then
            tip = tip .. "\n特性: " .. weapon.properties
        end
        if weapon.mastery and DnD.HasWeaponMastery(c, weapon) then
            local mName = DnD.MasteryNames[weapon.mastery] or weapon.mastery
            tip = tip .. "\n精通: " .. mName
        end
        return tip
    end

    local weaponZoneChildren = {}

    if c.weaponSets then
        -- === 新逻辑: 武器组 A/B 切换 ===
        local setIdx = c.activeWeaponSet or 1
        local activeSet = c.weaponSets[setIdx]
        local otherIdx = (setIdx == 1) and 2 or 1
        local otherSet = c.weaponSets[otherIdx]

        -- 主手 + 副手 同行显示
        local weaponTexts = {}
        if activeSet and activeSet.mainHand then
            weaponTexts[#weaponTexts + 1] = WeaponLabel(
                activeSet.mainHand.name or "主手",
                buildWeaponTip(activeSet.mainHand),
                C.GOLD
            )
        end
        if activeSet and activeSet.offHand then
            if #weaponTexts > 0 then
                weaponTexts[#weaponTexts + 1] = UI.Label {
                    text = "/", fontSize = 9, fontColor = C.TEXT_DIM,
                }
            end
            weaponTexts[#weaponTexts + 1] = WeaponLabel(
                activeSet.offHand.name or "副手",
                buildWeaponTip(activeSet.offHand),
                C.TEXT_DIM
            )
        end
        if #weaponTexts == 0 then
            weaponTexts[#weaponTexts + 1] = WeaponLabel("空", "未装备武器", C.TEXT_DIM)
        end
        weaponZoneChildren[#weaponZoneChildren + 1] = UI.Panel {
            flexDirection = "row", alignItems = "center", justifyContent = "center",
            gap = 2,
            children = weaponTexts,
        }

        -- 切换按钮 (不消耗任何动作)
        local otherHasWeapon = otherSet and (otherSet.mainHand or otherSet.offHand)
        local canSwitch = otherHasWeapon and true or false
        local switchTip = ""
        if otherHasWeapon then
            switchTip = "切换到武器组" .. (otherIdx == 1 and "A" or "B") .. " (自由切换)"
        else
            switchTip = "武器组" .. (otherIdx == 1 and "A" or "B") .. " 未装备"
        end

        weaponZoneChildren[#weaponZoneChildren + 1] = ActionButton(
            "切换", switchTip, "outlined",
            function()
                if not canSwitch then return end
                c.activeWeaponSet = otherIdx
                local newSet = c.weaponSets[otherIdx]
                -- 更新主手武器数据
                if newSet and newSet.mainHand and not newSet.mainHand.isShield then
                    c.weapons[1] = newSet.mainHand
                    c.currentWeaponIndex = 1
                else
                    c.weapons[1] = nil
                end
                -- 更新副手武器数据
                if newSet and newSet.offHand and not newSet.offHand.isShield then
                    c.offHandWeapon = newSet.offHand
                else
                    c.offHandWeapon = nil
                end
                -- 更新 AC（盾牌增减）
                local oldHasShield = activeSet and activeSet.offHand and activeSet.offHand.isShield
                local newHasShield = newSet and newSet.offHand and newSet.offHand.isShield
                if oldHasShield and not newHasShield then
                    c.ac = c.ac - (activeSet.offHand.acBonus or 2)
                elseif not oldHasShield and newHasShield then
                    c.ac = c.ac + (newSet.offHand.acBonus or 2)
                end
                BattleUI.ShowActionMenu()
            end,
            { height = 18, fontSize = 9, disabled = not canSwitch }
        )
    elseif c.weapons and #c.weapons > 0 then
        -- === 旧逻辑: weapons 数组轮转（预制角色兼容） ===
        if not c.currentWeaponIndex then c.currentWeaponIndex = 1 end
        local wi = c.currentWeaponIndex
        local weapon = c.weapons[wi]

        -- 主手 + 副手 同行显示
        local weaponTexts = {}
        weaponTexts[#weaponTexts + 1] = WeaponLabel(
            weapon.name, buildWeaponTip(weapon), C.GOLD
        )
        if #c.weapons > 1 then
            local offIdx = (wi % #c.weapons) + 1
            local offWeapon = c.weapons[offIdx]
            weaponTexts[#weaponTexts + 1] = UI.Label {
                text = "/", fontSize = 9, fontColor = C.TEXT_DIM,
            }
            weaponTexts[#weaponTexts + 1] = WeaponLabel(
                offWeapon.name, buildWeaponTip(offWeapon), C.TEXT_DIM
            )
        end
        weaponZoneChildren[#weaponZoneChildren + 1] = UI.Panel {
            flexDirection = "row", alignItems = "center", justifyContent = "center",
            gap = 2,
            children = weaponTexts,
        }
        -- 切换按钮
        if #c.weapons > 1 then
            weaponZoneChildren[#weaponZoneChildren + 1] = ActionButton(
                "切换", "切换到下一把武器", "outlined",
                function()
                    c.currentWeaponIndex = (c.currentWeaponIndex % #c.weapons) + 1
                    BattleUI.ShowActionMenu()
                end,
                { height = 18, fontSize = 9 }
            )
        end
    end
    if #weaponZoneChildren > 0 then
        table.insert(zones, MakeWeaponZone(weaponZoneChildren))
    end

    -- 区域间分割线
    local function zoneDivider()
        return UI.Panel { width = 1, alignSelf = "stretch", backgroundColor = C.BORDER }
    end
    if #zones > 0 then table.insert(zones, zoneDivider()) end

    -- ====== ZONE 2: 动作区 (两行) ======
    local actionButtons = {}
    local canAttack = c.hasAction or (c.attacksLeft and c.attacksLeft > 0)

    -- [移动] 按钮
    if actionById["move"] then
        table.insert(actionButtons, {
            label = "移动",
            tip = "消耗移动力移动到相邻格子 (剩余" .. math.floor(c.movementLeft) .. "格)",
            variant = "secondary",
            onClick = function() BM.SelectAction("move") end,
        })
    end

    -- [攻击] 按钮
    local wi = c.currentWeaponIndex or 1
    local currentWeapon = c.weapons and c.weapons[wi]
    if currentWeapon then
        local attackLabel = "攻击"
        if c.attacksLeft and c.attacksLeft > 0 and not c.hasAction then
            attackLabel = "额外攻击"
        end
        table.insert(actionButtons, {
            label = attackLabel,
            tip = currentWeapon.name .. "攻击",
            variant = canAttack and "secondary" or "outlined",
            onClick = function()
                BM.state = BM.STATE.CHOOSE_WEAPON
                BM.SelectWeapon(wi)
            end,
            opts = {height = 24, fontSize = 10, disabled = not canAttack},
        })
    end

    -- [精通] 按钮 (主手)
    if currentWeapon and currentWeapon.mastery and DnD.HasWeaponMastery(c, currentWeapon) then
        local mName = DnD.MasteryNames[currentWeapon.mastery] or currentWeapon.mastery
        table.insert(actionButtons, {
            label = mName,
            tip = "武器精通效果, 命中时自动触发",
            variant = canAttack and "primary" or "outlined",
            onClick = function()
                BM.state = BM.STATE.CHOOSE_WEAPON
                BM.SelectWeapon(wi)
            end,
            opts = {height = 24, fontSize = 10, disabled = not canAttack},
        })
    end

    -- [通用.] — 纵向弹框
    local hasGeneral = c.hasAction and (actionById["dash"] or actionById["disengage"]
        or actionById["dodge"] or actionById["help"] or actionById["hide"])
    table.insert(actionButtons, {
        label = "通用.",
        tip = "通用动作: 疾走/撤离/回避/协助/躲藏",
        variant = hasGeneral and "secondary" or "outlined",
        onClick = function() BattleUI.ShowGeneralActions() end,
        opts = {height = 24, fontSize = 10, disabled = not hasGeneral},
    })

    -- [法术.] — 切换到法术操作栏
    local hasSpells = false
    if c.cantrips and #c.cantrips > 0 then hasSpells = true end
    if c.spells then
        for _, s in ipairs(c.spells) do
            if not s.isReaction and not s.isBonusAction then
                hasSpells = true
                break
            end
        end
    end
    if hasSpells then
        table.insert(actionButtons, {
            label = "法术.",
            tip = "进入法术施放模式",
            variant = c.hasAction and "secondary" or "outlined",
            onClick = function() BattleUI.ShowSpellBar() end,
            opts = {height = 24, fontSize = 10, disabled = not c.hasAction},
        })
    end

    -- [职业能力.] — 纵向弹框
    local features = BM.GetActivatableFeatures()
    local actionFeatures = {}
    for _, f in ipairs(features) do
        if f.actionType == "action" or f.actionType == "free" then
            table.insert(actionFeatures, f)
        end
    end
    if #actionFeatures > 0 then
        local anyCanUse = false
        for _, f in ipairs(actionFeatures) do
            if f.canUse then anyCanUse = true; break end
        end
        table.insert(actionButtons, {
            label = "职业能力.",
            tip = "查看并使用职业能力",
            variant = anyCanUse and "secondary" or "outlined",
            onClick = function() BattleUI.ShowFeatureActions() end,
            opts = {height = 24, fontSize = 10, disabled = not anyCanUse},
        })
    end

    -- [物品.] — 纵向弹框
    table.insert(actionButtons, {
        label = "物品.",
        tip = "使用物品 (暂未实现)",
        variant = "outlined",
        onClick = function()
            BattleUI.ShowToast("物品系统暂未实现", 2.0)
        end,
        opts = {height = 24, fontSize = 10, fontColor = C.TEXT_MUTED},
    })

    -- 动作点指示器 (已用=○ 未用=●, 统一绿色)
    -- 动作如潮: 总共2个动作点, 第1个一定已消耗(触发动作如潮的前提), 第2个看 hasAction
    local totalActions = c.actionSurgeUsed and 2 or 1
    local usedActions
    if c.actionSurgeUsed then
        usedActions = c.hasAction and 1 or 2  -- 第1个必定已用; hasAction=true说明第2个还在
    else
        usedActions = c.hasAction and 0 or 1
    end
    local actionDots = string.rep("●", totalActions - usedActions) .. string.rep("○", usedActions)
    table.insert(zones, MakeActionZone(actionButtons, actionDots, C.ACTION_ON))

    table.insert(zones, zoneDivider())

    -- ====== ZONE 3: 附赠动作区 (两行) ======
    local bonusButtons = {}

    local bonusActionIds = {"offhand_attack", "cunning_dash", "cunning_disengage", "cunning_hide"}
    local bonusTips = {
        offhand_attack = "用副手武器进行一次攻击",
        cunning_dash = "灵巧动作: 附赠动作疾跑",
        cunning_disengage = "灵巧动作: 附赠动作撤离",
        cunning_hide = "灵巧动作: 附赠动作隐匿",
    }
    for _, id in ipairs(bonusActionIds) do
        local a = actionById[id]
        if a then
            table.insert(bonusButtons, {
                label = a.label, tip = bonusTips[id], variant = "secondary",
                onClick = function() BM.SelectAction(id) end,
            })
        end
    end

    -- 附赠动作职业能力
    for _, f in ipairs(features) do
        if f.actionType == "bonus" then
            local usesStr = ""
            if f.uses ~= nil and f.maxUses ~= nil then
                usesStr = " (" .. f.uses .. "/" .. f.maxUses .. ")"
            end
            table.insert(bonusButtons, {
                label = f.name .. usesStr,
                tip = f.effect ~= "" and f.effect or f.name,
                variant = f.canUse and "secondary" or "outlined",
                onClick = function()
                    BM.UseFeature(f.index)
                    BattleUI.ShowActionMenu()
                end,
                opts = {height = 24, fontSize = 10, disabled = not f.canUse},
            })
        end
    end

    -- 附赠动作法术
    if c.spells and c.hasBonusAction then
        for i, spell in ipairs(c.spells) do
            if spell.isBonusAction and not spell.isReaction then
                local canCast = spell.atWill or (spell.level and spell.level == 0)
                    or (spell.level and DnD.HasSpellSlot(c, spell.level))
                local tip = spell.effect or ""
                if spell.damageCount then
                    tip = spell.damageCount .. "d" .. spell.damageDice .. " " .. (spell.damageType or "") .. "\n" .. tip
                end
                if spell.range then tip = tip .. "\n射程: " .. spell.range .. "格" end
                if spell.concentration then tip = tip .. "\n需要专注" end
                table.insert(bonusButtons, {
                    label = spell.name, tip = tip,
                    variant = canCast and "primary" or "outlined",
                    onClick = function()
                        BM.state = BM.STATE.CHOOSE_SPELL
                        BM.SelectSpell("spell", i)
                    end,
                    opts = {height = 24, fontSize = 10, disabled = not canCast},
                })
            end
        end
    end

    -- 附赠区域: 有按钮时才显示
    if #bonusButtons > 0 then
        local bonusDot = c.hasBonusAction and "▲" or "△"
        table.insert(zones, MakeActionZone(bonusButtons, bonusDot, C.BONUS_ON))
        table.insert(zones, zoneDivider())
    end

    -- ====== ZONE 4: 结束回合 ======
    table.insert(zones, UI.Panel {
        justifyContent = "center",
        alignItems = "center",
        paddingHorizontal = 6,
        children = {
            ActionButton("结束回合", "结束当前角色的回合", "outlined",
                function()
                    local hasRemaining = c.hasAction or c.hasBonusAction
                        or (c.movementLeft and c.movementLeft >= 1)
                    if hasRemaining and not endTurnConfirming_ then
                        endTurnConfirming_ = true
                        BattleUI.ShowEndTurnConfirm()
                        return
                    end
                    BM.SelectAction("endturn")
                end,
                {height = 32, fontSize = 11}),
        },
    })

    ReplaceChildren(actionColumnsPanel_, zones)
end

-- ============================================================================
-- 结束回合确认
-- ============================================================================

function BattleUI.ShowEndTurnConfirm()
    local c = BM.currentCharacter
    if not c then return end

    local warnings = {}
    if c.hasAction then table.insert(warnings, "行动") end
    if c.hasBonusAction then table.insert(warnings, "附赠动作") end
    if c.movementLeft and c.movementLeft >= 1 then table.insert(warnings, "移动力") end

    -- 横向: [警告文字] | [确认] [取消]
    ReplaceChildren(actionColumnsPanel_, {
        UI.Label {
            text = "仍有 " .. table.concat(warnings, "/") .. " 未使用，确定结束回合?",
            fontSize = 11,
            fontColor = C.GOLD,
        },
        ActionButton("确认结束", nil, "primary",
            function() BM.SelectAction("endturn") end,
            {height = 30, fontSize = 11}),
        ActionButton("取消", nil, "text",
            function()
                endTurnConfirming_ = false
                BattleUI.ShowActionMenu()
            end,
            {height = 30, fontSize = 10, fontColor = C.TEXT_MUTED}),
    })
end

-- ============================================================================
-- 通用动作子菜单 (通用▾ 展开)
-- ============================================================================

function BattleUI.ShowGeneralActions()
    local c = BM.currentCharacter
    if not c then return end

    local items = {}
    if c.hasAction then
        table.insert(items, {
            label = "疾走(+" .. c.speed .. "格)",
            tip = "消耗行动, 获得等同于速度的额外移动力",
            variant = "secondary",
            onClick = function() BM.SelectAction("dash") end,
        })
        table.insert(items, {
            label = "撤离",
            tip = "本回合移动不引发借机攻击",
            variant = "secondary",
            onClick = function() BM.SelectAction("disengage") end,
        })
        table.insert(items, {
            label = "回避",
            tip = "攻击你有劣势, 敏捷豁免有优势 (持续到下回合)",
            variant = "secondary",
            onClick = function() BM.SelectAction("dodge") end,
        })
        table.insert(items, {
            label = "协助",
            tip = "选择5尺内目标:\n敌人→下一个盟友攻击获得优势\n盟友→下次属性检定获得优势",
            variant = "secondary",
            onClick = function() BM.SelectAction("help") end,
        })
        table.insert(items, {
            label = "躲藏",
            tip = "DC15 敏捷(隐匿)检定, 成功则隐身",
            variant = "secondary",
            onClick = function() BM.SelectAction("hide") end,
        })
    end

    BattleUI.ShowPopup(items)
end

-- ============================================================================
-- 法术施放模式 (法术▾ 展开 — 替换整个动作区域)
-- ============================================================================

function BattleUI.ShowSpellBar()
    local c = BM.currentCharacter
    if not c then return end

    -- 隐藏操作栏, 显示法术栏
    if bottomBar_ then bottomBar_:Hide() end
    if spellBarPanel_ then spellBarPanel_:Show() end

    local columns = {}

    -- 辅助: 构建一个法术列 (底部标签 + 上方竖条 ScrollView)
    local function MakeSpellColumn(labelText, spellList)
        local spellBtns = {}
        for _, entry in ipairs(spellList) do
            table.insert(spellBtns, ActionButton(
                entry.label, entry.tip,
                entry.enabled and "secondary" or "outlined",
                entry.onClick,
                {height = 24, fontSize = 9, disabled = not entry.enabled}
            ))
        end
        return UI.Panel {
            flexDirection = "column",
            gap = 2,
            alignItems = "center",
            minWidth = 70,
            backgroundColor = C.BG_MID,
            borderRadius = 4,
            padding = 3,
            children = {
                -- 法术列表 (向上)
                UI.ScrollView {
                    width = "100%",
                    maxHeight = 150,
                    flex = 1,
                    flexShrink = 1,
                    scrollX = false,
                    scrollY = true,
                    showScrollbar = true,
                    children = {
                        UI.Panel {
                            flexDirection = "column",
                            gap = 2,
                            width = "100%",
                            children = spellBtns,
                        },
                    },
                },
                -- 底部标签
                UI.Label {
                    text = labelText,
                    fontSize = 9,
                    fontColor = C.TEXT_DIM,
                    textAlign = "center",
                },
            },
        }
    end

    -- 戏法列
    if c.cantrips and #c.cantrips > 0 then
        local cantripList = {}
        for i, cantrip in ipairs(c.cantrips) do
            if cantrip.type ~= "utility" or cantrip.name == "小幻术" then
                local tip = (cantrip.effect or "") .. "\n[戏法]"
                if cantrip.damageCount then
                    tip = cantrip.damageCount .. "d" .. cantrip.damageDice .. " " .. (cantrip.damageType or "") .. "\n" .. tip
                end
                if cantrip.range then tip = tip .. "\n射程: " .. cantrip.range .. "格" end
                table.insert(cantripList, {
                    label = cantrip.name,
                    tip = tip,
                    enabled = c.hasAction,
                    onClick = function()
                        BM.state = BM.STATE.CHOOSE_SPELL
                        BM.SelectSpell("cantrip", i)
                    end,
                })
            end
        end
        if #cantripList > 0 then
            table.insert(columns, MakeSpellColumn("戏法(无限)", cantripList))
        end
    end

    -- 各环级法术列
    if c.spells and #c.spells > 0 then
        local spellsByLevel = {}
        for i, spell in ipairs(c.spells) do
            if not spell.isReaction and not spell.isBonusAction then
                local lv = spell.level or 0
                if lv > 0 then
                    if not spellsByLevel[lv] then spellsByLevel[lv] = {} end
                    table.insert(spellsByLevel[lv], {spell = spell, index = i})
                end
            end
        end
        local levels = {}
        for lv, _ in pairs(spellsByLevel) do table.insert(levels, lv) end
        table.sort(levels)

        local levelNames = {"一", "二", "三", "四", "五", "六", "七", "八", "九"}

        for _, lv in ipairs(levels) do
            local spellList = {}
            for _, entry in ipairs(spellsByLevel[lv]) do
                local spell = entry.spell
                local idx = entry.index
                local hasSlot = spell.atWill or DnD.HasSpellSlot(c, lv)
                local tip = spell.effect or ""
                if spell.damageCount then
                    tip = spell.damageCount .. "d" .. spell.damageDice .. " " .. (spell.damageType or "") .. "\n" .. tip
                end
                if spell.range then tip = tip .. "\n射程: " .. spell.range .. "格" end
                if spell.concentration then tip = tip .. "\n需要专注" end
                table.insert(spellList, {
                    label = spell.name,
                    tip = tip,
                    enabled = hasSlot and c.hasAction,
                    onClick = function()
                        BM.state = BM.STATE.CHOOSE_SPELL
                        BM.SelectSpell("spell", idx)
                    end,
                })
            end

            -- 法术位计数
            local slotStr = "?"
            if c.spellSlots and c.spellSlots[lv] then
                slotStr = c.spellSlots[lv].cur .. "/" .. c.spellSlots[lv].max
            elseif c.pactSlots and lv == c.pactSlots.level then
                slotStr = c.pactSlots.cur .. "/" .. c.pactSlots.max
            end
            local lvName = levelNames[lv] or tostring(lv)
            table.insert(columns, MakeSpellColumn(lvName .. "环(" .. slotStr .. ")", spellList))
        end
    end

    -- 契约位列 (如果有契约位且未在上方环级中显示)
    if c.pactSlots then
        local ps = c.pactSlots
        local hasInLevels = false
        if c.spells then
            for _, spell in ipairs(c.spells) do
                if spell.level == ps.level then hasInLevels = true; break end
            end
        end
        if not hasInLevels then
            -- 无对应法术时只显示信息
            table.insert(columns, MakeSpellColumn(
                "契约" .. ps.level .. "环(" .. ps.cur .. "/" .. ps.max .. ")", {}))
        end
    end

    -- 返回按钮
    table.insert(columns, UI.Panel {
        justifyContent = "flex-end",
        alignItems = "center",
        paddingHorizontal = 4,
        paddingBottom = 4,
        children = {
            ActionButton("返回", "返回战斗操作栏", "outlined",
                function() BattleUI.ShowActionMenu() end,
                {height = 28, fontSize = 10}),
        },
    })

    ReplaceChildren(spellBarPanel_, columns)
end

-- ============================================================================
-- 职业能力子菜单 (职业能力▾ 展开)
-- ============================================================================

function BattleUI.ShowFeatureActions()
    local c = BM.currentCharacter
    if not c then return end

    local features = BM.GetActivatableFeatures()
    local items = {}

    for _, f in ipairs(features) do
        local usesStr = ""
        if f.uses ~= nil and f.maxUses ~= nil then
            usesStr = " (" .. f.uses .. "/" .. f.maxUses .. ")"
        end
        local costStr = ""
        if f.actionType == "bonus" then costStr = " [附赠]"
        elseif f.actionType == "action" then costStr = " [行动]"
        elseif f.actionType == "reaction" then costStr = " [反应]"
        elseif f.actionType == "free" then costStr = " [免费]"
        end
        table.insert(items, {
            label = f.name .. usesStr .. costStr,
            tip = f.effect ~= "" and f.effect or f.name,
            variant = f.canUse and "secondary" or "outlined",
            onClick = function()
                BM.UseFeature(f.index)
                if BM.state == BM.STATE.SELECT_ACTION then
                    BattleUI.ShowActionMenu()
                end
            end,
            opts = {height = 28, fontSize = 10, disabled = not f.canUse},
        })
    end

    if #items == 0 then
        table.insert(items, {
            label = "无可用能力",
            variant = "outlined",
            onClick = function() end,
            opts = {height = 28, fontSize = 10, disabled = true},
        })
    end

    BattleUI.ShowPopup(items)
end

-- ============================================================================
-- 状态提示 (替换分栏内容为单条提示信息)
-- ============================================================================

--- 确保操作栏可见 (从法术栏等状态切换回来时需要)
local function EnsureActionBarVisible()
    if bottomBar_ then bottomBar_:Show() end
    if spellBarPanel_ then spellBarPanel_:Hide() end
end

function BattleUI.ShowMoveHint()
    EnsureActionBarVisible()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn("点击蓝色格子移动", C.MOVE_ON, true),
    })
end

function BattleUI.ShowTargetHint()
    EnsureActionBarVisible()
    local hint = "选择目标"
    local spell = BM.selectedSpell
    if spell then
        if spell.teleportRange then
            local distFt = spell.teleportRange * 5
            hint = string.format("%s — 选择传送位置 (%dft内空格)", spell.name, distFt)
        elseif spell.type == "heal" or spell.type == "buff" then
            hint = spell.name .. " — 选择友方目标"
        elseif spell.type == "aoe_save" then
            local radiusFt = (spell.aoeRadius or 4) * 5
            hint = string.format("%s — 选择落点 (%dft半径)", spell.name, radiusFt)
        else
            hint = spell.name .. " — 选择敌方目标"
        end
    elseif BM.selectedWeapon then
        hint = BM.selectedWeapon.name .. " — 选择攻击目标"
    end
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn(hint, C.GOLD, true),
    })
end

function BattleUI.ShowMultiTargetHint()
    EnsureActionBarVisible()
    local spell = BM.selectedSpell
    local cur = #BM.selectedTargets
    local max = BM.maxTargetCount
    local spellName = spell and spell.name or "法术"

    local isAlly = spell and (spell.type == "heal" or spell.type == "buff")
    local teamHint = isAlly and "友方" or "敌方"

    local hint = string.format("%s — 选择%s目标 (%d/%d)", spellName, teamHint, cur, max)

    -- 横向: [提示文字] | [撤销] [取消]
    local children = {
        UI.Label { text = hint, fontSize = 12, fontColor = C.GOLD },
    }
    if cur > 0 then
        table.insert(children, ActionButton("撤销上一个(右键)", nil, "text",
            function() BM.UndoLastMultiTarget() end,
            {height = 30, fontSize = 10, fontColor = C.TEXT_MUTED}))
    end
    table.insert(children, ActionButton("取消(ESC)", nil, "text",
        function() BM.CancelAction() end,
        {height = 30, fontSize = 10, fontColor = C.TEXT_MUTED}))

    ReplaceChildren(actionColumnsPanel_, children)
end

function BattleUI.ShowAnimatingHint()
    EnsureActionBarVisible()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn("...", C.GOLD, false),
    })
end

function BattleUI.ShowEnemyThinking()
    EnsureActionBarVisible()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn(BM.currentCharacter.name .. " 思考中...", C.ENEMY_BG, false),
    })
end

function BattleUI.ShowViewingHint(character)
    EnsureActionBarVisible()
    local isPlayer = (character.team == "player")
    local teamStr = isPlayer and "[友方]" or "[敌方]"
    local teamColor = isPlayer and {100, 220, 100, 255} or {255, 100, 100, 255}

    -- 横向: [返回] | [队伍标记+角色名] | [HP/AC] | [状态效果...]
    local children = {}

    table.insert(children, ActionButton(
        "← 返回 " .. BM.currentCharacter.name, nil, "text",
        function()
            viewingCharacter_ = nil
            BattleUI.RefreshCharInfo(BM.currentCharacter)
            if CenterCameraOnCharacter then
                CenterCameraOnCharacter(BM.currentCharacter)
            end
            BattleUI.OnStateChange(BM.state)
        end,
        {height = 30, fontSize = 10, fontColor = C.GOLD}
    ))

    table.insert(children, UI.Panel { width = 1, height = 28, backgroundColor = C.BORDER })

    table.insert(children, UI.Label { text = teamStr, fontSize = 12, fontColor = teamColor })
    table.insert(children, UI.Label {
        text = character.name,
        fontSize = 12, fontColor = {220, 220, 255, 255},
    })

    local hpRatio = character.currentHP / character.maxHP
    local hpColor = hpRatio > 0.5 and {100, 255, 100, 255} or (hpRatio > 0.25 and {255, 200, 50, 255} or {255, 80, 80, 255})
    table.insert(children, UI.Label {
        text = string.format("HP:%d/%d AC:%d", character.currentHP, character.maxHP, character.ac),
        fontSize = 11, fontColor = hpColor,
    })

    -- 状态效果
    if character.statusEffects then
        for name, effect in pairs(character.statusEffects) do
            table.insert(children, UI.Label {
                text = name, fontSize = 10, fontColor = {200, 180, 255, 255},
            })
        end
    end

    ReplaceChildren(actionColumnsPanel_, children)
end

-- ============================================================================
-- 武器/法术菜单 — 分栏视图下直接调用 ShowActionMenu
-- ============================================================================

function BattleUI.ShowWeaponMenu(data)
    -- 分栏布局下武器已直接显示, 不需要单独菜单
    BattleUI.ShowActionMenu()
end

function BattleUI.ShowSpellMenu(data)
    -- 分栏布局下法术已直接显示, 不需要单独菜单
    BattleUI.ShowActionMenu()
end

-- ============================================================================
-- 法术位等级选择 (保留为弹出式, 覆盖分栏区域)
-- ============================================================================

function BattleUI.ShowSpellLevelMenu(data)
    EnsureActionBarVisible()
    local spell = data.spell
    local levels = data.availableLevels
    local c = BM.currentCharacter

    -- 横向: [法术名 — 选择环数] | [3环(2位)] [4环(1位)] ... | [返回]
    local children = {}

    table.insert(children, UI.Label {
        text = spell.name .. " — 选择环数",
        fontSize = 12, fontColor = C.GOLD, marginRight = 4,
    })
    table.insert(children, UI.Panel { width = 1, height = 28, backgroundColor = C.BORDER })

    for _, lv in ipairs(levels) do
        local slotInfo = ""
        if c.spellSlots and c.spellSlots[lv] then
            slotInfo = "(" .. c.spellSlots[lv].cur .. "位)"
        elseif c.pactSlots and lv == c.pactSlots.level then
            slotInfo = "(契约" .. c.pactSlots.cur .. "位)"
        end
        table.insert(children, ActionButton(
            lv .. "环 " .. slotInfo, nil, "primary",
            function() BM.SelectSpellLevel(lv) end,
            {height = 30, fontSize = 11}
        ))
    end

    table.insert(children, ActionButton(
        "返回", nil, "text",
        function() BM.CancelAction() end,
        {height = 30, fontSize = 10, fontColor = C.TEXT_MUTED}
    ))

    ReplaceChildren(actionColumnsPanel_, children)
end

-- ============================================================================
-- 结果画面
-- ============================================================================

function BattleUI.ShowResult(text, color)
    EnsureActionBarVisible()
    local children = {}

    -- 标题
    table.insert(children, UI.Label {
        text = text,
        fontSize = 32,
        fontColor = color,
        marginBottom = 8,
    })

    -- 分割线
    table.insert(children, UI.Panel {
        width = "100%", height = 1,
        backgroundColor = C.BORDER,
        marginVertical = 4,
    })

    -- === 计算真实战斗数据 ===

    -- 1) 统计击杀敌人的总 XP
    local totalXP = 0
    for _, c in ipairs(BM.characters) do
        if c.team == "enemy" and not c.alive then
            totalXP = totalXP + DnD.GetXPFromCR(c.cr or 0)
        end
    end

    -- 2) 统计存活玩家数量，平分 XP
    local playerCount = 0
    for _, c in ipairs(BM.characters) do
        if c.team == "player" then
            playerCount = playerCount + 1
        end
    end
    local xpPerPlayer = playerCount > 0 and math.floor(totalXP / playerCount) or 0

    -- 3) 金币奖励: 基于总 CR 值的简化公式
    local totalGP = 0
    for _, c in ipairs(BM.characters) do
        if c.team == "enemy" and not c.alive then
            local cr = c.cr or 0
            totalGP = totalGP + math.floor(DnD.GetXPFromCR(cr) * 0.1)
        end
    end

    -- 经验值/金币
    table.insert(children, UI.Label {
        text = string.format("获得经验值: %d XP (每人 %d)", totalXP, xpPerPlayer),
        fontSize = 14,
        fontColor = C.TEXT,
    })
    table.insert(children, UI.Label {
        text = string.format("获得金币: %d GP", totalGP),
        fontSize = 14,
        fontColor = C.GOLD,
    })

    -- 角色经验进度
    table.insert(children, UI.Panel {
        width = "100%", height = 1,
        backgroundColor = C.BORDER,
        marginVertical = 4,
    })
    table.insert(children, UI.Label {
        text = "角色经验:",
        fontSize = 12,
        fontColor = C.TEXT_DIM,
        marginBottom = 2,
    })

    for _, c in ipairs(BM.characters) do
        if c.team == "player" then
            local lvl = c.level or 1
            local xpThisLevel, xpPrevLevel = DnD.GetLevelXPThresholds(lvl)
            -- 当前角色的累积 XP: 取等级起点 + 本次获得
            local baseXP = c.xp or xpPrevLevel
            local newXP = baseXP + xpPerPlayer
            -- 检测升级
            local lvlUp = newXP >= xpThisLevel and xpThisLevel > xpPrevLevel
            -- 进度条: 显示当前等级区间内的进度
            local levelRange = xpThisLevel - xpPrevLevel
            local gained = newXP - xpPrevLevel
            local barRatio = levelRange > 0 and math.min(gained / levelRange, 1.0) or 1.0

            local progressText = string.format(
                "%s  Lv%d  %d/%d XP (+%d)",
                c.name, lvl, newXP, xpThisLevel, xpPerPlayer
            )
            if lvlUp then
                progressText = progressText .. "  ↑升级!"
            end

            table.insert(children, UI.Panel {
                flexDirection = "column",
                gap = 2,
                width = "100%",
                marginBottom = 2,
                children = {
                    UI.Label {
                        text = progressText,
                        fontSize = 11,
                        fontColor = lvlUp and C.GOLD or C.TEXT,
                    },
                    UI.ProgressBar {
                        value = barRatio,
                        variant = "primary",
                        height = 6,
                        width = "100%",
                    },
                },
            })
        end
    end

    -- 继续按钮
    table.insert(children, UI.Panel {
        width = "100%", height = 1,
        backgroundColor = C.BORDER,
        marginVertical = 4,
    })
    table.insert(children, UI.Button {
        text = "继续",
        variant = "primary",
        width = 180,
        height = 40,
        fontSize = 15,
        onClick = function(self)
            local ok, SM = pcall(require, "screens.ScreenManager")
            if ok and SM then
                SM.switchTo("Hub")
            end
        end,
    })

    ReplaceChildren(resultContentPanel_, children)
    resultOverlay_:Show()
end

-- ============================================================================
-- 法术反制链 UI 逻辑
-- ============================================================================

---AWAITING_REACTION 状态下的行动栏提示
function BattleUI.ShowAwaitingReaction()
    EnsureActionBarVisible()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn("法术反制进行中...", {200, 160, 255, 255}, false),
    })
end

---法术反制链回调 (由 BM.onReactionChain 触发)
---@param chain table|nil
---@param phase string "start"|"update"|"end"|"result"
---@param resultData table|nil {originalCountered:boolean} (仅 "result" 阶段)
function BattleUI.OnReactionChain(chain, phase, resultData)
    if phase == "start" or phase == "update" then
        BattleUI.RefreshReactionModal(chain)
        reactionModal_:Show()
    elseif phase == "result" then
        -- 在 Modal 中显示最终结果, 不立即关闭
        BattleUI.ShowReactionResult(chain, resultData)
    elseif phase == "end" then
        reactionModal_:Hide()
    end
end

---在反制弹窗中显示最终结果
---@param chain table
---@param resultData table {originalCountered:boolean}
function BattleUI.ShowReactionResult(chain, resultData)
    if not chain then return end

    -- 先刷新最终链状态
    BattleUI.RefreshReactionModal(chain)

    -- 替换操作按钮区域为结果通知
    local originalCountered = resultData and resultData.originalCountered or false
    local originalLayer = chain.layers[1]
    local resultText, resultColor

    if originalCountered then
        resultText = string.format("%s 的 %s 被成功反制!",
            originalLayer.caster.name, originalLayer.spell.name)
        resultColor = {120, 255, 120, 255}
    else
        resultText = string.format("%s 的 %s 生效!",
            originalLayer.caster.name, originalLayer.spell.name)
        resultColor = {255, 180, 80, 255}
    end

    ReplaceChildren(reactionActionsPanel_, {
        UI.Panel {
            width = "100%",
            padding = 8,
            borderRadius = 6,
            backgroundColor = originalCountered and {30, 80, 30, 150} or {80, 50, 20, 150},
            justifyContent = "center",
            alignItems = "center",
            flexDirection = "column",
            gap = 4,
            children = {
                UI.Label {
                    text = resultText,
                    fontSize = 14,
                    fontColor = resultColor,
                    textAlign = "center",
                    width = "100%",
                },
                UI.Label {
                    text = "(2秒后自动关闭)",
                    fontSize = 9,
                    fontColor = C.TEXT_MUTED,
                },
            },
        },
    })
end

---刷新法术反制 Modal 内容
---@param chain table
function BattleUI.RefreshReactionModal(chain)
    if not chain then return end

    -- 颜色: 绿色=玩家阵营, 红色=敌方阵营
    local TEAM_PLAYER_COLOR = {100, 220, 100, 255}  -- 绿
    local TEAM_ENEMY_COLOR  = {240, 90, 90, 255}    -- 红
    local TEAM_PLAYER_BG    = {40, 80, 40, 100}
    local TEAM_ENEMY_BG     = {80, 40, 40, 100}

    -- === 链层可视化 ===
    local layerChildren = {}
    for i, layer in ipairs(chain.layers) do
        local indent = (i - 1) * 12
        local icon, statusText
        local textColor
        local isPlayer = (layer.caster.team == "player")
        local teamColor = isPlayer and TEAM_PLAYER_COLOR or TEAM_ENEMY_COLOR
        local bgColor = isPlayer and TEAM_PLAYER_BG or TEAM_ENEMY_BG

        if layer.type == "original" then
            icon = "▶"
            if layer.countered then
                statusText = "被反制!"
                textColor = {255, 120, 120, 255}
            else
                statusText = "施放中"
                textColor = teamColor
            end
        else
            icon = "↩"
            if layer.countered then
                statusText = "被再次反制!"
                textColor = {255, 120, 120, 255}
            elseif layer.resolved then
                statusText = layer.success and "反制成功!" or "反制失败"
                textColor = layer.success and {120, 255, 120, 255} or {255, 120, 120, 255}
            else
                statusText = "等待结果..."
                textColor = {180, 180, 255, 255}
            end
        end

        -- 构建描述: 反制层显示目标
        local teamTag = isPlayer and "[友]" or "[敌]"
        local teamTagColor = isPlayer and {100, 220, 100, 255} or {255, 70, 70, 255}
        local targetInfo = ""
        if layer.type == "counter" and i > 1 then
            local parent = chain.layers[i - 1]
            targetInfo = string.format(" → 反制%s的%s", parent.caster.name, parent.spell.name)
        end
        local restText = string.format("%s: %s (%d环)%s — %s",
            layer.caster.name, layer.spell.name, layer.castLevel, targetInfo, statusText)

        table.insert(layerChildren, UI.Panel {
            paddingLeft = indent,
            paddingVertical = 3,
            paddingHorizontal = 4,
            borderRadius = 3,
            backgroundColor = bgColor,
            marginBottom = 2,
            flexDirection = "row",
            alignItems = "center",
            children = {
                UI.Label {
                    text = icon .. " ",
                    fontSize = 11,
                    fontColor = textColor,
                },
                UI.Label {
                    text = teamTag,
                    fontSize = 11,
                    fontColor = teamTagColor,
                },
                UI.Label {
                    text = restText,
                    fontSize = 11,
                    fontColor = textColor,
                    flexShrink = 1,
                },
            }
        })
    end
    ReplaceChildren(reactionChainPanel_, layerChildren)

    -- === 操作按钮 ===
    local _, awaitingPlayer, _, pendingCounterer = BM.GetReactionChainInfo()
    local actionChildren = {}

    if awaitingPlayer and pendingCounterer then
        -- 显示当前正在被施放的法术信息
        local topLayer = chain.layers[#chain.layers]
        local topIsPlayer = (topLayer.caster.team == "player")
        local topCasterTag = topIsPlayer and "[友方]" or "[敌方]"
        local topTagColor = topIsPlayer and {100, 220, 100, 255} or {255, 70, 70, 255}

        table.insert(actionChildren, UI.Panel {
            flexDirection = "row",
            justifyContent = "center",
            width = "100%",
            marginBottom = 2,
            children = {
                UI.Label {
                    text = topCasterTag,
                    fontSize = 10,
                    fontColor = topTagColor,
                },
                UI.Label {
                    text = string.format("%s 正在施放 %s (%d环)",
                        topLayer.caster.name, topLayer.spell.name, topLayer.castLevel),
                    fontSize = 10,
                    fontColor = C.TEXT_DIM,
                },
            }
        })

        table.insert(actionChildren, UI.Label {
            text = pendingCounterer.name .. " — 是否使用法术反制？",
            fontSize = 12,
            fontColor = {220, 200, 255, 255},
            width = "100%",
            textAlign = "center",
            marginBottom = 4,
        })

        -- 可用法术位等级按钮
        local availableLevels = DnD.GetAvailableSlotLevels(pendingCounterer, 3)
        for _, lv in ipairs(availableLevels) do
            local slotInfo = ""
            if pendingCounterer.spellSlots and pendingCounterer.spellSlots[lv] then
                slotInfo = " (" .. pendingCounterer.spellSlots[lv].cur .. "位)"
            end
            table.insert(actionChildren, ActionButton(
                lv .. "环反制" .. slotInfo,
                "使用" .. lv .. "环法术位施放法术反制",
                "primary",
                function() BM.PlayerCounterAtLevel(lv) end,
                {height = 32, fontSize = 11}
            ))
        end

        -- 跳过按钮
        table.insert(actionChildren, ActionButton(
            "放弃反制",
            "不使用法术反制",
            "outlined",
            function() BM.PlayerSkipCounter() end,
            {height = 30, fontSize = 10, fontColor = C.TEXT_MUTED}
        ))
    else
        -- AI 正在决策
        table.insert(actionChildren, UI.Label {
            text = "对方正在决定是否法术反制...",
            fontSize = 11,
            fontColor = C.TEXT_DIM,
            textAlign = "center",
            width = "100%",
        })
    end

    ReplaceChildren(reactionActionsPanel_, actionChildren)
end

-- ============================================================================
-- 每帧更新 (main.lua 调用)
-- ============================================================================

---每帧更新 UI (处理 Toast 计时等)
---@param dt number
function BattleUI.Update(dt)
    BattleUI.UpdateToast(dt)
end

-- ============================================================================
-- 清理
-- ============================================================================

---设置正在查看的角色 (供 main.lua 调用)
---@param character table|nil
function BattleUI.SetViewingCharacter(character)
    viewingCharacter_ = character
end

function BattleUI.Shutdown()
    UI.Shutdown()
end

--- 战斗画面用: 仅清理战斗 UI 状态, 不调 UI.Shutdown
function BattleUI.ShutdownBattle()
    uiRoot_ = nil
    logEntries_ = {}
    viewingCharacter_ = nil
    menuBtn_ = nil
    menuPanel_ = nil
    menuVisible_ = false
    -- 清理 BM 回调
    BM.onStateChange = nil
    BM.onCombatLog = nil
    BM.onCharacterUpdate = nil
    BM.onTurnOrderUpdate = nil
    BM.onCovenStatusChange = nil
    BM.onCameraCenter = nil
    BM.onReactionChain = nil
    print("[UI] 战斗 UI 已清理 (无 Shutdown)")
end

return BattleUI
