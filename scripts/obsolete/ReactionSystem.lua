-- ============================================================================
-- ReactionSystem.lua — 反应系统 (法术反制链核心)
-- Push/Pop 状态栈 + 触发检测 + 法术反制链 + AI 反制决策
-- ============================================================================

local DnD = require("DnDRules")
local Grid = require("BattleGrid")

local RS = {}

-- ============================================================================
-- 常量
-- ============================================================================
RS.COUNTERSPELL_RANGE = 12  -- 60ft = 12 格

-- ============================================================================
-- 状态栈
-- ============================================================================

-- 状态栈: 当法术反制打断当前施法时, Push 当前上下文, 新上下文入栈
-- 反制链解决完毕后 Pop 恢复
RS.stateStack = {}

-- 当前法术反制链
-- chain.layers[i] = { caster, spell, castLevel, target, type("original"|"counter"), resolvedResult }
RS.chain = nil

-- 等待玩家选择反制等级
RS.awaitingPlayerCounter = false
RS.pendingCounterer = nil        -- 等待操作的玩家角色
RS.pendingCounterSpell = nil     -- 法术反制法术数据
RS.pendingCounterTargetLayer = 0 -- 要反制的层索引

-- 回调 (由 BattleManager 设置)
RS.onChainStart = nil       -- function(chain)
RS.onChainUpdate = nil      -- function(chain)
RS.onChainEnd = nil          -- function(originalResult)
RS.onLog = nil               -- function(msg)
RS.onCharacterUpdate = nil   -- function(character)
RS.getCovenActive = nil      -- function() -> bool
RS.getCovenSlots = nil       -- function() -> table

-- ============================================================================
-- 初始化
-- ============================================================================

function RS.Reset()
    RS.stateStack = {}
    RS.chain = nil
    RS.awaitingPlayerCounter = false
    RS.pendingCounterer = nil
    RS.pendingCounterSpell = nil
    RS.pendingCounterTargetLayer = 0
    RS.pendingResolved = nil
    RS.pendingResolvedArg = nil
end

-- ============================================================================
-- 核心 API
-- ============================================================================

---检查一次施法是否会触发法术反制链
---DnD 5e 规则: 只有对立阵营可以反制; 两个队伍交替出牌
---反制失败 → 链终止, 原始法术生效
---反制成功 → 对方阵营可尝试反制该法术反制
---@param caster table 施法者
---@param spell table 法术数据
---@param castLevel number 施法等级
---@param target table|nil 目标
---@param allCharacters table 所有角色列表
---@param onResolved function(countered:boolean) 链解决后的回调
---@return boolean chainStarted 是否启动了法术反制链
function RS.CheckAndStartChain(caster, spell, castLevel, target, allCharacters, onResolved)
    -- 只有对方阵营可以反制
    local counters = RS.FindAvailableCounterers(caster, allCharacters)

    if #counters == 0 then
        return false  -- 没有人能反制, 法术正常生效
    end

    -- 启动法术反制链
    RS.chain = {
        layers = {
            {
                caster = caster,
                spell = spell,
                castLevel = castLevel,
                target = target,
                type = "original",
                resolved = false,
                countered = false,
            }
        },
        onResolved = onResolved,
        allCharacters = allCharacters,
    }

    RS.Log(string.format("⚡ %s 施放 %s (%d环)! 检测到 %d 名可用法术反制者",
        caster.name, spell.name, castLevel, #counters))

    if RS.onChainStart then
        RS.onChainStart(RS.chain)
    end

    -- 开始处理反制者 (只有对方阵营)
    RS.ProcessNextCounterer(counters, 1)
    return true
end

---查找所有可用的法术反制者 (只查找对立阵营!)
---DnD 5e: 不能反制队友的法术
---@param caster table 施法者
---@param allCharacters table
---@return table counters {character, spell, isCovenSpell}
function RS.FindAvailableCounterers(caster, allCharacters)
    local result = {}

    for _, c in ipairs(allCharacters) do
        -- 只有对方阵营可以法术反制 (不能反制队友)
        if c.team ~= caster.team and c.alive and c.hasReaction then
            -- 检查距离
            local dist = Grid.Distance(c.gridX, c.gridZ, caster.gridX, caster.gridZ)
            if dist <= RS.COUNTERSPELL_RANGE then
                -- 检查自身法术列表中的法术反制 (个人法术优先, 无位则回退集会法术)
                local csSpell, isCovenSpell = RS.FindCounterspell(c)
                if csSpell then
                    -- 检查法术位可用性
                    local hasSlot = false
                    if isCovenSpell then
                        -- 集会法术: 检查集会位
                        local covenActive = RS.getCovenActive and RS.getCovenActive() or false
                        local covenSlots = RS.getCovenSlots and RS.getCovenSlots() or nil
                        if covenActive and covenSlots and covenSlots[3] and covenSlots[3].cur > 0 then
                            hasSlot = true
                        end
                    else
                        hasSlot = DnD.HasSpellSlot(c, csSpell.level or 3)
                        -- 个人法术位不足时, 回退检查集会法术反制
                        if not hasSlot and c.covenSpells then
                            for _, s in ipairs(c.covenSpells) do
                                if s.isCounterspell then
                                    local covenActive = RS.getCovenActive and RS.getCovenActive() or false
                                    local covenSlots = RS.getCovenSlots and RS.getCovenSlots() or nil
                                    if covenActive and covenSlots and covenSlots[3] and covenSlots[3].cur > 0 then
                                        csSpell = s
                                        isCovenSpell = true
                                        hasSlot = true
                                    end
                                    break
                                end
                            end
                        end
                    end

                    if hasSlot then
                        table.insert(result, {
                            character = c,
                            spell = csSpell,
                            isCovenSpell = isCovenSpell,
                        })
                    end
                end
            end
        end
    end

    return result
end

---在角色的法术中查找法术反制
---@param character table
---@return table|nil spell, boolean isCovenSpell
function RS.FindCounterspell(character)
    -- 先查个人法术
    if character.spells then
        for _, s in ipairs(character.spells) do
            if s.isCounterspell then
                return s, false
            end
        end
    end
    -- 再查集会法术
    if character.covenSpells then
        for _, s in ipairs(character.covenSpells) do
            if s.isCounterspell then
                return s, true
            end
        end
    end
    return nil, false
end

-- ============================================================================
-- 反制者处理流程
-- DnD 5e 规则: 两个阵营交替出牌
--   A施法 → B阵营可反制 → 若反制成功 → A阵营可反制该法术反制 → ...
--   任何反制失败 → 链终止, 被反制的法术生效
--   无人反制 → 链终止, 最顶层法术生效
-- ============================================================================

---处理当前这一轮的反制者列表 (同一阵营的多个可选反制者)
---只要有一个人成功反制, 就转向对面阵营; 失败则链终止
---@param counters table 反制者列表 (同一阵营)
---@param index number 当前处理索引
function RS.ProcessNextCounterer(counters, index)
    -- 跳过已经没有反应的反制者
    while index <= #counters do
        local entry = counters[index]
        if entry.character.alive and entry.character.hasReaction then
            break
        end
        index = index + 1
    end

    if index > #counters then
        -- 该阵营没有人(愿意)反制 → 链终止, 解决链
        RS.ResolveChain()
        return
    end

    local entry = counters[index]
    local character = entry.character

    if character.team == "player" then
        -- 玩家角色: 弹出 Modal 让玩家选择
        RS.awaitingPlayerCounter = true
        RS.pendingCounterer = character
        RS.pendingCounterSpell = entry.spell
        RS.pendingCounterTargetLayer = #RS.chain.layers

        -- 存储剩余反制者以便跳过后继续 (同阵营下一个人)
        RS.pendingCountersList = counters
        RS.pendingCountersIndex = index

        if RS.onChainUpdate then
            RS.onChainUpdate(RS.chain)
        end
    else
        -- AI 角色: 自动决策
        local decision = RS.AICounterDecision(character, entry)
        if decision.doCounter then
            RS.ExecuteCounter(character, entry, decision.level, function(success)
                if not success then
                    -- 反制失败 → 链立即终止
                    RS.ResolveChain()
                else
                    -- 反制成功 → 对方阵营可以反制这个法术反制
                    RS.AfterSuccessfulCounter(character)
                end
            end)
        else
            -- AI 选择不反制, 继续同阵营下一个反制者
            RS.ProcessNextCounterer(counters, index + 1)
        end
    end
end

---反制成功后, 让对方阵营尝试反制
---@param counterer table 刚刚成功反制的角色
function RS.AfterSuccessfulCounter(counterer)
    -- 对方阵营 = counterer 的对立面, 即被反制者的队友
    local newCounters = RS.FindAvailableCounterers(counterer, RS.chain.allCharacters)
    if #newCounters > 0 then
        RS.ProcessNextCounterer(newCounters, 1)
    else
        -- 没人能反制 → 链终止
        RS.ResolveChain()
    end
end

-- ============================================================================
-- 玩家操作接口
-- ============================================================================

---玩家选择反制等级
---@param level number 法术位等级 (3-9)
function RS.PlayerSelectCounterLevel(level)
    if not RS.awaitingPlayerCounter then return end
    if not RS.pendingCounterer then return end

    local character = RS.pendingCounterer
    local entry = {
        character = character,
        spell = RS.pendingCounterSpell,
        isCovenSpell = false,
    }

    RS.awaitingPlayerCounter = false

    -- 检查法术位类型
    local csSpell, isCovenSpell = RS.FindCounterspell(character)
    entry.isCovenSpell = isCovenSpell

    RS.ExecuteCounter(character, entry, level, function(success)
        if not success then
            -- 反制失败 → 链终止
            RS.ResolveChain()
        else
            -- 反制成功 → 对方阵营可以反制
            RS.AfterSuccessfulCounter(character)
        end
    end)
end

---玩家选择跳过反制
function RS.PlayerSkipCounter()
    if not RS.awaitingPlayerCounter then return end

    RS.awaitingPlayerCounter = false
    local counters = RS.pendingCountersList
    local index = RS.pendingCountersIndex

    RS.Log(string.format("%s 选择不使用法术反制", RS.pendingCounterer.name))
    RS.pendingCounterer = nil

    -- 继续同阵营下一个反制者
    RS.ProcessNextCounterer(counters, index + 1)
end

-- ============================================================================
-- 执行法术反制
-- ============================================================================

---执行一次法术反制
---@param counterer table 反制者
---@param entry table {character, spell, isCovenSpell}
---@param counterLevel number 法术反制施放等级(环)
---@param onDone function(success:boolean) 完成后回调, 传递成功/失败
function RS.ExecuteCounter(counterer, entry, counterLevel, onDone)
    -- 消耗反应
    counterer.hasReaction = false

    -- 消耗法术位
    if entry.isCovenSpell then
        local covenSlots = RS.getCovenSlots and RS.getCovenSlots() or nil
        if covenSlots then
            DnD.ConsumeCovenSlot(covenSlots, 3) -- 集会法术反制固定3环
            counterLevel = 3
        end
    else
        DnD.ConsumeSpellSlot(counterer, counterLevel)
    end

    -- 获取被反制的法术 (链顶层)
    local targetLayer = RS.chain.layers[#RS.chain.layers]
    local targetSpellLevel = targetLayer.castLevel
    local targetCaster = targetLayer.caster

    -- 法术反制检定 (PHB5R: 目标施法者进行CON豁免)
    local success, log = DnD.CounterspellCheck(counterer, counterLevel, targetSpellLevel, targetCaster)

    RS.Log("🔮 " .. log)

    -- 添加反制层到链中
    table.insert(RS.chain.layers, {
        caster = counterer,
        spell = entry.spell,
        castLevel = counterLevel,
        target = targetLayer.caster,
        type = "counter",
        resolved = true,
        countered = false,
        success = success,
    })

    if RS.onCharacterUpdate then
        RS.onCharacterUpdate(counterer)
    end

    if RS.onChainUpdate then
        RS.onChainUpdate(RS.chain)
    end

    -- 将 success 传递给回调, 让调用者决定下一步
    if onDone then onDone(success) end
end

-- ============================================================================
-- 链解决
-- ============================================================================

---从顶层向底层解决法术反制链
---DnD 5e: 交替反制, 最后一个反制的成功/失败决定整条链的结果
function RS.ResolveChain()
    if not RS.chain then return end

    local layers = RS.chain.layers
    local onResolved = RS.chain.onResolved

    -- 栈式解析: 从顶层向底层, 每个成功且未被反制的反制会"抵消"它的父元素(栈下相邻层)
    -- 先清除旧标记
    for i = 1, #layers do
        layers[i].countered = false
    end
    -- 从栈顶向下: 只有自身未被反制的成功反制才能使父层无效
    for i = #layers, 2, -1 do
        local counterLayer = layers[i]
        if counterLayer.type == "counter" and counterLayer.success and not counterLayer.countered then
            layers[i - 1].countered = true
        end
    end

    -- 构建解决日志
    RS.Log("--- 法术反制链解决 ---")
    for i, layer in ipairs(layers) do
        local status
        if layer.type == "original" then
            status = layer.countered and "被反制!" or "生效"
        elseif layer.type == "counter" then
            if layer.countered then
                status = "被再次反制, 无效!"
            else
                status = layer.success and "反制成功!" or "反制失败"
            end
        end
        local targetInfo = ""
        if layer.type == "counter" and i > 1 then
            local parent = layers[i - 1]
            targetInfo = string.format(" (反制 %s 的 %s)", parent.caster.name, parent.spell.name)
        end
        RS.Log(string.format("  [%d] %s 的 %s (%d环)%s → %s",
            i, layer.caster.name, layer.spell.name, layer.castLevel, targetInfo, status))
    end

    -- 原始法术是否被反制?
    local originalCountered = layers[1].countered

    -- 保存结果到链中 (供 UI 读取)
    RS.chain.resolved = true
    RS.chain.originalCountered = originalCountered

    -- 暂存 onResolved, 等 UI 弹框关闭后由 BM 调用
    RS.pendingResolved = onResolved
    RS.pendingResolvedArg = originalCountered

    if RS.onChainEnd then
        RS.onChainEnd(originalCountered)
    end

    -- 清理链数据 (但不调用 onResolved, 由 BM 定时器延迟调用)
    RS.chain = nil
    RS.awaitingPlayerCounter = false
    RS.pendingCounterer = nil
end

-- ============================================================================
-- AI 反制决策
-- ============================================================================

---AI 决定是否使用法术反制
---@param character table
---@param entry table {character, spell, isCovenSpell}
---@return table {doCounter:bool, level:number}
function RS.AICounterDecision(character, entry)
    -- 获取链顶层信息
    local topLayer = RS.chain.layers[#RS.chain.layers]
    local targetSpell = topLayer.spell
    local targetLevel = topLayer.castLevel
    local targetCaster = topLayer.caster

    -- 安全检查: 不反制友军 (FindAvailableCounterers 已过滤, 但双重保险)
    if targetCaster.team == character.team then
        return { doCounter = false, level = 0 }
    end

    -- ========================================================================
    -- 反制-反制(counter-counterspell)策略:
    -- 当目标法术本身是法术反制时, AI 不应无脑反制, 而应评估原始法术价值
    -- 否则 3 只鬼婆各有法术反制 → 同等级自动成功 → 玩家反制永远无效
    -- ========================================================================
    local isCounterCounterspell = topLayer.type == "counter"
    if isCounterCounterspell then
        -- 获取原始法术(链底层)来评估价值
        local originalLayer = RS.chain.layers[1]
        local originalLevel = originalLayer.castLevel or 0

        -- 只有原始法术 >= 5 环才值得消耗反应来保护
        if originalLevel >= 5 then
            -- 高价值法术: 60% 概率反制
            if math.random() > 0.6 then
                RS.Log(string.format("  %s 决定保留反应, 不反制法术反制", character.name))
                return { doCounter = false, level = 0 }
            end
        elseif originalLevel >= 4 then
            -- 中等价值: 30% 概率反制
            if math.random() > 0.3 then
                RS.Log(string.format("  %s 决定保留反应, 不反制法术反制", character.name))
                return { doCounter = false, level = 0 }
            end
        else
            -- 低价值法术 (3 环及以下): 不值得浪费反应来保护
            RS.Log(string.format("  %s 认为不值得浪费反应来保护低环法术", character.name))
            return { doCounter = false, level = 0 }
        end
    end

    -- 危险法术优先反制 (只对原始法术/非反制链场景)
    local isDangerous = targetLevel >= 3 or
        targetSpell.type == "aoe_save" or
        targetSpell.concentration or
        (targetSpell.applyStatus and targetSpell.applyStatus ~= "")

    if not isDangerous then
        -- 低级别非危险法术: 50% 概率跳过
        if math.random() < 0.5 then
            return { doCounter = false, level = 0 }
        end
    end

    -- 选择法术反制等级: 尽量用最低可用等级
    local counterLevel = 3
    if entry.isCovenSpell then
        counterLevel = 3  -- 集会固定3环
    else
        local lowestLevel = DnD.GetLowestAvailableSlotLevel(character, 3)
        if not lowestLevel then
            return { doCounter = false, level = 0 }
        end
        counterLevel = lowestLevel

        -- 如果最低等级 < 目标等级, 考虑是否值得赌能力检定
        if counterLevel < targetLevel then
            -- 对于高危法术, 尝试用更高级的位
            if isDangerous and DnD.HasSpellSlot(character, targetLevel) then
                counterLevel = targetLevel
            end
            -- 否则用最低级赌一把
        end
    end

    return { doCounter = true, level = counterLevel }
end

-- ============================================================================
-- 查询
-- ============================================================================

---是否正在进行法术反制链
---@return boolean
function RS.IsChainActive()
    return RS.chain ~= nil
end

---是否等待玩家操作
---@return boolean
function RS.IsAwaitingPlayer()
    return RS.awaitingPlayerCounter
end

---获取当前链信息
---@return table|nil
function RS.GetChain()
    return RS.chain
end

---获取等待中的反制者信息
---@return table|nil, table|nil
function RS.GetPendingCounter()
    if not RS.awaitingPlayerCounter then return nil, nil end
    return RS.pendingCounterer, RS.pendingCounterSpell
end

-- ============================================================================
-- 日志
-- ============================================================================

function RS.Log(msg)
    print("[RS] " .. msg)
    if RS.onLog then
        RS.onLog(msg)
    end
end

return RS
