# Review：角色养成数据与框架设计

> **审阅范围**：策划案 `01_角色构建.md` 及四个职业子文档、`02_战斗系统.md`、程序规范 `charbuilder-system.md` / `entity-component.md` / `data-schema.md`，以及现有代码 `BuildCharacterComp.lua` / `Entity.lua` / 各 Component / `BccToBattleAdapter.lua` / `SaveManager.lua`。
>
> **审阅视角**：从程序实现角度，对"三层数据架构"提案进行分析，回答策划提出的两个设计问题，并给出实施建议。

---

## 1. 现状总结

### 1.1 当前数据流

```
BCC (角色构建器)
  │
  ├─ serialize() → clientCloud 持久化
  │
  └─ toBattleTemplate()
       │
       ├─ BccToBattleAdapter.toOldFormat() → BattleManager 旧流程
       │
       └─ Entity.fromTemplate()
            ├─ CharacterComp   (六大属性、AC、速度、武器)
            ├─ HealthComp      (hpMax / hpLeft / tempHp)
            ├─ BattleResComp   (动作/附赠动作/反应/移动距离)
            ├─ CasterResComp   (法术位)
            ├─ ConditionComp   (状态效果)
            └─ PositionComp    (棋盘坐标)
```

### 1.2 当前 BCC 的职责

BCC 现在是一个"构建选择 + 数值计算"混合体：

- **构建选择**：species, classLevels, background, pointBuyScores, feats, equipment, spellSelections, fightingStyle 等
- **Bonus 聚合**：flat list `bonuses[]`，每条带 `{id, source, category, key, value}`
- **数值计算**：`recalculate()` → `computed` 缓存（abilities, hp, ac, speed, profBonus, 各种 proficiencies, spellSlots 等）
- **战斗输出**：`toBattleTemplate()` → 展平为 Entity 可消费的模板

### 1.3 当前存在的问题

1. **BCC 职责过重**：同时承担 UI 交互数据源、数值计算、战斗模板输出三个职责
2. **Bonus 追踪不够精细**：`clearBonuses(source)` 是按字符串前缀清除，无法优雅处理"同一来源多次选择"的场景（如多次 ASI）
3. **toBattleTemplate() 硬编码武器数据**：伤害骰/攻击加值计算内嵌在模板生成中，缺少武器数据表驱动
4. **战斗适配器存在冗余**：`BccToBattleAdapter` 需要将新格式转为旧格式，说明新旧两套数据结构并存，增加维护成本
5. **缺少"角色快照"概念**：BCC → 战斗是一步到位的，没有中间层表示"当前角色的完整、确定性数值状态"

---

## 2. 三层架构提案分析

### 2.1 提案概述

| 层 | 名称 | 职责 | 生命周期 |
|---|------|------|---------|
| L1 | CharacterBuildComponent | 所有构建选择 + 来源追踪 | 持久化（存档） |
| L2 | 角色数值快照 | 干净的计算后数值 | 会话级，触发式重算 |
| L3 | CharacterBattleComponent | 战斗时临时数值 | 单场战斗 |

### 2.2 对 L1 的评价：合理，建议渐进重构

**提案中的 L1 核心思路**：将 Bonus 系统升级为 `BuildBonusPackage` + `BuildBonusOption` 结构，每个选择都是一个 Package，Package 内含多个 Option（属性加值、熟练项、特性等）。

**与现状对比**：

| 维度 | 现有 BCC | 提案 L1 |
|------|---------|--------|
| Bonus 粒度 | 单条 `{source, category, key, value}` | Package → Option 两级 |
| 来源追踪 | source 字符串 | Package 绑定 sourceType + sourceId |
| 清除方式 | `clearBonuses(source)` 字符串匹配 | 按 Package 整体移除 |
| 冲突检测 | 无 | Package 级别可做互斥检查 |

**判断**：L1 的 Package/Option 结构是**正确方向**，但当前 BCC 的 flat list 在 Tier 1（1-5 级）范围内已经够用。建议：

- **短期**：保持现有 BCC 结构，仅补充以下改进：
  - 给 `bonuses[]` 每条增加 `packageId` 字段（同一选择产生的多条 bonus 共享 packageId）
  - 增加 `clearBonusesByPackage(packageId)` 方法
  - 这样无需大改结构就能获得 Package 级清除能力

- **中期（扩展到 Tier 2+ 时）**：重构为正式的 Package/Option 两级结构

**理由**：当前 4 个职业 × 5 级的范围内，bonus 来源有限且明确（species、lineage、background、class、class_skill、expertise、fighting_style、feat_asi），不存在复杂冲突场景。过早引入两级结构会增加序列化复杂度和迁移成本。

### 2.3 对 L2 的评价：必要且值得实施

**提案中的 L2 核心思路**：从 BCC 中抽离出一个"角色数值快照"层，包含所有计算后的确定性数值，提供两个重算触发点：`ResetOnCharacterBuild()` 和 `ResetOnEquipmentChanged()`。

**与现状对比**：

目前 `BCC.computed` 实际上就是 L2 的雏形，但它有几个问题：

1. 每次调用 `recalculate()` 全量重算，无法区分"哪些值因什么变化了"
2. `computed` 生命周期绑定在 BCC 上，无法独立传递
3. 格式不稳定——`toBattleTemplate()` 需要再做一次格式转换

**建议实施方案**：

```
BCC.recalculate()
  └─ 输出: CharacterSnapshot（独立数据结构）
       │
       ├─ 直接用于 UI 显示（角色信息面板、队伍界面）
       ├─ 直接用于 Entity.fromTemplate()（替代 toBattleTemplate + Adapter）
       └─ 可序列化用于战斗回放/日志
```

**CharacterSnapshot 结构建议**：

```lua
CharacterSnapshot = {
    -- 身份
    name = "Aldric",
    characterLevel = 5,
    classLevels = { {classId="fighter", level=5, subclassId="champion"} },
    speciesId = "human",
    backgroundId = "soldier",

    -- 六大属性（最终值，已含所有加值）
    abilities = {16, 10, 14, 8, 12, 8},
    abilityMods = {3, 0, 2, -1, 1, -1},

    -- 战斗数值
    hpMax = 49,
    ac = 18,
    speed = 6,
    size = "medium",
    profBonus = 3,
    initiative = 0,

    -- 熟练项
    saveProficiencies = {[1]=true, [3]=true},  -- STR, CON
    skillProficiencies = {athletics=true, intimidation=true},
    skillExpertise = {},
    armorProficiencies = {light=true, medium=true, heavy=true, shields=true},
    weaponProficiencies = {simple=true, martial=true},

    -- 施法
    spellSlots = {4, 3, 2},
    spellcasting = { -- 每个施法职业
        fighter = {ability="INT", saveDC=11, attackMod=3},
    },

    -- 武器（结构化，取代硬编码）
    equippedWeapons = {
        {id="longsword", attackBonus=8, damageDice={count=1, sides=8, bonus=3, type="slashing"}},
    },

    -- 特性列表
    features = {...},

    -- 法术列表
    cantrips = {"fire_bolt"},
    preparedSpells = {"shield", "magic_missile"},
    lineageSpells = {},

    -- 标签
    tags = {"humanoid", "human"},
    darkvision = 0,
}
```

**好处**：
1. `Entity.fromTemplate(snapshot)` 可以直接消费，不再需要 `BccToBattleAdapter`
2. 格式稳定，作为 BCC 和战斗系统之间的**契约**
3. UI 可以直接读 snapshot，不需要理解 BCC 内部的 bonus 聚合逻辑

#### 2.3.1 关于两个重算触发点

提案提出了两个重算时机：
- `ResetOnCharacterBuild()` — 构建选择变化时
- `ResetOnEquipmentChanged()` — 装备变化时

**分析**：在当前架构中，这两个触发点的区分**有意义但优先级不高**。原因：

| 变化类型 | 影响的字段 | 计算复杂度 |
|---------|---------|---------|
| 构建选择变化 | 几乎所有字段 | 全量重算 |
| 装备变化 | AC、攻击加值、伤害骰、（部分）速度 | 局部重算 |

对于 Tier 1 规模（4 职业 × 5 级 × 有限装备），全量 `recalculate()` 的性能开销可忽略不计（纯 Lua table 操作，毫秒级）。因此建议：

- **当前阶段**：保持单一 `recalculate()` 入口，内部不区分触发源
- **未来优化（Tier 2+）**：如果装备系统扩展到魔法物品、镶嵌、附魔等，再拆分为按需重算

#### 2.3.2 回答策划问题 #1：还有哪些情况会导致重算？

除了 CharacterBuild 和 EquipmentChanged 之外：

| 触发场景 | 影响 | 当前是否需要 | 未来可能性 |
|---------|------|-----------|---------|
| **升级** | 全量变化（HP、profBonus、特性、法术位） | 是（等同 CharacterBuild） | 必然 |
| **专长选择/ASI** | 属性值、派生值 | 是（等同 CharacterBuild） | 必然 |
| **长休** | 恢复 HP、法术位、特性使用次数 | 否（运行时数据，不影响快照） | 需要 |
| **短休** | 恢复部分资源 | 否（运行时数据） | 需要 |
| **状态效果（永久性的）** | 例如诅咒导致属性降低 | 否（Tier 1 没有） | 低，Tier 2+ |
| **魔法物品穿戴** | AC、属性、攻击力等 | 否（Tier 1 没有魔法物品） | Tier 2+ |
| **种族特性触发** | 如矮人 Stonecunning 的条件判断 | 否（被动特性，不改数值） | 低 |

**结论**：在 Tier 1 范围内，所有需要重算的场景都可以归入"CharacterBuild 变化"这一个类别。升级、ASI、专长选择本质上都是构建选择的变化。装备变化作为独立触发点可以预留接口，但不需要单独实现。

### 2.4 对 L3 的评价：不建议作为独立层

#### 2.4.1 回答策划问题 #2：L3 应该独立存在还是合并到 L2？

**结论：L3 不应该作为独立的数据层存在。战斗时的临时数值应由现有 Entity Component 体系管理。**

**分析**：

L3 提案中列出的"战斗时临时数值"包括：
- HpCurrent / TempHp / HpMaxCurrent
- AcCurrent / SpeedCurrent
- MovementRemaining / ActionUsed / BonusActionUsed / ReactionUsed
- ConcentratingSpell / ActiveConditions
- DeathSaveSuccesses / Failures

**这些数据已经被现有 Component 体系覆盖**：

| L3 提案字段 | 现有 Component | 字段 |
|-----------|---------------|------|
| HpCurrent, TempHp | HealthComp | hpLeft, tempHp |
| HpMaxCurrent (被临时效果修改后的上限) | HealthComp | hpMax (需要扩展) |
| AcCurrent | CharacterComp | ac (需要扩展) |
| SpeedCurrent | CharacterComp / BattleResComp | speed |
| MovementRemaining | BattleResComp | moveDistanceLeft |
| ActionUsed 等 | BattleResComp | actionLeft, bonusActionLeft, reactionLeft |
| ConcentratingSpell | ConditionComp | activeConditions 中的 concentration 类型 |
| ActiveConditions | ConditionComp | activeConditions |
| DeathSaves | HealthComp | 需要扩展 |

如果再新增一个 L3 层，会导致：

1. **数据冗余**：L3 和 Component 存储相同数据的两份副本，需要同步
2. **职责混乱**：RuleStep 修改数据时，到底改 L3 还是改 Component？
3. **违反 EC 原则**：entity-component 规范明确说"Component 是数据分区"，L3 等于在 EC 体系外又建了一套数据分区

**正确做法**：

战斗中需要区分"基础值"和"当前值"的场景（如 AC 被 Shield 法术临时 +5），应通过 **Condition 系统** 实现：

```lua
-- Shield 法术生效时，添加一个 Condition
ConditionComp:add({
    conditionType = "shield",
    interest = Interest.AC_QUERY,  -- 查询 AC 时触发
    modifyAC = function(baseAC)
        return baseAC + 5
    end,
    duration = {type = "until_next_turn_start"},
})

-- 查询当前 AC 时
function getEffectiveAC(entity)
    local baseAC = entity:character().ac
    local acConditions = entity:conditions():getByInterest(Interest.AC_QUERY)
    for _, cond in ipairs(acConditions) do
        if cond.modifyAC then
            baseAC = cond.modifyAC(baseAC)
        end
    end
    return baseAC
end
```

这种模式的优点：
- 数据源唯一（CharacterComp 存基础值，ConditionComp 存修改器）
- RuleStep 只需要操作 Component，不需要关心 L3
- Condition 自带过期清理，不会残留脏数据

#### 2.4.2 需要扩展的 Component

现有 Component 确实缺少一些字段，但这是**扩展 Component** 的事，不需要新建一层：

| 缺失字段 | 归属 Component | 扩展方式 |
|---------|---------------|---------|
| deathSaveSuccesses / Failures | HealthComp | 增加字段 |
| hpMaxBase (区分临时修改) | HealthComp | 增加 hpMaxBase，hpMax 变为"当前有效值" |
| concentrationSpellId | ConditionComp | 已支持（ConcentrationCondition） |
| classFeature 资源（Second Wind 次数等） | 新组件 ClassResComp | 新增组件 |

**ClassResComp**（新增建议）：

```lua
ClassResComp = {
    _type = "ClassResComp",
    -- 通用资源池：特性ID → {usesLeft, usesMax, rechargeOn}
    resources = {
        second_wind     = {usesLeft = 2, usesMax = 2, rechargeOn = "short_rest"},
        action_surge    = {usesLeft = 1, usesMax = 1, rechargeOn = "short_rest"},
        channel_divinity = {usesLeft = 1, usesMax = 1, rechargeOn = "short_rest"},
        -- ...
    },
    -- 战技骰 / 灵能骰 / 优势骰等特殊资源
    superiorityDice = {left = 4, max = 4, sides = 8},
    -- 法师奥术回想
    arcaneRecoveryUsed = false,
}
```

这比 L3 整层更精确、更符合 EC 架构。

---

## 3. 实施建议

### 3.1 推荐架构（两层 + EC 扩展）

```
┌─────────────────────────────────────────────────────────┐
│                L1: BCC (角色构建器)                       │
│   选择数据 + Bonus 聚合 + recalculate()                   │
│   持久化: serialize() → clientCloud                       │
└───────────────────┬─────────────────────────────────────┘
                    │ recalculate()
                    ▼
┌─────────────────────────────────────────────────────────┐
│           L2: CharacterSnapshot (角色快照)                │
│   纯数据结构，格式稳定，是 L1 和战斗系统的契约             │
│   ● UI 直接读取展示                                       │
│   ● Entity.fromSnapshot() 直接消费                        │
│   ● 替代 toBattleTemplate() + BccToBattleAdapter           │
└───────────────────┬─────────────────────────────────────┘
                    │ Entity.fromSnapshot()
                    ▼
┌─────────────────────────────────────────────────────────┐
│           EC 体系 (Entity + Components)                   │
│                                                           │
│   CharacterComp  — 基础属性（来自快照，战斗中不变）        │
│   HealthComp     — HP 管理（战斗中变化）                   │
│   BattleResComp  — 行动经济（每回合重置）                  │
│   CasterResComp  — 法术位（战斗中消耗）                    │
│   ClassResComp   — 职业资源（新增，战斗中消耗）            │
│   ConditionComp  — 状态效果（临时修改器）                  │
│   PositionComp   — 位置（棋盘坐标）                       │
│                                                           │
│   ✦ 临时数值修改通过 Condition 系统实现                     │
│   ✦ RuleStep 只操作 Component                              │
└─────────────────────────────────────────────────────────┘
```

### 3.2 不建议做的事

1. ❌ 在 EC 体系外新建 L3 层
2. ❌ 现阶段将 Bonus 重构为 Package/Option 两级
3. ❌ 将 recalculate() 拆分为多个按触发源区分的方法
4. ❌ 删除 BccToBattleAdapter（在 Snapshot 完全替代前仍需兼容）

### 3.3 建议的实施顺序

**Phase 1：定义 CharacterSnapshot 格式（无代码变更）**
- 编写 Snapshot 的字段规范文档
- 确认 Snapshot 完全覆盖当前 `toBattleTemplate()` 的输出字段
- 确认 Snapshot 完全覆盖 UI 展示所需字段

**Phase 2：BCC 输出 Snapshot（渐进替换）**
- `recalculate()` 返回 Snapshot 结构
- `toBattleTemplate()` 改为 Snapshot 的薄包装（逐步废弃）
- UI 代码切换到读取 Snapshot

**Phase 3：Entity.fromSnapshot() 直接消费**
- 新增 `Entity.fromSnapshot(snapshot)` 方法
- 战斗入口同时支持旧格式和 Snapshot
- 验证通过后废弃 `BccToBattleAdapter`

**Phase 4：扩展 EC 体系**
- 新增 `ClassResComp` 组件
- 扩展 `HealthComp`（deathSaves、hpMaxBase）
- 完善 Condition 修改器模式（AC、Speed 等临时修改）

### 3.4 对现有 BCC 的短期改进建议

不需要重构，但建议以下小改进：

1. **武器攻击计算数据驱动**：`toBattleTemplate()` 中的武器伤害硬编码表应移到 `weapons.lua` 数据文件中（已有此文件）
2. **Bonus 增加 packageId**：为同一选择产生的多条 bonus 标记同一 packageId，方便整体清除
3. **recalculate() 输出独立结构**：`self.computed` 改为返回一个独立的 table（不挂在 self 上），为 Snapshot 做准备

---

## 4. 总结

| 维度 | 判断 | 理由 |
|------|------|------|
| L1（构建选择层） | ✅ 方向正确，当前不急 | BCC 现有结构在 Tier 1 够用，Package/Option 留到 Tier 2+ |
| L2（数值快照层） | ✅ 应该实施 | 解决 BCC 职责过重、格式不稳定、Adapter 冗余三个问题 |
| L3（战斗临时层） | ❌ 不建议独立层 | 应由 EC 体系的 Component + Condition 承担，避免数据冗余 |
| ResetOnBuild | ✅ 保留概念 | 对应 recalculate()，已存在 |
| ResetOnEquipment | ⏸ 预留接口 | 当前全量重算性能足够，Tier 2+ 再拆分 |
| ClassResComp | ✅ 需要新增 | 职业特性资源（Second Wind 次数等）缺少明确归属 |

**一句话总结**：采用"L1 + L2 + EC 扩展"的两层半架构，不额外引入 L3。L2（CharacterSnapshot）是当前最有价值的改进，它让 BCC 和战斗系统之间有了清晰的契约，同时消除了 Adapter 层的冗余。
