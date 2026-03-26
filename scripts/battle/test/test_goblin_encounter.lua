---============================================================
--- 地精遭遇战验证测试
---
--- 场景 A：地精遭遇数据完整性
---   - 5 个角色数据正确（2 玩家 + 3 地精）
---   - 武器/法术/AI 策略交叉引用有效
---   - DnD 5e 数值核验
---
--- 场景 B：地精遭遇战初始化
---   - 从 goblin_ambush 配置创建完整战斗
---   - 位置/团队/AI 正确
---
--- 场景 C：地精遭遇战完整运行
---   - 5 个角色参与的完整战斗
---   - 自动结束回合（玩家），AI 控制（地精）
---   - 验证多轮运行无崩溃，HP 状态合理
---============================================================

local BattleBase = require("battle.BattleBase")
local Entity = require("battle.Entity")
local BattleWorld = require("battle.BattleWorld")
local Presentation = require("battle.presentation.Presentation")
local EndTurnCommand = require("battle.command.EndTurnCommand")
local AIControllerComp = require("battle.components.AIControllerComp")

-- 数据文件
local characters = require("battle.data.characters")
local encounters = require("battle.data.encounters")
local maps = require("battle.data.maps")
local SpawnAdapter = require("battle.SpawnAdapter")
local spells = require("battle.data.spells")
local weapons = require("battle.data.weapons")
local aiStrategies = require("battle.data.ai_strategies")

local TestGoblinEncounter = {}

local passed = 0
local total = 0

local function check(name, condition)
    total = total + 1
    if condition then
        passed = passed + 1
        print(string.format("  [PASS] %s", name))
    else
        print(string.format("  [FAIL] %s", name))
    end
end

---@param t table
---@return table
local function shallowCopy(t)
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = v
    end
    return copy
end

--------------------------------------------------------------
--- 场景 A: 地精遭遇数据完整性
--------------------------------------------------------------
local function testGoblinData()
    print("--- 场景 A: 地精遭遇数据完整性 ---")
    print()

    -- 角色存在性
    check("aldric_fighter 存在", characters["aldric_fighter"] ~= nil)
    check("mira_wizard 存在", characters["mira_wizard"] ~= nil)
    check("goblin_1 存在", characters["goblin_1"] ~= nil)
    check("goblin_2 存在", characters["goblin_2"] ~= nil)
    check("goblin_3 存在", characters["goblin_3"] ~= nil)

    -- Aldric DnD 5e 数值核验
    local aldric = characters["aldric_fighter"]
    check("Aldric name", aldric.name == "Aldric")
    check("Aldric team=player", aldric.team == "player")
    check("Aldric class=Fighter", aldric.class == "Fighter")
    check("Aldric level=1", aldric.level == 1)
    check("Aldric HP=12 (d10+CON2)", aldric.hpMax == 12)
    check("Aldric AC=18 (chain+shield)", aldric.ac == 18)
    check("Aldric speed=6", aldric.speed == 6)
    check("Aldric STR=16", aldric.attributes[1] == 16)
    check("Aldric DEX=13", aldric.attributes[2] == 13)
    check("Aldric CON=14", aldric.attributes[3] == 14)
    check("Aldric attackBonus=5", aldric.attackBonus == 5)
    check("Aldric dmg 1d8+3 slashing",
        aldric.damageDice.count == 1 and aldric.damageDice.sides == 8
        and aldric.damageDice.bonus == 3 and aldric.damageDice.type == "slashing")
    check("Aldric weaponId=longsword", aldric.weaponId == "longsword")
    check("Aldric 有 second_wind", aldric.features[2] ~= nil and aldric.features[2].id == "second_wind")

    -- Mira DnD 5e 数值核验
    local mira = characters["mira_wizard"]
    check("Mira HP=8 (d6+CON)", mira.hpMax == 8)
    check("Mira AC=12 (10+DEX2)", mira.ac == 12)
    check("Mira INT=16", mira.attributes[4] == 16)
    check("Mira spellSaveDC=13", mira.spellSaveDC == 13)
    check("Mira spellAttackMod=5", mira.spellAttackMod == 5)
    check("Mira 2个1环位", mira.spellSlots[1] == 2)
    check("Mira 有 fire_bolt_lv1 戏法", mira.cantrips ~= nil and mira.cantrips[1] == "fire_bolt_lv1")
    check("Mira 有 ray_of_frost 戏法", mira.cantrips ~= nil and mira.cantrips[2] == "ray_of_frost")

    -- 地精 DnD 5e 数值核验（MM p.166）
    local g1 = characters["goblin_1"]
    check("地精斥候 HP=7", g1.hpMax == 7)
    check("地精斥候 AC=15", g1.ac == 15)
    check("地精斥候 DEX=14", g1.attributes[2] == 14)
    check("地精斥候 attackBonus=4", g1.attackBonus == 4)
    check("地精斥候 weaponId=scimitar", g1.weaponId == "scimitar")

    local g2 = characters["goblin_2"]
    check("地精弓手 weaponId=shortbow", g2.weaponId == "shortbow")
    check("地精弓手 aiStrategy=goblin_archer", g2.aiStrategy == "goblin_archer")

    local g3 = characters["goblin_3"]
    check("地精头目 HP=10", g3.hpMax == 10)
    check("地精头目 有 redirect_attack", g3.features[2] ~= nil and g3.features[2].id == "redirect_attack")

    -- 武器交叉引用
    check("scimitar 武器存在", weapons["scimitar"] ~= nil)
    check("shortbow 武器存在", weapons["shortbow"] ~= nil)
    check("scimitar finesse", weapons["scimitar"].finesse == true)
    check("shortbow ranged", weapons["shortbow"].range == "ranged")

    -- 法术交叉引用
    check("fire_bolt_lv1 存在", spells["fire_bolt_lv1"] ~= nil)
    check("fire_bolt_lv1 1d10", spells["fire_bolt_lv1"].effects[1].damage.count == 1
        and spells["fire_bolt_lv1"].effects[1].damage.sides == 10)
    check("ray_of_frost 存在", spells["ray_of_frost"] ~= nil)
    check("burning_hands 存在", spells["burning_hands"] ~= nil)
    check("burning_hands 3d6 fire", spells["burning_hands"].effects[1].onFail.damage.count == 3
        and spells["burning_hands"].effects[1].onFail.damage.sides == 6)
    check("sleep 存在", spells["sleep"] ~= nil)

    -- AI 策略交叉引用
    check("goblin AI 策略存在", aiStrategies["goblin"] ~= nil)
    check("goblin_archer AI 策略存在", aiStrategies["goblin_archer"] ~= nil)
    check("goblin 策略有 priorities", #aiStrategies["goblin"].priorities > 0)
    check("goblin_archer 策略 preferredRange", aiStrategies["goblin_archer"].movement.preferredRange ~= nil)

    -- 遭遇配置
    local enc = encounters["goblin_ambush"]
    check("goblin_ambush 存在", enc ~= nil)
    check("goblin_ambush 2 玩家", #enc.playerParty == 2)
    check("goblin_ambush 3 敌人", #enc.enemyParty == 3)
    local map = maps[enc.mapId]
    check("goblin_ambush 有地图配置", map ~= nil)
    check("环境名称=密林小径", map and map.environment and map.environment.name == "密林小径")

    print()
end

--------------------------------------------------------------
--- 场景 B: 地精遭遇战初始化
--------------------------------------------------------------
local function testGoblinEncounterInit()
    print("--- 场景 B: 地精遭遇战初始化 ---")
    print()

    BattleBase.reset()

    local encounter = encounters["goblin_ambush"]
    local map = maps[encounter.mapId]
    local result = SpawnAdapter.assign(encounter, map)
    local world = BattleWorld.new({ seed = 100, logLevel = 0 })

    -- 创建玩家角色（通过 SpawnAdapter 分配位置）
    local playerEntities = {}
    for _, placement in ipairs(result.playerPlacements) do
        local charData = characters[placement.charId]
        local template = shallowCopy(charData)
        template.startX = placement.x
        template.startY = placement.y
        local entity = Entity.fromTemplate(template)
        world:addEntity(entity)
        table.insert(playerEntities, entity)
    end

    -- 创建敌方角色（带 AI，通过 SpawnAdapter 分配位置）
    local enemyEntities = {}
    for _, placement in ipairs(result.enemyPlacements) do
        local charData = characters[placement.charId]
        local template = shallowCopy(charData)
        template.startX = placement.x
        template.startY = placement.y
        local entity = Entity.fromTemplate(template)

        if charData.aiStrategy then
            local aiComp = AIControllerComp.new(charData.aiStrategy)
            entity:addComponent(aiComp)
            world.commandInput:addSource(aiComp)
        end

        world:addEntity(entity)
        table.insert(enemyEntities, entity)
    end

    check("玩家角色 2 个", #playerEntities == 2)
    check("敌方角色 3 个", #enemyEntities == 3)
    check("世界实体总数 5", #world.entities == 5)

    -- 验证团队
    check("Aldric team=player", playerEntities[1].team == "player")
    check("Mira team=player", playerEntities[2].team == "player")
    check("地精斥候 team=enemy", enemyEntities[1].team == "enemy")

    -- 验证位置（现在由 SpawnAdapter 从 map.playerSpawns/enemySpawns 分配）
    local pp = result.playerPlacements
    check("Aldric 位置来自 SpawnAdapter",
        playerEntities[1]:position().gridX == pp[1].x and playerEntities[1]:position().gridY == pp[1].y)
    check("Mira 位置来自 SpawnAdapter",
        playerEntities[2]:position().gridX == pp[2].x and playerEntities[2]:position().gridY == pp[2].y)
    local ep = result.enemyPlacements
    check("地精斥候 位置来自 SpawnAdapter",
        enemyEntities[1]:position().gridX == ep[1].x and enemyEntities[1]:position().gridY == ep[1].y)

    -- 验证 HP
    check("Aldric HP=12/12",
        playerEntities[1]:health().hpLeft == 12 and playerEntities[1]:health().hpMax == 12)
    check("Mira HP=8/8",
        playerEntities[2]:health().hpLeft == 8 and playerEntities[2]:health().hpMax == 8)
    check("地精斥候 HP=7/7",
        enemyEntities[1]:health().hpLeft == 7 and enemyEntities[1]:health().hpMax == 7)

    -- 验证 AI
    local g1Ai = enemyEntities[1]:get("AIControllerComp")
    check("地精斥候有 AIControllerComp", g1Ai ~= nil)
    if g1Ai then
        check("地精斥候 AI=goblin", g1Ai.strategyId == "goblin")
    end
    local g2Ai = enemyEntities[2]:get("AIControllerComp")
    if g2Ai then
        check("地精弓手 AI=goblin_archer", g2Ai.strategyId == "goblin_archer")
    end

    -- 验证法术位（Mira）
    local miraCaster = playerEntities[2]:casterRes()
    check("Mira casterRes 存在", miraCaster ~= nil)
    if miraCaster then
        check("Mira 1环位剩余=2", miraCaster.slotLeft[1] == 2)
    end

    -- 初始化战斗
    local autoSource = {
        _type = "AutoEndTurnSource",
        _done = {},
    }
    function autoSource:collectCommands(w, activeEntity, frameId)
        if activeEntity.team ~= "player" then return {} end
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(autoSource)

    local initOk, initErr = pcall(function() world:init() end)
    check("战斗初始化无崩溃", initOk)
    if not initOk then
        print("    [ERROR] " .. tostring(initErr))
    end

    -- 验证先攻顺序
    local order = world.turnManager:getOrder()
    check("先攻顺序 5 个实体", #order == 5)

    print()
end

--------------------------------------------------------------
--- 场景 C: 地精遭遇战完整运行
--------------------------------------------------------------
local function testGoblinEncounterRun()
    print("--- 场景 C: 地精遭遇战完整运行 ---")
    print()

    BattleBase.reset()

    local encounter = encounters["goblin_ambush"]
    local map = maps[encounter.mapId]
    local result = SpawnAdapter.assign(encounter, map)
    local world = BattleWorld.new({ seed = 42, logLevel = 0 })

    -- 创建玩家角色（通过 SpawnAdapter 分配位置）
    for _, placement in ipairs(result.playerPlacements) do
        local charData = characters[placement.charId]
        local template = shallowCopy(charData)
        template.startX = placement.x
        template.startY = placement.y
        local entity = Entity.fromTemplate(template)
        world:addEntity(entity)
    end

    -- 创建敌方角色（带 AI，通过 SpawnAdapter 分配位置）
    for _, placement in ipairs(result.enemyPlacements) do
        local charData = characters[placement.charId]
        local template = shallowCopy(charData)
        template.startX = placement.x
        template.startY = placement.y
        local entity = Entity.fromTemplate(template)

        if charData.aiStrategy then
            local aiComp = AIControllerComp.new(charData.aiStrategy)
            entity:addComponent(aiComp)
            world.commandInput:addSource(aiComp)
        end

        world:addEntity(entity)
    end

    -- 玩家自动结束回合
    local autoSource = {
        _type = "AutoEndTurnSource",
        _done = {},
    }
    function autoSource:collectCommands(w, activeEntity, frameId)
        if activeEntity.team ~= "player" then return {} end
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(autoSource)

    -- 创建 Presentation（快进模式）
    local pres = Presentation.new(world, { skipAnimations = true })

    world:init()

    -- 运行多帧
    local maxFrames = 300
    local crashed = false
    local crashErr = nil
    for frame = 1, maxFrames do
        local ok, err = pcall(function()
            world:update()
            pres:update(0.016)
        end)
        if not ok then
            crashed = true
            crashErr = err
            break
        end
        if world:isEnded() then break end
    end

    check("完整遭遇运行无崩溃", not crashed)
    if crashed then
        print("    [ERROR] 帧 " .. world.frameId .. ": " .. tostring(crashErr))
    end

    check("世界运行了多帧", world.frameId > 1)

    -- 检查战斗结果
    if world:isEnded() then
        check("战斗有胜负结果", world.result ~= nil)
        if world.result then
            print(string.format("    [INFO] 胜方: %s, 原因: %s, 用时 %d 帧",
                world.result.winner, world.result.reason, world.frameId))
        end
    else
        print(string.format("    [INFO] 运行 %d 帧后战斗未结束", maxFrames))
        check("达到帧上限（非崩溃）", world.frameId == maxFrames)
    end

    -- 验证实体状态一致性
    local stateValid = true
    for _, entity in ipairs(world.entities) do
        local hp = entity:health()
        if hp then
            if hp.hpLeft > hp.hpMax then
                stateValid = false
                print(string.format("    [WARN] %s HP超上限: %d/%d",
                    entity.name, hp.hpLeft, hp.hpMax))
            end
            if hp.hpLeft < 0 then
                stateValid = false
                print(string.format("    [WARN] %s HP为负: %d",
                    entity.name, hp.hpLeft))
            end
        end
    end
    check("实体状态一致（HP合理）", stateValid)

    -- 打印战斗结束时各角色状态
    print()
    print("    --- 战斗结束时角色状态 ---")
    for _, entity in ipairs(world.entities) do
        local hp = entity:health()
        local status = entity.isAlive and "存活" or "倒下"
        if hp then
            print(string.format("    %s [%s] HP: %d/%d (%s)",
                entity.name, entity.team, hp.hpLeft, hp.hpMax, status))
        end
    end

    print()
end

--------------------------------------------------------------
--- 主入口
--------------------------------------------------------------
function TestGoblinEncounter.run()
    passed = 0
    total = 0

    print("========================================")
    print("  地精遭遇战验证测试")
    print("========================================")
    print()

    testGoblinData()
    testGoblinEncounterInit()
    testGoblinEncounterRun()

    print()
    print("========================================")
    print(string.format("  地精遭遇战验证结果: %d/%d 通过", passed, total))
    print("========================================")
    print()

    return passed == total
end

return TestGoblinEncounter
