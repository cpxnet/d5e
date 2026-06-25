---============================================================
--- 武器数据定义
--- 数据驱动：修改此文件即可调整武器属性
--- PHB5R 武器表 — 射程单位: 格 (1格=5尺)
--- reach: 近战触及范围 (格), 默认1(5尺), 触及武器=2(10尺)
--- normalRange/maxRange: 远程武器常规/最大射程 (格)
---============================================================

local weapons = {}

--------------------------------------------------------------
-- 简单近战武器
--------------------------------------------------------------

weapons["club"] = {
    name = "短棒",
    category = "simple_melee",
    price = 0.1, weight = 2,
    range = "melee",
    reach = 1,
    light = true,
    damage = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "slow",    -- 缓速
}

weapons["dagger"] = {
    name = "匕首",
    category = "simple_melee",
    price = 2, weight = 1,
    range = "melee",
    reach = 1,
    finesse = true,
    light = true,
    thrown = true,
    normalRange = 4,   -- 20ft
    maxRange = 12,     -- 60ft
    damage = { count = 1, sides = 4, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "nick",    -- 迅切
}

weapons["greatclub"] = {
    name = "巨棒",
    category = "simple_melee",
    price = 0.2, weight = 10,
    range = "melee",
    reach = 1,
    twoHanded = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "push",    -- 推离
}

weapons["handaxe"] = {
    name = "手斧",
    category = "simple_melee",
    price = 5, weight = 2,
    range = "melee",
    reach = 1,
    light = true,
    thrown = true,
    normalRange = 4,   -- 20ft
    maxRange = 12,     -- 60ft
    damage = { count = 1, sides = 6, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "vex",     -- 侵扰
}

weapons["javelin"] = {
    name = "标枪",
    category = "simple_melee",
    price = 0.5, weight = 2,
    range = "melee",
    reach = 1,
    thrown = true,
    normalRange = 6,   -- 30ft
    maxRange = 24,     -- 120ft
    damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "slow",    -- 缓速
}

weapons["light_hammer"] = {
    name = "轻锤",
    category = "simple_melee",
    price = 2, weight = 2,
    range = "melee",
    reach = 1,
    light = true,
    thrown = true,
    normalRange = 4,   -- 20ft
    maxRange = 12,     -- 60ft
    damage = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "nick",    -- 迅切
}

weapons["mace"] = {
    name = "硬头锤",
    category = "simple_melee",
    price = 5, weight = 4,
    range = "melee",
    reach = 1,
    damage = { count = 1, sides = 6, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "sap",     -- 削弱
}

weapons["quarterstaff"] = {
    name = "长棍",
    category = "simple_melee",
    price = 0.2, weight = 4,
    range = "melee",
    reach = 1,
    versatile = true,
    damage = { count = 1, sides = 6, bonus = 0, type = "bludgeoning" },
    versatileDamage = { count = 1, sides = 8, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "topple",  -- 失衡
}

weapons["sickle"] = {
    name = "镰刀",
    category = "simple_melee",
    price = 1, weight = 2,
    range = "melee",
    reach = 1,
    light = true,
    damage = { count = 1, sides = 4, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "nick",    -- 迅切
}

weapons["spear"] = {
    name = "短矛",
    category = "simple_melee",
    price = 1, weight = 3,
    range = "melee",
    reach = 1,
    thrown = true,
    versatile = true,
    normalRange = 4,   -- 20ft
    maxRange = 12,     -- 60ft
    damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
    versatileDamage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "sap",     -- 削弱
}

--------------------------------------------------------------
-- 简单远程武器
--------------------------------------------------------------

weapons["dart"] = {
    name = "飞镖",
    category = "simple_ranged",
    price = 0.05, weight = 0.25,
    range = "ranged",
    finesse = true,
    thrown = true,
    normalRange = 4,   -- 20ft
    maxRange = 12,     -- 60ft
    damage = { count = 1, sides = 4, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

weapons["light_crossbow"] = {
    name = "轻弩",
    category = "simple_ranged",
    price = 25, weight = 5,
    range = "ranged",
    loading = true,
    twoHanded = true,
    normalRange = 16,  -- 80ft
    maxRange = 64,     -- 320ft
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "slow",    -- 缓速
}

weapons["sling"] = {
    name = "投石索",
    category = "simple_ranged",
    price = 0.1, weight = 0,
    range = "ranged",
    normalRange = 6,   -- 30ft
    maxRange = 24,     -- 120ft
    damage = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    abilityMod = "DEX",
    mastery = "slow",    -- 缓速
}

weapons["shortbow"] = {
    name = "短弓",
    category = "simple_ranged",
    price = 25, weight = 2,
    range = "ranged",
    twoHanded = true,
    normalRange = 16,  -- 80ft
    maxRange = 64,     -- 320ft
    damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

--------------------------------------------------------------
-- 军用近战武器
--------------------------------------------------------------

weapons["battleaxe"] = {
    name = "战斧",
    category = "martial_melee",
    price = 10, weight = 4,
    range = "melee",
    reach = 1,
    versatile = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "slashing" },
    versatileDamage = { count = 1, sides = 10, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "topple",  -- 失衡
}

weapons["flail"] = {
    name = "连枷",
    category = "martial_melee",
    price = 10, weight = 2,
    range = "melee",
    reach = 1,
    damage = { count = 1, sides = 8, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "sap",     -- 削弱
}

weapons["glaive"] = {
    name = "长柄刀",
    category = "martial_melee",
    price = 20, weight = 6,
    range = "melee",
    reach = 2,           -- 触及 (10ft)
    heavy = true,
    twoHanded = true,
    damage = { count = 1, sides = 10, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "graze",   -- 划伤
}

weapons["greataxe"] = {
    name = "巨斧",
    category = "martial_melee",
    price = 30, weight = 7,
    range = "melee",
    reach = 1,
    heavy = true,
    twoHanded = true,
    damage = { count = 1, sides = 12, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "cleave",  -- 顺劈
}

weapons["greatsword"] = {
    name = "巨剑",
    category = "martial_melee",
    price = 50, weight = 6,
    range = "melee",
    reach = 1,
    heavy = true,
    twoHanded = true,
    damage = { count = 2, sides = 6, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "graze",   -- 划伤
}

weapons["halberd"] = {
    name = "长戟",
    category = "martial_melee",
    price = 20, weight = 6,
    range = "melee",
    reach = 2,           -- 触及 (10ft)
    heavy = true,
    twoHanded = true,
    damage = { count = 1, sides = 10, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "cleave",  -- 顺劈
}

weapons["lance"] = {
    name = "骑枪",
    category = "martial_melee",
    price = 10, weight = 6,
    range = "melee",
    reach = 2,           -- 触及 (10ft)
    heavy = true,
    twoHanded = true,    -- 除非骑乘
    damage = { count = 1, sides = 10, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "topple",  -- 失衡
}

weapons["longsword"] = {
    name = "长剑",
    category = "martial_melee",
    price = 15, weight = 3,
    range = "melee",
    reach = 1,
    versatile = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "slashing" },
    versatileDamage = { count = 1, sides = 10, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    mastery = "sap",     -- 削弱
}

weapons["maul"] = {
    name = "巨锤",
    category = "martial_melee",
    price = 10, weight = 10,
    range = "melee",
    reach = 1,
    heavy = true,
    twoHanded = true,
    damage = { count = 2, sides = 6, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "topple",  -- 失衡
}

weapons["morningstar"] = {
    name = "钉头锤",
    category = "martial_melee",
    price = 15, weight = 4,
    range = "melee",
    reach = 1,
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "sap",     -- 削弱
}

weapons["pike"] = {
    name = "长矛",
    category = "martial_melee",
    price = 5, weight = 18,
    range = "melee",
    reach = 2,           -- 触及 (10ft)
    heavy = true,
    twoHanded = true,
    damage = { count = 1, sides = 10, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "push",    -- 推离
}

weapons["rapier"] = {
    name = "细剑",
    category = "martial_melee",
    price = 25, weight = 2,
    range = "melee",
    reach = 1,
    finesse = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

weapons["scimitar"] = {
    name = "弯刀",
    category = "martial_melee",
    price = 25, weight = 3,
    range = "melee",
    reach = 1,
    finesse = true,
    light = true,
    damage = { count = 1, sides = 6, bonus = 0, type = "slashing" },
    abilityMod = "DEX",
    mastery = "nick",    -- 迅切
}

weapons["shortsword"] = {
    name = "短剑",
    category = "martial_melee",
    price = 10, weight = 2,
    range = "melee",
    reach = 1,
    finesse = true,
    light = true,
    damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

weapons["trident"] = {
    name = "三叉戟",
    category = "martial_melee",
    price = 5, weight = 4,
    range = "melee",
    reach = 1,
    thrown = true,
    versatile = true,
    normalRange = 4,   -- 20ft
    maxRange = 12,     -- 60ft
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    versatileDamage = { count = 1, sides = 10, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "topple",  -- 失衡
}

weapons["warhammer"] = {
    name = "战锤",
    category = "martial_melee",
    price = 15, weight = 2,
    range = "melee",
    reach = 1,
    versatile = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "bludgeoning" },
    versatileDamage = { count = 1, sides = 10, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
    mastery = "push",    -- 推离
}

weapons["war_pick"] = {
    name = "战镐",
    category = "martial_melee",
    price = 5, weight = 2,
    range = "melee",
    reach = 1,
    versatile = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    versatileDamage = { count = 1, sides = 10, bonus = 0, type = "piercing" },
    abilityMod = "STR",
    mastery = "sap",     -- 削弱
}

weapons["whip"] = {
    name = "鞭",
    category = "martial_melee",
    price = 2, weight = 3,
    range = "melee",
    reach = 2,           -- 触及 (10ft)
    finesse = true,
    damage = { count = 1, sides = 4, bonus = 0, type = "slashing" },
    abilityMod = "DEX",
    mastery = "slow",    -- 缓速
}

--------------------------------------------------------------
-- 军用远程武器
--------------------------------------------------------------

weapons["blowgun"] = {
    name = "吹箭筒",
    category = "martial_ranged",
    price = 10, weight = 1,
    range = "ranged",
    loading = true,
    normalRange = 5,   -- 25ft
    maxRange = 20,     -- 100ft
    damage = { count = 0, sides = 0, bonus = 1, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

weapons["hand_crossbow"] = {
    name = "手弩",
    category = "martial_ranged",
    price = 75, weight = 3,
    range = "ranged",
    light = true,
    loading = true,
    normalRange = 6,   -- 30ft
    maxRange = 24,     -- 120ft
    damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

weapons["heavy_crossbow"] = {
    name = "重弩",
    category = "martial_ranged",
    price = 50, weight = 18,
    range = "ranged",
    heavy = true,
    loading = true,
    twoHanded = true,
    normalRange = 20,  -- 100ft
    maxRange = 80,     -- 400ft
    damage = { count = 1, sides = 10, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "push",    -- 推离
}

weapons["musket"] = {
    name = "长管火枪",
    category = "martial_ranged",
    price = 500, weight = 10,
    range = "ranged",
    loading = true,
    twoHanded = true,
    normalRange = 8,   -- 40ft
    maxRange = 24,     -- 120ft
    damage = { count = 1, sides = 12, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "slow",    -- 缓速
}

weapons["pistol"] = {
    name = "手枪",
    category = "martial_ranged",
    price = 250, weight = 3,
    range = "ranged",
    loading = true,
    normalRange = 6,   -- 30ft
    maxRange = 18,     -- 90ft
    damage = { count = 1, sides = 10, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "vex",     -- 侵扰
}

weapons["longbow"] = {
    name = "长弓",
    category = "martial_ranged",
    price = 50, weight = 2,
    range = "ranged",
    heavy = true,
    twoHanded = true,
    normalRange = 30,  -- 150ft
    maxRange = 120,    -- 600ft
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    mastery = "slow",    -- 缓速
}

--------------------------------------------------------------
-- 怪物天然武器
--------------------------------------------------------------

weapons["hag_claws"] = {
    name = "鬼婆利爪",
    range = "melee",
    reach = 1,
    damage = { count = 2, sides = 8, bonus = 0, type = "slashing" },
    abilityMod = "STR",
    attackBonus = 6,  -- 覆盖默认攻击加值
}

weapons["death_glare"] = {
    name = "死亡凝视",
    range = "special",
    damage = { count = 0, sides = 0, bonus = 0, type = "psychic" },
    abilityMod = "CHA",
    special = "death_glare",
}

--------------------------------------------------------------
-- 工具函数
--------------------------------------------------------------

--- 获取所有玩家武器（排除怪物天然武器），按 category 分组
---@return table { simple_melee={}, simple_ranged={}, martial_melee={}, martial_ranged={} }
function weapons.getByCategory()
    local result = {
        simple_melee = {},
        simple_ranged = {},
        martial_melee = {},
        martial_ranged = {},
    }
    for id, data in pairs(weapons) do
        if type(data) == "table" and data.category then
            local list = result[data.category]
            if list then
                list[#list + 1] = { id = id, data = data }
            end
        end
    end
    for _, list in pairs(result) do
        table.sort(list, function(a, b) return a.data.name < b.data.name end)
    end
    return result
end

--- 获取所有玩家武器的有序列表（用于物品选择弹窗）
---@return table[] { id, data }
function weapons.getAll()
    local result = {}
    for id, data in pairs(weapons) do
        if type(data) == "table" and data.category then
            result[#result + 1] = { id = id, data = data }
        end
    end
    table.sort(result, function(a, b) return a.data.name < b.data.name end)
    return result
end

return weapons
