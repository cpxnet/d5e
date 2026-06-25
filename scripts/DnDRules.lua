-- ============================================================================
-- DnDRules.lua — DnD 5e 核心规则查询层
-- 纯骰子、纯公式、纯查询、常量表
-- 不依赖任何引擎 API，供新框架各 Step/Command 调用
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
-- 先攻检定
-- ============================================================================

---先攻检定
---PHB5R: 被突袭的参战者先攻掷骰具有劣势
---@param character table
---@param surprised boolean|nil 是否被突袭
---@return number initiative, number roll
function DnD.RollInitiative(character, surprised)
    local roll
    if surprised then
        roll = DnD.RollDisadvantage(20)
    else
        roll = DnD.Roll(20)
    end
    character.initiative = roll + character.dexMod
    return character.initiative, roll
end

-- ============================================================================
-- 回合管理
-- ============================================================================

---获取角色每次攻击动作可进行的武器攻击次数
---PHB5R: Extra Attack 特性允许使用攻击动作时进行多次武器攻击
---@param character table
---@return number
function DnD.GetAttacksPerAction(character)
    -- 新角色构建系统: passiveTags["extra_attack"].attacksPerAction
    if character.passiveTags and character.passiveTags["extra_attack"] then
        return character.passiveTags["extra_attack"].attacksPerAction or 2
    end
    -- 老角色数据: features 数组中 type == "extra_attack"
    if character.features then
        for _, f in ipairs(character.features) do
            if f.type == "extra_attack" then
                return f.attacksPerAction or 2
            end
        end
    end
    return 1
end

-- ============================================================================
-- 附赠动作来源检查 (PHB5R: 附赠动作非默认资源)
-- ============================================================================

---检查角色是否拥有附赠动作来源
---PHB5R: "You can take a Bonus Action only when a special ability, a spell,
---or another feature of the game states that you can do something as a Bonus Action."
---@param character table
---@return boolean
function DnD.HasBonusActionSource(character)
    -- 来源1: 角色特性显式声明的附赠动作来源
    -- (由角色构建系统填充，如灵巧动作、再振旗鼓、战争祭司等)
    if character.bonusActionSources and #character.bonusActionSources > 0 then
        return true
    end
    -- 来源2: 法术列表中有 isBonusAction 法术 (如治疗之语、迷踪步)
    if character.spells then
        for _, s in ipairs(character.spells) do
            if s.isBonusAction then return true end
        end
    end
    -- 来源3: 双持战斗 (Two-Weapon Fighting)
    -- 条件: 双手各持一把轻型武器，OR 有双持客专长(dual_wielder，可用单手近战武器)
    -- UrhoX扩展: finesse武器也视为符合条件（如细剑，轻盈灵活，适合双持）
    local isDualWielder = character.passiveTags and character.passiveTags["dual_wielder"]
    local function qualifiesForTWF(w)
        return w and (w.light or w.finesse or isDualWielder)
    end
    -- 路径A: weaponSets — 主手 + offHandWeapon 各自符合条件
    if character.offHandWeapon then
        local mainWeapon = character.weapons and character.weapons[1]
        if qualifiesForTWF(character.offHandWeapon) and qualifiesForTWF(mainWeapon) then
            return true
        end
    end
    -- 路径B: 旧 weapons 数组（至少2把符合条件的武器）
    if character.weapons and #character.weapons >= 2 then
        local qualifyCount = 0
        for _, w in ipairs(character.weapons) do
            if qualifiesForTWF(w) then qualifyCount = qualifyCount + 1 end
        end
        if qualifyCount >= 2 then return true end
    end
    return false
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
    -- 闪避: 对敏捷豁免具有优势
    local dodgeAdvantage = (saveType == "dex" and target.isDodging)
    local natural
    if magicResistance or dodgeAdvantage then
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
-- 距离计算
-- ============================================================================

---切比雪夫距离
---@param x1 number
---@param z1 number
---@param x2 number
---@param z2 number
---@return number
function DnD.GridDistance(x1, z1, x2, z2)
    local dx = x1 - x2
    local dz = z1 - z2
    return math.sqrt(dx * dx + dz * dz)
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
-- 法术反制相关
-- ============================================================================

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

-- ============================================================================
-- 武器精通系统 (PHB5R: Weapon Mastery)
-- ============================================================================

---精通属性名称映射
DnD.MasteryNames = {
    cleave  = "顺劈",
    graze   = "划伤",
    nick    = "迅切",
    push    = "推离",
    sap     = "削弱",
    slow    = "缓速",
    topple  = "失衡",
    vex     = "侵扰",
}

---检查角色是否掌握了指定武器的精通属性
---@param attacker table
---@param weapon table
---@return boolean
function DnD.HasWeaponMastery(attacker, weapon)
    if not weapon.mastery then return false end
    -- 新角色构建系统: weaponMasteries = { "longsword", "rapier" } 或 { ["longsword"]=true }
    if attacker.weaponMasteries then
        if type(attacker.weaponMasteries) == "table" then
            -- 数组格式
            for _, wid in ipairs(attacker.weaponMasteries) do
                if wid == weapon.id then return true end
            end
            -- 字典格式
            if attacker.weaponMasteries[weapon.id] then return true end
        end
    end
    -- 老角色数据: passiveTags["weapon_mastery"] 包含 masteredWeapons
    if attacker.passiveTags and attacker.passiveTags["weapon_mastery"] then
        local wm = attacker.passiveTags["weapon_mastery"]
        if wm.masteredWeapons then
            for _, wid in ipairs(wm.masteredWeapons) do
                if wid == weapon.id then return true end
            end
        end
    end
    return false
end

-- ============================================================================
-- 双持攻击 (Two-Weapon Fighting, PHB5R)
-- ============================================================================

---获取角色可用的双持副手武器列表
---PHB5R: "使用轻型武器攻击后，可用附赠动作使用另一把不同的轻型武器攻击"
---支持 weaponSets 路径 (c.offHandWeapon) 和旧 weapons 数组路径
---@param character table
---@return table offhandWeapons 可用副手武器列表
function DnD.GetOffhandWeapons(character)
    if not character.usedLightWeaponThisTurn then return {} end

    local usedWeapon = character.usedLightWeaponThisTurn

    -- 路径1: weaponSets — 副手武器直接来自 offHandWeapon 字段
    -- offHandWeapon 本身就是副手槽，无需再比较名称（两把同名武器如细剑+细剑也应支持）
    if character.offHandWeapon then
        local w = character.offHandWeapon
        local isDualWielder1 = character.passiveTags and character.passiveTags["dual_wielder"]
        -- 副手武器须符合双持条件: 轻型 OR finesse OR 双持客专长
        if w.light or w.finesse or isDualWielder1 then
            return { w }
        end
        return {}
    end

    -- 路径2: 旧 weapons 数组
    if not character.weapons then return {} end
    local isDualWielder2 = character.passiveTags and character.passiveTags["dual_wielder"]
    local offhands = {}
    for _, w in ipairs(character.weapons) do
        local qualifies = w.light or w.finesse or isDualWielder2
        if qualifies and w.name ~= usedWeapon.name then
            table.insert(offhands, w)
        end
    end
    return offhands
end

---检查角色是否有灵巧动作
---@param character table
---@return boolean hasCunning, table|nil options
function DnD.HasCunningAction(character)
    if character.passiveTags and character.passiveTags["cunning_action"] then
        local effect = character.passiveTags["cunning_action"]
        return true, effect.bonusActionOptions or { "dash", "disengage", "hide" }
    end
    -- 兼容旧数据格式
    if character.features then
        for _, f in ipairs(character.features) do
            if f.type == "cunning_action" or f.tag == "cunning_action" then
                return true, f.bonusActionOptions or { "dash", "disengage", "hide" }
            end
        end
    end
    return false, nil
end

-- ============================================================================
-- 经验值表 (PHB5R)
-- ============================================================================

--- CR → XP 奖励值
DnD.CR_XP = {
    [0]    = 10,
    [0.125]= 25,
    [0.25] = 50,
    [0.5]  = 100,
    [1]    = 200,
    [2]    = 450,
    [3]    = 700,
    [4]    = 1100,
    [5]    = 1800,
    [6]    = 2300,
    [7]    = 2900,
    [8]    = 3900,
    [9]    = 5000,
    [10]   = 5900,
}

--- 等级 → 升级所需累积 XP (PHB5R 角色升级表)
DnD.LEVEL_XP = {
    [1]  = 0,
    [2]  = 300,
    [3]  = 900,
    [4]  = 2700,
    [5]  = 6500,
    [6]  = 14000,
    [7]  = 23000,
    [8]  = 34000,
    [9]  = 48000,
    [10] = 64000,
    [11] = 85000,
    [12] = 100000,
    [13] = 120000,
    [14] = 140000,
    [15] = 165000,
    [16] = 195000,
    [17] = 225000,
    [18] = 265000,
    [19] = 305000,
    [20] = 355000,
}

---根据 CR 获取 XP 奖励值
---@param cr number
---@return number
function DnD.GetXPFromCR(cr)
    return DnD.CR_XP[cr] or 0
end

---获取升到下一级所需的 XP 门槛
---@param level number 当前等级
---@return number nextThreshold, number currentThreshold
function DnD.GetLevelXPThresholds(level)
    local cur = DnD.LEVEL_XP[level] or 0
    local nxt = DnD.LEVEL_XP[level + 1] or cur
    return nxt, cur
end

return DnD
