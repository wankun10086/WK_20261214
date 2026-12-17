-- ============================================================================
-- scripts/gameplay/StallGameplay3D.lua
-- 3D 实时摆摊全链路玩法控制器（覆盖 MQ_01-MQ_07 + SQ_01-SQ_03 + 帮工自动化）：
--   - MQ_01-MQ_02：南门找老周 -> 踩圈借二手推车蓝图 (+¥300)
--   - MQ_03-MQ_04：老陈路过提醒 -> 补给点买 20 份冷面料(-¥60)端 3D 货箱 -> 踩圈支起 Lv1 摊
--   - MQ_05：公交站刷 3D 顾客排队点单 -> 铁板自动烤制 + [翻面撒酱]暴击(+30%售价) + 钱箱堆高
--   - MQ_06：3D 阵雨 + 苏念撑伞提醒 + 撑临时防雨棚 + 林默 90s 加急 5 份双蛋 + 首夜日结解封(~¥14,800)
--   - MQ_07：Lv2 霓虹防雨棚(-¥4,500) + 雇兼职 3D 学弟帮工(-¥1,200)每 4s 自动出餐持续飘钱 + 随时补货
-- 通过解耦的 ui 回调表驱动 WorldOverlay / MinimalHUD / ContextModal，不直接耦合具体 UI 控件内部
-- ============================================================================

local GameState = require("core.GameState")
local QuestManager = require("core.QuestManager")
local StallService = require("core.StallService")
local EraChoiceService = require("core.EraChoiceService")
local TimeCycleManager = require("core.TimeCycleManager")
local LifeDimensionService = require("core.LifeDimensionService")
local WorldLayout = require("data.world_layout")
local NpcsData = require("data.npcs_m0")

local CUSTOMER_SPAWN_INTERVAL = 3.2
local RAIN_SPAWN_INTERVAL = 5.4
local BASE_SPAWN_BY_LEVEL = {
    [1] = 3.2,
    [2] = 2.6,
    [3] = 2.0,
    [4] = 1.5,
}
local MAX_NORMAL_QUEUE = 4
local CRIT_WINDOW_START = 0.62
local CRIT_WINDOW_END = 0.98
local FLIP_COOLDOWN = 0.40
local FLIP_PRE_CRIT_CAP = 0.58
local FLIP_SPEED_BOOST = 0.35
local DIALOGUE_CAM_DURATION = 2.2
local VISUAL_BUBBLE_DIST_SQ = 28.0 * 28.0
local DYNAMIC_COMM_MIN_INTERVAL = 45.0
local DYNAMIC_COMM_MAX_INTERVAL = 75.0
local LINMO_RESPAWN_DELAY = 1.6
local CUSTOMER_BUBBLE_SYNC_INTERVAL = 0.12
local SUNIAN_PHOTO_HOLD_DURATION = 6.0
local REGRET_IDS = { "REGRET_01", "REGRET_02", "REGRET_03", "REGRET_04", "REGRET_05" }

---@class StallGameplayUIBridge
---@field setMarker? fun(key: string, opts: table)
---@field removeMarker? fun(key: string)
---@field setBubble? fun(key: string, opts: table)
---@field removeBubble? fun(key: string)
---@field spawnFloatText? fun(pos: Vector3|table, text: string, tone?: string, duration?: number, staticHold?: boolean)
---@field showNotice? fun(text: string, duration?: number)
---@field openSupplyPicker? fun(packs: table[], cash: number, weather: string, onPick: fun(packId: string))
---@field openDaySettlement? fun(summary: table, onConfirm?: fun())
---@field openEraChoice? fun(eraKey: string, cfg: table, onChosen?: fun(opt: table))
---@field onStateChanged? fun(reason: string)

---@class StallGameplayContext
---@field state table
---@field street table
---@field atmosphere table
---@field player table
---@field npcs table
---@field vfx table
---@field guide table
---@field interaction table
---@field ui? StallGameplayUIBridge
---@field overlay? table
---@field hud? table
---@field modal? table

---@class StallGameplay3DInstance
---@field state_ table
---@field street_ table
---@field atmosphere_ table
---@field player_ table
---@field npcs_ table
---@field vfx_ table
---@field guide_ table
---@field interaction_ table
---@field ui_ StallGameplayUIBridge
---@field cookElapsed_ number
---@field inCookRing_ boolean
---@field flipCooldown_ number
---@field flipBoostUsed_ boolean
---@field spawnTimer_ number
---@field mq06RainStarted_ boolean
---@field linMoActive_ boolean
---@field linMoRemaining_ integer
---@field linMoCustomerId_ integer|nil
---@field linMoRespawnTimer_ number
---@field dynamicCommTimer_ number
---@field customerBubbleSyncTimer_ number
---@field suNianPhotoResetTimer_ number
---@field laoChenGreeted_ boolean
---@field dialogueCamTimer_ number
---@field outOfStockWarnTimer_ number
---@field activeCustomerBubbleKeys_ table<string, boolean>
local StallGameplay3DInstance = {}
StallGameplay3DInstance.__index = StallGameplay3DInstance

---@class StallGameplay3D
local StallGameplay3D = {}

--- 动态摊位客流刷客间隔公式（综合摊位等级、口碑、熟客、时段、天气、Buff 及线上订单乘数钩子）
---@param state table
---@return number seconds
local function calcSpawnInterval(state)
    if type(state) ~= "table" then
        return CUSTOMER_SPAWN_INTERVAL
    end
    local b = state.buildings or {}
    local stall = state.stall or {}
    local w = state.world or {}
    local db = state.debt_and_buffs or {}

    local lv = math.floor(GameState.Clamp(GameState.SafeNum(b.stall_level, 1), 1, 4))
    local baseInterval = BASE_SPAWN_BY_LEVEL[lv] or CUSTOMER_SPAWN_INTERVAL

    -- 口碑与熟客加成：[0.80, 1.45]
    local rep = GameState.Clamp(GameState.SafeNum(stall.reputation_shop, 50.0), 0.0, 100.0)
    local reg = GameState.Clamp(GameState.SafeNum(stall.regulars, 6.0), 0.0, 100.0)
    local repMult = GameState.Clamp(1.0 + (rep - 50.0) * 0.004 + (reg / 100.0) * 0.25, 0.80, 1.45)

    -- 时段加成：夜市黄金档 (17:30-22:30) 客流提速 20%，上午偏淡
    local hour = GameState.SafeNum(w.hour, 18.0)
    local timeMult = 1.0
    if hour >= 17.5 and hour < 22.5 then
        timeMult = 1.20
    elseif hour < 13.0 then
        timeMult = 0.75
    end

    -- 天气影响：雨天未撑棚减速明显，撑棚或 Lv2+ 恢复正常
    local weatherMult = 1.0
    if w.weather == "rain" then
        if (not b.rain_awning_up) and lv < 2 then
            weatherMult = 0.55
        else
            weatherMult = 0.95
        end
    end

    -- Buff 与未来「林默线上订单」乘数钩子
    local buffMult = 1.0
    if db.buff_demotion_strike == true then
        buffMult = buffMult * 1.20
    end
    if stall.has_viral_buff == true then
        buffMult = buffMult * 1.20
    end
    if type(LifeDimensionService.HasTrait) == "function"
        and LifeDimensionService.HasTrait(state, "night_owl")
        and (hour >= 17.5 or hour < 4.0) then
        buffMult = buffMult * 1.20
    end
    local onlineMult = GameState.Clamp(GameState.SafeNum(stall.online_order_mult, 1.0), 0.50, 3.00)
    local eraTrafficMult = 1.0
    if type(LifeDimensionService.GetEraArchetype) == "function" and (state.start_year or 2015) ~= 2015 then
        local arch = LifeDimensionService.GetEraArchetype(state.year or 2015)
        if type(arch) == "table" and type(arch.traffic_mult) == "number" then
            eraTrafficMult = GameState.Clamp(arch.traffic_mult, 0.80, 1.25)
        end
    end

    local totalMult = math.max(0.35, repMult * timeMult * weatherMult * buffMult * onlineMult * eraTrafficMult)
    return GameState.Clamp(baseInterval / totalMult, 0.85, 6.5)
end

StallGameplay3D.CalcSpawnInterval = calcSpawnInterval

--- 安全触发短震动（桌面/无 SDK 环境兜底）
---@param style? "light"|"medium"|"heavy"
local function safeVibrate(style)
    pcall(function()
        if sdk ~= nil and sdk.VibrateShort ~= nil then
            sdk:VibrateShort(style or "light")
        end
    end)
end

--- 读取地标点世界坐标
---@param pointKey string
---@param fallbackX number
---@param fallbackZ number
---@return Vector3
local function getPointVec3(pointKey, fallbackX, fallbackZ)
    local pt = WorldLayout.GetPoint(pointKey)
    if pt ~= nil then
        return Vector3(pt.x, pt.y or 0.0, pt.z)
    end
    return Vector3(fallbackX, 0.0, fallbackZ)
end

--- 将可选 overlay/hud/modal 包装成统一解耦回调表
---@param ctx StallGameplayContext
---@return StallGameplayUIBridge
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
    ui.openSupplyPicker = raw.openSupplyPicker or (modal and function(packs, cash, weather, onPick)
        modal:ShowSupplyPicker(packs, cash, weather, onPick)
    end)
    ui.openDaySettlement = raw.openDaySettlement or (modal and function(summary, onConfirm)
        modal:ShowDaySettlement(summary, onConfirm)
    end)
    ui.openEraChoice = raw.openEraChoice or (modal and function(eraKey, cfg, onChosen)
        modal:ShowEraChoice(cfg, function(opt)
            if type(onChosen) == "function" then
                onChosen(opt)
            end
        end)
    end)
    ui.onStateChanged = raw.onStateChanged
    return ui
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

--- 确保 state.quests.flags 持久表存在
---@param state table
---@return table<string, any>
local function ensureQuestFlags(state)
    if type(state.quests) ~= "table" then
        state.quests = {}
    end
    if type(state.quests.flags) ~= "table" then
        state.quests.flags = {}
    end
    return state.quests.flags
end

--- 查询 SQ_01 指定垃圾点是否已在持久状态中清理
---@param state table
---@param idx integer
---@return boolean
local function isTrashCleaned(state, idx)
    local flags = state.quests and state.quests.flags
    return type(flags) == "table" and flags["trash_cleaned_" .. tostring(idx)] == true
end

--- 安全检查是否满足老周赊账救济包条件
---@param state table
---@return boolean
local function canUseRescueSupply(state)
    if type(StallService.CanUseRescueSupply) == "function" then
        return StallService.CanUseRescueSupply(state) == true
    end
    return false
end

--- 精确千分位半角金额格式（统一日结简报口径，避免 ¥14,800 与 ¥1.5万 同屏混现）
---@param amount number
---@return string
local function formatExactMoney(amount)
    local n = math.floor(math.abs(tonumber(amount) or 0.0) + 0.5)
    local sign = (tonumber(amount) or 0.0) < -0.5 and "-" or ""
    local s = tostring(n)
    local parts = {}
    while #s > 3 do
        table.insert(parts, 1, string.sub(s, -3))
        s = string.sub(s, 1, -4)
    end
    table.insert(parts, 1, s)
    return sign .. "¥" .. table.concat(parts, ",")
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

--- 创建 3D 实时摆摊控制器
---@param ctx StallGameplayContext
---@return StallGameplay3DInstance
function StallGameplay3D.Create(ctx)
    local self = setmetatable({}, StallGameplay3DInstance)
    self.state_ = ctx.state
    self.street_ = ctx.street
    self.atmosphere_ = ctx.atmosphere
    self.player_ = ctx.player
    self.npcs_ = ctx.npcs
    self.vfx_ = ctx.vfx
    self.guide_ = ctx.guide
    self.interaction_ = ctx.interaction
    self.ui_ = buildUiBridge(ctx)

    self.cookElapsed_ = 0.0
    self.inCookRing_ = false
    self.flipCooldown_ = 0.0
    self.flipBoostUsed_ = false
    self.spawnTimer_ = 1.0
    self.mq06RainStarted_ = false
    self.linMoActive_ = false
    self.linMoRemaining_ = 0
    self.linMoCustomerId_ = nil
    self.linMoRespawnTimer_ = 0.0
    self.dynamicCommTimer_ = DYNAMIC_COMM_MIN_INTERVAL + 10.0
    self.customerBubbleSyncTimer_ = CUSTOMER_BUBBLE_SYNC_INTERVAL
    self.suNianPhotoResetTimer_ = 0.0
    self.laoChenGreeted_ = false
    self.dialogueCamTimer_ = 0.0
    self.outOfStockWarnTimer_ = 0.0
    self.activeCustomerBubbleKeys_ = {}

    self:_registerRings()
    self:_registerPoints()
    self:SyncFromState()
    return self
end

--- 更新 UI 回调桥（用于 main.lua 分步装配场景与 HUD 后再绑定）
---@param uiBridge StallGameplayUIBridge
function StallGameplay3DInstance:SetUIBridge(uiBridge)
    self.ui_ = uiBridge or {}
end

--- 内部安全通知封装
function StallGameplay3DInstance:_bubble(key, pos, text, tag, tone, duration, progress)
    if self.ui_.setBubble ~= nil and pos ~= nil then
        self.ui_.setBubble(key, {
            pos = pos,
            text = text,
            tag = tag,
            tone = tone,
            duration = duration,
            progress = progress,
            yOffset = 0.0,
        })
    end
end

function StallGameplay3DInstance:_removeBubble(key)
    if self.ui_.removeBubble ~= nil then
        self.ui_.removeBubble(key)
    end
end

function StallGameplay3DInstance:_floatText(pos, text, tone, duration)
    if self.ui_.spawnFloatText ~= nil and pos ~= nil then
        self.ui_.spawnFloatText(pos, text, tone or "gold", duration or 1.0, false)
    end
end

function StallGameplay3DInstance:_notice(text, duration)
    if self.ui_.showNotice ~= nil then
        self.ui_.showNotice(text, duration or 3.2)
    end
end

function StallGameplay3DInstance:_notifyChanged(reason)
    if self.ui_.onStateChanged ~= nil then
        self.ui_.onStateChanged(reason or "stall")
    end
end

--- 切入短暂对话特写视角
---@param lookX number
---@param lookZ number
function StallGameplay3DInstance:_enterBriefDialogue(lookX, lookZ)
    if self.player_ ~= nil then
        self.player_:LookAtPoint(lookX, lookZ)
        if self.player_:GetCameraMode() ~= "era_flyover" then
            self.player_:SetCameraMode("dialogue")
            self.dialogueCamTimer_ = DIALOGUE_CAM_DURATION
        end
    end
end

--- 注册地面发光圈（QuestVisualGuide）
function StallGameplay3DInstance:_registerRings()
    if self.guide_ == nil then
        return
    end
    self.guide_:RegisterRing("ring_laozhou_cart", getPointVec3("laozhou_cart", -14.0, -18.0), 1.9, "gold", false)
    self.guide_:RegisterRing("ring_supply", getPointVec3("supply_point", -24.5, -6.0), 2.0, "green", false)
    self.guide_:RegisterRing("ring_stall_lv1", getPointVec3("stall_build_pad", -19.5, 3.0), 1.9, "gold", true)
    self.guide_:RegisterRing("ring_cook", getPointVec3("stall_cook_ring", -17.8, 3.0), 1.5, "green", false)
    self.guide_:RegisterRing("ring_rain_awning", getPointVec3("stall_rain_awning", -19.5, 5.2), 1.45, "urgent", false)
    self.guide_:RegisterRing("ring_stall_lv2", getPointVec3("stall_upgrade_pad", -19.5, 0.2), 1.55, "gold", false)
    self.guide_:RegisterRing("ring_stall_lv3", getPointVec3("stall_upgrade_pad", -19.5, 0.2), 1.65, "gold", false)
    -- Lv3 露天餐座碰撞盒占据 [-20.7..-17.8, -1.3..+1.1]，Lv4 升级圈安全外移至东侧人行道 (-16.6, 0.2)
    self.guide_:RegisterRing("ring_stall_lv4", Vector3(-16.6, 0.0, 0.2), 1.75, "gold", false)
    self.guide_:RegisterRing("ring_stall_helper", getPointVec3("stall_helper_pad", -17.2, 0.2), 1.45, "green", false)
    self.guide_:RegisterRing("ring_sq03_arch", getPointVec3("south_gate_arch", 0.0, -26.0), 2.2, "cyan", false)
end

--- 注册全部摆摊 & 夜市 NPC 交互点
function StallGameplay3DInstance:_registerPoints()
    local inter = self.interaction_
    if inter == nil then
        return
    end

    -- 1. 老周 (MQ_01 + 资金兜底赊账救济)
    inter:RegisterPoint({
        id = "npc:lao_zhou",
        interactId = "npc:lao_zhou",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("lao_zhou")
            if n ~= nil then
                return n.position
            end
            local moved = QuestManager.IsCompleted(self.state_, "MQ_02")
            return getNpcDataPos("lao_zhou", moved, moved and -10.4 or -12.5, moved and 14.0 or -18.0)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 22,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_01") then
                return "与老周交谈"
            elseif (not QuestManager.IsActive(self.state_, "MQ_02")) and canUseRescueSupply(self.state_) then
                return "向老周赊救济料"
            end
            return "和老周打招呼"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_01") then
                return "领取二手推车线索"
            elseif (not QuestManager.IsActive(self.state_, "MQ_02")) and canUseRescueSupply(self.state_) then
                return "免费 +10份冷面料 · ¥0"
            end
            return "夜市老江湖"
        end,
        landmarkName = "老周",
        landmarkDesc = "南门广场老前辈，借给你起步小推车。",
        onTrigger = function()
            self:_onTalkLaoZhou()
        end,
    })

    -- 2. 老周二手推车 (MQ_02)
    inter:RegisterPoint({
        id = "prop_laozhou_cart",
        interactId = "prop_laozhou_cart",
        pos = getPointVec3("laozhou_cart", -14.0, -18.0),
        radius = 2.3,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_laozhou_cart",
        priority = 30,
        actionKind = "interact",
        label = "借走二手推车",
        subLabel = "踩圈1秒领蓝图与¥300",
        enabled = false,
        onTrigger = function()
            self:_onBorrowCart()
        end,
    })

    -- 3. B 区西南食材补给点 (MQ_03 + 随时补货 + SQ_02 花椒 + 老周赊账救济包)
    inter:RegisterPoint({
        id = "LM_B2_supply",
        interactId = "LM_B2_supply",
        pos = getPointVec3("supply_point", -24.5, -6.0),
        radius = 2.5,
        mode = "prompt",
        ringId = "ring_supply",
        priority = 26,
        actionKind = "supply",
        getLabel = function()
            if canUseRescueSupply(self.state_) then
                return "领老周赊账救济包"
            elseif QuestManager.IsActive(self.state_, "MQ_03") then
                return "采买20份冷面料"
            end
            return "补给冷面食材"
        end,
        getSubLabel = function()
            if canUseRescueSupply(self.state_) then
                return "免费 +10份冷面料 · ¥0"
            end
            return string.format("当前库存 %d 份 · 20份¥60起", math.floor(self.state_.buildings.stall_stock or 0))
        end,
        landmarkName = "食材补给点",
        landmarkDesc = "20/40/60份三档采买，端箱回摊卸货。",
        onTrigger = function()
            self:_onInteractSupply()
        end,
    })

    -- 4. 踩圈支起 Lv1 烤冷面摊 (MQ_04)
    inter:RegisterPoint({
        id = "stall_pad_lv1",
        interactId = "stall_pad_lv1",
        pos = getPointVec3("stall_build_pad", -19.5, 3.0),
        radius = 2.2,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_stall_lv1",
        priority = 32,
        actionKind = "build",
        label = "支起烤冷面摊",
        subLabel = "踩圈1秒或点击原地出摊",
        enabled = false,
        onTrigger = function()
            self:_onBuildLv1Stall()
        end,
    })

    -- 5. 铁板烹饪互动圈 (MQ_05 / MQ_06 / 日常摆摊)
    inter:RegisterPoint({
        id = "stall_grill_01",
        interactId = "stall_grill_01",
        pos = getPointVec3("stall_cook_ring", -17.8, 3.0),
        radius = 1.95,
        mode = "auto_cook",
        triggerCooldown = FLIP_COOLDOWN,
        goldenMin = CRIT_WINDOW_START,
        goldenMax = CRIT_WINDOW_END,
        ringId = "ring_cook",
        priority = 28,
        actionKind = "cook",
        label = "翻面撒酱",
        subLabel = "站圈自动烤 · 金区暴击+30%",
        enabled = false,
        onAutoTick = function(dt)
            return self:_onCookAutoTick(dt)
        end,
        onTrigger = function()
            self:TriggerFlipCrit()
        end,
        onLeave = function()
            self:_onLeaveCookRing()
        end,
    })

    -- 6. 临时防雨棚开关点 (MQ_06)
    inter:RegisterPoint({
        id = "stall_rain_switch",
        interactId = "stall_rain_switch",
        pos = getPointVec3("stall_rain_awning", -19.5, 5.2),
        radius = 1.8,
        mode = "auto_hold",
        holdDuration = 0.85,
        ringId = "ring_rain_awning",
        priority = 36,
        actionKind = "build",
        label = "撑起防雨棚",
        subLabel = "阵雨救急 · 保住铁板与收款码",
        enabled = false,
        onTrigger = function()
            self:ToggleRainAwningNow(true)
        end,
    })

    -- 7. Lv2 霓虹防雨棚升级圈 (MQ_07)
    inter:RegisterPoint({
        id = "stall_pad_lv2",
        interactId = "stall_pad_lv2",
        pos = getPointVec3("stall_upgrade_pad", -19.5, 0.2),
        radius = 1.85,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_stall_lv2",
        priority = 31,
        actionKind = "upgrade",
        label = "升Lv2霓虹棚",
        getSubLabel = function()
            local ok, _, cost = StallService.CanUpgradeStall(self.state_, 2)
            if ok then
                return string.format("花费 %s · 永久防雨与霓虹灯牌", GameState.FormatMoney(cost))
            end
            local need = math.max(0.0, cost - (self.state_.resources.cash or 0.0))
            return string.format("需 %s（还差 %s）", GameState.FormatMoney(cost), GameState.FormatMoney(need))
        end,
        canAutoTrigger = function()
            local ok = StallService.CanUpgradeStall(self.state_, 2)
            return ok
        end,
        enabled = false,
        onTrigger = function()
            self:UpgradeStallNow(2)
        end,
    })

    -- 7b. Lv3 夜市网红大排档升级圈（MQ_09 完结且资金或阶段就绪后解锁）
    inter:RegisterPoint({
        id = "stall_pad_lv3",
        interactId = "stall_pad_lv3",
        pos = getPointVec3("stall_upgrade_pad", -19.5, 0.2),
        radius = 1.9,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_stall_lv3",
        priority = 31,
        actionKind = "upgrade",
        label = "升Lv3网红大排档",
        getSubLabel = function()
            local ok, _, cost = StallService.CanUpgradeStall(self.state_, 3)
            if ok then
                return string.format("花费 %s · 露天餐座 + 芝士招牌 + 2.5s出餐", GameState.FormatMoney(cost))
            end
            local need = math.max(0.0, cost - (self.state_.resources.cash or 0.0))
            return string.format("需 %s（还差 %s）", GameState.FormatMoney(cost), GameState.FormatMoney(need))
        end,
        canAutoTrigger = function()
            if not QuestManager.IsCompleted(self.state_, "MQ_09") then
                return false
            end
            local ok = StallService.CanUpgradeStall(self.state_, 3)
            return ok
        end,
        enabled = false,
        onTrigger = function()
            self:UpgradeStallNow(3)
        end,
    })

    -- 7c. Lv4 临街玻璃门实体小店升级圈（位于 Lv3 露天餐座东侧空地，绝不被 Lv3 Patio 碰撞盒阻挡）
    inter:RegisterPoint({
        id = "stall_pad_lv4",
        interactId = "stall_pad_lv4",
        pos = Vector3(-16.6, 0.0, 0.2),
        radius = 1.9,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_stall_lv4",
        priority = 32,
        actionKind = "upgrade",
        label = "升Lv4实体旗舰店",
        getSubLabel = function()
            local ok, _, cost = StallService.CanUpgradeStall(self.state_, 4)
            if ok then
                return string.format("花费 %s · 临街玻璃门实体店 + 堂食被动营收", GameState.FormatMoney(cost))
            end
            local need = math.max(0.0, cost - (self.state_.resources.cash or 0.0))
            return string.format("需 %s（还差 %s）", GameState.FormatMoney(cost), GameState.FormatMoney(need))
        end,
        canAutoTrigger = function()
            local ok = StallService.CanUpgradeStall(self.state_, 4)
            return ok
        end,
        enabled = false,
        onTrigger = function()
            self:UpgradeStallNow(4)
        end,
    })

    -- 8. 兼职 3D 学弟帮工招募圈 (MQ_07)
    inter:RegisterPoint({
        id = "stall_hire_helper",
        interactId = "stall_hire_helper",
        pos = getPointVec3("stall_helper_pad", -17.2, 0.2),
        radius = 1.75,
        mode = "auto_hold",
        holdDuration = 1.0,
        ringId = "ring_stall_helper",
        priority = 30,
        actionKind = "build",
        label = "雇兼职3D帮工",
        getSubLabel = function()
            local ok, _, cost = StallService.CanHireParttimeHelper(self.state_)
            if ok then
                return string.format("花费 %s · 每4秒自动烤冷面", GameState.FormatMoney(cost))
            end
            if self.state_.buildings.stall_level < 2 then
                return "请先升级至 Lv2 霓虹防雨棚"
            end
            local need = math.max(0.0, cost - (self.state_.resources.cash or 0.0))
            return string.format("需 %s（还差 %s）", GameState.FormatMoney(cost), GameState.FormatMoney(need))
        end,
        canAutoTrigger = function()
            local ok = StallService.CanHireParttimeHelper(self.state_)
            return ok
        end,
        enabled = false,
        onTrigger = function()
            self:HireHelperNow()
        end,
    })

    -- 9. 夜市周边 NPC：老陈 (SQ_01，巡逻半径放宽至 3.2m)、梅姐 (SQ_02)、苏念 (MQ_06/SQ_03)
    inter:RegisterPoint({
        id = "npc:lao_chen",
        interactId = "npc:lao_chen",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("lao_chen")
            return n and n.position or getNpcDataPos("lao_chen", false, -9.4, -7.0)
        end,
        radius = 3.2,
        mode = "prompt",
        priority = 18,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_03_01") then
                return "2020 社区保供对接"
            end
            return "与老陈交谈"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_03_01") then
                return "韧性大考 3 选 1 抉择"
            end
            local st = QuestManager.GetState(self.state_, "SQ_01")
            if st == "AVAILABLE" then
                return "接取支线：合规小红旗"
            elseif st == "ACTIVE" then
                return "正在清理摊位周边纸袋"
            end
            return "夜市网格管理员"
        end,
        onTrigger = function()
            self:_onTalkLaoChen()
        end,
    })

    inter:RegisterPoint({
        id = "npc:mei_jie",
        interactId = "npc:mei_jie",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("mei_jie")
            return n and n.position or getNpcDataPos("mei_jie", false, -17.6, 10.5)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 18,
        actionKind = "talk",
        label = "找梅姐聊聊",
        getSubLabel = function()
            local st = QuestManager.GetState(self.state_, "SQ_02")
            if st == "AVAILABLE" then
                return "接取支线：秘制辣椒油"
            elseif st == "ACTIVE" then
                local prog = QuestManager.GetProgress(self.state_, "SQ_02")
                if prog ~= nil and type(prog.sub_objectives) == "table" and prog.sub_objectives[1] ~= nil and prog.sub_objectives[1].done then
                    return "交付花椒解锁秘制双蛋款"
                end
                return "去补给点帮梅姐捎袋花椒"
            end
            return "隔壁十年铁板老摊主"
        end,
        onTrigger = function()
            self:_onTalkMeiJie()
        end,
    })

    inter:RegisterPoint({
        id = "npc:su_nian",
        interactId = "npc:su_nian",
        getPos = function()
            local n = self.npcs_ and self.npcs_:GetNpcNode("su_nian")
            return n and n.position or getNpcDataPos("su_nian", false, -7.5, -12.5)
        end,
        radius = 2.6,
        mode = "prompt",
        priority = 19,
        actionKind = "talk",
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_05_01") then
                return "与苏念重温十五载"
            end
            return "与苏念聊聊"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_05_01") then
                return "十五载平行回信抉择"
            elseif QuestManager.IsActive(self.state_, "MQ_06") and not self.state_.buildings.rain_awning_up then
                return "快去撑起摊位防雨棚！"
            elseif QuestManager.GetState(self.state_, "SQ_03") == "AVAILABLE" then
                return "接取支线：毕业拱门留念照"
            end
            return "同窗好友"
        end,
        onTrigger = function()
            self:_onTalkSuNian()
        end,
    })

    -- 10. SQ_03 南门拱门合影点
    inter:RegisterPoint({
        id = "LM_A1_photo",
        interactId = "LM_A1_photo",
        pos = Vector3(0.0, 0.0, -26.0),
        radius = 2.6,
        mode = "auto_hold",
        holdDuration = 0.8,
        ringId = "ring_sq03_arch",
        priority = 24,
        actionKind = "interact",
        label = "毕业拱门合影",
        subLabel = "与苏念定格2015青春留念",
        enabled = false,
        onTrigger = function()
            self:_onCompleteSq03Photo()
        end,
    })

    -- 11. SQ_01 夜市 3 处纸袋清理点
    for i, tp in ipairs(WorldLayout.TRASH_SPOTS_SQ01) do
        local idx = i
        local tid = tp.id or ("trash_sq01_" .. tostring(idx))
        inter:RegisterPoint({
            id = tid,
            interactId = tid,
            pos = Vector3(tp.x, 0.0, tp.z),
            radius = 1.9,
            mode = "prompt",
            priority = 25,
            actionKind = "interact",
            label = "清理纸袋",
            subLabel = "老陈合规示范支线",
            enabled = false,
            onTrigger = function()
                self:_onCleanTrashSpot(idx, tid, Vector3(tp.x, 0.8, tp.z))
            end,
        })
    end
end

--- 同步全部摊位交互点、地面光圈、3D 道具与任务事件态（启动/读档/预设切换后调用）
function StallGameplay3DInstance:SyncFromState()
    local st = self.state_
    -- 幂等兜底同步已有进度，彻底杜绝旧存档或异常路径软锁
    if type(QuestManager.SyncExistingProgress) == "function" then
        local syncOut = QuestManager.SyncExistingProgress(st)
        if type(syncOut) == "table" and syncOut.changed then
            self:_handleQuestNotifyResults(syncOut)
        end
    end

    local b = st.buildings
    local inter = self.interaction_
    local guide = self.guide_

    local mq02Active = QuestManager.IsActive(st, "MQ_02")
    local mq03Active = QuestManager.IsActive(st, "MQ_03")
    local mq03Done = QuestManager.IsCompleted(st, "MQ_03")
    local mq04Active = QuestManager.IsActive(st, "MQ_04")
    local mq06Active = QuestManager.IsActive(st, "MQ_06")
    local mq06Done = QuestManager.IsCompleted(st, "MQ_06")
    local mq07Active = QuestManager.IsActive(st, "MQ_07")
    local sq01Active = QuestManager.IsActive(st, "SQ_01")
    local sq03Active = QuestManager.IsActive(st, "SQ_03")

    -- 严守任务阶段门禁：防止 MQ_03 提前建 Lv1 或 MQ_06 提前升 Lv2 导致永久软锁
    local stallBuilt = (b.stall_level or 0) >= 1
    local dqRainActive = QuestManager.IsActive(st, "DQ_RAIN_AWNING")
    local canBuildLv1 = (not stallBuilt) and (mq04Active or mq03Done)
    local needRainAwning = (dqRainActive and stallBuilt and (not b.rain_awning_up))
        or ((mq06Active or st.world.weather == "rain") and stallBuilt and (b.stall_level == 1) and (not b.rain_awning_up))
    local canShowLv2Pad = stallBuilt and (b.stall_level == 1) and (mq07Active or mq06Done)
    local canShowLv3Pad = stallBuilt and (b.stall_level == 2) and (b.has_parttime_helper == true)
        and QuestManager.IsCompleted(st, "MQ_07") and QuestManager.IsCompleted(st, "MQ_09")
    local canShowLv4Pad = stallBuilt and (b.stall_level == 3)
    local helperCount = math.floor(GameState.SafeNum(b.helper_count, b.has_parttime_helper and 1 or 0))
    local maxHelpers = StallService.GetMaxHelpers(st)
    local canShowHelperPad = (b.stall_level >= 2) and (helperCount < maxHelpers) and (mq07Active or mq06Done)
    local canUseSupply = QuestManager.IsCompleted(st, "MQ_02") or mq03Active or stallBuilt or canUseRescueSupply(st)

    if inter ~= nil then
        inter:SetPointEnabled("prop_laozhou_cart", mq02Active)
        inter:SetPointEnabled("LM_B2_supply", canUseSupply)
        inter:SetPointEnabled("stall_pad_lv1", canBuildLv1)
        inter:SetPointEnabled("stall_grill_01", stallBuilt)
        inter:SetPointEnabled("stall_rain_switch", needRainAwning)
        inter:SetPointEnabled("stall_pad_lv2", canShowLv2Pad)
        inter:SetPointEnabled("stall_pad_lv3", canShowLv3Pad)
        inter:SetPointEnabled("stall_pad_lv4", canShowLv4Pad)
        inter:SetPointEnabled("stall_hire_helper", canShowHelperPad)
        inter:SetPointEnabled("LM_A1_photo", sq03Active)
    end

    if guide ~= nil then
        guide:SetRingVisible("ring_laozhou_cart", mq02Active)
        guide:SetRingVisible("ring_supply", mq03Active or (stallBuilt and (b.stall_stock or 0) <= 2) or canUseRescueSupply(st))
        guide:SetRingVisible("ring_stall_lv1", canBuildLv1)
        guide:SetRingVisible("ring_cook", stallBuilt)
        guide:SetRingVisible("ring_rain_awning", needRainAwning)
        guide:SetRingVisible("ring_stall_lv2", canShowLv2Pad)
        guide:SetRingVisible("ring_stall_lv3", canShowLv3Pad)
        guide:SetRingVisible("ring_stall_lv4", canShowLv4Pad)
        guide:SetRingVisible("ring_stall_helper", canShowHelperPad)
        guide:SetRingVisible("ring_sq03_arch", sq03Active)
    end

    if self.street_ ~= nil then
        self.street_:SetStallLevel(b.stall_level or 0)
        self.street_:SetLaoZhouCartVisible(not stallBuilt and not GameState.HasUnlockedProp(st, "Prop_Stall_BuildPad_Lv1"))
        self.street_:SetRainAwning(b.rain_awning_up == true)
        self.street_:SetCashboxVisual(b.stall_cashbox or 0.0)
        for i = 1, #WorldLayout.TRASH_SPOTS_SQ01 do
            local showTrash = sq01Active and (not isTrashCleaned(st, i))
            self.street_:SetTrashSpotVisible(i, showTrash)
            if inter ~= nil then
                local tid = WorldLayout.TRASH_SPOTS_SQ01[i].id or ("trash_sq01_" .. tostring(i))
                inter:SetPointEnabled(tid, showTrash)
            end
        end
        syncHonorProps(self.street_, st)
    end

    if self.player_ ~= nil then
        self.player_:SetCarryingBox(st.world.carrying_box == true)
    end

    if self.npcs_ ~= nil then
        local laozhouMoved = QuestManager.IsCompleted(st, "MQ_02")
        self.npcs_:SetLaoZhouAtTeaCorner(laozhouMoved)
        self.npcs_:SetParttimeHelperActive(b.has_parttime_helper == true and b.stall_level >= 2)
    end

    if self.vfx_ ~= nil and self.street_ ~= nil then
        self.vfx_:AttachPlayerGrillSmoke(self.street_:GetGrillWorldPos())
        self.vfx_:SetGrillSmokeActive(stallBuilt)
        self.vfx_:AttachMeiJieSmoke(self.street_:GetMeiJieGrillWorldPos())
    end

    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetStallBoost(b.stall_level or 0)
    end

    -- 若读档/预设正好在 MQ_06，确保暴雨与苏念/林默演出启动；不在 MQ_06 则复位标记
    if mq06Active then
        if not self.mq06RainStarted_ then
            self:_startMq06RainCrisis()
        end
    else
        self.mq06RainStarted_ = false
    end

    -- 立即标记顾客气泡下帧刷新，确保切档/出餐状态零滞后
    self.customerBubbleSyncTimer_ = CUSTOMER_BUBBLE_SYNC_INTERVAL
end

--- MQ_01：与老周对话（含资金破产时老周免费赊账救济）
function StallGameplay3DInstance:_onTalkLaoZhou()
    local st = self.state_
    local moved = QuestManager.IsCompleted(st, "MQ_02")
    local fallbackBase = getNpcDataPos("lao_zhou", moved, moved and -10.4 or -12.5, moved and 14.0 or -18.0)
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("lao_zhou")) or (fallbackBase + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    if QuestManager.IsActive(st, "MQ_01") then
        local out = QuestManager.Notify(st, "talk", "lao_zhou", 1)
        self:_bubble("npc_lao_zhou", headPos, getNpcBubble("lao_zhou", "greeting", "毕业啦？过来看看这辆车！"), "老周", "amber", 4.5)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("主线推进：去旁边借走老周的二手铁皮推车！", 3.2)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("talk_laozhou")
    elseif QuestManager.IsActive(st, "MQ_02") then
        self:_bubble("npc_lao_zhou", headPos, "推车就在旁边，踩圈拿走干吧！", "老周", "amber", 3.5)
    elseif canUseRescueSupply(st) then
        local ok = self:ClaimRescueSupplyNow(headPos)
        if ok then
            self:_bubble("npc_lao_zhou", headPos, "手头紧啦？先赊你10份冷面料，赚了再说！", "老周", "green", 4.6)
        end
    else
        self:_bubble("npc_lao_zhou", headPos, getNpcBubble("lao_zhou", "turnin", "摆摊不丢人，先干起来再说。"), "老周", "amber", 3.5)
    end
end

--- MQ_02：借走二手推车（+¥300，解锁夜市摊位建造点）
function StallGameplay3DInstance:_onBorrowCart()
    local st = self.state_
    if not QuestManager.IsActive(st, "MQ_02") then
        return
    end
    local cartPos = getPointVec3("laozhou_cart", -14.0, -18.0)
    local out = QuestManager.Notify(st, "interact_prop", "prop_laozhou_cart", 1)
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(cartPos + Vector3(0.0, 0.8, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")
    self:_floatText(cartPos + Vector3(0.0, 1.4, 0.0), "+¥300 启动零钱", "gold", 1.2)
    local lzHead = self.npcs_ and self.npcs_:GetNpcHeadWorldPos("lao_zhou") or (cartPos + Vector3(1.2, 2.15, 0.0))
    self:_bubble("npc_lao_zhou", lzHead, getNpcBubble("lao_zhou", "quest", "推车借你，今晚赚了再还我。"), "老周", "amber", 4.0)
    self:_notice("已领推车蓝图与 ¥300！前往西北夜市补给点进货。", 3.5)
    self:_handleQuestNotifyResults(out)
    self:SyncFromState()
    self:_notifyChanged("borrow_cart")
end

--- 补给点互动（MQ_03 首采 / 日常随时补货 / SQ_02 捎花椒 / 低现金老周赊账救济包）
function StallGameplay3DInstance:_onInteractSupply()
    local st = self.state_
    local supplyPos = getPointVec3("supply_point", -24.5, -6.0)

    -- 若接了梅姐支线 SQ_02，顺手拿一袋花椒并正确派发任务回调（顺序子目标，绝不跳过交付）
    if QuestManager.IsActive(st, "SQ_02") then
        local pOut = QuestManager.Notify(st, "interact_prop", "LM_B2_pepper", 1)
        if #pOut.progressed > 0 then
            self:_floatText(supplyPos + Vector3(0.0, 1.5, 0.0), "+梅姐花椒一袋", "green", 1.1)
            self:_handleQuestNotifyResults(pOut)
            if QuestManager.IsActive(st, "SQ_02") then
                self:_notice("已帮梅姐捎好花椒，快送回隔壁炒粉摊交给梅姐！", 3.2)
            end
            self:SyncFromState()
            self:_notifyChanged("sq02_pepper")
        end
    end

    local canRescue = canUseRescueSupply(st)
    local packs = StallService.GetSupplyPacks(st)
    if self.ui_.openSupplyPicker ~= nil then
        self.ui_.openSupplyPicker(packs, st.resources.cash or 0.0, st.world.weather or "clear", function(packId)
            if packId == "pack_rescue" or packId == "rescue" then
                self:ClaimRescueSupplyNow(supplyPos)
            else
                self:PurchaseSupply(packId)
            end
        end)
    else
        if canRescue then
            self:ClaimRescueSupplyNow(supplyPos)
        else
            self:PurchaseSupply("pack_light")
        end
    end
end

--- 检查 SQ_2020_SUPPLY_DISPATCH 第 1 步（备齐团购食材）是否仍待推进
---@param st table
---@return boolean
local function isSq2020Step1Pending(st)
    if not QuestManager.IsActive(st, "SQ_2020_SUPPLY_DISPATCH") then
        return false
    end
    local prog = QuestManager.GetProgress(st, "SQ_2020_SUPPLY_DISPATCH")
    local sub1 = prog and type(prog.sub_objectives) == "table" and prog.sub_objectives[1] or nil
    if sub1 == nil then
        return false
    end
    return (tonumber(sub1.current) or 0) < (tonumber(sub1.target) or 1)
end

--- 领取老周赊账救济包（+10 份冷面料 ¥0，彻底杜绝经济死锁）
---@param anchorPos? Vector3
---@return boolean ok, string msg
function StallGameplay3DInstance:ClaimRescueSupplyNow(anchorPos)
    local st = self.state_
    if type(StallService.ClaimRescueSupply) ~= "function" then
        return false, "当前不支持赊账救济包。"
    end
    local ok, msg, detail = StallService.ClaimRescueSupply(st)
    if not ok then
        self:_notice(msg or "暂不满足老周赊账救济条件。", 2.8)
        return false, msg or "无法领取救济料"
    end

    local pos = anchorPos or (self.player_ and self.player_:GetPosition()) or getPointVec3("supply_point", -24.5, -6.0)
    if self.player_ ~= nil then
        self.player_:SetCarryingBox(true)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayUiClick()
    end
    safeVibrate("light")

    local qty = math.floor(tonumber(detail and detail.qty) or 10)
    self:_floatText(pos + Vector3(0.0, 1.9, 0.0), string.format("老周赊账 +%d份 ¥0", qty), "green", 1.3)

    local wasMq03 = QuestManager.IsActive(st, "MQ_03")
    local sq2020WasPending = isSq2020Step1Pending(st)
    local out = QuestManager.Notify(st, "interact_prop", "LM_B2_supply", 1)
    self:_handleQuestNotifyResults(out)
    local sq2020Step1Advanced = sq2020WasPending and (not isSq2020Step1Pending(st))

    if wasMq03 and QuestManager.IsCompleted(st, "MQ_03") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("老周赊了 10 份救济冷面料！快端回夜市建造圈支摊翻身！", 3.6)
    elseif sq2020Step1Advanced then
        self:_notice("保供食材已备齐，回夜市出餐 5 份社区保供单！", 3.6)
    elseif not (type(out) == "table" and type(out.completed) == "table" and #out.completed > 0) then
        self:_notice(msg or "已领取老周赊账救济包（+10 份冷面料 ¥0），快回摊出餐！", 3.2)
    end

    self:SyncFromState()
    self:_notifyChanged("rescue_supply")
    return true, msg or "领取救济包成功"
end

--- 执行指定档位采购冷面料（补给点或摊位菜单随时可调）
---@param packId? string 默认 "pack_light"
---@return boolean ok, string msg
function StallGameplay3DInstance:PurchaseSupply(packId)
    if packId == "pack_rescue" or packId == "rescue" then
        return self:ClaimRescueSupplyNow()
    end
    local st = self.state_
    local ok, msg, detail = StallService.BuySupply(st, packId or "pack_light")
    if not ok then
        if canUseRescueSupply(st) then
            self:_notice("资金不足！可领取免费【老周赊账救济包】或找老周赊 10 份料！", 3.2)
        else
            self:_notice(msg, 2.8)
        end
        return false, msg
    end

    -- 出身/特质进货折扣（城郊老铺家庭 -15% / 抠门账房 -12% / 烟火县城 -8%，默认 2015 为 0 不影响基线）
    if detail ~= nil and (tonumber(detail.cost) or 0.0) > 0.0 and type(LifeDimensionService.GetOriginModifier) == "function" then
        local originDisc = GameState.Clamp(LifeDimensionService.GetOriginModifier(st, "stock_discount", 0.0), 0.0, 0.35)
        if originDisc > 0.001 then
            local rebate = math.floor(detail.cost * originDisc + 0.5)
            if rebate > 0 then
                st.resources.cash = st.resources.cash + rebate
                st.buildings.stall_today_cost = math.max(0.0, GameState.SafeNum(st.buildings.stall_today_cost, 0.0) - rebate)
                detail.cost = math.max(1.0, detail.cost - rebate)
                msg = string.format("已采购 %d 份冷面料（-%s，特质/老铺省下 %s），端回摊位卸货！",
                    math.floor(detail.qty), GameState.FormatMoney(detail.cost), GameState.FormatMoney(rebate))
            end
        end
    end

    local pos = (self.player_ and self.player_:GetPosition()) or getPointVec3("supply_point", -24.5, -6.0)
    if self.player_ ~= nil then
        -- 未支摊前手端 3D 货箱走到摊位；已支摊后若在补给点也端箱走回摊位增强代入感
        self.player_:SetCarryingBox(true)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayUiClick()
    end
    safeVibrate("light")

    if detail ~= nil then
        self:_floatText(pos + Vector3(0.0, 1.9, 0.0), "-" .. GameState.FormatMoney(detail.cost), "cost", 1.0)
        self:_floatText(pos + Vector3(0.0, 2.35, 0.0), string.format("+%d份冷面料", math.floor(detail.qty)), "green", 1.1)
    end

    local wasMq03 = QuestManager.IsActive(st, "MQ_03")
    local sq2020WasPending = isSq2020Step1Pending(st)
    local out = QuestManager.Notify(st, "interact_prop", "LM_B2_supply", 1)
    self:_handleQuestNotifyResults(out)
    local sq2020Step1Advanced = sq2020WasPending and (not isSq2020Step1Pending(st))

    if wasMq03 and QuestManager.IsCompleted(st, "MQ_03") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("端着货箱走到夜市发光建造圈，踩圈支起烤冷面摊！", 3.5)
    elseif sq2020Step1Advanced then
        self:_notice("保供食材已备齐，回夜市出餐 5 份社区保供单！", 3.6)
    elseif not (type(out) == "table" and type(out.completed) == "table" and #out.completed > 0) then
        self:_notice(msg, 2.6)
    end

    self:SyncFromState()
    self:_notifyChanged("buy_supply")
    return true, msg
end

--- MQ_04：踩圈支起 Lv1 烤冷面摊（对外公开接口，供抽屉与建造圈共用）
---@return boolean ok, string msg
function StallGameplay3DInstance:BuildLv1StallNow()
    return self:_onBuildLv1Stall()
end

--- MQ_04：踩圈支起 Lv1 烤冷面摊（严格要求 MQ_04 已激活或 MQ_03 已完成）
---@return boolean ok, string msg
function StallGameplay3DInstance:_onBuildLv1Stall()
    local st = self.state_
    if (not QuestManager.IsActive(st, "MQ_04")) and (not QuestManager.IsCompleted(st, "MQ_03")) then
        local blockMsg = "请先去西南补给点采购 20 份冷面料，再回来踩圈支摊！"
        self:_notice(blockMsg, 2.8)
        return false, blockMsg
    end
    local ok, msg = StallService.BuildLv1Cart(st)
    if not ok then
        self:_notice(msg, 2.5)
        return false, msg
    end

    local stallPos = getPointVec3("stall_build_pad", -19.5, 3.0)
    if self.player_ ~= nil then
        self.player_:SetCarryingBox(false)
        self.player_:SetCameraMode("stall_work")
    end
    if self.street_ ~= nil then
        self.street_:SetStallLevel(1)
        self.street_:SetCashboxVisual(st.buildings.stall_cashbox or 0.0)
    end
    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetStallBoost(1)
    end
    if self.vfx_ ~= nil then
        local grillPos = self.street_ and self.street_:GetGrillWorldPos() or (stallPos + Vector3(0.0, 1.3, 0.0))
        self.vfx_:AttachPlayerGrillSmoke(grillPos)
        self.vfx_:SetGrillSmokeActive(true)
        self.vfx_:PlayBuildUpgrade(stallPos + Vector3(0.0, 0.9, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")

    self:_floatText(stallPos + Vector3(0.0, 2.1, 0.0), "Lv1 烤冷面摊开张!", "gold", 1.3)

    -- 隔壁梅姐头顶弹出 <=20 字教学气泡
    local meijieFallback = getNpcDataPos("mei_jie", false, -17.6, 10.5) + Vector3(0.0, 2.15, 0.0)
    local meijieHead = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("mei_jie")) or meijieFallback
    self:_bubble("npc_mei_jie", meijieHead, getNpcBubble("mei_jie", "greeting", "新来的？火别太猛，先烤焦边！"), "梅姐", "orange", 5.0)

    local out = QuestManager.Notify(st, "build", "stall_pad_lv1", 1)
    self:_handleQuestNotifyResults(out)

    -- 立即刷出首批 2 位顾客沿人行道走来排队，零冷场！
    self:_spawnNormalCustomer(false)
    self.spawnTimer_ = 1.6

    self:SyncFromState()
    self:_notifyChanged("build_lv1")
    return true, msg
end

--- 站在铁板烹饪圈时的自动推进逻辑（每帧由 InteractionSystem auto_cook 调用）
---@param dt number
---@return number progress, string|nil label, string|nil subLabel, number|nil goldenMin, number|nil goldenMax
function StallGameplay3DInstance:_onCookAutoTick(dt)
    local st = self.state_
    local b = st.buildings

    -- 进烹饪圈后自动卸下货箱并切至 stall_work 近景视角
    if not self.inCookRing_ then
        self.inCookRing_ = true
        if st.world.carrying_box then
            st.world.carrying_box = false
            if self.player_ ~= nil then
                self.player_:SetCarryingBox(false)
            end
            self:_floatText(getPointVec3("stall_build_pad", -19.5, 3.0) + Vector3(0.0, 1.8, 0.0), "食材已卸货入摊!", "green", 1.0)
        end
        if self.player_ ~= nil and self.player_:GetCameraMode() == "explore" then
            self.player_:SetCameraMode("stall_work")
        end
    end

    if (b.stall_stock or 0) <= 0 then
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self:_removeBubble("grill_cook_prog")
        return 0.0, "食材告急 · 补货", "点击立即选购冷面料", nil, nil
    end

    local front = self.npcs_ and self.npcs_:GetFrontCustomer() or nil
    if front == nil then
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self:_removeBubble("grill_cook_prog")
        return 0.0, "热锅待客中", string.format("库存 %d 份 · 顾客正走来", math.floor(b.stall_stock or 0)), nil, nil
    end

    local cookDur = StallService.GetCookDuration(st)
    if type(LifeDimensionService.HasTrait) == "function"
        and LifeDimensionService.HasTrait(st, "night_owl") then
        local hourNow = GameState.SafeNum(st.world and st.world.hour, 18.0)
        if hourNow >= 17.5 or hourNow < 4.0 then
            cookDur = math.max(0.45, cookDur / 1.20)
        end
    end
    self.cookElapsed_ = self.cookElapsed_ + dt
    local progress = math.min(1.0, self.cookElapsed_ / cookDur)

    local grillPos = self.street_ and self.street_:GetGrillWorldPos() or Vector3(-19.4, 1.35, 3.15)
    local inCrit = (progress >= CRIT_WINDOW_START and progress <= CRIT_WINDOW_END)
    self:_bubble(
        "grill_cook_prog",
        grillPos + Vector3(0.0, 0.85, 0.0),
        inCrit and "火候正好！快点翻面暴击！" or "铁板滋滋烤制中...",
        inCrit and "暴击" or "烤制",
        inCrit and "amber" or "stall",
        nil,
        progress
    )

    if self.cookElapsed_ >= cookDur then
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self:_removeBubble("grill_cook_prog")
        self:_serveFrontCustomer(false)
        return 0.0, "翻面撒酱", "出餐成功！", nil, nil
    end

    local curStreak = math.floor(GameState.SafeNum(st.stall and st.stall.crit_streak, 0))
    local streakTag = (curStreak >= 1) and string.format(" · 连击x%d", curStreak) or ""
    if inCrit then
        local mainLbl = (curStreak >= 1) and string.format("翻面暴击 [连击x%d!]", curStreak + 1) or "翻面撒酱 [暴击!]"
        return progress, mainLbl, "黄金火候 · 售价+30%" .. streakTag, CRIT_WINDOW_START, CRIT_WINDOW_END
    end
    if self.flipBoostUsed_ or progress >= FLIP_PRE_CRIT_CAP then
        return progress, "翻面撒酱", "等待金色靶区翻面" .. streakTag, CRIT_WINDOW_START, CRIT_WINDOW_END
    end
    return progress, "翻面撒酱", string.format("点1次加速 · 库存%d份%s", math.floor(b.stall_stock or 0), streakTag), CRIT_WINDOW_START, CRIT_WINDOW_END
end

--- 离开铁板烹饪圈时复位进度、连击与视角
function StallGameplay3DInstance:_onLeaveCookRing()
    self.inCookRing_ = false
    self.cookElapsed_ = 0.0
    self.flipBoostUsed_ = false
    if self.state_ ~= nil and type(self.state_.stall) == "table" then
        self.state_.stall.crit_streak = 0
    end
    self:_removeBubble("grill_cook_prog")
    if self.player_ ~= nil and self.player_:GetCameraMode() == "stall_work" then
        self.player_:SetCameraMode("explore")
    end
end

--- 玩家点击右下 [翻面撒酱] 大按钮：0.40s 冷却 + 黄金区前限 1 次加速封顶 58% + 黄金区 (62%–98%) 暴击出餐
---@return boolean triggered
function StallGameplay3DInstance:TriggerFlipCrit()
    local st = self.state_
    if (st.buildings.stall_stock or 0) <= 0 then
        self:_onInteractSupply()
        return true
    end

    local front = self.npcs_ and self.npcs_:GetFrontCustomer() or nil
    if front == nil then
        self:_notice("铁板热着呢，等第一位顾客走到摊前就开烤！", 2.0)
        return false
    end

    -- 0.40s 防连点冷却，彻底堵死 0.1s 连点跳过烤制漏洞
    if self.flipCooldown_ > 0.0 then
        return false
    end

    local grillPos = self.street_ and self.street_:GetGrillWorldPos() or Vector3(-19.4, 1.35, 3.15)
    local cookDur = StallService.GetCookDuration(st)
    local progress = self.cookElapsed_ / cookDur

    if progress >= CRIT_WINDOW_START and progress <= CRIT_WINDOW_END then
        -- 命中黄金焦香暴击窗口 (62%–98%)：立刻触发暴击出餐！
        self.flipCooldown_ = FLIP_COOLDOWN
        if self.vfx_ ~= nil then
            self.vfx_:PlaySizzle(grillPos)
        end
        safeVibrate("light")
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self:_removeBubble("grill_cook_prog")
        self:_serveFrontCustomer(true)
        return true
    end

    -- 黄金区之前：每份最多允许提前加速 1 次，且封顶推进至 58%（绝不直接推入暴击区）
    if self.flipBoostUsed_ or progress >= FLIP_PRE_CRIT_CAP then
        self.flipCooldown_ = FLIP_COOLDOWN
        self:_floatText(grillPos + Vector3(0.0, 0.7, 0.0), "等金色靶区翻面!", "amber", 0.75)
        return false
    end

    self.flipCooldown_ = FLIP_COOLDOWN
    self.flipBoostUsed_ = true
    if self.vfx_ ~= nil then
        self.vfx_:PlaySizzle(grillPos)
    end
    safeVibrate("light")

    local capElapsed = cookDur * FLIP_PRE_CRIT_CAP
    self.cookElapsed_ = math.min(capElapsed, self.cookElapsed_ + cookDur * FLIP_SPEED_BOOST)
    self:_floatText(grillPos + Vector3(0.0, 0.7, 0.0), "翻面加速!", "orange", 0.65)
    return true
end

--- 执行一次队首顾客出餐（兼容普通排队与林默 5 份加急双蛋批单）
---@param isCrit boolean
function StallGameplay3DInstance:_serveFrontCustomer(isCrit)
    local st = self.state_
    local front = self.npcs_ and self.npcs_:GetFrontCustomer() or nil
    if front == nil then
        return
    end

    local isLinMoBatch = (front.isLinMo == true) and self.linMoActive_ and (self.linMoRemaining_ > 0)
    local order = front.order
    local popPos = front.headPos or (self.street_ and self.street_:GetGrillWorldPos()) or Vector3(-15.0, 1.8, 3.0)

    local res = StallService.ServeOrder(st, order, {
        is_crit = isCrit,
        is_helper = false,
        is_linmo = front.isLinMo == true,
    })
    if not res.ok then
        self:_notice(res.reason or "出餐失败。", 2.5)
        return
    end

    -- 视觉与音效反馈：金币粒子 + 连击高光 + 飘字 + 钱箱堆高
    if self.vfx_ ~= nil then
        self.vfx_:PlayCoinBurst(popPos)
        if isCrit then
            self.vfx_:PlaySizzle(self.street_ and self.street_:GetGrillWorldPos() or popPos)
            if (res.crit_streak or 0) >= 3 then
                self.vfx_:PlayCoinBurst(popPos + Vector3(0.0, 0.35, 0.0))
            end
        end
    end
    if self.street_ ~= nil then
        self.street_:SetCashboxVisual(res.cashbox_total)
    end
    safeVibrate(((res.crit_streak or 0) >= 3) and "medium" or "light")

    local floatStr
    if res.streak_label ~= nil and res.streak_label ~= "" then
        floatStr = string.format("%s! %s", res.streak_label, res.revenue_text)
    elseif isCrit then
        floatStr = "暴击 " .. res.revenue_text
    else
        floatStr = res.revenue_text
    end
    self:_floatText(popPos, floatStr, isCrit and "crit" or "gold", ((res.crit_streak or 0) >= 2) and 1.25 or 1.05)

    -- 顾客出队逻辑：林默加急单做完第 5 份再离场，普通顾客做完即离场
    if isLinMoBatch then
        self.linMoRemaining_ = math.max(0, self.linMoRemaining_ - 1)
        if self.linMoRemaining_ <= 0 then
            self.linMoActive_ = false
            self.linMoCustomerId_ = nil
            self.npcs_:CompleteFrontCustomer()
            self:_bubble("npc_lin_mo_done", popPos, getNpcBubble("lin_mo", "turnin", "真香！这就去觅食评给你五星。"), "林默", "green", 3.6)
        end
    else
        self.npcs_:CompleteFrontCustomer()
    end

    -- 推进任务系统（MQ_05 普通出餐 + MQ_06/DQ_LINMO_RUSH/REGRET_05 林默 + DQ_AQI_SHOOT 探店拍片）
    local out1 = QuestManager.Notify(st, "serve", "stall_grill_01", 1)
    self:_handleQuestNotifyResults(out1)

    if front.isLinMo == true then
        local out2 = QuestManager.Notify(st, "serve", "lin_mo", 1)
        self:_handleQuestNotifyResults(out2)
    end

    if QuestManager.IsActive(st, "DQ_AQI_SHOOT") then
        local outAqi = QuestManager.Notify(st, "serve", "a_qi_shoot", 1)
        self:_handleQuestNotifyResults(outAqi)
    end

    self:_syncCustomerBubbles(self.player_ and self.player_:GetPosition() or nil)
    self.customerBubbleSyncTimer_ = 0.0
    self:SyncFromState()
    self:_notifyChanged("serve_order")
end

--- MQ_06 启动：阵雨 + 苏念撑伞救场 + 亮起防雨棚开关 + 呼叫林默加急双蛋单
function StallGameplay3DInstance:_startMq06RainCrisis()
    if self.mq06RainStarted_ then
        return
    end
    self.mq06RainStarted_ = true

    local st = self.state_
    TimeCycleManager.SetWeather(st, "rain")
    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetWeather("rain")
    end
    if self.vfx_ ~= nil then
        self.vfx_:SetRainActive(true)
    end

    if self.npcs_ ~= nil then
        self.npcs_:SetSuNianRainRescue(true)
        local suHead = self.npcs_:GetNpcHeadWorldPos("su_nian") or Vector3(-16.5, 2.15, 4.6)
        local suText = st.buildings.rain_awning_up
            and "防雨棚撑好了，快把林默急单做完！"
            or getNpcBubble("su_nian", "quest", "下雨啦！快去按开关撑防雨棚！")
        self:_bubble("npc_su_nian", suHead, suText, "苏念", "urgent", 8.0)
    end

    if st.buildings.rain_awning_up then
        self:_notice("阵雨急单进行中！抓紧完成林默剩余双蛋急单！", 4.0)
    else
        self:_notice("突发阵雨！快去摊北侧撑防雨棚并接林默 90 秒急单！", 4.2)
    end

    -- 仅在林默尚有剩余急单份数时生成（读档 remain <= 0 不再重复强刷！）
    self:_spawnLinMoRushOrder()
    self:SyncFromState()
end

--- 生成林默双蛋加急批单顾客（MQ_06 剩余份数或 DQ_LINMO_RUSH 指定份数）
---@param overrideCount? integer
function StallGameplay3DInstance:_spawnLinMoRushOrder(overrideCount)
    if self.linMoActive_ or self.npcs_ == nil then
        return
    end
    local st = self.state_
    ---@type integer
    local remain = 5
    if type(overrideCount) == "number" then
        remain = math.floor(overrideCount)
    else
        local mq06 = QuestManager.GetProgress(st, "MQ_06")
        if mq06 ~= nil and type(mq06.sub_objectives) == "table" and mq06.sub_objectives[2] ~= nil then
            local sub = mq06.sub_objectives[2]
            local subTarget = math.floor(tonumber(sub.target) or 5)
            local subCur = math.floor(tonumber(sub.current) or 0)
            remain = subTarget - subCur
        end
    end

    -- 读档或已完成林默份数时（remain <= 0）绝不额外强刷林默！
    if remain <= 0 then
        return
    end

    -- 阵雨突发或队列已满时疏散普通散客，确保林默加急单直接进队零阻塞
    if QuestManager.IsActive(st, "MQ_06") or self.npcs_:GetActiveCustomerCount() >= MAX_NORMAL_QUEUE then
        self.npcs_:ClearCustomers()
    end

    local order = StallService.RollCustomerOrder(st, {
        force_sku_id = "sku_deluxe",
        is_rush = true,
        customer_id = "lin_mo",
    })
    order.is_lin_mo = true
    order.patience = 95.0
    local cid = self.npcs_:SpawnCustomer(order)
    if cid ~= nil then
        self.linMoActive_ = true
        self.linMoRemaining_ = remain
        self.linMoCustomerId_ = cid
        self.linMoRespawnTimer_ = 0.0
    end
end

--- 撑起/收起临时防雨棚（MQ_06 / DQ_RAIN_AWNING / REGRET_03）
---@param on? boolean
---@return boolean ok, string msg
function StallGameplay3DInstance:ToggleRainAwningNow(on)
    local st = self.state_
    local nextState = (on ~= false)
    local ok, msg = StallService.ToggleRainAwning(st, nextState)
    if not ok then
        return false, msg
    end

    local awningPos = getPointVec3("stall_rain_awning", -19.5, 5.2)
    if self.street_ ~= nil then
        self.street_:SetRainAwning(nextState)
    end
    if nextState then
        if self.vfx_ ~= nil then
            self.vfx_:PlayBuildUpgrade(awningPos + Vector3(0.0, 1.2, 0.0))
        end
        safeVibrate("light")
        self:_floatText(awningPos + Vector3(0.0, 2.0, 0.0), "防雨棚已撑起!", "green", 1.2)
        if self.npcs_ ~= nil then
            local suHead = self.npcs_:GetNpcHeadWorldPos("su_nian")
            if suHead ~= nil then
                self:_bubble("npc_su_nian", suHead, getNpcBubble("su_nian", "turnin", "还好赶上了，收款码没淋湿。"), "苏念", "green", 4.5)
            end
        end
        local wasDqRain = QuestManager.IsActive(st, "DQ_RAIN_AWNING")
        local out = QuestManager.Notify(st, "interact_prop", "stall_rain_switch", 1)
        self:_handleQuestNotifyResults(out)
        if wasDqRain and not QuestManager.IsActive(st, "DQ_RAIN_AWNING") and not QuestManager.IsActive(st, "MQ_06") then
            TimeCycleManager.SetWeather(st, "clear")
            if self.atmosphere_ ~= nil then
                self.atmosphere_:SetWeather("clear")
            end
            if self.vfx_ ~= nil then
                self.vfx_:SetRainActive(false)
            end
        end
        -- 同步推进 REGRET_03（雨夜错过送伞的人）第一步：雨夜撑棚实绩
        local outRegret = QuestManager.Notify(st, "survive", "rain_awning", 1)
        self:_handleQuestNotifyResults(outRegret)
        if QuestManager.IsActive(st, "MQ_06") and not self.linMoActive_ then
            self:_spawnLinMoRushOrder()
        end
    end

    self:SyncFromState()
    self:_notifyChanged("rain_awning")
    return true, msg
end

--- MQ_06 完成（含超时兜底）：停雨、触发首夜日结并解封毕业积蓄至 ~¥14,800
function StallGameplay3DInstance:_triggerFirstNightSettlement()
    local st = self.state_
    self.mq06RainStarted_ = false
    self.linMoActive_ = false
    self.linMoRemaining_ = 0

    TimeCycleManager.SetWeather(st, "clear")
    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetWeather("clear")
    end
    if self.vfx_ ~= nil then
        self.vfx_:SetRainActive(false)
        self.vfx_:PlayQuestComplete()
    end
    if self.npcs_ ~= nil then
        self.npcs_:SetSuNianRainRescue(false)
    end

    -- 防止重复结算
    if st.quests.first_night_settled == true then
        self:SyncFromState()
        return
    end

    local report = TimeCycleManager.FinishDay(st, {
        unlock_graduation_savings = true,
        next_hour = 18.0,
    })

    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetTimeOfDay(st.world.hour or 18.0)
    end

    local stallPos = getPointVec3("stall_build_pad", -19.5, 3.0)
    local exactCashText = formatExactMoney(report.cash_after or st.resources.cash or 0.0)
    self:_floatText(stallPos + Vector3(0.0, 2.2, 0.0), "毕业积蓄解封 " .. exactCashText, "gold", 1.6)

    if self.ui_.openDaySettlement ~= nil then
        local modalView = {
            year = report.year,
            eraYear = report.year,
            day = report.day,
            onsite_revenue = report.onsite_revenue,
            onsite_cogs = report.onsite_cogs,
            onsite_net = report.onsite_net,
            liveProfit = report.onsite_net,
            era_mult = report.era_mult,
            settlementMult = report.era_mult,
            era_bonus = report.era_bonus,
            helper_bonus = report.helper_bonus,
            office_net = report.office_net,
            office_rented = report.office_rented,
            autoIncome = report.helper_bonus,
            personal_cash_delta = report.personal_cash_delta,
            company_cash_delta = report.company_cash_delta,
            company_cash_after = report.company_cash_after,
            graduation_unseal = report.graduation_unseal,
            total_gained = report.total_gained,
            totalNetGain = report.total_gained,
            cash_after = report.cash_after,
            cashAfter = report.cash_after,
            note = string.format("首夜站稳脚跟！毕业启动积蓄已解封至 %s，快踩圈升 Lv2 霓虹棚与雇帮工！", exactCashText),
            autoCloseSeconds = 4.0,
        }
        self.ui_.openDaySettlement(modalView)
    else
        self:_notice("首夜日结完成！可用资金跃升至 " .. exactCashText .. "！", 4.0)
    end

    self:SyncFromState()
    self:_notifyChanged("first_night_settlement")
end

--- 升级摊位（MQ_07：Lv2 霓虹防雨棚 -¥4,500）
---@param targetLevel? integer
---@return boolean ok, string msg
function StallGameplay3DInstance:UpgradeStallNow(targetLevel)
    local st = self.state_
    local lv = targetLevel or ((st.buildings.stall_level or 1) + 1)
    if lv == 2 and (not QuestManager.IsCompleted(st, "MQ_06")) and (not QuestManager.IsActive(st, "MQ_07")) then
        local blockMsg = "请先完成首夜阵雨考验（MQ_06），再升级 Lv2 霓虹防雨棚！"
        self:_notice(blockMsg, 2.8)
        return false, blockMsg
    end
    local canUp, reason, cost = StallService.CanUpgradeStall(st, lv)
    if not canUp then
        self:_notice(reason, 2.8)
        return false, reason
    end

    local ok, msg, newLv = StallService.UpgradeStall(st, lv)
    if not ok then
        self:_notice(msg, 2.8)
        return false, msg
    end

    local stallPos = getPointVec3("stall_build_pad", -19.5, 3.0)
    if self.street_ ~= nil then
        self.street_:SetStallLevel(newLv)
    end
    if self.atmosphere_ ~= nil then
        self.atmosphere_:SetStallBoost(newLv)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(stallPos + Vector3(0.0, 1.3, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")

    self:_floatText(stallPos + Vector3(0.0, 2.1, 0.0), "-" .. GameState.FormatMoney(cost), "cost", 1.1)
    local upTitle = (newLv >= 4) and "Lv4 实体旗舰店落成! 堂食被动营收翻倍"
        or ((newLv == 3) and "Lv3 网红大排档落成! 芝士招牌已解锁" or "Lv2 霓虹防雨棚落成!")
    self:_floatText(stallPos + Vector3(0.0, 2.6, 0.0), upTitle, "gold", 1.4)
    self:_notice(msg, 3.2)

    local questTarget = (newLv >= 4) and "stall_pad_lv4" or ((newLv == 3) and "stall_pad_lv3" or "stall_pad_lv2")
    local out = QuestManager.Notify(st, "upgrade", questTarget, 1)
    self:_handleQuestNotifyResults(out)
    if type(LifeDimensionService.SyncDistrictUnlocks) == "function" then
        local newly = LifeDimensionService.SyncDistrictUnlocks(st)
        if type(newly) == "table" and #newly > 0 then
            if self.street_ ~= nil and type(self.street_.SyncDistrictUnlocks) == "function" then
                self.street_:SyncDistrictUnlocks(st.world.unlocked_districts)
            end
            if self.player_ ~= nil and type(self.player_.SetUnlockedDistricts) == "function" then
                self.player_:SetUnlockedDistricts(st.world.unlocked_districts)
            end
        end
    end
    self:SyncFromState()
    self:_notifyChanged("upgrade_stall")
    return true, msg
end

--- 雇佣兼职 3D 学弟帮工（MQ_07：-¥1,200，每 4s 自动出餐）
---@return boolean ok, string msg
function StallGameplay3DInstance:HireHelperNow()
    local st = self.state_
    if (not QuestManager.IsCompleted(st, "MQ_06")) and (not QuestManager.IsActive(st, "MQ_07")) then
        local blockMsg = "请先完成首夜阵雨考验并升级 Lv2 霓虹棚后再雇帮工！"
        self:_notice(blockMsg, 2.8)
        return false, blockMsg
    end
    local canHire, reason, cost = StallService.CanHireParttimeHelper(st)
    if not canHire then
        self:_notice(reason, 2.8)
        return false, reason
    end

    local ok, msg = StallService.HireParttimeHelper(st)
    if not ok then
        self:_notice(msg, 2.8)
        return false, msg
    end

    local helperPos = getPointVec3("stall_helper_work_pos", -18.6, 4.1)
    if self.npcs_ ~= nil then
        self.npcs_:SetParttimeHelperActive(true)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(helperPos + Vector3(0.0, 0.8, 0.0))
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")

    self:_floatText(helperPos + Vector3(0.0, 2.0, 0.0), "-" .. GameState.FormatMoney(cost), "cost", 1.0)
    self:_bubble("npc_helper", helperPos + Vector3(0.0, 2.1, 0.0), "学长放心去忙，摊位交给我！", "帮工", "green", 4.5)

    local out = QuestManager.Notify(st, "hire", "stall_hire_helper", 1)
    self:_handleQuestNotifyResults(out)

    if QuestManager.IsActive(st, "MQ_08") then
        self:_notice("周子杰：我在极光咖啡馆，带上今晚利润来聊件大事！", 4.2)
    else
        self:_notice(msg, 3.2)
    end

    self:SyncFromState()
    self:_notifyChanged("hire_helper")
    return true, msg
end

--- 夜市支线与 2020 保供 NPC 交互：老陈 (SQ_01 / MQ_03_01)
function StallGameplay3DInstance:_onTalkLaoChen()
    local st = self.state_
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("lao_chen")) or (getNpcDataPos("lao_chen", false, -9.4, -7.0) + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    local wasMq0301 = QuestManager.IsActive(st, "MQ_03_01")
    local out = QuestManager.Notify(st, "talk", "lao_chen", 1)
    self:_handleQuestNotifyResults(out)
    local sq01State = QuestManager.GetState(st, "SQ_01")
    if wasMq0301 and QuestManager.IsCompleted(st, "MQ_03_01") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_bubble("npc_lao_chen", headPos, "非常时期，咱夜市保供摊绝不涨价！", "老陈", "green", 4.6)
        self:_floatText(headPos + Vector3(0.0, 0.35, 0.0), "2020 社区保供完成 +¥6,000", "gold", 1.4)
        self:_notice("完成【2020社区烟火保供】！获保供稳价补贴 +¥6,000，选择你的 2020 韧性路线！", 4.0)
        self:SyncFromState()
        self:_notifyChanged("mq_03_01")
        self:_promptEraChoice("era_2020_resilience")
    elseif #out.accepted_sides > 0 or sq01State == "ACTIVE" then
        self:_bubble("npc_lao_chen", headPos, getNpcBubble("lao_chen", "quest", "把地扫净、码摆正，给你贴红旗！"), "老陈", "blue", 4.5)
        self:_notice("支线【老陈的合规小红旗】：清理摊位周边 3 处散落纸袋！", 3.5)
        self:SyncFromState()
    elseif sq01State == "COMPLETED" then
        self:_bubble("npc_lao_chen", headPos, getNpcBubble("lao_chen", "turnin", "利索！合规摊位我替你盯着。"), "老陈", "green", 3.8)
    else
        self:_bubble("npc_lao_chen", headPos, getNpcBubble("lao_chen", "greeting", "小伙子，推车摆进黄线里哈。"), "老陈", "amber", 3.5)
    end
end

--- 清理 SQ_01 单个垃圾袋（持久化写入 state.quests.flags，读档绝不重生）
---@param idx integer
---@param tid string
---@param worldPos Vector3
function StallGameplay3DInstance:_onCleanTrashSpot(idx, tid, worldPos)
    local st = self.state_
    local flags = ensureQuestFlags(st)
    local flagKey = "trash_cleaned_" .. tostring(idx)
    if flags[flagKey] == true then
        return
    end
    flags[flagKey] = true
    if self.street_ ~= nil then
        self.street_:SetTrashSpotVisible(idx, false)
    end
    if self.interaction_ ~= nil then
        self.interaction_:SetPointEnabled(tid, false)
    end
    if self.vfx_ ~= nil then
        self.vfx_:PlayUiClick()
    end
    self:_floatText(worldPos + Vector3(0.0, 0.8, 0.0), "清理干净 +1", "green", 0.9)

    local out = QuestManager.Notify(st, "interact_prop", "trash_bag_sq01", 1)
    self:_handleQuestNotifyResults(out)
    self:SyncFromState()
end

--- 夜市支线 NPC 交互：梅姐 (SQ_02)
function StallGameplay3DInstance:_onTalkMeiJie()
    local st = self.state_
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("mei_jie")) or (getNpcDataPos("mei_jie", false, -17.6, 10.5) + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    local out = QuestManager.Notify(st, "talk", "mei_jie", 1)
    local completedSq02 = false
    for i = 1, #out.completed do
        if out.completed[i].quest_id == "SQ_02" then
            completedSq02 = true
        end
    end

    if completedSq02 then
        StallService.UnlockSku(st, "sku_secret", { free = true })
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_bubble("npc_mei_jie", headPos, getNpcBubble("mei_jie", "turnin", "秘制辣油配方拿去，一份多卖三块！"), "梅姐", "green", 4.5)
        self:_notice("解锁新品【梅姐秘制双蛋款 ¥18】！", 3.5)
    elseif #out.accepted_sides > 0 or QuestManager.IsActive(st, "SQ_02") then
        self:_bubble("npc_mei_jie", headPos, getNpcBubble("mei_jie", "quest", "帮姐去补给点捎袋花椒呗？"), "梅姐", "orange", 4.5)
        self:_notice("支线【梅姐的秘制辣椒油】：去西南补给点捎袋花椒送回梅姐！", 3.5)
    else
        self:_bubble("npc_mei_jie", headPos, getNpcBubble("mei_jie", "idle", "手脚挺麻利，别把腰站坏喽。"), "梅姐", "orange", 3.5)
    end
    self:_handleQuestNotifyResults(out)
    self:SyncFromState()
end

--- 同窗苏念交互 (MQ_06 / SQ_03)
function StallGameplay3DInstance:_onTalkSuNian()
    local st = self.state_
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("su_nian")) or (getNpcDataPos("su_nian", false, -7.5, -12.5) + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    if QuestManager.IsActive(st, "MQ_06") and not st.buildings.rain_awning_up then
        self:_bubble("npc_su_nian", headPos, getNpcBubble("su_nian", "quest", "下雨啦！快去按开关撑防雨棚！"), "苏念", "urgent", 4.0)
        return
    end

    local wasMq0501 = QuestManager.IsActive(st, "MQ_05_01")
    local out = QuestManager.Notify(st, "talk", "su_nian", 1)
    self:_handleQuestNotifyResults(out)
    if wasMq0501 and QuestManager.IsCompleted(st, "MQ_05_01") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_bubble("npc_su_nian", headPos, "十五年转眼过去，去南门看看纪念碑吧！", "苏念", "amber", 4.8)
        self:_notice("完成【近未来老友重叙】！写下给 2015 年自己的平行回信！", 4.0)
        self:SyncFromState()
        self:_notifyChanged("mq_05_01")
        self:_promptEraChoice("era_2030_letter")
    elseif #out.accepted_sides > 0 or QuestManager.IsActive(st, "SQ_03") then
        self:_bubble("npc_su_nian", headPos, "去南门拱门下合张影，记住当年心愿。", "苏念", "amber", 4.5)
        self:_notice("支线【毕业拱门留念照】：前往南门红砖拱门下合影！", 3.5)
        self:SyncFromState()
    else
        self:_bubble("npc_su_nian", headPos, getNpcBubble("su_nian", "idle", "以后下雨，就不用拉油布了。"), "苏念", "amber", 3.5)
        self:SyncFromState()
    end
end

--- 完成 SQ_03 南门拱门留念照（同步推进 REGRET_03 合影心愿，并让苏念站到拱门旁双人留念）
function StallGameplay3DInstance:_onCompleteSq03Photo()
    local st = self.state_
    if not QuestManager.IsActive(st, "SQ_03") then
        return
    end
    local archPos = Vector3(0.0, 1.8, -26.0)
    -- 让苏念来到南门拱门旁 (1.8, 0, -24.5) 面向主角共同留念，告别空气合影
    if self.npcs_ ~= nil then
        local pPos = self.player_ and self.player_:GetPosition() or Vector3(0.0, 0.0, -26.0)
        local dx = pPos.x - 1.8
        local dz = pPos.z - (-24.5)
        local faceYaw = math.deg(math.atan(dx, dz))
        self.npcs_:SetNpcEnabled("su_nian", true)
        self.npcs_:SetNpcPosition("su_nian", 1.8, -24.5, faceYaw)
        self.suNianPhotoResetTimer_ = SUNIAN_PHOTO_HOLD_DURATION
        self:_bubble("npc_su_nian", Vector3(1.8, 2.15, -24.5), "咔嚓！这一瞬，我们会记一辈子。", "苏念", "amber", 5.0)
    end
    local out = QuestManager.Notify(st, "move", "LM_A1_photo", 1)
    local outRegret = QuestManager.Notify(st, "interact_prop", "south_gate_photo", 1)
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(archPos)
        self.vfx_:PlayQuestComplete()
    end
    self:_floatText(archPos, "2015 毕业合影留念!", "gold", 1.5)
    self:_notice("心态 +15！与苏念在南门拱门下定格 2015 青春留念！", 3.4)
    self:_handleQuestNotifyResults(out)
    self:_handleQuestNotifyResults(outRegret)
    self:SyncFromState()
    self:_notifyChanged("sq03_photo")
end

--- 响应 QuestManager.Notify 返回的新解锁与完成事件
---@param out table|nil
function StallGameplay3DInstance:_handleQuestNotifyResults(out)
    if type(out) ~= "table" then
        return
    end
    local hadCompletion = false
    if type(out.completed) == "table" and #out.completed > 0 then
        hadCompletion = true
        for i = 1, #out.completed do
            local rec = out.completed[i]
            if rec.quest_id == "MQ_05" then
                self:_notice("完成【第一声扫码叮咚】！奖金 +¥300，突发阵雨来袭！", 3.5)
            elseif rec.quest_id == "MQ_02_02" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice("完成【短视频探店爆单】！奖金 +¥3,500，2018 风口抉择已开启！", 4.0)
                self:_promptEraChoice("era_2018_viral")
            elseif rec.quest_id == "MQ_06" or rec.triggers_first_night_unlock then
                self:_triggerFirstNightSettlement()
            elseif rec.quest_id == "SQ_01" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice("获得老陈【合规示范红旗】，摊位客单溢价 +15%！", 3.5)
            elseif rec.quest_id == "DQ_LINMO_RUSH" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice("完成【林默加班加急单】！奖金 +¥180，林默五星好评！", 3.6)
            elseif rec.quest_id == "DQ_AQI_SHOOT" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice("完成【阿柒30秒探店拍片】！奖金 +¥220，视频播放破百万！", 3.6)
            elseif rec.quest_id == "SQ_2020_SUPPLY_DISPATCH" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice("完成【社区保供团购派单】！奖金 +¥3,800，老陈与街坊纷纷点赞！", 3.8)
            elseif rec.quest_id == "SQ_REL_MEIJIE_TRUST" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice("完成【梅姐账本托付】！奖金 +¥1,000，梅姐信任度提升！", 3.4)
            elseif type(rec.quest_id) == "string" and string.sub(rec.quest_id, 1, 6) == "DAILY_" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice(string.format("完成今日日常【%s】！蓝图与声望已入账！", tostring(rec.title or rec.quest_id)), 3.2)
            elseif type(rec.quest_id) == "string" and string.sub(rec.quest_id, 1, 7) == "REGRET_" then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayQuestComplete()
                end
                self:_notice(string.format("弥补当年遗憾【%s】！南门纪念碑铭牌已点亮！", tostring(rec.title or rec.quest_id)), 4.2)
            end
        end
    end
    if type(out.unlocked) == "table" then
        for i = 1, #out.unlocked do
            if out.unlocked[i] == "MQ_06" then
                self:_startMq06RainCrisis()
            end
        end
    end
    if hadCompletion then
        self:_notifyChanged("quest_completed")
    end
end

--- 触发时代 3 选 1 抉择浮层（无 UI 时自动采用第一项）
---@param eraKey string
function StallGameplay3DInstance:_promptEraChoice(eraKey)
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

--- 刷出一位普通 3D 排队顾客（MQ_06 后夜晚时段允许熟客林默再次光顾，支持 REGRET_05 10/10 闭环）
---@param instant? boolean
function StallGameplay3DInstance:_spawnNormalCustomer(instant)
    if self.npcs_ == nil then
        return
    end
    local st = self.state_
    if (st.buildings.stall_level or 0) < 1 then
        return
    end
    if self.npcs_:GetActiveCustomerCount() >= MAX_NORMAL_QUEUE then
        return
    end

    -- MQ_06 完成后，夜晚时段概率刷出熟客林默复访点双蛋烤冷面
    local hour = tonumber(st.world and st.world.hour) or 18.0
    local isNight = (hour >= 18.0 or hour < 4.0)
    if (not instant) and isNight and (not self.linMoActive_) and QuestManager.IsCompleted(st, "MQ_06") then
        local linMoChance = QuestManager.IsActive(st, "REGRET_05") and 0.42 or 0.25
        if GameState.Rand(st) < linMoChance then
            local linOrder = StallService.RollCustomerOrder(st, {
                force_sku_id = "sku_deluxe",
                is_rush = false,
                customer_id = "lin_mo",
            })
            linOrder.is_lin_mo = true
            linOrder.patience = 58.0
            local cid = self.npcs_:SpawnCustomer(linOrder)
            if cid ~= nil then
                self.linMoActive_ = true
                self.linMoRemaining_ = 1
                self.linMoCustomerId_ = cid
                return
            end
        end
    end

    local order = StallService.RollCustomerOrder(st)
    order.patience = 48.0
    order.instant_at_slot = (instant == true)
    self.npcs_:SpawnCustomer(order)
end

--- 同步排队中 3D 顾客头顶的点单气泡与耐心条（WorldOverlay）
---@param playerPos Vector3|nil
function StallGameplay3DInstance:_syncCustomerBubbles(playerPos)
    if self.npcs_ == nil or self.ui_.setBubble == nil then
        return
    end
    local stallPos = getPointVec3("stall_build_pad", -19.5, 3.0)
    local nearStall = (playerPos == nil) or (distSqXZ(playerPos, stallPos) <= VISUAL_BUBBLE_DIST_SQ)

    ---@type table<string, boolean>
    local seen = {}
    if nearStall and (self.state_.buildings.stall_level or 0) >= 1 then
        local waiting = self.npcs_:GetWaitingCustomers()
        for i = 1, #waiting do
            local c = waiting[i]
            local key = "cust_" .. tostring(c.id)
            seen[key] = true
            self.activeCustomerBubbleKeys_[key] = true

            local ratio = math.max(0.0, math.min(1.0, (c.patience or 30.0) / math.max(1.0, c.maxPatience or 45.0)))
            local ord = c.order or {}
            local tag = ord.short_label or "原味"
            local text = ord.price_text or "¥8"
            local tone = "stall"

            if c.isLinMo then
                local isRush = (self.linMoRemaining_ > 1)
                    or QuestManager.IsActive(self.state_, "MQ_06")
                    or QuestManager.IsActive(self.state_, "DQ_LINMO_RUSH")
                if isRush then
                    tag = "林默急"
                    text = string.format("双蛋急单 剩%d份", math.max(1, self.linMoRemaining_))
                    tone = "urgent"
                else
                    tag = "熟客林默"
                    text = "老样子双蛋烤冷面 ¥15"
                    tone = ratio < 0.30 and "urgent" or "amber"
                end
            else
                text = string.format("%s烤冷面 %s", tag, text)
                if ratio < 0.30 then
                    tone = "urgent"
                end
            end

            self:_bubble(key, c.headPos, text, tag, tone, nil, ratio)
        end
    end

    -- 清除已离场或离开视距的顾客气泡
    for key, _ in pairs(self.activeCustomerBubbleKeys_) do
        if not seen[key] then
            self:_removeBubble(key)
            self.activeCustomerBubbleKeys_[key] = nil
        end
    end
end

--- 内部：检测林默是否因超时或清队离开并及时复位 linMoActive_
function StallGameplay3DInstance:_resetLinMoOnDeparture()
    if not self.linMoActive_ then
        return
    end
    self.linMoActive_ = false
    self.linMoCustomerId_ = nil
    self.linMoRemaining_ = 0
    if QuestManager.IsActive(self.state_, "MQ_06") then
        local mq06 = QuestManager.GetProgress(self.state_, "MQ_06")
        local sub2 = mq06 and type(mq06.sub_objectives) == "table" and mq06.sub_objectives[2] or nil
        if sub2 ~= nil and (tonumber(sub2.current) or 0) < (tonumber(sub2.target) or 5) then
            self.linMoRespawnTimer_ = LINMO_RESPAWN_DELAY
            self:_notice("林默等急先离开队伍，片刻后将再次回来排队！", 2.8)
        end
    end
end

--- 消费 NpcAgentManager:Update 返回的超时信息（林默超时离队立即复位允许补刷）
---@param expiredCount? integer
---@param expiredInfo? any boolean(expiredLinMo) 或 table(expiredOrders / { expiredLinMo = boolean })
---@param expiredLinMo? boolean
function StallGameplay3DInstance:OnNpcUpdateResult(expiredCount, expiredInfo, expiredLinMo)
    if (tonumber(expiredCount) or 0) <= 0 or not self.linMoActive_ then
        return
    end
    local linMoExpired = (expiredLinMo == true)
    if not linMoExpired and expiredInfo == true then
        linMoExpired = true
    elseif not linMoExpired and type(expiredInfo) == "table" then
        if expiredInfo.expiredLinMo == true or expiredInfo.expired_linmo == true then
            linMoExpired = true
        else
            for i = 1, #expiredInfo do
                local item = expiredInfo[i]
                if type(item) == "table" and (item.is_lin_mo == true or item.isLinMo == true or item.customer_id == "lin_mo") then
                    linMoExpired = true
                    break
                end
            end
        end
    end

    if not linMoExpired and self.npcs_ ~= nil then
        local found = false
        local waiting = self.npcs_:GetWaitingCustomers()
        for i = 1, #waiting do
            if waiting[i].isLinMo == true or waiting[i].id == self.linMoCustomerId_ then
                found = true
                break
            end
        end
        linMoExpired = not found
    end

    if linMoExpired then
        self:_resetLinMoOnDeparture()
    end
end

--- 内部：每间隔 45–75 秒视当前阶段安全触发动态委托 (DQ_LINMO_RUSH / DQ_AQI_SHOOT)
---@param dt number
---@param playerPos Vector3|nil
function StallGameplay3DInstance:_tickDynamicCommissionScheduler(dt, playerPos)
    local st = self.state_
    local b = st.buildings
    if (b.stall_level or 0) < 1 or TimeCycleManager.IsPaused(st) then
        return
    end
    if not QuestManager.IsCompleted(st, "MQ_06") then
        return
    end
    if QuestManager.IsActive(st, "MQ_06") or QuestManager.IsActive(st, "MQ_10") then
        return
    end
    if st.quests ~= nil and st.quests.active_dynamic_id ~= nil then
        return
    end

    local stallPos = getPointVec3("stall_build_pad", -19.5, 3.0)
    local nearStall = (playerPos == nil) or (distSqXZ(playerPos, stallPos) <= (24.0 * 24.0))

    -- 优先接入通用 CommissionScheduler.Tick，未加载时平滑回落至本地调度器
    local okSched, CommissionScheduler = pcall(require, "core.CommissionScheduler")
    if not okSched or type(CommissionScheduler) ~= "table" then
        okSched, CommissionScheduler = pcall(require, "core/CommissionScheduler")
    end

    local chosenId = nil
    if okSched and type(CommissionScheduler) == "table" and type(CommissionScheduler.Tick) == "function" then
        local schedOut = CommissionScheduler.Tick(st, dt, {
            zone = "night_market",
            near_stall = nearStall,
            stock = b.stall_stock or 0,
            weather = st.world.weather or "clear",
        })
        if type(schedOut) ~= "table" or schedOut.triggered == nil then
            return
        end
        chosenId = schedOut.triggered
    else
        self.dynamicCommTimer_ = self.dynamicCommTimer_ - dt
        if self.dynamicCommTimer_ > 0.0 then
            return
        end
        self.dynamicCommTimer_ = GameState.RandFloat(st, DYNAMIC_COMM_MIN_INTERVAL, DYNAMIC_COMM_MAX_INTERVAL)

        -- 仅在玩家位于夜市附近且备有库存时安全触发，避免在孵化楼/零库存时强行开倒计时
        if (b.stall_stock or 0) < 3 or (not nearStall) then
            return
        end

        -- 构造未冷却的动态委托候选池（接入 DQ_RAIN_AWNING，配合委托冷却与连续完成衰减防无限刷取）
        local is2018Ready = ((st.year or 2015) >= 2018) and QuestManager.IsCompleted(st, "MQ_10")
        local rainReady = not QuestManager.IsDynamicOnCooldown(st, "DQ_RAIN_AWNING")
        local linMoReady = not QuestManager.IsDynamicOnCooldown(st, "DQ_LINMO_RUSH")
        local aqiReady = is2018Ready and (not QuestManager.IsDynamicOnCooldown(st, "DQ_AQI_SHOOT"))

        if st.world.weather == "rain" and rainReady then
            chosenId = "DQ_RAIN_AWNING"
        else
            local pool = {}
            local totalWeight = 0.0
            if linMoReady then
                local w = QuestManager.IsActive(st, "REGRET_05") and 0.55 or 0.40
                table.insert(pool, { id = "DQ_LINMO_RUSH", weight = w })
                totalWeight = totalWeight + w
            end
            if rainReady then
                local w = 0.30
                table.insert(pool, { id = "DQ_RAIN_AWNING", weight = w })
                totalWeight = totalWeight + w
            end
            if aqiReady then
                local w = 0.35
                table.insert(pool, { id = "DQ_AQI_SHOOT", weight = w })
                totalWeight = totalWeight + w
            end
            if #pool == 0 then
                return
            end
            local roll = GameState.Rand(st) * math.max(0.001, totalWeight)
            local acc = 0.0
            chosenId = pool[1].id
            for i = 1, #pool do
                acc = acc + pool[i].weight
                if roll <= acc then
                    chosenId = pool[i].id
                    break
                end
            end
        end

        local ok = QuestManager.TryTriggerDynamicCommission(st, chosenId)
        if not ok then
            return
        end
    end

    if chosenId == "DQ_LINMO_RUSH" then
        self:_spawnLinMoRushOrder(3)
        self:_notice("突发委托【林默加班加急单】：90秒内出餐3份双蛋烤冷面！", 4.0)
    elseif chosenId == "DQ_RAIN_AWNING" then
        TimeCycleManager.SetWeather(st, "rain")
        b.rain_awning_up = false
        if self.street_ ~= nil then
            self.street_:SetRainAwning(false)
        end
        if self.atmosphere_ ~= nil then
            self.atmosphere_:SetWeather("rain")
        end
        if self.vfx_ ~= nil then
            self.vfx_:SetRainActive(true)
        end
        self:_notice("突发委托【突发阵雨撑雨棚】：阵雨突袭！25秒内按开关撑起防雨棚保住食材！", 4.0)
    elseif chosenId == "DQ_AQI_SHOOT" then
        self:_notice("突发委托【阿柒30秒探店拍片】：30秒内连出3份烤冷面！", 4.0)
        if self.npcs_ ~= nil then
            local aqiHead = self.npcs_:GetNpcHeadWorldPos("a_qi")
            if aqiHead ~= nil then
                self:_bubble("npc_a_qi", aqiHead, getNpcBubble("a_qi", "quest", "镜头开啦！三十秒出餐别翻车！"), "阿柒", "urgent", 5.5)
            end
        end
        -- 立刻补齐排队顾客，确保玩家 30 秒内连出 3 份有客可接
        self:_spawnNormalCustomer(false)
        self.spawnTimer_ = 1.0
    end
    self:SyncFromState()
    self:_notifyChanged("dynamic_commission")
end

--- 响应外部 QuestManager.Update 超时回调（如 MQ_06 90 秒倒计时走完时温和收尾不卡主线）
---@param questTickResult table|nil
function StallGameplay3DInstance:OnQuestTickResult(questTickResult)
    if type(questTickResult) ~= "table" then
        return
    end
    if type(questTickResult.completed_fallback) == "table" then
        for i = 1, #questTickResult.completed_fallback do
            local rec = questTickResult.completed_fallback[i]
            if rec.quest_id == "MQ_06" or rec.triggers_first_night_unlock then
                self:_notice("阵雨渐停！虽错过急单奖金，但首夜顺利过关！", 3.8)
                self:_triggerFirstNightSettlement()
            end
        end
    end
    if type(questTickResult.expired) == "table" then
        for i = 1, #questTickResult.expired do
            local rec = questTickResult.expired[i]
            if rec.quest_id == "DQ_LINMO_RUSH" then
                self:_notice("林默加班急单超时了，下次手快点吧！", 3.0)
            elseif rec.quest_id == "DQ_RAIN_AWNING" then
                self:_notice("突发阵雨淋湿了部分食材，下次及时撑起防雨棚！", 3.2)
                if not QuestManager.IsActive(self.state_, "MQ_06") then
                    TimeCycleManager.SetWeather(self.state_, "clear")
                    if self.atmosphere_ ~= nil then
                        self.atmosphere_:SetWeather("clear")
                    end
                    if self.vfx_ ~= nil then
                        self.vfx_:SetRainActive(false)
                    end
                end
            elseif rec.quest_id == "DQ_AQI_SHOOT" then
                self:_notice("阿柒探店拍片时间到，等下次再战！", 3.0)
            end
        end
    end
end

--- 每帧逻辑更新（由 main.lua 唯一 Update 分发）
---@param dt number
---@param playerPos Vector3|nil
function StallGameplay3DInstance:Update(dt, playerPos)
    local step = math.max(0.0, tonumber(dt) or 0.0)
    local st = self.state_
    local b = st.buildings

    -- 0. 翻面防连点冷却递减与林默离队兜底巡检
    if self.flipCooldown_ > 0.0 then
        self.flipCooldown_ = math.max(0.0, self.flipCooldown_ - step)
    end
    if self.linMoActive_ and self.npcs_ ~= nil then
        local foundLinMo = false
        local waiting = self.npcs_:GetWaitingCustomers()
        for i = 1, #waiting do
            if waiting[i].isLinMo == true or waiting[i].id == self.linMoCustomerId_ then
                foundLinMo = true
                break
            end
        end
        if not foundLinMo then
            self:_resetLinMoOnDeparture()
        end
    elseif self.linMoRespawnTimer_ > 0.0 then
        self.linMoRespawnTimer_ = self.linMoRespawnTimer_ - step
        if self.linMoRespawnTimer_ <= 0.0 then
            self.linMoRespawnTimer_ = 0.0
            if QuestManager.IsActive(st, "MQ_06") and not self.linMoActive_ then
                self:_spawnLinMoRushOrder()
            end
        end
    end

    -- 0.5 SQ_03 南门拱门合影完成后自然将苏念复位回纪念碑旁
    if self.suNianPhotoResetTimer_ > 0.0 then
        self.suNianPhotoResetTimer_ = self.suNianPhotoResetTimer_ - step
        if self.suNianPhotoResetTimer_ <= 0.0 then
            self.suNianPhotoResetTimer_ = 0.0
            if self.npcs_ ~= nil and not QuestManager.IsActive(st, "MQ_06") then
                self.npcs_:SetSuNianRainRescue(false)
            end
        end
    end

    -- 1. 简短对话视角计时归位
    if self.dialogueCamTimer_ > 0.0 then
        self.dialogueCamTimer_ = self.dialogueCamTimer_ - step
        if self.dialogueCamTimer_ <= 0.0 and self.player_ ~= nil and self.player_:GetCameraMode() == "dialogue" then
            self.player_:SetCameraMode("explore")
        end
    end

    -- 2. MQ_03 路过老陈岗亭时触发暖心环境气泡（零打断）
    if not self.laoChenGreeted_ and QuestManager.IsActive(st, "MQ_03") and playerPos ~= nil and self.npcs_ ~= nil then
        local lcNode = self.npcs_:GetNpcNode("lao_chen")
        if lcNode ~= nil and distSqXZ(playerPos, lcNode.position) <= (5.8 * 5.8) then
            self.laoChenGreeted_ = true
            local lcHead = self.npcs_:GetNpcHeadWorldPos("lao_chen")
            if lcHead ~= nil then
                self:_bubble("npc_lao_chen", lcHead, getNpcBubble("lao_chen", "greeting", "小伙子，推车摆进黄线里哈。"), "老陈", "blue", 4.0)
            end
        end
    end

    -- 3. 摊位支起后的 3D 顾客刷出流（动态客流公式：摊位等级 + 口碑/熟客 + 时段 + 天气 + 线上订单乘数）
    if (b.stall_level or 0) >= 1 and not TimeCycleManager.IsPaused(st) then
        local spawnInterval = calcSpawnInterval(st)
        self.spawnTimer_ = self.spawnTimer_ - step
        if self.spawnTimer_ <= 0.0 then
            self.spawnTimer_ = spawnInterval
            self:_spawnNormalCustomer(false)
            self.customerBubbleSyncTimer_ = CUSTOMER_BUBBLE_SYNC_INTERVAL
        end
    end

    -- 4. MQ_07 兼职 3D 学弟帮工每 4 秒自动服务持续飘钱
    if b.has_parttime_helper and (b.stall_level or 0) >= 2 and not TimeCycleManager.IsPaused(st) then
        local hOut = StallService.TickHelper(st, step)
        if hOut.served and hOut.result ~= nil then
            -- 若有非林默的普通顾客在排队，帮工一并替其出餐离场
            if self.npcs_ ~= nil then
                local front = self.npcs_:GetFrontCustomer()
                if front ~= nil and not front.isLinMo then
                    self.npcs_:CompleteFrontCustomer()
                end
            end
            if self.street_ ~= nil then
                self.street_:SetCashboxVisual(hOut.result.cashbox_total)
            end

            local helperHead = (self.npcs_ and self.npcs_:GetHelperHeadWorldPos())
                or (getPointVec3("stall_helper_work_pos", -18.6, 4.1) + Vector3(0.0, 2.1, 0.0))
            local nearHelper = (playerPos == nil) or (distSqXZ(playerPos, helperHead) <= VISUAL_BUBBLE_DIST_SQ)
            if nearHelper then
                if self.vfx_ ~= nil then
                    self.vfx_:PlayCoinBurst(helperHead - Vector3(0.0, 0.4, 0.0))
                end
                self:_floatText(helperHead, "帮工 " .. hOut.result.revenue_text, "green", 1.0)
            end
            self:_syncCustomerBubbles(playerPos)
            self.customerBubbleSyncTimer_ = 0.0
            self:_notifyChanged("helper_serve")
        elseif hOut.out_of_stock then
            self.outOfStockWarnTimer_ = self.outOfStockWarnTimer_ - step
            if self.outOfStockWarnTimer_ <= 0.0 then
                self.outOfStockWarnTimer_ = 16.0
                local helperHead = self.npcs_ and self.npcs_:GetHelperHeadWorldPos()
                if helperHead ~= nil and (playerPos == nil or distSqXZ(playerPos, helperHead) <= VISUAL_BUBBLE_DIST_SQ) then
                    self:_bubble("npc_helper", helperHead, "没料啦，去补给点进点货吧！", "帮工", "amber", 4.0)
                end
            end
        end
    end

    -- 4b. Lv3 大排档 / Lv4 实体旗舰店每 5 秒自动堂食被动入账
    if (b.stall_level or 0) >= 3 and not TimeCycleManager.IsPaused(st) and type(StallService.TickPassiveIncome) == "function" then
        local pOut = StallService.TickPassiveIncome(st, step)
        if pOut.triggered then
            if self.street_ ~= nil then
                self.street_:SetCashboxVisual(b.stall_cashbox or 0.0)
            end
            local stallAnchor = getPointVec3("stall_build_pad", -19.5, 3.0) + Vector3(0.4, 2.2, -1.2)
            local nearStall = (playerPos == nil) or (distSqXZ(playerPos, stallAnchor) <= VISUAL_BUBBLE_DIST_SQ)
            if nearStall then
                local prefix = (b.stall_level >= 4) and "实体店堂食 " or "排档客流 "
                self:_floatText(stallAnchor, prefix .. tostring(pOut.amount_text), "gold", 1.1)
            end
            self:_notifyChanged("stall_passive_income")
        end
    end

    -- 5. 动态委托调度器（每间隔 45–75 秒安全触发 DQ_LINMO_RUSH / DQ_AQI_SHOOT）
    self:_tickDynamicCommissionScheduler(step, playerPos)

    -- 6. 节流同步排队顾客点单气泡与耐心条（0.12s 间隔，出餐/队列变动立即刷新）
    self.customerBubbleSyncTimer_ = self.customerBubbleSyncTimer_ + step
    if self.customerBubbleSyncTimer_ >= CUSTOMER_BUBBLE_SYNC_INTERVAL then
        self.customerBubbleSyncTimer_ = 0.0
        self:_syncCustomerBubbles(playerPos)
    end
end

return StallGameplay3D
