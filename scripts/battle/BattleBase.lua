---============================================================
--- BattleBase - InstanceId 生成器 + 全局常量
--- 所有战斗对象（Entity, Component, Command, Step, Context, Condition, Event）
--- 创建时都通过 BattleBase.nextId() 获取唯一 InstanceId
---============================================================

local BattleBase = {}

local _nextId = 0

--- 获取下一个全局唯一 InstanceId
---@return number
function BattleBase.nextId()
    _nextId = _nextId + 1
    return _nextId
end

--- 重置 Id 计数器（新战斗开始时调用）
function BattleBase.reset()
    _nextId = 0
end

--- 获取当前 Id 值（调试用）
---@return number
function BattleBase.currentId()
    return _nextId
end

--------------------------------------------------------------
-- 属性索引常量（Lua 数组从 1 开始）
--------------------------------------------------------------
BattleBase.AbilityIndex = {
    STR = 1, DEX = 2, CON = 3,
    INT = 4, WIS = 5, CHA = 6,
}

--------------------------------------------------------------
-- Condition Interest 位掩码
--------------------------------------------------------------
BattleBase.ConditionInterest = {
    ATTACK = 1,
    DAMAGE = 2,
    SAVE   = 4,
    MOVE   = 8,
    TURN   = 16,
    HEAL   = 32,
}

--------------------------------------------------------------
-- DeclareCommand 状态
--------------------------------------------------------------
BattleBase.DeclareState = {
    DECLARING = "declaring",
    PENDING   = "pending",
    APPROVED  = "approved",
    REJECTED  = "rejected",
}

--------------------------------------------------------------
-- BattleWorld 状态
--------------------------------------------------------------
BattleBase.WorldState = {
    RUNNING              = "running",
    WAITING_PRESENTATION = "waitingPresentation",
    ENDING               = "ending",
}

--------------------------------------------------------------
-- 资源类型
--------------------------------------------------------------
BattleBase.ResourceType = {
    ACTION       = "action",
    BONUS_ACTION = "bonusAction",
    REACTION     = "reaction",
    MOVEMENT     = "movement",
    SPELL_SLOT   = "spellSlot",
}

return BattleBase
