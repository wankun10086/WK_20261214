-- ============================================================================
-- scripts/main.lua
-- 《如果当年》3D 任务驱动模拟经营游戏（Phase 1 核心竖切）总入口
-- 严格遵守 UrhoX 3D + HUD 工程铁律：
--   - 横屏优先 pcall(common.setDeviceOrientation({ value = "landscape" }))
--   - 全工程唯一全局 SubscribeToEvent("Update", "HandleUpdate")
--     与唯一全局 SubscribeToEvent("PostUpdate", "HandlePostUpdate")
--   - PostUpdate 顺序：先 PlayerController:PostUpdate (ThirdPersonCamera)，
--     紧接着 WorldOverlay:PostUpdate（彻底消除 1 帧气泡漂移）
--   - 所有 Scene / Controller / UI 根树保留模块级强引用防 GC
--   - 暴露 _G.__TEST_SETUP_3D_VIEW(presetName) 支持 5 大 3D 验收截图预设
-- ============================================================================

local UI = require("urhox-libs/UI")

-- 数据与核心逻辑层
local WorldLayout = require("data.world_layout")
local NpcsData = require("data.npcs_m0")
local QuestsData = require("data.quests_m0_3d")
local GameState = require("core.GameState")
local SaveManager = require("core.SaveManager")
local TimeCycleManager = require("core.TimeCycleManager")
local QuestManager = require("core.QuestManager")
local StallService = require("core.StallService")
local StartupService = require("core.StartupService")
local EraChoiceService = require("core.EraChoiceService")
local EndingEvaluator = require("core.EndingEvaluator")
local okBpTree_, BlueprintTreeService = pcall(require, "core.BlueprintTreeService")
if not okBpTree_ then
    okBpTree_, BlueprintTreeService = pcall(require, "core/BlueprintTreeService")
end
if not okBpTree_ then
    BlueprintTreeService = nil
end
local okLifeDim_, LifeDimensionService = pcall(require, "core.LifeDimensionService")
if not okLifeDim_ then
    okLifeDim_, LifeDimensionService = pcall(require, "core/LifeDimensionService")
end
if not okLifeDim_ then
    LifeDimensionService = nil
end
local okMetaProg_, MetaProgressService = pcall(require, "core.MetaProgressService")
if not okMetaProg_ then
    okMetaProg_, MetaProgressService = pcall(require, "core/MetaProgressService")
end
if not okMetaProg_ then
    MetaProgressService = nil
end
local okNarrData_, InteractiveNarratives = pcall(require, "data.interactive_narratives")
if not okNarrData_ then
    InteractiveNarratives = nil
end

-- 3D 世界底座层
local StreetBuilder = require("world.StreetBuilder")
local AtmosphereController = require("world.AtmosphereController")
local VfxAudioManager = require("world.VfxAudioManager")
local PlayerController = require("world.PlayerController")
local NpcAgentManager = require("world.NpcAgentManager")
local QuestVisualGuide = require("world.QuestVisualGuide")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

-- 3D 玩法控制层
local InteractionSystem = require("gameplay.InteractionSystem")
local StallGameplay3D = require("gameplay.StallGameplay3D")
local StartupGameplay3D = require("gameplay.StartupGameplay3D")

-- 极简 HUD 与浮层层
local HUDTheme = require("ui.HUDTheme")
local InputBridge = require("ui.hud.InputBridge")
local WorldOverlay = require("ui.hud.WorldOverlay")
local MinimalHUD = require("ui.hud.MinimalHUD")
local QuickStartOverlay = require("ui.modals.QuickStartOverlay")
local ContextModal = require("ui.modals.ContextModal")
local InteractiveNarrativeModal = require("ui.modals.InteractiveNarrativeModal")
local EndingReceiptModal = require("ui.modals.EndingReceiptModal")

-- ============================================================================
-- 1. 模块级强引用（严防 Lua GC 回收 Scene / 控制器 / UI 根树）
-- ============================================================================

---@type Scene
local scene_
---@type Octree
local octree_
---@type StreetBuilderInstance
local street_
---@type AtmosphereControllerInstance
local atmosphere_
---@type VfxAudioManagerInstance
local vfx_
---@type PlayerControllerInstance
local player_
---@type NpcAgentManagerInstance
local npcs_
---@type QuestVisualGuideInstance
local guide_
---@type InteractionSystemInstance
local interaction_
---@type StallGameplay3DInstance
local stallGameplay_
---@type StartupGameplay3DInstance
local startupGameplay_

---@type table
local state_
---@type Panel
local uiRoot_
---@type InputBridge
local inputBridge_
---@type WorldOverlay
local worldOverlay_
---@type MinimalHUD
local minimalHud_
---@type QuickStartOverlay
local quickStart_
---@type ContextModal
local contextModal_
---@type InteractiveNarrativeModal
local narrativeModal_
---@type EndingReceiptModal
local endingModal_

local hudRefreshTimer_ = 0.0
local autoSaveTimer_ = 0.0
local testPresetFreeze_ = false
local eraFlyoverLock_ = false
local syncingState_ = false
local initialized_ = false
local ngPlusEnabled_ = false
local settings_ = { master_volume = 0.8, camera_sensitivity = 1.0, invert_y = false }

local CAMERA_MODE_LABELS = {
    explore = "逛街",
    stall_work = "近景",
    office_build = "俯视",
    dialogue = "特写",
    era_flyover = "跨年",
}

local openStartupDashboard
local openTermSheetModal
local openBankruptcyModal
local openStartupMenuRouter
local openMetaGallery
local openSettingsModal
local openPhoneFeedModal
local openNegotiationModal
local openFastTravelModal
local syncWorldDistrictsAndEra
local registerOuterDistrictInteractions
local buildMetaSummaryText
local buildQuickStartExtra

-- ============================================================================
-- 2. 工具与 HUD 视图同步
-- ============================================================================

---@return QuickStartRegretOption[]
local function buildRegretOptions()
    ---@type QuickStartRegretOption[]
    local opts = {}
    local src = QuestsData.regret_quests or {}
    for _, rq in ipairs(src) do
        table.insert(opts, {
            id = rq.quest_id,
            title = rq.title,
            hint = rq.short_hint,
        })
    end
    return opts
end

---@return boolean hasSave, string summary
local function inspectSavedRun()
    if not SaveManager.HasRun(1) then
        return false, ""
    end
    local saved = SaveManager.LoadRun(1)
    if type(saved) ~= "table" or type(saved.world) ~= "table" then
        return false, ""
    end
    local year = math.floor(tonumber(saved.year) or 2015)
    local day = math.floor(tonumber(saved.world.day) or 1)
    local cash = (saved.resources and tonumber(saved.resources.cash)) or 0.0
    return true, string.format("%d年·第%d日 · 现金 %s", year, day, HUDTheme.FormatMoney(cash))
end

--- 刷新极简 HUD 顶栏与左上追踪卡
local function refreshHUD()
    if state_ == nil or minimalHud_ == nil then
        return
    end
    local hudSum = GameState.GetHudSummary(state_)
    local tracked = QuestManager.GetTrackedQuest(state_)
    local trackedView = nil
    local timedView = nil

    if tracked ~= nil then
        local dist = nil
        if tracked.target_pos ~= nil and player_ ~= nil then
            local p = player_:GetPosition()
            local dx = (tracked.target_pos.x or 0.0) - p.x
            local dz = (tracked.target_pos.z or 0.0) - p.z
            dist = math.sqrt(dx * dx + dz * dz)
        end
        local tag = "[主线]"
        if tracked.type == "dynamic" then
            tag = "[限时]"
        elseif tracked.type == "side" then
            tag = "[支线]"
        elseif tracked.type == "upgrade" then
            tag = "[建造]"
        elseif tracked.type == "regret" then
            tag = "[心愿]"
        end
        trackedView = {
            title = tracked.title,
            hint = tracked.short_hint,
            progressText = tracked.progress_text,
            tag = tag,
            distance = dist,
            readyEra = (tracked.objective_type == "move" and tracked.target_id == "LM_A5_monument") or (tracked.quest_id == "MQ_10"),
        }
        if type(tracked.time_left) == "number" and tracked.time_left > 0.0 then
            timedView = {
                title = tracked.title,
                remaining = tracked.time_left,
                total = tracked.time_limit or 90.0,
            }
        end
    end

    -- 若另有限时动态委托进行中，也挂在追踪卡底部
    if timedView == nil and state_.quests and state_.quests.active_dynamic_id then
        local dyn = QuestManager.GetProgress(state_, state_.quests.active_dynamic_id)
        if dyn ~= nil and dyn.state == "ACTIVE" and type(dyn.time_left) == "number" and dyn.time_left > 0.0 then
            timedView = {
                title = dyn.title,
                remaining = dyn.time_left,
                total = dyn.time_limit or 90.0,
            }
        end
    end

    local runwayDays = nil
    if hudSum.office_rented and type(hudSum.runway_days) == "number" and hudSum.runway_days < 90.0 then
        runwayDays = hudSum.runway_days
    end

    local camMode = player_ ~= nil and player_:GetCameraMode() or "explore"
    local su = state_.startup
    local db = state_.debt_and_buffs
    local officeRented = (state_.buildings ~= nil and state_.buildings.office_rented == true)
    local canPitchVc = (StartupService.CanPitchTermSheet(state_) == true)
    local canPivotOpc = ((state_.year or 2015) >= 2023) and (StartupService.CanPivotToOPC(state_) == true)
    local eraKpiText = nil
    if officeRented and type(StartupService.GetVcKpiSummary) == "function" then
        local ks = StartupService.GetVcKpiSummary(state_)
        if type(ks) == "string" and ks ~= "" then
            eraKpiText = ks
        elseif type(ks) == "table" and type(ks.text) == "string" and ks.text ~= "" then
            eraKpiText = ks.text
        end
    end
    local hasBlueprintUnlock = (BlueprintTreeService ~= nil
        and type(BlueprintTreeService.HasAvailableUnlock) == "function"
        and BlueprintTreeService.HasAvailableUnlock(state_) == true)
    local phoneUnread = math.floor(tonumber(state_.phone_unread) or 0)
    if InteractiveNarratives ~= nil and type(InteractiveNarratives.CountUnreadFeeds) == "function" then
        local calcUnread = InteractiveNarratives.CountUnreadFeeds(state_)
        if calcUnread > phoneUnread then
            phoneUnread = calcUnread
            state_.phone_unread = phoneUnread
        end
    end
    local unlockedDistrictCount = 0
    if type(state_.world) == "table" and type(state_.world.unlocked_districts) == "table" then
        local ud = state_.world.unlocked_districts
        if ud.west == true then unlockedDistrictCount = unlockedDistrictCount + 1 end
        if ud.east == true then unlockedDistrictCount = unlockedDistrictCount + 1 end
        if ud.north == true then unlockedDistrictCount = unlockedDistrictCount + 1 end
    end
    minimalHud_:Refresh({
        eraYear = hudSum.year,
        day = hudSum.day,
        hour = hudSum.hour,
        phaseLabel = hudSum.phase_label,
        weather = hudSum.weather,
        weatherLabel = hudSum.weather_label,
        cash = hudSum.cash,
        reputation = hudSum.reputation,
        stamina = hudSum.stamina,
        staminaMax = hudSum.stamina_max or 100,
        zoneName = hudSum.zone_name,
        cameraModeLabel = CAMERA_MODE_LABELS[camMode] or "逛街",
        runwayDays = runwayDays,
        officeRented = officeRented,
        canPitchVc = canPitchVc,
        canPivotOpc = canPivotOpc,
        bankruptSealed = (su ~= nil and su.bankrupt_sealed == true),
        personalDebt = (db ~= nil and db.personal_debt or 0.0),
        trackedQuest = trackedView,
        eraKpiText = eraKpiText,
        hasBlueprintUnlock = hasBlueprintUnlock,
        phoneUnreadCount = phoneUnread,
        unlockedDistrictCount = unlockedDistrictCount,
        timedCommission = timedView,
    })
end

--- 将 state.stats.milestones（字典或数组）按 year / day 排序转为数组供小票展示
---@param rawMilestones table|nil
---@return table[]
local function buildSortedMilestones(rawMilestones)
    ---@type table[]
    local list = {}
    if type(rawMilestones) ~= "table" then
        return list
    end
    if #rawMilestones > 0 then
        for i = 1, #rawMilestones do
            local m = rawMilestones[i]
            if type(m) == "table" then
                table.insert(list, m)
            elseif type(m) == "string" and m ~= "" then
                table.insert(list, { id = "ms_" .. tostring(i), label = m, year = 2015, day = 1 })
            end
        end
    else
        for k, v in pairs(rawMilestones) do
            if type(v) == "table" then
                table.insert(list, v)
            elseif type(v) == "string" and v ~= "" then
                table.insert(list, { id = tostring(k), label = v, year = 2015, day = 1 })
            end
        end
    end
    table.sort(list, function(a, b)
        local ya = tonumber(a.year) or 0
        local yb = tonumber(b.year) or 0
        if ya ~= yb then
            return ya < yb
        end
        local da = tonumber(a.day) or 0
        local db = tonumber(b.day) or 0
        if da ~= db then
            return da < db
        end
        return tostring(a.id or a.label or "") < tostring(b.id or b.label or "")
    end)
    return list
end

local openEndingReceipt
local openEraChoice

--- 统一管理 4 秒跨年运镜的输入/HUD 严锁，杜绝运镜期移动与弹窗竞态
---@param active boolean
local function setEraFlyoverLock(active)
    local want = active == true
    if want == eraFlyoverLock_ then
        return
    end
    eraFlyoverLock_ = want
    if want then
        if contextModal_ ~= nil then
            contextModal_:ClearQueue()
            if contextModal_:IsOpen() then
                contextModal_:Close(false)
            end
        end
        if narrativeModal_ ~= nil and narrativeModal_:IsOpen() then
            narrativeModal_:Close(false)
        end
        if endingModal_ ~= nil and endingModal_:IsOpen() then
            endingModal_:Hide()
        end
        if minimalHud_ ~= nil then
            minimalHud_:SetContextAction(nil)
            minimalHud_:SetVisible(false)
        end
        if inputBridge_ ~= nil then
            inputBridge_:SetModalOpen(true)
        end
    else
        if minimalHud_ ~= nil and not (quickStart_ ~= nil and quickStart_:IsOpen()) then
            minimalHud_:SetContextAction(nil)
            minimalHud_:SetVisible(true)
        end
        local anyModal = (quickStart_ ~= nil and quickStart_:IsOpen())
            or (contextModal_ ~= nil and contextModal_:IsOpen())
            or (narrativeModal_ ~= nil and narrativeModal_:IsOpen())
            or (endingModal_ ~= nil and endingModal_:IsOpen())
        if inputBridge_ ~= nil and not anyModal then
            inputBridge_:SetModalOpen(false)
        end
    end
end

--- 将一份 GameState 全量同步到 3D 世界、NPC、玩法控制器与 HUD
---@param newState table
---@param syncPlayerPos? boolean
local function bindGameState(newState, syncPlayerPos)
    state_ = newState
    eraFlyoverLock_ = false
    worldOverlay_:ClearAll()

    -- 重新创建玩法控制器绑定新 state（同时复用已建好的 3D 世界对象；彻底复位交互系统状态防跨档残留）
    interaction_:ResetRuntimeState()
    npcs_:ClearCustomers()
    npcs_:SetSuNianRainRescue(false)

    local commonUi = {
        setMarker = function(key, opts)
            worldOverlay_:SetMarker(key, opts)
        end,
        removeMarker = function(key)
            worldOverlay_:RemoveMarker(key)
        end,
        setBubble = function(key, opts)
            worldOverlay_:SetBubble(key, opts)
        end,
        removeBubble = function(key)
            worldOverlay_:RemoveBubble(key)
        end,
        spawnFloatText = function(pos, text, tone, dur, staticHold, yOffset)
            worldOverlay_:SpawnFloatText(pos, text, tone, dur, staticHold, yOffset)
        end,
        showNotice = function(text, dur)
            minimalHud_:ShowNotice(text, dur)
        end,
        openSupplyPicker = function(packs, cash, weather, onPick)
            local canRescue = (state_ ~= nil and StallService.CanUseRescueSupply(state_) == true)
            contextModal_:ShowSupplyPicker(packs, cash, weather, onPick, nil, {
                canRescue = canRescue,
                onClaimRescue = function()
                    if stallGameplay_ ~= nil then
                        stallGameplay_:ClaimRescueSupplyNow()
                        refreshHUD()
                    elseif state_ ~= nil then
                        local ok, msg = StallService.ClaimRescueSupply(state_)
                        minimalHud_:ShowNotice(msg or (ok and "已领取老周赊账救济包！" or "暂不可领取救济包"), 2.8)
                        refreshHUD()
                    end
                end,
            })
        end,
        openDaySettlement = function(summary, onConfirm)
            local personalDelta = summary.personal_cash_delta or summary.total_gained or summary.totalNetGain or 0
            local noteStr = summary.note
            if summary.graduation_unseal and summary.graduation_unseal > 0 then
                noteStr = "毕业启动积蓄已解封！个人可用现金达 " .. HUDTheme.FormatMoneyExact(state_.resources.cash)
            end
            contextModal_:ShowDaySettlement({
                eraYear = summary.year or state_.year,
                day = summary.day or state_.world.day,
                onsiteRevenue = summary.onsite_revenue,
                onsiteCogs = summary.onsite_cogs,
                liveProfit = summary.onsite_net or summary.liveProfit or 0,
                settlementMult = summary.era_mult or summary.settlementMult or 1.0,
                helperBonus = summary.helper_bonus or 0,
                personalCashDelta = personalDelta,
                totalNetGain = personalDelta,
                cashAfter = summary.cash_after or state_.resources.cash,
                officeRented = summary.office_rented == true or (state_.buildings ~= nil and state_.buildings.office_rented == true),
                companyCashDelta = summary.company_cash_delta or summary.office_net,
                companyCashAfter = summary.company_cash_after or (state_.startup ~= nil and state_.startup.company_cash or nil),
                note = noteStr,
            }, function()
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                if type(onConfirm) == "function" then
                    onConfirm()
                end
            end)
        end,
        onEraFlyoverChanged = function(active)
            setEraFlyoverLock(active == true)
        end,
        showEraBanner = function(eraInfo, onContinue)
            setEraFlyoverLock(false)
            minimalHud_:SetContextAction(nil)
            local toYear = math.floor(tonumber(eraInfo.to_year or eraInfo.eraYear or state_.year) or 2018)
            if state_ ~= nil then
                syncWorldDistrictsAndEra(state_, true)
                if InteractiveNarratives ~= nil and type(InteractiveNarratives.CountUnreadFeeds) == "function" then
                    state_.phone_unread = InteractiveNarratives.CountUnreadFeeds(state_)
                end
            end
            contextModal_:ShowEraBanner({
                eraYear = toYear,
                headline = eraInfo.screen_title or eraInfo.headline or "2018 · 30秒上热门 · 彩车满街",
                subtitle = eraInfo.subtitle or eraInfo.headline or "2015 里程碑已刻入南门纪念碑 · 探店博主阿柒携补光灯登场！",
            }, function()
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                if type(onContinue) == "function" then
                    onContinue()
                end
            end)
            -- M5：若跨年产生年度经营报告，走弹窗队列在时代横幅之后弹出（不顶掉横幅回调）
            local annualReport = eraInfo.annual_report
            if annualReport == nil and state_ ~= nil and type(state_.annual_reports) == "table" and #state_.annual_reports > 0 then
                local lastRep = state_.annual_reports[#state_.annual_reports]
                if type(lastRep) == "table" and math.floor(tonumber(lastRep.to_year) or 0) == toYear and not lastRep._ui_shown then
                    annualReport = lastRep
                end
            end
            if type(annualReport) == "table" and not annualReport._ui_shown then
                annualReport._ui_shown = true
                contextModal_:ShowAnnualReport(annualReport, function(opt)
                    if state_ ~= nil and opt ~= nil and type(EraChoiceService.ApplyAnnualSmallChoice) == "function" then
                        local okCh, msgCh = EraChoiceService.ApplyAnnualSmallChoice(state_, toYear, opt.id)
                        if minimalHud_ ~= nil and type(msgCh) == "string" and msgCh ~= "" then
                            minimalHud_:ShowNotice(msgCh, 3.2)
                        end
                        if okCh then
                            refreshHUD()
                            SaveManager.SaveRun(state_, 1)
                        end
                    end
                end, function()
                    refreshHUD()
                end)
            end
        end,
        onChapter1WrapUp = function(info)
            local payload = type(info) == "table" and info or {}
            contextModal_:ShowChapter1WrapUp({
                eraYear = payload.eraYear or (state_ and state_.year) or 2018,
                title = payload.title,
                subtitle = payload.subtitle,
                cash = state_ and state_.resources and state_.resources.cash or 0.0,
                reputation = state_ and state_.resources and state_.resources.reputation or 0,
            }, {
                onOpenReceipt = function()
                    if type(openEndingReceipt) == "function" then
                        openEndingReceipt()
                    end
                end,
                onContinueExplore = function()
                    refreshHUD()
                end,
            })
        end,
        onStateChanged = function()
            if not syncingState_ then
                syncingState_ = true
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                if state_ ~= nil then
                    syncWorldDistrictsAndEra(state_, true)
                end
                syncingState_ = false
            end
            refreshHUD()
        end,
        openStartupDashboard = function()
            openStartupDashboard()
        end,
        openTermSheetModal = function()
            openTermSheetModal()
        end,
        openBankruptcyModal = function()
            openBankruptcyModal()
        end,
        openEraChoice = function(eraKey, cfg, onChosen)
            openEraChoice(eraKey, cfg, onChosen)
        end,
        showDialogueModal = function(spec, onPick, onClose)
            if contextModal_ ~= nil then
                contextModal_:ShowDialogueModal(spec, onPick, onClose)
            end
        end,
        onFinale2035 = function()
            if type(openEndingReceipt) == "function" then
                openEndingReceipt({ isFinale2035 = true, markFinished = true })
            end
        end,
    }

    stallGameplay_ = StallGameplay3D.Create({
        state = state_,
        street = street_,
        atmosphere = atmosphere_,
        player = player_,
        npcs = npcs_,
        vfx = vfx_,
        guide = guide_,
        interaction = interaction_,
        ui = commonUi,
    })

    startupGameplay_ = StartupGameplay3D.Create({
        state = state_,
        street = street_,
        atmosphere = atmosphere_,
        player = player_,
        npcs = npcs_,
        vfx = vfx_,
        guide = guide_,
        interaction = interaction_,
        ui = commonUi,
    })

    -- 同步 3D 街区外观、外扩区围挡/边界、光照与 NPC（严格复位所有跨局状态，杜绝旧局残留）
    local eraYear = (state_.world and state_.world.era_year) or state_.year or 2015
    street_:SyncFromState(state_)
    syncWorldDistrictsAndEra(state_, false)
    registerOuterDistrictInteractions()
    atmosphere_:SetTimeOfDay(state_.world.hour)
    atmosphere_:SetWeather(state_.world.weather)
    atmosphere_:SetEraLightTint(eraYear)
    atmosphere_:SetStallBoost(state_.buildings.stall_level)
    atmosphere_:SetOfficeAlert(state_.startup and state_.startup.runway_alert == true)
    npcs_:SetEra(eraYear)
    npcs_:SetParttimeHelperActive(state_.buildings.has_parttime_helper == true)
    npcs_:SetZhouZijieAtOffice(state_.buildings.office_rented == true)
    npcs_:SetLaoZhouAtTeaCorner(QuestManager.IsCompleted(state_, "MQ_02"))
    npcs_:SetChenXiaomanHired(QuestManager.IsCompleted(state_, "SQ_04"))
    vfx_:SetGrillSmokeActive(state_.buildings.stall_level >= 1)
    vfx_:SetRainActive(state_.world.weather == "rain")

    if syncPlayerPos ~= false and state_.world and state_.world.pos then
        local wp = state_.world.pos
        local sp = WorldLayout.PLAYER_SPAWN or { x = 0.0, z = -17.5, yaw = 0.0 }
        player_:Teleport(wp.x or sp.x or 0.0, wp.z or sp.z or -17.5, state_.world.yaw or sp.yaw or 0.0)
        player_:SetCarryingBox(state_.world.carrying_box == true)
    end

    stallGameplay_:SyncFromState()
    startupGameplay_:SyncFromState()
    npcs_:RefreshVisibility(player_:GetPosition())
    startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
    refreshHUD()
end

-- ============================================================================
-- 3. 浮层与快捷操作回调
-- ============================================================================

---@param opts? { isFinale2035?: boolean, markFinished?: boolean, skipMeta?: boolean }
openEndingReceipt = function(opts)
    if state_ == nil then
        return
    end
    local cfg = opts or {}
    local isFinale = (cfg.isFinale2035 == true) or ((tonumber(state_.year) or 2015) >= 2035)
    local skipMeta = (cfg.skipMeta == true) or (cfg.markFinished ~= true)
    local eval = EndingEvaluator.Evaluate(state_, {
        skip_save_meta = skipMeta,
        skipMeta = skipMeta,
        mark_finished = (cfg.markFinished == true),
    })
    local sortedMilestones = buildSortedMilestones(state_.stats and state_.stats.milestones)
    endingModal_:Show({
        evaluation = eval,
        isFinale2035 = isFinale,
        stateSummary = {
            eraYear = state_.year,
            netWorth = eval.net_worth,
            cash = state_.resources.cash,
            milestones = sortedMilestones,
        },
        onContinueExplore = function()
            refreshHUD()
        end,
        onRequestRestart = function(proceed)
            contextModal_:ShowConfirmDialog({
                tag = "[重开确认]",
                tagTone = "amber",
                title = isFinale and "开启 2015 新周目？" or "重回 2015 开新局？",
                message = "将离开当前 3D 街区并返回 2015 毕业广场建档界面。确定要重回 2015 吗？",
                confirmText = isFinale and "确认开启新周目" or "确认重回 2015",
                cancelText = "留在当前街区",
                confirmVariant = "danger",
                preserveModalLockOnCancel = true,
                onConfirm = proceed,
            })
        end,
        onRestart = function()
            testPresetFreeze_ = false
            setEraFlyoverLock(false)
            local hasSave, saveSum = inspectSavedRun()
            minimalHud_:SetVisible(false)
            player_:SetCustomCameraShot(Vector3(7.5, 4.4, -12.0), Vector3(-2.8, 2.0, -24.8), 48.0)
            quickStart_:Show(buildRegretOptions(), hasSave, saveSum, buildMetaSummaryText(), buildQuickStartExtra())
        end,
    })
end

---@param opts? { force?: boolean }
---@return boolean
local function doFinishDay(opts)
    if state_ == nil then
        return false
    end
    local cfg = opts or {}
    if cfg.force ~= true then
        local canFinish, reason = TimeCycleManager.CanFinishDay(state_)
        if not canFinish then
            minimalHud_:ShowNotice(reason or "刚开张不久，多经营一会儿再日结吧！", 2.8)
            return false
        end
    end
    local report = TimeCycleManager.FinishDay(state_)
    atmosphere_:SetTimeOfDay(state_.world.hour)
    atmosphere_:SetWeather(state_.world.weather)
    atmosphere_:SetOfficeAlert(state_.startup ~= nil and state_.startup.runway_alert == true and not state_.startup.bankrupt_sealed)
    street_:SetOfficeBankruptSeal(state_.startup ~= nil and state_.startup.bankrupt_sealed == true)
    vfx_:SetRainActive(false)
    if report.debt_just_cleared then
        QuestManager.Notify(state_, "earn", "resilience_milestone", 1)
    end
    if startupGameplay_ ~= nil then
        startupGameplay_:SyncFromState()
    end
    syncWorldDistrictsAndEra(state_, true)
    refreshHUD()
    SaveManager.SaveRun(state_, 1)

    local noteText = nil
    if report.bankrupt_triggered then
        noteText = "公司现金归零触发查封！已激活【降维打击】Buff 回夜市摆摊翻身！"
    elseif type(report.vc_kpi_result) == "table" and type(report.vc_kpi_result.message) == "string" and report.vc_kpi_result.message ~= "" then
        noteText = report.vc_kpi_result.message
    elseif type(report.life_note) == "string" and report.life_note ~= "" then
        noteText = report.life_note
    elseif report.debt_just_cleared then
        noteText = "恭喜！夜市日结已还清最后一笔创业债，可回孵化楼撕封条重启！"
    elseif report.debt_repaid and report.debt_repaid > 0 then
        noteText = string.format("夜市净利 40%% 自动还债 -%s（剩余负债 %s）",
            HUDTheme.FormatMoneyExact(report.debt_repaid),
            HUDTheme.FormatMoneyExact(state_.debt_and_buffs.personal_debt))
    elseif report.graduation_unseal and report.graduation_unseal > 0 then
        noteText = "首夜毕业启动积蓄已解封！个人可用现金跃升至 " .. HUDTheme.FormatMoneyExact(state_.resources.cash)
    end
    local personalDelta = report.personal_cash_delta or report.total_gained or 0
    contextModal_:ShowDaySettlement({
        eraYear = report.year,
        day = report.day,
        onsiteRevenue = report.onsite_revenue,
        onsiteCogs = report.onsite_cogs,
        liveProfit = report.onsite_net,
        settlementMult = report.era_mult,
        helperBonus = report.helper_bonus or 0,
        personalCashDelta = personalDelta,
        totalNetGain = personalDelta,
        cashAfter = report.cash_after,
        officeRented = report.office_rented == true or (state_.buildings ~= nil and state_.buildings.office_rented == true),
        companyCashDelta = report.company_cash_delta or report.office_net,
        companyCashAfter = report.company_cash_after or (state_.startup ~= nil and state_.startup.company_cash or nil),
        note = noteText,
        autoCloseSeconds = 0,
    }, function()
        refreshHUD()
    end)
    return true
end

local function openQuestLog()
    if state_ == nil then
        return
    end
    if contextModal_:IsOpen() and contextModal_:GetMode() == "quest_log" then
        contextModal_:Close(true)
        return
    end

    local logData = QuestManager.GetQuestLog(state_)
    local tracked = QuestManager.GetTrackedQuest(state_)
    local trackedId = tracked and tracked.quest_id or nil

    ---@type QuestLogItem[]
    local flat = {}
    local groups = { logData.main, logData.dynamic, logData.side, logData.regret }
    for _, grp in ipairs(groups) do
        if type(grp) == "table" then
            for _, q in ipairs(grp) do
                table.insert(flat, {
                    quest_id = q.quest_id,
                    type = q.type,
                    title = q.title,
                    short_hint = q.short_hint,
                    state = q.state,
                    progressText = q.progress_text,
                    tracked = (q.quest_id == trackedId),
                })
            end
        end
    end

    contextModal_:ShowQuestLog(flat, function(questId)
        QuestManager.SetTrackedQuest(state_, questId)
        interaction_:ClearTempNavTarget()
        startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
        refreshHUD()
    end)
end

local function openStallMenu()
    if state_ == nil then
        return
    end
    local sv = StallService.GetView(state_)
    local mq04Gate = QuestManager.IsActive(state_, "MQ_04") or QuestManager.IsCompleted(state_, "MQ_03")
    local mq07Gate = QuestManager.IsCompleted(state_, "MQ_06")
        or QuestManager.IsActive(state_, "MQ_07")
        or QuestManager.IsCompleted(state_, "MQ_07")
    local canRescue = StallService.CanUseRescueSupply(state_) == true
    local _, _, lv2Cost = StallService.CanUpgradeStall(state_, 2)
    local canUpgradeLv3, _, lv3Cost = StallService.CanUpgradeStall(state_, 3)
    local canUpgradeLv4, _, lv4Cost = StallService.CanUpgradeStall(state_, 4)
    local hireCost = sv.next_helper_cost or sv.hire_cost or 1200
    local helperCount = math.floor(tonumber(sv.helper_count) or (sv.has_parttime_helper and 1 or 0))
    local maxHelpers = math.floor(tonumber(sv.max_helpers) or (sv.stall_level >= 3 and 2 or (sv.stall_level >= 2 and 1 or 0)))

    local trafficStatusText = nil
    if (tonumber(sv.stall_level) or 0) >= 1 then
        local intervalStr = ""
        if type(StallGameplay3D.CalcSpawnInterval) == "function" then
            local okIv, iv = pcall(StallGameplay3D.CalcSpawnInterval, state_)
            if okIv and type(iv) == "number" and iv > 0 then
                intervalStr = string.format("约 %.1f秒/位", iv)
            end
        end
        local wTag = (state_.world and state_.world.weather == "rain")
            and ((state_.buildings and state_.buildings.rain_awning_up) and "阵雨已撑棚" or "阵雨无棚减速")
            or ((state_.world and (tonumber(state_.world.hour) or 18) >= 18.0 and (tonumber(state_.world.hour) or 18) <= 22.5) and "夜市黄金档" or "平稳客流")
        if intervalStr ~= "" then
            trafficStatusText = string.format("客流效率：%s · %s（熟客 %d）", intervalStr, wTag, math.floor(tonumber(sv.regulars) or 0))
        else
            trafficStatusText = string.format("客流状态：%s（熟客 %d）", wTag, math.floor(tonumber(sv.regulars) or 0))
        end
    end

    contextModal_:ShowStallMenu({
        level = sv.stall_level,
        stock = sv.stock,
        cash = state_.resources.cash,
        blueprint = state_.resources.blueprint,
        supplyPacks = sv.supply_packs,
        skus = sv.skus,
        canRescueSupply = canRescue,
        canBuildLv1 = (sv.stall_level == 0) and mq04Gate,
        canUpgradeLv2 = sv.can_upgrade and (sv.stall_level == 1) and mq07Gate,
        canUpgradeLv3 = (sv.stall_level == 2) and (canUpgradeLv3 == true),
        canUpgradeLv4 = (sv.stall_level == 3) and (canUpgradeLv4 == true),
        lv2CostText = sv.next_upgrade_cost_text or HUDTheme.FormatMoneyExact(lv2Cost or sv.upgrade_cost or 4500),
        lv3CostText = GameState.FormatMoney(lv3Cost or 18000),
        lv4CostText = GameState.FormatMoney(lv4Cost or 80000),
        helperCount = helperCount,
        maxHelpers = maxHelpers,
        hireHelperCostText = sv.next_helper_cost_text or HUDTheme.FormatMoneyExact(hireCost),
        trafficStatusText = trafficStatusText,
        canHireHelper = sv.can_hire_helper and mq07Gate,
        hasStartupOffice = (state_.buildings.office_rented == true),
        bankruptSealed = (state_.startup ~= nil and state_.startup.bankrupt_sealed == true),
    }, {
        onBuySupply = function(packId)
            if stallGameplay_ ~= nil then
                stallGameplay_:PurchaseSupply(packId)
                refreshHUD()
            end
        end,
        onClaimRescue = function()
            if stallGameplay_ ~= nil then
                stallGameplay_:ClaimRescueSupplyNow()
                refreshHUD()
            elseif state_ ~= nil then
                local ok, msg = StallService.ClaimRescueSupply(state_)
                minimalHud_:ShowNotice(msg or (ok and "已领取老周赊账救济包！" or "暂不可领取救济包"), 2.8)
                refreshHUD()
            end
        end,
        onUnlockSku = function(skuId)
            local ok, msg = StallService.UnlockSku(state_, skuId)
            minimalHud_:ShowNotice(msg or (ok and "已解锁烤冷面新配方！" or "蓝图点数不足"), 2.5)
            refreshHUD()
        end,
        onBuildLv1 = function()
            if stallGameplay_ ~= nil then
                stallGameplay_:BuildLv1StallNow()
                refreshHUD()
            end
        end,
        onUpgradeLv2 = function()
            if stallGameplay_ ~= nil then
                stallGameplay_:UpgradeStallNow(2)
                refreshHUD()
            end
        end,
        onUpgradeLv3 = function()
            if stallGameplay_ ~= nil then
                stallGameplay_:UpgradeStallNow(3)
                refreshHUD()
            end
        end,
        onUpgradeLv4 = function()
            if stallGameplay_ ~= nil then
                stallGameplay_:UpgradeStallNow(4)
                refreshHUD()
            end
        end,
        onOpenStartup = function()
            openStartupMenuRouter()
        end,
        onHireHelper = function()
            if stallGameplay_ ~= nil then
                stallGameplay_:HireHelperNow()
                refreshHUD()
            end
        end,
        onOpenSummary = function()
            openEndingReceipt()
        end,
    })
end

buildQuickStartExtra = function()
    local dailySeed = nil
    local canNgPlus = false
    if MetaProgressService ~= nil then
        if type(MetaProgressService.GetDailySeed) == "function" then
            local okS, sd = pcall(MetaProgressService.GetDailySeed)
            if okS and type(sd) == "table" then
                dailySeed = sd
            end
        end
        if type(MetaProgressService.GetGalleryData) == "function" then
            local okG, gd = pcall(MetaProgressService.GetGalleryData)
            if okG and type(gd) == "table" then
                if (tonumber(gd.total_runs) or 0) >= 1 then
                    canNgPlus = true
                end
                if type(gd.shop) == "table" then
                    for _, it in ipairs(gd.shop) do
                        if it.purchased == true and (it.id == "meta_ng_plus" or string.find(tostring(it.id or ""), "ng_plus", 1, true) ~= nil) then
                            canNgPlus = true
                        end
                    end
                end
            end
        end
    end
    return {
        dailySeed = dailySeed,
        canNgPlus = canNgPlus,
        ngPlusEnabled = ngPlusEnabled_ and canNgPlus,
    }
end

local function applyGameSettings(s)
    if type(s) ~= "table" then
        return
    end
    settings_.master_volume = math.max(0.0, math.min(1.0, tonumber(s.master_volume) or 0.8))
    settings_.camera_sensitivity = math.max(0.3, math.min(2.5, tonumber(s.camera_sensitivity) or 1.0))
    settings_.invert_y = (s.invert_y == true)
    pcall(function()
        if audio ~= nil and type(audio.SetMasterGain) == "function" then
            audio:SetMasterGain("Master", settings_.master_volume)
        end
    end)
    if type(SaveManager.SaveSettings) == "function" then
        pcall(SaveManager.SaveSettings, settings_)
    end
end

openSettingsModal = function()
    if contextModal_ == nil then
        return
    end
    if contextModal_:IsOpen() and contextModal_:GetMode() == "settings" then
        contextModal_:Close(true)
        return
    end
    contextModal_:ShowSettingsModal(settings_, function(updated)
        applyGameSettings(updated)
    end, function()
        if minimalHud_ ~= nil then
            minimalHud_:ShowNotice("游戏偏好设置已保存。", 2.0, { category = "settings" })
        end
    end)
end

buildMetaSummaryText = function()
    if MetaProgressService == nil or type(MetaProgressService.GetGalleryData) ~= "function" then
        return ""
    end
    local ok, data = pcall(MetaProgressService.GetGalleryData)
    if not ok or type(data) ~= "table" then
        return ""
    end
    local shards = math.floor(tonumber(data.shards) or 0)
    local activeCnt = 0
    if type(data.shop) == "table" then
        for _, it in ipairs(data.shop) do
            if it.purchased == true then
                activeCnt = activeCnt + 1
            end
        end
    end
    if shards == 0 and activeCnt == 0 and (tonumber(data.total_runs) or 0) == 0 then
        return "记忆碎片 0 · 通关 2035 可解锁周目继承与结局图鉴"
    end
    return string.format("记忆碎片 %d · 已激活 %d 项继承加成", shards, activeCnt)
end

openMetaGallery = function(initialTab, preserveLock)
    if MetaProgressService == nil or type(MetaProgressService.GetGalleryData) ~= "function" then
        if minimalHud_ ~= nil then
            minimalHud_:ShowNotice("记忆图鉴服务暂未就绪。", 2.2)
        end
        return
    end
    local ok, data = pcall(MetaProgressService.GetGalleryData)
    if not ok or type(data) ~= "table" then
        return
    end
    data.initialTab = initialTab or "shop"
    data.preserveModalLockOnClose = (preserveLock == true)
    contextModal_:ShowMetaGalleryModal(data, {
        onPurchaseUpgrade = function(upgradeId)
            if type(MetaProgressService.PurchaseUpgrade) ~= "function" then
                return
            end
            local okBuy, msgBuy = MetaProgressService.PurchaseUpgrade(upgradeId)
            if minimalHud_ ~= nil and type(msgBuy) == "string" and msgBuy ~= "" then
                minimalHud_:ShowNotice(msgBuy, 2.8)
            end
            if okBuy then
                if quickStart_ ~= nil and quickStart_:IsOpen() then
                    local hasS, sumS = inspectSavedRun()
                    quickStart_:Show(buildRegretOptions(), hasS, sumS, buildMetaSummaryText())
                end
                contextModal_:Close(false)
                openMetaGallery("shop", preserveLock)
            end
        end,
    })
end

local function openLifePanel(initialTab)
    if state_ == nil then
        return
    end
    if initialTab == nil and contextModal_:IsOpen() and contextModal_:GetMode() == "life_panel" then
        contextModal_:Close(true)
        return
    end
    local r = state_.resources or {}
    local su = state_.startup or {}
    local w = state_.world or {}
    local fam = state_.family_state or {}
    local closeNpcs = 0
    if type(fam.npcs) == "table" then
        for _, npc in pairs(fam.npcs) do
            if type(npc) == "table" and (tonumber(npc.relation) or 0) >= 60 then
                closeNpcs = closeNpcs + 1
            end
        end
    end
    local regretInfo = nil
    local logData = QuestManager.GetQuestLog(state_)
    if type(logData) == "table" and type(logData.regret) == "table" and #logData.regret > 0 then
        local rq = logData.regret[1]
        regretInfo = {
            title = rq.title,
            hint = rq.short_hint,
            progressText = (rq.state == "COMPLETED") and "已弥补" or (rq.progress_text or "进行中"),
        }
    end
    local regretProgress = nil
    if type(QuestManager.GetRegretProgress) == "function" then
        local okRp, rp = pcall(QuestManager.GetRegretProgress, state_)
        if okRp and type(rp) == "table" then
            regretProgress = rp
        end
    end
    local dailyQuests = {}
    if type(QuestManager.GetDailyQuests) == "function" then
        local okDq, dq = pcall(QuestManager.GetDailyQuests, state_)
        if okDq and type(dq) == "table" then
            dailyQuests = dq
        end
    end
    local blueprintNodes = {}
    if BlueprintTreeService ~= nil and type(BlueprintTreeService.GetNodes) == "function" then
        local okBn, bn = pcall(BlueprintTreeService.GetNodes, state_)
        if okBn and type(bn) == "table" then
            blueprintNodes = bn
        end
    end
    local housingOptions = {}
    local ownedHousesCount = 0
    if LifeDimensionService ~= nil and type(LifeDimensionService.GetHousingOptions) == "function" then
        local okH, hs = pcall(LifeDimensionService.GetHousingOptions, state_)
        if okH and type(hs) == "table" then
            housingOptions = hs
            for _, h in ipairs(hs) do
                if h.owned == true then
                    ownedHousesCount = ownedHousesCount + 1
                end
            end
        end
    end
    local npcPerks = {}
    if LifeDimensionService ~= nil and type(LifeDimensionService.GetNpcPerks) == "function" then
        local okP, ps = pcall(LifeDimensionService.GetNpcPerks, state_)
        if okP and type(ps) == "table" then
            npcPerks = ps
        end
    end
    local npcRelationQuests = {}
    if type(QuestManager.GetNpcRelationQuests) == "function" then
        local okRq, rqs = pcall(QuestManager.GetNpcRelationQuests, state_)
        if okRq and type(rqs) == "table" then
            npcRelationQuests = rqs
        end
    end
    local msCount = 0
    if state_.stats and type(state_.stats.milestones) == "table" then
        for _ in pairs(state_.stats.milestones) do
            msCount = msCount + 1
        end
    end
    local ecCount = 0
    if state_.stats and type(state_.stats.era_choices) == "table" then
        for _ in pairs(state_.stats.era_choices) do
            ecCount = ecCount + 1
        end
    end
    local eraKpiText = nil
    if state_.buildings and state_.buildings.office_rented and type(StartupService.GetVcKpiSummary) == "function" then
        local ks = StartupService.GetVcKpiSummary(state_)
        if type(ks) == "string" and ks ~= "" then
            eraKpiText = ks
        elseif type(ks) == "table" and type(ks.text) == "string" and ks.text ~= "" then
            eraKpiText = ks.text
        end
    end
    contextModal_:ShowLifePanel({
        initialTab = initialTab or "overview",
        eraYear = state_.year or 2015,
        day = w.day or 1,
        cash = r.cash or 0.0,
        companyCash = su.company_cash or 0.0,
        reputation = r.reputation or 0,
        blueprint = r.blueprint or 0,
        health = r.health or 85,
        mood = r.mood or 75,
        stamina = r.stamina or 100,
        familyRel = r.parents_rel or 65,
        closeNpcCount = closeNpcs,
        ownedHousesCount = ownedHousesCount,
        regret = regretInfo,
        regretProgress = regretProgress,
        blueprintNodes = blueprintNodes,
        dailyQuests = dailyQuests,
        housingOptions = housingOptions,
        npcPerks = npcPerks,
        npcRelationQuests = npcRelationQuests,
        annualReports = state_.annual_reports or {},
        eraBranches = state_.era_branches or {},
        milestoneCount = msCount,
        eraChoicesCount = ecCount,
        eraKpiText = eraKpiText,
    }, {
        onOpenReceipt = function()
            openEndingReceipt()
        end,
        onOpenMetaGallery = function()
            openMetaGallery("shop", false)
        end,
        onUnlockBlueprint = function(nodeId)
            if BlueprintTreeService == nil or type(BlueprintTreeService.Unlock) ~= "function" then
                return
            end
            local okU, msgU = BlueprintTreeService.Unlock(state_, nodeId)
            if minimalHud_ ~= nil and type(msgU) == "string" and msgU ~= "" then
                minimalHud_:ShowNotice(msgU, 2.8)
            end
            if okU then
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                contextModal_:Close(false)
                openLifePanel("blueprint")
            end
        end,
        onVisitParents = function()
            if LifeDimensionService == nil or type(LifeDimensionService.VisitParents) ~= "function" then
                return
            end
            local okV, msgV = LifeDimensionService.VisitParents(state_)
            if minimalHud_ ~= nil and type(msgV) == "string" and msgV ~= "" then
                minimalHud_:ShowNotice(msgV, 2.8)
            end
            if okV then
                QuestManager.Notify(state_, "life", "visit_parents", 1)
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                contextModal_:Close(false)
                openLifePanel("social")
            end
        end,
        onRestAndRecover = function()
            if LifeDimensionService == nil or type(LifeDimensionService.RestAndRecover) ~= "function" then
                return
            end
            local okR, msgR = LifeDimensionService.RestAndRecover(state_)
            if minimalHud_ ~= nil and type(msgR) == "string" and msgR ~= "" then
                minimalHud_:ShowNotice(msgR, 2.8)
            end
            if okR then
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                contextModal_:Close(false)
                openLifePanel("social")
            end
        end,
        onBuyHouse = function(houseId)
            if LifeDimensionService == nil or type(LifeDimensionService.BuyHouse) ~= "function" then
                return
            end
            local okB, msgB = LifeDimensionService.BuyHouse(state_, houseId)
            if minimalHud_ ~= nil and type(msgB) == "string" and msgB ~= "" then
                minimalHud_:ShowNotice(msgB, 3.0)
            end
            if okB then
                QuestManager.Notify(state_, "life", "buy_house", 1)
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                contextModal_:Close(false)
                openLifePanel("social")
            end
        end,
        onTriggerNpcPerk = function(npcId)
            if LifeDimensionService == nil or type(LifeDimensionService.TriggerNpcPerkAction) ~= "function" then
                return
            end
            local okP, msgP = LifeDimensionService.TriggerNpcPerkAction(state_, npcId)
            if minimalHud_ ~= nil and type(msgP) == "string" and msgP ~= "" then
                minimalHud_:ShowNotice(msgP, 3.0)
            end
            if okP then
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                contextModal_:Close(false)
                openLifePanel("social")
            end
        end,
    })
end

openBankruptcyModal = function()
    if state_ == nil then
        return
    end
    local view = StartupService.GetView(state_)
    contextModal_:ShowBankruptcyModal(view, {
        onRepayDebt = function(amt)
            if startupGameplay_ ~= nil then
                startupGameplay_:RepayDebtNow(amt)
                refreshHUD()
            end
        end,
        onReopenOffice = function()
            if startupGameplay_ ~= nil then
                startupGameplay_:ReopenOfficeNow()
                refreshHUD()
            end
        end,
    })
end

openTermSheetModal = function()
    if state_ == nil then
        return
    end
    local view = StartupService.GetView(state_)
    contextModal_:ShowTermSheetModal(view, {
        onAcceptSheet = function(sheetId)
            if startupGameplay_ ~= nil then
                startupGameplay_:AcceptTermSheetNow(sheetId)
                refreshHUD()
            end
        end,
        onRejectToBootstrap = function()
            if startupGameplay_ ~= nil then
                startupGameplay_:SwitchStartupModeNow("bootstrap")
                refreshHUD()
            end
        end,
    })
end

openStartupDashboard = function()
    if state_ == nil then
        return
    end
    local view = StartupService.GetView(state_)
    if type(StartupService.GetEmployeePanel) == "function" then
        local okEmp, empPanel = pcall(StartupService.GetEmployeePanel, state_)
        if okEmp and type(empPanel) == "table" then
            view.employee_panel = empPanel
        end
    end
    contextModal_:ShowStartupDashboard(view, {
        onSwitchMode = function(mode)
            if startupGameplay_ ~= nil then
                startupGameplay_:SwitchStartupModeNow(mode)
            end
            openStartupDashboard()
        end,
        onBuildSlot = function(idx)
            if startupGameplay_ ~= nil then
                startupGameplay_:BuildOfficeSlotNow(idx)
                refreshHUD()
            end
        end,
        onInjectCash = function(amt)
            if startupGameplay_ ~= nil then
                startupGameplay_:InjectCompanyCashNow(amt)
                refreshHUD()
            end
        end,
        onWithdrawDividend = function(amt)
            if startupGameplay_ ~= nil then
                startupGameplay_:WithdrawDividendNow(amt)
                refreshHUD()
            end
        end,
        onHireEmployee = function(empId)
            if type(StartupService.HireEmployee) == "function" then
                local okH, msgH = StartupService.HireEmployee(state_, empId)
                if minimalHud_ ~= nil and type(msgH) == "string" and msgH ~= "" then
                    minimalHud_:ShowNotice(msgH, 2.8)
                end
                if okH then
                    refreshHUD()
                    SaveManager.SaveRun(state_, 1)
                end
            end
            openStartupDashboard()
        end,
        onFireEmployee = function(empId)
            if type(StartupService.FireEmployee) == "function" then
                local okF, msgF = StartupService.FireEmployee(state_, empId)
                if minimalHud_ ~= nil and type(msgF) == "string" and msgF ~= "" then
                    minimalHud_:ShowNotice(msgF, 2.8)
                end
                if okF then
                    refreshHUD()
                    SaveManager.SaveRun(state_, 1)
                end
            end
            openStartupDashboard()
        end,
        onOpenTermSheet = function()
            openTermSheetModal()
        end,
        onTriggerBankruptcy = function()
            contextModal_:ShowConfirmDialog({
                tag = "[危险操作]",
                tagTone = "red",
                title = "确认清算关停公司？",
                message = "清算关停将立刻查封孵化楼 101 办公室并清空公司账面余额；若曾签署个人连带担保，还将背负个人债务且无法撤销。确定要执行清算吗？",
                confirmText = "确认清算关停",
                cancelText = "取消返回",
                confirmVariant = "danger",
                onConfirm = function()
                    if startupGameplay_ ~= nil then
                        startupGameplay_:TriggerBankruptcyNow({ reason = "主动清算关停孵化楼公司" })
                        refreshHUD()
                        openBankruptcyModal()
                    end
                end,
                onCancel = function()
                    openStartupDashboard()
                end,
            })
        end,
        onPivotToOPC = function()
            if startupGameplay_ ~= nil then
                startupGameplay_:PivotToOPCNow()
                refreshHUD()
            end
        end,
    })
end

openStartupMenuRouter = function()
    if state_ == nil then
        return
    end
    if state_.startup ~= nil and state_.startup.bankrupt_sealed == true then
        openBankruptcyModal()
    else
        openStartupDashboard()
    end
end

openEraChoice = function(eraKey, cfg, onChosen)
    if state_ == nil then
        return
    end
    if EraChoiceService.HasChosen(state_, eraKey) then
        return
    end
    local choiceCfg = cfg or EraChoiceService.GetChoiceConfig(eraKey, state_)
    if choiceCfg == nil then
        return
    end
    contextModal_:ShowEraChoice(choiceCfg, function(opt)
        if state_ == nil or opt == nil then
            return
        end
        local ok, msg, picked = EraChoiceService.ApplyChoice(state_, eraKey, opt.id)
        if ok then
            if vfx_ ~= nil then
                vfx_:PlayQuestComplete()
                if player_ ~= nil then
                    vfx_:PlayCoinBurst(player_:GetPosition() + Vector3(0.0, 1.5, 0.0))
                end
            end
            if minimalHud_ ~= nil then
                minimalHud_:ShowNotice(msg, 3.8)
            end
            if player_ ~= nil and worldOverlay_ ~= nil then
                worldOverlay_:SpawnFloatText(player_:GetPosition() + Vector3(0.0, 2.2, 0.0), opt.title or msg, "gold", 1.5, false)
            end
            if stallGameplay_ ~= nil then
                stallGameplay_:SyncFromState()
            end
            if startupGameplay_ ~= nil then
                startupGameplay_:SyncFromState()
            end
            refreshHUD()
            SaveManager.SaveRun(state_, 1)
            if type(onChosen) == "function" then
                onChosen(picked)
            end
        end
    end)
end

-- ============================================================================
-- 3b. 外扩街区同步、8 处外扩/通勤交互点注册与高交互文字叙事双载体入口
-- ============================================================================

---@param pointId string
---@param fx number
---@param fz number
---@return Vector3
local function resolveOuterPointPos(pointId, fx, fz)
    local pt = (WorldLayout ~= nil and type(WorldLayout.POINTS) == "table") and WorldLayout.POINTS[pointId] or nil
    if type(pt) == "table" then
        return Vector3(tonumber(pt.x) or fx, tonumber(pt.y) or 0.0, tonumber(pt.z) or fz)
    end
    return Vector3(fx, 0.0, fz)
end

---@param unlocked table
local function syncOuterPointLocks(unlocked)
    if interaction_ == nil or type(interaction_.SetPointEnabled) ~= "function" then
        return
    end
    local wOpen = (type(unlocked) == "table" and unlocked.west == true)
    local eOpen = (type(unlocked) == "table" and unlocked.east == true)
    local nOpen = (type(unlocked) == "table" and unlocked.north == true)
    interaction_:SetPointEnabled("outer_w_community", wOpen)
    interaction_:SetPointEnabled("outer_w_sales", wOpen)
    interaction_:SetPointEnabled("outer_w_home", wOpen)
    interaction_:SetPointEnabled("outer_e_studio", eOpen)
    interaction_:SetPointEnabled("outer_e_harbor", eOpen)
    interaction_:SetPointEnabled("outer_n_salon", nOpen)
    interaction_:SetPointEnabled("outer_n_ai_plaza", nOpen)
end

syncWorldDistrictsAndEra = function(st, notifyUnlock)
    if type(st) ~= "table" then
        return
    end
    local newly = {}
    if LifeDimensionService ~= nil and type(LifeDimensionService.SyncDistrictUnlocks) == "function" then
        local okSync, list = pcall(LifeDimensionService.SyncDistrictUnlocks, st)
        if okSync and type(list) == "table" then
            newly = list
        end
    end
    local unlocked = (type(st.world) == "table" and type(st.world.unlocked_districts) == "table")
        and st.world.unlocked_districts
        or { west = false, east = false, north = false }

    if street_ ~= nil then
        if type(street_.SyncDistrictUnlocks) == "function" then
            pcall(street_.SyncDistrictUnlocks, street_, unlocked)
        end
        if type(street_.SyncEraVisuals) == "function" then
            local eraY = (st.world and st.world.era_year) or st.year or 2015
            pcall(street_.SyncEraVisuals, street_, eraY, st.era_archetype)
        end
    end
    if player_ ~= nil and type(player_.SetUnlockedDistricts) == "function" then
        pcall(player_.SetUnlockedDistricts, player_, unlocked)
    end
    syncOuterPointLocks(unlocked)

    if notifyUnlock == true and #newly > 0 and minimalHud_ ~= nil then
        local names = {}
        for _, item in ipairs(newly) do
            if type(item) == "table" and type(item.name) == "string" and item.name ~= "" then
                table.insert(names, item.name)
            end
        end
        if #names > 0 then
            minimalHud_:ShowNotice("外扩街区已解封：【" .. table.concat(names, " / ") .. "】围挡已撤除，可步行或点 [通勤] 前往！", 4.2, { category = "district_unlock" })
        end
    end
end

openNegotiationModal = function(scenarioOrId)
    if state_ == nil or narrativeModal_ == nil or InteractiveNarratives == nil then
        return
    end
    local sc = nil
    if type(scenarioOrId) == "table" then
        sc = scenarioOrId
    elseif type(scenarioOrId) == "string" and type(InteractiveNarratives.GetNegotiationById) == "function" then
        sc = InteractiveNarratives.GetNegotiationById(scenarioOrId)
    end
    if sc == nil and type(InteractiveNarratives.PickNegotiationForContext) == "function" then
        sc = InteractiveNarratives.PickNegotiationForContext(nil, state_)
    end
    if sc == nil then
        return
    end

    narrativeModal_:ShowNegotiation(sc, state_, function(res)
        if vfx_ ~= nil then
            vfx_:PlayQuestComplete()
            if player_ ~= nil then
                vfx_:PlayCoinBurst(player_:GetPosition() + Vector3(0.0, 1.4, 0.0))
            end
        end
        if player_ ~= nil and worldOverlay_ ~= nil and type(res) == "table" then
            worldOverlay_:SpawnFloatText(player_:GetPosition() + Vector3(0.0, 2.2, 0.0), res.floatText or res.deltaText or "谈判完成", "gold", 1.9, false)
        end
        if minimalHud_ ~= nil and type(res) == "table" then
            minimalHud_:ShowNotice((res.title or "谈判落幕") .. " · " .. (res.deltaText or ""), 3.6, { category = "narrative_result" })
        end
        if startupGameplay_ ~= nil then
            startupGameplay_:SyncFromState()
        end
        if stallGameplay_ ~= nil then
            stallGameplay_:SyncFromState()
        end
        syncWorldDistrictsAndEra(state_, true)
        refreshHUD()
        SaveManager.SaveRun(state_, 1)
    end, function()
        refreshHUD()
    end)
end

openPhoneFeedModal = function(feedOrId)
    if state_ == nil or narrativeModal_ == nil or InteractiveNarratives == nil then
        return
    end
    if feedOrId == nil and narrativeModal_:IsOpen() and narrativeModal_:GetMode() == "phone_feed" then
        narrativeModal_:Close(true)
        return
    end
    local fd = nil
    if type(feedOrId) == "table" then
        fd = feedOrId
    elseif type(feedOrId) == "string" and type(InteractiveNarratives.GetPhoneFeedById) == "function" then
        fd = InteractiveNarratives.GetPhoneFeedById(feedOrId)
    end
    if fd == nil and type(InteractiveNarratives.PickBestPhoneFeed) == "function" then
        fd = InteractiveNarratives.PickBestPhoneFeed(state_)
    end
    if fd == nil then
        return
    end

    narrativeModal_:ShowPhoneFeed(fd, state_, function(res)
        if vfx_ ~= nil then
            vfx_:PlayUiClick()
            if player_ ~= nil then
                vfx_:PlayCoinBurst(player_:GetPosition() + Vector3(0.0, 1.4, 0.0))
            end
        end
        if player_ ~= nil and worldOverlay_ ~= nil and type(res) == "table" then
            worldOverlay_:SpawnFloatText(player_:GetPosition() + Vector3(0.0, 2.2, 0.0), res.floatText or res.deltaText or "消息已回复", "gold", 1.8, false)
        end
        if minimalHud_ ~= nil and type(res) == "table" and type(res.deltaText) == "string" then
            minimalHud_:ShowNotice("[手机消息] " .. res.deltaText, 3.2, { category = "phone_feed" })
        end
        if stallGameplay_ ~= nil then
            stallGameplay_:SyncFromState()
        end
        if startupGameplay_ ~= nil then
            startupGameplay_:SyncFromState()
        end
        syncWorldDistrictsAndEra(state_, true)
        refreshHUD()
        SaveManager.SaveRun(state_, 1)
    end, function()
        refreshHUD()
    end)
end

openFastTravelModal = function()
    if state_ == nil or narrativeModal_ == nil then
        return
    end
    if narrativeModal_:IsOpen() and narrativeModal_:GetMode() == "fast_travel" then
        narrativeModal_:Close(true)
        return
    end
    syncWorldDistrictsAndEra(state_, false)

    local districts = {}
    if LifeDimensionService ~= nil and type(LifeDimensionService.GetDistrictUnlockStatus) == "function" then
        local okSt, stMap = pcall(LifeDimensionService.GetDistrictUnlockStatus, state_)
        if okSt and type(stMap) == "table" then
            districts = stMap
        end
    else
        local ud = (state_.world and state_.world.unlocked_districts) or {}
        districts = {
            west = { unlocked = ud.west == true },
            east = { unlocked = ud.east == true },
            north = { unlocked = ud.north == true },
        }
    end

    narrativeModal_:ShowFastTravelPanel({
        year = state_.year or 2015,
        districts = districts,
    }, function(dest)
        if type(dest) ~= "table" or player_ == nil then
            return
        end
        local tx = tonumber(dest.x) or 0.0
        local tz = tonumber(dest.z) or -17.5
        local tyaw = tonumber(dest.yaw) or 0.0
        if type(player_.TeleportTo) == "function" then
            player_:TeleportTo(tx, tz, tyaw)
        else
            player_:Teleport(tx, tz, tyaw)
        end
        if state_ ~= nil then
            GameState.SetPlayerPos(state_, tx, 0.0, tz, tyaw)
        end
        if npcs_ ~= nil then
            npcs_:RefreshVisibility(player_:GetPosition())
        end
        if vfx_ ~= nil then
            vfx_:PlayUiClick()
        end
        if worldOverlay_ ~= nil then
            worldOverlay_:SpawnFloatText(Vector3(tx, 2.0, tz), "抵达 · " .. tostring(dest.name or "街区"), "blue", 1.6, false)
        end
        if minimalHud_ ~= nil then
            minimalHud_:ShowNotice("快捷通勤已抵达：" .. tostring(dest.name or "目的地"), 2.4, { category = "fast_travel" })
        end
        refreshHUD()
    end, function()
        refreshHUD()
    end)
end

registerOuterDistrictInteractions = function()
    if interaction_ == nil or state_ == nil then
        return
    end
    local unlocked = (state_.world and state_.world.unlocked_districts) or { west = false, east = false, north = false }

    -- 0. 中心十字路口快捷通勤站牌（低优先级 prompt，绝不抢占核心区 NPC/任务交互）
    interaction_:RegisterPoint({
        id = "fast_travel_hub",
        interactId = "fast_travel_hub",
        pos = resolveOuterPointPos("fast_travel_hub", 4.5, -4.5),
        radius = 1.9,
        mode = "prompt",
        enabled = true,
        priority = 3,
        actionKind = "interact",
        label = "街区快捷通勤",
        subLabel = "一键直达核心区与外扩 3 区",
        landmarkName = "快捷通勤站牌",
        landmarkDesc = "查看外扩街区解锁状态并一键通勤。",
        onTrigger = function()
            openFastTravelModal()
        end,
    })

    -- 1. 西区：社区团购保供驿站（2008 铺面谈判 / 2020 社区保供供应链定价谈判）
    interaction_:RegisterPoint({
        id = "outer_w_community",
        interactId = "outer_w_community",
        pos = resolveOuterPointPos("outer_w_community", -37.0, -4.0),
        radius = 2.6,
        mode = "prompt",
        enabled = unlocked.west == true,
        priority = 12,
        actionKind = "talk",
        getLabel = function()
            local y = (state_ and state_.year) or 2015
            return (y <= 2011) and "老街铺面合伙谈判" or "社区保供定价谈判"
        end,
        subLabel = "线索追问 · 多轮筹码博弈",
        landmarkName = "社区保供驿站",
        landmarkDesc = "老城西区便民驿站，可开展供应链与铺面博弈。",
        onTrigger = function()
            if InteractiveNarratives ~= nil then
                local sc = InteractiveNarratives.PickNegotiationForContext("outer_w_community", state_)
                openNegotiationModal(sc)
            end
        end,
    })

    -- 2. 西区：城市售楼中心（首访触发售楼处/房东涨租博弈，完成后直通置业安家面板）
    interaction_:RegisterPoint({
        id = "outer_w_sales",
        interactId = "outer_w_sales",
        pos = resolveOuterPointPos("outer_w_sales", -39.0, 7.5),
        radius = 2.6,
        mode = "prompt",
        enabled = unlocked.west == true,
        priority = 12,
        actionKind = "talk",
        getLabel = function()
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_housing_rent_battle")
            return done and "老城置业选房" or "房东涨租与购房博弈"
        end,
        getSubLabel = function()
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_housing_rent_battle")
            return done and "购置老城/近郊/市区房产" or "拆穿空置话术 · 划掉涨租条款"
        end,
        landmarkName = "城市售楼中心",
        landmarkDesc = "老城西区售楼处，可谈判砍价或买房安家。",
        onTrigger = function()
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_housing_rent_battle")
            if done then
                openLifePanel("social")
            else
                openNegotiationModal("neg_housing_rent_battle")
            end
        end,
    })

    -- 3. 西区：老城安居落脚处（真实休养回血 + 家族群聊/探亲互动）
    interaction_:RegisterPoint({
        id = "outer_w_home",
        interactId = "outer_w_home",
        pos = resolveOuterPointPos("outer_w_home", -44.0, -8.5),
        radius = 2.6,
        mode = "prompt",
        enabled = unlocked.west == true,
        priority = 12,
        actionKind = "interact",
        label = "老城安居休养",
        subLabel = "回血减压 / 家族群聊报平安",
        landmarkName = "老城安居落脚处",
        landmarkDesc = "安心休养恢复健康体力，或回复家族群消息。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            if LifeDimensionService ~= nil and type(LifeDimensionService.RestAndRecover) == "function" then
                local okR, msgR = LifeDimensionService.RestAndRecover(state_)
                if okR then
                    if vfx_ ~= nil then
                        vfx_:PlayUiClick()
                    end
                    if player_ ~= nil and worldOverlay_ ~= nil then
                        worldOverlay_:SpawnFloatText(player_:GetPosition() + Vector3(0.0, 2.2, 0.0), "安居休养 · 体力+30 健康+15", "green", 1.8, false)
                    end
                    if minimalHud_ ~= nil then
                        minimalHud_:ShowNotice(msgR or "已在老城安居处好好休养了一番！", 3.0)
                    end
                    refreshHUD()
                    SaveManager.SaveRun(state_, 1)
                    return
                end
            end
            openPhoneFeedModal("feed_origin_family_pressure")
        end,
    })

    -- 4. 东区：直播电商与实体发货仓（MCN 分成拉锯战 / 2008 实体发货铺面谈判）
    interaction_:RegisterPoint({
        id = "outer_e_studio",
        interactId = "outer_e_studio",
        pos = resolveOuterPointPos("outer_e_studio", 37.5, 5.5),
        radius = 2.8,
        mode = "prompt",
        enabled = unlocked.east == true,
        priority = 12,
        actionKind = "talk",
        getLabel = function()
            local y = (state_ and state_.year) or 2015
            return (y <= 2011) and "实体发货铺面博弈" or "MCN 直播分成拉锯战"
        end,
        subLabel = "查证账号归属 · 划掉排他条款",
        landmarkName = "直播电商发货仓",
        landmarkDesc = "滨江创意园直播与发货枢纽，开启分成谈判。",
        onTrigger = function()
            if InteractiveNarratives ~= nil then
                local sc = InteractiveNarratives.PickNegotiationForContext("outer_e_studio", state_)
                openNegotiationModal(sc)
            end
        end,
    })

    -- 5. 东区：陆志远跨境出海路演港（跨境出海群聊 / 对应年代商业谈判）
    interaction_:RegisterPoint({
        id = "outer_e_harbor",
        interactId = "outer_e_harbor",
        pos = resolveOuterPointPos("outer_e_harbor", 43.5, -6.0),
        radius = 2.8,
        mode = "prompt",
        enabled = unlocked.east == true,
        priority = 12,
        actionKind = "talk",
        label = "出海路演与渠道博弈",
        subLabel = "对接陆志远跨境资源与条款",
        landmarkName = "跨境出海路演港",
        landmarkDesc = "滨江出海港，对接海外渠道与超级个体动态。",
        onTrigger = function()
            if InteractiveNarratives ~= nil then
                local y = (state_ and state_.year) or 2015
                if y >= 2024 and not InteractiveNarratives.IsCompleted(state_, "feed_2024_ai_grad") then
                    openPhoneFeedModal("feed_2024_ai_grad")
                else
                    local sc = InteractiveNarratives.PickNegotiationForContext("outer_e_harbor", state_)
                    openNegotiationModal(sc)
                end
            end
        end,
    })

    -- 6. 北区：创投沙龙谈判桌（极光咖啡馆/创投对赌条款拆解谈判）
    interaction_:RegisterPoint({
        id = "outer_n_salon",
        interactId = "outer_n_salon",
        pos = resolveOuterPointPos("outer_n_salon", -7.5, 38.5),
        radius = 2.8,
        mode = "prompt",
        enabled = unlocked.north == true,
        priority = 12,
        actionKind = "talk",
        label = "创投对赌条款拆解",
        subLabel = "查证连带回购 · 划掉无限担保",
        landmarkName = "创投沙龙谈判桌",
        landmarkDesc = "星云金融广场沙龙桌，与顾明川拆解融资条款。",
        onTrigger = function()
            openNegotiationModal("neg_2015_cafe_termsheet")
        end,
    })

    -- 7. 北区：未来算力与发布广场（2023 AI 算力与股权拉扯谈判 / 2030 重逢群聊）
    interaction_:RegisterPoint({
        id = "outer_n_ai_plaza",
        interactId = "outer_n_ai_plaza",
        pos = resolveOuterPointPos("outer_n_ai_plaza", 8.0, 41.0),
        radius = 3.0,
        mode = "prompt",
        enabled = unlocked.north == true,
        priority = 12,
        actionKind = "talk",
        getLabel = function()
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_2023_ai_compute")
            return done and "AI 超级个体圈动态" or "AI 算力与股权谈判"
        end,
        getSubLabel = function()
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_2023_ai_compute")
            return done and "查看行业圈层动态与回复" or "查证闲时卡池 · 守住数据主权"
        end,
        landmarkName = "未来算力发布广场",
        landmarkDesc = "北区青金算力塔下，开展 AI 算力与数据主权博弈。",
        onTrigger = function()
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_2023_ai_compute")
            if done then
                local y = (state_ and state_.year) or 2023
                openPhoneFeedModal(y >= 2030 and "feed_2030_future_reunion" or "feed_2023_ai_opc")
            else
                openNegotiationModal("neg_2023_ai_compute")
            end
        end,
    })
end

--- 开始 2008–2024 多元新人生（默认 2015 保持旧测试 100% 兼容）
---@param regretId string
---@param opts? { dailySeed?: table|nil, originConfig?: { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] } }
local function startNewRun(regretId, opts)
    testPresetFreeze_ = false
    local originCfg = (type(opts) == "table" and type(opts.originConfig) == "table") and opts.originConfig or nil
    local startYear = (originCfg and tonumber(originCfg.start_year)) and math.floor(tonumber(originCfg.start_year) or 2015) or 2015
    local bgId = (originCfg and type(originCfg.background_id) == "string" and originCfg.background_id ~= "") and originCfg.background_id or "balanced"
    local cityTier = (originCfg and type(originCfg.city_tier) == "string" and originCfg.city_tier ~= "") and originCfg.city_tier or "tier2"
    local traitsList = (originCfg and type(originCfg.traits) == "table") and originCfg.traits or {}

    local newState = GameState.New({
        regret_id = regretId or "REGRET_01",
        start_year = startYear,
        background_id = bgId,
        city_tier = cityTier,
        traits = traitsList,
    })
    newState.world.hour = 17.5
    if ngPlusEnabled_ then
        newState.ng_plus = true
    end
    QuestManager.Init(newState)
    if LifeDimensionService ~= nil and type(LifeDimensionService.ApplyOriginConfig) == "function" then
        pcall(LifeDimensionService.ApplyOriginConfig, newState, {
            start_year = startYear,
            background_id = bgId,
            city_tier = cityTier,
            traits = traitsList,
        })
    end
    if LifeDimensionService ~= nil and type(LifeDimensionService.ApplyOriginModifiers) == "function" then
        pcall(LifeDimensionService.ApplyOriginModifiers, newState)
    end
    if LifeDimensionService ~= nil and type(LifeDimensionService.SyncDistrictUnlocks) == "function" then
        pcall(LifeDimensionService.SyncDistrictUnlocks, newState)
    end
    if MetaProgressService ~= nil and type(MetaProgressService.ApplyToNewRun) == "function" then
        pcall(MetaProgressService.ApplyToNewRun, newState)
    end
    if InteractiveNarratives ~= nil and type(InteractiveNarratives.CountUnreadFeeds) == "function" then
        newState.phone_unread = InteractiveNarratives.CountUnreadFeeds(newState)
    end
    local dailySeed = type(opts) == "table" and opts.dailySeed or nil
    if type(dailySeed) == "table" then
        newState.daily_seed = dailySeed.date_key or dailySeed.seed
        local mods = type(dailySeed.modifiers) == "table" and dailySeed.modifiers or {}
        if type(mods.cash_delta) == "number" then
            newState.resources.cash = math.max(100.0, (newState.resources.cash or 300.0) + mods.cash_delta)
        end
        if type(mods.blueprint_delta) == "number" then
            newState.resources.blueprint = math.max(0, (newState.resources.blueprint or 0) + math.floor(mods.blueprint_delta))
        end
        if type(mods.reputation_delta) == "number" then
            newState.resources.reputation = math.max(0, (newState.resources.reputation or 0) + math.floor(mods.reputation_delta))
        end
    end
    player_:ClearCustomCameraShot()
    player_:SetCameraMode("explore")
    bindGameState(newState, true)
    player_:SetCameraAngles(0.0, 28.0)
    minimalHud_:SetVisible(true)
    local actualYear = math.floor(tonumber(newState.year) or startYear)
    if type(dailySeed) == "table" then
        minimalHud_:ShowNotice("【每日挑战】" .. HUDTheme.SafeText(dailySeed.title or "今日人生") .. " · " .. HUDTheme.SafeText(dailySeed.desc or "去西北广场找老周聊聊！"), 4.0)
    elseif newState.ng_plus then
        minimalHud_:ShowNotice(string.format("【二周目先知已激活】%d.06 毕业第一晚 · 时代抉择将开放隐藏先知路线！", actualYear), 3.8)
    elseif actualYear == 2015 and bgId == "balanced" and #traitsList == 0 then
        minimalHud_:ShowNotice("2015.06 毕业第一晚 · 去西北广场找老周聊聊！", 3.5)
    else
        local archName = ""
        if LifeDimensionService ~= nil and type(LifeDimensionService.GetEraArchetype) == "function" then
            local okA, arch = pcall(LifeDimensionService.GetEraArchetype, actualYear)
            if okA and type(arch) == "table" and type(arch.name) == "string" then
                archName = " · " .. arch.name
            end
        end
        minimalHud_:ShowNotice(string.format("%d.06 毕业第一晚%s · 去西北广场找老周聊聊，右下 [消息·新] 有年代群聊！", actualYear, archName), 4.0)
    end
    SaveManager.SaveRun(state_, 1)
end

--- 读取本地 3D 存档继续游玩
local function continueSavedRun()
    testPresetFreeze_ = false
    local saved = SaveManager.LoadRun(1)
    if type(saved) ~= "table" then
        startNewRun("REGRET_01")
        return
    end
    player_:ClearCustomCameraShot()
    player_:SetCameraMode("explore")
    bindGameState(saved, true)
    minimalHud_:SetVisible(true)
    minimalHud_:ShowNotice("欢迎回到 3D 毕业街区！", 2.8)
end

-- ============================================================================
-- 4. 5 套 3D 验收截图预设钩子 (_G.__TEST_SETUP_3D_VIEW)
-- ============================================================================

--- 将任务状态批量置为某里程碑（供截图预设精准构造阶段）
---@param completedIds string[]
---@param activeId string
---@param activeProg? integer
local function setQuestMilestone(completedIds, activeId, activeProg)
    QuestManager.Init(state_)
    for _, qid in ipairs(completedIds) do
        state_.quests.states[qid] = "COMPLETED"
        local def = QuestManager.GetDef(qid)
        if def then
            state_.quests.progress[qid] = def.target_count or 1
        end
    end
    state_.quests.completed_count = #completedIds
    if activeId and activeId ~= "" then
        QuestManager.StartQuest(state_, activeId)
        QuestManager.SetTrackedQuest(state_, activeId)
        if type(activeProg) == "number" and activeProg > 0 then
            state_.quests.progress[activeId] = activeProg
            local def = QuestManager.GetDef(activeId)
            if def and type(def.sub_objectives) == "table" and #def.sub_objectives > 0 then
                state_.quests.sub_progress[activeId] = state_.quests.sub_progress[activeId] or {}
                state_.quests.sub_progress[activeId][1] = def.sub_objectives[1].target_count or 1
            end
        end
    end
end

--- 5 大核心 3D 验收视图：
---   1. "plaza_day"          : 2015 白天大学南门毕业广场 + 右侧极简建档浮层
---   2. "nightmarket_stall"  : 夜晚烤冷面 Lv1 摊 + 炭火暖光 + 铁板炊烟 + 3D 排队顾客点单气泡 + "+¥15" 飘字
---   3. "stall_upgrade"      : 夜市 Lv2 霓虹灯牌防雨棚 + 3D 兼职学弟帮工 + 脚底 3D 任务导航箭头 + 左上追踪卡
---   4. "cafe_office_build"  : 极光咖啡馆 & 无顶矮墙 3D 孵化楼 101 45° 俯视建造态 + 发光槽位 + 周子杰 [Bug] 气泡
---   5. "era_2018_video"     : 跨年 2018 十字路口实景：五彩彩车 + 补光灯 + 探店博主阿柒 + 2018 时代头条
---@param presetName string
---@return boolean ok
local function setup3DTestView(presetName)
    if not initialized_ then
        return false
    end

    testPresetFreeze_ = true
    contextModal_:ClearQueue()
    contextModal_:Close(false)
    if narrativeModal_ ~= nil then
        narrativeModal_:Close(false)
    end
    endingModal_:Hide()
    quickStart_:Hide()
    worldOverlay_:ClearAll()
    npcs_:ClearCustomers()

    local s = GameState.New({ regret_id = "REGRET_01" })
    state_ = s

    if presetName == "plaza_day" then
        -- 1. 2015 白天大学南门毕业广场 + 右侧极简建档浮层
        s.world.hour = 10.5
        s.world.weather = "clear"
        s.year = 2015
        s.world.era_year = 2015
        s.resources.cash = 300.0
        setQuestMilestone({}, "MQ_01", 0)
        bindGameState(s, false)

        player_:Teleport(0.0, -21.2, 25.0)
        npcs_:SetNpcPatrolEnabled("lao_chen", false)
        npcs_:SetNpcPosition("lao_zhou", -2.8, -19.8, 125.0)
        npcs_:SetNpcPosition("su_nian", 2.6, -18.5, -155.0)
        npcs_:RefreshVisibility(Vector3(-1.0, 0.0, -21.0))

        -- 相机偏西北向正南拍红砖南门拱门、毕业横幅、主角、老周与苏念（主体居左 65%，右侧完整让给建档卡）
        player_:SetCustomCameraShot(Vector3(-4.5, 4.4, -10.5), Vector3(-3.8, 2.1, -24.5), 48.0)

        -- 广场头顶极简标与气泡（拉开纵向高度差防重叠）
        worldOverlay_:SetMarker("npc_lao_zhou", {
            pos = Vector3(-2.8, 0.0, -19.8),
            kind = "main_avail",
            symbol = "!",
            yOffset = 2.85,
        })
        worldOverlay_:SetBubble("npc_lao_zhou_hi", {
            pos = Vector3(-2.8, 0.0, -19.8),
            tag = "[老周]",
            text = "毕业啦？过来看看这辆车！",
            tone = "amber",
            yOffset = 1.95,
        })

        minimalHud_:SetVisible(false)
        quickStart_:Show(buildRegretOptions(), true, "2015年·第1日 · 现金 ¥14,800")

    elseif presetName == "nightmarket_stall" then
        -- 2. 夜晚烤冷面 Lv1 摊 + 炭火暖光 + 铁板炊烟 + 3D 排队顾客点单气泡 + "+¥15" 飘字
        s.world.hour = 20.5
        s.world.weather = "clear"
        s.year = 2015
        s.world.era_year = 2015
        s.resources.cash = 428.0
        s.resources.reputation = 26
        s.buildings.stall_level = 1
        s.buildings.stall_stock = 16
        s.buildings.stall_cashbox = 240.0
        setQuestMilestone({ "MQ_01", "MQ_02", "MQ_03", "MQ_04" }, "MQ_05", 3)
        bindGameState(s, false)

        player_:Teleport(-17.8, 3.0, 90.0)
        player_:SetCameraMode("stall_work")
        npcs_:SetLaoZhouAtTeaCorner(true)
        vfx_:SetGrillSmokeActive(true)
        vfx_:PlayCoinBurst(Vector3(-16.6, 1.4, 3.0))

        -- 立刻在队列 1~3 号位生成 3 位 3D 排队顾客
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

        -- 聚焦烤冷面 Lv1 摊、炊烟、炭火暖光与 3D 排队顾客
        player_:SetCustomCameraShot(Vector3(-10.2, 4.1, -1.6), Vector3(-17.8, 1.35, 2.8), 46.0)

        -- 顾客点单气泡 + 烤制进度气泡 + "+¥15" / "焦香暴击 +¥2" 错位防重叠飘字
        worldOverlay_:SetBubble("cust_slot_1", {
            pos = Vector3(-15.0, 0.0, 3.0),
            tag = "[双蛋]",
            text = "烤冷面 ¥15",
            tone = "stall",
            progress = 0.78,
            yOffset = 2.15,
        })
        worldOverlay_:SetBubble("cust_slot_2", {
            pos = Vector3(-15.0, 0.0, 1.55),
            tag = "[加蛋]",
            text = "烤冷面 ¥11",
            tone = "orange",
            progress = 0.90,
            yOffset = 2.10,
        })
        worldOverlay_:SetBubble("grill_prog", {
            pos = Vector3(-19.5, 0.0, 3.0),
            tag = "[烤制中]",
            text = "铁板焦香出餐",
            tone = "amber",
            progress = 0.72,
            yOffset = 1.85,
        })
        worldOverlay_:SpawnFloatText(Vector3(-15.2, 1.35, 3.7), "+¥15", "gold", 60.0, true)
        worldOverlay_:SpawnFloatText(Vector3(-19.6, 1.45, 4.6), "焦香暴击 +¥2", "orange", 60.0, true)

        minimalHud_:SetVisible(true)
        minimalHud_:SetContextAction({
            id = "preset_flip",
            label = "翻面撒酱",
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
        setQuestMilestone({ "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07" }, "MQ_08", 0)
        bindGameState(s, false)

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

        -- 点亮脚底 3D 导航箭头，指向正东偏南的极光咖啡馆 (+13.5, 0, -4.0)
        guide_:SetTrackedTarget(Vector3(13.5, 0.0, -4.0))
        guide_:Update(0.016, player_:GetPosition())

        player_:SetCustomCameraShot(Vector3(-8.4, 4.6, -4.8), Vector3(-17.4, 1.75, 2.4), 48.0)

        local helperHead = npcs_:GetHelperHeadWorldPos() or Vector3(-18.2, 2.1, 4.2)
        worldOverlay_:SetBubble("helper_auto", {
            pos = Vector3(helperHead.x, 0.0, helperHead.z),
            tag = "[自动帮工]",
            text = "兼职学弟持续颠勺出餐中",
            tone = "green",
            yOffset = 2.15,
        })
        worldOverlay_:SpawnFloatText(Vector3(helperHead.x, 1.45, helperHead.z + 0.8), "+¥15", "green", 60.0, true)
        worldOverlay_:SetBubble("cust_lv2_1", {
            pos = Vector3(-15.0, 0.0, 3.0),
            tag = "[双蛋]",
            text = "霓虹新摊真香 ¥15",
            tone = "stall",
            progress = 0.84,
            yOffset = 2.10,
        })

        minimalHud_:SetVisible(true)
        minimalHud_:SetContextAction(nil)

    elseif presetName == "cafe_office_build" then
        -- 4. 极光咖啡馆 & 无顶矮墙 3D 孵化楼 101 office_build 45° 俯视建造态 + 发光槽位 + 周子杰 [Bug] 气泡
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
        setQuestMilestone({ "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08" }, "MQ_09", 1)
        bindGameState(s, false)

        player_:Teleport(17.5, 8.8, -135.0)
        player_:SetCameraMode("office_build")
        npcs_:SetZhouZijieAtOffice(true)
        npcs_:SetNpcPosition("zhou_zijie", 16.0, 7.5, 45.0)
        npcs_:RefreshVisibility(Vector3(19.0, 0.0, 8.0))

        -- 点亮孵化楼内未建发光槽位 (槽 2/3/4；使用有效预设 "cyan" / "era")
        guide_:RegisterRing("office_slot_2", Vector3(23.5, 0.0, 7.5), 2.1, "cyan", false)
        guide_:SetRingVisible("office_slot_2", true)
        guide_:RegisterRing("office_slot_3", Vector3(16.0, 0.0, 13.0), 2.1, "cyan", false)
        guide_:SetRingVisible("office_slot_3", true)
        guide_:RegisterRing("office_slot_4", Vector3(23.5, 0.0, 13.0), 2.1, "era", false)
        guide_:SetRingVisible("office_slot_4", true)
        guide_:SetTrackedTarget(Vector3(16.0, 0.0, 7.5))
        guide_:Update(0.016, player_:GetPosition())

        -- 45° 俯视建造视角：同时囊括无顶矮墙孵化楼 101 内部工位/槽位/周子杰 + 下方暖光极光咖啡馆！
        player_:SetCustomCameraShot(Vector3(10.5, 13.2, -2.5), Vector3(19.6, 0.8, 8.2), 46.0)

        -- 45° 俯视下显式拉大急标与 Bug 气泡垂直高度差，杜绝重叠
        worldOverlay_:SetMarker("zhou_bug_urgent", {
            pos = Vector3(16.0, 0.0, 7.5),
            kind = "urgent",
            symbol = "急",
            yOffset = 3.25,
        })
        worldOverlay_:SetBubble("zhou_bug_bubble", {
            pos = Vector3(16.0, 0.0, 7.5),
            tag = "[Bug]",
            text = "接口卡壳了，快过来帮我拍板！",
            tone = "red",
            yOffset = 1.90,
        })
        worldOverlay_:SetBubble("slot2_hint", {
            pos = Vector3(23.5, 0.0, 7.5),
            tag = "[建造]",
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
        setQuestMilestone({
            "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05",
            "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
        }, "MQ_02_01", 0)
        TimeCycleManager.AdvanceEra(s, 2018)
        bindGameState(s, false)

        street_:SetEra(2018)
        street_:SetMonumentLit(true)
        atmosphere_:SetEraLightTint(2018)
        npcs_:SetEra(2018)

        -- 主角站在十字路口中央，探店博主阿柒举发光自拍杆站在五彩彩车旁！
        player_:Teleport(-1.4, 1.2, 25.0)
        npcs_:SetNpcEnabled("a_qi", true)
        npcs_:SetNpcPosition("a_qi", -3.4, 4.6, -150.0)
        npcs_:RefreshVisibility(Vector3(0.0, 0.0, 3.0))

        -- 相机从十字路口西南望向东北：左侧五彩共享彩车 + 中央阿柒与主角 + 右侧 2018 时代 LED 巨幕！
        player_:SetCustomCameraShot(Vector3(-9.6, 5.0, -5.8), Vector3(0.4, 2.7, 5.2), 50.0)

        worldOverlay_:SetMarker("aqi_ch2_main", {
            pos = Vector3(-3.4, 0.0, 4.6),
            kind = "main_avail",
            symbol = "!",
            yOffset = 2.90,
        })
        worldOverlay_:SetBubble("aqi_2018_bubble", {
            pos = Vector3(-3.4, 0.0, 4.6),
            tag = "[博主阿柒]",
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
        bindGameState(s, false)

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
        setQuestMilestone({ "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07" }, "MQ_08", 0)
        bindGameState(s, false)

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
        setQuestMilestone({ "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09" }, "MQ_10", 0)
        StartupService.RecalculateMetrics(s)
        bindGameState(s, false)

        player_:Teleport(19.5, 9.5, 180.0)
        npcs_:RefreshVisibility(Vector3(19.5, 0.0, 9.5))
        guide_:Update(0.016, player_:GetPosition())
        player_:SetCustomCameraShot(Vector3(10.5, 12.8, -1.5), Vector3(19.6, 0.9, 9.5), 46.0)
        minimalHud_:SetVisible(true)
        openTermSheetModal()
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
        setQuestMilestone({ "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09" }, "MQ_10", 0)
        StartupService.TriggerBankruptcy(s, { custom_debt = 180000, reason = "对赌折戟清盘" })
        bindGameState(s, false)

        player_:Teleport(10.6, 8.8, 90.0)
        npcs_:RefreshVisibility(Vector3(12.5, 0.0, 9.0))
        guide_:Update(0.016, player_:GetPosition())
        player_:SetCustomCameraShot(Vector3(8.6, 3.5, 4.5), Vector3(14.5, 1.5, 9.0), 46.0)
        minimalHud_:SetVisible(true)
        minimalHud_:SetContextAction(nil)
    elseif presetName == "phase3_era_2020" then
        -- 10. Phase 3 2020 韧性年代实景：新能源充电桩 + 社区团购自提点 + 2020 时代 LED 巨幕 + 老陈保供
        s.world.hour = 17.6
        s.world.weather = "clear"
        s.resources.cash = 36500.0
        s.resources.reputation = 148
        s.buildings.stall_level = 3
        s.buildings.has_parttime_helper = true
        s.buildings.office_rented = true
        s.buildings.office_slots = { true, true, false, false }
        s.buildings.office_prototype_done = true
        setQuestMilestone({
            "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
            "MQ_02_01", "MQ_02_02", "MQ_02_03",
        }, "MQ_03_01", 0)
        TimeCycleManager.AdvanceEra(s, 2020)
        bindGameState(s, false)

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
        setQuestMilestone({
            "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
            "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02",
        }, "MQ_04_01", 0)
        TimeCycleManager.AdvanceEra(s, 2023)
        bindGameState(s, false)

        player_:Teleport(-17.8, 3.0, -90.0)
        npcs_:RefreshVisibility(Vector3(-18.5, 0.0, 1.5))
        guide_:Update(0.016, player_:GetPosition())
        player_:SetCustomCameraShot(Vector3(-9.2, 4.9, -4.6), Vector3(-19.0, 2.1, 1.8), 50.0)
        minimalHud_:SetVisible(true)
        minimalHud_:SetContextAction(nil)
    elseif presetName == "phase3_era_2023_opc" then
        -- 12. Phase 3 2023 灵犀 AI 一人公司 (OPC)：槽 4 全息 AI 终端点亮 + OPC 驾驶舱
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
        setQuestMilestone({
            "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
            "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01",
        }, "MQ_04_02", 0)
        bindGameState(s, false)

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
        setQuestMilestone({
            "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
            "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01", "MQ_04_02", "MQ_05_01", "MQ_05_02",
        }, nil, 0)
        bindGameState(s, false)

        player_:Teleport(-3.0, -16.5, 0.0)
        npcs_:RefreshVisibility(Vector3(-4.0, 0.0, -14.0))
        guide_:Update(0.016, player_:GetPosition())
        player_:SetCustomCameraShot(Vector3(7.8, 5.2, -13.0), Vector3(-6.2, 2.5, -16.2), 54.0)
        minimalHud_:SetVisible(true)
        openEndingReceipt({ isFinale2035 = true, markFinished = true, skipMeta = true })
    elseif presetName == "era_choice_demo" then
        -- 14. 2018 风口 3 选 1 抉择弹窗 + 底部 [公司·融资] 快捷胶囊验收视图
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
        setQuestMilestone({
            "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10",
            "MQ_02_01", "MQ_02_02",
        }, "MQ_02_03", 0)
        bindGameState(s, false)

        player_:Teleport(-17.8, 3.0, 90.0)
        npcs_:RefreshVisibility(Vector3(-17.8, 0.0, 3.0))
        guide_:Update(0.016, player_:GetPosition())
        player_:SetCustomCameraShot(Vector3(-9.0, 4.8, -3.5), Vector3(-16.5, 1.5, 3.0), 48.0)
        minimalHud_:SetVisible(true)
        minimalHud_:SetContextAction(nil)
        openEraChoice("era_2018_viral")
    else
        return false
    end

    refreshHUD()
    -- 立即执行一帧投影，保证截图前布局稳定
    worldOverlay_:PostUpdate(0.016, player_:GetCamera(), player_:GetCameraNode())
    return true
end

-- 暴露全局测试预设钩子
_G.__TEST_SETUP_3D_VIEW = setup3DTestView

-- ============================================================================
-- 5. 全局生命周期 Start / Stop 与唯一 Update / PostUpdate 分发
-- ============================================================================

function Start()
    -- 1. 横屏 16:9 优先（桌面/Web pcall 兜底）
    pcall(function()
        if common ~= nil and common.setDeviceOrientation ~= nil then
            common.setDeviceOrientation({
                value = "landscape",
                onSuccess = function() end,
                onError = function() end,
            })
        end
    end)

    -- 2. 初始化 urhox-libs/UI（MiSans 字体 + 深色毛玻璃主题 + UI.Scale.DEFAULT）
    UI.Init({
        theme = HUDTheme.theme,
        scale = UI.Scale.DEFAULT,
    })

    -- 3. 构建 3D 场景与 60m x 60m 毕业街区
    scene_ = Scene:new()
    octree_ = scene_:CreateComponent("Octree") --[[@as Octree]]
    scene_:CreateComponent("PhysicsWorld")

    street_ = StreetBuilder.Build(scene_, WorldLayout)
    atmosphere_ = AtmosphereController.Create(scene_, WorldLayout)
    player_ = PlayerController.Create(scene_, WorldLayout.PLAYER_SPAWN, WorldLayout.PLAYER_SPAWN.yaw)
    vfx_ = VfxAudioManager.Create(scene_, player_:GetCameraNode())
    vfx_:AttachPlayerGrillSmoke(street_:GetGrillWorldPos())
    vfx_:AttachMeiJieSmoke(street_:GetMeiJieGrillWorldPos())
    npcs_ = NpcAgentManager.Create(scene_, NpcsData, WorldLayout)
    guide_ = QuestVisualGuide.Create(scene_)

    -- 4. 加载偏好设置，初始化输入桥接与全部极简 UI / 浮层
    if type(SaveManager.LoadSettings) == "function" then
        local okSet, loadedSet = pcall(SaveManager.LoadSettings)
        if okSet and type(loadedSet) == "table" then
            settings_.master_volume = tonumber(loadedSet.master_volume) or 0.8
            settings_.camera_sensitivity = tonumber(loadedSet.camera_sensitivity) or 1.0
            settings_.invert_y = (loadedSet.invert_y == true)
        end
    end

    inputBridge_ = InputBridge.New({
        onLook = function(deltaYaw, deltaPitch)
            if player_ ~= nil then
                local sens = settings_.camera_sensitivity or 1.0
                local pSign = settings_.invert_y and -1.0 or 1.0
                player_:AddCameraLook((deltaYaw or 0.0) * sens, (deltaPitch or 0.0) * sens * pSign)
            end
        end,
        onScreenTap = function(px, py)
            if interaction_ ~= nil and player_ ~= nil then
                interaction_:HandleScreenTap(px, py, player_:GetCamera(), octree_)
            end
        end,
        onInteractKey = function()
            if interaction_ ~= nil then
                interaction_:TriggerCurrentAction()
            end
        end,
        onCameraCycleKey = function()
            if player_ ~= nil then
                player_:CycleCameraMode()
                refreshHUD()
            end
        end,
        onQuestPanelKey = function()
            if eraFlyoverLock_ or quickStart_:IsOpen() or endingModal_:IsOpen() or (narrativeModal_ ~= nil and narrativeModal_:IsOpen()) then
                return
            end
            if contextModal_:IsOpen() then
                if contextModal_:GetMode() == "quest_log" then
                    contextModal_:Close(true)
                end
                return
            end
            openQuestLog()
        end,
        onEscapeKey = function()
            if eraFlyoverLock_ or quickStart_:IsOpen() then
                if contextModal_:IsOpen() and contextModal_:CanCloseByEsc() then
                    contextModal_:Close(true)
                end
                return
            end
            if narrativeModal_ ~= nil and narrativeModal_:IsOpen() then
                if narrativeModal_:CanCloseByEsc() then
                    narrativeModal_:Close(true)
                end
                return
            end
            if contextModal_:IsOpen() then
                if contextModal_:CanCloseByEsc() then
                    contextModal_:Close(true)
                end
                return
            end
            if endingModal_:IsOpen() then
                endingModal_:Hide()
                refreshHUD()
                return
            end
        end,
        onModalOpenChanged = function(isOpen)
            if minimalHud_ ~= nil then
                minimalHud_:SetControlsHidden(isOpen or eraFlyoverLock_)
            end
        end,
    })
    inputBridge_:Setup(player_:GetControls())

    worldOverlay_ = WorldOverlay.New()

    minimalHud_ = MinimalHUD.New({
        onJumpDusk = function()
            if state_ ~= nil then
                local ok, msg = TimeCycleManager.JumpToDusk(state_)
                minimalHud_:ShowNotice(msg, 2.6)
                if ok then
                    atmosphere_:SetTimeOfDay(state_.world.hour)
                    refreshHUD()
                end
            end
        end,
        onFinishDay = function()
            doFinishDay()
        end,
        onFocusQuest = function()
            if state_ ~= nil then
                interaction_:ClearTempNavTarget()
                local tracked = QuestManager.GetTrackedQuest(state_)
                if tracked ~= nil then
                    minimalHud_:ShowNotice("追踪目标：" .. tracked.title .. " · " .. tracked.short_hint, 2.8)
                    startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
                end
            end
        end,
        onOpenQuests = function()
            openQuestLog()
        end,
        onOpenStall = function()
            openStallMenu()
        end,
        onOpenStartup = function()
            openStartupMenuRouter()
        end,
        onOpenLife = function()
            openLifePanel()
        end,
        onOpenPhoneFeed = function()
            openPhoneFeedModal()
        end,
        onOpenTravel = function()
            openFastTravelModal()
        end,
        onOpenSettings = function()
            openSettingsModal()
        end,
        onSave = function()
            if state_ ~= nil then
                local ok, mode = SaveManager.SaveRun(state_, 1)
                if ok then
                    if mode == "memory_fallback" then
                        minimalHud_:ShowNotice("本地磁盘不可写，进度已暂存至内存！", 3.0)
                    else
                        minimalHud_:ShowNotice("已保存 3D 人生进度！", 2.2)
                    end
                else
                    minimalHud_:ShowNotice("存档失败：" .. tostring(mode or "写入异常"), 3.2)
                end
            end
        end,
        onCycleCamera = function()
            if player_ ~= nil then
                player_:CycleCameraMode()
                refreshHUD()
            end
        end,
        onOpenSummary = function()
            openEndingReceipt()
        end,
    })

    contextModal_ = ContextModal.New(inputBridge_)
    contextModal_:SetOnNoBackdropChanged(function(noBackdropOpen)
        if minimalHud_ ~= nil then
            minimalHud_:SetTopBarDisabled(noBackdropOpen)
        end
    end)
    narrativeModal_ = InteractiveNarrativeModal.New(inputBridge_)
    endingModal_ = EndingReceiptModal.New(inputBridge_)

    local hasSave, saveSummary = inspectSavedRun()
    local metaSummary = buildMetaSummaryText()
    local qsExtra = buildQuickStartExtra()
    quickStart_ = QuickStartOverlay.New({
        regrets = buildRegretOptions(),
        hasSave = hasSave,
        saveSummary = saveSummary,
        metaSummary = metaSummary,
        dailySeed = qsExtra.dailySeed,
        canNgPlus = qsExtra.canNgPlus,
        ngPlusEnabled = qsExtra.ngPlusEnabled,
        inputBridge = inputBridge_,
        onConfirmStartNew = function(_regretId, proceed, originConfig)
            local yr = (type(originConfig) == "table" and tonumber(originConfig.start_year)) and math.floor(tonumber(originConfig.start_year) or 2015) or 2015
            contextModal_:ShowConfirmDialog({
                tag = "[覆盖存档]",
                tagTone = "red",
                title = "覆盖现有进度并重新开始？",
                message = string.format("检测到本地已有 3D 人生存档，回到 %d 毕业那晚将立即覆盖当前进度且无法撤销。确定要开启新局吗？", yr),
                confirmText = "确认覆盖开新局",
                cancelText = "返回",
                confirmVariant = "danger",
                preserveModalLockOnCancel = true,
                onConfirm = proceed,
            })
        end,
        onStartNew = function(regretId, originConfig)
            startNewRun(regretId, { originConfig = originConfig })
        end,
        onStartDaily = function(seedInfo, originConfig)
            startNewRun(quickStart_.selectedRegretId_, { dailySeed = seedInfo, originConfig = originConfig })
        end,
        onToggleNgPlus = function(enabled)
            ngPlusEnabled_ = (enabled == true)
        end,
        onContinue = function()
            continueSavedRun()
        end,
        onOpenMetaGallery = function()
            openMetaGallery("shop", true)
        end,
    })

    uiRoot_ = UI.Panel({
        id = "gameRootPanel",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = {
            worldOverlay_:GetWidget(),
            minimalHud_:GetWidget(),
            quickStart_:GetWidget(),
            endingModal_:GetWidget(),
            contextModal_:GetWidget(),
            narrativeModal_:GetWidget(),
        },
    })
    UI.SetRoot(uiRoot_)

    -- 5. 初始化交互系统并绑定初始 2015 白天南门广场状态
    interaction_ = InteractionSystem.Create({
        guide = guide_,
        getCameraMode = function()
            return player_ ~= nil and player_:GetCameraMode() or "explore"
        end,
        callbacks = {
            onContextChanged = function(action)
                if not testPresetFreeze_ then
                    minimalHud_:SetContextAction(action --[[@as MinimalHUDContextAction|nil]])
                end
            end,
            onLandmarkTap = function(interactId, pos, title, desc)
                worldOverlay_:SetBubble("tap_" .. tostring(interactId), {
                    pos = pos,
                    tag = "[" .. tostring(title) .. "]",
                    text = tostring(desc),
                    tone = "blue",
                    duration = 3.0,
                    yOffset = 2.2,
                })
            end,
            onSetTempTarget = function(pos, title)
                if pos ~= nil then
                    guide_:SetTrackedTarget(pos)
                    if title then
                        minimalHud_:ShowNotice("3D 导航已指向：" .. title, 2.2)
                    end
                end
            end,
            onPlayClick = function()
                if vfx_ ~= nil then
                    vfx_:PlayUiClick()
                end
            end,
        },
    })

    local bootState = GameState.New({ regret_id = "REGRET_01" })
    bootState.world.hour = 10.5
    QuestManager.Init(bootState)
    bindGameState(bootState, true)

    -- 开局不弹全屏黑框：直接以 2015 白天大学南门 3D 广场为背景，右侧悬出极简建档浮层
    player_:SetCustomCameraShot(Vector3(-4.5, 4.4, -10.5), Vector3(-3.8, 2.1, -24.5), 48.0)
    minimalHud_:SetVisible(false)
    quickStart_:Show(buildRegretOptions(), hasSave, saveSummary, metaSummary, qsExtra)

    initialized_ = true

    -- 6. 全工程唯一全局 Update 与 PostUpdate 订阅
    SubscribeToEvent("Update", "HandleUpdate")
    SubscribeToEvent("PostUpdate", "HandlePostUpdate")

    print("[IfThatYear3D] Phase 1 3D Vertical Slice Started")
end

function Stop()
    if inputBridge_ ~= nil then
        inputBridge_:Shutdown()
    end
    if vfx_ ~= nil then
        vfx_:Shutdown()
    end
    MaterialLibrary.Shutdown()
    PropFactory.ClearCache()
    UI.Shutdown()
end

---@param _eventType string
---@param eventData UpdateEventData
function HandleUpdate(_eventType, eventData)
    if not initialized_ or state_ == nil then
        return
    end

    local dt = math.min(0.05, eventData["TimeStep"]:GetFloat())
    if dt <= 0.0 then
        return
    end

    inputBridge_:Update(dt)
    contextModal_:Update(dt)
    if narrativeModal_ ~= nil then
        narrativeModal_:Update(dt)
    end
    endingModal_:Update(dt)
    minimalHud_:Update(dt)

    local flyoverActive = (player_ ~= nil and player_:IsFlyoverActive())
        or (startupGameplay_ ~= nil and startupGameplay_.flyoverActive_ == true)
    if flyoverActive ~= eraFlyoverLock_ and not testPresetFreeze_ then
        setEraFlyoverLock(flyoverActive)
    end

    local modalActive = quickStart_:IsOpen() or contextModal_:IsOpen() or endingModal_:IsOpen() or (narrativeModal_ ~= nil and narrativeModal_:IsOpen())
    minimalHud_:SetControlsHidden(eraFlyoverLock_ or modalActive)
    local playerPos = player_:GetPosition()

    -- 视觉环境 / 动画 / 粒子 / 导航圈始终活跃，保证开局背景与截图预设画面生动
    atmosphere_:Update(dt)
    vfx_:Update(dt, playerPos)
    guide_:Update(dt, playerPos)

    if testPresetFreeze_ then
        -- 截图预设保真态：保持角色/NPC动画与粒子生动，但不改时间与业务状态
        npcs_:Update(dt, playerPos, { pausePatience = true })
        return
    end

    if eraFlyoverLock_ then
        -- 4 秒跨年运镜期：严锁移动与弹窗输入，冻结顾客耐心，但继续推进跨年一帧换装计时！
        npcs_:Update(dt, playerPos, { pausePatience = true })
        if startupGameplay_ ~= nil then
            startupGameplay_:Update(dt, playerPos)
        end
        return
    end

    if modalActive then
        -- 弹窗打开期：严锁业务推进并冻结顾客与林默耐心（0 流失）
        npcs_:Update(dt, playerPos, { pausePatience = true })
        return
    end

    local expiredCount, expiredOrders, expiredLinMo = npcs_:Update(dt, playerPos)
    if stallGameplay_ ~= nil and (expiredCount or 0) > 0 then
        stallGameplay_:OnNpcUpdateResult(expiredCount, expiredOrders, expiredLinMo)
    end

    -- 1. 实时日夜时钟推进
    local timeTick = TimeCycleManager.Update(state_, dt, { auto_finish = false })
    atmosphere_:SetTimeOfDay(state_.world.hour)
    atmosphere_:SetWeather(state_.world.weather)
    if timeTick.day_ended then
        if not QuestManager.IsActive(state_, "MQ_06") then
            doFinishDay({ force = true })
        end
        return
    end

    -- 2. 主角逻辑更新与坐标同步
    player_:Update(dt)
    playerPos = player_:GetPosition()
    GameState.SetPlayerPos(state_, playerPos.x, playerPos.y, playerPos.z, player_:GetYaw())

    -- 3. 任务倒计时与玩法控制器更新
    local qTick = QuestManager.Update(state_, dt)
    if stallGameplay_ ~= nil then
        stallGameplay_:OnQuestTickResult(qTick)
    end

    interaction_:Update(dt, playerPos)
    if stallGameplay_ ~= nil then
        stallGameplay_:Update(dt, playerPos)
    end
    if startupGameplay_ ~= nil then
        startupGameplay_:Update(dt, playerPos)
    end

    -- 同步屏外方向指示器（弹窗或过场运镜期间隐藏）
    if worldOverlay_ ~= nil and type(worldOverlay_.SetTrackedNavTarget) == "function" then
        if modalActive or eraFlyoverLock_ or testPresetFreeze_ then
            worldOverlay_:SetTrackedNavTarget(nil)
        else
            local tPos = QuestManager.GetTrackedTargetPos(state_)
            local tQuest = QuestManager.GetTrackedQuest(state_)
            if tPos ~= nil then
                worldOverlay_:SetTrackedNavTarget(Vector3(tPos.x or 0.0, tPos.y or 0.0, tPos.z or 0.0), tQuest and tQuest.title or "目标")
            else
                worldOverlay_:SetTrackedNavTarget(nil)
            end
        end
    end

    -- 4. 节流刷新 HUD（0.18s）与定期自动存档（25s）
    hudRefreshTimer_ = hudRefreshTimer_ + dt
    if hudRefreshTimer_ >= 0.18 then
        hudRefreshTimer_ = 0.0
        refreshHUD()
    end

    autoSaveTimer_ = autoSaveTimer_ + dt
    if autoSaveTimer_ >= 25.0 then
        autoSaveTimer_ = 0.0
        SaveManager.SaveRun(state_, 1)
    end
end

---@param _eventType string
---@param eventData PostUpdateEventData
function HandlePostUpdate(_eventType, eventData)
    if not initialized_ then
        return
    end
    local dt = math.min(0.05, eventData["TimeStep"]:GetFloat())
    if dt <= 0.0 then
        return
    end

    -- 严格顺序：先更新 ThirdPersonCamera，再更新 WorldOverlay，彻底消除 1 帧气泡漂移！
    if player_ ~= nil then
        player_:PostUpdate(dt)
        if worldOverlay_ ~= nil then
            worldOverlay_:PostUpdate(dt, player_:GetCamera(), player_:GetCameraNode())
        end
    end
end

-- ============================================================================
-- 6. 非侵入式真实玩家 Bot 观察与输入钩子 (_G.__BOT_API)
--    严禁修改任何游戏本体逻辑、数值、碰撞或 UI 行为；仅提供只读快照与真实玩家输入代理
-- ============================================================================

---@param widgetId string
---@return boolean ok, string reason
local function botClickWidget(widgetId)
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

    local w = state_ and state_.world or {}
    local r = state_ and state_.resources or {}
    local bld = state_ and state_.buildings or {}
    local su = state_ and state_.startup or {}
    local qStore = state_ and state_.quests or {}

    return {
        initialized = initialized_,
        pos = { x = pos.x, y = pos.y, z = pos.z },
        yaw = player_ ~= nil and player_:GetYaw() or 0.0,
        cameraYaw = player_ ~= nil and player_.cameraYaw_ or 0.0,
        cameraPitch = player_ ~= nil and player_.cameraPitch_ or 0.0,
        cameraMode = player_ ~= nil and player_:GetCameraMode() or "unknown",
        cameraOverride = player_ ~= nil and player_.cameraOverride_ == true or false,
        flyoverActive = player_ ~= nil and player_:IsFlyoverActive() or false,
        eraFlyoverUiLocked = eraFlyoverLock_,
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
        } or nil,
        trackedTargetPos = trackedPos,
        guidedTargetPos = guidedPos,
        tempNavTarget = tempPos ~= nil and { x = tempPos.x, y = tempPos.y, z = tempPos.z, label = tempLabel } or nil,
        questStates = questStates,
        questProgress = questProgress,

        year = state_ and state_.year or 2015,
        eraYear = w.era_year or 2015,
        eraGroup = w.era_group or "",
        day = w.day or 1,
        hour = w.hour or 0.0,
        weather = w.weather or "clear",
        paused = w.paused == true,

        cash = r.cash or 0.0,
        reputation = r.reputation or 0.0,
        stamina = r.stamina or 0.0,
        blueprint = r.blueprint or 0,
        mood = r.mood or 0.0,

        stallLevel = bld.stall_level or 0,
        stallStock = bld.stall_stock or 0,
        stallCashbox = bld.stall_cashbox or 0.0,
        stallTodaySales = bld.stall_today_sales or 0,
        stallTodayRevenue = bld.stall_today_revenue or 0.0,
        critStreak = state_ and state_.stall and state_.stall.crit_streak or 0,
        maxCritStreak = state_ and state_.stall and state_.stall.max_crit_streak or 0,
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
            anyOpen = qsOpen or cmOpen or nmOpen or emOpen,
        },
        hudVisible = minimalHud_ ~= nil and (minimalHud_.visible_ == true) and minimalHud_:GetWidget():IsVisible() or false,
        hudNoticeVisible = minimalHud_ ~= nil and minimalHud_.noticeBar_:IsVisible() or false,
        hudNoticeText = minimalHud_ ~= nil and tostring(minimalHud_.noticeLabel_.props.text or "") or "",
        hudActionVisible = minimalHud_ ~= nil and minimalHud_.actionBtn_:IsVisible() or false,
        hudActionLabel = minimalHud_ ~= nil and tostring(minimalHud_.actionMainLabel_.props.text or "") or "",
        hudGoldenZoneVisible = minimalHud_ ~= nil and minimalHud_.actionGoldenZone_:IsVisible() or false,
        hudBottomDockVisible = minimalHud_ ~= nil and minimalHud_.bottomDock_:IsVisible() or false,
        hudStartupPillVisible = minimalHud_ ~= nil and minimalHud_.startupPill_ ~= nil and minimalHud_.startupPill_:IsVisible() or false,
        hudStaminaText = minimalHud_ ~= nil and tostring(minimalHud_.staminaLabel_.props.text or "") or "",
        hudWeatherText = minimalHud_ ~= nil and tostring(minimalHud_.weatherLabel_.props.text or "") or "",
        hudTopActionLabel = minimalHud_ ~= nil and tostring(minimalHud_.jumpDuskLabel_.props.text or "") or "",
        hudSummaryWeatherLabel = state_ ~= nil and tostring(GameState.GetHudSummary(state_).weather_label or "") or "",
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

_G.__BOT_API = {
    GetSnapshot = botGetSnapshot,

    ---@param regretId? string
    ---@param originConfig? { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] }
    ---@return boolean ok, string reason
    StartNewGame = function(regretId, originConfig)
        if quickStart_ == nil or not quickStart_:IsOpen() then
            return false, "quickStart_not_open"
        end
        if type(originConfig) == "table" and type(quickStart_.SetOriginSelection) == "function" then
            quickStart_:SetOriginSelection(originConfig)
        end
        if type(regretId) == "string" and regretId ~= "" then
            for i, item in ipairs(quickStart_.regrets_ or {}) do
                if item.id == regretId then
                    botClickWidget("regret_opt_" .. tostring(i))
                    break
                end
            end
        end
        local okStart, reasonStart = botClickWidget("quickstart_btn_start")
        if okStart and contextModal_ ~= nil and contextModal_:IsOpen() and contextModal_:GetMode() == "confirm_dialog" then
            return botClickWidget("confirm_btn_ok")
        end
        return okStart, reasonStart
    end,

    ---@return boolean ok, string reason
    ContinueGame = function()
        if quickStart_ == nil or not quickStart_:IsOpen() then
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
        -- 左手 Y-Up：cameraForward = (sin(yaw), 0, cos(yaw)), cameraRight = (cos(yaw), 0, -sin(yaw))
        local mz = wx * s + wz * c
        local mx = wx * c - wz * s
        player_:SetMoveInput(mx, mz, isRun ~= false)
        return true, nil
    end,

    StopMove = function()
        if player_ ~= nil then
            player_:SetMoveInput(0.0, 0.0, false)
        end
    end,

    ---@return boolean
    PressInteract = function()
        if interaction_ == nil then
            return false
        end
        return interaction_:TriggerCurrentAction() == true
    end,

    ---@param px number
    ---@param py number
    ---@param bypassUIFilter? boolean
    ---@return table
    TapScreen = function(px, py, bypassUIFilter)
        if interaction_ == nil or player_ == nil or octree_ == nil then
            return { handled = false, reason = "not_ready" }
        end
        local modalOpen = inputBridge_ ~= nil and inputBridge_:IsModalOpen() or false
        if modalOpen and not bypassUIFilter then
            return { handled = false, blockedByModal = true }
        end
        local overUI = InputBridge.IsOverUI(px, py)
        if overUI and not bypassUIFilter then
            return { handled = false, blockedByUI = true, overUI = true }
        end
        local res = interaction_:HandleScreenTap(px, py, player_:GetCamera(), octree_)
        if res == nil then
            return { handled = false, overUI = overUI }
        end
        res.overUI = overUI
        return res
    end,

    ---@param name string
    ---@return boolean ok, string reason
    TriggerHudButton = function(name)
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
                for _, nid in ipairs({ "phone_btn_close", "neg_btn_finish", "travel_btn_close", "narrative_btn_close" }) do
                    local ok, reason = botClickWidget(nid)
                    if ok then
                        return true, reason
                    end
                end
                narrativeModal_:Close(true)
                return true, "narrativeModal:Close"
            elseif contextModal_ ~= nil and contextModal_:IsOpen() then
                for _, cid in ipairs({ "modal_btn_close", "modal_btn_next_day", "era_banner_btn_go", "wrapup_btn_explore", "confirm_btn_cancel", "life_btn_close", "annual_report_btn_close", "meta_btn_close", "settings_btn_close" }) do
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
        if contextModal_ == nil or not contextModal_:IsOpen() or state_ == nil then
            return false, "modal_not_open"
        end
        local mode = contextModal_:GetMode()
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
        local packs = StallService.GetSupplyPacks(state_)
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
        if inputBridge_ ~= nil and type(inputBridge_.callbacks_.onQuestPanelKey) == "function" then
            inputBridge_.callbacks_.onQuestPanelKey()
            return true
        end
        return false
    end,

    ---@return boolean
    PressEscape = function()
        if inputBridge_ ~= nil and type(inputBridge_.callbacks_.onEscapeKey) == "function" then
            inputBridge_.callbacks_.onEscapeKey()
            return true
        end
        return false
    end,

    ---@param yaw number
    SetCameraYaw = function(yaw)
        if player_ == nil then
            return
        end
        local targetYaw = tonumber(yaw) or 0.0
        local delta = targetYaw - (player_.cameraYaw_ or 0.0)
        player_:AddCameraLook(delta, 0.0)
    end,

    ---@return table
    GetRaw = function()
        return {
            scene = scene_,
            octree = octree_,
            street = street_,
            atmosphere = atmosphere_,
            vfx = vfx_,
            player = player_,
            npcs = npcs_,
            guide = guide_,
            interaction = interaction_,
            stallGameplay = stallGameplay_,
            startupGameplay = startupGameplay_,
            state = state_,
            uiRoot = uiRoot_,
            inputBridge = inputBridge_,
            worldOverlay = worldOverlay_,
            minimalHud = minimalHud_,
            quickStart = quickStart_,
            contextModal = contextModal_,
            narrativeModal = narrativeModal_,
            endingModal = endingModal_,
        }
    end,
}
