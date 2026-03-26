-- ============================================================================
-- BuildCharacterComp.lua — 角色养成核心数据模型 (v2, PHB 2024)
-- 支持: 多职业, 物种(Species), 背景(Background), 购点法(Point Buy only),
--       起源/通用专长, 9 装备栏, 法术选择, bonus 来源追踪
-- ============================================================================

local AbilityMethods = require("charbuilder.data.ability_methods")
local Species = require("charbuilder.data.species")
local Classes = require("charbuilder.data.classes")
local Backgrounds = require("charbuilder.data.backgrounds")
local Feats = require("charbuilder.data.feats")
local EquipSlots = require("charbuilder.data.equipment_slots")

local BCC = {}
BCC.__index = BCC

local ABILITY = AbilityMethods.ABILITY_NAMES -- {"STR","DEX","CON","INT","WIS","CHA"}

--- Map ability name to index (1-6)
local ABILITY_INDEX = {}
for i, n in ipairs(ABILITY) do ABILITY_INDEX[n] = i end

-- ============================================================================
-- 构造
-- ============================================================================

--- 创建新的角色构建数据
---@param name string|nil
---@return table
function BCC.New(name)
    local self = setmetatable({}, BCC)
    self._version = 2
    self.id = "char_" .. tostring(os.time()) .. "_" .. tostring(math.random(1000, 9999))
    self.name = name or ""

    -- Species (replaces race)
    self.species = nil      -- species id
    self.lineage = nil      -- lineage id or nil
    self.sizeChoice = nil   -- "medium" or "small" (human only)
    self.lineageSpellAbility = nil -- "INT"/"WIS"/"CHA" (elf lineage casting ability)
    self.keenSensesSkill = nil -- skill chosen from keen_senses (insight/perception/survival)

    -- Classes (multiclass support)
    -- Array of {classId, level, subclassId?}
    -- Order: first entry = starting class
    self.classLevels = {}

    -- Background
    self.background = nil
    -- Background ability bonus override: nil = use default 3x+1, or {STR=2, DEX=1} for custom
    self.backgroundBonusOverride = nil

    -- Ability Scores (Point Buy only)
    self.pointBuyScores = { 8, 8, 8, 8, 8, 8 } -- base values (8-15)

    -- Feats
    -- { {featId, source, level, choices?}, ... }
    self.feats = {}

    -- Skill choices
    self.classSkillChoices = {}   -- from starting class
    self.freeSkillChoices = {}    -- from species/feats
    self.expertiseChoices = {}    -- rogue expertise

    -- Equipment
    self.equipment = {}           -- slot_id -> item table

    -- Spell selections per class
    -- { [classId] = { cantrips = {}, knownSpells = {}, preparedSpells = {}, spellbook = {} } }
    self.spellSelections = {}

    -- HP choices per character level
    self.hpChoices = {}
    self.hpChoices[1] = { method = "max" }

    -- Fighting style (fighter)
    self.fightingStyle = nil

    -- Bonuses flat list
    self.bonuses = {}

    -- Computed cache (not serialized)
    self.computed = nil

    return self
end

-- ============================================================================
-- Convenience: Character Level
-- ============================================================================

--- Get total character level (sum of all class levels)
---@return number
function BCC:getCharacterLevel()
    local total = 0
    for _, cl in ipairs(self.classLevels) do
        total = total + cl.level
    end
    return math.max(total, 1)
end

--- Get starting class data (first in classLevels)
---@return table|nil
function BCC:getStartingClass()
    if #self.classLevels > 0 then
        return Classes.get(self.classLevels[1].classId)
    end
    return nil
end

-- ============================================================================
-- Bonus Management
-- ============================================================================

---@param source string
function BCC:clearBonuses(source)
    local new = {}
    for _, b in ipairs(self.bonuses) do
        if b.source ~= source then
            new[#new + 1] = b
        end
    end
    self.bonuses = new
end

---@param bonus table
function BCC:addBonus(bonus)
    self.bonuses[#self.bonuses + 1] = bonus
end

---@param source string
---@return table[]
function BCC:getBonuses(source)
    local result = {}
    for _, b in ipairs(self.bonuses) do
        if b.source == source then
            result[#result + 1] = b
        end
    end
    return result
end

-- ============================================================================
-- Species Selection
-- ============================================================================

---@param speciesId string
---@param lineageId string|nil
---@param sizeChoice string|nil "medium" or "small"
---@param lineageSpellAbility string|nil "INT"/"WIS"/"CHA" for elf lineage casting
---@param keenSensesSkill string|nil skill chosen from keen_senses
function BCC:setSpecies(speciesId, lineageId, sizeChoice, lineageSpellAbility, keenSensesSkill)
    self.species = speciesId
    self.lineage = lineageId
    self.sizeChoice = sizeChoice
    self.lineageSpellAbility = lineageSpellAbility
    self.keenSensesSkill = keenSensesSkill

    self:clearBonuses("species")
    self:clearBonuses("lineage")
    self:clearBonuses("keen_senses")

    local sp = Species.get(speciesId)
    if not sp then return end

    -- Species traits as bonuses
    for _, trait in ipairs(sp.traits or {}) do
        self:addBonus({
            id = "species_trait_" .. trait.id,
            source = "species",
            category = "feature",
            key = trait.id,
            value = trait,
        })
        -- keen_senses skill choice → add as proficiency bonus
        if trait.id == "keen_senses" and keenSensesSkill then
            self:addBonus({
                id = "keen_senses_skill_" .. keenSensesSkill,
                source = "keen_senses",
                category = "proficiency",
                key = "skill_" .. keenSensesSkill,
                value = true,
            })
        end
    end

    -- Lineage traits
    if lineageId then
        local lin = Species.getLineage(speciesId, lineageId)
        if lin and lin.traits then
            for _, trait in ipairs(lin.traits) do
                self:addBonus({
                    id = "lineage_trait_" .. trait.id,
                    source = "lineage",
                    category = "feature",
                    key = trait.id,
                    value = trait,
                })
            end
        end
    end
end

-- ============================================================================
-- Class Management (Multiclass)
-- ============================================================================

--- Add or set the primary class (starting class)
---@param classId string
function BCC:setStartingClass(classId)
    -- Replace or set first entry
    if #self.classLevels == 0 then
        self.classLevels[1] = { classId = classId, level = 1, subclassId = nil }
    else
        self.classLevels[1].classId = classId
        self.classLevels[1].subclassId = nil
    end
    self:_rebuildClassBonuses()
end

--- Add a multiclass level
---@param classId string
function BCC:addClassLevel(classId)
    -- Find existing entry
    for _, cl in ipairs(self.classLevels) do
        if cl.classId == classId then
            cl.level = cl.level + 1
            self:_rebuildClassBonuses()
            return
        end
    end
    -- New class
    self.classLevels[#self.classLevels + 1] = { classId = classId, level = 1, subclassId = nil }
    self:_rebuildClassBonuses()
end

--- Remove a class level (used when adjusting during creation)
---@param classId string
function BCC:removeClassLevel(classId)
    for i, cl in ipairs(self.classLevels) do
        if cl.classId == classId then
            cl.level = cl.level - 1
            if cl.level <= 0 then
                table.remove(self.classLevels, i)
            end
            self:_rebuildClassBonuses()
            return
        end
    end
end

--- Set subclass for a specific class
---@param classId string
---@param subclassId string
function BCC:setSubclass(classId, subclassId)
    for _, cl in ipairs(self.classLevels) do
        if cl.classId == classId then
            cl.subclassId = subclassId
            self:_rebuildClassBonuses()
            return
        end
    end
end

--- Rebuild class-related bonuses (save profs from starting class)
function BCC:_rebuildClassBonuses()
    self:clearBonuses("class")
    if #self.classLevels == 0 then return end

    local startClass = Classes.get(self.classLevels[1].classId)
    if not startClass then return end

    -- Save proficiencies come from starting class only
    for _, saveName in ipairs(startClass.saveProficiencies or {}) do
        self:addBonus({
            id = "class_save_" .. saveName,
            source = "class",
            category = "proficiency",
            key = "save_" .. saveName,
            value = true,
        })
    end
end

-- ============================================================================
-- Background Selection
-- ============================================================================

---@param bgId string
---@param bonusOverride table|nil custom ability bonus distribution
function BCC:setBackground(bgId, bonusOverride)
    self.background = bgId
    self.backgroundBonusOverride = bonusOverride

    self:clearBonuses("background")

    local bgData = Backgrounds.get(bgId)
    if not bgData then return end

    -- Ability bonuses (3x +1 default, or custom override)
    local bonuses = bonusOverride or bgData.abilityBonuses
    if bonuses then
        for abilityName, val in pairs(bonuses) do
            local idx = ABILITY_INDEX[abilityName]
            if idx and val > 0 then
                self:addBonus({
                    id = "bg_ability_" .. abilityName:lower() .. "_" .. val,
                    source = "background",
                    category = "ability",
                    key = idx,
                    value = val,
                })
            end
        end
    end

    -- Skill proficiencies
    for _, skill in ipairs(bgData.skillProficiencies or {}) do
        self:addBonus({
            id = "bg_skill_" .. skill,
            source = "background",
            category = "proficiency",
            key = "skill_" .. skill,
            value = true,
        })
    end

    -- Tool proficiency
    if bgData.toolProficiency and type(bgData.toolProficiency) == "string" then
        self:addBonus({
            id = "bg_tool_" .. bgData.toolProficiency,
            source = "background",
            category = "proficiency",
            key = "tool_" .. bgData.toolProficiency,
            value = true,
        })
    end
end

-- ============================================================================
-- Ability Scores (Point Buy Only)
-- ============================================================================

---@param scores number[] length 6 (base values 8-15)
function BCC:setPointBuyScores(scores)
    self.pointBuyScores = scores
end

--- Validate point buy total
---@return boolean isValid, number pointsUsed, number pointsRemaining
function BCC:validatePointBuy()
    local costs = AbilityMethods.POINT_BUY.costs
    local total = 0
    for i = 1, 6 do
        local score = self.pointBuyScores[i] or 8
        total = total + (costs[score] or 0)
    end
    local remaining = AbilityMethods.POINT_BUY.startingPoints - total
    return remaining >= 0, total, remaining
end

-- ============================================================================
-- Feat Management
-- ============================================================================

--- Add an origin feat (from background or species)
---@param featId string
---@param source string "background" or "species"
---@param choices table|nil feat-specific choices (e.g. ability bonus selection)
function BCC:addOriginFeat(featId, source, choices)
    self.feats[#self.feats + 1] = {
        featId = featId,
        source = source,
        level = 1,
        choices = choices,
    }
    self:_applyFeatBonuses(featId, source, choices)
end

--- Set general feat at L4 ASI (replaces ASI)
---@param featId string
---@param choices table|nil
function BCC:setGeneralFeat(featId, choices)
    -- Remove existing L4 feat
    for i = #self.feats, 1, -1 do
        if self.feats[i].source == "asi" then
            self:clearBonuses("feat_asi")
            table.remove(self.feats, i)
        end
    end
    self.feats[#self.feats + 1] = {
        featId = featId,
        source = "asi",
        level = 4,
        choices = choices,
    }
    self:_applyFeatBonuses(featId, "feat_asi", choices)
end

--- Apply feat effects as bonuses
function BCC:_applyFeatBonuses(featId, bonusSource, choices)
    local featData = Feats.get(featId)
    if not featData then return end

    -- Ability bonus from feat
    if featData.abilityBonus then
        local ab = featData.abilityBonus
        if type(ab) == "table" and ab.choice then
            -- Player chooses which ability — use choices
            if choices and choices.abilityBonus then
                for abilityName, val in pairs(choices.abilityBonus) do
                    local idx = ABILITY_INDEX[abilityName]
                    if idx then
                        self:addBonus({
                            id = bonusSource .. "_feat_ability_" .. abilityName:lower(),
                            source = bonusSource,
                            category = "ability",
                            key = idx,
                            value = val,
                        })
                    end
                end
            end
        elseif type(ab) == "table" and not ab.choice then
            -- Fixed ability bonus
            for abilityName, val in pairs(ab) do
                local idx = ABILITY_INDEX[abilityName]
                if idx then
                    self:addBonus({
                        id = bonusSource .. "_feat_ability_" .. abilityName:lower(),
                        source = bonusSource,
                        category = "ability",
                        key = idx,
                        value = val,
                    })
                end
            end
        end
    end

    -- Effects
    for _, eff in ipairs(featData.effects or {}) do
        self:addBonus({
            id = bonusSource .. "_feat_" .. featId .. "_" .. (eff.key or "eff"),
            source = bonusSource,
            category = eff.category or "feature",
            key = eff.key or featId,
            value = eff.value,
        })
    end
end

-- ============================================================================
-- Skill Choices
-- ============================================================================

---@param skills string[]
function BCC:setClassSkills(skills)
    self.classSkillChoices = skills
    self:clearBonuses("class_skill")
    for _, skill in ipairs(skills) do
        self:addBonus({
            id = "class_skill_" .. skill,
            source = "class_skill",
            category = "proficiency",
            key = "skill_" .. skill,
            value = true,
        })
    end
end

---@param skills string[]
function BCC:setExpertise(skills)
    self.expertiseChoices = skills
    self:clearBonuses("expertise")
    for _, skill in ipairs(skills) do
        self:addBonus({
            id = "expertise_" .. skill,
            source = "expertise",
            category = "expertise",
            key = "skill_" .. skill,
            value = true,
        })
    end
end

-- ============================================================================
-- Equipment
-- ============================================================================

---@param slotId string
---@param item table|nil
function BCC:setEquipment(slotId, item)
    self.equipment[slotId] = item
end

--- Initialize equipment from starting class
function BCC:initStartingEquipment()
    local startClass = self:getStartingClass()
    if startClass and startClass.startingEquipment then
        self.equipment = EquipSlots.fromStartingEquipment(startClass.startingEquipment)
    end
end

-- ============================================================================
-- Spell Selections
-- ============================================================================

---@param classId string
---@param selections table {cantrips?, knownSpells?, preparedSpells?, spellbook?}
function BCC:setSpellSelections(classId, selections)
    self.spellSelections[classId] = selections
end

-- ============================================================================
-- Fighting Style (Fighter)
-- ============================================================================

---@param styleId string
function BCC:setFightingStyle(styleId)
    self.fightingStyle = styleId
    self:clearBonuses("fighting_style")
    if styleId == "defense" then
        self:addBonus({
            id = "fs_defense_ac",
            source = "fighting_style",
            category = "ac",
            key = "fighting_style_defense",
            value = 1,
        })
    end
end

-- ============================================================================
-- Recalculate
-- ============================================================================

function BCC:recalculate()
    local comp = {}
    local charLevel = self:getCharacterLevel()

    -- 1. Base ability scores (Point Buy)
    local abilities = {}
    for i = 1, 6 do
        abilities[i] = self.pointBuyScores[i] or 8
    end

    -- 2. Add ability bonuses (background + feats + ASI)
    for _, b in ipairs(self.bonuses) do
        if b.category == "ability" and type(b.key) == "number" and b.key >= 1 and b.key <= 6 then
            abilities[b.key] = abilities[b.key] + (b.value or 0)
        end
    end
    -- Cap at 20
    for i = 1, 6 do
        abilities[i] = math.min(abilities[i], 20)
    end
    comp.abilities = abilities

    -- 3. Modifiers
    local mods = {}
    for i = 1, 6 do
        mods[i] = AbilityMethods.modifier(abilities[i])
    end
    comp.abilityMods = mods

    -- 4. Proficiency bonus (based on character level)
    comp.profBonus = AbilityMethods.proficiencyBonus(charLevel)

    -- 5. HP
    local hp = 0
    local conMod = mods[3]
    -- Track which character levels belong to which class
    local levelIdx = 0
    for _, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        local hitDice = classData and classData.hitDice or 8
        local fixedVal = classData and classData.hitDiceFixed or (math.floor(hitDice / 2) + 1)

        for clLvl = 1, cl.level do
            levelIdx = levelIdx + 1
            if levelIdx == 1 then
                -- Level 1: max hit dice + CON
                hp = hp + hitDice + conMod
            else
                local choice = self.hpChoices[levelIdx]
                if choice and choice.method == "roll" and choice.value then
                    hp = hp + choice.value + conMod
                else
                    hp = hp + fixedVal + conMod
                end
            end
        end
    end
    -- If no classes set yet, give default
    if levelIdx == 0 then
        hp = 8 + conMod
    end

    -- Species HP bonus (dwarf toughness: +1 per level)
    local speciesData = self.species and Species.get(self.species)
    if speciesData then
        for _, trait in ipairs(speciesData.traits or {}) do
            if trait.hpPerLevel then
                hp = hp + trait.hpPerLevel * math.max(charLevel, 1)
            end
        end
    end

    hp = math.max(hp, 1)
    comp.hp = hp

    -- 6. AC
    local ac = 10 + mods[2] -- base unarmored
    local torso = self.equipment and self.equipment.torso
    if torso and torso.acBase then
        local maxDex = torso.acMaxDex
        local dexBonus = mods[2]
        if maxDex and maxDex >= 0 then
            dexBonus = math.min(dexBonus, maxDex)
        end
        ac = torso.acBase + dexBonus
    end
    local leftHand = self.equipment and self.equipment.left_hand
    if leftHand and leftHand.acBonus then
        ac = ac + leftHand.acBonus
    end
    -- Fighting style defense bonus
    for _, b in ipairs(self.bonuses) do
        if b.category == "ac" then
            ac = ac + (b.value or 0)
        end
    end
    comp.ac = ac

    -- 7. Speed
    comp.speed = 6 -- default 30ft
    if speciesData then
        comp.speed = speciesData.speed or 6
    end
    -- Lineage speed override
    if self.lineage and speciesData then
        local lin = Species.getLineage(self.species, self.lineage)
        if lin then
            for _, trait in ipairs(lin.traits or {}) do
                if trait.speedOverride then
                    comp.speed = trait.speedOverride
                end
            end
        end
    end

    -- 8. Size
    comp.size = "medium"
    if speciesData then
        if speciesData.sizeChoice then
            comp.size = self.sizeChoice or "medium"
        else
            comp.size = speciesData.size or "medium"
        end
    end

    -- 9. Save proficiencies
    local saveProficiencies = {}
    for _, b in ipairs(self.bonuses) do
        if b.category == "proficiency" and type(b.key) == "string" then
            local saveName = b.key:match("^save_(.+)$")
            if saveName then
                local idx = ABILITY_INDEX[saveName]
                if idx then
                    saveProficiencies[idx] = true
                end
            end
        end
    end
    comp.saveProficiencies = saveProficiencies

    -- 10. Skill proficiencies
    local skillProficiencies = {}
    local skillExpertise = {}
    for _, b in ipairs(self.bonuses) do
        if b.category == "proficiency" and type(b.key) == "string" then
            local skill = b.key:match("^skill_(.+)$")
            if skill then
                skillProficiencies[skill] = true
            end
        end
        if b.category == "expertise" and type(b.key) == "string" then
            local skill = b.key:match("^skill_(.+)$")
            if skill then
                skillExpertise[skill] = true
            end
        end
    end
    comp.skillProficiencies = skillProficiencies
    comp.skillExpertise = skillExpertise

    -- 11. Armor proficiencies (union of all classes)
    local armorProfs = {}
    for clIdx, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        if classData then
            if clIdx == 1 then
                -- Starting class: full armor profs
                for _, ap in ipairs(classData.armorProficiencies or {}) do
                    armorProfs[ap] = true
                end
            else
                -- Multiclass: only multiclass profs
                for _, ap in ipairs(classData.multiclassProficiencies or {}) do
                    if ap == "light" or ap == "medium" or ap == "heavy" or ap == "shields" then
                        armorProfs[ap] = true
                    end
                end
            end
            -- Subclass bonus proficiencies
            if cl.subclassId then
                local sub = Classes.getSubclass(cl.classId, cl.subclassId)
                if sub and sub.bonusProficiencies then
                    for _, bp in ipairs(sub.bonusProficiencies) do
                        armorProfs[bp] = true
                    end
                end
            end
        end
    end
    comp.armorProficiencies = armorProfs

    -- 12. Weapon proficiencies
    local weaponProfs = {}
    for clIdx, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        if classData then
            if clIdx == 1 then
                for _, wp in ipairs(classData.weaponProficiencies or {}) do
                    weaponProfs[wp] = true
                end
            else
                for _, wp in ipairs(classData.multiclassProficiencies or {}) do
                    if wp ~= "light" and wp ~= "medium" and wp ~= "heavy" and wp ~= "shields" then
                        weaponProfs[wp] = true
                    end
                end
            end
        end
    end
    comp.weaponProficiencies = weaponProfs

    -- 13. Spellcasting
    comp.spellcasting = {}
    local totalCasterLevel = 0
    local hasMultipleSpellcasters = false
    local casterCount = 0

    for _, cl in ipairs(self.classLevels) do
        local fraction = Classes.getCasterFraction(cl.classId, cl.subclassId)
        if fraction > 0 then
            casterCount = casterCount + 1
            if fraction == 1 then
                totalCasterLevel = totalCasterLevel + cl.level
            elseif fraction == 2 then
                totalCasterLevel = totalCasterLevel + math.floor(cl.level / 2)
            elseif fraction == 3 then
                totalCasterLevel = totalCasterLevel + math.floor(cl.level / 3)
            end
        end
    end
    hasMultipleSpellcasters = casterCount > 1
    comp.totalCasterLevel = totalCasterLevel

    -- Spell slots
    if totalCasterLevel > 0 then
        if hasMultipleSpellcasters then
            comp.spellSlots = AbilityMethods.MULTICLASS_SPELL_SLOTS[totalCasterLevel] or {}
        else
            -- Single caster: use class table
            for _, cl in ipairs(self.classLevels) do
                local classData = Classes.get(cl.classId)
                if classData and classData.spellSlotTable then
                    comp.spellSlots = classData.spellSlotTable[cl.level] or {}
                    break
                end
                -- Check subclass spellcasting (1/3 casters like EK/AT)
                if cl.subclassId then
                    local sub = Classes.getSubclass(cl.classId, cl.subclassId)
                    if sub and sub.spellcasting and sub.spellcasting.spellSlotTable then
                        comp.spellSlots = sub.spellcasting.spellSlotTable[cl.level] or {}
                        break
                    end
                end
            end
        end
    end
    if not comp.spellSlots then comp.spellSlots = {} end

    -- Per-class casting info
    for _, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        if not classData then goto continue end

        local castingInfo = classData.spellcasting
        -- Check subclass for 1/3 casters
        if not castingInfo and cl.subclassId then
            local sub = Classes.getSubclass(cl.classId, cl.subclassId)
            if sub then castingInfo = sub.spellcasting end
        end

        if castingInfo then
            local abilityIdx = ABILITY_INDEX[castingInfo.ability] or 4
            local abilityMod = mods[abilityIdx]
            comp.spellcasting[cl.classId] = {
                ability = castingInfo.ability,
                abilityIndex = abilityIdx,
                spellSaveDC = 8 + comp.profBonus + abilityMod,
                spellAttackMod = comp.profBonus + abilityMod,
            }
        end
        ::continue::
    end

    -- 14. Darkvision
    comp.darkvision = 0
    if speciesData and speciesData.darkvision then
        comp.darkvision = speciesData.darkvision
    end
    -- Lineage darkvision override (e.g. Drow superior_darkvision → 120)
    if self.lineage and speciesData then
        local lin = Species.getLineage(self.species, self.lineage)
        if lin then
            for _, trait in ipairs(lin.traits or {}) do
                if trait.darkvisionOverride and trait.darkvisionOverride > comp.darkvision then
                    comp.darkvision = trait.darkvisionOverride
                end
            end
        end
    end

    -- 14b. Lineage spells (elf sub-lineage level-gated spells)
    comp.lineageSpells = {}
    if self.lineage and speciesData then
        local spells = Species.getLineageSpells(self.species, self.lineage, charLevel)
        if spells then
            comp.lineageSpells = spells
        end
    end
    comp.lineageSpellAbility = self.lineageSpellAbility

    -- 15. Features list
    local featuresList = {}
    for _, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        if classData then
            for lv = 1, cl.level do
                local lt = classData.levelTable[lv]
                if lt then
                    for _, fid in ipairs(lt.features) do
                        if fid ~= "subclass" and fid ~= "subclass_feature" then
                            local feat = classData.features[fid]
                            if feat then
                                featuresList[#featuresList + 1] = {
                                    id = fid,
                                    name = feat.name,
                                    classId = cl.classId,
                                    level = lv,
                                }
                            end
                        end
                    end
                end
            end
            -- Subclass features
            if cl.subclassId then
                local sub = Classes.getSubclass(cl.classId, cl.subclassId)
                if sub then
                    for _, sf in ipairs(sub.features or {}) do
                        if sf.level <= cl.level then
                            featuresList[#featuresList + 1] = {
                                id = sf.id,
                                name = sf.name,
                                classId = cl.classId,
                                subclassId = cl.subclassId,
                                level = sf.level,
                            }
                        end
                    end
                end
            end
        end
    end
    comp.features = featuresList

    self.computed = comp
    return comp
end

-- ============================================================================
-- Battle Template Output
-- ============================================================================

--- Generate battle template compatible with CharacterComp.new(data)
---@return table
function BCC:toBattleTemplate()
    if not self.computed then self:recalculate() end
    local c = self.computed
    local charLevel = self:getCharacterLevel()

    -- Primary class for display
    local primaryClassData = self:getStartingClass()
    local primaryClassName = primaryClassData and primaryClassData.nameEN or "Fighter"
    local primarySubclass = #self.classLevels > 0 and self.classLevels[1].subclassId or nil

    -- Build class string for multiclass display
    local classStr = primaryClassName
    if #self.classLevels > 1 then
        local parts = {}
        for _, cl in ipairs(self.classLevels) do
            local cd = Classes.get(cl.classId)
            parts[#parts + 1] = (cd and cd.nameEN or cl.classId) .. " " .. cl.level
        end
        classStr = table.concat(parts, " / ")
    end

    local template = {
        name = self.name,
        team = "player",
        class = classStr,
        subclass = primarySubclass or "None",
        level = charLevel,
        hpMax = c.hp,
        ac = c.ac,
        speed = c.speed,
        size = c.size,
        proficiencyBonus = c.profBonus,
        attributes = c.abilities,
        saveProficiencies = c.saveProficiencies,
        darkvision = c.darkvision,

        -- Weapon (from equipment)
        attackBonus = 0,
        damageDice = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
        weaponId = "unarmed",

        spellSlots = c.spellSlots or {},
        cantrips = {},
        knownSpells = {},
        features = c.features or {},
        tags = { "humanoid" },
        color = #self.classLevels > 0 and self.classLevels[1].classId or "fighter",

        -- Multiclass data
        classLevels = {},
    }

    -- Class levels for battle system
    for _, cl in ipairs(self.classLevels) do
        template.classLevels[#template.classLevels + 1] = {
            classId = cl.classId,
            level = cl.level,
            subclassId = cl.subclassId,
        }
    end

    -- Weapon from equipment
    local rightHand = self.equipment and self.equipment.right_hand
    if rightHand and rightHand.type == "weapon" then
        template.weaponId = rightHand.id or "unarmed"
        -- Determine attack ability
        local atkMod = c.abilityMods[1] -- STR default
        -- Finesse/ranged weapons use DEX if higher
        if rightHand.id == "rapier" or rightHand.id == "shortsword" or rightHand.id == "dagger"
            or rightHand.id == "shortbow" or rightHand.id == "light_crossbow" then
            atkMod = math.max(c.abilityMods[1], c.abilityMods[2])
        end
        template.attackBonus = atkMod + c.profBonus

        -- Damage dice lookup
        local weaponDamage = {
            longsword = { sides = 8, type = "slashing" },
            rapier    = { sides = 8, type = "piercing" },
            shortsword = { sides = 6, type = "piercing" },
            dagger    = { sides = 4, type = "piercing" },
            mace      = { sides = 6, type = "bludgeoning" },
            quarterstaff = { sides = 6, type = "bludgeoning" },
            shortbow  = { sides = 6, type = "piercing" },
        }
        local wd = weaponDamage[rightHand.id]
        if wd then
            template.damageDice = { count = 1, sides = wd.sides, bonus = atkMod, type = wd.type }
        end
    end

    -- Spellcasting
    local firstCasting = nil
    for _, castInfo in pairs(c.spellcasting) do
        firstCasting = castInfo
        break
    end
    if firstCasting then
        template.spellcastingAbility = firstCasting.ability
        template.spellSaveDC = firstCasting.spellSaveDC
        template.spellAttackMod = firstCasting.spellAttackMod
    end

    -- Spells from selections
    for classId, sel in pairs(self.spellSelections) do
        if sel.cantrips then
            for _, s in ipairs(sel.cantrips) do
                template.cantrips[#template.cantrips + 1] = s
            end
        end
        if sel.preparedSpells then
            for _, s in ipairs(sel.preparedSpells) do
                template.knownSpells[#template.knownSpells + 1] = s
            end
        elseif sel.knownSpells then
            for _, s in ipairs(sel.knownSpells) do
                template.knownSpells[#template.knownSpells + 1] = s
            end
        end
    end

    -- Species tag
    if self.species then
        template.tags[#template.tags + 1] = self.species
    end

    -- Lineage spells
    if c.lineageSpells and #c.lineageSpells > 0 then
        template.lineageSpells = c.lineageSpells
        template.lineageSpellAbility = c.lineageSpellAbility
    end

    return template
end

-- ============================================================================
-- Serialize / Deserialize
-- ============================================================================

---@return table
function BCC:serialize()
    return {
        _version = self._version,
        id = self.id,
        name = self.name,
        species = self.species,
        lineage = self.lineage,
        sizeChoice = self.sizeChoice,
        lineageSpellAbility = self.lineageSpellAbility,
        keenSensesSkill = self.keenSensesSkill,
        classLevels = self.classLevels,
        background = self.background,
        backgroundBonusOverride = self.backgroundBonusOverride,
        pointBuyScores = self.pointBuyScores,
        feats = self.feats,
        classSkillChoices = self.classSkillChoices,
        freeSkillChoices = self.freeSkillChoices,
        expertiseChoices = self.expertiseChoices,
        equipment = self.equipment,
        spellSelections = self.spellSelections,
        hpChoices = self.hpChoices,
        fightingStyle = self.fightingStyle,
        bonuses = self.bonuses,
    }
end

--- Deserialize v2 data. Returns nil for v1 (incompatible).
---@param data table
---@return table|nil
function BCC.Deserialize(data)
    if not data then return nil end
    -- v1 saves are incompatible
    if (data._version or 1) < 2 then
        return nil
    end

    local self = setmetatable({}, BCC)
    self._version = data._version or 2
    self.id = data.id or ("char_" .. tostring(os.time()))
    self.name = data.name or ""
    self.species = data.species
    self.lineage = data.lineage
    self.sizeChoice = data.sizeChoice
    self.lineageSpellAbility = data.lineageSpellAbility
    self.keenSensesSkill = data.keenSensesSkill
    self.classLevels = data.classLevels or {}
    self.background = data.background
    self.backgroundBonusOverride = data.backgroundBonusOverride
    self.pointBuyScores = data.pointBuyScores or { 8, 8, 8, 8, 8, 8 }
    self.feats = data.feats or {}
    self.classSkillChoices = data.classSkillChoices or {}
    self.freeSkillChoices = data.freeSkillChoices or {}
    self.expertiseChoices = data.expertiseChoices or {}
    self.equipment = data.equipment or {}
    self.spellSelections = data.spellSelections or {}
    self.hpChoices = data.hpChoices or {}
    self.fightingStyle = data.fightingStyle
    self.bonuses = data.bonuses or {}
    self.computed = nil

    self:recalculate()
    return self
end

-- ============================================================================
-- Display Helpers
-- ============================================================================

---@return string
function BCC:getSpeciesName()
    local sp = self.species and Species.get(self.species)
    if not sp then return "未选择" end
    -- 有子血统时用子血统名代替物种名
    if self.lineage then
        local lin = Species.getLineage(self.species, self.lineage)
        if lin then return lin.name end
    end
    return sp.name
end

---@return string
function BCC:getClassName()
    if #self.classLevels == 0 then return "未选择" end
    local parts = {}
    for _, cl in ipairs(self.classLevels) do
        local cd = Classes.get(cl.classId)
        local n = cd and cd.name or cl.classId
        if #self.classLevels > 1 then
            parts[#parts + 1] = n .. " " .. cl.level
        else
            parts[#parts + 1] = n
        end
    end
    return table.concat(parts, "/")
end

---@return string
function BCC:getBackgroundName()
    local bg = self.background and Backgrounds.get(self.background)
    return bg and bg.name or "未选择"
end

---@return table
function BCC:getSummary()
    if not self.computed then self:recalculate() end
    return {
        id = self.id,
        name = self.name ~= "" and self.name or "无名英雄",
        species = self:getSpeciesName(),
        background = self:getBackgroundName(),
        class = self:getClassName(),
        --- 简介: 职业·物种·背景
        subtitle = self:getClassName() .. "·" .. self:getSpeciesName() .. "·" .. self:getBackgroundName(),
        level = self:getCharacterLevel(),
        hp = self.computed.hp,
        ac = self.computed.ac,
        abilities = self.computed.abilities, -- {STR, DEX, CON, INT, WIS, CHA}
    }
end

--- Check if all required steps are complete for character creation
---@return boolean, string[] missing steps
function BCC:isComplete()
    local missing = {}
    if #self.classLevels == 0 then missing[#missing + 1] = "职业" end
    if not self.species then missing[#missing + 1] = "物种" end
    if not self.background then missing[#missing + 1] = "背景" end

    -- Check point buy validity
    local valid = self:validatePointBuy()
    if not valid then missing[#missing + 1] = "属性分配" end

    return #missing == 0, missing
end

return BCC
