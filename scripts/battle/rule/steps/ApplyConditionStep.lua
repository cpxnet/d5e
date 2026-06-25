---============================================================
--- ApplyConditionStep - 施加状态效果
--- 根据 conditionId 从 condition_templates 查找并创建 Condition 实例
---============================================================

local BattleBase = require("battle.BattleBase")

local ApplyConditionStep = {}

---@param source table|nil Entity 施加来源（可 nil，如陷阱）
---@param target table Entity 目标
---@param conditionId string 条件模板 ID（对应 condition_templates 表的 key）
---@param params table|nil 额外参数 {duration, dc, concentration, ...}
---@return table IRuleStep
function ApplyConditionStep.new(source, target, conditionId, params)
    params = params or {}
    local step = {
        _type = "ApplyConditionStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 懒加载 condition 模板注册表
        local ConditionRegistry = require("battle.condition.ConditionRegistry")

        local factory = ConditionRegistry.get(conditionId)
        if not factory then
            logger:warn(string.format("未知 Condition: %s", conditionId))
            return
        end

        -- 创建 Condition 实例
        local condition = factory(target, source, params)

        -- 存储 repeatSave 数据（用于回合结束重骰豁免）
        if params.repeatSave then
            condition.repeatSave = params.repeatSave
        end

        -- 挂载到目标
        local condComp = target:conditions()
        if not condComp then
            logger:warn(target.name .. " 没有 ConditionComp")
            return
        end
        condComp:add(condition)

        logger:info(string.format(
            "%s 获得状态: %s%s",
            target.name, conditionId,
            params.duration and string.format(" (%d回合)", params.duration) or ""
        ))
        -- UI 日志
        local durationStr = params.duration and string.format(" (%d回合)", params.duration) or ""
        local sourceStr = source and source.name or "效果"
        world:log(string.format("%s 获得状态: %s%s (来源:%s)",
            target.name, conditionId, durationStr, sourceStr))

        -- 发布事件
        world.eventBus:publish({
            _type = "ConditionAppliedEvent",
            instanceId = BattleBase.nextId(),
            target = target,
            source = source,
            conditionId = conditionId,
            condition = condition,
            needsPresentation = true,
        })

        -- 如果是集中维持法术，标记集中
        if params.concentration and source then
            -- 记录施法者正在集中的 condition 引用
            local casterCondComp = source:conditions()
            if casterCondComp then
                local ConcentrationCondition = require("battle.condition.conditions.ConcentrationCondition")
                local concCond = ConcentrationCondition.new(source, condition, target)
                casterCondComp:add(concCond)
                logger:debug(string.format(
                    "%s 开始集中维持 %s (目标: %s)",
                    source.name, conditionId, target.name
                ))
            end
        end
    end

    return step
end

return ApplyConditionStep
