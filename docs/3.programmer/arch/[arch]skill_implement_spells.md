# 法术实现指南

> **用途**: 供 Agent 参考，依据法术描述在现有架构中实现新法术
> **前置阅读**: `docs/architecture.md`
> **最后更新**: 2026-03-04

---

## 目录

1. [总览：实现一个法术需要做什么](#1-总览)
2. [法术数据定义 (spells.lua)](#2-法术数据定义)
3. [效果类型完整参考](#3-效果类型完整参考)
4. [升环机制 (Upcast)](#4-升环机制)
5. [Condition 系统：添加新状态效果](#5-condition-系统)
6. [SpellResolver 工作原理](#6-spellresolver-工作原理)
7. [RuleStep 与 RuleContext 完整参考](#7-rulestep-与-rulecontext)
8. [AI 策略配置](#8-ai-策略配置)
9. [端到端实现示例](#9-端到端实现示例)
10. [检查清单](#10-检查清单)
11. [常见陷阱与 FAQ](#11-常见陷阱与-faq)
12. [法术分类与实现优先级建议](#12-法术分类与实现建议)

---

## 1. 总览

### 1.1 法术实现的基本单元

在本系统中，一个法术 = **数据条目** + **可选的 Condition 实现** + **可选的 AI 策略调整**。

大多数法术**只需要在 `spells.lua` 中添加一个数据条目**即可工作，因为 `SpellResolver` 会自动将数据条目中的 `effects` 数组转化为 `RuleStep` 序列提交给 `RuleEngine` 执行。

### 1.2 实现一个法术的决策流程

```
拿到法术描述
  │
  ├─ 效果能否用现有 effect type 表达？
  │   ├─ 是 → 只需在 spells.lua 添加数据条目 ✅
  │   └─ 否 ─┐
  │           │
  │   ├─ 需要新的持续状态效果（buff/debuff）？
  │   │   ├─ 现有 Condition 能复用？ → 在 spells.lua 中引用现有 conditionId ✅
  │   │   └─ 需要新的 Condition → 新建 Condition 文件 + 注册 + 添加 condition_template
  │   │
  │   ├─ 需要新的效果类型？
  │   │   └─ 在 SpellResolver 中添加新的 _resolve* 方法 + 可能需要新的 RuleStep
  │   │
  │   └─ 需要全新的机制？（如召唤、持续地形）
  │       └─ 需要扩展系统（新 Component / 新 Step / 新 Command）
  │
  └─ 如果法术需要 AI 使用 → 在 ai_strategies.lua 中添加优先级条目
```

### 1.3 涉及的文件清单

| 文件 | 何时需要修改 | 说明 |
|------|-------------|------|
| `battle/data/spells.lua` | **每个法术都要** | 法术数据定义 |
| `battle/data/condition_templates.lua` | 法术引入新状态时 | 状态元信息（UI 显示用） |
| `battle/condition/conditions/XxxCondition.lua` | 法术引入新状态时 | 状态效果的具体逻辑 |
| `battle/condition/ConditionRegistry.lua` | 法术引入新状态时 | 在延迟加载列表中添加 require |
| `battle/resolvers/SpellResolver.lua` | 需要新效果类型时 | 添加新的 _resolve* 方法 |
| `battle/rule/steps/XxxStep.lua` | 需要新 RuleStep 时 | 新的规则执行步骤 |
| `battle/rule/contexts/XxxContext.lua` | 需要新 Context 时 | 新的规则上下文 |
| `battle/data/ai_strategies.lua` | 敌人需要使用此法术时 | AI 优先级条目 |
| `battle/data/characters.lua` | 角色需要装备此法术时 | 角色已知法术列表 |

---

## 2. 法术数据定义

### 2.1 完整字段参考

在 `scripts/battle/data/spells.lua` 中，每个法术以其英文 ID 为 key：

```lua
spells["spell_id"] = {
    -- ═══ 基础信息 ═══
    name = "法术中文名",           -- string, 必填
    level = 1,                     -- number, 0=戏法, 1-9=法术环阶
    castTime = "action",           -- string, 施法时间（见下方枚举）
    range = 120,                   -- number, 射程（单位：尺），0=自身/触碰
    concentration = true,          -- boolean, 可选，是否需要专注维持

    -- ═══ 目标选择 ═══
    targetType = "single",         -- string, 目标类型（见下方枚举）
    maxTargets = 3,                -- number, 可选，多目标法术的最大目标数
    aoeRadius = 20,                -- number, 可选，aoe 的半径（尺）
    coneLength = 15,               -- number, 可选，cone 的长度（尺）
    lineLength = 100,              -- number, 可选，line 的长度（尺）

    -- ═══ 多束/多弹 ═══
    beamCount = 3,                 -- number, 可选，多束法术（如灼热射线3束）
    -- missileCount 在 effect 内部定义

    -- ═══ 效果列表 ═══
    effects = { ... },             -- table[], 效果数组，核心内容

    -- ═══ 升环 ═══
    upcast = { ... },              -- table, 可选，升环加成规则
}
```

### 2.2 castTime 枚举

| 值 | 含义 | 消耗的资源 |
|----|------|-----------|
| `"action"` | 动作 | `actionLeft -= 1` |
| `"bonusAction"` | 附赠动作 | `bonusActionLeft -= 1` |
| `"reaction"` | 反应 | `reactionLeft -= 1` |

> 注意：施法时间 > 1 动作的法术（如 1 分钟、10 分钟、仪式）在当前回合制系统中不适用。

### 2.3 targetType 枚举

| 值 | 含义 | 需要的额外字段 |
|----|------|--------------|
| `"single"` | 单体（1个敌方目标） | — |
| `"self"` | 自身 | — |
| `"ally"` | 单个友方 | — |
| `"allies"` | 多个友方 | `maxTargets` |
| `"aoe"` | 范围效果（圆形） | `aoeRadius` |
| `"cone"` | 锥形范围 | `coneLength` |
| `"line"` | 直线范围 | `lineLength` |
| `"special"` | 特殊（如法术反制，由 Command 层处理） | — |

### 2.4 damage 骰子格式

```lua
damage = {
    count = 8,       -- 骰子数量
    sides = 6,       -- 骰面数（d4/d6/d8/d10/d12）
    bonus = 0,       -- 固定加值
    type = "fire",   -- 伤害类型
}
```

**可用伤害类型**: `"slashing"`, `"piercing"`, `"bludgeoning"`, `"fire"`, `"cold"`, `"lightning"`, `"force"`, `"radiant"`, `"necrotic"`, `"psychic"`, `"acid"`, `"thunder"`, `"poison"`

---

## 3. 效果类型完整参考

每个法术的 `effects` 数组中，每个元素是一个 effect 对象。以下是所有现已支持的 effect type 及其字段：

### 3.1 `spellAttack` — 法术攻击检定

用于需要攻击检定的法术（如 Fire Bolt, Guiding Bolt）。

```lua
{
    type = "spellAttack",
    attackType = "ranged",           -- "ranged" 或 "melee"
    damage = { count, sides, bonus, type },
    dcAbility = "INT",               -- 可选，用哪个属性计算攻击加值，默认 "INT"
}
```

**处理流程**: SpellResolver → AttackStep（含攻击掷骰、优劣势判定）→ 命中时自动 schedule DamageStep

**多束处理**: 如果法术有 `beamCount` 字段，每束独立进行一次 AttackStep。

### 3.2 `savingThrow` — 豁免检定

用于目标进行豁免的法术（如 Fireball, Sacred Flame）。

```lua
{
    type = "savingThrow",
    ability = "DEX",                 -- 目标豁免的属性
    dcAbility = "INT",               -- 施法者用哪个属性计算 DC，默认 "INT"
    onFail = {                       -- 豁免失败时的效果
        damage = { count, sides, bonus, type },      -- 可选：造成伤害
        damage2 = { count, sides, bonus, type },     -- 可选：第二种伤害（如冰风暴）
        applyCondition = { id = "xxx", duration = N }, -- 可选：施加状态
    },
    onSuccess = {                    -- 豁免成功时的效果
        halfDamage = true,           -- 可选：半伤
        -- 空 {} 表示无效果
    },
    repeatSave = true,               -- 可选：每回合结束可重骰（如 Hold Person）
}
```

**DC 计算**: `DC = 8 + proficiencyBonus + abilityMod(dcAbility)`

### 3.3 `autoHit` — 自动命中

用于无需攻击检定或豁免的法术（如 Magic Missile）。

```lua
{
    type = "autoHit",
    missileCount = 3,                -- 飞弹/射线数量
    damage = { count, sides, bonus, type },
}
```

**处理流程**: 每枚飞弹独立掷伤害，生成独立的 DamageStep。

### 3.4 `applyCondition` — 施加状态效果

用于给目标施加 buff/debuff（如 Bless, Mage Armor, Hex）。

```lua
{
    type = "applyCondition",
    conditionId = "blessed",         -- 状态 ID（对应 ConditionRegistry 中的注册名）
    duration = 10,                   -- 持续回合数
    data = {},                       -- 可选：传递给 Condition 的额外数据
    requiresHit = true,              -- 可选：仅在前置攻击命中时触发（如 Ray of Frost）
}
```

**注意**: 如果 `conditionId` 在 ConditionRegistry 中未注册，需要先创建对应的 Condition 实现。

### 3.5 `heal` — 治疗

用于恢复生命值的法术（如 Healing Word, Mass Cure Wounds）。

```lua
{
    type = "heal",
    dice = { count = 1, sides = 4, bonus = 0 },
    useAbilityMod = "WIS",           -- 可选：额外加上施法属性修正
}
```

### 3.6 `removeCondition` — 移除状态

用于解除效果的法术（如 Dispel Magic）。

```lua
{
    type = "removeCondition",
    removeType = "magical",          -- "magical" = 移除所有非 concentration 状态
    -- 或
    conditionType = "poisoned",      -- 移除指定类型的状态
}
```

### 3.7 `utility` — 功能性效果

用于无直接伤害/治疗的功能性法术（如 Misty Step, Plane Shift）。

```lua
{
    type = "utility",
    utilityType = "teleport",        -- 效果子类型
    distance = 30,                   -- 传送距离（如有）
}
```

**重要**: utility 类型仅发布 `SpellUtilityEvent` 事件，具体效果由**表现层**处理。逻辑层不做额外操作。

### 3.8 `sleep` — 催眠效果

用于按 HP 池影响目标的法术（如 Sleep）。

```lua
{
    type = "sleep",
    hpPool = { count = 5, sides = 8, bonus = 0 },  -- HP 池骰
    immuneTags = { "undead", "charm_immune" },       -- 免疫标签
}
```

**特殊机制**: 不需要豁免检定，按 HP 从低到高影响区域内的生物。

### 3.9 `aoe` — 范围效果（容器）

> 当前 `aoe` 目标类型直接使用 `targetType = "aoe"` + `aoeRadius`，效果仍用上述标准类型（如 `savingThrow`）。所有命中区域内的目标都会被应用同一个效果。

---

## 4. 升环机制

在 `upcast` 字段中定义升环加成：

```lua
upcast = {
    extraDicePerLevel = 1,          -- 每升一环，伤害/治疗骰增加 N 个
    extraTargetsPerLevel = 1,       -- 每升一环，额外目标数 +N
    extraBeamsPerLevel = 1,         -- 每升一环，额外光束数 +N
    extraMissilesPerLevel = 1,      -- 每升一环，额外飞弹数 +N
    extraHealPerLevel = 5,          -- 每升一环，额外固定治疗量 +N
}
```

**计算公式**: `额外量 = (castLevel - spellData.level) * extraXxxPerLevel`

**哪些 upcast 类型已在 SpellResolver 中实现**:
- ✅ `extraDicePerLevel` — 在 `_resolveSavingThrow` 和 `_resolveHeal` 中处理
- ✅ `extraBeamsPerLevel` — 在 `_resolveSpellAttack` 中处理
- ✅ `extraMissilesPerLevel` — 在 `_resolveAutoHit` 中处理
- ✅ `extraTargetsPerLevel` — **由 UI/命令层处理**，控制可选目标数量
- ⚠️ `extraHealPerLevel` — 需要在 `_resolveHeal` 中额外实现（当前未完全处理）

---

## 5. Condition 系统

### 5.1 何时需要新 Condition

当法术施加的状态效果无法用现有 `conditionId` 表示时，需要创建新的 Condition。

**已有的 conditionId**（可直接在 spells.lua 中引用）:
- `frightened` — 恐惧（攻击劣势 + 移动限制）
- `poisoned` — 中毒（攻击劣势）
- `stunned` — 震慑（失能 + 被攻击优势 + STR/DEX 豁免自动失败）
- `paralyzed` — 麻痹（失能 + 被攻击优势 + 近战自动暴击）
- `invisible` — 隐身（攻击优势 + 被攻击劣势，攻击后结束）
- `blessed` — 祝福（攻击和豁免 +1d4）
- `hexed` — 妖术（额外 1d6 黯蚀 + 属性检定劣势）
- `shield` — 护盾术（AC +5，下回合过期）
- `mage_armor` — 法师护甲（AC = 13 + DEX mod）
- `shield_of_faith` — 信仰护盾（AC +2）
- `concentration` — 集中维持（内部机制，不用直接引用）
- `bestow_curse` — 降咒
- `banished` — 放逐
- `spirit_guardians` — 灵体守卫
- `vicious_mockery` — 嘲讽（下次攻击劣势）
- `ray_of_frost_slow` — 冰霜减速（移速降低）
- `sleep` — 睡眠

### 5.2 创建新 Condition 的步骤

#### 步骤 1: 创建 Condition 文件

文件路径: `scripts/battle/condition/conditions/XxxCondition.lua`

```lua
---============================================================
--- XxxCondition - 状态名称
--- DnD 5e: 简述效果
---============================================================

local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("condition_id", target, source, {
        interest = CI.ATTACK + CI.DAMAGE,  -- 位掩码，决定此 Condition 关注哪些 Context
        duration = params.duration or 1,
        data = params.data,
    })

    --- 修饰 RuleContext（核心逻辑）
    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            -- 修改攻击上下文...
        elseif ctx._type == "DamageContext" then
            -- 修改伤害上下文...
        end
    end

    --- 可选：回合开始时的效果
    function cond:onTurnStart(entity)
        -- 减少持续时间（基类默认行为，可覆盖）
        if self.duration then
            self.duration = self.duration - 1
            if self.duration <= 0 then
                self.isExpired = true
            end
        end
    end

    --- 可选：回合结束时的效果
    function cond:onTurnEnd(entity)
        -- 例如：每回合结束进行豁免
    end

    return cond
end

ConditionRegistry.register("condition_id", create)

return create
```

#### 步骤 2: ConditionInterest 位掩码

```lua
local CI = BattleBase.ConditionInterest
-- CI.ATTACK  = 1   -- 影响攻击检定（AttackContext）
-- CI.DAMAGE  = 2   -- 影响伤害计算（DamageContext）
-- CI.SAVE    = 4   -- 影响豁免检定（SavingThrowContext）
-- CI.MOVE    = 8   -- 影响移动（MoveContext）
-- CI.TURN    = 16  -- 影响回合开始/结束（StartTurnContext/EndTurnContext）
-- CI.HEAL    = 32  -- 影响治疗（HealContext）
```

**关键**: 必须正确设置 interest，否则 `modify()` 不会被调用。只勾选真正需要拦截的 Context 类型。

#### 步骤 3: 在 ConditionRegistry 中注册

编辑 `scripts/battle/condition/ConditionRegistry.lua`，在延迟加载块中添加：

```lua
require("battle.condition.conditions.XxxCondition")
```

#### 步骤 4: 添加 condition_template

编辑 `scripts/battle/data/condition_templates.lua`，添加元信息：

```lua
condition_templates["condition_id"] = {
    name = "状态中文名",
    description = "状态效果描述",
    category = "buff",              -- "buff" 或 "debuff"
    defaultDuration = 10,
    concentration = true,           -- 可选：是否关联专注
    saveable = true,                -- 可选：是否可以豁免移除
    saveAbility = "WIS",            -- 可选：豁免使用的属性
}
```

### 5.3 Condition 的 modify(ctx) 可以做什么

通过修改 RuleContext 的字段来实现效果。以下是各 Context 的可修改字段：

#### AttackContext 可修改字段
```lua
ctx.attackBonus          -- number: 攻击加值修正
ctx.defenderACBonus      -- number: 防御方 AC 修正
ctx.hasAdvantage         -- boolean: 攻击方获得优势
ctx.hasDisadvantage      -- boolean: 攻击方获得劣势
ctx.isCancelled          -- boolean: 取消此次攻击
ctx.autoMeleeCrit        -- boolean: 近战自动暴击
-- 判断角色：ctx.attacker, ctx.defender
```

#### DamageContext 可修改字段
```lua
ctx.damages              -- table[]: 伤害列表，可 table.insert 添加额外伤害
ctx.damageMultiplier     -- number: 伤害倍率（抗性 0.5 / 易伤 2.0）
-- ctx._concentrationChecks 是内部字段，由 ConcentrationCondition 填充
-- 判断角色：ctx.source, ctx.target
```

#### SavingThrowContext 可修改字段
```lua
ctx.bonusModifier        -- number: 豁免加值
ctx.hasAdvantage         -- boolean: 豁免优势
ctx.hasDisadvantage      -- boolean: 豁免劣势
ctx.autoFail             -- boolean: 自动失败
-- 判断角色：ctx.source（施法者）, ctx.target（豁免者）
-- ctx.ability: 当前豁免的属性 ("STR"/"DEX"/"CON"/"INT"/"WIS"/"CHA")
```

#### MoveContext 可修改字段
```lua
ctx.speedMultiplier      -- number: 移速倍率
ctx.frightenedSource     -- Entity: 恐惧来源（不能靠近）
-- 判断角色：ctx.entity
```

#### HealContext 可修改字段
```lua
ctx.healMultiplier       -- number: 治疗倍率
-- 判断角色：ctx.source, ctx.target
```

---

## 6. SpellResolver 工作原理

### 6.1 调用链

```
玩家/AI 选择施法
  → CastSpellCommand.new(caster, spellData, targets, castLevel)
    → cmd:execute(world)
      → ResourceConsumeStep: 消耗法术位
      → ResourceConsumeStep: 消耗动作类型
      → SpellResolver.resolve(world, cmd)
        → 发布 SpellCastEvent（表现层用）
        → 遍历 spellData.effects[]
          → 根据 effect.type 调用对应的 _resolve* 方法
            → 生成 RuleStep 序列入队 RuleEngine
```

### 6.2 effect 与 RuleStep 的映射

| effect.type | 生成的 RuleStep | 说明 |
|-------------|----------------|------|
| `spellAttack` | AttackStep | 可能 schedule DamageStep |
| `savingThrow` | SavingThrowStep | 失败 schedule DamageStep/ApplyConditionStep |
| `autoHit` | DamageStep × N | 每枚飞弹一个 |
| `applyCondition` | ApplyConditionStep | — |
| `heal` | HealStep | — |
| `removeCondition` | RemoveConditionStep | — |
| `utility` | （无 Step）| 仅发布 SpellUtilityEvent |
| `sleep` | （特殊处理）| 按 HP 池计算后批量 ApplyConditionStep |

### 6.3 schedule 链机制

RuleStep 执行时可以通过 `ctx:schedule(newStep, parentStepId)` 产生后续步骤。这形成一条处理链：

```
SavingThrowStep（豁免检定）
  ├─ 失败 → schedule DamageStep
  │           └─ DamageStep 执行时检查 _concentrationChecks
  │                └─ schedule SavingThrowStep（集中检定）
  │                      └─ 失败 → schedule RemoveConditionStep
  └─ 成功 → schedule DamageStep（半伤，如果 halfDamage=true）
```

---

## 7. RuleStep 与 RuleContext 完整参考

### 7.1 已有 Step 列表

| Step | 用途 | 使用的 Context |
|------|------|---------------|
| `AttackStep` | 攻击检定 + 命中判定 | `AttackContext` |
| `DamageStep` | 伤害计算 + HP扣减 | `DamageContext` |
| `HealStep` | 治疗 + HP恢复 | 无专用 Context |
| `SavingThrowStep` | 豁免检定 + 成功/失败回调 | `SavingThrowContext` |
| `ApplyConditionStep` | 施加 Condition | 无专用 Context |
| `RemoveConditionStep` | 移除 Condition | 无专用 Context |
| `ResourceConsumeStep` | 消耗资源（动作/法术位等） | 无专用 Context |
| `MoveStep` | 格子移动 | `MoveContext` |
| `StartTurnStep` | 回合开始（重置资源 + 移除过期 Condition） | `StartTurnContext` |
| `EndTurnStep` | 回合结束（触发 Condition 的 onTurnEnd） | `EndTurnContext` |

### 7.2 Step 标准结构

每个 Step 实现 `IRuleStep` 接口：

```lua
local step = {
    _type = "IRuleStep",
    stepType = "StepName",     -- 步骤类型标识
    instanceId = BattleBase.nextId(),
    -- ...其他字段
}

function step:execute(world)
    -- 1. 构建 RuleContext
    -- 2. 让 ConditionUtils 用所有相关 Condition 修饰 Context
    -- 3. 执行逻辑
    -- 4. 发布事件（needsPresentation = true）
    -- 5. flush scheduled steps
end
```

---

## 8. AI 策略配置

当敌方 AI 需要使用法术时，需要在 `ai_strategies.lua` 的对应策略中添加优先级条目。

### 8.1 优先级条目格式

```lua
{
    action = "cast",                 -- "cast" = 施法
    spell = "fireball",              -- 法术 ID
    priority = 90,                   -- 优先级（越高越优先，范围 1-100）
    condition = "enemies_clustered", -- 执行条件（见下方）
    target = "most_enemies_aoe",     -- 目标选择方式（见下方）
}
```

### 8.2 condition 条件枚举

| 条件 | 含义 |
|------|------|
| `always` | 总是尝试 |
| `hp_below_50` | 自身 HP < 50% |
| `hp_below_25` | 自身 HP < 25% |
| `ally_hp_below_50` | 任一友方 HP < 50% |
| `ally_hp_below_25` | 任一友方 HP < 25% |
| `no_buff_active` | 自身无指定 buff |
| `enemies_clustered` | 多个敌人聚集 |
| `enemy_low_hp` | 存在低 HP 敌人 |
| `enemy_is_caster` | 目标是施法者 |
| `not_concentrating` | 未在专注维持 |
| `first_turn` | 战斗第一回合 |
| `no_active_hex` | 未在维持妖术 |
| `target_not_hexed` | 目标未被妖术诅咒 |
| `has_spell_slots` | 有可用法术位 |
| `targets_available` | 有合法目标 |
| `ally_count_gte_2` | 友方数量 >= 2 |
| `ally_not_blessed` | 友方未被祝福 |

### 8.3 target 目标选择枚举

| 目标选择 | 含义 |
|---------|------|
| `nearest_enemy` | 最近的敌人 |
| `lowest_hp_enemy` | HP 最低的敌人 |
| `highest_threat_enemy` | 威胁最高的敌人（施法者优先） |
| `most_enemies_aoe` | 覆盖最多敌人的 AOE 位置 |
| `weakest_save_enemy` | 指定豁免最低的敌人 |
| `self` | 自身 |
| `lowest_hp_ally` | HP 最低的友方 |

---

## 9. 端到端实现示例

### 示例 A: 纯伤害法术（仅需 spells.lua）

**需求**: 实现 Acid Splash（酸液飞溅），戏法，60尺，5尺半径 AOE，DEX 豁免，1d6 强酸伤害。

```lua
-- 只需在 spells.lua 中添加：
spells["acid_splash"] = {
    name = "酸液飞溅",
    level = 0,
    castTime = "action",
    range = 60,
    targetType = "aoe",
    aoeRadius = 5,
    effects = {
        {
            type = "savingThrow",
            ability = "DEX",
            dcAbility = "INT",  -- 法师用 INT
            onFail = { damage = { count = 1, sides = 6, bonus = 0, type = "acid" } },
            onSuccess = {},  -- 无伤害
        },
    },
}
```

完成。无需其他文件修改。

### 示例 B: 带状态效果的法术（需要新 Condition）

**需求**: 实现 Bane（灾祸术），1 环，30 尺，3 个目标，CHA 豁免，失败后攻击和豁免 -1d4，专注。

**步骤 1**: spells.lua

```lua
spells["bane"] = {
    name = "灾祸术",
    level = 1,
    castTime = "action",
    range = 30,
    targetType = "allies",  -- 敌方多目标（注意：这里语义上应是 enemies 多目标）
    maxTargets = 3,
    concentration = true,
    effects = {
        {
            type = "savingThrow",
            ability = "CHA",
            dcAbility = "WIS",  -- 牧师用 WIS
            onFail = {
                applyCondition = { id = "bane", duration = 10 },
            },
            onSuccess = {},
        },
    },
    upcast = { extraTargetsPerLevel = 1 },
}
```

**步骤 2**: 创建 `BaneCondition.lua`

```lua
local BattleBase = require("battle.BattleBase")
local ConditionBase = require("battle.condition.ConditionBase")
local ConditionRegistry = require("battle.condition.ConditionRegistry")
local CI = BattleBase.ConditionInterest

local function create(target, source, params)
    local cond = ConditionBase.new("bane", target, source, {
        interest = CI.ATTACK + CI.SAVE,
        duration = params.duration or 10,
        data = params.data,
    })

    function cond:modify(ctx)
        if ctx._type == "AttackContext" then
            if ctx.attacker == self.target then
                -- 攻击检定 -1d4（简化为 -2）
                ctx.attackBonus = ctx.attackBonus - 2
            end
        elseif ctx._type == "SavingThrowContext" then
            if ctx.target == self.target then
                -- 豁免检定 -1d4（简化为 -2）
                ctx.bonusModifier = (ctx.bonusModifier or 0) - 2
            end
        end
    end

    return cond
end

ConditionRegistry.register("bane", create)
return create
```

**步骤 3**: ConditionRegistry.lua 添加 require

**步骤 4**: condition_templates.lua 添加模板

```lua
condition_templates["bane"] = {
    name = "灾祸",
    description = "攻击检定和豁免检定 -1d4",
    category = "debuff",
    defaultDuration = 10,
    concentration = true,
    saveable = true,
    saveAbility = "CHA",
}
```

### 示例 C: 多伤害类型法术

**需求**: Ice Storm（冰风暴），4 环，2d8 钝击 + 4d6 冰冻，DEX 豁免半伤。

```lua
spells["ice_storm"] = {
    name = "冰风暴",
    level = 4,
    castTime = "action",
    range = 300,
    targetType = "aoe",
    aoeRadius = 20,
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
```

> 注意: `damage2` 是特殊字段，SpellResolver 已支持双伤害类型。如需三种以上伤害，需要扩展 SpellResolver。

---

## 10. 检查清单

每实现一个法术后，逐项检查：

### 数据完整性
- [ ] `spells.lua` 中的 spell ID 唯一
- [ ] `name` 填写了中文名
- [ ] `level` 正确（0=戏法，1-9=法术）
- [ ] `castTime` 使用了正确的枚举值
- [ ] `range` 单位是尺（feet），不是格
- [ ] `targetType` 与法术描述匹配
- [ ] `concentration` 字段正确设置（需要专注的法术必须设为 true）
- [ ] `effects` 数组中的 effect.type 使用了已支持的类型
- [ ] damage 中的 `type` 使用了正确的伤害类型字符串

### 升环
- [ ] 如果法术支持升环，`upcast` 字段已定义
- [ ] upcast 的类型与法术效果一致（伤害加骰 / 额外目标 / 额外束数）

### Condition（如果法术施加新状态）
- [ ] Condition 文件已创建，遵循命名规范 `XxxCondition.lua`
- [ ] `interest` 位掩码正确设置（只勾选真正需要拦截的 Context）
- [ ] `modify(ctx)` 中正确判断了 `ctx._type`
- [ ] `modify(ctx)` 中正确判断了 `self.target` 与 `ctx.attacker/ctx.defender` 等的关系
- [ ] ConditionRegistry.lua 中添加了 require
- [ ] condition_templates.lua 中添加了模板条目

### AI（如果敌人需要使用此法术）
- [ ] 在对应 AI 策略的 priorities 中添加了条目
- [ ] condition 和 target 选择合理

### 逻辑一致性
- [ ] 如果法术是 `self` 目标，确认 SpellResolver 会将 caster 作为目标
- [ ] 如果法术有 `repeatSave`，确认 Condition 的 `onTurnEnd` 处理了重骰逻辑
- [ ] 如果法术是专注法术，确认 ApplyConditionStep 会自动创建 ConcentrationCondition

---

## 11. 常见陷阱与 FAQ

### Q1: 为什么我的 Condition 的 modify() 没有被调用？

**A**: 检查 `interest` 位掩码。如果你需要在攻击时生效，必须包含 `CI.ATTACK`。ConditionUtils 会根据 interest 过滤 Condition。

### Q2: savingThrow 的 DC 是怎么计算的？

**A**: `DC = 8 + caster.proficiencyBonus + caster.attribModifiers[dcAbility]`。dcAbility 在 effect 中指定，法师用 INT，牧师用 WIS，术士/邪术师用 CHA。

### Q3: 法术的伤害骰简化问题？

**A**: 当前系统中 1d4 bonus 被简化为固定 +2（平均值 2.5 的近似）。如果需要精确掷骰，应在 modify() 中使用 `world.rng:rollMultiple(1, 4)` 并将结果加到 bonus 上，但当前 modify() 无法直接访问 world.rng。这是一个已知的简化。

### Q4: targetType 为何有 "allies" 又有 "ally"？

**A**: `"ally"` = 单个友方目标（如 Healing Word），`"allies"` = 多个友方目标（如 Bless），需配合 `maxTargets`。

### Q5: 如何处理"触碰"范围的法术？

**A**: 将 `range` 设为 `0`，targetType 根据实际效果选择。触碰 = 近战距离 = 5 尺 ≈ 邻格。

### Q6: 集中维持（Concentration）是自动处理的吗？

**A**: 是的。当 `spellData.concentration = true` 时，`ApplyConditionStep` 会自动在施法者身上创建一个 `ConcentrationCondition`，关联被施加的效果 Condition。施法者受伤时自动触发集中检定。

### Q7: 法术反制（Counterspell）怎么实现的？

**A**: Counterspell 是特殊法术，`effects` 为空数组，实际效果由 `DeclareCommand` 的两阶段提交机制 + `CounterSpellCommand` 处理。不需要在 SpellResolver 中处理。

### Q8: 如何处理需要"多个不同目标"的多束法术（如 Scorching Ray）？

**A**: 当前简化为所有束/飞弹打同一目标。如果需要支持不同目标，需要修改 UI 层的目标选择逻辑和 CastSpellCommand 的 targets 结构（从单实体改为数组）。

### Q9: 如何处理"对未死亡的友方有敌意效果"的法术（如 Bane 对敌人施放）？

**A**: 当前 `targetType` 语义上有局限。`"allies"` 实际表示"多个友方"。对于需要选择多个敌方目标的法术（如 Bane），可以考虑新增 `"enemies"` targetType 或在 UI 层处理目标筛选。这是当前系统的一个设计限制，需要与负责人确认方案。

---

## 12. 法术分类与实现建议

### 12.1 按实现复杂度分类

#### Tier 1: 纯数据（仅需 spells.lua）

以下法术模式可以直接用现有 effect type 表达：

| 模式 | 典型法术 | effect.type |
|------|---------|-------------|
| 远程法术攻击 + 伤害 | Fire Bolt, Ray of Frost, Guiding Bolt, Scorching Ray | `spellAttack` |
| 豁免 + 伤害 | Sacred Flame, Fireball, Lightning Bolt, Burning Hands, Toll the Dead | `savingThrow` |
| 豁免 + 半伤 | Fireball, Lightning Bolt, Burning Hands | `savingThrow` + `halfDamage` |
| 自动命中 + 伤害 | Magic Missile | `autoHit` |
| 治疗 | Healing Word, Mass Cure Wounds | `heal` |
| 移除状态 | Dispel Magic | `removeCondition` |
| 功能性 | Misty Step | `utility` |

#### Tier 2: 需要新 Condition

以下法术需要创建新的 Condition 实现：

| 法术 | 需要的 Condition | 核心机制 |
|------|-----------------|---------|
| Bane 灾祸术 | `bane` | 攻击和豁免 -1d4 |
| Blur 朦胧术 | `blur` | 被攻击劣势 |
| Mirror Image 镜影术 | `mirror_image` | 特殊：攻击先判定打中镜影还是本体 |
| Haste 急速术 | `haste` | AC+2, DEX豁免优势, 额外动作, 速度翻倍 |
| Slow 缓慢术 | `slow` | 速度减半, AC-2, 失去反应 |
| Barkskin 树肤术 | `barkskin` | AC 设为 17 |
| Aid 援助术 | `aid` | 最大HP和当前HP +5 |
| Protection from Evil and Good | `protection_from_evil` | 特定类型生物攻击劣势 |
| Armor of Agathys 艾嘉西斯之铠 | `armor_of_agathys` | 临时HP + 近战反伤 |
| Blade Ward 剑刃防护 | `blade_ward` | 被攻击检定 -1d4 |

#### Tier 3: 需要扩展系统

以下法术需要新的机制或显著扩展：

| 法术 | 需要的扩展 | 复杂度 |
|------|-----------|--------|
| Call Lightning 召雷术 | 持续法术：每回合可用动作再次触发效果 | 高 |
| Spirit Guardians 灵体守卫 | 光环机制：敌人进入/开始回合时触发 | 高 |
| Wall of Fire 火墙术 | 地形效果：在格子上创建持续区域 | 高 |
| Summon X 召唤类 | 召唤机制：创建新的战场实体 | 很高 |
| Animate Dead 操纵死尸 | 持久召唤 + 控制机制 | 很高 |
| Bigby's Hand 毕格比之手 | 独立实体 + 多动作模式 | 很高 |
| Wish 祈愿术 | 可复制任意8环以下法术 | 极高 |

### 12.2 推荐实现顺序

1. **先实现 Tier 1**（纯数据法术），快速扩充法术库
2. **然后 Tier 2**（新 Condition），丰富战术选择
3. **最后 Tier 3**（系统扩展），按需求优先级逐个攻克

---

*文档结束*
