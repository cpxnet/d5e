---============================================================
--- BattleLogger - 战斗日志系统
--- 记录所有战斗事件，支持分级输出和日志回溯
---============================================================

local BattleBase = require("battle.BattleBase")

local BattleLogger = {}

local LOG_LEVEL = {
    DEBUG = 1,
    INFO  = 2,
    WARN  = 3,
    ERROR = 4,
}

BattleLogger.LOG_LEVEL = LOG_LEVEL

---@param config table|nil
---@return table
function BattleLogger.new(config)
    config = config or {}
    -- 支持字符串形式: "debug"/"info"/"warn"/"error"
    local lvl = config.level or LOG_LEVEL.DEBUG
    if type(lvl) == "string" then
        lvl = LOG_LEVEL[string.upper(lvl)] or LOG_LEVEL.DEBUG
    end
    local logger = {
        _type = "BattleLogger",
        instanceId = BattleBase.nextId(),
        _level = lvl,
        _history = {},
        _frameId = 0,
    }

    --- 设置当前帧号（BattleWorld 每帧调用）
    function logger:setFrameId(frameId)
        self._frameId = frameId
    end

    --- 通用日志记录
    ---@param level number
    ---@param msg string
    function logger:_record(level, msg)
        if level < self._level then return end
        local entry = {
            frame = self._frameId,
            level = level,
            message = msg,
        }
        table.insert(self._history, entry)

        -- 同时输出到控制台
        local prefix = ""
        if level == LOG_LEVEL.DEBUG then prefix = "[DEBUG]"
        elseif level == LOG_LEVEL.INFO then prefix = "[INFO]"
        elseif level == LOG_LEVEL.WARN then prefix = "[WARN]"
        elseif level == LOG_LEVEL.ERROR then prefix = "[ERROR]"
        end
        print(string.format("F%03d %s %s", self._frameId, prefix, msg))
    end

    function logger:debug(msg) self:_record(LOG_LEVEL.DEBUG, msg) end
    function logger:info(msg)  self:_record(LOG_LEVEL.INFO, msg) end
    function logger:warn(msg)  self:_record(LOG_LEVEL.WARN, msg) end
    function logger:error(msg) self:_record(LOG_LEVEL.ERROR, msg) end

    --- 兼容旧接口
    function logger:log(msg) self:info(msg) end

    --- 获取日志历史
    ---@return table[]
    function logger:getHistory()
        return self._history
    end

    --- 清空日志
    function logger:clear()
        self._history = {}
    end

    return logger
end

return BattleLogger
