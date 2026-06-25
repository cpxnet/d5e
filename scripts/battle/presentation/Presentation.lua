---============================================================
--- Presentation - 表现层主控制器
--- 连接 BattleWorld 逻辑层与 VFX/UI 渲染层
---
--- 职责：
---   1. 创建 AnimQueue + EventHandlers
---   2. 提供渲染 adapter（桥接 BattleVFX / FloatingText）
---   3. 每帧驱动 AnimQueue，空闲时通知 BattleWorld 继续
---   4. 提供快进模式（跳过全部动画）
---
--- 使用方式：
---   local pres = Presentation.new(world, { vfx=VFX, ft=FT })
---   -- 在游戏主循环中每帧调用:
---   pres:update(dt)
---============================================================

local BattleBase = require("battle.BattleBase")
local AnimQueue = require("battle.presentation.AnimQueue")
local EventHandlers = require("battle.presentation.EventHandlers")
local DamageTypes = require("battle.data.damage_types")

local WorldState = BattleBase.WorldState

local Presentation = {}

---@param world table BattleWorld 实例
---@param opts table|nil { vfx, ft, skipAnimations }
---@return table
function Presentation.new(world, opts)
    opts = opts or {}

    local pres = {
        _type = "Presentation",
        instanceId = BattleBase.nextId(),
        world = world,
        skipAnimations = opts.skipAnimations or false,

        -- 外部渲染系统引用
        vfx = opts.vfx,   -- BattleVFX (可 nil，用于纯逻辑测试)
        ft = opts.ft,      -- FloatingText (可 nil)
    }

    -- 创建动画队列
    pres.animQueue = AnimQueue.new()

    -- 构建 adapter
    local adapter = Presentation._buildAdapter(pres)

    -- 创建事件处理器（自动订阅 EventBus）
    pres.eventHandlers = EventHandlers.new(world.eventBus, pres.animQueue, adapter)

    -- 替换 BattleWorld 的表现层事件处理
    -- 原来是 consumePresentationEvents()（直接丢弃），现在改为暂停世界
    pres._origUpdate = world.update

    --- 覆写 BattleWorld:update() 以注入表现层暂停逻辑
    function world:update()
        if self.state == WorldState.WAITING_PRESENTATION then
            -- 世界暂停，等待表现层播完
            return
        end

        if self.state ~= WorldState.RUNNING then return end

        self.frameId = self.frameId + 1
        self.logger:setFrameId(self.frameId)

        -- Phase 1: CommandInputPhase
        self.commandInput:tick(self, self.frameId)

        -- Phase 2: CommandExecutePhase
        self.commandSystem:executeFrameBatch(self)

        -- Phase 3: EventPhase
        self.eventBus:dispatchBuffered(self)

        -- Phase 4: AdjudicationPhase
        self.commandSystem:adjudicate(self)

        -- Phase 5: RulePhase
        self.ruleEngine:executeFrameBatch(self)

        -- 帧末：回合推进检查
        self.turnManager:tryAdvance(self.ruleEngine, self.commandSystem)

        -- 帧末：战斗结束检查
        self:_checkBattleEnd()

        -- Phase 5 可能产生新事件（如 StartTurnStep 发布 TurnStartEvent）
        -- 必须在检查 presentationEvents 之前再次分发，
        -- 否则 EventHandlers 收不到事件、AnimQueue 为空，
        -- WAITING_PRESENTATION 会被 pres:update() 立刻解除导致卡死
        if #self.eventBus._buffer > 0 then
            self.eventBus:dispatchBuffered(self)
        end

        -- 帧末：表现层等待检查
        if self.eventBus:hasPendingPresentation() then
            if pres.skipAnimations then
                -- 快进模式：直接消费事件，不暂停
                self.eventBus:consumePresentationEvents()
            else
                -- 正常模式：消费事件（EventHandlers 已通过订阅拦截）
                -- 暂停世界，等待动画队列清空
                self.eventBus:consumePresentationEvents()
                self.state = WorldState.WAITING_PRESENTATION
                print(string.format("[Pres] ⏸ World→WAITING_PRESENTATION animQueue=%s",
                    pres.animQueue:currentEntryInfo()))
            end
        end
    end

    --- 每帧由外部主循环调用
    ---@param dt number
    function pres:update(dt)
        if self.skipAnimations then
            -- 快进模式：清空队列中所有动画
            if not self.animQueue:isEmpty() then
                self.animQueue:clear()
            end
            return
        end

        -- 驱动动画队列
        self.animQueue:update(dt)

        -- 动画全部播完 → 恢复世界
        if self.animQueue:isEmpty() and self.world.state == WorldState.WAITING_PRESENTATION then
            print("[Pres] ▶ animQueue 清空 → resumeFromPresentation()")
            self.world:resumeFromPresentation()
        end
    end

    --- 设置快进模式
    ---@param skip boolean
    function pres:setSkipAnimations(skip)
        self.skipAnimations = skip
        if skip and not self.animQueue:isEmpty() then
            self.animQueue:clear()
        end
        -- 如果世界正在等表现层，立即恢复
        if skip and self.world.state == WorldState.WAITING_PRESENTATION then
            self.world:resumeFromPresentation()
        end
    end

    --- 是否正在播放动画
    ---@return boolean
    function pres:isAnimating()
        return not self.animQueue:isEmpty()
    end

    --- 销毁（恢复 BattleWorld 的原始 update）
    function pres:destroy()
        -- 无法完美恢复闭包覆写，但可以标记
        self.skipAnimations = true
        self.animQueue:clear()
    end

    return pres
end

--------------------------------------------------------------
--- 构建渲染 adapter
--- 桥接 EventHandlers 的抽象调用到 BattleVFX / FloatingText
--------------------------------------------------------------
---@param pres table Presentation 实例
---@return table adapter
function Presentation._buildAdapter(pres)
    local adapter = {}

    -- 安全获取 VFX/FT
    local function getVFX() return pres.vfx end
    local function getFT() return pres.ft end

    --================================================================
    -- 动画调用
    --================================================================

    function adapter.animateMelee(attacker, target, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateMelee then
            vfx.AnimateMelee(attacker, target, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateProjectile(attacker, target, spell, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateProjectile then
            local r, g, b = 0.6, 0.3, 1.0
            if spell and spell.damageType then
                r, g, b = DamageTypes.getColor3D(spell.damageType)
            end
            vfx.AnimateProjectile(attacker, target, r, g, b, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateDamage(target, onComplete, attacker)
        local vfx = getVFX()
        if vfx and vfx.AnimateDamage then
            vfx.AnimateDamage(target, onComplete, attacker)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateDeath(target, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateDeath then
            vfx.AnimateDeath(target, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateRevive(target, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateRevive then
            vfx.AnimateRevive(target, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateMove(mover, fromX, fromY, toX, toY, fullPath, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateMove then
            -- 优先使用 MoveStep 传入的完整寻路路径（逐格跳跃）
            -- 回退: 仅用终点构造单格路径（直线滑行）
            local path = fullPath and #fullPath > 0 and fullPath or { { gx = toX, gz = toY } }

            -- 防御性 node 查找：确保 VFX 能获取到 3D 节点
            -- Entity 使用 metatable 代理 .node → PositionComp.node
            -- 如果代理失效，直接从 PositionComp 获取
            if mover and not mover.node then
                local pos = mover.position and mover:position() or nil
                if pos and pos.node then
                    print(string.format("[Presentation] WARN: mover.node 为 nil 但 posComp.node 存在, 手动修复: %s",
                        tostring(mover.name or "?")))
                    rawset(mover, "_fallbackNode", pos.node)
                end
            end

            vfx.AnimateMove(mover, path, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateSpellCast(caster, spellData, targets, onComplete)
        local vfx = getVFX()
        if vfx then
            -- 根据法术类型选择动画
            if spellData.effects and #spellData.effects > 0 then
                local eff = spellData.effects[1]
                if eff.type == "direct_damage" or eff.type == "ranged_attack" then
                    -- 投射物飞向第一个目标
                    if targets and #targets > 0 then
                        local r, g, b = DamageTypes.getColor3D(eff.damageType)
                        vfx.AnimateProjectile(caster, targets[1], r, g, b, onComplete)
                        return
                    end
                elseif eff.type == "aoe_save" then
                    -- AoE 闪光
                    if targets and #targets > 0 and targets[1].node then
                        local pos = targets[1].node.position
                        local r, g, b = DamageTypes.getColor3D(eff.damageType)
                        vfx.AnimateSpellFlash(pos, r, g, b, onComplete)
                        return
                    end
                elseif eff.type == "buff" or eff.type == "heal" then
                    -- 护盾/增益闪光
                    if targets and #targets > 0 then
                        vfx.AnimateShieldFlash(targets[1], nil, nil, nil, onComplete)
                        return
                    end
                end
            end
            -- 默认：在施法者位置做一个闪光
            if caster.node then
                vfx.AnimateSpellFlash(caster.node.position, 0.5, 0.3, 0.8, onComplete)
            elseif onComplete then
                onComplete()
            end
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateHeal(target, amount, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateShieldFlash then
            -- 治疗用绿色光环
            vfx.AnimateShieldFlash(target, 0.3, 0.9, 0.3, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateConditionApplied(target, conditionId, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateShieldFlash then
            -- 状态施加用蓝紫色光环
            vfx.AnimateShieldFlash(target, 0.5, 0.3, 0.8, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateConditionRemoved(target, conditionId, onComplete)
        -- 状态移除：轻微闪光
        local vfx = getVFX()
        if vfx and vfx.AnimateShieldFlash then
            vfx.AnimateShieldFlash(target, 0.4, 0.4, 0.4, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateCounterspell(counterer, target, success, onComplete)
        local vfx = getVFX()
        if vfx and vfx.AnimateCounterspell then
            vfx.AnimateCounterspell(counterer, target, success, onComplete)
        elseif onComplete then
            onComplete()
        end
    end

    function adapter.animateTurnStart(entity, onComplete)
        -- 回合开始：短暂延迟让相机移过去
        -- 不需要特殊动画，用纯延时
        if onComplete then
            onComplete()
        end
    end

    function adapter.animateSpellUtility(caster, targets, effect, onComplete)
        local vfx = getVFX()
        if vfx then
            local utilType = effect.utilityType
            if utilType == "plane_shift" or utilType == "teleport" then
                -- 淡出动画
                if vfx.AnimateFade and targets and #targets > 0 then
                    vfx.AnimateFade(targets[1], 0.2, 0.6, onComplete)
                    return
                end
            elseif utilType == "invisibility" then
                if vfx.AnimateFade and targets and #targets > 0 then
                    vfx.AnimateFade(targets[1], 0.3, 0.5, onComplete)
                    return
                end
            end
        end
        -- 默认：直接完成
        if onComplete then onComplete() end
    end

    --================================================================
    -- 漂字调用
    --================================================================

    function adapter.showDamageNumber(target, amount, damageType, isCritical)
        local ft = getFT()
        if ft and ft.ShowDamage then
            ft.ShowDamage(target, amount, 0, damageType, isCritical)
        end
    end

    function adapter.showHealNumber(target, amount)
        local ft = getFT()
        if ft and ft.ShowHeal then
            ft.ShowHeal(target, amount)
        end
    end

    function adapter.showMiss(target)
        local ft = getFT()
        if ft and ft.ShowMiss then
            ft.ShowMiss(target)
        end
    end

    function adapter.showStatusText(target, text, r, g, b)
        local ft = getFT()
        if ft and ft.ShowStatus then
            ft.ShowStatus(target, text, r, g, b)
        end
    end

    function adapter.showSkillName(caster, skillName)
        local ft = getFT()
        if ft and ft.ShowSkillName then
            ft.ShowSkillName(caster, skillName)
        end
    end

    return adapter
end

return Presentation
