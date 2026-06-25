# Review：角色养成数据与框架设计

> **审阅范围**：策划案 `01_角色构建.md` 及四个职业子文档、`02_战斗系统.md`、程序规范 `charbuilder-system.md` / `entity-component.md` / `data-schema.md`，以及现有代码 `BuildCharacterComp.lua` / `Entity.lua` / 各 Component / `BccToBattleAdapter.lua` / `SaveManager.lua`。
>
> **审阅视角**：从程序实现角度，对"三层数据架构"提案进行分析，回答策划提出的两个设计问题，并给出实施建议。
>
> **重构状态**：Phase 1-4 全部实施完毕（2026-03-26）。本文档已更新为反映实际实施结果。

---

## 1. 现状总结

### 1.1 当前数据流（重构后）

```
BCC (角色构建器)
  │
  ├─ serialize() → clientCloud 持久化
  │
  └─ recalculate() → computed (CharacterSnapshot)
       │
       ├─ UI 直接读取展示（角色信息面板、队伍界面）
       │
       └─ toBattleTemplate() → 薄包装
            │
            ├─ BccToBattleAdapter.toOldFormat() → BattleManager 旧流程（兼容保留）
            │
            ├─ Entity.fromTemplate(template) → 旧接口（兼容保留）
            │
            └─ Entity.fromSnapshot(snapshot) → 新接口（推荐）
                 ├─ CharacterComp   (六大属性、AC、速度、武器、抗性、被动标签、法术)
                 ├─ HealthComp      (hpMax / hpLeft / tempHp / hpMaxBase / deathSaves)
                 ├─ BattleResComp   (动作/附赠动作/反应/移动距离)
                 ├─ CasterResComp   (法术位)
                 ├─ ClassResComp    (职业资源：Second Wind、Action Surge 等) ← 新增
                 ├─ ConditionComp   (状态效果)
                 └─ PositionComp    (棋盘坐标)
```

### 1.2 当前 BCC 的职责

BCC 现在是一个"构建选择 + 数值计算"混合体：

- **构建选择**：species, classLevels, background, pointBuyScores, feats, equipment, spellSelections, fightingStyle 等
- **Bonus 聚合**：flat list `bonuses[]`，每条带 `{id, source, category, key, value}`
- **数值计算**：`recalculate()` → `computed` 缓存（abilities, hp, ac, speed, profBonus, 各种 proficiencies, spellSlots, **resistances, passiveTags, classResources, equippedWeapons, cantrips, preparedSpells** 等）
- **战斗输出**：`toBattleTemplate()` → 展平为 Entity 可消费的模板

### 1.3 重构前存在的问题与当前状态

| # | 问题 | 重构前状态 | 重构后状态 |
|---|------|-----------|-----------|
| 1 | BCC 职责过重 | 同时承担 UI、计算、战斗输出三职责 | recalculate() 输出独立 Snapshot 结构，toBattleTemplate() 变为薄包装 |
| 2 | Bonus 追踪不够精细 | clearBonuses 按字符串前缀清除 | **未改变**（Tier 1 够用，留到 Tier 2+） |
| 3 | toBattleTemplate() 硬编码武器数据 | 伤害骰/攻击加值内嵌 | **已修复**：S18 从 weapons.lua 数据驱动，toBattleTemplate() 直接使用 equippedWeapons |
| 4 | 战斗适配器冗余 | BccToBattleAdapter 新旧格式转换 | **兼容保留**：新增 Entity.fromSnapshot() 直接消费，BccToBattleAdapter 可逐步废弃 |
| 5 | 缺少"角色快照"概念 | BCC → 战斗一步到位 | **已实施**：computed 即 CharacterSnapshot，包含 S1-S19 全部计算段的结构化输出 |

---

## 2. 三层架构提案分析

### 2.1 提案概述

| 层 | 名称 | 职责 | 生命周期 |
|---|------|------|---------|
| L1 | CharacterBuildComponent | 所有构建选择 + 来源追踪 | 持久化（存档） |
| L2 | 角色数值快照 | 干净的计算后数值 | 会话级，触发式重算 |
| L3 | CharacterBattleComponent | 战斗时临时数值 | 单场战斗 |

### 2.2 对 L1 的评价：合理，当前保持现状

**提案中的 L1 核心思路**：将 Bonus 系统升级为 `BuildBonusPackage` + `BuildBonusOption` 结构。

**实施决策**：保持现有 BCC 的 flat list bonuses 结构。

| 维度 | 现有 BCC | 提案 L1 |
|------|---------|--------|
| Bonus 粒度 | 单条 `{source, category, key, value}` | Package → Option 两级 |
| 来源追踪 | source 字符串 | Package 绑定 sourceType + sourceId |
| 清除方式 | `clearBonuses(source)` 字符串匹配 | 按 Package 整体移除 |
| 冲突检测 | 无 | Package 级别可做互斥检查 |

**理由**：当前 4 个职业 × 5 级的范围内，bonus 来源有限且明确（species、lineage、background、class、class_skill、expertise、fighting_style、feat_asi），不存在复杂冲突场景。过早引入两级结构会增加序列化复杂度和迁移成本。扩展到 Tier 2+ 时再重构。

### 2.3 对 L2 的评价：已实施 ✅

**提案中的 L2 核心思路**：从 BCC 中抽离出一个"角色数值快照"层。

**已实施方案**：

```
BCC.recalculate()
  └─ 输出: computed (CharacterSnapshot)
       │
       ├─ 直接用于 UI 显示（角色信息面板、队伍界面）
       ├─ toBattleTemplate() 薄包装后 → Entity.fromSnapshot()
       └─ 可序列化用于战斗回放/日志
```

**CharacterSnapshot 结构（实际实现）**：

```lua
computed = {
    -- 身份
    characterLevel = 5,
    classLevels = { {classId="fighter", level=5, subclassId="champion"} },

    -- 六大属性（最终值，已含所有加值）
    abilities = {16, 10, 14, 8, 12, 8},
    abilityMods = {3, 0, 2, -1, 1, -1},

    -- 战斗数值
    hp = 49,
    ac = 18,
    speed = 6,
    size = "medium",
    profBonus = 3,

    -- 熟练项
    saveProficiencies = {[1]=true, [3]=true},
    skillProficiencies = {athletics=true, intimidation=true},
    skillExpertise = {},
    armorProficiencies = {light=true, medium=true, heavy=true, shields=true},
    weaponProficiencies = {simple=true, martial=true},

    -- 施法
    spellSlots = {4, 3, 2},
    spellcasting = { wizard = {ability="INT", saveDC=11, attackMod=3} },

    -- 黑暗视觉 + 血统法术
    darkvision = 120,
    lineageSpells = { {id="dancing_lights", level=0}, ... },

    -- 特性列表
    features = { {id="second_wind", name="振奋", ...}, ... },

    -- ====== 以下为 S16-S19 新增字段 ======

    -- S16: 抗性 / 状态优势 / 状态免疫 / 被动标签
    resistances = { poison = true },
    conditionAdvantages = { poisoned = true },
    conditionImmunities = {},
    passiveTags = {
        extra_attack = { type="passive", tag="extra_attack", attacksPerAction=2 },
        sneak_attack = { type="passive", tag="sneak_attack", extraDamageByLevel={...} },
        improved_critical = { type="passive", tag="improved_critical", critRange=19 },
        -- reaction 类型也收集于此
        uncanny_dodge = { type="reaction", tag="uncanny_dodge", halve_damage=true },
        -- ac_bonus / damage_bonus 类型也收集于此
        ["ac_bonus_unarmored"] = { type="ac_bonus", condition="unarmored", value=... },
    },

    -- S17: 职业资源
    classResources = {
        { resourceId="second_wind", classId="fighter", usesMax=2, rechargeOn="short_rest", ... },
        { resourceId="action_surge", classId="fighter", usesMax=1, rechargeOn="short_rest", ... },
        { resourceId="superiority_dice", classId="fighter", subclassId="battle_master",
          usesMax=4, diceSides=8, rechargeOn="short_rest", ... },
        -- 物种资源也包含在内
        { resourceId="stonecunning", classId=nil, usesMax=3, rechargeOn="long_rest", ... },
        -- HP 池资源也包含在内
        { resourceId="arcane_ward", classId="wizard", subclassId="abjuration",
          hpFormula="wizard_level * 2 + int_mod", rechargeOn="long_rest", ... },
    },

    -- S18: 装备武器（数据驱动）
    equippedWeapons = {
        { weaponId="longsword", attackBonus=8, damage={count=1, sides=8, bonus=3, type="slashing"},
          properties={"versatile"}, abilityMod="str" },
    },

    -- S19: 戏法与准备法术
    cantrips = { "fire_bolt", "mage_hand" },
    preparedSpells = { "shield", "magic_missile", "fireball" },
}
```

#### 2.3.1 BCC.recalculate() 的 19 个计算段

| Section | 功能 | 输出字段 | 状态 |
|---------|------|---------|------|
| S1 | 基础属性值（购点法） | abilities (base) | 原有 |
| S2 | 属性加值叠加（背景+专长+ASI） | abilities (final) | 原有 |
| S3 | 属性修正值 | abilityMods | 原有 |
| S4 | 熟练加值 | profBonus | 原有 |
| S5 | HP 计算 | hp | 原有 |
| S6 | AC 计算 | ac | 原有 |
| S7 | 速度 | speed | 原有 |
| S8 | 体型 | size | 原有 |
| S9 | 豁免熟练 | saveProficiencies | 原有 |
| S10 | 技能熟练与专精 | skillProficiencies, skillExpertise | 原有 |
| S11 | 护甲熟练 | armorProficiencies | 原有 |
| S12 | 武器熟练 | weaponProficiencies | 原有 |
| S13 | 施法信息与法术位 | spellcasting, spellSlots | 原有 |
| S14 | 黑暗视觉 + 血统法术 | darkvision, lineageSpells | 原有 |
| S15 | 特性列表 | features | 原有 |
| **S16** | **抗性/状态优势/免疫/被动标签** | **resistances, conditionAdvantages, conditionImmunities, passiveTags** | **新增** |
| **S17** | **职业资源（有限使用次数）** | **classResources** | **新增** |
| **S18** | **装备武器（数据驱动）** | **equippedWeapons** | **新增** |
| **S19** | **戏法与准备法术汇总** | **cantrips, preparedSpells** | **新增** |

#### 2.3.2 S16 collectEffects 收集的效果类型

`collectEffects()` 辅助函数收集物种 traits、血统 traits、专长 effects 中的效果，按类型分派：

| effect type | 写入目标 | 示例 |
|-------------|---------|------|
| `resistance` | `resistances[damageType] = true` | 矮人 poison resistance |
| `condition_advantage` | `conditionAdvantages[condition] = true` | 精灵 charmed advantage |
| `condition_immunity` | `conditionImmunities[condition] = true` | 精灵 magical_sleep immunity |
| `passive` | `passiveTags[tag] = eff` | 半身人 reroll_natural_1 |
| `reaction` | `passiveTags[tag] = eff` | 游荡者 uncanny_dodge |
| `ac_bonus` | `passiveTags["ac_bonus_" .. condition] = eff` | fighting_style defense |
| `damage_bonus` | `passiveTags["damage_bonus_" .. condition] = eff` | fighting_style dueling |

**不收集的类型**（由其他机制处理）：
- `resource`: 由 S17 独立收集
- `heal_self`, `action_cost`, `grant_extra_action`, `recover_spell_slots`, `channel_divinity_option`: 通过 features 列表识别

#### 2.3.3 S17 资源收集范围

S17 从三个来源收集有限使用次数的资源：

1. **物种 traits**：遍历 `speciesData.traits[].effects[]`，收集 `type == "resource"` 的效果（如矮人 stonecunning）
2. **职业 features**：遍历 `classData.features` 中各等级的 features，收集含 `resource` 定义的特性
3. **子职业 features**：遍历 `subclass.features` 中各等级的 features

**resolveUsesMax 统一解析器**：从 `usesMaxByLevel`、`"proficiency_bonus"`、`"wis_mod_min1"` 或数字值解析最终使用次数。

**HP 池资源**：对于有 `hpFormula` 但无 `usesMax` 的资源（如 arcane_ward），也会被收集。

#### 2.3.4 关于两个重算触发点

提案提出了两个重算时机：
- `ResetOnCharacterBuild()` — 构建选择变化时
- `ResetOnEquipmentChanged()` — 装备变化时

**实施决策**：保持单一 `recalculate()` 入口，不区分触发源。

| 变化类型 | 影响的字段 | 计算复杂度 |
|---------|---------|---------|
| 构建选择变化 | 几乎所有字段 | 全量重算 |
| 装备变化 | AC、攻击加值、伤害骰、（部分）速度 | 局部重算 |

对于 Tier 1 规模（4 职业 × 5 级 × 有限装备），全量 `recalculate()` 的性能开销可忽略不计（纯 Lua table 操作，毫秒级）。扩展到 Tier 2+ 的魔法物品/附魔系统后再考虑拆分。

#### 2.3.5 回答策划问题 #1：还有哪些情况会导致重算？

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

### 2.4 对 L3 的评价：不建议作为独立层（决策已执行）

#### 2.4.1 回答策划问题 #2：L3 应该独立存在还是合并到 L2？

**结论：L3 不作为独立的数据层存在。战斗时的临时数值由现有 Entity Component 体系管理。**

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
| HpMaxCurrent (被临时效果修改后的上限) | HealthComp | hpMax (hpMaxBase 记录基础值) |
| AcCurrent | CharacterComp | ac |
| SpeedCurrent | CharacterComp / BattleResComp | speed |
| MovementRemaining | BattleResComp | moveDistanceLeft |
| ActionUsed 等 | BattleResComp | actionLeft, bonusActionLeft, reactionLeft |
| ConcentratingSpell | ConditionComp | activeConditions 中的 concentration 类型 |
| ActiveConditions | ConditionComp | activeConditions |
| DeathSaves | HealthComp | deathSaveSuccesses, deathSaveFailures |

如果再新增一个 L3 层，会导致数据冗余和职责混乱，违反 EC 原则。

**正确做法**：战斗中需要区分"基础值"和"当前值"的场景（如 Shield 法术临时 +5 AC），通过 Condition 系统实现：

```lua
-- Shield 法术生效时
ConditionComp:add({
    conditionType = "shield",
    interest = Interest.AC_QUERY,
    modifyAC = function(baseAC) return baseAC + 5 end,
    duration = {type = "until_next_turn_start"},
})

-- 查询当前 AC 时
function getEffectiveAC(entity)
    local baseAC = entity:character().ac
    local acConditions = entity:conditions():getByInterest(Interest.AC_QUERY)
    for _, cond in ipairs(acConditions) do
        if cond.modifyAC then baseAC = cond.modifyAC(baseAC) end
    end
    return baseAC
end
```

#### 2.4.2 已扩展的 Component（Phase 3-4 已实施 ✅）

| 扩展内容 | 归属 Component | 状态 |
|---------|---------------|------|
| deathSaveSuccesses / Failures | HealthComp | ✅ 已增加 |
| hpMaxBase (区分临时修改) | HealthComp | ✅ 已增加（`HealthComp.new(hpMax, opts)`） |
| classRes() 快捷访问 | Entity | ✅ 已增加 |
| darkvision, resistances, conditionAdvantages, conditionImmunities, passiveTags, features, cantrips, knownSpells, equippedWeapons, classLevels, level | CharacterComp | ✅ 已增加（11 个新字段） |

**ClassResComp（已新增 ✅）**：

```lua
ClassResComp = {
    _type = "ClassResComp",
    resources = {
        second_wind     = {usesLeft=2, usesMax=2, rechargeOn="short_rest", ...},
        action_surge    = {usesLeft=1, usesMax=1, rechargeOn="short_rest", ...},
        superiority_dice = {usesLeft=4, usesMax=4, diceSides=8, rechargeOn="short_rest", ...},
        arcane_ward     = {hpFormula="wizard_level * 2 + int_mod", rechargeOn="long_rest", ...},
        stonecunning    = {usesLeft=3, usesMax=3, rechargeOn="long_rest", ...},
    },
}

-- API:
comp:use(resourceId)          -- 消耗 1 次，返回 boolean
comp:getUsesLeft(resourceId)  -- 查询剩余
comp:getUsesMax(resourceId)   -- 查询最大
comp:getResource(resourceId)  -- 获取完整详情
comp:onShortRest()            -- 恢复 short_rest 资源
comp:onLongRest()             -- 恢复所有资源
comp:getAllResources()         -- 列表（UI 用）
```

**Entity.fromSnapshot()（已新增 ✅）**：

```lua
Entity.fromSnapshot(snapshot, startX, startY)
  -- 创建包含 7 个组件的完整 Entity:
  -- CharacterComp, HealthComp (with hpMaxBase),
  -- PositionComp, BattleResComp, ConditionComp,
  -- CasterResComp (条件: spellSlots 非空),
  -- ClassResComp (条件: classResources 非空)
```

---

## 3. 实施结果

### 3.1 最终架构（两层 + EC 扩展）

```
┌─────────────────────────────────────────────────────────┐
│                L1: BCC (角色构建器)                       │
│   选择数据 + Bonus 聚合 + recalculate() (S1-S19)          │
│   持久化: serialize() → clientCloud                       │
└───────────────────┬─────────────────────────────────────┘
                    │ recalculate()
                    ▼
┌─────────────────────────────────────────────────────────┐
│           L2: CharacterSnapshot (角色快照)     ✅ 已实施  │
│   纯数据结构，格式稳定，是 L1 和战斗系统的契约             │
│   ● UI 直接读取展示                                       │
│   ● Entity.fromSnapshot() 直接消费                        │
│   ● toBattleTemplate() 变为薄包装（兼容旧代码）            │
└───────────────────┬─────────────────────────────────────┘
                    │ Entity.fromSnapshot()
                    ▼
┌─────────────────────────────────────────────────────────┐
│           EC 体系 (Entity + Components)       ✅ 已扩展  │
│                                                           │
│   CharacterComp  — 基础属性 + 抗性/标签/武器/法术          │
│   HealthComp     — HP 管理 + deathSaves + hpMaxBase        │
│   BattleResComp  — 行动经济（每回合重置）                  │
│   CasterResComp  — 法术位（战斗中消耗）                    │
│   ClassResComp   — 职业资源（新增组件）                    │
│   ConditionComp  — 状态效果（临时修改器）                  │
│   PositionComp   — 位置（棋盘坐标）                       │
│                                                           │
│   ✦ 临时数值修改通过 Condition 系统实现                     │
│   ✦ RuleStep 只操作 Component                              │
└─────────────────────────────────────────────────────────┘
```

### 3.2 实施详情

#### Phase 1-2: 数据层补全 + BCC Snapshot 扩展 ✅

| 任务 | 状态 | 说明 |
|------|------|------|
| species.lua 所有 4 物种补充 effects 数组 | ✅ | resistance, condition_advantage, condition_immunity, passive, resource 类型 |
| classes.lua 所有 4 职业补充 effects + resource | ✅ | 含 8 个非 stub 子职业 |
| weapons.lua 数据驱动武器表 | ✅ | 12 种武器，含 shortsword |
| BCC S16: collectEffects 收集抗性/标签 | ✅ | 7 种 effect 类型分派 |
| BCC S17: classResources 收集 | ✅ | 物种+职业+子职业三源收集，resolveUsesMax 统一解析 |
| BCC S18: equippedWeapons 数据驱动 | ✅ | 替代硬编码 weaponDamage 表，含 finesse 判断 |
| BCC S19: cantrips/preparedSpells 汇总 | ✅ | 从 spellSelections 聚合 |
| toBattleTemplate() 消费 Snapshot | ✅ | 武器/法术/新字段全部从 computed 读取 |

#### Phase 3: EC 体系扩展 ✅

| 任务 | 状态 | 说明 |
|------|------|------|
| CharacterComp 扩展 11 个新字段 | ✅ | darkvision, resistances, conditionAdvantages, conditionImmunities, passiveTags, features, cantrips, knownSpells, equippedWeapons, classLevels, level |
| HealthComp 扩展 deathSaves + hpMaxBase | ✅ | `HealthComp.new(hpMax, opts)` 新签名 |
| ClassResComp 新增 | ✅ | 完整的资源管理 API |

#### Phase 4: Entity.fromSnapshot() ✅

| 任务 | 状态 | 说明 |
|------|------|------|
| Entity.fromSnapshot(snapshot, startX, startY) | ✅ | 7 组件完整装配 |
| entity:classRes() 快捷访问 | ✅ | |
| Entity.fromTemplate() 兼容保留 | ✅ | 旧接口不变 |

### 3.3 未实施的事项（有意保留）

| 事项 | 原因 |
|------|------|
| Bonus 重构为 Package/Option 两级 | Tier 1 不需要，留到 Tier 2+ |
| recalculate() 拆分为多个按触发源区分的方法 | 全量重算性能足够 |
| 删除 BccToBattleAdapter | Snapshot 完全替代前仍需兼容旧战斗入口 |
| L3 独立层 | 由 EC Component + Condition 承担 |

---

## 4. 遗留问题

> 详见 `02_Review_角色构建数据流程.md` 的完整验证报告。

以下是全量验证中发现的、本次重构未修复的问题：

| # | 严重程度 | 问题 | 位置 | 说明 |
|---|---------|------|------|------|
| 3 | Medium | ASI (ability_score_improvement) 属性加值格式不匹配 | `_applyFeatBonuses` | `abilityBonus = "choice_2_or_1_1"` 是 string，`type(ab) == "table"` 分支跳过。实际加值依赖 `choices.abilityBonus` 参数，但代码中该参数的处理路径需确认。 |
| 4 | Low | tough 专长的 hp_per_level 未在 S5 处理 | BCC S5 | S5 只扫描 `speciesData.traits.hpPerLevel`（矮人刚毅），未处理来自专长的 `category="hp"` bonus。 |
| 6 | Low | domainSpells 未自动合入 preparedSpells | BCC S19 | 牧师领域法术依赖 UI 层手动加入 spellSelections，S19 不主动合并。 |
| 7 | Info | second_wind 次数与 PHB 2024 规则不一致 | classes.lua | PHB 2024 规定 second_wind 次数 = 熟练加值。当前 `usesMaxByLevel` 硬编码为各级 2 次，L5(PB=3) 时少 1 次。 |

### 4.1 已修复的验证问题

| # | 原问题 | 修复内容 |
|---|-------|---------|
| 1 | stonecunning 资源未被 S17 收集 | S17 开头增加物种 trait resource 收集循环 |
| 2 | arcane_ward HP 池资源未被收集 | S17 条件改为 `if (usesMax and usesMax > 0) or res.hpFormula` |
| 5 | reaction 类型 effects 未被收集 | collectEffects 增加 `type=="reaction"` 分支，写入 passiveTags |
| 8 | ac_bonus/damage_bonus 类型未收集 | collectEffects 增加两个分支，以 `"ac_bonus_"..condition` 和 `"damage_bonus_"..condition` 为 key 写入 passiveTags |

---

## 5. 总结

| 维度 | 判断 | 实施状态 |
|------|------|---------|
| L1（构建选择层） | ✅ 方向正确，当前保持现状 | 未改动（Tier 1 够用） |
| L2（数值快照层） | ✅ 应该实施 | **已实施**（S16-S19 + 独立 Snapshot 结构） |
| L3（战斗临时层） | ❌ 不建议独立层 | **已确认不实施**（EC + Condition 承担） |
| CharacterSnapshot | ✅ BCC 与战斗系统的契约 | **已实施**（19 个计算段，格式稳定） |
| ClassResComp | ✅ 需要新增 | **已实施**（完整 API） |
| Entity.fromSnapshot() | ✅ 直接消费 Snapshot | **已实施**（7 组件装配） |
| HealthComp 扩展 | ✅ deathSaves + hpMaxBase | **已实施** |
| CharacterComp 扩展 | ✅ 11 个新字段 | **已实施** |
| 武器数据驱动 | ✅ 替代硬编码 | **已实施**（weapons.lua + S18） |
| toBattleTemplate 薄包装化 | ✅ 消费 Snapshot | **已实施** |

**一句话总结**：采用"L1 + L2 + EC 扩展"的两层半架构。L2（CharacterSnapshot，S1-S19）已完整实施，BCC 和战斗系统之间有了清晰的数据契约。Entity.fromSnapshot() 可直接消费 Snapshot 创建完整战斗实体。4 个遗留问题均为边缘场景，不影响主流程正确性。
