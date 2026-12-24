--- 3D 实时创业公司核心服务：极光咖啡馆签纸巾 BP、租孵化楼 101 首工位 (¥8,000)、周子杰工位 Bug 气泡触发与拍肩解 Bug 跑通原型 v0.1 (+¥2,500)
--- 同时完整保留 Phase 2 现金流/融资双轨、现金跑道红警与 2023 AI 一人公司 (OPC) 转型接口
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，金额统一半角 ¥/元
local GameState = require("core.GameState")
local Economy = require("core.Economy")
local BlueprintTreeService = require("core.BlueprintTreeService")
local LifeDimensionService = require("core.LifeDimensionService")
local EraSynergyService = require("core.EraSynergyService")
local MemoryService = require("core.MemoryService")

-- Sprint 2A Kill List：告别无名打工表格，核心岗位全部升级为具名核心伙伴/外援（100% 保留既有 id 兼容 Bot 与存档）
local EMPLOYEE_CANDIDATES = {
    {
        id = "emp_fullstack",
        npc_id = "zhou_zijie",
        portrait_key = "npc_zhou_zijie",
        name = "周子杰",
        role = "技术合伙人 · 全栈主程",
        hire_cost = 4000.0,
        daily_salary = 320.0,
        skill = 78,
        pmf_bonus = 0.12,
        income_bonus = 0.08,
        desc = "撕掉大厂 offer 陪你熬通宵，扛起核心架构与原型迭代（PMF +12% / 营收 +8%）。",
    },
    {
        id = "emp_growth",
        npc_id = "chen_xiaoman",
        portrait_key = "npc_chen_xiaoman",
        name = "陈小满",
        role = "1 号增长伙伴 · 运营主理",
        hire_cost = 3500.0,
        daily_salary = 280.0,
        skill = 74,
        pmf_bonus = 0.08,
        income_bonus = 0.14,
        desc = "从雨夜发传单干到私域操盘，最懂低成本留存转化（营收 +14% / PMF +8%）。",
    },
    {
        id = "emp_designer",
        npc_id = "a_qi",
        portrait_key = "npc_a_qi",
        name = "阿柒",
        role = "特邀视觉顾问 · 爆款操盘",
        hire_cost = 3000.0,
        daily_salary = 250.0,
        skill = 72,
        pmf_bonus = 0.10,
        income_bonus = 0.06,
        desc = "扛着镜头把南门烟火拍上热搜，拉升品牌破圈与口碑（PMF +10% / 营收 +6%）。",
    },
    {
        id = "emp_ai_ops",
        npc_id = "lu_zhiyuan",
        portrait_key = "npc_lu_zhiyuan",
        name = "陆志远",
        role = "出海与 AI 战略外援",
        hire_cost = 6000.0,
        daily_salary = 420.0,
        skill = 88,
        pmf_bonus = 0.16,
        income_bonus = 0.18,
        desc = "脱下大厂长衫入伙实战，打通 AI 提效与跨境增长（PMF +16% / 营收 +18%）。",
    },
}

---@param state table|nil
---@return number payroll, number pmfBonus, number incomeBonus
local function calcEmployeeTotals(state)
    local su = state and state.startup
    local emps = (type(su) == "table" and type(su.employees) == "table") and su.employees or {}
    local payroll = 0.0
    local pmfBonus = 0.0
    local incomeBonus = 0.0
    for i = 1, #emps do
        local e = emps[i]
        if type(e) == "table" then
            local loyaltyMult = GameState.Clamp(GameState.SafeNum(e.loyalty, 80.0) / 80.0, 0.65, 1.20)
            payroll = payroll + GameState.SafeNum(e.daily_salary, 260.0)
            pmfBonus = pmfBonus + GameState.SafeNum(e.pmf_bonus, 0.08) * loyaltyMult
            incomeBonus = incomeBonus + GameState.SafeNum(e.income_bonus, 0.08) * loyaltyMult
        end
    end
    return payroll, pmfBonus, incomeBonus
end

---@param state table|nil
---@param key string
---@return number
local function getEraBranchBonus(state, key)
    if type(state) ~= "table" or type(state.era_branches) ~= "table" then
        return 0.0
    end
    local sum = 0.0
    for _, b in pairs(state.era_branches) do
        if type(b) == "table" and type(b.bonuses) == "table" and type(b.bonuses[key]) == "number" then
            sum = sum + b.bonuses[key]
        end
    end
    return sum
end

---@class StartupService
local StartupService = {}

StartupService.DEMOTION_BUFF_DAYS = 3

---@param su table|nil
---@return boolean
local function hasRaisedVc(su)
    return type(su) == "table" and type(su.vc_round) == "string" and su.vc_round ~= "" and su.vc_round ~= "none"
end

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

    local synMults = EraSynergyService.ComputeMultipliers(state)
    local baseCac = isOpc and 24.0 or 60.0
    local cacDiscount = GameState.Clamp(GameState.SafeNum(su.cac_discount, 0.0) + GameState.SafeNum(synMults.cac_discount_add, 0.0), 0.0, 0.65)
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

    -- 每日团队薪资与运营固定开销（随 team_size 与 Economy.Scale 增长，让跑道成为真实约束）
    local teamSize = math.max(1, math.floor(GameState.SafeNum(su.team_size, 2)))
    local salaryScale = Economy.GetScaleFactor(state.year, "salary")
    local costScale = Economy.GetScaleFactor(state.year, "cost")
    local b = state.buildings or {}
    local slots = (type(b.office_slots) == "table") and b.office_slots or {}
    local dailyBurn = 0.0
    local empPayroll = calcEmployeeTotals(state)
    if isOpc then
        dailyBurn = 160.0 * salaryScale + empPayroll
    else
        local perPersonSalary = isVc and 380.0 or 260.0
        local infraOverhead = 140.0 + (slots[3] == true and 220.0 or 0.0) + (slots[4] == true and 180.0 or 0.0)
        local vcExpansionBurn = 0.0
        if isVc then
            vcExpansionBurn = (su.vc_round == "series_a") and 1400.0 or 450.0
        end
        -- 若已通过员工系统显式聘用员工，其薪资按 empPayroll 计入，基础创始团队按 2 人计，避免重复叠加
        local coreFounders = math.max(1, math.min(teamSize, 2))
        local extraTeam = math.max(0, teamSize - coreFounders - ((type(su.employees) == "table") and #su.employees or 0))
        dailyBurn = (perPersonSalary * (coreFounders + extraTeam)) * salaryScale + empPayroll + (infraOverhead + vcExpansionBurn) * costScale
    end
    local burnRed = GameState.Clamp(GameState.SafeNum(synMults.burn_reduction, 0.0), 0.0, 0.35)
    if burnRed > 0.001 then
        dailyBurn = dailyBurn * (1.0 - burnRed)
    end
    su.daily_burn = math.floor(dailyBurn + 0.5) + 0.0
    if dailyBurn <= 0.0 then
        su.runway_days = 99.0
        su.runway_alert = false
    else
        local days = math.max(0.0, su.company_cash / dailyBurn)
        su.runway_days = math.floor(days * 10.0 + 0.5) / 10.0
        su.runway_alert = (su.runway_days <= 3.0)
    end

    if su.bankrupt_sealed then
        su.valuation = 0.0
        return
    end

    local vcMult = GameState.GetVcMultiplier(state.year, su.industry_tag)
    local sheetValMult = math.max(0.5, GameState.SafeNum(su.valuation_mult, 1.0))
    local capBase = (b.office_prototype_done == true and 80000.0 or 35000.0) * cpi
    if slots[3] == true then
        capBase = capBase + 40000.0 * cpi
    end
    if slots[4] == true then
        capBase = capBase + 120000.0 * cpi
    end
    local pmfFactor = 0.25 + (pmf / 100.0) * 1.25
    local roundMult = 1.0
    if su.vc_round == "series_a" then
        roundMult = 2.8
    elseif su.vc_round == "angel" then
        roundMult = 1.6
    end
    if isOpc then
        roundMult = math.max(roundMult, 1.8)
    end
    local healthMult = 1.0
    if su.runway_alert then
        healthMult = 0.65
    elseif su.unit_health == "red" then
        healthMult = 0.80
    elseif su.unit_health == "green" then
        healthMult = 1.15
    end
    local officeIncomeBonus = BlueprintTreeService.GetBonus(state, "office_income_mult") + getEraBranchBonus(state, "office_income_mult_add")
    local computedVal = capBase * pmfFactor * roundMult * vcMult * sheetValMult * healthMult * (1.0 + officeIncomeBonus * 0.5)
    su.valuation = math.max(0.0, math.floor(computedVal + 0.5)) + 0.0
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

---@param state table|nil
---@return boolean
local function hasAiTrackOfficeGrant(state)
    if type(state) ~= "table" then
        return false
    end
    if type(state.quests) == "table" and type(state.quests.flags) == "table"
        and state.quests.flags.ai_track_office_grant == true then
        return true
    end
    return GameState.HasFlag(state, "ai_track_office_grant")
end

--- 检查能否租下孵化楼 101 首工位（2015 经典 ¥8,000，2024 AI 创客补贴 ¥4,000）
---@param state table
---@return boolean ok, string reason, number cost
function StartupService.CanRentOffice(state)
    local cfg = getStartupCfg()
    local baseCost = GameState.SafeNum(cfg.office_lease_cost, 8000.0)
    local cost = Economy.Scale(baseCost, state and state.year or 2015, "cost")
    local hasGrant = hasAiTrackOfficeGrant(state)
    if hasGrant then
        cost = 4000.0
    end
    if state.buildings.office_rented then
        return false, "孵化楼 101 办公室已租下。", cost
    end
    if state.resources.cash < cost then
        return false, string.format("租下孵化楼 101 首工位需押金 %s，当前现金不足。", GameState.FormatMoney(cost)), cost
    end
    if hasGrant then
        return true, string.format("享青年创客补贴，仅需 %s 即可租下孵化楼 101 首工位！", GameState.FormatMoney(cost)), cost
    end
    return true, string.format("可花费 %s 租下孵化楼 101 创始双屏工位！", GameState.FormatMoney(cost)), cost
end

--- MQ_09 第一步：租下孵化楼 101 首工位（-¥8,000 / 创客补贴 -¥4,000），周子杰入驻并触发首个 Bug 气泡
---@param state table
---@return boolean ok, string msg
function StartupService.RentOffice(state)
    local canRent, reason, cost = StartupService.CanRentOffice(state)
    if not canRent then
        return false, reason
    end

    local b = state.buildings
    local su = state.startup
    local hasGrant = hasAiTrackOfficeGrant(state)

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
    su.company_cash = math.max(cost, hasGrant and 8000.0 or cost) + 0.0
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

--- 扣除研发/解 Bug 动作体力（开启 2023+ AI 自动替回时真实减免 20% 体力消耗，至少省 1 点）
---@param state table
---@param baseCost number
---@return number effectiveCost, number savedAmount
function StartupService.ApplyActionStaminaCost(state, baseCost)
    local eff, saved = GameState.CalcEffectiveStaminaCost(state, baseCost)
    if eff > 0.0 and type(state) == "table" and type(state.resources) == "table" then
        state.resources.stamina = GameState.Clamp(
            GameState.SafeNum(state.resources.stamina, 0.0) - eff,
            0.0,
            GameState.SafeNum(state.resources.stamina_max, 100.0)
        )
    end
    return eff, saved
end

--- 计算夜市高口碑（>=70）每日反哺创业公司的种子用户回款（强化夜市 <-> 创业双向飞轮）
---@param state table|nil
---@param dayRatio? number 默认 1.0（按当日真实经过时长比例折算）
---@return number dividend
function StartupService.CalcStallReputationDividend(state, dayRatio)
    if type(state) ~= "table" or type(state.buildings) ~= "table" or type(state.startup) ~= "table" then
        return 0.0
    end
    local b = state.buildings
    local su = state.startup
    if (not b.office_rented) or (not su.active) or su.bankrupt_sealed then
        return 0.0
    end
    if math.floor(GameState.SafeNum(b.stall_level, 0)) < 1 then
        return 0.0
    end
    local shopRep = GameState.SafeNum(state.stall and state.stall.reputation_shop, 0.0)
    local globalRep = GameState.SafeNum(state.resources and state.resources.reputation, 0.0)
    local bestRep = math.max(shopRep, globalRep)
    if bestRep < 70.0 then
        return 0.0
    end
    local ratio = GameState.Clamp(GameState.SafeNum(dayRatio, 1.0), 0.20, 1.0)
    local eraMult = GameState.GetDaySettlementMult(state.year)
    local basePerDay = (160.0 + (bestRep - 70.0) * 8.0) * (eraMult / 6.0)
    local incMult = StartupService.GetOfficeIncomeMult(state)
    return math.floor(basePerDay * incMult * ratio + 0.5) + 0.0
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
    local staminaCost, aiStaminaSaved = StartupService.ApplyActionStaminaCost(state, 4.0)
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
        stamina_cost = staminaCost,
        ai_stamina_saved = aiStaminaSaved,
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
    local scaledCost = Economy.Scale(cfg.cost, state and state.year or 2015, "cost")
    if state.startup and state.startup.bankrupt_sealed then
        return false, "办公室已查封，请先还清债务并撕封条重启。", scaledCost, "company"
    end
    if not state.buildings.office_rented then
        return false, "请先租下孵化楼 101 首工位。", scaledCost, "personal"
    end
    if state.buildings.office_slots[idx] == true then
        return false, string.format("槽位 %d【%s】已建成。", idx, cfg.name), 0.0, "company"
    end
    if cfg.unlock_year and state.year < cfg.unlock_year then
        return false, string.format("【%s】需进入 %d 年后解锁。", cfg.name, math.floor(cfg.unlock_year)), scaledCost, "company"
    end
    if idx == 4 and state.debt_and_buffs and GameState.SafeNum(state.debt_and_buffs.personal_debt, 0.0) > 0.5 then
        return false, string.format("尚有未清偿个人连带债务 %s，需先还清债务方可建造灵犀 AI 终端并转型 OPC。", GameState.FormatMoney(state.debt_and_buffs.personal_debt)), scaledCost, "company"
    end
    if idx == 4 and type(state.quests) == "table" and type(state.quests.states) == "table"
        and state.quests.states["MQ24_05"] == "ACTIVE" and StartupService.CanPivotToOPC(state) then
        return true, "点亮灵犀 AI 全息终端舱并启动一人公司 (OPC)（创客算力首期免租）！", 0.0, "company"
    end
    local su = state.startup
    local companyCash = (su and su.active and not su.bankrupt_sealed) and GameState.SafeNum(su.company_cash, 0.0) or 0.0
    if companyCash >= scaledCost then
        return true, string.format("从公司专户支取 %s 建造【%s】！", GameState.FormatMoney(scaledCost), cfg.name), scaledCost, "company"
    end
    if state.resources.cash >= scaledCost then
        return true, string.format("个人垫资 %s 建造【%s】！", GameState.FormatMoney(scaledCost), cfg.name), scaledCost, "personal"
    end
    return false, string.format("建造【%s】需要 %s（公司与个人现金均不足）。", cfg.name, GameState.FormatMoney(scaledCost)), scaledCost, "company"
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
    if idx == 4 and type(state.quests) == "table" and type(state.quests.states) == "table"
        and state.quests.states["MQ24_05"] == "ACTIVE" and StartupService.CanPivotToOPC(state) then
        return StartupService.PivotToOPC(state)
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

--- 获取孵化楼当前研发与产出增速倍率（陈小满 1.35x × 蓝图研发/时代持久分支/员工 PMF 增速）
---@param state table
---@return number
function StartupService.GetResearchSpeedMult(state)
    local base = StartupService.HasChenXiaoman(state) and 1.35 or 1.0
    local _, empPmfBonus = calcEmployeeTotals(state)
    local pmfBonus = BlueprintTreeService.GetBonus(state, "pmf_mult") + getEraBranchBonus(state, "pmf_mult_add") + empPmfBonus
    local synMults = EraSynergyService.ComputeMultipliers(state)
    return base * (1.0 + math.max(0.0, pmfBonus)) * GameState.SafeNum(synMults.pmf_rate_mult, 1.0)
end

--- 获取办公室日结营收综合倍率（蓝图研发 + 时代持久分支 + 员工技能 + 陆志远 L1 背书 + 词条盘飞轮连乘）
---@param state table
---@return number
function StartupService.GetOfficeIncomeMult(state)
    local _, _, empIncomeBonus = calcEmployeeTotals(state)
    local luPerk = LifeDimensionService.GetPassivePerkBonus(state, "office_income_mult")
    local bonus = BlueprintTreeService.GetBonus(state, "office_income_mult")
        + getEraBranchBonus(state, "office_income_mult_add")
        + empIncomeBonus
        + luPerk
    local synMults = EraSynergyService.ComputeMultipliers(state)
    return (1.0 + math.max(0.0, bonus)) * GameState.SafeNum(synMults.office_income_mult, 1.0)
end

--- L3 员工系统：获取当前已聘员工与可招候选人面板视图
---@param state table
---@return table { hired: table[], candidates: table[], max_slots: integer, daily_payroll: number }
function StartupService.GetEmployeePanel(state)
    local su = state and state.startup or {}
    local b = state and state.buildings or {}
    local slots = type(b.office_slots) == "table" and b.office_slots or {}
    local builtSlots = 0
    for i = 1, 4 do
        if slots[i] == true then
            builtSlots = builtSlots + 1
        end
    end
    local maxSlots = math.min(4, math.max(2, builtSlots + 1))
    local year = math.floor(GameState.SafeNum(state and state.year, 2015))
    local hiredRaw = type(su.employees) == "table" and su.employees or {}
    local hiredMap = {}
    local hired = {}
    local payroll = 0.0
    for i = 1, #hiredRaw do
        local e = hiredRaw[i]
        if type(e) == "table" and type(e.id) == "string" then
            hiredMap[e.id] = true
            local sal = GameState.SafeNum(e.daily_salary, 260.0)
            payroll = payroll + sal
            table.insert(hired, {
                id = e.id,
                npc_id = e.npc_id,
                portrait_key = e.portrait_key,
                name = e.name or e.id,
                role = e.role or "核心伙伴",
                daily_salary = sal,
                daily_salary_text = GameState.FormatMoney(sal),
                skill = math.floor(GameState.SafeNum(e.skill, 70)),
                loyalty = math.floor(GameState.SafeNum(e.loyalty, 80)),
            })
        end
    end

    local candidates = {}
    local companyCash = (su.active == true and su.bankrupt_sealed ~= true) and GameState.SafeNum(su.company_cash, 0.0) or 0.0
    local personalCash = GameState.SafeNum(state and state.resources and state.resources.cash, 0.0)
    local companyReady = (su.active == true) and (su.bankrupt_sealed ~= true)
    local hasFreeSlot = (#hired < maxSlots)
    for i = 1, #EMPLOYEE_CANDIDATES do
        local c = EMPLOYEE_CANDIDATES[i]
        if not hiredMap[c.id] then
            local hireCost = Economy.Scale(c.hire_cost, year, "cost")
            local dailySal = Economy.Scale(c.daily_salary, year, "salary")
            local paySrc = (companyCash >= hireCost) and "company" or ((personalCash >= hireCost) and "personal" or "none")
            local canHire = companyReady and hasFreeSlot and (paySrc ~= "none")
            table.insert(candidates, {
                id = c.id,
                npc_id = c.npc_id,
                portrait_key = c.portrait_key,
                name = c.name,
                role = c.role,
                hire_cost = hireCost,
                hire_cost_text = GameState.FormatMoney(hireCost),
                daily_salary = dailySal,
                daily_salary_text = GameState.FormatMoney(dailySal),
                skill = c.skill,
                desc = c.desc,
                can_hire = canHire,
                pay_source = paySrc,
            })
        end
    end

    return {
        hired = hired,
        candidates = candidates,
        max_slots = maxSlots,
        daily_payroll = math.floor(payroll + 0.5) + 0.0,
        daily_payroll_text = GameState.FormatMoney(payroll),
    }
end

--- L3 员工系统：招募新员工（优先公司专户出资，不足回落个人现金）
---@param state table
---@param empId string
---@return boolean ok, string msg
function StartupService.HireEmployee(state, empId)
    if type(state) ~= "table" or type(state.startup) ~= "table" then
        return false, "状态未初始化。"
    end
    local su = state.startup
    if not su.active or su.bankrupt_sealed then
        return false, "需先在孵化楼 101 正常经营公司方可招聘员工。"
    end
    if type(su.employees) ~= "table" then
        su.employees = {}
    end
    local panel = StartupService.GetEmployeePanel(state)
    if #panel.hired >= panel.max_slots then
        return false, string.format("当前工位编制已满（%d/%d），扩建办公室槽位可提升人数上限。", #panel.hired, panel.max_slots)
    end
    local picked = nil
    local rawDef = nil
    for i = 1, #panel.candidates do
        if panel.candidates[i].id == empId then
            picked = panel.candidates[i]
            break
        end
    end
    for i = 1, #EMPLOYEE_CANDIDATES do
        if EMPLOYEE_CANDIDATES[i].id == empId then
            rawDef = EMPLOYEE_CANDIDATES[i]
            break
        end
    end
    if not picked or not rawDef then
        return false, "该候选人不存在或已在职。"
    end

    local paySrc = "company"
    if GameState.SafeNum(su.company_cash, 0.0) >= picked.hire_cost then
        su.company_cash = su.company_cash - picked.hire_cost
    elseif GameState.SafeNum(state.resources.cash, 0.0) >= picked.hire_cost then
        state.resources.cash = state.resources.cash - picked.hire_cost
        paySrc = "personal"
    else
        return false, string.format("招募【%s】需要 %s，公司专户与个人现金均不足。", picked.name, picked.hire_cost_text)
    end

    table.insert(su.employees, {
        id = picked.id,
        npc_id = rawDef.npc_id,
        portrait_key = rawDef.portrait_key,
        name = picked.name,
        role = picked.role,
        daily_salary = picked.daily_salary,
        skill = picked.skill,
        loyalty = 80,
        pmf_bonus = rawDef.pmf_bonus,
        income_bonus = rawDef.income_bonus,
    })
    su.team_size = math.max(math.floor(GameState.SafeNum(su.team_size, 2)), 2 + #su.employees)
    StartupService.RecalculateMetrics(state)
    local srcLabel = (paySrc == "company") and "公司专户" or "个人现金"
    GameState.AddTimeline(state, string.format("从%s支付 %s 招募【%s·%s】入职孵化楼 101！", srcLabel, picked.hire_cost_text, picked.name, picked.role), "startup")
    return true, string.format("招募成功！【%s·%s】已入职（日薪 %s）。", picked.name, picked.role, picked.daily_salary_text)
end

--- L3 员工系统：解雇员工（降低其余成员忠诚度与合伙人信任）
---@param state table
---@param empId string
---@return boolean ok, string msg
function StartupService.FireEmployee(state, empId)
    if type(state) ~= "table" or type(state.startup) ~= "table" or type(state.startup.employees) ~= "table" then
        return false, "当前无在职员工。"
    end
    local su = state.startup
    local idx = nil
    local removed = nil
    for i = 1, #su.employees do
        if su.employees[i] and su.employees[i].id == empId then
            idx = i
            removed = su.employees[i]
            break
        end
    end
    if not idx or not removed then
        return false, "未找到该在职员工。"
    end
    table.remove(su.employees, idx)
    for i = 1, #su.employees do
        if type(su.employees[i]) == "table" then
            su.employees[i].loyalty = math.max(20, math.floor(GameState.SafeNum(su.employees[i].loyalty, 80) - 12))
        end
    end
    if su.cofounder then
        su.cofounder.trust = GameState.Clamp(GameState.SafeNum(su.cofounder.trust, 78.0) - 4.0, 0.0, 100.0)
    end
    su.team_size = math.max(2, 2 + #su.employees)
    StartupService.RecalculateMetrics(state)
    GameState.AddTimeline(state, string.format("优化调整团队架构，解雇【%s·%s】，团队士气略有波动。", removed.name or empId, removed.role or "员工"), "startup")
    return true, string.format("已解雇【%s】（剩余员工忠诚度 -12，日烧钱已重新核算）。", removed.name or empId)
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

        -- 办公室收入统一在 TimeCycleManager.FinishDay 按当日经过时长比例单口结算，此处不再实时双算入账

        if b.office_prototype_done then
            local bugInterval = 45.0 * (1.0 + BlueprintTreeService.GetBonus(state, "bug_interval_mult"))
            b.office_pmf_timer = GameState.SafeNum(b.office_pmf_timer, 0.0) + step * speedMult
            if b.office_pmf_timer >= bugInterval then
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

--- Phase 2：检查能否切换创业战略模式（签过任意融资后锁定 vc，禁止切回 bootstrap）
---@param state table
---@param mode string
---@return boolean ok, string reason
function StartupService.CanSwitchMode(state, mode)
    if type(state) ~= "table" or type(state.startup) ~= "table" then
        return false, "当前尚未激活创业公司。"
    end
    if not state.startup.active or state.startup.bankrupt_sealed then
        return false, "当前尚未激活创业公司（或办公室已查封）。"
    end
    if mode ~= "bootstrap" and mode ~= "vc" then
        return false, "无效的创业战略模式。"
    end
    if mode == "bootstrap" and hasRaisedVc(state.startup) then
        return false, "签署外部融资后已锁定股权融资模式，不可切回现金流派。"
    end
    return true, ""
end

--- Phase 2：切换现金流派 ("bootstrap") vs 融资扩张派 ("vc")
---@param state table
---@param mode string
---@return boolean ok, string msg
function StartupService.SetMode(state, mode)
    local canSwitch, reason = StartupService.CanSwitchMode(state, mode)
    if not canSwitch then
        return false, reason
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
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    if type(roundCfg) == "table" and type(roundCfg.offers) == "table" then
        for i = 1, #roundCfg.offers do
            local off = roundCfg.offers[i]
            local kpiTarget = math.floor(GameState.SafeNum(off.kpi_target_pmf, (roundId == "angel") and 50 or 82))
            local rawDeadline = math.floor(GameState.SafeNum(off.kpi_deadline_year, curYear + 2))
            local kpiDeadline = math.max(rawDeadline, curYear + 1)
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
                kpi_target_pmf = kpiTarget,
                kpi_deadline_year = kpiDeadline,
                kpi_desc = string.format("%d年前 PMF≥%d%%", kpiDeadline, kpiTarget),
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

--- Phase 2：签署选定的 Term Sheet（P0-06：强校验 CanPitchTermSheet 资格与精确方案 ID，严禁越级或静默强签 sheets[1]）
---@param state table
---@param sheetId string|integer
---@return boolean ok, string msg
function StartupService.AcceptTermSheet(state, sheetId)
    local su = state.startup
    local canPitch, pitchReason = StartupService.CanPitchTermSheet(state)
    if not canPitch then
        return false, pitchReason
    end
    if sheetId == nil or sheetId == "" then
        return false, "请明确选择一份融资 Term Sheet 方案。"
    end
    local sheets = StartupService.GetTermSheets(state)
    local picked = nil
    if type(sheetId) == "number" then
        local idx = math.floor(sheetId)
        if idx >= 1 and idx <= #sheets then
            picked = sheets[idx]
        end
    elseif type(sheetId) == "string" then
        for i = 1, #sheets do
            if sheets[i].id == sheetId then
                picked = sheets[i]
                break
            end
        end
    end
    if not picked then
        return false, "未找到指定的融资方案，请重新选择。"
    end
    if picked.eligible ~= true then
        return false, picked.locked_reason or "当前尚未满足该融资轮次的门槛要求。"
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
    su.vc_kpi_target_pmf = GameState.SafeNum(picked.kpi_target_pmf, (picked.round_id == "series_a") and 82.0 or 50.0)
    su.vc_kpi_deadline_year = math.floor(GameState.SafeNum(picked.kpi_deadline_year, math.floor(GameState.SafeNum(state.year, 2015)) + 2))
    su.vc_kpi_checked = false
    su.vc_kpi_breached = false

    if picked.has_personal_guarantee == true then
        MemoryService.Record(state, "MEM_2015_GAMBLE_TERM", { year = state.year })
        MemoryService.RecordDeed(state, "deed_gamble_termsheet_" .. tostring(picked.round_id), {
            year = math.floor(GameState.SafeNum(state.year, 2015)),
            label = string.format("签下【%s】连带回购对赌条款", picked.investor_name or "资方"),
            priceText = string.format("+%s (押上身家)", picked.amount_text or "融资"),
            roastNote = "高估值的红酒很甜，底页那行连带字样很烫手。",
            scarId = "SCAR_GAMBLE_SOUL",
            tag = "伤疤",
        })
    end

    GameState.AddMilestone(state, "vc_" .. picked.round_id, string.format("完成%s（%s）", picked.round_name or "融资", picked.investor_name))
    GameState.AdjustNpcRelation(state, "gu_mingchuan", 15, "签署 Term Sheet 推进公司扩张")
    GameState.AddTimeline(state, string.format("与【%s】签署%s，%s 注入公司专户（出让 %.0f%% 股权，对赌 %d年前 PMF≥%d%%）！", picked.investor_name, picked.round_name or "融资协议", picked.amount_text, picked.dilution, su.vc_kpi_deadline_year, math.floor(su.vc_kpi_target_pmf)), "startup")
    StartupService.RecalculateMetrics(state)
    return true, string.format("签约成功！%s 已注入公司专户（稀释 %.0f%%，对赌 %d年前 PMF≥%d%%）。", picked.amount_text, picked.dilution, su.vc_kpi_deadline_year, math.floor(su.vc_kpi_target_pmf))
end

--- 检查融资对赌 KPI 考核（到期时由跨年或日结自动触发，未达标扣除公司现金并触发信用预警）
---@param state table
---@return table kpiOut { checked: boolean, passed: boolean, breached: boolean, penalty_cash: number, bankrupt_triggered: boolean, message: string|nil }
function StartupService.CheckVcKpi(state)
    local empty = { checked = false, passed = false, breached = false, penalty_cash = 0.0, bankrupt_triggered = false, message = nil }
    if type(state) ~= "table" or type(state.startup) ~= "table" then
        return empty
    end
    local su = state.startup
    if (not su.active) or su.bankrupt_sealed or (not hasRaisedVc(su)) or su.vc_kpi_checked == true then
        return empty
    end
    local deadline = math.floor(GameState.SafeNum(su.vc_kpi_deadline_year, 0))
    local targetPmf = GameState.SafeNum(su.vc_kpi_target_pmf, 0.0)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    if deadline <= 0 or targetPmf <= 0.0 or curYear < deadline then
        return empty
    end

    su.vc_kpi_checked = true
    local curPmf = GameState.SafeNum(su.pmf, 0.0)
    if curPmf >= targetPmf then
        su.vc_kpi_breached = false
        su.valuation_mult = math.min(2.2, GameState.SafeNum(su.valuation_mult, 1.0) + 0.10)
        state.resources.reputation = GameState.Clamp(state.resources.reputation + 8.0, 0.0, 100.0)
        local msg = string.format("融资对赌 KPI 达标（PMF %d%% ≥ %d%%）！投资人追加信任，声望 +8。", math.floor(curPmf + 0.5), math.floor(targetPmf + 0.5))
        GameState.AddTimeline(state, msg, "startup")
        StartupService.RecalculateMetrics(state)
        return { checked = true, passed = true, breached = false, penalty_cash = 0.0, bankrupt_triggered = false, message = msg }
    end

    -- 未达标：触发对赌违约扣款与信用警报
    su.vc_kpi_breached = true
    local curCash = math.max(0.0, GameState.SafeNum(su.company_cash, 0.0))
    local penaltyRatio = (su.has_personal_guarantee == true) and 0.25 or 0.15
    local penalty = math.floor(curCash * penaltyRatio + 0.5)
    if su.has_personal_guarantee == true and curCash > 0.0 then
        penalty = math.floor(math.min(curCash, math.max(penalty, 15000.0)) + 0.5)
    end
    su.company_cash = math.max(0.0, curCash - penalty)
    su.valuation_mult = math.max(0.60, GameState.SafeNum(su.valuation_mult, 1.0) - 0.20)
    state.resources.reputation = GameState.Clamp(state.resources.reputation - 10.0, 0.0, 100.0)

    local bankruptTriggered = false
    if su.company_cash <= 0.5 and penalty > 0.0 then
        local okBk = StartupService.TriggerBankruptcy(state, { reason = "未达成融资对赌 KPI 引发资金链断裂" })
        bankruptTriggered = (okBk == true)
    else
        StartupService.RecalculateMetrics(state)
    end

    local msg = string.format(
        "【对赌违约】%d年考核未达标（PMF %d%% < %d%%），扣除公司违约金 %s，声望 -10！",
        deadline,
        math.floor(curPmf + 0.5),
        math.floor(targetPmf + 0.5),
        GameState.FormatMoney(penalty)
    )
    GameState.AddTimeline(state, msg, "startup")
    return {
        checked = true,
        passed = false,
        breached = true,
        penalty_cash = penalty + 0.0,
        bankrupt_triggered = bankruptTriggered,
        message = msg,
    }
end

--- 获取融资对赌 KPI 状态摘要（供 UI 展示）
---@param state table
---@return string
function StartupService.GetVcKpiSummary(state)
    local su = state and state.startup
    if type(su) ~= "table" or not hasRaisedVc(su) then
        return ""
    end
    local deadline = math.floor(GameState.SafeNum(su.vc_kpi_deadline_year, 0))
    local target = math.floor(GameState.SafeNum(su.vc_kpi_target_pmf, 0.0) + 0.5)
    if deadline <= 0 or target <= 0 then
        return ""
    end
    if su.vc_kpi_checked == true then
        if su.vc_kpi_breached == true then
            return string.format("对赌 KPI 未达标（%d年目标 PMF≥%d%% · 违约预警）", deadline, target)
        end
        return string.format("对赌 KPI 已达标（PMF≥%d%%）", target)
    end
    local curPmf = math.floor(GameState.SafeNum(su.pmf, 0.0) + 0.5)
    return string.format("对赌 KPI：%d年前 PMF≥%d%%（当前 %d%%）", deadline, target, curPmf)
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
    if hasRaisedVc(su) then
        return false, "已签署外部融资协议，融资款专款专用，不可直接分红提现。"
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
    local debtRatio = GameState.SafeNum(bkCfg.debt_ratio, 0.35)
    local debtMin = GameState.SafeNum(bkCfg.debt_min, 40000.0)
    local debtCap = GameState.SafeNum(bkCfg.debt_cap, 250000.0)

    local hadGuarantee = (su.has_personal_guarantee == true)
    local debtAdded = 0.0
    if hadGuarantee then
        if opts and type(opts.custom_debt) == "number" and opts.custom_debt >= 0 then
            debtAdded = math.floor(opts.custom_debt + 0.5) + 0.0
        else
            local baseRef = math.max(GameState.SafeNum(su.total_vc_raised, 0.0), 120000.0)
            debtAdded = GameState.Clamp(math.floor(baseRef * debtRatio + 0.5), debtMin, debtCap)
        end
    end

    su.bankrupt_sealed = true
    su.active = false
    su.runway_alert = false
    su.company_cash = 0.0
    su.valuation = 0.0
    su.runway_days = 0.0
    su.pivoted_to_opc = false
    su.employees = {}
    su.team_size = 1
    su.bankrupt_count = math.floor(GameState.SafeNum(su.bankrupt_count, 0)) + 1
    b.office_bug_active = false

    db.was_bankrupt = true
    db.buff_demotion_strike = true
    db.buff_demotion_days_left = StartupService.DEMOTION_BUFF_DAYS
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
        and string.format("孵化楼已查封！因连带担保背负 %s 债务，【降维打击】已激活（限时%d天/还清即止：提速30%%/单价+20%%/进货9折），回夜市摆摊翻身吧！", GameState.FormatMoney(debtAdded), StartupService.DEMOTION_BUFF_DAYS)
        or string.format("孵化楼已查封！幸亏没签个人连带担保，零个人负债轻装清盘，【降维打击】已激活（限时%d天），回夜市再攒东山资金！", StartupService.DEMOTION_BUFF_DAYS)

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
    -- P1-02：严格向下取整并夹紧 >= 0，避免小数 cash (如 100.6) 四舍五入扣成负数
    local paid = math.floor(math.min(reqAmt, maxPayable))
    if paid < 1 then
        return false, "个人现金不足，暂无法还款。", nil
    end

    state.resources.cash = math.max(0.0, state.resources.cash - paid)
    db.personal_debt = math.max(0.0, curDebt - paid)
    db.debt_paid = GameState.SafeNum(db.debt_paid, 0.0) + paid

    local justCleared = false
    if db.personal_debt <= 0.5 then
        db.personal_debt = 0.0
        db.debt_cleared = true
        db.buff_demotion_strike = false
        db.buff_demotion_days_left = 0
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
    su.vc_kpi_target_pmf = 0.0
    su.vc_kpi_deadline_year = 0
    su.vc_kpi_checked = false
    su.vc_kpi_breached = false
    su.company_cash = cost + 0.0
    su.pivoted_to_opc = false
    su.employees = {}
    su.team_size = 2
    if state.debt_and_buffs then
        state.debt_and_buffs.buff_demotion_strike = false
        state.debt_and_buffs.buff_demotion_days_left = 0
    end
    b.office_rented = true
    b.office_slots = { true, false, false, false }
    b.office_bug_active = true

    GameState.AddMilestone(state, "office_reopened_comeback", "撕掉封条重开孵化楼 101")
    GameState.AddTimeline(state, string.format("带回夜市赚来的 %s 撕掉查封封条，孵化楼 101 东山再起！", GameState.FormatMoney(cost)), "startup")
    StartupService.RecalculateMetrics(state)
    return true, "封条已撕！孵化楼 101 重新亮灯，这一次稳扎稳打东山再起！"
end

--- 计算 2023+ 转型 AI 一人公司 (OPC) 的转型算力配置费与扣款账户（P0-06：杜绝零成本白嫖办公室与槽4）
---@param state table
---@return number cost, string paySource, boolean isGrantFree
function StartupService.GetOpcPivotCost(state)
    local b = state and state.buildings or {}
    local su = state and state.startup or {}
    local qStates = state and state.quests and state.quests.states or {}
    local is2024Grant = (qStates["MQ24_05"] == "ACTIVE")
    if is2024Grant then
        return 0.0, "company", true
    end
    local year = math.floor(GameState.SafeNum(state and state.year, 2023))
    local baseCost = (b.office_rented == true) and 10000.0 or 15000.0
    local cost = Economy.Scale(baseCost, year, "cost")
    local companyCash = (su.active == true and su.bankrupt_sealed ~= true) and GameState.SafeNum(su.company_cash, 0.0) or 0.0
    local personalCash = GameState.SafeNum(state and state.resources and state.resources.cash, 0.0)
    if companyCash >= cost then
        return cost, "company", false
    elseif personalCash >= cost then
        return cost, "personal", false
    end
    return cost, "none", false
end

--- Phase 3：检查能否转型 2023 AI 一人公司 (OPC)（含算力转型费校验，绝不白嫖）
---@param state table
---@return boolean ok, string reason, number cost
function StartupService.CanPivotToOPC(state)
    if state.year < 2023 then
        return false, "需进入 2023 年后才可转型 AI 一人公司 (OPC)。", 0.0
    end
    if state.startup.pivoted_to_opc then
        return false, "当前已是 AI 一人公司 (OPC) 形态。", 0.0
    end
    if state.startup.bankrupt_sealed then
        return false, "孵化楼 101 已被查封，请先还清债务并撕掉封条重启，不可直接转型 OPC。", 0.0
    end
    if state.debt_and_buffs and GameState.SafeNum(state.debt_and_buffs.personal_debt, 0.0) > 0.5 then
        return false, string.format("尚有未清偿个人连带债务 %s，需先还清债务方可转型 AI 一人公司 (OPC)。", GameState.FormatMoney(state.debt_and_buffs.personal_debt)), 0.0
    end
    local cost, paySrc, isGrantFree = StartupService.GetOpcPivotCost(state)
    if not isGrantFree and paySrc == "none" then
        return false, string.format("转型 AI 一人公司 (OPC) 需算力部署费 %s，公司专户与个人现金均不足。", GameState.FormatMoney(cost)), cost
    end
    if isGrantFree then
        return true, "享 2024 创客算力首期免租，可启动灵犀 AI 一人公司 (OPC)！", 0.0
    end
    return true, string.format("可花费 %s 部署灵犀 AI 全息终端，转型一人公司 (OPC)！", GameState.FormatMoney(cost)), cost
end

--- Phase 3：执行转型 AI 一人公司 (OPC)（P0-06：扣除算力部署费、显式遣散在职员工、严禁洗白个人连带担保！）
---@param state table
---@return boolean ok, string msg
function StartupService.PivotToOPC(state)
    local canPiv, reason = StartupService.CanPivotToOPC(state)
    if not canPiv then
        return false, reason
    end
    local cost, paySrc, isGrantFree = StartupService.GetOpcPivotCost(state)
    local su = state.startup
    if (not isGrantFree) and cost > 0.0 then
        if paySrc == "company" then
            su.company_cash = math.max(0.0, GameState.SafeNum(su.company_cash, 0.0) - cost)
        elseif paySrc == "personal" then
            state.resources.cash = math.max(0.0, GameState.SafeNum(state.resources.cash, 0.0) - cost)
        else
            return false, string.format("转型 AI 一人公司 (OPC) 需算力部署费 %s，资金不足。", GameState.FormatMoney(cost))
        end
    end

    -- 显式遣散原有在职伙伴并结算离职补偿 + 写入体面告别去向至时间轴与记忆（杜绝 4 位具名伙伴无声消失！）
    local OPC_FAREWELL_DESTS = {
        zhou_zijie = "周子杰带走核心开源模块期权，转战前沿基础设施架构研发，临别留下一句“有需要随时打我电话”。",
        chen_xiaoman = "陈小满携多年私域增长 SOP 自立门户创立轻咨询工作室，与你保持长期互推合作。",
        a_qi = "阿柒扛起全画幅微单转行独立城市纪录片导演，临行拍下孵化楼最后一张合影。",
        lu_zhiyuan = "陆志远接手海外独立站出海联盟顾问席位，约定在跨境大盘上各自精彩。",
    }
    local dismissedCount = 0
    local severancePaid = 0.0
    local farewellNotes = {}
    if type(su.employees) == "table" and #su.employees > 0 then
        dismissedCount = #su.employees
        local rawSev = 0.0
        for i = 1, dismissedCount do
            local e = su.employees[i]
            rawSev = rawSev + GameState.SafeNum(type(e) == "table" and e.daily_salary or 260.0, 260.0)
            if type(e) == "table" then
                local nid = tostring(e.npc_id or "")
                local ename = tostring(e.name or e.id or "伙伴")
                local destNote = OPC_FAREWELL_DESTS[nid]
                    or string.format("%s拿齐体面离职补偿奔赴新舞台，江湖再见。", ename)
                table.insert(farewellNotes, destNote)
                GameState.AddTimeline(state, "【OPC 告别】" .. destNote, "bond")
                if nid ~= "" then
                    MemoryService.Record(state, "MEM_OPC_FAREWELL_" .. string.upper(nid), {
                        year = math.floor(GameState.SafeNum(state.year, 2023)),
                        label = string.format("2023 OPC 转型体面送别%s", ename),
                        summary = destNote,
                        category = "bond",
                        npc_id = nid,
                    })
                end
            end
        end
        severancePaid = math.floor(math.min(math.max(0.0, GameState.SafeNum(su.company_cash, 0.0)), rawSev) + 0.5)
        if severancePaid > 0.0 then
            su.company_cash = math.max(0.0, GameState.SafeNum(su.company_cash, 0.0) - severancePaid)
        end
        su.employees = {}
    end
    su.opc_farewell_notes = farewellNotes

    su.active = true
    su.route_id = "SU-11"
    su.company_name = "灵犀AI一人公司"
    su.industry_tag = "AI科技"
    if not hasRaisedVc(su) then
        su.mode = "bootstrap"
    end
    su.pivoted_to_opc = true
    su.team_size = 1
    -- P0-06：严禁清除 su.has_personal_guarantee！既有融资连带担保责任必须延续至清盘或结清
    su.bankrupt_sealed = false
    state.buildings.office_rented = true
    state.buildings.office_slots[1] = true
    state.buildings.office_slots[4] = true
    state.buildings.office_prototype_done = true
    GameState.UnlockProp(state, "Office_Slot4_AITerminal")
    GameState.AddMilestone(state, "opc_2023_pivot", "2023转型灵犀AI一人公司 (OPC)")
    local costNote = (cost > 0.0) and string.format("（投入 %s）", GameState.FormatMoney(cost)) or "（创客补贴免租）"
    local empNote = (dismissedCount > 0) and string.format("，妥善结清 %d 名原员工离职补偿 %s", dismissedCount, GameState.FormatMoney(severancePaid)) or ""
    GameState.AddTimeline(state, string.format("把握 2023 AI 算力平权风口，转型【灵犀AI一人公司 (OPC)】%s%s！", costNote, empNote), "startup")
    StartupService.RecalculateMetrics(state)
    return true, string.format("转型成功！已升级为【灵犀AI一人公司 (OPC)】%s%s！", costNote, empNote)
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

    local vcLocked = hasRaisedVc(su)
    local canSwitchToBootstrap = (StartupService.CanSwitchMode(state, "bootstrap") == true)
    local safetyReserve = GameState.SafeNum(su.daily_burn, 300.0) * 3.0
    local canWithdraw = su.active and (not su.bankrupt_sealed) and (su.mode == "bootstrap") and (not vcLocked)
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
        vc_locked = vcLocked,
        can_switch_to_bootstrap = canSwitchToBootstrap,
        vc_investor_name = su.vc_investor_name or "",
        vc_kpi_target_pmf = math.floor(GameState.SafeNum(su.vc_kpi_target_pmf, 0.0) + 0.5),
        vc_kpi_deadline_year = math.floor(GameState.SafeNum(su.vc_kpi_deadline_year, 0)),
        vc_kpi_checked = su.vc_kpi_checked == true,
        vc_kpi_breached = su.vc_kpi_breached == true,
        vc_kpi_summary = StartupService.GetVcKpiSummary(state),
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
        buff_demotion_days_left = math.floor(GameState.SafeNum(db.buff_demotion_days_left, 0)),
        can_reopen = canReopen,
        reopen_reason = reopenReason,
        can_withdraw_dividend = canWithdraw,
        has_xiaoman = StartupService.HasChenXiaoman(state),
        research_speed_mult = StartupService.GetResearchSpeedMult(state),
        stall_reputation_dividend = StartupService.CalcStallReputationDividend(state, 1.0),
        opc_farewell_notes = type(su.opc_farewell_notes) == "table" and su.opc_farewell_notes or {},
        employee_panel = StartupService.GetEmployeePanel(state),
    }
end

return StartupService
