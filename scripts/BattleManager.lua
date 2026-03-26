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
BM.attackRange = 0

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
---@param playerChars table 玩家角色列表 (3个)
---@param enemyChars table 敌方角色列表 (3个鬼婆)
function BM.Init(playerChars, enemyChars, specialRules)
    BM.characters = {}
    BM.combatLog = {}
    BM.roundNumber = 0
    BM.hags = {}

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
    if specialRules then
        if specialRules.altarPulseRound then
            BM.altarPulseRound = specialRules.altarPulseRound
        end
        if specialRules.covenActive ~= nil then
            BM.covenActive = specialRules.covenActive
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
-- 先攻检定
-- ============================================================================

function BM.RollAllInitiative()
    BM.roundNumber = 1
    BM.Log("--- 第 1 轮 ---")
    BM.Log("投先攻骰:")

    for _, c in ipairs(BM.characters) do
        local init, roll = DnD.RollInitiative(c)
        BM.Log(string.format("  %s: d20=%d + DEX(%+d) = %d",
            c.name, roll, c.dexMod, init))
    end

    BM.turnOrder = {}
    for _, c in ipairs(BM.characters) do
        table.insert(BM.turnOrder, c)
    end
    table.sort(BM.turnOrder, function(a, b)
        if a.initiative ~= b.initiative then
            return a.initiative > b.initiative
        end
        return a.dexMod > b.dexMod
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

            -- 回合开始时检查集会纽带
            BM.UpdateCovenStatus()

            -- 祭坛脉冲检查
            if BM.roundNumber % BM.altarPulseRound == 0 then
                BM.AltarPulse()
            end
            looped = true
        end
        if BM.currentTurnIndex == startIndex and not looped then break end
    until BM.turnOrder[BM.currentTurnIndex].alive

    BM.currentCharacter = BM.turnOrder[BM.currentTurnIndex]
    if not BM.currentCharacter.alive then return end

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
        local dead = DnD.ApplyDamage(t, dmg)
        BM.Log(string.format("  %s 受到 %d 点黑蚀伤害!", t.name, dmg))
        if dead then
            BM.Log("  " .. t.name .. " 被祭坛能量击倒!")
            Grid.RemoveUnit(t.gridX, t.gridZ)
            BM.RemoveFromTurnOrder(t)
            if SE.IsConcentrating(t) then SE.BreakConcentration(t) end
            if t.node then
                t.node.position = Vector3(t.node.position.x, -10, t.node.position.z)
            end
            if t.isHag then BM.UpdateCovenStatus() end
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
        if c.movementLeft < 1.0 then
            BM.Log(c.name .. " 没有剩余移动力")
            return
        end
        BM.reachableTiles = Grid.GetReachableTiles(c.gridX, c.gridZ, c.movementLeft)
        if #BM.reachableTiles == 0 then
            BM.Log(c.name .. " 无处可移动")
            return
        end
        Grid.ShowMovementRange(BM.reachableTiles)
        BM.SetState(BM.STATE.MOVE)

    elseif action == "attack" then
        if not c.hasAction then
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
            BM.SetState(BM.STATE.CHOOSE_TARGET)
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
    BM.SetState(BM.STATE.CHOOSE_TARGET)
end

---显示法术目标范围
function BM.ShowSpellTargetRange(caster, spell)
    if spell.teleportRange then
        Grid.ShowTeleportRange(caster.gridX, caster.gridZ, spell.teleportRange)
    elseif spell.type == "heal" or spell.type == "buff" then
        Grid.ShowFriendlyRange(caster.gridX, caster.gridZ, spell.range, caster.team)
    elseif spell.type == "aoe_save" then
        -- AoE 先显示施法范围
        Grid.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, nil)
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
    end
end

-- ============================================================================
-- 移动
-- ============================================================================

function BM.HandleMoveClick(gx, gz)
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

    local path = Grid.FindPath(c.gridX, c.gridZ, gx, gz)
    if not path then
        path = {{gx = gx, gz = gz}}
    end

    local cost = found.cost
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
    Grid.ClearHighlights()

    BM.EnterAnimating(BM.STATE.SELECT_ACTION)
    VFX.AnimateMove(c, path, function()
        Grid.ShowSelectedTile(c.gridX, c.gridZ)
        if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
        -- 移动后更新集会纽带
        if c.isHag then BM.UpdateCovenStatus() end
        BM.SetState(BM.STATE.SELECT_ACTION)
    end)
end

-- ============================================================================
-- 攻击/法术处理
-- ============================================================================

function BM.HandleTargetClick(gx, gz)
    local c = BM.currentCharacter
    local target = Grid.GetUnitAt(gx, gz)
    local spell = BM.selectedSpell

    -- 传送法术: 目标是空格子
    if spell and spell.teleportRange then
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
            BM.Log("目标位置不可通行!")
            return
        end
        BM.HandleTeleportSpell(c, spell, gx, gz)
        return
    end

    -- AoE 法术: 目标是格子而非单位
    if spell and (spell.type == "aoe_save") then
        if not Grid.InRange(c.gridX, c.gridZ, gx, gz, spell.range) then
            BM.Log("超出法术射程!")
            return
        end
        BM.HandleAoESpell(c, spell, gx, gz)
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

    if BM.selectedWeapon then
        BM.HandleWeaponAttack(c, target, dist)
    elseif BM.selectedSpell then
        BM.HandleSpellAttack(c, target, dist)
    end
end

---处理武器攻击
function BM.HandleWeaponAttack(c, target, dist)
    local weapon = BM.selectedWeapon
    local maxRange = weapon.rangeMax or weapon.range
    if dist > maxRange then
        BM.Log("目标超出射程!")
        return
    end

    -- 掩护检查
    local coverBonus = Grid.GetCoverBonus(target.gridX, target.gridZ, c.gridX, c.gridZ)
    local effectiveAC = target.ac + coverBonus

    local disadvantage = (dist > weapon.range and weapon.rangeMax ~= nil)
    local result = DnD.AttackRoll(c, weapon, effectiveAC, nil, disadvantage)
    if weapon.ammo then weapon.ammo = weapon.ammo - 1 end
    c.hasAction = false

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
            FT.ShowDamage(target, result.damage, 0, weapon.damageType)
            BM.ApplyDamageWithAnim(target, result.damage, function()
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                if not BM.CheckVictory() then
                    BM.SetState(BM.STATE.SELECT_ACTION)
                end
            end)
        else
            if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
            BM.SetState(BM.STATE.SELECT_ACTION)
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
    if dist > spell.range then
        BM.Log("目标超出法术射程!")
        return
    end

    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        if not DnD.ConsumeSpellSlot(c, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    c.hasAction = false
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
                        FT.ShowDamage(target, perDmg, mi, savedSpell.damageType)
                    end
                else
                    FT.ShowDamage(target, result.damage, 0, savedSpell.damageType)
                end
                BM.ApplyDamageWithAnim(target, result.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    if not BM.CheckVictory() then
                        BM.SetState(BM.STATE.SELECT_ACTION)
                    end
                end)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(c) end
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.SetState(BM.STATE.SELECT_ACTION)
            end
        end

        -- VFX 分派
        if savedSpell.type == "auto_hit" then
            VFX.AnimateMagicMissile(c, target, result.missiles or 3, onSpellAnimDone)
        elseif savedSpell.type == "multi_attack" then
            VFX.AnimateProjectile(c, target, 0.8, 0.3, 0.1, onSpellAnimDone)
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

---处理 AoE 法术
function BM.HandleAoESpell(caster, spell, centerX, centerZ)
    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        if not DnD.ConsumeSpellSlot(caster, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    caster.hasAction = false
    Grid.ClearAoEPreview()
    local savedSpell = spell
    local savedCastLevel = castLevel
    BM.selectedWeapon = nil
    BM.selectedSpell = nil

    ---实际执行 AoE 效果
    local function resolveAoE()
        local aoeRadius = savedSpell.aoeRadius or 4
        local targets = Grid.GetCharactersInRadius(centerX, centerZ, aoeRadius, nil)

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
        BM.Log(string.format("%s 施放 %s! (中心: %d,%d, 半径: %d格)",
            caster.name, savedSpell.name, centerX, centerZ, aoeRadius))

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
                    FT.ShowDamage(target, result.damage, 0, savedSpell.damageType)
                    local dead = DnD.ApplyDamage(target, result.damage)
                    if dead then
                        BM.Log("  " .. target.name .. " 被击败!")
                        if SE.IsConcentrating(target) then
                            SE.BreakConcentration(target)
                        end
                    end
                    -- 专注伤害检定
                    if target.alive and SE.IsConcentrating(target) then
                        local broken, concLog = SE.ConcentrationCheck(target, result.damage)
                        if concLog then BM.Log(concLog) end
                    end
                    table.insert(hitTargets, {target = target, damage = result.damage, dead = dead})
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
                        if hit.dead then
                            table.insert(deadHits, hit)
                        else
                            if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                        end
                    end
                    if #deadHits > 0 then
                        local deathsDone = 0
                        for _, hit in ipairs(deadHits) do
                            VFX.AnimateDeath(hit.target, function()
                                Grid.RemoveUnit(hit.target.gridX, hit.target.gridZ)
                                BM.RemoveFromTurnOrder(hit.target)
                                if hit.target.node then
                                    hit.target.node.position = Vector3(hit.target.node.position.x, -10, hit.target.node.position.z)
                                end
                                if hit.target.isHag then BM.UpdateCovenStatus() end
                                if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                                deathsDone = deathsDone + 1
                                if deathsDone >= #deadHits then
                                    if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                                    if not BM.CheckVictory() then
                                        BM.SetState(BM.STATE.SELECT_ACTION)
                                    end
                                end
                            end)
                        end
                    else
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(caster) end
                        if not BM.CheckVictory() then
                            BM.SetState(BM.STATE.SELECT_ACTION)
                        end
                    end
                end)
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

    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        if not DnD.ConsumeSpellSlot(caster, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 判断消耗行动还是奖励动作
    if spell.isBonusAction then
        if not caster.hasBonusAction then
            BM.Log(caster.name .. " 已使用奖励动作")
            return
        end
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
-- 传送法术 (迷踪步等)
-- ============================================================================

function BM.HandleTeleportSpell(caster, spell, targetGX, targetGZ)
    local castLevel = BM.selectedCastLevel or spell.level or 0

    -- 消耗法术位
    if BM.selectedSpellType == "spell" and castLevel > 0 and not spell.atWill then
        if not DnD.ConsumeSpellSlot(caster, castLevel) then
            BM.Log("没有可用法术位!")
            BM.SetState(BM.STATE.SELECT_ACTION)
            return
        end
    end

    -- 消耗奖励动作
    if spell.isBonusAction then
        if not caster.hasBonusAction then
            BM.Log(caster.name .. " 已使用奖励动作")
            return
        end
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

function BM.ApplyDamageWithAnim(target, damage, onComplete)
    local dead = DnD.ApplyDamage(target, damage)

    if dead then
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
        end)
    else
        -- 受伤时专注检定
        if SE.IsConcentrating(target) then
            local broken, concLog = SE.ConcentrationCheck(target, damage)
            if concLog then BM.Log(concLog) end
        end
        VFX.AnimateDamage(target, function()
            if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
            if onComplete then onComplete() end
        end)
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
        if nearestDist <= 1 then
            table.insert(actions, {type = "attack", weapon = hag.weapons[1], target = nearest})
        else
            table.insert(actions, {type = "move_toward", target = nearest})
            table.insert(actions, {type = "attack_nearest"})
        end
    end

    table.insert(actions, {type = "end"})
    return actions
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
        if nearestDist <= 2 then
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
                if uncursedDist <= 1 then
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
            if dist <= 1 then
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
                if uncursedDist <= 1 then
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

    if BM.aiWaitingForAnim then
        if not VFX.IsAnimating() then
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
        BM.EndTurn()
        return
    end

    local hag = BM.currentCharacter

    if action.type == "attack" then
        if hag.hasAction and action.target and action.target.alive then
            BM.AIAttack(hag, action.weapon, action.target)
        end

    elseif action.type == "attack_nearest" then
        if hag.hasAction then
            local nearest, dist = BM.FindNearestEnemy(hag)
            if nearest and nearest.alive and dist <= (hag.weapons[1].range or 1) then
                BM.AIAttack(hag, hag.weapons[1], nearest)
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
            BM.AIMoveToward(hag, action.target.gridX, action.target.gridZ)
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
        BM.EndTurn()
        return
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
    local result = DnD.AttackRoll(hag, weapon, effectiveAC)
    hag.hasAction = false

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
            FT.ShowDamage(target, result.damage, 0, weapon.damageType)
            BM.ApplyDamageWithAnim(target, result.damage, function()
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.CheckVictory()
                BM.aiWaitingForAnim = false
            end)
        else
            if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
            BM.aiWaitingForAnim = false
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
                        FT.ShowDamage(target, perDmg, mi, spell.damageType)
                    end
                else
                    FT.ShowDamage(target, result.damage, 0, spell.damageType)
                end
                BM.ApplyDamageWithAnim(target, result.damage, function()
                    if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                    BM.CheckVictory()
                    BM.aiWaitingForAnim = false
                end)
            else
                if BM.onCharacterUpdate then BM.onCharacterUpdate(target) end
                BM.aiWaitingForAnim = false
            end
        end

        if spell.type == "auto_hit" then
            VFX.AnimateMagicMissile(hag, target, result.missiles or 3, onDone)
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

    Grid.RemoveUnit(hag.gridX, hag.gridZ)
    hag.gridX = best.gx
    hag.gridZ = best.gz
    if Grid.cells[best.gx] and Grid.cells[best.gx][best.gz] then
        Grid.cells[best.gx][best.gz].occupant = hag
    end
    hag.movementLeft = hag.movementLeft - best.cost

    BM.Log(string.format("%s 移动到 (%d,%d)", hag.name, best.gx, best.gz))

    BM.aiWaitingForAnim = true
    VFX.AnimateMove(hag, path, function()
        if hag.isHag then BM.UpdateCovenStatus() end
        BM.aiWaitingForAnim = false
    end)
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

    Grid.RemoveUnit(hag.gridX, hag.gridZ)
    hag.gridX = bestTile.gx
    hag.gridZ = bestTile.gz
    if Grid.cells[bestTile.gx] and Grid.cells[bestTile.gx][bestTile.gz] then
        Grid.cells[bestTile.gx][bestTile.gz].occupant = hag
    end
    hag.movementLeft = hag.movementLeft - bestTile.cost

    BM.Log(string.format("%s 撤退到 (%d,%d)", hag.name, bestTile.gx, bestTile.gz))

    BM.aiWaitingForAnim = true
    VFX.AnimateMove(hag, path, function()
        if hag.isHag then BM.UpdateCovenStatus() end
        BM.aiWaitingForAnim = false
    end)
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
        local aoeRadius = spell.aoeRadius or 4
        local targets = Grid.GetCharactersInRadius(centerX, centerZ, aoeRadius, nil)
        local filteredTargets = {}
        for _, t in ipairs(targets) do
            -- AoE 不伤害友军 (鬼婆)
            if t.team ~= hag.team then
                table.insert(filteredTargets, t)
            end
        end

        FT.ShowSkillName(hag, spell.name .. "!")
        BM.aiWaitingForAnim = true

        BM.Log(string.format("%s 施放集会法术 %s! (中心: %d,%d)",
            hag.name, spell.name, centerX, centerZ))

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
                    FT.ShowDamage(target, result.damage, 0, spell.damageType)
                    local dead = DnD.ApplyDamage(target, result.damage)
                    if dead then
                        BM.Log("  " .. target.name .. " 被击败!")
                        if SE.IsConcentrating(target) then SE.BreakConcentration(target) end
                    end
                    if target.alive and SE.IsConcentrating(target) then
                        local broken, concLog = SE.ConcentrationCheck(target, result.damage)
                        if concLog then BM.Log(concLog) end
                    end
                    table.insert(hitTargets, {target = target, dead = dead})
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
                        if hit.dead then
                            table.insert(deadHits, hit)
                        else
                            if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                        end
                    end
                    if #deadHits > 0 then
                        local deathsDone = 0
                        for _, hit in ipairs(deadHits) do
                            VFX.AnimateDeath(hit.target, function()
                                Grid.RemoveUnit(hit.target.gridX, hit.target.gridZ)
                                BM.RemoveFromTurnOrder(hit.target)
                                if hit.target.node then
                                    hit.target.node.position = Vector3(hit.target.node.position.x, -10, hit.target.node.position.z)
                                end
                                if BM.onCharacterUpdate then BM.onCharacterUpdate(hit.target) end
                                deathsDone = deathsDone + 1
                                if deathsDone >= #deadHits then
                                    if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                                    BM.CheckVictory()
                                    BM.aiWaitingForAnim = false
                                end
                            end)
                        end
                    else
                        if BM.onCharacterUpdate then BM.onCharacterUpdate(hag) end
                        BM.CheckVictory()
                        BM.aiWaitingForAnim = false
                    end
                end)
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
    local enemiesAlive = false
    for _, c in ipairs(BM.characters) do
        if c.alive then
            if c.team == "player" then playersAlive = true end
            if c.team == "enemy" then enemiesAlive = true end
        end
    end

    if not enemiesAlive then
        BM.Log("=== 胜利! 鬼婆集会被瓦解! ===")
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
       BM.state == BM.STATE.CHOOSE_AOE_TARGET then
        Grid.ClearHighlights()
        Grid.ClearAoEPreview()
        if BM.currentCharacter then
            Grid.ShowSelectedTile(BM.currentCharacter.gridX, BM.currentCharacter.gridZ)
        end
        BM.selectedWeapon = nil
        BM.selectedSpell = nil
        BM.selectedCastLevel = nil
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
    end

    table.insert(actions, {id = "endturn", label = "结束回合"})
    return actions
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
