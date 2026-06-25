--- DnD 5.5e (PHB 2024) Spell Lists & Builder Utilities
--- Cantrips + Level 1-3 spells for Wizard, Cleric, and 1/3 casters
--- @module charbuilder.data.spells_builder

local spells_builder = {}

--------------------------------------------------------------------------------
-- Spell Entry Format:
-- { id, name, nameEN, level (0=cantrip), school, ritual?, concentration?, description }
--------------------------------------------------------------------------------

-- Wizard Spell List (cantrips + 1-3 level)
spells_builder.WIZARD_SPELLS = {
    -- Cantrips (level 0)
    { id = "acid_splash",     name = "酸液飞溅",   nameEN = "Acid Splash",     level = 0, school = "conjuration",  description = "60尺内5尺半径球形区域造成1d6强酸伤害(敏捷豁免)" },
    { id = "fire_bolt",       name = "火焰箭",     nameEN = "Fire Bolt",       level = 0, school = "evocation",    description = "对120尺内目标造成1d10火焰伤害(远程法术攻击)" },
    { id = "light",           name = "光亮术",     nameEN = "Light",           level = 0, school = "evocation",    description = "触碰一件物体使其发出20尺明亮光照，持续1小时" },
    { id = "mage_hand",       name = "法师之手",   nameEN = "Mage Hand",       level = 0, school = "conjuration",  description = "在30尺内创造一只虚幻的手，可以操纵物体" },
    { id = "minor_illusion",  name = "小幻术",     nameEN = "Minor Illusion",  level = 0, school = "illusion",     description = "创造一个声音或30尺内5尺见方的静态视觉幻象" },
    { id = "prestidigitation", name = "魔法伎俩",  nameEN = "Prestidigitation", level = 0, school = "transmutation", description = "制造小型魔法效果：点火、清洁、加热等" },
    { id = "ray_of_frost",    name = "冰霜射线",   nameEN = "Ray of Frost",    level = 0, school = "evocation",    description = "对60尺内目标造成1d8冰冷伤害，速度降低10尺" },
    { id = "shocking_grasp",  name = "电爪",       nameEN = "Shocking Grasp",  level = 0, school = "evocation",    description = "近战法术攻击造成1d8闪电伤害，目标不能使用反应动作" },
    { id = "chill_touch",     name = "冻寒之触",   nameEN = "Chill Touch",     level = 0, school = "necromancy",   description = "对120尺内目标造成1d8黯蚀伤害，阻止恢复生命值" },
    { id = "message",         name = "传讯术",     nameEN = "Message",         level = 0, school = "transmutation", description = "向120尺内一个生物低语消息，目标可低语回复" },
    -- 1st level
    { id = "burning_hands",   name = "燃烧之手",   nameEN = "Burning Hands",   level = 1, school = "evocation",    description = "15尺锥形区域内造成3d6火焰伤害(敏捷豁免减半)" },
    { id = "charm_person",    name = "魅惑人类",   nameEN = "Charm Person",    level = 1, school = "enchantment",  description = "魅惑一个类人目标，使其视你为友方(感知豁免)" },
    { id = "detect_magic",    name = "侦测魔法",   nameEN = "Detect Magic",    level = 1, school = "divination",   ritual = true, concentration = true, description = "侦测30尺内魔法存在，可感知其学派" },
    { id = "feather_fall",    name = "羽落术",     nameEN = "Feather Fall",    level = 1, school = "transmutation", description = "最多5个坠落中的生物降落速度减缓至60尺/轮" },
    { id = "find_familiar",   name = "寻获魔宠",   nameEN = "Find Familiar",   level = 1, school = "conjuration",  ritual = true, description = "召唤一个精类/天界/邪魔灵体作为你的魔宠" },
    { id = "grease",          name = "油腻术",     nameEN = "Grease",          level = 1, school = "conjuration",  description = "10尺方形区域变得光滑（敏捷豁免否则倒地）" },
    { id = "identify",        name = "鉴定术",     nameEN = "Identify",        level = 1, school = "divination",   ritual = true, description = "触碰一件物品了解其魔法属性和使用方法" },
    { id = "mage_armor",      name = "法师护甲",   nameEN = "Mage Armor",      level = 1, school = "abjuration",   description = "触碰一个未穿甲生物，AC变为13+敏捷调整值，持续8小时" },
    { id = "magic_missile",   name = "魔法飞弹",   nameEN = "Magic Missile",   level = 1, school = "evocation",    description = "3枚飞弹自动命中，每枚造成1d4+1力场伤害" },
    { id = "shield",          name = "护盾术",     nameEN = "Shield",          level = 1, school = "abjuration",   description = "反应动作：AC+5直到下回合开始，可阻挡魔法飞弹" },
    { id = "sleep",           name = "睡眠术",     nameEN = "Sleep",           level = 1, school = "enchantment",  description = "使20尺半径内总计5d8生命值的生物陷入沉睡" },
    { id = "thunderwave",     name = "雷鸣波",     nameEN = "Thunderwave",     level = 1, school = "evocation",    description = "15尺立方区域造成2d8雷鸣伤害并推开10尺(体质豁免)" },
    -- 2nd level
    { id = "blur",            name = "朦胧术",     nameEN = "Blur",            level = 2, school = "illusion",     concentration = true, description = "对你的攻击检定具有劣势，持续专注至多1分钟" },
    { id = "darkness",        name = "黑暗术",     nameEN = "Darkness",        level = 2, school = "evocation",    concentration = true, description = "15尺半径的魔法黑暗，非魔法光源无法照亮" },
    { id = "hold_person",     name = "人类定身术",  nameEN = "Hold Person",     level = 2, school = "enchantment",  concentration = true, description = "使一个类人目标瘫痪(感知豁免)，5尺内命中自动暴击" },
    { id = "invisibility",    name = "隐身术",     nameEN = "Invisibility",    level = 2, school = "illusion",     concentration = true, description = "目标隐形直到攻击或施法，持续专注至多1小时" },
    { id = "misty_step",      name = "迷踪步",     nameEN = "Misty Step",      level = 2, school = "conjuration",  description = "附赠动作传送到30尺内可见的空位" },
    { id = "scorching_ray",   name = "灼热射线",   nameEN = "Scorching Ray",   level = 2, school = "evocation",    description = "3道射线，每道造成2d6火焰伤害(远程法术攻击)" },
    { id = "web",             name = "蛛网术",     nameEN = "Web",             level = 2, school = "conjuration",  concentration = true, description = "20尺立方区域布满蛛网(敏捷豁免否则被束缚)" },
    -- 3rd level
    { id = "counterspell",    name = "反制法术",   nameEN = "Counterspell",    level = 3, school = "abjuration",   description = "反应动作中止60尺内一个正在施放的法术(3环以下自动成功)" },
    { id = "dispel_magic",    name = "解除魔法",   nameEN = "Dispel Magic",    level = 3, school = "abjuration",   description = "终止目标上一个3环以下法术效果(更高环需检定)" },
    { id = "fireball",        name = "火球术",     nameEN = "Fireball",        level = 3, school = "evocation",    description = "150尺内20尺半径爆炸造成8d6火焰伤害(敏捷豁免减半)" },
    { id = "fly",             name = "飞行术",     nameEN = "Fly",             level = 3, school = "transmutation", concentration = true, description = "目标获得60尺飞行速度，持续专注至多10分钟" },
    { id = "haste",           name = "加速术",     nameEN = "Haste",           level = 3, school = "transmutation", concentration = true, description = "目标速度翻倍、AC+2、豁免优势、额外动作。结束时呆滞一轮" },
    { id = "lightning_bolt",  name = "闪电束",     nameEN = "Lightning Bolt",  level = 3, school = "evocation",    description = "100尺×5尺直线造成8d6闪电伤害(敏捷豁免减半)" },
}

-- Cleric Spell List (cantrips + 1-3 level)
spells_builder.CLERIC_SPELLS = {
    -- Cantrips
    { id = "guidance",        name = "神导术",     nameEN = "Guidance",        level = 0, school = "divination",   concentration = true, description = "触碰一个自愿生物，10分钟内其一次属性检定+1d4" },
    { id = "light_cleric",    name = "光亮术",     nameEN = "Light",           level = 0, school = "evocation",    description = "触碰一件物体使其发出20尺明亮光照" },
    { id = "mending",         name = "修补术",     nameEN = "Mending",         level = 0, school = "transmutation", description = "修复一个破损或裂开的物体" },
    { id = "resistance",      name = "提升抗力",   nameEN = "Resistance",      level = 0, school = "abjuration",   concentration = true, description = "触碰一个自愿生物，1分钟内其一次豁免检定+1d4" },
    { id = "sacred_flame",    name = "神圣火焰",     nameEN = "Sacred Flame",    level = 0, school = "evocation",    description = "对60尺内目标造成1d8光耀伤害(敏捷豁免，掩体无效)" },
    { id = "spare_the_dying", name = "维生术",     nameEN = "Spare the Dying", level = 0, school = "necromancy",   description = "触碰一个HP为0的生物使其稳定(不再进行死亡豁免)" },
    { id = "thaumaturgy",     name = "奇术",       nameEN = "Thaumaturgy",     level = 0, school = "transmutation", description = "制造小型超自然效果：声音放大、火焰闪烁等" },
    { id = "toll_the_dead",   name = "亡者丧钟",   nameEN = "Toll the Dead",   level = 0, school = "necromancy",   description = "对60尺内目标造成1d8黯蚀伤害（受伤目标为1d12）" },
    -- 1st level
    { id = "bless",           name = "祝福术",     nameEN = "Bless",           level = 1, school = "enchantment",  concentration = true, description = "最多3个生物的攻击和豁免+1d4，持续专注至多1分钟" },
    { id = "command",         name = "命令术",     nameEN = "Command",         level = 1, school = "enchantment",  description = "对60尺内目标下达一个单词命令(感知豁免)" },
    { id = "cure_wounds",     name = "疗伤术",     nameEN = "Cure Wounds",     level = 1, school = "evocation",    description = "触碰一个生物恢复1d8+施法属性调整值的生命值" },
    { id = "detect_magic_c",  name = "侦测魔法",   nameEN = "Detect Magic",    level = 1, school = "divination",   ritual = true, concentration = true, description = "侦测30尺内魔法存在" },
    { id = "guiding_bolt",    name = "指引箭矢",   nameEN = "Guiding Bolt",    level = 1, school = "evocation",    description = "远程法术攻击造成4d6光耀伤害，命中后下次攻击该目标具有优势" },
    { id = "healing_word",    name = "治疗之语",   nameEN = "Healing Word",    level = 1, school = "evocation",    description = "附赠动作治疗60尺内目标1d4+施法属性调整值的生命值" },
    { id = "inflict_wounds",  name = "造成伤害",   nameEN = "Inflict Wounds",  level = 1, school = "necromancy",   description = "近战法术攻击造成3d10黯蚀伤害" },
    { id = "sanctuary",       name = "庇护术",     nameEN = "Sanctuary",       level = 1, school = "abjuration",   description = "攻击受保护目标前须通过感知豁免，持续1分钟" },
    { id = "shield_of_faith", name = "信仰之盾",   nameEN = "Shield of Faith", level = 1, school = "abjuration",   concentration = true, description = "目标AC+2，持续专注至多10分钟" },
    -- 2nd level
    { id = "aid",             name = "援助术",     nameEN = "Aid",             level = 2, school = "abjuration",   description = "最多3个生物的HP上限和当前HP各增加5，持续8小时" },
    { id = "hold_person_c",   name = "人类定身术",  nameEN = "Hold Person",     level = 2, school = "enchantment",  concentration = true, description = "瘫痪一个类人目标(感知豁免)" },
    { id = "lesser_restoration", name = "次级复原术", nameEN = "Lesser Restoration", level = 2, school = "abjuration", description = "终止目标一个疾病或状态(中毒/目盲/耳聋/麻痹)" },
    { id = "prayer_of_healing", name = "治疗祷言", nameEN = "Prayer of Healing", level = 2, school = "evocation", description = "最多6个生物各恢复2d8+施法属性调整值HP(10分钟)" },
    { id = "silence",         name = "沉默术",     nameEN = "Silence",         level = 2, school = "illusion",     concentration = true, ritual = true, description = "20尺半径球形区域内无声(阻止需要言语成分的法术)" },
    { id = "spiritual_weapon", name = "灵体武器",  nameEN = "Spiritual Weapon", level = 2, school = "evocation",   description = "创造一件灵体武器，附赠动作攻击造成1d8+施法属性调整值力场伤害" },
    -- 3rd level
    { id = "beacon_of_hope",  name = "希望信标",   nameEN = "Beacon of Hope",  level = 3, school = "abjuration",   concentration = true, description = "30尺内盟友感知和死亡豁免具有优势，治疗取最大值" },
    { id = "dispel_magic_c",  name = "解除魔法",   nameEN = "Dispel Magic",    level = 3, school = "abjuration",   description = "终止目标上一个3环以下法术效果" },
    { id = "mass_healing_word", name = "群体治疗之语", nameEN = "Mass Healing Word", level = 3, school = "evocation", description = "附赠动作治疗60尺内最多6个目标各1d4+施法属性调整值HP" },
    { id = "revivify",        name = "复生术",     nameEN = "Revivify",        level = 3, school = "necromancy",   description = "触碰一个1分钟内死亡的生物使其复活并恢复1点HP(消耗300金币钻石)" },
    { id = "spirit_guardians", name = "灵体护卫",  nameEN = "Spirit Guardians", level = 3, school = "conjuration",  concentration = true, description = "15尺半径内敌方生物速度减半，造成3d8光耀/黯蚀伤害(感知豁免减半)" },
}

--------------------------------------------------------------------------------
-- Helper Functions
--------------------------------------------------------------------------------

--- Get available spells for a class at a given level
---@param classId string "wizard" or "cleric"
---@param maxSpellLevel number max spell level (0=cantrips only, 1, 2, 3)
---@return table[] list of spell entries
function spells_builder.getAvailableSpells(classId, maxSpellLevel)
    local spellList
    if classId == "wizard" then
        spellList = spells_builder.WIZARD_SPELLS
    elseif classId == "cleric" then
        spellList = spells_builder.CLERIC_SPELLS
    else
        return {}
    end

    local result = {}
    for _, spell in ipairs(spellList) do
        if spell.level <= maxSpellLevel then
            result[#result + 1] = spell
        end
    end
    return result
end

--- Get cantrips only for a class
---@param classId string
---@return table[]
function spells_builder.getCantrips(classId)
    return spells_builder.getAvailableSpells(classId, 0)
end

--- Get leveled spells (non-cantrip) up to a max level
---@param classId string
---@param maxLevel number
---@return table[]
function spells_builder.getLeveledSpells(classId, maxLevel)
    local spellList
    if classId == "wizard" then
        spellList = spells_builder.WIZARD_SPELLS
    elseif classId == "cleric" then
        spellList = spells_builder.CLERIC_SPELLS
    else
        return {}
    end

    local result = {}
    for _, spell in ipairs(spellList) do
        if spell.level >= 1 and spell.level <= maxLevel then
            result[#result + 1] = spell
        end
    end
    return result
end

--- Find a spell by id across all lists
---@param spellId string
---@return table|nil
function spells_builder.findSpell(spellId)
    for _, spell in ipairs(spells_builder.WIZARD_SPELLS) do
        if spell.id == spellId then return spell end
    end
    for _, spell in ipairs(spells_builder.CLERIC_SPELLS) do
        if spell.id == spellId then return spell end
    end
    return nil
end

--- Calculate max spell level accessible at a given class level
--- For full casters (wizard, cleric): ceil(classLevel / 2)
--- For 1/3 casters (EK, AT): uses subclass spell slot table
---@param classLevel number
---@param casterFraction number 1=full, 2=half, 3=third
---@return number
function spells_builder.maxSpellLevelForCaster(classLevel, casterFraction)
    if casterFraction == 1 then
        -- Full caster: L1→1st, L3→2nd, L5→3rd
        return math.min(3, math.ceil(classLevel / 2))
    elseif casterFraction == 3 then
        -- 1/3 caster: L3→1st only in our L1-5 range
        if classLevel >= 3 then return 1 end
        return 0
    elseif casterFraction == 2 then
        -- Half caster: L2→1st, L5→2nd (not used currently but future-proof)
        if classLevel >= 5 then return 2
        elseif classLevel >= 2 then return 1
        else return 0 end
    end
    return 0
end

--- Calculate number of cantrips known at a given class level
---@param cantripsKnownTable table {[level]=count} sparse table
---@param classLevel number
---@return number
function spells_builder.getCantripsKnownCount(cantripsKnownTable, classLevel)
    if not cantripsKnownTable then return 0 end
    local count = 0
    for lvl, c in pairs(cantripsKnownTable) do
        if classLevel >= lvl then
            count = math.max(count, c)
        end
    end
    return count
end

--- Calculate prepared spell count for a prepared caster
---@param abilityModifier number the casting ability modifier
---@param classLevel number
---@return number (minimum 1)
function spells_builder.getPreparedCount(abilityModifier, classLevel)
    return math.max(1, abilityModifier + classLevel)
end

return spells_builder
