---============================================================
--- 角色数据定义
--- 数据驱动：修改此文件即可调整角色属性，无需改引擎代码
---
--- 字段说明：
---   name           - 角色名
---   team           - "player" | "enemy"
---   class          - 职业（用于 UI 显示和逻辑分支）
---   subclass       - 子职业
---   level          - 角色等级（0 = 怪物）
---   hpMax          - 最大生命值
---   ac             - 护甲等级
---   speed          - 移动速度（格，1格=5尺）
---   proficiencyBonus - 熟练加值
---   attributes     - {STR, DEX, CON, INT, WIS, CHA}
---   saveProficiencies - {[idx]=true} 索引对应属性（1=STR..6=CHA）
---   attackBonus    - 主要攻击加值
---   damageDice     - 主要伤害骰 {count, sides, bonus, type}
---   spellSlots     - {1环, 2环, ..., 9环} 各环法术位数量
---   spellSaveDC    - 法术豁免 DC
---   spellAttackMod - 法术攻击修正
---   spellcastingAbility - 施法关键属性 "INT"|"WIS"|"CHA"
---   knownSpells    - 已知/已准备法术ID列表（引用 spells.lua）
---   cantrips       - 戏法ID列表（引用 spells.lua）
---   covenSpells    - 集会法术ID列表（鬼婆专用）
---   aiStrategy     - AI 策略 ID（引用 ai_strategies.lua）
---   weaponId       - 主武器 ID（引用 weapons.lua）
---   features       - 特殊能力列表
---   tags           - 标签 {"humanoid", "fey", ...}
---   color          - UI 颜色标识
---   startX, startY - 默认出生位置（可被 encounters 覆盖）
---
--- 兼容 Entity.fromTemplate()：
---   name, team, hpMax, speed, attributes, ac,
---   proficiencyBonus, attackBonus, damageDice, spellSlots,
---   startX, startY
---============================================================

local characters = {}

-- ============================================================================
-- 玩家角色（Level 9）
-- ============================================================================

--------------------------------------------------------------
-- Elven - 防护法师 (Level 9 精灵法师)
--------------------------------------------------------------
characters["elven_wizard"] = {
    name = "Elven",
    team = "player",
    class = "Wizard",
    subclass = "Abjuration",
    level = 9,
    hpMax = 56,
    ac = 15,  -- 法师护甲(13) + DEX(2)
    speed = 6,
    proficiencyBonus = 4,
    attributes = { 8, 14, 14, 20, 12, 10 },
    -- 索引: 1=STR, 2=DEX, 3=CON, 4=INT, 5=WIS, 6=CHA
    saveProficiencies = { [4] = true, [5] = true },  -- INT, WIS
    spellcastingAbility = "INT",
    spellSaveDC = 17,    -- 8 + 4 + 5
    spellAttackMod = 9,  -- 4 + 5
    spellSlots = { 4, 3, 3, 3, 2, 0, 0, 0, 0 },

    attackBonus = 6,  -- DEX(2) + prof(4)
    damageDice = { count = 1, sides = 4, bonus = 2, type = "piercing" },  -- 匕首
    weaponId = "dagger",

    cantrips = { "fire_bolt" },
    knownSpells = {
        "shield", "mage_armor", "magic_missile",
        "misty_step", "scorching_ray",
        "counterspell", "dispel_magic", "fireball", "lightning_bolt",
        "banishment",
    },

    features = {
        {
            id = "arcane_ward",
            name = "奥术结界",
            type = "passive",
            wardMax = 18,  -- 2 * wizard level
            description = "施放防护系法术时恢复结界HP(=法术等级*2)",
        },
    },

    tags = { "humanoid", "elf" },
    color = "wizard",
    startX = 4, startY = 2,
}

--------------------------------------------------------------
-- Kael - 邪影术士 (Level 9 半精灵邪影术士)
--------------------------------------------------------------
characters["kael_warlock"] = {
    name = "Kael",
    team = "player",
    class = "Warlock",
    subclass = "Hexblade",
    level = 9,
    hpMax = 75,
    ac = 18,  -- 半板甲(15) + DEX(2, 上限) + 盾牌(+1)
    speed = 6,
    proficiencyBonus = 4,
    attributes = { 10, 14, 16, 10, 12, 20 },
    saveProficiencies = { [5] = true, [6] = true },  -- WIS, CHA
    spellcastingAbility = "CHA",
    spellSaveDC = 17,
    spellAttackMod = 9,
    -- 术士契约位: 2个5级位 → 在 spellSlots 中用 5 环位表示
    spellSlots = { 0, 0, 0, 0, 2, 0, 0, 0, 0 },
    pactSlotLevel = 5,  -- 契约位固定 5 级

    attackBonus = 9,  -- CHA(5) + prof(4) (Hex Warrior)
    damageDice = { count = 1, sides = 8, bonus = 5, type = "slashing" },  -- 契约长剑
    weaponId = "longsword",

    cantrips = { "eldritch_blast" },
    knownSpells = {
        "counterspell", "hex", "hold_monster",
    },

    features = {
        {
            id = "hexblade_curse",
            name = "邪术师诅咒",
            type = "hexblade_curse",
            actionType = "bonus",
            uses = 1, maxUses = 1,
            range = 6,  -- 30ft
            bonusDamage = 5,  -- 熟练加值
            critRange = 19,
            description = "+熟练加值伤害, 19-20暴击, 击杀回血",
        },
        {
            id = "thirsting_blade",
            name = "渴求之刃",
            type = "extra_attack",
            description = "每回合可进行两次契约武器攻击",
        },
    },

    tags = { "humanoid", "half-elf" },
    color = "warlock",
    startX = 6, startY = 1,
}

--------------------------------------------------------------
-- Sera - 知识牧师 (Level 9 人类牧师)
--------------------------------------------------------------
characters["sera_cleric"] = {
    name = "Sera",
    team = "player",
    class = "Cleric",
    subclass = "Knowledge",
    level = 9,
    hpMax = 72,
    ac = 20,  -- 板甲(18) + 盾牌(2)
    speed = 6,
    proficiencyBonus = 4,
    attributes = { 16, 10, 14, 14, 20, 10 },
    saveProficiencies = { [5] = true, [6] = true },  -- WIS, CHA
    spellcastingAbility = "WIS",
    spellSaveDC = 17,
    spellAttackMod = 9,
    spellSlots = { 4, 3, 3, 3, 2, 0, 0, 0, 0 },

    attackBonus = 7,  -- STR(3) + prof(4)
    damageDice = { count = 1, sides = 8, bonus = 3, type = "bludgeoning" },  -- 战锤
    weaponId = "mace",

    cantrips = { "sacred_flame", "toll_the_dead" },
    knownSpells = {
        "healing_word", "shield_of_faith", "bless", "guiding_bolt",
        "hold_person", "spirit_guardians", "dispel_magic",
        "banishment",
        "mass_cure_wounds",
    },

    features = {
        {
            id = "channel_divinity",
            name = "引导神力",
            type = "channel_divinity",
            uses = 2, maxUses = 2,
            description = "知识领域: 万事通/读心术",
        },
    },

    tags = { "humanoid", "human" },
    color = "cleric",
    startX = 5, startY = 3,
}

-- ============================================================================
-- 敌方角色 - 鬼婆集会
-- ============================================================================

--------------------------------------------------------------
-- Mogra - 绿鬼婆 (CR 3)
--------------------------------------------------------------
characters["mogra_green_hag"] = {
    name = "Mogra",
    team = "enemy",
    class = "GreenHag",
    cr = 3,
    level = 0,
    hpMax = 82,
    ac = 17,  -- 天生护甲
    speed = 6,
    proficiencyBonus = 2,
    attributes = { 18, 12, 16, 13, 14, 14 },
    saveProficiencies = {},
    spellcastingAbility = "CHA",
    spellSaveDC = 12,  -- 8 + 2(prof) + 2(CHA)
    spellAttackMod = 4,
    spellSlots = {},  -- 无普通法术位

    attackBonus = 6,  -- STR(4) + prof(2)
    damageDice = { count = 2, sides = 8, bonus = 4, type = "slashing" },  -- 利爪
    weaponId = "hag_claws",

    cantrips = { "vicious_mockery" },
    knownSpells = { "invisibility" },
    covenSpells = {
        "counterspell", "lightning_bolt", "bestow_curse",
    },

    -- 集会法术的 DC 使用集会 DC
    covenSpellDC = 14,

    features = {
        {
            id = "illusory_appearance",
            name = "幻象外形",
            type = "passive",
            description = "随意改变外表",
        },
        {
            id = "mimicry",
            name = "拟声",
            type = "passive",
            description = "模仿声音",
        },
        {
            id = "magic_resistance",
            name = "魔法抗性",
            type = "passive",
            description = "对法术的豁免检定具有优势",
        },
    },

    aiStrategy = "green_hag",
    tags = { "fey", "hag" },
    color = "green_hag",
    isHag = true,
    startX = 4, startY = 12,
}

--------------------------------------------------------------
-- Sallis - 海鬼婆 (CR 2)
--------------------------------------------------------------
characters["sallis_sea_hag"] = {
    name = "Sallis",
    team = "enemy",
    class = "SeaHag",
    cr = 2,
    level = 0,
    hpMax = 52,
    ac = 14,
    speed = 6,
    proficiencyBonus = 2,
    attributes = { 16, 13, 16, 12, 12, 13 },
    saveProficiencies = {},
    spellcastingAbility = "CHA",
    spellSaveDC = 11,  -- 8 + 2 + 1
    spellAttackMod = 3,
    spellSlots = {},

    attackBonus = 5,  -- STR(3) + prof(2)
    damageDice = { count = 2, sides = 6, bonus = 3, type = "slashing" },  -- 利爪
    weaponId = "hag_claws",

    cantrips = {},
    knownSpells = {},
    covenSpells = {
        "counterspell", "lightning_bolt", "bestow_curse", "ice_storm",
    },
    covenSpellDC = 14,

    features = {
        {
            id = "horrific_appearance",
            name = "恐惧外表",
            type = "horrific_appearance",
            uses = 1, maxUses = 1,
            range = 6,  -- 30ft
            saveDC = 11,
            saveType = "WIS",
            description = "30ft内所有敌人WIS DC11豁免, 失败恐惧1回合",
        },
        {
            id = "death_glare",
            name = "死亡凝视",
            type = "death_glare",
            range = 6,
            saveDC = 11,
            saveType = "WIS",
            requiresCondition = "frightened",
            description = "对已恐惧目标: WIS DC11, 失败0HP",
        },
        {
            id = "magic_resistance",
            name = "魔法抗性",
            type = "passive",
            description = "对法术的豁免检定具有优势",
        },
    },

    aiStrategy = "sea_hag",
    tags = { "fey", "hag" },
    color = "sea_hag",
    isHag = true,
    startX = 6, startY = 12,
}

--------------------------------------------------------------
-- Hesta - 夜鬼婆 (CR 5, 集会领袖)
--------------------------------------------------------------
characters["hesta_night_hag"] = {
    name = "Hesta",
    team = "enemy",
    class = "NightHag",
    cr = 5,
    level = 0,
    hpMax = 112,
    ac = 17,
    speed = 6,
    proficiencyBonus = 3,
    attributes = { 18, 15, 16, 16, 14, 16 },
    saveProficiencies = {},
    spellcastingAbility = "CHA",
    spellSaveDC = 14,  -- 8 + 3 + 3
    spellAttackMod = 6,
    spellSlots = {},

    attackBonus = 7,  -- STR(4) + prof(3)
    damageDice = { count = 2, sides = 8, bonus = 4, type = "slashing" },  -- 利爪
    weaponId = "hag_claws",

    cantrips = {},
    knownSpells = {
        "magic_missile",  -- 随意施放
        "plane_shift",
    },
    covenSpells = {
        "counterspell", "lightning_bolt", "bestow_curse",
    },
    covenSpellDC = 14,

    -- 天生施法次数限制
    innateSpellUses = {
        magic_missile = -1,   -- -1 = 随意施放
        plane_shift = 2,
    },

    features = {
        {
            id = "heartstone",
            name = "心石",
            type = "passive",
            description = "豁免优势, 灵界旅行",
        },
        {
            id = "change_shape",
            name = "变形",
            type = "passive",
            description = "可变形为中型人形生物",
        },
        {
            id = "magic_resistance",
            name = "魔法抗性",
            type = "passive",
            description = "对法术的豁免检定具有优势",
        },
    },

    aiStrategy = "night_hag",
    tags = { "fiend", "hag" },
    color = "night_hag",
    isHag = true,
    isCovenLeader = true,
    startX = 5, startY = 13,
}

-- ============================================================================
-- 1 级冒险者（地精遭遇战）
-- ============================================================================

--------------------------------------------------------------
-- Aldric - 1 级战士（防御风格）
-- 标准阵列分配: 16 STR, 14 CON, 13 DEX, 12 WIS, 10 INT, 8 CHA
-- 人类（+1 全属性 → 17,14,14,13,11,9 → 简化取标准值）
-- 装备: 锁子甲(16) + 盾牌(+2) = AC 18, 长剑
--------------------------------------------------------------
characters["aldric_fighter"] = {
    name = "Aldric",
    team = "player",
    class = "Fighter",
    subclass = "None",  -- 1 级无子职
    level = 1,
    hpMax = 12,  -- 10(d10) + 2(CON mod)
    ac = 18,     -- 锁子甲(16) + 盾牌(2)
    speed = 6,   -- 30ft
    proficiencyBonus = 2,
    attributes = { 16, 13, 14, 10, 12, 8 },
    -- STR 16(+3), DEX 13(+1), CON 14(+2), INT 10(0), WIS 12(+1), CHA 8(-1)
    saveProficiencies = { [1] = true, [3] = true },  -- STR, CON (战士)

    attackBonus = 5,   -- STR(3) + prof(2)
    damageDice = { count = 1, sides = 8, bonus = 3, type = "slashing" },  -- 长剑+STR
    weaponId = "longsword",

    -- 1 级战士无法术
    spellSlots = {},

    features = {
        {
            id = "fighting_style_defense",
            name = "战斗风格：防御",
            type = "passive",
            description = "穿戴护甲时 AC+1（已计入 AC）",
        },
        {
            id = "second_wind",
            name = "再振旗鼓",
            type = "second_wind",
            actionType = "bonus",
            uses = 1, maxUses = 1,
            healDice = { count = 1, sides = 10, bonus = 1 },  -- 1d10 + 战士等级
            description = "附赠动作恢复 1d10+1 HP（每短休息恢复）",
        },
    },

    aiStrategy = "melee_fighter",
    tags = { "humanoid", "human" },
    color = "fighter",
    startX = 3, startY = 2,
}

--------------------------------------------------------------
-- Mira - 1 级法师（通用）
-- 标准阵列分配: 16 INT, 14 DEX, 13 CON, 12 WIS, 10 CHA, 8 STR
-- 装备: 无甲, AC = 10+DEX(2)=12 (或法师护甲 13+2=15)
--------------------------------------------------------------
characters["mira_wizard"] = {
    name = "Mira",
    team = "player",
    class = "Wizard",
    subclass = "None",  -- 1 级无子职
    level = 1,
    hpMax = 8,   -- 6(d6) + 2(CON mod +1→简化+2)
    ac = 12,     -- 无甲: 10 + DEX(2)
    speed = 6,
    proficiencyBonus = 2,
    attributes = { 8, 14, 13, 16, 12, 10 },
    -- STR 8(-1), DEX 14(+2), CON 13(+1), INT 16(+3), WIS 12(+1), CHA 10(0)
    saveProficiencies = { [4] = true, [5] = true },  -- INT, WIS (法师)
    spellcastingAbility = "INT",
    spellSaveDC = 13,    -- 8 + 2(prof) + 3(INT)
    spellAttackMod = 5,  -- 2(prof) + 3(INT)
    spellSlots = { 2, 0, 0, 0, 0, 0, 0, 0, 0 },  -- 1 级: 2 个 1 环位

    attackBonus = 4,  -- DEX(2) + prof(2)
    damageDice = { count = 1, sides = 4, bonus = 2, type = "piercing" },  -- 匕首+DEX
    weaponId = "dagger",

    cantrips = { "fire_bolt_lv1", "ray_of_frost" },
    knownSpells = {
        "magic_missile", "mage_armor", "shield",
        "burning_hands", "sleep",
        -- 法术书有 6 个 1 环，但准备数 = INT mod + 等级 = 3+1 = 4
        -- 这里列出准备的法术
    },

    features = {
        {
            id = "arcane_recovery",
            name = "奥术恢复",
            type = "arcane_recovery",
            maxSlotLevel = 1,  -- 恢复的法术位等级上限 = ceil(level/2)
            totalLevels = 1,   -- 可恢复的法术位等级总和 = ceil(level/2)
            description = "短休息时恢复 1 个 1 环法术位",
        },
    },

    aiStrategy = "ranged_caster",
    tags = { "humanoid", "human" },
    color = "wizard",
    startX = 5, startY = 2,
}

-- ============================================================================
-- 敌方角色 - 地精 (CR 1/4)
-- MM p.166, 标准地精数据
-- ============================================================================

--------------------------------------------------------------
-- 地精通用模板
-- AC 15 (皮甲+盾牌), HP 7 (2d6), 速度 30ft
-- STR 8, DEX 14, CON 10, INT 10, WIS 8, CHA 8
-- 灵巧脱身(bonus action Disengage/Hide)
-- 弯刀: +4 攻击, 1d6+2 挥砍
-- 短弓: +4 攻击, 1d6+2 穿刺, 80/320ft
--------------------------------------------------------------

characters["goblin_1"] = {
    name = "地精斥候",
    team = "enemy",
    class = "Goblin",
    cr = 0.25,
    level = 0,
    hpMax = 7,    -- 2d6
    ac = 15,      -- 皮甲(11+DEX 2=13) + 盾牌(2)
    speed = 6,    -- 30ft
    proficiencyBonus = 2,
    attributes = { 8, 14, 10, 10, 8, 8 },
    -- STR 8(-1), DEX 14(+2), CON 10(0), INT 10(0), WIS 8(-1), CHA 8(-1)
    saveProficiencies = {},

    attackBonus = 4,   -- DEX(2) + prof(2)
    damageDice = { count = 1, sides = 6, bonus = 2, type = "slashing" },  -- 弯刀
    weaponId = "scimitar",

    spellSlots = {},

    features = {
        {
            id = "nimble_escape",
            name = "灵巧脱身",
            type = "passive",
            description = "可用附赠动作进行脱离或躲藏",
        },
    },

    aiStrategy = "goblin",
    tags = { "humanoid", "goblinoid" },
    color = "goblin",
    startX = 3, startY = 8,
}

characters["goblin_2"] = {
    name = "地精弓手",
    team = "enemy",
    class = "Goblin",
    cr = 0.25,
    level = 0,
    hpMax = 7,
    ac = 15,
    speed = 6,
    proficiencyBonus = 2,
    attributes = { 8, 14, 10, 10, 8, 8 },
    saveProficiencies = {},

    attackBonus = 4,
    damageDice = { count = 1, sides = 6, bonus = 2, type = "piercing" },  -- 短弓
    weaponId = "shortbow",

    spellSlots = {},

    features = {
        {
            id = "nimble_escape",
            name = "灵巧脱身",
            type = "passive",
            description = "可用附赠动作进行脱离或躲藏",
        },
    },

    aiStrategy = "goblin_archer",
    tags = { "humanoid", "goblinoid" },
    color = "goblin",
    startX = 5, startY = 9,
}

characters["goblin_3"] = {
    name = "地精头目",
    team = "enemy",
    class = "Goblin",
    cr = 1,
    level = 0,
    hpMax = 10,   -- 头目略强
    ac = 15,
    speed = 6,
    proficiencyBonus = 2,
    attributes = { 10, 14, 10, 10, 8, 10 },  -- 头目 STR/CHA 略高
    saveProficiencies = {},

    attackBonus = 4,
    damageDice = { count = 1, sides = 6, bonus = 2, type = "slashing" },
    weaponId = "scimitar",

    spellSlots = {},

    features = {
        {
            id = "nimble_escape",
            name = "灵巧脱身",
            type = "passive",
            description = "可用附赠动作进行脱离或躲藏",
        },
        {
            id = "redirect_attack",
            name = "转移攻击",
            type = "reaction",
            description = "被攻击时可将攻击转移给相邻地精（每轮1次）",
            uses = 1, maxUses = 1,
        },
    },

    aiStrategy = "goblin",
    tags = { "humanoid", "goblinoid" },
    color = "goblin_boss",
    startX = 4, startY = 10,
}

--------------------------------------------------------------
-- goblin_warrior - 地精增援战士（第二波用）
-- 比普通地精稍强，双刀流攻击，出现于伏击第二波
--------------------------------------------------------------
characters["goblin_warrior"] = {
    name = "地精增援",
    team = "enemy",
    class = "Goblin",
    cr = 0.25,
    level = 0,
    hpMax = 9,
    ac = 14,
    speed = 6,
    proficiencyBonus = 2,
    attributes = { 10, 14, 10, 10, 8, 8 },
    saveProficiencies = {},

    attackBonus = 4,
    damageDice = { count = 1, sides = 6, bonus = 2, type = "slashing" },
    weaponId = "scimitar",

    spellSlots = {},

    features = {
        {
            id = "nimble_escape",
            name = "灵巧脱身",
            type = "passive",
            description = "可用附赠动作进行脱离或躲藏",
        },
    },

    aiStrategy = "goblin",
    tags = { "humanoid", "goblinoid" },
    color = "goblin",
    startX = 4, startY = 9,
}

return characters
