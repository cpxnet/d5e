---============================================================
--- AnimQueue - 表现层动画队列
--- 管理顺序播放的动画条目，每条动画有 duration/elapsed/onComplete
--- 支持并行动画组（同一 group 内并发，组间顺序）
---============================================================

local BattleBase = require("battle.BattleBase")

local AnimQueue = {}

---@return table
function AnimQueue.new()
    local queue = {
        _type = "AnimQueue",
        instanceId = BattleBase.nextId(),
        _entries = {},        -- AnimEntry[]  顺序队列
        _currentEntry = nil,  -- 正在播放的条目
        _paused = false,
    }

    ---@class AnimEntry
    ---@field id number
    ---@field duration number     预估时长（0 = 由 onUpdate 自行判断结束）
    ---@field elapsed number
    ---@field onStart fun()|nil   动画开始回调
    ---@field onUpdate fun(dt:number):boolean|nil  每帧更新，返回 true 表示结束
    ---@field onComplete fun()|nil  动画结束回调
    ---@field eventType string|nil  关联的事件类型（调试用）

    --- 添加动画条目到队列尾部
    ---@param entry table AnimEntry 配置
    function queue:enqueue(entry)
        entry.id = entry.id or BattleBase.nextId()
        entry.elapsed = 0
        entry.duration = entry.duration or 0
        table.insert(self._entries, entry)
    end

    --- 添加一个纯延时条目
    ---@param seconds number
    function queue:delay(seconds)
        self:enqueue({
            duration = seconds,
            eventType = "delay",
        })
    end

    --- 每帧驱动
    ---@param dt number
    function queue:update(dt)
        if self._paused then return end

        -- 取出当前条目
        if not self._currentEntry then
            if #self._entries == 0 then return end
            self._currentEntry = table.remove(self._entries, 1)
            local entry = self._currentEntry
            print(string.format("[AnimQueue] ▶ START eventType=%s id=%s pending=%d",
                tostring(entry.eventType), tostring(entry.id), #self._entries))
            -- 触发 onStart
            if entry.onStart then
                entry.onStart()
            end
        end

        local entry = self._currentEntry
        entry.elapsed = entry.elapsed + dt

        -- 每隔 2 秒打印一次"仍在等待"警告，帮助诊断卡死
        local prevTick = math.floor((entry.elapsed - dt) / 2)
        local currTick = math.floor(entry.elapsed / 2)
        if currTick > prevTick and entry.elapsed >= 2 then
            print(string.format("[AnimQueue] ⏳ WAITING %.1fs eventType=%s id=%s pending=%d",
                entry.elapsed, tostring(entry.eventType), tostring(entry.id), #self._entries))
        end

        -- 如果有 onUpdate，由它判断是否结束
        local finished = false
        if entry.onUpdate then
            finished = entry.onUpdate(dt)
        else
            -- 无 onUpdate 时，纯计时
            finished = (entry.duration > 0 and entry.elapsed >= entry.duration)
        end

        -- 超时安全网：防止等待回调的动画永久卡死（默认上限 10 秒）
        -- 设置 entry.timeout = false 可禁用；设置 entry.timeout = N 可自定义秒数
        if not finished and entry.timeout ~= false then
            local maxTime = entry.timeout or 10.0
            if entry.elapsed >= maxTime then
                print(string.format("[AnimQueue] ⚠ TIMEOUT %.1fs 强制结束: eventType=%s id=%s",
                    entry.elapsed, tostring(entry.eventType), tostring(entry.id)))
                finished = true
            end
        end

        if finished then
            print(string.format("[AnimQueue] ✓ DONE eventType=%s id=%s elapsed=%.2fs pending=%d",
                tostring(entry.eventType), tostring(entry.id), entry.elapsed, #self._entries))
            local cb = entry.onComplete
            self._currentEntry = nil
            if cb then cb() end
        end
    end

    --- 队列是否为空（且没有当前播放的动画）
    ---@return boolean
    function queue:isEmpty()
        return self._currentEntry == nil and #self._entries == 0
    end

    --- 当前播放条目的描述字符串（用于诊断日志）
    ---@return string
    function queue:currentEntryInfo()
        if not self._currentEntry then
            return string.format("idle(pending=%d)", #self._entries)
        end
        local e = self._currentEntry
        return string.format("eventType=%s id=%s elapsed=%.2fs pending=%d",
            tostring(e.eventType), tostring(e.id), e.elapsed or 0, #self._entries)
    end

    --- 当前队列长度（含正在播放的）
    ---@return number
    function queue:size()
        local n = #self._entries
        if self._currentEntry then n = n + 1 end
        return n
    end

    --- 清空所有动画（快进模式用）
    function queue:clear()
        -- 触发所有 onComplete 回调以保持状态一致
        if self._currentEntry and self._currentEntry.onComplete then
            self._currentEntry.onComplete()
        end
        for _, entry in ipairs(self._entries) do
            if entry.onComplete then
                entry.onComplete()
            end
        end
        self._currentEntry = nil
        self._entries = {}
    end

    --- 暂停/恢复
    function queue:pause()
        self._paused = true
    end

    function queue:resume()
        self._paused = false
    end

    return queue
end

return AnimQueue
