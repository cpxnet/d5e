---============================================================
--- Entity - 纯数据容器
--- 通过 Component 组合能力，自身不承载业务逻辑
---============================================================

local BattleBase = require("battle.BattleBase")

local Entity = {}

---@param name string
---@param team string "player"|"enemy"|"neutral"
---@return table
function Entity.new(name, team)
    local entity = {
        _type = "Entity",
        instanceId = BattleBase.nextId(),
        name = name or "Unknown",
        team = team or "neutral",
        components = {},
        isAlive = true,
    }

    --- 挂载组件
    ---@param comp table
    function entity:addComponent(comp)
        self.components[comp._type] = comp
        comp.owner = self
    end

    --- 获取组件（返回 nil 表示该实体没有此能力）
    ---@param compType string
    ---@return table|nil
    function entity:get(compType)
        return self.components[compType]
    end

    -- 快捷访问常用组件
    function entity:health()     return self.components["HealthComp"] end
    function entity:position()   return self.components["PositionComp"] end
    function entity:character()  return self.components["CharacterComp"] end
    function entity:battleRes()  return self.components["BattleResComp"] end
    function entity:casterRes()  return self.components["CasterResComp"] end
    function entity:conditions() return self.components["ConditionComp"] end
    function entity:classRes()   return self.components["ClassResComp"] end

    --- 便捷访问 3D 场景节点（VFX 代理兼容）
    --- VFX 函数期望 entity.node，此属性委托到 PositionComp.node
    --- 同时在 entity._node 保存一份引用，确保 metatable 失效时也能取到
    ---@type Node|nil
    entity._node = nil  -- 直接字段（_node），不会被 metatable 拦截

    -- 通过 __index/__newindex 元方法让 entity.node 工作
    -- 同时同步 _node 和 PositionComp.node
    local entityMT = {
        __index = function(t, k)
            if k == "node" then
                -- 优先从 PositionComp 取，回退到 _node
                local pos = t:position()
                local n = pos and pos.node or nil
                if not n then n = rawget(t, "_node") end
                return n
            end
        end,
        __newindex = function(t, k, v)
            if k == "node" then
                -- 同步写入 PositionComp.node 和 _node
                local pos = t:position()
                if pos then pos.node = v end
                rawset(t, "_node", v)
            else
                rawset(t, k, v)
            end
        end,
    }
    setmetatable(entity, entityMT)

    return entity
end

--- 从数据模板创建 Entity（旧接口，兼容 BCC:toBattleTemplate() 输出）
---@param template table
---@return table
function Entity.fromTemplate(template)
    local HealthComp     = require("battle.components.HealthComp")
    local PositionComp   = require("battle.components.PositionComp")
    local CharacterComp  = require("battle.components.CharacterComp")
    local BattleResComp  = require("battle.components.BattleResComp")
    local ConditionComp  = require("battle.components.ConditionComp")
    local CasterResComp  = require("battle.components.CasterResComp")

    local entity = Entity.new(template.name, template.team)

    entity:addComponent(CharacterComp.new(template))
    entity:addComponent(HealthComp.new(template.hpMax or 10))
    entity:addComponent(PositionComp.new(template.startX or 0, template.startY or 0))
    entity:addComponent(BattleResComp.new(template.speed or 6))
    entity:addComponent(ConditionComp.new())

    if template.spellSlots then
        entity:addComponent(CasterResComp.new(template.spellSlots))
    end

    return entity
end

--- 从 CharacterSnapshot 创建 Entity（新接口，直接消费 BCC:recalculate() + 元信息）
--- snapshot 结构 = BCC:toBattleTemplate() 输出（已包含所有 Snapshot 字段）
---@param snapshot table  BCC:toBattleTemplate() 的完整输出
---@param startX number|nil
---@param startY number|nil
---@return table
function Entity.fromSnapshot(snapshot, startX, startY)
    local HealthComp     = require("battle.components.HealthComp")
    local PositionComp   = require("battle.components.PositionComp")
    local CharacterComp  = require("battle.components.CharacterComp")
    local BattleResComp  = require("battle.components.BattleResComp")
    local ConditionComp  = require("battle.components.ConditionComp")
    local CasterResComp  = require("battle.components.CasterResComp")
    local ClassResComp   = require("battle.components.ClassResComp")

    local entity = Entity.new(snapshot.name, snapshot.team or "player")

    -- CharacterComp: 传入完整 snapshot，新增字段自动被 CharacterComp.new() 读取
    entity:addComponent(CharacterComp.new(snapshot))

    -- HealthComp: 带 hpMaxBase
    entity:addComponent(HealthComp.new(snapshot.hpMax or 10, {
        hpMaxBase = snapshot.hpMax,
    }))

    -- PositionComp
    entity:addComponent(PositionComp.new(startX or 0, startY or 0))

    -- BattleResComp
    entity:addComponent(BattleResComp.new(snapshot.speed or 6))

    -- ConditionComp
    entity:addComponent(ConditionComp.new())

    -- CasterResComp (if has spell slots)
    if snapshot.spellSlots and #snapshot.spellSlots > 0 then
        entity:addComponent(CasterResComp.new(snapshot.spellSlots))
    end

    -- ClassResComp (if has class resources)
    if snapshot.classResources and #snapshot.classResources > 0 then
        entity:addComponent(ClassResComp.new(snapshot.classResources))
    end

    return entity
end

return Entity
