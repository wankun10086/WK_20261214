--- 四层任务状态机（主线链 MQ_01-MQ_10 / 探索支线 SQ_01-SQ_04 / 限时突发委托 DQ_* / 当年遗憾 REGRET_*）
--- 支持复合 sub_objectives 自动进度与动态导航点、限时倒计时超时兜底（绝不卡主线）、统一 Notify 接口
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")
local QuestsData = require("data.quests_m0_3d")
local MemoryService = require("core.MemoryService")

---@class QuestManager
local QuestManager = {}

QuestManager.DYNAMIC_COOLDOWN_DAYS = 2

local TRACK_OPENING_QUEST_IDS = {
    era_cash_physical = "MQ08_01",
    era_mobile_boom = "MQ_01",
    era_traffic_resilience = "MQ20_01",
    era_ai_opc = "MQ24_01",
}

local TRACK_OPENING_SUMMARIES = {
    era_cash_physical = {
        track_id = "era_cash_physical",
        opening_quest_id = "MQ08_01",
        opening_title = "2008 实业与草根电商",
        opening_desc = "纯现金实业起盘，深耕西区老街铺面博弈与东区早期网店发货。",
        first_step_hint = "开局直找老周领实体行情手抄本，西区老城立即开放。",
    },
    era_mobile_boom = {
        track_id = "era_mobile_boom",
        opening_quest_id = "MQ_01",
        opening_title = "2015 夜市扫码与双创浪潮",
        opening_desc = "经典烤冷面推车起家，直面暴雨急单、极光咖啡馆 BP 与孵化楼 101。",
        first_step_hint = "踏出红砖南门找老周借二手铁板推车，收下第一声扫码叮咚。",
    },
    era_traffic_resilience = {
        track_id = "era_traffic_resilience",
        opening_quest_id = "MQ20_01",
        opening_title = "2020 云毕业与韧性保供",
        opening_desc = "补拍云毕业照，靠团购接龙群、西区保供冷链谈判与短视频逆势突围。",
        first_step_hint = "先找苏念在拱门补拍云毕业照，再打开[消息]拉起团购接龙群。",
    },
    era_ai_opc = {
        track_id = "era_ai_opc",
        opening_quest_id = "MQ24_01",
        opening_title = "2024 AI 超级个体 OPC",
        opening_desc = "跳过摆摊直入极光咖啡馆与算力谈判，点亮一人公司并出海路演。",
        first_step_hint = "开局直奔极光咖啡馆找周子杰立项 AI，东区出海港与北区算力同步开放。",
    },
}

--- 获取当前状态所属第 1 章主线轨道 ID
---@param state table|integer|string|nil
---@return string trackId
function QuestManager.GetStoryTrack(state)
    return GameState.ResolveStoryTrack(state)
end

--- 按 story_track 返回第 1 章开篇第一步主线任务 ID（2015 默认仍返回 MQ_01）
---@param state table|integer|string|nil
---@return string questId
function QuestManager.GetOpeningQuestId(state)
    local track = QuestManager.GetStoryTrack(state)
    return TRACK_OPENING_QUEST_IDS[track] or "MQ_01"
end

--- 获取指定年份或轨道的第 1 章专属开篇剧情摘要（供开局年份预览卡展示）
---@param yearOrTrack integer|string|table|nil
---@return { track_id: string, opening_quest_id: string, opening_title: string, opening_desc: string, first_step_hint: string }
function QuestManager.GetTrackOpeningSummary(yearOrTrack)
    local track = GameState.ResolveStoryTrack(yearOrTrack)
    local src = TRACK_OPENING_SUMMARIES[track] or TRACK_OPENING_SUMMARIES.era_mobile_boom
    return {
        track_id = src.track_id,
        opening_quest_id = src.opening_quest_id,
        opening_title = src.opening_title,
        opening_desc = src.opening_desc,
        first_step_hint = src.first_step_hint,
    }
end

local cachedEconomy = nil
local economyChecked = false

--- 安全获取 Economy 模块（支持并发模块尚未落盘时优雅回退）
---@return table|nil
local function getEconomy()
    if economyChecked then
        return cachedEconomy
    end
    local ok, mod = pcall(require, "core/Economy")
    if ok and type(mod) == "table" and type(mod.Scale) == "function" then
        cachedEconomy = mod
        economyChecked = true
        return cachedEconomy
    end
    local ok2, mod2 = pcall(require, "core.Economy")
    if ok2 and type(mod2) == "table" and type(mod2.Scale) == "function" then
        cachedEconomy = mod2
        economyChecked = true
        return cachedEconomy
    end
    return nil
end

--- 查询动态委托连续完成奖励倍率（第1次 100%，第2次 70%，第3次及以上 50%）
---@param state table
---@param questId string
---@return number
function QuestManager.GetDynamicRewardScale(state, questId)
    local qStore = state and state.quests
    local comps = qStore and qStore.dynamic_completions
    local count = (type(comps) == "table") and math.floor(GameState.SafeNum(comps[questId], 0)) or 0
    if count <= 0 then
        return 1.0
    elseif count == 1 then
        return 0.7
    else
        return 0.5
    end
end

--- 查询动态委托是否处于冷却期
---@param state table
---@param questId string
---@return boolean onCooldown, integer remainDays
function QuestManager.IsDynamicOnCooldown(state, questId)
    local qStore = state and state.quests
    local cds = qStore and qStore.dynamic_cooldowns
    local untilDay = (type(cds) == "table") and math.floor(GameState.SafeNum(cds[questId], 0)) or 0
    local curDay = math.floor(GameState.SafeNum(state and state.world and state.world.day, 1))
    if untilDay > curDay then
        return true, untilDay - curDay
    end
    return false, 0
end

---@param rewards table
---@param scale number
---@param year? integer
---@param useEconomy? boolean
---@return table
local function scaleRewards(rewards, scale, year, useEconomy)
    local eco = useEconomy and getEconomy() or nil
    if scale >= 0.999 and eco == nil then
        return rewards
    end
    local yr = math.floor(GameState.SafeNum(year, 2015))
    local out = {}
    for k, v in pairs(rewards) do
        if type(v) == "number" then
            if v > 0 then
                local baseVal = v
                if eco ~= nil and (k == "cash" or k == "company_cash") then
                    baseVal = GameState.SafeNum(eco.Scale(baseVal, yr, "reward"), baseVal)
                end
                out[k] = math.max(1, math.floor(baseVal * scale + 0.5))
            else
                out[k] = v
            end
        elseif type(v) == "table" and (k == "npc_affinity" or k == "skill" or k == "skills") then
            local sub = {}
            for sk, sv in pairs(v) do
                if type(sv) == "number" and sv > 0 then
                    sub[sk] = math.max(1, math.floor(sv * scale + 0.5))
                else
                    sub[sk] = sv
                end
            end
            out[k] = sub
        else
            out[k] = v
        end
    end
    return out
end

---@param questId string
---@return table|nil
function QuestManager.GetDef(questId)
    if type(questId) ~= "string" then
        return nil
    end
    return QuestsData.by_id[questId]
end

---@param state table
---@param questId string
---@return string
function QuestManager.GetState(state, questId)
    return (state.quests and state.quests.states and state.quests.states[questId]) or "LOCKED"
end

---@param state table
---@param questId string
---@return boolean
function QuestManager.IsCompleted(state, questId)
    return QuestManager.GetState(state, questId) == "COMPLETED"
end

---@param state table
---@param questId string
---@return boolean
function QuestManager.IsActive(state, questId)
    return QuestManager.GetState(state, questId) == "ACTIVE"
end

--- P0-07：跨四轨统一谓词——是否已完成首夜核心考验（替代散落全工程的硬编码 MQ_06）
---@param state table|nil
---@return boolean
function QuestManager.HasCompletedFirstNight(state)
    if type(state) ~= "table" then
        return false
    end
    local qStore = type(state.quests) == "table" and state.quests or nil
    if qStore == nil then
        return false
    end
    if qStore.first_night_settled == true then
        return true
    end
    local stMap = type(qStore.states) == "table" and qStore.states or {}
    if stMap["MQ_06"] == "COMPLETED"
        or stMap["MQ08_04"] == "COMPLETED"
        or stMap["MQ08_06"] == "COMPLETED"
        or stMap["MQ20_05"] == "COMPLETED"
        or stMap["MQ20_06"] == "COMPLETED"
        or stMap["MQ24_01"] == "COMPLETED" then
        return true
    end
    local laterIds = {
        "MQ_07", "MQ_08", "MQ_09", "MQ_10", "MQ_02_01",
        "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01", "MQ_04_02", "MQ_05_01", "MQ_05_02",
        "MQ08_05", "MQ08_07", "MQ08_08", "MQ08_09",
        "MQ20_07", "MQ20_08", "MQ20_09",
        "MQ24_02", "MQ24_03", "MQ24_04", "MQ24_05", "MQ24_06", "MQ24_07", "MQ24_08",
        "MQ_ERA_2011", "MQ_ERA_2015", "MQ_ERA_2027",
    }
    for i = 1, #laterIds do
        local qst = stMap[laterIds[i]]
        if qst == "ACTIVE" or qst == "COMPLETED" then
            return true
        end
    end
    local curY = math.floor(GameState.SafeNum(state.year, GameState.START_YEAR))
    local startY = math.floor(GameState.SafeNum(state.start_year, GameState.START_YEAR))
    return curY > startY
end

--- P0-07：跨四轨统一谓词——是否处于首夜高潮危机任务进行中（禁日结/禁插播动态委托）
---@param state table|nil
---@return boolean
function QuestManager.IsInFirstNightCrisis(state)
    if type(state) ~= "table" or type(state.quests) ~= "table" or type(state.quests.states) ~= "table" then
        return false
    end
    local stMap = state.quests.states
    return stMap["MQ_06"] == "ACTIVE"
        or stMap["MQ08_04"] == "ACTIVE"
        or stMap["MQ20_05"] == "ACTIVE"
end

--- P0-07：跨四轨统一谓词——是否已跨越首个时代里程碑（替代硬编码 MQ_10）
---@param state table|nil
---@return boolean
function QuestManager.HasCrossedFirstEra(state)
    if type(state) ~= "table" then
        return false
    end
    local stMap = (type(state.quests) == "table" and type(state.quests.states) == "table") and state.quests.states or {}
    if stMap["MQ_10"] == "COMPLETED"
        or stMap["MQ08_09"] == "COMPLETED"
        or stMap["MQ20_09"] == "COMPLETED"
        or stMap["MQ24_08"] == "COMPLETED" then
        return true
    end
    if type(state.stats) == "table" and GameState.SafeNum(state.stats.era_transitions, 0) >= 1 then
        return true
    end
    local curY = math.floor(GameState.SafeNum(state.year, GameState.START_YEAR))
    local startY = math.floor(GameState.SafeNum(state.start_year, GameState.START_YEAR))
    return curY > startY
end

--- P0-07：跨四轨统一谓词——当前是否正处于跨年纪念碑推进任务中（保护跨年节奏）
---@param state table|nil
---@return boolean
function QuestManager.IsInEraTransitionQuest(state)
    if type(state) ~= "table" or type(state.quests) ~= "table" or type(state.quests.states) ~= "table" then
        return false
    end
    local stMap = state.quests.states
    return stMap["MQ_10"] == "ACTIVE"
        or stMap["MQ08_09"] == "ACTIVE"
        or stMap["MQ20_09"] == "ACTIVE"
        or stMap["MQ24_08"] == "ACTIVE"
end

---@param state table
---@param def table
---@param opts? { allow_available?: boolean }
---@return boolean
local function prerequisitesMet(state, def, opts)
    if type(def) ~= "table" then
        return false
    end
    local curYear = math.floor(GameState.SafeNum(state and state.year, 2015))
    local minYear = def.min_year
    local maxYear = def.max_year
    if type(def.year_range) == "table" then
        if minYear == nil and def.year_range[1] ~= nil then
            minYear = def.year_range[1]
        end
        if maxYear == nil and def.year_range[2] ~= nil then
            maxYear = def.year_range[2]
        end
    end
    if type(def.prerequisites) == "table" then
        if minYear == nil and def.prerequisites.min_year ~= nil then
            minYear = def.prerequisites.min_year
        end
        if maxYear == nil and def.prerequisites.max_year ~= nil then
            maxYear = def.prerequisites.max_year
        end
    end
    if minYear ~= nil and curYear < math.floor(GameState.SafeNum(minYear, 2015)) then
        return false
    end
    if maxYear ~= nil and curYear > math.floor(GameState.SafeNum(maxYear, 2035)) then
        return false
    end

    -- L1：支持 NPC 好感度解锁条件 min_npc_relation（支持单条 { npc_id, value } 或数组）
    if type(def.min_npc_relation) == "table" then
        local npcs = state and state.family_state and state.family_state.npcs
        local function checkRelReq(req)
            if type(req) ~= "table" or type(req.npc_id) ~= "string" then
                return true
            end
            local npc = (type(npcs) == "table") and npcs[req.npc_id] or nil
            local curRel = npc and GameState.SafeNum(npc.relation, 0.0) or 0.0
            return curRel >= GameState.SafeNum(req.value, 50.0)
        end
        if def.min_npc_relation.npc_id ~= nil then
            if not checkRelReq(def.min_npc_relation) then
                return false
            end
        else
            for i = 1, #def.min_npc_relation do
                if not checkRelReq(def.min_npc_relation[i]) then
                    return false
                end
            end
        end
    end

    if opts and opts.allow_available == true then
        return true
    end

    if type(def.prerequisites) ~= "table" or #def.prerequisites == 0 then
        return true
    end
    local statesMap = state and state.quests and state.quests.states or {}
    for i = 1, #def.prerequisites do
        if statesMap[def.prerequisites[i]] ~= "COMPLETED" then
            return false
        end
    end
    return true
end

--- 检查指定任务的前置任务与年份区间是否已满足
---@param state table
---@param questIdOrDef string|table
---@return boolean
function QuestManager.ArePrerequisitesMet(state, questIdOrDef)
    local def = (type(questIdOrDef) == "table") and questIdOrDef or QuestManager.GetDef(questIdOrDef)
    if not def then
        return false
    end
    return prerequisitesMet(state, def)
end

---@param rawPos table|nil
---@return table|nil { x: number, y: number, z: number }
local function toPosTable(rawPos)
    if type(rawPos) ~= "table" then
        return nil
    end
    if rawPos.x ~= nil then
        return { x = rawPos.x + 0.0, y = (rawPos.y or 0.0) + 0.0, z = (rawPos.z or 0.0) + 0.0 }
    end
    if rawPos[1] ~= nil then
        return { x = rawPos[1] + 0.0, y = (rawPos[2] or 0.0) + 0.0, z = (rawPos[3] or 0.0) + 0.0 }
    end
    return nil
end

---@param obj table
---@param targetId string
---@return boolean
local function matchesTarget(obj, targetId)
    if targetId == "*" or obj.target_id == "*" then
        return true
    end
    if obj.target_id == targetId then
        return true
    end
    if type(obj.alt_target_ids) == "table" then
        for i = 1, #obj.alt_target_ids do
            if obj.alt_target_ids[i] == targetId then
                return true
            end
        end
    end
    return false
end

--- 自动挑选下一个应追踪的主线/活跃任务
---@param state table
---@return string|nil
local function pickBestTrackedId(state)
    local qStore = state.quests
    -- 优先：当前活跃主线
    for i = 1, #QuestsData.main_quests do
        local qid = QuestsData.main_quests[i].quest_id
        if qStore.states[qid] == "ACTIVE" then
            return qid
        end
    end
    -- 其次：活跃限时委托
    if qStore.active_dynamic_id and qStore.states[qStore.active_dynamic_id] == "ACTIVE" then
        return qStore.active_dynamic_id
    end
    -- 其次：活跃支线
    for i = 1, #QuestsData.side_quests do
        local qid = QuestsData.side_quests[i].quest_id
        if qStore.states[qid] == "ACTIVE" then
            return qid
        end
    end
    -- 最后：活跃遗憾任务
    if state.regret_id and qStore.states[state.regret_id] == "ACTIVE" then
        return state.regret_id
    end
    return nil
end

---@param state table
---@param questId string
---@param runSync boolean
---@return boolean ok, string message
local function startQuestInternal(state, questId, runSync)
    local def = QuestManager.GetDef(questId)
    if not def then
        return false, "未找到任务配置。"
    end
    local qStore = state.quests
    local cur = qStore.states[questId]
    if cur == "ACTIVE" then
        if runSync then
            QuestManager.SyncExistingProgress(state)
        end
        return true, "任务已在进行中。"
    end
    if cur == "COMPLETED" and def.type ~= "dynamic" then
        return false, "任务已完成。"
    end

    qStore.states[questId] = "ACTIVE"
    qStore.progress[questId] = 0
    if type(def.sub_objectives) == "table" and #def.sub_objectives > 0 then
        local subArr = {}
        for i = 1, #def.sub_objectives do
            subArr[i] = 0
        end
        qStore.sub_progress[questId] = subArr
    else
        qStore.sub_progress[questId] = nil
    end

    if (def.time_limit or 0) > 0 then
        qStore.timers[questId] = def.time_limit + 0.0
    else
        qStore.timers[questId] = nil
    end

    if def.type == "dynamic" and not def.is_mainline then
        qStore.active_dynamic_id = questId
    end

    if def.is_mainline or qStore.tracked_id == nil or qStore.states[qStore.tracked_id] ~= "ACTIVE" then
        if def.type ~= "regret" then
            qStore.tracked_id = questId
        elseif qStore.tracked_id == nil then
            qStore.tracked_id = questId
        end
    end

    if runSync then
        QuestManager.SyncExistingProgress(state)
    end

    return true, string.format("已接取任务【%s】", def.title)
end

--- 启动指定任务（初始化进度、复合子目标与限时倒计时，并自动幂等补齐已完成实绩）
---@param state table
---@param questId string
---@return boolean ok, string message
function QuestManager.StartQuest(state, questId)
    return startQuestInternal(state, questId, true)
end

--- 初始化新局全部任务状态（按 story_track 仅激活对应开篇主线第一步，2015 默认仍激活 MQ_01）
---@param state table
---@return table|nil initialTrackedQuest
function QuestManager.Init(state)
    local storyTrack = GameState.EnsureStoryTrack(state)
    local qStore = state.quests
    qStore.states = {}
    qStore.progress = {}
    qStore.sub_progress = {}
    qStore.timers = {}
    qStore.flags = {}
    qStore.active_dynamic_id = nil
    qStore.dynamic_cooldowns = {}
    qStore.dynamic_completions = {}
    qStore.completed_count = 0
    qStore.chapter = 1

    if storyTrack == "era_ai_opc" then
        qStore.flags.ai_track_office_grant = true
    end

    for i = 1, #QuestsData.all_quests do
        local def = QuestsData.all_quests[i]
        qStore.states[def.quest_id] = "LOCKED"
        qStore.progress[def.quest_id] = 0
    end

    -- 激活当年遗憾长期任务
    local regretId = state.regret_id or "REGRET_01"
    if QuestManager.GetDef(regretId) then
        QuestManager.StartQuest(state, regretId)
    end

    -- 按故事轨道激活对应第 1 章开篇第一步（2015 默认 MQ_01）
    local openingId = QuestManager.GetOpeningQuestId(state)
    if not QuestManager.GetDef(openingId) then
        openingId = "MQ_01"
    end
    QuestManager.StartQuest(state, openingId)
    qStore.tracked_id = openingId

    -- M8：初始化第 1 天 3 条每日日常任务（不影响主线追踪）
    state.daily_quests_day = 0
    state.daily_quest_ids = {}
    QuestManager.ResetDailyQuests(state, 1)

    return QuestManager.GetTrackedQuest(state)
end

--- 手动切换当前追踪任务
---@param state table
---@param questId string
---@return boolean ok
function QuestManager.SetTrackedQuest(state, questId)
    if state.quests.states[questId] == "ACTIVE" then
        state.quests.tracked_id = questId
        return true
    end
    return false
end

--- 构造任务运行时进度视图
---@param state table
---@param questId string
---@return table|nil
function QuestManager.GetProgress(state, questId)
    local def = QuestManager.GetDef(questId)
    if not def then
        return nil
    end
    local qStore = state.quests
    local qState = qStore.states[questId] or "LOCKED"
    local cur = math.floor(GameState.SafeNum(qStore.progress[questId], 0))
    local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
    local subViews = nil
    local activeSubIndex = nil
    local activeSubPos = nil
    local activeSubHint = nil
    local activeSubObjType = nil
    local activeSubTargetId = nil

    if type(def.sub_objectives) == "table" and #def.sub_objectives > 0 then
        subViews = {}
        local subProg = qStore.sub_progress[questId] or {}
        local totalTarget = 0
        local totalCur = 0
        for i = 1, #def.sub_objectives do
            local sub = def.sub_objectives[i]
            local sCur = math.floor(GameState.SafeNum(subProg[i], 0))
            local sTarget = math.max(1, math.floor(GameState.SafeNum(sub.target_count, 1)))
            local sDone = sCur >= sTarget
            totalTarget = totalTarget + sTarget
            totalCur = totalCur + math.min(sCur, sTarget)
            if not sDone and activeSubIndex == nil then
                activeSubIndex = i
                activeSubPos = toPosTable(sub.target_pos)
                activeSubHint = sub.label
                activeSubObjType = sub.objective_type
                activeSubTargetId = sub.target_id
            end
            table.insert(subViews, {
                index = i,
                id = sub.id,
                objective_type = sub.objective_type,
                target_id = sub.target_id,
                alt_target_ids = sub.alt_target_ids,
                target_pos = toPosTable(sub.target_pos),
                current = math.min(sCur, sTarget),
                target = sTarget,
                done = sDone,
                label = sub.label,
            })
        end
        cur = totalCur
        target = math.max(1, totalTarget)
    end

    local timeLeft = qStore.timers[questId]
    local targetPos = activeSubPos or toPosTable(def.target_pos)

    return {
        quest_id = def.quest_id,
        track = def.track,
        type = def.type,
        is_mainline = def.is_mainline == true,
        chapter = def.chapter,
        era_year = def.era_year,
        title = def.title,
        short_hint = activeSubHint or def.short_hint,
        full_hint = def.short_hint,
        objective_type = def.objective_type,
        active_objective_type = activeSubObjType or def.objective_type,
        target_id = def.target_id,
        active_target_id = activeSubTargetId or def.target_id,
        target_pos = targetPos,
        current = math.min(cur, target),
        target = target,
        ratio = GameState.Clamp(cur / target, 0.0, 1.0),
        progress_text = string.format("%d/%d", math.min(cur, target), target),
        sub_objectives = subViews,
        active_sub_index = activeSubIndex,
        time_left = timeLeft,
        time_limit = def.time_limit or 0,
        state = qState,
        unlock_3d_prop = def.unlock_3d_prop,
    }
end

--- 获取当前活跃的主线任务进度视图（支持全部 4 条第 1 章轨道及后续年代主线）
---@param state table
---@return table|nil
function QuestManager.GetActiveMainQuest(state)
    if type(state) ~= "table" or type(state.quests) ~= "table" or type(state.quests.states) ~= "table" then
        return nil
    end
    local statesMap = state.quests.states
    for i = 1, #QuestsData.main_quests do
        local qid = QuestsData.main_quests[i].quest_id
        if statesMap[qid] == "ACTIVE" then
            return QuestManager.GetProgress(state, qid)
        end
    end
    return nil
end

--- 获取当前追踪任务（自动回落至当前活跃主线）
---@param state table
---@return table|nil
function QuestManager.GetTrackedQuest(state)
    local qStore = state.quests
    local tid = qStore.tracked_id
    if not tid or qStore.states[tid] ~= "ACTIVE" then
        tid = pickBestTrackedId(state)
        qStore.tracked_id = tid
    end
    if not tid then
        return nil
    end
    return QuestManager.GetProgress(state, tid)
end

--- 获取当前追踪目标详情（自动定位未完成子目标的 objective_type / target_id / target_pos 与外扩区归属）
---@param state table
---@return table|nil
function QuestManager.GetTrackedTarget(state)
    local tracked = QuestManager.GetTrackedQuest(state)
    if not tracked then
        return nil
    end
    local pos = tracked.target_pos
    local isOuter = false
    local district = nil
    if type(pos) == "table" then
        local px = GameState.SafeNum(pos.x, 0.0)
        local pz = GameState.SafeNum(pos.z, 0.0)
        if px < -29.0 then
            isOuter = true
            district = "west"
        elseif px > 29.0 then
            isOuter = true
            district = "east"
        elseif pz > 29.0 then
            isOuter = true
            district = "north"
        end
    end
    return {
        quest_id = tracked.quest_id,
        title = tracked.title,
        short_hint = tracked.short_hint,
        objective_type = tracked.active_objective_type or tracked.objective_type,
        target_id = tracked.active_target_id or tracked.target_id,
        target_pos = pos,
        is_outer = isOuter,
        district = district,
    }
end

--- 获取当前追踪目标的 3D 坐标 { x, y, z }（自动定位到当前未完成的复合子目标！）
---@param state table
---@return table|nil { x: number, y: number, z: number }
function QuestManager.GetTrackedTargetPos(state)
    local tracked = QuestManager.GetTrackedQuest(state)
    if not tracked then
        return nil
    end
    return tracked.target_pos
end

--- 获取所有活跃任务列表
---@param state table
---@return table[]
function QuestManager.GetActiveQuests(state)
    local list = {}
    for i = 1, #QuestsData.all_quests do
        local qid = QuestsData.all_quests[i].quest_id
        if state.quests.states[qid] == "ACTIVE" then
            local prog = QuestManager.GetProgress(state, qid)
            if prog then
                table.insert(list, prog)
            end
        end
    end
    return list
end

--- 按 NPC ID 查询该角色当前头顶任务标记状态（供 WorldOverlay 投射 ! / ? / 急标）
---@param state table
---@param npcId string
---@return table { marker: string, quests: table[] }
function QuestManager.GetQuestsByNpc(state, npcId)
    local matched = {}
    local marker = "none"

    for i = 1, #QuestsData.all_quests do
        local def = QuestsData.all_quests[i]
        local st = state.quests.states[def.quest_id] or "LOCKED"
        local related = false
        local priorityMarker = "none"

        if st == "AVAILABLE" and def.giver_npc == npcId then
            related = true
            priorityMarker = (def.is_mainline or def.type == "main") and "main_avail" or "side_avail"
        elseif st == "ACTIVE" then
            if matchesTarget(def, npcId) or (npcId == "zhou_zijie" and def.target_id == "office_bug_zhou") then
                related = true
                if (def.time_limit or 0) > 0 then
                    priorityMarker = "urgent"
                elseif def.is_mainline or def.type == "main" then
                    priorityMarker = "main_avail"
                else
                    priorityMarker = "turnin"
                end
            elseif type(def.sub_objectives) == "table" then
                local subProg = state.quests.sub_progress[def.quest_id] or {}
                for idx = 1, #def.sub_objectives do
                    local sub = def.sub_objectives[idx]
                    local sCur = math.floor(GameState.SafeNum(subProg[idx], 0))
                    if sCur < (sub.target_count or 1) and ((sub.target_id ~= "*" and matchesTarget(sub, npcId)) or (npcId == "zhou_zijie" and sub.target_id == "office_bug_zhou")) then
                        related = true
                        priorityMarker = ((def.time_limit or 0) > 0 or sub.target_id == "office_bug_zhou") and "urgent" or "main_avail"
                        break
                    end
                end
            end
        end

        if related then
            local prog = QuestManager.GetProgress(state, def.quest_id)
            if prog then
                table.insert(matched, prog)
            end
            if priorityMarker == "urgent" then
                marker = "urgent"
            elseif priorityMarker == "main_avail" and marker ~= "urgent" then
                marker = "main_avail"
            elseif priorityMarker == "turnin" and marker ~= "urgent" and marker ~= "main_avail" then
                marker = "turnin"
            elseif priorityMarker == "side_avail" and marker == "none" then
                marker = "side_avail"
            end
        end
    end

    return {
        marker = marker,
        quests = matched,
    }
end

--- 执行任务数据中声明的 on_complete_effects
---@param state table
---@param effectsList table[]
---@param rewardScale? number
---@param useEconomy? boolean
local function applyOnCompleteEffects(state, effectsList, rewardScale, useEconomy)
    if type(effectsList) ~= "table" then
        return
    end
    local scale = GameState.SafeNum(rewardScale, 1.0)
    local eco = useEconomy and getEconomy() or nil
    local curYear = math.floor(GameState.SafeNum(state and state.year, 2015))
    for i = 1, #effectsList do
        local eff = effectsList[i]
        if type(eff) == "table" and type(eff.type) == "string" then
            local et = eff.type
            if et == "set_flag" and type(eff.key) == "string" then
                GameState.SetFlag(state, eff.key, eff.value ~= nil and eff.value or true)
            elseif et == "add_team_size" then
                if state.startup then
                    local cur = math.floor(GameState.SafeNum(state.startup.team_size, 1))
                    if eff.amount ~= nil then
                        cur = cur + math.floor(GameState.SafeNum(eff.amount, 0))
                    end
                    if eff.min ~= nil then
                        cur = math.max(cur, math.floor(GameState.SafeNum(eff.min, cur)))
                    end
                    if eff.min_size ~= nil then
                        cur = math.max(cur, math.floor(GameState.SafeNum(eff.min_size, cur)))
                    end
                    state.startup.team_size = math.max(1, cur)
                end
            elseif et == "set_red_flag" then
                if state.stall then
                    state.stall.has_red_flag = (eff.value ~= false)
                end
            elseif et == "add_company_cash" then
                if state.startup then
                    local amt = GameState.SafeNum(eff.amount, 0.0)
                    if amt > 0.0 and eco ~= nil and eff.scale_with_economy ~= false then
                        amt = GameState.SafeNum(eco.Scale(amt, curYear, "reward"), amt)
                    end
                    if amt > 0.0 and scale < 0.999 then
                        amt = math.max(1, math.floor(amt * scale + 0.5))
                    end
                    state.startup.company_cash = GameState.SafeNum(state.startup.company_cash, 0.0) + amt
                end
            elseif et == "add_pmf" then
                if state.startup then
                    local amt = GameState.SafeNum(eff.amount, 0.0)
                    state.startup.pmf = GameState.Clamp(GameState.SafeNum(state.startup.pmf, 0.0) + amt, 0.0, 100.0)
                end
            elseif et == "add_milestone" and type(eff.id) == "string" then
                GameState.AddMilestone(state, eff.id, eff.label or eff.id)
            elseif et == "unlock_prop" and type(eff.prop) == "string" then
                GameState.UnlockProp(state, eff.prop)
            elseif et == "apply_effects" and type(eff.effects) == "table" then
                GameState.ApplyEffects(state, eff.effects)
            end
        end
    end
end

--- 评估单条声明式同步条件
---@param state table
---@param cond table
---@return boolean
local function evalSyncCondition(state, cond)
    if type(cond) ~= "table" or type(cond.type) ~= "string" then
        return false
    end
    local ct = cond.type
    local b = state.buildings or {}
    local su = state.startup or {}
    local qStore = state.quests or {}

    if ct == "stall_level_gte" then
        return GameState.SafeNum(b.stall_level, 0) >= GameState.SafeNum(cond.value, 1)
    elseif ct == "has_helper" then
        local minCount = math.max(1, math.floor(GameState.SafeNum(cond.min_count or cond.value, 1)))
        if b.helper_count ~= nil and GameState.SafeNum(b.helper_count, 0) >= minCount then
            return true
        end
        return minCount <= 1 and b.has_parttime_helper == true
    elseif ct == "bp_signed" then
        return su.bp_signed == true
    elseif ct == "office_rented" then
        return b.office_rented == true
    elseif ct == "office_prototype_done" then
        return b.office_prototype_done == true
    elseif ct == "office_slot_built" then
        local slotIdx = math.floor(GameState.SafeNum(cond.slot, 1))
        return type(b.office_slots) == "table" and b.office_slots[slotIdx] == true
    elseif ct == "pivoted_to_opc" then
        return su.pivoted_to_opc == true
    elseif ct == "rain_awning_up" then
        return b.rain_awning_up == true
    elseif ct == "narrative_completed" then
        local hist = state.narrative_history
        if type(hist) ~= "table" or type(cond.narrative_id) ~= "string" then
            return false
        end
        local rec = hist[cond.narrative_id]
        if rec == nil then
            return false
        end
        if type(cond.exclude_choice) == "string" and type(rec) == "table" and rec.choice_id == cond.exclude_choice then
            return false
        end
        return true
    elseif ct == "has_flag" then
        if cond.value ~= nil then
            return MemoryService.GetValue(state, cond.key) == cond.value
        end
        return MemoryService.Has(state, cond.key)
    elseif ct == "quest_completed" then
        return type(qStore.states) == "table" and qStore.states[cond.quest_id] == "COMPLETED"
    elseif ct == "was_bankrupt_debt_cleared" then
        local maxDebt = GameState.SafeNum(cond.max_debt, 1.0)
        return state.debt_and_buffs ~= nil
            and state.debt_and_buffs.was_bankrupt == true
            and GameState.SafeNum(state.debt_and_buffs.personal_debt, 0.0) <= maxDebt
    elseif ct == "year_gte" then
        return GameState.SafeNum(state.year, 2015) >= GameState.SafeNum(cond.value, 2015)
    elseif ct == "total_served_gte" then
        local served = GameState.SafeNum(state.stall and state.stall.total_served, 0)
        return served >= GameState.SafeNum(cond.value, 1)
    elseif ct == "pmf_gte" then
        return GameState.SafeNum(su.pmf, 0) >= GameState.SafeNum(cond.value, 50)
    elseif ct == "npc_relation_gte" then
        local npcs = state.family_state and state.family_state.npcs
        local npc = (type(npcs) == "table" and type(cond.npc_id) == "string") and npcs[cond.npc_id] or nil
        return npc ~= nil and GameState.SafeNum(npc.relation, 0) >= GameState.SafeNum(cond.value, 60)
    elseif ct == "has_house" then
        if state.finance and state.finance.has_house == true then
            return true
        end
        local le = state.life_ext
        if type(le) == "table" then
            if type(le.owned_houses) == "table" and #le.owned_houses > 0 then
                return true
            end
            if type(le.houses) == "table" and next(le.houses) ~= nil then
                return true
            end
        end
        return false
    elseif ct == "parents_rel_gte" then
        local prel = GameState.SafeNum(state.family_state and state.family_state.parents_rel, 0)
        return prel >= GameState.SafeNum(cond.value, 80)
    elseif ct == "all" then
        if type(cond.conditions) ~= "table" or #cond.conditions == 0 then
            return false
        end
        for i = 1, #cond.conditions do
            if not evalSyncCondition(state, cond.conditions[i]) then
                return false
            end
        end
        return true
    elseif ct == "any" then
        if type(cond.conditions) ~= "table" or #cond.conditions == 0 then
            return false
        end
        for i = 1, #cond.conditions do
            if evalSyncCondition(state, cond.conditions[i]) then
                return true
            end
        end
        return false
    end
    return false
end

--- 评估一组声明式同步条件（默认全部满足，支持 sync_mode = "any"）
---@param state table
---@param conditions table[]
---@param mode? string
---@return boolean
local function evalSyncConditions(state, conditions, mode)
    if type(conditions) ~= "table" or #conditions == 0 then
        return false
    end
    if mode == "any" then
        for i = 1, #conditions do
            if evalSyncCondition(state, conditions[i]) then
                return true
            end
        end
        return false
    end
    for i = 1, #conditions do
        if not evalSyncCondition(state, conditions[i]) then
            return false
        end
    end
    return true
end

--- 内部：完成指定任务、发放奖励、解锁 3D 道具与后续任务链
---@param state table
---@param def table
---@param opts? { is_fallback?: boolean, skip_rewards?: boolean, from_sync?: boolean }
---@return table completionRecord
local function completeQuest(state, def, opts)
    opts = opts or {}
    local qid = def.quest_id
    local qStore = state.quests

    qStore.states[qid] = "COMPLETED"
    qStore.timers[qid] = nil
    if qStore.active_dynamic_id == qid then
        qStore.active_dynamic_id = nil
    end
    qStore.completed_count = qStore.completed_count + 1
    state.stats.quests_completed = state.stats.quests_completed + 1

    local rewardScale = 1.0
    local isRepeatableDynamic = (def.type == "dynamic" and not def.is_mainline)
    if isRepeatableDynamic then
        rewardScale = QuestManager.GetDynamicRewardScale(state, qid)
        if type(qStore.dynamic_completions) ~= "table" then
            qStore.dynamic_completions = {}
        end
        if type(qStore.dynamic_cooldowns) ~= "table" then
            qStore.dynamic_cooldowns = {}
        end
        local prevCount = math.floor(GameState.SafeNum(qStore.dynamic_completions[qid], 0))
        qStore.dynamic_completions[qid] = prevCount + 1
        local curDay = math.floor(GameState.SafeNum(state.world and state.world.day, 1))
        qStore.dynamic_cooldowns[qid] = curDay + QuestManager.DYNAMIC_COOLDOWN_DAYS
    end

    local appliedRewards = {}
    if not opts.skip_rewards and type(def.rewards) == "table" then
        local effectiveRewards = isRepeatableDynamic
            and scaleRewards(def.rewards, rewardScale, state.year, true)
            or def.rewards
        appliedRewards = GameState.ApplyEffects(state, effectiveRewards)
    end

    local unlockedProps = GameState.UnlockProp(state, def.unlock_3d_prop)
    if type(def.on_complete_effects) == "table" and #def.on_complete_effects > 0 then
        applyOnCompleteEffects(state, def.on_complete_effects, rewardScale, isRepeatableDynamic)
    elseif qid == "SQ_01" then
        if state.stall then
            state.stall.has_red_flag = true
        end
    elseif qid == "SQ_04" then
        GameState.SetFlag(state, "hired_xiaoman", true)
        GameState.AdjustNpcTrust(state, "chen_xiaoman", 10.0)
        if state.startup then
            state.startup.team_size = math.max(math.floor(GameState.SafeNum(state.startup.team_size, 1)), 3)
        end
    end
    -- 关键剧情任务自动沉淀蝴蝶效应记忆锚点，保证 3/5/10 年后产生回响
    if qid == "MQ_06" then
        -- Sprint 2A：取消正常游玩强行自动写 MEM_2015_LINMO_EGG 的伪感动，改为玩家铁板实操触发 StallService.RecordSilentCookingDeed("linmo_free_egg")；仅 Bot/速通测试模式保留兼容兜底
        local isBotFast = (rawget(_G, "V") ~= nil)
            or (rawget(_G, "__BOT_ACTIVE") == true)
            or (rawget(_G, "__BOT_RUNNING") == true)
            or (state.fastStoryMode == true)
        if isBotFast then
            MemoryService.Record(state, "MEM_2015_LINMO_EGG", { year = state.year })
        end
    elseif qid == "MQ_08" or qid == "MQ24_01" then
        MemoryService.Record(state, "MEM_2015_NAPKIN_BP", { year = state.year })
    elseif qid == "SQ_03" or qid == "MQ20_01" then
        MemoryService.Record(state, "MEM_2015_SUNIAN_ARCH", { year = state.year })
    elseif qid == "MQ_03_01" then
        MemoryService.Record(state, "MEM_2020_FAIR_SUPPLY", { year = state.year })
    elseif qid == "MQ24_06" then
        MemoryService.Record(state, "MEM_2023_LU_PARTNER", { year = state.year })
    end
    if type(def.memory_flag) == "string" and def.memory_flag ~= "" then
        MemoryService.Record(state, def.memory_flag, { year = state.year })
    end
    if def.type == "regret" and state.profile.regret and state.profile.regret.id == qid then
        state.profile.regret.fulfilled = true
        GameState.AddMilestone(state, "regret_fulfilled_" .. qid, "弥补当年遗憾：" .. def.title)
    end

    if def.is_mainline then
        GameState.AddTimeline(state, string.format("完成主线【%s】。", def.title), "quest")
    end

    -- L5 成就联动钩子（离线/未加载时安全静默，不阻断任务结算）
    pcall(function()
        local okA, Ach = pcall(require, "core.AchievementBridge")
        if not okA or type(Ach) ~= "table" then
            okA, Ach = pcall(require, "core/AchievementBridge")
        end
        if okA and type(Ach) == "table" and type(Ach.OnQuestCompleted) == "function" then
            Ach.OnQuestCompleted(state, qid)
        end
    end)

    -- 自动解锁并推进后续任务
    local unlockedNext = {}
    if type(def.next_quests) == "table" then
        local curYear = math.floor(GameState.SafeNum(state and state.year, 2015))
        for i = 1, #def.next_quests do
            local nextId = def.next_quests[i]
            local nextDef = QuestManager.GetDef(nextId)
            if nextDef and qStore.states[nextId] == "LOCKED" then
                local canUnlock = prerequisitesMet(state, nextDef)
                if not canUnlock and def.bypass_next_prereq == true then
                    local reqMinYear = nextDef.min_year or nextDef.era_year
                    if reqMinYear == nil or curYear >= math.floor(GameState.SafeNum(reqMinYear, 2008)) then
                        canUnlock = true
                    end
                end
                if canUnlock then
                    if nextDef.is_mainline == true or nextDef.type == "main" or nextDef.type == "upgrade" then
                        startQuestInternal(state, nextId, not opts.from_sync)
                        table.insert(unlockedNext, nextId)
                    elseif nextDef.type == "side" then
                        qStore.states[nextId] = "AVAILABLE"
                        table.insert(unlockedNext, nextId)
                    end
                end
            end
        end
    end

    -- 刷新追踪目标
    qStore.tracked_id = pickBestTrackedId(state)

    return {
        quest_id = qid,
        title = def.title,
        is_fallback = opts.is_fallback == true,
        reward_scale = rewardScale,
        rewards = appliedRewards,
        unlocked_props = unlockedProps,
        unlocked_next = unlockedNext,
        triggers_first_night_unlock = def.triggers_first_night_unlock == true,
    }
end

--- 幂等补齐已有游戏状态对应的活跃任务进度（防止越序交互或读档引发 MQ_04/MQ_07/MQ_08/MQ_09 永久软锁）
---@param state table
---@return table syncResult { changed: boolean, progressed: table[], completed: table[], unlocked: string[], unlocked_props: string[] }
function QuestManager.SyncExistingProgress(state)
    ---@type boolean
    local anyChanged = false
    local out = {
        changed = false,
        progressed = {},
        completed = {},
        unlocked = {},
        unlocked_props = {},
    }
    if type(state) ~= "table" or type(state.quests) ~= "table" or type(state.quests.states) ~= "table" then
        return out
    end

    local qStore = state.quests

    ---@param def table
    local function recordCompleted(def)
        local rec = completeQuest(state, def, { from_sync = true })
        anyChanged = true
        out.changed = true
        table.insert(out.completed, rec)
        for j = 1, #rec.unlocked_next do
            table.insert(out.unlocked, rec.unlocked_next[j])
        end
        for j = 1, #rec.unlocked_props do
            table.insert(out.unlocked_props, rec.unlocked_props[j])
        end
    end

    ---@param qid string
    ---@param def table
    ---@return integer[]
    local function ensureSubProg(qid, def)
        local subProg = qStore.sub_progress[qid]
        if type(subProg) ~= "table" then
            subProg = {}
            for sIdx = 1, #def.sub_objectives do
                subProg[sIdx] = 0
            end
            qStore.sub_progress[qid] = subProg
        end
        return subProg
    end

    for _ = 1, 8 do
        local passChanged = false

        -- 数据驱动遍历所有 ACTIVE 任务，评估声明式 sync_conditions（含复合子目标与整任务条件）
        for i = 1, #QuestsData.all_quests do
            local def = QuestsData.all_quests[i]
            local qid = def.quest_id
            if qStore.states[qid] == "ACTIVE" then
                if type(def.sub_objectives) == "table" and #def.sub_objectives > 0 then
                    local hasSubSync = false
                    for sIdx = 1, #def.sub_objectives do
                        local sub = def.sub_objectives[sIdx]
                        if type(sub.sync_conditions) == "table" and #sub.sync_conditions > 0 then
                            hasSubSync = true
                            break
                        end
                    end
                    local topSyncMet = type(def.sync_conditions) == "table"
                        and #def.sync_conditions > 0
                        and evalSyncConditions(state, def.sync_conditions, def.sync_mode)

                    if hasSubSync or topSyncMet then
                        local subProg = ensureSubProg(qid, def)
                        local subChanged = false
                        local allDone = true
                        local totalDone = 0
                        for sIdx = 1, #def.sub_objectives do
                            local sub = def.sub_objectives[sIdx]
                            local sTarget = math.max(1, math.floor(GameState.SafeNum(sub.target_count, 1)))
                            local sCur = math.floor(GameState.SafeNum(subProg[sIdx], 0))
                            if sCur < sTarget then
                                if topSyncMet or (type(sub.sync_conditions) == "table" and evalSyncConditions(state, sub.sync_conditions, sub.sync_mode)) then
                                    sCur = sTarget
                                    subProg[sIdx] = sCur
                                    subChanged = true
                                end
                            end
                            totalDone = totalDone + math.min(sCur, sTarget)
                            if sCur < sTarget then
                                allDone = false
                            end
                        end
                        if subChanged then
                            qStore.progress[qid] = totalDone
                            anyChanged = true
                            out.changed = true
                            passChanged = true
                            table.insert(out.progressed, { quest_id = qid, progress = totalDone })
                            if allDone then
                                recordCompleted(def)
                            end
                        end
                    end
                elseif type(def.sync_conditions) == "table" and #def.sync_conditions > 0 then
                    if evalSyncConditions(state, def.sync_conditions, def.sync_mode) then
                        local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
                        qStore.progress[qid] = target
                        table.insert(out.progressed, { quest_id = qid, progress = target, target = target })
                        recordCompleted(def)
                        passChanged = true
                    end
                end
            end
        end

        if not passChanged then
            break
        end
    end

    if anyChanged then
        qStore.tracked_id = pickBestTrackedId(state)
    end
    return out
end

--- 统一任务事件通知接口：推进所有匹配的活跃任务及复合子目标
---@param state table
---@param eventType ObjectiveType
---@param targetId string
---@param amount? integer
---@return table result { progressed: table[], completed: table[], unlocked: string[], unlocked_props: string[], accepted_sides: string[] }
function QuestManager.Notify(state, eventType, targetId, amount)
    local delta = math.max(1, math.floor(GameState.SafeNum(amount, 1)))
    local qStore = state.quests
    local out = {
        progressed = {},
        completed = {},
        unlocked = {},
        unlocked_props = {},
        accepted_sides = {},
    }

    -- 1. 与可接支线的 NPC 对话时自动接取该支线（记录本帧新接取 ID，禁止同帧直接推进）
    ---@type table<string, boolean>
    local acceptedSet = {}
    if eventType == "talk" then
        for i = 1, #QuestsData.side_quests do
            local sdef = QuestsData.side_quests[i] --[[@as table]]
            local curSt = qStore.states[sdef.quest_id]
            if sdef.giver_npc == targetId then
                if curSt == "AVAILABLE" and prerequisitesMet(state, sdef, { allow_available = true }) then
                    QuestManager.StartQuest(state, sdef.quest_id)
                    table.insert(out.accepted_sides, sdef.quest_id)
                    acceptedSet[sdef.quest_id] = true
                elseif curSt == "LOCKED" and (sdef.is_relation_quest == true or sdef.is_life_quest == true or sdef.min_npc_relation ~= nil)
                    and prerequisitesMet(state, sdef) then
                    QuestManager.StartQuest(state, sdef.quest_id)
                    table.insert(out.accepted_sides, sdef.quest_id)
                    acceptedSet[sdef.quest_id] = true
                end
            end
        end
    end

    -- 2. 快照当前 ACTIVE 任务列表，排除本帧新接取支线，避免同帧误触发交付或后续任务
    ---@type string[]
    local activeIds = {}
    for i = 1, #QuestsData.all_quests do
        local qid = QuestsData.all_quests[i].quest_id
        if type(qid) == "string" and qStore.states[qid] == "ACTIVE" and not acceptedSet[qid] then
            table.insert(activeIds, qid)
        end
    end

    -- 3. 逐个推进匹配任务（复合子目标默认严格按序推进，除非任务显式标 unordered = true）
    for i = 1, #activeIds do
        local qid = activeIds[i]
        local def = QuestManager.GetDef(qid)
        if def and qStore.states[qid] == "ACTIVE" then
            if type(def.sub_objectives) == "table" and #def.sub_objectives > 0 then
                local subProg = qStore.sub_progress[qid]
                if type(subProg) ~= "table" then
                    subProg = {}
                    for sIdx = 1, #def.sub_objectives do
                        subProg[sIdx] = 0
                    end
                    qStore.sub_progress[qid] = subProg
                end

                local isUnordered = (def.unordered == true)
                local prevAllDone = true
                local anySubChanged = false
                local allSubDone = true
                local totalDone = 0
                for sIdx = 1, #def.sub_objectives do
                    local sub = def.sub_objectives[sIdx]
                    local sCur = math.floor(GameState.SafeNum(subProg[sIdx], 0))
                    local sTarget = math.max(1, math.floor(GameState.SafeNum(sub.target_count, 1)))
                    local wasDone = (sCur >= sTarget)
                    local canAdvance = isUnordered or prevAllDone
                    if canAdvance and (not wasDone) and sub.objective_type == eventType and matchesTarget(sub, targetId) then
                        sCur = math.min(sTarget, sCur + delta)
                        subProg[sIdx] = sCur
                        anySubChanged = true
                    end
                    totalDone = totalDone + math.min(sCur, sTarget)
                    if sCur < sTarget then
                        allSubDone = false
                    end
                    if not wasDone then
                        prevAllDone = false
                    end
                end

                if anySubChanged then
                    qStore.progress[qid] = totalDone
                    table.insert(out.progressed, { quest_id = qid, progress = totalDone })
                    if allSubDone then
                        local rec = completeQuest(state, def)
                        table.insert(out.completed, rec)
                        for j = 1, #rec.unlocked_next do
                            table.insert(out.unlocked, rec.unlocked_next[j])
                        end
                        for j = 1, #rec.unlocked_props do
                            table.insert(out.unlocked_props, rec.unlocked_props[j])
                        end
                    end
                end
            else
                if def.objective_type == eventType and matchesTarget(def, targetId) then
                    local cur = math.floor(GameState.SafeNum(qStore.progress[qid], 0))
                    local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
                    local nextVal = math.min(target, cur + delta)
                    if nextVal > cur then
                        qStore.progress[qid] = nextVal
                        table.insert(out.progressed, { quest_id = qid, progress = nextVal, target = target })
                        if nextVal >= target then
                            local rec = completeQuest(state, def)
                            table.insert(out.completed, rec)
                            for j = 1, #rec.unlocked_next do
                                table.insert(out.unlocked, rec.unlocked_next[j])
                            end
                            for j = 1, #rec.unlocked_props do
                                table.insert(out.unlocked_props, rec.unlocked_props[j])
                            end
                        end
                    end
                end
            end
        end
    end

    return out
end

--- 驱动限时委托倒计时与超时兜底（绝不卡死主线！）
---@param state table
---@param dt number
---@return table tickResult { expired: table[], completed_fallback: table[] }
function QuestManager.Update(state, dt)
    local step = GameState.SafeNum(dt, 0.0)
    local out = {
        expired = {},
        completed_fallback = {},
    }
    if step <= 0.0 then
        return out
    end

    local qStore = state.quests
    ---@type string[]
    local timedIds = {}
    for qid, rem in pairs(qStore.timers) do
        if type(qid) == "string" and type(rem) == "number" and qStore.states[qid] == "ACTIVE" then
            table.insert(timedIds, qid)
        end
    end

    for i = 1, #timedIds do
        local qid = timedIds[i]
        local def = QuestManager.GetDef(qid)
        local rem = GameState.SafeNum(qStore.timers[qid], 0.0) - step
        if rem > 0.0 then
            qStore.timers[qid] = rem
        else
            qStore.timers[qid] = nil
            if def then
                -- 施加温和超时惩罚
                if type(def.fail_penalty) == "table" then
                    if def.fail_penalty.rep ~= nil then
                        GameState.ApplyEffects(state, { rep = def.fail_penalty.rep })
                    end
                    if def.fail_penalty.stock_loss_ratio ~= nil and not state.buildings.rain_awning_up then
                        local loss = math.floor(state.buildings.stall_stock * GameState.SafeNum(def.fail_penalty.stock_loss_ratio, 0.30))
                        state.buildings.stall_stock = math.max(0, state.buildings.stall_stock - loss)
                    end
                end

                if def.is_mainline == true then
                    -- 主线限时高潮超时兜底：不卡主线，温和收束后自动推进后续任务！
                    local rec = completeQuest(state, def, { is_fallback = true, skip_rewards = true })
                    table.insert(out.completed_fallback, rec)
                else
                    qStore.states[qid] = "EXPIRED"
                    if qStore.active_dynamic_id == qid then
                        qStore.active_dynamic_id = nil
                    end
                    table.insert(out.expired, { quest_id = qid, title = def.title })
                end
            end
        end
    end

    return out
end

--- 尝试触发一条限时动态委托（同屏最多 1 个）
---@param state table
---@param questId string
---@return boolean ok, string msg
function QuestManager.TryTriggerDynamicCommission(state, questId)
    local qStore = state.quests
    if qStore.active_dynamic_id ~= nil and qStore.states[qStore.active_dynamic_id] == "ACTIVE" then
        return false, "当前已有进行中的限时委托。"
    end
    local def = QuestManager.GetDef(questId)
    if not def or def.type ~= "dynamic" then
        return false, "无效的限时委托 ID。"
    end
    if state.year < (def.era_year or 2015) then
        return false, "尚未到达该委托解锁年代。"
    end
    if not prerequisitesMet(state, def) then
        return false, "前置主线尚未完成。"
    end
    local onCooldown, remainDays = QuestManager.IsDynamicOnCooldown(state, questId)
    if onCooldown then
        return false, string.format("该委托冷却中（剩余 %d 天）。", remainDays)
    end
    return QuestManager.StartQuest(state, questId)
end

--- 格式化任务奖励摘要文本（供 UI 日常面板展示）
---@param rewards table|nil
---@return string
local function formatDailyRewardText(rewards)
    if type(rewards) ~= "table" then
        return ""
    end
    local parts = {}
    if rewards.blueprint and rewards.blueprint > 0 then
        table.insert(parts, string.format("蓝图+%d", math.floor(rewards.blueprint)))
    end
    local repVal = rewards.rep or rewards.reputation
    if repVal and repVal > 0 then
        table.insert(parts, string.format("声望+%d", math.floor(repVal)))
    end
    if rewards.pmf and rewards.pmf > 0 then
        table.insert(parts, string.format("PMF+%d", math.floor(rewards.pmf)))
    end
    if #parts == 0 then
        return "声望+2"
    end
    return table.concat(parts, " · ")
end

--- M8：按天数幂等刷新每日 3 条日常任务（不覆盖当前主线追踪目标）
---@param state table
---@param day? integer
---@return string[] dailyIds
function QuestManager.ResetDailyQuests(state, day)
    if type(state) ~= "table" or type(state.quests) ~= "table" then
        return {}
    end
    local qStore = state.quests
    if type(qStore.states) ~= "table" then
        qStore.states = {}
    end
    if type(qStore.progress) ~= "table" then
        qStore.progress = {}
    end

    local curDay = math.max(1, math.floor(GameState.SafeNum(day or (state.world and state.world.day), 1)))
    if state.daily_quests_day == curDay and type(state.daily_quest_ids) == "table" and #state.daily_quest_ids > 0 then
        return state.daily_quest_ids
    end

    local poolDefs = QuestsData.daily_quests or {}
    -- 先清理旧日常状态
    for i = 1, #poolDefs do
        local qid = poolDefs[i].quest_id
        qStore.states[qid] = "LOCKED"
        qStore.progress[qid] = 0
        if type(qStore.sub_progress) == "table" then
            qStore.sub_progress[qid] = nil
        end
        if type(qStore.timers) == "table" then
            qStore.timers[qid] = nil
        end
    end

    -- 筛选当日可选模板
    local b = state.buildings or {}
    local su = state.startup or {}
    local officeReady = (b.office_rented == true) and (su.active == true) and (su.bankrupt_sealed ~= true)
    ---@type table[]
    local eligible = {}
    for i = 1, #poolDefs do
        local def = poolDefs[i]
        if (def.require_office ~= true) or officeReady then
            table.insert(eligible, def)
        end
    end

    -- 基于 curDay 与年份做确定性洗牌并抽取 3 条
    local n = #eligible
    local seed = curDay * 1103515245 + math.floor(GameState.SafeNum(state.year, 2015)) * 12345
    for i = n, 2, -1 do
        seed = (seed * 1103515245 + 12345) % 2147483648
        local j = (seed % i) + 1
        eligible[i], eligible[j] = eligible[j], eligible[i]
    end

    local pickCount = math.min(3, n)
    ---@type string[]
    local chosenIds = {}
    for i = 1, pickCount do
        local def = eligible[i]
        if def ~= nil then
            local qid = def.quest_id
            qStore.states[qid] = "ACTIVE"
            qStore.progress[qid] = 0
            table.insert(chosenIds, qid)
        end
    end

    state.daily_quests_day = curDay
    state.daily_quest_ids = chosenIds
    return chosenIds
end

--- M8：获取当日 3 条日常任务视图（供 UI 人生面板「日常」Tab 展示）
---@param state table
---@return { id: string, title: string, desc: string, progress: integer, target: integer, completed: boolean, reward_text: string }[]
function QuestManager.GetDailyQuests(state)
    local list = {}
    if type(state) ~= "table" or type(state.quests) ~= "table" then
        return list
    end
    local curDay = math.max(1, math.floor(GameState.SafeNum(state.world and state.world.day, 1)))
    if type(state.daily_quest_ids) ~= "table" or #state.daily_quest_ids == 0 then
        QuestManager.ResetDailyQuests(state, curDay)
    end
    local ids = state.daily_quest_ids or {}
    local qStore = state.quests
    for i = 1, #ids do
        local qid = ids[i]
        local def = QuestManager.GetDef(qid)
        if def then
            local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
            local cur = math.floor(GameState.SafeNum(qStore.progress and qStore.progress[qid], 0))
            local completed = (qStore.states and qStore.states[qid] == "COMPLETED")
            if completed then
                cur = target
            end
            table.insert(list, {
                id = qid,
                title = def.title,
                desc = def.short_hint,
                progress = math.min(cur, target),
                target = target,
                completed = completed,
                reward_text = formatDailyRewardText(def.rewards),
            })
        end
    end
    return list
end

--- M7：获取当前当年遗憾任务的分阶段进度视图（供 UI 概览与结局回顾展示）
---@param state table
---@return { id: string, title: string, stage_index: integer, stage_total: integer, stage_desc: string, completed: boolean, regret_points: integer }
function QuestManager.GetRegretProgress(state)
    local regretId = (type(state) == "table")
        and (state.regret_id or (state.profile and state.profile.regret and state.profile.regret.id))
        or "REGRET_01"
    local def = QuestManager.GetDef(regretId)
    local prog = (type(state) == "table" and def) and QuestManager.GetProgress(state, regretId) or nil
    local completed = (prog ~= nil and prog.state == "COMPLETED")
        or (type(state) == "table" and state.profile and state.profile.regret and state.profile.regret.fulfilled == true)
        or false

    local stageTotal = 1
    local stageIndex = completed and 1 or 1
    local stageDesc = (def and def.short_hint) or "跨年代弥补当年遗憾"

    if prog and type(prog.sub_objectives) == "table" and #prog.sub_objectives > 0 then
        stageTotal = #prog.sub_objectives
        local doneCount = 0
        local firstPendingDesc = nil
        for i = 1, stageTotal do
            local sub = prog.sub_objectives[i]
            if sub.done then
                doneCount = doneCount + 1
            elseif firstPendingDesc == nil then
                firstPendingDesc = sub.label
            end
        end
        if completed or doneCount >= stageTotal then
            stageIndex = stageTotal
            stageDesc = "已圆满弥补当年遗憾"
        else
            stageIndex = math.min(stageTotal, doneCount + 1)
            stageDesc = firstPendingDesc or stageDesc
        end
    elseif completed then
        stageDesc = "已圆满弥补当年遗憾"
    end

    local regPts = 0
    if type(state) == "table" then
        if state.stats and state.stats.regret_points ~= nil then
            regPts = math.floor(GameState.SafeNum(state.stats.regret_points, 0))
        elseif state.profile and state.profile.regret and state.profile.regret.regret_points ~= nil then
            regPts = math.floor(GameState.SafeNum(state.profile.regret.regret_points, 0))
        end
    end

    return {
        id = regretId,
        title = (def and def.title) or "当年遗憾",
        stage_index = stageIndex,
        stage_total = stageTotal,
        stage_desc = stageDesc,
        completed = completed == true,
        regret_points = math.max(0, regPts),
    }
end

--- L1：获取 NPC 高好感关系链支线清单（供 UI 人生面板羁绊区展示）
---@param state table
---@return { id: string, npc_id: string, title: string, status: string, req_relation: integer, cur_relation: integer, desc: string }[]
function QuestManager.GetNpcRelationQuests(state)
    local list = {}
    local npcs = (type(state) == "table" and state.family_state and state.family_state.npcs) or {}
    local statesMap = (type(state) == "table" and state.quests and state.quests.states) or {}
    local sides = QuestsData.side_quests or {}

    for i = 1, #sides do
        local def = sides[i] --[[@as table]]
        local minNpcRel = def.min_npc_relation --[[@as table|nil]]
        if def.is_relation_quest == true or minNpcRel ~= nil then
            local npcId = def.giver_npc or ""
            local reqRel = 50
            if type(minNpcRel) == "table" then
                if minNpcRel.npc_id ~= nil then
                    npcId = minNpcRel.npc_id
                    reqRel = math.floor(GameState.SafeNum(minNpcRel.value, 50))
                elseif type(minNpcRel[1]) == "table" then
                    npcId = minNpcRel[1].npc_id or npcId
                    reqRel = math.floor(GameState.SafeNum(minNpcRel[1].value, 50))
                end
            end
            local npc = (type(npcs) == "table") and npcs[npcId] or nil
            local curRel = math.floor(GameState.SafeNum(npc and npc.relation, 0) + 0.5)
            local rawSt = statesMap[def.quest_id] or "LOCKED"
            local status = rawSt
            if rawSt == "LOCKED" and type(state) == "table" and prerequisitesMet(state, def) then
                status = "AVAILABLE"
            end
            table.insert(list, {
                id = def.quest_id,
                npc_id = npcId,
                title = def.title,
                status = status,
                req_relation = reqRel,
                cur_relation = curRel,
                desc = def.short_hint,
            })
        end
    end
    return list
end

--- 跨年落定后无缝衔接对应年代的后续主线与时代支线（绝不出现“跨年后无主线可做”的断链，2015 经典线不受干扰）
---@param state table
---@param toYear? integer
---@return table result { activated: string[], unlocked_sides: string[], active_main_id: string|nil }
function QuestManager.ActivatePostEraMainQuest(state, toYear)
    local out = {
        activated = {},
        unlocked_sides = {},
        unlocked = {},
        completed = {},
        progressed = {},
        unlocked_props = {},
        active_main_id = nil,
    }
    if type(state) ~= "table" or type(state.quests) ~= "table" or type(state.quests.states) ~= "table" then
        return out
    end

    local qStore = state.quests
    local year = math.floor(GameState.SafeNum(toYear or state.year, 2015))
    if year >= 2035 then
        qStore.tracked_id = pickBestTrackedId(state)
        return out
    end

    -- 2012-2014 开局中段经过 2015 时保留 MQ_10 活跃直至跨入 2018
    if year < 2018 and qStore.states["MQ_10"] == "ACTIVE" then
        out.active_main_id = "MQ_10"
        qStore.tracked_id = pickBestTrackedId(state)
        return out
    end

    local targetMainId = nil
    local targetSideId = nil
    if year == 2011 then
        targetMainId = "MQ_ERA_2011"
    elseif year == 2015 then
        targetMainId = "MQ_ERA_2015"
    elseif year >= 2018 and year < 2020 then
        targetMainId = "MQ_02_01"
        targetSideId = "SQ_2018_LIVESTREAM"
    elseif year >= 2020 and year < 2023 then
        targetMainId = "MQ_03_01"
        targetSideId = "SQ_2020_SUPPLY_DISPATCH"
    elseif year >= 2023 and year < 2027 then
        targetMainId = "MQ_04_01"
        targetSideId = "SQ_2023_AI_DRILL"
    elseif year >= 2027 and year < 2030 then
        targetMainId = "MQ_ERA_2027"
    elseif year >= 2030 and year < 2035 then
        targetMainId = "MQ_05_01"
        targetSideId = "SQ_2030_OLD_FRIENDS"
    end

    -- 确保该年代配套支线处于可接或更进状态
    if targetSideId ~= nil and QuestManager.GetDef(targetSideId) ~= nil then
        local sSt = qStore.states[targetSideId]
        if sSt == nil or sSt == "LOCKED" then
            qStore.states[targetSideId] = "AVAILABLE"
            table.insert(out.unlocked_sides, targetSideId)
            table.insert(out.unlocked, targetSideId)
        end
    end

    -- 若当前已有同年代或更高年代活跃主线（例如 2015 经典线已通过 next_quests 正常激活），不重复激活
    local existingMain = QuestManager.GetActiveMainQuest(state)
    if existingMain ~= nil then
        local eYear = math.floor(GameState.SafeNum(existingMain.era_year, 2015))
        local sameEra = (eYear >= year)
            or (year >= 2018 and year < 2020 and existingMain.chapter == 2)
            or (year >= 2020 and year < 2023 and existingMain.chapter == 3)
            or (year >= 2023 and year < 2027 and existingMain.chapter == 4)
            or (year >= 2030 and year < 2035 and existingMain.chapter == 5)
        if sameEra then
            out.active_main_id = existingMain.quest_id
            qStore.tracked_id = pickBestTrackedId(state)
            return out
        end
    end

    if targetMainId ~= nil and QuestManager.GetDef(targetMainId) ~= nil then
        local mSt = qStore.states[targetMainId]
        if mSt ~= "ACTIVE" and mSt ~= "COMPLETED" then
            startQuestInternal(state, targetMainId, true)
            table.insert(out.activated, targetMainId)
            table.insert(out.unlocked, targetMainId)
        end
    end

    qStore.tracked_id = pickBestTrackedId(state)
    local curMain = QuestManager.GetActiveMainQuest(state)
    out.active_main_id = curMain and curMain.quest_id or nil
    return out
end

--- 获取分类任务日志（供任务抽屉展示）
---@param state table
---@return table { main: table[], dynamic: table[], daily: table[], side: table[], regret: table[] }
function QuestManager.GetQuestLog(state)
    local function collect(src)
        local arr = {}
        for i = 1, #src do
            local qid = src[i].quest_id
            local st = state.quests.states[qid] or "LOCKED"
            if st ~= "LOCKED" then
                table.insert(arr, QuestManager.GetProgress(state, qid))
            end
        end
        return arr
    end

    return {
        main = collect(QuestsData.main_quests),
        dynamic = collect(QuestsData.dynamic_quests),
        daily = collect(QuestsData.daily_quests or {}),
        side = collect(QuestsData.side_quests),
        regret = collect(QuestsData.regret_quests),
    }
end

return QuestManager
