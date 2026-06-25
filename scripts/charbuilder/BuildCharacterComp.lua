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
local WeaponsData = require("battle.data.weapons")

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

    -- Weapon sets (two configurations, switchable in combat)
    self.weaponSets = {
        [1] = { mainHand = nil, offHand = nil },
        [2] = { mainHand = nil, offHand = nil },
    }
    self.activeWeaponSet = 1

    -- Inventory (backpack, unlimited capacity)
    self.inventory = {}           -- item[] ordered list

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
        if type(ab) == "string" then
            -- String marker (e.g. "choice_2_or_1_1" for ASI): actual values come from choices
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
        elseif type(ab) == "table" and ab.choice then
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
    if not startClass or not startClass.startingEquipment then return end

    local overflow
    self.equipment, overflow = EquipSlots.fromStartingEquipment(startClass.startingEquipment)

    -- Populate weaponSets[1] from equipped weapons
    self.weaponSets = {
        [1] = { mainHand = nil, offHand = nil },
        [2] = { mainHand = nil, offHand = nil },
    }
    self.activeWeaponSet = 1
    if self.equipment.right_hand then
        self.weaponSets[1].mainHand = self.equipment.right_hand
    end
    -- offHand: shield, secondary weapon, or focus in left_hand (only if not two-handed)
    local lh = self.equipment.left_hand
    if lh and (lh.type == "weapon" or lh.type == "shield" or lh.type == "arcane_focus" or lh.type == "holy_symbol") then
        self.weaponSets[1].offHand = lh
    end

    -- Non-equippable items (tool, spellbook, gear) go to inventory
    self.inventory = {}
    for _, item in ipairs(startClass.startingEquipment) do
        if item.type == "tool" or item.type == "spellbook" or item.type == "gear" or item.type == "consumable" then
            self.inventory[#self.inventory + 1] = {
                id = item.id,
                name = item.name,
                type = item.type,
                weight = item.weight,
                price = item.price,
                quantity = item.quantity or 1,
                stackable = item.stackable,
            }
        end
    end
    -- Overflow items from equipment slots (e.g. second weapon when main hand is two-handed) go to inventory
    for _, item in ipairs(overflow or {}) do
        self.inventory[#self.inventory + 1] = {
            id = item.id,
            name = item.name,
            type = item.type,
            weight = item.weight,
            price = item.price,
            quantity = item.quantity or 1,
            stackable = item.stackable,
        }
    end
end

-- ============================================================================
-- Weapon Set Management
-- ============================================================================

--- Switch active weapon set (1↔2), syncing equipment.right_hand / left_hand
function BCC:switchWeaponSet()
    local oldSet = self.activeWeaponSet
    -- Save current hand slots to old weapon set
    self.weaponSets[oldSet].mainHand = self.equipment.right_hand
    self.weaponSets[oldSet].offHand = self.equipment.left_hand

    -- Toggle
    local newSet = (oldSet == 1) and 2 or 1
    self.activeWeaponSet = newSet

    -- Load new weapon set into hand slots
    self.equipment.right_hand = self.weaponSets[newSet].mainHand
    self.equipment.left_hand = self.weaponSets[newSet].offHand
end

--- Sync current hand slots into the active weapon set (call after manual equip changes)
function BCC:syncWeaponSetFromEquipment()
    local set = self.activeWeaponSet
    self.weaponSets[set].mainHand = self.equipment.right_hand
    self.weaponSets[set].offHand = self.equipment.left_hand
end

-- ============================================================================
-- Inventory Management
-- ============================================================================

--- Add an item to inventory (backpack)
---@param item table {id, name, type, weight?, price?, stackable?, quantity?}
function BCC:addToInventory(item)
    -- Stackable: merge with existing
    if item.stackable then
        for _, existing in ipairs(self.inventory) do
            if existing.id == item.id then
                existing.quantity = (existing.quantity or 1) + (item.quantity or 1)
                return
            end
        end
    end
    self.inventory[#self.inventory + 1] = {
        id = item.id,
        name = item.name,
        type = item.type,
        weight = item.weight,
        price = item.price,
        stackable = item.stackable,
        quantity = item.quantity or 1,
        description = item.description,
    }
end

--- Remove an item from inventory by index
---@param index number 1-based index
---@return table|nil removed item
function BCC:removeFromInventory(index)
    if index < 1 or index > #self.inventory then return nil end
    return table.remove(self.inventory, index)
end

--- Find an inventory item by id
---@param itemId string
---@return table|nil item, number|nil index
function BCC:findInInventory(itemId)
    for i, item in ipairs(self.inventory) do
        if item.id == itemId then
            return item, i
        end
    end
    return nil, nil
end

--- Unequip item from slot → move to inventory
---@param slotId string
function BCC:unequipToInventory(slotId)
    local item = self.equipment[slotId]
    if not item then return end
    self.equipment[slotId] = nil
    self:addToInventory(item)
    self:syncWeaponSetFromEquipment()
end

--- Equip item from inventory to slot (moves old item to inventory if needed)
--- Handles two-handed weapon logic:
---   - Equipping two-handed weapon to right_hand → clears left_hand
---   - Equipping anything to left_hand when right_hand is two-handed → clears right_hand first
---   - Two-handed weapon cannot go to left_hand (redirects to right_hand)
---@param inventoryIndex number 1-based
---@param slotId string target slot
function BCC:equipFromInventory(inventoryIndex, slotId)
    local item = self.inventory[inventoryIndex]
    if not item then return end

    -- Two-handed weapon: always goes to right_hand
    if item.type == "weapon" and item.id then
        local wdata = WeaponsData[item.id]
        if wdata and wdata.twoHanded then
            slotId = "right_hand"
        end
    end

    -- If equipping to left_hand and right_hand has a two-handed weapon, clear right_hand first
    if slotId == "left_hand" then
        local rh = self.equipment.right_hand
        if rh and rh.type == "weapon" and rh.id then
            local rhData = WeaponsData[rh.id]
            if rhData and rhData.twoHanded then
                self:addToInventory(rh)
                self.equipment.right_hand = nil
            end
        end
    end

    -- If slot occupied, move old item to inventory first
    local old = self.equipment[slotId]
    if old then
        self:addToInventory(old)
    end

    -- Remove from inventory and equip
    table.remove(self.inventory, inventoryIndex)
    self.equipment[slotId] = item

    -- Two-handed weapon in right_hand: clear left_hand
    if item.type == "weapon" and slotId == "right_hand" and item.id then
        local wdata = WeaponsData[item.id]
        if wdata and wdata.twoHanded then
            local lh = self.equipment.left_hand
            if lh then
                self:addToInventory(lh)
                self.equipment.left_hand = nil
            end
        end
    end

    self:syncWeaponSetFromEquipment()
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

    -- Feat HP bonus (tough: +2 per level)
    for _, b in ipairs(self.bonuses) do
        if b.category == "hp" and b.key == "hp_per_level" then
            hp = hp + (b.value or 0) * math.max(charLevel, 1)
        end
    end

    hp = math.max(hp, 1)
    comp.hp = hp

    -- 6. AC (PHB5R complete rules)
    -- armorProficiencies computed later in §11, we need it early here
    -- Pre-compute armor profs for AC/speed checks
    local armorProfsEarly = {}
    for clIdx, cl in ipairs(self.classLevels) do
        local cd = Classes.get(cl.classId)
        if cd then
            if clIdx == 1 then
                for _, ap in ipairs(cd.armorProficiencies or {}) do
                    armorProfsEarly[ap] = true
                end
            else
                for _, ap in ipairs(cd.multiclassProficiencies or {}) do
                    if ap == "light" or ap == "medium" or ap == "heavy" or ap == "shields" then
                        armorProfsEarly[ap] = true
                    end
                end
            end
            if cl.subclassId then
                local sub = Classes.getSubclass(cl.classId, cl.subclassId)
                if sub and sub.bonusProficiencies then
                    for _, bp in ipairs(sub.bonusProficiencies) do
                        armorProfsEarly[bp] = true
                    end
                end
            end
        end
    end
    -- Feats that grant armor training
    for _, feat in ipairs(self.feats) do
        local fd = Feats.get and Feats.get(feat.featId)
        if fd and fd.effects then
            for _, eff in ipairs(fd.effects) do
                if eff.type == "armor_proficiency" then
                    armorProfsEarly[eff.value] = true
                end
            end
        end
    end

    local ac = 10 + mods[2] -- base unarmored
    local torso = self.equipment and self.equipment.torso
    local wearingArmor = false
    if torso and torso.acBase then
        wearingArmor = true
        local maxDex = torso.acMaxDex
        local dexBonus = mods[2]
        if maxDex and maxDex >= 0 then
            dexBonus = math.min(dexBonus, maxDex)
        end
        ac = torso.acBase + dexBonus
    end

    -- Shield AC bonus (only if proficient with shields)
    local leftHand = self.equipment and self.equipment.left_hand
    if leftHand and leftHand.acBonus then
        if armorProfsEarly["shields"] then
            ac = ac + leftHand.acBonus
        end
        -- Without shield proficiency: shield still occupies slot but gives no AC
    end

    -- Fighting style defense bonus (only when wearing armor)
    for _, b in ipairs(self.bonuses) do
        if b.category == "ac" then
            if b.key == "fighting_style_defense" then
                if wearingArmor then
                    ac = ac + (b.value or 0)
                end
            else
                ac = ac + (b.value or 0)
            end
        end
    end
    comp.ac = ac

    -- 7. Speed
    comp.speed = 6 -- default 30ft (6 tiles)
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
    -- Heavy armor strength requirement penalty: -2 tiles (-10ft) if STR too low
    if torso and torso.strRequirement then
        if abilities[1] < torso.strRequirement then
            comp.speed = math.max(comp.speed - 2, 1)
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
            if skill and not skill:match("_count$") then
                skillProficiencies[skill] = true
            end
        end
        if b.category == "expertise" and type(b.key) == "string" then
            local skill = b.key:match("^skill_(.+)$")
            if skill and not skill:match("_count$") then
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
                                    description = feat.description,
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
                                description = sf.description,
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

    -- 16. Resistances / Condition advantages / Condition immunities
    --     Collected from species traits, lineage traits, and feat effects
    local resistances = {}       -- { [damageType] = true }
    local condAdvantages = {}    -- { [condition] = true }
    local condImmunities = {}    -- { [condition] = true }
    local passiveTags = {}       -- { [tag] = value_or_true }

    --- Helper: process an effects array
    local function collectEffects(effects)
        if not effects then return end
        for _, eff in ipairs(effects) do
            if eff.type == "resistance" then
                resistances[eff.damageType] = true
            elseif eff.type == "condition_advantage" then
                condAdvantages[eff.condition] = true
            elseif eff.type == "condition_immunity" then
                condImmunities[eff.condition] = true
            elseif eff.type == "passive" and eff.tag then
                passiveTags[eff.tag] = eff  -- store the whole effect for rich data
            elseif eff.type == "reaction" and eff.tag then
                passiveTags[eff.tag] = eff  -- reactions are passive abilities triggered on events
            elseif eff.type == "ac_bonus" then
                passiveTags["ac_bonus_" .. (eff.condition or "all")] = eff
            elseif eff.type == "damage_bonus" then
                passiveTags["damage_bonus_" .. (eff.condition or "all")] = eff
            end
        end
    end

    -- Species traits effects
    if speciesData then
        for _, trait in ipairs(speciesData.traits or {}) do
            collectEffects(trait.effects)
        end
    end
    -- Lineage traits effects
    if self.lineage and speciesData then
        local lin = Species.getLineage(self.species, self.lineage)
        if lin then
            for _, trait in ipairs(lin.traits or {}) do
                collectEffects(trait.effects)
            end
        end
    end
    -- Feat effects (from bonuses that carry feature data with effects)
    for _, feat in ipairs(self.feats) do
        local featData = Feats.get(feat.featId)
        if featData then
            collectEffects(featData.effects)
        end
    end

    comp.resistances = resistances
    comp.conditionAdvantages = condAdvantages
    comp.conditionImmunities = condImmunities
    comp.passiveTags = passiveTags

    -- 17. Class resources (from feature resource definitions and subclass features)
    --     Also includes species/lineage trait resources (e.g. stonecunning)
    local classResources = {}  -- { { resourceId, classId, featureId, featureName, usesMax, rechargeOn, ... }, ... }

    --- Helper: resolve a usesMax expression
    local function resolveUsesMax(res)
        if res.usesMaxByLevel then
            -- Find the highest level entry <= current character level
            for checkLv = charLevel, 1, -1 do
                if res.usesMaxByLevel[checkLv] then
                    return res.usesMaxByLevel[checkLv]
                end
            end
            return nil
        elseif res.usesMax then
            if res.usesMax == "proficiency_bonus" then
                return comp.profBonus
            elseif res.usesMax == "wis_mod_min1" then
                return math.max(mods[5], 1)
            else
                return tonumber(res.usesMax) or 1
            end
        end
        return nil
    end

    -- Species/lineage trait resources (e.g. stonecunning)
    if speciesData then
        for _, trait in ipairs(speciesData.traits or {}) do
            for _, eff in ipairs(trait.effects or {}) do
                if eff.type == "resource" then
                    local usesMax = resolveUsesMax(eff)
                    if usesMax and usesMax > 0 then
                        classResources[#classResources + 1] = {
                            resourceId = eff.resourceId,
                            source = "species",
                            featureId = trait.id,
                            featureName = trait.name,
                            usesMax = usesMax,
                            rechargeOn = eff.rechargeOn,
                        }
                    end
                end
            end
        end
    end

    for _, cl in ipairs(self.classLevels) do
        local classData2 = Classes.get(cl.classId)
        if classData2 then
            -- Class features with resources
            for lv = 1, cl.level do
                local lt = classData2.levelTable[lv]
                if lt then
                    for _, fid in ipairs(lt.features) do
                        local feat = classData2.features[fid]
                        if feat and feat.resource then
                            local res = feat.resource
                            local usesMax = resolveUsesMax(res)

                            -- HP-pool resources (e.g. arcane_ward) have no usesMax but have hpFormula
                            if (usesMax and usesMax > 0) or res.hpFormula then
                                classResources[#classResources + 1] = {
                                    resourceId = res.resourceId,
                                    classId = cl.classId,
                                    featureId = fid,
                                    featureName = feat.name,
                                    usesMax = usesMax or 0,
                                    rechargeOn = res.rechargeOn,
                                    diceSides = res.diceSides, -- for superiority dice etc.
                                    hpFormula = res.hpFormula, -- for arcane ward etc.
                                    effects = feat.effects,
                                }
                            end
                        end
                        -- Collect class feature effects into passiveTags
                        if feat then
                            collectEffects(feat.effects)
                        end
                    end
                end
            end

            -- Subclass features with resources
            if cl.subclassId then
                local sub = Classes.getSubclass(cl.classId, cl.subclassId)
                if sub then
                    for _, sf in ipairs(sub.features or {}) do
                        if sf.level <= cl.level then
                            if sf.resource then
                                local res = sf.resource
                                local usesMax = resolveUsesMax(res)

                                if (usesMax and usesMax > 0) or res.hpFormula then
                                    classResources[#classResources + 1] = {
                                        resourceId = res.resourceId,
                                        classId = cl.classId,
                                        subclassId = cl.subclassId,
                                        featureId = sf.id,
                                        featureName = sf.name,
                                        usesMax = usesMax or 0,
                                        rechargeOn = res.rechargeOn,
                                        diceSides = res.diceSides,
                                        hpFormula = res.hpFormula,
                                        effects = sf.effects,
                                    }
                                end
                            end
                            -- Collect subclass feature effects into passiveTags
                            collectEffects(sf.effects)
                        end
                    end
                end
            end
        end
    end

    -- Fighting style effects
    if self.fightingStyle then
        local startClass = self:getStartingClass()
        if startClass and startClass.features and startClass.features.fighting_style then
            local fsFeature = startClass.features.fighting_style
            for _, choice in ipairs(fsFeature.choices or {}) do
                if choice.id == self.fightingStyle then
                    collectEffects(choice.effects)
                    break
                end
            end
        end
    end

    comp.classResources = classResources

    -- 18. Equipped weapons (structured, data-driven via weapons.lua)
    local equippedWeapons = {}
    for slotId, item in pairs(self.equipment or {}) do
        if item and item.type == "weapon" and item.id then
            local wdata = WeaponsData[item.id]
            if wdata then
                -- Determine attack ability mod
                local atkAbilityIdx = ABILITY_INDEX[wdata.abilityMod] or 1  -- fallback STR
                local atkMod = mods[atkAbilityIdx]

                -- Finesse: use higher of STR/DEX
                if wdata.finesse then
                    atkMod = math.max(mods[1], mods[2])
                end

                equippedWeapons[#equippedWeapons + 1] = {
                    weaponId = item.id,
                    slot = slotId,
                    name = wdata.name,
                    range = wdata.range,
                    finesse = wdata.finesse or false,
                    light = wdata.light or false,
                    twoHanded = wdata.twoHanded or false,
                    versatile = wdata.versatile or false,
                    attackBonus = atkMod + comp.profBonus,
                    abilityMod = atkMod,
                    damage = {
                        count = wdata.damage.count,
                        sides = wdata.damage.sides,
                        bonus = atkMod,
                        type = wdata.damage.type,
                    },
                }
            end
        end
    end
    -- Unarmed fallback
    if #equippedWeapons == 0 then
        local strMod = mods[1]
        equippedWeapons[1] = {
            weaponId = "unarmed",
            slot = "right_hand",
            name = "徒手打击",
            range = "melee",
            finesse = false,
            light = false,
            twoHanded = false,
            versatile = false,
            attackBonus = strMod + comp.profBonus,
            abilityMod = strMod,
            damage = { count = 1, sides = 1, bonus = strMod, type = "bludgeoning" },
        }
    end
    comp.equippedWeapons = equippedWeapons

    -- 18b. Weapon Masteries (auto-select from equipped + proficient weapons)
    -- Determine mastery count from class features (e.g. fighter: 3 at lv1, 4 at lv4)
    local masteryCount = 0
    for _, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        if classData and classData.features and classData.features.weapon_mastery then
            local countTable = classData.features.weapon_mastery.masteryCountByLevel
            if countTable then
                for lv = cl.level, 1, -1 do
                    if countTable[lv] then
                        masteryCount = math.max(masteryCount, countTable[lv])
                        break
                    end
                end
            end
        end
    end

    local weaponMasteries = {}
    if masteryCount > 0 then
        -- Priority: equipped weapons first
        local added = {}
        for _, ew in ipairs(equippedWeapons) do
            if ew.weaponId ~= "unarmed" and not added[ew.weaponId] then
                weaponMasteries[#weaponMasteries + 1] = ew.weaponId
                added[ew.weaponId] = true
                if #weaponMasteries >= masteryCount then break end
            end
        end
        -- Fill remaining slots from starting equipment weapons
        if #weaponMasteries < masteryCount then
            for _, cl in ipairs(self.classLevels) do
                local classData = Classes.get(cl.classId)
                if classData and classData.startingEquipment then
                    for _, eq in ipairs(classData.startingEquipment) do
                        if eq.type == "weapon" and eq.id and not added[eq.id] then
                            local wdata = WeaponsData[eq.id]
                            if wdata and wdata.mastery then
                                weaponMasteries[#weaponMasteries + 1] = eq.id
                                added[eq.id] = true
                                if #weaponMasteries >= masteryCount then break end
                            end
                        end
                    end
                end
                if #weaponMasteries >= masteryCount then break end
            end
        end
    end
    comp.weaponMasteries = weaponMasteries

    -- 19. Cantrips and prepared spells (from spell selections)
    local allCantrips = {}
    local allPreparedSpells = {}
    for classId, sel in pairs(self.spellSelections) do
        if sel.cantrips then
            for _, s in ipairs(sel.cantrips) do
                allCantrips[#allCantrips + 1] = s
            end
        end
        if sel.preparedSpells then
            for _, s in ipairs(sel.preparedSpells) do
                allPreparedSpells[#allPreparedSpells + 1] = s
            end
        elseif sel.knownSpells then
            for _, s in ipairs(sel.knownSpells) do
                allPreparedSpells[#allPreparedSpells + 1] = s
            end
        end
    end
    -- 19b. Domain spells (always prepared, don't count against limit)
    local alwaysPreparedSet = {} ---@type table<string, boolean>
    for _, cl in ipairs(self.classLevels) do
        if cl.subclassId then
            local sub = Classes.getSubclass(cl.classId, cl.subclassId)
            if sub and sub.domainSpells then
                for reqLevel, spells in pairs(sub.domainSpells) do
                    if cl.level >= reqLevel then
                        for _, spellId in ipairs(spells) do
                            alwaysPreparedSet[spellId] = true
                        end
                    end
                end
            end
        end
    end
    -- Merge domain spells into preparedSpells (deduplicate)
    if next(alwaysPreparedSet) then
        local existingSet = {}
        for _, s in ipairs(allPreparedSpells) do existingSet[s] = true end
        for spellId in pairs(alwaysPreparedSet) do
            if not existingSet[spellId] then
                allPreparedSpells[#allPreparedSpells + 1] = spellId
            end
        end
    end

    comp.cantrips = allCantrips
    comp.preparedSpells = allPreparedSpells
    comp.alwaysPreparedSpells = alwaysPreparedSet -- UI: domain spells (locked)

    -- 19c. Spellbook data (wizard-type casters)
    local allSpellbooks = {}
    for classId, sel in pairs(self.spellSelections) do
        if sel.spellbook and #sel.spellbook > 0 then
            allSpellbooks[classId] = sel.spellbook
        end
    end
    comp.spellbook = allSpellbooks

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

    -- Weapon from equipped weapons (data-driven via weapons.lua, computed in recalculate)
    if c.equippedWeapons and #c.equippedWeapons > 0 then
        -- Use first equipped weapon (primary)
        local pw = c.equippedWeapons[1]
        template.weaponId = pw.weaponId
        template.attackBonus = pw.attackBonus
        template.damageDice = {
            count = pw.damage.count,
            sides = pw.damage.sides,
            bonus = pw.damage.bonus,
            type = pw.damage.type,
        }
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

    -- Spells from snapshot (already collected in recalculate)
    template.cantrips = c.cantrips or {}
    template.knownSpells = c.preparedSpells or {}
    template.alwaysPreparedSpells = c.alwaysPreparedSpells or {}

    -- Species tag
    if self.species then
        template.tags[#template.tags + 1] = self.species
    end

    -- Lineage spells
    if c.lineageSpells and #c.lineageSpells > 0 then
        template.lineageSpells = c.lineageSpells
        template.lineageSpellAbility = c.lineageSpellAbility
    end

    -- Snapshot fields (new: resistances, conditions, class resources, equipped weapons)
    template.resistances = c.resistances
    template.conditionAdvantages = c.conditionAdvantages
    template.conditionImmunities = c.conditionImmunities
    template.passiveTags = c.passiveTags
    template.classResources = c.classResources
    template.equippedWeapons = c.equippedWeapons
    template.weaponMasteries = c.weaponMasteries

    -- Weapon sets for combat switching
    template.weaponSets = self.weaponSets
    template.activeWeaponSet = self.activeWeaponSet

    return template
end

-- ============================================================================
-- Level-Up Helpers
-- ============================================================================

--- Get list of classes available for level-up (existing + multiclass candidates).
--- Returns array of {classId, currentLevel, newLevel, isNew, classData}.
---@return table[]
function BCC:getAvailableUpgradeClasses()
    if not self.computed then self:recalculate() end

    local charLevel = self:getCharacterLevel()
    if charLevel >= 5 then return {} end -- level cap

    local result = {}

    -- 1. Current classes: always available (if class level < 5)
    for _, cl in ipairs(self.classLevels) do
        local classData = Classes.get(cl.classId)
        if classData then
            result[#result + 1] = {
                classId = cl.classId,
                currentLevel = cl.level,
                newLevel = cl.level + 1,
                isNew = false,
                classData = classData,
            }
        end
    end

    -- 2. Multiclass candidates: need own + target requirements
    local abilities = {}
    if self.computed and self.computed.abilities then
        local abilNames = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }
        for i, name in ipairs(abilNames) do
            abilities[name] = self.computed.abilities[i]
        end
    end

    -- Must meet multiclass req for ALL current classes first
    local meetsOwnReq = true
    for _, cl in ipairs(self.classLevels) do
        if not Classes.checkMulticlassRequirement(cl.classId, abilities) then
            meetsOwnReq = false
            break
        end
    end

    if meetsOwnReq then
        local existingIds = {}
        for _, cl in ipairs(self.classLevels) do
            existingIds[cl.classId] = true
        end

        for _, classId in ipairs(Classes.getOrderedIds()) do
            if not existingIds[classId] then
                if Classes.checkMulticlassRequirement(classId, abilities) then
                    local classData = Classes.get(classId)
                    if classData then
                        result[#result + 1] = {
                            classId = classId,
                            currentLevel = 0,
                            newLevel = 1,
                            isNew = true,
                            classData = classData,
                        }
                    end
                end
            end
        end
    end

    return result
end

--- Determine wizard steps needed for a specific level-up.
--- Returns ordered array of {id, label, conditional?} step descriptors.
---@param classId string
---@param newClassLevel number the NEW level in this class (after upgrade)
---@param isNewClass boolean whether this is a multiclass first entry
---@return table[]
function BCC:getLevelUpSteps(classId, newClassLevel, isNewClass)
    local classData = Classes.get(classId)
    if not classData then return {} end

    local steps = {}

    -- ── Multiclass first entry (new class, level 1) ──
    if isNewClass then
        steps[#steps + 1] = { id = "multiclass_prof", label = "兼职熟练项" }

        -- Class-specific 1st level choices (e.g. fighting style)
        local levelEntry = classData.levelTable and classData.levelTable[1]
        if levelEntry then
            for _, featId in ipairs(levelEntry.features or {}) do
                if featId == "fighting_style" then
                    steps[#steps + 1] = { id = "fighting_style", label = "战斗风格" }
                end
            end
        end

        -- Spells (caster class)
        if classData.spellcasting then
            steps[#steps + 1] = { id = "spells", label = "法术选择" }
        end

        -- Features overview
        steps[#steps + 1] = { id = "features", label = "新特性总览" }
        -- HP (multiclass: NOT max at level 1)
        steps[#steps + 1] = { id = "hp", label = "生命值确认" }
        return steps
    end

    -- ── Normal level-up ──
    local levelEntry = classData.levelTable and classData.levelTable[newClassLevel]
    if not levelEntry then
        return { { id = "hp", label = "生命值确认" } }
    end

    -- Quick lookup set for features at this level
    local featureSet = {}
    for _, fid in ipairs(levelEntry.features or {}) do featureSet[fid] = true end

    -- 1. Subclass selection (at subclassLevel, typically 3)
    if featureSet["subclass"] then
        steps[#steps + 1] = { id = "subclass", label = "子职业选择" }
        -- Placeholder for subclass-specific extra choices (maneuvers, spells, etc.)
        -- The UI should show/skip this based on the actual subclass chosen.
        steps[#steps + 1] = { id = "subclass_extra", label = "子职业附加选择", conditional = true }
    end

    -- 2. ASI / Feat (level 4)
    if featureSet["asi"] then
        steps[#steps + 1] = { id = "asi", label = "属性/专长" }
    end

    -- 3. Spells (if class or subclass has spellcasting at this level)
    local hasCasting = false
    if classData.spellcasting then
        hasCasting = true
    else
        -- Check subclass spellcasting (EK, AT, etc.)
        local currentSub = nil
        for _, cl in ipairs(self.classLevels) do
            if cl.classId == classId then
                currentSub = cl.subclassId
                break
            end
        end
        if currentSub then
            local sub = Classes.getSubclass(classId, currentSub)
            if sub and sub.spellcasting then
                if newClassLevel >= (classData.subclassLevel or 3) then
                    hasCasting = true
                end
            end
        end
    end
    if hasCasting then
        steps[#steps + 1] = { id = "spells", label = "法术更新" }
    end

    -- 4. Features overview (non-meta features, profBonus change, or subclass features)
    local hasDisplayFeatures = false
    for _, fid in ipairs(levelEntry.features or {}) do
        if fid ~= "asi" and fid ~= "subclass" and fid ~= "spellcasting" then
            hasDisplayFeatures = true
            break
        end
    end
    -- ProfBonus change?
    if not hasDisplayFeatures and newClassLevel > 1 then
        local prevEntry = classData.levelTable[newClassLevel - 1]
        if prevEntry and levelEntry.profBonus ~= prevEntry.profBonus then
            hasDisplayFeatures = true
        end
    end
    -- Subclass features at this level?
    if not hasDisplayFeatures then
        local currentSub = nil
        for _, cl in ipairs(self.classLevels) do
            if cl.classId == classId then
                currentSub = cl.subclassId
                break
            end
        end
        if currentSub then
            local sub = Classes.getSubclass(classId, currentSub)
            if sub and sub.features then
                for _, f in ipairs(sub.features) do
                    if f.level == newClassLevel then
                        hasDisplayFeatures = true
                        break
                    end
                end
            end
        end
    end
    if hasDisplayFeatures then
        steps[#steps + 1] = { id = "features", label = "新特性总览" }
    end

    -- 5. HP (always present)
    steps[#steps + 1] = { id = "hp", label = "生命值确认" }

    return steps
end

--- Collect all new features gained at a given class level.
--- Returns array of {id, name, description, source, classId, data?, ...}.
--- Excludes meta-features (asi, subclass) that have dedicated wizard steps.
---@param classId string
---@param newClassLevel number
---@return table[]
function BCC:getNewFeatures(classId, newClassLevel)
    local classData = Classes.get(classId)
    if not classData then return {} end

    local result = {}
    local levelEntry = classData.levelTable and classData.levelTable[newClassLevel]

    -- Class features from levelTable
    if levelEntry then
        for _, featId in ipairs(levelEntry.features or {}) do
            if featId ~= "asi" and featId ~= "subclass" then
                local featData = classData.features and classData.features[featId]
                if featData then
                    result[#result + 1] = {
                        id = featId,
                        name = featData.name,
                        description = featData.description,
                        source = "class",
                        classId = classId,
                        data = featData,
                    }
                end
            end
        end

        -- Proficiency bonus change
        if newClassLevel > 1 then
            local prevEntry = classData.levelTable[newClassLevel - 1]
            if prevEntry and levelEntry.profBonus ~= prevEntry.profBonus then
                result[#result + 1] = {
                    id = "prof_bonus_up",
                    name = "熟练加值提升",
                    description = string.format(
                        "熟练加值 +%d → +%d，影响所有熟练的技能检定、攻击骰、豁免和法术DC。",
                        prevEntry.profBonus, levelEntry.profBonus),
                    source = "level",
                    isProfBonus = true,
                    oldValue = prevEntry.profBonus,
                    newValue = levelEntry.profBonus,
                }
            end
        end
    end

    -- Subclass features at this level
    local currentSub = nil
    for _, cl in ipairs(self.classLevels) do
        if cl.classId == classId then
            currentSub = cl.subclassId
            break
        end
    end
    if currentSub then
        local sub = Classes.getSubclass(classId, currentSub)
        if sub and sub.features then
            for _, f in ipairs(sub.features) do
                if f.level == newClassLevel then
                    result[#result + 1] = {
                        id = f.id,
                        name = f.name,
                        description = f.description,
                        source = "subclass",
                        classId = classId,
                        subclassId = currentSub,
                        data = f,
                    }
                end
            end
        end
    end

    -- Spell slot unlock (new spell level)
    local slotTable = classData.spellSlotTable
    if not slotTable then
        -- Check subclass spell slot table (EK/AT)
        if currentSub then
            local sub = Classes.getSubclass(classId, currentSub)
            if sub and sub.spellcasting and sub.spellcasting.spellSlotTable then
                slotTable = sub.spellcasting.spellSlotTable
            end
        end
    end
    if slotTable then
        local newSlots = slotTable[newClassLevel]
        local oldSlots = newClassLevel > 1 and slotTable[newClassLevel - 1] or nil
        if newSlots then
            local newMaxLevel = #newSlots
            local oldMaxLevel = oldSlots and #oldSlots or 0
            if newMaxLevel > oldMaxLevel then
                result[#result + 1] = {
                    id = "new_spell_level_" .. newMaxLevel,
                    name = string.format("%d环法术位解锁", newMaxLevel),
                    description = string.format(
                        "获得 %d 个 %d 环法术位。",
                        newSlots[newMaxLevel], newMaxLevel),
                    source = "spellcasting",
                    isSpellSlot = true,
                }
            end
        end
    end

    return result
end

--- Apply all level-up choices and recalculate.
---@param classId string
---@param choices table {subclassId?, hpChoice?, feat?, spellSelections?, fightingStyle?}
function BCC:applyLevelUp(classId, choices)
    choices = choices or {}

    -- 1. Add class level (handles both existing and new class)
    self:addClassLevel(classId)

    -- 2. Subclass
    if choices.subclassId then
        self:setSubclass(classId, choices.subclassId)
    end

    -- 3. HP choice (keyed by total character level)
    local charLevel = self:getCharacterLevel()
    if choices.hpChoice then
        self.hpChoices[charLevel] = choices.hpChoice
    else
        self.hpChoices[charLevel] = { method = "fixed" }
    end

    -- 4. ASI: either ability_score_improvement or a general feat
    if choices.feat then
        self:setGeneralFeat(choices.feat.featId, choices.feat.choices)
    end

    -- 5. Spell selections
    if choices.spellSelections then
        self.spellSelections[classId] = choices.spellSelections
    end

    -- 6. Fighting style
    if choices.fightingStyle then
        self.fightingStyle = choices.fightingStyle
    end

    -- 7. Recalculate everything
    self:recalculate()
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
        weaponSets = self.weaponSets,
        activeWeaponSet = self.activeWeaponSet,
        inventory = self.inventory,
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
    self.weaponSets = data.weaponSets or {
        [1] = { mainHand = nil, offHand = nil },
        [2] = { mainHand = nil, offHand = nil },
    }
    self.activeWeaponSet = data.activeWeaponSet or 1
    self.inventory = data.inventory or {}
    self.spellSelections = data.spellSelections or {}
    -- 数据迁移: 旧存档的法术书施法者(法师)没有 spellbook 字段
    for classId, sel in pairs(self.spellSelections) do
        if not sel.spellbook then
            local classData = Classes.get(classId)
            local castInfo = classData and classData.spellcasting
            if castInfo and castInfo.spellbookStart then
                -- 旧数据中 preparedSpells 既是法术书也是准备法术
                if sel.preparedSpells and #sel.preparedSpells > 0 then
                    sel.spellbook = {}
                    for _, s in ipairs(sel.preparedSpells) do
                        sel.spellbook[#sel.spellbook + 1] = s
                    end
                end
            end
        end
    end
    self.hpChoices = data.hpChoices or {}
    self.fightingStyle = data.fightingStyle
    self.bonuses = data.bonuses or {}
    self.computed = nil

    -- 数据迁移: 修复双手武器同时占用左右手的错误数据
    self:_fixTwoHandedConflicts()

    self:recalculate()
    return self
end

--- 修复双手武器冲突: 修复两个武器组 + 装备一致性
function BCC:_fixTwoHandedConflicts()
    if not self.equipment or not self.weaponSets then return end

    -- Safety: 如果当前武器组为空但装备栏有物品, 先同步到武器组
    local activeIdx = self.activeWeaponSet or 1
    local activeSet = self.weaponSets[activeIdx]
    if activeSet and not activeSet.mainHand and not activeSet.offHand then
        if self.equipment.right_hand or self.equipment.left_hand then
            activeSet.mainHand = self.equipment.right_hand
            activeSet.offHand = self.equipment.left_hand
        end
    end

    local dirty = false

    -- 修复两个武器组的双手武器冲突
    for setIdx = 1, 2 do
        local ws = self.weaponSets[setIdx]
        if not ws then
            self.weaponSets[setIdx] = { mainHand = nil, offHand = nil }
        else
            -- Case 1: 主手是双手武器 → 副手应为空
            if ws.mainHand and ws.mainHand.type == "weapon" and ws.mainHand.id then
                local mhData = WeaponsData[ws.mainHand.id]
                if mhData and mhData.twoHanded and ws.offHand then
                    self:addToInventory(ws.offHand)
                    ws.offHand = nil
                    dirty = true
                end
            end
            -- Case 2: 副手是双手武器 → 不合法位置, 移到背包
            if ws.offHand and ws.offHand.type == "weapon" and ws.offHand.id then
                local ohData = WeaponsData[ws.offHand.id]
                if ohData and ohData.twoHanded then
                    self:addToInventory(ws.offHand)
                    ws.offHand = nil
                    dirty = true
                end
            end
        end
    end

    -- 将修复后的当前武器组同步回装备栏
    if dirty then
        local set = self.weaponSets[self.activeWeaponSet]
        if set then
            self.equipment.right_hand = set.mainHand
            self.equipment.left_hand = set.offHand
        end
    end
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
