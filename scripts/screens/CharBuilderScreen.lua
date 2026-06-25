-- ============================================================================
-- CharBuilderScreen.lua — 角色构建向导 v2 (6步)
-- 职业 → 物种 → 背景 → 属性 → 熟练项 → 法术
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local BCC = require("charbuilder.BuildCharacterComp")
local SaveManager = require("charbuilder.SaveManager")
local OpStack = require("charbuilder.OperationStack")
local Species = require("charbuilder.data.species")
local Classes = require("charbuilder.data.classes")
local Backgrounds = require("charbuilder.data.backgrounds")
local AbilityMethods = require("charbuilder.data.ability_methods")
local Feats = require("charbuilder.data.feats")
local SpellsBuilder = require("charbuilder.data.spells_builder")

local CharBuilderScreen = {}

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
    SUCCESS    = {80, 180, 80, 255},
    SELECTED   = {60, 50, 90, 255},
    DISABLED   = {80, 70, 90, 120},
}

-- ScrollView 滚动条预留宽度 (scrollbarWidth=10 + margin=2 + 额外间距2)
local SB_PAD = 14

-- 步骤定义
local STEPS = {
    { id = "class",        label = "职业" },
    { id = "species",      label = "物种" },
    { id = "background",   label = "背景" },
    { id = "abilities",    label = "属性" },
    { id = "proficiencies",label = "熟练项" },
    { id = "spells",       label = "法术" },
}

-- 技能信息
local SKILL_INFO = {
    acrobatics      = { name = "杂技",   ability = "DEX" },
    animal_handling = { name = "驯兽",   ability = "WIS" },
    arcana          = { name = "奥秘",   ability = "INT" },
    athletics       = { name = "运动",   ability = "STR" },
    deception       = { name = "欺瞒",   ability = "CHA" },
    history         = { name = "历史",   ability = "INT" },
    insight         = { name = "洞悉",   ability = "WIS" },
    intimidation    = { name = "威吓",   ability = "CHA" },
    investigation   = { name = "调查",   ability = "INT" },
    medicine        = { name = "医药",   ability = "WIS" },
    nature          = { name = "自然",   ability = "INT" },
    perception      = { name = "察觉",   ability = "WIS" },
    performance     = { name = "表演",   ability = "CHA" },
    persuasion      = { name = "游说",   ability = "CHA" },
    religion        = { name = "宗教",   ability = "INT" },
    sleight_of_hand = { name = "巧手",   ability = "DEX" },
    stealth         = { name = "隐匿",   ability = "DEX" },
    survival        = { name = "生存",   ability = "WIS" },
}

local ABILITY_NAMES = AbilityMethods.ABILITY_NAMES
local ABILITY_NAMES_CN = Species.ABILITY_NAMES_CN

-- 武器/护甲熟练项中文映射
local WEAPON_PROF_CN = {
    simple = "简易武器", martial = "军用武器",
    dagger = "匕首", dart = "飞镖", sling = "投石索",
    quarterstaff = "长棍", light_crossbow = "轻弩",
    hand_crossbow = "手弩", longsword = "长剑", rapier = "细剑", shortsword = "短剑",
}
local ARMOR_PROF_CN = {
    light = "轻甲", medium = "中甲", heavy = "重甲", shields = "盾牌",
}

-- ============================================================================
-- 状态
-- ============================================================================

---@type table|nil BCC instance
local char_ = nil
---@type table|nil OperationStack instance
local opStack_ = nil
---@type table|nil UI root
local root_ = nil
---@type number current step index (1-6)
local currentStep_ = 1
---@type string|nil detail text for right panel
local detailTitle_ = nil
---@type string|nil
local detailText_ = nil
-- Containers that get rebuilt
local stepContainer_ = nil
local sidebarContainer_ = nil
local detailContainer_ = nil
local stepIndicator_ = nil
-- ScrollView references for scroll position preservation
local leftSV_ = nil
local rightSV_ = nil
local rightPanel_ = nil      -- inner Panel of rightSV_ (for partial rebuild)
local rebuildDetail_ = nil   -- function() → detailItems table for current step
local deselectLineage_ = nil -- §2.5: closure to deselect lineage (set by BuildSpeciesStep)

-- ============================================================================
-- 辅助
-- ============================================================================

local function pushUndo()
    if opStack_ then opStack_:push(char_) end
end

--- 获取技能中文名
local function skillName(id)
    local info = SKILL_INFO[id]
    return info and info.name or id
end

--- 选择卡片
local function SelectionCard(title, subtitle, description, selected, onClick)
    return UI.Panel {
        width = "100%",
        backgroundColor = selected and C.SELECTED or C.BG_LIGHT,
        borderWidth = selected and 1 or 0,
        borderColor = C.GOLD,
        borderRadius = 6,
        padding = 12,
        marginBottom = 6,
        cursor = "pointer",
        onClick = onClick,
        children = {
            UI.Panel {
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                marginBottom = description and 4 or 0,
                children = {
                    UI.Label { text = title, fontSize = 15, fontColor = selected and C.GOLD or C.TEXT },
                    subtitle and UI.Label { text = subtitle, fontSize = 11, fontColor = C.TEXT_DIM } or nil,
                },
            },
            description and UI.Label { text = description, fontSize = 11, fontColor = C.TEXT_DIM, maxLines = 2 } or nil,
        },
    }
end

--- 选择卡片（带引用版本，支持就地更新选中状态）
--- @return table panel, fun(sel:boolean) setSelected
local function SelectionCardEx(title, subtitle, description, selected, onClick)
    local titleLabel = UI.Label { text = title, fontSize = 15, fontColor = selected and C.GOLD or C.TEXT }
    local panel = UI.Panel {
        width = "100%",
        backgroundColor = selected and C.SELECTED or C.BG_LIGHT,
        borderWidth = selected and 1 or 0,
        borderColor = C.GOLD,
        borderRadius = 6,
        padding = 12,
        marginBottom = 6,
        cursor = "pointer",
        onClick = onClick,
        children = {
            UI.Panel {
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                marginBottom = description and 4 or 0,
                children = {
                    titleLabel,
                    subtitle and UI.Label { text = subtitle, fontSize = 11, fontColor = C.TEXT_DIM } or nil,
                },
            },
            description and UI.Label { text = description, fontSize = 11, fontColor = C.TEXT_DIM, maxLines = 2 } or nil,
        },
    }
    local function setSelected(sel)
        panel:SetStyle({
            backgroundColor = sel and C.SELECTED or C.BG_LIGHT,
            borderWidth = sel and 1 or 0,
        })
        titleLabel:SetStyle({ fontColor = sel and C.GOLD or C.TEXT })
    end
    return panel, setSelected
end

--- 小型切换按钮 (技能/法术选择)
local function ToggleChip(label, selected, disabled, onClick)
    local bg = disabled and C.DISABLED or (selected and C.SELECTED or C.BG_LIGHT)
    local border = selected and C.GOLD or C.BORDER
    local textCol = disabled and C.TEXT_DIM or (selected and C.GOLD or C.TEXT)
    return UI.Panel {
        backgroundColor = bg,
        borderRadius = 4,
        borderWidth = selected and 1 or 0,
        borderColor = border,
        paddingHorizontal = 10,
        paddingVertical = 5,
        cursor = disabled and "default" or "pointer",
        onClick = disabled and nil or onClick,
        children = {
            UI.Label { text = label, fontSize = 12, fontColor = textCol },
        },
    }
end

--- 小型切换按钮（带引用版本，支持就地更新选中状态）
--- @return table panel, fun(sel:boolean) setSelected
local function ToggleChipEx(label, selected, disabled, onClick)
    local bg = disabled and C.DISABLED or (selected and C.SELECTED or C.BG_LIGHT)
    local border = selected and C.GOLD or C.BORDER
    local textCol = disabled and C.TEXT_DIM or (selected and C.GOLD or C.TEXT)
    local chipLabel = UI.Label { text = label, fontSize = 12, fontColor = textCol }
    local panel = UI.Panel {
        backgroundColor = bg,
        borderRadius = 4,
        borderWidth = selected and 1 or 0,
        borderColor = border,
        paddingHorizontal = 10,
        paddingVertical = 5,
        cursor = disabled and "default" or "pointer",
        onClick = disabled and nil or onClick,
        children = { chipLabel },
    }
    local function setSelected(sel)
        panel:SetStyle({
            backgroundColor = sel and C.SELECTED or C.BG_LIGHT,
            borderWidth = sel and 1 or 0,
            borderColor = sel and C.GOLD or C.BORDER,
        })
        chipLabel:SetStyle({ fontColor = sel and C.GOLD or C.TEXT })
    end
    return panel, setSelected
end

--- 设置详情面板内容
local function setDetail(title, text)
    detailTitle_ = title
    detailText_ = text
    if detailContainer_ then
        detailContainer_:ClearChildren()
        detailContainer_:AddChild(UI.Panel {
            width = "100%",
            children = {
                UI.Label { text = title or "", fontSize = 16, fontColor = C.GOLD, marginBottom = 8 },
                UI.Label { text = text or "", fontSize = 12, fontColor = C.TEXT, lineHeight = 1.5 },
            },
        })
    end
end

--- 判断是否为施法职业
local function isCaster()
    if #char_.classLevels == 0 then return false end
    local cl = char_.classLevels[1]
    local classData = Classes.get(cl.classId)
    if classData and classData.spellcasting then return true end
    -- Check subclass (1/3 caster)
    if cl.subclassId then
        local sub = Classes.getSubclass(cl.classId, cl.subclassId)
        if sub and sub.spellcasting then return true end
    end
    return false
end

-- ============================================================================
-- Step 1: 职业选择
-- ============================================================================

local function BuildClassStep()
    -- ===== 左列: 职业选项列表 =====
    local listItems = {}
    local classIds = Classes.getOrderedIds()

    for _, classId in ipairs(classIds) do
        local cls = Classes.get(classId)
        if not cls then goto continue end

        local info = string.format("d%d | %s", cls.hitDice,
            table.concat(cls.saveProficiencies, "/"))
        local isSelected = #char_.classLevels > 0 and char_.classLevels[1].classId == classId

        table.insert(listItems, SelectionCard(
            cls.name,
            cls.tag or "",
            info,
            isSelected,
            function(self)
                if isSelected then return end
                pushUndo()
                char_:setStartingClass(classId)
                char_:initStartingEquipment()
                char_.classSkillChoices = {}
                char_.fightingStyle = nil
                char_.expertiseChoices = {}
                char_.spellSelections = {}
                char_:recalculate()
                setDetail(cls.name, cls.description or "")
                RebuildStep()
            end
        ))
        ::continue::
    end

    -- ===== 右列: 选中职业的详情（提取为函数，支持局部刷新） =====
    local function buildClassDetailItems()
        local detailItems = {}
        local selClassId = #char_.classLevels > 0 and char_.classLevels[1].classId or nil
        local cls = selClassId and Classes.get(selClassId)

        if cls then
            setDetail(cls.name, cls.description or "")

            -- 职业名称标题
            table.insert(detailItems, UI.Label {
                text = cls.name, fontSize = 16, fontColor = C.GOLD, marginBottom = 8,
            })

            -- ── 核心数据汇总 ──
            local coreParts = {}
            table.insert(coreParts, string.format("生命骰: d%d", cls.hitDice))
            table.insert(coreParts, "主属性: " .. table.concat(cls.primaryAbility, "/"))
            table.insert(coreParts, "豁免熟练: " .. table.concat(cls.saveProficiencies, "/"))
            table.insert(detailItems, UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                padding = 8, marginBottom = 8,
                children = {
                    UI.Label { text = table.concat(coreParts, "\n"), fontSize = 12, fontColor = C.TEXT, lineHeight = 1.6 },
                },
            })

            -- ── 护甲训练 ──
            local armorNames = {}
            for _, ap in ipairs(cls.armorProficiencies or {}) do
                armorNames[#armorNames + 1] = ARMOR_PROF_CN[ap] or ap
            end
            table.insert(detailItems, UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                padding = 8, marginBottom = 4,
                children = {
                    UI.Label { text = "护甲训练", fontSize = 13, fontColor = C.GOLD, marginBottom = 3 },
                    UI.Label {
                        text = #armorNames > 0 and table.concat(armorNames, "、") or "无",
                        fontSize = 12, fontColor = C.TEXT,
                    },
                },
            })

            -- ── 武器熟练 ──
            local weaponNames = {}
            for _, wp in ipairs(cls.weaponProficiencies or {}) do
                weaponNames[#weaponNames + 1] = WEAPON_PROF_CN[wp] or wp
            end
            if cls.toolProficiencies then
                for _, tp in ipairs(cls.toolProficiencies) do
                    weaponNames[#weaponNames + 1] = (tp == "thieves_tools" and "盗贼工具" or tp)
                end
            end
            table.insert(detailItems, UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                padding = 8, marginBottom = 8,
                children = {
                    UI.Label { text = "武器熟练", fontSize = 13, fontColor = C.GOLD, marginBottom = 3 },
                    UI.Label {
                        text = #weaponNames > 0 and table.concat(weaponNames, "、") or "无",
                        fontSize = 12, fontColor = C.TEXT,
                    },
                },
            })

            -- ── 子职业选择 (仅当角色等级 >= subclassLevel 时才显示) ──
            local charLevel = char_:getCharacterLevel()
            if cls.subclasses and #cls.subclasses > 0 and charLevel >= (cls.subclassLevel or 3) then
                table.insert(detailItems, UI.Label {
                    text = "子职业", fontSize = 14, fontColor = C.GOLD, marginBottom = 4, marginTop = 4,
                })
                local scCardSetters = {} ---@type table<string, fun(sel:boolean)>
                for _, sc in ipairs(cls.subclasses) do
                    local scSelected = char_.classLevels[1].subclassId == sc.id
                    local stubLabel = sc.stub and " [即将推出]" or ""
                    local card, setSelFn = SelectionCardEx(
                        sc.name .. stubLabel, "", sc.description or "", scSelected,
                        sc.stub and nil or function(self)
                            if char_.classLevels[1].subclassId == sc.id then return end
                            pushUndo()
                            local prevId = char_.classLevels[1].subclassId
                            if prevId and scCardSetters[prevId] then
                                scCardSetters[prevId](false)
                            end
                            char_:setSubclass(selClassId, sc.id)
                            char_:recalculate()
                            scCardSetters[sc.id](true)
                        end
                    )
                    scCardSetters[sc.id] = setSelFn
                    table.insert(detailItems, card)
                end
            end

            -- ── 战斗风格 (战士) ──
            local fightingStyleFeat = cls.features and cls.features.fighting_style
            if fightingStyleFeat and fightingStyleFeat.choices then
                table.insert(detailItems, UI.Label {
                    text = "战斗风格", fontSize = 14, fontColor = C.GOLD,
                    marginTop = 10, marginBottom = 6,
                })
                local fsCardSetters = {} ---@type table<string, fun(sel:boolean)>
                for _, choice in ipairs(fightingStyleFeat.choices) do
                    local fsSelected = char_.fightingStyle == choice.id
                    local card, setSelFn = SelectionCardEx(
                        choice.name, "", choice.description, fsSelected,
                        function(self)
                            if char_.fightingStyle == choice.id then return end
                            pushUndo()
                            if char_.fightingStyle and fsCardSetters[char_.fightingStyle] then
                                fsCardSetters[char_.fightingStyle](false)
                            end
                            char_:setFightingStyle(choice.id)
                            char_:recalculate()
                            fsCardSetters[choice.id](true)
                        end
                    )
                    fsCardSetters[choice.id] = setSelFn
                    table.insert(detailItems, card)
                end
            end

            -- ── 技能选择 ──
            if cls.skillChoices then
                local selectedSkills = {}
                for _, sk in ipairs(char_.classSkillChoices or {}) do selectedSkills[sk] = true end
                local skillCountLabel = UI.Label {
                    text = string.format("技能选择 (%d/%d)", #(char_.classSkillChoices or {}), cls.skillChoices.count),
                    fontSize = 14, fontColor = C.GOLD, marginTop = 10, marginBottom = 6,
                }
                table.insert(detailItems, skillCountLabel)
                local skillChipSetters = {} ---@type table<string, fun(sel:boolean)>
                local chips = {}
                for _, skill in ipairs(cls.skillChoices.from) do
                    local isSel = selectedSkills[skill] or false
                    local chip, setSelFn = ToggleChipEx(skillName(skill), isSel, false, function(self)
                        pushUndo()
                        local newSkills = {}
                        local wasSelected = false
                        local replacedSkill = nil
                        for _, sk in ipairs(char_.classSkillChoices or {}) do
                            if sk == skill then wasSelected = true
                            else table.insert(newSkills, sk) end
                        end
                        if not wasSelected then
                            if #newSkills < cls.skillChoices.count then
                                table.insert(newSkills, skill)
                            else
                                replacedSkill = newSkills[#newSkills]
                                newSkills[#newSkills] = skill
                            end
                        end
                        char_:setClassSkills(newSkills)
                        char_:recalculate()
                        -- 就地更新视觉状态
                        if wasSelected then
                            skillChipSetters[skill](false)
                        else
                            skillChipSetters[skill](true)
                            if replacedSkill and skillChipSetters[replacedSkill] then
                                skillChipSetters[replacedSkill](false)
                            end
                        end
                        skillCountLabel:SetText(string.format("技能选择 (%d/%d)",
                            #(char_.classSkillChoices or {}), cls.skillChoices.count))
                    end)
                    skillChipSetters[skill] = setSelFn
                    table.insert(chips, chip)
                end
                table.insert(detailItems, UI.Panel {
                    flexDirection = "row", flexWrap = "wrap", gap = 6, children = chips,
                })
            end

            -- ── 起始装备选择 ──
            if cls.startingEquipmentOptions then
                table.insert(detailItems, UI.Label {
                    text = "起始装备", fontSize = 14, fontColor = C.GOLD,
                    marginTop = 10, marginBottom = 6,
                })
                local eqCardSetters = {} ---@type table<number, fun(sel:boolean)>
                for optIdx, opt in ipairs(cls.startingEquipmentOptions) do
                    local eqSelected = (char_.startingEquipmentChoice or 1) == optIdx
                    local itemNames = {}
                    for _, item in ipairs(opt.items) do itemNames[#itemNames + 1] = item.name end
                    local card, setSelFn = SelectionCardEx(
                        opt.label, "", table.concat(itemNames, "、"), eqSelected,
                        function(self)
                            local prevIdx = char_.startingEquipmentChoice or 1
                            if prevIdx == optIdx then return end
                            pushUndo()
                            if eqCardSetters[prevIdx] then
                                eqCardSetters[prevIdx](false)
                            end
                            char_.startingEquipmentChoice = optIdx
                            eqCardSetters[optIdx](true)
                        end
                    )
                    eqCardSetters[optIdx] = setSelFn
                    table.insert(detailItems, card)
                end
            end
        else
            -- 未选择职业时的提示
            table.insert(detailItems, UI.Panel {
                width = "100%", height = 120, justifyContent = "center", alignItems = "center",
                children = {
                    UI.Label { text = "← 请从左侧选择职业", fontSize = 14, fontColor = C.TEXT_DIM },
                },
            })
        end
        return detailItems
    end

    rebuildDetail_ = buildClassDetailItems
    local detailItems = buildClassDetailItems()

    -- ===== 双列组装 =====
    leftSV_ = UI.ScrollView {
        width = "40%", marginRight = 8, flexShrink = 1,
        children = { UI.Panel { width = "100%", paddingRight = SB_PAD, children = listItems } },
    }
    rightPanel_ = UI.Panel { width = "100%", paddingRight = SB_PAD, children = detailItems }
    rightSV_ = UI.ScrollView {
        flexGrow = 1, flexShrink = 1, flexBasis = 0,
        children = { rightPanel_ },
    }
    return UI.Panel {
        width = "100%", height = "100%",
        children = {
            UI.Label { text = "选择你的职业", fontSize = 18, fontColor = C.GOLD, marginBottom = 10 },
            UI.Panel {
                flexDirection = "row", flexGrow = 1, flexShrink = 1, flexBasis = 0,
                children = { leftSV_, rightSV_ },
            },
        },
    }
end

-- ============================================================================
-- Step 2: 物种选择
-- ============================================================================

--- Helper: rebuild species with all current params
local function applySpecies(spId, linId, sizeChoice, spellAbility, keenSkill)
    char_:setSpecies(spId, linId, sizeChoice, spellAbility, keenSkill)
    char_:recalculate()
end

local function BuildSpeciesStep()
    -- ===== 左列: 物种选项列表 =====
    local listItems = {}
    local speciesIds = Species.getOrderedIds()

    for _, spId in ipairs(speciesIds) do
        local sp = Species.get(spId)
        if not sp then goto continue end

        local sizeStr = sp.sizeChoice and "中型/小型" or (sp.size == "small" and "小型" or "中型")
        local subtitle = string.format("速度%d | %s", sp.speed, sizeStr)
        if sp.darkvision > 0 then
            subtitle = subtitle .. " | 黑暗视觉" .. sp.darkvision .. "尺"
        end

        local isSelected = char_.species == spId
        table.insert(listItems, SelectionCard(
            sp.name,
            subtitle,
            nil,
            isSelected,
            function(self)
                if isSelected then return end
                pushUndo()
                local defaultLineage = nil  -- §2.5 双层原则：默认不选中子血统
                local defaultSize = sp.sizeChoice and "medium" or nil
                local defaultSpellAbility = nil
                local spellOpts = Species.getLineageSpellAbilityOptions(spId)
                if spellOpts and #spellOpts > 0 then
                    defaultSpellAbility = spellOpts[1]
                end
                applySpecies(spId, defaultLineage, defaultSize, defaultSpellAbility, nil)
                setDetail(sp.name, sp.description or "")
                RebuildStep()
            end
        ))
        ::continue::
    end

    -- ===== 右列: 选中物种的详情（提取为函数，支持局部刷新） =====
    local function buildSpeciesDetailItems()
        local detailItems = {}
        local selSpId = char_.species
        local sp = selSpId and Species.get(selSpId)

        if sp then
            setDetail(sp.name, sp.description or "")

            -- 物种名称标题
            table.insert(detailItems, UI.Label {
                text = sp.name, fontSize = 16, fontColor = C.GOLD, marginBottom = 8,
            })

            -- ── 核心数据汇总 ──
            local coreParts = {}
            local sizeStr = sp.sizeChoice and "中型/小型 (可选)" or (sp.size == "small" and "小型" or "中型")
            table.insert(coreParts, "体型: " .. sizeStr)
            table.insert(coreParts, "速度: " .. sp.speed .. " 格 (" .. (sp.speed * 5) .. " 尺)")
            if sp.darkvision > 0 then
                table.insert(coreParts, "黑暗视觉: " .. sp.darkvision .. " 尺")
            end
            table.insert(coreParts, "语言: " .. table.concat(sp.languages, ", ") ..
                (sp.extraLanguages and (" +额外" .. sp.extraLanguages .. "门") or ""))
            table.insert(detailItems, UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                padding = 8, marginBottom = 8,
                children = {
                    UI.Label { text = table.concat(coreParts, "\n"), fontSize = 12, fontColor = C.TEXT, lineHeight = 1.6 },
                },
            })

            -- ── 体型选择 (人类) ──
            if sp.sizeChoice then
                local sizeSetters = {} ---@type table<string, fun(sel:boolean)>
                local medChip, medSetSel = ToggleChipEx("中型", char_.sizeChoice == "medium", false, function(self)
                    if char_.sizeChoice == "medium" then return end
                    pushUndo()
                    sizeSetters["small"](false)
                    applySpecies(selSpId, char_.lineage, "medium", char_.lineageSpellAbility, char_.keenSensesSkill)
                    sizeSetters["medium"](true)
                end)
                local smlChip, smlSetSel = ToggleChipEx("小型", char_.sizeChoice == "small", false, function(self)
                    if char_.sizeChoice == "small" then return end
                    pushUndo()
                    sizeSetters["medium"](false)
                    applySpecies(selSpId, char_.lineage, "small", char_.lineageSpellAbility, char_.keenSensesSkill)
                    sizeSetters["small"](true)
                end)
                sizeSetters["medium"] = medSetSel
                sizeSetters["small"] = smlSetSel
                table.insert(detailItems, UI.Panel {
                    width = "100%", marginBottom = 8,
                    children = {
                        UI.Label { text = "体型选择", fontSize = 13, fontColor = C.GOLD, marginBottom = 4 },
                        UI.Panel {
                            flexDirection = "row", gap = 8,
                            children = { medChip, smlChip },
                        },
                    },
                })
            end

            -- ── 物种特质列表 ──
            if sp.traits and #sp.traits > 0 then
                table.insert(detailItems, UI.Label {
                    text = "物种特质", fontSize = 14, fontColor = C.GOLD,
                    marginTop = 4, marginBottom = 6,
                })
                for _, trait in ipairs(sp.traits) do
                    table.insert(detailItems, UI.Panel {
                        width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                        padding = 8, marginBottom = 4,
                        children = {
                            UI.Label { text = trait.name, fontSize = 13, fontColor = C.GOLD },
                            UI.Label { text = trait.description, fontSize = 11, fontColor = C.TEXT_DIM, marginTop = 2 },
                        },
                    })
                end
            end

            -- ── keen_senses 技能三选一 (精灵) ──
            for _, trait in ipairs(sp.traits or {}) do
                if trait.id == "keen_senses" and trait.skillChoice then
                    local keenSetters = {} ---@type table<string, fun(sel:boolean)>
                    local chipChildren = {}
                    for _, sk in ipairs(trait.skillChoice.options) do
                        local skInfo = SKILL_INFO[sk]
                        local skName = skInfo and skInfo.name or sk
                        local chip, setSelFn = ToggleChipEx(
                            skName,
                            char_.keenSensesSkill == sk,
                            false,
                            function(self)
                                if char_.keenSensesSkill == sk then return end
                                pushUndo()
                                if char_.keenSensesSkill and keenSetters[char_.keenSensesSkill] then
                                    keenSetters[char_.keenSensesSkill](false)
                                end
                                applySpecies(selSpId, char_.lineage, char_.sizeChoice, char_.lineageSpellAbility, sk)
                                keenSetters[sk](true)
                            end
                        )
                        keenSetters[sk] = setSelFn
                        table.insert(chipChildren, chip)
                    end
                    table.insert(detailItems, UI.Panel {
                        width = "100%", marginTop = 6, marginBottom = 8,
                        children = {
                            UI.Label { text = "敏锐感官 - 选择一项技能熟练", fontSize = 13, fontColor = C.GOLD, marginBottom = 4 },
                            UI.Panel { flexDirection = "row", gap = 8, children = chipChildren },
                        },
                    })
                    break
                end
            end

            -- ── 子血统选择（双层原则 §2.5：卡片不内联展开，详情在右列面板） ──
            if sp.lineages and #sp.lineages > 0 then
                -- 辅助函数：将血统详情展示在右列详情面板
                local function updateLineageDetail(linId)
                    if not detailContainer_ then return end
                    local lin = nil
                    for _, l in ipairs(sp.lineages) do
                        if l.id == linId then lin = l; break end
                    end
                    if not lin then return end
                    detailContainer_:ClearChildren()
                    local items = {}
                    table.insert(items, UI.Label {
                        text = lin.name,
                        fontSize = 16, fontColor = C.GOLD, marginBottom = 8,
                    })
                    -- 血统法术
                    if lin.levelSpells and #lin.levelSpells > 0 then
                        local charLevel = char_:getCharacterLevel()
                        table.insert(items, UI.Label {
                            text = "血统法术", fontSize = 13, fontColor = C.GOLD, marginBottom = 4, marginTop = 4,
                        })
                        for _, ls in ipairs(lin.levelSpells) do
                            local unlocked = charLevel >= ls.level
                            local typeStr = ls.type == "cantrip" and "戏法" or (ls.type == "spell_1st" and "1环法术" or "2环法术")
                            table.insert(items, UI.Panel {
                                flexDirection = "row", justifyContent = "space-between",
                                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                                padding = 6, marginBottom = 2,
                                children = {
                                    UI.Label {
                                        text = (unlocked and "" or "[Lv" .. ls.level .. "] ") .. ls.name,
                                        fontSize = 12,
                                        fontColor = unlocked and C.TEXT or C.TEXT_DIM,
                                    },
                                    UI.Label { text = typeStr, fontSize = 10, fontColor = C.TEXT_DIM },
                                },
                            })
                        end
                    end
                    -- 血统特质
                    if lin.traits and #lin.traits > 0 then
                        table.insert(items, UI.Label {
                            text = "血统特质", fontSize = 13, fontColor = C.GOLD, marginBottom = 4, marginTop = 8,
                        })
                        for _, t in ipairs(lin.traits) do
                            table.insert(items, UI.Panel {
                                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                                padding = 8, marginBottom = 4,
                                children = {
                                    UI.Label { text = t.name, fontSize = 12, fontColor = C.GOLD },
                                    UI.Label { text = t.description, fontSize = 11, fontColor = C.TEXT_DIM, marginTop = 2 },
                                },
                            })
                        end
                    end
                    detailContainer_:AddChild(UI.Panel {
                        width = "100%",
                        children = items,
                    })
                end

                table.insert(detailItems, UI.Label {
                    text = "子血统选择", fontSize = 14, fontColor = C.GOLD,
                    marginTop = 4, marginBottom = 6,
                })
                local linCardSetters = {} ---@type table<string, fun(sel:boolean)>

                -- §2.5 双层原则：取消血统选中，恢复物种默认描述
                local function deselectLineage()
                    local prevId = char_.lineage
                    if not prevId then return end
                    if linCardSetters[prevId] then linCardSetters[prevId](false) end
                    pushUndo()
                    applySpecies(selSpId, nil, char_.sizeChoice, char_.lineageSpellAbility, char_.keenSensesSkill)
                    setDetail(sp.name, sp.description or "")
                end

                for _, lin in ipairs(sp.lineages) do
                    local linSelected = char_.lineage == lin.id
                    local linSubtitle = ""
                    if lin.levelSpells then
                        local parts = {}
                        for _, ls in ipairs(lin.levelSpells) do
                            if ls.level == 1 then
                                parts[#parts + 1] = ls.name
                            end
                        end
                        if #parts > 0 then linSubtitle = "L1: " .. table.concat(parts, ", ") end
                    end
                    local linDesc = ""
                    if lin.traits and #lin.traits > 0 then
                        local traitNames = {}
                        for _, t in ipairs(lin.traits) do traitNames[#traitNames + 1] = t.name end
                        linDesc = table.concat(traitNames, "、")
                    end

                    local card, setSelFn = SelectionCardEx(
                        lin.name,
                        linSubtitle,
                        linDesc ~= "" and linDesc or nil,
                        linSelected,
                        function(self)
                            -- §2.5 双层原则：再次点击已选中的卡片 → 取消选中
                            if char_.lineage == lin.id then
                                deselectLineage()
                                return
                            end
                            pushUndo()
                            local prevId = char_.lineage
                            if prevId and linCardSetters[prevId] then
                                linCardSetters[prevId](false)
                            end
                            applySpecies(selSpId, lin.id, char_.sizeChoice, char_.lineageSpellAbility, char_.keenSensesSkill)
                            linCardSetters[lin.id](true)
                            updateLineageDetail(lin.id)
                        end
                    )
                    linCardSetters[lin.id] = setSelFn
                    table.insert(detailItems, card)
                end

                -- §2.5 双层原则：保存取消选中闭包，供 rightPanel_ 点击外部时调用
                deselectLineage_ = deselectLineage

                -- 初始化：已选中血统时，在右列详情面板展示其详情
                if char_.lineage then
                    updateLineageDetail(char_.lineage)
                end
            end

            -- ── 施法属性选择 (精灵血统法术) ──
            local spellAbilityOpts = Species.getLineageSpellAbilityOptions(selSpId)
            if spellAbilityOpts and #spellAbilityOpts > 0 and char_.lineage then
                local abSetters = {} ---@type table<string, fun(sel:boolean)>
                local abilityChips = {}
                for _, ab in ipairs(spellAbilityOpts) do
                    local abCN = ABILITY_NAMES_CN[ab] or ab
                    local chip, setSelFn = ToggleChipEx(
                        abCN,
                        char_.lineageSpellAbility == ab,
                        false,
                        function(self)
                            if char_.lineageSpellAbility == ab then return end
                            pushUndo()
                            if char_.lineageSpellAbility and abSetters[char_.lineageSpellAbility] then
                                abSetters[char_.lineageSpellAbility](false)
                            end
                            applySpecies(selSpId, char_.lineage, char_.sizeChoice, ab, char_.keenSensesSkill)
                            abSetters[ab](true)
                        end
                    )
                    abSetters[ab] = setSelFn
                    table.insert(abilityChips, chip)
                end
                table.insert(detailItems, UI.Panel {
                    width = "100%", marginTop = 6, marginBottom = 4,
                    children = {
                        UI.Label { text = "血统法术施法属性", fontSize = 13, fontColor = C.GOLD, marginBottom = 4 },
                        UI.Panel { flexDirection = "row", gap = 8, children = abilityChips },
                    },
                })
            end
        else
            -- 未选择物种时的提示
            table.insert(detailItems, UI.Panel {
                width = "100%", height = 120, justifyContent = "center", alignItems = "center",
                children = {
                    UI.Label { text = "← 请从左侧选择物种", fontSize = 14, fontColor = C.TEXT_DIM },
                },
            })
        end
        return detailItems
    end

    rebuildDetail_ = buildSpeciesDetailItems
    local detailItems = buildSpeciesDetailItems()

    -- ===== 双列组装 =====
    leftSV_ = UI.ScrollView {
        width = "40%", marginRight = 8, flexShrink = 1,
        children = { UI.Panel { width = "100%", paddingRight = SB_PAD, children = listItems } },
    }
    rightPanel_ = UI.Panel {
        width = "100%", paddingRight = SB_PAD, children = detailItems,
        -- §2.5 双层原则：点击血统卡片区域外 → 取消血统选中
        onClick = function(self)
            if deselectLineage_ then deselectLineage_() end
        end,
    }
    rightSV_ = UI.ScrollView {
        flexGrow = 1, flexShrink = 1, flexBasis = 0,
        children = { rightPanel_ },
    }
    return UI.Panel {
        width = "100%", height = "100%",
        children = {
            UI.Label { text = "选择你的物种", fontSize = 18, fontColor = C.GOLD, marginBottom = 10 },
            UI.Panel {
                flexDirection = "row", flexGrow = 1, flexShrink = 1, flexBasis = 0,
                children = { leftSV_, rightSV_ },
            },
        },
    }
end

-- ============================================================================
-- Step 3: 背景选择
-- ============================================================================

local function BuildBackgroundStep()
    -- ===== 左列: 背景选项列表 =====
    local listItems = {}
    local bgIds = Backgrounds.getOrderedIds()

    for _, bgId in ipairs(bgIds) do
        local bg = Backgrounds.get(bgId)
        if not bg then goto continue end

        -- 技能描述作为 subtitle
        local skillParts = {}
        for _, sk in ipairs(bg.skillProficiencies or {}) do
            table.insert(skillParts, skillName(sk))
        end
        -- 属性加值描述
        local bonusParts = {}
        if bg.abilityBonuses then
            for ab, val in pairs(bg.abilityBonuses) do
                table.insert(bonusParts, ab .. "+" .. val)
            end
        end
        table.sort(bonusParts)
        local subtitle = table.concat(skillParts, "/") .. " | " .. table.concat(bonusParts, " ")

        local isSelected = char_.background == bgId

        table.insert(listItems, SelectionCard(
            bg.name,
            subtitle,
            nil,
            isSelected,
            function(self)
                if isSelected then return end
                pushUndo()
                char_:setBackground(bgId)
                local newFeats = {}
                for _, f in ipairs(char_.feats) do
                    if f.source ~= "background" then
                        table.insert(newFeats, f)
                    end
                end
                char_.feats = newFeats
                char_:clearBonuses("feat_background")
                if bg.originFeat then
                    char_:addOriginFeat(bg.originFeat, "background")
                end
                char_:recalculate()
                setDetail(bg.name, bg.description or "")
                RebuildStep()
            end
        ))
        ::continue::
    end

    -- ===== 右列: 选中背景的详情（提取为函数，支持局部刷新） =====
    local function buildBackgroundDetailItems()
        local detailItems = {}
        local selBgId = char_.background
        local bg = selBgId and Backgrounds.get(selBgId)

        if bg then
            setDetail(bg.name, bg.description or "")

            -- 背景名称标题
            table.insert(detailItems, UI.Label {
                text = bg.name, fontSize = 16, fontColor = C.GOLD, marginBottom = 8,
            })

            -- ── 核心数据汇总 ──
            local coreParts = {}
            -- 属性加值
            if bg.abilityBonuses then
                local bonusStrs = {}
                for ab, val in pairs(bg.abilityBonuses) do
                    local cnName = ABILITY_NAMES_CN[ab] or ab
                    bonusStrs[#bonusStrs + 1] = cnName .. " +" .. val
                end
                table.insert(coreParts, "属性加值: " .. table.concat(bonusStrs, "、"))
            end
            -- 技能熟练
            local skillNames = {}
            for _, sk in ipairs(bg.skillProficiencies or {}) do
                skillNames[#skillNames + 1] = skillName(sk)
            end
            if #skillNames > 0 then
                table.insert(coreParts, "技能熟练: " .. table.concat(skillNames, "、"))
            end
            -- 工具熟练
            if bg.toolProficiency then
                local toolCN = {
                    calligraphers_supplies = "书法用品",
                    artisans_tools_choice = "工匠工具 (选1)",
                    forgery_kit = "伪造工具",
                    thieves_tools = "盗贼工具",
                    musical_instrument_choice = "乐器 (选1)",
                    carpenters_tools = "木匠工具",
                    gaming_set_choice = "游戏组 (选1)",
                    cartographers_tools = "制图工具",
                    herbalism_kit = "草药学工具",
                    navigators_tools = "航海工具",
                }
                table.insert(coreParts, "工具熟练: " .. (toolCN[bg.toolProficiency] or bg.toolProficiency))
            end
            table.insert(detailItems, UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                padding = 8, marginBottom = 8,
                children = {
                    UI.Label { text = table.concat(coreParts, "\n"), fontSize = 12, fontColor = C.TEXT, lineHeight = 1.6 },
                },
            })

            -- ── 背景描述 ──
            if bg.description and bg.description ~= "" then
                table.insert(detailItems, UI.Panel {
                    width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                    padding = 8, marginBottom = 8,
                    children = {
                        UI.Label { text = "背景故事", fontSize = 13, fontColor = C.GOLD, marginBottom = 3 },
                        UI.Label { text = bg.description, fontSize = 11, fontColor = C.TEXT_DIM, lineHeight = 1.5 },
                    },
                })
            end

            -- ── 起源专长 ──
            if bg.originFeat then
                local feat = Feats.get(bg.originFeat)
                if feat then
                    table.insert(detailItems, UI.Label {
                        text = "起源专长", fontSize = 14, fontColor = C.GOLD,
                        marginTop = 4, marginBottom = 6,
                    })
                    table.insert(detailItems, UI.Panel {
                        width = "100%", backgroundColor = C.BG_LIGHT, borderRadius = 4,
                        padding = 10, marginBottom = 4,
                        children = {
                            UI.Label { text = feat.name, fontSize = 13, fontColor = C.GOLD },
                            UI.Label { text = feat.description, fontSize = 11, fontColor = C.TEXT_DIM, marginTop = 4, lineHeight = 1.4 },
                        },
                    })
                end
            end
        else
            -- 未选择背景时的提示
            table.insert(detailItems, UI.Panel {
                width = "100%", height = 120, justifyContent = "center", alignItems = "center",
                children = {
                    UI.Label { text = "← 请从左侧选择背景", fontSize = 14, fontColor = C.TEXT_DIM },
                },
            })
        end
        return detailItems
    end

    rebuildDetail_ = buildBackgroundDetailItems
    local detailItems = buildBackgroundDetailItems()

    -- ===== 双列组装 =====
    leftSV_ = UI.ScrollView {
        width = "40%", marginRight = 8, flexShrink = 1,
        children = { UI.Panel { width = "100%", paddingRight = SB_PAD, children = listItems } },
    }
    rightPanel_ = UI.Panel { width = "100%", paddingRight = SB_PAD, children = detailItems }
    rightSV_ = UI.ScrollView {
        flexGrow = 1, flexShrink = 1, flexBasis = 0,
        children = { rightPanel_ },
    }
    return UI.Panel {
        width = "100%", height = "100%",
        children = {
            UI.Label { text = "选择你的背景", fontSize = 18, fontColor = C.GOLD, marginBottom = 10 },
            UI.Panel {
                flexDirection = "row", flexGrow = 1, flexShrink = 1, flexBasis = 0,
                children = { leftSV_, rightSV_ },
            },
        },
    }
end

-- ============================================================================
-- Step 4: 属性分配 (购点法 + 背景加值)
-- ============================================================================

local function BuildAbilitiesStep()
    local rows = {}
    local costs = AbilityMethods.POINT_BUY.costs
    local _, pointsUsed, pointsRemaining = char_:validatePointBuy()

    -- 主属性标记
    local primarySet = {}
    if #char_.classLevels > 0 then
        local cls = Classes.get(char_.classLevels[1].classId)
        if cls and cls.primaryAbility then
            for _, pa in ipairs(cls.primaryAbility) do primarySet[pa] = true end
        end
    end

    -- 背景加值信息
    local bgBonuses = {}
    local bgData = char_.background and Backgrounds.get(char_.background)
    if bgData and bgData.abilityBonuses then
        bgBonuses = bgData.abilityBonuses
    end
    -- 自定义分配
    local bgOverride = char_.backgroundBonusOverride
    local usedBgPoints = 0
    if bgOverride then
        for _, v in pairs(bgOverride) do usedBgPoints = usedBgPoints + v end
    end

    -- 子步骤标签
    table.insert(rows, UI.Label {
        text = "购点分配",
        fontSize = 16, fontColor = C.GOLD, marginBottom = 4,
    })
    table.insert(rows, UI.Label {
        text = string.format("剩余点数: %d / 27", pointsRemaining),
        fontSize = 14,
        fontColor = pointsRemaining >= 0 and C.SUCCESS or C.DANGER,
        marginBottom = 10,
    })

    -- 重置 + 自动分配按钮
    table.insert(rows, UI.Panel {
        flexDirection = "row", gap = 8, marginBottom = 10,
        children = {
            UI.Button {
                text = "重置", variant = "secondary", height = 28, fontSize = 12,
                onClick = function(self)
                    pushUndo()
                    char_:setPointBuyScores({8, 8, 8, 8, 8, 8})
                    char_:recalculate()
                    RebuildStep()
                end,
            },
            UI.Button {
                text = "推荐分配", variant = "secondary", height = 28, fontSize = 12,
                onClick = function(self)
                    pushUndo()
                    -- 根据职业推荐分配
                    local classId = #char_.classLevels > 0 and char_.classLevels[1].classId or "fighter"
                    local recommended = {
                        fighter = {15, 10, 14, 8, 12, 8},
                        wizard  = {8, 14, 13, 15, 12, 8},
                        cleric  = {14, 8, 14, 10, 15, 8},
                        rogue   = {8, 15, 12, 13, 10, 14},
                    }
                    char_:setPointBuyScores(recommended[classId] or {15, 14, 13, 12, 10, 8})
                    char_:recalculate()
                    RebuildStep()
                end,
            },
        },
    })

    -- 6 行属性分配
    for i = 1, 6 do
        local abilityKey = ABILITY_NAMES[i]
        local baseVal = char_.pointBuyScores[i] or 8
        local cost = costs[baseVal] or 0
        local isPrimary = primarySet[abilityKey] or false

        -- 背景加值
        local bgBonus = 0
        if bgOverride then
            bgBonus = bgOverride[abilityKey] or 0
        elseif bgBonuses[abilityKey] then
            bgBonus = bgBonuses[abilityKey]
        end

        local totalVal = baseVal + bgBonus
        -- 还需要加上专长等的加值
        for _, b in ipairs(char_.bonuses) do
            if b.category == "ability" and b.key == i and b.source ~= "background" then
                totalVal = totalVal + (b.value or 0)
            end
        end
        totalVal = math.min(totalVal, 20)
        local mod = AbilityMethods.modifier(totalVal)
        local modStr = mod >= 0 and ("+" .. mod) or tostring(mod)
        local prefix = isPrimary and "★ " or "  "

        table.insert(rows, UI.Panel {
            flexDirection = "row", alignItems = "center", justifyContent = "space-between",
            width = "100%", marginBottom = 4,
            backgroundColor = C.BG_MID, borderRadius = 4, padding = 8,
            children = {
                UI.Label { text = prefix .. ABILITY_NAMES_CN[i] .. "(" .. abilityKey .. ")", fontSize = 13, fontColor = C.TEXT, width = 100 },
                UI.Button {
                    text = "-", variant = "secondary", width = 28, height = 28, fontSize = 14,
                    disabled = baseVal <= 8,
                    onClick = function(self)
                        pushUndo()
                        local scores = {}
                        for j = 1, 6 do scores[j] = char_.pointBuyScores[j] or 8 end
                        scores[i] = math.max(8, scores[i] - 1)
                        char_:setPointBuyScores(scores)
                        char_:recalculate()
                        RebuildStep()
                    end,
                },
                UI.Label { text = tostring(baseVal), fontSize = 16, fontColor = C.GOLD, width = 30, textAlign = "center" },
                UI.Button {
                    text = "+", variant = "secondary", width = 28, height = 28, fontSize = 14,
                    disabled = baseVal >= 15,
                    onClick = function(self)
                        pushUndo()
                        local scores = {}
                        for j = 1, 6 do scores[j] = char_.pointBuyScores[j] or 8 end
                        local newVal = math.min(15, scores[i] + 1)
                        local newCost = costs[newVal] or 0
                        local oldCost = costs[scores[i]] or 0
                        local diff = newCost - oldCost
                        if pointsRemaining >= diff then
                            scores[i] = newVal
                            char_:setPointBuyScores(scores)
                            char_:recalculate()
                        end
                        RebuildStep()
                    end,
                },
                UI.Label { text = "费:" .. cost, fontSize = 11, fontColor = C.TEXT_DIM, width = 35, textAlign = "center" },
                bgBonus > 0
                    and UI.Label { text = "+" .. bgBonus, fontSize = 13, fontColor = C.ACCENT, width = 25, textAlign = "center" }
                    or  UI.Label { text = "", width = 25 },
                UI.Label { text = string.format("= %d (%s)", totalVal, modStr), fontSize = 13, fontColor = C.TEXT, width = 75, textAlign = "right" },
            },
        })
    end

    -- 背景加值分配
    if bgData and bgBonuses then
        local bgBonusKeys = {}
        for k, _ in pairs(bgBonuses) do table.insert(bgBonusKeys, k) end
        table.sort(bgBonusKeys)

        local remainBg = 3 - usedBgPoints
        if not bgOverride then remainBg = 0 end -- default is exactly 3

        table.insert(rows, UI.Divider { spacing = 12, color = C.BORDER })
        table.insert(rows, UI.Label {
            text = "背景加值分配",
            fontSize = 16, fontColor = C.GOLD, marginBottom = 4,
        })
        table.insert(rows, UI.Label {
            text = string.format("背景【%s】允许在以下属性分配3点(每项最多+2)", bgData.name),
            fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 8,
        })

        -- 默认/自定义切换
        table.insert(rows, UI.Panel {
            flexDirection = "row", gap = 8, marginBottom = 8,
            children = {
                ToggleChip("默认(各+1)", not bgOverride, false, function(self)
                    pushUndo()
                    char_.backgroundBonusOverride = nil
                    char_:setBackground(char_.background, nil)
                    char_:recalculate()
                    RebuildStep()
                end),
                ToggleChip("自定义分配", bgOverride ~= nil, false, function(self)
                    pushUndo()
                    -- Initialize override with default 1+1+1
                    local override = {}
                    for k, _ in pairs(bgBonuses) do override[k] = 1 end
                    char_.backgroundBonusOverride = override
                    char_:setBackground(char_.background, override)
                    char_:recalculate()
                    RebuildStep()
                end),
            },
        })

        if bgOverride then
            for _, abilityKey in ipairs(bgBonusKeys) do
                local val = bgOverride[abilityKey] or 0
                local abilityIdx = nil
                for j, n in ipairs(ABILITY_NAMES) do
                    if n == abilityKey then abilityIdx = j break end
                end

                table.insert(rows, UI.Panel {
                    flexDirection = "row", alignItems = "center", gap = 8, marginBottom = 4,
                    children = {
                        UI.Label {
                            text = (abilityIdx and ABILITY_NAMES_CN[abilityIdx] or abilityKey),
                            fontSize = 13, fontColor = C.TEXT, width = 60,
                        },
                        UI.Button {
                            text = "-", variant = "secondary", width = 28, height = 28, fontSize = 14,
                            disabled = val <= 0,
                            onClick = function(self)
                                pushUndo()
                                bgOverride[abilityKey] = math.max(0, val - 1)
                                char_:setBackground(char_.background, bgOverride)
                                char_:recalculate()
                                RebuildStep()
                            end,
                        },
                        UI.Label { text = tostring(val), fontSize = 16, fontColor = C.GOLD, width = 24, textAlign = "center" },
                        UI.Button {
                            text = "+", variant = "secondary", width = 28, height = 28, fontSize = 14,
                            disabled = val >= 2 or remainBg <= 0,
                            onClick = function(self)
                                pushUndo()
                                local total = 0
                                for _, v in pairs(bgOverride) do total = total + v end
                                if total < 3 and val < 2 then
                                    bgOverride[abilityKey] = val + 1
                                    char_:setBackground(char_.background, bgOverride)
                                    char_:recalculate()
                                end
                                RebuildStep()
                            end,
                        },
                    },
                })
            end
            table.insert(rows, UI.Label {
                text = string.format("剩余: %d/3", remainBg),
                fontSize = 12, fontColor = remainBg == 0 and C.SUCCESS or C.DANGER,
                marginTop = 4,
            })
        end
    end

    return UI.Panel {
        width = "100%",
        children = rows,
    }
end

-- ============================================================================
-- Step 5: 熟练项选择
-- ============================================================================

local function BuildProficienciesStep()
    local rows = {}

    -- 1. 技能熟练
    local startClass = char_:getStartingClass()
    local skillChoices = startClass and startClass.skillChoices
    local bgData = char_.background and Backgrounds.get(char_.background)

    -- 背景技能 (锁定)
    local bgSkills = {}
    if bgData then
        for _, sk in ipairs(bgData.skillProficiencies or {}) do
            bgSkills[sk] = true
        end
    end

    -- 当前选中的职业技能
    local selectedSkills = {}
    for _, sk in ipairs(char_.classSkillChoices or {}) do
        selectedSkills[sk] = true
    end

    local totalSelected = #(char_.classSkillChoices or {})
    local maxChoices = skillChoices and skillChoices.count or 0

    table.insert(rows, UI.Label {
        text = string.format("技能熟练 (已选 %d/%d)", totalSelected, maxChoices),
        fontSize = 16, fontColor = C.GOLD, marginBottom = 8,
    })

    -- 背景技能 (不可取消)
    if bgData then
        for _, sk in ipairs(bgData.skillProficiencies or {}) do
            table.insert(rows, UI.Panel {
                flexDirection = "row", alignItems = "center", gap = 8,
                width = "100%", paddingVertical = 4, paddingHorizontal = 8,
                backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 3,
                children = {
                    UI.Label { text = "✓", fontSize = 13, fontColor = C.SUCCESS },
                    UI.Label { text = skillName(sk), fontSize = 13, fontColor = C.TEXT },
                    UI.Label { text = "来源: " .. bgData.name, fontSize = 11, fontColor = C.TEXT_DIM },
                },
            })
        end
        table.insert(rows, UI.Divider { spacing = 6, color = C.BORDER })
    end

    -- 职业可选技能
    if skillChoices then
        local chips = {}
        for _, skill in ipairs(skillChoices.from) do
            if bgSkills[skill] then goto skipSkill end -- 已由背景获得
            local isSel = selectedSkills[skill] or false
            table.insert(chips, ToggleChip(
                skillName(skill) .. " (" .. (SKILL_INFO[skill] and SKILL_INFO[skill].ability or "") .. ")",
                isSel, false,
                function(self)
                    pushUndo()
                    local newSkills = {}
                    local wasSelected = false
                    for _, sk in ipairs(char_.classSkillChoices or {}) do
                        if sk == skill then
                            wasSelected = true
                        else
                            table.insert(newSkills, sk)
                        end
                    end
                    if not wasSelected then
                        if #newSkills < maxChoices then
                            table.insert(newSkills, skill)
                        else
                            newSkills[#newSkills] = skill
                        end
                    end
                    char_:setClassSkills(newSkills)
                    char_:recalculate()
                    RebuildStep()
                end
            ))
            ::skipSkill::
        end
        table.insert(rows, UI.Panel {
            flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 12,
            children = chips,
        })
    end

    -- 2. 专精 (游荡者)
    local rogueExpertise = startClass and startClass.features and startClass.features.expertise
    if rogueExpertise and rogueExpertise.choices then
        local expertiseCount = rogueExpertise.choices.count or 2
        local selectedExp = {}
        for _, sk in ipairs(char_.expertiseChoices or {}) do selectedExp[sk] = true end

        table.insert(rows, UI.Divider { spacing = 10, color = C.BORDER })
        table.insert(rows, UI.Label {
            text = string.format("专精 (已选 %d/%d)", #(char_.expertiseChoices or {}), expertiseCount),
            fontSize = 16, fontColor = C.GOLD, marginBottom = 4,
        })
        table.insert(rows, UI.Label {
            text = "选择已熟练的技能，熟练加值翻倍",
            fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 6,
        })

        -- 可选: 所有已熟练技能（从 computed 汇总，自动去重所有来源）
        local allProfSkills = {}
        local profMap = char_.computed and char_.computed.skillProficiencies or {}
        for sk in pairs(profMap) do
            allProfSkills[#allProfSkills + 1] = sk
        end
        table.sort(allProfSkills)

        local expChips = {}
        for _, skill in ipairs(allProfSkills) do
            local isSel = selectedExp[skill] or false
            table.insert(expChips, ToggleChip(
                skillName(skill),
                isSel, false,
                function(self)
                    pushUndo()
                    local newExp = {}
                    local wasSelected = false
                    for _, sk in ipairs(char_.expertiseChoices or {}) do
                        if sk == skill then wasSelected = true
                        else table.insert(newExp, sk) end
                    end
                    if not wasSelected then
                        if #newExp < expertiseCount then
                            table.insert(newExp, skill)
                        else
                            newExp[#newExp] = skill
                        end
                    end
                    char_:setExpertise(newExp)
                    char_:recalculate()
                    RebuildStep()
                end
            ))
        end
        table.insert(rows, UI.Panel {
            flexDirection = "row", flexWrap = "wrap", gap = 6,
            children = expChips,
        })
    end

    -- 3. 语言
    local spData = char_.species and Species.get(char_.species)
    if spData and spData.languages then
        table.insert(rows, UI.Divider { spacing = 10, color = C.BORDER })
        table.insert(rows, UI.Label {
            text = "语言", fontSize = 16, fontColor = C.GOLD, marginBottom = 6,
        })
        for _, lang in ipairs(spData.languages) do
            table.insert(rows, UI.Label {
                text = "• " .. lang, fontSize = 13, fontColor = C.TEXT, marginBottom = 2,
            })
        end
    end

    return UI.Panel {
        width = "100%",
        children = rows,
    }
end

-- ============================================================================
-- Step 6: 法术选择
-- ============================================================================

local function BuildSpellsStep()
    local rows = {}

    if not isCaster() then
        table.insert(rows, UI.Panel {
            width = "100%", height = 200, justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "当前职业无法施法", fontSize = 16, fontColor = C.TEXT_DIM },
                UI.Label { text = "你可以直接保存角色", fontSize = 13, fontColor = C.TEXT_DIM, marginTop = 8 },
            },
        })
        return UI.Panel { width = "100%", children = rows }
    end

    local cl = char_.classLevels[1]
    local classId = cl.classId
    local classData = Classes.get(classId)

    -- 获取施法信息
    local castInfo = classData and classData.spellcasting
    if not castInfo and cl.subclassId then
        local sub = Classes.getSubclass(classId, cl.subclassId)
        if sub then castInfo = sub.spellcasting end
    end
    if not castInfo then
        table.insert(rows, UI.Label { text = "施法数据加载失败", fontSize = 14, fontColor = C.DANGER })
        return UI.Panel { width = "100%", children = rows }
    end

    -- 确定法术来源 class (wizard/cleric for spell list)
    local spellListClass = classId
    if classId == "fighter" or classId == "rogue" then
        spellListClass = "wizard" -- EK/AT use wizard spell list
    end

    local casterFraction = 1
    if castInfo.casterLevelFraction then
        casterFraction = castInfo.casterLevelFraction
    end
    local maxSpellLevel = SpellsBuilder.maxSpellLevelForCaster(cl.level, casterFraction)

    -- 当前选择
    local sel = char_.spellSelections[classId] or {}
    local selectedCantrips = sel.cantrips or {}

    local selectedCantripSet = {}
    for _, s in ipairs(selectedCantrips) do selectedCantripSet[s] = true end

    -- 戏法数量
    local cantripsNeeded = 0
    if castInfo.cantripsKnown then
        cantripsNeeded = SpellsBuilder.getCantripsKnownCount(castInfo.cantripsKnown, cl.level)
    end

    -- 是否为法术书施法者(法师)
    local isSpellbookCaster = castInfo.spellbookStart ~= nil

    -- 环级法术数量
    local spellbookNeeded = 0  -- 法术书需选数量
    local preparedNeeded = 0   -- 准备法术需选数量
    local spellsNeeded = 0     -- 非法术书施法者的选择数量

    if isSpellbookCaster then
        -- 法术书施法者(法师): 两阶段
        spellbookNeeded = castInfo.spellbookStart or 6
        local abilityIdx = ({STR=1,DEX=2,CON=3,INT=4,WIS=5,CHA=6})[castInfo.ability] or 4
        local abilityMod = char_.computed and char_.computed.abilityMods[abilityIdx] or 0
        preparedNeeded = SpellsBuilder.getPreparedCount(abilityMod, cl.level)
    elseif castInfo.type == "prepared" then
        -- 准备型(牧师等): 直接从完整列表准备
        local abilityIdx = ({STR=1,DEX=2,CON=3,INT=4,WIS=5,CHA=6})[castInfo.ability] or 4
        local abilityMod = char_.computed and char_.computed.abilityMods[abilityIdx] or 0
        spellsNeeded = SpellsBuilder.getPreparedCount(abilityMod, cl.level)
    elseif castInfo.type == "known" then
        -- 已知型: fixed count from table
        if castInfo.spellsKnown then
            spellsNeeded = castInfo.spellsKnown[cl.level] or 0
        end
    end

    -- 当前已选数据
    local selectedSpellbook = sel.spellbook or {}
    local selectedPrepared = sel.preparedSpells or {}
    local selectedSpells = sel.knownSpells or sel.preparedSpells or {} -- 非法术书施法者用
    local selectedSpellSet = {}
    for _, s in ipairs(selectedSpells) do selectedSpellSet[s] = true end

    -- ===== 戏法 =====
    if cantripsNeeded > 0 then
        local cantrips = SpellsBuilder.getCantrips(spellListClass)
        table.insert(rows, UI.Label {
            text = string.format("戏法 (已选 %d/%d)", #selectedCantrips, cantripsNeeded),
            fontSize = 16, fontColor = C.GOLD, marginBottom = 6,
        })

        local chips = {}
        for _, spell in ipairs(cantrips) do
            local isSel = selectedCantripSet[spell.id] or false
            table.insert(chips, ToggleChip(
                spell.name,
                isSel, false,
                function(self)
                    pushUndo()
                    local newCantrips = {}
                    local wasSelected = false
                    for _, s in ipairs(selectedCantrips) do
                        if s == spell.id then wasSelected = true
                        else table.insert(newCantrips, s) end
                    end
                    if not wasSelected then
                        if #newCantrips < cantripsNeeded then
                            table.insert(newCantrips, spell.id)
                        else
                            newCantrips[#newCantrips] = spell.id
                        end
                    end
                    local newSel = {}
                    for k, v in pairs(sel) do newSel[k] = v end
                    newSel.cantrips = newCantrips
                    char_:setSpellSelections(classId, newSel)
                    setDetail(spell.name, spell.description or "")
                    RebuildStep()
                end
            ))
        end
        table.insert(rows, UI.Panel {
            flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 12,
            children = chips,
        })
    end

    -- ===== 环级法术 =====
    if maxSpellLevel >= 1 and isSpellbookCaster and spellbookNeeded > 0 then
        -- ==========================================
        -- 法术书施法者(法师): 两阶段选择
        -- ==========================================
        local leveled = SpellsBuilder.getLeveledSpells(spellListClass, maxSpellLevel)

        -- ---- 阶段1: 法术书 ----
        local selectedSpellbookSet = {}
        for _, s in ipairs(selectedSpellbook) do selectedSpellbookSet[s] = true end

        table.insert(rows, UI.Divider { spacing = 8, color = C.BORDER })
        table.insert(rows, UI.Label {
            text = string.format("法术书 (已选 %d/%d)", #selectedSpellbook, spellbookNeeded),
            fontSize = 16, fontColor = C.GOLD, marginBottom = 4,
        })
        table.insert(rows, UI.Label {
            text = "选择写入法术书的法术，之后从中准备每日可用法术",
            fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 8,
        })

        for spellLvl = 1, maxSpellLevel do
            local spellsAtLevel = {}
            for _, spell in ipairs(leveled) do
                if spell.level == spellLvl then
                    table.insert(spellsAtLevel, spell)
                end
            end
            if #spellsAtLevel == 0 then goto nextBookLevel end

            table.insert(rows, UI.Label {
                text = string.format("%d环", spellLvl),
                fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 2, marginTop = 4,
            })

            local chips = {}
            for _, spell in ipairs(spellsAtLevel) do
                local isSel = selectedSpellbookSet[spell.id] or false
                local tags = ""
                if spell.ritual then tags = tags .. " [仪式]" end
                if spell.concentration then tags = tags .. " [专注]" end
                table.insert(chips, ToggleChip(
                    spell.name .. tags,
                    isSel, false,
                    function(self)
                        pushUndo()
                        local newBook = {}
                        local wasSelected = false
                        for _, s in ipairs(selectedSpellbook) do
                            if s == spell.id then wasSelected = true
                            else table.insert(newBook, s) end
                        end
                        if not wasSelected then
                            if #newBook < spellbookNeeded then
                                table.insert(newBook, spell.id)
                            else
                                newBook[#newBook] = spell.id
                            end
                        end
                        -- 从法术书移除的法术也要从准备列表移除
                        local removedSet = {}
                        local newBookSet = {}
                        for _, s in ipairs(newBook) do newBookSet[s] = true end
                        local newPrep = {}
                        for _, s in ipairs(selectedPrepared) do
                            if newBookSet[s] then
                                table.insert(newPrep, s)
                            end
                        end
                        local newSel = {}
                        for k, v in pairs(sel) do newSel[k] = v end
                        newSel.spellbook = newBook
                        newSel.preparedSpells = newPrep
                        char_:setSpellSelections(classId, newSel)
                        setDetail(spell.name, spell.description or "")
                        RebuildStep()
                    end
                ))
            end
            table.insert(rows, UI.Panel {
                flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 6,
                children = chips,
            })
            ::nextBookLevel::
        end

        -- ---- 阶段2: 准备法术 (从法术书中选) ----
        if #selectedSpellbook > 0 then
            local selectedPreparedSet = {}
            for _, s in ipairs(selectedPrepared) do selectedPreparedSet[s] = true end

            table.insert(rows, UI.Divider { spacing = 12, color = C.GOLD })
            table.insert(rows, UI.Label {
                text = string.format("准备法术 (已选 %d/%d)", #selectedPrepared, preparedNeeded),
                fontSize = 16, fontColor = {180, 140, 255, 255}, marginBottom = 4,
            })
            table.insert(rows, UI.Label {
                text = "从法术书中选择每日准备的法术",
                fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 8,
            })

            -- 从法术书中列出可准备的法术(按环级分组)
            local bookSpellData = {}
            for _, spell in ipairs(leveled) do
                if selectedSpellbookSet[spell.id] then
                    table.insert(bookSpellData, spell)
                end
            end

            for spellLvl = 1, maxSpellLevel do
                local spellsAtLevel = {}
                for _, spell in ipairs(bookSpellData) do
                    if spell.level == spellLvl then
                        table.insert(spellsAtLevel, spell)
                    end
                end
                if #spellsAtLevel == 0 then goto nextPrepLevel end

                table.insert(rows, UI.Label {
                    text = string.format("%d环", spellLvl),
                    fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 2, marginTop = 4,
                })

                local chips = {}
                for _, spell in ipairs(spellsAtLevel) do
                    local isSel = selectedPreparedSet[spell.id] or false
                    local tags = ""
                    if spell.ritual then tags = tags .. " [仪式]" end
                    if spell.concentration then tags = tags .. " [专注]" end
                    table.insert(chips, ToggleChip(
                        spell.name .. tags,
                        isSel, false,
                        function(self)
                            pushUndo()
                            local newPrep = {}
                            local wasSelected = false
                            for _, s in ipairs(selectedPrepared) do
                                if s == spell.id then wasSelected = true
                                else table.insert(newPrep, s) end
                            end
                            if not wasSelected then
                                if #newPrep < preparedNeeded then
                                    table.insert(newPrep, spell.id)
                                else
                                    newPrep[#newPrep] = spell.id
                                end
                            end
                            local newSel = {}
                            for k, v in pairs(sel) do newSel[k] = v end
                            newSel.preparedSpells = newPrep
                            char_:setSpellSelections(classId, newSel)
                            setDetail(spell.name, spell.description or "")
                            RebuildStep()
                        end
                    ))
                end
                table.insert(rows, UI.Panel {
                    flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 6,
                    children = chips,
                })
                ::nextPrepLevel::
            end
        end

    elseif maxSpellLevel >= 1 and spellsNeeded > 0 then
        -- ==========================================
        -- 非法术书施法者(牧师/已知型): 原有逻辑
        -- ==========================================
        local leveled = SpellsBuilder.getLeveledSpells(spellListClass, maxSpellLevel)
        local spellFieldName = castInfo.type == "prepared" and "preparedSpells" or "knownSpells"

        table.insert(rows, UI.Divider { spacing = 8, color = C.BORDER })

        -- 按环级分组
        for spellLvl = 1, maxSpellLevel do
            local spellsAtLevel = {}
            for _, spell in ipairs(leveled) do
                if spell.level == spellLvl then
                    table.insert(spellsAtLevel, spell)
                end
            end
            if #spellsAtLevel == 0 then goto nextLevel end

            table.insert(rows, UI.Label {
                text = string.format("%d环法术 (已选 %d/%d)", spellLvl, #selectedSpells, spellsNeeded),
                fontSize = 14, fontColor = C.GOLD, marginBottom = 4, marginTop = 6,
            })

            local chips = {}
            for _, spell in ipairs(spellsAtLevel) do
                local isSel = selectedSpellSet[spell.id] or false
                local tags = ""
                if spell.ritual then tags = tags .. " [仪式]" end
                if spell.concentration then tags = tags .. " [专注]" end
                table.insert(chips, ToggleChip(
                    spell.name .. tags,
                    isSel, false,
                    function(self)
                        pushUndo()
                        local newSpells = {}
                        local wasSelected = false
                        for _, s in ipairs(selectedSpells) do
                            if s == spell.id then wasSelected = true
                            else table.insert(newSpells, s) end
                        end
                        if not wasSelected then
                            if #newSpells < spellsNeeded then
                                table.insert(newSpells, spell.id)
                            else
                                newSpells[#newSpells] = spell.id
                            end
                        end
                        local newSel = {}
                        for k, v in pairs(sel) do newSel[k] = v end
                        newSel[spellFieldName] = newSpells
                        char_:setSpellSelections(classId, newSel)
                        setDetail(spell.name, spell.description or "")
                        RebuildStep()
                    end
                ))
            end
            table.insert(rows, UI.Panel {
                flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 6,
                children = chips,
            })
            ::nextLevel::
        end
    end

    return UI.Panel {
        width = "100%",
        children = rows,
    }
end

-- ============================================================================
-- 左侧边栏 (角色摘要)
-- ============================================================================

local function BuildSidebar()
    char_:recalculate()
    local comp = char_.computed or {}
    local abilities = comp.abilities or {10,10,10,10,10,10}
    local mods = comp.abilityMods or {0,0,0,0,0,0}

    -- 主属性标记
    local primarySet = {}
    if #char_.classLevels > 0 then
        local cls = Classes.get(char_.classLevels[1].classId)
        if cls and cls.primaryAbility then
            for _, pa in ipairs(cls.primaryAbility) do primarySet[pa] = true end
        end
    end

    local abilityRows = {}
    for i = 1, 6 do
        local modStr = mods[i] >= 0 and ("+" .. mods[i]) or tostring(mods[i])
        local prefix = primarySet[ABILITY_NAMES[i]] and "★" or " "
        table.insert(abilityRows, UI.Panel {
            flexDirection = "row", justifyContent = "space-between", width = "100%", paddingVertical = 2,
            children = {
                UI.Label { text = prefix .. Species.ABILITY_SHORT_CN[i], fontSize = 12, fontColor = C.TEXT_DIM },
                UI.Label { text = string.format("%d (%s)", abilities[i], modStr), fontSize = 12, fontColor = C.TEXT },
            },
        })
    end

    return UI.Panel {
        width = "100%", padding = 10,
        children = {
            -- 角色立绘占位
            UI.Panel {
                width = "100%", height = 60, backgroundColor = C.BG_LIGHT,
                borderRadius = 6, justifyContent = "center", alignItems = "center",
                marginBottom = 8,
                children = {
                    UI.Label { text = char_:getClassName(), fontSize = 16, fontColor = C.GOLD },
                },
            },
            -- 姓名输入
            UI.TextField {
                value = char_.name, placeholder = "角色名称...",
                fontSize = 13, height = 30, width = "100%", marginBottom = 8,
                onChange = function(self, value) char_.name = value end,
            },
            -- 标签行
            UI.Label {
                text = char_:getClassName() .. "·" .. char_:getSpeciesName() .. "·" .. char_:getBackgroundName(),
                fontSize = 11, fontColor = C.TEXT_DIM, marginBottom = 8,
            },
            -- 统计
            UI.Panel {
                flexDirection = "row", gap = 8, marginBottom = 8,
                children = {
                    UI.Label { text = string.format("生命值 %d", comp.hp or 0), fontSize = 12, fontColor = C.SUCCESS },
                    UI.Label { text = string.format("护甲 %d", comp.ac or 0), fontSize = 12, fontColor = C.ACCENT },
                },
            },
            UI.Divider { spacing = 4, color = C.BORDER },
            -- 6维属性
            table.unpack(abilityRows),
        },
    }
end

-- ============================================================================
-- 步骤验证 (每步是否已完成所有必选项)
-- ============================================================================

--- 验证某个步骤是否已完成所有必选项
---@param stepIndex number 1-6
---@return boolean valid, string[] errors
local function validateStep(stepIndex)
    local stepId = STEPS[stepIndex] and STEPS[stepIndex].id
    if not stepId then return true, {} end
    local errors = {}

    if stepId == "class" then
        -- 必须选择职业
        if #char_.classLevels == 0 then
            table.insert(errors, "未选择职业")
        else
            local cl = char_.classLevels[1]
            local cls = Classes.get(cl.classId)
            if cls then
                -- 职业技能选择数量
                if cls.skillChoices then
                    local chosen = #(char_.classSkillChoices or {})
                    if chosen < cls.skillChoices.count then
                        table.insert(errors, string.format("技能选择 (%d/%d)", chosen, cls.skillChoices.count))
                    end
                end
                -- 战斗风格 (战士等有 fighting_style feature 的职业)
                if cls.features and cls.features.fighting_style and cls.features.fighting_style.choices then
                    if not char_.fightingStyle then
                        table.insert(errors, "未选择战斗风格")
                    end
                end
            end
        end

    elseif stepId == "species" then
        if not char_.species then
            table.insert(errors, "未选择物种")
        else
            local sp = Species.get(char_.species)
            if sp then
                -- 有子血统时必须选择
                if sp.lineages and #sp.lineages > 0 and not char_.lineage then
                    table.insert(errors, "未选择子血统")
                end
                -- keen_senses 技能选择 (精灵)
                for _, trait in ipairs(sp.traits or {}) do
                    if trait.id == "keen_senses" and trait.skillChoice then
                        if not char_.keenSensesSkill then
                            table.insert(errors, "未选择敏锐感官技能")
                        end
                        break
                    end
                end
            end
        end

    elseif stepId == "background" then
        if not char_.background then
            table.insert(errors, "未选择背景")
        end

    elseif stepId == "abilities" then
        local valid, _, remaining = char_:validatePointBuy()
        if not valid then
            table.insert(errors, "购点超支")
        end
        -- 自定义背景加值分配需要总和为 3
        if char_.backgroundBonusOverride then
            local sum = 0
            for _, v in pairs(char_.backgroundBonusOverride) do sum = sum + v end
            if sum ~= 3 then
                table.insert(errors, string.format("背景加值需分配3点 (当前%d)", sum))
            end
        end

    elseif stepId == "proficiencies" then
        local startClass = char_:getStartingClass()
        if startClass and startClass.skillChoices then
            local chosen = #(char_.classSkillChoices or {})
            if chosen < startClass.skillChoices.count then
                table.insert(errors, string.format("技能选择 (%d/%d)", chosen, startClass.skillChoices.count))
            end
        end
        -- 专精 (游荡者)
        if startClass and startClass.features and startClass.features.expertise then
            local expReq = startClass.features.expertise.choices and startClass.features.expertise.choices.count or 2
            local chosen = #(char_.expertiseChoices or {})
            if chosen < expReq then
                table.insert(errors, string.format("专精选择 (%d/%d)", chosen, expReq))
            end
        end

    elseif stepId == "spells" then
        if not isCaster() then
            -- 非施法职业无需验证
            return true, {}
        end
        local cl = char_.classLevels[1]
        local classId = cl.classId
        local classData = Classes.get(classId)
        local castInfo = classData and classData.spellcasting
        if not castInfo and cl.subclassId then
            local sub = Classes.getSubclass(classId, cl.subclassId)
            if sub then castInfo = sub.spellcasting end
        end
        if castInfo then
            local sel = char_.spellSelections[classId] or {}
            -- 戏法数量
            if castInfo.cantripsKnown then
                local needed = SpellsBuilder.getCantripsKnownCount(castInfo.cantripsKnown, cl.level)
                local chosen = #(sel.cantrips or {})
                if chosen < needed then
                    table.insert(errors, string.format("戏法 (%d/%d)", chosen, needed))
                end
            end
            -- 环级法术
            local spellsNeeded = 0
            if castInfo.type == "prepared" then
                local abilityIdx = ({STR=1,DEX=2,CON=3,INT=4,WIS=5,CHA=6})[castInfo.ability] or 4
                local abilityMod = char_.computed and char_.computed.abilityMods[abilityIdx] or 0
                spellsNeeded = SpellsBuilder.getPreparedCount(abilityMod, cl.level)
            elseif castInfo.type == "known" then
                if castInfo.spellsKnown then
                    spellsNeeded = castInfo.spellsKnown[cl.level] or 0
                end
            elseif castInfo.type == "spellbook" then
                spellsNeeded = 6
            end
            if spellsNeeded > 0 then
                local selectedSpells = sel.knownSpells or sel.preparedSpells or sel.spellbook or {}
                local chosen = #selectedSpells
                if chosen < spellsNeeded then
                    table.insert(errors, string.format("法术 (%d/%d)", chosen, spellsNeeded))
                end
            end
        end
    end

    return #errors == 0, errors
end

--- 验证所有步骤，返回所有未完成步骤及其错误
---@return boolean allValid, table[] stepErrors  -- {{stepIndex, stepLabel, errors}, ...}
local function validateAllSteps()
    local allValid = true
    local stepErrors = {}
    for i, step in ipairs(STEPS) do
        if step.id == "spells" and not isCaster() then goto continue end
        local valid, errors = validateStep(i)
        if not valid then
            allValid = false
            table.insert(stepErrors, { stepIndex = i, stepLabel = step.label, errors = errors })
        end
        ::continue::
    end
    return allValid, stepErrors
end

-- ============================================================================
-- 步骤指示器
-- ============================================================================

local function BuildStepIndicator()
    local tabs = {}
    for i, step in ipairs(STEPS) do
        local isActive = i == currentStep_
        local isVisited = i < currentStep_
        local isDisabled = i > currentStep_

        -- 法术步骤: 非施法职业直接隐藏
        if step.id == "spells" and not isCaster() then
            goto continue
        end

        -- 已访问过的步骤根据验证结果决定红/绿点
        local stepValid = true
        if isVisited then
            stepValid = validateStep(i)
        end

        local textColor = isActive and C.GOLD or (isVisited and C.TEXT or C.TEXT_DIM)
        local indicator = isActive and "●" or (isVisited and "●" or "○")
        local indicatorColor = isActive and C.GOLD
            or (isVisited and (stepValid and C.SUCCESS or C.DANGER) or C.TEXT_DIM)

        table.insert(tabs, UI.Panel {
            alignItems = "center", paddingHorizontal = 10, paddingVertical = 6,
            cursor = (isVisited and not isDisabled) and "pointer" or "default",
            onClick = isVisited and not isDisabled and function(self)
                currentStep_ = i
                RebuildAll()
            end or nil,
            children = {
                UI.Label { text = step.label, fontSize = 13, fontColor = textColor },
                UI.Label { text = indicator, fontSize = 8, fontColor = indicatorColor, marginTop = 2 },
            },
        })
        ::continue::
    end
    return UI.Panel {
        flexDirection = "row", justifyContent = "center", alignItems = "center",
        width = "100%", paddingVertical = 4,
        backgroundColor = C.BG_MID, borderBottomWidth = 1, borderColor = C.BORDER,
        children = tabs,
    }
end

-- ============================================================================
-- 底部导航栏
-- ============================================================================

local function BuildBottomBar()
    local isFirstStep = currentStep_ == 1
    local isLastStep = currentStep_ == #STEPS
    -- 非施法职业在第5步就是最后一步
    local effectiveLastStep = isCaster() and #STEPS or (#STEPS - 1)
    local isEffectiveLastStep = currentStep_ >= effectiveLastStep

    return UI.Panel {
        flexDirection = "row", justifyContent = "space-between", alignItems = "center",
        padding = 10, paddingHorizontal = 20,
        backgroundColor = C.BG_MID, borderTopWidth = 1, borderColor = C.BORDER,
        children = {
            -- 上一步
            isFirstStep
                and UI.Panel { width = 100 }
                or UI.Button {
                    text = "< 上一步", variant = "secondary", height = 36, fontSize = 13, width = 100,
                    onClick = function(self)
                        currentStep_ = currentStep_ - 1
                        -- 非施法者跳过法术步骤
                        if STEPS[currentStep_].id == "spells" and not isCaster() then
                            currentStep_ = currentStep_ - 1
                        end
                        RebuildAll()
                    end,
                },

            -- 下一步 / 保存
            isEffectiveLastStep
                and UI.Button {
                    text = "保存角色", variant = "primary", height = 36, fontSize = 14, width = 140,
                    onClick = function(self)
                        -- 验证所有步骤
                        local allValid, stepErrors = validateAllSteps()
                        if not allValid then
                            local parts = {}
                            for _, se in ipairs(stepErrors) do
                                table.insert(parts, se.stepLabel .. ": " .. table.concat(se.errors, ", "))
                            end
                            UI.Toast.Show("请先完成: " .. table.concat(parts, " | "), { variant = "danger", duration = 4 })
                            -- 跳转到第一个有问题的步骤
                            currentStep_ = stepErrors[1].stepIndex
                            RebuildAll()
                            return
                        end
                        if char_.name == "" then
                            char_.name = char_:getClassName() .. " " .. tostring(os.time() % 10000)
                        end
                        char_:recalculate()
                        SaveManager.SaveCharacter(char_)
                        UI.Toast.Show("角色已保存!", { variant = "success", duration = 2 })
                        SM.switchTo("CharLibrary")
                    end,
                }
                or UI.Button {
                    text = "下一步 >", variant = "primary", height = 36, fontSize = 13, width = 100,
                    onClick = function(self)
                        currentStep_ = currentStep_ + 1
                        -- 非施法者跳过法术步骤
                        if currentStep_ <= #STEPS and STEPS[currentStep_].id == "spells" and not isCaster() then
                            currentStep_ = currentStep_ + 1
                        end
                        if currentStep_ > #STEPS then currentStep_ = #STEPS end
                        RebuildAll()
                    end,
                },

            -- 退出
            UI.Button {
                text = "退出", variant = "secondary", height = 36, fontSize = 13, width = 80,
                onClick = function(self)
                    SM.switchTo("CharLibrary")
                end,
            },
        },
    }
end

-- ============================================================================
-- 重建
-- ============================================================================

--- 重建当前步骤内容
function RebuildStep(rightOnly)
    if not stepContainer_ then return end

    -- 局部刷新：仅重建右列详情面板（避免整步骤闪烁）
    if rightOnly and rightPanel_ and rebuildDetail_ then
        local savedRX, savedRY = 0, 0
        if rightSV_ and rightSV_.GetScroll then
            savedRX, savedRY = rightSV_:GetScroll()
        end
        rightPanel_:ClearChildren()
        local detailItems = rebuildDetail_()
        for _, item in ipairs(detailItems) do
            rightPanel_:AddChild(item)
        end
        if rightSV_ and rightSV_.SetScroll then
            rightSV_:SetScroll(savedRX, savedRY)
        end
        -- 注意：rightOnly 路径不再重建侧边栏，避免 ClearChildren 触发全局闪烁
        return
    end

    -- 全量刷新：重建整个步骤
    local savedLeftX, savedLeftY = 0, 0
    local savedRightX, savedRightY = 0, 0
    if leftSV_ and leftSV_.GetScroll then
        savedLeftX, savedLeftY = leftSV_:GetScroll()
    end
    if rightSV_ and rightSV_.GetScroll then
        savedRightX, savedRightY = rightSV_:GetScroll()
    end

    stepContainer_:ClearChildren()

    local content
    local stepId = STEPS[currentStep_] and STEPS[currentStep_].id
    if stepId == "class" then
        content = BuildClassStep()
    elseif stepId == "species" then
        content = BuildSpeciesStep()
    elseif stepId == "background" then
        content = BuildBackgroundStep()
    elseif stepId == "abilities" then
        content = BuildAbilitiesStep()
    elseif stepId == "proficiencies" then
        content = BuildProficienciesStep()
    elseif stepId == "spells" then
        content = BuildSpellsStep()
    end

    if content then
        if stepId == "abilities" or stepId == "proficiencies" or stepId == "spells" then
            stepContainer_:AddChild(UI.ScrollView {
                width = "100%", height = "100%",
                children = { UI.Panel { width = "100%", paddingRight = SB_PAD, children = { content } } },
            })
        else
            stepContainer_:AddChild(content)
        end
    end

    if leftSV_ and leftSV_.SetScroll then
        leftSV_:SetScroll(savedLeftX, savedLeftY)
    end
    if rightSV_ and rightSV_.SetScroll then
        rightSV_:SetScroll(savedRightX, savedRightY)
    end

    -- 侧边栏也刷新
    if sidebarContainer_ then
        sidebarContainer_:ClearChildren()
        sidebarContainer_:AddChild(BuildSidebar())
    end
end

--- 重建所有 (步骤指示器 + 步骤内容 + 底部栏)
function RebuildAll()
    if not root_ then return end
    root_:ClearChildren()

    stepContainer_ = UI.Panel { width = "100%", flexGrow = 1, flexShrink = 1, flexBasis = 0 }
    sidebarContainer_ = UI.Panel { width = "100%" }
    detailContainer_ = UI.Panel {
        width = "100%", padding = 10,
    }

    -- 初始化详情面板
    if detailTitle_ then
        detailContainer_:AddChild(UI.Panel {
            width = "100%",
            children = {
                UI.Label { text = detailTitle_ or "", fontSize = 16, fontColor = C.GOLD, marginBottom = 8 },
                UI.Label { text = detailText_ or "", fontSize = 12, fontColor = C.TEXT, lineHeight = 1.5 },
            },
        })
    end

    root_:AddChild(BuildStepIndicator())

    -- 三列主区域
    root_:AddChild(UI.Panel {
        flexDirection = "row", flexGrow = 1, flexBasis = 0,
        children = {
            -- 左列: 角色摘要
            UI.Panel {
                width = 160, backgroundColor = C.BG_MID,
                borderRightWidth = 1, borderColor = C.BORDER,
                children = { sidebarContainer_ },
            },
            -- 中列: 步骤内容 (步骤1/2/3内部自带双列ScrollView，不能再套)
            UI.Panel {
                flexGrow = 1, flexBasis = 0,
                padding = 16,
                children = { stepContainer_ },
            },
            -- 右列: 详情面板 (可滚动)
            UI.ScrollView {
                width = 240, backgroundColor = C.BG_MID,
                borderLeftWidth = 1, borderColor = C.BORDER,
                padding = 0,
                children = { UI.Panel { width = "100%", paddingRight = SB_PAD, children = { detailContainer_ } } },
            },
        },
    })

    root_:AddChild(BuildBottomBar())

    -- 填充步骤内容
    RebuildStep()
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function CharBuilderScreen.Init(params)
    SM.restoreBackgroundViewport()
    params = params or {}

    opStack_ = OpStack.New(30)
    currentStep_ = 1
    detailTitle_ = nil
    detailText_ = nil

    -- 加载或新建角色 (同步, SaveManager 已在 CharLibrary 中初始化)
    if params.charId then
        char_ = SaveManager.LoadCharacter(params.charId) or BCC.New("新英雄")
    else
        char_ = BCC.New("")
    end
    char_:recalculate()

    root_ = UI.Panel {
        width = "100%", height = "100%",
        backgroundColor = C.BG_DARK,
    }
    UI.SetRoot(root_, true)
    RebuildAll()
    print("[CharBuilderScreen] 角色构建画面已加载 (v2, 6步)")
end

function CharBuilderScreen.Shutdown()
    char_ = nil
    opStack_ = nil
    root_ = nil
    stepContainer_ = nil
    sidebarContainer_ = nil
    detailContainer_ = nil
    stepIndicator_ = nil
    currentStep_ = 1
    detailTitle_ = nil
    detailText_ = nil
    print("[CharBuilderScreen] 角色构建画面已卸载")
end

return CharBuilderScreen
