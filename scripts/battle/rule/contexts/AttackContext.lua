---============================================================
--- AttackContext - 攻击检定上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local AttackContext = {}

---@param attacker table Entity
---@param defender table Entity
---@param weapon table|nil WeaponData
---@param isSpellAttack boolean|nil
---@return table
function AttackContext.new(attacker, defender, weapon, isSpellAttack)
    local ctx = RuleContext.new("AttackContext")

    ctx.attacker = attacker
    ctx.defender = defender
    ctx.weapon = weapon
    ctx.isSpellAttack = isSpellAttack or false

    -- 计算攻击加值
    local charComp = attacker:character()
    if isSpellAttack then
        ctx.attackBonus = charComp.attackBonus or 0
    else
        ctx.attackBonus = charComp.attackBonus or 0
    end

    -- 防御方 AC 加值（Condition 可修饰）
    ctx.defenderACBonus = 0

    -- 检定结果（execute 中填充）
    ctx.attackRoll = 0
    ctx.isCritical = false
    ctx.isHit = false

    -- 优势/劣势（Condition 可修饰）
    ctx.hasAdvantage = false
    ctx.hasDisadvantage = false

    return ctx
end

return AttackContext
