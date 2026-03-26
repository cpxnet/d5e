# 角色构建系统 (Character Builder)

DnD 5e 角色逐步构建向导，支持新建/编辑/删除/存档管理。

---

## 1. 系统总览

```
用户入口
  Hub (主界面)
    └─> CharLibrary (角色库列表)
          ├─> CharBuilder (新建角色, charId=nil)
          └─> CharBuilder (编辑角色, charId="char_xxx")
```

整体架构分为 4 层：

| 层 | 模块 | 职责 |
|---|------|------|
| **UI 层** | `CharLibraryScreen` / `CharBuilderScreen` | 画面渲染、用户交互 |
| **数据模型层** | `BuildCharacterComp` (BCC) | 角色全量数据、重算、序列化 |
| **持久化层** | `SaveManager` | JSON 文件读写、索引管理 |
| **静态数据层** | `races` / `classes` / `backgrounds` / `ability_methods` | PHB 规则数据 |

---

## 2. 文件结构

```
scripts/
├── main.lua                          # 入口，注册所有 Screen
├── screens/
│   ├── ScreenManager.lua             # 画面生命周期管理
│   ├── HubScreen.lua                 # 主界面（入口按钮）
│   ├── CharLibraryScreen.lua         # 角色库列表
│   └── CharBuilderScreen.lua         # 5 步构建向导
└── charbuilder/
    ├── BuildCharacterComp.lua        # 核心数据模型 (BCC)
    ├── SaveManager.lua               # 存档管理（JSON 持久化）
    ├── OperationStack.lua            # 撤销/重做栈
    └── data/
        ├── races.lua                 # 种族数据 (Human, Elf, Half-Elf)
        ├── classes.lua               # 职业数据 (Fighter, Wizard, Warlock, Cleric)
        ├── backgrounds.lua           # 背景数据 (Acolyte, Criminal, Folk Hero, Noble, Soldier)
        └── ability_methods.lua       # 属性计算 (标准数组、点数购买、修正值公式)
```

---

## 3. 画面导航流程

### 3.1 ScreenManager

所有画面通过 `ScreenManager` 统一管理，提供 `register` / `switchTo` / `update` 接口：

```lua
-- main.lua 中注册
SM.register("CharLibrary",  CharLibraryScreen)
SM.register("CharBuilder",  CharBuilderScreen)

-- 切换画面（自动调用旧画面 Shutdown + 新画面 Init）
SM.switchTo("CharBuilder", { charId = "char_12345_6789" })
```

每个 Screen 模块导出：
- `Init(params)` — 初始化画面，接收参数
- `Shutdown()` — 清理资源
- `Update(dt)` — 可选，每帧更新
- `OnMouseUp(eventType, eventData)` — 可选，鼠标事件

### 3.2 CharLibraryScreen（角色库）

**入口**：Hub 主界面点击 "Character Library"

**功能**：
- 调用 `SaveManager.EnsurePresets()` 确保首次启动有预置角色
- 调用 `SaveManager.ListCharacters()` 获取角色元数据列表
- 为每个角色渲染卡片（名称、种族、职业、等级、HP、AC）
- 底部 "+ New Character" 按钮 → `SM.switchTo("CharBuilder", { charId = nil })`
- 每张卡片的 "Edit" 按钮 → `SM.switchTo("CharBuilder", { charId = entry.id })`
- 每张卡片的 "Delete" 按钮 → 弹窗确认后 `SaveManager.DeleteCharacter()`

**关键方法**：
- `RefreshList()` — 清空列表容器，重新从 SaveManager 加载并渲染所有角色卡片

### 3.3 CharBuilderScreen（构建向导）

**入口**：CharLibrary 的 "New" 或 "Edit"

**参数**：
- `params.charId = nil` → 新建模式，调用 `BCC.New("")`
- `params.charId = "char_xxx"` → 编辑模式，调用 `SaveManager.LoadCharacter(charId)`

**5 步 Tab 流程**：

| Tab | 标签 | 构建内容 | 对应函数 |
|-----|------|---------|---------|
| 1 | Race | 选择种族/子种族 | `BuildRacePanel()` |
| 2 | Class | 选择职业/子职业/技能 | `BuildClassPanel()` |
| 3 | Abilities | 分配属性值（标准数组） | `BuildAbilitiesPanel()` |
| 4 | Background | 选择背景 | `BuildBackgroundPanel()` |
| 5 | Review | 审核总结 + 保存 | `BuildReviewPanel()` |

**交互模式**：
- 每次选择操作前先 `opStack_:push(char_)` 记录快照
- 调用 `char_:setRace()` / `char_:setClass()` 等修改数据
- 调用 `char_:recalculate()` 重算派生属性
- 调用 `RebuildCurrentTab()` 刷新当前 Tab 的 UI

**保存**：Review 页面点击 "Save Character" → `SaveManager.SaveCharacter(char_)` → 跳回 CharLibrary

---

## 4. 核心数据模型：BuildCharacterComp (BCC)

### 4.1 数据字段

```lua
{
    _version = 1,
    id = "char_1234567890_5678",   -- 唯一 ID
    name = "Aldric",               -- 角色名

    -- 选择项
    race = "human",                -- 种族 ID
    subrace = nil,                 -- 子种族 ID
    class = "fighter",             -- 职业 ID
    subclass = "champion",         -- 子职业 ID
    background = "soldier",        -- 背景 ID
    level = 1,                     -- 等级

    -- 属性分配
    abilityMethod = "standard_array",           -- "standard_array" | "point_buy"
    abilityAssignment = { 1, 3, 2, 5, 4, 6 },  -- 标准数组索引分配
    pointBuyScores = { 8, 8, 8, 8, 8, 8 },     -- 点数购买分数

    -- 玩家选择
    freeAbilityChoices = {},       -- Half-Elf 自由属性加值
    freeSkillChoices = {},         -- 自由技能选择
    classSkillChoices = {},        -- 职业技能选择
    hpChoices = { [1] = { method = "max" } },  -- 每级 HP 选择
    featChoices = {},              -- 专长选择

    -- Bonus 系统（扁平列表，来源追踪）
    bonuses = {
        { id = "race_str_1", source = "race", category = "ability", key = 1, value = 1 },
        { id = "class_save_1", source = "class", category = "proficiency", key = "save_1", value = true },
        ...
    },

    -- 计算缓存（不序列化）
    computed = {
        abilities = { 16, 13, 14, 10, 12, 8 },
        abilityMods = { 3, 1, 2, 0, 1, -1 },
        profBonus = 2,
        hp = 12,
        ac = 18,
        speed = 6,
        saveProficiencies = { [1] = true, [3] = true },
        skillProficiencies = { athletics = true, intimidation = true },
        spellcasting = nil,   -- 或 { ability, spellSaveDC, spellAttackMod }
        spellSlots = nil,
    },
}
```

### 4.2 核心方法

| 方法 | 说明 |
|------|------|
| `BCC.New(name)` | 创建空白角色 |
| `BCC.Deserialize(data)` | 从 JSON 数据恢复实例 |
| `setRace(raceId, subraceId)` | 设置种族，自动添加种族 bonus |
| `setClass(classId)` | 设置职业，添加豁免熟练 |
| `setSubclass(subclassId)` | 设置子职业 |
| `setClassSkills(skills)` | 设置职业技能选择 |
| `setBackground(bgId)` | 设置背景，添加技能熟练 |
| `setAbilityAssignment(assignment)` | 标准数组属性分配 |
| `recalculate()` | 重算所有派生属性（HP/AC/修正值/法术等） |
| `serialize()` | 导出可存储的 table（不含 computed） |
| `toBattleTemplate()` | 转为战斗系统兼容的角色模板 |
| `getSummary()` | 返回摘要 `{id, name, race, class, level, hp, ac}` |

### 4.3 Bonus 系统

所有加值通过统一的 `bonuses` 扁平列表管理，每条记录包含：
- `source` — 来源标签（`"race"` / `"subrace"` / `"class"` / `"background"` 等）
- `category` — 类型（`"ability"` / `"proficiency"` / `"feature"`）
- `key` / `value` — 具体加值

换种族/职业时先 `clearBonuses(source)` 清除旧来源，再添加新来源的 bonus，保证数据一致。

### 4.4 recalculate() 计算流程

```
1. 基础属性值  ← 标准数组 or 点数购买
2. 累加 bonus  ← bonuses 中 category="ability" 的条目
3. 属性修正值  ← floor((score - 10) / 2)
4. 熟练加值    ← floor((level - 1) / 4) + 2
5. HP          ← L1 取最大值 + CON修正, L2+ 取平均值 + CON修正
6. AC          ← 10 + DEX修正, 如有起始装备则按装备计算
7. 速度        ← 种族基础速度（子种族可覆盖）
8. 豁免熟练    ← bonuses 中 key 匹配 "save_N" 的条目
9. 技能熟练    ← bonuses 中 key 匹配 "skill_xxx" 的条目
10. 法术       ← 职业 spellcasting 配置 + 法术位表
```

---

## 5. 持久化层：SaveManager

### 5.1 存储结构

```
{AppPreferencesDir}/DnD5e/BattleSystem/saves/
├── meta.json                  # 索引文件
├── char_1700000001_1234.json  # 角色数据文件
├── char_1700000002_5678.json
└── ...
```

**meta.json** 格式：
```json
{
    "characters": [
        { "id": "char_xxx", "name": "Aldric", "class": "战士", "level": 1, "updatedAt": 1700000001 },
        { "id": "char_yyy", "name": "Mira", "class": "法师", "level": 1, "updatedAt": 1700000002 }
    ]
}
```

**角色文件**：BCC.serialize() 的 JSON 编码输出。

### 5.2 API

| 方法 | 说明 |
|------|------|
| `SaveCharacter(buildComp)` | 序列化 → 写 JSON → 更新 meta |
| `LoadCharacter(charId)` | 读 JSON → BCC.Deserialize → 返回实例 |
| `ListCharacters()` | 返回 meta.characters 列表 |
| `DeleteCharacter(charId)` | 删文件 + 更新 meta |
| `EnsurePresets()` | 首次启动创建预置角色（Aldric 战士, Mira 法师） |
| `ClearCache()` | 清除 meta 缓存（画面切换时调用） |

### 5.3 预置角色

首次启动时 `EnsurePresets()` 自动创建 2 个 L1 角色：

| 名称 | 种族 | 职业 | 属性分配 | 背景 |
|------|------|------|---------|------|
| Aldric | 人类 | 战士 | STR=15, DEX=13, CON=14 | 士兵 |
| Mira | 高等精灵 | 法师 | INT=15(+2), DEX=14, CON=13 | 侍僧 |

---

## 6. 撤销/重做：OperationStack

基于 BCC 序列化快照实现，每次修改前 `push(char_)` 保存当前状态：

```lua
opStack_:push(char_)       -- 保存快照
char_:setRace("elf")       -- 执行操作
char_:recalculate()
RebuildCurrentTab()

-- 撤销
local snapshot = opStack_:undo(char_)
if snapshot then
    char_ = BCC.Deserialize(snapshot)
end
```

最大历史 30 条，新操作清空 redo 栈。

---

## 7. 静态数据层

### 7.1 races.lua

3 个种族：Human、Elf（High Elf / Wood Elf）、Half-Elf

关键字段：
- `abilityBonuses` — 6 元素数组，对应 STR/DEX/CON/INT/WIS/CHA 的固定加值
- `freeAbilityBonuses` — 自由选择加值数量（Half-Elf 特有）
- `speed` — 移动速度（格数，1 格 = 5ft）
- `traits` — 种族特性列表
- `subraces` — 子种族列表（可覆盖速度和属性）

### 7.2 classes.lua

4 个职业：Fighter、Wizard、Warlock、Cleric

关键字段：
- `hitDice` — 生命骰面数
- `primaryAbility` — 主属性索引
- `saveProficiencies` — 豁免熟练属性索引
- `skillChoices` — 技能选择（可选列表 + 选择数量）
- `startingEquipment` — 起始装备（影响 AC 和武器）
- `spellcasting` — 施法配置（能力、类型 prepared/pact_magic）
- `spellSlotTable` / `pactSlotTable` — 每级法术位表
- `subclasses` — 子职业列表及特性
- `levelTable` — 每级特性和熟练加值
- `features` — 职业特性详细描述

### 7.3 backgrounds.lua

5 个背景：Acolyte、Criminal、Folk Hero、Noble、Soldier

关键字段：
- `skillProficiencies` — 技能熟练列表
- `feature` — 背景特性

### 7.4 ability_methods.lua

- `STANDARD_ARRAY` = { 15, 14, 13, 12, 10, 8 }
- `modifier(score)` = floor((score - 10) / 2)
- `proficiencyBonus(level)` = floor((level - 1) / 4) + 2

---

## 8. 与战斗系统的衔接

BCC 通过 `toBattleTemplate()` 输出与 `battle/data/characters.lua` 兼容的数据格式：

```lua
local template = char_:toBattleTemplate()
-- 输出:
-- {
--     name, team, class, level,
--     hpMax, ac, speed, proficiencyBonus,
--     attributes,           -- 6 元素属性数组
--     attackBonus,           -- 攻击加值
--     damageDice,            -- { count, sides, bonus, type }
--     weaponId,              -- 武器 ID
--     spellSlots, spellSaveDC, spellAttackMod,
--     features, tags, color
-- }
```

这个模板可以直接传给 `Entity.fromTemplate()` 创建战斗实体。

当前战斗系统（BattleScreen）仍使用 `Characters.lua` 的工厂函数创建角色，
未来可以改为从 SaveManager 加载玩家自建角色 → `toBattleTemplate()` → `Entity.fromTemplate()`。

---

## 9. 完整数据流图

```
[HubScreen]
    │ 点击 "Character Library"
    ▼
[CharLibraryScreen]
    │ SaveManager.EnsurePresets()   ← 首次创建预置角色
    │ SaveManager.ListCharacters()  ← 读取 meta.json
    │ 渲染角色卡片列表
    │
    ├─ 点击 "+ New Character"
    │     SM.switchTo("CharBuilder", { charId = nil })
    │         │
    │         ▼
    │   [CharBuilderScreen]
    │     char_ = BCC.New("")               ← 创建空白角色
    │     渲染 5 步 Tabs (Race → Review)
    │     用户逐步选择 → BCC 修改 → recalculate → UI 刷新
    │     点击 "Save Character"
    │         SaveManager.SaveCharacter(char_)  ← 写 JSON + 更新 meta
    │         SM.switchTo("CharLibrary")         ← 返回列表
    │
    ├─ 点击 "Edit"
    │     SM.switchTo("CharBuilder", { charId = entry.id })
    │         │
    │         ▼
    │   [CharBuilderScreen]
    │     char_ = SaveManager.LoadCharacter(charId)  ← 读 JSON → Deserialize
    │     渲染 5 步 Tabs（已有数据预填充）
    │     同上流程...
    │
    └─ 点击 "Delete"
          UI.Modal.Confirm → SaveManager.DeleteCharacter(charId)
                            → RefreshList()
```
