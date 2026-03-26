-- ============================================================================
-- StatusEffects.lua — 状态效果系统 (DnD 5e)
-- 应用/移除/回合计时/专注检定/效果逻辑
-- ============================================================================

local DnD = require("DnDRules")

local SE = {}

-- ============================================================================
-- 状态效果定义
-- ============================================================================

---@alias StatusType
---| "frightened"       恐惧: 攻击劣势, 不能接近恐惧源
---| "poisoned"         中毒: 攻击和能力检定劣势
---| "hexed"            妖术: 每次命中+1d6黯蚀
---| "blessed"          祝福: 攻击和豁免+1d4
---| "banished"         放逐: 丧失行动
---| "invisible"        隐身: 攻击优势, 被攻击劣势
---| "paralyzed"        麻痹: 无法行动, 被自动暴击
---| "bestow_curse"     降咒: 攻击和豁免劣势
---| "polymorphed"      变形: 属性替换
---| "shield_of_faith"  信仰护盾: +2 AC
---| "guiding_bolt"     指引箭矢: 下次攻击获得优势
---| "spirit_guardians" 灵体守卫: 15ft光环
---| "synaptic_static"  突触静电: -1d6攻击/能力检定
---| "phantasmal_killer" 幻影杀手: 恐惧+每回合4d10
---| "ray_of_enfeeblement" 衰弱射线: 武器伤害减半
---| "vicious_mockery"  恶毒嘲讽: 攻击劣势1回合
---| "slow"             减速: 速度-2格

-- 增益/减益分类
SE.BUFFS = {
    blessed = true,
    shield_of_faith = true,
    guiding_bolt = true,
    spirit_guardians = true,
    invisible = true,
}

SE.DEBUFFS = {
    frightened = true,
    poisoned = true,
    hexed = true,
    banished = true,
    paralyzed = true,
    bestow_curse = true,
    polymorphed = true,
    synaptic_static = true,
    phantasmal_killer = true,
    ray_of_enfeeblement = true,
    vicious_mockery = true,
    slow = true,
}

-- 中文显示名
SE.NAMES = {
    frightened = "恐惧",
    poisoned = "中毒",
    hexed = "诅咒",
    blessed = "祝福",
    banished = "放逐",
    invisible = "隐身",
    paralyzed = "麻痹",
    bestow_curse = "降咒",
    polymorphed = "变形",
    shield_of_faith = "信仰护盾",
    guiding_bolt = "光引",
    spirit_guardians = "灵体守卫",
    synaptic_static = "突触静电",
    phantasmal_killer = "幻影杀手",
    ray_of_enfeeblement = "衰弱射线",
    vicious_mockery = "嘲讽",
    slow = "减速",
}

-- 回调 (由 BattleManager 设置)
SE.onLog = nil             -- function(msg)
SE.onCharacterUpdate = nil -- function(character)

-- ============================================================================
-- 核心 API
-- ============================================================================

---应用状态效果到角色
---@param character table
---@param effectType string StatusType
---@param opts table|nil {duration, source, saveDC, saveType, concentration, casterRef}
---@return boolean applied 是否成功应用
function SE.Apply(character, effectType, opts)
    opts = opts or {}

    -- 检查是否已存在同类效果 (不叠加, 刷新持续时间)
    for _, existing in ipairs(character.statusEffects) do
        if existing.type == effectType then
            -- 刷新持续时间
            if opts.duration then
                existing.duration = opts.duration
            end
            SE.Log(string.format("%s 的 %s 效果已刷新",
                character.name, SE.NAMES[effectType] or effectType))
            return true
        end
    end

    local effect = {
        type = effectType,
        duration = opts.duration or -1,    -- -1 = 无限 (需专注或手动移除)
        source = opts.source or "unknown",
        saveDC = opts.saveDC or 0,
        saveType = opts.saveType or nil,
        concentration = opts.concentration or false,
        casterRef = opts.casterRef or nil,  -- 施法者引用 (用于专注追踪)
        roundApplied = opts.roundApplied or 0,
    }

    table.insert(character.statusEffects, effect)

    -- 应用即时效果
    SE.ApplyImmediate(character, effect)

    SE.Log(string.format("%s 受到 %s 效果! (来源: %s%s)",
        character.name,
        SE.NAMES[effectType] or effectType,
        effect.source,
        effect.duration > 0 and (", " .. effect.duration .. "回合") or ""))

    if SE.onCharacterUpdate then
        SE.onCharacterUpdate(character)
    end

    return true
end

---移除角色的指定状态效果
---@param character table
---@param effectType string
---@param silent boolean|nil 不输出日志
function SE.Remove(character, effectType, silent)
    for i = #character.statusEffects, 1, -1 do
        if character.statusEffects[i].type == effectType then
            local effect = character.statusEffects[i]

            -- 移除即时效果的回退
            SE.RemoveImmediate(character, effect)

            table.remove(character.statusEffects, i)

            if not silent then
                SE.Log(string.format("%s 的 %s 效果消失了",
                    character.name, SE.NAMES[effectType] or effectType))
            end

            if SE.onCharacterUpdate then
                SE.onCharacterUpdate(character)
            end
            return
        end
    end
end

---移除角色的所有状态效果
---@param character table
function SE.RemoveAll(character)
    for i = #character.statusEffects, 1, -1 do
        local effect = character.statusEffects[i]
        SE.RemoveImmediate(character, effect)
    end
    character.statusEffects = {}
    if SE.onCharacterUpdate then
        SE.onCharacterUpdate(character)
    end
end

---检查角色是否有某效果
---@param character table
---@param effectType string
---@return boolean
function SE.Has(character, effectType)
    for _, e in ipairs(character.statusEffects) do
        if e.type == effectType then
            return true
        end
    end
    return false
end

---获取角色的某个效果数据
---@param character table
---@param effectType string
---@return table|nil
function SE.Get(character, effectType)
    for _, e in ipairs(character.statusEffects) do
        if e.type == effectType then
            return e
        end
    end
    return nil
end

-- ============================================================================
-- 即时效果 (应用/移除时触发)
-- ============================================================================

---应用状态时的即时效果
---@param character table
---@param effect table
function SE.ApplyImmediate(character, effect)
    if effect.type == "shield_of_faith" then
        character.ac = character.ac + 2
    elseif effect.type == "slow" then
        character.speed = math.max(1, character.speed - 2)
    elseif effect.type == "banished" then
        -- 放逐: 标记无法行动 (BM 在回合开始时检查)
        character._banished = true
    end
end

---移除状态时的回退效果
---@param character table
---@param effect table
function SE.RemoveImmediate(character, effect)
    if effect.type == "shield_of_faith" then
        character.ac = character.ac - 2
    elseif effect.type == "slow" then
        character.speed = character.speed + 2
    elseif effect.type == "banished" then
        character._banished = false
    elseif effect.type == "invisible" or effect.type == "ethereal" then
        -- 标记需要恢复可见 (由 BM/VFX 层读取并执行视觉恢复)
        character._needsVisibilityRestore = true
    end
end

-- ============================================================================
-- 回合计时 (每回合开始时调用)
-- ============================================================================

---角色回合开始时处理所有状态效果的 tick
---@param character table
---@param roundNumber number 当前轮数
---@return table logs 产生的日志列表
function SE.OnTurnStart(character, roundNumber)
    local logs = {}
    local toRemove = {}

    for _, effect in ipairs(character.statusEffects) do
        -- 回合开始时的效果
        local effectLog = SE.OnEffectTurnStart(character, effect)
        if effectLog then
            table.insert(logs, effectLog)
        end

        -- 持续时间倒计时
        if effect.duration > 0 then
            effect.duration = effect.duration - 1
            if effect.duration <= 0 then
                table.insert(toRemove, effect.type)
                table.insert(logs, string.format("%s 的 %s 效果到期消失",
                    character.name, SE.NAMES[effect.type] or effect.type))
            end
        end

        -- 回合末豁免检定 (paralyzed, bestow_curse 等)
        if effect.saveType and effect.saveDC and effect.saveDC > 0 then
            -- 标记为需要回合末豁免 (由 BM 在回合结束时调用)
            effect._needsEndSave = true
        end
    end

    -- 移除过期效果
    for _, effectType in ipairs(toRemove) do
        SE.Remove(character, effectType)
    end

    return logs
end

---具体效果的回合开始逻辑
---@param character table
---@param effect table
---@return string|nil log
function SE.OnEffectTurnStart(character, effect)
    if effect.type == "phantasmal_killer" then
        -- 每回合开始受到 4d10 心灵伤害
        local dmg = DnD.RollMultiple(4, 10)
        DnD.ApplyDamage(character, dmg)
        return string.format("  幻影杀手对 %s 造成 %d 点心灵伤害!", character.name, dmg)
    elseif effect.type == "poisoned" then
        -- 中毒 tick 伤害 (可选)
        return nil
    end
    return nil
end

-- ============================================================================
-- 回合末豁免 (某些效果允许回合末重新豁免)
-- ============================================================================

---角色回合结束时处理需要重新豁免的效果
---@param character table
---@return table logs
function SE.OnTurnEnd(character)
    local logs = {}
    local toRemove = {}

    for _, effect in ipairs(character.statusEffects) do
        if effect._needsEndSave and effect.saveType and effect.saveDC > 0 then
            local hasMR = character.magicResistance or false
            local saveResult = DnD.SavingThrow(character, effect.saveType, effect.saveDC, hasMR)
            local mrStr = hasMR and "(魔法抗性)" or ""
            if saveResult.success then
                table.insert(toRemove, effect.type)
                table.insert(logs, string.format("  %s %s豁免%s: d20=%d+%d=%d vs DC%d 成功! %s 效果解除",
                    character.name,
                    DnD.SaveTypeName(effect.saveType), mrStr,
                    saveResult.natural, saveResult.modifier, saveResult.total, effect.saveDC,
                    SE.NAMES[effect.type] or effect.type))
            else
                table.insert(logs, string.format("  %s %s豁免%s: d20=%d+%d=%d vs DC%d 失败! %s 持续",
                    character.name,
                    DnD.SaveTypeName(effect.saveType), mrStr,
                    saveResult.natural, saveResult.modifier, saveResult.total, effect.saveDC,
                    SE.NAMES[effect.type] or effect.type))
            end
        end
    end

    for _, effectType in ipairs(toRemove) do
        SE.Remove(character, effectType, true)  -- silent, 日志已在上面输出
    end

    return logs
end

-- ============================================================================
-- 专注系统
-- ============================================================================

---当专注施法者受到伤害时检查专注是否被打断
---@param caster table 专注施法者
---@param damage number 受到的伤害量
---@return boolean concentrationBroken 是否失去专注
---@return string|nil log 日志信息
function SE.ConcentrationCheck(caster, damage)
    -- 查找该施法者正在专注的效果 (可能在多个目标身上)
    local concentratingOnType = caster._concentratingOn
    if not concentratingOnType then
        return false, nil
    end

    local held, total, natural = true, 0, 0
    local dc = math.max(10, math.floor(damage / 2))

    -- 专注豁免 = CON 豁免
    local saveResult = DnD.SavingThrow(caster, "con", dc)
    held = saveResult.success
    total = saveResult.total
    natural = saveResult.natural

    local log
    if held then
        log = string.format("%s 专注豁免: d20=%d+%d=%d vs DC%d 成功! 保持 %s 专注",
            caster.name, natural, saveResult.modifier, total, dc,
            SE.NAMES[concentratingOnType] or concentratingOnType)
    else
        log = string.format("%s 专注豁免: d20=%d+%d=%d vs DC%d 失败! 失去 %s 专注!",
            caster.name, natural, saveResult.modifier, total, dc,
            SE.NAMES[concentratingOnType] or concentratingOnType)
        SE.BreakConcentration(caster)
    end

    return not held, log
end

---打断专注, 移除所有由该施法者专注维持的效果
---@param caster table
function SE.BreakConcentration(caster)
    local effectType = caster._concentratingOn
    if not effectType then return end

    caster._concentratingOn = nil

    -- 移除目标身上由该施法者专注维持的效果
    if caster._concentrationTargets then
        for _, target in ipairs(caster._concentrationTargets) do
            if target.alive then
                SE.Remove(target, effectType)
            end
        end
        caster._concentrationTargets = nil
    end

    SE.Log(string.format("%s 失去了对 %s 的专注",
        caster.name, SE.NAMES[effectType] or effectType))
end

---开始专注一个法术 (应用效果前调用)
---如果已在专注别的法术, 先打断旧专注
---@param caster table
---@param effectType string
---@param targets table 受影响的目标列表
function SE.StartConcentration(caster, effectType, targets)
    -- 如果已在专注, 打断旧的
    if caster._concentratingOn then
        SE.Log(string.format("%s 切换专注: %s → %s",
            caster.name,
            SE.NAMES[caster._concentratingOn] or caster._concentratingOn,
            SE.NAMES[effectType] or effectType))
        SE.BreakConcentration(caster)
    end

    caster._concentratingOn = effectType
    caster._concentrationTargets = targets or {}
end

---检查角色是否在专注
---@param character table
---@return boolean
function SE.IsConcentrating(character)
    return character._concentratingOn ~= nil
end

---获取角色正在专注的效果类型
---@param character table
---@return string|nil
function SE.GetConcentratingOn(character)
    return character._concentratingOn
end

-- ============================================================================
-- 战斗修正查询 (BM 在攻击/豁免时调用)
-- ============================================================================

---获取攻击修正
---@param attacker table
---@param target table
---@return boolean|nil advantage, boolean|nil disadvantage
function SE.GetAttackModifiers(attacker, target)
    local advantage = false
    local disadvantage = false

    -- 攻击者效果
    if SE.Has(attacker, "frightened") then disadvantage = true end
    if SE.Has(attacker, "poisoned") then disadvantage = true end
    if SE.Has(attacker, "vicious_mockery") then disadvantage = true end
    if SE.Has(attacker, "invisible") then advantage = true end
    if SE.Has(attacker, "bestow_curse") then disadvantage = true end

    -- 目标效果
    if SE.Has(target, "invisible") then disadvantage = true end
    if SE.Has(target, "paralyzed") then advantage = true end
    if SE.Has(target, "guiding_bolt") then
        advantage = true
        SE.Remove(target, "guiding_bolt")  -- 消耗后移除
    end

    return advantage, disadvantage
end

---获取豁免修正
---@param character table
---@return number bonus 额外加值
function SE.GetSaveBonus(character)
    local bonus = 0
    if SE.Has(character, "blessed") then
        bonus = bonus + DnD.Roll(4)  -- +1d4
    end
    if SE.Has(character, "synaptic_static") then
        bonus = bonus - DnD.Roll(6)  -- -1d6
    end
    return bonus
end

---检查角色是否可以行动 (受放逐/麻痹等控制)
---@param character table
---@return boolean canAct
---@return string|nil reason
function SE.CanAct(character)
    if SE.Has(character, "banished") then
        return false, "被放逐到半位面, 无法行动"
    end
    if SE.Has(character, "paralyzed") then
        return false, "被麻痹, 无法行动"
    end
    return true, nil
end

---检查角色是否可以移动
---@param character table
---@return boolean canMove
function SE.CanMove(character)
    if SE.Has(character, "banished") then return false end
    if SE.Has(character, "paralyzed") then return false end
    return true
end

---获取角色的额外攻击伤害 (如 hex)
---@param attacker table
---@param target table
---@return number bonusDamage
function SE.GetBonusAttackDamage(attacker, target)
    local bonus = 0
    if SE.Has(target, "hexed") then
        bonus = bonus + DnD.Roll(6)  -- 妖术: +1d6 黯蚀
    end
    return bonus
end

-- ============================================================================
-- 日志
-- ============================================================================

function SE.Log(msg)
    print("[SE] " .. msg)
    if SE.onLog then
        SE.onLog(msg)
    end
end

return SE
