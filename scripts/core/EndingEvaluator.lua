--- 6 维平行人生评估（财富/幸福/健康/家庭/成就/无憾）、8 种结局优先级判定、20 称号与小票结算数据生成
--- 抽离自原 EventEngine，完全适配 3D 实时状态并直接供 ui/RadarChart.lua 与 EndingReceiptModal.lua 复用
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")
local SaveManager = require("core.SaveManager")

---@class EndingEvaluator
local EndingEvaluator = {}

--- 判断是否真实经历了创业负债/查封并清偿债务后东山再起（主动无债清算或未融资不计入 comeback）
---@param state table
---@return boolean
local function hasRealComeback(state)
    local db = state and state.debt_and_buffs
    local su = state and state.startup
    if type(db) ~= "table" then
        return false
    end
    local hadRealDebt = GameState.SafeNum(db.debt_initial, 0.0) > 0.5
        and GameState.SafeNum(db.debt_paid, 0.0) > 0.5
    local debtCleared = (db.debt_cleared == true) and (GameState.SafeNum(db.personal_debt, 0.0) <= 1.0)
    local stoodBackUp = (type(su) ~= "table") or (su.bankrupt_sealed ~= true)
    return (db.was_bankrupt == true) and hadRealDebt and debtCleared and stoodBackUp
end

--- 检查开局选定的「当年遗憾」是否已弥补
---@param state table
---@param netWorth number
---@return boolean
function EndingEvaluator.CheckRegretFulfilled(state, netWorth)
    local r = state.profile and state.profile.regret
    if type(r) ~= "table" then
        return false
    end
    if r.fulfilled == true then
        return true
    end
    if state.quests and state.quests.states and state.quests.states[r.id] == "COMPLETED" then
        r.fulfilled = true
        return true
    end

    local ct = r.condition_type or "stall_master"
    local target = GameState.SafeNum(r.target_value, 1.0)
    local ok = false

    if ct == "stall_master" or ct == "biz_level" then
        -- M7：不再被第 1 章主线 MQ_07/MQ_09 自动满足，需升级至 Lv3 门店或累计服务 80 份
        local reqLv = math.max(3, math.floor(target))
        ok = (state.buildings.stall_level >= reqLv) or (GameState.SafeNum(state.stall and state.stall.total_served, 0) >= 80)
    elseif ct == "startup_partner" then
        -- M7：需原型跑通且达成 PMF 拐点(>=75) 或转型 OPC 或周子杰挚友(>=85)
        local zhou = state.family_state and state.family_state.npcs and state.family_state.npcs.zhou_zijie
        local zhouRel = zhou and GameState.SafeNum(zhou.relation, 0.0) or 0.0
        ok = state.buildings.office_rented and state.buildings.office_prototype_done
            and (GameState.SafeNum(state.startup and state.startup.pmf, 0.0) >= 75.0
                or (state.startup and state.startup.pivoted_to_opc == true)
                or zhouRel >= 85.0)
    elseif ct == "npc_su_nian" then
        local sn = state.family_state.npcs.su_nian
        ok = (sn ~= nil and sn.relation >= target)
    elseif ct == "comeback_clear" then
        -- M7：必须真实经历破产负债清偿并东山再起（不再被第 1 章主线自动满足）
        ok = hasRealComeback(state)
    elseif ct == "npc_lin_mo" then
        ok = (state.stats.linmo_served >= target) or (state.family_state.npcs.lin_mo and state.family_state.npcs.lin_mo.relation >= 70.0)
    elseif ct == "owned_houses" then
        ok = state.finance.has_house == true
    elseif ct == "net_worth" then
        ok = (netWorth >= target) and (state.debt_and_buffs.personal_debt <= 1.0)
    else
        ok = (state.buildings.stall_level >= 3)
    end

    r.fulfilled = (ok == true)
    return ok == true
end

--- 评估可解锁称号列表
---@param state table
---@param scores table
---@param netWorth number
---@return table[]
function EndingEvaluator.EvaluateTitles(state, scores, netWorth)
    local npcsData = GameState.GetNpcsData()
    local byId = (npcsData and type(npcsData.titles_by_id) == "table") and npcsData.titles_by_id or {}
    local earned = {}

    local function addIf(cond, tid, fallbackName)
        if cond then
            local def = byId[tid]
            table.insert(earned, {
                id = tid,
                name = (def and def.name) or fallbackName,
                desc = (def and def.desc) or "",
            })
        end
    end

    local npcs = state.family_state.npcs or {}
    local linMoRel = npcs.lin_mo and npcs.lin_mo.relation or 0.0
    local zhouRel = npcs.zhou_zijie and npcs.zhou_zijie.relation or 0.0
    local chenRel = npcs.chen_xiaoman and npcs.chen_xiaoman.relation or 0.0
    local suRel = npcs.su_nian and npcs.su_nian.relation or 0.0

    addIf(hasRealComeback(state) and scores.wealth >= 60, "comeback_king", "跌倒过的人")
    addIf(state.debt_and_buffs.buff_demotion_strike == true or (state.debt_and_buffs.was_bankrupt == true and GameState.SafeNum(state.debt_and_buffs.debt_initial, 0.0) > 0.5), "take_off_gown", "脱下长衫")
    addIf(state.startup.pivoted_to_opc == true, "opc_pioneer", "一人成军")
    addIf(state.buildings.stall_level >= 2 and state.stall.unlocked_skus["sku_secret"] == true, "sauce_master", "一勺酱打天下")
    addIf(scores.wealth >= 85, "era_surfer", "时代弄潮儿")
    addIf(linMoRel >= 60 or state.stats.linmo_served >= 5, "midnight_diner", "深夜食堂")
    addIf(state.stall.total_served >= 20, "ten_year_shop", "十年一店")
    addIf(zhouRel >= 65 and chenRel >= 55, "loyal_partner", "同舟共济")
    addIf((not state.debt_and_buffs.was_bankrupt) and state.startup.vc_round == "none" and netWorth >= 1000000, "self_made", "自力更生")
    addIf(state.startup.vc_round == "series_a", "capital_rider", "资本博弈手")
    addIf(suRel >= 70, "long_term_love", "雨夜撑伞人")
    addIf(scores.health >= 85, "health_champ", "跑完全马的同龄人")
    addIf(state.skills.courage >= 50, "brave_leap", "孤勇者")
    addIf(#earned == 0 or state.quests.completed_count >= 5, "ordinary_hero", "烟火普通人")

    return earned
end

--- 评估当前/终局 6 维得分、评级、8 种结局与平行人生小票
---@param state table
---@param opts? { force_overwork?: boolean, skip_save_meta?: boolean, mark_finished?: boolean }
---@return table endingResult
function EndingEvaluator.Evaluate(state, opts)
    opts = opts or {}
    local netWorth = GameState.GetNetWorth(state)
    local avgSalary = GameState.GetLocalAvgSalary(state)

    for i = 1, #state.profile.wishes do
        local w = state.profile.wishes[i]
        if w.id == "wish_house" and state.finance.has_house then
            w.done = true
        elseif w.id == "wish_business" and (state.buildings.stall_level >= 2 or state.buildings.office_prototype_done) then
            w.done = true
        elseif w.id == "wish_health_family" and (state.resources.health >= 70.0 and state.family_state.parents_rel >= 70.0) then
            w.done = true
        end
    end

    local wishesDone = 0
    local wishesUndone = 0
    for i = 1, #state.profile.wishes do
        if state.profile.wishes[i].done then
            wishesDone = wishesDone + 1
        else
            wishesUndone = wishesUndone + 1
        end
    end

    local regretFulfilled = EndingEvaluator.CheckRegretFulfilled(state, netWorth)

    -- 1. 6 维归一化得分 (0..100)
    local salaryRatio = math.max(0.0, netWorth / math.max(20000.0, avgSalary))
    local wealthScore = GameState.Clamp(100.0 * (math.log(1.0 + salaryRatio * 4.0, 10) / math.log(201.0, 10)), 0.0, 100.0)

    local avgMood = (state.stats.mood_weight_total > 0.0)
        and (state.stats.mood_weighted_sum / state.stats.mood_weight_total)
        or state.resources.mood
    local happinessScore = GameState.Clamp(avgMood + wishesDone * 5.0, 0.0, 100.0)

    local avgHealth = (state.stats.health_samples > 0)
        and (state.stats.health_sum / state.stats.health_samples)
        or state.resources.health
    local healthScore = GameState.Clamp(state.resources.health * 0.6 + avgHealth * 0.4 - state.stats.overdraft_days * 1.5, 0.0, 100.0)

    local parentsRel = state.family_state.parents_rel
    local suRel = (state.family_state.npcs.su_nian and state.family_state.npcs.su_nian.relation) or 50.0
    local familyScore = GameState.Clamp(parentsRel * 0.5 + suRel * 0.5, 0.0, 100.0)

    local milestoneCount = 0
    for _ in pairs(state.stats.milestones) do
        milestoneCount = milestoneCount + 1
    end
    local scaleRatio = state.route.max_scale_ratio
    if state.buildings.stall_level >= 2 then scaleRatio = math.max(scaleRatio, 0.55) end
    if state.buildings.office_prototype_done then scaleRatio = math.max(scaleRatio, 0.72) end
    if state.startup.pivoted_to_opc then scaleRatio = math.max(scaleRatio, 0.90) end
    local achievementScore = GameState.Clamp(scaleRatio * 68.0 + milestoneCount * 4.0 + state.resources.reputation * 0.25, 0.0, 100.0)

    local regretPoints = GameState.Clamp(state.stats.regret_points + wishesUndone * 6.0 + (regretFulfilled and 0.0 or 12.0), 0.0, 100.0)
    local regretFreeScore = GameState.Clamp(100.0 - regretPoints, 0.0, 100.0)

    local scores = {
        wealth = math.floor(wealthScore + 0.5),
        happiness = math.floor(happinessScore + 0.5),
        health = math.floor(healthScore + 0.5),
        family = math.floor(familyScore + 0.5),
        achievement = math.floor(achievementScore + 0.5),
        regret = math.floor(regretPoints + 0.5),
        regret_free = math.floor(regretFreeScore + 0.5),
    }

    -- 2. 按人生观权重算总分与 S-D 评级
    local lv = GameState.GetLifeViewWeights(state.profile.life_view)
    local weighted = scores.wealth * lv.wealth
        + scores.happiness * lv.happiness
        + scores.health * lv.health
        + scores.family * lv.family
        + scores.achievement * lv.achievement
    local rawTotal = weighted - scores.regret * 0.25 + wishesDone * 4.0 + (regretFulfilled and 10.0 or 0.0)
    local totalScore = math.floor(GameState.Clamp(rawTotal, 0.0, 100.0) + 0.5)

    local grade = "D"
    if totalScore >= 85 then
        grade = "S"
    elseif totalScore >= 70 then
        grade = "A"
    elseif totalScore >= 55 then
        grade = "B"
    elseif totalScore >= 40 then
        grade = "C"
    end

    -- 3. 8 种结局严格优先级判定（L2：health<=15 或住院≥2次可达 overwork；亲情/返乡可达 hometown）
    local endingId = "ordinary"
    local isOverwork = (opts.force_overwork == true)
        or (state.stats.hospital_count >= 2)
        or (GameState.SafeNum(state.resources and state.resources.health, 80.0) <= 15.0)
    local isComeback = hasRealComeback(state) and (scores.wealth >= 60)
    local isLonelyPeak = (scores.wealth >= 80 or scores.achievement >= 80) and (scores.happiness <= 30 or scores.family <= 30)
    local isFame = (scores.achievement >= 85) and (state.resources.reputation >= 70.0)
    local isWealthy = (scores.wealth >= 90)
    local isHometown = ((state.profile.city == "county") or state.stats.returned_hometown or (parentsRel >= 85.0)) and (scores.family >= 70)
    local isSimpleJoy = (scores.happiness >= 75) and (scores.family >= 70) and (scores.wealth >= 40)

    if isOverwork then
        endingId = "overwork"
    elseif isComeback then
        endingId = "comeback"
    elseif isLonelyPeak then
        endingId = "lonely_peak"
    elseif isFame then
        endingId = "fame"
    elseif isWealthy then
        endingId = "wealthy"
    elseif isHometown then
        endingId = "hometown"
    elseif isSimpleJoy then
        endingId = "simple_joy"
    else
        endingId = "ordinary"
    end

    local npcsData = GameState.GetNpcsData()
    local endingDef = (npcsData and type(npcsData.endings_by_id) == "table") and npcsData.endings_by_id[endingId] or nil
    local endingTypeName = (endingDef and endingDef.type_name) or "平凡人生"
    local endingTitle = (endingDef and endingDef.title) or "普通人"
    local endingSummary = (endingDef and endingDef.summary) or "风雨起落间，你亲手走出了属于自己的街区与人生。"
    local epilogueLine = (endingDef and endingDef.epilogue_line) or "走出夜市回望灯火，这一世每一步都算数。"

    -- 4. 叠加印章标签
    local stampsDef = (npcsData and type(npcsData.overlay_stamps) == "table") and npcsData.overlay_stamps or {}
    local overlayStamps = {}
    if regretFulfilled then
        table.insert(overlayStamps, stampsDef.fulfilled or { id = "fulfilled", stamp = "已弥补", title = "平行合影", color = "#EF4444", text = "这一次，你走了当年没敢走的那条路。" })
    end
    for _, npc in pairs(state.family_state.npcs) do
        if npc.relation >= 75.0 then
            table.insert(overlayStamps, stampsDef.butterfly or { id = "butterfly", stamp = "蝴蝶", title = "改写他人命运", color = "#FFD93D", text = "你伸出过一次手，老友的轨迹也从此改变。" })
            break
        end
    end

    local earnedTitles = EndingEvaluator.EvaluateTitles(state, scores, netWorth)
    local primaryTitle = (#earnedTitles > 0) and earnedTitles[1].name or "烟火普通人"
    local routeLabel = (state.buildings.stall_level >= 1 and state.buildings.office_rented)
        and "夜市摆摊 x 创业双核"
        or (state.buildings.office_rented and "孵化楼创业" or "烟火夜市摆摊")

    local tpl = (npcsData and type(npcsData.receipt_template) == "table") and npcsData.receipt_template or {}

    local baseShards = math.max(5, math.floor(totalScore / 10) + (regretFulfilled and 5 or 0))
    local result = {
        ending_id = endingId,
        ending_type = endingTypeName,
        ending_title = endingTitle,
        badge_color = (endingDef and endingDef.badge_color) or "#3B82F6",
        mood_tag = (endingDef and endingDef.mood_tag) or "回望",
        summary = endingSummary,
        epilogue = epilogueLine,
        grade = grade,
        total_score = totalScore,
        life_view = lv.id,
        life_view_name = lv.name,
        year = state.year,
        net_worth = math.floor(netWorth + 0.5),
        net_worth_text = GameState.FormatMoney(netWorth),
        owned_houses = math.floor(GameState.SafeNum(state.life_ext and state.life_ext.owned_houses, (state.finance and state.finance.has_house) and 1 or 0)),
        house_net_worth = (state.finance and state.finance.has_house)
            and math.floor(math.max(0.0, GameState.SafeNum(state.finance.house_value, 0.0) - GameState.SafeNum(state.finance.house_loan, 0.0)) + 0.5)
            or 0,
        route_label = routeLabel,
        scores = scores,
        radar_labels = tpl.radar_labels or { "财富", "幸福", "健康", "家庭", "成就", "无憾" },
        regret_title = state.profile.regret and state.profile.regret.title or "",
        regret_fulfilled = regretFulfilled,
        regret_points = math.floor(GameState.SafeNum(state.stats.regret_points, 0.0) + 0.5),
        regret_review = regretFulfilled
            and string.format("当年遗憾「%s」已圆满弥补（累计遗憾值 %d）。", state.profile.regret and state.profile.regret.title or "", math.floor(GameState.SafeNum(state.stats.regret_points, 0.0) + 0.5))
            or string.format("当年遗憾「%s」暂未完全圆梦（累计遗憾值 %d）。", state.profile.regret and state.profile.regret.title or "", math.floor(GameState.SafeNum(state.stats.regret_points, 0.0) + 0.5)),
        regret_note = regretFulfilled
            and (state.profile.regret and state.profile.regret.fulfilled_text or "这一次，你弥补了当年的遗憾。")
            or (state.profile.regret and state.profile.regret.unfulfilled_text or "这一世走了另一条路，同样算数。"),
        real_you_label = state.profile.real_you and state.profile.real_you.label or "按部就班的现实轨迹",
        this_life_summary = string.format(
            "截至 %d 年，你走出了【%s】，净资产 %s，评级 %s（%d分），称号「%s」。",
            math.floor(state.year),
            routeLabel,
            GameState.FormatMoney(netWorth),
            grade,
            totalScore,
            primaryTitle
        ),
        overlay_stamps = overlayStamps,
        titles = earnedTitles,
        primary_title = primaryTitle,
        closing_main = tpl.unified_closing_main or "人生没有标准答案，走过的路都算数。",
        closing_sub = tpl.unified_closing_sub or "现在是 2026 年。真实的你，还有很多个「那一年」。",
        key_timeline = {},
        base_memory_shards = baseShards,
        memory_shards_gained = baseShards,
    }

    local tl = state.stats.timeline
    local step = math.max(1, math.floor(#tl / 6))
    for i = 1, #tl, step do
        table.insert(result.key_timeline, tl[i])
        if #result.key_timeline >= 6 then
            break
        end
    end

    if opts.mark_finished == true then
        state.finished = true
        state.ending_result = result
    end

    if not (opts.skip_save_meta or opts.skipMeta) then
        local meta, gained = SaveManager.RecordRunSummary(result)
        result.memory_shards_gained = gained
        result.total_memory_shards = meta.memory_shards
        result.history_count = #meta.history
        SaveManager.SyncSummaryToCloud(result, meta)
        local okAch, newlyUnlocked = pcall(function()
            local AchievementBridge = require("core.AchievementBridge")
            return AchievementBridge.CheckEndingAchievements(state, result, opts)
        end)
        if okAch and type(newlyUnlocked) == "table" then
            result.newly_unlocked_achievements = newlyUnlocked
        end
    end

    return result
end

-- 兼容旧别名
EndingEvaluator.EvaluateEnding = EndingEvaluator.Evaluate

return EndingEvaluator
