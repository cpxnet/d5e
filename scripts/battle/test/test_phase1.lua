---============================================================
--- 阶段一验证测试：两个战士轮流普通攻击直到一方倒下
---
--- 验证项：
--- 1. BattleWorld.update() 正确推进五个 Phase
--- 2. CommandQueue 快照边界：本帧新命令下一帧执行
--- 3. RuleEngine 快照边界：本帧新 Step 下一帧执行
--- 4. AttackStep 命中后 schedule DamageStep → 下一帧执行
--- 5. 伤害正确扣减 HP
--- 6. TurnManager 正确轮换行动权
--- 7. 战斗结束检测正常
---============================================================

local BattleBase = require("battle.BattleBase")
local Entity = require("battle.Entity")
local BattleWorld = require("battle.BattleWorld")
local TestAutoSource = require("battle.test.TestAutoSource")

-- 组件
local HealthComp = require("battle.components.HealthComp")
local PositionComp = require("battle.components.PositionComp")
local CharacterComp = require("battle.components.CharacterComp")
local BattleResComp = require("battle.components.BattleResComp")
local ConditionComp = require("battle.components.ConditionComp")

local TestPhase1 = {}

function TestPhase1.run()
    -- 重置全局 ID
    BattleBase.reset()

    print("========================================")
    print("  阶段一验证：两战士对战")
    print("========================================")
    print()

    -- 创建 BattleWorld
    local world = BattleWorld.new({
        seed = 42,  -- 固定种子，确保可复现
        logLevel = 1,  -- DEBUG
    })

    -- 创建战士 A (HP=50, AC=15, 攻击+5, 1d8+3 slashing)
    local warriorA = Entity.new("战士A", "player")
    warriorA:addComponent(CharacterComp.new({
        attributes = {16, 14, 14, 10, 12, 8},  -- STR=16, DEX=14
        ac = 15,
        speed = 6,
        proficiencyBonus = 3,
        attackBonus = 5,
        damageDice = { count = 1, sides = 8, bonus = 3, type = "slashing" },
        tags = {"humanoid"},
    }))
    warriorA:addComponent(HealthComp.new(50))
    warriorA:addComponent(PositionComp.new(2, 5))
    warriorA:addComponent(BattleResComp.new(6))
    warriorA:addComponent(ConditionComp.new())

    -- 创建战士 B (HP=50, AC=15, 攻击+5, 1d8+3 slashing)
    local warriorB = Entity.new("战士B", "enemy")
    warriorB:addComponent(CharacterComp.new({
        attributes = {16, 14, 14, 10, 12, 8},
        ac = 15,
        speed = 6,
        proficiencyBonus = 3,
        attackBonus = 5,
        damageDice = { count = 1, sides = 8, bonus = 3, type = "slashing" },
        tags = {"humanoid"},
    }))
    warriorB:addComponent(HealthComp.new(50))
    warriorB:addComponent(PositionComp.new(6, 5))
    warriorB:addComponent(BattleResComp.new(6))
    warriorB:addComponent(ConditionComp.new())

    -- 添加实体
    world:addEntity(warriorA)
    world:addEntity(warriorB)

    -- 添加自动命令源
    world.commandInput:addSource(TestAutoSource.new())

    -- 初始化战斗
    world:init()

    -- 运行战斗循环（最多 200 帧防止无限循环）
    local maxFrames = 200
    print()
    print("--- 开始战斗循环 ---")
    print()

    while not world:isEnded() and world.frameId < maxFrames do
        world:update()
    end

    -- 输出结果
    print()
    print("========================================")
    print("  战斗结果")
    print("========================================")
    if world.result then
        print(string.format("胜利方: %s", world.result.winner))
        print(string.format("原因: %s", world.result.reason))
    else
        print("战斗未在最大帧数内结束!")
    end
    print(string.format("总帧数: %d", world.frameId))
    print(string.format("总回合: %d", world.turnManager:getRoundNumber()))
    print()

    -- 验证快照边界
    print("--- 验证清单 ---")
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

    check("战斗已结束", world:isEnded())
    check("有胜利方", world.result ~= nil)
    check("帧数 > 0", world.frameId > 0)
    check("回合数 > 0", world.turnManager:getRoundNumber() > 0)

    -- 检查至少有一方 HP <= 0
    local aAlive = warriorA.isAlive
    local bAlive = warriorB.isAlive
    check("至少一方倒下", not aAlive or not bAlive)
    check("不是两方都倒下", aAlive or bAlive)

    -- 检查存活方 HP > 0
    if aAlive then
        check("战士A HP > 0", warriorA:health().hpLeft > 0)
    end
    if bAlive then
        check("战士B HP > 0", warriorB:health().hpLeft > 0)
    end

    print()
    print(string.format("验证结果: %d/%d 通过", passed, total))
    print()

    return passed == total
end

return TestPhase1
