--- DnD 5.5e (PHB 2024) Species Data
--- Species: Dwarf, Elf, Halfling, Human
--- Note: Species do NOT grant ability score bonuses (those come from Backgrounds)
--- @module charbuilder.data.species

local species = {}

-- Shared ability name constants
species.ABILITY_NAMES = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }
species.ABILITY_NAMES_CN = { "力量", "敏捷", "体质", "智力", "感知", "魅力" }
species.ABILITY_SHORT_CN = { "力", "敏", "体", "智", "感", "魅" }

--------------------------------------------------------------------------------
-- Dwarf / 矮人
--------------------------------------------------------------------------------
species["dwarf"] = {
    id = "dwarf",
    name = "矮人",
    nameEN = "Dwarf",
    size = "medium",
    speed = 6, -- 30ft = 6 格 (1 格 = 5ft)
    darkvision = 120,
    languages = { "Common", "Dwarvish" },
    traits = {
        {
            id = "darkvision",
            name = "黑暗视觉",
            description = "你在黑暗与微光环境中拥有超凡的视力。在微光环境下，你可以将 120 尺内视为明亮光照；在黑暗环境下，你可以将 120 尺内视为微光环境。",
            -- 机械效果由物种顶层 darkvision=120 字段驱动，此处无需额外 effects
        },
        {
            id = "dwarven_resilience",
            name = "矮人体魄",
            description = "避免或终止中毒(Poisoned)状态的豁免检定具有优势，对毒素(Poison)伤害具有抗性。",
            effects = {
                { type = "resistance",          damageType = "poison" },
                { type = "condition_advantage",  condition = "poisoned" },
            },
        },
        {
            id = "dwarven_toughness",
            name = "矮人刚毅",
            description = "生命值上限+1，此后每次升级时再+1（含已有等级，获得此特质时立即补算所有等级）。",
            hpPerLevel = 1,
        },
        {
            id = "stonecunning",
            name = "石中精妙",
            description = "以附赠动作获得持续 10 分钟的 60 尺震颤感知(Tremorsense)；必须站在或接触石质表面才能使用；可用次数等于熟练加值，长休后全部恢复。",
            effects = {
                { type = "resource", resourceId = "stonecunning", usesMax = "proficiency_bonus", rechargeOn = "long_rest" },
            },
        },
    },
    lineages = {}, -- PHB5R 中丘陵/山地矮人仅为风味叙述，无机制差异
    description = "矮人是坚韧而固执的种族，居住在山脉深处的宏伟堡垒中。他们以精湛的锻造技艺和对矿石的敏锐直觉闻名于世。矮人重视荣誉、传统和氏族纽带，他们的寿命可达三百五十年。",
}

--------------------------------------------------------------------------------
-- Elf / 精灵
--------------------------------------------------------------------------------
species["elf"] = {
    id = "elf",
    name = "精灵",
    nameEN = "Elf",
    size = "medium",
    speed = 6, -- 30ft
    darkvision = 60,
    languages = { "Common", "Elvish" },
    traits = {
        {
            id = "darkvision",
            name = "黑暗视觉",
            description = "你在黑暗与微光环境中拥有超凡的视力。在微光环境下，你可以将 60 尺内视为明亮光照；在黑暗环境下，你可以将 60 尺内视为微光环境。",
        },
        {
            id = "elven_lineage",
            name = "精灵传承",
            description = "选择卓尔/高等精灵/木精灵血统，获得对应的1级增益；3级和5级时习得表中法术（始终准备，每法术可免费施展1次/长休，也可消耗对应环阶法术位施展）；施法属性为智力/感知/魅力三选一，在选择血统时确定。",
        },
        {
            id = "fey_ancestry",
            name = "精类血统",
            description = "避免或终止魅惑(Charmed)状态的豁免检定具有优势。",
            effects = {
                { type = "condition_advantage", condition = "charmed" },
            },
        },
        {
            id = "keen_senses",
            name = "敏锐感官",
            description = "获得洞悉、察觉或求生中1项技能的熟练项（三选一）。",
            skillChoice = { count = 1, options = { "insight", "perception", "survival" } },
            -- 机械效果由 skillChoice 驱动，BCC.setSpecies() 已处理
        },
        {
            id = "trance",
            name = "出神",
            description = "不需要睡眠，魔法效应无法令其陷入睡眠；以4小时出神冥想完成长休；冥想期间保持意识清醒。",
            effects = {
                { type = "condition_immunity", condition = "magical_sleep" },
                { type = "passive",            tag = "trance_long_rest_4h" },
            },
        },
    },
    --- 精灵血统施法属性：在选择血统时由玩家从 INT/WIS/CHA 三选一
    lineageSpellAbilityOptions = { "INT", "WIS", "CHA" },
    lineages = {
        {
            id = "drow",
            name = "卓尔",
            nameEN = "Drow",
            traits = {
                {
                    id = "superior_darkvision",
                    name = "超级黑暗视觉",
                    description = "黑暗视觉增至120尺。",
                    darkvisionOverride = 120,
                },
            },
            --- 等级法术进度表：每个等级获得的法术
            levelSpells = {
                { level = 1, spellId = "dancing_lights", name = "舞光术", type = "cantrip" },
                { level = 3, spellId = "faerie_fire",    name = "妖火",   type = "spell_1st" },
                { level = 5, spellId = "darkness",       name = "黑暗术", type = "spell_2nd" },
            },
        },
        {
            id = "high_elf",
            name = "高等精灵",
            nameEN = "High Elf",
            traits = {},
            levelSpells = {
                { level = 1, spellId = "prestidigitation", name = "魔法伎俩", type = "cantrip",
                    swappable = true, swapSource = "wizard" }, -- 每次长休可替换为法师列表中另一个戏法
                { level = 3, spellId = "detect_magic",     name = "侦测魔法", type = "spell_1st" },
                { level = 5, spellId = "misty_step",       name = "迷踪步",   type = "spell_2nd" },
            },
        },
        {
            id = "wood_elf",
            name = "木精灵",
            nameEN = "Wood Elf",
            traits = {
                {
                    id = "fleet_of_foot",
                    name = "矫健步伐",
                    description = "基础行走速度增至35尺。",
                    speedOverride = 7, -- 35ft = 7格
                },
            },
            levelSpells = {
                { level = 1, spellId = "druidcraft",          name = "德鲁伊伎俩", type = "cantrip" },
                { level = 3, spellId = "longstrider",         name = "大步奔行",   type = "spell_1st" },
                { level = 5, spellId = "pass_without_trace",  name = "行动无踪",   type = "spell_2nd" },
            },
        },
    },
    description = "精灵是一个拥有超凡优雅与悠久寿命的魔法种族。他们居住在古老的森林与闪烁的塔楼之中，与自然和魔法有着深厚的联系。精灵的寿命可超过七百年，这赋予了他们对世界独特而长远的视角。",
}

--------------------------------------------------------------------------------
-- Halfling / 半身人
--------------------------------------------------------------------------------
species["halfling"] = {
    id = "halfling",
    name = "半身人",
    nameEN = "Halfling",
    size = "small",
    speed = 6, -- 30ft
    darkvision = 0,
    languages = { "Common", "Halfling" },
    traits = {
        {
            id = "brave",
            name = "勇气",
            description = "你在对抗恐惧效果的豁免检定中具有优势。",
            effects = {
                { type = "condition_advantage", condition = "frightened" },
            },
        },
        {
            id = "halfling_nimbleness",
            name = "半身人灵巧",
            description = "你可以穿过任何体型比你大的生物所占据的空间。",
            effects = {
                { type = "passive", tag = "move_through_larger" },
            },
        },
        {
            id = "lucky",
            name = "吉运",
            description = "当你在攻击检定、属性检定或豁免检定中骰出 1 时，你可以重新掷骰，但必须使用新的结果。",
            effects = {
                { type = "passive", tag = "reroll_natural_1" },
            },
        },
        {
            id = "naturally_stealthy",
            name = "天生善匿",
            description = "你可以在体型至少比你大一级的生物身后进行躲藏。",
            effects = {
                { type = "passive", tag = "hide_behind_larger" },
            },
        },
    },
    lineages = {},
    description = "半身人是一个矮小而敏捷的种族，以乐天知命和惊人的运气著称。他们热爱和平的田园生活，却也有着令大型种族汗颜的勇气。半身人珍视家庭、美食和安宁的生活。",
}

--------------------------------------------------------------------------------
-- Human / 人类
--------------------------------------------------------------------------------
species["human"] = {
    id = "human",
    name = "人类",
    nameEN = "Human",
    size = "medium", -- 可选小型
    sizeChoice = true, -- 玩家可选中型或小型
    speed = 6, -- 30ft
    darkvision = 0,
    languages = { "Common" },
    extraLanguages = 1, -- 额外选择1门语言
    traits = {
        {
            id = "resourceful",
            name = "足智多谋",
            description = "你获得灵感(Heroic Inspiration)。每次长休结束后，你若没有灵感，则获得灵感。",
            effects = {
                { type = "passive", tag = "heroic_inspiration_on_long_rest" },
            },
        },
        {
            id = "skilled",
            name = "技艺娴熟",
            description = "你获得一项你选择的技能的熟练项。",
            skillChoice = { count = 1 },
            -- 机械效果由 skillChoice 驱动
        },
        {
            id = "versatile",
            name = "灵活人才",
            description = "你获得一个你选择的起源专长(Origin Feat)。",
            bonusOriginFeat = true,
            -- 机械效果由 bonusOriginFeat 驱动
        },
    },
    lineages = {},
    description = "人类是费伦大陆上最年轻却也最具雄心的种族。他们的寿命虽短，却凭借无与伦比的适应力和进取心，在世界各地建立了繁荣的文明。人类没有固定的天赋倾向，但正因如此，他们能在任何职业道路上取得成就。",
}

--- 获取所有物种ID列表(有序)
---@return string[]
function species.getOrderedIds()
    return { "human", "elf", "dwarf", "halfling" }
end

--- 根据物种ID获取物种数据
---@param id string
---@return table|nil
function species.get(id)
    return species[id]
end

--- 获取物种的血统数据
---@param speciesId string
---@param lineageId string
---@return table|nil
function species.getLineage(speciesId, lineageId)
    local sp = species[speciesId]
    if not sp or not sp.lineages then return nil end
    for _, lin in ipairs(sp.lineages) do
        if lin.id == lineageId then
            return lin
        end
    end
    return nil
end

--- 获取指定等级下该血统已解锁的法术列表
---@param speciesId string
---@param lineageId string
---@param charLevel number
---@return table[] 已解锁的 {level, spellId, name, type, swappable?, swapSource?}
function species.getLineageSpells(speciesId, lineageId, charLevel)
    local lin = species.getLineage(speciesId, lineageId)
    if not lin or not lin.levelSpells then return {} end
    local result = {}
    for _, entry in ipairs(lin.levelSpells) do
        if charLevel >= entry.level then
            result[#result + 1] = entry
        end
    end
    return result
end

--- 获取物种的施法属性选项（精灵血统使用）
---@param speciesId string
---@return string[]|nil
function species.getLineageSpellAbilityOptions(speciesId)
    local sp = species[speciesId]
    return sp and sp.lineageSpellAbilityOptions or nil
end

return species
