-- ============================================================================
-- MapDataStore.lua — 地图 & 遭遇数据统一管理层
--
-- 架构：内存优先 + clientCloud 异步持久化
--   1. 启动时：内置数据（maps.lua/encounters.lua）作为默认值
--   2. 启动时：从 clientCloud 加载用户自定义数据，Merge 到内存
--   3. 编辑保存：直接写内存（立即对战斗生效）+ 异步写 clientCloud
--   4. 重启后：clientCloud 数据恢复到内存
--
-- 数据分区：
--   内置数据 = maps.lua / encounters.lua 里的原始数据（只读参考）
--   用户数据 = 编辑器创建/修改的数据 → 存 clientCloud
--   运行时表 = 内置 + 用户合并后的 table（供战斗系统读取）
-- ============================================================================

---@diagnostic disable: undefined-global

local builtinMaps = require("battle.data.maps")
local builtinEncounters = require("battle.data.encounters")

local MapDataStore = {}

-- clientCloud 存储 key
local CLOUD_KEY_MAPS = "editor_maps_v1"
local CLOUD_KEY_ENCOUNTERS = "editor_encounters_v1"

-- 状态
local loaded_ = false
local loading_ = false
---@type fun[]|nil
local pendingCallbacks_ = nil

-- 内置数据的 ID 集合（用于区分内置 vs 用户创建）
local builtinMapIds_ = {}
local builtinEncounterIds_ = {}

-- ============================================================================
-- 初始化
-- ============================================================================

--- 记录内置数据ID
local function snapshotBuiltinIds()
    for id in pairs(builtinMaps) do
        builtinMapIds_[id] = true
    end
    for id in pairs(builtinEncounters) do
        builtinEncounterIds_[id] = true
    end
end
snapshotBuiltinIds()

-- ============================================================================
-- 深拷贝工具
-- ============================================================================

local function deepCopy(orig)
    if type(orig) ~= "table" then return orig end
    local copy = {}
    for k, v in pairs(orig) do
        copy[k] = deepCopy(v)
    end
    return copy
end

-- ============================================================================
-- 云端加载 & 合并
-- ============================================================================

--- 将云端用户数据合并到运行时 table
--- 用户数据覆盖内置数据（同 ID），新增数据追加
local function mergeCloudData(cloudMaps, cloudEncounters)
    if cloudMaps then
        for id, mapData in pairs(cloudMaps) do
            builtinMaps[id] = mapData
        end
        print(string.format("[MapDataStore] 合并了 %d 张云端地图", MapDataStore.countTable(cloudMaps)))
    end
    if cloudEncounters then
        for id, encData in pairs(cloudEncounters) do
            builtinEncounters[id] = encData
        end
        print(string.format("[MapDataStore] 合并了 %d 个云端遭遇", MapDataStore.countTable(cloudEncounters)))
    end
end

--- 从 clientCloud 加载数据并合并到内存
---@param callback fun()|nil 完成回调
function MapDataStore.Load(callback)
    if loaded_ then
        if callback then callback() end
        return
    end

    -- 如果已在加载中，排队等待
    if loading_ then
        if callback then
            if not pendingCallbacks_ then pendingCallbacks_ = {} end
            table.insert(pendingCallbacks_, callback)
        end
        return
    end

    loading_ = true

    -- 判断 clientCloud 是否可用
    if type(clientCloud) == "nil" then
        print("[MapDataStore] clientCloud 不可用，仅使用内置数据")
        loaded_ = true
        loading_ = false
        if callback then callback() end
        return
    end

    clientCloud:BatchGet()
        :Key(CLOUD_KEY_MAPS)
        :Key(CLOUD_KEY_ENCOUNTERS)
        :Fetch({
            ok = function(values, iscores)
                local cloudMaps = values[CLOUD_KEY_MAPS]
                local cloudEncounters = values[CLOUD_KEY_ENCOUNTERS]
                mergeCloudData(cloudMaps, cloudEncounters)

                loaded_ = true
                loading_ = false
                print("[MapDataStore] 云端数据加载完成")

                if callback then callback() end
                -- 通知排队的回调
                if pendingCallbacks_ then
                    for _, cb in ipairs(pendingCallbacks_) do
                        cb()
                    end
                    pendingCallbacks_ = nil
                end
            end,
            error = function(code, reason)
                print("[MapDataStore] 云端加载失败: " .. tostring(reason) .. "，使用内置数据")
                loaded_ = true
                loading_ = false
                if callback then callback() end
                if pendingCallbacks_ then
                    for _, cb in ipairs(pendingCallbacks_) do
                        cb()
                    end
                    pendingCallbacks_ = nil
                end
            end,
        })
end

-- ============================================================================
-- 云端保存
-- ============================================================================

--- 收集所有需要持久化的数据（用户修改过的 + 用户新建的）
--- 内置数据如果被修改过也需要保存
local function collectUserData()
    -- 保存所有地图和遭遇数据（包括对内置数据的修改）
    -- 用深拷贝避免运行时修改影响已保存数据
    local mapsToSave = {}
    for id, data in pairs(builtinMaps) do
        mapsToSave[id] = deepCopy(data)
    end

    local encountersToSave = {}
    for id, data in pairs(builtinEncounters) do
        encountersToSave[id] = deepCopy(data)
    end

    return mapsToSave, encountersToSave
end

--- 异步保存所有数据到 clientCloud
---@param callback fun(ok: boolean)|nil
function MapDataStore.Save(callback)
    if type(clientCloud) == "nil" then
        print("[MapDataStore] clientCloud 不可用，跳过云端保存")
        if callback then callback(true) end
        return
    end

    local mapsData, encountersData = collectUserData()

    clientCloud:BatchSet()
        :Set(CLOUD_KEY_MAPS, mapsData)
        :Set(CLOUD_KEY_ENCOUNTERS, encountersData)
        :Save("编辑器数据保存", {
            ok = function()
                print("[MapDataStore] 云端保存成功")
                if callback then callback(true) end
            end,
            error = function(code, reason)
                print("[MapDataStore] 云端保存失败: " .. tostring(reason))
                if callback then callback(false) end
            end,
        })
end

-- ============================================================================
-- 数据访问接口 (直接操作内存 table)
-- ============================================================================

--- 获取地图 table 引用（与 require("battle.data.maps") 返回的是同一个 table）
---@return table
function MapDataStore.GetMaps()
    return builtinMaps
end

--- 获取遭遇 table 引用
---@return table
function MapDataStore.GetEncounters()
    return builtinEncounters
end

--- 保存单个地图到内存（立即生效）+ 触发云端保存
---@param mapId string
---@param mapData table
---@param callback fun(ok: boolean)|nil
function MapDataStore.SaveMap(mapId, mapData, callback)
    builtinMaps[mapId] = mapData
    print("[MapDataStore] 地图已写入内存: " .. mapId)
    MapDataStore.Save(callback)
end

--- 删除单个地图（内存 + 云端）
---@param mapId string
---@param callback fun(ok: boolean)|nil
function MapDataStore.DeleteMap(mapId, callback)
    builtinMaps[mapId] = nil
    print("[MapDataStore] 地图已从内存删除: " .. mapId)
    MapDataStore.Save(callback)
end

--- 保存单个遭遇到内存 + 触发云端保存
---@param encId string
---@param encData table
---@param callback fun(ok: boolean)|nil
function MapDataStore.SaveEncounter(encId, encData, callback)
    builtinEncounters[encId] = encData
    print("[MapDataStore] 遭遇已写入内存: " .. encId)
    MapDataStore.Save(callback)
end

--- 删除单个遭遇
---@param encId string
---@param callback fun(ok: boolean)|nil
function MapDataStore.DeleteEncounter(encId, callback)
    builtinEncounters[encId] = nil
    print("[MapDataStore] 遭遇已从内存删除: " .. encId)
    MapDataStore.Save(callback)
end

--- 判断是否为内置地图
---@param mapId string
---@return boolean
function MapDataStore.IsBuiltinMap(mapId)
    return builtinMapIds_[mapId] == true
end

--- 判断是否为内置遭遇
---@param encId string
---@return boolean
function MapDataStore.IsBuiltinEncounter(encId)
    return builtinEncounterIds_[encId] == true
end

--- 是否已完成初始加载
---@return boolean
function MapDataStore.IsLoaded()
    return loaded_
end

-- ============================================================================
-- 工具
-- ============================================================================

--- 统计 table 元素数量
function MapDataStore.countTable(tbl)
    local n = 0
    if tbl then
        for _ in pairs(tbl) do n = n + 1 end
    end
    return n
end

return MapDataStore
