--- DnD 5.5e (PHB 2024) Backgrounds Data
--- 16 backgrounds with ability bonuses, skill proficiencies, tool proficiency, and origin feat
--- @module charbuilder.data.backgrounds

local backgrounds = {}

--------------------------------------------------------------------------------
-- 侍僧 / Acolyte
--------------------------------------------------------------------------------
backgrounds["acolyte"] = {
    id = "acolyte",
    name = "侍僧",
    nameEN = "Acolyte",
    abilityBonuses = { INT = 1, WIS = 1, CHA = 1 },
    skillProficiencies = { "insight", "religion" },
    toolProficiency = "calligraphers_supplies",
    originFeat = "magic_initiate_cleric",
    description = "你将一生奉献给了一座神殿，作为神明与凡人之间的中介。你在神殿中研习教义，学习仪式，并为朝拜者提供祭祀服务。",
}

--------------------------------------------------------------------------------
-- 工匠 / Artisan
--------------------------------------------------------------------------------
backgrounds["artisan"] = {
    id = "artisan",
    name = "工匠",
    nameEN = "Artisan",
    abilityBonuses = { STR = 1, DEX = 1, INT = 1 },
    skillProficiencies = { "investigation", "persuasion" },
    toolProficiency = "artisans_tools_choice", -- 从工匠工具中选1
    originFeat = "crafter",
    description = "你是一名技艺精湛的手工匠人，掌握着将原材料转化为精美成品的技艺。你的双手既是你谋生的工具，也是你创造力的延伸。",
}

--------------------------------------------------------------------------------
-- 骗子 / Charlatan
--------------------------------------------------------------------------------
backgrounds["charlatan"] = {
    id = "charlatan",
    name = "骗子",
    nameEN = "Charlatan",
    abilityBonuses = { DEX = 1, CON = 1, CHA = 1 },
    skillProficiencies = { "deception", "sleight_of_hand" },
    toolProficiency = "forgery_kit",
    originFeat = "skilled",
    description = "你是一个经验丰富的骗术师，擅长用花言巧语和巧妙伪装达成目的。你知道如何利用人们的信任和贪欲，把假象变成真金白银。",
}

--------------------------------------------------------------------------------
-- 罪犯 / Criminal
--------------------------------------------------------------------------------
backgrounds["criminal"] = {
    id = "criminal",
    name = "罪犯",
    nameEN = "Criminal",
    abilityBonuses = { DEX = 1, CON = 1, INT = 1 },
    skillProficiencies = { "sleight_of_hand", "stealth" },
    toolProficiency = "thieves_tools",
    originFeat = "alert",
    description = "你是一个经验丰富的罪犯，有着违法犯罪的历史。你在犯罪世界中度过了大量时间，与其他罪犯仍然保持着联系。",
}

--------------------------------------------------------------------------------
-- 艺人 / Entertainer
--------------------------------------------------------------------------------
backgrounds["entertainer"] = {
    id = "entertainer",
    name = "艺人",
    nameEN = "Entertainer",
    abilityBonuses = { STR = 1, DEX = 1, CHA = 1 },
    skillProficiencies = { "acrobatics", "performance" },
    toolProficiency = "musical_instrument_choice", -- 从乐器中选1
    originFeat = "musician",
    description = "你以表演为生，凭借卓越的才艺赢得观众的喝彩。无论是音乐、杂技、戏剧还是说书，你都能用自己的技艺打动人心。",
}

--------------------------------------------------------------------------------
-- 农民 / Farmer
--------------------------------------------------------------------------------
backgrounds["farmer"] = {
    id = "farmer",
    name = "农民",
    nameEN = "Farmer",
    abilityBonuses = { STR = 1, CON = 1, WIS = 1 },
    skillProficiencies = { "animal_handling", "nature" },
    toolProficiency = "carpenters_tools",
    originFeat = "tough",
    description = "你来自乡村，辛勤耕耘在广袤的田野上。日复一日的劳作锻造了你强健的体魄和对自然规律的深刻理解。",
}

--------------------------------------------------------------------------------
-- 守卫 / Guard
--------------------------------------------------------------------------------
backgrounds["guard"] = {
    id = "guard",
    name = "守卫",
    nameEN = "Guard",
    abilityBonuses = { STR = 1, INT = 1, WIS = 1 },
    skillProficiencies = { "athletics", "perception" },
    toolProficiency = "gaming_set_choice", -- 从游戏组中选1
    originFeat = "alert",
    description = "你曾是一名守卫，负责保护城镇、商队或某位重要人物的安全。长年的警戒任务磨砺了你的观察力和战斗技巧。",
}

--------------------------------------------------------------------------------
-- 向导 / Guide
--------------------------------------------------------------------------------
backgrounds["guide"] = {
    id = "guide",
    name = "向导",
    nameEN = "Guide",
    abilityBonuses = { DEX = 1, CON = 1, WIS = 1 },
    skillProficiencies = { "stealth", "survival" },
    toolProficiency = "cartographers_tools",
    originFeat = "magic_initiate_druid",
    description = "你是一名经验丰富的荒野向导，熟悉各种地形和气候。无论是茂密的丛林还是荒凉的沙漠，你都能找到安全的道路。",
}

--------------------------------------------------------------------------------
-- 隐士 / Hermit
--------------------------------------------------------------------------------
backgrounds["hermit"] = {
    id = "hermit",
    name = "隐士",
    nameEN = "Hermit",
    abilityBonuses = { CON = 1, WIS = 1, CHA = 1 },
    skillProficiencies = { "medicine", "religion" },
    toolProficiency = "herbalism_kit",
    originFeat = "healer",
    description = "你曾在偏僻的隐居地度过了很长一段时间。也许你在寻求精神上的启迪，也许你在逃避什么，或者你只是享受与世隔绝的宁静。",
}

--------------------------------------------------------------------------------
-- 商人 / Merchant
--------------------------------------------------------------------------------
backgrounds["merchant"] = {
    id = "merchant",
    name = "商人",
    nameEN = "Merchant",
    abilityBonuses = { CON = 1, INT = 1, CHA = 1 },
    skillProficiencies = { "animal_handling", "persuasion" },
    toolProficiency = "navigators_tools",
    originFeat = "lucky",
    description = "你从事商业贸易，走南闯北贩运货物。丰富的商旅经历让你善于察言观色、讨价还价，也对各地风土人情了如指掌。",
}

--------------------------------------------------------------------------------
-- 贵族 / Noble
--------------------------------------------------------------------------------
backgrounds["noble"] = {
    id = "noble",
    name = "贵族",
    nameEN = "Noble",
    abilityBonuses = { STR = 1, INT = 1, CHA = 1 },
    skillProficiencies = { "history", "persuasion" },
    toolProficiency = "gaming_set_choice", -- 从游戏组中选1
    originFeat = "skilled",
    description = "你出身于一个拥有权力和影响力的家族。你从小在优渥的环境中成长，深谙贵族礼仪与政治手腕。",
}

--------------------------------------------------------------------------------
-- 智者 / Sage
--------------------------------------------------------------------------------
backgrounds["sage"] = {
    id = "sage",
    name = "智者",
    nameEN = "Sage",
    abilityBonuses = { CON = 1, INT = 1, WIS = 1 },
    skillProficiencies = { "arcana", "history" },
    toolProficiency = "calligraphers_supplies",
    originFeat = "magic_initiate_wizard",
    description = "你是一位博学的学者，穷尽毕生精力研究知识与历史。图书馆和古老的卷轴是你最亲密的伙伴，你对世界的奥秘有着永不满足的好奇心。",
}

--------------------------------------------------------------------------------
-- 水手 / Sailor
--------------------------------------------------------------------------------
backgrounds["sailor"] = {
    id = "sailor",
    name = "水手",
    nameEN = "Sailor",
    abilityBonuses = { STR = 1, DEX = 1, WIS = 1 },
    skillProficiencies = { "acrobatics", "perception" },
    toolProficiency = "navigators_tools",
    originFeat = "tavern_brawler",
    description = "你曾在船上度过多年，经历过无数次风暴和远航。大海磨砺了你的意志，也赐予你在陆地上难以获得的自由精神。",
}

--------------------------------------------------------------------------------
-- 书记员 / Scribe
--------------------------------------------------------------------------------
backgrounds["scribe"] = {
    id = "scribe",
    name = "书记员",
    nameEN = "Scribe",
    abilityBonuses = { DEX = 1, INT = 1, WIS = 1 },
    skillProficiencies = { "investigation", "perception" },
    toolProficiency = "calligraphers_supplies",
    originFeat = "skilled",
    description = "你是一名文书工作者，擅长记录、抄写和整理各种文档。你的细心和耐心使你成为情报分析和调查工作的理想人选。",
}

--------------------------------------------------------------------------------
-- 士兵 / Soldier
--------------------------------------------------------------------------------
backgrounds["soldier"] = {
    id = "soldier",
    name = "士兵",
    nameEN = "Soldier",
    abilityBonuses = { STR = 1, DEX = 1, CON = 1 },
    skillProficiencies = { "athletics", "intimidation" },
    toolProficiency = "gaming_set_choice", -- 从游戏组中选1
    originFeat = "savage_attacker",
    description = "你在军队中服役多年。你经历过战争的洗礼，见证过战友的牺牲与胜利的荣光。军旅生涯教会了你纪律、服从和在逆境中生存的技巧。",
}

--------------------------------------------------------------------------------
-- 漂泊者 / Wayfarer
--------------------------------------------------------------------------------
backgrounds["wayfarer"] = {
    id = "wayfarer",
    name = "漂泊者",
    nameEN = "Wayfarer",
    abilityBonuses = { DEX = 1, WIS = 1, CHA = 1 },
    skillProficiencies = { "insight", "stealth" },
    toolProficiency = "thieves_tools",
    originFeat = "lucky",
    description = "你是一个漂泊不定的旅人，四处流浪，居无定所。你可能是一个流浪汉、孤儿或自由的灵魂，靠着街头智慧和灵活的身手在世间求生。",
}

--- 获取有序的背景ID列表
---@return string[]
function backgrounds.getOrderedIds()
    return {
        "acolyte", "artisan", "charlatan", "criminal",
        "entertainer", "farmer", "guard", "guide",
        "hermit", "merchant", "noble", "sage",
        "sailor", "scribe", "soldier", "wayfarer",
    }
end

--- 根据ID获取背景数据
---@param id string
---@return table|nil
function backgrounds.get(id)
    return backgrounds[id]
end

return backgrounds
