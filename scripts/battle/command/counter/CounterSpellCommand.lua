---============================================================
--- CounterSpellCommand - 法术反制命令
--- 消耗反应 + 法术位，然后执行反制
--- 高环自动成功，低环需要检定（阶段二简化为自动成功）
---============================================================

local BattleBase = require("battle.BattleBase")
local CounterCommand = require("battle.command.counter.CounterCommand")
local ResourceConsumeStep = require("battle.rule.steps.ResourceConsumeStep")

local CounterSpellCommand = {}

---@param caster table Entity 反制者
---@param counteredDecl table DeclareCommand 被反制的声明
---@param castLevel number 施法环位（反制术至少 3 环）
---@return table IBattleCommand
function CounterSpellCommand.new(caster, counteredDecl, castLevel)
    local base = CounterCommand.new(counteredDecl)
    base._type = "CounterSpellCommand"
    base.caster = caster
    base.castLevel = castLevel or 3

    local origExecute = base.execute

    function base:execute(world, logger)
        -- 消耗反应
        world.ruleEngine:enqueue(
            ResourceConsumeStep.new(self.caster, "reaction", 1),
            self.instanceId
        )
        -- 消耗法术位
        if self.castLevel > 0 then
            world.ruleEngine:enqueue(
                ResourceConsumeStep.new(self.caster, "spellSlot", self.castLevel),
                self.instanceId
            )
        end
        -- 执行反制（阶段二简化：自动成功，不做能力检定）
        origExecute(self, world, logger)
    end

    return base
end

return CounterSpellCommand
