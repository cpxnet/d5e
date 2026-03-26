---============================================================
--- ConditionBase - 状态效果基类
--- 所有 Condition 通过此工厂创建基础结构
---
--- ICondition 约定：
---   _type: string               -- "ICondition"
---   conditionType: string       -- 具体类型标识（如 "frightened", "blessed"）
---   instanceId: number
---   interest: number            -- ConditionInterest 位掩码组合
---   isExpired: boolean
---   source: Entity|nil          -- 施加来源
---   target: Entity              -- 承受者
---   duration: number|nil        -- 剩余回合数（nil=永久）
---   modify(ctx): function       -- 修饰 RuleContext
---   onTurnStart(entity): function|nil  -- 回合开始效果
---   onTurnEnd(entity): function|nil    -- 回合结束效果
---============================================================

local BattleBase = require("battle.BattleBase")

local ConditionBase = {}

---@param conditionType string 条件类型 ID
---@param target table Entity
---@param source table|nil Entity
---@param params table 参数 {interest, duration, ...}
---@return table ICondition
function ConditionBase.new(conditionType, target, source, params)
    params = params or {}

    local cond = {
        _type = "ICondition",
        conditionType = conditionType,
        instanceId = BattleBase.nextId(),
        interest = params.interest or 0,
        isExpired = false,
        source = source,
        target = target,
        duration = params.duration,  -- nil = 永久
        data = params.data or {},    -- 额外数据存储
    }

    --- 默认 modify（子类覆盖）
    function cond:modify(ctx)
        -- 子类实现具体修饰逻辑
    end

    --- 默认回合开始（子类覆盖）
    function cond:onTurnStart(entity)
        -- 减少持续时间
        if self.duration then
            self.duration = self.duration - 1
            if self.duration <= 0 then
                self.isExpired = true
            end
        end
    end

    --- 默认回合结束（子类覆盖）
    function cond:onTurnEnd(entity)
        -- 子类可覆盖
    end

    return cond
end

return ConditionBase
