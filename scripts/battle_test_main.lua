---============================================================
--- battle_test_main.lua - 战斗系统验证入口
--- 独立于现有鬼婆遭遇战，纯逻辑层测试
---============================================================

local TestPhase1 = require("battle.test.test_phase1")
local TestPhase2 = require("battle.test.test_phase2")
local TestPhase3 = require("battle.test.test_phase3")
local TestPhase4 = require("battle.test.test_phase4")
local TestPhase5 = require("battle.test.test_phase5")
local TestPhase6 = require("battle.test.test_phase6")
local TestGoblinEncounter = require("battle.test.test_goblin_encounter")
local TestOpportunityAttack = require("battle.test.test_opportunity_attack")

function Start()
    local allPassed = true

    -- 运行阶段一验证测试
    local p1 = TestPhase1.run()
    if p1 then
        print(">>> 阶段一验证全部通过!")
    else
        print(">>> 阶段一验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行阶段二验证测试
    local p2 = TestPhase2.run()
    if p2 then
        print(">>> 阶段二验证全部通过!")
    else
        print(">>> 阶段二验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行阶段三验证测试
    local p3 = TestPhase3.run()
    if p3 then
        print(">>> 阶段三验证全部通过!")
    else
        print(">>> 阶段三验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行阶段四验证测试
    local p4 = TestPhase4.run()
    if p4 then
        print(">>> 阶段四验证全部通过!")
    else
        print(">>> 阶段四验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行阶段五验证测试
    local p5 = TestPhase5.run()
    if p5 then
        print(">>> 阶段五验证全部通过!")
    else
        print(">>> 阶段五验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行阶段六验证测试
    local p6 = TestPhase6.run()
    if p6 then
        print(">>> 阶段六验证全部通过!")
    else
        print(">>> 阶段六验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行地精遭遇战验证测试
    local pg = TestGoblinEncounter.run()
    if pg then
        print(">>> 地精遭遇战验证全部通过!")
    else
        print(">>> 地精遭遇战验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    print()

    -- 运行借机攻击验证测试
    local pAoO = TestOpportunityAttack.run()
    if pAoO then
        print(">>> 借机攻击验证全部通过!")
    else
        print(">>> 借机攻击验证存在失败项!")
        allPassed = false
    end

    print()
    print("================================================")
    if allPassed then
        print(">>> 所有阶段验证通过!")
    else
        print(">>> 存在失败的验证项，请检查!")
    end
end

function Stop()
end
