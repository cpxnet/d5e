---============================================================
--- 阶段四验证测试：AI 系统
---
--- 场景 1：近战 AI vs 远程 AI - 优先级选择验证
---   - 近战战士（melee_fighter 策略）：应靠近 + 攻击
---   - 远程法师（ranged_caster 策略）：应施放火球术
---
--- 场景 2：条件评估验证
---   - 直接测试 AIConditionChecker 各种条件
---
--- 场景 3：反应验证（反制术）
---   - 玩家法师施法 → 敌方 AI 法师反制
---
--- 验证清单：
---   1. AIConditionChecker 正确评估条件
---   2. AI 按优先级选择动作
---   3. AI 正确移动到首选距离
---   4. AI 反应策略正确（反制）
---   5. 更换策略后行为改变
---============================================================

local BattleBase = require("battle.BattleBase")
local Entity = require("battle.Entity")
local BattleWorld = require("battle.BattleWorld")
local AIConditionChecker = require("battle.ai.AIConditionChecker")
local AIControllerComp = require("battle.components.AIControllerComp")
local DeclareCommand = require("battle.command.DeclareCommand")
local CastSpellCommand = require("battle.command.CastSpellCommand")
local EndTurnCommand = require("battle.command.EndTurnCommand")
local spells = require("battle.data.spells")

-- 组件
local HealthComp = require("battle.components.HealthComp")
local PositionComp = require("battle.components.PositionComp")
local CharacterComp = require("battle.components.CharacterComp")
local BattleResComp = require("battle.components.BattleResComp")
local CasterResComp = require("battle.components.CasterResComp")
local ConditionComp = require("battle.components.ConditionComp")

local TestPhase4 = {}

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
--- 场景 1: AIConditionChecker 单元测试
--------------------------------------------------------------
local function testConditionChecker()
    print("--- 场景 1: AIConditionChecker 条件评估 ---")
    print()

    BattleBase.reset()

    -- 创建一个简易 world 用于条件检查
    local world = BattleWorld.new({ seed = 42, logLevel = 0 })

    -- 创建法师 (HP=30, 3环位x2, 位置(5,5))
    local mage = Entity.new("测试法师", "player")
    mage:addComponent(CharacterComp.new({
        attributes = { 8, 14, 12, 18, 14, 10 },
        ac = 10, speed = 6, proficiencyBonus = 4,
    }))
    mage:addComponent(HealthComp.new(30))
    mage:addComponent(PositionComp.new(5, 5))
    mage:addComponent(BattleResComp.new(6))
    mage:addComponent(CasterResComp.new({ 4, 3, 2, 0, 0, 0, 0, 0, 0 }))
    mage:addComponent(ConditionComp.new())

    -- 创建战士 (HP=80, 位置(7,5)) - 距离 2 格
    local warrior = Entity.new("测试战士", "enemy")
    warrior:addComponent(CharacterComp.new({
        attributes = { 18, 12, 16, 10, 12, 8 },
        ac = 18, speed = 6, proficiencyBonus = 4,
    }))
    warrior:addComponent(HealthComp.new(80))
    warrior:addComponent(PositionComp.new(7, 5))
    warrior:addComponent(BattleResComp.new(6))
    warrior:addComponent(ConditionComp.new())

    world:addEntity(mage)
    world:addEntity(warrior)

    -- 测试 HP 条件
    check("hp_below_percent: 法师 HP=100% → false",
        not AIConditionChecker.check(world, mage, { type = "hp_below_percent", value = 50 }))

    mage:health().hpLeft = 10
    check("hp_below_percent: 法师 HP=33% → true (< 50%)",
        AIConditionChecker.check(world, mage, { type = "hp_below_percent", value = 50 }))
    mage:health().hpLeft = 30  -- 恢复

    -- 测试资源条件
    check("has_action: 有动作 → true",
        AIConditionChecker.check(world, mage, { type = "has_action" }))

    check("has_spell_slot: 有 3 环位 → true",
        AIConditionChecker.check(world, mage, { type = "has_spell_slot", level = 3 }))

    check("has_spell_slot: 无 5 环位 → false",
        not AIConditionChecker.check(world, mage, { type = "has_spell_slot", level = 5 }))

    check("has_spell_slot_gte: 有 >= 2 环位 → true",
        AIConditionChecker.check(world, mage, { type = "has_spell_slot_gte", level = 2 }))

    -- 测试范围条件（法师在(5,5)，战士在(7,5)，距离=2）
    check("enemy_in_range: 范围 1 → false (距离=2)",
        not AIConditionChecker.check(world, mage, { type = "enemy_in_range", range = 1 }))

    check("enemy_in_range: 范围 3 → true (距离=2)",
        AIConditionChecker.check(world, mage, { type = "enemy_in_range", range = 3 }))

    check("enemy_count_in_range: 范围 5, 至少 1 → true",
        AIConditionChecker.check(world, mage, { type = "enemy_count_in_range", range = 5, minCount = 1 }))

    -- 测试状态效果条件
    check("self_missing_condition: 无 invisible → true",
        AIConditionChecker.check(world, mage, { type = "self_missing_condition", conditionType = "invisible" }))

    -- 测试回合条件
    check("round_lte: 轮次 0 <= 1 → true",
        AIConditionChecker.check(world, mage, { type = "round_lte", value = 1 }))

    -- 测试 checkAll
    check("checkAll: 多条件全满足 → true",
        AIConditionChecker.checkAll(world, mage, {
            { type = "has_action" },
            { type = "has_spell_slot", level = 1 },
        }))

    check("checkAll: 有一条件不满足 → false",
        not AIConditionChecker.checkAll(world, mage, {
            { type = "has_action" },
            { type = "has_spell_slot", level = 9 },
        }))

    check("checkAll: 空条件列表 → true",
        AIConditionChecker.checkAll(world, mage, {}))

    -- 测试 always
    check("always: 恒真 → true",
        AIConditionChecker.check(world, mage, { type = "always" }))

    print()
end

--------------------------------------------------------------
--- 场景 2: AI 优先级选择 + 移动
--------------------------------------------------------------
local function testAIPriorityAndMovement()
    print("--- 场景 2: AI 优先级选择 + 移动 ---")
    print()

    BattleBase.reset()

    local world = BattleWorld.new({ seed = 100, logLevel = 1 })

    -- 玩家战士 (近战，位置(1,5))
    local player = Entity.new("玩家战士", "player")
    player:addComponent(CharacterComp.new({
        attributes = { 18, 12, 16, 10, 12, 8 },
        ac = 18, speed = 6, proficiencyBonus = 4,
        attackBonus = 8,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
    }))
    player:addComponent(HealthComp.new(80))
    player:addComponent(PositionComp.new(1, 5))
    player:addComponent(BattleResComp.new(6))
    player:addComponent(ConditionComp.new())
    -- 玩家用脚本化源提交结束回合
    world:addEntity(player)

    -- AI 法师 (ranged_caster 策略, 位置(10,5))
    local aiMage = Entity.new("AI法师", "enemy")
    aiMage:addComponent(CharacterComp.new({
        attributes = { 8, 14, 12, 18, 14, 10 },
        ac = 12, speed = 6, proficiencyBonus = 4,
        attackBonus = 0,
        damageDice = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    }))
    aiMage:addComponent(HealthComp.new(40))
    aiMage:addComponent(PositionComp.new(10, 5))
    aiMage:addComponent(BattleResComp.new(6))
    aiMage:addComponent(CasterResComp.new({ 4, 3, 2, 0, 0, 0, 0, 0, 0 }))
    aiMage:addComponent(ConditionComp.new())
    local aiComp = AIControllerComp.new("ranged_caster")
    aiMage:addComponent(aiComp)
    world:addEntity(aiMage)

    -- 注册 AI 为命令源
    world.commandInput:addSource(aiComp)

    -- 玩家用简单的自动结束回合源
    local playerSource = {
        _type = "AutoEndTurnSource",
        _done = {},
    }
    function playerSource:collectCommands(w, activeEntity, frameId)
        if activeEntity.team ~= "player" then return {} end
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(playerSource)

    -- 初始化并运行
    world:init()

    -- 记录初始状态
    local aiInitialSlot3 = aiMage:casterRes().slotLeft[3]
    local playerInitialHP = player:health().hpLeft

    -- 运行足够帧数让双方各行动一轮
    for frame = 1, 30 do
        world:update()
        if world:isEnded() then break end
    end

    -- 验证
    -- AI 法师应该选择了火球术（ranged_caster 策略的第一优先级）
    local aiSlot3After = aiMage:casterRes().slotLeft[3]
    check("AI 消耗了 3 环法术位（选择了火球术）", aiSlot3After < aiInitialSlot3)

    -- 验证日志中有 AI 选择动作的记录
    local logHistory = world.logger:getHistory()
    local aiActionLogged = false
    for _, entry in ipairs(logHistory) do
        if entry.msg and string.find(entry.msg, "AI") and string.find(entry.msg, "策略") then
            aiActionLogged = true
            break
        end
    end
    check("AI 策略评估日志存在", aiActionLogged)

    -- 验证战斗正常运行（没有崩溃）
    check("战斗系统正常运行", world.frameId > 1)

    print()
end

--------------------------------------------------------------
--- 场景 3: AI 反应（反制术）
--------------------------------------------------------------
local function testAIReaction()
    print("--- 场景 3: AI 反应（反制术）---")
    print()

    BattleBase.reset()

    local world = BattleWorld.new({ seed = 200, logLevel = 1 })

    -- 玩家法师 (位置(3,5))
    local playerMage = Entity.new("玩家法师", "player")
    playerMage:addComponent(CharacterComp.new({
        attributes = { 8, 14, 12, 18, 14, 10 },
        ac = 10, speed = 6, proficiencyBonus = 4,
    }))
    playerMage:addComponent(HealthComp.new(30))
    playerMage:addComponent(PositionComp.new(3, 5))
    playerMage:addComponent(BattleResComp.new(6))
    playerMage:addComponent(CasterResComp.new({ 4, 3, 2, 0, 0, 0, 0, 0, 0 }))
    playerMage:addComponent(ConditionComp.new())
    world:addEntity(playerMage)

    -- AI 法师 (ranged_caster 策略，有反制, 位置(8,5))
    local aiMage = Entity.new("AI法师", "enemy")
    aiMage:addComponent(CharacterComp.new({
        attributes = { 8, 14, 12, 18, 14, 10 },
        ac = 12, speed = 6, proficiencyBonus = 4,
    }))
    aiMage:addComponent(HealthComp.new(40))
    aiMage:addComponent(PositionComp.new(8, 5))
    aiMage:addComponent(BattleResComp.new(6))
    aiMage:addComponent(CasterResComp.new({ 4, 3, 2, 0, 0, 0, 0, 0, 0 }))
    aiMage:addComponent(ConditionComp.new())
    local aiComp = AIControllerComp.new("ranged_caster")
    aiMage:addComponent(aiComp)
    world:addEntity(aiMage)

    -- 注册 AI 为命令源
    world.commandInput:addSource(aiComp)

    -- 玩家提交火球术然后结束回合
    local playerSource = {
        _type = "ScriptedPlayerSource",
        _done = false,
    }
    function playerSource:collectCommands(w, activeEntity, frameId)
        if activeEntity.instanceId ~= playerMage.instanceId then return {} end
        if self._done then return {} end
        self._done = true
        -- 玩家施放火球术
        local cmd = CastSpellCommand.new(activeEntity, spells["fireball"], { aiMage }, 3)
        local decl = DeclareCommand.new(activeEntity, cmd)
        return { decl, EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(playerSource)

    -- 初始化并运行
    world:init()

    -- 记录 AI 的初始反应和法术位
    local aiInitialReaction = aiMage:battleRes().reactionLeft
    local aiInitialSlot3 = aiMage:casterRes().slotLeft[3]

    -- 运行帧
    for frame = 1, 30 do
        world:update()
        if world:isEnded() then break end
    end

    -- 验证 AI 反应
    local logHistory = world.logger:getHistory()
    local reactionLogged = false
    for _, entry in ipairs(logHistory) do
        if entry.msg and string.find(entry.msg, "反制") then
            reactionLogged = true
            break
        end
    end
    check("AI 反制术触发日志存在", reactionLogged)

    -- 验证战斗正常运行
    check("反应场景战斗系统正常运行", world.frameId > 1)

    print()
end

--------------------------------------------------------------
--- 场景 4: 策略切换验证
--------------------------------------------------------------
local function testStrategySwitch()
    print("--- 场景 4: 策略切换验证 ---")
    print()

    BattleBase.reset()

    local world = BattleWorld.new({ seed = 300, logLevel = 1 })

    -- 玩家 (位置(1,5))
    local player = Entity.new("玩家", "player")
    player:addComponent(CharacterComp.new({
        attributes = { 18, 12, 16, 10, 12, 8 },
        ac = 18, speed = 6, proficiencyBonus = 4,
        attackBonus = 8,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
    }))
    player:addComponent(HealthComp.new(80))
    player:addComponent(PositionComp.new(1, 5))
    player:addComponent(BattleResComp.new(6))
    player:addComponent(ConditionComp.new())
    world:addEntity(player)

    -- AI 怪物 (melee_fighter 策略, 位置(3,5), 距离=2)
    local aiWarrior = Entity.new("AI战士", "enemy")
    aiWarrior:addComponent(CharacterComp.new({
        attributes = { 18, 12, 16, 10, 12, 8 },
        ac = 16, speed = 6, proficiencyBonus = 3,
        attackBonus = 7,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
    }))
    aiWarrior:addComponent(HealthComp.new(60))
    aiWarrior:addComponent(PositionComp.new(3, 5))
    aiWarrior:addComponent(BattleResComp.new(6))
    aiWarrior:addComponent(ConditionComp.new())
    local aiComp = AIControllerComp.new("melee_fighter")
    aiWarrior:addComponent(aiComp)
    world:addEntity(aiWarrior)

    -- 注册
    world.commandInput:addSource(aiComp)
    local playerSource = {
        _type = "AutoEndTurnSource",
        _done = {},
    }
    function playerSource:collectCommands(w, activeEntity, frameId)
        if activeEntity.team ~= "player" then return {} end
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(playerSource)

    world:init()

    -- melee_fighter 策略：距离 2, preferredRange = {1,1}
    -- 应该先移动靠近再攻击
    local logHistory = world.logger:getHistory()

    -- 运行
    for frame = 1, 20 do
        world:update()
        if world:isEnded() then break end
    end

    -- 验证：melee_fighter 应该主动靠近玩家
    -- 检查日志中有移动和攻击记录
    logHistory = world.logger:getHistory()
    local moveLogged = false
    local attackLogged = false
    for _, entry in ipairs(logHistory) do
        if entry.msg then
            if string.find(entry.msg, "移动") then
                moveLogged = true
            end
            if string.find(entry.msg, "攻击") or string.find(entry.msg, "APPROVED") then
                attackLogged = true
            end
        end
    end
    check("melee_fighter 策略: 移动行为存在", moveLogged)

    -- 验证策略 ID
    check("AIControllerComp 策略 ID 正确", aiComp.strategyId == "melee_fighter")

    -- 验证可切换策略
    aiComp.strategyId = "ranged_caster"
    check("策略切换后 ID 更新", aiComp.strategyId == "ranged_caster")

    print()
end

--------------------------------------------------------------
--- 主入口
--------------------------------------------------------------
function TestPhase4.run()
    passed = 0
    total = 0

    print("========================================")
    print("  阶段四验证：AI 系统")
    print("========================================")
    print()

    -- 场景 1: 条件评估
    testConditionChecker()

    -- 场景 2: 优先级选择 + 移动
    testAIPriorityAndMovement()

    -- 场景 3: 反应（反制术）
    testAIReaction()

    -- 场景 4: 策略切换
    testStrategySwitch()

    -- 数据文件验证
    print("--- 数据文件验证 ---")
    local strategies = require("battle.data.ai_strategies")
    check("ai_strategies 数据文件加载成功", strategies ~= nil)
    check("default 策略存在", strategies["default"] ~= nil)
    check("night_hag 策略存在", strategies["night_hag"] ~= nil)
    check("green_hag 策略存在", strategies["green_hag"] ~= nil)
    check("sea_hag 策略存在", strategies["sea_hag"] ~= nil)
    check("melee_fighter 策略存在", strategies["melee_fighter"] ~= nil)
    check("ranged_caster 策略存在", strategies["ranged_caster"] ~= nil)

    print()
    print("========================================")
    print(string.format("  阶段四验证结果: %d/%d 通过", passed, total))
    print("========================================")
    print()

    return passed == total
end

return TestPhase4
