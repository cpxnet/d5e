---============================================================
--- AI 策略数据定义
--- 数据驱动：修改此文件即可调整 AI 行为，无需改引擎代码
---
--- 策略格式：
---   priorities: 优先级数组（按序评估，第一个满足的生效）
---     conditions: 条件数组（AND 逻辑）
---     action: 动作配置
---   reactions: 反应数组（用于反制等离回合行动）
---   movement: 移动配置
---   fallbackAction: 兜底动作
---
--- 条件类型详见 AIConditionChecker.lua
--- 动作类型详见 AIActionResolver.lua
---============================================================

local ai_strategies = {}

--------------------------------------------------------------
--- 默认策略（兜底行为：攻击最近敌人）
--------------------------------------------------------------
ai_strategies["default"] = {
    id = "default",
    name = "默认策略",
    priorities = {
        {
            name = "近战攻击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "nearest_enemy" },
        },
    },
    movement = {
        fallback = "move_toward_nearest",
        dashWhenIdle = true,  -- 攻击不到时用动作疾走靠近
    },
    fallbackAction = { type = "end_turn" },
}

--------------------------------------------------------------
--- 夜鬼婆策略 (Night Hag)
--- 定位：远程施法者，维持距离 6-8 格
--- 紧急：HP < 30% 使用位面转移逃跑
--------------------------------------------------------------
ai_strategies["night_hag"] = {
    id = "night_hag",
    name = "夜鬼婆策略",

    priorities = {
        -- 1. 紧急逃跑：HP 低于 30% → 位面转移
        {
            name = "位面转移逃跑",
            conditions = {
                { type = "hp_below_percent", value = 30 },
                { type = "has_spell_slot", level = 7 },
                { type = "has_action" },
            },
            action = {
                type = "cast_spell",
                spellId = "plane_shift",
                targetSelect = "self",
                castLevel = 7,
            },
        },
        -- 2. 闪电箭：有 4 环位 + 多个敌人在范围
        {
            name = "闪电箭",
            conditions = {
                { type = "has_spell_slot", level = 4 },
                { type = "has_action" },
                { type = "enemy_count_in_range", range = 12, minCount = 2 },
            },
            action = {
                type = "cast_spell",
                spellId = "lightning_bolt",
                targetSelect = "nearest_enemy",
                castLevel = 4,
            },
        },
        -- 3. 诅咒：有 3 环位
        {
            name = "降咒",
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_action" },
                { type = "any_enemy_missing_condition_in_range",
                    conditionType = "bestow_curse", range = 6 },
            },
            action = {
                type = "cast_spell",
                spellId = "bestow_curse",
                targetSelect = "nearest_enemy_missing_condition",
                conditionType = "bestow_curse",
                castLevel = 3,
            },
        },
        -- 4. 魔法飞弹：有 1 环位
        {
            name = "魔法飞弹",
            conditions = {
                { type = "has_spell_slot", level = 1 },
                { type = "has_action" },
            },
            action = {
                type = "cast_spell",
                spellId = "magic_missile",
                targetSelect = "lowest_hp_enemy",
                castLevel = 1,
            },
        },
        -- 5. 近战爪击（兜底）
        {
            name = "爪击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "nearest_enemy" },
        },
    },

    reactions = {
        -- 反制术
        {
            name = "反制术",
            trigger = "enemy_casts_spell",
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_reaction" },
            },
            action = {
                type = "counter_spell",
                castLevel = 3,
            },
        },
    },

    movement = {
        preferredRange = { min = 6, max = 8 },
        fallback = "move_away",
    },
}

--------------------------------------------------------------
--- 绿鬼婆策略 (Green Hag)
--- 定位：潜行暗杀者，开局隐身
--- 优先攻击落单目标
--------------------------------------------------------------
ai_strategies["green_hag"] = {
    id = "green_hag",
    name = "绿鬼婆策略",

    priorities = {
        -- 1. 第 1 轮 + 未隐身 → 隐身
        {
            name = "开局隐身",
            conditions = {
                { type = "round_lte", value = 1 },
                { type = "self_missing_condition", conditionType = "invisible" },
                { type = "has_spell_slot", level = 2 },
                { type = "has_action" },
            },
            action = {
                type = "cast_spell",
                spellId = "invisibility",
                targetSelect = "self",
                castLevel = 2,
            },
        },
        -- 2. 驱散魔法：敌人有增益效果
        {
            name = "驱散魔法",
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_action" },
            },
            action = {
                type = "cast_spell",
                spellId = "dispel_magic",
                targetSelect = "enemy_with_buff",
                castLevel = 3,
            },
        },
        -- 3. 诅咒
        {
            name = "降咒",
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_action" },
                { type = "any_enemy_missing_condition_in_range",
                    conditionType = "bestow_curse", range = 6 },
            },
            action = {
                type = "cast_spell",
                spellId = "bestow_curse",
                targetSelect = "nearest_enemy_missing_condition",
                conditionType = "bestow_curse",
                castLevel = 3,
            },
        },
        -- 4. 近战爪击
        {
            name = "爪击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "lowest_hp_enemy" },
        },
    },

    reactions = {},

    movement = {
        fallback = "move_toward_nearest",
    },
}

--------------------------------------------------------------
--- 海鬼婆策略 (Sea Hag)
--- 定位：前线恐惧控制，推进到近距离
--- 恐惧外表 + 死亡凝视 combo
--------------------------------------------------------------
ai_strategies["sea_hag"] = {
    id = "sea_hag",
    name = "海鬼婆策略",

    priorities = {
        -- 1. 恐惧外表：敌人在范围内且未恐惧
        {
            name = "恐惧外表",
            conditions = {
                { type = "has_action" },
                { type = "any_enemy_missing_condition_in_range",
                    conditionType = "frightened", range = 6 },
            },
            action = {
                type = "cast_spell",
                spellId = "horrific_appearance",
                targetSelect = "nearest_enemy_missing_condition",
                conditionType = "frightened",
            },
        },
        -- 2. 死亡凝视：有恐惧的敌人
        {
            name = "死亡凝视",
            conditions = {
                { type = "has_action" },
                { type = "any_enemy_has_condition", conditionType = "frightened" },
            },
            action = {
                type = "cast_spell",
                spellId = "death_glare",
                targetSelect = "nearest_enemy_with_condition",
                conditionType = "frightened",
            },
        },
        -- 3. 冰风暴：有 4 环位 + 多敌人
        {
            name = "冰风暴",
            conditions = {
                { type = "has_spell_slot", level = 4 },
                { type = "has_action" },
                { type = "enemy_count_in_range", range = 12, minCount = 2 },
            },
            action = {
                type = "cast_spell",
                spellId = "ice_storm",
                targetSelect = "nearest_enemy",
                castLevel = 4,
            },
        },
        -- 4. 近战爪击
        {
            name = "爪击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "nearest_enemy" },
        },
    },

    reactions = {},

    movement = {
        preferredRange = { min = 1, max = 6 },
        fallback = "move_toward_nearest",
    },
}

--------------------------------------------------------------
--- 简单近战 AI（用于测试和通用战士怪物）
--- 行为：靠近最近的敌人并攻击
---       移动距离不够时使用疾走
--------------------------------------------------------------
ai_strategies["melee_fighter"] = {
    id = "melee_fighter",
    name = "近战战士策略",

    priorities = {
        {
            name = "近战攻击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "lowest_hp_enemy" },
        },
    },

    movement = {
        preferredRange = { min = 1, max = 1 },
        fallback = "move_toward_nearest",
        dashWhenIdle = true,  -- 攻击不到时用动作疾走靠近
    },
}

--------------------------------------------------------------
--- 简单远程施法 AI（用于测试）
--- 行为：保持敌人在射程内，但尽量远离
---       移动距离不够时使用疾走
--------------------------------------------------------------
ai_strategies["ranged_caster"] = {
    id = "ranged_caster",
    name = "远程施法策略",

    priorities = {
        -- 高环位法术优先
        {
            name = "火球术",
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_action" },
                { type = "enemy_count_in_range", range = 24, minCount = 1 },
            },
            action = {
                type = "cast_spell",
                spellId = "fireball",
                targetSelect = "nearest_enemy",
                castLevel = 3,
            },
        },
        -- 戏法兜底
        {
            name = "火焰箭",
            conditions = {
                { type = "has_action" },
            },
            action = {
                type = "cast_spell",
                spellId = "fire_bolt",
                targetSelect = "nearest_enemy",
            },
        },
    },

    reactions = {
        {
            name = "反制术",
            trigger = "enemy_casts_spell",
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_reaction" },
            },
            action = {
                type = "counter_spell",
                castLevel = 3,
            },
        },
    },

    movement = {
        preferredRange = { min = 6, max = 10 },
        keepMaxDistance = true,  -- 在射程内时尽量拉到最大距离
        fallback = "move_away",
        dashWhenIdle = true,    -- 无法施法时用动作疾走拉距
    },
}

--------------------------------------------------------------
--- 地精近战策略
--- 定位：机动近战骚扰者
--- 优先攻击低 HP 目标（法师等），利用灵巧脱身脱离
--- 头目使用转移攻击保护自己
--------------------------------------------------------------
ai_strategies["goblin"] = {
    id = "goblin",
    name = "地精近战策略",

    priorities = {
        -- 1. 如果相邻有敌人，先攻击再脱离
        {
            name = "攻击后脱离",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "lowest_hp_enemy" },
            -- 灵巧脱身：攻击后用 bonus action 脱离
            bonusAction = { type = "disengage" },
        },
        -- 2. 兜底：接近最近的敌人并攻击
        {
            name = "冲锋攻击",
            conditions = {
                { type = "has_action" },
            },
            action = { type = "attack", targetSelect = "lowest_hp_enemy" },
        },
    },

    reactions = {
        -- 转移攻击（仅 goblin_3 头目有此特性，但策略共用）
        {
            name = "转移攻击",
            trigger = "self_attacked",
            conditions = {
                { type = "has_reaction" },
                { type = "has_feature", featureId = "redirect_attack" },
                { type = "ally_adjacent" },  -- 相邻有友军
            },
            action = {
                type = "redirect_attack",
                targetSelect = "nearest_ally",
            },
        },
    },

    movement = {
        preferredRange = { min = 1, max = 1 },
        fallback = "move_toward_lowest_hp",  -- 优先接近低 HP 目标
        dashWhenIdle = true,  -- 攻击不到时用动作疾走靠近
    },
}

--------------------------------------------------------------
--- 地精弓手策略
--- 定位：远程射手，保持距离
--- 优先用短弓射击，被靠近时用灵巧脱身撤退
--------------------------------------------------------------
ai_strategies["goblin_archer"] = {
    id = "goblin_archer",
    name = "地精弓手策略",

    priorities = {
        -- 1. 被近身时：脱离（bonus action）+ 移动拉距
        {
            name = "脱离并射击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            -- 先用 bonus action 脱离，再移动拉距后射击
            bonusAction = { type = "disengage" },
            action = { type = "attack", targetSelect = "lowest_hp_enemy" },
        },
        -- 2. 正常远程射击（在射程内）
        {
            name = "短弓射击",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 16 },  -- 短弓常规射程 80ft = 16格
            },
            action = { type = "attack", targetSelect = "lowest_hp_enemy" },
        },
        -- 3. 兜底：近战攻击
        {
            name = "近战兜底",
            conditions = {
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = { type = "attack", targetSelect = "nearest_enemy" },
        },
    },

    reactions = {},

    movement = {
        preferredRange = { min = 6, max = 10 },  -- 保持 30-50ft 距离
        keepMaxDistance = true,  -- 在射程内时尽量拉到最大距离
        fallback = "move_away",  -- 被接近时后撤
        dashWhenIdle = true,    -- 无法攻击时用动作疾走拉距
    },
}

return ai_strategies
