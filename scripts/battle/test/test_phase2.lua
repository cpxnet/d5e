---============================================================
--- 阶段二验证测试：反制链 + DeclareCommand 两阶段提交
---
--- 场景：
---   法师 A 施放火球术
---   法师 B 法术反制 A 的火球
---   法师 A 法术反制 B 的反制
---
--- 预期时序（简化）：
---   F1: A 提交 DeclareCommand(fireball)
---   F2: fireball declare → PENDING, 广播 DeclareEvent
---       B 订阅到事件 → 提交 DeclareCommand(CounterSpell(A))
---   F3: B counter declare → PENDING
---       A 订阅到事件 → 提交 DeclareCommand(CounterSpell(B))
---       adjudicate: fireball 有 counter 正在 declaring → 等待
---   F4: A counter declare → PENDING
---       adjudicate: B counter 有 A的counter 指向它 → 等待
---                   A counter 无人反制 → APPROVED
---   F5: A counter execute → B counter REJECTED
---       adjudicate: fireball 不再有 declaring counter → APPROVED
---   F6: fireball execute → SpellResolver.resolve 调用
---
--- 验证清单：
--- 1. DeclareCommand 状态流转正确
--- 2. 反制链多层嵌套解析
--- 3. AdjudicationPhase 正确裁决
--- 4. 反制消耗反应和法术位
--- 5. 被反制的声明不执行内容
---============================================================

local BattleBase = require("battle.BattleBase")
local Entity = require("battle.Entity")
local BattleWorld = require("battle.BattleWorld")
local DeclareCommand = require("battle.command.DeclareCommand")
local CastSpellCommand = require("battle.command.CastSpellCommand")
local CounterSpellCommand = require("battle.command.counter.CounterSpellCommand")

-- 组件
local HealthComp = require("battle.components.HealthComp")
local PositionComp = require("battle.components.PositionComp")
local CharacterComp = require("battle.components.CharacterComp")
local BattleResComp = require("battle.components.BattleResComp")
local CasterResComp = require("battle.components.CasterResComp")
local ConditionComp = require("battle.components.ConditionComp")

local TestPhase2 = {}

---============================================================
--- 反制链测试命令源
--- 使用帧调度精确控制命令注入：
---   Frame 1: 法师A 提交 fireball declare
---   EventBus 订阅: 法师B 看到 fireball → 提交 counter declare
---   EventBus 订阅: 法师A 看到 counter → 提交 counter-counter declare
---============================================================
local function createCounterChainSource(mageA, mageB, tracker)
    local source = {
        _type = "CounterChainSource",
        _submitted = false,
        _mageA = mageA,
        _mageB = mageB,
        _tracker = tracker,
    }

    function source:collectCommands(world, activeEntity, frameId)
        -- 仅第一帧由法师A提交 fireball
        if not self._submitted and activeEntity.instanceId == self._mageA.instanceId then
            self._submitted = true

            -- 法术数据：火球术（3环）
            local fireballData = {
                name = "火球术",
                level = 3,
                castTime = "action",
                effects = {},  -- 阶段二占位
            }

            local castCmd = CastSpellCommand.new(self._mageA, fireballData, {self._mageB}, 3)
            local declA = DeclareCommand.new(self._mageA, castCmd)
            self._tracker.fireballDecl = declA
            self._tracker.log("F" .. frameId .. ": 法师A 提交 fireball declare (id=" .. declA.instanceId .. ")")

            return { declA }
        end
        return {}
    end

    return source
end

function TestPhase2.run()
    -- 重置全局 ID
    BattleBase.reset()

    print("========================================")
    print("  阶段二验证：反制链测试")
    print("========================================")
    print()

    -- 跟踪器：记录关键状态用于验证
    local tracker = {
        fireballDecl = nil,
        counterBDecl = nil,
        counterADecl = nil,
        logs = {},
        fireballResolved = false,
        bCounterRejected = false,
    }
    function tracker.log(msg)
        table.insert(tracker.logs, msg)
        print("  [TRACE] " .. msg)
    end

    -- 创建 BattleWorld
    local world = BattleWorld.new({
        seed = 42,
        logLevel = 1,  -- DEBUG
    })

    -- 创建法师 A（玩家方，INT=18，3环法术位x2，反应可用）
    local mageA = Entity.new("法师A", "player")
    mageA:addComponent(CharacterComp.new({
        attributes = {8, 14, 12, 18, 14, 10},
        ac = 12,
        speed = 6,
        proficiencyBonus = 3,
        attackBonus = 0,
        damageDice = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    }))
    mageA:addComponent(HealthComp.new(30))
    mageA:addComponent(PositionComp.new(2, 5))
    mageA:addComponent(BattleResComp.new(6))
    mageA:addComponent(CasterResComp.new({0, 0, 2, 0, 0, 0, 0, 0, 0}))  -- 3环x2
    mageA:addComponent(ConditionComp.new())

    -- 创建法师 B（敌方，INT=16，3环法术位x2，反应可用）
    local mageB = Entity.new("法师B", "enemy")
    mageB:addComponent(CharacterComp.new({
        attributes = {8, 14, 12, 16, 14, 10},
        ac = 12,
        speed = 6,
        proficiencyBonus = 3,
        attackBonus = 0,
        damageDice = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    }))
    mageB:addComponent(HealthComp.new(30))
    mageB:addComponent(PositionComp.new(6, 5))
    mageB:addComponent(BattleResComp.new(6))
    mageB:addComponent(CasterResComp.new({0, 0, 2, 0, 0, 0, 0, 0, 0}))  -- 3环x2
    mageB:addComponent(ConditionComp.new())

    -- 添加实体
    world:addEntity(mageA)
    world:addEntity(mageB)

    -- 添加命令源（只负责首帧提交 fireball）
    world.commandInput:addSource(createCounterChainSource(mageA, mageB, tracker))

    -- 订阅 DeclareEvent：法师B 看到法师A 的 fireball → 反制
    world.eventBus:subscribe("DeclareEvent", function(event, w)
        local decl = event.declareCommand
        -- 法师B 反制法师A 的火球
        if decl.sourceEntity.instanceId == mageA.instanceId
            and decl.content._type == "CastSpellCommand"
            and tracker.counterBDecl == nil then

            local counterCmd = CounterSpellCommand.new(mageB, decl, 3)
            local counterDecl = DeclareCommand.new(mageB, counterCmd)
            tracker.counterBDecl = counterDecl
            tracker.log("法师B 提交 CounterSpell declare 反制 fireball (id=" .. counterDecl.instanceId .. ")")
            w.commandSystem:enqueue(counterDecl)
        end

        -- 法师A 反制法师B 的反制
        if decl.sourceEntity.instanceId == mageB.instanceId
            and decl.content._type == "CounterSpellCommand"
            and tracker.counterADecl == nil then

            local counterCmd = CounterSpellCommand.new(mageA, decl, 3)
            local counterDecl = DeclareCommand.new(mageA, counterCmd)
            tracker.counterADecl = counterDecl
            tracker.log("法师A 提交 CounterSpell declare 反制 B的反制 (id=" .. counterDecl.instanceId .. ")")
            w.commandSystem:enqueue(counterDecl)
        end
    end)

    -- 订阅 DeclareRejectedEvent：追踪反制结果
    world.eventBus:subscribe("DeclareRejectedEvent", function(event, w)
        local decl = event.declareCommand
        tracker.log("REJECTED: " .. decl.sourceEntity.name .. " 的 " .. decl.content._type)
        if decl == tracker.counterBDecl then
            tracker.bCounterRejected = true
        end
    end)

    -- 初始化战斗
    world:init()

    -- 逐帧运行（最多 20 帧足够跑完反制链）
    print()
    print("--- 开始反制链模拟 ---")
    print()

    local maxFrames = 20
    local fireballApprovedFrame = nil
    local counterAApprovedFrame = nil

    for frame = 1, maxFrames do
        world:update()

        -- 追踪状态
        if tracker.fireballDecl then
            local state = tracker.fireballDecl.state
            if state == "approved" and not fireballApprovedFrame then
                fireballApprovedFrame = frame
                tracker.log("F" .. frame .. ": fireball APPROVED")
                tracker.fireballResolved = true
            end
        end
        if tracker.counterADecl then
            local state = tracker.counterADecl.state
            if state == "approved" and not counterAApprovedFrame then
                counterAApprovedFrame = frame
                tracker.log("F" .. frame .. ": 法师A 的 counter APPROVED")
            end
        end

        -- 如果 fireball 已经被批准并执行（状态变化全完成后），停止
        if tracker.fireballResolved and fireballApprovedFrame and frame > fireballApprovedFrame + 1 then
            break
        end
    end

    -- 输出结果
    print()
    print("========================================")
    print("  反制链验证结果")
    print("========================================")
    print()

    -- 时序日志
    print("--- 事件时序 ---")
    for _, msg in ipairs(tracker.logs) do
        print("  " .. msg)
    end
    print()

    -- 验证检查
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

    -- 1. DeclareCommand 创建成功
    check("fireball DeclareCommand 已创建", tracker.fireballDecl ~= nil)
    check("B 的 counter DeclareCommand 已创建", tracker.counterBDecl ~= nil)
    check("A 的 counter-counter DeclareCommand 已创建", tracker.counterADecl ~= nil)

    -- 2. 状态最终正确
    if tracker.counterADecl then
        check("A 的 counter 最终 APPROVED", tracker.counterADecl.state == "approved")
    end
    if tracker.counterBDecl then
        check("B 的 counter 最终 REJECTED", tracker.counterBDecl.state == "rejected")
    end
    if tracker.fireballDecl then
        check("fireball 最终 APPROVED", tracker.fireballDecl.state == "approved")
    end

    -- 3. 反制链解析顺序正确
    if counterAApprovedFrame and fireballApprovedFrame then
        check("A 的 counter 先于 fireball 被批准",
            counterAApprovedFrame < fireballApprovedFrame)
    else
        check("A 的 counter 先于 fireball 被批准", false)
    end

    -- 4. 被反制事件触发
    check("B 的 counter 被 REJECTED 事件触发", tracker.bCounterRejected)

    -- 5. 资源消耗验证
    -- 注意：DeclareCommand REJECTED 时 content:execute() 不被调用，
    -- 所以法师B 的 CounterSpellCommand 资源消耗不会执行。
    local aRes = mageA:casterRes()
    local bRes = mageB:casterRes()
    if aRes and bRes then
        -- 法师A: 消耗 1 个 3 环位（fireball） + 1 个 3 环位（counter）= 2 个
        check("法师A 消耗了 2 个 3 环法术位 (剩余 0)",
            aRes.slotLeft[3] == 0)
        -- 法师B: 反制被 REJECTED，content:execute() 未调用，法术位未消耗
        check("法师B 未消耗 3 环法术位 (被反制, 剩余 2)",
            bRes.slotLeft[3] == 2)
    end

    -- 6. 反应消耗验证
    local aActionRes = mageA:battleRes()
    local bActionRes = mageB:battleRes()
    if aActionRes and bActionRes then
        -- 法师A: 消耗 action（fireball） + reaction（counter）
        check("法师A 消耗了 action (剩余 0)", aActionRes.actionLeft == 0)
        check("法师A 消耗了 reaction (剩余 0)", aActionRes.reactionLeft == 0)
        -- 法师B: 反制被 REJECTED，reaction 未消耗
        check("法师B 未消耗 reaction (被反制, 剩余 1)", bActionRes.reactionLeft == 1)
    end

    print()
    print(string.format("验证结果: %d/%d 通过", passed, total))
    print()

    return passed == total
end

return TestPhase2
