---============================================================
--- OpportunityAttackSystem - 借机攻击系统
--- 订阅 MoveEvent，检测实体离开敌方威胁范围时触发 AoO
---
--- D&D 5e 规则:
---   - 离开威胁范围（欧几里得距离 ≤ reach+0.5）时触发
---   - 消耗 1 次反应，执行 1 次近战攻击
---   - 失能/眩晕/麻痹等状态无法触发
---   - Disengage 条件阻止触发
---============================================================

local BattleBase = require("battle.BattleBase")
local OpportunityAttackCommand = require("battle.command.OpportunityAttackCommand")

local OpportunityAttackSystem = {}

--- 欧几里得距离（策划案 §3.1.2 要求）
---@param x1 number
---@param y1 number
---@param x2 number
---@param y2 number
---@return number
local function gridDist(x1, y1, x2, y2)
    local dx = x1 - x2
    local dy = y1 - y2
    return math.sqrt(dx * dx + dy * dy)
end

--- 获取实体的威胁范围（reach）
--- 武器无显式 reach 字段，所有近战武器默认 reach = 1
---@param entity table Entity
---@return number
local function getReach(entity)
    local char = entity:character()
    if char and char.weaponId then
        local weapons = require("battle.data.weapons")
        local weapon = weapons[char.weaponId]
        if weapon and weapon.reach then
            return weapon.reach
        end
    end
    return 1 -- 默认近战威胁范围 = 1 格
end

--- 获取实体装备的近战武器数据
---@param entity table Entity
---@return table|nil weapon data, or nil if no melee weapon
local function getMeleeWeapon(entity)
    local char = entity:character()
    if not char then return nil end

    if char.weaponId then
        local weapons = require("battle.data.weapons")
        local weapon = weapons[char.weaponId]
        if weapon and weapon.range == "melee" then
            return weapon
        end
    end

    -- 无武器时检查 damageDice 是否存在（天然武器/徒手攻击）
    if char.damageDice then
        return {
            name = "徒手攻击",
            range = "melee",
            damage = char.damageDice,
        }
    end

    return nil
end

--- 检查实体是否处于失能状态（无法发起借机攻击）
---@param entity table Entity
---@return boolean true = 失能，不可触发 AoO
local function isIncapacitated(entity)
    local conditions = entity:conditions()
    if not conditions then return false end

    -- 检查失能类状态
    local incapTypes = { "Incapacitated", "Stunned", "Paralyzed", "Unconscious", "Petrified" }
    for _, condType in ipairs(incapTypes) do
        if conditions:findByType(condType) then
            return true
        end
    end
    return false
end

--- 检查移动者是否有 Disengage 条件（撤离不触发 AoO）
---@param mover table Entity
---@return boolean
local function hasDisengage(mover)
    local conditions = mover:conditions()
    if not conditions then return false end
    return conditions:findByType("Disengage") ~= nil
end

--- 初始化借机攻击系统
--- 在 BattleWorld:init() 中调用
---@param world table BattleWorld
function OpportunityAttackSystem.init(world)
    world.eventBus:subscribe("MoveEvent", function(event)
        -- MoveStep 已内联处理 AoO，跳过已处理的事件
        if event.aoOHandled then return end

        local mover = event.mover
        local fromX, fromY = event.fromX, event.fromY
        local toX, toY = event.toX, event.toY

        -- Disengage 阻止所有 AoO
        if hasDisengage(mover) then return end

        -- 遍历所有存活实体，检测谁可以发起借机攻击
        for _, entity in ipairs(world:getAliveEntities()) do
            -- 跳过自身
            if entity.instanceId == mover.instanceId then
                goto continue
            end

            -- 跳过友方
            if entity.team == mover.team then
                goto continue
            end

            -- 跳过失能实体
            if isIncapacitated(entity) then
                goto continue
            end

            -- 检查反应是否可用
            local res = entity:battleRes()
            if not res or res.reactionLeft <= 0 then
                goto continue
            end

            -- 检查是否持有近战武器
            local meleeWeapon = getMeleeWeapon(entity)
            if not meleeWeapon then
                goto continue
            end

            -- 核心判定：移动前在威胁范围内，移动后不在威胁范围内
            local pos = entity:position()
            if not pos then
                goto continue
            end

            local reach = getReach(entity)
            local distBefore = gridDist(pos.gridX, pos.gridY, fromX, fromY)
            local distAfter = gridDist(pos.gridX, pos.gridY, toX, toY)
            -- +0.5 容差: 对角线邻居 (√2≈1.414) 也在 reach=1 的威胁范围内
            local threshold = reach + 0.5

            if distBefore <= threshold and distAfter > threshold then
                -- 触发借机攻击！
                local aoCmd = OpportunityAttackCommand.new(entity, mover, meleeWeapon)
                world.commandSystem:enqueue(aoCmd)

                world.logger:info(string.format(
                    "⚔ 借机攻击: %s 对离开威胁范围的 %s 发起借机攻击",
                    entity.name, mover.name
                ))
                world:log(string.format("借机攻击! %s 对离开威胁范围的 %s 发起攻击",
                    entity.name, mover.name))
            end

            ::continue::
        end
    end)
end

return OpportunityAttackSystem
