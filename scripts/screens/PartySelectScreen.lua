-- ============================================================================
-- PartySelectScreen.lua — 队伍选择界面
-- 关联文档: docs/2.designer/08_队伍选择.md
-- 功能: 4个固定槽位选角色，ScrollView弹出选择列表，确认后进入战斗
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local Theme = require("screens.Theme")
local encounters = require("battle.data.encounters")
local characters = require("battle.data.characters")
local SaveManager = require("charbuilder.SaveManager")

local C = Theme.C

local PartySelectScreen = {}

-- ============================================================================
-- 模块状态
-- ============================================================================

local MAX_SLOTS = 4

local encId_            = nil       -- 当前遭遇 ID
local enc_              = nil       -- 当前遭遇数据
local charList_         = {}        -- SaveManager.ListCharacters() 结果
local partySlots_       = {}        -- {nil,nil,nil,nil} 四个槽位
local scrollViewTarget_ = nil       -- 当前弹出 ScrollView 的槽位索引 (1-4) 或 nil
local emptyModal_       = nil       -- 空队伍提示 Modal 引用

-- ============================================================================
-- 辅助函数
-- ============================================================================

--- 将 SaveManager 返回的职业格式 "战士 2/牧师 1" 转为策划案要求的 "2级战士 1级牧师"
-- 单职业 "战士" 只返回等级+职业名
-- 关联文档: 08_队伍选择.md §4.3 卡片显示信息
---@param classStr string 如 "战士" 或 "战士 2/牧师 1"
---@param level number 角色总等级
---@return string
local function FormatClassDisplay(classStr, level)
    if not classStr or classStr == "" then return "未知职业" end

    -- 尝试按 "/" 分割（多职业）
    local parts = {}
    for seg in classStr:gmatch("[^/]+") do
        parts[#parts + 1] = seg
    end

    if #parts <= 1 then
        -- 单职业：只有类名，无等级数字 → 用总等级
        local name = classStr:match("^%s*(.-)%s*$")  -- trim
        return string.format("%d级%s", level or 1, name)
    end

    -- 多职业：每段格式 "战士 2"
    local result = {}
    for _, seg in ipairs(parts) do
        local name, lvl = seg:match("^%s*(.-)%s+(%d+)%s*$")
        if name and lvl then
            result[#result + 1] = string.format("%s级%s", lvl, name)
        else
            -- fallback：无法解析时原样显示
            result[#result + 1] = seg:match("^%s*(.-)%s*$")
        end
    end
    return table.concat(result, " ")
end

--- 检查队伍是否为空
---@return boolean
local function IsPartyEmpty()
    for i = 1, MAX_SLOTS do
        if partySlots_[i] then return false end
    end
    return true
end

--- 收集队伍中的角色 ID 列表
---@return string[]
local function CollectPartyIds()
    local ids = {}
    for i = 1, MAX_SLOTS do
        if partySlots_[i] then
            ids[#ids + 1] = partySlots_[i].id
        end
    end
    return ids
end

-- forward declarations
local BuildUI
local CreateCharacterPicker

-- ============================================================================
-- 卡片组件
-- ============================================================================

--- 构建空槽位卡片
-- 关联文档: 08_队伍选择.md §5.3.2 空卡片
---@param slotIndex number 1-4
---@return table UI 节点
local function CreateEmptySlot(slotIndex)
    local fontSize = 14
    local emptyFontSize = 18
    local cardChildren = {
        UI.Label {
            text = "+ 选择角色",
            fontSize = emptyFontSize,
            fontColor = C.TEXT_DIM,
            textAlign = "center",
        },
    }

    -- 当前槽位正在弹出选择列表时，将 picker 内嵌为 absolute 子元素
    if scrollViewTarget_ == slotIndex then
        cardChildren[#cardChildren + 1] = CreateCharacterPicker(slotIndex)
    end

    return UI.Panel {
        width = 160,
        height = math.floor(fontSize * 4),
        backgroundColor = C.SLOT_EMPTY,
        borderRadius = 8,
        borderWidth = 1,
        borderColor = C.BORDER,
        borderStyle = "dashed",
        justifyContent = "center",
        alignItems = "center",
        cursor = "pointer",
        overflow = "visible",
        onClick = function(self)
            scrollViewTarget_ = slotIndex
            BuildUI()
        end,
        children = cardChildren,
    }
end

--- 构建已选角色卡片
-- 关联文档: 08_队伍选择.md §5.3.2 非空卡片
---@param slotIndex number 1-4
---@param meta table 角色元数据
---@return table UI 节点
local function CreateFilledSlot(slotIndex, meta)
    local classDisplay = FormatClassDisplay(meta.class, meta.level)
    local fontSize = 14

    local cardChildren = {
        -- 右上角 X 按钮
        -- 关联文档: 08_队伍选择.md §5.3.2 卡片右上角 X 按钮
        UI.Panel {
            position = "absolute",
            top = -6,
            right = -6,
            width = 16,
            height = 16,
            borderRadius = 8,
            backgroundColor = C.DANGER,
            justifyContent = "center",
            alignItems = "center",
            cursor = "pointer",
            onClick = function(self)
                partySlots_[slotIndex] = nil
                scrollViewTarget_ = nil
                BuildUI()
            end,
            children = {
                UI.Label {
                    text = "X",
                    fontSize = 9,
                    fontColor = C.TEXT,
                    textAlign = "center",
                },
            },
        },

        -- 角色名（第一行）
        UI.Label {
            text = meta.name or "???",
            fontSize = fontSize,
            fontColor = C.GOLD,
            textAlign = "center",
        },
        -- 职业等级（第二行）
        UI.Label {
            text = classDisplay,
            fontSize = 12,
            fontColor = C.TEXT_DIM,
            textAlign = "center",
        },
    }

    -- 当前槽位正在弹出选择列表时，将 picker 内嵌为 absolute 子元素
    if scrollViewTarget_ == slotIndex then
        cardChildren[#cardChildren + 1] = CreateCharacterPicker(slotIndex)
    end

    return UI.Panel {
        width = 160,
        height = math.floor(fontSize * 4),
        backgroundColor = C.SLOT_FILL,
        borderRadius = 8,
        borderWidth = 1,
        borderColor = C.GOLD,
        justifyContent = "center",
        alignItems = "center",
        cursor = "pointer",
        overflow = "visible",
        onClick = function(self)
            scrollViewTarget_ = slotIndex
            BuildUI()
        end,
        children = cardChildren,
    }
end

-- ============================================================================
-- ScrollView 弹出角色选择列表
-- ============================================================================

--- 构建弹出的角色选择列表（内嵌在槽位卡片内，absolute 向上弹出）
-- 关联文档: 08_队伍选择.md §5.3.3 ScrollView 角色选择列表
---@param targetSlot number 目标槽位索引
---@return table UI 节点（列表面板，absolute 定位在卡片上方）
CreateCharacterPicker = function(targetSlot)
    -- 收集已被其他槽位选中的角色 ID，用于去重
    local usedIds = {}
    for i = 1, MAX_SLOTS do
        if i ~= targetSlot and partySlots_[i] then
            usedIds[partySlots_[i].id] = true
        end
    end

    -- 构建角色列表条目（排除已选角色）
    local items = {}
    for _, meta in ipairs(charList_) do
        if usedIds[meta.id] then goto continue end
        local classDisplay = FormatClassDisplay(meta.class, meta.level)
        items[#items + 1] = UI.Panel {
            width = "100%",
            paddingTop = 6,
            paddingBottom = 6,
            paddingLeft = 12,
            paddingRight = 12,
            backgroundColor = C.BG_MID,
            borderBottomWidth = 1,
            borderColor = C.BORDER,
            cursor = "pointer",
            onClick = function(self)
                partySlots_[targetSlot] = meta
                scrollViewTarget_ = nil
                BuildUI()
            end,
            children = {
                UI.Panel {
                    flexDirection = "row",
                    justifyContent = "space-between",
                    alignItems = "center",
                    children = {
                        UI.Label {
                            text = meta.name or "???",
                            fontSize = 13,
                            fontColor = C.GOLD,
                        },
                        UI.Label {
                            text = classDisplay,
                            fontSize = 11,
                            fontColor = C.TEXT_DIM,
                        },
                    },
                },
            },
        }
        ::continue::
    end

    -- 空角色库提示
    if #items == 0 then
        items[1] = UI.Panel {
            width = "100%",
            padding = 12,
            alignItems = "center",
            children = {
                UI.Label {
                    text = "暂无角色，请先创建",
                    fontSize = 12,
                    fontColor = C.TEXT_DIM,
                },
            },
        }
    end

    -- 列表面板：absolute 定位在卡片正上方，左对齐，自适应内容高度
    return UI.Panel {
        position = "absolute",
        bottom = "100%",   -- 底边贴合卡片顶边（左下角对齐卡片左上角）
        left = 0,
        width = 200,
        maxHeight = 240,
        backgroundColor = C.BG_DARK,
        borderRadius = 6,
        borderWidth = 1,
        borderColor = C.GOLD,
        overflow = "hidden",
        onClick = function(self)
            -- 阻止点击穿透到遮罩层
        end,
        children = {
            -- 角色列表（内容少时自适应高度，多时滚动）
            UI.ScrollView {
                maxHeight = 240,
                children = items,
            },
        },
    }
end

-- ============================================================================
-- UI 构建
-- ============================================================================

BuildUI = function()
    -- 构建 4 个槽位卡片
    local slotCards = {}
    for i = 1, MAX_SLOTS do
        if partySlots_[i] then
            slotCards[i] = CreateFilledSlot(i, partySlots_[i])
        else
            slotCards[i] = CreateEmptySlot(i)
        end
    end

    -- 主内容
    local contentChildren = {
        -- 关联文档: 08_队伍选择.md §5.1 背景图适配规则
        -- 全屏背景图，absolute 铺底，cover 模式（高度优先，保持宽高比）
        UI.Panel {
            position = "absolute",
            top = 0,
            left = 0,
            width = "100%",
            height = "100%",
            backgroundImage = "image/bkg_enter_battle.png",
            backgroundFit = "cover",
        },

        -- 关联文档: 08_队伍选择.md §5.3.1 顶部状态条
        Theme.TopBar("组建队伍", "BattleSelect"),

        -- 中部留白区域
        UI.Panel {
            flexGrow = 1,
            flexBasis = 0,
        },

        -- 推荐人数提示
        UI.Panel {
            alignItems = "center",
            marginBottom = 8,
            children = (enc_ and enc_.recommendedPlayers) and {
                UI.Label {
                    text = string.format("本次遭遇推荐 %d 人", enc_.recommendedPlayers),
                    fontSize = 14,
                    fontColor = C.GOLD,
                },
            } or {},
        },

        -- 关联文档: 08_队伍选择.md §5.3.2 角色卡片槽位
        UI.Panel {
            flexDirection = "row",
            justifyContent = "space-evenly",
            alignItems = "center",
            paddingLeft = 20,
            paddingRight = 20,
            marginBottom = 16,
            children = slotCards,
        },

        -- 关联文档: 08_队伍选择.md §5.3.4 底部按钮行
        UI.Panel {
            flexDirection = "row",
            justifyContent = "center",
            alignItems = "center",
            gap = 16,
            paddingBottom = 24,
            children = {
                -- 快速组队按钮：用未选角色自动填满空槽位
                UI.Button {
                    text = "快速组队",
                    variant = "outline",
                    width = 140,
                    height = 44,
                    fontSize = 16,
                    onClick = function(self)
                        -- 收集已选角色 ID
                        local usedIds = {}
                        for i = 1, MAX_SLOTS do
                            if partySlots_[i] then
                                usedIds[partySlots_[i].id] = true
                            end
                        end
                        -- 用未选角色依次填满空槽位
                        local available = {}
                        for _, meta in ipairs(charList_) do
                            if not usedIds[meta.id] then
                                available[#available + 1] = meta
                            end
                        end
                        local ai = 1
                        for i = 1, MAX_SLOTS do
                            if not partySlots_[i] and ai <= #available then
                                partySlots_[i] = available[ai]
                                ai = ai + 1
                            end
                        end
                        scrollViewTarget_ = nil
                        BuildUI()
                    end,
                },
                UI.Button {
                    text = "进入游戏",
                    variant = "secondary",
                    width = 200,
                    height = 44,
                    fontSize = 16,
                    onClick = function(self)
                        -- 关联文档: 08_队伍选择.md §5.3.4 点击逻辑
                        if IsPartyEmpty() then
                            if emptyModal_ then
                                emptyModal_:Open()
                            end
                            return
                        end

                        -- 加载选中角色的完整数据
                        local customParty = {}
                        local ids = CollectPartyIds()
                        for _, charId in ipairs(ids) do
                            local bcc = SaveManager.LoadCharacter(charId)
                            if bcc then
                                local template = bcc:toBattleTemplate()
                                template._bccId = charId
                                customParty[#customParty + 1] = template
                            else
                                print(string.format("[PartySelectScreen] 无法加载角色: %s", charId))
                            end
                        end

                        if #customParty == 0 then
                            print("[PartySelectScreen] 错误: 没有成功加载任何角色")
                            return
                        end

                        print(string.format("[PartySelectScreen] 出发! 队伍 %d 人", #customParty))
                        SM.switchTo("Battle", {
                            encounterId = encId_,
                            customParty = customParty,
                        })
                    end,
                },
            },
        },
    }

    -- 全屏透明遮罩层：插入到背景图之后（低 z-order），
    -- 使槽位行及其内嵌 picker 渲染在遮罩之上，点击 picker 项目时不被遮挡
    if scrollViewTarget_ then
        table.insert(contentChildren, 2, UI.Panel {
            position = "absolute",
            top = 0,
            left = 0,
            width = "100%",
            height = "100%",
            cursor = "pointer",
            onClick = function(self)
                scrollViewTarget_ = nil
                BuildUI()
            end,
        })
    end

    local root = UI.Panel {
        width = "100%",
        height = "100%",
        children = contentChildren,
    }

    -- 空队伍提示 Modal
    -- 关联文档: 08_队伍选择.md §5.3.4 空队伍提示
    emptyModal_ = UI.Modal {
        isOpen = false,
        title = "提示",
        size = "sm",
        closeOnOverlay = true,
        showCloseButton = true,
        children = {
            UI.Panel {
                alignItems = "center",
                padding = 16,
                children = {
                    UI.Label {
                        text = "当前队伍为空",
                        fontSize = 16,
                        fontColor = C.TEXT,
                        marginBottom = 16,
                    },
                    UI.Button {
                        text = "确定",
                        variant = "primary",
                        width = 120,
                        height = 36,
                        fontSize = 14,
                        onClick = function(self)
                            emptyModal_:Close()
                        end,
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

function PartySelectScreen.Init(params)
    SM.restoreBackgroundViewport()

    encId_ = params and params.encounterId or "hag_coven"
    enc_ = encounters[encId_]
    if not enc_ then
        -- 关联文档: 08_队伍选择.md §6.3 异常处理 — 遭遇 ID 无效
        print("[PartySelectScreen] 错误: 未找到遭遇战 " .. tostring(encId_))
        SM.switchTo("BattleSelect")
        return
    end

    -- 关联文档: 08_队伍选择.md §4.1 运行时状态 — 初始化
    partySlots_ = { nil, nil, nil, nil }
    scrollViewTarget_ = nil
    emptyModal_ = nil

    SaveManager.Init(function()
        charList_ = SaveManager.ListCharacters()
        BuildUI()
        print(string.format("[PartySelectScreen] 队伍选择画面已加载: %s, 可选角色: %d", encId_, #charList_))
    end)
end

function PartySelectScreen.Shutdown()
    encId_ = nil
    enc_ = nil
    charList_ = {}
    partySlots_ = {}
    scrollViewTarget_ = nil
    emptyModal_ = nil
    print("[PartySelectScreen] 队伍选择画面已卸载")
end

return PartySelectScreen
