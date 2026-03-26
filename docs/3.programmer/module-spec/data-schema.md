# 数据层定义规范

> 本文件定义所有配置数据的格式。数据文件是纯 Lua table，不含业务逻辑。
> 存放位置：`battle/data/`

---

## 1. 设计原则

- **数据文件是纯 table**：不 require 引擎模块，不调用运行时函数
- **引擎层通过 ID 引用数据**：`spellId = "fireball"` → 引擎查 `spells["fireball"]`
- **数据可序列化**：理论上可导出为 JSON（当前用 Lua table 更方便）
- **数据不知道引擎**：数据文件不依赖任何 battle/ 模块

---

## 2. 法术定义（spells.lua）

```lua
-- battle/data/spells.lua
return {

    -- ============================================================
    -- 0 环（戏法）
    -- ============================================================
    fire_bolt = {
        id = "fire_bolt",
        name = "火焰箭",
        level = 0,
        school = "evocation",
        castTime = "action",          -- "action"|"bonusAction"|"reaction"
        range = 24,                   -- 格数（120ft / 5 = 24）
        targeting = {
            type = "single",          -- "single"|"self"|"aoe_circle"|"aoe_cone"|"aoe_line"
            count = 1,
        },
        cost = {},                    -- 戏法无消耗
        effects = {
            {
                type = "spellAttack",   -- 法术攻击检定
                attackType = "ranged",
                onHit = {
                    { type = "damage", dice = "1d10", damageType = "fire" },
                },
            },
        },
        scaling = {                   -- 等级提升（戏法）
            type = "cantrip",
            thresholds = { [5] = "2d10", [11] = "3d10", [17] = "4d10" },
        },
        description = "远程法术攻击，命中造成 1d10 火焰伤害",
    },

    -- ============================================================
    -- 1 环
    -- ============================================================
    magic_missile = {
        id = "magic_missile",
        name = "魔法飞弹",
        level = 1,
        school = "evocation",
        castTime = "action",
        range = 24,
        targeting = {
            type = "multi",           -- 多目标（每颗飞弹可选不同目标）
            count = 3,                -- 基础飞弹数
        },
        cost = { spellSlot = 1 },
        effects = {
            {
                type = "autoHit",       -- 自动命中（无攻击检定）
                perProjectile = {
                    { type = "damage", dice = "1d4+1", damageType = "force" },
                },
            },
        },
        scaling = {
            type = "upcast",
            perLevel = { projectileCount = 1 },  -- 每升一环多一颗
        },
        description = "3颗飞弹自动命中，每颗 1d4+1 力场伤害，升环每级+1颗",
    },

    shield = {
        id = "shield",
        name = "护盾术",
        level = 1,
        school = "abjuration",
        castTime = "reaction",
        trigger = "onBeingAttacked",  -- 反应触发条件
        range = 0,
        targeting = { type = "self" },
        cost = { spellSlot = 1 },
        effects = {
            {
                type = "applyCondition",
                conditionId = "shield",   -- 引用 condition_templates
                duration = { type = "untilNextTurn" },
            },
        },
        description = "反应，AC+5 直到下一回合开始",
    },

    -- ============================================================
    -- 3 环
    -- ============================================================
    fireball = {
        id = "fireball",
        name = "火球术",
        level = 3,
        school = "evocation",
        castTime = "action",
        range = 30,                     -- 150ft / 5
        targeting = {
            type = "aoe_circle",
            radius = 4,                 -- 20ft / 5
            selectPoint = true,         -- 选择落点
        },
        cost = { spellSlot = 3 },
        effects = {
            {
                type = "savingThrow",
                save = "DEX",
                onFail = {
                    { type = "damage", dice = "8d6", damageType = "fire" },
                },
                onSuccess = {
                    { type = "damage", dice = "8d6", damageType = "fire", multiplier = 0.5 },
                },
            },
        },
        scaling = {
            type = "upcast",
            perLevel = { damageDice = "1d6" },  -- 每升一环 +1d6
        },
        description = "20ft半径，DEX豁免，失败8d6火焰伤害，成功半伤",
    },

    counterspell = {
        id = "counterspell",
        name = "法术反制",
        level = 3,
        school = "abjuration",
        castTime = "reaction",
        trigger = "onEnemyDeclareSpell",
        range = 12,                     -- 60ft / 5
        targeting = { type = "single" },
        cost = { spellSlot = 3 },
        effects = {
            {
                type = "counter",         -- 特殊效果类型：反制
                autoSuccessLevel = 3,     -- 等环及以上自动成功
                checkAbility = "INT",     -- 低环需要属性检定
                checkDC = "10+spellLevel", -- DC = 10 + 被反制法术等级
            },
        },
        description = "反应，尝试反制一个正在施放的法术",
    },
}
```

### 效果类型（effect.type）清单

| type | 说明 | 关键字段 |
|------|------|---------|
| `spellAttack` | 法术攻击检定 | `attackType`, `onHit[]` |
| `meleeAttack` | 近战攻击检定 | `onHit[]` |
| `autoHit` | 自动命中 | `perProjectile[]` |
| `savingThrow` | 豁免检定 | `save`, `onFail[]`, `onSuccess[]` |
| `damage` | 造成伤害 | `dice`, `damageType`, `multiplier` |
| `heal` | 治疗 | `dice` |
| `applyCondition` | 施加状态 | `conditionId`, `duration` |
| `removeCondition` | 移除状态 | `conditionId` |
| `counter` | 反制 | `autoSuccessLevel`, `checkAbility`, `checkDC` |
| `move` | 强制移动 | `distance`, `direction` |
| `summon` | 召唤 | `templateId`, `count` |
| `areaEffect` | 持续区域效果 | `conditionId`, `radius`, `duration` |

---

## 3. 武器定义（weapons.lua）

```lua
return {
    longsword = {
        id = "longsword",
        name = "长剑",
        type = "martial_melee",
        range = "melee",              -- "melee" | 数字（远程格数）
        properties = { "versatile" },
        damage = {
            dice = "1d8",
            damageType = "slashing",
            versatileDice = "1d10",   -- 双手持用
        },
        attackAbility = "STR",        -- 默认使用哪个属性加攻击
    },

    dagger = {
        id = "dagger",
        name = "匕首",
        type = "simple_melee",
        range = "melee",
        thrown = 4,                   -- 可投掷，范围 4 格（20ft）
        properties = { "finesse", "light", "thrown" },
        damage = {
            dice = "1d4",
            damageType = "piercing",
        },
        attackAbility = "DEX",        -- finesse 默认用 DEX
    },
}
```

---

## 4. 物品定义（items.lua）

```lua
return {
    healing_potion = {
        id = "healing_potion",
        name = "治疗药水",
        type = "consumable",          -- "consumable"|"equipment"|"wondrous"
        useAction = "bonusAction",    -- 使用时消耗的动作类型
        effects = {
            { type = "heal", dice = "2d4+2" },
        },
        stackable = true,
        maxStack = 5,
        description = "饮用治疗 2d4+2 HP",
    },

    greater_healing_potion = {
        id = "greater_healing_potion",
        name = "高级治疗药水",
        type = "consumable",
        useAction = "bonusAction",
        effects = {
            { type = "heal", dice = "4d4+4" },
        },
        stackable = true,
        maxStack = 5,
        description = "饮用治疗 4d4+4 HP",
    },

    ring_of_protection = {
        id = "ring_of_protection",
        name = "防护戒指",
        type = "equipment",
        slot = "ring",                -- 装备槽
        requiresAttunement = true,
        equippedCondition = "ring_of_protection",  -- 装备时施加的 Condition
        description = "AC+1，豁免+1（需要调谐）",
    },
}
```

---

## 5. Condition 模板（condition_templates.lua）

```lua
return {
    -- DnD 标准状态
    frightened = {
        id = "frightened",
        name = "恐惧",
        category = "debuff",
        interest = 1,  -- ATTACK
        defaultDuration = { type = "rounds", rounds = 1 },
        -- 具体 modify 逻辑在 condition/conditions/FrightenedCondition.lua
    },

    -- 法术状态
    shield = {
        id = "shield",
        name = "护盾",
        category = "buff",
        interest = 1,  -- ATTACK
        defaultDuration = { type = "untilNextTurn" },
        params = { acBonus = 5 },
    },

    mage_armor = {
        id = "mage_armor",
        name = "法师护甲",
        category = "buff",
        interest = 1,  -- ATTACK
        defaultDuration = { type = "permanent" },
        params = { baseAC = 13 },  -- AC = 13 + DEX
    },

    blessed = {
        id = "blessed",
        name = "祝福",
        category = "buff",
        interest = 5,  -- ATTACK | SAVE
        defaultDuration = { type = "concentration" },
        params = { bonusDice = "1d4" },
    },

    -- 装备 Condition
    ring_of_protection = {
        id = "ring_of_protection",
        name = "防护戒指",
        category = "equipment",
        interest = 5,  -- ATTACK | SAVE
        defaultDuration = { type = "permanent" },
        params = { acBonus = 1, saveBonus = 1 },
    },
}
```

---

## 6. 角色/怪物模板（characters.lua）

```lua
return {
    -- 玩家角色
    elven_wizard = {
        id = "elven_wizard",
        name = "Elven",
        team = "player",
        controller = "player",
        class = "wizard",
        level = 9,
        attributes = { 8, 14, 14, 20, 12, 10 },  -- STR DEX CON INT WIS CHA
        saveModifiers = { -1, 2, 2, 9, 5, 0 },
        saveProficiencies = { [4] = true, [5] = true },  -- INT, WIS
        proficiencyBonus = 4,
        hpMax = 56,
        ac = 15,  -- Mage Armor
        speed = 6,
        size = "medium",
        tags = { humanoid = true, elf = true },

        -- 装备的武器（引用 weapons.lua 的 ID）
        weapons = { "dagger" },

        -- 已准备法术（引用 spells.lua 的 ID）
        preparedSpells = {
            "fire_bolt", "magic_missile", "shield",
            "counterspell", "fireball",
        },

        -- 法术位
        spellSlots = { 4, 3, 3, 3, 1, 0, 0, 0, 0 },

        -- 特性/能力（引用 abilities.lua 的 ID，或内联定义）
        features = {
            "arcane_ward",
        },

        -- 携带物品（引用 items.lua 的 ID + 数量）
        inventory = {
            { itemId = "healing_potion", count = 2 },
        },

        -- 初始状态（战斗开始时自动施加的 Condition）
        initialConditions = {
            "mage_armor",
        },

        -- AI 策略（玩家角色通常无此字段）
        -- aiStrategy = nil,
    },

    -- 怪物
    night_hag = {
        id = "night_hag",
        name = "夜鬼婆",
        team = "enemy",
        controller = "ai",
        aiStrategy = "night_hag_coven",   -- 引用 ai_strategies.lua
        class = "fiend",
        level = 9,
        attributes = { 18, 15, 16, 16, 14, 16 },
        saveModifiers = { 4, 2, 3, 3, 2, 3 },
        saveProficiencies = {},
        proficiencyBonus = 0,
        hpMax = 112,
        ac = 17,
        speed = 6,
        size = "medium",
        tags = { fiend = true },

        weapons = { "claws" },
        preparedSpells = {
            "magic_missile", "ray_of_enfeeblement",
            "counterspell", "bestow_curse",
            "phantasmal_killer", "plane_shift",
        },
        -- 集会法术（需要集会激活才可使用）
        covenSpells = {
            "lightning_bolt", "wall_of_force",
            "dominate_person",
        },
        spellSlots = { 4, 3, 3, 3, 2, 0, 0, 0, 0 },
        features = { "horrific_appearance", "death_glare" },
        inventory = {},
        initialConditions = {},
    },
}
```

---

## 7. AI 策略（ai_strategies.lua）

```lua
return {
    -- 优先级列表式 AI
    night_hag_coven = {
        id = "night_hag_coven",
        type = "priority_list",       -- "priority_list"|"behavior_tree"|"utility"

        -- 优先级从高到低，第一个满足条件的执行
        priorities = {
            {
                name = "紧急逃脱",
                conditions = {
                    { type = "hp_below", percent = 25 },
                    { type = "has_spell", spellId = "plane_shift" },
                },
                actions = {
                    { type = "cast_spell", spellId = "plane_shift", target = "self" },
                },
            },
            {
                name = "保持距离",
                conditions = {
                    { type = "nearest_enemy_distance", op = "<=", value = 2 },
                    { type = "has_movement" },
                },
                actions = {
                    { type = "move_away", distance = "max" },
                },
            },
            {
                name = "力墙术分割",
                conditions = {
                    { type = "coven_active" },
                    { type = "has_coven_slot", level = 5 },
                    { type = "enemies_clustered", count = 2, radius = 3 },
                },
                actions = {
                    { type = "cast_coven_spell", spellId = "wall_of_force", target = "cluster_center" },
                },
            },
            {
                name = "闪电箭",
                conditions = {
                    { type = "coven_active" },
                    { type = "has_coven_slot", level = 3 },
                    { type = "enemies_in_line", count = 1 },
                },
                actions = {
                    { type = "cast_coven_spell", spellId = "lightning_bolt", target = "best_line" },
                },
            },
            {
                name = "默认攻击",
                conditions = { { type = "always" } },
                actions = {
                    { type = "move_toward", target = "nearest_enemy" },
                    { type = "cast_spell", spellId = "magic_missile", target = "nearest_enemy" },
                },
            },
        },

        -- 反应策略
        reactions = {
            {
                trigger = "onEnemyDeclareSpell",
                conditions = {
                    { type = "has_spell", spellId = "counterspell" },
                    { type = "has_reaction" },
                    { type = "spell_value_threshold", minLevel = 3 },
                },
                action = { type = "cast_counter", spellId = "counterspell" },
            },
        },
    },
}
```

### AI 条件类型清单

| condition.type | 说明 | 参数 |
|---------------|------|------|
| `always` | 总是满足 | - |
| `hp_below` | HP 低于百分比 | `percent` |
| `hp_above` | HP 高于百分比 | `percent` |
| `has_spell` | 拥有可用法术 | `spellId` |
| `has_coven_slot` | 有集会法术位 | `level` |
| `has_movement` | 有剩余移动 | - |
| `has_action` | 有剩余动作 | - |
| `has_reaction` | 有剩余反应 | - |
| `coven_active` | 集会是否激活 | - |
| `nearest_enemy_distance` | 最近敌人距离 | `op`, `value` |
| `enemies_clustered` | 敌人聚集 | `count`, `radius` |
| `enemies_in_line` | 敌人在直线上 | `count` |
| `target_has_condition` | 目标有某状态 | `conditionId` |
| `spell_value_threshold` | 被反制法术等级 | `minLevel` |

### AI 动作类型清单

| action.type | 说明 | 参数 |
|------------|------|------|
| `cast_spell` | 施放法术 | `spellId`, `target` |
| `cast_coven_spell` | 施放集会法术 | `spellId`, `target` |
| `cast_counter` | 施放反制 | `spellId` |
| `attack` | 武器攻击 | `target` |
| `move_toward` | 向目标移动 | `target` |
| `move_away` | 远离目标 | `distance` |
| `use_item` | 使用物品 | `itemId`, `target` |
| `use_feature` | 使用特性 | `featureId`, `target` |
| `end_turn` | 结束回合 | - |

---

## 8. 遭遇配置（encounters.lua）

```lua
return {
    hag_coven_encounter = {
        id = "hag_coven_encounter",
        name = "鬼婆集会遭遇",
        description = "三位冒险者面对鬼婆集会的黑暗仪式",

        -- 地图
        map = {
            id = "cursed_forest",
            width = 40,
            height = 50,
            -- 地形/障碍由 GridMap 加载
        },

        -- 参战单位
        participants = {
            -- 玩家方
            { templateId = "elven_wizard",    startX = 20, startY = 45 },
            { templateId = "human_cleric",    startX = 18, startY = 44 },
            { templateId = "halfling_rogue",  startX = 22, startY = 44 },
            -- 敌方
            { templateId = "night_hag",       startX = 28, startY = 30 },
            { templateId = "green_hag",       startX = 12, startY = 30 },
            { templateId = "sea_hag",         startX = 8,  startY = 45 },
        },

        -- 特殊规则
        rules = {
            covenEnabled = true,           -- 集会机制
            covenMembers = { "night_hag", "green_hag", "sea_hag" },
            -- covenSpellSlots 共享
        },

        -- 胜利条件
        victory = {
            { type = "all_enemies_defeated" },
        },
        defeat = {
            { type = "all_players_defeated" },
        },
    },
}
```

---

## 9. 约束

1. **数据文件不 require 引擎模块**：纯 table，可独立加载
2. **引用用字符串 ID**：`spellId = "fireball"`，不用直接引用
3. **效果声明式**：`effects` 数组描述"做什么"，不描述"怎么做"
4. **引擎层有 Resolver**：`SpellResolver` / `ItemResolver` 读取 effects 声明，生成对应 RuleStep
5. **新增法术/物品/怪物只改数据文件**：不改引擎代码

---

*最后更新: 2026-03-02*
