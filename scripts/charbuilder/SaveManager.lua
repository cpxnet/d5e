-- ============================================================================
-- SaveManager.lua — 角色存档管理器 (v3, clientCloud + 内存缓存)
--
-- 架构:
--   启动时一次性从 clientCloud 拉取全部数据 → 内存缓存
--   运行时所有读写走缓存（同步），写操作同时异步回写云端
--   保证同一会话内编辑角色后立刻可在遭遇战中选用
--
-- 云端 key 规范:
--   characters/meta        — 角色索引
--   characters/data/{id}   — 单个角色序列化数据
-- ============================================================================

---@diagnostic disable: undefined-global

local BCC = require("charbuilder.BuildCharacterComp")

local SaveManager = {}

-- ============================================================================
-- 云端 key
-- ============================================================================

local CLOUD_META_KEY = "characters/meta"

---@param charId string
---@return string
local function cloudDataKey(charId)
    return "characters/data/" .. charId
end

-- ============================================================================
-- 内存缓存
-- ============================================================================

local initialized_ = false

---@type table  { characters = { {id,name,class,species,level,...}, ... } }
local metaCache_ = { characters = {} }

---@type table<string, table>  charId → BCC serialized data (用户角色)
local dataCache_ = {}

---@type table<string, table>  charId → BCC serialized data (预设角色)
local presetData_ = {}

---@type table[]  预设角色的 meta 列表
local presetMeta_ = {}

-- ============================================================================
-- 预设角色 (只读模板, 内存生成, 不上云)
-- ============================================================================

local function buildPresets()
    presetData_ = {}
    presetMeta_ = {}

    local presets = {}

    -- Preset 1: Human Fighter
    local fighter = BCC.New("[模板] Aldric")
    fighter.id = "preset_fighter"
    fighter:setStartingClass("fighter")
    fighter:setSpecies("human", nil, "medium")
    fighter:setBackground("soldier")
    fighter:setPointBuyScores({ 15, 10, 14, 8, 12, 8 })
    fighter:setClassSkills({ "athletics", "intimidation" })
    fighter:setFightingStyle("defense")
    fighter:initStartingEquipment()
    fighter:recalculate()
    presets[#presets + 1] = fighter

    -- Preset 2: High Elf Wizard
    local wizard = BCC.New("[模板] Mira")
    wizard.id = "preset_wizard"
    wizard:setStartingClass("wizard")
    wizard:setSpecies("elf", "high_elf")
    wizard:setBackground("sage")
    wizard:setPointBuyScores({ 8, 14, 13, 15, 12, 8 })
    wizard:setClassSkills({ "arcana", "investigation" })
    wizard:initStartingEquipment()
    wizard:recalculate()
    presets[#presets + 1] = wizard

    -- Preset 3: Dwarf Cleric
    local cleric = BCC.New("[模板] Thorgrim")
    cleric.id = "preset_cleric"
    cleric:setStartingClass("cleric")
    cleric:setSpecies("dwarf")
    cleric:setBackground("acolyte")
    cleric:setPointBuyScores({ 14, 8, 14, 10, 15, 8 })
    cleric:setClassSkills({ "insight", "medicine" })
    cleric:initStartingEquipment()
    cleric:recalculate()
    presets[#presets + 1] = cleric

    -- Preset 4: Halfling Rogue
    local rogue = BCC.New("[模板] Pip")
    rogue.id = "preset_rogue"
    rogue:setStartingClass("rogue")
    rogue:setSpecies("halfling")
    rogue:setBackground("criminal")
    rogue:setPointBuyScores({ 8, 15, 12, 13, 10, 14 })
    rogue:setClassSkills({ "acrobatics", "deception", "stealth", "sleight_of_hand" })
    rogue:initStartingEquipment()
    rogue:recalculate()
    presets[#presets + 1] = rogue

    for _, comp in ipairs(presets) do
        local data = comp:serialize()
        presetData_[data.id] = data

        local summary = comp:getSummary()
        presetMeta_[#presetMeta_ + 1] = {
            id = summary.id,
            name = summary.name,
            class = summary.class,
            species = summary.species,
            level = summary.level,
            _version = 2,
            _preset = true,
        }
    end

    print("[SaveManager] 已生成 " .. #presetMeta_ .. " 个模板角色")
end

-- ============================================================================
-- 初始化 (异步, 仅首次)
-- ============================================================================

--- 从云端拉取全部角色数据到内存缓存, 完成后调用 callback
--- 如果已初始化则立即回调
---@param callback fun()
function SaveManager.Init(callback)
    -- 预设始终同步构建
    if #presetMeta_ == 0 then
        buildPresets()
    end

    if initialized_ then
        callback()
        return
    end

    print("[SaveManager] 初始化: 从云端拉取角色数据...")

    -- Step 1: 拉取索引
    clientCloud:Get(CLOUD_META_KEY, {
        ok = function(values, iscores)
            local meta = values[CLOUD_META_KEY]
            if type(meta) == "table" and meta.characters then
                metaCache_ = meta
            else
                metaCache_ = { characters = {} }
            end

            local charIds = {}
            for _, entry in ipairs(metaCache_.characters) do
                charIds[#charIds + 1] = entry.id
            end

            if #charIds == 0 then
                -- 无用户角色, 初始化完成
                initialized_ = true
                print("[SaveManager] 初始化完成, 用户角色: 0")
                callback()
                return
            end

            -- Step 2: 批量拉取全部角色数据
            local batch = clientCloud:BatchGet()
            for _, cid in ipairs(charIds) do
                batch:Key(cloudDataKey(cid))
            end
            batch:Fetch({
                ok = function(batchValues, _)
                    for _, cid in ipairs(charIds) do
                        local data = batchValues[cloudDataKey(cid)]
                        if type(data) == "table" then
                            dataCache_[cid] = data
                        end
                    end
                    initialized_ = true
                    print(string.format("[SaveManager] 初始化完成, 用户角色: %d", #charIds))
                    callback()
                end,
                error = function(code, reason)
                    print("[SaveManager] 批量加载失败: " .. tostring(reason))
                    initialized_ = true
                    callback()
                end,
            })
        end,
        error = function(code, reason)
            print("[SaveManager] 索引加载失败: " .. tostring(reason))
            metaCache_ = { characters = {} }
            initialized_ = true
            callback()
        end,
    })
end

--- 是否已完成初始化
---@return boolean
function SaveManager.IsReady()
    return initialized_
end

-- ============================================================================
-- 同步读 API (从缓存)
-- ============================================================================

---@param charId string
---@return boolean
function SaveManager.IsPreset(charId)
    return presetData_[charId] ~= nil
end

--- 列出全部角色 (预设 + 用户), 同步
---@return table[]
function SaveManager.ListCharacters()
    local result = {}
    -- 预设在前
    for _, entry in ipairs(presetMeta_) do
        result[#result + 1] = entry
    end
    -- 用户角色在后
    for _, entry in ipairs(metaCache_.characters) do
        result[#result + 1] = entry
    end
    return result
end

--- 加载角色, 同步 (从缓存)
---@param charId string
---@return table|nil  BCC instance
function SaveManager.LoadCharacter(charId)
    -- 预设
    if presetData_[charId] then
        return BCC.Deserialize(presetData_[charId])
    end
    -- 用户角色
    local data = dataCache_[charId]
    if not data then
        print("[SaveManager] 缓存未命中: " .. charId)
        return nil
    end
    local comp = BCC.Deserialize(data)
    if not comp then
        print("[SaveManager] 反序列化失败: " .. charId)
        return nil
    end
    return comp
end

-- ============================================================================
-- 同步写 API (缓存立即更新, 异步回写云端)
-- ============================================================================

--- 保存角色
---@param buildComp table BCC instance
function SaveManager.SaveCharacter(buildComp)
    local data = buildComp:serialize()
    local charId = data.id
    local summary = buildComp:getSummary()

    -- 1. 立即更新缓存
    dataCache_[charId] = data

    local found = false
    for i, entry in ipairs(metaCache_.characters) do
        if entry.id == charId then
            metaCache_.characters[i] = {
                id = charId,
                name = summary.name,
                class = summary.class,
                species = summary.species,
                level = summary.level,
                updatedAt = os.time(),
                _version = 2,
            }
            found = true
            break
        end
    end
    if not found then
        metaCache_.characters[#metaCache_.characters + 1] = {
            id = charId,
            name = summary.name,
            class = summary.class,
            species = summary.species,
            level = summary.level,
            updatedAt = os.time(),
            _version = 2,
        }
    end

    print(string.format("[SaveManager] 缓存已更新: %s (%s)", summary.name, charId))

    -- 2. 异步回写云端
    clientCloud:BatchSet()
        :Set(cloudDataKey(charId), data)
        :Set(CLOUD_META_KEY, metaCache_)
        :Save("保存角色 " .. summary.name, {
            ok = function()
                print(string.format("[SaveManager] 云端已同步: %s", summary.name))
            end,
            error = function(code, reason)
                print(string.format("[SaveManager] 云端同步失败: %s (%s)", summary.name, tostring(reason)))
            end,
        })
end

--- 删除角色
---@param charId string
function SaveManager.DeleteCharacter(charId)
    if SaveManager.IsPreset(charId) then
        print("[SaveManager] 模板角色不可删除")
        return
    end

    -- 1. 立即更新缓存
    dataCache_[charId] = nil
    for i, entry in ipairs(metaCache_.characters) do
        if entry.id == charId then
            table.remove(metaCache_.characters, i)
            break
        end
    end

    print(string.format("[SaveManager] 缓存已删除: %s", charId))

    -- 2. 异步回写云端
    clientCloud:BatchSet()
        :Delete(cloudDataKey(charId))
        :Set(CLOUD_META_KEY, metaCache_)
        :Save("删除角色 " .. charId, {
            ok = function()
                print(string.format("[SaveManager] 云端已删除: %s", charId))
            end,
            error = function(code, reason)
                print(string.format("[SaveManager] 云端删除失败: %s", tostring(reason)))
            end,
        })
end

--- 复制角色 (预设或用户角色均可)
---@param charId string
---@return table|nil  新的 BCC instance, nil 表示失败
function SaveManager.CopyCharacter(charId)
    local comp = SaveManager.LoadCharacter(charId)
    if not comp then
        print("[SaveManager] 复制失败: 无法加载 " .. charId)
        return nil
    end

    -- 生成新 ID 和名字
    comp.id = "char_" .. tostring(os.time()) .. "_" .. tostring(math.random(1000, 9999))
    comp.name = comp.name:gsub("^%[模板%] ", "") .. " (副本)"
    comp:recalculate()

    -- 保存 (同步缓存 + 异步云端)
    SaveManager.SaveCharacter(comp)
    return comp
end

-- ============================================================================
-- 兼容旧接口
-- ============================================================================

--- 预设初始化 (向后兼容, 实际由 Init 处理)
function SaveManager.EnsurePresets()
    if #presetMeta_ == 0 then
        buildPresets()
    end
end

function SaveManager.ClearCache()
    -- 仅清除云端 meta 缓存标记, 不清除数据缓存
    -- (数据缓存在整个会话期间有效)
end

return SaveManager
