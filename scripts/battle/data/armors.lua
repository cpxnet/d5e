---============================================================
--- 护甲数据定义
--- PHB5R 完整护甲表 + 盾牌
--- 数据驱动：修改此文件即可调整护甲属性
---============================================================

local armors = {}

--------------------------------------------------------------
-- 轻甲 (Light Armor)
--------------------------------------------------------------

armors["padded"] = {
    name = "布甲",
    type = "armor",
    category = "light",
    acBase = 11,
    acMaxDex = 99,          -- 无限制
    stealthDisadvantage = true,
    weight = 8,
    price = 5,
}

armors["leather"] = {
    name = "皮甲",
    type = "armor",
    category = "light",
    acBase = 11,
    acMaxDex = 99,
    weight = 10,
    price = 10,
}

armors["studded_leather"] = {
    name = "镶钉皮甲",
    type = "armor",
    category = "light",
    acBase = 12,
    acMaxDex = 99,
    weight = 13,
    price = 45,
}

--------------------------------------------------------------
-- 中甲 (Medium Armor)
--------------------------------------------------------------

armors["hide"] = {
    name = "兽皮甲",
    type = "armor",
    category = "medium",
    acBase = 12,
    acMaxDex = 2,
    weight = 12,
    price = 10,
}

armors["chain_shirt"] = {
    name = "链甲衫",
    type = "armor",
    category = "medium",
    acBase = 13,
    acMaxDex = 2,
    weight = 20,
    price = 50,
}

armors["scale_mail"] = {
    name = "鳞甲",
    type = "armor",
    category = "medium",
    acBase = 14,
    acMaxDex = 2,
    stealthDisadvantage = true,
    weight = 45,
    price = 50,
}

armors["breastplate"] = {
    name = "胸甲",
    type = "armor",
    category = "medium",
    acBase = 14,
    acMaxDex = 2,
    weight = 20,
    price = 400,
}

armors["half_plate"] = {
    name = "半身甲",
    type = "armor",
    category = "medium",
    acBase = 15,
    acMaxDex = 2,
    stealthDisadvantage = true,
    weight = 40,
    price = 750,
}

--------------------------------------------------------------
-- 重甲 (Heavy Armor)
--------------------------------------------------------------

armors["ring_mail"] = {
    name = "环甲",
    type = "armor",
    category = "heavy",
    acBase = 14,
    acMaxDex = 0,
    stealthDisadvantage = true,
    weight = 40,
    price = 30,
}

armors["chain_mail"] = {
    name = "锁子甲",
    type = "armor",
    category = "heavy",
    acBase = 16,
    acMaxDex = 0,
    strRequirement = 13,
    stealthDisadvantage = true,
    weight = 55,
    price = 75,
}

armors["splint"] = {
    name = "板条甲",
    type = "armor",
    category = "heavy",
    acBase = 17,
    acMaxDex = 0,
    strRequirement = 15,
    stealthDisadvantage = true,
    weight = 60,
    price = 200,
}

armors["plate"] = {
    name = "板甲",
    type = "armor",
    category = "heavy",
    acBase = 18,
    acMaxDex = 0,
    strRequirement = 15,
    stealthDisadvantage = true,
    weight = 65,
    price = 1500,
}

--------------------------------------------------------------
-- 盾牌 (Shield)
--------------------------------------------------------------

armors["shield"] = {
    name = "盾牌",
    type = "shield",
    acBonus = 2,
    weight = 6,
    price = 10,
}

--------------------------------------------------------------
-- 工具函数
--------------------------------------------------------------

--- 获取所有护甲（不含盾牌），按 category 分组
---@return table { light = {}, medium = {}, heavy = {} }
function armors.getByCategory()
    local result = { light = {}, medium = {}, heavy = {} }
    for id, data in pairs(armors) do
        if type(data) == "table" and data.type == "armor" and data.category then
            local list = result[data.category]
            if list then
                list[#list + 1] = { id = id, data = data }
            end
        end
    end
    -- 按 acBase 排序
    for _, list in pairs(result) do
        table.sort(list, function(a, b) return a.data.acBase < b.data.acBase end)
    end
    return result
end

--- 获取所有护甲和盾牌的有序列表（用于物品选择弹窗）
---@return table[] { id, data }
function armors.getAll()
    local result = {}
    local order = {
        "padded", "leather", "studded_leather",
        "hide", "chain_shirt", "scale_mail", "breastplate", "half_plate",
        "ring_mail", "chain_mail", "splint", "plate",
        "shield",
    }
    for _, id in ipairs(order) do
        if armors[id] then
            result[#result + 1] = { id = id, data = armors[id] }
        end
    end
    return result
end

return armors
