--- DnD 5.5e (PHB 2024) Feats Data
--- Origin Feats (12) + General Feats (42)
--- @module charbuilder.data.feats

local feats = {}

-- =============================================================================
-- Origin Feats (起源专长) — 1级由背景提供
-- =============================================================================

feats["alert"] = {
    id = "alert",
    name = "警觉",
    nameEN = "Alert",
    type = "origin",
    level = 1,
    effects = {
        { category = "initiative", key = "add_prof_bonus", value = true },
        { category = "combat", key = "swap_initiative", value = true },
    },
    description = "你总是保持着高度警觉。你的先攻检定加上你的熟练加值。此外，你可以与一个自愿的盟友交换先攻顺序。",
}

feats["crafter"] = {
    id = "crafter",
    name = "巧匠",
    nameEN = "Crafter",
    type = "origin",
    level = 1,
    effects = {
        { category = "proficiency", key = "tool_count", value = 3 },
        { category = "crafting", key = "discount", value = 0.2 },
        { category = "crafting", key = "fast_craft", value = true },
    },
    description = "你是一个技艺精湛的工匠。你获得三种工匠工具的熟练项。你制作非魔法物品时花费减少 20%。此外，制作时间减半。",
}

feats["healer"] = {
    id = "healer",
    name = "医师",
    nameEN = "Healer",
    type = "origin",
    level = 1,
    effects = {
        { category = "healing", key = "battle_medicine", value = true },
        { category = "healing", key = "reroll_ones", value = true },
    },
    description = "你是一位熟练的医师。你可以使用医疗包在战斗中为盟友恢复生命值(1d6+4+目标等级，每个目标每次长休限一次)。治疗法术的治疗骰掷出1时可以重掷。",
}

feats["lucky"] = {
    id = "lucky",
    name = "幸运",
    nameEN = "Lucky",
    type = "origin",
    level = 1,
    effects = {
        { category = "resource", key = "luck_points", value = "prof_bonus" },
    },
    description = "你拥有等于熟练加值的幸运点数。当你或攻击你的生物掷 d20 检定时，你可以花费 1 点为该检定附加优势或劣势。长休后恢复所有点数。",
}

feats["magic_initiate_cleric"] = {
    id = "magic_initiate_cleric",
    name = "魔法学徒(牧师)",
    nameEN = "Magic Initiate (Cleric)",
    type = "origin",
    level = 1,
    effects = {
        { category = "spellcasting", key = "cantrips", value = { class = "cleric", count = 2 } },
        { category = "spellcasting", key = "spell_1st", value = { class = "cleric", count = 1 } },
    },
    description = "你习得2个牧师戏法和1个1环牧师法术。该1环法术可以使用法术位施放，也可以每次长休免费施放一次。感知是施法关键属性。",
}

feats["magic_initiate_druid"] = {
    id = "magic_initiate_druid",
    name = "魔法学徒(德鲁伊)",
    nameEN = "Magic Initiate (Druid)",
    type = "origin",
    level = 1,
    effects = {
        { category = "spellcasting", key = "cantrips", value = { class = "druid", count = 2 } },
        { category = "spellcasting", key = "spell_1st", value = { class = "druid", count = 1 } },
    },
    description = "你习得2个德鲁伊戏法和1个1环德鲁伊法术。该1环法术可以使用法术位施放，也可以每次长休免费施放一次。感知是施法关键属性。",
}

feats["magic_initiate_wizard"] = {
    id = "magic_initiate_wizard",
    name = "魔法学徒(法师)",
    nameEN = "Magic Initiate (Wizard)",
    type = "origin",
    level = 1,
    effects = {
        { category = "spellcasting", key = "cantrips", value = { class = "wizard", count = 2 } },
        { category = "spellcasting", key = "spell_1st", value = { class = "wizard", count = 1 } },
    },
    description = "你习得2个法师戏法和1个1环法师法术。该1环法术可以使用法术位施放，也可以每次长休免费施放一次。智力是施法关键属性。",
}

feats["musician"] = {
    id = "musician",
    name = "音乐家",
    nameEN = "Musician",
    type = "origin",
    level = 1,
    effects = {
        { category = "proficiency", key = "instrument_count", value = 3 },
        { category = "support", key = "inspiration_on_rest", value = true },
    },
    description = "你是一名出色的音乐家。你获得三种乐器的熟练项。在短休或长休期间演奏时，你可以为等于熟练加值数量的盟友赋予灵感。",
}

feats["savage_attacker"] = {
    id = "savage_attacker",
    name = "凶蛮打手",
    nameEN = "Savage Attacker",
    type = "origin",
    level = 1,
    effects = {
        { category = "combat", key = "reroll_weapon_damage", value = true },
    },
    description = "每回合一次，当你用武器或徒手攻击命中时，可以重掷伤害骰并取两次结果中较高者。",
}

feats["skilled"] = {
    id = "skilled",
    name = "熟习",
    nameEN = "Skilled",
    type = "origin",
    level = 1,
    repeatable = true,
    effects = {
        { category = "proficiency", key = "skill_or_tool_count", value = 3 },
    },
    description = "你获得三项技能或工具的熟练项（任意组合）。此专长可以重复选取。",
}

feats["tavern_brawler"] = {
    id = "tavern_brawler",
    name = "酒馆殴斗者",
    nameEN = "Tavern Brawler",
    type = "origin",
    level = 1,
    effects = {
        { category = "combat", key = "unarmed_d4", value = true },
        { category = "combat", key = "reroll_unarmed_damage", value = true },
        { category = "combat", key = "improvised_weapon", value = true },
        { category = "combat", key = "push_on_hit", value = true },
    },
    description = "你精通酒馆斗殴。你的徒手打击伤害骰变为 1d4。徒手打击伤害骰掷出1时可重掷。你可以将大多数物品当作临时武器使用(1d4伤害)。命中后可用附赠动作推撞目标5尺。",
}

feats["tough"] = {
    id = "tough",
    name = "健壮",
    nameEN = "Tough",
    type = "origin",
    level = 1,
    effects = {
        { category = "hp", key = "hp_per_level", value = 2 },
    },
    description = "你的生命值上限增加等于你角色等级两倍的数值。此后每次升级，生命值上限额外增加2点。",
}

-- =============================================================================
-- General Feats (通用专长) — 4级属性值提升时可选
-- =============================================================================

feats["ability_score_improvement"] = {
    id = "ability_score_improvement",
    name = "属性值提升",
    nameEN = "Ability Score Improvement",
    type = "general",
    level = 4,
    abilityBonus = "choice_2_or_1_1", -- +2单项或+1双项
    description = "将一项属性值提升2点，或将两项属性值各提升1点。属性值上限为20。",
}

feats["actor"] = {
    id = "actor",
    name = "演员",
    nameEN = "Actor",
    type = "general",
    level = 4,
    abilityBonus = { CHA = 1 },
    description = "魅力+1。你在伪装和模仿他人时具有优势。你可以模仿其他生物的语音或声效。",
}

feats["athlete"] = {
    id = "athlete",
    name = "运动健将",
    nameEN = "Athlete",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1。俯卧起身只花5尺移动。攀爬不再减半速度。跳远助跑只需5尺而非10尺。",
}

feats["charger"] = {
    id = "charger",
    name = "冲锋手",
    nameEN = "Charger",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1。使用突击动作冲刺后，可以附赠动作进行一次近战武器攻击或推撞，近战攻击额外伤害+1d8。",
}

feats["chef"] = {
    id = "chef",
    name = "大厨",
    nameEN = "Chef",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "CON", "WIS" }, value = 1 },
    description = "体质或感知+1。短休时可烹制食物，进食者额外恢复1d8HP。长休时可制作等于熟练加值数量的点心，进食者获得等量临时HP。",
}

feats["crossbow_expert"] = {
    id = "crossbow_expert",
    name = "强弩专家",
    nameEN = "Crossbow Expert",
    type = "general",
    level = 4,
    abilityBonus = { DEX = 1 },
    description = "敏捷+1。你无视弩的装填特性。你在5尺内进行远程攻击时不会获得劣势。使用单手弩攻击后可以附赠动作再用单手弩攻击一次。",
}

feats["crusher"] = {
    id = "crusher",
    name = "粉碎者",
    nameEN = "Crusher",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "CON" }, value = 1 },
    description = "力量或体质+1。钝击伤害命中时可推目标5尺。暴击时对该目标的攻击到下回合开始前具有优势。",
}

feats["defensive_dueling"] = {
    id = "defensive_dueling",
    name = "防御式决斗",
    nameEN = "Dueling Fighter",
    type = "general",
    level = 4,
    abilityBonus = { DEX = 1 },
    description = "敏捷+1（上限20）。持握具有灵巧属性的武器时，被近战攻击命中可以反应将熟练加值加入AC（直到下个回合开始前对近战攻击均有效）。",
}

feats["dual_wielder"] = {
    id = "dual_wielder",
    name = "双持客",
    nameEN = "Dual Wielder",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    prerequisite = "STR >= 13 or DEX >= 13",
    description = "力量或敏捷+1。执行攻击动作使用轻型武器时，可用另一把非双手近战武器以附赠动作发动额外攻击。可同时拔出或收起两把非双手武器。",
}

feats["durable"] = {
    id = "durable",
    name = "耐性",
    nameEN = "Durable",
    type = "general",
    level = 4,
    abilityBonus = { CON = 1 },
    description = "体质+1（上限20）。死亡豁免检定具有优势。以附赠动作消耗并掷一枚生命骰恢复等同于结果的HP。",
}

feats["elemental_adept"] = {
    id = "elemental_adept",
    name = "元素导师",
    nameEN = "Elemental Adept",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    prerequisite = "spellcasting",
    repeatable = true,
    description = "智力、感知或魅力+1。选择一种元素伤害类型。你的该类型法术无视抗性，伤害骰掷出1和2时视为3。此专长可重复选取(不同元素)。",
}

feats["fey_touched"] = {
    id = "fey_touched",
    name = "精类触碰",
    nameEN = "Fey Touched",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    description = "智力、感知或魅力+1。你习得迷踪步和1个1环附魔或预言法术。可各免费施放一次(长休恢复)，也可以使用法术位施放。",
}

feats["grappler"] = {
    id = "grappler",
    name = "擒抱者",
    nameEN = "Grappler",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。徒手打击命中时可同时使用伤害和擒抱选项（每回合一次）。对被擒抱的生物攻击检定具有优势。移动与自己相同或更小体型的受擒生物时不消耗额外移动力。",
}

feats["great_weapon_master"] = {
    id = "great_weapon_master",
    name = "巨武器大师",
    nameEN = "Great Weapon Master",
    type = "general",
    level = 4,
    abilityBonus = { STR = 1 },
    effects = {
        { type = "passive", tag = "great_weapon_master" },
    },
    description = "力量+1（上限20）。使用重型武器以攻击动作的一部分命中时，该攻击额外造成等同于熟练加值的伤害。用近战武器打出重击或将生物HP降至0时，可以附赠动作用同一武器发动额外攻击。",
}

feats["heavy_armor_master"] = {
    id = "heavy_armor_master",
    name = "重甲大师",
    nameEN = "Heavy Armor Master",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "CON" }, value = 1 },
    prerequisite = "heavy_armor_proficiency",
    description = "力量或体质+1（上限20）。着装重甲时，受到攻击命中的钝击、穿刺和挥砍伤害减少等同于熟练加值的数值。",
}

feats["heavy_armor_training"] = {
    id = "heavy_armor_training",
    name = "重甲运用",
    nameEN = "Heavy Armor Training",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "CON" }, value = 1 },
    description = "力量或体质+1（上限20）。获得重甲熟练项。",
}

feats["inspiring_leader"] = {
    id = "inspiring_leader",
    name = "领袖之证",
    nameEN = "Inspiring Leader",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "WIS", "CHA" }, value = 1 },
    description = "感知或魅力+1。花费10分钟激励演讲后，最多6个盟友(含自己)获得等于你等级+施法属性调整值的临时HP。每次短休或长休可用一次。",
}

feats["keen_mind"] = {
    id = "keen_mind",
    name = "敏锐心灵",
    nameEN = "Keen Mind",
    type = "general",
    level = 4,
    abilityBonus = { INT = 1 },
    description = "智力+1（上限20）。在奥秘、历史、调查、自然、宗教中选一项：无熟练则获得熟练，已有熟练则获得专精。可以附赠动作执行研究(Study)动作。",
}

feats["lightly_armored"] = {
    id = "lightly_armored",
    name = "轻甲运用",
    nameEN = "Lightly Armored",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。获得轻甲和盾牌的熟练项。",
}

feats["mage_slayer"] = {
    id = "mage_slayer",
    name = "巫师杀手",
    nameEN = "Mage Slayer",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。伤害正在专注法术的生物时，其专注豁免检定具有劣势。每次短休或长休后1次：智力/感知/魅力豁免检定失败时可使之变为成功。",
}

feats["medium_armor_master"] = {
    id = "medium_armor_master",
    name = "中甲大师",
    nameEN = "Medium Armor Master",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。着装中甲时，若敏捷值为16或更高则AC可增加3而非2。",
}

feats["medium_armor_training"] = {
    id = "medium_armor_training",
    name = "军用武器训练",
    nameEN = "Medium Armor Training",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。获得军用武器熟练项。",
}

feats["moderately_armored"] = {
    id = "moderately_armored",
    name = "中甲运用",
    nameEN = "Moderately Armored",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。获得中甲熟练项。",
}

feats["mounted_combatant"] = {
    id = "mounted_combatant",
    name = "骑乘战斗",
    nameEN = "Mounted Combatant",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX", "WIS" }, value = 1 },
    description = "力量、敏捷或感知+1（上限20）。骑乘期间对坐骑5尺内未骑乘且体型比坐骑小至少一级的生物攻击具有优势。坐骑须进行敏捷豁免时成功不受伤害、失败减半。骑乘期间可以反应将命中坐骑的攻击转为命中自己。",
}

feats["observant"] = {
    id = "observant",
    name = "观察力",
    nameEN = "Observant",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS" }, value = 1 },
    description = "智力或感知+1（上限20）。在察觉、调查、洞悉中选一项：无熟练则获得熟练，已有熟练则获得专精。可以附赠动作执行搜索(Search)动作。",
}

feats["piercer"] = {
    id = "piercer",
    name = "穿刺者",
    nameEN = "Piercer",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1。每回合一次造成穿刺伤害时可重掷一个伤害骰。暴击时额外掷一个伤害骰。",
}

feats["polearm_master"] = {
    id = "polearm_master",
    name = "长柄武器大师",
    nameEN = "Polearm Master",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1。使用长枪、戟、长棍或矛攻击后可用附赠动作以武器末端攻击(1d4)。生物进入你触及范围时触发借机攻击。",
}

feats["resilient"] = {
    id = "resilient",
    name = "强健身心",
    nameEN = "Resilient",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }, value = 1 },
    description = "选择一项没有豁免熟练项的属性+1（上限20），并获得该属性的豁免熟练项。",
}

feats["ritual_caster"] = {
    id = "ritual_caster",
    name = "仪式施法者",
    nameEN = "Ritual Caster",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    description = "智力、感知或魅力+1（上限20）。从带有仪式标签的1环法术中选择等同于熟练加值数量的法术，始终准备并可用任意法术位施展。每次熟练加值提升时额外增加1个仪式法术。每长休1次可以正常施法时间免费施展一个已准备的仪式法术。",
}

feats["sentinel"] = {
    id = "sentinel",
    name = "哨兵",
    nameEN = "Sentinel",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1。借机攻击命中后目标速度变为0。对你邻接目标发起撤退动作的生物仍触发借机攻击。当盟友被攻击时你可以用反应进行近战攻击。",
}

feats["shadow_touched"] = {
    id = "shadow_touched",
    name = "影界触碰",
    nameEN = "Shadow Touched",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    description = "智力、感知或魅力+1（上限20）。始终准备1个1环幻术或死灵法术以及隐形术，每法术可免费施展1次/长休（也可消耗法术位）。施法属性为提升的属性。",
}

feats["sharpshooter"] = {
    id = "sharpshooter",
    name = "神射手",
    nameEN = "Sharpshooter",
    type = "general",
    level = 4,
    abilityBonus = { DEX = 1 },
    description = "敏捷+1（上限20）。远程武器攻击忽略半身掩护和四分之三掩护。使用远程武器的攻击检定不因5尺内存在敌人而承受劣势。使用远程武器的攻击检定不因超出常规射程而承受劣势。",
}

feats["shield_master"] = {
    id = "shield_master",
    name = "盾牌大师",
    nameEN = "Shield Master",
    type = "general",
    level = 4,
    abilityBonus = { STR = 1 },
    description = "力量+1（上限20）。以攻击动作的一部分命中目标后，可立即用盾牌猛击（目标须通过力量豁免，失败则被推离5尺或陷入倒地，每回合一次）。持盾时受到允许敏捷豁免减半的效应，豁免成功则完全不受伤害（反应）。",
}

feats["skill_expert"] = {
    id = "skill_expert",
    name = "技艺专家",
    nameEN = "Skill Expert",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }, value = 1 },
    description = "任意属性+1（上限20）。获得1项自选技能熟练项。另选1项已有熟练但尚未专精的技能，获得该技能专精。",
}

feats["skulker"] = {
    id = "skulker",
    name = "隐伏者",
    nameEN = "Skulker",
    type = "general",
    level = 4,
    abilityBonus = { DEX = 1 },
    description = "敏捷+1（上限20）。拥有10尺盲视。战斗中执行躲藏动作的敏捷（隐匿）检定具有优势。躲藏期间攻击检定失手时不会暴露位置。",
}

feats["slasher"] = {
    id = "slasher",
    name = "劈砍者",
    nameEN = "Slasher",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。每回合一次造成挥砍伤害时，目标速度-10尺（直到下个回合开始）。打出挥砍伤害重击时，目标下个回合开始前发动的攻击检定具有劣势。",
}

feats["speedy"] = {
    id = "speedy",
    name = "快速移动",
    nameEN = "Speedy",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "DEX", "CON" }, value = 1 },
    description = "敏捷或体质+1（上限20）。速度+10尺。执行疾走动作时本回合困难地形不消耗额外移动力。对自己发动的借机攻击具有劣势。",
}

feats["spell_sniper"] = {
    id = "spell_sniper",
    name = "法术射手",
    nameEN = "Spell Sniper",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    prerequisite = "spellcasting",
    description = "智力、感知或魅力+1（上限20）。法术攻击检定忽略半身掩护和四分之三掩护。法术攻击检定不因5尺内存在敌人而承受劣势。施展射程至少10尺且需进行攻击检定的法术时，可使射程额外+60尺。",
}

feats["telekinetic"] = {
    id = "telekinetic",
    name = "念动力",
    nameEN = "Telekinetic",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    description = "智力、感知或魅力+1。你习得法师之手戏法(隐形版本)。你可以用附赠动作对30尺内生物进行推拉5尺的力量豁免检定。",
}

feats["telepathic"] = {
    id = "telepathic",
    name = "心灵感应",
    nameEN = "Telepathic",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    description = "智力、感知或魅力+1。你可以对60尺内的生物发送心灵消息(单向)。你可以无材料成分免费施放侦测思想(长休恢复)。",
}

feats["war_caster"] = {
    id = "war_caster",
    name = "战地施法者",
    nameEN = "War Caster",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "INT", "WIS", "CHA" }, value = 1 },
    prerequisite = "spellcasting",
    description = "智力、感知或魅力+1（上限20）。专注豁免检定具有优势。生物离开触及范围引发借机攻击时，可以反应改为施展1个以该生物为单一目标且施法时间为动作的法术。即使单手或双手持握武器或盾牌也可满足法术的姿势成分。",
}

feats["weapon_master"] = {
    id = "weapon_master",
    name = "武器大师",
    nameEN = "Weapon Master",
    type = "general",
    level = 4,
    abilityBonus = { choice = { "STR", "DEX" }, value = 1 },
    description = "力量或敏捷+1（上限20）。选择1种拥有熟练项的简易或军用武器，获得该武器的精通(Mastery)属性使用能力。每次长休后可更换为另一种符合条件的武器。",
}

-- =============================================================================
-- Helper functions
-- =============================================================================

--- 获取所有起源专长
---@return table[]
function feats.getOriginFeats()
    local result = {}
    for _, feat in pairs(feats) do
        if type(feat) == "table" and feat.type == "origin" then
            table.insert(result, feat)
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

--- 获取所有通用专长
---@return table[]
function feats.getGeneralFeats()
    local result = {}
    for _, feat in pairs(feats) do
        if type(feat) == "table" and feat.type == "general" then
            table.insert(result, feat)
        end
    end
    table.sort(result, function(a, b) return a.id < b.id end)
    return result
end

--- 根据ID获取专长数据
---@param id string
---@return table|nil
function feats.get(id)
    local f = feats[id]
    if type(f) == "table" and f.id then
        return f
    end
    return nil
end

--- 检查角色是否满足专长前置条件
---@param featId string
---@param charData table 角色数据 {abilities, armorProfs, hasSpellcasting, ...}
---@return boolean
---@return string|nil reason 不满足时的原因
function feats.checkPrerequisite(featId, charData)
    local feat = feats.get(featId)
    if not feat then return false, "专长不存在" end
    if not feat.prerequisite then return true end

    local prereq = feat.prerequisite
    if prereq == "spellcasting" then
        if not charData.hasSpellcasting then
            return false, "需要施法能力"
        end
    elseif prereq == "heavy_armor_proficiency" then
        if not charData.heavyArmorProf then
            return false, "需要重甲熟练"
        end
    elseif type(prereq) == "string" and prereq:find(">=") then
        -- Parse "STR >= 13 or DEX >= 13" style prerequisites
        local parts = {}
        for part in prereq:gmatch("[^or]+") do
            table.insert(parts, part:match("^%s*(.-)%s*$"))
        end
        local anyMet = false
        for _, part in ipairs(parts) do
            local attr, val = part:match("(%w+)%s*>=%s*(%d+)")
            if attr and val then
                local attrNames = { STR = 1, DEX = 2, CON = 3, INT = 4, WIS = 5, CHA = 6 }
                local idx = attrNames[attr]
                if idx and charData.abilities and charData.abilities[idx] >= tonumber(val) then
                    anyMet = true
                    break
                end
            end
        end
        if not anyMet then
            return false, prereq
        end
    end

    return true
end

return feats
