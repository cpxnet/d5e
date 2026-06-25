# Review：战斗系统实现 vs 策划案

> **审阅范围**：策划案 `docs/2.designer/02_战斗系统.md`（以下简称"策划案"）与 `scripts/battle/` 全部代码（~75 文件，~10670 行）。
>
> **审阅视角**：逐章节对比策划案需求与实际代码实现，列出所有差距（未实现 / 部分实现 / 实现偏差 / BUG），按严重程度分级。
>
> **严重程度定义**：
> - **Critical**：违反核心规则，影响战斗公平性或正确性
> - **High**：策划案明确要求的系统级功能完全缺失
> - **Medium**：功能部分实现或实现与策划案存在偏差
> - **Low**：边缘功能缺失，或代码质量/架构问题
> - **Info**：已实现但有改进空间，或策划案需求超出当前范围

---

## 目录

1. [架构总览](#1-架构总览)
2. [§3.1 战场系统](#2-31-战场系统)
3. [§3.2 回合制战斗流程](#3-32-回合制战斗流程)
4. [§3.3 关卡与脚本系统](#4-33-关卡与脚本系统)
5. [§3.4 敌方 AI](#5-34-敌方-ai)
6. [§3.5 胜负判定](#6-35-胜负判定)
7. [§5 数据设计](#7-5-数据设计)
8. [§6 表现层](#8-6-表现层)
9. [汇总表](#9-汇总表)
10. [附录：代码覆盖矩阵](#10-附录代码覆盖矩阵)

---

## 1. 架构总览

### 1.1 当前架构

```
BattleWorld (5-Phase Main Loop)
  │
  ├─ Phase 1: CommandInputPhase    ← CommandInputSystem 收集命令
  ├─ Phase 2: CommandExecutePhase  ← CommandQueue 快照边界执行
  ├─ Phase 3: EventPhase           ← EventBus 缓冲派发
  ├─ Phase 4: AdjudicationPhase    ← DeclareCommand 仲裁
  ├─ Phase 5: RulePhase            ← RuleEngine 快照边界执行
  │
  ├─ TurnManager                   ← 先攻排序 + 回合推进
  ├─ EventBus                      ← 发布/订阅 + 表现层事件缓冲
  └─ Presentation                  ← AnimQueue + EventHandlers + Adapter
```

**Entity Component 体系**：

| Component | 职责 |
|-----------|------|
| CharacterComp | 六大属性、AC、速度、武器、法术、抗性、被动标签 |
| HealthComp | HP 管理、临时 HP、死亡豁免字段 |
| BattleResComp | 行动经济（动作/附赠动作/反应/移动） |
| CasterResComp | 法术位管理（9 环位） |
| ClassResComp | 职业资源（Second Wind、Channel Divinity 等） |
| ConditionComp | 状态效果容器 |
| PositionComp | 网格坐标（gridX, gridY） |
| AIControllerComp | AI 命令源 |

### 1.2 已实现的核心功能

- ✅ 5 阶段主循环 + 快照边界执行
- ✅ 先攻系统（d20 + 先攻修正，DEX 决胜）
- ✅ 攻击检定（d20 vs AC，优势/劣势，暴击/大失败）
- ✅ 伤害结算（临时 HP 吸收，抗性倍率）
- ✅ 法术系统（戏法/法术位/升环/法术攻击/豁免法术/AoE 法术）
- ✅ 状态效果系统（10 种 Condition + 兴趣位掩码修饰）
- ✅ 专注维持机制（受伤 → CON 豁免 → 集中中断）
- ✅ 反制术链（DeclareCommand 两阶段提交）
- ✅ 借机攻击（MoveEvent 订阅 + 威胁范围检测）
- ✅ AI 系统（数据驱动策略 + 条件检查器）
- ✅ 表现层（EventBus → AnimQueue → Adapter 桥接 VFX/FloatingText）
- ✅ 确定性 RNG（LCG 种子，支持回放）

---

## 2. §3.1 战场系统

### 2.1 地图与网格

策划案 §3.1.1 定义了网格地图系统。

> [发现 #1] **已实现 ✅** — 基础网格地图
>
> `maps.lua` 定义了 3 张地图（swamp_altar / forest_path / training_ground），均为 10×14 网格。每格有 terrain 类型字段。`MapDataStore.lua` 提供了内存 + clientCloud 的数据管理层。
>
> 满足策划案基础需求。

### 2.2 距离计算

策划案 §3.1.2 明确要求**欧几里得距离**：
> "距离计算使用欧几里得距离（对角线 ≈ 1.41 格）"

> [发现 #2] **Critical — 距离计算方式不一致，且与策划案不符**
>
> | 代码位置 | 使用的距离算法 | 策划案要求 |
> |---------|-------------|----------|
> | `MoveStep.lua:29` | **曼哈顿距离** `abs(dx)+abs(dy)` | 欧几里得距离 |
> | `OpportunityAttackSystem.lua:25` | **切比雪夫距离** `max(abs(dx),abs(dy))` | 欧几里得距离 |
> | `AIConditionChecker.lua:16` | **切比雪夫距离** | 欧几里得距离 |
> | `AIActionResolver.lua` | **切比雪夫距离** | 欧几里得距离 |
>
> **影响**：
> - 移动消耗偏高（曼哈顿下对角线消耗 2 格 vs 欧几里得 1.41）
> - AoO 威胁范围与移动消耗使用不同度量，导致不一致
> - AI 评估距离与实际移动消耗不匹配
>
> **建议**：统一为欧几里得距离，提供全局函数 `BattleUtils.gridDistance(ax, ay, bx, by)`。

### 2.3 地形系统

策划案 §3.1.3 要求困难地形消耗双倍移动力。

> [发现 #3] **High — 困难地形移动消耗未实现**
>
> `MoveStep.lua` 仅计算起点到终点的距离消耗，不读取地形类型。`maps.lua` 中的 `terrain` 字段（shallow, deep, bush 等）有定义但未被移动逻辑使用。
>
> `MoveContext` 有 `speedMultiplier` 字段（注释写着"困难地形 = 0.5"），但没有任何代码基于地形类型设置该值。只有 Condition 修饰路径可用。
>
> **影响**：所有地形移动代价相同，策划设计的地形战术维度完全缺失。

### 2.4 高度系统

策划案 §3.1.4 要求高度层级系统：
> "每个格子有高度值...高处攻击低处有优势（远程），低处攻击高处有劣势"

> [发现 #4] **High — 高度系统完全未实现**
>
> `PositionComp` 只有 `gridX, gridY`，没有高度字段。`maps.lua` 的地形数据没有高度信息。AttackStep 不考虑高度差。
>
> **影响**：缺少垂直战术维度，高处/低处优劣势规则无法生效。

### 2.5 掩护系统

策划案 §3.1.5 要求掩护系统（射线追踪判定半掩/四分之三掩/全掩）：
> "远程攻击需检查射线路径...半掩 AC+2，四分之三掩 AC+5"

> [发现 #5] **High — 掩护系统完全未实现**
>
> 没有任何射线追踪或掩护计算代码。`maps.lua` 中有 pillar/boulder 等可能提供掩护的地形，但没有被掩护逻辑使用。AttackContext 没有掩护相关字段。
>
> **影响**：远程攻击无遮挡，削弱了战术定位的意义。

### 2.6 照明与黑暗视觉

策划案 §3.1.6 定义了三级光照（明亮/昏暗/黑暗）及其对感知和攻击的影响。

> [发现 #6] **High — 照明系统完全未实现**
>
> `CharacterComp` 已存储 `darkvision` 字段，`maps.lua` 的 environment 块有 `lighting` 字段，但没有任何照明区域定义或运行时光照判定代码。
>
> **影响**：黑暗视觉特性无意义，昏暗/黑暗环境的攻击劣势和隐蔽检定无法生效。

### 2.7 战争迷雾

策划案 §3.1.7 要求战争迷雾系统：
> "未探索区域不可见...已探索但视线外显示地形但不显示敌人...视野内完全可见"

> [发现 #7] **High — 战争迷雾完全未实现**
>
> 没有视线计算、探索标记或可见性管理代码。所有实体位置对双方透明。
>
> **影响**：侦察、隐身、伏击等策划案定义的战术行为无法正确运作。

---

## 3. §3.2 回合制战斗流程

### 3.1 先攻系统

策划案 §3.2.1 定义了先攻规则：
> "d20 + 先攻修正值（= DEX 修正 + 特殊加成）"，"平局时 DEX 修正值高者优先"，"**玩家与怪物平局时玩家优先**"

> [发现 #8] **Medium — 先攻决胜缺少玩家优先规则**
>
> `TurnManager.lua:63-73` 的排序只使用 DEX 修正值决胜，没有实现"玩家与怪物平局时玩家优先"的规则。
>
> ```lua
> -- 当前实现（TurnManager.lua:63）
> table.sort(self.order, function(a, b)
>     if a.initiative ~= b.initiative then
>         return a.initiative > b.initiative
>     end
>     return a.dexMod > b.dexMod  -- 仅 DEX 决胜
> end)
> ```
>
> **影响**：相同先攻值和 DEX 修正值时，排序结果不确定（依赖 Lua table.sort 稳定性），可能出现怪物先于玩家行动的不公平情况。

### 3.2 伏击/突袭

策划案 §3.2.1 定义了伏击机制：
> "突袭：被突袭的一方第一轮不能行动和反应"

> [发现 #9] **High — 伏击/突袭机制未实现** ✅ 已修复
>
> `TurnManager.init()` 没有突袭参数。`encounters.lua` 没有突袭模式字段（即使 goblin_ambush 遭遇也没有）。没有"第一轮跳过行动"的逻辑。
>
> **影响**：所有战斗都是正常遭遇，无法实现策划案定义的伏击场景。
>
> **修复**：`BM.Init()` 接受 `specialRules.surprise = "player"|"enemy"`，`DnD.RollInitiative()` 支持 surprised 参数（劣势先攻骰），PHB5R 规则。

### 3.3 行动经济

策划案 §3.2.2 定义：
> "每回合：1 动作 + 1 附赠动作（如果有来源）+ 1 反应 + 移动"

> [发现 #10] **Critical — 附赠动作初始化错误** ✅ 已修复
>
> `BattleResComp.lua:19` 和 `StartTurnStep.lua:35` 都将 `bonusActionLeft` 初始化/重置为 **1**。策划案明确要求"附赠动作（如果有来源）"，即默认应为 **0**，只有特定职业特性或法术才提供附赠动作。
>
> **影响**：所有角色每回合都有一个免费附赠动作，违反 PHB 5e 核心规则。
>
> **修复**：`DnD.HasBonusActionSource()` 检查 3 种来源（角色特性、isBonusAction 法术、双持轻型武器），`StartTurn()` 中 `hasBonusAction = DnD.HasBonusActionSource(character)`。实现了完整附赠动作系统：双持攻击、灵巧动作（Dash/Disengage/Hide）、附赠动作法术。

### 3.4 标准动作

策划案 §3.2.3 定义了 8 种标准动作：
> "攻击、施法、冲刺、脱离、闪避、帮助、隐藏、搜索、准备、使用物品"

> [发现 #11] **High — 大量标准动作未实现** ✅ 部分修复（Dash/Disengage/Dodge）
>
> | 动作 | 策划案 | 实现状态 |
> |------|--------|---------|
> | 攻击 (Attack) | §3.2.3 | ✅ AttackCommand |
> | 施法 (Cast Spell) | §3.2.3 | ✅ CastSpellCommand |
> | 移动 (Move) | §3.2.3 | ✅ MoveCommand |
> | 结束回合 (End Turn) | — | ✅ EndTurnCommand |
> | **冲刺 (Dash)** | §3.2.3 | ✅ 已实现 |
> | **脱离 (Disengage)** | §3.2.3 | ✅ 已实现 |
> | **闪避 (Dodge)** | §3.2.3 | ✅ 已实现 |
> | **帮助 (Help)** | §3.2.3 | ❌ 未实现 |
> | **隐藏 (Hide)** | §3.2.3 | ❌ 未实现 |
> | **搜索 (Search)** | §3.2.3 | ❌ 未实现 |
> | **准备 (Ready)** | §3.2.3 | ❌ 未实现 |
> | **使用物品 (Use Item)** | §3.2.3 | ❌ 未实现 |
>
> **修复**：Dash（冲刺）增加 `movementLeft += speed`；Disengage（脱离）设置 `disengaged = true` 免借机攻击；Dodge（闪避）设置 `isDodging = true` 使攻击者获得劣势、角色 DEX 豁免获得优势。均消耗标准动作。灵巧动作（Cunning Action）允许盗贼用附赠动作执行 Dash/Disengage/Hide。
>
> **剩余**：Help/Hide/Search/Ready/Use Item 仍未实现，战术选择有待补充。

### 3.5 双持攻击

策划案 §3.2.4 定义了双持规则：
> "主手攻击后，可用附赠动作用副手轻型武器攻击（不加属性修正值到伤害）"

> [发现 #12] **High — 双持攻击未实现** ✅ 已修复
>
> `AttackCommand` 不区分主手/副手。没有附赠动作攻击命令。`weapons.lua` 中有 `light` 属性标记但没有被双持逻辑使用。
>
> **修复**：实现了完整 PHB5R 双持系统：主手攻击轻型武器后 `usedLightWeaponThisTurn` 追踪；`GetOffhandWeapons()` 查找不同名称的副手轻型武器；`HandleOffhandAttack()` 执行副手攻击（不加属性修正到伤害，除非为负）；消耗附赠动作。Nick 武器精通允许免费副手攻击（不消耗附赠动作）。

### 3.6 Extra Attack

策划案 §3.2.5 定义了额外攻击：
> "5 级战士/游侠等获得额外攻击，一次攻击动作可进行两次攻击"

> [发现 #13] **Medium — Extra Attack 未在攻击流程中实现** ✅ 已修复
>
> `CharacterComp` 可以存储 `passiveTags.extra_attack`（由 BCC S16 计算），但 `AttackCommand.lua` 和 `AttackStep.lua` 没有检查此标签来执行多次攻击。每次 Attack 动作只产生一次攻击检定。
>
> **修复**：`DnD.GetAttacksPerAction(character)` 检查 `extra_attack` 被动标签返回攻击次数（2 次）；`StartTurn()` 初始化 `attacksLeft`；每次武器攻击消耗 1 次 `attacksLeft`，首次攻击消耗 `hasAction`；`SelectAction` 的 attack 分支允许 `attacksLeft > 0` 时继续攻击，可在多次攻击间交替移动。仅限武器攻击（PHB5R 规则）。

### 3.7 武器精通

策划案 §3.2.11 定义了 8 种武器精通：
> "砍劈、穿刺、推挤、慢击、缴械、蓄力、连击、致命一击"

> [发现 #14] **High — 武器精通系统完全未实现** ✅ 已修复
>
> `weapons.lua` 没有 `mastery` 字段。没有任何武器精通效果代码。
>
> **修复**：为所有武器添加 `mastery` 字段（PHB5R 标准）；实现 `DnD.ApplyWeaponMastery()` 支持 8 种精通效果：Cleave（劈砍溅射邻近敌人）、Graze（未命中仍造成属性修正伤害）、Nick（免费副手攻击）、Push（推退 10 尺）、Sap（目标下次攻击劣势）、Slow（减速 10 尺）、Topple（CON 豁免否则倒地）、Vex（标记目标获得后续攻击优势）。角色需要 `weaponMasteries` 列表或 `passiveTags["weapon_mastery"]` 才能触发。`DnD.ApplyGraze()` 在未命中时自动检查。

### 3.8 死亡豁免

策划案 §3.2.10 定义了死亡豁免规则：
> "HP 降到 0 时不立即死亡...每回合投 d20：≥10 成功...3 次成功则稳定，3 次失败则死亡"

> [发现 #15] **Critical — 死亡豁免系统未实现，HP≤0 即刻死亡** ✅ 已修复
>
> `HealthComp` 有 `deathSaveSuccesses` 和 `deathSaveFailures` 字段，但从未被任何代码读写。没有 `DeathSaveStep`。没有"濒死 → 稳定/死亡"的状态机。
>
> **修复**：`DnD.ApplyDamage()` 返回 `"alive"|"dying"|"dead"` 三态；玩家角色 HP≤0 进入濒死（`dying=true`），怪物直接死亡；`DnD.DeathSavingThrow()` 实现完整死亡豁免（DC 10，d20；nat 1 = 2 次失败；nat 20 = 恢复 1 HP 站起；3 成功 = 稳定；3 失败 = 死亡）；`DnD.ApplyDamageWhileDying()` 处理濒死角色受到的额外伤害（近战暴击 = 2 次失败，任何伤害 = 1 次失败）；`DnD.HealDying()` 治疗拉起濒死队友。回合开始时自动投死亡豁免。

### 3.9 专注维持

> [发现 #16] **Medium — 专注系统已实现但 DamageStep 未触发专注检定**
>
> `ConcentrationCondition.lua` 正确实现了专注检定逻辑：修饰 DamageContext 时向 `ctx._concentrationChecks` 插入检定数据。但 `DamageStep.lua` 在 `execute()` 结束后调用 `engine:flushScheduled(ctx)` 时，**并未读取 `ctx._concentrationChecks` 来 schedule SavingThrowStep**。
>
> ConcentrationCondition 的 `modify()` 正确地往 ctx 上挂了数据，但 DamageStep 的 `flushScheduled` 只处理通过 `ctx:schedule()` 添加的 step。Concentration 的 modify 没有调用 `ctx:schedule()`，而是写入了自定义字段 `_concentrationChecks`。
>
> **影响**：施法者受伤时不会触发专注检定，集中维持法术永远不会因受伤而中断。

### 3.10 反制术

策划案 §3.2.12 定义了反制术规则：
> "目标进行 CON 豁免，失败则法术被反制"

> [发现 #17] **Critical — 反制术自动成功，无需豁免** ✅ 已修复
>
> 策划案要求目标进行 CON 豁免，失败才被反制。当前实现直接将目标法术标记为 REJECTED，没有任何豁免检定。
>
> **修复**：反制术触发时，被反制的施法者进行 CON 豁免，DC = 10 + 反制术使用的法术位等级（PHB5R 规则）。豁免成功则法术正常释放，失败则法术被反制（REJECTED）。战斗日志显示豁免检定结果。

### 3.11 每回合法术限制

策划案 §3.2.7 定义：
> "一个回合内最多使用一个需要法术位的法术"

> [发现 #18] **Medium — 每回合法术位使用限制未实现**
>
> `CastSpellCommand` 和 `BattleResComp` 没有跟踪本回合是否已消耗法术位。理论上一个回合可以用动作施放一个法术位法术，再用附赠动作施放另一个法术位法术。
>
> **影响**：法术使用节奏比策划预期更快，尤其在附赠动作也被错误初始化为 1 的情况下（见发现 #10），组合效果更明显。

---

## 4. §3.3 关卡与脚本系统

策划案 §3.3 定义了完整的关卡系统：
> "关卡触发器...陷阱...可破坏地形...环境效果脚本...自定义胜利/失败条件"

> [发现 #19] **High — 关卡脚本系统完全未实现**
>
> 没有触发器（Trigger）、陷阱（Trap）、可互动物件、环境效果脚本等任何代码。`encounters.lua` 的 `specialRules` 仅有一个巫婆集团的 coven 相关字段，不是通用脚本系统。
>
> **影响**：所有战斗都是开阔地形上的正面对决，无法实现策划案描述的"解救人质"、"护送 NPC"、"守住阵地"等多样化目标。

---

## 5. §3.4 敌方 AI

### 5.1 AI 架构

策划案 §3.4.1 定义：
> "状态机 + 行为树混合架构"

> [发现 #20] **Medium — AI 使用优先级列表，非状态机 + 行为树**
>
> 当前 AI 架构：
> ```
> AIControllerComp
>   → 加载 ai_strategies[strategyId]
>   → AIEvaluator.evaluate()
>     → 遍历 priorities[]，第一个条件全部满足的 action 被执行
>   → AIActionResolver 将 action 转为 Command
> ```
>
> 这是一个**带条件的优先级列表**（Priority List），不是策划案要求的状态机 + 行为树。没有状态转换（如 patrol → engage → retreat），没有行为树节点（Sequence / Selector / Decorator）。
>
> **当前方案的优点**：数据驱动，易于调试和扩展。7 个策略定义覆盖了当前所有怪物类型。
>
> **当前方案的缺点**：无法表达复杂的多阶段行为（如"第一轮隐身 → 第二轮偷袭 → 被发现后撤退"需要拆分为多个独立条件检查，缺乏显式状态记忆）。
>
> **影响**：对于当前的 3 个遭遇（巫婆集团、近战测试、地精伏击），优先级列表足够。但随着遭遇复杂度增长，可能需要演进。

### 5.2 AI 移动

> [发现 #21] **Medium — AI 移动无寻路算法**
>
> `AIActionResolver.lua` 的 `calcMoveToward` / `calcMoveAway` / `calcMoveToRange` 使用简单的线性逼近（每次移动 1 格向目标方向），没有 A* 或其他寻路算法。不检查地形可通行性。
>
> **影响**：AI 可能穿越不可通行地形或选择次优路径。在当前无障碍物阻挡的地图上问题不明显，但有障碍物时会暴露。

### 5.3 AI 功能缺失

> [发现 #22] **Low — AI 策略中的 bonusAction 和部分 reaction 未被执行**
>
> `ai_strategies.lua` 中地精策略定义了 `bonusAction: { type = "disengage" }`，地精弓手也有类似定义，但 `AIEvaluator.lua` 和 `AIActionResolver.lua` 没有处理 `bonusAction` 字段的代码。同理，地精头目的 `redirect_attack` reaction 依赖不存在的 `has_feature` 条件检查器和 `redirect_attack` 动作类型。
>
> **影响**：地精的"灵巧脱身"（Nimble Escape）核心特性无法生效，AI 策略数据与执行引擎不匹配。

---

## 6. §3.5 胜负判定

策划案 §3.5 定义了多种胜负条件：
> "歼灭模式、目标模式（护送/解救/占领）、逃跑"

> [发现 #23] **Medium — 仅实现歼灭模式**
>
> `BattleWorld._checkBattleEnd()` 只检查 `turnManager:isTeamDefeated()`（某队全部死亡）。没有自定义胜利条件、目标检查或逃跑区域。
>
> `maps.lua` 没有逃跑区域（escape zone）定义。`encounters.lua` 没有胜利条件字段。
>
> **影响**：只能进行"全灭对方"的战斗，无法实现策划案描述的多样化胜负条件。

---

## 7. §5 数据设计

### 7.1 角色数据

> [发现 #24] **Info — 角色等级超出策划案范围**
>
> 策划案 §1 明确范围为"等级 1-5"，但 `characters.lua` 中有 3 个 9 级角色（elven_wizard, kael_warlock, sera_cleric），使用了 4-5 环法术（banishment, hold_monster, mass_cure_wounds）。
>
> **影响**：不影响正确性，但高等级法术（4 环+）的平衡性未经验证。建议聚焦 1-5 级，高等级数据标记为 WIP。

### 7.2 武器数据

> [发现 #25] **Medium — 武器数据不完整**
>
> `weapons.lua` 定义了 12 种武器，但：
> - 缺少 `reach` 字段（长柄武器应有 2 格攻击范围）
> - 缺少 `mastery` 字段（策划案 §3.2.11）
> - 只有 shortbow 定义了 `normalRange/maxRange`，其他远程武器没有
> - 缺少部分 PHB 基础武器（长弓、重弩、战锤等）
>
> **影响**：远程武器的射程判定不完整，长柄武器的触及范围无法正确计算 AoO。

### 7.3 法术数据

> [发现 #26] **Low — 法术数据包含超范围内容**
>
> `spells.lua` 包含 7 环法术 `plane_shift`、5 环 `hold_monster` 和 `mass_cure_wounds`，超出 1-5 级角色的范围。
>
> 不影响功能，但增加了不必要的数据维护负担。

### 7.4 状态效果

> [发现 #27] **High — 状态效果覆盖不足**
>
> 策划案 §5.5 定义了 14 种状态效果。当前 `ConditionRegistry` 注册了 10 种：
>
> | 状态 | 策划案 | 实现状态 |
> |------|--------|---------|
> | 恐惧 (Frightened) | ✅ | ✅ |
> | 中毒 (Poisoned) | ✅ | ✅ |
> | 震慑 (Stunned) | ✅ | ✅ |
> | 麻痹 (Paralyzed) | ✅ | ✅ |
> | 隐身 (Invisible) | ✅ | ✅ |
> | 祝福 (Blessed) | ✅ | ✅ |
> | 妖术 (Hexed) | ✅ | ✅ |
> | 护盾 (Shield) | ✅ | ✅ |
> | 法师护甲 (Mage Armor) | ✅ | ✅ |
> | 专注 (Concentration) | ✅ | ✅ |
> | **目盲 (Blinded)** | ✅ | ❌ |
> | **魅惑 (Charmed)** | ✅ | ❌ |
> | **擒抱 (Grappled)** | ✅ | ❌ |
> | **失能 (Incapacitated)** | ✅ | ❌ |
> | **倒地 (Prone)** | ✅ | ❌ |
> | **耳聋 (Deafened)** | ✅ | ❌ |
> | **束缚 (Restrained)** | ✅ | ❌ |
> | **力竭 (Exhaustion)** | ✅ | ❌ |
> | **石化 (Petrified)** | ✅ | ❌ |
> | **昏迷 (Unconscious)** | ✅ | ❌ |
>
> 注：`condition_templates.lua` 有更多模板元数据（banished, spirit_guardians, bestow_curse, vicious_mockery, ray_of_frost_slow, sleep），但对应的 Condition 实现文件中只有上述 10 个被注册。
>
> **影响**：
> - 缺少 Unconscious 状态直接影响死亡豁免系统（HP=0 应进入昏迷而非死亡）
> - 缺少 Blinded 影响攻击优劣势判定
> - 缺少 Prone 影响近战/远程攻击判定
> - 缺少 Restrained/Grappled 影响移动限制

### 7.5 Condition 实现细节

> [发现 #28] **Low — Blessed 和 Hexed 使用固定数值代替骰子**
>
> - `BlessedCondition.lua:28`: 祝福加值固定 +2（应为 1d4，期望值 2.5）
> - `HexedCondition.lua:31`: Hex 额外伤害固定 +3（应为 1d6，期望值 3.5）
>
> 代码注释说明了这是"简化实现"。
>
> **影响**：轻微降低了这两个法术的价值（+2 < 2.5 平均值，+3 < 3.5 平均值），且消除了随机性。

---

## 8. §6 表现层

### 8.1 表现层架构

> [发现 #29] **已实现 ✅** — 表现层架构良好
>
> `Presentation.lua` + `EventHandlers.lua` + `AnimQueue.lua` 构成完整的"逻辑-表现分离"架构：
>
> - EventBus 的 `needsPresentation` 标记驱动世界暂停
> - EventHandlers 将事件映射为 AnimQueue 条目
> - Adapter 模式桥接到具体 VFX/FloatingText 实现
> - 支持快进模式（`skipAnimations = true`）
> - AnimQueue.clear() 触发所有 onComplete 回调保持状态一致
>
> 这是整个战斗系统中设计最完善的部分。

> [发现 #30] **Low — 部分事件缺少表现层处理**
>
> EventHandlers 处理了 13 种事件类型（AttackResult, Damage, EntityDeath, Move, SpellCast, SpellUtility, Heal, ConditionApplied, ConditionRemoved, SavingThrow, TurnStart, OpportunityAttack, DeclareRejected），覆盖了当前所有已实现的功能。
>
> 缺少的表现（对应未实现的功能）：死亡豁免投掷、脱离/闪避动作反馈。

### 8.2 §6.1 3D 战斗表演

#### 8.2.1 角色表现（§6.1.1）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 3D微缩模型风格，无骨骼动画 | ✅ 已实现 | `BattleScreen.lua:108-370` | 8 种角色模型工厂，用基础形状拼装微缩模型 |
| 选中：底部光圈高亮 | ⚠️ 部分 | `BattleGrid.lua:1042-1048` | 有格子高亮（黄色 ShowSelectedTile），但非角色底部光圈效果 |
| 队伍指示器 | ✅ 已实现 | `BattleScreen.lua:100-112` | AddTeamIndicator 蓝/红底部圆盘 |

#### 8.2.2 移动表演（§6.1.2）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 格子间跳跃移动（玩具拿起放下感） | ✅ 已实现 | `BattleVFX.lua:118-178` | 每格抛物线跳跃，jumpHeight=0.4m |
| 困难地形跳跃节奏放慢 | ❌ 未实现 | `BattleVFX.lua:130` | stepDuration 固定 0.15s，不检查地形类型 |

#### 8.2.3 攻击表演（§6.1.3）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 头顶飘字显示能力名称 | ✅ 已实现 | `FloatingText.lua:56-80` | FT.ShowLabel |
| 近战：向后蓄力 → 前冲撞击 | ⚠️ 部分 | `BattleVFX.lua:181-238` | 有前冲回弹，但缺少向后蓄力阶段（策划案要求"向后微移约0.3格"） |
| 远程：发射弹丸 | ✅ 已实现 | `BattleVFX.lua:240-293` | AnimateProjectile 弧线弹丸 |
| Miss 飘字 | ✅ 已实现 | `FloatingText.lua` | FT.ShowMiss |

#### 8.2.4 受击表演（§6.1.4）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 震动（受击反方向偏移回弹） | ✅ 已实现 | `BattleVFX.lua:393-455` | 随机方向 shakeAmplitude=0.08 |
| 闪白（约0.15秒） | ✅ 已实现 | `BattleVFX.lua:410` | HDR 白色 emissive Color(3,3,3) |
| 飘字显示伤害数字 | ✅ 已实现 | `FloatingText.lua:84-118` | FT.ShowDamage |
| 多段伤害错开时间和位置 | ✅ 已实现 | `FloatingText.lua:100-101` | index 控制水平偏移 ±0.3m + 延迟 0.15s |
| 伤害类型颜色区分（11种） | ⚠️ 部分 | `FloatingText.lua:91-96` | 仅覆盖 6/11 种 |
| 重击伤害放大+特效 | ❌ 未实现 | — | 无 crit 专属视觉效果 |
| 治疗绿色数字 | ✅ 已实现 | `FloatingText.lua:120+` | FT.ShowHeal |

> [发现 #34] **Medium — 飘字伤害类型颜色不完整** ✅ 已修复
>
> 策划案 §6.1.4 定义了 11 种伤害类型颜色，原实现仅覆盖 6 种。
>
> **修复**：补全全部 11 种 PHB5R 伤害类型颜色：挥砍/穿刺/钝击 (240,240,240 白色)、火焰 (255,120,30)、寒冷 (130,220,255)、闪电 (255,255,80 亮黄色，原为蓝色已修正)、雷鸣 (160,80,220 紫色)、毒素 (80,200,60 绿色)、酸液 (180,220,40 黄绿色)、黯蚀 (150,50,200)、光耀 (255,215,60 金色)、力场 (120,200,255)、心灵 (200,100,255)。

> [发现 #35] **Low — 重击无专属视觉反馈**
>
> 策划案 §6.1.4 要求"重击伤害数字放大且加特效"，当前 `FT.ShowDamage` 和 `VFX.AnimateDamage` 均不区分暴击与普通命中。
>
> **修复**：为 FT.ShowDamage 增加 isCritical 参数，暴击时 fontSize 放大（如 28→36）并改为金色。

#### 8.2.5 死亡表演（§6.1.5）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 微缩模型倒下（侧翻倒地） | ❌ 偏差 | `BattleVFX.lua:550-590` | 实现为下沉+缩小，非侧翻 |
| 怪物死亡后模型淡出消失 | ❌ 偏差 | `BattleVFX.lua:582` | 所有角色统一隐藏到 y=-10 |
| 玩家角色保留倒地模型 | ❌ 未实现 | — | 玩家/敌人死亡处理相同 |

> [发现 #36] **Low — 死亡表演与策划案不符**
>
> 策划案 §6.1.5 要求：①模型侧翻倒地 ②怪物淡出消失 ③玩家角色保留倒地状态。当前 `VFX.AnimateDeath` 对所有角色统一做下沉+缩小+隐藏到 y=-10 处理。
>
> **修复**：区分 player/enemy，怪物用 AnimateFade 淡出，玩家角色旋转 90° 侧翻后保留。

### 8.3 §6.2 UI 界面设计

#### 8.3.1 行动序列条（§6.2.1）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 固定 N 个头像位（默认 7） | ❌ 偏差 | `BattleUI.lua:525-545` | 显示全部参战角色名称，flexWrap 换行 |
| 圆形/方形裁切头像 | ❌ 未实现 | — | 仅文字名称，无头像图片 |
| 蓝色/红色边框区分阵营 | ✅ 近似 | `BattleUI.lua:539-544` | 用背景色区分（蓝/红），当前角色有绿/红边框 |
| 当前角色始终在最左 | ❌ 未实现 | — | 按先攻固定顺序排列 |
| 回合切换时左移动画 | ❌ 未实现 | — | 无动画，直接刷新 |
| 悬停显示名/HP/状态 | ❌ 未实现 | — | 需要点击查看，无 hover Tooltip |

> [发现 #37] **Medium — 行动序列条与策划案差距较大**
>
> 策划案 §6.2.1 设计了带头像的固定 N 槽行动条，支持当前角色始终在最左、回合切换左移动画、悬停预览。当前实现为简单的文字名称列表，无头像、无固定槽数、无动画。
>
> 这是 UI 中视觉差距最大的部分之一，建议中期重构。

#### 8.3.2 游戏菜单（§6.2.2）

> [发现 #38] **Medium — 游戏菜单完全缺失**
>
> 策划案 §6.2.2 要求右上角有 ☰ 菜单按钮，点击打开浮层包含：保存游戏、读取存档、设置、退出游戏。
>
> 当前 `BattleUI.lua` 中完全没有游戏菜单相关代码。这影响玩家在战斗中保存/退出的能力。

#### 8.3.3 角色信息面板（§6.2.3）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 角色头像 | ❌ 未实现 | — | 无头像图片 |
| HP条（绿→黄→红） | ✅ 已实现 | `BattleUI.lua:491-500` | ProgressBar 变色正确 |
| 临时HP叠加条（灰蓝色） | ❌ 未实现 | `BattleUI.lua:506` | 临时HP仅作为文字显示在 AC 行 |
| AC 数值 | ✅ 已实现 | `BattleUI.lua:504` | 含结界/临时HP附加信息 |
| 移动力剩余 | ✅ 已实现 | `BattleUI.lua:519-524` | 在 resourcePanel_ 而非 portraitPanel_ |
| 状态图标+悬停详情 | ✅ 已实现 | `BattleUI.lua:557-588` | Chip + Tooltip，含持续时间/来源/专注标记 |
| 多角色竖排简化信息栏 | ❌ 未实现 | — | 仅显示当前查看的单个角色 |
| 当前角色放大高亮 | ❌ 未实现 | — | 无多角色对比视图 |

> [发现 #39] **Medium — 角色面板缺少多角色同屏显示**
>
> 策划案 §6.2.3 要求："战斗中队伍内多角色时，左下区域显示**所有玩家角色**的简化信息栏（竖向排列），当前回合角色的信息面板放大高亮。"
>
> 当前实现一次只显示一个角色的信息，需要点击行动条或地图上的角色才能切换查看。缺少全队状态一览能力，影响玩家的全局战况判断。

#### 8.3.4 战斗操作栏（§6.2.4）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 四区布局 [武器切换\|动作\|附赠\|结束回合] | ❌ 偏差 | `BattleUI.lua:280-310` | 实际为 [角色肖像\|资源\|分栏滚动\|法术位+状态] |
| 武器切换区（主/副手图标+切换按钮） | ❌ 未实现 | — | 无武器切换功能 |
| 攻击按钮 | ✅ 近似 | `BattleUI.lua:695-720` | 武器直接列在独立栏中 |
| 法术按钮（二级菜单按环阶分组） | ✅ 已实现 | `BattleUI.lua:735-792` | 按环级分栏展示，有法术位计数 |
| 职业能力子菜单 | ❌ 未实现 | — | 无职业能力系统 |
| 疾走 (Dash) | ✅ 已实现 | `BattleManager.lua:2530` | GetAvailableActions 包含 dash |
| 推 (Shove) | ❌ 未实现 | — | |
| 操作 (Interact) | ❌ 未实现 | — | |
| 撤离 (Disengage) | ✅ 已实现 | `BattleManager.lua` | GetAvailableActions 包含 disengage，设置 disengaged=true |
| 回避 (Dodge) | ✅ 已实现 | `BattleManager.lua` | GetAvailableActions 包含 dodge，设置 isDodging=true |
| 协助 (Help) | ❌ 未实现 | — | |
| 躲藏 (Hide) | ❌ 未实现 | — | |
| 搜索 (Search) | ❌ 未实现 | — | |
| 准备 (Ready) | ❌ 未实现 | — | |
| 使用物品 | ❌ 未实现 | — | |
| 动作/附赠分区显示 | ❌ 未实现 | `BattleUI.lua:755` | 附赠动作法术混在普通法术栏中，仅标 [附赠] |
| 动作点 ●○ 指示器 | ❌ 偏差 | `BattleUI.lua:511-518` | resourcePanel_ 用文字 "● 行动" 代替图形化点数 |
| 附赠动作 ▲△ 指示器 | ❌ 偏差 | 同上 | 用文字 "● 附赠" 代替三角图形 |
| 结束回合确认（有未用资源时） | ❌ 未实现 | — | 直接结束，无确认提示 |
| 不可用动作置灰 | ⚠️ 部分 | `BattleUI.lua:758` | 法术位不足时 disabled=true，但无条件不满足的置灰说明 |

> [发现 #40] **High — 操作栏布局与策划案差距显著**
>
> 策划案 §6.2.4 定义了明确的四区水平布局（武器切换 | 动作区域 | 附赠动作区域 | 结束回合），而当前实现为混合分栏式滚动布局。核心差距：
>
> 1. **无武器切换区**：策划案要求主/副手图标 + 切换按钮，用于无消耗切换两套武器
> 2. **动作/附赠未分区**：附赠动作法术混在同一栏中仅标 `[附赠]`，玩家难以区分
> 3. **7 种标准动作按钮缺失**：推/操作/协助/躲藏/搜索/准备/使用物品（撤离/回避已实现）
> 4. **无图形化资源指示器**：缺少 ●○ 动作点和 ▲△ 附赠动作点的视觉设计
> 5. **结束回合无确认**：未使用的动作/移动力不会弹出确认提示
>
> 注：撤离/回避/冲刺的命令层已实现（发现 #11 已部分修复），但 UI 层尚未为这些动作提供正确的分区显示。

> [发现 #40a] **Info — 发现 #11 修正：Dash/Disengage/Dodge 已实现**
>
> 原发现 #11 称"8 种标准动作未实现（冲刺/脱离/闪避等）"。经后续实现，已完成 3 种：
> - **Dash（冲刺）**：`GetAvailableActions` 包含 `{id = "dash"}`，增加移动力
> - **Disengage（撤离）**：设置 `disengaged=true`，免借机攻击
> - **Dodge（回避）**：设置 `isDodging=true`，攻击者劣势 + DEX 豁免优势
>
> 修正为：**5 种标准动作未实现**（协助/躲藏/搜索/准备/推）。另有操作(Interact)和使用物品为非战斗动作。

#### 8.3.5 战斗日志（§6.2.5）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 可展开/收起 | ✅ 已实现 | `BattleUI.lua:320-380` | 右侧抽屉 + LOG 按钮 |
| 滚动显示 | ✅ 已实现 | `BattleUI.lua:358` | ScrollView |
| 不同事件颜色区分 | ❌ 未实现 | `BattleUI.lua:602` | 所有条目统一 C.TEXT_DIM 颜色 |
| 可回顾 | ✅ 已实现 | — | 保留最近 80 条 |

> [发现 #41] **Low — 战斗日志无颜色区分**
>
> 策划案 §6.2.5 要求"不同事件类型用不同颜色区分"，当前 `BattleUI.RefreshCombatLog()` 所有条目统一使用 `C.TEXT_DIM` 灰色。
>
> **建议**：BM.onCombatLog 回调可传入事件类型标记，日志条目据此着色（攻击=白, 伤害=红, 治疗=绿, 法术=紫, 系统=灰）。

#### 8.3.6 战斗结算框（§6.2.6）

> [发现 #42] **Medium — 战斗结算极度简化**
>
> 策划案 §6.2.6 设计了包含 XP、金币、物品、角色经验进度、升级提示的完整结算界面。
>
> 当前 `BattleUI.ShowResult()` 仅显示"胜利!"或"战败"文字 + "Return to Hub" 按钮，无任何奖励/经验信息。
>
> | 策划案要素 | 实现状态 |
> |-----------|---------|
> | 获得经验值 | ❌ |
> | 获得金币 | ❌ |
> | 获得物品列表 | ❌ |
> | 角色 XP 进度条 | ❌ |
> | 升级提示 | ❌ |
>
> 这与经验值/战利品系统的缺失（命令层也无对应实现）一致。

#### 8.3.7 目标选择流程（§6.2.7）

| 策划案要求 | 实现状态 | 代码位置 | 说明 |
|-----------|---------|---------|------|
| 合法目标高亮 | ✅ 已实现 | `BattleGrid.lua:907-928` | 红色/绿色格子高亮 |
| 悬停呼吸高亮效果 | ❌ 未实现 | — | 无悬停交互 |
| 左键点击确认 | ✅ 已实现 | `BattleScreen.lua:548-567` | OnMouseUp 处理 |
| 右键/ESC 取消 | ❌ 偏差 | `BattleUI.lua:817-820` | 仅 UI 按钮"取消"，无右键/ESC 快捷键 |
| 多目标选择（0/N 计数器） | ❌ 未实现 | — | 仅支持单目标 |
| 区域目标预览 | ✅ 已实现 | `BattleScreen.lua:468-498` | UpdateAoEPreview 跟随鼠标 |
| 预估伤害/效果提示 | ❌ 未实现 | — | — |

> [发现 #43] **Medium — 目标选择缺少键鼠快捷操作** ✅ 部分修复（右键/ESC 取消）
>
> 策划案 §6.2.7 定义了完整的目标选择交互流程：右键/ESC 取消、悬停呼吸高亮、多目标序号标记。当前仅实现了基础的左键点击+UI按钮取消。
>
> **修复**：`BattleScreen.OnMouseUp` 中右键（`MOUSEB_RIGHT`）调用 `BM.CancelAction()` 取消当前操作；`BattleScreen.Update` 中 ESC 键（`KEY_ESCAPE`）同样取消。
>
> **剩余**：悬停呼吸高亮、多目标序号标记、预估伤害提示仍未实现。

### 8.4 UI 整体差距汇总

| 维度 | 策划案完整度 | 当前实现度 | 差距等级 |
|------|------------|-----------|---------|
| 3D 表演（移动/攻击/受击） | 详细 | ~70% | 中 |
| 行动序列条 | 详细（头像+动画） | ~30%（文字列表） | 高 |
| 游戏菜单 | 简单 | 0% | 高 |
| 角色信息面板 | 详细（多角色） | ~50%（单角色） | 中 |
| 战斗操作栏 | 非常详细（四区布局） | ~35%（混合分栏） | 高 |
| 战斗日志 | 简单 | ~80% | 低 |
| 战斗结算 | 详细（XP/物品） | ~10%（仅文字） | 高 |
| 目标选择 | 详细（三种模式） | ~40%（基础单目标+AoE） | 中 |

---

## 9. 汇总表

### 按严重程度排序

| # | 严重程度 | 问题 | 策划案章节 | 代码位置 |
|---|---------|------|----------|---------|
| 15 | **Critical** | ~~HP≤0 即刻死亡，无死亡豁免~~ ✅ 已修复 | §3.2.10 | `DnDRules.lua` |
| 10 | **Critical** | ~~bonusActionLeft 初始化为 1（应为 0）~~ ✅ 已修复 | §3.2.2 | `DnDRules.lua` |
| 17 | **Critical** | ~~反制术自动成功，无豁免检定~~ ✅ 已修复 | §3.2.12 | `BattleManager.lua` |
| 2 | **Critical** | 距离计算不一致且与策划案不符 | §3.1.2 | `MoveStep.lua:29`, `OAS.lua:25` |
| 3 | **High** | 困难地形移动消耗未实现 | §3.1.3 | `MoveStep.lua` |
| 4 | **High** | 高度系统未实现 | §3.1.4 | `PositionComp.lua` |
| 5 | **High** | 掩护系统未实现 | §3.1.5 | — |
| 6 | **High** | 照明系统未实现 | §3.1.6 | — |
| 7 | **High** | 战争迷雾未实现 | §3.1.7 | — |
| 9 | **High** | ~~伏击/突袭机制未实现~~ ✅ 已修复 | §3.2.1 | `DnDRules.lua`, `BattleManager.lua` |
| 11 | **High** | ~~标准动作未实现~~ ✅ 部分修复（Dash/Disengage/Dodge） | §3.2.3 | `BattleManager.lua` |
| 12 | **High** | ~~双持攻击未实现~~ ✅ 已修复 | §3.2.4 | `DnDRules.lua`, `BattleManager.lua` |
| 14 | **High** | ~~武器精通系统未实现~~ ✅ 已修复（8 种） | §3.2.11 | `DnDRules.lua`, `weapons.lua` |
| 19 | **High** | 关卡脚本系统未实现 | §3.3 | — |
| 27 | **High** | 10/20+ 状态效果缺失 | §5.5 | `ConditionRegistry.lua` |
| 40 | **High** | 操作栏布局与策划案差距显著（四区→混合分栏） | §6.2.4 | `BattleUI.lua:280-310` |
| 8 | **Medium** | 先攻决胜缺少玩家优先规则 | §3.2.1 | `TurnManager.lua:63` |
| 13 | **Medium** | ~~Extra Attack 未在攻击流程中检查~~ ✅ 已修复 | §3.2.5 | `DnDRules.lua`, `BattleManager.lua` |
| 16 | **Medium** | 专注检定未被 DamageStep 触发 | §3.2.9 | `DamageStep.lua`, `ConcentrationCondition.lua` |
| 18 | **Medium** | 每回合法术位使用限制未实现 | §3.2.7 | `CastSpellCommand.lua` |
| 20 | **Medium** | AI 为优先级列表，非状态机 + 行为树 | §3.4.1 | `AIEvaluator.lua` |
| 21 | **Medium** | AI 无寻路算法 | §3.4 | `AIActionResolver.lua` |
| 23 | **Medium** | 仅歼灭模式，无自定义胜负条件 | §3.5 | `BattleWorld.lua` |
| 25 | **Medium** | 武器数据不完整（缺 reach、mastery、射程） | §5.3 | `weapons.lua` |
| 34 | **Medium** | ~~飘字伤害类型颜色不完整~~ ✅ 已修复（11/11 种） | §6.1.4 | `FloatingText.lua` |
| 37 | **Medium** | 行动序列条与策划案差距较大（文字 vs 头像槽） | §6.2.1 | `BattleUI.lua:525-545` |
| 38 | **Medium** | 游戏菜单完全缺失 | §6.2.2 | — |
| 39 | **Medium** | 角色面板缺少多角色同屏显示 | §6.2.3 | `BattleUI.lua` |
| 42 | **Medium** | 战斗结算极度简化（仅胜/败文字） | §6.2.6 | `BattleUI.lua` |
| 43 | **Medium** | ~~目标选择缺少键鼠快捷操作~~ ✅ 部分修复（右键/ESC） | §6.2.7 | `BattleScreen.lua` |
| 22 | **Low** | AI bonusAction/reaction 数据未被执行 | §3.4 | `AIEvaluator.lua` |
| 28 | **Low** | Blessed/Hexed 用固定值代替骰子 | §5.5 | Condition 实现 |
| 26 | **Low** | 法术数据包含超范围内容（7 环） | §5.4 | `spells.lua` |
| 30 | **Low** | 部分事件缺少表现层处理 | §6 | `EventHandlers.lua` |
| 35 | **Low** | 重击无专属视觉反馈 | §6.1.4 | `FloatingText.lua` |
| 36 | **Low** | 死亡表演与策划案不符（下沉 vs 侧翻） | §6.1.5 | `BattleVFX.lua:550-590` |
| 41 | **Low** | 战斗日志无颜色区分 | §6.2.5 | `BattleUI.lua:602` |
| 24 | **Info** | 角色数据包含 9 级角色（范围为 1-5） | §1 | `characters.lua` |
| 40a | **Info** | 发现 #11 修正：Dash 已实现，改为 7 种 | §3.2.3 | `BattleManager.lua:2530` |

### 统计

| 严重程度 | 数量 | 已修复 |
|---------|------|--------|
| Critical | 4 | 3 ✅ (#10, #15, #17) |
| High | 12 | 4 ✅ (#9, #11部分, #12, #14) |
| Medium | 14 | 4 ✅ (#13, #34, #43部分) |
| Low | 8 | 0 |
| Info | 2 | 0 |
| **总计** | **40** | **11 已修复/部分修复** |

---

## 10. 附录：代码覆盖矩阵

### 10.1 AttackStep 伤害来源

> [发现 #31] **Low — AttackStep 使用 charComp.damageDice 而非武器数据**
>
> `AttackStep.lua:59` 始终使用 `charComp.damageDice` 计算伤害，忽略 `AttackCommand` 传入的 `weapon` 参数。这意味着无论使用什么武器，伤害骰都是相同的（角色的默认 damageDice）。
>
> **影响**：多武器角色（如战士可以在长剑 1d8 和匕首 1d4 之间切换）无法获得正确的伤害值。

### 10.2 SpellResolver.spellAttack 的 attackBonus hack

> [发现 #32] **Low — SpellResolver 临时修改 CharacterComp.attackBonus**
>
> `SpellResolver.lua` 在处理 spellAttack 类型时，临时覆盖 `charComp.attackBonus` 为法术攻击加值，处理完后恢复。代码注释承认了 async 场景下的风险。
>
> 由于当前使用快照边界执行（同一帧内不会有两个 step 并发操作同一个 entity），此问题暂不会触发。但如果未来引入并发 step 或多目标 spellAttack，可能导致数据竞争。
>
> **建议**：spellAttack 应使用独立的 `spellAttackBonus` 字段而非临时修改 `attackBonus`。

### 10.3 已实现功能的质量评估

| 模块 | 代码行数 | 质量评级 | 备注 |
|------|---------|---------|------|
| BattleWorld (主循环) | 187 | ⭐⭐⭐⭐ | 5 阶段架构清晰，快照边界执行正确 |
| Entity + Components | ~550 | ⭐⭐⭐⭐ | fromSnapshot 设计良好，组件职责清晰 |
| TurnManager | 177 | ⭐⭐⭐ | 基础功能正确，缺突袭/玩家优先 |
| Command 系统 | ~400 | ⭐⭐⭐⭐ | DeclareCommand 两阶段提交设计精巧 |
| Rule Step 系统 | ~500 | ⭐⭐⭐ | Context+Condition 修饰模式优秀，但细节缺失 |
| SpellResolver | 418 | ⭐⭐⭐ | 覆盖多种法术类型，升环逻辑完整 |
| Condition 系统 | ~500 | ⭐⭐⭐ | 兴趣位掩码设计优秀，但覆盖率不足 |
| AI 系统 | ~1300 | ⭐⭐⭐ | 数据驱动设计好，但执行引擎缺失功能 |
| EventBus | 90 | ⭐⭐⭐⭐ | 简洁有效，缓冲 + 快照边界 |
| Presentation | ~860 | ⭐⭐⭐⭐⭐ | 最佳模块，Adapter 模式 + 快进支持 |
| MapDataStore | 286 | ⭐⭐⭐⭐ | 内存 + cloud 双层存储，设计合理 |
| 数据文件 | ~1600 | ⭐⭐⭐ | 结构清晰但覆盖不足 |

---

## 11. 建议实施优先级

基于影响面和依赖关系，建议按以下顺序修复：

### P0 — 核心规则修复（影响战斗公平性）

1. ~~**死亡豁免系统** (#15)~~ ✅ 已修复 — ApplyDamage 三态返回 + DeathSavingThrow + ApplyDamageWhileDying + HealDying
2. ~~**bonusActionLeft 初始化为 0** (#10)~~ ✅ 已修复 — HasBonusActionSource() + 完整附赠动作系统
3. **距离统一为欧几里得** (#2) — 提取全局 gridDistance 函数，替换所有调用点
4. ~~**反制术加入豁免检定** (#17)~~ ✅ 已修复 — CON 豁免 DC = 10 + 法术位等级

### P1 — 核心战术功能

5. ~~**标准动作**（Dash / Disengage / Dodge）(#11)~~ ✅ 已修复 — 三种标准动作 + 灵巧动作附赠变体
6. **专注检定触发** (#16) — DamageStep 读取 `ctx._concentrationChecks` 并 schedule SavingThrowStep
7. ~~**Extra Attack** (#13)~~ ✅ 已修复 — attacksLeft 计数 + 可交替移动
8. **困难地形** (#3) — MoveStep 读取地图 terrain，设置移动消耗倍率

### P2 — 数据补全 & UI 基础

9. **缺失状态效果** (#27) — 优先实现 Blinded, Prone, Unconscious, Restrained
10. **武器数据完善** (#25) — 添加 reach、射程字段（mastery 已完成）
11. **每回合法术限制** (#18) — BattleResComp 增加 spellSlotUsedThisTurn 标记
12. ~~**飘字伤害类型颜色补全** (#34)~~ ✅ 已修复 — 全部 11 种伤害类型颜色
13. **游戏菜单** (#38) — 右上角菜单按钮 + 保存/退出浮层，独立功能不影响战斗流程
14. ~~**目标选择快捷键** (#43)~~ ✅ 部分修复 — 右键/ESC 取消已实现

### P3 — 进阶系统 & UI 重构

15. 高度系统 (#4)
16. 掩护系统 (#5)
17. ~~双持攻击 (#12)~~ ✅ 已修复 — 完整 PHB5R 双持系统 + Nick 免费副手
18. ~~武器精通 (#14)~~ ✅ 已修复 — 8 种精通效果
19. ~~伏击机制 (#9)~~ ✅ 已修复 — 劣势先攻骰
20. AI 寻路 (#21)
21. **操作栏四区布局重构** (#40) — 武器切换区 + 动作/附赠分区 + 图形化资源指示器
22. **行动序列条重构** (#37) — 头像槽 + 固定 N 位 + 回合切换动画
23. **角色面板多角色显示** (#39) — 左侧竖排全队状态一览

### P4 — 长期目标

24. 照明系统 (#6)
25. 战争迷雾 (#7)
26. 关卡脚本系统 (#19)
27. 自定义胜负条件 (#23)
28. AI 状态机 + 行为树 (#20)
29. **战斗结算完整界面** (#42) — 依赖经验值/战利品系统先行实现
30. **重击特效 / 死亡表演** (#33, #35, #36) — 视觉打磨
31. **战斗日志颜色区分** (#41) — 视觉打磨

---

*审阅日期：2026-03-26*
*审阅者：AI*
*代码版本：master@c2f3487*
