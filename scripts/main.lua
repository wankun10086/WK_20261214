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
local MemoryService = require("core.MemoryService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local EraSynergyService = require("core.EraSynergyService")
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
local InteractiveNarratives = require("data.interactive_narratives")
local StoryEraSlices = require("data.story_era_slices")
local TestHarness = require("dev.TestHarness")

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
local ModalStack = require("ui.ModalStack")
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
---@type boolean|nil
local fastStoryOverride_ = nil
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
    theater = "剧场",
    era_flyover = "跨年",
}

---@type fun()
local openStartupDashboard
---@type fun()
local openTermSheetModal
---@type fun()
local openBankruptcyModal
---@type fun()
local openStartupMenuRouter
---@type fun(initialTab?: string, preserveLock?: boolean)
local openMetaGallery
---@type fun()
local openSettingsModal
---@type fun(feedOrId?: string|table)
local openPhoneFeedModal
---@type fun(scenarioOrId?: string|table)
local openNegotiationModal
---@type fun()
local openFastTravelModal
---@type fun(st: table, notifyUnlock?: boolean)
local syncWorldDistrictsAndEra
---@type fun(kind: string, text?: string)
local pushLiveDanmaku
---@type fun(title?: string, onDone?: fun(picked?: boolean, cardId?: string), opts?: table): boolean
local openSynergyDraftModal
---@type fun()
local checkPostStateMilestones
---@type table<string, integer>
local danmakuCursor_ = {}
---@type fun()
local registerOuterDistrictInteractions
---@type fun(): string
local buildMetaSummaryText
---@type fun(): table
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
    ---@type table<string, any>
    local hudSum = GameState.GetHudSummary(state_) or {}
    local tracked = QuestManager.GetTrackedQuest(state_)
    local trackedView = nil
    local timedView = nil

    if tracked ~= nil then
        local effObjType = tracked.objective_type
        local effTargetId = tracked.target_id
        local effTargetPos = tracked.target_pos
        if type(tracked.sub_objectives) == "table" and type(tracked.active_sub_index) == "number" then
            local activeSub = tracked.sub_objectives[tracked.active_sub_index]
            if type(activeSub) == "table" then
                effObjType = activeSub.objective_type or effObjType
                effTargetId = activeSub.target_id or effTargetId
                effTargetPos = activeSub.target_pos or effTargetPos
            end
        end
        local dist = nil
        local isOuterTarget = false
        if effTargetPos ~= nil then
            local tx = tonumber(effTargetPos.x) or 0.0
            local tz = tonumber(effTargetPos.z) or 0.0
            if math.abs(tx) > 29.0 or tz > 29.0 then
                isOuterTarget = true
            end
            if player_ ~= nil then
                local p = player_:GetPosition()
                local dx = tx - p.x
                local dz = tz - p.z
                dist = math.sqrt(dx * dx + dz * dz)
            end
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
        local readyEra = (effObjType == "move" and effTargetId == "LM_A5_monument")
            or (tracked.objective_type == "move" and tracked.target_id == "LM_A5_monument")
            or (tracked.quest_id == "MQ_10")
            or (tracked.quest_id == "MQ08_09")
            or (tracked.quest_id == "MQ20_09")
            or (tracked.quest_id == "MQ24_08")
        trackedView = {
            title = tracked.title,
            hint = tracked.short_hint,
            progressText = tracked.progress_text,
            tag = tag,
            distance = dist,
            readyEra = readyEra,
            objectiveType = effObjType,
            targetPos = effTargetPos,
            isOuterTarget = isOuterTarget,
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
    ---@type table|nil
    local su = type(state_.startup) == "table" and state_.startup or nil
    ---@type table|nil
    local db = type(state_.debt_and_buffs) == "table" and state_.debt_and_buffs or nil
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
    local calcUnread = NarrativeTheaterService.GetUnreadFeedCount(state_)
    if calcUnread > phoneUnread then
        phoneUnread = calcUnread
        state_.phone_unread = phoneUnread
    end
    if type(minimalHud_.SetEraYear) == "function" then
        minimalHud_:SetEraYear(hudSum.year)
    end
    if type(minimalHud_.SetUnreadFeedCount) == "function" then
        minimalHud_:SetUnreadFeedCount(phoneUnread)
    end
    local unlockedDistrictCount = 0
    if type(state_.world) == "table" and type(state_.world.unlocked_districts) == "table" then
        local ud = state_.world.unlocked_districts
        if ud.west == true then unlockedDistrictCount = unlockedDistrictCount + 1 end
        if ud.east == true then unlockedDistrictCount = unlockedDistrictCount + 1 end
        if ud.north == true then unlockedDistrictCount = unlockedDistrictCount + 1 end
    end
    local synMult = 1.0
    local synEmptySlots = 0
    ---@type string|nil
    local synComboName = nil
    local deckView = EraSynergyService.GetDeckView(state_)
    if type(deckView) == "table" then
        local m = type(deckView.multipliers) == "table" and deckView.multipliers or {}
        synMult = math.max(1.0, tonumber(m.flywheel_mult) or 1.0, tonumber(m.stall_price_mult) or 1.0)
        local maxSlots = math.floor(tonumber(deckView.max_slots) or 0)
        local eqCnt = math.floor(tonumber(deckView.equipped_count) or 0)
        synEmptySlots = math.max(0, maxSlots - eqCnt)
        if type(m.headline_combo_label) == "string" and m.headline_combo_label ~= "" then
            synComboName = m.headline_combo_label
        elseif type(deckView.active_combos) == "table" and type(deckView.active_combos[1]) == "table" then
            synComboName = deckView.active_combos[1].name
        end
    end
    if type(minimalHud_.SetSynergyPillState) == "function" then
        minimalHud_:SetSynergyPillState(synMult, synEmptySlots, synComboName)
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
        phoneQuestHighlight = (trackedView ~= nil and trackedView.objectiveType == "phone_feed"),
        travelQuestHighlight = (trackedView ~= nil and trackedView.isOuterTarget == true),
        unlockedDistrictCount = unlockedDistrictCount,
        timedCommission = timedView,
        synergyMult = synMult,
        synergyEmptySlots = synEmptySlots,
        synergyComboName = synComboName,
    } --[[@as MinimalHUDStateView]])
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

---@type fun(opts?: table)
local openEndingReceipt
---@type fun(eraKey: string, cfg?: table, onChosen?: fun(opt: table))
local openEraChoice
---@type fun(): boolean
local openEraPocketModal
---@type fun(spec: table, onDone?: fun(res: any, comp: any), onCancel?: fun())
local openSceneTheater
---@type fun()
local openSynergyDeckModal
---@type fun(year?: integer, onDone?: fun())
local openBlackSwan

--- 统一将 3D 铁板弧形火候环与右下 3 键铁板手艺条同步到 WorldOverlay 与 MinimalHUD
---@param arcState table|nil
local function syncCookBarAndArc(arcState)
    if worldOverlay_ ~= nil and type(worldOverlay_.SetGriddleArcState) == "function" then
        worldOverlay_:SetGriddleArcState(arcState)
    end
    if minimalHud_ ~= nil and type(minimalHud_.SetCookBarState) == "function" then
        if type(arcState) == "table" and arcState.visible == true then
            local payload = {}
            for k, v in pairs(arcState) do
                payload[k] = v
            end
            payload.onCookAction = function(kind)
                if stallGameplay_ ~= nil then
                    stallGameplay_:TriggerCookAction(kind --[[@as "topping"|"sauce"|"flip"|"auto"]])
                end
            end
            minimalHud_:SetCookBarState(payload)
        else
            minimalHud_:SetCookBarState({ visible = false })
        end
    end
end

--- 判断剧场是否为 66% 透视 3D 宽银幕并切入过肩镜头（序幕/纯旁白全屏剧场与截图预设跳过）
---@param spec table|nil
local function enterTheaterCameraForSpec(spec)
    if testPresetFreeze_ or player_ == nil or type(player_.EnterTheaterCamera) ~= "function" or type(spec) ~= "table" then
        return
    end
    local idStr = tostring(spec.id or "")
    if spec.fullScreen == true or spec.layout == "centered"
        or spec.kind == "prologue"
        or string.sub(idStr, 1, 14) == "SCENE_PROLOGUE" then
        return
    end
    local npcId = spec.npc_id or spec.npcId or spec.speakerNpcId
    if (type(npcId) ~= "string" or npcId == "") and type(spec.beats) == "table" and type(spec.beats[1]) == "table" then
        local b1 = spec.beats[1]
        npcId = b1.npc_id or b1.npcId or b1.speakerNpcId
        if (type(npcId) ~= "string" or npcId == "") and type(b1.portraitKey) == "string" and string.sub(b1.portraitKey, 1, 4) == "npc_" then
            npcId = string.sub(b1.portraitKey, 5)
        end
    end
    if (type(npcId) ~= "string" or npcId == "") and type(spec.portraitKey) == "string" and string.sub(spec.portraitKey, 1, 4) == "npc_" then
        npcId = string.sub(spec.portraitKey, 5)
    end
    local targetPos = nil
    if type(npcId) == "string" and npcId ~= "" and npcs_ ~= nil and type(npcs_.GetNpcNode) == "function" then
        local n = npcs_:GetNpcNode(npcId)
        if n ~= nil then
            targetPos = n.position
        end
    end
    if targetPos == nil then
        local p = player_:GetPosition()
        local yawRad = math.rad(player_:GetYaw() or 0.0)
        targetPos = Vector3(p.x + math.sin(yawRad) * 3.0, p.y, p.z + math.cos(yawRad) * 3.0)
    end
    player_:EnterTheaterCamera(targetPos)
end

local function exitTheaterCameraSafe()
    if player_ ~= nil and type(player_.ExitTheaterCamera) == "function" then
        player_:ExitTheaterCamera()
    end
end

--- 统一复位全部浮层队列、ModalStack、WorldOverlay、3 键铁板条与过肩剧场镜头（P0-01 / P1-01）
local function resetAllUiAndModals()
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
    if quickStart_ ~= nil and quickStart_:IsOpen() then
        quickStart_:Hide()
    end
    ModalStack.GetDefault():ClearAll()
    if inputBridge_ ~= nil and type(inputBridge_.ClearModalLocks) == "function" then
        inputBridge_:ClearModalLocks()
    end
    if worldOverlay_ ~= nil then
        worldOverlay_:ClearAll()
    end
    syncCookBarAndArc(nil)
    exitTheaterCameraSafe()
end

---@param st? table
---@return boolean
local function isFastStoryMode(st)
    if fastStoryOverride_ ~= nil then
        return fastStoryOverride_ == true
    end
    return NarrativeTheaterService.IsFastStoryMode(st or state_)
end

local function pushEraBreakingNewsIfAny()
    if state_ == nil or minimalHud_ == nil or type(minimalHud_.PushBreakingNews) ~= "function" then
        return
    end
    local ticker = NarrativeTheaterService.GetBreakingNewsTicker(state_)
    if type(ticker) == "table" and type(ticker.text) == "string" and ticker.text ~= "" then
        local eraTag = string.format("%d 时代快讯", math.floor(tonumber(ticker.eraYear) or tonumber(state_.year) or 2015))
        if ticker.isCallback then
            eraTag = "因你而变 · " .. eraTag
        end
        minimalHud_:PushBreakingNews(ticker.text, eraTag, 4.5)
    end
end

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
        exitTheaterCameraSafe()
        syncCookBarAndArc(nil)
        if minimalHud_ ~= nil then
            minimalHud_:SetContextAction(nil)
            minimalHud_:SetVisible(false)
        end
        ModalStack.GetDefault():Push("era_flyover", { hideHud = true, lockInput = true, allowEsc = false })
    else
        ModalStack.GetDefault():Pop("era_flyover")
        if minimalHud_ ~= nil and not (quickStart_ ~= nil and quickStart_:IsOpen()) then
            minimalHud_:SetContextAction(nil)
            minimalHud_:SetVisible(true)
        end
    end
end

--- 将一份 GameState 全量同步到 3D 世界、NPC、玩法控制器与 HUD
---@param newState table
---@param syncPlayerPos? boolean
local function bindGameState(newState, syncPlayerPos)
    state_ = newState
    eraFlyoverLock_ = false
    ModalStack.GetDefault():Pop("era_flyover")
    worldOverlay_:ClearAll()
    syncCookBarAndArc(nil)
    exitTheaterCameraSafe()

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
                state_.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(state_)
                if minimalHud_ ~= nil and type(minimalHud_.SetEraYear) == "function" then
                    minimalHud_:SetEraYear(toYear)
                end
            end
            contextModal_:ShowEraBanner({
                eraYear = toYear,
                headline = eraInfo.screen_title or eraInfo.headline or "2018 · 30秒上热门 · 爆单满街",
                subtitle = eraInfo.subtitle or eraInfo.headline or "2015 里程碑已刻入南门纪念碑 · 探店博主阿柒携补光灯登场！",
            }, function()
                if street_ ~= nil and type(street_.SyncOfficeStageVisuals) == "function" then
                    street_:SyncOfficeStageVisuals(state_)
                end
                if state_ ~= nil and (not isFastStoryMode(state_)) then
                    local aiSt = NarrativeTheaterService.GetAiAutoReplyState(state_)
                    if type(aiSt) == "table" and aiSt.enabled == true then
                        NarrativeTheaterService.TriggerAiAutoReplyTick(state_)
                    end
                end
                refreshHUD()
                pushEraBreakingNewsIfAny()
                SaveManager.SaveRun(state_, 1)
                local function finishChain()
                    if type(onContinue) == "function" then
                        onContinue()
                    end
                end
                -- 非 Bot / 正常叙事模式下，改为有序串行队列：犹大 -> 时代黑天鹅(2020/2023) -> 2030 AI 拆穿 -> 时代三选一发牌，彻底杜绝互吞！
                -- BLACK_SWAN_2018 延后至 MQ_02_02 爆单后触发，不再在刚跨 2018 第一秒强弹打断探索。
                if state_ ~= nil and (not isFastStoryMode(state_)) and eraInfo.isFinale2035 ~= true then
                    ---@type (fun(nextStep: fun()))[]
                    local steps = {}
                    if toYear >= 2020 and toYear <= 2025 and NarrativeTheaterService.ShouldTriggerJudas2021(state_) then
                        table.insert(steps, function(nextStep)
                            local jSpec = NarrativeTheaterService.BuildJudas2021Scene(state_)
                            if type(jSpec) == "table" then
                                openSceneTheater(jSpec, nextStep, nextStep)
                            else
                                nextStep()
                            end
                        end)
                    end
                    if (toYear == 2020 or toYear == 2023)
                        and (not NarrativeTheaterService.HasDoneBlackSwan(state_, toYear)) then
                        table.insert(steps, function(nextStep)
                            openBlackSwan(toYear, nextStep)
                        end)
                    end
                    if toYear >= 2030 and NarrativeTheaterService.ShouldTriggerAiExposed2030(state_) then
                        table.insert(steps, function(nextStep)
                            local aiSpec = NarrativeTheaterService.BuildAiExposed2030Scene(state_)
                            if type(aiSpec) == "table" then
                                openSceneTheater(aiSpec, nextStep, nextStep)
                            else
                                nextStep()
                            end
                        end)
                    end
                    if toYear == 2018 or toYear == 2020 or toYear == 2023 then
                        local eraDraftFlag = "synergy_draft_era_" .. tostring(toYear)
                        if not GameState.HasFlag(state_, eraDraftFlag) then
                            table.insert(steps, function(nextStep)
                                if state_ == nil or GameState.HasFlag(state_, eraDraftFlag) then
                                    nextStep()
                                    return
                                end
                                GameState.SetFlag(state_, eraDraftFlag, true)
                                local opened = openSynergyDraftModal(
                                    string.format("%d 新纪元风口 · 商业词条三选一", toYear),
                                    function() nextStep() end
                                )
                                if not opened then
                                    nextStep()
                                end
                            end)
                        end
                    end
                    if #steps > 0 then
                        local idx = 0
                        local function runNextStep()
                            idx = idx + 1
                            local fn = steps[idx]
                            if type(fn) == "function" then
                                fn(runNextStep)
                            else
                                finishChain()
                            end
                        end
                        runNextStep()
                        return
                    end
                end
                finishChain()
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
            -- 正常游玩下取消 MQ_02_01 拦腰打断的阶段收束弹窗，让 2018 短视频体验一气呵成；Bot 模式保留原路径零回归
            if state_ ~= nil and (not isFastStoryMode(state_)) then
                if minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("阿柒探店特写引爆同城流量！继续营业或前往 2018 网红直播台开播！", 4.0)
                end
                pushLiveDanmaku("fever", "阿柒探店爆单! 南门冷面冲上同城榜一")
                refreshHUD()
                return
            end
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
                if stallGameplay_ ~= nil then
                    stallGameplay_:SyncFromState()
                end
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                if state_ ~= nil then
                    syncWorldDistrictsAndEra(state_, true)
                    if street_ ~= nil and type(street_.SyncOfficeStageVisuals) == "function" then
                        street_:SyncOfficeStageVisuals(state_)
                    end
                end
                if startupGameplay_ ~= nil and player_ ~= nil then
                    startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
                end
                syncingState_ = false
            end
            refreshHUD()
            checkPostStateMilestones()
        end,
        onLiveDanmaku = function(kind, text)
            pushLiveDanmaku(kind, text)
        end,
        openNpcArc = function(npcId, sceneId)
            if state_ == nil or isFastStoryMode(state_) then
                return
            end
            local arcSpec = NarrativeTheaterService.BuildNpcArcScene(state_, npcId, sceneId)
            if type(arcSpec) ~= "table" then
                return
            end
            openSceneTheater(arcSpec, function(_, comp)
                if minimalHud_ ~= nil and type(comp) == "table" and type(comp.msg) == "string" and comp.msg ~= "" then
                    minimalHud_:ShowNotice("人物剧场完成 · " .. comp.msg, 3.4)
                end
                pushEraBreakingNewsIfAny()
            end)
        end,
        openNegotiation = function(scenarioId)
            if type(openNegotiationModal) == "function" then
                openNegotiationModal(scenarioId)
            end
        end,
        onTrigger2020LuVisit = function()
            if stallGameplay_ ~= nil and type(stallGameplay_.Trigger2020LuZhiyuanVisit) == "function" then
                stallGameplay_:Trigger2020LuZhiyuanVisit()
            end
        end,
        onPromptAiReplyTemptation = function(_reason)
            if state_ == nil or isFastStoryMode(state_) then
                return
            end
            local curYr = math.floor(tonumber(state_.year) or 2015)
            if curYr < 2023 then
                return
            end
            local aiSt = NarrativeTheaterService.GetAiAutoReplyState(state_)
            if type(aiSt) == "table" and aiSt.enabled == true then
                return
            end
            local flagKey = "ai_temptation_prompted_" .. tostring(curYr)
            if GameState.HasFlag(state_, flagKey) then
                return
            end
            GameState.SetFlag(state_, flagKey, true)
            if minimalHud_ ~= nil then
                minimalHud_:ShowNotice("高强度算力太耗神？右滑手机顶栏可开启【AI代回 · 省 20% 体力消耗】！", 4.4)
            end
            if type(openPhoneFeedModal) == "function" then
                openPhoneFeedModal("feed_2023_ai_opc")
            end
        end,
        onMemoryPostcard = function(info)
            if type(info) ~= "table" then
                return
            end
            if minimalHud_ ~= nil then
                local titleStr = tostring(info.title or "2030 时光明信片")
                local subStr = tostring(info.subtitle or "愿你不忘当年铁板初燃的温度。")
                minimalHud_:ShowNotice(titleStr .. " · " .. subStr, 4.6)
                if type(minimalHud_.PushBreakingNews) == "function" then
                    minimalHud_:PushBreakingNews(subStr, titleStr, 4.8)
                end
            end
            if state_ ~= nil then
                SaveManager.SaveRun(state_, 1)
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
        onGriddleArcChanged = function(arcState)
            syncCookBarAndArc(arcState)
        end,
        onSilentCookingDeed = function(deedId, _detail)
            if state_ == nil then
                return
            end
            refreshHUD()
            SaveManager.SaveRun(state_, 1)
            if (not isFastStoryMode(state_)) and type(deedId) == "string" and deedId ~= "" then
                local deedSpec = NarrativeTheaterService.BuildSilentDeedScene(state_, deedId)
                if type(deedSpec) == "table" then
                    openSceneTheater(deedSpec)
                end
            end
        end,
        showDialogueModal = function(spec, onPick, onClose)
            if contextModal_ ~= nil then
                enterTheaterCameraForSpec(spec)
                contextModal_:ShowDialogueModal(spec, function(opt)
                    exitTheaterCameraSafe()
                    if type(onPick) == "function" then
                        onPick(opt)
                    end
                end, function()
                    exitTheaterCameraSafe()
                    if type(onClose) == "function" then
                        onClose()
                    end
                end)
            end
        end,
        openOutpost2027 = function(onDone)
            if state_ == nil or isFastStoryMode(state_) or MemoryService.HasPlayedScene(state_, "SCENE_2027_OUTPOST") then
                if type(onDone) == "function" then
                    onDone()
                end
                return
            end
            local spec = NarrativeTheaterService.BuildOutpost2027Scene(state_)
            openSceneTheater(spec, function()
                pushEraBreakingNewsIfAny()
                if type(onDone) == "function" then
                    onDone()
                end
            end, onDone)
        end,
        onFinale2035 = function()
            if type(openEndingReceipt) ~= "function" then
                return
            end
            if state_ ~= nil and (not isFastStoryMode(state_)) and (not MemoryService.HasPlayedScene(state_, "SCENE_EPILOGUE_2035")) then
                local epiSpec = NarrativeTheaterService.BuildEpilogue2035Scene(state_)
                openSceneTheater(epiSpec, function()
                    openEndingReceipt({ isFinale2035 = true, markFinished = true })
                end, function()
                    openEndingReceipt({ isFinale2035 = true, markFinished = true })
                end)
            else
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

    -- 同步 3D 街区外观、6 大篇章独立场景、电影光影、环境氛围粒子、差异化 NPC 群像与主角换装
    local eraYear = (state_.world and state_.world.era_year) or state_.year or 2015
    if type(street_.SetCoreDistrictFocusMode) == "function" then
        street_:SetCoreDistrictFocusMode(true)
    end
    street_:SyncFromState(state_)
    if type(street_.SwitchChapterEnvironment) == "function" then
        street_:SwitchChapterEnvironment(eraYear)
    end
    if type(street_.SyncOfficeStageVisuals) == "function" then
        street_:SyncOfficeStageVisuals(state_)
    end
    syncWorldDistrictsAndEra(state_, false)
    registerOuterDistrictInteractions()
    atmosphere_:SetWeather(state_.world.weather)
    if type(atmosphere_.ApplyEraAtmosphere) == "function" then
        atmosphere_:ApplyEraAtmosphere(eraYear, state_.world.hour)
    else
        atmosphere_:SetTimeOfDay(state_.world.hour)
        atmosphere_:SetEraLightTint(eraYear)
    end
    atmosphere_:SetStallBoost(state_.buildings.stall_level)
    atmosphere_:SetOfficeAlert(state_.startup and state_.startup.runway_alert == true)
    npcs_:SetEra(eraYear)
    if type(npcs_.ApplyEraVisuals) == "function" then
        npcs_:ApplyEraVisuals(eraYear)
    end
    if type(player_.ApplyEraOutfit) == "function" then
        player_:ApplyEraOutfit(eraYear)
    end
    npcs_:SetParttimeHelperActive(state_.buildings.has_parttime_helper == true)
    npcs_:SetZhouZijieAtOffice(state_.buildings.office_rented == true)
    npcs_:SetLaoZhouAtTeaCorner(QuestManager.IsCompleted(state_, "MQ_02"))
    npcs_:SetChenXiaomanHired(QuestManager.IsCompleted(state_, "SQ_04"))
    vfx_:SetGrillSmokeActive(state_.buildings.stall_level >= 1)
    vfx_:SetRainActive(state_.world.weather == "rain")
    if type(vfx_.SetEraAmbientVfx) == "function" then
        vfx_:SetEraAmbientVfx(eraYear)
    end
    if type(vfx_.SetEraBgm) == "function" then
        vfx_:SetEraBgm(eraYear)
    end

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

---@param opts? { isFinale2035?: boolean, markFinished?: boolean, skipMeta?: boolean, initialTab?: string }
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
    local startYr = math.floor(tonumber(state_.start_year) or 2015)
    endingModal_:Show({
        evaluation = eval,
        isFinale2035 = isFinale,
        initialTab = cfg.initialTab,
        stateSummary = {
            startYear = startYr,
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
                title = isFinale and string.format("开启 %d 新周目？", startYr) or string.format("重回 %d 开新局？", startYr),
                message = string.format("将离开当前 3D 街区并返回 %d 毕业广场建档界面。确定要重回当年吗？", startYr),
                confirmText = isFinale and "确认开启新周目" or string.format("确认重回 %d", startYr),
                cancelText = "留在当前街区",
                confirmVariant = "danger",
                preserveModalLockOnCancel = true,
                onConfirm = proceed,
            })
        end,
        onRestart = function()
            testPresetFreeze_ = false
            setEraFlyoverLock(false)
            resetAllUiAndModals()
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
    if not isFastStoryMode(state_) then
        local aiSt = NarrativeTheaterService.GetAiAutoReplyState(state_)
        if type(aiSt) == "table" and aiSt.enabled == true then
            NarrativeTheaterService.TriggerAiAutoReplyTick(state_)
        end
    end
    atmosphere_:SetWeather(state_.world.weather)
    local curEraYr = (state_.world and state_.world.era_year) or state_.year or 2015
    if type(atmosphere_.ApplyEraAtmosphere) == "function" then
        atmosphere_:ApplyEraAtmosphere(curEraYr, state_.world.hour)
    else
        atmosphere_:SetTimeOfDay(state_.world.hour)
    end
    atmosphere_:SetOfficeAlert(state_.startup ~= nil and state_.startup.runway_alert == true and not state_.startup.bankrupt_sealed)
    if type(street_.SyncOfficeStageVisuals) == "function" then
        street_:SyncOfficeStageVisuals(state_)
    else
        street_:SetOfficeBankruptSeal(state_.startup ~= nil and state_.startup.bankrupt_sealed == true)
    end
    vfx_:SetRainActive(state_.world.weather == "rain")
    if type(vfx_.SetEraAmbientVfx) == "function" then
        vfx_:SetEraAmbientVfx(curEraYr)
    end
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
        -- 非 Bot 模式：MQ_07 完成后进入自由日触发 2015 时代黑天鹅（补贴一夜清零），不打断开局教学
        if state_ ~= nil and (not isFastStoryMode(state_)) then
            local curYr = math.floor(tonumber(state_.year) or 2015)
            if curYr <= 2017
                and QuestManager.IsCompleted(state_, "MQ_07")
                and (not NarrativeTheaterService.HasDoneBlackSwan(state_, 2015)) then
                openBlackSwan(2015, function()
                    checkPostStateMilestones()
                end)
                return
            end
            checkPostStateMilestones()
        end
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
    local mq04Gate = QuestManager.IsActive(state_, "MQ_04")
        or QuestManager.IsCompleted(state_, "MQ_03")
        or QuestManager.IsActive(state_, "MQ08_03")
        or QuestManager.IsCompleted(state_, "MQ08_02")
        or QuestManager.IsActive(state_, "MQ20_04")
        or QuestManager.IsCompleted(state_, "MQ20_03")
        or QuestManager.IsActive(state_, "MQ24_07")
        or QuestManager.IsCompleted(state_, "MQ24_06")
    local mq07Gate = QuestManager.HasCompletedFirstNight(state_)
        or QuestManager.IsActive(state_, "MQ_07")
        or QuestManager.IsCompleted(state_, "MQ_07")
        or QuestManager.IsCompleted(state_, "MQ08_06")
        or QuestManager.IsActive(state_, "MQ08_07")
        or QuestManager.IsCompleted(state_, "MQ08_07")
        or QuestManager.IsCompleted(state_, "MQ20_06")
        or QuestManager.IsActive(state_, "MQ20_07")
        or QuestManager.IsCompleted(state_, "MQ20_07")
        or QuestManager.IsCompleted(state_, "MQ24_07")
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
                    quickStart_:Show(buildRegretOptions(), hasS, sumS, buildMetaSummaryText(), buildQuickStartExtra())
                end
                contextModal_:Close(false)
                openMetaGallery("shop", preserveLock)
            end
        end,
    })
end

--- 构造「时代风口词条盘」交互回调（供独立弹窗与人生手账蓝图页共用）
---@param onRefreshView fun()
---@return table
local function buildSynergyCallbacks(onRefreshView)
    return {
        onEquipCard = function(cardId, slotIdx)
            if state_ == nil then
                return
            end
            local okEq, msgEq = EraSynergyService.EquipCard(state_, cardId, slotIdx)
            if vfx_ ~= nil and type(vfx_.PlayUiSfx) == "function" then
                vfx_:PlayUiSfx(okEq and "wax_seal" or "ui_tick")
            end
            if minimalHud_ ~= nil and type(msgEq) == "string" and msgEq ~= "" then
                minimalHud_:ShowNotice(msgEq, 2.8)
            end
            if okEq then
                if stallGameplay_ ~= nil then
                    stallGameplay_:SyncFromState()
                end
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                onRefreshView()
            end
        end,
        onUnequipSlot = function(slotIdx)
            if state_ == nil then
                return
            end
            local okUn, msgUn = EraSynergyService.UnequipSlot(state_, slotIdx)
            if vfx_ ~= nil and type(vfx_.PlayUiSfx) == "function" then
                vfx_:PlayUiSfx("ui_tick")
            end
            if minimalHud_ ~= nil and type(msgUn) == "string" and msgUn ~= "" then
                minimalHud_:ShowNotice(msgUn, 2.5)
            end
            if okUn then
                if stallGameplay_ ~= nil then
                    stallGameplay_:SyncFromState()
                end
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                onRefreshView()
            end
        end,
        onUnlockCard = function(cardId)
            if state_ == nil then
                return
            end
            local okUl, msgUl = EraSynergyService.UnlockCard(state_, cardId)
            if vfx_ ~= nil then
                if type(vfx_.PlayUiSfx) == "function" then
                    vfx_:PlayUiSfx(okUl and "wax_seal" or "ui_tick")
                end
                if okUl then
                    vfx_:PlayQuestComplete()
                end
            end
            if minimalHud_ ~= nil and type(msgUl) == "string" and msgUl ~= "" then
                minimalHud_:ShowNotice(msgUl, 2.8)
            end
            if okUl then
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
                onRefreshView()
            end
        end,
    }
end

pushLiveDanmaku = function(kind, text)
    if minimalHud_ == nil or type(minimalHud_.PushBreakingNews) ~= "function" then
        return
    end
    local msg = (type(text) == "string" and text ~= "") and text or nil
    if msg == nil and type(StoryEraSlices) == "table" and type(StoryEraSlices.live_crowd_danmaku) == "table" then
        local key = (type(kind) == "string" and kind ~= "") and kind or "fever"
        local pool = StoryEraSlices.live_crowd_danmaku[key] or StoryEraSlices.live_crowd_danmaku.fever
        if type(pool) == "table" and #pool > 0 then
            local idx = (danmakuCursor_[key] or 0) + 1
            if idx > #pool then
                idx = 1
            end
            danmakuCursor_[key] = idx
            msg = pool[idx]
        end
    end
    if type(msg) == "string" and msg ~= "" then
        minimalHud_:PushBreakingNews(msg, "同城热评", 4.2)
    end
end

openSynergyDraftModal = function(title, onDone, opts)
    if state_ == nil or contextModal_ == nil or type(contextModal_.ShowSynergyDraft) ~= "function" then
        if type(onDone) == "function" then
            onDone(false, nil)
        end
        return false
    end
    local choices = EraSynergyService.DrawDraftChoices(state_, 3)
    if type(choices) ~= "table" or #choices == 0 then
        if type(onDone) == "function" then
            onDone(false, nil)
        end
        return false
    end
    local deckView = EraSynergyService.GetDeckView(state_)
    local cfg = type(opts) == "table" and opts or {}
    contextModal_:ShowSynergyDraft({
        choices = choices,
        deckView = deckView,
        eraYear = math.floor(tonumber(state_.year) or 2015),
        title = title or "时代风口 · 商业词条三选一",
        subtitle = cfg.subtitle or "挑选一枚商业词条装入词条盘，点亮连乘飞轮！",
    }, function(cardId, _card)
        if state_ ~= nil and type(cardId) == "string" and cardId ~= "" then
            local okEq, msgEq = EraSynergyService.EquipCard(state_, cardId)
            if not okEq and type(deckView) == "table" then
                local fallbackSlot = math.max(1, math.floor(tonumber(deckView.max_slots) or 3))
                okEq, msgEq = EraSynergyService.EquipCard(state_, cardId, fallbackSlot)
            end
            if vfx_ ~= nil then
                if type(vfx_.PlayUiSfx) == "function" then
                    vfx_:PlayUiSfx(okEq and "wax_seal" or "ui_tick")
                end
                if okEq then
                    vfx_:PlayQuestComplete()
                end
            end
            if minimalHud_ ~= nil and type(msgEq) == "string" and msgEq ~= "" then
                minimalHud_:ShowNotice(msgEq, 3.2)
            end
            if okEq then
                pushLiveDanmaku("synergy")
                if stallGameplay_ ~= nil then
                    stallGameplay_:SyncFromState()
                end
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
            end
        end
        if type(onDone) == "function" then
            onDone(true, cardId)
        end
    end, function()
        refreshHUD()
        if type(onDone) == "function" then
            onDone(false, nil)
        end
    end)
    return true
end

checkPostStateMilestones = function()
    if state_ == nil or isFastStoryMode(state_) or eraFlyoverLock_ or testPresetFreeze_ then
        return
    end
    if (contextModal_ ~= nil and contextModal_:IsOpen())
        or (narrativeModal_ ~= nil and narrativeModal_:IsOpen())
        or (endingModal_ ~= nil and endingModal_:IsOpen()) then
        return
    end
    -- 1. MQ_05 首次出摊爆单完成 -> 触发首轮商业词条三选一发牌
    if QuestManager.IsCompleted(state_, "MQ_05") and not GameState.HasFlag(state_, "synergy_draft_mq05") then
        GameState.SetFlag(state_, "synergy_draft_mq05", true)
        openSynergyDraftModal("首摊开门红 · 商业词条三选一")
        return
    end
    -- 2. MQ_07 霓虹摊升级完成 -> 触发二轮商业词条三选一发牌
    if QuestManager.IsCompleted(state_, "MQ_07") and not GameState.HasFlag(state_, "synergy_draft_mq07") then
        GameState.SetFlag(state_, "synergy_draft_mq07", true)
        openSynergyDraftModal("升级拓店 · 商业词条三选一")
        return
    end
    -- 3. 2018 黑天鹅挪至 MQ_02_02 爆单之后自然爆发，不再刚跨 2018 第一秒强弹！
    local curYr = math.floor(tonumber(state_.year) or 2015)
    if curYr >= 2018
        and QuestManager.IsCompleted(state_, "MQ_02_02")
        and (not NarrativeTheaterService.HasDoneBlackSwan(state_, 2018)) then
        openBlackSwan(2018)
        return
    end
end

openSynergyDeckModal = function()
    if state_ == nil or contextModal_ == nil then
        return
    end
    local deckView = EraSynergyService.GetDeckView(state_)
    local cbs = buildSynergyCallbacks(function()
        if contextModal_ ~= nil then
            contextModal_:Close(false)
        end
        openSynergyDeckModal()
    end)
    contextModal_:ShowSynergyDeck(deckView, cbs, function()
        refreshHUD()
    end)
end

openBlackSwan = function(year, onDone)
    if state_ == nil then
        if type(onDone) == "function" then
            onDone()
        end
        return
    end
    local targetYr = math.floor(tonumber(year) or tonumber(state_.year) or 2018)
    local spec = NarrativeTheaterService.BuildBlackSwanScene(state_, targetYr)
    if type(spec) ~= "table" then
        if type(onDone) == "function" then
            onDone()
        end
        return
    end
    openSceneTheater(spec, function()
        pushEraBreakingNewsIfAny()
        if type(onDone) == "function" then
            onDone()
        end
    end, onDone)
end

local function openLifePanel(initialTab, initialBlueprintSubTab)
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
    local npcDossiers = {}
    if LifeDimensionService ~= nil and type(LifeDimensionService.GetNpcDossiers) == "function" then
        local okD, ds = pcall(LifeDimensionService.GetNpcDossiers, state_)
        if okD and type(ds) == "table" then
            npcDossiers = ds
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
    local synergyDeck = EraSynergyService.GetDeckView(state_)
    local scars = MemoryService.GetScars(state_)
    local synCbs = buildSynergyCallbacks(function()
        if contextModal_ ~= nil then
            contextModal_:Close(false)
        end
        openLifePanel("blueprint")
    end)
    contextModal_:ShowLifePanel({
        initialTab = initialTab or "overview",
        initialBlueprintSubTab = initialBlueprintSubTab,
        eraYear = state_.year or 2015,
        day = w.day or 1,
        cash = r.cash or 0.0,
        companyCash = su.company_cash or 0.0,
        reputation = r.reputation or 0,
        blueprint = r.blueprint or 0,
        health = r.health or 85,
        mood = r.mood or 75,
        stamina = r.stamina or 100,
        familyRel = fam.parents_rel or r.parents_rel or 65,
        closeNpcCount = closeNpcs,
        ownedHousesCount = ownedHousesCount,
        regret = regretInfo,
        regretProgress = regretProgress,
        blueprintNodes = blueprintNodes,
        synergyDeck = synergyDeck,
        scars = scars,
        dailyQuests = dailyQuests,
        housingOptions = housingOptions,
        npcPerks = npcPerks,
        npcDossiers = npcDossiers,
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
        onEquipSynergyCard = synCbs.onEquipCard,
        onUnequipSynergySlot = synCbs.onUnequipSlot,
        onUnlockSynergyCard = synCbs.onUnlockCard,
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
                openLifePanel("blueprint", "tree")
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
        onTriggerNpcArc = function(npcId, sceneId)
            if state_ == nil then
                return
            end
            local arcSpec = NarrativeTheaterService.BuildNpcArcScene(state_, npcId, sceneId)
            if arcSpec == nil then
                if minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("该人物当前暂无新的专属剧场。", 2.6)
                end
                return
            end
            openSceneTheater(arcSpec, function(_, comp)
                if minimalHud_ ~= nil and type(comp) == "table" and type(comp.msg) == "string" and comp.msg ~= "" then
                    minimalHud_:ShowNotice("人物剧场完成 · " .. comp.msg, 3.4)
                end
                pushEraBreakingNewsIfAny()
            end)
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

openSceneTheater = function(spec, onDone, onCancel)
    if state_ == nil or contextModal_ == nil or type(spec) ~= "table" then
        if type(onDone) == "function" then
            onDone(nil, nil)
        end
        return
    end
    if spec.fastStoryMode == nil then
        spec.fastStoryMode = isFastStoryMode(state_)
    end
    enterTheaterCameraForSpec(spec)
    contextModal_:ShowSceneTheater(spec, function(res)
        exitTheaterCameraSafe()
        local pickedId = nil
        if type(res) == "table" then
            pickedId = res.choiceId or (type(res.choice) == "table" and res.choice.id) or nil
        end
        local comp = NarrativeTheaterService.CompleteScene(state_, spec, pickedId)
        if vfx_ ~= nil then
            vfx_:PlayUiClick()
        end
        if stallGameplay_ ~= nil then
            stallGameplay_:SyncFromState()
        end
        if startupGameplay_ ~= nil then
            startupGameplay_:SyncFromState()
        end
        refreshHUD()
        SaveManager.SaveRun(state_, 1)
        if type(onDone) == "function" then
            onDone(res, comp)
        end
    end, function()
        exitTheaterCameraSafe()
        refreshHUD()
        if type(onCancel) == "function" then
            onCancel()
        end
    end)
end

openEraChoice = function(eraKey, cfg, onChosen)
    if state_ == nil then
        return
    end
    if EraChoiceService.HasChosen(state_, eraKey) then
        return
    end
    local choiceCfg = cfg
    if type(choiceCfg) ~= "table" or type(choiceCfg.beats) ~= "table" or #choiceCfg.beats == 0 then
        choiceCfg = EraChoiceService.GetChoiceConfig(eraKey, state_)
    end
    if choiceCfg == nil then
        return
    end
    choiceCfg.fastStoryMode = isFastStoryMode(state_)
    enterTheaterCameraForSpec(choiceCfg)
    contextModal_:ShowEraChoice(choiceCfg, function(opt)
        exitTheaterCameraSafe()
        if state_ == nil or opt == nil then
            return
        end
        local ok, msg, picked = EraChoiceService.ApplyChoice(state_, eraKey, opt.id)
        if ok then
            if vfx_ ~= nil then
                if type(vfx_.PlayUiSfx) == "function" then
                    vfx_:PlayUiSfx("wax_seal")
                end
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
            pushEraBreakingNewsIfAny()
            SaveManager.SaveRun(state_, 1)
            if type(onChosen) == "function" then
                onChosen(picked)
            end
        end
    end, function()
        exitTheaterCameraSafe()
        refreshHUD()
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
        local eraY = (st.world and st.world.era_year) or st.year or 2015
        if type(street_.SyncDistrictUnlocks) == "function" then
            pcall(street_.SyncDistrictUnlocks, street_, unlocked)
        end
        if type(street_.SwitchChapterEnvironment) == "function" then
            pcall(street_.SwitchChapterEnvironment, street_, eraY)
        end
        if type(street_.SyncEraVisuals) == "function" then
            pcall(street_.SyncEraVisuals, street_, eraY, st.era_archetype)
        end
    end
    if player_ ~= nil then
        if type(player_.SetUnlockedDistricts) == "function" then
            pcall(player_.SetUnlockedDistricts, player_, unlocked)
        end
        if type(player_.ApplyEraOutfit) == "function" then
            local eraY = (st.world and st.world.era_year) or st.year or 2015
            pcall(player_.ApplyEraOutfit, player_, eraY)
        end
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

--- 统一处理 main.lua 派发 QuestManager.Notify 后的完成通知、3D 飘字、外扩区同步与存档
---@param qRes table|nil
---@param opts? { skipVfx?: boolean, skipFloatText?: boolean, suppressCompleteNotice?: boolean }
---@return boolean anyProgressed, boolean anyCompleted
local function handleQuestNotifyResult(qRes, opts)
    if type(qRes) ~= "table" or state_ == nil then
        return false, false
    end
    local cfg = type(opts) == "table" and opts or {}
    local completedList = type(qRes.completed) == "table" and qRes.completed or {}
    local progressedList = type(qRes.progressed) == "table" and qRes.progressed or {}
    local unlockedList = type(qRes.unlocked) == "table" and qRes.unlocked or {}
    local anyProgressed = (#progressedList > 0) or (#completedList > 0)
    local anyCompleted = (#completedList > 0)

    if anyCompleted then
        if not cfg.skipVfx and vfx_ ~= nil then
            vfx_:PlayQuestComplete()
            if player_ ~= nil then
                vfx_:PlayCoinBurst(player_:GetPosition() + Vector3(0.0, 1.4, 0.0))
            end
        end
        local compTitles = {}
        for _, rec in ipairs(completedList) do
            if type(rec) == "table" and type(rec.title) == "string" and rec.title ~= "" then
                table.insert(compTitles, rec.title)
            end
        end
        local nextTitles = {}
        for _, nid in ipairs(unlockedList) do
            local ndef = QuestManager.GetDef(nid)
            if type(ndef) == "table" and type(ndef.title) == "string" and ndef.title ~= "" and ndef.is_mainline == true then
                table.insert(nextTitles, ndef.title)
            end
        end
        if not cfg.skipFloatText and #compTitles > 0 and player_ ~= nil and worldOverlay_ ~= nil then
            worldOverlay_:SpawnFloatText(player_:GetPosition() + Vector3(0.0, 2.35, 0.0), "完成 · " .. compTitles[1], "gold", 1.8, false)
        end
        if not cfg.suppressCompleteNotice and #compTitles > 0 and minimalHud_ ~= nil then
            local msg = "主线完成：【" .. table.concat(compTitles, " / ") .. "】"
            if #nextTitles > 0 then
                msg = msg .. " → 下一步：【" .. nextTitles[1] .. "】"
            end
            minimalHud_:ShowNotice(msg, 3.8, { category = "quest_complete", priority = 5 })
        end
    end

    if anyProgressed or anyCompleted or #unlockedList > 0 then
        if not syncingState_ then
            syncingState_ = true
            if stallGameplay_ ~= nil then
                stallGameplay_:SyncFromState()
            end
            if startupGameplay_ ~= nil then
                startupGameplay_:SyncFromState()
            end
            syncWorldDistrictsAndEra(state_, true)
            if startupGameplay_ ~= nil and player_ ~= nil then
                startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
            end
            syncingState_ = false
        end
        if InteractiveNarratives ~= nil and type(InteractiveNarratives.CountUnreadFeeds) == "function" then
            state_.phone_unread = InteractiveNarratives.CountUnreadFeeds(state_)
        end
        refreshHUD()
        SaveManager.SaveRun(state_, 1)
    end
    return anyProgressed, anyCompleted
end

--- 判断当前是否存在等待指定谈判剧本成交的活跃任务（用于掀桌离席时提示可重谈不卡死）
---@param scenarioId string|nil
---@return boolean
local function hasActiveNegotiationQuestFor(scenarioId)
    if state_ == nil or type(scenarioId) ~= "string" or scenarioId == "" then
        return false
    end
    local activeList = QuestManager.GetActiveQuests(state_)
    for _, q in ipairs(activeList) do
        if q.objective_type == "negotiation" and q.target_id == scenarioId then
            return true
        end
        if type(q.sub_objectives) == "table" then
            for _, sub in ipairs(q.sub_objectives) do
                if (not sub.done) and sub.objective_type == "negotiation" and sub.target_id == scenarioId then
                    return true
                end
            end
        end
    end
    return false
end

--- 统一处理多轮线索谈判结算（兼容从外扩区直进与从手机群聊“赴约拆解条款”跳转进入）
---@param res table|nil
---@param fallbackScenarioId? string
local function handleNegotiationComplete(res, fallbackScenarioId)
    if state_ == nil then
        return
    end
    local scId = (type(res) == "table" and type(res.scenarioId) == "string" and res.scenarioId ~= "") and res.scenarioId or fallbackScenarioId
    local action = (type(res) == "table" and type(res.action) == "string") and res.action or "stamp"

    if vfx_ ~= nil then
        if type(vfx_.PlayUiSfx) == "function" then
            vfx_:PlayUiSfx(action == "walk_away" and "red_strike" or "wax_seal")
        end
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

    -- 盖章成交推进主线 negotiation 任务；掀桌离席不强行推进，但保留随时再次互动重谈机会绝不卡死
    local questHandled = false
    if action ~= "walk_away" and type(scId) == "string" and scId ~= "" then
        local qRes = QuestManager.Notify(state_, "negotiation", scId, 1)
        local prog, comp = handleQuestNotifyResult(qRes, { skipVfx = true, skipFloatText = true })
        questHandled = prog or comp
    elseif action == "walk_away" and hasActiveNegotiationQuestFor(scId) and minimalHud_ ~= nil then
        minimalHud_:ShowNotice("已掀桌保住底线！若要推进主线签约，可再次在此交互重开谈判并【落笔盖章成交】。", 4.2, { category = "quest_retry", priority = 4 })
    end

    if not questHandled then
        if not syncingState_ then
            syncingState_ = true
            if startupGameplay_ ~= nil then
                startupGameplay_:SyncFromState()
            end
            if stallGameplay_ ~= nil then
                stallGameplay_:SyncFromState()
            end
            syncWorldDistrictsAndEra(state_, true)
            if startupGameplay_ ~= nil and player_ ~= nil then
                startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
            end
            syncingState_ = false
        end
        refreshHUD()
        SaveManager.SaveRun(state_, 1)
    end
end

--- 2023+ AI 自动替回深夜消息开关处理（开启省体力，但埋下 2030 当面拆穿伏笔）
---@param enabled boolean
local function handleToggleAiAutoReply(enabled)
    if state_ == nil then
        return
    end
    local on = (enabled == true)
    local _, msg = NarrativeTheaterService.ToggleAiAutoReply(state_, on)
    if on then
        NarrativeTheaterService.TriggerAiAutoReplyTick(state_, "su_nian")
    end
    if vfx_ ~= nil and type(vfx_.PlayUiSfx) == "function" then
        vfx_:PlayUiSfx(on and "wax_seal" or "ui_tick")
    end
    if minimalHud_ ~= nil then
        minimalHud_:ShowNotice(
            (type(msg) == "string" and msg ~= "") and msg or (on and "已开启 AI 自动替回深夜消息（体力消耗 -20%）" or "已关闭 AI 自动替回，改回亲手回复。"),
            3.2,
            { category = "ai_reply" }
        )
    end
    refreshHUD()
    SaveManager.SaveRun(state_, 1)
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

    local scWithSfx = {}
    for k, v in pairs(sc) do
        scWithSfx[k] = v
    end
    scWithSfx.onStrikeSfx = function()
        if vfx_ ~= nil and type(vfx_.PlayUiSfx) == "function" then
            vfx_:PlayUiSfx("red_strike")
        end
    end

    narrativeModal_:ShowNegotiation(scWithSfx, state_, function(res)
        handleNegotiationComplete(res, sc.id)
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
    if fd == nil and type(InteractiveNarratives.GetPhoneFeedById) == "function" then
        -- 智能优先推送当前活跃主线要求的年代群聊，让玩家点 [消息] 一键推进
        if QuestManager.IsActive(state_, "MQ20_02") then
            fd = InteractiveNarratives.GetPhoneFeedById("feed_2020_groupbuy")
        elseif QuestManager.IsActive(state_, "MQ24_02") then
            fd = InteractiveNarratives.GetPhoneFeedById("feed_2024_ai_grad")
        elseif QuestManager.IsActive(state_, "MQ08_04") or QuestManager.IsActive(state_, "MQ08_05") then
            fd = InteractiveNarratives.GetPhoneFeedById("feed_2008_qq_grad")
        else
            local tracked = QuestManager.GetTrackedQuest(state_)
            if tracked ~= nil then
                local effType = tracked.objective_type
                local effId = tracked.target_id
                if type(tracked.sub_objectives) == "table" and type(tracked.active_sub_index) == "number" then
                    local sub = tracked.sub_objectives[tracked.active_sub_index]
                    if type(sub) == "table" then
                        effType = sub.objective_type or effType
                        effId = sub.target_id or effId
                    end
                end
                if effType == "phone_feed" and type(effId) == "string" and effId ~= "" then
                    fd = InteractiveNarratives.GetPhoneFeedById(effId)
                end
            end
        end
    end
    local sliceFeed = NarrativeTheaterService.BuildEraSliceFeed(state_)
    local function handleReplySlice(item, opt)
        if state_ == nil or type(item) ~= "table" or type(opt) ~= "table" then
            return
        end
        local rOut = NarrativeTheaterService.ReplyToFeedItem(state_, item.id, opt.id)
        if rOut.ok then
            if vfx_ ~= nil then
                vfx_:PlayUiClick()
            end
            if minimalHud_ ~= nil then
                minimalHud_:ShowNotice("时代口袋 · " .. tostring(rOut.replyText or "消息已回复"), 3.0, { category = "phone_feed" })
            end
            refreshHUD()
            SaveManager.SaveRun(state_, 1)
        end
    end

    local curYear = math.floor(tonumber(state_.year) or 2015)
    local aiReplyState = NarrativeTheaterService.GetAiAutoReplyState(state_)
    local aiEnabled = (type(aiReplyState) == "table" and aiReplyState.enabled == true)
    local showAiToggle = (curYear >= 2023)

    if fd == nil and type(InteractiveNarratives.PickBestPhoneFeed) == "function" then
        fd = InteractiveNarratives.PickBestPhoneFeed(state_)
    end
    if fd == nil then
        if type(narrativeModal_.ShowEraPocket) == "function" then
            narrativeModal_:ShowEraPocket({
                eraYear = curYear,
                title = "时代口袋 · 时代切片",
                subtitle = "时代热搜 · 朋友圈 · 私人来信",
                items = sliceFeed.items,
                aiReplyEnabled = aiEnabled,
                showAiToggle = showAiToggle,
                onToggleAiReply = handleToggleAiAutoReply,
                onReplySlice = handleReplySlice,
            }, state_, function()
                NarrativeTheaterService.MarkFeedRead(state_)
                refreshHUD()
            end)
        end
        return
    end

    local fdWithSlices = {}
    for k, v in pairs(fd) do
        fdWithSlices[k] = v
    end
    fdWithSlices.eraYear = curYear
    fdWithSlices.aiReplyEnabled = aiEnabled
    fdWithSlices.showAiToggle = showAiToggle
    fdWithSlices.onToggleAiReply = handleToggleAiAutoReply
    fdWithSlices.sliceItems = sliceFeed.items
    fdWithSlices.onReplySlice = handleReplySlice

    narrativeModal_:ShowPhoneFeed(fdWithSlices, state_, function(res)
        -- 若玩家在手机群聊内点了“赴约拆解条款”直接进入多轮谈判，回调携带 scenarioId，按谈判完成路由！
        if type(res) == "table" and type(res.scenarioId) == "string" and res.scenarioId ~= "" then
            handleNegotiationComplete(res, res.scenarioId)
            return
        end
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
        local feedId = (type(res) == "table" and type(res.feedId) == "string" and res.feedId ~= "") and res.feedId or fd.id
        local qRes = QuestManager.Notify(state_, "phone_feed", feedId, 1)
        local questHandled = false
        if type(qRes) == "table" then
            local prog, comp = handleQuestNotifyResult(qRes, { skipVfx = false, skipFloatText = true })
            questHandled = prog or comp
        end
        if not questHandled then
            if not syncingState_ then
                syncingState_ = true
                if stallGameplay_ ~= nil then
                    stallGameplay_:SyncFromState()
                end
                if startupGameplay_ ~= nil then
                    startupGameplay_:SyncFromState()
                end
                syncWorldDistrictsAndEra(state_, true)
                if startupGameplay_ ~= nil and player_ ~= nil then
                    startupGameplay_:SyncOverlayAndGuide(player_:GetPosition())
                end
                syncingState_ = false
            end
            refreshHUD()
            SaveManager.SaveRun(state_, 1)
        end
    end, function()
        NarrativeTheaterService.MarkFeedRead(state_)
        refreshHUD()
    end)
end

openEraPocketModal = function()
    if state_ == nil or narrativeModal_ == nil or type(narrativeModal_.ShowEraPocket) ~= "function" then
        return false
    end
    local curYear = math.floor(tonumber(state_.year) or 2015)
    local aiReplyState = NarrativeTheaterService.GetAiAutoReplyState(state_)
    local sliceFeed = NarrativeTheaterService.BuildEraSliceFeed(state_)
    narrativeModal_:ShowEraPocket({
        eraYear = curYear,
        title = "时代口袋 · 时代切片",
        subtitle = "时代热搜 · 朋友圈 · 私人来信",
        items = sliceFeed.items,
        aiReplyEnabled = (type(aiReplyState) == "table" and aiReplyState.enabled == true),
        showAiToggle = (curYear >= 2023),
        onToggleAiReply = handleToggleAiAutoReply,
        onReplySlice = function(item, opt)
            if state_ == nil or type(item) ~= "table" or type(opt) ~= "table" then
                return
            end
            local rOut = NarrativeTheaterService.ReplyToFeedItem(state_, item.id, opt.id)
            if rOut.ok then
                if vfx_ ~= nil then
                    vfx_:PlayUiClick()
                end
                if minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("时代口袋 · " .. tostring(rOut.replyText or "消息已回复"), 3.0, { category = "phone_feed" })
                end
                refreshHUD()
                SaveManager.SaveRun(state_, 1)
            end
        end,
    }, state_, function()
        NarrativeTheaterService.MarkFeedRead(state_)
        refreshHUD()
    end)
    return narrativeModal_:IsOpen()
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

    local function notifyOuterInteract(pointId)
        if state_ == nil or type(pointId) ~= "string" then
            return false, false
        end
        local qRes = QuestManager.Notify(state_, "outer_interact", pointId, 1)
        return handleQuestNotifyResult(qRes, { skipFloatText = true })
    end

    -- 1. 西区：社区团购保供驿站（MQ08_05 老城批单 / MQ20_04 保供送达 / MQ20_06 保供定价谈判 / 自由博弈）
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
            if state_ ~= nil then
                if QuestManager.IsActive(state_, "MQ08_05") then
                    return "对接老城社区批单"
                elseif QuestManager.IsActive(state_, "MQ20_04") then
                    return "送达首批保供餐"
                elseif QuestManager.IsActive(state_, "MQ20_06") then
                    return "社区保供定价谈判"
                end
            end
            local y = (state_ and state_.year) or 2015
            return (y <= 2011) and "老街铺面合伙谈判" or "社区保供定价谈判"
        end,
        getSubLabel = function()
            if state_ ~= nil then
                if QuestManager.IsActive(state_, "MQ08_05") then
                    return "2008主线 · 签收老城居民社区批单"
                elseif QuestManager.IsActive(state_, "MQ20_04") then
                    return "2020主线 · 交付西区社区保供驿站"
                elseif QuestManager.IsActive(state_, "MQ20_06") then
                    return "2020主线 · 查证账期陷阱与压价保供"
                end
            end
            return "线索追问 · 多轮筹码博弈"
        end,
        landmarkName = "社区保供驿站",
        landmarkDesc = "老城西区便民驿站，可对接社区批单、保供物资或开展博弈谈判。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            local wasMq0805 = QuestManager.IsActive(state_, "MQ08_05")
            local wasMq2004 = QuestManager.IsActive(state_, "MQ20_04")
            local wasMq2006 = QuestManager.IsActive(state_, "MQ20_06")
            local prog, comp = notifyOuterInteract("outer_w_community")
            local pPos = player_ ~= nil and player_:GetPosition() or resolveOuterPointPos("outer_w_community", -37.0, -4.0)

            if wasMq0805 then
                if prog or comp then
                    if vfx_ ~= nil then
                        vfx_:PlayUiClick()
                        vfx_:PlayCoinBurst(pPos + Vector3(0.0, 1.4, 0.0))
                    end
                    if worldOverlay_ ~= nil then
                        worldOverlay_:SpawnFloatText(pPos + Vector3(0.0, 2.2, 0.0), "2008 老城社区批单已签收！", "gold", 2.0, false)
                    end
                    if minimalHud_ ~= nil then
                        local msg = comp
                            and "2008 老城社区批单与梅姐秘制双达标！前往西区售楼处展开铺面合伙谈判！"
                            or "已与老城西区居民社区签收首批实体批单！回去找梅姐领取高毛利秘制配方！"
                        minimalHud_:ShowNotice(msg, 3.8, { category = "outer_story" })
                    end
                elseif minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("老城社区批单已签收完毕，快回夜市找梅姐领取秘制配方！", 3.2, { category = "outer_story" })
                end
                return
            end

            if wasMq2004 then
                if prog or comp then
                    if vfx_ ~= nil then
                        vfx_:PlayUiClick()
                        vfx_:PlayCoinBurst(pPos + Vector3(0.0, 1.4, 0.0))
                    end
                    if worldOverlay_ ~= nil then
                        worldOverlay_:SpawnFloatText(pPos + Vector3(0.0, 2.2, 0.0), "2020 首批平价保供餐送达！", "green", 2.0, false)
                    end
                    if minimalHud_ ~= nil then
                        local msg = comp
                            and "2020 首批社区保供餐已送达西区驿站！夜雨将至，速回夜市撑起防雨棚平价保供！"
                            or "已踩点西区保供驿站，请先回夜市支起便民保供出餐点！"
                        minimalHud_:ShowNotice(msg, 3.8, { category = "outer_story" })
                    end
                elseif minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("请先回夜市支起便民保供出餐点（Lv1），再将首批保供餐送来西区驿站！", 3.4, { category = "outer_story" })
                end
                return
            end

            if wasMq2006 or QuestManager.IsActive(state_, "MQ20_06") then
                openNegotiationModal("neg_2020_supply_pricing")
                return
            end

            if InteractiveNarratives ~= nil then
                local sc = InteractiveNarratives.PickNegotiationForContext("outer_w_community", state_)
                openNegotiationModal(sc)
            end
        end,
    })

    -- 2. 西区：城市售楼中心（MQ08_06 直连 2008 铺面谈判；平时触发售楼处/房东涨租博弈，完成后直通置业安家面板）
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
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ08_06") then
                return "2008 老街铺面谈判"
            end
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_housing_rent_battle")
            return done and "老城置业选房" or "房东涨租与购房博弈"
        end,
        getSubLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ08_06") then
                return "2008主线 · 拆穿二房东暗坑并划条款盖章"
            end
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_housing_rent_battle")
            return done and "购置老城/近郊/市区房产" or "拆穿空置话术 · 划掉涨租条款"
        end,
        landmarkName = "城市售楼中心",
        landmarkDesc = "老城西区售楼处，可开展铺面合伙谈判、砍价或买房安家。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            local wasMq0806 = QuestManager.IsActive(state_, "MQ08_06")
            notifyOuterInteract("outer_w_sales")
            if wasMq0806 or QuestManager.IsActive(state_, "MQ08_06") then
                openNegotiationModal("neg_2008_shop_partner")
                return
            end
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
            notifyOuterInteract("outer_w_home")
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

    -- 4. 东区：直播电商与实体发货仓（MQ08_08 早期网店打包试水 / MCN 分成拉锯战 / 实体发货铺面谈判）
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
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ08_08") then
                return "打包首批网店包裹"
            end
            local y = (state_ and state_.year) or 2015
            return (y <= 2011) and "实体发货铺面博弈" or "MCN 直播分成拉锯战"
        end,
        getSubLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ08_08") then
                return "2008主线 · 东区发货仓试水草根电商"
            end
            return "查证账号归属 · 划掉排他条款"
        end,
        landmarkName = "直播电商发货仓",
        landmarkDesc = "滨江创意园直播与发货枢纽，可寄出首批电商包裹或开启分成谈判。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            local wasMq0808 = QuestManager.IsActive(state_, "MQ08_08")
            local prog, comp = notifyOuterInteract("outer_e_studio")
            if wasMq0808 and (prog or comp) then
                local pPos = player_ ~= nil and player_:GetPosition() or resolveOuterPointPos("outer_e_studio", 37.5, 5.5)
                if vfx_ ~= nil then
                    vfx_:PlayCoinBurst(pPos + Vector3(0.0, 1.4, 0.0))
                end
                if worldOverlay_ ~= nil then
                    worldOverlay_:SpawnFloatText(pPos + Vector3(0.0, 2.2, 0.0), "2008 首批网店包裹封箱寄出！", "gold", 2.0, false)
                end
                if minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("首批早期网店包裹已从东区发货仓发出！实业与电商双轮成型，去南门纪念碑跨入新年代！", 4.0, { category = "outer_story" })
                end
                return
            end
            if InteractiveNarratives ~= nil then
                local sc = InteractiveNarratives.PickNegotiationForContext("outer_e_studio", state_)
                openNegotiationModal(sc)
            end
        end,
    })

    -- 5. 东区：陆志远跨境出海路演港（MQ24_06 2024 跨境出海首单路演 / 跨境出海群聊 / 对应年代商业谈判）
    interaction_:RegisterPoint({
        id = "outer_e_harbor",
        interactId = "outer_e_harbor",
        pos = resolveOuterPointPos("outer_e_harbor", 43.5, -6.0),
        radius = 2.8,
        mode = "prompt",
        enabled = unlocked.east == true,
        priority = 12,
        actionKind = "talk",
        getLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ24_06") then
                return "2024 跨境出海路演"
            end
            return "出海路演与渠道博弈"
        end,
        getSubLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ24_06") then
                return "2024主线 · OPC 产品出海首单发布"
            end
            return "对接陆志远跨境资源与条款"
        end,
        landmarkName = "跨境出海路演港",
        landmarkDesc = "滨江出海港，对接海外渠道、AI 超级个体出海首单与商业谈判。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            local wasMq2406 = QuestManager.IsActive(state_, "MQ24_06")
            local prog, comp = notifyOuterInteract("outer_e_harbor")
            if wasMq2406 then
                local pPos = player_ ~= nil and player_:GetPosition() or resolveOuterPointPos("outer_e_harbor", 43.5, -6.0)
                if prog or comp then
                    if vfx_ ~= nil then
                        vfx_:PlayUiClick()
                        vfx_:PlayCoinBurst(pPos + Vector3(0.0, 1.4, 0.0))
                    end
                    if worldOverlay_ ~= nil then
                        worldOverlay_:SpawnFloatText(pPos + Vector3(0.0, 2.2, 0.0), "2024 AI 跨境出海路演通关！", "blue", 2.0, false)
                    end
                    if minimalHud_ ~= nil then
                        local msg = comp
                            and "2024 AI 超级个体完成东区出海首单验证！回夜市开启情绪消费快闪联动！"
                            or "已在滨江出海港完成 AI 产品海外路演！快找陆志远对接确认海外首单！"
                        minimalHud_:ShowNotice(msg, 3.8, { category = "outer_story" })
                    end
                elseif minimalHud_ ~= nil then
                    minimalHud_:ShowNotice("东区出海港路演已完成，去找陆志远确认跨境首单验证！", 3.2, { category = "outer_story" })
                end
                return
            end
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

    -- 6. 北区：创投沙龙谈判桌（MQ24_04 直连 AI 算力股权谈判 / 平时开展极光创投对赌条款拆解谈判）
    interaction_:RegisterPoint({
        id = "outer_n_salon",
        interactId = "outer_n_salon",
        pos = resolveOuterPointPos("outer_n_salon", -7.5, 38.5),
        radius = 2.8,
        mode = "prompt",
        enabled = unlocked.north == true,
        priority = 12,
        actionKind = "talk",
        getLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ24_04") then
                return "AI 算力与股权谈判"
            end
            return "创投对赌条款拆解"
        end,
        getSubLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ24_04") then
                return "2024主线 · 拆穿算力溢价与股权陷阱"
            end
            return "查证连带回购 · 划掉无限担保"
        end,
        landmarkName = "创投沙龙谈判桌",
        landmarkDesc = "星云金融广场沙龙桌，可进行 AI 算力股权谈判或拆解融资条款。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            local wasMq2404 = QuestManager.IsActive(state_, "MQ24_04")
            notifyOuterInteract("outer_n_salon")
            if wasMq2404 or QuestManager.IsActive(state_, "MQ24_04") then
                openNegotiationModal("neg_2023_ai_compute")
                return
            end
            openNegotiationModal("neg_2015_cafe_termsheet")
        end,
    })

    -- 7. 北区：未来算力与发布广场（MQ24_04 直连 AI 算力股权谈判 / 完成后查看 AI 圈或 2030 重逢群聊）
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
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ24_04") then
                return "AI 算力与股权谈判"
            end
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_2023_ai_compute")
            return done and "AI 超级个体圈动态" or "AI 算力与股权谈判"
        end,
        getSubLabel = function()
            if state_ ~= nil and QuestManager.IsActive(state_, "MQ24_04") then
                return "2024主线 · 查证闲时卡池 · 守住数据主权"
            end
            local done = InteractiveNarratives ~= nil and InteractiveNarratives.IsCompleted(state_, "neg_2023_ai_compute")
            return done and "查看行业圈层动态与回复" or "查证闲时卡池 · 守住数据主权"
        end,
        landmarkName = "未来算力发布广场",
        landmarkDesc = "北区青金算力塔下，开展 AI 算力与数据主权博弈。",
        onTrigger = function()
            if state_ == nil then
                return
            end
            local wasMq2404 = QuestManager.IsActive(state_, "MQ24_04")
            notifyOuterInteract("outer_n_ai_plaza")
            if wasMq2404 or QuestManager.IsActive(state_, "MQ24_04") then
                openNegotiationModal("neg_2023_ai_compute")
                return
            end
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
---@param opts? { dailySeed?: table|nil, skipPrologue?: boolean, originConfig?: { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] } }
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
    newState.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(newState)
    local dailySeed = type(opts) == "table" and opts.dailySeed or nil
    if type(dailySeed) == "table" then
        if MetaProgressService ~= nil and type(MetaProgressService.ApplyDailySeed) == "function" then
            pcall(MetaProgressService.ApplyDailySeed, newState, dailySeed)
        else
            newState.daily_seed = dailySeed.date_key or dailySeed.seed
        end
    end
    resetAllUiAndModals()
    player_:ClearCustomCameraShot()
    player_:SetCameraMode("explore")
    bindGameState(newState, true)
    player_:SetCameraAngles(0.0, 28.0)
    minimalHud_:SetVisible(true)
    local actualYear = math.floor(tonumber(newState.year) or startYear)
    if type(minimalHud_.SetEraYear) == "function" then
        minimalHud_:SetEraYear(actualYear)
    end
    local storyTrack = newState.story_track or newState.era_archetype
    if type(QuestManager.GetStoryTrack) == "function" then
        local okTr, tr = pcall(QuestManager.GetStoryTrack, newState)
        if okTr and type(tr) == "string" and tr ~= "" then
            storyTrack = tr
        end
    end
    if type(storyTrack) ~= "string" or storyTrack == "" then
        if actualYear <= 2011 then
            storyTrack = "era_cash_physical"
        elseif actualYear <= 2017 then
            storyTrack = "era_mobile_boom"
        elseif actualYear <= 2022 then
            storyTrack = "era_traffic_resilience"
        else
            storyTrack = "era_ai_opc"
        end
    end
    if type(dailySeed) == "table" then
        local dailyFallback = (storyTrack == "era_ai_opc") and "去极光咖啡馆找周子杰启动 AI 超级个体 OPC！"
            or ((storyTrack == "era_traffic_resilience") and "在冷清南门找苏念补拍云毕业照，靠团购群突围！"
                or ((storyTrack == "era_cash_physical") and "找老周拿 2008 实体行情手抄本，西区老城已开放！" or "去西北广场找老周聊聊！"))
        minimalHud_:ShowNotice("【每日挑战】" .. HUDTheme.SafeText(dailySeed.title or "今日人生") .. " · " .. HUDTheme.SafeText(dailySeed.desc or dailyFallback), 4.0)
    elseif newState.ng_plus then
        minimalHud_:ShowNotice(string.format("【二周目先知已激活】%d.06 毕业第一晚 · 时代抉择将开放隐藏先知路线！", actualYear), 3.8)
    elseif storyTrack == "era_ai_opc" then
        minimalHud_:ShowNotice(string.format("%d.06 毕业第一晚 · 前往极光咖啡馆找周子杰启动 AI 超级个体 OPC！", actualYear), 4.2)
    elseif storyTrack == "era_cash_physical" then
        minimalHud_:ShowNotice(string.format("%d.06 毕业第一晚 · 找老周拿 2008 实体行情手抄本，西区老城已开放！", actualYear), 4.2)
    elseif storyTrack == "era_traffic_resilience" then
        minimalHud_:ShowNotice(string.format("%d.06 毕业第一晚 · 在冷清南门找苏念补拍云毕业照，靠团购群突围！", actualYear), 4.2)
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

    -- 非 Bot/速通模式下，正常开新局先演绎 2026 旧手机倒带 4 拍电影序幕，按 proSpec.id 判重（P1-05）
    local skipPrologue = (type(opts) == "table" and opts.skipPrologue == true) or isFastStoryMode(newState)
    if not skipPrologue then
        local proSpec = NarrativeTheaterService.BuildPrologueScene(state_)
        local proId = (type(proSpec) == "table" and type(proSpec.id) == "string" and proSpec.id ~= "")
            and proSpec.id
            or ("SCENE_PROLOGUE_" .. tostring(actualYear))
        if type(proSpec) == "table" and (not MemoryService.HasPlayedScene(state_, proId)) then
            openSceneTheater(proSpec, function()
                pushEraBreakingNewsIfAny()
            end)
        end
    end
end

--- 读取本地 3D 存档继续游玩
local function continueSavedRun()
    testPresetFreeze_ = false
    local saved = SaveManager.LoadRun(1)
    if type(saved) ~= "table" then
        startNewRun("REGRET_01")
        return
    end
    resetAllUiAndModals()
    player_:ClearCustomCameraShot()
    player_:SetCameraMode("explore")
    bindGameState(saved, true)
    minimalHud_:SetVisible(true)
    minimalHud_:ShowNotice("欢迎回到 3D 毕业街区！", 2.8)
end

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
    if type(vfx_.SetCameraShakeHandler) == "function" and type(player_.TriggerScreenShake) == "function" then
        vfx_:SetCameraShakeHandler(function(intensity, sec)
            if player_ ~= nil then
                player_:TriggerScreenShake(intensity, sec)
            end
        end)
    end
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
            if eraFlyoverLock_ then
                return
            end
            if ModalStack.GetDefault():CloseTopByEsc() then
                if contextModal_ == nil or not contextModal_:IsOpen() then
                    exitTheaterCameraSafe()
                end
                refreshHUD()
                return
            end
            if quickStart_ ~= nil and quickStart_:IsOpen() then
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
        onCookAction = function(kind)
            if stallGameplay_ ~= nil then
                stallGameplay_:TriggerCookAction(kind --[[@as "topping"|"sauce"|"flip"|"auto"]])
            end
        end,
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
                    local hintStr = tracked.short_hint or ""
                    if tracked.objective_type == "phone_feed" then
                        hintStr = hintStr .. "（点击底栏 [消息] 推进）"
                    end
                    minimalHud_:ShowNotice("追踪目标：" .. tracked.title .. " · " .. hintStr, 2.8)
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
        onOpenSynergy = function()
            openSynergyDeckModal()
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

    ModalStack.GetDefault():Bind({
        inputBridge = inputBridge_,
        minimalHud = minimalHud_,
        worldOverlay = worldOverlay_,
    } --[[@as ModalStackBindOpts]])

    contextModal_ = ContextModal.New(inputBridge_)
    contextModal_:SetOnNoBackdropChanged(function(noBackdropOpen)
        if minimalHud_ ~= nil then
            minimalHud_:SetTopBarDisabled(noBackdropOpen)
        end
    end)
    narrativeModal_ = InteractiveNarrativeModal.New(inputBridge_)
    if type(narrativeModal_.SetUiSfxCallback) == "function" then
        narrativeModal_:SetUiSfxCallback(function(sfxKey)
            if vfx_ ~= nil and type(vfx_.PlayUiSfx) == "function" then
                vfx_:PlayUiSfx(sfxKey)
            end
        end)
    end
    if type(narrativeModal_.SetAiReplyToggleCallback) == "function" then
        narrativeModal_:SetAiReplyToggleCallback(handleToggleAiAutoReply)
    end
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

    -- 防止任何非常规关闭路径遗留过肩剧场镜头
    if player_ ~= nil and type(player_.IsTheaterCameraActive) == "function" and player_:IsTheaterCameraActive() then
        local theaterOpen = (contextModal_ ~= nil and contextModal_:IsOpen())
            or (narrativeModal_ ~= nil and narrativeModal_:IsOpen())
        if not theaterOpen then
            player_:ExitTheaterCamera()
        end
    end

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
        -- 弹窗打开期：严锁业务推进、隐藏铁板手艺条并冻结顾客与林默耐心（0 流失）
        syncCookBarAndArc(nil)
        npcs_:Update(dt, playerPos, { pausePatience = true })
        return
    end

    -- 45ms 翻面完美暴击微顿帧：仅作用于 3D 玩法时间步，不卡顿 UI 动效与粒子
    local gameplayDt = dt
    if vfx_ ~= nil and type(vfx_.ConsumeHitstop) == "function" then
        gameplayDt = vfx_:ConsumeHitstop(dt)
    end
    if gameplayDt <= 0.0 then
        return
    end

    local expiredCount, expiredOrders, expiredLinMo = npcs_:Update(gameplayDt, playerPos)
    if stallGameplay_ ~= nil and (expiredCount or 0) > 0 then
        stallGameplay_:OnNpcUpdateResult(expiredCount, expiredOrders, expiredLinMo)
    end

    -- 1. 实时日夜时钟推进（P0-07 + P1-08：仅真实执行日结时早退，危机期绝不吞掉当帧操控）
    local timeTick = TimeCycleManager.Update(state_, gameplayDt, { auto_finish = false })
    atmosphere_:SetTimeOfDay(state_.world.hour)
    atmosphere_:SetWeather(state_.world.weather)
    if timeTick.day_ended then
        if not QuestManager.IsInFirstNightCrisis(state_) then
            if doFinishDay({ force = true }) then
                return
            end
        end
    end

    -- 2. 主角逻辑更新与坐标同步
    player_:Update(gameplayDt)
    playerPos = player_:GetPosition()
    GameState.SetPlayerPos(state_, playerPos.x, playerPos.y, playerPos.z, player_:GetYaw())

    -- 3. 任务倒计时与玩法控制器更新
    local qTick = QuestManager.Update(state_, gameplayDt)
    if stallGameplay_ ~= nil then
        stallGameplay_:OnQuestTickResult(qTick)
    end

    interaction_:Update(gameplayDt, playerPos)
    if stallGameplay_ ~= nil then
        stallGameplay_:Update(gameplayDt, playerPos)
    end
    if startupGameplay_ ~= nil then
        startupGameplay_:Update(gameplayDt, playerPos)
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
-- 6. 挂载开发与自动化验收钩子（scripts/dev/TestHarness.lua -> _G.__TEST_SETUP_3D_VIEW & _G.__BOT_API）
-- ============================================================================

TestHarness.Install({
    getRefs = function()
        return {
            initialized = initialized_,
            state = state_,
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
            uiRoot = uiRoot_,
            inputBridge = inputBridge_,
            worldOverlay = worldOverlay_,
            minimalHud = minimalHud_,
            quickStart = quickStart_,
            contextModal = contextModal_,
            narrativeModal = narrativeModal_,
            endingModal = endingModal_,
            eraFlyoverLock = eraFlyoverLock_,
        }
    end,
    setState = function(st) state_ = st end,
    setTestPresetFreeze = function(freeze) testPresetFreeze_ = (freeze == true) end,
    setFastStoryOverride = function(val) fastStoryOverride_ = val end,
    isFastStoryMode = isFastStoryMode,
    resetAllUiAndModals = resetAllUiAndModals,
    bindGameState = bindGameState,
    refreshHUD = refreshHUD,
    buildRegretOptions = buildRegretOptions,
    startNewRun = startNewRun,
    openTermSheetModal = function() openTermSheetModal() end,
    openEndingReceipt = function(opts) openEndingReceipt(opts) end,
    openEraChoice = function(eraKey, cfg, onChosen) openEraChoice(eraKey, cfg, onChosen) end,
    openSceneTheater = function(spec, onDone, onCancel) openSceneTheater(spec, onDone, onCancel) end,
    openEraPocketModal = function() return openEraPocketModal() end,
    openLifePanel = function(initialTab, initialBlueprintSubTab) openLifePanel(initialTab, initialBlueprintSubTab) end,
    openSynergyDeckModal = function() openSynergyDeckModal() end,
    openSynergyDraftModal = function(title, onDone) return openSynergyDraftModal(title, onDone) end,
    openBlackSwan = function(year, onDone) openBlackSwan(year, onDone) end,
    openPhoneFeedModal = function(feedOrId) openPhoneFeedModal(feedOrId) end,
    openNegotiationModal = function(scenarioOrId) openNegotiationModal(scenarioOrId) end,
    openFastTravelModal = function() openFastTravelModal() end,
    syncWorldDistrictsAndEra = function(st, notifyUnlock) syncWorldDistrictsAndEra(st, notifyUnlock) end,
    syncCookBarAndArc = syncCookBarAndArc,
})
