# CharBuilder 角色构建系统模块规范

> 对应代码：`scripts/charbuilder/`
> 设计案参考：`docs/3.programmer/[design]character-builder.md`
> 最后更新：2026-03-23

---

## 1. 概述

角色构建系统实现了 PHB 2024 规则的角色创建向导。核心由三个模块组成：

| 模块 | 文件 | 职责 |
|------|------|------|
| **BuildCharacterComp** | `BuildCharacterComp.lua` | 角色数据模型，属性计算，序列化 |
| **OperationStack** | `OperationStack.lua` | 快照式撤销/重做 |
| **SaveManager** | `SaveManager.lua` | 角色持久化（clientCloud + 内存缓存） |

数据文件位于 `charbuilder/data/`：

| 文件 | 内容 |
|------|------|
| `species.lua` | 种族和亚种定义 |
| `classes.lua` | 职业、子职业、特性定义 |
| `backgrounds.lua` | 背景定义 |
| `feats.lua` | 专长定义 |
| `ability_methods.lua` | 购点法消耗表、熟练加值表 |
| `equipment_slots.lua` | 装备槽位和起始装备 |
| `spells_builder.lua` | 构建器用法术数据（与战斗 spells.lua 独立） |

---

## 2. BuildCharacterComp（BCC）

### 2.1 核心数据结构

BCC 是一个纯 Lua table，包含所有角色构建选择。关键字段：

```lua
{
    -- 元信息
    _version = 2,
    id = "uuid-string",
    name = "角色名",

    -- 构建选择
    speciesId, lineageId,           -- 种族
    classes = { [classId] = level },-- 职业（支持多职业）
    startingClassId,                -- 起始职业（决定豁免熟练）
    subclasses = { [classId] = subclassId },
    backgroundId,                   -- 背景
    pointBuyScores = { STR, DEX, CON, INT, WIS, CHA },
    classSkills = { "Perception", ... },
    expertise = { "Stealth", ... }, -- 游荡者专精
    fightingStyle = "defense",      -- 战士格斗风格
    feats = { origin = {}, general = {} },
    equipment = { [slotId] = item },
    spellSelections = { [classId] = { cantrips, knownSpells, ... } },

    -- Bonus 系统（所有修正追踪来源）
    bonuses = { { id, source, category, key, value }, ... },

    -- 计算结果（调用 recalculate() 后填充）
    computed = { ... },
}
```

### 2.2 Bonus 聚合系统

所有属性修正以 Bonus 形式追踪，支持按来源清除和重计算：

```lua
-- Bonus 结构
{
    id = "species_dex_bonus",       -- 唯一标识
    source = "species:human",       -- 来源标记
    category = "ability",           -- 分类：ability / ac / hp / speed / ...
    key = "DEX",                    -- 具体字段
    value = 2,                      -- 加值
}

-- 切换种族时，先清除旧来源的所有 bonus，再添加新的
bcc:clearBonuses("species:elf")
bcc:addBonus({ ..., source = "species:human", ... })
```

### 2.3 recalculate()

调用 `bcc:recalculate()` 后，`bcc.computed` 包含：

| 字段 | 类型 | 说明 |
|------|------|------|
| `abilities` | number[6] | 最终属性值（上限 20） |
| `abilityMods` | number[6] | 属性修正值 |
| `profBonus` | number | 熟练加值 |
| `hp` | number | 最大 HP |
| `ac` | number | 护甲等级 |
| `speed` | number | 移动速度（格） |
| `size` | string | 体型 |
| `saveProficiencies` | table | 豁免熟练 |
| `skillProficiencies` | table | 技能熟练 |
| `skillExpertise` | table | 技能专精 |
| `armorProficiencies` | table | 护甲熟练 |
| `weaponProficiencies` | table | 武器熟练 |
| `spellSlots` | number[9] | 法术位数量 |
| `spellcasting` | table | 施法信息（属性、DC、攻击加值） |
| `darkvision` | number | 黑暗视觉范围 |
| `features` | table[] | 所有职业/子职业特性 |

### 2.4 toBattleTemplate()

将 BCC 转换为战斗系统 `CharacterComp` 兼容的模板格式：

```lua
local template = bcc:toBattleTemplate()
-- template 包含: name, species, hp, ac, speed, abilities, abilityModifiers,
--                 proficiencyBonus, saves, skills, equipment, spells, ...
```

### 2.5 序列化

```lua
local data = bcc:serialize()      -- 完整序列化为 table
local bcc2 = BCC.Deserialize(data) -- 反序列化（拒绝 v1 格式）
local summary = bcc:getSummary()   -- 轻量摘要（名称、职业、HP、AC）
local ok, missing = bcc:isComplete() -- 检查是否完成所有步骤
```

---

## 3. OperationStack

### 3.1 设计

快照式撤销/重做，存储 BCC 的完整序列化状态。每次修改前调用 `push()` 保存快照。

### 3.2 API

```lua
local stack = OperationStack.New(50)  -- 最大 50 步历史

stack:push(bcc)                       -- 修改前：保存当前状态
bcc:setSpecies("human")               -- 执行修改

local snapshot = stack:undo(bcc)      -- 撤销：返回上一状态
bcc = BCC.Deserialize(snapshot)       -- 用快照恢复

local snapshot2 = stack:redo(bcc)     -- 重做：返回撤销前状态
stack:canUndo() → boolean
stack:canRedo() → boolean
```

### 3.3 注意事项

- 新操作会清空 redo 栈
- 超过 maxSize 时自动丢弃最老的快照
- 使用 deepCopy 隔离快照，避免引用污染

---

## 4. SaveManager

### 4.1 架构

双层存储：内存缓存 + clientCloud 异步持久化。

```
读取路径: 内存缓存 → 直接返回（同步）
写入路径: 更新内存缓存（同步）→ 写 clientCloud（异步）
初始化:   clientCloud.BatchGet → 填充内存缓存
```

### 4.2 API

```lua
-- 初始化（异步，启动时调用一次）
SaveManager.Init(callback)
SaveManager.IsReady() → boolean

-- 读（同步）
SaveManager.ListCharacters() → meta[]     -- 返回预设 + 用户角色
SaveManager.LoadCharacter(charId) → BCC
SaveManager.IsPreset(charId) → boolean

-- 写（同步缓存 + 异步云端）
SaveManager.SaveCharacter(bcc)
SaveManager.DeleteCharacter(charId)       -- 预设不可删
SaveManager.CopyCharacter(charId) → BCC  -- 复制并生成新 ID
```

### 4.3 云端 Key 结构

```
characters/meta           -- 所有角色的元数据索引
characters/data/{id}      -- 单个角色的完整序列化数据
```

### 4.4 预设角色

`EnsurePresets()` 生成 4 个预设角色模板：

| ID | 名称 | 种族 | 职业 | 背景 |
|----|------|------|------|------|
| `preset_fighter` | 战士 | 人类 | 战士 | 士兵 |
| `preset_wizard` | 法师 | 高等精灵 | 法师 | 学者 |
| `preset_cleric` | 牧师 | 矮人 | 牧师 | 侍僧 |
| `preset_rogue` | 游荡者 | 半身人 | 游荡者 | 罪犯 |

预设角色**只读**，只能复制后编辑。

---

## 5. 构建向导 6 步流程

由 `CharBuilderScreen` 驱动，每步调用 BCC 对应 API：

| 步骤 | 名称 | BCC API | 数据源 |
|------|------|---------|--------|
| 1 | 职业 | `setStartingClass()`, `addClassLevel()`, `setSubclass()` | `classes.lua` |
| 2 | 种族 | `setSpecies()` | `species.lua` |
| 3 | 背景 | `setBackground()`, `addOriginFeat()` | `backgrounds.lua`, `feats.lua` |
| 4 | 属性 | `setPointBuyScores()` | `ability_methods.lua` |
| 5 | 熟练项 | `setClassSkills()`, `setExpertise()`, `setFightingStyle()` | `classes.lua` |
| 6 | 法术 | `setSpellSelections()` | `spells_builder.lua` |

### 5.1 购点法规则

- 27 点分配
- 每项属性范围 8-15
- 消耗表：8=0, 9=1, 10=2, 11=3, 12=4, 13=5, 14=7, 15=9
- 种族和背景 bonus 在属性分配之后叠加

### 5.2 多职业法术位

多职业角色的法术位按 PHB 多职业表计算，基于"施法者等级"：
- 全施法者（法师/牧师/德鲁伊/吟游诗人/术士）：等级 × 1
- 半施法者（圣武士/游侠）：等级 × 0.5（向下取整）
- 邪术师：独立的契术位系统

---

## 6. 关键设计决策

1. **购点法唯一**：不支持投骰法，简化平衡性
2. **PHB 2024 术语**：使用 Species 而非 Race
3. **Bonus 来源追踪**：所有修正记录来源，切换选择时可精确清除
4. **起始职业特权**：仅起始职业授予豁免熟练
5. **V2 格式**：拒绝反序列化 V1 存档
6. **同步访问保证**：SaveManager 初始化后所有读写操作同步完成
