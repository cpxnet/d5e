---============================================================
--- 阶段六验证测试：数据迁移 + 集成验证
---
--- 场景 1：数据文件加载验证
---   - characters.lua 6 个角色全部加载
---   - encounters.lua 遭遇配置加载
---   - spells / weapons / ai_strategies / condition_templates 加载
---
--- 场景 2：Entity.fromTemplate 实例化
---   - 从 characters 数据创建 Entity
---   - 组件正确挂载
---   - 属性值正确
---
--- 场景 3：遭遇战初始化
---   - 从 encounters 配置创建完整战斗
---   - 位置正确
---   - AI 策略关联
---
--- 场景 4：鬼婆遭遇战完整运行
---   - 6 个角色参与的完整战斗
---   - 自动结束回合，验证多轮运行无崩溃
---   - 表现层（无 VFX）集成
---
--- 验证清单：
---   1. 数据文件完整性
---   2. Entity 实例化正确
---   3. 遭遇战可初始化和运行
---   4. 多轮战斗无崩溃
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
local conditionTemplates = require("battle.data.condition_templates")

local TestPhase6 = {}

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

--------------------------------------------------------------
--- 场景 1: 数据文件加载验证
--------------------------------------------------------------
local function testDataLoading()
    print("--- 场景 1: 数据文件加载验证 ---")
    print()

    -- characters.lua
    check("characters.lua 加载成功", characters ~= nil)
    -- 鬼婆遭遇角色
    check("elven_wizard 存在", characters["elven_wizard"] ~= nil)
    check("kael_warlock 存在", characters["kael_warlock"] ~= nil)
    check("sera_cleric 存在", characters["sera_cleric"] ~= nil)
    check("mogra_green_hag 存在", characters["mogra_green_hag"] ~= nil)
    check("sallis_sea_hag 存在", characters["sallis_sea_hag"] ~= nil)
    check("hesta_night_hag 存在", characters["hesta_night_hag"] ~= nil)
    -- 地精遭遇角色
    check("aldric_fighter 存在", characters["aldric_fighter"] ~= nil)
    check("mira_wizard 存在", characters["mira_wizard"] ~= nil)
    check("goblin_1 存在", characters["goblin_1"] ~= nil)
    check("goblin_2 存在", characters["goblin_2"] ~= nil)
    check("goblin_3 存在", characters["goblin_3"] ~= nil)

    -- 验证关键字段
    local elven = characters["elven_wizard"]
    check("Elven name 正确", elven.name == "Elven")
    check("Elven team 正确", elven.team == "player")
    check("Elven hpMax 正确", elven.hpMax == 56)
    check("Elven ac 正确", elven.ac == 15)
    check("Elven attributes 6项", #elven.attributes == 6)
    check("Elven INT=20", elven.attributes[4] == 20)
    check("Elven spellSlots 9项", #elven.spellSlots == 9)
    check("Elven 1环4位", elven.spellSlots[1] == 4)
    check("Elven knownSpells 非空", #elven.knownSpells > 0)
    check("Elven 有 counterspell", tableContains(elven.knownSpells, "counterspell"))

    local hesta = characters["hesta_night_hag"]
    check("Hesta hpMax=112", hesta.hpMax == 112)
    check("Hesta isCovenLeader=true", hesta.isCovenLeader == true)
    check("Hesta aiStrategy=night_hag", hesta.aiStrategy == "night_hag")
    check("Hesta 有 covenSpells", hesta.covenSpells ~= nil and #hesta.covenSpells > 0)
    check("Hesta 有 magic_missile", tableContains(hesta.knownSpells, "magic_missile"))

    -- encounters.lua
    check("encounters.lua 加载成功", encounters ~= nil)
    check("hag_coven 遭遇存在", encounters["hag_coven"] ~= nil)
    local hc = encounters["hag_coven"]
    check("hag_coven 有 3 个玩家", #hc.playerParty == 3)
    check("hag_coven 有 3 个敌人", #hc.enemyParty == 3)
    check("hag_coven 集会激活", hc.specialRules.covenActive == true)

    -- 地精遭遇
    check("goblin_ambush 遭遇存在", encounters["goblin_ambush"] ~= nil)
    local ga = encounters["goblin_ambush"]
    check("goblin_ambush 有 2 个玩家", #ga.playerParty == 2)
    check("goblin_ambush 有 3 个敌人", #ga.enemyParty == 3)

    -- 交叉引用验证：所有遭遇中的角色 ID 都存在于 characters
    local allRefsValid = true
    for encId, encData in pairs(encounters) do
        for _, charId in ipairs(encData.playerParty) do
            if not characters[charId] then
                allRefsValid = false
                print(string.format("    [WARN] %s 角色引用不存在: %s", encId, charId))
            end
        end
        for _, charId in ipairs(encData.enemyParty) do
            if not characters[charId] then
                allRefsValid = false
                print(string.format("    [WARN] %s 角色引用不存在: %s", encId, charId))
            end
        end
    end
    check("所有遭遇角色引用全部有效", allRefsValid)

    -- 法术引用验证：角色的 knownSpells/cantrips 都存在于 spells
    local spellRefsValid = true
    for charId, charData in pairs(characters) do
        if charData.knownSpells then
            for _, spellId in ipairs(charData.knownSpells) do
                if not spells[spellId] then
                    spellRefsValid = false
                    print(string.format("    [WARN] %s 引用法术不存在: %s", charId, spellId))
                end
            end
        end
        if charData.cantrips then
            for _, spellId in ipairs(charData.cantrips) do
                if not spells[spellId] then
                    spellRefsValid = false
                    print(string.format("    [WARN] %s 引用戏法不存在: %s", charId, spellId))
                end
            end
        end
        if charData.covenSpells then
            for _, spellId in ipairs(charData.covenSpells) do
                if not spells[spellId] then
                    spellRefsValid = false
                    print(string.format("    [WARN] %s 引用集会法术不存在: %s", charId, spellId))
                end
            end
        end
    end
    check("角色法术引用全部有效", spellRefsValid)

    -- AI 策略引用验证
    local aiRefsValid = true
    for charId, charData in pairs(characters) do
        if charData.aiStrategy then
            if not aiStrategies[charData.aiStrategy] then
                aiRefsValid = false
                print(string.format("    [WARN] %s 引用AI策略不存在: %s", charId, charData.aiStrategy))
            end
        end
    end
    check("角色AI策略引用全部有效", aiRefsValid)

    -- 其他数据文件
    check("spells.lua 加载成功", spells ~= nil)
    check("weapons.lua 加载成功", weapons ~= nil)
    check("ai_strategies.lua 加载成功", aiStrategies ~= nil)
    check("condition_templates.lua 加载成功", conditionTemplates ~= nil)
    check("fireball 法术存在", spells["fireball"] ~= nil)
    check("counterspell 法术存在", spells["counterspell"] ~= nil)
    check("hag_claws 武器存在", weapons["hag_claws"] ~= nil)

    print()
end

--------------------------------------------------------------
--- 场景 2: Entity.fromTemplate 实例化
--------------------------------------------------------------
local function testEntityCreation()
    print("--- 场景 2: Entity.fromTemplate 实例化 ---")
    print()

    BattleBase.reset()

    -- 从 characters 数据创建 Entity
    local elvenData = characters["elven_wizard"]
    -- 设置 fromTemplate 需要的 startX/Y
    local template = shallowCopy(elvenData)
    template.startX = 4
    template.startY = 2

    local entity = Entity.fromTemplate(template)

    check("Entity 创建成功", entity ~= nil)
    check("Entity name 正确", entity.name == "Elven")
    check("Entity team 正确", entity.team == "player")
    check("Entity isAlive", entity.isAlive)

    -- 组件检查
    check("HealthComp 挂载", entity:health() ~= nil)
    check("PositionComp 挂载", entity:position() ~= nil)
    check("CharacterComp 挂载", entity:character() ~= nil)
    check("BattleResComp 挂载", entity:battleRes() ~= nil)
    check("ConditionComp 挂载", entity:conditions() ~= nil)
    check("CasterResComp 挂载", entity:casterRes() ~= nil)

    -- 属性值检查
    check("HP 正确: 56", entity:health().hpMax == 56)
    check("HP 满血", entity:health().hpLeft == 56)
    check("位置 X=4", entity:position().gridX == 4)
    check("位置 Y=2", entity:position().gridY == 2)
    check("AC=15", entity:character().ac == 15)
    check("速度=6", entity:character().speed == 6)
    check("法术位 1环=4", entity:casterRes().slotLeft[1] == 4)
    check("法术位 3环=3", entity:casterRes().slotLeft[3] == 3)
    check("法术位 5环=2", entity:casterRes().slotLeft[5] == 2)

    -- 创建鬼婆（无法术位）
    local hestaData = shallowCopy(characters["hesta_night_hag"])
    hestaData.startX = 5
    hestaData.startY = 13
    local hesta = Entity.fromTemplate(hestaData)

    check("Hesta 创建成功", hesta ~= nil)
    check("Hesta name=Hesta", hesta.name == "Hesta")
    check("Hesta team=enemy", hesta.team == "enemy")
    check("Hesta HP=112", hesta:health().hpMax == 112)
    check("Hesta AC=17", hesta:character().ac == 17)

    -- 全部角色实例化
    local allCreated = true
    local entityCount = 0
    local expectedCount = 0
    for _ in pairs(characters) do expectedCount = expectedCount + 1 end
    for charId, charData in pairs(characters) do
        local t = shallowCopy(charData)
        t.startX = t.startX or 0
        t.startY = t.startY or 0
        local ok, err = pcall(function()
            local e = Entity.fromTemplate(t)
            entityCount = entityCount + 1
        end)
        if not ok then
            allCreated = false
            print(string.format("    [ERROR] %s 创建失败: %s", charId, err))
        end
    end
    check(string.format("全部 %d 个角色实例化成功", expectedCount),
        allCreated and entityCount == expectedCount)

    print()
end

--------------------------------------------------------------
--- 场景 3: 遭遇战初始化
--------------------------------------------------------------
local function testEncounterInit()
    print("--- 场景 3: 遭遇战初始化 ---")
    print()

    BattleBase.reset()

    local encounter = encounters["hag_coven"]
    local map = maps[encounter.mapId]
    local result = SpawnAdapter.assign(encounter, map)
    local world = BattleWorld.new({ seed = 42, logLevel = 0 })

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

        -- 如果有 AI 策略，挂载 AIControllerComp
        if charData.aiStrategy then
            local aiComp = AIControllerComp.new(charData.aiStrategy)
            entity:addComponent(aiComp)
            world.commandInput:addSource(aiComp)
        end

        world:addEntity(entity)
        table.insert(enemyEntities, entity)
    end

    check("玩家角色 3 个", #playerEntities == 3)
    check("敌方角色 3 个", #enemyEntities == 3)
    check("世界实体总数 6", #world.entities == 6)

    -- 验证位置（由 SpawnAdapter 从 map spawn points 分配）
    local pp = result.playerPlacements
    local ep = result.enemyPlacements
    check("Elven 位置来自 SpawnAdapter",
        playerEntities[1]:position().gridX == pp[1].x and playerEntities[1]:position().gridY == pp[1].y)
    check("Hesta 位置来自 SpawnAdapter",
        enemyEntities[3]:position().gridX == ep[3].x and enemyEntities[3]:position().gridY == ep[3].y)

    -- 验证 AI
    local mogra = enemyEntities[1]
    local aiComp = mogra:get("AIControllerComp")
    check("Mogra 有 AIControllerComp", aiComp ~= nil)
    if aiComp then
        check("Mogra AI 策略=green_hag", aiComp.strategyId == "green_hag")
    end

    -- 初始化战斗
    local initOk, initErr = pcall(function()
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

        world:init()
    end)
    check("战斗初始化无崩溃", initOk)
    if not initOk then
        print("    [ERROR] " .. tostring(initErr))
    end

    -- 验证先攻顺序
    local order = world.turnManager:getOrder()
    check("先攻顺序 6 个实体", #order == 6)

    print()
end

--------------------------------------------------------------
--- 场景 4: 鬼婆遭遇战完整运行
--------------------------------------------------------------
local function testFullEncounterRun()
    print("--- 场景 4: 鬼婆遭遇战完整运行 ---")
    print()

    BattleBase.reset()

    local encounter = encounters["hag_coven"]
    local map = maps[encounter.mapId]
    local result = SpawnAdapter.assign(encounter, map)
    local world = BattleWorld.new({ seed = 777, logLevel = 0 })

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

    -- 创建 Presentation（快进模式，无 VFX/FT）
    local pres = Presentation.new(world, { skipAnimations = true })

    world:init()

    -- 运行多帧
    local maxFrames = 200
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

    -- 检查战斗是否正常结束或达到帧上限
    if world:isEnded() then
        check("战斗有胜负结果", world.result ~= nil)
        if world.result then
            print(string.format("    [INFO] 胜方: %s, 原因: %s",
                world.result.winner, world.result.reason))
        end
    else
        print(string.format("    [INFO] 运行 %d 帧后战斗未结束（可能是 AI 无有效行动）", maxFrames))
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

    print()
end

--------------------------------------------------------------
--- 工具函数
--------------------------------------------------------------

---@param t table
---@return table
function shallowCopy(t)
    local copy = {}
    for k, v in pairs(t) do
        copy[k] = v
    end
    return copy
end

---@param tbl table
---@param value any
---@return boolean
function tableContains(tbl, value)
    if not tbl then return false end
    for _, v in ipairs(tbl) do
        if v == value then return true end
    end
    return false
end

--------------------------------------------------------------
--- 主入口
--------------------------------------------------------------
function TestPhase6.run()
    passed = 0
    total = 0

    print("========================================")
    print("  阶段六验证：数据迁移 + 集成验证")
    print("========================================")
    print()

    -- 场景 1: 数据文件加载
    testDataLoading()

    -- 场景 2: Entity 实例化
    testEntityCreation()

    -- 场景 3: 遭遇战初始化
    testEncounterInit()

    -- 场景 4: 完整遭遇战运行
    testFullEncounterRun()

    print()
    print("========================================")
    print(string.format("  阶段六验证结果: %d/%d 通过", passed, total))
    print("========================================")
    print()

    return passed == total
end

return TestPhase6
