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

    return entity
end

--- 从数据模板创建 Entity（阶段三完善，目前简化版）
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

return Entity
