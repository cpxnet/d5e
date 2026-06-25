-- ============================================================================
-- BattleController.lua — 战斗控制器 (原 BattleManagerShim)
-- 向 BattleUI 暴露统一接口
-- 内部委托 BattleWorld/TurnManager/PlayerCommandSource 驱动战斗
-- ============================================================================

local DnD = require("DnDRules")
local AoEShapes = require("battle.AoEShapes")
local MoveCommand = require("battle.command.MoveCommand")
local AttackCommand = require("battle.command.AttackCommand")
local CastSpellCommand = require("battle.command.CastSpellCommand")
local EndTurnCommand = require("battle.command.EndTurnCommand")
local DeclareCommand = require("battle.command.DeclareCommand")
local spellsDB = require("battle.data.spells")  -- 原始法术数据，供 CastSpellCommand 使用

local BMS = {}

-- ============================================================================
-- 状态常量
-- ============================================================================
BMS.STATE = {
    INIT              = "init",
    ROLL_INITIATIVE   = "roll_initiative",
    TURN_START        = "turn_start",
    SELECT_ACTION     = "select_action",
    MOVE              = "move",
    CHOOSE_WEAPON     = "choose_weapon",
    CHOOSE_SPELL      = "choose_spell",
    CHOOSE_SPELL_LEVEL = "choose_spell_level",
    CHOOSE_TARGET     = "choose_target",
    CHOOSE_AOE_TARGET = "choose_aoe_target",
    CHOOSE_MULTI_TARGET = "choose_multi_target",
    AWAITING_REACTION = "awaiting_reaction",
    RESOLVE           = "resolve",
    ANIMATING         = "animating",
    TURN_END          = "turn_end",
    ENEMY_THINKING    = "enemy_thinking",
    VICTORY           = "victory",
    DEFEAT            = "defeat",
}

-- ============================================================================
-- 模块级字段
-- ============================================================================
BMS.state            = BMS.STATE.INIT
BMS.characters       = {}
BMS.turnOrder        = {}
BMS.currentTurnIndex = 0
BMS.currentCharacter = nil
BMS.roundNumber      = 0
BMS.combatLog        = {}
BMS.reachableTiles   = {}
BMS.selectedWeapon   = nil
BMS.selectedSpell    = nil
BMS.selectedSpellType = nil
BMS.selectedCastLevel = nil
BMS.offhandWeapon    = nil
BMS.attackRange      = 0
BMS.selectedTargets  = {}
BMS.maxTargetCount   = 0
BMS.allowDuplicateTargets = false
BMS.stateAfterAnim   = nil
BMS.pendingAction    = nil
BMS.pendingFeatureIndex = nil
BMS.helpSource       = nil

-- 集会系统 (兼容存根)
BMS.covenActive = false
BMS.covenSlots  = nil
BMS.hags        = {}

-- UI 回调 (BattleUI 设置)
BMS.onStateChange      = nil
BMS.onCombatLog        = nil
BMS.onCharacterUpdate  = nil
BMS.onTurnOrderUpdate  = nil
BMS.onCovenStatusChange = nil
BMS.onCameraCenter     = nil
BMS.onReactionChain    = nil

-- ============================================================================
-- 内部引用 (local, 由 Init 赋值)
-- ============================================================================
local world_        = nil   -- BattleWorld
local playerSource_ = nil   -- PlayerCommandSource
local gridData_     = nil   -- GridData (纯数据)
local Grid_         = nil   -- 旧 BattleGrid 模块 (过渡期使用)
local presentation_ = nil   -- Presentation 层
local FT_           = nil   -- FloatingText 模块
local VFX_          = nil   -- BattleVFX 模块
local entityMap_    = {}    -- name → Entity
local lastEntityId_ = nil   -- 上一帧的行动实体 ID，检测回合切换
local lastRoundNumber_ = nil -- 上一次处理的轮次编号，防止同实体连续回合时漏触发

-- ============================================================================
-- 辅助函数
-- ============================================================================

--- 根据格坐标查找角色
local function getCharAt(gx, gz)
    for _, c in ipairs(BMS.characters) do
        if (c.alive or c.dying) and c.gridX == gx and c.gridZ == gz then
            return c
        end
    end
    return nil
end

--- 切比雪夫距离
local function gridDistance(x1, z1, x2, z2)
    return math.max(math.abs(x1 - x2), math.abs(z1 - z2))
end

--- 判断法术是否为需要选落点的 AoE 法术（有 aoeShape 字段）
local function isAoESpell(spell)
    return spell ~= nil and spell.aoeShape ~= nil
end

--- 同步单个 Entity 状态到 charData
local function syncEntityToChar(charData)
    local entity = charData._entity
    if not entity then return end

    local hp = entity:health()
    if hp then
        charData.currentHP = hp.hpLeft
        charData.maxHP     = hp.hpMax
        charData.tempHP    = hp.tempHp
    end

    local pos = entity:position()
    if pos then
        charData.gridX = pos.gridX
        charData.gridZ = pos.gridY  -- Entity gridY = charData gridZ
    end

    charData.alive = entity.isAlive

    -- 濒死判定: 玩家角色 HP=0 但未真正死亡（死亡豁免 <3 次失败）
    local hp2 = entity:health()
    if not entity.isAlive and entity.team == "player" and hp2
       and (hp2.deathSaveFailures or 0) < 3 then
        charData.dying = true
    else
        charData.dying = false
    end

    local bres = entity:battleRes()
    if bres then
        charData.hasAction      = bres.actionLeft > 0
        charData.hasBonusAction = bres.bonusActionLeft > 0
        charData.hasReaction    = bres.reactionLeft > 0
        charData.movementLeft   = bres.moveDistanceLeft
    end
end

--- 同步所有角色
local syncAllCounter_ = 0
local function syncAll()
    for _, c in ipairs(BMS.characters) do
        syncEntityToChar(c)
    end
    -- 每 60 帧打印一次完整同步摘要，避免刷屏
    syncAllCounter_ = syncAllCounter_ + 1
    if syncAllCounter_ % 60 == 1 then
        local alive = 0
        for _, c in ipairs(BMS.characters) do
            if c.alive then alive = alive + 1 end
        end
        print(string.format("[BMS·SYNC] 第%d次同步: 总=%d 存活=%d", syncAllCounter_, #BMS.characters, alive))
    end
end

--- 消耗行动资源 (同时更新 charData 和 Entity)
local function consumeAction(c)
    c.hasAction = false
    local entity = c._entity
    if entity then entity:battleRes().actionLeft = 0 end
end

local function consumeBonusAction(c)
    c.hasBonusAction = false
    local entity = c._entity
    if entity then entity:battleRes().bonusActionLeft = 0 end
end

local function consumeReaction(c)
    c.hasReaction = false
    local entity = c._entity
    if entity then entity:battleRes().reactionLeft = 0 end
end

local function addMovement(c, extra)
    c.movementLeft = c.movementLeft + extra
    local entity = c._entity
    if entity then entity:battleRes().moveDistanceLeft = c.movementLeft end
end

--- 提交命令到 PlayerCommandSource
local function submitCommand(cmd)
    local cmdType = cmd and cmd.type or "?"
    local cmdTarget = ""
    if cmd and cmd.target then
        if type(cmd.target) == "table" and cmd.target.name then
            cmdTarget = " target=" .. cmd.target.name
        elseif type(cmd.target) == "table" and cmd.target.gridX then
            cmdTarget = string.format(" target=(%d,%d)", cmd.target.gridX, cmd.target.gridY or cmd.target.gridZ or 0)
        end
    end
    print(string.format("[BMS·CMD] submitCommand: type=%s%s playerSource=%s",
        cmdType, cmdTarget, tostring(playerSource_ ~= nil)))
    if playerSource_ then
        playerSource_:submit(cmd)
    else
        print("[BMS·CMD] 错误: playerSource_ 为 nil, 命令丢失!")
    end
end

--- 世界是否正在处理命令/规则
local _busyLogThrottle = 0  -- 限流计数器，避免刷屏
local function isWorldBusy()
    if not world_ then return false end
    local cmdBusy = not world_.commandSystem:isEmpty()
    local ruleBusy = not world_.ruleEngine:isEmpty()
    local animBusy = presentation_ and presentation_:isAnimating() or false
    local busy = cmdBusy or ruleBusy or animBusy
    -- 每 60 帧打印一次 busy 原因（避免刷屏）
    if busy then
        _busyLogThrottle = _busyLogThrottle + 1
        if _busyLogThrottle % 60 == 1 then
            local animInfo = "false"
            if animBusy and presentation_ and presentation_.animQueue then
                animInfo = "true[" .. presentation_.animQueue:currentEntryInfo() .. "]"
            end
            print(string.format("[BMS·BUSY] cmd=%s rule=%s anim=%s worldState=%s",
                tostring(cmdBusy), tostring(ruleBusy), animInfo,
                tostring(world_ and world_.state or "?")))
        end
    else
        _busyLogThrottle = 0
    end
    return busy
end

-- ============================================================================
-- 状态管理 / 日志
-- ============================================================================

function BMS.SetState(newState, data)
    local old = BMS.state
    BMS.state = newState
    print(string.format("[BMS·STATE] %s -> %s", old, newState))
    if BMS.onStateChange then
        BMS.onStateChange(newState, data)
    end
end

--- 战斗日志文件路径
BMS._logFilePath = "combat_log.txt"

function BMS.Log(msg)
    table.insert(BMS.combatLog, msg)
    print("[战斗] " .. msg)
    if BMS.onCombatLog then
        BMS.onCombatLog(msg)
    end
    -- 实时追加保存到本地文件
    BMS._appendLogToFile(msg)
end

--- 初始化日志文件（每场战斗开始时调用，清空旧内容）
function BMS._initLogFile()
    local file = File(BMS._logFilePath, FILE_WRITE)
    if file:IsOpen() then
        local header = string.format("=== 战斗日志 %s ===\n", os.date("%Y-%m-%d %H:%M:%S"))
        file:WriteString(header)
        file:Close()
    end
end

--- 追加一行日志到文件
function BMS._appendLogToFile(msg)
    -- 读取现有内容，追加新行后重写（File API 不支持 append 模式）
    local existing = ""
    if fileSystem:FileExists(BMS._logFilePath) then
        local rf = File(BMS._logFilePath, FILE_READ)
        if rf:IsOpen() then
            existing = rf:ReadString()
            rf:Close()
        end
    end
    local wf = File(BMS._logFilePath, FILE_WRITE)
    if wf:IsOpen() then
        wf:WriteString(existing .. msg .. "\n")
        wf:Close()
    end
end

function BMS.EnterAnimating(afterState)
    BMS.stateAfterAnim = afterState
    BMS.SetState(BMS.STATE.ANIMATING)
end

--- 将 adapter spell 对象转为原始 spellData（SpellResolver 需要 effects 字段）
---@param adapterSpell table BuildOldSpellObject 产出的 UI 适配对象
---@return table rawSpellData 来自 battle.data.spells 的原始数据
local function getRawSpellData(adapterSpell)
    if adapterSpell.id and spellsDB[adapterSpell.id] then
        return spellsDB[adapterSpell.id]
    end
    -- fallback: 直接返回 adapter 对象（不应发生）
    print(string.format("[BMS·WARN] 未找到原始法术数据: id=%s name=%s",
        tostring(adapterSpell.id), tostring(adapterSpell.name)))
    return adapterSpell
end

-- ============================================================================
-- 初始化
-- ============================================================================

---@param config table {world, playerSource, gridData, grid, presentation, vfx, ft, playerChars, enemyChars}
function BMS.Init(config)
    print("[BMS·INIT] ========== BattleController 初始化开始 ==========")
    world_        = config.world
    playerSource_ = config.playerSource
    gridData_     = config.gridData
    Grid_         = config.grid
    presentation_ = config.presentation
    FT_           = config.ft
    VFX_          = config.vfx
    entityMap_    = {}
    lastEntityId_ = nil
    lastRoundNumber_ = nil

    print(string.format("[BMS·INIT] 依赖检查: world=%s playerSource=%s gridData=%s grid=%s presentation=%s",
        tostring(world_ ~= nil), tostring(playerSource_ ~= nil),
        tostring(gridData_ ~= nil), tostring(Grid_ ~= nil),
        tostring(presentation_ ~= nil)))

    BMS.characters = {}
    BMS.turnOrder  = {}
    BMS.combatLog  = {}
    BMS.currentCharacter = nil
    BMS.currentTurnIndex = 0
    BMS.roundNumber = 0
    BMS.state = BMS.STATE.INIT

    -- 初始化战斗日志文件
    BMS._initLogFile()

    -- 收集角色
    local playerCount, enemyCount = 0, 0
    for _, c in ipairs(config.playerChars or {}) do
        table.insert(BMS.characters, c)
        if c._entity then entityMap_[c.name] = c._entity end
        playerCount = playerCount + 1
        print(string.format("[BMS·INIT] 玩家角色: %s HP=%d/%d AC=%d pos=(%d,%d) entity=%s",
            c.name, c.currentHP or 0, c.maxHP or 0, c.ac or 0,
            c.gridX or -1, c.gridZ or -1, tostring(c._entity ~= nil)))
    end
    for _, c in ipairs(config.enemyChars or {}) do
        table.insert(BMS.characters, c)
        if c._entity then entityMap_[c.name] = c._entity end
        enemyCount = enemyCount + 1
        print(string.format("[BMS·INIT] 敌方角色: %s HP=%d/%d AC=%d pos=(%d,%d) entity=%s",
            c.name, c.currentHP or 0, c.maxHP or 0, c.ac or 0,
            c.gridX or -1, c.gridZ or -1, tostring(c._entity ~= nil)))
    end

    print(string.format("[BMS·INIT] 初始化完成: 玩家=%d 敌方=%d 总计=%d",
        playerCount, enemyCount, #BMS.characters))
    print("[BMS·INIT] ========== BattleController 初始化结束 ==========")
end

-- ============================================================================
-- 先攻 / 回合管理
-- ============================================================================

--- 从 TurnManager 读取已排好的先攻顺序，构建 BMS.turnOrder
function BMS.RollAllInitiative()
    print("[BMS·TURN] RollAllInitiative 开始")
    if not world_ then
        print("[BMS·TURN] 错误: world_ 为 nil!")
        return
    end

    local tm = world_.turnManager
    BMS.roundNumber = tm:getRoundNumber()
    print(string.format("[BMS·TURN] TurnManager 当前轮数=%d, order长度=%d",
        BMS.roundNumber, #tm:getOrder()))

    -- 从 TurnManager 的 order 构建 turnOrder (映射 Entity→charData)
    BMS.turnOrder = {}
    local unmapped = 0
    for _, entity in ipairs(tm:getOrder()) do
        local found = false
        for _, c in ipairs(BMS.characters) do
            if c._entity == entity then
                table.insert(BMS.turnOrder, c)
                found = true
                break
            end
        end
        if not found then
            unmapped = unmapped + 1
            print(string.format("[BMS·TURN] 警告: Entity '%s' (id=%s) 无法映射到 charData!",
                entity.name or "?", tostring(entity.instanceId)))
        end
    end

    BMS.Log("--- 第 " .. BMS.roundNumber .. " 轮 ---")
    BMS.Log("回合顺序:")
    for i, c in ipairs(BMS.turnOrder) do
        BMS.Log(string.format("  %d. %s (HP %d/%d)", i, c.name, c.currentHP or 0, c.maxHP or 0))
    end

    if unmapped > 0 then
        print(string.format("[BMS·TURN] 警告: %d 个 Entity 未映射!", unmapped))
    end

    print(string.format("[BMS·TURN] turnOrder 构建完成: %d 个角色", #BMS.turnOrder))

    if BMS.onTurnOrderUpdate then
        BMS.onTurnOrderUpdate(BMS.turnOrder, 0)
    end

    -- 处理当前行动者
    BMS._handleCurrentEntity()
end

--- 检查并处理当前行动的实体
function BMS._handleCurrentEntity()
    if not world_ then
        print("[BMS·TURN] _handleCurrentEntity: world_ 为 nil")
        return
    end

    local tm = world_.turnManager
    local entity = tm:currentEntity()
    if not entity then
        print("[BMS·TURN] _handleCurrentEntity: 当前 Entity 为 nil (战斗可能已结束)")
        return
    end

    print(string.format("[BMS·TURN] _handleCurrentEntity: Entity='%s' id=%s team=%s",
        entity.name, tostring(entity.instanceId), entity.team))

    -- 找到对应 charData
    local charData = nil
    for i, c in ipairs(BMS.turnOrder) do
        if c._entity == entity then
            charData = c
            BMS.currentTurnIndex = i
            break
        end
    end

    if not charData then
        print(string.format("[BMS·TURN] 错误: Entity '%s' 无法映射到 charData!", entity.name))
        return
    end

    syncAll()
    BMS.currentCharacter = charData
    BMS.roundNumber = tm:getRoundNumber()
    -- 回合开始时重置多重攻击计数和双持状态
    charData.attacksLeft = 0
    charData.usedLightWeaponThisTurn = nil

    print(string.format("[BMS·TURN] >>> 第%d轮 第%d位: %s (%s) HP=%d/%d pos=(%d,%d) action=%s bonus=%s move=%.1f",
        BMS.roundNumber, BMS.currentTurnIndex, charData.name, entity.team,
        charData.currentHP or 0, charData.maxHP or 0,
        charData.gridX or -1, charData.gridZ or -1,
        tostring(charData.hasAction), tostring(charData.hasBonusAction),
        charData.movementLeft or 0))

    if BMS.onTurnOrderUpdate then
        BMS.onTurnOrderUpdate(BMS.turnOrder, BMS.currentTurnIndex)
    end
    if BMS.onCameraCenter then
        BMS.onCameraCenter(charData)
    end
    if BMS.onCharacterUpdate then
        BMS.onCharacterUpdate(charData)
    end

    if entity.team == "player" then
        print(string.format("[BMS·TURN] 玩家回合: %s -> SELECT_ACTION", charData.name))
        BMS.SetState(BMS.STATE.SELECT_ACTION)
    else
        print(string.format("[BMS·TURN] AI回合: %s -> ENEMY_THINKING", charData.name))
        BMS.SetState(BMS.STATE.ENEMY_THINKING)
    end
end

--- 检查胜败
---@return boolean true=战斗已结束
function BMS._checkVictoryDefeat()
    if not world_ then return false end
    if world_:isEnded() then
        syncAll()
        local winner = world_.result and world_.result.winner or "?"
        print(string.format("[BMS·UPDATE] 战斗结束! winner=%s", winner))
        if winner == "player" then
            BMS.SetState(BMS.STATE.VICTORY)
        else
            BMS.SetState(BMS.STATE.DEFEAT)
        end
        return true
    end
    return false
end

-- ============================================================================
-- 每帧更新 (由 BattleScreen 调用, 在 world:update() 之后)
-- ============================================================================

local updateLogCounter_ = 0
function BMS.Update(dt)
    if not world_ then return end
    if BMS.state == BMS.STATE.VICTORY or BMS.state == BMS.STATE.DEFEAT then return end

    syncAll()

    -- 检测回合切换
    local tm = world_.turnManager
    local currentEntity = tm:currentEntity()
    local currentId = currentEntity and currentEntity.instanceId or nil

    -- 每 120 帧打印一次心跳，确认 Update 在运行
    updateLogCounter_ = updateLogCounter_ + 1
    if updateLogCounter_ % 120 == 1 then
        print(string.format("[BMS·UPDATE] heartbeat #%d state=%s entityId=%s lastId=%s",
            updateLogCounter_, BMS.state, tostring(currentId), tostring(lastEntityId_)))
    end

    -- 1. ANIMATING: 等待世界处理完毕
    if BMS.state == BMS.STATE.ANIMATING then
        if not isWorldBusy() then
            print(string.format("[BMS·UPDATE] ANIMATING 结束, stateAfterAnim=%s currentId=%s lastId=%s",
                tostring(BMS.stateAfterAnim), tostring(currentId), tostring(lastEntityId_)))
            if BMS._checkVictoryDefeat() then return end
            -- 动画结束，回到目标状态
            local nextState = BMS.stateAfterAnim or BMS.STATE.SELECT_ACTION
            BMS.stateAfterAnim = nil
            -- 检测回合是否已推进 (EndTurnCommand 处理后)
            if currentId ~= lastEntityId_ then
                print(string.format("[BMS·UPDATE] 回合已推进: %s -> %s", tostring(lastEntityId_), tostring(currentId)))
                lastEntityId_ = currentId
                lastRoundNumber_ = tm:getRoundNumber()
                BMS._handleCurrentEntity()
            else
                BMS.SetState(nextState)
            end
        end
        return
    end

    -- 2. ENEMY_THINKING: AI 由 AICommandSource 驱动, 等待回合结束
    if BMS.state == BMS.STATE.ENEMY_THINKING then
        -- 每 180 帧(≈3s)打印一次完整诊断快照，无论是否 busy
        if updateLogCounter_ % 180 == 1 then
            local cmdBusy = not world_.commandSystem:isEmpty()
            local ruleBusy = not world_.ruleEngine:isEmpty()
            local animBusy = presentation_ and presentation_:isAnimating() or false
            local animInfo = animBusy and
                (presentation_.animQueue and presentation_.animQueue:currentEntryInfo() or "?") or "idle"
            print(string.format(
                "[BMS·AI·DIAG] state=ENEMY_THINKING entity=%s(%s) id=%s lastId=%s round=%s lastRound=%s | cmd=%s rule=%s anim=%s worldState=%s",
                currentEntity and currentEntity.name or "?",
                currentEntity and currentEntity.team or "?",
                tostring(currentId), tostring(lastEntityId_),
                tostring(tm:getRoundNumber()), tostring(lastRoundNumber_),
                tostring(cmdBusy), tostring(ruleBusy), animInfo,
                tostring(world_ and world_.state or "?")))
        end

        if isWorldBusy() then return end  -- AI 命令正在处理
        if BMS._checkVictoryDefeat() then return end
        -- 检测回合是否已推进（必须同时检查实体ID和轮次编号：
        -- 若死亡的实体被跳过后同一实体在新轮次行动，ID不变但轮次已变，否则卡死）
        local currentRound = tm:getRoundNumber()
        if currentId ~= lastEntityId_ or currentRound ~= lastRoundNumber_ then
            print(string.format("[BMS·UPDATE] AI回合推进: id %s->%s, round %s->%s",
                tostring(lastEntityId_), tostring(currentId),
                tostring(lastRoundNumber_), tostring(currentRound)))
            lastEntityId_ = currentId
            lastRoundNumber_ = currentRound
            BMS._handleCurrentEntity()
        else
            -- 世界不忙但 ID/轮次未变 → AI 可能未提交 EndTurn
            if updateLogCounter_ % 60 == 1 then
                print(string.format("[BMS·AI·STUCK?] 世界空闲但回合未推进: id=%s round=%s (AI可能未提交EndTurn)",
                    tostring(currentId), tostring(tm:getRoundNumber())))
            end
        end
        return
    end

    -- 3. 通用: 检测回合推进 (可能由外部命令触发)
    if currentId ~= lastEntityId_ then
        print(string.format("[BMS·UPDATE] 通用回合推进: %s -> %s (state=%s)",
            tostring(lastEntityId_), tostring(currentId), BMS.state))
        lastEntityId_ = currentId
        lastRoundNumber_ = tm:getRoundNumber()
        if BMS._checkVictoryDefeat() then return end
        BMS._handleCurrentEntity()
    end
end

-- ============================================================================
-- 可用动作列表 (复刻 BM.GetAvailableActions)
-- ============================================================================

function BMS.GetAvailableActions()
    local c = BMS.currentCharacter
    if not c or c.team ~= "player" then return {} end

    local actions = {}

    if c.movementLeft and c.movementLeft >= 1.0 then
        table.insert(actions, {id = "move", label = "移动 (" .. math.floor(c.movementLeft) .. "格)"})
    end

    if c.hasAction then
        table.insert(actions, {id = "attack", label = "武器攻击"})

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

        table.insert(actions, {id = "dash", label = "疾跑 (+" .. (c.speed or 6) .. "格移动)"})
        table.insert(actions, {id = "disengage", label = "撤离 (移动不引发借机攻击)"})
        table.insert(actions, {id = "dodge", label = "闪避 (攻击劣势/敏捷豁免优势)"})
        table.insert(actions, {id = "help", label = "协助 (为盟友提供优势)"})
        table.insert(actions, {id = "hide", label = "躲藏 (DC15隐匿检定)"})
    elseif c.attacksLeft and c.attacksLeft > 0 then
        table.insert(actions, {id = "attack", label = "额外攻击 (剩余" .. c.attacksLeft .. "次)"})
    end

    -- 附赠动作
    if c.hasBonusAction then
        local offhands = DnD.GetOffhandWeapons(c)
        if #offhands > 0 then
            local label = "双持攻击 [附赠] (" .. offhands[1].name .. ")"
            if c.nickFreeOffhand then
                label = "迅切攻击 [免费] (" .. offhands[1].name .. ")"
            end
            table.insert(actions, {id = "offhand_attack", label = label, weapons = offhands})
        end

        local hasCunning, cunningOptions = DnD.HasCunningAction(c)
        if hasCunning and cunningOptions then
            for _, opt in ipairs(cunningOptions) do
                if opt == "dash" then
                    table.insert(actions, {id = "cunning_dash", label = "灵巧疾跑 [附赠] (+" .. (c.speed or 6) .. "格)"})
                elseif opt == "disengage" then
                    table.insert(actions, {id = "cunning_disengage", label = "灵巧撤离 [附赠]"})
                elseif opt == "hide" then
                    table.insert(actions, {id = "cunning_hide", label = "灵巧隐匿 [附赠]"})
                end
            end
        end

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
        local offhands = DnD.GetOffhandWeapons(c)
        if #offhands > 0 then
            table.insert(actions, {id = "offhand_attack", label = "迅切攻击 [免费] (" .. offhands[1].name .. ")",
                weapons = offhands, nickFree = true})
        end
    end

    table.insert(actions, {id = "endturn", label = "结束回合"})
    return actions
end

-- ============================================================================
-- 动作选择 (复刻 BM.SelectAction, 简单动作本地处理, 复杂动作提交命令)
-- ============================================================================

function BMS.SelectAction(action)
    print(string.format("[BMS·ACTION] SelectAction('%s') state=%s char=%s",
        action, BMS.state, BMS.currentCharacter and BMS.currentCharacter.name or "nil"))
    if BMS.state ~= BMS.STATE.SELECT_ACTION then
        print("[BMS·ACTION] 忽略: 当前状态不是 SELECT_ACTION")
        return
    end
    local c = BMS.currentCharacter
    if not c or c.team ~= "player" then
        print("[BMS·ACTION] 忽略: 无玩家角色")
        return
    end

    -- === 移动 ===
    if action == "move" then
        local effectiveMovement = c.movementLeft
        if c.prone then
            effectiveMovement = effectiveMovement - math.floor(c.speed / 2)
        end
        -- 详细诊断日志
        print(string.format("[BMS·MOVE] %s: gridX=%s gridZ=%s speed=%s movementLeft=%s effectiveMovement=%s team=%s prone=%s",
            c.name,
            tostring(c.gridX), tostring(c.gridZ),
            tostring(c.speed), tostring(c.movementLeft),
            tostring(effectiveMovement), tostring(c.team), tostring(c.prone)))
        if effectiveMovement < 1.0 then
            BMS.Log(c.name .. " 没有剩余移动力")
            return
        end
        BMS.reachableTiles = Grid_.GetReachableTiles(c.gridX, c.gridZ, effectiveMovement, c.team)
        print(string.format("[BMS·MOVE] GetReachableTiles(%s,%s,%.1f,%s) => %d个格子",
            tostring(c.gridX), tostring(c.gridZ), effectiveMovement, tostring(c.team),
            #BMS.reachableTiles))
        if #BMS.reachableTiles == 0 then
            -- 检查起点格子状态
            if Grid_ and c.gridX and c.gridZ then
                local cell = Grid_.cells and Grid_.cells[c.gridX] and Grid_.cells[c.gridX][c.gridZ]
                if cell then
                    print(string.format("[BMS·MOVE] 起点格(%d,%d) terrain=%s blocksPath=%s occupant=%s",
                        c.gridX, c.gridZ,
                        tostring(cell.terrain), tostring(cell.blocksPath),
                        tostring(cell.occupant ~= nil)))
                else
                    print(string.format("[BMS·MOVE] 起点格(%s,%s)不存在! Grid_.cells=%s",
                        tostring(c.gridX), tostring(c.gridZ), tostring(Grid_.cells ~= nil)))
                end
            end
            BMS.Log(c.name .. " 无处可移动")
            return
        end
        Grid_.ShowMovementRange(BMS.reachableTiles)
        BMS.SetState(BMS.STATE.MOVE)

    -- === 武器攻击 ===
    elseif action == "attack" then
        if not c.hasAction and not (c.attacksLeft and c.attacksLeft > 0) then
            BMS.Log(c.name .. " 已使用行动")
            return
        end
        BMS.SetState(BMS.STATE.CHOOSE_WEAPON, {weapons = c.weapons})

    -- === 施法 ===
    elseif action == "spell" then
        if not c.hasAction then
            BMS.Log(c.name .. " 已使用行动")
            return
        end
        BMS.SetState(BMS.STATE.CHOOSE_SPELL, {
            cantrips = c.cantrips,
            spells = c.spells,
            spellSlots = c.spellSlots,
            pactSlots = c.pactSlots,
        })

    -- === 疾跑 (本地处理) ===
    elseif action == "dash" then
        if not c.hasAction then return end
        consumeAction(c)
        addMovement(c, c.speed)
        BMS.Log(string.format("%s 使用疾跑! 移动力 +%d, 当前: %d格",
            c.name, c.speed, math.floor(c.movementLeft)))
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 撤离 (本地处理) ===
    elseif action == "disengage" then
        if not c.hasAction then return end
        consumeAction(c)
        c.disengaged = true
        BMS.Log(c.name .. " 使用撤离! 本回合移动不会引发借机攻击")
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 闪避 (本地处理) ===
    elseif action == "dodge" then
        if not c.hasAction then return end
        consumeAction(c)
        c.isDodging = true
        BMS.Log(c.name .. " 使用闪避! 对方攻击骰具有劣势, 敏捷豁免具有优势")
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 副手攻击 ===
    elseif action == "offhand_attack" then
        local offhands = DnD.GetOffhandWeapons(c)
        if #offhands == 0 then return end
        if not c.nickFreeOffhand and not c.hasBonusAction then return end
        BMS.offhandWeapon = offhands[1]
        BMS.attackRange = offhands[1].rangeMax or offhands[1].range
        Grid_.ShowAttackRange(c.gridX, c.gridZ, BMS.attackRange, "enemy")
        BMS.SetState(BMS.STATE.CHOOSE_TARGET)

    -- === 灵巧疾跑 (本地处理) ===
    elseif action == "cunning_dash" then
        if not c.hasBonusAction then return end
        consumeBonusAction(c)
        addMovement(c, c.speed)
        BMS.Log(string.format("%s 使用灵巧疾跑 [附赠]! 移动力 +%d", c.name, c.speed))
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 灵巧撤离 (本地处理) ===
    elseif action == "cunning_disengage" then
        if not c.hasBonusAction then return end
        consumeBonusAction(c)
        c.disengaged = true
        BMS.Log(c.name .. " 使用灵巧撤离 [附赠]!")
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 灵巧隐匿 (本地处理) ===
    elseif action == "cunning_hide" then
        if not c.hasBonusAction then return end
        consumeBonusAction(c)
        local dexMod = DnD.GetAbilityModifier(c.dex or 10)
        local prof = (c.skillProficiencies and c.skillProficiencies["stealth"]) and c.profBonus or 0
        local roll = DnD.Roll(1, 20)
        local total = roll + dexMod + prof
        if total >= 15 then
            c.isHidden = true
            c.hideDC = total
            BMS.Log(string.format("%s 灵巧隐匿 [附赠]: %d+%d=%d >= DC15 成功!", c.name, roll, dexMod + prof, total))
        else
            BMS.Log(string.format("%s 灵巧隐匿 [附赠]: %d+%d=%d < DC15 失败", c.name, roll, dexMod + prof, total))
        end
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 附赠动作法术 ===
    elseif action == "bonus_spell" then
        if not c.hasBonusAction then return end
        BMS.SetState(BMS.STATE.CHOOSE_SPELL, {
            cantrips = {},
            spells = c.spells,
            spellSlots = c.spellSlots,
            pactSlots = c.pactSlots,
            bonusOnly = true,
        })

    -- === 协助 ===
    elseif action == "help" then
        if not c.hasAction then return end
        consumeAction(c)
        BMS.helpSource = c
        BMS.attackRange = 1
        BMS.pendingAction = "help"
        Grid_.ShowAttackRange(c.gridX, c.gridZ, 1, "all")
        BMS.SetState(BMS.STATE.CHOOSE_TARGET)

    -- === 躲藏 (本地处理) ===
    elseif action == "hide" then
        if not c.hasAction then return end
        consumeAction(c)
        local dexMod = DnD.GetAbilityModifier(c.dex or 10)
        local prof = (c.skillProficiencies and c.skillProficiencies["stealth"]) and c.profBonus or 0
        local roll = DnD.Roll(1, 20)
        local total = roll + dexMod + prof
        if total >= 15 then
            c.isHidden = true
            c.hideDC = total
            BMS.Log(string.format("%s 躲藏: %d+%d=%d >= DC15 成功!", c.name, roll, dexMod + prof, total))
        else
            BMS.Log(string.format("%s 躲藏: %d+%d=%d < DC15 失败", c.name, roll, dexMod + prof, total))
        end
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    -- === 结束回合 ===
    elseif action == "endturn" then
        BMS.EndTurn()
    end
end

-- ============================================================================
-- 武器 / 法术 / 法术位选择
-- ============================================================================

function BMS.SelectWeapon(weaponIndex)
    print(string.format("[BMS·ACTION] SelectWeapon(%d) state=%s", weaponIndex, BMS.state))
    if BMS.state ~= BMS.STATE.CHOOSE_WEAPON then return end
    local c = BMS.currentCharacter
    local weapon = c.weapons and c.weapons[weaponIndex]
    if not weapon then
        print("[BMS·ACTION] SelectWeapon: 无效武器索引")
        return
    end
    print(string.format("[BMS·ACTION] 选择武器: %s range=%d", weapon.name or "?", weapon.rangeMax or weapon.range or 0))
    BMS.selectedWeapon = weapon
    BMS.selectedSpell = nil
    BMS.attackRange = weapon.rangeMax or weapon.range
    Grid_.ShowAttackRange(c.gridX, c.gridZ, BMS.attackRange, "enemy")
    BMS.SetState(BMS.STATE.CHOOSE_TARGET)
end

function BMS.SelectSpell(spellType, spellIndex)
    print(string.format("[BMS·ACTION] SelectSpell('%s', %d) state=%s", spellType, spellIndex, BMS.state))
    if BMS.state ~= BMS.STATE.CHOOSE_SPELL then return end
    local c = BMS.currentCharacter

    if spellType == "cantrip" then
        local spell = c.cantrips and c.cantrips[spellIndex]
        if not spell then
            print("[BMS·ACTION] SelectSpell: 无效戏法索引")
            return
        end
        print(string.format("[BMS·ACTION] 选择戏法: %s range=%d", spell.name or "?", spell.range or 0))
        BMS.selectedSpellType = "cantrip"
        BMS.selectedCastLevel = 0
        BMS.selectedSpell = spell
        BMS.selectedWeapon = nil
        BMS.attackRange = spell.range
        BMS._showSpellTargetRange(c, spell)
        if not BMS._tryAutocast(spell) then
            BMS.SetState(BMS.STATE.CHOOSE_TARGET)
        end
    else
        local spell = c.spells and c.spells[spellIndex]
        if not spell then
            print("[BMS·ACTION] SelectSpell: 无效法术索引")
            return
        end
        print(string.format("[BMS·ACTION] 选择法术: %s lv=%d range=%d type=%s",
            spell.name or "?", spell.level or 0, spell.range or 0, spell.type or "?"))
        if spell.isReaction then
            BMS.Log(spell.name .. " 只能作为反应使用")
            return
        end

        local minLevel = spell.level or 1
        if minLevel == 0 then
            -- at-will 法术
            BMS.selectedSpellType = "spell"
            BMS.selectedCastLevel = 0
            BMS.selectedSpell = spell
            BMS.selectedWeapon = nil
            BMS.attackRange = spell.range
            BMS._showSpellTargetRange(c, spell)
            if not BMS._tryEnterMultiTarget(spell) then
                if not BMS._tryAutocast(spell) then
                    BMS.SetState(BMS.STATE.CHOOSE_TARGET)
                end
            end
            return
        end

        local availableLevels = DnD.GetAvailableSlotLevels(c, minLevel)
        if #availableLevels == 0 then
            BMS.Log("没有可用的法术位!")
            return
        end

        BMS.selectedSpellType = "spell"
        BMS.selectedSpell = spell
        BMS.selectedWeapon = nil

        if #availableLevels == 1 then
            BMS.selectedCastLevel = availableLevels[1]
            BMS.attackRange = spell.range
            BMS._showSpellTargetRange(c, spell)
            if not BMS._tryEnterMultiTarget(spell) then
                if not BMS._tryAutocast(spell) then
                    BMS.SetState(BMS.STATE.CHOOSE_TARGET)
                end
            end
        else
            BMS.SetState(BMS.STATE.CHOOSE_SPELL_LEVEL, {
                spell = spell,
                availableLevels = availableLevels,
            })
        end
    end
end

function BMS.SelectSpellLevel(level)
    print(string.format("[BMS·ACTION] SelectSpellLevel(%d) spell=%s",
        level, BMS.selectedSpell and BMS.selectedSpell.name or "nil"))
    if BMS.state ~= BMS.STATE.CHOOSE_SPELL_LEVEL then return end
    BMS.selectedCastLevel = level
    BMS.attackRange = BMS.selectedSpell.range
    BMS.selectedWeapon = nil
    BMS._showSpellTargetRange(BMS.currentCharacter, BMS.selectedSpell)
    if not BMS._tryEnterMultiTarget(BMS.selectedSpell) then
        if not BMS._tryAutocast(BMS.selectedSpell) then
            BMS.SetState(BMS.STATE.CHOOSE_TARGET)
        end
    end
end

--- 辅助: 显示法术射程
function BMS._showSpellTargetRange(caster, spell)
    if spell.teleportRange then
        Grid_.ShowTeleportRange(caster.gridX, caster.gridZ, spell.teleportRange)
    elseif spell.type == "heal" or spell.type == "buff" then
        Grid_.ShowFriendlyRange(caster.gridX, caster.gridZ, spell.range, caster.team)
    elseif isAoESpell(spell) then
        Grid_.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, nil)
    elseif spell.type == "save" then
        Grid_.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, "enemy")
    else
        Grid_.ShowAttackRange(caster.gridX, caster.gridZ, spell.range, "enemy")
    end
end

--- 辅助: casterCentered 法术（如雷鸣波），直接以施法者位置施放，无需选落点
--- 返回 true 表示已自动提交命令，调用方不需再进入 CHOOSE_TARGET
function BMS._tryAutocast(spell)
    if not spell.casterCentered then return false end
    local c = BMS.currentCharacter
    if not c then return false end
    print(string.format("[BMS·ACTION] _tryAutocast: %s 以施法者(%d,%d)为中心自动施放",
        spell.name or "?", c.gridX, c.gridZ))
    Grid_.ClearHighlights()
    BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)
    submitCommand(CastSpellCommand.new(
        c._entity, getRawSpellData(spell), {gridX = c.gridX, gridY = c.gridZ},
        BMS.selectedCastLevel or spell.level or 0
    ))
    return true
end

--- 辅助: 尝试进入多目标选择
function BMS._tryEnterMultiTarget(spell)
    local mt = spell.maxTargets
    if mt and spell.upcastTargets then
        local castLevel = BMS.selectedCastLevel or spell.level or 1
        local baseLevel = spell.level or 1
        mt = mt + (castLevel - baseLevel) * (spell.upcastTargets or 0)
    end
    if not mt or mt <= 1 then return false end
    BMS.selectedTargets = {}
    BMS.maxTargetCount = mt
    BMS.allowDuplicateTargets = spell.allowDuplicateTargets or false
    BMS.SetState(BMS.STATE.CHOOSE_MULTI_TARGET)
    return true
end

-- ============================================================================
-- 格子点击
-- ============================================================================

function BMS.OnTileClicked(gx, gz)
    print(string.format("[BMS·CLICK] OnTileClicked(%d,%d) state=%s", gx, gz, BMS.state))
    if BMS.state == BMS.STATE.ANIMATING then
        print("[BMS·CLICK] 忽略: 正在动画中")
        return
    end
    if BMS.state == BMS.STATE.MOVE then
        BMS._handleMoveClick(gx, gz)
    elseif BMS.state == BMS.STATE.CHOOSE_TARGET then
        BMS._handleTargetClick(gx, gz)
    elseif BMS.state == BMS.STATE.CHOOSE_MULTI_TARGET then
        BMS._handleMultiTargetClick(gx, gz)
    else
        print(string.format("[BMS·CLICK] 忽略: 状态 %s 不处理点击", BMS.state))
    end
end

--- 移动点击: 提交 MoveCommand
function BMS._handleMoveClick(gx, gz)
    print(string.format("[BMS·CLICK] _handleMoveClick(%d,%d)", gx, gz))
    local c = BMS.currentCharacter
    local found = nil
    for _, tile in ipairs(BMS.reachableTiles) do
        if tile.gx == gx and tile.gz == gz then
            found = tile
            break
        end
    end
    if not found then
        print(string.format("[BMS·CLICK] 移动目标(%d,%d)不在可达范围(%d格)内", gx, gz, #BMS.reachableTiles))
        BMS.Log("目标不在移动范围内")
        return
    end

    -- 倒地起身
    if c.prone then
        local standCost = math.floor(c.speed / 2)
        c.movementLeft = c.movementLeft - standCost
        c.prone = false
        BMS.Log(string.format("%s 从倒地中起身 (消耗 %d 格)", c.name, standCost))
    end

    Grid_.ClearHighlights()
    BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)

    -- 提交移动命令
    local entity = c._entity
    if entity then
        print(string.format("[BMS·CLICK] 提交移动: %s (%d,%d)->(%d,%d)",
            c.name, c.gridX or -1, c.gridZ or -1, gx, gz))
        submitCommand(MoveCommand.new(entity, gx, gz))
    else
        print("[BMS·CLICK] 错误: 角色无关联Entity, 移动命令未提交!")
    end
end

--- 目标点击: 提交攻击/法术命令
function BMS._handleTargetClick(gx, gz)
    local c = BMS.currentCharacter
    local target = getCharAt(gx, gz)
    print(string.format("[BMS·CLICK] _handleTargetClick(%d,%d) target=%s spell=%s weapon=%s pending=%s",
        gx, gz,
        target and target.name or "nil",
        BMS.selectedSpell and BMS.selectedSpell.name or "nil",
        BMS.selectedWeapon and BMS.selectedWeapon.name or "nil",
        tostring(BMS.pendingAction)))

    -- 特殊动作分支 (help / hexblade_curse)
    if BMS.pendingAction then
        BMS._handlePendingAction(target, gx, gz)
        return
    end

    local spell = BMS.selectedSpell

    -- AoE 法术: 目标是格子
    if isAoESpell(spell) then
        BMS._handleAoETarget(gx, gz)
        return
    end

    -- 传送法术: 目标是空格子
    if spell and spell.teleportRange then
        BMS._handleTeleportTarget(gx, gz)
        return
    end

    -- 标准攻击/法术: 需要目标单位
    if not target then
        BMS.Log("该格子没有目标")
        return
    end
    if not target.alive then
        -- 濒死角色可作为治疗法术目标
        local isHealSpell = spell and (spell.type == "heal" or spell.type == "buff")
        if target.dying and isHealSpell then
            -- 允许选择濒死队友
        else
            BMS.Log("目标已死亡")
            return
        end
    end

    -- 射程检查
    local dist = gridDistance(c.gridX, c.gridZ, target.gridX, target.gridZ)
    if dist > BMS.attackRange then
        BMS.Log("目标超出射程!")
        return
    end

    Grid_.ClearHighlights()

    -- 提交命令
    local attackerEntity = c._entity
    local defenderEntity = target._entity

    if spell then
        -- 法术攻击/法术豁免（使用原始 spellData，含 effects 供 SpellResolver 解析）
        print(string.format("[BMS·CLICK] 提交法术: %s -> %s (%s) lv=%d",
            c.name, target.name, spell.name, BMS.selectedCastLevel or spell.level or 0))
        BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)
        submitCommand(CastSpellCommand.new(
            attackerEntity, getRawSpellData(spell), defenderEntity,
            BMS.selectedCastLevel or spell.level or 0
        ))
    elseif BMS.offhandWeapon then
        -- 副手攻击
        print(string.format("[BMS·CLICK] 提交副手攻击: %s -> %s (%s)",
            c.name, target.name, BMS.offhandWeapon.name or "?"))
        if not c.nickFreeOffhand then
            consumeBonusAction(c)
        end
        BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)
        submitCommand(AttackCommand.new(attackerEntity, defenderEntity, BMS.offhandWeapon))
        BMS.offhandWeapon = nil
    elseif BMS.selectedWeapon then
        -- 武器攻击 (含多重攻击管理)
        -- Extra Attack: 首次攻击时初始化攻击次数并消耗行动，后续额外攻击只递减
        if c.attacksLeft == 0 then
            c.attacksLeft = DnD.GetAttacksPerAction(c)
            consumeAction(c)
        end
        c.attacksLeft = c.attacksLeft - 1
        -- 记录本回合使用的武器，用于双持副手攻击判定 (Two-Weapon Fighting)
        -- 条件: 单手近战武器 + (轻型 or finesse or 双持客专长)
        local selW = BMS.selectedWeapon
        if selW and not selW.twoHanded and not selW.ranged then
            local isDualWielder = c.passiveTags and c.passiveTags["dual_wielder"]
            if selW.light or selW.finesse or isDualWielder then
                c.usedLightWeaponThisTurn = selW
            end
        end
        print(string.format("[BMS·CLICK] 提交武器攻击: %s -> %s (%s) attacksLeft=%d TWF=%s",
            c.name, target.name, BMS.selectedWeapon.name or "?", c.attacksLeft,
            tostring(c.usedLightWeaponThisTurn ~= nil)))
        BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)
        submitCommand(AttackCommand.new(attackerEntity, defenderEntity, BMS.selectedWeapon))
    end
end

--- 多目标点击
function BMS._handleMultiTargetClick(gx, gz)
    print(string.format("[BMS·CLICK] _handleMultiTargetClick(%d,%d) selected=%d/%d",
        gx, gz, #BMS.selectedTargets, BMS.maxTargetCount))
    local c = BMS.currentCharacter
    local spell = BMS.selectedSpell
    if not spell then return end

    local target = getCharAt(gx, gz)
    if not target then BMS.Log("该格子没有目标"); return end
    if not target.alive then BMS.Log("目标已死亡"); return end

    local dist = gridDistance(c.gridX, c.gridZ, target.gridX, target.gridZ)
    if dist > (spell.range or 999) then BMS.Log("目标超出射程!"); return end

    local isAllySpell = (spell.type == "heal" or spell.type == "buff")
    if isAllySpell then
        if target.team ~= c.team then BMS.Log("只能对友军使用!"); return end
    else
        if target.team == c.team then BMS.Log("不能攻击友军!"); return end
    end

    if not BMS.allowDuplicateTargets then
        for _, t in ipairs(BMS.selectedTargets) do
            if t == target then BMS.Log(target.name .. " 已经被选择!"); return end
        end
    end

    table.insert(BMS.selectedTargets, target)
    BMS.Log(string.format("选择目标: %s (%d/%d)",
        target.name, #BMS.selectedTargets, BMS.maxTargetCount))

    if FT_ then FT_.ShowSkillName(target, string.format("%d/%d", #BMS.selectedTargets, BMS.maxTargetCount)) end
    if BMS.onStateChange then BMS.onStateChange(BMS.STATE.CHOOSE_MULTI_TARGET) end

    -- 选满后提交
    if #BMS.selectedTargets >= BMS.maxTargetCount then
        BMS._resolveMultiTarget()
    end
end

--- 解析多目标法术
function BMS._resolveMultiTarget()
    local c = BMS.currentCharacter
    local spell = BMS.selectedSpell
    if not c or not spell then return end
    local targetNames = {}
    for _, t in ipairs(BMS.selectedTargets) do table.insert(targetNames, t.name) end
    print(string.format("[BMS·CLICK] _resolveMultiTarget: %s -> [%s] (%s lv=%d)",
        c.name, table.concat(targetNames, ","), spell.name, BMS.selectedCastLevel or 0))

    Grid_.ClearHighlights()
    BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)

    -- 将 charData 目标转为 Entity 列表
    local targetEntities = {}
    for _, t in ipairs(BMS.selectedTargets) do
        if t._entity then table.insert(targetEntities, t._entity) end
    end

    submitCommand(CastSpellCommand.new(
        c._entity, getRawSpellData(spell), targetEntities,
        BMS.selectedCastLevel or spell.level or 0
    ))

    BMS.selectedTargets = {}
    BMS.maxTargetCount = 0
end

--- 处理 AoE 法术目标
function BMS._handleAoETarget(gx, gz)
    print(string.format("[BMS·CLICK] _handleAoETarget(%d,%d)", gx, gz))
    local c = BMS.currentCharacter
    local spell = BMS.selectedSpell
    if not c or not spell then return end

    -- 计算有效射程：range=0 表示施法者为原点（如锥形/线形），
    -- 此时允许玩家点任意方向格子来指定方向，使用 AoE 形状本身的延伸距离
    local effectiveRange = spell.range or 0
    if effectiveRange == 0 and not spell.casterCentered then
        effectiveRange = math.max(
            AoEShapes.FeetToGrids(spell.coneLength or 0),
            AoEShapes.FeetToGrids(spell.lineLength or 0),
            AoEShapes.FeetToGrids(spell.aoeSideLength or 0),
            1
        )
    elseif effectiveRange == 0 then
        effectiveRange = 999  -- casterCentered 不应进入此函数，保底允许任意格
    end

    local dist = gridDistance(c.gridX, c.gridZ, gx, gz)
    if dist > effectiveRange then
        BMS.Log("超出射程!")
        return
    end

    Grid_.ClearHighlights()
    BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)

    -- AoE 法术目标是坐标（使用原始 spellData）
    submitCommand(CastSpellCommand.new(
        c._entity, getRawSpellData(spell), {gridX = gx, gridY = gz},
        BMS.selectedCastLevel or spell.level or 0
    ))
end

--- 处理传送法术目标
function BMS._handleTeleportTarget(gx, gz)
    print(string.format("[BMS·CLICK] _handleTeleportTarget(%d,%d)", gx, gz))
    local c = BMS.currentCharacter
    local spell = BMS.selectedSpell
    if not c or not spell then return end

    local dist = gridDistance(c.gridX, c.gridZ, gx, gz)
    if dist > (spell.teleportRange or 999) then
        BMS.Log("超出传送范围!")
        return
    end

    -- 检查目标格可通行
    local occupied = getCharAt(gx, gz)
    if occupied then
        BMS.Log("目标格已被占据!")
        return
    end

    Grid_.ClearHighlights()
    BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)

    submitCommand(CastSpellCommand.new(
        c._entity, getRawSpellData(spell), {gridX = gx, gridY = gz},
        BMS.selectedCastLevel or spell.level or 0
    ))
end

--- 处理待定特殊动作 (help / hexblade_curse)
function BMS._handlePendingAction(target, gx, gz)
    print(string.format("[BMS·CLICK] _handlePendingAction: action=%s target=%s",
        tostring(BMS.pendingAction), target and target.name or "nil"))
    local c = BMS.currentCharacter
    if not c then return end

    if BMS.pendingAction == "help" then
        if not target then BMS.Log("请选择一个目标"); return end
        local dist = gridDistance(c.gridX, c.gridZ, target.gridX, target.gridZ)
        if dist > 1 then BMS.Log("目标必须在5尺(1格)内!"); return end
        if target.team == c.team then
            target.helpAttackAdv = true
            BMS.Log(string.format("%s 协助 %s! 下次攻击获得优势", c.name, target.name))
        else
            target.helpAdvTarget = true
            BMS.Log(string.format("%s 标记 %s! 友方下次攻击该目标获得优势", c.name, target.name))
        end
        Grid_.ClearHighlights()
        BMS.pendingAction = nil
        BMS.helpSource = nil
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)

    elseif BMS.pendingAction == "hexblade_curse" then
        if not target then BMS.Log("请选择一个目标"); return end
        if target.team == c.team then BMS.Log("不能诅咒友军!"); return end
        local dist = gridDistance(c.gridX, c.gridZ, target.gridX, target.gridZ)
        if dist > (BMS.attackRange or 6) then BMS.Log("目标超出射程!"); return end
        -- 标记诅咒
        target.hexbladeCursed = true
        target.hexbladeCurseBy = c
        BMS.Log(string.format("%s 对 %s 施加邪术师诅咒!", c.name, target.name))
        Grid_.ClearHighlights()
        BMS.pendingAction = nil
        BMS.pendingFeatureIndex = nil
        if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
        BMS.SetState(BMS.STATE.SELECT_ACTION)
    end
end

-- ============================================================================
-- 取消 / 撤销
-- ============================================================================

function BMS.CancelAction()
    print(string.format("[BMS·ACTION] CancelAction state=%s", BMS.state))
    if BMS.state == BMS.STATE.ANIMATING then return end
    if BMS.state == BMS.STATE.AWAITING_REACTION then return end
    if BMS.state == BMS.STATE.MOVE or
       BMS.state == BMS.STATE.CHOOSE_WEAPON or
       BMS.state == BMS.STATE.CHOOSE_SPELL or
       BMS.state == BMS.STATE.CHOOSE_SPELL_LEVEL or
       BMS.state == BMS.STATE.CHOOSE_TARGET or
       BMS.state == BMS.STATE.CHOOSE_AOE_TARGET or
       BMS.state == BMS.STATE.CHOOSE_MULTI_TARGET then
        Grid_.ClearHighlights()
        if Grid_.ClearAoEPreview then Grid_.ClearAoEPreview() end
        if BMS.currentCharacter then
            Grid_.ShowSelectedTile(BMS.currentCharacter.gridX, BMS.currentCharacter.gridZ)
        end
        BMS.selectedWeapon = nil
        BMS.selectedSpell = nil
        BMS.selectedCastLevel = nil
        BMS.offhandWeapon = nil
        BMS.pendingAction = nil
        BMS.pendingFeatureIndex = nil
        BMS.helpSource = nil
        BMS.selectedTargets = {}
        BMS.maxTargetCount = 0
        BMS.SetState(BMS.STATE.SELECT_ACTION)
    end
end

function BMS.UndoLastMultiTarget()
    print(string.format("[BMS·ACTION] UndoLastMultiTarget selected=%d", #BMS.selectedTargets))
    if BMS.state ~= BMS.STATE.CHOOSE_MULTI_TARGET then return end
    if #BMS.selectedTargets == 0 then
        BMS.CancelAction()
        return
    end
    local removed = table.remove(BMS.selectedTargets)
    BMS.Log(string.format("取消选择: %s (%d/%d)",
        removed.name, #BMS.selectedTargets, BMS.maxTargetCount))
    if BMS.onStateChange then
        BMS.onStateChange(BMS.STATE.CHOOSE_MULTI_TARGET)
    end
end

-- ============================================================================
-- 结束回合
-- ============================================================================

function BMS.EndTurn()
    local c = BMS.currentCharacter
    if not c then
        print("[BMS·TURN] EndTurn: currentCharacter 为 nil")
        return
    end
    print(string.format("[BMS·TURN] EndTurn: %s (round=%d idx=%d)",
        c.name, BMS.roundNumber, BMS.currentTurnIndex))

    Grid_.ClearHighlights()
    BMS.EnterAnimating(BMS.STATE.SELECT_ACTION)

    local entity = c._entity
    if entity then
        submitCommand(EndTurnCommand.new(entity))
    else
        print("[BMS·TURN] 错误: EndTurn 角色无关联Entity!")
    end
end

-- ============================================================================
-- 状态效果
-- ============================================================================

function BMS.GetStatusEffects(character)
    if not character then return {} end
    -- 优先从 Entity 的 ConditionComp 读取
    local entity = character._entity
    if entity then
        local cc = entity:conditions()
        if cc then return cc.activeConditions or {} end
    end
    return character.statusEffects or {}
end

function BMS.GetStatusEffectName(effectType)
    -- 简单映射表
    local NAMES = {
        blessed = "祝福", hexed = "妖术", blinded = "目盲",
        prone = "倒地", restrained = "束缚",
        stunned = "震慑", paralyzed = "麻痹",
        unconscious = "昏迷", frightened = "恐惧",
        charmed = "魅惑", poisoned = "中毒",
        invisible = "隐身", dodge = "闪避",
        concentrating = "专注", hunters_mark = "猎人印记",
        hexblade_curse = "邪术师诅咒", spirit_guardians = "灵体守卫",
        phantasmal_killer = "幻影杀手",
    }
    return NAMES[effectType] or effectType
end

function BMS.GetStatusEffectCategory(effectType)
    local BUFFS = {
        blessed = true, invisible = true, dodge = true,
        hunters_mark = true, spirit_guardians = true,
    }
    local DEBUFFS = {
        hexed = true, blinded = true, prone = true,
        restrained = true, stunned = true, paralyzed = true,
        unconscious = true, frightened = true, charmed = true,
        poisoned = true, hexblade_curse = true, phantasmal_killer = true,
    }
    if BUFFS[effectType] then return "buff" end
    if DEBUFFS[effectType] then return "debuff" end
    return "neutral"
end

-- ============================================================================
-- 职业能力
-- ============================================================================

function BMS.GetActivatableFeatures()
    local c = BMS.currentCharacter
    if not c or c.team ~= "player" then return {} end
    if not c.features then return {} end

    local result = {}
    for i, f in ipairs(c.features) do
        if f.type ~= "passive" and f.type ~= "extra_attack" then
            local canUse = false
            local actionCost = f.actionType or "action"
            local hasUses = true
            if f.uses ~= nil and f.maxUses ~= nil then
                hasUses = f.uses > 0
            end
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
                index = i, name = f.name, type = f.type,
                actionType = actionCost, uses = f.uses, maxUses = f.maxUses,
                effect = f.effect or "", canUse = canUse,
            })
        end
    end
    return result
end

function BMS.UseFeature(featureIndex)
    print(string.format("[BMS·ACTION] UseFeature(%d) state=%s", featureIndex, BMS.state))
    if BMS.state ~= BMS.STATE.SELECT_ACTION then return end
    local c = BMS.currentCharacter
    if not c or c.team ~= "player" then return end
    if not c.features or not c.features[featureIndex] then
        print("[BMS·ACTION] UseFeature: 无效特性索引")
        return
    end

    local f = c.features[featureIndex]
    print(string.format("[BMS·ACTION] UseFeature: %s type=%s actionType=%s uses=%s/%s",
        f.name or "?", f.type or "?", f.actionType or "action",
        tostring(f.uses), tostring(f.maxUses)))
    if f.uses ~= nil and f.uses <= 0 then
        BMS.Log(f.name .. " 已无剩余使用次数")
        return
    end

    local actionCost = f.actionType or "action"
    if actionCost == "bonus" then
        if not c.hasBonusAction then return end
        consumeBonusAction(c)
    elseif actionCost == "action" then
        if not c.hasAction then return end
        consumeAction(c)
    elseif actionCost == "reaction" then
        if not c.hasReaction then return end
        consumeReaction(c)
    end

    if f.uses ~= nil then f.uses = f.uses - 1 end

    if f.type == "second_wind" then
        local healCount = f.healCount or 1
        local healDice = f.healDice or 10
        local healMod = f.healMod or (c.level or 1)
        local healRoll = DnD.Roll(healCount, healDice)
        local totalHeal = healRoll + healMod
        local oldHP = c.currentHP
        c.currentHP = math.min(c.maxHP, c.currentHP + totalHeal)
        local actualHeal = c.currentHP - oldHP
        -- 同步到 Entity
        local entity = c._entity
        if entity then entity:health().hpLeft = c.currentHP end
        BMS.Log(string.format("%s 使用再振旗鼓! 恢复 %dd%d+%d=%d HP (实际 %d)",
            c.name, healCount, healDice, healMod, totalHeal, actualHeal))

    elseif f.type == "hexblade_curse" then
        BMS.pendingAction = "hexblade_curse"
        BMS.pendingFeatureIndex = featureIndex
        BMS.attackRange = f.range or 6
        Grid_.ShowAttackRange(c.gridX, c.gridZ, BMS.attackRange, "enemy")
        BMS.SetState(BMS.STATE.CHOOSE_TARGET)
        return

    elseif f.type == "action_surge" then
        c.hasAction = true
        c.actionSurgeUsed = true
        local entity = c._entity
        if entity then entity:battleRes().actionLeft = 1 end
        BMS.Log(string.format("%s 使用动作如潮! 获得额外行动! [剩余%d/%d次]",
            c.name, f.uses or 0, f.maxUses or 0))
    else
        BMS.Log(string.format("%s 使用 %s! %s [剩余%d/%d次]",
            c.name, f.name, f.effect or "", f.uses or 0, f.maxUses or 0))
    end

    if BMS.onCharacterUpdate then BMS.onCharacterUpdate(c) end
    BMS.SetState(BMS.STATE.SELECT_ACTION)
end

-- ============================================================================
-- 法术反制链 (暂用存根, 后续完善)
-- ============================================================================

function BMS.GetReactionChainInfo()
    return false, false, nil, nil
end

function BMS.PlayerCounterAtLevel(level)
    -- TODO: 接入新框架的反制系统
end

function BMS.PlayerSkipCounter()
    -- TODO: 接入新框架的反制系统
end

-- ============================================================================
-- AoE 形状参数构建 (复刻 BM.BuildAoEShapeParams)
-- ============================================================================

function BMS.BuildAoEShapeParams(spell, casterX, casterZ, targetX, targetZ)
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
        if spell.casterCentered then
            params.cx = casterX
            params.cz = casterZ
        else
            params.cx = targetX
            params.cz = targetZ
        end
        params.sideLength = spell.aoeSideLength or 3
        params.excludeCenter = true
    elseif shape == "emanation" then
        params.cx = casterX
        params.cz = casterZ
        params.radius = spell.aoeRadius or 1
    else
        params.shape = "sphere"
        params.cx = targetX
        params.cz = targetZ
        params.radius = spell.aoeRadius or 4
    end

    return params
end

-- ============================================================================
-- 集会信息 (兼容存根)
-- ============================================================================

function BMS.GetCovenInfo()
    return { active = BMS.covenActive, slots = BMS.covenSlots, hags = BMS.hags }
end

-- ============================================================================
-- 清理
-- ============================================================================

function BMS.Shutdown()
    print("[BMS·INIT] ========== BattleController Shutdown ==========")
    print(string.format("[BMS·INIT] Shutdown: 角色=%d 回合=%d 状态=%s",
        #BMS.characters, BMS.roundNumber, BMS.state))
    world_        = nil
    playerSource_ = nil
    gridData_     = nil
    Grid_         = nil
    presentation_ = nil
    FT_           = nil
    VFX_          = nil
    entityMap_    = {}
    lastEntityId_ = nil
    lastRoundNumber_ = nil

    BMS.state            = BMS.STATE.INIT
    BMS.characters       = {}
    BMS.turnOrder        = {}
    BMS.currentCharacter = nil
    BMS.combatLog        = {}
    BMS.reachableTiles   = {}
    BMS.selectedWeapon   = nil
    BMS.selectedSpell    = nil
    BMS.selectedTargets  = {}

    -- 清空回调
    BMS.onStateChange      = nil
    BMS.onCombatLog        = nil
    BMS.onCharacterUpdate  = nil
    BMS.onTurnOrderUpdate  = nil
    BMS.onCovenStatusChange = nil
    BMS.onCameraCenter     = nil
    BMS.onReactionChain    = nil
end

return BMS
