---============================================================
--- CounterSpellCommand - 法术反制命令
--- 消耗反应 + 法术位，然后执行反制
--- PHB5R 规则：
---   反制术环位 >= 目标法术环位 → 自动成功
---   反制术环位 <  目标法术环位 → 施法属性能力检定, DC = 10 + 目标法术环位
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

        -- 获取被反制法术的环位
        local targetCmd = self.counteredDecl.content
        local targetSpellLevel = 0
        if targetCmd and targetCmd.castLevel then
            targetSpellLevel = targetCmd.castLevel
        elseif targetCmd and targetCmd.spellData and targetCmd.spellData.level then
            targetSpellLevel = targetCmd.spellData.level
        end

        -- PHB5R: 反制术环位 >= 目标法术环位 → 自动成功
        if self.castLevel >= targetSpellLevel then
            logger:info(string.format(
                "%s 用 %d 环反制术自动反制 %d 环法术!",
                self.caster.name, self.castLevel, targetSpellLevel
            ))
            origExecute(self, world, logger)

            world.eventBus:publish({
                _type = "CounterSpellEvent",
                instanceId = BattleBase.nextId(),
                caster = self.caster,
                castLevel = self.castLevel,
                targetSpellLevel = targetSpellLevel,
                success = true,
                autoSuccess = true,
                needsPresentation = true,
            })
            return
        end

        -- PHB5R: 施法属性能力检定, DC = 10 + 目标法术环位
        local dc = 10 + targetSpellLevel
        local char = self.caster:character()
        local spellcastingAbility = char and char.spellcastingAbility or "INT"
        local abilityIdx = BattleBase.AbilityIndex[spellcastingAbility] or BattleBase.AbilityIndex.INT
        local abilityMod = char and char.attribModifiers[abilityIdx] or 0
        local roll = world.rng:roll(20)
        local total = roll + abilityMod

        if total >= dc then
            -- 检定成功 → 反制生效
            logger:info(string.format(
                "%s 用 %d 环反制术反制 %d 环法术! 能力检定 d20=%d+%d=%d vs DC%d 成功!",
                self.caster.name, self.castLevel, targetSpellLevel,
                roll, abilityMod, total, dc
            ))
            origExecute(self, world, logger)

            world.eventBus:publish({
                _type = "CounterSpellEvent",
                instanceId = BattleBase.nextId(),
                caster = self.caster,
                castLevel = self.castLevel,
                targetSpellLevel = targetSpellLevel,
                success = true,
                autoSuccess = false,
                roll = roll,
                modifier = abilityMod,
                total = total,
                dc = dc,
                needsPresentation = true,
            })
        else
            -- 检定失败 → 反制失败，法术不被阻止
            logger:info(string.format(
                "%s 用 %d 环反制术反制 %d 环法术! 能力检定 d20=%d+%d=%d vs DC%d 失败!",
                self.caster.name, self.castLevel, targetSpellLevel,
                roll, abilityMod, total, dc
            ))

            world.eventBus:publish({
                _type = "CounterSpellEvent",
                instanceId = BattleBase.nextId(),
                caster = self.caster,
                castLevel = self.castLevel,
                targetSpellLevel = targetSpellLevel,
                success = false,
                autoSuccess = false,
                roll = roll,
                modifier = abilityMod,
                total = total,
                dc = dc,
                needsPresentation = true,
            })
            -- 不调用 origExecute → 被反制的声明不会被 REJECTED
        end
    end

    return base
end

return CounterSpellCommand
