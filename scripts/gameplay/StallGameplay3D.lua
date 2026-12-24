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
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local StoryEraSlices = require("data.story_era_slices")
local WorldLayout = require("data.world_layout")
local NpcsData = require("data.npcs_m0")

local CUSTOMER_SPAWN_INTERVAL = 3.2
local BASE_SPAWN_BY_LEVEL = {
    [1] = 3.2,
    [2] = 2.6,
    [3] = 2.0,
    [4] = 1.5,
}
local MAX_NORMAL_QUEUE = 4
local CRIT_WINDOW_START = 0.62
local CRIT_WINDOW_END = 0.98
local TOPPING_STAGE_END = 0.32
local SAUCE_STAGE_END = 0.58
local FLIP_COOLDOWN = 0.40
local FLIP_PRE_CRIT_CAP = 0.58
local FLIP_SPEED_BOOST = 0.35
local FEVER_DURATION = 15.0
local FEVER_COMBO_THRESHOLD = 3
local FEVER_SPEED_MULT = 1.45
local HITSTOP_PERFECT_FLIP = 0.045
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
---@field onGriddleArcChanged? fun(arcState: table)
---@field onSilentCookingDeed? fun(deedId: string, detail?: table)
---@field onLiveDanmaku? fun(kind: string, text: string)
---@field openNpcArc? fun(npcId: string, sceneId?: string): boolean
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
---@field cookStage_ string
---@field dishToppingDone_ boolean
---@field dishSauceDone_ boolean
---@field dishManualTopping_ boolean
---@field dishManualSauce_ boolean
---@field viralActionFulfilled_ boolean
---@field regularSpawnCounter_ integer
---@field viralCycleIdx_ integer
---@field danmakuCursor_ integer
---@field luGuaranteed2020Done_ boolean
---@field pendingSilentDeedId_ string|nil
---@field luCustomerActive_ boolean
---@field feverTimer_ number
---@field feverActive_ boolean
---@field lastArcSig_ string
---@field flipCooldown_ number
---@field flipBoostUsed_ boolean
---@field spawnTimer_ number
---@field mq06RainStarted_ boolean
---@field mq2005RainStarted_ boolean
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
    -- 接通「时代风口词条盘」补贴杠杆 / 烟火飞轮客流连乘（0 装备严格返回 1.0，零影响 Bot）
    local synTrafficMult = 1.0
    local okSynReq, synMod = pcall(require, "core.EraSynergyService")
    if okSynReq and type(synMod) == "table" and type(synMod.ComputeMultipliers) == "function" then
        local okMul, mRes = pcall(synMod.ComputeMultipliers, state)
        if okMul and type(mRes) == "table" and type(mRes.stall_traffic_mult) == "number" then
            synTrafficMult = GameState.Clamp(mRes.stall_traffic_mult, 0.70, 2.60) or 1.0
        end
    end
    ---@type number
    local eraTrafficMult = 1.0
    if type(LifeDimensionService.GetEraArchetype) == "function" and (state.start_year or 2015) ~= 2015 then
        local arch = LifeDimensionService.GetEraArchetype(state.year or 2015)
        if type(arch) == "table" and type(arch.traffic_mult) == "number" then
            eraTrafficMult = GameState.Clamp(arch.traffic_mult, 0.80, 1.25) or 1.0
        end
    end

    local totalMult = math.max(0.35, repMult * timeMult * weatherMult * buffMult * onlineMult * synTrafficMult * (eraTrafficMult or 1.0))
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
    ui.openEraChoice = raw.openEraChoice or (modal and function(_eraKey, cfg, onChosen)
        modal:ShowEraChoice(cfg, function(opt)
            if type(onChosen) == "function" then
                onChosen(opt)
            end
        end)
    end)
    ui.onGriddleArcChanged = raw.onGriddleArcChanged or (overlay and type(overlay.SetGriddleArcState) == "function" and function(arcState)
        overlay:SetGriddleArcState(arcState)
    end or nil)
    ui.onSilentCookingDeed = raw.onSilentCookingDeed
    ui.onLiveDanmaku = raw.onLiveDanmaku
    ui.openNpcArc = raw.openNpcArc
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

--- 查询当前是否允许踩圈支起 Lv1 摊位（兼容 2015 / 2008 / 2020 / 2024 四条开局轨道）
---@param state table
---@return boolean
local function isLv1BuildQuestUnlocked(state)
    return QuestManager.IsActive(state, "MQ_04") or QuestManager.IsCompleted(state, "MQ_03")
        or QuestManager.IsActive(state, "MQ08_03") or QuestManager.IsCompleted(state, "MQ08_02")
        or QuestManager.IsActive(state, "MQ20_04") or QuestManager.IsCompleted(state, "MQ20_03")
        or QuestManager.IsActive(state, "MQ24_07")
end

--- 查询是否已完成任意年代线的首夜核心试炼（优先走 QuestManager 跨轨接口，彻底解耦 MQ_06 硬编码）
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

--- 查询是否已跨过首段时代门槛（兼容 2008 / 2015 / 2020 / 2024 四轨）
---@param state table
---@return boolean
local function hasCrossedFirstEra(state)
    if type(QuestManager.HasCrossedFirstEra) == "function" then
        return QuestManager.HasCrossedFirstEra(state) == true
    end
    local curYear = math.floor(GameState.SafeNum(state and state.year, 2015))
    local startYear = math.floor(GameState.SafeNum(state and state.start_year, 2015))
    return QuestManager.IsCompleted(state, "MQ_10") or (curYear > startYear)
end

local blueprintSvcCached_ = nil
local blueprintSvcChecked_ = false
local synergySvcCached_ = nil
local synergySvcChecked_ = false

--- 判断当前是否处于自动化测试 Bot 模式（所有新增奇葩客/自动剧场严守非 Bot 触发）
---@return boolean
local function isAutomatedBotRun()
    return (_G.V ~= nil) or (_G.__BOT_ACTIVE == true) or (_G.__BOT_RUNNING == true)
end

--- 安全按 UTF-8 字符数截断气泡文案（确保严格 <=20 字遵守 SelfTest3D 红线）
---@param text string|nil
---@param maxChars integer
---@return string
local function clampUtf8Bubble(text, maxChars)
    local s = tostring(text or "")
    local limit = math.max(1, math.floor(tonumber(maxChars) or 20))
    local out = {}
    local count = 0
    local i = 1
    local len = #s
    while i <= len and count < limit do
        local b = string.byte(s, i) or 0
        local step = 1
        if b >= 0xF0 then
            step = 4
        elseif b >= 0xE0 then
            step = 3
        elseif b >= 0xC0 then
            step = 2
        elseif b >= 0x80 then
            -- 跳过异常孤立续字节
            i = i + 1
            step = 0
        end
        if step > 0 then
            if i + step - 1 <= len then
                table.insert(out, string.sub(s, i, i + step - 1))
                count = count + 1
            end
            i = i + step
        end
    end
    return table.concat(out)
end

--- 读取 story_era_slices.lua（消费 @story-writer 奇葩整活客 / 同城热评弹幕 / 街头热梗气泡）
---@return table|nil
local function getEraSlicesData()
    return type(StoryEraSlices) == "table" and StoryEraSlices or nil
end

local FALLBACK_VIRAL_CUSTOMERS = {
    {
        id = "influencer_freeloader",
        name = "300万粉蹭吃网红",
        shortName = "蹭吃网红",
        minYear = 2018,
        actionKind = "sauce",
        orderBubble = "300万粉探店 · 免单吧?",
        vipLabel = "狠刷魔鬼辣回怼",
        vipSubLabel = "拒绝白嫖 · 围观路人狂赏 ¥200",
        successBubble = "咳咳太辣了! 直播间炸了!",
        floatText = "暴辣回怼蹭吃网红 +¥200!",
        danmakuKind = "clapback",
        reward = { cash = 200, reputation = 8 },
    },
    {
        id = "heartbreak_vinegar",
        name = "失恋哭包学生",
        shortName = "失恋学生",
        minYear = 2008,
        actionKind = "sauce",
        orderBubble = "刚分手…老板多浇三倍醋",
        vipLabel = "多浇三倍老陈醋",
        vipSubLabel = "一口酸香暖胃 · 高额暖心小费",
        successBubble = "酸香热乎，眼泪擦干了!",
        floatText = "三倍老醋暖心出锅 +¥80!",
        danmakuKind = "vip_deed",
        reward = { cash = 80, mood = 6, reputation = 4 },
    },
    {
        id = "big_eater_rush",
        name = "健身大胃王",
        shortName = "大胃王",
        minYear = 2008,
        actionKind = "all",
        orderBubble = "满配三拍拉满 · 速来!",
        vipLabel = "三拍全满配暴击",
        vipSubLabel = "加料+刷酱+金区翻面 3倍豪赏",
        successBubble = "卧槽这火候绝了! 再来!",
        floatText = "大胃王三倍满配暴击 +¥150!",
        danmakuKind = "fever",
        reward = { cash = 150, reputation = 6 },
    },
    {
        id = "prefab_inspector",
        name = "暗访打假博主",
        shortName = "暗访博主",
        minYear = 2018,
        actionKind = "topping",
        orderBubble = "暗访探店 · 你用预制料?",
        vipLabel = "当面现磕鸡蛋自证",
        vipSubLabel = "拒绝预制料 · 口碑飙升+12",
        successBubble = "现磕现烤真手艺! 必须夸!",
        floatText = "现做手艺打脸暗访 口碑+12!",
        danmakuKind = "clapback",
        deedId = "refuse_prefab",
        reward = { cash = 60, reputation = 12 },
    },
}

local FALLBACK_LIVE_DANMAKU = {
    fever = { "街坊围观：老板颠勺都冒火星子了！", "同城热评：这手速建议申遗，排半小时值了！" },
    clapback = { "同城热搜：老板暴辣怼退白嫖网红，全街拍手叫好！", "街坊起哄：手艺硬气就是底气，给老板刷波好评！" },
    synergy = { "商圈热议：夜市口碑反哺创业流量，飞轮彻底转起来了！", "街坊点赞：这波风口词条叠满，铁板都在印钞票！" },
    vip_deed = { "深夜暖闻：有人在冷雨夜悄悄多打了一颗免单蛋。", "老街口碑：这盏暖黄小灯比写字楼的霓虹更暖人心。" },
}

--- 读取符合当前年份的奇葩整活客配置
---@param year integer
---@param cycleIdx integer
---@return table|nil
local function pickViralCustomerDef(year, cycleIdx)
    local sl = getEraSlicesData()
    local pool = {}
    if sl ~= nil and type(sl.viral_customers) == "table" then
        local orderList = type(sl.viral_customer_order) == "table" and sl.viral_customer_order or nil
        if orderList ~= nil then
            for _, vid in ipairs(orderList) do
                local vd = sl.viral_customers[vid]
                if type(vd) == "table" and year >= (tonumber(vd.minYear) or 2008) then
                    table.insert(pool, vd)
                end
            end
        else
            for _, vd in pairs(sl.viral_customers) do
                if type(vd) == "table" and year >= (tonumber(vd.minYear) or 2008) then
                    table.insert(pool, vd)
                end
            end
        end
    end
    if #pool == 0 then
        for _, vd in ipairs(FALLBACK_VIRAL_CUSTOMERS) do
            if year >= (tonumber(vd.minYear) or 2008) then
                table.insert(pool, vd)
            end
        end
    end
    if #pool == 0 then
        return nil
    end
    local idx = ((math.max(1, cycleIdx) - 1) % #pool) + 1
    return pool[idx]
end

--- 读取一条 <=20 字的年代街头热梗气泡
---@param year integer
---@param seedIdx integer
---@return string|nil
local function pickStreetWhisper(year, seedIdx)
    local sl = getEraSlicesData()
    if sl == nil or type(sl.street_whispers) ~= "table" then
        return nil
    end
    ---@type number
    local bestYear = 2015
    ---@type number
    local bestDiff = 9999.0
    for yk, list in pairs(sl.street_whispers) do
        if type(yk) == "number" and type(list) == "table" and #list > 0 then
            local diff = math.abs(year - yk)
            if diff < bestDiff then
                bestDiff = diff
                bestYear = yk
            end
        end
    end
    local pool = sl.street_whispers[bestYear]
    if type(pool) ~= "table" or #pool == 0 then
        return nil
    end
    local raw = pool[((math.max(1, seedIdx) - 1) % #pool) + 1]
    if type(raw) ~= "string" or raw == "" then
        return nil
    end
    return clampUtf8Bubble(raw, 20)
end

--- 读取一条同城热评 / 街坊起哄弹幕
---@param kind string
---@param seedIdx integer
---@return string
local function pickLiveDanmaku(kind, seedIdx)
    local sl = getEraSlicesData()
    local pool = (sl ~= nil and type(sl.live_crowd_danmaku) == "table" and type(sl.live_crowd_danmaku[kind]) == "table")
        and sl.live_crowd_danmaku[kind]
        or FALLBACK_LIVE_DANMAKU[kind]
        or FALLBACK_LIVE_DANMAKU.fever
    local idx = ((math.max(1, seedIdx) - 1) % #pool) + 1
    return tostring(pool[idx] or "街坊围观：老板这手艺绝了！")
end

--- 安全延迟加载 EraSynergyService（兼容并行开发顺序，零报错）
---@return table|nil
local function getEraSynergyService()
    if not synergySvcChecked_ then
        synergySvcChecked_ = true
        local okSyn, synMod = pcall(require, "core.EraSynergyService")
        if okSyn and type(synMod) == "table" then
            synergySvcCached_ = synMod
        end
    end
    return synergySvcCached_
end

--- 检查某项铁板「以做代说」事迹是否已触发过（幂等防重）
---@param state table|nil
---@param deedId string
---@return boolean
local function hasRecordedSilentDeed(state, deedId)
    if type(state) ~= "table" then
        return false
    end
    local flags = state.quests and state.quests.flags
    if type(flags) == "table" and flags["silent_deed_" .. deedId] == true then
        return true
    end
    local mem = state.memory
    local deeds = type(mem) == "table" and mem.receipt_deeds or nil
    if type(deeds) == "table" then
        if deeds[deedId] ~= nil then
            return true
        end
        for i = 1, #deeds do
            local d = deeds[i]
            if type(d) == "table" and (d.id == deedId or d.deed_id == deedId) then
                return true
            end
        end
    end
    return false
end

--- 安全计算当前铁板黄金火候区（支持蓝图树 crit_window_add 拓宽，默认保持 [0.62, 0.98] 兼容 Bot）
---@param state table
---@return number heatZoneMin, number heatZoneMax
local function getCritWindowRange(state)
    if not blueprintSvcChecked_ then
        blueprintSvcChecked_ = true
        local okBp, bpMod = pcall(require, "core.BlueprintTreeService")
        if okBp and type(bpMod) == "table" then
            blueprintSvcCached_ = bpMod
        end
    end
    local add = 0.0
    if blueprintSvcCached_ ~= nil and type(blueprintSvcCached_.GetBonus) == "function" then
        local okVal, val = pcall(blueprintSvcCached_.GetBonus, state, "crit_window_add")
        if okVal and type(val) == "number" and val > 0.0 then
            add = math.min(0.12, val)
        end
    end
    local minWin = math.max(0.50, CRIT_WINDOW_START - add)
    return minWin, CRIT_WINDOW_END
end

--- 查询当前是否开放 Lv2 升级与帮工招募（兼容 2015 / 2008 / 2020 / 2024 四条开局轨道）
---@param state table
---@return boolean
local function isLv2AndHelperUnlocked(state)
    return hasCompletedFirstNight(state)
        or QuestManager.IsActive(state, "MQ_07")
        or QuestManager.IsActive(state, "MQ08_07") or QuestManager.IsCompleted(state, "MQ08_06")
        or QuestManager.IsActive(state, "MQ20_07") or QuestManager.IsCompleted(state, "MQ20_06")
        or QuestManager.IsCompleted(state, "MQ24_07")
end

--- 查询当前是否开放 Lv3 夜市网红大排档升级
---@param state table
---@return boolean
local function isLv3StallUnlocked(state)
    return (QuestManager.IsCompleted(state, "MQ_07") and QuestManager.IsCompleted(state, "MQ_09"))
        or QuestManager.IsCompleted(state, "MQ08_09")
        or QuestManager.IsCompleted(state, "MQ20_08")
        or QuestManager.IsCompleted(state, "MQ24_08")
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
    self.cookStage_ = "idle"
    self.dishToppingDone_ = false
    self.dishSauceDone_ = false
    self.dishManualTopping_ = false
    self.dishManualSauce_ = false
    self.viralActionFulfilled_ = false
    self.regularSpawnCounter_ = 0
    self.viralCycleIdx_ = 0
    self.danmakuCursor_ = 0
    self.luGuaranteed2020Done_ = false
    self.pendingSilentDeedId_ = nil
    self.luCustomerActive_ = false
    self.feverTimer_ = 0.0
    self.feverActive_ = false
    self.lastArcSig_ = ""
    self.flipCooldown_ = 0.0
    self.flipBoostUsed_ = false
    self.spawnTimer_ = 1.0

    -- 若 VfxAudioManager 尚未绑定相机震动回调，自动桥接到 PlayerController
    if self.vfx_ ~= nil and self.player_ ~= nil
        and type(self.vfx_.SetCameraShakeHandler) == "function"
        and type(self.player_.TriggerScreenShake) == "function"
        and self.vfx_.cameraShakeHandler_ == nil then
        local playerRef = self.player_
        self.vfx_:SetCameraShakeHandler(function(intensity, duration)
            playerRef:TriggerScreenShake(intensity, duration)
        end)
    end
    self.mq06RainStarted_ = false
    self.mq2005RainStarted_ = false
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
    self.ambientWhisperTimer_ = 12.0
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

--- 往顶栏跑马灯推送同城热评 / 街坊起哄弹幕（仅非 Bot 游玩期触发）
---@param kind string "fever"|"clapback"|"red_slash"|"synergy"|"vip_deed"
---@param customText? string
function StallGameplay3DInstance:_emitLiveDanmaku(kind, customText)
    if isAutomatedBotRun() or type(self.ui_.onLiveDanmaku) ~= "function" then
        return
    end
    self.danmakuCursor_ = (self.danmakuCursor_ or 0) + 1
    local line = (type(customText) == "string" and customText ~= "") and customText or pickLiveDanmaku(kind, self.danmakuCursor_)
    pcall(self.ui_.onLiveDanmaku, kind, line)
end

--- 若该 NPC 有未演出的个人多幕剧场，则在空闲对话时直接拉起 3D 过肩剧场（仅非 Bot 模式）
---@param npcId string
---@return boolean opened
function StallGameplay3DInstance:_tryOpenNpcPersonalArc(npcId)
    if isAutomatedBotRun() or type(self.ui_.openNpcArc) ~= "function" then
        return false
    end
    if type(NarrativeTheaterService.GetPendingNpcArcSceneId) ~= "function" then
        return false
    end
    local pendingId = NarrativeTheaterService.GetPendingNpcArcSceneId(self.state_, npcId)
    if type(pendingId) ~= "string" or pendingId == "" then
        return false
    end
    local ok, shown = pcall(self.ui_.openNpcArc, npcId, pendingId)
    return ok and shown == true
end

--- 切入短暂对话特写视角
---@param lookX number
---@param lookZ number
function StallGameplay3DInstance:_enterBriefDialogue(lookX, lookZ)
    if self.player_ ~= nil then
        self.player_:LookAtPoint(lookX, lookZ)
        local curMode = self.player_:GetCameraMode()
        if curMode ~= "era_flyover" and curMode ~= "theater" then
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
            elseif QuestManager.IsActive(self.state_, "MQ08_01") then
                return "找老周打听08行情"
            elseif (not QuestManager.IsActive(self.state_, "MQ_02")) and canUseRescueSupply(self.state_) then
                return "向老周赊救济料"
            end
            return "和老周打招呼"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_01") then
                return "领取二手推车线索"
            elseif QuestManager.IsActive(self.state_, "MQ08_01") then
                return "领市场行情手抄本 + 现钞 ¥350"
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
            elseif QuestManager.IsActive(self.state_, "MQ08_02") then
                return "老城现钞采买食材"
            elseif QuestManager.IsActive(self.state_, "MQ20_03") then
                return "采买保供食材包"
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

    -- 4. 踩圈支起 Lv1 烤冷面摊 (MQ_04 / MQ08_03 / MQ20_04 / MQ24_07)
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
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ08_03") then
                return "支起实业小吃摊"
            elseif QuestManager.IsActive(self.state_, "MQ20_04") then
                return "支起社区保供摊"
            elseif QuestManager.IsActive(self.state_, "MQ24_07") then
                return "支起AI快闪体验摊"
            end
            return "支起烤冷面摊"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ08_03") then
                return "2008 实体档口原地开张"
            elseif QuestManager.IsActive(self.state_, "MQ20_04") then
                return "2020 便民保供出餐点"
            elseif QuestManager.IsActive(self.state_, "MQ24_07") then
                return "2024 情绪消费夜市快闪联动"
            end
            return "踩圈1秒或点击原地出摊"
        end,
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
            if not isLv3StallUnlocked(self.state_) then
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
            elseif QuestManager.IsActive(self.state_, "MQ20_03") then
                return "领2020保供通行证"
            elseif QuestManager.IsActive(self.state_, "MQ24_07") then
                return "对接AI快闪摊位"
            end
            return "与老陈交谈"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_03_01") then
                return "韧性大考 3 选 1 抉择"
            elseif QuestManager.IsActive(self.state_, "MQ20_03") then
                return "老陈协调便民保供与备货"
            elseif QuestManager.IsActive(self.state_, "MQ24_07") then
                return "2024 情绪消费夜市快闪联动"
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
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ08_05") then
                return "向梅姐学秘制配方"
            end
            return "找梅姐聊聊"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ08_05") then
                return "2008 实体高毛利秘制配方免费传授"
            end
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
            elseif QuestManager.IsActive(self.state_, "MQ20_01") then
                return "与苏念聊2020云毕业"
            end
            return "与苏念聊聊"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ_05_01") then
                return "十五载平行回信抉择"
            elseif QuestManager.IsActive(self.state_, "MQ20_01") then
                return "冷清南门 · 补拍2020云毕业照"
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

    -- 10. SQ_03 / MQ20_01 南门拱门留念合影点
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
        getLabel = function()
            if QuestManager.IsActive(self.state_, "MQ20_01") then
                return "补拍2020云毕业照"
            end
            return "毕业拱门合影"
        end,
        getSubLabel = function()
            if QuestManager.IsActive(self.state_, "MQ20_01") then
                return "与苏念在冷清南门定格2020青春"
            end
            return "与苏念定格2015青春留念"
        end,
        enabled = false,
        onTrigger = function()
            self:_onInteractSouthGatePhoto()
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
    local mq06Active = QuestManager.IsActive(st, "MQ_06")
    local mq0802Active = QuestManager.IsActive(st, "MQ08_02")
    local mq0802Done = QuestManager.IsCompleted(st, "MQ08_02")
    local mq2001Active = QuestManager.IsActive(st, "MQ20_01")
    local mq2003Active = QuestManager.IsActive(st, "MQ20_03")
    local mq2003Done = QuestManager.IsCompleted(st, "MQ20_03")
    local mq2005Active = QuestManager.IsActive(st, "MQ20_05")
    local mq2407Active = QuestManager.IsActive(st, "MQ24_07")
    local sq01Active = QuestManager.IsActive(st, "SQ_01")
    local sq03Active = QuestManager.IsActive(st, "SQ_03")

    if type(LifeDimensionService.SyncDistrictUnlocks) == "function" then
        LifeDimensionService.SyncDistrictUnlocks(st)
    end

    -- 严守任务阶段门禁：防止提前建 Lv1 或提前升 Lv2 导致软锁，同时兼容 2008 / 2015 / 2020 / 2024 四轨
    local stallBuilt = (b.stall_level or 0) >= 1
    local dqRainActive = QuestManager.IsActive(st, "DQ_RAIN_AWNING")
    local lv2Unlocked = isLv2AndHelperUnlocked(st)
    local canBuildLv1 = (not stallBuilt) and isLv1BuildQuestUnlocked(st)
    local needRainAwning = ((dqRainActive or mq2005Active) and stallBuilt and (not b.rain_awning_up))
        or ((mq06Active or st.world.weather == "rain") and stallBuilt and (b.stall_level == 1) and (not b.rain_awning_up))
    local canShowLv2Pad = stallBuilt and (b.stall_level == 1) and lv2Unlocked
    local canShowLv3Pad = stallBuilt and (b.stall_level == 2) and (b.has_parttime_helper == true)
        and isLv3StallUnlocked(st)
    local canShowLv4Pad = stallBuilt and (b.stall_level == 3)
    local helperCount = math.floor(GameState.SafeNum(b.helper_count, b.has_parttime_helper and 1 or 0))
    local maxHelpers = StallService.GetMaxHelpers(st)
    local canShowHelperPad = (b.stall_level >= 2) and (helperCount < maxHelpers) and lv2Unlocked
    local canUseSupply = QuestManager.IsCompleted(st, "MQ_02")
        or mq03Active
        or mq0802Active or mq0802Done
        or mq2003Active or mq2003Done
        or mq2407Active
        or stallBuilt
        or canUseRescueSupply(st)
    local canPhotoArch = sq03Active or mq2001Active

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
        inter:SetPointEnabled("LM_A1_photo", canPhotoArch)
    end

    if guide ~= nil then
        guide:SetRingVisible("ring_laozhou_cart", mq02Active)
        guide:SetRingVisible("ring_supply", mq03Active or mq0802Active or mq2003Active or (stallBuilt and (b.stall_stock or 0) <= 2) or canUseRescueSupply(st))
        guide:SetRingVisible("ring_stall_lv1", canBuildLv1)
        guide:SetRingVisible("ring_cook", stallBuilt)
        guide:SetRingVisible("ring_rain_awning", needRainAwning)
        guide:SetRingVisible("ring_stall_lv2", canShowLv2Pad)
        guide:SetRingVisible("ring_stall_lv3", canShowLv3Pad)
        guide:SetRingVisible("ring_stall_lv4", canShowLv4Pad)
        guide:SetRingVisible("ring_stall_helper", canShowHelperPad)
        guide:SetRingVisible("ring_sq03_arch", canPhotoArch)
    end

    if self.street_ ~= nil then
        self.street_:SetStallLevel(b.stall_level or 0)
        self.street_:SetLaoZhouCartVisible(not stallBuilt and not GameState.HasUnlockedProp(st, "Prop_Stall_BuildPad_Lv1"))
        self.street_:SetRainAwning(b.rain_awning_up == true)
        self.street_:SetCashboxVisual(b.stall_cashbox or 0.0)
        if type(self.street_.SyncDistrictUnlocks) == "function" and st.world and type(st.world.unlocked_districts) == "table" then
            self.street_:SyncDistrictUnlocks(st.world.unlocked_districts)
        end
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
        if type(self.player_.SetUnlockedDistricts) == "function" and st.world and type(st.world.unlocked_districts) == "table" then
            self.player_:SetUnlockedDistricts(st.world.unlocked_districts)
        end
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

    -- 2020 夜雨保供 (MQ20_05) 激活时若尚未下雨，自动切雨天营造夜雨保供氛围
    if mq2005Active then
        if not self.mq2005RainStarted_ then
            self:_startMq2005NightRain()
        end
    else
        self.mq2005RainStarted_ = false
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
    elseif QuestManager.IsActive(st, "MQ08_01") then
        local cashBefore = GameState.SafeNum(st.resources and st.resources.cash, 0.0)
        local out = QuestManager.Notify(st, "talk", "lao_zhou", 1)
        local cashAfter = GameState.SafeNum(st.resources and st.resources.cash, 0.0)
        local rewardDelta = cashAfter - cashBefore
        if rewardDelta < 350.0 then
            local topUp = math.floor((350.0 - math.max(0.0, rewardDelta)) + 0.5)
            st.resources.cash = cashAfter + topUp
        end
        GameState.SetFlag(st, "has_2008_market_notebook", true)
        self:_bubble("npc_lao_zhou", headPos, "08年金融海啸外贸大厂都在缩招，靠实体手艺站稳最踏实！这本市场行情手抄本和350现钞拿去进货。", "老周", "amber", 5.2)
        self:_floatText(headPos + Vector3(0.0, 0.35, 0.0), "行情手抄本 + 现钞 ¥350", "gold", 1.4)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_notice("获得【市场行情手抄本 + 现钞 ¥350】！去西南补给点现钞采货（西区老城已开放）！", 3.8)
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("talk_laozhou_mq0801")
    elseif QuestManager.IsActive(st, "MQ_02") then
        self:_bubble("npc_lao_zhou", headPos, "推车就在旁边，踩圈拿走干吧！", "老周", "amber", 3.5)
    elseif canUseRescueSupply(st) then
        local ok = self:ClaimRescueSupplyNow(headPos)
        if ok then
            self:_bubble("npc_lao_zhou", headPos, "手头紧啦？先赊你10份冷面料，赚了再说！", "老周", "green", 4.6)
        end
    else
        if self:_tryOpenNpcPersonalArc("lao_zhou") then
            return
        end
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
    local wasMq0802 = QuestManager.IsActive(st, "MQ08_02")
    local wasMq2003 = QuestManager.IsActive(st, "MQ20_03")
    local sq2020WasPending = isSq2020Step1Pending(st)
    local out = QuestManager.Notify(st, "interact_prop", "LM_B2_supply", 1)
    self:_handleQuestNotifyResults(out)
    local sq2020Step1Advanced = sq2020WasPending and (not isSq2020Step1Pending(st))

    if wasMq03 and QuestManager.IsCompleted(st, "MQ_03") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("老周赊了 10 份救济冷面料！快端回夜市建造圈支摊翻身！", 3.6)
    elseif wasMq0802 and QuestManager.IsCompleted(st, "MQ08_02") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("首批现钞进货完成！端箱回夜市建造圈支起 2008 实业小吃摊！", 3.6)
    elseif wasMq2003 and QuestManager.IsCompleted(st, "MQ20_03") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("2020 社区保供食材已备齐！前往夜市发光圈支起便民保供摊！", 3.6)
    elseif wasMq2003 and QuestManager.IsActive(st, "MQ20_03") then
        self:_notice("食材已备好！别忘了先找老陈领 2020 社区保供通行证！", 3.4)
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
    local wasMq0802 = QuestManager.IsActive(st, "MQ08_02")
    local wasMq2003 = QuestManager.IsActive(st, "MQ20_03")
    local sq2020WasPending = isSq2020Step1Pending(st)
    local out = QuestManager.Notify(st, "interact_prop", "LM_B2_supply", 1)
    self:_handleQuestNotifyResults(out)
    local sq2020Step1Advanced = sq2020WasPending and (not isSq2020Step1Pending(st))

    if wasMq03 and QuestManager.IsCompleted(st, "MQ_03") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("端着货箱走到夜市发光建造圈，踩圈支起烤冷面摊！", 3.5)
    elseif wasMq0802 and QuestManager.IsCompleted(st, "MQ08_02") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("老城现钞进货完成！端着货箱走到夜市建造圈支起 2008 实业摊！", 3.6)
    elseif wasMq2003 and QuestManager.IsCompleted(st, "MQ20_03") then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        self:_notice("2020 社区保供食材已备齐！走到夜市发光圈支起便民保供摊！", 3.6)
    elseif wasMq2003 and QuestManager.IsActive(st, "MQ20_03") then
        self:_notice("保供食材已采购！记得先找老陈领 2020 社区保供通行证！", 3.4)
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

--- 踩圈支起 Lv1 烤冷面摊（兼容 MQ_04 / MQ08_03 / MQ20_04 / MQ24_07）
---@return boolean ok, string msg
function StallGameplay3DInstance:_onBuildLv1Stall()
    local st = self.state_
    if not isLv1BuildQuestUnlocked(st) then
        local blockMsg = "请先去西南补给点采购 20 份冷面料，再回来踩圈支摊！"
        self:_notice(blockMsg, 2.8)
        return false, blockMsg
    end
    local wasMq0803 = QuestManager.IsActive(st, "MQ08_03")
    local wasMq2004 = QuestManager.IsActive(st, "MQ20_04")
    local wasMq2407 = QuestManager.IsActive(st, "MQ24_07")

    local ok, msg = StallService.BuildLv1Cart(st)
    if not ok then
        self:_notice(msg, 2.5)
        return false, msg
    end
    -- 2024 AI 情绪消费快闪摊跳过了进货前置，自动配齐 10 份体验物料确保不卡出餐
    if wasMq2407 and (st.buildings.stall_stock or 0) <= 0 then
        st.buildings.stall_stock = 10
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

    local buildFloat = "Lv1 烤冷面摊开张!"
    if wasMq0803 then
        buildFloat = "2008 实业小吃摊开张!"
    elseif wasMq2004 then
        buildFloat = "2020 社区保供摊开张!"
    elseif wasMq2407 then
        buildFloat = "2024 AI快闪体验摊开张!"
    end
    self:_floatText(stallPos + Vector3(0.0, 2.1, 0.0), buildFloat, "gold", 1.3)

    -- 隔壁梅姐头顶弹出 <=20 字教学气泡
    local meijieFallback = getNpcDataPos("mei_jie", false, -17.6, 10.5) + Vector3(0.0, 2.15, 0.0)
    local meijieHead = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("mei_jie")) or meijieFallback
    self:_bubble("npc_mei_jie", meijieHead, getNpcBubble("mei_jie", "greeting", "新来的？火别太猛，先烤焦边！"), "梅姐", "orange", 5.0)

    local out = QuestManager.Notify(st, "build", "stall_pad_lv1", 1)
    self:_handleQuestNotifyResults(out)

    if wasMq2004 and QuestManager.IsActive(st, "MQ20_04") then
        self:_notice("保供便民摊已支起！前往西区老城社区保供驿站送达首批保供单！", 3.6)
    elseif wasMq2407 then
        if QuestManager.IsCompleted(st, "MQ24_07") then
            self:_notice("AI 情绪消费快闪摊联动完成！回南门纪念碑迈向 2027 近未来！", 4.0)
        else
            self:_notice("AI 快闪体验摊已开张！再找陈小满或老陈完成快闪联动对接！", 3.6)
        end
    end

    -- 立即刷出首批 2 位顾客沿人行道走来排队，零冷场！
    self:_spawnNormalCustomer(false)
    self.spawnTimer_ = 1.6

    self:SyncFromState()
    self:_notifyChanged("build_lv1")
    return true, msg
end

--- 内部：获取当前有效单份烤制时长（含 night_owl 特质加成，Fever 加速直接作用在推进速率上保证进度不跳变）
---@return number cookDur
function StallGameplay3DInstance:_getEffectiveCookDuration()
    local st = self.state_
    local cookDur = StallService.GetCookDuration(st)
    if type(LifeDimensionService.HasTrait) == "function"
        and LifeDimensionService.HasTrait(st, "night_owl") then
        local hourNow = GameState.SafeNum(st.world and st.world.hour, 18.0)
        if hourNow >= 17.5 or hourNow < 4.0 then
            cookDur = math.max(0.45, cookDur / 1.20)
        end
    end
    return math.max(0.45, cookDur)
end

--- 查询当前烟火狂热（Fever）是否激活及剩余秒数
---@return boolean active, number remainingSec
function StallGameplay3DInstance:IsFeverActive()
    return self.feverActive_ == true and self.feverTimer_ > 0.0, self.feverTimer_
end

--- 解析队首 VIP 剧情熟客或奇葩整活客对应的铁板特供高亮提示
---@param front table|nil
---@return table|nil vipPrompt
function StallGameplay3DInstance:_resolveFrontVipPrompt(front)
    if type(front) ~= "table" then
        return nil
    end
    local st = self.state_
    local vipId = front.vipId or (type(front.order) == "table" and (front.order.vip_id or front.order.customer_id)) or nil
    if (front.isLinMo == true or vipId == "lin_mo") and (not hasRecordedSilentDeed(st, "linmo_free_egg")) then
        return {
            npcId = "lin_mo",
            actionKind = "topping",
            label = "多加一颗蛋 · 免单",
            subLabel = "余额 ¥11.4 · 悄悄多打一颗蛋",
            deedId = "linmo_free_egg",
        }
    end
    if vipId == "lu_zhiyuan" and (not hasRecordedSilentDeed(st, "lu_extra_spicy")) then
        return {
            npcId = "lu_zhiyuan",
            actionKind = "sauce",
            label = "狠刷两勺暴辣酱",
            subLabel = "被裁雨夜 · 辣椒呛出体面眼泪",
            deedId = "lu_extra_spicy",
        }
    end
    local vDef = front.viralDef or (type(front.order) == "table" and front.order.viral_def) or nil
    if type(vDef) == "table" and (not self.viralActionFulfilled_) then
        return {
            npcId = tostring(vDef.id or "viral"),
            viralId = tostring(vDef.id or "viral"),
            actionKind = tostring(vDef.actionKind or "sauce"),
            label = tostring(vDef.vipLabel or "特色手艺响应"),
            subLabel = tostring(vDef.vipSubLabel or "精准回应触发奇葩客豪赏"),
            deedId = vDef.deedId,
            viralDef = vDef,
        }
    end
    return nil
end

--- 读取当前已激活的时代词条盘连乘飞轮徽标（精确读取 stall_price_mult / flywheel_mult / mult_value）
---@return string|nil comboText, number mult
function StallGameplay3DInstance:_getActiveSynergyBadge()
    local syn = getEraSynergyService()
    if syn == nil then
        return nil, 1.0
    end
    local st = self.state_
    local mult = 1.0
    local headlineCombo = nil
    if type(syn.ComputeMultipliers) == "function" then
        local okM, mRes = pcall(syn.ComputeMultipliers, st)
        if okM and type(mRes) == "table" then
            local fw = tonumber(mRes.flywheel_mult) or 1.0
            local sp = tonumber(mRes.stall_price_mult) or 1.0
            local stf = tonumber(mRes.stall_traffic_mult) or 1.0
            mult = math.max(fw, sp, stf)
            if type(mRes.active_combos) == "table" and #mRes.active_combos > 0 then
                headlineCombo = mRes.active_combos[1]
            end
        end
    end
    if headlineCombo == nil and type(syn.GetActiveCombos) == "function" then
        local okC, combos = pcall(syn.GetActiveCombos, st)
        if okC and type(combos) == "table" and #combos > 0 then
            headlineCombo = combos[1]
        end
    end
    if type(headlineCombo) == "table" then
        local cname = tostring(headlineCombo.name or headlineCombo.title or "时代飞轮")
        local cm = tonumber(headlineCombo.mult_value or headlineCombo.mult or headlineCombo.multiplier) or mult
        if cm > 1.01 then
            return string.format("%s ×%.2f", cname, cm), math.max(mult, cm)
        end
    end
    if mult > 1.05 then
        return string.format("时代风口 ×%.2f", mult), mult
    end
    return nil, 1.0
end

--- 执行一次铁板「以做代说」无弹窗实操记录（零打断，改写人物记忆与毒舌账单）
---@param deedId string "linmo_free_egg"|"lu_extra_spicy"|"refuse_prefab"
---@param grillPos Vector3
function StallGameplay3DInstance:_triggerSilentCookingDeed(deedId, grillPos)
    local st = self.state_
    if hasRecordedSilentDeed(st, deedId) then
        return
    end
    local flags = ensureQuestFlags(st)
    flags["silent_deed_" .. deedId] = true
    self.pendingSilentDeedId_ = deedId

    local stallSvcAny = StallService --[[@as any]]
    if type(stallSvcAny.RecordSilentCookingDeed) == "function" then
        pcall(stallSvcAny.RecordSilentCookingDeed, st, deedId)
    end

    if self.vfx_ ~= nil then
        if type(self.vfx_.PlayCookingSfx) == "function" then
            self.vfx_:PlayCookingSfx("combo", 4, grillPos)
        end
        if type(self.vfx_.PlayUiSfx) == "function" then
            self.vfx_:PlayUiSfx("wax_seal")
        end
        if type(self.vfx_.SpawnSizzleVfx) == "function" then
            self.vfx_:SpawnSizzleVfx(grillPos, true)
        end
        if type(self.vfx_.TriggerScreenShake) == "function" then
            self.vfx_:TriggerScreenShake(0.08, 0.16)
        end
    end
    if self.player_ ~= nil and type(self.player_.TriggerSpatulaFlip) == "function" then
        self.player_:TriggerSpatulaFlip(true)
    end
    safeVibrate("medium")

    if deedId == "linmo_free_egg" then
        self:_floatText(grillPos + Vector3(0.0, 0.92, 0.0), "偷偷多打一颗蛋 · 免单!", "crit", 1.6)
        self:_notice("以做代说 · 看着林默余额 ¥11.4，你悄悄多打了一颗蛋并免了单。", 3.8)
        self:_emitLiveDanmaku("vip_deed")
    elseif deedId == "lu_extra_spicy" then
        self:_floatText(grillPos + Vector3(0.0, 0.92, 0.0), "两勺暴辣 · 体面落泪!", "crit", 1.6)
        self:_notice("以做代说 · 两勺暴辣下去，西装陆志远边擦眼泪边说辣椒太呛。", 3.8)
        self:_emitLiveDanmaku("vip_deed")
    elseif deedId == "refuse_prefab" then
        self:_floatText(grillPos + Vector3(0.0, 0.92, 0.0), "当面现磕鸡蛋 · 拒预制料!", "crit", 1.6)
        self:_notice("以做代说 · 当面现磕鲜蛋打脸暗访博主，全街口碑飙升！", 3.6)
        self:_emitLiveDanmaku("clapback")
    else
        self:_floatText(grillPos + Vector3(0.0, 0.92, 0.0), "手艺守底线!", "gold", 1.4)
    end
end

--- 2020 蓝棚保供台等外部入口直接召唤被裁西装陆志远来摊前排队
---@return boolean spawned
function StallGameplay3DInstance:Trigger2020LuZhiyuanVisit()
    local st = self.state_
    if (st.buildings.stall_level or 0) < 1 or self.luCustomerActive_ or hasRecordedSilentDeed(st, "lu_extra_spicy") then
        return false
    end
    local cid = self:SpawnVipCustomer("lu_zhiyuan", false)
    if cid ~= nil then
        self.luGuaranteed2020Done_ = true
        self:_notice("细雨夜，穿着湿透西装的陆志远正朝你的烤冷面摊走来…", 3.8)
        return true
    end
    return false
end

--- 生成剧情 VIP 熟客到摊前排队（支持 2015 林默 / 2020 被裁夜西装陆志远，供正常触发与 DevTimeConsole 共用）
---@param vipId "lin_mo"|"lu_zhiyuan"
---@param instant? boolean
---@return integer|nil customerId
function StallGameplay3DInstance:SpawnVipCustomer(vipId, instant)
    if self.npcs_ == nil then
        return nil
    end
    local st = self.state_
    local isLu = (vipId == "lu_zhiyuan")
    local order = StallService.RollCustomerOrder(st, {
        force_sku_id = isLu and "sku_egg" or "sku_deluxe",
        is_rush = false,
        customer_id = isLu and "lu_zhiyuan" or "lin_mo",
    })
    order.vip_id = isLu and "lu_zhiyuan" or "lin_mo"
    order.customer_id = order.vip_id
    order.is_lin_mo = not isLu
    order.patience = 60.0
    order.instant_at_slot = (instant == true)
    if isLu then
        order.short_label = "暴辣"
        order.sku_label = "暴辣烤冷面"
        order.price = 12
        order.price_text = "¥12"
    end
    local cid = self.npcs_:SpawnCustomer(order)
    if cid ~= nil then
        if isLu then
            self.luCustomerActive_ = true
        else
            self.linMoActive_ = true
            self.linMoRemaining_ = math.max(1, self.linMoRemaining_)
            self.linMoCustomerId_ = cid
        end
        self:_syncCustomerBubbles(self.player_ and self.player_:GetPosition() or nil)
    end
    return cid
end

--- 查询 3D 铁板世界空间弧形进度条与三拍子手感状态（供 WorldOverlay:SetGriddleArcState 与 HUD 消费）
---@return table arcState
function StallGameplay3DInstance:GetGriddleArcState()
    local st = self.state_
    local b = st and st.buildings or {}
    local stallBuilt = (b.stall_level or 0) >= 1
    local hasStock = (b.stall_stock or 0) > 0
    local front = self.npcs_ and self.npcs_:GetFrontCustomer() or nil
    local grillPos = (self.street_ and self.street_:GetGrillWorldPos()) or Vector3(-19.4, 1.35, 3.15)
    local critMin, critMax = getCritWindowRange(st)
    local curStreak = math.floor(GameState.SafeNum(st and st.stall and st.stall.crit_streak, 0))
    local vipPrompt = self:_resolveFrontVipPrompt(front)
    local synergyLabel = self:_getActiveSynergyBadge()

    local visible = self.inCookRing_ and stallBuilt and hasStock and (front ~= nil)
    local progress = 0.0
    local stage = "idle"
    if visible then
        local cookDur = self:_getEffectiveCookDuration()
        progress = math.max(0.0, math.min(1.0, self.cookElapsed_ / cookDur))
        if progress >= critMin or self.dishSauceDone_ or progress >= (SAUCE_STAGE_END - 0.02) then
            stage = "flip"
        elseif self.dishToppingDone_ or progress >= TOPPING_STAGE_END then
            stage = "sauce"
        else
            stage = "topping"
        end
    end
    self.cookStage_ = stage

    return {
        visible = visible,
        worldPos = grillPos,
        progress = progress,
        heatZoneMin = critMin,
        heatZoneMax = critMax,
        inGolden = visible and (progress >= critMin and progress <= critMax),
        stage = stage,
        toppingDone = self.dishToppingDone_ == true,
        sauceDone = self.dishSauceDone_ == true,
        combo = curStreak,
        feverTimer = self.feverTimer_,
        feverMax = FEVER_DURATION,
        feverActive = self.feverActive_ == true and self.feverTimer_ > 0.0,
        vipPrompt = visible and vipPrompt or nil,
        synergyLabel = synergyLabel,
    }
end

--- 内部：同步世界空间铁板弧形槽状态到 UI 桥接层（状态变化或强制刷新时派发）
---@param force? boolean
function StallGameplay3DInstance:_syncGriddleArcState(force)
    if type(self.ui_.onGriddleArcChanged) ~= "function" then
        return
    end
    local arc = self:GetGriddleArcState()
    local pBucket = math.floor((arc.progress or 0.0) * 100.0 + 0.5)
    local fBucket = math.floor((arc.feverTimer or 0.0) * 10.0 + 0.5)
    local vipSig = (type(arc.vipPrompt) == "table" and tostring(arc.vipPrompt.deedId or "")) or ""
    local sig = string.format("%s|%d|%s|%d|%d|%s", arc.visible and "1" or "0", pBucket, tostring(arc.stage), arc.combo or 0, fBucket, vipSig)
    if force or sig ~= self.lastArcSig_ then
        self.lastArcSig_ = sig
        pcall(self.ui_.onGriddleArcChanged, arc)
    end
end

--- 站在铁板烹饪圈时的自动推进逻辑（每帧由 InteractionSystem auto_cook 调用）
---@param dt number
---@return number progress, string|nil label, string|nil subLabel, number|nil goldenMin, number|nil goldenMax
function StallGameplay3DInstance:_onCookAutoTick(dt)
    local st = self.state_
    local b = st.buildings
    local grillPos = self.street_ and self.street_:GetGrillWorldPos() or Vector3(-19.4, 1.35, 3.15)

    -- 进烹饪圈后自动卸下货箱、切至 stall_work 近景视角并亮出右手铁铲
    if not self.inCookRing_ then
        self.inCookRing_ = true
        if st.world.carrying_box then
            st.world.carrying_box = false
            if self.player_ ~= nil then
                self.player_:SetCarryingBox(false)
            end
            self:_floatText(getPointVec3("stall_build_pad", -19.5, 3.0) + Vector3(0.0, 1.8, 0.0), "食材已卸货入摊!", "green", 1.0)
        end
        if self.player_ ~= nil then
            -- 站进铁板烹饪圈立即面向铁板炉头，彻底修复背对铁板烤冷面穿帮！
            self.player_:LookAtPoint(grillPos.x, grillPos.z)
            if type(self.player_.SetSpatulaVisible) == "function" then
                self.player_:SetSpatulaVisible(true)
            end
            if self.player_:GetCameraMode() == "explore" then
                self.player_:SetCameraMode("stall_work")
            end
        end
    end

    if (b.stall_stock or 0) <= 0 then
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self.dishToppingDone_ = false
        self.dishSauceDone_ = false
        self.dishManualTopping_ = false
        self.dishManualSauce_ = false
        self.viralActionFulfilled_ = false
        self:_removeBubble("grill_cook_prog")
        if self.vfx_ ~= nil and type(self.vfx_.SetGrillSizzleLoopActive) == "function" then
            self.vfx_:SetGrillSizzleLoopActive(false)
        end
        self:_syncGriddleArcState(false)
        return 0.0, "食材告急 · 补货", "点击立即选购冷面料", nil, nil
    end

    local front = self.npcs_ and self.npcs_:GetFrontCustomer() or nil
    if front == nil then
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self.dishToppingDone_ = false
        self.dishSauceDone_ = false
        self.dishManualTopping_ = false
        self.dishManualSauce_ = false
        self.viralActionFulfilled_ = false
        self:_removeBubble("grill_cook_prog")
        if self.vfx_ ~= nil and type(self.vfx_.SetGrillSizzleLoopActive) == "function" then
            self.vfx_:SetGrillSizzleLoopActive(false)
        end
        self:_syncGriddleArcState(false)
        return 0.0, "热锅待客中", string.format("库存 %d 份 · 顾客正走来", math.floor(b.stall_stock or 0)), nil, nil
    end

    if self.vfx_ ~= nil and type(self.vfx_.SetGrillSizzleLoopActive) == "function" then
        self.vfx_:SetGrillSizzleLoopActive(true, grillPos)
    end

    local cookDur = self:_getEffectiveCookDuration()
    local speedMult = (self.feverActive_ and self.feverTimer_ > 0.0) and FEVER_SPEED_MULT or 1.0
    self.cookElapsed_ = self.cookElapsed_ + dt * speedMult
    local progress = math.min(1.0, self.cookElapsed_ / cookDur)
    local critMin, critMax = getCritWindowRange(st)

    local inCrit = (progress >= critMin and progress <= critMax)
    local stageHint = "铁板滋滋烤制中..."
    if inCrit then
        stageHint = self.feverActive_ and "烟火狂热 · 翻面双倍暴击!" or "火候正好！快点翻面出锅！"
    elseif self.dishSauceDone_ or progress >= (SAUCE_STAGE_END - 0.02) then
        stageHint = "酱香起泡 · 准备翻面!"
    elseif self.dishToppingDone_ or progress >= TOPPING_STAGE_END then
        stageHint = "蛋液定型 · 可刷秘制酱!"
    end

    self:_bubble(
        "grill_cook_prog",
        grillPos + Vector3(0.0, 0.85, 0.0),
        stageHint,
        inCrit and (self.feverActive_ and "狂热" or "暴击") or "烤制",
        inCrit and "amber" or "stall",
        nil,
        progress
    )

    if self.cookElapsed_ >= cookDur then
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self.dishToppingDone_ = false
        self.dishSauceDone_ = false
        self:_removeBubble("grill_cook_prog")
        self:_serveFrontCustomer(false)
        self:_syncGriddleArcState(true)
        return 0.0, "翻面出锅", "出餐成功！", nil, nil
    end

    self:_syncGriddleArcState(false)

    local curStreak = math.floor(GameState.SafeNum(st.stall and st.stall.crit_streak, 0))
    local streakTag = (curStreak >= 1) and string.format(" · 连击x%d", curStreak) or ""
    local feverTag = (self.feverActive_ and self.feverTimer_ > 0.0)
        and string.format(" · 狂热%.0fs", math.ceil(self.feverTimer_))
        or ""
    if inCrit then
        local mainLbl = (curStreak >= 1)
            and string.format("翻面暴击 · 连击x%d", curStreak + 1)
            or "翻面暴击"
        local critSub = self.feverActive_
            and ("烟火狂热 · 双倍焦香暴击" .. feverTag)
            or ("黄金火候 · 售价+30%" .. streakTag)
        return progress, mainLbl, critSub, critMin, critMax
    end
    if self.flipBoostUsed_ or progress >= FLIP_PRE_CRIT_CAP then
        return progress, "翻面出锅", "等待金色靶区翻面" .. streakTag .. feverTag, critMin, critMax
    end
    return progress, "翻面撒酱", string.format("点1次提温 · 库存%d份%s%s", math.floor(b.stall_stock or 0), streakTag, feverTag), critMin, critMax
end

--- 离开铁板烹饪圈时复位进度、连击、铁铲、音效循环与视角
function StallGameplay3DInstance:_onLeaveCookRing()
    self.inCookRing_ = false
    self.cookElapsed_ = 0.0
    self.flipBoostUsed_ = false
    self.dishToppingDone_ = false
    self.dishSauceDone_ = false
    self.dishManualTopping_ = false
    self.dishManualSauce_ = false
    self.viralActionFulfilled_ = false
    self.cookStage_ = "idle"
    if self.state_ ~= nil and type(self.state_.stall) == "table" then
        self.state_.stall.crit_streak = 0
    end
    self:_removeBubble("grill_cook_prog")
    if self.vfx_ ~= nil and type(self.vfx_.SetGrillSizzleLoopActive) == "function" then
        self.vfx_:SetGrillSizzleLoopActive(false)
    end
    if self.player_ ~= nil then
        if type(self.player_.SetSpatulaVisible) == "function" then
            self.player_:SetSpatulaVisible(false)
        end
        if self.player_:GetCameraMode() == "stall_work" then
            self.player_:SetCameraMode("explore")
        end
    end
    self:_syncGriddleArcState(true)
end

--- 三拍子手艺交互入口（"topping"=加蛋加肠 / "sauce"=秘制刷酱 / "flip"=翻面出锅 / "auto"=单键兼容与 Bot 路径）
---@param actionKind? "topping"|"sauce"|"flip"|"auto"
---@return boolean triggered
function StallGameplay3DInstance:TriggerCookAction(actionKind)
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

    -- 0.40s 防连点冷却，彻底堵死 0.1s 连点跳过烤制漏洞（保持 bot_edge_ui C1 契约）
    if self.flipCooldown_ > 0.0 then
        return false
    end

    local kind = actionKind or "auto"
    local grillPos = self.street_ and self.street_:GetGrillWorldPos() or Vector3(-19.4, 1.35, 3.15)
    if self.player_ ~= nil then
        self.player_:LookAtPoint(grillPos.x, grillPos.z)
    end
    local cookDur = self:_getEffectiveCookDuration()
    local progress = self.cookElapsed_ / cookDur
    local critMin, critMax = getCritWindowRange(st)
    local curStreak = math.floor(GameState.SafeNum(st.stall and st.stall.crit_streak, 0))
    local inFever = self.feverActive_ and (self.feverTimer_ > 0.0)

    -- 1. 显式第一拍：加蛋加肠（全程窗口响应林默免单加蛋 & 2018 预制料暗访打假；常规加料挂 +10% 匠心小费）
    local vipPrompt = self:_resolveFrontVipPrompt(front)
    if kind == "topping" then
        local isVipLinMoEgg = (vipPrompt ~= nil and vipPrompt.deedId == "linmo_free_egg")
        if isVipLinMoEgg then
            self.flipCooldown_ = FLIP_COOLDOWN
            self.dishToppingDone_ = true
            self.dishManualTopping_ = true
            -- 放宽林默加蛋免单至全程火候窗口：若已进入黄金区绝不倒退进度！
            if progress < FLIP_PRE_CRIT_CAP then
                self.cookElapsed_ = math.min(cookDur * FLIP_PRE_CRIT_CAP, math.max(self.cookElapsed_ + cookDur * 0.22, cookDur * TOPPING_STAGE_END))
            end
            self:_triggerSilentCookingDeed("linmo_free_egg", grillPos)
            self:_syncGriddleArcState(true)
            return true
        end
        local isViralTopping = (vipPrompt ~= nil and vipPrompt.viralId ~= nil and vipPrompt.actionKind == "topping")
        if isViralTopping and vipPrompt ~= nil then
            self.flipCooldown_ = FLIP_COOLDOWN
            self.dishToppingDone_ = true
            self.dishManualTopping_ = true
            self.viralActionFulfilled_ = true
            if progress < FLIP_PRE_CRIT_CAP then
                self.cookElapsed_ = math.min(cookDur * FLIP_PRE_CRIT_CAP, math.max(self.cookElapsed_ + cookDur * 0.22, cookDur * TOPPING_STAGE_END))
            end
            local deedKey = vipPrompt.deedId
            if type(deedKey) == "string" and deedKey ~= "" then
                self:_triggerSilentCookingDeed(deedKey, grillPos)
            else
                self:_floatText(grillPos + Vector3(0.0, 0.82, 0.0), "当面现做 · 匠心拉满!", "crit", 1.2)
            end
            self:_syncGriddleArcState(true)
            return true
        end
        if progress >= critMin then
            self:_floatText(grillPos + Vector3(0.0, 0.72, 0.0), "火候已足 · 快点翻面出锅!", "amber", 0.75)
            return false
        end
        if self.dishToppingDone_ or progress >= FLIP_PRE_CRIT_CAP then
            self.flipCooldown_ = FLIP_COOLDOWN
            self:_floatText(grillPos + Vector3(0.0, 0.72, 0.0), "已加蛋加肠 · 下一步刷酱!", "orange", 0.7)
            return false
        end
        self.flipCooldown_ = FLIP_COOLDOWN
        self.dishToppingDone_ = true
        self.dishManualTopping_ = true
        self.cookElapsed_ = math.min(cookDur * FLIP_PRE_CRIT_CAP, math.max(self.cookElapsed_ + cookDur * 0.22, cookDur * TOPPING_STAGE_END))
        if self.vfx_ ~= nil then
            if type(self.vfx_.PlayCookingSfx) == "function" then
                self.vfx_:PlayCookingSfx("topping", curStreak, grillPos)
            else
                self.vfx_:PlaySizzle(grillPos)
            end
            if type(self.vfx_.SpawnSizzleVfx) == "function" then
                self.vfx_:SpawnSizzleVfx(grillPos, false)
            end
        end
        if self.player_ ~= nil and type(self.player_.TriggerSpatulaFlip) == "function" then
            self.player_:TriggerSpatulaFlip(inFever)
        end
        safeVibrate("light")
        self:_floatText(grillPos + Vector3(0.0, 0.72, 0.0), "加蛋加肠 · 匠心小费+10%!", "orange", 0.85)
        self:_syncGriddleArcState(true)
        return true
    end

    -- 2. 显式第二拍：秘制刷酱（全程窗口响应陆志远暴辣酱 & 蹭吃网红暴辣回怼 / 失恋三倍醋；常规刷酱挂 +10% 秘酱小费）
    if kind == "sauce" then
        local isVipLuSpicy = (vipPrompt ~= nil and vipPrompt.deedId == "lu_extra_spicy")
        if isVipLuSpicy then
            self.flipCooldown_ = FLIP_COOLDOWN
            self.dishSauceDone_ = true
            self.dishManualSauce_ = true
            self.flipBoostUsed_ = true
            if progress < FLIP_PRE_CRIT_CAP then
                self.cookElapsed_ = math.min(cookDur * FLIP_PRE_CRIT_CAP, math.max(self.cookElapsed_ + cookDur * 0.24, cookDur * SAUCE_STAGE_END))
            end
            self:_triggerSilentCookingDeed("lu_extra_spicy", grillPos)
            self:_syncGriddleArcState(true)
            return true
        end
        local isViralSauce = (vipPrompt ~= nil and vipPrompt.viralId ~= nil and vipPrompt.actionKind == "sauce")
        if isViralSauce and vipPrompt ~= nil then
            self.flipCooldown_ = FLIP_COOLDOWN
            self.dishSauceDone_ = true
            self.dishManualSauce_ = true
            self.flipBoostUsed_ = true
            self.viralActionFulfilled_ = true
            if progress < FLIP_PRE_CRIT_CAP then
                self.cookElapsed_ = math.min(cookDur * FLIP_PRE_CRIT_CAP, math.max(self.cookElapsed_ + cookDur * 0.24, cookDur * SAUCE_STAGE_END))
            end
            if self.vfx_ ~= nil then
                if type(self.vfx_.PlayCookingSfx) == "function" then
                    self.vfx_:PlayCookingSfx("sauce", curStreak + 2, grillPos)
                end
                if type(self.vfx_.SpawnSizzleVfx) == "function" then
                    self.vfx_:SpawnSizzleVfx(grillPos, true)
                end
            end
            if self.player_ ~= nil and type(self.player_.TriggerSpatulaFlip) == "function" then
                self.player_:TriggerSpatulaFlip(true)
            end
            safeVibrate("medium")
            local vLbl = (vipPrompt.viralId == "influencer_freeloader") and "狠刷魔鬼辣 · 拒绝白嫖!" or "三倍老陈醋 · 暖胃直击!"
            self:_floatText(grillPos + Vector3(0.0, 0.85, 0.0), vLbl, "crit", 1.2)
            self:_syncGriddleArcState(true)
            return true
        end
        if progress >= critMin then
            self:_floatText(grillPos + Vector3(0.0, 0.72, 0.0), "火候已足 · 快点翻面出锅!", "amber", 0.75)
            return false
        end
        if self.dishSauceDone_ or progress >= FLIP_PRE_CRIT_CAP then
            self.flipCooldown_ = FLIP_COOLDOWN
            self:_floatText(grillPos + Vector3(0.0, 0.72, 0.0), "酱香十足 · 等金色靶区翻面!", "amber", 0.7)
            return false
        end
        self.flipCooldown_ = FLIP_COOLDOWN
        self.dishSauceDone_ = true
        self.dishManualSauce_ = true
        self.flipBoostUsed_ = true
        self.cookElapsed_ = math.min(cookDur * FLIP_PRE_CRIT_CAP, math.max(self.cookElapsed_ + cookDur * 0.24, cookDur * SAUCE_STAGE_END))
        if self.vfx_ ~= nil then
            if type(self.vfx_.PlayCookingSfx) == "function" then
                self.vfx_:PlayCookingSfx("sauce", curStreak, grillPos)
            else
                self.vfx_:PlaySizzle(grillPos)
            end
            if type(self.vfx_.SpawnSizzleVfx) == "function" then
                self.vfx_:SpawnSizzleVfx(grillPos, inFever)
            end
        end
        if self.player_ ~= nil and type(self.player_.TriggerSpatulaFlip) == "function" then
            self.player_:TriggerSpatulaFlip(inFever)
        end
        safeVibrate("light")
        self:_floatText(grillPos + Vector3(0.0, 0.72, 0.0), "秘制刷酱 · 秘酱小费+10%!", "amber", 0.85)
        self:_syncGriddleArcState(true)
        return true
    end

    -- 3. 翻面出锅 / 单键 auto：黄金火候区 (62%–98%) 触发完美暴击出餐 + 45ms 顿帧 + 微震屏 + 铁铲翻飞
    if progress >= critMin and progress <= critMax then
        self.flipCooldown_ = FLIP_COOLDOWN
        local nextStreak = curStreak + 1
        local feverOrHot = inFever or (nextStreak >= FEVER_COMBO_THRESHOLD)
        if self.vfx_ ~= nil then
            if type(self.vfx_.PlayCookingSfx) == "function" then
                self.vfx_:PlayCookingSfx("flip", nextStreak, grillPos)
                self.vfx_:PlayCookingSfx("combo", nextStreak, grillPos)
            else
                self.vfx_:PlaySizzle(grillPos)
            end
            if type(self.vfx_.SpawnSizzleVfx) == "function" then
                self.vfx_:SpawnSizzleVfx(grillPos, feverOrHot)
            end
            if type(self.vfx_.TriggerHitstop) == "function" then
                self.vfx_:TriggerHitstop(HITSTOP_PERFECT_FLIP)
            end
            if type(self.vfx_.TriggerScreenShake) == "function" then
                self.vfx_:TriggerScreenShake(feverOrHot and 0.11 or 0.06, 0.14)
            end
        end
        if self.player_ ~= nil and type(self.player_.TriggerSpatulaFlip) == "function" then
            self.player_:TriggerSpatulaFlip(feverOrHot)
        end
        safeVibrate(feverOrHot and "medium" or "light")
        self.cookElapsed_ = 0.0
        self.flipBoostUsed_ = false
        self.dishToppingDone_ = false
        self.dishSauceDone_ = false
        self:_removeBubble("grill_cook_prog")
        self:_serveFrontCustomer(true)
        self:_syncGriddleArcState(true)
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
    local sfxKind = "topping"
    if not self.dishToppingDone_ then
        self.dishToppingDone_ = true
        sfxKind = "topping"
    else
        self.dishSauceDone_ = true
        sfxKind = "sauce"
    end
    if self.vfx_ ~= nil then
        if type(self.vfx_.PlayCookingSfx) == "function" then
            self.vfx_:PlayCookingSfx(sfxKind, curStreak, grillPos)
        else
            self.vfx_:PlaySizzle(grillPos)
        end
        if type(self.vfx_.SpawnSizzleVfx) == "function" then
            self.vfx_:SpawnSizzleVfx(grillPos, false)
        end
    end
    if self.player_ ~= nil and type(self.player_.TriggerSpatulaFlip) == "function" then
        self.player_:TriggerSpatulaFlip(inFever)
    end
    safeVibrate("light")

    local capElapsed = cookDur * FLIP_PRE_CRIT_CAP
    self.cookElapsed_ = math.min(capElapsed, self.cookElapsed_ + cookDur * FLIP_SPEED_BOOST)
    self:_floatText(grillPos + Vector3(0.0, 0.7, 0.0), "翻面加速!", "orange", 0.65)
    self:_syncGriddleArcState(true)
    return true
end

--- 玩家点击右下 [翻面撒酱] 大按钮（兼容既有接口与全部自动化 Bot）
---@return boolean triggered
function StallGameplay3DInstance:TriggerFlipCrit()
    return self:TriggerCookAction("auto")
end

--- 执行一次队首顾客出餐（兼容普通排队、林默 5 份加急双蛋批单与 15 秒烟火狂热双倍暴击）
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

    -- 三拍子手艺真盈利闭环：加料(+10%) + 刷酱(+10%) + 三拍满配完美翻面额外(+15%)
    local hadManualTop = self.dishManualTopping_ == true
    local hadManualSauce = self.dishManualSauce_ == true
    local isFullCraftCrit = hadManualTop and hadManualSauce and isCrit
    local craftRate = (hadManualTop and 0.10 or 0.0) + (hadManualSauce and 0.10 or 0.0) + (isFullCraftCrit and 0.15 or 0.0)
    local craftBonus = 0
    if craftRate > 0.0 then
        local baseRev = math.max(8.0, tonumber(res.revenue) or tonumber(order and order.price) or 10.0)
        craftBonus = math.max(1, math.floor(baseRev * craftRate + 0.5))
        st.resources.cash = (st.resources.cash or 0.0) + craftBonus
        st.buildings.stall_cashbox = (st.buildings.stall_cashbox or 0.0) + craftBonus
        st.buildings.stall_today_revenue = (st.buildings.stall_today_revenue or 0.0) + craftBonus
        if type(st.stall) == "table" then
            st.stall.total_profit = (st.stall.total_profit or 0.0) + craftBonus
        end
        res.cashbox_total = st.buildings.stall_cashbox
        res.revenue = (res.revenue or 0.0) + craftBonus
        res.revenue_text = GameState.FormatMoney(res.revenue, { with_sign = true })
    end

    -- 15 秒「烟火狂热 Fever」双倍焦香暴击加成
    local wasFever = self.feverActive_ and (self.feverTimer_ > 0.0)
    local feverDoubleApplied = false
    if isCrit and wasFever and (tonumber(res.crit_bonus) or 0.0) > 0.0 then
        local extra = math.floor((tonumber(res.crit_bonus) or 0.0) + 0.5)
        if extra > 0 then
            st.resources.cash = (st.resources.cash or 0.0) + extra
            st.buildings.stall_cashbox = (st.buildings.stall_cashbox or 0.0) + extra
            st.buildings.stall_today_revenue = (st.buildings.stall_today_revenue or 0.0) + extra
            if type(st.stall) == "table" then
                st.stall.total_profit = (st.stall.total_profit or 0.0) + extra
            end
            res.cashbox_total = st.buildings.stall_cashbox
            res.revenue = (res.revenue or 0.0) + extra
            res.revenue_text = GameState.FormatMoney(res.revenue, { with_sign = true })
            feverDoubleApplied = true
        end
    end

    -- 3+ 连击点燃或刷新 15 秒「烟火狂热」高潮段
    local streakNow = math.floor(tonumber(res.crit_streak) or 0)
    local justTriggeredFever = false
    if isCrit and streakNow >= FEVER_COMBO_THRESHOLD then
        justTriggeredFever = not self.feverActive_
        self.feverTimer_ = FEVER_DURATION
        self.feverActive_ = true
        if self.vfx_ ~= nil and type(self.vfx_.SetFeverMode) == "function" then
            self.vfx_:SetFeverMode(true)
        end
    end

    -- 视觉与音效反馈：金币粒子 + 扫码入账声 + 狂热爆发 + 飘字 + 钱箱堆高
    if self.vfx_ ~= nil then
        local goldenJuice = isCrit and (wasFever or self.feverActive_ or streakNow >= FEVER_COMBO_THRESHOLD)
        if type(self.vfx_.SpawnCoinVfx) == "function" then
            self.vfx_:SpawnCoinVfx(popPos, goldenJuice)
        else
            self.vfx_:PlayCoinBurst(popPos)
        end
        if type(self.vfx_.PlayCookingSfx) == "function" then
            self.vfx_:PlayCookingSfx("pay_chime", streakNow, popPos)
        end
        if isCrit then
            if type(self.vfx_.SpawnSizzleVfx) == "function" then
                self.vfx_:SpawnSizzleVfx(self.street_ and self.street_:GetGrillWorldPos() or popPos, goldenJuice)
            else
                self.vfx_:PlaySizzle(self.street_ and self.street_:GetGrillWorldPos() or popPos)
            end
            if streakNow >= FEVER_COMBO_THRESHOLD then
                self.vfx_:PlayCoinBurst(popPos + Vector3(0.0, 0.35, 0.0))
            end
        end
        if justTriggeredFever then
            if type(self.vfx_.PlayCookingSfx) == "function" then
                self.vfx_:PlayCookingSfx("fever_burst", streakNow, popPos)
            end
            if type(self.vfx_.TriggerScreenShake) == "function" then
                self.vfx_:TriggerScreenShake(0.13, 0.24)
            end
        end
    end
    if self.street_ ~= nil then
        self.street_:SetCashboxVisual(res.cashbox_total)
    end
    safeVibrate((streakNow >= FEVER_COMBO_THRESHOLD) and "medium" or "light")

    local floatStr
    if isFullCraftCrit then
        floatStr = "全手艺完美出锅! " .. res.revenue_text
    elseif feverDoubleApplied then
        floatStr = "狂热双倍暴击! " .. res.revenue_text
    elseif res.streak_label ~= nil and res.streak_label ~= "" then
        floatStr = string.format("%s! %s", res.streak_label, res.revenue_text)
    elseif isCrit then
        floatStr = "暴击 " .. res.revenue_text
    else
        floatStr = res.revenue_text
    end
    self:_floatText(popPos, floatStr, (isCrit or isFullCraftCrit) and "crit" or "gold", (streakNow >= 2 or feverDoubleApplied or isFullCraftCrit) and 1.35 or 1.05)

    if justTriggeredFever then
        self:_floatText(popPos + Vector3(0.0, 0.52, 0.0), "烟火狂热 15s!", "crit", 1.45)
        self:_notice("烟火狂热 15 秒！铁板提速 45% · 焦香暴击翻倍！", 3.4)
        self:_emitLiveDanmaku("fever")
    elseif isFullCraftCrit then
        self:_emitLiveDanmaku("fever")
    end

    -- 时代风口词条盘连乘飞轮飘字反馈（如「烟火流量飞轮 ×1.65!」）
    local synBadge, synMult = self:_getActiveSynergyBadge()
    if synBadge ~= nil and synMult > 1.05 then
        self:_floatText(popPos + Vector3(0.0, 0.85, 0.0), synBadge .. "!", "blue", 1.25)
        if isCrit then
            self:_emitLiveDanmaku("synergy")
        end
    end

    -- 奇葩整活客出餐兑现（网红暴辣回怼 / 失恋三倍老醋 / 大胃王满配 / 暗访现磕鸡蛋）
    local vDef = front.viralDef or (type(order) == "table" and order.viral_def) or nil
    if type(vDef) == "table" then
        local vKind = tostring(vDef.actionKind or "sauce")
        local vMatched = self.viralActionFulfilled_
            or (vKind == "all" and (isFullCraftCrit or isCrit))
            or (vKind == "topping" and hadManualTop)
            or (vKind == "sauce" and hadManualSauce)
        if vMatched then
            local rew = type(vDef.reward) == "table" and vDef.reward or {}
            local rCash = math.floor(tonumber(rew.cash) or 0)
            local rRep = math.floor(tonumber(rew.reputation or rew.rep) or 0)
            local rMood = math.floor(tonumber(rew.mood) or 0)
            if rCash > 0 then
                st.resources.cash = (st.resources.cash or 0.0) + rCash
                st.buildings.stall_cashbox = (st.buildings.stall_cashbox or 0.0) + rCash
                st.buildings.stall_today_revenue = (st.buildings.stall_today_revenue or 0.0) + rCash
                if type(st.stall) == "table" then
                    st.stall.total_profit = (st.stall.total_profit or 0.0) + rCash
                end
            end
            if rRep > 0 then
                st.resources.reputation = (st.resources.reputation or 0.0) + rRep
            end
            if rMood > 0 then
                st.resources.mood = GameState.Clamp((st.resources.mood or 70.0) + rMood, 0.0, 100.0)
            end
            if self.street_ ~= nil then
                self.street_:SetCashboxVisual(st.buildings.stall_cashbox or 0.0)
            end
            local vFloat = tostring(vDef.floatText or ("奇葩客豪赏 +¥" .. tostring(rCash)))
            self:_floatText(popPos + Vector3(0.0, 1.12, 0.0), vFloat, "crit", 1.65)
            local vBub = clampUtf8Bubble(vDef.successBubble or "这手艺绝了!", 20)
            self:_bubble("viral_done_" .. tostring(front.id), popPos, vBub, tostring(vDef.shortName or "整活客"), "amber", 3.6)
            self:_emitLiveDanmaku(tostring(vDef.danmakuKind or "clapback"))
            if type(vDef.deedId) == "string" and vDef.deedId ~= "" and not hasRecordedSilentDeed(st, vDef.deedId) then
                self:_triggerSilentCookingDeed(vDef.deedId, self.street_ and self.street_:GetGrillWorldPos() or popPos)
            end
        end
    end

    self.dishManualTopping_ = false
    self.dishManualSauce_ = false
    self.viralActionFulfilled_ = false

    -- 顾客出队逻辑：林默加急单做完第 5 份再离场，普通/VIP 顾客做完即离场
    if front.vipId == "lu_zhiyuan" then
        self.luCustomerActive_ = false
    end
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

    -- 铁板「以做代说」事迹递餐落地回调（安全派发给 main.lua 衔接极简剧情回响）
    local completedDeed = self.pendingSilentDeedId_
    self.pendingSilentDeedId_ = nil
    if completedDeed ~= nil and type(self.ui_.onSilentCookingDeed) == "function" then
        pcall(self.ui_.onSilentCookingDeed, completedDeed, {
            npcId = front.vipId or (front.isLinMo and "lin_mo" or nil),
            worldPos = popPos,
        })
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

--- MQ20_05 启动：2020 夜雨保供自动切雨天营造夜雨保供氛围并补客流
function StallGameplay3DInstance:_startMq2005NightRain()
    if self.mq2005RainStarted_ then
        return
    end
    self.mq2005RainStarted_ = true

    local st = self.state_
    if st.world.weather ~= "rain" then
        TimeCycleManager.SetWeather(st, "rain")
        if self.atmosphere_ ~= nil then
            self.atmosphere_:SetWeather("rain")
        end
        if self.vfx_ ~= nil then
            self.vfx_:SetRainActive(true)
        end
    end
    if (st.buildings.stall_level or 0) >= 1 and self.npcs_ ~= nil and self.npcs_:GetActiveCustomerCount() < 2 then
        self:_spawnNormalCustomer(false)
    end
    if st.buildings.rain_awning_up then
        self:_notice("2020 夜雨保供进行中！继续平价出餐完成 5 份保供单！", 4.0)
    else
        self:_notice("2020 夜雨袭来！快去摊北侧拉起防雨棚，并坚持平价保供 5 单！", 4.2)
    end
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
        local wasMq2005 = QuestManager.IsActive(st, "MQ20_05")
        local out = QuestManager.Notify(st, "interact_prop", "stall_rain_switch", 1)
        self:_handleQuestNotifyResults(out)
        if wasDqRain and not QuestManager.IsActive(st, "DQ_RAIN_AWNING")
            and not QuestManager.IsActive(st, "MQ_06")
            and not QuestManager.IsActive(st, "MQ20_05") then
            TimeCycleManager.SetWeather(st, "clear")
            if self.atmosphere_ ~= nil then
                self.atmosphere_:SetWeather("clear")
            end
            if self.vfx_ ~= nil then
                self.vfx_:SetRainActive(false)
            end
        elseif wasMq2005 and QuestManager.IsActive(st, "MQ20_05") then
            self:_notice("防雨棚已稳稳撑起！继续出餐完成 5 份 2020 平价保供单！", 3.6)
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

--- MQ_06 / MQ08_04 / MQ20_05 完成（含超时兜底）：停雨、触发首夜日结并解封启动金（不低于 ¥14,800）
---@param sourceQuestId? string
function StallGameplay3DInstance:_triggerFirstNightSettlement(sourceQuestId)
    local st = self.state_
    self.mq06RainStarted_ = false
    self.mq2005RainStarted_ = false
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

    local isTrack2008 = (sourceQuestId == "MQ08_04") or (st.story_track == "era_cash_physical")
    local isTrack2020 = (sourceQuestId == "MQ20_05") or (st.story_track == "era_traffic_resilience")

    local report = TimeCycleManager.FinishDay(st, {
        unlock_graduation_savings = true,
        next_hour = 18.0,
    })

    -- 2008 / 2020 首阶段启动金兜底：确保现金不低于 ¥14,800（满足后续 Lv2+帮工/轻资产 101 需求，不卡经济）
    if (isTrack2008 or isTrack2020) and GameState.SafeNum(st.resources and st.resources.cash, 0.0) < 14800.0 then
        local extraTopUp = math.floor(14800.0 - GameState.SafeNum(st.resources and st.resources.cash, 0.0) + 0.5)
        if extraTopUp > 0 then
            st.resources.cash = st.resources.cash + extraTopUp
            report.graduation_unseal = GameState.SafeNum(report.graduation_unseal, 0.0) + extraTopUp
            report.personal_cash_delta = GameState.SafeNum(report.personal_cash_delta, 0.0) + extraTopUp
            report.total_gained = GameState.SafeNum(report.total_gained, 0.0) + extraTopUp
            report.cash_after = st.resources.cash
        end
    end

    if self.atmosphere_ ~= nil then
        local eraYr = (st.world and st.world.era_year) or st.year or 2015
        if type(self.atmosphere_.ApplyEraAtmosphere) == "function" then
            self.atmosphere_:ApplyEraAtmosphere(eraYr, st.world.hour or 18.0)
        else
            self.atmosphere_:SetTimeOfDay(st.world.hour or 18.0)
        end
    end

    local stallPos = getPointVec3("stall_build_pad", -19.5, 3.0)
    local exactCashText = formatExactMoney(report.cash_after or st.resources.cash or 0.0)
    local floatTitle = "毕业积蓄解封 " .. exactCashText
    local modalNote = string.format("首夜站稳脚跟！毕业启动积蓄已解封至 %s，快踩圈升 Lv2 霓虹棚与雇帮工！", exactCashText)
    local fallbackNotice = "首夜日结完成！可用资金跃升至 " .. exactCashText .. "！"

    if isTrack2008 then
        floatTitle = "家人汇来实业底金 " .. exactCashText
        modalNote = string.format("第一把皱巴巴的现钞落袋！家人汇来的实业底金已到账，可用资金达 %s，快去西区老城社区对接批单并向梅姐学秘制配方！", exactCashText)
        fallbackNotice = "首桶现钞落袋！家人汇来的实业底金已到账，可用资金跃升至 " .. exactCashText .. "！"
    elseif isTrack2020 then
        floatTitle = "保供补贴与团购回款 " .. exactCashText
        modalNote = string.format("2020 夜雨稳价保供过关！社区保供稳价补贴与首笔团购回款已到账，可用资金达 %s，快去西区驿站洽谈保供供应链定价！", exactCashText)
        fallbackNotice = "夜雨保供过关！社区保供稳价补贴与首笔团购回款到账，可用资金跃升至 " .. exactCashText .. "！"
    end

    self:_floatText(stallPos + Vector3(0.0, 2.2, 0.0), floatTitle, "gold", 1.6)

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
            note = modalNote,
            autoCloseSeconds = 4.0,
        }
        self.ui_.openDaySettlement(modalView)
    else
        self:_notice(fallbackNotice, 4.0)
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
    if lv == 2 and not isLv2AndHelperUnlocked(st) then
        local blockMsg = "请先完成前置主线考验，再升级 Lv2 霓虹防雨棚！"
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
    if not isLv2AndHelperUnlocked(st) then
        local blockMsg = "请先完成前置考验并升级 Lv2 霓虹棚后再雇帮工！"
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

--- 夜市支线与多轨保供/快闪 NPC 交互：老陈 (SQ_01 / MQ_03_01 / MQ20_03 / MQ24_07)
function StallGameplay3DInstance:_onTalkLaoChen()
    local st = self.state_
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("lao_chen")) or (getNpcDataPos("lao_chen", false, -9.4, -7.0) + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    local wasMq0301 = QuestManager.IsActive(st, "MQ_03_01")
    local wasMq2003 = QuestManager.IsActive(st, "MQ20_03")
    local wasMq2407 = QuestManager.IsActive(st, "MQ24_07")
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
    elseif wasMq2003 then
        GameState.SetFlag(st, "has_2020_supply_pass", true)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_lao_chen", headPos, "街道特批了2020便民保供通行证！快去补给点备货，西区老城社区居民都在等米下锅呢。", "老陈", "green", 5.0)
        self:_floatText(headPos + Vector3(0.0, 0.35, 0.0), "领到2020保供通行证!", "green", 1.3)
        if QuestManager.IsCompleted(st, "MQ20_03") then
            self:_notice("已领社区保供通行证并备齐食材！前往夜市发光建造圈支起便民保供摊！", 3.8)
        else
            self:_notice("领到【2020 便民保供通行证】！前往西南补给点采购首批保供食材！", 3.8)
        end
        self:SyncFromState()
        self:_notifyChanged("mq20_03_laochen")
    elseif wasMq2407 then
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_lao_chen", headPos, "好家伙，AI 超级个体也来夜市办情绪消费快闪摊啦？老地方黄线位给你留着，科技配烟火最聚人气！", "老陈", "blue", 5.0)
        self:_floatText(headPos + Vector3(0.0, 0.35, 0.0), "AI快闪摊位联动批复!", "blue", 1.3)
        if QuestManager.IsCompleted(st, "MQ24_07") then
            self:_notice("完成【回归烟火：情绪消费快闪联动】！回南门纪念碑迈向 2027 近未来！", 4.0)
        else
            self:_notice("老陈已联动批复快闪摊位！前往夜市发光建造圈支起 2024 AI 情绪快闪摊！", 3.8)
        end
        self:SyncFromState()
        self:_notifyChanged("mq24_07_laochen")
    elseif #out.accepted_sides > 0 or sq01State == "ACTIVE" then
        self:_bubble("npc_lao_chen", headPos, getNpcBubble("lao_chen", "quest", "把地扫净、码摆正，给你贴红旗！"), "老陈", "blue", 4.5)
        self:_notice("支线【老陈的合规小红旗】：清理摊位周边 3 处散落纸袋！", 3.5)
        self:SyncFromState()
    elseif sq01State == "COMPLETED" then
        if self:_tryOpenNpcPersonalArc("lao_chen") then
            return
        end
        self:_bubble("npc_lao_chen", headPos, getNpcBubble("lao_chen", "turnin", "利索！合规摊位我替你盯着。"), "老陈", "green", 3.8)
    else
        if self:_tryOpenNpcPersonalArc("lao_chen") then
            return
        end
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

--- 夜市支线与 2008 秘制配方 NPC 交互：梅姐 (SQ_02 / MQ08_05)
function StallGameplay3DInstance:_onTalkMeiJie()
    local st = self.state_
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("mei_jie")) or (getNpcDataPos("mei_jie", false, -17.6, 10.5) + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    local wasMq0805 = QuestManager.IsActive(st, "MQ08_05")
    local out = QuestManager.Notify(st, "talk", "mei_jie", 1)
    local completedSq02 = false
    for i = 1, #out.completed do
        if out.completed[i].quest_id == "SQ_02" then
            completedSq02 = true
        end
    end

    if wasMq0805 then
        StallService.UnlockSku(st, "sku_secret", { free = true })
        GameState.SetFlag(st, "meijie_2008_secret_recipe", true)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_mei_jie", headPos, "08年做实体全靠手艺毛利！姐这套秘制双蛋辣油配方免费教给你，一份多赚三块，早日盘下临街铺！", "梅姐", "green", 5.0)
        self:_floatText(headPos + Vector3(0.0, 0.35, 0.0), "免费解锁·梅姐秘制双蛋款!", "gold", 1.4)
        if QuestManager.IsCompleted(st, "MQ08_05") then
            self:_notice("秘制高毛利配方与老城社区批单齐活！前往西区铺面洽谈 2008 民间合伙！", 4.0)
        else
            self:_notice("梅姐免费传授了【实体高毛利秘制配方】！别忘了去西区老城社区对接批单！", 3.8)
        end
        self:_handleQuestNotifyResults(out)
        self:SyncFromState()
        self:_notifyChanged("mq08_05_meijie")
        return
    elseif completedSq02 then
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
        if self:_tryOpenNpcPersonalArc("mei_jie") then
            return
        end
        self:_bubble("npc_mei_jie", headPos, getNpcBubble("mei_jie", "idle", "手脚挺麻利，别把腰站坏喽。"), "梅姐", "orange", 3.5)
    end
    self:_handleQuestNotifyResults(out)
    self:SyncFromState()
end

--- 同窗苏念交互 (MQ_06 / SQ_03 / MQ_05_01 / MQ20_01)
function StallGameplay3DInstance:_onTalkSuNian()
    local st = self.state_
    local headPos = (self.npcs_ and self.npcs_:GetNpcHeadWorldPos("su_nian")) or (getNpcDataPos("su_nian", false, -7.5, -12.5) + Vector3(0.0, 2.15, 0.0))
    self:_enterBriefDialogue(headPos.x, headPos.z)

    if QuestManager.IsActive(st, "MQ20_01") then
        local out20 = QuestManager.Notify(st, "talk", "su_nian", 1)
        self:_handleQuestNotifyResults(out20)
        if self.vfx_ ~= nil then
            self.vfx_:PlayQuestComplete()
        end
        safeVibrate("light")
        self:_bubble("npc_su_nian", headPos, "2020届连毕业典礼都缺席了，南门冷清得像按了暂停键…陪我去红砖拱门下补拍张云毕业照吧？", "苏念", "amber", 5.2)
        if QuestManager.IsCompleted(st, "MQ20_01") then
            self:_notice("2020 云毕业留念达成！快点底栏 [消息] 拉起第一个南门团购接龙群！", 4.0)
        else
            self:_notice("主线推进：前往南门红砖拱门下，与苏念补拍 2020 云毕业照！", 3.6)
        end
        self:SyncFromState()
        self:_notifyChanged("mq20_01_sunian")
        return
    end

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
        if self:_tryOpenNpcPersonalArc("su_nian") then
            return
        end
        self:_bubble("npc_su_nian", headPos, getNpcBubble("su_nian", "idle", "以后下雨，就不用拉油布了。"), "苏念", "amber", 3.5)
        self:SyncFromState()
    end
end

--- 完成 SQ_03 / MQ20_01 南门拱门留念照（同步推进 REGRET_03 合影心愿，并让苏念站到拱门旁双人留念）
function StallGameplay3DInstance:_onInteractSouthGatePhoto()
    local st = self.state_
    local isSq03 = QuestManager.IsActive(st, "SQ_03")
    local isMq2001 = QuestManager.IsActive(st, "MQ20_01")
    if (not isSq03) and (not isMq2001) then
        return
    end
    -- MQ20_01 为顺序复合目标：若尚未先和苏念交谈，温柔引导先找苏念
    if isMq2001 then
        local prog = QuestManager.GetProgress(st, "MQ20_01")
        local sub1 = prog and type(prog.sub_objectives) == "table" and prog.sub_objectives[1] or nil
        if sub1 ~= nil and sub1.objective_type == "talk" and sub1.done ~= true then
            self:_notice("先去南门纪念碑旁找苏念聊聊，再一起来红砖拱门下补拍 2020 云毕业照！", 3.4)
            return
        end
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
        local photoLine = isMq2001
            and "咔嚓！缺席的 2020 毕业典礼，就用这张南门云合照补上吧。"
            or "咔嚓！这一瞬，我们会记一辈子。"
        self:_bubble("npc_su_nian", Vector3(1.8, 2.15, -24.5), photoLine, "苏念", "amber", 5.0)
    end
    local out = QuestManager.Notify(st, "move", "LM_A1_photo", 1)
    local outRegret = QuestManager.Notify(st, "interact_prop", "south_gate_photo", 1)
    if self.vfx_ ~= nil then
        self.vfx_:PlayBuildUpgrade(archPos)
        self.vfx_:PlayQuestComplete()
    end
    safeVibrate("light")
    if isMq2001 then
        self:_floatText(archPos, "2020 云毕业留念照!", "gold", 1.5)
        self:_notice("2020 云毕业照定格完成！点击底栏 [消息] 拉起第一个 2020 南门团购接龙群！", 4.2)
    else
        self:_floatText(archPos, "2015 毕业合影留念!", "gold", 1.5)
        self:_notice("心态 +15！与苏念在南门拱门下定格 2015 青春留念！", 3.4)
    end
    self:_handleQuestNotifyResults(out)
    self:_handleQuestNotifyResults(outRegret)
    self:SyncFromState()
    self:_notifyChanged(isMq2001 and "mq20_01_photo" or "sq03_photo")
end

-- 保留旧内部函数名别名以兼容既有调用
StallGameplay3DInstance._onCompleteSq03Photo = StallGameplay3DInstance._onInteractSouthGatePhoto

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
            elseif rec.quest_id == "MQ_06" or rec.quest_id == "MQ08_04" or rec.quest_id == "MQ20_05" or rec.triggers_first_night_unlock then
                self:_triggerFirstNightSettlement(rec.quest_id)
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
            elseif out.unlocked[i] == "MQ20_05" then
                self:_startMq2005NightRain()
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

    -- 首夜试炼完成后，夜晚时段概率刷出熟客林默复访点双蛋烤冷面（支持多轨与 REGRET_05）
    local hour = tonumber(st.world and st.world.hour) or 18.0
    local isNight = (hour >= 18.0 or hour < 4.0)
    if (not instant) and isNight and (not self.linMoActive_) and hasCompletedFirstNight(st) then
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

    -- 2020+ 首次回摊 100% 必刷被裁西装陆志远（非 Bot 模式下无须等夜间或 30% 赌概率，让全网玩家必遇「两勺暴辣酱」！）
    local curYear = math.floor(tonumber(st.year) or 2015)
    if (not instant) and (not self.luCustomerActive_)
        and curYear >= 2020
        and (not hasRecordedSilentDeed(st, "lu_extra_spicy")) then
        local guaranteeLu = (not isAutomatedBotRun()) and (not self.luGuaranteed2020Done_)
        if guaranteeLu or (isNight and GameState.Rand(st) < 0.35) then
            local luCid = self:SpawnVipCustomer("lu_zhiyuan", false)
            if luCid ~= nil then
                self.luGuaranteed2020Done_ = true
                return
            end
        end
    end

    -- 非 Bot 模式下每 3–4 位普通客穿插 1 位「奇葩整活客」（蹭吃网红 / 失恋三倍醋 / 大胃王 / 2018 预制料暗访）
    local botRun = isAutomatedBotRun()
    if (not instant) and (not botRun) then
        self.regularSpawnCounter_ = (self.regularSpawnCounter_ or 0) + 1
        local hasViralWaiting = false
        for _, wc in ipairs(self.npcs_:GetWaitingCustomers()) do
            if wc.viralId ~= nil then
                hasViralWaiting = true
                break
            end
        end
        if self.regularSpawnCounter_ >= 3 and (not hasViralWaiting) then
            self.regularSpawnCounter_ = 0
            self.viralCycleIdx_ = (self.viralCycleIdx_ or 0) + 1
            local vDef = pickViralCustomerDef(curYear, self.viralCycleIdx_)
            if type(vDef) == "table" then
                local vOrder = StallService.RollCustomerOrder(st)
                vOrder.patience = 56.0
                vOrder.instant_at_slot = false
                vOrder.viral_id = vDef.id
                vOrder.viral_def = vDef
                vOrder.short_label = vDef.shortName or vOrder.short_label
                self.npcs_:SpawnCustomer(vOrder)
                return
            end
        end
    end

    local order = StallService.RollCustomerOrder(st)
    order.patience = 48.0
    order.instant_at_slot = (instant == true)
    -- 非 Bot 普通排队客高频轮播当年代街头热梗气泡（严格 <=20 字）
    if not botRun then
        self.danmakuCursor_ = (self.danmakuCursor_ or 0) + 1
        if (self.danmakuCursor_ % 2 == 1) then
            order.street_whisper = pickStreetWhisper(curYear, self.danmakuCursor_)
        end
    end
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

            if c.vipId == "lu_zhiyuan" then
                tag = "陆志远"
                text = "西装雨夜 · 老板多刷辣 ¥12"
                tone = ratio < 0.30 and "urgent" or "amber"
            elseif c.viralDef ~= nil or type(ord.viral_def) == "table" then
                local vd = c.viralDef or ord.viral_def
                tag = tostring(vd.shortName or "整活客")
                text = clampUtf8Bubble(vd.orderBubble or "来份招牌烤冷面!", 20)
                tone = ratio < 0.30 and "urgent" or "orange"
            elseif c.isLinMo then
                local isRush = (self.linMoRemaining_ > 1)
                    or QuestManager.IsActive(self.state_, "MQ_06")
                    or QuestManager.IsActive(self.state_, "DQ_LINMO_RUSH")
                if isRush then
                    tag = "林默急"
                    text = string.format("加班急单 剩%d份", math.max(1, self.linMoRemaining_))
                    tone = "urgent"
                else
                    tag = "熟客林默"
                    text = "老样子烤冷面 ¥15"
                    tone = ratio < 0.30 and "urgent" or "amber"
                end
            elseif type(ord.street_whisper) == "string" and ord.street_whisper ~= "" then
                tag = string.format("%s %s", tag, text)
                text = clampUtf8Bubble(ord.street_whisper, 20)
                if ratio < 0.30 then
                    tone = "urgent"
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
    if not hasCompletedFirstNight(st) then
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
        local is2018Ready = ((st.year or 2015) >= 2018) and hasCrossedFirstEra(st)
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

        if type(chosenId) ~= "string" then
            return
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
            if rec.quest_id == "MQ_06" or rec.quest_id == "MQ08_04" or rec.quest_id == "MQ20_05" or rec.triggers_first_night_unlock then
                self:_notice("阵雨渐停！虽错过急单奖金，但首夜顺利过关！", 3.8)
                self:_triggerFirstNightSettlement(rec.quest_id)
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

    -- 0. 翻面防连点冷却递减、15s 烟火狂热倒计时与林默离队兜底巡检
    if self.flipCooldown_ > 0.0 then
        self.flipCooldown_ = math.max(0.0, self.flipCooldown_ - step)
    end
    if self.feverTimer_ > 0.0 and not TimeCycleManager.IsPaused(st) then
        self.feverTimer_ = math.max(0.0, self.feverTimer_ - step)
        if self.feverTimer_ <= 0.0 and self.feverActive_ then
            self.feverActive_ = false
            if self.vfx_ ~= nil and type(self.vfx_.SetFeverMode) == "function" then
                self.vfx_:SetFeverMode(false)
            end
            self:_syncGriddleArcState(true)
        end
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

    -- 1.5 2020 夜雨保供 (MQ20_05) 外部激活兜底：若从外扩区完成 MQ20_04 自动进入 MQ20_05，立刻切雨天并亮起防雨棚开关
    if (not self.mq2005RainStarted_) and QuestManager.IsActive(st, "MQ20_05") then
        self:_startMq2005NightRain()
        self:SyncFromState()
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

    -- 7. 分年代与蝴蝶效应 3D 街头环境闲聊（低频非侵入，绝不干扰排队/耐心与 Bot 断言）
    if (b.stall_level or 0) >= 1 and (not TimeCycleManager.IsPaused(st)) and (not NarrativeTheaterService.IsFastStoryMode(st)) then
        self.ambientWhisperTimer_ = (self.ambientWhisperTimer_ or 12.0) - step
        if self.ambientWhisperTimer_ <= 0.0 then
            self.ambientWhisperTimer_ = GameState.RandFloat(st, 16.0, 24.0)
            local anchorPos = nil
            if self.npcs_ ~= nil then
                local waiting = self.npcs_:GetWaitingCustomers()
                if type(waiting) == "table" and #waiting >= 2 then
                    local c = waiting[#waiting]
                    if type(c) == "table" and not c.isLinMo and c.node ~= nil then
                        anchorPos = c.node.position + Vector3(0.0, 2.25, 0.0)
                    end
                end
                if anchorPos == nil then
                    for _, nid in ipairs({ "mei_jie", "lao_zhou", "lao_chen" }) do
                        local hPos = self.npcs_:GetNpcHeadWorldPos(nid)
                        if hPos ~= nil and (playerPos == nil or distSqXZ(playerPos, hPos) <= VISUAL_BUBBLE_DIST_SQ) then
                            anchorPos = hPos + Vector3(0.0, 0.25, 0.0)
                            break
                        end
                    end
                end
            end
            if anchorPos ~= nil and (playerPos == nil or distSqXZ(playerPos, anchorPos) <= VISUAL_BUBBLE_DIST_SQ) then
                local whisperText, isMem = NarrativeTheaterService.GetAmbientStreetWhisper(st)
                self:_bubble(
                    "ambient_street_whisper",
                    anchorPos,
                    whisperText,
                    isMem and "街坊口碑" or "街头闲聊",
                    isMem and "amber" or "blue",
                    4.2
                )
            end
        end
    end
end

return StallGameplay3D
