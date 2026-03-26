---============================================================
--- 借机攻击 (Attack of Opportunity) 测试
---
--- 测试用例:
---   1. 基础触发: 敌方离开威胁范围 → AoO 触发
---   2. 不触发-未离开: 在威胁范围内移动 → 不触发
---   3. 不触发-无反应: 反应已消耗 → 不触发
---   4. 不触发-失能: Incapacitated 状态 → 不触发
---   5. 不触发-友方: 同阵营不触发
---   6. 多个威胁者: 两个敌人都可触发 AoO
---============================================================

local BattleBase = require("battle.BattleBase")
local Entity = require("battle.Entity")
local BattleWorld = require("battle.BattleWorld")
local MoveCommand = require("battle.command.MoveCommand")

-- 组件
local HealthComp = require("battle.components.HealthComp")
local PositionComp = require("battle.components.PositionComp")
local CharacterComp = require("battle.components.CharacterComp")
local BattleResComp = require("battle.components.BattleResComp")
local ConditionComp = require("battle.components.ConditionComp")

local TestOpportunityAttack = {}

--------------------------------------------------------------
-- 辅助函数
--------------------------------------------------------------

--- 创建一个标准近战战士
---@param name string
---@param team string
---@param gridX number
---@param gridY number
---@param weaponId string|nil
---@return table Entity
local function createMelee(name, team, gridX, gridY, weaponId)
    local entity = Entity.new(name, team)
    entity:addComponent(CharacterComp.new({
        attributes = { 16, 12, 14, 8, 10, 8 },
        ac = 16,
        speed = 6,
        proficiencyBonus = 3,
        attackBonus = 6,
        damageDice = { count = 1, sides = 8, bonus = 3, type = "slashing" },
        weaponId = weaponId or "longsword",
    }))
    entity:addComponent(HealthComp.new(40))
    entity:addComponent(PositionComp.new(gridX, gridY))
    entity:addComponent(BattleResComp.new(6))
    entity:addComponent(ConditionComp.new())
    return entity
end

--- 创建帧调度命令源
---@param schedule table { [frameId] = { command1, command2, ... } }
---@param activeEntity table 只在此实体的回合提交命令
---@return table ICommandSource
local function createScheduledSource(schedule, activeEntity)
    local source = {
        _type = "ScheduledSource",
    }

    function source:collectCommands(world, currentEntity, frameId)
        if currentEntity.instanceId ~= activeEntity.instanceId then
            return {}
        end
        return schedule[frameId] or {}
    end

    return source
end

--- 运行 world 若干帧并收集事件
---@param world table
---@param maxFrames number
---@param eventTypes table|nil 要追踪的事件类型列表
---@return table tracker { events={}, byType={} }
local function runAndTrack(world, maxFrames, eventTypes)
    local tracker = {
        events = {},
        byType = {},
    }

    eventTypes = eventTypes or {
        "OpportunityAttackEvent", "AttackResultEvent", "DamageEvent",
    }

    for _, et in ipairs(eventTypes) do
        tracker.byType[et] = {}
        world.eventBus:subscribe(et, function(event)
            table.insert(tracker.events, event)
            table.insert(tracker.byType[et], event)
        end)
    end

    for _ = 1, maxFrames do
        world:update()
        if world:isEnded() then break end
    end

    return tracker
end

--- 断言辅助
local passCount = 0
local failCount = 0

local function assert_eq(actual, expected, msg)
    if actual == expected then
        passCount = passCount + 1
        print("  ✓ " .. msg)
    else
        failCount = failCount + 1
        print("  ✗ " .. msg .. " (期望: " .. tostring(expected) .. ", 实际: " .. tostring(actual) .. ")")
    end
end

local function assert_true(cond, msg)
    assert_eq(cond, true, msg)
end

--------------------------------------------------------------
-- 测试 1: 基础触发
--------------------------------------------------------------
local function test_basic_trigger()
    print()
    print("--- 测试 1: 基础触发 ---")
    BattleBase.reset()

    local world = BattleWorld.new({ seed = 42, logLevel = 2 })

    -- 战士 A (enemy) 在 (5,5)，战士 B (player) 在 (5,6)，相邻
    local warrior = createMelee("守卫", "enemy", 5, 5)
    local mover = createMelee("玩家", "player", 5, 6)

    world:addEntity(warrior)
    world:addEntity(mover)

    -- 玩家在第 2 帧移动: (5,6) → (5,8)，离开守卫威胁范围
    local schedule = {
        [2] = { MoveCommand.new(mover, 5, 8) },
    }
    world.commandInput:addSource(createScheduledSource(schedule, mover))

    world:init()

    local tracker = runAndTrack(world, 10)

    -- 应该触发 OpportunityAttackEvent
    assert_eq(#tracker.byType["OpportunityAttackEvent"], 1, "触发 1 次借机攻击事件")
    -- 应该有 AttackResultEvent（AoO 的攻击检定）
    assert_eq(#tracker.byType["AttackResultEvent"], 1, "触发 1 次攻击检定")

    -- 守卫的反应应该被消耗
    local res = warrior:battleRes()
    assert_eq(res.reactionLeft, 0, "守卫反应被消耗")
end

--------------------------------------------------------------
-- 测试 2: 不触发 - 在威胁范围内移动
--------------------------------------------------------------
local function test_no_trigger_stay_in_range()
    print()
    print("--- 测试 2: 不触发 - 在威胁范围内移动 ---")
    BattleBase.reset()

    local world = BattleWorld.new({ seed = 42, logLevel = 2 })

    -- 守卫在 (5,5)，玩家在 (5,6)，移动到 (6,6) 仍在守卫威胁范围
    local warrior = createMelee("守卫", "enemy", 5, 5)
    local mover = createMelee("玩家", "player", 5, 6)

    world:addEntity(warrior)
    world:addEntity(mover)

    -- 移动到 (6,6)：Chebyshev(5,5 → 6,6) = 1，仍在范围内
    local schedule = {
        [2] = { MoveCommand.new(mover, 6, 6) },
    }
    world.commandInput:addSource(createScheduledSource(schedule, mover))

    world:init()

    local tracker = runAndTrack(world, 10)

    assert_eq(#tracker.byType["OpportunityAttackEvent"], 0, "不触发借机攻击")
    assert_eq(warrior:battleRes().reactionLeft, 1, "守卫反应未消耗")
end

--------------------------------------------------------------
-- 测试 3: 不触发 - 无反应
--------------------------------------------------------------
local function test_no_trigger_no_reaction()
    print()
    print("--- 测试 3: 不触发 - 无反应 ---")
    BattleBase.reset()

    local world = BattleWorld.new({ seed = 42, logLevel = 2 })

    local warrior = createMelee("守卫", "enemy", 5, 5)
    local mover = createMelee("玩家", "player", 5, 6)

    -- 预先消耗守卫的反应
    warrior:battleRes().reactionLeft = 0

    world:addEntity(warrior)
    world:addEntity(mover)

    local schedule = {
        [2] = { MoveCommand.new(mover, 5, 8) },
    }
    world.commandInput:addSource(createScheduledSource(schedule, mover))

    world:init()

    local tracker = runAndTrack(world, 10)

    assert_eq(#tracker.byType["OpportunityAttackEvent"], 0, "无反应时不触发借机攻击")
end

--------------------------------------------------------------
-- 测试 4: 不触发 - 失能状态
--------------------------------------------------------------
local function test_no_trigger_incapacitated()
    print()
    print("--- 测试 4: 不触发 - 失能状态 ---")
    BattleBase.reset()

    local world = BattleWorld.new({ seed = 42, logLevel = 2 })

    local warrior = createMelee("守卫", "enemy", 5, 5)
    local mover = createMelee("玩家", "player", 5, 6)

    -- 给守卫添加 Stunned 状态
    local conditions = warrior:conditions()
    conditions:add({
        _type = "Stunned",
        instanceId = BattleBase.nextId(),
        name = "眩晕",
        sourceEntityId = mover.instanceId,
        remainingRounds = 1,
        interests = 0,
        modifyContext = function() end,
    })

    world:addEntity(warrior)
    world:addEntity(mover)

    local schedule = {
        [2] = { MoveCommand.new(mover, 5, 8) },
    }
    world.commandInput:addSource(createScheduledSource(schedule, mover))

    world:init()

    local tracker = runAndTrack(world, 10)

    assert_eq(#tracker.byType["OpportunityAttackEvent"], 0, "失能状态不触发借机攻击")
    assert_eq(warrior:battleRes().reactionLeft, 1, "守卫反应未消耗")
end

--------------------------------------------------------------
-- 测试 5: 不触发 - 友方移动
--------------------------------------------------------------
local function test_no_trigger_friendly()
    print()
    print("--- 测试 5: 不触发 - 友方移动 ---")
    BattleBase.reset()

    local world = BattleWorld.new({ seed = 42, logLevel = 2 })

    -- 两个同阵营实体
    local warrior = createMelee("守卫", "enemy", 5, 5)
    local ally = createMelee("敌方弓手", "enemy", 5, 6)

    world:addEntity(warrior)
    world:addEntity(ally)

    -- 友方离开威胁范围
    local schedule = {
        [2] = { MoveCommand.new(ally, 5, 8) },
    }
    world.commandInput:addSource(createScheduledSource(schedule, ally))

    world:init()

    local tracker = runAndTrack(world, 10)

    assert_eq(#tracker.byType["OpportunityAttackEvent"], 0, "友方移动不触发借机攻击")
end

--------------------------------------------------------------
-- 测试 6: 多个威胁者
--------------------------------------------------------------
local function test_multiple_threateners()
    print()
    print("--- 测试 6: 多个威胁者 ---")
    BattleBase.reset()

    local world = BattleWorld.new({ seed = 42, logLevel = 2 })

    -- 两个守卫包围玩家
    local guard1 = createMelee("守卫1", "enemy", 4, 5)
    local guard2 = createMelee("守卫2", "enemy", 6, 5)
    local mover = createMelee("玩家", "player", 5, 5)

    world:addEntity(guard1)
    world:addEntity(guard2)
    world:addEntity(mover)

    -- 玩家移动到 (5,8)，同时离开两个守卫的威胁范围
    local schedule = {
        [2] = { MoveCommand.new(mover, 5, 8) },
    }
    world.commandInput:addSource(createScheduledSource(schedule, mover))

    world:init()

    local tracker = runAndTrack(world, 10)

    -- 两个守卫都应该触发 AoO
    assert_eq(#tracker.byType["OpportunityAttackEvent"], 2, "两个守卫都触发借机攻击")
    assert_eq(guard1:battleRes().reactionLeft, 0, "守卫1 反应被消耗")
    assert_eq(guard2:battleRes().reactionLeft, 0, "守卫2 反应被消耗")
end

--------------------------------------------------------------
-- 主入口
--------------------------------------------------------------
function TestOpportunityAttack.run()
    print("========================================")
    print("  借机攻击 (AoO) 测试")
    print("========================================")

    passCount = 0
    failCount = 0

    test_basic_trigger()
    test_no_trigger_stay_in_range()
    test_no_trigger_no_reaction()
    test_no_trigger_incapacitated()
    test_no_trigger_friendly()
    test_multiple_threateners()

    print()
    print("========================================")
    print(string.format("  结果: %d 通过, %d 失败", passCount, failCount))
    print("========================================")

    return failCount == 0
end

return TestOpportunityAttack
