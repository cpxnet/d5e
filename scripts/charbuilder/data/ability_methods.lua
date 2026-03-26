--- DnD 5.5e (PHB 2024) Ability Score & Progression Methods
--- Point Buy only (Standard Array removed)
--- @module charbuilder.data.ability_methods

local methods = {}

-- Point Buy: spend points to increase scores from a base of 8
methods.POINT_BUY = {
    startingPoints = 27,
    startingScore = 8,
    maxScore = 15,
    minScore = 8,
    costs = {
        [8] = 0, [9] = 1, [10] = 2, [11] = 3,
        [12] = 4, [13] = 5, [14] = 7, [15] = 9,
    },
}

-- Experience points required for each level (cumulative)
methods.XP_TABLE = {
    [1] = 0,
    [2] = 300,
    [3] = 900,
    [4] = 2700,
    [5] = 6500,
}

-- Multiclass spell slot table (keyed by combined caster level)
-- Used when a character has multiple spellcasting classes
methods.MULTICLASS_SPELL_SLOTS = {
    [1] = { 2 },
    [2] = { 3 },
    [3] = { 4, 2 },
    [4] = { 4, 3 },
    [5] = { 4, 3, 2 },
}

-- Ability names (shared constants — also available in species.lua)
methods.ABILITY_NAMES = { "STR", "DEX", "CON", "INT", "WIS", "CHA" }
methods.ABILITY_NAMES_CN = { "力量", "敏捷", "体质", "智力", "感知", "魅力" }
methods.ABILITY_SHORT_CN = { "力", "敏", "体", "智", "感", "魅" }

--- Calculate ability modifier from an ability score.
--- Formula: floor((score - 10) / 2)
--- Example: score 14 -> +2, score 8 -> -1, score 10 -> 0
---@param score number The ability score (typically 1-30)
---@return number The modifier value
function methods.modifier(score)
    return math.floor((score - 10) / 2)
end

--- Calculate proficiency bonus from character level.
--- Formula: floor((level - 1) / 4) + 2
--- Level 1-4: +2, Level 5-8: +3, Level 9-12: +4, etc.
---@param level number The character level (1-20)
---@return number The proficiency bonus
function methods.proficiencyBonus(level)
    return math.floor((level - 1) / 4) + 2
end

return methods
