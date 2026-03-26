-- ============================================================================
-- BattleUI.lua — 战斗 UI (BG3 风格重构版)
-- 顶部行动条 + 右侧战斗日志抽屉 + 底部BG3角色面板
-- ============================================================================

local UI = require("urhox-libs/UI")
local BM = require("BattleManager")
local DnD = require("DnDRules")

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
local portraitACLabel_ = nil
-- 中: 资源指示 + 行动/技能栏
local resourcePanel_ = nil
local actionColumnsScroll_ = nil  -- 行动分栏横向滚动容器
local actionColumnsPanel_ = nil  -- 行动分栏内容面板
-- 右: 法术位指示
local slotsPanel_ = nil
local statusPanel_ = nil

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

-- Toast 通知
local toastPanel_ = nil
local toastTimer_ = 0
local toastVisible_ = false

local logEntries_ = {}
local viewingCharacter_ = nil  -- 正在查看的非当前回合角色 (nil = 查看当前角色)
local MAX_LOG_ENTRIES = 80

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
        gap = 3,
        flexShrink = 1,
        flexWrap = "wrap",
        children = {},
    }

    covenLabel_ = UI.Label {
        text = "",
        fontSize = 10,
        fontColor = C.COVEN_ON,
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
                children = { turnInfoLabel_, covenLabel_ },
            },
            turnOrderPanel_,
        }
    }
end

-- ============================================================================
-- 底部栏: BG3 风格 (角色肖像 | 资源 | 行动/法术栏 | 法术位)
-- ============================================================================

function BattleUI.CreateBottomBar()
    -- === 左: 角色肖像区 ===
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
    portraitACLabel_ = UI.Label {
        text = "AC: -",
        fontSize = 10,
        fontColor = C.TEXT_DIM,
    }

    portraitPanel_ = UI.Panel {
        width = 130,
        flexDirection = "column",
        gap = 2,
        padding = 6,
        backgroundColor = C.BG_LIGHT,
        borderRadius = 6,
        children = {
            portraitNameLabel_,
            portraitClassLabel_,
            portraitHPBar_,
            portraitHPLabel_,
            portraitACLabel_,
        }
    }
    local portraitPanel = portraitPanel_

    -- === 中左: 资源指示器 (行动/附赠/反应/移动) ===
    resourcePanel_ = UI.Panel {
        flexDirection = "column",
        gap = 2,
        width = 72,
        padding = 4,
        children = {},
    }

    -- === 中: 行动分栏 (横向滚动 + 各栏纵向滚动) ===
    actionColumnsPanel_ = UI.Panel {
        flexDirection = "row",
        gap = 6,
        alignItems = "flex-start",
        children = {},
    }
    actionColumnsScroll_ = UI.ScrollView {
        flex = 1,
        flexShrink = 1,
        maxHeight = 120,
        scrollX = true,
        scrollY = false,
        showScrollbar = true,
        children = { actionColumnsPanel_ },
    }

    -- === 右: 法术位 + 状态效果 ===
    slotsPanel_ = UI.Panel {
        flexDirection = "column",
        gap = 2,
        children = {},
    }
    statusPanel_ = UI.Panel {
        flexDirection = "row",
        gap = 3,
        flexWrap = "wrap",
        children = {},
    }

    local rightInfoPanel = UI.Panel {
        width = 110,
        flexDirection = "column",
        gap = 3,
        padding = 4,
        children = {
            slotsPanel_,
            statusPanel_,
        }
    }

    -- === 组合底部栏 ===
    bottomBar_ = UI.Panel {
        position = "absolute",
        bottom = 6, left = 6, right = 50,
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        padding = 6,
        flexDirection = "column",
        gap = 4,
        children = {
            UI.Panel {
                flexDirection = "row",
                gap = 6,
                alignItems = "flex-start",
                children = {
                    portraitPanel,
                    resourcePanel_,
                    actionColumnsScroll_,
                    rightInfoPanel,
                },
            },
        }
    }
    return bottomBar_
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

    resultOverlay_ = UI.Panel {
        position = "absolute",
        top = 0, left = 0, right = 0, bottom = 0,
        backgroundColor = {0, 0, 0, 160},
        justifyContent = "center",
        alignItems = "center",
        visible = false,
        children = {
            resultTextLabel_,
            UI.Button {
                text = "Return to Hub",
                variant = "primary",
                width = 200,
                height = 44,
                fontSize = 16,
                marginTop = 24,
                onClick = function(self)
                    local ok, SM = pcall(require, "screens.ScreenManager")
                    if ok and SM then
                        SM.switchTo("Hub")
                    end
                end,
            },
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
        BattleUI.RefreshCharInfo(c)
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
    if portraitPanel_ then
        portraitPanel_:SetStyle({ backgroundColor = panelBg })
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

    -- AC + 额外信息
    local acParts = { "AC: " .. c.ac }
    if c.arcaneWard and c.arcaneWard > 0 then
        table.insert(acParts, "结界:" .. c.arcaneWard .. "/" .. (c.arcaneWardMax or 0))
    end
    if c.tempHP and c.tempHP > 0 then
        table.insert(acParts, "临时HP:" .. c.tempHP)
    end
    portraitACLabel_:SetText(table.concat(acParts, " | "))

    -- 资源指示器
    BattleUI.RefreshResources(c)
    -- 法术位
    BattleUI.RefreshSpellSlots(c)
    -- 状态效果
    BattleUI.RefreshStatusEffects(c)
end

function BattleUI.RefreshResources(c)
    local items = {}

    local function dot(label, on, colorOn)
        table.insert(items, UI.Label {
            text = (on and "● " or "○ ") .. label,
            fontSize = 9,
            fontColor = on and colorOn or C.OFF,
        })
    end

    dot("行动", c.hasAction, C.ACTION_ON)
    dot("附赠", c.hasBonusAction, C.BONUS_ON)
    dot("反应", c.hasReaction, C.REACT_ON)

    table.insert(items, UI.Label {
        text = "移动:" .. math.floor(c.movementLeft) .. "/" .. c.speed,
        fontSize = 9,
        fontColor = c.movementLeft >= 1 and C.MOVE_ON or C.OFF,
    })

    ReplaceChildren(resourcePanel_, items)
end

function BattleUI.RefreshSpellSlots(c)
    local children = {}

    -- 普通法术位
    if c.spellSlots then
        local hasAny = false
        for lv = 1, 9 do
            if c.spellSlots[lv] then hasAny = true end
        end
        if hasAny then
            for lv = 1, 9 do
                local s = c.spellSlots[lv]
                if s then
                    local dots = ""
                    for i = 1, s.max do
                        dots = dots .. (i <= s.cur and "◆" or "◇")
                    end
                    table.insert(children, UI.Label {
                        text = lv .. "环" .. dots,
                        fontSize = 8,
                        fontColor = s.cur > 0 and {170, 140, 240, 255} or C.OFF,
                    })
                end
            end
        end
    end

    -- 契约位
    if c.pactSlots then
        local ps = c.pactSlots
        local dots = ""
        for i = 1, ps.max do
            dots = dots .. (i <= ps.cur and "◆" or "◇")
        end
        table.insert(children, UI.Label {
            text = "契约(" .. ps.level .. "环)" .. dots,
            fontSize = 8,
            fontColor = ps.cur > 0 and {90, 190, 170, 255} or C.OFF,
        })
    end

    ReplaceChildren(slotsPanel_, children)
end

function BattleUI.RefreshStatusEffects(c)
    local children = {}
    local effects = BM.GetStatusEffects(c)
    if #effects > 0 then
        for _, effect in ipairs(effects) do
            local label = BM.GetStatusEffectName(effect.type)
            local cat = BM.GetStatusEffectCategory(effect.type)

            local chipColor = "default"
            if cat == "buff" then chipColor = "success"
            elseif cat == "debuff" then chipColor = "error"
            end

            -- 持续时间显示
            local durStr = ""
            if effect.duration and effect.duration > 0 then
                durStr = " " .. effect.duration .. "轮"
            end

            -- 专注标记
            local concStr = ""
            if effect.concentration then concStr = " [专注]" end

            table.insert(children, UI.Tooltip {
                content = label .. durStr .. concStr .. "\n来源: " .. (effect.source or "?"),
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
    for i, c in ipairs(turnOrder) do
        local isCurrent = (i == currentIndex)
        local bgColor
        if not c.alive then
            bgColor = C.DEAD_BG
        elseif isCurrent then
            bgColor = C.CURRENT_BG
        elseif c.team == "player" then
            bgColor = C.PLAYER_BG
        else
            bgColor = C.ENEMY_BG
        end

        local nameStr = c.name
        if not c.alive then nameStr = nameStr .. " ✕" end

        -- 当前回合角色加粗边框 (友方绿色, 敌方红色)
        local borderW = 0
        local borderCol = {0, 0, 0, 0}
        if isCurrent and c.alive then
            borderW = 2
            if c.team == "player" then
                borderCol = {80, 220, 80, 255}   -- 绿色
            else
                borderCol = {240, 70, 70, 255}    -- 红色
            end
        end

        -- 捕获循环变量
        local charRef = c

        table.insert(children, UI.Panel {
            paddingHorizontal = 6,
            paddingVertical = 3,
            borderRadius = 4,
            backgroundColor = bgColor,
            borderWidth = borderW,
            borderColor = borderCol,
            cursor = c.alive and "pointer" or "default",
            onClick = function(self)
                if not charRef.alive then return end
                -- 相机移动到该角色
                if CenterCameraOnCharacter then
                    CenterCameraOnCharacter(charRef)
                end
                -- 显示该角色状态信息
                BattleUI.RefreshCharInfo(charRef)
                if charRef == BM.currentCharacter then
                    -- 点回当前角色 → 恢复操作面板
                    viewingCharacter_ = nil
                    BattleUI.OnStateChange(BM.state)
                else
                    -- 查看其他角色 → 显示查看提示
                    viewingCharacter_ = charRef
                    BattleUI.ShowViewingHint(charRef)
                end
            end,
            children = {
                UI.Label {
                    text = nameStr,
                    fontSize = 10,
                    fontColor = {255, 255, 255, c.alive and 255 or 100},
                },
            }
        })
    end
    ReplaceChildren(turnOrderPanel_, children)
end

-- ============================================================================
-- 战斗日志刷新
-- ============================================================================

function BattleUI.RefreshCombatLog()
    local startIdx = math.max(1, #logEntries_ - 30)
    local children = {}
    for i = startIdx, #logEntries_ do
        table.insert(children, UI.Label {
            text = logEntries_[i],
            fontSize = 9,
            fontColor = C.TEXT_DIM,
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

---构建"信息提示"单栏 (用于 move hint / target hint / animating 等)
---@param text string
---@param textColor table
---@param showCancel boolean|nil
local function MakeHintColumn(text, textColor, showCancel)
    local children = {
        UI.Label {
            text = text,
            fontSize = 11,
            fontColor = textColor,
        },
    }
    if showCancel then
        table.insert(children, ActionButton("取消", nil, "text",
            function() BM.CancelAction() end,
            {height = 28, fontSize = 10, fontColor = C.TEXT_MUTED}))
    end
    return UI.Panel {
        flexDirection = "column",
        gap = 4,
        padding = 6,
        justifyContent = "center",
        children = children,
    }
end

-- ============================================================================
-- 行动菜单 (分栏布局: 基础动作 | 武器 | 戏法 | 1环 | 2环 ...)
-- ============================================================================

function BattleUI.ShowActionMenu()
    local c = BM.currentCharacter
    if not c then return end

    local columns = {}

    -- ====== 基础动作栏 ======
    local basicButtons = {}
    local actions = BM.GetAvailableActions()
    for _, action in ipairs(actions) do
        -- 跳过 attack 和 spell, 直接展开到武器/法术栏
        if action.id ~= "attack" and action.id ~= "spell" then
            local label = action.id == "move" and ("移动(" .. math.floor(c.movementLeft) .. "格)")
                or action.id == "dash" and ("疾跑(+" .. c.speed .. "格)")
                or action.id == "endturn" and "结束回合"
                or action.label
            local variant = action.id == "endturn" and "outlined" or "secondary"
            local tip = action.id == "move" and "消耗移动力移动到相邻格子"
                or action.id == "dash" and "消耗行动, 获得额外移动力"
                or action.id == "endturn" and "结束当前角色的回合"
                or nil
            table.insert(basicButtons, {
                label = label, tip = tip, variant = variant,
                onClick = function() BM.SelectAction(action.id) end,
            })
        end
    end
    if #basicButtons > 0 then
        table.insert(columns, MakeColumn("基础", C.TEXT_MUTED, basicButtons, 72))
    end

    -- ====== 武器栏 ======
    if c.weapons and #c.weapons > 0 and c.hasAction then
        local weaponButtons = {}
        for i, weapon in ipairs(c.weapons) do
            local label = weapon.name
            local tip = weapon.damageCount .. "d" .. weapon.damageDice
            if weapon.damageMod ~= 0 then
                tip = tip .. string.format("%+d", weapon.damageMod)
            end
            tip = tip .. " " .. (weapon.damageType or "")
            if weapon.range > 1 then
                label = label .. "(" .. weapon.range .. "格)"
                tip = tip .. ", 射程" .. weapon.range .. "格"
            end
            if weapon.properties then
                tip = tip .. "\n特性: " .. weapon.properties
            end
            local enabled = not (weapon.ammo and weapon.ammo <= 0)
            table.insert(weaponButtons, {
                label = label, tip = tip,
                variant = enabled and "secondary" or "outlined",
                onClick = function()
                    -- 通过 SetState 设置状态, 然后直接选择武器
                    BM.state = BM.STATE.CHOOSE_WEAPON
                    BM.SelectWeapon(i)
                end,
                opts = {height = 28, fontSize = 10, disabled = not enabled},
            })
        end
        table.insert(columns, MakeColumn("武器", C.GOLD, weaponButtons, 80))
    end

    -- ====== 戏法栏 ======
    if c.cantrips and #c.cantrips > 0 and c.hasAction then
        local cantripButtons = {}
        for i, cantrip in ipairs(c.cantrips) do
            if cantrip.type ~= "utility" or cantrip.name == "小幻术" then
                local label = cantrip.name
                local tip = cantrip.effect or ""
                if cantrip.damageCount then
                    tip = cantrip.damageCount .. "d" .. cantrip.damageDice .. " " .. (cantrip.damageType or "") .. "\n" .. tip
                end
                if cantrip.range then
                    tip = tip .. "\n射程: " .. cantrip.range .. "格"
                end
                table.insert(cantripButtons, {
                    label = label, tip = tip, variant = "secondary",
                    onClick = function()
                        BM.state = BM.STATE.CHOOSE_SPELL
                        BM.SelectSpell("cantrip", i)
                    end,
                })
            end
        end
        if #cantripButtons > 0 then
            table.insert(columns, MakeColumn("戏法", {150, 200, 255, 255}, cantripButtons, 80))
        end
    end

    -- ====== 各环级法术栏 ======
    if c.spells and #c.spells > 0 and c.hasAction then
        local spellsByLevel = {}
        for i, spell in ipairs(c.spells) do
            if not spell.isReaction then
                local lv = spell.level or 0
                if not spellsByLevel[lv] then spellsByLevel[lv] = {} end
                table.insert(spellsByLevel[lv], {spell = spell, index = i})
            end
        end

        local levels = {}
        for lv, _ in pairs(spellsByLevel) do
            table.insert(levels, lv)
        end
        table.sort(levels)

        for _, lv in ipairs(levels) do
            local colTitle
            local colColor = {180, 140, 255, 255}
            if lv == 0 then
                colTitle = "随意"
            else
                local slotInfo = ""
                if c.spellSlots and c.spellSlots[lv] then
                    slotInfo = " " .. c.spellSlots[lv].cur .. "/" .. c.spellSlots[lv].max
                end
                colTitle = lv .. "环" .. slotInfo
            end

            local spellButtons = {}
            for _, entry in ipairs(spellsByLevel[lv]) do
                local spell = entry.spell
                local idx = entry.index
                local hasSlot = (lv == 0) or spell.atWill or DnD.HasSpellSlot(c, lv)

                local label = spell.name
                if spell.isBonusAction then label = label .. " [附赠]" end

                local tip = spell.effect or ""
                if spell.damageCount then
                    tip = spell.damageCount .. "d" .. spell.damageDice .. " " .. (spell.damageType or "") .. "\n" .. tip
                end
                if spell.range then
                    tip = tip .. "\n射程: " .. spell.range .. "格"
                end
                if spell.concentration then
                    tip = tip .. "\n需要专注"
                end

                table.insert(spellButtons, {
                    label = label, tip = tip,
                    variant = hasSlot and "primary" or "outlined",
                    onClick = function()
                        BM.state = BM.STATE.CHOOSE_SPELL
                        BM.SelectSpell("spell", idx)
                    end,
                    opts = {height = 28, fontSize = 10, disabled = not hasSlot},
                })
            end
            table.insert(columns, MakeColumn(colTitle, colColor, spellButtons, 80))
        end
    end

    ReplaceChildren(actionColumnsPanel_, columns)
end

-- ============================================================================
-- 状态提示 (替换分栏内容为单条提示信息)
-- ============================================================================

function BattleUI.ShowMoveHint()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn("点击蓝色格子移动", C.MOVE_ON, true),
    })
end

function BattleUI.ShowTargetHint()
    local hint = "选择目标"
    local spell = BM.selectedSpell
    if spell then
        if spell.type == "heal" or spell.type == "buff" then
            hint = "选择友方目标"
        elseif spell.type == "aoe_save" then
            hint = "选择范围中心点"
        else
            hint = "选择敌方目标"
        end
    end
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn(hint, C.GOLD, true),
    })
end

function BattleUI.ShowAnimatingHint()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn("...", C.GOLD, false),
    })
end

function BattleUI.ShowEnemyThinking()
    ReplaceChildren(actionColumnsPanel_, {
        MakeHintColumn(BM.currentCharacter.name .. " 思考中...", C.ENEMY_BG, false),
    })
end

function BattleUI.ShowViewingHint(character)
    local isPlayer = (character.team == "player")
    local teamStr = isPlayer and "[友方]" or "[敌方]"
    local teamColor = isPlayer and {100, 220, 100, 255} or {255, 100, 100, 255}

    -- 收集状态效果信息
    local statusLines = {}
    if character.statusEffects then
        for name, effect in pairs(character.statusEffects) do
            local src = effect.source and (" ← " .. effect.source) or ""
            table.insert(statusLines, "  " .. name .. src)
        end
    end

    local children = {}
    table.insert(children, UI.Panel {
        flexDirection = "row", gap = 2,
        children = {
            UI.Label { text = teamStr, fontSize = 12, fontColor = teamColor },
            UI.Label {
                text = character.name .. " 的状态",
                fontSize = 12,
                fontColor = {220, 220, 255, 255},
            },
        }
    })

    -- HP / AC
    local hpRatio = character.currentHP / character.maxHP
    local hpColor = hpRatio > 0.5 and {100, 255, 100, 255} or (hpRatio > 0.25 and {255, 200, 50, 255} or {255, 80, 80, 255})
    table.insert(children, UI.Label {
        text = string.format("HP: %d/%d  AC: %d", character.currentHP, character.maxHP, character.ac),
        fontSize = 11, fontColor = hpColor,
    })

    -- 状态效果
    if #statusLines > 0 then
        table.insert(children, UI.Label {
            text = "状态效果:", fontSize = 10, fontColor = C.TEXT_DIM,
        })
        for _, line in ipairs(statusLines) do
            table.insert(children, UI.Label {
                text = line, fontSize = 10, fontColor = {200, 180, 255, 255},
            })
        end
    end

    -- 返回提示
    table.insert(children, ActionButton(
        "返回 " .. BM.currentCharacter.name,
        "返回当前回合角色",
        "text",
        function()
            viewingCharacter_ = nil
            BattleUI.RefreshCharInfo(BM.currentCharacter)
            if CenterCameraOnCharacter then
                CenterCameraOnCharacter(BM.currentCharacter)
            end
            BattleUI.OnStateChange(BM.state)
        end,
        {height = 28, fontSize = 10, fontColor = C.GOLD}
    ))

    ReplaceChildren(actionColumnsPanel_, {
        UI.Panel {
            flexDirection = "column",
            gap = 4,
            padding = 8,
            children = children,
        }
    })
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
    local spell = data.spell
    local levels = data.availableLevels
    local c = BM.currentCharacter

    local buttons = {}
    for _, lv in ipairs(levels) do
        local slotInfo = ""
        if c.spellSlots and c.spellSlots[lv] then
            slotInfo = "(" .. c.spellSlots[lv].cur .. "位)"
        elseif c.pactSlots and lv == c.pactSlots.level then
            slotInfo = "(契约" .. c.pactSlots.cur .. "位)"
        end
        local label = lv .. "环 " .. slotInfo
        table.insert(buttons, {
            label = label, variant = "primary",
            onClick = function() BM.SelectSpellLevel(lv) end,
            opts = {height = 30, fontSize = 11},
        })
    end
    table.insert(buttons, {
        label = "返回", variant = "text",
        onClick = function() BM.CancelAction() end,
        opts = {height = 24, fontSize = 9, fontColor = C.TEXT_MUTED},
    })

    ReplaceChildren(actionColumnsPanel_, {
        MakeColumn(spell.name .. " — 选择环数", C.GOLD, buttons, 120),
    })
end

-- ============================================================================
-- 结果画面
-- ============================================================================

function BattleUI.ShowResult(text, color)
    resultOverlay_:Show()
    resultTextLabel_:SetText(text)
    resultTextLabel_:SetFontColor(color)
end

-- ============================================================================
-- 法术反制链 UI 逻辑
-- ============================================================================

---AWAITING_REACTION 状态下的行动栏提示
function BattleUI.ShowAwaitingReaction()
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
