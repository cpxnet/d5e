-- ============================================================================
-- DnDRules.lua — DnD 5e 核心规则引擎 (Level 9 鬼婆集会版)
-- 纯数据 + 纯逻辑，不依赖任何引擎 API
-- ============================================================================

local DnD = {}

-- ============================================================================
-- 骰子系统
-- ============================================================================

---投一个骰子
---@param sides number 骰子面数
---@return number
function DnD.Roll(sides)
    return math.random(1, sides)
end

---投多个骰子并求和
---@param count number 骰子数量
---@param sides number 骰子面数
---@return number total, table rolls
function DnD.RollMultiple(count, sides)
    local total = 0
    local rolls = {}
    for i = 1, count do
        local r = math.random(1, sides)
        rolls[i] = r
        total = total + r
    end
    return total, rolls
end

---计算属性修正值
---@param score number 属性值
---@return number
function DnD.Modifier(score)
    return math.floor((score - 10) / 2)
end

---优势掷骰 (掷两次取高)
---@param sides number
---@return number result, number roll1, number roll2
function DnD.RollAdvantage(sides)
    local r1 = math.random(1, sides)
    local r2 = math.random(1, sides)
    return math.max(r1, r2), r1, r2
end

---劣势掷骰 (掷两次取低)
---@param sides number
---@return number result, number roll1, number roll2
function DnD.RollDisadvantage(sides)
    local r1 = math.random(1, sides)
    local r2 = math.random(1, sides)
    return math.min(r1, r2), r1, r2
end

-- ============================================================================
-- 法术位系统
-- ============================================================================

---创建多级法术位表
---@param slots table 如 {4,3,3,1} 表示1级4个,2级3个,3级3个,4级1个
---@return table
function DnD.CreateSpellSlots(slots)
    local t = {}
    for level, count in ipairs(slots) do
        t[level] = { cur = count, max = count }
    end
    return t
end

---消耗法术位
---@param character table
---@param level number 法术等级
---@return boolean success
function DnD.ConsumeSpellSlot(character, level)
    -- 术士契约魔法: 固定等级的独立位
    if character.pactSlots and character.pactSlots.cur > 0 then
        -- 契约位可用于任何等级 <= pact level 的法术
        if level <= character.pactSlots.level then
            character.pactSlots.cur = character.pactSlots.cur - 1
            return true
        end
    end
    -- 普通法术位
    if character.spellSlots and character.spellSlots[level] then
        if character.spellSlots[level].cur > 0 then
            character.spellSlots[level].cur = character.spellSlots[level].cur - 1
            return true
        end
    end
    -- 尝试使用更高级别的位
    if character.spellSlots then
        for lv = level + 1, 9 do
            if character.spellSlots[lv] and character.spellSlots[lv].cur > 0 then
                character.spellSlots[lv].cur = character.spellSlots[lv].cur - 1
                return true
            end
        end
    end
    return false
end

---检查是否有可用法术位 (指定等级或更高)
---@param character table
---@param level number
---@return boolean
function DnD.HasSpellSlot(character, level)
    if character.pactSlots and character.pactSlots.cur > 0 and level <= character.pactSlots.level then
        return true
    end
    if character.spellSlots then
        for lv = level, 9 do
            if character.spellSlots[lv] and character.spellSlots[lv].cur > 0 then
                return true
            end
        end
    end
    return false
end

---获取可用于某法术的最低可用法术位等级
---@param character table
---@param minLevel number
---@return number|nil
function DnD.GetLowestAvailableSlotLevel(character, minLevel)
    if character.spellSlots then
        for lv = minLevel, 9 do
            if character.spellSlots[lv] and character.spellSlots[lv].cur > 0 then
                return lv
            end
        end
    end
    if character.pactSlots and character.pactSlots.cur > 0 and minLevel <= character.pactSlots.level then
        return character.pactSlots.level
    end
    return nil
end

---获取所有可用于施放某法术的位等级列表
---@param character table
---@param minLevel number
---@return table levels
function DnD.GetAvailableSlotLevels(character, minLevel)
    local levels = {}
    if character.spellSlots then
        for lv = minLevel, 9 do
            if character.spellSlots[lv] and character.spellSlots[lv].cur > 0 then
                table.insert(levels, lv)
            end
        end
    end
    if character.pactSlots and character.pactSlots.cur > 0 and minLevel <= character.pactSlots.level then
        -- 避免重复
        local pactLv = character.pactSlots.level
        local found = false
        for _, lv in ipairs(levels) do
            if lv == pactLv then found = true; break end
        end
        if not found then
            table.insert(levels, pactLv)
            table.sort(levels)
        end
    end
    return levels
end

-- ============================================================================
-- 集会法术位 (共享池)
-- ============================================================================

---创建集会共享法术位
---@return table
function DnD.CreateCovenSlots()
    return {
        [3] = { cur = 3, max = 3 },  -- 3环: 法术反制, 闪电箭, 降咒
        [4] = { cur = 3, max = 3 },  -- 4环: 变形术, 幻影杀手
        [5] = { cur = 3, max = 3 },  -- 5环: 邪眼术, 占卜术
    }
end

---消耗集会法术位
---@param covenSlots table
---@param level number
---@return boolean
function DnD.ConsumeCovenSlot(covenSlots, level)
    if covenSlots and covenSlots[level] and covenSlots[level].cur > 0 then
        covenSlots[level].cur = covenSlots[level].cur - 1
        return true
    end
    return false
end

-- ============================================================================
-- 先攻检定
-- ============================================================================

---投先攻骰
---@param character table
---@return number initiative, number roll
function DnD.RollInitiative(character)
    local roll = DnD.Roll(20)
    character.initiative = roll + character.dexMod
    return character.initiative, roll
end

-- ============================================================================
-- 回合管理
-- ============================================================================

---回合开始，重置行动资源
---@param character table
function DnD.StartTurn(character)
    character.hasAction = true
    character.hasBonusAction = true
    character.hasReaction = true
    character.movementLeft = character.speed
end

-- ============================================================================
-- 攻击检定
-- ============================================================================

---武器攻击检定
---@param attacker table
---@param weapon table
---@param targetAC number
---@param advantage boolean|nil 优势
---@param disadvantage boolean|nil 劣势
---@return table
function DnD.AttackRoll(attacker, weapon, targetAC, advantage, disadvantage)
    local natural
    local advStr = ""

    -- 优势/劣势互相抵消
    if advantage and disadvantage then
        advantage = false
        disadvantage = false
    end

    if advantage then
        local r1, r2
        natural, r1, r2 = DnD.RollAdvantage(20)
        advStr = string.format("(优势:%d,%d取%d)", r1, r2, natural)
    elseif disadvantage then
        local r1, r2
        natural, r1, r2 = DnD.RollDisadvantage(20)
        advStr = string.format("(劣势:%d,%d取%d)", r1, r2, natural)
    else
        natural = DnD.Roll(20)
    end

    local total = natural + weapon.attackMod
    local critical = (natural == 20)
    local fumble = (natural == 1)

    -- 特殊: 邪术师诅咒扩展暴击范围
    if attacker.hexCursedTarget and attacker.hexCurseCritRange then
        critical = critical or (natural >= attacker.hexCurseCritRange)
    end

    local hit = (not fumble) and (critical or total >= targetAC)

    local result = {
        hit = hit,
        critical = critical,
        fumble = fumble,
        natural = natural,
        total = total,
        damage = 0,
        damageType = weapon.damageType,
        log = "",
    }

    if hit then
        local diceCount = weapon.damageCount
        if critical then diceCount = diceCount * 2 end
        local dmg = 0
        for i = 1, diceCount do
            dmg = dmg + DnD.Roll(weapon.damageDice)
        end
        dmg = dmg + weapon.damageMod
        -- 邪术师诅咒额外伤害
        if attacker.hexCursedTarget and attacker.hexCurseBonusDamage then
            dmg = dmg + attacker.hexCurseBonusDamage
        end
        if dmg < 1 then dmg = 1 end
        result.damage = dmg

        if critical then
            result.log = string.format("%s 用 %s 攻击! %sd20=%d 重击! 造成 %d 点%s伤害",
                attacker.name, weapon.name, advStr, natural, dmg, weapon.damageType)
        else
            result.log = string.format("%s 用 %s 攻击! %sd20=%d+%d=%d vs AC%d 命中! 造成 %d 点%s伤害",
                attacker.name, weapon.name, advStr, natural, weapon.attackMod, total, targetAC, dmg, weapon.damageType)
        end
    else
        if fumble then
            result.log = string.format("%s 用 %s 攻击! %sd20=1 大失败!",
                attacker.name, weapon.name, advStr)
        else
            result.log = string.format("%s 用 %s 攻击! %sd20=%d+%d=%d vs AC%d 未命中",
                attacker.name, weapon.name, advStr, natural, weapon.attackMod, total, targetAC)
        end
    end

    return result
end

-- ============================================================================
-- 法术施放
-- ============================================================================

---施放法术 (通用)
---@param caster table
---@param spell table
---@param target table 主目标
---@param castLevel number|nil 施法等级(升环用)
---@return table
function DnD.CastSpell(caster, spell, target, castLevel)
    castLevel = castLevel or spell.level or 0
    local result = {
        hit = false,
        damage = 0,
        damageType = spell.damageType or "",
        log = "",
        spellName = spell.name,
        castLevel = castLevel,
    }

    if spell.type == "melee_touch" or spell.type == "ranged_attack" then
        -- 法术攻击检定
        local natural = DnD.Roll(20)
        local attackMod = spell.attackMod or (caster.spellAttackMod or 0)
        local total = natural + attackMod
        local critical = (natural == 20)
        local fumble = (natural == 1)
        local hit = (not fumble) and (critical or total >= target.ac)

        result.hit = hit
        result.critical = critical

        if hit then
            local diceCount = spell.damageCount or 0
            -- 升环额外骰子
            if spell.upcastDice and castLevel > (spell.level or 0) then
                diceCount = diceCount + (castLevel - spell.level) * spell.upcastDice
            end
            if critical then diceCount = diceCount * 2 end
            local dmg = 0
            for i = 1, diceCount do
                dmg = dmg + DnD.Roll(spell.damageDice or 6)
            end
            dmg = dmg + (spell.damageMod or 0)
            if dmg < 1 then dmg = 1 end
            result.damage = dmg

            local critStr = critical and " 重击!" or ""
            result.log = string.format("%s 施放 %s! d20=%d+%d=%d vs AC%d 命中!%s 造成 %d 点%s伤害",
                caster.name, spell.name, natural, attackMod, total, target.ac, critStr, dmg, spell.damageType)
        else
            result.log = string.format("%s 施放 %s! d20=%d+%d=%d vs AC%d 未命中",
                caster.name, spell.name, natural, attackMod, total, target.ac)
        end

    elseif spell.type == "save" then
        -- 豁免型法术
        local dc = spell.saveDC or caster.spellSaveDC or 13
        local hasMagicResistance = target.magicResistance or false
        local saveResult = DnD.SavingThrow(target, spell.saveType, dc, hasMagicResistance)

        if saveResult.success then
            -- 半伤法术 (如火球)
            if spell.halfOnSave then
                local dmg = DnD.RollSpellDamage(spell, castLevel)
                dmg = math.floor(dmg / 2)
                if dmg < 1 then dmg = 1 end
                result.hit = true
                result.damage = dmg
                local mrStr = hasMagicResistance and "(魔法抗性:优势)" or ""
                result.log = string.format("%s 施放 %s! %s 进行%s豁免%s: d20=%d+%d=%d vs DC%d 成功! 半伤 %d 点%s伤害",
                    caster.name, spell.name, target.name,
                    DnD.SaveTypeName(spell.saveType), mrStr,
                    saveResult.natural, saveResult.modifier, saveResult.total, dc,
                    dmg, spell.damageType)
            else
                result.hit = false
                result.damage = 0
                local mrStr = hasMagicResistance and "(魔法抗性:优势)" or ""
                result.log = string.format("%s 施放 %s! %s 进行%s豁免%s: d20=%d+%d=%d vs DC%d 成功! 无效果",
                    caster.name, spell.name, target.name,
                    DnD.SaveTypeName(spell.saveType), mrStr,
                    saveResult.natural, saveResult.modifier, saveResult.total, dc)
            end
        else
            local dmg = DnD.RollSpellDamage(spell, castLevel)
            if dmg < 1 and spell.damageCount then dmg = 1 end
            result.hit = true
            result.damage = dmg
            local mrStr = hasMagicResistance and "(魔法抗性:优势)" or ""
            result.log = string.format("%s 施放 %s! %s 进行%s豁免%s: d20=%d+%d=%d vs DC%d 失败! 造成 %d 点%s伤害",
                caster.name, spell.name, target.name,
                DnD.SaveTypeName(spell.saveType), mrStr,
                saveResult.natural, saveResult.modifier, saveResult.total, dc,
                dmg, spell.damageType)
        end

    elseif spell.type == "auto_hit" then
        -- 自动命中 (魔法飞弹)
        local missiles = spell.missiles or 3
        -- 升环额外飞弹
        if spell.upcastMissiles and castLevel > (spell.level or 1) then
            missiles = missiles + (castLevel - spell.level) * spell.upcastMissiles
        end
        local totalDmg = 0
        local details = {}
        for i = 1, missiles do
            local d = DnD.Roll(spell.damageDice) + (spell.damageMod or 1)
            totalDmg = totalDmg + d
            details[i] = d
        end
        result.hit = true
        result.damage = totalDmg
        result.missiles = missiles
        result.log = string.format("%s 施放 %s! %d颗飞弹命中 %s! (%s) 共 %d 点%s伤害",
            caster.name, spell.name, missiles, target.name,
            table.concat(details, "+"), totalDmg, spell.damageType)

    elseif spell.type == "buff" or spell.type == "heal" or spell.type == "utility" then
        -- 增益/治疗/工具法术
        result.hit = true
        result.damage = 0
        if spell.healDice then
            local heal = 0
            for i = 1, (spell.healCount or 1) do
                heal = heal + DnD.Roll(spell.healDice)
            end
            heal = heal + (spell.healMod or 0)
            result.healAmount = heal
            result.log = string.format("%s 施放 %s! %s 恢复 %d 点生命值",
                caster.name, spell.name, target.name, heal)
        else
            result.log = string.format("%s 施放 %s 于 %s!",
                caster.name, spell.name, target.name)
        end

    elseif spell.type == "multi_attack" then
        -- 多射线 (如焦灼射线、魔能爆)
        local beams = spell.beams or 2
        if spell.upcastBeams and castLevel > (spell.level or 0) then
            beams = beams + (castLevel - (spell.level or 0)) * spell.upcastBeams
        end
        local totalDmg = 0
        local hitCount = 0
        local logs = {}
        local attackMod = spell.attackMod or (caster.spellAttackMod or 0)
        for i = 1, beams do
            local natural = DnD.Roll(20)
            local total = natural + attackMod
            local critical = (natural == 20)
            local fumble = (natural == 1)
            local hit = (not fumble) and (critical or total >= target.ac)
            if hit then
                hitCount = hitCount + 1
                local diceCount = spell.damageCount or 1
                if critical then diceCount = diceCount * 2 end
                local dmg = 0
                for j = 1, diceCount do
                    dmg = dmg + DnD.Roll(spell.damageDice)
                end
                dmg = dmg + (spell.damageMod or 0)
                -- 额外伤害 (如Hex)
                if spell.bonusDamagePerHit then
                    dmg = dmg + DnD.Roll(spell.bonusDamagePerHit)
                end
                if dmg < 1 then dmg = 1 end
                totalDmg = totalDmg + dmg
                table.insert(logs, string.format("d20=%d %s %d伤害", natural, critical and "暴击!" or "命中", dmg))
            else
                table.insert(logs, string.format("d20=%d 未命中", natural))
            end
        end
        result.hit = hitCount > 0
        result.damage = totalDmg
        result.hitCount = hitCount
        result.beams = beams
        result.log = string.format("%s 施放 %s (%d束)! %d命中 → 共 %d 点%s伤害 [%s]",
            caster.name, spell.name, beams, hitCount, totalDmg, spell.damageType or "",
            table.concat(logs, ", "))

    elseif spell.type == "aoe_save" then
        -- AoE 豁免 (火球等, 单目标简化版本 - BM 中循环处理多目标)
        local dc = spell.saveDC or caster.spellSaveDC or 13
        local hasMR = target.magicResistance or false
        local saveResult = DnD.SavingThrow(target, spell.saveType, dc, hasMR)
        local dmg = DnD.RollSpellDamage(spell, castLevel)
        if saveResult.success then
            dmg = math.floor(dmg / 2)
        end
        if dmg < 1 then dmg = 1 end
        result.hit = true
        result.damage = dmg
        result.saved = saveResult.success
        local mrStr = hasMR and "(魔法抗性)" or ""
        result.log = string.format("%s 施放 %s! %s %s豁免%s: %s → %d 点%s伤害",
            caster.name, spell.name, target.name,
            DnD.SaveTypeName(spell.saveType), mrStr,
            saveResult.success and "成功(半伤)" or "失败",
            dmg, spell.damageType)
    end

    return result
end

---计算法术伤害 (含升环)
---@param spell table
---@param castLevel number
---@return number
function DnD.RollSpellDamage(spell, castLevel)
    if not spell.damageDice then return 0 end
    local diceCount = spell.damageCount or 1
    if spell.upcastDice and castLevel > (spell.level or 0) then
        diceCount = diceCount + (castLevel - spell.level) * spell.upcastDice
    end
    local dmg = 0
    for i = 1, diceCount do
        dmg = dmg + DnD.Roll(spell.damageDice)
    end
    dmg = dmg + (spell.damageMod or 0)
    return dmg
end

-- ============================================================================
-- 豁免检定
-- ============================================================================

---豁免检定 (支持魔法抗性)
---@param target table
---@param saveType string
---@param dc number
---@param magicResistance boolean|nil
---@return table
function DnD.SavingThrow(target, saveType, dc, magicResistance)
    local modKey = saveType .. "Mod"
    local modifier = target[modKey] or 0
    -- 熟练豁免加成
    if target.saveProficiencies and target.saveProficiencies[saveType] then
        modifier = modifier + (target.proficiencyBonus or 0)
    end
    local natural
    if magicResistance then
        natural = DnD.RollAdvantage(20)
    else
        natural = DnD.Roll(20)
    end
    local total = natural + modifier
    return {
        success = (total >= dc),
        natural = natural,
        modifier = modifier,
        total = total,
    }
end

---专注豁免检定
---@param character table
---@param damage number
---@return boolean concentrationHeld
function DnD.ConcentrationSave(character, damage)
    local dc = math.max(10, math.floor(damage / 2))
    local result = DnD.SavingThrow(character, "con", dc)
    return result.success
end

---能力检定 (用于法术反制等)
---@param character table
---@param ability string "int","wis","cha"等
---@param dc number
---@return boolean success, number total, number natural
function DnD.AbilityCheck(character, ability, dc)
    local modKey = ability .. "Mod"
    local modifier = character[modKey] or 0
    local natural = DnD.Roll(20)
    local total = natural + modifier
    return total >= dc, total, natural
end

---豁免类型中文名
---@param saveType string
---@return string
function DnD.SaveTypeName(saveType)
    local names = {
        str = "力量", dex = "敏捷", con = "体质",
        int = "智力", wis = "感知", cha = "魅力",
    }
    return names[saveType] or saveType
end

-- ============================================================================
-- 伤害应用
-- ============================================================================

---对目标造成伤害
---@param target table
---@param damage number
---@return boolean dead
function DnD.ApplyDamage(target, damage)
    -- 奥术结界先吸收
    if target.arcaneWard and target.arcaneWard > 0 then
        if damage <= target.arcaneWard then
            target.arcaneWard = target.arcaneWard - damage
            return false
        else
            damage = damage - target.arcaneWard
            target.arcaneWard = 0
        end
    end
    -- 临时生命值
    if target.tempHP and target.tempHP > 0 then
        if damage <= target.tempHP then
            target.tempHP = target.tempHP - damage
            return false
        else
            damage = damage - target.tempHP
            target.tempHP = 0
        end
    end
    target.currentHP = target.currentHP - damage
    if target.currentHP <= 0 then
        target.currentHP = 0
        target.alive = false
        return true
    end
    return false
end

---治疗
---@param target table
---@param amount number
---@return number actualHeal
function DnD.Heal(target, amount)
    local oldHP = target.currentHP
    target.currentHP = math.min(target.maxHP, target.currentHP + amount)
    return target.currentHP - oldHP
end

-- ============================================================================
-- 距离计算
-- ============================================================================

---切比雪夫距离
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@return number
function DnD.GridDistance(x1, z1, x2, z2)
    return math.max(math.abs(x1 - x2), math.abs(z1 - z2))
end

---欧几里得距离
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@return number
function DnD.EuclideanDistance(x1, z1, x2, z2)
    local dx = x1 - x2
    local dz = z1 - z2
    return math.sqrt(dx * dx + dz * dz)
end

---检查武器/法术是否在射程内 (格数)
---@param range number 正常射程(格)
---@param distance number 实际距离(格)
---@param rangeMax number|nil 远程射程(格)
---@return boolean inRange, boolean disadvantage
function DnD.IsInRange(range, distance, rangeMax)
    if distance <= range then
        return true, false
    end
    if rangeMax and distance <= rangeMax then
        return true, true
    end
    return false, false
end

-- ============================================================================
-- 集会纽带检测
-- ============================================================================

---检查鬼婆集会是否成立
---@param hags table[] 鬼婆列表
---@param maxDist number 最大距离(格), 默认6(30ft)
---@return boolean covenActive
function DnD.CheckCovenBond(hags, maxDist)
    maxDist = maxDist or 6
    local aliveHags = {}
    for _, h in ipairs(hags) do
        if h.alive then
            table.insert(aliveHags, h)
        end
    end
    if #aliveHags < 3 then return false end
    -- 每个鬼婆必须至少与另一个在距离内
    for _, h1 in ipairs(aliveHags) do
        local nearAny = false
        for _, h2 in ipairs(aliveHags) do
            if h1 ~= h2 then
                local dist = DnD.GridDistance(h1.gridX, h1.gridZ, h2.gridX, h2.gridZ)
                if dist <= maxDist then
                    nearAny = true
                    break
                end
            end
        end
        if not nearAny then return false end
    end
    return true
end

-- ============================================================================
-- 法术反制相关
-- ============================================================================

---法术反制能力检定
---@param counterspeller table 反制者
---@param counterLevel number 法术反制施放环数
---@param targetSpellLevel number 被反制法术的环数
---@return boolean success, string log
function DnD.CounterspellCheck(counterspeller, counterLevel, targetSpellLevel)
    if counterLevel >= targetSpellLevel then
        return true, string.format("%s 用 %d 环法术反制自动反制 %d 环法术!",
            counterspeller.name, counterLevel, targetSpellLevel)
    end
    -- 能力检定 DC = 10 + 目标法术环数
    local dc = 10 + targetSpellLevel
    local ability = counterspeller.spellcastingAbility or "int"
    local success, total, natural = DnD.AbilityCheck(counterspeller, ability, dc)
    if success then
        return true, string.format("%s 用 %d 环法术反制! 检定 d20=%d+%d=%d vs DC%d 成功!",
            counterspeller.name, counterLevel, natural,
            counterspeller[ability .. "Mod"] or 0, total, dc)
    else
        return false, string.format("%s 用 %d 环法术反制! 检定 d20=%d+%d=%d vs DC%d 失败!",
            counterspeller.name, counterLevel, natural,
            counterspeller[ability .. "Mod"] or 0, total, dc)
    end
end

---检查角色是否有法术反制可用
---@param character table
---@return boolean
function DnD.HasCounterspell(character)
    if not character.hasReaction then return false end
    if not character.alive then return false end
    -- 检查法术列表中是否有法术反制
    if character.spells then
        for _, spell in ipairs(character.spells) do
            if spell.name == "法术反制" or spell.name == "反制术" or spell.name == "Counterspell" then
                -- 检查是否有可用法术位 (3环或以上)
                if DnD.HasSpellSlot(character, spell.level or 3) then
                    return true
                end
            end
        end
    end
    -- 检查集会法术 (鬼婆)
    if character.covenSpells then
        for _, spell in ipairs(character.covenSpells) do
            if spell.name == "法术反制" or spell.name == "反制术" or spell.name == "Counterspell" then
                return true  -- 集会位可用性由 BM 检查
            end
        end
    end
    return false
end

return DnD
