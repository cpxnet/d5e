---============================================================
--- 地图数据定义（第一层：SpawnPoints + 地形）
--- 所有坐标均为 0-based 编辑器格式
--- terrain 表仅存储与主题基础地形不同的格子
---
--- 使用方式：
---   local maps = require("battle.data.maps")
---   local map = maps["swamp_altar"]
---============================================================

local maps = {}

--------------------------------------------------------------
-- 沼泽祭坛 (10x14, 主题 swamp, 基础地形 shallow)
--------------------------------------------------------------
maps["swamp_altar"] = {
    name = "沼泽祭坛",
    cols = 10,
    rows = 14,
    editorVersion = 1,

    playerSpawns = {
        { x = 4, y = 2 },
        { x = 3, y = 1 },
        { x = 5, y = 0 },
        { x = 2, y = 1 },
        { x = 6, y = 0 },
        { x = 4, y = 0 },
    },

    enemySpawns = {
        { x = 4, y = 12 },
        { x = 3, y = 11 },
        { x = 5, y = 11 },
        { x = 2, y = 10 },
        { x = 6, y = 10 },
        { x = 4, y = 10 },
    },

    terrain = {
        -- y=0 (南端，全 dry)
        ["0,0"] = "dry", ["1,0"] = "dry", ["2,0"] = "dry", ["3,0"] = "dry", ["4,0"] = "dry",
        ["5,0"] = "dry", ["6,0"] = "dry", ["7,0"] = "dry", ["8,0"] = "dry", ["9,0"] = "dry",
        -- y=1
        ["0,1"] = "dry", ["1,1"] = "dry", ["2,1"] = "dry", ["3,1"] = "dry", ["4,1"] = "dry",
        ["5,1"] = "dry", ["6,1"] = "dry", ["7,1"] = "dry", ["8,1"] = "dry", ["9,1"] = "dry",
        -- y=2 (中间段 dry)
        ["2,2"] = "dry", ["3,2"] = "dry", ["4,2"] = "dry", ["5,2"] = "dry", ["6,2"] = "dry", ["7,2"] = "dry",
        -- y=3 (中部通道)
        ["4,3"] = "dry", ["5,3"] = "dry",
        -- y=4
        ["0,4"] = "deep", ["1,4"] = "deep", ["4,4"] = "dry", ["5,4"] = "dry", ["8,4"] = "deep", ["9,4"] = "deep",
        -- y=5
        ["0,5"] = "deep", ["1,5"] = "deep", ["4,5"] = "dry", ["5,5"] = "dry", ["8,5"] = "deep", ["9,5"] = "deep",
        -- y=6
        ["0,6"] = "deep", ["1,6"] = "deep", ["2,6"] = "pillar", ["4,6"] = "dry", ["5,6"] = "dry",
        ["6,6"] = "pillar", ["8,6"] = "deep", ["9,6"] = "deep",
        -- y=7 (祭坛区)
        ["0,7"] = "deep", ["1,7"] = "deep", ["3,7"] = "altar", ["4,7"] = "altar", ["5,7"] = "altar",
        ["8,7"] = "deep", ["9,7"] = "deep",
        -- y=8
        ["0,8"] = "deep", ["1,8"] = "deep", ["3,8"] = "altar", ["4,8"] = "altar", ["5,8"] = "altar",
        ["8,8"] = "deep", ["9,8"] = "deep",
        -- y=9
        ["0,9"] = "deep", ["1,9"] = "deep", ["3,9"] = "altar", ["4,9"] = "altar", ["5,9"] = "altar",
        ["8,9"] = "deep", ["9,9"] = "deep",
        -- y=10 (石柱)
        ["2,10"] = "pillar", ["4,10"] = "dry", ["5,10"] = "dry", ["6,10"] = "pillar",
        -- y=11
        ["2,11"] = "dry", ["3,11"] = "dry", ["4,11"] = "dry", ["5,11"] = "dry", ["6,11"] = "dry", ["7,11"] = "dry",
        -- y=12 (北端，全 dry)
        ["0,12"] = "dry", ["1,12"] = "dry", ["2,12"] = "dry", ["3,12"] = "dry", ["4,12"] = "dry",
        ["5,12"] = "dry", ["6,12"] = "dry", ["7,12"] = "dry", ["8,12"] = "dry", ["9,12"] = "dry",
        -- y=13
        ["0,13"] = "dry", ["1,13"] = "dry", ["2,13"] = "dry", ["3,13"] = "dry", ["4,13"] = "dry",
        ["5,13"] = "dry", ["6,13"] = "dry", ["7,13"] = "dry", ["8,13"] = "dry", ["9,13"] = "dry",
    },

    environment = {
        name = "沼泽祭坛",
        lighting = "dim",
        terrain = "swamp",
        specialTiles = {
            { x = 4, y = 6, type = "altar", effect = "dark_pulse" },
        },
    },
}

--------------------------------------------------------------
-- 密林小径 (10x14, 主题 forest, 基础地形 grass)
--------------------------------------------------------------
maps["forest_path"] = {
    name = "密林小径",
    cols = 10,
    rows = 14,
    editorVersion = 1,

    playerSpawns = {
        { x = 3, y = 1 },
        { x = 4, y = 1 },
        { x = 2, y = 1 },
        { x = 5, y = 1 },
        { x = 3, y = 0 },
        { x = 4, y = 0 },
    },

    enemySpawns = {
        { x = 3, y = 9 },
        { x = 2, y = 7 },
        { x = 5, y = 8 },
        { x = 4, y = 10 },
        { x = 6, y = 7 },
        { x = 1, y = 8 },
    },

    terrain = {
        -- y=0 (蜿蜒小径 cx=6)
        ["0,0"] = "shallow", ["4,0"] = "dry", ["5,0"] = "dry", ["6,0"] = "dry", ["9,0"] = "shallow",
        -- y=1
        ["0,1"] = "shallow", ["4,1"] = "dry", ["5,1"] = "dry", ["6,1"] = "dry", ["9,1"] = "shallow",
        -- y=2
        ["0,2"] = "shallow", ["4,2"] = "dry", ["5,2"] = "dry", ["6,2"] = "dry", ["9,2"] = "shallow",
        -- y=3
        ["0,3"] = "shallow", ["4,3"] = "dry", ["5,3"] = "dry", ["6,3"] = "dry", ["9,3"] = "shallow",
        -- y=4 (cx=5, boulder 覆盖 4,4)
        ["0,4"] = "shallow", ["3,4"] = "dry", ["4,4"] = "boulder", ["5,4"] = "dry", ["9,4"] = "shallow",
        -- y=5 (cx=4, bush 在 1,5)
        ["0,5"] = "shallow", ["1,5"] = "bush", ["2,5"] = "dry", ["3,5"] = "dry", ["4,5"] = "dry", ["9,5"] = "shallow",
        -- y=6 (cx=4, bush 在 5,6)
        ["0,6"] = "shallow", ["2,6"] = "dry", ["3,6"] = "dry", ["4,6"] = "dry", ["5,6"] = "bush", ["9,6"] = "shallow",
        -- y=7 (cx=4)
        ["0,7"] = "shallow", ["2,7"] = "dry", ["3,7"] = "dry", ["4,7"] = "dry", ["9,7"] = "shallow",
        -- y=8 (cx=4)
        ["0,8"] = "shallow", ["2,8"] = "dry", ["3,8"] = "dry", ["4,8"] = "dry", ["9,8"] = "shallow",
        -- y=9 (cx=5)
        ["0,9"] = "shallow", ["3,9"] = "dry", ["4,9"] = "dry", ["5,9"] = "dry", ["9,9"] = "shallow",
        -- y=10 (cx=5)
        ["0,10"] = "shallow", ["3,10"] = "dry", ["4,10"] = "dry", ["5,10"] = "dry", ["9,10"] = "shallow",
        -- y=11 (cx=6)
        ["0,11"] = "shallow", ["4,11"] = "dry", ["5,11"] = "dry", ["6,11"] = "dry", ["9,11"] = "shallow",
        -- y=12
        ["0,12"] = "shallow", ["4,12"] = "dry", ["5,12"] = "dry", ["6,12"] = "dry", ["9,12"] = "shallow",
        -- y=13
        ["0,13"] = "shallow", ["4,13"] = "dry", ["5,13"] = "dry", ["6,13"] = "dry", ["9,13"] = "shallow",
    },

    environment = {
        name = "密林小径",
        lighting = "normal",
        terrain = "forest",
        specialTiles = {
            { x = 1, y = 5, type = "bush", effect = "half_cover" },
            { x = 5, y = 6, type = "bush", effect = "half_cover" },
            { x = 4, y = 4, type = "boulder", effect = "three_quarter_cover" },
        },
    },
}

--------------------------------------------------------------
-- 训练场 (10x14, 主题 dry, 基础地形 dry)
--------------------------------------------------------------
maps["training_ground"] = {
    name = "训练场",
    cols = 10,
    rows = 14,
    editorVersion = 1,

    playerSpawns = {
        { x = 0, y = 4 },
        { x = 1, y = 4 },
        { x = 2, y = 4 },
        { x = 0, y = 3 },
        { x = 1, y = 3 },
        { x = 2, y = 3 },
    },

    enemySpawns = {
        { x = 2, y = 4 },
        { x = 3, y = 4 },
        { x = 4, y = 4 },
        { x = 2, y = 5 },
        { x = 3, y = 5 },
        { x = 4, y = 5 },
    },

    terrain = {
        ["0,0"] = "pillar",
        ["9,0"] = "pillar",
        ["0,13"] = "pillar",
        ["9,13"] = "pillar",
    },

    environment = {
        name = "训练场",
        lighting = "normal",
        terrain = "dry",
        specialTiles = {},
    },
}

return maps
