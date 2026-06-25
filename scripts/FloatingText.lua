-- ============================================================================
-- FloatingText.lua — 头顶漂字系统 (NanoVG 渲染)
-- 技能名称、伤害数字等 3D 位置投影到屏幕后用 NanoVG 绘制
-- ============================================================================

---@diagnostic disable: undefined-global

local DamageTypes = require("battle.data.damage_types")

local FT = {}

---@class FloatingTextEntry
---@field worldX number 世界坐标X
---@field worldY number 世界坐标Y (会上升)
---@field worldZ number 世界坐标Z
---@field text string 显示文本
---@field r number 颜色R (0-255)
---@field g number 颜色G
---@field b number 颜色B
---@field fontSize number 字体大小
---@field elapsed number 已经过时间
---@field duration number 总持续时间
---@field delay number 延迟显示时间
---@field riseSpeed number 上升速度 (米/秒)
---@field outline boolean 是否描边

---@type FloatingTextEntry[]
FT.entries = {}

---@type Camera
FT.camera = nil

-- 独立的 NanoVG 上下文 (不依赖全局 vg)
local nvgCtx_ = nil

-- ============================================================================
-- 初始化
-- ============================================================================

---@param camera Camera
function FT.Init(camera)
    FT.camera = camera
    FT.entries = {}

    -- 创建独立 NanoVG 上下文
    nvgCtx_ = nvgCreate(1)
    nvgCreateFont(nvgCtx_, "ftSans", "Fonts/MiSans-Regular.ttf")

    -- 订阅 NanoVG 渲染事件 (绑定到自己的上下文)
    SubscribeToEvent(nvgCtx_, "NanoVGRender", "HandleFloatingTextRender")
end

-- ============================================================================
-- 添加漂字
-- ============================================================================

---添加技能名称漂字 (施法者头顶)
---@param character table 角色表 (需要 .node 字段)
---@param text string 显示文本
---@param r number|nil 颜色R (0-255), 默认金色
---@param g number|nil
---@param b number|nil
function FT.ShowSkillName(character, text, r, g, b)
    if not character or not character.node then return end
    local pos = character.node.position
    table.insert(FT.entries, {
        worldX = pos.x,
        worldY = 2.0,
        worldZ = pos.z,
        text = text,
        r = r or 255, g = g or 220, b = b or 80,
        fontSize = 16,
        elapsed = 0,
        duration = 1.8,
        delay = 0,
        riseSpeed = 0.4,
        outline = true,
    })
end

---添加伤害数字漂字 (目标头顶, 支持多段错开)
---@param character table 角色表
---@param damage number 伤害值
---@param index number|nil 多段伤害的序号 (从0开始, 用于错开)
---@param damageType string|nil 伤害类型 (用于颜色)
---@param isCritical boolean|nil 是否暴击 (放大+金色)
function FT.ShowDamage(character, damage, index, damageType, isCritical)
    if not character or not character.node then return end
    local pos = character.node.position
    index = index or 0

    -- 根据伤害类型选颜色 (使用共享 DamageTypes 模块，支持英文和中文 key)
    local r, g, b = DamageTypes.getColor(damageType)

    -- 暴击: 金色 + 放大字号
    local fontSize = 20
    if isCritical then
        r, g, b = 255, 215, 0  -- 金色
        fontSize = 28
    end

    -- 多段伤害: 水平和时间错开
    local xOffset = (index % 3 - 1) * 0.3  -- -0.3, 0, 0.3
    local delayTime = index * 0.15

    table.insert(FT.entries, {
        worldX = pos.x + xOffset,
        worldY = 1.7,
        worldZ = pos.z,
        text = isCritical and ("!" .. damage .. "!") or ("-" .. damage),
        r = r, g = g, b = b,
        fontSize = fontSize,
        elapsed = 0,
        duration = isCritical and 1.5 or 1.2,
        delay = delayTime,
        riseSpeed = 0.6,
        outline = true,
    })
end

---添加治疗数字漂字
---@param character table
---@param amount number
function FT.ShowHeal(character, amount)
    if not character or not character.node then return end
    local pos = character.node.position
    table.insert(FT.entries, {
        worldX = pos.x,
        worldY = 1.7,
        worldZ = pos.z,
        text = "+" .. amount,
        r = 80, g = 255, b = 80,
        fontSize = 20,
        elapsed = 0,
        duration = 1.2,
        delay = 0,
        riseSpeed = 0.6,
        outline = true,
    })
end

---添加未命中漂字 (目标头顶, 与伤害数字同级视觉效果)
---@param character table
function FT.ShowMiss(character)
    if not character or not character.node then return end
    local pos = character.node.position
    table.insert(FT.entries, {
        worldX = pos.x,
        worldY = 1.7,
        worldZ = pos.z,
        text = "MISS",
        r = 200, g = 200, b = 200,
        fontSize = 20,
        elapsed = 0,
        duration = 1.2,
        delay = 0,
        riseSpeed = 0.6,
        outline = true,
    })
end

---添加状态文字漂字 (如 "被反制!")
---@param character table
---@param text string
---@param r number|nil
---@param g number|nil
---@param b number|nil
function FT.ShowStatus(character, text, r, g, b)
    if not character or not character.node then return end
    local pos = character.node.position
    table.insert(FT.entries, {
        worldX = pos.x,
        worldY = 2.0,
        worldZ = pos.z,
        text = text,
        r = r or 200, g = g or 200, b = b or 255,
        fontSize = 14,
        elapsed = 0,
        duration = 1.5,
        delay = 0,
        riseSpeed = 0.3,
        outline = true,
    })
end

-- ============================================================================
-- 更新 (每帧调用, 推进时间)
-- ============================================================================

function FT.Update(dt)
    local i = 1
    while i <= #FT.entries do
        local e = FT.entries[i]
        e.elapsed = e.elapsed + dt
        if e.elapsed - e.delay >= e.duration then
            table.remove(FT.entries, i)
        else
            -- 延迟结束后开始上升
            if e.elapsed > e.delay then
                e.worldY = e.worldY + e.riseSpeed * dt
            end
            i = i + 1
        end
    end
end

-- ============================================================================
-- NanoVG 渲染 (全局事件回调)
-- ============================================================================

function HandleFloatingTextRender(eventType, eventData)
    if #FT.entries == 0 then return end
    if not FT.camera then return end
    if not nvgCtx_ then return end

    local physW = graphics.width
    local physH = graphics.height
    local dpr = graphics:GetDPR()
    local logW = physW / dpr
    local logH = physH / dpr

    nvgBeginFrame(nvgCtx_, logW, logH, dpr)

    nvgFontFace(nvgCtx_, "ftSans")
    nvgTextAlign(nvgCtx_, NVG_ALIGN_CENTER + NVG_ALIGN_MIDDLE)

    for _, e in ipairs(FT.entries) do
        -- 延迟期间不显示
        local activeTime = e.elapsed - e.delay
        if activeTime < 0 then goto continue end

        -- 计算淡出: 前70%不透明, 后30%渐隐
        local t = activeTime / e.duration
        local alpha = 1.0
        if t > 0.7 then
            alpha = 1.0 - (t - 0.7) / 0.3
        end
        if alpha <= 0 then goto continue end

        -- 3D 世界坐标 → 屏幕坐标 (Camera:WorldToScreenPoint 返回 Vector2, 归一化 0~1)
        local worldPos = Vector3(e.worldX, e.worldY, e.worldZ)
        local screenPos = FT.camera:WorldToScreenPoint(worldPos)

        -- nil 保护 + 超出屏幕范围则跳过
        if not screenPos then goto continue end
        local sx = screenPos.x * logW
        local sy = screenPos.y * logH
        if sx < -100 or sx > logW + 100 or sy < -100 or sy > logH + 100 then goto continue end

        -- 弹出缩放效果: 前10%放大弹出
        local scale = 1.0
        if t < 0.1 then
            scale = 1.0 + (1.0 - t / 0.1) * 0.3  -- 1.3 → 1.0
        end

        local fontSize = e.fontSize * scale
        nvgFontSize(nvgCtx_, fontSize)

        -- 描边 (黑色轮廓)
        if e.outline then
            nvgFillColor(nvgCtx_, nvgRGBA(0, 0, 0, math.floor(alpha * 200)))
            local offsets = {{-1,-1},{1,-1},{-1,1},{1,1},{0,-1.5},{0,1.5}}
            for _, off in ipairs(offsets) do
                nvgText(nvgCtx_, sx + off[1], sy + off[2], e.text)
            end
        end

        -- 正文
        nvgFillColor(nvgCtx_, nvgRGBA(e.r, e.g, e.b, math.floor(alpha * 255)))
        nvgText(nvgCtx_, sx, sy, e.text)

        ::continue::
    end

    nvgEndFrame(nvgCtx_)
end

return FT
