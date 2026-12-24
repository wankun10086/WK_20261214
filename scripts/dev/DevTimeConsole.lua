-- ============================================================================
-- scripts/dev/DevTimeConsole.lua
-- 《如果当年》Sprint 2 时光调试台（专供开发调试与 Sprint 2C 实拍验收快速跳转）：
--   - JumpToEra(ctx, year)             : 秒切任意年代实景/光照/BGM/街区道具并同步 HUD
--   - TriggerBlackSwan(ctx, year)      : 一键触发 2015/2018/2020/2023 四大时代黑天鹅大考剧场
--   - TriggerJudas2021(ctx)            : 一键构造 2020 苛待背景并触发 2021 陈小满动态犹大背叛剧场
--   - TriggerAiExposed2030(ctx)        : 一键注入 2023+ AI 替回记录并触发 2030 重逢当面拆穿核爆剧场
--   - OpenSynergyDeck(ctx)             : 一键打开「时代风口词条盘」肉鸽构筑与灵魂伤疤面板
--   - OpenThermalReceipt(ctx)          : 一键生成毒舌热敏超市小票数据并打开终局纪念册
--   - SetupVipSilentCook(ctx, vipKind) : 一键摆好 2015 暴雨林默("linmo") 或 2020 被裁陆志远("lu") 铁板以做代说现场
-- ============================================================================

local GameState = require("core.GameState")
local TimeCycleManager = require("core.TimeCycleManager")
local QuestManager = require("core.QuestManager")
local StallService = require("core.StallService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local MemoryService = require("core.MemoryService")
local WorldLayout = require("data.world_layout")

---@class DevTimeConsoleContext
---@field state? table
---@field street? any
---@field atmosphere? any
---@field vfx? any
---@field player? any
---@field npcs? any
---@field guide? any
---@field stallGameplay? any
---@field startupGameplay? any
---@field worldOverlay? any
---@field minimalHud? any
---@field contextModal? any
---@field narrativeModal? any
---@field endingModal? any
---@field getRefs? fun(): any
---@field setState? fun(st: table)
---@field setTestPresetFreeze? fun(freeze: boolean)
---@field resetAllUiAndModals? fun()
---@field bindGameState? fun(st: table, syncPlayerPos?: boolean)
---@field refreshHUD? fun()
---@field openSceneTheater? fun(spec: table, onDone?: fun(res: any, comp: any), onCancel?: fun())
---@field openLifePanel? fun(initialTab?: string, initialBlueprintSubTab?: string)
---@field openSynergyDeckModal? fun()
---@field openSynergyDraftModal? fun(title?: string, onDone?: fun()): boolean
---@field openEndingReceipt? fun(opts?: table)
---@field syncCookBarAndArc? fun(arcState: table|nil)

---@class DevTimeConsole
local DevTimeConsole = {}

--- 安全加载可选核心服务模块
---@param modName string
---@return table|nil
local function tryRequire(modName)
    local ok, mod = pcall(require, modName)
    if ok and type(mod) == "table" then
        return mod
    end
    return nil
end

--- 解析统一上下文（同时兼容直接传 raw refs 或传 bridge 回调表）
---@param ctx DevTimeConsoleContext|nil
---@return table refs, table helpers
local function resolveCtx(ctx)
    local h = type(ctx) == "table" and ctx or {}
    local r = h
    if type(h.getRefs) == "function" then
        local got = h.getRefs()
        if type(got) == "table" then
            r = got
        end
    end
    return r, h
end

--- 确保 state 处于可演示基础经营状态
---@param st table
---@param targetYear integer
local function ensureEraBaseline(st, targetYear)
    st.buildings = st.buildings or {}
    st.startup = st.startup or {}
    st.stall = st.stall or {}
    st.resources = st.resources or {}
    st.world = st.world or {}

    if (st.buildings.stall_level or 0) < 1 then
        st.buildings.stall_level = (targetYear >= 2023) and 3 or ((targetYear >= 2018) and 2 or 1)
    end
    if (st.buildings.stall_stock or 0) < 12 then
        st.buildings.stall_stock = 24
    end
    if targetYear >= 2018 then
        st.buildings.office_rented = true
        st.buildings.office_prototype_done = true
        st.buildings.office_slots = st.buildings.office_slots or { true, true, false, false }
        st.buildings.office_slots[1] = true
        st.startup.active = true
        st.startup.bp_signed = true
        st.startup.pmf = math.max(tonumber(st.startup.pmf) or 0.0, 48.0)
        st.startup.company_cash = math.max(tonumber(st.startup.company_cash) or 0.0, 28000.0)
    end
    if targetYear >= 2023 then
        st.buildings.office_slots[2] = true
        st.buildings.office_slots[3] = true
        st.startup.pmf = math.max(tonumber(st.startup.pmf) or 0.0, 72.0)
    end
    st.resources.cash = math.max(tonumber(st.resources.cash) or 0.0, (targetYear >= 2023) and 88000.0 or 16800.0)
end

--- 同步全部 3D 场景、6 大篇章独立舞台、电影光影、环境氛围粒子、差异化 NPC 群像、主角换装与 UI
---@param r table
---@param h table
local function syncAllVisuals(r, h)
    local st = r.state
    if type(st) ~= "table" then
        return
    end
    local yr = math.floor(tonumber(st.year) or 2015)
    local curHour = tonumber(st.world and st.world.hour) or 19.5
    local curWeather = tostring(st.world and st.world.weather or "clear")
    if r.street ~= nil then
        r.street:SyncFromState(st)
        if type(r.street.SwitchChapterEnvironment) == "function" then
            r.street:SwitchChapterEnvironment(yr)
        end
    end
    if r.atmosphere ~= nil then
        r.atmosphere:SetWeather(curWeather)
        if type(r.atmosphere.ApplyEraAtmosphere) == "function" then
            r.atmosphere:ApplyEraAtmosphere(yr, curHour)
        else
            r.atmosphere:SetEraLightTint(yr)
            r.atmosphere:SetTimeOfDay(curHour)
        end
    end
    if r.player ~= nil and type(r.player.ApplyEraOutfit) == "function" then
        r.player:ApplyEraOutfit(yr)
    end
    if r.npcs ~= nil then
        r.npcs:SetEra(yr)
        if r.player ~= nil then
            r.npcs:RefreshVisibility(r.player:GetPosition())
        end
        if type(r.npcs.ApplyEraVisuals) == "function" then
            r.npcs:ApplyEraVisuals(yr)
        end
    end
    if r.vfx ~= nil then
        if type(r.vfx.SetEraAmbientVfx) == "function" then
            r.vfx:SetEraAmbientVfx(yr)
        end
        if type(r.vfx.SetEraBgm) == "function" then
            r.vfx:SetEraBgm(yr)
        end
        r.vfx:SetRainActive(curWeather == "rain")
        r.vfx:SetGrillSmokeActive((st.buildings and st.buildings.stall_level or 0) >= 1)
    end
    if r.stallGameplay ~= nil then
        r.stallGameplay:SyncFromState()
    end
    if r.startupGameplay ~= nil then
        r.startupGameplay:SyncFromState()
    end
    if type(h.refreshHUD) == "function" then
        h.refreshHUD()
    end
end

--- 1. 秒切任意目标年代（2008 / 2015 / 2018 / 2020 / 2021 / 2023 / 2027 / 2030 / 2035）
---@param ctx DevTimeConsoleContext
---@param year integer
---@return boolean ok, string msg
function DevTimeConsole.JumpToEra(ctx, year)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    local targetYear = math.floor(tonumber(year) or 2018)
    if type(h.resetAllUiAndModals) == "function" then
        h.resetAllUiAndModals()
    end
    ensureEraBaseline(st, targetYear)
    if targetYear > math.floor(tonumber(st.year) or 2015) then
        TimeCycleManager.AdvanceEra(st, targetYear)
    else
        st.year = targetYear
        st.world.era_year = targetYear
    end
    local env = (type(WorldLayout.GetChapterEnvironment) == "function")
        and WorldLayout.GetChapterEnvironment(targetYear) or nil
    if type(env) == "table" and type(st.world) == "table" then
        st.world.hour = tonumber(env.default_hour) or st.world.hour or 19.5
        st.world.weather = tostring(env.default_weather or "clear")
    end
    syncAllVisuals(r, h)
    return true, string.format("Jumped to %d", targetYear)
end

local ERA_SHOWCASE_QUESTS = {
    [2018] = {
        completed = { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10" },
        active = "MQ_02_01",
    },
    [2020] = {
        completed = { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10", "MQ_02_01", "MQ_02_02", "MQ_02_03" },
        active = "MQ_03_01",
    },
    [2023] = {
        completed = { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10", "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02" },
        active = "MQ_04_01",
    },
    [2030] = {
        completed = { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10", "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01", "MQ_04_02" },
        active = "MQ_05_01",
    },
    [2035] = {
        completed = { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10", "MQ_02_01", "MQ_02_02", "MQ_02_03", "MQ_03_01", "MQ_03_02", "MQ_04_01", "MQ_04_02", "MQ_05_01" },
        active = "MQ_05_02",
    },
}

--- 将年代实景展示态的任务卡切换为该年代真实主线（彻底消除 2018~2035 挂着「走出大学南门 0/1」穿帮）
---@param st table
---@param bucketYear integer
local function applyShowcaseEraQuest(st, bucketYear)
    local cfg = ERA_SHOWCASE_QUESTS[bucketYear]
    if cfg == nil then
        return
    end
    st.quests = st.quests or {}
    st.quests.states = st.quests.states or {}
    st.quests.progress = st.quests.progress or {}
    for i = 1, #cfg.completed do
        local qid = cfg.completed[i]
        st.quests.states[qid] = "COMPLETED"
        local def = QuestManager.GetDef(qid)
        if def ~= nil then
            st.quests.progress[qid] = def.target_count or 1
        end
    end
    st.quests.completed_count = #cfg.completed
    if type(cfg.active) == "string" and cfg.active ~= "" then
        QuestManager.StartQuest(st, cfg.active)
        QuestManager.SetTrackedQuest(st, cfg.active)
    end
end

--- 1b. 6 大篇章电影级实景展示预设（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
--- 一次切齐：独立 3D 场景舞台 + 双方向光电影光影/天空/雾效 + 篇章氛围粒子 + 差异化 NPC 群像/服装 + 最佳构图机位
---@param ctx DevTimeConsoleContext
---@param year integer
---@return boolean ok, string msg
function DevTimeConsole.SetupEraShowcase(ctx, year)
    local r, h = resolveCtx(ctx)
    if not r.initialized then
        return false, "not_initialized"
    end
    local targetYear = math.floor(tonumber(year) or 2015)
    local env = (type(WorldLayout.GetChapterEnvironment) == "function")
        and WorldLayout.GetChapterEnvironment(targetYear) or nil
    local bucketYear = (env and env.year) or targetYear
    local defaultHour = (env and tonumber(env.default_hour)) or 19.8
    local defaultWeather = (env and tostring(env.default_weather or "clear")) or "clear"

    if type(h.setTestPresetFreeze) == "function" then
        h.setTestPresetFreeze(true)
    end
    if type(h.resetAllUiAndModals) == "function" then
        h.resetAllUiAndModals()
    end
    if r.npcs ~= nil then
        r.npcs:ClearCustomers()
        if type(r.npcs.SetSuNianRainRescue) == "function" then
            r.npcs:SetSuNianRainRescue(false)
        end
    end

    local s = GameState.New({ regret_id = "REGRET_01" })
    s.year = bucketYear
    s.world.era_year = bucketYear
    s.world.hour = defaultHour
    s.world.weather = defaultWeather
    s.buildings.stall_level = (bucketYear >= 2035) and 4 or ((bucketYear >= 2023) and 3 or ((bucketYear >= 2018) and 2 or 1))
    s.buildings.stall_stock = 24
    s.buildings.stall_cashbox = 280.0
    s.buildings.rain_awning_up = (bucketYear == 2020)
    s.buildings.has_parttime_helper = (bucketYear >= 2018)
    if bucketYear >= 2018 then
        s.buildings.office_rented = true
        s.buildings.office_prototype_done = true
        s.buildings.office_slots = { true, true, bucketYear >= 2023, bucketYear >= 2023 }
        s.startup.active = true
        s.startup.bp_signed = true
        s.startup.pmf = (bucketYear >= 2023) and 82.0 or 54.0
        s.startup.company_cash = (bucketYear >= 2023) and 92000.0 or 26000.0
    end
    s.resources.cash = (bucketYear >= 2035) and 288000.0
        or ((bucketYear >= 2030) and 168000.0
            or ((bucketYear >= 2023) and 88000.0
                or ((bucketYear >= 2020) and 36500.0
                    or ((bucketYear >= 2018) and 18800.0 or 1680.0))))
    s.resources.reputation = (bucketYear >= 2035) and 210 or ((bucketYear >= 2023) and 150 or ((bucketYear >= 2018) and 92 or 38))
    QuestManager.Init(s)
    applyShowcaseEraQuest(s, bucketYear)

    if type(h.setState) == "function" then
        h.setState(s)
    end
    if type(h.bindGameState) == "function" then
        h.bindGameState(s, false)
    end

    r, h = resolveCtx(ctx)
    if r.state ~= nil then
        applyShowcaseEraQuest(r.state, bucketYear)
    end
    if r.worldOverlay ~= nil then
        r.worldOverlay:ClearAll()
    end

    -- 显式同步三赛道全部篇章视觉能力（场景舞台 + 电影光影/天空/雾效 + 环境粒子 + NPC 群像 + 主角换装）
    if r.street ~= nil then
        r.street:SetEra(bucketYear)
        if type(r.street.SwitchChapterEnvironment) == "function" then
            r.street:SwitchChapterEnvironment(bucketYear)
        end
        r.street:SetMonumentLit(bucketYear >= 2018)
    end
    if r.atmosphere ~= nil then
        r.atmosphere:SetWeather(defaultWeather)
        if type(r.atmosphere.ApplyEraAtmosphere) == "function" then
            r.atmosphere:ApplyEraAtmosphere(bucketYear, defaultHour)
        else
            r.atmosphere:SetEraLightTint(bucketYear)
            r.atmosphere:SetTimeOfDay(defaultHour)
        end
    end
    if r.vfx ~= nil then
        if type(r.vfx.SetEraAmbientVfx) == "function" then
            r.vfx:SetEraAmbientVfx(bucketYear)
        end
        if type(r.vfx.SetEraBgm) == "function" then
            r.vfx:SetEraBgm(bucketYear)
        end
        r.vfx:SetRainActive(defaultWeather == "rain")
        r.vfx:SetGrillSmokeActive(true)
    end

    local pSpot = (env and env.player_spot) or { x = 0.4, z = -18.4, yaw = 172.0 }
    if r.player ~= nil then
        if type(r.player.SetCarryingBox) == "function" then
            r.player:SetCarryingBox(false)
        end
        if type(r.player.SetSpatulaVisible) == "function" then
            r.player:SetSpatulaVisible(false)
        end
        if type(r.player.ApplyEraOutfit) == "function" then
            r.player:ApplyEraOutfit(bucketYear)
        end
        r.player:Teleport(pSpot.x or 0.4, pSpot.z or -18.4, pSpot.yaw or 172.0)
    end

    if r.npcs ~= nil then
        r.npcs:SetEra(bucketYear)
        if env and type(env.featured_npcs) == "table" then
            for _, fn in ipairs(env.featured_npcs) do
                if type(fn) == "table" and type(fn.id) == "string" then
                    r.npcs:SetNpcEnabled(fn.id, true)
                    if type(r.npcs.SetNpcPatrolEnabled) == "function" then
                        r.npcs:SetNpcPatrolEnabled(fn.id, false)
                    end
                    r.npcs:SetNpcPosition(fn.id, fn.x or 0.0, fn.z or -19.5, fn.yaw or 160.0)
                end
            end
        end
        local focusP = (r.player ~= nil and r.player:GetPosition()) or Vector3(pSpot.x or 0.4, 0.0, pSpot.z or -18.4)
        r.npcs:RefreshVisibility(focusP)
        if type(r.npcs.ApplyEraVisuals) == "function" then
            r.npcs:ApplyEraVisuals(bucketYear)
        end
        r.npcs:Update(0.016, focusP, { pausePatience = true })
    end

    -- 设定最佳篇章电影构图机位（完整展现全新门楼/建筑/地表/天空光影 + 前景主角与差异化 NPC）
    if r.player ~= nil then
        local cPos = (env and env.showcase_cam_pos) or { x = 6.8, y = 4.8, z = -10.8 }
        local cLook = (env and env.showcase_cam_look) or { x = -1.0, y = 2.4, z = -25.8 }
        local cFov = (env and tonumber(env.showcase_fov)) or 52.0
        r.player:SetCustomCameraShot(
            Vector3(cPos.x, cPos.y, cPos.z),
            Vector3(cLook.x, cLook.y, cLook.z),
            cFov
        )
    end

    if r.minimalHud ~= nil then
        r.minimalHud:SetVisible(true)
        r.minimalHud:SetContextAction(nil)
    end
    if type(h.syncCookBarAndArc) == "function" then
        h.syncCookBarAndArc(nil)
    end
    if type(h.refreshHUD) == "function" then
        h.refreshHUD()
    end
    if r.atmosphere ~= nil then
        r.atmosphere:Update(0.016)
    end
    if r.vfx ~= nil and r.player ~= nil then
        r.vfx:Update(0.016, r.player:GetPosition())
    end
    if r.worldOverlay ~= nil and r.player ~= nil then
        r.worldOverlay:PostUpdate(0.016, r.player:GetCamera(), r.player:GetCameraNode())
    end

    local chName = (env and env.name) or tostring(bucketYear)
    return true, string.format("era_showcase_%d:%s", bucketYear, chName)
end

--- 2. 一键触发四大时代黑天鹅大考剧场（2015 / 2018 / 2020 / 2023）
---@param ctx DevTimeConsoleContext
---@param year? integer 默认取当前年份（回落 2018）
---@param opts? { showBeats?: boolean }
---@return boolean ok, string msg
function DevTimeConsole.TriggerBlackSwan(ctx, year, opts)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    local yr = math.floor(tonumber(year) or tonumber(st.year) or 2018)
    DevTimeConsole.JumpToEra(ctx, yr)
    r, h = resolveCtx(ctx)
    st = r.state

    local spec = nil
    local nt = NarrativeTheaterService --[[@as any]]
    if type(nt.BuildBlackSwanScene) == "function" then
        local okBuild, built = pcall(nt.BuildBlackSwanScene, st, yr)
        if okBuild and type(built) == "table" then
            spec = built
        end
    end
    if type(spec) ~= "table" then
        return false, "black_swan_scene_unavailable:" .. tostring(yr)
    end
    spec.fastStoryMode = false
    if rawget(_G, "V") ~= nil or (type(opts) == "table" and opts.showBeats == true) then
        spec.choices = {}
    end
    if type(h.openSceneTheater) == "function" then
        h.openSceneTheater(spec)
        return true, "black_swan_opened:" .. tostring(yr)
    end
    return false, "no_openSceneTheater"
end

--- 辅助：在剧场测试跳转前自动切入对准目标 NPC 的真 3D 过肩机位并清理残留气泡
---@param r table
---@param h table
---@param targetNpcId string
local function snapTheaterCameraToNpc(r, h, targetNpcId)
    if type(h.setTestPresetFreeze) == "function" then
        h.setTestPresetFreeze(true)
    end
    if type(h.syncCookBarAndArc) == "function" then
        h.syncCookBarAndArc(nil)
    end
    if r.worldOverlay ~= nil then
        r.worldOverlay:ClearAll()
    end
    local targetPos = nil
    local curEraYr = math.floor(tonumber(r.state and r.state.year) or 2015)
    if r.npcs ~= nil and type(r.npcs.GetNpcNode) == "function" then
        if targetNpcId == "su_nian" then
            r.npcs:SetSuNianRainRescue(false)
        end
        if type(r.npcs.SetNpcEnabled) == "function" then
            r.npcs:SetNpcEnabled(targetNpcId, true)
        end
        if type(r.npcs.ApplyEraVisuals) == "function" then
            r.npcs:ApplyEraVisuals(curEraYr)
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
        if type(r.player.ApplyEraOutfit) == "function" then
            r.player:ApplyEraOutfit(curEraYr)
        end
        -- 苏念位于 (-7.5, -12.5)，西侧 2m 为南门纪念碑 (-9.5, -12.5)；主角站东侧空旷广场 (+0.90, +2.15) 配合 5 射线避障机位彻底通透零遮挡
        local standX = targetPos.x + (targetNpcId == "su_nian" and 0.90 or 1.45)
        local standZ = targetPos.z + (targetNpcId == "su_nian" and 2.15 or 1.85)
        local faceNpcYaw = math.deg(math.atan(targetPos.x - standX, targetPos.z - standZ))
        r.player:Teleport(standX, standZ, faceNpcYaw)
        if r.npcs ~= nil and type(r.npcs.SetNpcPosition) == "function" then
            local npcToPlayerYaw = math.deg(math.atan(standX - targetPos.x, standZ - targetPos.z))
            r.npcs:SetNpcPosition(targetNpcId, targetPos.x, targetPos.z, npcToPlayerYaw)
            r.npcs:RefreshVisibility(targetPos)
            if type(r.npcs.ApplyEraVisuals) == "function" then
                r.npcs:ApplyEraVisuals(curEraYr)
            end
            r.npcs:Update(0.016, Vector3(standX, 0.0, standZ), { pausePatience = true })
        end
        r.player:ClearCustomCameraShot()
        if type(r.player.EnterTheaterCamera) == "function" then
            r.player:EnterTheaterCamera(targetPos, true)
        end
    end
end

--- 3. 一键构造 2020 苛待背景并触发 2021 陈小满动态犹大背叛剧场
---@param ctx DevTimeConsoleContext
---@param opts? { showBeats?: boolean }
---@return boolean ok, string msg
function DevTimeConsole.TriggerJudas2021(ctx, opts)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    DevTimeConsole.JumpToEra(ctx, 2021)
    r, h = resolveCtx(ctx)
    st = r.state

    -- 构造 2020 资金吃紧 + 苛待伤疤前置条件，确保犹大触发态完整
    st.startup.company_cash = 1800.0
    st.memory = st.memory or {}
    st.memory.scars = st.memory.scars or {}
    st.memory.scars["scar_squeeze_team"] = true
    if type(st.family_state) == "table" and type(st.family_state.npcs) == "table" and type(st.family_state.npcs.chen_xiaoman) == "table" then
        st.family_state.npcs.chen_xiaoman.relation = math.min(tonumber(st.family_state.npcs.chen_xiaoman.relation) or 45, 38)
    end

    local spec = nil
    local nt = NarrativeTheaterService --[[@as any]]
    if type(nt.BuildJudas2021Scene) == "function" then
        local okBuild, built = pcall(nt.BuildJudas2021Scene, st)
        if okBuild and type(built) == "table" then
            spec = built
        end
    end
    if type(spec) ~= "table" then
        return false, "judas_2021_scene_unavailable"
    end
    spec.fastStoryMode = false
    if rawget(_G, "V") ~= nil or (type(opts) == "table" and opts.showBeats == true) then
        spec.choices = {}
    end
    snapTheaterCameraToNpc(r, h, "chen_xiaoman")
    if type(h.openSceneTheater) == "function" then
        h.openSceneTheater(spec)
        return true, "judas_2021_opened"
    end
    return false, "no_openSceneTheater"
end

--- 4. 一键注入 2023+ AI 替回记录并触发 2030 当面拆穿核爆剧场
---@param ctx DevTimeConsoleContext
---@param opts? { showBeats?: boolean }
---@return boolean ok, string msg
function DevTimeConsole.TriggerAiExposed2030(ctx, opts)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    DevTimeConsole.JumpToEra(ctx, 2030)
    r, h = resolveCtx(ctx)
    st = r.state
    st.world.hour = 19.6
    st.world.weather = "clear"
    if r.atmosphere ~= nil then
        r.atmosphere:SetTimeOfDay(19.6)
        r.atmosphere:SetWeather("clear")
    end
    if r.npcs ~= nil then
        r.npcs:SetEra(2030)
        if type(r.npcs.ApplyEraVisuals) == "function" then
            r.npcs:ApplyEraVisuals(2030)
        end
    end

    local nt = NarrativeTheaterService --[[@as any]]
    if type(nt.ToggleAiAutoReply) == "function" then
        pcall(nt.ToggleAiAutoReply, st, true)
    end
    if type(nt.TriggerAiAutoReplyTick) == "function" then
        pcall(nt.TriggerAiAutoReplyTick, st, "su_nian")
        pcall(nt.TriggerAiAutoReplyTick, st, "mother")
    else
        st.ai_reply = {
            enabled = true,
            count = 14,
            targets = { su_nian = 8, mother = 6 },
            samples = { "收到你的情绪，建议多喝热水、保持积极心态。" },
        }
    end

    local spec = nil
    if type(nt.BuildAiExposed2030Scene) == "function" then
        local okBuild, built = pcall(nt.BuildAiExposed2030Scene, st)
        if okBuild and type(built) == "table" then
            spec = built
        end
    end
    if type(spec) ~= "table" then
        return false, "ai_exposed_2030_scene_unavailable"
    end
    spec.fastStoryMode = false
    if rawget(_G, "V") ~= nil or (type(opts) == "table" and opts.showBeats == true) then
        spec.choices = {}
    end
    snapTheaterCameraToNpc(r, h, "su_nian")
    if type(h.openSceneTheater) == "function" then
        h.openSceneTheater(spec)
        return true, "ai_exposed_2030_opened"
    end
    return false, "no_openSceneTheater"
end

--- 5. 一键装配示范商业词条与灵魂伤疤，并打开「时代风口词条盘」构筑界面
---@param ctx DevTimeConsoleContext
---@return boolean ok, string msg
function DevTimeConsole.OpenSynergyDeck(ctx)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    if type(h.resetAllUiAndModals) == "function" then
        h.resetAllUiAndModals()
    end
    ensureEraBaseline(st, math.max(2018, math.floor(tonumber(st.year) or 2018)))
    st.resources.blueprint = math.max(tonumber(st.resources.blueprint) or 0, 12)

    local synergySvc = tryRequire("core.EraSynergyService")
    if synergySvc ~= nil and type(synergySvc.GetDeckView) == "function" and type(synergySvc.EquipCard) == "function" then
        local okView, view = pcall(synergySvc.GetDeckView, st)
        if okView and type(view) == "table" and type(view.cards) == "table" then
            local slotIdx = 1
            for _, card in ipairs(view.cards) do
                if slotIdx > 3 then
                    break
                end
                if type(card) == "table" and type(card.id) == "string" and (card.unlocked ~= false) then
                    pcall(synergySvc.EquipCard, st, card.id, slotIdx)
                    slotIdx = slotIdx + 1
                end
            end
        end
    end

    -- 写入 1 枚符合当前年代护栏的伤疤示范（展示「商业归肉鸽，道德归伤疤」红锁伤疤栏）
    local demoScarId = (math.floor(tonumber(st.year) or 2018) >= 2023) and "SCAR_AI_COLD_REPLY" or "SCAR_PREFAB_SHORTCUT"
    if type(MemoryService.AddScar) == "function" then
        pcall(MemoryService.AddScar, st, demoScarId, { year = math.floor(tonumber(st.year) or 2018), source = "dev_demo" })
    else
        st.memory = st.memory or {}
        st.memory.scars = st.memory.scars or {}
        st.memory.scars[demoScarId] = true
    end

    syncAllVisuals(r, h)
    if type(h.openSynergyDeckModal) == "function" then
        h.openSynergyDeckModal()
        return true, "synergy_deck_opened"
    elseif type(h.openLifePanel) == "function" then
        h.openLifePanel("blueprint", "synergy")
        return true, "synergy_deck_opened"
    end
    return false, "no_openSynergyDeckModal"
end

--- 5b. 一键打开「时代风口 · 商业词条三选一」轻肉鸽发牌弹窗
---@param ctx DevTimeConsoleContext
---@return boolean ok, string msg
function DevTimeConsole.OpenSynergyDraft(ctx)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    if type(h.resetAllUiAndModals) == "function" then
        h.resetAllUiAndModals()
    end
    local yr = math.max(2020, math.floor(tonumber(st.year) or 2020))
    if yr > math.floor(tonumber(st.year) or 2015) then
        st.year = yr
        st.world = st.world or {}
        st.world.era_year = yr
    end
    ensureEraBaseline(st, yr)

    -- 预清其余槽位并在第 1 格预装飞轮起点卡 syn_night_lantern_queue，确保展示「1/5 槽位」与候选卡闪金「烟火流量飞轮 x1.65!」预告徽标
    local synergySvc = tryRequire("core.EraSynergyService")
    if synergySvc ~= nil and type(synergySvc.EquipCard) == "function" then
        if type(synergySvc.UnequipSlot) == "function" then
            for sIdx = 1, 6 do
                pcall(synergySvc.UnequipSlot, st, sIdx)
            end
        end
        pcall(synergySvc.EquipCard, st, "syn_night_lantern_queue", 1)
    end

    syncAllVisuals(r, h)
    if type(h.openSynergyDraftModal) == "function" then
        local opened = h.openSynergyDraftModal(string.format("%d 时代风口 · 商业词条三选一", yr))
        return opened == true, opened and "synergy_draft_opened" or "synergy_draft_empty"
    end
    return false, "no_openSynergyDraftModal"
end

--- 5c. 一键直达复活后的「经营蓝图科技树」子页（预置 10 点蓝图点可直观验收集点与解锁）
---@param ctx DevTimeConsoleContext
---@return boolean ok, string msg
function DevTimeConsole.OpenBlueprintTree(ctx)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    if type(h.resetAllUiAndModals) == "function" then
        h.resetAllUiAndModals()
    end
    ensureEraBaseline(st, math.max(2018, math.floor(tonumber(st.year) or 2018)))
    st.resources.blueprint = math.max(tonumber(st.resources.blueprint) or 0, 10)
    syncAllVisuals(r, h)
    if type(h.openLifePanel) == "function" then
        h.openLifePanel("blueprint", "tree")
        return true, "blueprint_tree_opened"
    end
    return false, "no_openLifePanel"
end

--- 6. 一键注入丰富的真实事迹并打开毒舌「平行人生热敏超市小票」终局页面
---@param ctx DevTimeConsoleContext
---@return boolean ok, string msg
function DevTimeConsole.OpenThermalReceipt(ctx)
    local r, h = resolveCtx(ctx)
    local st = r.state
    if type(st) ~= "table" then
        return false, "no_state"
    end
    DevTimeConsole.JumpToEra(ctx, 2035)
    r, h = resolveCtx(ctx)
    st = r.state

    local mem = MemoryService --[[@as any]]
    if type(mem.RecordDeed) == "function" then
        pcall(mem.RecordDeed, st, "linmo_free_egg", {
            year = 2015,
            label = "暴雨夜偷偷给林默多打一颗蛋（免单）",
            priceText = "-¥2.00",
            roastNote = "心软得像烤冷面里的溏心蛋",
        })
        pcall(mem.RecordDeed, st, "lu_extra_spicy", {
            year = 2020,
            label = "被裁夜给西装陆志远狠刷两勺暴辣酱",
            priceText = "¥0.00",
            roastNote = "用辣味替体面人找了个流泪借口",
        })
        pcall(mem.RecordDeed, st, "ai_auto_reply_abuse", {
            year = 2023,
            label = "开启 AI 替回敷衍苏念 14 次",
            priceText = "真心 -100%",
            roastNote = "赛博周扒皮认证：多喝热水模板王",
            scarId = "scar_ai_reply",
        })
    end
    GameState.AddMilestone(st, "stall_lv4", "建成 Lv4 临街玻璃门实体旗舰店")
    GameState.AddMilestone(st, "finale_2035", "2035 大学南门毕业 20 周年重逢")

    -- 写入 4 组实装时代抉择 ID，确保热敏小票右下角「平行宇宙全服选择占比」真实匹配对齐后的玩家选择
    st.stats = st.stats or {}
    st.stats.era_choices = st.stats.era_choices or {}
    st.stats.era_choices.era_2018_viral = "angel_pitch_fasttrack"
    st.stats.era_choices.era_2020_resilience = "fair_price_supply"
    st.stats.era_choices.era_2023_ai_wave = "opc_pure_ai"
    st.stats.era_choices.era_2030_letter = "expand_horizon"

    syncAllVisuals(r, h)
    if type(h.openEndingReceipt) == "function" then
        h.openEndingReceipt({ isFinale2035 = true, markFinished = false, skipMeta = true, initialTab = "thermal" })
        return true, "thermal_receipt_opened"
    end
    return false, "no_openEndingReceipt"
end

--- 7. 一键构造铁板「以做代说」VIP 实操现场（"linmo"=2015 暴雨林默余额 ¥11.4 | "lu"=2020 被裁夜西装陆志远）
---@param ctx DevTimeConsoleContext
---@param vipKind? "linmo"|"lu"
---@return boolean ok, table|nil arcState
function DevTimeConsole.SetupVipSilentCook(ctx, vipKind)
    local r, h = resolveCtx(ctx)
    if not r.initialized then
        return false, nil
    end
    local isLu = (vipKind == "lu" or vipKind == "lu_zhiyuan")
    local targetYear = isLu and 2020 or 2015

    if type(h.setTestPresetFreeze) == "function" then
        h.setTestPresetFreeze(true)
    end
    if type(h.resetAllUiAndModals) == "function" then
        h.resetAllUiAndModals()
    end
    if r.npcs ~= nil then
        r.npcs:ClearCustomers()
    end

    local s = GameState.New({ regret_id = "REGRET_05" })
    s.world.hour = 21.2
    s.world.weather = "rain"
    s.year = targetYear
    s.world.era_year = targetYear
    s.resources.cash = isLu and 18500.0 or 620.0
    s.resources.reputation = isLu and 85 or 36
    s.buildings.stall_level = isLu and 2 or 1
    s.buildings.stall_stock = 18
    s.buildings.stall_cashbox = 280.0
    s.buildings.rain_awning_up = true
    QuestManager.Init(s)
    -- 推进主线至对应暴雨急单/保供阶段，避免左上追踪卡残留「走出大学南门」
    local completedIds = isLu
        and { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05", "MQ_06", "MQ_07", "MQ_08", "MQ_09", "MQ_10", "MQ_02_01", "MQ_02_02", "MQ_02_03" }
        or { "MQ_01", "MQ_02", "MQ_03", "MQ_04", "MQ_05" }
    for _, qid in ipairs(completedIds) do
        s.quests.states[qid] = "COMPLETED"
        local qdef = QuestManager.GetDef(qid)
        if qdef then
            s.quests.progress[qid] = qdef.target_count or 1
        end
    end
    s.quests.completed_count = #completedIds
    local activeQid = isLu and "MQ_03_01" or "MQ_06"
    QuestManager.StartQuest(s, activeQid)
    QuestManager.SetTrackedQuest(s, activeQid)
    if not isLu then
        s.quests.sub_progress["MQ_06"] = s.quests.sub_progress["MQ_06"] or {}
        s.quests.sub_progress["MQ_06"][1] = 1
    end
    if isLu then
        TimeCycleManager.AdvanceEra(s, 2020)
        s.world.weather = "rain"
        s.world.hour = 21.4
    end

    if type(h.setState) == "function" then
        h.setState(s)
    end
    if type(h.bindGameState) == "function" then
        h.bindGameState(s, false)
    end

    r, h = resolveCtx(ctx)
    -- 清除 bindGameState 自动触发 MQ_06 可能生成的排队/苏念气泡，下面精准仅挂 1 条 VIP 现场气泡
    if r.npcs ~= nil then
        r.npcs:ClearCustomers()
    end
    if r.worldOverlay ~= nil then
        r.worldOverlay:ClearAll()
    end
    if r.player ~= nil then
        r.player:Teleport(-17.8, 3.0, 90.0)
        r.player:SetCameraMode("stall_work")
        if type(r.player.SetSpatulaVisible) == "function" then
            r.player:SetSpatulaVisible(true)
        end
    end
    if r.vfx ~= nil then
        r.vfx:SetGrillSmokeActive(true)
        r.vfx:SetRainActive(true)
    end
    if r.atmosphere ~= nil then
        r.atmosphere:SetWeather("rain")
        r.atmosphere:SetTimeOfDay(21.2)
    end
    local vipCid = nil
    if r.stallGameplay ~= nil and type(r.stallGameplay.SpawnVipCustomer) == "function" then
        vipCid = r.stallGameplay:SpawnVipCustomer(isLu and "lu_zhiyuan" or "lin_mo", true)
    elseif r.npcs ~= nil then
        vipCid = r.npcs:SpawnCustomer({
            sku_id = isLu and "sku_egg" or "sku_deluxe",
            sku_label = isLu and "暴辣烤冷面" or "双蛋烤冷面",
            short_label = isLu and "暴辣" or "双蛋",
            price = isLu and 12 or 15,
            price_text = isLu and "¥12" or "¥15",
            is_lin_mo = not isLu,
            vip_id = isLu and "lu_zhiyuan" or "lin_mo",
            customer_id = isLu and "lu_zhiyuan" or "lin_mo",
            patience = 58,
            instant_at_slot = true,
        })
    end

    local prog = isLu and 0.42 or 0.18
    if r.stallGameplay ~= nil then
        r.stallGameplay.inCookRing_ = true
        local cookDur = StallService.GetCookDuration(s)
        r.stallGameplay.cookElapsed_ = cookDur * prog
        r.stallGameplay.dishToppingDone_ = isLu
        r.stallGameplay.dishSauceDone_ = false
    end

    if r.npcs ~= nil then
        r.npcs:RefreshVisibility(Vector3(-17.8, 0.0, 3.0))
    end
    if r.player ~= nil then
        r.player:SetCustomCameraShot(Vector3(-10.4, 4.1, -1.4), Vector3(-18.0, 1.35, 2.9), 46.0)
    end
    if r.worldOverlay ~= nil then
        -- 移除 SpawnVipCustomer 自动生成的常规 cust_<cid> 气泡，保证 VIP 头顶仅留 1 条精准剧情气泡零重叠！
        if vipCid ~= nil then
            r.worldOverlay:RemoveBubble("cust_" .. tostring(vipCid))
        end
        r.worldOverlay:SetBubble("vip_silent_cust", {
            pos = Vector3(-15.0, 0.0, 3.0),
            tag = isLu and "陆志远" or "林默",
            text = isLu and "老板多刷点辣，今天风太大" or "余额 ¥11.4 · 只要原味就行",
            tone = "amber",
            progress = 0.85,
            yOffset = 2.15,
        })
    end

    local arcState = (r.stallGameplay ~= nil and type(r.stallGameplay.GetGriddleArcState) == "function")
        and r.stallGameplay:GetGriddleArcState()
        or {
            visible = true,
            worldPos = (r.street ~= nil and r.street:GetGrillWorldPos()) or Vector3(-19.4, 1.35, 3.15),
            progress = prog,
            heatZoneMin = 0.62,
            heatZoneMax = 0.98,
            inGolden = false,
            stage = isLu and "sauce" or "topping",
            combo = 1,
            feverTimer = 0.0,
            feverMax = 15.0,
            vipPrompt = isLu and {
                npcId = "lu_zhiyuan",
                actionKind = "sauce",
                label = "狠刷两勺暴辣酱",
                subLabel = "被裁雨夜 · 辣椒呛出体面眼泪",
                deedId = "lu_extra_spicy",
            } or {
                npcId = "lin_mo",
                actionKind = "topping",
                label = "多加一颗蛋 · 免单",
                subLabel = "余额 ¥11.4 · 悄悄多打一颗蛋",
                deedId = "linmo_free_egg",
            },
        }

    if r.minimalHud ~= nil then
        r.minimalHud:SetVisible(true)
    end
    if type(h.syncCookBarAndArc) == "function" then
        h.syncCookBarAndArc(arcState)
    end
    if type(h.refreshHUD) == "function" then
        h.refreshHUD()
    end
    if r.worldOverlay ~= nil and r.player ~= nil then
        r.worldOverlay:PostUpdate(0.016, r.player:GetCamera(), r.player:GetCameraNode())
    end
    return true, arcState
end

return DevTimeConsole
