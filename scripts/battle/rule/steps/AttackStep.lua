---============================================================
--- AttackStep - 攻击检定规则步骤
--- 构建 AttackContext → Condition 修饰 → 攻击检定 → 命中则 schedule DamageStep
---============================================================

local BattleBase = require("battle.BattleBase")
local AttackContext = require("battle.rule.contexts.AttackContext")
local ConditionUtils = require("battle.rule.ConditionUtils")
local ApplyConditionStep = require("battle.rule.steps.ApplyConditionStep")
local CI = BattleBase.ConditionInterest

local AttackStep = {}

---@param attacker table Entity
---@param defender table Entity
---@param weapon table|nil 武器数据（阶段一简化）
---@param isSpellAttack boolean|nil
---@param overrideAttackBonus number|nil 覆盖攻击加值（法术攻击时传入）
---@return table
---@param onHitCallback function|nil (ctx, stepId) → 命中后额外效果（如 requiresHit 条件）
function AttackStep.new(attacker, defender, weapon, isSpellAttack, overrideAttackBonus, onHitCallback)
    local step = {
        _type = "AttackStep",
        instanceId = BattleBase.nextId(),
    }

    function step:execute(engine, world, logger)
        -- 1. 构建 Context
        local ctx = AttackContext.new(attacker, defender, weapon, isSpellAttack, overrideAttackBonus)
        ctx.rng = world.rng

        -- 2. Condition 修饰（攻击方 + 防御方）
        ConditionUtils.applyConditionModifiers(attacker, CI.ATTACK, ctx)
        ConditionUtils.applyConditionModifiers(defender, CI.ATTACK, ctx)

        if ctx.isCancelled then
            engine:flushScheduled(ctx)
            return
        end

        -- 3. 攻击检定
        local roll1 = world.rng:roll(20)
        local roll2 = world.rng:roll(20)
        if ctx.hasAdvantage and not ctx.hasDisadvantage then
            ctx.attackRoll = math.max(roll1, roll2)
        elseif ctx.hasDisadvantage and not ctx.hasAdvantage then
            ctx.attackRoll = math.min(roll1, roll2)
        else
            ctx.attackRoll = roll1
        end

        local totalAttack = ctx.attackRoll + ctx.attackBonus
        local defenderAC = defender:character().ac + ctx.defenderACBonus
        -- 暴击范围：默认 20，Champion improved_critical 扩展到 19
        local critRange = 20
        local atkChar = attacker:character()
        if atkChar.passiveTags and atkChar.passiveTags["improved_critical"] then
            critRange = atkChar.passiveTags["improved_critical"].critRange or 19
        end
        -- Condition 也可通过 ctx.autoMeleeCrit 强制暴击（如 paralyzed 近战5尺）
        ctx.isCritical = (ctx.attackRoll >= critRange) or (ctx.autoMeleeCrit == true)
        local isCritFail = (ctx.attackRoll == 1)
        ctx.isHit = not isCritFail and (ctx.isCritical or (totalAttack >= defenderAC))

        -- 4. 日志
        local hitStr = ctx.isHit and "命中" or "未命中"
        if ctx.isCritical then hitStr = "暴击!" end
        if isCritFail then hitStr = "大失败!" end
        logger:info(string.format(
            "%s 攻击 %s: d20=%d+%d=%d vs AC %d → %s",
            attacker.name, defender.name,
            ctx.attackRoll, ctx.attackBonus, totalAttack,
            defenderAC, hitStr
        ))
        -- UI 日志
        local weaponName = weapon and weapon.name or "徒手"
        local advStr = ""
        if ctx.hasAdvantage and not ctx.hasDisadvantage then
            advStr = string.format(" [优势] 掷骰:%d,%d 取%d", roll1, roll2, ctx.attackRoll)
        elseif ctx.hasDisadvantage and not ctx.hasAdvantage then
            advStr = string.format(" [劣势] 掷骰:%d,%d 取%d", roll1, roll2, ctx.attackRoll)
        end
        world:log(string.format("%s 攻击 %s(%s): d20=%d%+d=%d vs AC%d → %s",
            attacker.name, defender.name, weaponName,
            ctx.attackRoll, ctx.attackBonus, totalAttack, defenderAC, hitStr))
        if advStr ~= "" then
            world:log("  " .. advStr)
        end

        -- 5. 发布事件
        world.eventBus:publish({
            _type = "AttackResultEvent",
            instanceId = BattleBase.nextId(),
            attacker = attacker,
            defender = defender,
            attackRoll = ctx.attackRoll,
            totalAttack = totalAttack,
            defenderAC = defenderAC,
            isHit = ctx.isHit,
            isCritical = ctx.isCritical,
            needsPresentation = true,
        })

        -- 6. 命中 → schedule DamageStep
        if ctx.isHit then
            local DamageStep = require("battle.rule.steps.DamageStep")
            -- 优先使用传入武器的伤害骰，否则降级到角色默认 damageDice
            local dd
            if weapon and weapon.damage then
                dd = weapon.damage
            else
                local charComp2 = attacker:character()
                dd = charComp2.damageDice
            end
            local diceCount = dd.count
            if ctx.isCritical then diceCount = diceCount * 2 end
            local diceTotal, rolls = world.rng:rollMultiple(diceCount, dd.sides)

            -- 巨武器战斗 (GWF): 双手/versatile武器，伤害骰1或2可重投一次
            local gwfRerolls = {}
            local hasGWF = atkChar.passiveTags and atkChar.passiveTags["great_weapon_fighting"]
            local isTwoHanded = weapon and (weapon.twoHanded or weapon.versatile)
            if hasGWF and isTwoHanded and rolls then
                for i = 1, #rolls do
                    if rolls[i] <= 2 then
                        local oldVal = rolls[i]
                        local newVal = world.rng:roll(dd.sides)
                        diceTotal = diceTotal - oldVal + newVal
                        gwfRerolls[#gwfRerolls + 1] = string.format("d%d %d→%d", dd.sides, oldVal, newVal)
                        rolls[i] = newVal
                    end
                end
            end

            -- 属性加值
            local abilityBonus = dd.bonus or 0

            -- 决斗战斗风格: 单手近战+无副手武器 → +2
            local duelingBonus = 0
            local hasDueling = atkChar.passiveTags and atkChar.passiveTags["damage_bonus_one_handed_melee_only"]
            if hasDueling and weapon and not weapon.twoHanded and not weapon.ranged then
                duelingBonus = hasDueling.value or 2
            end

            -- 巨武器大师 (GWM): 重型武器命中 → +熟练加值
            local gwmBonus = 0
            local hasGWM = atkChar.passiveTags and atkChar.passiveTags["great_weapon_master"]
            if hasGWM and weapon and weapon.heavy then
                gwmBonus = atkChar.proficiencyBonus or 2
            end

            local total = diceTotal + abilityBonus + duelingBonus + gwmBonus
            if total < 1 then total = 1 end

            local damages = {
                { type = dd.type, amount = total },
            }

            -- 详细伤害日志
            local rollStrs = {}
            if rolls then
                for i = 1, #rolls do rollStrs[i] = tostring(rolls[i]) end
            end
            local diceStr = string.format("%dd%d[%s]=%d",
                diceCount, dd.sides,
                #rollStrs > 0 and table.concat(rollStrs, ",") or "?",
                diceTotal)

            local bonusParts = {}
            if abilityBonus ~= 0 then
                bonusParts[#bonusParts + 1] = string.format("属性%+d", abilityBonus)
            end
            if duelingBonus > 0 then
                bonusParts[#bonusParts + 1] = string.format("决斗+%d", duelingBonus)
            end
            if gwmBonus > 0 then
                bonusParts[#bonusParts + 1] = string.format("巨武器大师+%d", gwmBonus)
            end
            local bonusStr = #bonusParts > 0 and (" + " .. table.concat(bonusParts, " + ")) or ""

            local gwfStr = ""
            if #gwfRerolls > 0 then
                gwfStr = string.format(" [巨武器战斗重投: %s]", table.concat(gwfRerolls, ", "))
            end

            logger:info(string.format("  伤害: %s%s = %d %s%s",
                diceStr, bonusStr, total, dd.type, gwfStr))
            world:log(string.format("  伤害: %s%s = %d %s%s",
                diceStr, bonusStr, total, dd.type, gwfStr))

            -- 6b. Sneak Attack 偷袭伤害
            if not isSpellAttack then
                local sneakDmg = AttackStep._calcSneakAttack(
                    attacker, defender, weapon, ctx, world, logger
                )
                if sneakDmg then
                    damages[#damages + 1] = sneakDmg
                end
            end

            ctx:schedule(
                DamageStep.new(attacker, defender, damages, {
                    isMeleeHit = true,
                    isCritical = ctx.isCritical,
                }),
                self.instanceId
            )

            -- 6c. 命中后额外效果（requiresHit 条件，如冰霜射线减速）
            if onHitCallback then
                onHitCallback(ctx, self.instanceId)
            end

            -- 6d. 武器精通 (PHB5R: Weapon Mastery)
            if not isSpellAttack and weapon and weapon.mastery then
                AttackStep._applyWeaponMastery(
                    attacker, defender, weapon, ctx, engine, world, logger
                )
            end
        else
            -- 未命中分支

            -- Graze (划伤精通): 未命中时仍造成属性调整值的伤害
            if not isSpellAttack and weapon and weapon.mastery == "graze" then
                AttackStep._applyGraze(
                    attacker, defender, weapon, ctx, world, logger
                )
            end
        end

        -- 7. flush scheduled steps
        engine:flushScheduled(ctx)
    end

    return step
end

--------------------------------------------------------------
--- Sneak Attack 偷袭计算
--- PHB5R: 使用灵巧/远程武器，有优势或目标5尺内有盟友
--- 每回合只能触发一次
--------------------------------------------------------------

---@param attacker table Entity
---@param defender table Entity
---@param weapon table|nil
---@param ctx table AttackContext
---@param world table BattleWorld
---@param logger table
---@return table|nil damage entry { type, amount }
function AttackStep._calcSneakAttack(attacker, defender, weapon, ctx, world, logger)
    local charComp = attacker:character()
    if not charComp.passiveTags or not charComp.passiveTags["sneak_attack"] then
        return nil
    end

    -- 每回合只能偷袭一次
    if charComp._sneakAttackUsedThisTurn then
        return nil
    end

    -- 武器检查：必须是灵巧(finesse)或远程武器
    local isEligibleWeapon = false
    if weapon then
        if weapon.finesse or weapon.ranged then
            isEligibleWeapon = true
        end
    else
        -- 无武器数据时跳过（不符合偷袭条件）
        return nil
    end
    if not isEligibleWeapon then return nil end

    -- 条件检查：有优势 OR 目标5尺内有攻击者的盟友
    local hasCondition = false

    -- 条件1: 有优势（且不被劣势抵消）
    if ctx.hasAdvantage and not ctx.hasDisadvantage then
        hasCondition = true
    end

    -- 条件2: 目标5尺(1格)内有攻击者的盟友（且盟友未失能）
    if not hasCondition then
        local allies = world:getTeamEntities(attacker.team)
        for _, ally in ipairs(allies) do
            if ally.instanceId ~= attacker.instanceId and ally.isAlive then
                local posAlly = ally:position()
                local posDef = defender:position()
                if posAlly and posDef then
                    local dx = math.abs(posAlly.gridX - posDef.gridX)
                    local dy = math.abs(posAlly.gridY - posDef.gridY)
                    if dx <= 1 and dy <= 1 then
                        hasCondition = true
                        break
                    end
                end
            end
        end
    end

    if not hasCondition then return nil end

    -- 计算偷袭骰
    local sneakTag = charComp.passiveTags["sneak_attack"]
    local extraDmgByLevel = sneakTag.extraDamageByLevel
    if not extraDmgByLevel then return nil end

    -- 找到当前等级对应的偷袭骰
    local level = charComp.level or 1
    local diceCount, diceSides = 1, 6
    for lvl = level, 1, -1 do
        if extraDmgByLevel[lvl] then
            diceCount = extraDmgByLevel[lvl][1]
            diceSides = extraDmgByLevel[lvl][2]
            break
        end
    end

    -- 暴击翻倍偷袭骰
    local rollCount = diceCount
    if ctx.isCritical then rollCount = rollCount * 2 end

    local total = world.rng:rollMultiple(rollCount, diceSides)
    charComp._sneakAttackUsedThisTurn = true

    logger:info(string.format(
        "  → %s 偷袭! +%dd%d = %d 额外伤害",
        attacker.name, diceCount, diceSides, total
    ))
    world:log(string.format("  偷袭! +%dd%d=%d 额外伤害",
        diceCount, diceSides, total))

    -- 偷袭伤害类型与武器相同
    local dmgType = "piercing"
    if weapon and weapon.damageType then
        dmgType = weapon.damageType
    elseif weapon and weapon.damage and weapon.damage.type then
        dmgType = weapon.damage.type
    end

    return { type = dmgType, amount = total }
end

--------------------------------------------------------------
--- Weapon Mastery 武器精通 (PHB5R)
--- 命中后根据精通类型应用不同效果
--------------------------------------------------------------

---@param attacker table Entity
---@param defender table Entity
---@param weapon table
---@param ctx table AttackContext
---@param engine table
---@param world table
---@param logger table
function AttackStep._applyWeaponMastery(attacker, defender, weapon, ctx, engine, world, logger)
    local DnD = require("DnDRules")
    if not DnD.HasWeaponMastery(attacker:character(), weapon) then return end

    local mastery = weapon.mastery

    if mastery == "push" then
        -- 推离: 大型或更小的生物被推开 10尺(2格)
        logger:info(string.format("  → [推离] %s 被推开 2 格!", defender.name))
        world:log(string.format("  [精通:推离] %s 被推开 2 格!", defender.name))
        world.eventBus:publish({
            _type = "WeaponMasteryEvent",
            instanceId = BattleBase.nextId(),
            masteryType = "push",
            attacker = attacker,
            target = defender,
            pushDistance = 2,
            needsPresentation = true,
        })

    elseif mastery == "sap" then
        -- 削弱: 目标下次攻击检定具有劣势
        logger:info(string.format("  → [削弱] %s 的下次攻击检定具有劣势!", defender.name))
        world:log(string.format("  [精通:削弱] %s 下次攻击具有劣势", defender.name))
        ctx:schedule(ApplyConditionStep.new(
            attacker, defender, "vicious_mockery", { duration = 1 }
        ))

    elseif mastery == "topple" then
        -- 失衡: 目标 CON 豁免，失败则倒地 (prone)
        local abilityMod = weapon.damageMod or 0
        local charComp = attacker:character()
        local dc = 8 + abilityMod + (charComp.proficiencyBonus or 2)
        local SavingThrowStep = require("battle.rule.steps.SavingThrowStep")
        ctx:schedule(SavingThrowStep.new(
            attacker, defender, "CON", dc,
            nil, -- onSuccess
            function(saveCtx, stepId) -- onFailure: 倒地
                ctx:schedule(ApplyConditionStep.new(
                    attacker, defender, "prone", { duration = nil }
                ))
            end
        ))
        logger:info(string.format("  → [失衡] %s 需通过 CON 豁免(DC%d)否则倒地",
            defender.name, dc))
        world:log(string.format("  [精通:失衡] %s 需 CON 豁免(DC%d)否则倒地", defender.name, dc))

    elseif mastery == "vex" then
        -- 侵扰: 攻击者对目标的下次攻击有优势
        logger:info(string.format("  → [侵扰] %s 对 %s 的下次攻击具有优势!",
            attacker.name, defender.name))
        world:log(string.format("  [精通:侵扰] %s 对 %s 下次攻击有优势", attacker.name, defender.name))
        ctx:schedule(ApplyConditionStep.new(
            attacker, defender, "guiding_bolt", { duration = 1 }
        ))

    elseif mastery == "slow" then
        -- 缓速: 目标速度降低 10尺(2格)，持续到攻击者下回合开始
        logger:info(string.format("  → [缓速] %s 的速度降低 2 格!", defender.name))
        world:log(string.format("  [精通:缓速] %s 速度降低 2 格", defender.name))
        world.eventBus:publish({
            _type = "WeaponMasteryEvent",
            instanceId = BattleBase.nextId(),
            masteryType = "slow",
            attacker = attacker,
            target = defender,
            speedReduction = 2,
            needsPresentation = true,
        })

    elseif mastery == "nick" then
        -- 迅切: 轻型武器额外攻击不消耗附赠动作
        logger:info(string.format("  → [迅切] %s 可以发动一次迅切额外攻击!",
            attacker.name))
        world:log(string.format("  [精通:迅切] %s 可发动额外攻击", attacker.name))
        world.eventBus:publish({
            _type = "WeaponMasteryEvent",
            instanceId = BattleBase.nextId(),
            masteryType = "nick",
            attacker = attacker,
            target = defender,
            needsPresentation = true,
        })

    elseif mastery == "cleave" then
        -- 顺劈: 可对相邻目标发动额外攻击
        logger:info(string.format("  → [顺劈] %s 可对相邻目标发动顺劈攻击!",
            attacker.name))
        world:log(string.format("  [精通:顺劈] %s 可对相邻目标攻击", attacker.name))
        world.eventBus:publish({
            _type = "WeaponMasteryEvent",
            instanceId = BattleBase.nextId(),
            masteryType = "cleave",
            attacker = attacker,
            target = defender,
            needsPresentation = true,
        })
    end
end

--------------------------------------------------------------
--- Graze 划伤 (PHB5R)
--- 未命中时仍造成属性调整值的伤害（至少1）
--------------------------------------------------------------

---@param attacker table Entity
---@param defender table Entity
---@param weapon table
---@param ctx table AttackContext
---@param world table
---@param logger table
function AttackStep._applyGraze(attacker, defender, weapon, ctx, world, logger)
    local DnD = require("DnDRules")
    if not DnD.HasWeaponMastery(attacker:character(), weapon) then return end

    -- 划伤伤害 = 攻击属性调整值（旧格式武器对象用 damageMod 存储能力修正）
    local dmg = weapon.damageMod or 0
    if dmg < 1 then dmg = 1 end

    local dmgType = weapon.damageType or "slashing"
    logger:info(string.format(
        "  → [划伤] %s 的攻击虽未命中, 仍造成 %d 点%s伤害!",
        attacker.name, dmg, dmgType
    ))
    world:log(string.format("  [精通:划伤] 未命中但造成 %d 点%s伤害", dmg, dmgType))

    local DamageStep = require("battle.rule.steps.DamageStep")
    ctx:schedule(DamageStep.new(
        attacker, defender,
        { { type = dmgType, amount = dmg } },
        { isMeleeHit = false, isCritical = false }
    ))
end

return AttackStep
