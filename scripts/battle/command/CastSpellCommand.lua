---============================================================
--- CastSpellCommand - 施法命令
--- 消耗法术位 + 消耗动作类型 + 通过 SpellResolver 解析效果
---============================================================

local BattleBase = require("battle.BattleBase")
local ResourceConsumeStep = require("battle.rule.steps.ResourceConsumeStep")

local CastSpellCommand = {}

---@param caster table Entity
---@param spellData table 法术数据定义
---@param targets table Entity|Entity[]|{gridX,gridY}
---@param castLevel number 实际施法环位
---@return table IBattleCommand
function CastSpellCommand.new(caster, spellData, targets, castLevel)
    local cmd = {
        _type = "CastSpellCommand",
        instanceId = BattleBase.nextId(),
        caster = caster,
        spellData = spellData,
        targets = targets,
        castLevel = castLevel or spellData.level or 0,
    }

    function cmd:execute(world, logger)
        -- 消耗法术位（戏法不消耗）
        if self.castLevel > 0 then
            world.ruleEngine:enqueue(
                ResourceConsumeStep.new(self.caster, "spellSlot", self.castLevel),
                self.instanceId
            )
        end
        -- 消耗动作类型
        local actionType = self.spellData.castTime or "action"
        world.ruleEngine:enqueue(
            ResourceConsumeStep.new(self.caster, actionType, 1),
            self.instanceId
        )
        -- 通过 SpellResolver 解析效果序列（阶段三实现）
        -- 目前简化：由外部自行提交 RuleStep
        local SpellResolver = require("battle.resolvers.SpellResolver")
        SpellResolver.resolve(world, self)
    end

    return cmd
end

return CastSpellCommand
