# DnD 5e 回合制战斗系统 — 架构说明文档

> **项目**: DnD 5e 3D 俯视角 PvE 回合制战斗游戏
> **引擎**: UrhoX (Lua 5.4)
> **最后更新**: 2026-03-04

---

## 目录

1. [项目总览](#1-项目总览)
2. [画面导航流程与架构](#2-画面导航流程与架构)
3. [CharacterLibrary 角色库系统设计](#3-characterlibrary-角色库系统设计)
4. [核心战斗系统类图](#4-核心战斗系统类图)
5. [数据配置模板与说明](#5-数据配置模板与说明)

---

## 1. 项目总览

### 1.1 目录结构

```
scripts/
├── main.lua                          # 入口文件：UI初始化 + 画面注册 + 生命周期
│
├── screens/                          # 画面层（UI + 导航）
│   ├── ScreenManager.lua             # 画面生命周期管理器
│   ├── HubScreen.lua                 # 主菜单画面
│   ├── BattleSelectScreen.lua        # 关卡选择画面
│   ├── PartySelectScreen.lua         # 队伍编组画面
│   ├── BattleScreen.lua              # 战斗画面（3D场景 + UI）
│   ├── CharLibraryScreen.lua         # 角色库列表画面
│   ├── CharBuilderScreen.lua         # 角色构建器画面（5步向导）
│   └── LevelEditorScreen.lua         # 关卡编辑器画面
│
├── charbuilder/                      # 角色构建系统（数据层）
│   ├── BuildCharacterComp.lua        # 角色构建数据模型（Bonus Registry）
│   ├── SaveManager.lua               # JSON 持久化存储管理
│   ├── OperationStack.lua            # 撤销/重做操作栈
│   └── data/                         # 静态配置数据
│       ├── races.lua                 # 种族数据（人类、精灵、半精灵）
│       ├── classes.lua               # 职业数据（战士、法师、术士、牧师）
│       ├── backgrounds.lua           # 背景数据（侍僧、罪犯等5种）
│       └── ability_methods.lua       # 属性分配方法（标准阵列、购点）
│
├── battle/                           # 新战斗系统（ECS + Command + Rule Engine）
│   ├── BattleBase.lua                # 全局ID生成器 + 常量/枚举定义
│   ├── BattleWorld.lua               # 战斗世界主循环（5阶段）
│   ├── BattleLogger.lua              # 4级日志系统
│   ├── BattleRNG.lua                 # LCG确定性随机数生成器
│   ├── Entity.lua                    # 实体容器（组件挂载点）
│   ├── TurnManager.lua               # 回合管理器（先攻、回合推进）
│   │
│   ├── components/                   # ECS 组件
│   │   ├── CharacterComp.lua         # 角色属性组件（6属性、AC、速度、武器）
│   │   ├── HealthComp.lua            # 生命值组件（HP、临时HP）
│   │   ├── PositionComp.lua          # 位置组件（格子坐标 + 世界坐标）
│   │   ├── ConditionComp.lua         # 状态效果组件（buff/debuff管理）
│   │   ├── CasterResComp.lua         # 施法资源组件（法术位）
│   │   ├── BattleResComp.lua         # 战斗资源组件（动作/附赠动作/反应）
│   │   └── AIControllerComp.lua      # AI控制器组件（ICommandSource接口）
│   │
│   ├── command/                      # 命令系统（玩家/AI指令 → 战斗操作）
│   │   ├── CommandSystem.lua         # 命令队列 + 裁决器
│   │   ├── CommandQueue.lua          # 快照批处理命令队列
│   │   ├── CommandInputSystem.lua    # 命令输入轮询系统
│   │   ├── AttackCommand.lua         # 攻击命令
│   │   ├── CastSpellCommand.lua      # 施法命令
│   │   ├── MoveCommand.lua           # 移动命令
│   │   ├── EndTurnCommand.lua        # 结束回合命令
│   │   ├── DeclareCommand.lua        # 声明命令（两阶段提交，支持反制链）
│   │   └── counter/                  # 反制命令
│   │       ├── CounterCommand.lua    # 反制基类
│   │       └── CounterSpellCommand.lua # 反制术命令
│   │
│   ├── rule/                         # 规则引擎（D&D 5e 规则执行）
│   │   ├── RuleEngine.lua            # 规则引擎（快照批处理步骤执行）
│   │   ├── RuleContext.lua           # 规则上下文基类（schedule机制）
│   │   ├── ConditionUtils.lua        # Condition修正工具
│   │   ├── contexts/                 # 具体上下文
│   │   │   ├── AttackContext.lua     # 攻击上下文（命中判定）
│   │   │   ├── DamageContext.lua     # 伤害上下文
│   │   │   ├── SavingThrowContext.lua# 豁免检定上下文
│   │   │   ├── MoveContext.lua       # 移动上下文
│   │   │   ├── StartTurnContext.lua  # 回合开始上下文
│   │   │   └── EndTurnContext.lua    # 回合结束上下文
│   │   └── steps/                    # 具体步骤
│   │       ├── AttackStep.lua        # 攻击步骤
│   │       ├── DamageStep.lua        # 伤害步骤
│   │       ├── HealStep.lua          # 治疗步骤
│   │       ├── MoveStep.lua          # 移动步骤
│   │       ├── SavingThrowStep.lua   # 豁免步骤
│   │       ├── ApplyConditionStep.lua# 施加状态步骤
│   │       ├── RemoveConditionStep.lua# 移除状态步骤
│   │       ├── ResourceConsumeStep.lua# 资源消耗步骤
│   │       ├── StartTurnStep.lua     # 回合开始步骤
│   │       └── EndTurnStep.lua       # 回合结束步骤
│   │
│   ├── condition/                    # 状态效果系统
│   │   ├── ConditionBase.lua         # 状态基类（工厂模式 + interest位掩码）
│   │   ├── ConditionRegistry.lua     # 状态注册表（惰性加载）
│   │   └── conditions/              # 10种具体状态实现
│   │       ├── FrightenedCondition.lua
│   │       ├── BlessedCondition.lua
│   │       ├── MageArmorCondition.lua
│   │       ├── ShieldCondition.lua
│   │       ├── ConcentrationCondition.lua
│   │       ├── InvisibleCondition.lua
│   │       ├── PoisonedCondition.lua
│   │       ├── HexedCondition.lua
│   │       ├── StunnedCondition.lua
│   │       └── ParalyzedCondition.lua
│   │
│   ├── event/                        # 事件系统
│   │   └── EventBus.lua              # 缓冲发布/订阅 + 表现层事件
│   │
│   ├── ai/                           # AI 系统
│   │   ├── AIEvaluator.lua           # 策略评估器（优先级匹配）
│   │   ├── AIConditionChecker.lua    # 条件检查器（20+ 条件类型）
│   │   └── AIActionResolver.lua      # 动作解析器（策略 → Command）
│   │
│   ├── resolvers/                    # 解析器
│   │   └── SpellResolver.lua         # 法术效果解析（effects → RuleSteps）
│   │
│   ├── presentation/                 # 表现层（逻辑 → 视觉）
│   │   ├── Presentation.lua          # 桥接 BattleWorld ↔ VFX
│   │   ├── AnimQueue.lua             # 动画队列（顺序播放）
│   │   └── EventHandlers.lua         # 事件→动画映射（12种事件类型）
│   │
│   ├── data/                         # 战斗数据配置
│   │   ├── characters.lua            # 角色模板（玩家+敌人）
│   │   ├── encounters.lua            # 遭遇战配置
│   │   ├── spells.lua                # 法术数据（戏法~7环）
│   │   ├── weapons.lua               # 武器数据
│   │   ├── condition_templates.lua   # 状态效果模板
│   │   └── ai_strategies.lua         # AI策略配置
│   │
│   └── test/                         # 测试文件
│       ├── TestAutoSource.lua
│       └── test_phase1~6.lua, test_goblin_encounter.lua
│
├── battle_test_main.lua              # 战斗测试入口
│
└── (旧版战斗系统，遗留代码)
    ├── BattleManager.lua             # 旧版战斗管理器（~2600行单体）
    ├── BattleGrid.lua                # 10×14 格子系统 + Dijkstra寻路
    ├── BattleUI.lua                  # BG3风格战斗UI
    ├── BattleVFX.lua                 # Tween动画队列
    ├── Characters.lua                # 6个预设角色工厂
    ├── DnDRules.lua                  # 纯D&D 5e规则函数
    ├── FloatingText.lua              # 3D→2D投影浮动文字
    ├── ReactionSystem.lua            # 反制术链系统
    └── StatusEffects.lua             # 20+状态效果类型
```

### 1.2 新旧系统关系

项目存在**两套战斗系统**：

| 系统 | 目录 | 状态 | 说明 |
|------|------|------|------|
| **新系统** | `battle/` | ✅ 活跃开发 | ECS架构, Command模式, RuleEngine |
| **旧系统** | 根目录单文件 | ⚠️ 遗留 | BattleManager单体, 仍被BattleScreen引用 |

当前 `BattleScreen.lua` 仍然使用旧版 `BattleManager` 进行实际战斗渲染和交互。新系统 `battle/` 已具备完整的逻辑层，但表现层对接尚未完成。

---

## 2. 画面导航流程与架构

### 2.1 ScreenManager 架构

`ScreenManager` 是全局画面生命周期管理器，负责画面注册、切换和事件转发。

**核心接口**：
```
┌──────────────────────────────────────────────────────┐
│                  ScreenManager                        │
├──────────────────────────────────────────────────────┤
│ register(name, screen)        -- 注册画面模块         │
│ switchTo(name, params)        -- 切换画面              │
│ update(dt)                    -- 转发Update事件        │
│ onMouseUp(eventType, eventData) -- 转发鼠标事件       │
│ restoreBackgroundViewport()   -- 恢复非战斗背景        │
│ getCurrentName()              -- 获取当前画面名        │
├──────────────────────────────────────────────────────┤
│ bgScene: Scene                -- 非战斗背景场景        │
│ bgCamera: Camera              -- 非战斗背景相机        │
└──────────────────────────────────────────────────────┘
```

**画面模块规范**（每个 Screen 必须导出）：
```lua
-- 必须导出
Init(params)    -- 画面初始化，params 为切换时传入的参数
Shutdown()      -- 画面销毁，清理资源

-- 可选导出
Update(dt)      -- 每帧更新
OnMouseUp(eventType, eventData) -- 鼠标抬起事件
```

**切换流程**：
```
switchTo("NewScreen", params)
  │
  ├─ currentScreen.Shutdown()     -- 1. 关闭旧画面
  │
  ├─ currentScreen = screens[name] -- 2. 切换引用
  │
  └─ currentScreen.Init(params)   -- 3. 初始化新画面
```

### 2.2 画面注册（main.lua）

```lua
SM.register("Hub",          HubScreen)          -- 主菜单
SM.register("BattleSelect", BattleSelectScreen) -- 关卡选择
SM.register("PartySelect",  PartySelectScreen)  -- 队伍编组
SM.register("Battle",       BattleScreen)       -- 战斗
SM.register("LevelEditor",  LevelEditorScreen)  -- 关卡编辑
SM.register("CharLibrary",  CharLibraryScreen)  -- 角色库
SM.register("CharBuilder",  CharBuilderScreen)  -- 角色构建
```

### 2.3 导航流程图

```
                         ┌─────────────┐
                         │  程序启动     │
                         │  Start()     │
                         └──────┬──────┘
                                │
                                ▼
                    ┌───────────────────────┐
                    │      HubScreen        │
                    │      (主菜单)          │
                    ├───────────────────────┤
                    │  ⚔️ 战斗              │──────────────────┐
                    │  📋 角色库             │──────┐           │
                    │  🗺️ 关卡编辑           │──┐   │           │
                    └───────────────────────┘  │   │           │
                                               │   │           │
                 ┌─────────────────────────────┘   │           │
                 │                                 │           │
                 ▼                                 ▼           ▼
    ┌──────────────────┐              ┌──────────────────┐  ┌──────────────────┐
    │ LevelEditorScreen│              │ CharLibraryScreen│  │BattleSelectScreen│
    │ (关卡编辑器)       │              │ (角色库列表)      │  │ (关卡选择)        │
    ├──────────────────┤              ├──────────────────┤  ├──────────────────┤
    │ 返回 → Hub       │              │ 新建角色          │  │ 选择关卡          │
    └──────────────────┘              │ 编辑角色          │  │ 返回 → Hub       │
                                      │ 删除角色          │  └────────┬─────────┘
                                      │ 返回 → Hub       │           │
                                      └───┬──────────────┘           │
                                          │                          │
                          新建/编辑 │                          │ 选择关卡
                                          ▼                          ▼
                              ┌──────────────────┐      ┌──────────────────┐
                              │ CharBuilderScreen│      │ PartySelectScreen│
                              │ (角色构建 5步向导) │      │ (队伍编组)        │
                              ├──────────────────┤      ├──────────────────┤
                              │ 步骤1: 种族选择   │      │ 从角色库选人      │
                              │ 步骤2: 职业选择   │      │ 返回 → BattleSelect│
                              │ 步骤3: 属性分配   │      └────────┬─────────┘
                              │ 步骤4: 背景选择   │               │
                              │ 步骤5: 总览&保存  │               │ 确认队伍
                              │ 保存 → CharLibrary│               ▼
                              │ 取消 → CharLibrary│      ┌──────────────────┐
                              └──────────────────┘      │  BattleScreen    │
                                                        │  (战斗画面)       │
                                                        ├──────────────────┤
                                                        │ 3D战场 + BG3式UI │
                                                        │ 回合制战斗       │
                                                        │ 胜利/失败 → Hub  │
                                                        └──────────────────┘
```

### 2.4 各画面职责详述

| 画面 | 文件 | 职责 | 关键交互 |
|------|------|------|---------|
| **HubScreen** | `screens/HubScreen.lua` | 主菜单入口，BG3暗色风格，提供3个功能入口 | 3个按钮分别跳转到 BattleSelect / CharLibrary / LevelEditor |
| **BattleSelectScreen** | `screens/BattleSelectScreen.lua` | 展示所有可选关卡（遭遇战），卡片式布局 | 点击关卡卡片 → 传递 `encounterId` 到 PartySelect |
| **PartySelectScreen** | `screens/PartySelectScreen.lua` | 从可用角色池中选择上场队伍 | 接收 `encounterId`，选好队伍后跳转 Battle |
| **BattleScreen** | `screens/BattleScreen.lua` | 战斗主画面：创建3D场景、初始化BattleManager、处理战斗循环 | 使用旧版 BattleManager 驱动战斗 |
| **CharLibraryScreen** | `screens/CharLibraryScreen.lua` | 角色库列表，滚动卡片展示所有已保存角色 | 新建/编辑 → CharBuilder；删除弹确认对话框 |
| **CharBuilderScreen** | `screens/CharBuilderScreen.lua` | 5步角色构建向导（Tabs组件） | 种族→职业→属性→背景→总览，保存后返回 CharLibrary |
| **LevelEditorScreen** | `screens/LevelEditorScreen.lua` | 关卡编辑器（在建） | 返回 Hub |

### 2.5 画面间参数传递

```lua
-- BattleSelect → PartySelect
SM.switchTo("PartySelect", { encounterId = "hag_coven" })

-- PartySelect → Battle
SM.switchTo("Battle", { encounterId = "hag_coven", party = selectedParty })

-- CharLibrary → CharBuilder（编辑已有角色）
SM.switchTo("CharBuilder", { charId = "existing-char-uuid" })

-- CharLibrary → CharBuilder（新建角色）
SM.switchTo("CharBuilder", { charId = nil })

-- CharBuilder → CharLibrary（保存后返回）
SM.switchTo("CharLibrary")

-- 任何画面 → Hub（返回主菜单）
SM.switchTo("Hub")
```

---

## 3. CharacterLibrary 角色库系统设计

### 3.1 系统概览

角色库系统允许玩家创建、编辑、删除和管理 DnD 5e 角色。整个系统分为**数据层**和 **UI 层**两部分。

```
┌─ UI 层 ─────────────────────────────────────────────────────────┐
│  CharLibraryScreen.lua        CharBuilderScreen.lua              │
│  (角色列表)                    (5步构建向导)                       │
└─────────────────────┬───────────────────┬───────────────────────┘
                      │ 读取/删除          │ 读取/保存/撤销
┌─ 数据层 ────────────┼───────────────────┼───────────────────────┐
│                     ▼                   ▼                        │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────┐           │
│  │ SaveManager   │  │BuildCharComp │  │OperationStack│           │
│  │ (JSON持久化)  │  │(数据模型)     │  │(撤销/重做)    │           │
│  └──────┬───────┘  └──────┬───────┘  └──────────────┘           │
│         │                 │                                      │
│         │           ┌─────┴──────────────────┐                   │
│         │           │  data/ (静态配置)        │                   │
│         │           │  races.lua              │                   │
│         │           │  classes.lua            │                   │
│         │           │  backgrounds.lua        │                   │
│         │           │  ability_methods.lua    │                   │
│         ▼           └────────────────────────┘                   │
│  ┌──────────────┐                                                │
│  │ 本地文件系统   │                                                │
│  │ AppPrefsDir/  │                                                │
│  │  meta.json    │                                                │
│  │  char_xxx.json│                                                │
│  └──────────────┘                                                │
└──────────────────────────────────────────────────────────────────┘
```

### 3.2 BuildCharacterComp — 角色数据模型

核心数据组件（~400行），管理角色创建过程中的所有数据和属性计算。

**关键特性 — Bonus Registry（加值注册表）**：

所有属性修正都通过统一的 Bonus Registry 管理，类似于 D&D Beyond 的"加值来源追踪"：

```lua
-- Bonus Registry 条目结构
{
    id = "racial_str",           -- 唯一标识
    source = "race",             -- 来源类型: "race" | "class" | "background" | "manual"
    sourceLevel = 0,             -- 来源等级（职业专用）
    category = "ability_bonus",  -- 分类: "ability_bonus" | "skill_prof" | "save_prof" | "hp" | ...
    key = "STR",                 -- 具体键（属性名/技能名/...）
    value = 2,                   -- 数值
}
```

**主要方法**：

| 方法 | 说明 |
|------|------|
| `BCC.New()` | 创建空白角色 |
| `char:setRace(raceId, subraceId)` | 设置种族（清除旧种族bonus，添加新bonus） |
| `char:setClass(classId, subclassId)` | 设置职业 |
| `char:setAbilityAssignment(assignments)` | 设置属性分配（标准阵列） |
| `char:setBackground(bgId)` | 设置背景 |
| `char:recalculate()` | 重算所有衍生属性（AC、HP、修正值等） |
| `char:toBattleTemplate()` | 导出为战斗模板格式（供Entity.fromTemplate使用） |
| `char:serialize()` / `BCC.Deserialize(data)` | 序列化/反序列化 |
| `char:getFinalAbility(idx)` | 获取最终属性值（基础+所有bonus） |

**衍生属性自动计算（recalculate）**：
```
基础属性 (assignments) + 种族加值 (bonus registry)
  → 最终属性值 → 属性修正值
  → HP = hitDice最大面 + CON修正
  → AC = 10 + DEX修正（无甲）
  → 熟练加值 = 基于等级查表
  → 攻击加值 = 属性修正 + 熟练加值
```

### 3.3 SaveManager — 持久化管理

使用 `cjson` + 文件系统API实现本地 JSON 存储。

**存储结构**：
```
AppPreferencesDir/DnD5eBattle/
├── meta.json           # 索引文件，记录所有已保存角色的元信息
├── char_uuid1.json     # 角色1的完整序列化数据
├── char_uuid2.json     # 角色2的完整序列化数据
└── ...
```

**meta.json 格式**：
```json
{
  "characters": [
    {
      "id": "uuid-string",
      "name": "Aldric",
      "race": "Human",
      "class": "Fighter",
      "level": 1,
      "updatedAt": 1709500000
    }
  ]
}
```

**主要API**：

| 方法 | 说明 |
|------|------|
| `SaveManager.SaveCharacter(char)` | 保存角色（新建或更新） |
| `SaveManager.LoadCharacter(id)` | 加载单个角色的完整数据 |
| `SaveManager.DeleteCharacter(id)` | 删除角色及其数据文件 |
| `SaveManager.ListCharacters()` | 返回所有角色的元信息列表 |
| `SaveManager.EnsurePresets()` | 首次启动时创建预设角色（Aldric + Mira） |

### 3.4 OperationStack — 撤销/重做

基于深拷贝快照实现的操作历史栈，最大保留 50 步。

```
push(currentComp)   →  保存当前状态的序列化快照到 undoStack
undo()              →  undoStack.pop() → 返回上一个快照数据
redo()              →  redoStack.pop() → 返回下一个快照数据
canUndo() / canRedo()
```

**工作流**：
```
用户操作前 → opStack:push(char)    -- 保存快照
执行操作   → char:setRace(...)     -- 修改数据
撤销       → data = opStack:undo() -- 取出快照
           → char = BCC.Deserialize(data) -- 恢复
```

### 3.5 CharBuilderScreen — 5步向导流程

使用 `UI.Tabs` 组件实现的分步构建向导：

```
步骤1: 种族选择        步骤2: 职业选择        步骤3: 属性分配
┌─────────────────┐  ┌─────────────────┐  ┌─────────────────┐
│ [人类]  [精灵]   │  │ [战士]  [法师]   │  │ STR: [v 15]     │
│ [半精灵]         │  │ [术士]  [牧师]   │  │ DEX: [v 14]     │
│                 │  │                 │  │ CON: [v 13]     │
│ 选中后展示详情   │  │ 子职业选择       │  │ INT: [v 12]     │
│ 亚种展开选择     │  │ 技能选择(chips)  │  │ WIS: [v 10]     │
└─────────────────┘  └─────────────────┘  │ CHA: [v  8]     │
                                          │                 │
                                          │ 种族加值显示     │
                                          │ 修正值自动计算   │
                                          └─────────────────┘

步骤4: 背景选择        步骤5: 总览 & 保存
┌─────────────────┐  ┌─────────────────┐
│ [侍僧]  [罪犯]   │  │ 名称: ________  │
│ [平民英雄]       │  │ 种族: 精灵(高等) │
│ [贵族]  [士兵]   │  │ 职业: 法师 Lv1  │
│                 │  │ HP: 8  AC: 12   │
│ 技能熟练摘要     │  │ STR 8 DEX 14...│
│                 │  │ [保存角色]       │
└─────────────────┘  └─────────────────┘
```

### 3.6 静态配置数据

| 文件 | 内容 |
|------|------|
| `races.lua` | 3种族（Human, Elf+High/Wood亚种, Half-Elf），定义属性加值、速度、语言、特性 |
| `classes.lua` | 4职业（Fighter d10, Wizard d6, Warlock d8, Cleric d8），L1-20等级表、子职业、法术位表 |
| `backgrounds.lua` | 5背景（Acolyte, Criminal, Folk Hero, Noble, Soldier），技能熟练、工具、语言 |
| `ability_methods.lua` | 标准阵列 {15,14,13,12,10,8}，购点规则，`modifier()` / `proficiencyBonus()` 辅助函数 |

---

## 4. 核心战斗系统类图

### 4.1 总体架构

新战斗系统采用 **ECS + Command + Rule Engine** 三层架构：

```
┌─────────────────────────────────────────────────────────┐
│                     BattleWorld                          │
│              (战斗世界主循环 - 5阶段)                      │
│                                                         │
│  ┌─ Phase 1 ─┐  ┌─ Phase 2 ─┐  ┌─ Phase 3 ─┐          │
│  │ Command   │→│ Command   │→│  Event     │          │
│  │ Input     │  │ Execute   │  │  Dispatch  │          │
│  └───────────┘  └───────────┘  └────────────┘          │
│                                                         │
│  ┌─ Phase 4 ─┐  ┌─ Phase 5 ─┐                          │
│  │Adjudicate │→│   Rule    │                          │
│  │           │  │ Execute   │                          │
│  └───────────┘  └───────────┘                          │
│                                                         │
│  ┌─ 依赖 ─────────────────────────────────────────┐    │
│  │ TurnManager  EventBus  BattleRNG  BattleLogger │    │
│  └────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────┘
```

### 4.2 BattleWorld 5阶段循环

```
tick()
 │
 ├─ Phase 1: CommandInput
 │   CommandInputSystem 轮询所有 ICommandSource（玩家UI / AI）
 │   收集 Command 对象加入 CommandQueue
 │
 ├─ Phase 2: CommandExecute
 │   CommandQueue 快照当前批次
 │   逐个执行 Command → 产生 RuleStep 列表
 │   将步骤提交给 RuleEngine
 │
 ├─ Phase 3: EventDispatch
 │   EventBus 刷新缓冲区
 │   分发事件给订阅者
 │   产生表现层事件（供 Presentation 消费）
 │
 ├─ Phase 4: Adjudication (裁决)
 │   检查 DeclareCommand 状态机
 │   处理两阶段提交 (DECLARING → PENDING → APPROVED/REJECTED)
 │   支持反制链 (Counterspell chains)
 │
 └─ Phase 5: RuleExecute
     RuleEngine 快照当前步骤
     创建对应 RuleContext
     执行步骤（掷骰、判定、应用效果）
     可能 schedule 新的步骤（链式反应）
```

### 4.3 Entity + Components (ECS层)

```
┌──────────────────────────────────────────────────┐
│                    Entity                        │
│  (实体 - 纯数据容器，组件挂载点)                   │
├──────────────────────────────────────────────────┤
│  id: number (BattleBase.nextId())                │
│  name: string                                    │
│  team: "player" | "enemy"                        │
│  alive: boolean                                  │
│  components: table<string, Component>            │
├──────────────────────────────────────────────────┤
│  addComponent(name, comp)                        │
│  getComponent(name) → comp                       │
│  Entity.fromTemplate(charData) → Entity          │
└──────────────────────────────────────────────────┘
         │
         │  Entity.fromTemplate() 自动创建以下组件:
         │
    ┌────┴──────────────────────────────────────────────┐
    │                                                    │
    ▼                    ▼                    ▼          ▼
┌──────────┐  ┌──────────────┐  ┌──────────┐  ┌──────────────┐
│CharComp  │  │ HealthComp   │  │ PosComp  │  │ConditionComp │
├──────────┤  ├──────────────┤  ├──────────┤  ├──────────────┤
│name      │  │hpMax: number │  │gridX     │  │conditions[]  │
│class     │  │hpLeft: number│  │gridY     │  ├──────────────┤
│level     │  │tempHp: number│  │worldPos  │  │add(cond)     │
│attributes│  ├──────────────┤  └──────────┘  │remove(id)    │
│  [1..6]  │  │takeDamage()  │               │getByInterest│
│ac        │  │heal()        │               │findByType() │
│speed     │  │isAlive()     │               └──────────────┘
│weapons[] │  └──────────────┘
│damageDice│          ▼                    ▼
│profBonus │  ┌──────────────┐  ┌──────────────┐
│spellSave │  │CasterResComp │  │BattleResComp │
│features[]│  ├──────────────┤  ├──────────────┤
└──────────┘  │slotLeft[1-9] │  │actionLeft    │
              │slotMax[1-9]  │  │bonusActLeft  │
              ├──────────────┤  │reactionLeft  │
              │consumeSlot() │  │moveDistLeft  │
              │hasSlot()     │  ├──────────────┤
              └──────────────┘  │consume()     │
                                │reset()       │
                                └──────────────┘

              ┌──────────────────┐
              │ AIControllerComp │ (仅enemy实体)
              ├──────────────────┤
              │ strategyId       │
              │ ICommandSource   │
              ├──────────────────┤
              │ collectCommands()│ → 调用 AIEvaluator
              │ _initReactions() │ → 注册反应式行为
              └──────────────────┘
```

### 4.4 Command 系统

```
                    ┌─────────────────┐
                    │  CommandSystem   │
                    │  (命令调度器)     │
                    ├─────────────────┤
                    │ submit(cmd)     │
                    │ processQueue()  │
                    └────────┬────────┘
                             │
                    ┌────────┴────────┐
                    │  CommandQueue   │
                    │  (快照批处理)    │
                    ├─────────────────┤
                    │ enqueue(cmd)    │
                    │ snapshot()      │
                    │ executeAll()    │
                    └────────┬────────┘
                             │
              ┌──────────────┼──────────────┐──────────────┐
              ▼              ▼              ▼              ▼
     ┌──────────────┐ ┌──────────┐ ┌──────────────┐ ┌──────────┐
     │AttackCommand │ │MoveCmd   │ │CastSpellCmd  │ │EndTurnCmd│
     ├──────────────┤ ├──────────┤ ├──────────────┤ ├──────────┤
     │source Entity │ │source    │ │source        │ │source    │
     │target Entity │ │path[]    │ │spellId       │ ├──────────┤
     ├──────────────┤ ├──────────┤ │target        │ │execute() │
     │execute():    │ │execute():│ │castLevel     │ └──────────┘
     │ ResourceStep │ │ MoveStep │ ├──────────────┤
     │ + AttackStep │ └──────────┘ │execute():    │
     └──────────────┘              │ ResourceStep │
                                   │ + SpellResolve│
                                   └──────────────┘

     ┌──────────────────┐
     │ DeclareCommand   │ (两阶段提交，支持反制链)
     ├──────────────────┤
     │ state: DeclareState (DECLARING→PENDING→APPROVED/REJECTED)
     │ innerCommand      │ (被包装的实际命令)
     │ counterWindow     │ (反制时间窗口)
     ├──────────────────┤
     │ declare()         │ → DECLARING
     │ submit()          │ → PENDING (等待反制)
     │ approve()         │ → APPROVED (执行innerCommand)
     │ reject()          │ → REJECTED (被反制)
     └──────────────────┘
              │
              │ 被反制时
              ▼
     ┌────────────────────┐
     │ CounterSpellCommand│
     │ (反制术命令)         │
     ├────────────────────┤
     │ 自身也是 DeclareCmd │ → 形成反制链
     │ (反制的反制...)      │
     └────────────────────┘
```

### 4.5 Rule Engine (规则引擎)

```
┌─────────────────────────────────────────────────────┐
│                   RuleEngine                         │
│              (快照批处理步骤执行器)                     │
├─────────────────────────────────────────────────────┤
│ submit(step)              -- 提交步骤               │
│ processSteps()            -- 快照并执行当前批次       │
│ 步骤执行 → 创建Context → Context.schedule(newStep)  │
└──────────┬──────────────────────────────────────────┘
           │
           │ 每个 Step 对应一个 Context
           │
    ┌──────┴──────────────────────────────────────────────────┐
    │                    RuleContext (基类)                     │
    │  提供 schedule(step) 机制，允许步骤执行时产生新步骤        │
    │  (链式反应：攻击→判定命中→造成伤害→触发集中检定→...)       │
    └──────┬──────────────────────────────────────────────────┘
           │
    ┌──────┼──────────┬──────────┬──────────┬─────────┐
    ▼      ▼          ▼          ▼          ▼         ▼
Attack  Damage  SavingThrow   Move    StartTurn  EndTurn
Context Context  Context    Context  Context   Context

Step 类型一览:
┌──────────────────────────────────────────────────────────┐
│ AttackStep         — 攻击判定（掷d20、对比AC、暴击判定）    │
│ DamageStep         — 伤害结算（掷伤害骰、应用抗性/易伤）    │
│ HealStep           — 治疗结算                              │
│ SavingThrowStep    — 豁免检定（掷d20、对比DC、条件修正）    │
│ MoveStep           — 移动执行（更新PositionComp）           │
│ ApplyConditionStep — 施加状态（创建Condition实例）          │
│ RemoveConditionStep— 移除状态                              │
│ ResourceConsumeStep— 消耗资源（动作/法术位等）              │
│ StartTurnStep      — 回合开始处理（资源刷新、状态tick）      │
│ EndTurnStep        — 回合结束处理（状态过期、连续检定）      │
└──────────────────────────────────────────────────────────┘
```

### 4.6 Condition 系统

```
┌─────────────────────────────────────────────────────┐
│               ConditionBase (工厂基类)                │
├─────────────────────────────────────────────────────┤
│ id: string              -- 唯一标识                   │
│ name: string            -- 显示名                     │
│ interest: number        -- 位掩码 (ATTACK|DAMAGE|...) │
│ duration: number|nil    -- 剩余回合                    │
│ concentration: boolean  -- 是否需要集中                │
│ sourceEntityId: number  -- 施加者                     │
├─────────────────────────────────────────────────────┤
│ modify(context, entity) -- 修正上下文数据              │
│ onTurnStart(entity)     -- 回合开始触发                │
│ onTurnEnd(entity)       -- 回合结束触发                │
└─────────────────────────────────────────────────────┘
         │
         │ ConditionRegistry（惰性加载注册表）
         │
    ┌────┴────────────────────────────────────────────┐
    │                                                  │
    ▼         ▼           ▼          ▼         ▼      │
Frightened  Blessed   MageArmor  Shield   Invisible   │
  (劣势)    (+1d4)    (AC=13+DEX) (AC+5)  (攻击优势)   │
                                                       │
    ▼           ▼           ▼        ▼         ▼      │
Concentration Poisoned    Hexed   Stunned  Paralyzed  │
  (受伤检定)    (劣势)    (+1d6黯蚀) (失能)   (失能+暴击)│
└──────────────────────────────────────────────────────┘

Interest 位掩码用途:
  当处理 AttackContext 时 → 只查询 interest & ATTACK 的 conditions
  当处理 DamageContext 时 → 只查询 interest & DAMAGE 的 conditions
  避免遍历所有 condition，性能优化
```

### 4.7 AI 系统

```
┌──────────────────────────────────────────────────────────────┐
│                   AI 系统工作流                                │
│                                                              │
│  AIControllerComp.collectCommands()                          │
│       │                                                      │
│       ▼                                                      │
│  ┌──────────────┐    读取策略配置                              │
│  │ AIEvaluator  │ ←──── ai_strategies.lua                    │
│  │ (策略评估器)  │                                             │
│  ├──────────────┤                                             │
│  │ 1. 遍历 priorities 数组                                    │
│  │ 2. 逐条检查 conditions                                    │
│  │    └→ AIConditionChecker.check()                          │
│  │ 3. 第一条满足的 priority → 执行其 action                   │
│  │ 4. 无满足 → fallbackAction (end_turn)                     │
│  └──────┬───────┘                                             │
│         │                                                     │
│         ▼                                                     │
│  ┌──────────────────┐                                         │
│  │ AIActionResolver │                                         │
│  │ (动作解析器)      │                                         │
│  ├──────────────────┤                                         │
│  │ action → Command 对象                                      │
│  │                                                            │
│  │ "attack"     → AttackCommand                              │
│  │ "cast_spell" → CastSpellCommand                           │
│  │ "end_turn"   → EndTurnCommand                             │
│  │                                                            │
│  │ targetSelect:                                              │
│  │   "nearest_enemy"                  → 最近敌人              │
│  │   "lowest_hp_enemy"                → 最低HP敌人            │
│  │   "nearest_enemy_missing_condition" → 缺特定debuff的敌人   │
│  │   "enemy_with_buff"                → 有buff的敌人          │
│  │   "self"                           → 自身                  │
│  └──────────────────┘                                         │
│                                                              │
│  ┌──────────────────────┐                                     │
│  │ AIConditionChecker   │ (20+ 条件类型)                      │
│  ├──────────────────────┤                                     │
│  │ "has_action"                    -- 有动作资源               │
│  │ "has_reaction"                  -- 有反应资源               │
│  │ "has_spell_slot"                -- 有指定等级法术位         │
│  │ "enemy_in_range"                -- 敌人在范围内             │
│  │ "enemy_count_in_range"          -- 范围内敌人数量           │
│  │ "hp_below_percent"              -- HP低于百分比             │
│  │ "round_lte"                     -- 当前回合<=N             │
│  │ "self_missing_condition"        -- 自身缺少特定状态         │
│  │ "any_enemy_has_condition"       -- 任意敌人有特定状态       │
│  │ "any_enemy_missing_condition_in_range" -- 范围内敌人缺状态 │
│  │ "has_feature"                   -- 有特定特性               │
│  │ "ally_adjacent"                 -- 相邻有友军               │
│  │ ...                                                        │
│  └──────────────────────┘                                     │
└──────────────────────────────────────────────────────────────┘
```

### 4.8 事件系统 & 表现层

```
┌────────────────────────────────────────────────────────┐
│                    EventBus                            │
│              (缓冲发布/订阅系统)                         │
├────────────────────────────────────────────────────────┤
│ emit(eventType, data)      -- 发射事件(入缓冲区)        │
│ flush()                    -- 刷新缓冲区,分发事件       │
│ on(eventType, callback)    -- 订阅事件                  │
│ off(eventType, callback)   -- 取消订阅                  │
│                                                        │
│ 缓冲机制: 事件不立即分发,等Phase 3统一刷新              │
│ 确保同一tick内事件顺序一致                              │
└────────────┬───────────────────────────────────────────┘
             │
             │ 事件类型 (12种)
             │  attack_hit / attack_miss / damage_dealt
             │  heal_applied / condition_applied / condition_removed
             │  entity_died / spell_cast / movement_complete
             │  turn_start / turn_end / battle_end
             │
             ▼
┌────────────────────────────────────────────────────────┐
│                 Presentation                           │
│           (逻辑层 ↔ 视觉层 桥接器)                      │
├────────────────────────────────────────────────────────┤
│ 订阅 EventBus 事件                                     │
│ 将事件转换为 AnimQueue 动画指令                         │
│                                                        │
│  EventHandlers (事件→动画映射):                         │
│    attack_hit   → 攻击命中动画 + 伤害数字               │
│    damage_dealt → 受击闪烁 + 血条变化                   │
│    entity_died  → 死亡动画 + 移除                       │
│    spell_cast   → 法术特效                              │
│    ...                                                 │
└────────────┬───────────────────────────────────────────┘
             │
             ▼
┌────────────────────────────────────────────────────────┐
│                  AnimQueue                             │
│             (顺序动画播放队列)                           │
├────────────────────────────────────────────────────────┤
│ enqueue(animFunc)          -- 入队动画                  │
│ update(dt)                 -- 每帧推进                  │
│ isPlaying()                -- 是否还在播放               │
│                                                        │
│ 动画播完后通知 BattleWorld 继续推进逻辑                  │
│ (WorldState: WAITING_PRESENTATION → RUNNING)           │
└────────────────────────────────────────────────────────┘
```

### 4.9 辅助系统

```
┌──────────────────────┐  ┌──────────────────────┐  ┌──────────────────────┐
│    BattleBase        │  │    TurnManager       │  │     BattleRNG        │
├──────────────────────┤  ├──────────────────────┤  ├──────────────────────┤
│ nextId() → number    │  │ entities[]           │  │ seed: number         │
│ reset()              │  │ initiativeOrder[]    │  │ roll(sides) → number │
│                      │  │ currentIndex         │  │ rollD20() → number   │
│ 常量定义:            │  │ roundNumber          │  │ rollDice(n,s,b)      │
│  AbilityIndex        │  ├──────────────────────┤  │                      │
│   {STR=1..CHA=6}    │  │ rollInitiative(rng)  │  │ LCG算法:             │
│  ConditionInterest   │  │ getCurrentEntity()   │  │  a=1664525           │
│   {ATTACK,DAMAGE,..}│  │ nextTurn()           │  │  c=1013904223        │
│  DeclareState        │  │ getRound()           │  │  m=2^32              │
│   {DECLARING,..}     │  │ _skipDead: boolean   │  │ 确定性:同seed同结果  │
│  WorldState          │  │                      │  │ 支持录像回放/联网同步│
│   {RUNNING,..}       │  └──────────────────────┘  └──────────────────────┘
│  ResourceType        │
│   {ACTION,..}        │  ┌──────────────────────┐
└──────────────────────┘  │   BattleLogger       │
                          ├──────────────────────┤
                          │ level: 1-4           │
                          │  1=ERROR 2=WARN      │
                          │  3=INFO  4=DEBUG     │
                          │ log(level, msg)      │
                          └──────────────────────┘
```

### 4.10 旧版战斗系统（遗留）

旧版系统为单体架构，主要由以下文件组成，目前仍被 `BattleScreen.lua` 引用：

| 文件 | 行数 | 职责 |
|------|------|------|
| `BattleManager.lua` | ~2600 | 战斗状态机（初始化、回合循环、AI、UI更新、战斗结束） |
| `BattleGrid.lua` | ~500 | 10×14 格子系统、Dijkstra寻路、5种地形类型 |
| `BattleUI.lua` | ~800 | BG3风格UI（技能栏、角色面板、血条、回合指示） |
| `BattleVFX.lua` | ~400 | Tween动画队列（攻击、受击、死亡、法术特效） |
| `Characters.lua` | ~200 | 6个预设角色工厂函数 |
| `DnDRules.lua` | ~300 | 纯D&D 5e规则：攻击判定、伤害、豁免、先攻 |
| `FloatingText.lua` | ~150 | 3D→2D投影浮动伤害数字 |
| `ReactionSystem.lua` | ~250 | 反制术链系统（最多3层嵌套） |
| `StatusEffects.lua` | ~350 | 20+状态效果类型及其判定逻辑 |

---

## 5. 数据配置模板与说明

### 5.1 角色模板 (characters.lua)

**文件路径**: `scripts/battle/data/characters.lua`

角色模板定义了所有可参战角色的完整属性，被 `Entity.fromTemplate()` 消费。

```lua
characters["角色ID"] = {
    -- ═══ 基础信息 ═══
    name  = "角色名",                 -- string: 显示名
    team  = "player",                -- "player" | "enemy"
    class = "Fighter",               -- string: 职业（UI显示 + 逻辑分支）
    subclass = "Champion",           -- string: 子职业
    level = 1,                       -- number: 等级（0 = 怪物/NPC）
    color = "fighter",               -- string: UI颜色标识

    -- ═══ 战斗属性 ═══
    hpMax = 12,                      -- number: 最大HP
    ac    = 18,                      -- number: 护甲等级
    speed = 6,                       -- number: 移动速度（格，1格=5尺）
    proficiencyBonus = 2,            -- number: 熟练加值

    -- ═══ 六项属性 ═══
    attributes = { 16, 13, 14, 10, 12, 8 },
    -- 索引: [1]=STR, [2]=DEX, [3]=CON, [4]=INT, [5]=WIS, [6]=CHA

    -- ═══ 豁免熟练 ═══
    saveProficiencies = { [1] = true, [3] = true },
    -- key = 属性索引, value = true 表示熟练

    -- ═══ 物理攻击 ═══
    attackBonus = 5,                 -- number: 攻击加值
    damageDice = {                   -- table: 伤害骰
        count = 1,                   -- 骰子数量
        sides = 8,                   -- 骰子面数
        bonus = 3,                   -- 固定加值
        type  = "slashing",          -- 伤害类型
    },
    weaponId = "longsword",          -- string: 武器ID (引用 weapons.lua)

    -- ═══ 施法属性（可选，非施法者可省略）═══
    spellcastingAbility = "INT",     -- "INT" | "WIS" | "CHA"
    spellSaveDC    = 13,             -- number: 法术豁免DC (8+prof+ability mod)
    spellAttackMod = 5,              -- number: 法术攻击修正 (prof+ability mod)
    spellSlots = { 2, 0, 0, 0, 0, 0, 0, 0, 0 },
    -- 索引 [1]~[9] 对应 1~9 环法术位数量

    -- ═══ 术士专用（可选）═══
    pactSlotLevel = 5,               -- number: 契约位等级

    -- ═══ 已知法术（可选）═══
    cantrips    = { "fire_bolt" },   -- string[]: 戏法ID列表
    knownSpells = { "shield", "magic_missile" },  -- string[]: 法术ID列表
    covenSpells = { "counterspell" },-- string[]: 集会法术（鬼婆专用）
    covenSpellDC = 14,               -- number: 集会法术DC

    -- ═══ 天生施法（可选，怪物专用）═══
    innateSpellUses = {
        magic_missile = -1,          -- -1 = 随意施放
        plane_shift   = 2,           -- number = 每日次数
    },

    -- ═══ 特性 ═══
    features = {
        {
            id   = "second_wind",        -- string: 唯一标识
            name = "第二股风",            -- string: 显示名
            type = "second_wind",        -- string: 类型标识（逻辑分支用）
            actionType = "bonus",        -- "action" | "bonus" | "reaction"
            uses    = 1,                 -- number: 当前可用次数
            maxUses = 1,                 -- number: 最大次数
            healDice = { count=1, sides=10, bonus=1 },
            description = "说明文字",
        },
    },

    -- ═══ 标签与AI ═══
    tags = { "humanoid", "human" },  -- string[]: 标签（种族、类型）
    aiStrategy = "melee_fighter",    -- string: AI策略ID (引用 ai_strategies.lua)

    -- ═══ 怪物专用 ═══
    isHag = true,                    -- boolean: 鬼婆标记
    isCovenLeader = true,            -- boolean: 集会领袖

    -- ═══ 默认位置 ═══
    startX = 3,                      -- number: 默认出生X坐标
    startY = 2,                      -- number: 默认出生Y坐标
}
```

**完整示例** — 1级战士:

```lua
characters["aldric_fighter"] = {
    name = "Aldric",  team = "player",
    class = "Fighter", subclass = "None", level = 1,
    hpMax = 12, ac = 18, speed = 6, proficiencyBonus = 2,
    attributes = { 16, 13, 14, 10, 12, 8 },
    saveProficiencies = { [1] = true, [3] = true },
    attackBonus = 5,
    damageDice = { count = 1, sides = 8, bonus = 3, type = "slashing" },
    weaponId = "longsword",
    spellSlots = {},
    features = {
        { id = "second_wind", name = "第二股风", type = "second_wind",
          actionType = "bonus", uses = 1, maxUses = 1,
          healDice = { count=1, sides=10, bonus=1 },
          description = "附赠动作恢复 1d10+1 HP" },
    },
    aiStrategy = "melee_fighter",
    tags = { "humanoid", "human" },
    color = "fighter",
    startX = 3, startY = 2,
}
```

### 5.2 法术模板 (spells.lua)

**文件路径**: `scripts/battle/data/spells.lua`

```lua
spells["法术ID"] = {
    -- ═══ 基础信息 ═══
    name     = "法术名",             -- string: 显示名
    level    = 1,                    -- number: 法术环级 (0=戏法)
    castTime = "action",             -- "action" | "bonusAction" | "reaction"
    range    = 120,                  -- number: 射程（尺）
    concentration = false,           -- boolean: 是否需要集中

    -- ═══ 目标类型 ═══
    targetType = "single",           -- "single" | "self" | "ally" | "allies"
                                     -- | "aoe" | "cone" | "line" | "special"
    maxTargets = 3,                  -- number: 最大目标数（allies类型用）
    aoeRadius  = 20,                 -- number: AOE半径（尺，aoe类型用）
    coneLength = 15,                 -- number: 锥形长度（尺，cone类型用）
    lineLength = 100,                -- number: 线形长度（尺，line类型用）
    beamCount  = 2,                  -- number: 光束数量（多束法术用）

    -- ═══ 效果列表 ═══
    effects = {
        -- 效果类型见下方详述
    },

    -- ═══ 升环机制（可选）═══
    upcast = {
        extraDicePerLevel    = 1,    -- 每升一环额外骰子数
        extraTargetsPerLevel = 1,    -- 每升一环额外目标数
        extraBeamsPerLevel   = 1,    -- 每升一环额外光束数
        extraMissilesPerLevel = 1,   -- 每升一环额外飞弹数
        extraHealPerLevel    = 1,    -- 每升一环额外治疗骰
    },
}
```

**效果类型 (effect.type) 详述**：

| 类型 | 说明 | 关键字段 |
|------|------|---------|
| `"spellAttack"` | 法术攻击检定 | `attackType` ("ranged"\|"melee"), `damage` |
| `"savingThrow"` | 豁免检定 | `ability`, `dcAbility`, `onFail`, `onSuccess`, `repeatSave` |
| `"autoHit"` | 自动命中 | `missileCount`, `damage` |
| `"applyCondition"` | 施加状态 | `conditionId`, `duration`, `requiresHit` |
| `"heal"` | 治疗 | `dice`, `useAbilityMod` |
| `"removeCondition"` | 移除状态 | `removeType` ("magical") |
| `"utility"` | 功能性 | `utilityType` ("teleport"\|"plane_shift"), `distance` |
| `"sleep"` | 催眠特殊 | `hpPool`, `immuneTags` |

**完整示例** — 火球术:

```lua
spells["fireball"] = {
    name = "火球术", level = 3,
    castTime = "action", range = 150,
    targetType = "aoe", aoeRadius = 20,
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
```

### 5.3 状态效果模板 (condition_templates.lua)

**文件路径**: `scripts/battle/data/condition_templates.lua`

```lua
condition_templates["状态ID"] = {
    name            = "状态名",       -- string: 显示名
    description     = "描述文字",     -- string: 效果说明
    category        = "debuff",      -- "buff" | "debuff" | "mechanic"
    defaultDuration = 1,             -- number|nil: 默认持续回合 (nil=取决于来源)
    concentration   = false,         -- boolean: 是否需要施法者集中
    saveable        = true,          -- boolean: 是否可以通过豁免解除
    saveAbility     = "WIS",         -- string: 豁免属性 (saveable=true时)
    internal        = false,         -- boolean: 是否隐藏(不在UI显示)

    -- ═══ 特殊字段（部分状态专用）═══
    speedReduction  = 2,             -- number: 减速格数 (ray_of_frost_slow)
    incapacitated   = true,          -- boolean: 失能 (sleep)
    wakeOnDamage    = true,          -- boolean: 受伤苏醒 (sleep)
}
```

**已定义的 16 种状态模板**：

| ID | 名称 | 分类 | 可豁免 | 集中 | 说明 |
|----|------|------|--------|------|------|
| `frightened` | 恐惧 | debuff | WIS | - | 攻击劣势，不能靠近来源 |
| `poisoned` | 中毒 | debuff | CON | - | 攻击和属性检定劣势 |
| `stunned` | 震慑 | debuff | CON | - | 失能，STR/DEX豁免自动失败 |
| `paralyzed` | 麻痹 | debuff | WIS | - | 失能，近战暴击 |
| `invisible` | 隐身 | buff | - | ✓ | 攻击优势，被攻击劣势 |
| `blessed` | 祝福 | buff | - | ✓ | 攻击和豁免+1d4 |
| `hexed` | 妖术 | debuff | - | ✓ | 额外1d6黯蚀伤害 |
| `shield` | 护盾 | buff | - | - | AC+5 (1回合) |
| `mage_armor` | 法师护甲 | buff | - | - | AC=13+DEX |
| `shield_of_faith` | 信仰护盾 | buff | - | ✓ | AC+2 |
| `concentration` | 集中 | mechanic | - | - | 内部机制，不显示 |
| `bestow_curse` | 降咒 | debuff | WIS | ✓ | 诅咒效果 |
| `banished` | 放逐 | debuff | - | ✓ | 被移至其他位面 |
| `spirit_guardians` | 灵体守卫 | buff | - | ✓ | 范围辐光伤害 |
| `vicious_mockery` | 嘲讽 | debuff | - | - | 下次攻击劣势 |
| `ray_of_frost_slow` | 冰霜减速 | debuff | - | - | 速度-10ft |
| `sleep` | 睡眠 | debuff | - | - | 失能，受伤苏醒 |

### 5.4 遭遇战模板 (encounters.lua)

**文件路径**: `scripts/battle/data/encounters.lua`

```lua
encounters["遭遇战ID"] = {
    -- ═══ 基础信息 ═══
    name        = "遭遇战名称",       -- string: 显示名
    description = "描述文字",         -- string: 场景描述

    -- ═══ 参战方 ═══
    playerParty = {                  -- 玩家队伍
        { charId = "角色ID",         -- 引用 characters.lua 的 key
          position = { x = 3, y = 2 } }, -- 出生位置
    },

    enemyParty = {                   -- 敌方队伍
        { charId = "角色ID",
          position = { x = 5, y = 10 } },
    },

    -- ═══ 特殊规则 ═══
    specialRules = {
        covenActive       = true,    -- boolean: 集会模式
        covenBreakOnDeath  = true,    -- boolean: 死亡解散集会
        covenSpellDC       = 14,      -- number: 集会法术DC
        covenBondRange     = 6,       -- number: 集会纽带范围（格）
        altarPulseRound    = 3,       -- number: 祭坛脉冲间隔回合
    },

    -- ═══ 环境配置 ═══
    environment = {
        name     = "场景名",          -- string: 场景名称
        lighting = "dim",            -- "normal" | "dim" | "dark"
        terrain  = "swamp",          -- "forest" | "swamp" | "cave" | ...
        specialTiles = {             -- 特殊地格
            {
                x = 5, y = 7,        -- 坐标
                type = "altar",      -- "altar" | "bush" | "boulder"
                effect = "dark_pulse", -- "dark_pulse" | "half_cover" | "three_quarter_cover"
            },
        },
    },
}
```

**完整示例** — 地精伏击:

```lua
encounters["goblin_ambush"] = {
    name = "地精伏击",
    description = "密林小径遭遇地精伏击",
    playerParty = {
        { charId = "aldric_fighter", position = { x = 3, y = 2 } },
        { charId = "mira_wizard",    position = { x = 5, y = 2 } },
    },
    enemyParty = {
        { charId = "goblin_1", position = { x = 3, y = 8 } },
        { charId = "goblin_2", position = { x = 6, y = 9 } },
        { charId = "goblin_3", position = { x = 4, y = 10 } },
    },
    specialRules = { covenActive = false },
    environment = {
        name = "密林小径", lighting = "normal", terrain = "forest",
        specialTiles = {
            { x = 2, y = 6, type = "bush",    effect = "half_cover" },
            { x = 6, y = 7, type = "bush",    effect = "half_cover" },
            { x = 5, y = 5, type = "boulder", effect = "three_quarter_cover" },
        },
    },
}
```

### 5.5 武器模板 (weapons.lua)

**文件路径**: `scripts/battle/data/weapons.lua`

```lua
weapons["武器ID"] = {
    name       = "武器名",           -- string: 显示名
    range      = "melee",           -- "melee" | "ranged" | "special"
    damage     = {                  -- table: 基础伤害骰
        count = 1, sides = 8,
        bonus = 0, type = "slashing",
    },
    abilityMod = "STR",             -- "STR" | "DEX" | "CHA"：攻击/伤害使用的属性

    -- ═══ 武器特性（可选 boolean）═══
    finesse    = false,             -- 灵巧：可用STR或DEX
    light      = false,             -- 轻型：可双持
    thrown     = false,             -- 投掷
    versatile  = false,             -- 灵活：单/双手
    twoHanded  = false,             -- 双手
    loading    = false,             -- 装填

    -- ═══ 远程武器专用（可选）═══
    normalRange = 16,               -- number: 常规射程（格）
    maxRange    = 64,               -- number: 最大射程（格）

    -- ═══ 怪物武器专用（可选）═══
    attackBonus = 6,                -- number: 覆盖默认攻击加值
    special     = "death_glare",    -- string: 特殊机制标识
}
```

**已定义的武器列表**：

| ID | 名称 | 类型 | 伤害 | 属性 | 特性 |
|----|------|------|------|------|------|
| `dagger` | 匕首 | 近战 | 1d4 穿刺 | DEX | 灵巧,轻型,投掷 |
| `quarterstaff` | 长棍 | 近战 | 1d6 钝击 | STR | 灵活 |
| `mace` | 钉头锤 | 近战 | 1d6 钝击 | STR | - |
| `longsword` | 长剑 | 近战 | 1d8 挥砍 | STR | 灵活 |
| `rapier` | 细剑 | 近战 | 1d8 穿刺 | DEX | 灵巧 |
| `greatsword` | 巨剑 | 近战 | 2d6 挥砍 | STR | 双手 |
| `light_crossbow` | 轻弩 | 远程 | 1d8 穿刺 | DEX | 装填 |
| `scimitar` | 弯刀 | 近战 | 1d6 挥砍 | DEX | 灵巧,轻型 |
| `shortbow` | 短弓 | 远程 | 1d6 穿刺 | DEX | 80/320ft |
| `hag_claws` | 鬼婆利爪 | 近战 | 2d8 挥砍 | STR | 覆盖攻击加值 |

### 5.6 AI策略模板 (ai_strategies.lua)

**文件路径**: `scripts/battle/data/ai_strategies.lua`

```lua
ai_strategies["策略ID"] = {
    id   = "策略ID",                 -- string: 唯一标识
    name = "策略名",                 -- string: 显示名

    -- ═══ 优先级列表（按序评估，首个满足的生效）═══
    priorities = {
        {
            name = "行为名",         -- string: 调试用名称
            conditions = {           -- table[]: 条件数组（AND逻辑）
                { type = "has_action" },
                { type = "enemy_in_range", range = 1 },
            },
            action = {               -- table: 满足条件时执行的动作
                type = "attack",     -- "attack" | "cast_spell" | "end_turn"
                targetSelect = "nearest_enemy",
                -- 可选：spellId, castLevel, conditionType
            },
            bonusAction = {          -- table (可选): 附赠动作
                type = "disengage",  -- "disengage" | "hide"
            },
        },
    },

    -- ═══ 反应（离回合行动）═══
    reactions = {
        {
            name    = "反制术",
            trigger = "enemy_casts_spell", -- 触发条件
            conditions = {
                { type = "has_spell_slot", level = 3 },
                { type = "has_reaction" },
            },
            action = { type = "counter_spell", castLevel = 3 },
        },
    },

    -- ═══ 移动配置 ═══
    movement = {
        preferredRange = { min = 6, max = 10 }, -- 偏好距离范围（格）
        fallback = "move_away",      -- "move_toward_nearest" | "move_away"
                                     -- | "move_toward_lowest_hp"
    },

    -- ═══ 兜底动作（所有 priority 都不满足时）═══
    fallbackAction = { type = "end_turn" },
}
```

**可用条件类型（conditions.type）**：

| 条件类型 | 参数 | 说明 |
|---------|------|------|
| `has_action` | - | 有动作资源 |
| `has_reaction` | - | 有反应资源 |
| `has_spell_slot` | `level` | 有指定等级法术位 |
| `enemy_in_range` | `range` | 最近敌人在范围内 |
| `enemy_count_in_range` | `range`, `minCount` | 范围内敌人数量 >= N |
| `hp_below_percent` | `value` | 自身HP低于百分比 |
| `round_lte` | `value` | 当前回合 <= N |
| `self_missing_condition` | `conditionType` | 自身缺少特定状态 |
| `any_enemy_has_condition` | `conditionType` | 任意敌人有特定状态 |
| `any_enemy_missing_condition_in_range` | `conditionType`, `range` | 范围内敌人缺特定状态 |
| `has_feature` | `featureId` | 拥有特定特性 |
| `ally_adjacent` | - | 相邻有友军 |

**目标选择（targetSelect）**：

| 选择方式 | 说明 |
|---------|------|
| `nearest_enemy` | 最近的敌人 |
| `lowest_hp_enemy` | HP最低的敌人 |
| `nearest_enemy_missing_condition` | 缺少特定debuff的最近敌人 |
| `nearest_enemy_with_condition` | 拥有特定状态的最近敌人 |
| `enemy_with_buff` | 有增益效果的敌人 |
| `self` | 自身 |
| `nearest_ally` | 最近的友军 |

**已定义的 7 种 AI 策略**：

| ID | 名称 | 定位 | 移动偏好 |
|----|------|------|---------|
| `default` | 默认 | 近战兜底 | 接近最近敌人 |
| `night_hag` | 夜鬼婆 | 远程施法+逃跑 | 6-8格距离 |
| `green_hag` | 绿鬼婆 | 隐身暗杀 | 接近目标 |
| `sea_hag` | 海鬼婆 | 恐惧控制 | 1-6格距离 |
| `melee_fighter` | 近战战士 | 纯近战 | 贴身 |
| `ranged_caster` | 远程施法 | 法术优先 | 6-10格距离 |
| `goblin` | 地精近战 | 骚扰+脱离 | 贴身（攻击后脱离） |
| `goblin_archer` | 地精弓手 | 远程射击 | 6-10格（被近身撤退） |

---

## 附录

### A. 全局常量枚举 (BattleBase.lua)

```lua
-- 属性索引
AbilityIndex = { STR=1, DEX=2, CON=3, INT=4, WIS=5, CHA=6 }

-- Condition Interest 位掩码
ConditionInterest = { ATTACK=1, DAMAGE=2, SAVE=4, MOVE=8, TURN=16, HEAL=32 }

-- DeclareCommand 状态
DeclareState = { DECLARING="declaring", PENDING="pending",
                 APPROVED="approved", REJECTED="rejected" }

-- BattleWorld 状态
WorldState = { RUNNING="running", WAITING_PRESENTATION="waitingPresentation",
               ENDING="ending" }

-- 资源类型
ResourceType = { ACTION="action", BONUS_ACTION="bonusAction",
                 REACTION="reaction", MOVEMENT="movement",
                 SPELL_SLOT="spellSlot" }
```

### B. 伤害骰格式

```lua
-- 统一伤害骰结构（characters, spells, weapons 共用）
{
    count = 2,            -- number: 骰子数量
    sides = 6,            -- number: 骰子面数 (d4/d6/d8/d10/d12/d20)
    bonus = 3,            -- number: 固定加值
    type  = "fire",       -- string: 伤害类型
}
-- 结果 = count × d(sides) + bonus
-- 例: { count=2, sides=6, bonus=3, type="fire" } = 2d6+3 火焰伤害
```

**伤害类型列表**: `slashing`(挥砍), `piercing`(穿刺), `bludgeoning`(钝击), `fire`(火焰), `cold`(冰冻), `lightning`(闪电), `force`(力场), `radiant`(辐光), `necrotic`(黯蚀), `psychic`(心灵)

---

*文档由 AI 助手自动生成，基于项目源代码分析。*
