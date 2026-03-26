-- ============================================================================
-- BattleVFX.lua — 战斗视觉特效 (Tween 动画系统)
-- 移动跳格、近战突刺、远程投射物、受击闪烁、死亡下沉
-- 法术反制光束、护盾闪光、专注中断
-- ============================================================================

local Grid = require("BattleGrid")

local VFX = {}

-- ============================================================================
-- 动画队列
-- ============================================================================

---@class VFXAnim
---@field update fun(dt:number):boolean  返回 true 表示动画结束
---@field onComplete fun()|nil

---@type VFXAnim[]
VFX.queue = {}
VFX.currentAnim = nil
VFX.scene = nil

-- 临时节点列表（投射物等，动画结束后清理）
VFX.tempNodes = {}

-- ============================================================================
-- 工具函数
-- ============================================================================

---线性插值
local function Lerp(a, b, t)
    return a + (b - a) * t
end

---创建纯色 PBR 材质
local function CreateMat(r, g, b, alpha, metallic, roughness)
    alpha = alpha or 1.0
    metallic = metallic or 0.0
    roughness = roughness or 0.7
    local mat = Material:new()
    if alpha < 1.0 then
        mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTextureAlpha.xml"))
    else
        mat:SetTechnique(0, cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml"))
    end
    mat:SetShaderParameter("MatDiffColor", Variant(Color(r, g, b, alpha)))
    mat:SetShaderParameter("Metallic", Variant(metallic))
    mat:SetShaderParameter("Roughness", Variant(roughness))
    return mat
end

-- ============================================================================
-- 初始化 / 更新
-- ============================================================================

---@param scene Scene
function VFX.Init(scene)
    VFX.scene = scene
    VFX.queue = {}
    VFX.currentAnim = nil
    VFX.tempNodes = {}
end

---每帧调用，驱动动画播放
---@param dt number
function VFX.Update(dt)
    -- 如果没有当前动画，取队列头
    if not VFX.currentAnim then
        if #VFX.queue == 0 then return end
        VFX.currentAnim = table.remove(VFX.queue, 1)
    end

    -- 驱动当前动画
    local done = VFX.currentAnim.update(dt)
    if done then
        local cb = VFX.currentAnim.onComplete
        VFX.currentAnim = nil
        if cb then cb() end
    end
end

---是否有动画正在播放或排队
---@return boolean
function VFX.IsAnimating()
    return VFX.currentAnim ~= nil or #VFX.queue > 0
end

---添加动画到队列
---@param anim VFXAnim
function VFX.Enqueue(anim)
    table.insert(VFX.queue, anim)
end

---清空所有动画
function VFX.Clear()
    VFX.queue = {}
    VFX.currentAnim = nil
    VFX.CleanTempNodes()
end

---清理临时节点
function VFX.CleanTempNodes()
    for _, n in ipairs(VFX.tempNodes) do
        if n then n:Remove() end
    end
    VFX.tempNodes = {}
end

-- ============================================================================
-- 动画: 逐格跳跃移动
-- ============================================================================

---角色沿路径逐格跳跃移动
---@param character table 角色数据（含 .node）
---@param path table 路径 {{gx, gz}, ...} 不含起点，含终点
---@param onComplete fun()|nil
function VFX.AnimateMove(character, path, onComplete)
    if not character.node or #path == 0 then
        if onComplete then onComplete() end
        return
    end

    local stepIndex = 0
    local elapsed = 0
    local stepDuration = 0.15   -- 每格跳跃时间
    local jumpHeight = 0.4      -- 跳跃高度
    local startPos = character.node.position
    local targetPos = startPos

    local function nextStep()
        stepIndex = stepIndex + 1
        if stepIndex > #path then
            return true -- 全部完成
        end
        elapsed = 0
        startPos = character.node.position
        local wp = Grid.GridToWorld(path[stepIndex].gx, path[stepIndex].gz)
        targetPos = Vector3(wp.x, 0, wp.z)
        return false
    end

    -- 启动第一步
    nextStep()

    VFX.Enqueue({
        update = function(dt)
            if stepIndex > #path then return true end

            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / stepDuration)

            -- 水平插值
            local x = Lerp(startPos.x, targetPos.x, t)
            local z = Lerp(startPos.z, targetPos.z, t)

            -- 抛物线跳跃
            local yBase = Lerp(startPos.y, targetPos.y, t)
            local arc = jumpHeight * 4 * t * (1 - t)  -- 抛物线: 0→peak→0
            character.node.position = Vector3(x, yBase + arc, z)

            if t >= 1.0 then
                character.node.position = Vector3(targetPos.x, 0, targetPos.z)
                local done = nextStep()
                if done then return true end
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 近战突刺
-- ============================================================================

---近战攻击突刺动画: 前冲→回弹
---@param attacker table
---@param target table
---@param onComplete fun()|nil
function VFX.AnimateMelee(attacker, target, onComplete)
    if not attacker.node or not target.node then
        if onComplete then onComplete() end
        return
    end

    local origPos = attacker.node.position
    local targetWorldPos = target.node.position
    -- 冲到目标前方 0.3 米处
    local dir = targetWorldPos - origPos
    local dist = dir:Length()
    if dist < 0.01 then dist = 1.0 end
    local lungePos = origPos + dir * ((dist - 0.3) / dist)
    lungePos.y = 0

    local elapsed = 0
    local phase = 1  -- 1=前冲, 2=返回
    local lungeDuration = 0.15
    local returnDuration = 0.2

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            if phase == 1 then
                local t = math.min(1.0, elapsed / lungeDuration)
                local x = Lerp(origPos.x, lungePos.x, t)
                local z = Lerp(origPos.z, lungePos.z, t)
                attacker.node.position = Vector3(x, 0, z)
                if t >= 1.0 then
                    phase = 2
                    elapsed = 0
                end
            elseif phase == 2 then
                local t = math.min(1.0, elapsed / returnDuration)
                local x = Lerp(lungePos.x, origPos.x, t)
                local z = Lerp(lungePos.z, origPos.z, t)
                attacker.node.position = Vector3(x, 0, z)
                if t >= 1.0 then
                    attacker.node.position = origPos
                    return true
                end
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 远程投射物
-- ============================================================================

---远程投射物飞行动画
---@param attacker table
---@param target table
---@param colorR number
---@param colorG number
---@param colorB number
---@param onComplete fun()|nil
function VFX.AnimateProjectile(attacker, target, colorR, colorG, colorB, onComplete)
    if not attacker.node or not target.node then
        if onComplete then onComplete() end
        return
    end

    -- 创建投射物球
    local projNode = VFX.scene:CreateChild("Projectile")
    local startPos = attacker.node.position + Vector3(0, 0.8, 0)
    local endPos = target.node.position + Vector3(0, 0.5, 0)
    projNode.position = startPos
    projNode.scale = Vector3(0.15, 0.15, 0.15)

    local model = projNode:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    local mat = CreateMat(colorR, colorG, colorB, 1.0, 0.0, 0.3)
    mat:SetShaderParameter("MatEmissiveColor", Variant(Color(colorR * 0.5, colorG * 0.5, colorB * 0.5)))
    model:SetMaterial(mat)

    table.insert(VFX.tempNodes, projNode)

    local elapsed = 0
    local duration = 0.35
    local arcHeight = 0.8

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)

            local x = Lerp(startPos.x, endPos.x, t)
            local z = Lerp(startPos.z, endPos.z, t)
            local yBase = Lerp(startPos.y, endPos.y, t)
            local arc = arcHeight * 4 * t * (1 - t)
            projNode.position = Vector3(x, yBase + arc, z)

            if t >= 1.0 then
                projNode:Remove()
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 魔法飞弹 (3颗连续紫色弹丸)
-- ============================================================================

---魔法飞弹: 3颗依次飞向目标
---@param attacker table
---@param target table
---@param missileCount number
---@param onComplete fun()|nil
function VFX.AnimateMagicMissile(attacker, target, missileCount, onComplete)
    if not attacker.node or not target.node then
        if onComplete then onComplete() end
        return
    end

    missileCount = missileCount or 3
    local launched = 0

    local function launchNext()
        launched = launched + 1
        if launched > missileCount then
            if onComplete then onComplete() end
            return
        end

        local projNode = VFX.scene:CreateChild("MagicMissile")
        -- 每颗飞弹起始偏移略有不同
        local offsetY = 0.7 + (launched - 1) * 0.2
        local offsetX = (launched - 2) * 0.15
        local startPos = attacker.node.position + Vector3(offsetX, offsetY, 0)
        local endPos = target.node.position + Vector3(0, 0.5, 0)
        projNode.position = startPos
        projNode.scale = Vector3(0.10, 0.10, 0.10)

        local model = projNode:CreateComponent("StaticModel")
        model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
        local mat = CreateMat(0.6, 0.3, 1.0, 1.0, 0.0, 0.1)
        mat:SetShaderParameter("MatEmissiveColor", Variant(Color(0.4, 0.1, 0.8)))
        model:SetMaterial(mat)

        table.insert(VFX.tempNodes, projNode)

        local elapsed = 0
        local duration = 0.25

        VFX.Enqueue({
            update = function(dt)
                elapsed = elapsed + dt
                local t = math.min(1.0, elapsed / duration)

                -- 略带弧线飞行
                local x = Lerp(startPos.x, endPos.x, t)
                local z = Lerp(startPos.z, endPos.z, t)
                local yBase = Lerp(startPos.y, endPos.y, t)
                local wave = math.sin(t * math.pi) * 0.3
                projNode.position = Vector3(x + wave * 0.2, yBase + wave * 0.3, z)

                if t >= 1.0 then
                    projNode:Remove()
                    return true
                end
                return false
            end,
            onComplete = launchNext,
        })
    end

    launchNext()
end

-- ============================================================================
-- 动画: 受击闪烁 (红色闪烁 + 轻微震颤)
-- ============================================================================

---递归收集节点树中所有 StaticModel 的材质信息
---@param node Node
---@return table[] materials  { {model, index, origEmissive} }
local function CollectMaterials(node)
    local results = {}
    local sm = node:GetComponent("StaticModel")
    if sm then
        local numGeom = sm:GetNumGeometries() or 1
        for i = 0, numGeom - 1 do
            local mat = sm:GetMaterial(i)
            if mat then
                -- Material 无 GetShaderParameter, 用默认黑色作为原始 emissive
                local origEmissive = Variant(Color(0, 0, 0))
                table.insert(results, {model = sm, index = i, mat = mat, origEmissive = origEmissive})
            end
        end
    end
    local numCh = node:GetNumChildren(false) or 0
    for i = 0, numCh - 1 do
        local child = node:GetChild(i)
        if child then
            local childResults = CollectMaterials(child)
            for _, r in ipairs(childResults) do
                table.insert(results, r)
            end
        end
    end
    return results
end

---受击视觉反馈: 震颤 + 闪白
---@param character table
---@param onComplete fun()|nil
function VFX.AnimateDamage(character, onComplete)
    if not character.node then
        if onComplete then onComplete() end
        return
    end

    local origPos = character.node.position
    local elapsed = 0
    local duration = 0.4
    local flashCount = 3
    local shakeAmplitude = 0.08

    -- 记录原始缩放
    local origScale = character.node.scale

    -- 收集所有材质用于闪白
    local matInfos = CollectMaterials(character.node)
    local flashColor = Color(3.0, 3.0, 3.0)  -- 高亮白色 (HDR)

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)

            -- 震颤: 随机水平偏移
            local shakeT = 1.0 - t  -- 逐渐减弱
            local sx = (math.random() - 0.5) * 2 * shakeAmplitude * shakeT
            local sz = (math.random() - 0.5) * 2 * shakeAmplitude * shakeT
            character.node.position = Vector3(origPos.x + sx, origPos.y, origPos.z + sz)

            -- 闪烁: 缩放脉冲
            local flashPhase = math.sin(t * math.pi * flashCount)
            local scaleMult = 1.0 + flashPhase * 0.1 * shakeT
            character.node.scale = Vector3(origScale.x * scaleMult, origScale.y * scaleMult, origScale.z * scaleMult)

            -- 受击闪白: 前半段闪白，后半段恢复
            local flashIntensity = math.max(0, math.sin(t * math.pi)) * (1.0 - t)
            for _, info in ipairs(matInfos) do
                if flashIntensity > 0.01 then
                    local er = flashColor.r * flashIntensity
                    local eg = flashColor.g * flashIntensity
                    local eb = flashColor.b * flashIntensity
                    info.mat:SetShaderParameter("MatEmissiveColor", Variant(Color(er, eg, eb)))
                else
                    info.mat:SetShaderParameter("MatEmissiveColor", info.origEmissive)
                end
            end

            if t >= 1.0 then
                character.node.position = origPos
                character.node.scale = origScale
                -- 确保恢复所有材质
                for _, info in ipairs(matInfos) do
                    info.mat:SetShaderParameter("MatEmissiveColor", info.origEmissive)
                end
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

---多目标同步受击动画 (AoE 用, 所有角色同时闪白+震颤)
---@param characters table[] 角色列表
---@param onAllComplete fun()|nil 全部完成后回调
function VFX.AnimateDamageParallel(characters, onAllComplete)
    if #characters == 0 then
        if onAllComplete then onAllComplete() end
        return
    end

    -- 为每个角色准备独立动画状态
    local anims = {}
    for _, character in ipairs(characters) do
        if character.node then
            local origPos = character.node.position
            local origScale = character.node.scale
            local matInfos = CollectMaterials(character.node)
            table.insert(anims, {
                character = character,
                origPos = origPos,
                origScale = origScale,
                matInfos = matInfos,
            })
        end
    end

    if #anims == 0 then
        if onAllComplete then onAllComplete() end
        return
    end

    local elapsed = 0
    local duration = 0.4
    local flashCount = 3
    local shakeAmplitude = 0.08
    local flashColor = Color(3.0, 3.0, 3.0)

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)
            local shakeT = 1.0 - t

            for _, a in ipairs(anims) do
                local c = a.character
                if c.node then
                    -- 震颤
                    local sx = (math.random() - 0.5) * 2 * shakeAmplitude * shakeT
                    local sz = (math.random() - 0.5) * 2 * shakeAmplitude * shakeT
                    c.node.position = Vector3(a.origPos.x + sx, a.origPos.y, a.origPos.z + sz)
                    -- 缩放脉冲
                    local flashPhase = math.sin(t * math.pi * flashCount)
                    local scaleMult = 1.0 + flashPhase * 0.1 * shakeT
                    c.node.scale = Vector3(a.origScale.x * scaleMult, a.origScale.y * scaleMult, a.origScale.z * scaleMult)
                    -- 闪白
                    local flashIntensity = math.max(0, math.sin(t * math.pi)) * (1.0 - t)
                    for _, info in ipairs(a.matInfos) do
                        if flashIntensity > 0.01 then
                            local er = flashColor.r * flashIntensity
                            local eg = flashColor.g * flashIntensity
                            local eb = flashColor.b * flashIntensity
                            info.mat:SetShaderParameter("MatEmissiveColor", Variant(Color(er, eg, eb)))
                        else
                            info.mat:SetShaderParameter("MatEmissiveColor", info.origEmissive)
                        end
                    end
                end
            end

            if t >= 1.0 then
                -- 恢复所有角色
                for _, a in ipairs(anims) do
                    if a.character.node then
                        a.character.node.position = a.origPos
                        a.character.node.scale = a.origScale
                        for _, info in ipairs(a.matInfos) do
                            info.mat:SetShaderParameter("MatEmissiveColor", info.origEmissive)
                        end
                    end
                end
                return true
            end
            return false
        end,
        onComplete = onAllComplete,
    })
end

-- ============================================================================
-- 动画: 死亡 (下沉 + 缩小 + 淡出)
-- ============================================================================

---死亡动画: 下沉+缩小
---@param character table
---@param onComplete fun()|nil
function VFX.AnimateDeath(character, onComplete)
    if not character.node then
        if onComplete then onComplete() end
        return
    end

    local origPos = character.node.position
    local origScale = character.node.scale
    local elapsed = 0
    local duration = 0.8

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)

            -- 下沉
            local sinkY = origPos.y - t * 1.5
            character.node.position = Vector3(origPos.x, sinkY, origPos.z)

            -- 缩小
            local s = 1.0 - t * 0.6
            character.node.scale = Vector3(origScale.x * s, origScale.y * s, origScale.z * s)

            if t >= 1.0 then
                -- 最终隐藏到地下
                character.node.position = Vector3(origPos.x, -10, origPos.z)
                character.node.scale = origScale
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 法术特效闪光 (范围效果暗示)
-- ============================================================================

---在目标位置闪一下彩色光环
---@param targetPos Vector3
---@param r number
---@param g number
---@param b number
---@param onComplete fun()|nil
function VFX.AnimateSpellFlash(targetPos, r, g, b, onComplete)
    local flashNode = VFX.scene:CreateChild("SpellFlash")
    flashNode.position = Vector3(targetPos.x, 0.1, targetPos.z)
    flashNode.scale = Vector3(0.1, 0.05, 0.1)

    local model = flashNode:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
    local mat = CreateMat(r, g, b, 0.7, 0.0, 0.3)
    mat:SetShaderParameter("MatEmissiveColor", Variant(Color(r * 0.8, g * 0.8, b * 0.8)))
    model:SetMaterial(mat)

    table.insert(VFX.tempNodes, flashNode)

    local elapsed = 0
    local duration = 0.5

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)

            -- 扩散
            local scale = 0.1 + t * 1.2
            flashNode.scale = Vector3(scale, 0.05, scale)

            -- 淡出 (通过 y 下沉模拟)
            if t > 0.5 then
                local fadeT = (t - 0.5) / 0.5
                flashNode.position = Vector3(targetPos.x, 0.1 - fadeT * 0.2, targetPos.z)
            end

            if t >= 1.0 then
                flashNode:Remove()
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 法术反制光束 (紫色弧线射向施法者)
-- ============================================================================

---法术反制光束: 从反制者射向施法者的紫色能量流
---@param counterer table 反制者
---@param caster table 被反制的施法者
---@param success boolean 反制是否成功
---@param onComplete fun()|nil
function VFX.AnimateCounterspell(counterer, caster, success, onComplete)
    if not counterer.node or not caster.node then
        if onComplete then onComplete() end
        return
    end

    local startPos = counterer.node.position + Vector3(0, 1.0, 0)
    local endPos = caster.node.position + Vector3(0, 0.8, 0)

    -- 颜色: 成功=亮紫, 失败=暗红
    local cr, cg, cb
    if success then
        cr, cg, cb = 0.7, 0.2, 1.0
    else
        cr, cg, cb = 0.8, 0.15, 0.15
    end

    -- 主光束球
    local beamNode = VFX.scene:CreateChild("CounterBeam")
    beamNode.position = startPos
    beamNode.scale = Vector3(0.12, 0.12, 0.12)
    local model = beamNode:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
    local mat = CreateMat(cr, cg, cb, 0.9, 0.0, 0.1)
    mat:SetShaderParameter("MatEmissiveColor", Variant(Color(cr * 0.6, cg * 0.6, cb * 0.6)))
    model:SetMaterial(mat)
    table.insert(VFX.tempNodes, beamNode)

    local elapsed = 0
    local flyDuration = 0.3
    local flashDuration = 0.4
    local phase = 1  -- 1=飞行, 2=命中闪光

    -- 命中闪光节点 (延迟创建)
    local flashNode = nil

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            if phase == 1 then
                local t = math.min(1.0, elapsed / flyDuration)
                local x = Lerp(startPos.x, endPos.x, t)
                local z = Lerp(startPos.z, endPos.z, t)
                local yBase = Lerp(startPos.y, endPos.y, t)
                -- 弧线偏移
                local arc = math.sin(t * math.pi) * 0.5
                beamNode.position = Vector3(x, yBase + arc, z)

                -- 缩放脉冲
                local pulse = 0.12 + math.sin(t * math.pi * 4) * 0.03
                beamNode.scale = Vector3(pulse, pulse, pulse)

                if t >= 1.0 then
                    beamNode:Remove()
                    phase = 2
                    elapsed = 0

                    -- 命中爆发
                    if success then
                        flashNode = VFX.scene:CreateChild("CounterFlash")
                        flashNode.position = Vector3(endPos.x, 0.1, endPos.z)
                        flashNode.scale = Vector3(0.2, 0.05, 0.2)
                        local fModel = flashNode:CreateComponent("StaticModel")
                        fModel:SetModel(cache:GetResource("Model", "Models/Cylinder.mdl"))
                        local fMat = CreateMat(cr, cg, cb, 0.8, 0.0, 0.2)
                        fMat:SetShaderParameter("MatEmissiveColor", Variant(Color(cr, cg, cb)))
                        fModel:SetMaterial(fMat)
                        table.insert(VFX.tempNodes, flashNode)
                    end
                end
            elseif phase == 2 then
                local t = math.min(1.0, elapsed / flashDuration)
                if flashNode then
                    local s = 0.2 + t * 1.0
                    flashNode.scale = Vector3(s, 0.05 * (1 - t), s)
                end
                if t >= 1.0 then
                    if flashNode then flashNode:Remove() end
                    return true
                end
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 护盾闪光 (增益效果应用时的金色脉冲)
-- ============================================================================

---护盾/增益应用闪光: 角色周围扩散的金色光环
---@param character table
---@param r number|nil 颜色R (默认金色)
---@param g number|nil
---@param b number|nil
---@param onComplete fun()|nil
function VFX.AnimateShieldFlash(character, r, g, b, onComplete)
    if not character.node then
        if onComplete then onComplete() end
        return
    end

    r = r or 0.9
    g = g or 0.75
    b = b or 0.2

    local charPos = character.node.position
    local ringNode = VFX.scene:CreateChild("ShieldRing")
    ringNode.position = Vector3(charPos.x, 0.05, charPos.z)
    ringNode.scale = Vector3(0.1, 0.02, 0.1)

    local model = ringNode:CreateComponent("StaticModel")
    model:SetModel(cache:GetResource("Model", "Models/Torus.mdl"))
    local mat = CreateMat(r, g, b, 0.8, 0.0, 0.2)
    mat:SetShaderParameter("MatEmissiveColor", Variant(Color(r * 0.5, g * 0.5, b * 0.5)))
    model:SetMaterial(mat)
    table.insert(VFX.tempNodes, ringNode)

    local elapsed = 0
    local duration = 0.6

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)

            -- 扩散上升
            local s = 0.1 + t * 0.8
            local y = 0.05 + t * 1.2
            ringNode.scale = Vector3(s, 0.02, s)
            ringNode.position = Vector3(charPos.x, y, charPos.z)

            -- 淡出 (缩小 y)
            if t > 0.6 then
                local fadeT = (t - 0.6) / 0.4
                ringNode.scale = Vector3(s, 0.02 * (1 - fadeT), s)
            end

            if t >= 1.0 then
                ringNode:Remove()
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 动画: 专注中断 (红色碎裂脉冲)
-- ============================================================================

---专注中断视觉效果: 从角色头顶爆裂出红色碎片环
---@param character table
---@param onComplete fun()|nil
function VFX.AnimateConcentrationBreak(character, onComplete)
    if not character.node then
        if onComplete then onComplete() end
        return
    end

    local charPos = character.node.position

    -- 创建多个碎片球
    local fragments = {}
    local fragCount = 6
    for i = 1, fragCount do
        local fragNode = VFX.scene:CreateChild("ConcFrag" .. i)
        fragNode.position = Vector3(charPos.x, charPos.y + 1.3, charPos.z)
        fragNode.scale = Vector3(0.06, 0.06, 0.06)

        local m = fragNode:CreateComponent("StaticModel")
        m:SetModel(cache:GetResource("Model", "Models/Sphere.mdl"))
        local fragMat = CreateMat(1.0, 0.2, 0.1, 0.9, 0.0, 0.2)
        fragMat:SetShaderParameter("MatEmissiveColor", Variant(Color(0.8, 0.1, 0.05)))
        m:SetMaterial(fragMat)

        local angle = (i - 1) * (2 * math.pi / fragCount)
        table.insert(fragments, {
            node = fragNode,
            dirX = math.cos(angle),
            dirZ = math.sin(angle),
        })
        table.insert(VFX.tempNodes, fragNode)
    end

    local elapsed = 0
    local duration = 0.5

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)

            for _, frag in ipairs(fragments) do
                local spread = t * 1.2
                local y = charPos.y + 1.3 + t * 0.5 - t * t * 1.5  -- 抛物线下落
                local s = 0.06 * (1 - t * 0.7)
                frag.node.position = Vector3(
                    charPos.x + frag.dirX * spread,
                    y,
                    charPos.z + frag.dirZ * spread)
                frag.node.scale = Vector3(s, s, s)
            end

            if t >= 1.0 then
                for _, frag in ipairs(fragments) do
                    frag.node:Remove()
                end
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

-- ============================================================================
-- 隐身/以太化 透明效果
-- ============================================================================

local ALPHA_TECHNIQUE = cache:GetResource("Technique", "Techniques/PBR/PBRNoTextureAlpha.xml")

---设置角色模型透明度 (用于隐身术/以太化)
---@param character table 角色数据 (需要有 .node)
---@param alpha number 透明度 0.0=完全透明 ~ 1.0=完全不透明
function VFX.SetCharacterAlpha(character, alpha)
    if not character.node then return end

    -- 首次调用时保存原始材质信息
    if not character._origMaterials then
        character._origMaterials = {}
        local matInfos = CollectMaterials(character.node)
        for _, info in ipairs(matInfos) do
            local origTech = info.mat:GetTechnique(0)
            table.insert(character._origMaterials, {
                model = info.model,
                index = info.index,
                mat = info.mat,
                origTechnique = origTech,
            })
        end
    end

    if alpha < 0.99 then
        -- 设为半透明: 蓝白色调表示幽灵/隐身
        for _, info in ipairs(character._origMaterials) do
            info.mat:SetTechnique(0, ALPHA_TECHNIQUE)
            info.mat:SetShaderParameter("MatDiffColor", Variant(Color(0.6, 0.7, 0.9, alpha)))
        end
    else
        -- 恢复不透明
        for _, info in ipairs(character._origMaterials) do
            if info.origTechnique then
                info.mat:SetTechnique(0, info.origTechnique)
            end
            info.mat:SetShaderParameter("MatDiffColor", Variant(Color(1, 1, 1, 1)))
        end
        character._origMaterials = nil
    end
end

---播放渐变透明动画 (淡入/淡出)
---@param character table
---@param targetAlpha number 目标透明度
---@param duration number|nil 动画时长 (默认 0.5s)
---@param onComplete fun()|nil
function VFX.AnimateFade(character, targetAlpha, duration, onComplete)
    if not character.node then
        if onComplete then onComplete() end
        return
    end
    duration = duration or 0.5
    local startAlpha = character._currentAlpha or 1.0
    local elapsed = 0

    VFX.Enqueue({
        update = function(dt)
            elapsed = elapsed + dt
            local t = math.min(1.0, elapsed / duration)
            local curAlpha = startAlpha + (targetAlpha - startAlpha) * t
            VFX.SetCharacterAlpha(character, curAlpha)
            character._currentAlpha = curAlpha
            if t >= 1.0 then
                return true
            end
            return false
        end,
        onComplete = onComplete,
    })
end

return VFX
