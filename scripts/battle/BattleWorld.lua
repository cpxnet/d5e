---============================================================
--- BattleWorld - 顶层调度器
--- 五阶段主循环：CommandInput → CommandExecute → Event → Adjudication → Rule
---============================================================

local BattleBase = require("battle.BattleBase")
local EventBus = require("battle.event.EventBus")
local RuleEngine = require("battle.rule.RuleEngine")
local CommandSystem = require("battle.command.CommandSystem")
local CommandInputSystem = require("battle.command.CommandInputSystem")
local TurnManager = require("battle.TurnManager")
local BattleRNG = require("battle.BattleRNG")
local BattleLogger = require("battle.BattleLogger")

local OpportunityAttackSystem = require("battle.systems.OpportunityAttackSystem")

local WorldState = BattleBase.WorldState

local BattleWorld = {}

---@param config table {seed, entities, logLevel}
---@return table
function BattleWorld.new(config)
    config = config or {}

    local world = {
        _type = "BattleWorld",
        instanceId = BattleBase.nextId(),
        frameId = 0,
        state = WorldState.RUNNING,

        -- 实体列表
        entities = {},

        -- 子系统
        rng = BattleRNG.new(config.seed),
        logger = BattleLogger.new({ level = config.logLevel }),
        eventBus = EventBus.new(),
        turnManager = TurnManager.new(),
        commandInput = CommandInputSystem.new(),
        commandSystem = CommandSystem.new(),
        ruleEngine = RuleEngine.new(),

        -- 战斗结果
        result = nil,  -- {winner="player"|"enemy", reason="..."}
    }

    --- 添加实体
    ---@param entity table Entity
    function world:addEntity(entity)
        table.insert(self.entities, entity)
    end

    --- 初始化战斗（添加完所有实体后调用）
    function world:init()
        self.turnManager:init(self.entities, self.rng)

        -- 打印先攻顺序
        self.logger:info("=== 战斗开始 ===")
        self.logger:info("先攻顺序:")
        for i, entity in ipairs(self.turnManager:getOrder()) do
            local hp = entity:health()
            self.logger:info(string.format(
                "  %d. %s (队伍:%s, HP:%d/%d, AC:%d)",
                i, entity.name, entity.team,
                hp.hpLeft, hp.hpMax,
                entity:character().ac
            ))
        end

        -- 初始化借机攻击系统
        OpportunityAttackSystem.init(self)

        -- 开始第一个回合
        self.turnManager:startFirstTurn(self.ruleEngine)
    end

    --- 五阶段主循环（每逻辑帧调用一次）
    function world:update()
        if self.state ~= WorldState.RUNNING then return end

        self.frameId = self.frameId + 1
        self.logger:setFrameId(self.frameId)

        -- Phase 1: CommandInputPhase
        self.commandInput:tick(self, self.frameId)

        -- Phase 2: CommandExecutePhase
        self.commandSystem:executeFrameBatch(self)

        -- Phase 3: EventPhase
        self.eventBus:dispatchBuffered(self)

        -- Phase 4: AdjudicationPhase
        self.commandSystem:adjudicate(self)

        -- Phase 5: RulePhase
        self.ruleEngine:executeFrameBatch(self)

        -- 帧末：回合推进检查
        self.turnManager:tryAdvance(self.ruleEngine, self.commandSystem)

        -- 帧末：战斗结束检查
        self:_checkBattleEnd()

        -- 帧末：表现层等待检查
        if self.eventBus:hasPendingPresentation() then
            -- 阶段一不等待表现层，直接消费
            self.eventBus:consumePresentationEvents()
        end
    end

    --- 战斗结束检查
    function world:_checkBattleEnd()
        if self.state == WorldState.ENDING then return end

        local playerDefeated = self.turnManager:isTeamDefeated("player")
        local enemyDefeated = self.turnManager:isTeamDefeated("enemy")

        if enemyDefeated then
            self.state = WorldState.ENDING
            self.result = { winner = "player", reason = "所有敌人被击败" }
            self.logger:info("=== 战斗结束：玩家胜利! ===")
        elseif playerDefeated then
            self.state = WorldState.ENDING
            self.result = { winner = "enemy", reason = "所有玩家角色倒下" }
            self.logger:info("=== 战斗结束：敌方胜利! ===")
        end
    end

    --- 表现层演出完毕后回调
    function world:resumeFromPresentation()
        if self.state == WorldState.WAITING_PRESENTATION then
            self.state = WorldState.RUNNING
        end
    end

    --- 查询接口
    function world:findEntityById(instanceId)
        for _, entity in ipairs(self.entities) do
            if entity.instanceId == instanceId then
                return entity
            end
        end
        return nil
    end

    function world:getTeamEntities(team)
        local result = {}
        for _, entity in ipairs(self.entities) do
            if entity.team == team then
                table.insert(result, entity)
            end
        end
        return result
    end

    function world:getAliveEntities()
        local result = {}
        for _, entity in ipairs(self.entities) do
            if entity.isAlive then
                table.insert(result, entity)
            end
        end
        return result
    end

    function world:getAliveEnemies(team)
        local result = {}
        for _, entity in ipairs(self.entities) do
            if entity.team ~= team and entity.isAlive then
                table.insert(result, entity)
            end
        end
        return result
    end

    --- 战斗是否已结束
    ---@return boolean
    function world:isEnded()
        return self.state == WorldState.ENDING
    end

    return world
end

return BattleWorld
