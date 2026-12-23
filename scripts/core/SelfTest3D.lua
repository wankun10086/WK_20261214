--- 3D 升级无头全链路自动化自测脚本
--- 覆盖：数据表合规与字数校验 + 第一章 MQ_01->MQ_10 完整闭环 + 实时摆摊/暴击/阵雨/帮工 + 咖啡馆BP/租办公室解Bug + 2015->2018跨年 + 支线/限时委托/超时兜底 + EndingEvaluator + SaveManager v2
--- 同时兼容：
---   1) require("core.SelfTest3D").RunAll()
---   2) preview validate --entry core/SelfTest3D.lua --validate-test core/SelfTest3D.lua（自动检测全局 V 并调用 V.assert）
local EraData = require("data.era_2015_2035")
local NpcsData = require("data.npcs_m0")
local WorldLayout = require("data.world_layout")
local QuestsData = require("data.quests_m0_3d")

local GameState = require("core.GameState")
local SaveManager = require("core.SaveManager")
local TimeCycleManager = require("core.TimeCycleManager")
local QuestManager = require("core.QuestManager")
local StallService = require("core.StallService")
local StartupService = require("core.StartupService")
local EraChoiceService = require("core.EraChoiceService")
local EndingEvaluator = require("core.EndingEvaluator")

---@class SelfTest3D
local SelfTest3D = {}

---@param v any
---@return boolean
local function isValidNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

---@param s string
---@return boolean
local function hasFullwidthYen(s)
    return type(s) == "string" and string.find(s, "\u{FFE5}", 1, true) ~= nil
end

---@param s string
---@return integer
local function utf8Len(s)
    if type(s) ~= "string" then
        return 0
    end
    local ok, n = pcall(function()
        return utf8.len(s)
    end)
    if ok and type(n) == "number" then
        return math.floor(n)
    end
    return #s
end

--- 1. 校验全部数据表完整性、坐标、气泡字数与合规纪律
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunDataChecks(assertFn)
    -- era_2015_2035
    for y = 2015, 2035 do
        local yd = EraData.getYear(y)
        assertFn(type(yd) == "table" and type(yd.era_group) == "string" and #yd.era_group > 0, "Era " .. tostring(y) .. " has era_group")
        assertFn(isValidNumber(yd.day_settlement_mult) and yd.day_settlement_mult >= 1.0, "Era " .. tostring(y) .. " has day_settlement_mult")
    end
    assertFn(EraData.getEraGroup(2015) == "Era_2015_Graduation", "2015 maps to Era_2015_Graduation")
    assertFn(EraData.getEraGroup(2018) == "Era_2018_ShortVideo", "2018 maps to Era_2018_ShortVideo")
    assertFn(EraData.getEraGroup(2020) == "Era_2020_Resilience", "2020 maps to Era_2020_Resilience")
    assertFn(EraData.getEraGroup(2023) == "Era_2023_AI_Revival", "2023 maps to Era_2023_AI_Revival")
    assertFn(EraData.getEraGroup(2030) == "Era_2030_NearFuture", "2030 maps to Era_2030_NearFuture")

    -- world_layout
    assertFn(WorldLayout.PLAYER_SPAWN.x == 0.0 and WorldLayout.PLAYER_SPAWN.z == -17.5, "Player spawn is (0,0,-17.5)")
    assertFn(WorldLayout.POINTS.player_spawn.x == 0.0 and WorldLayout.POINTS.player_spawn.z == -17.5, "POINTS.player_spawn is (0,0,-17.5)")
    assertFn(WorldLayout.POINTS.stall_build_pad.x == -19.5 and WorldLayout.POINTS.stall_build_pad.z == 3.0, "Stall build pad is (-19.5,0,3)")
    assertFn(WorldLayout.POINTS.stall_cook_ring.x == -17.8 and WorldLayout.POINTS.stall_cook_ring.z == 3.0, "Cook ring is (-17.8,0,3)")
    assertFn(WorldLayout.POINTS.stall_rain_awning.x == -19.5 and WorldLayout.POINTS.stall_rain_awning.z == 5.2, "Rain awning is (-19.5,0,5.2)")
    assertFn(WorldLayout.POINTS.supply_point.x == -24.5 and WorldLayout.POINTS.supply_point.z == -6.0, "Supply point is (-24.5,0,-6)")
    assertFn(WorldLayout.QUEUE_SLOTS[1].x == -15.0 and WorldLayout.QUEUE_SLOTS[1].z == 3.0, "Queue slot 1 is (-15,0,3)")
    assertFn(WorldLayout.POINTS.aurora_cafe_patio.x == 13.5 and WorldLayout.POINTS.aurora_cafe_patio.z == -4.0, "Aurora cafe patio is (13.5,0,-4)")
    assertFn(WorldLayout.POINTS.incubator_office.x == 20.0 and WorldLayout.POINTS.incubator_office.z == 10.0, "Incubator office center is (20,0,10)")
    assertFn(#WorldLayout.OFFICE_SLOTS == 4, "Office has 4 slots")
    assertFn(WorldLayout.POINTS.monument.x == -9.5 and WorldLayout.POINTS.monument.z == -12.5, "Monument is (-9.5,0,-12.5)")
    assertFn(#WorldLayout.STREET_LIGHTS == 7, "Exactly 7 shadowless street lights")
    assertFn(WorldLayout.GetZoneAt(0, -17.5) == "A", "Zone A check")
    assertFn(WorldLayout.GetZoneAt(-19.5, 3) == "B", "Zone B check")
    assertFn(WorldLayout.GetZoneAt(20, 10) == "C", "Zone C check")
    assertFn(WorldLayout.GetZoneAt(0, 24) == "D", "Zone D check")
    assertFn(WorldLayout.GetZoneAt(0, 0) == "E", "Zone E check")

    -- npcs_m0 (10 approved NPCs + <=20 char bubbles + ISSUE-008 safe coordinates outside colliders)
    assertFn(#NpcsData.npcs == 10, "Exactly 10 approved NPCs")
    local npcById = NpcsData.npcs_by_id or {}
    assertFn(npcById.chen_xiaoman and math.abs(npcById.chen_xiaoman.pos.z - 17.3) < 0.05, "ISSUE-008: chen_xiaoman outside JobKiosk")
    assertFn(npcById.su_nian and math.abs(npcById.su_nian.pos.x - (-7.5)) < 0.05, "ISSUE-008: su_nian outside Monument")
    assertFn(npcById.mei_jie and math.abs(npcById.mei_jie.pos.x - (-17.6)) < 0.05, "ISSUE-008: mei_jie outside MeiJieStall")
    assertFn(npcById.lao_chen and math.abs(npcById.lao_chen.pos.x - (-9.4)) < 0.05, "ISSUE-008: lao_chen outside LaoChenBooth")
    assertFn(npcById.lao_zhou and npcById.lao_zhou.alt_pos and math.abs(npcById.lao_zhou.alt_pos.x - (-10.4)) < 0.05, "ISSUE-008: lao_zhou alt_pos outside tea table")
    assertFn(npcById.gu_mingchuan and math.abs(npcById.gu_mingchuan.pos.x - 22.6) < 0.05 and math.abs(npcById.gu_mingchuan.pos.z - (-8.5)) < 0.05, "ISSUE-008: gu_mingchuan outside CafeBuilding")
    assertFn(npcById.zhou_zijie and npcById.zhou_zijie.alt_pos and math.abs(npcById.zhou_zijie.alt_pos.z - 8.5) < 0.05, "ISSUE-008: zhou_zijie alt_pos clear of chair")
    assertFn(npcById.a_qi and math.abs(npcById.a_qi.pos.x - (-22.2)) < 0.05, "ISSUE-008: a_qi clear of CheckinWall")
    for i = 1, #NpcsData.npcs do
        local npc = NpcsData.npcs[i]
        assertFn(type(npc.pos) == "table" and isValidNumber(npc.pos.x) and isValidNumber(npc.pos.z), "NPC " .. npc.id .. " has 3D pos")
        assertFn(type(npc.outfit_color) == "table" and type(npc.accessory) == "string", "NPC " .. npc.id .. " has outfit_color and accessory")
        assertFn(type(npc.bubbles) == "table", "NPC " .. npc.id .. " has bubbles")
        for bKey, bText in pairs(npc.bubbles) do
            local len = utf8Len(bText)
            assertFn(len > 0 and len <= 20, "NPC " .. npc.id .. "." .. bKey .. " bubble <= 20 chars (got " .. tostring(len) .. ")")
            assertFn(not hasFullwidthYen(bText), "NPC " .. npc.id .. "." .. bKey .. " has no fullwidth yen")
        end
    end

    -- quests_m0_3d
    assertFn(#QuestsData.MAIN_CHAIN_ORDER == 10, "Chapter 1 has 10 mainline steps")
    for i = 1, #QuestsData.all_quests do
        local q = QuestsData.all_quests[i]
        assertFn(utf8Len(q.title) <= 12, "Quest " .. q.quest_id .. " title <= 12 chars")
        assertFn(utf8Len(q.short_hint) <= 20, "Quest " .. q.quest_id .. " short_hint <= 20 chars")
        assertFn(not hasFullwidthYen(q.title) and not hasFullwidthYen(q.short_hint), "Quest " .. q.quest_id .. " uses halfwidth yen only")
    end
end

--- 2. 跑通第一章完整 10 步主线 MQ_01 -> MQ_10 + 实时摆摊/暴雨加急/Lv2升级帮工/咖啡馆BP/孵化楼解Bug/2015->2018跨年
---@param assertFn fun(cond: boolean, msg: string)
---@return table state
function SelfTest3D.RunChapter1Chain(assertFn)
    local state = GameState.New({
        regret_id = "REGRET_01",
        seed = 20150601,
    })
    local tracked0 = QuestManager.Init(state)
    assertFn(tracked0 ~= nil and tracked0.quest_id == "MQ_01", "Init tracks MQ_01")
    assertFn(state.world.era_year == 2015 and state.world.era_group == "Era_2015_Graduation", "Starts in 2015 Era_2015_Graduation")
    assertFn(state.buildings.stall_level == 0 and state.buildings.office_rented == false, "Initial buildings clean")

    -- MQ_01: 走出大学南门 -> 找老周聊聊
    GameState.SetPlayerPos(state, -12.5, 0.0, -18.0, 115.0)
    local r1 = QuestManager.Notify(state, "talk", "lao_zhou", 1)
    assertFn(type(r1) == "table" and QuestManager.IsCompleted(state, "MQ_01"), "MQ_01 completed")
    assertFn(QuestManager.IsActive(state, "MQ_02"), "MQ_02 auto-activated")

    -- MQ_02: 领走老周二手推车 (+¥300 零钱 + 解锁建摊圈)
    local r2 = QuestManager.Notify(state, "interact_prop", "prop_laozhou_cart", 1)
    assertFn(#r2.completed == 1 and r2.completed[1].quest_id == "MQ_02", "MQ_02 completed")
    assertFn(math.abs(state.resources.cash - 300.0) < 0.01, "MQ_02 grants ¥300 starter cash")
    assertFn(GameState.HasUnlockedProp(state, "Prop_Stall_BuildPad_Lv1"), "MQ_02 unlocks Lv1 build pad")
    assertFn(QuestManager.IsActive(state, "MQ_03"), "MQ_03 auto-activated")

    -- MQ_03: B 区补给点买 20 份冷面料 (-¥60, 端起 3D 货箱)
    GameState.SetPlayerPos(state, -24.5, 0.0, -6.0)
    assertFn(state.world.zone == "B", "Player entered Zone B")
    local okBuy, _, buyDetail = StallService.BuySupply(state, "pack_light")
    assertFn(okBuy == true and buyDetail ~= nil and buyDetail.qty == 20, "BuySupply pack_light succeeded")
    assertFn(state.buildings.stall_stock == 20 and state.world.carrying_box == true, "Stock=20 and carrying_box=true")
    assertFn(math.abs(state.resources.cash - 240.0) < 0.01, "Cash after ¥60 supply is ¥240")
    local r3 = QuestManager.Notify(state, "interact_prop", "LM_B2_supply", 1)
    assertFn(#r3.completed == 1 and r3.completed[1].quest_id == "MQ_03", "MQ_03 completed")
    assertFn(QuestManager.IsActive(state, "MQ_04"), "MQ_04 auto-activated")

    -- MQ_04: 踩圈支起 Lv1 烤冷面摊
    GameState.SetPlayerPos(state, -19.5, 0.0, 3.0)
    local okCart = StallService.BuildLv1Cart(state)
    assertFn(okCart == true and state.buildings.stall_level == 1 and state.world.carrying_box == false, "Lv1 cart built and cargo unloaded")
    local r4 = QuestManager.Notify(state, "build", "stall_pad_lv1", 1)
    assertFn(#r4.completed == 1 and r4.completed[1].quest_id == "MQ_04", "MQ_04 completed")
    assertFn(QuestManager.IsActive(state, "MQ_05"), "MQ_05 auto-activated")

    -- MQ_05: 实时出餐服务 5 位顾客（含 1 次翻面暴击）
    for i = 1, 5 do
        local order = StallService.RollCustomerOrder(state)
        local serveRes = StallService.ServeOrder(state, order, { is_crit = (i == 3) })
        assertFn(serveRes.ok == true and serveRes.revenue >= 8, "MQ_05 serve #" .. tostring(i) .. " succeeded")
        assertFn(not hasFullwidthYen(serveRes.revenue_text), "Serve revenue_text uses halfwidth yen")
        if i == 3 then
            assertFn(serveRes.crit_bonus >= 2, "Crit flip gave bonus tip")
        end
        QuestManager.Notify(state, "serve", "stall_grill_01", 1)
    end
    assertFn(QuestManager.IsCompleted(state, "MQ_05"), "MQ_05 completed after 5 serves")
    assertFn(state.buildings.stall_stock == 15, "Stock deducted to 15")
    assertFn(state.buildings.stall_cashbox > 0, "Cashbox accumulated")
    assertFn(QuestManager.IsActive(state, "MQ_06"), "MQ_06 auto-activated")
    assertFn(QuestManager.GetState(state, "SQ_01") == "AVAILABLE" and QuestManager.GetState(state, "SQ_02") == "AVAILABLE", "SQ_01 & SQ_02 unlocked")

    -- MQ_06: 90 秒暴雨撑棚 + 林默加急 5 份双蛋单 + 首夜快捷日结解封毕业积蓄至 ~¥14,800
    TimeCycleManager.SetWeather(state, "rain")
    local posSub1 = QuestManager.GetTrackedTargetPos(state)
    assertFn(posSub1 ~= nil and math.abs(posSub1.z - 5.2) < 0.05, "MQ_06 sub 1 tracks rain awning switch (-19.5,0,5.2)")
    local okAwning = StallService.ToggleRainAwning(state, true)
    assertFn(okAwning == true and state.buildings.rain_awning_up == true, "Rain awning raised")
    QuestManager.Notify(state, "interact_prop", "stall_rain_switch", 1)
    local posSub2 = QuestManager.GetTrackedTargetPos(state)
    assertFn(posSub2 ~= nil and math.abs(posSub2.x - (-17.8)) < 0.05 and math.abs(posSub2.z - 3.0) < 0.05, "MQ_06 sub 2 dynamically switches to cook ring (-17.8,0,3)")
    -- 模拟倒计时流逝 15 秒
    QuestManager.Update(state, 15.0)
    for _ = 1, 5 do
        local rushOrder = StallService.RollCustomerOrder(state, { force_sku_id = "sku_deluxe", is_rush = true, customer_id = "lin_mo" })
        local sr = StallService.ServeOrder(state, rushOrder, { is_linmo = true })
        assertFn(sr.ok == true and sr.gross_price == 15, "Lin Mo double-egg order served at ¥15")
        QuestManager.Notify(state, "serve", "lin_mo", 1)
    end
    assertFn(QuestManager.IsCompleted(state, "MQ_06"), "MQ_06 completed on time")
    assertFn(QuestManager.IsActive(state, "MQ_07"), "MQ_07 auto-activated")
    assertFn(QuestManager.GetState(state, "SQ_03") == "AVAILABLE", "SQ_03 unlocked")

    local settle1 = TimeCycleManager.FinishDay(state, { unlock_graduation_savings = true })
    assertFn(settle1.day == 1 and settle1.next_day == 2, "First night settlement advanced day 1 -> 2")
    assertFn(state.resources.cash >= 14800.0, "Graduation savings unsealed to >= ¥14,800, got " .. tostring(state.resources.cash))
    assertFn(state.resources.stamina == state.resources.stamina_max, "Stamina restored after settlement")

    -- 测试跳黄昏
    local okDusk = TimeCycleManager.JumpToDusk(state)
    assertFn(okDusk == true and math.abs(state.world.hour - 17.5) < 0.01, "JumpToDusk sets hour to 17.5")

    -- MQ_07: 升级 Lv2 霓虹防雨棚 (-¥4,500) + 雇兼职 3D 帮工 (-¥1,200) + 自动帮工计时出餐
    local okLv2, _, newLv = StallService.UpgradeStall(state, 2)
    assertFn(okLv2 == true and newLv == 2 and state.buildings.stall_level == 2, "Stall upgraded to Lv2")
    QuestManager.Notify(state, "upgrade", "stall_pad_lv2", 1)
    local posHire = QuestManager.GetTrackedTargetPos(state)
    assertFn(posHire ~= nil and math.abs(posHire.x - (-17.2)) < 0.05, "MQ_07 sub 2 tracks hire helper pad")

    local okHire = StallService.HireParttimeHelper(state)
    assertFn(okHire == true and state.buildings.has_parttime_helper == true, "Parttime 3D helper hired")
    QuestManager.Notify(state, "hire", "stall_hire_helper", 1)
    assertFn(QuestManager.IsCompleted(state, "MQ_07"), "MQ_07 completed")
    assertFn(QuestManager.IsActive(state, "MQ_08"), "MQ_08 auto-activated")

    local cashBeforeHelper = state.resources.cash
    local helperTick = StallService.TickHelper(state, 4.5)
    assertFn(helperTick.served == true and state.resources.cash > cashBeforeHelper, "Auto helper served customer and increased cash")

    -- MQ_08: 跨过十字路口去极光咖啡馆找周子杰签纸巾 BP
    GameState.SetPlayerPos(state, 13.5, 0.0, -4.0)
    assertFn(state.world.zone == "C", "Player crossed to Zone C")
    local okBp = StartupService.SignNapkinBP(state)
    assertFn(okBp == true and state.startup.bp_signed == true, "Napkin BP signed at Aurora Cafe")
    QuestManager.Notify(state, "talk", "zhou_zijie", 1)
    assertFn(QuestManager.IsCompleted(state, "MQ_08"), "MQ_08 completed")
    assertFn(QuestManager.IsActive(state, "MQ_09"), "MQ_09 auto-activated")

    -- MQ_09: 租孵化楼 101 首工位 (-¥8,000) + 拍肩解周子杰首个 Bug 跑通原型 v0.1 (+¥2,500，无重复发钱)
    local cashBeforeRent = state.resources.cash
    local okRent = StartupService.RentOffice(state)
    assertFn(okRent == true and state.buildings.office_rented == true and state.buildings.office_slots[1] == true, "Office 101 rented")
    assertFn(state.buildings.office_bug_active == true, "First office bug bubble active")
    assertFn(math.abs((cashBeforeRent - state.resources.cash) - 8000.0) < 0.01, "Office lease deducted ¥8,000")
    QuestManager.Notify(state, "build", "office_pad_slot1", 1)

    local cashBeforeBug = state.resources.cash
    local compCashBeforeBug = state.startup.company_cash
    local okBug, _, bugDetail = StartupService.ResolveOfficeBug(state)
    assertFn(okBug == true and bugDetail ~= nil and bugDetail.is_first_prototype == true, "First office bug resolved")
    assertFn(state.buildings.office_bug_active == false and state.buildings.office_prototype_done == true, "Prototype v0.1 done")
    QuestManager.Notify(state, "interact_prop", "office_bug_zhou", 1)
    assertFn(math.abs((state.resources.cash - cashBeforeBug) - 2500.0) < 0.01, "Prototype v0.1 awarded exactly +¥2,500 once")
    assertFn(math.abs(state.startup.company_cash - compCashBeforeBug) < 0.01, "ISSUE-032: Prototype v0.1 single-account booking (no company_cash duplicate)")
    assertFn(QuestManager.IsCompleted(state, "MQ_09"), "MQ_09 completed")
    assertFn(QuestManager.IsActive(state, "MQ_10"), "MQ_10 auto-activated")
    assertFn(QuestManager.GetState(state, "SQ_04") == "AVAILABLE", "SQ_04 unlocked")

    -- MQ_10: 回南门纪念碑踩跨年光柱切换 2015 -> 2018 实景
    GameState.SetPlayerPos(state, -9.5, 0.0, -12.5)
    local eraRes = TimeCycleManager.AdvanceEra(state, 2018)
    assertFn(eraRes.ok == true and eraRes.from_year == 2015 and eraRes.to_year == 2018, "AdvanceEra 2015 -> 2018 succeeded")
    assertFn(state.year == 2018 and state.world.era_year == 2018 and state.world.era_group == "Era_2018_ShortVideo", "World era switched to Era_2018_ShortVideo")
    QuestManager.Notify(state, "move", "LM_A5_monument", 1)
    assertFn(QuestManager.IsCompleted(state, "MQ_10"), "MQ_10 completed")
    assertFn(QuestManager.IsActive(state, "MQ_02_01"), "Chapter 2 opener MQ_02_01 active")

    -- 验证支线 SQ_01 与 2018 动态委托 DQ_AQI_SHOOT
    QuestManager.Notify(state, "talk", "lao_chen", 1)
    assertFn(QuestManager.IsActive(state, "SQ_01"), "Talking to lao_chen auto-accepts SQ_01")
    QuestManager.Notify(state, "interact_prop", "trash_bag_sq01", 3)
    assertFn(QuestManager.IsCompleted(state, "SQ_01") and state.stall.has_red_flag == true, "SQ_01 completed and red flag unlocked")

    local okDyn = QuestManager.TryTriggerDynamicCommission(state, "DQ_AQI_SHOOT")
    assertFn(okDyn == true and QuestManager.IsActive(state, "DQ_AQI_SHOOT"), "2018 dynamic commission DQ_AQI_SHOOT triggered")
    QuestManager.Notify(state, "serve", "a_qi_shoot", 3)
    assertFn(QuestManager.IsCompleted(state, "DQ_AQI_SHOOT"), "DQ_AQI_SHOOT completed")

    -- 验证 EndingEvaluator 6 维结算
    local endRes = EndingEvaluator.Evaluate(state, { skip_save_meta = true })
    assertFn(type(endRes) == "table" and type(endRes.scores) == "table", "EndingEvaluator generated valid result")
    assertFn(endRes.scores.wealth >= 0 and endRes.scores.wealth <= 100, "EndingEvaluator wealth score in [0,100]")
    assertFn(not hasFullwidthYen(endRes.net_worth_text), "EndingEvaluator net_worth_text uses halfwidth yen")

    return state
end

--- 3. 验证限时主线 MQ_06 超时兜底（绝不卡死主线）
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunTimeoutFallbackTest(assertFn)
    local st = GameState.New({ seed = 20150609 })
    QuestManager.Init(st)
    QuestManager.Notify(st, "talk", "lao_zhou", 1)
    QuestManager.Notify(st, "interact_prop", "prop_laozhou_cart", 1)
    StallService.BuySupply(st, "pack_light")
    QuestManager.Notify(st, "interact_prop", "LM_B2_supply", 1)
    StallService.BuildLv1Cart(st)
    QuestManager.Notify(st, "build", "stall_pad_lv1", 1)
    QuestManager.Notify(st, "serve", "stall_grill_01", 5)
    assertFn(QuestManager.IsActive(st, "MQ_06"), "TimeoutTest: MQ_06 active")

    local tick = QuestManager.Update(st, 95.0)
    assertFn(#tick.completed_fallback == 1 and tick.completed_fallback[1].quest_id == "MQ_06", "TimeoutTest: MQ_06 resolved via fallback on timeout")
    assertFn(QuestManager.IsCompleted(st, "MQ_06") and QuestManager.IsActive(st, "MQ_07"), "TimeoutTest: MQ_07 unlocked without blocking mainline")
end

--- 4. 验证 SaveManager v2 读写、双备份轮转与清理（独立测试槽位 99）
---@param assertFn fun(cond: boolean, msg: string)
---@param state table
function SelfTest3D.RunSaveV2Tests(assertFn, state)
    assertFn(SaveManager.SCHEMA_VERSION >= 6, "SaveManager SCHEMA_VERSION >= 6")
    local okSave1 = SaveManager.SaveRun(state, 99)
    assertFn(okSave1 == true, "SaveManager v2 SaveRun #1 succeeded")
    assertFn(SaveManager.HasRun(99) == true, "SaveManager v2 HasRun(99) == true")

    state.resources.cash = state.resources.cash + 123.0
    local expectedCash = state.resources.cash
    local okSave2 = SaveManager.SaveRun(state, 99)
    assertFn(okSave2 == true, "SaveManager v2 SaveRun #2 rotation succeeded")

    local loaded = SaveManager.LoadRun(99)
    assertFn(type(loaded) == "table", "SaveManager v2 LoadRun restored table")
    if type(loaded) == "table" then
        assertFn(loaded.world.era_year == 2018 and loaded.world.era_group == "Era_2018_ShortVideo", "SaveManager v2 preserved 2018 era state")
        assertFn(loaded.buildings.stall_level == 2 and loaded.buildings.office_rented == true, "SaveManager v2 preserved buildings")
        assertFn(loaded.quests.states["MQ_10"] == "COMPLETED", "SaveManager v2 preserved quest progress")
        assertFn(math.abs(loaded.resources.cash - expectedCash) < 0.01, "SaveManager v2 restored latest revision cash")
    end

    SaveManager.ClearRun(99)
    local afterClear = SaveManager.LoadRun(99)
    assertFn(afterClear == nil and SaveManager.HasRun(99) == false, "SaveManager v2 ClearRun removed slot 99")

    -- ISSUE-019: 验证写盘失败返回 ok=false, mode="memory_fallback" 且 readDualSlot 可回读 memoryStore
    local okModeTest, modeTest = SaveManager.SaveRun(state, 99)
    assertFn(okModeTest == true and (modeTest == "disk" or modeTest == "memory"), "SaveManager SaveRun returns real mode: " .. tostring(modeTest))
    SaveManager.ClearRun(99)

    if modeTest == "disk" then
        SaveManager._SetForceDiskWriteFailForTest(true)
        state.resources.cash = state.resources.cash + 77.0
        local fallbackCash = state.resources.cash
        local okFail, failMode = SaveManager.SaveRun(state, 98)
        assertFn(okFail == false and failMode == "memory_fallback", "ISSUE-019: disk write fail reports ok=false, mode=memory_fallback")
        local fallbackLoaded = SaveManager.LoadRun(98)
        assertFn(type(fallbackLoaded) == "table" and math.abs(fallbackLoaded.resources.cash - fallbackCash) < 0.01, "ISSUE-019: readDualSlot falls back to memoryStore when disk read fails")
        SaveManager._SetForceDiskWriteFailForTest(false)
        SaveManager.ClearRun(98)
    end
end

--- 5. Wave 1 P0/P1 专项回归测试（越序软锁兜底/门禁、老周救济包、REGRET_03/04/05、SQ_02 按序、日结防刷、陈小满 1.35x、蓝图消耗）
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunWave1RegressionTests(assertFn)
    -- 5.1 ISSUE-001 & ISSUE-004: 越序建 Lv1 兜底 + MQ_06 前禁止升 Lv2/雇帮工
    local s1 = GameState.New({ regret_id = "REGRET_03", seed = 20150701 })
    QuestManager.Init(s1)
    QuestManager.Notify(s1, "talk", "lao_zhou", 1)
    QuestManager.Notify(s1, "interact_prop", "prop_laozhou_cart", 1)
    -- 模拟 MQ_03 阶段越序先支起 Lv1 摊
    StallService.BuildLv1Cart(s1)
    assertFn(s1.buildings.stall_level == 1 and QuestManager.IsActive(s1, "MQ_03"), "ISSUE-001 setup: Lv1 built during MQ_03")
    StallService.BuySupply(s1, "pack_light")
    QuestManager.Notify(s1, "interact_prop", "LM_B2_supply", 1)
    assertFn(QuestManager.IsCompleted(s1, "MQ_04") and QuestManager.IsActive(s1, "MQ_05"), "ISSUE-001: StartQuest(MQ_04) auto-completed MQ_04 and advanced to MQ_05")

    -- ISSUE-004: MQ_05 与 MQ_06 期间即便现金充裕也禁止升 Lv2 与雇帮工
    s1.resources.cash = 20000.0
    local canUpMq5 = StallService.CanUpgradeStall(s1, 2)
    local canHireMq5 = StallService.CanHireParttimeHelper(s1)
    assertFn(canUpMq5 == false and canHireMq5 == false, "ISSUE-004: Lv2 upgrade & helper hire blocked during MQ_05")
    QuestManager.Notify(s1, "serve", "stall_grill_01", 5)
    assertFn(QuestManager.IsActive(s1, "MQ_06"), "MQ_06 active for gate & CanFinishDay tests")
    local canUpMq6 = StallService.CanUpgradeStall(s1, 2)
    assertFn(canUpMq6 == false, "ISSUE-004: Lv2 upgrade blocked during MQ_06 rain crisis")
    local canEndDuringMq6 = TimeCycleManager.CanFinishDay(s1)
    assertFn(canEndDuringMq6 == false, "ISSUE-017/015: CanFinishDay blocked while MQ_06 active")

    -- 5.2 ISSUE-009: SQ_02 接取当帧不推进 sub2，且必须先拿花椒再交付梅姐
    local sqAccept = QuestManager.Notify(s1, "talk", "mei_jie", 1)
    assertFn(#sqAccept.accepted_sides == 1 and sqAccept.accepted_sides[1] == "SQ_02", "ISSUE-009: SQ_02 accepted")
    assertFn(QuestManager.IsActive(s1, "SQ_02"), "ISSUE-009: SQ_02 active after accept")
    local sq2Prog0 = QuestManager.GetProgress(s1, "SQ_02")
    assertFn(sq2Prog0 ~= nil and sq2Prog0.sub_objectives[1].current == 0 and sq2Prog0.sub_objectives[2].current == 0, "ISSUE-009: SQ_02 sub2 stays 0 on accept frame")
    -- 再次对梅姐说话（未拿花椒）仍不得推进 sub2
    QuestManager.Notify(s1, "talk", "mei_jie", 1)
    local sq2Prog1 = QuestManager.GetProgress(s1, "SQ_02")
    assertFn(sq2Prog1 ~= nil and sq2Prog1.sub_objectives[2].current == 0 and QuestManager.IsActive(s1, "SQ_02"), "ISSUE-009: SQ_02 sub2 blocked until sub1 pepper picked")
    -- 去补给点拿花椒 -> sub1=1, sub2=0, 绝不静默完结
    QuestManager.Notify(s1, "interact_prop", "LM_B2_pepper", 1)
    local sq2Prog2 = QuestManager.GetProgress(s1, "SQ_02")
    assertFn(sq2Prog2 ~= nil and sq2Prog2.sub_objectives[1].current == 1 and sq2Prog2.sub_objectives[2].current == 0 and QuestManager.IsActive(s1, "SQ_02"), "ISSUE-009: SQ_02 waits for return to Mei Jie after pepper")
    -- 送回梅姐 -> 正确完结并免费解锁 sku_secret
    local bpBeforeSq02 = s1.resources.blueprint
    QuestManager.Notify(s1, "talk", "mei_jie", 1)
    assertFn(QuestManager.IsCompleted(s1, "SQ_02") and s1.stall.unlocked_skus["sku_secret"] == true, "ISSUE-009: SQ_02 completes on return to Mei Jie")
    local okRepeatSku = StallService.UnlockSku(s1, "sku_secret")
    assertFn(okRepeatSku == true and s1.resources.blueprint == bpBeforeSq02, "ISSUE-024: SQ_02 already-unlocked sku_secret does not deduct blueprint")

    -- 5.3 ISSUE-005: REGRET_03 不可连点白嫖，须完成撑棚 + 合影两步实绩
    for _ = 1, 5 do
        QuestManager.Notify(s1, "talk", "su_nian", 1)
    end
    assertFn(QuestManager.IsActive(s1, "REGRET_03"), "ISSUE-005: REGRET_03 cannot be spammed via talk su_nian")
    QuestManager.Notify(s1, "survive", "rain_awning", 1)
    assertFn(QuestManager.IsActive(s1, "REGRET_03"), "ISSUE-005: REGRET_03 1/2 after rain_awning")
    QuestManager.Notify(s1, "interact_prop", "south_gate_photo", 1)
    assertFn(QuestManager.IsCompleted(s1, "REGRET_03") and s1.profile.regret.fulfilled == true, "ISSUE-005: REGRET_03 completed after rain_awning + south_gate_photo")

    -- 5.4 ISSUE-003: 越序签 BP & 租孵化楼后进入 MQ_08/MQ_09 自动幂等补完，且 REGRET_04 可达成
    local s3 = GameState.New({ regret_id = "REGRET_04", seed = 20150703 })
    QuestManager.Init(s3)
    QuestManager.Notify(s3, "talk", "lao_zhou", 1)
    QuestManager.Notify(s3, "interact_prop", "prop_laozhou_cart", 1)
    StallService.BuySupply(s3, "pack_light")
    QuestManager.Notify(s3, "interact_prop", "LM_B2_supply", 1)
    StallService.BuildLv1Cart(s3)
    QuestManager.Notify(s3, "build", "stall_pad_lv1", 1)
    QuestManager.Notify(s3, "serve", "stall_grill_01", 5)
    QuestManager.Notify(s3, "interact_prop", "stall_rain_switch", 1)
    QuestManager.Notify(s3, "serve", "lin_mo", 5)
    assertFn(QuestManager.IsActive(s3, "MQ_07"), "ISSUE-003 setup: MQ_07 active")
    s3.resources.cash = 30000.0
    -- 提前签 BP 并租孵化楼跑通原型（越序），再完成 MQ_07
    StartupService.SignNapkinBP(s3)
    StartupService.RentOffice(s3)
    StartupService.ResolveOfficeBug(s3)
    StallService.UpgradeStall(s3, 2)
    StallService.HireParttimeHelper(s3)
    local syncOut = QuestManager.SyncExistingProgress(s3)
    assertFn(syncOut.changed == true, "ISSUE-003: SyncExistingProgress cascaded out-of-order state")
    assertFn(QuestManager.IsCompleted(s3, "MQ_07") and QuestManager.IsCompleted(s3, "MQ_08") and QuestManager.IsCompleted(s3, "MQ_09"), "ISSUE-003: MQ_07/08/09 all auto-completed without softlock")
    assertFn(QuestManager.IsActive(s3, "MQ_10"), "ISSUE-003: MQ_10 activated after cascade")
    -- REGRET_04 为 3 步遗憾（扛过首夜升 Lv2 + 2020 社区保供 + 清债/2023 里程碑）
    QuestManager.Notify(s3, "talk", "lao_chen", 1)
    QuestManager.Notify(s3, "earn", "resilience_milestone", 1)
    assertFn(QuestManager.IsCompleted(s3, "REGRET_04") and s3.profile.regret.fulfilled == true, "ISSUE-005: REGRET_04 resilience milestone fulfilled")

    -- 验证 REGRET_04 三步联动完成与 REGRET_05 20 次林默出餐 + 挚友对话完成
    local s4 = GameState.New({ regret_id = "REGRET_04", seed = 20150704 })
    QuestManager.Init(s4)
    QuestManager.Notify(s4, "upgrade", "stall_pad_lv2", 1)
    QuestManager.Notify(s4, "talk", "lao_chen", 1)
    QuestManager.Notify(s4, "earn", "resilience_milestone", 1)
    assertFn(QuestManager.IsCompleted(s4, "REGRET_04"), "ISSUE-005: REGRET_04 completes on 3-stage resilience milestone")

    local s5 = GameState.New({ regret_id = "REGRET_05", seed = 20150705 })
    QuestManager.Init(s5)
    QuestManager.Notify(s5, "serve", "lin_mo", 5)
    QuestManager.Notify(s5, "serve", "lin_mo", 15)
    GameState.AdjustNpcRelation(s5, "lin_mo", 60, "test bond")
    QuestManager.Notify(s5, "talk", "lin_mo", 1)
    assertFn(QuestManager.IsCompleted(s5, "REGRET_05"), "ISSUE-005: REGRET_05 completes on 5+15 serve lin_mo + bond talk")

    -- 5.5 ISSUE-002: 低现金 <¥60 + 0 库存 + 无帮工 -> 老周赊账救济包
    local s2 = GameState.New({ initial_cash = 48.0, seed = 20150702 })
    QuestManager.Init(s2)
    assertFn(StallService.CanUseRescueSupply(s2) == true, "ISSUE-002: CanUseRescueSupply true when cash=48, stock=0, no helper")
    local okRescue, _, rescueDetail = StallService.ClaimRescueSupply(s2)
    assertFn(okRescue == true and rescueDetail ~= nil and rescueDetail.qty == 10 and rescueDetail.cost == 0.0, "ISSUE-002: ClaimRescueSupply grants 10 free portions")
    assertFn(s2.buildings.stall_stock == 10 and s2.world.carrying_box == true and math.abs(s2.resources.cash - 48.0) < 0.01, "ISSUE-002: Rescue supply updates stock without deducting cash")
    assertFn(StallService.CanUseRescueSupply(s2) == false, "ISSUE-002: Rescue supply cannot be stacked once stock > 0")

    -- 5.6 ISSUE-017: 日结防 1 秒连点 + 0 库存帮工不白给 ¥180
    s3.buildings.stall_stock = 0
    s3.buildings.helper_served_today = 0
    s3.buildings.stall_today_sales = 0
    s3.world.day_elapsed_sec = 0.0
    s3.world.hour = 8.0
    local canSpam = TimeCycleManager.CanFinishDay(s3)
    assertFn(canSpam == false, "ISSUE-017: CanFinishDay rejects 0s elapsed early morning spam")
    local settleNoStock = TimeCycleManager.FinishDay(s3)
    assertFn(settleNoStock.helper_bonus == 0, "ISSUE-017: FinishDay gives 0 helper bonus when stock==0 and helper_served==0")
    assertFn(math.abs(s3.world.day_elapsed_sec) < 0.001, "ISSUE-017: FinishDay resets day_elapsed_sec to 0")
    TimeCycleManager.Update(s3, 31.0)
    assertFn(TimeCycleManager.CanFinishDay(s3) == true, "ISSUE-017: CanFinishDay allows after 30s elapsed")

    -- 5.7 ISSUE-024: 陈小满 +35% 研发提速 + 蓝图真实消耗出口
    s3.startup.pmf = 20.0
    s3.buildings.office_bug_active = false
    local tickBefore = StartupService.TickOffice(s3, 10.0)
    assertFn(math.abs(tickBefore.speed_mult - 1.0) < 0.001, "ISSUE-024: Research speed is 1.0x before hiring Chen Xiaoman")
    QuestManager.Notify(s3, "talk", "chen_xiaoman", 1)
    QuestManager.Notify(s3, "hire", "chen_xiaoman", 1)
    assertFn(QuestManager.IsCompleted(s3, "SQ_04") and StartupService.HasChenXiaoman(s3) == true, "ISSUE-024: SQ_04 completed and HasChenXiaoman true")
    local tickAfter = StartupService.TickOffice(s3, 10.0)
    assertFn(math.abs(tickAfter.speed_mult - 1.35) < 0.001, "ISSUE-024: Research speed is 1.35x after hiring Chen Xiaoman")
    assertFn(math.abs(tickAfter.pmf_gained - tickBefore.pmf_gained * 1.35) < 0.01, "ISSUE-024: TickOffice PMF gain scales by 1.35x")

    -- 蓝图真实消耗解锁 SKU
    local sBp = GameState.New({ seed = 20150706 })
    sBp.resources.blueprint = 1
    local okLowBp = StallService.UnlockSku(sBp, "sku_deluxe")
    assertFn(okLowBp == false and sBp.resources.blueprint == 1, "ISSUE-024: UnlockSku rejects insufficient blueprint")
    sBp.resources.blueprint = 2
    local okExactBp = StallService.UnlockSku(sBp, "sku_deluxe")
    assertFn(okExactBp == true and sBp.resources.blueprint == 0 and sBp.stall.unlocked_skus["sku_deluxe"] == true, "ISSUE-024: UnlockSku deducts 2 blueprints and unlocks sku_deluxe")
    sBp.resources.blueprint = 5
    local okSigBp = StallService.UnlockSku(sBp, "sku_signature")
    assertFn(okSigBp == true and sBp.resources.blueprint == 0 and sBp.stall.unlocked_skus["sku_signature"] == true, "ISSUE-024: UnlockSku deducts 5 blueprints and unlocks sku_signature")
end

--- 6. Wave 2 P2/P3 专项回归测试（首日软封顶 22:30、COGS 与分账日结、首 Bug 单账户记账、白天晴日/夜间晴夜）
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunWave2RegressionTests(assertFn)
    -- 6.1 ISSUE-031: 完成 MQ_06 前时钟软封顶在 22:30，不自动强弹日结与强切次日白天
    local sDay1 = GameState.New({ seed = 20150801 })
    QuestManager.Init(sDay1)
    local t1 = TimeCycleManager.Update(sDay1, 200.0, { auto_finish = true })
    assertFn(math.abs(sDay1.world.hour - 22.5) < 0.001, "ISSUE-031: Hour soft-capped at 22.5 before MQ_06 completed")
    assertFn(t1.day_ended == false and t1.settlement == nil and sDay1.world.day == 1, "ISSUE-031: No auto day-end before MQ_06 completed")
    assertFn(sDay1.world.day_elapsed_sec >= 199.9, "ISSUE-031: day_elapsed_sec still ticks during soft cap")

    -- 完成后恢复正常 23:30 打烊推进
    sDay1.quests.states["MQ_06"] = "COMPLETED"
    local t2 = TimeCycleManager.Update(sDay1, 30.0, { auto_finish = false })
    assertFn(t2.day_ended == true and math.abs(sDay1.world.hour - 23.5) < 0.001, "ISSUE-031: Normal 23:30 day-end resumes after MQ_06 completed")

    -- 6.2 ISSUE-032: COGS 核算（囤 60 份仅卖 5 份仍享正净利折算）+ 个人/公司分账 + 首 Bug 单账户入账
    local sEco = GameState.New({ initial_cash = 50000.0, seed = 20150802 })
    QuestManager.Init(sEco)
    sEco.quests.states["MQ_06"] = "COMPLETED"
    sEco.quests.first_night_settled = true
    StallService.BuildLv1Cart(sEco)
    StallService.BuySupply(sEco, "pack_full") -- 花 ¥165 囤 60 份
    for _ = 1, 5 do
        local plainOrd = StallService.RollCustomerOrder(sEco, { force_sku_id = "sku_plain" })
        StallService.ServeOrder(sEco, plainOrd, { is_crit = false }) -- 5 * ¥8 = ¥40，COGS = 5 * ¥3 = ¥15
    end
    assertFn(math.abs(sEco.buildings.stall_today_cogs - 15.0) < 0.01, "ISSUE-032: stall_today_cogs accumulates sold unit cost (¥15)")

    -- 同步租下孵化楼验证分账与首 Bug 单账户入账
    StartupService.SignNapkinBP(sEco)
    StartupService.RentOffice(sEco)
    local pCashBeforeBug = sEco.resources.cash
    local cCashBeforeBug = sEco.startup.company_cash
    StartupService.ResolveOfficeBug(sEco)
    assertFn(math.abs((sEco.resources.cash - pCashBeforeBug) - 2500.0) < 0.01, "ISSUE-032: First bug +¥2,500 credited to personal cash")
    assertFn(math.abs(sEco.startup.company_cash - cCashBeforeBug) < 0.01, "ISSUE-032: First bug does not double-credit company_cash")

    local pCashBeforeSettle = sEco.resources.cash
    local cCashBeforeSettle = sEco.startup.company_cash
    local rep = TimeCycleManager.FinishDay(sEco)
    assertFn(rep.onsite_revenue == 40 and rep.onsite_cogs == 15 and rep.onsite_net == 25, "ISSUE-032: FinishDay computes onsite_net = revenue(40) - cogs(15) = 25")
    assertFn(rep.era_bonus == 125, "ISSUE-032: Bulk stocking does not wipe out era_bonus (25 * 5 = 125)")
    assertFn(math.abs((sEco.resources.cash - pCashBeforeSettle) - rep.personal_cash_delta) < 0.01, "ISSUE-032: personal_cash_delta matches personal cash change")
    assertFn(math.abs(rep.personal_cash_delta - (rep.era_bonus + rep.helper_bonus + rep.graduation_unseal)) < 0.01, "ISSUE-032: company office_net excluded from personal_cash_delta")
    assertFn(math.abs(rep.company_cash_delta - rep.office_net) < 0.01, "ISSUE-032: company_cash_delta matches office_net")
    assertFn(math.abs(sEco.startup.company_cash - math.max(0.0, cCashBeforeSettle + rep.company_cash_delta)) < 0.01, "ISSUE-032: company_cash updated independently")
    assertFn(math.abs(sEco.buildings.stall_today_cogs) < 0.001, "ISSUE-032: stall_today_cogs reset after FinishDay")

    -- 6.3 ISSUE-034: GetHudSummary 按时段区分晴日 / 晴夜 / 阵雨
    local sWeather = GameState.New({ seed = 20150803 })
    sWeather.world.weather = "clear"
    sWeather.world.hour = 10.0
    assertFn(GameState.GetHudSummary(sWeather).weather_label == "晴日", "ISSUE-034: Daytime 10:00 clear reports 晴日")
    sWeather.world.hour = 17.5
    assertFn(GameState.GetHudSummary(sWeather).weather_label == "晴日", "ISSUE-034: Dusk 17:30 clear reports 晴日")
    sWeather.world.hour = 19.0
    assertFn(GameState.GetHudSummary(sWeather).weather_label == "晴夜", "ISSUE-034: Night 19:00 clear reports 晴夜")
    sWeather.world.weather = "rain"
    sWeather.world.hour = 10.0
    assertFn(GameState.GetHudSummary(sWeather).weather_label == "阵雨", "ISSUE-034: Rain always reports 阵雨")
end

--- Phase 2：4 槽位办公管理、Term Sheet 双轨博弈、跑道红警、破产查封→夜市还债翻身、Lv3 网红大排档自测
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunPhase2Tests(assertFn)
    -- 1. Lv3 网红大排档 + 芝士招牌自动解锁 + 2.5s 帮工提速
    local st = GameState.New({ initial_cash = 35000, seed = 2025 })
    QuestManager.Init(st)
    for _, qid in ipairs({ "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06" }) do
        st.quests.states[qid] = "COMPLETED"
    end
    st.quests.states["MQ_07"] = "ACTIVE"
    StallService.BuildLv1Cart(st)
    st.buildings.stall_stock = 30
    local okLv2 = StallService.UpgradeStall(st, 2)
    assertFn(okLv2 == true, "P2: Upgrade Lv2 must succeed")
    local okHelper = StallService.HireParttimeHelper(st)
    assertFn(okHelper == true, "P2: Hire helper must succeed")
    local okLv3, _, newLv3 = StallService.UpgradeStall(st, 3)
    assertFn(okLv3 == true and newLv3 == 3, "P2: Upgrade Lv3 must succeed")
    assertFn(st.stall.unlocked_skus["sku_signature"] == true, "P2: Lv3 unlocks sku_signature")
    local hTick = StallService.TickHelper(st, 2.6)
    assertFn(hTick.served == true, "P2: Lv3 helper ticks at 2.5s interval")

    -- 2. 4 槽扩建 + Term Sheet 稳健融资 vs 连带担保对赌 + 跑道红警 + 注资 + 分红
    st.resources.cash = 18000
    assertFn(StartupService.SignNapkinBP(st) == true, "P2: Sign BP")
    assertFn(StartupService.RentOffice(st) == true, "P2: Rent office slot 1")
    local okFix = StartupService.ResolveOfficeBug(st)
    assertFn(okFix == true and st.buildings.office_prototype_done == true, "P2: Resolve first bug")
    st.startup.pmf = 40.0

    local angelSheets = StartupService.GetTermSheets(st)
    assertFn(#angelSheets == 3, "P2: Angel round offers 3 term sheets")
    local okAngel = StartupService.AcceptTermSheet(st, "angel_steady")
    assertFn(okAngel == true and st.startup.vc_round == "angel", "P2: Accept clean angel sheet")
    assertFn(st.startup.has_personal_guarantee == false, "P2: Clean angel sheet has no personal guarantee")
    local eqSum = st.startup.equity_player + st.startup.equity_partner + st.startup.equity_investor
    assertFn(math.abs(eqSum - 100.0) <= 0.2, "P2: Equity sum remains 100%")

    -- 使用公司专户建设槽位 2 & 槽位 3 并验证服务器机柜被动收益
    local okS2 = StartupService.BuildSlot(st, 2)
    local okS3 = StartupService.BuildSlot(st, 3)
    assertFn(okS2 == true and okS3 == true, "P2: Slots 2 & 3 built from company cash")
    local pmfBeforeTick = st.startup.pmf
    local tickSrv = StartupService.TickOffice(st, 6.2)
    assertFn(tickSrv.pmf_gained > 0.0 and st.startup.pmf > pmfBeforeTick, "P2: Slot 3 office ticks PMF research")

    -- 测试跑道红警与紧急注资恢复
    st.startup.company_cash = 800.0
    StartupService.RecalculateMetrics(st)
    assertFn(st.startup.runway_alert == true, "P2: Runway <= 3.0 days raises red alert")
    st.resources.cash = 15000.0
    local okInj = StartupService.InjectCompanyCash(st, 9000)
    assertFn(okInj == true and st.startup.runway_alert == false, "P2: InjectCompanyCash clears red alert")

    -- 测试无个人担保清算 -> personal_debt == 0（Series A 高烧钱满日结算下资金耗尽自然触发查封）
    st.startup.vc_round = "series_a"
    st.startup.company_cash = 100.0
    st.world.day_elapsed_sec = TimeCycleManager.SECONDS_PER_DAY
    StartupService.RecalculateMetrics(st)
    local repCleanBk = TimeCycleManager.FinishDay(st)
    assertFn(repCleanBk.bankrupt_triggered == true and st.startup.bankrupt_sealed == true, "P2: FinishDay cash exhaustion seals office")
    assertFn(st.debt_and_buffs.personal_debt == 0.0, "P2: Clean VC sheet causes 0 personal debt on bankruptcy")

    -- 测试有个人担保融资 -> 破产背债 + 降维打击 9 折补货 + 日结 40% 自动还债 + 还清重开 + 2023 OPC
    assertFn(StartupService.ReopenOffice(st) == true, "P2: Zero-debt bankrupt office can reopen")
    assertFn(st.startup.bankrupt_sealed == false and st.startup.active == true, "P2: Seal cleared on reopen")
    TimeCycleManager.AdvanceEra(st, 2018)
    st.startup.pmf = 82.0
    st.startup.vc_round = "angel"
    local okSeriesA = StartupService.AcceptTermSheet(st, "a_aggressive")
    assertFn(okSeriesA == true and st.startup.has_personal_guarantee == true, "P2: Aggressive Series A carries guarantee")
    local okBk2, _, bkDet = StartupService.TriggerBankruptcy(st, { custom_debt = 10000 })
    assertFn(okBk2 == true and bkDet ~= nil and bkDet.debt_added == 10000, "P2: Guaranteed bankruptcy accrues personal debt")
    assertFn(st.debt_and_buffs.buff_demotion_strike == true, "P2: Demotion strike buff enabled")

    local packs = StallService.GetSupplyPacks(st)
    local Economy = require("core.Economy")
    local expected2018Disc = math.floor(Economy.Scale(60, 2018, "cost") * 0.9 + 0.5)
    assertFn(packs[1] ~= nil and packs[1].cost == expected2018Disc, "P2: Demotion strike buff gives 10% supply discount on CPI-scaled pack")

    -- 夜市出餐日结自动 40% 还债
    st.buildings.stall_today_sales = 10
    st.buildings.stall_today_revenue = 220
    st.buildings.stall_today_cogs = 70
    local repDebt = TimeCycleManager.FinishDay(st)
    assertFn(repDebt.debt_repaid > 0 and st.debt_and_buffs.personal_debt < 10000, "P2: FinishDay repays 40% personal debt")

    -- 手动全额还清并重开 + 2023 灵犀 AI 一人公司
    st.resources.cash = 95000
    local okRepay, _, rDet = StartupService.RepayDebt(st, 20000)
    assertFn(okRepay == true and rDet ~= nil and rDet.debt_just_cleared == true and st.debt_and_buffs.debt_cleared == true, "P2: Manual RepayDebt clears remaining debt")
    assertFn(StartupService.ReopenOffice(st) == true, "P2: Reopen office after clearing debt")
    TimeCycleManager.AdvanceEra(st, 2023)
    local okSlot4 = StartupService.BuildSlot(st, 4)
    assertFn(okSlot4 == true and st.startup.pivoted_to_opc == true and st.startup.route_id == "SU-11", "P2: 2023 Slot 4 pivots to AI OPC")
end

--- 7. Phase 3：2018->2035 跨年代主线链 MQ_02_01..MQ_05_02 + Lv4 临街玻璃门实体店 + 2023 OPC 一键转型 + 2035 终局结算
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunPhase3Tests(assertFn)
    assertFn(type(QuestsData.PHASE3_CHAIN_ORDER) == "table" and #QuestsData.PHASE3_CHAIN_ORDER == 9, "P3: PHASE3_CHAIN_ORDER has 9 quests")
    assertFn(EraData.getEraGroup(2020) == "Era_2020_Resilience", "P3: 2020 era group matches Era_2020_Resilience")
    assertFn(EraData.getEraGroup(2023) == "Era_2023_AI_Revival", "P3: 2023 era group matches Era_2023_AI_Revival")
    assertFn(EraData.getEraGroup(2030) == "Era_2030_NearFuture", "P3: 2030 era group matches Era_2030_NearFuture")

    local st = GameState.New({ regret_id = "REGRET_01", seed = 20200315 })
    QuestManager.Init(st)
    -- 快速解锁并完成第一章 MQ_01..MQ_10（确保在 2018 MQ_02_01 状态起步）
    for i = 1, #QuestsData.MAIN_CHAIN_ORDER do
        local qid = QuestsData.MAIN_CHAIN_ORDER[i]
        st.quests.states[qid] = "COMPLETED"
    end
    TimeCycleManager.AdvanceEra(st, 2018)
    QuestManager.StartQuest(st, "MQ_02_01")

    -- Lv3 -> Lv4 临街玻璃门实体小店升级 + 每 5 秒被动堂食营收验证
    st.buildings.stall_level = 3
    st.stall.level = 3
    st.resources.cash = 120000.0
    local EconomyP3 = require("core.Economy")
    local expectedCost4 = EconomyP3.Scale(80000.0, 2018, "cost")
    local canUp4, _, cost4 = StallService.CanUpgradeStall(st, 4)
    assertFn(canUp4 == true and math.abs(cost4 - expectedCost4) < 1.0, "P3: CanUpgradeStall(4) ready at Lv3 with cash=120k")
    local okLv4, _, newLv = StallService.UpgradeStall(st, 4)
    assertFn(okLv4 == true and newLv == 4 and st.buildings.stall_level == 4, "P3: UpgradeStall(4) reaches Stall_Lv4_Shop")
    assertFn(math.abs(StallService.GetCookDuration(st) - 0.8) < 0.01, "P3: Lv4 cook duration is 0.8s")
    local cashBeforePassive = st.resources.cash
    local pOut = StallService.TickPassiveIncome(st, 5.1)
    assertFn(pOut.triggered == true and pOut.amount > 0 and st.resources.cash > cashBeforePassive, "P3: Lv4 TickPassiveIncome awards passive cash every 5s")

    -- Ch2: MQ_02_01 (talk a_qi) -> MQ_02_02 (serve 3) -> MQ_02_03 (move monument -> 2020)
    QuestManager.Notify(st, "talk", "a_qi", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_02_01") and QuestManager.IsActive(st, "MQ_02_02"), "P3: MQ_02_01 unlocks MQ_02_02")
    QuestManager.Notify(st, "serve", "stall_grill_01", 3)
    assertFn(QuestManager.IsCompleted(st, "MQ_02_02") and QuestManager.IsActive(st, "MQ_02_03"), "P3: MQ_02_02 unlocks MQ_02_03")
    TimeCycleManager.AdvanceEra(st, 2020)
    assertFn(st.world.era_group == "Era_2020_Resilience", "P3: AdvanceEra(2020) updates world era_group")
    QuestManager.Notify(st, "move", "LM_A5_monument", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_02_03") and QuestManager.IsActive(st, "MQ_03_01"), "P3: MQ_02_03 unlocks MQ_03_01")

    -- Ch3: MQ_03_01 (talk lao_chen) -> MQ_03_02 (move monument -> 2023)
    QuestManager.Notify(st, "talk", "lao_chen", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_03_01") and QuestManager.IsActive(st, "MQ_03_02"), "P3: MQ_03_01 unlocks MQ_03_02")
    TimeCycleManager.AdvanceEra(st, 2023)
    assertFn(st.world.era_group == "Era_2023_AI_Revival", "P3: AdvanceEra(2023) updates world era_group")
    QuestManager.Notify(st, "move", "LM_A5_monument", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_03_02") and QuestManager.IsActive(st, "MQ_04_01"), "P3: MQ_03_02 unlocks MQ_04_01")

    -- Ch4: 2023 OPC 一键转型 + SyncExistingProgress 幂等补完 MQ_04_01 -> MQ_04_02 (2030)
    assertFn(StartupService.CanPivotToOPC(st) == true, "P3: CanPivotToOPC returns true in 2023")
    local okOpc = StartupService.PivotToOPC(st)
    assertFn(okOpc == true and st.startup.pivoted_to_opc == true and st.buildings.office_slots[4] == true, "P3: PivotToOPC activates SU-11 and Slot 4")
    local syncRes = QuestManager.SyncExistingProgress(st)
    assertFn(syncRes.changed == true and QuestManager.IsCompleted(st, "MQ_04_01") and QuestManager.IsActive(st, "MQ_04_02"), "P3: SyncExistingProgress completes MQ_04_01 on OPC pivot")
    TimeCycleManager.AdvanceEra(st, 2030)
    assertFn(st.world.era_group == "Era_2030_NearFuture", "P3: AdvanceEra(2030) updates world era_group")
    QuestManager.Notify(st, "move", "LM_A5_monument", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_04_02") and QuestManager.IsActive(st, "MQ_05_01"), "P3: MQ_04_02 unlocks MQ_05_01")

    -- Ch5: MQ_05_01 (talk su_nian) -> MQ_05_02 (move monument -> 2035 Finale + EndingEvaluator)
    QuestManager.Notify(st, "talk", "su_nian", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_05_01") and QuestManager.IsActive(st, "MQ_05_02"), "P3: MQ_05_01 unlocks MQ_05_02")
    TimeCycleManager.AdvanceEra(st, 2035)
    QuestManager.Notify(st, "move", "LM_A5_monument", 1)
    assertFn(QuestManager.IsCompleted(st, "MQ_05_02"), "P3: MQ_05_02 completes full 2015-2035 questline")

    local eval = EndingEvaluator.Evaluate(st, { skip_save_meta = true, mark_finished = true })
    assertFn(type(eval) == "table" and type(eval.ending_id) == "string" and type(eval.grade) == "string", "P3: 2035 EndingEvaluator returns valid ending and grade")
    assertFn(type(eval.scores) == "table" and type(eval.scores.wealth) == "number", "P3: 2035 EndingEvaluator returns 6-axis radar scores")
    assertFn(st.finished == true and type(st.ending_result) == "table", "P3: 2035 EndingEvaluator marks run finished")
end

--- Phase 4 体检升级回归：时代抉择 (EraChoiceService) + 烹饪连击暴击 + Lv3/Lv4 半价抄底折扣
---@param assertFn fun(cond: boolean, msg: string)
function SelfTest3D.RunPhase4AuditTests(assertFn)
    local st = GameState.New({ regret_id = "REGRET_01" })
    QuestManager.Init(st)
    st.resources.cash = 30000.0
    StallService.BuySupply(st, "pack_full")
    StallService.BuildLv1Cart(st)
    st.quests.states["MQ_06"] = "COMPLETED"

    -- 1. 烹饪连击暴击倍率与断连复位
    local plainOrder = { sku_id = "sku_plain", short_label = "原味", price = 10, cost = 3 }
    local r1 = StallService.ServeOrder(st, plainOrder, { is_crit = true })
    local r2 = StallService.ServeOrder(st, plainOrder, { is_crit = true })
    local r3 = StallService.ServeOrder(st, plainOrder, { is_crit = true })
    assertFn(r1.crit_streak == 1 and r2.crit_streak == 2 and r3.crit_streak == 3, "P4: crit_streak increments 1->2->3")
    assertFn(r2.streak_bonus > 0 and r3.streak_bonus > r2.streak_bonus, "P4: crit_streak scales bonus payout")
    local rBreak = StallService.ServeOrder(st, plainOrder, { is_crit = false })
    assertFn(rBreak.crit_streak == 0 and st.stall.max_crit_streak == 3, "P4: non-crit breaks crit_streak and keeps max_crit_streak")

    -- 2. 时代抉择 (4 个路口均有效、幂等防重复、特殊词条生效)
    local keys = { "era_2018_viral", "era_2020_resilience", "era_2023_ai_wave", "era_2030_letter" }
    for i = 1, #keys do
        local cfg = EraChoiceService.GetChoiceConfig(keys[i], st)
        assertFn(cfg ~= nil and type(cfg.options) == "table" and #cfg.options == 3, "P4: EraChoice config exists with 3 options for " .. keys[i])
    end

    local ok2018 = EraChoiceService.ApplyChoice(st, "era_2018_viral", "craft_word_of_mouth")
    assertFn(ok2018 and st.stall.has_viral_buff == true, "P4: 2018 craft_word_of_mouth grants has_viral_buff")
    local dup2018 = EraChoiceService.ApplyChoice(st, "era_2018_viral", "mcn_blitz")
    assertFn(not dup2018, "P4: EraChoice enforces once-only idempotency")

    local rViral = StallService.ServeOrder(st, plainOrder, { is_crit = false })
    assertFn(rViral.gross_price == 12, "P4: has_viral_buff boosts gross_price by +15% (10->12)")

    local ok2020 = EraChoiceService.ApplyChoice(st, "era_2020_resilience", "bottom_fish_shop")
    assertFn(ok2020 and math.abs((st.stall.lv3_lv4_discount or 0.0) - 0.50) < 0.01, "P4: 2020 bottom_fish_shop grants 50% Lv3/Lv4 discount")
    assertFn(StallService.UpgradeStall(st, 2), "P4: Lv2 upgrade succeeds before discounted Lv3 check")
    local _, _, lv3Cost = StallService.CanUpgradeStall(st, 3)
    assertFn(math.abs(lv3Cost - 9000.0) < 1.0, "P4: Lv3 cost halved to 9000 after bottom_fish_shop")
    assertFn(StallService.UpgradeStall(st, 3), "P4: Lv3 upgrade succeeds at discounted cost")
    local _, _, lv4Cost = StallService.CanUpgradeStall(st, 4)
    assertFn(math.abs(lv4Cost - 40000.0) < 1.0, "P4: Lv4 cost halved to 40000 after bottom_fish_shop")

    local ok2023 = EraChoiceService.ApplyChoice(st, "era_2023_ai_wave", "ai_plus_flagship")
    local ok2030 = EraChoiceService.ApplyChoice(st, "era_2030_letter", "toast_original_heart")
    assertFn(ok2023 and ok2030 and EraChoiceService.GetChosenCount(st) == 4, "P4: All 4 era choices recorded cleanly")
end

--- 运行全部 3D 核心逻辑自测
---@param customAssert? fun(cond: boolean, msg: string)
---@return table report
function SelfTest3D.RunAll(customAssert)
    local passed = 0
    local failed = 0
    local failures = {}

    local function assertFn(cond, msg)
        if cond then
            passed = passed + 1
        else
            failed = failed + 1
            table.insert(failures, tostring(msg))
        end
        if type(customAssert) == "function" then
            customAssert(cond == true, tostring(msg))
        end
    end

    SelfTest3D.RunDataChecks(assertFn)
    local finalState = SelfTest3D.RunChapter1Chain(assertFn)
    SelfTest3D.RunTimeoutFallbackTest(assertFn)
    SelfTest3D.RunSaveV2Tests(assertFn, finalState)
    SelfTest3D.RunWave1RegressionTests(assertFn)
    SelfTest3D.RunWave2RegressionTests(assertFn)
    SelfTest3D.RunPhase2Tests(assertFn)
    SelfTest3D.RunPhase3Tests(assertFn)
    SelfTest3D.RunPhase4AuditTests(assertFn)

    local report = {
        ok = (failed == 0),
        passed = passed,
        failed = failed,
        failures = failures,
        final_year = finalState.year,
        final_era = finalState.world.era_group,
        final_cash = finalState.resources.cash,
        final_cash_text = GameState.FormatMoney(finalState.resources.cash),
        quests_completed = finalState.quests.completed_count,
    }

    print(string.format(
        "[SelfTest3D] passed=%d failed=%d | year=%d era=%s cash=%s quests=%d",
        passed,
        failed,
        math.floor(GameState.SafeNum(report.final_year, 2015)),
        tostring(report.final_era),
        tostring(report.final_cash_text),
        math.floor(GameState.SafeNum(report.quests_completed, 0))
    ))
    if failed > 0 then
        for i = 1, #failures do
            print("[SelfTest3D FAIL] " .. failures[i])
        end
    end

    return report
end

-- 作为独立 --entry core/SelfTest3D.lua 运行时，提供空 Start() 入口（绝不覆盖已有 Start）
if rawget(_G, "Start") == nil then
    rawset(_G, "Start", function() end)
end

-- 当作为 preview validate --validate-test core/SelfTest3D.lua 加载时自动运行并上报 V.assert
local validator = rawget(_G, "V")
if type(validator) == "table" and type(validator.assert) == "function" and not rawget(_G, "__SELFTEST3D_SCHEDULED") then
    rawset(_G, "__SELFTEST3D_SCHEDULED", true)
    local function runWithV()
        local rep = SelfTest3D.RunAll(function(cond, msg)
            validator.assert(cond, msg)
        end)
        validator.assert(rep.ok == true, "SelfTest3D RunAll must have 0 failures")
    end
    if type(validator.atFrame) == "function" then
        validator.atFrame(2, runWithV)
    else
        runWithV()
    end
end

return SelfTest3D
