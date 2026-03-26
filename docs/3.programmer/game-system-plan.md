# DnD 5e 游戏本体实现方案

## 概述

在现有战斗系统基础上，构建完整游戏流程：主界面Hub -> 角色构建 -> 角色库 -> 选择关卡 -> 组建队伍 -> 战斗 -> 返回Hub。

注意: 玩家手册 INDEX.md 文件不存在于工作区，需自行创建 DnD 5e 角色构建数据文件。

---

## 一、架构设计

### 1.1 屏幕导航 (ScreenManager)

单入口 main.lua，所有画面通过 ScreenManager 切换：

- Hub --> 角色库 --> 角色构建器(编辑)
- Hub --> 角色构建器(新建)
- Hub --> 选择关卡 --> 组建队伍 --> 战斗 --> Hub
- Hub --> 关卡编辑器(禁用)

ScreenManager 约定：每个 Screen 模块导出 Init(params) / Shutdown()，内部各自调用 UI.SetRoot()。切换时先 Shutdown 旧屏幕再 Init 新屏幕。

### 1.2 BuildCharacterComp vs BattleCharacterComp

- **BuildCharacterComp**: 角色养成线全量数据(含所有bonus来源)，在 charbuilder/BuildCharacterComp.lua
- **CharacterComp(不改名)**: 战斗用精简数据，现有 battle/components/CharacterComp.lua

不对现有 CharacterComp 改名(避免大范围重构)。BuildCharacterComp 提供 toBattleTemplate() 方法，输出与 battle/data/characters.lua 格式兼容的 table，直接用于 Entity.fromTemplate()。

### 1.3 Bonus Registry (来源追踪)

所有属性加成以扁平列表存储，每条记录：
- id: 唯一ID (如 "race_str_1")
- source: 来源类型 (race|subrace|class|subclass|background|level_N|asi_N|feat_N)
- sourceLevel: 获得时的等级 (nil=非等级获得)
- category: 类别 (ability|proficiency|feature|hp|speed|language|equipment)
- key: 类别内的键 (ability索引/技能名/特性ID等)
- value: 加值

**重置到1级**: 过滤掉 sourceLevel > 1 的所有 bonus，重新计算。
**撤销/重做**: OperationStack 记录每步操作的 before/after 快照(会话内，不序列化)。

### 1.4 存档系统

目录结构:
- {AppPreferencesDir}/saves/characters/char_{id}.json
- {AppPreferencesDir}/saves/meta.json (索引文件)

技术:
- 序列化: cjson.encode/decode (全局变量)
- 文件IO: File(path, FILE_WRITE/FILE_READ) + fileSystem
- 版本号: _version 字段，不匹配时 pcall 降级处理

---

## 二、文件组织

```
scripts/
  main.lua                    # 重构: 精简为 UI.Init + ScreenManager.switchTo(Hub)
  screens/                    # 新增: 各画面模块
    ScreenManager.lua
    HubScreen.lua
    CharBuilderScreen.lua
    CharLibraryScreen.lua
    BattleSelectScreen.lua
    PartySelectScreen.lua
    BattleScreen.lua          # 包装现有 main.lua 的3D场景+战斗逻辑
    LevelEditorScreen.lua     # 占位
  charbuilder/                # 新增: 角色构建系统
    BuildCharacterComp.lua    # 核心数据 + recalculate + toBattleTemplate
    SaveManager.lua           # 存档读写
    OperationStack.lua        # 撤销/重做
    LevelUpManager.lua        # 升级逻辑
    data/                     # DnD 5e PHB 数据 (纯Lua table)
      races.lua               # 3种族(Human/Elf/Half-Elf)
      classes.lua             # 4职业(Fighter/Wizard/Warlock/Cleric) + 等级表
      backgrounds.lua         # 5背景
      ability_methods.lua     # 标准数组/点数购买
      feats.lua               # 常用专长
    steps/                    # 向导步骤UI面板
      RaceStep.lua
      ClassStep.lua
      AbilityStep.lua
      BackgroundStep.lua
      ReviewStep.lua
  battle/data/
    encounters.lua            # 增强: 添加难度/推荐等级字段
```

---

## 三、关键数据结构

### 3.1 BuildCharacterComp

```lua
{
    _version = 1,
    id = "char_1709510400",
    name = "Aldric",
    race = "human", subrace = nil,
    class = "fighter", subclass = "champion",
    background = "soldier",
    level = 1,
    abilityMethod = "standard_array",
    baseAbilities = {15, 14, 13, 12, 10, 8},  -- {STR..CHA}
    bonuses = {
        { id="race_str_1", source="race", category="ability", key=1, value=1 },
        { id="bg_prof_1", source="background", category="proficiency", key="athletics", value="skill" },
        -- ...
    },
    hpChoices = { [1] = {method="max", value=10} },
    startingEquipment = {},
    -- computed 不序列化，加载时由 recalculate() 重建
}
```

### 3.2 encounters.lua 增强

现有字段全部保留，新增：
- difficulty: easy|medium|hard|deadly
- recommendedLevel: {min, max}
- recommendedPartySize: {min, max}
- map.startZones: 玩家可放置区域
- victory/defeat: 显式条件
- _version, _isCustom

---

## 四、分阶段实施

### Phase 1: 最小游戏循环 (Hub -> 战斗 -> Hub)

**目标**: 画面导航可用。Hub 3个按钮，"开始战斗"走通完整流程。

| # | 任务 | 文件 |
|---|------|------|
| 1 | ScreenManager 画面生命周期 | screens/ScreenManager.lua |
| 2 | 重构 main.lua 为精简入口 | main.lua |
| 3 | HubScreen 主界面 (3按钮) | screens/HubScreen.lua |
| 4 | BattleSelectScreen 关卡选择 | screens/BattleSelectScreen.lua |
| 5 | PartySelectScreen (P1用硬编码) | screens/PartySelectScreen.lua |
| 6 | BattleScreen 包装现有战斗 | screens/BattleScreen.lua |
| 7 | LevelEditorScreen 占位 | screens/LevelEditorScreen.lua |
| 8 | 战斗结束"返回Hub"按钮 | BattleUI.lua 小改 |

**验证**: Hub -> 开始战斗 -> 选"地精伏击" -> 战斗 -> 胜利/失败 -> 返回Hub
**重点**: BattleScreen 需将 main.lua ~600行3D/相机/角色代码提取为 Init/Shutdown 生命周期。

### Phase 2: 存档系统 + 角色库

**目标**: 角色可持久化存储，角色库可浏览。

| # | 任务 | 文件 |
|---|------|------|
| 1 | SaveManager 文件读写 | charbuilder/SaveManager.lua |
| 2 | BuildCharacterComp 数据结构 | charbuilder/BuildCharacterComp.lua |
| 3 | CharLibraryScreen 角色列表 | screens/CharLibraryScreen.lua |
| 4 | 首次启动预置2-3个角色 | SaveManager 内 |

**验证**: Hub -> 角色库 -> 看到预置角色列表 {名字, 等级, 职业}

### Phase 3: 角色构建向导 (核心)

**目标**: 分步创建1级角色: 种族 -> 职业 -> 属性 -> 背景 -> 总结保存

| # | 任务 | 文件 |
|---|------|------|
| 1 | 种族数据 (3种族) | charbuilder/data/races.lua |
| 2 | 职业数据 (4职业+等级表) | charbuilder/data/classes.lua |
| 3 | 背景数据 (5背景) | charbuilder/data/backgrounds.lua |
| 4 | 属性分配规则 | charbuilder/data/ability_methods.lua |
| 5 | CharBuilderScreen 向导框架 | screens/CharBuilderScreen.lua |
| 6-10 | 各向导步骤UI | charbuilder/steps/*.lua |
| 11 | OperationStack 撤销/重做 | charbuilder/OperationStack.lua |
| 12 | 删除角色(二次确认) | CharBuilderScreen 内 |

**验证**: 新建角色 -> 5步向导 -> 保存 -> 角色库出现 -> 撤销/重做 -> 删除
**UI布局**: 横向三栏 - 左(步骤+选项)、中(预览占位)、右(说明)

### Phase 4: 队伍选择对接存档角色

**目标**: "开始战斗"使用存档角色。

| # | 任务 | 文件 |
|---|------|------|
| 1 | 增强 PartySelectScreen | screens/PartySelectScreen.lua |
| 2 | toBattleTemplate() 完善 | charbuilder/BuildCharacterComp.lua |
| 3 | BattleScreen 接受自定义队伍 | screens/BattleScreen.lua |

**验证**: 创建2+角色 -> 选关卡 -> 组队 -> 战斗使用选中角色

### Phase 5: 升级 + 等级重置

**目标**: 角色可升到20级，可重置回1级。

| # | 任务 | 文件 |
|---|------|------|
| 1 | LevelUpManager 升级逻辑 | charbuilder/LevelUpManager.lua |
| 2 | 升级UI面板 | charbuilder/steps/LevelUpStep.lua |
| 3 | 等级重置 | BuildCharacterComp 内 |

**验证**: L1战士 -> 升L3(选冠军) -> 升L4(ASI) -> 重置回L1 -> 完全恢复

### Phase 6: 打磨 (后续)

- 3D角色模型预览
- 更多种族/职业/背景数据
- BG3暗色主题视觉打磨
- 关卡编辑器正式实现

---

## 五、关键文件清单

| 文件 | 操作 |
|------|------|
| scripts/main.lua | 重构: 600+行 -> ~30行 |
| scripts/screens/ScreenManager.lua | 新建 |
| scripts/screens/HubScreen.lua | 新建 |
| scripts/screens/BattleScreen.lua | 新建: 包装现有战斗 |
| scripts/screens/BattleSelectScreen.lua | 新建 |
| scripts/screens/PartySelectScreen.lua | 新建 |
| scripts/screens/CharLibraryScreen.lua | 新建 |
| scripts/screens/CharBuilderScreen.lua | 新建 |
| scripts/screens/LevelEditorScreen.lua | 新建: 占位 |
| scripts/charbuilder/BuildCharacterComp.lua | 新建: 核心 |
| scripts/charbuilder/SaveManager.lua | 新建 |
| scripts/charbuilder/OperationStack.lua | 新建 |
| scripts/charbuilder/LevelUpManager.lua | 新建 |
| scripts/charbuilder/data/*.lua (5个) | 新建: PHB数据 |
| scripts/charbuilder/steps/*.lua (5-6个) | 新建: 向导UI |
| scripts/battle/data/encounters.lua | 增强 |
| scripts/BattleUI.lua | 小改: 返回Hub |

---

## 六、验证

每Phase完成后 build + 预览：
- P1: Hub -> 战斗 -> Hub 全流程
- P2: Hub -> 角色库 -> 预置角色
- P3: 新建角色完整向导
- P4: 存档角色组队战斗
- P5: 升级/重置

---

## 七、风险

| 风险 | 应对 |
|------|------|
| 玩家手册数据缺失 | 自建最小数据集(3种族+4职业) |
| main.lua提取工作量大 | P1重点，处理好全局变量生命周期 |
| 存档格式不兼容 | _version + pcall降级 |
| 向导UI复杂 | 先功能后美化(P6) |
