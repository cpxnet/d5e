---============================================================
--- 法术数据定义
--- 数据驱动：修改此文件即可调整法术效果，无需改引擎代码
---
--- 效果类型 (effect.type):
---   "savingThrow"    - 豁免检定（成功/失败不同后果）
---   "spellAttack"    - 法术攻击检定
---   "autoHit"        - 自动命中伤害（如魔法飞弹）
---   "applyCondition" - 施加状态效果
---   "heal"           - 治疗
---   "removeCondition" - 移除状态
---   "aoe"            - 范围效果（包含子效果）
---   "utility"        - 功能性（无伤害/治疗，如传送）
---
--- 升环机制 (upcast):
---   extraDicePerLevel: 每升一环额外骰子数
---   extraTargetsPerLevel: 每升一环额外目标数
---   extraHealPerLevel: 每升一环额外治疗量
---============================================================

local spells = {}

--------------------------------------------------------------
-- 戏法 (Cantrips, level = 0)
--------------------------------------------------------------

spells["fire_bolt"] = {
    name = "火焰箭",
    level = 0,
    castTime = "action",
    range = 120,  -- 尺
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 2, sides = 10, bonus = 0, type = "fire" },
        },
    },
}

spells["sacred_flame"] = {
    name = "神圣火焰",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "single",
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "WIS",  -- DC = 8 + prof + WIS mod
            onFail = { damage = { count = 2, sides = 8, bonus = 0, type = "radiant" } },
            onSuccess = {},  -- 无伤害
        },
    },
}

spells["eldritch_blast"] = {
    name = "魔能爆",
    level = 0,
    castTime = "action",
    range = 120,
    targetType = "single",
    beamCount = 2,  -- 9级2束
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 1, sides = 10, bonus = 0, type = "force" },
        },
    },
}

spells["toll_the_dead"] = {
    name = "亡者丧钟",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "single",
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "WIS",
            onFail = { damage = { count = 2, sides = 12, bonus = 0, type = "necrotic" } },
            onSuccess = {},
        },
    },
}

spells["vicious_mockery"] = {
    name = "恶毒嘲讽",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "single",
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "CHA",
            onFail = {
                damage = { count = 2, sides = 4, bonus = 0, type = "psychic" },
                applyCondition = { id = "vicious_mockery", duration = 1 },
            },
            onSuccess = {},
        },
    },
}

-- 1 级版火焰箭（1d10，角色等级 1-4 使用）
spells["fire_bolt_lv1"] = {
    name = "火焰箭",
    level = 0,
    castTime = "action",
    range = 120,
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 1, sides = 10, bonus = 0, type = "fire" },
        },
    },
}

spells["ray_of_frost"] = {
    name = "冰霜射线",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 1, sides = 8, bonus = 0, type = "cold" },
        },
        -- 命中后降低目标移动速度 10ft（2 格），持续到施法者下回合开始
        {
            type = "applyCondition",
            conditionId = "ray_of_frost_slow",
            duration = 1,
            requiresHit = true,  -- 仅在法术攻击命中时触发
        },
    },
}

--------------------------------------------------------------
-- 1 环法术
--------------------------------------------------------------

spells["shield"] = {
    name = "护盾术",
    level = 1,
    castTime = "reaction",
    range = 0,  -- 自身
    targetType = "self",
    effects = {
        {
            type = "applyCondition",
            conditionId = "shield",
            duration = 1,
        },
    },
}

spells["mage_armor"] = {
    name = "法师护甲",
    level = 1,
    castTime = "action",
    range = 0,
    targetType = "self",
    effects = {
        {
            type = "applyCondition",
            conditionId = "mage_armor",
        },
    },
}

spells["magic_missile"] = {
    name = "魔法飞弹",
    level = 1,
    castTime = "action",
    range = 120,
    targetType = "single",
    effects = {
        {
            type = "autoHit",
            missileCount = 3,
            damage = { count = 1, sides = 4, bonus = 1, type = "force" },
        },
    },
    upcast = { extraMissilesPerLevel = 1 },
}

spells["healing_word"] = {
    name = "治疗之语",
    level = 1,
    castTime = "bonusAction",
    range = 60,
    targetType = "ally",
    effects = {
        {
            type = "heal",
            dice = { count = 1, sides = 4, bonus = 0 },
            useAbilityMod = "WIS",
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["bless"] = {
    name = "祝福术",
    level = 1,
    castTime = "action",
    range = 30,
    targetType = "allies",
    maxTargets = 3,
    concentration = true,
    effects = {
        {
            type = "applyCondition",
            conditionId = "blessed",
            duration = 10,
        },
    },
    upcast = { extraTargetsPerLevel = 1 },
}

spells["hex"] = {
    name = "妖术",
    level = 1,
    castTime = "bonusAction",
    range = 90,
    targetType = "single",
    concentration = true,
    effects = {
        {
            type = "applyCondition",
            conditionId = "hexed",
            duration = 10,
        },
    },
}

spells["guiding_bolt"] = {
    name = "指引箭矢",
    level = 1,
    castTime = "action",
    range = 120,
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 4, sides = 6, bonus = 0, type = "radiant" },
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["shield_of_faith"] = {
    name = "信仰护盾",
    level = 1,
    castTime = "bonusAction",
    range = 60,
    targetType = "ally",
    concentration = true,
    effects = {
        {
            type = "applyCondition",
            conditionId = "shield_of_faith",
            duration = 100,  -- 10分钟=战斗持续
        },
    },
}

spells["burning_hands"] = {
    name = "燃烧之手",
    level = 1,
    castTime = "action",
    range = 0,  -- 自身（15ft 锥形）
    targetType = "cone",
    coneLength = 15,  -- 15ft = 3 格
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "INT",
            onFail = { damage = { count = 3, sides = 6, bonus = 0, type = "fire" } },
            onSuccess = { halfDamage = true },
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["sleep"] = {
    name = "催眠术",
    level = 1,
    castTime = "action",
    range = 90,  -- 90ft
    targetType = "aoe",
    aoeRadius = 20,  -- 20ft 球形
    effects = {
        {
            type = "sleep",
            hpPool = { count = 5, sides = 8, bonus = 0 },  -- 5d8 HP 的生物被催眠
            -- 不需要豁免检定，按 HP 从低到高影响
            -- 对不死生物和免疫魅惑的生物无效
            immuneTags = { "undead", "charm_immune" },
        },
    },
    upcast = { extraDicePerLevel = 2 },  -- 每升一环 +2d8
}

--------------------------------------------------------------
-- 2 环法术
--------------------------------------------------------------

spells["scorching_ray"] = {
    name = "灼热射线",
    level = 2,
    castTime = "action",
    range = 120,
    targetType = "single",  -- 每束可选不同目标，简化为单目标
    beamCount = 3,
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 2, sides = 6, bonus = 0, type = "fire" },
        },
    },
    upcast = { extraBeamsPerLevel = 1 },
}

spells["hold_person"] = {
    name = "人类定身术",
    level = 2,
    castTime = "action",
    range = 60,
    targetType = "single",
    concentration = true,
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "WIS",
            onFail = {
                applyCondition = { id = "paralyzed", duration = 10 },
            },
            onSuccess = {},
            repeatSave = true,  -- 每回合结束可重骰
        },
    },
    upcast = { extraTargetsPerLevel = 1 },
}

spells["misty_step"] = {
    name = "迷踪步",
    level = 2,
    castTime = "bonusAction",
    range = 0,
    targetType = "self",
    effects = {
        {
            type = "utility",
            utilityType = "teleport",
            distance = 30,
        },
    },
}

spells["invisibility"] = {
    name = "隐身术",
    level = 2,
    castTime = "action",
    range = 0,
    targetType = "self",
    concentration = true,
    effects = {
        {
            type = "applyCondition",
            conditionId = "invisible",
            duration = 10,
        },
    },
}

--------------------------------------------------------------
-- 3 环法术
--------------------------------------------------------------

spells["fireball"] = {
    name = "火球术",
    level = 3,
    castTime = "action",
    range = 150,
    targetType = "aoe",
    aoeRadius = 20,
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "INT",
            onFail = { damage = { count = 8, sides = 6, bonus = 0, type = "fire" } },
            onSuccess = { halfDamage = true },
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["counterspell"] = {
    name = "法术反制",
    level = 3,
    castTime = "reaction",
    range = 60,
    targetType = "special",  -- 反制机制由 CommandSystem 处理
    effects = {},  -- 效果由 CounterSpellCommand 处理
}

spells["lightning_bolt"] = {
    name = "闪电箭",
    level = 3,
    castTime = "action",
    range = 0,
    targetType = "line",
    lineLength = 100,
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "INT",
            onFail = { damage = { count = 8, sides = 6, bonus = 0, type = "lightning" } },
            onSuccess = { halfDamage = true },
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["dispel_magic"] = {
    name = "解除魔法",
    level = 3,
    castTime = "action",
    range = 120,
    targetType = "single",
    effects = {
        {
            type = "removeCondition",
            removeType = "magical",  -- 移除所有魔法效果
        },
    },
}

spells["spirit_guardians"] = {
    name = "灵体守卫",
    level = 3,
    castTime = "action",
    range = 0,
    targetType = "self",
    concentration = true,
    effects = {
        {
            type = "applyCondition",
            conditionId = "spirit_guardians",
            duration = 100,
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["bestow_curse"] = {
    name = "降咒",
    level = 3,
    castTime = "action",
    range = 0,  -- 触碰
    targetType = "single",
    concentration = true,
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "WIS",
            onFail = {
                applyCondition = { id = "bestow_curse", duration = 10 },
            },
            onSuccess = {},
        },
    },
}

--------------------------------------------------------------
-- 4 环法术
--------------------------------------------------------------

spells["banishment"] = {
    name = "放逐术",
    level = 4,
    castTime = "action",
    range = 60,
    targetType = "single",
    concentration = true,
    effects = {
        {
            type = "savingThrow",
            ability = "CHA",
            dcAbility = "WIS",
            onFail = {
                applyCondition = { id = "banished", duration = 10 },
            },
            onSuccess = {},
        },
    },
    upcast = { extraTargetsPerLevel = 1 },
}

spells["ice_storm"] = {
    name = "冰风暴",
    level = 4,
    castTime = "action",
    range = 300,
    targetType = "aoe",
    aoeRadius = 20,
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "INT",
            onFail = {
                damage = { count = 2, sides = 8, bonus = 0, type = "bludgeoning" },
                damage2 = { count = 4, sides = 6, bonus = 0, type = "cold" },
            },
            onSuccess = { halfDamage = true },
        },
    },
}

--------------------------------------------------------------
-- 5 环法术
--------------------------------------------------------------

spells["hold_monster"] = {
    name = "怪物定身术",
    level = 5,
    castTime = "action",
    range = 90,
    targetType = "single",
    concentration = true,
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "INT",
            onFail = {
                applyCondition = { id = "paralyzed", duration = 10 },
            },
            onSuccess = {},
            repeatSave = true,
        },
    },
    upcast = { extraTargetsPerLevel = 1 },
}

spells["mass_cure_wounds"] = {
    name = "群体治愈真言",
    level = 5,
    castTime = "action",
    range = 60,
    targetType = "allies",
    maxTargets = 6,
    effects = {
        {
            type = "heal",
            dice = { count = 3, sides = 8, bonus = 0 },
            useAbilityMod = "WIS",
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

--------------------------------------------------------------
-- 7 环法术
--------------------------------------------------------------

spells["plane_shift"] = {
    name = "位面转移",
    level = 7,
    castTime = "action",
    range = 0,  -- 触碰
    targetType = "single",
    effects = {
        {
            type = "utility",
            utilityType = "plane_shift",
        },
    },
}

return spells
