--- L4 记忆碎片商店、结局与称号图鉴、历局对比与二周目继承服务
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")
local SaveManager = require("core.SaveManager")
local AchievementBridge = require("core.AchievementBridge")

---@class MetaProgressService
local MetaProgressService = {}

local DAILY_SEED_FLAVORS = {
    {
        title = "烟火黄金夜",
        desc = "今日限定：初始口碑与熟客高涨，夜市客流更旺，适合冲刺摊位旗舰店。",
        modifiers = { reputation = 8, regulars = 10, online_order_mult_add = 0.15 },
    },
    {
        title = "极客车库日",
        desc = "今日限定：初始技术与蓝图加持，抢先开启孵化楼研发与 AI 转型。",
        modifiers = { tech = 8, blueprint = 2 },
    },
    {
        title = "暖心小城行",
        desc = "今日限定：心态与亲情充沛，适合体验慢节奏生活与全员高好感羁绊。",
        modifiers = { mood = 10, parents_rel = 10, health = 8 },
    },
    {
        title = "资本试炼场",
        desc = "今日限定：初始商业与人脉起飞，挑战精准控跑道与融资对赌。",
        modifiers = { business = 8, network = 10, cash = 1500 },
    },
    {
        title = "双倍灵感日",
        desc = "今日限定：自带 3 点灵感蓝图与口才加成，迅速点亮蓝图研发树。",
        modifiers = { blueprint = 3, eloquence = 6 },
    },
    {
        title = "逆风翻盘局",
        desc = "今日限定：勇气与体力拉满，不惧风雨起落走出高分人生。",
        modifiers = { courage = 10, stamina_skill = 8, cash = 1000 },
    },
}

local SHOP_ITEMS = {
    {
        id = "meta_start_cash",
        name = "创业启动锦囊",
        desc = "开新局时额外携带 ¥2,000 个人启动资金，起步更从容。",
        cost = 8,
    },
    {
        id = "meta_cook_eloquence",
        name = "夜市老手直觉",
        desc = "开新局时商业、口才、技术初始各 +5 点。",
        cost = 6,
    },
    {
        id = "meta_era_foresight",
        name = "时代先知简报",
        desc = "开新局自带 2018 风口前瞻视野，初始声望 +8。",
        cost = 10,
    },
    {
        id = "meta_keep_deluxe_sku",
        name = "秘传双蛋加肠方",
        desc = "开新局直接保留【加肠双蛋烤冷面】配方，客单价一步到位。",
        cost = 12,
    },
    {
        id = "meta_blueprint_seed",
        name = "研发先知蓝图",
        desc = "开新局额外获得 2 点蓝图，可抢先点亮首个研发树节点。",
        cost = 12,
    },
    {
        id = "meta_ng_plus_mark",
        name = "二周目·如果当年",
        desc = "解锁二周目先知标记（ng_plus），开局心态 +10、声望 +5、全技能 +3。",
        cost = 15,
    },
}

local SHOP_BY_ID = {}
for i = 1, #SHOP_ITEMS do
    SHOP_BY_ID[SHOP_ITEMS[i].id] = SHOP_ITEMS[i]
end

local FALLBACK_ENDINGS = {
    { id = "overwork", name = "透支的青春", desc = "长期透支健康，医院病历成了最沉重的账单。" },
    { id = "comeback", name = "跌倒后再站起来", desc = "经历创业查封与债务低谷，靠双手还清债务东山再起。" },
    { id = "lonely_peak", name = "高处不胜寒", desc = "事业与财富登顶，却在奔忙中疏远了身边的人。" },
    { id = "fame", name = "名字被记住", desc = "以作品与口碑赢得全城尊敬，成就与声望双高。" },
    { id = "wealthy", name = "时代弄潮儿", desc = "踩中二十年时代浪潮，实现财务自由。" },
    { id = "hometown", name = "小城灯火", desc = "回到熟悉的小城陪伴家人，岁月安稳。" },
    { id = "simple_joy", name = "烟火清欢", desc = "不必大富大贵，有爱人挚友与一盏暖灯便已足够。" },
    { id = "ordinary", name = "普通人的一生", desc = "平凡却认真地走过二十年，每一步都算数。" },
}

local FALLBACK_TITLES = {
    { id = "comeback_king", name = "跌倒过的人" },
    { id = "take_off_gown", name = "脱下长衫" },
    { id = "opc_pioneer", name = "一人成军" },
    { id = "sauce_master", name = "一勺酱打天下" },
    { id = "era_surfer", name = "时代弄潮儿" },
    { id = "midnight_diner", name = "深夜食堂" },
    { id = "ten_year_shop", name = "十年一店" },
    { id = "loyal_partner", name = "同舟共济" },
    { id = "self_made", name = "自力更生" },
    { id = "capital_rider", name = "资本博弈手" },
    { id = "long_term_love", name = "雨夜撑伞人" },
    { id = "health_champ", name = "跑完全马的同龄人" },
    { id = "brave_leap", name = "孤勇者" },
    { id = "ordinary_hero", name = "烟火普通人" },
}

--- 获取记忆碎片商店商品列表
---@return table[]
function MetaProgressService.GetShopItems()
    local meta = SaveManager.LoadMeta()
    local shards = math.max(0, math.floor(tonumber(meta.memory_shards) or 0))
    local purchased = type(meta.purchased_upgrades) == "table" and meta.purchased_upgrades or {}
    local out = {}
    for i = 1, #SHOP_ITEMS do
        local item = SHOP_ITEMS[i]
        local owned = purchased[item.id] == true
        table.insert(out, {
            id = item.id,
            name = item.name,
            desc = item.desc,
            cost = item.cost,
            purchased = owned,
            can_buy = (not owned) and (shards >= item.cost),
        })
    end
    return out
end

--- 消耗记忆碎片购买永久周目继承升级
---@param upgradeId string
---@return boolean ok, string msg
function MetaProgressService.PurchaseUpgrade(upgradeId)
    local def = SHOP_BY_ID[upgradeId]
    if not def then
        return false, "未找到指定商店项目。"
    end
    local meta = SaveManager.LoadMeta()
    if type(meta.purchased_upgrades) ~= "table" then
        meta.purchased_upgrades = {}
    end
    if meta.purchased_upgrades[upgradeId] == true then
        return false, string.format("【%s】已购买，新开局自动生效。", def.name)
    end
    local shards = math.max(0, math.floor(tonumber(meta.memory_shards) or 0))
    if shards < def.cost then
        return false, string.format("记忆碎片不足，购买【%s】需要 %d 碎片（当前 %d）。", def.name, def.cost, shards)
    end

    meta.memory_shards = shards - def.cost
    meta.purchased_upgrades[upgradeId] = true
    SaveManager.SaveMeta(meta)
    return true, string.format("兑换成功！【%s】将在下一次新开局自动生效（剩余 %d 碎片）。", def.name, meta.memory_shards)
end

--- 新开局时应用已购买的元进度继承加成（opts.skipMeta=true 时跳过，隔离测试预设）
---@param state table
---@param opts? { skipMeta?: boolean, skip_meta?: boolean }
---@return string[] appliedIds
function MetaProgressService.ApplyToNewRun(state, opts)
    local applied = {}
    if type(state) ~= "table" then
        return applied
    end
    if type(opts) == "table" and (opts.skipMeta == true or opts.skip_meta == true) then
        return applied
    end
    local meta = SaveManager.LoadMeta()
    local purchased = type(meta.purchased_upgrades) == "table" and meta.purchased_upgrades or {}
    if type(state.meta_bonuses) ~= "table" then
        state.meta_bonuses = {}
    end

    if purchased["meta_start_cash"] == true and not state.meta_bonuses["meta_start_cash"] then
        state.resources.cash = GameState.SafeNum(state.resources.cash, 0.0) + 2000.0
        state.meta_bonuses["meta_start_cash"] = true
        table.insert(applied, "meta_start_cash")
    end
    if purchased["meta_cook_eloquence"] == true and not state.meta_bonuses["meta_cook_eloquence"] then
        state.skills.business = GameState.Clamp(state.skills.business + 5.0, 0.0, 100.0)
        state.skills.eloquence = GameState.Clamp(state.skills.eloquence + 5.0, 0.0, 100.0)
        state.skills.tech = GameState.Clamp(state.skills.tech + 5.0, 0.0, 100.0)
        state.meta_bonuses["meta_cook_eloquence"] = true
        table.insert(applied, "meta_cook_eloquence")
    end
    if purchased["meta_era_foresight"] == true and not state.meta_bonuses["meta_era_foresight"] then
        state.resources.reputation = GameState.Clamp(state.resources.reputation + 8.0, 0.0, 100.0)
        GameState.SetFlag(state, "meta_era_foresight", true)
        state.meta_bonuses["meta_era_foresight"] = true
        table.insert(applied, "meta_era_foresight")
    end
    if purchased["meta_keep_deluxe_sku"] == true and not state.meta_bonuses["meta_keep_deluxe_sku"] then
        if state.stall and type(state.stall.unlocked_skus) == "table" then
            state.stall.unlocked_skus["sku_deluxe"] = true
        end
        state.meta_bonuses["meta_keep_deluxe_sku"] = true
        table.insert(applied, "meta_keep_deluxe_sku")
    end
    if purchased["meta_blueprint_seed"] == true and not state.meta_bonuses["meta_blueprint_seed"] then
        state.resources.blueprint = math.floor(GameState.SafeNum(state.resources.blueprint, 0)) + 2
        state.meta_bonuses["meta_blueprint_seed"] = true
        table.insert(applied, "meta_blueprint_seed")
    end
    if purchased["meta_ng_plus_mark"] == true and not state.meta_bonuses["meta_ng_plus_mark"] then
        state.ng_plus = true
        state.resources.mood = GameState.Clamp(state.resources.mood + 10.0, 0.0, 100.0)
        state.resources.reputation = GameState.Clamp(state.resources.reputation + 5.0, 0.0, 100.0)
        for i = 1, #GameState.SKILL_KEYS do
            local k = GameState.SKILL_KEYS[i]
            state.skills[k] = GameState.Clamp(GameState.SafeNum(state.skills[k], 16.0) + 3.0, 0.0, 100.0)
        end
        state.meta_bonuses["meta_ng_plus_mark"] = true
        table.insert(applied, "meta_ng_plus_mark")
    end

    if #applied > 0 then
        GameState.AddTimeline(state, string.format("记忆碎片继承已激活（%d 项周目加成生效）！", #applied), "start")
    end
    return applied
end

--- L5：按当天日期生成确定性每日人生挑战种子与风味修正
---@return table { date_key: string, seed: integer, title: string, desc: string, modifiers: table }
function MetaProgressService.GetDailySeed()
    local dateKey = "2026-01-01"
    local okDate, str = pcall(os.date, "%Y-%m-%d")
    if okDate and type(str) == "string" and #str >= 8 then
        dateKey = str
    end
    local hash = 201506
    for i = 1, #dateKey do
        hash = (hash * 131 + string.byte(dateKey, i)) % 2147483647
    end
    local idx = (hash % #DAILY_SEED_FLAVORS) + 1
    local flavor = DAILY_SEED_FLAVORS[idx] or DAILY_SEED_FLAVORS[1]
    return {
        date_key = dateKey,
        seed = hash,
        title = flavor.title,
        desc = flavor.desc,
        modifiers = flavor.modifiers,
    }
end

--- P0-04：统一将每日挑战词条真正落盘到新局状态（彻底消除 main.lua 与 DAILY_SEED_FLAVORS 键名失配）
---@param state table
---@param dailySeed table|nil
---@return boolean applied, string[] appliedKeys
function MetaProgressService.ApplyDailySeed(state, dailySeed)
    local appliedKeys = {}
    if type(state) ~= "table" or type(dailySeed) ~= "table" then
        return false, appliedKeys
    end
    if state.daily_seed_applied == true then
        return false, appliedKeys
    end

    local mods = type(dailySeed.modifiers) == "table" and dailySeed.modifiers or {}
    local eff = {}
    local skillsEff = {}
    local hasSkill = false

    local cashDelta = mods.cash ~= nil and mods.cash or mods.cash_delta
    if type(cashDelta) == "number" and cashDelta ~= 0 then
        eff.cash = cashDelta
        table.insert(appliedKeys, "cash")
    end

    local bpDelta = mods.blueprint ~= nil and mods.blueprint or mods.blueprint_delta
    if type(bpDelta) == "number" and bpDelta ~= 0 then
        eff.blueprint = math.floor(bpDelta)
        table.insert(appliedKeys, "blueprint")
    end

    local repDelta = mods.reputation ~= nil and mods.reputation or (mods.reputation_delta ~= nil and mods.reputation_delta or mods.rep)
    if type(repDelta) == "number" and repDelta ~= 0 then
        eff.reputation = repDelta
        table.insert(appliedKeys, "reputation")
    end

    if type(mods.regulars) == "number" and mods.regulars ~= 0 then
        eff.regulars = mods.regulars
        table.insert(appliedKeys, "regulars")
    end
    if type(mods.mood) == "number" and mods.mood ~= 0 then
        eff.mood = mods.mood
        table.insert(appliedKeys, "mood")
    end
    if type(mods.health) == "number" and mods.health ~= 0 then
        eff.health = mods.health
        table.insert(appliedKeys, "health")
    end
    if type(mods.network) == "number" and mods.network ~= 0 then
        eff.network = mods.network
        table.insert(appliedKeys, "network")
    end
    if type(mods.parents_rel) == "number" and mods.parents_rel ~= 0 then
        eff.parents_rel = mods.parents_rel
        table.insert(appliedKeys, "parents_rel")
    end

    local skillMapping = {
        knowledge = "knowledge",
        tech = "tech",
        eloquence = "eloquence",
        business = "business",
        creativity = "creativity",
        courage = "courage",
        stamina_skill = "stamina",
    }
    for srcKey, targetSkill in pairs(skillMapping) do
        if type(mods[srcKey]) == "number" and mods[srcKey] ~= 0 then
            skillsEff[targetSkill] = mods[srcKey]
            hasSkill = true
            table.insert(appliedKeys, srcKey)
        end
    end
    if hasSkill then
        eff.skills = skillsEff
    end

    if next(eff) ~= nil then
        GameState.ApplyEffects(state, eff)
    end

    if type(mods.online_order_mult_add) == "number" and mods.online_order_mult_add ~= 0 and type(state.stall) == "table" then
        state.stall.online_order_mult = GameState.Clamp(
            GameState.SafeNum(state.stall.online_order_mult, 1.0) + mods.online_order_mult_add,
            0.50,
            3.00
        )
        table.insert(appliedKeys, "online_order_mult_add")
    end

    if type(dailySeed.seed) == "number" and dailySeed.seed > 0 then
        state.rng_state = math.floor(dailySeed.seed)
    end
    state.daily_seed = dailySeed.date_key or dailySeed.seed
    state.daily_seed_title = tostring(dailySeed.title or "每日挑战")
    state.daily_seed_applied = true

    if #appliedKeys > 0 then
        GameState.AddTimeline(state, string.format("每日挑战【%s】词条已激活（%d 项加成生效）！", state.daily_seed_title, #appliedKeys), "start")
    end
    return #appliedKeys > 0, appliedKeys
end

--- L5：拉取云端最佳摘要（离线或无 clientCloud 时返回本地最佳记录兜底）
---@param cb? fun(summary: table)
---@return table localSummary
function MetaProgressService.FetchLeaderboardSummary(cb)
    local meta = SaveManager.LoadMeta()
    local localSummary = {
        best_score = math.max(0, math.floor(tonumber(meta.best_score) or 0)),
        best_wealth_wan = math.max(0, math.floor(tonumber(meta.best_wealth_wan) or 0)),
        total_runs = math.max(0, math.floor(tonumber(meta.total_runs) or 0)),
        memory_shards = math.max(0, math.floor(tonumber(meta.memory_shards) or 0)),
        source = "local",
    }
    local started = SaveManager.FetchCloudSummary({
        ok = function(mergedMeta)
            local cloudSummary = {
                best_score = math.max(0, math.floor(tonumber(mergedMeta.best_score) or 0)),
                best_wealth_wan = math.max(0, math.floor(tonumber(mergedMeta.best_wealth_wan) or 0)),
                total_runs = math.max(0, math.floor(tonumber(mergedMeta.total_runs) or 0)),
                memory_shards = math.max(0, math.floor(tonumber(mergedMeta.memory_shards) or 0)),
                source = "cloud",
            }
            if type(cb) == "function" then
                cb(cloudSummary)
            end
        end,
        error = function()
            if type(cb) == "function" then
                cb(localSummary)
            end
        end,
        timeout = function()
            if type(cb) == "function" then
                cb(localSummary)
            end
        end,
    })
    if not started and type(cb) == "function" then
        cb(localSummary)
    end
    return localSummary
end

--- 获取完整图鉴、商店、成就、云端摘要与历局对比数据（供 ShowMetaGalleryModal 使用）
---@return table
function MetaProgressService.GetGalleryData()
    local meta = SaveManager.LoadMeta()
    local unlockedEndings = type(meta.unlocked_endings) == "table" and meta.unlocked_endings or {}
    local unlockedTitles = type(meta.unlocked_titles) == "table" and meta.unlocked_titles or {}
    local npcsData = GameState.GetNpcsData()

    local endings = {}
    local endingsById = (npcsData and type(npcsData.endings_by_id) == "table") and npcsData.endings_by_id or {}
    for i = 1, #FALLBACK_ENDINGS do
        local fe = FALLBACK_ENDINGS[i]
        local def = endingsById[fe.id]
        table.insert(endings, {
            id = fe.id,
            name = (def and (def.title or def.type_name)) or fe.name,
            unlocked = unlockedEndings[fe.id] == true,
            desc = (def and def.summary) or fe.desc,
        })
    end

    local titles = {}
    local titlesById = (npcsData and type(npcsData.titles_by_id) == "table") and npcsData.titles_by_id or {}
    for i = 1, #FALLBACK_TITLES do
        local ft = FALLBACK_TITLES[i]
        local def = titlesById[ft.id]
        table.insert(titles, {
            id = ft.id,
            name = (def and def.name) or ft.name,
            unlocked = unlockedTitles[ft.id] == true,
            desc = (def and def.desc) or "",
        })
    end

    local bestScore = math.max(0, math.floor(tonumber(meta.best_score) or 0))
    local bestWealthWan = math.max(0, math.floor(tonumber(meta.best_wealth_wan) or 0))
    local totalRuns = math.max(0, math.floor(tonumber(meta.total_runs) or 0))
    local shards = math.max(0, math.floor(tonumber(meta.memory_shards) or 0))

    return {
        shards = shards,
        total_runs = totalRuns,
        best_score = bestScore,
        best_wealth_wan = bestWealthWan,
        endings = endings,
        titles = titles,
        achievements = AchievementBridge.GetAllAchievements(),
        cloud_summary = {
            best_score = bestScore,
            best_wealth_wan = bestWealthWan,
            total_runs = totalRuns,
            memory_shards = shards,
            source = "local",
        },
        daily_seed = MetaProgressService.GetDailySeed(),
        history = type(meta.history) == "table" and meta.history or {},
        shop = MetaProgressService.GetShopItems(),
    }
end

return MetaProgressService
