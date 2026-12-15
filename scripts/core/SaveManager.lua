---@class SaveManager
--- 本地双备份存档（主档 + .bak + revision + schemaVersion）与可选 clientCloud 异步摘要同步
--- 遵循 UrhoX 沙箱约束：不依赖标准 io 或文件删除库，无 File 环境自动降级为内存存储
local SaveManager = {}

local SCHEMA_VERSION = 2
SaveManager.SCHEMA_VERSION = SCHEMA_VERSION
local MAX_HISTORY_COUNT = 20
local MAX_INT32 = 2147483647
local MIN_INT32 = -2147483647

-- 内存降级存储（纯 Lua 测试环境或无持久文件系统/写盘失败兜底时使用）
local memoryStore = {}
local lastBankByKey = {}
local lastRevisionByKey = {}
local forceDiskWriteFailForTest = false

---@param val any
---@param seen? table
---@return any
local function deepCopy(val, seen)
    if type(val) ~= "table" then
        return val
    end
    seen = seen or {}
    if seen[val] then
        return seen[val]
    end
    local copy = {}
    seen[val] = copy
    for k, v in pairs(val) do
        local keyCopy = type(k) == "table" and deepCopy(k, seen) or k
        if type(v) ~= "function" and type(v) ~= "userdata" and type(v) ~= "thread" then
            copy[keyCopy] = deepCopy(v, seen)
        end
    end
    return copy
end

---@param v number
---@return integer
local function clampInt32(v)
    local n = tonumber(v) or 0
    if n ~= n or n == math.huge or n == -math.huge then
        return 0
    end
    local i = math.floor(n)
    if i > MAX_INT32 then
        return MAX_INT32
    end
    if i < MIN_INT32 then
        return MIN_INT32
    end
    return i
end

---@return table|nil
local function getJsonLib()
    if type(cjson) == "table" and type(cjson.encode) == "function" and type(cjson.decode) == "function" then
        return cjson
    end
    local ok, mod = pcall(require, "cjson")
    if ok and type(mod) == "table" and type(mod.encode) == "function" and type(mod.decode) == "function" then
        return mod
    end
    return nil
end

---@return table|nil
local function getFileApi()
    local okFile, fileCtor = pcall(function() return File end)
    local okRead, readMode = pcall(function() return FILE_READ end)
    local okWrite, writeMode = pcall(function() return FILE_WRITE end)
    local okFs, fs = pcall(function() return fileSystem end)
    if not okFile or fileCtor == nil or not okRead or readMode == nil or not okWrite or writeMode == nil then
        return nil
    end
    local jsonLib = getJsonLib()
    if not jsonLib then
        return nil
    end
    -- 在服务端模式下屏蔽本地文件读写
    local okSrv, isSrv = pcall(function()
        if type(IsServerMode) == "function" then
            return IsServerMode()
        end
        return false
    end)
    if okSrv and isSrv == true then
        return nil
    end
    return {
        File = fileCtor,
        FILE_READ = readMode,
        FILE_WRITE = writeMode,
        fileSystem = okFs and fs or nil,
        cjson = jsonLib,
    }
end

---@param fileApi table
---@param dirName string
local function ensureDir(fileApi, dirName)
    if fileApi.fileSystem and type(fileApi.fileSystem.CreateDir) == "function" then
        pcall(function()
            fileApi.fileSystem:CreateDir(dirName, true)
        end)
    end
end

---@param fileApi table
---@param path string
---@return string|nil
local function readRawFile(fileApi, path)
    if fileApi.fileSystem and type(fileApi.fileSystem.FileExists) == "function" then
        local okExists, exists = pcall(function()
            return fileApi.fileSystem:FileExists(path)
        end)
        if okExists and exists == false then
            return nil
        end
    end
    local okOpen, f = pcall(function()
        return fileApi.File(path, fileApi.FILE_READ)
    end)
    if not okOpen or f == nil then
        return nil
    end
    local isOpen = false
    pcall(function()
        isOpen = f:IsOpen() == true
    end)
    if not isOpen then
        pcall(function() f:Close() end)
        return nil
    end
    local okRead, content = pcall(function()
        return f:ReadString()
    end)
    pcall(function() f:Close() end)
    if not okRead or type(content) ~= "string" or #content == 0 then
        return nil
    end
    return content
end

---@param fileApi table
---@param path string
---@param encoded string
---@return boolean
local function writeRawFile(fileApi, path, encoded)
    if forceDiskWriteFailForTest then
        return false
    end
    ensureDir(fileApi, "saves")
    local okOpen, f = pcall(function()
        return fileApi.File(path, fileApi.FILE_WRITE)
    end)
    if not okOpen or f == nil then
        return false
    end
    local isOpen = false
    pcall(function()
        isOpen = f:IsOpen() == true
    end)
    if not isOpen then
        pcall(function() f:Close() end)
        return false
    end
    local okWrite, wrote = pcall(function()
        local w = f:WriteString(encoded)
        f:Flush()
        return w ~= false
    end)
    pcall(function() f:Close() end)
    if not okWrite or not wrote then
        return false
    end
    -- 回读校验确保落盘完整
    local verify = readRawFile(fileApi, path)
    return verify == encoded
end

---@param fileApi table
---@param raw string|nil
---@return table|nil
local function decodeEnvelope(fileApi, raw)
    if type(raw) ~= "string" or #raw == 0 then
        return nil
    end
    local ok, decoded = pcall(fileApi.cjson.decode, raw)
    if not ok or type(decoded) ~= "table" then
        return nil
    end
    if tonumber(decoded.schemaVersion) ~= SCHEMA_VERSION then
        return nil
    end
    if type(decoded.payload) ~= "table" then
        return nil
    end
    local rev = math.floor(tonumber(decoded.revision) or 0)
    if rev < 0 then
        return nil
    end
    return {
        schemaVersion = SCHEMA_VERSION,
        revision = rev,
        savedAt = tonumber(decoded.savedAt) or 0,
        payload = decoded.payload,
    }
end

---@param baseKey string
---@return string, string
local function getSlotPaths(baseKey)
    local extJson = ".json"
    return "saves/" .. baseKey .. extJson, "saves/" .. baseKey .. ".bak" .. extJson
end

---@param baseKey string
---@return table|nil payload
---@return integer revision
---@return integer|nil bank
local function readDualSlot(baseKey)
    local fileApi = getFileApi()
    local mem = memoryStore[baseKey]
    ---@type table|nil
    local memPayload = nil
    local memRev = 0
    if type(mem) == "table" and type(mem.payload) == "table" then
        memPayload = mem.payload
        memRev = math.floor(tonumber(mem.revision) or 1)
    end

    if not fileApi then
        if memPayload ~= nil then
            return deepCopy(memPayload), memRev, 1
        end
        return nil, 0, nil
    end

    local primaryPath, backupPath = getSlotPaths(baseKey)
    local primary = decodeEnvelope(fileApi, readRawFile(fileApi, primaryPath))
    local backup = decodeEnvelope(fileApi, readRawFile(fileApi, backupPath))

    local bestDisk = nil
    local bestBank = nil
    if primary and backup then
        if backup.revision > primary.revision then
            bestDisk = backup
            bestBank = 2
        else
            bestDisk = primary
            bestBank = 1
        end
    elseif primary then
        bestDisk = primary
        bestBank = 1
    elseif backup then
        bestDisk = backup
        bestBank = 2
    end

    if bestDisk ~= nil then
        -- 若写盘失败曾降级落入 memoryStore 且版本更新，优先回读内存最新副本
        if memPayload ~= nil and memRev > bestDisk.revision then
            lastRevisionByKey[baseKey] = memRev
            return deepCopy(memPayload), memRev, bestBank
        end
        lastBankByKey[baseKey] = bestBank
        lastRevisionByKey[baseKey] = bestDisk.revision
        return bestDisk.payload, bestDisk.revision, bestBank
    end

    -- 磁盘主/备文件均不存在或读取失败时，回读 memoryStore 兜底副本
    if memPayload ~= nil then
        lastRevisionByKey[baseKey] = memRev
        return deepCopy(memPayload), memRev, nil
    end
    return nil, 0, nil
end

---@param baseKey string
---@param payload table
---@return boolean ok
---@return string mode
local function writeDualSlot(baseKey, payload)
    if type(payload) ~= "table" then
        return false, "invalid_payload"
    end
    local fileApi = getFileApi()
    local nextRev = (lastRevisionByKey[baseKey] or 0) + 1
    if not fileApi then
        memoryStore[baseKey] = {
            schemaVersion = SCHEMA_VERSION,
            revision = nextRev,
            savedAt = os.time(),
            payload = deepCopy(payload),
        }
        lastRevisionByKey[baseKey] = nextRev
        lastBankByKey[baseKey] = 1
        return true, "memory"
    end

    -- 首次写入前先读已有 revision，避免覆盖旧档时版本号倒退
    if lastRevisionByKey[baseKey] == nil then
        local _, existingRev, existingBank = readDualSlot(baseKey)
        nextRev = existingRev + 1
        lastBankByKey[baseKey] = existingBank or 0
    end

    local envelope = {
        schemaVersion = SCHEMA_VERSION,
        revision = nextRev,
        savedAt = os.time(),
        payload = deepCopy(payload),
    }
    local okEncode, encoded = pcall(fileApi.cjson.encode, envelope)
    if not okEncode or type(encoded) ~= "string" then
        return false, "json_encode_failed"
    end

    local primaryPath, backupPath = getSlotPaths(baseKey)
    local prevBank = lastBankByKey[baseKey] or 0
    local targetBank = (prevBank == 1) and 2 or 1
    local targetPath = (targetBank == 1) and primaryPath or backupPath

    local okWrite = writeRawFile(fileApi, targetPath, encoded)
    if not okWrite then
        -- 尝试写到另一槽位兜底
        local altBank = (targetBank == 1) and 2 or 1
        local altPath = (altBank == 1) and primaryPath or backupPath
        okWrite = writeRawFile(fileApi, altPath, encoded)
        if not okWrite then
            -- 文件系统不可写时，保留内存副本并更新版本号，确保 readDualSlot 局内可读且明确返回失败态
            memoryStore[baseKey] = envelope
            lastRevisionByKey[baseKey] = nextRev
            return false, "memory_fallback"
        end
        targetBank = altBank
    end

    lastBankByKey[baseKey] = targetBank
    lastRevisionByKey[baseKey] = nextRev
    memoryStore[baseKey] = envelope
    return true, "disk"
end

---@param baseKey string
local function clearDualSlot(baseKey)
    memoryStore[baseKey] = nil
    lastBankByKey[baseKey] = nil
    lastRevisionByKey[baseKey] = nil

    local fileApi = getFileApi()
    if not fileApi then
        return
    end
    local primaryPath, backupPath = getSlotPaths(baseKey)
    if fileApi.fileSystem and type(fileApi.fileSystem.Delete) == "function" then
        pcall(function() fileApi.fileSystem:Delete(primaryPath) end)
        pcall(function() fileApi.fileSystem:Delete(backupPath) end)
    end
end

---@return table
function SaveManager.CreateDefaultMeta()
    return {
        schemaVersion = SCHEMA_VERSION,
        memory_shards = 0,
        total_runs = 0,
        best_score = 0,
        best_wealth_wan = 0,
        unlocked_endings = {},
        unlocked_titles = {},
        history = {},
    }
end

--- 检查当前环境是否支持本地持久化文件系统
---@return boolean
function SaveManager.HasPersistentStorage()
    local fileApi = getFileApi()
    if not fileApi then
        return false
    end
    if fileApi.fileSystem and type(fileApi.fileSystem.HasPersistentFS) == "function" then
        local ok, persistent = pcall(function()
            return fileApi.fileSystem:HasPersistentFS()
        end)
        if ok then
            return persistent == true
        end
    end
    return true
end

--- 保存当前局游戏状态（主档 + .bak 双备份），返回真实落盘状态 ok, mode ("disk"|"memory"|"memory_fallback"|error)
---@param state table
---@param slotId? integer 默认 1
---@return boolean ok, string mode
function SaveManager.SaveRun(state, slotId)
    local slot = math.max(1, math.floor(tonumber(slotId) or 1))
    local baseKey = string.format("run_slot_%d", slot)
    return writeDualSlot(baseKey, state)
end

--- 读取当前局游戏状态
---@param slotId? integer 默认 1
---@return table|nil, string|nil
function SaveManager.LoadRun(slotId)
    local slot = math.max(1, math.floor(tonumber(slotId) or 1))
    local baseKey = string.format("run_slot_%d", slot)
    local payload = readDualSlot(baseKey)
    if type(payload) ~= "table" then
        return nil, "no_save"
    end
    return payload, nil
end

--- 判断指定槽位是否存在有效 3D 存档
---@param slotId? integer 默认 1
---@return boolean
function SaveManager.HasRun(slotId)
    local state = SaveManager.LoadRun(slotId)
    if type(state) ~= "table" or state.finished == true then
        return false
    end
    return type(state.world) == "table" or type(state.year) == "number" or type(state.quests) == "table"
end

--- 清除指定槽位的当前局存档
---@param slotId? integer 默认 1
function SaveManager.ClearRun(slotId)
    local slot = math.max(1, math.floor(tonumber(slotId) or 1))
    local baseKey = string.format("run_slot_%d", slot)
    clearDualSlot(baseKey)
end

--- 保存跨周目元进度（记忆碎片/图鉴/历局摘要）
---@param meta table
---@return boolean ok, string mode
function SaveManager.SaveMeta(meta)
    return writeDualSlot("meta_v2", meta)
end

--- 读取跨周目元进度
---@return table
function SaveManager.LoadMeta()
    local payload = readDualSlot("meta_v2")
    if type(payload) ~= "table" then
        return SaveManager.CreateDefaultMeta()
    end
    local meta = SaveManager.CreateDefaultMeta()
    meta.memory_shards = math.max(0, math.floor(tonumber(payload.memory_shards) or 0))
    meta.total_runs = math.max(0, math.floor(tonumber(payload.total_runs) or 0))
    meta.best_score = math.max(0, math.floor(tonumber(payload.best_score) or 0))
    meta.best_wealth_wan = math.max(0, math.floor(tonumber(payload.best_wealth_wan) or 0))
    if type(payload.unlocked_endings) == "table" then
        meta.unlocked_endings = deepCopy(payload.unlocked_endings)
    end
    if type(payload.unlocked_titles) == "table" then
        meta.unlocked_titles = deepCopy(payload.unlocked_titles)
    end
    if type(payload.history) == "table" then
        meta.history = deepCopy(payload.history)
    end
    return meta
end

--- 记录一局结算摘要到本地元进度，并返回更新后的 meta 与新增记忆碎片数
---@param endingResult table
---@return table meta
---@return integer gainedShards
function SaveManager.RecordRunSummary(endingResult)
    local meta = SaveManager.LoadMeta()
    if type(endingResult) ~= "table" then
        return meta, 0
    end

    local endingId = tostring(endingResult.ending_id or "ordinary")
    local isNewEnding = meta.unlocked_endings[endingId] ~= true
    meta.unlocked_endings[endingId] = true

    local newTitlesCount = 0
    if type(endingResult.titles) == "table" then
        for _, titleItem in ipairs(endingResult.titles) do
            local tid = type(titleItem) == "table" and tostring(titleItem.id or titleItem.name or "") or tostring(titleItem)
            if tid ~= "" and meta.unlocked_titles[tid] ~= true then
                meta.unlocked_titles[tid] = true
                newTitlesCount = newTitlesCount + 1
            end
        end
    end

    local totalScore = math.floor(tonumber(endingResult.total_score) or 0)
    local baseShards = math.max(1, math.floor(totalScore / 10))
    local bonusShards = (isNewEnding and 10 or 0) + newTitlesCount * 3
    local gainedShards = math.max(1, math.floor(tonumber(endingResult.memory_shards_gained) or (baseShards + bonusShards)))

    meta.memory_shards = meta.memory_shards + gainedShards
    meta.total_runs = meta.total_runs + 1
    if totalScore > meta.best_score then
        meta.best_score = totalScore
    end
    local wealthWan = math.max(0, math.floor((tonumber(endingResult.net_worth) or 0) / 10000))
    if wealthWan > meta.best_wealth_wan then
        meta.best_wealth_wan = wealthWan
    end

    local summary = {
        run_no = meta.total_runs,
        saved_at = os.time(),
        ending_id = endingId,
        ending_title = tostring(endingResult.ending_title or "平凡人生"),
        grade = tostring(endingResult.grade or "B"),
        total_score = totalScore,
        net_worth = math.floor(tonumber(endingResult.net_worth) or 0),
        route_label = tostring(endingResult.route_label or ""),
        life_view = tostring(endingResult.life_view or "balanced"),
        scores = deepCopy(endingResult.scores or {}),
        primary_title = tostring(endingResult.primary_title or ""),
        epilogue = tostring(endingResult.epilogue or ""),
    }

    table.insert(meta.history, 1, summary)
    while #meta.history > MAX_HISTORY_COUNT do
        table.remove(meta.history)
    end

    SaveManager.SaveMeta(meta)
    return meta, gainedShards
end

---@return boolean
local function hasValidCloud()
    local ok, cc = pcall(function() return clientCloud end)
    if not ok or type(cc) ~= "table" and type(cc) ~= "userdata" then
        return false
    end
    local okUid, uid = pcall(function() return cc.userId end)
    if not okUid or type(uid) ~= "number" or uid <= 0 then
        return false
    end
    return type(cc.BatchSet) == "function" and type(cc.BatchGet) == "function"
end

--- 可选：异步将精简结算摘要同步到 clientCloud（写整数必 math.floor 且限制 32 位）
---@param endingResult table
---@param meta? table
---@param callbacks? { ok?: fun(), error?: fun(code: any, reason: any), timeout?: fun() }
---@return boolean started
function SaveManager.SyncSummaryToCloud(endingResult, meta, callbacks)
    if not hasValidCloud() or type(endingResult) ~= "table" then
        return false
    end
    local m = meta or SaveManager.LoadMeta()
    local bestScore = clampInt32(math.max(m.best_score or 0, tonumber(endingResult.total_score) or 0))
    local wealthWan = clampInt32(math.max(m.best_wealth_wan or 0, math.floor((tonumber(endingResult.net_worth) or 0) / 10000)))
    local shards = clampInt32(m.memory_shards or 0)

    local compactSummary = {
        schemaVersion = SCHEMA_VERSION,
        ending_id = tostring(endingResult.ending_id or ""),
        ending_title = tostring(endingResult.ending_title or ""),
        grade = tostring(endingResult.grade or "B"),
        total_score = bestScore,
        wealth_wan = wealthWan,
        total_runs = clampInt32(m.total_runs or 1),
        memory_shards = shards,
    }

    local events = {
        ok = function()
            if callbacks and type(callbacks.ok) == "function" then
                callbacks.ok()
            end
        end,
        error = function(code, reason)
            if callbacks and type(callbacks.error) == "function" then
                callbacks.error(code, reason)
            end
        end,
        timeout = function()
            if callbacks and type(callbacks.timeout) == "function" then
                callbacks.timeout()
            end
        end,
    }

    local okCall = pcall(function()
        clientCloud:BatchSet()
            :SetInt("best_score_v1", bestScore)
            :SetInt("best_wealth_wan_v1", wealthWan)
            :Set("last_summary_v1", compactSummary)
            :Save("sync_life_summary", events)
    end)
    return okCall == true
end

--- 可选：从 clientCloud 读取云端摘要并安全合并到本地（读失败/超时绝不覆盖本地档）
---@param callbacks? { ok?: fun(mergedMeta: table), error?: fun(code: any, reason: any), timeout?: fun() }
---@return boolean started
function SaveManager.FetchCloudSummary(callbacks)
    if not hasValidCloud() then
        return false
    end
    local okCall = pcall(function()
        clientCloud:BatchGet()
            :Key("last_summary_v1")
            :Key("best_score_v1")
            :Key("best_wealth_wan_v1")
            :Fetch({
                ok = function(values, iscores)
                    local localMeta = SaveManager.LoadMeta()
                    local changed = false
                    if type(iscores) == "table" then
                        local cloudBest = math.floor(tonumber(iscores.best_score_v1) or 0)
                        if cloudBest > localMeta.best_score then
                            localMeta.best_score = cloudBest
                            changed = true
                        end
                        local cloudWealth = math.floor(tonumber(iscores.best_wealth_wan_v1) or 0)
                        if cloudWealth > localMeta.best_wealth_wan then
                            localMeta.best_wealth_wan = cloudWealth
                            changed = true
                        end
                    end
                    if type(values) == "table" and type(values.last_summary_v1) == "table" then
                        local s = values.last_summary_v1
                        local cloudShards = math.floor(tonumber(s.memory_shards) or 0)
                        if cloudShards > localMeta.memory_shards then
                            localMeta.memory_shards = cloudShards
                            changed = true
                        end
                        local cloudRuns = math.floor(tonumber(s.total_runs) or 0)
                        if cloudRuns > localMeta.total_runs then
                            localMeta.total_runs = cloudRuns
                            changed = true
                        end
                    end
                    if changed then
                        SaveManager.SaveMeta(localMeta)
                    end
                    if callbacks and type(callbacks.ok) == "function" then
                        callbacks.ok(localMeta)
                    end
                end,
                error = function(code, reason)
                    -- 读失败绝不覆盖本地存档
                    if callbacks and type(callbacks.error) == "function" then
                        callbacks.error(code, reason)
                    end
                end,
                timeout = function()
                    -- 超时绝不覆盖本地存档
                    if callbacks and type(callbacks.timeout) == "function" then
                        callbacks.timeout()
                    end
                end,
            })
    end)
    return okCall == true
end

--- 重置内存缓存（仅用于单元测试）
function SaveManager._ResetMemoryForTest()
    memoryStore = {}
    lastBankByKey = {}
    lastRevisionByKey = {}
    forceDiskWriteFailForTest = false
end

--- 模拟磁盘写失败以验证内存兜底可读性（仅用于单元测试）
---@param enabled boolean
function SaveManager._SetForceDiskWriteFailForTest(enabled)
    forceDiskWriteFailForTest = (enabled == true)
end

return SaveManager
