---============================================================
--- 武器数据定义
--- 数据驱动：修改此文件即可调整武器属性
---============================================================

local weapons = {}

--------------------------------------------------------------
-- 简单近战武器
--------------------------------------------------------------

weapons["dagger"] = {
    name = "匕首",
    range = "melee",
    finesse = true,
    light = true,
    thrown = true,
    damage = { count = 1, sides = 4, bonus = 0, type = "piercing" },
    abilityMod = "DEX",  -- 灵巧武器默认用 DEX
}

weapons["quarterstaff"] = {
    name = "长棍",
    range = "melee",
    versatile = true,
    damage = { count = 1, sides = 6, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
}

weapons["mace"] = {
    name = "钉头锤",
    range = "melee",
    damage = { count = 1, sides = 6, bonus = 0, type = "bludgeoning" },
    abilityMod = "STR",
}

--------------------------------------------------------------
-- 军用近战武器
--------------------------------------------------------------

weapons["longsword"] = {
    name = "长剑",
    range = "melee",
    versatile = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "slashing" },
    abilityMod = "STR",
}

weapons["rapier"] = {
    name = "细剑",
    range = "melee",
    finesse = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
}

weapons["greatsword"] = {
    name = "巨剑",
    range = "melee",
    twoHanded = true,
    damage = { count = 2, sides = 6, bonus = 0, type = "slashing" },
    abilityMod = "STR",
}

--------------------------------------------------------------
-- 简单远程武器
--------------------------------------------------------------

weapons["light_crossbow"] = {
    name = "轻弩",
    range = "ranged",
    loading = true,
    damage = { count = 1, sides = 8, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
}

--------------------------------------------------------------
-- 军用近战武器（续）
--------------------------------------------------------------

weapons["scimitar"] = {
    name = "弯刀",
    range = "melee",
    finesse = true,
    light = true,
    damage = { count = 1, sides = 6, bonus = 0, type = "slashing" },
    abilityMod = "DEX",
}

--------------------------------------------------------------
-- 简单远程武器（续）
--------------------------------------------------------------

weapons["shortbow"] = {
    name = "短弓",
    range = "ranged",
    damage = { count = 1, sides = 6, bonus = 0, type = "piercing" },
    abilityMod = "DEX",
    normalRange = 16,  -- 80ft = 16 格
    maxRange = 64,     -- 320ft = 64 格
}

--------------------------------------------------------------
-- 怪物天然武器
--------------------------------------------------------------

weapons["hag_claws"] = {
    name = "鬼婆利爪",
    range = "melee",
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

return weapons
