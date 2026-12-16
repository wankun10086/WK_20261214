-- ============================================================================
-- scripts/tests/bot_edge_ui.lua
-- 《如果当年》3D 支线 + 全 HUD/弹窗 + 存档续玩 + 边界/软锁压力 Bot
-- 全量覆盖：
--   - 全部 9 项 @gameplay-auditor 高危假设现场实测（MQ_04/MQ_07/MQ_09 跳步软锁、
--     咖啡耗尽现金经济软锁、SQ_02 同帧秒完成、SQ_04 陈小满隐身/撞亭、NPC 嵌碰撞盒、
--     开弹窗顾客耐心不暂停、Lv2+帮工连点日结无限刷钱、读档垃圾重生、重开局 NPC/顾客残留、
--     小票字典里程碑 #milestones==0、连点翻面 0.1s 暴击、飘字双重高度飞天）
--   - 全部 4 条支线（SQ_01 / SQ_02 / SQ_03 / SQ_04）物理跑图实测
--   - 全部 HUD 按钮与弹窗开关 + VirtualControls 锁定矩阵 + TapScreen 3D 射线拾取
--   - 真实 SaveRun -> EndingReceipt 重回 2015 -> ContinueGame (LoadRun) 视觉与数据同步核查
--   - 库存归 0 排队中 + MQ_06 进行中提前点日结边界实测
-- ============================================================================

local BotController = require("tests.bot_common")

local MAX_FRAMES = 18000

local bot = BotController.New("bot_edge_ui")

--- 通过真实 UI 路径重开全新一局：open_summary -> receipt_btn_restart -> StartNewGame
---@param b BotController
---@param regretId? string
---@return boolean ok
local function restartFreshRun(b, regretId)
    local api = b.api_
    -- 若有弹窗先关闭
    local s = b:Snap()
    if s.modals.contextModal then
        api.TriggerHudButton("close_modal")
        b:WaitFrames(4)
    end
    if not b:Snap().modals.quickStart then
        if not b:Snap().modals.endingModal then
            api.TriggerHudButton("open_summary")
            b:WaitFrames(4)
        end
        api.ClickWidget("receipt_btn_restart")
        b:WaitFrames(3)
        local cSnap = b:Snap()
        if cSnap.modals.contextModal and cSnap.modals.contextMode == "confirm_dialog" then
            api.ClickWidget("confirm_btn_ok")
        end
        b:WaitFrames(5)
    end
    local ok = api.StartNewGame(regretId or "REGRET_01")
    b:WaitFrames(6)
    return ok
end

--- 通过真实 UI 路径保存并读档续玩：HUD [存档] -> open_summary -> receipt_btn_restart -> ContinueGame
---@param b BotController
---@return boolean ok, table preSnap, table postSnap
local function saveAndReloadViaUI(b)
    local api = b.api_
    local preSnap = b:Snap()
    api.TriggerHudButton("save")
    b:WaitFrames(4)

    api.TriggerHudButton("open_summary")
    b:WaitFrames(4)
    api.ClickWidget("receipt_btn_restart")
    b:WaitFrames(3)
    local cSnap2 = b:Snap()
    if cSnap2.modals.contextModal and cSnap2.modals.contextMode == "confirm_dialog" then
        api.ClickWidget("confirm_btn_ok")
    end
    b:WaitFrames(5)

    local qsSnap = b:Snap()
    local okCont, contReason = api.ContinueGame()
    b:WaitFrames(8)
    local postSnap = b:Snap()
    b:Log("BOT_INFO", string.format("SaveReload: qsOpen=%s contOk=%s(%s) cash %.0f->%.0f lv %d->%d",
        tostring(qsSnap.modals.quickStart), tostring(okCont), tostring(contReason),
        preSnap.cash, postSnap.cash, preSnap.stallLevel, postSnap.stallLevel))
    return okCont, preSnap, postSnap
end

--- 走完 MQ_01 + MQ_02（纯物理跑图 + 真实交互，返回 cash=300 状态）
---@param b BotController
---@param tag string
local function playMq01ToMq02(b, tag)
    local api = b.api_
    b:NavigateTo({ x = -12.5, z = -18.0 }, {
        label = tag .. "_mq01",
        arriveRadius = 2.0,
        timeoutSec = 18.0,
        untilFn = function(sn)
            return sn.activeContext ~= nil and sn.activeContext.id == "npc:lao_zhou"
        end,
    })
    b:WaitSeconds(0.15)
    api.PressInteract()
    b:WaitSeconds(0.25)

    b:NavigateTo({ x = -14.0, z = -18.0 }, {
        label = tag .. "_mq02",
        arriveRadius = 1.6,
        timeoutSec = 12.0,
        untilFn = function(sn)
            return sn.activeContext ~= nil and sn.activeContext.id == "prop_laozhou_cart"
        end,
    })
    b:WaitUntil(function(sn) return sn.questStates.MQ_02 == "COMPLETED" end, 3.0)
    b:WaitSeconds(0.15)
end

--- 站在烹饪圈用连点或常规方式出餐直到条件满足
---@param b BotController
---@param tag string
---@param doneFn fun(snap: table): boolean
---@param maxSec number
local function cookUntil(b, tag, doneFn, maxSec)
    local t0 = b.elapsed_
    local api = b.api_
    b:NavigateTo({ x = -17.8, z = 3.0 }, {
        label = tag .. "_cook_ring",
        arriveRadius = 1.25,
        timeoutSec = 15.0,
        untilFn = function(sn)
            return sn.activeContext ~= nil and sn.activeContext.id == "stall_grill_01"
        end,
    })
    while (b.elapsed_ - t0) < maxSec do
        local sn = b:Snap()
        if doneFn(sn) or sn.modals.anyOpen or sn.stallStock <= 0 then
            break
        end
        if sn.activeContext ~= nil and sn.activeContext.id == "stall_grill_01" and sn.frontCustomer ~= nil then
            if type(sn.activeContext.progress) == "number" and sn.activeContext.progress >= 0.65 then
                api.PressInteract()
                b:WaitSeconds(0.25)
            end
        end
        b:YieldFrame()
    end
end

bot:Start(function(b)
    local api = b.api_
    b:Check(type(api.GetSnapshot) == "function", "EDGE_BOOT_API", "_G.__BOT_API ready", true)
    b:WaitFrames(6)
    api.StartNewGame("REGRET_01")
    b:WaitFrames(6)

    -- ========================================================================
    -- PHASE A1：[Wave 1 ISSUE-001] MQ_03 期间越序踩建摊圈 / 点 [配方/店] 建 Lv1 必须被安全拦截，不软锁 MQ_04！
    -- ========================================================================
    do
        b:Log("BOT_PHASE", "=== PHASE A1: Early Lv1 Build Gating (ISSUE-001) ===")
        playMq01ToMq02(b, "A1")
        local sBefore = b:Snap()
        -- 此时 MQ_03 ACTIVE / MQ_04 LOCKED，直接走去 (-19.5, 3.0) 验证建摊圈未启用
        b:NavigateTo({ x = -19.5, z = 3.0 }, {
            label = "A1_early_lv1",
            arriveRadius = 1.6,
            timeoutSec = 22.0,
        })
        b:WaitSeconds(1.5)
        local sEarly = b:Snap()
        local rawA1 = b:Raw()
        local padPt = (rawA1.interaction and rawA1.interaction:GetPoint("stall_pad_lv1") or nil) --[[@as any]]
        local padEnabled = type(padPt) == "table" and padPt.enabled == true
        b:Check((not padEnabled) and sEarly.stallLevel == 0, "W1_ISSUE001_EARLY_LV1_PAD_BLOCKED",
            string.format("During MQ_03=%s: stall_pad_lv1.enabled=%s stallLv=%d",
                tostring(sBefore.questStates.MQ_03), tostring(padEnabled), sEarly.stallLevel), true)

        -- 同时检查 [配方/店] 抽屉在 MQ_03 未完成前也不提供建 Lv1 按钮
        api.TriggerHudButton("open_stall")
        b:WaitFrames(4)
        local okBuildDrawer, reasonBuildDrawer = api.ClickWidget("stall_btn_build_1")
        b:WaitFrames(3)
        api.TriggerHudButton("close_modal")
        b:WaitFrames(3)
        b:Check((not okBuildDrawer) and b:Snap().stallLevel == 0, "W1_ISSUE001_EARLY_LV1_DRAWER_BLOCKED",
            string.format("stall_btn_build_1 blocked during MQ_03 (%s), stallLv=%d", tostring(reasonBuildDrawer), b:Snap().stallLevel), true)
    end

    -- ========================================================================
    -- PHASE A2：[Wave 1 ISSUE-002] 咖啡馆满体力 & MQ_03 前禁买 + 低现金触发【老周赊账救济包】不死档！
    -- ========================================================================
    do
        b:Log("BOT_PHASE", "=== PHASE A2: Cafe Guard + Low-Cash Rescue Supply Pack (ISSUE-002) ===")
        restartFreshRun(b, "REGRET_01")
        playMq01ToMq02(b, "A2")

        -- 穿越十字路口去极光咖啡馆露天吧台北端 (14.8, -1.2)：验证 Wave 2 ISSUE-027 买咖啡与周子杰 (13.5,-4.0) 错开 3.09m 无遮蔽！
        b:NavigateTo({ x = 14.8, z = -1.2 }, {
            label = "A2_walk_cafe",
            arriveRadius = 0.6,
            timeoutSec = 28.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "LM_C1_patio"
            end,
        })
        b:WaitSeconds(0.18)
        local atCafeBar = b:Snap()
        b:Check(atCafeBar.activeContext ~= nil and atCafeBar.activeContext.id == "LM_C1_patio",
            "W2_ISSUE027_CAFE_BAR_SEPARATED_FROM_ZHOU",
            "At (14.8,-1.2) activeContext=" .. tostring(atCafeBar.activeContext and atCafeBar.activeContext.id) .. " (must be LM_C1_patio)", true)
        local cashBeforeCafe = atCafeBar.cash
        for _ = 1, 3 do
            api.PressInteract()
            b:WaitFrames(3)
        end
        local afterCoffee = b:Snap()
        b:Check(math.abs(afterCoffee.cash - cashBeforeCafe) < 0.01, "W1_ISSUE002_CAFE_GUARD_BLOCKS_DRAIN",
            string.format("Cafe blocked before MQ_03 / at full stamina: cash %.0f -> %.0f stamina=%.0f",
                cashBeforeCafe, afterCoffee.cash, afterCoffee.stamina), true)

        -- 走去补给点验证低现金 (<¥60) + 0 库存时补给弹窗出现【老周赊账救济包（10 份 · ¥0）】且领取不死档！
        b:NavigateTo({ x = -24.5, z = -6.0 }, {
            label = "A2_rescue_supply",
            arriveRadius = 1.9,
            timeoutSec = 30.0,
            untilFn = function(sn)
                return sn.activeContext ~= nil and sn.activeContext.id == "LM_B2_supply"
            end,
        })
        b:WaitSeconds(0.15)
        -- 边界构造：模拟资金不足 ¥60 且 0 库存状态，验证老周救济包 UI + 服务端全闭环
        local rawA2 = b:Raw()
        rawA2.state.resources.cash = 40.0
        rawA2.state.buildings.stall_stock = 0
        rawA2.state.buildings.has_parttime_helper = false
        api.PressInteract()
        b:WaitFrames(5)

        local pickSnap = b:Snap()
        local canBuyLight, reasonLight = api.SelectSupplyPack("pack_light")
        b:CaptureShot("edge_a2_rescue_supply_picker")
        b:Check(pickSnap.modals.contextMode == "supply_picker" and (not canBuyLight), "W1_ISSUE002_PAID_PACK_DISABLED_WHEN_POOR",
            string.format("cash=%.0f paid pack_light disabled (%s)", pickSnap.cash, tostring(reasonLight)), true)

        local okRescue, rescueReason = api.SelectSupplyPack("pack_rescue")
        b:WaitFrames(5)
        local afterRescue = b:Snap()
        b:Check(okRescue and afterRescue.stallStock == 10 and math.abs(afterRescue.cash - 40.0) < 0.01,
            "W1_ISSUE002_RESCUE_PACK_CLAIMED",
            string.format("Claimed rescue supply (%s): stock=%d cash=%.0f carryBox=%s",
                tostring(rescueReason), afterRescue.stallStock, afterRescue.cash, tostring(afterRescue.carryingBox)), true)
    end

    -- ========================================================================
    -- PHASE B：全 HUD 按钮、弹窗与 VirtualControls 锁矩阵 + 小票里程碑字典 Bug + TapScreen 射线 + NPC 碰撞盒穿模
    -- ========================================================================
    do
        b:Log("BOT_PHASE", "=== PHASE B: HUD/Modals/VC Lock Matrix + Receipt + Raycast + NPC Clip ===")
        restartFreshRun(b, "REGRET_02")

        -- B1a. [任务] 弹窗开/关/切换追踪 + VC 锁定校验 + PC Tab 键关弹窗 (ISSUE-023)
        api.TriggerHudButton("open_quests")
        b:WaitFrames(4)
        local qSnap = b:Snap()
        b:Check(qSnap.modals.contextModal and qSnap.modals.contextMode == "quest_log", "EDGE_B1_QUEST_MODAL_OPEN", "Quest log opened", true)
        b:Check((not qSnap.vcVisible) and (not qSnap.vcEnabled), "EDGE_B1_QUEST_VC_LOCKED",
            string.format("VC locked on quest_log (vis=%s en=%s)", tostring(qSnap.vcVisible), tostring(qSnap.vcEnabled)), true)
        b:Check((not qSnap.hudBottomDockVisible) and (not qSnap.hudActionVisible), "W2_ISSUE030_QUEST_MODAL_HIDES_DOCK",
            string.format("While quest_log open: dockVis=%s actionVis=%s", tostring(qSnap.hudBottomDockVisible), tostring(qSnap.hudActionVisible)), true)
        b:CaptureShot("edge_b1_quest_log")
        -- 测 Tab 键直接关闭 quest_log (ISSUE-023)
        api.PressTab()
        b:WaitFrames(4)
        local qClosed = b:Snap()
        b:Check((not qClosed.modals.contextModal) and qClosed.vcVisible and qClosed.vcEnabled and qClosed.hudBottomDockVisible, "W1_ISSUE023_TAB_CLOSES_QUEST_LOG",
            string.format("Tab closed quest_log & VC/dock restored (open=%s vis=%s en=%s dock=%s)", tostring(qClosed.modals.contextModal), tostring(qClosed.vcVisible), tostring(qClosed.vcEnabled), tostring(qClosed.hudBottomDockVisible)), true)

        -- M9 顶栏分层与底栏 [人生] 面板：体力徽标显示，17:30 后 [跳黄昏] 保持固定语义，[小票] 迁入 [人生] 面板
        b:Check(string.find(qClosed.hudStaminaText or "", "体力", 1, true) ~= nil and string.find(qClosed.hudTopActionLabel or "", "跳黄昏", 1, true) ~= nil,
            "M9_TOP_STAMINA_AND_FIXED_DUSK_BTN",
            string.format("hudStamina='%s' topBtn='%s'", tostring(qClosed.hudStaminaText), tostring(qClosed.hudTopActionLabel)), true)
        local okLife = api.TriggerHudButton("open_life")
        b:WaitFrames(4)
        local lifeSnap = b:Snap()
        local okLifeRec = okLife and lifeSnap.modals.contextMode == "life_panel" and api.ClickWidget("life_btn_open_receipt")
        b:WaitFrames(4)
        b:Check(okLifeRec and b:Snap().modals.endingModal, "M9_LIFE_PANEL_OPENS_RECEIPT",
            "Clicking bottom [人生] -> life_btn_open_receipt opened EndingReceiptModal", true)
        api.PressEscape()
        b:WaitFrames(4)

        -- B1b. [配方/店] -> Esc 关闭 + [查看人生小票] + Esc 关闭 (ISSUE-023)
        api.TriggerHudButton("open_stall")
        b:WaitFrames(4)
        local stSnap = b:Snap()
        b:Check(stSnap.modals.contextModal and stSnap.modals.contextMode == "stall_menu", "EDGE_B1_STALL_MODAL_OPEN", "Stall menu opened", true)
        b:Check((not stSnap.vcVisible) and (not stSnap.vcEnabled), "EDGE_B1_STALL_VC_LOCKED",
            string.format("VC locked on stall_menu (vis=%s en=%s)", tostring(stSnap.vcVisible), tostring(stSnap.vcEnabled)), true)
        api.PressEscape()
        b:WaitFrames(4)
        b:Check((not b:Snap().modals.contextModal) and b:Snap().vcEnabled, "W1_ISSUE023_ESC_CLOSES_CONTEXT_MODAL",
            "Esc closed stall_menu and restored VC", true)

        api.TriggerHudButton("open_stall")
        b:WaitFrames(4)
        -- 从 stall_menu 内部直接点 stall_btn_summary 切入 EndingReceiptModal
        local okSum, sumReason = api.ClickWidget("stall_btn_summary")
        b:WaitFrames(5)
        local endSnap = b:Snap()
        b:Check(okSum and endSnap.modals.endingModal and (not endSnap.modals.contextModal), "EDGE_B1_ENDING_MODAL_OPEN",
            string.format("Transitioned stall_menu -> endingModal (%s)", tostring(sumReason)), true)
        b:Check((not endSnap.vcVisible) and (not endSnap.vcEnabled), "EDGE_B1_ENDING_VC_LOCKED",
            string.format("VC locked on endingModal (vis=%s en=%s)", tostring(endSnap.vcVisible), tostring(endSnap.vcEnabled)), true)
        b:CaptureShot("edge_b1_ending_receipt")

        local rawB = b:Raw()
        -- 用 Esc 关闭 EndingReceiptModal (ISSUE-023)
        api.PressEscape()
        b:WaitFrames(4)
        local afterEnd = b:Snap()
        b:Check((not afterEnd.modals.endingModal) and afterEnd.vcVisible and afterEnd.vcEnabled, "W1_ISSUE023_ESC_CLOSES_ENDING_MODAL",
            string.format("Esc closed endingModal & restored VC (vis=%s en=%s)", tostring(afterEnd.vcVisible), tostring(afterEnd.vcEnabled)), true)

        -- B1c. [视角] 按钮循环
        ---@type string[]
        local modes = { b:Snap().cameraMode }
        for _ = 1, 3 do
            api.TriggerHudButton("cycle_camera")
            b:WaitFrames(3)
            table.insert(modes, b:Snap().cameraMode)
        end
        b:Check(modes[1] == "explore" and modes[2] == "office_build" and modes[3] == "stall_work" and modes[4] == "explore",
            "EDGE_B1_CYCLE_CAMERA", "Camera cycle: " .. table.concat(modes, "->"))

        -- B2. TapScreen 3D 射线拾取测试（先走到广场中央 (0,-16) 避免拱门横梁遮挡，同时记录 Octree 实际命中节点名以排查 StaticModelMerger 吃掉 InteractId）
        b:NavigateTo({ x = 0.0, z = -16.0 }, { label = "B2_ray_vantage", arriveRadius = 1.2, timeoutSec = 10.0 })
        local rayTargetsPlaza = {
            { name = "JobBoard", pos = Vector3(11.0, 1.4, -18.0), camYaw = 100.0 },
            { name = "Monument", pos = Vector3(-9.5, 1.8, -12.5), camYaw = -65.0 },
            { name = "SouthGateArch", pos = Vector3(-4.2, 2.5, -27.0), camYaw = -160.0 },
            { name = "LaoChenBooth", pos = Vector3(-11.5, 1.3, -7.0), camYaw = -48.0 },
        }
        local rayHits, rayTotal = 0, 0
        local mergedHitCount = 0
        for _, rt in ipairs(rayTargetsPlaza) do
            api.SetCameraYaw(rt.camYaw)
            b:WaitFrames(4)
            local vis, px, py = b:ProjectToScreen(rt.pos)
            rayTotal = rayTotal + 1
            if vis then
                local hitNodeName = "none"
                local cam = (rawB.player --[[@as any]]):GetCamera()
                local octree = (rawB.scene and (rawB.scene --[[@as any]]):GetComponent("Octree") or nil) --[[@as any]]
                if cam ~= nil and octree ~= nil and graphics ~= nil then
                    local ray = cam:GetScreenRay(px / graphics:GetWidth(), py / graphics:GetHeight())
                    local rr = octree:RaycastSingle(ray, RAY_TRIANGLE, 75.0, DRAWABLE_GEOMETRY)
                    if rr ~= nil and rr.node ~= nil then
                        hitNodeName = tostring(rr.node.name)
                    end
                end
                local res = api.TapScreen(px, py)
                if res.handled then
                    rayHits = rayHits + 1
                elseif string.find(hitNodeName, "Merged", 1, true) ~= nil or hitNodeName == "StaticWorld" then
                    mergedHitCount = mergedHitCount + 1
                end
                b:Log("BOT_RAY", string.format("target=%s screen=(%.0f,%.0f) hitNode=%s handled=%s mode=%s id=%s overUI=%s",
                    rt.name, px, py, hitNodeName, tostring(res.handled), tostring(res.mode), tostring(res.interactId), tostring(res.overUI)))
            else
                b:Log("BOT_RAY", string.format("target=%s offscreen", rt.name))
            end
        end
        b:Check(rayHits == 4, "W1_ISSUE007_RAYCAST_PLAZA_4OF4",
            string.format("Plaza 3D raycast hits %d/%d (must be 4/4, mergedStripped=%d)", rayHits, rayTotal, mergedHitCount), true)

        -- B3. NPC 碰撞盒穿模核查（ISSUE-008：全部命名 NPC 均须位于实心碰撞盒之外！）
        local npcCheckList = {
            { id = "su_nian", expectCol = "Col_Monument" },
            { id = "mei_jie", expectCol = "Col_MeiJieStall" },
            { id = "lao_chen", expectCol = "Col_LaoChenBooth" },
            { id = "gu_mingchuan", expectCol = "Col_CafeBuilding" },
            { id = "chen_xiaoman", expectCol = "Col_JobKiosk" },
        }
        for _, nc in ipairs(npcCheckList) do
            local n = (rawB.npcs and rawB.npcs:GetNpcNode(nc.id) or nil) --[[@as any]]
            if n ~= nil then
                local np = { x = tonumber(n.position.x) or 0.0, z = tonumber(n.position.z) or 0.0 }
                local near = b:FindNearestColliders(np, 2)
                local c0 = near[1]
                local insideBox = (c0 ~= nil and c0.dist <= 0.01)
                b:Log("BOT_NPC_CLIP", string.format("npc=%s pos=(%.2f,%.2f) nearestCol=%s dist=%.3fm inside=%s",
                    nc.id, np.x, np.z, c0 and c0.name or "none", c0 and c0.dist or 99, tostring(insideBox)))
                b:Check(not insideBox, "W1_ISSUE008_NPC_CLEAR_" .. nc.id,
                    string.format("NPC %s at (%.2f,%.2f) clear of %s (dist=%.2fm)",
                        nc.id, np.x, np.z, c0 and c0.name or "none", c0 and c0.dist or 99), true)
            end
        end
    end

    -- ========================================================================
    -- PHASE C：完整推进至 MQ_05 -> 测 0.1s 连点暴击 / 飘字高度 / 开弹窗耐心掉落 ->
    --          MQ_06 提前日结 -> SQ_01 垃圾清理与读档重生 -> SQ_02 同帧子目标2 Bug
    -- ========================================================================
    do
        b:Log("BOT_PHASE", "=== PHASE C: MQ05 Exploits + Modal Patience + MQ06 Early FinishDay + SQ01/SQ02 + SaveReload ===")
        restartFreshRun(b, "REGRET_01")
        playMq01ToMq02(b, "C")

        -- MQ_03 买 20 份料
        b:NavigateTo({ x = -24.5, z = -6.0 }, {
            label = "C_mq03",
            arriveRadius = 1.9,
            timeoutSec = 22.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "LM_B2_supply" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitFrames(4)
        api.SelectSupplyPack("pack_light")
        b:WaitSeconds(0.25)

        -- MQ_04 踩圈建 Lv1 摊
        b:NavigateTo({ x = -19.5, z = 3.0 }, {
            label = "C_mq04",
            arriveRadius = 1.6,
            timeoutSec = 18.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_pad_lv1" end,
        })
        b:WaitUntil(function(sn) return sn.stallLevel >= 1 end, 3.0)

        -- C0：[Wave 1 ISSUE-004] MQ_05 期间禁止通过 [配方/店] 提前升 Lv2 或雇帮工
        api.TriggerHudButton("open_stall")
        b:WaitFrames(4)
        local okEarlyLv2 = api.ClickWidget("stall_btn_up_lv2")
        local okEarlyHelper = api.ClickWidget("stall_btn_hire_helper")
        api.TriggerHudButton("close_modal")
        b:WaitFrames(3)
        b:Check((not okEarlyLv2) and (not okEarlyHelper) and b:Snap().stallLevel == 1, "W1_ISSUE004_EARLY_LV2_DRAWER_BLOCKED",
            string.format("During MQ_05: earlyLv2=%s earlyHelper=%s stallLv=%d", tostring(okEarlyLv2), tostring(okEarlyHelper), b:Snap().stallLevel), true)

        -- 站烹饪圈测 C1：0.1s 连点 3 次 [翻面撒酱] 必须被冷却与 58% 封顶拦截，且黄金靶区可见 (ISSUE-016)
        b:NavigateTo({ x = -17.8, z = 3.0 }, {
            label = "C_cook",
            arriveRadius = 1.2,
            timeoutSec = 12.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_grill_01" end,
        })
        local custArrived = b:WaitUntil(function(sn) return sn.frontCustomer ~= nil end, 12.0)
        local rawC = b:Raw()
        if custArrived then
            local cookSnap0 = b:Snap()
            local ctx0 = cookSnap0.activeContext or {}
            b:Check(type(ctx0.goldenMin) == "number" and type(ctx0.goldenMax) == "number" and cookSnap0.hudGoldenZoneVisible == true,
                "W1_ISSUE016_HUD_GOLDEN_ZONE_ACTIVE",
                string.format("golden=[%s,%s] visible=%s", tostring(ctx0.goldenMin), tostring(ctx0.goldenMax), tostring(cookSnap0.hudGoldenZoneVisible)), true)

            local served0 = rawC.state.stall.total_served
            local crit0 = rawC.state.stall.crit_served
            local tFlip0 = b.elapsed_
            api.PressInteract()
            b:WaitFrames(2)
            api.PressInteract()
            b:WaitFrames(2)
            api.PressInteract()
            b:WaitFrames(2)
            local flipDt = b.elapsed_ - tFlip0
            local servedDelta = rawC.state.stall.total_served - served0
            local critDelta = rawC.state.stall.crit_served - crit0
            b:Check(servedDelta == 0 and critDelta == 0, "W1_ISSUE016_NO_INSTANT_CRIT_SPAM",
                string.format("3 rapid clicks in %.3fs -> served=+%d crit=+%d (must be 0/0)", flipDt, servedDelta, critDelta), true)

            -- C2：打开弹窗 2.0s 顾客耐心变化必须严格 == 0 (ISSUE-015)
            b:WaitUntil(function(sn) return sn.frontCustomer ~= nil end, 8.0)
            local preModal = b:Snap()
            if preModal.frontCustomer ~= nil then
                local pat0 = preModal.frontCustomer.patience
                api.TriggerHudButton("open_quests")
                b:WaitSeconds(2.0)
                local duringModal = b:Snap()
                local pat1 = duringModal.frontCustomer and duringModal.frontCustomer.patience or -1
                api.TriggerHudButton("close_modal")
                b:WaitFrames(3)
                local patDrop = (pat1 >= 0) and math.abs(pat0 - pat1) or pat0
                b:Check(patDrop < 0.001, "W1_ISSUE015_MODAL_PAUSES_PATIENCE_ZERO_DROP",
                    string.format("Customer patience during 2.0s quest_log modal: %.3f -> %.3f (drop=%.4fs)", pat0, pat1, patDrop), true)
            end
        end

        -- 完成剩余 MQ_05 单数 -> 解锁 MQ_06 + SQ_01 + SQ_02
        cookUntil(b, "C_mq05_rest", function(sn) return sn.questStates.MQ_05 == "COMPLETED" end, 35.0)
        -- Wave 2 ISSUE-025 & ISSUE-031 & ISSUE-032: 核验飘字高度 <= 3.2m、首日未过早切白天(day==1, hour<=22.5)、当日已售成本 COGS 已累计
        local maxFloatY = 0.0
        for _, fl in ipairs(rawC.worldOverlay.floaters_ or {}) do
            if fl.active and fl.worldPos and fl.worldPos.y > maxFloatY then
                maxFloatY = fl.worldPos.y
            end
        end
        b:Check(maxFloatY <= 3.2, "W2_ISSUE025_FLOAT_TEXT_HEIGHT_CLEAN",
            string.format("Active floatText max worldPos.y=%.2fm (must be <= 3.2m, no double +1.95m)", maxFloatY), true)
        local postMq05 = b:Snap()
        b:Check(postMq05.day == 1 and postMq05.hour <= 22.51, "W2_ISSUE031_FIRST_NIGHT_NO_EARLY_DAYBREAK",
            string.format("Before MQ_06 finishes: day=%d hour=%.2f (soft-capped at <= 22.50)", postMq05.day, postMq05.hour), true)
        local cogsNow = tonumber(rawC.state.buildings.stall_today_cogs) or 0.0
        b:Check(cogsNow > 0.0, "W2_ISSUE032_STALL_COGS_ACCUMULATED",
            string.format("MQ_05 served 5 orders -> stall_today_cogs=%.1f (> 0)", cogsNow), true)
        b:WaitSeconds(0.3)

        -- C3：MQ_06 阵雨与林默急单进行中，点击 HUD [日结] 必须被拒绝，严禁切晴天！(ISSUE-015)
        local preDayMq06 = b:Snap()
        b:Check(preDayMq06.questStates.MQ_06 == "ACTIVE" and preDayMq06.weather == "rain", "EDGE_C3_MQ06_RAIN_STARTED",
            string.format("MQ_06=%s weather=%s", tostring(preDayMq06.questStates.MQ_06), tostring(preDayMq06.weather)), true)
        api.TriggerHudButton("finish_day")
        b:WaitFrames(5)
        local postDayMq06 = b:Snap()
        b:Check((not postDayMq06.modals.contextModal) and postDayMq06.weather == "rain" and postDayMq06.day == preDayMq06.day,
            "W1_ISSUE015_MQ06_BLOCKS_FINISHDAY",
            string.format("FinishDay blocked during MQ_06: modal=%s weather=%s day=%d->%d notice='%s'",
                tostring(postDayMq06.modals.contextMode), tostring(postDayMq06.weather),
                preDayMq06.day, postDayMq06.day, postDayMq06.hudNoticeText), true)

        -- 撑起防雨棚（先沿东侧安全走至 (-17.8, 5.2) 再踩开关，避免贴碰 Lv1 摊车碰撞盒）
        b:FollowWaypoints({
            { x = -17.8, z = 5.2 },
            { x = -19.5, z = 5.2 },
        }, {
            label = "C_awning",
            arriveRadius = 1.4,
            waypointRadius = 1.2,
            timeoutSec = 14.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_rain_switch" end,
        })
        b:WaitUntil(function(sn) return sn.rainAwningUp == true end, 3.0)

        -- C4：支线 SQ_01（找老陈接任务 -> 清第 1 处垃圾 -> 存读档验证垃圾绝不重生 (ISSUE-019) -> 清完得 3D 小红旗）
        local lcNode = rawC.npcs:GetNpcNode("lao_chen")
        b:NavigateTo(function()
            return lcNode ~= nil and { x = lcNode.position.x, z = lcNode.position.z } or { x = -9.4, z = -7.0 }
        end, {
            label = "C4_sq01_laochen",
            arriveRadius = 2.2,
            timeoutSec = 20.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:lao_chen" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitSeconds(0.25)
        local sq01Accepted = (b:Snap().questStates.SQ_01 == "ACTIVE")
        b:Check(sq01Accepted, "EDGE_C4_SQ01_ACCEPT", "SQ_01 state=" .. tostring(b:Snap().questStates.SQ_01), true)

        if sq01Accepted then
            -- 清第 1 处垃圾 (-16, 5)
            b:NavigateTo({ x = -16.0, z = 5.0 }, {
                label = "C4_trash1",
                arriveRadius = 1.5,
                timeoutSec = 14.0,
                untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "trash_sq01_1" end,
            })
            b:WaitSeconds(0.15)
            api.PressInteract()
            b:WaitSeconds(0.2)
            local progAfterT1 = b:Snap().questProgress.SQ_01 or 0
            local t1VisBeforeSave = rawC.street.trashNodes_[1]:IsEnabled()

            -- 现场实测 SaveRun -> Restart -> ContinueGame (LoadRun)！
            local reloadOk, preSave, postLoad = saveAndReloadViaUI(b)
            local rawAfterLoad = b:Raw()
            local t1VisAfterLoad = rawAfterLoad.street.trashNodes_[1]:IsEnabled()
            b:Check(reloadOk and postLoad.rainAwningUp and postLoad.visualSync.rainAwningEnabled and postLoad.visualSync.stallLv1Enabled,
                "EDGE_C4_SAVE_LOAD_LV1_AWNING_SYNC",
                string.format("reload=%s lv=%d(vis=%s) awning=%s(vis=%s) pos=(%.1f,%.1f)->(%.1f,%.1f)",
                    tostring(reloadOk), postLoad.stallLevel, tostring(postLoad.visualSync.stallLv1Enabled),
                    tostring(postLoad.rainAwningUp), tostring(postLoad.visualSync.rainAwningEnabled),
                    preSave.pos.x, preSave.pos.z, postLoad.pos.x, postLoad.pos.z), true)
            b:Check((not t1VisBeforeSave) and (not t1VisAfterLoad), "W1_ISSUE019_SQ01_TRASH_NO_RESPAWN_ON_RELOAD",
                string.format("trash_sq01_1 prog=%d/3 beforeSave=%s afterLoad=%s (must remain false)",
                    progAfterT1, tostring(t1VisBeforeSave), tostring(t1VisAfterLoad)), true)

            -- 实测其余 2 处垃圾点 (-14, 1) 与 (-16, -2) 完成 SQ_01 并点亮 3D 合规小红旗
            local trashTargets = {
                { id = "trash_sq01_2", x = -14.0, z = 1.0 },
                { id = "trash_sq01_3", x = -16.0, z = -2.0 },
            }
            for _, tt in ipairs(trashTargets) do
                b:NavigateTo({ x = tt.x, z = tt.z }, {
                    label = "C4_" .. tt.id,
                    arriveRadius = 1.5,
                    timeoutSec = 14.0,
                    untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == tt.id end,
                })
                b:WaitSeconds(0.15)
                api.PressInteract()
                b:WaitSeconds(0.2)
            end
            local sq01End = b:Snap()
            b:Check(sq01End.questStates.SQ_01 == "COMPLETED" and sq01End.hasRedFlag and sq01End.visualSync.redFlagEnabled,
                "EDGE_C4_SQ01_COMPLETE",
                string.format("SQ_01=%s prog=%d hasRedFlag=%s 3dRedFlag=%s",
                    tostring(sq01End.questStates.SQ_01), sq01End.questProgress.SQ_01 or 0,
                    tostring(sq01End.hasRedFlag), tostring(sq01End.visualSync.redFlagEnabled)), true)
        end

        -- C5：支线 SQ_02（ISSUE-009：接任务当帧 sub2==0，拿花椒后仍为 ACTIVE，必须回梅姐完成交付！）
        b:NavigateTo({ x = -17.6, z = 10.5 }, {
            label = "C5_sq02_meijie",
            arriveRadius = 1.4,
            timeoutSec = 18.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:mei_jie" end,
        })
        b:WaitSeconds(0.18)
        api.PressInteract()
        b:WaitSeconds(0.25)
        b:CaptureShot("edge_c5_sq02_meijie")
        local rawC5 = b:Raw()
        local sq02Sub = (rawC5.state.quests.sub_progress.SQ_02 or {}) --[[@as any]]
        local sq02StateAccept = b:Snap().questStates.SQ_02
        b:Check(sq02StateAccept == "ACTIVE" and (tonumber(sq02Sub[2]) or 0) == 0, "W1_ISSUE009_SQ02_ACCEPT_SUB2_ZERO",
            string.format("After accepting SQ_02: state=%s sub1=%s sub2=%s (sub2 must be 0)",
                tostring(sq02StateAccept), tostring(sq02Sub[1]), tostring(sq02Sub[2])), true)

        -- 去补给点拿花椒（不买料直接关弹窗），验证 SQ_02 保持 ACTIVE (sub1=1, sub2=0)，绝不静默完结！
        b:NavigateTo({ x = -24.5, z = -6.0 }, {
            label = "C5_sq02_pepper",
            arriveRadius = 1.9,
            timeoutSec = 22.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "LM_B2_supply" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitFrames(4)
        api.TriggerHudButton("close_modal")
        b:WaitFrames(4)
        local sq02AfterPepper = b:Snap()
        local sq02SubAfterPepper = (rawC5.state.quests.sub_progress.SQ_02 or {}) --[[@as any]]
        b:Check(sq02AfterPepper.questStates.SQ_02 == "ACTIVE" and (tonumber(sq02SubAfterPepper[1]) or 0) >= 1 and (tonumber(sq02SubAfterPepper[2]) or 0) == 0,
            "W1_ISSUE009_SQ02_NEEDS_RETURN_TO_MEIJIE",
            string.format("After pepper pickup: SQ_02=%s sub1=%s sub2=%s (must stay ACTIVE until returning to Mei Jie)",
                tostring(sq02AfterPepper.questStates.SQ_02), tostring(sq02SubAfterPepper[1]), tostring(sq02SubAfterPepper[2])), true)

        -- 回到梅姐 (-17.6, 10.5) 完成交付并解锁 sku_secret！
        b:NavigateTo({ x = -17.6, z = 10.5 }, {
            label = "C5_sq02_deliver_meijie",
            arriveRadius = 1.6,
            timeoutSec = 22.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:mei_jie" end,
        })
        b:WaitSeconds(0.18)
        api.PressInteract()
        b:WaitSeconds(0.3)
        local sq02Delivered = b:Snap()
        local skuSecretUnlocked = rawC5.state.stall.unlocked_skus.sku_secret == true
        b:Check(sq02Delivered.questStates.SQ_02 == "COMPLETED" and skuSecretUnlocked, "W1_ISSUE009_SQ02_DELIVERED_TO_MEIJIE",
            string.format("After returning to Mei Jie: SQ_02=%s sku_secret=%s",
                tostring(sq02Delivered.questStates.SQ_02), tostring(skuSecretUnlocked)), true)
    end

    -- ========================================================================
    -- PHASE D：完成 MQ_06 -> 测 SQ_03 -> MQ_07 + 无限连点日结刷钱 + 0 库存排队 ->
    --          MQ_08 + MQ_09 + 全状态存读档同步 -> SQ_04 陈小满/陆志远 -> 提前升 Lv2/租办公室软锁 + 重开残留
    -- ========================================================================
    do
        b:Log("BOT_PHASE", "=== PHASE D: MQ06 Finish + SQ03 + Infinite FinishDay + ZeroStock + SaveLoad + SQ04 + Restart Residue ===")
        -- 完成林默 5 份急单以结束 MQ_06 解封 ¥14,800
        cookUntil(b, "D_mq06_finish", function(sn) return sn.questStates.MQ_06 == "COMPLETED" end, 32.0)
        b:WaitSeconds(0.35)
        if b:Snap().modals.contextModal then
            api.TriggerHudButton("close_modal")
            b:WaitFrames(4)
        end
        local afterMq06 = b:Snap()
        b:Check(afterMq06.questStates.MQ_06 == "COMPLETED" and afterMq06.cash >= 14000.0, "EDGE_D_MQ06_UNSEAL_AFTER_EARLY_DAYEND",
            string.format("MQ_06=%s firstNightSettled=%s cash=%.0f", tostring(afterMq06.questStates.MQ_06), tostring(afterMq06.firstNightSettled), afterMq06.cash))

        -- D1：支线 SQ_03（苏念毕业拱门留念照）
        local rawD = b:Raw()
        local suNode = rawD.npcs:GetNpcNode("su_nian")
        b:NavigateTo(function()
            return suNode ~= nil and { x = suNode.position.x, z = suNode.position.z } or { x = -8.2, z = -13.2 }
        end, {
            label = "D1_sq03_sunian",
            arriveRadius = 2.0,
            timeoutSec = 24.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:su_nian" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitSeconds(0.25)
        b:Check(b:Snap().questStates.SQ_03 == "ACTIVE", "EDGE_D1_SQ03_ACCEPT", "SQ_03=" .. tostring(b:Snap().questStates.SQ_03))

        b:NavigateTo({ x = 0.0, z = -26.0 }, {
            label = "D1_sq03_arch",
            arriveRadius = 2.0,
            timeoutSec = 20.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "LM_A1_photo" end,
        })
        local sq03Done = b:WaitUntil(function(sn) return sn.questStates.SQ_03 == "COMPLETED" end, 3.0)
        local postSq03 = b:Snap()
        local moodInt = math.floor((tonumber(postSq03.mood) or 0.0) + 0.5)
        b:Check(sq03Done, "EDGE_D1_SQ03_COMPLETE", "SQ_03=" .. tostring(postSq03.questStates.SQ_03) .. " mood=" .. tostring(moodInt), true)
        -- Wave 2 ISSUE-028: 合影瞬间苏念移动至拱门旁 (1.8, -24.5) 共同留念
        local suPhotoX = postSq03.visualSync.suPos and postSq03.visualSync.suPos.x or -99.0
        local suPhotoZ = postSq03.visualSync.suPos and postSq03.visualSync.suPos.z or -99.0
        b:Check(math.abs(suPhotoX - 1.8) < 1.2 and math.abs(suPhotoZ - (-24.5)) < 1.5,
            "W2_ISSUE028_SQ03_SUNIAN_JOINS_PHOTO",
            string.format("Su Nian photo pos=(%.2f,%.2f) near SouthGateArch (1.8,-24.5)", suPhotoX, suPhotoZ), true)

        -- D2：先测 [P0 软锁 #2] 在 MQ_08 尚未开启时提前找周子杰签 BP 并去孵化楼租办公室会卡死 MQ_09 吗？
        --     （先不做这个破坏主线，放到后面单独快测；先正常做 MQ_07 升 Lv2 + 雇帮工，测连点日结刷钱与 0 库存！）
        b:NavigateTo({ x = -19.5, z = 0.2 }, {
            label = "D2_lv2",
            arriveRadius = 1.4,
            timeoutSec = 26.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_pad_lv2" end,
        })
        b:WaitUntil(function(sn) return sn.stallLevel >= 2 end, 3.0)

        b:NavigateTo({ x = -17.2, z = 0.2 }, {
            label = "D2_helper",
            arriveRadius = 1.35,
            timeoutSec = 10.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_hire_helper" end,
        })
        b:WaitUntil(function(sn) return sn.hasHelper == true end, 3.0)

        -- D2a：1 秒内连点 3 次 HUD [日结] 必须被冷却拦截，0 刷钱！(ISSUE-017)
        local cashBeforeSpam = b:Snap().cash
        local dayBeforeSpam = b:Snap().day
        for _ = 1, 3 do
            api.TriggerHudButton("finish_day")
            b:WaitFrames(4)
            if b:Snap().modals.contextModal then
                api.TriggerHudButton("close_modal")
                b:WaitFrames(4)
            end
        end
        local afterSpam = b:Snap()
        local spamGain = afterSpam.cash - cashBeforeSpam
        b:Check(afterSpam.day == dayBeforeSpam and spamGain <= 0.01, "W1_ISSUE017_FINISHDAY_COOLDOWN_BLOCKS_SPAM",
            string.format("3 rapid FinishDay clicks: day %d->%d cash %.0f->%.0f (+%.0f)",
                dayBeforeSpam, afterSpam.day, cashBeforeSpam, afterSpam.cash, spamGain), true)

        -- D2b：把剩余库存 (约 10 份) 自然消耗到 0，实测库存归 0 + 排队中会发生什么！(#88)
        cookUntil(b, "D2_drain_stock", function(sn) return sn.stallStock <= 0 end, 35.0)
        b:WaitSeconds(1.2)
        local zeroSnap = b:Snap()
        b:CaptureShot("edge_d2_zero_stock")
        local zeroCtxLabel = zeroSnap.activeContext and zeroSnap.activeContext.label or "nil"
        b:Check(zeroSnap.stallStock == 0 and string.find(zeroCtxLabel, "补货", 1, true) ~= nil, "EDGE_D2_ZERO_STOCK_PROMPT",
            string.format("stock=%d customers=%d activeCtxLabel=%s", zeroSnap.stallStock, zeroSnap.customerCount, zeroCtxLabel))
        -- 在 0 库存烹饪圈按交互键，看是否直弹 SupplyPicker
        api.PressInteract()
        b:WaitFrames(4)
        local zeroPickSnap = b:Snap()
        b:Check(zeroPickSnap.modals.contextMode == "supply_picker", "EDGE_D2_ZERO_STOCK_OPENS_SUPPLY",
            "PressInteract at 0-stock cook ring opened mode=" .. tostring(zeroPickSnap.modals.contextMode))
        -- 顺便买 20 份料（保持 carrying_box = true 用于后续全状态存读档同步测试！）
        api.SelectSupplyPack("pack_light")
        b:WaitFrames(5)

        -- D3：签 BP (MQ_08) -> 进孵化楼租首工位 (MQ_09 sub1，此时 carryingBox=true, lv2, helper, officeRented, bugActive)
        b:NavigateTo({ x = 13.5, z = -4.0 }, {
            label = "D3_mq08_cafe",
            arriveRadius = 2.0,
            timeoutSec = 28.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:zhou_zijie" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitSeconds(0.3)

        b:FollowWaypoints({
            { x = 11.2, z = 4.0 },
            { x = 11.2, z = 9.0 },
            { x = 13.8, z = 9.0 },
            { x = 16.0, z = 7.5 },
        }, {
            label = "D3_mq09_office",
            arriveRadius = 1.5,
            waypointRadius = 1.2,
            timeoutSec = 18.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "office_pad_slot1" end,
        })
        b:WaitUntil(function(sn) return sn.officeRented == true end, 3.0)
        b:WaitSeconds(1.5) -- 等 Bug 气泡出来

        -- 全满状态 SaveRun -> Restart -> ContinueGame (LoadRun) 视觉与数据同步核查 (#88)
        -- 注：此时玩家在孵化楼101 (约 22,8)，距夜市帮工 (-18,2) 超过 28m 骨骼裁剪半径，故分别校验 helperActive（数据/逻辑恢复）与 helperNodeEnabled（28m 休眠态）
        local okReloadFull, preFull, postFull = saveAndReloadViaUI(b)
        local rawFull = b:Raw()
        local helperActiveAfterLoad = rawFull.npcs ~= nil and rawFull.npcs.helperActive_ == true
        b:Check(
            okReloadFull
                and postFull.carryingBox == preFull.carryingBox
                and postFull.visualSync.carryBoxEnabled == postFull.carryingBox
                and postFull.stallLevel == 2 and postFull.visualSync.stallLv2Enabled
                and postFull.hasHelper and helperActiveAfterLoad
                and postFull.officeRented and postFull.visualSync.officeSlot1Enabled
                and postFull.officeBugActive,
            "EDGE_D3_FULL_SAVE_LOAD_SYNC",
            string.format("reload=%s carry=%s(vis=%s) lv2=%s helper=%s(active=%s,visAt40m=%s) office=%s(vis=%s) bug=%s",
                tostring(okReloadFull), tostring(postFull.carryingBox), tostring(postFull.visualSync.carryBoxEnabled),
                tostring(postFull.visualSync.stallLv2Enabled), tostring(postFull.hasHelper), tostring(helperActiveAfterLoad),
                tostring(postFull.visualSync.helperNodeEnabled),
                tostring(postFull.officeRented), tostring(postFull.visualSync.officeSlot1Enabled), tostring(postFull.officeBugActive))
        )
        -- ISSUE-018: 打开结局小票实测真实里程碑数组渲染（不再永远显示兜底占位句！）
        api.TriggerHudButton("open_summary")
        b:WaitFrames(5)
        local recMsSnap = b:Snap()
        b:CaptureShot("edge_d3_ending_receipt_milestones")
        local renderedMs = recMsSnap.endingReceiptMilestones or {}
        b:Check(recMsSnap.modals.endingModal and #renderedMs >= 1 and (not recMsSnap.endingReceiptHasFallback),
            "W1_ISSUE018_ENDING_RECEIPT_REAL_MILESTONES",
            string.format("EndingReceipt rendered %d real milestones (fallback=%s first='%s')",
                #renderedMs, tostring(recMsSnap.endingReceiptHasFallback), tostring(renderedMs[1] or "")), true)
        api.TriggerHudButton("close_modal")
        b:WaitFrames(4)

        -- 拍肩解周子杰 Bug 完成 MQ_09 -> 解锁 SQ_04！
        b:WaitSeconds(0.2)
        api.PressInteract()
        b:WaitSeconds(0.35)
        b:Check(b:Snap().questStates.MQ_09 == "COMPLETED" and b:Snap().questStates.SQ_04 == "AVAILABLE", "EDGE_D3_MQ09_UNLOCKS_SQ04",
            string.format("MQ_09=%s SQ_04=%s", tostring(b:Snap().questStates.MQ_09), tostring(b:Snap().questStates.SQ_04)), true)

        -- D4：支线 SQ_04（招聘亭外安全坐标 (11.0, 17.3) 陈小满，绝不嵌亭内！）(ISSUE-008)
        b:FollowWaypoints({
            { x = 11.2, z = 9.0 },
            { x = 11.0, z = 16.5 },
        }, {
            label = "D4_walk_recruit_booth",
            arriveRadius = 1.6,
            waypointRadius = 1.6,
            timeoutSec = 20.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:chen_xiaoman" end,
        })
        b:WaitSeconds(0.35)
        local rawD4 = b:Raw()
        local chenNode = rawD4.npcs:GetNpcNode("chen_xiaoman")
        local chenPos = chenNode and { x = chenNode.position.x, z = chenNode.position.z } or { x = 11.0, z = 17.3 }
        local chenVis = chenNode ~= nil and chenNode:IsEnabled()
        local chenCols = b:FindNearestColliders(chenPos, 2)
        local col0 = chenCols[1]
        local chenInsideKiosk = (col0 ~= nil and col0.dist <= 0.01)
        b:Check(chenVis and (not chenInsideKiosk), "W1_ISSUE008_SQ04_CHEN_VISIBLE_OUTSIDE_KIOSK",
            string.format("ChenXiaoman pos=(%.2f,%.2f) enabled=%s nearCol=%s(d=%.2fm)",
                chenPos.x, chenPos.z, tostring(chenVis), col0 and col0.name or "none", col0 and col0.dist or 99), true)

        local preChen = b:Snap()
        b:CaptureShot("edge_d4_sq04_chen")
        api.PressInteract()
        b:WaitSeconds(0.3)
        local postChen = b:Snap()
        local newChenX = postChen.visualSync.chenPos and postChen.visualSync.chenPos.x or 0
        local newChenZ = postChen.visualSync.chenPos and postChen.visualSync.chenPos.z or 0
        b:Check(postChen.questStates.SQ_04 == "COMPLETED" and math.abs(newChenX - 21.8) < 0.8 and math.abs(newChenZ - 8.4) < 0.8,
            "EDGE_D4_SQ04_COMPLETE",
            string.format("ctx=%s SQ_04=%s chenNewPos=(%.2f,%.2f)",
                tostring(preChen.activeContext and preChen.activeContext.id),
                tostring(postChen.questStates.SQ_04), newChenX, newChenZ), true)

        -- D5：小票点【重回 2015 开新局】-> 校验重开后旧局顾客==0、陈小满复位回 (11.0, 17.3)、苏念无幽灵伞 (ISSUE-019)
        b:Log("BOT_PHASE", "=== PHASE D5: New Run Restart Residue Check (ISSUE-019) ===")
        restartFreshRun(b, "REGRET_01")
        local fresh = b:Snap()
        local rawFresh = b:Raw()
        local freshCustCount = fresh.customerCount
        local freshChenNode = rawFresh.npcs:GetNpcNode("chen_xiaoman")
        local freshChenEnabled = freshChenNode ~= nil and freshChenNode:IsEnabled() or false
        local freshChenPos = freshChenNode ~= nil and freshChenNode.position or Vector3.ZERO
        local chenResetOk = (math.abs(freshChenPos.x - 11.0) < 0.6 and math.abs(freshChenPos.z - 17.3) < 0.6)
        b:Check(freshCustCount == 0 and (not freshChenEnabled) and chenResetOk and (not fresh.visualSync.suNianUmbrellaEnabled),
            "W1_ISSUE019_RESTART_ZERO_RESIDUE",
            string.format("Fresh run after restart: customerCount=%d chenEnabled=%s chenPos=(%.1f,%.1f) suUmbrella=%s",
                freshCustCount, tostring(freshChenEnabled), freshChenPos.x, freshChenPos.z, tostring(fresh.visualSync.suNianUmbrellaEnabled)), true)
    end

    -- ========================================================================
    -- PHASE E：[Wave 1 ISSUE-003] MQ_07 期间提前找周子杰签 BP / 进孵化楼租房必须被拦截，完成 MQ_07 后 MQ_08 正常解锁！
    -- ========================================================================
    do
        b:Log("BOT_PHASE", "=== PHASE E: Early BP & Early Office Rent Gating (ISSUE-003) ===")
        playMq01ToMq02(b, "E")
        b:NavigateTo({ x = -24.5, z = -6.0 }, {
            label = "E_mq03", arriveRadius = 1.9, timeoutSec = 22.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "LM_B2_supply" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitFrames(4)
        api.SelectSupplyPack("pack_light")
        b:WaitSeconds(0.2)

        b:NavigateTo({ x = -19.5, z = 3.0 }, {
            label = "E_mq04", arriveRadius = 1.6, timeoutSec = 18.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_pad_lv1" end,
        })
        b:WaitUntil(function(sn) return sn.stallLevel >= 1 end, 3.0)

        cookUntil(b, "E_mq05", function(sn) return sn.questStates.MQ_05 == "COMPLETED" end, 32.0)
        b:WaitSeconds(0.25)

        b:FollowWaypoints({
            { x = -17.8, z = 5.2 },
            { x = -19.5, z = 5.2 },
        }, {
            label = "E_mq06_aw", arriveRadius = 1.4, waypointRadius = 1.2, timeoutSec = 14.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_rain_switch" end,
        })
        b:WaitUntil(function(sn) return sn.rainAwningUp == true end, 3.0)

        cookUntil(b, "E_mq06_rush", function(sn) return sn.questStates.MQ_06 == "COMPLETED" end, 32.0)
        b:WaitSeconds(0.35)
        if b:Snap().modals.contextModal then
            api.TriggerHudButton("close_modal")
            b:WaitFrames(4)
        end

        -- 此时 MQ_07 ACTIVE、MQ_08/MQ_09 LOCKED、cash ≈ ¥14,800！
        -- 尝试提前找周子杰签 BP -> 必须被拦截（bpSigned 仍为 false）
        b:NavigateTo({ x = 13.5, z = -4.0 }, {
            label = "E_early_bp", arriveRadius = 2.0, timeoutSec = 28.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "npc:zhou_zijie" end,
        })
        b:WaitSeconds(0.15)
        api.PressInteract()
        b:WaitSeconds(0.25)
        local afterEarlyBp = b:Snap()
        b:Check(afterEarlyBp.bpSigned == false, "W1_ISSUE003_EARLY_BP_BLOCKED",
            string.format("While MQ_07=%s MQ_08=%s: bpSigned=%s (must be false)",
                tostring(afterEarlyBp.questStates.MQ_07), tostring(afterEarlyBp.questStates.MQ_08), tostring(afterEarlyBp.bpSigned)), true)

        -- 尝试提前走进孵化楼槽 1 (16.0, 7.5) 租房 -> 必须被拦截（office_pad_slot1 禁用且 officeRented==false）
        b:FollowWaypoints({
            { x = 11.2, z = 4.0 },
            { x = 11.2, z = 9.0 },
            { x = 13.8, z = 9.0 },
            { x = 16.0, z = 7.5 },
        }, {
            label = "E_early_office", arriveRadius = 1.5, waypointRadius = 1.2, timeoutSec = 18.0,
        })
        b:WaitSeconds(1.5)
        local sEarlyRent = b:Snap()
        local rawE = b:Raw()
        local slot1Pt = (rawE.interaction and rawE.interaction:GetPoint("office_pad_slot1") or nil) --[[@as any]]
        local slot1En = type(slot1Pt) == "table" and slot1Pt.enabled == true
        b:Check((not sEarlyRent.officeRented) and (not slot1En), "W1_ISSUE003_EARLY_OFFICE_RENT_BLOCKED",
            string.format("While MQ_09=%s: officeRented=%s slot1.enabled=%s",
                tostring(sEarlyRent.questStates.MQ_09), tostring(sEarlyRent.officeRented), tostring(slot1En)), true)

        -- 折返夜市完成 MQ_07 -> 验证 MQ_08 正常解锁且无软锁！
        b:FollowWaypoints({
            { x = 13.5, z = 9.0 },
            { x = 11.2, z = 9.0 },
            { x = 0.0, z = 4.0 },
            { x = -17.5, z = 0.2 },
            { x = -19.5, z = 0.2 },
        }, {
            label = "E_back_mq07_lv2", arriveRadius = 1.4, waypointRadius = 2.0, timeoutSec = 28.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_pad_lv2" end,
        })
        b:WaitUntil(function(sn) return sn.stallLevel >= 2 end, 3.0)
        b:NavigateTo({ x = -17.2, z = 0.2 }, {
            label = "E_mq07_helper", arriveRadius = 1.4, timeoutSec = 10.0,
            untilFn = function(sn) return sn.activeContext ~= nil and sn.activeContext.id == "stall_hire_helper" end,
        })
        b:WaitUntil(function(sn) return sn.hasHelper == true end, 3.0)
        b:WaitSeconds(0.25)
        local afterMq07 = b:Snap()
        b:Check(afterMq07.questStates.MQ_07 == "COMPLETED" and afterMq07.questStates.MQ_08 == "ACTIVE" and (not afterMq07.bpSigned),
            "W1_ISSUE003_MQ08_CLEAN_UNLOCK_NO_SOFTLOCK",
            string.format("MQ_07=%s MQ_08=%s bpSigned=%s officeRented=%s",
                tostring(afterMq07.questStates.MQ_07), tostring(afterMq07.questStates.MQ_08),
                tostring(afterMq07.bpSigned), tostring(afterMq07.officeRented)), true)
    end
end, MAX_FRAMES)
