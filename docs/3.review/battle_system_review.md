# 战斗系统 Review 报告

> 对照策划案 `docs/2.designer/02_战斗系统.md`，逐模块审查当前代码实现状态。
>
> 审查日期: 2026-03-23

---

## 总览

| 维度 | 策划案要求 | 实现状态 | 完成度 |
|------|-----------|---------|--------|
| 核心战斗循环 | 五阶段主循环 | 完整实现 | 95% |
| 攻击/伤害流程 | 优劣势、重击、抗性/易伤 | 完整实现 | 90% |
| 法术系统 | 法术位、施法、专注、反制链 | 完整实现 | 85% |
| 移动系统 | 网格移动+借机攻击 | 完整实现 | 80% |
| 状态效果 | 14种核心状态 | 部分实现（17种，但缺核心） | 60% |
| 动作类型 | 10种标准动作 | 仅3种 | 30% |
| 战场特性 | 掩护/高度/迷雾/光照 | 数据已预留，逻辑未实现 | 10% |
| 死亡豁免 | 三成功/三失败 | 未实现 | 0% |
| 武器精通 | 8种精通效果 | 未实现 | 0% |
| 关卡系统 | 陷阱/脚本/奖励 | 未实现 | 0% |
| 角色系统 | 统一数据格式 | 双系统并存，需桥接 | 50% |

---

## 一、架构层 Review

### 1.1 五阶段主循环 — 完整实现

**策划案 §4.1**: 战斗主流程为回合制，事件驱动。

**代码** (`BattleWorld.lua`):
```
Phase 1: CommandInputPhase  — AI/玩家输入指令
Phase 2: CommandExecutePhase — 执行指令（移动/攻击/施法）
Phase 3: EventPhase          — 分发事件（伤害/死亡/移动）
Phase 4: AdjudicationPhase   — 裁决副作用（反制/借机攻击）
Phase 5: RulePhase            — 规则引擎（回合推进/状态清理）
```

**评价**: 架构设计出色，Command→Step→Context→Event 的数据流清晰，支持反应式注入（借机攻击、法术反制）。snapshot 边界模式确保了状态一致性。

**问题**: 无。

---

### 1.2 角色数据系统 — 双系统并存，需要统一

**当前存在两套角色系统**:

| 维度 | 旧系统 (`Characters.lua`) | 新系统 (`battle/data/characters.lua`) |
|------|--------------------------|--------------------------------------|
| 创建方式 | 工厂函数 `CreateWizardElven()` | 纯数据表 |
| 属性存储 | `str=8, strMod=-1` 命名字段 | `attributes={8,14,...}` 数组 |
| 豁免熟练 | `{int=true, wis=true}` 命名 | `{[4]=true, [5]=true}` 索引 |
| 法术位 | `DnD.CreateSpellSlots({...})` 封装 | 直接数组 `{4,3,3,...}` |
| 法术存储 | 完整法术对象（名称+骰子+描述） | 仅法术 ID 字符串 |
| 武器 | `weapons` 对象数组 | 扁平化 `attackBonus/damageDice` |
| 使用者 | `BattleScreen` → `BattleManager` | `PartySelectScreen`（仅展示） |

**关键断裂点**:
- `PartySelectScreen` 使用**新系统**展示角色卡片
- `BattleScreen.CreateCharacterModels()` 调用 `Chars.CreateByCharId()` — **旧系统**
- `Entity.fromTemplate()` 期望**新格式**但实际未被主流程使用
- `BattleWorld`/`BattleManager` 消费的是**旧格式**的角色数据

**建议**: 
1. 优先级 P0 — 建立 BCC→新格式 的转换器，使角色构建器的存档能进入战斗
2. 中期 — 逐步将 `BattleManager` 迁移到消费新格式 Entity，淘汰旧 `Characters.lua`

---

## 二、战场系统 Review

### 2.1 距离计算 — 曼哈顿 vs 策划案欧氏

**策划案 §3.1.2**: "射程和效果范围采用**欧氏距离**"

**代码** (`MoveStep.lua:34`):
```lua
local distance = math.abs(toX - pos.gridX) + math.abs(toY - pos.gridY)
```

**现状**: 使用**曼哈顿距离**。对角线移动消耗 2 格而非 ~1.41 格。

**影响**: 
- 对角移动成本偏高（曼哈顿=2格，欧氏≈1.41格，切比雪夫=1格）
- D&D 5e 官方可选规则是"5-10-5"对角线（第一格5尺，第二格10尺交替），但策划案明确要求欧氏
- 范围法术（如火球术 20 尺半径）在曼哈顿下会变成菱形而非圆形

**建议**: P2 — 改为欧氏距离 `math.sqrt(dx*dx + dy*dy)`，同时更新范围判定逻辑

---

### 2.2 掩护系统 — 数据预留，逻辑未实现

**策划案 §3.1.5**: 半身掩护 AC+2，3/4 掩护 AC+5，全身掩护不可被瞄准

**代码**:
- `maps.lua` 已有 `specialTiles` 数据: `{type="bush", effect="half_cover"}`, `{type="boulder", effect="three_quarter_cover"}`
- **但 AttackStep 中没有任何掩护 AC 修正逻辑**
- `AttackStep.lua` 的 AC 计算仅为: `defenderAC = defender.ac + defenderACBonus`（其中 `defenderACBonus` 来自条件修饰，不来自掩护）

**建议**: P2 — 在 AttackStep 中读取目标所在格的掩护效果，应用 AC 修正

---

### 2.3 高度系统 — 未实现

**策划案 §3.1.4**: "格子可有不同高度层级（整数×5尺）"

**代码**: `maps.lua` 中无 height 字段，`MoveStep` 无高度判定逻辑。

**建议**: P3 — 后续迭代

---

### 2.4 战争迷雾 — 未实现

**策划案 §3.1.7**: 未探索/已探索/当前视野 三级迷雾，AI 使用独立感知半径

**代码**: 无任何迷雾相关逻辑。

**建议**: P3 — 后续迭代

---

### 2.5 光照等级 — 未实现

**策划案 §3.1.6**: 明亮/昏暗/黑暗 三级光照，影响察觉检定和视野

**代码**: `maps.lua` 中格子数据无光照字段。

**建议**: P3 — 后续迭代

---

## 三、回合制战斗 Review

### 3.1 先攻系统 — 基本实现

**策划案 §3.2.1**: d20 + DEX调整值，突袭方有劣势，平局优先规则

**代码** (`TurnManager.lua`): d20 + DEX mod 实现正确。

**缺失**:
- 突袭机制（`encounters.lua` 有 `goblin_ambush` 命名但无 `surprise` 字段）
- 先攻平局处理规则（DEX 高者优先 → 玩家优先）未验证

**建议**: P2 — 添加 surprise 参数到遭遇配置，先攻平局使用 DEX 排序

---

### 3.2 动作类型 — 严重不足

**策划案 §3.2.3** 列出 10 种标准动作:

| 动作 | 策划案 | 实现状态 | 对应 Command |
|------|--------|---------|-------------|
| 攻击 (Attack) | 要求 | 已实现 | `AttackCommand` |
| 施法 (Magic) | 要求 | 已实现 | `CastSpellCommand` |
| 移动 (Move) | 要求 | 已实现 | `MoveCommand` |
| 结束回合 | 要求 | 已实现 | `EndTurnCommand` |
| 借机攻击 | 要求 | 已实现 | `OpportunityAttackCommand` |
| 法术反制 | 要求 | 已实现 | `CounterSpellCommand` |
| **疾走 (Dash)** | **要求** | **未实现** | — |
| **撤离 (Disengage)** | **要求** | **未实现** | — |
| **回避 (Dodge)** | **要求** | **未实现** | — |
| **协助 (Help)** | **要求** | **未实现** | — |
| **躲藏 (Hide)** | **要求** | **未实现** | — |
| **搜索 (Search)** | **要求** | **未实现** | — |
| **准备 (Ready)** | **要求** | **未实现** | — |
| **使用物品 (Use)** | **要求** | **未实现** | — |

**影响**: 缺少疾走/撤离/回避严重影响战术深度。例如：
- 无疾走：角色无法在紧急时翻倍移动
- 无撤离：脱离接触必然触发借机攻击，近战角色无法安全撤退
- 无回避：被集火的坦克无法主动增加防御

**建议**: P1 — 优先实现 Dash / Disengage / Dodge 三个核心战术动作

---

### 3.3 攻击判定流程 — 完整实现

**策划案 §4.3**: 选目标 → 优劣势 → d20检定 → 暴击/大失败 → AC对比 → 伤害

**代码** (`AttackStep.lua`): 
1. 构建 AttackContext
2. 通过 ConditionUtils 应用优劣势修饰
3. 优势取高/劣势取低/抵消正常
4. 自然 20 = 暴击（伤害骰翻倍），自然 1 = 大失败
5. totalAttack >= AC = 命中

**评价**: 完全符合策划案和 PHB5R 规则，实现质量高。

---

### 3.4 伤害计算 — 完整实现

**策划案 §3.2.6**: 基础伤害 → 加值 → 抗性（减半）→ 易伤（翻倍）

**代码** (`DamageStep.lua`):
- 多种伤害类型累加
- `damageMultiplier` 实现抗性（0.5x）和易伤（2.0x）
- 临时 HP 优先扣除
- 死亡检测（HP <= 0 发布 EntityDeathEvent）

**评价**: 完全符合策划案。

**缺失**: 伤害类型列表虽在 DamageStep 中支持，但**角色数据中缺少抗性/易伤声明字段**。`CharacterComp` 没有 `resistances` / `vulnerabilities` 字段。

**建议**: P2 — 在 CharacterComp 中添加抗性/易伤/免疫字段

---

### 3.5 专注系统 — 已实现

**策划案 §3.2.7**: 同时仅1个专注效果，受伤需 CON 豁免（DC=max(10, 伤害/2)），失能/死亡自动中断

**代码**: 
- `condition_templates` 中有 `concentration` 机制状态
- `ApplyConditionStep` 处理专注追踪
- `DamageStep` 中受伤发事件 → 触发专注豁免检定

**评价**: 基本实现，核心逻辑正确。

---

### 3.6 状态效果 — 数量够但缺核心

**策划案 §3.2.9** 列出 14 种 D&D 5e 核心状态:

| 状态 | 策划案 | condition_templates | 实现状态 |
|------|--------|-------------------|---------|
| 恐惧 (Frightened) | 要求 | `frightened` | 已实现 |
| 中毒 (Poisoned) | 要求 | `poisoned` | 已实现 |
| 震慑 (Stunned) | 要求 | `stunned` | 已实现 |
| 麻痹 (Paralyzed) | 要求 | `paralyzed` | 已实现 |
| 隐身 (Invisible) | 要求 | `invisible` | 已实现 |
| **目盲 (Blinded)** | **要求** | — | **未实现** |
| **魅惑 (Charmed)** | **要求** | — | **未实现** |
| **耳聋 (Deafened)** | **要求** | — | **未实现** |
| **擒抱 (Grappled)** | **要求** | — | **未实现** |
| **失能 (Incapacitated)** | **要求** | — | **未实现** |
| **倒地 (Prone)** | **要求** | — | **未实现** |
| **束缚 (Restrained)** | **要求** | — | **未实现** |
| **力竭 (Exhaustion)** | **要求** | — | **未实现** |
| **石化 (Petrified)** | **要求** | — | **未实现** |
| 昏迷 (Unconscious) | 要求 | `sleep`（部分） | 部分实现 |

**代码中额外实现的法术特定状态**: blessed, hexed, shield, mage_armor, shield_of_faith, bestow_curse, banished, spirit_guardians, vicious_mockery, ray_of_frost_slow — 这些是法术效果，不是核心状态。

**缺失分析**: 
- **目盲/倒地** 对战术影响极大（攻击优劣势），且被多种法术/能力引用
- **失能** 是多种高级状态的基础条件（震慑 = 失能+额外效果）
- **擒抱/束缚** 影响移动和攻击
- **力竭** 是长期冒险的核心机制

**建议**: P1 — 优先补全 blinded, prone, incapacitated, charmed（战斗高频使用）

---

### 3.7 死亡豁免 — 未实现

**策划案 §3.2.10**: 
- HP 降至 0 → 昏迷 → 每回合开始掷死亡豁免
- d20 >= 10 成功，< 10 失败
- 3 次成功 → 伤势稳定
- 3 次失败 → 角色死亡
- 自然 1 = 2 次失败，自然 20 = 恢复 1HP
- 剩余伤害 >= HP 上限 → 即时死亡

**代码**: 搜索 `DeathSave`/`deathSave`/`death_save` 无任何结果。当前 HP <= 0 直接发布 `EntityDeathEvent`，角色立即死亡。

**影响**: 严重偏离 D&D 规则。死亡豁免是核心戏剧性机制 — 玩家角色倒地后队友有若干回合的抢救窗口。

**建议**: P1 — 实现死亡豁免流程，修改 DamageStep 中 HP<=0 的处理

---

### 3.8 武器精通 — 未实现

**策划案 §3.2.11** 列出 8 种武器精通:

| 精通 | 效果 | 实现状态 |
|------|------|---------|
| 顺劈 Cleave | 杀死目标后对相邻敌人造成等量伤害 | 未实现 |
| 划伤 Graze | 未命中仍造成属性修正值伤害 | 未实现 |
| 迅切 Nick | 轻型双持时，附赠动作攻击不减属性修正 | 未实现 |
| 推离 Push | 命中后推开目标 10 尺 | 未实现 |
| 削弱 Sap | 命中后目标下次攻击劣势 | 未实现 |
| 缓速 Slow | 命中后目标速度 -10 尺 | 未实现 |
| 失衡 Topple | 命中后目标 CON 豁免否则倒地 | 未实现 |
| 侵扰 Vex | 命中后下次对该目标攻击有优势 | 未实现 |

**依赖**: 武器精通依赖"倒地(Prone)"等核心状态先实现。

**建议**: P2 — 在核心状态补全后实现

---

### 3.9 双持 — 未实现

**策划案 §3.2.4**: 双持轻型武器可用附赠动作攻击（不加属性修正值）

**代码**: 无双持相关逻辑。`CharacterComp` 只有单一 `attackBonus`/`damageDice`。

**建议**: P2

---

## 四、命令与步骤系统 Review

### 4.1 现有 Commands

| Command | 文件 | 功能 | 状态 |
|---------|------|------|------|
| `AttackCommand` | 攻击指令 | 武器攻击 | 正常 |
| `CastSpellCommand` | 施法指令 | 法术施放 | 正常 |
| `MoveCommand` | 移动指令 | 网格移动 | 正常 |
| `EndTurnCommand` | 结束回合 | 回合结束 | 正常 |
| `OpportunityAttackCommand` | 借机攻击 | 反应式攻击 | 正常 |
| `DeclareCommand` | 声明指令 | 法术声明（反制窗口） | 正常 |
| `CounterCommand` | 反制基类 | 反制框架 | 正常 |
| `CounterSpellCommand` | 法术反制 | 具体反制实现 | 正常 |

### 4.2 现有 Steps

| Step | 功能 | 评价 |
|------|------|------|
| `AttackStep` | 攻击判定 | 完整（优劣势/暴击/AC） |
| `DamageStep` | 伤害计算 | 完整（多类型/抗性/临时HP） |
| `MoveStep` | 移动执行 | 基本正确（距离公式需调整） |
| `ResourceConsumeStep` | 资源消耗 | 正常（动作/附赠/反应） |
| `StartTurnStep` | 回合开始 | 正常（资源重置/状态处理） |
| `EndTurnStep` | 回合结束 | 正常（状态清理） |
| `SavingThrowStep` | 豁免检定 | 正常 |
| `ApplyConditionStep` | 施加状态 | 正常（含专注追踪） |
| `HealStep` | 治疗 | 正常 |
| `RemoveConditionStep` | 移除状态 | 正常 |

**评价**: 步骤系统设计良好，每个 Step 职责清晰，通过 Context 传递数据，支持 Condition 修饰器注入。

---

## 五、数据层 Review

### 5.1 法术数据 (`spells.lua`)

**覆盖度**: 40+ 法术，涵盖:
- 戏法: fire_bolt, sacred_flame, eldritch_blast, toll_the_dead, vicious_mockery 等
- 1-5 环法术: shield, magic_missile, healing_word, bless, hex, fireball 等

**效果类型**: `spellAttack`, `savingThrow`, `autoHit`, `applyCondition`, `heal`, `removeCondition`, `aoe`, `utility`

**评价**: 数据量充足，效果类型丰富。

### 5.2 武器数据 (`weapons.lua`)

13 种武器覆盖简单/军用/远程/怪物类别，包含: dagger, quarterstaff, mace, longsword, rapier, greatsword, scimitar, light_crossbow, shortbow, hag_claws, death_glare 等。

**缺失**: 武器属性中没有 `mastery` 字段（对应武器精通）。

### 5.3 AI 策略 (`ai_strategies.lua`)

7 种策略: default, melee_charge, ranged_kite, healer_support, control_caster 等。数据驱动设计，修改策略不需要改引擎代码。

**评价**: 架构良好，优先级数组+条件检查+兜底动作的模式灵活。

**策划案差距**: 
- 缺少 BOSS 阶段性行为切换
- 缺少传奇动作支持
- 缺少威胁度评估算法

---

## 六、关卡系统 Review

### 6.1 地图数据 (`maps.lua`)

已有 3 张地图: `swamp_altar` (10x12), `training_ground` (8x8), `forest_path` (10x10)

**已支持**: 格子可通行性、地形类型（普通/困难/不可通行）、出生点、环境配置（灯光/雾效）、特殊格子（掩护标记）

**未支持**: 高度层级、光照区域、动态障碍物

### 6.2 陷阱系统 — 未实现

**策划案 §3.3.3**: 默认不可见、被动察觉/主动搜索发现、触发造成伤害/状态、盗贼工具解除

**代码**: 无任何陷阱逻辑。

### 6.3 关卡脚本 — 未实现

**策划案 §3.3.4**: 触发条件（HP阈值/全灭/回合数/区域/角色死亡/机关）→ 事件（增援/对话/地形变化/结束/行为改变）

**代码**: 无关卡脚本系统。遭遇配置仅包含双方角色列表和 `specialRules`。

### 6.4 奖励系统 — 未实现

**策划案 §3.3.5**: 经验值（逐怪物）、金币（整体+逐怪物）、物品（掉落表+概率）、逃跑折扣

**代码**: 战斗结束仅显示胜利/失败，无奖励发放。

**建议**: P3 — 关卡系统作为整体后续迭代

---

## 七、逃跑机制 — 未实现

**策划案 §4.5**: 角色移动到撤离点 → 撤离 → 全部撤离则战斗结束 → 奖励×折扣系数

**代码**: 无撤离区域概念，无逃跑命令。

**建议**: P3

---

## 八、职业覆盖

**策划案 §2.2 范围**: 战士、法师、牧师、术士、**游荡者(Rogue)**

| 职业 | 角色模板 | 模型 | 工厂函数 | 状态 |
|------|---------|------|---------|------|
| Fighter 战士 | aldric_fighter | 有 | `CreateFighterAldric()` | 完整 |
| Wizard 法师 | elven_wizard, mira_wizard | 有 | `CreateWizardElven()`, `CreateWizardMira()` | 完整 |
| Cleric 牧师 | sera_cleric | 有 | `CreateClericSera()` | 完整 |
| Warlock 术士 | kael_warlock | 有 | `CreateWarlockKael()` | 完整 |
| **Rogue 游荡者** | **无** | **无** | **无** | **未实现** |

**影响**: 游荡者的偷袭(Sneak Attack)、灵巧闪避(Evasion)等核心机制未实现。

**建议**: P2 — 添加游荡者角色模板和职业特性

---

## 九、UI/表现层 Review（简要）

**策划案 §6.2** 要求的 UI 组件:
- 先攻条 — 已实现 (`BattleUI`)
- 行动条 — 已实现
- 角色信息面板 — 已实现
- 战斗日志 — 已实现 (`BattleLogger`)
- 状态效果图标 — 部分实现
- 浮动伤害数字 — 已实现 (`FloatingText`)
- 未命中文字 — 已实现（"未命中"）

**评价**: UI 层完成度较高，核心展示都已到位。

---

## 十、优先级排序建议

### P0 — 阻塞性问题（本次需解决）

1. **角色系统桥接**: BCC v2 存档 → 新战斗数据格式 → 进入战斗
   - 创建 `BccToBattleAdapter` 转换器
   - 修改 `PartySelectScreen` 支持从存档选人
   - 修改 `BattleScreen` 接受自定义队伍

### P1 — 核心玩法缺失（下一迭代）

2. **死亡豁免**: HP<=0 不应立即死亡，实现三成功/三失败机制
3. **核心状态补全**: blinded, prone, incapacitated, charmed
4. **核心动作补全**: Dash, Disengage, Dodge

### P2 — 战术深度（后续迭代）

5. 掩护系统生效（数据已有，补逻辑）
6. 距离计算改欧氏
7. 武器精通
8. 双持
9. 突袭机制
10. 游荡者职业
11. 角色抗性/易伤/免疫字段
12. 先攻平局处理

### P3 — 系统扩展（远期）

13. 高度/迷雾/光照系统
14. 陷阱/关卡脚本/奖励
15. 逃跑机制
16. BOSS 传奇动作
17. 旧角色系统完全淘汰

---

## 附录: 文件清单

### 核心系统
- `battle/BattleWorld.lua` — 五阶段主循环
- `battle/TurnManager.lua` — 先攻/回合管理
- `battle/rule/RuleEngine.lua` — 规则引擎
- `battle/BattleBase.lua` — 常量定义
- `battle/Entity.lua` — 实体工厂

### 命令
- `battle/command/AttackCommand.lua`
- `battle/command/CastSpellCommand.lua`
- `battle/command/MoveCommand.lua`
- `battle/command/EndTurnCommand.lua`
- `battle/command/OpportunityAttackCommand.lua`
- `battle/command/DeclareCommand.lua`
- `battle/command/counter/CounterCommand.lua`
- `battle/command/counter/CounterSpellCommand.lua`

### 规则步骤
- `battle/rule/steps/AttackStep.lua`
- `battle/rule/steps/DamageStep.lua`
- `battle/rule/steps/MoveStep.lua`
- `battle/rule/steps/ResourceConsumeStep.lua`
- `battle/rule/steps/StartTurnStep.lua`
- `battle/rule/steps/EndTurnStep.lua`
- `battle/rule/steps/SavingThrowStep.lua`
- `battle/rule/steps/ApplyConditionStep.lua`
- `battle/rule/steps/HealStep.lua`
- `battle/rule/steps/RemoveConditionStep.lua`

### 数据
- `battle/data/characters.lua` — 新角色模板
- `battle/data/encounters.lua` — 遭遇配置
- `battle/data/maps.lua` — 地图数据
- `battle/data/spells.lua` — 法术数据
- `battle/data/weapons.lua` — 武器数据
- `battle/data/condition_templates.lua` — 状态模板
- `battle/data/ai_strategies.lua` — AI策略

### 组件
- `battle/components/CharacterComp.lua`
- `battle/components/HealthComp.lua`
- `battle/components/PositionComp.lua`
- `battle/components/BattleResComp.lua`
- `battle/components/CasterResComp.lua`
- `battle/components/ConditionComp.lua`
- `battle/components/AIControllerComp.lua`

### 旧系统（待淘汰）
- `Characters.lua` — 旧角色工厂
- `BattleManager.lua` — 旧战斗管理器（消费旧格式）
