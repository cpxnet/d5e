---============================================================
--- DamageTypes - 伤害类型共享模块
--- 代码内部统一使用英文 key，UI 显示翻译为 PHB5R 中文
--- 权威来源: docs/dnd_glossary.md §伤害类型 (Damage Types)
---============================================================

local DamageTypes = {}

--- 英文 → PHB5R 中文（UI 显示用）
DamageTypes.CN = {
    slashing    = "挥砍",
    piercing    = "穿刺",
    bludgeoning = "钝击",
    fire        = "火焰",
    cold        = "冷冻",
    lightning   = "闪电",
    thunder     = "雷鸣",
    acid        = "强酸",
    poison      = "毒素",
    necrotic    = "黯蚀",
    radiant     = "光耀",
    force       = "力场",
    psychic     = "心灵",
}

--- 伤害类型 → NanoVG 显示颜色 (0~255 RGB)
DamageTypes.COLOR = {
    slashing    = {240, 240, 240},  -- 物理: 白色
    piercing    = {240, 240, 240},
    bludgeoning = {240, 240, 240},
    fire        = {255, 120,  30},  -- 橙色
    cold        = {130, 220, 255},  -- 冰蓝
    lightning   = {255, 255,  80},  -- 亮黄
    thunder     = {160,  80, 220},  -- 紫色
    acid        = {180, 220,  40},  -- 黄绿
    poison      = { 80, 200,  60},  -- 绿色
    necrotic    = {150,  50, 200},  -- 暗紫
    radiant     = {255, 215,  60},  -- 金色
    force       = {120, 200, 255},  -- 青色
    psychic     = {200, 100, 255},  -- 粉紫
}

--- 伤害类型 → 3D VFX 颜色 (0~1 浮点)
DamageTypes.COLOR_3D = {
    fire        = {1.0, 0.4, 0.1},
    lightning   = {0.4, 0.7, 1.0},
    cold        = {0.5, 0.8, 1.0},
    force       = {0.5, 0.8, 1.0},
    -- 未列出的类型使用默认紫色
}

--- 中文 → 英文反向映射（过渡期兼容，支持中英文混合输入）
---@type table<string, string>
DamageTypes.EN = {}
for eng, cn in pairs(DamageTypes.CN) do
    DamageTypes.EN[cn] = eng
end

--- 将任意格式的伤害类型标准化为英文 key
---@param dmgType string|nil 英文或中文伤害类型
---@return string|nil 英文 key，无法识别时返回原值
local function normalize(dmgType)
    if not dmgType then return nil end
    -- 已经是英文 key
    if DamageTypes.COLOR[dmgType] then return dmgType end
    -- 中文 → 英文
    return DamageTypes.EN[dmgType] or dmgType
end

--- 获取中文名称，缺省返回英文原值
---@param engType string
---@return string
function DamageTypes.toCN(engType)
    return DamageTypes.CN[engType] or engType
end

--- 获取 NanoVG UI 颜色 (r, g, b 0~255)，缺省返回红色
--- 支持英文和中文伤害类型输入
---@param dmgType string|nil 英文或中文伤害类型
---@return number, number, number
function DamageTypes.getColor(dmgType)
    local key = normalize(dmgType)
    local c = key and DamageTypes.COLOR[key]
    if c then return c[1], c[2], c[3] end
    return 255, 60, 60
end

--- 获取 3D VFX 颜色 (r, g, b 0~1)，缺省返回紫色
--- 支持英文和中文伤害类型输入
---@param dmgType string|nil 英文或中文伤害类型
---@return number, number, number
function DamageTypes.getColor3D(dmgType)
    local key = normalize(dmgType)
    local c = key and DamageTypes.COLOR_3D[key]
    if c then return c[1], c[2], c[3] end
    return 0.6, 0.3, 1.0
end

return DamageTypes
