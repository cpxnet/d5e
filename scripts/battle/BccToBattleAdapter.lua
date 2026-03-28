---============================================================
--- BccToBattleAdapter - BCC v2 存档 → 旧格式角色数据
--- 将 BCC:toBattleTemplate() 的新格式转换为
--- BattleManager 消费的旧格式（兼容 Characters.lua 工厂输出）
---============================================================

local DnD = require("DnDRules")
local spells = require("battle.data.spells")
local weapons = require("battle.data.weapons")
local Classes = require("charbuilder.data.classes")

local Adapter = {}

--- 属性索引 → 命名映射
local ABILITY_NAMES = { "str", "dex", "con", "int", "wis", "cha" }
local ABILITY_MOD_NAMES = { "strMod", "dexMod", "conMod", "intMod", "wisMod", "chaMod" }

--- 中文伤害类型映射
local DAMAGE_TYPE_CN = {
    slashing  = "挥砍",
    piercing  = "穿刺",
    bludgeoning = "钝击",
    fire      = "火焰",
    cold      = "寒冷",
    lightning = "闪电",
    thunder   = "雷鸣",
    acid      = "酸液",
    poison    = "毒素",
    necrotic  = "黯蚀",
    radiant   = "辐光",
    force     = "力场",
    psychic   = "心灵",
}

--- 判断新格式法术是否是 AOE 类型
---@param spellData table
---@return boolean
local function IsAoESpell(spellData)
    local tt = spellData.targetType
    return tt == "aoe" or tt == "cone" or tt == "line" or tt == "emanation"
end

--- 从新格式法术 ID 构建旧格式法术对象
---@param spellId string
---@param template table toBattleTemplate() 输出
---@return table|nil
local function BuildOldSpellObject(spellId, template)
    local spellData = spells[spellId]
    if not spellData then
        print(string.format("[BccAdapter] 未知法术ID: %s", spellId))
        return nil
    end

    local obj = {
        name = spellData.name,
        level = spellData.level or 0,
        type = "utility",
        range = math.floor((spellData.range or 30) / 5), -- 尺 → 格
        concentration = spellData.concentration or false,
    }

    -- 解析 effects
    if spellData.effects and #spellData.effects > 0 then
        local eff = spellData.effects[1]

        if eff.type == "spellAttack" then
            -- 有 beamCount → multi_attack（多射线，各自攻击检定）
            if spellData.beamCount and spellData.beamCount > 1 then
                obj.type = "multi_attack"
                obj.beams = spellData.beamCount
            else
                obj.type = "ranged_attack"
            end
            obj.attackMod = template.spellAttackMod or 0
            if eff.damage then
                obj.damageDice = eff.damage.sides or 0
                obj.damageCount = eff.damage.count or 1
                obj.damageMod = eff.damage.bonus or 0
                obj.damageType = DAMAGE_TYPE_CN[eff.damage.type] or eff.damage.type
            end

        elseif eff.type == "savingThrow" then
            -- 区分 AOE 豁免 vs 单目标豁免
            if IsAoESpell(spellData) then
                obj.type = "aoe_save"
            else
                obj.type = "save"  -- 单目标豁免 (sacred_flame, toll_the_dead 等)
            end
            obj.saveDC = template.spellSaveDC or 10
            obj.saveType = (eff.ability or "DEX"):lower()
            if eff.onFail and eff.onFail.damage then
                local d = eff.onFail.damage
                obj.damageDice = d.sides or 0
                obj.damageCount = d.count or 1
                obj.damageMod = d.bonus or 0
                obj.damageType = DAMAGE_TYPE_CN[d.type] or d.type
            end
            -- toll_the_dead 条件伤害 (目标已受伤 → 更大骰子)
            if eff.onFail and eff.onFail.conditionalDamage then
                local cd = eff.onFail.conditionalDamage
                obj.conditionalDamage = {
                    condition = cd.condition,
                    damage = cd.damage,  -- {count, sides, bonus, type}
                }
            end
            -- 豁免成功减半
            if eff.onSuccess and eff.onSuccess.halfDamage then
                obj.halfOnSave = true
            end

        elseif eff.type == "autoHit" then
            obj.type = "auto_hit"
            if eff.damage then
                obj.damageDice = eff.damage.sides or 4
                obj.damageCount = eff.damage.count or 1
                obj.damageMod = eff.damage.bonus or 1
                obj.damageType = DAMAGE_TYPE_CN[eff.damage.type] or "力场"
            end
            -- missileCount → missiles（新格式用 missileCount，旧格式用 missiles）
            if eff.missileCount then
                obj.missiles = eff.missileCount
            elseif eff.missiles then
                obj.missiles = eff.missiles
            end

        elseif eff.type == "heal" then
            obj.type = "heal"
            -- spells.lua 用 eff.dice，兼容 eff.heal
            local healData = eff.dice or eff.heal
            if healData then
                obj.healDice = healData.sides or 4
                obj.healCount = healData.count or 1
                obj.healMod = healData.bonus or 0
            end
            -- 使用施法属性调整值加到治疗
            if eff.useAbilityMod then
                obj.healAbilityMod = eff.useAbilityMod:lower()
            end

        elseif eff.type == "applyCondition" then
            obj.type = "debuff"
            obj.applyStatus = eff.conditionId or eff.condition
            obj.statusDuration = eff.duration

        elseif eff.type == "removeCondition" then
            obj.type = "buff"

        elseif eff.type == "utility" then
            obj.type = "utility"
            if eff.utilityType == "teleport" then
                -- 传送法术: distance(尺) → teleportRange(格)
                obj.teleportRange = math.floor((eff.distance or 30) / 5)
            end
        end
    end

    -- AOE 属性传递 (尺 → 格)
    if IsAoESpell(spellData) then
        obj.type = "aoe_save"
        obj.aoeShape = spellData.aoeShape or "sphere"
        obj.casterCentered = spellData.casterCentered or false

        -- 各形状参数转换 (尺 → 格)
        if spellData.aoeRadius then
            obj.aoeRadius = math.floor(spellData.aoeRadius / 5)
        end
        if spellData.coneLength then
            obj.coneLength = math.floor(spellData.coneLength / 5)
        end
        if spellData.lineLength then
            obj.lineLength = math.floor(spellData.lineLength / 5)
        end
        if spellData.lineWidth then
            obj.lineWidth = math.floor(spellData.lineWidth / 5)
        end
        if spellData.aoeSideLength then
            obj.aoeSideLength = math.floor(spellData.aoeSideLength / 5)
        end
    end

    -- Reaction spell
    if spellData.castTime == "reaction" then
        obj.isReaction = true
    end

    -- Bonus action spell
    if spellData.castTime == "bonusAction" or spellData.castTime == "bonus_action" then
        obj.isBonusAction = true
    end

    -- 多目标支持
    if spellData.maxTargets then
        obj.maxTargets = spellData.maxTargets
    end
    if spellData.allowDuplicateTargets then
        obj.allowDuplicateTargets = true
    end

    -- Upcast info（完整透传所有升环字段）
    if spellData.upcast then
        if spellData.upcast.extraDicePerLevel then
            obj.upcastDice = spellData.upcast.extraDicePerLevel
        end
        if spellData.upcast.extraMissilesPerLevel then
            obj.upcastMissiles = spellData.upcast.extraMissilesPerLevel
        end
        if spellData.upcast.extraBeamsPerLevel then
            obj.upcastBeams = spellData.upcast.extraBeamsPerLevel
        end
        if spellData.upcast.extraTargetsPerLevel then
            obj.upcastTargets = spellData.upcast.extraTargetsPerLevel
        end
        if spellData.upcast.extraHealPerLevel then
            obj.upcastHeal = spellData.upcast.extraHealPerLevel
        end
    end

    return obj
end

--- 从新格式武器 ID 构建旧格式武器对象
---@param template table toBattleTemplate() 输出
---@return table
local function BuildOldWeaponObject(template)
    local weaponData = weapons[template.weaponId]
    local dd = template.damageDice or { count = 1, sides = 4, bonus = 0, type = "bludgeoning" }

    local obj = {
        id = template.weaponId or "unarmed",
        name = weaponData and weaponData.name or template.weaponId or "徒手",
        attackMod = template.attackBonus or 0,
        damageDice = dd.sides or 4,
        damageCount = dd.count or 1,
        damageMod = dd.bonus or 0,
        damageType = DAMAGE_TYPE_CN[dd.type] or dd.type or "钝击",
        range = 1,
        properties = "",
        mastery = weaponData and weaponData.mastery or nil,
    }

    if weaponData then
        -- range 字段是字符串 "melee"/"ranged"/"special"
        if weaponData.range == "ranged" then
            obj.range = weaponData.normalRange or 6  -- 已经是格数
            if weaponData.maxRange then
                obj.rangeMax = weaponData.maxRange
            end
        else
            obj.range = 1  -- 近战默认 1 格
        end
        -- Properties string
        local props = {}
        if weaponData.properties then
            for _, p in ipairs(weaponData.properties) do
                props[#props + 1] = p
            end
        end
        obj.properties = table.concat(props, ", ")
    end

    return obj
end

--- 将 BCC toBattleTemplate() 输出转换为 BattleManager 旧格式
---@param template table BCC:toBattleTemplate() 的输出
---@return table 兼容 Characters.lua 工厂输出的角色数据
function Adapter.toOldFormat(template)
    local attrs = template.attributes or { 10, 10, 10, 10, 10, 10 }

    -- 旧格式角色表
    local char = {
        -- 标识
        name = template.name or "无名英雄",
        class = template.class or "Fighter",
        subclass = template.subclass or "None",
        level = template.level or 1,
        team = template.team or "player",

        -- 六大属性（命名字段）
        str = attrs[1], dex = attrs[2], con = attrs[3],
        int = attrs[4], wis = attrs[5], cha = attrs[6],

        -- 属性调整值
        strMod = math.floor((attrs[1] - 10) / 2),
        dexMod = math.floor((attrs[2] - 10) / 2),
        conMod = math.floor((attrs[3] - 10) / 2),
        intMod = math.floor((attrs[4] - 10) / 2),
        wisMod = math.floor((attrs[5] - 10) / 2),
        chaMod = math.floor((attrs[6] - 10) / 2),

        -- 熟练加值
        proficiencyBonus = template.proficiencyBonus or 2,

        -- 豁免熟练（旧格式使用命名 key）
        saveProficiencies = {},

        -- 施法属性
        spellcastingAbility = template.spellcastingAbility
            and template.spellcastingAbility:lower() or nil,
        spellSaveDC = template.spellSaveDC or 0,
        spellAttackMod = template.spellAttackMod or 0,

        -- 战斗属性
        maxHP = template.hpMax or 10,
        currentHP = template.hpMax or 10,
        ac = template.ac or 10,
        speed = template.speed or 6,
        initiative = 0,

        -- 位置（由 SpawnAdapter 覆盖）
        startX = template.startX or 0,
        startY = template.startY or 0,
        gridX = 0,
        gridZ = 0,

        -- 行动经济
        hasAction = true,
        hasBonusAction = true,
        hasReaction = true,
        movementLeft = template.speed or 6,

        -- 状态
        alive = true,
        node = nil,
        statusEffects = {},

        -- 3D 模型标识（映射到 MODEL_BUILDERS）
        color = template.color or "fighter",

        -- BCC 来源标记
        _fromBcc = true,
        _bccId = template._bccId,

        -- 被动标签 (extra_attack, weapon_mastery, sneak_attack 等)
        passiveTags = template.passiveTags or {},
    }

    -- 豁免熟练转换: {[4]=true, [5]=true} → {int=true, wis=true}
    if template.saveProficiencies then
        for idx, v in pairs(template.saveProficiencies) do
            if v and ABILITY_NAMES[idx] then
                char.saveProficiencies[ABILITY_NAMES[idx]] = true
            end
        end
    end

    -- 法术位转换: 数组 → DnD.CreateSpellSlots 格式
    if template.spellSlots and #template.spellSlots > 0 then
        char.spellSlots = DnD.CreateSpellSlots(template.spellSlots)
    else
        char.spellSlots = {}
    end

    -- 武器（支持多把装备武器）
    char.weapons = {}
    if template.equippedWeapons and #template.equippedWeapons > 0 then
        for _, ew in ipairs(template.equippedWeapons) do
            local ewTemplate = {
                weaponId = ew.weaponId,
                attackBonus = ew.attackBonus,
                damageDice = ew.damage,
            }
            local wObj = BuildOldWeaponObject(ewTemplate)
            -- 补充双持相关属性
            wObj.light = ew.light or false
            wObj.finesse = ew.finesse or false
            char.weapons[#char.weapons + 1] = wObj
        end
    end
    if #char.weapons == 0 then
        char.weapons = { BuildOldWeaponObject(template) }
    end

    -- 武器精通列表
    char.weaponMasteries = template.weaponMasteries or {}

    -- 戏法
    char.cantrips = {}
    for _, cantripId in ipairs(template.cantrips or {}) do
        local obj = BuildOldSpellObject(cantripId, template)
        if obj then
            char.cantrips[#char.cantrips + 1] = obj
        end
    end

    -- 法术
    char.spells = {}
    for _, spellId in ipairs(template.knownSpells or {}) do
        local obj = BuildOldSpellObject(spellId, template)
        if obj then
            char.spells[#char.spells + 1] = obj
        end
    end

    -- 特性: 从 classes.lua 查找完整定义，构建旧格式 features
    -- 先建立 classResources 索引 { [resourceId] = { usesMax, rechargeOn, ... } }
    local resIndex = {}
    for _, cr in ipairs(template.classResources or {}) do
        resIndex[cr.resourceId] = cr
    end

    char.features = {}
    for _, feat in ipairs(template.features or {}) do
        local classData = feat.classId and Classes.get(feat.classId) or nil
        local featDef = classData and classData.features and classData.features[feat.id] or nil

        -- 如果是子类特性，从子类中查找
        if not featDef and feat.subclassId and classData then
            local sub = Classes.getSubclass(feat.classId, feat.subclassId)
            if sub then
                for _, sf in ipairs(sub.features or {}) do
                    if sf.id == feat.id then featDef = sf; break end
                end
            end
        end

        if featDef then
            local entry = Adapter._buildOldFeature(feat, featDef, resIndex, template, char)
            char.features[#char.features + 1] = entry
        else
            -- 未知特性，作为 passive
            char.features[#char.features + 1] = {
                name = feat.name,
                type = "passive",
                effect = "",
            }
        end
    end

    return char
end

--- 从 classes.lua 的特性定义构建旧格式 feature 条目
---@param feat table   template.features 条目 {id, name, classId, level, subclassId?}
---@param featDef table classes.lua 中的特性定义
---@param resIndex table classResources 索引 { [resourceId] = {usesMax, ...} }
---@param template table 完整 toBattleTemplate() 输出
---@param char table     正在构建的旧格式角色表
---@return table 旧格式 feature
function Adapter._buildOldFeature(feat, featDef, resIndex, template, char)
    local entry = {
        name = featDef.name or feat.name,
        type = "passive",
        effect = featDef.description or "",
    }

    -- 解析 effects 确定 type 和 actionType
    local effects = featDef.effects or {}
    for _, eff in ipairs(effects) do
        if eff.type == "grant_extra_action" then
            entry.type = "action_surge"
            entry.actionType = "free"  -- Action Surge 不消耗任何动作
        elseif eff.type == "heal_self" then
            entry.type = "second_wind"
            entry.healDice = eff.dice and eff.dice.sides or 10
            entry.healCount = eff.dice and eff.dice.count or 1
            -- healMod = 战士等级
            local fighterLevel = 0
            for _, cl in ipairs(template.classLevels or {}) do
                if cl.classId == "fighter" then fighterLevel = cl.level; break end
            end
            entry.healMod = fighterLevel
        elseif eff.type == "action_cost" then
            entry.actionType = eff.cost == "bonus_action" and "bonus" or eff.cost
        elseif eff.type == "channel_divinity_option" then
            entry.type = "channel_divinity"
        elseif eff.type == "reaction" then
            entry.type = eff.tag or "reaction"
            entry.actionType = "reaction"
        end
    end

    -- 从 classResources 中获取使用次数
    if featDef.resource then
        local cr = resIndex[featDef.resource.resourceId]
        if cr then
            entry.uses = cr.usesMax or 1
            entry.maxUses = cr.usesMax or 1
            entry.resourceId = cr.resourceId
        end
    end

    -- channel_divinity 特殊: 特性本身是容器，效果取决于子类
    if feat.id == "channel_divinity" then
        entry.type = "channel_divinity"
    end

    return entry
end

return Adapter
