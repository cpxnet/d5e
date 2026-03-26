# Condition 系统模块规范

> 对应原始设计：`core_class_description.md` §7（Condition）

---

## 1. 定位

Condition 是 **Buff 概念的超集**，更精确地说是：
- 附着在实体上的**规则修饰器/效果实例**
- 在规则执行时对 Context 进行修改，或提交后续规则步骤

**Condition 不属于决策层**：
- 不询问玩家
- 不选择目标
- 不产生 Command
- 不订阅事件
- 不操作 BattleWorld
- 不直接改组件（通过 schedule RuleStep 间接改）

---

## 2. ICondition 约定

```lua
---@class ICondition
---@field _type string           -- 具体类型名
---@field instanceId number
---@field owner Entity           -- 只读
---@field sourceId number|nil    -- 施加者的 InstanceId（用于集中维护时查找来源）
---@field duration DurationSpec
---@field stacks number          -- 叠加层数
---@field interest number        -- ConditionInterest 位掩码
---@field isExpired boolean
---@field modify fun(self, ctx: IRuleContext)  -- 唯一入口
---@field onApplied fun(self)|nil              -- 可选：首次应用时回调
---@field onRemoved fun(self)|nil              -- 可选：移除时回调
```

---

## 3. ConditionInterest（位掩码筛选）

```lua
local ConditionInterest = {
    NONE    = 0,
    ATTACK  = 1,    -- 在 AttackStep 中被调用
    DAMAGE  = 2,    -- 在 DamageStep 中被调用
    SAVE    = 4,    -- 在 SavingThrowStep 中被调用
    MOVE    = 8,    -- 在 MoveStep 中被调用
    TURN    = 16,   -- 在 StartTurnStep / EndTurnStep 中被调用
    HEAL    = 32,   -- 在 HealStep 中被调用
}
```

Condition 创建时声明自己关心哪些 Context 类型：

```lua
-- 例：Shield 只关心攻击
local shield = {
    interest = ConditionInterest.ATTACK,
    modify = function(self, ctx) ... end,
}

-- 例：ArmorOfAgathys 关心伤害和回合
local agathys = {
    interest = ConditionInterest.DAMAGE | ConditionInterest.TURN,
    modify = function(self, ctx) ... end,
}
```

---

## 4. DurationSpec

```lua
---@class DurationSpec
---@field type string
---@field rounds number|nil       -- "rounds" 类型时的持续回合数
---@field roundsLeft number|nil   -- 剩余回合数
---@field until string|nil        -- "until_next_turn" | "until_end_of_turn" 等

local DurationType = {
    PERMANENT     = "permanent",       -- 永久（如 Mage Armor，直到主动取消）
    ROUNDS        = "rounds",          -- 持续 N 回合
    UNTIL_NEXT_TURN = "untilNextTurn", -- 到自己下一个回合开始
    CONCENTRATION = "concentration",   -- 集中（来源方每次受伤需豁免）
    ONE_USE       = "oneUse",          -- 一次性（触发后自动移除）
}
```

**Duration 处理由 StartTurnStep / EndTurnStep 驱动**：
- StartTurnStep 中检查 `untilNextTurn` 类型的 Condition → 标记 expired
- EndTurnStep 中递减 `roundsLeft`，归零则标记 expired
- `removeExpired()` 在 StartTurnStep 末尾统一清理

---

## 5. Modify 模式

### 5.1 同步修饰（改 Context）

```lua
-- Shield: AC+5 直到下一回合
function ShieldCondition.new(owner)
    return {
        _type = "ShieldCondition",
        instanceId = BattleBase.nextId(),
        owner = owner,
        interest = ConditionInterest.ATTACK,
        duration = { type = "untilNextTurn" },
        stacks = 1,
        isExpired = false,
        modify = function(self, ctx)
            -- 只修饰针对自己的攻击
            if ctx._type == "AttackContext" and ctx.defender == self.owner then
                ctx.defenderACBonus = ctx.defenderACBonus + 5
            end
        end,
    }
end
```

### 5.2 Schedule 后续步骤（分帧副作用）

```lua
-- ArmorOfAgathys: 近战命中时反伤
function ArmorOfAgathysCondition.new(owner, coldDamage)
    return {
        _type = "ArmorOfAgathysCondition",
        instanceId = BattleBase.nextId(),
        owner = owner,
        interest = ConditionInterest.DAMAGE,
        duration = { type = "permanent" },  -- 临时 HP 没了就过期
        stacks = 1,
        isExpired = false,
        coldDamage = coldDamage,
        modify = function(self, ctx)
            if ctx._type == "DamageContext"
                and ctx.target == self.owner
                and ctx.isMeleeHit
                and self.owner:health().tempHp > 0 then
                -- schedule 反伤（下一帧执行，走完整伤害链）
                ctx:schedule(
                    DamageStep.new(self.owner, ctx.source,
                        {{ type = "cold", amount = self.coldDamage }},
                        { isReactive = true }),
                    self.instanceId
                )
            end
        end,
    }
end
```

### 5.3 回合触发

```lua
-- Poisoned: 每回合开始造成毒素伤害
function PoisonDamageCondition.new(owner, source, damageDice)
    return {
        _type = "PoisonDamageCondition",
        instanceId = BattleBase.nextId(),
        owner = owner,
        interest = ConditionInterest.TURN,
        duration = { type = "rounds", rounds = 3, roundsLeft = 3 },
        stacks = 1,
        isExpired = false,
        modify = function(self, ctx)
            if ctx._type == "StartTurnContext" and ctx.entity == self.owner then
                local dmg = DnDRules.rollDice(damageDice)
                ctx:schedule(
                    DamageStep.new(source, self.owner,
                        {{ type = "poison", amount = dmg }},
                        { isReactive = true }),
                    self.instanceId
                )
            end
        end,
    }
end
```

---

## 6. 常见 DnD 5e Condition 映射

| DnD Condition | Lua 实现 | Interest | 效果 |
|--------------|---------|----------|------|
| Frightened | FrightenedCondition | ATTACK | 攻击劣势 |
| Blinded | BlindedCondition | ATTACK | 攻击劣势 + 被攻击优势 |
| Poisoned | PoisonedCondition | ATTACK \| SAVE | 攻击/属性检定劣势 |
| Stunned | StunnedCondition | ATTACK \| SAVE \| TURN | 无法行动 + DEX/STR 豁免自动失败 |
| Paralyzed | ParalyzedCondition | ATTACK \| SAVE \| TURN | 同 Stunned + 近战暴击 |
| Invisible | InvisibleCondition | ATTACK | 攻击优势 + 被攻击劣势 |
| Blessed | BlessedCondition | ATTACK \| SAVE | 攻击/豁免 +1d4 |
| Hexed | HexedCondition | DAMAGE \| SAVE | 额外伤害 + 属性检定劣势 |
| Mage Armor | MageArmorCondition | ATTACK | AC=13+DEX |
| Shield | ShieldCondition | ATTACK | AC+5（一轮） |
| Concentration | ConcentrationCondition | DAMAGE | 受伤时 CON 豁免，失败取消 |

---

## 7. Condition 模板（数据驱动）

具体 Condition 的**参数**应从 `data/condition_templates.lua` 读取，工厂函数只提供行为框架。

```lua
-- data/condition_templates.lua
return {
    frightened = {
        name = "恐惧",
        interest = ConditionInterest.ATTACK,
        defaultDuration = { type = "rounds", rounds = 1 },
        -- 效果描述（modify 逻辑在 conditions/FrightenedCondition.lua）
    },
    blessed = {
        name = "祝福",
        interest = ConditionInterest.ATTACK | ConditionInterest.SAVE,
        defaultDuration = { type = "concentration" },
    },
}
```

---

## 8. 约束

1. **Condition.modify() 只能做两件事**：修改 Context 字段、调用 ctx:schedule()
2. **不订阅事件**
3. **不操作 BattleWorld**
4. **不直接改组件**（包括 owner 的组件）
5. **不产生 Command**
6. **回合触发由 StartTurnStep/EndTurnStep 的 Context 驱动**，不是 Condition 自己 tick
7. **schedule 的 Step 进入下一帧**（快照边界保证）

---

*最后更新: 2026-03-02*
