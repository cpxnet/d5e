# Entity-Component 模块规范

> 对应原始设计：`core_class_description.md` §1（EC 结构）, `battle_core_cls.md` Entity/Component 部分

---

## 1. 设计思想

EC（Entity-Component），**不是 ECS**。

- **Entity** 是纯数据容器，通过组件组合能力
- **Component** 是数据分区，不承载业务逻辑
- 逻辑由 Command / RuleStep / Condition 驱动

---

## 2. Entity

```lua
---@class Entity
---@field _type string          -- "Entity"
---@field instanceId number
---@field name string           -- 显示名（"Elven", "夜鬼婆"）
---@field team string           -- "player" | "enemy" | "neutral"
---@field components table<string, IComponent>  -- 按类型名索引

function Entity.new(name, team)
    return {
        _type = "Entity",
        instanceId = BattleBase.nextId(),
        name = name,
        team = team,
        components = {},
    }
end

-- 挂载组件
function Entity:addComponent(comp)
    self.components[comp._type] = comp
    comp.owner = self
end

-- 获取组件（返回 nil 表示该实体没有此能力）
function Entity:get(compType)
    return self.components[compType]
end

-- 快捷访问（常用组件）
function Entity:health()    return self.components["HealthComp"] end
function Entity:position()  return self.components["PositionComp"] end
function Entity:character() return self.components["CharacterComp"] end
function Entity:battleRes() return self.components["BattleResComp"] end
function Entity:casterRes() return self.components["CasterResComp"] end
function Entity:conditions() return self.components["ConditionComp"] end
```

---

## 3. Component 清单

### 3.1 PositionComp

```lua
---@class PositionComp
---@field _type string        -- "PositionComp"
---@field gridX number        -- 网格坐标 X
---@field gridY number        -- 网格坐标 Y
---@field worldPos Vector3|nil -- 3D 世界坐标（由表现层同步）

function PositionComp.new(gx, gy)
    return {
        _type = "PositionComp",
        instanceId = BattleBase.nextId(),
        gridX = gx,
        gridY = gy,
        worldPos = nil,
    }
end
```

### 3.2 CharacterComp

```lua
---@class CharacterComp
---@field _type string        -- "CharacterComp"
---@field attributes number[] -- {str, dex, con, int, wis, cha} (1-6)
---@field attribModifiers number[] -- 属性修正值
---@field saveModifiers number[]   -- 豁免修正值
---@field saveProficiencies table<number, boolean> -- 豁免熟练
---@field initiative number
---@field passivePerception number
---@field size string         -- "tiny"|"small"|"medium"|"large"|"huge"|"gargantuan"
---@field tags table<string, boolean> -- 自由标签集: {"humanoid"=true, "fiend"=true}
---@field speed number        -- 移动速度（格数）
---@field ac number           -- 基础 AC
---@field proficiencyBonus number

function CharacterComp.new(data)
    local attrs = data.attributes or {10,10,10,10,10,10}
    local mods = {}
    for i = 1, 6 do
        mods[i] = math.floor((attrs[i] - 10) / 2)
    end
    return {
        _type = "CharacterComp",
        instanceId = BattleBase.nextId(),
        attributes = attrs,
        attribModifiers = mods,
        saveModifiers = data.saveModifiers or {0,0,0,0,0,0},
        saveProficiencies = data.saveProficiencies or {},
        initiative = data.initiative or 0,
        passivePerception = data.passivePerception or 10,
        size = data.size or "medium",
        tags = data.tags or {},
        speed = data.speed or 6,
        ac = data.ac or 10,
        proficiencyBonus = data.proficiencyBonus or 2,
    }
end
```

**属性索引约定**（Lua 数组从 1 开始）：

| 索引 | 属性 | 英文 |
|------|------|------|
| 1 | 力量 | STR |
| 2 | 敏捷 | DEX |
| 3 | 体质 | CON |
| 4 | 智力 | INT |
| 5 | 感知 | WIS |
| 6 | 魅力 | CHA |

```lua
local AbilityIndex = {
    STR = 1, DEX = 2, CON = 3,
    INT = 4, WIS = 5, CHA = 6,
}
```

### 3.3 HealthComp

```lua
---@class HealthComp
---@field _type string
---@field hpMax number
---@field hpLeft number
---@field tempHp number

function HealthComp.new(hpMax)
    return {
        _type = "HealthComp",
        instanceId = BattleBase.nextId(),
        hpMax = hpMax,
        hpLeft = hpMax,
        tempHp = 0,
    }
end
```

### 3.4 BattleResComp

```lua
---@class BattleResComp
---@field _type string
---@field actionLeft number       -- 主动动作次数（通常 1）
---@field bonusActionLeft number  -- 附赠动作次数（通常 1）
---@field reactionLeft number     -- 反应次数（通常 1）
---@field moveDistanceLeft number -- 剩余移动距离（格数）

function BattleResComp.new(speed)
    return {
        _type = "BattleResComp",
        instanceId = BattleBase.nextId(),
        actionLeft = 1,
        bonusActionLeft = 1,
        reactionLeft = 1,
        moveDistanceLeft = speed or 6,
    }
end
```

### 3.5 CasterResComp

```lua
---@class CasterResComp
---@field _type string
---@field slotLeft number[]    -- slotLeft[1] = 1环剩余, slotLeft[2] = 2环剩余, ... 最多9
---@field slotMax number[]     -- 最大法术位

function CasterResComp.new(slotMax)
    local slots = {}
    local maxSlots = slotMax or {}
    for i = 1, 9 do
        slots[i] = maxSlots[i] or 0
    end
    return {
        _type = "CasterResComp",
        instanceId = BattleBase.nextId(),
        slotLeft = slots,
        slotMax = { table.unpack(slots) }, -- 深拷贝
    }
end
```

### 3.6 ConditionComp

```lua
---@class ConditionComp
---@field _type string
---@field activeConditions ICondition[]

function ConditionComp.new()
    return {
        _type = "ConditionComp",
        instanceId = BattleBase.nextId(),
        activeConditions = {},
    }
end

-- 添加 Condition
function ConditionComp:add(condition)
    table.insert(self.activeConditions, condition)
end

-- 移除 Condition（按 instanceId）
function ConditionComp:remove(conditionId)
    for i = #self.activeConditions, 1, -1 do
        if self.activeConditions[i].instanceId == conditionId then
            table.remove(self.activeConditions, i)
            return true
        end
    end
    return false
end

-- 按 Interest 筛选（返回关心该 Context 类型的 Condition 列表）
function ConditionComp:getByInterest(interestFlag)
    local result = {}
    for _, cond in ipairs(self.activeConditions) do
        if not cond.isExpired and (cond.interest & interestFlag) ~= 0 then
            table.insert(result, cond)
        end
    end
    return result
end

-- 移除已过期的 Condition
function ConditionComp:removeExpired()
    for i = #self.activeConditions, 1, -1 do
        if self.activeConditions[i].isExpired then
            table.remove(self.activeConditions, i)
        end
    end
end
```

### 3.7 PlayerControllerComp

```lua
---@class PlayerControllerComp
---@field _type string
---@field pendingCommand IBattleCommand|nil  -- UI 选择后设置

function PlayerControllerComp.new()
    return {
        _type = "PlayerControllerComp",
        instanceId = BattleBase.nextId(),
        pendingCommand = nil,
    }
end

-- ICommandSource 接口实现
function PlayerControllerComp:collectCommands(world, activeEntity, frameId)
    if self.pendingCommand then
        local cmd = self.pendingCommand
        self.pendingCommand = nil
        return { cmd }
    end
    return {}
end
```

### 3.8 AIControllerComp

```lua
---@class AIControllerComp
---@field _type string
---@field strategyId string        -- 引用 data/ai_strategies.lua 的策略 ID
---@field state table              -- AI 内部状态（记忆、优先级缓存等）

function AIControllerComp.new(strategyId)
    return {
        _type = "AIControllerComp",
        instanceId = BattleBase.nextId(),
        strategyId = strategyId or "default",
        state = {},
    }
end

-- ICommandSource 接口实现
function AIControllerComp:collectCommands(world, activeEntity, frameId)
    local strategy = AIStrategies[self.strategyId]
    if strategy then
        return strategy.evaluate(world, activeEntity, self.state)
    end
    return {}
end
```

---

## 4. Entity 工厂：从数据模板创建

```lua
-- 从 data/characters.lua 的模板创建 Entity
function Entity.fromTemplate(template)
    local entity = Entity.new(template.name, template.team)

    entity:addComponent(CharacterComp.new(template))
    entity:addComponent(HealthComp.new(template.hpMax))
    entity:addComponent(PositionComp.new(template.startX, template.startY))
    entity:addComponent(BattleResComp.new(template.speed))
    entity:addComponent(ConditionComp.new())

    if template.spellSlots then
        entity:addComponent(CasterResComp.new(template.spellSlots))
    end

    if template.controller == "player" then
        entity:addComponent(PlayerControllerComp.new())
    elseif template.controller == "ai" then
        entity:addComponent(AIControllerComp.new(template.aiStrategy))
    end

    return entity
end
```

---

## 5. 约束

1. **Component 不主动 tick**：不订阅事件，不做规则推导
2. **Component 数据修改只能通过 RuleStep**：禁止外部直接 `entity:health().hpLeft = x`
3. **Entity 不承载业务逻辑**：只是容器
4. **Condition 不是 Component**：Condition 是挂在 ConditionComp 上的规则修饰器实例

---

*最后更新: 2026-03-02*
