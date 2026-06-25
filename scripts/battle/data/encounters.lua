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
---
--- 数据格式 v2（波次系统）：
---   recommendedPlayers  — 推荐玩家人数 (1-4)
---   enemyWaves          — 敌方波次列表
---     [i].spawnPoint    — 出生点索引 (1-based, 对应 map.enemySpawns)
---     [i].spawnRound    — 出生回合 (0=开局在场)
---     [i].monsters      — 怪物组 { {id, count}, ... }
---
--- 向后兼容：旧格式 enemyParty 仍被 SpawnAdapter 支持
---============================================================

local encounters = {}

--------------------------------------------------------------
-- 鬼婆集会遭遇战
--------------------------------------------------------------
encounters["hag_coven"] = {
    name = "鬼婆集会",
    description = "三位冒险者深入沼泽,面对三位鬼婆组成的集会。暗黑仪式的光芒在祭坛上闪烁。",
    mapId = "swamp_altar",

    recommendedPlayers = 3,

    enemyWaves = {
        {
            spawnPoint = 1,
            spawnRound = 0,
            monsters = {
                { id = "mogra_green_hag", count = 1 },
                { id = "sallis_sea_hag",  count = 1 },
                { id = "hesta_night_hag", count = 1 },
            },
        },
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

    recommendedPlayers = 1,

    enemyWaves = {
        {
            spawnPoint = 1,
            spawnRound = 0,
            monsters = {
                { id = "sallis_sea_hag", count = 1 },
            },
        },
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

    recommendedPlayers = 2,

    enemyWaves = {
        -- 第一波：初始伏击
        {
            spawnPoint = 1,
            spawnRound = 0,
            monsters = {
                { id = "goblin_1", count = 1 },
                { id = "goblin_2", count = 1 },
                { id = "goblin_3", count = 1 },
            },
        },
        -- 第二波：增援（第一波全灭后从地图另一侧涌入）
        {
            spawnPoint = 4,
            spawnRound = 1,  -- >0 表示延迟波次，由战斗逻辑触发
            monsters = {
                { id = "goblin_warrior", count = 2 },
            },
        },
    },

    specialRules = {
        covenActive = false,
    },
}

return encounters
