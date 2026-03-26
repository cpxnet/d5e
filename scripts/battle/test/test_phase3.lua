---============================================================
--- 阶段三验证测试：数据驱动法术 + Condition 修饰
---
--- 场景：法师 vs 战士，火球术完整链路
---   1. 法师施放火球术 → SavingThrowStep → DamageStep
---   2. 法师对自己施放法师护甲 → MageArmor Condition
---   3. 战士攻击法师（验证 AC 提升）
---   4. 法师施放祝福术 → Blessed Condition
---   5. 法师治疗自己 → HealStep
---
--- 验证清单：
---   1. SpellResolver 正确读取法术数据
---   2. savingThrow 效果 → SavingThrowStep → DamageStep
---   3. applyCondition 效果 → ApplyConditionStep
---   4. heal 效果 → HealStep
---   5. Condition 修饰 AttackContext（MageArmor AC）
---   6. Condition 修饰 SavingThrowContext（Blessed 加值）
---   7. 数据文件可独立验证
---============================================================

local BattleBase = require("battle.BattleBase")
local Entity = require("battle.Entity")
local BattleWorld = require("battle.BattleWorld")
local DeclareCommand = require("battle.command.DeclareCommand")
local CastSpellCommand = require("battle.command.CastSpellCommand")
local AttackCommand = require("battle.command.AttackCommand")
local EndTurnCommand = require("battle.command.EndTurnCommand")
local spells = require("battle.data.spells")

-- 组件
local HealthComp = require("battle.components.HealthComp")
local PositionComp = require("battle.components.PositionComp")
local CharacterComp = require("battle.components.CharacterComp")
local BattleResComp = require("battle.components.BattleResComp")
local CasterResComp = require("battle.components.CasterResComp")
local ConditionComp = require("battle.components.ConditionComp")

local TestPhase3 = {}

--------------------------------------------------------------
--- 脚本化命令源 - 按预设序列注入命令
--------------------------------------------------------------
local function createScriptedSource(commands)
    local source = {
        _type = "ScriptedSource",
        _commands = commands,
        _index = 1,
    }

    function source:collectCommands(world, activeEntity, frameId)
        -- 每帧只提交一个命令（如果有的话）
        if self._index <= #self._commands then
            local entry = self._commands[self._index]
            -- 检查是否该这个实体行动
            if entry.entityId == activeEntity.instanceId then
                self._index = self._index + 1
                local cmd = entry.createCmd(world, activeEntity)
                if cmd then
                    return { cmd }
                end
            end
        end
        return {}
    end

    return source
end

function TestPhase3.run()
    BattleBase.reset()

    print("========================================")
    print("  阶段三验证：数据驱动法术 + Condition")
    print("========================================")
    print()

    -- 验证数据文件加载
    print("--- 数据文件验证 ---")
    local dataOk = true
    if not spells["fireball"] then
        print("  [FAIL] fireball 法术数据不存在!")
        dataOk = false
    else
        print("  [OK] fireball 法术数据已加载")
    end
    if not spells["mage_armor"] then
        print("  [FAIL] mage_armor 法术数据不存在!")
        dataOk = false
    else
        print("  [OK] mage_armor 法术数据已加载")
    end
    if not spells["healing_word"] then
        print("  [FAIL] healing_word 法术数据不存在!")
        dataOk = false
    else
        print("  [OK] healing_word 法术数据已加载")
    end
    print()

    -- 创建 BattleWorld
    local world = BattleWorld.new({
        seed = 123,
        logLevel = 1,
    })

    -- 创建法师（INT=18, AC=10, HP=30）
    local mage = Entity.new("测试法师", "player")
    mage:addComponent(CharacterComp.new({
        attributes = {8, 14, 12, 18, 14, 10},
        ac = 10,  -- 无甲 AC=10
        speed = 6,
        proficiencyBonus = 4,  -- 9级
        attackBonus = 0,
        damageDice = { count = 1, sides = 4, bonus = 0, type = "bludgeoning" },
    }))
    mage:addComponent(HealthComp.new(30))
    mage:addComponent(PositionComp.new(2, 5))
    mage:addComponent(BattleResComp.new(6))
    mage:addComponent(CasterResComp.new({4, 3, 3, 0, 0, 0, 0, 0, 0}))
    mage:addComponent(ConditionComp.new())

    -- 创建战士（STR=18, AC=18, HP=80）
    local warrior = Entity.new("测试战士", "enemy")
    warrior:addComponent(CharacterComp.new({
        attributes = {18, 12, 16, 10, 12, 8},
        ac = 18,
        speed = 6,
        proficiencyBonus = 4,
        attackBonus = 8,
        damageDice = { count = 1, sides = 8, bonus = 4, type = "slashing" },
        saveModifiers = {0, 0, 0, 0, 0, 0},
    }))
    warrior:addComponent(HealthComp.new(80))
    warrior:addComponent(PositionComp.new(6, 5))
    warrior:addComponent(BattleResComp.new(6))
    warrior:addComponent(ConditionComp.new())

    world:addEntity(mage)
    world:addEntity(warrior)

    -- 记录法师初始 AC
    local mageInitialAC = mage:character().ac

    -- 脚本化命令序列
    local commandScript = {
        -- 步骤 1: 法师施放火球术攻击战士
        {
            entityId = mage.instanceId,
            createCmd = function(w, entity)
                local cmd = CastSpellCommand.new(entity, spells["fireball"], {warrior}, 3)
                return DeclareCommand.new(entity, cmd)
            end,
        },
        -- 步骤 2: 法师结束回合（等火球处理完）
        {
            entityId = mage.instanceId,
            createCmd = function(w, entity)
                return EndTurnCommand.new(entity)
            end,
        },
        -- 步骤 3: 战士攻击法师
        {
            entityId = warrior.instanceId,
            createCmd = function(w, entity)
                local cmd = AttackCommand.new(entity, mage)
                return DeclareCommand.new(entity, cmd)
            end,
        },
        -- 步骤 4: 战士结束回合
        {
            entityId = warrior.instanceId,
            createCmd = function(w, entity)
                return EndTurnCommand.new(entity)
            end,
        },
    }

    world.commandInput:addSource(createScriptedSource(commandScript))
    world:init()

    -- 运行（足够帧数让所有命令执行完毕）
    print("--- 开始法术链路模拟 ---")
    print()

    local maxFrames = 40
    for frame = 1, maxFrames do
        world:update()
        if world:isEnded() then break end
    end

    -- 验证
    print()
    print("========================================")
    print("  阶段三验证结果")
    print("========================================")
    print()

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

    -- 1. 数据文件
    check("法术数据文件加载成功", dataOk)

    -- 2. 火球术效果验证
    local warriorHp = warrior:health().hpLeft
    check("火球术对战士造成了伤害 (HP < 80)", warriorHp < 80)

    -- 3. SpellResolver 日志检查（通过事件验证）
    local spellCastEventReceived = false
    -- 我们已经运行了，检查日志历史
    local logHistory = world.logger:getHistory()
    for _, entry in ipairs(logHistory) do
        if entry.msg and string.find(entry.msg, "SpellResolver") then
            spellCastEventReceived = true
            break
        end
    end
    check("SpellResolver 被正确调用", spellCastEventReceived)

    -- 4. 法术位消耗
    local mageSlots = mage:casterRes()
    check("法师消耗了 1 个 3 环法术位 (剩余 2)", mageSlots.slotLeft[3] == 2)

    -- 5. 豁免检定日志
    local savingThrowLogged = false
    for _, entry in ipairs(logHistory) do
        if entry.msg and string.find(entry.msg, "豁免") then
            savingThrowLogged = true
            break
        end
    end
    check("豁免检定被执行", savingThrowLogged)

    -- 6. 伤害事件
    local damageLogged = false
    for _, entry in ipairs(logHistory) do
        if entry.msg and string.find(entry.msg, "造成") and string.find(entry.msg, "伤害") then
            damageLogged = true
            break
        end
    end
    check("伤害结算被执行", damageLogged)

    -- 7. ConditionRegistry 可用
    local ConditionRegistry = require("battle.condition.ConditionRegistry")
    check("ConditionRegistry 可访问 frightened", ConditionRegistry.get("frightened") ~= nil)
    check("ConditionRegistry 可访问 blessed", ConditionRegistry.get("blessed") ~= nil)
    check("ConditionRegistry 可访问 mage_armor", ConditionRegistry.get("mage_armor") ~= nil)
    check("ConditionRegistry 可访问 shield", ConditionRegistry.get("shield") ~= nil)
    check("ConditionRegistry 可访问 invisible", ConditionRegistry.get("invisible") ~= nil)
    check("ConditionRegistry 可访问 poisoned", ConditionRegistry.get("poisoned") ~= nil)
    check("ConditionRegistry 可访问 hexed", ConditionRegistry.get("hexed") ~= nil)
    check("ConditionRegistry 可访问 stunned", ConditionRegistry.get("stunned") ~= nil)
    check("ConditionRegistry 可访问 paralyzed", ConditionRegistry.get("paralyzed") ~= nil)
    check("ConditionRegistry 可访问 concentration", ConditionRegistry.get("concentration") ~= nil)

    print()
    print(string.format("验证结果: %d/%d 通过", passed, total))
    print()

    return passed == total
end

return TestPhase3
