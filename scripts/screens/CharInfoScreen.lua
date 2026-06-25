-- ============================================================================
-- CharInfoScreen.lua — 角色信息面板 (全屏, 3 Tab)
-- Tab 1: 基础信息 (属性/技能/特性)
-- Tab 2: 装备与物品 (装备栏/武器组/背包)
-- Tab 3: 法术 (仅法系角色, 复用 SpellManageScreen 逻辑)
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local SaveManager = require("charbuilder.SaveManager")
local Classes = require("charbuilder.data.classes")
local Species = require("charbuilder.data.species")
local Backgrounds = require("charbuilder.data.backgrounds")
local Feats = require("charbuilder.data.feats")
local AbilityMethods = require("charbuilder.data.ability_methods")
local WeaponsData = require("battle.data.weapons")
local ArmorsData = require("battle.data.armors")
local ItemsData = require("battle.data.items")
local EquipSlots = require("charbuilder.data.equipment_slots")
local SpellsBuilder = require("charbuilder.data.spells_builder")

local CharInfoScreen = {}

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
    SLOT_BG    = {38, 32, 48, 255},
    SLOT_EMPTY = {55, 48, 68, 200},
    TAB_ACTIVE = {80, 60, 120, 255},
    TAB_INACTIVE = {40, 34, 52, 255},
}

local ABILITY_NAMES = { "力量", "敏捷", "体质", "智力", "感知", "魅力" }
local ABILITY_KEYS = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }

-- 技能列表: {name, abilityIndex}
local SKILLS = {
    { name = "杂技",   key = "acrobatics",       ability = 2 },
    { name = "驯兽",   key = "animal_handling",   ability = 5 },
    { name = "奥秘",   key = "arcana",            ability = 4 },
    { name = "运动",   key = "athletics",         ability = 1 },
    { name = "欺瞒",   key = "deception",         ability = 6 },
    { name = "历史",   key = "history",           ability = 4 },
    { name = "洞察",   key = "insight",           ability = 5 },
    { name = "威吓",   key = "intimidation",      ability = 6 },
    { name = "调查",   key = "investigation",     ability = 4 },
    { name = "医药",   key = "medicine",          ability = 5 },
    { name = "自然",   key = "nature",            ability = 4 },
    { name = "察觉",   key = "perception",        ability = 5 },
    { name = "表演",   key = "performance",       ability = 6 },
    { name = "游说",   key = "persuasion",        ability = 6 },
    { name = "宗教",   key = "religion",          ability = 4 },
    { name = "巧手",   key = "sleight_of_hand",   ability = 2 },
    { name = "隐匿",   key = "stealth",           ability = 2 },
    { name = "求生",   key = "survival",          ability = 5 },
}

---@type table|nil
local root_ = nil
---@type table|nil  -- BCC instance
local char_ = nil
---@type string|nil
local charId_ = nil
---@type number
local activeTab_ = 1   -- 1=基础信息, 2=装备与物品, 3=法术
---@type table|nil
local contentContainer_ = nil
---@type table|nil
local tabBarContainer_ = nil

-- ============================================================================
-- 辅助: 分隔线
-- ============================================================================

local function Divider()
    return UI.Panel {
        width = "100%", height = 1,
        backgroundColor = C.BORDER,
        marginTop = 8, marginBottom = 8,
    }
end

--- 小标题
local function SectionTitle(text)
    return UI.Label {
        text = text, fontSize = 14, fontColor = C.GOLD,
        marginBottom = 6, marginTop = 4,
    }
end

--- 信息行
local function InfoRow(label, value, valueColor)
    return UI.Panel {
        flexDirection = "row", width = "100%",
        marginBottom = 3,
        children = {
            UI.Label { text = label, fontSize = 13, fontColor = C.TEXT_DIM, width = 90 },
            UI.Label { text = tostring(value), fontSize = 13, fontColor = valueColor or C.TEXT, flexShrink = 1 },
        },
    }
end

-- ============================================================================
-- Tab 1: 基础信息
-- ============================================================================

local function BuildBasicInfoTab()
    if not char_ or not char_.computed then return UI.Panel {} end
    local comp = char_.computed
    local charLevel = char_:getCharacterLevel()

    -- 左栏内容
    local leftItems = {}

    -- 角色名称
    leftItems[#leftItems + 1] = SectionTitle("角色名称")
    leftItems[#leftItems + 1] = UI.Label {
        text = char_.name ~= "" and char_.name or "无名英雄",
        fontSize = 18, fontColor = C.TEXT, marginBottom = 8,
    }

    -- 职业与等级
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("职业与等级")
    for _, cl in ipairs(char_.classLevels) do
        local cd = Classes.get(cl.classId)
        local clName = cd and cd.name or cl.classId
        local subName = ""
        if cl.subclassId then
            local sub = Classes.getSubclass(cl.classId, cl.subclassId)
            subName = sub and (" (" .. sub.name .. ")") or ""
        end
        leftItems[#leftItems + 1] = UI.Label {
            text = string.format("%d级 %s%s", cl.level, clName, subName),
            fontSize = 14, fontColor = C.TEXT, marginBottom = 2,
        }
    end

    -- 物种与背景
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("物种与背景")
    leftItems[#leftItems + 1] = InfoRow("物种:", char_:getSpeciesName())
    leftItems[#leftItems + 1] = InfoRow("背景:", char_:getBackgroundName())

    -- 六维属性
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("六维属性")
    local abilityGrid = {}
    for i = 1, 6, 2 do
        local row = {}
        for j = 0, 1 do
            local idx = i + j
            if idx <= 6 then
                local mod = comp.abilityMods[idx]
                local sign = mod >= 0 and "+" or ""
                row[#row + 1] = UI.Label {
                    text = string.format("%s %d(%s%d)", ABILITY_NAMES[idx], comp.abilities[idx], sign, mod),
                    fontSize = 13, fontColor = C.TEXT, width = 130,
                }
            end
        end
        abilityGrid[#abilityGrid + 1] = UI.Panel {
            flexDirection = "row", marginBottom = 3, children = row,
        }
    end
    for _, g in ipairs(abilityGrid) do leftItems[#leftItems + 1] = g end

    -- 豁免检定
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("豁免检定")
    local saveRows = {}
    for i = 1, 6, 2 do
        local row = {}
        for j = 0, 1 do
            local idx = i + j
            if idx <= 6 then
                local mod = comp.abilityMods[idx]
                local prof = comp.saveProficiencies[idx]
                local total = mod + (prof and comp.profBonus or 0)
                local sign = total >= 0 and "+" or ""
                local prefix = prof and "★" or "  "
                row[#row + 1] = UI.Label {
                    text = string.format("%s%s %s%d", prefix, ABILITY_NAMES[idx], sign, total),
                    fontSize = 13,
                    fontColor = prof and C.GOLD or C.TEXT_DIM,
                    width = 130,
                }
            end
        end
        saveRows[#saveRows + 1] = UI.Panel { flexDirection = "row", marginBottom = 3, children = row }
    end
    for _, r in ipairs(saveRows) do leftItems[#leftItems + 1] = r end

    -- 技能
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("技能")
    for _, skill in ipairs(SKILLS) do
        local prof = comp.skillProficiencies[skill.key]
        local expert = comp.skillExpertise and comp.skillExpertise[skill.key]
        local mod = comp.abilityMods[skill.ability]
        local total = mod
        if expert then
            total = total + comp.profBonus * 2
        elseif prof then
            total = total + comp.profBonus
        end
        local sign = total >= 0 and "+" or ""
        local prefix = expert and "◆" or (prof and "★" or "  ")
        local color = (expert or prof) and C.GOLD or C.TEXT_DIM
        leftItems[#leftItems + 1] = UI.Label {
            text = string.format("%s %s %s%d", prefix, skill.name, sign, total),
            fontSize = 12, fontColor = color, marginBottom = 1,
        }
    end

    -- 战斗数据
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("战斗数据")
    leftItems[#leftItems + 1] = InfoRow("HP:", tostring(comp.hp), C.HP_GREEN)
    leftItems[#leftItems + 1] = InfoRow("AC:", tostring(comp.ac), C.AC_BLUE)
    leftItems[#leftItems + 1] = InfoRow("速度:", string.format("%d尺 (%d格)", comp.speed * 5, comp.speed))
    leftItems[#leftItems + 1] = InfoRow("先攻:", string.format("%+d", comp.abilityMods[2]))
    leftItems[#leftItems + 1] = InfoRow("熟练加值:", string.format("+%d", comp.profBonus))
    if comp.darkvision > 0 then
        leftItems[#leftItems + 1] = InfoRow("黑暗视觉:", string.format("%d尺", comp.darkvision))
    end

    -- 武器/护甲熟练
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("武器/护甲熟练")
    local armorProfNames = {}
    local armorOrder = { "light", "medium", "heavy", "shields" }
    local armorNameMap = { light = "轻甲", medium = "中甲", heavy = "重甲", shields = "盾牌" }
    for _, key in ipairs(armorOrder) do
        if comp.armorProficiencies[key] then
            armorProfNames[#armorProfNames + 1] = armorNameMap[key]
        end
    end
    leftItems[#leftItems + 1] = InfoRow("护甲:", #armorProfNames > 0 and table.concat(armorProfNames, ", ") or "无")

    local weaponProfNames = {}
    local wpOrder = { "simple", "martial" }
    local wpNameMap = { simple = "简易武器", martial = "军用武器" }
    for _, key in ipairs(wpOrder) do
        if comp.weaponProficiencies[key] then
            weaponProfNames[#weaponProfNames + 1] = wpNameMap[key]
        end
    end
    leftItems[#leftItems + 1] = InfoRow("武器:", #weaponProfNames > 0 and table.concat(weaponProfNames, ", ") or "无")

    -- 右栏: 专长、职业特性、物种特质
    local rightItems = {}

    -- 专长
    rightItems[#rightItems + 1] = SectionTitle("专长")
    if #char_.feats > 0 then
        for _, feat in ipairs(char_.feats) do
            local fd = Feats.get(feat.featId)
            local fname = fd and fd.name or feat.featId
            local fsource = feat.source or ""
            rightItems[#rightItems + 1] = UI.Panel {
                width = "100%", paddingVertical = 4, paddingHorizontal = 8,
                backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 4,
                children = {
                    UI.Label { text = fname, fontSize = 13, fontColor = C.TEXT },
                    fd and fd.description and UI.Label {
                        text = fd.description, fontSize = 11, fontColor = C.TEXT_DIM,
                        marginTop = 2,
                    } or nil,
                },
            }
        end
    else
        rightItems[#rightItems + 1] = UI.Label { text = "无专长", fontSize = 12, fontColor = C.TEXT_DIM }
    end

    -- 职业特性
    rightItems[#rightItems + 1] = Divider()
    rightItems[#rightItems + 1] = SectionTitle("职业特性")
    if comp.features and #comp.features > 0 then
        for _, feat in ipairs(comp.features) do
            rightItems[#rightItems + 1] = UI.Panel {
                width = "100%", paddingVertical = 4, paddingHorizontal = 8,
                backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 4,
                children = {
                    UI.Label {
                        text = feat.name or feat.id or "未知特性",
                        fontSize = 13, fontColor = C.TEXT,
                    },
                    feat.description and UI.Label {
                        text = feat.description, fontSize = 11, fontColor = C.TEXT_DIM,
                        marginTop = 2,
                    } or nil,
                },
            }
        end
    else
        rightItems[#rightItems + 1] = UI.Label { text = "无特性", fontSize = 12, fontColor = C.TEXT_DIM }
    end

    -- 物种特质
    rightItems[#rightItems + 1] = Divider()
    rightItems[#rightItems + 1] = SectionTitle("物种特质")
    local speciesData = char_.species and Species.get(char_.species)
    if speciesData and speciesData.traits then
        for _, trait in ipairs(speciesData.traits) do
            rightItems[#rightItems + 1] = UI.Panel {
                width = "100%", paddingVertical = 4, paddingHorizontal = 8,
                backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 4,
                children = {
                    UI.Label { text = trait.name or trait.id, fontSize = 13, fontColor = C.TEXT },
                    trait.description and UI.Label {
                        text = trait.description, fontSize = 11, fontColor = C.TEXT_DIM,
                        marginTop = 2,
                    } or nil,
                },
            }
        end
    else
        rightItems[#rightItems + 1] = UI.Label { text = "无特质", fontSize = 12, fontColor = C.TEXT_DIM }
    end

    -- 战斗风格
    if char_.fightingStyle then
        rightItems[#rightItems + 1] = Divider()
        rightItems[#rightItems + 1] = SectionTitle("战斗风格")
        local startClass = char_:getStartingClass()
        local styleName = char_.fightingStyle
        local styleDesc = nil
        if startClass and startClass.features and startClass.features.fighting_style then
            for _, ch in ipairs(startClass.features.fighting_style.choices or {}) do
                if ch.id == char_.fightingStyle then
                    styleName = ch.name or ch.id
                    styleDesc = ch.description
                    break
                end
            end
        end
        rightItems[#rightItems + 1] = UI.Panel {
            width = "100%", paddingVertical = 4, paddingHorizontal = 8,
            backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 4,
            children = {
                UI.Label { text = styleName, fontSize = 13, fontColor = C.TEXT },
                styleDesc and UI.Label {
                    text = styleDesc, fontSize = 11, fontColor = C.TEXT_DIM,
                    marginTop = 2,
                } or nil,
            },
        }
    end

    return UI.Panel {
        flexDirection = "row", width = "100%", flexGrow = 1, flexBasis = 0,
        children = {
            -- 左栏 55%
            UI.ScrollView {
                width = "55%", flexGrow = 1, flexBasis = 0,
                padding = 16,
                children = leftItems,
            },
            -- 分隔线
            UI.Panel { width = 1, backgroundColor = C.BORDER },
            -- 右栏 45%
            UI.ScrollView {
                width = "45%", flexGrow = 1, flexBasis = 0,
                padding = 16,
                children = rightItems,
            },
        },
    }
end

-- ============================================================================
-- Tab 2: 装备与物品
-- ============================================================================

-- ============================================================================
-- 翻译映射表
-- ============================================================================

local DAMAGE_TYPE_CN = {
    bludgeoning = "钝击", piercing = "穿刺", slashing = "挥砍",
    fire = "火焰", cold = "冰冻", lightning = "闪电",
    thunder = "雷鸣", acid = "强酸", poison = "毒素",
    necrotic = "黯蚀", radiant = "光耀", force = "力场",
    psychic = "心灵",
}

local ITEM_TYPE_CN = {
    weapon = "武器", armor = "护甲", shield = "盾牌",
    tool = "工具", gear = "用品", spellbook = "法术书",
    arcane_focus = "奥术法器", holy_symbol = "圣徽",
}

local CATEGORY_CN = {
    simple_melee = "简易近战", simple_ranged = "简易远程",
    martial_melee = "军用近战", martial_ranged = "军用远程",
    light = "轻甲", medium = "中甲", heavy = "重甲",
}

local MASTERY_CN = {
    cleave = "顺劈", graze = "划伤", nick = "迅切",
    push = "推离", sap = "削弱", slow = "缓速",
    topple = "失衡", vex = "侵扰",
}

local SCHOOL_CN = {
    abjuration = "防护", conjuration = "咒法", divination = "预言",
    enchantment = "附魔", evocation = "塑能", illusion = "幻术",
    necromancy = "死灵", transmutation = "变化",
}

-- 法术浮动 tooltip 状态 (鼠标跟随)
local spellTip_ = { visible = false, text = "", mx = 0, my = 0 }

--- 获取物品简要描述
local function ItemBrief(item)
    if not item then return "" end
    if item.type == "weapon" then
        local wdata = WeaponsData[item.id]
        if wdata then
            return string.format("%dd%d %s",
                wdata.damage.count, wdata.damage.sides,
                DAMAGE_TYPE_CN[wdata.damage.type] or wdata.damage.type or "")
        end
    elseif item.type == "armor" then
        return string.format("AC %d", item.acBase or 0)
    elseif item.type == "shield" then
        return string.format("AC +%d", item.acBonus or 2)
    end
    return ITEM_TYPE_CN[item.type] or item.type or ""
end

--- 构建物品详情 Tooltip 文本
local function BuildItemTooltipText(item)
    if not item then return "" end
    local parts = {}

    if item.type == "weapon" then
        local wdata = WeaponsData[item.id]
        if wdata then
            parts[#parts + 1] = wdata.name
            parts[#parts + 1] = CATEGORY_CN[wdata.category] or wdata.category or ""
            parts[#parts + 1] = string.format("伤害: %dd%d %s",
                wdata.damage.count, wdata.damage.sides,
                DAMAGE_TYPE_CN[wdata.damage.type] or wdata.damage.type or "")
            local props = {}
            if wdata.finesse then props[#props + 1] = "灵巧" end
            if wdata.light then props[#props + 1] = "轻型" end
            if wdata.heavy then props[#props + 1] = "沉重" end
            if wdata.twoHanded then props[#props + 1] = "双手" end
            if wdata.versatile then props[#props + 1] = "百用" end
            if wdata.reach and wdata.reach > 1 then props[#props + 1] = "触及" end
            if wdata.thrown then props[#props + 1] = "投掷" end
            if wdata.loading then props[#props + 1] = "装填" end
            if #props > 0 then parts[#parts + 1] = "属性: " .. table.concat(props, ", ") end
            if wdata.mastery then
                parts[#parts + 1] = "精通: " .. (MASTERY_CN[wdata.mastery] or wdata.mastery)
            end
            if wdata.normalRange then
                parts[#parts + 1] = string.format("射程: %d/%d尺",
                    wdata.normalRange * 5, wdata.maxRange * 5)
            end
            parts[#parts + 1] = string.format("重量: %s磅 · 价格: %sgp",
                tostring(wdata.weight or 0), tostring(wdata.price or 0))
        end
    elseif item.type == "armor" or item.type == "shield" then
        local adata = ArmorsData[item.id]
        if adata then
            parts[#parts + 1] = adata.name
            if adata.type == "armor" then
                parts[#parts + 1] = CATEGORY_CN[adata.category] or adata.category or ""
                parts[#parts + 1] = string.format("AC: %d", adata.acBase)
                if adata.acMaxDex and adata.acMaxDex < 99 then
                    parts[#parts + 1] = string.format("敏捷上限: +%d", adata.acMaxDex)
                end
                if adata.strRequirement then
                    parts[#parts + 1] = string.format("力量需求: %d", adata.strRequirement)
                end
                if adata.stealthDisadvantage then
                    parts[#parts + 1] = "隐匿劣势"
                end
            else
                parts[#parts + 1] = "盾牌"
                parts[#parts + 1] = string.format("AC: +%d", adata.acBonus or 2)
            end
            parts[#parts + 1] = string.format("重量: %s磅 · 价格: %sgp",
                tostring(adata.weight or 0), tostring(adata.price or 0))
        end
    else
        local idata = ItemsData[item.id]
        if idata then
            parts[#parts + 1] = idata.name
            parts[#parts + 1] = ITEM_TYPE_CN[idata.type] or idata.type or ""
            if idata.description then parts[#parts + 1] = idata.description end
            parts[#parts + 1] = string.format("重量: %s磅 · 价格: %sgp",
                tostring(idata.weight or 0), tostring(idata.price or 0))
        end
    end

    return table.concat(parts, "\n")
end

--- 检查右手是否装备了双手武器
local function IsMainHandTwoHanded()
    if not char_ then return false end
    local rh = char_.equipment and char_.equipment.right_hand
    if rh and rh.type == "weapon" and rh.id then
        local wdata = WeaponsData[rh.id]
        return wdata and wdata.twoHanded or false
    end
    return false
end

--- 判断物品是否能放入指定槽位
---@param item table 物品
---@param slotId string 槽位 id
---@return boolean
local function CanItemFitSlot(item, slotId)
    if not item or not item.type then return false end
    local slotDef = EquipSlots.get(slotId)
    if not slotDef then return false end

    -- 特殊处理: torso 的 allowedTypes 是 light_armor/medium_armor/heavy_armor
    -- 但物品 type 统一是 "armor"，需要匹配
    if slotId == "torso" then
        return item.type == "armor"
    end

    -- 手部槽位: 双手武器只能放 right_hand
    if slotId == "left_hand" and item.type == "weapon" and item.id then
        local wd = WeaponsData[item.id]
        if wd and wd.twoHanded then return false end
    end

    -- 通用匹配: item.type 在 allowedTypes 中
    for _, t in ipairs(slotDef.allowedTypes) do
        if item.type == t then return true end
    end
    return false
end

--- 显示槽位装备选择弹框
---@param slotDef table 槽位定义
---@param currentItem table|nil 当前装备的物品
local function ShowSlotEquipModal(slotDef, currentItem)
    if not char_ then return end

    -- 收集背包中可放入此槽位的物品
    local candidates = {} ---@type {idx: number, item: table}[]
    for idx, item in ipairs(char_.inventory) do
        if CanItemFitSlot(item, slotDef.id) then
            candidates[#candidates + 1] = { idx = idx, item = item }
        end
    end

    local modal = UI.Modal {
        title = slotDef.name .. " - 选择装备",
        size = "sm",
    }

    local listChildren = {}

    -- 当前装备 → 卸下选项
    if currentItem then
        listChildren[#listChildren + 1] = UI.Panel {
            flexDirection = "row", alignItems = "center",
            width = "100%", gap = 6,
            paddingVertical = 8, paddingHorizontal = 10,
            backgroundColor = C.SLOT_BG, borderRadius = 4, marginBottom = 4,
            borderWidth = 1, borderColor = C.GOLD,
            children = {
                UI.Label {
                    text = "(当前) " .. (currentItem.name or currentItem.id),
                    fontSize = 13, fontColor = C.GOLD, flexGrow = 1, flexShrink = 1,
                    pointerEvents = "none",
                },
                UI.Button {
                    text = "卸下", variant = "danger",
                    height = 26, fontSize = 11, paddingHorizontal = 8,
                    onClick = function(self)
                        char_:unequipToInventory(slotDef.id)
                        char_:recalculate()
                        SaveManager.SaveCharacter(char_)
                        modal:Close()
                        RefreshContent()
                    end,
                },
            },
        }
    end

    -- 候选列表
    if #candidates == 0 and not currentItem then
        listChildren[#listChildren + 1] = UI.Panel {
            width = "100%", height = 80, justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "背包中没有可装备的物品", fontSize = 13, fontColor = C.TEXT_DIM },
            },
        }
    else
        for _, c in ipairs(candidates) do
            local ci = c.idx  -- 捕获当前索引
            local brief = ItemBrief(c.item)
            local row = UI.Panel {
                flexDirection = "row", alignItems = "center",
                width = "100%", gap = 6,
                paddingVertical = 6, paddingHorizontal = 10,
                backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 4,
                cursor = "pointer",
                onClick = function(self)
                    char_:equipFromInventory(ci, slotDef.id)
                    char_:recalculate()
                    SaveManager.SaveCharacter(char_)
                    modal:Close()
                    RefreshContent()
                end,
                children = {
                    UI.Label {
                        text = c.item.name or c.item.id,
                        fontSize = 13, fontColor = C.TEXT, flexGrow = 1, flexShrink = 1,
                        pointerEvents = "none",
                    },
                    UI.Label {
                        text = brief, fontSize = 11, fontColor = C.TEXT_DIM,
                        pointerEvents = "none",
                    },
                },
            }

            local tipText = BuildItemTooltipText(c.item)
            if tipText ~= "" then
                listChildren[#listChildren + 1] = UI.Tooltip {
                    content = tipText, position = "left", delay = 0.3, maxWidth = 300,
                    width = "100%",
                    children = { row },
                }
            else
                listChildren[#listChildren + 1] = row
            end
        end
    end

    local listPanel = UI.Panel {
        width = "100%",
        children = listChildren,
    }

    local scrollView = UI.ScrollView {
        maxHeight = 300,
        children = { listPanel },
    }

    modal:AddContent(scrollView)
    modal:Open()
end

--- 构建装备槽 widget
---@param slotDef table
---@param item table|nil
---@param twoHandedOccupied boolean|nil 该槽位被双手武器占用
local function EquipSlotWidget(slotDef, item, twoHandedOccupied)
    local name = slotDef.name
    local content
    local bgColor = C.SLOT_EMPTY
    if twoHandedOccupied then
        -- 双手武器占用标识
        bgColor = C.SLOT_BG
        content = UI.Panel {
            width = "100%", alignItems = "center",
            children = {
                UI.Label { text = "双手占用", fontSize = 11, fontColor = C.TEXT_DIM, textAlign = "center" },
            },
        }
    elseif item then
        bgColor = C.SLOT_BG
        content = UI.Panel {
            width = "100%", alignItems = "center",
            children = {
                UI.Label { text = item.name or item.id, fontSize = 12, fontColor = C.TEXT, textAlign = "center" },
                UI.Label { text = ItemBrief(item), fontSize = 10, fontColor = C.TEXT_DIM, textAlign = "center" },
            },
        }
    else
        content = UI.Label {
            text = name .. "\n(空)", fontSize = 11, fontColor = C.TEXT_DIM,
            textAlign = "center",
        }
    end

    local panel = UI.Panel {
        width = 90, height = 70,
        backgroundColor = bgColor,
        borderRadius = 6, borderWidth = 1, borderColor = C.BORDER,
        justifyContent = "center", alignItems = "center",
        padding = 4,
        cursor = twoHandedOccupied and "default" or "pointer",
        onClick = function(self)
            if twoHandedOccupied then return end  -- 双手占用槽位不可操作
            ShowSlotEquipModal(slotDef, item)
        end,
        children = { content },
    }

    if item and not twoHandedOccupied then
        local tipText = BuildItemTooltipText(item)
        if tipText ~= "" then
            return UI.Tooltip {
                content = tipText, position = "top", delay = 0.3, maxWidth = 300,
                children = { panel },
            }
        end
    end
    return panel
end

-- 前向声明
local BuildTabBar

--- 刷新内容区（同时重建 tab bar 高亮状态）
function RefreshContent()
    -- 重建 tab bar 高亮
    if tabBarContainer_ then
        tabBarContainer_:RemoveAllChildren()
        tabBarContainer_:AddChild(BuildTabBar())
    end
    -- 重建内容
    if not contentContainer_ then return end
    contentContainer_:RemoveAllChildren()
    if activeTab_ == 1 then
        contentContainer_:AddChild(BuildBasicInfoTab())
    elseif activeTab_ == 2 then
        contentContainer_:AddChild(BuildEquipmentTab())
    elseif activeTab_ == 3 then
        contentContainer_:AddChild(BuildSpellTab())
    end
end

function BuildEquipmentTab()
    if not char_ or not char_.computed then return UI.Panel {} end
    local comp = char_.computed
    local eq = char_.equipment or {}

    -- ========== 左侧: 装备栏 ==========
    local leftItems = {}

    -- 武器组切换
    local weaponSetBtns = {}
    for setIdx = 1, 2 do
        local isActive = (char_.activeWeaponSet == setIdx)
        local ws = char_.weaponSets[setIdx]
        local label = "武器组" .. (setIdx == 1 and "A" or "B")
        if ws and ws.mainHand then
            label = label .. ": " .. (ws.mainHand.name or ws.mainHand.id or "?")
        end
        weaponSetBtns[#weaponSetBtns + 1] = UI.Button {
            text = label,
            variant = isActive and "primary" or "secondary",
            height = 30, fontSize = 12, paddingHorizontal = 10,
            backgroundColor = isActive and C.TAB_ACTIVE or C.TAB_INACTIVE,
            onClick = function(self)
                if not isActive then
                    char_:switchWeaponSet()
                    char_:recalculate()
                    SaveManager.SaveCharacter(char_)
                    RefreshContent()
                end
            end,
        }
    end
    leftItems[#leftItems + 1] = UI.Panel {
        flexDirection = "row", gap = 8, marginBottom = 12,
        children = weaponSetBtns,
    }

    -- 装备网格 (简化版本: 上中下排列)
    -- 头部
    leftItems[#leftItems + 1] = UI.Panel {
        width = "100%", alignItems = "center", marginBottom = 8,
        children = { EquipSlotWidget(EquipSlots.get("head"), eq.head) },
    }
    -- 右手(主手) / 躯干 / 左手(副手) — 纸娃娃面朝玩家视角
    local isTwoHanded = IsMainHandTwoHanded()
    leftItems[#leftItems + 1] = UI.Panel {
        flexDirection = "row", justifyContent = "center", gap = 8, marginBottom = 8,
        children = {
            EquipSlotWidget(EquipSlots.get("right_hand"), eq.right_hand),
            EquipSlotWidget(EquipSlots.get("torso"), eq.torso),
            EquipSlotWidget(EquipSlots.get("left_hand"), isTwoHanded and nil or eq.left_hand, isTwoHanded),
        },
    }
    -- 手套 / 靴子
    leftItems[#leftItems + 1] = UI.Panel {
        flexDirection = "row", justifyContent = "center", gap = 8, marginBottom = 8,
        children = {
            EquipSlotWidget(EquipSlots.get("gloves"), eq.gloves),
            EquipSlotWidget(EquipSlots.get("boots"), eq.boots),
        },
    }
    -- 戒指1 / 戒指2
    leftItems[#leftItems + 1] = UI.Panel {
        flexDirection = "row", justifyContent = "center", gap = 8, marginBottom = 8,
        children = {
            EquipSlotWidget(EquipSlots.get("ring1"), eq.ring1),
            EquipSlotWidget(EquipSlots.get("ring2"), eq.ring2),
        },
    }
    -- 项链
    leftItems[#leftItems + 1] = UI.Panel {
        width = "100%", alignItems = "center", marginBottom = 8,
        children = { EquipSlotWidget(EquipSlots.get("necklace"), eq.necklace) },
    }

    -- 派生数据摘要
    leftItems[#leftItems + 1] = Divider()
    leftItems[#leftItems + 1] = SectionTitle("战斗数据摘要")
    leftItems[#leftItems + 1] = InfoRow("AC:", tostring(comp.ac), C.AC_BLUE)
    if comp.equippedWeapons and #comp.equippedWeapons > 0 then
        local pw = comp.equippedWeapons[1]
        leftItems[#leftItems + 1] = InfoRow("攻击:", string.format("%+d", pw.attackBonus))
        leftItems[#leftItems + 1] = InfoRow("伤害:", string.format("%dd%d%+d %s",
            pw.damage.count, pw.damage.sides, pw.damage.bonus,
            DAMAGE_TYPE_CN[pw.damage.type] or pw.damage.type or ""))
    end
    leftItems[#leftItems + 1] = InfoRow("速度:", string.format("%d尺", comp.speed * 5))

    -- ========== 右侧: 物品栏 ==========
    local rightItems = {}

    -- 工具栏: 添加物品 + 金币
    rightItems[#rightItems + 1] = UI.Panel {
        flexDirection = "row", justifyContent = "space-between", alignItems = "center",
        marginBottom = 12,
        children = {
            UI.Button {
                text = "+ 添加物品", variant = "secondary",
                height = 30, fontSize = 12, paddingHorizontal = 12,
                onClick = function(self) ShowAddItemModal() end,
            },
            UI.Label {
                text = string.format("金币: %d", char_.gold or 0),
                fontSize = 13, fontColor = C.GOLD,
            },
        },
    }

    -- 物品列表
    if #char_.inventory == 0 then
        rightItems[#rightItems + 1] = UI.Panel {
            width = "100%", height = 100, justifyContent = "center", alignItems = "center",
            children = { UI.Label { text = "背包为空", fontSize = 14, fontColor = C.TEXT_DIM } },
        }
    else
        for idx, item in ipairs(char_.inventory) do
            local qtyStr = (item.stackable and item.quantity and item.quantity > 1) and (" x" .. item.quantity) or ""
            local typeLabel = ITEM_TYPE_CN[item.type] or item.type or ""

            -- 判断是否可装备
            local canEquip = (item.type == "weapon" or item.type == "armor"
                or item.type == "shield" or item.type == "arcane_focus" or item.type == "holy_symbol")

            local rowChildren = {
                UI.Label {
                    text = (item.name or item.id) .. qtyStr,
                    fontSize = 13, fontColor = C.TEXT, flexGrow = 1, flexShrink = 1,
                    pointerEvents = "none",
                },
                UI.Label {
                    text = typeLabel, fontSize = 11, fontColor = C.TEXT_DIM, marginRight = 8,
                    pointerEvents = "none",
                },
            }
            if canEquip then
                rowChildren[#rowChildren + 1] = UI.Button {
                    text = "装备", variant = "secondary",
                    height = 26, fontSize = 11, paddingHorizontal = 8,
                    onClick = function(self)
                        -- 自动选择目标槽位（双持感知）
                        local slotId = nil
                        if item.type == "armor" then
                            slotId = "torso"
                        elseif item.type == "shield" or item.type == "arcane_focus" or item.type == "holy_symbol" then
                            slotId = "left_hand"
                        elseif item.type == "weapon" then
                            -- 判断是否双手武器
                            local itemTwoHanded = false
                            if item.id then
                                local wd = WeaponsData[item.id]
                                itemTwoHanded = wd and wd.twoHanded or false
                            end
                            if itemTwoHanded then
                                slotId = "right_hand"
                            else
                                -- 单手武器: 优先放空手
                                local rh = char_.equipment and char_.equipment.right_hand
                                local lh = char_.equipment and char_.equipment.left_hand
                                if not rh then
                                    slotId = "right_hand"
                                elseif not lh and not IsMainHandTwoHanded() then
                                    slotId = "left_hand"
                                else
                                    slotId = "right_hand" -- 都有 → 替换主手
                                end
                            end
                        end
                        if slotId then
                            char_:equipFromInventory(idx, slotId)
                            char_:recalculate()
                            SaveManager.SaveCharacter(char_)
                            RefreshContent()
                        end
                    end,
                }
            end
            rowChildren[#rowChildren + 1] = UI.Button {
                text = "丢弃", variant = "danger",
                height = 26, fontSize = 11, paddingHorizontal = 8,
                onClick = function(self)
                    char_:removeFromInventory(idx)
                    SaveManager.SaveCharacter(char_)
                    RefreshContent()
                end,
            }

            local rowPanel = UI.Panel {
                flexDirection = "row", alignItems = "center",
                width = "100%", gap = 6,
                paddingVertical = 6, paddingHorizontal = 10,
                backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 4,
                cursor = "pointer",
                children = rowChildren,
            }

            -- 悬停详情 Tooltip
            local tipText = BuildItemTooltipText(item)
            if tipText ~= "" then
                rightItems[#rightItems + 1] = UI.Tooltip {
                    content = tipText, position = "left", delay = 0.3, maxWidth = 300,
                    width = "100%",
                    children = { rowPanel },
                }
            else
                rightItems[#rightItems + 1] = rowPanel
            end
        end
    end

    return UI.Panel {
        flexDirection = "row", width = "100%", flexGrow = 1, flexBasis = 0,
        children = {
            -- 左栏 45%
            UI.ScrollView {
                width = "45%", flexGrow = 1, flexBasis = 0,
                padding = 16,
                children = leftItems,
            },
            -- 分隔线
            UI.Panel { width = 1, backgroundColor = C.BORDER },
            -- 右栏 55%
            UI.ScrollView {
                width = "55%", flexGrow = 1, flexBasis = 0,
                padding = 16,
                children = rightItems,
            },
        },
    }
end

-- ============================================================================
-- 添加物品弹窗
-- ============================================================================

function ShowAddItemModal()
    if not char_ then return end

    local scrollView_  -- 前向声明，供折叠回调引用

    -- 分类定义 (有序)
    local WEAPON_CATEGORIES = {
        { key = "simple_melee",  label = "简易近战武器" },
        { key = "simple_ranged", label = "简易远程武器" },
        { key = "martial_melee", label = "军用近战武器" },
        { key = "martial_ranged",label = "军用远程武器" },
    }
    local ARMOR_CATEGORIES = {
        { key = "light",  label = "轻型护甲" },
        { key = "medium", label = "中型护甲" },
        { key = "heavy",  label = "重型护甲和盾牌" },
    }

    -- 按分类收集武器
    local weaponsByCategory = WeaponsData.getByCategory and WeaponsData.getByCategory() or {}

    -- 按分类收集护甲
    local armorsByCategory = ArmorsData.getByCategory and ArmorsData.getByCategory() or {}
    -- 盾牌归入重甲分类
    local shieldList = {}
    for id, data in pairs(ArmorsData) do
        if type(data) == "table" and data.type == "shield" then
            shieldList[#shieldList + 1] = { id = id, data = data }
        end
    end

    -- 创建 Modal 实例
    local modal = UI.Modal {
        title = "添加物品",
        size = "md",
    }

    local listPanel = UI.Panel { width = "100%" }

    --- 构建一个物品行
    local function MakeItemRow(id, name, typeStr, price, itemData)
        local priceStr = ""
        if price then
            if price >= 1 then
                priceStr = price .. "gp"
            elseif price >= 0.1 then
                priceStr = math.floor(price * 10) .. "sp"
            else
                priceStr = math.floor(price * 100) .. "cp"
            end
        end
        return UI.Panel {
            flexDirection = "row", alignItems = "center",
            width = "100%", gap = 6,
            paddingVertical = 5, paddingHorizontal = 14,
            backgroundColor = C.BG_MID, borderRadius = 3, marginBottom = 2,
            cursor = "pointer",
            onClick = function(self)
                local item = {
                    id = id, name = name, type = itemData.type or "weapon",
                    weight = itemData.weight, price = itemData.price,
                }
                char_:addToInventory(item)
                SaveManager.SaveCharacter(char_)
                RefreshContent()
                modal:Close()
            end,
            children = {
                UI.Label { text = name, fontSize = 12, fontColor = C.TEXT, flexGrow = 1 },
                UI.Label { text = typeStr, fontSize = 10, fontColor = C.TEXT_DIM },
                UI.Label { text = priceStr, fontSize = 10, fontColor = C.GOLD, width = 45, textAlign = "right" },
            },
        }
    end

    --- 构建一个可折叠的分类组
    local function MakeCategoryGroup(label, items, makeBrief)
        -- items: { {id, data}, ... }
        local contentPanel = UI.Panel { width = "100%" }
        for _, entry in ipairs(items) do
            local brief = makeBrief and makeBrief(entry) or ""
            contentPanel:AddChild(MakeItemRow(entry.id, entry.data.name, brief, entry.data.price, entry.data))
        end

        local arrow = UI.Label { text = "> ", fontSize = 12, fontColor = C.GOLD, width = 16 }
        local expanded = false

        -- 外部容器：header + contentPanel（初始不含 contentPanel）
        local group = UI.Panel { width = "100%", marginBottom = 4 }

        local header = UI.Panel {
            flexDirection = "row", alignItems = "center",
            width = "100%", gap = 4,
            paddingVertical = 7, paddingHorizontal = 8,
            backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 2,
            cursor = "pointer",
            onClick = function(self)
                expanded = not expanded
                arrow:SetText(expanded and "v " or "> ")
                if expanded then
                    group:AddChild(contentPanel)
                else
                    group:RemoveChild(contentPanel)
                    -- 夹紧滚动位置: 折叠后内容变短，防止滚动超出新边界
                    if scrollView_ then
                        local sx, sy = scrollView_:GetScroll()
                        scrollView_:SetScroll(sx, sy)
                    end
                end
            end,
            children = {
                arrow,
                UI.Label { text = label, fontSize = 13, fontColor = C.GOLD, flexGrow = 1 },
                UI.Label { text = #items .. " 件", fontSize = 10, fontColor = C.TEXT_DIM },
            },
        }

        group:AddChild(header)
        return group
    end

    -- 武器伤害简述
    local function WeaponBrief(entry)
        local d = entry.data
        if d.damage then
            if d.damage.count > 0 then
                return string.format("%dd%d %s", d.damage.count, d.damage.sides,
                    DAMAGE_TYPE_CN[d.damage.type] or d.damage.type or "")
            else
                return string.format("%d %s", d.damage.bonus,
                    DAMAGE_TYPE_CN[d.damage.type] or d.damage.type or "")
            end
        end
        return ""
    end

    -- 护甲AC简述
    local function ArmorBrief(entry)
        local d = entry.data
        if d.type == "shield" then
            return string.format("AC +%d", d.acBonus or 2)
        end
        if d.acMaxDex and d.acMaxDex > 0 and d.acMaxDex < 99 then
            return string.format("AC %d +敏(max%d)", d.acBase or 0, d.acMaxDex)
        elseif d.acMaxDex == 0 then
            return string.format("AC %d", d.acBase or 0)
        else
            return string.format("AC %d +敏", d.acBase or 0)
        end
    end

    -- 武器分类
    for _, cat in ipairs(WEAPON_CATEGORIES) do
        local items = weaponsByCategory[cat.key] or {}
        if #items > 0 then
            -- 确保 type 字段
            for _, entry in ipairs(items) do
                entry.data.type = "weapon"
            end
            listPanel:AddChild(MakeCategoryGroup(cat.label, items, WeaponBrief))
        end
    end

    -- 护甲分类
    for _, cat in ipairs(ARMOR_CATEGORIES) do
        local items = armorsByCategory[cat.key] or {}
        -- 重甲分类追加盾牌
        if cat.key == "heavy" then
            for _, s in ipairs(shieldList) do
                items[#items + 1] = s
            end
        end
        if #items > 0 then
            listPanel:AddChild(MakeCategoryGroup(cat.label, items, ArmorBrief))
        end
    end

    scrollView_ = UI.ScrollView {
        maxHeight = 380,
        children = { listPanel },
    }
    modal:AddContent(scrollView_)

    modal:Open()
end

-- ============================================================================
-- Tab 3: 法术
-- ============================================================================

--- 构建法术 tooltip 纯中文文本
local function BuildSpellTipText(info)
    if not info then return "" end
    local parts = {}
    -- 元信息行: "戏法 · 塑能" 或 "1环 · 塑能 · 专注"
    local meta = {}
    if info.level and info.level > 0 then
        meta[#meta + 1] = info.level .. "环"
    else
        meta[#meta + 1] = "戏法"
    end
    if info.school then
        meta[#meta + 1] = SCHOOL_CN[info.school] or info.school
    end
    if info.concentration then meta[#meta + 1] = "专注" end
    if info.ritual then meta[#meta + 1] = "仪式" end
    if #meta > 0 then parts[#parts + 1] = table.concat(meta, " · ") end
    -- 描述
    if info.description and info.description ~= "" then
        parts[#parts + 1] = info.description
    end
    return table.concat(parts, "\n")
end

--- 渲染鼠标跟随的法术 tooltip (通过 QueueOverlay 调用)
local function RenderSpellTooltip(nvg)
    if not spellTip_.visible or spellTip_.text == "" then return end

    local text = spellTip_.text
    local mx, my = spellTip_.mx, spellTip_.my
    local padding = 10
    local fontSize = 12
    local lineHeight = fontSize * 1.5
    local maxTextWidth = 280

    local fontFamily = "sans"
    nvgFontFace(nvg, fontFamily)
    nvgFontSize(nvg, fontSize)

    -- 将文本按换行拆分并测量每行宽度
    local lines = {}
    local measuredMaxW = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
        lines[#lines + 1] = line
        local w = nvgTextBounds(nvg, 0, 0, line) or (#line * fontSize * 0.5)
        if w > measuredMaxW then measuredMaxW = w end
    end
    if #lines == 0 then
        lines[1] = text
        measuredMaxW = nvgTextBounds(nvg, 0, 0, text) or (#text * fontSize * 0.5)
    end

    -- 动态宽度: 刚好包裹内容 + padding
    local tooltipW = math.min(measuredMaxW, maxTextWidth) + padding * 2
    local tooltipH = #lines * lineHeight + padding * 2

    -- 定位: 底部左角对齐鼠标位置 (tooltip 在鼠标上方偏右)
    local tx = mx
    local ty = my - tooltipH

    -- 边界钳制
    local screenW = UI.GetWidth() or 800
    local screenH = UI.GetHeight() or 600
    if tx + tooltipW > screenW - 4 then tx = screenW - tooltipW - 4 end
    if tx < 4 then tx = 4 end
    if ty < 4 then ty = 4 end
    if ty + tooltipH > screenH - 4 then ty = screenH - tooltipH - 4 end

    -- 背景阴影
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, tx - 1, ty + 2, tooltipW + 2, tooltipH + 2, 7)
    nvgFillColor(nvg, nvgRGBA(0, 0, 0, 60))
    nvgFill(nvg)

    -- 背景
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, tx, ty, tooltipW, tooltipH, 6)
    nvgFillColor(nvg, nvgRGBA(30, 25, 38, 245))
    nvgFill(nvg)
    -- 边框
    nvgStrokeColor(nvg, nvgRGBA(80, 70, 100, 180))
    nvgStrokeWidth(nvg, 1)
    nvgStroke(nvg)

    -- 文本
    nvgFillColor(nvg, nvgRGBA(230, 225, 215, 255))
    nvgTextAlign(nvg, NVG_ALIGN_LEFT + NVG_ALIGN_TOP)
    nvgTextLineHeight(nvg, 1.5)
    -- 使用 nvgTextBox 自动换行
    nvgFontFace(nvg, fontFamily)
    nvgFontSize(nvg, fontSize)
    nvgTextBox(nvg, tx + padding, ty + padding, tooltipW - padding * 2, text)
end

--- 创建带鼠标跟随 tooltip 的法术面板
local function SpellPanel(name, tipText, fontColor)
    local panel = UI.Panel {
        width = "100%", paddingVertical = 4, paddingHorizontal = 10,
        backgroundColor = C.BG_LIGHT, borderRadius = 4, marginBottom = 3,
        cursor = "pointer",
        onPointerEnter = function(ev)
            if tipText and tipText ~= "" then
                spellTip_.visible = true
                spellTip_.text = tipText
                spellTip_.mx = ev.x or 0
                spellTip_.my = ev.y or 0
            end
        end,
        onPointerMove = function(ev)
            if spellTip_.visible then
                spellTip_.mx = ev.x or 0
                spellTip_.my = ev.y or 0
            end
        end,
        onPointerLeave = function()
            spellTip_.visible = false
        end,
        children = {
            UI.Label { text = name, fontSize = 13, fontColor = fontColor or C.TEXT },
        },
    }
    return panel
end

function BuildSpellTab()
    if not char_ or not char_.computed then return UI.Panel {} end
    local comp = char_.computed

    -- 检查是否有法术能力
    local hasCasting = false
    for _, _ in pairs(comp.spellcasting) do
        hasCasting = true
        break
    end

    if not hasCasting then
        return UI.Panel {
            width = "100%", height = 200,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "该角色不是法系角色", fontSize = 16, fontColor = C.TEXT_DIM },
            },
        }
    end

    local spellItems = {}

    -- 法术位信息
    if comp.spellSlots and #comp.spellSlots > 0 then
        spellItems[#spellItems + 1] = SectionTitle("法术位")
        local slotRow = {}
        for level, count in ipairs(comp.spellSlots) do
            if count > 0 then
                slotRow[#slotRow + 1] = UI.Panel {
                    paddingHorizontal = 10, paddingVertical = 4,
                    backgroundColor = C.BG_LIGHT, borderRadius = 4,
                    children = {
                        UI.Label {
                            text = string.format("%d环: %d", level, count),
                            fontSize = 12, fontColor = C.ACCENT,
                        },
                    },
                }
            end
        end
        spellItems[#spellItems + 1] = UI.Panel {
            flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 12,
            children = slotRow,
        }
    end

    -- 戏法
    if comp.cantrips and #comp.cantrips > 0 then
        spellItems[#spellItems + 1] = SectionTitle("戏法")
        for _, spell in ipairs(comp.cantrips) do
            local spellId = type(spell) == "table" and (spell.id or spell.name) or tostring(spell)
            local info = SpellsBuilder.findSpell(spellId)
            local name = info and info.name or spellId
            local tipText = BuildSpellTipText(info)
            spellItems[#spellItems + 1] = SpellPanel(name, tipText)
        end
    end

    -- 准备法术
    if comp.preparedSpells and #comp.preparedSpells > 0 then
        spellItems[#spellItems + 1] = Divider()
        spellItems[#spellItems + 1] = SectionTitle("已准备法术")
        for _, spell in ipairs(comp.preparedSpells) do
            local spellId = type(spell) == "table" and (spell.id or spell.name) or tostring(spell)
            local info = SpellsBuilder.findSpell(spellId)
            local name = info and info.name or spellId
            local isAlways = comp.alwaysPreparedSpells and comp.alwaysPreparedSpells[spellId]
            local prefix = isAlways and "🔒 " or ""
            local tipText = BuildSpellTipText(info)
            spellItems[#spellItems + 1] = SpellPanel(
                prefix .. name, tipText,
                isAlways and C.TEXT_DIM or C.TEXT
            )
        end
    end

    -- 施法信息
    spellItems[#spellItems + 1] = Divider()
    spellItems[#spellItems + 1] = SectionTitle("施法信息")
    for classId, castInfo in pairs(comp.spellcasting) do
        local cd = Classes.get(classId)
        local cname = cd and cd.name or classId
        spellItems[#spellItems + 1] = InfoRow(cname .. ":", "")
        spellItems[#spellItems + 1] = InfoRow("  施法属性:", castInfo.ability or "?")
        spellItems[#spellItems + 1] = InfoRow("  法术DC:", tostring(castInfo.spellSaveDC or 0))
        spellItems[#spellItems + 1] = InfoRow("  法术攻击:", string.format("%+d", castInfo.spellAttackMod or 0))
    end

    -- 底部提示
    spellItems[#spellItems + 1] = Divider()
    spellItems[#spellItems + 1] = UI.Panel {
        width = "100%", alignItems = "center", marginTop = 8,
        children = {
            UI.Button {
                text = "调整法术", variant = "primary",
                height = 36, fontSize = 14, paddingHorizontal = 24,
                backgroundColor = {80, 60, 140, 255},
                onClick = function(self)
                    SM.switchTo("SpellManage", {
                        charId = charId_,
                        returnTo = "CharInfo",
                        returnParams = { charId = charId_, tab = 3 },
                    })
                end,
            },
        },
    }

    return UI.ScrollView {
        width = "100%", flexGrow = 1,
        padding = 20, paddingLeft = 40, paddingRight = 40,
        children = spellItems,
    }
end

-- ============================================================================
-- Tab 导航
-- ============================================================================

BuildTabBar = function()
    local tabs = { "基础信息", "装备与物品" }
    -- 仅法系角色显示法术 Tab
    if char_ and char_.computed then
        local hasCasting = false
        for _, _ in pairs(char_.computed.spellcasting) do
            hasCasting = true
            break
        end
        if hasCasting then
            tabs[3] = "法术"
        end
    end

    local tabBtns = {}
    for i, label in ipairs(tabs) do
        local isActive = (activeTab_ == i)
        tabBtns[#tabBtns + 1] = UI.Panel {
            paddingHorizontal = 20, paddingVertical = 10,
            backgroundColor = isActive and C.TAB_ACTIVE or C.TAB_INACTIVE,
            borderBottomWidth = isActive and 2 or 0,
            borderColor = C.GOLD,
            cursor = "pointer",
            onClick = function(self)
                activeTab_ = i
                RefreshContent()
            end,
            children = {
                UI.Label {
                    text = label,
                    fontSize = 14,
                    fontColor = isActive and C.GOLD or C.TEXT_DIM,
                },
            },
        }
    end

    return UI.Panel {
        flexDirection = "row", width = "100%",
        backgroundColor = C.BG_MID,
        borderBottomWidth = 1, borderColor = C.BORDER,
        children = tabBtns,
    }
end

-- ============================================================================
-- 生命周期
-- ============================================================================

function CharInfoScreen.Init(params)
    SM.restoreBackgroundViewport()

    charId_ = params and params.charId
    activeTab_ = params and params.tab or 1
    if not charId_ then
        print("[CharInfoScreen] 错误: 缺少 charId 参数")
        SM.switchTo("CharLibrary")
        return
    end

    char_ = SaveManager.LoadCharacter(charId_)
    if not char_ then
        print("[CharInfoScreen] 错误: 无法加载角色 " .. tostring(charId_))
        SM.switchTo("CharLibrary")
        return
    end

    char_:recalculate()
    local summary = char_:getSummary()

    contentContainer_ = UI.Panel {
        width = "100%", flexGrow = 1, flexBasis = 0,
    }

    tabBarContainer_ = UI.Panel {
        width = "100%",
        children = { BuildTabBar() },
    }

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
                        onClick = function(self) SM.switchTo("CharLibrary") end,
                    },
                    UI.Label {
                        text = string.format("%s · %d级 · %s",
                            summary.name, summary.level, summary.class),
                        fontSize = 18, fontColor = C.GOLD, marginLeft = 16,
                    },
                },
            },
            -- Tab 切换栏（包裹在容器中以便刷新高亮）
            tabBarContainer_,
            -- 内容区
            contentContainer_,
        },
    }

    -- 初始内容
    RefreshContent()

    UI.SetRoot(root_)

    -- 订阅 Update 事件，每帧注册法术 tooltip overlay
    SubscribeToEvent("Update", "HandleCharInfoUpdate")
end

function HandleCharInfoUpdate(eventType, eventData)
    if spellTip_.visible then
        UI.QueueOverlay(RenderSpellTooltip)
    end
end

function CharInfoScreen.Shutdown()
    UnsubscribeFromEvent("Update")
    spellTip_.visible = false
    root_ = nil
    contentContainer_ = nil
    char_ = nil
    charId_ = nil
    activeTab_ = 1
    UI.SetRoot(nil)
end

return CharInfoScreen
