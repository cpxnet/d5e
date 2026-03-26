---============================================================
--- EventBus - 缓冲事件发布/订阅/派发系统
--- 所有事件先缓冲，在 Phase 3 (EventPhase) 统一派发
---============================================================

local BattleBase = require("battle.BattleBase")

local EventBus = {}

---@return table
function EventBus.new()
    local bus = {
        _type = "EventBus",
        instanceId = BattleBase.nextId(),
        _listeners = {},           -- table<string, function[]>
        _buffer = {},              -- IBattleEvent[]
        _presentationEvents = {},  -- 需要表现层演出的事件
    }

    --- 订阅事件
    ---@param eventType string
    ---@param listener function(event, world)
    function bus:subscribe(eventType, listener)
        if not self._listeners[eventType] then
            self._listeners[eventType] = {}
        end
        table.insert(self._listeners[eventType], listener)
    end

    --- 发布事件（缓冲，不立即派发）
    ---@param event table
    function bus:publish(event)
        table.insert(self._buffer, event)
        if event.needsPresentation then
            table.insert(self._presentationEvents, event)
        end
    end

    --- 派发缓冲事件（Phase 3 调用）
    --- 使用快照边界：只派发本帧已有的事件
    ---@param world table
    function bus:dispatchBuffered(world)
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

    --- 是否有待演出的表现层事件
    ---@return boolean
    function bus:hasPendingPresentation()
        return #self._presentationEvents > 0
    end

    --- 消费表现层事件（表现层调用后清空）
    ---@return table[]
    function bus:consumePresentationEvents()
        local events = self._presentationEvents
        self._presentationEvents = {}
        return events
    end

    --- 清空所有状态
    function bus:clear()
        self._listeners = {}
        self._buffer = {}
        self._presentationEvents = {}
    end

    return bus
end

return EventBus
