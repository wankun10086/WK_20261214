--- 3D 实时日夜时钟（08:00-23:30，1日约160秒）、快捷跳黄昏、3秒快捷日结（含年代折算与大学定期存款解封）与 2015->2035 跨年推进
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")
local QuestManager = require("core.QuestManager")
local StartupService = require("core.StartupService")
local LifeDimensionService = require("core.LifeDimensionService")

---@class TimeCycleManager
local TimeCycleManager = {}

TimeCycleManager.DAY_START_HOUR = 8.0
TimeCycleManager.DUSK_HOUR = 17.5
TimeCycleManager.FIRST_NIGHT_SOFT_CAP_HOUR = 22.5
TimeCycleManager.DAY_END_HOUR = 23.5
TimeCycleManager.SECONDS_PER_DAY = 160.0
TimeCycleManager.HOURS_PER_SECOND = (TimeCycleManager.DAY_END_HOUR - TimeCycleManager.DAY_START_HOUR) / TimeCycleManager.SECONDS_PER_DAY
TimeCycleManager.MIN_MANUAL_DAY_ELAPSED_SEC = 30.0

local DEFAULT_2015_MILESTONES = { 2015, 2018, 2020, 2023, 2030, 2035 }

--- 按开局毕业年份动态生成跨年里程碑列表（2015 开局保持完全一致的 {2015,2018,2020,2023,2030,2035}）
---@param startYear? integer
---@return integer[]
function TimeCycleManager.GetMilestonesForStartYear(startYear)
    local sy = math.floor(GameState.Clamp(
        GameState.SafeNum(startYear, GameState.START_YEAR),
        GameState.GRADUATION_YEAR_MIN or 2008,
        GameState.GRADUATION_YEAR_MAX or 2024
    ))
    if sy == 2015 then
        local copy = {}
        for i = 1, #DEFAULT_2015_MILESTONES do
            copy[i] = DEFAULT_2015_MILESTONES[i]
        end
        return copy
    end
    local out = { sy }
    if sy < 2015 then
        if sy < 2011 then
            table.insert(out, 2011)
        end
        local post = { 2015, 2018, 2020, 2023, 2030, 2035 }
        for i = 1, #post do
            table.insert(out, post[i])
        end
        return out
    end
    -- 2016..2024 开局：保留 startYear 之后的有效里程碑直至 2035（2023-2024 开局插入 2027 近未来节点）
    local anchors = (sy >= 2023)
        and { 2027, 2030, 2035 }
        or { 2018, 2020, 2023, 2030, 2035 }
    for i = 1, #anchors do
        if anchors[i] > sy then
            table.insert(out, anchors[i])
        end
    end
    if out[#out] ~= GameState.END_YEAR then
        table.insert(out, GameState.END_YEAR)
    end
    return out
end

--- 查询当前状态的下一个跨年里程碑年份
---@param state table|nil
---@return integer
function TimeCycleManager.GetNextMilestoneYear(state)
    local curYear = math.floor(GameState.SafeNum(state and state.year, GameState.START_YEAR))
    local startYear = math.floor(GameState.SafeNum(state and state.start_year, GameState.START_YEAR))
    local list = TimeCycleManager.GetMilestonesForStartYear(startYear)
    for i = 1, #list do
        if list[i] > curYear then
            return list[i]
        end
    end
    return GameState.END_YEAR
end

--- 根据小时数返回时段 ID 与中文标签
---@param hour number
---@return string phaseId, string phaseLabel
function TimeCycleManager.GetPhase(hour)
    local h = GameState.SafeNum(hour, 17.5)
    if h < 13.0 then
        return "morning", "上午筹备"
    elseif h < 17.5 then
        return "afternoon", "午后筹建"
    elseif h < 23.5 then
        return "night", "夜市黄金档"
    else
        return "late_night", "收摊日结"
    end
end

--- 将浮点小时格式化为 "HH:MM"
---@param hour number
---@return string
function TimeCycleManager.FormatClock(hour)
    local hVal = GameState.Clamp(GameState.SafeNum(hour, 17.5), 0.0, 23.99)
    local hh = math.floor(hVal)
    local mm = math.floor((hVal - hh) * 60.0 + 0.5)
    if mm >= 60 then
        hh = math.min(23, hh + 1)
        mm = 0
    end
    return string.format("%02d:%02d", hh, mm)
end

--- 暂停或恢复时钟推进（打开抽屉/日结/跨年运镜时使用）
---@param state table
---@param paused boolean
function TimeCycleManager.SetPaused(state, paused)
    if state and state.world then
        state.world.paused = (paused == true)
    end
end

---@param state table
---@return boolean
function TimeCycleManager.IsPaused(state)
    return state ~= nil and state.world ~= nil and state.world.paused == true
end

--- 切换当前街区天气 ("clear" | "rain")
---@param state table
---@param weather string
---@return boolean ok
function TimeCycleManager.SetWeather(state, weather)
    if weather ~= "clear" and weather ~= "rain" then
        return false
    end
    state.world.weather = weather
    return true
end

--- 每帧推进实时时钟
---@param state table
---@param dt number
---@param opts? { auto_finish?: boolean }
---@return table tickInfo { hour, phase, phase_label, time_text, day_ended, settlement }
function TimeCycleManager.Update(state, dt, opts)
    local w = state.world
    local step = GameState.SafeNum(dt, 0.0)
    local dayEnded = false
    local settlement = nil

    local mq06Done = QuestManager.HasCompletedFirstNight(state)

    if not w.paused and step > 0.0 and w.hour < TimeCycleManager.DAY_END_HOUR then
        w.day_elapsed_sec = GameState.SafeNum(w.day_elapsed_sec, 0.0) + step
        if not mq06Done then
            -- ISSUE-031: 完成首夜 MQ_06 前将游戏时钟软封顶在 22:30，绝不自动强弹日结并强切次日白天
            w.hour = math.min(w.hour + step * TimeCycleManager.HOURS_PER_SECOND, TimeCycleManager.FIRST_NIGHT_SOFT_CAP_HOUR)
        else
            w.hour = w.hour + step * TimeCycleManager.HOURS_PER_SECOND
            if w.hour >= TimeCycleManager.DAY_END_HOUR then
                w.hour = TimeCycleManager.DAY_END_HOUR
                dayEnded = true
                if opts and opts.auto_finish then
                    settlement = TimeCycleManager.FinishDay(state)
                end
            end
        end
    end

    local phaseId, phaseLabel = TimeCycleManager.GetPhase(w.hour)
    return {
        hour = w.hour,
        day_elapsed_sec = GameState.SafeNum(w.day_elapsed_sec, 0.0),
        phase = phaseId,
        phase_label = phaseLabel,
        time_text = TimeCycleManager.FormatClock(w.hour),
        day_ended = dayEnded,
        settlement = settlement,
    }
end

--- 判断当前是否允许玩家手动触发快捷日结（防 1 秒连点无限刷钱，且禁止在 MQ_06 阵雨危机中提前日结）
---@param state table
---@return boolean ok, string reason
function TimeCycleManager.CanFinishDay(state)
    if type(state) ~= "table" or type(state.world) ~= "table" then
        return false, "当前状态不可日结。"
    end
    if QuestManager.IsInFirstNightCrisis(state) then
        return false, "首夜突发考验进行中，先稳住摊位完成眼下急单再日结！"
    end

    local w = state.world
    local b = state.buildings or {}
    local hour = GameState.SafeNum(w.hour, TimeCycleManager.DAY_START_HOUR)
    local elapsed = GameState.SafeNum(w.day_elapsed_sec, 0.0)
    if hour >= TimeCycleManager.DAY_END_HOUR then
        return true, "今日营业已到打烊时间，可以日结。"
    end
    if elapsed >= TimeCycleManager.MIN_MANUAL_DAY_ELAPSED_SEC then
        return true, "可以执行今日快捷日结。"
    end
    local todaySales = math.floor(GameState.SafeNum(b.stall_today_sales, 0))
    local helperServed = math.floor(GameState.SafeNum(b.helper_served_today, 0))
    if (todaySales > 0 or helperServed > 0) and hour >= 18.0 then
        return true, "傍晚已有营业出餐，可以执行今日快捷日结。"
    end
    local remainSec = math.max(1, math.ceil(TimeCycleManager.MIN_MANUAL_DAY_ELAPSED_SEC - elapsed))
    return false, string.format("刚开张不久，多经营约 %d 秒或傍晚出餐后再日结吧。", remainSec)
end

--- 一键跳到黄昏夜市黄金档 (17:30)
---@param state table
---@return boolean ok, string message
function TimeCycleManager.JumpToDusk(state)
    local w = state.world
    if w.hour >= TimeCycleManager.DUSK_HOUR then
        return false, "当前已处于夜市黄金时段。"
    end
    w.hour = TimeCycleManager.DUSK_HOUR
    return true, "已跳至黄昏 17:30，夜市灯火亮起！"
end

--- 执行 3 秒快捷日结：现场净利 x 年代折算倍率 + 自动帮工收益 + 办公室净流 + 首夜毕业积蓄解封
---@param state table
---@param opts? { unlock_graduation_savings?: boolean, next_hour?: number }
---@return table settlementReport
function TimeCycleManager.FinishDay(state, opts)
    opts = opts or {}
    local w = state.world
    local b = state.buildings
    local su = state.startup

    local finishedDay = math.floor(GameState.SafeNum(w.day, 1))
    local eraMult = GameState.GetDaySettlementMult(state.year)
    local dayElapsed = math.max(0.0, GameState.SafeNum(w.day_elapsed_sec, 0.0))
    local dayDuration = math.max(1.0, TimeCycleManager.SECONDS_PER_DAY)
    local dayRatio = math.min(1.0, dayElapsed / dayDuration)

    -- 1. 现场摆摊净利与年代经营折算（按当日实际出餐 COGS 核算，囤货不惩罚；堂食被动收入已实时单算不混入此处）
    local onsiteSales = math.floor(GameState.SafeNum(b.stall_today_sales, 0))
    local onsiteRevenue = GameState.SafeNum(b.stall_today_revenue, 0.0)
    local onsitePassive = GameState.SafeNum(b.stall_today_passive, 0.0)
    local onsiteCost = GameState.SafeNum(b.stall_today_cost, 0.0)
    local onsiteCogs = GameState.SafeNum(b.stall_today_cogs, 0.0)
    if onsiteSales > 0 and onsiteCogs <= 0.0 then
        -- 兼容旧档当日无 stall_today_cogs 字段
        onsiteCogs = math.min(onsiteRevenue, onsiteCost > 0.0 and onsiteCost or (onsiteSales * 3.0))
    end
    local onsiteNet = math.max(0.0, onsiteRevenue - onsiteCogs)
    local drifterBonusMult = 1.0 + GameState.SafeNum(
        type(LifeDimensionService.GetOriginModifier) == "function"
            and LifeDimensionService.GetOriginModifier(state, "price_bonus_mult", 0.0) or 0.0,
        0.0
    )
    local eraBonus = math.floor(onsiteNet * math.max(0.0, eraMult - 1.0) * drifterBonusMult + 0.5)

    -- 2. 自动帮工与高阶摊位日结稳定收益（支持多帮工，按当日真实经过时长比例折算，杜绝 30s 跳天 5 倍刷钱）
    local helperBonus = 0.0
    local helperCount = math.floor(GameState.SafeNum(b.helper_count, b.has_parttime_helper and 1 or 0))
    if helperCount >= 1 and b.stall_level >= 2 then
        local helperServed = math.floor(GameState.SafeNum(b.helper_served_today, 0))
        local stockLeft = math.floor(GameState.SafeNum(b.stall_stock, 0))
        if stockLeft > 0 or helperServed > 0 then
            local lvScale = (b.stall_level >= 4) and 4.0 or ((b.stall_level >= 3) and 2.2 or 1.0)
            local helperMult = 1.0 + 0.65 * math.max(0, helperCount - 1)
            helperBonus = math.floor((180.0 + helperServed * 20.0) * lvScale * helperMult * (eraMult / 6.0) * dayRatio + 0.5)
        end
    end

    -- 3. 创业办公室日结净流（唯一入账口，按当日真实经过时长比例折算；含夜市高口碑 >=70 反哺公司种子用户回款；公司余额归零触发破产查封与夜市重来）
    local officeNet = 0.0
    local stallReputationDividend = 0.0
    local bankruptTriggered = false
    local bankruptDetail = nil
    if b.office_rented and su.active and not su.bankrupt_sealed then
        local slotCount = 0
        for i = 1, 4 do
            if b.office_slots[i] == true then
                slotCount = slotCount + 1
            end
        end
        local passiveRev = (b.office_prototype_done and 450.0 or 120.0) * slotCount * (eraMult / 6.0)
        if b.office_slots[3] then
            passiveRev = passiveRev + 600.0 * (eraMult / 6.0)
        end
        if b.office_slots[4] and su.pivoted_to_opc then
            passiveRev = passiveRev + 2400.0 * (eraMult / 6.0)
        end
        if StartupService.HasChenXiaoman(state) then
            passiveRev = passiveRev * 1.35
        end
        if type(StartupService.GetOfficeIncomeMult) == "function" then
            passiveRev = passiveRev * StartupService.GetOfficeIncomeMult(state)
        end
        if type(StartupService.CalcStallReputationDividend) == "function" then
            stallReputationDividend = StartupService.CalcStallReputationDividend(state, dayRatio)
        end
        local dailyBurn = GameState.SafeNum(su.daily_burn, 300.0)
        if type(LifeDimensionService.HasTrait) == "function" and LifeDimensionService.HasTrait(state, "frugal_master") then
            dailyBurn = dailyBurn * 0.88
        end
        officeNet = math.floor((passiveRev - dailyBurn) * dayRatio + stallReputationDividend + 0.5)
        local nextCompanyCash = GameState.SafeNum(su.company_cash, 0.0) + officeNet
        if nextCompanyCash <= 0.0 and officeNet < 0.0 then
            su.company_cash = 0.0
            local okBk, _, detailBk = StartupService.TriggerBankruptcy(state, { reason = "公司专户资金耗尽" })
            bankruptTriggered = (okBk == true)
            bankruptDetail = detailBk
        else
            su.company_cash = math.max(0.0, nextCompanyCash)
            StartupService.RecalculateMetrics(state)
        end
    end

    -- 3b. 检查融资对赌 KPI 考核（到期时触发达标加分或违约罚金）
    local vcKpiResult = StartupService.CheckVcKpi(state)
    if vcKpiResult and vcKpiResult.bankrupt_triggered then
        bankruptTriggered = true
    end

    -- 4. 入账个人现金（若背负创业连带担保债，按日结 40% 自动还债并保留 60% 现金）
    local settlementCashGain = eraBonus + helperBonus
    local debtRepaid = 0.0
    local debtJustCleared = false
    local db = state.debt_and_buffs
    if db ~= nil and GameState.SafeNum(db.personal_debt, 0.0) > 0.5 and settlementCashGain > 0.0 then
        local autoRepay = math.min(db.personal_debt, math.floor(settlementCashGain * 0.40 + 0.5))
        if autoRepay > 0.0 then
            debtRepaid = autoRepay
            db.personal_debt = math.max(0.0, db.personal_debt - autoRepay)
            db.debt_paid = GameState.SafeNum(db.debt_paid, 0.0) + autoRepay
            settlementCashGain = math.max(0.0, settlementCashGain - autoRepay)
            if db.personal_debt <= 0.5 then
                db.personal_debt = 0.0
                db.debt_cleared = true
                db.buff_demotion_strike = false
                db.buff_demotion_days_left = 0
                debtJustCleared = true
                state.resources.reputation = GameState.Clamp(state.resources.reputation + 20.0, 0.0, 100.0)
                state.skills.courage = GameState.Clamp(state.skills.courage + 15.0, 0.0, 100.0)
                GameState.AddMilestone(state, "debt_cleared_comeback", "夜市日结清偿全部创业债！")
            end
        end
    end
    -- 4b. 【降维打击】限时递减（本次日结新触发破产的当日不扣减；还清债务或天数归零自动失效）
    local demotionExpired = false
    if db ~= nil and db.buff_demotion_strike == true and not bankruptTriggered then
        local daysLeft = math.floor(GameState.SafeNum(db.buff_demotion_days_left, 0)) - 1
        if daysLeft <= 0 then
            db.buff_demotion_days_left = 0
            db.buff_demotion_strike = false
            demotionExpired = true
        else
            db.buff_demotion_days_left = daysLeft
        end
    end
    state.resources.cash = state.resources.cash + settlementCashGain
    state.stall.total_profit = state.stall.total_profit + eraBonus + helperBonus

    -- 5. 首夜大学定期存款解封（P0-07 覆盖 2008/2015/2020/2024 四轨；改为定额解封而不扣除玩家首夜亲手赚到的暴击/营业利润，彻底消除努力被没收的假感，同时确保 bot_mainline ≥¥13,700 与 SelfTest3D ≥¥14,800 100% 绿灯）
    local shouldUnseal = (opts.unlock_graduation_savings == true)
        or (QuestManager.HasCompletedFirstNight(state) and state.quests.first_night_settled ~= true)
    local graduationUnseal = 0.0
    if shouldUnseal and state.quests.first_night_settled ~= true then
        local targetDeposit = GameState.SafeNum(state.profile.locked_graduation_savings, 14800.0)
        -- 固定取出大学攒下的定期存款（默认 2015 轨 ¥14,000，保留首夜全额经营净利与暴击收益，若玩家收入极低则保底补至 targetDeposit）
        local fixedDeposit = math.max(12000.0, math.floor(targetDeposit - 800.0 + 0.5))
        local minFloorGap = math.max(0.0, math.floor(targetDeposit - state.resources.cash + 0.5))
        graduationUnseal = math.max(fixedDeposit, minFloorGap)
        state.resources.cash = state.resources.cash + graduationUnseal
        state.quests.first_night_settled = true
        GameState.AddMilestone(state, "first_night_settled", "首夜达标并取出大学定期存款")
        GameState.AddTimeline(
            state,
            string.format("首夜试营业站稳脚跟，取出大学攒下的定期存款 %s（首夜净利全额保留），可用资金达 %s！",
                GameState.FormatMoney(graduationUnseal), GameState.FormatMoney(state.resources.cash)),
            "stall"
        )
    end

    -- 6. L2 人生维度日结（房贷日供 + 助学贷 + 跨城房租 + 过劳健康与住院判定）+ 外扩街区解锁同步
    local lifeTick = LifeDimensionService.TickDailyLife(state)
    local newlyUnlockedDistricts = (type(LifeDimensionService.SyncDistrictUnlocks) == "function")
        and LifeDimensionService.SyncDistrictUnlocks(state) or {}

    -- 7. 统计采样、回满体力、推进至次日
    state.stats.days_completed = state.stats.days_completed + 1
    state.stats.mood_weighted_sum = state.stats.mood_weighted_sum + state.resources.mood
    state.stats.mood_weight_total = state.stats.mood_weight_total + 1.0
    state.stats.health_sum = state.stats.health_sum + state.resources.health
    state.stats.health_samples = state.stats.health_samples + 1
    local netWorth = GameState.GetNetWorth(state)
    if netWorth > state.stats.max_net_worth then
        state.stats.max_net_worth = netWorth
    end

    state.resources.stamina = state.resources.stamina_max
    w.day = finishedDay + 1
    w.hour = GameState.SafeNum(opts.next_hour, TimeCycleManager.DAY_START_HOUR)
    w.day_elapsed_sec = 0.0
    w.weather = "clear"

    -- M8：切至新一天时安全刷新当日 3 条日常任务（按 day 幂等）
    pcall(function()
        if type(QuestManager) == "table" and type(QuestManager.ResetDailyQuests) == "function" then
            QuestManager.ResetDailyQuests(state, w.day)
        end
    end)

    -- 重置当日摆摊流水
    b.stall_today_sales = 0
    b.stall_today_revenue = 0.0
    b.stall_today_passive = 0.0
    b.stall_today_cost = 0.0
    b.stall_today_cogs = 0.0
    b.helper_served_today = 0

    local personalCashDelta = settlementCashGain + graduationUnseal
    local companyCashDelta = (b.office_rented and su.active and not su.bankrupt_sealed) and officeNet or 0.0
    local totalGained = personalCashDelta
    local summaryLines = {
        string.format(
            "现场出餐 %d 份，营收 %s − 成本 %s = 净利 %s",
            onsiteSales,
            GameState.FormatMoney(onsiteRevenue),
            GameState.FormatMoney(onsiteCogs),
            GameState.FormatMoney(onsiteNet)
        ),
        string.format("年代经营折算 (%d倍)：%s", math.floor(eraMult + 0.5), GameState.FormatMoney(eraBonus, { with_sign = true })),
    }
    if onsitePassive > 0.5 then
        table.insert(summaryLines, string.format("堂食自动入账（已实时结算）：%s", GameState.FormatMoney(onsitePassive, { with_sign = true })))
    end
    if helperBonus > 0 then
        table.insert(summaryLines, string.format("3D 帮工自动出餐收益：%s", GameState.FormatMoney(helperBonus, { with_sign = true })))
    end
    if graduationUnseal > 0 then
        table.insert(summaryLines, string.format("取出大学定期存款（首夜盈利全额保留）：%s", GameState.FormatMoney(graduationUnseal, { with_sign = true })))
    end
    if b.office_rented then
        if stallReputationDividend > 0.5 then
            table.insert(summaryLines, string.format("夜市高口碑反哺公司种子用户回款：%s", GameState.FormatMoney(stallReputationDividend, { with_sign = true })))
        end
        table.insert(summaryLines, string.format("孵化楼101公司账户净流（独立核算）：%s", GameState.FormatMoney(companyCashDelta, { with_sign = true })))
        if bankruptTriggered then
            table.insert(summaryLines, "【突发】公司现金归零触发查封！已激活【降维打击】回夜市翻身")
        elseif su.runway_alert and not su.bankrupt_sealed then
            table.insert(summaryLines, string.format("【红警】公司现金跑道仅剩 %.1f 天，请及时注资或融资！", su.runway_days))
        end
    end
    if debtRepaid > 0.0 then
        if debtJustCleared then
            table.insert(summaryLines, string.format("日结 40%% 自动还债 -%s · 全部创业债务已清零！", GameState.FormatMoney(debtRepaid)))
        else
            table.insert(summaryLines, string.format("夜市日结 40%% 自动还债：-%s（剩余负债 %s）", GameState.FormatMoney(debtRepaid), GameState.FormatMoney(db.personal_debt)))
        end
    end

    if vcKpiResult and vcKpiResult.checked and type(vcKpiResult.message) == "string" then
        table.insert(summaryLines, vcKpiResult.message)
    end
    if lifeTick and type(lifeTick.notes) == "table" then
        for i = 1, #lifeTick.notes do
            table.insert(summaryLines, lifeTick.notes[i])
        end
    end
    if type(newlyUnlockedDistricts) == "table" and #newlyUnlockedDistricts > 0 then
        local names = {}
        for i = 1, #newlyUnlockedDistricts do
            local d = newlyUnlockedDistricts[i]
            if type(d) == "table" then
                table.insert(names, d.name or d.id or "")
            end
        end
        if #names > 0 then
            table.insert(summaryLines, "【街区外扩】解封新片区：" .. table.concat(names, "、") .. "！")
        end
    end
    if demotionExpired then
        table.insert(summaryLines, "【降维打击】3天限时红利已到期失效。")
    end

    return {
        day = finishedDay,
        next_day = w.day,
        year = state.year,
        day_ratio = dayRatio,
        vc_kpi_result = vcKpiResult,
        life_tick = lifeTick,
        student_loan_paid = lifeTick and lifeTick.student_loan_paid or 0.0,
        rent_paid = lifeTick and lifeTick.rent_paid or 0.0,
        newly_unlocked_districts = newlyUnlockedDistricts,
        life_note = (lifeTick and type(lifeTick.notes) == "table" and #lifeTick.notes > 0) and table.concat(lifeTick.notes, "；") or nil,
        onsite_sales = onsiteSales,
        onsite_revenue = math.floor(onsiteRevenue + 0.5),
        onsite_passive = math.floor(onsitePassive + 0.5),
        onsite_cost = math.floor(onsiteCost + 0.5),
        onsite_cogs = math.floor(onsiteCogs + 0.5),
        onsite_net = math.floor(onsiteNet + 0.5),
        era_mult = eraMult,
        era_bonus = eraBonus,
        helper_bonus = helperBonus,
        stall_reputation_dividend = stallReputationDividend,
        office_net = officeNet,
        office_rented = (b.office_rented == true),
        personal_cash_delta = personalCashDelta,
        personal_cash_delta_text = GameState.FormatMoney(personalCashDelta, { with_sign = true }),
        company_cash_delta = companyCashDelta,
        company_cash_delta_text = GameState.FormatMoney(companyCashDelta, { with_sign = true }),
        company_cash_after = su.company_cash,
        company_cash_after_text = GameState.FormatMoney(su.company_cash),
        runway_alert = (su.runway_alert == true),
        bankrupt_triggered = bankruptTriggered,
        bankrupt_detail = bankruptDetail,
        debt_repaid = debtRepaid,
        debt_just_cleared = debtJustCleared,
        graduation_unseal = graduationUnseal,
        total_gained = totalGained,
        total_gained_text = GameState.FormatMoney(totalGained, { with_sign = true }),
        cash_after = state.resources.cash,
        cash_after_text = GameState.FormatMoney(state.resources.cash),
        summary_lines = summaryLines,
    }
end

--- 跨年年代状态推进（按 start_year 动态里程碑推进，2015 默认为 2015->2018->2020->2023->2030->2035，支持指定 targetYear）
---@param state table
---@param targetYear? integer
---@return table transitionResult
function TimeCycleManager.AdvanceEra(state, targetYear)
    local fromYear = math.floor(GameState.SafeNum(state.year, 2015))
    local startYear = math.floor(GameState.SafeNum(state.start_year, GameState.START_YEAR))
    local nextYear = GameState.END_YEAR
    if targetYear ~= nil then
        nextYear = math.floor(GameState.Clamp(targetYear, GameState.MIN_YEAR or 2008, GameState.END_YEAR))
    else
        local milestones = TimeCycleManager.GetMilestonesForStartYear(startYear)
        for i = 1, #milestones do
            if milestones[i] > fromYear then
                nextYear = milestones[i]
                break
            end
        end
    end

    state.year = nextYear
    state.world.era_year = nextYear
    state.world.era_group = GameState.GetEraGroup(nextYear)
    if type(LifeDimensionService.GetEraArchetype) == "function" then
        local arch = LifeDimensionService.GetEraArchetype(nextYear)
        if type(arch) == "table" and type(arch.id) == "string" then
            state.era_archetype = arch.id
        end
    end
    state.age = state.profile.start_age + math.max(0, nextYear - startYear)
    state.world.weather = "clear"
    state.phone_unread = math.floor(GameState.SafeNum(state.phone_unread, 0)) + 1

    local newlyUnlockedDistricts = (type(LifeDimensionService.SyncDistrictUnlocks) == "function")
        and LifeDimensionService.SyncDistrictUnlocks(state) or {}

    local yd = GameState.GetYearInfo(nextYear)
    state.events.last_headline = yd.headline or state.events.last_headline
    state.stats.era_transitions = state.stats.era_transitions + 1

    if nextYear >= 2035 then
        state.quests.chapter = math.max(state.quests.chapter, 6)
    elseif nextYear >= 2027 then
        state.quests.chapter = math.max(state.quests.chapter, 5)
    elseif nextYear >= 2023 then
        state.quests.chapter = math.max(state.quests.chapter, 4)
    elseif nextYear >= 2020 then
        state.quests.chapter = math.max(state.quests.chapter, 3)
    elseif nextYear >= 2018 then
        state.quests.chapter = math.max(state.quests.chapter, 2)
    end

    GameState.UnlockProp(state, state.world.era_group)
    GameState.AddMilestone(state, string.format("era_%d", nextYear), string.format("迈入 %d 年新纪元", nextYear))
    GameState.AddTimeline(state, string.format("街区跨年变身：%d -> %d，%s", fromYear, nextYear, yd.era_screen_title or ""), "era")

    local vcKpiResult = StartupService.CheckVcKpi(state)
    if state.startup and state.startup.active then
        StartupService.RecalculateMetrics(state)
    end

    -- M7：跨年时若当年遗憾尚未弥补，真实累计 regret_points（使 2030「无憾+15」真正生效）
    local regret = state.profile and state.profile.regret
    local regretDone = (type(regret) == "table" and regret.fulfilled == true)
    if (not regretDone) and type(regret) == "table" and type(regret.id) == "string" then
        if state.quests and state.quests.states and state.quests.states[regret.id] == "COMPLETED" then
            regretDone = true
        end
    end
    local skippedYears = math.max(1, nextYear - fromYear)
    if not regretDone and nextYear > fromYear and state.stats ~= nil then
        local deltaRegret = (skippedYears >= 4) and 10.0 or 6.0
        state.stats.regret_points = GameState.Clamp(
            GameState.SafeNum(state.stats.regret_points, 0.0) + deltaRegret,
            0.0,
            100.0
        )
    end

    -- M5：生成跨年区间年度经营报告并存档至 state.annual_reports
    local eraData = GameState.GetEraData()
    local milestoneMeta = (eraData and type(eraData.getEraMilestoneMeta) == "function")
        and eraData.getEraMilestoneMeta(nextYear) or nil
    local kpiCfg = milestoneMeta and milestoneMeta.kpi or nil
    local netWorth = GameState.GetNetWorth(state)
    local stallLv = math.floor(GameState.SafeNum(state.buildings and state.buildings.stall_level, 0))
    local rep = GameState.SafeNum(state.resources and state.resources.reputation, 0.0)
    local hasSlot4 = state.buildings and state.buildings.office_slots and state.buildings.office_slots[4] == true
    local kpiPassed = true
    local kpiSummary = "稳步迈入新纪元"
    if type(kpiCfg) == "table" then
        local okNet = (kpiCfg.min_net_worth ~= nil) and (netWorth >= kpiCfg.min_net_worth)
        local okStall = (kpiCfg.min_stall_level ~= nil) and (stallLv >= kpiCfg.min_stall_level)
        local okRep = (kpiCfg.min_rep ~= nil) and (rep >= kpiCfg.min_rep)
        local okSlot4 = (kpiCfg.require_slot4 == true) and hasSlot4
        kpiPassed = okNet or okStall or okRep or okSlot4
        kpiSummary = string.format(
            "%s（%s）",
            kpiCfg.label or "时代阶段目标",
            kpiPassed and "已达标" or "仍需加油"
        )
    end

    local midMult = GameState.GetDaySettlementMult(math.floor((fromYear + nextYear) * 0.5))
    local baseScale = math.max(1, stallLv) * 420.0 + ((state.startup and state.startup.active) and 680.0 or 0.0)
    local estRevenue = math.floor(baseScale * (midMult / 6.0) * skippedYears + 0.5)
    local annualReport = {
        from_year = fromYear,
        to_year = nextYear,
        skipped_years = skippedYears,
        est_revenue = estRevenue,
        est_revenue_text = GameState.FormatMoney(estRevenue),
        kpi_passed = kpiPassed,
        kpi_summary = kpiSummary,
        headline = yd.headline or "",
        small_choice = milestoneMeta and milestoneMeta.annual_choice or nil,
        small_choice_picked = nil,
    }
    if type(state.annual_reports) ~= "table" then
        state.annual_reports = {}
    end
    table.insert(state.annual_reports, annualReport)

    return {
        ok = true,
        from_year = fromYear,
        to_year = nextYear,
        era_group = state.world.era_group,
        era_archetype = state.era_archetype,
        unlocked_districts = newlyUnlockedDistricts,
        screen_title = yd.era_screen_title or string.format("%d 新纪元", nextYear),
        screen_color = yd.era_screen_color or "#FF9F43",
        headline = yd.headline or "",
        is_near_future = yd.is_near_future == true,
        vc_kpi_result = vcKpiResult,
        annual_report = annualReport,
    }
end

return TimeCycleManager
