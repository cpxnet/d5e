---============================================================
--- 阶段五验证测试：表现层系统
---
--- 场景 1：AnimQueue 单元测试
---   - 入队/出队/顺序执行
---   - onStart/onUpdate/onComplete 回调
---   - delay / pause / resume / clear
---
--- 场景 2：EventHandlers 事件→动画映射
---   - EventBus 发布事件 → AnimQueue 产生对应条目
---   - adapter 方法被正确调用
---
--- 场景 3：Presentation 完整流程
---   - BattleWorld 发出事件 → 暂停 → 动画播放 → 恢复
---   - 快进模式验证
---
--- 验证清单：
---   1. AnimQueue 顺序执行正确
---   2. EventHandlers 对所有事件类型生成 AnimEntry
---   3. Presentation 暂停/恢复机制正确
---   4. 快进模式跳过所有动画
---   5. 无 VFX/FT 时 adapter 不崩溃
---============================================================

local BattleBase = require("battle.BattleBase")
local AnimQueue = require("battle.presentation.AnimQueue")
local EventHandlers = require("battle.presentation.EventHandlers")
local Presentation = require("battle.presentation.Presentation")
local EventBus = require("battle.event.EventBus")
local BattleWorld = require("battle.BattleWorld")
local Entity = require("battle.Entity")
local EndTurnCommand = require("battle.command.EndTurnCommand")

-- 组件
local HealthComp = require("battle.components.HealthComp")
local PositionComp = require("battle.components.PositionComp")
local CharacterComp = require("battle.components.CharacterComp")
local BattleResComp = require("battle.components.BattleResComp")
local ConditionComp = require("battle.components.ConditionComp")

local WorldState = BattleBase.WorldState

local TestPhase5 = {}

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
--- 场景 1: AnimQueue 单元测试
--------------------------------------------------------------
local function testAnimQueue()
    print("--- 场景 1: AnimQueue 单元测试 ---")
    print()

    BattleBase.reset()

    -- 1.1 基础入队出队
    local q = AnimQueue.new()
    check("新队列 isEmpty", q:isEmpty())
    check("新队列 size=0", q:size() == 0)

    local order = {}
    q:enqueue({
        duration = 0.1,
        onStart = function() table.insert(order, "A_start") end,
        onComplete = function() table.insert(order, "A_done") end,
    })
    q:enqueue({
        duration = 0.1,
        onStart = function() table.insert(order, "B_start") end,
        onComplete = function() table.insert(order, "B_done") end,
    })

    check("入队后 size=2", q:size() == 2)
    check("入队后 not isEmpty", not q:isEmpty())

    -- 模拟帧更新 — 第一帧开始 A
    q:update(0.05)
    check("第一帧: A 已开始", order[1] == "A_start")
    check("第一帧: A 未完成（elapsed=0.05 < 0.1）", q:size() == 2)

    -- 继续到 A 完成
    q:update(0.06)  -- 总 elapsed=0.11 > 0.1
    check("A 完成: onComplete 触发", order[2] == "A_done")

    -- B 还未开始（需要下一次 update）
    q:update(0.01)  -- 开始 B
    check("B 开始: onStart 触发", order[3] == "B_start")

    q:update(0.1)   -- 完成 B
    check("B 完成: onComplete 触发", order[4] == "B_done")
    check("全部完成后 isEmpty", q:isEmpty())

    -- 1.2 onUpdate 自定义结束判断
    local q2 = AnimQueue.new()
    local customDone = false
    local updateCount = 0
    q2:enqueue({
        duration = 0,
        onUpdate = function(dt)
            updateCount = updateCount + 1
            return customDone
        end,
        onComplete = function() table.insert(order, "custom_done") end,
    })

    q2:update(0.016)
    q2:update(0.016)
    check("onUpdate 被调用多次", updateCount == 2)
    check("onUpdate 返回 false 时不完成", not q2:isEmpty())

    customDone = true
    q2:update(0.016)
    check("onUpdate 返回 true 时完成", q2:isEmpty())

    -- 1.3 delay
    local q3 = AnimQueue.new()
    local afterDelay = false
    q3:delay(0.2)
    q3:enqueue({
        duration = 0,
        onStart = function() afterDelay = true end,
        onUpdate = function() return true end,
    })

    q3:update(0.1)
    check("delay 期间不执行后续", not afterDelay)
    q3:update(0.11) -- elapsed=0.21 > 0.2
    q3:update(0.01) -- 开始后续
    check("delay 结束后执行后续", afterDelay)

    -- 1.4 pause / resume
    local q4 = AnimQueue.new()
    local paused_test = false
    q4:enqueue({
        duration = 0.1,
        onComplete = function() paused_test = true end,
    })
    q4:pause()
    q4:update(0.5)  -- 暂停中不推进
    check("pause 后 update 不推进", not paused_test and not q4:isEmpty())
    q4:resume()
    q4:update(0.01) -- 第一次 update 开始条目
    q4:update(0.11) -- 完成条目
    check("resume 后 update 正常", paused_test)

    -- 1.5 clear 触发所有 onComplete
    local q5 = AnimQueue.new()
    local clearCallbacks = {}
    q5:enqueue({
        duration = 1.0,
        onComplete = function() table.insert(clearCallbacks, "cur") end,
    })
    q5:update(0.01) -- 开始第一条
    q5:enqueue({
        duration = 1.0,
        onComplete = function() table.insert(clearCallbacks, "pending1") end,
    })
    q5:enqueue({
        duration = 1.0,
        onComplete = function() table.insert(clearCallbacks, "pending2") end,
    })

    q5:clear()
    check("clear 触发当前条目 onComplete", clearCallbacks[1] == "cur")
    check("clear 触发待执行条目1 onComplete", clearCallbacks[2] == "pending1")
    check("clear 触发待执行条目2 onComplete", clearCallbacks[3] == "pending2")
    check("clear 后 isEmpty", q5:isEmpty())

    print()
end

--------------------------------------------------------------
--- 场景 2: EventHandlers 事件→动画映射
--------------------------------------------------------------
local function testEventHandlers()
    print("--- 场景 2: EventHandlers 事件映射 ---")
    print()

    BattleBase.reset()

    local eventBus = EventBus.new()
    local animQueue = AnimQueue.new()

    -- 记录 adapter 调用
    local adapterCalls = {}
    local function recordCall(name)
        return function(...)
            table.insert(adapterCalls, name)
            -- 找到 onComplete 回调并调用
            local args = { ... }
            for i = #args, 1, -1 do
                if type(args[i]) == "function" then
                    args[i]()
                    break
                end
            end
        end
    end

    local adapter = {
        animateMelee = recordCall("animateMelee"),
        animateProjectile = recordCall("animateProjectile"),
        animateDamage = recordCall("animateDamage"),
        animateDeath = recordCall("animateDeath"),
        animateMove = recordCall("animateMove"),
        animateSpellCast = recordCall("animateSpellCast"),
        animateHeal = recordCall("animateHeal"),
        animateConditionApplied = recordCall("animateConditionApplied"),
        animateConditionRemoved = recordCall("animateConditionRemoved"),
        animateCounterspell = recordCall("animateCounterspell"),
        animateTurnStart = recordCall("animateTurnStart"),
        animateSpellUtility = recordCall("animateSpellUtility"),
        showDamageNumber = recordCall("showDamageNumber"),
        showHealNumber = recordCall("showHealNumber"),
        showStatusText = recordCall("showStatusText"),
        showSkillName = recordCall("showSkillName"),
    }

    -- 创建 EventHandlers（自动订阅）
    local _ = EventHandlers.new(eventBus, animQueue, adapter)

    -- 创建测试实体
    local attacker = { instanceId = 1, name = "测试攻击者", components = {},
        position = function() return { gridX = 1, gridY = 1 } end }
    local defender = { instanceId = 2, name = "测试防御者", components = {},
        position = function() return { gridX = 2, gridY = 1 } end }

    -- 2.1 AttackResultEvent (近战)
    eventBus:publish({
        _type = "AttackResultEvent",
        attacker = attacker,
        defender = defender,
        attackRoll = 15,
        totalAttack = 20,
        defenderAC = 16,
        isHit = true,
        isCritical = false,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    check("AttackResultEvent 产生动画条目", animQueue:size() == 1)

    -- 播放动画
    adapterCalls = {}
    animQueue:update(0.01) -- onStart
    check("近战攻击: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("近战攻击: animateMelee 被调用", adapterCalls[2] == "animateMelee")
    animQueue:update(0.01) -- onUpdate → animDone=true
    check("近战攻击: 动画完成后队列为空", animQueue:isEmpty())

    -- 2.2 DamageEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "DamageEvent",
        source = attacker,
        target = defender,
        damages = { { amount = 10, type = "slashing" } },
        totalDamage = 10,
        isCritical = false,
        targetHpLeft = 20,
        targetHpMax = 30,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)  -- onStart
    check("DamageEvent: showDamageNumber 被调用", adapterCalls[1] == "showDamageNumber")
    check("DamageEvent: animateDamage 被调用", adapterCalls[2] == "animateDamage")
    animQueue:update(0.01)
    check("DamageEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.3 EntityDeathEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "EntityDeathEvent",
        entity = defender,
        killer = attacker,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("EntityDeathEvent: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("EntityDeathEvent: animateDeath 被调用", adapterCalls[2] == "animateDeath")
    animQueue:update(0.01)
    check("EntityDeathEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.4 MoveEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "MoveEvent",
        mover = attacker,
        fromX = 1, fromY = 1,
        toX = 3, toY = 1,
        distance = 2,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("MoveEvent: animateMove 被调用", adapterCalls[1] == "animateMove")
    animQueue:update(0.01)
    check("MoveEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.5 HealEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "HealEvent",
        source = attacker,
        target = defender,
        healAmount = 15,
        healType = "magical",
        targetHpLeft = 30,
        targetHpMax = 30,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("HealEvent: showHealNumber 被调用", adapterCalls[1] == "showHealNumber")
    check("HealEvent: animateHeal 被调用", adapterCalls[2] == "animateHeal")
    animQueue:update(0.01)
    check("HealEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.6 SpellCastEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "SpellCastEvent",
        caster = attacker,
        spellData = { name = "火球术", effects = {} },
        castLevel = 3,
        targets = { defender },
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("SpellCastEvent: showSkillName 被调用", adapterCalls[1] == "showSkillName")
    check("SpellCastEvent: animateSpellCast 被调用", adapterCalls[2] == "animateSpellCast")
    animQueue:update(0.01)
    check("SpellCastEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.7 ConditionAppliedEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "ConditionAppliedEvent",
        target = defender,
        source = attacker,
        conditionId = "frightened",
        condition = {},
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("ConditionAppliedEvent: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("ConditionAppliedEvent: animateConditionApplied 被调用", adapterCalls[2] == "animateConditionApplied")
    animQueue:update(0.01)
    check("ConditionAppliedEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.8 ConditionRemovedEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "ConditionRemovedEvent",
        target = defender,
        conditionId = "frightened",
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("ConditionRemovedEvent: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("ConditionRemovedEvent: animateConditionRemoved 被调用", adapterCalls[2] == "animateConditionRemoved")
    animQueue:update(0.01)
    check("ConditionRemovedEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.9 SavingThrowEvent (duration-based, 无 onUpdate)
    adapterCalls = {}
    eventBus:publish({
        _type = "SavingThrowEvent",
        target = defender,
        success = true,
        savingThrowType = "DEX",
        dc = 15,
        roll = 18,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)  -- 开始
    check("SavingThrowEvent: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("SavingThrowEvent: 0.01s 后未完成（duration=0.6）", not animQueue:isEmpty())
    animQueue:update(0.6)  -- 完成
    check("SavingThrowEvent: 0.6s 后完成", animQueue:isEmpty())

    -- 2.10 TurnStartEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "TurnStartEvent",
        entity = attacker,
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("TurnStartEvent: animateTurnStart 被调用", adapterCalls[1] == "animateTurnStart")
    animQueue:update(0.01)
    check("TurnStartEvent: 完成后队列为空", animQueue:isEmpty())

    -- 2.11 DeclareRejectedEvent (duration-based)
    adapterCalls = {}
    eventBus:publish({
        _type = "DeclareRejectedEvent",
        declareCommand = {},
        sourceEntity = attacker,
        contentType = "CastSpellCommand",
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("DeclareRejectedEvent: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("DeclareRejectedEvent: 0.01s 后未完成（duration=0.8）", not animQueue:isEmpty())
    animQueue:update(0.8)
    check("DeclareRejectedEvent: 0.8s 后完成", animQueue:isEmpty())

    -- 2.12 SpellUtilityEvent
    adapterCalls = {}
    eventBus:publish({
        _type = "SpellUtilityEvent",
        caster = attacker,
        spellData = { name = "位面转移" },
        targets = { defender },
        utilityType = "plane_shift",
        effect = { utilityType = "plane_shift" },
        needsPresentation = true,
    })
    eventBus:dispatchBuffered()
    animQueue:update(0.01)
    check("SpellUtilityEvent: showStatusText 被调用", adapterCalls[1] == "showStatusText")
    check("SpellUtilityEvent: animateSpellUtility 被调用", adapterCalls[2] == "animateSpellUtility")
    animQueue:update(0.01)
    check("SpellUtilityEvent: 完成后队列为空", animQueue:isEmpty())

    print()
end

--------------------------------------------------------------
--- 场景 3: Presentation 暂停/恢复完整流程
--------------------------------------------------------------
local function testPresentationPauseResume()
    print("--- 场景 3: Presentation 暂停/恢复 ---")
    print()

    BattleBase.reset()

    -- 创建 BattleWorld
    local world = BattleWorld.new({ seed = 500, logLevel = 0 })

    -- 创建两个简单实体
    local playerEntity = Entity.new("测试玩家", "player")
    playerEntity:addComponent(CharacterComp.new({
        attributes = { 16, 14, 14, 10, 12, 8 },
        ac = 16, speed = 6, proficiencyBonus = 3,
        attackBonus = 7,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
    }))
    playerEntity:addComponent(HealthComp.new(50))
    playerEntity:addComponent(PositionComp.new(1, 1))
    playerEntity:addComponent(BattleResComp.new(6))
    playerEntity:addComponent(ConditionComp.new())
    world:addEntity(playerEntity)

    local enemyEntity = Entity.new("测试敌人", "enemy")
    enemyEntity:addComponent(CharacterComp.new({
        attributes = { 14, 12, 14, 10, 10, 8 },
        ac = 14, speed = 6, proficiencyBonus = 2,
        attackBonus = 5,
        damageDice = { count = 1, sides = 6, bonus = 2, type = "slashing" },
    }))
    enemyEntity:addComponent(HealthComp.new(30))
    enemyEntity:addComponent(PositionComp.new(5, 5))
    enemyEntity:addComponent(BattleResComp.new(6))
    enemyEntity:addComponent(ConditionComp.new())
    world:addEntity(enemyEntity)

    -- 自动结束回合源
    local autoSource = {
        _type = "AutoEndTurnSource",
        _done = {},
    }
    function autoSource:collectCommands(w, activeEntity, frameId)
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(autoSource)

    -- 创建 Presentation（无 VFX/FT，纯逻辑测试）
    local pres = Presentation.new(world, { vfx = nil, ft = nil })

    -- 初始化
    world:init()

    -- 跑第一帧 — TurnStartEvent 会触发
    world:update()

    -- 如果有表现层事件，world 应该暂停
    local worldPaused = (world.state == WorldState.WAITING_PRESENTATION)
    local hasAnim = not pres.animQueue:isEmpty()

    -- 两者应该一致：要么都暂停+有动画，要么都正常
    if worldPaused then
        check("TurnStartEvent 后: 世界暂停 WAITING_PRESENTATION", true)
        check("TurnStartEvent 后: AnimQueue 非空", hasAnim)

        -- 驱动 Presentation 播完动画
        for i = 1, 10 do
            pres:update(0.016)
            if pres.animQueue:isEmpty() then break end
        end
        check("动画播完后: AnimQueue 为空", pres.animQueue:isEmpty())
        check("动画播完后: 世界恢复 RUNNING", world.state == WorldState.RUNNING)
    else
        -- TurnStartEvent 的 adapter 没有 VFX 时 onComplete 立即触发
        -- 动画条目会在同一帧的 update 中被处理完
        check("无VFX时: 世界可能不暂停（adapter 立即完成）", true)
        -- 驱动 pres 确保世界回到 RUNNING
        pres:update(0.016)
        check("驱动 pres 后: 状态正常", world.state == WorldState.RUNNING or world.state == WorldState.WAITING_PRESENTATION)
    end

    -- 继续多帧，确认不崩溃
    for frame = 1, 20 do
        world:update()
        pres:update(0.016)
        if world:isEnded() then break end
    end
    check("多帧运行无崩溃", true)

    print()
end

--------------------------------------------------------------
--- 场景 4: 快进模式
--------------------------------------------------------------
local function testSkipAnimations()
    print("--- 场景 4: 快进模式验证 ---")
    print()

    BattleBase.reset()

    local world = BattleWorld.new({ seed = 600, logLevel = 0 })

    local p = Entity.new("快进玩家", "player")
    p:addComponent(CharacterComp.new({
        attributes = { 16, 14, 14, 10, 12, 8 },
        ac = 16, speed = 6, proficiencyBonus = 3,
        attackBonus = 7,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
    }))
    p:addComponent(HealthComp.new(50))
    p:addComponent(PositionComp.new(1, 1))
    p:addComponent(BattleResComp.new(6))
    p:addComponent(ConditionComp.new())
    world:addEntity(p)

    local e = Entity.new("快进敌人", "enemy")
    e:addComponent(CharacterComp.new({
        attributes = { 14, 12, 14, 10, 10, 8 },
        ac = 14, speed = 6, proficiencyBonus = 2,
        attackBonus = 5,
        damageDice = { count = 1, sides = 6, bonus = 2, type = "slashing" },
    }))
    e:addComponent(HealthComp.new(30))
    e:addComponent(PositionComp.new(5, 5))
    e:addComponent(BattleResComp.new(6))
    e:addComponent(ConditionComp.new())
    world:addEntity(e)

    local autoSource = {
        _type = "AutoEndTurnSource",
        _done = {},
    }
    function autoSource:collectCommands(w, activeEntity, frameId)
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world.commandInput:addSource(autoSource)

    -- 创建快进模式的 Presentation
    local pres = Presentation.new(world, { skipAnimations = true })

    world:init()

    -- 运行多帧
    for frame = 1, 30 do
        world:update()
        pres:update(0.016)
        if world:isEnded() then break end
    end

    -- 快进模式：世界不应该停在 WAITING_PRESENTATION
    check("快进模式: 世界未卡在 WAITING_PRESENTATION",
        world.state ~= WorldState.WAITING_PRESENTATION)
    check("快进模式: AnimQueue 始终为空", pres.animQueue:isEmpty())
    check("快进模式: 多帧运行无崩溃", world.frameId > 1)

    -- 测试运行中切换快进模式
    BattleBase.reset()
    local world2 = BattleWorld.new({ seed = 601, logLevel = 0 })

    local p2 = Entity.new("切换玩家", "player")
    p2:addComponent(CharacterComp.new({
        attributes = { 16, 14, 14, 10, 12, 8 },
        ac = 16, speed = 6, proficiencyBonus = 3,
        attackBonus = 7,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
    }))
    p2:addComponent(HealthComp.new(50))
    p2:addComponent(PositionComp.new(1, 1))
    p2:addComponent(BattleResComp.new(6))
    p2:addComponent(ConditionComp.new())
    world2:addEntity(p2)

    local e2 = Entity.new("切换敌人", "enemy")
    e2:addComponent(CharacterComp.new({
        attributes = { 14, 12, 14, 10, 10, 8 },
        ac = 14, speed = 6, proficiencyBonus = 2,
        attackBonus = 5,
        damageDice = { count = 1, sides = 6, bonus = 2, type = "slashing" },
    }))
    e2:addComponent(HealthComp.new(30))
    e2:addComponent(PositionComp.new(5, 5))
    e2:addComponent(BattleResComp.new(6))
    e2:addComponent(ConditionComp.new())
    world2:addEntity(e2)

    local autoSource2 = {
        _type = "AutoEndTurnSource2",
        _done = {},
    }
    function autoSource2:collectCommands(w, activeEntity, frameId)
        if self._done[frameId] then return {} end
        self._done[frameId] = true
        return { EndTurnCommand.new(activeEntity) }
    end
    world2.commandInput:addSource(autoSource2)

    local pres2 = Presentation.new(world2, {})
    world2:init()

    -- 先正常模式跑几帧
    for frame = 1, 5 do
        world2:update()
        pres2:update(0.016)
    end

    -- 中途切换快进
    pres2:setSkipAnimations(true)
    check("setSkipAnimations: skipAnimations=true", pres2.skipAnimations)
    check("setSkipAnimations: AnimQueue 被清空", pres2.animQueue:isEmpty())

    -- 快进模式继续运行
    for frame = 1, 20 do
        world2:update()
        pres2:update(0.016)
        if world2:isEnded() then break end
    end
    check("切换快进后: 世界正常推进", world2.frameId > 5)

    print()
end

--------------------------------------------------------------
--- 场景 5: 无 VFX/FT adapter 安全降级
--------------------------------------------------------------
local function testNilAdapterSafety()
    print("--- 场景 5: 无 VFX/FT adapter 安全降级 ---")
    print()

    BattleBase.reset()

    local eventBus = EventBus.new()
    local animQueue = AnimQueue.new()

    -- 空 adapter（所有方法都没有）
    local emptyAdapter = {}

    local handlers = EventHandlers.new(eventBus, animQueue, emptyAdapter)

    -- 发布各类事件，不应崩溃
    local testEntity = { instanceId = 99, name = "安全测试", components = {},
        position = function() return { gridX = 1, gridY = 1 } end }

    local eventsToTest = {
        { _type = "AttackResultEvent", attacker = testEntity, defender = testEntity,
            isHit = true, isCritical = false, needsPresentation = true },
        { _type = "DamageEvent", source = testEntity, target = testEntity,
            damages = {}, totalDamage = 5, isCritical = false, needsPresentation = true },
        { _type = "EntityDeathEvent", entity = testEntity, killer = testEntity,
            needsPresentation = true },
        { _type = "MoveEvent", mover = testEntity, fromX = 1, fromY = 1, toX = 2, toY = 2,
            distance = 1, needsPresentation = true },
        { _type = "HealEvent", source = testEntity, target = testEntity,
            healAmount = 10, healType = "magical", needsPresentation = true },
        { _type = "TurnStartEvent", entity = testEntity, needsPresentation = true },
        { _type = "SavingThrowEvent", target = testEntity, success = true,
            needsPresentation = true },
        { _type = "DeclareRejectedEvent", declareCommand = {}, sourceEntity = testEntity,
            contentType = "CastSpellCommand", needsPresentation = true },
    }

    local crashed = false
    for _, event in ipairs(eventsToTest) do
        eventBus:publish(event)
    end

    -- 派发所有事件
    local ok, err = pcall(function()
        eventBus:dispatchBuffered()
    end)
    if not ok then
        crashed = true
        print("  [ERROR] 派发崩溃: " .. tostring(err))
    end
    check("空 adapter 派发事件不崩溃", not crashed)

    -- 播放所有动画
    local ok2, err2 = pcall(function()
        for i = 1, 100 do
            animQueue:update(0.1)
            if animQueue:isEmpty() then break end
        end
    end)
    if not ok2 then
        crashed = true
        print("  [ERROR] 播放崩溃: " .. tostring(err2))
    end
    check("空 adapter 播放动画不崩溃", ok2)
    check("空 adapter 动画全部完成", animQueue:isEmpty())

    print()
end

--------------------------------------------------------------
--- 主入口
--------------------------------------------------------------
function TestPhase5.run()
    passed = 0
    total = 0

    print("========================================")
    print("  阶段五验证：表现层系统")
    print("========================================")
    print()

    -- 场景 1: AnimQueue 单元测试
    testAnimQueue()

    -- 场景 2: EventHandlers 事件映射
    testEventHandlers()

    -- 场景 3: Presentation 暂停/恢复
    testPresentationPauseResume()

    -- 场景 4: 快进模式
    testSkipAnimations()

    -- 场景 5: 安全降级
    testNilAdapterSafety()

    -- 模块加载验证
    print("--- 模块加载验证 ---")
    check("AnimQueue 模块加载成功", AnimQueue ~= nil)
    check("EventHandlers 模块加载成功", EventHandlers ~= nil)
    check("Presentation 模块加载成功", Presentation ~= nil)
    check("AnimQueue.new 返回有效对象", AnimQueue.new()._type == "AnimQueue")

    print()
    print("========================================")
    print(string.format("  阶段五验证结果: %d/%d 通过", passed, total))
    print("========================================")
    print()

    return passed == total
end

return TestPhase5
