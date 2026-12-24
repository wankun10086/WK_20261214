-- ============================================================================
-- scripts/dev/TestHarness.lua
-- 《如果当年》3D 验收截图预设 (_G.__TEST_SETUP_3D_VIEW) 与真实玩家 Bot 观察/输入代理 (_G.__BOT_API)
-- 从 scripts/main.lua 整洁剥离（P2-02），不修改任何游戏本体逻辑、数值、碰撞或 UI 行为，
-- 100% 保持全部既有预设名与 _G.__BOT_API 对外契约零破坏，并新增 TriggerCookStateForShot 实拍钩子。
-- ============================================================================

local WorldLayout = require("data.world_layout")
local GameState = require("core.GameState")
local TimeCycleManager = require("core.TimeCycleManager")
local QuestManager = require("core.QuestManager")
local StallService = require("core.StallService")
local StartupService = require("core.StartupService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local InputBridge = require("ui.hud.InputBridge")
local ModalStack = require("ui.ModalStack")
local DevTimeConsole = require("dev.DevTimeConsole")

---@class TestHarnessBridge
---@field getRefs fun(): any
---@field setState fun(st: table)
---@field setTestPresetFreeze fun(freeze: boolean)
---@field setFastStoryOverride fun(val: boolean|nil)
---@field isFastStoryMode fun(st?: table): boolean
---@field resetAllUiAndModals fun()
---@field bindGameState fun(st: table, syncPlayerPos?: boolean)
---@field refreshHUD fun()
---@field buildRegretOptions fun(): table[]
---@field startNewRun fun(regretId: string, opts?: table)
---@field openTermSheetModal fun()
---@field openEndingReceipt fun(opts?: table)
---@field openEraChoice fun(eraKey: string, cfg?: table, onChosen?: fun(opt: table))
---@field openSceneTheater fun(spec: table, onDone?: fun(res: any, comp: any), onCancel?: fun())
---@field openEraPocketModal fun(): boolean
---@field openLifePanel fun(initialTab?: string, initialBlueprintSubTab?: string)
---@field openSynergyDeckModal? fun()
---@field openSynergyDraftModal? fun(title?: string, onDone?: fun()): boolean
---@field openBlackSwan? fun(year?: integer, onDone?: fun())
---@field openPhoneFeedModal fun(feedOrId?: string|table)
---@field openNegotiationModal fun(scenarioOrId?: string|table)
---@field openFastTravelModal fun()
---@field syncWorldDistrictsAndEra fun(st: table, notifyUnlock?: boolean)
---@field syncCookBarAndArc fun(arcState: table|nil)

---@class TestHarness
local TestHarness = {}

--- 安装 _G.__TEST_SETUP_3D_VIEW 与 _G.__BOT_API 钩子
---@param bridge TestHarnessBridge
function TestHarness.Install(bridge)
    --- 将任务状态批量置为某里程碑（供截图预设精准构造阶段）
    ---@param st table
    ---@param completedIds string[]
    ---@param activeId string|nil
    ---@param activeProg? integer
    local function setQuestMilestone(st, completedIds, activeId, activeProg)
        QuestManager.Init(st)
        for _, qid in ipairs(completedIds) do
            st.quests.states[qid] = "COMPLETED"
            local def = QuestManager.GetDef(qid)
            if def then
                st.quests.progress[qid] = def.target_count or 1
            end
        end
        st.quests.completed_count = #completedIds
        if type(activeId) == "string" and activeId ~= "" then
            QuestManager.StartQuest(st, activeId)
            QuestManager.SetTrackedQuest(st, activeId)
            if type(activeProg) == "number" and activeProg > 0 then
                st.quests.progress[activeId] = activeProg
                local def = QuestManager.GetDef(activeId)
                if def and type(def.sub_objectives) == "table" and #def.sub_objectives > 0 then
                    st.quests.sub_progress[activeId] = st.quests.sub_progress[activeId] or {}
                    st.quests.sub_progress[activeId][1] = def.sub_objectives[1].target_count or 1
                end
            end
        end
    end

    --- 辅助：构造铁板实时烤制高光态（120° 世界空间弧形火候环 + 3 键铁板手艺条 + 15s Fever 燃能条）
    ---@param opts? { progress?: number, combo?: integer, feverTimer?: number, stage?: string, stallLevel?: integer, freeze?: boolean }
    ---@return boolean ok, table|nil arcState
    local function triggerCookStateForShot(opts)
        local r = bridge.getRefs()
        if not r.initialized then
            return false, nil
        end
        local cfg = type(opts) == "table" and opts or {}
        local freeze = (cfg.freeze ~= false)
        bridge.setTestPresetFreeze(freeze)
        bridge.resetAllUiAndModals()
        if r.npcs ~= nil then
            r.npcs:ClearCustomers()
        end

        local s = GameState.New({ regret_id = "REGRET_01" })
        s.world.hour = 20.4
        s.world.weather = "clear"
        s.year = 2015
        s.world.era_year = 2015
        s.resources.cash = 688.0
        s.resources.reputation = 38
        local lv = math.max(1, math.min(2, math.floor(tonumber(cfg.stallLevel) or 1)))
        s.buildings.stall_level = lv
        s.buildings.stall_stock = 18
        s.buildings.stall_cashbox = 320.0
        if lv >= 2 then
            s.buildings.rain_awning_up = true
        end
        local combo = math.max(0, math.floor(tonumber(cfg.combo) or 3))
        s.stall.crit_streak = combo
        s.stall.max_crit_streak = math.max(combo, 3)

        setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04" }, "MQ_05", 3)
        bridge.setState(s)
        bridge.bindGameState(s, false)

        r = bridge.getRefs()
        if r.player ~= nil then
            r.player:Teleport(-17.8, 3.0, 90.0)
            r.player:SetCameraMode("stall_work")
            if type(r.player.SetSpatulaVisible) == "function" then
                r.player:SetSpatulaVisible(true)
            end
            if type(r.player.TriggerSpatulaFlip) == "function" then
                r.player:TriggerSpatulaFlip((tonumber(cfg.feverTimer) or 12.4) > 0.0)
            end
        end
        if r.npcs ~= nil then
            r.npcs:SetLaoZhouAtTeaCorner(true)
            r.npcs:SpawnCustomer({
                sku_id = "sku_deluxe",
                sku_label = "双蛋满配",
                price = 15,
                patience = 48,
                instant_at_slot = true,
            })
            r.npcs:SpawnCustomer({
                sku_id = "sku_egg",
                sku_label = "加蛋烤冷面",
                price = 11,
                patience = 52,
                instant_at_slot = true,
            })
            r.npcs:SpawnCustomer({
                sku_id = "sku_plain",
                sku_label = "原味烤冷面",
                price = 8,
                patience = 55,
                instant_at_slot = true,
            })
            r.npcs:RefreshVisibility(Vector3(-17.8, 0.0, 3.0))
        end
        if r.vfx ~= nil then
            r.vfx:SetGrillSmokeActive(true)
            r.vfx:PlayCoinBurst(Vector3(-16.6, 1.4, 3.0))
        end

        local prog = math.max(0.05, math.min(0.95, tonumber(cfg.progress) or 0.74))
        local feverTimer = math.max(0.0, tonumber(cfg.feverTimer) or 12.4)
        local stage = tostring(cfg.stage or (prog >= 0.60 and "flip" or (prog >= 0.32 and "sauce" or "topping")))
        local grillPos = (r.street ~= nil and r.street:GetGrillWorldPos()) or Vector3(-19.4, 1.35, 3.15)

        if r.stallGameplay ~= nil then
            r.stallGameplay.inCookRing_ = true
            local cookDur = StallService.GetCookDuration(s)
            r.stallGameplay.cookElapsed_ = cookDur * prog
            r.stallGameplay.dishToppingDone_ = (stage == "sauce" or stage == "flip")
            r.stallGameplay.dishSauceDone_ = (stage == "flip")
            r.stallGameplay.feverTimer_ = feverTimer
            r.stallGameplay.feverActive_ = (feverTimer > 0.0)
        end

        if r.player ~= nil then
            r.player:SetCustomCameraShot(Vector3(-10.4, 4.1, -1.4), Vector3(-18.0, 1.35, 2.9), 46.0)
        end
        if r.worldOverlay ~= nil then
            r.worldOverlay:SetBubble("cust_slot_1", {
                pos = Vector3(-15.0, 0.0, 3.0),
                tag = "双蛋",
                text = "双蛋烤冷面 ¥15",
                tone = "stall",
                progress = 0.80,
                yOffset = 2.15,
            })
            r.worldOverlay:SetBubble("cust_slot_2", {
                pos = Vector3(-15.0, 0.0, 1.55),
                tag = "加蛋",
                text = "加蛋烤冷面 ¥11",
                tone = "orange",
                progress = 0.90,
                yOffset = 2.10,
            })
            r.worldOverlay:SpawnFloatText(Vector3(-15.2, 1.45, 3.65), "狂热双倍暴击! +¥24", "crit", 60.0, true)
        end

        local arcState = {
            visible = true,
            worldPos = grillPos,
            progress = prog,
            heatZoneMin = 0.62,
            heatZoneMax = 0.98,
            inGolden = (prog >= 0.62 and prog <= 0.98),
            stage = stage,
            toppingDone = (stage == "sauce" or stage == "flip"),
            sauceDone = (stage == "flip"),
            combo = combo,
            feverTimer = feverTimer,
            feverMax = 15.0,
            feverActive = (feverTimer > 0.0),
        }

        if r.minimalHud ~= nil then
            r.minimalHud:SetVisible(true)
            r.minimalHud:SetContextAction({
                id = "preset_cook_arc",
                label = "翻面暴击 · 连击x" .. tostring(combo + 1),
                subLabel = "烟火狂热 · 双倍焦香暴击",
                actionKind = "cook",
                progress = prog,
                goldenMin = 0.62,
                goldenMax = 0.98,
                callback = function()
                    if r.stallGameplay ~= nil then
                        r.stallGameplay:TriggerCookAction("flip")
                    end
                end,
            })
        end
        bridge.syncCookBarAndArc(arcState)
        bridge.refreshHUD()
        if r.worldOverlay ~= nil and r.player ~= nil then
            r.worldOverlay:PostUpdate(0.016, r.player:GetCamera(), r.player:GetCameraNode())
        end
        return true, arcState
    end

    --- 全套 3D 验收截图预设（供视觉验收脚本复用）
    ---@param presetName string
    ---@return boolean ok
    local function setup3DTestView(presetName)
        local r = bridge.getRefs()
        if not r.initialized then
            return false
        end

        if presetName == "cook_arc_demo" then
            local okShot = triggerCookStateForShot({ progress = 0.74, combo = 3, feverTimer = 12.4, stage = "flip" })
            return okShot
        end

        -- 6 大篇章独立 3D 场景与光影/人物实拍展示预设（era_showcase_2015 .. era_showcase_2035）
        if type(presetName) == "string" and string.sub(presetName, 1, 13) == "era_showcase_" then
            local yrNum = tonumber(string.sub(presetName, 14))
            if yrNum ~= nil then
                local okShow = DevTimeConsole.SetupEraShowcase(bridge --[[@as DevTimeConsoleContext]], math.floor(yrNum))
                return okShow == true
            end
        end

        bridge.setTestPresetFreeze(true)
        bridge.resetAllUiAndModals()
        if r.npcs ~= nil then
            r.npcs:ClearCustomers()
        end

        local s = GameState.New({ regret_id = "REGRET_01" })
        bridge.setState(s)

        local street_ = r.street --[[@as any]]
        local atmosphere_ = r.atmosphere --[[@as any]]
        local vfx_ = r.vfx --[[@as any]]
        local player_ = r.player --[[@as any]]
        local npcs_ = r.npcs --[[@as any]]
        local guide_ = r.guide --[[@as any]]
        local worldOverlay_ = r.worldOverlay --[[@as any]]
        local minimalHud_ = r.minimalHud --[[@as any]]
        local quickStart_ = r.quickStart --[[@as any]]
        local contextModal_ = r.contextModal --[[@as any]]

        if presetName == "plaza_day" then
            -- 1. 2015 白天大学南门毕业广场 + 右侧极简建档浮层
            s.world.hour = 10.5
            s.world.weather = "clear"
            s.year = 2015
            s.world.era_year = 2015
            s.resources.cash = 300.0
            setQuestMilestone(s, {}, "MQ_01", 0)
            bridge.bindGameState(s, false)

            player_:Teleport(0.0, -21.2, 25.0)
            npcs_:SetNpcPatrolEnabled("lao_chen", false)
            npcs_:SetNpcPosition("lao_zhou", -2.8, -19.8, 125.0)
            npcs_:SetNpcPosition("su_nian", 2.6, -18.5, -155.0)
            npcs_:RefreshVisibility(Vector3(-1.0, 0.0, -21.0))

            player_:SetCustomCameraShot(Vector3(-4.5, 4.4, -10.5), Vector3(-3.8, 2.1, -24.5), 48.0)

            worldOverlay_:SetMarker("npc_lao_zhou", {
                pos = Vector3(-2.8, 0.0, -19.8),
                kind = "main_avail",
                symbol = "!",
                yOffset = 2.85,
            })
            worldOverlay_:SetBubble("npc_lao_zhou_hi", {
                pos = Vector3(-2.8, 0.0, -19.8),
                tag = "老周",
                text = "毕业啦？过来看看这辆车！",
                tone = "amber",
                yOffset = 1.95,
            })

            minimalHud_:SetVisible(false)
            quickStart_:Show(bridge.buildRegretOptions(), true, "2015年·第1日 · 现金 ¥14,800")

        elseif presetName == "nightmarket_stall" then
            -- 2. 夜晚烤冷面 Lv1 摊 + 炭火暖光 + 铁板炊烟 + 3D 排队顾客点单气泡 + "+¥15" 飘字 + 120° 弧形火候环
            s.world.hour = 20.5
            s.world.weather = "clear"
            s.year = 2015
            s.world.era_year = 2015
            s.resources.cash = 428.0
            s.resources.reputation = 26
            s.buildings.stall_level = 1
            s.buildings.stall_stock = 16
            s.buildings.stall_cashbox = 240.0
            setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04" }, "MQ_05", 3)
            bridge.bindGameState(s, false)

            player_:Teleport(-17.8, 3.0, 90.0)
            player_:SetCameraMode("stall_work")
            if type(player_.SetSpatulaVisible) == "function" then
                player_:SetSpatulaVisible(true)
            end
            npcs_:SetLaoZhouAtTeaCorner(true)
            vfx_:SetGrillSmokeActive(true)
            vfx_:PlayCoinBurst(Vector3(-16.6, 1.4, 3.0))

            npcs_:SpawnCustomer({
                sku_id = "sku_deluxe",
                sku_label = "双蛋满配",
                price = 15,
                patience = 48,
                instant_at_slot = true,
            })
            npcs_:SpawnCustomer({
                sku_id = "sku_egg",
                sku_label = "加蛋烤冷面",
                price = 11,
                patience = 52,
                instant_at_slot = true,
            })
            npcs_:SpawnCustomer({
                sku_id = "sku_plain",
                sku_label = "原味烤冷面",
                price = 8,
                patience = 55,
                instant_at_slot = true,
            })
            npcs_:RefreshVisibility(Vector3(-17.8, 0.0, 3.0))

            player_:SetCustomCameraShot(Vector3(-10.2, 4.1, -1.6), Vector3(-17.8, 1.35, 2.8), 46.0)

            worldOverlay_:SetBubble("cust_slot_1", {
                pos = Vector3(-15.0, 0.0, 3.0),
                tag = "双蛋",
                text = "烤冷面 ¥15",
                tone = "stall",
                progress = 0.78,
                yOffset = 2.15,
            })
            worldOverlay_:SetBubble("cust_slot_2", {
                pos = Vector3(-15.0, 0.0, 1.55),
                tag = "加蛋",
                text = "烤冷面 ¥11",
                tone = "orange",
                progress = 0.90,
                yOffset = 2.10,
            })
            worldOverlay_:SetBubble("grill_prog", {
                pos = Vector3(-19.5, 0.0, 3.0),
                tag = "烤制中",
                text = "铁板焦香出餐",
                tone = "amber",
                progress = 0.72,
                yOffset = 1.85,
            })
            worldOverlay_:SpawnFloatText(Vector3(-15.2, 1.35, 3.7), "+¥15", "gold", 60.0, true)
            worldOverlay_:SpawnFloatText(Vector3(-19.6, 1.45, 4.6), "焦香暴击 +¥2", "orange", 60.0, true)

            bridge.syncCookBarAndArc(nil)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction({
                id = "preset_flip",
                label = "翻面暴击",
                subLabel = "黄金区暴击 +30%",
                actionKind = "cook",
                progress = 0.72,
                goldenMin = 0.62,
                goldenMax = 0.98,
                callback = function() end,
            })

        elseif presetName == "stall_upgrade" then
            -- 3. 夜市 Lv2 霓虹灯牌防雨棚 + 3D 兼职学弟帮工 + 脚底 3D 任务导航箭头 + 左上追踪卡
            s.world.hour = 20.8
            s.world.weather = "clear"
            s.year = 2015
            s.world.era_year = 2015
            s.resources.cash = 9100.0
            s.resources.reputation = 62
            s.buildings.stall_level = 2
            s.buildings.stall_stock = 36
            s.buildings.stall_cashbox = 2800.0
            s.buildings.rain_awning_up = true
            s.buildings.has_parttime_helper = true
            setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07" }, "MQ_08", 0)
            bridge.bindGameState(s, false)

            player_:Teleport(-13.2, -0.3, 100.0)
            player_:SetCameraMode("explore")
            npcs_:SetParttimeHelperActive(true)
            vfx_:SetGrillSmokeActive(true)

            npcs_:SpawnCustomer({
                sku_id = "sku_deluxe",
                sku_label = "双蛋满配",
                price = 15,
                patience = 50,
                instant_at_slot = true,
            })
            npcs_:SpawnCustomer({
                sku_id = "sku_egg",
                sku_label = "加蛋烤冷面",
                price = 11,
                patience = 55,
                instant_at_slot = true,
            })
            npcs_:RefreshVisibility(Vector3(-15.5, 0.0, 2.0))

            guide_:SetTrackedTarget(Vector3(13.5, 0.0, -4.0))
            guide_:Update(0.016, player_:GetPosition())

            player_:SetCustomCameraShot(Vector3(-8.4, 4.6, -4.8), Vector3(-17.4, 1.75, 2.4), 48.0)

            local helperHead = npcs_:GetHelperHeadWorldPos() or Vector3(-18.2, 2.1, 4.2)
            worldOverlay_:SetBubble("helper_auto", {
                pos = Vector3(helperHead.x, 0.0, helperHead.z),
                tag = "自动帮工",
                text = "兼职学弟持续颠勺出餐中",
                tone = "green",
                yOffset = 2.15,
            })
            worldOverlay_:SpawnFloatText(Vector3(helperHead.x, 1.45, helperHead.z + 0.8), "+¥15", "green", 60.0, true)
            worldOverlay_:SetBubble("cust_lv2_1", {
                pos = Vector3(-15.0, 0.0, 3.0),
                tag = "双蛋",
                text = "霓虹新摊真香 ¥15",
                tone = "stall",
                progress = 0.84,
                yOffset = 2.10,
            })

            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "cafe_office_build" then
            -- 4. 极光咖啡馆 & 无顶矮墙 3D 孵化楼 101 office_build 45° 俯视建造态
            s.world.hour = 19.6
            s.world.weather = "clear"
            s.year = 2015
            s.world.era_year = 2015
            s.resources.cash = 3600.0
            s.resources.reputation = 78
            s.buildings.stall_level = 2
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots[1] = true
            s.buildings.office_bug_active = true
            s.startup.active = true
            s.startup.company_cash = 8000.0
            s.startup.runway_days = 6.0
            setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08" }, "MQ_09", 1)
            bridge.bindGameState(s, false)

            player_:Teleport(17.5, 8.8, -135.0)
            player_:SetCameraMode("office_build")
            npcs_:SetZhouZijieAtOffice(true)
            npcs_:SetNpcPosition("zhou_zijie", 16.0, 7.5, 45.0)
            npcs_:RefreshVisibility(Vector3(19.0, 0.0, 8.0))

            guide_:RegisterRing("office_slot_2", Vector3(23.5, 0.0, 7.5), 2.1, "cyan", false)
            guide_:SetRingVisible("office_slot_2", true)
            guide_:RegisterRing("office_slot_3", Vector3(16.0, 0.0, 13.0), 2.1, "cyan", false)
            guide_:SetRingVisible("office_slot_3", true)
            guide_:RegisterRing("office_slot_4", Vector3(23.5, 0.0, 13.0), 2.1, "era", false)
            guide_:SetRingVisible("office_slot_4", true)
            guide_:SetTrackedTarget(Vector3(16.0, 0.0, 7.5))
            guide_:Update(0.016, player_:GetPosition())

            player_:SetCustomCameraShot(Vector3(10.5, 13.2, -2.5), Vector3(19.6, 0.8, 8.2), 46.0)

            worldOverlay_:SetMarker("zhou_bug_urgent", {
                pos = Vector3(16.0, 0.0, 7.5),
                kind = "urgent",
                symbol = "急",
                yOffset = 3.25,
            })
            worldOverlay_:SetBubble("zhou_bug_bubble", {
                pos = Vector3(16.0, 0.0, 7.5),
                tag = "Bug",
                text = "接口卡壳了，快过来帮我拍板！",
                tone = "red",
                yOffset = 1.90,
            })
            worldOverlay_:SetBubble("slot2_hint", {
                pos = Vector3(23.5, 0.0, 7.5),
                tag = "建造",
                text = "白板咖啡角 ¥3,000",
                tone = "blue",
                yOffset = 1.20,
            })

            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction({
                id = "preset_fix_bug",
                label = "拍肩解Bug",
                subLabel = "跑通原型 +¥2,500",
                actionKind = "bug",
                callback = function() end,
            })

        elseif presetName == "era_2018_video" then
            -- 5. 跨年 2018 十字路口实景：五彩彩车 + 补光灯 + 探店博主阿柒 + 2018 时代头条
            s.world.hour = 18.7
            s.world.weather = "clear"
            s.resources.cash = 16800.0
            s.resources.reputation = 128
            s.buildings.stall_level = 2
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots[1] = true
            s.buildings.office_prototype_done = true
            setQuestMilestone(s, {
                "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05",
                "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
            }, "MQ_02_01", 0)
            TimeCycleManager.AdvanceEra(s, 2018)
            bridge.bindGameState(s, false)

            street_:SetEra(2018)
            street_:SetMonumentLit(true)
            atmosphere_:SetEraLightTint(2018)
            npcs_:SetEra(2018)

            player_:Teleport(-1.4, 1.2, 25.0)
            npcs_:SetNpcEnabled("a_qi", true)
            npcs_:SetNpcPosition("a_qi", -3.4, 4.6, -150.0)
            npcs_:RefreshVisibility(Vector3(0.0, 0.0, 3.0))

            player_:SetCustomCameraShot(Vector3(-9.6, 5.0, -5.8), Vector3(0.4, 2.7, 5.2), 50.0)

            worldOverlay_:SetMarker("aqi_ch2_main", {
                pos = Vector3(-3.4, 0.0, 4.6),
                kind = "main_avail",
                symbol = "!",
                yOffset = 2.90,
            })
            worldOverlay_:SetBubble("aqi_2018_bubble", {
                pos = Vector3(-3.4, 0.0, 4.6),
                tag = "博主阿柒",
                text = "三秒镜头让你爆单，敢不敢接？",
                tone = "orange",
                yOffset = 1.95,
            })

            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)
            contextModal_:ShowEraBanner({
                eraYear = 2018,
                headline = "2018 · 30秒上热门 · 彩车满街",
                subtitle = "2015 里程碑已刻入南门纪念碑 · 五彩彩车入场，探店博主阿柒携补光灯登场！",
            })

        elseif presetName == "cafe_bar_closeup" then
            -- 6. 极光咖啡馆 HeroPropAnchor_CafeBar 近景验收预设
            s.world.hour = 17.8
            s.world.weather = "clear"
            s.resources.cash = 3600.0
            s.resources.reputation = 65
            bridge.bindGameState(s, false)

            player_:Teleport(14.2, -4.0, 90.0)
            npcs_:RefreshVisibility(Vector3(15.5, 0.0, -4.0))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(15.1, 2.15, -4.2), Vector3(17.6, 0.95, -4.0), 48.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "phase2_stall_lv3" then
            -- 7. Phase 2 Lv3 夜市网红大排档露天餐座+网红串灯实景
            s.world.hour = 20.6
            s.world.weather = "clear"
            s.resources.cash = 12800.0
            s.resources.reputation = 92
            s.buildings.stall_level = 3
            s.buildings.stall_stock = 35
            s.buildings.stall_cashbox = 260.0
            s.buildings.has_parttime_helper = true
            s.stall.active = true
            s.stall.level = 3
            s.stall.unlocked_skus["sku_deluxe"] = true
            s.stall.unlocked_skus["sku_signature"] = true
            setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07" }, "MQ_08", 0)
            bridge.bindGameState(s, false)

            player_:Teleport(-17.8, 3.0, -90.0)
            npcs_:RefreshVisibility(Vector3(-18.5, 0.0, 1.5))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(-11.8, 5.2, -3.5), Vector3(-19.2, 1.1, 1.2), 48.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "phase2_termsheet" then
            -- 8. Phase 2 孵化楼 101 跑道红警 + 顾明川 Term Sheet 3 选 1 融资博弈浮层
            s.world.hour = 19.8
            s.world.weather = "clear"
            s.resources.cash = 9600.0
            s.resources.reputation = 82
            s.buildings.stall_level = 2
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots = { true, true, true, false }
            s.buildings.office_prototype_done = true
            s.buildings.office_bug_active = false
            s.startup.active = true
            s.startup.bp_signed = true
            s.startup.pmf = 42.0
            s.startup.team_size = 4
            s.startup.company_cash = 900.0
            setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09" }, "MQ_10", 0)
            StartupService.RecalculateMetrics(s)
            bridge.bindGameState(s, false)

            player_:Teleport(19.5, 9.5, 180.0)
            npcs_:RefreshVisibility(Vector3(19.5, 0.0, 9.5))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(10.5, 12.8, -1.5), Vector3(19.6, 0.9, 9.5), 46.0)
            minimalHud_:SetVisible(true)
            bridge.openTermSheetModal()

        elseif presetName == "phase2_office_bankrupt" then
            -- 9. Phase 2 孵化楼 101 破产查封 3D 红底封条 + 夜市还债翻身面板
            s.world.hour = 19.6
            s.world.weather = "clear"
            s.resources.cash = 14500.0
            s.resources.reputation = 76
            s.buildings.stall_level = 2
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots = { true, true, false, false }
            s.buildings.office_prototype_done = true
            s.startup.active = true
            s.startup.has_personal_guarantee = true
            s.startup.total_vc_raised = 1200000.0
            setQuestMilestone(s, { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09" }, "MQ_10", 0)
            StartupService.TriggerBankruptcy(s, { custom_debt = 180000, reason = "对赌折戟清盘" })
            bridge.bindGameState(s, false)

            player_:Teleport(10.6, 8.8, 90.0)
            npcs_:RefreshVisibility(Vector3(12.5, 0.0, 9.0))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(8.6, 3.5, 4.5), Vector3(14.5, 1.5, 9.0), 46.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "phase3_era_2020" then
            -- 10. Phase 3 2020 韧性年代实景
            s.world.hour = 17.6
            s.world.weather = "clear"
            s.resources.cash = 36500.0
            s.resources.reputation = 148
            s.buildings.stall_level = 3
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots = { true, true, false, false }
            s.buildings.office_prototype_done = true
            setQuestMilestone(s, {
                "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
                "MQ_02_01", "MQ_02_02", "MQ_02_03",
            }, "MQ_03_01", 0)
            TimeCycleManager.AdvanceEra(s, 2020)
            bridge.bindGameState(s, false)

            player_:Teleport(-4.5, -2.5, 28.0)
            npcs_:RefreshVisibility(Vector3(0.0, 0.0, 0.0))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(-6.2, 5.0, -5.2), Vector3(3.5, 2.5, 4.2), 54.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "phase3_stall_lv4" then
            -- 11. Phase 3 Lv4 临街玻璃门实体小店 + 2023 夜市烟火霓虹门头全景特写
            s.world.hour = 20.4
            s.world.weather = "clear"
            s.resources.cash = 98000.0
            s.resources.reputation = 168
            s.buildings.stall_level = 4
            s.buildings.stall_stock = 48
            s.buildings.stall_cashbox = 420.0
            s.buildings.has_parttime_helper = true
            s.stall.active = true
            s.stall.level = 4
            s.stall.unlocked_skus["sku_deluxe"] = true
            s.stall.unlocked_skus["sku_secret"] = true
            s.stall.unlocked_skus["sku_signature"] = true
            setQuestMilestone(s, {
                "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
                "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02",
            }, "MQ_04_01", 0)
            TimeCycleManager.AdvanceEra(s, 2023)
            bridge.bindGameState(s, false)

            player_:Teleport(-17.8, 3.0, -90.0)
            npcs_:RefreshVisibility(Vector3(-18.5, 0.0, 1.5))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(-9.2, 4.9, -4.6), Vector3(-19.0, 2.1, 1.8), 50.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "phase3_era_2023_opc" then
            -- 12. Phase 3 2023 灵犀 AI 一人公司 (OPC)
            s.world.hour = 19.2
            s.world.weather = "clear"
            s.resources.cash = 64000.0
            s.resources.reputation = 175
            s.buildings.stall_level = 3
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots = { true, true, true, true }
            s.buildings.office_prototype_done = true
            s.startup.active = true
            s.startup.bp_signed = true
            s.startup.pmf = 78.0
            s.startup.company_cash = 48000.0
            TimeCycleManager.AdvanceEra(s, 2023)
            StartupService.PivotToOPC(s)
            setQuestMilestone(s, {
                "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
                "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01",
            }, "MQ_04_02", 0)
            bridge.bindGameState(s, false)

            player_:Teleport(21.2, 11.2, -90.0)
            npcs_:RefreshVisibility(Vector3(20.0, 0.0, 10.0))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(10.2, 13.0, -1.8), Vector3(19.8, 1.0, 9.6), 46.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)

        elseif presetName == "phase3_2035_finale" then
            -- 13. Phase 3 2035 毕业 20 周年终局盛典 + 2035 终局平行人生档案小票
            s.world.hour = 18.2
            s.world.weather = "clear"
            s.resources.cash = 285000.0
            s.resources.reputation = 210
            s.resources.mood = 88
            s.buildings.stall_level = 4
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots = { true, true, true, true }
            s.buildings.office_prototype_done = true
            s.startup.active = true
            s.startup.bp_signed = true
            s.startup.pmf = 92.0
            s.startup.company_cash = 180000.0
            TimeCycleManager.AdvanceEra(s, 2023)
            StartupService.PivotToOPC(s)
            TimeCycleManager.AdvanceEra(s, 2030)
            TimeCycleManager.AdvanceEra(s, 2035)
            GameState.AddMilestone(s, "stall_lv4", "建成 Lv4 临街玻璃门实体旗舰店")
            GameState.AddMilestone(s, "finale_2035", "2035 大学南门毕业 20 周年廿载重逢")
            setQuestMilestone(s, {
                "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
                "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01", "MQ_04_02", "MQ_05_01", "MQ_05_02",
            }, nil, 0)
            bridge.bindGameState(s, false)

            player_:Teleport(-3.0, -16.5, 0.0)
            npcs_:RefreshVisibility(Vector3(-4.0, 0.0, -14.0))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(7.8, 5.2, -13.0), Vector3(-6.2, 2.5, -16.2), 54.0)
            minimalHud_:SetVisible(true)
            bridge.openEndingReceipt({ isFinale2035 = true, markFinished = true, skipMeta = true })

        elseif presetName == "era_choice_demo" then
            -- 14. 2018 风口 3 选 1 抉择弹窗
            s.world.hour = 19.5
            s.world.weather = "clear"
            s.resources.cash = 18500.0
            s.resources.reputation = 62
            s.buildings.stall_level = 2
            s.buildings.has_parttime_helper = true
            s.buildings.office_rented = true
            s.buildings.office_slots[1] = true
            s.buildings.office_prototype_done = true
            s.startup.active = true
            s.startup.bp_signed = true
            s.startup.pmf = 42.0
            s.startup.company_cash = 12000.0
            TimeCycleManager.AdvanceEra(s, 2018)
            setQuestMilestone(s, {
                "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
                "MQ_02_01", "MQ_02_02",
            }, "MQ_02_03", 0)
            bridge.bindGameState(s, false)

            player_:Teleport(-17.8, 3.0, 90.0)
            npcs_:RefreshVisibility(Vector3(-17.8, 0.0, 3.0))
            guide_:Update(0.016, player_:GetPosition())
            player_:SetCustomCameraShot(Vector3(-9.0, 4.8, -3.5), Vector3(-16.5, 1.5, 3.0), 48.0)
            minimalHud_:SetVisible(true)
            minimalHud_:SetContextAction(nil)
            bridge.openEraChoice("era_2018_viral")
        else
            return false
        end

        bridge.refreshHUD()
        worldOverlay_:PostUpdate(0.016, player_:GetCamera(), player_:GetCameraNode())
        return true
    end

    ---@param widgetId string
    ---@return boolean ok, string reason
    local function botClickWidget(widgetId)
        local r = bridge.getRefs()
        local uiRoot_ = r.uiRoot
        if uiRoot_ == nil or type(widgetId) ~= "string" then
            return false, "no_ui_root"
        end
        local w = uiRoot_:FindById(widgetId)
        if w == nil then
            return false, "widget_not_found:" .. widgetId
        end
        if not w:IsVisible() then
            return false, "widget_not_visible:" .. widgetId
        end
        local p = w.props
        if type(p) == "table" and p.pointerEvents == "none" then
            return false, "widget_disabled:" .. widgetId
        end
        w:OnClick()
        return true, "clicked:" .. widgetId
    end

    ---@param node Node|nil
    ---@return boolean
    local function botNodeEnabled(node)
        if node == nil then
            return false
        end
        local ok, val = pcall(function()
            return node:IsEnabled() == true
        end)
        return ok and val == true
    end

    ---@return table
    local function botGetSnapshot()
        local r = bridge.getRefs()
        local state_ = r.state --[[@as any]]
        local player_ = r.player --[[@as any]]
        local street_ = r.street --[[@as any]]
        local npcs_ = r.npcs --[[@as any]]
        local guide_ = r.guide --[[@as any]]
        local interaction_ = r.interaction --[[@as any]]
        local stallGameplay_ = r.stallGameplay --[[@as any]]
        local uiRoot_ = r.uiRoot --[[@as any]]
        local inputBridge_ = r.inputBridge --[[@as any]]
        local worldOverlay_ = r.worldOverlay --[[@as any]]
        local minimalHud_ = r.minimalHud --[[@as any]]
        local quickStart_ = r.quickStart --[[@as any]]
        local contextModal_ = r.contextModal --[[@as any]]
        local narrativeModal_ = r.narrativeModal --[[@as any]]
        local endingModal_ = r.endingModal --[[@as any]]

        local vc = _G.VirtualControls
        local vcVisible = false
        local vcEnabled = false
        if type(vc) == "table" then
            if type(vc.IsVisible) == "function" then
                vcVisible = vc.IsVisible() == true
            end
            if type(vc.IsEnabled) == "function" then
                vcEnabled = vc.IsEnabled() == true
            end
        end

        local pos = player_ ~= nil and player_:GetPosition() or Vector3.ZERO
        local charComp = player_ ~= nil and player_:GetCharacter() or nil
        local tracked = state_ ~= nil and QuestManager.GetTrackedQuest(state_) or nil
        local trackedPos = state_ ~= nil and QuestManager.GetTrackedTargetPos(state_) or nil
        local tempPos, tempLabel = nil, nil
        if interaction_ ~= nil then
            tempPos, tempLabel = interaction_:GetTempNavTarget()
        end

        local rawCtx = interaction_ ~= nil and interaction_:GetActiveContext() or nil
        local activeContext = nil
        if rawCtx ~= nil then
            activeContext = {
                id = rawCtx.id,
                label = rawCtx.label,
                subLabel = rawCtx.subLabel,
                actionKind = rawCtx.actionKind,
                progress = rawCtx.progress,
                goldenMin = rawCtx.goldenMin,
                goldenMax = rawCtx.goldenMax,
            }
        end

        local guidedPos = nil
        if guide_ ~= nil and type(guide_.ResolveGuidedTarget) == "function" then
            local gp = guide_:ResolveGuidedTarget(pos)
            if gp ~= nil then
                guidedPos = { x = gp.x, y = gp.y, z = gp.z }
            end
        end

        local questStates = {}
        local questProgress = {}
        if state_ ~= nil and type(state_.quests) == "table" then
            for k, v in pairs(state_.quests.states or {}) do
                questStates[k] = v
            end
            for k, v in pairs(state_.quests.progress or {}) do
                questProgress[k] = v
            end
        end

        local activeMarkers, shownMarkers = 0, 0
        local activeBubbles, shownBubbles = 0, 0
        local activeFloaters, shownFloaters = 0, 0
        local markerKeys = {}
        local bubbleKeys = {}
        if worldOverlay_ ~= nil then
            for _, m in ipairs(worldOverlay_.markers_ or {}) do
                if m.active then
                    activeMarkers = activeMarkers + 1
                    table.insert(markerKeys, tostring(m.key) .. ":" .. tostring(m.symbol))
                end
                if m.shown then
                    shownMarkers = shownMarkers + 1
                end
            end
            for _, b in ipairs(worldOverlay_.bubbles_ or {}) do
                if b.active then
                    activeBubbles = activeBubbles + 1
                    table.insert(bubbleKeys, tostring(b.key) .. ":" .. tostring(b.lastTag) .. "|" .. tostring(b.lastText))
                end
                if b.shown then
                    shownBubbles = shownBubbles + 1
                end
            end
            for _, f in ipairs(worldOverlay_.floaters_ or {}) do
                if f.active then
                    activeFloaters = activeFloaters + 1
                end
                if f.shown then
                    shownFloaters = shownFloaters + 1
                end
            end
        end

        local frontRaw = npcs_ ~= nil and npcs_:GetFrontCustomer() or nil
        local frontCust = nil
        if frontRaw ~= nil then
            frontCust = {
                id = frontRaw.id,
                isLinMo = frontRaw.isLinMo == true,
                queueSlot = frontRaw.queueSlot,
                patience = frontRaw.patience,
                maxPatience = frontRaw.maxPatience,
                skuId = frontRaw.order and frontRaw.order.sku_id or nil,
                price = frontRaw.order and frontRaw.order.price or nil,
            }
        end

        local waitingList = {}
        if npcs_ ~= nil then
            for _, c in ipairs(npcs_:GetWaitingCustomers()) do
                table.insert(waitingList, {
                    id = c.id,
                    state = c.state,
                    queueSlot = c.queueSlot,
                    isLinMo = c.isLinMo == true,
                    patience = c.patience,
                })
            end
        end

        local zhouNode = npcs_ ~= nil and npcs_:GetNpcNode("zhou_zijie") or nil
        local aqiNode = npcs_ ~= nil and npcs_:GetNpcNode("a_qi") or nil
        local suNode = npcs_ ~= nil and npcs_:GetNpcNode("su_nian") or nil
        local laoZhouNode = npcs_ ~= nil and npcs_:GetNpcNode("lao_zhou") or nil
        local chenNode = npcs_ ~= nil and npcs_:GetNpcNode("chen_xiaoman") or nil
        local suAgent = npcs_ ~= nil and npcs_.namedNpcs_ and npcs_.namedNpcs_["su_nian"] or nil
        local suUmbrellaEn = suAgent ~= nil and botNodeEnabled(suAgent.accessoryNode) or false
        local suAccFlag = suAgent ~= nil and (suAgent.accessoryEnabled == true) or false

        local qsOpen = quickStart_ ~= nil and quickStart_:IsOpen() or false
        local cmOpen = contextModal_ ~= nil and contextModal_:IsOpen() or false
        local cmMode = contextModal_ ~= nil and contextModal_:GetMode() or nil
        local nmOpen = narrativeModal_ ~= nil and narrativeModal_:IsOpen() or false
        local nmMode = narrativeModal_ ~= nil and narrativeModal_:GetMode() or nil
        local emOpen = endingModal_ ~= nil and endingModal_:IsOpen() or false

        local receiptMilestones = {}
        local receiptHasFallback = false
        if emOpen and uiRoot_ ~= nil then
            for i = 1, 5 do
                local ml = uiRoot_:FindById("receipt_milestone_" .. tostring(i))
                if ml ~= nil and type(ml.props) == "table" and type(ml.props.text) == "string" then
                    table.insert(receiptMilestones, ml.props.text)
                end
            end
            receiptHasFallback = uiRoot_:FindById("receipt_milestone_fallback") ~= nil
        end

        local cookArc = (stallGameplay_ ~= nil and type(stallGameplay_.GetGriddleArcState) == "function")
            and stallGameplay_:GetGriddleArcState()
            or nil
        local hudCookBarVisible = minimalHud_ ~= nil and minimalHud_.cookBarWrap_ ~= nil and minimalHud_.cookBarWrap_:IsVisible() or false
        local hudGoldenZoneVisible = minimalHud_ ~= nil and (
            (minimalHud_.actionGoldenZone_ ~= nil and minimalHud_.actionGoldenZone_:IsVisible())
            or (hudCookBarVisible and minimalHud_.currentCookBar_ ~= nil and type(minimalHud_.currentCookBar_.heatZoneMin) == "number")
        ) or false

        local w = state_ and state_.world or {}
        local res = state_ and state_.resources or {}
        local bld = state_ and state_.buildings or {}
        local su = state_ and state_.startup or {}
        local qStore = state_ and state_.quests or {}

        return {
            initialized = r.initialized == true,
            pos = { x = pos.x, y = pos.y, z = pos.z },
            yaw = player_ ~= nil and player_:GetYaw() or 0.0,
            cameraYaw = player_ ~= nil and player_.cameraYaw_ or 0.0,
            cameraPitch = player_ ~= nil and player_.cameraPitch_ or 0.0,
            cameraMode = player_ ~= nil and player_:GetCameraMode() or "unknown",
            cameraOverride = player_ ~= nil and player_.cameraOverride_ == true or false,
            theaterCameraActive = player_ ~= nil and type(player_.IsTheaterCameraActive) == "function" and player_:IsTheaterCameraActive() == true or false,
            flyoverActive = player_ ~= nil and player_:IsFlyoverActive() or false,
            eraFlyoverUiLocked = r.eraFlyoverLock == true,
            carryingBox = player_ ~= nil and player_:IsCarryingBox() or false,
            stateCarryingBox = w.carrying_box == true,
            moveSpeed = charComp ~= nil and charComp:GetMoveSpeed() or 0.0,
            isGrounded = charComp ~= nil and charComp:IsOnGround() or false,
            zone = w.zone or "",
            zoneName = WorldLayout.GetZoneName(w.zone or ""),

            trackedQuest = tracked ~= nil and {
                quest_id = tracked.quest_id,
                title = tracked.title,
                type = tracked.type,
                state = tracked.state,
                short_hint = tracked.short_hint,
                progress_text = tracked.progress_text,
                current = tracked.current,
                target = tracked.target,
                time_left = tracked.time_left,
                time_limit = tracked.time_limit,
                active_sub_index = tracked.active_sub_index,
                target_pos = tracked.target_pos,
                objective_type = tracked.objective_type,
                target_id = tracked.target_id,
                sub_objectives = tracked.sub_objectives,
            } or nil,
            trackedTargetPos = trackedPos,
            guidedTargetPos = guidedPos,
            tempNavTarget = tempPos ~= nil and { x = tempPos.x, y = tempPos.y, z = tempPos.z, label = tempLabel } or nil,
            questStates = questStates,
            questProgress = questProgress,

            year = state_ and state_.year or 2015,
            startYear = state_ and state_.start_year or 2015,
            storyTrack = state_ and (state_.story_track or state_.era_archetype) or "era_mobile_boom",
            unlockedDistricts = {
                west = (type(w.unlocked_districts) == "table" and w.unlocked_districts.west == true) or false,
                east = (type(w.unlocked_districts) == "table" and w.unlocked_districts.east == true) or false,
                north = (type(w.unlocked_districts) == "table" and w.unlocked_districts.north == true) or false,
            },
            phoneUnread = state_ and math.floor(tonumber(state_.phone_unread) or 0) or 0,
            eraYear = w.era_year or 2015,
            eraGroup = w.era_group or "",
            day = w.day or 1,
            hour = w.hour or 0.0,
            weather = w.weather or "clear",
            paused = w.paused == true,

            cash = res.cash or 0.0,
            reputation = res.reputation or 0.0,
            stamina = res.stamina or 0.0,
            blueprint = res.blueprint or 0,
            mood = res.mood or 0.0,

            stallLevel = bld.stall_level or 0,
            stallStock = bld.stall_stock or 0,
            stallCashbox = bld.stall_cashbox or 0.0,
            stallTodaySales = bld.stall_today_sales or 0,
            stallTodayRevenue = bld.stall_today_revenue or 0.0,
            critStreak = state_ and state_.stall and state_.stall.crit_streak or 0,
            maxCritStreak = state_ and state_.stall and state_.stall.max_crit_streak or 0,
            feverActive = cookArc ~= nil and cookArc.feverActive == true or false,
            cookArc = cookArc,
            eraChoices = state_ and state_.stats and state_.stats.era_choices or {},
            rainAwningUp = bld.rain_awning_up == true,
            hasHelper = bld.has_parttime_helper == true,
            helperServedToday = bld.helper_served_today or 0,
            officeRented = bld.office_rented == true,
            officeSlots = {
                bld.office_slots and bld.office_slots[1] == true or false,
                bld.office_slots and bld.office_slots[2] == true or false,
                bld.office_slots and bld.office_slots[3] == true or false,
                bld.office_slots and bld.office_slots[4] == true or false,
            },
            officeBugActive = bld.office_bug_active == true,
            officePrototypeDone = bld.office_prototype_done == true,
            bpSigned = su.bp_signed == true,
            companyCash = su.company_cash or 0.0,
            runwayDays = su.runway_days or 99.0,
            firstNightSettled = qStore.first_night_settled == true,
            hasRedFlag = state_ and state_.stall and state_.stall.has_red_flag == true or false,

            activeContext = activeContext,
            modals = {
                quickStart = qsOpen,
                contextModal = cmOpen,
                contextMode = cmMode,
                narrativeModal = nmOpen,
                narrativeMode = nmMode,
                endingModal = emOpen,
                stackOpen = ModalStack.GetDefault():HasOpen(),
                anyOpen = qsOpen or cmOpen or nmOpen or emOpen,
            },
            hudVisible = minimalHud_ ~= nil and (minimalHud_.visible_ == true) and minimalHud_:GetWidget():IsVisible() or false,
            hudNoticeVisible = minimalHud_ ~= nil and minimalHud_.noticeBar_:IsVisible() or false,
            hudNoticeText = minimalHud_ ~= nil and tostring(minimalHud_.noticeLabel_.props.text or "") or "",
            hudActionVisible = minimalHud_ ~= nil and minimalHud_.actionBtn_:IsVisible() or false,
            hudCookBarVisible = hudCookBarVisible,
            hudActionLabel = minimalHud_ ~= nil and tostring(minimalHud_.actionMainLabel_.props.text or "") or "",
            hudGoldenZoneVisible = hudGoldenZoneVisible,
            hudBottomDockVisible = minimalHud_ ~= nil and minimalHud_.bottomDock_:IsVisible() or false,
            hudStartupPillVisible = minimalHud_ ~= nil and minimalHud_.startupPill_ ~= nil and minimalHud_.startupPill_:IsVisible() or false,
            hudStaminaText = minimalHud_ ~= nil and tostring(minimalHud_.staminaLabel_.props.text or "") or "",
            hudWeatherText = minimalHud_ ~= nil and tostring(minimalHud_.weatherLabel_.props.text or "") or "",
            hudTopActionLabel = minimalHud_ ~= nil and tostring(minimalHud_.jumpDuskLabel_.props.text or "") or "",
            hudSummaryWeatherLabel = state_ ~= nil and tostring(GameState.GetHudSummary(state_).weather_label or "") or "",
            hudPhonePillText = minimalHud_ ~= nil and minimalHud_.phonePillLabel_ ~= nil and tostring(minimalHud_.phonePillLabel_.props.text or "") or "",
            hudTravelPillText = minimalHud_ ~= nil and minimalHud_.travelPillLabel_ ~= nil and tostring(minimalHud_.travelPillLabel_.props.text or "") or "",
            hudQuestHintText = minimalHud_ ~= nil and minimalHud_.questHintLabel_ ~= nil and tostring(minimalHud_.questHintLabel_.props.text or "") or "",
            endingReceiptMilestones = receiptMilestones,
            endingReceiptHasFallback = receiptHasFallback,

            vcVisible = vcVisible,
            vcEnabled = vcEnabled,
            inputBridgeModalOpen = inputBridge_ ~= nil and inputBridge_:IsModalOpen() or false,

            customerCount = npcs_ ~= nil and npcs_:GetActiveCustomerCount() or 0,
            waitingCustomers = waitingList,
            frontCustomer = frontCust,
            activeSkeletonCount = npcs_ ~= nil and npcs_:GetActiveSkeletonCount() or 0,

            overlay = {
                activeMarkers = activeMarkers,
                shownMarkers = shownMarkers,
                activeBubbles = activeBubbles,
                shownBubbles = shownBubbles,
                activeFloaters = activeFloaters,
                shownFloaters = shownFloaters,
                markerKeys = markerKeys,
                bubbleKeys = bubbleKeys,
            },

            visualSync = {
                carryBoxEnabled = player_ ~= nil and botNodeEnabled(player_.carryBoxNode_) or false,
                laozhouCartEnabled = street_ ~= nil and botNodeEnabled(street_.laozhouCartNode_) or false,
                stallLv1Enabled = street_ ~= nil and botNodeEnabled(street_.stallLv1Node_) or false,
                stallLv2Enabled = street_ ~= nil and botNodeEnabled(street_.stallLv2Node_) or false,
                rainAwningEnabled = street_ ~= nil and botNodeEnabled(street_.rainAwningNode_) or false,
                helperNodeEnabled = npcs_ ~= nil and botNodeEnabled(npcs_.helperNode_) or false,
                officeSlot1Enabled = street_ ~= nil and botNodeEnabled(street_.officeSlotNodes_[1]) or false,
                officeSlot2Enabled = street_ ~= nil and botNodeEnabled(street_.officeSlotNodes_[2]) or false,
                era2015Enabled = street_ ~= nil and botNodeEnabled(street_.eraGroups_.Era_2015_Graduation) or false,
                era2018Enabled = street_ ~= nil and botNodeEnabled(street_.eraGroups_.Era_2018_ShortVideo) or false,
                chapterBucket = (street_ ~= nil and type(street_.GetCurrentChapterBucket) == "function")
                    and street_:GetCurrentChapterBucket() or nil,
                classicArchEnabled = street_ ~= nil and botNodeEnabled(street_.southGateArchNode_) or false,
                monumentGlowEnabled = street_ ~= nil and botNodeEnabled(street_.monumentGlowNode_) or false,
                redFlagEnabled = street_ ~= nil and botNodeEnabled(street_.redFlagNode_) or false,
                aqiEnabled = botNodeEnabled(aqiNode),
                suNianUmbrellaEnabled = suUmbrellaEn,
                suNianAccessoryFlag = suAccFlag,
                zhouPos = zhouNode ~= nil and { x = zhouNode.position.x, z = zhouNode.position.z } or nil,
                suPos = suNode ~= nil and { x = suNode.position.x, z = suNode.position.z } or nil,
                laoZhouPos = laoZhouNode ~= nil and { x = laoZhouNode.position.x, z = laoZhouNode.position.z } or nil,
                chenPos = chenNode ~= nil and { x = chenNode.position.x, z = chenNode.position.z } or nil,
            },
        }
    end

    _G["__TEST_SETUP_3D_VIEW"] = setup3DTestView

    _G["__BOT_API"] = {
        GetSnapshot = botGetSnapshot,

        TriggerCookStateForShot = triggerCookStateForShot,

        ---@param regretId? string
        ---@param originConfig? { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] }
        ---@return boolean ok, string reason
        StartNewGame = function(regretId, originConfig)
            local r = bridge.getRefs()
            if r.quickStart == nil or not r.quickStart:IsOpen() then
                return false, "quickStart_not_open"
            end
            if type(originConfig) == "table" and type(r.quickStart.SetOriginSelection) == "function" then
                r.quickStart:SetOriginSelection(originConfig)
            end
            if type(regretId) == "string" and regretId ~= "" then
                for i, item in ipairs(r.quickStart.regrets_ or {}) do
                    if item.id == regretId then
                        botClickWidget("regret_opt_" .. tostring(i))
                        break
                    end
                end
            end
            local okStart, reasonStart = botClickWidget("quickstart_btn_start")
            if okStart and r.contextModal ~= nil and r.contextModal:IsOpen() and r.contextModal:GetMode() == "confirm_dialog" then
                return botClickWidget("confirm_btn_ok")
            end
            return okStart, reasonStart
        end,

        ---@return boolean ok, string reason
        ContinueGame = function()
            local r = bridge.getRefs()
            if r.quickStart == nil or not r.quickStart:IsOpen() then
                return false, "quickStart_not_open"
            end
            return botClickWidget("quickstart_btn_continue")
        end,

        --- 按世界水平方向 (dx, dz) 换算为相机相对摇杆/WASD 输入，完全走真实 KCC + PhysicsWorld
        ---@param dx number
        ---@param dz number
        ---@param isRun? boolean
        ---@return boolean ok, string|nil reason
        SteerWorld = function(dx, dz, isRun)
            local r = bridge.getRefs()
            local player_ = r.player
            if player_ == nil then
                return false, "no_player"
            end
            local vc = _G.VirtualControls
            if type(vc) == "table" and type(vc.IsEnabled) == "function" and not vc.IsEnabled() then
                player_:SetMoveInput(0.0, 0.0, false)
                return false, "virtual_controls_disabled"
            end
            local x = tonumber(dx) or 0.0
            local z = tonumber(dz) or 0.0
            local len = math.sqrt(x * x + z * z)
            if len < 1e-5 then
                player_:SetMoveInput(0.0, 0.0, false)
                return true, "stopped"
            end
            local wx = x / len
            local wz = z / len
            local rad = math.rad(player_.cameraYaw_ or 0.0)
            local s = math.sin(rad)
            local c = math.cos(rad)
            local mz = wx * s + wz * c
            local mx = wx * c - wz * s
            player_:SetMoveInput(mx, mz, isRun ~= false)
            return true, nil
        end,

        StopMove = function()
            local r = bridge.getRefs()
            if r.player ~= nil then
                r.player:SetMoveInput(0.0, 0.0, false)
            end
        end,

        ---@return boolean
        PressInteract = function()
            local r = bridge.getRefs()
            if r.interaction == nil then
                return false
            end
            return r.interaction:TriggerCurrentAction() == true
        end,

        ---@param px number
        ---@param py number
        ---@param bypassUIFilter? boolean
        ---@return table
        TapScreen = function(px, py, bypassUIFilter)
            local r = bridge.getRefs()
            if r.interaction == nil or r.player == nil or r.octree == nil then
                return { handled = false, reason = "not_ready" }
            end
            local modalOpen = r.inputBridge ~= nil and r.inputBridge:IsModalOpen() or false
            if modalOpen and not bypassUIFilter then
                return { handled = false, blockedByModal = true }
            end
            local overUI = InputBridge.IsOverUI(px, py)
            if overUI and not bypassUIFilter then
                return { handled = false, blockedByUI = true, overUI = true }
            end
            local res = r.interaction:HandleScreenTap(px, py, r.player:GetCamera(), r.octree)
            if res == nil then
                return { handled = false, overUI = overUI }
            end
            res.overUI = overUI
            return res
        end,

        ---@param name string
        ---@return boolean ok, string reason
        TriggerHudButton = function(name)
            local r = bridge.getRefs()
            local minimalHud_ = r.minimalHud
            local contextModal_ = r.contextModal
            local narrativeModal_ = r.narrativeModal
            local endingModal_ = r.endingModal
            local quickStart_ = r.quickStart

            if name == "jump_dusk" then
                return botClickWidget("hud_btn_jump_dusk")
            elseif name == "finish_day" then
                return botClickWidget("hud_btn_finish_day")
            elseif name == "open_quests" then
                return botClickWidget("hud_pill_quests")
            elseif name == "open_stall" then
                return botClickWidget("hud_pill_stall")
            elseif name == "open_startup" then
                return botClickWidget("hud_pill_startup")
            elseif name == "open_life" then
                return botClickWidget("hud_btn_life")
            elseif name == "open_phone_feed" then
                return botClickWidget("hud_btn_phone_feed")
            elseif name == "open_travel" then
                return botClickWidget("hud_btn_travel")
            elseif name == "open_settings" then
                return botClickWidget("hud_btn_settings")
            elseif name == "save" then
                return botClickWidget("hud_pill_save")
            elseif name == "cycle_camera" then
                return botClickWidget("hud_pill_camera")
            elseif name == "focus_quest" then
                return botClickWidget("hudQuestTracker")
            elseif name == "collapse_quest" then
                return botClickWidget("hud_quest_collapse")
            elseif name == "cook_topping" then
                return botClickWidget("hud_cook_btn_topping")
            elseif name == "cook_sauce" then
                return botClickWidget("hud_cook_btn_sauce")
            elseif name == "cook_flip" then
                return botClickWidget("hud_cook_btn_flip")
            elseif name == "open_summary" then
                local ok, reason = botClickWidget("stall_btn_summary")
                if ok then
                    return true, reason
                end
                if minimalHud_ ~= nil and minimalHud_.isSummaryMode_ == true then
                    local okTop, reasonTop = botClickWidget("hud_btn_jump_dusk")
                    if okTop then
                        return true, reasonTop
                    end
                end
                if minimalHud_ ~= nil and type(minimalHud_.callbacks_.onOpenSummary) == "function" then
                    minimalHud_.callbacks_.onOpenSummary()
                    return true, "callback:onOpenSummary"
                end
                return false, "open_summary_unavailable"
            elseif name == "close_modal" then
                if narrativeModal_ ~= nil and narrativeModal_:IsOpen() then
                    for _, nid in ipairs({ "phone_btn_close", "pocket_btn_close", "neg_btn_finish", "travel_btn_close", "narrative_btn_close" }) do
                        local ok, reason = botClickWidget(nid)
                        if ok then
                            return true, reason
                        end
                    end
                    narrativeModal_:Close(true)
                    return true, "narrativeModal:Close"
                elseif contextModal_ ~= nil and contextModal_:IsOpen() then
                    for _, cid in ipairs({ "modal_btn_close", "theater_btn_close", "modal_btn_next_day", "era_banner_btn_go", "wrapup_btn_explore", "confirm_btn_cancel", "life_btn_close", "annual_report_btn_close", "meta_btn_close", "settings_btn_close" }) do
                        local ok, reason = botClickWidget(cid)
                        if ok then
                            return true, reason
                        end
                    end
                    contextModal_:Close(true)
                    return true, "contextModal:Close"
                elseif endingModal_ ~= nil and endingModal_:IsOpen() then
                    local ok, reason = botClickWidget("receipt_btn_continue")
                    if ok then
                        return true, reason
                    end
                    endingModal_:Hide()
                    return true, "endingModal:Hide"
                elseif quickStart_ ~= nil and quickStart_:IsOpen() then
                    quickStart_:Hide()
                    return true, "quickStart:Hide"
                end
                return false, "no_modal_open"
            end
            return false, "unknown_button:" .. tostring(name)
        end,

        ClickWidget = botClickWidget,

        ---@param packId? string
        ---@return boolean ok, string reason
        SelectSupplyPack = function(packId)
            local r = bridge.getRefs()
            if r.contextModal == nil or not r.contextModal:IsOpen() or r.state == nil then
                return false, "modal_not_open"
            end
            local mode = r.contextModal:GetMode()
            local prefix = nil
            if mode == "supply_picker" then
                prefix = "supply_pick_"
            elseif mode == "stall_menu" then
                prefix = "stall_pack_"
            else
                return false, "wrong_modal_mode:" .. tostring(mode)
            end
            local want = packId or "pack_light"
            if want == "pack_rescue" or want == "rescue" then
                return botClickWidget(prefix .. "rescue")
            end
            local packs = StallService.GetSupplyPacks(r.state)
            local targetIdx = 1
            for i, pk in ipairs(packs) do
                if pk.id == want then
                    targetIdx = i
                    break
                end
            end
            return botClickWidget(prefix .. tostring(targetIdx))
        end,

        ---@return boolean
        PressTab = function()
            local r = bridge.getRefs()
            if r.inputBridge ~= nil and type(r.inputBridge.callbacks_.onQuestPanelKey) == "function" then
                r.inputBridge.callbacks_.onQuestPanelKey()
                return true
            end
            return false
        end,

        ---@return boolean
        PressEscape = function()
            local r = bridge.getRefs()
            if r.inputBridge ~= nil and type(r.inputBridge.callbacks_.onEscapeKey) == "function" then
                r.inputBridge.callbacks_.onEscapeKey()
                return true
            end
            return false
        end,

        ---@param yaw number
        SetCameraYaw = function(yaw)
            local r = bridge.getRefs()
            if r.player == nil then
                return
            end
            local targetYaw = tonumber(yaw) or 0.0
            local delta = targetYaw - (r.player.cameraYaw_ or 0.0)
            r.player:AddCameraLook(delta, 0.0)
        end,

        ---@param originConfig? { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] }
        ---@param regretId? string
        ---@return boolean ok, string reason
        StartNewRunWithOrigin = function(originConfig, regretId)
            local r = bridge.getRefs()
            bridge.resetAllUiAndModals()
            bridge.startNewRun(regretId or "REGRET_01", {
                originConfig = originConfig,
                skipPrologue = bridge.isFastStoryMode(r.state),
            })
            return true, "started"
        end,

        ---@param enabled boolean|nil
        ---@return boolean
        SetFastStoryMode = function(enabled)
            local r = bridge.getRefs()
            if enabled == nil then
                bridge.setFastStoryOverride(nil)
            else
                bridge.setFastStoryOverride(enabled == true)
            end
            if type(r.state) == "table" then
                r.state.fastStoryMode = (enabled == true)
            end
            return bridge.isFastStoryMode(r.state)
        end,

        ---@param opts? { showBeats?: boolean }
        ---@return boolean
        OpenPrologueTheater = function(opts)
            local r = bridge.getRefs()
            if r.state == nil then
                return false
            end
            local spec = NarrativeTheaterService.BuildPrologueScene(r.state)
            spec.fastStoryMode = false
            if type(opts) == "table" and opts.showBeats == true then
                spec.choices = {}
            end
            bridge.openSceneTheater(spec)
            return r.contextModal ~= nil and r.contextModal:IsOpen()
        end,

        ---@param npcId? string
        ---@param opts? { actOrSceneId?: integer|string, showBeats?: boolean }
        ---@return boolean
        OpenNpcArc = function(npcId, opts)
            local r = bridge.getRefs()
            if r.state == nil then
                return false
            end
            local targetNpcId = npcId or "su_nian"
            local spec = NarrativeTheaterService.BuildNpcArcScene(r.state, targetNpcId, type(opts) == "table" and opts.actOrSceneId or nil)
            if spec == nil then
                return false
            end
            spec.fastStoryMode = false
            if type(opts) == "table" and opts.showBeats == true then
                spec.choices = {}
            end

            -- 清除可能残留的摆摊 3D 气泡与弧形火候环，并切入真正的过肩 3D 电影机位对准目标 NPC
            bridge.syncCookBarAndArc(nil)
            if r.worldOverlay ~= nil then
                r.worldOverlay:ClearAll()
            end
            local targetPos = nil
            if r.npcs ~= nil and type(r.npcs.GetNpcNode) == "function" then
                if targetNpcId == "su_nian" then
                    r.npcs:SetSuNianRainRescue(false)
                end
                local n = r.npcs:GetNpcNode(targetNpcId)
                if n ~= nil then
                    targetPos = n.position
                end
            end
            if r.player ~= nil and targetPos ~= nil then
                if type(r.player.SetSpatulaVisible) == "function" then
                    r.player:SetSpatulaVisible(false)
                end
                if type(r.player.SetCarryingBox) == "function" then
                    r.player:SetCarryingBox(false)
                end
                local curP = r.player:GetPosition()
                local dx0 = targetPos.x - curP.x
                local dz0 = targetPos.z - curP.z
                if (dx0 * dx0 + dz0 * dz0) > (4.0 * 4.0) then
                    -- 苏念站位在 (-7.5, -12.5)，主角站其西北侧 (-8.3, -10.3) 朝东南望向苏念，背景正对发光红砖南门拱门 (0, -26)！
                    local standX = targetPos.x + (targetNpcId == "su_nian" and -0.80 or 1.45)
                    local standZ = targetPos.z + (targetNpcId == "su_nian" and 2.20 or 1.85)
                    local faceNpcYaw = math.deg(math.atan(targetPos.x - standX, targetPos.z - standZ))
                    r.player:Teleport(standX, standZ, faceNpcYaw)
                    if r.npcs ~= nil and type(r.npcs.SetNpcPosition) == "function" then
                        local npcToPlayerYaw = math.deg(math.atan(standX - targetPos.x, standZ - targetPos.z))
                        r.npcs:SetNpcPosition(targetNpcId, targetPos.x, targetPos.z, npcToPlayerYaw)
                        r.npcs:RefreshVisibility(targetPos)
                    end
                end
                r.player:ClearCustomCameraShot()
                if type(r.player.EnterTheaterCamera) == "function" then
                    r.player:EnterTheaterCamera(targetPos, true)
                end
            end

            bridge.openSceneTheater(spec)
            return r.contextModal ~= nil and r.contextModal:IsOpen()
        end,

        ---@return boolean
        OpenEraPocket = function()
            return bridge.openEraPocketModal() == true
        end,

        ---@return boolean
        OpenLifeDossier = function()
            local r = bridge.getRefs()
            if r.state == nil then
                return false
            end
            bridge.openLifePanel("social")
            return r.contextModal ~= nil and r.contextModal:IsOpen()
        end,

        ---@param tabId? string
        ---@return boolean ok, string reason
        OpenEndingMemoirTab = function(tabId)
            local r = bridge.getRefs()
            if r.state == nil or r.endingModal == nil then
                return false, "not_ready"
            end
            if not r.endingModal:IsOpen() then
                local isFin = (tonumber(r.state.year) or 2015) >= 2035
                bridge.openEndingReceipt({ isFinale2035 = isFin, skipMeta = true })
            end
            local want = tostring(tabId or "ticket")
            return botClickWidget("receipt_tab_" .. want)
        end,

        ---@param feedId? string
        ---@return boolean
        OpenPhoneFeed = function(feedId)
            local r = bridge.getRefs()
            bridge.openPhoneFeedModal(feedId)
            return r.narrativeModal ~= nil and r.narrativeModal:IsOpen() and r.narrativeModal:GetMode() == "phone_feed"
        end,

        ---@param scenarioId? string
        ---@return boolean
        OpenNegotiation = function(scenarioId)
            local r = bridge.getRefs()
            bridge.openNegotiationModal(scenarioId)
            return r.narrativeModal ~= nil and r.narrativeModal:IsOpen() and r.narrativeModal:GetMode() == "negotiation"
        end,

        ---@return boolean
        OpenFastTravel = function()
            local r = bridge.getRefs()
            bridge.openFastTravelModal()
            return r.narrativeModal ~= nil and r.narrativeModal:IsOpen() and r.narrativeModal:GetMode() == "fast_travel"
        end,

        --- Sprint 2 时光调试与实拍钩子：一键装配词条盘 + 伤疤并打开词条盘界面
        ---@return boolean ok, string msg
        OpenSynergyDeck = function()
            return DevTimeConsole.OpenSynergyDeck(bridge --[[@as DevTimeConsoleContext]])
        end,

        --- Phase 2B：一键打开「时代风口 · 商业词条三选一」轻肉鸽发牌弹窗
        ---@return boolean ok, string msg
        OpenSynergyDraft = function()
            return DevTimeConsole.OpenSynergyDraft(bridge --[[@as DevTimeConsoleContext]])
        end,

        --- Phase 2B：一键直达复活后的「经营蓝图科技树」子页
        ---@return boolean ok, string msg
        OpenBlueprintTree = function()
            return DevTimeConsole.OpenBlueprintTree(bridge --[[@as DevTimeConsoleContext]])
        end,

        --- Sprint 2：一键构造毒舌账单并直达「热敏超市小票」晒图页
        ---@return boolean ok, string msg
        OpenThermalReceipt = function()
            return DevTimeConsole.OpenThermalReceipt(bridge --[[@as DevTimeConsoleContext]])
        end,

        --- Sprint 2：一键构造 2020 苛待前情并触发 2021 陈小满动态犹大背叛剧场
        ---@param opts? { showBeats?: boolean }
        ---@return boolean ok, string msg
        TriggerJudas2021 = function(opts)
            return DevTimeConsole.TriggerJudas2021(bridge --[[@as DevTimeConsoleContext]], opts)
        end,

        --- Sprint 2：一键注入 AI 替回记录并触发 2030 当面拆穿核爆剧场
        ---@param opts? { showBeats?: boolean }
        ---@return boolean ok, string msg
        TriggerAiExposed2030 = function(opts)
            return DevTimeConsole.TriggerAiExposed2030(bridge --[[@as DevTimeConsoleContext]], opts)
        end,

        --- Sprint 2：一键触发四大时代黑天鹅大考剧场（2015 / 2018 / 2020 / 2023）
        ---@param year? integer
        ---@param opts? { showBeats?: boolean }
        ---@return boolean ok, string msg
        TriggerBlackSwan = function(year, opts)
            return DevTimeConsole.TriggerBlackSwan(bridge --[[@as DevTimeConsoleContext]], year or 2020, opts)
        end,

        --- Sprint 2：一键跳至 2023 开启冰青 AI 自动替回并打开右滑 5G 年代手机
        ---@return boolean ok, string msg
        OpenAiPhone2023 = function()
            local okJump, errJump = DevTimeConsole.JumpToEra(bridge --[[@as DevTimeConsoleContext]], 2023)
            if not okJump then
                return false, errJump
            end
            local r = bridge.getRefs()
            if r.state ~= nil then
                NarrativeTheaterService.ToggleAiAutoReply(r.state, true)
                NarrativeTheaterService.TriggerAiAutoReplyTick(r.state, "su_nian")
                NarrativeTheaterService.TriggerAiAutoReplyTick(r.state, "family_mom")
            end
            bridge.refreshHUD()
            bridge.openPhoneFeedModal("feed_2023_ai_opc")
            r = bridge.getRefs()
            if r.narrativeModal == nil or not r.narrativeModal:IsOpen() then
                bridge.openEraPocketModal()
                r = bridge.getRefs()
            end
            return (r.narrativeModal ~= nil and r.narrativeModal:IsOpen()), "ai_phone_2023_opened"
        end,

        --- Sprint 2：一键打开核心群像谈判并自动推进至第 3 轮正式米纸合同红杠划条款态
        ---@param scenarioId? string 默认 "neg_2018_mcn_split"（阿柒 50 万 MCN 违约金博弈）
        ---@return boolean ok, string msg
        OpenNegotiationContract = function(scenarioId)
            local sid = scenarioId or "neg_2018_mcn_split"
            local yr = 2018
            if string.find(sid, "2023", 1, true) then
                yr = 2023
            elseif string.find(sid, "2020", 1, true) then
                yr = 2020
            elseif string.find(sid, "2015", 1, true) then
                yr = 2015
            end
            DevTimeConsole.JumpToEra(bridge --[[@as DevTimeConsoleContext]], yr)
            bridge.openNegotiationModal(sid)
            -- 沿真实 UI 按钮点击走完前两轮筹码拉扯，直抵第 3 轮米纸合同并划除第 1 条霸王条款！
            for _ = 1, 3 do
                local clickedRoundOpt = false
                for oi = 1, 3 do
                    local okOpt = botClickWidget("neg_opt_" .. tostring(oi))
                    if okOpt then
                        clickedRoundOpt = true
                        break
                    end
                end
                if not clickedRoundOpt then
                    break
                end
            end
            botClickWidget("neg_clause_1")
            local r = bridge.getRefs()
            local opened = (r.narrativeModal ~= nil and r.narrativeModal:IsOpen() and r.narrativeModal:GetMode() == "negotiation")
            return opened, opened and ("negotiation_contract_ready:" .. sid) or "negotiation_open_failed"
        end,

        --- Sprint 2：一键摆好铁板「以做代说」VIP 实操现场（"linmo"=2015 暴雨林默 | "lu"=2020 被裁陆志远）
        ---@param who? "linmo"|"lu"
        ---@return boolean ok, table|nil arcState
        SetupVipSilentCook = function(who)
            return DevTimeConsole.SetupVipSilentCook(bridge --[[@as DevTimeConsoleContext]], who or "linmo")
        end,

        --- 6 大篇章电影级实景对比展示钩子（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
        ---@param year integer
        ---@return boolean ok, string msg
        SetupEraShowcase = function(year)
            return DevTimeConsole.SetupEraShowcase(bridge --[[@as DevTimeConsoleContext]], year or 2015)
        end,

        --- 一键秒切目标年代实景/光影/粒子/群像
        ---@param year integer
        ---@return boolean ok, string msg
        JumpToEra = function(year)
            return DevTimeConsole.JumpToEra(bridge --[[@as DevTimeConsoleContext]], year or 2018)
        end,

        --- 完整导出 DevTimeConsole 供高级验收脚本直接调用
        DevConsole = DevTimeConsole,

        ---@param pointId string
        ---@return boolean ok, string reason
        TriggerOuterPoint = function(pointId)
            local r = bridge.getRefs()
            if r.interaction == nil or type(pointId) ~= "string" then
                return false, "invalid_point"
            end
            local pt = r.interaction:GetPoint(pointId)
            if type(pt) ~= "table" then
                return false, "point_not_found:" .. pointId
            end
            if pt.enabled == false then
                return false, "point_disabled:" .. pointId
            end
            if type(pt.onTrigger) ~= "function" then
                return false, "point_no_trigger:" .. pointId
            end
            pt.onTrigger("bot")
            return true, "triggered:" .. pointId
        end,

        ---@param x number
        ---@param z number
        ---@param yaw? number
        ---@return boolean
        TeleportTo = function(x, z, yaw)
            local r = bridge.getRefs()
            if r.player == nil then
                return false
            end
            local tx = tonumber(x) or 0.0
            local tz = tonumber(z) or 0.0
            local tyaw = tonumber(yaw) or 0.0
            if type(r.player.TeleportTo) == "function" then
                r.player:TeleportTo(tx, tz, tyaw)
            else
                r.player:Teleport(tx, tz, tyaw)
            end
            if r.state ~= nil then
                GameState.SetPlayerPos(r.state, tx, 0.0, tz, tyaw)
            end
            if r.npcs ~= nil then
                r.npcs:RefreshVisibility(r.player:GetPosition())
            end
            if r.interaction ~= nil then
                r.interaction:Update(0.016, r.player:GetPosition())
            end
            bridge.refreshHUD()
            return true
        end,

        ---@return table|nil
        SyncDistricts = function()
            local r = bridge.getRefs()
            if r.state == nil then
                return nil
            end
            bridge.syncWorldDistrictsAndEra(r.state, false)
            bridge.refreshHUD()
            return r.state.world and r.state.world.unlocked_districts or nil
        end,

        ---@return table
        GetRaw = function()
            local r = bridge.getRefs()
            return {
                scene = r.scene,
                octree = r.octree,
                street = r.street,
                atmosphere = r.atmosphere,
                vfx = r.vfx,
                player = r.player,
                npcs = r.npcs,
                guide = r.guide,
                interaction = r.interaction,
                stallGameplay = r.stallGameplay,
                startupGameplay = r.startupGameplay,
                state = r.state,
                uiRoot = r.uiRoot,
                inputBridge = r.inputBridge,
                worldOverlay = r.worldOverlay,
                minimalHud = r.minimalHud,
                quickStart = r.quickStart,
                contextModal = r.contextModal,
                narrativeModal = r.narrativeModal,
                endingModal = r.endingModal,
            }
        end,
    }
end

return TestHarness
