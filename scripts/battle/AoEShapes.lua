---============================================================
--- AoEShapes - AOE 区域形状几何计算模块
--- 纯几何模块：输入形状参数（格子单位），返回受影响的格子列表
---
--- 支持 6 种 D&D 5e AOE 形状:
---   sphere    - 球形: 以指定点为中心, 指定半径
---   cone      - 锥形: 以施法者为起点, 53.13° 扇形, 指定长度
---   line      - 线形: 从施法者出发的矩形, 指定长宽
---   cube      - 立方: 以指定点为中心, 指定边长
---   emanation - 发散: 以施法者为中心的圆形, 一般不含施法者
---   cylinder  - 柱形: 等同球形(2D 网格下投影相同)
---
--- 所有距离参数单位为"格"(1格=5尺)
--- 所有坐标参数为网格坐标(1-based)
---============================================================

local AoEShapes = {}

-- 网格边界（由外部设置，默认值）
AoEShapes.COLS = 10
AoEShapes.ROWS = 14

--- 设置网格边界
---@param cols number
---@param rows number
function AoEShapes.SetBounds(cols, rows)
    AoEShapes.COLS = cols
    AoEShapes.ROWS = rows
end

-- ============================================================================
-- 内部工具
-- ============================================================================

--- 欧几里得距离
local function distance(x1, z1, x2, z2)
    local dx = x1 - x2
    local dz = z1 - z2
    return math.sqrt(dx * dx + dz * dz)
end

--- D&D 网格范围判断 (含 0.5 格容差，覆盖对角线)
local function inRange(x1, z1, x2, z2, range)
    return distance(x1, z1, x2, z2) <= range + 0.5
end

--- 坐标是否在网格边界内
local function inBounds(x, z)
    return x >= 1 and x <= AoEShapes.COLS and z >= 1 and z <= AoEShapes.ROWS
end

--- 计算方向向量 (从 origin 到 target, 归一化)
---@param ox number 起点 X
---@param oz number 起点 Z
---@param tx number 目标 X
---@param tz number 目标 Z
---@return number dx, number dz 归一化方向
local function normalizeDir(ox, oz, tx, tz)
    local dx = tx - ox
    local dz = tz - oz
    local len = math.sqrt(dx * dx + dz * dz)
    if len < 0.001 then
        return 0, 1  -- 默认向前(+Z)
    end
    return dx / len, dz / len
end

-- ============================================================================
-- 形状计算函数
-- ============================================================================

--- 球形/柱形: 以 (cx, cz) 为中心, radius 为半径的圆
---@param cx number 中心格 X
---@param cz number 中心格 Z
---@param radius number 半径(格)
---@param opts table|nil { excludeCenter = bool }
---@return table tiles { {x=, z=}, ... }
function AoEShapes.Sphere(cx, cz, radius, opts)
    opts = opts or {}
    local tiles = {}
    local excludeCenter = opts.excludeCenter or false

    for x = 1, AoEShapes.COLS do
        for z = 1, AoEShapes.ROWS do
            if inRange(cx, cz, x, z, radius) then
                if not (excludeCenter and x == cx and z == cz) then
                    tiles[#tiles + 1] = { x = x, z = z }
                end
            end
        end
    end
    return tiles
end

--- 柱形: 2D 网格下投影等同球形
AoEShapes.Cylinder = AoEShapes.Sphere

--- 锥形: 以 (ox, oz) 为起点, 朝 (tx, tz) 方向, 53.13° 扇形
---@param ox number 施法者位置 X
---@param oz number 施法者位置 Z
---@param tx number 目标方向点 X
---@param tz number 目标方向点 Z
---@param length number 锥形长度(格)
---@param opts table|nil { halfAngle = number(度), excludeCaster = bool }
---@return table tiles
function AoEShapes.Cone(ox, oz, tx, tz, length, opts)
    opts = opts or {}
    local halfAngle = (opts.halfAngle or 26.565) -- 53.13° / 2
    local halfAngleRad = math.rad(halfAngle)
    local cosHalf = math.cos(halfAngleRad)
    local excludeCaster = opts.excludeCaster ~= false  -- 默认排除施法者

    local dirX, dirZ = normalizeDir(ox, oz, tx, tz)

    local tiles = {}
    for x = 1, AoEShapes.COLS do
        for z = 1, AoEShapes.ROWS do
            if excludeCaster and x == ox and z == oz then
                goto continue
            end
            -- 计算该格相对施法者的向量
            local vx = x - ox
            local vz = z - oz
            local dist = math.sqrt(vx * vx + vz * vz)
            if dist < 0.001 then goto continue end

            -- 距离检查 (含 0.5 容差)
            if dist > length + 0.5 then goto continue end

            -- 角度检查: cos(夹角) >= cos(halfAngle) 则在扇形内
            local dot = (vx * dirX + vz * dirZ) / dist
            if dot >= cosHalf then
                tiles[#tiles + 1] = { x = x, z = z }
            end

            ::continue::
        end
    end
    return tiles
end

--- 线形: 从 (ox, oz) 出发, 朝 (tx, tz) 方向的矩形
--- 长度 = length 格, 宽度 = width 格 (以中心线为对称轴)
---@param ox number 施法者位置 X
---@param oz number 施法者位置 Z
---@param tx number 目标方向点 X
---@param tz number 目标方向点 Z
---@param length number 线形长度(格)
---@param width number 线形宽度(格)
---@param opts table|nil { excludeCaster = bool }
---@return table tiles
function AoEShapes.Line(ox, oz, tx, tz, length, width, opts)
    opts = opts or {}
    local excludeCaster = opts.excludeCaster ~= false

    local dirX, dirZ = normalizeDir(ox, oz, tx, tz)
    -- 法线方向 (垂直于行进方向)
    local perpX = -dirZ
    local perpZ = dirX
    local halfWidth = width / 2

    local tiles = {}
    for x = 1, AoEShapes.COLS do
        for z = 1, AoEShapes.ROWS do
            if excludeCaster and x == ox and z == oz then
                goto continue
            end

            local vx = x - ox
            local vz = z - oz

            -- 投影到行进方向 (纵向距离)
            local forward = vx * dirX + vz * dirZ
            -- 投影到法线方向 (横向距离)
            local lateral = math.abs(vx * perpX + vz * perpZ)

            -- 格子中心在矩形内 (含 0.5 容差)
            if forward >= -0.5 and forward <= length + 0.5 and lateral <= halfWidth + 0.5 then
                if inBounds(x, z) then
                    tiles[#tiles + 1] = { x = x, z = z }
                end
            end

            ::continue::
        end
    end
    return tiles
end

--- 立方: 以 (cx, cz) 为中心, 边长 = sideLength 格的正方形
---@param cx number 中心格 X
---@param cz number 中心格 Z
---@param sideLength number 边长(格)
---@param opts table|nil { excludeCenter = bool }
---@return table tiles
function AoEShapes.Cube(cx, cz, sideLength, opts)
    opts = opts or {}
    local halfSide = sideLength / 2
    local excludeCenter = opts.excludeCenter or false

    local tiles = {}
    for x = 1, AoEShapes.COLS do
        for z = 1, AoEShapes.ROWS do
            local dx = math.abs(x - cx)
            local dz = math.abs(z - cz)
            -- 切比雪夫距离 + 0.5 容差
            if dx <= halfSide + 0.5 and dz <= halfSide + 0.5 then
                if not (excludeCenter and x == cx and z == cz) then
                    tiles[#tiles + 1] = { x = x, z = z }
                end
            end
        end
    end
    return tiles
end

--- 发散: 以施法者为中心的圆, 默认不含施法者
---@param cx number 施法者位置 X
---@param cz number 施法者位置 Z
---@param radius number 半径(格)
---@param opts table|nil { includeCaster = bool }
---@return table tiles
function AoEShapes.Emanation(cx, cz, radius, opts)
    opts = opts or {}
    local includeCaster = opts.includeCaster or false
    return AoEShapes.Sphere(cx, cz, radius, { excludeCenter = not includeCaster })
end

-- ============================================================================
-- 统一入口: 根据形状参数获取受影响格子
-- ============================================================================

--- 根据形状描述获取 AOE 覆盖的所有格子
---@param params table 形状参数
---   shape    string  "sphere"|"cone"|"line"|"cube"|"emanation"|"cylinder"
---   cx       number  效果中心/施法者 X (球/立方/柱/发散 用)
---   cz       number  效果中心/施法者 Z
---   tx       number  目标方向 X (锥/线 用)
---   tz       number  目标方向 Z (锥/线 用)
---   radius   number  半径(格) (球/柱/发散 用)
---   length   number  长度(格) (锥/线 用)
---   width    number  宽度(格) (线 用, 默认 1)
---   sideLength number 边长(格) (立方 用)
---   excludeCaster bool 排除施法者格 (默认 true for cone/line/emanation)
---   includeCaster bool 包含施法者格 (发散用, 默认 false)
---@return table tiles { {x=, z=}, ... }
function AoEShapes.GetAffectedTiles(params)
    local shape = params.shape or "sphere"

    if shape == "sphere" or shape == "cylinder" then
        return AoEShapes.Sphere(
            params.cx, params.cz,
            params.radius or 1,
            { excludeCenter = params.excludeCenter or false }
        )

    elseif shape == "cone" then
        return AoEShapes.Cone(
            params.cx, params.cz,
            params.tx, params.tz,
            params.length or 3,
            { excludeCaster = params.excludeCaster ~= false }
        )

    elseif shape == "line" then
        return AoEShapes.Line(
            params.cx, params.cz,
            params.tx, params.tz,
            params.length or 6,
            params.width or 1,
            { excludeCaster = params.excludeCaster ~= false }
        )

    elseif shape == "cube" then
        return AoEShapes.Cube(
            params.cx, params.cz,
            params.sideLength or 3,
            { excludeCenter = params.excludeCenter or false }
        )

    elseif shape == "emanation" then
        return AoEShapes.Emanation(
            params.cx, params.cz,
            params.radius or 1,
            { includeCaster = params.includeCaster or false }
        )

    else
        print(string.format("[AoEShapes] 未知形状: %s, 回退到球形", shape))
        return AoEShapes.Sphere(params.cx, params.cz, params.radius or 1)
    end
end

--- 尺 → 格 转换 (1格 = 5尺)
---@param feet number 尺
---@return number grids 格
function AoEShapes.FeetToGrids(feet)
    return math.floor(feet / 5)
end

--- 判断形状是否需要选择方向 (施法者为起点, 需要目标点确定方向)
---@param shape string
---@return boolean
function AoEShapes.NeedsDirection(shape)
    return shape == "cone" or shape == "line"
end

--- 判断形状是否以施法者为中心 (不需要选择落点)
---@param shape string
---@return boolean
function AoEShapes.IsCasterCentered(shape)
    return shape == "emanation"
end

--- 判断形状的中心是立方（需要选点但无半径概念）
---@param shape string
---@return boolean
function AoEShapes.IsCubeLike(shape)
    return shape == "cube"
end

return AoEShapes
