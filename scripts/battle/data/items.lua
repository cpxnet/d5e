---============================================================
--- 通用物品数据定义
--- 工具、法器、冒险用品等非武器非护甲物品
--- 数据驱动：修改此文件即可调整物品属性
---============================================================

local items = {}

--------------------------------------------------------------
-- 工具 (Tools)
--------------------------------------------------------------

items["thieves_tools"] = {
    name = "盗贼工具",
    type = "tool",
    weight = 1,
    price = 25,
    description = "包含一套小锉刀、一组开锁器、一面小镜子、一把窄刃剪刀和一把小钳子。熟练此工具可以在开锁和拆除陷阱时加上熟练加值。",
}

items["herbalism_kit"] = {
    name = "草药学工具包",
    type = "tool",
    weight = 3,
    price = 5,
    description = "包含各种工具，如剪刀、研钵和杵、药袋等，用于辨识和使用草药。",
}

items["smith_tools"] = {
    name = "铁匠工具",
    type = "tool",
    weight = 8,
    price = 20,
    description = "包含锤子、钳子、木炭、破布和磨刀石。",
}

items["musical_instrument_lute"] = {
    name = "鲁特琴",
    type = "tool",
    weight = 2,
    price = 35,
    description = "一种弦乐器，常见于吟游诗人。",
}

--------------------------------------------------------------
-- 法器 / 施法聚焦器 (Spellcasting Focuses)
--------------------------------------------------------------

items["component_pouch"] = {
    name = "材料包",
    type = "arcane_focus",
    weight = 2,
    price = 25,
    description = "施法材料成分包，可以替代法术的非消耗性材料成分。",
}

items["arcane_focus_staff"] = {
    name = "奥术法器(杖)",
    type = "arcane_focus",
    weight = 4,
    price = 10,
    description = "以特殊木材或水晶制成的法杖，可以作为奥术施法的聚焦器具。",
}

items["arcane_focus_orb"] = {
    name = "奥术法器(球)",
    type = "arcane_focus",
    weight = 3,
    price = 20,
    description = "抛光的水晶或玻璃球体，可以作为奥术施法的聚焦器具。",
}

items["arcane_focus_wand"] = {
    name = "奥术法器(魔杖)",
    type = "arcane_focus",
    weight = 1,
    price = 10,
    description = "以特殊木材制成的短杖，可以作为奥术施法的聚焦器具。",
}

items["holy_symbol"] = {
    name = "圣徽",
    type = "holy_symbol",
    weight = 0,
    price = 5,
    description = "神圣力量的象征，牧师和圣武士的施法聚焦器具。可以是护身符、徽章或圣物。",
}

items["druidic_focus"] = {
    name = "德鲁伊法器",
    type = "arcane_focus",
    weight = 0,
    price = 5,
    description = "由紫杉木或其他特殊植物制成的法器，德鲁伊的施法聚焦器具。",
}

--------------------------------------------------------------
-- 法术书 (Spellbook)
--------------------------------------------------------------

items["spellbook"] = {
    name = "法术书",
    type = "spellbook",
    weight = 3,
    price = 50,
    description = "法师记录和研究法术的必备物品。内含 100 页羊皮纸，足以抄录法术。",
}

--------------------------------------------------------------
-- 冒险用品 (Adventuring Gear)
--------------------------------------------------------------

items["rope_50ft"] = {
    name = "绳索(50尺)",
    type = "gear",
    weight = 10,
    price = 1,
    description = "50尺麻绳，可用于攀爬、捆绑等用途。",
}

items["torch"] = {
    name = "火把",
    type = "gear",
    stackable = true,
    weight = 1,
    price = 0.01, -- 1 铜
    description = "火把可照亮周围20尺明亮光照和额外20尺微光，燃烧1小时。",
}

items["rations"] = {
    name = "口粮(1天)",
    type = "gear",
    stackable = true,
    weight = 2,
    price = 0.5,
    description = "干粮和干肉，足够一人一天食用。",
}

items["waterskin"] = {
    name = "水袋",
    type = "gear",
    weight = 5,
    price = 0.2,
    description = "装满时可装4品脱水。",
}

items["backpack"] = {
    name = "背包",
    type = "gear",
    weight = 5,
    price = 2,
    description = "可容纳1立方尺/30磅装备的背包。",
}

items["bedroll"] = {
    name = "铺盖",
    type = "gear",
    weight = 7,
    price = 1,
    description = "在野外休息时使用的寝具。",
}

items["tinderbox"] = {
    name = "火绒盒",
    type = "gear",
    weight = 1,
    price = 0.5,
    description = "包含燧石、火镰和火绒，可用于点火。",
}

items["healer_kit"] = {
    name = "治疗工具包",
    type = "gear",
    weight = 3,
    price = 5,
    description = "包含绷带、药膏和夹板。有10次使用次数，可用于稳定濒死生物。",
    stackable = true,
}

items["arrows_20"] = {
    name = "箭矢(20支)",
    type = "gear",
    stackable = true,
    weight = 1,
    price = 1,
    description = "弓用箭矢，20支一组。",
}

items["bolts_20"] = {
    name = "弩矢(20支)",
    type = "gear",
    stackable = true,
    weight = 1.5,
    price = 1,
    description = "弩用弩矢，20支一组。",
}

--------------------------------------------------------------
-- 工具函数
--------------------------------------------------------------

--- 按类型筛选物品
---@param itemType string "tool"|"arcane_focus"|"holy_symbol"|"spellbook"|"gear"
---@return table[] { id, data }
function items.getByType(itemType)
    local result = {}
    for id, data in pairs(items) do
        if type(data) == "table" and data.type == itemType then
            result[#result + 1] = { id = id, data = data }
        end
    end
    table.sort(result, function(a, b) return a.data.name < b.data.name end)
    return result
end

--- 获取所有物品（有序列表，用于物品选择弹窗）
---@return table[] { id, data }
function items.getAll()
    local result = {}
    for id, data in pairs(items) do
        if type(data) == "table" and data.type then
            result[#result + 1] = { id = id, data = data }
        end
    end
    table.sort(result, function(a, b) return a.data.name < b.data.name end)
    return result
end

return items
