---============================================================
--- CharacterComp - 角色属性组件
--- 包含六大属性、AC、速度、体型、标签等
---============================================================

local BattleBase = require("battle.BattleBase")

local CharacterComp = {}

---@param data table 角色模板数据
---@return table
function CharacterComp.new(data)
    data = data or {}
    local attrs = data.attributes or {10, 10, 10, 10, 10, 10}
    local mods = {}
    for i = 1, 6 do
        mods[i] = math.floor((attrs[i] - 10) / 2)
    end

    -- 构建豁免修正值：基础属性修正 + 熟练加值
    local profBonus = data.proficiencyBonus or 2
    local saveMods = {}
    local saveProfs = data.saveProficiencies or {}
    for i = 1, 6 do
        saveMods[i] = mods[i]
        if saveProfs[i] then
            saveMods[i] = saveMods[i] + profBonus
        end
    end
    -- 如果提供了显式 saveModifiers，覆盖计算值
    if data.saveModifiers then
        for i = 1, 6 do
            if data.saveModifiers[i] then
                saveMods[i] = data.saveModifiers[i]
            end
        end
    end

    -- tags 处理：支持数组或哈希表格式
    local tags = {}
    if data.tags then
        if data.tags[1] then
            -- 数组格式 {"humanoid", "fiend"}
            for _, t in ipairs(data.tags) do
                tags[t] = true
            end
        else
            -- 哈希格式 {humanoid=true}
            tags = data.tags
        end
    end

    return {
        _type = "CharacterComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        attributes = attrs,
        attribModifiers = mods,
        saveModifiers = saveMods,
        saveProficiencies = saveProfs,
        initiative = data.initiative or 0,
        passivePerception = data.passivePerception or (10 + mods[5]),
        size = data.size or "medium",
        tags = tags,
        speed = data.speed or 6,
        ac = data.ac or (10 + mods[2]), -- 基础 AC = 10 + DEX mod
        proficiencyBonus = profBonus,
        -- 武器数据（阶段一简化：只存攻击加值和伤害骰）
        weapons = data.weapons or {},
        -- 攻击加值（阶段一简化字段，完整版由武器+属性计算）
        attackBonus = data.attackBonus or 0,
        -- 伤害骰（阶段一简化，如 {count=1, sides=8, bonus=3, type="slashing"}）
        damageDice = data.damageDice or {count = 1, sides = 4, bonus = 0, type = "bludgeoning"},

        -- Snapshot 新增字段
        darkvision = data.darkvision or 0,
        resistances = data.resistances or {},         -- { [damageType] = true }
        conditionAdvantages = data.conditionAdvantages or {},  -- { [condition] = true }
        conditionImmunities = data.conditionImmunities or {},  -- { [condition] = true }
        passiveTags = data.passiveTags or {},          -- { [tag] = effect_table }
        features = data.features or {},               -- { {id, name, classId, level}, ... }
        cantrips = data.cantrips or {},               -- { spellId, ... }
        knownSpells = data.knownSpells or {},          -- { spellId, ... }
        equippedWeapons = data.equippedWeapons or {},  -- { {weaponId, attackBonus, damage, ...}, ... }
        classLevels = data.classLevels or {},          -- { {classId, level, subclassId?}, ... }
        level = data.level or 1,

        -- 主武器 ID（引用 weapons.lua 的 key，如 "scimitar"、"shortbow"）
        weaponId = data.weaponId or nil,

        -- 武器精通列表 (weapon_mastery)
        weaponMasteries = data.weaponMasteries or {},  -- { "greatsword", "longsword", ... }

        -- 武器组系统 (P2)
        weaponSets = data.weaponSets or nil,           -- { [1]={mainHand, offHand}, [2]={mainHand, offHand} }
        activeWeaponSet = data.activeWeaponSet or 1,   -- 当前激活的武器组 (1 或 2)
        offHandWeapon = data.offHandWeapon or nil,     -- 可用于攻击的副手武器（盾牌不算）
    }
end

return CharacterComp
