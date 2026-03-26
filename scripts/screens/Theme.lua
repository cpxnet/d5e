-- ============================================================================
-- Theme.lua — 公共 UI 主题模块
-- 统一色板 + 通用导航栏组件
-- 关联文档: docs/2.designer/06_主界面.md §4.3.1 背景
-- ============================================================================

local UI = require("urhox-libs/UI")

local Theme = {}

-- BG3 暗色主题色板
Theme.C = {
    BG_DARK    = {18, 14, 22, 255},       -- 最深背景
    BG_MID     = {30, 25, 38, 240},       -- 中层背景（卡片、导航栏）
    BG_LIGHT   = {45, 38, 55, 220},       -- 浅层背景
    BORDER     = {65, 55, 80, 200},       -- 边框
    GOLD       = {220, 185, 100, 255},    -- 金色高亮（标题、选中）
    TEXT       = {230, 225, 215, 255},    -- 正文文本
    TEXT_DIM   = {160, 155, 145, 200},    -- 次要文本
    ACCENT     = {80, 140, 220, 255},     -- 强调色
    SLOT_EMPTY = {40, 35, 50, 200},       -- 空槽位背景
    SLOT_FILL  = {50, 45, 65, 240},       -- 已选槽位背景
    DANGER     = {180, 60, 60, 255},      -- 危险/移除
}

--- 构建通用顶部状态条
-- 关联文档: docs/2.designer/07_选择遭遇.md §5.3.1
-- 关联文档: docs/2.designer/08_队伍选择.md §5.3.1
---@param title string 标题文字（右对齐）
---@param backTarget string ScreenManager 画面名
---@return table UI Panel 节点
function Theme.TopBar(title, backTarget)
    local SM = require("screens.ScreenManager")
    local C = Theme.C

    return UI.Panel {
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "space-between",
        padding = 12,
        paddingLeft = 20,
        paddingRight = 20,
        backgroundColor = C.BG_MID,
        borderBottomWidth = 1,
        borderColor = C.BORDER,
        children = {
            UI.Button {
                text = "返回",
                variant = "secondary",
                height = 32,
                fontSize = 13,
                onClick = function(self)
                    SM.switchTo(backTarget)
                end,
            },
            UI.Label {
                text = title,
                fontSize = 20,
                fontColor = C.GOLD,
            },
        },
    }
end

return Theme
