---============================================================
--- OpportunityAttackCommand - 借机攻击命令
--- 消耗反应 + 提交 AttackStep（不消耗动作）
--- 发布 OpportunityAttackEvent 供表现层使用
---============================================================

local BattleBase = require("battle.BattleBase")
local AttackStep = require("battle.rule.steps.AttackStep")
local ResourceConsumeStep = require("battle.rule.steps.ResourceConsumeStep")

local OpportunityAttackCommand = {}

---@param attacker table Entity 发起借机攻击的实体
---@param target table Entity 触发借机攻击的移动者
---@param weapon table 近战武器数据
---@return table IBattleCommand
function OpportunityAttackCommand.new(attacker, target, weapon)
    local cmd = {
        _type = "OpportunityAttackCommand",
        instanceId = BattleBase.nextId(),
        attacker = attacker,
        target = target,
        weapon = weapon,
    }

    function cmd:execute(world, logger)
        -- 双重检查：执行时反应仍然可用（可能被其他 AoO 消耗）
        local res = self.attacker:battleRes()
        if not res or res.reactionLeft <= 0 then
            logger:info(string.format(
                "%s 借机攻击取消：反应已消耗",
                self.attacker.name
            ))
            return
        end

        -- 双重检查：目标仍然存活
        if not self.target.isAlive then
            logger:info(string.format(
                "%s 借机攻击取消：目标 %s 已倒下",
                self.attacker.name, self.target.name
            ))
            return
        end

        -- 发布表现层事件
        world.eventBus:publish({
            _type = "OpportunityAttackEvent",
            instanceId = BattleBase.nextId(),
            attacker = self.attacker,
            target = self.target,
            needsPresentation = true,
        })

        -- 消耗反应（不消耗动作）
        world.ruleEngine:enqueue(
            ResourceConsumeStep.new(self.attacker, "reaction", 1),
            self.instanceId
        )

        -- 提交攻击步骤
        world.ruleEngine:enqueue(
            AttackStep.new(self.attacker, self.target, self.weapon),
            self.instanceId
        )
    end

    return cmd
end

return OpportunityAttackCommand
