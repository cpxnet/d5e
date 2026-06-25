---============================================================
--- AIControllerComp - AI 控制器组件
--- 实现 ICommandSource 接口，作为 AI 实体的命令源
--- 主动回合：通过 AIEvaluator 评估策略生成命令
--- 反应：订阅 DeclareEvent 评估反应策略（反制等）
---============================================================

local BattleBase = require("battle.BattleBase")
local AIEvaluator = require("battle.ai.AIEvaluator")

local AIControllerComp = {}

---@param strategyId string 策略 ID，引用 data/ai_strategies.lua
---@return table AIControllerComp
function AIControllerComp.new(strategyId)
    local comp = {
        _type = "AIControllerComp",
        instanceId = BattleBase.nextId(),
        strategyId = strategyId or "default",
        state = {},           -- AI 内部状态（预留扩展）
        _planned = false,     -- 本回合是否已规划
        _plannedRound = nil,  -- 上次规划时的轮次编号（用于跨轮次重置 _planned）
        _reactionInit = false, -- 反应订阅是否已初始化
        owner = nil,          -- Entity 引用（addComponent 时设置）
    }

    --- ICommandSource 接口实现
    --- 每帧由 CommandInputSystem 调用
    ---@param world table BattleWorld
    ---@param activeEntity table Entity 当前行动的实体
    ---@param frameId number 当前帧号
    ---@return table[] Command 数组
    function comp:collectCommands(world, activeEntity, frameId)
        -- 延迟初始化反应订阅（需要 world 引用）
        if not self._reactionInit then
            self:_initReactions(world)
            self._reactionInit = true
        end

        -- 只在自己的回合行动
        -- 注意：AICommandSource 只在 activeEntity 就是该实体时调用其 collectCommands，
        -- 所以此分支永远不会触发，_planned 不能依赖这里重置。
        if activeEntity.instanceId ~= self.owner.instanceId then
            return {}
        end

        -- 每轮次只规划一次：轮次变化时重置规划标志
        -- （原来依赖"不同实体调用"来重置，但 AICommandSource 架构下永远不会触发）
        local currentRound = world.turnManager:getRoundNumber()
        if self._plannedRound ~= currentRound then
            self._planned = false
            self._plannedRound = currentRound
            print(string.format("[AICtrl] %s 新轮次(round=%d)，重置规划标志",
                self.owner.name or "?", currentRound))
        end

        -- 每回合只规划一次
        if self._planned then
            return {}
        end
        self._planned = true

        -- 获取策略配置
        local strategies = require("battle.data.ai_strategies")
        local strategy = strategies[self.strategyId]
        if not strategy then
            world.logger:warn(string.format(
                "AI [%s] 未找到策略: %s，使用默认行为",
                self.owner.name, self.strategyId
            ))
            local EndTurnCommand = require("battle.command.EndTurnCommand")
            return { EndTurnCommand.new(activeEntity) }
        end

        -- 评估策略生成行动计划
        local plan = AIEvaluator.evaluate(world, activeEntity, strategy)

        world.logger:info(string.format(
            "AI [%s] 策略=%s, 生成 %d 个命令",
            self.owner.name, self.strategyId, #plan.commands
        ))

        return plan.commands
    end

    --- 初始化反应订阅（订阅 DeclareEvent 用于反制等）
    ---@param world table BattleWorld
    function comp:_initReactions(world)
        local self_ref = self  -- 闭包引用

        world.eventBus:subscribe("DeclareEvent", function(event)
            -- 只在存活时反应
            if not self_ref.owner.isAlive then return end

            -- 不反制自己队伍的声明
            if event.sourceEntity.team == self_ref.owner.team then return end

            -- 获取策略
            local strategies = require("battle.data.ai_strategies")
            local strategy = strategies[self_ref.strategyId]
            if not strategy then return end

            -- 评估反应
            local reactionCmd = AIEvaluator.evaluateReaction(
                world, self_ref.owner, strategy, event
            )

            if reactionCmd then
                -- 直接注入命令系统（反应不经过 CommandInput）
                world.commandSystem:enqueue(reactionCmd)
                world.logger:info(string.format(
                    "AI [%s] 反应: 对 %s 的 %s 发起反制",
                    self_ref.owner.name,
                    event.sourceEntity.name,
                    event.contentType
                ))
            end
        end)
    end

    return comp
end

return AIControllerComp
