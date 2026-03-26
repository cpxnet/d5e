---============================================================
--- AttackCommand - 攻击命令
--- 消耗动作 + 提交 AttackStep
---============================================================

local BattleBase = require("battle.BattleBase")
local AttackStep = require("battle.rule.steps.AttackStep")
local ResourceConsumeStep = require("battle.rule.steps.ResourceConsumeStep")

local AttackCommand = {}

---@param attacker table Entity
---@param defender table Entity
---@param weapon table|nil 武器数据
---@return table IBattleCommand
function AttackCommand.new(attacker, defender, weapon)
    local cmd = {
        _type = "AttackCommand",
        instanceId = BattleBase.nextId(),
        attacker = attacker,
        defender = defender,
        weapon = weapon,
    }

    function cmd:execute(world, logger)
        -- 消耗动作
        world.ruleEngine:enqueue(
            ResourceConsumeStep.new(self.attacker, "action", 1),
            self.instanceId
        )
        -- 提交攻击步骤
        world.ruleEngine:enqueue(
            AttackStep.new(self.attacker, self.defender, self.weapon),
            self.instanceId
        )
    end

    return cmd
end

return AttackCommand
