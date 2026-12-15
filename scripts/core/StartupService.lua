--- 3D 实时创业公司核心服务：极光咖啡馆签纸巾 BP、租孵化楼 101 首工位 (¥8,000)、周子杰工位 Bug 气泡触发与拍肩解 Bug 跑通原型 v0.1 (+¥2,500)
--- 同时完整保留 Phase 2 现金流/融资双轨、现金跑道红警与 2023 AI 一人公司 (OPC) 转型接口
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，金额统一半角 ¥/元
local GameState = require("core.GameState")

---@class StartupService
local StartupService = {}

local FALLBACK_SLOTS = {
    [1] = { slot = 1, id = "office_pad_slot1", name = "创始双屏工位", cost = 8000, prop_name = "Office_Slot1_Desk", pmf_rate = 0.6 },
    [2] = { slot = 2, id = "office_pad_slot2", name = "需求白板与咖啡角", cost = 3000, prop_name = "Office_Slot2_Board", pmf_rate = 0.8 },
    [3] = { slot = 3, id = "office_pad_slot3", name = "服务器机柜集群", cost = 20000, prop_name = "Office_Slot3_Server", passive_income = 180 },
    [4] = { slot = 4, id = "office_pad_ai_terminal", name = "灵犀AI全息终端舱", cost = 50000, prop_name = "Office_Slot4_AITerminal", unlock_year = 2023, passive_income = 650 },
}

---@return table
local function getStartupCfg()
    local careers = GameState.GetCareersData()
    if careers and type(careers.startup) == "table" then
        return careers.startup
    end
    return {}
end

---@param slotIdx integer
---@return table|nil
local function getSlotCfg(slotIdx)
    local cfg = getStartupCfg()
    local slots = (type(cfg.slots_3d) == "table") and cfg.slots_3d or FALLBACK_SLOTS
    return slots[slotIdx] or FALLBACK_SLOTS[slotIdx]
end

--- 重新计算创业仪表盘指标（CAC / LTV / 跑道天数 / 红警 / 估值）
---@param state table
function StartupService.RecalculateMetrics(state)
    local su = state.startup
    if not su.active then
        su.runway_alert = false
        return
    end

    local cpi = GameState.GetCPI(state)
    local eraMult = math.max(0.4, GameState.GetEraMultiplier(state.year, su.industry_tag))
    local isOpc = su.pivoted_to_opc or su.route_id == "SU-11"
    local isVc = (su.mode == "vc")
    local pmf = GameState.Clamp(su.pmf, 0.0, 100.0)

    local baseCac = isOpc and 24.0 or 60.0
    local cacDiscount = GameState.Clamp(GameState.SafeNum(su.cac_discount, 0.0), 0.0, 0.50)
    local cac = (baseCac * cpi * (isVc and 1.2 or 1.0) * (1.0 - pmf * 0.003) * (1.0 - cacDiscount)) / eraMult
    cac = GameState.Clamp(cac, 10.0, 500.0)

    local baseLtv = isOpc and 130.0 or 90.0
    local ltv = baseLtv * cpi * (1.0 + pmf / 55.0) * (1.0 + (state.skills.tech + state.skills.business) / 280.0)
    local ratio = ltv / math.max(1.0, cac)

    su.cac = math.floor(cac + 0.5) + 0.0
    su.ltv = math.floor(ltv + 0.5) + 0.0
    su.ltv_cac_ratio = math.floor(ratio * 100.0 + 0.5) / 100.0
    if ratio >= 3.0 then
        su.unit_health = "green"
    elseif ratio >= 1.5 then
        su.unit_health = "yellow"
    else
        su.unit_health = "red"
    end

    -- 每日固定开销与现金跑道（天数）
    local teamSize = math.max(1, math.floor(GameState.SafeNum(su.team_size, 2)))
    local vcBurn = 160.0
    if isVc then
        vcBurn = (su.vc_round == "series_a") and 2400.0 or 600.0
    end
    local dailyBurn = isOpc and (120.0 * cpi) or ((220.0 * teamSize + vcBurn) * cpi)
    su.daily_burn = math.floor(dailyBurn + 0.5) + 0.0
    if dailyBurn <= 0.0 then
        su.runway_days = 99.0
        su.runway_alert = false
    else
        local days = math.max(0.0, su.company_cash / dailyBurn)
        su.runway_days = math.floor(days * 10.0 + 0.5) / 10.0
        su.runway_alert = (su.runway_days <= 2.0)
    end

    local vcMult = GameState.GetVcMultiplier(state.year, su.industry_tag)
    local sheetValMult = math.max(0.5, GameState.SafeNum(su.valuation_mult, 1.0))
    local baseVal = (pmf >= 75.0) and (500000.0 * cpi) or (120000.0 * cpi)
    su.valuation = math.floor(math.max(su.valuation, baseVal * vcMult * sheetValMult + su.company_cash * 2.5) + 0.5) + 0.0
end

--- MQ_08：在极光咖啡馆与技术室友周子杰签下第一份纸巾 BP
---@param state table
---@return boolean ok, string msg
function StartupService.SignNapkinBP(state)
    local su = state.startup
    if su.bp_signed then
        return true, "已在极光咖啡馆与周子杰签下纸巾商业计划书。"
    end
    su.bp_signed = true
    su.cofounder.active = true
    GameState.UnlockProp(state, "Prop_Office_LeasePad_01")
    GameState.AdjustNpcRelation(state, "zhou_zijie", 15, "极光咖啡馆签下纸巾 BP，准备进驻孵化楼 101！")
    GameState.AddTimeline(state, "在极光咖啡馆与周子杰签下餐巾纸商业计划书！", "startup")
    return true, "签约成功！快去隔壁孵化楼 101 踩发光圈租下首工位！"
end

--- 检查能否租下孵化楼 101 首工位（¥8,000）
---@param state table
---@return boolean ok, string reason, number cost
function StartupService.CanRentOffice(state)
    local cfg = getStartupCfg()
    local cost = GameState.SafeNum(cfg.office_lease_cost, 8000.0)
    if state.buildings.office_rented then
        return false, "孵化楼 101 办公室已租下。", cost
    end
    if state.resources.cash < cost then
        return false, string.format("租下孵化楼 101 首工位需押金 %s，当前现金不足。", GameState.FormatMoney(cost)), cost
    end
    return true, string.format("可花费 %s 租下孵化楼 101 创始双屏工位！", GameState.FormatMoney(cost)), cost
end

--- MQ_09 第一步：租下孵化楼 101 首工位（-¥8,000），周子杰入驻并触发首个 Bug 气泡
---@param state table
---@return boolean ok, string msg
function StartupService.RentOffice(state)
    local canRent, reason, cost = StartupService.CanRentOffice(state)
    if not canRent then
        return false, reason
    end

    local b = state.buildings
    local su = state.startup

    state.resources.cash = state.resources.cash - cost
    b.office_rented = true
    b.office_slots[1] = true
    b.office_bug_active = true
    b.office_prototype_done = false

    su.active = true
    su.bp_signed = true
    su.cofounder.active = true
    su.route_id = "SU-02"
    su.company_name = "微光效率工具"
    su.mode = "bootstrap"
    su.company_cash = cost + 0.0
    su.pmf = math.max(su.pmf, 18.0)
    su.team_size = 2
    state.route.visited_routes["SU-02"] = true
    state.route.max_scale_ratio = math.max(state.route.max_scale_ratio, 0.50)

    GameState.UnlockProp(state, "Office_Slot1_Desk")
    GameState.AddMilestone(state, "office_rented_101", "租下孵化楼 101 创业首工位")
    GameState.AddTimeline(state, string.format("斥资 %s 租下孵化楼 101，周子杰入驻开启原型研发！", GameState.FormatMoney(cost)), "startup")
    StartupService.RecalculateMetrics(state)

    return true, "孵化楼 101 落成！周子杰已入座敲代码，快去帮他排障跑通原型！"
end

--- 触发周子杰/员工工位 Bug 求助气泡
---@param state table
---@return boolean ok
function StartupService.TriggerOfficeBug(state)
    if not state.buildings.office_rented then
        return false
    end
    state.buildings.office_bug_active = true
    return true
end

--- MQ_09 第二步及后续：拍肩帮周子杰解 Bug，首次跑通原型 v0.1 立即入账 +¥2,500
---@param state table
---@return boolean ok, string msg, table|nil detail
function StartupService.ResolveOfficeBug(state)
    local b = state.buildings
    local su = state.startup
    if not b.office_rented then
        return false, "尚未租下孵化楼办公室。", nil
    end
    if not b.office_bug_active then
        return false, "当前没有待解决的 Bug 气泡。", nil
    end

    local cfg = getStartupCfg()
    local protoReward = GameState.SafeNum(cfg.prototype_reward_cash, 2500.0)
    local isFirstPrototype = (b.office_prototype_done ~= true)

    b.office_bug_active = false
    state.stats.bugs_fixed = state.stats.bugs_fixed + 1
    state.resources.stamina = GameState.Clamp(state.resources.stamina - 4.0, 0.0, state.resources.stamina_max)
    state.skills.tech = GameState.Clamp(state.skills.tech + 2.0, 0.0, 100.0)

    local pmfGain = isFirstPrototype and 15.0 or 8.0
    su.pmf = GameState.Clamp(su.pmf + pmfGain, 0.0, 100.0)
    if su.pmf >= 75.0 and not su.pmf_reached then
        su.pmf_reached = true
        GameState.AddMilestone(state, "pmf_reached", "产品跑通 PMF 拐点")
    end

    local cashAward = 0.0
    if isFirstPrototype then
        b.office_prototype_done = true
        cashAward = protoReward
        -- 首次跑通原型种子收款仅计入创始人个人现金单账户，避免双重记账虚增净资产
        state.resources.cash = state.resources.cash + cashAward
        GameState.AddMilestone(state, "prototype_v01", "跑通产品最小原型 v0.1")
        GameState.AddTimeline(
            state,
            string.format("拍肩帮周子杰攻克首个接口 Bug，最小原型 v0.1 跑通入账 %s！", GameState.FormatMoney(cashAward, { with_sign = true })),
            "startup"
        )
    else
        cashAward = 500.0
        su.company_cash = su.company_cash + cashAward
    end

    StartupService.RecalculateMetrics(state)

    local msg = isFirstPrototype
        and string.format("Bug 已修复！最小原型 v0.1 跑通，种子客户打款 %s！", GameState.FormatMoney(cashAward, { with_sign = true }))
        or string.format("排障成功！PMF +8%%，项目回款 %s！", GameState.FormatMoney(cashAward, { with_sign = true }))

    return true, msg, {
        is_first_prototype = isFirstPrototype,
        cash_award = cashAward,
        cash_award_text = GameState.FormatMoney(cashAward, { with_sign = true }),
        pmf = math.floor(su.pmf + 0.5),
    }
end

--- 检查能否建造孵化楼指定槽位 (1..4)（槽 2-4 支持优先使用公司专户资金，不足时回落个人现金）
---@param state table
---@param slotIdx integer
---@return boolean ok, string reason, number cost, string paySource
function StartupService.CanBuildSlot(state, slotIdx)
    local idx = math.floor(GameState.SafeNum(slotIdx, 1))
    local cfg = getSlotCfg(idx)
    if not cfg then
        return false, "无效的办公室建造槽位。", 0.0, "personal"
    end
    if idx == 1 then
        local ok1, r1, c1 = StartupService.CanRentOffice(state)
        return ok1, r1, c1, "personal"
    end
    if state.startup and state.startup.bankrupt_sealed then
        return false, "办公室已查封，请先还清债务并撕封条重启。", cfg.cost + 0.0, "company"
    end
    if not state.buildings.office_rented then
        return false, "请先租下孵化楼 101 首工位。", cfg.cost + 0.0, "personal"
    end
    if state.buildings.office_slots[idx] == true then
        return false, string.format("槽位 %d【%s】已建成。", idx, cfg.name), 0.0, "company"
    end
    if cfg.unlock_year and state.year < cfg.unlock_year then
        return false, string.format("【%s】需进入 %d 年后解锁。", cfg.name, math.floor(cfg.unlock_year)), cfg.cost + 0.0, "company"
    end
    local su = state.startup
    local companyCash = (su and su.active and not su.bankrupt_sealed) and GameState.SafeNum(su.company_cash, 0.0) or 0.0
    if companyCash >= cfg.cost then
        return true, string.format("从公司专户支取 %s 建造【%s】！", GameState.FormatMoney(cfg.cost), cfg.name), cfg.cost + 0.0, "company"
    end
    if state.resources.cash >= cfg.cost then
        return true, string.format("个人垫资 %s 建造【%s】！", GameState.FormatMoney(cfg.cost), cfg.name), cfg.cost + 0.0, "personal"
    end
    return false, string.format("建造【%s】需要 %s（公司与个人现金均不足）。", cfg.name, GameState.FormatMoney(cfg.cost)), cfg.cost + 0.0, "company"
end

--- 建造孵化楼指定槽位 (1..4)
---@param state table
---@param slotIdx integer
---@return boolean ok, string msg
function StartupService.BuildSlot(state, slotIdx)
    local idx = math.floor(GameState.SafeNum(slotIdx, 1))
    if idx == 1 then
        return StartupService.RentOffice(state)
    end
    local canBuild, reason, cost, paySource = StartupService.CanBuildSlot(state, idx)
    if not canBuild then
        return false, reason
    end
    local cfg = getSlotCfg(idx)
    if not cfg then
        return false, "无效的办公室建造槽位。"
    end
    if paySource == "company" then
        state.startup.company_cash = math.max(0.0, state.startup.company_cash - cost)
    else
        state.resources.cash = state.resources.cash - cost
    end
    state.buildings.office_slots[idx] = true
    state.startup.team_size = math.max(state.startup.team_size, idx + 1)
    if idx == 4 and state.year >= 2023 then
        state.startup.pivoted_to_opc = true
        state.startup.route_id = "SU-11"
        state.startup.company_name = "灵犀AI一人公司"
        state.startup.industry_tag = "AI科技"
    end
    GameState.UnlockProp(state, cfg.prop_name)
    local srcLabel = (paySource == "company") and "公司专户" or "个人现金"
    GameState.AddTimeline(state, string.format("从%s投入 %s 在孵化楼 101 建成【%s】！", srcLabel, GameState.FormatMoney(cost), cfg.name), "startup")
    StartupService.RecalculateMetrics(state)
    return true, string.format("已建成【%s】（%s -%s）！", cfg.name, srcLabel, GameState.FormatMoney(cost))
end

--- 判断 1 号员工陈小满是否已入职（SQ_04 完成 / 标记位 / 3D 挂件）
---@param state table
---@return boolean
function StartupService.HasChenXiaoman(state)
    if type(state) ~= "table" then
        return false
    end
    if state.quests and state.quests.states and state.quests.states["SQ_04"] == "COMPLETED" then
        return true
    end
    if state.quests and state.quests.flags and state.quests.flags["hired_xiaoman"] == true then
        return true
    end
    if GameState.HasFlag(state, "hired_xiaoman") then
        return true
    end
    if GameState.HasUnlockedProp(state, "Office_Staff_ChenXiaoman") then
        return true
    end
    if state.startup and state.startup.hired_xiaoman == true then
        return true
    end
    return false
end

--- 获取孵化楼当前研发与产出增速倍率（陈小满入职后 1.35x）
---@param state table
---@return number
function StartupService.GetResearchSpeedMult(state)
    return StartupService.HasChenXiaoman(state) and 1.35 or 1.0
end

--- 实时驱动办公室 PMF 自动研发、服务器/AI 终端实时营收与周期性 Bug 气泡（陈小满在岗时享 1.35x 研发提速）
---@param state table
---@param dt number
---@return table tickOut { pmf_gained: number, bug_triggered: boolean, passive_cash_gained: number, speed_mult: number }
function StartupService.TickOffice(state, dt)
    local b = state.buildings
    local su = state.startup
    local speedMult = StartupService.GetResearchSpeedMult(state)
    if not b.office_rented or not su.active or su.bankrupt_sealed then
        return { pmf_gained = 0.0, bug_triggered = false, passive_cash_gained = 0.0, speed_mult = speedMult }
    end
    local step = GameState.SafeNum(dt, 0.0)
    if step <= 0.0 then
        return { pmf_gained = 0.0, bug_triggered = false, passive_cash_gained = 0.0, speed_mult = speedMult }
    end

    local pmfGained = 0.0
    local bugTriggered = false
    local passiveCashGained = 0.0
    if not b.office_bug_active then
        local baseRate = 0.25 + (b.office_slots[2] and 0.20 or 0.0) + (b.office_slots[4] and 0.60 or 0.0)
        local rate = baseRate * speedMult
        pmfGained = rate * step
        su.pmf = GameState.Clamp(su.pmf + pmfGained, 0.0, 100.0)
        if su.pmf >= 75.0 and not su.pmf_reached then
            su.pmf_reached = true
            GameState.AddMilestone(state, "pmf_reached", "产品跑通 PMF 拐点")
        end

        -- 槽3 服务器机柜集群 / 槽4 AI终端：每 6s 自动产生真实订阅/AI回款注入公司账户
        if b.office_slots[3] == true or b.office_slots[4] == true then
            su.server_income_timer = GameState.SafeNum(su.server_income_timer, 0.0) + step * speedMult
            if su.server_income_timer >= 6.0 then
                su.server_income_timer = su.server_income_timer - 6.0
                local gain = (b.office_slots[3] and 180.0 or 0.0) + (b.office_slots[4] and 650.0 or 0.0)
                if gain > 0.0 then
                    su.company_cash = GameState.SafeNum(su.company_cash, 0.0) + gain
                    passiveCashGained = gain
                    StartupService.RecalculateMetrics(state)
                end
            end
        end

        if b.office_prototype_done then
            b.office_pmf_timer = GameState.SafeNum(b.office_pmf_timer, 0.0) + step * speedMult
            if b.office_pmf_timer >= 45.0 then
                b.office_pmf_timer = 0.0
                b.office_bug_active = true
                bugTriggered = true
            end
        end
    end

    return {
        pmf_gained = pmfGained,
        bug_triggered = bugTriggered,
        passive_cash_gained = passiveCashGained,
        speed_mult = speedMult,
    }
end

--- Phase 2：切换现金流派 ("bootstrap") vs 融资扩张派 ("vc")
---@param state table
---@param mode string
---@return boolean ok, string msg
function StartupService.SetMode(state, mode)
    if not state.startup.active or state.startup.bankrupt_sealed then
        return false, "当前尚未激活创业公司（或办公室已查封）。"
    end
    if mode ~= "bootstrap" and mode ~= "vc" then
        return false, "无效的创业战略模式。"
    end
    state.startup.mode = mode
    StartupService.RecalculateMetrics(state)
    local label = (mode == "vc") and "融资扩张派" or "自力更生现金流派"
    return true, string.format("战略模式已切换为【%s】。", label)
end

--- Phase 2：检查当前是否具备路演签署新一轮 Term Sheet 资格
---@param state table
---@return boolean ok, string reason, string|nil roundId, string|nil roundName
function StartupService.CanPitchTermSheet(state)
    local su = state.startup
    local b = state.buildings
    if su.bankrupt_sealed then
        return false, "办公室已查封，请先还清债务并撕封条重启。", nil, nil
    end
    if not su.active or not b.office_rented then
        return false, "请先签下纸巾 BP 并租下孵化楼 101。", nil, nil
    end
    if not b.office_prototype_done then
        return false, "先找周子杰拍肩跑通最小原型 v0.1，才有资本路演筹码。", nil, nil
    end
    if su.vc_round == "series_a" then
        return false, "已完成本阶段全部天使轮与 A 轮融资。", nil, nil
    end
    local cfg = getStartupCfg()
    local roundId = (su.vc_round == "none") and "angel" or "series_a"
    local termSheets = cfg.term_sheets --[[@as table<string, table>|nil]]
    local roundCfg = (type(termSheets) == "table") and termSheets[roundId] or nil
    local roundName = (roundCfg and roundCfg.round_name) or ((roundId == "angel") and "天使轮融资" or "A 轮融资")
    local minPmf = GameState.SafeNum(roundCfg and roundCfg.min_pmf, (roundId == "angel") and 25.0 or 75.0)
    local minYear = math.floor(GameState.SafeNum(roundCfg and roundCfg.min_year, (roundId == "angel") and 2015 or 2016))
    if math.floor(GameState.SafeNum(state.year, 2015)) < minYear then
        return false, string.format("【%s】需进入 %d 年后开启。", roundName, minYear), roundId, roundName
    end
    if GameState.SafeNum(su.pmf, 0.0) < minPmf then
        return false, string.format("【%s】需要 PMF ≥ %d%%（当前 %d%%）。", roundName, math.floor(minPmf), math.floor(su.pmf + 0.5)), roundId, roundName
    end
    return true, string.format("PMF 已达标，可向顾明川路演【%s】！", roundName), roundId, roundName
end

--- Phase 2：获取当前可谈的天使轮/A轮 Term Sheet 选项（3 选 1 真实博弈）
---@param state table
---@return table[]
function StartupService.GetTermSheets(state)
    local su = state.startup
    if su.vc_round == "series_a" then
        return {}
    end
    local cfg = getStartupCfg()
    local roundId = (su.vc_round == "none") and "angel" or "series_a"
    local termSheets = cfg.term_sheets --[[@as table<string, table>|nil]]
    local roundCfg = (type(termSheets) == "table") and termSheets[roundId] or nil
    local eligible, lockedReason = StartupService.CanPitchTermSheet(state)
    local roundName = (roundCfg and roundCfg.round_name) or ((roundId == "angel") and "天使轮融资" or "A 轮融资")
    local minPmf = GameState.SafeNum(roundCfg and roundCfg.min_pmf, (roundId == "angel") and 25.0 or 75.0)
    local minYear = math.floor(GameState.SafeNum(roundCfg and roundCfg.min_year, (roundId == "angel") and 2015 or 2016))

    local list = {}
    if type(roundCfg) == "table" and type(roundCfg.offers) == "table" then
        for i = 1, #roundCfg.offers do
            local off = roundCfg.offers[i]
            table.insert(list, {
                id = off.id,
                round_id = roundId,
                round_name = roundName,
                investor_name = off.investor,
                amount = off.base_amount + 0.0,
                amount_text = GameState.FormatMoney(off.base_amount),
                dilution = off.dilution + 0.0,
                valuation_mult = GameState.SafeNum(off.valuation_mult, 1.0),
                cac_discount = GameState.SafeNum(off.cac_discount, 0.0),
                has_personal_guarantee = off.personal_guarantee == true,
                min_pmf = minPmf,
                min_year = minYear,
                eligible = eligible,
                locked_reason = lockedReason,
                desc = off.desc or "",
            })
        end
    end
    return list
end

--- Phase 2：签署选定的 Term Sheet（融资款进公司专户，应用稀释/连带担保/CAC折扣/估值倍率）
---@param state table
---@param sheetId string|integer
---@return boolean ok, string msg
function StartupService.AcceptTermSheet(state, sheetId)
    local su = state.startup
    if not su.active or su.bankrupt_sealed then
        return false, "当前尚未成立创业公司或办公室已被查封。"
    end
    if su.vc_round == "series_a" then
        return false, "已完成本阶段全部融资轮次。"
    end
    local sheets = StartupService.GetTermSheets(state)
    local picked = nil
    if type(sheetId) == "number" then
        picked = sheets[math.floor(sheetId)]
    else
        for i = 1, #sheets do
            if sheets[i].id == sheetId then
                picked = sheets[i]
                break
            end
        end
    end
    picked = picked or sheets[1]
    if not picked then
        return false, "当前暂无可签署的融资方案。"
    end
    local keepRatio = (100.0 - picked.dilution) / 100.0
    su.equity_player = math.floor(su.equity_player * keepRatio * 10.0 + 0.5) / 10.0
    su.equity_partner = math.floor(su.equity_partner * keepRatio * 10.0 + 0.5) / 10.0
    su.equity_investor = math.max(0.0, math.floor((100.0 - su.equity_player - su.equity_partner) * 10.0 + 0.5) / 10.0)
    su.company_cash = su.company_cash + picked.amount
    su.total_vc_raised = GameState.SafeNum(su.total_vc_raised, 0.0) + picked.amount
    su.vc_round = picked.round_id
    su.vc_investor_name = picked.investor_name
    su.mode = "vc"
    su.has_personal_guarantee = (su.has_personal_guarantee == true) or (picked.has_personal_guarantee == true)
    su.cac_discount = math.max(GameState.SafeNum(su.cac_discount, 0.0), GameState.SafeNum(picked.cac_discount, 0.0))
    su.valuation_mult = math.max(GameState.SafeNum(su.valuation_mult, 1.0), GameState.SafeNum(picked.valuation_mult, 1.0))

    GameState.AddMilestone(state, "vc_" .. picked.round_id, string.format("完成%s（%s）", picked.round_name or "融资", picked.investor_name))
    GameState.AdjustNpcRelation(state, "gu_mingchuan", 15, "签署 Term Sheet 推进公司扩张")
    GameState.AddTimeline(state, string.format("与【%s】签署%s，%s 注入公司专户（出让 %.0f%% 股权）！", picked.investor_name, picked.round_name or "融资协议", picked.amount_text, picked.dilution), "startup")
    StartupService.RecalculateMetrics(state)
    return true, string.format("签约成功！%s 已注入公司专户（稀释 %.0f%%）。", picked.amount_text, picked.dilution)
end

--- Phase 2：个人现金向公司专户紧急注资（消除现金跑道红警）
---@param state table
---@param amount number
---@return boolean ok, string msg
function StartupService.InjectCompanyCash(state, amount)
    local su = state.startup
    local amt = math.floor(GameState.SafeNum(amount, 0.0))
    if not su.active or su.bankrupt_sealed then
        return false, "当前无法向已查封或未激活的公司注资。"
    end
    if amt <= 0 then
        return false, "注资金额必须大于 0。"
    end
    if state.resources.cash < amt then
        return false, string.format("个人现金不足，注资需要 %s。", GameState.FormatMoney(amt))
    end
    state.resources.cash = state.resources.cash - amt
    su.company_cash = GameState.SafeNum(su.company_cash, 0.0) + amt
    StartupService.RecalculateMetrics(state)
    GameState.AddTimeline(state, string.format("个人向公司专户应急注资 %s，当前跑道 %.1f 天。", GameState.FormatMoney(amt), su.runway_days), "startup")
    return true, string.format("已向公司注资 %s，现金跑道延长至 %.1f 天！", GameState.FormatMoney(amt), su.runway_days)
end

--- Phase 2：自力更生现金流派向创始人分红（仅 bootstrap 模式且保留至少 3 天安全烧钱垫）
---@param state table
---@param amount number
---@return boolean ok, string msg
function StartupService.WithdrawDividend(state, amount)
    local su = state.startup
    local amt = math.floor(GameState.SafeNum(amount, 0.0))
    if not su.active or su.bankrupt_sealed then
        return false, "当前公司不可分红。"
    end
    if su.mode ~= "bootstrap" then
        return false, "【融资扩张派】融资款专款专用，不可直接分红提现；自力更生现金流派方可分红。"
    end
    if amt <= 0 then
        return false, "分红金额必须大于 0。"
    end
    StartupService.RecalculateMetrics(state)
    local safetyReserve = GameState.SafeNum(su.daily_burn, 300.0) * 3.0
    if su.company_cash < amt + safetyReserve then
        return false, string.format("需至少保留 3 天安全跑道（%s），当前公司余钱暂不足分红。", GameState.FormatMoney(safetyReserve))
    end
    su.company_cash = su.company_cash - amt
    local playerShare = math.floor(amt * GameState.Clamp(GameState.SafeNum(su.equity_player, 65.0) / 100.0, 0.30, 1.0) + 0.5)
    local actualPayout = math.max(1.0, playerShare)
    state.resources.cash = state.resources.cash + actualPayout
    StartupService.RecalculateMetrics(state)
    GameState.AddTimeline(state, string.format("现金流派利润分红 %s（按持股比例实发个人 %s）！", GameState.FormatMoney(amt), GameState.FormatMoney(actualPayout)), "startup")
    return true, string.format("分红成功！个人到账 %s（公司剩余 %s）。", GameState.FormatMoney(actualPayout), GameState.FormatMoney(su.company_cash))
end

--- Phase 2：触发公司破产清盘（孵化楼贴上 3D 查封封条 + 结算连带担保债 + 激活【降维打击】Buff 重返夜市）
---@param state table
---@param opts? { custom_debt?: number, reason?: string }
---@return boolean ok, string msg, table|nil detail
function StartupService.TriggerBankruptcy(state, opts)
    local su = state.startup
    local b = state.buildings
    local db = state.debt_and_buffs
    if su.bankrupt_sealed then
        return false, "孵化楼 101 已处于查封状态。", nil
    end

    local cfg = getStartupCfg()
    local bkCfg = (type(cfg.bankruptcy) == "table") and cfg.bankruptcy or {}
    local stallLoan = GameState.SafeNum(bkCfg.stall_loan, 3000.0)
    local debtRatio = GameState.SafeNum(bkCfg.debt_ratio, 0.25)
    local debtMin = GameState.SafeNum(bkCfg.debt_min, 120000.0)
    local debtCap = GameState.SafeNum(bkCfg.debt_cap, 800000.0)

    local hadGuarantee = (su.has_personal_guarantee == true)
    local debtAdded = 0.0
    if hadGuarantee then
        if opts and type(opts.custom_debt) == "number" and opts.custom_debt >= 0 then
            debtAdded = math.floor(opts.custom_debt + 0.5) + 0.0
        else
            local baseRef = math.max(GameState.SafeNum(su.total_vc_raised, 0.0), 480000.0)
            debtAdded = GameState.Clamp(math.floor(baseRef * debtRatio + 0.5), debtMin, debtCap)
        end
    end

    su.bankrupt_sealed = true
    su.active = false
    su.runway_alert = false
    su.company_cash = 0.0
    su.runway_days = 0.0
    su.bankrupt_count = math.floor(GameState.SafeNum(su.bankrupt_count, 0)) + 1
    b.office_bug_active = false

    db.was_bankrupt = true
    db.buff_demotion_strike = true
    if debtAdded > 0.0 then
        db.personal_debt = GameState.SafeNum(db.personal_debt, 0.0) + debtAdded
        db.debt_initial = math.max(GameState.SafeNum(db.debt_initial, 0.0), db.personal_debt)
        db.debt_cleared = false
    elseif GameState.SafeNum(db.personal_debt, 0.0) <= 0.5 then
        db.personal_debt = 0.0
        db.debt_cleared = true
    end

    local stallLoanGranted = 0.0
    if state.resources.cash < stallLoan then
        stallLoanGranted = math.floor(stallLoan - state.resources.cash + 0.5)
        state.resources.cash = state.resources.cash + stallLoanGranted
    end

    GameState.UnlockProp(state, "Office_BankruptcySeal")
    GameState.AddMilestone(state, "bankruptcy_sealed", "公司清算贴封条，脱下长衫重回夜市")
    local reasonTxt = (opts and opts.reason) or "公司现金跑道耗尽触发清盘查封"
    if hadGuarantee then
        GameState.AddTimeline(state, string.format("%s，因连带担保背负个人债务 %s；激活【降维打击】Buff 重返夜市还债！", reasonTxt, GameState.FormatMoney(debtAdded)), "startup")
    else
        GameState.AddTimeline(state, string.format("%s，因未签连带担保无个人负债轻装清盘；激活【降维打击】Buff 重回夜市！", reasonTxt), "startup")
    end

    local summaryMsg = hadGuarantee
        and string.format("孵化楼已查封！因连带担保背负 %s 债务，【降维打击】已激活（提速30%%/单价+20%%/进货9折），回夜市摆摊翻身吧！", GameState.FormatMoney(debtAdded))
        or "孵化楼已查封！幸亏没签个人连带担保，零个人负债轻装清盘，【降维打击】已激活，回夜市再攒东山资金！"

    return true, summaryMsg, {
        had_personal_guarantee = hadGuarantee,
        debt_added = debtAdded,
        personal_debt = db.personal_debt,
        stall_loan_granted = stallLoanGranted,
    }
end

--- Phase 2：手动偿还个人连带担保债（还清后立即点亮东山再起资格）
---@param state table
---@param amount number
---@return boolean ok, string msg, table|nil detail
function StartupService.RepayDebt(state, amount)
    local db = state.debt_and_buffs
    local curDebt = GameState.SafeNum(db.personal_debt, 0.0)
    if curDebt <= 0.5 then
        db.personal_debt = 0.0
        db.debt_cleared = true
        return false, "当前已无未清偿的个人连带债务。", nil
    end
    local reqAmt = GameState.SafeNum(amount, curDebt)
    if reqAmt <= 0.0 then
        return false, "还款金额必须大于 0。", nil
    end
    local maxPayable = math.min(curDebt, math.max(0.0, GameState.SafeNum(state.resources.cash, 0.0)))
    local paid = math.floor(math.min(reqAmt, maxPayable) + 0.5)
    if paid < 1 then
        return false, "个人现金不足，暂无法还款。", nil
    end

    state.resources.cash = state.resources.cash - paid
    db.personal_debt = math.max(0.0, curDebt - paid)
    db.debt_paid = GameState.SafeNum(db.debt_paid, 0.0) + paid

    local justCleared = false
    if db.personal_debt <= 0.5 then
        db.personal_debt = 0.0
        db.debt_cleared = true
        justCleared = true
        state.resources.reputation = GameState.Clamp(state.resources.reputation + 20.0, 0.0, 100.0)
        state.skills.courage = GameState.Clamp(state.skills.courage + 15.0, 0.0, 100.0)
        GameState.AddMilestone(state, "debt_cleared_comeback", "还清创业连带担保债，真汉子东山再起！")
        GameState.AddTimeline(state, string.format("最后偿还 %s，全部创业负债清零！声望 +20，可撕封条重开公司！", GameState.FormatMoney(paid)), "life")
    else
        GameState.AddTimeline(state, string.format("偿还创业连带债务 %s，剩余负债 %s。", GameState.FormatMoney(paid), GameState.FormatMoney(db.personal_debt)), "life")
    end

    local msg = justCleared
        and string.format("还清最后 %s！全部创业债务已清零，快回孵化楼 101 撕掉封条重启创业！", GameState.FormatMoney(paid))
        or string.format("已还款 %s，剩余债务 %s。", GameState.FormatMoney(paid), GameState.FormatMoney(db.personal_debt))

    return true, msg, {
        paid = paid,
        debt_left = db.personal_debt,
        debt_just_cleared = justCleared,
    }
end

--- Phase 2：检查能否撕掉查封封条重启孵化楼 101 创业公司
---@param state table
---@return boolean ok, string reason, number cost
function StartupService.CanReopenOffice(state)
    local su = state.startup
    local db = state.debt_and_buffs
    local cost = 8000.0
    if not su.bankrupt_sealed then
        return false, "孵化楼 101 当前未被查封。", cost
    end
    if GameState.SafeNum(db.personal_debt, 0.0) > 0.5 then
        return false, string.format("需先还清个人连带债务（还剩 %s）才可撕封条重启。", GameState.FormatMoney(db.personal_debt)), cost
    end
    if state.resources.cash < cost then
        return false, string.format("东山再起押金需 %s，当前个人现金不足。", GameState.FormatMoney(cost)), cost
    end
    return true, string.format("债务已清零！可花费 %s 撕掉封条重启孵化楼 101！", GameState.FormatMoney(cost)), cost
end

--- Phase 2：撕掉查封封条重启创业公司
---@param state table
---@return boolean ok, string msg
function StartupService.ReopenOffice(state)
    local canReopen, reason, cost = StartupService.CanReopenOffice(state)
    if not canReopen then
        return false, reason
    end
    local su = state.startup
    local b = state.buildings

    state.resources.cash = state.resources.cash - cost
    su.bankrupt_sealed = false
    su.active = true
    su.mode = "bootstrap"
    su.vc_round = "none"
    su.vc_investor_name = ""
    su.has_personal_guarantee = false
    su.equity_player = 65.0
    su.equity_partner = 35.0
    su.equity_investor = 0.0
    su.cac_discount = 0.0
    su.valuation_mult = 1.0
    su.total_vc_raised = 0.0
    su.company_cash = cost + 0.0
    su.team_size = math.max(2, su.team_size)
    b.office_rented = true
    b.office_slots[1] = true
    b.office_bug_active = true

    GameState.AddMilestone(state, "office_reopened_comeback", "撕掉封条重开孵化楼 101")
    GameState.AddTimeline(state, string.format("带回夜市赚来的 %s 撕掉查封封条，孵化楼 101 东山再起！", GameState.FormatMoney(cost)), "startup")
    StartupService.RecalculateMetrics(state)
    return true, "封条已撕！孵化楼 101 重新亮灯，这一次稳扎稳打东山再起！"
end

--- Phase 3 预留：检查能否转型 2023 AI 一人公司 (OPC)
---@param state table
---@return boolean ok, string reason
function StartupService.CanPivotToOPC(state)
    if state.year < 2023 then
        return false, "需进入 2023 年后才可转型 AI 一人公司 (OPC)。"
    end
    if state.startup.pivoted_to_opc then
        return false, "当前已是 AI 一人公司 (OPC) 形态。"
    end
    return true, "可一键转型灵犀 AI 一人公司，大幅降低固定人力成本！"
end

--- Phase 3 预留：执行转型 AI 一人公司 (OPC)
---@param state table
---@return boolean ok, string msg
function StartupService.PivotToOPC(state)
    local canPiv, reason = StartupService.CanPivotToOPC(state)
    if not canPiv then
        return false, reason
    end
    local su = state.startup
    su.active = true
    su.route_id = "SU-11"
    su.company_name = "灵犀AI一人公司"
    su.industry_tag = "AI科技"
    su.mode = "bootstrap"
    su.pivoted_to_opc = true
    su.team_size = 1
    su.has_personal_guarantee = false
    su.bankrupt_sealed = false
    state.buildings.office_rented = true
    state.buildings.office_slots[1] = true
    state.buildings.office_slots[4] = true
    state.buildings.office_prototype_done = true
    GameState.UnlockProp(state, "Office_Slot4_AITerminal")
    GameState.AddMilestone(state, "opc_2023_pivot", "2023转型灵犀AI一人公司 (OPC)")
    GameState.AddTimeline(state, "把握 2023 AI 算力平权风口，一键转型为【灵犀AI一人公司 (OPC)】！", "startup")
    StartupService.RecalculateMetrics(state)
    return true, "转型成功！已升级为【灵犀AI一人公司 (OPC)】！"
end

--- 获取创业办公室汇总视图（供 HUD/弹窗使用）
---@param state table
---@return table
function StartupService.GetView(state)
    local b = state.buildings
    local su = state.startup
    local db = state.debt_and_buffs
    if su.active then
        StartupService.RecalculateMetrics(state)
    end
    local canRent, rentReason, rentCost = StartupService.CanRentOffice(state)
    local canPitchVc, pitchVcReason = StartupService.CanPitchTermSheet(state)
    local canReopen, reopenReason = StartupService.CanReopenOffice(state)
    local canPivotOpc, pivotOpcReason = StartupService.CanPivotToOPC(state)

    local slotsStatus = {}
    for idx = 1, 4 do
        local cfg = getSlotCfg(idx)
        local okB, reasonB, costB, paySrc = StartupService.CanBuildSlot(state, idx)
        slotsStatus[idx] = {
            slot = idx,
            name = cfg and cfg.name or ("槽位" .. tostring(idx)),
            built = (b.office_slots[idx] == true) or (idx == 1 and b.office_rented == true),
            can_build = okB,
            reason = reasonB,
            cost = costB,
            cost_text = GameState.FormatMoney(costB),
            pay_source = paySrc,
            unlock_year = cfg and cfg.unlock_year or nil,
        }
    end

    local safetyReserve = GameState.SafeNum(su.daily_burn, 300.0) * 3.0
    local canWithdraw = su.active and (not su.bankrupt_sealed) and (su.mode == "bootstrap")
        and (GameState.SafeNum(su.company_cash, 0.0) >= 3000.0 + safetyReserve)

    return {
        active = su.active == true,
        bp_signed = su.bp_signed == true,
        office_rented = b.office_rented == true,
        office_slots = b.office_slots,
        slots_status = slotsStatus,
        office_bug_active = b.office_bug_active == true,
        office_prototype_done = b.office_prototype_done == true,
        company_name = su.company_name,
        mode = su.mode,
        mode_label = (su.mode == "vc") and "融资扩张派" or "现金流派",
        company_cash = su.company_cash,
        company_cash_text = GameState.FormatMoney(su.company_cash),
        personal_cash = state.resources.cash,
        personal_cash_text = GameState.FormatMoney(state.resources.cash),
        valuation = su.valuation,
        valuation_text = GameState.FormatMoney(su.valuation),
        equity_player = su.equity_player,
        equity_partner = su.equity_partner,
        equity_investor = su.equity_investor,
        vc_round = su.vc_round,
        vc_investor_name = su.vc_investor_name or "",
        cac_discount = GameState.SafeNum(su.cac_discount, 0.0),
        has_personal_guarantee = su.has_personal_guarantee == true,
        pmf = math.floor(su.pmf + 0.5),
        cac = math.floor(su.cac + 0.5),
        ltv = math.floor(su.ltv + 0.5),
        ltv_cac_ratio = su.ltv_cac_ratio,
        unit_health = su.unit_health,
        daily_burn = su.daily_burn,
        runway_days = su.runway_days,
        runway_alert = su.runway_alert == true,
        can_rent = canRent,
        rent_reason = rentReason,
        rent_cost = rentCost,
        rent_cost_text = GameState.FormatMoney(rentCost),
        can_pitch_vc = canPitchVc,
        pitch_vc_reason = pitchVcReason,
        term_sheets = StartupService.GetTermSheets(state),
        pivoted_to_opc = su.pivoted_to_opc == true,
        can_pivot_opc = canPivotOpc == true,
        pivot_opc_reason = pivotOpcReason,
        bankrupt_sealed = su.bankrupt_sealed == true,
        was_bankrupt = db.was_bankrupt == true,
        personal_debt = db.personal_debt,
        personal_debt_text = GameState.FormatMoney(db.personal_debt),
        debt_initial = db.debt_initial,
        debt_paid = db.debt_paid,
        debt_cleared = db.debt_cleared == true,
        buff_demotion_strike = db.buff_demotion_strike == true,
        can_reopen = canReopen,
        reopen_reason = reopenReason,
        can_withdraw_dividend = canWithdraw,
        has_xiaoman = StartupService.HasChenXiaoman(state),
        research_speed_mult = StartupService.GetResearchSpeedMult(state),
    }
end

return StartupService
