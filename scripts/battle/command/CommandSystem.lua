---============================================================
--- CommandSystem - 命令系统
--- 管理 CommandQueue + 裁决逻辑（AdjudicationPhase）
---============================================================

local BattleBase = require("battle.BattleBase")
local CommandQueue = require("battle.command.CommandQueue")
local DS = BattleBase.DeclareState

local CommandSystem = {}

---@return table
function CommandSystem.new()
    local sys = {
        _type = "CommandSystem",
        instanceId = BattleBase.nextId(),
        queue = CommandQueue.new(),
    }

    --- 入队
    ---@param cmd table IBattleCommand
    function sys:enqueue(cmd)
        self.queue:enqueue(cmd)
    end

    --- 执行本帧快照批次
    ---@param world table BattleWorld
    function sys:executeFrameBatch(world)
        self.queue:executeFrameBatch(world, world.logger)
    end

    --- AdjudicationPhase 裁决逻辑
    --- 遍历队列中的 DeclareCommand，处理状态流转
    ---@param world table BattleWorld
    function sys:adjudicate(world)
        local allCmds = self.queue:getAll()

        -- 第一遍：收集所有 declaring 状态的 Counter（它们指向某个 pending 声明）
        local declaringCounterTargets = {}  -- counteredDecl.instanceId → true

        for _, cmd in ipairs(allCmds) do
            if cmd._type == "DeclareCommand" and cmd.state == DS.DECLARING then
                -- 检查内容是否是 Counter 类型
                local content = cmd.content
                if content and (content._type == "CounterCommand"
                    or content._type == "CounterSpellCommand") then
                    declaringCounterTargets[content.counteredDecl.instanceId] = true
                end
            end
        end

        -- 第二遍：裁决 pending 状态的 Declare
        for _, cmd in ipairs(allCmds) do
            if cmd._type == "DeclareCommand" and cmd.state == DS.PENDING then
                if not declaringCounterTargets[cmd.instanceId] then
                    -- 没有 counter 正在 declaring → 批准
                    cmd.state = DS.APPROVED
                    world.logger:debug(string.format(
                        "Adjudicate: %s 的 %s → APPROVED",
                        cmd.sourceEntity.name, cmd.content._type
                    ))
                else
                    -- 有 counter 正在 declaring → 等待下一帧
                    world.logger:debug(string.format(
                        "Adjudicate: %s 的 %s → 等待反制裁决",
                        cmd.sourceEntity.name, cmd.content._type
                    ))
                end
            end
        end
    end

    --- 队列是否为空
    ---@return boolean
    function sys:isEmpty()
        return self.queue:isEmpty()
    end

    return sys
end

return CommandSystem
