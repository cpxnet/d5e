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
    cantripScaling = true,  -- 按施法者等级升级骰子数(1/2/3/4 × sides)
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 1, sides = 10, bonus = 0, type = "fire" },
        },
    },
}

spells["sacred_flame"] = {
    name = "神圣火焰",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "single",
    cantripScaling = true,  -- 按施法者等级升级骰子数
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "WIS",  -- DC = 8 + prof + WIS mod
            onFail = { damage = { count = 1, sides = 8, bonus = 0, type = "radiant" } },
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
    maxTargets = 2,              -- 射线可分配给不同目标
    allowDuplicateTargets = true,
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
    cantripScaling = true,  -- 按施法者等级升级骰子数
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "WIS",
            -- PHB5R 4.19: 1d8，目标已受伤则改为 1d12
            onFail = {
                damage = { count = 1, sides = 8, bonus = 0, type = "necrotic" },
                conditionalDamage = {
                    condition = "wounded",  -- 目标 currentHP < maxHP
                    damage = { count = 1, sides = 12, bonus = 0, type = "necrotic" },
                },
            },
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
    cantripScaling = true,  -- 按施法者等级升级骰子数
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "CHA",
            onFail = {
                damage = { count = 1, sides = 4, bonus = 0, type = "psychic" },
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
    cantripScaling = true,  -- 按施法者等级升级骰子数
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
    targetType = "single",  -- 多目标分配在 BM 中通过 maxTargets 处理
    maxTargets = 3,          -- PHB5R: 3枚飞弹可分配给不同目标
    allowDuplicateTargets = true,  -- 可对同一目标重复选
    effects = {
        {
            type = "autoHit",
            missileCount = 3,
            damage = { count = 1, sides = 4, bonus = 1, type = "force" },
        },
    },
    upcast = {
        extraMissilesPerLevel = 1,   -- 每升1环多1枚飞弹
        extraTargetsPerLevel = 1,    -- 多目标数跟着增加
    },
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
            onHit = {
                applyCondition = { id = "guiding_bolt", duration = 1 },
            },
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
    aoeShape = "cone",
    coneLength = 15,  -- 15尺 = 3 格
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
    range = 60,  -- PHB5R: 60尺
    targetType = "aoe",
    aoeShape = "sphere",
    aoeRadius = 5,  -- PHB5R: 5尺半径
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "INT",
            onFail = {
                applyCondition = { id = "unconscious", duration = 10 },
            },
            onSuccess = {},
            -- PHB5R: 精灵/免疫力竭者自动成功
            immuneTags = { "elf", "exhaustion_immune" },
        },
    },
}

--------------------------------------------------------------
-- 2 环法术
--------------------------------------------------------------

spells["scorching_ray"] = {
    name = "灼热射线",
    level = 2,
    castTime = "action",
    range = 120,
    targetType = "single",
    maxTargets = 3,              -- PHB5R: 3道射线可分配给不同目标
    allowDuplicateTargets = true,  -- 可对同一目标重复选
    beamCount = 3,
    effects = {
        {
            type = "spellAttack",
            attackType = "ranged",
            damage = { count = 2, sides = 6, bonus = 0, type = "fire" },
        },
    },
    upcast = {
        extraBeamsPerLevel = 1,    -- 每升1环多1道射线
        extraTargetsPerLevel = 1,  -- 多目标数跟着增加
    },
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
    aoeShape = "sphere",
    aoeRadius = 20,  -- 20尺半径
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
    range = 0,  -- 自身（线形起点）
    targetType = "line",
    aoeShape = "line",
    lineLength = 100,  -- 100尺长
    lineWidth = 5,     -- 5尺宽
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
    aoeShape = "cylinder",
    aoeRadius = 20,  -- 20尺半径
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

--------------------------------------------------------------
-- 补充戏法
--------------------------------------------------------------

spells["acid_splash"] = {
    name = "酸液飞溅",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "aoe",       -- PHB5R: 5尺半径球形区域
    aoeShape = "sphere",
    aoeRadius = 5,            -- 5尺 = 1格
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "INT",
            onFail = { damage = { count = 1, sides = 6, bonus = 0, type = "acid" } },
            onSuccess = {},
        },
    },
}

spells["shocking_grasp"] = {
    name = "电爪",
    level = 0,
    castTime = "action",
    range = 0,  -- PHB5R 4.17: 触及
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "melee",
            damage = { count = 1, sides = 8, bonus = 0, type = "lightning" },
        },
        -- PHB5R: 命中后目标到其下回合开始前不能发动借机攻击
        {
            type = "applyCondition",
            conditionId = "no_reactions",
            duration = 1,
            requiresHit = true,
        },
    },
}

spells["chill_touch"] = {
    name = "冻寒之触",
    level = 0,
    castTime = "action",
    range = 0,  -- PHB5R 4.3: 触及
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "melee",  -- PHB5R: 近战法术攻击
            damage = { count = 1, sides = 10, bonus = 0, type = "necrotic" },  -- PHB5R: 1d10
        },
        -- 命中后目标直到施法者下回合结束前无法恢复生命值
        {
            type = "applyCondition",
            conditionId = "chill_touch_no_heal",
            duration = 1,
            requiresHit = true,
        },
    },
}

--------------------------------------------------------------
-- 补充 1 环法术
--------------------------------------------------------------

spells["cure_wounds"] = {
    name = "疗伤术",
    level = 1,
    castTime = "action",
    range = 0,  -- 触碰
    targetType = "ally",
    effects = {
        {
            type = "heal",
            dice = { count = 2, sides = 8, bonus = 0 },
            useAbilityMod = "WIS",
        },
    },
    upcast = { extraDicePerLevel = 2 },  -- PHB5R: 每升一环 +2d8
}

spells["inflict_wounds"] = {
    name = "致伤术",
    level = 1,
    castTime = "action",
    range = 0,  -- PHB5R 5.27: 触及
    targetType = "single",
    effects = {
        {
            type = "savingThrow",
            ability = "CON",        -- PHB5R: 体质豁免
            dcAbility = "WIS",      -- 牧师施法属性
            onFail = { damage = { count = 2, sides = 10, bonus = 0, type = "necrotic" } },  -- PHB5R: 2d10
            onSuccess = { halfDamage = true },  -- PHB5R: 成功减半
        },
    },
    upcast = { extraDicePerLevel = 1 },  -- PHB5R: 每升1环 +1d10
}

spells["thunderwave"] = {
    name = "雷鸣波",
    level = 1,
    castTime = "action",
    range = 0,  -- 自身（以施法者为原点的 15尺立方）
    targetType = "emanation",
    aoeShape = "cube",
    aoeSideLength = 15,  -- PHB5R: 15尺立方，以施法者为原点
    casterCentered = true,  -- 以施法者为中心
    effects = {
        {
            type = "savingThrow",
            ability = "CON",
            dcAbility = "INT",
            onFail = { damage = { count = 2, sides = 8, bonus = 0, type = "thunder" } },
            onSuccess = { halfDamage = true },
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["command"] = {
    name = "命令术",
    level = 1,
    castTime = "action",
    range = 60,
    targetType = "single",
    effects = {
        {
            type = "savingThrow",
            ability = "WIS",
            dcAbility = "WIS",
            onFail = {
                applyCondition = { id = "prone", duration = 1 },  -- 简化: "倒下" 命令
            },
            onSuccess = {},
        },
    },
    upcast = { extraTargetsPerLevel = 1 },
}

spells["sanctuary"] = {
    name = "庇护术",
    level = 1,
    castTime = "bonusAction",
    range = 30,
    targetType = "ally",
    effects = {
        {
            type = "utility",
            utilityType = "sanctuary",
        },
    },
}

--------------------------------------------------------------
-- 补充 2 环法术
--------------------------------------------------------------

spells["spiritual_weapon"] = {
    name = "灵体武器",
    level = 2,
    castTime = "bonusAction",
    range = 60,
    targetType = "single",
    effects = {
        {
            type = "spellAttack",
            attackType = "melee",
            damage = { count = 1, sides = 8, bonus = 0, type = "force" },
            useAbilityMod = "WIS",  -- 加施法属性调整值
        },
    },
    upcast = { extraDicePerLevel = 1 },  -- PHB5R: 每升2环 +1d8
}

spells["lesser_restoration"] = {
    name = "次级复原术",
    level = 2,
    castTime = "action",
    range = 0,  -- 触碰
    targetType = "ally",
    effects = {
        {
            type = "removeCondition",
            removeType = "choice",  -- 移除: 中毒/目盲/耳聋/麻痹 之一
            conditionIds = { "poisoned", "blinded", "paralyzed", "frightened" },
        },
    },
}

spells["aid"] = {
    name = "援助术",
    level = 2,
    castTime = "action",
    range = 30,
    targetType = "allies",
    maxTargets = 3,
    effects = {
        {
            type = "heal",
            dice = { count = 0, sides = 0, bonus = 5 },  -- HP上限+5, 当前HP+5
        },
    },
    upcast = { extraHealPerLevel = 5 },
}

--------------------------------------------------------------
-- 补充 3 环法术
--------------------------------------------------------------

spells["mass_healing_word"] = {
    name = "群体治疗之语",
    level = 3,
    castTime = "bonusAction",
    range = 60,
    targetType = "allies",
    maxTargets = 6,
    effects = {
        {
            type = "heal",
            dice = { count = 2, sides = 4, bonus = 0 },
            useAbilityMod = "WIS",
        },
    },
    upcast = { extraDicePerLevel = 1 },
}

spells["revivify"] = {
    name = "复生术",
    level = 3,
    castTime = "action",
    range = 0,  -- 触碰
    targetType = "ally",
    effects = {
        {
            type = "utility",
            utilityType = "revivify",  -- 复活1分钟内死亡目标，恢复1HP
        },
    },
}

spells["haste"] = {
    name = "加速术",
    level = 3,
    castTime = "action",
    range = 30,
    targetType = "ally",
    concentration = true,
    effects = {
        {
            type = "utility",
            utilityType = "haste",
            -- 速度翻倍、AC+2、DEX豁免优势、额外动作
            -- 结束时呆滞一轮（需后续实现 Condition）
        },
    },
}

return spells
