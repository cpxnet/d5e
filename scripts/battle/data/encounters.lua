---============================================================
--- 遭遇战数据定义（第二层：遭遇配置）
--- 三层解耦架构：
---   Layer 1: maps.lua       — 地图 + 地形 + 出生点
---   Layer 2: encounters.lua — 遭遇配置（本文件）
---   Layer 3: SpawnAdapter   — 运行时分配角色到出生点
---
--- 使用方式：
---   local encounters = require("battle.data.encounters")
---   local enc = encounters["hag_coven"]
---============================================================

local encounters = {}

--------------------------------------------------------------
-- 鬼婆集会遭遇战
--------------------------------------------------------------
encounters["hag_coven"] = {
    name = "鬼婆集会",
    description = "三位冒险者深入沼泽,面对三位鬼婆组成的集会。暗黑仪式的光芒在祭坛上闪烁。",
    mapId = "swamp_altar",

    playerParty = {
        "elven_wizard",
        "kael_warlock",
        "sera_cleric",
    },

    enemyParty = {
        "mogra_green_hag",
        "sallis_sea_hag",
        "hesta_night_hag",
    },

    specialRules = {
        covenActive = true,
        covenBreakOnDeath = true,
        covenSpellDC = 14,
        covenBondRange = 6,
        altarPulseRound = 3,
    },
}

--------------------------------------------------------------
-- 简易测试遭遇
--------------------------------------------------------------
encounters["test_melee"] = {
    name = "近战测试",
    description = "简单的一对一近战测试。",
    mapId = "training_ground",

    playerParty = {
        "kael_warlock",
    },

    enemyParty = {
        "sallis_sea_hag",
    },

    specialRules = {
        covenActive = false,
    },
}

--------------------------------------------------------------
-- 地精伏击遭遇战
--------------------------------------------------------------
encounters["goblin_ambush"] = {
    name = "地精伏击",
    description = "Aldric 和 Mira 穿越密林小径时，三只地精从灌木丛中跃出！地精头目发出刺耳的嚎叫指挥同伴围攻。",
    mapId = "forest_path",

    playerParty = {
        "aldric_fighter",
        "mira_wizard",
    },

    enemyParty = {
        "goblin_1",
        "goblin_2",
        "goblin_3",
    },

    specialRules = {
        covenActive = false,
    },
}

return encounters
