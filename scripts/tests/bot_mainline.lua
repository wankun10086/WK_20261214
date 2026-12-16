-- ============================================================================
-- scripts/tests/bot_mainline.lua
-- 《如果当年》3D 真实物理跑图全流程通关 Bot（MQ_01 -> MQ_10 -> MQ_02_01 后续查验）
-- 纪律：
--   - 严禁调用 __TEST_SETUP_3D_VIEW 或 Teleport 作弊过关；
--   - 全程靠 _G.__BOT_API.SteerWorld 走真实 KCC + PhysicsWorld 物理碰撞移动；
--   - 全程实测 1.2s 卡死检测、门框可达性、auto_hold 踩圈、真实 3D 顾客流、翻面暴击、
--     阵雨急单与首夜资金核算、帮工 10s 自动出餐、孵化楼自动切镜与拍肩解 Bug、
--     4s era_flyover 跨年变身与 2018 后续死胡同检查。
-- ============================================================================

local BotController = require("tests.bot_common")

local MAX_FRAMES = 6800

local bot = BotController.New("bot_mainline")

--- 等待并完成一个 auto_hold 踩圈点（若 3.2s 内未自动触发，如实记录 Issue 再尝试手动按键）
---@param b BotController
---@param stepId string
---@param doneFn fun(snap: table): boolean
---@param expectCtxId? string
---@return boolean ok, string modeUsed, number waitSec
local function waitAutoHoldOrFallback(b, stepId, doneFn, expectCtxId)
    local ok, elapsed, snap = b:WaitUntil(doneFn, 3.2)
    if ok then
        return true, "auto_hold", elapsed
    end
    local ctxId = snap.activeContext and snap.activeContext.id or "nil"
    local ctxProg = snap.activeContext and snap.activeContext.progress or -1
    b:RecordIssue("P1", stepId .. "_AUTOHOLD_TIMEOUT", string.format(
        "auto_hold did not fire within 3.2s; pos=(%.2f,%.2f) activeCtx=%s expect=%s prog=%.2f cash=%.1f",
        snap.pos.x, snap.pos.z, tostring(ctxId), tostring(expectCtxId), tonumber(ctxProg) or -1, snap.cash
    ))
    -- 尝试真实玩家点右下交互按钮兜底
    local pressed = b.api_.PressInteract()
    b:WaitSeconds(0.5)
    local afterSnap = b:Snap()
    if doneFn(afterSnap) then
        return true, "button_fallback(pressed=" .. tostring(pressed) .. ")", elapsed + 0.5
    end
    return false, "failed", elapsed + 0.5
end

--- 站在铁板烹饪圈完成指定单数（真实等 3D 顾客走来，实测翻面加速与黄金区暴击）
---@param b BotController
---@param stepId string
---@param targetDoneFn fun(snap: table): boolean
---@param maxWaitSec number
---@return table cookStats
local function cookOrdersLoop(b, stepId, targetDoneFn, maxWaitSec)
    local t0 = b.elapsed_
    local startSnap = b:Snap()
    local raw = b:Raw()
    local startServed = raw.state and raw.state.stall and raw.state.stall.total_served or 0
    local startCrit = raw.state and raw.state.stall and raw.state.stall.crit_served or 0
    local firstCustWait = -1.0
    local critAttempts = 0
    local boostAttempts = 0
    local flipCooldown = 0.0
    local shotTaken = false
    local outOfStockTriggered = false
    local sawGoldenZone = false
    local sawDeluxeOrder = false

    while (b.elapsed_ - t0) < maxWaitSec do
        local snap = b:Snap()
        if targetDoneFn(snap) then
            break
        end

        -- 意外弹窗检查（例如日结提前触发）
        if snap.modals.anyOpen then
            break
        end

        -- 确认我们保持在烹饪圈内
        local distCook = BotController.DistXZ(snap.pos, { x = -17.8, z = 3.0 })
        if distCook > 1.75 then
            b:NavigateTo({ x = -17.8, z = 3.0 }, { label = stepId .. "_recenter", arriveRadius = 1.2, timeoutSec = 5.0 })
        end

        if snap.stallStock <= 0 and not outOfStockTriggered then
            outOfStockTriggered = true
            b:RecordIssue("P1", stepId .. "_OUT_OF_STOCK", string.format("Stock hit 0 during %s at t=%.1fs cash=%.1f", stepId, b.elapsed_ - t0, snap.cash))
            break
        end

        if snap.frontCustomer ~= nil then
            if firstCustWait < 0.0 then
                firstCustWait = b.elapsed_ - t0
                b:Log("BOT_INFO", string.format("%s first waiting customer arrived in %.2fs (isLinMo=%s sku=%s)",
                    stepId, firstCustWait, tostring(snap.frontCustomer.isLinMo), tostring(snap.frontCustomer.skuId)))
            end
            if snap.frontCustomer.skuId == "sku_deluxe" then
                sawDeluxeOrder = true
            end
        end

        local ctx = snap.activeContext --[[@as any]]
        if flipCooldown > 0.0 then
            flipCooldown = flipCooldown - b.lastDt_
        end

        if ctx ~= nil and ctx.id == "stall_grill_01" and snap.frontCustomer ~= nil and type(ctx.progress) == "number" then
            if type(ctx.goldenMin) == "number" and type(ctx.goldenMax) == "number" and snap.hudGoldenZoneVisible == true then
                sawGoldenZone = true
            end
            if not shotTaken and ctx.progress >= 0.35 then
                shotTaken = true
                b:CaptureShot("mainline_" .. string.lower(stepId) .. "_cooking")
            end

            -- 交替实测：偶数单在黄金区 [0.64, 0.94] 点 [翻面撒酱] 测暴击，奇数单前半段测加速或纯自动烤
            local curServed = math.floor((raw.state and raw.state.stall and raw.state.stall.total_served or 0) - startServed)
            if flipCooldown <= 0.0 then
                if ctx.progress >= 0.65 and ctx.progress <= 0.95 then
                    critAttempts = critAttempts + 1
                    b.api_.PressInteract()
                    flipCooldown = 0.45
                elseif (curServed % 2 == 1) and ctx.progress >= 0.12 and ctx.progress <= 0.30 then
                    boostAttempts = boostAttempts + 1
                    b.api_.PressInteract()
                    flipCooldown = 0.45
                end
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
        firstCustWait = firstCustWait,
        servedDelta = endServed - startServed,
        critDelta = endCrit - startCrit,
        critAttempts = critAttempts,
        boostAttempts = boostAttempts,
        sawGoldenZone = sawGoldenZone,
        sawDeluxeOrder = sawDeluxeOrder,
        cashBefore = startSnap.cash,
        cashAfter = endSnap.cash,
        stockBefore = startSnap.stallStock,
        stockAfter = endSnap.stallStock,
        cashboxAfter = endSnap.stallCashbox,
    }
end

bot:Start(function(b)
    local api = b.api_
    b:Check(type(api.GetSnapshot) == "function", "BOOT_API", "_G.__BOT_API must be exposed", true)

    -- ========================================================================
    -- 0. 开局 QuickStartOverlay 验收（严格从 Start() 真实状态测起）
    -- ========================================================================
    b:WaitFrames(8)
    local s0 = b:Snap()
    b:CaptureShot("mainline_00_quickstart")

    b:Check(s0.modals.quickStart == true, "BOOT_QUICKSTART_OPEN", "QuickStartOverlay open at boot")
    b:Check(s0.hudVisible == false, "BOOT_HUD_HIDDEN", "MinimalHUD hidden during QuickStartOverlay")
    b:Check(s0.hudSummaryWeatherLabel == "晴日", "W2_ISSUE034_DAYTIME_WEATHER_LABEL",
        "Daytime (10:30) weather_label must be '晴日' (actual=" .. tostring(s0.hudSummaryWeatherLabel) .. ")", true)
    b:Check(s0.vcVisible == false and s0.vcEnabled == false, "BOOT_VC_LOCKED",
        string.format("VirtualControls locked during QuickStartOverlay (vis=%s en=%s)", tostring(s0.vcVisible), tostring(s0.vcEnabled)))
    if s0.vcVisible or s0.vcEnabled then
        b:RecordIssue("P1", "QUICKSTART_VC_NOT_LOCKED", string.format("vcVisible=%s vcEnabled=%s while QuickStart open", tostring(s0.vcVisible), tostring(s0.vcEnabled)))
    end

    -- 实测建档浮层打开时尝试推动摇杆不应移动主角
    local okSteerModal = api.SteerWorld(0.0, 1.0, true)
    b:WaitSeconds(0.4)
    local s0After = b:Snap()
    local modalMoveDist = BotController.DistXZ(s0.pos, s0After.pos)
    b:Check((not okSteerModal) and modalMoveDist < 0.05, "BOOT_MODAL_BLOCKS_MOVE",
        string.format("Steer blocked while QuickStart open (okSteer=%s moved=%.3fm)", tostring(okSteerModal), modalMoveDist))

    -- 点击【回到 2015 毕业那晚】
    local okStart, startReason = api.StartNewGame("REGRET_01")
    b:Check(okStart, "START_NEW_GAME", "Click quickstart_btn_start (" .. tostring(startReason) .. ")", true)
    b:WaitFrames(6)

    local sStart = b:Snap()
    b:CaptureShot("mainline_01_start")
    b:Check(sStart.modals.quickStart == false, "START_QS_CLOSED", "QuickStartOverlay closed after StartNewGame", true)
    b:Check(sStart.hudVisible == true, "START_HUD_VISIBLE", "MinimalHUD visible after StartNewGame", true)
    b:Check(sStart.vcVisible == true and sStart.vcEnabled == true, "START_VC_RESTORED",
        string.format("VirtualControls restored (vis=%s en=%s)", tostring(sStart.vcVisible), tostring(sStart.vcEnabled)), true)
    -- ISSUE-006: 开局出生点前移至 (0,0,-17.5) 脱离拱门红横幅遮挡
    b:Check(sStart.pos.z >= -18.5 and sStart.pos.z <= -16.5, "W1_ISSUE006_SPAWN_CLEAR_OF_ARCH",
        string.format("Spawn pos=(%.2f,%.2f) must be near (0,-17.5) clear of SouthGateArch banner", sStart.pos.x, sStart.pos.z), true)
    b:Check(not sStart.visualSync.suNianUmbrellaEnabled, "W1_ISSUE011_BOOT_NO_UMBRELLA",
        "Su Nian umbrella must be hidden on clear start evening", true)
    -- M9 顶栏分层：体力徽标显示，且 [跳黄昏] 保持固定语义（17:30 后不再变形为 [小票]）
    b:Check(string.find(sStart.hudStaminaText or "", "体力", 1, true) ~= nil and string.find(sStart.hudTopActionLabel or "", "跳黄昏", 1, true) ~= nil,
        "M9_HUD_STAMINA_AND_FIXED_DUSK_BTN",
        string.format("hudStamina='%s' hudTopBtn='%s' (hour=%.2f)", tostring(sStart.hudStaminaText), tostring(sStart.hudTopActionLabel), sStart.hour), true)
    b:RecordMetric("BOOT_START", {
        cash = sStart.cash,
        hour = sStart.hour,
        posX = sStart.pos.x,
        posZ = sStart.pos.z,
        tracked = sStart.trackedQuest and sStart.trackedQuest.quest_id or "nil",
        activeSkel = sStart.activeSkeletonCount,
    })

    -- ========================================================================
    -- 1. MQ_01：走出大学南门 -> 找老周 (-12.5, -18.0)
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local target = snap.trackedTargetPos or { x = -12.5, z = -18.0 }
        local navOk, navSt = b:NavigateTo(target, {
            label = "MQ_01_laozhou",
            arriveRadius = 2.0,
            timeoutSec = 20.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "npc:lao_zhou"
            end,
        })
        b:WaitSeconds(0.18)
        local preSnap = b:Snap()
        local ctxId = preSnap.activeContext and preSnap.activeContext.id or "nil"
        local pressed = api.PressInteract()
        b:WaitSeconds(0.35)
        local postSnap = b:Snap()
        local camAfterTalk = postSnap.cameraMode
        local mq01Done = (postSnap.questStates.MQ_01 == "COMPLETED")
        b:Check(navOk and mq01Done, "MQ_01_COMPLETE",
            string.format("nav=%s ctx=%s pressed=%s state=%s cam=%s", tostring(navOk), ctxId, tostring(pressed), tostring(postSnap.questStates.MQ_01), camAfterTalk))
        if not mq01Done then
            b:RecordIssue("P0", "MQ_01_FAILED", string.format("ctx=%s pos=(%.2f,%.2f) state=%s", ctxId, postSnap.pos.x, postSnap.pos.z, tostring(postSnap.questStates.MQ_01)))
        end
        b:RecordMetric("MQ_01", {
            ok = mq01Done,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            cashAfter = postSnap.cash,
            repAfter = postSnap.reputation,
            camAfterTalk = camAfterTalk,
        })
    end

    -- ========================================================================
    -- 2. MQ_02：领走老周二手推车 (-14.0, -18.0)，实测 1s auto_hold 踩圈
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local target = snap.trackedTargetPos or { x = -14.0, z = -18.0 }
        local navOk, navSt = b:NavigateTo(target, {
            label = "MQ_02_cart",
            arriveRadius = 1.6,
            timeoutSec = 15.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "prop_laozhou_cart"
            end,
        })
        local holdOk, holdMode = waitAutoHoldOrFallback(b, "MQ_02", function(sn)
            return sn.questStates.MQ_02 == "COMPLETED"
        end, "prop_laozhou_cart")
        local postSnap = b:Snap()
        b:Check(navOk and holdOk, "MQ_02_COMPLETE",
            string.format("nav=%s mode=%s cash=%.0f cartVis=%s", tostring(navOk), holdMode, postSnap.cash, tostring(postSnap.visualSync.laozhouCartEnabled)))
        b:Check(postSnap.cash >= 299.0, "MQ_02_CASH_300", string.format("Cash after MQ_02 = %.1f", postSnap.cash))
        b:Check(postSnap.visualSync.laozhouCartEnabled == false, "MQ_02_CART_HIDDEN", "LaoZhou plaza cart hidden after borrowing")
        b:RecordMetric("MQ_02", {
            ok = holdOk,
            mode = holdMode,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            cashAfter = postSnap.cash,
        })
    end

    -- ========================================================================
    -- 3. MQ_03：夜市西南补给点买 20 份冷面料 (-24.5, -6.0) + 端 3D 货箱
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local target = snap.trackedTargetPos or { x = -24.5, z = -6.0 }
        local navOk, navSt = b:NavigateTo(target, {
            label = "MQ_03_supply",
            arriveRadius = 1.9,
            timeoutSec = 25.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "LM_B2_supply"
            end,
        })
        b:WaitSeconds(0.18)
        local preSnap = b:Snap()
        local ctxId = preSnap.activeContext and preSnap.activeContext.id or "nil"
        api.PressInteract()
        b:WaitFrames(4)

        local pickSnap = b:Snap()
        b:Check(pickSnap.modals.contextModal and pickSnap.modals.contextMode == "supply_picker", "MQ_03_SUPPLY_MODAL",
            string.format("Supply picker opened (mode=%s ctx=%s)", tostring(pickSnap.modals.contextMode), ctxId), true)
        b:Check(pickSnap.vcVisible == false and pickSnap.vcEnabled == false, "MQ_03_VC_LOCKED",
            string.format("VC locked on supply_picker (vis=%s en=%s)", tostring(pickSnap.vcVisible), tostring(pickSnap.vcEnabled)), true)
        -- Wave 2 ISSUE-030: 弹窗开启期间隐藏底层交互按钮与底部 4 胶囊
        b:Check((not pickSnap.hudActionVisible) and (not pickSnap.hudBottomDockVisible), "W2_ISSUE030_MODAL_HIDES_HUD_CONTROLS",
            string.format("While supply_picker open: actionVis=%s dockVis=%s", tostring(pickSnap.hudActionVisible), tostring(pickSnap.hudBottomDockVisible)), true)
        -- Wave 2 ISSUE-029: 补给按钮文案去重（无 "20份 20份"）
        local rawPick = b:Raw()
        local pickLbl1 = (rawPick.uiRoot and rawPick.uiRoot:FindById("supply_pick_title_1") or nil) --[[@as any]]
        local pickTitle1 = (pickLbl1 ~= nil and type(pickLbl1.props) == "table") and tostring(pickLbl1.props.text or "") or ""
        b:Check(string.find(pickTitle1, "轻装补给 · 20份", 1, true) ~= nil, "W2_ISSUE029_SUPPLY_DEDUP_TITLE",
            "supply_pick_1 title='" .. pickTitle1 .. "' (no duplicate qty text)", true)
        b:CaptureShot("mainline_03_supply_picker")

        local okBuy, buyReason = api.SelectSupplyPack("pack_light")
        b:WaitSeconds(0.3)
        local postSnap = b:Snap()
        local mq03Done = (postSnap.questStates.MQ_03 == "COMPLETED")
        b:Check(okBuy and mq03Done, "MQ_03_COMPLETE",
            string.format("buy=%s(%s) cash=%.0f stock=%d carryBox=%s nodeEn=%s",
                tostring(okBuy), tostring(buyReason), postSnap.cash, postSnap.stallStock,
                tostring(postSnap.carryingBox), tostring(postSnap.visualSync.carryBoxEnabled)))
        b:Check(postSnap.carryingBox == true and postSnap.visualSync.carryBoxEnabled == true, "MQ_03_CARRY_BOX_3D",
            "Player visibly carries 3D cargo box after purchase")
        b:RecordMetric("MQ_03", {
            ok = mq03Done,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            cashAfter = postSnap.cash,
            stock = postSnap.stallStock,
        })
    end

    -- ========================================================================
    -- 4. MQ_04：端货箱踩发光圈 1s 自动支起 Lv1 烤冷面摊 (-19.5, 3.0)
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local target = snap.trackedTargetPos or { x = -19.5, z = 3.0 }
        local navOk, navSt = b:NavigateTo(target, {
            label = "MQ_04_build_lv1",
            arriveRadius = 1.6,
            timeoutSec = 22.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "stall_pad_lv1"
            end,
        })
        local holdOk, holdMode = waitAutoHoldOrFallback(b, "MQ_04", function(sn)
            return sn.questStates.MQ_04 == "COMPLETED" and sn.stallLevel >= 1
        end, "stall_pad_lv1")
        b:WaitSeconds(0.3)
        local postSnap = b:Snap()
        b:CaptureShot("mainline_04_stall_lv1")
        b:Check(navOk and holdOk, "MQ_04_COMPLETE",
            string.format("nav=%s mode=%s lv=%d lv1Vis=%s carryBox=%s cam=%s",
                tostring(navOk), holdMode, postSnap.stallLevel, tostring(postSnap.visualSync.stallLv1Enabled),
                tostring(postSnap.carryingBox), postSnap.cameraMode))
        b:RecordMetric("MQ_04", {
            ok = holdOk,
            mode = holdMode,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            stallLevel = postSnap.stallLevel,
            camMode = postSnap.cameraMode,
        })
    end

    -- ========================================================================
    -- 5. MQ_05：站烹饪圈 (-17.8, 3.0) 真实等 3D 顾客排队、自动烤制 + 翻面暴击 5 单
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local target = snap.trackedTargetPos or { x = -17.8, z = 3.0 }
        local navOk, navSt = b:NavigateTo(target, {
            label = "MQ_05_cook_ring",
            arriveRadius = 1.2,
            timeoutSec = 15.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "stall_grill_01"
            end,
        })
        local cookStats = cookOrdersLoop(b, "MQ_05", function(sn)
            return sn.questStates.MQ_05 == "COMPLETED"
        end, 45.0)
        local postSnap = b:Snap()
        b:Check(navOk and cookStats.ok, "MQ_05_COMPLETE",
            string.format("served=%d crit=%d/%d firstCustWait=%.2fs total=%.2fs cash=%.0f->%.0f stock=%d",
                cookStats.servedDelta, cookStats.critDelta, cookStats.critAttempts,
                cookStats.firstCustWait, cookStats.elapsed, cookStats.cashBefore, cookStats.cashAfter, cookStats.stockAfter), true)
        b:Check(cookStats.sawGoldenZone, "W1_ISSUE016_GOLDEN_ZONE_VISIBLE",
            "MinimalHUD golden crit target zone (62%-98%) visible during MQ_05 cooking", true)
        if cookStats.critDelta == 0 then
            b:RecordIssue("P2", "MQ_05_NO_CRIT_LANDED", string.format("critAttempts=%d critDelta=0 during 5 orders", cookStats.critAttempts))
        end
        b:RecordMetric("MQ_05", {
            ok = cookStats.ok,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            firstCustWait = cookStats.firstCustWait,
            cookElapsed = cookStats.elapsed,
            served = cookStats.servedDelta,
            crits = cookStats.critDelta,
            cashAfter = postSnap.cash,
            stockAfter = postSnap.stallStock,
            cashbox = postSnap.stallCashbox,
        })
    end

    -- ========================================================================
    -- 6. MQ_06：真实体验阵雨、撑防雨棚 (-19.5, 5.2)、林默 5 份急单、首夜日结与资金校验
    -- ========================================================================
    do
        local t0 = b.elapsed_
        b:WaitSeconds(0.4)
        local rainSnap = b:Snap()
        b:Check(rainSnap.questStates.MQ_06 == "ACTIVE", "MQ_06_ACTIVE", "MQ_06 activated after MQ_05")
        b:Check(rainSnap.weather == "rain", "MQ_06_WEATHER_RAIN", "Weather switched to rain: " .. tostring(rainSnap.weather))
        b:CaptureShot("mainline_06_rain_crisis")

        -- 走去防雨棚开关点 (-19.5, 5.2)（沿东侧绕过 Lv1 摊车碰撞盒）
        local awningTarget = rainSnap.trackedTargetPos or { x = -19.5, z = 5.2 }
        local navAwOk, navAwSt = b:FollowWaypoints({
            { x = -17.5, z = 5.2 },
            { x = awningTarget.x, z = awningTarget.z },
        }, {
            label = "MQ_06_rain_awning",
            arriveRadius = 1.4,
            waypointRadius = 1.2,
            timeoutSec = 16.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "stall_rain_switch"
            end,
        })
        local awOk, awMode = waitAutoHoldOrFallback(b, "MQ_06_AWNING", function(sn)
            return sn.rainAwningUp == true
        end, "stall_rain_switch")
        local postAwSnap = b:Snap()
        b:Check(navAwOk and awOk and postAwSnap.visualSync.rainAwningEnabled, "MQ_06_AWNING_UP",
            string.format("nav=%s mode=%s awningUp=%s awningVis=%s",
                tostring(navAwOk), awMode, tostring(postAwSnap.rainAwningUp), tostring(postAwSnap.visualSync.rainAwningEnabled)), true)

        -- 返回烹饪圈出餐林默 5 份加急双蛋单
        local cookTarget = postAwSnap.trackedTargetPos or { x = -17.8, z = 3.0 }
        local navCookOk, navCookSt = b:FollowWaypoints({
            { x = -17.5, z = 5.2 },
            { x = cookTarget.x, z = cookTarget.z },
        }, {
            label = "MQ_06_back_cook",
            arriveRadius = 1.25,
            waypointRadius = 1.2,
            timeoutSec = 15.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "stall_grill_01"
            end,
        })
        local rushStats = cookOrdersLoop(b, "MQ_06", function(sn)
            return sn.questStates.MQ_06 == "COMPLETED"
        end, 45.0)
        b:WaitSeconds(0.35)

        local settleSnap = b:Snap()
        b:Check(settleSnap.questStates.MQ_06 == "COMPLETED", "MQ_06_COMPLETE",
            string.format("served=%d elapsed=%.2fs deluxe=%s firstNightSettled=%s modal=%s cash=%.0f",
                rushStats.servedDelta, rushStats.elapsed, tostring(rushStats.sawDeluxeOrder), tostring(settleSnap.firstNightSettled),
                tostring(settleSnap.modals.contextMode), settleSnap.cash), true)
        b:Check(rushStats.sawDeluxeOrder, "W1_ISSUE015_MQ06_DELUXE_SKU",
            "Lin Mo MQ_06 rush order uses sku_deluxe (double-egg) matching quest text", true)

        if settleSnap.modals.contextModal and settleSnap.modals.contextMode == "day_settlement" then
            b:CaptureShot("mainline_06_day_settlement")
            b:Check(settleSnap.vcVisible == false and settleSnap.vcEnabled == false, "MQ_06_SETTLE_VC_LOCKED",
                string.format("VC locked during day_settlement (vis=%s en=%s)", tostring(settleSnap.vcVisible), tostring(settleSnap.vcEnabled)))
            api.TriggerHudButton("close_modal")
            b:WaitFrames(5)
        else
            b:RecordIssue("P1", "MQ_06_NO_SETTLEMENT_MODAL", "Expected day_settlement modal after MQ_06, got mode=" .. tostring(settleSnap.modals.contextMode))
        end

        local afterSettle = b:Snap()
        local neededTotal = 4500 + 1200 + 8000 -- Lv2 + Helper + Office Slot 1 = 13700
        b:Check(afterSettle.cash >= neededTotal, "MQ_06_ECONOMY_ENOUGH",
            string.format("Cash after first night = %.0f vs needed Lv2+Helper+Office = %d (margin=%.0f)",
                afterSettle.cash, neededTotal, afterSettle.cash - neededTotal))
        if afterSettle.cash < neededTotal then
            b:RecordIssue("P0", "MQ_06_ECONOMY_SHORTFALL", string.format("Cash %.0f < %d required for Lv2+Helper+Office", afterSettle.cash, neededTotal))
        end

        b:RecordMetric("MQ_06", {
            ok = afterSettle.questStates.MQ_06 == "COMPLETED",
            elapsed = b.elapsed_ - t0,
            walkDist = navAwSt.walkDist + navCookSt.walkDist,
            stucks = navAwSt.stuckCount + navCookSt.stuckCount,
            awningMode = awMode,
            rushElapsed = rushStats.elapsed,
            rushServed = rushStats.servedDelta,
            cashAfter = afterSettle.cash,
            stockAfter = afterSettle.stallStock,
            weatherAfter = afterSettle.weather,
            dayAfter = afterSettle.day,
            hourAfter = afterSettle.hour,
        })
    end

    -- ========================================================================
    -- 7. MQ_07：踩圈升 Lv2 霓虹棚 (-¥4,500) & 雇兼职 3D 帮工 (-¥1,200) + 10s 实测自动出餐涨钱
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local lv2Target = snap.trackedTargetPos or { x = -19.5, z = 0.2 }
        local navLv2Ok, navLv2St = b:FollowWaypoints({
            { x = -17.5, z = 0.2 },
            { x = lv2Target.x, z = lv2Target.z },
        }, {
            label = "MQ_07_lv2_pad",
            arriveRadius = 1.4,
            waypointRadius = 1.2,
            timeoutSec = 15.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "stall_pad_lv2"
            end,
        })
        local lv2Ok, lv2Mode = waitAutoHoldOrFallback(b, "MQ_07_LV2", function(sn)
            return sn.stallLevel >= 2
        end, "stall_pad_lv2")
        b:WaitSeconds(0.25)
        local afterLv2 = b:Snap()
        b:Check(navLv2Ok and lv2Ok and afterLv2.visualSync.stallLv2Enabled, "MQ_07_LV2_BUILT",
            string.format("lv=%d mode=%s lv2Vis=%s tempAwningVis=%s cash=%.0f",
                afterLv2.stallLevel, lv2Mode, tostring(afterLv2.visualSync.stallLv2Enabled),
                tostring(afterLv2.visualSync.rainAwningEnabled), afterLv2.cash))

        -- 走去帮工招募圈 (-17.2, 0.2)
        local helpTarget = afterLv2.trackedTargetPos or { x = -17.2, z = 0.2 }
        local navHelpOk, navHelpSt = b:NavigateTo(helpTarget, {
            label = "MQ_07_helper_pad",
            arriveRadius = 1.35,
            timeoutSec = 15.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "stall_hire_helper"
            end,
        })
        local helpOk, helpMode = waitAutoHoldOrFallback(b, "MQ_07_HELPER", function(sn)
            return sn.hasHelper == true and sn.questStates.MQ_07 == "COMPLETED"
        end, "stall_hire_helper")
        b:WaitSeconds(0.25)
        local preAuto = b:Snap()
        b:CaptureShot("mainline_07_lv2_helper")
        b:Check(navHelpOk and helpOk and preAuto.visualSync.helperNodeEnabled, "MQ_07_HELPER_HIRED",
            string.format("hasHelper=%s mode=%s helperVis=%s cash=%.0f stock=%d",
                tostring(preAuto.hasHelper), helpMode, tostring(preAuto.visualSync.helperNodeEnabled), preAuto.cash, preAuto.stallStock))

        -- 实测兼职 3D 帮工 10.5 秒内是否真的自动出餐涨钱（间隔 4.0s，应至少出餐 2 单）
        local cashBefore10s = tonumber(preAuto.cash) or 0.0
        local stockBefore10s = tonumber(preAuto.stallStock) or 0
        local servedBefore10s = tonumber(preAuto.helperServedToday) or 0
        b:WaitSeconds(10.5)
        local postAuto = b:Snap()
        local helperDeltaServed = (tonumber(postAuto.helperServedToday) or 0) - servedBefore10s
        local helperDeltaCash = (tonumber(postAuto.cash) or 0.0) - cashBefore10s
        local helperDeltaStock = stockBefore10s - (tonumber(postAuto.stallStock) or 0)
        b:Check(helperDeltaServed >= 2 and helperDeltaCash > 0.0, "MQ_07_HELPER_10S_AUTO",
            string.format("In 10.5s: helperServed=+%d cash=+%.0f stock=-%d (stockLeft=%d)",
                helperDeltaServed, helperDeltaCash, helperDeltaStock, tonumber(postAuto.stallStock) or 0), true)
        if helperDeltaServed < 2 or helperDeltaCash <= 0.0 then
            b:RecordIssue("P1", "HELPER_AUTO_SERVE_UNDERPERFORM", string.format(
                "In 10.5s helper served %d orders (+%.0f cash), stockBefore=%d stockAfter=%d",
                helperDeltaServed, helperDeltaCash, stockBefore10s, postAuto.stallStock
            ))
        end

        b:RecordMetric("MQ_07", {
            ok = postAuto.questStates.MQ_07 == "COMPLETED",
            elapsed = b.elapsed_ - t0,
            walkDist = navLv2St.walkDist + navHelpSt.walkDist,
            stucks = navLv2St.stuckCount + navHelpSt.stuckCount,
            lv2Mode = lv2Mode,
            helpMode = helpMode,
            helper10sServed = helperDeltaServed,
            helper10sCash = helperDeltaCash,
            cashAfter = postAuto.cash,
            stockAfter = postAuto.stallStock,
        })
    end

    -- ========================================================================
    -- 8. MQ_08：物理穿越十字路口进极光咖啡馆签纸巾 BP (13.5, -4.0)
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local target = snap.trackedTargetPos or { x = 13.5, z = -4.0 }
        local navOk, navSt = b:NavigateTo(target, {
            label = "MQ_08_cafe_bp",
            arriveRadius = 2.0,
            timeoutSec = 28.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and (sn.activeContext.id == "npc:zhou_zijie" or sn.activeContext.id == "LM_C1_patio")
            end,
        })
        b:WaitSeconds(0.18)
        local preSnap = b:Snap()
        local ctxId = preSnap.activeContext and preSnap.activeContext.id or "nil"
        api.PressInteract()
        b:WaitSeconds(0.4)
        local postSnap = b:Snap()
        b:CaptureShot("mainline_08_cafe_bp")
        local mq08Done = (postSnap.questStates.MQ_08 == "COMPLETED" and postSnap.bpSigned)
        b:Check(navOk and mq08Done, "MQ_08_COMPLETE",
            string.format("nav=%s ctx=%s bpSigned=%s state=%s zone=%s",
                tostring(navOk), ctxId, tostring(postSnap.bpSigned), tostring(postSnap.questStates.MQ_08), postSnap.zone))
        b:RecordMetric("MQ_08", {
            ok = mq08Done,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            cashAfter = postSnap.cash,
        })
    end

    -- ========================================================================
    -- 9. MQ_09：沿脚底 3D 导航箭头自动走西门洞进孵化楼 101 + 自动切 office_build + 租工位 + 拍肩解 Bug
    -- ========================================================================
    do
        local t0 = b.elapsed_
        -- 9a. 忠实跟随实时脚底 3D 箭头 (guidedTargetPos，内置西门洞 (12.8,9.0) 中继点) 验证 0 卡死穿门入室！(ISSUE-014)
        --     注意：动态中继点导航必须置 arriveRadius = -1，仅凭 untilFn 抵达最终交互点判完成，防止在门洞中继点提前停步！
        local directOk, directSt = b:NavigateTo(function()
            local sn = b:Snap()
            return sn.guidedTargetPos or sn.trackedTargetPos or { x = 16.0, z = 7.5 }
        end, {
            label = "MQ_09_guided_doorway",
            arriveRadius = -1,
            timeoutSec = 24.0,
            maxStucks = 3,
            shotOnBlock = true,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "office_pad_slot1"
            end,
        })

        local totalWalk = directSt.walkDist
        local totalStucks = directSt.stuckCount
        local doorOk = directOk
        b:Check(directOk and directSt.stuckCount == 0, "W1_ISSUE014_MQ09_GUIDED_DOORWAY_ZERO_STUCK",
            string.format("Following 3D foot arrow entered Incubator 101 via west doorway: ok=%s stucks=%d", tostring(directOk), directSt.stuckCount), true)

        if not directOk then
            local wpOk, wpSt = b:FollowWaypoints({
                { x = 11.2, z = 4.0 },
                { x = 11.2, z = 9.0 },
                { x = 13.8, z = 9.0 },
                { x = 16.0, z = 7.5 },
            }, {
                label = "MQ_09_west_doorway",
                arriveRadius = 1.5,
                waypointRadius = 1.2,
                timeoutSec = 16.0,
                maxStucks = 4,
                untilFn = function(sn)
                    return sn.activeContext ~= nil and sn.activeContext.id == "office_pad_slot1"
                end,
            })
            doorOk = wpOk
            totalWalk = totalWalk + wpSt.walkDist
            totalStucks = totalStucks + wpSt.stuckCount
        end

        local inOfficeSnap = b:Snap()
        b:Check(inOfficeSnap.cameraMode == "office_build", "MQ_09_CAMERA_OFFICE_BUILD",
            string.format("Camera auto-switched to office_build inside office (actual=%s pos=(%.2f,%.2f))",
                inOfficeSnap.cameraMode, inOfficeSnap.pos.x, inOfficeSnap.pos.z), true)

        -- 踩槽 1 发光圈 1s 自动租下首工位 (-¥8,000)
        local rentOk, rentMode = waitAutoHoldOrFallback(b, "MQ_09_RENT", function(sn)
            return sn.officeRented == true
        end, "office_pad_slot1")
        local postRentSnap = b:Snap()
        b:Check(doorOk and rentOk and postRentSnap.visualSync.officeSlot1Enabled, "MQ_09_OFFICE_RENTED",
            string.format("doorOk=%s mode=%s rented=%s slot1Vis=%s bugActive=%s cash=%.0f",
                tostring(doorOk), rentMode, tostring(postRentSnap.officeRented),
                tostring(postRentSnap.visualSync.officeSlot1Enabled), tostring(postRentSnap.officeBugActive), postRentSnap.cash), true)

        -- 等待 1.65s 触发周子杰 [Bug] 气泡
        b:WaitSeconds(1.65)
        local bugSnap = b:Snap()
        local hasBugBubble = false
        for _, bk in ipairs(bugSnap.overlay.bubbleKeys or {}) do
            if string.find(bk, "office_bug_zhou", 1, true) then
                hasBugBubble = true
                break
            end
        end
        b:Check(hasBugBubble, "MQ_09_BUG_BUBBLE_SHOWN", "Zhou Zijie [Bug] bubble visible in WorldOverlay (" .. table.concat(bugSnap.overlay.bubbleKeys or {}, ",") .. ")", true)

        -- 走近周子杰（安全坐标 (16.0, 8.5)）并核验右下按钮处于 office_bug_zhou 排障态且副标题精简不溢出 (ISSUE-012)
        local zhouPos = (bugSnap.visualSync and bugSnap.visualSync.zhouPos) or { x = 16.0, z = 8.5 }
        local navBugOk, navBugSt = b:NavigateTo({ x = tonumber(zhouPos.x) or 16.0, z = tonumber(zhouPos.z) or 8.5 }, {
            label = "MQ_09_fix_bug",
            arriveRadius = -1,
            timeoutSec = 12.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "office_bug_zhou"
            end,
        })
        totalWalk = totalWalk + navBugSt.walkDist
        totalStucks = totalStucks + navBugSt.stuckCount

        b:WaitSeconds(0.18)
        local preFixSnap = b:Snap()
        b:CaptureShot("mainline_09_office_bug")
        local fixCtx = preFixSnap.activeContext and preFixSnap.activeContext.id or "nil"
        local fixSub = preFixSnap.activeContext and tostring(preFixSnap.activeContext.subLabel or "") or ""
        b:Check(fixCtx == "office_bug_zhou" and #fixSub <= 32 and string.find(fixSub, "原型", 1, true) ~= nil,
            "W1_ISSUE012_BUG_SUBTITLE_COMPACT",
            string.format("MQ_09 bug action ctx=%s subLabel='%s' fits cleanly inside maxWidth=240 button", tostring(fixCtx), fixSub), true)
        local cashBeforeFix = preFixSnap.cash
        local compBeforeFix = preFixSnap.companyCash
        api.PressInteract()
        b:WaitSeconds(0.4)
        local postFixSnap = b:Snap()
        local mq09Done = (postFixSnap.questStates.MQ_09 == "COMPLETED" and postFixSnap.officePrototypeDone)
        b:Check(navBugOk and mq09Done, "MQ_09_COMPLETE",
            string.format("navBug=%s ctx=%s protoDone=%s cashDelta=+%.0f cashAfter=%.0f",
                tostring(navBugOk), fixCtx, tostring(postFixSnap.officePrototypeDone),
                postFixSnap.cash - cashBeforeFix, postFixSnap.cash), true)
        -- Wave 2 ISSUE-032: 首个 Bug 原型回款 +¥2,500 仅计入个人现金单账户，不再双重加进 companyCash！
        b:Check((postFixSnap.cash - cashBeforeFix) >= 2499.0 and math.abs(postFixSnap.companyCash - compBeforeFix) < 1.0,
            "W2_ISSUE032_BUG_SINGLE_ACCOUNT_2500",
            string.format("personalCash +%.0f, companyCash %.0f->%.0f (must not double-credit +2500)",
                postFixSnap.cash - cashBeforeFix, compBeforeFix, postFixSnap.companyCash), true)

        b:RecordMetric("MQ_09", {
            ok = mq09Done,
            elapsed = b.elapsed_ - t0,
            walkDist = totalWalk,
            stucks = totalStucks,
            directArrowOk = directOk,
            rentMode = rentMode,
            camMode = inOfficeSnap.cameraMode,
            bugBubble = hasBugBubble,
            cashAfter = postFixSnap.cash,
        })
    end

    -- ========================================================================
    -- 10. MQ_10：走出孵化楼 -> 回南门纪念碑 (-9.5, -12.5) 踩跨年光柱 -> 4s era_flyover + 2018 换装
    -- ========================================================================
    do
        local t0 = b.elapsed_
        -- 先经西侧门洞走出孵化楼，再直奔南门纪念碑
        local navOk, navSt = b:FollowWaypoints({
            { x = 11.2, z = 9.0 },
            { x = 0.0, z = -2.0 },
            { x = -9.5, z = -12.5 },
        }, {
            label = "MQ_10_monument",
            arriveRadius = 2.0, -- 纪念碑碰撞盒 2.4m (半宽 1.2m + 玩家 0.35m = 1.55m)，交互半径 2.5m
            waypointRadius = 1.8,
            timeoutSec = 30.0,
            maxStucks = 5,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "LM_A5_monument"
            end,
        })

        -- 核查离开孵化楼后相机是否已自动切回 explore
        local monPre = b:Snap()
        b:Check(monPre.cameraMode == "explore", "MQ_10_CAM_EXIT_OFFICE",
            "Camera returned to explore after leaving office (actual=" .. tostring(monPre.cameraMode) .. ")")

        local eraStartOk, eraMode = waitAutoHoldOrFallback(b, "MQ_10_ERA", function(sn)
            return sn.flyoverActive == true or sn.year >= 2018
        end, "LM_A5_monument")
        b:Check(navOk and eraStartOk, "MQ_10_FLYOVER_START",
            string.format("nav=%s mode=%s flyover=%s cam=%s paused=%s",
                tostring(navOk), eraMode, tostring(b:Snap().flyoverActive), b:Snap().cameraMode, tostring(b:Snap().paused)))

        -- 实测 4 秒 era_flyover：第 2.3s 核对一帧切 2018 换装 + 运镜输入严锁 (ISSUE-023) + 截中段图
        b:WaitSeconds(2.3)
        local midSnap = b:Snap()
        local okFlySteer = api.SteerWorld(1.0, 0.0, true)
        b:CaptureShot("mainline_10_era_flyover_mid")
        b:Check(midSnap.eraFlyoverUiLocked == true and (not midSnap.hudVisible) and (not midSnap.vcEnabled) and (not okFlySteer),
            "W1_ISSUE023_FLYOVER_LOCKS_INPUT_AND_HUD",
            string.format("flyLock=%s hudVis=%s vcEn=%s steerAllowed=%s",
                tostring(midSnap.eraFlyoverUiLocked), tostring(midSnap.hudVisible), tostring(midSnap.vcEnabled), tostring(okFlySteer)), true)
        b:Check(midSnap.year == 2018 and midSnap.visualSync.era2018Enabled and not midSnap.visualSync.era2015Enabled, "MQ_10_MID_SWAP_2018",
            string.format("year=%d era2018=%s era2015=%s aqiEn=%s flyover=%s",
                midSnap.year, tostring(midSnap.visualSync.era2018Enabled),
                tostring(midSnap.visualSync.era2015Enabled), tostring(midSnap.visualSync.aqiEnabled), tostring(midSnap.flyoverActive)), true)

        -- 等运镜自然结束并弹出 2018 时代头条横幅
        local flyDone, flyWait, endFlySnap = b:WaitUntil(function(sn)
            return not sn.flyoverActive
        end, 6.0)
        b:WaitSeconds(0.25)
        endFlySnap = b:Snap()
        b:CaptureShot("mainline_10_era_banner")

        b:Check(flyDone and endFlySnap.questStates.MQ_10 == "COMPLETED", "MQ_10_COMPLETE",
            string.format("flyDone=%s extraWait=%.2fs cam=%s paused=%s modal=%s",
                tostring(flyDone), flyWait, endFlySnap.cameraMode, tostring(endFlySnap.paused), tostring(endFlySnap.modals.contextMode)), true)
        b:Check(endFlySnap.modals.contextModal and endFlySnap.modals.contextMode == "era_banner", "MQ_10_ERA_BANNER",
            "2018 era_banner modal shown after flyover", true)
        b:Check(endFlySnap.vcVisible == false and endFlySnap.vcEnabled == false, "MQ_10_BANNER_VC_LOCKED",
            string.format("VC locked on era_banner (vis=%s en=%s)", tostring(endFlySnap.vcVisible), tostring(endFlySnap.vcEnabled)), true)
        -- ISSUE-011: 2018 晴夜纪念碑旁苏念严禁出现幽灵雨伞！
        b:Check(endFlySnap.weather == "clear" and (not endFlySnap.visualSync.suNianUmbrellaEnabled) and (not endFlySnap.visualSync.suNianAccessoryFlag),
            "W1_ISSUE011_2018_CLEAR_NIGHT_NO_GHOST_UMBRELLA",
            string.format("weather=%s suUmbrella=%s suAccFlag=%s",
                tostring(endFlySnap.weather), tostring(endFlySnap.visualSync.suNianUmbrellaEnabled), tostring(endFlySnap.visualSync.suNianAccessoryFlag)), true)

        -- 关闭 2018 横幅（M5 跨年若排队弹出年度经营报告则一并完成小抉择并关闭）
        api.TriggerHudButton("close_modal")
        b:WaitFrames(5)
        local afterBanner = b:Snap()
        if afterBanner.modals.contextModal and afterBanner.modals.contextMode == "annual_report" then
            local okOpt = api.ClickWidget("annual_choice_opt_1")
            if not okOpt then
                api.TriggerHudButton("close_modal")
            end
            b:WaitFrames(5)
            afterBanner = b:Snap()
        end
        b:Check(afterBanner.vcVisible and afterBanner.vcEnabled, "MQ_10_BANNER_VC_RESTORED",
            string.format("VC restored after closing era_banner (vis=%s en=%s)", tostring(afterBanner.vcVisible), tostring(afterBanner.vcEnabled)))

        b:RecordMetric("MQ_10", {
            ok = afterBanner.questStates.MQ_10 == "COMPLETED",
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            eraMode = eraMode,
            yearAfter = afterBanner.year,
            nextTracked = afterBanner.trackedQuest and afterBanner.trackedQuest.quest_id or "nil",
            cashAfter = afterBanner.cash,
        })
    end

    -- ========================================================================
    -- 11. MQ_10 之后衔接任务 MQ_02_01（找 2018 探店博主阿柒）与后续死胡同检测！
    -- ========================================================================
    do
        local t0 = b.elapsed_
        local snap = b:Snap()
        local nextQ = snap.trackedQuest
        b:Log("BOT_INFO", string.format("After MQ_10: tracked=%s hint=%s target=(%.1f,%.1f)",
            nextQ and nextQ.quest_id or "nil",
            nextQ and nextQ.short_hint or "nil",
            snap.trackedTargetPos and snap.trackedTargetPos.x or 0,
            snap.trackedTargetPos and snap.trackedTargetPos.z or 0))

        -- Wave 2 ISSUE-028: 核验动态导航箭头已实时追踪巡逻中的阿柒（不再漂移在旧静态点）
        local raw = b:Raw()
        local aqiNode = (raw.npcs and raw.npcs:GetNpcNode("a_qi") or nil) --[[@as any]]
        if aqiNode ~= nil then
            local aqiPos = { x = tonumber(aqiNode.position.x) or 0.0, z = tonumber(aqiNode.position.z) or 0.0 }
            local gPos = snap.guidedTargetPos or snap.trackedTargetPos
            b:Log("BOT_INFO", string.format("A Qi live pos=(%.2f,%.2f) guided=(%.2f,%.2f)",
                aqiPos.x, aqiPos.z, gPos and gPos.x or 0, gPos and gPos.z or 0))
        end

        -- 追上巡逻中的阿柒并停等 0.35s 实测遇玩家停步 (ISSUE-010)，再按交互完成 MQ_02_01 并验收阶段收束卡 (ISSUE-024)
        local navOk, navSt = b:NavigateTo(function()
            local sn = b:Snap()
            -- 若尚在南广场老陈岗亭南侧，先顺脚底 3D 导航箭头东侧绕过老陈岗亭，过岗亭后直追实时阿柒
            if sn.pos.z < -4.5 and sn.guidedTargetPos ~= nil then
                return sn.guidedTargetPos
            end
            if aqiNode ~= nil then
                return { x = tonumber(aqiNode.position.x) or -13.6, z = tonumber(aqiNode.position.z) or 4.6 }
            end
            return sn.guidedTargetPos or sn.trackedTargetPos or { x = -13.6, z = 4.6 }
        end, {
            label = "MQ_02_01_aqi_chase",
            arriveRadius = -1,
            timeoutSec = 26.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "npc:a_qi"
            end,
        })
        local foundAtStatic = navOk

        -- 停等 0.35s 验证阿柒已停步面向玩家、不会再 0.18s 走脱交互半径！
        b:WaitSeconds(0.35)
        local preAqiSnap = b:Snap()
        local aqiCtxId = preAqiSnap.activeContext and tostring(preAqiSnap.activeContext.id) or "nil"
        b:Check(aqiCtxId == "npc:a_qi", "W1_ISSUE010_AQI_STOPS_FOR_INTERACT",
            string.format("After 0.35s pause near A Qi (%.2f,%.2f), player=(%.2f,%.2f) activeContext=%s",
                aqiNode and aqiNode.position.x or 0, aqiNode and aqiNode.position.z or 0,
                preAqiSnap.pos.x, preAqiSnap.pos.z, aqiCtxId), true)

        api.PressInteract()
        b:WaitSeconds(0.45)
        local finalSnap = b:Snap()
        b:CaptureShot("mainline_11_post_2018")

        local mq0201Done = (finalSnap.questStates.MQ_02_01 == "COMPLETED")
        local postTracked = finalSnap.trackedQuest --[[@as any]]
        b:Check(navOk and mq0201Done, "MQ_02_01_COMPLETE",
            string.format("nav=%s ctx=%s MQ_02_01=%s postTracked=%s(%s) cash=%.0f rep=%.0f",
                tostring(navOk), aqiCtxId, tostring(finalSnap.questStates.MQ_02_01),
                tostring(postTracked and postTracked.quest_id),
                tostring(postTracked and postTracked.type),
                finalSnap.cash, finalSnap.reputation), true)

        -- ISSUE-024: 完成 MQ_02_01 后应弹出「第一章·2015→2018 阶段完成」轻卡片
        b:Check(finalSnap.modals.contextModal and finalSnap.modals.contextMode == "chapter1_wrapup",
            "W1_ISSUE024_CHAPTER1_WRAPUP_MODAL",
            "Chapter 1 wrap-up modal shown after MQ_02_01 (mode=" .. tostring(finalSnap.modals.contextMode) .. ")", true)

        -- 点击【查看平行人生纪念小票】验证真实里程碑渲染 (ISSUE-018)
        local okOpenRec = api.ClickWidget("wrapup_btn_receipt")
        b:WaitFrames(5)
        local recSnap = b:Snap()
        b:CaptureShot("mainline_12_ending_receipt")
        local msList = recSnap.endingReceiptMilestones or {}
        b:Check(okOpenRec and recSnap.modals.endingModal and #msList >= 1 and (not recSnap.endingReceiptHasFallback),
            "W1_ISSUE018_RECEIPT_REAL_MILESTONES",
            string.format("EndingReceipt real milestones=%d fallback=%s first='%s'",
                #msList, tostring(recSnap.endingReceiptHasFallback), tostring(msList[1] or "")), true)
        api.TriggerHudButton("close_modal")
        b:WaitFrames(4)

        -- 全局主线 0 卡死硬断言 (ISSUE-008/013/014)
        b:Check(#b.stucks_ == 0, "W1_MAINLINE_ZERO_STUCKS",
            string.format("bot_mainline total physical stucks = %d (must be 0)", #b.stucks_), true)

        b:RecordMetric("POST_2018", {
            ok = mq0201Done,
            foundAtStatic = foundAtStatic,
            elapsed = b.elapsed_ - t0,
            walkDist = navSt.walkDist,
            stucks = navSt.stuckCount,
            totalMainlineStucks = #b.stucks_,
            postTrackedId = postTracked and postTracked.quest_id or "nil",
            postTrackedType = postTracked and postTracked.type or "nil",
            finalCash = finalSnap.cash,
            finalRep = finalSnap.reputation,
            finalYear = finalSnap.year,
        })
    end
end, MAX_FRAMES)
