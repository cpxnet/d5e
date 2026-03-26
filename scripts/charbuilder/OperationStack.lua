-- ============================================================================
-- OperationStack.lua — 撤销/重做栈
-- 基于 BuildCharacterComp 序列化快照实现
-- ============================================================================

local OperationStack = {}
OperationStack.__index = OperationStack

--- 创建新的操作栈
---@param maxSize number|nil 最大历史记录数 (默认 50)
---@return table
function OperationStack.New(maxSize)
    local self = setmetatable({}, OperationStack)
    self.undoStack = {}   -- 旧状态快照
    self.redoStack = {}   -- 被撤销的状态快照
    self.maxSize = maxSize or 50
    return self
end

--- 深拷贝 table (用于快照)
---@param t table
---@return table
local function deepCopy(t)
    if type(t) ~= "table" then return t end
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = deepCopy(v)
    end
    return copy
end

--- 记录当前状态 (在执行操作前调用)
---@param buildComp table BuildCharacterComp instance
function OperationStack:push(buildComp)
    local snapshot = deepCopy(buildComp:serialize())
    table.insert(self.undoStack, snapshot)
    -- 新操作清空 redo 栈
    self.redoStack = {}
    -- 限制大小
    while #self.undoStack > self.maxSize do
        table.remove(self.undoStack, 1)
    end
end

--- 撤销 (返回上一个快照数据)
---@param currentComp table 当前 BuildCharacterComp, 用于存入 redo
---@return table|nil 上一个快照的序列化数据
function OperationStack:undo(currentComp)
    if #self.undoStack == 0 then return nil end
    -- 当前状态存入 redo
    table.insert(self.redoStack, deepCopy(currentComp:serialize()))
    -- 弹出 undo
    local snapshot = table.remove(self.undoStack)
    return snapshot
end

--- 重做 (返回被撤销的快照数据)
---@param currentComp table
---@return table|nil
function OperationStack:redo(currentComp)
    if #self.redoStack == 0 then return nil end
    -- 当前状态存入 undo
    table.insert(self.undoStack, deepCopy(currentComp:serialize()))
    -- 弹出 redo
    local snapshot = table.remove(self.redoStack)
    return snapshot
end

--- 是否可撤销
---@return boolean
function OperationStack:canUndo()
    return #self.undoStack > 0
end

--- 是否可重做
---@return boolean
function OperationStack:canRedo()
    return #self.redoStack > 0
end

--- 清空所有历史
function OperationStack:clear()
    self.undoStack = {}
    self.redoStack = {}
end

return OperationStack
