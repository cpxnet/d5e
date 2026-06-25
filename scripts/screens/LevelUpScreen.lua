-- ============================================================================
-- LevelUpScreen.lua — 升级向导界面
-- 根据 BCC.getLevelUpSteps() 动态生成步骤，引导玩家完成升级
-- ============================================================================

local UI = require("urhox-libs/UI")
local SM = require("screens.ScreenManager")
local BCC = require("charbuilder.BuildCharacterComp")
local SaveManager = require("charbuilder.SaveManager")
local Classes = require("charbuilder.data.classes")
local Species = require("charbuilder.data.species")
local AbilityMethods = require("charbuilder.data.ability_methods")
local Feats = require("charbuilder.data.feats")
local SpellsBuilder = require("charbuilder.data.spells_builder")

local LevelUpScreen = {}

-- BG3 暗色主题色
local C = {
    BG_DARK    = {18, 14, 22, 255},
    BG_MID     = {30, 25, 38, 240},
    BG_LIGHT   = {45, 38, 55, 220},
    BORDER     = {65, 55, 80, 200},
    GOLD       = {220, 185, 100, 255},
    TEXT       = {230, 225, 215, 255},
    TEXT_DIM   = {160, 155, 145, 200},
    ACCENT     = {80, 140, 220, 255},
    DANGER     = {200, 60, 60, 255},
    SUCCESS    = {80, 180, 80, 255},
    SELECTED   = {60, 50, 90, 255},
}

local ABILITY_NAMES = {"STR","DEX","CON","INT","WIS","CHA"}
local ABILITY_SHORT_CN = {"力量","敏捷","体质","智力","感知","魅力"}

-- ── Module state ──
---@type table|nil BCC instance (working copy)
local char_ = nil
---@type string character id for saving
local charId_ = nil
---@type string class being upgraded
local classId_ = nil
---@type number new class level after upgrade
local newClassLevel_ = nil
---@type boolean is this a multiclass first entry
local isNewClass_ = false
---@type table[] dynamic steps from getLevelUpSteps
local steps_ = {}
---@type number current step index (1-based)
local currentStep_ = 1
---@type table upgrade choices being accumulated
local choices_ = {}

-- UI refs
local root_ = nil
local stepContainer_ = nil
local sidebarContainer_ = nil
local detailContainer_ = nil

-- Snapshot of pre-upgrade state for comparison display
local preHP_ = 0
local preLevel_ = 0

--- 当前步骤中的 ScrollView 引用（用于保存/恢复滚动位置）
---@type table|nil
local stepScrollView_ = nil

-- Batch B: step-specific UI state
local asiMode_ = "asi"          -- "asi" or "feat"
local asiAlloc_ = {0,0,0,0,0,0} -- ASI point allocation per ability index
local selectedFeatId_ = nil      -- selected feat id in feat mode

-- Spell learning state (wizard spellbook)
local newSpellPicks_ = {}        -- spell IDs picked during this level-up (for spellbook)
local featAbilityChoice_ = nil   -- ability chosen for feats with choice bonus

-- ============================================================================
-- Forward declarations
-- ============================================================================
local RebuildAll, RebuildStep
--- @type fun() 只刷新侧栏和详情面板
local RefreshPanels
--- @type fun() 同步选中专长到角色数据
local syncFeatToChar

--- 高亮样式常量（单选卡片）
local CARD_SELECTED = {
    backgroundColor = C.SELECTED,
    borderWidth = 2,
    borderColor = C.GOLD,
}
local CARD_NORMAL = {
    backgroundColor = C.BG_LIGHT,
    borderWidth = 1,
    borderColor = C.BORDER,
}

-- ============================================================================
-- Sidebar — 角色信息面板 (只读 + 升级预览)
-- ============================================================================

local function BuildSidebar()
    local comp = char_.computed or {}
    local abilities = comp.abilities or {10,10,10,10,10,10}
    local mods = comp.abilityMods or {0,0,0,0,0,0}
    local classData = Classes.get(classId_)
    local className = classData and classData.name or classId_

    -- Level display
    local levelText
    if isNewClass_ then
        levelText = className .. " 新→1"
    else
        levelText = string.format("%s Lv.%d → Lv.%d", className, newClassLevel_ - 1, newClassLevel_)
    end

    -- Ability rows
    local abilityRows = {}
    for i = 1, 6 do
        local modStr = mods[i] >= 0 and ("+" .. mods[i]) or tostring(mods[i])
        abilityRows[#abilityRows + 1] = UI.Panel {
            flexDirection = "row", justifyContent = "space-between", width = "100%", paddingVertical = 2,
            children = {
                UI.Label { text = ABILITY_SHORT_CN[i], fontSize = 12, fontColor = C.TEXT_DIM },
                UI.Label { text = string.format("%d (%s)", abilities[i], modStr), fontSize = 12, fontColor = C.TEXT },
            },
        }
    end

    return UI.Panel {
        width = "100%", padding = 10,
        children = {
            -- 角色立绘占位
            UI.Panel {
                width = "100%", height = 60, backgroundColor = C.BG_LIGHT,
                borderRadius = 6, justifyContent = "center", alignItems = "center",
                marginBottom = 8,
                children = {
                    UI.Label { text = char_:getClassName(), fontSize = 16, fontColor = C.GOLD },
                },
            },
            -- 名称
            UI.Label {
                text = char_.name ~= "" and char_.name or "无名英雄",
                fontSize = 14, fontColor = C.TEXT, marginBottom = 4,
            },
            -- 升级变化高亮
            UI.Label { text = levelText, fontSize = 12, fontColor = C.SUCCESS, marginBottom = 4 },
            -- 物种·背景
            UI.Label {
                text = char_:getSpeciesName() .. "·" .. char_:getBackgroundName(),
                fontSize = 11, fontColor = C.TEXT_DIM, marginBottom = 8,
            },
            -- HP / AC
            UI.Panel {
                flexDirection = "row", gap = 8, marginBottom = 8,
                children = {
                    UI.Label {
                        text = string.format("生命值 %d", comp.hp or 0),
                        fontSize = 12, fontColor = C.SUCCESS,
                    },
                    UI.Label {
                        text = string.format("护甲 %d", comp.ac or 0),
                        fontSize = 12, fontColor = C.ACCENT,
                    },
                },
            },
            UI.Divider { spacing = 4, color = C.BORDER },
            -- 6维属性
            table.unpack(abilityRows),
        },
    }
end

-- ============================================================================
-- 步骤指示器 (顶部标签栏)
-- ============================================================================

local function BuildStepIndicator()
    local classData = Classes.get(classId_)
    local className = classData and classData.name or classId_
    local titleText
    if isNewClass_ then
        titleText = string.format("兼职 %s → 1", className)
    else
        titleText = string.format("升级 %s %d→%d", className, newClassLevel_ - 1, newClassLevel_)
    end

    local tabs = {}
    for i, step in ipairs(steps_) do
        -- Skip conditional steps that shouldn't show yet
        if step.conditional and step._hidden then goto continue end

        local isActive = i == currentStep_
        local isVisited = i < currentStep_
        local textColor = isActive and C.GOLD or (isVisited and C.TEXT or C.TEXT_DIM)
        local indicator = isActive and "●" or (isVisited and "●" or "○")
        local indicatorColor = isActive and C.GOLD or (isVisited and C.SUCCESS or C.TEXT_DIM)

        tabs[#tabs + 1] = UI.Panel {
            alignItems = "center", paddingHorizontal = 10, paddingVertical = 6,
            cursor = isVisited and "pointer" or "default",
            onClick = isVisited and function(self)
                currentStep_ = i
                RebuildAll()
            end or nil,
            children = {
                UI.Label { text = step.label, fontSize = 13, fontColor = textColor },
                UI.Label { text = indicator, fontSize = 8, fontColor = indicatorColor, marginTop = 2 },
            },
        }
        ::continue::
    end

    return UI.Panel {
        flexDirection = "row", alignItems = "center",
        width = "100%", paddingVertical = 4,
        backgroundColor = C.BG_MID, borderBottomWidth = 1, borderColor = C.BORDER,
        children = {
            -- Title on left
            UI.Label {
                text = titleText, fontSize = 14, fontColor = C.GOLD,
                marginLeft = 16, marginRight = 16,
            },
            -- Step tabs
            UI.Panel {
                flexDirection = "row", justifyContent = "center",
                flexGrow = 1, children = tabs,
            },
        },
    }
end

-- ============================================================================
-- 底部导航栏
-- ============================================================================

local function BuildBottomBar()
    local isFirstStep = currentStep_ == 1
    -- Find effective last step (skip hidden conditional steps at end)
    local effectiveLastStep = #steps_
    while effectiveLastStep > 0 and steps_[effectiveLastStep].conditional and steps_[effectiveLastStep]._hidden do
        effectiveLastStep = effectiveLastStep - 1
    end
    local isLastStep = currentStep_ >= effectiveLastStep

    return UI.Panel {
        flexDirection = "row", justifyContent = "space-between", alignItems = "center",
        padding = 10, paddingHorizontal = 20,
        backgroundColor = C.BG_MID, borderTopWidth = 1, borderColor = C.BORDER,
        children = {
            -- 上一步
            isFirstStep
                and UI.Panel { width = 100 }
                or UI.Button {
                    text = "< 上一步", variant = "secondary", height = 36, fontSize = 13, width = 100,
                    onClick = function(self)
                        currentStep_ = currentStep_ - 1
                        -- Skip hidden conditional steps
                        while currentStep_ >= 1 and steps_[currentStep_] and steps_[currentStep_].conditional and steps_[currentStep_]._hidden do
                            currentStep_ = currentStep_ - 1
                        end
                        if currentStep_ < 1 then currentStep_ = 1 end
                        RebuildAll()
                    end,
                },

            -- 下一步 / 完成升级
            isLastStep
                and UI.Button {
                    text = "完成升级", variant = "primary", height = 36, fontSize = 14, width = 140,
                    backgroundColor = C.SUCCESS,
                    onClick = function(self)
                        LevelUpScreen._finishLevelUp()
                    end,
                }
                or UI.Button {
                    text = "下一步 >", variant = "primary", height = 36, fontSize = 13, width = 100,
                    onClick = function(self)
                        currentStep_ = currentStep_ + 1
                        -- Skip hidden conditional steps
                        while currentStep_ <= #steps_ and steps_[currentStep_] and steps_[currentStep_].conditional and steps_[currentStep_]._hidden do
                            currentStep_ = currentStep_ + 1
                        end
                        if currentStep_ > #steps_ then currentStep_ = #steps_ end
                        RebuildAll()
                    end,
                },

            -- 取消
            UI.Button {
                text = "取消", variant = "secondary", height = 36, fontSize = 13, width = 80,
                onClick = function(self)
                    UI.Modal.Confirm({
                        title = "取消升级？",
                        message = "取消将放弃本次升级的所有选择。",
                        confirmText = "确定取消",
                        cancelText = "继续升级",
                        onConfirm = function()
                            SM.switchTo("CharLibrary")
                        end,
                    })
                end,
            },
        },
    }
end

-- ============================================================================
-- Step: 新特性总览 (features)
-- ============================================================================

local function BuildFeaturesStep()
    local features = char_:getNewFeatures(classId_, newClassLevel_)

    if #features == 0 then
        return UI.Panel {
            width = "100%", height = 200,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "本次升级没有新特性", fontSize = 16, fontColor = C.TEXT_DIM },
            },
        }
    end

    local cards = {}
    for _, feat in ipairs(features) do
        -- Icon based on source
        local icon = "◆"
        if feat.isProfBonus then icon = "📈"
        elseif feat.isSpellSlot then icon = "🔮"
        elseif feat.source == "subclass" then icon = "⚜"
        elseif feat.source == "class" then icon = "⚔"
        end

        cards[#cards + 1] = UI.Panel {
            width = "100%",
            backgroundColor = C.BG_LIGHT,
            borderRadius = 6, borderWidth = 1, borderColor = C.BORDER,
            padding = 14, marginBottom = 8,
            children = {
                UI.Panel {
                    flexDirection = "row", alignItems = "center", marginBottom = 6,
                    children = {
                        UI.Label { text = icon, fontSize = 18, marginRight = 8 },
                        UI.Label { text = feat.name, fontSize = 16, fontColor = C.GOLD },
                    },
                },
                UI.Label {
                    text = feat.description,
                    fontSize = 13, fontColor = C.TEXT, lineHeight = 1.5,
                },
            },
        }
    end

    return UI.ScrollView {
        width = "100%", height = "100%",
        children = {
            UI.Panel {
                width = "100%", padding = 8,
                children = {
                    UI.Label { text = "本次升级获得的新特性", fontSize = 18, fontColor = C.GOLD, marginBottom = 12 },
                    table.unpack(cards),
                },
            },
        },
    }
end

-- ============================================================================
-- Step: 生命值确认 (hp)
-- ============================================================================

local function BuildHPStep()
    local classData = Classes.get(classId_)
    if not classData then
        return UI.Label { text = "职业数据缺失", fontSize = 14, fontColor = C.DANGER }
    end

    local hitDice = classData.hitDice or 8
    local fixedVal = classData.hitDiceFixed or (math.floor(hitDice / 2) + 1)
    local comp = char_.computed or {}
    local conMod = comp.abilityMods and comp.abilityMods[3] or 0

    -- For multiclass first entry at level 1: NOT max (design doc 4.11)
    local isFirstLevel = (not isNewClass_) and (newClassLevel_ == 1)
    -- Actually: character's absolute first level uses max, but multiclass entry uses fixed
    local hpGain = fixedVal + conMod
    local method = "fixed"

    -- Store choice
    choices_.hpChoice = { method = method, value = fixedVal }

    -- Current HP (before applying upgrade)
    local currentHP = preHP_
    local newHP = currentHP + math.max(hpGain, 1)

    return UI.Panel {
        width = "100%", padding = 20,
        children = {
            UI.Label { text = "生命值增长", fontSize = 20, fontColor = C.GOLD, marginBottom = 16 },

            UI.Label {
                text = "计算公式：生命骰固定值 + 体质调整值",
                fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 20,
            },

            -- Calculation breakdown
            UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT,
                borderRadius = 8, borderWidth = 1, borderColor = C.BORDER,
                padding = 20, marginBottom = 20,
                children = {
                    UI.Panel {
                        flexDirection = "row", justifyContent = "space-between", marginBottom = 10,
                        children = {
                            UI.Label {
                                text = string.format("生命骰固定值 (d%d → 固定取 %d)", hitDice, fixedVal),
                                fontSize = 14, fontColor = C.TEXT,
                            },
                            UI.Label { text = tostring(fixedVal), fontSize = 14, fontColor = C.TEXT },
                        },
                    },
                    UI.Panel {
                        flexDirection = "row", justifyContent = "space-between", marginBottom = 10,
                        children = {
                            UI.Label {
                                text = string.format("体质调整值 (CON %d)", comp.abilities and comp.abilities[3] or 10),
                                fontSize = 14, fontColor = C.TEXT,
                            },
                            UI.Label {
                                text = (conMod >= 0 and "+" or "") .. tostring(conMod),
                                fontSize = 14, fontColor = C.TEXT,
                            },
                        },
                    },
                    UI.Divider { spacing = 10, color = C.BORDER },
                    UI.Panel {
                        flexDirection = "row", justifyContent = "space-between",
                        children = {
                            UI.Label { text = "本次增长", fontSize = 16, fontColor = C.GOLD },
                            UI.Label {
                                text = string.format("+%d", math.max(hpGain, 1)),
                                fontSize = 16, fontColor = C.SUCCESS,
                            },
                        },
                    },
                },
            },

            -- HP summary
            UI.Panel {
                flexDirection = "row", justifyContent = "center", alignItems = "center", gap = 12,
                children = {
                    UI.Label { text = "当前 HP 上限:", fontSize = 16, fontColor = C.TEXT },
                    UI.Label { text = tostring(currentHP), fontSize = 20, fontColor = C.TEXT },
                    UI.Label { text = "→", fontSize = 20, fontColor = C.TEXT_DIM },
                    UI.Label { text = tostring(newHP), fontSize = 20, fontColor = C.SUCCESS },
                },
            },
        },
    }
end

-- ============================================================================
-- Step: 子职业选择 (subclass)
-- ============================================================================

local function BuildSubclassStep()
    local classData = Classes.get(classId_)
    if not classData or not classData.subclasses then
        return UI.Label { text = "无子职业数据", fontSize = 14, fontColor = C.DANGER }
    end

    -- cardRefs[scId] = { card=Panel, indicator=Label, nameLabel=Label }
    local cardRefs = {}

    local function selectSubclass(scId, sc)
        -- 取消旧选中
        if choices_.subclassId and cardRefs[choices_.subclassId] then
            local old = cardRefs[choices_.subclassId]
            old.card:SetStyle(CARD_NORMAL)
            old.indicator:SetText("○")
            old.indicator:SetStyle({ fontColor = C.TEXT_DIM })
            old.nameLabel:SetStyle({ fontColor = C.TEXT })
        end
        -- 设置新选中
        choices_.subclassId = scId
        char_:setSubclass(classId_, scId)
        char_:recalculate()
        -- Show/hide subclass_extra step
        for _, step in ipairs(steps_) do
            if step.id == "subclass_extra" then
                step._hidden = not (sc.spellcasting or sc.bonusProficiencies or sc.domainSpells)
            end
        end
        local cur = cardRefs[scId]
        if cur then
            cur.card:SetStyle(CARD_SELECTED)
            cur.indicator:SetText("●")
            cur.indicator:SetStyle({ fontColor = C.GOLD })
            cur.nameLabel:SetStyle({ fontColor = C.GOLD })
        end
        RefreshPanels()
    end

    local cards = {}
    for _, sc in ipairs(classData.subclasses) do
        if sc.stub then goto continue end
        local isSelected = choices_.subclassId == sc.id

        -- Feature names preview
        local featNames = {}
        for _, f in ipairs(sc.features or {}) do
            featNames[#featNames + 1] = f.name
        end
        local featText = #featNames > 0 and ("特性: " .. table.concat(featNames, "、")) or ""

        local indicator = UI.Label {
            text = isSelected and "●" or "○", fontSize = 18,
            fontColor = isSelected and C.GOLD or C.TEXT_DIM, marginRight = 8,
        }
        local nameLabel = UI.Label {
            text = sc.name, fontSize = 16,
            fontColor = isSelected and C.GOLD or C.TEXT,
        }
        local card = UI.Panel {
            width = "100%",
            backgroundColor = isSelected and C.SELECTED or C.BG_LIGHT,
            borderRadius = 6,
            borderWidth = isSelected and 2 or 1,
            borderColor = isSelected and C.GOLD or C.BORDER,
            padding = 14, marginBottom = 8,
            cursor = "pointer",
            onClick = function(self)
                selectSubclass(sc.id, sc)
            end,
            children = {
                UI.Panel {
                    flexDirection = "row", alignItems = "center", marginBottom = 6,
                    children = {
                        indicator,
                        nameLabel,

                    },
                },
                UI.Label {
                    text = sc.description or "",
                    fontSize = 13, fontColor = C.TEXT, lineHeight = 1.5, marginBottom = 4,
                },
                #featNames > 0
                    and UI.Label { text = featText, fontSize = 12, fontColor = C.ACCENT }
                    or UI.Panel { height = 0 },
            },
        }

        cardRefs[sc.id] = { card = card, indicator = indicator, nameLabel = nameLabel }
        cards[#cards + 1] = card
        ::continue::
    end

    return UI.ScrollView {
        width = "100%", height = "100%",
        children = {
            UI.Panel {
                width = "100%", padding = 8,
                children = {
                    UI.Label { text = "选择子职业", fontSize = 18, fontColor = C.GOLD, marginBottom = 6 },
                    UI.Label {
                        text = "你的角色将获得所选子职业的特性和能力。",
                        fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 12,
                    },
                    table.unpack(cards),
                },
            },
        },
    }
end

-- ============================================================================
-- Detail panel builders (right column)
-- ============================================================================

local DETAIL_BUILDERS = {}

--- 子职业特性详情
function DETAIL_BUILDERS.subclass()
    local scId = choices_.subclassId
    if not scId then
        return UI.Panel {
            width = "100%", justifyContent = "center", alignItems = "center",
            paddingTop = 40,
            children = {
                UI.Label { text = "选择子职业查看特性详情", fontSize = 13, fontColor = C.TEXT_DIM },
            },
        }
    end

    local sub = Classes.getSubclass(classId_, scId)
    if not sub then return UI.Panel {} end

    local children = {
        UI.Label { text = sub.name .. "特性", fontSize = 16, fontColor = C.GOLD, marginBottom = 4 },

    }

    for _, feat in ipairs(sub.features or {}) do
        -- Resource info
        local resText = nil
        if feat.resource then
            local r = feat.resource
            local uses = r.usesMaxByLevel and r.usesMaxByLevel[newClassLevel_] or nil
            if uses then
                local diceStr = r.diceSides and ("d" .. r.diceSides) or ""
                local recharge = r.rechargeOn == "short_rest" and "短休恢复" or "长休恢复"
                resText = string.format("%d次%s · %s", uses, diceStr ~= "" and (" " .. diceStr) or "", recharge)
            end
        end

        local cardChildren = {
            UI.Label { text = feat.name, fontSize = 14, fontColor = C.ACCENT, marginBottom = 4 },
            UI.Label {
                text = feat.description or "",
                fontSize = 12, fontColor = C.TEXT, lineHeight = 1.5,
            },
        }
        if resText then
            cardChildren[#cardChildren + 1] = UI.Label {
                text = resText, fontSize = 11, fontColor = C.GOLD, marginTop = 6,
            }
        end

        children[#children + 1] = UI.Panel {
            width = "100%",
            backgroundColor = C.BG_LIGHT,
            borderRadius = 6,
            borderWidth = 1, borderColor = C.BORDER,
            padding = 10, marginBottom = 8,
            children = cardChildren,
        }
    end

    return UI.Panel { width = "100%", children = children }
end

--- 战斗风格详情
function DETAIL_BUILDERS.fighting_style()
    local styleId = choices_.fightingStyle
    if not styleId then
        return UI.Panel {
            width = "100%", paddingTop = 40, alignItems = "center",
            children = {
                UI.Label { text = "选择战斗风格查看详情", fontSize = 13, fontColor = C.TEXT_DIM },
            },
        }
    end

    local classData = Classes.get(classId_)
    local fsFeature = classData and classData.features and classData.features.fighting_style
    if not fsFeature or not fsFeature.choices then return UI.Panel {} end

    local choice
    for _, c in ipairs(fsFeature.choices) do
        if c.id == styleId then choice = c; break end
    end
    if not choice then return UI.Panel {} end

    local effectCards = {}
    for _, eff in ipairs(choice.effects or {}) do
        local desc = ""
        if eff.type == "ac_bonus" then
            desc = string.format("护甲 +%d", eff.value or 0)
            if eff.condition then desc = desc .. " (" .. eff.condition .. ")" end
        elseif eff.type == "damage_bonus" then
            desc = string.format("伤害 +%d", eff.value or 0)
            if eff.condition then desc = desc .. " (" .. eff.condition .. ")" end
        else
            desc = eff.type .. (eff.value and (" +" .. eff.value) or "")
        end
        effectCards[#effectCards + 1] = UI.Label {
            text = "• " .. desc, fontSize = 12, fontColor = C.ACCENT, marginTop = 2,
        }
    end

    return UI.Panel {
        width = "100%",
        children = {
            UI.Label { text = choice.name, fontSize = 16, fontColor = C.GOLD, marginBottom = 4 },

            UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT,
                borderRadius = 6, borderWidth = 1, borderColor = C.BORDER,
                padding = 10,
                children = {
                    UI.Label {
                        text = choice.description or "",
                        fontSize = 12, fontColor = C.TEXT, lineHeight = 1.5,
                    },
                    #effectCards > 0 and UI.Panel {
                        marginTop = 8, children = effectCards,
                    } or UI.Panel { height = 0 },
                },
            },
        },
    }
end

--- ASI/专长详情
function DETAIL_BUILDERS.asi()
    if asiMode_ ~= "feat" or not selectedFeatId_ then
        if asiMode_ == "asi" then
            return UI.Panel {
                width = "100%", paddingTop = 40, alignItems = "center",
                children = {
                    UI.Label { text = "属性值提升模式", fontSize = 14, fontColor = C.TEXT_DIM, marginBottom = 8 },
                    UI.Label {
                        text = "分配 2 点到你选择的属性值中。\n每项属性最多 +2，上限 20。",
                        fontSize = 12, fontColor = C.TEXT, lineHeight = 1.5,
                    },
                },
            }
        end
        return UI.Panel {
            width = "100%", paddingTop = 40, alignItems = "center",
            children = {
                UI.Label { text = "选择专长查看详情", fontSize = 13, fontColor = C.TEXT_DIM },
            },
        }
    end

    local FeatsData = require("charbuilder.data.feats")
    local feat = FeatsData.get(selectedFeatId_)
    if not feat then return UI.Panel {} end

    local detailChildren = {
        UI.Label { text = feat.name, fontSize = 16, fontColor = C.GOLD, marginBottom = 4 },

        UI.Panel {
            width = "100%", backgroundColor = C.BG_LIGHT,
            borderRadius = 6, borderWidth = 1, borderColor = C.BORDER,
            padding = 10,
            children = {
                UI.Label {
                    text = feat.description or "",
                    fontSize = 12, fontColor = C.TEXT, lineHeight = 1.5,
                },
            },
        },
    }

    -- 双层原则 §2.5：属性选择按钮在详情面板展示（而非卡片内联展开）
    local ab = feat.abilityBonus
    if ab and type(ab) == "table" and ab.choice then
        local choiceBtns = {}
        for _, abilityName in ipairs(ab.choice) do
            local isSel = featAbilityChoice_ == abilityName
            choiceBtns[#choiceBtns + 1] = UI.Button {
                text = abilityName .. (isSel and " ✓" or ""),
                variant = isSel and "primary" or "secondary",
                height = 28, fontSize = 12,
                onClick = function(self)
                    featAbilityChoice_ = abilityName
                    syncFeatToChar()
                    RefreshPanels()
                end,
            }
        end
        detailChildren[#detailChildren + 1] = UI.Panel {
            width = "100%", marginTop = 12,
            children = {
                UI.Label { text = "选择属性加值:", fontSize = 13, fontColor = C.GOLD, marginBottom = 6 },
                UI.Panel { flexDirection = "row", gap = 6, flexWrap = "wrap", children = choiceBtns },
            },
        }
    end

    return UI.Panel {
        width = "100%",
        children = detailChildren,
    }
end

-- ============================================================================
-- Step: 子职业附加内容 (subclass_extra)
-- ============================================================================

local function BuildSubclassExtraStep()
    local scId = choices_.subclassId
    if not scId then
        return UI.Label { text = "请先选择子职业", fontSize = 14, fontColor = C.TEXT_DIM }
    end
    local sub = Classes.getSubclass(classId_, scId)
    if not sub then
        return UI.Label { text = "子职业数据缺失", fontSize = 14, fontColor = C.DANGER }
    end

    local items = {}

    -- Bonus proficiencies
    if sub.bonusProficiencies and #sub.bonusProficiencies > 0 then
        local PROF_CN = {
            light = "轻甲", medium = "中甲", heavy = "重甲", shields = "盾牌",
            simple = "简易武器", martial = "军用武器",
        }
        local names = {}
        for _, p in ipairs(sub.bonusProficiencies) do
            names[#names + 1] = PROF_CN[p] or p
        end
        items[#items + 1] = UI.Panel {
            width = "100%", backgroundColor = C.BG_LIGHT,
            borderRadius = 6, padding = 14, marginBottom = 8,
            borderWidth = 1, borderColor = C.BORDER,
            children = {
                UI.Label { text = "额外熟练", fontSize = 16, fontColor = C.GOLD, marginBottom = 4 },
                UI.Label { text = table.concat(names, "、"), fontSize = 13, fontColor = C.TEXT },
            },
        }
    end

    -- Domain spells (cleric subclasses)
    if sub.domainSpells then
        local spellItems = {}
        local sortedLevels = {}
        for lvl, _ in pairs(sub.domainSpells) do
            sortedLevels[#sortedLevels + 1] = lvl
        end
        table.sort(sortedLevels)
        for _, lvl in ipairs(sortedLevels) do
            if lvl <= newClassLevel_ then
                spellItems[#spellItems + 1] = UI.Panel {
                    flexDirection = "row", justifyContent = "space-between",
                    width = "100%", marginBottom = 4,
                    children = {
                        UI.Label { text = string.format("%d级", lvl), fontSize = 13, fontColor = C.TEXT_DIM },
                        UI.Label { text = table.concat(sub.domainSpells[lvl], ", "), fontSize = 13, fontColor = C.TEXT },
                    },
                }
            end
        end
        if #spellItems > 0 then
            items[#items + 1] = UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT,
                borderRadius = 6, padding = 14, marginBottom = 8,
                borderWidth = 1, borderColor = C.BORDER,
                children = {
                    UI.Label { text = "领域法术", fontSize = 16, fontColor = C.GOLD, marginBottom = 6 },
                    table.unpack(spellItems),
                },
            }
        end
    end

    -- Subclass spellcasting info
    if sub.spellcasting then
        local sc = sub.spellcasting
        local castChildren = {
            UI.Label { text = "施法能力", fontSize = 16, fontColor = C.GOLD, marginBottom = 4 },
            UI.Label {
                text = string.format("施法属性: %s | 类型: %s", sc.ability or "?", sc.type or "?"),
                fontSize = 13, fontColor = C.TEXT,
            },
        }
        if sc.cantripsKnown and sc.cantripsKnown[newClassLevel_] then
            castChildren[#castChildren + 1] = UI.Label {
                text = string.format("戏法数量: %d", sc.cantripsKnown[newClassLevel_]),
                fontSize = 13, fontColor = C.TEXT, marginTop = 2,
            }
        end
        if sc.spellsKnown and sc.spellsKnown[newClassLevel_] then
            castChildren[#castChildren + 1] = UI.Label {
                text = string.format("已知法术: %d", sc.spellsKnown[newClassLevel_]),
                fontSize = 13, fontColor = C.TEXT, marginTop = 2,
            }
        end
        items[#items + 1] = UI.Panel {
            width = "100%", backgroundColor = C.BG_LIGHT,
            borderRadius = 6, padding = 14, marginBottom = 8,
            borderWidth = 1, borderColor = C.BORDER,
            children = castChildren,
        }
    end

    if #items == 0 then
        items[#items + 1] = UI.Label {
            text = "此子职业在当前等级无附加选择。", fontSize = 14, fontColor = C.TEXT_DIM,
        }
    end

    return UI.ScrollView {
        width = "100%", height = "100%",
        children = {
            UI.Panel {
                width = "100%", padding = 8,
                children = {
                    UI.Label {
                        text = sub.name .. " — 附加内容",
                        fontSize = 18, fontColor = C.GOLD, marginBottom = 12,
                    },
                    table.unpack(items),
                },
            },
        },
    }
end

-- ============================================================================
-- Step: ASI / 专长选择 (asi) — helpers
-- ============================================================================

--- Sync ASI allocation to choices_ and apply to character
local function syncASIToChar()
    local abilityBonus = {}
    for i, name in ipairs(ABILITY_NAMES) do
        if asiAlloc_[i] > 0 then
            abilityBonus[name] = asiAlloc_[i]
        end
    end
    choices_.feat = {
        featId = "ability_score_improvement",
        choices = { abilityBonus = abilityBonus },
    }
    char_:setGeneralFeat("ability_score_improvement", { abilityBonus = abilityBonus })
    char_:recalculate()
end

--- Sync feat selection to choices_ and apply to character
syncFeatToChar = function()
    if not selectedFeatId_ then return end
    local featData = Feats.get(selectedFeatId_)
    if not featData then return end

    local fChoices = {}
    local ab = featData.abilityBonus
    if ab then
        if type(ab) == "table" and ab.choice then
            if featAbilityChoice_ then
                fChoices.abilityBonus = { [featAbilityChoice_] = ab.value or 1 }
            end
        elseif type(ab) == "table" and not ab.choice then
            fChoices.abilityBonus = {}
            for k, v in pairs(ab) do fChoices.abilityBonus[k] = v end
        end
    end
    choices_.feat = { featId = selectedFeatId_, choices = fChoices }
    char_:setGeneralFeat(selectedFeatId_, fChoices)
    char_:recalculate()
end

-- ============================================================================
-- Step: ASI / 专长选择 (asi)
-- ============================================================================

local function BuildASIStep()
    local comp = char_.computed or {}
    local abilities = comp.abilities or {10,10,10,10,10,10}

    -- ── Mode toggle ──
    local modeToggle = UI.Panel {
        flexDirection = "row", gap = 8, marginBottom = 16,
        children = {
            UI.Button {
                text = "属性值提升",
                variant = asiMode_ == "asi" and "primary" or "secondary",
                height = 32, fontSize = 13,
                onClick = function(self)
                    if asiMode_ == "asi" then return end
                    asiMode_ = "asi"
                    selectedFeatId_ = nil
                    featAbilityChoice_ = nil
                    syncASIToChar()
                    RebuildStep()
                end,
            },
            UI.Button {
                text = "选择专长",
                variant = asiMode_ == "feat" and "primary" or "secondary",
                height = 32, fontSize = 13,
                onClick = function(self)
                    if asiMode_ == "feat" then return end
                    asiMode_ = "feat"
                    for i = 1, 6 do asiAlloc_[i] = 0 end
                    -- Clear ASI allocation on character
                    char_:setGeneralFeat("ability_score_improvement", { abilityBonus = {} })
                    char_:recalculate()
                    RebuildStep()
                end,
            },
        },
    }

    -- ══════════════════════════════════════════════
    -- ASI MODE: +2 single or +1/+1 dual
    -- ══════════════════════════════════════════════
    if asiMode_ == "asi" then
        -- 存储各行控件引用，用于局部更新
        -- rowRefs[i] = { scoreLabel, minusBtn, plusBtn }
        local rowRefs = {}
        local remainingLabel --- @type table

        --- 局部刷新所有 ASI 行的显示状态（不重建）
        local function refreshASIDisplay()
            local freshComp = char_.computed or {}
            local freshAbilities = freshComp.abilities or {10,10,10,10,10,10}
            local totalUsed = 0
            for i = 1, 6 do totalUsed = totalUsed + asiAlloc_[i] end
            local remaining = 2 - totalUsed

            -- 更新剩余点数标签
            remainingLabel:SetText(string.format("剩余点数: %d / 2", remaining))
            remainingLabel:SetStyle({ fontColor = remaining > 0 and C.GOLD or C.SUCCESS })

            -- 更新每行
            for i = 1, 6 do
                local ref = rowRefs[i]
                if not ref then goto continueRow end
                local currentScore = freshAbilities[i]
                local canIncrease = remaining > 0 and currentScore < 20 and asiAlloc_[i] < 2
                local canDecrease = asiAlloc_[i] > 0

                -- 分数标签
                local scoreText = tostring(currentScore) .. (asiAlloc_[i] > 0 and (" (+" .. asiAlloc_[i] .. ")") or "")
                ref.scoreLabel:SetText(scoreText)
                ref.scoreLabel:SetStyle({ fontColor = asiAlloc_[i] > 0 and C.SUCCESS or C.TEXT })

                -- +/- 按钮 disabled 状态
                ref.minusBtn:SetDisabled(not canDecrease)
                ref.plusBtn:SetDisabled(not canIncrease)
                ::continueRow::
            end

            RefreshPanels()
        end

        local totalUsed = 0
        for i = 1, 6 do totalUsed = totalUsed + asiAlloc_[i] end
        local remaining = 2 - totalUsed

        local rows = {}
        for i = 1, 6 do
            local baseScore = abilities[i] - asiAlloc_[i]
            local currentScore = abilities[i]
            local canIncrease = remaining > 0 and currentScore < 20 and asiAlloc_[i] < 2
            local canDecrease = asiAlloc_[i] > 0

            local scoreLabel = UI.Label {
                text = tostring(currentScore) .. (asiAlloc_[i] > 0 and (" (+" .. asiAlloc_[i] .. ")") or ""),
                fontSize = 16,
                fontColor = asiAlloc_[i] > 0 and C.SUCCESS or C.TEXT,
                width = 80,
            }
            local minusBtn = UI.Button {
                text = "−", width = 32, height = 32, fontSize = 18,
                variant = "secondary",
                disabled = not canDecrease,
                onClick = function(self)
                    if asiAlloc_[i] <= 0 then return end
                    asiAlloc_[i] = asiAlloc_[i] - 1
                    syncASIToChar()
                    refreshASIDisplay()
                end,
            }
            local plusBtn = UI.Button {
                text = "+", width = 32, height = 32, fontSize = 18,
                variant = "secondary",
                disabled = not canIncrease,
                onClick = function(self)
                    local t = 0
                    for j = 1, 6 do t = t + asiAlloc_[j] end
                    local cur = (char_.computed or {}).abilities or {10,10,10,10,10,10}
                    if t >= 2 or cur[i] >= 20 or asiAlloc_[i] >= 2 then return end
                    asiAlloc_[i] = asiAlloc_[i] + 1
                    syncASIToChar()
                    refreshASIDisplay()
                end,
            }

            rowRefs[i] = { scoreLabel = scoreLabel, minusBtn = minusBtn, plusBtn = plusBtn }

            rows[#rows + 1] = UI.Panel {
                flexDirection = "row", alignItems = "center", justifyContent = "space-between",
                width = "100%", paddingVertical = 6,
                children = {
                    UI.Label { text = ABILITY_SHORT_CN[i], fontSize = 14, fontColor = C.TEXT, width = 50 },
                    UI.Label { text = tostring(baseScore), fontSize = 14, fontColor = C.TEXT_DIM, width = 30 },
                    minusBtn,
                    scoreLabel,
                    plusBtn,
                },
            }
        end

        remainingLabel = UI.Label {
            text = string.format("剩余点数: %d / 2", remaining),
            fontSize = 14, fontColor = remaining > 0 and C.GOLD or C.SUCCESS,
            marginBottom = 12,
        }

        return UI.Panel {
            width = "100%", padding = 16,
            children = {
                UI.Label { text = "属性值提升", fontSize = 20, fontColor = C.GOLD, marginBottom = 6 },
                UI.Label {
                    text = "分配 2 点属性加值（单项+2 或 双项各+1，上限20）",
                    fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 12,
                },
                modeToggle,
                remainingLabel,
                UI.Panel {
                    width = "100%", backgroundColor = C.BG_LIGHT,
                    borderRadius = 8, padding = 16,
                    borderWidth = 1, borderColor = C.BORDER,
                    children = rows,
                },
            },
        }
    end

    -- ══════════════════════════════════════════════
    -- FEAT MODE: select a general feat
    -- ══════════════════════════════════════════════
    -- Check character capabilities for prerequisites
    local hasSpellcasting = false
    local heavyArmorProf = false
    for _, cl in ipairs(char_.classLevels) do
        local cd = Classes.get(cl.classId)
        if cd then
            if cd.spellcasting then hasSpellcasting = true end
            for _, p in ipairs(cd.armorProficiencies or {}) do
                if p == "heavy" then heavyArmorProf = true end
            end
        end
        if cl.subclassId then
            local sub = Classes.getSubclass(cl.classId, cl.subclassId)
            if sub then
                if sub.spellcasting then hasSpellcasting = true end
                for _, p in ipairs(sub.bonusProficiencies or {}) do
                    if p == "heavy" then heavyArmorProf = true end
                end
            end
        end
    end
    local charData = {
        abilities = abilities,
        hasSpellcasting = hasSpellcasting,
        heavyArmorProf = heavyArmorProf,
    }

    local generalFeats = Feats.getGeneralFeats()

    -- cardRefs[featId] = { card, indicator, nameLabel, canPick, featData }
    local cardRefs = {}

    local function deselectFeat()
        if selectedFeatId_ and cardRefs[selectedFeatId_] then
            local old = cardRefs[selectedFeatId_]
            old.card:SetStyle(CARD_NORMAL)
            old.indicator:SetText("○")
            old.indicator:SetStyle({ fontColor = C.TEXT_DIM })
            old.nameLabel:SetStyle({ fontColor = old.canPick and C.TEXT or C.TEXT_DIM })
        end
        selectedFeatId_ = nil
        featAbilityChoice_ = nil
        syncFeatToChar()
        RefreshPanels()
    end

    local function selectFeat(featId)
        -- §2.5 双层原则：再次点击已选中的卡片 → 取消选中
        if selectedFeatId_ == featId then
            deselectFeat()
            return
        end
        -- 取消旧选中
        if selectedFeatId_ and cardRefs[selectedFeatId_] then
            local old = cardRefs[selectedFeatId_]
            old.card:SetStyle(CARD_NORMAL)
            old.indicator:SetText("○")
            old.indicator:SetStyle({ fontColor = C.TEXT_DIM })
            old.nameLabel:SetStyle({ fontColor = old.canPick and C.TEXT or C.TEXT_DIM })
        end
        -- 设置新选中
        selectedFeatId_ = featId
        featAbilityChoice_ = nil
        syncFeatToChar()
        local cur = cardRefs[featId]
        if cur then
            cur.card:SetStyle(CARD_SELECTED)
            cur.indicator:SetText("●")
            cur.indicator:SetStyle({ fontColor = C.GOLD })
            cur.nameLabel:SetStyle({ fontColor = C.GOLD })
        end
        -- 属性选择按钮在右列详情面板展示（由 DETAIL_BUILDERS.asi 处理）
        RefreshPanels()
    end

    local featCards = {}
    for _, feat in ipairs(generalFeats) do
        if feat.id == "ability_score_improvement" then goto continueFeat end

        local isSelected = selectedFeatId_ == feat.id
        local canPick, reason = Feats.checkPrerequisite(feat.id, charData)

        -- Ability bonus summary
        local bonusText = ""
        local ab = feat.abilityBonus
        if ab then
            if type(ab) == "table" and ab.choice then
                bonusText = table.concat(ab.choice, "/") .. " +" .. (ab.value or 1)
            elseif type(ab) == "table" then
                local parts = {}
                for k, v in pairs(ab) do parts[#parts + 1] = k .. " +" .. v end
                bonusText = table.concat(parts, ", ")
            end
        end

        local indicator = UI.Label {
            text = isSelected and "●" or "○", fontSize = 16,
            fontColor = isSelected and C.GOLD or C.TEXT_DIM, marginRight = 8,
        }
        local nameLabel = UI.Label {
            text = feat.name, fontSize = 14,
            fontColor = (not canPick) and C.TEXT_DIM or (isSelected and C.GOLD or C.TEXT),
        }

        local cardChildren = {
            UI.Panel {
                flexDirection = "row", alignItems = "center", marginBottom = 2,
                children = {
                    indicator,
                    nameLabel,
                    bonusText ~= "" and UI.Label {
                        text = " (" .. bonusText .. ")", fontSize = 11, fontColor = C.ACCENT, marginLeft = 4,
                    } or UI.Panel { height = 0 },
                },
            },
        }

        if not canPick then
            cardChildren[#cardChildren + 1] = UI.Label {
                text = "前置: " .. (reason or "未满足"), fontSize = 11, fontColor = C.DANGER, marginTop = 2,
            }
        end

        local card = UI.Panel {
            width = "100%",
            backgroundColor = isSelected and C.SELECTED or C.BG_LIGHT,
            borderRadius = 6,
            borderWidth = isSelected and 2 or 1,
            borderColor = isSelected and C.GOLD or C.BORDER,
            padding = 10, marginBottom = 6,
            cursor = canPick and "pointer" or "default",
            onClick = canPick and function(self)
                selectFeat(feat.id)
            end or nil,
            children = cardChildren,
        }

        cardRefs[feat.id] = {
            card = card, indicator = indicator, nameLabel = nameLabel,
            canPick = canPick, featData = feat,
        }

        featCards[#featCards + 1] = card
        ::continueFeat::
    end

    -- Build content array (avoid table.unpack not-last issue)
    local content = {}
    content[#content + 1] = UI.Label { text = "属性/专长选择", fontSize = 20, fontColor = C.GOLD, marginBottom = 6 }
    content[#content + 1] = UI.Label {
        text = "选择提升属性值或获得一个专长",
        fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 12,
    }
    content[#content + 1] = modeToggle
    for _, card in ipairs(featCards) do
        content[#content + 1] = card
    end

    return UI.ScrollView {
        width = "100%", height = "100%",
        children = {
            UI.Panel {
                width = "100%", padding = 8, children = content,
                -- §2.5 双层原则：点击专长卡片区域外 → 取消专长选中
                onClick = function(self) deselectFeat() end,
            },
        },
    }
end

-- ============================================================================
-- Step: 法术更新 (spells)
-- ============================================================================

local function BuildSpellsStep()
    local classData = Classes.get(classId_)
    if not classData then
        return UI.Label { text = "职业数据缺失", fontSize = 14, fontColor = C.DANGER }
    end

    -- Find casting info: class-level or subclass-level
    local castInfo = classData.spellcasting
    local castSource = "class"
    local slotTable = classData.spellSlotTable

    if not castInfo then
        local currentSub = choices_.subclassId
        if not currentSub then
            for _, cl in ipairs(char_.classLevels) do
                if cl.classId == classId_ then currentSub = cl.subclassId; break end
            end
        end
        if currentSub then
            local sub = Classes.getSubclass(classId_, currentSub)
            if sub and sub.spellcasting then
                castInfo = sub.spellcasting
                castSource = "subclass"
                slotTable = sub.spellcasting.spellSlotTable
            end
        end
    end

    if not castInfo then
        return UI.Panel {
            width = "100%", height = 200,
            justifyContent = "center", alignItems = "center",
            children = {
                UI.Label { text = "此职业当前等级无施法能力", fontSize = 14, fontColor = C.TEXT_DIM },
            },
        }
    end

    local items = {}

    -- Spell ability
    items[#items + 1] = UI.Panel {
        flexDirection = "row", justifyContent = "space-between", width = "100%", marginBottom = 8,
        children = {
            UI.Label { text = "施法属性", fontSize = 14, fontColor = C.TEXT },
            UI.Label { text = castInfo.ability or "?", fontSize = 14, fontColor = C.ACCENT },
        },
    }

    -- Cantrips known
    if castInfo.cantripsKnown then
        local newC, oldC = nil, nil
        for l = newClassLevel_, 1, -1 do
            if castInfo.cantripsKnown[l] then newC = castInfo.cantripsKnown[l]; break end
        end
        for l = newClassLevel_ - 1, 1, -1 do
            if castInfo.cantripsKnown[l] then oldC = castInfo.cantripsKnown[l]; break end
        end
        if newC then
            local changed = oldC and newC ~= oldC
            items[#items + 1] = UI.Panel {
                flexDirection = "row", justifyContent = "space-between", width = "100%", marginBottom = 8,
                children = {
                    UI.Label { text = "已知戏法数", fontSize = 14, fontColor = C.TEXT },
                    UI.Label {
                        text = changed and string.format("%d → %d", oldC, newC) or tostring(newC),
                        fontSize = 14, fontColor = changed and C.SUCCESS or C.TEXT,
                    },
                },
            }
        end
    end

    -- Spell slots
    if slotTable then
        local newSlots = slotTable[newClassLevel_]
        local oldSlots = slotTable[newClassLevel_ - 1]
        if newSlots then
            items[#items + 1] = UI.Divider { spacing = 8, color = C.BORDER }
            items[#items + 1] = UI.Label { text = "法术位", fontSize = 14, fontColor = C.GOLD, marginBottom = 6 }
            for level, count in ipairs(newSlots) do
                local oldCount = oldSlots and oldSlots[level] or 0
                local changed = count ~= oldCount
                items[#items + 1] = UI.Panel {
                    flexDirection = "row", justifyContent = "space-between",
                    width = "100%", marginBottom = 4,
                    children = {
                        UI.Label { text = string.format("%d环", level), fontSize = 13, fontColor = C.TEXT },
                        UI.Label {
                            text = changed and string.format("%d → %d", oldCount, count) or tostring(count),
                            fontSize = 13, fontColor = changed and C.SUCCESS or C.TEXT,
                        },
                    },
                }
            end
        end
    end

    -- Known spells count (known casters like EK/AT)
    if castInfo.spellsKnown then
        local newK, oldK = nil, nil
        for l = newClassLevel_, 1, -1 do
            if castInfo.spellsKnown[l] then newK = castInfo.spellsKnown[l]; break end
        end
        for l = newClassLevel_ - 1, 1, -1 do
            if castInfo.spellsKnown[l] then oldK = castInfo.spellsKnown[l]; break end
        end
        if newK then
            local changed = oldK and newK ~= oldK
            items[#items + 1] = UI.Divider { spacing = 8, color = C.BORDER }
            items[#items + 1] = UI.Panel {
                flexDirection = "row", justifyContent = "space-between", width = "100%",
                children = {
                    UI.Label { text = "已知法术数", fontSize = 14, fontColor = C.TEXT },
                    UI.Label {
                        text = changed and string.format("%d → %d", oldK, newK) or tostring(newK),
                        fontSize = 14, fontColor = changed and C.SUCCESS or C.TEXT,
                    },
                },
            }
        end
    end

    -- Prepared count formula
    if castInfo.preparedCount then
        items[#items + 1] = UI.Divider { spacing = 8, color = C.BORDER }
        items[#items + 1] = UI.Panel {
            flexDirection = "row", justifyContent = "space-between", width = "100%",
            children = {
                UI.Label { text = "准备法术公式", fontSize = 14, fontColor = C.TEXT },
                UI.Label { text = castInfo.preparedCount, fontSize = 12, fontColor = C.ACCENT },
            },
        }
    end

    -- ===== Spellbook: Learn new spells on level-up =====
    local hasSpellPicker = false
    if castInfo.spellbookStart and castInfo.spellsLearnedPerLevel and not isNewClass_ then
        local learnCount = castInfo.spellsLearnedPerLevel  -- typically 2
        local casterFraction = castInfo.casterLevelFraction or 1
        local maxSpellLevel = SpellsBuilder.maxSpellLevelForCaster(newClassLevel_, casterFraction)

        if maxSpellLevel >= 1 then
            hasSpellPicker = true

            -- Existing spellbook (before this level-up)
            local existingSel = char_.spellSelections[classId_] or {}
            local existingBook = existingSel.spellbook or existingSel.preparedSpells or {}
            local existingSet = {}
            for _, s in ipairs(existingBook) do existingSet[s] = true end

            -- Available spells: not already in spellbook
            local leveled = SpellsBuilder.getLeveledSpells(classId_, maxSpellLevel)
            local available = {}
            for _, spell in ipairs(leveled) do
                if not existingSet[spell.id] then
                    available[#available + 1] = spell
                end
            end

            local pickedSet = {}
            for _, s in ipairs(newSpellPicks_) do pickedSet[s] = true end

            items[#items + 1] = UI.Divider { spacing = 12, color = C.GOLD }
            items[#items + 1] = UI.Label {
                text = string.format("学习新法术 (已选 %d/%d)", #newSpellPicks_, learnCount),
                fontSize = 16, fontColor = C.GOLD, marginBottom = 4,
            }
            items[#items + 1] = UI.Label {
                text = "选择写入法术书的新法术",
                fontSize = 12, fontColor = C.TEXT_DIM, marginBottom = 8,
            }

            for spellLvl = 1, maxSpellLevel do
                local spellsAtLevel = {}
                for _, spell in ipairs(available) do
                    if spell.level == spellLvl then
                        spellsAtLevel[#spellsAtLevel + 1] = spell
                    end
                end
                if #spellsAtLevel == 0 then goto nextLearnLevel end

                items[#items + 1] = UI.Label {
                    text = string.format("%d环", spellLvl),
                    fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 2, marginTop = 4,
                }

                local chips = {}
                for _, spell in ipairs(spellsAtLevel) do
                    local isSel = pickedSet[spell.id] or false
                    local tags = ""
                    if spell.ritual then tags = tags .. " [仪式]" end
                    if spell.concentration then tags = tags .. " [专注]" end
                    chips[#chips + 1] = UI.Button {
                        text = spell.name .. tags,
                        height = 30, fontSize = 12, paddingHorizontal = 10,
                        borderRadius = 15,
                        backgroundColor = isSel and {60, 120, 60, 255} or C.BG_MID,
                        borderWidth = 1,
                        borderColor = isSel and C.SUCCESS or C.BORDER,
                        fontColor = isSel and {255, 255, 255, 255} or C.TEXT,
                        onClick = function(self)
                            local newPicks = {}
                            local wasSelected = false
                            for _, s in ipairs(newSpellPicks_) do
                                if s == spell.id then wasSelected = true
                                else newPicks[#newPicks + 1] = s end
                            end
                            if not wasSelected then
                                if #newPicks < learnCount then
                                    newPicks[#newPicks + 1] = spell.id
                                else
                                    newPicks[#newPicks] = spell.id
                                end
                            end
                            newSpellPicks_ = newPicks
                            -- Sync to choices_: merge new picks into existing spellbook
                            local origSel = char_.spellSelections[classId_] or {}
                            local sel = {}
                            for k, v in pairs(origSel) do sel[k] = v end
                            local updatedBook = {}
                            local origBook = origSel.spellbook or origSel.preparedSpells or {}
                            for _, s in ipairs(origBook) do updatedBook[#updatedBook + 1] = s end
                            for _, s in ipairs(newPicks) do updatedBook[#updatedBook + 1] = s end
                            sel.spellbook = updatedBook
                            choices_.spellSelections = sel
                            RebuildStep()
                        end,
                    }
                end
                items[#items + 1] = UI.Panel {
                    flexDirection = "row", flexWrap = "wrap", gap = 6, marginBottom = 6,
                    children = chips,
                }
                ::nextLearnLevel::
            end
        end
    end

    -- Tip (only for non-interactive cases)
    if not hasSpellPicker then
        items[#items + 1] = UI.Panel { height = 16 }
        items[#items + 1] = UI.Label {
            text = "准备法术可在角色库「调整法术」中管理", fontSize = 12, fontColor = C.TEXT_DIM,
        }
    end

    return UI.Panel {
        width = "100%", padding = 20,
        children = {
            UI.Label { text = "法术更新", fontSize = 20, fontColor = C.GOLD, marginBottom = 16 },
            UI.Panel {
                width = "100%", backgroundColor = C.BG_LIGHT,
                borderRadius = 8, padding = 16,
                borderWidth = 1, borderColor = C.BORDER,
                children = items,
            },
        },
    }
end

-- ============================================================================
-- Step: 兼职熟练项 (multiclass_prof)
-- ============================================================================

local function BuildMulticlassProfStep()
    local classData = Classes.get(classId_)
    if not classData then
        return UI.Label { text = "职业数据缺失", fontSize = 14, fontColor = C.DANGER }
    end

    local PROF_CN = {
        light = "轻甲", medium = "中甲", heavy = "重甲", shields = "盾牌",
        simple = "简易武器", martial = "军用武器", thieves_tools = "盗贼工具",
    }

    local profs = classData.multiclassProficiencies or {}
    if #profs == 0 then
        return UI.Panel {
            width = "100%", padding = 20,
            children = {
                UI.Label { text = "兼职熟练项", fontSize = 20, fontColor = C.GOLD, marginBottom = 12 },
                UI.Label {
                    text = "此职业兼职不提供额外熟练项。", fontSize = 14, fontColor = C.TEXT_DIM,
                },
            },
        }
    end

    local cards = {}
    for _, p in ipairs(profs) do
        cards[#cards + 1] = UI.Panel {
            flexDirection = "row", alignItems = "center",
            backgroundColor = C.BG_LIGHT,
            borderRadius = 6, padding = 10, marginBottom = 6,
            borderWidth = 1, borderColor = C.BORDER,
            children = {
                UI.Label { text = "✓", fontSize = 16, fontColor = C.SUCCESS, marginRight = 8 },
                UI.Label { text = PROF_CN[p] or p, fontSize = 14, fontColor = C.TEXT },
            },
        }
    end

    return UI.Panel {
        width = "100%", padding = 20,
        children = {
            UI.Label { text = "兼职熟练项", fontSize = 20, fontColor = C.GOLD, marginBottom = 6 },
            UI.Label {
                text = "兼职进入" .. (classData.name or classId_) .. "获得以下熟练项：",
                fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 12,
            },
            table.unpack(cards),
        },
    }
end

-- ============================================================================
-- Step: 战斗风格 (fighting_style)
-- ============================================================================

local function BuildFightingStyleStep()
    local classData = Classes.get(classId_)
    local fsFeature = classData and classData.features and classData.features.fighting_style
    if not fsFeature or not fsFeature.choices then
        return UI.Label { text = "无战斗风格数据", fontSize = 14, fontColor = C.DANGER }
    end

    -- cardRefs[choiceId] = { card=Panel, indicator=Label, nameLabel=Label }
    local cardRefs = {}

    local function selectChoice(choiceId)
        -- 取消旧选中
        if choices_.fightingStyle and cardRefs[choices_.fightingStyle] then
            local old = cardRefs[choices_.fightingStyle]
            old.card:SetStyle(CARD_NORMAL)
            old.indicator:SetText("○")
            old.indicator:SetStyle({ fontColor = C.TEXT_DIM })
            old.nameLabel:SetStyle({ fontColor = C.TEXT })
        end
        -- 设置新选中
        choices_.fightingStyle = choiceId
        char_:setFightingStyle(choiceId)
        char_:recalculate()
        local cur = cardRefs[choiceId]
        if cur then
            cur.card:SetStyle(CARD_SELECTED)
            cur.indicator:SetText("●")
            cur.indicator:SetStyle({ fontColor = C.GOLD })
            cur.nameLabel:SetStyle({ fontColor = C.GOLD })
        end
        RefreshPanels()
    end

    local cards = {}
    for _, choice in ipairs(fsFeature.choices) do
        local isSelected = choices_.fightingStyle == choice.id

        local indicator = UI.Label {
            text = isSelected and "●" or "○", fontSize = 18,
            fontColor = isSelected and C.GOLD or C.TEXT_DIM, marginRight = 8,
        }
        local nameLabel = UI.Label {
            text = choice.name, fontSize = 16,
            fontColor = isSelected and C.GOLD or C.TEXT,
        }
        local card = UI.Panel {
            width = "100%",
            backgroundColor = isSelected and C.SELECTED or C.BG_LIGHT,
            borderRadius = 6,
            borderWidth = isSelected and 2 or 1,
            borderColor = isSelected and C.GOLD or C.BORDER,
            padding = 14, marginBottom = 8,
            cursor = "pointer",
            onClick = function(self)
                selectChoice(choice.id)
            end,
            children = {
                UI.Panel {
                    flexDirection = "row", alignItems = "center", marginBottom = 6,
                    children = {
                        indicator,
                        nameLabel,

                    },
                },
            },
        }

        cardRefs[choice.id] = { card = card, indicator = indicator, nameLabel = nameLabel }
        cards[#cards + 1] = card
    end

    return UI.ScrollView {
        width = "100%", height = "100%",
        children = {
            UI.Panel {
                width = "100%", padding = 8,
                children = {
                    UI.Label { text = "选择战斗风格", fontSize = 18, fontColor = C.GOLD, marginBottom = 6 },
                    UI.Label {
                        text = "选择一种战斗风格来定义你的战斗方式。",
                        fontSize = 13, fontColor = C.TEXT_DIM, marginBottom = 12,
                    },
                    table.unpack(cards),
                },
            },
        },
    }
end

-- ============================================================================
-- Step dispatcher
-- ============================================================================

local STEP_BUILDERS = {
    features        = BuildFeaturesStep,
    hp              = BuildHPStep,
    subclass        = BuildSubclassStep,
    subclass_extra  = BuildSubclassExtraStep,
    asi             = BuildASIStep,
    spells          = BuildSpellsStep,
    multiclass_prof = BuildMulticlassProfStep,
    fighting_style  = BuildFightingStyleStep,
}

-- ============================================================================
-- Rebuild
-- ============================================================================

--- 只刷新侧栏和右侧详情面板（不重建步骤内容）
RefreshPanels = function()
    if sidebarContainer_ then
        sidebarContainer_:ClearChildren()
        sidebarContainer_:AddChild(BuildSidebar())
    end
    if detailContainer_ then
        detailContainer_:ClearChildren()
        local step = steps_[currentStep_]
        local detailBuilder = step and DETAIL_BUILDERS[step.id]
        if detailBuilder then
            detailContainer_:AddChild(detailBuilder())
        end
    end
end

function RebuildStep()
    if not stepContainer_ then return end

    -- 保存当前 ScrollView 滚动位置（避免重建后跳回顶部）
    local savedScrollX, savedScrollY = 0, 0
    if stepScrollView_ then
        savedScrollX, savedScrollY = stepScrollView_:GetScroll()
    end

    stepContainer_:ClearChildren()
    stepScrollView_ = nil

    local step = steps_[currentStep_]
    if not step then return end

    local builder = STEP_BUILDERS[step.id]
    if builder then
        stepContainer_:AddChild(builder())
    else
        stepContainer_:AddChild(UI.Label {
            text = "未知步骤: " .. (step.id or "?"),
            fontSize = 14, fontColor = C.DANGER,
        })
    end

    -- 恢复滚动位置到新的 ScrollView
    if stepScrollView_ and (savedScrollX ~= 0 or savedScrollY ~= 0) then
        stepScrollView_:SetScrollDirect(savedScrollX, savedScrollY)
    end

    -- Refresh sidebar
    if sidebarContainer_ then
        sidebarContainer_:ClearChildren()
        sidebarContainer_:AddChild(BuildSidebar())
    end

    -- Refresh detail panel (right column)
    if detailContainer_ then
        detailContainer_:ClearChildren()
        local detailBuilder = step and DETAIL_BUILDERS[step.id]
        if detailBuilder then
            detailContainer_:AddChild(detailBuilder())
        end
    end
end

function RebuildAll()
    if not root_ then return end
    root_:ClearChildren()

    stepContainer_ = UI.Panel {
        width = "100%", flexGrow = 1, flexShrink = 1, flexBasis = 0,
    }
    sidebarContainer_ = UI.Panel { width = "100%" }
    detailContainer_ = UI.Panel { width = "100%", padding = 10 }

    root_:AddChild(BuildStepIndicator())

    -- Three-column layout (same as CharBuilderScreen)
    root_:AddChild(UI.Panel {
        flexDirection = "row", flexGrow = 1, flexBasis = 0,
        children = {
            -- Left: character summary
            UI.Panel {
                width = 160, backgroundColor = C.BG_MID,
                borderRightWidth = 1, borderColor = C.BORDER,
                children = { sidebarContainer_ },
            },
            -- Center: step content
            UI.Panel {
                flexGrow = 1, flexBasis = 0,
                padding = 16,
                children = { stepContainer_ },
            },
            -- Right: detail panel
            UI.ScrollView {
                width = 240, backgroundColor = C.BG_MID,
                borderLeftWidth = 1, borderColor = C.BORDER,
                padding = 0,
                children = { detailContainer_ },
            },
        },
    })

    root_:AddChild(BuildBottomBar())

    -- Fill step content
    RebuildStep()
end

-- ============================================================================
-- Finish level-up
-- ============================================================================

function LevelUpScreen._finishLevelUp()
    -- Apply level-up
    char_:applyLevelUp(classId_, choices_)

    -- Save
    SaveManager.SaveCharacter(char_)

    -- Compute result summary
    local newComp = char_.computed or {}
    local newHP = newComp.hp or 0
    local hpGain = newHP - preHP_
    local features = char_:getNewFeatures(classId_, newClassLevel_)
    local featNames = {}
    for _, f in ipairs(features) do
        if not f.isProfBonus and not f.isSpellSlot then
            featNames[#featNames + 1] = f.name
        end
    end

    local classData = Classes.get(classId_)
    local className = classData and classData.name or classId_

    -- Show completion toast
    local featsStr = #featNames > 0 and ("\n新特性：" .. table.concat(featNames, "、")) or ""
    UI.Toast.Show(string.format(
        "升级完成！%s Lv.%d → Lv.%d\nHP: %d → %d (+%d)%s",
        className, newClassLevel_ - 1, newClassLevel_, preHP_, newHP, hpGain, featsStr
    ), { variant = "success", duration = 3 })

    -- Return to library
    SM.switchTo("CharLibrary")
end

-- ============================================================================
-- Lifecycle
-- ============================================================================

--- params: { charId, classId, newClassLevel, isNewClass }
function LevelUpScreen.Init(params)
    SM.restoreBackgroundViewport()
    params = params or {}

    charId_ = params.charId
    classId_ = params.classId
    newClassLevel_ = params.newClassLevel or 1
    isNewClass_ = params.isNewClass or false
    currentStep_ = 1
    choices_ = {}
    asiMode_ = "asi"
    asiAlloc_ = {0,0,0,0,0,0}
    selectedFeatId_ = nil
    featAbilityChoice_ = nil
    newSpellPicks_ = {}

    -- Load character (SaveManager should already be initialized from CharLibrary)
    char_ = SaveManager.LoadCharacter(charId_)
    if not char_ then
        print("[LevelUpScreen] ERROR: could not load character " .. tostring(charId_))
        SM.switchTo("CharLibrary")
        return
    end
    char_:recalculate()

    -- Snapshot pre-upgrade state
    preHP_ = char_.computed and char_.computed.hp or 0
    preLevel_ = char_:getCharacterLevel()

    -- Generate steps
    steps_ = char_:getLevelUpSteps(classId_, newClassLevel_, isNewClass_)

    -- Mark conditional steps as hidden initially (subclass_extra)
    for _, step in ipairs(steps_) do
        if step.conditional then
            step._hidden = true
        end
    end

    -- Skip past any initial hidden steps
    while currentStep_ <= #steps_ and steps_[currentStep_].conditional and steps_[currentStep_]._hidden do
        currentStep_ = currentStep_ + 1
    end

    root_ = UI.Panel {
        width = "100%", height = "100%",
        backgroundColor = C.BG_DARK,
    }
    UI.SetRoot(root_, true)
    RebuildAll()

    print(string.format("[LevelUpScreen] 升级向导: %s %d→%d, %d步",
        classId_, (newClassLevel_ - 1), newClassLevel_, #steps_))
end

function LevelUpScreen.Shutdown()
    char_ = nil
    charId_ = nil
    classId_ = nil
    newClassLevel_ = nil
    isNewClass_ = false
    steps_ = {}
    currentStep_ = 1
    choices_ = {}
    root_ = nil
    stepContainer_ = nil
    sidebarContainer_ = nil
    detailContainer_ = nil
    stepScrollView_ = nil
    preHP_ = 0
    preLevel_ = 0
    asiMode_ = "asi"
    asiAlloc_ = {0,0,0,0,0,0}
    selectedFeatId_ = nil
    featAbilityChoice_ = nil
    newSpellPicks_ = {}
    print("[LevelUpScreen] 升级向导已卸载")
end

return LevelUpScreen
