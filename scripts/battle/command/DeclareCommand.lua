---============================================================
--- DeclareCommand - 两阶段提交声明命令
--- 状态流转: declaring → pending → approved/rejected
--- 所有主动能力必须经过 DeclareCommand 包装
---============================================================

local BattleBase = require("battle.BattleBase")
local DS = BattleBase.DeclareState

local DeclareCommand = {}

---@param sourceEntity table Entity 发起者
---@param contentCmd table IBattleCommand 真正要执行的内容
---@return table
function DeclareCommand.new(sourceEntity, contentCmd)
    local decl = {
        _type = "DeclareCommand",
        instanceId = BattleBase.nextId(),
        content = contentCmd,
        state = DS.DECLARING,
        sourceEntity = sourceEntity,
        root = nil,             -- 反制链根节点
        _counters = {},         -- 指向本声明的反制声明列表
    }
    decl.root = decl  -- 默认自己就是根

    function decl:execute(world, logger)
        if self.state == DS.DECLARING then
            -- 广播 DeclareEvent，进入 Pending
            world.eventBus:publish({
                _type = "DeclareEvent",
                instanceId = BattleBase.nextId(),
                declareCommand = self,
                sourceEntity = self.sourceEntity,
                contentType = self.content._type,
                needsPresentation = false,
            })
            self.state = DS.PENDING
            -- 重新入队等待裁决
            world.commandSystem:enqueue(self)
            logger:debug(string.format(
                "Declare [%s] by %s → PENDING (等待裁决)",
                self.content._type, self.sourceEntity.name
            ))

        elseif self.state == DS.PENDING then
            -- 还没被裁决，继续等待
            world.commandSystem:enqueue(self)

        elseif self.state == DS.APPROVED then
            -- 已批准，执行内容
            logger:info(string.format(
                "Declare APPROVED: %s 的 %s",
                self.sourceEntity.name, self.content._type
            ))
            self.content:execute(world, logger)

        elseif self.state == DS.REJECTED then
            -- 被反制，丢弃
            logger:info(string.format(
                "Declare REJECTED: %s 的 %s 被反制!",
                self.sourceEntity.name, self.content._type
            ))
            world.eventBus:publish({
                _type = "DeclareRejectedEvent",
                instanceId = BattleBase.nextId(),
                declareCommand = self,
                sourceEntity = self.sourceEntity,
                contentType = self.content._type,
                needsPresentation = true,
            })
        end
    end

    return decl
end

return DeclareCommand
