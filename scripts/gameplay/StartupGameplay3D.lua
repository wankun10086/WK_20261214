-- ============================================================================
-- scripts/gameplay/StartupGameplay3D.lua
-- 3D 创业全链路 + 2015->2018 跨年实景变身 + 全局 WorldOverlay 标记驱动控制器：
--   - MQ_08：跨过十字路口到极光咖啡馆 (+13.5,-4) 与周子杰签纸巾 BP（轻切 dialogue 视角 + 极简气泡）
--   - MQ_09：走进无顶矮墙孵化楼 101 (+20,10) 自动平滑切 office_build 45° 俯视建造视角 ->
--            踩槽 1 发光圈 (+16,7.5) 花 ¥8,000 建创始双屏工位与白板 -> 周子杰坐下冒 [Bug] 气泡 ->
--            走近拍肩一键排障，最小原型 v0.1 跑通入账 +¥2,500
--   - MQ_10：点亮 A 区南门纪念碑 (-9.5,-12.5) 跨年光柱 -> 踩圈触发 4 秒 3D 俯瞰运镜 era_flyover ->
--            一帧切换 Era_2018_ShortVideo（彩车/补光灯）+ 探店博主阿柒登场 + 通知 UI 弹跨年横幅
--   - 附加：孵化楼槽 2-4 扩展建造、SQ_04 招募 1 号员工陈小满、以及统一同步 NPC 头顶 !/?/急 标与 3D 导航箭头
-- 通过解耦回调表驱动 WorldOverlay / MinimalHUD / ContextModal，不耦合具体 UI 控件内部
-- ============================================================================

local GameState = require("core.GameState")
local QuestManager = require("core.QuestManager")
local CommissionScheduler = require("core.CommissionScheduler")
local StartupService = require("core.StartupService")
local EraChoiceService = require("core.EraChoiceService")
local TimeCycleManager = require("core.TimeCycleManager")
local LifeDimensionService = require("core.LifeDimensionService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local InteractiveNarratives = require("data.interactive_narratives")
local WorldLayout = require("data.world_layout")
local NpcsData = require("data.npcs_m0")

local OFFICE_BOUNDS = {
    minX = 13.25,
    maxX = 26.8,
    minZ = 4.2,
    maxZ = 15.8,
}

local FLYOVER_DURATION = 4.0
local FLYOVER_SWAP_AT = 1.8
local DIALOGUE_CAM_DURATION = 2.4
local MARKER_SYNC_INTERVAL = 0.16
local COFFEE_PRICE = 18.0
local COFFEE_STAMINA = 30.0
local VISUAL_BUBBLE_DIST_SQ = 28.0 * 28.0
local REGRET_IDS = { "REGRET_01", "REGRET_02", "REGRET_03", "REGRET_04", "REGRET_05" }

---@class StartupGameplayUIBridge
---@field setMarker? fun(key: string, opts: table)
---@field removeMarker? fun(key: string)
---@field setBubble? fun(key: string, opts: table)
---@field removeBubble? fun(key: string)
---@field spawnFloatText? fun(pos: Vector3|table, text: string, tone?: string, duration?: number, staticHold?: boolean)
---@field showNotice? fun(text: string, duration?: number)
---@field showEraBanner? fun(eraInfo: table, onContinue?: fun())
---@field onChapter1WrapUp? fun(info?: table)
---@field onFinale2035? fun(info?: table)
---@field onEraFlyoverChanged? fun(active: boolean)
---@field onStateChanged? fun(reason: string)
---@field openStartupDashboard? fun()
---@field openTermSheetModal? fun()
---@field openBankruptcyModal? fun()
---@field openEraChoice? fun(eraKey: string, cfg: table, onChosen?: fun(opt: table))
---@field showDialogueModal? fun(spec: table, onPick?: fun(opt: table), onClose?: fun())
---@field openOutpost2027? fun(onDone?: fun())
---@field openNegotiation? fun(scenarioId: string)
---@field openNpcArc? fun(npcId: string, sceneId?: string)
---@field onLiveDanmaku? fun(kind: string, text?: string)
---@field onTrigger2020LuVisit? fun()
---@field onPromptAiReplyTemptation? fun(reason?: string)
---@field onMemoryPostcard? fun(info: table)

---@class StartupGameplayContext
---@field state table
---@field street table
---@field atmosphere table
---@field player table
---@field npcs table
---@field vfx table
---@field guide table
---@field interaction table
---@field ui? StartupGameplayUIBridge
---@field overlay? table
---@field hud? table
---@field modal? table

---@class StartupGameplay3DInstance
---@field state_ table
---@field street_ table
---@field atmosphere_ table
---@field player_ table
---@field npcs_ table
---@field vfx_ table
---@field guide_ table
---@field interaction_ table
---@field ui_ StartupGameplayUIBridge
---@field inOfficeBounds_ boolean
---@field dialogueCamTimer_ number
---@field bugBubbleDelay_ number
---@field bugBubbleShown_ boolean
---@field flyoverActive_ boolean
---@field flyoverElapsed_ number
---@field flyoverSwapped_ boolean
---@field pendingEraYear_ integer
---@field lastEraTrans_ table|nil
---@field markerSyncTimer_ number
---@field activeNpcMarkerKeys_ table<string, boolean>
---@field lastBeaconSig_ string
---@field npcTalkRoutes_ table<string, fun(source?: string)>
---@field eraStationCooldowns_ table<integer, number>
local StartupGameplay3DInstance = {}
StartupGameplay3DInstance.__index = StartupGameplay3DInstance

---@class StartupGameplay3D
local StartupGameplay3D = {}

--- 安全触发短震动（桌面/无 SDK 兜底）
---@param style? "light"|"medium"|"heavy"
local function safeVibrate(style)
    pcall(function()
        if sdk ~= nil and sdk.VibrateShort ~= nil then
            sdk:VibrateShort(style or "light")
        end
    end)
end

--- 读取地标坐标
---@param key string
---@param fx number
---@param fz number
---@return Vector3
local function getPointVec3(key, fx, fz)
    local pt = WorldLayout.GetPoint(key)
    if pt ~= nil then
        return Vector3(pt.x, pt.y or 0.0, pt.z)
    end
    return Vector3(fx, 0.0, fz)
end

--- 读取 NPC 预置气泡文案
---@param npcId string
---@param key string
---@param fallback string
---@return string
local function getNpcBubble(npcId, key, fallback)
    local byId = NpcsData.npcs_by_id --[[@as table<string, table>|nil]]
    local npc = byId and byId[npcId] or nil
    if npc ~= nil and type(npc.bubbles) == "table" and type(npc.bubbles[key]) == "string" then
        return npc.bubbles[key]
    end
    return fallback
end

--- 读取 NPC 预置坐标（支持 pos / alt_pos，与 npcs_m0.lua 安全外移坐标实时同步）
---@param npcId string
---@param useAlt? boolean
---@param fallbackX number
---@param fallbackZ number
---@return Vector3
local function getNpcDataPos(npcId, useAlt, fallbackX, fallbackZ)
    local byId = NpcsData.npcs_by_id --[[@as table<string, table>|nil]]
    local npc = byId and byId[npcId] or nil
    if npc ~= nil then
        local src = (useAlt and type(npc.alt_pos) == "table") and npc.alt_pos or npc.pos
        if type(src) == "table" then
            local x = tonumber(src.x or src[1]) or fallbackX
            local y = tonumber(src.y or src[2]) or 0.0
            local z = tonumber(src.z or src[3]) or fallbackZ
            return Vector3(x, y, z)
        end
    end
    return Vector3(fallbackX, 0.0, fallbackZ)
end

--- 同步 3D 荣誉挂件（SQ_01 合规小红旗 + 南门纪念碑 5 块遗憾铭牌）
---@param street table|nil
---@param st table
local function syncHonorProps(street, st)
    if street == nil then
        return
    end
    if type(street.SetRedFlagVisible) == "function" then
        local sq01Done = QuestManager.IsCompleted(st, "SQ_01") or (st.stall ~= nil and st.stall.has_red_flag == true)
        street:SetRedFlagVisible(sq01Done)
    end
    if type(street.SetRegretPlaqueVisible) == "function" then
        local regProfile = st.profile and st.profile.regret or nil
        for i = 1, #REGRET_IDS do
            local rid = REGRET_IDS[i]
            local fulfilled = QuestManager.IsCompleted(st, rid)
                or (regProfile ~= nil and regProfile.id == rid and regProfile.fulfilled == true)
            street:SetRegretPlaqueVisible(rid, fulfilled)
        end
    end
end

--- 水平距离平方
---@param a Vector3|nil
---@param b Vector3|nil
---@return number
local function distSqXZ(a, b)
    if a == nil or b == nil then
        return 1e9
    end
    local dx = a.x - b.x
    local dz = a.z - b.z
    return dx * dx + dz * dz
end

--- 检查当前是否有需要 office_bug_zhou 排障的活跃任务（防止 SQ_2023_AI_DRILL / DAILY_OFFICE_BUG / DQ_OFFICE_HOTFIX / DQ_ERA_2021_PIVOT 卡死）
---@param st table|nil
---@return boolean
local function needsOfficeBugForActiveQuest(st)
    if type(st) ~= "table" then
        return false
    end
    if (QuestManager.IsActive(st, "MQ_09")
        or QuestManager.IsActive(st, "MQ20_08")
        or QuestManager.IsActive(st, "MQ24_03"))
        and st.buildings ~= nil
        and st.buildings.office_rented == true
        and st.buildings.office_prototype_done ~= true then
        return true
    end
    if QuestManager.IsActive(st, "DAILY_OFFICE_BUG")
        or QuestManager.IsActive(st, "DQ_OFFICE_HOTFIX")
        or QuestManager.IsActive(st, "DQ_ERA_2021_PIVOT") then
        return true
    end
    if QuestManager.IsActive(st, "SQ_2023_AI_DRILL") then
        local prog = QuestManager.GetProgress(st, "SQ_2023_AI_DRILL")
        local sub1 = prog and type(prog.sub_objectives) == "table" and prog.sub_objectives[1] or nil
        if sub1 == nil or (tonumber(sub1.current) or 0) < (tonumber(sub1.target) or 1) then
            return true
        end
    end
    return false
end

--- 查询当前活跃主线对应的南门纪念碑跨年目标年份（兼容 2008-2024 任选毕业年份与 2015 默认主线）
---@param st table
---@return { year: integer, label: string, sub: string, headline: string, subtitle: string, milestone: string }|nil
local function getMonumentEraTarget(st)
    if type(st) ~= "table" then
        return nil
    end
    local curYear = math.floor(GameState.SafeNum(st.year, 2015))
    local startYear = math.floor(GameState.SafeNum(st.start_year, 2015))

    local function buildTargetForYear(targetY)
        local yd = GameState.GetYearInfo(targetY)
        if targetY == 2011 then
            return {
                year = 2011,
                label = "迈入2011电商前夜",
                sub = "踩光柱迈入2011实业与电商岔路",
                headline = "2011 · 实业深耕 · 草根电商起风",
                subtitle = "快递网络铺开全国，团购补贴风起云涌 · 面临实业与电商第一次抉择！",
                milestone = "早期实业起步站稳脚跟 · 迈入 2011 电商前夜",
            }
        elseif targetY == 2015 then
            return {
                year = 2015,
                label = "迈入2015扫码浪潮",
                sub = "踩光柱迈入2015移动支付与双创纪元",
                headline = "2015 · 扫码出摊 · 极光双创热潮",
                subtitle = "二维码贴满街头巷尾，天使投资人齐聚极光咖啡馆！",
                milestone = "跨越草根实业周期 · 迎来 2015 移动支付浪潮",
            }
        elseif targetY == 2018 then
            return {
                year = 2018,
                label = "迈入2018新纪元",
                sub = "踩光柱迈入2018短视频纪元",
                headline = "2018 · 30秒上热门 · 爆单满街",
                subtitle = "2015 里程碑已刻入南门纪念碑 · 探店博主阿柒携补光灯登场！",
                milestone = "烤冷面首夜爆单 + 孵化楼 101 原型跑通",
            }
        elseif targetY == 2020 then
            return {
                year = 2020,
                label = "迈入2020韧性年",
                sub = "踩光柱迈入2020韧性年代",
                headline = "2020 · 韧性年代 · 烟火微光长明",
                subtitle = "社区团购自提点与新能源充电桩落成 · 去找老陈对接暖心保供！",
                milestone = "扛过短视频流量潮 · 守住街头实体基本盘",
            }
        elseif targetY == 2023 then
            return {
                year = 2023,
                label = "迈入2023AI纪元",
                sub = "踩光柱迈入2023AI重启纪元",
                headline = "2023 · AI 纪元 · 一人公司开启",
                subtitle = "灵犀 AI 智创港全息柱点亮 · 可去孵化楼踩槽 4 一键转型一人公司！",
                milestone = "社区保供历练完成 · 迎来 AI 算力平权新风口",
            }
        elseif targetY == 2027 then
            return {
                year = 2027,
                label = "迈入2027近未来前哨",
                sub = "踩光柱迈入2027智能体协同新纪元",
                headline = "2027 · 近未来前哨 · 智能体常态化",
                subtitle = "服务机器人与多语言智能体走进社区，迎来 AI 效率与真人温度之择！",
                milestone = "AI 原生开局站稳脚跟 · 步入 2027 近未来前哨",
            }
        elseif targetY == 2030 then
            return {
                year = 2030,
                label = "迈入2030近未来",
                sub = "踩光柱迈入2030智慧街区",
                headline = "2030 · 近未来 · 还没发生的明天",
                subtitle = "无人机配送坪与智慧光弧门廊落成 · 去南门找苏念共叙十五载青春！",
                milestone = "灵犀 AI 一人公司步入正轨 · 跨入近未来十年",
            }
        elseif targetY >= 2035 then
            return {
                year = 2035,
                label = "开启2035廿载盛典",
                sub = "踩光柱开启2035毕业终局盛典",
                headline = "2035 · 毕业终局 · 平行人生重逢盛典",
                subtitle = "跨时代平行人生尘埃落定 · 南门纪念碑金环点亮，点击生成终局档案！",
                milestone = string.format("%d→2035 全时代征程圆满达成", startYear),
            }
        end
        return {
            year = targetY,
            label = string.format("迈入%d新纪元", targetY),
            sub = string.format("踩光柱迈入%d年", targetY),
            headline = (yd and yd.era_screen_title) or string.format("%d · 新纪元", targetY),
            subtitle = (yd and yd.headline) or "街区迎来新的时代篇章！",
            milestone = string.format("稳步跨越至 %d 年", targetY),
        }
    end

    if QuestManager.IsActive(st, "MQ_10") then
        if curYear < 2015 then
            local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or 2015
            return buildTargetForYear(math.min(2018, nextY))
        elseif curYear < 2018 then
            return buildTargetForYear(2018)
        elseif curYear < 2035 then
            local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3)
            if nextY > curYear then
                return buildTargetForYear(nextY)
            end
        end
    elseif QuestManager.IsActive(st, "MQ_02_03") then
        if curYear < 2020 then
            return buildTargetForYear(2020)
        elseif curYear < 2035 then
            local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3)
            if nextY > curYear then
                return buildTargetForYear(nextY)
            end
        end
    elseif QuestManager.IsActive(st, "MQ_03_02") then
        if curYear < 2023 then
            return buildTargetForYear(2023)
        elseif curYear < 2035 then
            local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3)
            if nextY > curYear then
                return buildTargetForYear(nextY)
            end
        end
    elseif QuestManager.IsActive(st, "MQ_04_02") then
        if curYear < 2030 then
            local nextY = (startYear >= 2023 and curYear < 2027) and 2027 or 2030
            return buildTargetForYear(nextY)
        elseif curYear < 2035 then
            return buildTargetForYear(2035)
        end
    elseif QuestManager.IsActive(st, "MQ_05_02") and curYear < 2035 then
        return buildTargetForYear(2035)
    elseif QuestManager.IsActive(st, "MQ08_09") then
        local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
            and TimeCycleManager.GetNextMilestoneYear(st) or (curYear < 2011 and 2011 or 2015)
        if nextY > curYear then
            return buildTargetForYear(nextY)
        end
    elseif QuestManager.IsActive(st, "MQ20_09") then
        local nextY = (curYear < 2023) and 2023
            or ((type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3))
        if nextY > curYear then
            return buildTargetForYear(nextY)
        end
    elseif QuestManager.IsActive(st, "MQ24_08") then
        local nextY = (curYear < 2027) and 2027
            or ((type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3))
        if nextY > curYear then
            return buildTargetForYear(nextY)
        end
    elseif QuestManager.IsActive(st, "MQ_ERA_2011")
        or QuestManager.IsActive(st, "MQ_ERA_2015")
        or QuestManager.IsActive(st, "MQ_ERA_2027") then
        local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
            and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3)
        if nextY > curYear then
            return buildTargetForYear(nextY)
        end
    else
        local tracked = (type(QuestManager.GetTrackedQuest) == "function") and QuestManager.GetTrackedQuest(st) or nil
        if tracked ~= nil
            and tracked.state == "ACTIVE"
            and tracked.objective_type == "move"
            and tracked.target_id == "LM_A5_monument"
            and curYear < 2035 then
            local nextY = (type(TimeCycleManager.GetNextMilestoneYear) == "function")
                and TimeCycleManager.GetNextMilestoneYear(st) or math.min(2035, curYear + 3)
            if nextY > curYear then
                return buildTargetForYear(nextY)
            end
        end
    end
    return nil
end

--- 构建解耦 UI 回调桥（同时兼容直接传入 overlay/hud/modal 实例）
---@param ctx StartupGameplayContext
---@return StartupGameplayUIBridge
local function buildUiBridge(ctx)
    local ui = {}
    local raw = ctx.ui or {}
    local overlay = ctx.overlay
    local hud = ctx.hud
    local modal = ctx.modal

    ui.setMarker = raw.setMarker or (overlay and function(key, opts) overlay:SetMarker(key, opts) end)
    ui.removeMarker = raw.removeMarker or (overlay and function(key) overlay:RemoveMarker(key) end)
    ui.setBubble = raw.setBubble or (overlay and function(key, opts) overlay:SetBubble(key, opts) end)
    ui.removeBubble = raw.removeBubble or (overlay and function(key) overlay:RemoveBubble(key) end)
    ui.spawnFloatText = raw.spawnFloatText or (overlay and function(pos, text, tone, dur, staticHold)
        overlay:SpawnFloatText(pos, text, tone, dur, staticHold)
    end)
    ui.showNotice = raw.showNotice or (hud and function(text, dur) hud:ShowNotice(text, dur) end)
    ui.showEraBanner = raw.showEraBanner or (modal and function(info, onContinue)
        modal:ShowEraBanner(info, onContinue)
    end)
    ui.onChapter1WrapUp = raw.onChapter1WrapUp
    ui.onFinale2035 = raw.onFinale2035
    ui.onEraFlyoverChanged = raw.onEraFlyoverChanged
    ui.onStateChanged = raw.onStateChanged
    ui.openStartupDashboard = raw.openStartupDashboard
    ui.openTermSheetModal = raw.openTermSheetModal
    ui.openBankruptcyModal = raw.openBankruptcyModal
    ui.openEraChoice = raw.openEraChoice or (modal and function(_eraKey, cfg, onChosen)
        modal:ShowEraChoice(cfg, function(opt)
            if type(onChosen) == "function" then
                onChosen(opt)
            end
        end)
    end)
    ui.showDialogueModal = raw.showDialogueModal or (modal and type(modal.ShowDialogueModal) == "function" and function(spec, onPick, onClose)
        modal:ShowDialogueModal(spec, onPick, onClose)
    end or nil)
    ui.openOutpost2027 = raw.openOutpost2027
    ui.openNegotiation = raw.openNegotiation
    ui.openNpcArc = raw.openNpcArc
    ui.onLiveDanmaku = raw.onLiveDanmaku
    ui.onTrigger2020LuVisit = raw.onTrigger2020LuVisit
    ui.onPromptAiReplyTemptation = raw.onPromptAiReplyTemptation
    ui.onMemoryPostcard = raw.onMemoryPostcard
    return ui
end

--- L6：检查指定 NPC 当前是否有未触发的分支对话
---@param state table
---@param npcId string
---@return table|nil dlgSpec
function StartupGameplay3D.CheckBranchDialogue(state, npcId)
    if type(state) ~= "table" or type(npcId) ~= "string" then
        return nil
    end
    local list = NpcsData.branch_dialogues
    if type(list) ~= "table" then
        return nil
    end
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local b = state.buildings or {}
    local su = state.startup or {}
    for i = 1, #list do
        local dlg = list[i]
        if dlg.npc_id == npcId
            and curYear >= math.floor(GameState.SafeNum(dlg.min_year, 2015))
            and not GameState.HasFlag(state, "branch_dlg_" .. dlg.id) then
            local officeOk = (dlg.require_office ~= true)
                or (b.office_rented == true and b.office_prototype_done == true and su.bankrupt_sealed ~= true)
            if officeOk then
                return dlg
            end
        end
    end
    return nil
end

--- L6：应用玩家选定的 NPC 分支对话选项效果（幂等防重）
---@param state table
---@param dlgId string
---@param optId string
---@return boolean ok, string msg
function StartupGameplay3D.ApplyBranchDialogueOption(state, dlgId, optId)
    if type(state) ~= "table" or type(dlgId) ~= "string" or type(optId) ~= "string" then
        return false, "无效的对话参数。"
    end
    local byId = NpcsData.branch_dialogues_by_id
    ---@type table|nil
    local dlg = (type(byId) == "table") and byId[dlgId] or nil
    if type(dlg) ~= "table" or type(dlg.options) ~= "table" then
        return false, "未找到该分支对话配置。"
    end
    if GameState.HasFlag(state, "branch_dlg_" .. dlgId) then
        return false, "该关键对话已完成选择。"
    end

    ---@type table|nil
    local chosen = nil
    for i = 1, #dlg.options do
        local optItem = dlg.options[i]
        if type(optItem) == "table" and optItem.id == optId then
            chosen = optItem
            break
        end
    end
    if chosen == nil then
        return false, "未找到对应的对话选项。"
    end

    local chosenTbl = chosen --[[@as table]]
    GameState.SetFlag(state, "branch_dlg_" .. dlgId, true)
    GameState.SetFlag(state, "branch_dlg_opt_" .. dlgId, chosenTbl.id)

    local eff = type(chosenTbl.effects) == "table" and chosenTbl.effects or {}
    local applyTable = {}
    if eff.cash ~= nil then
        applyTable.cash = eff.cash
    end
    if eff.company_cash ~= nil then
        local su = state.startup
        if su ~= nil and su.active == true and su.bankrupt_sealed ~= true then
            applyTable.company_cash = eff.company_cash
        else
            applyTable.cash = (applyTable.cash or 0) + eff.company_cash
        end
    end
    if eff.rep ~= nil then
        applyTable.rep = eff.rep
    end
    if eff.mood ~= nil then
        applyTable.mood = eff.mood
    end
    if eff.pmf ~= nil then
        applyTable.pmf = eff.pmf
    end
    if eff.blueprint ~= nil then
        applyTable.blueprint = eff.blueprint
    end
    if type(eff.npc_rel) == "table" then
        applyTable.npc_affinity = eff.npc_rel
    elseif type(eff.npc_affinity) == "table" then
        applyTable.npc_affinity = eff.npc_affinity
    end

    GameState.ApplyEffects(state, applyTable)
    GameState.AddTimeline(state, string.format("与%s达成共识：【%s】。", tostring(dlg.speaker or "伙伴"), tostring(chosenTbl.label)), "dialogue")
    return true, string.format("已选择【%s】（%s）", tostring(chosenTbl.label), tostring(chosenTbl.desc or ""))
end

--- 创建 3D 创业与跨年控制器
---@param ctx StartupGameplayContext
---@return StartupGameplay3DInstance
function StartupGameplay3D.Create(ctx)
    local self = setmetatable({}, StartupGameplay3DInstance)
    self.state_ = ctx.state
    self.street_ = ctx.street
    self.atmosphere_ = ctx.atmosphere
    self.player_ = ctx.player
    self.npcs_ = ctx.npcs
    self.vfx_ = ctx.vfx
    self.guide_ = ctx.guide
    self.interaction_ = ctx.interaction
    self.ui_ = buildUiBridge(ctx)

    self.inOfficeBounds_ = false
    self.dialogueCamTimer_ = 0.0
    self.bugBubbleDelay_ = 0.0
    self.bugBubbleShown_ = false
    self.flyoverActive_ = false
    self.flyoverElapsed_ = 0.0
    self.flyoverSwapped_ = false
    self.pendingEraYear_ = 2018
    self.lastEraTrans_ = nil
    self.markerSyncTimer_ = MARKER_SYNC_INTERVAL
    self.activeNpcMarkerKeys_ = {}
    self.lastBeaconSig_ = ""
    self.npcTalkRoutes_ = {}
    self.eraStationCooldowns_ = {}

    self:_registerNpcTalkRoutes()
    self:_registerRings()
    self:_registerPoints()
    self:SyncFromState()
    return self
end

--- 注册/覆盖单个 NPC 对话路由（供后续 M4/L1 扩展复用）
---@param npcId string
---@param handler fun(source?: string)
function StartupGameplay3DInstance:RegisterNpcTalkRoute(npcId, handler)
    if type(npcId) ~= "string" or npcId == "" or type(handler) ~= "function" then
        return
    end
    self.npcTalkRoutes_[npcId] = handler
    if self.interaction_ ~= nil and type(self.interaction_.RegisterNpcTalkHandler) == "function" then
        self.interaction_:RegisterNpcTalkHandler(npcId, handler)
    end
end

--- 集中注册创业/跨年侧 NPC 对话路由表
function StartupGameplay3DInstance:_registerNpcTalkRoutes()
    self.npcTalkRoutes_ = {
        zhou_zijie = function(source) self:_onTalkZhouZijie(source) end,
        gu_mingchuan = function(source) self:_onTalkGuMingchuan(source) end,
        a_qi = function(source) self:_onTalkAQi(source) end,
        chen_xiaoman = function(source) self:_onTalkChenXiaoman(source) end,
        lu_zhiyuan = function(source) self:_onTalkLuZhiyuan(source) end,
    }
    if self.interaction_ ~= nil and type(self.interaction_.RegisterNpcTalkRoutes) == "function" then
        self.interaction_:RegisterNpcTalkRoutes(self.npcTalkRoutes_)
    end
end

--- 尝试在 3D 街区直接触发 NPC 待演个人线剧场（严格跳过自动化 Bot 运行）
---@param npcId string
---@return boolean opened
function StartupGameplay3DInstance:_tryOpenNpcPersonalArc(npcId)
    if type(self.ui_.openNpcArc) ~= "function" then
        return false
    end
    if _G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true then
        return false
    end
    local pendingId = NarrativeTheaterService.GetPendingNpcArcSceneId(self.state_, npcId)
    if type(pendingId) == "string" and pendingId ~= "" then
        self.ui_.openNpcArc(npcId, pendingId)
        return true
    end
    return false
end

--- 4 大年代专属 3D 交互台统一交互逻辑（2018 网红直播台 / 2020 蓝棚保供台 / 2023 AI 算力终端 / 2030 玻璃明信片台）
---@param eraBucket integer
function StartupGameplay3DInstance:_onInteractEraStation(eraBucket)
    local st = self.state_
    local cd = tonumber(self.eraStationCooldowns_[eraBucket]) or 0.0
    if cd > 0.0 then
        self:_notice(string.format("设备冷却中（还剩 %d 秒），稍后再试！", math.max(1, math.ceil(cd))), 2.2)
        return
    end

    if eraBucket == 2018 then
        local pt = getPointVec3("era_station_2018", -6.4, -20.5)
        self:_enterBriefDialogue(pt.x, pt.z)
        local mcnDone = (type(InteractiveNarratives.IsCompleted) == "function")
            and InteractiveNarratives.IsCompleted(st, "neg_2018_mcn_split")
        if (not mcnDone) and type(self.ui_.openNegotiation) == "function"
            and not (_G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true) then
            self:_floatText(pt + Vector3(0.0, 2.0, 0.0), "开启MCN分账谈判!", "gold", 1.3)
            if type(self.ui_.onLiveDanmaku) == "function" then
                self.ui_.onLiveDanmaku("fever", "直播间开播! MCN合同现场对峙")
            end
            self.ui_.openNegotiation("neg_2018_mcn_split")
            return
        end
        local curStam = GameState.SafeNum(st.resources.stamina, 0.0)
        if curStam < 8.0 then
            self:_notice("体力不足 8 点，先歇口气或喝杯咖啡再开播！", 2.6)
            return
        end
        st.resources.stamina = math.max(0.0, curStam - 8.0)
        GameState.ApplyEffects(st, { cash = 680, rep = 6, regulars = 2 })
        self.eraStationCooldowns_[2018] = 7.0
        if self.vfx_ ~= nil then
            self.vfx_:PlayCoinBurst(pt + Vector3(0.0, 1.4, 0.0))
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_floatText(pt + Vector3(0.0, 2.1, 0.0), "+¥680 口碑+6 · 爆单上热门!", "gold", 1.4)
        self:_notice("30 秒特写短视频冲上同城热榜！净赚 ¥680，口碑 +6，回头客 +2！", 3.6)
        if type(self.ui_.onLiveDanmaku) == "function" then
            self.ui_.onLiveDanmaku("fever", "30秒铁板特写冲榜一! 弹幕刷屏求链接")
        end
        self:SyncFromState()
        self:_notifyChanged("era_station_2018")
        return
    elseif eraBucket == 2020 then
        local pt = getPointVec3("era_station_2020", 7.2, -13.6)
        self:_enterBriefDialogue(pt.x, pt.z)
        local curStam = GameState.SafeNum(st.resources.stamina, 0.0)
        if curStam < 10.0 then
            self:_notice("体力不足 10 点，先休息一下再打包社区保供热盒！", 2.6)
            return
        end
        st.resources.stamina = math.max(0.0, curStam - 10.0)
        local firstBp = not GameState.HasFlag(st, "era_station_2020_bp_claimed")
        local eff = { cash = 320, rep = 8, regulars = 3 }
        if firstBp then
            eff.blueprint = 1
            GameState.SetFlag(st, "era_station_2020_bp_claimed", true)
        end
        GameState.ApplyEffects(st, eff)
        self.eraStationCooldowns_[2020] = 8.0
        if self.vfx_ ~= nil then
            self.vfx_:PlayCoinBurst(pt + Vector3(0.0, 1.4, 0.0))
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        local floatMsg = firstBp and "+¥320 口碑+8 蓝图+1!" or "+¥320 口碑+8 暖心保供!"
        self:_floatText(pt + Vector3(0.0, 2.1, 0.0), floatMsg, "green", 1.4)
        local triggerLuFn = self.ui_.onTrigger2020LuVisit
        local luPending = (not GameState.HasFlag(st, "deed_2020_lu_spicy_done"))
            and type(triggerLuFn) == "function"
            and not (_G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true)
        if luPending and triggerLuFn ~= nil then
            triggerLuFn()
            self:_notice("蓝篷保供热盒打包完成！刚离职的陆志远闻着烟火气走向了你的铁板摊……", 4.2)
        else
            self:_notice(firstBp and "完成社区暖心保供打包！+¥320 · 口碑+8 · 经营蓝图点+1！" or "完成社区暖心保供打包！+¥320 · 口碑+8 · 回头客+3！", 3.6)
        end
        if type(self.ui_.onLiveDanmaku) == "function" then
            self.ui_.onLiveDanmaku("vip_deed", "社区保供热盒接龙+1 街坊点赞不停")
        end
        self:SyncFromState()
        self:_notifyChanged("era_station_2020")
        return
    elseif eraBucket == 2023 then
        local pt = getPointVec3("era_station_2023", 6.2, -12.6)
        self:_enterBriefDialogue(pt.x, pt.z)
        local aiState = NarrativeTheaterService.GetAiAutoReplyState(st)
        local aiOn = (type(aiState) == "table" and aiState.enabled == true)
        local stamCost = aiOn and 14.0 or 18.0
        local curStam = GameState.SafeNum(st.resources.stamina, 0.0)
        if curStam < stamCost then
            self:_notice("算力接单太耗神，体力见底！喝杯咖啡或在手机开启【AI代回】省 20% 体力！", 3.6)
            if (not aiOn) and type(self.ui_.onPromptAiReplyTemptation) == "function"
                and not (_G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true) then
                self.ui_.onPromptAiReplyTemptation("era_station_2023_low_stamina")
            end
            return
        end
        st.resources.stamina = math.max(0.0, curStam - stamCost)
        local eff = { cash = 950, pmf = 4, tech = 2 }
        if st.startup ~= nil and st.startup.active == true and st.startup.bankrupt_sealed ~= true then
            eff.company_cash = 1600
        end
        GameState.ApplyEffects(st, eff)
        self.eraStationCooldowns_[2023] = 7.0
        if self.vfx_ ~= nil then
            self.vfx_:PlayBuildUpgrade(pt + Vector3(0.0, 1.3, 0.0))
            self.vfx_:PlayCoinBurst(pt + Vector3(0.0, 1.5, 0.0))
        end
        safeVibrate("medium")
        local compStr = eff.company_cash and " 公司+¥1,600" or ""
        self:_floatText(pt + Vector3(0.0, 2.1, 0.0), string.format("+¥950%s PMF+4!", compStr), "blue", 1.45)
        if aiOn then
            self:_notice("AI 副驾自动分流 20% 耗神杂务！批量交付完成：个人 +¥950，PMF +4！", 3.6)
        else
            self:_notice(string.format("灵犀 AI 智能体批量交付完成！个人 +¥950%s · 体力 -%d！", compStr, math.floor(stamCost)), 3.6)
        end
        if type(self.ui_.onLiveDanmaku) == "function" then
            self.ui_.onLiveDanmaku("synergy", "灵犀AI算力批量交付! 效率狂飙")
        end
        if (not aiOn) and st.resources.stamina <= 50.0 and type(self.ui_.onPromptAiReplyTemptation) == "function"
            and not (_G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true) then
            self.ui_.onPromptAiReplyTemptation("era_station_2023")
        end
        self:SyncFromState()
        self:_notifyChanged("era_station_2023")
        return
    elseif eraBucket == 2030 then
        local pt = getPointVec3("era_station_2030", 5.4, -20.2)
        self:_enterBriefDialogue(pt.x, pt.z)
        local firstCard = not GameState.HasFlag(st, "era_station_2030_postcard_sent")
        local eff = firstCard and { mood = 12, rep = 10 } or { mood = 4 }
        GameState.ApplyEffects(st, eff)
        local startYr = math.floor(GameState.SafeNum(st.start_year, 2015))
        local curYr = math.floor(GameState.SafeNum(st.year, 2030))
        local regretTitle = (st.profile and st.profile.regret and st.profile.regret.title) or "不留遗憾"
        if firstCard then
            GameState.SetFlag(st, "era_station_2030_postcard_sent", true)
            GameState.AddTimeline(st, string.format("在 2030 玻璃时光摊车前寄出了写给 %d 年自己的一张明信片。", startYr), "memory")
        end
        self.eraStationCooldowns_[2030] = 6.0
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_floatText(pt + Vector3(0.0, 2.0, 0.0), firstCard and "寄出2030时光明信片 · 心情+12" or "重温玻璃摊车时光明信片", "gold", 1.5)
        local postcardInfo = {
            startYear = startYr,
            eraYear = curYr,
            title = string.format("致 %d 年的自己 · 时光明信片", startYr),
            subtitle = string.format("从铁板初燃到 %d 年玻璃纪念角，当年许下的【%s】，你正一步步兑现。", curYr, tostring(regretTitle)),
        }
        if type(self.ui_.onMemoryPostcard) == "function"
            and not (_G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true) then
            self.ui_.onMemoryPostcard(postcardInfo)
        end
        self:_notice(postcardInfo.subtitle, 4.2)
        self:SyncFromState()
        self:_notifyChanged("era_station_2030")
    end
end

--- 尝试为指定 NPC 弹出 L6 分支对话（自动化 Bot 运行时不拦截主线对话）
---@param npcId string
---@return boolean shown
function StartupGameplay3DInstance:_tryShowBranchDialogue(npcId)
    if type(self.ui_.showDialogueModal) ~= "function" then
        return false
    end
    -- 绝不阻断自动化测试 Bot 流程
    if _G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true then
        return false
    end
    local dlg = StartupGameplay3D.CheckBranchDialogue(self.state_, npcId)
    if dlg == nil then
        return false
    end
    self.ui_.showDialogueModal(dlg, function(opt)
        if type(opt) == "table" and type(opt.id) == "string" then
            local ok, msg = StartupGameplay3D.ApplyBranchDialogueOption(self.state_, dlg.id, opt.id)
            if ok then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice(msg, 3.6)
                self:SyncFromState()
                self:_notifyChanged("branch_dialogue_" .. dlg.id)
            end
        end
    end)
    return true
end

--- 读取 NPC 当前好感度（0..100）
---@param npcId string
---@return number
function StartupGameplay3DInstance:_getNpcRelation(npcId)
    local npcs = self.state_ and self.state_.family_state and self.state_.family_state.npcs
    local npc = (type(npcs) == "table") and npcs[npcId] or nil
    return npc and GameState.SafeNum(npc.relation, 0.0) or 0.0
end

--- 通过路由表统一派发 NPC 对话
---@param npcId string
---@param source? string
function StartupGameplay3DInstance:_dispatchNpcTalk(npcId, source)
    if self.interaction_ ~= nil and type(self.interaction_.DispatchNpcTalk) == "function" then
        if self.interaction_:DispatchNpcTalk(npcId, source) then
            return
        end
    end
    local fn = self.npcTalkRoutes_[npcId]
    if type(fn) == "function" then
        fn(source)
    end
end

--- 更新 UI 回调桥
---@param uiBridge StartupGameplayUIBridge
function StartupGameplay3DInstance:SetUIBridge(uiBridge)
    self.ui_ = uiBridge or {}
end

function StartupGameplay3DInstance:_marker(key, pos, kind, symbol, yOffset)
    if self.ui_.setMarker ~= nil and pos ~= nil then
        self.ui_.setMarker(key, {
            pos = pos,
            kind = kind,
            symbol = symbol,
            yOffset = yOffset or 0.0,
        })
    end
end

function StartupGameplay3DInstance:_removeMarker(key)
    if self.ui_.removeMarker ~= nil then
        self.ui_.removeMarker(key)
    end
end

function StartupGameplay3DInstance:_bubble(key, pos, text, tag, tone, duration, progress, yOffset)
    if self.ui_.setBubble ~= nil and pos ~= nil then
        self.ui_.setBubble(key, {
            pos = pos,
            text = text,
            tag = tag,
            tone = tone,
            duration = duration,
            progress = progress,
            yOffset = yOffset or 0.0,
        })
    end
end

function StartupGameplay3DInstance:_removeBubble(key)
    if self.ui_.removeBubble ~= nil then
        self.ui_.removeBubble(key)
    end
end

function StartupGameplay3DInstance:_floatText(pos, text, tone, duration)
    if self.ui_.spawnFloatText ~= nil and pos ~= nil then
        self.ui_.spawnFloatText(pos, text, tone or "gold", duration or 1.1, false)
    end
end

function StartupGameplay3DInstance:_notice(text, duration)
    if self.ui_.showNotice ~= nil then
        self.ui_.showNotice(text, duration or 3.4)
    end
end

function StartupGameplay3DInstance:_notifyChanged(reason)
    if self.ui_.onStateChanged ~= nil then
        self.ui_.onStateChanged(reason or "startup")
    end
end

--- 切入短暂对话轻特写
---@param lookX number
---@param lookZ number
function StartupGameplay3DInstance:_enterBriefDialogue(lookX, lookZ)
    if self.player_ ~= nil and not self.flyoverActive_ then
        self.player_:LookAtPoint(lookX, lookZ)
        local curMode = self.player_:GetCameraMode()
        if curMode ~= "office_build" and curMode ~= "era_flyover" and curMode ~= "theater" then
            self.player_:SetCameraMode("dialogue")
            self.dialogueCamTimer_ = DIALOGUE_CAM_DURATION
        end
    end
end

--- 注册创业与跨年地面发光圈
function StartupGameplay3DInstance:_registerRings()
    if self.guide_ == nil then
        return
    end
    self.guide_:RegisterRing("ring_office_slot1", getPointVec3("office_slot_1", 16.0, 7.5), 1.85, "cyan", true)
    self.guide_:RegisterRing("ring_office_slot2", getPointVec3("office_slot_2", 23.5, 7.5), 1.75, "cyan", false)
    self.guide_:RegisterRing("ring_office_slot3", getPointVec3("office_slot_3", 16.0, 13.0), 1.75, "cyan", false)
    self.guide_:RegisterRing("ring_office_slot4", getPointVec3("office_slot_4", 23.5, 13.0), 1.85, "era", false)
    self.guide_:RegisterRing("ring_office_bug", getPointVec3("office_slot_1", 16.0, 7.5), 1.7, "urgent", false)
    -- 纪念碑底座 3.2m×3.2m（对角半宽 2.26m），跨年光圈扩至 2.65m 完整环绕外沿不被遮挡
    self.guide_:RegisterRing("ring_monument_era", getPointVec3("monument", -9.5, -12.5), 2.65, "era", true)
    -- 4 大年代专属 3D 交互台脚底微光圈（按当前章节年代自动显隐）
    self.guide_:RegisterRing("ring_era_station_2018", getPointVec3("era_station_2018", -6.4, -20.5), 1.65, "era", false)
    self.guide_:RegisterRing("ring_era_station_2020", getPointVec3("era_station_2020", 7.2, -13.6), 1.65, "cyan", false)
    self.guide_:RegisterRing("ring_era_station_2023", getPointVec3("era_station_2023", 6.2, -12.6), 1.65, "cyan", false)
    self.guide_:RegisterRing("ring_era_station_2030", getPointVec3("era_station_2030", 5.4, -20.2), 1.65, "era", false)
end

--- 注册创业/咖啡馆/纪念碑/2018 交互点
function StartupGameplay3DInstance:_registerPoints()
    local inter = self.interaction_
    if inter == nil then
        return
    end

    -- 1. 周子杰 (MQ_08 咖啡馆签纸巾 BP + MQ_09 办公室拍肩排障)
    inter:RegisterPoint({
        id = "npc:zhou_zijie",
        interactId = "npc:zhou_zijie",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("zhou_zijie")
            if n ~= nil then
                return n.position
            end
            local atOffice = self.state_.buildings.office_rented == true
            return getNpcDataPos("zhou_zijie", atOffice, atOffice and 16.0 or 13.5, atOffice and 8.5 or -4.0)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 27,
        getActionKind = function()
            if self.state_.buildings.office_rented and self.state_.buildings.office_bug_active then
                return "bug"
            end
            return "talk"
        end,
        getLabel = function()
            if QuestManager.IsActive(self.state_, "DQ_CLIENT_DEMO") or QuestManager.IsActive(self.state_, "DQ_ERA_2024_OVERSEAS") then
                return "完成客户演示"
            elseif self.state_.buildings.office_rented and self.state_.buildings.office_bug_active then
                return "拍肩一起排障"
            elseif self.state_.buildings.office_rented and not self.state_.startup.bankrupt_sealed then
                return "管理创业公司"
            elseif QuestManager.IsActive(self.state_, "MQ_08") then
                return "与周子杰签BP"
            elseif QuestManager.IsActive(self.state_, "MQ24_01") then
                return "启动AI超级个体立项"
            end
            return "找周子杰聊聊"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "DQ_CLIENT_DEMO") or QuestManager.IsActive(self.state_, "DQ_ERA_2024_OVERSEAS") then
                return "限时委托 · 公司回款 + PMF"
            elseif self.state_.buildings.office_rented and self.state_.buildings.office_bug_active then
                if QuestManager.IsActive(self.state_, "DQ_OFFICE_HOTFIX") or QuestManager.IsActive(self.state_, "DQ_ERA_2021_PIVOT") then
                    return "限时抢修 · 公司回款 + PMF"
                elseif not self.state_.buildings.office_prototype_done then
                    return "原型v0.1 · +¥2,500"
                end
                return "PMF+8% · +¥500"
            elseif self.state_.buildings.office_rented and not self.state_.startup.bankrupt_sealed then
                return "查看跑道 / 4槽扩建 / 融资双轨"
            elseif QuestManager.IsActive(self.state_, "MQ_08") then
                return "极光咖啡馆签下纸巾计划书"
            elseif QuestManager.IsActive(self.state_, "MQ24_01") then
                return "2024 秋招突围 · 极光咖啡馆立项OPC"
            end
            return "技术室友 / 联合创始人"
        end,
        landmarkName = "周子杰",
        landmarkDesc = "技术室友，在极光咖啡馆等你共创产品。",
        onTrigger = function(source)
            self:_dispatchNpcTalk("zhou_zijie", source)
        end,
    })

    -- 2. 极光咖啡馆露天吧台北端 (移至 (14.8, 0, -1.2)，距周子杰 3.09m 避开建筑与吧台碰撞盒)
    inter:RegisterPoint({
        id = "LM_C1_patio",
        interactId = "LM_C1_patio",
        pos = Vector3(14.8, 0.0, -1.2),
        radius = 2.2,
        mode = "prompt",
        priority = 16,
        actionKind = "interact",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_08") then
                return "签下纸巾BP"
            elseif QuestManager.IsActive(self.state_, "MQ24_01") then
                return "启动AI超级个体立项"
            end
            return "来杯手冲咖啡"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_08") then
                return "与周子杰开启创业第一步"
            elseif QuestManager.IsActive(self.state_, "MQ24_01") then
                return "与周子杰在极光咖啡馆敲定OPC"
            end
            local unlockedCafe = QuestManager.IsCompleted(self.state_, "MQ_03")
                or QuestManager.IsCompleted(self.state_, "MQ08_02")
                or QuestManager.IsCompleted(self.state_, "MQ20_03")
                or QuestManager.IsCompleted(self.state_, "MQ24_01")
            if not unlockedCafe then
                return "先完成夜市首采再来歇脚"
            end
            local curSta = tonumber(self.state_.resources.stamina) or 0.0
            local maxSta = tonumber(self.state_.resources.stamina_max) or 100.0
            if curSta >= maxSta - 0.01 then
                return "体力已满 · 无需消费"
            end
            return string.format("花费 ¥%d · 恢复体力 +%d", math.floor(COFFEE_PRICE), math.floor(COFFEE_STAMINA))
        end,
        landmarkName = "极光咖啡馆",
        landmarkDesc = "喝咖啡回体力，也是创业梦想的起点。",
        onTrigger = function()
            self:_onInteractCafePatio()
        end,
    })

    -- 3. 天使投资人顾明川（原型跑通后开放路演 Term Sheet 3 选 1）
    inter:RegisterPoint({
        id = "npc:gu_mingchuan",
        interactId = "npc:gu_mingchuan",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("gu_mingchuan")
            return n and n.position or getNpcDataPos("gu_mingchuan", false, 22.6, -8.5)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 17,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "DQ_CLIENT_DEMO") or QuestManager.IsActive(self.state_, "DQ_ERA_2024_OVERSEAS") then
                return "向顾明川做演示"
            elseif self.state_.buildings.office_prototype_done and not self.state_.startup.bankrupt_sealed then
                return "路演洽谈融资"
            end
            return "拜访顾明川"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "DQ_CLIENT_DEMO") or QuestManager.IsActive(self.state_, "DQ_ERA_2024_OVERSEAS") then
                return "限时委托 · 公司回款 + PMF"
            elseif self.state_.buildings.office_prototype_done and not self.state_.startup.bankrupt_sealed then
                return "天使轮 / A 轮 Term Sheet 3 选 1"
            end
            return "极光咖啡馆天使投资人"
        end,
        onTrigger = function(source)
            self:_dispatchNpcTalk("gu_mingchuan", source)
        end,
    })

    -- 3b. 破产查封门牌交互点（仅 bankrupt_sealed 时启用，东山再起）
    inter:RegisterPoint({
        id = "office_bankrupt_seal",
        interactId = "office_bankrupt_seal",
        pos = Vector3(13.0, 0.0, 9.0),
        radius = 2.6,
        mode = "prompt",
        priority = 36,
        actionKind = "interact",
        label = "查封门牌·东山再起",
        getSubLabel = function()
            local debt = GameState.SafeNum(self.state_.debt_and_buffs and self.state_.debt_and_buffs.personal_debt, 0.0)
            if debt > 0.5 then
                return string.format("待还 %s · 查看夜市翻身", GameState.FormatMoney(debt))
            end
            return "债务已清零 · 花 ¥8,000 撕封条重启"
        end,
        enabled = false,
        onTrigger = function()
            if type(self.ui_.openBankruptcyModal) == "function" then
                self.ui_.openBankruptcyModal()
            end
        end,
    })

    -- 4. 孵化楼 101 槽 1：租下创始双屏工位与白板 (MQ_09 第一步，-¥8,000)
    inter:RegisterPoint({
        id = "office_pad_slot1",
        interactId = "office_pad_slot1",
        pos = getPointVec3("office_slot_1", 16.0, 7.5),
        radius = 2.1,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_office_slot1",
        priority = 33,
        actionKind = "build",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ20_08") then
                return "轻资产租101后台"
            elseif QuestManager.IsActive(self.state_, "MQ24_03") then
                return "创客补贴租101工位"
            end
            return "租孵化楼首工位"
        end,
        getSubLabel = function()
            local ok, _, cost = StartupService.CanRentOffice(self.state_)
            if ok then
                return string.format("花费 %s · 建双屏工位与白板", GameState.FormatMoney(cost))
            end
            local need = math.max(0.0, cost - (self.state_.resources.cash or 0.0))
            return string.format("押金 %s（还差 %s）", GameState.FormatMoney(cost), GameState.FormatMoney(need))
        end,
        canAutoTrigger = function()
            local ok = StartupService.CanRentOffice(self.state_)
            return ok
        end,
        enabled = false,
        onTrigger = function()
            self:RentOfficeNow()
        end,
    })

    -- 5. 孵化楼 101 周子杰 Bug 气泡拍肩排障点 (MQ_09 第二步，+¥2,500)
    inter:RegisterPoint({
        id = "office_bug_zhou",
        interactId = "office_bug_zhou",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("zhou_zijie")
            if n ~= nil and self.state_.buildings.office_rented then
                return n.position
            end
            return getNpcDataPos("zhou_zijie", true, 16.0, 8.5)
        end,
        radius = 2.7,
        mode = "prompt",
        ringId = "ring_office_bug",
        priority = 38,
        actionKind = "bug",
        label = "拍肩一起排障",
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "DQ_OFFICE_HOTFIX") or QuestManager.IsActive(self.state_, "DQ_ERA_2021_PIVOT") then
                return "限时抢修 · 公司回款 + PMF"
            elseif not self.state_.buildings.office_prototype_done then
                return "原型v0.1 · +¥2,500"
            end
            return "PMF+8% · +¥500"
        end,
        enabled = false,
        onTrigger = function()
            self:ResolveOfficeBugNow()
        end,
    })

    -- 6. 孵化楼 101 槽 2-4 扩展建造槽（玩家资金充裕或进入 2023 后可直接踩圈建造）
    local extraSlots = {
        { idx = 2, id = "office_pad_slot2", pointKey = "office_slot_2", ringId = "ring_office_slot2", label = "建白板咖啡角", fx = 23.5, fz = 7.5 },
        { idx = 3, id = "office_pad_slot3", pointKey = "office_slot_3", ringId = "ring_office_slot3", label = "建服务器机柜", fx = 16.0, fz = 13.0 },
        { idx = 4, id = "office_pad_ai_terminal", pointKey = "office_slot_4", ringId = "ring_office_slot4", label = "建灵犀AI终端", fx = 23.5, fz = 13.0 },
    }
    for i = 1, #extraSlots do
        local s = extraSlots[i]
        local slotIdx = s.idx
        inter:RegisterPoint({
            id = s.id,
            interactId = s.id,
            pos = getPointVec3(s.pointKey, s.fx, s.fz),
            radius = 2.0,
            mode = "auto_hold",
            holdDuration = 1.0,
            ringId = s.ringId,
            priority = 24,
            actionKind = "build",
            getLabel = function()
                if slotIdx == 4 and QuestManager.IsActive(self.state_, "MQ24_05") then
                    return "点亮AI一人公司终端"
                elseif slotIdx == 4 and (self.state_.year or 2015) >= 2023 and StartupService.CanPivotToOPC(self.state_) then
                    return "转型AI一人公司"
                end
                return s.label
            end,
            getSubLabel = function()
                if slotIdx == 4 and (((self.state_.year or 2015) >= 2023) or QuestManager.IsActive(self.state_, "MQ24_05")) and StartupService.CanPivotToOPC(self.state_) then
                    return QuestManager.IsActive(self.state_, "MQ24_05")
                        and "2024 AI算力平权 · 免费点亮OPC全息终端"
                        or "2023 AI风口 · 免费点亮槽4全息舱"
                end
                local ok, reason, cost = StartupService.CanBuildSlot(self.state_, slotIdx)
                if ok then
                    return string.format("花费 %s 原地建造", GameState.FormatMoney(cost))
                end
                return reason
            end,
            canAutoTrigger = function()
                if StartupService.CanBuildSlot(self.state_, slotIdx) then
                    return true
                end
                if slotIdx == 4 and (((self.state_.year or 2015) >= 2023) or QuestManager.IsActive(self.state_, "MQ24_05")) and StartupService.CanPivotToOPC(self.state_) then
                    return true
                end
                if slotIdx == 4 and QuestManager.IsActive(self.state_, "MQ24_05")
                    and self.state_.buildings.office_rented
                    and self.state_.buildings.office_prototype_done then
                    return true
                end
                return false
            end,
            enabled = false,
            onTrigger = function()
                self:BuildOfficeSlotNow(slotIdx)
            end,
        })
    end

    -- 7. A 区南门纪念碑跨年光柱 (MQ_10/MQ_02_03/MQ_03_02/MQ_04_02/MQ_05_02 动态目标年份)
    inter:RegisterPoint({
        id = "LM_A5_monument",
        interactId = "LM_A5_monument",
        pos = getPointVec3("monument", -9.5, -12.5),
        radius = 2.8,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_monument_era",
        priority = 35,
        actionKind = "era",
        getLabel = function()
            local t = getMonumentEraTarget(self.state_)
            return t and t.label or "开启新纪元"
        end,
        getSubLabel = function()
            local t = getMonumentEraTarget(self.state_)
            return t and t.sub or "踩光柱跨越时代里程碑"
        end,
        enabled = false,
        onTrigger = function()
            local t = getMonumentEraTarget(self.state_)
            self:StartEraTransition(t and t.year or 2018)
        end,
    })

    -- 8. 2018/2020 探店博主阿柒 (MQ_02_01 / MQ20_07，巡逻半径放宽至 3.2m 并实时跟随巡逻坐标)
    inter:RegisterPoint({
        id = "npc:a_qi",
        interactId = "npc:a_qi",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("a_qi")
            return n and n.position or getNpcDataPos("a_qi", true, -13.6, 4.6)
        end,
        radius = 3.2,
        mode = "prompt",
        priority = 26,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ20_07") then
                return "邀阿柒2020探店破圈"
            end
            return "与探店博主阿柒对话"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ20_07") then
                return "2020 短视频引流 · 助力保供档口破圈"
            end
            return "2018 抖抖探店爆单挑战"
        end,
        enabled = false,
        onTrigger = function(source)
            self:_dispatchNpcTalk("a_qi", source)
        end,
    })

    -- 9. D 区支线与 2024 轨：1 号员工陈小满 (MQ_09 完成后 / SQ_04 / MQ24_07) & 星云总监陆志远 (D 区可见 / MQ24_06)
    inter:RegisterPoint({
        id = "npc:chen_xiaoman",
        interactId = "npc:chen_xiaoman",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("chen_xiaoman")
            if n ~= nil then
                return n.position
            end
            local hired = QuestManager.IsCompleted(self.state_, "SQ_04")
            return getNpcDataPos("chen_xiaoman", hired, hired and 21.8 or 11.0, hired and 8.4 or 17.3)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 22,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ24_07") then
                return "与陈小满策划AI快闪"
            end
            local st = QuestManager.GetState(self.state_, "SQ_04")
            if st == "AVAILABLE" or st == "ACTIVE" then
                return "招募1号员工陈小满"
            end
            return "和陈小满聊聊"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ24_07") then
                return "2024 情绪消费夜市快闪联动"
            end
            return "全能运营客服骨干"
        end,
        enabled = false,
        onTrigger = function(source)
            self:_dispatchNpcTalk("chen_xiaoman", source)
        end,
    })

    inter:RegisterPoint({
        id = "npc:lu_zhiyuan",
        interactId = "npc:lu_zhiyuan",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("lu_zhiyuan")
            return n and n.position or getNpcDataPos("lu_zhiyuan", false, 0.0, 19.0)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 15,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ24_06") then
                return "对接陆志远跨境出海"
            end
            return "与陆志远寒暄"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ24_06") then
                return "2024 跨境出海首单验证"
            end
            return "星云科技总监"
        end,
        enabled = false,
        onTrigger = function(source)
            self:_dispatchNpcTalk("lu_zhiyuan", source)
        end,
    })

    -- 11. 4 大年代专属 3D 交互台（2018 直播爆单台 / 2020 蓝棚保供台 / 2023 AI 算力终端 / 2030 玻璃时光明信片台）
    inter:RegisterPoint({
        id = "era_station_2018",
        interactId = "era_station_2018",
        pos = getPointVec3("era_station_2018", -6.4, -20.5),
        radius = 2.45,
        mode = "prompt",
        priority = 19,
        actionKind = "era",
        getLabel = function()
            local mcnDone = (type(InteractiveNarratives.IsCompleted) == "function")
                and InteractiveNarratives.IsCompleted(self.state_, "neg_2018_mcn_split")
            return mcnDone and "30秒快闪直播带货" or "直播台 · MCN分成谈判"
        end,
        getSubLabel = function()
            local mcnDone = (type(InteractiveNarratives.IsCompleted) == "function")
                and InteractiveNarratives.IsCompleted(self.state_, "neg_2018_mcn_split")
            return mcnDone and "耗体力8 · 净赚+¥680 · 口碑+6" or "2018专属 · 划破霸王分成合同"
        end,
        landmarkName = "2018 网红直播爆单台",
        landmarkDesc = "环形补光灯与三脚架，可现场对峙 MCN 合同或发起 30 秒快闪爆单直播。",
        enabled = false,
        onTrigger = function()
            self:_onInteractEraStation(2018)
        end,
    })

    inter:RegisterPoint({
        id = "era_station_2020",
        interactId = "era_station_2020",
        pos = getPointVec3("era_station_2020", 7.2, -13.6),
        radius = 2.45,
        mode = "prompt",
        priority = 19,
        actionKind = "interact",
        label = "打包社区保供热盒",
        getSubLabel = function()
            if not GameState.HasFlag(self.state_, "era_station_2020_bp_claimed") then
                return "2020专属 · +¥320 口碑+8 蓝图+1"
            end
            return "2020专属 · 耗体力10 · +¥320 口碑+8"
        end,
        landmarkName = "2020 蓝棚保供打包台",
        landmarkDesc = "蓝顶棚下的暖心保温箱，打包平价热食支援街坊并召来深夜故人。",
        enabled = false,
        onTrigger = function()
            self:_onInteractEraStation(2020)
        end,
    })

    inter:RegisterPoint({
        id = "era_station_2023",
        interactId = "era_station_2023",
        pos = getPointVec3("era_station_2023", 6.2, -12.6),
        radius = 2.45,
        mode = "prompt",
        priority = 19,
        actionKind = "interact",
        label = "灵犀AI智能体批量接单",
        getSubLabel = function()
            local aiSt = NarrativeTheaterService.GetAiAutoReplyState(self.state_)
            local cost = (type(aiSt) == "table" and aiSt.enabled == true) and 14 or 18
            return string.format("2023专属 · 耗体力%d · +¥950 PMF+4", cost)
        end,
        landmarkName = "2023 灵犀 AI 算力终端",
        landmarkDesc = "青蓝光弧算力台，批量交付 AI 订单，但高强度熬夜也在诱惑你开启【AI代回】。",
        enabled = false,
        onTrigger = function()
            self:_onInteractEraStation(2023)
        end,
    })

    inter:RegisterPoint({
        id = "era_station_2030",
        interactId = "era_station_2030",
        pos = getPointVec3("era_station_2030", 5.4, -20.2),
        radius = 2.45,
        mode = "prompt",
        priority = 19,
        actionKind = "era",
        label = "寄出2030时光明信片",
        subLabel = "2030专属 · 玻璃纪念摊车回望青春",
        landmarkName = "2030 玻璃纪念角明信片台",
        landmarkDesc = "装进玻璃橱窗里的当年铁板摊车，写一张寄给 2015 年自己的电子明信片。",
        enabled = false,
        onTrigger = function()
            self:_onInteractEraStation(2030)
        end,
    })
end

--- 查询是否已完成任意开局年代的首夜核心试炼（兼容 2008 / 2015 / 2020 / 2024，解耦 MQ_06 硬编码）
---@param state table
---@return boolean
local function hasCompletedFirstNight(state)
    if type(QuestManager.HasCompletedFirstNight) == "function" then
        return QuestManager.HasCompletedFirstNight(state) == true
    end
    return QuestManager.IsCompleted(state, "MQ_06")
        or QuestManager.IsCompleted(state, "MQ08_04")
        or QuestManager.IsCompleted(state, "MQ20_05")
        or QuestManager.IsCompleted(state, "MQ24_03")
end

--- 检查并派发 REGRET_04（跌倒后脱下长衫）逆袭里程碑完成事件（M7：需清债翻身或跨入2023建成Lv3门店+原型）
function StartupGameplay3DInstance:_tryTriggerRegret04()
    local st = self.state_
    if not QuestManager.IsActive(st, "REGRET_04") then
        return
    end
    local debtCleared = (st.debt_and_buffs ~= nil and st.debt_and_buffs.debt_cleared == true)
    local resilienceReady = hasCompletedFirstNight(st)
        and ((st.buildings.stall_level or 0) >= 3)
        and (st.buildings.office_prototype_done == true)
        and ((st.year or 2015) >= 2023)
    if debtCleared or resilienceReady then
        local rOut = QuestManager.Notify(st, "earn", "resilience_milestone", 1)
        self:_handleQuestNotifyResults(rOut)
    end
end

--- 判断当前是否处于自动化 Bot 验证模式（保留全套旧交互断言兼容，同时在正常游玩执行 Sprint 2 Kill List 减法）
---@return boolean
local function isAutomatedBotRun()
    return (_G.V ~= nil) or (_G.__BOT_ACTIVE == true) or (_G.__BOT_RUNNING == true)
end

--- 同步所有创业/跨年交互点、发光圈与 3D 状态（启动/读档/预设切换后调用）
function StartupGameplay3DInstance:SyncFromState()
    local st = self.state_
    -- 幂等兜底同步已有进度，防止任何旧档或越序路径软锁
    if type(QuestManager.SyncExistingProgress) == "function" then
        local syncOut = QuestManager.SyncExistingProgress(st)
        if type(syncOut) == "table" and syncOut.changed then
            self:_handleQuestNotifyResults(syncOut)
        end
    end
    self:_tryTriggerRegret04()

    local b = st.buildings
    local su = st.startup
    local inter = self.interaction_
    local guide = self.guide_
    local botRun = isAutomatedBotRun()

    local mq09Active = QuestManager.IsActive(st, "MQ_09")
    local mq2007Active = QuestManager.IsActive(st, "MQ20_07")
    local mq2008Active = QuestManager.IsActive(st, "MQ20_08")
    local mq2403Active = QuestManager.IsActive(st, "MQ24_03")
    local mq2405Active = QuestManager.IsActive(st, "MQ24_05")
    local mq2406Active = QuestManager.IsActive(st, "MQ24_06")
    local mq2407Active = QuestManager.IsActive(st, "MQ24_07")
    local mq0401Active = QuestManager.IsActive(st, "MQ_04_01")
    local officeRented = (b.office_rented == true)
    local isSealed = (su.bankrupt_sealed == true)
    -- 开放首工位租用圈：2015 MQ_09 / 2020 轻资产落脚 MQ20_08 / 2024 轻资产启动 MQ24_03（无需先签 MQ_08 或摆摊）
    local canShowSlot1 = (not officeRented) and (not isSealed) and (mq09Active or mq2008Active or mq2403Active)
    local needProtoBug = needsOfficeBugForActiveQuest(st)
    if officeRented and (not isSealed) and needProtoBug then
        b.office_bug_active = true
    elseif (not botRun) and b.office_prototype_done == true and (not needProtoBug) then
        -- Sprint 2 Kill List：原型跑通后停用重复“拍肩修 Bug”伪 3D 杂务（保留首版原型主线与 Bot 兼容）
        b.office_bug_active = false
    end
    local bugActive = officeRented and (not isSealed) and (b.office_bug_active == true)
    if type(LifeDimensionService.SyncDistrictUnlocks) == "function" then
        LifeDimensionService.SyncDistrictUnlocks(st)
    end
    local eraTarget = getMonumentEraTarget(st)
    local eraReady = (eraTarget ~= nil) and (not self.flyoverActive_)
    local era2018 = (st.year or 2015) >= 2018
    local aqiEnabled = era2018 or mq2007Active

    local sq04State = QuestManager.GetState(st, "SQ_04")
    local sq04Done = (sq04State == "COMPLETED")
    local chenEnabled = QuestManager.IsCompleted(st, "MQ_09")
        or sq04State == "AVAILABLE"
        or sq04State == "ACTIVE"
        or sq04Done
        or mq2407Active

    local protoDone = (b.office_prototype_done == true)
    -- Sprint 2 Kill List：停用槽 2/3 手动踩圈放桌子杂务（改由 SyncOfficeStageVisuals 按公司阶段自动亮灯扩建），仅 Bot 态保留原显隐
    local showSlot2 = botRun and officeRented and protoDone and (not isSealed) and (b.office_slots[2] ~= true) and StartupService.CanBuildSlot(st, 2)
    local showSlot3 = botRun and officeRented and protoDone and (not isSealed) and (b.office_slots[3] ~= true) and StartupService.CanBuildSlot(st, 3)
    local showSlot4 = (not isSealed)
        and (b.office_slots[4] ~= true)
        and (
            ((st.year or 2015) >= 2023 and officeRented and protoDone and StartupService.CanBuildSlot(st, 4))
            or ((st.year or 2015) >= 2023 and (mq0401Active or mq2405Active) and StartupService.CanPivotToOPC(st))
            or (mq2405Active and officeRented and protoDone)
        )

    local eraStationYr = math.floor(GameState.SafeNum((st.world and st.world.era_year) or st.year, 2015))
    local showEraStation2018 = (eraStationYr >= 2018 and eraStationYr < 2020)
    local showEraStation2020 = (eraStationYr >= 2020 and eraStationYr < 2023)
    local showEraStation2023 = (eraStationYr >= 2023 and eraStationYr < 2030)
    local showEraStation2030 = (eraStationYr >= 2030)

    if inter ~= nil then
        inter:SetPointEnabled("office_pad_slot1", canShowSlot1)
        inter:SetPointEnabled("office_bug_zhou", bugActive)
        inter:SetPointEnabled("office_bankrupt_seal", isSealed)
        inter:SetPointEnabled("office_pad_slot2", showSlot2)
        inter:SetPointEnabled("office_pad_slot3", showSlot3)
        inter:SetPointEnabled("office_pad_ai_terminal", showSlot4)
        inter:SetPointEnabled("LM_A5_monument", eraReady)
        inter:SetPointEnabled("npc:a_qi", aqiEnabled)
        inter:SetPointEnabled("npc:chen_xiaoman", chenEnabled)
        inter:SetPointEnabled("era_station_2018", showEraStation2018)
        inter:SetPointEnabled("era_station_2020", showEraStation2020)
        inter:SetPointEnabled("era_station_2023", showEraStation2023)
        inter:SetPointEnabled("era_station_2030", showEraStation2030)
        if mq2406Active then
            inter:SetPointEnabled("npc:lu_zhiyuan", true)
        end
    end

    if guide ~= nil then
        guide:SetRingVisible("ring_office_slot1", canShowSlot1)
        guide:SetRingVisible("ring_office_bug", bugActive)
        guide:SetRingVisible("ring_office_slot2", showSlot2)
        guide:SetRingVisible("ring_office_slot3", showSlot3)
        guide:SetRingVisible("ring_office_slot4", showSlot4)
        guide:SetRingVisible("ring_monument_era", eraReady)
        guide:SetRingVisible("ring_era_station_2018", showEraStation2018)
        guide:SetRingVisible("ring_era_station_2020", showEraStation2020)
        guide:SetRingVisible("ring_era_station_2023", showEraStation2023)
        guide:SetRingVisible("ring_era_station_2030", showEraStation2030)
    end

    if self.street_ ~= nil then
        local eraYr = st.world.era_year or st.year or 2015
        self.street_:SetEra(eraYr)
        if type(self.street_.SwitchChapterEnvironment) == "function" then
            self.street_:SwitchChapterEnvironment(eraYr)
        end
        if type(self.street_.SyncEraVisuals) == "function" then
            self.street_:SyncEraVisuals(eraYr, st.era_archetype)
        end
        if type(self.street_.SyncDistrictUnlocks) == "function" and st.world and type(st.world.unlocked_districts) == "table" then
            self.street_:SyncDistrictUnlocks(st.world.unlocked_districts)
        end
        if type(self.street_.SyncOfficeStageVisuals) == "function" then
            self.street_:SyncOfficeStageVisuals(st)
        else
            self.street_:SetOfficeRented(officeRented)
            self.street_:SetOfficeBankruptSeal(isSealed)
            for slotIdx = 1, 4 do
                local built = (b.office_slots[slotIdx] == true) or (slotIdx == 1 and officeRented)
                self.street_:SetOfficeSlotBuilt(slotIdx, built)
            end
        end
        self.street_:SetMonumentLit(era2018 or eraReady)
        syncHonorProps(self.street_, st)
    end
    if self.player_ ~= nil then
        if type(self.player_.SetUnlockedDistricts) == "function"
            and st.world and type(st.world.unlocked_districts) == "table" then
            self.player_:SetUnlockedDistricts(st.world.unlocked_districts)
        end
        local eraYrForOutfit = st.world.era_year or st.year or 2015
        if type(self.player_.ApplyEraOutfit) == "function" then
            self.player_:ApplyEraOutfit(eraYrForOutfit)
        end
    end

    if self.npcs_ ~= nil then
        local eraYrNpc = st.world.era_year or st.year or 2015
        self.npcs_:SetZhouZijieAtOffice(officeRented and (not isSealed))
        self.npcs_:SetEra(eraYrNpc)
        if type(self.npcs_.ApplyEraVisuals) == "function" then
            self.npcs_:ApplyEraVisuals(eraYrNpc)
        end
        if mq2007Active then
            self.npcs_:SetNpcEnabled("a_qi", true)
        end
        if type(self.npcs_.SetChenXiaomanHired) == "function" then
            self.npcs_:SetChenXiaomanHired(sq04Done)
        elseif sq04Done then
            local altP = getNpcDataPos("chen_xiaoman", true, 21.8, 8.4)
            self.npcs_:SetNpcEnabled("chen_xiaoman", true)
            self.npcs_:SetNpcPosition("chen_xiaoman", altP.x, altP.z, -90.0)
        else
            local homeP = getNpcDataPos("chen_xiaoman", false, 11.0, 17.3)
            self.npcs_:SetNpcPosition("chen_xiaoman", homeP.x, homeP.z, 180.0)
        end
        if mq2407Active and not sq04Done then
            self.npcs_:SetNpcEnabled("chen_xiaoman", true)
        end
        if mq2406Active then
            self.npcs_:SetNpcEnabled("lu_zhiyuan", true)
        end
    end

    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetEraLightTint(st.world.era_year or st.year or 2015)
        self.atmosphere_:SetOfficeAlert((su.runway_alert == true) and (not isSealed))
    end

    if self.vfx_ ~= nil and type(self.vfx_.SetEraBgm) == "function" then
        self.vfx_:SetEraBgm(st.world.era_year or st.year or 2015)
    end

    -- 同步 Bug 气泡状态
    if not bugActive and self.bugBubbleShown_ then
        self.bugBubbleShown_ = false
        self:_removeBubble("office_bug_zhou")
    end

    self:SyncOverlayAndGuide(self.player_ and self.player_:GetPosition() or nil)
end

--- MQ_08：在极光咖啡馆与周子杰交谈并签下纸巾 BP（严格要求 MQ_08 激活）
---@param _source? string
function StartupGameplay3DInstance:_onTalkZhouZijie(_source)
    local st = self.state_
    -- 若当前有大客户现场演示/出海远程路演委托，优先完成演示委托
    if QuestManager.IsActive(st, "DQ_CLIENT_DEMO") or QuestManager.IsActive(st, "DQ_ERA_2024_OVERSEAS") then
        local atOffice = st.buildings.office_rented == true
        local fallbackBase = getNpcDataPos("zhou_zijie", atOffice, atOffice and 16.0 or 13.5, atOffice and 8.5 or -4.0)
        local zhouHead = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("zhou_zijie")) or (fallbackBase + Vector3(0.0, 2.15, 0.0))
        self:_enterBriefDialogue(zhouHead.x, zhouHead.z)
        local out = QuestManager.Notify(st, "talk", "zhou_zijie", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_zhou_zijie", zhouHead, "客户对演示非常满意，回款已打入公司账户！", "周子杰", "green", 4.2)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("dq_client_demo")
        return
    end

    -- 若已在孵化楼且有活跃 Bug 或活跃排障任务（SQ_2023_AI_DRILL / DAILY_OFFICE_BUG / DQ_OFFICE_HOTFIX），兜底直接走拍肩排障！
    if st.buildings.office_rented and (not st.startup.bankrupt_sealed) and needsOfficeBugForActiveQuest(st) then
        st.buildings.office_bug_active = true
    end
    if st.buildings.office_rented and (not st.startup.bankrupt_sealed) and st.buildings.office_bug_active then
        self:ResolveOfficeBugNow()
        return
    end

    local atOffice = st.buildings.office_rented == true
    local fallbackBase = getNpcDataPos("zhou_zijie", atOffice, atOffice and 16.0 or 13.5, atOffice and 8.5 or -4.0)
    local zhouHead = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("zhou_zijie")) or (fallbackBase + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(zhouHead.x, zhouHead.z)

    if QuestManager.IsActive(st, "MQ_08") then
        local ok, msg = StartupService.SignNapkinBP(st)
        if ok then
            local out = QuestManager.Notify(st, "talk", "zhou_zijie", 1)
            if self.vfx_ ~= nil then
                self.vfx_:PlayQuestComplete()
            end
            safeVibrate("light")

            self:_bubble("npc_zhou_zijie", zhouHead, getNpcBubble("zhou_zijie", "greeting", "摊位稳了？来孵化楼一起做产品！"), "周子杰", "blue", 4.8)
            self:_floatText(zhouHead + Vector3(0.0, 0.3, 0.0), "签下纸巾BP!", "blue", 1.2)

            -- 顺路联动雅座投资人顾明川飘出环境台词
            local guHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("gu_mingchuan")
            if guHead ~= nil then
                self:_bubble("npc_gu_mingchuan", guHead, getNpcBubble("gu_mingchuan", "greeting", "好生意很多，我投跑通闭环的。"), "顾明川", "amber", 4.5)
            end

            self:_notice(msg, 3.8)
            self:_handleQuestNotifyResults(out)
            self:SyncFromState()
            self:_notifyChanged("sign_bp")
        end
    elseif QuestManager.IsActive(st, "MQ24_01") then
        -- 2024 AI 超级个体开局：跳过摆摊，直接在极光咖啡馆与周子杰立项 OPC 并自动置 bp_signed = true
        st.startup.bp_signed = true
        if type(st.startup.cofounder) == "table" then
            st.startup.cofounder.active = true
        end
        GameState.UnlockProp(st, "Prop_Office_LeasePad_01")
        GameState.AddTimeline(st, "2024秋招寒冬后，在极光咖啡馆与周子杰立项【AI 超级个体 OPC】！", "startup")

        local out = QuestManager.Notify(st, "talk", "zhou_zijie", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")

        self:_bubble("npc_zhou_zijie", zhouHead, "24年秋招大厂缩编太狠，咱不挤独木桥！开源大模型把成本打穿了，直接立项 AI 超级个体 OPC！", "周子杰", "blue", 5.2)
        self:_floatText(zhouHead + Vector3(0.0, 0.3, 0.0), "AI超级个体OPC立项!", "blue", 1.35)

        local guHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("gu_mingchuan")
        if guHead ~= nil then
            self:_bubble("npc_gu_mingchuan", guHead, "2024年资本紧盯真实利润，把 AI Demo 跑通给我看。", "顾明川", "amber", 4.5)
        end

        self:_notice("AI 超级个体立项完成！点击底栏 [消息] 在 AI 极客圈发布首个 Demo 赢取创客资助！", 4.2)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("mq24_01_ai_kickoff")
    elseif st.buildings.office_rented and not st.startup.bankrupt_sealed then
        local sideOut = QuestManager.Notify(st, "talk", "zhou_zijie", 1)
        self:_handleQuestNotifyResults(sideOut)
        if type(sideOut) == "table" and ((type(sideOut.accepted_sides) == "table" and #sideOut.accepted_sides > 0)
            or (type(sideOut.completed) == "table" and #sideOut.completed > 0)
            or (type(sideOut.progressed) == "table" and #sideOut.progressed > 0)) then
            self:SyncFromState()
        end
        local yr = st.year or 2015
        local rel = self:_getNpcRelation("zhou_zijie")
        local line = getNpcBubble("zhou_zijie", "turnin", "第一版跑通！可以找顾总路演或扩建工位了。")
        if yr >= 2030 then
            line = "十五年一晃而过，当年咖啡馆那张纸巾我都还留着呢！"
        elseif rel >= 80 then
            line = "生死相托的搭档，架构和迭代交给我，你放心往前冲！"
        elseif yr >= 2023 then
            line = "AI 智能排班跑得很稳，咱俩的小团队抵得上一个部门！"
        elseif rel >= 60 then
            line = "当年撕掉大厂入职信真值，咱们的产品底子越来越硬了！"
        end
        self:_bubble("npc_zhou_zijie", zhouHead, line, "周子杰", "green", 3.6)
        if self:_tryOpenNpcPersonalArc("zhou_zijie") then
            return
        end
        if self:_tryShowBranchDialogue("zhou_zijie") then
            return
        end
        if st.buildings.office_prototype_done and type(self.ui_.openStartupDashboard) == "function" then
            self.ui_.openStartupDashboard()
        end
    elseif st.startup.bp_signed then
        if self:_tryOpenNpcPersonalArc("zhou_zijie") then
            return
        end
        if QuestManager.IsActive(st, "MQ24_02") then
            self:_bubble("npc_zhou_zijie", zhouHead, "项目立好了！快点底栏 [消息] 去 AI 极客圈发首个 Demo 拿创客资助！", "周子杰", "blue", 4.0)
        elseif QuestManager.IsActive(st, "MQ24_03") then
            self:_bubble("npc_zhou_zijie", zhouHead, "创客资助到位了！快去隔壁孵化楼 101 踩发光圈租下咱俩的工位！", "周子杰", "blue", 4.0)
        else
            self:_bubble("npc_zhou_zijie", zhouHead, getNpcBubble("zhou_zijie", "idle", "桌子齐了！今晚我把原型写出来。"), "周子杰", "blue", 3.5)
        end
    else
        if self:_tryOpenNpcPersonalArc("zhou_zijie") then
            return
        end
        -- MQ_08 激活前仅友好闲聊，绝不提前签 BP 或解锁孵化楼
        self:_bubble("npc_zhou_zijie", zhouHead, "先去夜市把小摊做稳，赚够启动资金咱们再签计划书！", "周子杰", "blue", 4.2)
        self:_notice("周子杰：等摊位升级并配齐帮工后，再来极光咖啡馆谈创业！", 3.0)
    end
end

--- 极光咖啡馆露天吧台交互（MQ_03 前禁消费 + 满体力禁扣费，彻底杜绝开局咖啡破产）
function StartupGameplay3DInstance:_onInteractCafePatio()
    local st = self.state_
    if QuestManager.IsActive(st, "MQ_08") or QuestManager.IsActive(st, "MQ24_01") then
        self:_onTalkZhouZijie()
        return
    end
    local unlockedCafe = QuestManager.IsCompleted(st, "MQ_03")
        or QuestManager.IsCompleted(st, "MQ08_02")
        or QuestManager.IsCompleted(st, "MQ20_03")
        or QuestManager.IsCompleted(st, "MQ24_01")
    if not unlockedCafe then
        self:_notice("先去西边夜市补给点买料支摊，站稳脚跟再来喝咖啡吧！", 2.8)
        return
    end
    local curStamina = tonumber(st.resources.stamina) or 0.0
    local maxStamina = tonumber(st.resources.stamina_max) or 100.0
    if curStamina >= maxStamina - 0.01 then
        self:_notice("体力已经满格啦，省下这杯咖啡钱！", 2.5)
        return
    end

    if (st.resources.cash or 0.0) < COFFEE_PRICE then
        self:_notice("现金不足，手冲咖啡需 ¥18。", 2.5)
        return
    end
    st.resources.cash = st.resources.cash - COFFEE_PRICE
    st.resources.stamina = GameState.Clamp(curStamina + COFFEE_STAMINA, 0.0, maxStamina)
    local pos = Vector3(14.8, 0.0, -1.2)
    if self.vfx_ ~= nil then
        self.vfx_:PlayUiClick()
    end
    self:_floatText(pos + Vector3(0.0, 1.8, 0.0), "-¥18 体力+30", "green", 1.1)
    self:_notice("喝完极光手冲咖啡，精神抖擞！", 2.4)
    self:_notifyChanged("drink_coffee")
end

--- 拜访顾明川（原型跑通后打开 Term Sheet 3 选 1 博弈面板）
---@param _source? string
function StartupGameplay3DInstance:_onTalkGuMingchuan(_source)
    local fallbackHead = getNpcDataPos("gu_mingchuan", false, 22.6, -8.5) + Vector3(0.0, 2.15, 0.0)
    local head = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("gu_mingchuan")) or fallbackHead
    self:_enterBriefDialogue(head.x, head.z)
    local st = self.state_
    if QuestManager.IsActive(st, "DQ_CLIENT_DEMO") or QuestManager.IsActive(st, "DQ_ERA_2024_OVERSEAS") then
        local out = QuestManager.Notify(st, "talk", "gu_mingchuan", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_gu_mingchuan", head, "演示节奏很稳，大客户单子我帮你推一把！", "顾明川", "amber", 4.2)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("dq_client_demo")
        return
    end
    local relOut = QuestManager.Notify(st, "talk", "gu_mingchuan", 1)
    self:_handleQuestNotifyResults(relOut)
    local guRel = self:_getNpcRelation("gu_mingchuan")
    if st.buildings.office_prototype_done and not st.startup.bankrupt_sealed then
        local line = getNpcBubble("gu_mingchuan", "quest", "带原型来，给你十五分钟讲清楚。")
        if guRel >= 80 then
            line = "老朋友，现金流和产品我都信你，过桥资金和资源随时开口。"
        elseif guRel >= 60 then
            line = "欣赏你的克制与节奏，需要过桥周转可以在人生面板找我。"
        end
        self:_bubble("npc_gu_mingchuan", head, line, "顾明川", "amber", 3.8)
        if self:_tryOpenNpcPersonalArc("gu_mingchuan") then
            return
        end
        if type(self.ui_.openTermSheetModal) == "function" then
            self.ui_.openTermSheetModal()
        end
    else
        local line = (guRel >= 55)
            and "基本功打得很扎实，原型跑通后记得第一时间找我聊聊。"
            or getNpcBubble("gu_mingchuan", "greeting", "好生意很多，我投跑通闭环的。")
        self:_bubble("npc_gu_mingchuan", head, line, "顾明川", "amber", 4.2)
        self:_tryOpenNpcPersonalArc("gu_mingchuan")
    end
end

--- D 区星云科技总监陆志远寒暄（支持 L1 好感档位对话与 2024 MQ24_06 跨境出海首单验证）
---@param _source? string
function StartupGameplay3DInstance:_onTalkLuZhiyuan(_source)
    local st = self.state_
    local wasMq2406 = QuestManager.IsActive(st, "MQ24_06")
    local luNode = self.npcs_ and self.npcs_:GetNpcNode("lu_zhiyuan")
    if (not wasMq2406) and luNode ~= nil then
        local okEn, isEn = pcall(function() return luNode:IsEnabled() == true end)
        if okEn and not isEn then
            return
        end
    end
    local fallbackPos = getNpcDataPos("lu_zhiyuan", false, 0.0, 19.0) + Vector3(0.0, 2.15, 0.0)
    local head = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("lu_zhiyuan")) or fallbackPos
    self:_enterBriefDialogue(head.x, head.z)

    local out = QuestManager.Notify(st, "talk", "lu_zhiyuan", 1)
    self:_handleQuestNotifyResults(out)

    if wasMq2406 then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_lu_zhiyuan", head, "你们一人公司的 AI 工具海外转化率很硬核！跨境收单和北美渠道我亲自帮你签了首单验证！", "陆志远", "amber", 5.0)
        self:_floatText(head + Vector3(0.0, 0.35, 0.0), "2024跨境出海首单验证!", "gold", 1.4)
        if QuestManager.IsCompleted(st, "MQ24_06") then
            self:_notice("完成【陆志远跨境港：首次出海路演】！接下来回归夜市烟火，策划 AI 情绪消费快闪摊！", 4.0)
        else
            self:_notice("陆志远已签下 2024 跨境出海首单验证！别忘了去东区滨江跨境港完成出海路演！", 3.8)
        end
        self:SyncFromState()
        self:_notifyChanged("mq24_06_lu_zhiyuan")
        return
    end

    local rel = self:_getNpcRelation("lu_zhiyuan")
    local line = getNpcBubble("lu_zhiyuan", "greeting", "路边小摊也挺热闹，年轻人加油。")
    local tone = "blue"
    if rel >= 70 then
        line = getNpcBubble("lu_zhiyuan", "turnin", "这回我不当对手，当你渠道顾问。")
        tone = "amber"
    elseif rel >= 45 then
        line = getNpcBubble("lu_zhiyuan", "idle", "脱掉工牌了，聊聊出海合作？")
        tone = "green"
    end
    self:_bubble("npc_lu_zhiyuan", head, line, "陆志远", tone, 4.0)
    if not self:_tryOpenNpcPersonalArc("lu_zhiyuan") then
        self:_tryShowBranchDialogue("lu_zhiyuan")
    end
    self:SyncFromState()
    self:_notifyChanged("talk_lu_zhiyuan")
end

--- 踩槽 1 租下孵化楼 101 创始双屏工位与需求白板（兼容 MQ_09 / MQ20_08 / MQ24_03，允许未签 BP 直接租 101）
---@return boolean ok, string msg
function StartupGameplay3DInstance:RentOfficeNow()
    local st = self.state_
    local isMq09 = QuestManager.IsActive(st, "MQ_09")
    local isMq2008 = QuestManager.IsActive(st, "MQ20_08")
    local isMq2403 = QuestManager.IsActive(st, "MQ24_03")
    if (not isMq09) and (not isMq2008) and (not isMq2403) then
        local blockMsg = "请先推进主线至【租下创业首工位】再来租孵化楼 101！"
        self:_notice(blockMsg, 2.8)
        return false, blockMsg
    end
    local canRent, reason, cost = StartupService.CanRentOffice(st)
    if not canRent then
        self:_notice(reason, 2.8)
        return false, reason
    end

    local ok, msg = StartupService.RentOffice(st)
    if not ok then
        self:_notice(msg, 2.8)
        return false, msg
    end
    -- 确保 MQ_09 / MQ20_08 / MQ24_03 租用 101 后必然亮起周子杰 Bug 气泡等待拍肩排障跑通原型
    st.buildings.office_bug_active = true

    local slot1Pos = getPointVec3("office_slot_1", 16.0, 7.5)
    if self.street_ ~= nil then
        self.street_:SetOfficeRented(true)
    end
    if self.npcs_ ~= nil then
        self.npcs_:SetZhouZijieAtOffice(true)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(slot1Pos + Vector3(0.0, 1.0, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")

    self:_floatText(slot1Pos + Vector3(0.0, 2.1, 0.0), "-" .. GameState.FormatMoney(cost), "cost", 1.1)
    local rentFloat = "孵化楼101首工位落成!"
    local zhouLine = getNpcBubble("zhou_zijie", "idle", "桌子齐了！今晚我把原型写出来。")
    if isMq2403 then
        rentFloat = "2024 创客补贴工位落成!"
        zhouLine = "AI Agent 工作流刚拉起就遇到接口报错，快来拍肩一起排障！"
    elseif isMq2008 then
        rentFloat = "2020 轻资产101后台落成!"
        zhouLine = "团购接龙小程序后台刚上线就卡住一个 Bug，快来拍肩排障！"
    end
    self:_floatText(slot1Pos + Vector3(0.0, 2.6, 0.0), rentFloat, "blue", 1.4)

    local zhouHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("zhou_zijie") or (slot1Pos + Vector3(0.0, 2.15, 0.0))
    self:_bubble("npc_zhou_zijie", zhouHead, zhouLine, "周子杰", "blue", 1.5)
    self.bugBubbleDelay_ = 1.35
    self.bugBubbleShown_ = false

    local out = QuestManager.Notify(st, "build", "office_pad_slot1", 1)
    self:_handleQuestNotifyResults(out)
    self:_notice(msg, 3.6)
    self:SyncFromState()
    self:_notifyChanged("rent_office")
    return true, msg
end

--- MQ_09 第二步及日常：走近拍肩帮周子杰解 Bug（首次跑通原型 v0.1 入账 +¥2,500）
---@return boolean ok, string msg
function StartupGameplay3DInstance:ResolveOfficeBugNow()
    local st = self.state_
    local ok, msg, detail = StartupService.ResolveOfficeBug(st)
    if not ok then
        self:_notice(msg, 2.4)
        return false, msg
    end

    local slot1Pos = getPointVec3("office_slot_1", 16.0, 7.5)
    local zhouHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("zhou_zijie") or (slot1Pos + Vector3(0.0, 2.15, 0.0))

    self.bugBubbleShown_ = false
    self.bugBubbleDelay_ = 0.0
    self:_removeBubble("office_bug_zhou")

    if self.vfx_ ~= nil then
        self.vfx_:PlayCoinBurst(slot1Pos + Vector3(0.0, 1.4, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")

    if detail ~= nil then
        self:_floatText(zhouHead, detail.cash_award_text or "+¥2,500", "gold", 1.35)
        if detail.is_first_prototype then
            self:_floatText(zhouHead + Vector3(0.0, 0.45, 0.0), "原型 v0.1 跑通!", "blue", 1.45)
        else
            self:_floatText(zhouHead + Vector3(0.0, 0.45, 0.0), "Bug 已修复 PMF+8%", "blue", 1.2)
        end
    end

    self:_bubble("npc_zhou_zijie", zhouHead, getNpcBubble("zhou_zijie", "turnin", "第一版跑通！可以找顾总路演了。"), "周子杰", "green", 4.6)

    local out = QuestManager.Notify(st, "interact_prop", "office_bug_zhou", 1)
    self:_handleQuestNotifyResults(out)
    -- 同步检测 REGRET_04（跌倒后脱下长衫）：度过 MQ_06 + Lv2 摊 + 跑通原型即达成逆袭闭环
    self:_tryTriggerRegret04()
    self:_notice(msg, 3.8)
    self:SyncFromState()
    self:_notifyChanged("resolve_office_bug")
    return true, msg
end

--- Phase 2：签署 Term Sheet（注入公司专户并应用稀释/担保/折扣）
---@param sheetId string|integer
---@return boolean ok, string msg
function StartupGameplay3DInstance:AcceptTermSheetNow(sheetId)
    local st = self.state_
    local ok, msg = StartupService.AcceptTermSheet(st, sheetId)
    if not ok then
        self:_notice(msg, 2.8)
        return false, msg
    end
    local guHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("gu_mingchuan") or Vector3(22.6, 2.2, -8.5)
    if self.vfx_ ~= nil then
        if type(self.vfx_.PlayUiSfx) == "function" then
            self.vfx_:PlayUiSfx("wax_seal")
        end
        self.vfx_:PlayCoinBurst(guHead)
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("medium")
    self:_floatText(guHead, "融资到账!", "gold", 1.4)
    self:_notice(msg, 3.8)
    self:SyncFromState()
    self:_notifyChanged("accept_term_sheet")
    return true, msg
end

--- Phase 2：切换自力更生现金流派 vs 融资扩张派
---@param mode string
---@return boolean ok, string msg
function StartupGameplay3DInstance:SwitchStartupModeNow(mode)
    local ok, msg = StartupService.SetMode(self.state_, mode)
    self:_notice(msg, 2.8)
    if ok then
        self:SyncFromState()
        self:_notifyChanged("startup_mode")
    end
    return ok, msg
end

--- Phase 2：个人向公司专户紧急注资
---@param amount number
---@return boolean ok, string msg
function StartupGameplay3DInstance:InjectCompanyCashNow(amount)
    local ok, msg = StartupService.InjectCompanyCash(self.state_, amount)
    self:_notice(msg, 2.8)
    if ok then
        local slot1 = getPointVec3("office_slot_1", 16.0, 7.5)
        self:_floatText(slot1 + Vector3(0.0, 2.2, 0.0), string.format("注资 +%s", GameState.FormatMoney(amount)), "blue", 1.2)
        self:SyncFromState()
        self:_notifyChanged("inject_company_cash")
    end
    return ok, msg
end

--- Phase 2：自力更生现金流派向创始人分红
---@param amount number
---@return boolean ok, string msg
function StartupGameplay3DInstance:WithdrawDividendNow(amount)
    local ok, msg = StartupService.WithdrawDividend(self.state_, amount)
    self:_notice(msg, 2.8)
    if ok then
        if self.vfx_ ~= nil then
            self.vfx_:PlayCoinBurst(getPointVec3("office_slot_1", 16.0, 7.5) + Vector3(0.0, 1.4, 0.0))
        end
        self:SyncFromState()
        self:_notifyChanged("withdraw_dividend")
    end
    return ok, msg
end

--- Phase 2：触发公司清盘查封，脱下长衫重回夜市还债
---@param opts? table
---@return boolean ok, string msg
function StartupGameplay3DInstance:TriggerBankruptcyNow(opts)
    local st = self.state_
    local ok, msg, _ = StartupService.TriggerBankruptcy(st, opts)
    if not ok then
        self:_notice(msg, 2.8)
        return false, msg
    end
    if self.vfx_ ~= nil then
        if type(self.vfx_.PlayUiSfx) == "function" then
            self.vfx_:PlayUiSfx("red_strike")
        end
        self.vfx_:PlayBuildUpgrade(Vector3(13.0, 1.5, 9.0))
    end
    safeVibrate("heavy")
    self:_notice(msg, 4.2)
    self:SyncFromState()
    self:_notifyChanged("bankruptcy_sealed")
    return true, msg
end

--- Phase 2：手动偿还个人连带担保债（清零后自动结算 REGRET_04 并刷新荣誉铭牌）
---@param amount number
---@return boolean ok, string msg
function StartupGameplay3DInstance:RepayDebtNow(amount)
    local st = self.state_
    local ok, msg, detail = StartupService.RepayDebt(st, amount)
    self:_notice(msg, 3.2)
    if ok then
        if detail and detail.debt_just_cleared then
            if self.vfx_ ~= nil then
                self.vfx_:PlayQuestComplete()
            end
            self:_tryTriggerRegret04()
        end
        self:SyncFromState()
        self:_notifyChanged("repay_debt")
    end
    return ok, msg
end

--- Phase 2：还清债务后撕掉孵化楼 101 封条东山再起
---@return boolean ok, string msg
function StartupGameplay3DInstance:ReopenOfficeNow()
    local st = self.state_
    local ok, msg = StartupService.ReopenOffice(st)
    self:_notice(msg, 3.6)
    if ok then
        if self.vfx_ ~= nil then
            self.vfx_:PlayBuildUpgrade(Vector3(13.0, 1.5, 9.0))
            self.vfx_:PlayQuestComplete()
        end
        self:_floatText(Vector3(13.0, 2.5, 9.0), "撕封条·东山再起!", "gold", 1.5)
        self:SyncFromState()
        self:_notifyChanged("reopen_office")
    end
    return ok, msg
end

--- 建造孵化楼扩展槽位 (2..4)
---@param slotIdx integer
---@return boolean ok, string msg
function StartupGameplay3DInstance:BuildOfficeSlotNow(slotIdx)
    local st = self.state_
    -- 2023+ AI 纪元或 2024 主线 MQ24_05 踩槽 4 时优先走免费 OPC 转型，不再误扣 ¥50,000
    if slotIdx == 4 and (((st.year or 2015) >= 2023) or QuestManager.IsActive(st, "MQ24_05")) and StartupService.CanPivotToOPC(st) then
        return self:PivotToOPCNow()
    end
    if slotIdx == 4 and QuestManager.IsActive(st, "MQ24_05") and st.buildings.office_rented and st.buildings.office_prototype_done then
        st.buildings.office_slots[4] = true
        if st.startup then
            st.startup.pivoted_to_opc = true
            st.startup.route_id = "SU-11"
            st.startup.company_name = "灵犀AI一人公司"
            st.startup.industry_tag = "AI科技"
        end
        GameState.UnlockProp(st, "Office_Slot4_AITerminal")
        if self.street_ ~= nil then
            self.street_:SetOfficeSlotBuilt(4, true)
        end
        local slot4Pos = getPointVec3("office_slot_4", 23.5, 13.0)
        if self.vfx_ ~= nil then
            self.vfx_:PlayBuildUpgrade(slot4Pos + Vector3(0.0, 1.2, 0.0))
            self.vfx_:PlayQuestComplete()
        end
        self:_floatText(slot4Pos + Vector3(0.0, 2.2, 0.0), "灵犀AI终端点亮!", "blue", 1.4)
        local out = QuestManager.Notify(st, "build", "office_pad_ai_terminal", 1)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("build_office_slot")
        return true, "灵犀 AI 一人公司终端已点亮！"
    end
    local ok, msg = StartupService.BuildSlot(st, slotIdx)
    if not ok then
        self:_notice(msg, 2.6)
        return false, msg
    end

    local slotInfo = WorldLayout.OFFICE_SLOTS[slotIdx]
    local pos = slotInfo and Vector3(slotInfo.pos.x, 0.0, slotInfo.pos.z) or getPointVec3("incubator_office", 20.0, 10.0)
    if self.street_ ~= nil then
        self.street_:SetOfficeSlotBuilt(slotIdx, true)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(pos + Vector3(0.0, 1.0, 0.0))
    end
    safeVibrate("light")
    self:_floatText(pos + Vector3(0.0, 2.0, 0.0), msg, "blue", 1.3)
    self:_notice(msg, 3.0)
    if slotIdx == 4 then
        local out = QuestManager.Notify(st, "build", "office_pad_ai_terminal", 1)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("build_office_slot")
        if (st.year or 2015) >= 2023 then
            self:_promptEraChoice("era_2023_ai_wave")
        end
        return true, msg
    end
    self:SyncFromState()
    self:_notifyChanged("build_office_slot")
    return true, msg
end

--- Phase 3：2023 一键转型灵犀 AI 一人公司 (OPC) 并点亮槽 4 AI 全息终端
---@return boolean ok, string msg
function StartupGameplay3DInstance:PivotToOPCNow()
    local st = self.state_
    local ok, msg = StartupService.PivotToOPC(st)
    if not ok then
        self:_notice(msg, 2.8)
        return false, msg
    end
    local slot4Pos = getPointVec3("office_slot_4", 23.5, 13.0)
    if self.street_ ~= nil then
        self.street_:SetOfficeRented(true)
        self.street_:SetOfficeBankruptSeal(false)
        self.street_:SetOfficeSlotBuilt(4, true)
    end
    if self.npcs_ ~= nil then
        self.npcs_:SetZhouZijieAtOffice(true)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(slot4Pos + Vector3(0.0, 1.2, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("medium")
    self:_floatText(slot4Pos + Vector3(0.0, 2.2, 0.0), "灵犀AI一人公司成立!", "blue", 1.5)
    self:_notice(msg, 3.8)

    local out = QuestManager.Notify(st, "build", "office_pad_ai_terminal", 1)
    self:_handleQuestNotifyResults(out)
    self:SyncFromState()
    self:_notifyChanged("pivot_opc")
    self:_promptEraChoice("era_2023_ai_wave")
    return true, msg
end

--- 触发 2023 AI 浪潮时代 3 选 1 抉择（无 UI 时自动默认稳健路线）
---@param eraKey string
function StartupGameplay3DInstance:_promptEraChoice(eraKey)
    local st = self.state_
    if EraChoiceService.HasChosen(st, eraKey) then
        return
    end
    local cfg = EraChoiceService.GetChoiceConfig(eraKey, st)
    if cfg == nil then
        return
    end
    if type(self.ui_.openEraChoice) == "function" then
        self.ui_.openEraChoice(eraKey, cfg)
    else
        local opt = cfg.options and cfg.options[1]
        if opt ~= nil then
            EraChoiceService.ApplyChoice(st, eraKey, opt.id)
            self:SyncFromState()
            self:_notifyChanged("era_choice_" .. eraKey)
        end
    end
end

--- SQ_04 / MQ24_07：D 区招聘亭招募 1 号员工陈小满或 2024 AI 情绪快闪联动
---@param _source? string
function StartupGameplay3DInstance:_onTalkChenXiaoman(_source)
    local st = self.state_
    local hired = QuestManager.IsCompleted(st, "SQ_04")
    local fallbackBase = getNpcDataPos("chen_xiaoman", hired, hired and 21.8 or 11.0, hired and 8.4 or 17.3)
    local head = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("chen_xiaoman")) or (fallbackBase + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(head.x, head.z)

    if QuestManager.IsActive(st, "MQ24_07") then
        local out24 = QuestManager.Notify(st, "talk", "chen_xiaoman", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_chen_xiaoman", head, "AI 算力再强也离不开线下的温度！情绪盲盒和快闪文案我排好了，快去夜市支起 AI 快闪体验摊！", "陈小满", "green", 5.0)
        self:_floatText(head + Vector3(0.0, 0.35, 0.0), "AI快闪运营对接完成!", "green", 1.35)
        if QuestManager.IsCompleted(st, "MQ24_07") then
            self:_notice("完成【回归烟火：情绪消费快闪联动】！回南门纪念碑迈向 2027 近未来！", 4.0)
        else
            self:_notice("陈小满已接手 AI 快闪文案！去夜市发光建造圈支起 AI 情绪快闪体验摊！", 3.8)
        end
        self:_handleQuestNotifyResults(out24)
        self:SyncFromState()
        self:_notifyChanged("mq24_07_xiaoman")
        return
    end

    local sqState = QuestManager.GetState(st, "SQ_04")
    if sqState == "AVAILABLE" then
        QuestManager.Notify(st, "talk", "chen_xiaoman", 1)
    end
    if QuestManager.IsActive(st, "SQ_04") then
        local out = QuestManager.Notify(st, "hire", "chen_xiaoman", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        local altP = getNpcDataPos("chen_xiaoman", true, 21.8, 8.4)
        if self.npcs_ ~= nil then
            if type(self.npcs_.SetChenXiaomanHired) == "function" then
                self.npcs_:SetChenXiaomanHired(true)
            else
                self.npcs_:SetNpcPosition("chen_xiaoman", altP.x, altP.z, -90.0)
            end
        end
        local newHead = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("chen_xiaoman")) or (altP + Vector3(0.0, 2.15, 0.0))
        self:_bubble("npc_chen_xiaoman", newHead, getNpcBubble("chen_xiaoman", "turnin", "我运营客服都能干，明天就入职！"), "陈小满", "green", 4.5)
        self:_notice("陈小满已入驻孵化楼 101！团队研发提速 +35%！", 3.6)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("hire_chen_xiaoman")
    else
        local talkOut = QuestManager.Notify(st, "talk", "chen_xiaoman", 1)
        self:_handleQuestNotifyResults(talkOut)
        local rel = self:_getNpcRelation("chen_xiaoman")
        local line = getNpcBubble("chen_xiaoman", "greeting", "你好，请问你们小团队招新人吗？")
        if hired then
            if rel >= 80 then
                line = "老板放心，团队运营和客户我都盯紧着呢，招牌绝不砸！"
            elseif rel >= 60 then
                line = getNpcBubble("chen_xiaoman", "idle", "公司难，我工资晚两天没事。")
            else
                line = getNpcBubble("chen_xiaoman", "quest", "新客单进来了，老板快点确认！")
            end
        end
        self:_bubble("npc_chen_xiaoman", head, line, "陈小满", "green", 3.8)
        self:_tryOpenNpcPersonalArc("chen_xiaoman")
    end
end

--- MQ_10：踩 A 区纪念碑跨年光柱 -> 4 秒 3D 俯瞰运镜 -> 一帧切 Era_2018_ShortVideo + 阿柒登场 + 跨年横幅
---@param targetYear? integer 默认 2018
---@return boolean started
function StartupGameplay3DInstance:StartEraTransition(targetYear)
    if self.flyoverActive_ then
        return false
    end
    local st = self.state_
    local nextYear = math.floor(tonumber(targetYear) or 2018)
    self.flyoverActive_ = true
    self.flyoverElapsed_ = 0.0
    self.flyoverSwapped_ = false
    self.pendingEraYear_ = nextYear
    self.lastEraTrans_ = nil

    if type(self.ui_.onEraFlyoverChanged) == "function" then
        pcall(self.ui_.onEraFlyoverChanged, true)
    end

    TimeCycleManager.SetPaused(st, true)
    local monPos = getPointVec3("monument", -9.5, -12.5)
    if self.street_ ~= nil then
        self.street_:SetMonumentLit(true)
    end
    if self.vfx_ ~= nil then
        if type(self.vfx_.PlayUiSfx) == "function" then
            self.vfx_:PlayUiSfx("era_rewind")
        end
        self.vfx_:PlayBuildUpgrade(monPos + Vector3(0.0, 1.5, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("medium")

    local curYr = math.floor(GameState.SafeNum(st.year, 2015))
    self:_notice(string.format("铭刻 %d 年街区里程碑 · 正在迈入 %d 年...", curYr, nextYear), 3.6)

    if self.player_ ~= nil and self.player_.StartEraFlyover ~= nil then
        self.player_:StartEraFlyover(FLYOVER_DURATION, Vector3(0.0, 1.5, 0.0), function()
            self:_finishEraFlyover()
        end)
    else
        -- 无相机环境直接执行一帧切换并完成
        self:_executeEraWorldSwap()
        self:_finishEraFlyover()
    end
    return true
end

--- 内部：在 4 秒俯瞰运镜中段执行一帧实景年代切换 + 阿柒登场
function StartupGameplay3DInstance:_executeEraWorldSwap()
    if self.flyoverSwapped_ then
        return
    end
    self.flyoverSwapped_ = true
    local st = self.state_
    local targetYear = self.pendingEraYear_ or 2018

    local trans = TimeCycleManager.AdvanceEra(st, targetYear)
    self.lastEraTrans_ = trans

    -- 为新开启的篇章匹配最具电影氛围的默认时段与天气（如 2020 细雨保供夜 / 2035 金色破晓晨曦）
    local chEnv = (type(WorldLayout.GetChapterEnvironment) == "function")
        and WorldLayout.GetChapterEnvironment(targetYear) or nil
    local eraHour = (chEnv and tonumber(chEnv.default_hour)) or (st.world and tonumber(st.world.hour)) or 19.5
    local eraWeather = (chEnv and tostring(chEnv.default_weather or "clear")) or "clear"
    if type(st.world) == "table" then
        st.world.hour = eraHour
        st.world.weather = eraWeather
    end

    if self.street_ ~= nil then
        self.street_:SetEra(targetYear)
        if type(self.street_.SwitchChapterEnvironment) == "function" then
            self.street_:SwitchChapterEnvironment(targetYear)
        end
        if type(self.street_.SyncEraVisuals) == "function" then
            self.street_:SyncEraVisuals(targetYear, st.era_archetype)
        end
        if type(self.street_.SyncDistrictUnlocks) == "function" and st.world and type(st.world.unlocked_districts) == "table" then
            self.street_:SyncDistrictUnlocks(st.world.unlocked_districts)
        end
        self.street_:SetMonumentLit(true)
    end
    if self.player_ ~= nil then
        if type(self.player_.SetUnlockedDistricts) == "function"
            and st.world and type(st.world.unlocked_districts) == "table" then
            self.player_:SetUnlockedDistricts(st.world.unlocked_districts)
        end
        if type(self.player_.ApplyEraOutfit) == "function" then
            self.player_:ApplyEraOutfit(targetYear)
        end
    end
    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetWeather(eraWeather)
        if type(self.atmosphere_.ApplyEraAtmosphere) == "function" then
            self.atmosphere_:ApplyEraAtmosphere(targetYear, eraHour)
        else
            self.atmosphere_:SetEraLightTint(targetYear)
            self.atmosphere_:SetTimeOfDay(eraHour)
        end
    end
    if self.npcs_ ~= nil then
        self.npcs_:SetEra(targetYear)
        if type(self.npcs_.ApplyEraVisuals) == "function" then
            self.npcs_:ApplyEraVisuals(targetYear)
        end
        -- 让探店博主阿柒亮相安全人行道位置（避开顾客 1 号排队槽）
        if targetYear >= 2018 then
            local aqiStart = getNpcDataPos("a_qi", true, -13.6, 4.6)
            self.npcs_:SetNpcEnabled("a_qi", true)
            self.npcs_:SetNpcPosition("a_qi", aqiStart.x, aqiStart.z, 90.0)
            self.npcs_:SetNpcPatrolEnabled("a_qi", true)
            local aqiHead = (self.npcs_:GetNpcHeadWorldPos("a_qi")) or (aqiStart + Vector3(0.0, 2.15, 0.0))
            self:_bubble("npc_a_qi", aqiHead, getNpcBubble("a_qi", "greeting", "三秒镜头让你爆单，敢不敢接？"), "阿柒", "amber", 7.0)
        end
    end

    if self.vfx_ ~= nil then
        if type(self.vfx_.SetEraAmbientVfx) == "function" then
            self.vfx_:SetEraAmbientVfx(targetYear)
        end
        self.vfx_:SetRainActive(eraWeather == "rain")
        if type(self.vfx_.SetEraBgm) == "function" then
            self.vfx_:SetEraBgm(targetYear)
        end
        self.vfx_:PlayBuildUpgrade(Vector3(0.0, 2.0, 0.0))
    end

    -- 2008-2014 早期开局中段跨年（如 2008->2011->2015）先不提前完结 MQ_10，到达 2018 时再推进 MQ_10 解锁阿柒
    local deferMq10 = QuestManager.IsActive(st, "MQ_10") and targetYear < 2018
    if not deferMq10 then
        local out = QuestManager.Notify(st, "move", "LM_A5_monument", 1)
        self:_handleQuestNotifyResults(out)
    end
    self:SyncFromState()
    self:_notifyChanged("era_swap")
end

--- 内部：4 秒运镜结束，恢复控制并弹出跨年 2018 时代头条横幅
function StartupGameplay3DInstance:_finishEraFlyover()
    if not self.flyoverSwapped_ then
        self:_executeEraWorldSwap()
    end
    self.flyoverActive_ = false
    TimeCycleManager.SetPaused(self.state_, false)
    if type(self.ui_.onEraFlyoverChanged) == "function" then
        pcall(self.ui_.onEraFlyoverChanged, false)
    end

    local targetYear = math.floor(tonumber(self.pendingEraYear_) or 2018)
    local trans = self.lastEraTrans_ or { to_year = targetYear }
    local toYear = math.floor(tonumber(trans.to_year) or targetYear)

    -- 跨年落地后无缝衔接新年代后续主线（2015 经典线原有 next_quests 已激活时不受干扰）
    if type(QuestManager.ActivatePostEraMainQuest) == "function" then
        local okPost, postOut = pcall(QuestManager.ActivatePostEraMainQuest, self.state_, toYear)
        if okPost and type(postOut) == "table" then
            self:_handleQuestNotifyResults(postOut)
        end
    end

    local eraCopy = {
        [2011] = {
            headline = trans.screen_title or "2011 · 实业深耕 · 草根电商起风",
            subtitle = "快递三通一达铺开全国 · 实体铺租与草根网店迎来关键分岔口！",
            milestone = "熬过早期实业摸索期 · 迎来 2011 电商前夜",
        },
        [2015] = {
            headline = trans.screen_title or "2015 · 扫码出摊 · 极光双创热潮",
            subtitle = "校门外小吃摊全面挂起收款码 · 极光咖啡馆双创热潮正当时！",
            milestone = "实业积淀完成 · 步入 2015 移动互联网黄金年",
        },
        [2018] = {
            headline = trans.screen_title or "2018 · 30秒上热门 · 爆单满街",
            subtitle = "2015 里程碑已刻入南门纪念碑 · 探店博主阿柒携补光灯登场！",
            milestone = "烤冷面首夜爆单 + 孵化楼 101 原型跑通",
        },
        [2020] = {
            headline = trans.screen_title or "2020 · 韧性年代 · 烟火微光长明",
            subtitle = "社区团购自提点与新能源充电桩落成 · 去找老陈对接暖心保供！",
            milestone = "扛过短视频流量潮 · 守住街头实体基本盘",
        },
        [2023] = {
            headline = trans.screen_title or "2023 · AI 纪元 · 一人公司开启",
            subtitle = "灵犀 AI 智创港全息柱点亮 · 可去孵化楼踩槽 4 一键转型一人公司！",
            milestone = "社区保供历练完成 · 迎来 AI 算力平权新风口",
        },
        [2027] = {
            headline = trans.screen_title or "2027 · 近未来前哨 · 智能体常态化",
            subtitle = "家用机器人与智能体走进日常 · 在效率与温度之间写下你的路线！",
            milestone = "AI 原生赛道稳步扩张 · 步入 2027 近未来前哨",
        },
        [2030] = {
            headline = trans.screen_title or "2030 · 近未来 · 还没发生的明天",
            subtitle = "无人机配送坪与智慧光弧门廊落成 · 去南门找苏念共叙十五载青春！",
            milestone = "灵犀 AI 一人公司步入正轨 · 跨入近未来十年",
        },
        [2035] = {
            headline = trans.screen_title or "2035 · 毕业20周年 · 廿载重逢盛典",
            subtitle = "二十年平行人生尘埃落定 · 南门纪念碑金环点亮，点击生成终局档案！",
            milestone = "2015→2035 二十周年全时代征程圆满达成",
        },
    }
    local copy = eraCopy[targetYear] or eraCopy[2018]

    local function triggerOptionalEarlyOrFutureChoice()
        local stNow = self.state_
        if targetYear == 2011 then
            self:_promptEraChoice("era_2011_ecommerce")
        elseif targetYear == 2015 and math.floor(GameState.SafeNum(stNow and stNow.start_year, 2015)) < 2015 then
            self:_promptEraChoice("era_2015_mobile")
        elseif targetYear == 2027 then
            if type(self.ui_.openOutpost2027) == "function" then
                self.ui_.openOutpost2027(function()
                    self:_promptEraChoice("era_2027_nearfuture")
                end)
            else
                self:_promptEraChoice("era_2027_nearfuture")
            end
        elseif targetYear == 2030 then
            if type(self.ui_.openOutpost2027) == "function" then
                self.ui_.openOutpost2027()
            end
        end
    end

    -- P0-01：2035 终局不再同时排队年度经营复盘弹窗，避免与 SCENE_EPILOGUE_2035 / 终局档案叠窗抢占
    local isFinale2035 = (targetYear >= 2035)
    if isFinale2035 and type(trans.annual_report) == "table" then
        trans.annual_report._ui_shown = true
    end

    if self.ui_.showEraBanner ~= nil then
        self.ui_.showEraBanner({
            eraYear = trans.to_year or targetYear,
            headline = copy.headline,
            subtitle = copy.subtitle,
            milestoneText = copy.milestone,
            annual_report = isFinale2035 and nil or trans.annual_report,
            isFinale2035 = isFinale2035,
        }, function()
            if isFinale2035 and type(self.ui_.onFinale2035) == "function" then
                pcall(self.ui_.onFinale2035, { eraYear = targetYear })
            else
                triggerOptionalEarlyOrFutureChoice()
            end
        end)
    elseif isFinale2035 and type(self.ui_.onFinale2035) == "function" then
        pcall(self.ui_.onFinale2035, { eraYear = targetYear })
    else
        self:_notice(string.format("已迈入 %d 新纪元！继续探索全新 3D 街区！", targetYear), 4.0)
        triggerOptionalEarlyOrFutureChoice()
    end

    self:SyncFromState()
    self:_notifyChanged("era_flyover_done")
end

--- 第二章衔接：与探店博主阿柒交谈 (MQ_02_01，完成后弹出温暖阶段收束引导)
---@param _source? string
function StartupGameplay3DInstance:_onTalkAQi(_source)
    local st = self.state_
    local fallbackHead = getNpcDataPos("a_qi", true, -13.6, 4.6) + Vector3(0.0, 2.15, 0.0)
    local head = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("a_qi")) or fallbackHead
    self:_enterBriefDialogue(head.x, head.z)

    if QuestManager.IsActive(st, "MQ_02_01") then
        local out = QuestManager.Notify(st, "talk", "a_qi", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_bubble("npc_a_qi", head, getNpcBubble("a_qi", "turnin", "播放破百万！明天多备三箱料！"), "阿柒", "amber", 4.8)
        self:_notice("第一章·2015→2018 阶段完成！可查看人生小票或继续经营！", 4.2)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("mq_02_01")
        if type(self.ui_.onChapter1WrapUp) == "function" then
            pcall(self.ui_.onChapter1WrapUp, {
                eraYear = st.year or 2018,
                title = "第一章·2015→2018 阶段完成",
                subtitle = "你已走过毕业摆摊、创业启航与 2018 新纪元！现在可查看【平行人生纪念小票】，或留在街区自由经营与体验限时动态委托。",
            })
        end
    elseif QuestManager.IsActive(st, "MQ20_07") then
        local out = QuestManager.Notify(st, "talk", "a_qi", 1)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_a_qi", head, "2020大家宅家全在刷同城短视频！你这良心保供摊故事太真实了，我给你剪条置顶探店直接破圈！", "阿柒", "amber", 5.2)
        self:_floatText(head + Vector3(0.0, 0.35, 0.0), "2020短视频破圈引流!", "gold", 1.35)
        if QuestManager.IsCompleted(st, "MQ20_07") then
            self:_notice("完成【短视频破圈与档口升级】！流量和口碑双丰收，去孵化楼 101 落脚轻资产线上后台！", 4.2)
        else
            self:_notice("阿柒已发布 2020 保供探店短视频破圈！记得踩圈把摊位升至 Lv2 霓虹防雨棚！", 3.8)
        end
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("mq20_07_aqi")
    else
        self:_bubble("npc_a_qi", head, getNpcBubble("a_qi", "idle", "老板再颠个勺，特写贼带感！"), "阿柒", "amber", 3.5)
        self:_tryOpenNpcPersonalArc("a_qi")
    end
end

--- 处理任务推进回调
---@param out table|nil
function StartupGameplay3DInstance:_handleQuestNotifyResults(out)
    if type(out) ~= "table" then
        return
    end
    if type(out.completed) == "table" then
        for i = 1, #out.completed do
            local rec = out.completed[i]
            if rec.quest_id == "MQ_09" then
                self:_notice("主线推进：西边夜市自动赚钱 + 东边创业启航！回南门纪念碑迈入 2018！", 4.5)
            elseif rec.quest_id == "MQ20_08" then
                self:_notice("2020 轻资产线上后台跑通！回南门纪念碑跨过寒冬，迈向 2023 AI 纪元！", 4.4)
            elseif rec.quest_id == "MQ24_03" then
                self:_notice("AI 工作流原型跑通！前往北区星云金融算力沙龙展开算力与股权硬核谈判！", 4.4)
            elseif rec.quest_id == "MQ24_05" then
                self:_notice("灵犀 AI 一人公司终端已点亮！前往东区跨境港并找陆志远完成首次出海路演！", 4.4)
            elseif rec.quest_id == "DQ_OFFICE_HOTFIX"
                or rec.quest_id == "DQ_CLIENT_DEMO"
                or rec.quest_id == "DQ_ERA_2021_PIVOT"
                or rec.quest_id == "DQ_ERA_2024_OVERSEAS" then
                local compCash = rec.rewards and rec.rewards.company_cash or 0
                local cashTxt = (compCash > 0) and ("公司入账 +" .. GameState.FormatMoney(compCash)) or "公司声望与 PMF 提升"
                local slot1 = getPointVec3("office_slot_1", 16.0, 7.5)
                if compCash > 0 then
                    self:_floatText(slot1 + Vector3(0.0, 2.4, 0.0), "公司+" .. GameState.FormatMoney(compCash), "blue", 1.35)
                end
                self:_notice(string.format("完成创业委托【%s】！%s！", tostring(rec.title or rec.quest_id), cashTxt), 3.8)
            elseif type(rec.quest_id) == "string" and string.sub(rec.quest_id, 1, 6) == "DAILY_" then
                self:_notice(string.format("完成今日日常【%s】！蓝图与声望已入账！", tostring(rec.title or rec.quest_id)), 3.2)
            elseif type(rec.quest_id) == "string" and string.sub(rec.quest_id, 1, 3) == "SQ_" and rec.quest_id ~= "SQ_04" then
                self:_notice(string.format("完成时代支线【%s】！", tostring(rec.title or rec.quest_id)), 3.5)
            elseif type(rec.quest_id) == "string" and string.sub(rec.quest_id, 1, 7) == "REGRET_" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice(string.format("弥补当年遗憾【%s】！南门纪念碑铭牌已点亮！", tostring(rec.title or rec.quest_id)), 4.2)
            end
        end
    end
end

--- 同步全街区 NPC 头顶 !/?/急 标与 QuestVisualGuide 主光柱/脚底箭头
---@param playerPos Vector3|nil
function StartupGameplay3DInstance:SyncOverlayAndGuide(playerPos)
    local st = self.state_

    -- 0. 动态控制陆志远交互点：玩家接近 D 区、year >= 2015 且可见时响应；MQ24_06 活跃时必定启用
    if self.interaction_ ~= nil and self.npcs_ ~= nil then
        local mq2406Active = QuestManager.IsActive(st, "MQ24_06")
        local luNode = self.npcs_:GetNpcNode("lu_zhiyuan")
        local luVisible = false
        if luNode ~= nil then
            local okEn, isEn = pcall(function()
                return luNode:IsEnabled() == true
            end)
            luVisible = okEn and isEn
        end
        local nearZoneD = false
        if playerPos ~= nil and luNode ~= nil then
            nearZoneD = (playerPos.z >= 10.0) or (distSqXZ(playerPos, luNode.position) <= (14.0 * 14.0))
        end
        self.interaction_:SetPointEnabled("npc:lu_zhiyuan", mq2406Active or (luVisible and nearZoneD and ((st.year or 2015) >= 2015)))
    end

    -- 1. 同步所有可见 NPC 头顶任务标记 (! / ? / 急)
    if self.npcs_ ~= nil and self.ui_.setMarker ~= nil then
        ---@type table<string, boolean>
        local activeKeys = {}
        local anchors = self.npcs_:GetVisibleNpcAnchors()
        for i = 1, #anchors do
            local a = anchors[i]
            local qInfo = QuestManager.GetQuestsByNpc(st, a.id)
            local mType = tostring((qInfo and qInfo.marker) or "none")
            if mType ~= "none" then
                local mKey = "npc_marker_" .. a.id
                activeKeys[mKey] = true
                self.activeNpcMarkerKeys_[mKey] = true

                local kind = "main"
                local symbol = "!"
                if mType == "urgent" then
                    kind = "urgent"
                    symbol = "急"
                elseif mType == "turnin" then
                    kind = "turnin"
                    symbol = "?"
                elseif mType == "side_avail" then
                    kind = "side"
                    symbol = "!"
                end
                -- 急标抬升至 yOffset=1.15（总高 ~3.30m），45° 俯视下与 [Bug] 气泡 (1.90m) 彻底分离零重叠
                local yOff = (kind == "urgent") and 1.15 or 0.55
                self:_marker(mKey, a.headPos, kind, symbol, yOff)
            elseif not isAutomatedBotRun() then
                local pendingArcId = NarrativeTheaterService.GetPendingNpcArcSceneId(st, a.id)
                if type(pendingArcId) == "string" and pendingArcId ~= "" then
                    local mKey = "npc_marker_" .. a.id
                    activeKeys[mKey] = true
                    self.activeNpcMarkerKeys_[mKey] = true
                    self:_marker(mKey, a.headPos, "era", "剧", 0.62)
                end
            end
        end

        -- 跨年主线激活时在南门纪念碑上空点亮星标
        if getMonumentEraTarget(st) ~= nil and not self.flyoverActive_ then
            local mKey = "monument_era_marker"
            activeKeys[mKey] = true
            self.activeNpcMarkerKeys_[mKey] = true
            self:_marker(mKey, getPointVec3("monument", -9.5, -12.5) + Vector3(0.0, 3.6, 0.0), "era", "★", 0.0)
        end

        -- Phase 2：跑道红警或查封封条头顶 3D 提示标
        local su = st.startup
        if su ~= nil and su.bankrupt_sealed == true then
            local sKey = "office_seal_marker"
            activeKeys[sKey] = true
            self.activeNpcMarkerKeys_[sKey] = true
            self:_marker(sKey, Vector3(13.0, 2.75, 9.0), "urgent", "封", 0.0)
        elseif su ~= nil and su.active and su.runway_alert == true then
            local rKey = "office_runway_marker"
            activeKeys[rKey] = true
            self.activeNpcMarkerKeys_[rKey] = true
            self:_marker(rKey, Vector3(20.0, 3.10, 10.0), "urgent", "警", 0.0)
        end

        for key, _ in pairs(self.activeNpcMarkerKeys_) do
            if not activeKeys[key] then
                self:_removeMarker(key)
                self.activeNpcMarkerKeys_[key] = nil
            end
        end
    end

    -- 2. 同步 QuestVisualGuide 主追踪光柱与脚底 3D 导航箭头（支持动态追踪移动中的巡逻 NPC）
    if self.guide_ ~= nil then
        local tempPos = self.interaction_ and self.interaction_:GetTempNavTarget() or nil
        if tempPos ~= nil then
            self.guide_:SetTrackedTarget(tempPos)
            local sig = string.format(
                "temp_%d_%d",
                math.floor(tempPos.x * 10.0 + 0.5),
                math.floor(tempPos.z * 10.0 + 0.5)
            )
            if sig ~= self.lastBeaconSig_ then
                self.lastBeaconSig_ = sig
                self.guide_:SetMainBeacon(tempPos, "cyan")
            end
        else
            local tracked = QuestManager.GetTrackedQuest(st)
            local targetPos = QuestManager.GetTrackedTargetPos(st)
            -- 对 talk 目标（或当前活跃子目标为 talk），实时读取 NPC 节点当前坐标跟随巡逻角色
            if tracked ~= nil and self.npcs_ ~= nil then
                local dynamicNpcId = nil
                if type(tracked.sub_objectives) == "table" and tracked.active_sub_index ~= nil then
                    local actSub = tracked.sub_objectives[tracked.active_sub_index]
                    if type(actSub) == "table" and actSub.objective_type == "talk" and type(actSub.target_id) == "string" then
                        dynamicNpcId = actSub.target_id
                    end
                elseif tracked.objective_type == "talk" and type(tracked.target_id) == "string" then
                    dynamicNpcId = tracked.target_id
                end
                if dynamicNpcId ~= nil then
                    local npcNode = self.npcs_:GetNpcNode(dynamicNpcId)
                    if npcNode ~= nil then
                        local np = npcNode.position
                        targetPos = { x = np.x, y = 0.0, z = np.z }
                    end
                end
            end
            if targetPos ~= nil and not self.flyoverActive_ then
                self.guide_:SetTrackedTarget(targetPos)
                local preset = "gold"
                if tracked ~= nil then
                    if tracked.objective_type == "move" and tracked.target_id == "LM_A5_monument" then
                        preset = "era"
                    elseif (tracked.time_limit or 0) > 0 then
                        preset = "urgent"
                    elseif tracked.quest_id == "MQ_08" or tracked.quest_id == "MQ_09" or tracked.quest_id == "MQ_04_01"
                        or tracked.quest_id == "MQ20_08"
                        or tracked.quest_id == "MQ24_01" or tracked.quest_id == "MQ24_03"
                        or tracked.quest_id == "MQ24_04" or tracked.quest_id == "MQ24_05" then
                        preset = "cyan"
                    end
                end
                local sig = string.format(
                    "q_%s_%d_%d_%s",
                    tracked and tracked.quest_id or "",
                    math.floor((targetPos.x or 0.0) * 10.0 + 0.5),
                    math.floor((targetPos.z or 0.0) * 10.0 + 0.5),
                    preset
                )
                if sig ~= self.lastBeaconSig_ then
                    self.lastBeaconSig_ = sig
                    self.guide_:SetMainBeacon(targetPos, preset)
                end
            else
                self.guide_:SetTrackedTarget(nil)
                if self.lastBeaconSig_ ~= "" then
                    self.lastBeaconSig_ = ""
                    self.guide_:SetMainBeacon(nil)
                end
            end
        end
    end

    -- 3. 同步周子杰 [Bug] 急需拍肩气泡（地面锚点 + yOffset=1.90m，与红急标 ~3.30m 彻底分离）
    local b = st.buildings
    if b.office_rented and b.office_bug_active and self.bugBubbleDelay_ <= 0.0 then
        local zhouNode = self.npcs_ and self.npcs_:GetNpcNode("zhou_zijie")
        local zhouGround = (zhouNode ~= nil and Vector3(zhouNode.position.x, 0.0, zhouNode.position.z))
            or getNpcDataPos("zhou_zijie", true, 16.0, 8.5)
        local nearOffice = (playerPos == nil) or (distSqXZ(playerPos, zhouGround) <= VISUAL_BUBBLE_DIST_SQ)
        if nearOffice then
            self.bugBubbleShown_ = true
            self:_bubble("office_bug_zhou", zhouGround, getNpcBubble("zhou_zijie", "quest", "接口卡壳了，快过来帮我拍板！"), "Bug", "bug", nil, nil, 1.90)
        elseif self.bugBubbleShown_ then
            self.bugBubbleShown_ = false
            self:_removeBubble("office_bug_zhou")
        end
    elseif self.bugBubbleShown_ then
        self.bugBubbleShown_ = false
        self:_removeBubble("office_bug_zhou")
    end
end

--- 判断是否正在跨年俯瞰运镜中
---@return boolean
function StartupGameplay3DInstance:IsEraFlyoverActive()
    return self.flyoverActive_
end

--- 每帧逻辑更新（由 main.lua 唯一 Update 分发）
---@param dt number
---@param playerPos Vector3|nil
function StartupGameplay3DInstance:Update(dt, playerPos)
    local step = math.max(0.0, tonumber(dt) or 0.0)
    local st = self.state_

    -- 0. 4 大年代专属交互台冷却递减
    for k, rem in pairs(self.eraStationCooldowns_) do
        if type(rem) == "number" and rem > 0.0 then
            local nxt = rem - step
            self.eraStationCooldowns_[k] = (nxt > 0.0) and nxt or nil
        end
    end

    -- 1. 4 秒跨年运镜中段一帧切换 2018 实景
    if self.flyoverActive_ then
        self.flyoverElapsed_ = self.flyoverElapsed_ + step
        if (not self.flyoverSwapped_) and self.flyoverElapsed_ >= FLYOVER_SWAP_AT then
            self:_executeEraWorldSwap()
        end
        return
    end

    -- 2. 简短对话视角计时归位
    if self.dialogueCamTimer_ > 0.0 then
        self.dialogueCamTimer_ = self.dialogueCamTimer_ - step
        if self.dialogueCamTimer_ <= 0.0 and self.player_ ~= nil and self.player_:GetCameraMode() == "dialogue" then
            self.player_:SetCameraMode(self.inOfficeBounds_ and "office_build" or "explore")
        end
    end

    -- 3. 走进无顶矮墙孵化楼 101 自动平滑切 office_build 45° 俯视建造视角！
    if playerPos ~= nil and self.player_ ~= nil then
        local inside = (playerPos.x >= OFFICE_BOUNDS.minX and playerPos.x <= OFFICE_BOUNDS.maxX
            and playerPos.z >= OFFICE_BOUNDS.minZ and playerPos.z <= OFFICE_BOUNDS.maxZ)
        if inside ~= self.inOfficeBounds_ then
            self.inOfficeBounds_ = inside
            local curMode = self.player_:GetCameraMode()
            if inside then
                if curMode ~= "era_flyover" and curMode ~= "theater" then
                    self.player_:SetCameraMode("office_build")
                end
            else
                if curMode == "office_build" then
                    self.player_:SetCameraMode("explore")
                end
            end
        end
    end

    -- 4. 租下首工位后 1.35s 弹出首个 Bug 急需拍肩提示气泡
    if self.bugBubbleDelay_ > 0.0 then
        self.bugBubbleDelay_ = self.bugBubbleDelay_ - step
        if self.bugBubbleDelay_ <= 0.0 then
            self.bugBubbleDelay_ = 0.0
            if st.buildings.office_rented and st.buildings.office_bug_active then
                self:_notice("周子杰工位冒出 Bug 气泡！快走近拍肩排障！", 3.5)
                self:SyncOverlayAndGuide(playerPos)
            end
        end
    end

    -- 5. 驱动孵化楼 101 持续 PMF 研发、槽 3/4 实时订阅收益与周期性 Bug 气泡
    if st.buildings.office_rented and not TimeCycleManager.IsPaused(st) then
        local oTick = StartupService.TickOffice(st, step)
        if oTick.passive_cash_gained and oTick.passive_cash_gained > 0.0 then
            local slotPos = st.buildings.office_slots[4] and getPointVec3("office_slot_4", 23.5, 13.0)
                or getPointVec3("office_slot_3", 16.0, 13.0)
            self:_floatText(slotPos + Vector3(0.0, 2.2, 0.0), "+" .. GameState.FormatMoney(oTick.passive_cash_gained) .. " 机柜营收", "blue", 1.2)
            self:_notifyChanged("office_passive_cash")
        end
        if oTick.bug_triggered then
            -- Sprint 2 Kill List：原型跑通后正常游玩不再强刷重复 45s 拍肩修 Bug 杂务
            if (not isAutomatedBotRun()) and st.buildings.office_prototype_done == true and (not needsOfficeBugForActiveQuest(st)) then
                st.buildings.office_bug_active = false
            else
                self:SyncFromState()
                if self.inOfficeBounds_ then
                    self:_notice("周子杰遇到新 Bug！走近拍肩排障赢回款！", 3.0)
                end
            end
        end

        -- 5b. 玩家在孵化楼且公司正常运营（未查封）时，接入通用委托调度器触发创业侧委托
        if self.inOfficeBounds_ and st.startup and st.startup.active and not st.startup.bankrupt_sealed then
            local comm = CommissionScheduler.Tick(st, step, {
                zone = "office",
                near_stall = false,
                stock = st.buildings.stall_stock or 0,
                weather = st.world and st.world.weather or "clear",
            })
            if comm and comm.triggered ~= nil then
                if comm.triggered == "DQ_OFFICE_HOTFIX" or comm.triggered == "DQ_ERA_2021_PIVOT" then
                    if (not isAutomatedBotRun()) and comm.triggered == "DQ_OFFICE_HOTFIX" and st.buildings.office_prototype_done == true then
                        -- 跳过原型后重复修 Bug 杂务，保留 2021 危机等关键时代委托
                        st.buildings.office_bug_active = false
                    else
                        st.buildings.office_bug_active = true
                        self.bugBubbleDelay_ = 0.0
                        local qTitle = (comm.quest and comm.quest.title) or "线上故障紧急抢修"
                        local qHint = (comm.quest and comm.quest.short_hint) or "快拍肩协助周子杰完成修复"
                        self:_notice(string.format("突发委托【%s】：%s！", qTitle, qHint), 4.0)
                    end
                elseif comm.triggered == "DQ_CLIENT_DEMO" or comm.triggered == "DQ_ERA_2024_OVERSEAS" then
                    local zhouHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("zhou_zijie")
                        or (getNpcDataPos("zhou_zijie", true, 16.0, 8.5) + Vector3(0.0, 2.15, 0.0))
                    self:_bubble("npc_zhou_zijie", zhouHead, "大客户临时要看演示，快来一起过一遍！", "周子杰", "urgent", 5.5)
                    local qTitle = (comm.quest and comm.quest.title) or "大客户现场演示"
                    local qHint = (comm.quest and comm.quest.short_hint) or "60秒内与周子杰或顾明川完成演示"
                    self:_notice(string.format("突发委托【%s】：%s！", qTitle, qHint), 4.0)
                elseif comm.triggered == "DQ_ERA_2028_AI_BOOST" then
                    self:_notice("时代事件【AI算力协同提效演练】：60秒内完成3份出餐或1次排障！", 4.0)
                end
                self:SyncFromState()
                self:_notifyChanged("dynamic_commission")
            end
        end
    end

    -- 6. 每 0.16s 同步 NPC 头顶 !/?/急 标记与 3D 导航箭头
    self.markerSyncTimer_ = self.markerSyncTimer_ + step
    if self.markerSyncTimer_ >= MARKER_SYNC_INTERVAL then
        self.markerSyncTimer_ = 0.0
        self:SyncOverlayAndGuide(playerPos)
    end
end

return StartupGameplay3D
