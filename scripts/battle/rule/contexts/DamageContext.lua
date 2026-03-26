---============================================================
--- DamageContext - 伤害结算上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local DamageContext = {}

---@param source table Entity
---@param target table Entity
---@param damages table[] {type:string, amount:number}[]
---@return table
function DamageContext.new(source, target, damages)
    local ctx = RuleContext.new("DamageContext")

    ctx.source = source
    ctx.target = target
    ctx.damages = damages   -- [{type="slashing", amount=8}, ...]

    ctx.isReactive = false  -- 是否为反伤
    ctx.isMeleeHit = false  -- 是否近战命中
    ctx.isCritical = false  -- 是否暴击

    -- Condition 可修饰的倍率
    ctx.damageMultiplier = 1.0  -- 抗性=0.5, 易伤=2.0

    return ctx
end

return DamageContext
