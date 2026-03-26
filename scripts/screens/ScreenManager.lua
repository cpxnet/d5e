-- ============================================================================
-- ScreenManager.lua — 画面生命周期管理器
-- 负责画面注册、切换、事件转发
-- ============================================================================

local ScreenManager = {}

---@type table<string, table>
local screens_ = {}

---@type table|nil
local currentScreen_ = nil

---@type string|nil
local currentScreenName_ = nil

-- 背景场景 (非战斗画面的黑色背景)
---@type Scene|nil
ScreenManager.bgScene = nil
---@type Camera|nil
ScreenManager.bgCamera = nil

-- ============================================================================
-- 画面注册与切换
-- ============================================================================

--- 注册一个画面模块
--- 每个 screen 模块需导出: Init(params), Shutdown(), 可选 Update(dt), OnMouseUp(eventType, eventData)
---@param name string
---@param screen table
function ScreenManager.register(name, screen)
    screens_[name] = screen
end

--- 切换到指定画面
---@param name string|nil 目标画面名，nil 仅关闭当前画面
---@param params table|nil 传递给 Init 的参数
function ScreenManager.switchTo(name, params)
    -- 关闭当前画面
    if currentScreen_ then
        if currentScreen_.Shutdown then
            currentScreen_.Shutdown()
        end
        currentScreen_ = nil
        currentScreenName_ = nil
    end

    -- 打开新画面
    if name and screens_[name] then
        currentScreen_ = screens_[name]
        currentScreenName_ = name
        if currentScreen_.Init then
            currentScreen_.Init(params)
        end
        print(string.format("[ScreenManager] 切换到: %s", name))
    elseif name then
        print(string.format("[ScreenManager] 错误: 未注册的画面 '%s'", name))
    end
end

-- ============================================================================
-- 事件转发
-- ============================================================================

--- 每帧更新，转发给当前画面
---@param dt number
function ScreenManager.update(dt)
    if currentScreen_ and currentScreen_.Update then
        currentScreen_.Update(dt)
    end
end

--- 鼠标抬起事件转发
---@param eventType string
---@param eventData MouseButtonUpEventData
function ScreenManager.onMouseUp(eventType, eventData)
    if currentScreen_ and currentScreen_.OnMouseUp then
        currentScreen_.OnMouseUp(eventType, eventData)
    end
end

-- ============================================================================
-- 辅助
-- ============================================================================

--- 恢复背景视口 (非战斗画面使用)
function ScreenManager.restoreBackgroundViewport()
    if ScreenManager.bgScene and ScreenManager.bgCamera then
        local viewport = Viewport:new(ScreenManager.bgScene, ScreenManager.bgCamera)
        renderer:SetViewport(0, viewport)
        renderer.hdrRendering = true
    end
end

--- 获取当前画面名
---@return string|nil
function ScreenManager.getCurrentName()
    return currentScreenName_
end

return ScreenManager
