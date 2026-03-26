---============================================================
--- TestAutoSource - 阶段一测试用自动命令源
--- 当前行动者自动攻击第一个存活敌人，然后结束回合
---============================================================

local BattleBase = require("battle.BattleBase")
local AttackStep = require("battle.rule.steps.AttackStep")
local ResourceConsumeStep = require("battle.rule.steps.ResourceConsumeStep")

local TestAutoSource = {}

---@return table ICommandSource
function TestAutoSource.new()
    local source = {
        _type = "TestAutoSource",
    }

    --- ICommandSource 接口实现
    ---@param world table BattleWorld
    ---@param activeEntity table Entity
    ---@param frameId number
    ---@return table[] IBattleCommand[]
    function source:collectCommands(world, activeEntity, frameId)
        local res = activeEntity:battleRes()
        if not res then return {} end

        -- 如果还有动作，进行攻击
        if res.actionLeft > 0 then
            -- 找第一个存活的敌人
            local enemies = world:getAliveEnemies(activeEntity.team)
            if #enemies > 0 then
                local target = enemies[1]
                -- 返回一个 AttackCommand（阶段一简化：直接用内联 Command）
                return {
                    {
                        _type = "SimpleAttackCommand",
                        instanceId = BattleBase.nextId(),
                        execute = function(cmd, w, logger)
                            -- 消耗动作
                            w.ruleEngine:enqueue(
                                ResourceConsumeStep.new(activeEntity, "action", 1),
                                cmd.instanceId
                            )
                            -- 提交攻击步骤
                            w.ruleEngine:enqueue(
                                AttackStep.new(activeEntity, target),
                                cmd.instanceId
                            )
                        end,
                    }
                }
            end
        end

        -- 无动作可用，结束回合
        if res.actionLeft <= 0 then
            return {
                {
                    _type = "SimpleEndTurnCommand",
                    instanceId = BattleBase.nextId(),
                    execute = function(cmd, w, logger)
                        w.turnManager:requestTurnEnd(activeEntity)
                    end,
                }
            }
        end

        return {}
    end

    return source
end

return TestAutoSource
