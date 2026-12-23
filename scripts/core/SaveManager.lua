--- 本地双备份存档（主档 + .bak + revision + schemaVersion）与可选 clientCloud 异步摘要同步
--- 遵循 UrhoX 沙箱约束：不依赖标准 io 或文件删除库，无 File 环境自动降级为内存存储
local EraData = require("data.era_2015_2035")

---@class SaveManager
local SaveManager = {}

local SCHEMA_VERSION = 7
SaveManager.SCHEMA_VERSION = SCHEMA_VERSION
local MAX_HISTORY_COUNT = 20
local MAX_INT32 = 2147483647
local MIN_INT32 = -2147483647

-- 内存降级存储（纯 Lua 测试环境或无持久文件系统/写盘失败兜底时使用）
local memoryStore = {}
local lastBankByKey = {}
local lastRevisionByKey = {}
local forceDiskWriteFailForTest = false
local memoryOnlyForTest = false

--- 深拷贝并清洗 JSON 危险值（P2-01：NaN/±Inf 归零、稀疏整数表转字符串键防 cjson.encode 崩溃）
---@param val any
---@param seen? table
---@return any
local function deepCopy(val, seen)
    local t = type(val)
    if t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then
            return 0.0
        end
        return val
    end
    if t ~= "table" then
        return val
    end
    seen = seen or {}
    if seen[val] then
        return seen[val]
    end
    local copy = {}
    seen[val] = copy

    -- 探测是否为可能触发 cjson "excessively sparse array" 的稀疏整数键表（如按年份 2015/2018 索引的表）
    local intCount = 0
    local strCount = 0
    ---@type number
    local maxIntKey = 0
    ---@type number
    local minIntKey = math.huge
    for k in pairs(val) do
        if type(k) == "number" and k == math.floor(k) and k >= 1 then
            intCount = intCount + 1
            if k > maxIntKey then maxIntKey = k end
            if k < minIntKey then minIntKey = k end
        else
            strCount = strCount + 1
        end
    end
    local stringifyIntKeys = (intCount > 0) and (
        strCount > 0
        or (maxIntKey > 32 and maxIntKey > intCount * 4)
        or (minIntKey > 32)
    )

    for k, v in pairs(val) do
        local vt = type(v)
        if vt ~= "function" and vt ~= "userdata" and vt ~= "thread" then
            local keyCopy
            if type(k) == "table" then
                keyCopy = deepCopy(k, seen)
            elseif stringifyIntKeys and type(k) == "number" then
                keyCopy = tostring(k)
            else
                keyCopy = k
            end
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
    if memoryOnlyForTest then
        return nil
    end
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

---@param target table
---@param defaults table
---@param seen? table
local function mergeDefaults(target, defaults, seen)
    if type(target) ~= "table" or type(defaults) ~= "table" then
        return
    end
    seen = seen or {}
    if seen[defaults] then
        return
    end
    seen[defaults] = true
    for k, dv in pairs(defaults) do
        local tv = target[k]
        if tv == nil then
            target[k] = deepCopy(dv)
        elseif type(tv) == "table" and type(dv) == "table" then
            mergeDefaults(tv, dv, seen)
        end
    end
end

--- 对旧版或缺失关键子表的局内存档执行增量迁移（P2-01：最新 v6 完整存档不再无条件 mergeDefaults(GameState.New()) 避免幽灵回填污染）
---@param payload table
---@param fromVersion integer
---@return table
local function migrateRunState(payload, fromVersion)
    if type(payload) ~= "table" then
        return payload
    end
    local srcVer = math.floor(tonumber(fromVersion) or tonumber(payload.schema_version) or 0)
    local hadStoryTrack = (type(payload.story_track) == "string" and payload.story_track ~= "")
    local okGs, GameState = pcall(require, "core.GameState")

    local missingCoreSections = (type(payload.world) ~= "table")
        or (type(payload.resources) ~= "table")
        or (type(payload.buildings) ~= "table")
        or (type(payload.quests) ~= "table")
        or (type(payload.startup) ~= "table")
        or (type(payload.stats) ~= "table")
        or (type(payload.profile) ~= "table")

    if (srcVer < 6 or missingCoreSections)
        and okGs and type(GameState) == "table" and type(GameState.New) == "function" then
        local defaults = GameState.New({ start_year = tonumber(payload.start_year) or tonumber(payload.year) or 2015 })
        -- 避免回填覆盖玩家原有空数组/空记录（如 timeline / visited_routes）
        if type(payload.stats) == "table" and type(payload.stats.timeline) == "table" then
            defaults.stats.timeline = {}
        end
        if type(payload.route) == "table" and type(payload.route.visited_routes) == "table" then
            defaults.route.visited_routes = {}
        end
        mergeDefaults(payload, defaults)
    end
    if okGs and type(GameState) == "table" and type(GameState.EnsureNarrativeState) == "function" then
        GameState.EnsureNarrativeState(payload)
    end

    local normalized = false
    local db = payload.debt_and_buffs
    local su = payload.startup
    local b = payload.buildings

    -- 0. 多帮工旧档兼容：has_parttime_helper=true 时回填 helper_count=1
    if type(b) == "table" and b.has_parttime_helper == true and (tonumber(b.helper_count) or 0) < 1 then
        b.helper_count = 1
        normalized = true
    end

    -- 1. 降维打击旧档规范化：补齐限时剩余天数（无债且未查封时自动失效，否则给 3 天缓冲期）
    if type(db) == "table" and db.buff_demotion_strike == true then
        local daysLeft = math.floor(tonumber(db.buff_demotion_days_left) or 0)
        if srcVer < SCHEMA_VERSION and daysLeft <= 0 then
            local debt = tonumber(db.personal_debt) or 0.0
            local sealed = (type(su) == "table" and su.bankrupt_sealed == true)
            if debt <= 0.5 and not sealed then
                db.buff_demotion_strike = false
                db.buff_demotion_days_left = 0
            else
                db.buff_demotion_days_left = 3
            end
            normalized = true
            print(string.format(
                "[SaveManager] Migrated demotion buff (v%d -> v%d): active=%s, days_left=%d",
                srcVer,
                SCHEMA_VERSION,
                tostring(db.buff_demotion_strike),
                math.floor(tonumber(db.buff_demotion_days_left) or 0)
            ))
        end
    end

    -- 2. 融资防火墙与估值旧档一次性规范化
    if type(su) == "table" then
        local hasVc = type(su.vc_round) == "string" and su.vc_round ~= "" and su.vc_round ~= "none"
        if hasVc and su.mode == "bootstrap" then
            su.mode = "vc"
            normalized = true
            print(string.format("[SaveManager] Normalized startup mode to 'vc' for vc_round=%s (v%d -> v%d)", su.vc_round, srcVer, SCHEMA_VERSION))
        end
        if srcVer < SCHEMA_VERSION and su.active == true then
            local okSu, StartupService = pcall(require, "core.StartupService")
            if okSu and type(StartupService) == "table" and type(StartupService.RecalculateMetrics) == "function" then
                local oldVal = math.floor(tonumber(su.valuation) or 0)
                StartupService.RecalculateMetrics(payload)
                local newVal = math.floor(tonumber(su.valuation) or 0)
                if oldVal ~= newVal then
                    normalized = true
                    print(string.format("[SaveManager] Normalized startup valuation (v%d -> v%d): %d -> %d", srcVer, SCHEMA_VERSION, oldVal, newVal))
                end
            end
        end
    end

    -- 3. v6 多元开局与外扩街区旧档无缝迁移（绝不丢档，补齐 start_year / era_archetype / origin_profile / unlocked_districts / student_loan / narrative_history / phone_unread）
    if type(payload.start_year) ~= "number" or payload.start_year < 2008 or payload.start_year > 2024 then
        local curY = math.floor(tonumber(payload.year) or 2015)
        payload.start_year = (curY < 2015 and curY >= 2008) and curY or 2015
        normalized = true
    end
    if type(payload.era_archetype) ~= "string" or payload.era_archetype == "" then
        if type(EraData) == "table" and type(EraData.getEraArchetype) == "function" then
            local arch = EraData.getEraArchetype(payload.year or payload.start_year or 2015)
            payload.era_archetype = (type(arch) == "table" and arch.id) or "era_mobile_boom"
        else
            payload.era_archetype = "era_mobile_boom"
        end
        normalized = true
    end
    if not hadStoryTrack then
        payload.story_track = nil
        if okGs and type(GameState) == "table" and type(GameState.EnsureStoryTrack) == "function" then
            GameState.EnsureStoryTrack(payload)
        else
            payload.story_track = payload.era_archetype or "era_mobile_boom"
        end
        normalized = true
    end
    if type(payload.origin_profile) ~= "table" then
        payload.origin_profile = {
            background_id = "balanced",
            city_tier = (type(payload.profile) == "table" and payload.profile.city) or "tier2",
            traits = {},
            modifiers = {},
        }
        normalized = true
    else
        if type(payload.origin_profile.background_id) ~= "string" or payload.origin_profile.background_id == "" then
            payload.origin_profile.background_id = "balanced"
        end
        if type(payload.origin_profile.city_tier) ~= "string" or payload.origin_profile.city_tier == "" then
            payload.origin_profile.city_tier = (type(payload.profile) == "table" and payload.profile.city) or "tier2"
        end
        if type(payload.origin_profile.traits) ~= "table" then
            payload.origin_profile.traits = {}
        end
        if type(payload.origin_profile.modifiers) ~= "table" then
            payload.origin_profile.modifiers = {}
        end
    end
    if type(payload.world) == "table" then
        if type(payload.world.unlocked_districts) ~= "table" then
            payload.world.unlocked_districts = { west = false, east = false, north = false }
            normalized = true
        else
            payload.world.unlocked_districts.west = (payload.world.unlocked_districts.west == true)
            payload.world.unlocked_districts.east = (payload.world.unlocked_districts.east == true)
            payload.world.unlocked_districts.north = (payload.world.unlocked_districts.north == true)
        end
    end
    if type(payload.finance) == "table" and type(payload.finance.student_loan) ~= "number" then
        payload.finance.student_loan = 0.0
        normalized = true
    end
    if type(payload.narrative_history) ~= "table" then
        payload.narrative_history = {}
        normalized = true
    end
    if type(payload.phone_unread) ~= "number" then
        payload.phone_unread = 0
        normalized = true
    end

    -- 4. v7 Sprint 2 词条盘 / AI 替回 / 动态犹大 / 黑天鹅 / 永久伤疤 / 毒舌账单增量迁移（绝不触发完整重开）
    if type(payload.synergy_deck) ~= "table" then
        payload.synergy_deck = {
            max_slots = 4,
            slots = { false, false, false, false, false, false },
            unlocked_cards = {},
            equipped_map = {},
        }
        normalized = true
    end
    if type(payload.ai_reply) ~= "table" then
        payload.ai_reply = {
            enabled = false,
            count = 0,
            targets = {},
            samples = {},
            exposed_2030 = false,
        }
        normalized = true
    end
    if type(payload.judas_state) ~= "table" then
        payload.judas_state = {
            risk_score = 0,
            triggered = false,
            resolved = false,
            choice_id = nil,
            trigger_year = 0,
            betrayed_npc = "chen_xiaoman",
        }
        normalized = true
    end
    if type(payload.black_swan_done) ~= "table" then
        payload.black_swan_done = {}
        normalized = true
    end
    if type(payload.memory) == "table" then
        if type(payload.memory.scars) ~= "table" then
            payload.memory.scars = {}
            normalized = true
        end
        if type(payload.memory.receipt_deeds) ~= "table" then
            payload.memory.receipt_deeds = {}
            normalized = true
        end
    end

    payload.schema_version = SCHEMA_VERSION
    if srcVer ~= SCHEMA_VERSION or normalized then
        print(string.format("[SaveManager] Migrated run save schemaVersion %d -> %d", srcVer, SCHEMA_VERSION))
    end
    return payload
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
    if type(decoded.payload) ~= "table" then
        return nil
    end
    local rev = math.floor(tonumber(decoded.revision) or 0)
    if rev < 0 then
        return nil
    end
    local sv = math.floor(tonumber(decoded.schemaVersion) or 0)
    return {
        schemaVersion = sv,
        revision = rev,
        savedAt = tonumber(decoded.savedAt) or 0,
        tombstone = decoded.tombstone == true,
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
---@return integer schemaVersion
local function readDualSlot(baseKey)
    local fileApi = getFileApi()
    local mem = memoryStore[baseKey]
    ---@type table|nil
    local memPayload = nil
    local memRev = 0
    local memSchema = SCHEMA_VERSION
    if type(mem) == "table" and type(mem.payload) == "table" then
        memPayload = mem.payload
        memRev = math.floor(tonumber(mem.revision) or 1)
        memSchema = math.floor(tonumber(mem.schemaVersion) or SCHEMA_VERSION)
    end

    if not fileApi then
        if type(mem) == "table" and mem.tombstone == true then
            return nil, memRev, 1, memSchema
        end
        if memPayload ~= nil then
            return deepCopy(memPayload), memRev, 1, memSchema
        end
        return nil, 0, nil, 0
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
        if type(mem) == "table" and memRev > bestDisk.revision then
            lastRevisionByKey[baseKey] = memRev
            if mem.tombstone == true then
                return nil, memRev, bestBank, memSchema
            end
            if memPayload ~= nil then
                return deepCopy(memPayload), memRev, bestBank, memSchema
            end
        end
        lastBankByKey[baseKey] = bestBank
        lastRevisionByKey[baseKey] = bestDisk.revision
        if bestDisk.tombstone == true then
            return nil, bestDisk.revision, bestBank, math.floor(tonumber(bestDisk.schemaVersion) or 0)
        end
        return bestDisk.payload, bestDisk.revision, bestBank, math.floor(tonumber(bestDisk.schemaVersion) or 0)
    end

    -- 磁盘主/备文件均不存在或读取失败时，回读 memoryStore 兜底副本
    if type(mem) == "table" and mem.tombstone == true then
        lastRevisionByKey[baseKey] = memRev
        return nil, memRev, nil, memSchema
    end
    if memPayload ~= nil then
        lastRevisionByKey[baseKey] = memRev
        return deepCopy(memPayload), memRev, nil, memSchema
    end
    return nil, 0, nil, 0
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
        local envelope = {
            schemaVersion = SCHEMA_VERSION,
            revision = nextRev,
            savedAt = os.time(),
            payload = deepCopy(payload),
        }
        local jsonLib = getJsonLib()
        if jsonLib then
            local okEnc, encoded = pcall(jsonLib.encode, envelope)
            if not okEnc or type(encoded) ~= "string" then
                return false, "json_encode_failed"
            end
        end
        memoryStore[baseKey] = envelope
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
    local prevRev = math.floor(tonumber(lastRevisionByKey[baseKey]) or 0)
    local fileApi = getFileApi()
    if fileApi and prevRev <= 0 then
        local _, existingRev = readDualSlot(baseKey)
        prevRev = existingRev
    end
    local tombRev = prevRev + 1

    memoryStore[baseKey] = nil
    lastBankByKey[baseKey] = nil
    lastRevisionByKey[baseKey] = nil

    if not fileApi then
        return
    end
    local primaryPath, backupPath = getSlotPaths(baseKey)
    local stillExists = false
    if fileApi.fileSystem and type(fileApi.fileSystem.Delete) == "function" then
        pcall(function() fileApi.fileSystem:Delete(primaryPath) end)
        pcall(function() fileApi.fileSystem:Delete(backupPath) end)
        if type(fileApi.fileSystem.FileExists) == "function" then
            local ok1, ex1 = pcall(function() return fileApi.fileSystem:FileExists(primaryPath) end)
            local ok2, ex2 = pcall(function() return fileApi.fileSystem:FileExists(backupPath) end)
            stillExists = (ok1 and ex1 == true) or (ok2 and ex2 == true)
        end
    else
        stillExists = true
    end

    -- P2-01：若受限文件系统删除失败或无 Delete API，写入递增版本号的墓碑信封，根治删档后僵尸旧档复活
    if stillExists then
        local tombEnvelope = {
            schemaVersion = SCHEMA_VERSION,
            revision = tombRev,
            savedAt = os.time(),
            tombstone = true,
            payload = {},
        }
        local okEnc, encoded = pcall(fileApi.cjson.encode, tombEnvelope)
        if okEnc and type(encoded) == "string" then
            writeRawFile(fileApi, primaryPath, encoded)
            writeRawFile(fileApi, backupPath, encoded)
        end
        memoryStore[baseKey] = tombEnvelope
        lastRevisionByKey[baseKey] = tombRev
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
        unlocked_achievements = {},
        purchased_upgrades = {},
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
    local payload, _, _, fromVersion = readDualSlot(baseKey)
    if type(payload) ~= "table" then
        return nil, "no_save"
    end
    migrateRunState(payload, fromVersion)
    return payload, nil
end

--- 判断指定槽位是否存在有效 3D 存档（P2-01：轻量头检查，不再每次构造 GameState.New() 执行重度迁移）
---@param slotId? integer 默认 1
---@return boolean
function SaveManager.HasRun(slotId)
    local slot = math.max(1, math.floor(tonumber(slotId) or 1))
    local baseKey = string.format("run_slot_%d", slot)
    local payload = readDualSlot(baseKey)
    if type(payload) ~= "table" or payload.finished == true then
        return false
    end
    return type(payload.world) == "table" or type(payload.year) == "number" or type(payload.quests) == "table"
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
    if type(payload.unlocked_achievements) == "table" then
        meta.unlocked_achievements = deepCopy(payload.unlocked_achievements)
    end
    if type(payload.purchased_upgrades) == "table" then
        meta.purchased_upgrades = deepCopy(payload.purchased_upgrades)
    end
    if type(payload.history) == "table" then
        meta.history = deepCopy(payload.history)
    end
    return meta
end

--- 记录一局结算摘要到本地元进度，并返回更新后的 meta 与新增记忆碎片数
---@param endingResult table
---@param options? { skipMeta?: boolean, skip_meta?: boolean }
---@return table meta
---@return integer gainedShards
function SaveManager.RecordRunSummary(endingResult, options)
    local meta = SaveManager.LoadMeta()
    if type(endingResult) ~= "table" then
        return meta, 0
    end

    local totalScore = math.floor(tonumber(endingResult.total_score) or 0)
    local baseShards = math.max(1, math.floor(
        tonumber(endingResult.base_memory_shards)
            or tonumber(endingResult.memory_shards_gained)
            or math.max(1, math.floor(totalScore / 10))
    ))

    if type(options) == "table" and (options.skipMeta == true or options.skip_meta == true) then
        return meta, baseShards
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

    local bonusShards = (isNewEnding and 10 or 0) + newTitlesCount * 3
    local gainedShards = math.max(1, baseShards + bonusShards)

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

--- 创建默认用户设置（L6 设置面板持久化）
---@return table
function SaveManager.CreateDefaultSettings()
    return {
        master_volume = 0.8,
        camera_sensitivity = 1.0,
        invert_y = false,
    }
end

--- 读取本地持久化设置
---@return table
function SaveManager.LoadSettings()
    local defaults = SaveManager.CreateDefaultSettings()
    local payload = readDualSlot("settings_v1")
    if type(payload) ~= "table" then
        return defaults
    end
    local vol = tonumber(payload.master_volume)
    local volNum = defaults.master_volume
    if vol ~= nil and vol == vol then
        volNum = vol
    end
    volNum = math.max(0.0, math.min(1.0, volNum))

    local sens = tonumber(payload.camera_sensitivity)
    local sensNum = defaults.camera_sensitivity
    if sens ~= nil and sens == sens then
        sensNum = sens
    end
    sensNum = math.max(0.3, math.min(2.5, sensNum))

    return {
        master_volume = math.floor(volNum * 100.0 + 0.5) / 100.0,
        camera_sensitivity = math.floor(sensNum * 100.0 + 0.5) / 100.0,
        invert_y = payload.invert_y == true,
    }
end

--- 保存本地持久化设置
---@param settings table
---@return boolean ok, string mode
function SaveManager.SaveSettings(settings)
    local cur = SaveManager.LoadSettings()
    if type(settings) == "table" then
        if settings.master_volume ~= nil then
            local v = tonumber(settings.master_volume)
            if v ~= nil and v == v then
                cur.master_volume = math.floor(math.max(0.0, math.min(1.0, v)) * 100.0 + 0.5) / 100.0
            end
        end
        if settings.camera_sensitivity ~= nil then
            local s = tonumber(settings.camera_sensitivity)
            if s ~= nil and s == s then
                cur.camera_sensitivity = math.floor(math.max(0.3, math.min(2.5, s)) * 100.0 + 0.5) / 100.0
            end
        end
        if settings.invert_y ~= nil then
            cur.invert_y = settings.invert_y == true
        end
    end
    return writeDualSlot("settings_v1", cur)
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

--- 切换纯内存测试模式（跳过磁盘落盘但保留 cjson 编码校验，避免压测污染玩家真实存档）
---@param enabled boolean
function SaveManager._SetMemoryOnlyForTest(enabled)
    memoryOnlyForTest = (enabled == true)
end

return SaveManager
