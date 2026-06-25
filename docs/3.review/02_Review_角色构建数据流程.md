# 02_Review: 角色构建数据流程全量验证

> **审查日期**: 2026-03-26
> **审查范围**: species.lua / classes.lua / backgrounds.lua / weapons.lua / BuildCharacterComp.lua / CharacterComp.lua / HealthComp.lua / ClassResComp.lua / Entity.lua
> **审查目标**: 验证 4 物种 x 4 职业 x 16 背景的完整数据流：数据定义 -> BCC.recalculate() -> toBattleTemplate() -> Entity.fromSnapshot() -> 战斗组件

---

## 1. 架构总览

### 1.1 数据流全景

```
[数据层]                    [核心逻辑层]              [快照层]              [战斗实体层]
species.lua  ─┐
classes.lua  ─┤            BCC:recalculate()         BCC:toBattle-        Entity.fromSnapshot()
backgrounds  ─┼──────────> (Section 1-19)  ────────> Template() ────────> ├─ CharacterComp
weapons.lua  ─┤            computed = { ... }         template = { ... }  ├─ HealthComp
feats.lua    ─┘                                                           ├─ ClassResComp
                                                                          ├─ CasterResComp
                                                                          ├─ BattleResComp
                                                                          ├─ PositionComp
                                                                          └─ ConditionComp
```

### 1.2 BCC.recalculate() 的 19 个计算段

| Section | 功能 | 输出字段 |
|---------|------|---------|
| S1 | 基础属性值（购点法） | abilities (base) |
| S2 | 属性加值叠加（背景+专长+ASI） | abilities (final) |
| S3 | 属性修正值 | abilityMods |
| S4 | 熟练加值 | profBonus |
| S5 | HP 计算 | hp |
| S6 | AC 计算 | ac |
| S7 | 速度 | speed |
| S8 | 体型 | size |
| S9 | 豁免熟练 | saveProficiencies |
| S10 | 技能熟练与专精 | skillProficiencies, skillExpertise |
| S11 | 护甲熟练 | armorProficiencies |
| S12 | 武器熟练 | weaponProficiencies |
| S13 | 施法信息与法术位 | spellcasting, spellSlots |
| S14 | 黑暗视觉 + 血统法术 | darkvision, lineageSpells |
| S15 | 特性列表 | features |
| **S16** | **抗性/状态优势/免疫/被动标签** | **resistances, conditionAdvantages, conditionImmunities, passiveTags** |
| **S17** | **职业资源（有限使用次数）** | **classResources** |
| **S18** | **装备武器（数据驱动）** | **equippedWeapons** |
| **S19** | **戏法与准备法术汇总** | **cantrips, preparedSpells** |

S16-S19 为本次重构新增。

### 1.3 Entity.fromSnapshot() 组件映射

| 快照字段 | 目标组件 | 组件字段 |
|----------|---------|---------|
| name, team | Entity | name, team |
| attributes, saveProficiencies, ac, speed, size, darkvision, resistances, conditionAdvantages, conditionImmunities, passiveTags, features, cantrips, knownSpells, equippedWeapons, classLevels, level, attackBonus, damageDice | CharacterComp | 同名字段 |
| hpMax | HealthComp | hpMax, hpMaxBase, hpLeft |
| speed | BattleResComp | moveLeft |
| spellSlots | CasterResComp | slots |
| classResources | **ClassResComp** | resources (keyed by resourceId) |

---

## 2. 物种验证

### 2.1 矮人 (Dwarf)

#### 2.1.1 数据配置

| 字段 | 值 |
|------|-----|
| size | medium |
| speed | 6 (30ft) |
| darkvision | 120 |
| languages | Common, Dwarvish |
| lineages | 无（PHB 2024 无机制差异子血统） |

**Traits (4)**:

| Trait ID | 名称 | effects | 其他字段 |
|----------|------|---------|---------|
| darkvision | 黑暗视觉 | 无（由顶层 `darkvision=120` 驱动） | - |
| dwarven_resilience | 矮人体魄 | `resistance:poison` + `condition_advantage:poisoned` | - |
| dwarven_toughness | 矮人刚毅 | 无 effects 数组 | `hpPerLevel = 1` |
| stonecunning | 石中精妙 | `resource:stonecunning (usesMax=proficiency_bonus, long_rest)` | - |

#### 2.1.2 BCC 流程

1. **`setSpecies("dwarf")`**: 将 4 个 traits 以 `source="species"` 的 bonus 存入 `self.bonuses`。
2. **S5 (HP)**: 扫描 `speciesData.traits`，发现 `dwarven_toughness.hpPerLevel = 1`，叠加 `+1 * charLevel` 到总 HP。
3. **S7 (Speed)**: 读取 `speciesData.speed = 6`。
4. **S14 (Darkvision)**: 读取 `speciesData.darkvision = 120`，无血统覆盖。
5. **S16 (Effects)**: `collectEffects()` 扫描所有 species traits:
   - `dwarven_resilience.effects` -> `resistances["poison"] = true`, `conditionAdvantages["poisoned"] = true`
   - `stonecunning.effects` -> type="resource"，被 `collectEffects` 忽略（仅处理 resistance/condition_advantage/condition_immunity/passive）。

6. **S17 (Class Resources)**: `stonecunning` 的 resource 定义在 **species trait 上**而非 class feature 上。S17 仅遍历 `classData.features` 和 `subclass.features`。

> **[发现] stonecunning 资源未被 S17 收集**: S17 只遍历职业和子职业的 features，物种 trait 中的 `resource` 类型 effect 不会被收集到 `classResources`。这意味着 stonecunning 的使用次数追踪不会进入 `ClassResComp`。
>
> **影响范围**: 战斗中 stonecunning 的有限次数无法通过 ClassResComp 管理。
>
> **建议**: 要么在 S16 的 `collectEffects` 中增加对 `type="resource"` 的处理（写入独立的 speciesResources），要么在 S17 之后追加一个扫描 species traits 的段落。

#### 2.1.3 战斗系统生效

- **CharacterComp**: `darkvision=120`, `resistances={poison=true}`, `conditionAdvantages={poisoned=true}`, `passiveTags={}`
- **HealthComp**: HP 已包含 dwarven_toughness 加值（S5 中处理）
- **ClassResComp**: **不含** stonecunning（见上述发现）

---

### 2.2 精灵 (Elf)

#### 2.2.1 数据配置

| 字段 | 值 |
|------|-----|
| size | medium |
| speed | 6 (30ft) |
| darkvision | 60 |
| languages | Common, Elvish |
| lineageSpellAbilityOptions | INT, WIS, CHA |

**Traits (5)**:

| Trait ID | 名称 | effects | 其他字段 |
|----------|------|---------|---------|
| darkvision | 黑暗视觉 | 无 | - |
| elven_lineage | 精灵传承 | 无 | 描述性 |
| fey_ancestry | 精类血统 | `condition_advantage:charmed` | - |
| keen_senses | 敏锐感官 | 无 | `skillChoice: {count=1, options=[insight,perception,survival]}` |
| trance | 出神 | `condition_immunity:magical_sleep` + `passive:trance_long_rest_4h` | - |

**Lineages (3)**:

| Lineage ID | 特殊 Traits | levelSpells |
|------------|-------------|-------------|
| drow | `superior_darkvision` (darkvisionOverride=120) | L1: dancing_lights (cantrip), L3: faerie_fire (1st), L5: darkness (2nd) |
| high_elf | 无 | L1: prestidigitation (cantrip, swappable:wizard), L3: detect_magic (1st), L5: misty_step (2nd) |
| wood_elf | `fleet_of_foot` (speedOverride=7) | L1: druidcraft (cantrip), L3: longstrider (1st), L5: pass_without_trace (2nd) |

#### 2.2.2 BCC 流程

1. **`setSpecies("elf", "drow", nil, "INT", "perception")`**:
   - 5 个物种 traits 存入 bonuses（source="species"）
   - drow lineage 的 `superior_darkvision` trait 存入 bonuses（source="lineage"）
   - keen_senses 选择 perception -> 额外 proficiency bonus（source="keen_senses"）

2. **S7 (Speed)**: 读取 `speciesData.speed = 6`。若为 wood_elf，遍历 lineage traits 发现 `speedOverride = 7`，覆盖为 7。

3. **S14 (Darkvision)**: base = 60。若为 drow，lineage trait `darkvisionOverride = 120` > 60，覆盖为 120。
   - **S14b (lineageSpells)**: 调用 `Species.getLineageSpells("elf", "drow", charLevel)` 获取当前等级已解锁的法术列表。

4. **S16 (Effects)**:
   - `fey_ancestry.effects` -> `conditionAdvantages["charmed"] = true`
   - `trance.effects` -> `conditionImmunities["magical_sleep"] = true`, `passiveTags["trance_long_rest_4h"] = {type="passive", tag="trance_long_rest_4h"}`

5. **S10 (Skills)**: keen_senses 的技能通过 `keenSensesSkill` 参数在 `setSpecies()` 中添加为 proficiency bonus，在 S10 中被扫描到 `skillProficiencies`。

#### 2.2.3 战斗系统生效

- **CharacterComp**: `darkvision=60 (或 drow:120)`, `conditionAdvantages={charmed=true}`, `conditionImmunities={magical_sleep=true}`, `passiveTags={trance_long_rest_4h=...}`
- **toBattleTemplate**: `lineageSpells` 和 `lineageSpellAbility` 正确传递（用于血统法术的施放）
- 三个血统验证通过:
  - **Drow**: darkvision 120, dancing_lights/faerie_fire/darkness 按等级解锁
  - **High Elf**: prestidigitation(swappable)/detect_magic/misty_step
  - **Wood Elf**: speed=7, druidcraft/longstrider/pass_without_trace

---

### 2.3 半身人 (Halfling)

#### 2.3.1 数据配置

| 字段 | 值 |
|------|-----|
| size | small |
| speed | 6 (30ft) |
| darkvision | 0 |
| languages | Common, Halfling |
| lineages | 无 |

**Traits (4)**:

| Trait ID | 名称 | effects |
|----------|------|---------|
| brave | 勇气 | `condition_advantage:frightened` |
| halfling_nimbleness | 半身人灵巧 | `passive:move_through_larger` |
| lucky | 吉运 | `passive:reroll_natural_1` |
| naturally_stealthy | 天生善匿 | `passive:hide_behind_larger` |

#### 2.3.2 BCC 流程

1. **S8 (Size)**: `speciesData.size = "small"`，无 sizeChoice，直接设为 "small"。
2. **S14 (Darkvision)**: `speciesData.darkvision = 0`。
3. **S16 (Effects)**:
   - `brave` -> `conditionAdvantages["frightened"] = true`
   - `halfling_nimbleness` -> `passiveTags["move_through_larger"] = {...}`
   - `lucky` -> `passiveTags["reroll_natural_1"] = {...}`
   - `naturally_stealthy` -> `passiveTags["hide_behind_larger"] = {...}`

#### 2.3.3 战斗系统生效

- **CharacterComp**: `size="small"`, `darkvision=0`, `conditionAdvantages={frightened=true}`, `passiveTags` 包含 3 个被动标签
- 所有 4 个 traits 的 effects 正确流入 Entity。`reroll_natural_1` 是重要的战斗机制标签，战斗系统可据此在攻击/豁免检定中实现重投逻辑。

---

### 2.4 人类 (Human)

#### 2.4.1 数据配置

| 字段 | 值 |
|------|-----|
| size | medium (sizeChoice=true, 可选 small) |
| speed | 6 (30ft) |
| darkvision | 0 |
| languages | Common + 1 额外 |
| lineages | 无 |

**Traits (3)**:

| Trait ID | 名称 | effects | 其他字段 |
|----------|------|---------|---------|
| resourceful | 足智多谋 | `passive:heroic_inspiration_on_long_rest` | - |
| skilled | 技艺娴熟 | 无 | `skillChoice: {count=1}` |
| versatile | 灵活人才 | 无 | `bonusOriginFeat = true` |

#### 2.4.2 BCC 流程

1. **S8 (Size)**: `speciesData.sizeChoice = true`，使用 `self.sizeChoice` 的值（玩家选择 "medium" 或 "small"）。
2. **S16 (Effects)**:
   - `resourceful` -> `passiveTags["heroic_inspiration_on_long_rest"] = {...}`
   - `skilled` 和 `versatile` 无 effects 数组（由 `skillChoice` 和 `bonusOriginFeat` 字段驱动，在 UI/流程层处理）

3. **bonusOriginFeat**: `versatile.bonusOriginFeat = true` 意味着人类额外获得一个起源专长。这由角色创建 UI 调用 `BCC:addOriginFeat()` 处理，专长的 effects 在 `_applyFeatBonuses()` 中被添加到 bonuses，并在 S16 的 feat effects 收集循环中处理。

#### 2.4.3 战斗系统生效

- **CharacterComp**: `size` 取决于玩家选择, `darkvision=0`, `passiveTags={heroic_inspiration_on_long_rest=...}`
- 人类的额外起源专长（versatile）的 effects 会通过 S16 的 feat effects 循环正确收集。例如若选择 `tough` 专长，其 `hp_per_level` effect 会进入 passiveTags（但 HP 加值本身需要在 S5 中额外处理 -- 见后续发现）。

> **[发现] tough 专长的 HP 加值**: `tough` 专长的 effect `{category="hp", key="hp_per_level", value=2}` 存储在 `feats.lua` 中。S5 只处理了 `speciesData.traits.hpPerLevel`（矮人刚毅），但未处理来自专长的 `hp_per_level` effect。`_applyFeatBonuses()` 将其作为 category="hp" 的 bonus 存入，但 S5 的 HP 循环并未查找该类 bonus。
>
> **影响**: 选择 tough 专长的角色 HP 可能不正确（缺少 +2/level）。
>
> **建议**: 在 S5 中追加对 category="hp" bonuses 的扫描，或在 `_applyFeatBonuses` 中直接以 hpPerLevel 的形式存储。

---

## 3. 职业验证

### 3.1 战士 (Fighter)

#### 3.1.1 数据配置

| 字段 | 值 |
|------|-----|
| hitDice | d10 (fixed=6) |
| primaryAbility | STR 或 DEX |
| saveProficiencies | STR, CON |
| armorProficiencies | light, medium, heavy, shields |
| weaponProficiencies | simple, martial |
| spellcasting | nil |
| subclassLevel | 3 |

**Level Table 与 Features**:

| Lv | Features | Resource |
|----|----------|----------|
| 1 | fighting_style, second_wind | second_wind: 2 uses, short_rest |
| 2 | action_surge | action_surge: 1 use, short_rest |
| 3 | subclass | (取决于子职业) |
| 4 | ASI | - |
| 5 | extra_attack | passive:extra_attack (attacksPerAction=2) |

**fighting_style choices (4)**: defense (+1 AC), dueling (+2 damage), great_weapon (reroll 1/2), two_weapon (属性加值到副手)

#### 3.1.2 子职业验证

**Battle Master (战斗大师)** -- 非 stub:
- L3 `combat_superiority`: resource `superiority_dice`, usesMaxByLevel={[3]=4,[4]=4,[5]=4}, diceSides=8, rechargeOn=short_rest
- L3 `student_of_war`: 纯描述性，无 effects

**Champion (勇士)** -- 非 stub:
- L3 `improved_critical`: effects=[passive:improved_critical, critRange=19]
- L3 `remarkable_athlete`: effects=[passive:remarkable_athlete]

**Eldritch Knight (奥法骑士)** -- 非 stub:
- 子职业级施法：INT, 1/3 caster, L3 起可施法
- L3 `spellcasting_ek` + `weapon_bond`

**Psi Knight (灵能武士)** -- stub=true，跳过。

#### 3.1.3 BCC 流程 (Fighter L3 Battle Master)

1. **`setStartingClass("fighter")`**: 添加 STR/CON 豁免熟练到 bonuses。
2. **`setFightingStyle("defense")`**: 添加 `{category="ac", key="fighting_style_defense", value=1}` 到 bonuses。
3. **`setSubclass("fighter", "battle_master")`**: 重建 class bonuses。
4. **S5 (HP)**: L1: d10 max=10+CON, L2-3: fixed 6+CON 每级。
5. **S6 (AC)**: 装备 chain_mail (acBase=16, acMaxDex=0) + shield (acBonus=2) = 18。defense fighting_style: 遍历 bonuses 找 category="ac"，+1 = **19**。
6. **S9 (Saves)**: STR 和 CON 从 `_rebuildClassBonuses()` 中添加。
7. **S15 (Features)**: 收集 fighting_style, second_wind, action_surge + subclass features (combat_superiority, student_of_war)。
8. **S16 (Effects)**:
   - 遍历 class features: second_wind.effects -> `passiveTags["heal_self"]=...` (注意：heal_self 的 type 不是 "passive"，而是 "heal_self"。`collectEffects` 仅处理 passive type，所以 `heal_self` 和 `action_cost` 类型不会进入 passiveTags)
   - extra_attack.effects -> `passiveTags["extra_attack"] = {type="passive", tag="extra_attack", attacksPerAction=2}` (L5 时)
   - fighting_style effects: defense 的 `{type="ac_bonus"}` 和 dueling 的 `{type="damage_bonus"}` 不会被 collectEffects 收集（它们不是 passive/resistance/condition_advantage/condition_immunity 类型）。但 great_weapon 和 two_weapon 的 `{type="passive"}` 会进入 passiveTags。
   - subclass: improved_critical -> `passiveTags["improved_critical"] = {type="passive", tag="improved_critical", critRange=19}` (Champion 时)

9. **S17 (Class Resources)**:
   - L1 second_wind: usesMaxByLevel 查找 cl.level=3 -> 最近的 key [3]=2，usesMax=2。
   - L2 action_surge: usesMaxByLevel 查找 [2]=1, usesMax=1。
   - L3 battle_master combat_superiority: usesMaxByLevel [3]=4, usesMax=4, diceSides=8, rechargeOn=short_rest。

10. **S18 (Weapons)**: equipment 含 longsword (right_hand)。weapons.lua longsword: STR based, d8 slashing。attackBonus = STR mod + profBonus。

#### 3.1.4 战斗系统生效

- **CharacterComp**: `equippedWeapons=[{weaponId="longsword", attackBonus=STR+prof, damage={1,8,STR,"slashing"}, ...}]`, `features` 含完整列表
- **ClassResComp**: `resources = { second_wind: {usesLeft=2, usesMax=2, short_rest}, action_surge: {usesLeft=1, ...}, superiority_dice: {usesLeft=4, diceSides=8, ...} }`
- `comp:use("superiority_dice")` / `comp:onShortRest()` 正常工作

**Champion 验证**: improved_critical 和 remarkable_athlete 均以 passive tag 形式正确进入 CharacterComp.passiveTags。战斗系统可读取 `critRange=19` 扩展暴击范围。

---

### 3.2 法师 (Wizard)

#### 3.2.1 数据配置

| 字段 | 值 |
|------|-----|
| hitDice | d6 (fixed=4) |
| primaryAbility | INT |
| saveProficiencies | INT, WIS |
| spellcasting | INT, prepared, full caster |
| cantripsKnown | L1:3, L4:4 |
| spellSlotTable | L1:[2], L2:[3], L3:[4,2], L4:[4,3], L5:[4,3,2] |

**Features**:

| Lv | Feature | Resource |
|----|---------|----------|
| 1 | spellcasting, arcane_recovery | arcane_recovery: 1 use, long_rest |
| 3 | subclass | |
| 4 | ASI | |

#### 3.2.2 子职业验证

**Abjuration (防护师)** -- 非 stub:
- L3 `abjuration_savant`: 纯描述性
- L3 `arcane_ward`: resource `arcane_ward`, hpFormula="wizard_level * 2 + int_mod", rechargeOn=long_rest
  - **注意**: 无 usesMaxByLevel 也无 usesMax。S17 中 usesMax 计算路径: `res.usesMaxByLevel` 为 nil, `res.usesMax` 为 nil -> usesMax 为 nil -> `if usesMax and usesMax > 0` 为 false -> **不会被添加到 classResources**。

> **[发现] arcane_ward 未被收集到 classResources**: arcane_ward 的 resource 定义只有 `hpFormula`，没有 `usesMax` 或 `usesMaxByLevel`。S17 的收集逻辑要求 usesMax > 0 才添加，arcane_ward 跳过了。
>
> **影响**: arcane_ward 作为一个 HP 池资源（而非使用次数资源），无法通过 ClassResComp 管理。
>
> **建议**: 这可能是设计意图（arcane_ward 是 HP 池而非次数资源），但需要另一个机制来追踪其当前 HP。可以在 ClassResComp 中添加对 hpFormula 资源的特殊处理，或者使用独立的 WardComp。

**Divination (预言师)** -- 非 stub:
- L3 `divination_savant`: 纯描述性
- L3 `portent`: resource `portent`, usesMaxByLevel={[3]=2,[4]=2,[5]=2}, rechargeOn=long_rest
  - S17 正确收集: usesMax=2, long_rest

**Evocation (塑能师)** -- 非 stub:
- L3 `evocation_savant`: 纯描述性
- L3 `sculpt_spells`: 纯描述性，无 effects（战斗系统需通过 features 列表识别）

#### 3.2.3 BCC 流程 (Wizard L5 Divination)

1. **S5 (HP)**: L1: d6 max=6+CON, L2-5: fixed 4+CON。
2. **S13 (Spellcasting)**: casterFraction=1, totalCasterLevel=5。单施法者 -> 使用 class spellSlotTable[5] = {4,3,2}。spellcasting["wizard"] = {ability="INT", spellSaveDC=8+prof+INT_mod, spellAttackMod=prof+INT_mod}。
3. **S17 (Resources)**:
   - arcane_recovery: usesMaxByLevel[1]=1, usesMax=1, long_rest。
   - portent (subclass): usesMaxByLevel[3]=2, usesMax=2, long_rest。
4. **S19 (Spells)**: 从 `self.spellSelections["wizard"]` 收集 cantrips 和 preparedSpells。

#### 3.2.4 战斗系统生效

- **CasterResComp**: slots = {4,3,2}
- **ClassResComp**: `{ arcane_recovery: {usesLeft=1, long_rest}, portent: {usesLeft=2, long_rest} }`
- **CharacterComp**: cantrips/knownSpells 正确传递

---

### 3.3 牧师 (Cleric)

#### 3.3.1 数据配置

| 字段 | 值 |
|------|-----|
| hitDice | d8 (fixed=5) |
| primaryAbility | WIS |
| saveProficiencies | WIS, CHA |
| spellcasting | WIS, prepared, full caster |
| cantripsKnown | L1:3, L4:4 |
| spellSlotTable | 与 Wizard 相同 |

**Features**:

| Lv | Feature | Resource |
|----|---------|----------|
| 1 | spellcasting, channel_divinity | channel_divinity: L1=1, L2+=2 uses, short_rest |
| 5 | destroy_undead | passive:destroy_undead (crThreshold=0.5) |

#### 3.3.2 子职业验证

**Life Domain (生命领域)** -- 非 stub:
- bonusProficiencies: ["heavy"]
- domainSpells: {[3]=["bless","cure_wounds"], [5]=["lesser_restoration","spiritual_weapon"]}
- L3 `bonus_proficiency_heavy`: 纯描述性（实际由 bonusProficiencies 驱动，S11 处理）
- L3 `disciple_of_life`: effects=[passive:disciple_of_life, healBonusBase=2, healBonusPerSlotLevel=1]

**S11 验证**: `sub.bonusProficiencies` 正确被 S11 扫描，`armorProfs["heavy"] = true` 被设置。

**Light Domain (光明领域)** -- 非 stub:
- domainSpells: {[3]=["burning_hands","faerie_fire"], [5]=["flaming_sphere","scorching_ray"]}
- L3 `warding_flare`: resource `warding_flare`, usesMax="wis_mod_min1", rechargeOn=long_rest。effects=[reaction:impose_disadvantage_on_attacker]
- L3 `radiance_of_the_dawn`: 无 resource（使用 channel_divinity 的使用次数）。effects=[channel_divinity_option:...]

#### 3.3.3 BCC 流程 (Cleric L5 Life)

1. **S5 (HP)**: L1: d8 max=8+CON, L2-5: fixed 5+CON。
2. **S11 (Armor)**: 起始类 armorProfs: light, medium, shields。Life Domain `bonusProficiencies: ["heavy"]` -> 添加 heavy。
3. **S13 (Spellcasting)**: 与 Wizard 结构相同，使用 WIS。
4. **S17 (Resources)**:
   - channel_divinity: usesMaxByLevel 查找 cl.level=5 -> 最近 [5]=2，usesMax=2, short_rest。
   - warding_flare (Light, L3): usesMax="wis_mod_min1" -> `math.max(mods[5], 1)`, rechargeOn=long_rest。
   - disciple_of_life (Life, L3): 无 resource 定义，不会被收集到 classResources。其 effects (passive:disciple_of_life) 通过 S17 末尾的 `collectEffects(sf.effects)` 进入 passiveTags。

5. **S16 (Effects)**:
   - destroy_undead (L5): `passiveTags["destroy_undead"] = {type="passive", tag="destroy_undead", crThreshold=0.5}`

#### 3.3.4 战斗系统生效

- **ClassResComp**: `{ channel_divinity: {usesLeft=2, short_rest}, warding_flare: {usesLeft=WIS_mod_min1, long_rest} }`（Light Domain 时）
- **CharacterComp**: `passiveTags` 含 `disciple_of_life`（Life Domain 时）或 `radiance_of_the_dawn` 相关标签（Light Domain 时）
- domainSpells 由 S19b 自动合入 `preparedSpells`，标记在 `comp.alwaysPreparedSpells` 集合中（`alwaysPrepared=true`）。UI 通过该集合区分"领域法术（锁定）"与"自选法术"。

---

### 3.4 游荡者 (Rogue)

#### 3.4.1 数据配置

| 字段 | 值 |
|------|-----|
| hitDice | d8 (fixed=5) |
| primaryAbility | DEX |
| saveProficiencies | DEX, INT |
| weaponProficiencies | simple, hand_crossbow, longsword, rapier, shortsword |
| toolProficiencies | thieves_tools |
| spellcasting | nil |
| subclassLevel | 3 |
| skillChoices | count=4 (最多的职业) |

**Features**:

| Lv | Feature | Resource | Effects |
|----|---------|----------|---------|
| 1 | sneak_attack | 无 | passive:sneak_attack, extraDamageByLevel |
| 1 | thieves_cant | 无 | passive:thieves_cant |
| 1 | expertise | 无 | 由 BCC.setExpertise() 驱动 |
| 2 | cunning_action | 无 | passive:cunning_action |
| 3 | steady_aim | 无 | passive:steady_aim |
| 5 | uncanny_dodge | 无 | reaction:uncanny_dodge, halve_damage=true |

**注意**: sneak_attack 的 `extraDamageByLevel` 是一个等级到骰子的映射表 `{[1]={1,6}, [3]={2,6}, [5]={3,6}}`，存储在 effects 中。

#### 3.4.2 子职业验证

**Assassin (刺客)** -- 非 stub:
- L3 `assassinate`: effects=[passive:assassinate_advantage, passive:assassinate_auto_crit]
- L3 `assassin_proficiencies`: 纯描述性

**Arcane Trickster (诡术师)** -- 非 stub:
- 子职业级施法：INT, 1/3 caster
- spellSlotTable: {[3]={2}, [4]={3}, [5]={3}}

**Thief (盗贼)** -- 非 stub:
- L3 `fast_hands`: 纯描述性
- L3 `second_story_work`: 纯描述性

#### 3.4.3 BCC 流程 (Rogue L5 Assassin)

1. **S10 (Skills)**: 4 个 class skill choices + expertise (2 个已熟练技能双倍熟练加值)。
2. **S16 (Effects)**: `collectEffects` 扫描 class features:
   - sneak_attack: `passiveTags["sneak_attack"] = {type="passive", tag="sneak_attack", extraDamageByLevel={[1]={1,6},[3]={2,6},[5]={3,6}}}`
   - thieves_cant: `passiveTags["thieves_cant"] = ...`
   - cunning_action: `passiveTags["cunning_action"] = {type="passive", tag="cunning_action", bonusActionOptions={"dash","disengage","hide"}}`
   - steady_aim: `passiveTags["steady_aim"] = ...`
   - uncanny_dodge: type="reaction"，**不是 "passive"**，不会被 collectEffects 收集到 passiveTags。

> **[发现] uncanny_dodge 的 reaction 类型未被收集**: S16 的 `collectEffects` 只处理 type="passive"|"resistance"|"condition_advantage"|"condition_immunity"。type="reaction" 的 effects（如 uncanny_dodge、warding_flare 的 reaction effect）不会进入任何收集表。
>
> **影响**: 战斗系统无法通过 `passiveTags` 知道角色拥有 uncanny_dodge 反应能力。不过，战斗系统可以通过 `features` 列表中的 `{id="uncanny_dodge", ...}` 来识别。
>
> **建议**: 考虑在 collectEffects 中增加 `type="reaction"` 的收集（存入独立的 reactionTags），或确认战斗系统通过 features 列表判断反应能力。

3. **Assassin subclass**: `assassinate.effects` 中两个 passive -> `passiveTags["assassinate_advantage"]=...`, `passiveTags["assassinate_auto_crit"]=...`

4. **S17 (Resources)**: Rogue base 无任何 resource 定义。Assassin 也无 resource。classResources 为空。
5. **S18 (Weapons)**: 起始装备 rapier (right_hand) + shortbow。rapier: finesse -> `atkMod = max(STR, DEX)`。

#### 3.4.4 战斗系统生效

- **CharacterComp**: `passiveTags` 含 sneak_attack (带 extraDamageByLevel)、cunning_action、steady_aim、assassinate_* (刺客时)
- **ClassResComp**: 无（或为空）-- Rogue 没有有限使用次数的职业资源（sneak_attack 是每回合一次的被动能力）
- **equippedWeapons**: rapier 正确使用 finesse (max(STR,DEX))

---

## 4. 背景验证

### 4.1 结构一致性验证

所有 16 个背景结构完全一致，每个都包含：

| 字段 | 类型 | 必需 |
|------|------|------|
| id | string | Y |
| name / nameEN | string | Y |
| abilityBonuses | table {[ability]=1} 共 3 项 | Y |
| skillProficiencies | string[2] | Y |
| toolProficiency | string | Y |
| originFeat | string | Y |
| description | string | Y |

### 4.2 全量数据验证

| # | 背景 ID | 名称 | 属性加值 (各+1) | 技能熟练 | 工具熟练 | 起源专长 |
|---|---------|------|----------------|---------|---------|---------|
| 1 | acolyte | 侍僧 | INT, WIS, CHA | insight, religion | calligraphers_supplies | magic_initiate_cleric |
| 2 | artisan | 工匠 | STR, DEX, INT | investigation, persuasion | artisans_tools_choice | crafter |
| 3 | charlatan | 骗子 | DEX, CON, CHA | deception, sleight_of_hand | forgery_kit | skilled |
| 4 | criminal | 罪犯 | DEX, CON, INT | sleight_of_hand, stealth | thieves_tools | alert |
| 5 | entertainer | 艺人 | STR, DEX, CHA | acrobatics, performance | musical_instrument_choice | musician |
| 6 | farmer | 农民 | STR, CON, WIS | animal_handling, nature | carpenters_tools | tough |
| 7 | guard | 守卫 | STR, INT, WIS | athletics, perception | gaming_set_choice | alert |
| 8 | guide | 向导 | DEX, CON, WIS | stealth, survival | cartographers_tools | magic_initiate_druid |
| 9 | hermit | 隐士 | CON, WIS, CHA | medicine, religion | herbalism_kit | healer |
| 10 | merchant | 商人 | CON, INT, CHA | animal_handling, persuasion | navigators_tools | lucky |
| 11 | noble | 贵族 | STR, INT, CHA | history, persuasion | gaming_set_choice | skilled |
| 12 | sage | 智者 | CON, INT, WIS | arcana, history | calligraphers_supplies | magic_initiate_wizard |
| 13 | sailor | 水手 | STR, DEX, WIS | acrobatics, perception | navigators_tools | tavern_brawler |
| 14 | scribe | 书记员 | DEX, INT, WIS | investigation, perception | calligraphers_supplies | skilled |
| 15 | soldier | 士兵 | STR, DEX, CON | athletics, intimidation | gaming_set_choice | savage_attacker |
| 16 | wayfarer | 漂泊者 | DEX, WIS, CHA | insight, stealth | thieves_tools | lucky |

### 4.3 BCC 流程验证

**`setBackground(bgId)`** 的处理:

1. **属性加值**: 遍历 `bgData.abilityBonuses`，对每个 `{ability: +1}` 添加 `{category="ability", key=abilityIndex, value=1}` 到 bonuses。S2 中被叠加到 abilities。
2. **技能熟练**: 每个 skill 添加 `{category="proficiency", key="skill_"+skill}` 到 bonuses。S10 中被收集到 skillProficiencies。
3. **工具熟练**: 添加 `{category="proficiency", key="tool_"+tool}` 到 bonuses。
4. **起源专长**: 由 UI 层调用 `BCC:addOriginFeat(bgData.originFeat, "background")` 处理。

### 4.4 验证结果

- 所有 16 个背景的 `abilityBonuses` 恰好包含 3 个 +1 加值（总计 +3）
- 每个背景恰好包含 2 个技能熟练
- 每个背景恰好包含 1 个工具熟练
- 每个背景的 originFeat 在 feats.lua 中都有对应定义
- `backgroundBonusOverride` 机制允许玩家自定义分配（如 +2/+1 替代 3x+1）

### 4.5 起源专长交叉验证

所有背景引用的起源专长均在 feats.lua 中存在且 type="origin":

| 专长 ID | 被引用次数 | 引用的背景 |
|---------|-----------|-----------|
| alert | 2 | criminal, guard |
| crafter | 1 | artisan |
| healer | 1 | hermit |
| lucky | 2 | merchant, wayfarer |
| magic_initiate_cleric | 1 | acolyte |
| magic_initiate_druid | 1 | guide |
| magic_initiate_wizard | 1 | sage |
| musician | 1 | entertainer |
| savage_attacker | 1 | soldier |
| skilled | 3 | charlatan, noble, scribe |
| tavern_brawler | 1 | sailor |
| tough | 1 | farmer |

全部 12 个起源专长被至少一个背景引用。

---

## 5. 升级场景验证

### 5.1 L1 -> L2 (以 Fighter 为例)

**数据变化**:
- `self.classLevels[1].level`: 1 -> 2
- charLevel: 1 -> 2
- profBonus: 不变（2）

**recalculate() 影响**:
- S5 (HP): +d10(fixed=6)+CON_mod（如果选 dwarf，还 +1 dwarven_toughness）
- S15 (Features): 新增 `action_surge`
- S17 (Resources): 新增 `action_surge: {usesMax=1, short_rest}`
  - **注意**: S17 通过 `for lv = 1, cl.level do` 遍历 levelTable，所以 L1 的 features 每次都会被重新处理。second_wind 在 L2 时也会被收集（usesMaxByLevel[2]=2）。`classResources` 数组可能包含重复项。

> **[发现] classResources 可能包含重复的 resourceId**: S17 通过 `for lv = 1, cl.level do` 遍历每个等级的 features。如果同一 feature 出现在多个等级的 levelTable 中（不常见，但 second_wind 出现在 L1），每次升级后 recalculate 都会重新扫描所有等级，但由于 second_wind 只在 L1 的 levelTable 中出现，不会重复。
>
> **结论**: 当前代码无重复问题，因为每个 feature 只在一个等级的 levelTable 中列出。S17 是安全的。

### 5.2 L2 -> L3 (子职业选择)

**数据变化**:
- `self.classLevels[1].level`: 2 -> 3
- `BCC:setSubclass("fighter", "battle_master")` 被调用

**recalculate() 影响**:
- S5 (HP): 再 +6+CON
- S11 (Armor): subclass bonusProficiencies 被扫描（如 Life Domain 的 "heavy"）
- S13 (Spellcasting): 对于 1/3 caster 子职业（EK/AT），此时 casterFraction=3，totalCasterLevel = floor(3/3) = 1。spellSlots = subclass.spellSlotTable[3] = {2}。
- S15 (Features): 新增子职业 L3 features
- S17 (Resources): 新增子职业资源（如 superiority_dice, portent, warding_flare）

### 5.3 L3 -> L4 (ASI/专长)

**数据变化**:
- `self.classLevels[1].level`: 3 -> 4
- profBonus: 不变（2）
- 玩家选择 ASI (+2 STR) 或通用专长

**ASI 路径**: `BCC:setPointBuyScores` 不变，而是通过 `feats` 系统。调用 `BCC:setGeneralFeat("ability_score_improvement", {abilityBonus={STR=2}})`。

> **[发现] ASI 通过 feats 系统实现**: ability_score_improvement 在 feats.lua 中定义为 `abilityBonus = "choice_2_or_1_1"`。`_applyFeatBonuses` 中处理 `type(ab) == "table" and ab.choice` 分支。但 `"choice_2_or_1_1"` 是一个 **字符串**，不是 table，所以 `type(ab) == "table"` 为 false，不会进入任何处理分支。
>
> **实际处理方式**: ASI 的属性加值通过 `choices.abilityBonus` 传入（如 `{STR=2}`），走 `type(ab) == "table" and ab.choice` 的第一个分支。但等等 -- `"choice_2_or_1_1"` 不是 table，所以 `_applyFeatBonuses` 中 `featData.abilityBonus` 的类型判断会跳过所有分支。属性加值完全由 `choices.abilityBonus` 参数驱动。
>
> **结论**: 这是可工作的设计 -- ASI 的 `abilityBonus = "choice_2_or_1_1"` 只是元数据标记，实际加值由 `choices` 参数传入。`_applyFeatBonuses` 第一个 `if` 检查 `type(ab) == "table" and ab.choice` 不匹配字符串，跳过；第二个 `elseif type(ab) == "table" and not ab.choice` 也不匹配。choices.abilityBonus 在函数开头的独立逻辑中被处理... **实际上不是**。
>
> 重新审查代码: `_applyFeatBonuses` 中 `featData.abilityBonus` 为 "choice_2_or_1_1"(string)。两个 `type(ab) == "table"` 分支都不进入。然后看 choices 的处理 -- 代码中检查 `if type(ab) == "table" and ab.choice then ... if choices and choices.abilityBonus then`。这个分支不会进入。
>
> **这意味着 ASI 的属性加值不会被应用**，除非 UI 层通过其他方式处理。
>
> **澄清**: 仔细再读代码，`_applyFeatBonuses` 的逻辑是:
> ```lua
> if type(ab) == "table" and ab.choice then
>     if choices and choices.abilityBonus then ...
> elseif type(ab) == "table" and not ab.choice then ...
> end
> ```
> 对于 `abilityBonus = "choice_2_or_1_1"` (string), 所有分支跳过。`choices.abilityBonus` 的 `{STR=2}` 不会被处理。
>
> **这是一个 Bug**: ASI 选择的属性加值不会通过 `_applyFeatBonuses` 生效。
>
> **但**: 检查是否有其他路径。查看 `setGeneralFeat` -- 它调用 `_applyFeatBonuses(featId, "feat_asi", choices)`。如果 choices.abilityBonus 存在但 featData.abilityBonus 不是 table，加值不会被应用。
>
> **建议**: 在 `_applyFeatBonuses` 中增加对 `type(ab) == "string"` 的处理：当 abilityBonus 为特殊字符串标记时，从 choices.abilityBonus 读取实际加值。

**通用专长路径**: 若选择如 `great_weapon_master`（abilityBonus={STR=1}），这是 table 且无 choice，走第二个分支，STR+1 正确应用。

### 5.4 L4 -> L5

**数据变化**:
- `self.classLevels[1].level`: 4 -> 5
- **profBonus**: 2 -> 3（`floor((5-1)/4) + 2 = 3`）

**recalculate() 影响**:
- S4: profBonus = 3
- S5 (HP): 再 +hitDiceFixed+CON
- S6 (AC): profBonus 变化不影响 AC（除非有特殊 effects）
- S13: 法术位增长（全施法者: L5 = {4,3,2}，新增 3 环法术位）
- S15 (Features): Fighter 获得 extra_attack; Cleric 获得 destroy_undead; Rogue sneak_attack 伤害骰从 2d6 升至 3d6
- S17 (Resources):
  - stonecunning (dwarf): usesMax="proficiency_bonus" -> 从 2 升至 3
  - channel_divinity: usesMaxByLevel[5]=2 不变
  - second_wind: usesMaxByLevel[5]=2 不变（但 PB 实际应该影响，原 PHB 2024 second_wind 次数=PB。当前 usesMaxByLevel 硬编码为 2）

> **[注意] second_wind 次数 vs 熟练加值**: PHB 2024 中 Second Wind 次数等于熟练加值。当前 `usesMaxByLevel = {[1]=2,...,[5]=2}` 将 L5 硬编码为 2，但 L5 时 PB=3，应为 3 次。这可能是简化设计或需要修正。

- S18 (Weapons): 攻击加值更新，因 profBonus 从 2->3，所有武器的 attackBonus 自动重算。

---

## 6. 验证结论

### 6.1 已完全打通的流程

| 流程 | 状态 | 说明 |
|------|------|------|
| 物种 traits -> S16 resistances/conditionAdvantages/passiveTags | **通过** | 4 个物种的所有 passive/resistance/condition_advantage/condition_immunity effects 正确收集 |
| 物种 darkvision -> S14 -> CharacterComp | **通过** | 含 lineage darkvisionOverride (drow 120) |
| 物种 speed/speedOverride -> S7 | **通过** | 含 wood_elf speedOverride=7 |
| 物种 hpPerLevel -> S5 HP | **通过** | dwarven_toughness +1/level |
| 物种 lineageSpells -> S14b -> toBattleTemplate | **通过** | 3 个精灵血统的等级法术正确解锁 |
| 背景 abilityBonuses -> S2 | **通过** | 16 个背景全部 3x+1 |
| 背景 skillProficiencies -> S10 | **通过** | 16 个背景全部 2 技能 |
| 背景 originFeat -> feats.lua 交叉引用 | **通过** | 12 个专长全部存在 |
| 职业 features.resource -> S17 classResources -> ClassResComp | **通过** | second_wind, action_surge, channel_divinity, arcane_recovery, portent, superiority_dice, warding_flare |
| 职业 subclass features -> S15/S16/S17 | **通过** | 8 个非 stub 子职业全部正确收集 |
| 武器 equipment -> S18 equippedWeapons -> CharacterComp | **通过** | 含 finesse (max STR/DEX) 处理 |
| 法术 spellSelections -> S19 cantrips/preparedSpells | **通过** | |
| 施法信息 -> S13 spellcasting/spellSlots -> CasterResComp | **通过** | 含 1/3 caster 子职业 |
| Entity.fromSnapshot() 组件装配 | **通过** | 含 ClassResComp 条件创建 |
| profBonus 升级 (L4->L5) 对攻击/豁免的影响 | **通过** | S18 武器 attackBonus 正确重算 |
| 升级时 HP 累积 | **通过** | 含 max/fixed/roll 选择 |
| fighting_style AC bonus | **通过** | defense -> category="ac" -> S6 叠加 |

### 6.2 已发现的问题

| # | 严重程度 | 问题 | 位置 | 状态 | 详情 |
|---|---------|------|------|------|------|
| 1 | **Medium** | stonecunning 资源未被 S17 收集 | BCC S17 | ✅ 已修复 | S17 开头增加物种 trait resource 收集循环。 |
| 2 | **Medium** | arcane_ward HP 池资源未被收集 | BCC S17 | ✅ 已修复 | S17 条件改为 `if (usesMax and usesMax > 0) or res.hpFormula`。 |
| 3 | **Medium** | ASI (ability_score_improvement) 属性加值未生效 | BCC._applyFeatBonuses | ✅ 已修复 | `abilityBonus = "choice_2_or_1_1"` 是 string，增加 `type(ab) == "string"` 分支，从 `choices.abilityBonus` 读取实际加值。 |
| 4 | **Low** | tough 专长的 hp_per_level 未在 S5 处理 | BCC S5 | ✅ 已修复 | S5 末尾追加对 `category="hp", key="hp_per_level"` bonuses 的扫描。 |
| 5 | **Low** | reaction 类型 effects 未被收集 | BCC S16 collectEffects | ✅ 已修复 | collectEffects 增加 `type=="reaction"` 分支，写入 passiveTags。 |
| 6 | **Low** | domainSpells 未自动合入 preparedSpells | BCC S19b | ✅ 已修复 | 方案 A：S19b 自动扫描子职业 domainSpells，按职业等级解锁合入 preparedSpells（去重），并输出 `comp.alwaysPreparedSpells` 集合供 UI 区分领域法术（锁定）与自选法术。 |
| 7 | **Info** | second_wind 次数与 PB 不同步 | classes.lua | ✅ 已修复 | `usesMaxByLevel` 硬编码改为 `usesMax = "proficiency_bonus"`，由 resolveUsesMax 统一解析。 |
| 8 | **Info** | ac_bonus/damage_bonus 类型 effects 未收集 | BCC S16 | ✅ 已修复 | collectEffects 增加 ac_bonus/damage_bonus 分支，以 `"ac_bonus_"..condition` 为 key 写入 passiveTags。 |

### 6.3 后续工作建议

**已全部修复**:
- ✅ #1 stonecunning 物种资源收集
- ✅ #2 arcane_ward HP 池资源收集
- ✅ #3 ASI 属性加值：增加 `type(ab) == "string"` 分支
- ✅ #4 tough 专长 HP：S5 末尾扫描 `category="hp"` bonuses
- ✅ #5 reaction effects 收集到 passiveTags
- ✅ #7 second_wind 改为 `usesMax = "proficiency_bonus"`
- ✅ #8 ac_bonus/damage_bonus 收集到 passiveTags

- ✅ #6 domainSpells 自动合入：方案 A，S19b 自动扫描子职业 domainSpells 合入 preparedSpells

### 6.4 总体评价

本次重构在数据驱动方面取得了显著进展。S16-S19 四个新计算段将物种/职业/装备的结构化数据从分散的特殊处理统一为标准化的收集流程。特别是：

- **S18 (equippedWeapons)** 完全消除了硬编码武器伤害表，所有武器属性由 weapons.lua 驱动
- **S17 (classResources) + ClassResComp** 提供了统一的有限资源管理框架
- **S16 (resistances/passiveTags)** 为战斗系统提供了查询物种/职业被动能力的标准接口
- **Entity.fromSnapshot()** 统一了 BCC 输出到战斗 Entity 的创建路径

核心数据流（物种 -> 背景 -> 职业 -> 装备 -> BCC -> Snapshot -> Entity）已经打通。8 个发现全部修复。4 物种 x 4 职业 x 16 背景 = 256 种组合的主路径数据流验证通过。
