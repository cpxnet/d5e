---============================================================
--- ClassResComp - 职业特性资源组件
--- 管理职业特性的限定使用次数（如 Second Wind、Action Surge、
--- Channel Divinity、Superiority Dice 等）
---============================================================

local BattleBase = require("battle.BattleBase")

local ClassResComp = {}

--- 从 classResources 数组创建组件
--- classResources: { { resourceId, usesMax, rechargeOn, diceSides?, ... }, ... }
---@param classResources table[]
---@return table
function ClassResComp.new(classResources)
    local resources = {} -- { [resourceId] = { usesLeft, usesMax, rechargeOn, ... } }

    for _, res in ipairs(classResources or {}) do
        resources[res.resourceId] = {
            resourceId = res.resourceId,
            classId = res.classId,
            subclassId = res.subclassId,
            featureId = res.featureId,
            featureName = res.featureName,
            usesLeft = res.usesMax,
            usesMax = res.usesMax,
            rechargeOn = res.rechargeOn,
            diceSides = res.diceSides,       -- superiority dice etc.
            hpFormula = res.hpFormula,        -- arcane ward etc.
            effects = res.effects,
        }
    end

    local comp = {
        _type = "ClassResComp",
        instanceId = BattleBase.nextId(),
        owner = nil,
        resources = resources,
    }

    --- 消耗一次资源，成功返回 true
    ---@param resourceId string
    ---@return boolean
    function comp:use(resourceId)
        local r = self.resources[resourceId]
        if r and r.usesLeft > 0 then
            r.usesLeft = r.usesLeft - 1
            return true
        end
        return false
    end

    --- 查询剩余次数
    ---@param resourceId string
    ---@return number
    function comp:getUsesLeft(resourceId)
        local r = self.resources[resourceId]
        return r and r.usesLeft or 0
    end

    --- 查询最大次数
    ---@param resourceId string
    ---@return number
    function comp:getUsesMax(resourceId)
        local r = self.resources[resourceId]
        return r and r.usesMax or 0
    end

    --- 获取资源详情
    ---@param resourceId string
    ---@return table|nil
    function comp:getResource(resourceId)
        return self.resources[resourceId]
    end

    --- 短休恢复：恢复所有 rechargeOn == "short_rest" 的资源
    function comp:onShortRest()
        for _, r in pairs(self.resources) do
            if r.rechargeOn == "short_rest" then
                r.usesLeft = r.usesMax
            end
        end
    end

    --- 长休恢复：恢复所有资源
    function comp:onLongRest()
        for _, r in pairs(self.resources) do
            r.usesLeft = r.usesMax
        end
    end

    --- 获取所有资源列表（用于 UI 显示等）
    ---@return table[]
    function comp:getAllResources()
        local list = {}
        for _, r in pairs(self.resources) do
            list[#list + 1] = r
        end
        return list
    end

    return comp
end

return ClassResComp
