---============================================================
--- ResourceConsumeStep - 资源消耗规则步骤
--- 扣减动作/附赠动作/反应/移动/法术位
---============================================================

local BattleBase = require("battle.BattleBase")

local ResourceConsumeStep = {}

---@param entity table Entity
---@param resourceType string "action"|"bonusAction"|"reaction"|"movement"|"spellSlot"
---@param amount number 消耗量（spellSlot 时为环位数）
---@return table
function ResourceConsumeStep.new(entity, resourceType, amount)
    local step = {
        _type = "ResourceConsumeStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        local res = entity:battleRes()
        if not res then
            logger:warn(entity.name .. " 没有 BattleResComp")
            return
        end

        if resourceType == "action" then
            res.actionLeft = res.actionLeft - amount
            logger:debug(string.format("%s 消耗动作 (%d剩余)", entity.name, res.actionLeft))
        elseif resourceType == "bonusAction" then
            res.bonusActionLeft = res.bonusActionLeft - amount
            logger:debug(string.format("%s 消耗附赠动作 (%d剩余)", entity.name, res.bonusActionLeft))
        elseif resourceType == "reaction" then
            res.reactionLeft = res.reactionLeft - amount
            logger:debug(string.format("%s 消耗反应 (%d剩余)", entity.name, res.reactionLeft))
        elseif resourceType == "movement" then
            res.moveDistanceLeft = res.moveDistanceLeft - amount
            logger:debug(string.format("%s 消耗移动 %d格 (%d剩余)", entity.name, amount, res.moveDistanceLeft))
        elseif resourceType == "spellSlot" then
            -- PHB5R: 每回合仅能消耗一个法术位
            if res.usedSpellSlotThisTurn then
                logger:warn(string.format("%s 本回合已使用过法术位!", entity.name))
                return
            end
            local caster = entity:casterRes()
            if caster and amount >= 1 and amount <= 9 then
                if caster.slotLeft[amount] > 0 then
                    caster.slotLeft[amount] = caster.slotLeft[amount] - 1
                    res.usedSpellSlotThisTurn = true
                    logger:debug(string.format("%s 消耗 %d 环法术位 (%d剩余)",
                        entity.name, amount, caster.slotLeft[amount]))
                    world:log(string.format("%s 消耗 %d 环法术位 (剩余%d)",
                        entity.name, amount, caster.slotLeft[amount]))
                else
                    logger:warn(string.format("%s 没有 %d 环法术位!", entity.name, amount))
                end
            end
        end
    end

    return step
end

return ResourceConsumeStep
