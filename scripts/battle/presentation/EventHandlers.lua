---============================================================
--- EventHandlers - 事件 → 动画映射
--- 订阅 EventBus 的表现层事件，将其转化为 AnimQueue 条目
--- 
--- 设计原则：
---   1. 纯数据驱动：只读取事件字段，生成动画描述
---   2. 不依赖具体渲染实现（BattleVFX / FloatingText）
---      而是生成抽象的 AnimEntry，由 Presentation 注入的
---      adapter 桥接到实际 VFX/FT 调用
---   3. 快进模式下 adapter 可替换为空操作
---============================================================

local BattleBase = require("battle.BattleBase")

local EventHandlers = {}

--- 创建事件处理器并订阅 EventBus
---@param eventBus table EventBus 实例
---@param animQueue table AnimQueue 实例
---@param adapter table 渲染适配器（见下方 Adapter 接口）
---@return table
function EventHandlers.new(eventBus, animQueue, adapter)
    local handlers = {
        _type = "EventHandlers",
        instanceId = BattleBase.nextId(),
        animQueue = animQueue,
        adapter = adapter,
        eventBus = eventBus,
    }

    --================================================================
    -- Adapter 接口（由 Presentation 提供具体实现）
    --
    -- adapter.animateMelee(attacker, target, onComplete)
    -- adapter.animateProjectile(attacker, target, spell, onComplete)
    -- adapter.animateDamage(target, onComplete)
    -- adapter.animateDeath(target, onComplete)
    -- adapter.animateMove(mover, fromX, fromY, toX, toY, onComplete)
    -- adapter.animateSpellCast(caster, spellData, targets, onComplete)
    -- adapter.animateHeal(target, amount, onComplete)
    -- adapter.animateConditionApplied(target, conditionId, onComplete)
    -- adapter.animateConditionRemoved(target, conditionId, onComplete)
    -- adapter.animateCounterspell(counterer, target, success, onComplete)
    -- adapter.animateTurnStart(entity, onComplete)
    --
    -- adapter.showDamageNumber(target, amount, damageType, isCritical)
    -- adapter.showHealNumber(target, amount)
    -- adapter.showStatusText(target, text, r, g, b)
    -- adapter.showSkillName(caster, skillName)
    --================================================================

    -- 辅助：安全调用 adapter 方法
    local function callAdapter(methodName, ...)
        if adapter and adapter[methodName] then
            adapter[methodName](...)
        end
    end

    --================================================================
    -- 攻击结果事件
    --================================================================
    eventBus:subscribe("AttackResultEvent", function(event)
        local attacker = event.attacker
        local defender = event.defender
        local isHit = event.isHit

        -- 判断近战 or 远程（通过攻击距离）
        local isMelee = true
        local posA = attacker.components and attacker:position()
        local posD = defender.components and defender:position()
        if posA and posD then
            local dx = math.abs(posA.gridX - posD.gridX)
            local dy = math.abs(posA.gridY - posD.gridY)
            if math.max(dx, dy) > 2 then
                isMelee = false
            end
        end

        local animDone = false
        animQueue:enqueue({
            eventType = "AttackResultEvent",
            duration = 0,
            onStart = function()
                -- miss/暴击飘字延迟到攻击动画完成（子弹命中）时显示
                local function onAttackAnimDone()
                    if not isHit then
                        callAdapter("showMiss", defender)
                    elseif event.isCritical then
                        callAdapter("showStatusText", defender, "暴击!", 255, 200, 50)
                    end
                    animDone = true
                end

                -- 播放攻击动画
                if isMelee then
                    callAdapter("animateMelee", attacker, defender, onAttackAnimDone)
                else
                    callAdapter("animateProjectile", attacker, defender, nil, onAttackAnimDone)
                end
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 伤害事件
    --================================================================
    eventBus:subscribe("DamageEvent", function(event)
        local target = event.target
        local totalDamage = event.totalDamage

        local animDone = false
        animQueue:enqueue({
            eventType = "DamageEvent",
            duration = 0,
            onStart = function()
                -- 浮动伤害数字：使用 displayDamage（HP截断前的原始输出值）
                local dmgType = event.damages and event.damages[1] and event.damages[1].type or nil
                local shownDamage = event.displayDamage or totalDamage
                callAdapter("showDamageNumber", target, shownDamage, dmgType, event.isCritical)
                -- 受击闪烁 (传入攻击者用于转向)
                callAdapter("animateDamage", target, function()
                    animDone = true
                end, event.source)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 实体死亡事件
    --================================================================
    eventBus:subscribe("EntityDeathEvent", function(event)
        local entity = event.entity

        local animDone = false
        animQueue:enqueue({
            eventType = "EntityDeathEvent",
            duration = 0,
            onStart = function()
                -- 不飘字，直接播放死亡动画（怪物：侧翻后沉入地面消失）
                callAdapter("animateDeath", entity, function()
                    animDone = true
                end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 实体濒死事件（HP归零但未死亡的玩家角色）
    --================================================================
    eventBus:subscribe("EntityDyingEvent", function(event)
        local entity = event.entity

        local animDone = false
        animQueue:enqueue({
            eventType = "EntityDyingEvent",
            duration = 0,
            onStart = function()
                -- 不飘字，直接播放倒地动画（玩家：侧翻保持倒地）
                callAdapter("animateDeath", entity, function()
                    animDone = true
                end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 死亡豁免事件（自然20复活 / 3次成功稳定 / 失败）
    --================================================================
    eventBus:subscribe("DeathSaveEvent", function(event)
        local entity = event.entity
        local result = event.result

        local animDone = false
        animQueue:enqueue({
            eventType = "DeathSaveEvent",
            duration = 0,
            onStart = function()
                if result == "revived" then
                    -- 自然20: 恢复1HP，模型站起
                    callAdapter("showStatusText", entity, "奇迹复苏!", 120, 255, 120)
                    callAdapter("animateRevive", entity, function()
                        animDone = true
                    end)
                elseif result == "stabilized" then
                    callAdapter("showStatusText", entity, "稳定!", 180, 220, 180)
                    animDone = true
                elseif result == "success" then
                    callAdapter("showStatusText", entity, "豁免成功", 200, 255, 200)
                    animDone = true
                elseif result == "critical_failure" then
                    callAdapter("showStatusText", entity, "大失败!", 255, 60, 60)
                    animDone = true
                else
                    callAdapter("showStatusText", entity, "豁免失败", 255, 160, 100)
                    animDone = true
                end
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 移动事件
    --================================================================
    eventBus:subscribe("MoveEvent", function(event)
        local animDone = false
        animQueue:enqueue({
            eventType = "MoveEvent",
            duration = 0,
            onStart = function()
                callAdapter("animateMove", event.mover,
                    event.fromX, event.fromY, event.toX, event.toY,
                    event.path,
                    function()
                        animDone = true
                    end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 施法事件
    --================================================================
    eventBus:subscribe("SpellCastEvent", function(event)
        local animDone = false
        animQueue:enqueue({
            eventType = "SpellCastEvent",
            duration = 0,
            onStart = function()
                callAdapter("showSkillName", event.caster, event.spellData.name)
                callAdapter("animateSpellCast", event.caster, event.spellData, event.targets, function()
                    animDone = true
                end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 法术工具效果事件（传送、位面转移等）
    --================================================================
    eventBus:subscribe("SpellUtilityEvent", function(event)
        -- 工具效果通常是特殊表现（淡出/传送闪光等）
        local animDone = false
        animQueue:enqueue({
            eventType = "SpellUtilityEvent",
            duration = 0,
            onStart = function()
                local utilName = event.utilityType or "特殊效果"
                callAdapter("showStatusText", event.caster, utilName, 200, 180, 255)
                -- 如果 adapter 有专门的 utility 动画
                if adapter and adapter.animateSpellUtility then
                    adapter.animateSpellUtility(event.caster, event.targets, event.effect, function()
                        animDone = true
                    end)
                else
                    animDone = true
                end
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 治疗事件
    --================================================================
    eventBus:subscribe("HealEvent", function(event)
        local animDone = false
        animQueue:enqueue({
            eventType = "HealEvent",
            duration = 0,
            onStart = function()
                callAdapter("showHealNumber", event.target, event.healAmount)
                if event.wasRevived then
                    -- 从濒死状态治愈: 先播治疗动画，完成后让模型站起
                    callAdapter("showStatusText", event.target, "复活!", 120, 255, 120)
                    callAdapter("animateHeal", event.target, event.healAmount, function()
                        callAdapter("animateRevive", event.target, function()
                            animDone = true
                        end)
                    end)
                else
                    callAdapter("animateHeal", event.target, event.healAmount, function()
                        animDone = true
                    end)
                end
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 状态施加事件
    --================================================================
    -- HP归零时附带的状态不飘字（死亡动画本身已经表达了）
    local silentConditions = { unconscious = true }

    eventBus:subscribe("ConditionAppliedEvent", function(event)
        local animDone = false
        animQueue:enqueue({
            eventType = "ConditionAppliedEvent",
            duration = 0,
            onStart = function()
                if not silentConditions[event.conditionId] then
                    callAdapter("showStatusText", event.target, event.conditionId, 200, 160, 255)
                end
                callAdapter("animateConditionApplied", event.target, event.conditionId, function()
                    animDone = true
                end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 状态移除事件
    --================================================================
    eventBus:subscribe("ConditionRemovedEvent", function(event)
        local animDone = false
        animQueue:enqueue({
            eventType = "ConditionRemovedEvent",
            duration = 0,
            onStart = function()
                callAdapter("showStatusText", event.target, event.conditionId .. " 结束",
                    180, 180, 180)
                callAdapter("animateConditionRemoved", event.target, event.conditionId, function()
                    animDone = true
                end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 豁免投掷事件
    --================================================================
    eventBus:subscribe("SavingThrowEvent", function(event)
        -- 豁免投掷：短暂的文字提示即可
        animQueue:enqueue({
            eventType = "SavingThrowEvent",
            duration = 0.6,
            onStart = function()
                local resultText = event.success and "豁免成功" or "豁免失败"
                local r = event.success and 100 or 255
                local g = event.success and 255 or 100
                local b = event.success and 100 or 100
                callAdapter("showStatusText", event.target, resultText, r, g, b)
            end,
        })
    end)

    --================================================================
    -- 回合开始事件
    --================================================================
    eventBus:subscribe("TurnStartEvent", function(event)
        local animDone = false
        animQueue:enqueue({
            eventType = "TurnStartEvent",
            duration = 0,
            onStart = function()
                callAdapter("animateTurnStart", event.entity, function()
                    animDone = true
                end)
            end,
            onUpdate = function(dt)
                return animDone
            end,
        })
    end)

    --================================================================
    -- 借机攻击事件
    --================================================================
    eventBus:subscribe("OpportunityAttackEvent", function(event)
        animQueue:enqueue({
            eventType = "OpportunityAttackEvent",
            duration = 0.6,
            onStart = function()
                callAdapter("showStatusText", event.attacker, "借机攻击!", 255, 200, 50)
            end,
        })
    end)

    --================================================================
    -- 宣言被拒绝事件（法术被反制等）
    --================================================================
    eventBus:subscribe("DeclareRejectedEvent", function(event)
        animQueue:enqueue({
            eventType = "DeclareRejectedEvent",
            duration = 0.8,
            onStart = function()
                local source = event.sourceEntity
                callAdapter("showStatusText", source, "被反制!", 255, 120, 120)
            end,
        })
    end)

    return handlers
end

return EventHandlers
