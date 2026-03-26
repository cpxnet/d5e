# 分阶段实施计划

> 基于 `architecture.md` 和各 `module-spec/` 的落地路线。
> 每个阶段结束时应有可运行的验证场景。

---

## 总览

```
阶段一：核心骨架（最小可运行）
  ↓
阶段二：反制链 + 完整 Command
  ↓
阶段三：数据驱动 + SpellResolver
  ↓
阶段四：AI 系统
  ↓
阶段五：表现层对接
  ↓
阶段六：数据迁移（现有鬼婆遭遇）
```

---

## 阶段一：核心骨架

**目标**：最小可运行的战斗循环——两个实体轮流普通攻击直到一方倒下。

### 需要实现的模块

| 模块 | 文件 | 说明 |
|------|------|------|
| BattleBase | `battle/BattleBase.lua` | InstanceId 生成 |
| Entity | `battle/Entity.lua` | Entity 工厂 + addComponent/get |
| HealthComp | `battle/components/HealthComp.lua` | hpMax/hpLeft/tempHp |
| PositionComp | `battle/components/PositionComp.lua` | gridX/gridY |
| CharacterComp | `battle/components/CharacterComp.lua` | 属性/AC/speed |
| BattleResComp | `battle/components/BattleResComp.lua` | action/bonus/reaction/move |
| ConditionComp | `battle/components/ConditionComp.lua` | Condition 容器 |
| CommandQueue | `battle/command/CommandQueue.lua` | 快照边界执行 |
| CommandSystem | `battle/command/CommandSystem.lua` | 简化版（无裁决） |
| RuleEngine | `battle/rule/RuleEngine.lua` | 快照边界执行 |
| RuleContext | `battle/rule/RuleContext.lua` | Schedule 机制 |
| AttackStep | `battle/rule/steps/AttackStep.lua` | 攻击检定 |
| DamageStep | `battle/rule/steps/DamageStep.lua` | 伤害结算 |
| ResourceConsumeStep | `battle/rule/steps/ResourceConsumeStep.lua` | 资源消耗 |
| StartTurnStep | `battle/rule/steps/StartTurnStep.lua` | 回合开始 |
| EndTurnStep | `battle/rule/steps/EndTurnStep.lua` | 回合结束 |
| EventBus | `battle/event/EventBus.lua` | 缓冲发布/派发 |
| TurnManager | `battle/TurnManager.lua` | 行动权管理 |
| BattleRNG | `battle/BattleRNG.lua` | 确定性随机数 |
| BattleLogger | `battle/BattleLogger.lua` | 日志 |
| BattleWorld | `battle/BattleWorld.lua` | 五阶段主循环 |

### 简化

- DeclareCommand 简化为直接 Approved（跳过 Declaring/Pending）
- 无 AI Controller（用硬编码测试源）
- 无 PlayerController（自动执行）
- 无 Condition 修饰（只有空的 applyConditionModifiers）
- 无表现层对接（纯日志输出）

### 验证场景

```
战士 A (HP=50, AC=15, 攻击+5, 1d8+3)
 vs
战士 B (HP=50, AC=15, 攻击+5, 1d8+3)
轮流攻击直到一方 HP ≤ 0
```

预期：日志输出每帧的攻击检定、命中/未命中、伤害、HP 变化，直到战斗结束。

### 验证清单

- [ ] BattleWorld.update() 正确推进五个 Phase
- [ ] CommandQueue 快照边界：本帧新命令下一帧执行
- [ ] RuleEngine 快照边界：本帧新 Step 下一帧执行
- [ ] AttackStep 命中后 schedule DamageStep → 下一帧执行
- [ ] 伤害正确扣减 HP
- [ ] TurnManager 正确轮换行动权
- [ ] 战斗结束检测正常

---

## 阶段二：反制链 + 完整 Command

**目标**：DeclareCommand 两阶段提交 + CounterSpell 反制链。

### 新增模块

| 模块 | 文件 |
|------|------|
| DeclareCommand | `battle/command/DeclareCommand.lua` |
| AttackCommand | `battle/command/AttackCommand.lua` |
| CastSpellCommand | `battle/command/CastSpellCommand.lua` |
| MoveCommand | `battle/command/MoveCommand.lua` |
| EndTurnCommand | `battle/command/EndTurnCommand.lua` |
| CounterCommand | `battle/command/counter/CounterCommand.lua` |
| CounterSpellCommand | `battle/command/counter/CounterSpellCommand.lua` |
| CommandInputSystem | `battle/command/CommandInputSystem.lua` |
| DeclareEvent | `battle/event/events/DeclareEvent.lua` |
| SavingThrowStep | `battle/rule/steps/SavingThrowStep.lua` |
| MoveStep | `battle/rule/steps/MoveStep.lua` |

### 修改模块

- CommandSystem：添加 `adjudicate()` 裁决逻辑
- BattleWorld：P3 EventPhase 启用
- BattleWorld：P4 AdjudicationPhase 启用

### 验证场景

```
法师 A 施放火球术
法师 B 法术反制 A
法师 A 法术反制 B 的反制

预期结果：
F1: A declare fireball → pending
    B declare counter(A) → declaring
F2: B counter → pending
    A declare counter(B) → declaring
F3: A counter → pending → approved
F4: A counter execute → B.state = rejected
    A fireball → approved
F5: fireball execute → 提交 SavingThrowStep...
```

### 验证清单

- [ ] DeclareCommand 状态流转：declaring → pending → approved/rejected
- [ ] 反制窗口仅一帧（EventPhase）
- [ ] AdjudicationPhase 正确裁决
- [ ] 反制链多层嵌套正确解析
- [ ] 反制消耗反应和法术位

---

## 阶段三：数据驱动 + SpellResolver

**目标**：法术、武器、物品、Condition 全部由数据文件定义。

### 新增模块

| 模块 | 文件 |
|------|------|
| SpellResolver | `battle/resolvers/SpellResolver.lua` |
| ItemResolver | `battle/resolvers/ItemResolver.lua` |
| ApplyConditionStep | `battle/rule/steps/ApplyConditionStep.lua` |
| RemoveConditionStep | `battle/rule/steps/RemoveConditionStep.lua` |
| HealStep | `battle/rule/steps/HealStep.lua` |
| CasterResComp | `battle/components/CasterResComp.lua` |

### 数据文件

| 文件 | 内容 |
|------|------|
| `battle/data/spells.lua` | 核心法术（~20个覆盖当前遭遇所需） |
| `battle/data/weapons.lua` | 武器定义 |
| `battle/data/items.lua` | 物品定义 |
| `battle/data/condition_templates.lua` | Condition 模板 |

### Condition 实现

| Condition | 文件 | 优先级 |
|-----------|------|--------|
| MageArmorCondition | `conditions/MageArmorCondition.lua` | 必须 |
| ShieldCondition | `conditions/ShieldCondition.lua` | 必须 |
| FrightenedCondition | `conditions/FrightenedCondition.lua` | 必须 |
| BlessedCondition | `conditions/BlessedCondition.lua` | 必须 |
| ConcentrationCondition | `conditions/ConcentrationCondition.lua` | 必须 |
| InvisibleCondition | `conditions/InvisibleCondition.lua` | 必须 |
| PoisonedCondition | `conditions/PoisonedCondition.lua` | 高 |
| HexedCondition | `conditions/HexedCondition.lua` | 高 |
| StunnedCondition | `conditions/StunnedCondition.lua` | 中 |
| ParalyzedCondition | `conditions/ParalyzedCondition.lua` | 中 |

### SpellResolver 核心逻辑

```lua
-- 读取 spellData.effects，为每个 effect 生成对应的 RuleStep 序列
function SpellResolver.resolve(world, castSpellCmd)
    local spellData = castSpellCmd.spellData
    for _, effect in ipairs(spellData.effects) do
        if effect.type == "savingThrow" then
            -- 对每个目标生成 SavingThrowStep
        elseif effect.type == "spellAttack" then
            -- 生成 AttackStep
        elseif effect.type == "applyCondition" then
            -- 生成 ApplyConditionStep
        -- ...
        end
    end
end
```

### 验证场景

火球术完整链路：
```
CastSpellCommand → SpellResolver 读取 spells["fireball"]
  → 对范围内每个目标生成 SavingThrowStep
  → 豁免失败 → DamageStep (8d6 fire)
  → 豁免成功 → DamageStep (8d6/2 fire)
  → DamageStep 中 Condition 修饰（抗性/易伤/反伤）
```

### 验证清单

- [ ] SpellResolver 正确读取法术数据并生成 Step 序列
- [ ] 所有效果类型（savingThrow, spellAttack, autoHit, applyCondition, heal）正确处理
- [ ] 升环机制正确
- [ ] Condition 的 modify 正确修饰 Context
- [ ] 集中维持正确（受伤时 CON 豁免）
- [ ] 数据文件可独立修改不影响引擎

---

## 阶段四：AI 系统

**目标**：AI 由配置驱动，不硬编码决策树。

### 新增模块

| 模块 | 文件 |
|------|------|
| AIControllerComp | `battle/components/AIControllerComp.lua` |
| AIEvaluator | `battle/ai/AIEvaluator.lua` |
| AIConditionChecker | `battle/ai/AIConditionChecker.lua` |
| AIActionResolver | `battle/ai/AIActionResolver.lua` |

### 数据文件

| 文件 | 内容 |
|------|------|
| `battle/data/ai_strategies.lua` | AI 策略配置 |

### 核心流程

```
AIControllerComp.collectCommands()
  → 读取 ai_strategies[strategyId]
  → 遍历 priorities，用 AIConditionChecker 评估条件
  → 第一个满足的 priority → 用 AIActionResolver 生成 Command
  → 包装为 DeclareCommand 返回
```

### 验证场景

用当前鬼婆遭遇的 AI 策略配置，验证：
- 夜鬼婆低 HP 时使用位面转移
- 海鬼婆主动推进到恐惧外表范围
- 绿鬼婆开场隐身

### 验证清单

- [ ] AI 正确评估条件
- [ ] AI 按优先级选择动作
- [ ] AI 反应策略正确（反制）
- [ ] 更换 AI 策略配置后行为相应改变

---

## 阶段五：表现层对接

**目标**：逻辑层事件驱动现有的 VFX/UI/动画系统。

### 新增模块

| 模块 | 文件 |
|------|------|
| Presentation | `battle/presentation/Presentation.lua` |
| AnimQueue | `battle/presentation/AnimQueue.lua` |
| EventHandlers | `battle/presentation/EventHandlers.lua` |

### 修改模块

- BattleVFX.lua：适配为事件订阅模式
- BattleUI.lua：适配为事件订阅模式
- main.lua：BattleWorld 替代 BattleManager 作为主循环

### 核心逻辑

```lua
-- 订阅事件 → 排队动画
eventBus:subscribe("AttackResultEvent", function(event) ... end)
eventBus:subscribe("DamageEvent", function(event) ... end)
eventBus:subscribe("MoveEvent", function(event) ... end)

-- 渲染帧驱动动画队列
function Presentation:update(dt)
    self.animQueue:update(dt)
    if self.animQueue:isEmpty() then
        world:resumeFromPresentation()
    end
end
```

### 验证清单

- [ ] 攻击/伤害/移动动画正确播放
- [ ] 表现层不影响逻辑层确定性
- [ ] 演出完毕后逻辑帧正确推进
- [ ] 快进模式（跳过演出）正常工作

---

## 阶段六：数据迁移

**目标**：将现有鬼婆遭遇战完整迁移到新架构。

### 数据文件完善

- `characters.lua`：迁移所有 6 个角色（3 PC + 3 Hag）
- `spells.lua`：迁移所有用到的法术
- `ai_strategies.lua`：迁移 3 个鬼婆的 AI 策略
- `encounters.lua`：配置遭遇

### 验证清单

- [ ] 鬼婆遭遇战完整运行
- [ ] 反制链正确
- [ ] AI 行为与之前一致或更好
- [ ] 隐身/以太化透明效果正常
- [ ] 所有法术效果正确
- [ ] 可通过修改数据文件更换角色/法术/遭遇

---

## 阶段间的关键检查点

| 检查点 | 阶段 | 验证方式 |
|--------|------|---------|
| 快照边界分帧 | 一 | 单元测试：入队 → 执行 → 新入队延迟 |
| 伤害流水线 | 一 | 攻击→伤害→HP 变化日志 |
| 反制链 | 二 | case3.md 时序图完整复现 |
| 数据驱动 | 三 | 修改法术数据→行为变化→无需改引擎代码 |
| AI 可配置 | 四 | 修改 AI 策略→行为变化→无需改引擎代码 |
| 表现层解耦 | 五 | 逻辑层可独立运行（纯日志模式） |
| 完整迁移 | 六 | 与原版行为对比测试 |

---

*最后更新: 2026-03-02*
