-- ============================================================================
-- Characters.lua — 6 角色工厂 + 法术数据库 (Level 9 鬼婆集会版)
-- ============================================================================

local DnD = require "DnDRules"

local Chars = {}

-- ============================================================================
-- 玩家角色
-- ============================================================================

---创建防护法师 Elven (Level 9 精灵法师)
---@return table
function Chars.CreateWizardElven()
    return {
        name = "Elven",
        class = "Wizard",
        subclass = "Abjuration",
        level = 9,
        str = 8,  dex = 14, con = 14,
        int = 20, wis = 12, cha = 10,
        strMod = -1, dexMod = 2, conMod = 2,
        intMod = 5,  wisMod = 1, chaMod = 0,
        proficiencyBonus = 4,
        saveProficiencies = { int = true, wis = true },
        spellcastingAbility = "int",
        spellSaveDC = 17,    -- 8 + 4 + 5
        spellAttackMod = 9,  -- 4 + 5
        maxHP = 56,
        currentHP = 56,
        ac = 15,  -- 法师护甲(13) + DEX(2)
        speed = 6, -- 30ft
        initiative = 0,
        -- 奥术结界
        arcaneWard = 18,     -- 2 * wizard level
        arcaneWardMax = 18,
        -- 法术位 (9级法师: 4/3/3/3/2)
        spellSlots = DnD.CreateSpellSlots({4, 3, 3, 3, 2}),
        -- 武器
        weapons = {
            {
                name = "匕首",
                attackMod = 6, -- DEX(2) + 熟练(4)
                damageDice = 4, damageCount = 1, damageMod = 2,
                damageType = "穿刺",
                range = 1, rangeMax = 4,
                properties = "灵巧, 投掷",
            },
        },
        -- 戏法
        cantrips = {
            {
                name = "火焰箭",
                type = "ranged_attack",
                attackMod = 9,
                damageDice = 10, damageCount = 2, damageMod = 0,
                damageType = "火焰",
                range = 24, -- 120ft
                effect = "远程法术攻击",
            },
            {
                name = "冰霜射线",
                type = "ranged_attack",
                attackMod = 9,
                damageDice = 8, damageCount = 2, damageMod = 0,
                damageType = "寒冷",
                range = 12, -- 60ft
                effect = "命中后目标速度-10ft",
                debuff = "slow",
            },
            {
                name = "小幻术",
                type = "utility",
                range = 6,
                effect = "创造声音或图像的幻象",
            },
        },
        -- 已准备法术
        spells = {
            -- 1级
            {
                name = "护盾术",
                level = 1, type = "reaction",
                effect = "反应, +5 AC 持续到下一回合开始",
                isReaction = true,
                acBonus = 5,
            },
            {
                name = "吸收元素",
                level = 1, type = "reaction",
                effect = "反应, 获得伤害抗性",
                isReaction = true,
            },
            {
                name = "魔法飞弹",
                level = 1, type = "auto_hit",
                missiles = 3, upcastMissiles = 1,
                damageDice = 4, damageCount = 1, damageMod = 1,
                damageType = "力场",
                range = 24,
                effect = "3颗飞弹自动命中, 升环每级+1颗",
            },
            {
                name = "法师护甲",
                level = 1, type = "buff",
                range = 1, -- Touch
                effect = "AC变为13+DEX, 8小时",
                concentration = false,
            },
            -- 2级
            {
                name = "镜影术",
                level = 2, type = "buff",
                range = 0, -- Self
                effect = "创造3个幻影分身, 被攻击时可替代",
                mirrorImages = 3,
            },
            {
                name = "迷踪步",
                level = 2, type = "utility",
                isBonusAction = true,
                range = 0, -- Self
                effect = "奖励动作, 传送30ft到可见空位",
                teleportRange = 6,
            },
            {
                name = "灼热射线",
                level = 2, type = "multi_attack",
                beams = 3, upcastBeams = 1,
                attackMod = 9,
                damageDice = 6, damageCount = 2, damageMod = 0,
                damageType = "火焰",
                range = 24,
                effect = "3束射线, 可分配目标",
            },
            -- 3级
            {
                name = "法术反制",
                level = 3, type = "reaction",
                isReaction = true, isCounterspell = true,
                range = 12, -- 60ft
                effect = "反应, 反制60ft内正在施放的法术",
            },
            {
                name = "解除魔法",
                level = 3, type = "utility",
                range = 24,
                effect = "自动终结3级或更低法术效果",
            },
            {
                name = "火球术",
                level = 3, type = "aoe_save",
                saveType = "dex", saveDC = 17,
                halfOnSave = true,
                damageDice = 6, damageCount = 8, damageMod = 0,
                upcastDice = 1,
                damageType = "火焰",
                range = 30, aoeRadius = 4, -- 20ft半径
                effect = "20ft半径火球, DEX豁免半伤",
            },
            {
                name = "闪电箭",
                level = 3, type = "aoe_save",
                saveType = "dex", saveDC = 17,
                halfOnSave = true,
                damageDice = 6, damageCount = 8, damageMod = 0,
                upcastDice = 1,
                damageType = "闪电",
                range = 20, aoeShape = "line",
                effect = "100ft直线, DEX豁免半伤",
            },
            -- 4级
            {
                name = "蛛网术",
                level = 2, type = "aoe_save",
                saveType = "dex", saveDC = 17,
                damageType = "",
                range = 12, aoeRadius = 4, -- 20ft立方
                concentration = true,
                effect = "20ft立方蛛网, DEX豁免失败束缚, 每回合末重复豁免",
                applyStatus = "restrained",
                statusDuration = 10,
            },
            {
                name = "放逐术",
                level = 4, type = "save",
                saveType = "cha", saveDC = 17,
                damageType = "",
                range = 12, -- 60ft
                effect = "CHA豁免失败则被放逐到半位面, 丧失行动, 持续专注",
                concentration = true,
                applyStatus = "banished",
            },
            {
                name = "变形术",
                level = 4, type = "save",
                saveType = "wis", saveDC = 17,
                damageType = "",
                range = 12, -- 60ft
                concentration = true,
                effect = "WIS豁免, 失败变为无害野兽",
                applyStatus = "polymorphed",
            },
            {
                name = "火墙术",
                level = 4, type = "aoe_save",
                saveType = "dex", saveDC = 17,
                halfOnSave = true,
                damageDice = 8, damageCount = 5, damageMod = 0,
                damageType = "火焰",
                range = 24, aoeRadius = 4,
                concentration = true,
                effect = "60ft长火墙, 穿过或靠近5d8火焰, DEX半伤",
            },
            -- 5环
            {
                name = "力墙术",
                level = 5, type = "utility",
                range = 24, -- 120ft
                concentration = true,
                effect = "不可见的力场墙壁, 分割战场, 无法穿越/伤害",
                applyStatus = "wall_of_force",
                statusDuration = 10,
            },
        },
        features = {
            {
                name = "奥术结界",
                type = "passive",
                description = "施放防护系法术时恢复结界HP(=法术等级*2)",
            },
        },
        team = "player",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "wizard",
        statusEffects = {},
    }
end

---创建邪影术士 Kael (Level 9 半精灵邪影术士)
---@return table
function Chars.CreateWarlockKael()
    return {
        name = "Kael",
        class = "Warlock",
        subclass = "Hexblade",
        level = 9,
        str = 10, dex = 14, con = 16,
        int = 10, wis = 12, cha = 20,
        strMod = 0, dexMod = 2, conMod = 3,
        intMod = 0, wisMod = 1, chaMod = 5,
        proficiencyBonus = 4,
        saveProficiencies = { wis = true, cha = true },
        spellcastingAbility = "cha",
        spellSaveDC = 17,
        spellAttackMod = 9,
        maxHP = 75,
        currentHP = 75,
        ac = 18, -- 半板甲(15) + DEX(2, 上限) + 盾牌(+1 hex warrior)
        speed = 6,
        initiative = 0,
        -- 契约魔法: 2个5级位
        pactSlots = { cur = 2, max = 2, level = 5 },
        spellSlots = {}, -- 术士无普通法术位
        -- 邪术师诅咒状态
        hexCursedTarget = nil,
        hexCurseBonusDamage = 5, -- 熟练加值
        hexCurseCritRange = 19,  -- 19-20暴击
        -- 武器 (契约武器)
        weapons = {
            {
                name = "契约长剑",
                attackMod = 9, -- CHA(5) + 熟练(4)
                damageDice = 8, damageCount = 1, damageMod = 5,
                damageType = "挥砍",
                range = 1,
                properties = "Hex Warrior (CHA攻击)",
            },
        },
        cantrips = {
            {
                name = "魔能爆",
                type = "multi_attack",
                beams = 2,
                attackMod = 9,
                damageDice = 10, damageCount = 1, damageMod = 5, -- 痛苦之刃
                damageType = "力场",
                range = 24,
                effect = "2束, 每束1d10+5, 命中推后10ft",
                pushDistance = 2, -- 10ft
            },
            {
                name = "小幻术",
                type = "utility",
                range = 6,
                effect = "创造声音或图像的幻象",
            },
        },
        spells = {
            -- 术士已知法术 (用契约位施放, 固定5级)
            {
                name = "法术反制",
                level = 3, type = "reaction",
                isReaction = true, isCounterspell = true,
                range = 12,
                effect = "反应, 反制60ft内正在施放的法术",
            },
            {
                name = "飞行术",
                level = 3, type = "buff",
                range = 1, -- Touch
                effect = "飞行速度60ft, 专注10分钟",
                concentration = true,
            },
            {
                name = "突触静电",
                level = 5, type = "aoe_save",
                saveType = "int", saveDC = 17,
                halfOnSave = true,
                damageDice = 6, damageCount = 8, damageMod = 0,
                damageType = "心灵",
                range = 24, aoeRadius = 4,
                effect = "INT豁免, 失败-1d6攻击/能力检定, 5回合",
                applyStatus = "synaptic_static",
            },
            {
                name = "怪物定身术",
                level = 5, type = "save",
                saveType = "wis", saveDC = 17,
                damageType = "",
                range = 18, -- 90ft
                effect = "WIS豁免失败则麻痹, 每回合末重新豁免",
                concentration = true,
                applyStatus = "paralyzed",
            },
            {
                name = "妖术",
                level = 1, type = "buff",
                range = 18, -- 90ft
                isBonusAction = true,
                concentration = true,
                effect = "标记目标, 每次命中+1d6黯蚀伤害",
                bonusDamagePerHit = 6,
                applyStatus = "hexed",
            },
        },
        features = {
            {
                name = "邪术师诅咒",
                type = "hexblade_curse",
                actionType = "bonus",
                uses = 1, maxUses = 1,
                range = 6, -- 30ft
                effect = "+熟练加值伤害, 19-20暴击, 击杀回血",
            },
            {
                name = "渴求之刃",
                type = "extra_attack",
                effect = "每回合可进行两次契约武器攻击",
            },
        },
        team = "player",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "warlock",
        statusEffects = {},
    }
end

---创建知识牧师 Sera (Level 9 人类牧师)
---@return table
function Chars.CreateClericSera()
    return {
        name = "Sera",
        class = "Cleric",
        subclass = "Knowledge",
        level = 9,
        str = 16, dex = 10, con = 14,
        int = 14, wis = 20, cha = 10,
        strMod = 3, dexMod = 0, conMod = 2,
        intMod = 2, wisMod = 5, chaMod = 0,
        proficiencyBonus = 4,
        saveProficiencies = { wis = true, cha = true },
        spellcastingAbility = "wis",
        spellSaveDC = 17,
        spellAttackMod = 9,
        maxHP = 72,
        currentHP = 72,
        ac = 20, -- 板甲(18) + 盾牌(2)
        speed = 6,
        initiative = 0,
        spellSlots = DnD.CreateSpellSlots({4, 3, 3, 3, 2}),
        weapons = {
            {
                name = "战锤",
                attackMod = 7, -- STR(3) + 熟练(4)
                damageDice = 8, damageCount = 1, damageMod = 3,
                damageType = "钝击",
                range = 1,
                properties = "多用",
            },
        },
        cantrips = {
            {
                name = "神圣火焰",
                type = "save",
                saveType = "dex", saveDC = 17,
                damageDice = 8, damageCount = 2, damageMod = 0,
                damageType = "光耀",
                range = 12, -- 60ft
                effect = "DEX豁免, 无掩体优势",
            },
            {
                name = "亡者丧钟",
                type = "save",
                saveType = "wis", saveDC = 17,
                damageDice = 8, damageCount = 2, damageMod = 0, -- 受伤目标2d12
                damageType = "黯蚀",
                range = 12,
                effect = "WIS豁免, 受伤目标伤害提升为2d12",
                enhancedDice = 12, -- 对受伤目标使用d12
            },
            {
                name = "神导术",
                type = "buff",
                range = 2,
                effect = "目标下一次能力检定+1d4",
                concentration = true,
            },
        },
        spells = {
            -- 1级
            {
                name = "治疗之语",
                level = 1, type = "heal",
                isBonusAction = true,
                healDice = 4, healCount = 1, healMod = 5,
                range = 12, -- 60ft
                effect = "奖励动作, 1d4+5治疗, 60ft距离",
                upcastHeal = 1, -- 每升一级多1d4
            },
            {
                name = "信仰护盾",
                level = 1, type = "buff",
                range = 12, -- 60ft
                isBonusAction = true,
                concentration = true,
                effect = "奖励动作, 目标+2 AC, 专注10分钟",
                acBonus = 2,
                applyStatus = "shield_of_faith",
            },
            {
                name = "祝福术",
                level = 1, type = "buff",
                range = 6, -- 30ft
                concentration = true,
                maxTargets = 3,
                effect = "最多3个目标攻击和豁免+1d4, 专注",
                applyStatus = "blessed",
            },
            {
                name = "指引箭矢",
                level = 1, type = "ranged_attack",
                attackMod = 9,
                damageDice = 6, damageCount = 4, damageMod = 0,
                damageType = "光耀",
                range = 24,
                effect = "命中后下一次攻击该目标获得优势",
                applyStatus = "guiding_bolt",
            },
            -- 2级
            {
                name = "灵体武器",
                level = 2, type = "buff",
                range = 12, -- 60ft
                isBonusAction = true,
                effect = "奖励动作召唤, 每回合奖励动作攻击1d8+5力场",
                concentration = false,
                summonAttack = { damageDice = 8, damageCount = 1, damageMod = 5, damageType = "力场", range = 1 },
            },
            {
                name = "人类定身术",
                level = 2, type = "save",
                saveType = "wis", saveDC = 17,
                damageType = "",
                range = 12, -- 60ft
                concentration = true,
                effect = "WIS豁免失败麻痹, 每回合末重新豁免 (仅人形)",
                applyStatus = "paralyzed",
            },
            {
                name = "沉默术",
                level = 2, type = "utility",
                range = 24, aoeRadius = 4, -- 20ft半径
                concentration = true,
                effect = "20ft半径沉默区域, 区域内无法施法(含语言成分)",
                aoeShape = "circle",
                applyStatus = "silence_zone",
            },
            {
                name = "援助术",
                level = 2, type = "buff",
                range = 6, -- 30ft
                maxTargets = 3,
                effect = "最多3个目标HP上限+5, 当前HP+5, 持续8小时",
                hpBonus = 5,
                applyStatus = "aided",
            },
            -- 3级
            {
                name = "法术反制",
                level = 3, type = "reaction",
                isReaction = true, isCounterspell = true,
                range = 12,
                effect = "反应, 反制60ft内正在施放的法术",
            },
            {
                name = "灵体守卫",
                level = 3, type = "buff",
                range = 0, -- Self
                concentration = true,
                damageDice = 8, damageCount = 3, damageMod = 0,
                damageType = "光耀",
                saveType = "wis", saveDC = 17,
                halfOnSave = true,
                aoeRadius = 3, -- 15ft半径光环
                effect = "15ft光环, 敌人首次进入或开始回合时3d8光耀, WIS半伤",
                applyStatus = "spirit_guardians",
            },
            {
                name = "解除魔法",
                level = 3, type = "utility",
                range = 24,
                effect = "自动终结3级或更低法术效果",
            },
            {
                name = "复生术",
                level = 3, type = "heal",
                range = 1,
                effect = "复活1分钟内死亡的生物, 1HP",
                healAmount = 1,
            },
            -- 4级
            {
                name = "放逐术",
                level = 4, type = "save",
                saveType = "cha", saveDC = 17,
                damageType = "",
                range = 12, -- 60ft
                concentration = true,
                effect = "CHA豁免失败被放逐, 丧失行动",
                applyStatus = "banished",
            },
            {
                name = "自由行动",
                level = 4, type = "buff",
                range = 1, -- Touch
                effect = "目标免疫麻痹和束缚, 困难地形不影响移动, 持续1小时",
                applyStatus = "freedom_of_movement",
            },
            -- 5级
            {
                name = "焰击术",
                level = 5, type = "aoe_save",
                saveType = "dex", saveDC = 17,
                halfOnSave = true,
                damageDice = 6, damageCount = 4, damageMod = 0,
                damageType = "火焰",
                bonusDamageDice = 6, bonusDamageCount = 4,
                bonusDamageType = "光耀",
                range = 12, aoeRadius = 2, -- 10ft圆柱
                effect = "10ft半径60ft高圆柱, 4d6火焰+4d6光耀, DEX半伤",
            },
            {
                name = "群体治愈真言",
                level = 5, type = "heal",
                healDice = 8, healCount = 3, healMod = 5,
                range = 12, -- 60ft
                maxTargets = 6,
                effect = "30ft内最多6个目标, 每人3d8+5治疗",
            },
        },
        features = {
            {
                name = "引导神力",
                type = "channel_divinity",
                uses = 2, maxUses = 2,
                effect = "知识领域: 万事通/读心术",
            },
        },
        team = "player",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "cleric",
        statusEffects = {},
    }
end

-- ============================================================================
-- 鬼婆
-- ============================================================================

---创建绿鬼婆 Mogra (CR 3)
---@return table
function Chars.CreateGreenHagMogra()
    return {
        name = "Mogra",
        class = "GreenHag",
        cr = 3,
        level = 0,
        str = 18, dex = 12, con = 16,
        int = 13, wis = 14, cha = 14,
        strMod = 4, dexMod = 1, conMod = 3,
        intMod = 1, wisMod = 2, chaMod = 2,
        proficiencyBonus = 2,
        saveProficiencies = {},
        spellcastingAbility = "cha",
        magicResistance = true,
        maxHP = 82,
        currentHP = 82,
        ac = 17, -- 天生护甲
        speed = 6,
        initiative = 0,
        spellSlots = {},
        weapons = {
            {
                name = "利爪",
                attackMod = 6, -- STR(4) + 熟练(2)
                damageDice = 8, damageCount = 2, damageMod = 4,
                damageType = "挥砍",
                range = 1,
                properties = "天生武器",
            },
        },
        cantrips = {
            {
                name = "舞光术",
                type = "utility",
                range = 24,
                effect = "创造浮光",
            },
            {
                name = "恶毒嘲讽",
                type = "save",
                saveType = "wis", saveDC = 12, -- 8+2+2
                damageDice = 6, damageCount = 2, damageMod = 0,
                damageType = "心灵",
                range = 12,
                effect = "WIS豁免, 失败攻击劣势",
                applyStatus = "vicious_mockery",
            },
        },
        spells = {
            {
                name = "隐身术",
                level = 2, type = "buff",
                range = 1, -- Touch
                effect = "变为隐身直到攻击或施法",
                uses = 1, maxUses = 1,
                concentration = true,
                applyStatus = "invisible",
            },
        },
        -- 集会法术 (仅在集会活跃时可用)
        covenSpells = {
            {
                name = "法术反制",
                level = 3, type = "reaction",
                isReaction = true, isCounterspell = true,
                range = 12,
                effect = "反应, 反制60ft内正在施放的法术",
            },
            {
                name = "闪电箭",
                level = 3, type = "aoe_save",
                saveType = "dex", saveDC = 14, -- 8+2+4(集会DC)
                halfOnSave = true,
                damageDice = 6, damageCount = 8, damageMod = 0,
                damageType = "闪电",
                range = 20, aoeShape = "line",
                effect = "100ft直线闪电",
            },
            {
                name = "降咒",
                level = 3, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                range = 1, -- Touch
                concentration = true,
                effect = "WIS豁免, 攻击和豁免劣势",
                applyStatus = "bestow_curse",
            },
            {
                name = "变形术",
                level = 4, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                range = 12, -- 60ft
                concentration = true,
                effect = "WIS豁免, 变为野兽",
                applyStatus = "polymorphed",
            },
            {
                name = "幻影杀手",
                level = 4, type = "save",
                saveType = "wis", saveDC = 14,
                damageDice = 10, damageCount = 4, damageMod = 0,
                damageType = "心灵",
                range = 24, -- 120ft
                concentration = true,
                effect = "WIS豁免, 失败恐惧+每回合4d10",
                applyStatus = "phantasmal_killer",
            },
            {
                name = "邪眼术",
                level = 5, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                concentration = true,
                range = 12,
                effect = "每回合选择: 沉睡/恐慌/病弱",
                applyStatus = "eyebite",
            },
            {
                name = "解除魔法",
                level = 3, type = "utility",
                range = 24, -- 120ft
                effect = "自动解除3环及以下法术, 高环需要DC=10+法术环级的属性检定",
                dispelLevel = 3,
            },
        },
        features = {
            {
                name = "幻象外形",
                type = "passive",
                effect = "随意改变外表",
            },
            {
                name = "拟声",
                type = "passive",
                effect = "模仿声音",
            },
        },
        team = "enemy",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "green_hag",
        statusEffects = {},
        isHag = true,
    }
end

---创建海鬼婆 Sallis (CR 2)
---@return table
function Chars.CreateSeaHagSallis()
    return {
        name = "Sallis",
        class = "SeaHag",
        cr = 2,
        level = 0,
        str = 16, dex = 13, con = 16,
        int = 12, wis = 12, cha = 13,
        strMod = 3, dexMod = 1, conMod = 3,
        intMod = 1, wisMod = 1, chaMod = 1,
        proficiencyBonus = 2,
        saveProficiencies = {},
        spellcastingAbility = "cha",
        magicResistance = true,
        maxHP = 52,
        currentHP = 52,
        ac = 14,
        speed = 6, swimSpeed = 8, -- 40ft游泳
        initiative = 0,
        spellSlots = {},
        weapons = {
            {
                name = "利爪",
                attackMod = 5,
                damageDice = 6, damageCount = 2, damageMod = 3,
                damageType = "挥砍",
                range = 1,
                properties = "天生武器",
            },
        },
        cantrips = {},
        spells = {},
        covenSpells = {
            {
                name = "法术反制",
                level = 3, type = "reaction",
                isReaction = true, isCounterspell = true,
                range = 12,
                effect = "反应, 反制60ft内正在施放的法术",
            },
            {
                name = "闪电箭",
                level = 3, type = "aoe_save",
                saveType = "dex", saveDC = 14,
                halfOnSave = true,
                damageDice = 6, damageCount = 8, damageMod = 0,
                damageType = "闪电",
                range = 20, aoeShape = "line",
                effect = "100ft直线闪电",
            },
            {
                name = "降咒",
                level = 3, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                range = 1, -- Touch
                concentration = true,
                effect = "WIS豁免, 攻击和豁免劣势",
                applyStatus = "bestow_curse",
            },
            {
                name = "变形术",
                level = 4, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                range = 12, -- 60ft
                concentration = true,
                effect = "WIS豁免, 变为野兽",
                applyStatus = "polymorphed",
            },
            {
                name = "冰风暴",
                level = 4, type = "aoe_save",
                saveType = "dex", saveDC = 14,
                halfOnSave = true,
                damageDice = 8, damageCount = 2, damageMod = 0,
                damageType = "钝击",
                bonusDamageDice = 6, bonusDamageCount = 4,
                bonusDamageType = "寒冷",
                range = 60, aoeRadius = 4, -- 20ft半径
                effect = "20ft半径, 2d8钝击+4d6寒冷, DEX半伤, 困难地形1轮",
                createsDifficultTerrain = true,
            },
            {
                name = "邪眼术",
                level = 5, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                concentration = true,
                range = 12,
                effect = "每回合选择: 沉睡/恐慌/病弱",
                applyStatus = "eyebite",
            },
        },
        features = {
            {
                name = "恐惧外表",
                type = "horrific_appearance",
                uses = 1, maxUses = 1,
                range = 6, -- 30ft
                saveDC = 11,
                saveType = "wis",
                effect = "30ft内所有人WIS DC11豁免, 失败恐惧1回合",
                applyStatus = "frightened",
            },
            {
                name = "死亡凝视",
                type = "death_glare",
                uses = 99, maxUses = 99,
                range = 6,
                saveDC = 11,
                saveType = "wis",
                effect = "对一个已恐惧目标: WIS DC11, 失败0HP",
                requiresFrightened = true,
            },
        },
        team = "enemy",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "sea_hag",
        statusEffects = {},
        isHag = true,
    }
end

---创建夜鬼婆 Hesta (CR 5, 集会领袖)
---@return table
function Chars.CreateNightHagHesta()
    return {
        name = "Hesta",
        class = "NightHag",
        cr = 5,
        level = 0,
        str = 18, dex = 15, con = 16,
        int = 16, wis = 14, cha = 16,
        strMod = 4, dexMod = 2, conMod = 3,
        intMod = 3, wisMod = 2, chaMod = 3,
        proficiencyBonus = 3,
        saveProficiencies = {},
        spellcastingAbility = "cha",
        magicResistance = true,
        maxHP = 112,
        currentHP = 112,
        ac = 17,
        speed = 6,
        initiative = 0,
        spellSlots = {},
        weapons = {
            {
                name = "利爪",
                attackMod = 7, -- STR(4) + 熟练(3)
                damageDice = 8, damageCount = 2, damageMod = 4,
                damageType = "挥砍",
                range = 1,
                properties = "天生武器, 可附加诅咒",
            },
        },
        cantrips = {},
        -- 天生施法
        spells = {
            {
                name = "魔法飞弹",
                level = 0, -- 随意施放，不消耗法术位
                type = "auto_hit",
                missiles = 3,
                damageDice = 4, damageCount = 1, damageMod = 1,
                damageType = "力场",
                range = 24,
                effect = "随意施放, 自动命中",
                atWill = true,
            },
            {
                name = "衰弱射线",
                level = 2, type = "ranged_attack",
                attackMod = 6,
                damageType = "",
                range = 12,
                effect = "命中后目标武器伤害减半, 每回合末CON DC14豁免",
                uses = 2, maxUses = 2,
                applyStatus = "ray_of_enfeeblement",
                concentration = true,
            },
            {
                name = "催眠术",
                level = 1, type = "utility",
                effect = "5d8 HP的生物陷入睡眠",
                uses = 2, maxUses = 2,
                hpPool = 40, -- 5d8 ≈ 22, 但高级施法
            },
            {
                name = "位面转移",
                level = 7, type = "utility",
                effect = "自身传送到灵界(逃跑)",
                uses = 2, maxUses = 2,
                selfOnly = true,
            },
        },
        covenSpells = {
            {
                name = "法术反制",
                level = 3, type = "reaction",
                isReaction = true, isCounterspell = true,
                range = 12,
                effect = "反应, 反制60ft内正在施放的法术",
            },
            {
                name = "闪电箭",
                level = 3, type = "aoe_save",
                saveType = "dex", saveDC = 14,
                halfOnSave = true,
                damageDice = 6, damageCount = 8, damageMod = 0,
                damageType = "闪电",
                range = 20, aoeShape = "line",
                effect = "100ft直线闪电",
            },
            {
                name = "降咒",
                level = 3, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                range = 1, -- Touch
                concentration = true,
                effect = "WIS豁免, 攻击和豁免劣势",
                applyStatus = "bestow_curse",
            },
            {
                name = "变形术",
                level = 4, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                range = 12, -- 60ft
                concentration = true,
                effect = "WIS豁免, 变为野兽",
                applyStatus = "polymorphed",
            },
            {
                name = "幻影杀手",
                level = 4, type = "save",
                saveType = "wis", saveDC = 14,
                damageDice = 10, damageCount = 4, damageMod = 0,
                damageType = "心灵",
                range = 24, -- 120ft
                concentration = true,
                effect = "WIS豁免, 失败恐惧+每回合4d10",
                applyStatus = "phantasmal_killer",
            },
            {
                name = "邪眼术",
                level = 5, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                concentration = true,
                range = 12,
                effect = "每回合选择: 沉睡/恐慌/病弱",
                applyStatus = "eyebite",
            },
            {
                name = "力墙术",
                level = 5, type = "utility",
                range = 24, -- 120ft
                concentration = true,
                effect = "不可见的力场墙壁, 分割战场, 免疫一切伤害, 持续10分钟",
                wallLength = 6, -- 6格长墙壁
                applyStatus = "wall_of_force",
            },
            {
                name = "支配人类",
                level = 5, type = "save",
                saveType = "wis", saveDC = 14,
                damageType = "",
                concentration = true,
                range = 12, -- 60ft
                effect = "WIS豁免, 失败则被魅惑并服从命令, 受伤重投豁免",
                applyStatus = "dominated",
            },
        },
        features = {
            {
                name = "心石",
                type = "passive",
                effect = "豁免优势, 灵界旅行",
            },
            {
                name = "变形",
                type = "passive",
                effect = "可变形为中型人形生物",
            },
        },
        team = "enemy",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "night_hag",
        statusEffects = {},
        isHag = true,
        isCovenLeader = true,
    }
end

-- ============================================================================
-- 1 级冒险者（地精遭遇战）
-- ============================================================================

---创建战士 Aldric (Level 1 人类战士, 防御风格)
---@return table
function Chars.CreateFighterAldric()
    return {
        name = "Aldric",
        class = "Fighter",
        subclass = "None",
        level = 1,
        str = 16, dex = 13, con = 14,
        int = 10, wis = 12, cha = 8,
        strMod = 3, dexMod = 1, conMod = 2,
        intMod = 0, wisMod = 1, chaMod = -1,
        proficiencyBonus = 2,
        saveProficiencies = { str = true, con = true },
        maxHP = 12,    -- 10(d10) + 2(CON)
        currentHP = 12,
        ac = 18,       -- 锁子甲(16) + 盾牌(2)
        speed = 6,
        initiative = 0,
        spellSlots = {},
        weapons = {
            {
                name = "长剑",
                attackMod = 5,  -- STR(3) + prof(2)
                damageDice = 8, damageCount = 1, damageMod = 3,
                damageType = "挥砍",
                range = 1,
                properties = "多用",
            },
        },
        cantrips = {},
        spells = {},
        features = {
            {
                name = "战斗风格：防御",
                type = "passive",
                effect = "穿戴护甲时 AC+1（已计入 AC）",
            },
            {
                name = "再振旗鼓",
                type = "second_wind",
                actionType = "bonus",
                uses = 1, maxUses = 1,
                healDice = 10, healCount = 1, healMod = 1,
                effect = "附赠动作恢复 1d10+1 HP",
            },
        },
        team = "player",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "fighter",
        statusEffects = {},
    }
end

---创建法师 Mira (Level 1 人类法师)
---@return table
function Chars.CreateWizardMira()
    return {
        name = "Mira",
        class = "Wizard",
        subclass = "None",
        level = 1,
        str = 8,  dex = 14, con = 13,
        int = 16, wis = 12, cha = 10,
        strMod = -1, dexMod = 2, conMod = 1,
        intMod = 3,  wisMod = 1, chaMod = 0,
        proficiencyBonus = 2,
        saveProficiencies = { int = true, wis = true },
        spellcastingAbility = "int",
        spellSaveDC = 13,
        spellAttackMod = 5,
        maxHP = 8,     -- 6(d6) + 2 简化
        currentHP = 8,
        ac = 12,       -- 无甲: 10 + DEX(2)
        speed = 6,
        initiative = 0,
        spellSlots = DnD.CreateSpellSlots({2}),
        weapons = {
            {
                name = "匕首",
                attackMod = 4,  -- DEX(2) + prof(2)
                damageDice = 4, damageCount = 1, damageMod = 2,
                damageType = "穿刺",
                range = 1, rangeMax = 4,
                properties = "灵巧, 投掷",
            },
        },
        cantrips = {
            {
                name = "火焰箭",
                type = "ranged_attack",
                attackMod = 5,
                damageDice = 10, damageCount = 1, damageMod = 0,
                damageType = "火焰",
                range = 24,
                effect = "远程法术攻击",
            },
            {
                name = "冰霜射线",
                type = "ranged_attack",
                attackMod = 5,
                damageDice = 8, damageCount = 1, damageMod = 0,
                damageType = "寒冷",
                range = 12,
                effect = "命中后目标速度-10ft",
                debuff = "slow",
            },
        },
        spells = {
            {
                name = "魔法飞弹",
                level = 1, type = "auto_hit",
                missiles = 3, upcastMissiles = 1,
                damageDice = 4, damageCount = 1, damageMod = 1,
                damageType = "力场",
                range = 24,
                effect = "3颗飞弹自动命中",
            },
            {
                name = "法师护甲",
                level = 1, type = "buff",
                range = 1,
                effect = "AC变为13+DEX, 8小时",
                concentration = false,
            },
            {
                name = "护盾术",
                level = 1, type = "reaction",
                effect = "反应, +5 AC 持续到下一回合开始",
                isReaction = true,
                acBonus = 5,
            },
            {
                name = "燃烧之手",
                level = 1, type = "aoe_save",
                saveType = "dex", saveDC = 13,
                halfOnSave = true,
                damageDice = 6, damageCount = 3, damageMod = 0,
                damageType = "火焰",
                range = 0, aoeRadius = 3,
                effect = "15ft锥形, 3d6火焰, DEX半伤",
            },
            {
                name = "催眠术",
                level = 1, type = "utility",
                effect = "5d8 HP的生物陷入睡眠",
                hpPool = 22,
            },
        },
        features = {
            {
                name = "奥术恢复",
                type = "arcane_recovery",
                maxSlotLevel = 1,
                totalLevels = 1,
                effect = "短休息时恢复 1 个 1 环法术位",
            },
        },
        team = "player",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = "wizard",
        statusEffects = {},
    }
end

-- ============================================================================
-- 地精 (CR 1/4) — MM p.166
-- ============================================================================

---创建地精通用模板
---@param name string
---@param aiStrategy string
---@param color string
---@param overrides table|nil
---@return table
local function CreateGoblinBase(name, aiStrategy, color, overrides)
    local g = {
        name = name,
        class = "Goblin",
        cr = 0.25,
        level = 0,
        str = 8,  dex = 14, con = 10,
        int = 10, wis = 8,  cha = 8,
        strMod = -1, dexMod = 2, conMod = 0,
        intMod = 0,  wisMod = -1, chaMod = -1,
        proficiencyBonus = 2,
        saveProficiencies = {},
        maxHP = 7,
        currentHP = 7,
        ac = 15,       -- 皮甲(13) + 盾牌(2)
        speed = 6,
        initiative = 0,
        spellSlots = {},
        weapons = {
            {
                name = "弯刀",
                attackMod = 4,  -- DEX(2) + prof(2)
                damageDice = 6, damageCount = 1, damageMod = 2,
                damageType = "挥砍",
                range = 1,
                properties = "灵巧",
            },
        },
        cantrips = {},
        spells = {},
        features = {
            {
                name = "灵巧脱身",
                type = "passive",
                effect = "可用附赠动作进行脱离或躲藏",
            },
        },
        aiStrategy = aiStrategy,
        team = "enemy",
        gridX = 0, gridZ = 0,
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = 6,
        alive = true,
        node = nil,
        color = color,
        statusEffects = {},
    }

    if overrides then
        for k, v in pairs(overrides) do
            g[k] = v
        end
    end

    return g
end

---创建地精斥候
---@return table
function Chars.CreateGoblinScout()
    return CreateGoblinBase("地精斥候", "goblin", "goblin")
end

---创建地精弓手
---@return table
function Chars.CreateGoblinArcher()
    return CreateGoblinBase("地精弓手", "goblin_archer", "goblin", {
        weapons = {
            {
                name = "短弓",
                attackMod = 4,
                damageDice = 6, damageCount = 1, damageMod = 2,
                damageType = "穿刺",
                range = 16, rangeMax = 64, -- 80/320ft
                properties = "弹药, 双手",
            },
        },
    })
end

---创建地精头目
---@return table
function Chars.CreateGoblinBoss()
    return CreateGoblinBase("地精头目", "goblin", "goblin_boss", {
        cr = 1,
        maxHP = 10,
        currentHP = 10,
        str = 10, cha = 10,
        strMod = 0, chaMod = 0,
        features = {
            {
                name = "灵巧脱身",
                type = "passive",
                effect = "可用附赠动作进行脱离或躲藏",
            },
            {
                name = "转移攻击",
                type = "reaction",
                uses = 1, maxUses = 1,
                effect = "被攻击时可将攻击转移给相邻地精（每轮1次）",
            },
        },
    })
end

-- ============================================================================
-- charId → 工厂函数映射 (供 BattleScreen 按遭遇战数据创建角色)
-- ============================================================================

local CHAR_FACTORIES = {
    elven_wizard    = Chars.CreateWizardElven,
    kael_warlock    = Chars.CreateWarlockKael,
    sera_cleric     = Chars.CreateClericSera,
    mogra_green_hag = Chars.CreateGreenHagMogra,
    sallis_sea_hag  = Chars.CreateSeaHagSallis,
    hesta_night_hag = Chars.CreateNightHagHesta,
    aldric_fighter  = Chars.CreateFighterAldric,
    mira_wizard     = Chars.CreateWizardMira,
    goblin_1        = Chars.CreateGoblinScout,
    goblin_2        = Chars.CreateGoblinArcher,
    goblin_3        = Chars.CreateGoblinBoss,
}

---按 charId 创建角色 (用于遭遇战数据驱动)
---@param charId string encounters.lua 中定义的角色ID
---@return table|nil
function Chars.CreateByCharId(charId)
    local factory = CHAR_FACTORIES[charId]
    if factory then
        return factory()
    end
    print(string.format("[Characters] 警告: 未知角色ID '%s'", charId))
    return nil
end

return Chars
