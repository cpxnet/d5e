---============================================================
--- SavingThrowStep - 豁免检定规则步骤
---============================================================

local BattleBase = require("battle.BattleBase")
local SavingThrowContext = require("battle.rule.contexts.SavingThrowContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local CI = BattleBase.ConditionInterest
local AI = BattleBase.AbilityIndex

local SavingThrowStep = {}

---@param source table Entity 施法者
---@param target table Entity 豁免者
---@param ability string "STR"|"DEX"|"CON"|"INT"|"WIS"|"CHA"
---@param dc number 豁免 DC
---@param onSuccess function|nil (ctx, stepInstanceId) → void
---@param onFailure function|nil (ctx, stepInstanceId) → void
---@return table
function SavingThrowStep.new(source, target, ability, dc, onSuccess, onFailure)
    local step = {
        _type = "SavingThrowStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        local ctx = SavingThrowContext.new(source, target, ability, dc)
        ctx.rng = world.rng

        -- Condition 修饰
        ConditionUtils.applyConditionModifiers(target, CI.SAVE, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 检定骰
        local roll1 = world.rng:roll(20)
        local roll2 = world.rng:roll(20)
        if ctx.hasAdvantage and not ctx.hasDisadvantage then
            ctx.saveRoll = math.max(roll1, roll2)
        elseif ctx.hasDisadvantage and not ctx.hasAdvantage then
            ctx.saveRoll = math.min(roll1, roll2)
        else
            ctx.saveRoll = roll1
        end

        -- 计算豁免加值
        local charComp = target:character()
        local abilityIdx = AI[ability]
        ctx.saveBonus = (charComp and charComp.saveModifiers[abilityIdx] or 0) + ctx.bonusModifier

        -- 判定
        local total = ctx.saveRoll + ctx.saveBonus
        ctx.isSuccess = (total >= dc)

        -- 日志
        local resultStr = ctx.isSuccess and "成功" or "失败"
        logger:info(string.format(
            "%s %s 豁免: d20=%d+%d=%d vs DC %d → %s",
            target.name, ability,
            ctx.saveRoll, ctx.saveBonus, total,
            dc, resultStr
        ))
        -- UI 日志
        local advStr = ""
        if ctx.hasAdvantage and not ctx.hasDisadvantage then
            advStr = string.format(" [优势] 掷骰:%d,%d 取%d", roll1, roll2, ctx.saveRoll)
        elseif ctx.hasDisadvantage and not ctx.hasAdvantage then
            advStr = string.format(" [劣势] 掷骰:%d,%d 取%d", roll1, roll2, ctx.saveRoll)
        end
        world:log(string.format("%s %s豁免: d20=%d%+d=%d vs DC%d → %s",
            target.name, ability, ctx.saveRoll, ctx.saveBonus, total, dc, resultStr))
        if advStr ~= "" then
            world:log("  " .. advStr)
        end

        -- 发布事件
        world.eventBus:publish({
            _type = "SavingThrowEvent",
            instanceId = BattleBase.nextId(),
            source = source,
            target = target,
            ability = ability,
            dc = dc,
            saveRoll = ctx.saveRoll,
            total = total,
            isSuccess = ctx.isSuccess,
            needsPresentation = true,
        })

        -- 根据结果回调
        if ctx.isSuccess and onSuccess then
            onSuccess(ctx, self.instanceId)
        elseif not ctx.isSuccess and onFailure then
            onFailure(ctx, self.instanceId)
        end

        engine:flushScheduled(ctx)
    end

    return step
end

return SavingThrowStep
