-- ============================================================================
-- scripts/core/CommissionScheduler.lua
-- 通用限时动态委托调度器（按区域 zone / 年份区间 year_range / 权重 weight / 冷却与前置统一筛选）
-- 纯 Lua 5.4，零 3D/UI 引擎依赖，供夜市 StallGameplay3D 与孵化楼 StartupGameplay3D 共用
-- ============================================================================

local GameState = require("core.GameState")
local QuestManager = require("core.QuestManager")
local TimeCycleManager = require("core.TimeCycleManager")
local QuestsData = require("data.quests_m0_3d")

---@class CommissionScheduler
local CommissionScheduler = {}

CommissionScheduler.MIN_INTERVAL = 45.0
CommissionScheduler.MAX_INTERVAL = 75.0
CommissionScheduler.RETRY_INTERVAL = 5.0

-- 每个 state 独立保存各 zone 的倒计时（弱键防内存泄漏、测试隔离）
local timersByState = setmetatable({}, { __mode = "k" })

---@param state table
---@param zone string
---@return table<string, number>
local function getZoneTimers(state, zone)
    local t = timersByState[state]
    if t == nil then
        t = {}
        timersByState[state] = t
    end
    if t[zone] == nil then
        t[zone] = GameState.RandFloat(state, CommissionScheduler.MIN_INTERVAL, CommissionScheduler.MAX_INTERVAL)
    end
    return t
end

--- 判断动态委托是否允许在当前区域与上下文中触发
---@param def table
---@param ctxZone string
---@return boolean
local function matchesZone(def, ctxZone)
    local qZone = def.zone or "any"
    if qZone == "any" or ctxZone == "any" then
        return true
    end
    return qZone == ctxZone
end

--- 重置指定 state 的调度器倒计时（新局/读档/测试用）
---@param state table|nil
function CommissionScheduler.Reset(state)
    if state ~= nil then
        timersByState[state] = nil
    end
end

--- 获取当前状态与区域上下文下可触发的动态委托候选列表
---@param state table
---@param ctx? { zone?: string, near_stall?: boolean, stock?: number, weather?: string }
---@return { quest_id: string, quest: table, weight: number, prefer: boolean }[]
function CommissionScheduler.GetCandidates(state, ctx)
    local candidates = {}
    if type(state) ~= "table" or type(state.quests) ~= "table" then
        return candidates
    end
    local qStore = state.quests
    -- 同屏最多 1 个动态委托
    if qStore.active_dynamic_id ~= nil and qStore.states[qStore.active_dynamic_id] == "ACTIVE" then
        return candidates
    end
    -- 第一章首夜高潮完成前或首夜危机/跨年任务进行中不插播动态委托，保护全四轨主线节奏（P0-07）
    if not QuestManager.HasCompletedFirstNight(state) then
        return candidates
    end
    if QuestManager.IsInFirstNightCrisis(state) or QuestManager.IsInEraTransitionQuest(state) then
        return candidates
    end

    local c = type(ctx) == "table" and ctx or {}
    local ctxZone = c.zone or "any"
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local b = state.buildings or {}
    local su = state.startup or {}
    local curStock = (c.stock ~= nil) and GameState.SafeNum(c.stock, 0) or GameState.SafeNum(b.stall_stock, 0)
    local curWeather = c.weather or (state.world and state.world.weather) or "clear"

    for i = 1, #QuestsData.dynamic_quests do
        local def = QuestsData.dynamic_quests[i]
        local qid = def.quest_id
        local eligible = true

        if not matchesZone(def, ctxZone) then
            eligible = false
        elseif curYear < math.floor(GameState.SafeNum(def.era_year, 2015)) then
            eligible = false
        elseif not QuestManager.ArePrerequisitesMet(state, def) then
            eligible = false
        elseif QuestManager.IsDynamicOnCooldown(state, qid) then
            eligible = false
        end

        -- 区域专项条件（不再对所有委托一刀切要求靠近摊位）
        if eligible and def.require_near_stall == true and c.near_stall == false then
            eligible = false
        end
        if eligible and def.require_stall_level ~= nil then
            if GameState.SafeNum(b.stall_level, 0) < GameState.SafeNum(def.require_stall_level, 1) then
                eligible = false
            end
        end
        if eligible and def.min_stock ~= nil then
            if curStock < GameState.SafeNum(def.min_stock, 0) then
                eligible = false
            end
        end
        if eligible and def.require_office == true then
            local officeOk = (b.office_rented == true)
                and (su.active == true)
                and (su.bankrupt_sealed ~= true)
            if not officeOk then
                eligible = false
            end
        end

        if eligible then
            local w = math.max(1.0, GameState.SafeNum(def.weight, 10.0))
            if type(def.regret_boost) == "table"
                and type(def.regret_boost.quest_id) == "string"
                and QuestManager.IsActive(state, def.regret_boost.quest_id) then
                w = math.max(1.0, GameState.SafeNum(def.regret_boost.weight, w))
            end
            local prefer = (def.prefer_weather ~= nil and curWeather == def.prefer_weather)
            table.insert(candidates, {
                quest_id = qid,
                quest = def,
                weight = w,
                prefer = prefer,
            })
        end
    end

    return candidates
end

--- 从候选列表中按优先级与权重抽取一条委托
---@param state table
---@param candidates { quest_id: string, quest: table, weight: number, prefer: boolean }[]
---@return { quest_id: string, quest: table, weight: number, prefer: boolean }|nil
local function pickCandidate(state, candidates)
    if #candidates == 0 then
        return nil
    end
    for i = 1, #candidates do
        if candidates[i].prefer == true then
            return candidates[i]
        end
    end
    local totalWeight = 0.0
    for i = 1, #candidates do
        totalWeight = totalWeight + math.max(0.0, candidates[i].weight)
    end
    if totalWeight <= 0.0 then
        return candidates[1]
    end
    local roll = GameState.Rand(state) * totalWeight
    local acc = 0.0
    for i = 1, #candidates do
        acc = acc + math.max(0.0, candidates[i].weight)
        if roll <= acc then
            return candidates[i]
        end
    end
    return candidates[#candidates]
end

--- 驱动动态委托定时调度（按 zone 独立计时，同屏最多触发 1 条）
---@param state table
---@param dt number
---@param ctx? { zone?: string, near_stall?: boolean, stock?: number, weather?: string }
---@return { triggered: string|nil, quest: table|nil, weather_override: string|nil }
function CommissionScheduler.Tick(state, dt, ctx)
    local empty = { triggered = nil, quest = nil, weather_override = nil }
    local step = GameState.SafeNum(dt, 0.0)
    if type(state) ~= "table" or step <= 0.0 or TimeCycleManager.IsPaused(state) then
        return empty
    end

    local qStore = state.quests
    if type(qStore) ~= "table" then
        return empty
    end
    if qStore.active_dynamic_id ~= nil and qStore.states[qStore.active_dynamic_id] == "ACTIVE" then
        return empty
    end
    if not QuestManager.HasCompletedFirstNight(state) then
        return empty
    end
    if QuestManager.IsInFirstNightCrisis(state) or QuestManager.IsInEraTransitionQuest(state) then
        return empty
    end

    local c = type(ctx) == "table" and ctx or {}
    local zone = c.zone or "any"
    local timers = getZoneTimers(state, zone)
    timers[zone] = timers[zone] - step
    if timers[zone] > 0.0 then
        return empty
    end

    local candidates = CommissionScheduler.GetCandidates(state, c)
    if #candidates == 0 then
        timers[zone] = CommissionScheduler.RETRY_INTERVAL
        return empty
    end

    timers[zone] = GameState.RandFloat(state, CommissionScheduler.MIN_INTERVAL, CommissionScheduler.MAX_INTERVAL)
    local chosen = pickCandidate(state, candidates)
    if chosen == nil then
        return empty
    end

    local ok = QuestManager.TryTriggerDynamicCommission(state, chosen.quest_id)
    if not ok then
        return empty
    end

    return {
        triggered = chosen.quest_id,
        quest = chosen.quest,
        weather_override = chosen.quest.weather_override,
    }
end

--- 查询指定年份区间内的时代事件委托列表（M5 时代事件调度辅助）
---@param year integer
---@return table[]
function CommissionScheduler.GetEraEventsForYear(year)
    local y = math.floor(GameState.SafeNum(year, 2015))
    local out = {}
    for i = 1, #QuestsData.dynamic_quests do
        local def = QuestsData.dynamic_quests[i] --[[@as table]]
        if def.is_era_event == true then
            local minY = (type(def.year_range) == "table" and def.year_range[1]) or def.min_year or def.era_year or 2015
            local maxY = (type(def.year_range) == "table" and def.year_range[2]) or def.max_year or 2035
            if y >= minY and y <= maxY then
                table.insert(out, def)
            end
        end
    end
    return out
end

return CommissionScheduler
