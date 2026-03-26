---============================================================
--- TurnManager - 回合管理器
--- 管理先攻顺序、当前行动权、回合推进
---============================================================

local BattleBase = require("battle.BattleBase")
local StartTurnStep = require("battle.rule.steps.StartTurnStep")
local EndTurnStep = require("battle.rule.steps.EndTurnStep")

local TurnManager = {}

---@return table
function TurnManager.new()
    local tm = {
        _type = "TurnManager",
        instanceId = BattleBase.nextId(),
        _order = {},        -- Entity[] 按先攻排序
        _currentIndex = 0,  -- 当前行动者索引（1-based，0=未开始）
        _roundNumber = 0,   -- 当前回合轮次
        _turnEnding = false, -- 当前行动者是否请求结束回合
        _started = false,   -- 战斗是否已开始
    }

    --- 初始化先攻顺序（传入所有实体，按先攻 + DEX mod 排序）
    ---@param entities table[] Entity[]
    ---@param rng table BattleRNG
    function tm:init(entities, rng)
        -- 为每个实体掷先攻
        local initiatives = {}
        for _, entity in ipairs(entities) do
            if entity.isAlive then
                local char = entity:character()
                local roll = rng:roll(20)
                local dexMod = char and char.attribModifiers[BattleBase.AbilityIndex.DEX] or 0
                local initValue = roll + (char and char.initiative or dexMod)
                table.insert(initiatives, {
                    entity = entity,
                    value = initValue,
                    dexMod = dexMod,
                    roll = roll,
                })
            end
        end

        -- 按先攻值降序排序（相同时 DEX mod 高的优先）
        table.sort(initiatives, function(a, b)
            if a.value ~= b.value then
                return a.value > b.value
            end
            return a.dexMod > b.dexMod
        end)

        self._order = {}
        for _, init in ipairs(initiatives) do
            table.insert(self._order, init.entity)
        end
        self._currentIndex = 0
        self._roundNumber = 0
        self._started = false
    end

    --- 获取当前行动的实体
    ---@return table|nil Entity
    function tm:currentEntity()
        if self._currentIndex < 1 or self._currentIndex > #self._order then
            return nil
        end
        return self._order[self._currentIndex]
    end

    --- 请求结束当前行动者的回合
    ---@param entity table Entity
    function tm:requestTurnEnd(entity)
        local current = self:currentEntity()
        if current and current.instanceId == entity.instanceId then
            self._turnEnding = true
        end
    end

    --- 开始战斗的第一个回合
    ---@param ruleEngine table RuleEngine
    function tm:startFirstTurn(ruleEngine)
        if self._started then return end
        self._started = true
        self._roundNumber = 1
        self._currentIndex = 1

        -- 跳过已死亡实体
        self:_skipDead()

        local current = self:currentEntity()
        if current then
            ruleEngine:enqueue(StartTurnStep.new(current), self.instanceId)
        end
    end

    --- 尝试推进回合（每帧末调用）
    --- 条件：当前行动者已请求结束 + CommandQueue/RuleEngine 都为空
    ---@param ruleEngine table RuleEngine
    ---@param commandSystem table CommandSystem
    function tm:tryAdvance(ruleEngine, commandSystem)
        if not self._started then return end
        if not self._turnEnding then return end
        if not ruleEngine:isEmpty() then return end
        if not commandSystem:isEmpty() then return end

        -- 结束当前回合
        local current = self:currentEntity()
        if current then
            ruleEngine:enqueue(EndTurnStep.new(current), self.instanceId)
        end

        -- 推进到下一个存活实体
        self._turnEnding = false
        self._currentIndex = self._currentIndex + 1

        -- 轮次循环
        if self._currentIndex > #self._order then
            self._currentIndex = 1
            self._roundNumber = self._roundNumber + 1
        end

        -- 跳过已死亡实体
        self:_skipDead()

        -- 开始新回合
        local next = self:currentEntity()
        if next then
            ruleEngine:enqueue(StartTurnStep.new(next), self.instanceId)
        end
    end

    --- 跳过已死亡的实体（最多遍历一轮）
    function tm:_skipDead()
        local count = #self._order
        local checked = 0
        while checked < count do
            local current = self:currentEntity()
            if not current then break end
            if current.isAlive then break end
            self._currentIndex = self._currentIndex + 1
            if self._currentIndex > count then
                self._currentIndex = 1
                self._roundNumber = self._roundNumber + 1
            end
            checked = checked + 1
        end
    end

    --- 获取当前轮次号
    ---@return number
    function tm:getRoundNumber()
        return self._roundNumber
    end

    --- 获取先攻顺序
    ---@return table[]
    function tm:getOrder()
        return self._order
    end

    --- 检查是否所有某一方都已死亡
    ---@param team string
    ---@return boolean
    function tm:isTeamDefeated(team)
        for _, entity in ipairs(self._order) do
            if entity.team == team and entity.isAlive then
                return false
            end
        end
        return true
    end

    return tm
end

return TurnManager
