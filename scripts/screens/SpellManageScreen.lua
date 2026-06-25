-- ============================================================================
-- SpellManageScreen.lua — 调整法术界面
-- 长休时修改准备法术列表
-- 法师: 从法术书中选择; 牧师: 从完整法术列表选择
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local SaveManager = require("charbuilder.SaveManager")
local Classes = require("charbuilder.data.classes")
local SpellsBuilder = require("charbuilder.data.spells_builder")

local SpellManageScreen = {}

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
    PURPLE     = {180, 140, 255, 255},
    LOCKED     = {120, 100, 80, 200},
    SELECTED   = {60, 120, 60, 255},
    UNSELECTED = {50, 42, 62, 255},
}

---@type table|nil
local root_ = nil
---@type table|nil  -- BCC instance
local char_ = nil
---@type string|nil
local charId_ = nil
---@type string
local returnTo_ = "CharLibrary"
---@type table|nil
local returnParams_ = nil

-- ============================================================================
-- 辅助: 构建法术选择芯片
-- ============================================================================

--- 构建可切换的法术芯片
---@param label string
---@param selected boolean
---@param locked boolean 是否锁定(始终准备的领域法术)
---@param onClick function|nil
---@return table UI widget
local function SpellChip(label, selected, locked, onClick)
    local bg = locked and C.LOCKED or (selected and C.SELECTED or C.UNSELECTED)
    local border = selected and C.GOLD or C.BORDER
    local textColor = locked and C.TEXT_DIM or C.TEXT
    local prefix = locked and "🔒 " or (selected and "✓ " or "")

    return UI.Panel {
        paddingHorizontal = 10, paddingVertical = 5,
        backgroundColor = bg,
        borderRadius = 4, borderWidth = 1, borderColor = border,
        cursor = locked and "default" or "pointer",
        onClick = (not locked and onClick) and function(self)
            onClick(self)
        end or nil,
        children = {
            UI.Label {
                text = prefix .. label,
                fontSize = 13,
                fontColor = textColor,
                pointerEvents = "none",
            },
        },
    }
end

-- ============================================================================
-- 构建界面内容
-- ============================================================================

local function BuildContent()
    if not char_ then return UI.Panel { width = "100%" } end

    char_:recalculate()
    local summary = char_:getSummary()
    local sections = {}

    -- 遍历所有职业，找到 prepared 型施法职业
    for _, cl in ipairs(char_.classLevels) do
        local classId = cl.classId
        local classData = Classes.get(classId)

        -- 获取施法信息
        local castInfo = classData and classData.spellcasting
        if not castInfo and cl.subclassId then
            local sub = Classes.getSubclass(classId, cl.subclassId)
            if sub then castInfo = sub.spellcasting end
        end
        if not castInfo or castInfo.type ~= "prepared" then
            goto nextClass
        end

        -- 确定法术列表来源
        local spellListClass = classId
        if classId == "fighter" or classId == "rogue" then
            spellListClass = "wizard"
        end

        local casterFraction = castInfo.casterLevelFraction or 1
        local maxSpellLevel = SpellsBuilder.maxSpellLevelForCaster(cl.level, casterFraction)
        if maxSpellLevel < 1 then goto nextClass end

        -- 准备上限
        local abilityIdx = ({STR=1,DEX=2,CON=3,INT=4,WIS=5,CHA=6})[castInfo.ability] or 4
        local abilityMod = char_.computed and char_.computed.abilityMods[abilityIdx] or 0
        local preparedNeeded = SpellsBuilder.getPreparedCount(abilityMod, cl.level)

        -- 是否法术书施法者
        local isSpellbookCaster = castInfo.spellbookStart ~= nil

        -- 当前法术选择
        local sel = char_.spellSelections[classId] or {}
        local currentPrepared = sel.preparedSpells or {}

        -- 领域法术(始终准备)
        local alwaysPreparedIds = {}
        if cl.subclassId then
            local sub = Classes.getSubclass(classId, cl.subclassId)
            if sub and sub.domainSpells then
                for reqLevel, spells in pairs(sub.domainSpells) do
                    if cl.level >= reqLevel then
                        for _, spellId in ipairs(spells) do
                            alwaysPreparedIds[spellId] = true
                        end
                    end
                end
            end
        end

        -- 可选法术来源
        local availableSpells
        if isSpellbookCaster then
            -- 法师: 从法术书中选
            local spellbook = sel.spellbook or {}
            local leveled = SpellsBuilder.getLeveledSpells(spellListClass, maxSpellLevel)
            local bookSet = {}
            for _, s in ipairs(spellbook) do bookSet[s] = true end
            availableSpells = {}
            for _, spell in ipairs(leveled) do
                if bookSet[spell.id] then
                    availableSpells[#availableSpells + 1] = spell
                end
            end
        else
            -- 牧师等: 从完整法术列表选
            availableSpells = SpellsBuilder.getLeveledSpells(spellListClass, maxSpellLevel)
        end

        -- 职业名
        local className = classData and classData.name or classId

        -- 当前准备集合(用于快速查找)
        local preparedSet = {}
        for _, s in ipairs(currentPrepared) do preparedSet[s] = true end

        -- 排除领域法术后的实际用户选择数量
        local userPreparedCount = 0
        for _, s in ipairs(currentPrepared) do
            if not alwaysPreparedIds[s] then
                userPreparedCount = userPreparedCount + 1
            end
        end

        -- ---- 构建左右双栏 ----
        local leftRows = {}   -- 可用法术
        local rightRows = {}  -- 已准备法术

        -- 标题
        table.insert(sections, UI.Label {
            text = string.format("%s — 准备法术 (已选 %d/%d)", className, userPreparedCount, preparedNeeded),
            fontSize = 18, fontColor = C.GOLD, marginBottom = 4,
        })
        if isSpellbookCaster then
            table.insert(sections, UI.Label {
                text = "从法术书中选择每日准备的法术",
                fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 10,
            })
        else
            table.insert(sections, UI.Label {
                text = string.format("从%s法术列表中选择每日准备的法术", className),
                fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 10,
            })
        end

        -- 左侧: 可用法术(按环级分组)
        for spellLvl = 1, maxSpellLevel do
            local spellsAtLevel = {}
            for _, spell in ipairs(availableSpells) do
                if spell.level == spellLvl and not alwaysPreparedIds[spell.id] then
                    table.insert(spellsAtLevel, spell)
                end
            end
            if #spellsAtLevel == 0 then goto nextLeftLevel end

            table.insert(leftRows, UI.Label {
                text = string.format("%d环", spellLvl),
                fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 4, marginTop = 6,
            })

            for _, spell in ipairs(spellsAtLevel) do
                local isSel = preparedSet[spell.id] or false
                local tags = ""
                if spell.ritual then tags = tags .. " [仪式]" end
                if spell.concentration then tags = tags .. " [专注]" end

                -- 使用闭包捕获当前 classId/sel
                local capturedClassId = classId
                table.insert(leftRows, SpellChip(
                    spell.name .. tags,
                    isSel, false,
                    function(self)
                        local curSel = char_.spellSelections[capturedClassId] or {}
                        local curPrep = curSel.preparedSpells or {}
                        local newPrep = {}
                        local wasSelected = false

                        -- 计算当前用户准备数(排除领域法术)
                        local curUserCount = 0
                        for _, s in ipairs(curPrep) do
                            if s == spell.id then
                                wasSelected = true
                            else
                                table.insert(newPrep, s)
                                if not alwaysPreparedIds[s] then
                                    curUserCount = curUserCount + 1
                                end
                            end
                        end

                        if not wasSelected then
                            if curUserCount < preparedNeeded then
                                table.insert(newPrep, spell.id)
                            else
                                -- 已满，替换最后一个非领域法术
                                for i = #newPrep, 1, -1 do
                                    if not alwaysPreparedIds[newPrep[i]] then
                                        newPrep[i] = spell.id
                                        break
                                    end
                                end
                            end
                        end

                        local newSel = {}
                        for k, v in pairs(curSel) do newSel[k] = v end
                        newSel.preparedSpells = newPrep
                        char_:setSpellSelections(capturedClassId, newSel)
                        Rebuild()
                    end
                ))
            end
            ::nextLeftLevel::
        end

        -- 右侧: 已准备法术
        -- 先显示领域法术(锁定)
        local domainSpellWidgets = {}
        for spellId in pairs(alwaysPreparedIds) do
            local spell = SpellsBuilder.findSpell(spellId)
            if spell then
                table.insert(domainSpellWidgets, SpellChip(
                    spell.name .. " (始终准备)",
                    true, true, nil
                ))
            end
        end
        if #domainSpellWidgets > 0 then
            table.insert(rightRows, UI.Label {
                text = "领域法术 (始终准备)",
                fontSize = 13, fontColor = C.LOCKED, marginBottom = 4,
            })
            for _, w in ipairs(domainSpellWidgets) do
                table.insert(rightRows, w)
            end
            table.insert(rightRows, UI.Divider { spacing = 8, color = C.BORDER })
        end

        -- 用户选择的准备法术
        local userPreparedWidgets = {}
        for _, spellId in ipairs(currentPrepared) do
            if not alwaysPreparedIds[spellId] then
                local spell = SpellsBuilder.findSpell(spellId)
                if spell then
                    local capturedClassId = classId
                    table.insert(userPreparedWidgets, SpellChip(
                        spell.name,
                        true, false,
                        function(self)
                            -- 取消准备
                            local curSel = char_.spellSelections[capturedClassId] or {}
                            local curPrep = curSel.preparedSpells or {}
                            local newPrep = {}
                            for _, s in ipairs(curPrep) do
                                if s ~= spellId then
                                    table.insert(newPrep, s)
                                end
                            end
                            local newSel = {}
                            for k, v in pairs(curSel) do newSel[k] = v end
                            newSel.preparedSpells = newPrep
                            char_:setSpellSelections(capturedClassId, newSel)
                            Rebuild()
                        end
                    ))
                end
            end
        end

        if #userPreparedWidgets > 0 then
            table.insert(rightRows, UI.Label {
                text = "已准备法术",
                fontSize = 13, fontColor = C.PURPLE, marginBottom = 4,
            })
            for _, w in ipairs(userPreparedWidgets) do
                table.insert(rightRows, w)
            end
        elseif #domainSpellWidgets == 0 then
            table.insert(rightRows, UI.Label {
                text = "尚未准备任何法术",
                fontSize = 13, fontColor = C.TEXT_DIM, marginTop = 20,
            })
        end

        -- 组装左右双栏
        table.insert(sections, UI.Panel {
            flexDirection = "row", width = "100%", gap = 16, marginBottom = 16,
            children = {
                -- 左栏: 可用法术
                UI.Panel {
                    flexGrow = 1, flexBasis = 0, flexShrink = 1,
                    backgroundColor = C.BG_LIGHT, borderRadius = 6,
                    padding = 12, borderWidth = 1, borderColor = C.BORDER,
                    children = (function()
                        local items = {
                            UI.Label {
                                text = isSpellbookCaster and "法术书" or "可用法术",
                                fontSize = 15, fontColor = C.GOLD, marginBottom = 8,
                            },
                        }
                        for _, w in ipairs(leftRows) do items[#items + 1] = w end
                        return items
                    end)(),
                },
                -- 右栏: 已准备法术
                UI.Panel {
                    width = 260,
                    backgroundColor = C.BG_LIGHT, borderRadius = 6,
                    padding = 12, borderWidth = 1, borderColor = C.BORDER,
                    children = (function()
                        local items = {
                            UI.Label {
                                text = string.format("已准备 (%d/%d)", userPreparedCount, preparedNeeded),
                                fontSize = 15, fontColor = C.PURPLE, marginBottom = 8,
                            },
                        }
                        for _, w in ipairs(rightRows) do items[#items + 1] = w end
                        return items
                    end)(),
                },
            },
        })

        ::nextClass::
    end

    if #sections == 0 then
        return UI.Panel {
            width = "100%", height = 200,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "该角色没有可调整的法术", fontSize = 16, fontColor = C.TEXT_DIM },
            },
        }
    end

    return UI.Panel { width = "100%", children = sections }
end

-- ============================================================================
-- 重建界面
-- ============================================================================

---@type table|nil
local contentContainer_ = nil

function Rebuild()
    if not contentContainer_ then return end
    contentContainer_:ClearChildren()
    contentContainer_:AddChild(BuildContent())
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function SpellManageScreen.Init(params)
    SM.restoreBackgroundViewport()

    charId_ = params and params.charId
    returnTo_ = params and params.returnTo or "CharLibrary"
    returnParams_ = params and params.returnParams or nil

    if not charId_ then
        print("[SpellManageScreen] 错误: 缺少 charId 参数")
        SM.switchTo(returnTo_, returnParams_)
        return
    end

    char_ = SaveManager.LoadCharacter(charId_)
    if not char_ then
        print("[SpellManageScreen] 错误: 无法加载角色 " .. tostring(charId_))
        SM.switchTo(returnTo_, returnParams_)
        return
    end

    char_:recalculate()
    local summary = char_:getSummary()

    contentContainer_ = UI.Panel { width = "100%" }
    contentContainer_:AddChild(BuildContent())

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
                        onClick = function(self) SM.switchTo(returnTo_, returnParams_) end,
                    },
                    UI.Label {
                        text = string.format("调整法术 — %s", summary.name),
                        fontSize = 20, fontColor = C.GOLD, marginLeft = 16,
                    },
                },
            },
            -- 主内容区 (可滚动)
            UI.ScrollView {
                flexGrow = 1, flexBasis = 0,
                padding = 20, paddingLeft = 40, paddingRight = 40,
                children = { contentContainer_ },
            },
            -- 底部按钮栏
            UI.Panel {
                flexDirection = "row", justifyContent = "center", gap = 16,
                padding = 16, backgroundColor = C.BG_MID,
                borderTopWidth = 1, borderColor = C.BORDER,
                children = {
                    UI.Button {
                        text = "保存", variant = "primary",
                        height = 40, fontSize = 15, paddingHorizontal = 32,
                        backgroundColor = {60, 140, 60, 255},
                        onClick = function(self)
                            if char_ then
                                SaveManager.SaveCharacter(char_)
                                print("[SpellManageScreen] 法术调整已保存")
                            end
                            SM.switchTo(returnTo_, returnParams_)
                        end,
                    },
                    UI.Button {
                        text = "取消", variant = "secondary",
                        height = 40, fontSize = 15, paddingHorizontal = 32,
                        onClick = function(self)
                            -- 取消: 重新加载原始数据(丢弃修改)
                            SM.switchTo(returnTo_, returnParams_)
                        end,
                    },
                },
            },
        },
    }

    UI.SetRoot(root_)
end

function SpellManageScreen.Shutdown()
    root_ = nil
    contentContainer_ = nil
    char_ = nil
    charId_ = nil
    returnTo_ = "CharLibrary"
    returnParams_ = nil
    UI.SetRoot(nil)
end

return SpellManageScreen
