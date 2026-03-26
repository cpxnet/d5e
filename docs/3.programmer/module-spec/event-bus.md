# EventBus 模块规范

> 对应原始设计：`core_class_description.md` §6（BattleEvent）

---

## 1. 定位

EventBus 是战斗系统的**消息通知机制**，用于：
- Controller 感知关键时机（DeclareEvent → 触发反制决策）
- 表现层同步（DamageEvent → 播放伤害数字 + 受击动画）
- Debug / 日志可观察性

**当前策略**：单一 EventBus，不拆分。事件类型增多后再考虑分类。

---

## 2. EventBus 结构

```lua
---@class EventBus
---@field _listeners table<string, fun[]>  -- 按事件类型索引
---@field _buffer IBattleEvent[]           -- 缓冲区（buffered dispatch）
---@field _presentationEvents IBattleEvent[] -- 需要表现层演出的事件

function EventBus.new()
    return {
        _type = "EventBus",
        _listeners = {},
        _buffer = {},
        _presentationEvents = {},
    }
end
```

---

## 3. 发布/订阅

```lua
-- 订阅
function EventBus:subscribe(eventType, listener)
    if not self._listeners[eventType] then
        self._listeners[eventType] = {}
    end
    table.insert(self._listeners[eventType], listener)
end

-- 发布（缓冲，不立即派发）
function EventBus:publish(event)
    table.insert(self._buffer, event)
    -- 标记需要演出的事件
    if event.needsPresentation then
        table.insert(self._presentationEvents, event)
    end
end

-- 派发缓冲事件（Phase 3 调用）
function EventBus:dispatchBuffered(world)
    -- 快照边界：只派发本帧已有的事件
    local batchCount = #self._buffer
    for i = 1, batchCount do
        local event = table.remove(self._buffer, 1)
        local listeners = self._listeners[event._type]
        if listeners then
            for _, listener in ipairs(listeners) do
                listener(event, world)
            end
        end
    end
end

-- 表现层查询
function EventBus:hasPendingPresentation()
    return #self._presentationEvents > 0
end

function EventBus:consumePresentationEvents()
    local events = self._presentationEvents
    self._presentationEvents = {}
    return events
end

-- 重置
function EventBus:clear()
    self._listeners = {}
    self._buffer = {}
    self._presentationEvents = {}
end
```

---

## 4. IBattleEvent 约定

```lua
---@class IBattleEvent
---@field _type string            -- 事件类型标识
---@field instanceId number
---@field needsPresentation boolean -- 是否需要表现层演出
```

---

## 5. 事件类型清单

### 5.1 决策层事件

| 事件 | 触发时机 | 用途 |
|------|---------|------|
| `DeclareEvent` | DeclareCommand Declaring → Pending | 触发反制窗口 |
| `DeclareRejectedEvent` | DeclareCommand 被反制 | 通知反制成功 |
| `DeclareApprovedEvent` | DeclareCommand 被批准 | 日志/表现 |

```lua
function DeclareEvent.new(declareCmd)
    return {
        _type = "DeclareEvent",
        instanceId = BattleBase.nextId(),
        declareCommand = declareCmd,
        sourceEntity = declareCmd.sourceEntity,
        contentType = declareCmd.content._type,
        needsPresentation = false,  -- 决策层事件不需要演出
    }
end
```

### 5.2 规则层事件

| 事件 | 触发时机 | needsPresentation |
|------|---------|-------------------|
| `AttackResultEvent` | 攻击检定完成 | true（播放攻击动画） |
| `DamageEvent` | 伤害结算完成 | true（伤害数字 + 受击） |
| `SavingThrowEvent` | 豁免检定完成 | true（骰子动画） |
| `HealEvent` | 治疗完成 | true（治疗数字） |
| `MoveEvent` | 移动完成 | true（移动动画） |
| `ConditionAppliedEvent` | 状态施加 | true（buff 图标 + 特效） |
| `ConditionRemovedEvent` | 状态移除 | true（移除特效） |
| `TurnStartEvent` | 回合开始 | true（相机切换） |
| `TurnEndEvent` | 回合结束 | false |
| `EntityDeathEvent` | 实体死亡 | true（死亡动画） |

```lua
function DamageEvent.new(ctx, totalDamage)
    return {
        _type = "DamageEvent",
        instanceId = BattleBase.nextId(),
        source = ctx.source,
        target = ctx.target,
        damages = ctx.damages,
        totalDamage = totalDamage,
        isCritical = ctx.isCritical,
        targetHpLeft = ctx.target:health().hpLeft,
        needsPresentation = true,
    }
end
```

---

## 6. 订阅者约束

| 订阅者类型 | 允许 | 禁止 |
|-----------|------|------|
| **Controller**（Player/AI） | 监听 DeclareEvent 产生反制 Command | - |
| **表现层**（VFX/UI/Sound） | 读取事件数据，播放演出 | 修改逻辑状态 |
| **日志系统** | 记录事件 | 修改任何东西 |
| **RuleEngine / RuleStep** | - | 不应订阅事件 |
| **TurnManager** | - | 不应订阅事件 |
| **Condition** | - | 不应订阅事件 |

---

## 7. 表现层对接模式

```lua
-- 表现层初始化时订阅
function Presentation:init(eventBus)
    eventBus:subscribe("DamageEvent", function(event, world)
        -- 排队播放伤害数字
        self.animQueue:push(DamageAnim.new(event))
    end)

    eventBus:subscribe("MoveEvent", function(event, world)
        -- 排队播放移动动画
        self.animQueue:push(MoveAnim.new(event))
    end)
end

-- 每渲染帧驱动动画队列
function Presentation:update(dt)
    self.animQueue:update(dt)
    if self.animQueue:isEmpty() then
        -- 所有演出完毕，通知逻辑层继续
        self.world:resumeFromPresentation()
    end
end
```

---

## 8. 约束

1. **EventBus 使用缓冲派发**：publish 不立即触发 listener，等 Phase 3 统一 dispatch
2. **dispatch 使用快照边界**：派发过程中新 publish 的事件延迟到下一帧
3. **事件是只读数据**：listener 不得修改事件对象
4. **核心裁决逻辑不依赖事件**：规则执行由队列驱动，不由事件触发
5. **表现层不反向驱动规则**：表现层只能通过 `resumeFromPresentation()` 通知逻辑层继续

---

*最后更新: 2026-03-02*
