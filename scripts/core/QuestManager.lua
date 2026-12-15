--- 四层任务状态机（主线链 MQ_01-MQ_10 / 探索支线 SQ_01-SQ_04 / 限时突发委托 DQ_* / 当年遗憾 REGRET_*）
--- 支持复合 sub_objectives 自动进度与动态导航点、限时倒计时超时兜底（绝不卡主线）、统一 Notify 接口
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")
local QuestsData = require("data.quests_m0_3d")

---@class QuestManager
local QuestManager = {}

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

---@param state table
---@param def table
---@return boolean
local function prerequisitesMet(state, def)
    if type(def.prerequisites) ~= "table" or #def.prerequisites == 0 then
        return true
    end
    for i = 1, #def.prerequisites do
        if state.quests.states[def.prerequisites[i]] ~= "COMPLETED" then
            return false
        end
    end
    return true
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
    if targetId == "*" then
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

--- 初始化新局全部任务状态（激活 MQ_01 与玩家选定的当年遗憾）
---@param state table
---@return table|nil initialTrackedQuest
function QuestManager.Init(state)
    local qStore = state.quests
    qStore.states = {}
    qStore.progress = {}
    qStore.sub_progress = {}
    qStore.timers = {}
    qStore.flags = {}
    qStore.active_dynamic_id = nil
    qStore.completed_count = 0
    qStore.chapter = 1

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

    -- 激活第一章第一步 MQ_01 并设为默认追踪
    QuestManager.StartQuest(state, "MQ_01")
    qStore.tracked_id = "MQ_01"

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
            end
            table.insert(subViews, {
                index = i,
                id = sub.id,
                objective_type = sub.objective_type,
                target_id = sub.target_id,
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
        type = def.type,
        is_mainline = def.is_mainline == true,
        chapter = def.chapter,
        era_year = def.era_year,
        title = def.title,
        short_hint = activeSubHint or def.short_hint,
        full_hint = def.short_hint,
        objective_type = def.objective_type,
        target_id = def.target_id,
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
            if def.target_id == npcId then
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
                    if sCur < (sub.target_count or 1) and (sub.target_id == npcId or (npcId == "zhou_zijie" and sub.target_id == "office_bug_zhou")) then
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

    local appliedRewards = {}
    if not opts.skip_rewards and type(def.rewards) == "table" then
        appliedRewards = GameState.ApplyEffects(state, def.rewards)
    end

    local unlockedProps = GameState.UnlockProp(state, def.unlock_3d_prop)
    if qid == "SQ_01" then
        state.stall.has_red_flag = true
    elseif qid == "SQ_04" then
        GameState.SetFlag(state, "hired_xiaoman", true)
        if state.startup then
            state.startup.team_size = math.max(math.floor(GameState.SafeNum(state.startup.team_size, 1)), 3)
        end
    elseif def.type == "regret" and state.profile.regret and state.profile.regret.id == qid then
        state.profile.regret.fulfilled = true
        GameState.AddMilestone(state, "regret_fulfilled_" .. qid, "弥补当年遗憾：" .. def.title)
    end

    if def.is_mainline then
        GameState.AddTimeline(state, string.format("完成主线【%s】。", def.title), "quest")
    end

    -- 自动解锁并推进后续任务
    local unlockedNext = {}
    if type(def.next_quests) == "table" then
        for i = 1, #def.next_quests do
            local nextId = def.next_quests[i]
            local nextDef = QuestManager.GetDef(nextId)
            if nextDef and qStore.states[nextId] == "LOCKED" and prerequisitesMet(state, nextDef) then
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

    -- 刷新追踪目标
    qStore.tracked_id = pickBestTrackedId(state)

    return {
        quest_id = qid,
        title = def.title,
        is_fallback = opts.is_fallback == true,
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
    local b = state.buildings or {}
    local su = state.startup or {}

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

        -- MQ_04: 若摊位已 >= Lv1，自动完结
        if qStore.states["MQ_04"] == "ACTIVE" and GameState.SafeNum(b.stall_level, 0) >= 1 then
            local def = QuestManager.GetDef("MQ_04")
            if def then
                local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
                qStore.progress["MQ_04"] = target
                table.insert(out.progressed, { quest_id = "MQ_04", progress = target, target = target })
                recordCompleted(def)
                passChanged = true
            end
        end

        -- MQ_07: 若已升 Lv2 / 已雇兼职帮工，自动补完对应子目标
        if qStore.states["MQ_07"] == "ACTIVE" then
            local def = QuestManager.GetDef("MQ_07")
            if def and type(def.sub_objectives) == "table" and #def.sub_objectives >= 2 then
                local subProg = ensureSubProg("MQ_07", def)
                local subChanged = false
                local t1 = math.max(1, math.floor(GameState.SafeNum(def.sub_objectives[1].target_count, 1)))
                local t2 = math.max(1, math.floor(GameState.SafeNum(def.sub_objectives[2].target_count, 1)))
                local c1 = math.floor(GameState.SafeNum(subProg[1], 0))
                local c2 = math.floor(GameState.SafeNum(subProg[2], 0))
                if GameState.SafeNum(b.stall_level, 0) >= 2 and c1 < t1 then
                    c1 = t1
                    subProg[1] = c1
                    subChanged = true
                end
                if b.has_parttime_helper == true and c2 < t2 then
                    c2 = t2
                    subProg[2] = c2
                    subChanged = true
                end
                if subChanged then
                    local totalDone = math.min(c1, t1) + math.min(c2, t2)
                    qStore.progress["MQ_07"] = totalDone
                    anyChanged = true
                    out.changed = true
                    passChanged = true
                    table.insert(out.progressed, { quest_id = "MQ_07", progress = totalDone })
                    if c1 >= t1 and c2 >= t2 then
                        recordCompleted(def)
                    end
                end
            end
        end

        -- MQ_08: 若已与周子杰签完纸巾 BP，自动完结
        if qStore.states["MQ_08"] == "ACTIVE" and su.bp_signed == true then
            local def = QuestManager.GetDef("MQ_08")
            if def then
                local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
                qStore.progress["MQ_08"] = target
                table.insert(out.progressed, { quest_id = "MQ_08", progress = target, target = target })
                recordCompleted(def)
                passChanged = true
            end
        end

        -- MQ_09: 若已租孵化楼 101 / 已跑通原型 v0.1，自动补完对应子目标
        if qStore.states["MQ_09"] == "ACTIVE" then
            local def = QuestManager.GetDef("MQ_09")
            if def and type(def.sub_objectives) == "table" and #def.sub_objectives >= 2 then
                local subProg = ensureSubProg("MQ_09", def)
                local subChanged = false
                local t1 = math.max(1, math.floor(GameState.SafeNum(def.sub_objectives[1].target_count, 1)))
                local t2 = math.max(1, math.floor(GameState.SafeNum(def.sub_objectives[2].target_count, 1)))
                local c1 = math.floor(GameState.SafeNum(subProg[1], 0))
                local c2 = math.floor(GameState.SafeNum(subProg[2], 0))
                if b.office_rented == true and c1 < t1 then
                    c1 = t1
                    subProg[1] = c1
                    subChanged = true
                end
                if b.office_prototype_done == true and c2 < t2 then
                    c2 = t2
                    subProg[2] = c2
                    subChanged = true
                end
                if subChanged then
                    local totalDone = math.min(c1, t1) + math.min(c2, t2)
                    qStore.progress["MQ_09"] = totalDone
                    anyChanged = true
                    out.changed = true
                    passChanged = true
                    table.insert(out.progressed, { quest_id = "MQ_09", progress = totalDone })
                    if c1 >= t1 and c2 >= t2 then
                        recordCompleted(def)
                    end
                end
            end
        end

        -- MQ_04_01: 若已转型 2023 AI 一人公司 (OPC) 或建成槽 4 AI 终端，自动完结
        if qStore.states["MQ_04_01"] == "ACTIVE" and ((su.pivoted_to_opc == true) or (type(b.office_slots) == "table" and b.office_slots[4] == true)) then
            local def = QuestManager.GetDef("MQ_04_01")
            if def then
                local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
                qStore.progress["MQ_04_01"] = target
                table.insert(out.progressed, { quest_id = "MQ_04_01", progress = target, target = target })
                recordCompleted(def)
                passChanged = true
            end
        end

        -- REGRET_04: 若已达成逆袭考验（度过 MQ_06 + Lv2 摊 + 孵化楼原型，或清债翻身），自动补齐
        if qStore.states["REGRET_04"] == "ACTIVE" then
            local resilienceMet = (qStore.states["MQ_06"] == "COMPLETED"
                and GameState.SafeNum(b.stall_level, 0) >= 2
                and b.office_rented == true
                and b.office_prototype_done == true)
                or (state.debt_and_buffs ~= nil
                    and state.debt_and_buffs.was_bankrupt == true
                    and GameState.SafeNum(state.debt_and_buffs.personal_debt, 0.0) <= 1.0)
            if resilienceMet then
                local def = QuestManager.GetDef("REGRET_04")
                if def then
                    local target = math.max(1, math.floor(GameState.SafeNum(def.target_count, 1)))
                    qStore.progress["REGRET_04"] = target
                    table.insert(out.progressed, { quest_id = "REGRET_04", progress = target, target = target })
                    recordCompleted(def)
                    passChanged = true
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
            local sdef = QuestsData.side_quests[i]
            if qStore.states[sdef.quest_id] == "AVAILABLE" and sdef.giver_npc == targetId then
                QuestManager.StartQuest(state, sdef.quest_id)
                table.insert(out.accepted_sides, sdef.quest_id)
                acceptedSet[sdef.quest_id] = true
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
    return QuestManager.StartQuest(state, questId)
end

--- 获取分类任务日志（供任务抽屉展示）
---@param state table
---@return table { main: table[], dynamic: table[], side: table[], regret: table[] }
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
        side = collect(QuestsData.side_quests),
        regret = collect(QuestsData.regret_quests),
    }
end

return QuestManager
