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

--- Populate equipment slots from a class's startingEquipment list
---@param startingEquipment table[] list of {type, id, name, acBase?, ...}
---@return table equipment slot map
function equipment_slots.fromStartingEquipment(startingEquipment)
    local eq = equipment_slots.createEmpty()
    for _, item in ipairs(startingEquipment) do
        if item.type == "armor" then
            eq.torso = item
        elseif item.type == "shield" then
            eq.left_hand = item
        elseif item.type == "weapon" then
            if not eq.right_hand then
                eq.right_hand = item
            elseif not eq.left_hand then
                eq.left_hand = item
            end
        elseif item.type == "arcane_focus" or item.type == "holy_symbol" then
            if not eq.left_hand then
                eq.left_hand = item
            end
        end
    end
    return eq
end

return equipment_slots
