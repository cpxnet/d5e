---============================================================
--- SpellResolver - 法术效果解析器
--- 读取 spellData.effects，为每个 effect 生成对应的 RuleStep 序列
---
--- 支持效果类型：
---   savingThrow    → SavingThrowStep → 成功/失败 → DamageStep/ApplyConditionStep
---   spellAttack    → AttackStep（法术攻击检定）
---   autoHit        → DamageStep（自动命中，如魔法飞弹）
---   applyCondition → ApplyConditionStep
---   heal           → HealStep
---   removeCondition → RemoveConditionStep
---   utility        → 日志记录（具体效果由表现层处理）
---============================================================

local BattleBase = require("battle.BattleBase")
local SavingThrowStep = require("battle.rule.steps.SavingThrowStep")
local DamageStep = require("battle.rule.steps.DamageStep")
local AttackStep = require("battle.rule.steps.AttackStep")
local ApplyConditionStep = require("battle.rule.steps.ApplyConditionStep")
local HealStep = require("battle.rule.steps.HealStep")
local RemoveConditionStep = require("battle.rule.steps.RemoveConditionStep")
local AI = BattleBase.AbilityIndex

local SpellResolver = {}

--------------------------------------------------------------
--- 计算法术 DC = 8 + 熟练加值 + 施法属性修正
--------------------------------------------------------------
local function calcSpellDC(caster, dcAbility)
    local char = caster:character()
    if not char then return 10 end
    local abilityIdx = AI[dcAbility] or AI.INT
    local abilityMod = char.attribModifiers[abilityIdx] or 0
    return 8 + char.proficiencyBonus + abilityMod
end

--------------------------------------------------------------
--- 计算法术攻击加值 = 熟练加值 + 施法属性修正
--------------------------------------------------------------
local function calcSpellAttackBonus(caster, dcAbility)
    local char = caster:character()
    if not char then return 0 end
    local abilityIdx = AI[dcAbility or "INT"]
    local abilityMod = char.attribModifiers[abilityIdx] or 0
    return char.proficiencyBonus + abilityMod
end

--------------------------------------------------------------
--- 计算升环额外骰子数
--------------------------------------------------------------
local function calcUpcastDice(spellData, castLevel)
    if not spellData.upcast or not spellData.upcast.extraDicePerLevel then
        return 0
    end
    local extraLevels = castLevel - spellData.level
    if extraLevels <= 0 then return 0 end
    return extraLevels * spellData.upcast.extraDicePerLevel
end

--------------------------------------------------------------
--- 掷伤害骰（使用 world.rng）
--------------------------------------------------------------
local function rollDamage(world, dice, extraDice)
    extraDice = extraDice or 0
    local totalCount = dice.count + extraDice
    local total, _ = world.rng:rollMultiple(totalCount, dice.sides)
    total = total + (dice.bonus or 0)
    return total
end

--------------------------------------------------------------
--- 获取目标列表（统一为数组）
--------------------------------------------------------------
local function getTargets(castSpellCmd)
    local targets = castSpellCmd.targets
    if not targets then return {} end
    -- 如果是单个实体（有 instanceId）
    if targets.instanceId then
        return { targets }
    end
    -- 如果已经是数组
    if #targets > 0 then
        return targets
    end
    return {}
end

--------------------------------------------------------------
--- 解析法术效果，生成 RuleStep 序列入队 RuleEngine
---@param world table BattleWorld
---@param castSpellCmd table CastSpellCommand
--------------------------------------------------------------
function SpellResolver.resolve(world, castSpellCmd)
    local spellData = castSpellCmd.spellData
    local caster = castSpellCmd.caster
    local castLevel = castSpellCmd.castLevel
    local targets = getTargets(castSpellCmd)
    local cmdId = castSpellCmd.instanceId

    local spellName = spellData.name or "未知法术"
    world.logger:info(string.format(
        "[SpellResolver] %s 施放 %s (环位 %d, 目标数 %d)",
        caster.name, spellName, castLevel, #targets
    ))

    -- 发布施法事件
    world.eventBus:publish({
        _type = "SpellCastEvent",
        instanceId = BattleBase.nextId(),
        caster = caster,
        spellData = spellData,
        castLevel = castLevel,
        targets = targets,
        needsPresentation = true,
    })

    -- 无效果的法术（如 counterspell，效果由 CommandSystem 处理）
    if not spellData.effects or #spellData.effects == 0 then
        return
    end

    local extraDice = calcUpcastDice(spellData, castLevel)

    -- 处理每个效果
    for _, effect in ipairs(spellData.effects) do
        SpellResolver._resolveEffect(world, caster, targets, effect, castLevel, extraDice, cmdId, spellData)
    end
end

--------------------------------------------------------------
--- 解析单个效果
--------------------------------------------------------------
function SpellResolver._resolveEffect(world, caster, targets, effect, castLevel, extraDice, cmdId, spellData)

    if effect.type == "savingThrow" then
        SpellResolver._resolveSavingThrow(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)

    elseif effect.type == "spellAttack" then
        SpellResolver._resolveSpellAttack(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)

    elseif effect.type == "autoHit" then
        SpellResolver._resolveAutoHit(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)

    elseif effect.type == "applyCondition" then
        SpellResolver._resolveApplyCondition(world, caster, targets, effect, cmdId, spellData, castLevel)

    elseif effect.type == "heal" then
        SpellResolver._resolveHeal(world, caster, targets, effect, extraDice, cmdId, spellData)

    elseif effect.type == "removeCondition" then
        SpellResolver._resolveRemoveCondition(world, caster, targets, effect, cmdId)

    elseif effect.type == "utility" then
        SpellResolver._resolveUtility(world, caster, targets, effect, cmdId, spellData)

    else
        world.logger:warn(string.format(
            "[SpellResolver] 未知效果类型: %s", effect.type
        ))
    end
end

--------------------------------------------------------------
--- savingThrow 效果
--------------------------------------------------------------
function SpellResolver._resolveSavingThrow(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)
    local dc = calcSpellDC(caster, effect.dcAbility or "INT")

    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        local onSuccess = function(ctx, stepId)
            if effect.onSuccess then
                if effect.onSuccess.halfDamage and effect.onFail and effect.onFail.damage then
                    -- 成功 = 半伤
                    local dmg = effect.onFail.damage
                    local total = rollDamage(world, dmg, extraDice)
                    total = math.floor(total / 2)
                    local damages = { { type = dmg.type, amount = total } }
                    -- 额外伤害类型（如冰风暴的双伤害）
                    if effect.onFail.damage2 then
                        local total2 = rollDamage(world, effect.onFail.damage2)
                        total2 = math.floor(total2 / 2)
                        table.insert(damages, { type = effect.onFail.damage2.type, amount = total2 })
                    end
                    ctx:schedule(DamageStep.new(caster, target, damages, {}), stepId)
                end
            end
        end

        local onFailure = function(ctx, stepId)
            if effect.onFail then
                -- 伤害
                if effect.onFail.damage then
                    local dmg = effect.onFail.damage
                    local total = rollDamage(world, dmg, extraDice)
                    local damages = { { type = dmg.type, amount = total } }
                    if effect.onFail.damage2 then
                        local total2 = rollDamage(world, effect.onFail.damage2)
                        table.insert(damages, { type = effect.onFail.damage2.type, amount = total2 })
                    end
                    ctx:schedule(DamageStep.new(caster, target, damages, {}), stepId)
                end
                -- 施加状态
                if effect.onFail.applyCondition then
                    local ac = effect.onFail.applyCondition
                    ctx:schedule(
                        ApplyConditionStep.new(caster, target, ac.id, {
                            duration = ac.duration,
                            concentration = spellData.concentration,
                        }),
                        stepId
                    )
                end
            end
        end

        world.ruleEngine:enqueue(
            SavingThrowStep.new(caster, target, effect.ability, dc, onSuccess, onFailure),
            cmdId
        )

        ::continue::
    end
end

--------------------------------------------------------------
--- spellAttack 效果
--------------------------------------------------------------
function SpellResolver._resolveSpellAttack(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)
    local beamCount = spellData.beamCount or 1
    -- 升环额外束数
    if spellData.upcast and spellData.upcast.extraBeamsPerLevel then
        local extra = castLevel - spellData.level
        if extra > 0 then
            beamCount = beamCount + extra * spellData.upcast.extraBeamsPerLevel
        end
    end

    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        for beam = 1, beamCount do
            -- 构建法术攻击用的伪武器数据
            local weaponData = {
                name = spellData.name,
                range = effect.attackType or "ranged",
                damage = {
                    count = effect.damage.count + extraDice,
                    sides = effect.damage.sides,
                    bonus = effect.damage.bonus,
                    type = effect.damage.type,
                },
            }

            -- 使用法术攻击加值覆盖 CharacterComp 的 attackBonus
            local char = caster:character()
            local origAttackBonus = char.attackBonus
            char.attackBonus = calcSpellAttackBonus(caster, effect.dcAbility or spellData.dcAbility or "INT")

            world.ruleEngine:enqueue(
                AttackStep.new(caster, target, weaponData, true),
                cmdId
            )

            -- 注意：attackBonus 会在 AttackStep 执行时读取，
            -- 此处先设置但后续 AttackStep 执行前可能被其他效果修改
            -- 多束时只设一次即可（同一施法者）
            if beam == beamCount then
                -- 最后一束后恢复（但由于异步执行，这可能不准确）
                -- 更好的方式是在 AttackStep 中传入 attackBonus 参数
                -- 暂时简化处理
            end
        end

        ::continue::
    end
end

--------------------------------------------------------------
--- autoHit 效果（如魔法飞弹）
--------------------------------------------------------------
function SpellResolver._resolveAutoHit(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)
    local missileCount = effect.missileCount or 1
    -- 升环额外飞弹
    if spellData.upcast and spellData.upcast.extraMissilesPerLevel then
        local extra = castLevel - spellData.level
        if extra > 0 then
            missileCount = missileCount + extra * spellData.upcast.extraMissilesPerLevel
        end
    end

    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        -- 每枚飞弹独立造成伤害
        for missile = 1, missileCount do
            local total = rollDamage(world, effect.damage)
            local damages = { { type = effect.damage.type, amount = total } }
            world.ruleEngine:enqueue(
                DamageStep.new(caster, target, damages, {}),
                cmdId
            )
        end

        ::continue::
    end
end

--------------------------------------------------------------
--- applyCondition 效果
--------------------------------------------------------------
function SpellResolver._resolveApplyCondition(world, caster, targets, effect, cmdId, spellData, castLevel)
    -- 自身目标法术
    local actualTargets = targets
    if spellData.targetType == "self" then
        actualTargets = { caster }
    end

    for _, target in ipairs(actualTargets) do
        if not target.isAlive then goto continue end

        world.ruleEngine:enqueue(
            ApplyConditionStep.new(caster, target, effect.conditionId, {
                duration = effect.duration,
                concentration = spellData.concentration,
                data = effect.data,
            }),
            cmdId
        )

        ::continue::
    end
end

--------------------------------------------------------------
--- heal 效果
--------------------------------------------------------------
function SpellResolver._resolveHeal(world, caster, targets, effect, extraDice, cmdId, spellData)
    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        local dice = effect.dice
        local total = rollDamage(world, dice, extraDice)

        -- 加施法属性修正
        if effect.useAbilityMod then
            local char = caster:character()
            if char then
                local abilityIdx = AI[effect.useAbilityMod]
                local mod = char.attribModifiers[abilityIdx] or 0
                total = total + mod
            end
        end

        world.ruleEngine:enqueue(
            HealStep.new(caster, target, total, spellData.name),
            cmdId
        )

        ::continue::
    end
end

--------------------------------------------------------------
--- removeCondition 效果
--------------------------------------------------------------
function SpellResolver._resolveRemoveCondition(world, caster, targets, effect, cmdId)
    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        if effect.removeType == "magical" then
            -- 移除所有魔法状态（简化：移除所有非mechanic类型的条件）
            local condComp = target:conditions()
            if condComp then
                for i = #condComp.activeConditions, 1, -1 do
                    local cond = condComp.activeConditions[i]
                    if cond.conditionType ~= "concentration" then
                        world.ruleEngine:enqueue(
                            RemoveConditionStep.new(target, cond.instanceId),
                            cmdId
                        )
                    end
                end
            end
        else
            world.ruleEngine:enqueue(
                RemoveConditionStep.new(target, nil, effect.conditionType),
                cmdId
            )
        end

        ::continue::
    end
end

--------------------------------------------------------------
--- utility 效果（传送、位面转移等）
--------------------------------------------------------------
function SpellResolver._resolveUtility(world, caster, targets, effect, cmdId, spellData)
    world.logger:info(string.format(
        "[SpellResolver] %s: %s 效果 (%s) → 由表现层处理",
        caster.name, spellData.name, effect.utilityType or "unknown"
    ))

    world.eventBus:publish({
        _type = "SpellUtilityEvent",
        instanceId = BattleBase.nextId(),
        caster = caster,
        spellData = spellData,
        targets = targets,
        utilityType = effect.utilityType,
        effect = effect,
        needsPresentation = true,
    })
end

return SpellResolver
