---============================================================
--- ConditionRegistry - 状态效果注册表
--- 集中管理所有 Condition 工厂函数
--- 使用方式：ConditionRegistry.get("frightened") → factory(target, source, params)
---============================================================

local ConditionRegistry = {}

local _factories = {}

--- 注册 Condition 工厂
---@param conditionType string
---@param factory function(target, source, params): ICondition
function ConditionRegistry.register(conditionType, factory)
    _factories[conditionType] = factory
end

--- 获取 Condition 工厂
---@param conditionType string
---@return function|nil
function ConditionRegistry.get(conditionType)
    return _factories[conditionType]
end

--- 检查是否已注册
---@param conditionType string
---@return boolean
function ConditionRegistry.has(conditionType)
    return _factories[conditionType] ~= nil
end

--- 获取所有已注册的类型名
---@return string[]
function ConditionRegistry.listTypes()
    local types = {}
    for k, _ in pairs(_factories) do
        table.insert(types, k)
    end
    table.sort(types)
    return types
end

--------------------------------------------------------------
-- 自动注册所有内置 Condition
-- 延迟加载，首次调用 get() 时触发
--------------------------------------------------------------
local _initialized = false

local _origGet = ConditionRegistry.get
function ConditionRegistry.get(conditionType)
    if not _initialized then
        _initialized = true
        -- 加载所有内置 Condition（它们在模块顶层调用 ConditionRegistry.register）
        require("battle.condition.conditions.FrightenedCondition")
        require("battle.condition.conditions.BlessedCondition")
        require("battle.condition.conditions.MageArmorCondition")
        require("battle.condition.conditions.ShieldCondition")
        require("battle.condition.conditions.ConcentrationCondition")
        require("battle.condition.conditions.InvisibleCondition")
        require("battle.condition.conditions.PoisonedCondition")
        require("battle.condition.conditions.HexedCondition")
        require("battle.condition.conditions.StunnedCondition")
        require("battle.condition.conditions.ParalyzedCondition")
        require("battle.condition.conditions.BlindedCondition")
        require("battle.condition.conditions.ProneCondition")
        require("battle.condition.conditions.RestrainedCondition")
        require("battle.condition.conditions.UnconsciousCondition")
        -- 法术/效果相关 Condition
        require("battle.condition.conditions.ShieldOfFaithCondition")
        require("battle.condition.conditions.ViciousMockeryCondition")
        require("battle.condition.conditions.GuidingBoltCondition")
        require("battle.condition.conditions.BanishedCondition")
        require("battle.condition.conditions.BestowCurseCondition")
        require("battle.condition.conditions.SpiritGuardiansCondition")
        require("battle.condition.conditions.SynapticStaticCondition")
        require("battle.condition.conditions.RayOfEnfeeblementCondition")
        require("battle.condition.conditions.PhantasmalKillerCondition")
        require("battle.condition.conditions.SlowCondition")
    end
    return _factories[conditionType]
end

return ConditionRegistry
