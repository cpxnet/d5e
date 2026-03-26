-- ============================================================================
-- HubScreen.lua — 主界面
-- 关联文档: docs/2.designer/06_主界面.md
-- 功能: Logo + 副标题 + 三个核心入口按钮（角色编辑/选择遭遇/关卡编辑）
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local Theme = require("screens.Theme")

local C = Theme.C
local HubScreen = {}

-- ============================================================================
-- 生命周期
-- ============================================================================

function HubScreen.Init(params)
    SM.restoreBackgroundViewport()

    -- 关联文档: 06_主界面.md §4.3.1 背景 — 暗色 + 氛围装饰
    local root = UI.Panel {
        width = "100%",
        height = "100%",
        backgroundColor = C.BG_DARK,
        justifyContent = "center",
        alignItems = "center",
        children = {
            -- 氛围层：中央微弱径向光晕
            UI.Panel {
                position = "absolute",
                width = "100%",
                height = "100%",
                justifyContent = "center",
                alignItems = "center",
                children = {
                    UI.Panel {
                        width = 500,
                        height = 500,
                        borderRadius = 250,
                        backgroundColor = {40, 30, 55, 80},
                    },
                },
            },

            -- 内容层（居中纵向）
            UI.Panel {
                alignItems = "center",
                children = {
                    -- 关联文档: 06_主界面.md §4.3.2 Logo
                    -- 原始图片尺寸 1600×1006，按原像素大小显示
                    UI.Panel {
                        width = 800,
                        height = 503,
                        backgroundImage = "image/dnd-logo2.png",
                        backgroundFit = "contain",
                        marginBottom = 12,
                    },

                    -- 关联文档: 06_主界面.md §4.3.3 副标题
                    UI.Label {
                        text = "DnD5R 桌游模拟demo",
                        fontSize = 13,
                        fontColor = C.TEXT_DIM,
                        marginBottom = 48,
                    },

                    -- 关联文档: 06_主界面.md §4.3.4 功能按钮组
                    UI.Panel {
                        alignItems = "center",
                        gap = 16,
                        children = {
                            UI.Button {
                                text = "角色编辑",
                                variant = "primary",
                                width = 260,
                                height = 48,
                                fontSize = 16,
                                onClick = function(self)
                                    SM.switchTo("CharLibrary")
                                end,
                            },
                            UI.Button {
                                text = "选择遭遇",
                                variant = "primary",
                                width = 260,
                                height = 48,
                                fontSize = 16,
                                onClick = function(self)
                                    SM.switchTo("BattleSelect")
                                end,
                            },
                            UI.Button {
                                text = "关卡编辑",
                                variant = "primary",
                                width = 260,
                                height = 48,
                                fontSize = 16,
                                onClick = function(self)
                                    SM.switchTo("LevelEditor")
                                end,
                            },
                        },
                    },
                },
            },
        },
    }

    UI.SetRoot(root, true)
    print("[HubScreen] 主界面已加载")
end

function HubScreen.Shutdown()
    print("[HubScreen] 主界面已卸载")
end

return HubScreen
