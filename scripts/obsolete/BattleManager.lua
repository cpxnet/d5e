-- ============================================================================
-- BattleManager.lua — 战斗管理器 (Level 9 鬼婆集会版)
-- 核心状态机 + 集会纽带 + 基础 AI + 多级法术位
-- ============================================================================

local DnD = require("DnDRules")
local Grid = require("BattleGrid")
local VFX = require("BattleVFX")
local RS = require("ReactionSystem")
local SE = require("StatusEffects")
local FT = require("FloatingText")
local AoEShapes = require("battle.AoEShapes")

local BM = {}

-- ============================================================================
-- 状态常量
-- ============================================================================
BM.STATE = {
    INIT            = "init",
    ROLL_INITIATIVE = "roll_initiative",
    TURN_START      = "turn_start",
    SELECT_ACTION   = "select_action",
    MOVE            = "move",
    CHOOSE_WEAPON   = "choose_weapon",
    CHOOSE_SPELL    = "choose_spell",
    CHOOSE_SPELL_LEVEL = "choose_spell_level", -- 选择法术位等级
    CHOOSE_TARGET   = "choose_target",
    CHOOSE_AOE_TARGET = "choose_aoe_target",   -- AoE 目标格
    CHOOSE_MULTI_TARGET = "choose_multi_target", -- 多目标选择
    AWAITING_REACTION = "awaiting_reaction",   -- 等待法术反制链 (Batch B)
    RESOLVE         = "resolve",
    ANIMATING       = "animating",
    TURN_END        = "turn_end",
    ENEMY_THINKING  = "enemy_thinking",
    VICTORY         = "victory",
    DEFEAT          = "defeat",
}

-- ============================================================================
-- 核心数据
-- ============================================================================
BM.state = BM.STATE.INIT
BM.characters = {}
BM.turnOrder = {}
BM.currentTurnIndex = 0
BM.currentCharacter = nil
BM.roundNumber = 0
BM.combatLog = {}
BM.reachableTiles = {}
BM.selectedWeapon = nil
BM.selectedSpell = nil
BM.selectedSpellType = nil  -- "cantrip" | "spell" | "coven"
BM.selectedCastLevel = nil  -- 选择的施法等级
BM.offhandWeapon = nil      -- 双持副手武器
BM.attackRange = 0

-- 多目标选择
BM.selectedTargets = {}         -- 已选目标列表
BM.maxTargetCount = 0           -- 需要选择的目标数
BM.allowDuplicateTargets = false -- 是否允许重复选择同一目标

-- 动画
BM.stateAfterAnim = nil

-- AI
BM.aiTimer = 0
BM.aiDelay = 0.8
BM.aiActions = {}
BM.aiActionIndex = 0
BM.aiWaitingForAnim = false

-- 集会系统
BM.hags = {}           -- 鬼婆引用列表
BM.covenActive = false
BM.covenSlots = nil    -- 共享集会法术位

-- 祭坛计时
BM.altarPulseRound = 3  -- 每3回合触发

-- UI 回调
BM.onStateChange = nil
BM.onCombatLog = nil
BM.onCharacterUpdate = nil
BM.onTurnOrderUpdate = nil
BM.onCovenStatusChange = nil  -- function(active, slots)
BM.onCameraCenter = nil       -- function(character) — 请求相机居中到某角色
BM.onReactionChain = nil      -- function(chain, phase) — 法术反制链 UI 通知

-- ============================================================================
-- 初始化
-- ============================================================================

---初始化战斗
---@param playerChars table 玩家角色列表
---@param enemyChars table 敌方角色列表
---@param specialRules table|nil 特殊规则
---@param waveOpts table|nil { pendingWaves, spawnCallback }
function BM.Init(playerChars, enemyChars, specialRules, waveOpts)
    BM.characters = {}
    BM.combatLog = {}
    BM.roundNumber = 0
    BM.hags = {}

    -- 波次系统
    BM.pendingWaves = (waveOpts and waveOpts.pendingWaves) or {}
    BM.spawnCallback = (waveOpts and waveOpts.spawnCallback) or nil

    for _, c in ipairs(playerChars) do
        if c.alive == nil then c.alive = true end
        table.insert(BM.characters, c)
    end
    for _, c in ipairs(enemyChars) do
        if c.alive == nil then c.alive = true end
        table.insert(BM.characters, c)
        if c.isHag then
            table.insert(BM.hags, c)
        end
    end

    -- 初始化集会法术位
    BM.covenSlots = DnD.CreateCovenSlots()
    BM.covenActive = false

    -- 处理遭遇战特殊规则
    BM.surprise = nil  -- 突袭: "player"=玩家突袭敌人, "enemy"=敌人突袭玩家
    if specialRules then
        if specialRules.altarPulseRound then
            BM.altarPulseRound = specialRules.altarPulseRound
        end
        if specialRules.covenActive ~= nil then
            BM.covenActive = specialRules.covenActive
        end
        if specialRules.surprise then
            BM.surprise = specialRules.surprise  -- "player" or "enemy"
        end
    end

    -- 放置初始位置 (优先使用角色数据中的 startX/startY)
    for _, c in ipairs(playerChars) do
        local x = c.startX or 5
        local y = c.startY or 2
        Grid.PlaceUnit(c, x, y)
    end
    for _, c in ipairs(enemyChars) do
        local x = c.startX or 5
        local y = c.startY or 12
        Grid.PlaceUnit(c, x, y)
    end

    BM.UpdateCovenStatus()

    -- 初始化 RS/SE 回调
    RS.onLog = function(msg) BM.Log(msg) end
    RS.onCharacterUpdate = function(c)
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
    end
    RS.getCovenActive = function() return BM.covenActive end
    RS.getCovenSlots = function() return BM.covenSlots end
    RS.onChainStart = function(chain)
        BM.SetState(BM.STATE.AWAITING_REACTION)
        if BM.onReactionChain then BM.onReactionChain(chain, "start") end
    end
    RS.onChainUpdate = function(chain)
        if BM.onReactionChain then BM.onReactionChain(chain, "update") end
    end
    RS.onChainEnd = function(originalCountered)
        -- 先发送 "result" 阶段, 让 UI 显示结果 (链数据此时尚未清空)
        local chain = RS.GetChain()
        if BM.onReactionChain and chain then
            BM.onReactionChain(chain, "result", { originalCountered = originalCountered })
        end
        -- 延迟2秒后关闭 Modal
        BM._reactionCloseTimer = 2.0
    end

    SE.onLog = function(msg) BM.Log(msg) end
    SE.onCharacterUpdate = function(c)
        -- 隐身/以太化状态被移除时恢复可见
        if c._needsVisibilityRestore then
            c._needsVisibilityRestore = nil
            VFX.SetCharacterAlpha(c, 1.0)
            c._currentAlpha = 1.0
            BM.Log(c.name .. " 恢复可见!")
        end
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
    end

    BM.SetState(BM.STATE.ROLL_INITIATIVE)
    BM.Log("=== 鬼婆集会遭遇战开始! ===")
    BM.Log("三位冒险者面对鬼婆集会的黑暗仪式...")
    print("[BM] 战斗初始化完成, 角色数: " .. #BM.characters)
end

-- ============================================================================
-- 状态管理
-- ============================================================================

function BM.SetState(newState, data)
    local oldState = BM.state
    BM.state = newState
    print("[BM] 状态: " .. oldState .. " -> " .. newState)
    if BM.onStateChange then
        BM.onStateChange(newState, data)
    end
end

function BM.Log(msg)
    table.insert(BM.combatLog, msg)
    print("[战斗] " .. msg)
    if BM.onCombatLog then
        BM.onCombatLog(msg)
    end
end

function BM.EnterAnimating(afterState)
    BM.stateAfterAnim = afterState
    BM.SetState(BM.STATE.ANIMATING)
end

-- ============================================================================
-- 集会纽带
-- ============================================================================

function BM.UpdateCovenStatus()
    local wasActive = BM.covenActive
    BM.covenActive = DnD.CheckCovenBond(BM.hags, 6)

    if wasActive and not BM.covenActive then
        BM.Log("!! 集会纽带断裂! 鬼婆失去共享施法能力! !!")
    elseif not wasActive and BM.covenActive then
        BM.Log("集会纽带建立! 鬼婆共享施法能力已激活")
    end

    if BM.onCovenStatusChange then
        BM.onCovenStatusChange(BM.covenActive, BM.covenSlots)
    end
end

-- ============================================================================
-- 波次刷怪
-- ============================================================================

--- 触发指定回合的所有待刷波次
---@param round number 当前回合数
---@return number 本次刷出的怪物数量
function BM.SpawnPendingWaves(round)
    if not BM.pendingWaves or #BM.pendingWaves == 0 then return 0 end
    if not BM.spawnCallback then return 0 end

    local spawnedCount = 0
    local toRemove = {}

    for i, wave in ipairs(BM.pendingWaves) do
        if wave.spawnRound == round then
            BM.Log(string.format("--- 第 %d 回合增援到达! ---", round))
            for _, p in ipairs(wave.placements) do
                -- 检查目标格子是否被占用，若占用则 BFS 找空格
                local gx, gy = p.x + 1, p.y + 1  -- 0-based → 1-based
                if not Grid.IsPassable(gx, gy) then
                    -- BFS 找最近空格
                    local found = false
                    local dirs = {{0,1},{0,-1},{1,0},{-1,0},{1,1},{1,-1},{-1,1},{-1,-1}}
                    for radius = 1, 5 do
                        for _, d in ipairs(dirs) do
                            local nx, ny = gx + d[1] * radius, gy + d[2] * radius
                            if nx >= 1 and ny >= 1 and nx <= Grid.COLS and ny <= Grid.ROWS and Grid.IsPassable(nx, ny) then
                                gx, gy = nx, ny
                                found = true
                                break
                            end
                        end
                        if found then break end
                    end
                end

                local charData = BM.spawnCallback(p.charId, gx, gy)
                if charData then
                    charData.alive = true
                    table.insert(BM.characters, charData)
                    Grid.PlaceUnit(charData, gx, gy)
                    -- 新怪物加入回合序
                    local initiative = DnD.RollInitiative(charData)
                    charData.initiative = initiative
                    -- 插入到 turnOrder 中合适位置（当前回合之后）
                    local inserted = false
                    for ti = BM.currentTurnIndex + 1, #BM.turnOrder do
                        if initiative > BM.turnOrder[ti].initiative then
                            table.insert(BM.turnOrder, ti, charData)
                            inserted = true
                            break
                        end
                    end
                    if not inserted then
                        table.insert(BM.turnOrder, charData)
                    end
                    if charData.isHag then
                        table.insert(BM.hags, charData)
                    end
                    spawnedCount = spawnedCount + 1
                    BM.Log(string.format("  %s 出现在 (%d,%d)!", charData.name, gx, gy))
                end
            end
            table.insert(toRemove, i)
        end
    end

    -- 移除已触发的波次（倒序移除）
    for i = #toRemove, 1, -1 do
        table.remove(BM.pendingWaves, toRemove[i])
    end

    if spawnedCount > 0 then
        BM.UpdateCovenStatus()
        if BM.onTurnOrderUpdate then
            BM.onTurnOrderUpdate(BM.turnOrder, BM.currentTurnIndex)
        end
    end

    return spawnedCount
end

--- 检查场上是否还有存活敌人
---@return boolean
function BM.HasAliveEnemies()
    for _, c in ipairs(BM.characters) do
        if c.team == "enemy" and (c.alive or c.dying) then
            return true
        end
    end
    return false
end

--- 获取下一个待刷波次的回合数
---@return number|nil
function BM.GetNextWaveRound()
    if not BM.pendingWaves or #BM.pendingWaves == 0 then return nil end
    local minRound = nil
    for _, w in ipairs(BM.pendingWaves) do
        if not minRound or w.spawnRound < minRound then
            minRound = w.spawnRound
        end
    end
    return minRound
end

-- ============================================================================
-- 先攻检定
-- ============================================================================

function BM.RollAllInitiative()
    BM.roundNumber = 1
    BM.Log("--- 第 1 轮 ---")

    -- 突袭提示
    if BM.surprise == "player" then
        BM.Log("*** 突袭! 玩家方突袭敌人, 敌方先攻具有劣势 ***")
    elseif BM.surprise == "enemy" then
        BM.Log("*** 突袭! 敌方突袭玩家, 玩家方先攻具有劣势 ***")
    end

    BM.Log("投先攻骰:")

    for _, c in ipairs(BM.characters) do
        -- PHB5R: 被突袭的一方先攻掷骰具有劣势
        local surprised = false
        if BM.surprise == "player" and c.team == "enemy" then
            surprised = true
        elseif BM.surprise == "enemy" and c.team == "player" then
            surprised = true
        end
        local init, roll = DnD.RollInitiative(c, surprised)
        local suffix = surprised and " [突袭劣势]" or ""
        BM.Log(string.format("  %s: d20=%d + DEX(%+d) = %d%s",
            c.name, roll, c.dexMod, init, suffix))
    end

    BM.turnOrder = {}
    for _, c in ipairs(BM.characters) do
        table.insert(BM.turnOrder, c)
    end
    table.sort(BM.turnOrder, function(a, b)
        if a.initiative ~= b.initiative then
            return a.initiative > b.initiative
        end
        if a.dexMod ~= b.dexMod then
            return a.dexMod > b.dexMod
        end
        -- PHB5R 决胜: 玩家优先于怪物
        local aPlayer = (a.team == "player") and 1 or 0
        local bPlayer = (b.team == "player") and 1 or 0
        return aPlayer > bPlayer
    end)

    BM.Log("回合顺序:")
    for i, c in ipairs(BM.turnOrder) do
        BM.Log(string.format("  %d. %s (先攻 %d)", i, c.name, c.initiative))
    end

    if BM.onTurnOrderUpdate then
        BM.onTurnOrderUpdate(BM.turnOrder, 0)
    end

    BM.currentTurnIndex = 0
    BM.NextTurn()
end

-- ============================================================================
-- 击败角色移除行动序列
-- ============================================================================

---从行动序列中移除已死亡角色，并调整 currentTurnIndex
---@param character table
function BM.RemoveFromTurnOrder(character)
    for i, c in ipairs(BM.turnOrder) do
        if c == character then
            table.remove(BM.turnOrder, i)
            -- 调整当前索引：如果移除的在当前角色之前（或就是当前角色），索引回退
            if i < BM.currentTurnIndex then
                BM.currentTurnIndex = BM.currentTurnIndex - 1
            elseif i == BM.currentTurnIndex then
                -- 当前角色被移除（不太可能在自己回合死，但防御性处理）
                if BM.currentTurnIndex > #BM.turnOrder then
                    BM.currentTurnIndex = #BM.turnOrder
                end
            end
            break
        end
    end
    -- 刷新 UI
    if BM.onTurnOrderUpdate then
        BM.onTurnOrderUpdate(BM.turnOrder, BM.currentTurnIndex)
    end
end

-- ============================================================================
-- 回合流转
-- ============================================================================

function BM.NextTurn()
    Grid.ClearHighlights()

    if #BM.turnOrder == 0 then
        print("[BattleManager] 错误: turnOrder 为空, 无法进行回合流转")
        return
    end

    local startIndex = BM.currentTurnIndex
    local looped = false
    repeat
        BM.currentTurnIndex = BM.currentTurnIndex + 1
        if BM.currentTurnIndex > #BM.turnOrder then
            BM.currentTurnIndex = 1
            BM.roundNumber = BM.roundNumber + 1
            BM.Log("--- 第 " .. BM.roundNumber .. " 轮 ---")

            -- 波次刷怪
            BM.SpawnPendingWaves(BM.roundNumber)

            -- 回合开始时检查集会纽带
            BM.UpdateCovenStatus()

            -- 祭坛脉冲检查
            if BM.roundNumber % BM.altarPulseRound == 0 then
                BM.AltarPulse()
            end
            looped = true
        end
        if BM.currentTurnIndex == startIndex and not looped then break end
    until BM.turnOrder[BM.currentTurnIndex].alive or BM.turnOrder[BM.currentTurnIndex].dying

    BM.currentCharacter = BM.turnOrder[BM.currentTurnIndex]
    if not BM.currentCharacter.alive then return end

    -- 濒死角色: 进行死亡豁免, 不执行正常回合
    if BM.currentCharacter.dying then
        BM.HandleDyingTurn(BM.currentCharacter)
        return
    end

    DnD.StartTurn(BM.currentCharacter)

    -- 状态效果: 回合开始 tick (持续伤害/到期移除等)
    local seLogs = SE.OnTurnStart(BM.currentCharacter, BM.roundNumber)
    for _, msg in ipairs(seLogs) do
        BM.Log(msg)
    end

    -- 检查是否能行动 (放逐/麻痹)
    local canAct, reason = SE.CanAct(BM.currentCharacter)
    if not canAct then
        BM.Log(string.format("%s %s, 跳过回合", BM.currentCharacter.name, reason))
        if BM.onTurnOrderUpdate then
            BM.onTurnOrderUpdate(BM.turnOrder, BM.currentTurnIndex)
        end
        if BM.onCharacterUpdate then
            BM.onCharacterUpdate(BM.currentCharacter)
        end
        -- 回合末豁免
        local endLogs = SE.OnTurnEnd(BM.currentCharacter)
        for _, msg in ipairs(endLogs) do BM.Log(msg) end
        BM.NextTurn()
        return
    end

    -- 回合开始时检查角色是否还活着 (phantasmal_killer 可能在 tick 中致死)
    if not BM.currentCharacter.alive then
        BM.Log(BM.currentCharacter.name .. " 在回合开始时倒下!")
        Grid.RemoveUnit(BM.currentCharacter.gridX, BM.currentCharacter.gridZ)
        if BM.currentCharacter.isHag then BM.UpdateCovenStatus() end
        if BM.onCharacterUpdate then BM.onCharacterUpdate(BM.currentCharacter) end
        if not BM.CheckVictory() then
            BM.NextTurn()
        end
        return
    end

    -- tick 伤害可能使角色进入濒死 (如 phantasmal_killer)
    if BM.currentCharacter.dying then
        BM.Log(BM.currentCharacter.name .. " 因持续伤害倒下, 陷入濒死状态!")
        if BM.onCharacterUpdate then BM.onCharacterUpdate(BM.currentCharacter) end
        BM.NextTurn()
        return
    end

    BM.Log(BM.currentCharacter.name .. " 的回合开始")

    if BM.onTurnOrderUpdate then
        BM.onTurnOrderUpdate(BM.turnOrder, BM.currentTurnIndex)
    end
    if BM.onCharacterUpdate then
        BM.onCharacterUpdate(BM.currentCharacter)
    end

    Grid.ShowSelectedTile(BM.currentCharacter.gridX, BM.currentCharacter.gridZ)

    -- 玩家角色回合开始时, 相机自动居中到该角色
    if BM.currentCharacter.team == "player" then
        if BM.onCameraCenter then
            BM.onCameraCenter(BM.currentCharacter)
        end
        BM.SetState(BM.STATE.SELECT_ACTION)
    else
        BM.StartAITurn()
    end
end

---处理濒死角色的回合 (死亡豁免检定)
---@param character table
function BM.HandleDyingTurn(character)
    BM.Log(character.name .. " 处于濒死状态...")

    if BM.onTurnOrderUpdate then
        BM.onTurnOrderUpdate(BM.turnOrder, BM.currentTurnIndex)
    end

    -- 伤势稳定的角色不需要投骰
    if character.stable then
        BM.Log(character.name .. " 伤势已稳定, 跳过回合")
        if BM.onCharacterUpdate then BM.onCharacterUpdate(character) end
        BM.NextTurn()
        return
    end

    -- 进行死亡豁免检定
    local result = DnD.DeathSavingThrow(character)
    BM.Log(result.log)

    if BM.onCharacterUpdate then BM.onCharacterUpdate(character) end

    if result.result == "dead" then
        -- 死亡: 移除出战斗
        Grid.RemoveUnit(character.gridX, character.gridZ)
        BM.RemoveFromTurnOrder(character)
        if character.node then
            character.node.position = Vector3(character.node.position.x, -10, character.node.position.z)
        end
        if not BM.CheckVictory() then
            BM.NextTurn()
        end
    elseif result.result == "revived" then
        -- nat20复活: 恢复1HP, 可以正常行动
        BM.Log(character.name .. " 恢复了意识!")
        DnD.StartTurn(character)
        BM.Log(character.name .. " 的回合开始")
        if BM.onCharacterUpdate then BM.onCharacterUpdate(character) end
        Grid.ShowSelectedTile(character.gridX, character.gridZ)
        if character.team == "player" then
            if BM.onCameraCenter then BM.onCameraCenter(character) end
            BM.SetState(BM.STATE.SELECT_ACTION)
        else
            BM.StartAITurn()
        end
    else
        -- 成功/失败/稳定: 跳过回合
        BM.NextTurn()
    end
end

-- ============================================================================
-- 祭坛脉冲
-- ============================================================================

function BM.AltarPulse()
    local targets = Grid.GetCharactersOnAltar()
    if #targets == 0 then return end

    BM.Log("!! 诅咒祭坛释放黑蚀脉冲! !!")
    for _, t in ipairs(targets) do
        local dmg = DnD.RollMultiple(2, 6)
        FT.ShowDamage(t, dmg, 0, "黯蚀")
        local result = DnD.ApplyDamage(t, dmg)
        BM.Log(string.format("  %s 受到 %d 点黑蚀伤害!", t.name, dmg))
        if result == "dead" then
            BM.Log("  " .. t.name .. " 被祭坛能量击倒!")
            Grid.RemoveUnit(t.gridX, t.gridZ)
            BM.RemoveFromTurnOrder(t)
            if SE.IsConcentrating(t) then SE.BreakConcentration(t) end
            if t.node then
                t.node.position = Vector3(t.node.position.x, -10, t.node.position.z)
            end
            if t.isHag then BM.UpdateCovenStatus() end
        elseif result == "dying" then
            BM.Log("  " .. t.name .. " 倒下了, 陷入濒死状态!")
            if SE.IsConcentrating(t) then SE.BreakConcentration(t) end
        end
        if BM.onCharacterUpdate then BM.onCharacterUpdate(t) end
    end
end

-- ============================================================================
-- 玩家操作
-- ============================================================================

function BM.SelectAction(action)
    if BM.state ~= BM.STATE.SELECT_ACTION then return end

    local c = BM.currentCharacter
    if not c or c.team ~= "player" then return end

    if action == "move" then
        -- PHB5R 倒地: 起身消耗一半速度
        local effectiveMovement = c.movementLeft
        if c.prone then
            local standCost = math.floor(c.speed / 2)
            effectiveMovement = effectiveMovement - standCost
        end
        if effectiveMovement < 1.0 then
            if c.prone then
                BM.Log(c.name .. " 没有足够移动力起身 (需要" .. math.floor(c.speed / 2) .. "格)")
            else
                BM.Log(c.name .. " 没有剩余移动力")
            end
            return
        end
        BM.reachableTiles = Grid.GetReachableTiles(c.gridX, c.gridZ, effectiveMovement)
        if #BM.reachableTiles == 0 then
            BM.Log(c.name .. " 无处可移动")
            return
        end
        Grid.ShowMovementRange(BM.reachableTiles)
        BM.SetState(BM.STATE.MOVE)

    elseif action == "attack" then
        -- 有行动或有剩余攻击次数（Extra Attack）均可发动武器攻击
        if not c.hasAction and not (c.attacksLeft and c.attacksLeft > 0) then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        BM.SetState(BM.STATE.CHOOSE_WEAPON, {weapons = c.weapons})

    elseif action == "spell" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        BM.SetState(BM.STATE.CHOOSE_SPELL, {
            cantrips = c.cantrips,
            spells = c.spells,
            spellSlots = c.spellSlots,
            pactSlots = c.pactSlots,
        })

    elseif action == "dash" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        c.hasAction = false
        c.movementLeft = c.movementLeft + c.speed
        BM.Log(string.format("%s 使用疾跑! 移动力 +%d, 当前: %d格",
            c.name, c.speed, math.floor(c.movementLeft)))
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    elseif action == "disengage" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        c.hasAction = false
        c.disengaged = true
        BM.Log(c.name .. " 使用撤离! 本回合移动不会引发借机攻击")
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    elseif action == "dodge" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        c.hasAction = false
        c.isDodging = true
        BM.Log(c.name .. " 使用闪避! 对方攻击骰具有劣势, 敏捷豁免具有优势")
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    -- ====== 附赠动作 ======
    elseif action == "offhand_attack" then
        -- 双持副手攻击 (附赠动作或迅切免费)
        local offhands = DnD.GetOffhandWeapons(c)
        if #offhands == 0 then
            BM.Log(c.name .. " 没有可用的副手武器")
            return
        end
        -- 迅切: 不消耗附赠动作
        if not c.nickFreeOffhand then
            if not c.hasBonusAction then
                BM.Log(c.name .. " 已使用附赠动作")
                return
            end
        end
        -- 直接使用第一把副手武器（通常只有一把）
        BM.offhandWeapon = offhands[1]
        BM.attackRange = offhands[1].rangeMax or offhands[1].range
        Grid.ShowAttackRange(c.gridX, c.gridZ, BM.attackRange, "enemy")
        BM.SetState(BM.STATE.CHOOSE_TARGET)

    elseif action == "cunning_dash" then
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用附赠动作")
            return
        end
        c.hasBonusAction = false
        c.movementLeft = c.movementLeft + c.speed
        BM.Log(string.format("%s 使用灵巧疾跑 [附赠]! 移动力 +%d, 当前: %d格",
            c.name, c.speed, math.floor(c.movementLeft)))
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    elseif action == "cunning_disengage" then
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用附赠动作")
            return
        end
        c.hasBonusAction = false
        c.disengaged = true
        BM.Log(c.name .. " 使用灵巧撤离 [附赠]! 本回合移动不会引发借机攻击")
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    elseif action == "bonus_spell" then
        -- 附赠动作法术: 复用法术选择流程
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用附赠动作")
            return
        end
        BM.SetState(BM.STATE.CHOOSE_SPELL, {
            cantrips = {},
            spells = c.spells,
            spellSlots = c.spellSlots,
            pactSlots = c.pactSlots,
            bonusOnly = true,  -- UI 提示: 仅显示附赠动作法术
        })

    elseif action == "cunning_hide" then
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用附赠动作")
            return
        end
        c.hasBonusAction = false
        -- PHB5R: 躲藏 → DC15 敏捷(隐匿)检定, 成功获得隐形
        local dexMod = DnD.GetAbilityModifier(c.dex or 10)
        local stealthProf = (c.skillProficiencies and c.skillProficiencies["stealth"]) and c.profBonus or 0
        local roll = DnD.Roll(1, 20)
        local total = roll + dexMod + stealthProf
        if total >= 15 then
            c.isHidden = true
            c.hideDC = total  -- 被发现的察觉 DC
            BM.Log(string.format("%s 使用灵巧隐匿 [附赠]! 隐匿检定: %d+%d=%d ≥ DC15 → 成功! (隐形)",
                c.name, roll, dexMod + stealthProf, total))
        else
            BM.Log(string.format("%s 使用灵巧隐匿 [附赠]! 隐匿检定: %d+%d=%d < DC15 → 失败",
                c.name, roll, dexMod + stealthProf, total))
        end
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    -- ====== 通用动作: 协助 ======
    elseif action == "help" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        -- 协助: 进入选择目标模式, 选择5尺内友方→给予攻击优势, 或选择敌方→友方下次攻击该敌人有优势
        c.hasAction = false
        -- 简化实现: 选择5尺内一个友方, 该友方下次攻击检定获得优势
        -- 或选择5尺内一个敌方, 友方下次攻击该敌方获得优势
        BM.helpSource = c
        BM.attackRange = 1  -- 5尺触及
        Grid.ShowAttackRange(c.gridX, c.gridZ, 1, "all")
        BM.pendingAction = "help"
        BM.SetState(BM.STATE.CHOOSE_TARGET)

    -- ====== 通用动作: 躲藏 ======
    elseif action == "hide" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        c.hasAction = false
        -- PHB5R: 躲藏 → DC15 敏捷(隐匿)检定, 成功获得隐形
        local dexMod = DnD.GetAbilityModifier(c.dex or 10)
        local stealthProf = (c.skillProficiencies and c.skillProficiencies["stealth"]) and c.profBonus or 0
        local roll = DnD.Roll(1, 20)
        local total = roll + dexMod + stealthProf
        if total >= 15 then
            c.isHidden = true
            c.hideDC = total
            BM.Log(string.format("%s 使用躲藏! 隐匿检定: %d+%d=%d ≥ DC15 → 成功! (隐形)",
                c.name, roll, dexMod + stealthProf, total))
        else
            BM.Log(string.format("%s 使用躲藏! 隐匿检定: %d+%d=%d < DC15 → 失败",
                c.name, roll, dexMod + stealthProf, total))
        end
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        BM.SetState(BM.STATE.SELECT_ACTION)

    -- ====== 职业能力: 使用特性 ======
    elseif action == "use_feature" then
        -- BM.SelectAction 不直接处理, 使用 BM.UseFeature(featureIndex)
        -- 此处仅做 fallback
        BM.Log("请使用 BM.UseFeature() 来激活职业能力")

    elseif action == "endturn" then
        BM.EndTurn()
    end
end

function BM.SelectWeapon(weaponIndex)
    if BM.state ~= BM.STATE.CHOOSE_WEAPON then return end

    local c = BM.currentCharacter
    local weapon = c.weapons[weaponIndex]
    if not weapon then return end

    BM.selectedWeapon = weapon
    BM.selectedSpell = nil
    BM.attackRange = weapon.rangeMax or weapon.range
    Grid.ShowAttackRange(c.gridX, c.gridZ, BM.attackRange, "enemy")
    BM.SetState(BM.STATE.CHOOSE_TARGET)
end

---选择法术
---@param spellType string "cantrip" | "spell"
---@param spellIndex number
function BM.SelectSpell(spellType, spellIndex)
    if BM.state ~= BM.STATE.CHOOSE_SPELL then return end

    local c = BM.currentCharacter
    local spell

    if spellType == "cantrip" then
        spell = c.cantrips[spellIndex]
        if not spell then return end
        BM.selectedSpellType = "cantrip"
        BM.selectedCastLevel = 0
        BM.selectedSpell = spell
        BM.selectedWeapon = nil
        BM.attackRange = spell.range
        BM.ShowSpellTargetRange(c, spell)
        BM.SetState(BM.STATE.CHOOSE_TARGET)
    else
        spell = c.spells[spellIndex]
        if not spell then return end

        -- 反应法术不能主动施放
        if spell.isReaction then
            BM.Log(spell.name .. " 只能作为反应使用")
            return
        end

        local minLevel = spell.level or 1
        if minLevel == 0 then
            -- 随意施放法术 (如鬼婆的魔法飞弹)
            BM.selectedSpellType = "spell"
            BM.selectedCastLevel = 0
            BM.selectedSpell = spell
            BM.selectedWeapon = nil
            BM.attackRange = spell.range
            BM.ShowSpellTargetRange(c, spell)
            BM.SetState(BM.STATE.CHOOSE_TARGET)
            return
        end

        -- 检查可用法术位
        local availableLevels = DnD.GetAvailableSlotLevels(c, minLevel)
        if #availableLevels == 0 then
            BM.Log("没有可用的法术位!")
            return
        end

        if #availableLevels == 1 then
            -- 只有一个可用等级，直接选定
            BM.selectedCastLevel = availableLevels[1]
            BM.selectedSpellType = "spell"
            BM.selectedSpell = spell
            BM.selectedWeapon = nil
            BM.attackRange = spell.range
            BM.ShowSpellTargetRange(c, spell)
            if not BM.TryEnterMultiTargetState(spell) then
                BM.SetState(BM.STATE.CHOOSE_TARGET)
            end
        else
            -- 多个等级可选，进入选位阶段
            BM.selectedSpell = spell
            BM.selectedSpellType = "spell"
            BM.SetState(BM.STATE.CHOOSE_SPELL_LEVEL, {
                spell = spell,
                availableLevels = availableLevels,
            })
        end
    end
end

---选择施法等级
---@param level number
function BM.SelectSpellLevel(level)
    if BM.state ~= BM.STATE.CHOOSE_SPELL_LEVEL then return end

    local c = BM.currentCharacter
    BM.selectedCastLevel = level
    BM.attackRange = BM.selectedSpell.range
    BM.selectedWeapon = nil
    BM.ShowSpellTargetRange(c, BM.selectedSpell)
    if not BM.TryEnterMultiTargetState(BM.selectedSpell) then
        BM.SetState(BM.STATE.CHOOSE_TARGET)
    end
end

---判断法术是否需要多目标选择，并进入对应状态
---@param spell table
---@return boolean true 如果进入了多目标模式
function BM.TryEnterMultiTargetState(spell)
    local mt = spell.maxTargets
    -- 升级法术增加目标数
    if mt and spell.upcastTargets then
        local castLevel = BM.selectedCastLevel or spell.level or 1
        local baseLevel = spell.level or 1
        mt = mt + (castLevel - baseLevel) * (spell.upcastTargets or 0)
    end
    if not mt or mt <= 1 then return false end

    BM.selectedTargets = {}
    BM.maxTargetCount = mt
    -- 魔法飞弹等允许重复选同一目标
    BM.allowDuplicateTargets = spell.allowDuplicateTargets or false
    BM.SetState(BM.STATE.CHOOSE_MULTI_TARGET)
    return true
end

---显示法术目标范围
function BM.ShowSpellTargetRange(caster, spell)
    if spell.teleportRange then
        Grid.ShowTeleportRange(caster.gridX, caster.gridZ, spell.teleportRange)
    elseif spell.type == "heal" or spell.type == "buff" then
        Grid.ShowFriendlyRange(caster.gridX, caster.gridZ, spell.range, caster.team)
    elseif spell.type == "aoe_save" then
        if spell.casterCentered then
            -- 施法者中心的 AOE: 直接显示效果范围, 无需选落点
            Grid.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, nil)
        else
            -- 需选落点的 AOE: 显示施法范围
            Grid.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, nil)
        end
    elseif spell.type == "save" then
        -- 单目标豁免法术 (sacred_flame 等): 和远程攻击一样选敌人
        Grid.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, "enemy")
    else
        Grid.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, "enemy")
    end
end

function BM.OnTileClicked(gx, gz)
    if BM.state == BM.STATE.ANIMATING then return end
    if BM.state == BM.STATE.MOVE then
        BM.HandleMoveClick(gx, gz)
    elseif BM.state == BM.STATE.CHOOSE_TARGET then
        BM.HandleTargetClick(gx, gz)
    elseif BM.state == BM.STATE.CHOOSE_MULTI_TARGET then
        BM.HandleMultiTargetClick(gx, gz)
    end
end

-- ============================================================================
-- 借机攻击 (Opportunity Attack / AoO)
-- D&D 5e: 离开敌人近战威胁范围时触发, 消耗反应, 执行一次近战攻击
-- ============================================================================

---获取角色装备的近战武器 (用于借机攻击)
---@param character table
---@return table|nil weapon 近战武器数据 (含 attackMod/damageMod 等), 或 nil
function BM.GetMeleeWeapon(character)
    -- 优先: weapons 数组中的第一把近战武器
    if character.weapons then
        for _, w in ipairs(character.weapons) do
            if w.range == "melee" or (type(w.range) == "number" and w.range <= 1) then
                return w
            end
        end
    end
    -- 回退: 天然武器/徒手攻击
    if character.damageDice then
        return {
            name = "徒手攻击",
            range = "melee",
            reach = 1,
            attackMod = (character.proficiencyBonus or 2) + DnD.Modifier(character.str or 10),
            damageMod = DnD.Modifier(character.str or 10),
            damageCount = 1,
            damageDice = character.damageDice,
            damageType = "bludgeoning",
        }
    end
    return nil
end

---检查角色是否处于失能状态 (无法发起借机攻击)
---@param character table
---@return boolean true = 失能
local function isIncapacitatedForAoO(character)
    if not character.statusEffects then return false end
    for _, e in ipairs(character.statusEffects) do
        if e.type == "stunned" or e.type == "paralyzed"
            or e.type == "unconscious" or e.type == "incapacitated"
            or e.type == "petrified" then
            return true
        end
    end
    return false
end

---沿路径检测所有可能的借机攻击
---遍历路径每一步，当移动者从敌人威胁范围内移到范围外时触发 AoO
---@param mover table 移动者
---@param fromGX number 起始 gridX
---@param fromGZ number 起始 gridZ
---@param path table 路径 {{gx, gz}, ...}
---@return table aoos {{attacker, weapon, reach}, ...} 按路径顺序排列
function BM.CheckOpportunityAttacks(mover, fromGX, fromGZ, path)
    -- 撤离: 不触发任何借机攻击
    if mover.disengaged then return {} end

    local aoos = {}
    local usedReaction = {} -- 每个敌人每次移动最多触发一次 AoO

    -- 构建完整路径 (含起始点)
    local fullPath = { { gx = fromGX, gz = fromGZ } }
    for _, step in ipairs(path) do
        table.insert(fullPath, step)
    end

    -- 遍历路径每一步转换
    for i = 2, #fullPath do
        local prevGX, prevGZ = fullPath[i - 1].gx, fullPath[i - 1].gz
        local curGX, curGZ = fullPath[i].gx, fullPath[i].gz

        for _, enemy in ipairs(BM.characters) do
            if enemy.alive and enemy.team ~= mover.team
                and enemy.hasReaction and not usedReaction[enemy]
                and not isIncapacitatedForAoO(enemy) then

                local weapon = BM.GetMeleeWeapon(enemy)
                if weapon then
                    local reach = weapon.reach or 1
                    -- 移动前在威胁范围内，移动后不在
                    if Grid.InRange(enemy.gridX, enemy.gridZ, prevGX, prevGZ, reach)
                        and not Grid.InRange(enemy.gridX, enemy.gridZ, curGX, curGZ, reach) then
                        table.insert(aoos, {
                            attacker = enemy,
                            weapon = weapon,
                            reach = reach,
                            triggerGX = prevGX, -- mover 离开威胁范围前所在位置
                            triggerGZ = prevGZ,
                            pathIndex = i - 1,  -- fullPath 中的索引（用于分段移动）
                        })
                        usedReaction[enemy] = true -- 本次移动不再重复触发
                    end
                end
            end
        end
    end

    return aoos
end

---依次执行借机攻击列表 (异步链式调用, 每个 AoO 有攻击动画)
---@param mover table 移动者
---@param aoos table 借机攻击列表
---@param onAllDone function(stopped:boolean, moverDead:boolean) 全部完成后的回调
function BM.ExecuteOpportunityAttacks(mover, aoos, onAllDone)
    if #aoos == 0 then
        onAllDone(false, false)
        return
    end

    local index = 0
    local stopped = false  -- Sentinel 专长是否中止了移动
    local moverDead = false

    local function processNext()
        index = index + 1
        -- 移动者已死 / 被 Sentinel 中止 / 列表耗尽 → 结束
        if index > #aoos or stopped or not mover.alive then
            moverDead = not mover.alive
            onAllDone(stopped, moverDead)
            return
        end

        local aoo = aoos[index]
        local attacker = aoo.attacker
        local weapon = aoo.weapon

        -- AoO 触发位置（mover 离开威胁范围前所在的格子）
        local triggerGX = aoo.triggerGX or mover.gridX
        local triggerGZ = aoo.triggerGZ or mover.gridZ

        -- 执行 AoO 动画和伤害判定（mover 已在触发位置）
        local function doAoOAttack()
            -- 消耗反应
            attacker.hasReaction = false

            -- 浮动文字 + 日志
            FT.ShowSkillName(attacker, "借机攻击!", 255, 200, 50)
            BM.Log(string.format("⚔ 借机攻击: %s 对离开威胁范围的 %s 发起近战攻击!",
                attacker.name, mover.name))

            -- 攻击检定
            local advantage = false
            local disadvantage = false
            if attacker.prone then disadvantage = true end
            if mover.prone then
                local dist = Grid.Distance(attacker.gridX, attacker.gridZ, triggerGX, triggerGZ)
                if dist <= 1.5 then advantage = true else disadvantage = true end
            end

            local result = DnD.AttackRoll(attacker, weapon, mover.ac, advantage, disadvantage)

            -- 播放近战攻击动画
            VFX.AnimateMelee(attacker, mover, function()
                BM.Log(result.log)
                if result.hit then
                    FT.ShowDamage(mover, result.damage, 0, weapon.damageType, result.critical)
                    BM.ApplyDamageWithAnim(mover, result.damage, function()
                        -- Sentinel 专长: 命中后目标速度变为 0
                        if attacker.passiveTags and attacker.passiveTags["sentinel"] then
                            mover.movementLeft = 0
                            stopped = true
                            BM.Log(attacker.name .. " 的哨兵专长: " .. mover.name .. " 的速度变为0!")
                            FT.ShowSkillName(mover, "移动中止!", 255, 100, 100)
                        end
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(attacker) end
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(mover) end
                        processNext()
                    end, nil, attacker)
                else
                    FT.ShowMiss(mover)
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(attacker) end
                    processNext()
                end
            end)
        end

        -- 如果 mover 当前不在触发位置，先播放移动动画到触发点
        if triggerGX ~= mover.gridX or triggerGZ ~= mover.gridZ then
            -- 从 mover 当前位置到触发点的子路径
            local subPath = Grid.FindPath(mover.gridX, mover.gridZ, triggerGX, triggerGZ)
            if not subPath then
                subPath = { { gx = triggerGX, gz = triggerGZ } }
            end
            -- 更新网格占位
            Grid.RemoveUnit(mover.gridX, mover.gridZ)
            mover.gridX = triggerGX
            mover.gridZ = triggerGZ
            if Grid.cells[triggerGX] and Grid.cells[triggerGX][triggerGZ] then
                Grid.cells[triggerGX][triggerGZ].occupant = mover
            end
            -- 播放移动动画后再执行 AoO
            VFX.AnimateMove(mover, subPath, function()
                doAoOAttack()
            end)
        else
            doAoOAttack()
        end
    end

    processNext()
end

-- ============================================================================
-- 移动
-- ============================================================================

---执行实际移动 (更新网格 + 播放动画)
---从 HandleMoveClick / AI 移动中抽取的公共逻辑
---@param c table 移动角色
---@param gx number 目标 gridX
---@param gz number 目标 gridZ
---@param path table 路径
---@param cost number 移动力消耗
---@param onDone function|nil 移动完成后的回调
function BM.DoMove(c, gx, gz, path, cost, onDone)
    Grid.RemoveUnit(c.gridX, c.gridZ)
    c.gridX = gx
    c.gridZ = gz
    if Grid.cells[gx] and Grid.cells[gx][gz] then
        Grid.cells[gx][gz].occupant = c
    end
    c.movementLeft = c.movementLeft - cost

    -- 地形提示
    local terrain = Grid.GetTerrain(gx, gz)
    local terrainHint = ""
    if terrain == "shallow" then terrainHint = " (浅沼泽)"
    elseif terrain == "deep" then terrainHint = " (深沼泽!)"
    elseif terrain == "altar" then terrainHint = " (诅咒祭坛!)"
    end

    BM.Log(string.format("%s 移动到 (%d,%d)%s, 剩余移动力: %d",
        c.name, gx, gz, terrainHint, math.floor(c.movementLeft)))

    VFX.AnimateMove(c, path, function()
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        if c.isHag then BM.UpdateCovenStatus() end
        if onDone then onDone() end
    end)
end

function BM.HandleMoveClick(gx, gz)
    print(string.format("[DIAG] HandleMoveClick 入口: gx=%d, gz=%d, state=%s", gx, gz, BM.state))
    local c = BM.currentCharacter
    local found = nil
    for _, tile in ipairs(BM.reachableTiles) do
        if tile.gx == gx and tile.gz == gz then
            found = tile
            break
        end
    end
    if not found then
        BM.Log("目标不在移动范围内")
        return
    end

    -- PHB5R 倒地: 起身消耗一半速度
    if c.prone then
        local standCost = math.floor(c.speed / 2)
        c.movementLeft = c.movementLeft - standCost
        c.prone = false
        BM.Log(string.format("%s 从倒地中起身 (消耗 %d 格移动力)", c.name, standCost))
        FT.ShowSkillName(c, "起身!")
    end

    local path = Grid.FindPath(c.gridX, c.gridZ, gx, gz)
    if not path then
        path = { { gx = gx, gz = gz } }
    end

    local cost = found.cost
    local fromGX, fromGZ = c.gridX, c.gridZ

    -- 借机攻击检测: 沿路径检查是否离开敌人威胁范围
    local aoos = BM.CheckOpportunityAttacks(c, fromGX, fromGZ, path)

    if #aoos > 0 then
        -- 有借机攻击: 先执行 AoO，再决定是否继续移动
        Grid.ClearHighlights()
        BM.EnterAnimating(BM.STATE.SELECT_ACTION)
        BM.ExecuteOpportunityAttacks(c, aoos, function(stopped, moverDead)
            if moverDead then
                -- 移动者在 AoO 中被击杀
                if not BM.CheckVictory() then
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end
            elseif stopped then
                -- Sentinel 中止移动: 留在原位
                Grid.ShowSelectedTile(c.gridX, c.gridZ)
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            else
                -- AoO 未阻止移动: 从当前位置(触发点)继续移动到目的地
                local remainPath = Grid.FindPath(c.gridX, c.gridZ, gx, gz)
                if not remainPath then remainPath = {{gx = gx, gz = gz}} end
                BM.DoMove(c, gx, gz, remainPath, cost, function()
                    Grid.ShowSelectedTile(c.gridX, c.gridZ)
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end)
            end
        end)
    else
        -- 无借机攻击: 直接移动
        Grid.ClearHighlights()
        BM.EnterAnimating(BM.STATE.SELECT_ACTION)
        BM.DoMove(c, gx, gz, path, cost, function()
            Grid.ShowSelectedTile(c.gridX, c.gridZ)
            BM.SetState(BM.STATE.SELECT_ACTION)
        end)
    end
end

-- ============================================================================
-- 攻击/法术处理
-- ============================================================================

function BM.HandleTargetClick(gx, gz)
    local c = BM.currentCharacter
    local target = Grid.GetUnitAt(gx, gz)

    -- ====== pendingAction 分支 (help / hexblade_curse 等) ======
    if BM.pendingAction then
        if BM.pendingAction == "help" then
            -- 协助攻击: 目标必须是 5 尺内的敌人
            if not target then
                BM.Log("该格子没有目标")
                return
            end
            if not target.alive then
                BM.Log("目标已死亡")
                return
            end
            local dist = Grid.Distance(c.gridX, c.gridZ, target.gridX, target.gridZ)
            if dist > 1 then
                BM.Log("协助攻击需要目标在 5 尺 (1 格) 内!")
                return
            end
            if target.team == c.team then
                -- 协助属性检定: 盟友下次属性检定获得优势
                target.helpAdvantageCheck = true
                BM.Log(string.format("%s 协助 %s — %s 的下次属性检定获得优势!",
                    c.name, target.name, target.name))
            else
                -- 协助攻击检定: 下一个盟友攻击该敌人获得优势
                target.helpAttackAdv = true
                target.helpAttackSource = c
                BM.Log(string.format("%s 协助攻击 %s — 下一个盟友攻击该目标获得优势!",
                    c.name, target.name))
            end
            Grid.ClearHighlights()
            Grid.ShowSelectedTile(c.gridX, c.gridZ)
            BM.pendingAction = nil
            BM.helpSource = nil
            if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        elseif BM.pendingAction == "hexblade_curse" then
            -- 邪术师诅咒: 目标必须是射程内的敌人
            if not target then
                BM.Log("该格子没有目标")
                return
            end
            if not target.alive then
                BM.Log("目标已死亡")
                return
            end
            if target.team == c.team then
                BM.Log("只能诅咒敌人!")
                return
            end
            local dist = Grid.Distance(c.gridX, c.gridZ, target.gridX, target.gridZ)
            if dist > BM.attackRange then
                BM.Log("超出诅咒射程!")
                return
            end
            -- 应用邪术师诅咒
            local fi = BM.pendingFeatureIndex
            if fi and c.features[fi] then
                c.features[fi].uses = c.features[fi].uses - 1
            end
            c.hasBonusAction = false
            target.hexbladeCursed = true
            target.hexbladeCurseSource = c
            local profBonus = c.profBonus or 2
            BM.Log(string.format("%s 对 %s 施加邪术师诅咒! (伤害+%d, 暴击19-20)",
                c.name, target.name, profBonus))
            Grid.ClearHighlights()
            Grid.ShowSelectedTile(c.gridX, c.gridZ)
            BM.pendingAction = nil
            BM.pendingFeatureIndex = nil
            if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    local spell = BM.selectedSpell

    -- 传送法术: 目标是空格子
    if spell and spell.teleportRange then
        BM.Log(string.format("[Teleport] HandleTargetClick: 检测到传送法术, teleportRange=%s, 点击(%d,%d)", tostring(spell.teleportRange), gx, gz))
        if not Grid.InRange(c.gridX, c.gridZ, gx, gz, spell.teleportRange) then
            BM.Log("超出传送范围!")
            return
        end
        local unit = Grid.GetUnitAt(gx, gz)
        if unit then
            BM.Log("目标位置有单位, 无法传送!")
            return
        end
        if not Grid.IsWalkable(gx, gz) then
            BM.Log("目标位置不可通行! (该格被障碍物挡住)")
            return
        end
        BM.HandleTeleportSpell(c, spell, gx, gz)
        return
    end

    -- AoE 法术: 目标是格子而非单位
    if spell and (spell.type == "aoe_save") then
        if spell.casterCentered then
            -- 施法者中心的 AOE (雷鸣波/发散): 无需选点, 直接以自身为中心
            BM.HandleAoESpell(c, spell, c.gridX, c.gridZ)
        else
            -- 锥形/线形: 从施法者出发(range=0), 鼠标位置仅决定方向
            local isCasterOrigin = (spell.aoeShape == "cone" or spell.aoeShape == "line")
            if not isCasterOrigin then
                -- 需选落点的 AOE (火球术/冰风暴等)
                if not Grid.InRange(c.gridX, c.gridZ, gx, gz, spell.range) then
                    BM.Log("超出法术射程!")
                    return
                end
            end
            BM.HandleAoESpell(c, spell, gx, gz)
        end
        return
    end

    -- 单目标豁免法术 (sacred_flame, toll_the_dead): 走单目标攻击流程
    if spell and spell.type == "save" then
        if not target or not target.alive then
            BM.Log("该格子没有目标")
            return
        end
        if target.team == c.team then
            BM.Log("不能对友军使用该法术!")
            return
        end
        BM.HandleSpellAttack(c, target, 0)
        return
    end

    -- 治疗/增益: 目标可以是友军
    if spell and (spell.type == "heal" or spell.type == "buff") then
        if not target then
            BM.Log("该格子没有目标")
            return
        end
        if target.team ~= c.team then
            BM.Log("只能对友军使用!")
            return
        end
        BM.HandleSupportSpell(c, spell, target)
        return
    end

    -- 常规攻击/法术: 目标是敌人
    if not target then
        BM.Log("该格子没有目标")
        return
    end
    if target.team == c.team then
        BM.Log("不能攻击友军!")
        return
    end
    if not target.alive then
        BM.Log("目标已死亡")
        return
    end

    local dist = Grid.Distance(c.gridX, c.gridZ, target.gridX, target.gridZ)
    Grid.ClearHighlights()
    Grid.ShowSelectedTile(c.gridX, c.gridZ)

    if BM.offhandWeapon then
        BM.HandleOffhandAttack(c, target, dist)
    elseif BM.selectedWeapon then
        BM.HandleWeaponAttack(c, target, dist)
    elseif BM.selectedSpell then
        BM.HandleSpellAttack(c, target, dist)
    end
end

---处理双持副手攻击 (附赠动作或迅切免费)
function BM.HandleOffhandAttack(c, target, dist)
    local weapon = BM.offhandWeapon
    local maxRange = weapon.rangeMax or weapon.range
    if not Grid.InRange(c.gridX, c.gridZ, target.gridX, target.gridZ, maxRange) then
        BM.Log("目标超出射程!")
        return
    end

    -- 掩护检查
    local coverBonus = Grid.GetCoverBonus(target.gridX, target.gridZ, c.gridX, c.gridZ)
    local effectiveAC = target.ac + coverBonus

    local advantage = false
    local disadvantage = false
    if target.isDodging then disadvantage = true end
    if c.vexTargets and c.vexTargets[target] then
        advantage = true
        c.vexTargets[target] = nil
    end
    if c.sapped then
        disadvantage = true
        c.sapped = false
    end
    -- PHB5R 倒地: 攻击者倒地时攻击检定劣势
    if c.prone then disadvantage = true end
    -- PHB5R 倒地: 5尺(1格)内攻击倒地目标有优势, 5尺外有劣势
    if target.prone then
        if dist <= 1 then
            advantage = true
        else
            disadvantage = true
        end
    end

    local result = DnD.AttackRoll(c, weapon, effectiveAC, advantage, disadvantage)

    -- 消耗资源: 迅切免费 或 附赠动作
    if c.nickFreeOffhand then
        c.nickFreeOffhand = false  -- 消耗迅切标记
    else
        c.hasBonusAction = false   -- 消耗附赠动作
    end

    BM.offhandWeapon = nil
    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    BM.EnterAnimating(BM.STATE.SELECT_ACTION)

    local isRanged = weapon.range > 1
    FT.ShowSkillName(c, weapon.name .. " (副手)")

    local function onAttackAnimDone()
        if coverBonus > 0 then
            BM.Log(string.format("  (掩护 +%d AC)", coverBonus))
        end
        BM.Log(result.log)
        if result.hit then
            -- 重击: 显示醒目浮动文字
            if result.critical then
                FT.ShowSkillName(c, "重击!", 255, 50, 50)
            end
            -- 副手伤害: 默认不加属性调整值（TWF战斗风格除外）
            local damage, roll = DnD.OffhandDamage(c, weapon)
            -- 暴击: 额外骰子伤害
            if result.critical then
                local critExtra = DnD.RollDice(weapon.damageDice)
                damage = damage + critExtra
            end
            local hasTWF = c.passiveTags and c.passiveTags["two_weapon_fighting"]
            local modNote = hasTWF and "双武器战斗" or "不加属性修正"
            BM.Log(string.format("  副手伤害: %d (骰%d, %s)", damage, roll, modNote))
            -- 武器精通
            local masteryResult = DnD.ApplyWeaponMastery(c, target, weapon, result)
            if masteryResult then
                BM.Log("  " .. masteryResult.log)
                -- 失衡(topple): 倒地状态显示浮动文字
                if masteryResult.type == "topple" and target.prone then
                    FT.ShowSkillName(target, "倒地!", 255, 165, 0)
                end
            end
            FT.ShowDamage(target, damage, 0, weapon.damageType, result.critical)
            BM.ApplyDamageWithAnim(target, damage, function()
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                if not BM.CheckVictory() then
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end
            end, nil, c)
        else
            FT.ShowMiss(target)
            local grazeResult = DnD.ApplyGraze(c, target, weapon)
            if grazeResult then
                BM.Log("  " .. grazeResult.log)
                FT.ShowDamage(target, grazeResult.damage, 0, grazeResult.damageType)
                BM.ApplyDamageWithAnim(target, grazeResult.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    if not BM.CheckVictory() then
                        BM.SetState(BM.STATE.SELECT_ACTION)
                    end
                end, nil, c)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            end
        end
    end

    if isRanged then
        VFX.AnimateProjectile(c, target, 0.6, 0.6, 0.6, onAttackAnimDone)
    else
        VFX.AnimateMelee(c, target, onAttackAnimDone)
    end
end

---处理武器攻击
function BM.HandleWeaponAttack(c, target, dist)
    local weapon = BM.selectedWeapon
    local maxRange = weapon.rangeMax or weapon.range
    if not Grid.InRange(c.gridX, c.gridZ, target.gridX, target.gridZ, maxRange) then
        BM.Log("目标超出射程!")
        return
    end

    -- 掩护检查
    local coverBonus = Grid.GetCoverBonus(target.gridX, target.gridZ, c.gridX, c.gridZ)
    local effectiveAC = target.ac + coverBonus

    local advantage = false
    local disadvantage = (dist > weapon.range and weapon.rangeMax ~= nil)
    -- 闪避: 对闪避中的目标攻击骰具有劣势
    if target.isDodging then disadvantage = true end
    -- 武器精通-侵扰(vex): 对该目标的攻击具有优势
    if c.vexTargets and c.vexTargets[target] then
        advantage = true
        c.vexTargets[target] = nil  -- 消耗侵扰标记
    end
    -- 武器精通-削弱(sap): 攻击者被削弱时攻击具有劣势
    if c.sapped then
        disadvantage = true
        c.sapped = false  -- 消耗削弱标记（仅影响下次攻击）
    end
    -- PHB5R 倒地: 攻击者倒地时攻击检定劣势
    if c.prone then disadvantage = true end
    -- PHB5R 倒地: 5尺(1格)内攻击倒地目标有优势, 5尺外有劣势
    if target.prone then
        if dist <= 1 then
            advantage = true
        else
            disadvantage = true
        end
    end
    local result = DnD.AttackRoll(c, weapon, effectiveAC, advantage, disadvantage)
    if weapon.ammo then weapon.ammo = weapon.ammo - 1 end
    -- Extra Attack: 首次攻击时初始化攻击次数并消耗行动，后续额外攻击只递减
    if c.attacksLeft == 0 then
        c.attacksLeft = DnD.GetAttacksPerAction(c)
        c.hasAction = false
    end
    c.attacksLeft = c.attacksLeft - 1

    -- 双持追踪: 记录本回合使用的轻型武器，用于判断附赠动作双持攻击
    if weapon.light then
        c.usedLightWeaponThisTurn = weapon
    end

    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    BM.EnterAnimating(BM.STATE.SELECT_ACTION)

    local isRanged = weapon.range > 1
    -- 漂字: 武器名
    FT.ShowSkillName(c, weapon.name)

    local function onAttackAnimDone()
        if coverBonus > 0 then
            BM.Log(string.format("  (掩护 +%d AC)", coverBonus))
        end
        BM.Log(result.log)
        if result.hit then
            -- 重击: 显示醒目浮动文字
            if result.critical then
                FT.ShowSkillName(c, "重击!", 255, 50, 50)
            end
            -- 武器精通: 命中后触发精通效果
            local masteryResult = DnD.ApplyWeaponMastery(c, target, weapon, result)
            if masteryResult then
                BM.Log("  " .. masteryResult.log)
                -- 迅切(nick): 双持额外攻击不消耗附赠动作
                if masteryResult.nickAttack then
                    c.nickFreeOffhand = true
                end
                -- 失衡(topple): 倒地状态显示浮动文字
                if masteryResult.type == "topple" and target.prone then
                    FT.ShowSkillName(target, "倒地!", 255, 165, 0)
                end
            end
            FT.ShowDamage(target, result.damage, 0, weapon.damageType, result.critical)
            BM.ApplyDamageWithAnim(target, result.damage, function()
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                if not BM.CheckVictory() then
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end
            end, nil, c)
        else
            FT.ShowMiss(target)
            -- 武器精通-划伤(graze): 未命中也造成伤害
            local grazeResult = DnD.ApplyGraze(c, target, weapon)
            if grazeResult then
                BM.Log("  " .. grazeResult.log)
                FT.ShowDamage(target, grazeResult.damage, 0, grazeResult.damageType)
                BM.ApplyDamageWithAnim(target, grazeResult.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    if not BM.CheckVictory() then
                        BM.SetState(BM.STATE.SELECT_ACTION)
                    end
                end, nil, c)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            end
        end
    end

    if isRanged then
        VFX.AnimateProjectile(c, target, 0.6, 0.6, 0.6, onAttackAnimDone)
    else
        VFX.AnimateMelee(c, target, onAttackAnimDone)
    end
end

---处理法术攻击 (单目标伤害法术)
function BM.HandleSpellAttack(c, target, dist)
    local spell = BM.selectedSpell
    if not Grid.InRange(c.gridX, c.gridZ, target.gridX, target.gridZ, spell.range) then
        BM.Log("目标超出法术射程!")
        return
    end

    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 先检查动作可用性（避免法术位被白白消耗）
    if spell.isBonusAction then
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用奖励动作")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    else
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        -- PHB5R: 每回合仅能消耗一个法术位
        if c.usedSpellSlotThisTurn then
            BM.Log(c.name .. " 本回合已使用过法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        if not DnD.ConsumeSpellSlot(c, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        c.usedSpellSlotThisTurn = true
    end

    -- 消耗动作
    if spell.isBonusAction then
        c.hasBonusAction = false
    else
        c.hasAction = false
    end
    local savedSpell = spell
    local savedCastLevel = castLevel
    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    ---实际执行法术效果 (反制链结束后调用)
    local function resolveSpell()
        local result = DnD.CastSpell(c, savedSpell, target, savedCastLevel)

        -- 漂字: 法术名
        FT.ShowSkillName(c, savedSpell.name .. "!")

        BM.EnterAnimating(BM.STATE.SELECT_ACTION)

        local function onSpellAnimDone()
            BM.Log(result.log)
            -- 应用状态效果
            if result.hit and savedSpell.applyStatus and savedSpell.applyStatus ~= "" then
                SE.Apply(target, savedSpell.applyStatus, {
                    duration = savedSpell.statusDuration or 10,
                    source = c.name,
                    saveDC = savedSpell.saveDC or (8 + (c.spellMod or 0) + (c.profBonus or 0)),
                    saveType = savedSpell.saveType,
                    concentration = savedSpell.concentration or false,
                    casterRef = c,
                })
            end
            -- 专注追踪
            if result.hit and savedSpell.concentration then
                SE.StartConcentration(c, savedSpell.applyStatus or savedSpell.name, {target})
            end

            if result.hit and result.damage > 0 then
                -- 多弹伤害 (魔法飞弹等)
                if result.missiles and result.missiles > 1 then
                    for mi = 0, result.missiles - 1 do
                        local perDmg = math.floor(result.damage / result.missiles)
                        FT.ShowDamage(target, perDmg, mi, savedSpell.damageType, result.critical)
                    end
                else
                    FT.ShowDamage(target, result.damage, 0, savedSpell.damageType, result.critical)
                end
                BM.ApplyDamageWithAnim(target, result.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    if not BM.CheckVictory() then
                        BM.SetState(BM.STATE.SELECT_ACTION)
                    end
                end, nil, c)
            else
                FT.ShowMiss(target)
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            end
        end

        -- VFX 分派
        if savedSpell.type == "auto_hit" then
            VFX.AnimateMagicMissile(c, target, result.missiles or 3, onSpellAnimDone)
        elseif savedSpell.type == "multi_attack" then
            -- 多光束: 连续播放 N 个投射物, 最后一个完成时触发回调
            local beamCount = result.beams or savedSpell.beams or 1
            local beamsDone = 0
            for bi = 1, beamCount do
                VFX.AnimateProjectile(c, target, 0.8, 0.3, 0.1, function()
                    beamsDone = beamsDone + 1
                    if beamsDone >= beamCount then
                        onSpellAnimDone()
                    end
                end)
            end
        elseif savedSpell.type == "melee_touch" then
            VFX.AnimateMelee(c, target, function()
                VFX.AnimateSpellFlash(target.node.position, 0.3, 0.7, 1.0, onSpellAnimDone)
            end)
        elseif savedSpell.type == "save" then
            VFX.AnimateSpellFlash(target.node.position, 0.5, 0.2, 0.8, onSpellAnimDone)
        else
            VFX.AnimateProjectile(c, target, 0.5, 0.3, 0.9, onSpellAnimDone)
        end
    end

    -- 尝试触发法术反制链
    local chainStarted = RS.CheckAndStartChain(c, savedSpell, savedCastLevel, target, BM.characters,
        function(countered)
            if countered then
                BM.Log(string.format("%s 的 %s 被反制!", c.name, savedSpell.name))
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            else
                resolveSpell()
            end
        end)

    if not chainStarted then
        resolveSpell()
    end
end

--- 从法术对象构建 AoEShapes 参数表
---@param spell table 旧格式法术对象 (已转换为格数)
---@param casterX number 施法者格 X
---@param casterZ number 施法者格 Z
---@param targetX number 目标/中心格 X
---@param targetZ number 目标/中心格 Z
---@return table shapeParams
function BM.BuildAoEShapeParams(spell, casterX, casterZ, targetX, targetZ)
    local shape = spell.aoeShape or "sphere"
    local params = { shape = shape }

    if shape == "sphere" or shape == "cylinder" then
        params.cx = targetX
        params.cz = targetZ
        params.radius = spell.aoeRadius or 4

    elseif shape == "cone" then
        params.cx = casterX
        params.cz = casterZ
        params.tx = targetX
        params.tz = targetZ
        params.length = spell.coneLength or 3

    elseif shape == "line" then
        params.cx = casterX
        params.cz = casterZ
        params.tx = targetX
        params.tz = targetZ
        params.length = spell.lineLength or 6
        params.width = spell.lineWidth or 1

    elseif shape == "cube" then
        -- 以施法者为中心 or 以指定点为中心
        if spell.casterCentered then
            params.cx = casterX
            params.cz = casterZ
        else
            params.cx = targetX
            params.cz = targetZ
        end
        params.sideLength = spell.aoeSideLength or 3
        params.excludeCenter = true  -- 立方默认排除中心(施法者)

    elseif shape == "emanation" then
        params.cx = casterX
        params.cz = casterZ
        params.radius = spell.aoeRadius or 1

    else
        -- 回退球形
        params.shape = "sphere"
        params.cx = targetX
        params.cz = targetZ
        params.radius = spell.aoeRadius or 4
    end

    return params
end

---处理 AoE 法术
function BM.HandleAoESpell(caster, spell, centerX, centerZ)
    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 先检查动作可用性（避免法术位被白白消耗）
    if spell.isBonusAction then
        if not caster.hasBonusAction then
            BM.Log(caster.name .. " 已使用奖励动作")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    else
        if not caster.hasAction then
            BM.Log(caster.name .. " 已使用行动")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        -- PHB5R: 每回合仅能消耗一个法术位
        if caster.usedSpellSlotThisTurn then
            BM.Log(caster.name .. " 本回合已使用过法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        if not DnD.ConsumeSpellSlot(caster, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        caster.usedSpellSlotThisTurn = true
    end

    -- 消耗动作
    if spell.isBonusAction then
        caster.hasBonusAction = false
    else
        caster.hasAction = false
    end
    Grid.ClearAoEPreview()
    local savedSpell = spell
    local savedCastLevel = castLevel
    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    ---实际执行 AoE 效果
    local function resolveAoE()
        local shapeParams = BM.BuildAoEShapeParams(savedSpell, caster.gridX, caster.gridZ, centerX, centerZ)
        AoEShapes.SetBounds(Grid.COLS, Grid.ROWS)
        local targets = Grid.GetCharactersInAoE(shapeParams, nil)

        local filteredTargets = {}
        for _, t in ipairs(targets) do
            if t ~= caster then
                table.insert(filteredTargets, t)
            end
        end

        Grid.ClearHighlights()
        Grid.ShowSelectedTile(caster.gridX, caster.gridZ)

        -- 漂字: 法术名
        FT.ShowSkillName(caster, savedSpell.name .. "!")

        BM.EnterAnimating(BM.STATE.SELECT_ACTION)
        BM.Log(string.format("%s 施放 %s! (形状: %s, 中心: %d,%d)",
            caster.name, savedSpell.name, shapeParams.shape, centerX, centerZ))

        local flashPos = Grid.GridToWorld(centerX, centerZ)
        local fr, fg, fb = 1.0, 0.5, 0.1
        if savedSpell.damageType == "闪电" then fr, fg, fb = 0.3, 0.7, 1.0
        elseif savedSpell.damageType == "黯蚀" then fr, fg, fb = 0.4, 0.1, 0.5
        elseif savedSpell.damageType == "心灵" then fr, fg, fb = 0.6, 0.2, 0.8
        end

        VFX.AnimateSpellFlash(flashPos, fr, fg, fb, function()
            -- 专注追踪 (spirit_guardians 等 AoE 专注法术)
            if savedSpell.concentration then
                SE.StartConcentration(caster, savedSpell.applyStatus or savedSpell.name, filteredTargets)
            end

            -- 收集所有受伤/死亡目标, 统一播放动画
            local hitTargets = {}  -- {target, damage, dead}
            for _, target in ipairs(filteredTargets) do
                local result = DnD.CastSpell(caster, savedSpell, target, savedCastLevel)
                BM.Log("  " .. result.log)
                -- 状态效果
                if result.hit and savedSpell.applyStatus and savedSpell.applyStatus ~= "" then
                    SE.Apply(target, savedSpell.applyStatus, {
                        duration = savedSpell.statusDuration or 10,
                        source = caster.name,
                        saveDC = savedSpell.saveDC or (8 + (caster.spellMod or 0) + (caster.profBonus or 0)),
                        saveType = savedSpell.saveType,
                        concentration = savedSpell.concentration or false,
                        casterRef = caster,
                    })
                end
                if result.hit and result.damage > 0 then
                    FT.ShowDamage(target, result.damage, 0, savedSpell.damageType, result.critical)
                    local dmgResult = DnD.ApplyDamage(target, result.damage)
                    if dmgResult == "dead" then
                        BM.Log("  " .. target.name .. " 被击败!")
                        if SE.IsConcentrating(target) then
                            SE.BreakConcentration(target)
                        end
                    elseif dmgResult == "dying" then
                        BM.Log("  " .. target.name .. " 倒下了, 陷入濒死状态!")
                        if SE.IsConcentrating(target) then
                            SE.BreakConcentration(target)
                        end
                    end
                    -- 专注伤害检定
                    if target.alive and not target.dying and SE.IsConcentrating(target) then
                        local broken, concLog = SE.ConcentrationCheck(target, result.damage)
                        if concLog then BM.Log(concLog) end
                    end
                    table.insert(hitTargets, {target = target, damage = result.damage, dmgResult = dmgResult})
                elseif not result.hit then
                    FT.ShowMiss(target)
                end
            end

            -- 同步播放所有受击动画 (闪白+震动), 然后处理死亡
            if #hitTargets > 0 then
                local hitChars = {}
                for _, hit in ipairs(hitTargets) do
                    table.insert(hitChars, hit.target)
                end
                VFX.AnimateDamageParallel(hitChars, function()
                    -- 闪白结束, 处理死亡动画
                    local deadHits = {}
                    for _, hit in ipairs(hitTargets) do
                        if hit.dmgResult == "dead" then
                            table.insert(deadHits, hit)
                        else
                            if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                        end
                    end
                    if #deadHits > 0 then
                        local deadChars = {}
                        for _, hit in ipairs(deadHits) do
                            table.insert(deadChars, hit.target)
                        end
                        VFX.AnimateDeathParallel(deadChars, function()
                            for _, hit in ipairs(deadHits) do
                                Grid.RemoveUnit(hit.target.gridX, hit.target.gridZ)
                                BM.RemoveFromTurnOrder(hit.target)
                                if hit.target.isHag then BM.UpdateCovenStatus() end
                                if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                            end
                            if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                            if not BM.CheckVictory() then
                                BM.SetState(BM.STATE.SELECT_ACTION)
                            end
                        end)
                    else
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                        if not BM.CheckVictory() then
                            BM.SetState(BM.STATE.SELECT_ACTION)
                        end
                    end
                end, caster)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                if not BM.CheckVictory() then
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end
            end
        end)
    end

    -- 尝试触发法术反制链
    local chainStarted = RS.CheckAndStartChain(caster, savedSpell, savedCastLevel, nil, BM.characters,
        function(countered)
            if countered then
                BM.Log(string.format("%s 的 %s 被反制!", caster.name, savedSpell.name))
                if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            else
                resolveAoE()
            end
        end)

    if not chainStarted then
        resolveAoE()
    end
end

---处理支援法术 (治疗/增益)
function BM.HandleSupportSpell(caster, spell, target)
    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 先检查动作可用性（避免法术位被白白消耗）
    if spell.isBonusAction then
        if not caster.hasBonusAction then
            BM.Log(caster.name .. " 已使用奖励动作")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    else
        if not caster.hasAction then
            BM.Log(caster.name .. " 已使用行动")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        -- PHB5R: 每回合仅能消耗一个法术位
        if caster.usedSpellSlotThisTurn then
            BM.Log(caster.name .. " 本回合已使用过法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        if not DnD.ConsumeSpellSlot(caster, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        caster.usedSpellSlotThisTurn = true
    end

    -- 消耗动作
    if spell.isBonusAction then
        caster.hasBonusAction = false
    else
        caster.hasAction = false
    end

    local savedSpell = spell
    local savedCastLevel = castLevel
    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    ---实际执行支援法术
    local function resolveSupport()
        local result = DnD.CastSpell(caster, savedSpell, target, savedCastLevel)

        Grid.ClearHighlights()
        Grid.ShowSelectedTile(caster.gridX, caster.gridZ)

        -- 漂字: 法术名
        FT.ShowSkillName(caster, savedSpell.name .. "!")

        -- 应用治疗
        if result.healAmount and result.healAmount > 0 then
            FT.ShowHeal(target, result.healAmount)
            DnD.Heal(target, result.healAmount)
        end

        -- 应用增益状态效果
        if savedSpell.applyStatus and savedSpell.applyStatus ~= "" then
            SE.Apply(target, savedSpell.applyStatus, {
                duration = savedSpell.statusDuration or 10,
                source = caster.name,
                concentration = savedSpell.concentration or false,
                casterRef = caster,
            })
        end

        -- 专注追踪
        if savedSpell.concentration then
            SE.StartConcentration(caster, savedSpell.applyStatus or savedSpell.name, {target})
        end

        BM.Log(result.log)
        if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
        if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end

        BM.SetState(BM.STATE.SELECT_ACTION)
    end

    -- 尝试触发法术反制链 (敌人可以反制增益法术)
    local chainStarted = RS.CheckAndStartChain(caster, savedSpell, savedCastLevel, target, BM.characters,
        function(countered)
            if countered then
                BM.Log(string.format("%s 的 %s 被反制!", caster.name, savedSpell.name))
                if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            else
                resolveSupport()
            end
        end)

    if not chainStarted then
        resolveSupport()
    end
end

-- ============================================================================
-- 多目标选择处理
-- ============================================================================

---多目标点击处理
function BM.HandleMultiTargetClick(gx, gz)
    local c = BM.currentCharacter
    local spell = BM.selectedSpell
    if not spell then return end

    local target = Grid.GetUnitAt(gx, gz)
    if not target then
        BM.Log("该格子没有目标")
        return
    end
    if not target.alive then
        BM.Log("目标已死亡")
        return
    end

    -- 射程检查
    local dist = Grid.Distance(c.gridX, c.gridZ, target.gridX, target.gridZ)
    if dist > (spell.range or 999) then
        BM.Log("目标超出射程!")
        return
    end

    -- 阵营检查
    local isAllySpell = (spell.type == "heal" or spell.type == "buff")
    if isAllySpell then
        if target.team ~= c.team then
            BM.Log("只能对友军使用!")
            return
        end
    else
        if target.team == c.team then
            BM.Log("不能攻击友军!")
            return
        end
    end

    -- 重复选择检查
    if not BM.allowDuplicateTargets then
        for _, t in ipairs(BM.selectedTargets) do
            if t == target then
                BM.Log(target.name .. " 已经被选择!")
                return
            end
        end
    end

    -- 添加到已选列表
    table.insert(BM.selectedTargets, target)
    BM.Log(string.format("选择目标: %s (%d/%d)",
        target.name, #BM.selectedTargets, BM.maxTargetCount))

    -- 显示漂字序号
    FT.ShowSkillName(target, string.format("%d/%d", #BM.selectedTargets, BM.maxTargetCount))

    -- 更新 UI 计数器
    if BM.onStateChange then
        BM.onStateChange(BM.STATE.CHOOSE_MULTI_TARGET)
    end

    -- 选满自动确认
    if #BM.selectedTargets >= BM.maxTargetCount then
        BM.ResolveMultiTargetSpell()
    end
end

---撤销最近一次多目标选择 (右键)
function BM.UndoLastMultiTarget()
    if BM.state ~= BM.STATE.CHOOSE_MULTI_TARGET then return end
    if #BM.selectedTargets == 0 then
        -- 没有已选目标，执行完整取消
        BM.CancelAction()
        return
    end

    local removed = table.remove(BM.selectedTargets)
    BM.Log(string.format("取消选择: %s (%d/%d)",
        removed.name, #BM.selectedTargets, BM.maxTargetCount))

    -- 更新 UI 计数器
    if BM.onStateChange then
        BM.onStateChange(BM.STATE.CHOOSE_MULTI_TARGET)
    end
end

---执行多目标法术
function BM.ResolveMultiTargetSpell()
    local c = BM.currentCharacter
    local spell = BM.selectedSpell
    local castLevel = BM.selectedCastLevel or spell.level or 0
    local targets = BM.selectedTargets

    -- 先检查动作可用性（避免法术位被白白消耗）
    if spell.isBonusAction then
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用奖励动作")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    else
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        if c.usedSpellSlotThisTurn then
            BM.Log(c.name .. " 本回合已使用过法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        if not DnD.ConsumeSpellSlot(c, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        c.usedSpellSlotThisTurn = true
    end

    -- 消耗动作
    if spell.isBonusAction then
        c.hasBonusAction = false
    else
        c.hasAction = false
    end

    local savedSpell = spell
    local savedCastLevel = castLevel
    local savedTargets = targets
    BM.selectedWeapon = nil
    BM.selectedSpell = nil
    BM.selectedTargets = {}
    BM.maxTargetCount = 0

    ---实际执行多目标法术 (异步动画链: 逐目标播放投射物 → 伤害动画 → 死亡处理)
    local function resolveMulti()
        Grid.ClearHighlights()
        Grid.ShowSelectedTile(c.gridX, c.gridZ)
        FT.ShowSkillName(c, savedSpell.name .. "!")

        BM.EnterAnimating(BM.STATE.SELECT_ACTION)

        -- 对于飞弹/射线类多目标: 每次调用只处理 1 发
        local perTargetSpell = savedSpell
        if savedSpell.type == "auto_hit" and savedSpell.missiles and savedSpell.missiles > 1 then
            perTargetSpell = {}
            for k, v in pairs(savedSpell) do perTargetSpell[k] = v end
            perTargetSpell.missiles = 1
            perTargetSpell.upcastMissiles = nil  -- 升环飞弹已在 maxTargets 中体现
        elseif savedSpell.type == "multi_attack" and savedSpell.beams and savedSpell.beams > 1 then
            perTargetSpell = {}
            for k, v in pairs(savedSpell) do perTargetSpell[k] = v end
            perTargetSpell.beams = 1
            perTargetSpell.upcastBeams = nil
        end

        -- 预先计算所有目标的施法结果
        local results = {}
        for i, target in ipairs(savedTargets) do
            results[i] = DnD.CastSpell(c, perTargetSpell, target, savedCastLevel)
        end

        -- 异步链式处理: 逐个目标播放投射物 → 伤害/死亡动画
        local targetIndex = 0
        local function processNextTarget()
            targetIndex = targetIndex + 1
            if targetIndex > #savedTargets then
                -- 所有目标处理完毕
                -- 专注追踪 (多目标): 记录所有目标
                if savedSpell.concentration then
                    SE.StartConcentration(c, savedSpell.applyStatus or savedSpell.name, savedTargets)
                end
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                if not BM.CheckVictory() then
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end
                return
            end

            local target = savedTargets[targetIndex]
            local result = results[targetIndex]

            -- 当前目标的伤害/效果回调 (投射物命中后执行)
            local function onProjectileHit()
                BM.Log(result.log)

                -- 应用状态效果
                if result.hit and savedSpell.applyStatus and savedSpell.applyStatus ~= "" then
                    SE.Apply(target, savedSpell.applyStatus, {
                        duration = savedSpell.statusDuration or 10,
                        source = c.name,
                        concentration = savedSpell.concentration or false,
                        casterRef = c,
                    })
                end

                if result.hit and result.damage and result.damage > 0 then
                    FT.ShowDamage(target, result.damage, 0, savedSpell.damageType, result.critical)
                    BM.ApplyDamageWithAnim(target, result.damage, function()
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                        processNextTarget()
                    end, nil, c)
                elseif result.healAmount and result.healAmount > 0 then
                    FT.ShowHeal(target, result.healAmount)
                    DnD.Heal(target, result.healAmount)
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    processNextTarget()
                else
                    if not result.hit then
                        FT.ShowMiss(target)
                    end
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    processNextTarget()
                end
            end

            -- 播放投射物动画 (按法术类型分派)
            if savedSpell.type == "auto_hit" then
                VFX.AnimateMagicMissile(c, target, 1, onProjectileHit)
            elseif savedSpell.type == "multi_attack" then
                VFX.AnimateProjectile(c, target, 0.8, 0.3, 0.1, onProjectileHit)
            elseif savedSpell.type == "melee_touch" then
                VFX.AnimateMelee(c, target, function()
                    VFX.AnimateSpellFlash(target.node.position, 0.3, 0.7, 1.0, onProjectileHit)
                end)
            elseif savedSpell.type == "save" then
                VFX.AnimateSpellFlash(target.node.position, 0.5, 0.2, 0.8, onProjectileHit)
            else
                VFX.AnimateProjectile(c, target, 0.5, 0.3, 0.9, onProjectileHit)
            end
        end

        -- 启动链式处理
        processNextTarget()
    end

    -- 尝试触发法术反制链
    local chainStarted = RS.CheckAndStartChain(c, savedSpell, savedCastLevel,
        savedTargets[1], BM.characters,
        function(countered)
            if countered then
                BM.Log(string.format("%s 的 %s 被反制!", c.name, savedSpell.name))
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            else
                resolveMulti()
            end
        end)

    if not chainStarted then
        resolveMulti()
    end
end

-- ============================================================================
-- 传送法术 (迷踪步等)
-- ============================================================================

function BM.HandleTeleportSpell(caster, spell, targetGX, targetGZ)
    BM.Log(string.format("[Teleport] 开始: %s 施放 %s, 目标格(%d,%d), atWill=%s, isBonusAction=%s, teleportRange=%s",
        caster.name, spell.name, targetGX, targetGZ,
        tostring(spell.atWill), tostring(spell.isBonusAction), tostring(spell.teleportRange)))
    BM.Log(string.format("[Teleport] selectedSpellType=%s, selectedCastLevel=%s, hasBonusAction=%s, hasAction=%s",
        tostring(BM.selectedSpellType), tostring(BM.selectedCastLevel),
        tostring(caster.hasBonusAction), tostring(caster.hasAction)))

    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 先检查动作可用性（避免法术位被白白消耗）
    if spell.isBonusAction then
        if not caster.hasBonusAction then
            BM.Log(caster.name .. " 已使用奖励动作")
            Grid.ClearHighlights()
            Grid.ShowSelectedTile(caster.gridX, caster.gridZ)
            BM.selectedSpell = nil
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    else
        if not caster.hasAction then
            BM.Log(caster.name .. " 已使用行动")
            Grid.ClearHighlights()
            Grid.ShowSelectedTile(caster.gridX, caster.gridZ)
            BM.selectedSpell = nil
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        -- PHB5R: 每回合仅能消耗一个法术位
        if caster.usedSpellSlotThisTurn then
            BM.Log(caster.name .. " 本回合已使用过法术位!")
            Grid.ClearHighlights()
            Grid.ShowSelectedTile(caster.gridX, caster.gridZ)
            BM.selectedSpell = nil
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        if not DnD.ConsumeSpellSlot(caster, castLevel) then
            BM.Log("没有可用法术位!")
            Grid.ClearHighlights()
            Grid.ShowSelectedTile(caster.gridX, caster.gridZ)
            BM.selectedSpell = nil
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
        caster.usedSpellSlotThisTurn = true
    end

    -- 消耗动作
    if spell.isBonusAction then
        caster.hasBonusAction = false
    else
        caster.hasAction = false
    end

    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    Grid.ClearHighlights()

    -- 漂字: 法术名
    FT.ShowSkillName(caster, spell.name .. "!")

    -- 移动单位
    Grid.RemoveUnit(caster.gridX, caster.gridZ)
    local oldGX, oldGZ = caster.gridX, caster.gridZ
    caster.gridX = targetGX
    caster.gridZ = targetGZ
    if Grid.cells[targetGX] and Grid.cells[targetGX][targetGZ] then
        Grid.cells[targetGX][targetGZ].occupant = caster
    end

    -- 动画: 瞬移闪烁
    BM.EnterAnimating(BM.STATE.SELECT_ACTION)
    BM.Log(string.format("%s 施放 %s! 传送到 (%d,%d)",
        caster.name, spell.name, targetGX, targetGZ))

    local targetWorld = Grid.GridToWorld(targetGX, targetGZ)
    if caster.node then
        -- 简单传送: 先隐藏 → 移动 → 再显示
        local origY = caster.node.position.y
        caster.node.position = Vector3(caster.node.position.x, -10, caster.node.position.z)

        VFX.Enqueue({
            update = function(dt)
                -- 延迟一小段后出现在新位置
                caster.node.position = Vector3(targetWorld.x, origY, targetWorld.z)
                return true
            end,
            onComplete = function()
                Grid.ShowSelectedTile(caster.gridX, caster.gridZ)
                if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            end,
        })
    else
        Grid.ShowSelectedTile(caster.gridX, caster.gridZ)
        if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
        BM.SetState(BM.STATE.SELECT_ACTION)
    end
end

-- ============================================================================
-- 伤害应用
-- ============================================================================

function BM.ApplyDamageWithAnim(target, damage, onComplete, isCrit, attacker)
    local result = DnD.ApplyDamage(target, damage, isCrit)

    if result == "dead" then
        BM.Log(target.name .. " 被击败!")
        -- 死亡时打断专注
        if SE.IsConcentrating(target) then
            SE.BreakConcentration(target)
        end
        VFX.AnimateDamage(target, function()
            VFX.AnimateDeath(target, function()
                Grid.RemoveUnit(target.gridX, target.gridZ)
                BM.RemoveFromTurnOrder(target)
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                -- 鬼婆死亡: 更新集会
                if target.isHag then BM.UpdateCovenStatus() end
                if onComplete then onComplete() end
            end)
        end, attacker)
    elseif result == "dying" then
        BM.Log(target.name .. " 倒下了, 陷入濒死状态!")
        -- 濒死时打断专注
        if SE.IsConcentrating(target) then
            SE.BreakConcentration(target)
        end
        VFX.AnimateDamage(target, function()
            -- 濒死: 不移除出回合顺序, 留在原地做死亡豁免
            if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
            if onComplete then onComplete() end
        end, attacker)
    else
        -- 受伤时专注检定
        if SE.IsConcentrating(target) then
            local broken, concLog = SE.ConcentrationCheck(target, damage)
            if concLog then BM.Log(concLog) end
        end
        VFX.AnimateDamage(target, function()
            if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
            if onComplete then onComplete() end
        end, attacker)
    end
end

-- ============================================================================
-- 回合结束
-- ============================================================================

function BM.EndTurn()
    Grid.ClearHighlights()

    -- 回合末状态效果豁免
    local endLogs = SE.OnTurnEnd(BM.currentCharacter)
    for _, msg in ipairs(endLogs) do
        BM.Log(msg)
    end

    BM.Log(BM.currentCharacter.name .. " 结束回合")
    BM.NextTurn()
end

-- ============================================================================
-- AI 系统 (基础鬼婆 AI)
-- ============================================================================

function BM.StartAITurn()
    BM.SetState(BM.STATE.ENEMY_THINKING)
    BM.aiActions = BM.PlanHagActions(BM.currentCharacter)
    BM.aiActionIndex = 0
    BM.aiTimer = 0
    BM.aiWaitingForAnim = false
    BM._aiStuckTimer = 0  -- 卡死检测计时器

    -- [DEBUG] AI 行动计划详情
    print(string.format("[AI-DEBUG] StartAITurn: %s, 共 %d 个行动",
        BM.currentCharacter.name, #BM.aiActions))
    for i, a in ipairs(BM.aiActions) do
        local info = a.type
        if a.target then info = info .. " → " .. (a.target.name or "?") end
        if a.weapon then info = info .. " w/" .. (a.weapon.name or "?") end
        print(string.format("[AI-DEBUG]   行动[%d]: %s", i, info))
    end
    print(string.format("[AI-DEBUG]   hasAction=%s, attacksLeft=%s, movementLeft=%s, weapons=%s",
        tostring(BM.currentCharacter.hasAction),
        tostring(BM.currentCharacter.attacksLeft),
        tostring(BM.currentCharacter.movementLeft),
        tostring(BM.currentCharacter.weapons and #BM.currentCharacter.weapons or "nil")))
end

-- ============================================================================
-- AI 辅助: 查找/判断函数
-- ============================================================================

---在集会法术列表中查找法术
function BM.FindCovenSpell(hag, name)
    if hag.covenSpells then
        for _, s in ipairs(hag.covenSpells) do
            if s.name == name then return s end
        end
    end
    return nil
end

---检查集会是否有指定等级的法术位
function BM.HasCovenSlot(level)
    return BM.covenSlots and BM.covenSlots[level] and BM.covenSlots[level].cur > 0
end

---获取指定范围内的玩家列表
function BM.GetPlayersInRange(gx, gz, range)
    local result = {}
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive then
            local d = Grid.Distance(gx, gz, c.gridX, c.gridZ)
            if d <= range then
                table.insert(result, c)
            end
        end
    end
    return result
end

---获取所有存活玩家
function BM.GetAlivePlayers()
    local result = {}
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive then
            table.insert(result, c)
        end
    end
    return result
end

---找到HP最低的玩家
function BM.FindLowestHPPlayer()
    local lowest = nil
    local lowestHP = 9999
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive and c.currentHP < lowestHP then
            lowestHP = c.currentHP
            lowest = c
        end
    end
    return lowest, lowestHP
end

---检查目标是否有指定状态效果
function BM.HasStatus(character, statusType)
    if character.statusEffects then
        for _, eff in ipairs(character.statusEffects) do
            if eff.type == statusType then return true end
        end
    end
    return false
end

---找到没有指定状态的最近玩家
function BM.FindNearestPlayerWithout(hag, statusType)
    local best = nil
    local bestDist = 999
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive and not BM.HasStatus(c, statusType) then
            local d = Grid.Distance(hag.gridX, hag.gridZ, c.gridX, c.gridZ)
            if d < bestDist then
                bestDist = d
                best = c
            end
        end
    end
    return best, bestDist
end

---找到有指定状态的最近玩家
function BM.FindNearestPlayerWith(hag, statusType)
    local best = nil
    local bestDist = 999
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive and BM.HasStatus(c, statusType) then
            local d = Grid.Distance(hag.gridX, hag.gridZ, c.gridX, c.gridZ)
            if d < bestDist then
                bestDist = d
                best = c
            end
        end
    end
    return best, bestDist
end

---计算某点 AoE 能覆盖多少玩家
function BM.CountPlayersInAoE(gx, gz, radius)
    local count = 0
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive then
            local d = Grid.Distance(gx, gz, c.gridX, c.gridZ)
            if d <= radius then count = count + 1 end
        end
    end
    return count
end

---找到闪电箭最佳方向 (覆盖最多玩家的直线)
function BM.FindBestLightningTarget(hag)
    local players = BM.GetAlivePlayers()
    local bestTarget = nil
    local bestCount = 0
    -- 简化: 以每个玩家为目标, 计算从施法者到目标直线上命中多少人
    for _, target in ipairs(players) do
        local count = 0
        local dx = target.gridX - hag.gridX
        local dz = target.gridZ - hag.gridZ
        local dist = Grid.Distance(hag.gridX, hag.gridZ, target.gridX, target.gridZ)
        if dist > 0 then
            for _, other in ipairs(players) do
                -- 粗略判断: 目标和其他玩家的距离 <= 2 视为在直线上
                local crossDist = Grid.Distance(other.gridX, other.gridZ, target.gridX, target.gridZ)
                if crossDist <= 2 then
                    count = count + 1
                end
            end
        end
        if count > bestCount then
            bestCount = count
            bestTarget = target
        end
    end
    return bestTarget, bestCount
end

---查找有增益状态可解除的玩家
function BM.FindPlayerWithBuff(hag)
    local buffTypes = {"blessed", "shield_of_faith", "haste", "mirror_image", "spirit_guardians", "freedom_of_movement", "aided"}
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and c.alive and c.statusEffects then
            for _, eff in ipairs(c.statusEffects) do
                for _, bt in ipairs(buffTypes) do
                    if eff.type == bt then
                        return c, eff.type
                    end
                end
            end
        end
    end
    return nil, nil
end

-- ============================================================================
-- 鬼婆 AI 行动规划 (完整决策树)
-- ============================================================================

---鬼婆 AI 行动规划
function BM.PlanHagActions(hag)
    local actions = {}

    local nearest, nearestDist = BM.FindNearestEnemy(hag)
    if not nearest then
        table.insert(actions, {type = "end"})
        return actions
    end

    -- ========== 夜鬼婆 Hesta: 核心施法者 ==========
    if hag.class == "NightHag" then
        BM.PlanNightHagActions(hag, actions, nearest, nearestDist)

    -- ========== 绿鬼婆 Mogra: 控场/隐身侧翼 ==========
    elseif hag.class == "GreenHag" then
        BM.PlanGreenHagActions(hag, actions, nearest, nearestDist)

    -- ========== 海鬼婆 Sallis: 恐惧/爆发 ==========
    elseif hag.class == "SeaHag" then
        BM.PlanSeaHagActions(hag, actions, nearest, nearestDist)

    -- 通用 fallback
    else
        BM.PlanGenericEnemyActions(hag, actions, nearest, nearestDist)
    end

    table.insert(actions, {type = "end"})
    return actions
end

-- ============================================================================
-- 通用敌人 AI (非鬼婆怪物)
-- ============================================================================
-- 优先级:
--   1. 近战范围内 → 直接攻击
--   2. 移动后能到近战范围 → 移动 + 攻击
--   3. 移动不够但有动作点 → 疾走 + 移动
--   4. 疾走后仍够不到 → 改用远程武器/法术攻击
--   5. 无远程能力 → 尽量靠近
-- ============================================================================

function BM.PlanGenericEnemyActions(enemy, actions, nearest, nearestDist)
    local meleeWeapon = nil
    local rangedWeapon = nil
    local rangedSpell = nil

    -- 分析武器: 区分近战和远程
    if enemy.weapons then
        for _, w in ipairs(enemy.weapons) do
            local r = w.range or 1
            if r <= 1.5 then
                if not meleeWeapon then meleeWeapon = w end
            else
                if not rangedWeapon or r > (rangedWeapon.range or 0) then
                    rangedWeapon = w
                end
            end
        end
    end

    -- 查找可用远程法术 (戏法优先, 不消耗资源)
    if enemy.cantrips then
        for _, s in ipairs(enemy.cantrips) do
            if s.range and s.range > 1 and s.type ~= "utility" and s.type ~= "buff" then
                rangedSpell = s
                break
            end
        end
    end

    local primaryWeapon = enemy.weapons and enemy.weapons[1] or nil
    local primaryRange = primaryWeapon and (primaryWeapon.range or 1) or 1
    local isMeleeEnemy = primaryRange <= 1.5

    -- 情况1: 已在近战范围内
    if nearestDist <= 1.5 then
        local weapon = meleeWeapon or primaryWeapon
        if weapon then
            table.insert(actions, {type = "attack", weapon = weapon, target = nearest})
        end
        return
    end

    -- 情况2: 远程怪物 (主武器射程 > 1.5)
    if not isMeleeEnemy and primaryWeapon then
        if nearestDist <= primaryRange then
            -- 已在射程内 → 直接攻击
            table.insert(actions, {type = "ranged_attack", weapon = primaryWeapon, target = nearest})
        else
            -- 超出射程 → 移动靠近后攻击
            table.insert(actions, {type = "move_toward", target = nearest})
            table.insert(actions, {type = "ranged_attack", weapon = primaryWeapon, target = nearest})
        end
        return
    end

    -- 情况3: 近战怪物，移动力足够到达目标 (预估: 移动力 >= 距离 - 1)
    local moveNeeded = nearestDist - 1  -- 需要移动到邻格
    if enemy.movementLeft >= moveNeeded then
        table.insert(actions, {type = "move_toward", target = nearest})
        table.insert(actions, {type = "attack_nearest"})
        return
    end

    -- 情况4: 移动力不够 → 尝试疾走
    if enemy.hasAction then
        local totalMoveAfterDash = enemy.movementLeft + enemy.speed
        if totalMoveAfterDash >= moveNeeded then
            -- 疾走后移动力足够到达 → 疾走 + 移动
            table.insert(actions, {type = "dash"})
            table.insert(actions, {type = "move_toward", target = nearest})
            return  -- 疾走消耗了动作, 无法攻击
        else
            -- 疾走后仍不够, 但有远程手段 → 移动 + 远程攻击
            if rangedWeapon and nearestDist <= (rangedWeapon.range or 1) then
                table.insert(actions, {type = "move_toward", target = nearest})
                table.insert(actions, {type = "ranged_attack", weapon = rangedWeapon, target = nearest})
                return
            end
            if rangedSpell and nearestDist <= (rangedSpell.range or 1) then
                table.insert(actions, {type = "move_toward", target = nearest})
                table.insert(actions, {type = "cast_spell", spell = rangedSpell, target = nearest, castLevel = 0})
                return
            end
            -- 没有远程手段 → 疾走尽量靠近
            table.insert(actions, {type = "dash"})
            table.insert(actions, {type = "move_toward", target = nearest})
            return
        end
    end

    -- 情况5: 没有动作 (不应该发生在回合开始) → 尽量移动
    table.insert(actions, {type = "move_toward", target = nearest})
end

-- ============================================================================
-- 夜鬼婆 AI 决策树
-- ============================================================================
-- 优先级:
--   1. 力墙术 分割 2+ 玩家群
--   2. 降咒 未被诅咒的近战目标
--   3. 支配人类 HP<30 玩家
--   4. 以太化 自身HP<40 逃跑
--   5. 默认: 闪电束 (最多目标) 或 魔法飞弹(随意)
--   奖励动作: 以太步调整位置保持集会联结
-- ============================================================================

function BM.PlanNightHagActions(hag, actions, nearest, nearestDist)
    local covenOK = BM.covenActive

    -- 紧急: HP<30 以太化逃跑
    if hag.currentHP < 30 then
        local planeShift = BM.FindSpellByName(hag, "位面转移")
        if planeShift and planeShift.uses and planeShift.uses > 0 then
            BM.Log("!! " .. hag.name .. " 感到危险, 准备以太逃脱!")
            table.insert(actions, {type = "cast_personal_spell", spell = planeShift})
            return
        end
        -- 没有位面转移可用, 尝试以太化 (当做 move_away)
        table.insert(actions, {type = "move_away"})
    end

    -- === 战术移动: 保持与玩家中等距离 (6-8格), 远则靠近, 近则后退 ===
    local idealDist = 7  -- 理想距离: 远程施法安全距离
    local moved = false
    if hag.movementLeft >= 1 then
        if nearestDist <= 2.5 then -- 欧几里得: 约2格范围内视为"太近"
            -- 太近 → 后退保持距离
            table.insert(actions, {type = "move_away"})
            moved = true
        elseif nearestDist > 10 then
            -- 太远 → 靠近到施法范围内 (保持联结30尺=6格)
            table.insert(actions, {type = "move_toward", target = nearest})
            moved = true
        end
    end

    -- 优先级1: 力墙术分割战场 (需要5环集会位 + 2+玩家聚集)
    if covenOK and hag.hasAction and BM.HasCovenSlot(5) then
        local players = BM.GetAlivePlayers()
        -- 检查是否有2+玩家相距<=3格 (聚集)
        local grouped = false
        for i = 1, #players do
            for j = i + 1, #players do
                local d = Grid.Distance(players[i].gridX, players[i].gridZ,
                                       players[j].gridX, players[j].gridZ)
                if d <= 3 then grouped = true; break end
            end
            if grouped then break end
        end

        if grouped then
            local wallSpell = BM.FindCovenSpell(hag, "力墙术")
            if wallSpell then
                table.insert(actions, {type = "cast_coven_spell", spell = wallSpell, target = nearest, castLevel = 5})
                return
            end
        end
    end

    -- 优先级2: 支配人类 HP<30 的玩家 (需5环集会位, 远程)
    if covenOK and hag.hasAction and BM.HasCovenSlot(5) then
        local lowHP, hp = BM.FindLowestHPPlayer()
        if lowHP and hp < 30 then
            local domSpell = BM.FindCovenSpell(hag, "支配人类")
            if domSpell then
                table.insert(actions, {type = "cast_coven_spell", spell = domSpell, target = lowHP, castLevel = 5})
                return
            end
        end
    end

    -- 优先级3: 闪电箭 (瞄准最多目标线, 需3环集会位, 降低触发阈值到1)
    if covenOK and hag.hasAction and BM.HasCovenSlot(3) then
        local lbTarget, lbCount = BM.FindBestLightningTarget(hag)
        if lbTarget and lbCount >= 1 then
            local lbSpell = BM.FindCovenSpell(hag, "闪电箭")
            if lbSpell then
                table.insert(actions, {type = "cast_coven_aoe", spell = lbSpell,
                    targetX = lbTarget.gridX, targetZ = lbTarget.gridZ, castLevel = 3})
                return
            end
        end
    end

    -- 优先级4: 降咒 未被诅咒的玩家 (需4环集会位, 触摸范围 → 先移动)
    if covenOK and hag.hasAction and BM.HasCovenSlot(4) then
        local uncursed, uncursedDist = BM.FindNearestPlayerWithout(hag, "bestow_curse")
        if uncursed then
            local curseSpell = BM.FindCovenSpell(hag, "降咒")
            if curseSpell then
                if uncursedDist <= 1.5 then -- 欧几里得: 对角线√2≈1.414
                    table.insert(actions, {type = "cast_coven_spell", spell = curseSpell, target = uncursed, castLevel = 4})
                    return
                elseif not moved and hag.movementLeft >= 1 then
                    -- 先移动接近, 然后降咒
                    table.insert(actions, {type = "move_toward", target = uncursed})
                    table.insert(actions, {type = "cast_coven_spell", spell = curseSpell, target = uncursed, castLevel = 4})
                    return
                end
            end
        end
    end

    -- 默认: 魔法飞弹 (随意, 不消耗法术位)
    if hag.hasAction and nearest then
        local mmSpell = BM.FindSpellByName(hag, "魔法飞弹")
        if mmSpell then
            table.insert(actions, {type = "cast_spell", spell = mmSpell, target = nearest, castLevel = 0})
        end
    end
end

-- ============================================================================
-- 绿鬼婆 AI 决策树
-- ============================================================================
-- 优先级:
--   1. 隐身状态 + 孤立玩家 → 偷袭 (死亡之触/利爪)
--   2. 解除魔法 → 移除玩家增益 (需3环集会位)
--   3. 镜影术自保 (可见且没有镜像)
--   4. 降咒 未被诅咒目标 (需3环集会位)
--   5. 默认: 利爪近战 / 隐身潜行
-- ============================================================================

function BM.PlanGreenHagActions(hag, actions, nearest, nearestDist)
    local covenOK = BM.covenActive
    local isInvisible = BM.HasStatus(hag, "invisible")

    -- 紧急: 集会破裂 → 隐身逃跑
    if not covenOK and hag.currentHP < hag.maxHP * 0.5 then
        local invisSpell = BM.FindSpellByName(hag, "隐身术")
        if invisSpell and invisSpell.uses and invisSpell.uses > 0 then
            table.insert(actions, {type = "cast_self_spell", spell = invisSpell})
            table.insert(actions, {type = "move_away"})
            return
        end
        table.insert(actions, {type = "move_away"})
        return
    end

    -- === 开场策略: 如果不隐身且有隐身术可用 → 先隐身 + 潜行到侧翼 ===
    if not isInvisible then
        local invisSpell = BM.FindSpellByName(hag, "隐身术")
        if invisSpell and invisSpell.uses and invisSpell.uses > 0 then
            table.insert(actions, {type = "cast_self_spell", spell = invisSpell})
            -- 隐身后移动到玩家侧翼
            local isolated = BM.FindIsolatedPlayer()
            if isolated and hag.movementLeft >= 1 then
                table.insert(actions, {type = "move_toward", target = isolated})
            end
            return
        end
    end

    -- 优先级1: 隐身状态 → 潜行到孤立玩家身边偷袭
    if isInvisible then
        local isolated = BM.FindIsolatedPlayer()
        if isolated then
            local dist = Grid.Distance(hag.gridX, hag.gridZ, isolated.gridX, isolated.gridZ)
            if dist <= 1.5 then -- 欧几里得: 对角线√2≈1.414
                -- 在范围内, 直接攻击 (攻击后隐身消失)
                table.insert(actions, {type = "attack", weapon = hag.weapons[1], target = isolated})
                return
            else
                -- 移动接近 (隐身移动, 玩家看不到)
                table.insert(actions, {type = "move_toward", target = isolated})
                -- 到了就攻击, 移动力不够就等下回合
                table.insert(actions, {type = "attack_nearest"})
                return
            end
        end
    end

    -- 优先级2: 解除魔法 (移除玩家增益, 需3环集会位)
    if covenOK and hag.hasAction and BM.HasCovenSlot(3) then
        local buffTarget, buffType = BM.FindPlayerWithBuff(hag)
        if buffTarget then
            local dispelSpell = BM.FindCovenSpell(hag, "解除魔法")
            if dispelSpell then
                table.insert(actions, {type = "cast_coven_spell", spell = dispelSpell, target = buffTarget, castLevel = 3})
                return
            end
        end
    end

    -- 优先级3: 降咒 (需4环集会位, 触摸范围 → 先移动)
    if covenOK and hag.hasAction and BM.HasCovenSlot(4) then
        local uncursed, uncursedDist = BM.FindNearestPlayerWithout(hag, "bestow_curse")
        if uncursed then
            local curseSpell = BM.FindCovenSpell(hag, "降咒")
            if curseSpell then
                if uncursedDist <= 1.5 then -- 欧几里得: 对角线√2≈1.414
                    table.insert(actions, {type = "cast_coven_spell", spell = curseSpell, target = uncursed, castLevel = 4})
                    return
                elseif hag.movementLeft >= 1 then
                    table.insert(actions, {type = "move_toward", target = uncursed})
                    table.insert(actions, {type = "cast_coven_spell", spell = curseSpell, target = uncursed, castLevel = 4})
                    return
                end
            end
        end
    end

    -- 优先级4: 镜影术自保 (暴露后没有镜像)
    if not BM.HasStatus(hag, "mirror_image") then
        local mirrorSpell = BM.FindSpellByName(hag, "镜影术")
        if mirrorSpell and mirrorSpell.uses and mirrorSpell.uses > 0 then
            table.insert(actions, {type = "cast_self_spell", spell = mirrorSpell})
            return
        end
    end

    -- 默认: 利爪近战 (主动推进)
    if nearestDist > 1 and hag.movementLeft >= 1 then
        table.insert(actions, {type = "move_toward", target = nearest})
    end
    table.insert(actions, {type = "attack_nearest"})
end

-- ============================================================================
-- 海鬼婆 AI 决策树
-- ============================================================================
-- 优先级:
--   1. 恐惧外表 → 30ft 内新目标
--   2. 死亡凝视 → 已恐惧目标 (麻痹)
--   3. 冰风暴 → 2+ 聚集玩家 (需4环集会位)
--   4. 利爪 → 麻痹/束缚目标 (自动暴击)
--   5. 保护夜鬼婆 (肉盾)
-- ============================================================================

function BM.PlanSeaHagActions(hag, actions, nearest, nearestDist)
    local covenOK = BM.covenActive

    -- 紧急: 集会破裂 → 狂暴近战冲锋
    if not covenOK then
        if nearestDist > 1 then
            table.insert(actions, {type = "move_toward", target = nearest})
        end
        table.insert(actions, {type = "attack_nearest"})
        return
    end

    -- === 战术移动: 海巫主动向玩家推进, 进入恐惧外表/死亡凝视范围 ===
    local moved = false
    local horrificRange = 6  -- 恐惧外表 30ft = 6格
    if hag.movementLeft >= 1 and nearestDist > horrificRange then
        -- 距离太远, 主动向最近玩家推进
        table.insert(actions, {type = "move_toward", target = nearest})
        moved = true
    end

    -- 优先级1: 恐惧外表 (30ft内有新目标, 移动后重新检测范围)
    local horrificApp = BM.FindFeature(hag, "恐惧外表")
    if horrificApp and horrificApp.uses and horrificApp.uses > 0 then
        -- 如果已移动, 预期到新位置后范围内会有玩家
        local checkRange = horrificApp.range or 6
        local hasUnfrightenedPlayers = false
        for _, c in ipairs(BM.characters) do
            if c.team == "player" and c.alive and not BM.HasStatus(c, "frightened") then
                hasUnfrightenedPlayers = true
                break
            end
        end
        if hasUnfrightenedPlayers then
            local playersInRange = BM.GetPlayersInRange(hag.gridX, hag.gridZ, checkRange)
            if #playersInRange > 0 or moved then
                -- 已在范围内, 或移动后预期进入范围
                table.insert(actions, {type = "horrific_appearance", feature = horrificApp})
                return
            end
        end
    end

    -- 优先级2: 死亡凝视 → 已恐惧目标 (先移动接近)
    local deathGlare = BM.FindFeature(hag, "死亡凝视")
    if deathGlare and hag.hasAction then
        local frightened, fDist = BM.FindNearestPlayerWith(hag, "frightened")
        if frightened then
            local glareRange = deathGlare.range or 6
            if fDist <= glareRange then
                table.insert(actions, {type = "death_glare", feature = deathGlare, target = frightened})
                return
            elseif not moved and hag.movementLeft >= 1 then
                -- 移动接近恐惧目标, 然后凝视
                table.insert(actions, {type = "move_toward", target = frightened})
                table.insert(actions, {type = "death_glare", feature = deathGlare, target = frightened})
                return
            end
        end
    end

    -- 优先级3: 冰风暴 AoE (需4环集会位, 2+玩家聚集)
    if covenOK and hag.hasAction and BM.HasCovenSlot(4) then
        local players = BM.GetAlivePlayers()
        local bestCenter, bestCount = nil, 0
        for _, p in ipairs(players) do
            local count = BM.CountPlayersInAoE(p.gridX, p.gridZ, 4)
            if count > bestCount then
                bestCount = count
                bestCenter = p
            end
        end
        if bestCenter and bestCount >= 2 then
            local iceSpell = BM.FindCovenSpell(hag, "冰风暴")
            if iceSpell then
                table.insert(actions, {type = "cast_coven_aoe", spell = iceSpell,
                    targetX = bestCenter.gridX, targetZ = bestCenter.gridZ, castLevel = 4})
                return
            end
        end
    end

    -- 优先级4: 利爪 → 麻痹/束缚目标 (自动暴击, 先移动)
    local paralyzed, pDist = BM.FindNearestPlayerWith(hag, "paralyzed")
    if not paralyzed then
        paralyzed, pDist = BM.FindNearestPlayerWith(hag, "restrained")
    end
    if paralyzed then
        if pDist > 1 and not moved and hag.movementLeft >= 1 then
            table.insert(actions, {type = "move_toward", target = paralyzed})
        end
        table.insert(actions, {type = "attack_nearest"})
        return
    end

    -- 优先级5: 保护夜鬼婆 + 肉盾 → 移向夜鬼婆附近
    local nightHag = nil
    for _, h in ipairs(BM.hags) do
        if h.isCovenLeader and h.alive then nightHag = h; break end
    end
    if nightHag and not moved then
        local distToLeader = Grid.Distance(hag.gridX, hag.gridZ, nightHag.gridX, nightHag.gridZ)
        if distToLeader > 4 and hag.movementLeft >= 1 then
            table.insert(actions, {type = "move_toward", target = nightHag})
            moved = true
        end
    end

    -- 默认: 利爪攻击最近敌人 (主动推进)
    if nearestDist > 1 and not moved and hag.movementLeft >= 1 then
        table.insert(actions, {type = "move_toward", target = nearest})
    end
    table.insert(actions, {type = "attack_nearest"})
end

---找到最孤立的玩家 (距离队友最远的)
function BM.FindIsolatedPlayer()
    local players = BM.GetAlivePlayers()
    if #players < 2 then return players[1] end

    local bestPlayer = nil
    local bestMinAllyDist = 0

    for _, p in ipairs(players) do
        local minAllyDist = 999
        for _, other in ipairs(players) do
            if other ~= p then
                local d = Grid.Distance(p.gridX, p.gridZ, other.gridX, other.gridZ)
                if d < minAllyDist then minAllyDist = d end
            end
        end
        if minAllyDist > bestMinAllyDist then
            bestMinAllyDist = minAllyDist
            bestPlayer = p
        end
    end
    return bestPlayer
end

function BM.UpdateAI(dt)
    -- 反制弹窗延迟关闭计时器
    if BM._reactionCloseTimer then
        BM._reactionCloseTimer = BM._reactionCloseTimer - dt
        if BM._reactionCloseTimer <= 0 then
            BM._reactionCloseTimer = nil
            if BM.onReactionChain then BM.onReactionChain(nil, "end") end
            -- 弹框关闭后, 执行暂存的法术结算回调
            if RS.pendingResolved then
                local fn = RS.pendingResolved
                local arg = RS.pendingResolvedArg
                RS.pendingResolved = nil
                RS.pendingResolvedArg = nil
                fn(arg)
            end
        end
    end

    if BM.state ~= BM.STATE.ENEMY_THINKING then return end

    -- [DEBUG] 卡死检测: 超过 15 秒强制结束回合
    BM._aiStuckTimer = (BM._aiStuckTimer or 0) + dt
    if BM._aiStuckTimer > 15 then
        print(string.format("[AI-DEBUG] !! 卡死检测触发 !! aiActionIndex=%d, aiWaitingForAnim=%s, VFX.IsAnimating=%s, aiTimer=%.2f",
            BM.aiActionIndex, tostring(BM.aiWaitingForAnim), tostring(VFX.IsAnimating()), BM.aiTimer))
        BM.aiWaitingForAnim = false
        BM._aiStuckTimer = 0
        BM.EndTurn()
        return
    end

    if BM.aiWaitingForAnim then
        if not VFX.IsAnimating() then
            print(string.format("[AI-DEBUG] 动画等待结束 (VFX已完成), aiActionIndex=%d", BM.aiActionIndex))
            BM.aiWaitingForAnim = false
            BM.aiTimer = 0
        else
            return
        end
    end

    BM.aiTimer = BM.aiTimer + dt
    if BM.aiTimer < BM.aiDelay then return end
    BM.aiTimer = 0

    BM.aiActionIndex = BM.aiActionIndex + 1
    local action = BM.aiActions[BM.aiActionIndex]
    if not action then
        print(string.format("[AI-DEBUG] 行动列表越界 (index=%d, total=%d), 结束回合",
            BM.aiActionIndex, #BM.aiActions))
        BM.EndTurn()
        return
    end

    local hag = BM.currentCharacter
    BM._aiStuckTimer = 0  -- 成功推进, 重置卡死计时器

    -- [DEBUG] 每次执行 action 时打印
    print(string.format("[AI-DEBUG] 执行行动[%d/%d]: type=%s, hasAction=%s, attacksLeft=%s, movLeft=%.1f, waitAnim=%s",
        BM.aiActionIndex, #BM.aiActions, action.type,
        tostring(hag.hasAction), tostring(hag.attacksLeft),
        hag.movementLeft or 0, tostring(BM.aiWaitingForAnim)))

    if action.type == "attack" then
        local canAttack = hag.hasAction or (hag.attacksLeft and hag.attacksLeft > 0)
        if canAttack and action.target and action.target.alive then
            BM.AIAttack(hag, action.weapon, action.target)
        else
            print(string.format("[AI-DEBUG]   attack 跳过: canAttack=%s, target=%s",
                tostring(canAttack), action.target and action.target.name or "nil"))
        end

    elseif action.type == "attack_nearest" then
        local canAttack = hag.hasAction or (hag.attacksLeft and hag.attacksLeft > 0)
        if canAttack then
            local nearest, dist = BM.FindNearestEnemy(hag)
            local weaponRange = hag.weapons and hag.weapons[1] and hag.weapons[1].range or 1
            print(string.format("[AI-DEBUG]   attack_nearest: nearest=%s, dist=%.1f, weaponRange=%d, threshold=%.1f",
                nearest and nearest.name or "nil", dist or -1, weaponRange, weaponRange + 0.5))
            if nearest and nearest.alive and dist <= weaponRange + 0.5 then
                BM.AIAttack(hag, hag.weapons[1], nearest)
            else
                print("[AI-DEBUG]   attack_nearest 跳过: 不在范围内或无目标")
            end
        else
            print("[AI-DEBUG]   attack_nearest 跳过: canAttack=false")
        end

    elseif action.type == "dash" then
        -- AI 疾走: 消耗动作, 增加移动力
        if hag.hasAction then
            hag.hasAction = false
            hag.movementLeft = hag.movementLeft + hag.speed
            BM.Log(string.format("%s 使用疾走! 移动力 +%d, 当前: %d格",
                hag.name, hag.speed, math.floor(hag.movementLeft)))
            FT.ShowSkillName(hag, "疾走!")
            if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
        end

    elseif action.type == "ranged_attack" then
        -- AI 远程武器攻击
        local canAttack = hag.hasAction or (hag.attacksLeft and hag.attacksLeft > 0)
        if canAttack and action.target and action.target.alive then
            local dist = Grid.Distance(hag.gridX, hag.gridZ,
                action.target.gridX, action.target.gridZ)
            local maxRange = action.weapon.rangeMax or action.weapon.range or 1
            if dist <= maxRange + 0.5 then
                BM.AIAttack(hag, action.weapon, action.target)
            end
        end

    elseif action.type == "cast_spell" then
        if hag.hasAction and action.target and action.target.alive then
            BM.AICastSpell(hag, action.spell, action.target, action.castLevel or 0)
        end

    elseif action.type == "cast_coven_spell" then
        -- 集会法术 (单目标, 消耗共享法术位)
        if hag.hasAction and BM.covenActive then
            local level = action.castLevel or action.spell.level
            if BM.HasCovenSlot(level) then
                DnD.ConsumeCovenSlot(BM.covenSlots, level)
                BM.Log(string.format("  [集会法术位] 消耗 %d环 (剩余: %d/%d)",
                    level, BM.covenSlots[level].cur, BM.covenSlots[level].max))
                if BM.onCovenStatusChange then
                    BM.onCovenStatusChange(BM.covenActive, BM.covenSlots)
                end
                if action.target and action.target.alive then
                    BM.AICastSpell(hag, action.spell, action.target, level)
                end
            else
                BM.Log(hag.name .. " 没有可用的 " .. (action.castLevel or "?") .. "环集会法术位!")
            end
        end

    elseif action.type == "cast_coven_aoe" then
        -- 集会 AoE 法术 (消耗共享法术位)
        if hag.hasAction and BM.covenActive then
            local level = action.castLevel or action.spell.level
            if BM.HasCovenSlot(level) then
                DnD.ConsumeCovenSlot(BM.covenSlots, level)
                BM.Log(string.format("  [集会法术位] 消耗 %d环 (剩余: %d/%d)",
                    level, BM.covenSlots[level].cur, BM.covenSlots[level].max))
                if BM.onCovenStatusChange then
                    BM.onCovenStatusChange(BM.covenActive, BM.covenSlots)
                end
                BM.AICastAoE(hag, action.spell, action.targetX, action.targetZ, level)
            else
                BM.Log(hag.name .. " 没有可用的 " .. level .. "环集会法术位!")
            end
        end

    elseif action.type == "cast_self_spell" then
        -- 自身法术 (隐身术等, 消耗 uses)
        if hag.hasAction and action.spell then
            if action.spell.uses and action.spell.uses > 0 then
                action.spell.uses = action.spell.uses - 1
            end
            hag.hasAction = false
            BM.Log(string.format("%s 施放 %s!", hag.name, action.spell.name))
            FT.ShowSkillName(hag, action.spell.name .. "!")
            if action.spell.applyStatus then
                SE.Apply(hag, action.spell.applyStatus, {
                    duration = action.spell.statusDuration or 10,
                    source = hag.name,
                    concentration = action.spell.concentration or false,
                    casterRef = hag,
                })
            end
            -- 隐身/以太化: 播放淡出透明动画
            local status = action.spell.applyStatus
            if status == "invisible" or status == "ethereal" then
                BM.aiWaitingForAnim = true
                VFX.AnimateFade(hag, 0.15, 0.6, function()
                    BM.aiWaitingForAnim = false
                end)
            end
            if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
        end

    elseif action.type == "cast_personal_spell" then
        -- 天生个人法术 (位面转移等, 消耗 uses)
        if hag.hasAction and action.spell then
            if action.spell.uses and action.spell.uses > 0 then
                action.spell.uses = action.spell.uses - 1
            end
            hag.hasAction = false
            BM.Log(string.format("%s 施放 %s! 消失在以太之中...", hag.name, action.spell.name))
            FT.ShowSkillName(hag, action.spell.name .. "!")
            -- 位面转移 = 移除战场
            hag.alive = false
            Grid.RemoveUnit(hag.gridX, hag.gridZ)
            BM.RemoveFromTurnOrder(hag)
            if hag.node then
                hag.node.position = Vector3(hag.node.position.x, -10, hag.node.position.z)
            end
            if hag.isHag then BM.UpdateCovenStatus() end
            if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
            BM.CheckVictory()
        end

    elseif action.type == "death_glare" then
        -- 海鬼婆死亡凝视
        if hag.hasAction and action.target and action.target.alive then
            BM.AIDeathGlare(hag, action.feature, action.target)
        end

    elseif action.type == "move_toward" then
        if hag.movementLeft >= 1.0 and action.target and action.target.alive then
            print(string.format("[AI-DEBUG]   move_toward: 目标=%s(%d,%d), 移动力=%.1f",
                action.target.name, action.target.gridX, action.target.gridZ, hag.movementLeft))
            BM.AIMoveToward(hag, action.target.gridX, action.target.gridZ)
        else
            print(string.format("[AI-DEBUG]   move_toward 跳过: movLeft=%.1f, target=%s",
                hag.movementLeft, action.target and action.target.name or "nil"))
        end

    elseif action.type == "move_away" then
        if hag.movementLeft >= 1.0 then
            BM.AIMoveAway(hag)
        end

    elseif action.type == "horrific_appearance" then
        if hag.hasAction then
            BM.AIHorrificAppearance(hag, action.feature)
        end

    elseif action.type == "end" then
        print("[AI-DEBUG] 执行 end → EndTurn()")
        BM.EndTurn()
        return

    else
        print(string.format("[AI-DEBUG] !! 未知行动类型: '%s', 跳过", tostring(action.type)))
    end
end

---AI 武器攻击
function BM.AIAttack(hag, weapon, target)
    -- 攻击会打破隐身状态
    if SE.Has(hag, "invisible") then
        SE.Remove(hag, "invisible")
        BM.Log(hag.name .. " 攻击后隐身消失!")
        VFX.SetCharacterAlpha(hag, 1.0)
        hag._currentAlpha = 1.0
    end

    local coverBonus = Grid.GetCoverBonus(target.gridX, target.gridZ, hag.gridX, hag.gridZ)
    local effectiveAC = target.ac + coverBonus
    -- 闪避: 对闪避中的目标攻击骰具有劣势
    local advantage = false
    local disadvantage = target.isDodging or false
    -- 武器精通-侵扰(vex)
    if hag.vexTargets and hag.vexTargets[target] then
        advantage = true
        hag.vexTargets[target] = nil
    end
    -- 武器精通-削弱(sap)
    if hag.sapped then
        disadvantage = true
        hag.sapped = false
    end
    -- PHB5R 倒地: 攻击者倒地时攻击检定劣势
    if hag.prone then disadvantage = true end
    -- PHB5R 倒地: 5尺(1格)内攻击倒地目标有优势, 5尺外有劣势
    if target.prone then
        local atkDist = Grid.Distance(hag.gridX, hag.gridZ, target.gridX, target.gridZ)
        if atkDist <= 1 then
            advantage = true
        else
            disadvantage = true
        end
    end
    local result = DnD.AttackRoll(hag, weapon, effectiveAC, advantage, disadvantage)
    -- Extra Attack: 首次攻击时初始化攻击次数并消耗行动，后续额外攻击只递减
    if hag.attacksLeft == 0 then
        hag.attacksLeft = DnD.GetAttacksPerAction(hag)
        hag.hasAction = false
    end
    hag.attacksLeft = hag.attacksLeft - 1

    -- 漂字: 武器名
    FT.ShowSkillName(hag, weapon.name)

    BM.aiWaitingForAnim = true
    local isRanged = weapon.range > 1

    local function onDone()
        if coverBonus > 0 then
            BM.Log(string.format("  (掩护 +%d AC)", coverBonus))
        end
        BM.Log(result.log)
        if result.hit then
            -- 重击: 显示醒目浮动文字
            if result.critical then
                FT.ShowSkillName(hag, "重击!", 255, 50, 50)
            end
            -- 武器精通: 命中后触发精通效果
            local masteryResult = DnD.ApplyWeaponMastery(hag, target, weapon, result)
            if masteryResult then
                BM.Log("  " .. masteryResult.log)
                -- 失衡(topple): 倒地状态显示浮动文字
                if masteryResult.type == "topple" and target.prone then
                    FT.ShowSkillName(target, "倒地!", 255, 165, 0)
                end
            end
            FT.ShowDamage(target, result.damage, 0, weapon.damageType, result.critical)
            BM.ApplyDamageWithAnim(target, result.damage, function()
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.CheckVictory()
                BM.aiWaitingForAnim = false
            end, nil, hag)
        else
            FT.ShowMiss(target)
            -- 武器精通-划伤(graze)
            local grazeResult = DnD.ApplyGraze(hag, target, weapon)
            if grazeResult then
                BM.Log("  " .. grazeResult.log)
                FT.ShowDamage(target, grazeResult.damage, 0, grazeResult.damageType)
                BM.ApplyDamageWithAnim(target, grazeResult.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    BM.CheckVictory()
                    BM.aiWaitingForAnim = false
                end, nil, hag)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.aiWaitingForAnim = false
            end
        end
    end

    if isRanged then
        VFX.AnimateProjectile(hag, target, 0.5, 0.3, 0.5, onDone)
    else
        VFX.AnimateMelee(hag, target, onDone)
    end
end

---AI 施放法术
function BM.AICastSpell(hag, spell, target, castLevel)
    -- 施法会打破隐身状态
    if SE.Has(hag, "invisible") then
        SE.Remove(hag, "invisible")
        BM.Log(hag.name .. " 施法后隐身消失!")
        VFX.SetCharacterAlpha(hag, 1.0)
        hag._currentAlpha = 1.0
    end
    hag.hasAction = false

    ---实际执行 AI 法术
    local function resolveAISpell()
        local result = DnD.CastSpell(hag, spell, target, castLevel)

        -- 漂字: 法术名
        FT.ShowSkillName(hag, spell.name .. "!")

        BM.aiWaitingForAnim = true
        local function onDone()
            BM.Log(result.log)
            -- 状态效果
            if result.hit and spell.applyStatus and spell.applyStatus ~= "" then
                SE.Apply(target, spell.applyStatus, {
                    duration = spell.statusDuration or 10,
                    source = hag.name,
                    saveDC = spell.saveDC or (8 + (hag.spellMod or 0) + (hag.profBonus or 0)),
                    saveType = spell.saveType,
                    concentration = spell.concentration or false,
                    casterRef = hag,
                })
            end
            if result.hit and spell.concentration then
                SE.StartConcentration(hag, spell.applyStatus or spell.name, {target})
            end

            if result.hit and result.damage > 0 then
                -- 多弹伤害漂字
                if result.missiles and result.missiles > 1 then
                    for mi = 0, result.missiles - 1 do
                        local perDmg = math.floor(result.damage / result.missiles)
                        FT.ShowDamage(target, perDmg, mi, spell.damageType, result.critical)
                    end
                else
                    FT.ShowDamage(target, result.damage, 0, spell.damageType, result.critical)
                end
                BM.ApplyDamageWithAnim(target, result.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    BM.CheckVictory()
                    BM.aiWaitingForAnim = false
                end, nil, hag)
            else
                FT.ShowMiss(target)
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.aiWaitingForAnim = false
            end
        end

        if spell.type == "auto_hit" then
            VFX.AnimateMagicMissile(hag, target, result.missiles or 3, onDone)
        elseif spell.type == "multi_attack" then
            -- 多光束: 连续播放 N 个投射物, 最后一个完成时触发回调
            local beamCount = result.beams or spell.beams or 1
            local beamsDone = 0
            for bi = 1, beamCount do
                VFX.AnimateProjectile(hag, target, 0.8, 0.3, 0.1, function()
                    beamsDone = beamsDone + 1
                    if beamsDone >= beamCount then
                        onDone()
                    end
                end)
            end
        else
            VFX.AnimateProjectile(hag, target, 0.5, 0.2, 0.7, onDone)
        end
    end

    -- 尝试触发法术反制链
    local chainStarted = RS.CheckAndStartChain(hag, spell, castLevel, target, BM.characters,
        function(countered)
            if countered then
                BM.Log(string.format("%s 的 %s 被反制!", hag.name, spell.name))
                if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                BM.aiWaitingForAnim = false
            else
                resolveAISpell()
            end
            BM.SetState(BM.STATE.ENEMY_THINKING)
        end)

    if not chainStarted then
        resolveAISpell()
    end
end

---AI 移向目标
function BM.AIMoveToward(hag, targetX, targetZ)
    local reachable = Grid.GetReachableTiles(hag.gridX, hag.gridZ, hag.movementLeft)
    if #reachable == 0 then return end

    local best = nil
    local bestDist = 999
    for _, tile in ipairs(reachable) do
        local d = Grid.Distance(tile.gx, tile.gz, targetX, targetZ)
        if d < bestDist then
            bestDist = d
            best = tile
        end
    end
    if not best then return end

    local path = Grid.FindPath(hag.gridX, hag.gridZ, best.gx, best.gz)
    if not path then path = {{gx = best.gx, gz = best.gz}} end

    local fromGX, fromGZ = hag.gridX, hag.gridZ
    local aoos = BM.CheckOpportunityAttacks(hag, fromGX, fromGZ, path)

    BM.aiWaitingForAnim = true
    if #aoos > 0 then
        BM.ExecuteOpportunityAttacks(hag, aoos, function(stopped, moverDead)
            if moverDead or stopped then
                -- AI 被击杀或被 Sentinel 中止 → 不再移动
                BM.aiWaitingForAnim = false
            else
                -- 从当前位置(触发点)继续移动到目的地
                local remainPath = Grid.FindPath(hag.gridX, hag.gridZ, best.gx, best.gz)
                if not remainPath then remainPath = {{gx = best.gx, gz = best.gz}} end
                BM.DoMove(hag, best.gx, best.gz, remainPath, best.cost, function()
                    BM.aiWaitingForAnim = false
                end)
            end
        end)
    else
        BM.DoMove(hag, best.gx, best.gz, path, best.cost, function()
            BM.aiWaitingForAnim = false
        end)
    end
end

---AI 远离敌人
function BM.AIMoveAway(hag)
    local reachable = Grid.GetReachableTiles(hag.gridX, hag.gridZ, hag.movementLeft)
    if #reachable == 0 then return end

    local bestTile = nil
    local bestMinDist = 0

    for _, tile in ipairs(reachable) do
        local minDist = 999
        for _, c in ipairs(BM.characters) do
            if c.team == "player" and c.alive then
                local d = Grid.Distance(tile.gx, tile.gz, c.gridX, c.gridZ)
                if d < minDist then minDist = d end
            end
        end
        if minDist > bestMinDist then
            bestMinDist = minDist
            bestTile = tile
        end
    end

    if not bestTile then return end

    local path = Grid.FindPath(hag.gridX, hag.gridZ, bestTile.gx, bestTile.gz)
    if not path then path = {{gx = bestTile.gx, gz = bestTile.gz}} end

    local fromGX, fromGZ = hag.gridX, hag.gridZ
    local aoos = BM.CheckOpportunityAttacks(hag, fromGX, fromGZ, path)

    BM.aiWaitingForAnim = true
    if #aoos > 0 then
        BM.ExecuteOpportunityAttacks(hag, aoos, function(stopped, moverDead)
            if moverDead or stopped then
                BM.aiWaitingForAnim = false
            else
                -- 从当前位置(触发点)继续移动到目的地
                local remainPath = Grid.FindPath(hag.gridX, hag.gridZ, bestTile.gx, bestTile.gz)
                if not remainPath then remainPath = {{gx = bestTile.gx, gz = bestTile.gz}} end
                BM.DoMove(hag, bestTile.gx, bestTile.gz, remainPath, bestTile.cost, function()
                    BM.aiWaitingForAnim = false
                end)
            end
        end)
    else
        BM.DoMove(hag, bestTile.gx, bestTile.gz, path, bestTile.cost, function()
            BM.aiWaitingForAnim = false
        end)
    end
end

---AI AoE 法术 (集会法术: 闪电箭, 冰风暴等)
function BM.AICastAoE(hag, spell, centerX, centerZ, castLevel)
    -- 施法会打破隐身状态
    if SE.Has(hag, "invisible") then
        SE.Remove(hag, "invisible")
        BM.Log(hag.name .. " 施法后隐身消失!")
        VFX.SetCharacterAlpha(hag, 1.0)
        hag._currentAlpha = 1.0
    end
    hag.hasAction = false

    local function resolveAoE()
        local shapeParams = BM.BuildAoEShapeParams(spell, hag.gridX, hag.gridZ, centerX, centerZ)
        AoEShapes.SetBounds(Grid.COLS, Grid.ROWS)
        local targets = Grid.GetCharactersInAoE(shapeParams, nil)
        local filteredTargets = {}
        for _, t in ipairs(targets) do
            -- AoE 不伤害友军 (鬼婆)
            if t.team ~= hag.team then
                table.insert(filteredTargets, t)
            end
        end

        FT.ShowSkillName(hag, spell.name .. "!")
        BM.aiWaitingForAnim = true

        BM.Log(string.format("%s 施放集会法术 %s! (形状: %s, 中心: %d,%d)",
            hag.name, spell.name, shapeParams.shape, centerX, centerZ))

        local flashPos = Grid.GridToWorld(centerX, centerZ)
        local fr, fg, fb = 0.3, 0.7, 1.0
        if spell.damageType == "寒冷" or spell.damageType == "钝击" then
            fr, fg, fb = 0.5, 0.8, 1.0
        elseif spell.damageType == "闪电" then
            fr, fg, fb = 0.3, 0.7, 1.0
        end

        VFX.AnimateSpellFlash(flashPos, fr, fg, fb, function()
            if spell.concentration then
                SE.StartConcentration(hag, spell.applyStatus or spell.name, filteredTargets)
            end

            -- 收集所有受伤/死亡目标, 统一播放动画
            local hitTargets = {}
            for _, target in ipairs(filteredTargets) do
                local result = DnD.CastSpell(hag, spell, target, castLevel)
                BM.Log("  " .. result.log)
                if result.hit and spell.applyStatus and spell.applyStatus ~= "" then
                    SE.Apply(target, spell.applyStatus, {
                        duration = spell.statusDuration or 10,
                        source = hag.name,
                        saveDC = spell.saveDC,
                        saveType = spell.saveType,
                        concentration = spell.concentration or false,
                        casterRef = hag,
                    })
                end
                if result.hit and result.damage > 0 then
                    FT.ShowDamage(target, result.damage, 0, spell.damageType, result.critical)
                    local dmgResult = DnD.ApplyDamage(target, result.damage)
                    if dmgResult == "dead" then
                        BM.Log("  " .. target.name .. " 被击败!")
                        if SE.IsConcentrating(target) then SE.BreakConcentration(target) end
                    elseif dmgResult == "dying" then
                        BM.Log("  " .. target.name .. " 倒下了, 陷入濒死状态!")
                        if SE.IsConcentrating(target) then SE.BreakConcentration(target) end
                    end
                    if target.alive and not target.dying and SE.IsConcentrating(target) then
                        local broken, concLog = SE.ConcentrationCheck(target, result.damage)
                        if concLog then BM.Log(concLog) end
                    end
                    table.insert(hitTargets, {target = target, dmgResult = dmgResult})
                elseif not result.hit then
                    FT.ShowMiss(target)
                end
            end

            -- 同步播放所有受击动画 (闪白+震动), 然后处理死亡
            if #hitTargets > 0 then
                local hitChars = {}
                for _, hit in ipairs(hitTargets) do
                    table.insert(hitChars, hit.target)
                end
                VFX.AnimateDamageParallel(hitChars, function()
                    local deadHits = {}
                    for _, hit in ipairs(hitTargets) do
                        if hit.dmgResult == "dead" then
                            table.insert(deadHits, hit)
                        else
                            if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                        end
                    end
                    if #deadHits > 0 then
                        local deadChars = {}
                        for _, hit in ipairs(deadHits) do
                            table.insert(deadChars, hit.target)
                        end
                        VFX.AnimateDeathParallel(deadChars, function()
                            for _, hit in ipairs(deadHits) do
                                Grid.RemoveUnit(hit.target.gridX, hit.target.gridZ)
                                BM.RemoveFromTurnOrder(hit.target)
                                if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                            end
                            if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                            BM.CheckVictory()
                            BM.aiWaitingForAnim = false
                        end)
                    else
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                        BM.CheckVictory()
                        BM.aiWaitingForAnim = false
                    end
                end, hag)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                BM.CheckVictory()
                BM.aiWaitingForAnim = false
            end
        end)
    end

    -- 尝试触发法术反制链
    local chainStarted = RS.CheckAndStartChain(hag, spell, castLevel, nil, BM.characters,
        function(countered)
            if countered then
                BM.Log(string.format("%s 的 %s 被反制!", hag.name, spell.name))
                if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                BM.aiWaitingForAnim = false
            else
                resolveAoE()
            end
            BM.SetState(BM.STATE.ENEMY_THINKING)
        end)

    if not chainStarted then
        resolveAoE()
    end
end

---AI 死亡凝视 (海鬼婆)
function BM.AIDeathGlare(hag, feature, target)
    hag.hasAction = false
    BM.Log(string.format("%s 对 %s 使用死亡凝视!", hag.name, target.name))
    FT.ShowSkillName(hag, "死亡凝视!")

    -- 目标必须处于恐惧状态
    if not BM.HasStatus(target, "frightened") then
        BM.Log(string.format("  %s 不处于恐惧状态, 死亡凝视无效!", target.name))
        return
    end

    local saveResult = DnD.SavingThrow(target, feature.saveType or "wis", feature.saveDC or 11)
    if saveResult.success then
        BM.Log(string.format("  %s WIS豁免 d20=%d+%d=%d vs DC%d 成功! 抵抗了死亡凝视!",
            target.name, saveResult.natural, saveResult.modifier, saveResult.total, feature.saveDC or 11))
    else
        BM.Log(string.format("  %s WIS豁免 d20=%d+%d=%d vs DC%d 失败! 陷入麻痹!",
            target.name, saveResult.natural, saveResult.modifier, saveResult.total, feature.saveDC or 11))
        SE.Apply(target, "paralyzed", {
            duration = 10, -- 1分钟 (每回合末重新豁免)
            source = hag.name,
            saveDC = feature.saveDC or 11,
            saveType = "wis",
        })
        FT.ShowDamage(target, 0, 0, "麻痹!")
    end

    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
end

---AI 恐惧外表 (海鬼婆)
function BM.AIHorrificAppearance(hag, feature)
    feature.uses = feature.uses - 1
    hag.hasAction = false

    local targets = Grid.GetCharactersInRadius(hag.gridX, hag.gridZ, feature.range or 6, "player")
    BM.Log(string.format("%s 露出恐怖真容! (恐惧外表)", hag.name))

    for _, target in ipairs(targets) do
        local saveResult = DnD.SavingThrow(target, feature.saveType, feature.saveDC)
        if saveResult.success then
            BM.Log(string.format("  %s WIS豁免 d20=%d+%d=%d vs DC%d 成功!",
                target.name, saveResult.natural, saveResult.modifier, saveResult.total, feature.saveDC))
        else
            BM.Log(string.format("  %s WIS豁免 d20=%d+%d=%d vs DC%d 失败! 陷入恐惧!",
                target.name, saveResult.natural, saveResult.modifier, saveResult.total, feature.saveDC))
            SE.Apply(target, "frightened", {
                duration = 1,
                source = hag.name,
                saveDC = feature.saveDC,
                saveType = feature.saveType,
            })
        end
    end
end

-- ============================================================================
-- 辅助函数
-- ============================================================================

function BM.FindNearestEnemy(character)
    local nearest = nil
    local nearestDist = 999
    for _, c in ipairs(BM.characters) do
        if c.team ~= character.team and c.alive then
            local d = Grid.Distance(character.gridX, character.gridZ, c.gridX, c.gridZ)
            if d < nearestDist then
                nearestDist = d
                nearest = c
            end
        end
    end
    return nearest, nearestDist
end

function BM.FindSpellByName(character, name)
    if character.spells then
        for _, s in ipairs(character.spells) do
            if s.name == name then return s end
        end
    end
    if character.cantrips then
        for _, s in ipairs(character.cantrips) do
            if s.name == name then return s end
        end
    end
    return nil
end

function BM.FindFeature(character, name)
    if character.features then
        for _, f in ipairs(character.features) do
            if f.name == name then return f end
        end
    end
    return nil
end

function BM.CheckVictory()
    local playersAlive = false
    local enemiesAlive = BM.HasAliveEnemies()
    for _, c in ipairs(BM.characters) do
        if c.team == "player" and (c.alive or c.dying) then
            playersAlive = true
            break
        end
    end

    if not enemiesAlive then
        -- 还有待刷波次 → 快进到下一波回合
        local nextRound = BM.GetNextWaveRound()
        if nextRound then
            BM.Log(string.format("场上敌人已清空, 快进到第 %d 回合...", nextRound))
            -- 快进回合数
            BM.roundNumber = nextRound
            BM.Log("--- 第 " .. BM.roundNumber .. " 轮 ---")
            BM.SpawnPendingWaves(BM.roundNumber)
            -- 快进后不判定胜利，继续战斗
            return false
        end
        -- 所有波次已刷完，场上无敌人 → 胜利
        BM.Log("=== 胜利! 所有敌人已被消灭! ===")
        BM.SetState(BM.STATE.VICTORY)
        return true
    end
    if not playersAlive then
        BM.Log("=== 失败! 冒险者全灭... ===")
        BM.SetState(BM.STATE.DEFEAT)
        return true
    end
    return false
end

function BM.CancelAction()
    if BM.state == BM.STATE.ANIMATING then return end
    if BM.state == BM.STATE.AWAITING_REACTION then return end  -- 反制链不可取消
    if BM.state == BM.STATE.MOVE or
       BM.state == BM.STATE.CHOOSE_WEAPON or
       BM.state == BM.STATE.CHOOSE_SPELL or
       BM.state == BM.STATE.CHOOSE_SPELL_LEVEL or
       BM.state == BM.STATE.CHOOSE_TARGET or
       BM.state == BM.STATE.CHOOSE_AOE_TARGET or
       BM.state == BM.STATE.CHOOSE_MULTI_TARGET then
        Grid.ClearHighlights()
        Grid.ClearAoEPreview()
        if BM.currentCharacter then
            Grid.ShowSelectedTile(BM.currentCharacter.gridX, BM.currentCharacter.gridZ)
        end
        BM.selectedWeapon = nil
        BM.selectedSpell = nil
        BM.selectedCastLevel = nil
        BM.offhandWeapon = nil
        BM.pendingAction = nil
        BM.pendingFeatureIndex = nil
        BM.helpSource = nil
        BM.selectedTargets = {}
        BM.maxTargetCount = 0
        BM.SetState(BM.STATE.SELECT_ACTION)
    end
end

---获取当前玩家可用的行动列表
function BM.GetAvailableActions()
    local c = BM.currentCharacter
    if not c or c.team ~= "player" then return {} end

    local actions = {}

    if c.movementLeft >= 1.0 then
        table.insert(actions, {id = "move", label = "移动 (" .. math.floor(c.movementLeft) .. "格)"})
    end

    if c.hasAction then
        table.insert(actions, {id = "attack", label = "武器攻击"})

        -- 检查是否有可施放的法术
        local hasSpells = false
        if c.cantrips and #c.cantrips > 0 then hasSpells = true end
        if c.spells then
            for _, s in ipairs(c.spells) do
                if not s.isReaction then
                    if s.atWill or (s.level and s.level == 0) then
                        hasSpells = true
                    elseif s.level and DnD.HasSpellSlot(c, s.level) then
                        hasSpells = true
                    end
                end
            end
        end
        if hasSpells then
            table.insert(actions, {id = "spell", label = "施放法术"})
        end

        table.insert(actions, {id = "dash", label = "疾跑 (+" .. c.speed .. "格移动)"})
        table.insert(actions, {id = "disengage", label = "撤离 (移动不引发借机攻击)"})
        table.insert(actions, {id = "dodge", label = "闪避 (攻击劣势/敏捷豁免优势)"})
        table.insert(actions, {id = "help", label = "协助 (为盟友提供优势)"})
        table.insert(actions, {id = "hide", label = "躲藏 (DC15隐匿检定)"})
    elseif c.attacksLeft and c.attacksLeft > 0 then
        -- Extra Attack: 动作已消耗但仍有剩余攻击次数
        table.insert(actions, {id = "attack", label = "额外攻击 (剩余" .. c.attacksLeft .. "次)"})
    end

    -- ====== 附赠动作 ======
    if c.hasBonusAction then
        -- 双持攻击: 本回合用轻型武器攻击过，且有另一把轻型武器
        local offhands = DnD.GetOffhandWeapons(c)
        if #offhands > 0 then
            local label = "双持攻击 [附赠] (" .. offhands[1].name .. ")"
            if c.nickFreeOffhand then
                label = "迅切攻击 [免费] (" .. offhands[1].name .. ")"
            end
            table.insert(actions, {id = "offhand_attack", label = label, weapons = offhands})
        end

        -- 灵巧动作: 附赠动作进行疾跑/撤离/隐匿
        local hasCunning, cunningOptions = DnD.HasCunningAction(c)
        if hasCunning and cunningOptions then
            for _, opt in ipairs(cunningOptions) do
                if opt == "dash" then
                    table.insert(actions, {id = "cunning_dash", label = "灵巧疾跑 [附赠] (+" .. c.speed .. "格)"})
                elseif opt == "disengage" then
                    table.insert(actions, {id = "cunning_disengage", label = "灵巧撤离 [附赠]"})
                elseif opt == "hide" then
                    table.insert(actions, {id = "cunning_hide", label = "灵巧隐匿 [附赠]"})
                end
            end
        end

        -- 附赠动作法术
        if c.spells then
            for _, s in ipairs(c.spells) do
                if s.isBonusAction then
                    local canCast = s.atWill or (s.level and s.level == 0) or
                        (s.level and DnD.HasSpellSlot(c, s.level))
                    if canCast then
                        table.insert(actions, {id = "bonus_spell", label = s.name .. " [附赠]", spell = s})
                    end
                end
            end
        end
    elseif c.nickFreeOffhand then
        -- 迅切(nick): 即使没有附赠动作，也可以发动额外攻击
        local offhands = DnD.GetOffhandWeapons(c)
        if #offhands > 0 then
            table.insert(actions, {id = "offhand_attack", label = "迅切攻击 [免费] (" .. offhands[1].name .. ")"
                , weapons = offhands, nickFree = true})
        end
    end

    table.insert(actions, {id = "endturn", label = "结束回合"})
    return actions
end

---获取当前角色可激活的职业能力列表
---@return table[] features {index, name, type, actionType, uses, maxUses, effect, canUse}
function BM.GetActivatableFeatures()
    local c = BM.currentCharacter
    if not c or c.team ~= "player" then return {} end
    if not c.features then return {} end

    local result = {}
    for i, f in ipairs(c.features) do
        -- 跳过被动特性
        if f.type ~= "passive" and f.type ~= "extra_attack" then
            local canUse = false
            local actionCost = f.actionType or "action"  -- 默认消耗动作

            -- 检查次数
            local hasUses = true
            if f.uses ~= nil and f.maxUses ~= nil then
                hasUses = f.uses > 0
            end

            -- 检查对应资源
            if actionCost == "bonus" then
                canUse = hasUses and c.hasBonusAction
            elseif actionCost == "action" then
                canUse = hasUses and c.hasAction
            elseif actionCost == "free" then
                canUse = hasUses
            elseif actionCost == "reaction" then
                canUse = hasUses and c.hasReaction
            else
                canUse = hasUses and c.hasAction
            end

            table.insert(result, {
                index = i,
                name = f.name,
                type = f.type,
                actionType = actionCost,
                uses = f.uses,
                maxUses = f.maxUses,
                effect = f.effect or "",
                canUse = canUse,
            })
        end
    end
    return result
end

---使用角色的职业能力
---@param featureIndex number features数组中的索引
function BM.UseFeature(featureIndex)
    if BM.state ~= BM.STATE.SELECT_ACTION then return end

    local c = BM.currentCharacter
    if not c or c.team ~= "player" then return end
    if not c.features or not c.features[featureIndex] then return end

    local f = c.features[featureIndex]

    -- 检查次数
    if f.uses ~= nil and f.uses <= 0 then
        BM.Log(f.name .. " 已无剩余使用次数")
        return
    end

    local actionCost = f.actionType or "action"

    -- 检查并消耗资源
    if actionCost == "bonus" then
        if not c.hasBonusAction then
            BM.Log(c.name .. " 已使用附赠动作")
            return
        end
        c.hasBonusAction = false
    elseif actionCost == "action" then
        if not c.hasAction then
            BM.Log(c.name .. " 已使用行动")
            return
        end
        c.hasAction = false
    elseif actionCost == "reaction" then
        if not c.hasReaction then
            BM.Log(c.name .. " 已使用反应")
            return
        end
        c.hasReaction = false
    end

    -- 消耗使用次数
    if f.uses ~= nil then
        f.uses = f.uses - 1
    end

    -- 根据类型执行效果
    if f.type == "second_wind" then
        -- 第二股风: 恢复 1d10+战士等级 HP
        local healCount = f.healCount or 1
        local healDice = f.healDice or 10
        local healMod = f.healMod or (c.level or 1)
        local healRoll = DnD.Roll(healCount, healDice)
        local totalHeal = healRoll + healMod
        local oldHP = c.currentHP
        c.currentHP = math.min(c.maxHP, c.currentHP + totalHeal)
        local actualHeal = c.currentHP - oldHP
        BM.Log(string.format("%s 使用第二股风 [附赠]! 恢复 %dd%d+%d = %d HP (实际恢复 %d)",
            c.name, healCount, healDice, healMod, totalHeal, actualHeal))

    elseif f.type == "hexblade_curse" then
        -- 邪术师诅咒: 进入选择目标模式
        BM.pendingAction = "hexblade_curse"
        BM.pendingFeatureIndex = featureIndex
        BM.attackRange = f.range or 6
        Grid.ShowAttackRange(c.gridX, c.gridZ, BM.attackRange, "enemy")
        BM.SetState(BM.STATE.CHOOSE_TARGET)
        return  -- 不立即返回 SELECT_ACTION

    elseif f.type == "channel_divinity" then
        -- 引导神力: 效果取决于子职业, 暂时只记录
        BM.Log(string.format("%s 使用引导神力! (%s) [剩余%d/%d次]",
            c.name, f.effect or "", f.uses or 0, f.maxUses or 0))

    elseif f.type == "action_surge" then
        -- 动作如潮: 额外获得一个动作（PHB5R: 不消耗任何动作类型）
        c.hasAction = true
        c.actionSurgeUsed = true  -- 标记本回合使用过动作如潮 (UI 显示2个动作点)
        BM.Log(string.format("%s 使用动作如潮! 获得额外行动! [剩余%d/%d次]",
            c.name, f.uses or 0, f.maxUses or 0))

    else
        -- 通用特性
        BM.Log(string.format("%s 使用 %s! %s [剩余%d/%d次]",
            c.name, f.name, f.effect or "", f.uses or 0, f.maxUses or 0))
    end

    if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
    BM.SetState(BM.STATE.SELECT_ACTION)
end

---获取集会状态信息
function BM.GetCovenInfo()
    return {
        active = BM.covenActive,
        slots = BM.covenSlots,
        hags = BM.hags,
    }
end

-- ============================================================================
-- 法术反制链玩家操作代理 (供 UI 调用)
-- ============================================================================

---玩家选择法术反制等级
---@param level number 法术位等级 (3-9)
function BM.PlayerCounterAtLevel(level)
    RS.PlayerSelectCounterLevel(level)
end

---玩家跳过法术反制
function BM.PlayerSkipCounter()
    RS.PlayerSkipCounter()
end

---获取法术反制链信息
---@return boolean isActive, boolean awaitingPlayer, table|nil chain, table|nil pendingCounterer
function BM.GetReactionChainInfo()
    return RS.IsChainActive(), RS.IsAwaitingPlayer(), RS.GetChain(), RS.GetPendingCounter()
end

---获取角色的状态效果列表 (供 UI 显示)
---@param character table
---@return table effects
function BM.GetStatusEffects(character)
    return character.statusEffects or {}
end

---获取状态效果中文名
---@param effectType string
---@return string
function BM.GetStatusEffectName(effectType)
    return SE.NAMES[effectType] or effectType
end

---判断状态效果是增益还是减益
---@param effectType string
---@return string "buff" | "debuff" | "neutral"
function BM.GetStatusEffectCategory(effectType)
    if SE.BUFFS[effectType] then return "buff" end
    if SE.DEBUFFS[effectType] then return "debuff" end
    return "neutral"
end

return BM
