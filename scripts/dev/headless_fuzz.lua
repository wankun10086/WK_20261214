-- scripts/dev/headless_fuzz.lua
-- Sprint 1A 纯 Lua 5.4 无头确定性压测与不变量校验器（<200 行）
-- 覆盖：100 组随机种子 × 经济/帮工0库存救济/破产还款/OPC/每日挑战/四轨委托/存档往返与 0 NaN 断言
local GameState = require("core.GameState")
local Economy = require("core.Economy")
local SaveManager = require("core.SaveManager")
local TimeCycleManager = require("core.TimeCycleManager")
local QuestManager = require("core.QuestManager")
local StallService = require("core.StallService")
local StartupService = require("core.StartupService")
local LifeDimensionService = require("core.LifeDimensionService")
local MetaProgressService = require("core.MetaProgressService")
local CommissionScheduler = require("core.CommissionScheduler")
local EraChoiceService = require("core.EraChoiceService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local EndingEvaluator = require("core.EndingEvaluator")
local EraSynergyService = require("core.EraSynergyService")
local MemoryService = require("core.MemoryService")

---@class HeadlessFuzz
local HeadlessFuzz = {}

local YEARS = { 2008, 2015, 2020, 2024 }
local BGS = { "balanced", "student_loan", "family_shop", "tech_geek", "drifter" }
local CITIES = { "tier1", "tier2", "county" }
local TRAITS = { "negotiator", "night_owl", "hometown_net", "frugal_master" }
local FIRST_NIGHT_Q = { [2008] = "MQ08_04", [2015] = "MQ_06", [2020] = "MQ20_05", [2024] = "MQ24_01" }

local function checkFiniteTree(val, path, seen, errs)
    local t = type(val)
    if t == "number" then
        if val ~= val or val == math.huge or val == -math.huge then table.insert(errs, "NaN/Inf at " .. path) end
        return
    end
    if t ~= "table" or seen[val] then return end
    seen[val] = true
    for k, v in pairs(val) do checkFiniteTree(v, path .. "." .. tostring(k), seen, errs) end
end

local function assertStateInvariants(st, tag, assertFn)
    local errs = {}
    checkFiniteTree(st, "state", {}, errs)
    assertFn(#errs == 0, tag .. ": finite numbers (" .. table.concat(errs, "; ") .. ")")
    assertFn(st.resources.cash >= -0.001, tag .. ": cash >= 0 (got " .. tostring(st.resources.cash) .. ")")
    assertFn(st.startup.company_cash >= -0.001, tag .. ": company_cash >= 0")
    assertFn(st.debt_and_buffs.personal_debt >= -0.001, tag .. ": personal_debt >= 0")
end

--- 执行单组确定性种子压测（覆盖全部 P0/P1/P2 修复不变量）
---@param seed integer
---@param assertFn fun(cond: boolean, msg: string)
function HeadlessFuzz.RunSeed(seed, assertFn)
    local rng = seed * 1103515245 + 12345
    local function nextInt(n)
        rng = (rng * 1103515245 + 12345) % 2147483648
        return (rng % n) + 1
    end

    local sy = YEARS[nextInt(#YEARS)]
    local bg = BGS[nextInt(#BGS)]
    local city = CITIES[nextInt(#CITIES)]
    local t1 = TRAITS[nextInt(#TRAITS)]
    local st = GameState.New({ start_year = sy, background_id = bg, city_tier = city, traits = { t1 }, seed = seed })
    QuestManager.Init(st)
    LifeDimensionService.ApplyOriginConfig(st, { start_year = sy, background_id = bg, city_tier = city, traits = { t1 } })
    LifeDimensionService.ApplyOriginModifiers(st)

    -- 1. P0-05：二次调用 ApplyOriginConfig 绝不回滚年份或清空 modifiers
    st.year = math.min(2030, sy + 3)
    local prevSkillMult = LifeDimensionService.GetOriginModifier(st, "skill_growth_mult", 1.0)
    local prevStockDisc = LifeDimensionService.GetOriginModifier(st, "stock_discount", 0.0)
    local reRes = LifeDimensionService.ApplyOriginConfig(st, { start_year = 2015, background_id = "balanced" })
    assertFn(reRes.already_applied == true and st.year == math.min(2030, sy + 3), "P0-05: origin idempotent year")
    assertFn(LifeDimensionService.GetOriginModifier(st, "skill_growth_mult", 1.0) == prevSkillMult, "P0-05: skill_growth_mult kept")
    assertFn(LifeDimensionService.GetOriginModifier(st, "stock_discount", 0.0) == prevStockDisc, "P0-05: stock_discount kept")

    -- 2. P0-04：每日挑战词条全部生效且幂等
    local daily = MetaProgressService.GetDailySeed()
    local okDaily, keys = MetaProgressService.ApplyDailySeed(st, daily)
    assertFn(okDaily == true and #keys >= 1, "P0-04: daily seed applied")
    local okDaily2 = MetaProgressService.ApplyDailySeed(st, daily)
    assertFn(okDaily2 == false, "P0-04: daily seed idempotent")

    -- 3. P0-07 & Economy：四轨首夜结算与解封逻辑 + CommissionScheduler 互通
    st.year = sy
    st.buildings.stall_today_sales = 5
    st.buildings.stall_today_revenue = 120.0
    st.buildings.stall_today_cogs = 20.0
    st.quests.states[FIRST_NIGHT_Q[sy]] = "COMPLETED"
    assertFn(QuestManager.HasCompletedFirstNight(st) == true, "P0-07: HasCompletedFirstNight track=" .. tostring(sy))
    local settleRes = TimeCycleManager.FinishDay(st)
    local targetDep = tonumber(st.profile.locked_graduation_savings) or 12500.0
    assertFn(type(settleRes) == "table" and st.quests.first_night_settled == true and st.resources.cash >= targetDep - 500.0, "Economy: Night-1 unseal ok track=" .. tostring(sy))
    StallService.BuildLv1Cart(st)
    st.buildings.stall_stock = 10
    local cands = CommissionScheduler.GetCandidates(st, { zone = "night_market", near_stall = true, stock = 10 })
    assertFn(type(cands) == "table", "P0-07: scheduler candidates table")

    -- 4. P0-03 & P0-05：Lv2 帮工 + 0 库存 + 现金不足时救济包永不死锁；CPI 缩放与 stock_discount 生效
    st.resources.cash = 10000.0
    assertFn(StallService.UpgradeStall(st, 2) == true, "Lv2 upgrade")
    assertFn(StallService.HireParttimeHelper(st) == true, "Helper hire")
    st.buildings.stall_stock = 0
    st.resources.cash = 12.5
    local canRescue = StallService.CanUseRescueSupply(st)
    assertFn(canRescue == true, "P0-03: Lv2+helper 0-stock rescue allowed")
    local okRescue = StallService.ClaimRescueSupply(st)
    assertFn(okRescue == true and st.buildings.stall_stock == StallService.RESCUE_SUPPLY_QTY, "P0-03: rescue claimed")

    -- 5. P0-06 & P1-02 & P1-04：TermSheet 门槛校验 + OPC 不洗白连带担保 + 破产清员工 + 小数还款不负现金
    st.resources.cash = 35000.0
    StartupService.SignNapkinBP(st)
    assertFn(StartupService.RentOffice(st) == true, "Office rented")
    assertFn(StartupService.AcceptTermSheet(st, "angel_aggressive") == false, "P0-06: block TermSheet before prototype")
    StartupService.ResolveOfficeBug(st)
    st.startup.pmf = 45.0
    st.year = math.max(st.year, 2015)
    assertFn(StartupService.AcceptTermSheet(st, "nonexistent_id") == false, "P0-06: reject invalid sheetId")
    assertFn(StartupService.AcceptTermSheet(st, "angel_aggressive") == true, "P0-06: accept eligible aggressive angel")
    assertFn(st.startup.has_personal_guarantee == true, "P0-06: guarantee set")
    local empPanel = StartupService.GetEmployeePanel(st)
    assertFn(#empPanel.candidates > 0 and empPanel.candidates[1].can_hire == true and empPanel.candidates[1].npc_id == "zhou_zijie", "P1-04 & S2: named partner can_hire")
    assertFn(StartupService.HireEmployee(st, empPanel.candidates[1].id) == true, "Hire named partner")
    st.year = 2023
    -- Phase 2A：夜市高口碑 >=70 反哺公司种子用户回款断言
    st.stall.reputation_shop = 82.0
    local repDiv = StartupService.CalcStallReputationDividend(st, 1.0)
    assertFn(repDiv > 0.0, "P2A: stall_reputation_dividend > 0 when shop rep >= 70")
    st.world.day_elapsed_sec = 90.0
    local repSettle = TimeCycleManager.FinishDay(st)
    assertFn(type(repSettle) == "table" and (tonumber(repSettle.stall_reputation_dividend) or 0) > 0, "P2A: FinishDay includes stall_reputation_dividend")
    assertFn(StartupService.PivotToOPC(st) == true, "OPC pivot with cost")
    assertFn(st.startup.has_personal_guarantee == true, "P0-06: OPC keeps personal guarantee")
    assertFn(#st.startup.employees == 0 and st.startup.team_size == 1, "P0-06: OPC dismisses employees")
    assertFn(type(st.startup.opc_farewell_notes) == "table" and #st.startup.opc_farewell_notes >= 1, "P2A: PivotToOPC records dignified farewell notes")
    assertFn(StartupService.TriggerBankruptcy(st, { custom_debt = 500 }) == true, "Bankruptcy with guarantee")
    assertFn(st.startup.pivoted_to_opc == false and #st.startup.employees == 0, "P1-02: bankruptcy clears OPC/employees")
    st.resources.cash = 100.6
    local okRepay = StartupService.RepayDebt(st, 500)
    assertFn(okRepay == true and st.resources.cash >= 0.0, "P1-02: fractional RepayDebt never negative")

    -- 6. P1-06/07/08 & Economy：四表 flag 置假 + 年度小抉择幂等 + 2030 倍率封顶 + 终局元进度幂等
    GameState.SetFlag(st, "FUZZ_FLAG", true)
    assertFn(GameState.HasFlag(st, "FUZZ_FLAG") == true, "P1-06: flag true")
    GameState.SetFlag(st, "FUZZ_FLAG", false)
    assertFn(GameState.HasFlag(st, "FUZZ_FLAG") == false, "P1-06: flag false clears quests.flags")
    assertFn(Economy.GetDaySettlementMult(2035) <= 25.0 and GameState.GetDaySettlementMult(2035) <= 25.0, "Economy: mult capped")
    local okAnn1 = EraChoiceService.ApplyAnnualSmallChoice(st, 2018, "")
    local okAnn2 = EraChoiceService.ApplyAnnualSmallChoice(st, 2018, "")
    assertFn(okAnn1 == true and okAnn2 == false, "P1-07: annual small choice idempotent")
    local eraScene = NarrativeTheaterService.BuildEraChoiceScene(st, "era_2018_viral")
    local preCb = (type(eraScene) == "table" and type(eraScene.callbackBadges) == "table") and #eraScene.callbackBadges or -1
    assertFn(preCb >= 0 and next(st.memory.callbacks_fired) == nil, "P1-06: theater preview does not dirty callbacks")
    -- 7. Sprint 2A & Phase 2A：词条盘零装备基准 + 三选一发牌预览 + 连乘飞轮 / 铁板以做代说 / 2020-2021 犹大 / AI 真省 20% 体力 / 伤疤护栏 / 热敏小票
    st.year = 2023
    assertFn(EraSynergyService.GetSlotCapacity(st) == 6, "S2: 2023 synergy deck has 6 slots")
    local baseMults = EraSynergyService.ComputeMultipliers(st)
    assertFn(baseMults.stall_price_mult == 1.0 and baseMults.stall_traffic_mult == 1.0 and baseMults.flywheel_mult == 1.0, "P2A: 0-equip synergy multipliers stay 1.0")
    assertFn(EraSynergyService.EquipCard(st, "syn_night_lantern_queue", 1) == true, "S2: equip flywheel card 1")
    local draft3 = EraSynergyService.DrawDraftChoices(st, 3)
    assertFn(type(draft3) == "table" and #draft3 == 3, "P2A: DrawDraftChoices returns 3 unequipped cards")
    local hasDraftPreview = false
    for di = 1, #draft3 do
        assertFn(draft3[di].id ~= "syn_night_lantern_queue", "P2A: DrawDraftChoices excludes equipped cards")
        if type(draft3[di].previewCombo) == "string" and draft3[di].previewCombo ~= "" then
            hasDraftPreview = true
        end
    end
    assertFn(hasDraftPreview == true, "P2A: DrawDraftChoices surfaces previewCombo for flywheel synergy")
    assertFn(EraSynergyService.EquipCard(st, "syn_weixun_vip_group", 2) == true, "S2: equip flywheel card 2")
    assertFn(EraSynergyService.EquipCard(st, "syn_xiaoman_ops_sop", 3) == true, "S2: equip flywheel card 3")
    local synMults = EraSynergyService.ComputeMultipliers(st)
    assertFn(synMults.flywheel_mult >= 1.60 and synMults.cac_discount_add >= 0.20, "S2: smoke flywheel x1.65 active")
    local okUn = EraSynergyService.UnequipSlot(st, 3)
    assertFn(okUn == true and #EraSynergyService.GetDeckView(st).slots == 6, "S2: unequip slot works")

    local okDeed, _, deedDet = StallService.RecordSilentCookingDeed(st, "linmo_free_egg")
    assertFn(okDeed == true and deedDet ~= nil and MemoryService.Has(st, "MEM_2015_LINMO_EGG"), "S2: silent cooking deed linmo_free_egg")
    assertFn(StallService.RecordSilentCookingDeed(st, "lu_extra_spicy") == true, "S2: silent cooking deed lu_extra_spicy")

    -- Phase 2A：2020 黑天鹅断腕累加犹大风险 -> 2020 年门禁即可触发动态犹大 -> judas_forgive_pay 精确判原谅不误刻伤疤
    st.year = 2020
    local bsScene = NarrativeTheaterService.BuildBlackSwanScene(st, 2020)
    ---@type table|nil
    local bsCutChoice = (type(bsScene) == "table" and type(bsScene.choices) == "table") and (bsScene.choices[2] or bsScene.choices[1]) or nil
    local bsCutId = (type(bsCutChoice) == "table" and type(bsCutChoice.id) == "string") and bsCutChoice.id or ""
    assertFn(NarrativeTheaterService.CompleteScene(st, bsScene, bsCutId).ok == true and NarrativeTheaterService.HasDoneBlackSwan(st, 2020), "S2: BlackSwan 2020 done")
    assertFn(NarrativeTheaterService.ShouldTriggerJudas2021(st) == true, "P2A: ShouldTriggerJudas2021 fires from 2020 cut_bleed risk")
    local judasScene = NarrativeTheaterService.BuildJudas2021Scene(st)
    local judasChoiceId = (seed % 2 == 0) and "judas_forgive_pay" or "judas_cut_ties"
    local judasRes = NarrativeTheaterService.CompleteScene(st, judasScene, judasChoiceId)
    assertFn(judasRes.ok == true and st.judas_state.resolved == true, "S2: Judas 2021 completes cleanly")
    if judasChoiceId == "judas_forgive_pay" then
        assertFn(MemoryService.Has(st, "MEM_2021_JUDAS_FORGIVE") and (not MemoryService.Has(st, "MEM_2021_JUDAS_SUE")), "P2A: judas_forgive_pay records forgive not sue")
    else
        assertFn(MemoryService.Has(st, "MEM_2021_JUDAS_SUE"), "P2A: judas_cut_ties records sue")
    end

    -- Phase 2A：2023 AI 替回真实减免 20% 体力（至少省 1 点）+ 伤疤年代下限 >=2023 且无 2030 明牌剧透
    st.year = 2023
    assertFn(NarrativeTheaterService.ToggleAiAutoReply(st, true) == true, "S2: ToggleAiAutoReply on in 2023")
    st.buildings.stall_stock = 10
    st.resources.stamina = 80.0
    local aiServe = StallService.ServeOrder(st, nil, { is_crit = false })
    assertFn(aiServe.ok == true and aiServe.stamina_cost == 1.0 and aiServe.ai_stamina_saved == 1.0 and st.resources.stamina == 79.0, "P2A: AI reply saves >=1 stamina on ServeOrder")
    st.buildings.office_rented = true
    st.buildings.office_bug_active = true
    local bugRes = StartupService.ResolveOfficeBug(st)
    assertFn(bugRes == true and st.resources.stamina == 76.0, "P2A: AI reply saves 20% stamina on ResolveOfficeBug (4->3)")
    local effApplied = GameState.ApplyEffects(st, { stamina = -10 })
    assertFn(effApplied.stamina == -8.0 and effApplied.ai_stamina_saved == 2.0, "P2A: AI reply saves 20% stamina in ApplyEffects (-10->-8)")

    local aiScarTest = MemoryService.AddScar(st, "SCAR_AI_COLD_REPLY", { year = 2015 })
    assertFn(aiScarTest ~= nil and aiScarTest.year >= 2023 and string.find(tostring(aiScarTest.desc or ""), "2030", 1, true) == nil, "P2A: AI scar year floor >=2023 and no 2030 spoiler")

    -- 测试：即使 ai_reply.count == 0，只要存在 SCAR_AI_COLD_REPLY 伤疤，毒舌红章必判 AI 敷衍而非守夜人！
    st.ai_reply.count = 0
    local scarReceipt = EndingEvaluator.BuildThermalReceipt(st, { primary_title = "测试", grade = "A", net_worth = 120000 })
    assertFn(scarReceipt.toxic_stamp == "AI 替回感情敷衍家" or scarReceipt.toxic_stamp == "赛博周扒皮", "P2A: thermal receipt respects SCAR_AI_COLD_REPLY priority")

    local aiTickOk = NarrativeTheaterService.TriggerAiAutoReplyTick(st, "su_nian")
    assertFn(aiTickOk == true and st.ai_reply.count == 1 and MemoryService.HasScar(st, "SCAR_AI_COLD_REPLY"), "S2: AI reply records count & permanent scar")
    st.year = 2027
    local deadIv = NarrativeTheaterService.EvaluateInnerVoice(st, { voiceKind = "ghost", innerThought = "旧记忆" })
    assertFn(deadIv ~= nil and deadIv.voiceKind == "ghost_dead" and deadIv.signalLost == true, "S2: 2027+ ghost voice signalLost")
    st.year = 2030
    assertFn(NarrativeTheaterService.ShouldTriggerAiExposed2030(st) == true, "S2: 2030 AI exposed triggered")
    local aiScene = NarrativeTheaterService.BuildAiExposed2030Scene(st)
    assertFn(NarrativeTheaterService.CompleteScene(st, aiScene, "ai_exposed_apologize").ok == true and st.ai_reply.exposed_2030 == true, "S2: 2030 AI exposed completed")

    -- Phase 2A：验证 EraChoice 5 处真实 optionId 在热敏小票全服占比精准命中 + NG+ 权衡代价 + next_run_hook
    st.stats.era_choices = {
        era_2018_viral = "angel_pitch_fasttrack",
        era_2020_resilience = "fair_price_supply",
        era_2023_ai_wave = (seed % 2 == 0) and "opc_pure_ai" or "keep_brotherhood",
        era_2030_letter = "expand_horizon",
    }
    local ngCfg = EraChoiceService.GetChoiceConfig("era_2018_viral", { ng_plus = true })
    local ngOpt = ngCfg and ngCfg.options and ngCfg.options[#ngCfg.options]
    assertFn(ngOpt ~= nil and ngOpt.is_ng_plus == true and type(ngOpt.effects) == "table" and (tonumber(ngOpt.effects.health) or 0) < 0, "P2A: NG+ prophet option has real health tradeoff")

    -- 毒舌热敏超市小票 & 终局元进度幂等
    local mBefore = tonumber(SaveManager.LoadMeta().total_runs) or 0
    local eval1 = EndingEvaluator.Evaluate(st, { mark_finished = true })
    EndingEvaluator.Evaluate(st, { mark_finished = true })
    assertFn((tonumber(SaveManager.LoadMeta().total_runs) or 0) == mBefore + 1, "P1-08: EndingEvaluator meta_recorded idempotent")
    ---@type table|nil
    local tr = eval1.thermal_receipt
    local trOk = (type(tr) == "table" and type(tr.line_items) == "table" and #tr.line_items >= 5 and type(tr.toxic_stamp) == "string" and type(tr.global_choice_ratios) == "table" and #tr.global_choice_ratios == 4)
    assertFn(trOk, "S2: thermal_receipt complete")
    if type(tr) == "table" and type(tr.global_choice_ratios) == "table" then
        ---@type table[]
        local ratios = tr.global_choice_ratios
        local r1 = type(ratios[1]) == "table" and ratios[1].choice_label or ""
        local r2 = type(ratios[2]) == "table" and ratios[2].choice_label or ""
        local r4 = type(ratios[4]) == "table" and ratios[4].choice_label or ""
        assertFn(r1 == "拿数据切资本快轨" and r2 == "平价保供守住街坊" and r4 == "把烟火带向十座新城", "P2A: ratioCatalog aligns real EraChoice option IDs")
        local hookText = type(tr.next_run_hook) == "string" and tr.next_run_hook or ""
        assertFn(#hookText > 8, "P2A: thermal_receipt.next_run_hook present")
    end

    -- 8. P2-01 & Save v7 往返（NaN/稀疏表清洗 + 词条盘/伤疤/AI 替回/犹大/小票账单完整落盘回读）
    assertFn(SaveManager.SCHEMA_VERSION == 7, "S2: SaveManager SCHEMA_VERSION == 7")
    st.resources.cash = 0 / 0
    st.stats.sparse_test = { [2030] = true }
    local okSave = SaveManager.SaveRun(st, 1)
    assertFn(okSave == true, "P2-01: SaveRun v7 sanitizes NaN & sparse table")
    local loaded = SaveManager.LoadRun(1)
    assertFn(loaded ~= nil and loaded.resources.cash == 0.0 and loaded.ai_reply.count == 1 and #loaded.memory.scars >= 2 and loaded.judas_state.resolved == true, "S2: Save v7 roundtrip preserves Sprint 2 state")
    assertStateInvariants(loaded, "seed_" .. tostring(seed), assertFn)
    SaveManager.ClearRun(1)
    assertFn(SaveManager.HasRun(1) == false, "P2-01: ClearRun removes slot")
end

--- 批量运行 N 组确定性随机种子（默认 100 组）
---@param seedCount? integer
---@return table report
function HeadlessFuzz.RunAll(seedCount)
    local totalSeeds = math.max(1, math.floor(tonumber(seedCount) or 100))
    local passed, failed, failures = 0, 0, {}
    SaveManager._SetMemoryOnlyForTest(true)
    SaveManager._ResetMemoryForTest()
    local function assertFn(cond, msg)
        if cond then passed = passed + 1
        else failed = failed + 1; if #failures < 20 then table.insert(failures, msg) end end
    end
    for i = 1, totalSeeds do HeadlessFuzz.RunSeed(202600 + i, assertFn) end
    SaveManager._SetMemoryOnlyForTest(false)
    print(string.format("[HeadlessFuzz] seeds=%d passed=%d failed=%d", totalSeeds, passed, failed))
    for i = 1, #failures do print("  [FAIL] " .. tostring(failures[i])) end
    return { seeds = totalSeeds, passed = passed, failed = failed, failures = failures }
end

if rawget(_G, "Start") == nil then rawset(_G, "Start", function() end) end

local vApi = rawget(_G, "V")
local cliArg = rawget(_G, "arg")
if type(vApi) == "table" and type(vApi.atFrame) == "function" and not rawget(_G, "__HEADLESS_FUZZ_SCHEDULED") then
    rawset(_G, "__HEADLESS_FUZZ_SCHEDULED", true)
    vApi.atFrame(2, function()
        local r = HeadlessFuzz.RunAll(100)
        vApi.assert(r.failed == 0, "HeadlessFuzz 100 seeds failed=" .. tostring(r.failed))
    end)
elseif type(cliArg) == "table" and cliArg[0] and string.find(tostring(cliArg[0]), "headless_fuzz", 1, true) then
    package.path = table.concat({ "scripts/?", ".lua;scripts/?/init", ".lua;" }) .. package.path
    local r = HeadlessFuzz.RunAll(100)
    if r.failed > 0 then os.exit(1) end
end

return HeadlessFuzz
