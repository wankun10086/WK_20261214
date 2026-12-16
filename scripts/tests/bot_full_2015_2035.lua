-- ============================================================================
-- scripts/tests/bot_full_2015_2035.lua
-- 《如果当年》3D 真实物理跑图 2015→2035 全时代通关与升级体验验收 Bot
-- 纪律：
--   - 全程仅走 _G.__BOT_API.SteerWorld 真实 KCC + PhysicsWorld 碰撞移动，零 Teleport 作弊；
--   - 覆盖 2015 (MQ_01-MQ_10) -> 2018 (阿柒+爆单+风口抉择+天使融资) -> 2020 (老陈保供+抄底升Lv3)
--     -> 2023 (Slot 4 auto_hold 转 OPC + AI赋能升Lv4实体小店) -> 2030 (苏念重叙+回信抉择) -> 2035 终局；
--   - 硬断言：0 P0/P1 问题、0 卡死、4 次时代抉择全部完成、连击暴击生效、[公司] 胶囊可用、Lv4 实体店落成。
-- ============================================================================

local BotController = require("tests.bot_common")

local MAX_FRAMES = 10400

local bot = BotController.New("bot_full_2015_2035", { shotsDir = "bot_shots_full" })

---@param b BotController
local function dismissTransientModal(b)
    local sn = b:Snap()
    if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
        b.api_.TriggerHudButton("close_modal")
        b:WaitFrames(4)
    end
end

---@param b BotController
---@param stepId string
---@param doneFn fun(snap: table): boolean
---@param expectCtxId? string
---@return boolean ok, string modeUsed, number waitSec
local function waitAutoHoldOrFallback(b, stepId, doneFn, expectCtxId)
    local ok, elapsed, snap = b:WaitUntil(function(sn)
        if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
            b.api_.TriggerHudButton("close_modal")
        end
        return doneFn(sn)
    end, 3.4)
    if ok then
        return true, "auto_hold", elapsed
    end
    local ctxId = snap.activeContext and snap.activeContext.id or "nil"
    local ctxProg = snap.activeContext and snap.activeContext.progress or -1
    b:RecordIssue("P1", stepId .. "_AUTOHOLD_TIMEOUT", string.format(
        "auto_hold failed within 3.4s; pos=(%.2f,%.2f) activeCtx=%s expect=%s prog=%.2f label='%s' sub='%s'",
        snap.pos.x, snap.pos.z, tostring(ctxId), tostring(expectCtxId), tonumber(ctxProg) or -1,
        tostring(snap.activeContext and snap.activeContext.label or ""),
        tostring(snap.activeContext and snap.activeContext.subLabel or "")
    ))
    local pressed = b.api_.PressInteract()
    b:WaitSeconds(0.5)
    local afterSnap = b:Snap()
    if doneFn(afterSnap) then
        return true, "button_fallback(pressed=" .. tostring(pressed) .. ")", elapsed + 0.5
    end
    return false, "failed", elapsed + 0.5
end

---@param b BotController
---@param stepId string
---@param targetDoneFn fun(snap: table): boolean
---@param maxWaitSec number
---@return table stats
local function cookOrdersLoop(b, stepId, targetDoneFn, maxWaitSec)
    local t0 = b.elapsed_
    local startSnap = b:Snap()
    local raw = b:Raw()
    local startServed = raw.state and raw.state.stall and raw.state.stall.total_served or 0
    local startCrit = raw.state and raw.state.stall and raw.state.stall.crit_served or 0
    local flipCooldown = 0.0
    local critAttempts = 0

    while (b.elapsed_ - t0) < maxWaitSec do
        local snap = b:Snap()
        if targetDoneFn(snap) then
            break
        end
        if snap.modals.anyOpen then
            if snap.modals.contextMode == "day_settlement" then
                b.api_.TriggerHudButton("close_modal")
                b:WaitFrames(4)
            else
                break
            end
        end

        local distCook = BotController.DistXZ(snap.pos, { x = -17.8, z = 3.0 })
        if distCook > 1.75 then
            b:NavigateTo({ x = -17.8, z = 3.0 }, { label = stepId .. "_recenter", arriveRadius = 1.2, timeoutSec = 5.0 })
        end

        if snap.stallStock <= 0 then
            b:RecordIssue("P1", stepId .. "_OUT_OF_STOCK", string.format("Stock hit 0 during %s", stepId))
            break
        end

        if flipCooldown > 0.0 then
            flipCooldown = flipCooldown - b.lastDt_
        end

        local ctx = snap.activeContext --[[@as any]]
        if ctx ~= nil and ctx.id == "stall_grill_01" and snap.frontCustomer ~= nil and type(ctx.progress) == "number" then
            if flipCooldown <= 0.0 and ctx.progress >= 0.65 and ctx.progress <= 0.95 then
                critAttempts = critAttempts + 1
                b.api_.PressInteract()
                flipCooldown = 0.45
            end
        end
        b:YieldFrame()
    end

    local endSnap = b:Snap()
    local endServed = raw.state and raw.state.stall and raw.state.stall.total_served or 0
    local endCrit = raw.state and raw.state.stall and raw.state.stall.crit_served or 0
    return {
        ok = targetDoneFn(endSnap),
        elapsed = b.elapsed_ - t0,
        servedDelta = endServed - startServed,
        critDelta = endCrit - startCrit,
        critAttempts = critAttempts,
        cashBefore = startSnap.cash,
        cashAfter = endSnap.cash,
        stockAfter = endSnap.stallStock,
    }
end

--- 走去南门纪念碑触发跨年运镜并处理 4s flyover + era_banner
---@param b BotController
---@param stepId string
---@param targetYear integer
---@param expectNextQuest string|nil
---@param fromInsideOffice? boolean
local function triggerMonumentTransition(b, stepId, targetYear, expectNextQuest, fromInsideOffice)
    dismissTransientModal(b)
    -- 若离夜已近 (hour >= 22.8)，原地快速等 2s 或在走之前先清理可能弹出的日结，避免步行途中被 23:30 弹窗打断引发假卡死
    local preWps = {}
    if fromInsideOffice then
        table.insert(preWps, { x = 11.2, z = 9.0 })
        table.insert(preWps, { x = 0.0, z = -2.0 })
    else
        local sn = b:Snap()
        if sn.pos.z > -4.0 and sn.pos.x < -12.0 then
            table.insert(preWps, { x = -14.2, z = -5.0 })
            table.insert(preWps, { x = -14.2, z = -12.5 })
        elseif sn.pos.z > -7.5 then
            table.insert(preWps, { x = -8.6, z = -8.5 })
        end
    end
    table.insert(preWps, { x = -9.5, z = -12.5 })

    local function navTargetWrapper()
        local sn = b:Snap()
        if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
            b.api_.TriggerHudButton("close_modal")
        end
        return nil
    end
    local _ = navTargetWrapper

    local navOk, navSt = b:FollowWaypoints(preWps, {
        label = stepId .. "_monument",
        arriveRadius = 2.0,
        waypointRadius = 1.8,
        timeoutSec = 30.0,
        maxStucks = 5,
        untilFn = function(sn)
            if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
                b.api_.TriggerHudButton("close_modal")
            end
            return sn.activeContext ~= nil and sn.activeContext.id == "LM_A5_monument"
        end,
    })

    local eraStartOk, eraMode = waitAutoHoldOrFallback(b, stepId .. "_ERA", function(sn)
        return sn.flyoverActive == true or sn.year >= targetYear
    end, "LM_A5_monument")
    b:Check(navOk and eraStartOk, stepId .. "_FLYOVER_START",
        string.format("nav=%s mode=%s flyover=%s year=%d", tostring(navOk), eraMode, tostring(b:Snap().flyoverActive), b:Snap().year), true)

    local flyDone, flyWait, endSnap = b:WaitUntil(function(sn)
        return (not sn.flyoverActive) and sn.modals.contextModal and sn.modals.contextMode == "era_banner"
    end, 7.5)
    b:WaitSeconds(0.2)
    endSnap = b:Snap()

    b:Check(flyDone and endSnap.year >= targetYear, stepId .. "_ERA_BANNER",
        string.format("targetYear=%d actualYear=%d flyDone=%s wait=%.2fs modal=%s",
            targetYear, endSnap.year, tostring(flyDone), flyWait, tostring(endSnap.modals.contextMode)), true)

    b.api_.ClickWidget("era_banner_btn_go")
    b:WaitFrames(6)
    -- M5 跨年若排队弹出年度经营报告，完成年度小抉择并关闭
    local postBannerSnap = b:Snap()
    if postBannerSnap.modals.contextModal and postBannerSnap.modals.contextMode == "annual_report" then
        local okAnnualChoice = b.api_.ClickWidget("annual_choice_opt_1")
        if not okAnnualChoice then
            b.api_.TriggerHudButton("close_modal")
        end
        b:WaitFrames(6)
    end

    if expectNextQuest ~= nil then
        local after = b:Snap()
        b:Check(after.questStates[expectNextQuest] == "ACTIVE", stepId .. "_NEXT_QUEST_" .. expectNextQuest,
            string.format("After %d banner, %s=%s tracked=%s",
                targetYear, expectNextQuest, tostring(after.questStates[expectNextQuest]),
                tostring(after.trackedQuest and after.trackedQuest.quest_id)))
    end
    return navSt
end

bot:Start(function(b)
    local api = b.api_
    b:WaitFrames(8)

    -- ========================================================================
    -- 0. 2015 开局
    -- ========================================================================
    local okStart = api.StartNewGame("REGRET_01")
    b:Check(okStart, "FULL_BOOT_START", "Started REGRET_01 from QuickStartOverlay", true)
    b:WaitFrames(6)

    -- ========================================================================
    -- 1. MQ_01..MQ_04 (老周 -> 借车 -> 买20份料 -> 支Lv1摊)
    -- ========================================================================
    b:NavigateTo({ x = -12.5, z = -18.0 }, {
        label = "MQ_01_laozhou",
        arriveRadius = 2.0,
        timeoutSec = 20.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "npc:lao_zhou" end,
    })
    b:WaitSeconds(0.15)
    api.PressInteract()
    b:WaitSeconds(0.25)
    b:Check(b:Snap().questStates.MQ_01 == "COMPLETED", "FULL_MQ_01", "MQ_01 completed", true)

    b:NavigateTo({ x = -14.0, z = -18.0 }, {
        label = "MQ_02_cart",
        arriveRadius = 1.6,
        timeoutSec = 15.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "prop_laozhou_cart" end,
    })
    local mq02Ok = waitAutoHoldOrFallback(b, "FULL_MQ_02", function(sn) return sn.questStates.MQ_02 == "COMPLETED" end, "prop_laozhou_cart")
    b:Check(mq02Ok, "FULL_MQ_02", "MQ_02 completed", true)

    b:NavigateTo({ x = -24.5, z = -6.0 }, {
        label = "MQ_03_supply",
        arriveRadius = 1.9,
        timeoutSec = 24.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "LM_B2_supply" end,
    })
    b:WaitSeconds(0.15)
    api.PressInteract()
    b:WaitFrames(4)
    api.SelectSupplyPack("pack_light")
    b:WaitSeconds(0.25)
    b:Check(b:Snap().questStates.MQ_03 == "COMPLETED", "FULL_MQ_03", "MQ_03 completed", true)

    b:NavigateTo({ x = -19.5, z = 3.0 }, {
        label = "MQ_04_lv1",
        arriveRadius = 1.6,
        timeoutSec = 20.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_pad_lv1" end,
    })
    local mq04Ok = waitAutoHoldOrFallback(b, "FULL_MQ_04", function(sn) return sn.questStates.MQ_04 == "COMPLETED" and sn.stallLevel >= 1 end, "stall_pad_lv1")
    b:Check(mq04Ok, "FULL_MQ_04", "MQ_04 Lv1 built", true)

    -- ========================================================================
    -- 2. MQ_05 + MQ_06 (连击暴击 + 阵雨撑棚 + 林默5份 + 首夜日结)
    -- ========================================================================
    b:NavigateTo({ x = -17.8, z = 3.0 }, {
        label = "MQ_05_cook",
        arriveRadius = 1.2,
        timeoutSec = 15.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_grill_01" end,
    })
    local mq05Stats = cookOrdersLoop(b, "MQ_05", function(sn) return sn.questStates.MQ_05 == "COMPLETED" end, 45.0)
    b:Check(mq05Stats.ok, "FULL_MQ_05", string.format("served=%d crits=%d maxStreak=%d", mq05Stats.servedDelta, mq05Stats.critDelta, b:Snap().maxCritStreak or 0), true)

    b:WaitSeconds(0.3)
    b:FollowWaypoints({ { x = -17.5, z = 5.2 }, { x = -19.5, z = 5.2 } }, {
        label = "MQ_06_awning",
        arriveRadius = 1.4,
        waypointRadius = 1.2,
        timeoutSec = 16.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_rain_switch" end,
    })
    local awOk = waitAutoHoldOrFallback(b, "FULL_MQ_06_AWNING", function(sn) return sn.rainAwningUp == true end, "stall_rain_switch")
    b:Check(awOk, "FULL_MQ_06_AWNING", "Rain awning up", true)

    b:FollowWaypoints({ { x = -17.5, z = 5.2 }, { x = -17.8, z = 3.0 } }, {
        label = "MQ_06_cook",
        arriveRadius = 1.25,
        waypointRadius = 1.2,
        timeoutSec = 15.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_grill_01" end,
    })
    local mq06Stats = cookOrdersLoop(b, "MQ_06", function(sn) return sn.questStates.MQ_06 == "COMPLETED" end, 45.0)
    b:WaitSeconds(0.35)
    local settleSnap = b:Snap()
    b:Check(mq06Stats.ok and settleSnap.questStates.MQ_06 == "COMPLETED", "FULL_MQ_06",
        string.format("MQ_06 completed cash=%.0f maxCritStreak=%d", settleSnap.cash, settleSnap.maxCritStreak or 0), true)
    b:Check((settleSnap.maxCritStreak or 0) >= 2, "P4_COOK_CRIT_STREAK_ACTIVE",
        "Cooking crit streak reached >= 2 (maxCritStreak=" .. tostring(settleSnap.maxCritStreak) .. ")", true)
    if settleSnap.modals.contextModal then
        api.TriggerHudButton("close_modal")
        b:WaitFrames(5)
    end

    -- ========================================================================
    -- 3. MQ_07 -> MQ_08 -> MQ_09 -> [公司] 快捷胶囊验证 -> 跨入 2018
    -- ========================================================================
    b:FollowWaypoints({ { x = -17.5, z = 0.2 }, { x = -19.5, z = 0.2 } }, {
        label = "MQ_07_lv2",
        arriveRadius = 1.4,
        waypointRadius = 1.2,
        timeoutSec = 15.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_pad_lv2" end,
    })
    local lv2Ok = waitAutoHoldOrFallback(b, "FULL_MQ_07_LV2", function(sn) return sn.stallLevel >= 2 end, "stall_pad_lv2")
    b:Check(lv2Ok, "FULL_MQ_07_LV2", "Stall Lv2 upgraded", true)

    b:NavigateTo({ x = -17.2, z = 0.2 }, {
        label = "MQ_07_helper",
        arriveRadius = 1.35,
        timeoutSec = 15.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_hire_helper" end,
    })
    local helpOk = waitAutoHoldOrFallback(b, "FULL_MQ_07_HELPER", function(sn) return sn.hasHelper and sn.questStates.MQ_07 == "COMPLETED" end, "stall_hire_helper")
    b:Check(helpOk, "FULL_MQ_07_HELPER", "Helper hired & MQ_07 complete", true)

    b:NavigateTo({ x = 13.5, z = -4.0 }, {
        label = "MQ_08_cafe",
        arriveRadius = 2.0,
        timeoutSec = 26.0,
        untilFn = function(sn) return sn.activeContext and (sn.activeContext.id == "npc:zhou_zijie" or sn.activeContext.id == "LM_C1_patio") end,
    })
    b:WaitSeconds(0.15)
    api.PressInteract()
    b:WaitSeconds(0.3)
    b:Check(b:Snap().questStates.MQ_08 == "COMPLETED", "FULL_MQ_08", "MQ_08 signed BP", true)

    b:NavigateTo(function()
        local sn = b:Snap()
        return sn.guidedTargetPos or sn.trackedTargetPos or { x = 16.0, z = 7.5 }
    end, {
        label = "MQ_09_slot1",
        arriveRadius = -1,
        timeoutSec = 24.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "office_pad_slot1" end,
    })
    local rentOk = waitAutoHoldOrFallback(b, "FULL_MQ_09_RENT", function(sn) return sn.officeRented == true end, "office_pad_slot1")
    b:Check(rentOk, "FULL_MQ_09_RENT", "Office rented", true)
    b:WaitSeconds(1.6)
    local zhouPos = (b:Snap().visualSync and b:Snap().visualSync.zhouPos) or { x = 16.0, z = 8.5 }
    b:NavigateTo({ x = tonumber(zhouPos.x) or 16.0, z = tonumber(zhouPos.z) or 8.5 }, {
        label = "MQ_09_bug",
        arriveRadius = -1,
        timeoutSec = 12.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "office_bug_zhou" end,
    })
    b:WaitSeconds(0.15)
    api.PressInteract()
    b:WaitSeconds(0.35)
    local afterMq09 = b:Snap()
    b:Check(afterMq09.questStates.MQ_09 == "COMPLETED", "FULL_MQ_09", "MQ_09 prototype done cash=" .. tostring(afterMq09.cash), true)

    -- 验真：底部栏 [公司] 快捷胶囊立即可见且能一键打开创业驾驶舱！
    b:Check(afterMq09.hudStartupPillVisible == true, "P4_HUD_STARTUP_PILL_VISIBLE",
        "hud_pill_startup visible after MQ_09", true)
    local okOpenCo = api.TriggerHudButton("open_startup")
    b:WaitFrames(4)
    local dashSnap = b:Snap()
    b:Check(okOpenCo and dashSnap.modals.contextMode == "startup_dashboard", "P4_HUD_STARTUP_PILL_OPENS_DASHBOARD",
        "Clicking [公司] pill opened startup_dashboard (mode=" .. tostring(dashSnap.modals.contextMode) .. ")", true)
    api.ClickWidget("su_btn_close")
    b:WaitFrames(4)

    -- 2015 -> 2018
    triggerMonumentTransition(b, "TRANS_2018", 2018, "MQ_02_01", true)

    -- ========================================================================
    -- 4. 2018 第二章：西侧安全走廊绕开老陈岗亭与公交亭找阿柒 -> MQ_02_02 -> 抉择3 + 天使融资
    -- ========================================================================
    local raw2018 = b:Raw()
    local aqiNode = (raw2018.npcs and raw2018.npcs:GetNpcNode("a_qi") or nil) --[[@as any]]
    b:FollowWaypoints({
        { x = -14.2, z = -12.5 }, -- 严格从老陈岗亭 (-12.7..-10.2, -8.2..-5.8) 西侧外沿穿行
        { x = -14.2, z = -4.0 },
        { x = -14.2, z = 4.6 },
    }, {
        label = "MQ_02_01_clear",
        arriveRadius = 1.6,
        waypointRadius = 1.6,
        timeoutSec = 20.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "npc:a_qi" end,
    })
    if not (b:Snap().activeContext and b:Snap().activeContext.id == "npc:a_qi") then
        b:NavigateTo(function()
            local sn = b:Snap()
            if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
                api.TriggerHudButton("close_modal")
            end
            local ax = aqiNode and tonumber(aqiNode.position.x) or -13.6
            local az = aqiNode and tonumber(aqiNode.position.z) or 4.6
            -- 若阿柒北巡至梅姐摊 (-20.4..-18.6, 9.0..12.0) 背后，先绕东侧 x=-15.5, z=12.5 再西切
            if az > 9.0 and ax < -17.5 and sn.pos.x > -17.5 and sn.pos.z < 11.5 then
                return { x = -15.5, z = 12.6 }
            end
            return { x = ax, z = az }
        end, {
            label = "MQ_02_01_aqi",
            arriveRadius = -1,
            timeoutSec = 20.0,
            untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "npc:a_qi" end,
        })
    end
    b:WaitSeconds(0.35)
    api.PressInteract()
    b:WaitSeconds(0.35)
    local afterAqi = b:Snap()
    b:Check(afterAqi.questStates.MQ_02_01 == "COMPLETED", "FULL_MQ_02_01", "MQ_02_01 completed", true)
    if afterAqi.modals.contextModal and afterAqi.modals.contextMode == "chapter1_wrapup" then
        api.ClickWidget("wrapup_btn_explore")
        b:WaitFrames(5)
    end

    if (b:Snap().stallStock or 0) < 5 then
        local preRestock = b:Snap()
        local restockWps = {}
        if preRestock.pos.z > 2.0 and preRestock.pos.x < -17.0 then
            table.insert(restockWps, { x = -16.2, z = 4.2 })
        end
        table.insert(restockWps, { x = -16.2, z = -4.0 })
        table.insert(restockWps, { x = -24.5, z = -6.0 })
        b:FollowWaypoints(restockWps, {
            label = "2018_restock",
            arriveRadius = 1.9,
            waypointRadius = 1.6,
            timeoutSec = 24.0,
            untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "LM_B2_supply" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitFrames(4)
        api.SelectSupplyPack("pack_std")
        b:WaitSeconds(0.25)
    end

    b:NavigateTo({ x = -17.8, z = 3.0 }, {
        label = "MQ_02_02_cook",
        arriveRadius = 1.25,
        timeoutSec = 20.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_grill_01" end,
    })
    local mq0202Stats = cookOrdersLoop(b, "MQ_02_02", function(sn) return sn.questStates.MQ_02_02 == "COMPLETED" end, 35.0)
    b:WaitFrames(6)
    local post0202 = b:Snap()
    b:Check(mq0202Stats.ok and post0202.questStates.MQ_02_02 == "COMPLETED", "FULL_MQ_02_02",
        string.format("MQ_02_02 served=%d cash=%.0f", mq0202Stats.servedDelta, post0202.cash), true)
    b:Check(post0202.modals.contextModal and post0202.modals.contextMode == "era_choice", "P4_2018_ERA_CHOICE_SHOWN",
        "2018 EraChoice modal appeared after MQ_02_02 (mode=" .. tostring(post0202.modals.contextMode) .. ")", true)

    -- 选 3【携爆单数据约见顾明川】：+¥10,000，PMF+20%，公司+¥12,000（S2 两步确认：选中预览 -> 确认此路）
    local okC1Sel = api.ClickWidget("era_choice_opt_3")
    b:WaitFrames(2)
    local okC1 = okC1Sel and api.ClickWidget("era_choice_btn_confirm")
    b:WaitFrames(5)
    local postC1 = b:Snap()
    b:Check(okC1 and postC1.eraChoices.era_2018_viral == "angel_pitch_fasttrack", "P4_2018_ERA_CHOICE_APPLIED",
        "Applied 2018 option 3 cash=" .. tostring(postC1.cash) .. " companyCash=" .. tostring(postC1.companyCash), true)

    -- 用 [公司·融资] 胶囊直达创业驾驶舱并签订天使轮 Term Sheet！
    api.TriggerHudButton("open_startup")
    b:WaitFrames(4)
    local okOpenTs = api.ClickWidget("su_btn_open_termsheet")
    b:WaitFrames(4)
    local tsSnap = b:Snap()
    b:Check(okOpenTs and tsSnap.modals.contextMode == "term_sheet", "P4_OPEN_ANGEL_TERMSHEET",
        "Opened Angel Term Sheet from [公司] pill (mode=" .. tostring(tsSnap.modals.contextMode) .. ")", true)
    local okAcceptTs = api.ClickWidget("ts_btn_accept_angel_steady")
    b:WaitFrames(5)
    b:Check(okAcceptTs and b:Snap().companyCash > postC1.companyCash, "P4_SIGN_ANGEL_TERMSHEET",
        "Signed Angel Term Sheet companyCash=" .. tostring(b:Snap().companyCash), true)

    -- 2018 -> 2020
    triggerMonumentTransition(b, "TRANS_2020", 2020, "MQ_03_01", false)

    -- ========================================================================
    -- 5. 2020 第三章：老陈保供 -> 抄底旺铺 (Lv3/Lv4 半价) -> 回摊真实踩圈升 Lv3！
    -- ========================================================================
    local raw2020 = b:Raw()
    local chenNode = (raw2020.npcs and raw2020.npcs:GetNpcNode("lao_chen") or nil) --[[@as any]]
    -- 先走到老陈岗亭东侧 (-8.6, -7.0) 避开岗亭本体 (-12.7..-10.2, -8.2..-5.8)，再接近当前老陈位置
    b:FollowWaypoints({
        { x = -8.6, z = -9.5 },
        { x = -8.6, z = -6.0 },
    }, {
        label = "MQ_03_01_clear",
        arriveRadius = 1.6,
        waypointRadius = 1.5,
        timeoutSec = 18.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "npc:lao_chen" end,
    })
    if not (b:Snap().activeContext and b:Snap().activeContext.id == "npc:lao_chen") then
        b:NavigateTo(function()
            local sn = b:Snap()
            if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
                api.TriggerHudButton("close_modal")
            end
            if chenNode ~= nil then
                return { x = tonumber(chenNode.position.x) or -9.4, z = tonumber(chenNode.position.z) or -7.0 }
            end
            return sn.guidedTargetPos or { x = -9.4, z = -7.0 }
        end, {
            label = "MQ_03_01_laochen",
            arriveRadius = -1,
            timeoutSec = 24.0,
            untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "npc:lao_chen" end,
        })
    end
    b:WaitSeconds(0.25)
    local preChen = b:Snap()
    b:Check(preChen.activeContext and preChen.activeContext.label == "2020 社区保供对接", "P4_LAOCHEN_MQ0301_PROMPT",
        "Lao Chen contextual label='" .. tostring(preChen.activeContext and preChen.activeContext.label) .. "'", true)

    api.PressInteract()
    b:WaitFrames(6)
    local post0301 = b:Snap()
    b:Check(post0301.questStates.MQ_03_01 == "COMPLETED", "FULL_MQ_03_01", "MQ_03_01 completed", true)
    b:Check(post0301.modals.contextModal and post0301.modals.contextMode == "era_choice", "P4_2020_ERA_CHOICE_SHOWN",
        "2020 EraChoice modal shown (mode=" .. tostring(post0301.modals.contextMode) .. ")", true)

    -- 选 3【抄底盘下临街退租旺铺】：+¥18,000 + Lv3/Lv4 半价（Lv3 仅需 ¥9,000）（S2 两步确认）
    local okC2Sel = api.ClickWidget("era_choice_opt_3")
    b:WaitFrames(2)
    local okC2 = okC2Sel and api.ClickWidget("era_choice_btn_confirm")
    b:WaitFrames(5)
    b:Check(okC2 and b:Snap().eraChoices.era_2020_resilience == "bottom_fish_shop", "P4_2020_ERA_CHOICE_APPLIED",
        "Applied 2020 bottom_fish_shop cash=" .. tostring(b:Snap().cash), true)

    -- 真实走回夜市升 Lv3 圈 (-19.5, 0.2) 踩圈升级 Lv3 网红大排档！
    b:FollowWaypoints({
        { x = -14.5, z = -3.0 },
        { x = -17.5, z = 0.2 },
        { x = -19.5, z = 0.2 },
    }, {
        label = "2020_upgrade_lv3",
        arriveRadius = 1.4,
        waypointRadius = 1.4,
        timeoutSec = 24.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "stall_pad_lv3" end,
    })
    local lv3Ok, lv3Mode = waitAutoHoldOrFallback(b, "P4_LV3_PATIO", function(sn) return sn.stallLevel >= 3 end, "stall_pad_lv3")
    b:Check(lv3Ok and b:Snap().stallLevel >= 3, "P4_STALL_LV3_BUILT",
        string.format("Upgraded organically to Lv3 via %s cash=%.0f", tostring(lv3Mode), b:Snap().cash), true)

    -- 2020 -> 2023
    triggerMonumentTransition(b, "TRANS_2023", 2023, "MQ_04_01", false)

    -- ========================================================================
    -- 6. 2023 第四章：槽4 纯 auto_hold 零超时转型 OPC -> 2023 抉择2 -> 回摊踩圈升 Lv4 实体店！
    -- ========================================================================
    b:FollowWaypoints({
        { x = 0.0, z = -2.0 },
        { x = 11.2, z = 9.0 },
        { x = 13.8, z = 9.0 },
        { x = 23.5, z = 13.0 },
    }, {
        label = "MQ_04_01_slot4",
        arriveRadius = 1.4,
        waypointRadius = 1.4,
        timeoutSec = 32.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "office_pad_ai_terminal" end,
    })
    b:WaitFrames(4)
    local preSlot4 = b:Snap()
    local s4Lbl = preSlot4.activeContext and tostring(preSlot4.activeContext.label or "") or ""
    local s4Sub = preSlot4.activeContext and tostring(preSlot4.activeContext.subLabel or "") or ""
    b:Check(s4Lbl == "转型AI一人公司" and string.find(s4Sub, "免费点亮槽4", 1, true) ~= nil, "P4_SLOT4_CLEAN_LABEL",
        string.format("Slot 4 clean prompt: '%s | %s'", s4Lbl, s4Sub), true)

    local opcOk, opcMode = waitAutoHoldOrFallback(b, "FULL_MQ_04_01", function(sn)
        return sn.questStates.MQ_04_01 == "COMPLETED" and sn.officeSlots[4] == true
    end, "office_pad_ai_terminal")
    b:Check(opcOk and opcMode == "auto_hold", "P4_MQ_04_01_AUTOHOLD_DIRECT",
        "MQ_04_01 triggered natively via auto_hold (mode=" .. tostring(opcMode) .. ")", true)

    b:WaitFrames(5)
    local post0401 = b:Snap()
    b:Check(post0401.modals.contextModal and post0401.modals.contextMode == "era_choice", "P4_2023_ERA_CHOICE_SHOWN",
        "2023 EraChoice modal shown (mode=" .. tostring(post0401.modals.contextMode) .. ")", true)

    -- 选 2【AI 智能排班 x 实体旗舰店】：+¥38,000 冲刺 Lv4 半价实体小店 (¥40,000)！（S2 两步确认）
    local okC3Sel = api.ClickWidget("era_choice_opt_2")
    b:WaitFrames(2)
    local okC3 = okC3Sel and api.ClickWidget("era_choice_btn_confirm")
    b:WaitFrames(5)
    b:Check(okC3 and b:Snap().eraChoices.era_2023_ai_wave == "ai_plus_flagship", "P4_2023_ERA_CHOICE_APPLIED",
        "Applied 2023 ai_plus_flagship cash=" .. tostring(b:Snap().cash), true)

    -- 走出孵化楼回夜市 Lv4 升级圈 (-16.6, 0.2) 冲刺 Lv4 临街玻璃门实体旗舰店！
    b:FollowWaypoints({
        { x = 11.2, z = 9.0 },
        { x = 0.0, z = 2.0 },
        { x = -15.5, z = 0.2 },
        { x = -16.6, z = 0.2 },
    }, {
        label = "2023_upgrade_lv4",
        arriveRadius = 1.4,
        waypointRadius = 1.6,
        timeoutSec = 34.0,
        untilFn = function(sn)
            if sn.modals.contextModal and sn.modals.contextMode == "day_settlement" then
                api.TriggerHudButton("close_modal")
            end
            return sn.activeContext and sn.activeContext.id == "stall_pad_lv4"
        end,
    })
    local lv4Ok, lv4Mode = waitAutoHoldOrFallback(b, "P4_LV4_SHOP", function(sn) return sn.stallLevel >= 4 end, "stall_pad_lv4")
    b:Check(lv4Ok and b:Snap().stallLevel >= 4, "P4_STALL_LV4_BUILT",
        string.format("Upgraded organically to Lv4 Flagship Shop via %s cash=%.0f", tostring(lv4Mode), b:Snap().cash), true)

    -- 2023 -> 2030
    triggerMonumentTransition(b, "TRANS_2030", 2030, "MQ_05_01", false)

    -- ========================================================================
    -- 7. 2030 第五章：南侧绕行纪念碑找苏念重叙 + 回信抉择 -> 2035 毕业 20 周年终局档案
    -- ========================================================================
    b:FollowWaypoints({
        { x = -9.5, z = -14.8 }, -- 避开 Col_Monument [-10.7..-8.3, -13.7..-11.3]
        { x = -7.5, z = -12.5 },
    }, {
        label = "MQ_05_01_sunian",
        arriveRadius = 2.0,
        waypointRadius = 1.6,
        timeoutSec = 20.0,
        untilFn = function(sn) return sn.activeContext and sn.activeContext.id == "npc:su_nian" end,
    })
    b:WaitSeconds(0.2)
    local preSu = b:Snap()
    b:Check(preSu.activeContext and preSu.activeContext.label == "与苏念重温十五载", "P4_SUNIAN_MQ0501_PROMPT",
        "Su Nian contextual label='" .. tostring(preSu.activeContext and preSu.activeContext.label) .. "'", true)

    api.PressInteract()
    b:WaitFrames(6)
    local post0501 = b:Snap()
    b:Check(post0501.questStates.MQ_05_01 == "COMPLETED", "FULL_MQ_05_01", "MQ_05_01 completed", true)
    b:Check(post0501.modals.contextModal and post0501.modals.contextMode == "era_choice", "P4_2030_ERA_CHOICE_SHOWN",
        "2030 EraChoice modal shown (mode=" .. tostring(post0501.modals.contextMode) .. ")", true)

    local okC4Sel = api.ClickWidget("era_choice_opt_1")
    b:WaitFrames(2)
    local okC4 = okC4Sel and api.ClickWidget("era_choice_btn_confirm")
    b:WaitFrames(5)
    b:Check(okC4 and b:Snap().eraChoices.era_2030_letter == "toast_original_heart", "P4_2030_ERA_CHOICE_APPLIED",
        "Applied 2030 toast_original_heart", true)

    -- 2030 -> 2035 Finale
    triggerMonumentTransition(b, "TRANS_2035", 2035, nil, false)
    b:WaitFrames(6)
    local finSnap = b:Snap()
    b:Check(finSnap.questStates.MQ_05_02 == "COMPLETED", "FULL_MQ_05_02", "MQ_05_02 completed", true)
    b:Check(finSnap.modals.endingModal == true, "FULL_2035_FINALE_MODAL",
        "EndingReceiptModal opened after 2035 EraBanner (endingModal=" .. tostring(finSnap.modals.endingModal) .. ")", true)

    -- 终局质量门禁：0 issues，0 stucks
    b:Check(#b.issues_ == 0, "P4_ZERO_ISSUES", "Zero audit issues remaining (issues=" .. tostring(#b.issues_) .. ")", true)
    b:Check(#b.stucks_ == 0, "P4_ZERO_STUCKS", "Zero physical stucks (stucks=" .. tostring(#b.stucks_) .. ")", true)

    local rawEnd = b:Raw()
    local er = rawEnd.state and rawEnd.state.ending_result or {}
    b:RecordMetric("FULL_2015_2035_UPGRADED", {
        year = finSnap.year,
        cash = finSnap.cash,
        rep = finSnap.reputation,
        stallLevel = finSnap.stallLevel,
        officeSlot4 = finSnap.officeSlots[4],
        maxCritStreak = finSnap.maxCritStreak or 0,
        endingTitle = er.ending_title or "nil",
        grade = er.grade or "nil",
        score = er.total_score or 0,
        issues = #b.issues_,
        stucks = #b.stucks_,
        walkDist = b.totalWalkDist_,
    })
end, MAX_FRAMES)
