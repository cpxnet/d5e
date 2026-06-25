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
local AoEShapes = require("battle.AoEShapes")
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
--- 戏法骰子倍率：按施法者角色等级确定（PHB5R 标准规则）
---   1- 4级 → ×1   5-10级 → ×2
---  11-16级 → ×3  17-20级 → ×4
--------------------------------------------------------------
local function cantripDiceTier(casterLevel)
    if casterLevel >= 17 then return 4
    elseif casterLevel >= 11 then return 3
    elseif casterLevel >= 5  then return 2
    else return 1 end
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
--- 支持三种输入:
---   1. 单个实体 { instanceId = ... }
---   2. 实体数组 { entity1, entity2, ... }
---   3. AoE 坐标 { gridX = N, gridY = N } — 需配合 spellData.aoeShape
--------------------------------------------------------------
local function getTargets(castSpellCmd, world)
    local targets = castSpellCmd.targets
    if not targets then return {} end
    -- 如果是单个实体（有 instanceId）
    if targets.instanceId then
        return { targets }
    end
    -- 如果是 AoE 坐标（有 gridX/gridY，无 instanceId）
    if targets.gridX and targets.gridY then
        return SpellResolver._resolveAoETargets(world, castSpellCmd, targets.gridX, targets.gridY)
    end
    -- 如果已经是数组
    if #targets > 0 then
        return targets
    end
    return {}
end

--------------------------------------------------------------
--- AoE 坐标 → 实体列表
--- 根据 spellData 中的 aoeShape/aoeRadius/coneLength 等参数，
--- 调用 AoEShapes 计算受影响格子，然后查询格子上的实体
--------------------------------------------------------------
function SpellResolver._resolveAoETargets(world, castSpellCmd, gridX, gridY)
    local spellData = castSpellCmd.spellData
    local caster = castSpellCmd.caster
    local shape = spellData.aoeShape

    if not shape then
        world.logger:warn("[SpellResolver] AoE 坐标目标但无 aoeShape，回退空列表")
        return {}
    end

    -- 施法者位置
    local casterPos = caster:position()
    local cx = casterPos and casterPos.gridX or 0
    local cy = casterPos and casterPos.gridY or 0

    -- 构建 AoEShapes 参数
    local params = { shape = shape }

    if shape == "sphere" or shape == "cylinder" then
        params.cx = gridX
        params.cz = gridY
        params.radius = AoEShapes.FeetToGrids(spellData.aoeRadius or 5)
    elseif shape == "cone" then
        params.cx = cx
        params.cz = cy
        params.tx = gridX
        params.tz = gridY
        params.length = AoEShapes.FeetToGrids(spellData.coneLength or 15)
    elseif shape == "line" then
        params.cx = cx
        params.cz = cy
        params.tx = gridX
        params.tz = gridY
        params.length = AoEShapes.FeetToGrids(spellData.lineLength or 30)
        params.width = AoEShapes.FeetToGrids(spellData.lineWidth or 5)
    elseif shape == "cube" then
        params.cx = gridX
        params.cz = gridY
        params.sideLength = AoEShapes.FeetToGrids(spellData.aoeSideLength or 15)
    elseif shape == "emanation" then
        -- 发散以施法者为中心
        params.cx = cx
        params.cz = cy
        params.radius = AoEShapes.FeetToGrids(spellData.aoeRadius or 10)
    end

    local tiles = AoEShapes.GetAffectedTiles(params)
    local entities = world:getEntitiesOnTiles(tiles, caster)

    world.logger:info(string.format(
        "[SpellResolver] AoE %s: %d 格受影响, %d 个目标",
        shape, #tiles, #entities
    ))

    -- 发布 AoE 事件供表现层使用（高亮受影响格子）
    world.eventBus:publish({
        _type = "AoETargetEvent",
        instanceId = BattleBase.nextId(),
        caster = caster,
        spellData = spellData,
        tiles = tiles,
        targets = entities,
        centerX = gridX,
        centerY = gridY,
        needsPresentation = true,
    })

    return entities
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
    local targets = getTargets(castSpellCmd, world)
    local cmdId = castSpellCmd.instanceId

    local spellName = spellData.name or "未知法术"
    world.logger:info(string.format(
        "[SpellResolver] %s 施放 %s (环位 %d, 目标数 %d)",
        caster.name, spellName, castLevel, #targets
    ))
    -- UI 日志
    local levelStr = castLevel > 0 and string.format(" (%d环)", castLevel) or " (戏法)"
    if #targets == 1 then
        world:log(string.format("%s 施放 %s%s → %s",
            caster.name, spellName, levelStr, targets[1].name))
    elseif #targets > 1 then
        local names = {}
        for i, t in ipairs(targets) do names[i] = t.name end
        world:log(string.format("%s 施放 %s%s → %s",
            caster.name, spellName, levelStr, table.concat(names, ", ")))
    else
        world:log(string.format("%s 施放 %s%s", caster.name, spellName, levelStr))
    end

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

    -- 分离 requiresHit 效果（需命中前序法术攻击才触发，如冰霜射线减速）
    local hitEffects = {}
    for _, effect in ipairs(spellData.effects) do
        if effect.requiresHit then
            table.insert(hitEffects, effect)
        end
    end

    -- 处理每个效果
    for _, effect in ipairs(spellData.effects) do
        if not effect.requiresHit then
            SpellResolver._resolveEffect(world, caster, targets, effect, castLevel, extraDice, cmdId, spellData, hitEffects)
        end
    end
end

--------------------------------------------------------------
--- 解析单个效果
--------------------------------------------------------------
function SpellResolver._resolveEffect(world, caster, targets, effect, castLevel, extraDice, cmdId, spellData, hitEffects)

    if effect.type == "savingThrow" then
        SpellResolver._resolveSavingThrow(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)

    elseif effect.type == "spellAttack" then
        SpellResolver._resolveSpellAttack(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel, hitEffects)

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

    -- 戏法骰子缩放：提前计算倍率，供下方闭包捕获
    local cantripTier = 1
    if spellData.cantripScaling then
        local char = caster:character()
        cantripTier = char and cantripDiceTier(char.level) or 1
    end

    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        local onSuccess = function(ctx, stepId)
            if effect.onSuccess then
                if effect.onSuccess.halfDamage and effect.onFail and effect.onFail.damage then
                    -- 成功 = 半伤
                    local dmg = effect.onFail.damage
                    local scaledDmg = { count = dmg.count * cantripTier, sides = dmg.sides, bonus = dmg.bonus, type = dmg.type }
                    local total = rollDamage(world, scaledDmg, extraDice)
                    total = math.floor(total / 2)
                    local damages = { { type = dmg.type, amount = total } }
                    -- 额外伤害类型（如冰风暴的双伤害，非戏法不受 cantripTier 影响）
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
                    local scaledDmg = { count = dmg.count * cantripTier, sides = dmg.sides, bonus = dmg.bonus, type = dmg.type }
                    local total = rollDamage(world, scaledDmg, extraDice)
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
                            repeatSave = effect.repeatSave and {
                                ability = effect.ability,
                                dcAbility = effect.dcAbility or "INT",
                            } or nil,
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
function SpellResolver._resolveSpellAttack(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel, hitEffects)
    -- targets 数组长度 = 射线数量（用户已逐个分配目标）
    -- 每个 target 对应 1 道射线，独立攻击检定
    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        -- 戏法骰子缩放：按施法者角色等级决定骰数倍率
        local tier = 1
        if spellData.cantripScaling then
            local char = caster:character()
            tier = char and cantripDiceTier(char.level) or 1
        end

        -- 构建法术攻击用的伪武器数据
        local weaponData = {
            name = spellData.name,
            range = effect.attackType or "ranged",
            damage = {
                count = effect.damage.count * tier + extraDice,
                sides = effect.damage.sides,
                bonus = effect.damage.bonus,
                type = effect.damage.type,
            },
        }

        -- 计算法术攻击加值，通过参数传入 AttackStep（避免临时修改 CharacterComp）
        local spellAtkBonus = calcSpellAttackBonus(caster, effect.dcAbility or spellData.dcAbility or "INT")

        -- 构建命中后回调（处理 requiresHit 效果，如冰霜射线减速）
        local onHitCallback = nil
        if hitEffects and #hitEffects > 0 then
            local hitTarget = target
            onHitCallback = function(ctx, stepId)
                for _, he in ipairs(hitEffects) do
                    if he.type == "applyCondition" then
                        ctx:schedule(
                            ApplyConditionStep.new(caster, hitTarget, he.conditionId, {
                                duration = he.duration,
                                concentration = spellData.concentration,
                                data = he.data,
                            }),
                            stepId
                        )
                    end
                end
            end
        end

        world.ruleEngine:enqueue(
            AttackStep.new(caster, target, weaponData, true, spellAtkBonus, onHitCallback),
            cmdId
        )

        ::continue::
    end
end

--------------------------------------------------------------
--- autoHit 效果（如魔法飞弹）
--------------------------------------------------------------
function SpellResolver._resolveAutoHit(world, caster, targets, effect, extraDice, cmdId, spellData, castLevel)
    -- targets 数组长度 = 飞弹数量（用户已逐个分配目标）
    -- 每个 target 对应 1 枚飞弹，独立掷伤害
    for _, target in ipairs(targets) do
        if not target.isAlive then goto continue end

        local total = rollDamage(world, effect.damage)
        local damages = { { type = effect.damage.type, amount = total } }
        world.ruleEngine:enqueue(
            DamageStep.new(caster, target, damages, {}),
            cmdId
        )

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
        -- 濒死角色（玩家 HP=0 但未死亡）允许被治疗
        local isDying = not target.isAlive and target.team == "player"
            and target:health() and (target:health().deathSaveFailures or 0) < 3
        if not target.isAlive and not isDying then goto continue end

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
