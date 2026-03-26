---============================================================
--- CounterCommand - 反制命令基类
--- 成功执行时将目标 DeclareCommand 标记为 Rejected
---============================================================

local BattleBase = require("battle.BattleBase")

local CounterCommand = {}

---@param counteredDecl table DeclareCommand 被反制的声明
---@return table IBattleCommand
function CounterCommand.new(counteredDecl)
    local cmd = {
        _type = "CounterCommand",
        instanceId = BattleBase.nextId(),
        counteredDecl = counteredDecl,
        root = counteredDecl.root,
    }

    function cmd:execute(world, logger)
        -- 将目标声明标记为 Rejected
        self.counteredDecl.state = BattleBase.DeclareState.REJECTED
        logger:info(string.format(
            "Counter 成功: %s 的 %s 被反制",
            self.counteredDecl.sourceEntity.name,
            self.counteredDecl.content._type
        ))
    end

    return cmd
end

return CounterCommand
