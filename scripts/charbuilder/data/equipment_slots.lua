--- DnD 5.5e (PHB 2024) Equipment Slot Definitions
--- 9 equipment slots as defined in the design document
--- @module charbuilder.data.equipment_slots

local equipment_slots = {}

-- Ordered slot definitions
equipment_slots.SLOTS = {
    {
        id = "head",
        name = "头盔",
        nameEN = "Head",
        allowedTypes = { "head" },
        implemented = false, -- UI placeholder, no mundane items this tier
    },
    {
        id = "torso",
        name = "躯干",
        nameEN = "Torso",
        allowedTypes = { "light_armor", "medium_armor", "heavy_armor" },
        implemented = true,
    },
    {
        id = "left_hand",
        name = "左手",
        nameEN = "Left Hand",
        allowedTypes = { "weapon", "shield", "arcane_focus", "holy_symbol" },
        implemented = true,
    },
    {
        id = "right_hand",
        name = "右手",
        nameEN = "Right Hand",
        allowedTypes = { "weapon", "shield", "arcane_focus", "holy_symbol" },
        implemented = true,
    },
    {
        id = "gloves",
        name = "手套",
        nameEN = "Gloves",
        allowedTypes = { "gloves" },
        implemented = false,
    },
    {
        id = "boots",
        name = "靴子",
        nameEN = "Boots",
        allowedTypes = { "boots" },
        implemented = false,
    },
    {
        id = "ring1",
        name = "戒指1",
        nameEN = "Ring 1",
        allowedTypes = { "ring" },
        implemented = false,
    },
    {
        id = "ring2",
        name = "戒指2",
        nameEN = "Ring 2",
        allowedTypes = { "ring" },
        implemented = false,
    },
    {
        id = "necklace",
        name = "项链",
        nameEN = "Necklace",
        allowedTypes = { "necklace" },
        implemented = false,
    },
}

-- Quick lookup by slot id
local slotById = {}
for _, slot in ipairs(equipment_slots.SLOTS) do
    slotById[slot.id] = slot
end

--- Get slot definition by id
---@param id string
---@return table|nil
function equipment_slots.get(id)
    return slotById[id]
end

--- Get ordered slot IDs
---@return string[]
function equipment_slots.getOrderedIds()
    local ids = {}
    for _, slot in ipairs(equipment_slots.SLOTS) do
        ids[#ids + 1] = slot.id
    end
    return ids
end

--- Create an empty equipment table (all slots nil)
---@return table
function equipment_slots.createEmpty()
    local eq = {}
    for _, slot in ipairs(equipment_slots.SLOTS) do
        eq[slot.id] = nil
    end
    return eq
end

--- Check if a weapon id is two-handed (requires WeaponsData)
---@param weaponId string
---@return boolean
local function isWeaponTwoHanded(weaponId)
    local ok, WeaponsData = pcall(require, "battle.data.weapons")
    if ok and WeaponsData and WeaponsData[weaponId] then
        return WeaponsData[weaponId].twoHanded == true
    end
    return false
end

--- Check if the right-hand weapon is two-handed (blocks left_hand)
---@param eq table equipment slot map
---@return boolean
local function isRightHandTwoHanded(eq)
    local rh = eq.right_hand
    if rh and rh.type == "weapon" and rh.id then
        return isWeaponTwoHanded(rh.id)
    end
    return false
end

--- Populate equipment slots from a class's startingEquipment list
---@param startingEquipment table[] list of {type, id, name, acBase?, ...}
---@return table equipment slot map, table[] overflow items that couldn't be equipped
function equipment_slots.fromStartingEquipment(startingEquipment)
    local eq = equipment_slots.createEmpty()
    local overflow = {}
    for _, item in ipairs(startingEquipment) do
        if item.type == "armor" then
            eq.torso = item
        elseif item.type == "shield" then
            if not isRightHandTwoHanded(eq) and not eq.left_hand then
                eq.left_hand = item
            else
                overflow[#overflow + 1] = item
            end
        elseif item.type == "weapon" then
            local itemIsTwoHanded = item.id and isWeaponTwoHanded(item.id)
            if not eq.right_hand then
                eq.right_hand = item
            elseif not eq.left_hand and not isRightHandTwoHanded(eq) and not itemIsTwoHanded then
                -- 双手武器不能放到左手；右手双手武器占用左手
                eq.left_hand = item
            else
                overflow[#overflow + 1] = item
            end
        elseif item.type == "arcane_focus" or item.type == "holy_symbol" then
            if not eq.left_hand and not isRightHandTwoHanded(eq) then
                eq.left_hand = item
            else
                overflow[#overflow + 1] = item
            end
        end
    end
    return eq, overflow
end

return equipment_slots
