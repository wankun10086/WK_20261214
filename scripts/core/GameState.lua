---@class GameState
--- 《如果当年》3D 实时状态模型：世界位姿/昼夜天气、四层任务、3D 建筑升级、摆摊/创业实时状态、NPC 羁绊与全局统计
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，金额统一半角 ¥/元，所有小数状态字段均以浮点初始化
local GameState = {}

GameState.SCHEMA_VERSION = 6
GameState.MIN_YEAR = 2008
GameState.START_YEAR = 2015
GameState.END_YEAR = 2035
GameState.GRADUATION_YEAR_MIN = 2008
GameState.GRADUATION_YEAR_MAX = 2024

GameState.SKILL_KEYS = {
    "knowledge",
    "tech",
    "eloquence",
    "business",
    "creativity",
    "stamina",
    "courage",
}

local SKILL_ALIASES = {
    kno = "knowledge",
    knowledge = "knowledge",
    tech = "tech",
    elo = "eloquence",
    eloquence = "eloquence",
    biz = "business",
    business = "business",
    cre = "creativity",
    creativity = "creativity",
    sta = "stamina",
    stamina = "stamina",
    cou = "courage",
    courage = "courage",
}

local DEFAULT_CITY_COEFS = {
    tier1 = 1.5,
    tier2 = 1.0,
    county = 0.65,
}

local VALID_STORY_TRACKS = {
    era_cash_physical = true,
    era_mobile_boom = true,
    era_traffic_resilience = true,
    era_ai_opc = true,
}

--- 按年份或状态解析第 1 章所属独立主线轨道 ID
---@param yearOrState number|string|table|nil
---@return string trackId
function GameState.ResolveStoryTrack(yearOrState)
    ---@type any
    local yearInput = yearOrState
    if type(yearInput) == "string" then
        if VALID_STORY_TRACKS[yearInput] then
            return yearInput
        end
        local n = tonumber(yearInput)
        if n ~= nil then
            yearInput = n
        else
            return "era_mobile_boom"
        end
    end

    if type(yearInput) == "table" then
        if type(yearInput.story_track) == "string" and VALID_STORY_TRACKS[yearInput.story_track] then
            return yearInput.story_track
        end
        local qStates = type(yearInput.quests) == "table" and yearInput.quests.states or nil
        if type(qStates) == "table" then
            if qStates["MQ08_01"] == "ACTIVE" or qStates["MQ08_01"] == "COMPLETED" then
                return "era_cash_physical"
            elseif qStates["MQ20_01"] == "ACTIVE" or qStates["MQ20_01"] == "COMPLETED" then
                return "era_traffic_resilience"
            elseif qStates["MQ24_01"] == "ACTIVE" or qStates["MQ24_01"] == "COMPLETED" then
                return "era_ai_opc"
            elseif qStates["MQ_01"] == "ACTIVE" or qStates["MQ_01"] == "COMPLETED" then
                return "era_mobile_boom"
            end
        end
        if yearInput.start_year ~= nil then
            return GameState.ResolveStoryTrack(yearInput.start_year)
        end
        if type(yearInput.era_archetype) == "string" and VALID_STORY_TRACKS[yearInput.era_archetype] then
            return yearInput.era_archetype
        end
        return GameState.ResolveStoryTrack(yearInput.year or GameState.START_YEAR)
    end

    local y = math.floor(GameState.Clamp(
        GameState.SafeNum(yearInput, GameState.START_YEAR),
        GameState.MIN_YEAR,
        GameState.END_YEAR
    ))
    local eraMod = GameState.GetEraData()
    if eraMod and type(eraMod.getEraArchetype) == "function" then
        local arch = eraMod.getEraArchetype(y)
        if type(arch) == "table" and type(arch.id) == "string" and VALID_STORY_TRACKS[arch.id] then
            return arch.id
        end
    end
    if y <= 2011 then
        return "era_cash_physical"
    elseif y <= 2017 then
        return "era_mobile_boom"
    elseif y <= 2022 then
        return "era_traffic_resilience"
    end
    return "era_ai_opc"
end

--- 确保状态对象具备合法的 state.story_track（兼容旧档迁移与读档补齐）
---@param state table|nil
---@return string trackId
function GameState.EnsureStoryTrack(state)
    local track = GameState.ResolveStoryTrack(state)
    if type(state) == "table" then
        state.story_track = track
    end
    return track
end

local DEFAULT_LIFE_VIEWS = {
    balanced = { id = "balanced", name = "均衡派", wealth = 0.20, happiness = 0.20, health = 0.20, family = 0.20, achievement = 0.20 },
    wealth = { id = "wealth", name = "搞钱派", wealth = 0.40, happiness = 0.15, health = 0.15, family = 0.10, achievement = 0.20 },
    money = { id = "wealth", name = "搞钱派", wealth = 0.40, happiness = 0.15, health = 0.15, family = 0.10, achievement = 0.20 },
    family = { id = "family", name = "顾家派", wealth = 0.10, happiness = 0.25, health = 0.20, family = 0.35, achievement = 0.10 },
}

---@return table|nil
function GameState.GetEraData()
    local ok, mod = pcall(function() return require("data.era_2015_2035") end)
    return (ok and type(mod) == "table") and mod or nil
end

---@return table|nil
function GameState.GetCareersData()
    local ok, mod = pcall(function() return require("data.careers_m0") end)
    return (ok and type(mod) == "table") and mod or nil
end

---@return table|nil
function GameState.GetNpcsData()
    local ok, mod = pcall(function() return require("data.npcs_m0") end)
    return (ok and type(mod) == "table") and mod or nil
end

---@return table|nil
function GameState.GetWorldLayout()
    local ok, mod = pcall(function() return require("data.world_layout") end)
    return (ok and type(mod) == "table") and mod or nil
end

---@return table|nil
function GameState.GetQuestsData()
    local ok, mod = pcall(function() return require("data.quests_m0_3d") end)
    return (ok and type(mod) == "table") and mod or nil
end

--- 安全数值化（防 nil / NaN / inf）
---@param v any
---@param fallback? number
---@return number
function GameState.SafeNum(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return fallback or 0.0
    end
    return n
end

--- 区间裁剪
---@param v number
---@param minV number
---@param maxV number
---@return number
function GameState.Clamp(v, minV, maxV)
    local n = GameState.SafeNum(v, minV)
    if n < minV then return minV end
    if n > maxV then return maxV end
    return n
end

--- 统一金额格式化（严格半角 ¥ / 万 / 元，严禁全角货币符号）
---@param amount number
---@param opts? { with_sign?: boolean, compact?: boolean }
---@return string
function GameState.FormatMoney(amount, opts)
    local v = GameState.SafeNum(amount, 0.0)
    local sign = ""
    if v < -0.5 then
        sign = "-"
    elseif opts and opts.with_sign and v > 0.5 then
        sign = "+"
    end
    local absV = math.abs(v)
    if absV >= 100000000 then
        return string.format("%s¥%.2f亿", sign, absV / 100000000.0)
    elseif absV >= 1000000 then
        return string.format("%s¥%d万", sign, math.floor(absV / 10000.0 + 0.5))
    elseif absV >= 10000 then
        local wan = absV / 10000.0
        local rounded = math.floor(wan * 10.0 + 0.5) / 10.0
        if math.abs(rounded - math.floor(rounded)) < 0.001 then
            return string.format("%s¥%d万", sign, math.floor(rounded + 0.5))
        end
        return string.format("%s¥%.1f万", sign, rounded)
    else
        return string.format("%s¥%d", sign, math.floor(absV + 0.5))
    end
end

--- 中文「元」后缀金额格式化（半角数字 + 元）
---@param amount number
---@return string
function GameState.FormatYuan(amount)
    local v = GameState.SafeNum(amount, 0.0)
    local absV = math.abs(v)
    local sign = v < -0.5 and "-" or ""
    if absV >= 10000 then
        return string.format("%s%.1f万元", sign, absV / 10000.0)
    end
    return string.format("%s%d元", sign, math.floor(absV + 0.5))
end

--- 确定性伪随机 [0, 1)，存储在 state.rng_state 上，确保自动化自测可复现
---@param state table
---@return number
function GameState.Rand(state)
    local s = math.floor(GameState.SafeNum(state.rng_state, 1234567))
    s = (s * 1103515245 + 12345) % 2147483648
    state.rng_state = s
    return s / 2147483648.0
end

--- 随机整数 [minV, maxV]
---@param state table
---@param minV integer
---@param maxV integer
---@return integer
function GameState.RandInt(state, minV, maxV)
    if maxV <= minV then
        return minV
    end
    local r = GameState.Rand(state)
    return minV + math.floor(r * (maxV - minV + 1))
end

--- 随机浮点 [minV, maxV]
---@param state table
---@param minV number
---@param maxV number
---@return number
function GameState.RandFloat(state, minV, maxV)
    return minV + GameState.Rand(state) * (maxV - minV)
end

--- 获取某年的时代数据
---@param year integer
---@return table
function GameState.GetYearInfo(year)
    local era = GameState.GetEraData()
    local y = math.floor(GameState.Clamp(year, GameState.MIN_YEAR, GameState.END_YEAR))
    if era then
        if type(era.getYear) == "function" then
            local d = era.getYear(y)
            if type(d) == "table" then
                return d
            end
        end
        if type(era.years) == "table" and type(era.years[y]) == "table" then
            return era.years[y]
        end
    end
    local cpi = 1.03 ^ (y - 2015)
    return {
        year = y,
        chapter = "毕业第一晚",
        chapter_short = "扫码·下沉",
        era_group = GameState.GetEraGroup(y),
        day_settlement_mult = GameState.GetDaySettlementMult(y),
        is_near_future = y >= 2030,
        headline = string.format("%d年：新的机会正在街头和写字楼里发酵", y),
        rumor = "",
        cpi = cpi,
        avg_salary = math.floor(60000 * cpi),
        m_vc = (y <= 2016) and 1.5 or ((y >= 2023) and 1.1 or 0.9),
        m_era = {},
    }
end

--- 获取指定年份对应的 3D 年代装饰分组节点名
---@param year integer
---@return string
function GameState.GetEraGroup(year)
    local era = GameState.GetEraData()
    local y = math.floor(GameState.Clamp(year, GameState.MIN_YEAR, GameState.END_YEAR))
    if era and type(era.getEraGroup) == "function" then
        return era.getEraGroup(y)
    end
    if y <= 2017 then return "Era_2015_Graduation" end
    if y <= 2019 then return "Era_2018_ShortVideo" end
    if y <= 2022 then return "Era_2020_Resilience" end
    if y <= 2029 then return "Era_2023_AI_Revival" end
    return "Era_2030_NearFuture"
end

--- 获取指定年份的 3D 实时日结折算倍率（已平滑压平 2018-2035 通胀斜率，2015 恒为 6.0，最高封顶 22.0）
---@param year integer
---@return number
function GameState.GetDaySettlementMult(year)
    local y = math.floor(GameState.Clamp(year, GameState.MIN_YEAR, GameState.END_YEAR))
    if y <= 2011 then return 4.5 end
    if y <= 2014 then return 5.2 end
    if y <= 2017 then return 6.0 end
    if y <= 2019 then return 9.5 end
    if y <= 2022 then return 12.0 end
    if y <= 2029 then return 16.0 end
    return 22.0
end

--- 获取某年某行业的时代系数 M_era
---@param year integer
---@param industryTag string|nil
---@return number
function GameState.GetEraMultiplier(year, industryTag)
    local era = GameState.GetEraData()
    local y = math.floor(GameState.Clamp(year, GameState.MIN_YEAR, GameState.END_YEAR))
    local tag = industryTag or "餐饮"
    if era and type(era.getMEra) == "function" then
        return GameState.SafeNum(era.getMEra(tag, y), 1.0)
    end
    return 1.0
end

--- 获取某年资本冷暖系数 M_vc
---@param year integer
---@param industryTag? string
---@return number
function GameState.GetVcMultiplier(year, industryTag)
    local era = GameState.GetEraData()
    local y = math.floor(GameState.Clamp(year, GameState.MIN_YEAR, GameState.END_YEAR))
    if era and type(era.getMVc) == "function" then
        return GameState.SafeNum(era.getMVc(y, industryTag), 1.0)
    end
    return 1.0
end

--- 获取 CPI 系数
---@param state table
---@return number
function GameState.GetCPI(state)
    local yd = GameState.GetYearInfo(state.year)
    return GameState.SafeNum(yd.cpi, 1.03 ^ (state.year - 2015))
end

--- 获取当地当年平均年薪（元）
---@param state table
---@return number
function GameState.GetLocalAvgSalary(state)
    local yd = GameState.GetYearInfo(state.year)
    local raw = GameState.SafeNum(yd.avg_salary, 60000.0 * GameState.GetCPI(state))
    if raw > 0 and raw < 500 then
        raw = raw * 10000.0
    end
    local cityCoef = GameState.SafeNum(state.profile and state.profile.city_coef, 1.0)
    return math.max(20000.0, raw * cityCoef)
end

--- 计算玩家名下生意与 3D 设施估值（元）
---@param state table
---@return number
function GameState.GetBusinessValuation(state)
    local total = 0.0
    local b = state.buildings or {}
    local stallLv = math.floor(GameState.SafeNum(b.stall_level, 0))
    if stallLv >= 1 then
        local stallValues = { [1] = 3000.0, [2] = 9500.0, [3] = 32000.0, [4] = 140000.0 }
        total = total + (stallValues[stallLv] or 140000.0) * GameState.GetCPI(state)
    end
    if state.startup and state.startup.active then
        local eqRatio = GameState.Clamp(GameState.SafeNum(state.startup.equity_player, 65.0), 0.0, 100.0) / 100.0
        local val = math.max(0.0, GameState.SafeNum(state.startup.valuation, 0.0))
        local cashShare = math.max(0.0, GameState.SafeNum(state.startup.company_cash, 0.0)) * eqRatio
        total = total + math.max(val * eqRatio * 0.75, cashShare)
    end
    return total
end

--- 计算玩家个人净资产（元）
---@param state table
---@return number
function GameState.GetNetWorth(state)
    local cash = GameState.SafeNum(state.resources and state.resources.cash, 0.0)
    local deposit = GameState.SafeNum(state.finance and state.finance.deposit, 0.0)
    local stock = GameState.SafeNum(state.finance and state.finance.stock_value, 0.0)
    local houseNet = 0.0
    if state.finance and state.finance.has_house then
        houseNet = GameState.SafeNum(state.finance.house_value, 0.0) - GameState.SafeNum(state.finance.house_loan, 0.0)
    end
    local bizVal = GameState.GetBusinessValuation(state)
    local debt = GameState.SafeNum(state.debt_and_buffs and state.debt_and_buffs.personal_debt, 0.0)
    local studentLoan = GameState.SafeNum(state.finance and state.finance.student_loan, 0.0)
    return cash + deposit + stock + houseNet + bizVal - debt - studentLoan
end

--- 查找配置表选项辅助
---@param list table|nil
---@param id string|nil
---@return table|nil
local function findOptionById(list, id)
    if type(list) ~= "table" then
        return nil
    end
    if id ~= nil then
        for i = 1, #list do
            local item = list[i]
            if type(item) == "table" and (item.id == id or item.legacy_id == id) then
                return item
            end
        end
    end
    return list[1]
end

--- 初始化 10 位 3D NPC 关系档案
---@return table
local function buildInitialNpcs()
    local result = {}
    local npcsData = GameState.GetNpcsData()
    if npcsData and type(npcsData.npcs) == "table" then
        for i = 1, #npcsData.npcs do
            local npc = npcsData.npcs[i]
            if type(npc) == "table" and npc.id then
                local initRel = GameState.SafeNum(npc.initial_relation, 35.0)
                local initStatus = npc.tagline or "2015年夏，刚认识不久。"
                if type(npc.status_tiers) == "table" then
                    for j = 1, #npc.status_tiers do
                        local tier = npc.status_tiers[j]
                        if initRel >= GameState.SafeNum(tier.min_rel, 0.0) and type(tier.text) == "string" then
                            initStatus = tier.text
                        end
                    end
                end
                result[npc.id] = {
                    id = npc.id,
                    name = npc.name or npc.id,
                    full_name = npc.full_name or npc.name or npc.id,
                    role = npc.role or "",
                    domain = npc.route_group or "general",
                    avatar_code = npc.avatar_code or "友",
                    avatar_color = npc.avatar_color or "#3B82F6",
                    relation = initRel,
                    met = npc.id == "zhou_zijie" or npc.id == "su_nian" or npc.id == "lao_zhou",
                    status = initStatus,
                }
            end
        end
    end
    return result
end

--- 更新玩家 3D 位置与所属分区
---@param state table
---@param x number
---@param y number
---@param z number
---@param yaw? number
---@return string zoneId
function GameState.SetPlayerPos(state, x, y, z, yaw)
    local w = state.world
    w.pos.x = GameState.SafeNum(x, w.pos.x)
    w.pos.y = GameState.SafeNum(y, w.pos.y)
    w.pos.z = GameState.SafeNum(z, w.pos.z)
    if yaw ~= nil then
        w.yaw = GameState.SafeNum(yaw, w.yaw)
    end
    local layout = GameState.GetWorldLayout()
    if layout and type(layout.GetZoneAt) == "function" then
        w.zone = layout.GetZoneAt(w.pos.x, w.pos.z)
    end
    return w.zone
end

--- 解锁 3D 场景道具标记（支持逗号分隔多道具名）
---@param state table
---@param propSpec string|nil
---@return string[] newlyUnlocked
function GameState.UnlockProp(state, propSpec)
    local unlocked = {}
    if type(propSpec) ~= "string" or propSpec == "" then
        return unlocked
    end
    local map = state.buildings.unlocked_props
    local trimPattern = "^%s*(" .. "." .. "-)%s*$"
    for token in string.gmatch(propSpec, "[^,]+") do
        local name = string.match(token, trimPattern)
        if name ~= nil and name ~= "" and map[name] ~= true then
            map[name] = true
            table.insert(unlocked, name)
        end
    end
    return unlocked
end

--- 检查某 3D 场景道具是否已解锁
---@param state table
---@param propName string
---@return boolean
function GameState.HasUnlockedProp(state, propName)
    return state.buildings ~= nil
        and state.buildings.unlocked_props ~= nil
        and state.buildings.unlocked_props[propName] == true
end

--- 记录时间轴条目
---@param state table
---@param text string
---@param tag? string
function GameState.AddTimeline(state, text, tag)
    if type(text) ~= "string" or text == "" then
        return
    end
    local dayNum = math.floor(GameState.SafeNum(state.world and state.world.day, 1))
    table.insert(state.stats.timeline, {
        day = dayNum,
        year = state.year,
        date_label = string.format("%d·D%d", math.floor(state.year), dayNum),
        tag = tag or "life",
        text = text,
    })
    if #state.stats.timeline > 120 then
        table.remove(state.stats.timeline, 1)
    end
end

--- 记录唯一成就里程碑
---@param state table
---@param id string
---@param label string
function GameState.AddMilestone(state, id, label)
    if type(id) ~= "string" or id == "" then
        return
    end
    if state.stats.milestones[id] == nil then
        state.stats.milestones[id] = {
            id = id,
            label = label or id,
            year = state.year,
            day = math.floor(GameState.SafeNum(state.world and state.world.day, 1)),
        }
    end
end

local DEFAULT_NPC_TRUST = {
    su_nian = 64.0,
    zhou_zijie = 72.0,
    chen_xiaoman = 50.0,
    lu_zhiyuan = 34.0,
    gu_mingchuan = 42.0,
    lin_mo = 52.0,
    lao_zhou = 78.0,
    mei_jie = 62.0,
    lao_chen = 54.0,
    a_qi = 48.0,
}

---@return table<string, number>
local function buildInitialNpcTrust()
    local out = {}
    for k, v in pairs(DEFAULT_NPC_TRUST) do
        out[k] = v
    end
    return out
end

--- 确保状态表具备完整叙事/记忆/信任/时代切片结构（100% 兼容旧存档与反序列化表）
---@param state table|nil
---@return table|nil
function GameState.EnsureNarrativeState(state)
    if type(state) ~= "table" then
        return nil
    end
    if type(state.events) ~= "table" then
        state.events = { flags = {}, last_headline = "" }
    end
    if type(state.events.flags) ~= "table" then
        state.events.flags = {}
    end
    if type(state.flags) ~= "table" then
        state.flags = {}
    end
    if type(state.memory) ~= "table" then
        state.memory = { flags = {}, records = {}, callbacks_fired = {} }
    end
    if type(state.memory.flags) ~= "table" then
        state.memory.flags = {}
    end
    if type(state.memory.records) ~= "table" then
        state.memory.records = {}
    end
    if type(state.memory.callbacks_fired) ~= "table" then
        state.memory.callbacks_fired = {}
    end
    if type(state.memory.scars) ~= "table" then
        state.memory.scars = {}
    end
    if type(state.memory.receipt_deeds) ~= "table" then
        state.memory.receipt_deeds = {}
    end
    if type(state.synergy_deck) ~= "table" then
        state.synergy_deck = {
            max_slots = 4,
            slots = { false, false, false, false, false, false },
            unlocked_cards = {},
            equipped_map = {},
        }
    end
    if type(state.ai_reply) ~= "table" then
        state.ai_reply = {
            enabled = false,
            count = 0,
            targets = {},
            samples = {},
            exposed_2030 = false,
        }
    else
        state.ai_reply.enabled = (state.ai_reply.enabled == true)
        state.ai_reply.count = math.max(0, math.floor(GameState.SafeNum(state.ai_reply.count, 0)))
        if type(state.ai_reply.targets) ~= "table" then state.ai_reply.targets = {} end
        if type(state.ai_reply.samples) ~= "table" then state.ai_reply.samples = {} end
        state.ai_reply.exposed_2030 = (state.ai_reply.exposed_2030 == true)
    end
    if type(state.judas_state) ~= "table" then
        state.judas_state = {
            risk_score = 0,
            triggered = false,
            resolved = false,
            choice_id = nil,
            trigger_year = 0,
            betrayed_npc = "chen_xiaoman",
        }
    end
    if type(state.black_swan_done) ~= "table" then
        state.black_swan_done = {}
    end
    -- 双向对齐历史遗留旗标，以 state.memory.flags 为单一真相源，避免四张 flag 表脱节
    for k, v in pairs(state.events.flags) do
        if v ~= nil and state.memory.flags[k] == nil then
            state.memory.flags[k] = v
        end
    end
    for k, v in pairs(state.flags) do
        if v ~= nil and state.memory.flags[k] == nil then
            state.memory.flags[k] = v
        end
    end
    if type(state.quests) == "table" and type(state.quests.flags) == "table" then
        for k, v in pairs(state.quests.flags) do
            if v ~= nil and state.memory.flags[k] == nil then
                state.memory.flags[k] = v
            end
        end
    end
    for k, v in pairs(state.memory.flags) do
        if v ~= nil then
            state.events.flags[k] = v
            state.flags[k] = v
            if type(state.quests) == "table" and type(state.quests.flags) == "table" then
                state.quests.flags[k] = v
            end
        end
    end

    if type(state.npc_trust) ~= "table" then
        state.npc_trust = buildInitialNpcTrust()
    else
        for npcId, baseVal in pairs(DEFAULT_NPC_TRUST) do
            if state.npc_trust[npcId] == nil then
                state.npc_trust[npcId] = baseVal
            end
        end
    end
    if type(state.era_feed_state) ~= "table" then
        state.era_feed_state = { read_ids = {}, replied_ids = {}, liked_ids = {}, pushed_news = {} }
    else
        if type(state.era_feed_state.read_ids) ~= "table" then state.era_feed_state.read_ids = {} end
        if type(state.era_feed_state.replied_ids) ~= "table" then state.era_feed_state.replied_ids = {} end
        if type(state.era_feed_state.liked_ids) ~= "table" then state.era_feed_state.liked_ids = {} end
        if type(state.era_feed_state.pushed_news) ~= "table" then state.era_feed_state.pushed_news = {} end
    end
    if type(state.unlocked_secrets) ~= "table" then
        state.unlocked_secrets = {}
    end
    if type(state.played_scenes) ~= "table" then
        state.played_scenes = {}
    end
    if state.fastStoryMode == nil then
        state.fastStoryMode = false
    end
    return state
end

--- 设置与查询全局事件标记（以 memory.flags 为单一真相源，同步四张表，SetFlag(false) 彻底生效）
---@param state table
---@param flagName string
---@param value? any
function GameState.SetFlag(state, flagName, value)
    if type(state) ~= "table" or type(flagName) ~= "string" or flagName == "" then
        return
    end
    GameState.EnsureNarrativeState(state)
    local v = (value == nil) and true or value
    state.memory.flags[flagName] = v
    state.events.flags[flagName] = v
    state.flags[flagName] = v
    if type(state.quests) == "table" then
        if type(state.quests.flags) ~= "table" then
            state.quests.flags = {}
        end
        state.quests.flags[flagName] = v
    end
end

---@param state table
---@param flagName string
---@return boolean
function GameState.HasFlag(state, flagName)
    if type(state) ~= "table" or type(flagName) ~= "string" or flagName == "" then
        return false
    end
    if type(state.memory) == "table" and type(state.memory.flags) == "table" and state.memory.flags[flagName] ~= nil then
        return state.memory.flags[flagName] == true
    end
    if type(state.events) == "table" and type(state.events.flags) == "table" and state.events.flags[flagName] == true then
        return true
    end
    if type(state.flags) == "table" and state.flags[flagName] == true then
        return true
    end
    if type(state.quests) == "table" and type(state.quests.flags) == "table" and state.quests.flags[flagName] == true then
        return true
    end
    return false
end

--- 读取 NPC 原则信任度（0..100）
---@param state table|nil
---@param npcId string
---@return number
function GameState.GetNpcTrust(state, npcId)
    if type(state) ~= "table" or type(npcId) ~= "string" then
        return DEFAULT_NPC_TRUST[npcId] or 50.0
    end
    GameState.EnsureNarrativeState(state)
    return GameState.Clamp(GameState.SafeNum(state.npc_trust[npcId], DEFAULT_NPC_TRUST[npcId] or 50.0), 0.0, 100.0)
end

--- 调整 NPC 原则信任度（0..100，同步周子杰合伙人信任值）
---@param state table|nil
---@param npcId string
---@param delta number
---@return number newTrust
function GameState.AdjustNpcTrust(state, npcId, delta)
    if type(state) ~= "table" or type(npcId) ~= "string" or npcId == "" then
        return 50.0
    end
    GameState.EnsureNarrativeState(state)
    local cur = GameState.SafeNum(state.npc_trust[npcId], DEFAULT_NPC_TRUST[npcId] or 50.0)
    local nxt = GameState.Clamp(cur + GameState.SafeNum(delta, 0.0), 0.0, 100.0)
    state.npc_trust[npcId] = nxt
    if npcId == "zhou_zijie" and type(state.startup) == "table" and type(state.startup.cofounder) == "table" then
        state.startup.cofounder.trust = nxt
    end
    return nxt
end

--- 调整 NPC 关系值
---@param state table
---@param npcId string
---@param delta number
---@param statusText? string
function GameState.AdjustNpcRelation(state, npcId, delta, statusText)
    local npc = state.family_state.npcs[npcId]
    if not npc then
        return
    end
    npc.met = true
    npc.relation = GameState.Clamp(npc.relation + GameState.SafeNum(delta, 0.0), 0.0, 100.0)
    if type(statusText) == "string" and statusText ~= "" then
        npc.status = statusText
    else
        local npcsData = GameState.GetNpcsData()
        local def = npcsData and type(npcsData.npcs_by_id) == "table" and npcsData.npcs_by_id[npcId] or nil
        if def and type(def.status_tiers) == "table" then
            for i = 1, #def.status_tiers do
                local tier = def.status_tiers[i]
                if npc.relation >= GameState.SafeNum(tier.min_rel, 0.0) and type(tier.text) == "string" then
                    npc.status = tier.text
                end
            end
        end
    end
    if npcId == "su_nian" then
        state.family_state.partner_rel = GameState.Clamp(state.family_state.partner_rel + GameState.SafeNum(delta, 0.0) * 0.8, 0.0, 100.0)
    elseif npcId == "zhou_zijie" and state.startup.cofounder then
        state.startup.cofounder.trust = GameState.Clamp(state.startup.cofounder.trust + GameState.SafeNum(delta, 0.0), 0.0, 100.0)
    end
end

--- 计算真实体力消耗（开启 2023+ AI 自动替回时真实减免 20% 体力消耗，至少省 1 点）
---@param state table|nil
---@param baseCost number
---@return number effectiveCost, number savedAmount
function GameState.CalcEffectiveStaminaCost(state, baseCost)
    local cost = math.max(0.0, GameState.SafeNum(baseCost, 0.0))
    if cost <= 0.0 then
        return 0.0, 0.0
    end
    local aiEnabled = (type(state) == "table" and type(state.ai_reply) == "table" and state.ai_reply.enabled == true)
    if not aiEnabled then
        return cost, 0.0
    end
    local saved = math.max(1.0, math.floor(cost * 0.20 + 0.5))
    local eff = math.max(0.0, cost - saved)
    local actualSaved = math.max(0.0, cost - eff)
    return eff, actualSaved
end

--- 统一安全施加效果表（兼容 QuestDef.rewards 与通用事件效果）
---@param state table
---@param effects table|nil
---@return table applied
function GameState.ApplyEffects(state, effects)
    local applied = {}
    if type(effects) ~= "table" then
        return applied
    end
    local res = state.resources
    local sk = state.skills

    if effects.cash ~= nil then
        local d = GameState.SafeNum(effects.cash, 0.0)
        res.cash = res.cash + d
        applied.cash = d
    end
    if effects.company_cash ~= nil then
        local d = GameState.SafeNum(effects.company_cash, 0.0)
        state.startup.company_cash = state.startup.company_cash + d
        applied.company_cash = d
    end
    if effects.stamina ~= nil then
        local d = GameState.SafeNum(effects.stamina, 0.0)
        if d < 0.0 then
            local effCost, saved = GameState.CalcEffectiveStaminaCost(state, -d)
            d = -effCost
            if saved > 0.0 then
                applied.ai_stamina_saved = saved
            end
        end
        res.stamina = GameState.Clamp(res.stamina + d, 0.0, res.stamina_max)
        applied.stamina = d
    end
    if effects.health ~= nil then
        local d = GameState.SafeNum(effects.health, 0.0)
        res.health = GameState.Clamp(res.health + d, 0.0, 100.0)
        applied.health = d
    end
    if effects.mood ~= nil then
        local d = GameState.SafeNum(effects.mood, 0.0)
        res.mood = GameState.Clamp(res.mood + d, 0.0, 100.0)
        applied.mood = d
    end
    if effects.network ~= nil then
        local d = GameState.SafeNum(effects.network, 0.0)
        res.network = GameState.Clamp(res.network + d, 0.0, 100.0)
        applied.network = d
    end
    local repDelta = effects.rep ~= nil and effects.rep or effects.reputation
    if repDelta ~= nil then
        local d = GameState.SafeNum(repDelta, 0.0)
        res.reputation = GameState.Clamp(res.reputation + d, 0.0, 100.0)
        applied.reputation = d
    end
    if effects.blueprint ~= nil then
        local d = math.floor(GameState.SafeNum(effects.blueprint, 0.0))
        res.blueprint = math.max(0, math.floor(GameState.SafeNum(res.blueprint, 0)) + d)
        applied.blueprint = d
    end
    if effects.regulars ~= nil then
        local d = GameState.SafeNum(effects.regulars, 0.0)
        state.stall.regulars = GameState.Clamp(state.stall.regulars + d, 0.0, 100.0)
        applied.regulars = d
    end
    if effects.reputation_shop ~= nil then
        local d = GameState.SafeNum(effects.reputation_shop, 0.0)
        state.stall.reputation_shop = GameState.Clamp(state.stall.reputation_shop + d, 0.0, 100.0)
        applied.reputation_shop = d
    end
    if effects.pmf ~= nil then
        local d = GameState.SafeNum(effects.pmf, 0.0)
        state.startup.pmf = GameState.Clamp(state.startup.pmf + d, 0.0, 100.0)
        applied.pmf = d
    end
    if effects.unlock_sku ~= nil and type(effects.unlock_sku) == "string" then
        state.stall.unlocked_skus[effects.unlock_sku] = true
        applied.unlock_sku = effects.unlock_sku
    end
    local skillMap = type(effects.skill) == "table" and effects.skill or (type(effects.skills) == "table" and effects.skills or nil)
    if skillMap then
        applied.skills = {}
        local skillGrowthMult = GameState.SafeNum(
            state.origin_profile and state.origin_profile.modifiers and state.origin_profile.modifiers.skill_growth_mult,
            1.0
        )
        for rawKey, delta in pairs(skillMap) do
            local key = SKILL_ALIASES[rawKey]
            if key and sk[key] ~= nil then
                local d = GameState.SafeNum(delta, 0.0)
                if d > 0.0 and skillGrowthMult > 1.001 then
                    d = d * skillGrowthMult
                end
                sk[key] = GameState.Clamp(sk[key] + d, 0.0, 100.0)
                applied.skills[key] = d
            end
        end
    end
    if effects.student_loan ~= nil and type(state.finance) == "table" then
        local d = GameState.SafeNum(effects.student_loan, 0.0)
        state.finance.student_loan = math.max(0.0, GameState.SafeNum(state.finance.student_loan, 0.0) + d)
        applied.student_loan = d
    end
    if type(effects.npc_affinity) == "table" then
        applied.npc_affinity = {}
        for npcId, delta in pairs(effects.npc_affinity) do
            local d = GameState.SafeNum(delta, 0.0)
            GameState.AdjustNpcRelation(state, npcId, d)
            applied.npc_affinity[npcId] = d
        end
    end
    if type(effects.npc_rel) == "table" then
        applied.npc_rel = {}
        for npcId, delta in pairs(effects.npc_rel) do
            local d = GameState.SafeNum(delta, 0.0)
            GameState.AdjustNpcRelation(state, npcId, d)
            applied.npc_rel[npcId] = d
        end
    end
    if type(effects.npc_trust) == "table" then
        applied.npc_trust = {}
        for npcId, delta in pairs(effects.npc_trust) do
            local d = GameState.SafeNum(delta, 0.0)
            GameState.AdjustNpcTrust(state, npcId, d)
            applied.npc_trust[npcId] = d
        end
    end
    if effects.parents_rel ~= nil and type(state.family_state) == "table" then
        local d = GameState.SafeNum(effects.parents_rel, 0.0)
        state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 74.0) + d, 0.0, 100.0)
        applied.parents_rel = d
    end
    if type(effects.memory_flag) == "string" and effects.memory_flag ~= "" then
        GameState.SetFlag(state, effects.memory_flag, true)
        applied.memory_flag = effects.memory_flag
    elseif type(effects.memory_flag) == "table" and type(effects.memory_flag.id) == "string" and effects.memory_flag.id ~= "" then
        GameState.SetFlag(state, effects.memory_flag.id, true)
        applied.memory_flag = effects.memory_flag.id
    end
    return applied
end

--- 获取人生观权重表
---@param lifeViewId string
---@return table
function GameState.GetLifeViewWeights(lifeViewId)
    local targetId = (lifeViewId == "money") and "wealth" or (lifeViewId or "balanced")
    local careers = GameState.GetCareersData()
    if careers and type(careers.setup) == "table" and type(careers.setup.life_views) == "table" then
        for i = 1, #careers.setup.life_views do
            local lv = careers.setup.life_views[i]
            if type(lv) == "table" and (lv.id == targetId or lv.id == lifeViewId) and type(lv.weights) == "table" then
                return {
                    id = lv.id,
                    name = lv.name or lv.id,
                    wealth = GameState.SafeNum(lv.weights.wealth, 0.2),
                    happiness = GameState.SafeNum(lv.weights.happiness, 0.2),
                    health = GameState.SafeNum(lv.weights.health, 0.2),
                    family = GameState.SafeNum(lv.weights.family, 0.2),
                    achievement = GameState.SafeNum(lv.weights.achievement, 0.2),
                }
            end
        end
    end
    return DEFAULT_LIFE_VIEWS[targetId] or DEFAULT_LIFE_VIEWS.balanced
end

--- 创建全新一局 2008-2024（默认 2015）3D 实时状态
---@param options? table { start_year?, background_id?, city_tier?, traits?, regret?, regret_id?, education?, family?, city?, life_view?, real_you?, initial_cash?, start_hour?, seed? }
---@return table state
function GameState.New(options)
    options = options or {}
    local careers = GameState.GetCareersData()
    local setup = (careers and type(careers.setup) == "table") and careers.setup or {}
    local layout = GameState.GetWorldLayout()
    local spawn = (layout and layout.PLAYER_SPAWN) or { x = 0.0, y = 0.0, z = -17.5, yaw = 0.0, zone = "A" }

    local startYear = math.floor(GameState.Clamp(
        GameState.SafeNum(options.start_year, GameState.START_YEAR),
        GameState.GRADUATION_YEAR_MIN,
        GameState.GRADUATION_YEAR_MAX
    ))
    local backgroundId = type(options.background_id) == "string" and options.background_id ~= "" and options.background_id or "balanced"
    local rawCityTier = options.city_tier or options.city or "tier2"
    local traitsCopy = {}
    if type(options.traits) == "table" then
        local seenTrait = {}
        for i = 1, #options.traits do
            local tid = options.traits[i]
            if type(tid) == "string" and tid ~= "" and not seenTrait[tid] then
                seenTrait[tid] = true
                table.insert(traitsCopy, tid)
            end
        end
    end

    local eduOpt = findOptionById(setup.educations, options.education or "bachelor")
    local famOpt = findOptionById(setup.families, options.family or "normal")
    local cityOpt = findOptionById(setup.cities, rawCityTier)
    local lvQuery = (options.life_view == "money") and "wealth" or (options.life_view or "balanced")
    local viewOpt = findOptionById(setup.life_views, lvQuery)
    local realOpt = findOptionById(setup.real_life_choices, options.real_you or "real_private")

    local rawRegretId = options.regret_id or options.regret or "REGRET_01"
    if type(setup.regret_aliases) == "table" and setup.regret_aliases[rawRegretId] then
        rawRegretId = setup.regret_aliases[rawRegretId]
    end
    local regretOpt = findOptionById(setup.regrets, rawRegretId)
    local regretId = (regretOpt and regretOpt.id) or "REGRET_01"

    local eduId = (eduOpt and eduOpt.id) or "bachelor"
    local famId = (famOpt and famOpt.id) or "normal"
    local cityId = (cityOpt and cityOpt.id) or rawCityTier or "tier2"
    local viewId = (viewOpt and viewOpt.id) or "balanced"
    local startAge = math.floor(GameState.SafeNum(eduOpt and eduOpt.start_age, 22))
    local cityCoef = GameState.SafeNum(cityOpt and cityOpt.income_mult, DEFAULT_CITY_COEFS[cityId] or 1.0)
    local initCash = GameState.SafeNum(options.initial_cash, 0.0)
    local startHour = GameState.SafeNum(options.start_hour, 17.5)
    local seed = math.floor(GameState.SafeNum(options.seed, os.time() % 1000000 + startYear * 100 + 6))
    local eraStart = GameState.GetYearInfo(startYear)
    local eraMod = GameState.GetEraData()
    local yearProfile = (eraMod and type(eraMod.getYearProfile) == "function") and eraMod.getYearProfile(startYear) or nil
    local eraArchetype = (yearProfile and yearProfile.archetype_id) or eraStart.era_archetype or GameState.ResolveStoryTrack(startYear)
    local storyTrack = eraArchetype
    if type(options.story_track) == "string" and VALID_STORY_TRACKS[options.story_track] then
        storyTrack = options.story_track
    elseif not VALID_STORY_TRACKS[storyTrack] then
        storyTrack = GameState.ResolveStoryTrack(startYear)
    end

    local state = {
        schema_version = GameState.SCHEMA_VERSION,
        rng_state = seed,
        year = startYear,
        start_year = startYear,
        era_archetype = eraArchetype,
        story_track = storyTrack,
        origin_profile = {
            background_id = backgroundId,
            city_tier = cityId,
            traits = traitsCopy,
            modifiers = {},
        },
        age = startAge,
        regret_id = regretId,
        finished = false,
        ending_result = nil,
        blueprints_unlocked = {},
        era_branches = {},
        annual_reports = {},
        narrative_history = {},
        phone_unread = 0,
        daily_quests_day = 0,
        daily_quest_ids = {},
        life_ext = {
            houses = {},
            owned_houses = 0,
            last_visit_parents_day = 0,
            last_rest_day = 0,
            daily_mortgage = 0.0,
            low_stamina_streak = 0,
            origin_applied = false,
            origin_config_applied = false,
        },
        npc_perks_claimed = {},
        meta_bonuses = {},
        ng_plus = false,

        -- 3D 实时世界状态
        world = {
            pos = { x = spawn.x + 0.0, y = spawn.y + 0.0, z = spawn.z + 0.0 },
            yaw = spawn.yaw + 0.0,
            zone = spawn.zone or "A",
            era_year = startYear,
            era_group = eraStart.era_group or GameState.GetEraGroup(startYear),
            unlocked_districts = { west = false, east = false, north = false },
            day = 1,
            hour = startHour,
            day_elapsed_sec = 0.0,
            weather = "clear", -- "clear" | "rain"
            carrying_box = false,
            paused = false,
        },

        -- 四层任务状态机存档
        quests = {
            states = {},
            progress = {},
            sub_progress = {},
            timers = {},
            flags = {},
            tracked_id = nil,
            active_dynamic_id = nil,
            dynamic_cooldowns = {},
            dynamic_completions = {},
            completed_count = 0,
            chapter = 1,
            first_night_settled = false,
        },

        -- 3D 场景可建造/可升级实体状态
        buildings = {
            stall_level = 0, -- 0 未支摊, 1 Lv1推车, 2 Lv2霓虹棚, 3 Lv3大排档, 4 Lv4实体小店
            stall_stock = 0,
            stall_cashbox = 0.0,
            stall_today_sales = 0,
            stall_today_revenue = 0.0,
            stall_today_passive = 0.0,
            stall_today_cost = 0.0,
            stall_today_cogs = 0.0,
            rain_awning_up = false,
            has_parttime_helper = false,
            helper_count = 0,
            helper_timer = 0.0,
            helper_served_today = 0,
            office_rented = false,
            office_slots = { false, false, false, false },
            office_bug_active = false,
            office_prototype_done = false,
            office_pmf_timer = 0.0,
            unlocked_props = {},
        },

        profile = {
            education = eduId,
            education_name = (eduOpt and eduOpt.name) or "普通本科",
            start_age = startAge,
            family = famId,
            family_name = (famOpt and famOpt.name) or "工薪普通",
            locked_graduation_savings = 14800.0,
            city = cityId,
            city_name = (cityOpt and cityOpt.name) or "二线省会",
            city_coef = cityCoef,
            life_view = viewId,
            life_view_name = (viewOpt and viewOpt.name) or "均衡派",
            real_you = {
                id = (realOpt and realOpt.id) or "real_private",
                label = (realOpt and realOpt.label) or "进私企按部就班打工",
                route_hint = (realOpt and realOpt.route_hint) or "A1",
            },
            regret = {
                id = regretId,
                title = (regretOpt and (regretOpt.title or regretOpt.label)) or "当年没敢推的那辆车",
                condition_type = (regretOpt and regretOpt.condition_type) or "stall_master",
                target_value = GameState.SafeNum(regretOpt and regretOpt.target_value, 2.0),
                condition_desc = (regretOpt and regretOpt.condition_desc) or "",
                monument_prop = (regretOpt and regretOpt.monument_prop) or "Monument_Regret_GoldenCart",
                fulfilled_text = (regretOpt and regretOpt.fulfilled_text) or "这一次你弥补了当年的遗憾。",
                unfulfilled_text = (regretOpt and regretOpt.unfulfilled_text) or "这一世走了另一条路，同样算数。",
                fulfilled = false,
            },
            wishes = {
                { id = "wish_house", name = "拥有自己的安稳小窝", done = false },
                { id = "wish_business", name = "把一门事业做到像模像样", done = false },
                { id = "wish_health_family", name = "照顾好家人和自己的身体", done = false },
            },
        },

        resources = {
            cash = initCash + 0.0,
            stamina = 100.0,
            stamina_max = 100.0,
            reputation = 12.0,
            blueprint = 0,
            health = 82.0,
            mood = 74.0,
            network = 22.0,
        },

        skills = {
            knowledge = 22.0,
            tech = 18.0,
            eloquence = 16.0,
            business = 16.0,
            creativity = 16.0,
            stamina = 26.0,
            courage = 18.0,
        },

        route = {
            main_id = "ST-01",
            main_name = "铁板烤冷面摊",
            main_kind = "stall",
            industry_tag = "餐饮",
            side_id = nil,
            job_level = 1,
            job_years = 0,
            side_fans = 0,
            visited_routes = { ["ST-01"] = true },
            max_scale_ratio = 0.2,
        },

        stall = {
            active = false,
            level = 0,
            regulars = 6.0,
            reputation_shop = 56.0,
            has_weixun_group = false,
            has_red_flag = false,
            has_viral_buff = false,
            lv3_lv4_discount = 0.0,
            online_order_mult = 1.0,
            crit_streak = 0,
            max_crit_streak = 0,
            unlocked_skus = {
                sku_plain = true,
                sku_egg = true,
            },
            active_sku_id = "sku_egg",
            total_profit = 0.0,
            total_revenue = 0.0,
            total_served = 0,
            crit_served = 0,
        },

        startup = {
            active = false,
            bp_signed = false,
            route_id = "SU-02",
            company_name = "微光效率工具",
            industry_tag = "互联网",
            level = 1,
            mode = "bootstrap", -- "bootstrap" | "vc"
            company_cash = 0.0,
            valuation = 0.0,
            equity_player = 65.0,
            equity_partner = 35.0,
            equity_investor = 0.0,
            vc_round = "none",
            pmf = 0.0,
            pmf_reached = false,
            cac = 60.0,
            ltv = 95.0,
            ltv_cac_ratio = 1.58,
            unit_health = "yellow",
            daily_burn = 0.0,
            runway_days = 99.0,
            runway_alert = false,
            has_personal_guarantee = false,
            pivoted_to_opc = false,
            bankrupt_sealed = false,
            bankrupt_count = 0,
            cac_discount = 0.0,
            valuation_mult = 1.0,
            vc_investor_name = "",
            total_vc_raised = 0.0,
            vc_kpi_target_pmf = 0.0,
            vc_kpi_deadline_year = 0,
            vc_kpi_checked = false,
            vc_kpi_breached = false,
            server_income_timer = 0.0,
            team_size = 1,
            cofounder = {
                id = "zhou_zijie",
                name = "周子杰",
                role = "技术合伙人",
                skill = 72.0,
                trust = 78.0,
                active = false,
            },
            employees = {},
        },

        debt_and_buffs = {
            was_bankrupt = false,
            personal_debt = 0.0,
            debt_initial = 0.0,
            debt_paid = 0.0,
            debt_cleared = false,
            buff_demotion_strike = false,
            buff_demotion_days_left = 0,
        },

        finance = {
            deposit = 0.0,
            stock_value = 0.0,
            stock_cost = 0.0,
            has_house = false,
            house_value = 0.0,
            house_loan = 0.0,
            student_loan = 0.0,
        },

        family_state = {
            parents_rel = GameState.SafeNum(famOpt and famOpt.parents_rel, 74.0),
            partner_status = "single",
            partner_rel = 50.0,
            children = 0,
            key_moments_total = 0,
            key_moments_present = 0,
            npcs = buildInitialNpcs(),
        },

        events = {
            flags = {},
            last_headline = eraStart.headline or "2015年6月：夜市挂起二维码，咖啡馆里人人攥着计划书。",
        },
        flags = {},
        memory = {
            flags = {},
            records = {},
            callbacks_fired = {},
            scars = {},
            receipt_deeds = {},
        },
        synergy_deck = {
            max_slots = 4,
            slots = { false, false, false, false, false, false },
            unlocked_cards = {},
            equipped_map = {},
        },
        ai_reply = {
            enabled = false,
            count = 0,
            targets = {},
            samples = {},
            exposed_2030 = false,
        },
        judas_state = {
            risk_score = 0,
            triggered = false,
            resolved = false,
            choice_id = nil,
            trigger_year = 0,
            betrayed_npc = "chen_xiaoman",
        },
        black_swan_done = {},
        npc_trust = buildInitialNpcTrust(),
        era_feed_state = {
            read_ids = {},
            replied_ids = {},
            liked_ids = {},
            pushed_news = {},
        },
        unlocked_secrets = {},
        played_scenes = {},
        fastStoryMode = false,

        stats = {
            days_completed = 0,
            total_served = 0,
            linmo_served = 0,
            bugs_fixed = 0,
            quests_completed = 0,
            era_transitions = 0,
            mood_weighted_sum = 0.0,
            mood_weight_total = 0.0,
            health_sum = 0.0,
            health_samples = 0,
            overdraft_days = 0,
            hospital_count = 0,
            regret_points = 0.0,
            returned_hometown = (cityId == "county"),
            max_net_worth = initCash + 0.0,
            era_choices = {},
            milestones = {},
            timeline = {},
        },
    }

    if type(eduOpt) == "table" and type(eduOpt.skill_bonus) == "table" then
        for k, val in pairs(eduOpt.skill_bonus) do
            if state.skills[k] ~= nil then
                state.skills[k] = GameState.Clamp(GameState.SafeNum(val, state.skills[k]), 0.0, 100.0)
            elseif state.resources[k] ~= nil then
                state.resources[k] = GameState.Clamp(state.resources[k] + GameState.SafeNum(val, 0.0), 0.0, 100.0)
            end
        end
    end

    GameState.AddTimeline(state, string.format("%d年6月毕业第一晚，踏出大学南门重来一次。", startYear), "start")
    return state
end

--- 获取 3D 极简 HUD 顶栏摘要
---@param state table
---@return table
function GameState.GetHudSummary(state)
    local w = state.world
    local b = state.buildings
    local layout = GameState.GetWorldLayout()
    local zoneName = (layout and type(layout.GetZoneName) == "function") and layout.GetZoneName(w.zone) or "毕业街区"
    local h = math.floor(GameState.SafeNum(w.hour, 17.5))
    local m = math.floor((GameState.SafeNum(w.hour, 17.5) - h) * 60.0 + 0.5)
    if m >= 60 then
        h = h + 1
        m = 0
    end
    local phaseLabel = "夜市"
    if w.hour < 13.0 then
        phaseLabel = "上午"
    elseif w.hour < 17.5 then
        phaseLabel = "午后"
    elseif w.hour >= 23.5 then
        phaseLabel = "日结"
    end

    local hourVal = GameState.SafeNum(w.hour, 17.5)
    local isDaytime = (hourVal >= 6.0 and hourVal < 18.0)
    local weatherLabel = (w.weather == "rain") and "阵雨" or (isDaytime and "晴日" or "晴夜")

    local netWorth = GameState.GetNetWorth(state)
    return {
        year = math.floor(GameState.SafeNum(state.year, 2015)),
        start_year = math.floor(GameState.SafeNum(state.start_year, 2015)),
        era_archetype = state.era_archetype or "era_mobile_boom",
        story_track = GameState.ResolveStoryTrack(state),
        era_group = w.era_group,
        unlocked_districts = (type(w.unlocked_districts) == "table") and w.unlocked_districts or { west = false, east = false, north = false },
        phone_unread = math.floor(GameState.SafeNum(state.phone_unread, 0)),
        day = math.floor(GameState.SafeNum(w.day, 1)),
        hour = w.hour,
        time_text = string.format("%02d:%02d", h, m),
        phase_label = phaseLabel,
        weather = w.weather,
        weather_label = weatherLabel,
        zone = w.zone,
        zone_name = zoneName,
        cash = state.resources.cash,
        cash_text = GameState.FormatMoney(state.resources.cash),
        net_worth = netWorth,
        net_worth_text = GameState.FormatMoney(netWorth),
        stamina = math.floor(GameState.SafeNum(state.resources.stamina, 100.0) + 0.5),
        stamina_max = math.floor(GameState.SafeNum(state.resources.stamina_max, 100.0) + 0.5),
        reputation = math.floor(GameState.SafeNum(state.resources.reputation, 12.0) + 0.5),
        blueprint = math.floor(GameState.SafeNum(state.resources.blueprint, 0)),
        stall_level = b.stall_level,
        stall_stock = b.stall_stock,
        stall_cashbox = b.stall_cashbox,
        rain_awning_up = b.rain_awning_up,
        has_parttime_helper = b.has_parttime_helper,
        helper_count = math.floor(GameState.SafeNum(b.helper_count, b.has_parttime_helper and 1 or 0)),
        office_rented = b.office_rented,
        office_bug_active = b.office_bug_active,
        runway_days = state.startup.runway_days,
        runway_alert = state.startup.runway_alert,
        headline = state.events.last_headline,
    }
end

return GameState
