# 物品、装备与角色穿戴系统设计案

> 基于 DnD 5e 规则，融入现有 EC 架构（Entity + Component + Condition + RuleStep）

---

## 目录

1. [概念总览](#1-概念总览)
2. [物品系统](#2-物品系统)
3. [装备系统](#3-装备系统)
4. [背包系统（InventoryComp）](#4-背包系统inventorycomp)
5. [穿戴系统（EquipmentComp）](#5-穿戴系统equipmentcomp)
6. [属性重算管线](#6-属性重算管线)
7. [UI 设计](#7-ui-设计)
8. [数据结构速查](#8-数据结构速查)

---

## 1. 概念总览

### 1.1 核心概念层次

```
Item（物品）
  ├── Consumable（消耗品）     → 使用后消失，触发一次性效果
  ├── Gear（装备）             → 穿戴后持续赋予效果
  │     ├── Weapon（武器）     → 影响攻击/伤害
  │     ├── Armor（护甲）      → 影响 AC
  │     ├── Shield（盾牌）     → 影响 AC
  │     └── Accessory（饰品）  → 各种特殊效果
  └── Miscellaneous（杂项）    → 任务道具、材料等，无战斗效果
```

### 1.2 系统关系图

```
┌─────────────┐     ┌──────────────┐     ┌────────────────┐
│ data/       │     │ Components   │     │ RuleSteps      │
│ items.lua   │────▶│ InventoryComp│────▶│ EquipStep      │
│             │     │ EquipmentComp│     │ UseItemStep    │
└─────────────┘     └──────┬───────┘     │ RecalcStatStep │
                           │             └────────────────┘
                           ▼
                    ┌──────────────┐
                    │ CharacterComp│  ← 属性重算后写回
                    │ ConditionComp│  ← 装备授予 Condition
                    └──────────────┘
```

### 1.3 设计原则

| 原则 | 说明 |
|------|------|
| **数据驱动** | 所有物品定义在 `data/items.lua`，修改数据即可新增物品 |
| **组件分离** | InventoryComp（背包）和 EquipmentComp（穿戴栏位）分离 |
| **效果统一** | 装备效果通过已有 Condition 系统实现，无需新的修改器管线 |
| **三层属性** | CharacterComp 区分 base → equipped → combat 三层数据（详见 §1.4） |
| **过期重算** | Condition 过期不做逆运算，而是从 base 层重新逐层计算，避免复杂 Bug |

### 1.4 三层属性模型（CharacterComp 数据分层）

> **核心思想**：区分"原始数据"、"装备后数据"、"战斗中数据"三层，避免增减值导致的复杂 Bug。

#### 三层定义

```
Layer 0: base（原始基础值）
  │  角色创建时的裸属性（来自 data/characters.lua 模板）
  │  永远不会被装备或 Condition 修改
  │
  ├── base.attributes = {16, 14, 12, 10, 13, 8}
  ├── base.ac = 10  (无甲基础)
  ├── base.speed = 6
  ├── base.attackBonus = 0  (不含任何加值)
  ├── base.damageDice = nil  (无武器)
  └── base.saveProficiencies = {"WIS", "CHA"}

Layer 1: equipped（穿戴后静态值）
  │  = base + 装备带来的属性修正
  │  穿戴/脱下装备时重算（从 base 重算，非增量）
  │
  ├── equipped.ac = 18  (板甲) + 2 (盾牌) = 20
  ├── equipped.attackBonus = base.STR_mod + profBonus + weapon.enchantment
  ├── equipped.damageDice = weapon.damage + enchantment.bonus
  └── equipped.speed = base.speed + boots_bonus

Layer 2: combat（战斗中动态值）
  │  = equipped + 活跃 Condition 的临时修正
  │  Condition 增加/过期时重算（从 equipped 重算，非增量）
  │
  ├── combat.ac = equipped.ac + 5 (护盾术) + 2 (信仰护盾)
  ├── combat.attackBonus = equipped.attackBonus + 1d4 (祝福术上下文)
  └── combat.speed = equipped.speed  (若无减速 Condition)
```

#### 存储结构（CharacterComp 改造）

```lua
---@class CharacterComp (改造后)
{
    -- Layer 0: 原始基础值（只读，角色创建后不变）
    base = {
        attributes = {16, 14, 12, 10, 13, 8},
        ac = 10,
        speed = 6,
        saveProficiencies = {"WIS", "CHA"},
        -- ... 其他原始值
    },

    -- Layer 1: 穿戴后静态值（穿戴/脱下时从 base 重算）
    equipped = {
        ac = 20,             -- base + 护甲 + 盾牌
        attackBonus = 9,     -- base.STR_mod + profBonus + enchant
        damageDice = {...},
        speed = 6,
        attributes = {16, 14, 12, 10, 13, 8},  -- 若有属性加成装备
        -- ... 其他静态值
    },

    -- Layer 2: 战斗中动态值（Condition 变化时从 equipped 重算）
    -- 这是对外暴露的"当前生效值"
    ac = 25,                -- equipped.ac + 护盾术 + 信仰护盾
    attackBonus = 9,        -- equipped.attackBonus (无临时加值时与equipped相同)
    damageDice = {...},
    speed = 6,
    attributes = {18, 14, 12, 10, 13, 8},  -- 例：力量药水+2
    -- ... 其他动态值
}
```

> **对外接口不变**：现有代码读取 `charComp.ac`、`charComp.attackBonus` 等字段，读到的就是 Layer 2 combat 值。无需修改已有的 AttackStep / DamageStep 等消费端。

#### 重算规则

| 触发事件 | 重算范围 | 说明 |
|---------|---------|------|
| 穿戴/脱下装备 | **Layer 1 + Layer 2** | 从 base 重算 equipped，再从 equipped 重算 combat |
| Condition 新增 | **仅 Layer 2** | 从 equipped 重算 combat（不修改 equipped） |
| Condition 过期/移除 | **仅 Layer 2** | 从 equipped 重算 combat（**不做逆运算**） |
| 角色升级（未来） | **Layer 0 + 1 + 2** | 修改 base，然后逐层重算 |

#### 为什么不做逆运算？

```
❌ 增减值方案（容易出 Bug）：
  力量药水生效 → attributes[1] += 2  (变成 18)
  力量药水过期 → attributes[1] -= 2  (变回 16)
  
  问题场景：
  1. 先喝力量药水 (+2) → STR=18
  2. 再喝巨人药水 (设为21) → STR=21
  3. 力量药水过期 (-2) → STR=19 ← 错了！应该是 21
  
  根本原因：多个 Condition 之间可能有覆盖（非叠加）关系，
  逆运算无法正确处理"设为固定值"类效果与"增减值"效果的交叉。

✅ 从基础重算方案（本设计）：
  力量药水过期 → 从 equipped.attributes[1] = 16 重新走一遍所有活跃 Condition
  → 巨人药水仍在，设为 21 → STR=21 ✓
```

#### 重算函数伪代码

```lua
--- 从 equipped 层重算 combat 层（Layer 2）
function RecalcStatStep:recalcCombat(entity)
    local base = entity:character().base
    local eq   = entity:character().equipped
    local char = entity:character()  -- Layer 2 直接字段

    -- 1. 先将 combat 值重置为 equipped 值
    char.ac = eq.ac
    char.speed = eq.speed
    char.attackBonus = eq.attackBonus
    char.damageDice = shallowCopy(eq.damageDice)
    for i = 1, 6 do
        char.attributes[i] = eq.attributes[i]
    end

    -- 2. 逐个应用活跃 Condition 的静态修正
    local conditions = entity:conditions():getByInterest(CI_STAT_MODIFY)
    for _, cond in ipairs(conditions) do
        if cond.modifyStat then
            cond:modifyStat(char)  -- 直接修改 char 的 Layer 2 字段
        end
    end

    -- 3. 重新计算派生值（attribModifiers, saveModifiers 等）
    for i = 1, 6 do
        char.attribModifiers[i] = math.floor((char.attributes[i] - 10) / 2)
    end
    -- ...
end
```

> **注意**：AttackContext / DamageContext 中的"动态上下文修正"（如祝福术的 +1d4 攻击骰）仍走现有的 `modify(ctx)` 钩子，不在 Layer 2 存储。Layer 2 只存储"静态持续修正"（如 AC 加值、属性值变化）。

---

## 2. 物品系统

### 2.1 物品数据结构 (`data/items.lua`)

```lua
---@class ItemDef
---@field id string              唯一标识
---@field name string            显示名称
---@field description string     描述文本
---@field category string        "weapon"|"armor"|"shield"|"accessory"|"consumable"|"misc"
---@field weight number           重量（磅）
---@field rarity string          "common"|"uncommon"|"rare"|"very_rare"|"legendary"
---@field icon string|nil        图标资源路径
---@field stackable boolean      是否可堆叠（消耗品通常可以）
---@field maxStack number        最大堆叠数（默认 1）
---@field value number|nil       金币价值
```

### 2.2 物品分类定义

#### 消耗品（Consumable）

```lua
---@class ConsumableDef : ItemDef
---@field useAction string       "action"|"bonusAction"|"free" 使用消耗的动作类型
---@field charges number|nil     充能次数（nil = 单次消耗后销毁）
---@field effects ItemEffect[]   使用效果列表

---@class ItemEffect
---@field type string            "heal"|"damage"|"applyCondition"|"removeCondition"|"restoreSlot"|"custom"
---@field target string          "self"|"single"|"allies"|"aoe"
---@field heal table|nil         {count, sides, bonus}
---@field damage table|nil       {count, sides, bonus, type}
---@field conditionId string|nil 施加的 Condition ID
---@field conditionDuration number|nil
---@field custom string|nil      自定义效果 ID（交给 ItemEffectResolver 处理）
```

示例：

```lua
items["potion_of_healing"] = {
    id = "potion_of_healing",
    name = "治疗药水",
    description = "饮用后恢复 2d4+2 HP",
    category = "consumable",
    weight = 0.5,
    rarity = "common",
    stackable = true,
    maxStack = 10,
    useAction = "bonusAction",
    effects = {
        { type = "heal", target = "self", heal = { count = 2, sides = 4, bonus = 2 } },
    },
}

items["scroll_of_fireball"] = {
    id = "scroll_of_fireball",
    name = "火球术卷轴",
    description = "使用后释放火球术（3环）",
    category = "consumable",
    weight = 0,
    rarity = "uncommon",
    stackable = false,
    useAction = "action",
    effects = {
        { type = "castSpell", spellId = "fireball", castLevel = 3 },
    },
}
```

#### 装备（Gear） — 详见第 3 节

#### 杂项（Misc）

```lua
items["quest_gem"] = {
    id = "quest_gem",
    name = "暗影宝石",
    description = "鬼婆集会仪式所需的宝石",
    category = "misc",
    weight = 1,
    rarity = "rare",
    stackable = false,
}
```

### 2.3 物品实例 vs 物品定义

**ItemDef**（`data/items.lua` 中的数据）是**模板**，背包中实际持有的是 **ItemInstance**：

```lua
---@class ItemInstance
---@field itemId string          引用 data/items.lua 的 key
---@field instanceId number      唯一实例 ID（BattleBase.nextId()）
---@field quantity number        堆叠数量（非堆叠物品 = 1）
---@field chargesLeft number|nil 剩余充能（可消耗品）
---@field equipped boolean       是否已穿戴（装备专用）
---@field enchantments table|nil 附魔/词缀（扩展用，阶段一忽略）
```

**为什么分离**：同一个 "治疗药水" 模板可在多个角色背包中各有不同数量的实例。

---

## 3. 装备系统

### 3.1 装备槽位定义

遵循 DnD 5e 标准穿戴规则：

| 槽位 ID | 名称 | 数量上限 | 说明 |
|---------|------|---------|------|
| `mainHand` | 主手 | 1 | 单手武器、双手武器（占主手+副手） |
| `offHand` | 副手 | 1 | 轻武器（双持）、盾牌、法器 |
| `armor` | 护甲 | 1 | 轻甲/中甲/重甲 |
| `helmet` | 头部 | 1 | 头盔、王冠、面具 |
| `cloak` | 披风 | 1 | 斗篷、披肩 |
| `gloves` | 手部 | 1 | 手套、护腕 |
| `boots` | 足部 | 1 | 靴子、护胫 |
| `ring` | 戒指 | 2 | DnD 规则：最多戴 2 枚 |
| `amulet` | 项链 | 1 | 护符、项链 |
| `belt` | 腰带 | 1 | 腰带、腰包 |

```lua
---@alias SlotId "mainHand"|"offHand"|"armor"|"helmet"|"cloak"|"gloves"|"boots"|"ring1"|"ring2"|"amulet"|"belt"
```

### 3.2 武器装备数据（多模式设计）

> **核心改动**：武器模板存储多套使用模式（`usageModes`），运行时根据穿戴状态、玩家选择自动或手动确定当前使用模式。

#### 武器使用模式分类

| 属性 | 含义 | 多模式行为 |
|------|------|-----------|
| `versatile` | 两用武器 | 单手持握用 `oneHand` 模式，副手空时可选 `twoHand` 模式（伤害更高） |
| `thrown` | 投掷武器 | 近战用 `melee` 模式，投掷用 `ranged` 模式（战斗 UI 显示两个动作条目） |
| `finesse` | 灵巧武器 | 自动选择 STR/DEX 中较高者（运行时自动判断，不需要显式模式切换） |

#### 数据结构

```lua
---@class WeaponItemDef : ItemDef
---@field slot string                 "mainHand"（武器固定主手）
---@field baseWeapon string           引用 data/weapons.lua 的 key
---@field enchantment table|nil       {attackBonus, damageBonus, extraDamage}
---@field requiresProficiency string|nil "simple"|"martial"
---@field grantedConditions string[]|nil 穿戴时授予的 Condition ID 列表
---@field usageModes table<string, WeaponUsageMode>  多模式数据（详见下方）
---@field defaultMode string          默认使用模式 key

---@class WeaponUsageMode
---@field label string               UI 显示名称（如 "单手挥砍"、"投掷"）
---@field abilityMod string           "STR"|"DEX"|"finesse"|"CHA" 使用的属性
---@field damage table                {count, sides, bonus, type} 伤害骰
---@field range string                "melee"|"ranged"
---@field twoHanded boolean           是否占用双手
---@field actionType string|nil       "attack"|"throw" 动作类型（影响 UI 按钮）
---@field consumeOnUse boolean|nil    使用后是否消耗（投掷武器投出去会消耗）
---@field maxRange number|nil         最大射程（格，投掷/远程专用）
---@field normalRange number|nil      常规射程（格，超出则劣势）
```

#### 模式选择规则

```
武器模式决策流程：

1. finesse 武器：
   → 运行时自动比较 STR_mod 和 DEX_mod，取高者
   → 无需 UI 交互，透明处理
   → abilityMod 字段设为 "finesse"（RecalcStatStep 特殊处理）

2. versatile 武器（两用）：
   → 检查 EquipmentComp.slots.offHand
   ├── offHand 有装备（盾牌/轻武器）→ 强制 "oneHand" 模式
   └── offHand 为空 → 默认 "twoHand" 模式（玩家可在 UI 切回单手）
   → EquipStep 穿戴/脱下副手时自动重选模式

3. thrown 武器（投掷）：
   → 战斗 UI 显示两个攻击按钮："近战攻击" + "投掷"
   → 玩家手动选择使用哪个
   → 投掷消耗该武器（quantity -= 1，若为最后一把则卸下）
```

#### 示例

```lua
-- 两用武器：长剑（单手 1d8 / 双手 1d10）
items["longsword_plus_1"] = {
    id = "longsword_plus_1",
    name = "精制长剑 +1",
    description = "攻击和伤害 +1 的魔法长剑。两用：可双手持握。",
    category = "weapon",
    weight = 3,
    rarity = "uncommon",
    slot = "mainHand",
    baseWeapon = "longsword",
    enchantment = {
        attackBonus = 1,
        damageBonus = 1,
    },
    defaultMode = "oneHand",
    usageModes = {
        oneHand = {
            label = "单手挥砍",
            abilityMod = "STR",
            damage = { count = 1, sides = 8, bonus = 0, type = "slashing" },
            range = "melee",
            twoHanded = false,
        },
        twoHand = {
            label = "双手挥砍",
            abilityMod = "STR",
            damage = { count = 1, sides = 10, bonus = 0, type = "slashing" },
            range = "melee",
            twoHanded = true,
        },
    },
}

-- 投掷武器：标枪（近战 1d6 / 投掷 1d6，射程不同）
items["javelin"] = {
    id = "javelin",
    name = "标枪",
    description = "可近战攻击，也可投掷。",
    category = "weapon",
    weight = 2,
    rarity = "common",
    stackable = true,        -- 标枪可堆叠
    maxStack = 5,
    slot = "mainHand",
    baseWeapon = "javelin",
    defaultMode = "melee",
    usageModes = {
        melee = {
            label = "近战刺击",
            abilityMod = "STR",
            damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
            range = "melee",
            twoHanded = false,
            actionType = "attack",
        },
        throw = {
            label = "投掷",
            abilityMod = "STR",
            damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
            range = "ranged",
            twoHanded = false,
            actionType = "throw",
            consumeOnUse = true,   -- 投掷后消耗
            normalRange = 6,       -- 30ft = 6格
            maxRange = 24,         -- 120ft = 24格
        },
    },
}

-- 灵巧武器：细剑（自动选 STR/DEX 较高者）
items["rapier_of_venom"] = {
    id = "rapier_of_venom",
    name = "毒蛇细剑",
    description = "灵巧武器，可用力量或敏捷。额外 1d6 毒素伤害。",
    category = "weapon",
    weight = 2,
    rarity = "rare",
    slot = "mainHand",
    baseWeapon = "rapier",
    enchantment = {
        attackBonus = 1,
        damageBonus = 0,
        extraDamage = { count = 1, sides = 6, bonus = 0, type = "poison" },
    },
    defaultMode = "default",
    usageModes = {
        default = {
            label = "刺击",
            abilityMod = "finesse",    -- 运行时自动选 max(STR, DEX)
            damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
            range = "melee",
            twoHanded = false,
        },
    },
}

-- 匕首：灵巧 + 投掷 + 轻型（三重属性）
items["dagger_plus_1"] = {
    id = "dagger_plus_1",
    name = "精制匕首 +1",
    description = "灵巧、轻型、可投掷。",
    category = "weapon",
    weight = 1,
    rarity = "uncommon",
    stackable = true,
    maxStack = 5,
    slot = "mainHand",
    baseWeapon = "dagger",
    enchantment = { attackBonus = 1, damageBonus = 1 },
    defaultMode = "melee",
    usageModes = {
        melee = {
            label = "近战刺击",
            abilityMod = "finesse",    -- max(STR, DEX)
            damage = { count = 1, sides = 4, bonus = 0, type = "piercing" },
            range = "melee",
            twoHanded = false,
            actionType = "attack",
        },
        throw = {
            label = "投掷",
            abilityMod = "finesse",    -- 投掷匕首也可用 DEX
            damage = { count = 1, sides = 4, bonus = 0, type = "piercing" },
            range = "ranged",
            twoHanded = false,
            actionType = "throw",
            consumeOnUse = true,
            normalRange = 4,           -- 20ft
            maxRange = 12,             -- 60ft
        },
    },
}

-- 非多模式武器：巨剑（纯双手）
items["greatsword_of_flame"] = {
    id = "greatsword_of_flame",
    name = "炎之巨剑",
    description = "额外造成 1d6 火焰伤害",
    category = "weapon",
    weight = 6,
    rarity = "rare",
    slot = "mainHand",
    baseWeapon = "greatsword",
    enchantment = {
        attackBonus = 1,
        damageBonus = 1,
        extraDamage = { count = 1, sides = 6, bonus = 0, type = "fire" },
    },
    defaultMode = "default",
    usageModes = {
        default = {
            label = "双手挥砍",
            abilityMod = "STR",
            damage = { count = 2, sides = 6, bonus = 0, type = "slashing" },
            range = "melee",
            twoHanded = true,
        },
    },
}
```

#### 运行时当前模式存储

```lua
-- EquipmentComp 新增字段
---@field currentWeaponMode string|nil  当前武器使用模式 key（如 "oneHand"、"throw"）

-- 获取当前生效的武器模式
function EquipmentComp:getCurrentWeaponMode()
    local weapon = self.slots.mainHand
    if not weapon then return nil end
    local itemDef = Items.get(weapon.itemId)
    local modeKey = self.currentWeaponMode or itemDef.defaultMode
    return itemDef.usageModes[modeKey], modeKey
end
```

#### 对战斗 UI 的影响

```
武器有多个 actionType 不同的模式时（如标枪的 melee + throw）：
  → 战斗 UI 的动作栏显示多个攻击按钮
  → 每个按钮对应一个 usageMode
  → 玩家点击哪个按钮，就用哪个模式发起 AttackCommand

武器只有 versatile 差异时（如长剑的 oneHand + twoHand）：
  → 根据副手状态自动选择，不显示额外按钮
  → 但可在武器详情面板提供手动切换开关
```

### 3.3 护甲装备数据

```lua
---@class ArmorItemDef : ItemDef
---@field slot string            "armor"
---@field armorType string       "light"|"medium"|"heavy"
---@field baseAC number          基础 AC
---@field dexBonus string        "full"|"capped2"|"none" DEX 加值模式
---@field strengthReq number|nil 力量需求（不满足时速度 -10ft）
---@field stealthDisadvantage boolean  潜行劣势
---@field requiresProficiency string   "light"|"medium"|"heavy"
---@field enchantment table|nil  {acBonus}
```

DnD 5e AC 计算规则：

| 护甲类型 | 基础 AC | DEX 加值 | 示例 |
|---------|---------|---------|------|
| 无甲 | 10 | 全部 DEX | 法师 |
| 轻甲 | 11-12 | 全部 DEX | 皮甲(11), 镶嵌皮甲(12) |
| 中甲 | 12-15 | DEX 上限 +2 | 锁子甲(13), 半板甲(15) |
| 重甲 | 14-18 | 无 DEX | 链甲(16), 板甲(18) |
| 盾牌 | +2 | — | 盾牌(+2 AC) |

示例：

```lua
items["plate_armor"] = {
    id = "plate_armor",
    name = "板甲",
    description = "AC 18, 需要 15 力量",
    category = "armor",
    weight = 65,
    rarity = "common",
    slot = "armor",
    armorType = "heavy",
    baseAC = 18,
    dexBonus = "none",
    strengthReq = 15,
    stealthDisadvantage = true,
    requiresProficiency = "heavy",
}

items["shield"] = {
    id = "shield",
    name = "盾牌",
    description = "AC +2",
    category = "shield",
    weight = 6,
    rarity = "common",
    slot = "offHand",
    acBonus = 2,
    requiresProficiency = "shield",
}
```

### 3.4 饰品装备数据

```lua
---@class AccessoryItemDef : ItemDef
---@field slot SlotId            穿戴槽位
---@field attunement boolean     是否需要同调（DnD 规则：最多 3 个同调）
---@field grantedConditions string[]  穿戴时授予的 Condition
---@field statModifiers table|nil     直接属性修正
```

示例：

```lua
items["ring_of_protection"] = {
    id = "ring_of_protection",
    name = "防护戒指",
    description = "AC +1, 豁免 +1",
    category = "accessory",
    weight = 0,
    rarity = "rare",
    slot = "ring",
    attunement = true,
    grantedConditions = { "ring_of_protection" },
    -- 对应 condition_templates 中定义效果：AC+1, 所有豁免+1
}

items["boots_of_speed"] = {
    id = "boots_of_speed",
    name = "疾行靴",
    description = "奖励动作激活，速度翻倍，持续 10 分钟",
    category = "accessory",
    weight = 1,
    rarity = "rare",
    slot = "boots",
    attunement = true,
    grantedConditions = { "boots_of_speed_passive" },
    -- 被动效果或激活能力
}
```

### 3.5 穿戴前置条件

```lua
---@class EquipRequirement
---@field proficiency string|nil      "simple"|"martial"|"light"|"medium"|"heavy"|"shield"
---@field minStrength number|nil      最低力量（不满足 → 速度 -2 格）
---@field minAttribute table|nil      {index, value} 属性最低要求
---@field tags string[]|nil           角色需要具有的 tag（如 "spellcaster"）
---@field attunementSlot boolean      是否消耗同调槽
```

---

## 4. 背包系统（InventoryComp）

### 4.1 组件结构

```lua
---@class InventoryComp
---@field _type "InventoryComp"
---@field items ItemInstance[]       所有持有的物品（含已穿戴的）
---@field maxWeight number           最大承重（基于力量：STR × 15 磅）
---@field gold number                持有金币

-- 计算属性（从 items 实时派生）：
-- currentWeight : number     当前总重量
-- isOverweight  : boolean    是否超重
```

### 4.2 承重规则（DnD 5e 负重变体）

| 条件 | 阈值 | 效果 |
|------|------|------|
| 正常 | ≤ STR × 15 | 无影响 |
| 超重 | > STR × 15 | 获得 `encumbered` Condition |

`encumbered` Condition 的效果（后续系统实现，这里先注册占位）：
- 移动速度减半
- 攻击和体质豁免劣势
- 力量/敏捷检定劣势

### 4.3 核心方法

```lua
--- 添加物品到背包
---@param itemId string      物品定义 ID
---@param quantity number    数量（默认 1）
---@return boolean, string   成功/失败, 原因
function InventoryComp:addItem(itemId, quantity)

--- 移除物品（使用/丢弃/出售）
---@param instanceId number  物品实例 ID
---@param quantity number    数量
---@return ItemInstance|nil  被移除的实例（用于转移给其他角色）
function InventoryComp:removeItem(instanceId, quantity)

--- 使用消耗品（触发效果 → 交给 UseItemStep）
---@param instanceId number
---@return boolean, string
function InventoryComp:useItem(instanceId)

--- 获取当前总重量
---@return number
function InventoryComp:getCurrentWeight()

--- 获取所有可见物品（排除已穿戴的装备）
---@return ItemInstance[]
function InventoryComp:getVisibleItems()

--- 获取已穿戴的装备列表
---@return ItemInstance[]
function InventoryComp:getEquippedItems()

--- 按分类筛选
---@param category string
---@return ItemInstance[]
function InventoryComp:getItemsByCategory(category)
```

### 4.4 超重检测流程

```
物品增减事件（addItem / removeItem / equip / unequip）
  ↓
重算 currentWeight = Σ(item.weight × item.quantity)
  ↓
检测 currentWeight > maxWeight ?
  ├── 是 且 无 encumbered → ConditionComp:add("encumbered")
  └── 否 且 有 encumbered → ConditionComp:remove("encumbered")
```

此逻辑封装在 `InventoryComp:_checkWeight()` 中，在每次物品增删后自动调用。

---

## 5. 穿戴系统（EquipmentComp）

### 5.1 组件结构

```lua
---@class EquipmentComp
---@field _type "EquipmentComp"
---@field slots table<SlotId, ItemInstance|nil>  各槽位装备
---@field attunedCount number                    当前同调数
---@field maxAttunement number                   最大同调数（默认 3）
---@field proficiencies table<string, boolean>   熟练类型集合

-- slots 初始化：
-- {
--     mainHand = nil,
--     offHand  = nil,
--     armor    = nil,
--     helmet   = nil,
--     cloak    = nil,
--     gloves   = nil,
--     boots    = nil,
--     ring1    = nil,
--     ring2    = nil,
--     amulet   = nil,
--     belt     = nil,
-- }
```

### 5.2 穿戴与脱下流程

#### 穿戴

```
玩家请求穿戴 itemInstance → EquipCommand
  ↓
EquipStep (RuleStep) 执行：
  1. 校验前置条件
     ├── 物品是否在背包中？
     ├── 物品 category 是否为装备类型？
     ├── 角色是否有对应熟练？（不满足 → 可穿戴但无熟练加值）
     ├── 同调需求是否满足？（attunedCount < maxAttunement）
     └── 槽位冲突处理（见 5.3）
  2. 处理槽位冲突
     └── 若目标槽位已有装备 → 先自动脱下旧装备
  3. 执行穿戴
     a. EquipmentComp.slots[slot] = itemInstance
     b. itemInstance.equipped = true
     c. 施加装备的 grantedConditions
     d. 如需同调：attunedCount += 1
  4. 触发属性重算（RecalcStatStep）
  5. 触发超重检测
  6. 发布 EquipEvent（表现层用）
```

#### 脱下

```
玩家请求脱下槽位装备 → UnequipCommand
  ↓
UnequipStep (RuleStep) 执行：
  1. 校验槽位是否有装备
  2. 执行脱下
     a. EquipmentComp.slots[slot] = nil
     b. itemInstance.equipped = false
     c. 移除装备的 grantedConditions
     d. 如已同调：attunedCount -= 1
  3. 触发属性重算（RecalcStatStep）
  4. 触发超重检测
  5. 发布 UnequipEvent（表现层用）
```

### 5.3 槽位冲突规则

| 场景 | 处理 |
|------|------|
| 穿戴主手武器，主手已有武器 | 自动脱下旧武器 |
| 穿戴**双手武器** | 自动脱下主手 + 副手（盾牌/轻武器） |
| 穿戴盾牌到副手，已持双手武器 | 拒绝：先脱下双手武器 |
| 穿戴戒指，ring1 和 ring2 都满 | 提示选择替换哪一枚 |
| 穿戴护甲，已穿护甲 | 自动脱下旧护甲 |

### 5.4 核心方法

```lua
--- 穿戴装备
---@param itemInstance ItemInstance
---@param slotOverride SlotId|nil  指定槽位（戒指需要选 ring1/ring2）
---@return boolean, string
function EquipmentComp:equip(itemInstance, slotOverride)

--- 脱下装备
---@param slotId SlotId
---@return ItemInstance|nil  被脱下的物品实例
function EquipmentComp:unequip(slotId)

--- 获取指定槽位装备
---@param slotId SlotId
---@return ItemInstance|nil
function EquipmentComp:getSlot(slotId)

--- 获取当前武器（主手）
---@return ItemInstance|nil, table|nil  物品实例, 武器定义
function EquipmentComp:getMainWeapon()

--- 获取当前 AC（从护甲+盾牌+DEX+条件计算）
---@param entity table Entity
---@return number  计算后的 AC
function EquipmentComp:computeAC(entity)

--- 获取主手攻击加值和伤害骰
---@param entity table Entity
---@return number, table  attackBonus, damageDice
function EquipmentComp:computeAttack(entity)

--- 检查是否有某类型熟练
---@param profType string
---@return boolean
function EquipmentComp:hasProficiency(profType)

--- 获取所有穿戴中装备的总重量
---@return number
function EquipmentComp:getEquippedWeight()
```

---

## 6. 属性重算管线（三层模型）

> 与 §1.4 三层属性模型配合。所有重算都是"从更低层完全重算"，**不做逆运算**。

### 6.1 重算触发时机与范围

| 触发事件 | 重算层级 | 调用入口 |
|---------|---------|---------|
| 穿戴/脱下装备 | Layer 1 + Layer 2 | EquipStep / UnequipStep 末尾 |
| Condition 增加 | Layer 2 | ConditionComp:add() 末尾 |
| Condition 过期/移除 | Layer 2 | ConditionComp:remove() / removeExpired() 末尾 |
| 实体初始创建 | Layer 0 → 1 → 2 | Entity.fromTemplate 末尾 |
| 角色升级（未来） | Layer 0 → 1 → 2 | LevelUpStep |

### 6.2 Layer 1 重算：equipped = f(base, 装备)

#### AC 公式

```
从 base 开始：
  if 穿戴护甲 then
    if armorType == "heavy" then
      equipped.ac = armor.baseAC
    elseif armorType == "medium" then
      equipped.ac = armor.baseAC + min(base.DEX_mod, 2)
    elseif armorType == "light" then
      equipped.ac = armor.baseAC + base.DEX_mod
    end
  else
    equipped.ac = 10 + base.DEX_mod
  end

  + 盾牌 AC 加值（通常 +2）
  + 护甲附魔 acBonus
  + 装备 grantedConditions 中的静态 AC 加值（防护戒指 +1 等）
  -- 注意：DnD 5e 同名效果不叠加
```

#### 攻击加值公式

```
equipped.attackBonus = abilityMod + proficiencyBonus + weapon.enchantment.attackBonus

abilityMod 取决于武器使用模式（详见 §3.2 武器多模式）：
  当前选择的 usageMode 决定用哪个属性修正值
  （从 base.attributes 计算，不受 Condition 影响）
```

#### 属性值

```
equipped.attributes[i] = base.attributes[i] + 装备的属性加成
  例：力量腰带 → equipped.attributes[1] = base.attributes[1] + bonus
  或：力量腰带(设定型) → equipped.attributes[1] = max(base, 设定值)
```

### 6.3 Layer 2 重算：combat = f(equipped, 活跃Conditions)

```lua
--- 从 equipped 层重算 combat 层
function RecalcStatStep:recalcCombat(entity)
    local char = entity:character()
    local eq   = char.equipped

    -- Step 1: 重置 combat 值 = equipped 值
    char.ac = eq.ac
    char.speed = eq.speed
    char.attackBonus = eq.attackBonus
    char.damageDice = shallowCopy(eq.damageDice)
    for i = 1, 6 do
        char.attributes[i] = eq.attributes[i]
    end

    -- Step 2: 遍历所有活跃 Condition，应用静态修正
    --         注意：这里重新应用所有 Condition，而非增量
    local conditions = entity:conditions():getByInterest(CI_STAT_MODIFY)
    for _, cond in ipairs(conditions) do
        if cond.modifyStat then
            cond:modifyStat(char)
        end
    end

    -- Step 3: 重算派生值
    for i = 1, 6 do
        char.attribModifiers[i] = math.floor((char.attributes[i] - 10) / 2)
    end
    char.saveModifiers = computeSaveModifiers(char)
    char.initiative = char.attribModifiers[2]  -- DEX mod
    char.passivePerception = 10 + char.attribModifiers[5]  -- WIS mod
end
```

#### Condition.modifyStat 示例

```lua
-- 护盾术：AC +5（静态修正，存储在 Layer 2）
shield_condition.modifyStat = function(self, char)
    char.ac = char.ac + 5
end

-- 巨人力量药水：STR 设为 21（覆盖型）
giant_strength.modifyStat = function(self, char)
    char.attributes[1] = math.max(char.attributes[1], 21)
end

-- 法师护甲：AC = 13 + DEX（覆盖 base AC 计算）
mage_armor.modifyStat = function(self, char)
    -- 仅在无护甲时生效（equipped.ac == 10 + DEX_mod 表示无甲）
    local dexMod = char.attribModifiers[2]
    local unarmoredAC = 10 + dexMod
    if char.equipped.ac == unarmoredAC then
        char.ac = 13 + dexMod
    end
end
```

> **动态上下文修正**（如祝福术的 +1d4 攻击骰）仍走现有的 `modify(ctx)` 钩子链（AttackContext / DamageContext），不在 Layer 2 存储。Layer 2 只存储可以预计算的"静态持续修正"。

### 6.4 完整重算入口（RecalcStatStep）

```lua
function RecalcStatStep:execute(ctx)
    local entity = ctx.entity
    local scope = ctx.scope  -- "all" | "equipped" | "combat"

    if scope == "all" or scope == "equipped" then
        self:recalcEquipped(entity)  -- Layer 1: base → equipped
    end
    -- Layer 2 always runs (equipped → combat)
    self:recalcCombat(entity)
end
```

---

## 7. UI 设计

### 7.1 整体布局

```
┌──────────────────────────────────────────────────────────┐
│  ┌──────────────┐  ┌─────────────────────────────────┐   │
│  │   角色模型    │  │        装备槽位                  │   │
│  │   (预览)     │  │  ┌────┐         ┌────┐          │   │
│  │              │  │  │头部│         │项链│          │   │
│  │              │  │  └────┘         └────┘          │   │
│  │              │  │  ┌────┐ ┌────┐ ┌────┐          │   │
│  │              │  │  │披风│ │护甲│ │手套│          │   │
│  │              │  │  └────┘ └────┘ └────┘          │   │
│  │              │  │  ┌────┐ ┌────┐ ┌────┐          │   │
│  │              │  │  │主手│ │腰带│ │副手│          │   │
│  │              │  │  └────┘ └────┘ └────┘          │   │
│  │              │  │         ┌────┐                   │   │
│  │              │  │         │足部│                   │   │
│  │              │  │         └────┘                   │   │
│  │              │  │  ┌────┐         ┌────┐          │   │
│  │              │  │  │戒1 │         │戒2 │          │   │
│  └──────────────┘  │  └────┘         └────┘          │   │
│                    └─────────────────────────────────┘   │
│  ┌────────────────────────┐  ┌───────────────────────┐   │
│  │ 角色属性面板            │  │ 物品详情 / 对比面板    │   │
│  │ AC: 18  HP: 75/75     │  │ (hover 或选中物品时)   │   │
│  │ STR:10 DEX:14 CON:16  │  │                       │   │
│  │ INT:10 WIS:12 CHA:20  │  │ ┌───────────────────┐ │   │
│  │ 攻击: +9  伤害: 1d8+5 │  │ │  长剑 +1          │ │   │
│  │ 负重: 45/150 磅       │  │ │  攻击 +1, 伤害 +1 │ │   │
│  └────────────────────────┘  │ │  重量: 3 磅       │ │   │
│                              │ └───────────────────┘ │   │
│                              └───────────────────────┘   │
│  ┌──────────────────────────────────────────────────┐    │
│  │ 背包区域                                          │    │
│  │ ┌────┐┌────┐┌────┐┌────┐┌────┐┌────┐┌────┐      │    │
│  │ │药水 ││火球 ││短弓 ││皮甲 ││宝石 ││钥匙 ││ .. │      │    │
│  │ │ x3 ││卷轴 ││    ││    ││ x2 ││    ││    │      │    │
│  │ └────┘└────┘└────┘└────┘└────┘└────┘└────┘      │    │
│  │ ◄ 1/3 页 ►    排序: [类型▼] [稀有度▼] [重量▼]   │    │
│  │ 筛选: [全部] [武器] [防具] [消耗] [杂项]         │    │
│  └──────────────────────────────────────────────────┘    │
└──────────────────────────────────────────────────────────┘
```

### 7.2 装备槽位 UI

#### 视觉设计

| 元素 | 说明 |
|------|------|
| **空槽位** | 灰色虚线边框 + 槽位图标（剑/盾/甲等轮廓） |
| **已装备** | 物品图标 + 品质颜色边框（白/绿/蓝/紫/橙） |
| **可穿戴高亮** | 当背包中选中装备时，对应槽位发绿光 |
| **不可穿戴** | 对应槽位显示红色锁图标 + 提示原因 |

#### 品质颜色

| 稀有度 | 颜色 | 色值 |
|--------|------|------|
| common | 白色 | `#FFFFFF` |
| uncommon | 绿色 | `#1EFF00` |
| rare | 蓝色 | `#0070FF` |
| very_rare | 紫色 | `#A335EE` |
| legendary | 橙色 | `#FF8000` |

### 7.3 背包区域 UI

#### 布局

- **网格布局**：每行 7-8 个物品格子，支持翻页或滚动
- **堆叠显示**：右下角数字标识堆叠数量（如 "x3"）
- **已穿戴标记**：已穿戴的装备在背包中**不显示**（核心需求）

#### 排序与筛选

| 功能 | 选项 |
|------|------|
| **排序** | 类型 / 稀有度 / 重量 / 名称 / 最近获得 |
| **筛选** | 全部 / 武器 / 防具 / 消耗品 / 饰品 / 杂项 |

#### 物品格子交互

| 操作 | 效果 |
|------|------|
| **点击** | 选中物品，右侧显示详情面板 |
| **双击装备** | 快速穿戴（自动找合适槽位） |
| **双击消耗品** | 使用物品 |
| **拖拽到装备槽** | 穿戴到指定槽位 |
| **拖拽到背包外** | 弹出确认丢弃对话框 |
| **右键菜单** | 穿戴 / 使用 / 丢弃 / 分堆 |
| **悬停 (hover)** | 显示悬浮 Tooltip（详见 §7.3.1） |

#### 7.3.1 物品悬浮提示框（Tooltip）

> **设计动机**：背包网格中物品图标较小，仅靠图标难以区分物品。鼠标悬浮时弹出浮窗，快速展示物品关键信息，无需点击选中。

##### 触发规则

| 条件 | 行为 |
|------|------|
| 鼠标进入物品格子 | 延迟 **300ms** 后显示 Tooltip |
| 鼠标离开物品格子 | 立即隐藏 Tooltip |
| 鼠标移到另一个格子 | 无延迟切换（已显示状态下直接跟随） |
| 正在拖拽物品 | 不显示 Tooltip（避免遮挡） |
| 点击物品（选中） | 隐藏 Tooltip，改为显示右侧详情面板 |

##### 定位规则

```
Tooltip 跟随鼠标位置，偏移显示：
  默认：鼠标右下方 (offsetX = 16px, offsetY = 8px)
  
  边界自适应：
  ├── 靠右边界 → 显示在鼠标左侧
  ├── 靠下边界 → 显示在鼠标上方
  └── 同时靠右+下 → 左上方
```

##### Tooltip 内容布局

```
┌─────────────────────────────┐
│ ⚔️ 精制长剑 +1         [非凡] │  ← 物品名 + 稀有度标签（品质颜色）
│─────────────────────────────│
│ 武器 · 军用近战 · 两用        │  ← 类型标签行
│                             │
│ 伤害: 1d8+1 / 1d10+1 挥砍   │  ← 关键属性（武器显示伤害）
│ 攻击: +1                    │
│ 重量: 3 磅                  │
│─────────────────────────────│
│ 攻击和伤害 +1 的魔法长剑。    │  ← 描述文本（最多2行，超出截断）
│ 两用：可双手持握。            │
│─────────────────────────────│
│ ▶ 点击查看详情               │  ← 操作提示（灰色小字）
└─────────────────────────────┘
```

##### 按物品类型的差异化显示

| 物品类型 | Tooltip 关键属性区显示 |
|---------|---------------------|
| **武器** | 伤害骰 + 攻击加值 + 武器属性标签（灵巧/轻型/投掷等） |
| **护甲** | AC 值 + 护甲类型 + DEX 加值模式 + 力量需求 |
| **盾牌** | AC 加值 |
| **饰品** | 效果简述（来自 grantedConditions 的描述） |
| **消耗品** | 效果简述 + 剩余数量 + 动作类型（标准/奖励） |
| **杂项** | 仅显示描述文本 |

##### 堆叠物品额外信息

```
堆叠数量 > 1 时，在类型标签行后追加：
  "持有: 3/10"  ← 当前数量/最大堆叠
```

##### 视觉规格

| 属性 | 值 |
|------|-----|
| 背景色 | `rgba(20, 20, 30, 0.92)` 深色半透明 |
| 边框 | 1px 品质颜色边框（同 §7.2 品质颜色） |
| 圆角 | 6px |
| 最大宽度 | 280px |
| 字体大小 | 名称 14px，属性 12px，描述 11px |
| 动画 | fadeIn 150ms（首次显示），切换时无动画 |

##### 装备槽位的 Tooltip

装备槽位上的装备也显示 Tooltip，规格同上，但额外追加：

```
│─────────────────────────────│
│ 📌 已装备于：主手              │  ← 槽位信息
│ ▶ 右键卸下                    │  ← 操作提示
└─────────────────────────────┘
```

空槽位悬浮时显示简化 Tooltip：

```
┌─────────────────────────────┐
│ 主手（空）                    │
│ 可装备：单手武器、双手武器      │  ← 该槽位可接受的装备类型
└─────────────────────────────┘
```

### 7.4 物品详情/对比面板

当选中物品或悬停时，右侧显示详细信息：

```
┌─────────────────────────────┐
│ ⚔️ 精制长剑 +1              │  ← 名称 + 品质颜色
│ 非凡 武器 - 军用近战         │  ← 稀有度 + 类型
│─────────────────────────────│
│ 伤害: 1d8+1 挥砍            │  ← 基础属性
│ 攻击: +1                    │
│ 属性: 多用                  │
│ 重量: 3 磅                  │
│─────────────────────────────│
│ "锻造精良的长剑，剑刃泛着    │  ← 描述文本
│  淡淡的魔法光芒。"           │
│─────────────────────────────│
│        已穿戴的对比           │  ← 对比区（仅装备有）
│ AC: 无变化                  │
│ 攻击: +8 → +9  ▲+1         │  ← 绿色上升
│ 伤害: 1d8+4 → 1d8+5  ▲     │
│─────────────────────────────│
│ [穿戴]  [丢弃]              │  ← 操作按钮
└─────────────────────────────┘
```

**对比逻辑**：选中背包中的装备时，与对应槽位当前装备进行属性对比，用绿色 ▲ / 红色 ▼ 标识提升/下降。

### 7.5 负重条

```
┌─────────────────────────────────────┐
│ ⚖️ 负重: 45 / 150 磅               │
│ [████████░░░░░░░░░░░░░░░] 30%      │
└─────────────────────────────────────┘

颜色变化：
  0-75%   绿色
  75-99%  黄色
  100%+   红色 + "超重!" 警告文本
```

### 7.6 交互流程图

#### 穿戴装备

```
选中背包中的装备
  ↓
对应装备槽位高亮（绿色闪烁）
  ↓
双击 或 拖拽到槽位 或 点击"穿戴"按钮
  ↓
前置条件检查
  ├── 通过 → 执行穿戴
  │     ├── 槽位已有装备 → 弹出确认 "替换 [旧装备]？"
  │     ├── 双手武器 + 副手有装备 → 弹出确认 "将同时卸下 [副手装备]"
  │     └── 戒指槽满 → 弹出选择 "替换戒指1 还是 戒指2？"
  │
  └── 失败 → 显示红色提示 "需要重甲熟练" / "同调已满(3/3)"
         ↓
      物品格子短暂震动 + 提示文本 1.5 秒消失
```

#### 使用消耗品

```
选中消耗品 → 双击 或 点击"使用"按钮
  ↓
动作类型检查
  ├── "free" → 直接使用
  ├── "bonusAction" → 扣除奖励动作
  └── "action" → 扣除标准动作
  ↓
效果执行（通过 UseItemStep）
  ├── 治疗 → 显示治疗飘字
  ├── 伤害 → 走伤害管线
  └── 施法 → 走法术管线
  ↓
消耗处理
  ├── 一次性 → 减少堆叠数，0 则移除
  └── 有充能 → chargesLeft -= 1，0 则移除
  ↓
背包 UI 更新数量显示
```

---

## 8. 数据结构速查

### 8.1 新增数据文件

| 文件 | 内容 |
|------|------|
| `data/items.lua` | 所有物品定义（武器/护甲/饰品/消耗品/杂项） |

### 8.2 新增组件

| 组件 | 职责 |
|------|------|
| `InventoryComp` | 背包：物品实例列表、承重计算、超重检测 |
| `EquipmentComp` | 穿戴：11 个装备槽位、AC/攻击计算、熟练管理 |

### 8.3 新增 RuleStep

| RuleStep | 说明 |
|---------|------|
| `EquipStep` | 穿戴装备：校验→槽位处理→属性重算 |
| `UnequipStep` | 脱下装备：移除效果→属性重算 |
| `UseItemStep` | 使用消耗品：执行效果→扣除物品 |
| `RecalcStatStep` | 属性重算：AC、攻击加值、伤害骰 |

### 8.4 新增 Command

| Command | 说明 |
|---------|------|
| `EquipCommand` | 穿戴指令（entityId, instanceId, slotOverride） |
| `UnequipCommand` | 脱下指令（entityId, slotId） |
| `UseItemCommand` | 使用物品指令（entityId, instanceId, targetId） |

### 8.5 新增 Event

| Event | 说明 |
|-------|------|
| `EquipEvent` | 装备穿戴事件（表现层：装备动画） |
| `UnequipEvent` | 装备脱下事件 |
| `ItemUsedEvent` | 物品使用事件（表现层：使用特效） |
| `InventoryChangedEvent` | 背包变更事件（UI 刷新用） |

### 8.6 新增 Condition

| Condition | 说明 |
|-----------|------|
| `encumbered` | 超重状态（移动减半、部分检定劣势） |
| 各魔法物品条件 | 如 `ring_of_protection`、`boots_of_speed_passive` 等 |

### 8.7 修改现有模块

| 模块 | 修改 |
|------|------|
| `Entity.fromTemplate` | 初始化 InventoryComp + EquipmentComp，根据角色数据自动穿戴初始装备 |
| `CharacterComp` | AC/attackBonus/damageDice 改为可由 EquipmentComp 重算覆写 |
| `AttackStep` | 攻击时从 EquipmentComp 读取武器属性（而非 CharacterComp 硬编码） |
| `DamageStep` | 伤害时应用武器附魔的额外伤害 |
| `characters.lua` | 新增 `initialEquipment` 字段指定初始装备 |

### 8.8 角色初始装备示例

```lua
characters["elven_wizard"] = {
    -- ... 现有字段 ...
    
    initialEquipment = {
        mainHand = "dagger",           -- 匕首
        armor = "mage_armor_spell",    -- 无实体护甲，AC 通过法术 Condition
    },
    
    initialInventory = {
        { itemId = "potion_of_healing", quantity = 2 },
        { itemId = "scroll_of_fireball", quantity = 1 },
    },
}

characters["sera_cleric"] = {
    -- ...
    initialEquipment = {
        mainHand = "mace",
        offHand = "shield",
        armor = "plate_armor",
    },
    initialInventory = {
        { itemId = "potion_of_healing", quantity = 3 },
    },
}
```

---

*文档版本: v1.1*
*创建日期: 2026-03-03*
*v1.1 更新: 新增三层属性模型（§1.4）、武器多模式设计（§3.2）、物品悬浮提示框（§7.3.1）*
