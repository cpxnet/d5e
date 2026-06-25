---============================================================
--- AttackContext - 攻击检定上下文
---============================================================

local RuleContext = require("battle.rule.RuleContext")

local AttackContext = {}

---@param attacker table Entity
---@param defender table Entity
---@param weapon table|nil WeaponData
---@param isSpellAttack boolean|nil
---@param overrideAttackBonus number|nil 覆盖攻击加值（法术攻击时传入 spellAttackBonus）
---@return table
function AttackContext.new(attacker, defender, weapon, isSpellAttack, overrideAttackBonus)
    local ctx = RuleContext.new("AttackContext")

    ctx.attacker = attacker
    ctx.defender = defender
    ctx.weapon = weapon
    ctx.isSpellAttack = isSpellAttack or false

    -- 计算攻击加值: 优先使用显式传入值, 否则读取角色数据
    local charComp = attacker:character()
    if overrideAttackBonus then
        ctx.attackBonus = overrideAttackBonus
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
