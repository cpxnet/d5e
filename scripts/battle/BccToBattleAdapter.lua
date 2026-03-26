---============================================================
--- BccToBattleAdapter - BCC v2 存档 → 旧格式角色数据
--- 将 BCC:toBattleTemplate() 的新格式转换为
--- BattleManager 消费的旧格式（兼容 Characters.lua 工厂输出）
---============================================================

local DnD = require("DnDRules")
local spells = require("battle.data.spells")
local weapons = require("battle.data.weapons")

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
            obj.type = "ranged_attack"
            obj.attackMod = template.spellAttackMod or 0
            if eff.damage then
                obj.damageDice = eff.damage.sides or 0
                obj.damageCount = eff.damage.count or 1
                obj.damageMod = eff.damage.bonus or 0
                obj.damageType = DAMAGE_TYPE_CN[eff.damage.type] or eff.damage.type
            end

        elseif eff.type == "savingThrow" then
            obj.type = "aoe_save"
            obj.saveDC = template.spellSaveDC or 10
            obj.saveType = (eff.ability or "DEX"):lower()
            if eff.onFail and eff.onFail.damage then
                local d = eff.onFail.damage
                obj.damageDice = d.sides or 0
                obj.damageCount = d.count or 1
                obj.damageMod = d.bonus or 0
                obj.damageType = DAMAGE_TYPE_CN[d.type] or d.type
            end

        elseif eff.type == "autoHit" then
            obj.type = "auto_hit"
            if eff.damage then
                obj.damageDice = eff.damage.sides or 4
                obj.damageCount = eff.damage.count or 1
                obj.damageMod = eff.damage.bonus or 1
                obj.damageType = DAMAGE_TYPE_CN[eff.damage.type] or "力场"
            end
            if eff.missiles then
                obj.missiles = eff.missiles
                obj.upcastMissiles = eff.upcastMissiles
            end

        elseif eff.type == "heal" then
            obj.type = "heal"
            if eff.heal then
                obj.healDice = eff.heal.sides or 4
                obj.healCount = eff.heal.count or 1
                obj.healMod = eff.heal.bonus or 0
            end

        elseif eff.type == "applyCondition" then
            obj.type = "debuff"
            obj.applyStatus = eff.condition
            obj.statusDuration = eff.duration

        elseif eff.type == "removeCondition" then
            obj.type = "buff"
        end

        -- AOE
        if spellData.targetType == "area" then
            obj.type = "aoe_save"
            obj.aoeRadius = math.floor((spellData.aoeRadius or 20) / 5) -- 尺 → 格
        end
    end

    -- Reaction spell
    if spellData.castTime == "reaction" then
        obj.isReaction = true
    end

    -- Bonus action spell
    if spellData.castTime == "bonus_action" then
        obj.isBonusAction = true
    end

    -- Upcast info
    if spellData.upcast then
        if spellData.upcast.extraDicePerLevel then
            obj.upcastDice = spellData.upcast.extraDicePerLevel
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
        name = weaponData and weaponData.name or template.weaponId or "徒手",
        attackMod = template.attackBonus or 0,
        damageDice = dd.sides or 4,
        damageCount = dd.count or 1,
        damageMod = dd.bonus or 0,
        damageType = DAMAGE_TYPE_CN[dd.type] or dd.type or "钝击",
        range = 1,
        properties = "",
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

    -- 武器
    char.weapons = { BuildOldWeaponObject(template) }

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

    -- 特性
    char.features = {}
    for _, feat in ipairs(template.features or {}) do
        char.features[#char.features + 1] = {
            name = feat.name,
            type = "passive",
            effect = "",
        }
    end

    return char
end

return Adapter
