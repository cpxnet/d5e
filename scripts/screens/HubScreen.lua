-- ============================================================================
-- HubScreen.lua — Main Menu (5th Edition Revised Desktop Simulator)
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")

local HubScreen = {}

-- ============================================================================
-- Color palette — parchment / medieval theme
-- ============================================================================
local C = {
    SUBTITLE   = {90, 55, 30, 230},       -- warm brown for subtitle
    BTN_BG     = {55, 30, 15, 220},       -- dark wood button background
    BTN_HOVER  = {75, 45, 20, 230},       -- hover state
    BTN_PRESS  = {40, 20, 10, 240},       -- pressed state
    BTN_BORDER = {120, 80, 40, 255},      -- gold-brown border
    BTN_TEXT   = {235, 210, 165, 255},    -- parchment-gold text
    OVERLAY    = {0, 0, 0, 60},           -- subtle dark overlay for contrast
}

-- ============================================================================
-- Menu button: Panel + Label to support fontFamily
-- ============================================================================
local function createMenuButton(label, callback)
    return UI.Panel {
        width = 300,
        height = 50,
        backgroundColor = C.BTN_BG,
        hoverBackgroundColor = C.BTN_HOVER,
        pressedBackgroundColor = C.BTN_PRESS,
        borderWidth = 2,
        borderColor = C.BTN_BORDER,
        borderRadius = 4,
        justifyContent = "center",
        alignItems = "center",
        cursor = "pointer",
        onClick = function(self)
            if callback then callback() end
        end,
        children = {
            UI.Label {
                text = label,
                fontFamily = "fantasy",
                fontSize = 20,
                fontColor = C.BTN_TEXT,
                pointerEvents = "none",
            },
        },
    }
end

-- ============================================================================
-- Lifecycle
-- ============================================================================

function HubScreen.Init(params)
    SM.restoreBackgroundViewport()

    local root = UI.Panel {
        width = "100%",
        height = "100%",
        children = {
            -- Background: parchment.jpg, cover entire screen (height priority)
            UI.Panel {
                position = "absolute",
                width = "100%",
                height = "100%",
                backgroundImage = "image/parchment.jpg",
                backgroundFit = "cover",
            },

            -- Semi-transparent overlay for better text contrast
            UI.Panel {
                position = "absolute",
                width = "100%",
                height = "100%",
                backgroundColor = C.OVERLAY,
            },

            -- Content layer (centered vertically)
            UI.Panel {
                width = "100%",
                height = "100%",
                justifyContent = "center",
                alignItems = "center",
                children = {
                    -- Logo
                    UI.Panel {
                        width = 700,
                        height = 440,
                        backgroundImage = "image/dnd-logo2.png",
                        backgroundFit = "contain",
                        marginBottom = 0,
                    },

                    -- Subtitle (tight to logo, no gap)
                    UI.Label {
                        text = "5th Edition Revised Tabletop Simulator",
                        fontSize = 16,
                        fontFamily = "fantasy",
                        fontColor = C.SUBTITLE,
                        marginTop = -108,
                        marginBottom = 22,
                    },

                    -- Menu buttons
                    UI.Panel {
                        alignItems = "center",
                        gap = 14,
                        children = {
                            createMenuButton("Characters", function()
                                SM.switchTo("CharLibrary")
                            end),
                            createMenuButton("Encounters", function()
                                SM.switchTo("BattleSelect")
                            end),
                            createMenuButton("Level Editor", function()
                                SM.switchTo("LevelEditor")
                            end),
                        },
                    },
                },
            },
        },
    }

    UI.SetRoot(root, true)
    print("[HubScreen] Main menu loaded")
end

function HubScreen.Shutdown()
    print("[HubScreen] Main menu unloaded")
end

return HubScreen
