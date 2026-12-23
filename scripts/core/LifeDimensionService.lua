--- L1 NPC 好感特权数值落地 + L2 人生维度（买房置业/回家探亲/休养回血/开局设定修正/过劳与月供日结）
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，金额统一半角 ¥
local GameState = require("core.GameState")
local Economy = require("core.Economy")
local MemoryService = require("core.MemoryService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")

---@class LifeDimensionService
local LifeDimensionService = {}

local ORIGIN_BACKGROUNDS = {
    {
        id = "student_loan",
        name = "小镇做题家",
        tagline = "背 ¥6,000 助学贷 · 技能成长 +35% · 谈判抗压",
        pros = "全技能成长 +35%、学识+4/勇气+3，商务谈判时心态更抗压",
        cons = "开局背负 ¥6,000 助学贷（每日低息扣还），初期现金流容错收紧",
        desc = "靠自己考进省会大学，背着 ¥6,000 助学贷起步，但学习悟性与谈判韧性远超同龄人。",
        badge = "高成长/负贷",
        tag = "[助学贷/成长+35%]",
        tagTone = "blue",
        student_loan = 6000.0,
        skill_growth_mult = 1.35,
        negotiation_composure = true,
    },
    {
        id = "family_shop",
        name = "城郊老铺家庭",
        tagline = "进货 -15% · 退路金 +¥1,800 · 家人催稳拉扯",
        pros = "熟悉批发行情进货 -15%，首夜退路金 +¥1,800，商业基础 +3",
        cons = "家里常盼你早点求稳，每隔数日触发家人催稳消息拉扯亲情与心态",
        desc = "父母在城郊经营小铺多年，给了你进货渠道与退路金，却也总催着你安稳考编或回家接班。",
        badge = "低成本/催稳",
        tag = "[进货-15%/催稳]",
        tagTone = "amber",
        stock_discount = 0.15,
        savings_bonus = 1800.0,
        family_pressure = true,
    },
    {
        id = "tech_geek",
        name = "极客斜杠",
        tagline = "技术 +2 · 半成品 PMF +12 · 体力上限低易过劳",
        pros = "自带技术 +2 与宿舍半成品开源代码（创业初始 PMF +12）",
        cons = "常年熬夜写代码导致体力上限降至 84，且低体力更易触发过劳掉健康",
        desc = "大三就泡在开源社区与外包接单，手头已攒下半成品代码，只是长期熬夜透支了体能上限。",
        badge = "高PMF/脆体",
        tag = "[PMF+12/低体力]",
        tagTone = "purple",
        tech_bonus = 2.0,
        pmf_bonus = 12.0,
        stamina_max = 84.0,
        overwork_stamina_threshold = 20.0,
    },
    {
        id = "drifter",
        name = "跨城漂泊者",
        tagline = "日房租压力 · 客单/机遇与估值天花板 +18%",
        pros = "人脉 +6，经营机遇折算与公司估值天花板永久 +18%",
        cons = "买房前每日需付 ¥45 跨城合租房租，前期现金压力更明显",
        desc = "独自拎箱跨省打拼，每月交着合租房租，但也见识更广、更敢冲刺高客单与高估值。",
        badge = "高天花板/房租",
        tag = "[估值+18%/日租]",
        tagTone = "orange",
        daily_rent = 45.0,
        valuation_mult_add = 0.18,
        price_bonus_mult = 0.18,
    },
}

local ORIGIN_CITIES = {
    {
        id = "tier1",
        name = "一线大都市",
        short = "一线",
        tagline = "估值/机遇拉满 · 高房租高竞争",
        pros = "人脉起点 +8，公司估值上限 +15%，高消费市场天花板更高",
        cons = "买房前每日额外合租生活开销 +¥35，节奏更紧凑",
        desc = "创投、流量与高薪机会最密集的一线都市，但高租金也会持续考验现金流。",
        income_mult = 1.5,
        cost_mult = 1.25,
        daily_rent_add = 35.0,
        valuation_mult_add = 0.15,
        network_bonus = 8.0,
    },
    {
        id = "tier2",
        name = "新一线省会",
        short = "新一线",
        tagline = "均衡起盘 · 经典大学城节奏",
        pros = "物价与机会最均衡，摆摊与孵化楼双线发展从容稳健",
        cons = "无极端红利亦无额外租金压力",
        desc = "充满大学城烟火气的新一线省会，生活成本适中，是经典起盘之选。",
        income_mult = 1.0,
        cost_mult = 1.0,
        daily_rent_add = 0.0,
        valuation_mult_add = 0.0,
        network_bonus = 0.0,
    },
    {
        id = "county",
        name = "烟火县城",
        short = "县城",
        tagline = "低开销高亲情 · 熟人社会口碑快",
        pros = "亲情 +10、心态 +5，进货成本再省 8%，无高额房租焦虑",
        cons = "创投估值倍率相对温和（-10%），更依赖实体与私域复购",
        desc = "熟人社会的烟火小城，物价亲民、离家更近，做实业与口碑生意格外扎实。",
        income_mult = 0.65,
        cost_mult = 0.85,
        daily_rent_add = 0.0,
        valuation_mult_add = -0.10,
        stock_discount_add = 0.08,
        parents_rel_bonus = 10.0,
    },
}

local ORIGIN_TRAITS = {
    {
        id = "negotiator",
        name = "嘴替谈判手",
        tagline = "谈判解锁隐藏压价/拆穿选项",
        desc = "口才 +4；在商务/房租/融资多轮谈判中直接解锁隐藏压价与拆穿破绽选项，筹码拉扯更具优势。",
        badge = "谈判破局",
        tag = "[谈判破局]",
    },
    {
        id = "night_owl",
        name = "铁胃夜猫",
        tagline = "夜市黄金档效率 +20% · 过劳伤害减半",
        desc = "17:30 后夜市黄金档客流与出餐效率 +20%，熬夜低体力导致的过劳健康损失减半（-8 → -4）。",
        badge = "夜市爆肝",
        tag = "[夜市爆肝]",
    },
    {
        id = "hometown_net",
        name = "老乡人脉",
        tagline = "老陈 / 梅姐初始好感 +25",
        desc = "老乡遍街区：老陈与梅姐初始好感各 +25，更快解锁黄金合规摊位与无息周转金扶持。",
        badge = "街坊熟人",
        tag = "[街坊熟人]",
    },
    {
        id = "frugal_master",
        name = "抠门账房",
        tagline = "进货/运营开销 -12% · 识破合同隐藏条款",
        desc = "食材进货、合租房租与公司日常消耗 -12%，合同谈判时自动高亮识破霸王隐藏条款。",
        badge = "降本排雷",
        tag = "[降本排雷]",
    },
}

local DISTRICT_META = {
    west = {
        id = "west",
        name = "老城居民社区",
        req_text = "摊位达 Lv2 / 进入 2018 年 / 2008 实业与 2020 保供开局解锁",
    },
    east = {
        id = "east",
        name = "滨江创意园",
        req_text = "租下孵化楼 101 / 完成西区铺面或保供谈判 / 2024 AI 开局解锁",
    },
    north = {
        id = "north",
        name = "星云金融算力广场",
        req_text = "进入 2020 年 / 完成融资 / 2024 AI OPC 开局解锁",
    },
}

---@param list table[]
---@param id string
---@return table|nil
local function findItemById(list, id)
    if type(list) ~= "table" or type(id) ~= "string" then
        return nil
    end
    for i = 1, #list do
        if list[i].id == id then
            return list[i]
        end
    end
    return nil
end

---@param src table
---@return table
local function shallowCopyListOfTables(src)
    local out = {}
    for i = 1, #src do
        local row = {}
        for k, v in pairs(src[i]) do
            row[k] = v
        end
        table.insert(out, row)
    end
    return out
end

local HOUSING_CATALOG = {
    {
        id = "house_old_town",
        name = "老城小户型",
        down_payment = 35000.0,
        daily_mortgage = 120.0,
        asset_value = 120000.0,
        desc = "老小区温馨一居，告别租房漂泊，在城市真正安家落脚。",
    },
    {
        id = "house_suburb_2br",
        name = "近郊阳光两居",
        down_payment = 85000.0,
        daily_mortgage = 260.0,
        asset_value = 280000.0,
        desc = "地铁沿线南北通透两居，接父母同住更舒心，家庭与心态双提升。",
    },
    {
        id = "house_city_3br",
        name = "市区改善三居",
        down_payment = 180000.0,
        daily_mortgage = 520.0,
        asset_value = 600000.0,
        desc = "核心地段宽敞三居大宅，显著拉高净资产与人生体面度。",
    },
}

local NPC_PERK_DEFS = {
    {
        npc_id = "lao_chen",
        fallback_name = "老陈",
        tier_req = 50,
        perk_title = "黄金合规摊位",
        perk_desc = "好感 ≥ 50：老陈照应夜市黄金动线，摊位客流 +12%（被动生效）。",
        action_id = nil,
        action_label = nil,
    },
    {
        npc_id = "lin_mo",
        fallback_name = "林默",
        tier_req = 50,
        perk_title = "小程序线上订单",
        perk_desc = "好感 ≥ 50：接入林默开发的点单小程序，线上订单客流乘数 +0.18（被动生效）。",
        action_id = nil,
        action_label = nil,
    },
    {
        npc_id = "mei_jie",
        fallback_name = "梅姐",
        tier_req = 50,
        perk_title = "梅姐无息周转金",
        perk_desc = "好感 ≥ 50：可向梅姐借一笔 ¥3,000 无息周转金应急（一次性）。",
        action_id = "mei_jie_loan",
        action_label = "领 ¥3,000 周转金",
    },
    {
        npc_id = "gu_mingchuan",
        fallback_name = "顾明川",
        tier_req = 60,
        perk_title = "天使过桥资金",
        perk_desc = "好感 ≥ 60：可向顾明川申请 ¥35,000 过桥资金注入公司专户（一次性，需公司在营）。",
        action_id = "gu_bridge_fund",
        action_label = "申请 ¥3.5万 过桥金",
    },
    {
        npc_id = "lu_zhiyuan",
        fallback_name = "陆志远",
        tier_req = 60,
        perk_title = "大厂渠道背书",
        perk_desc = "好感 ≥ 60：陆志远牵线企业级客户与出海资源，办公室日结营收 +12%（被动生效）。",
        action_id = nil,
        action_label = nil,
    },
}

---@param state table
---@return table
local function ensureLifeExt(state)
    if type(state.life_ext) ~= "table" then
        state.life_ext = {
            houses = {},
            owned_houses = 0,
            last_visit_parents_day = 0,
            last_rest_day = 0,
            daily_mortgage = 0.0,
            low_stamina_streak = 0,
            origin_applied = false,
        }
    end
    if type(state.life_ext.houses) ~= "table" then
        state.life_ext.houses = {}
    end
    if type(state.npc_perks_claimed) ~= "table" then
        state.npc_perks_claimed = {}
    end
    return state.life_ext
end

---@param state table|nil
---@param npcId string
---@return number, string
local function getNpcRelAndName(state, npcId, fallbackName)
    local npc = state and state.family_state and state.family_state.npcs and state.family_state.npcs[npcId]
    if type(npc) == "table" then
        return GameState.SafeNum(npc.relation, 0.0), npc.name or fallbackName or npcId
    end
    return 0.0, fallbackName or npcId
end

--- 同步被动 NPC 好感特权到 state.stall.online_order_mult（幂等，不另开第三入账口）
---@param state table|nil
function LifeDimensionService.SyncPassivePerks(state)
    if type(state) ~= "table" then
        return
    end
    ensureLifeExt(state)
    local linRel = getNpcRelAndName(state, "lin_mo", "林默")
    if linRel >= 50.0 and state.npc_perks_claimed["lin_mo_online_synced"] ~= true then
        state.npc_perks_claimed["lin_mo_online_synced"] = true
        if type(state.stall) == "table" then
            state.stall.online_order_mult = GameState.Clamp(
                GameState.SafeNum(state.stall.online_order_mult, 1.0) + 0.18,
                0.50,
                3.00
            )
        end
    end
    local chenRel = getNpcRelAndName(state, "lao_chen", "老陈")
    if chenRel >= 50.0 and state.npc_perks_claimed["lao_chen_traffic_synced"] ~= true then
        state.npc_perks_claimed["lao_chen_traffic_synced"] = true
        if type(state.stall) == "table" then
            state.stall.online_order_mult = GameState.Clamp(
                GameState.SafeNum(state.stall.online_order_mult, 1.0) + 0.12,
                0.50,
                3.00
            )
        end
    end
end

--- 查询被动 NPC 特权加成（供 StartupService / StallService 读取）
---@param state table|nil
---@param key string
---@return number
function LifeDimensionService.GetPassivePerkBonus(state, key)
    if type(state) ~= "table" then
        return 0.0
    end
    if key == "office_income_mult" then
        local luRel = getNpcRelAndName(state, "lu_zhiyuan", "陆志远")
        return (luRel >= 60.0) and 0.12 or 0.0
    elseif key == "stall_traffic_mult" then
        local chenRel = getNpcRelAndName(state, "lao_chen", "老陈")
        return (chenRel >= 50.0) and 0.12 or 0.0
    elseif key == "online_order_mult_add" then
        local linRel = getNpcRelAndName(state, "lin_mo", "林默")
        return (linRel >= 50.0) and 0.18 or 0.0
    end
    return 0.0
end

--- 获取可选房产置业列表（按当前年代 Economy.Scale 平滑缩放）
---@param state table
---@return table[]
function LifeDimensionService.GetHousingOptions(state)
    local ext = ensureLifeExt(state)
    local year = math.floor(GameState.SafeNum(state and state.year, 2015))
    local cash = GameState.SafeNum(state and state.resources and state.resources.cash, 0.0)
    local out = {}
    for i = 1, #HOUSING_CATALOG do
        local h = HOUSING_CATALOG[i]
        local down = Economy.Scale(h.down_payment, year, "cost")
        local mortgage = Economy.Scale(h.daily_mortgage, year, "cost")
        local assetVal = Economy.Scale(h.asset_value, year, "cost")
        local owned = ext.houses[h.id] ~= nil
        table.insert(out, {
            id = h.id,
            name = h.name,
            down_payment = down,
            down_payment_text = GameState.FormatMoney(down),
            daily_mortgage = mortgage,
            daily_mortgage_text = GameState.FormatMoney(mortgage),
            asset_value = assetVal,
            asset_value_text = GameState.FormatMoney(assetVal),
            owned = owned,
            can_buy = (not owned) and (cash >= down),
            desc = h.desc,
        })
    end
    return out
end

--- 购置房产（扣首付、计入净资产房产项、点亮 wish_house）
---@param state table
---@param houseId string
---@return boolean ok, string msg
function LifeDimensionService.BuyHouse(state, houseId)
    if type(state) ~= "table" or type(state.resources) ~= "table" then
        return false, "状态未初始化。"
    end
    local ext = ensureLifeExt(state)
    local options = LifeDimensionService.GetHousingOptions(state)
    local picked = nil
    for i = 1, #options do
        if options[i].id == houseId then
            picked = options[i]
            break
        end
    end
    if not picked then
        return false, "未找到对应房产信息。"
    end
    if picked.owned then
        return false, string.format("你已拥有【%s】。", picked.name)
    end
    if state.resources.cash < picked.down_payment then
        return false, string.format("购买【%s】首付需 %s，当前个人现金不足。", picked.name, picked.down_payment_text)
    end

    state.resources.cash = state.resources.cash - picked.down_payment
    ext.houses[picked.id] = {
        id = picked.id,
        name = picked.name,
        asset_value = picked.asset_value,
        daily_mortgage = picked.daily_mortgage,
        bought_year = math.floor(GameState.SafeNum(state.year, 2015)),
    }
    ext.owned_houses = math.floor(GameState.SafeNum(ext.owned_houses, 0)) + 1
    ext.daily_mortgage = GameState.SafeNum(ext.daily_mortgage, 0.0) + picked.daily_mortgage

    if type(state.finance) ~= "table" then
        state.finance = { deposit = 0.0, stock_value = 0.0, stock_cost = 0.0, has_house = false, house_value = 0.0, house_loan = 0.0 }
    end
    state.finance.has_house = true
    state.finance.house_value = GameState.SafeNum(state.finance.house_value, 0.0) + picked.asset_value
    state.finance.house_loan = GameState.SafeNum(state.finance.house_loan, 0.0) + math.max(0.0, picked.asset_value - picked.down_payment)

    if state.profile and type(state.profile.wishes) == "table" then
        for i = 1, #state.profile.wishes do
            if state.profile.wishes[i].id == "wish_house" then
                state.profile.wishes[i].done = true
            end
        end
    end

    state.resources.mood = GameState.Clamp(state.resources.mood + 15.0, 0.0, 100.0)
    state.resources.reputation = GameState.Clamp(state.resources.reputation + 8.0, 0.0, 100.0)
    if state.family_state then
        state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 70.0) + 10.0, 0.0, 100.0)
    end

    GameState.AddMilestone(state, "bought_" .. picked.id, "置业安家：" .. picked.name)
    GameState.AddTimeline(state, string.format("支付首付 %s 购入【%s】（估值 %s），在这座城市有了自己的家！", picked.down_payment_text, picked.name, picked.asset_value_text), "life")

    pcall(function()
        local QuestManager = require("core.QuestManager")
        if type(QuestManager) == "table" and type(QuestManager.Notify) == "function" then
            QuestManager.Notify(state, "buy_house", picked.id, 1)
            QuestManager.Notify(state, "buy_house", "*", 1)
        end
    end)

    return true, string.format("置业成功！已购入【%s】（首付 -%s，日供 %s），心态 +15、亲情 +10！", picked.name, picked.down_payment_text, picked.daily_mortgage_text)
end

--- 回家探望父母（每日限 1 次，提升亲情 +10、心态 +12）
---@param state table
---@return boolean ok, string msg
function LifeDimensionService.VisitParents(state)
    if type(state) ~= "table" or type(state.resources) ~= "table" then
        return false, "状态未初始化。"
    end
    local ext = ensureLifeExt(state)
    local curDay = math.floor(GameState.SafeNum(state.world and state.world.day, 1))
    if math.floor(GameState.SafeNum(ext.last_visit_parents_day, 0)) == curDay then
        return false, "今天已经探望过父母了，明天再抽空回家吧。"
    end
    local cost = Economy.Scale(120.0, state.year, "cost")
    if state.resources.cash < cost then
        return false, string.format("买点水果礼盒回家需要 %s，当前现金不足。", GameState.FormatMoney(cost))
    end
    if state.resources.stamina < 8.0 then
        return false, "当前体力过低，先休养恢复一点体力再出门探亲吧。"
    end

    state.resources.cash = state.resources.cash - cost
    state.resources.stamina = GameState.Clamp(state.resources.stamina - 8.0, 0.0, state.resources.stamina_max)
    state.resources.mood = GameState.Clamp(state.resources.mood + 12.0, 0.0, 100.0)
    if state.family_state then
        state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 70.0) + 10.0, 0.0, 100.0)
        state.family_state.key_moments_present = math.floor(GameState.SafeNum(state.family_state.key_moments_present, 0)) + 1
    end
    ext.last_visit_parents_day = curDay
    GameState.SetFlag(state, "visited_parents_once", true)
    GameState.AddTimeline(state, string.format("拎着水果回家陪父母吃顿饭（-%s），亲情 +10、心态 +12。", GameState.FormatMoney(cost)), "life")

    pcall(function()
        local QuestManager = require("core.QuestManager")
        if type(QuestManager) == "table" and type(QuestManager.Notify) == "function" then
            QuestManager.Notify(state, "visit_parents", "parents", 1)
            QuestManager.Notify(state, "visit_parents", "*", 1)
        end
    end)

    return true, string.format("回家陪父母吃了顿热乎饭（-%s）！亲情 +10、心态 +12！", GameState.FormatMoney(cost))
end

--- 休养回血（每日限 1 次，恢复健康 +15、体力 +30，缓解过劳）
---@param state table
---@return boolean ok, string msg
function LifeDimensionService.RestAndRecover(state)
    if type(state) ~= "table" or type(state.resources) ~= "table" then
        return false, "状态未初始化。"
    end
    local ext = ensureLifeExt(state)
    local curDay = math.floor(GameState.SafeNum(state.world and state.world.day, 1))
    if math.floor(GameState.SafeNum(ext.last_rest_day, 0)) == curDay then
        return false, "今天已经休养过了，保持好作息即可。"
    end
    local cost = Economy.Scale(60.0, state.year, "cost")
    local paid = (state.resources.cash >= cost) and cost or 0.0
    state.resources.cash = state.resources.cash - paid
    state.resources.health = GameState.Clamp(state.resources.health + 15.0, 0.0, 100.0)
    state.resources.stamina = GameState.Clamp(state.resources.stamina + 30.0, 0.0, state.resources.stamina_max)
    state.resources.mood = GameState.Clamp(state.resources.mood + 5.0, 0.0, 100.0)
    ext.low_stamina_streak = 0
    ext.last_rest_day = curDay
    return true, string.format("好好休养了一番%s！健康 +15、体力 +30、心态 +5！", paid > 0 and ("（-" .. GameState.FormatMoney(paid) .. "）") or "（免费公园散步）")
end

--- 获取 5 位核心 NPC 的好感特权列表（供人生面板羁绊区展示）
---@param state table
---@return table[]
function LifeDimensionService.GetNpcPerks(state)
    LifeDimensionService.SyncPassivePerks(state)
    local claimed = (state and type(state.npc_perks_claimed) == "table") and state.npc_perks_claimed or {}
    local out = {}
    for i = 1, #NPC_PERK_DEFS do
        local d = NPC_PERK_DEFS[i]
        local rel, name = getNpcRelAndName(state, d.npc_id, d.fallback_name)
        local unlocked = rel >= d.tier_req
        local isClaimed = claimed[d.npc_id] == true
        local canAct = false
        if unlocked and d.action_id ~= nil and not isClaimed then
            if d.npc_id == "gu_mingchuan" then
                canAct = (state.startup ~= nil and state.startup.active == true and not state.startup.bankrupt_sealed)
            else
                canAct = true
            end
        end
        table.insert(out, {
            npc_id = d.npc_id,
            portraitKey = "npc_" .. tostring(d.npc_id),
            name = name,
            relation = math.floor(rel + 0.5),
            trust = math.floor(GameState.GetNpcTrust(state, d.npc_id) + 0.5),
            tier_req = d.tier_req,
            unlocked = unlocked,
            claimed = isClaimed,
            perk_title = d.perk_title,
            perk_desc = d.perk_desc,
            action_id = d.action_id,
            action_label = isClaimed and "已领取" or d.action_label,
            can_act = canAct,
        })
    end
    return out
end

--- 获取 10 位 NPC 的完整杂志档案视图（NpcDossierView[]：立绘/年代身份/好感+信任双轨/秘密折页/待触发个人剧场）
---@param state table
---@return table[]
function LifeDimensionService.GetNpcDossiers(state)
    return NarrativeTheaterService.BuildNpcDossiers(state)
end

--- 获取「时代口袋」时代切片信息流（朋友圈 / 私人短信 / 头条快讯）
---@param state table
---@param opts? { kind?: string }
---@return table
function LifeDimensionService.GetEraFeed(state, opts)
    return NarrativeTheaterService.BuildEraSliceFeed(state, opts)
end

--- 获取本局已沉淀的长期记忆标记清单
---@param state table
---@return table[]
function LifeDimensionService.GetMemoryRecords(state)
    return MemoryService.GetAllRecords(state)
end

--- 触发主动 NPC 好感特权（梅姐无息周转金 ¥3,000 / 顾明川公司过桥资金 ¥35,000）
---@param state table
---@param npcId string
---@return boolean ok, string msg
function LifeDimensionService.TriggerNpcPerkAction(state, npcId)
    if type(state) ~= "table" then
        return false, "状态未初始化。"
    end
    ensureLifeExt(state)
    local perks = LifeDimensionService.GetNpcPerks(state)
    local target = nil
    for i = 1, #perks do
        if perks[i].npc_id == npcId then
            target = perks[i]
            break
        end
    end
    if not target or target.action_id == nil then
        return false, "该伙伴特权为被动生效，无需手动领取。"
    end
    if not target.unlocked then
        return false, string.format("与【%s】好感需达到 %d（当前 %d）才可启用此特权。", target.name, target.tier_req, target.relation)
    end
    if target.claimed then
        return false, string.format("【%s】的一次性扶持特权已经领取过了。", target.name)
    end

    if npcId == "mei_jie" then
        local amt = 3000.0
        state.resources.cash = state.resources.cash + amt
        state.npc_perks_claimed["mei_jie"] = true
        GameState.AddTimeline(state, string.format("梅姐雪中送炭，借来 %s 无息周转金！", GameState.FormatMoney(amt)), "life")
        return true, string.format("已领取梅姐无息周转金 +%s！", GameState.FormatMoney(amt))
    elseif npcId == "gu_mingchuan" then
        local su = state.startup
        if not su or not su.active or su.bankrupt_sealed then
            return false, "需先在孵化楼 101 正常经营公司，方可申请顾明川过桥资金。"
        end
        local amt = 35000.0
        su.company_cash = GameState.SafeNum(su.company_cash, 0.0) + amt
        state.npc_perks_claimed["gu_mingchuan"] = true
        pcall(function()
            local StartupService = require("core.StartupService")
            if type(StartupService) == "table" and type(StartupService.RecalculateMetrics) == "function" then
                StartupService.RecalculateMetrics(state)
            end
        end)
        GameState.AddTimeline(state, string.format("顾明川看好团队韧性，提供 %s 公司过桥资金！", GameState.FormatMoney(amt)), "startup")
        return true, string.format("已获顾明川过桥资金 +%s 注入公司专户！", GameState.FormatMoney(amt))
    end

    return false, "未支持该伙伴特权操作。"
end

--- 应用开局设定（学历/家庭/城市/人生观）的温和修正因子（幂等，不破坏首夜 ¥14,800 保底）
---@param state table
---@return boolean applied
function LifeDimensionService.ApplyOriginModifiers(state)
    if type(state) ~= "table" or type(state.profile) ~= "table" then
        return false
    end
    local ext = ensureLifeExt(state)
    if ext.origin_applied == true then
        return false
    end
    ext.origin_applied = true

    local p = state.profile
    local sk = state.skills or {}
    local res = state.resources or {}

    if p.education == "master" or p.education == "top" or p.education == "985" then
        sk.knowledge = GameState.Clamp(GameState.SafeNum(sk.knowledge, 22.0) + 4.0, 0.0, 100.0)
        sk.tech = GameState.Clamp(GameState.SafeNum(sk.tech, 18.0) + 4.0, 0.0, 100.0)
    elseif p.education == "vocational" or p.education == "college" then
        sk.business = GameState.Clamp(GameState.SafeNum(sk.business, 16.0) + 4.0, 0.0, 100.0)
        sk.stamina = GameState.Clamp(GameState.SafeNum(sk.stamina, 26.0) + 4.0, 0.0, 100.0)
    end

    if p.family == "welloff" or p.family == "rich" then
        p.locked_graduation_savings = GameState.SafeNum(p.locked_graduation_savings, 14800.0) + 2000.0
        res.mood = GameState.Clamp(GameState.SafeNum(res.mood, 74.0) + 4.0, 0.0, 100.0)
    elseif p.family == "humble" or p.family == "poor" then
        sk.courage = GameState.Clamp(GameState.SafeNum(sk.courage, 18.0) + 6.0, 0.0, 100.0)
        sk.stamina = GameState.Clamp(GameState.SafeNum(sk.stamina, 26.0) + 4.0, 0.0, 100.0)
    end

    if p.city == "tier1" and ext.city_modifier_applied ~= "tier1" then
        res.network = GameState.Clamp(GameState.SafeNum(res.network, 22.0) + 5.0, 0.0, 100.0)
        ext.city_modifier_applied = "tier1"
    elseif p.city == "county" and ext.city_modifier_applied ~= "county" then
        if state.family_state then
            state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 74.0) + 8.0, 0.0, 100.0)
        end
        if state.stats then
            state.stats.returned_hometown = true
        end
        ext.city_modifier_applied = "county"
    end

    if p.life_view == "wealth" or p.life_view == "money" then
        sk.business = GameState.Clamp(GameState.SafeNum(sk.business, 16.0) + 3.0, 0.0, 100.0)
    elseif p.life_view == "family" then
        if state.family_state then
            state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 74.0) + 5.0, 0.0, 100.0)
        end
        res.mood = GameState.Clamp(GameState.SafeNum(res.mood, 74.0) + 4.0, 0.0, 100.0)
    end

    return true
end

--- 获取 2008-2024 多元开局配置选项（毕业年份 / 4双刃剑出身 / 3城市能级 / 4玩法特质）
---@return table { years: integer[], backgrounds: table[], cities: table[], traits: table[] }
function LifeDimensionService.GetOriginOptions()
    local years = {}
    local era = GameState.GetEraData()
    local minY = (era and tonumber(era.GRADUATION_YEAR_MIN)) or 2008
    local maxY = (era and tonumber(era.GRADUATION_YEAR_MAX)) or 2024
    for y = minY, maxY do
        table.insert(years, y)
    end
    return {
        years = years,
        backgrounds = shallowCopyListOfTables(ORIGIN_BACKGROUNDS),
        cities = shallowCopyListOfTables(ORIGIN_CITIES),
        traits = shallowCopyListOfTables(ORIGIN_TRAITS),
    }
end

--- 获取指定年份所属的时代基底（委托 era_2015_2035.getEraArchetype）
---@param year integer|nil
---@return table
function LifeDimensionService.GetEraArchetype(year)
    local era = GameState.GetEraData()
    local y = math.floor(GameState.SafeNum(year, GameState.START_YEAR))
    if era and type(era.getEraArchetype) == "function" then
        return era.getEraArchetype(y)
    end
    if y <= 2011 then
        return {
            id = "era_cash_physical",
            name = "实业与草根电商前夜",
            social_skin = "qq_bbs_2008",
            start_cash_mult = 0.85,
            price_mult = 0.82,
            traffic_mult = 1.05,
        }
    elseif y <= 2017 then
        return {
            id = "era_mobile_boom",
            name = "移动互联网与双创热潮",
            social_skin = "wechat_2015",
            start_cash_mult = 1.00,
            price_mult = 1.00,
            traffic_mult = 1.00,
        }
    elseif y <= 2022 then
        return {
            id = "era_traffic_resilience",
            name = "流量爆发与韧性洗牌",
            social_skin = "groupbuy_2020",
            start_cash_mult = 1.12,
            price_mult = 1.15,
            traffic_mult = 0.90,
        }
    end
    return {
        id = "era_ai_opc",
        name = "AI 原生与超级个体",
        social_skin = "ai_circle_2024",
        start_cash_mult = 1.20,
        price_mult = 1.28,
        traffic_mult = 0.96,
    }
end

--- 判断玩家是否拥有指定毕业底牌特质
---@param state table|nil
---@param traitId string
---@return boolean
function LifeDimensionService.HasTrait(state, traitId)
    if type(state) ~= "table" or type(traitId) ~= "string" or traitId == "" then
        return false
    end
    local op = state.origin_profile
    local traits = type(op) == "table" and op.traits or nil
    if type(traits) ~= "table" then
        return false
    end
    if traits[traitId] == true then
        return true
    end
    for i = 1, #traits do
        if traits[i] == traitId then
            return true
        end
    end
    return false
end

--- 查询多元开局派生修正系数（未设置时返回 fallback，保障 2015 默认零偏移）
---@param state table|nil
---@param key string
---@param fallback? any
---@return any
function LifeDimensionService.GetOriginModifier(state, key, fallback)
    if type(state) ~= "table" or type(state.origin_profile) ~= "table" or type(state.origin_profile.modifiers) ~= "table" then
        return fallback
    end
    local v = state.origin_profile.modifiers[key]
    if v == nil then
        return fallback
    end
    return v
end

--- 查询西/东/北 3 个有界外扩街区的当前解锁状态与解锁条件文案
---@param state table|nil
---@return table { west: table, east: table, north: table }
function LifeDimensionService.GetDistrictUnlockStatus(state)
    local unlocked = (type(state) == "table" and type(state.world) == "table" and type(state.world.unlocked_districts) == "table")
        and state.world.unlocked_districts or {}
    local curYear = math.floor(GameState.SafeNum(state and state.year, 2015))
    local startYear = math.floor(GameState.SafeNum(state and state.start_year, 2015))
    local storyTrack = GameState.ResolveStoryTrack(state)
    local qStates = (type(state) == "table" and type(state.quests) == "table" and type(state.quests.states) == "table")
        and state.quests.states or {}
    local stallLv = math.floor(GameState.SafeNum(state and state.buildings and state.buildings.stall_level, 0))
    local officeRented = (type(state) == "table" and type(state.buildings) == "table" and state.buildings.office_rented == true)
    local su = (type(state) == "table" and type(state.startup) == "table") and state.startup or {}
    local hasVc = type(su.vc_round) == "string" and su.vc_round ~= "" and su.vc_round ~= "none"
    local isOpc = (su.pivoted_to_opc == true)
        or (state ~= nil and state.era_archetype == "era_ai_opc")
        or (storyTrack == "era_ai_opc")

    local track08West = (storyTrack == "era_cash_physical") or (startYear <= 2011)
    local track08East = (qStates["MQ08_06"] == "COMPLETED")
    local track20West = (storyTrack == "era_traffic_resilience")
        or (qStates["MQ20_03"] == "ACTIVE" or qStates["MQ20_03"] == "COMPLETED")
    local track20East = (qStates["MQ20_06"] == "COMPLETED")
    local track24EastNorth = (storyTrack == "era_ai_opc")
        or (qStates["MQ24_03"] == "ACTIVE" or qStates["MQ24_03"] == "COMPLETED")
        or (qStates["MQ24_04"] == "ACTIVE" or qStates["MQ24_04"] == "COMPLETED")

    local westOpen = (unlocked.west == true)
        or (stallLv >= 2)
        or (curYear >= 2018)
        or track08West
        or track20West
    local eastByEra = (curYear >= 2018) and (storyTrack ~= "era_traffic_resilience" or curYear >= 2023)
    local eastOpen = (unlocked.east == true)
        or officeRented
        or eastByEra
        or track08East
        or track20East
        or track24EastNorth
    local northOpen = (unlocked.north == true)
        or (curYear >= 2020)
        or hasVc
        or isOpc
        or track24EastNorth

    return {
        west = {
            id = "west",
            unlocked = westOpen,
            name = DISTRICT_META.west.name,
            req_text = DISTRICT_META.west.req_text,
        },
        east = {
            id = "east",
            unlocked = eastOpen,
            name = DISTRICT_META.east.name,
            req_text = DISTRICT_META.east.req_text,
        },
        north = {
            id = "north",
            unlocked = northOpen,
            name = DISTRICT_META.north.name,
            req_text = DISTRICT_META.north.req_text,
        },
    }
end

--- 同步并持久化外扩街区解锁态（单调只增不回退），返回本次新解锁的街区列表
---@param state table|nil
---@return table[] newlyUnlockedList { { id, name, req_text }, ... }
function LifeDimensionService.SyncDistrictUnlocks(state)
    local newly = {}
    if type(state) ~= "table" or type(state.world) ~= "table" then
        return newly
    end
    if type(state.world.unlocked_districts) ~= "table" then
        state.world.unlocked_districts = { west = false, east = false, north = false }
    end
    local ud = state.world.unlocked_districts
    local status = LifeDimensionService.GetDistrictUnlockStatus(state)
    local order = { "west", "east", "north" }
    for i = 1, #order do
        local key = order[i]
        local info = status[key]
        if info and info.unlocked == true and ud[key] ~= true then
            ud[key] = true
            table.insert(newly, {
                id = key,
                name = info.name,
                req_text = info.req_text,
            })
            GameState.AddMilestone(state, "district_unlock_" .. key, "外扩街区开放：" .. info.name)
            GameState.AddTimeline(state, string.format("街区外扩解封：【%s】施工围挡已撤除，可自由前往探索！", info.name), "world")
            state.phone_unread = math.floor(GameState.SafeNum(state.phone_unread, 0)) + 1
        end
    end
    return newly
end

--- 应用 2008-2024 多元开局配置（年份/时代基底/双刃剑出身/城市能级/特质，幂等且 100% 兼容 2015 默认开局）
---@param state table
---@param cfg? { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] }
---@return table summary
function LifeDimensionService.ApplyOriginConfig(state, cfg)
    if type(state) ~= "table" then
        return { ok = false, reason = "invalid_state" }
    end
    local ext = ensureLifeExt(state)
    local existingOp = type(state.origin_profile) == "table" and state.origin_profile or {}

    -- P0-05：幂等早退必须置于最前，严禁二次调用时覆盖当前年份或清空已落盘的出身/特质修正表
    if ext.origin_config_applied == true then
        local curStartYear = math.floor(GameState.Clamp(
            GameState.SafeNum(state.start_year, GameState.START_YEAR),
            GameState.GRADUATION_YEAR_MIN,
            GameState.GRADUATION_YEAR_MAX
        ))
        local curArch = LifeDimensionService.GetEraArchetype(curStartYear)
        local newlyAlready = LifeDimensionService.SyncDistrictUnlocks(state)
        return {
            ok = true,
            already_applied = true,
            start_year = curStartYear,
            archetype = curArch,
            background_id = (type(existingOp.background_id) == "string" and existingOp.background_id ~= "") and existingOp.background_id or "balanced",
            city_tier = (type(existingOp.city_tier) == "string" and existingOp.city_tier ~= "") and existingOp.city_tier or "tier2",
            traits = type(existingOp.traits) == "table" and existingOp.traits or {},
            modifiers = type(existingOp.modifiers) == "table" and existingOp.modifiers or {},
            unlocked_districts = newlyAlready,
        }
    end

    cfg = cfg or {}

    local startYear = math.floor(GameState.Clamp(
        GameState.SafeNum(cfg.start_year ~= nil and cfg.start_year or state.start_year, GameState.START_YEAR),
        GameState.GRADUATION_YEAR_MIN,
        GameState.GRADUATION_YEAR_MAX
    ))
    local backgroundId = (type(cfg.background_id) == "string" and cfg.background_id ~= "")
        and cfg.background_id
        or ((type(existingOp.background_id) == "string" and existingOp.background_id ~= "") and existingOp.background_id or "balanced")
    local cityTier = (type(cfg.city_tier) == "string" and cfg.city_tier ~= "")
        and cfg.city_tier
        or ((type(existingOp.city_tier) == "string" and existingOp.city_tier ~= "") and existingOp.city_tier
            or (state.profile and state.profile.city) or "tier2")

    local rawTraits = type(cfg.traits) == "table" and cfg.traits or (type(existingOp.traits) == "table" and existingOp.traits or {})
    local cleanTraits = {}
    local seenTrait = {}
    for i = 1, #rawTraits do
        local tid = rawTraits[i]
        if type(tid) == "string" and findItemById(ORIGIN_TRAITS, tid) ~= nil and not seenTrait[tid] then
            seenTrait[tid] = true
            table.insert(cleanTraits, tid)
            if #cleanTraits >= 2 then
                break
            end
        end
    end

    local era = GameState.GetEraData()
    local arch = LifeDimensionService.GetEraArchetype(startYear)
    local yp = (era and type(era.getYearProfile) == "function") and era.getYearProfile(startYear) or nil
    local yd = GameState.GetYearInfo(startYear)

    -- 同步基础年份、时代基底与档案元数据
    state.start_year = startYear
    state.year = startYear
    state.era_archetype = arch.id
    state.story_track = arch.id
    if type(state.world) == "table" then
        state.world.era_year = startYear
        state.world.era_group = (yd and yd.era_group) or GameState.GetEraGroup(startYear)
    end
    if type(state.events) == "table" and yd and type(yd.headline) == "string" and yd.headline ~= "" then
        state.events.last_headline = yd.headline
    end

    local mods = {
        skill_growth_mult = 1.0,
        stock_discount = 0.0,
        opex_discount = 0.0,
        daily_rent = 0.0,
        night_efficiency_mult = 1.0,
        overwork_damage_mult = 1.0,
        overwork_stamina_threshold = 15.0,
        valuation_mult_add = 0.0,
        price_bonus_mult = 0.0,
        negotiation_composure = false,
        family_pressure = false,
        negotiator = false,
        contract_insight = false,
    }
    state.origin_profile = {
        background_id = backgroundId,
        city_tier = cityTier,
        traits = cleanTraits,
        modifiers = mods,
    }
    ext.origin_config_applied = true

    local isDefault2015 = (startYear == 2015 and backgroundId == "balanced" and cityTier == "tier2" and #cleanTraits == 0)
    if isDefault2015 then
        local newlyDef = LifeDimensionService.SyncDistrictUnlocks(state)
        return {
            ok = true,
            start_year = startYear,
            archetype = arch,
            background_id = backgroundId,
            city_tier = cityTier,
            traits = cleanTraits,
            unlocked_districts = newlyDef,
        }
    end

    -- 1. 时代基底机制差异（非 2015 时生效，绝不改动 2015 默认首夜 ¥14,800 基线）
    if startYear ~= 2015 then
        local cashMult = GameState.SafeNum(yp and yp.start_cash_mult or arch.start_cash_mult, 1.0)
        if state.profile then
            local baseSavings = GameState.SafeNum(state.profile.locked_graduation_savings, 14800.0)
            state.profile.locked_graduation_savings = math.max(12500.0, math.floor(baseSavings * cashMult + 0.5)) + 0.0
        end
        if arch.id == "era_cash_physical" then
            GameState.SetFlag(state, "era_cash_physical_open", true)
            if state.stall then
                state.stall.regulars = GameState.Clamp(GameState.SafeNum(state.stall.regulars, 6.0) + 4.0, 0.0, 100.0)
            end
        elseif arch.id == "era_traffic_resilience" then
            GameState.SetFlag(state, "era_traffic_resilience_open", true)
            if state.stall then
                state.stall.online_order_mult = math.max(GameState.SafeNum(state.stall.online_order_mult, 1.0), 1.12)
            end
        elseif arch.id == "era_ai_opc" then
            GameState.SetFlag(state, "era_ai_opc_open", true)
            GameState.SetFlag(state, "ai_track_office_grant", true)
            if type(state.quests) == "table" then
                if type(state.quests.flags) ~= "table" then
                    state.quests.flags = {}
                end
                state.quests.flags.ai_track_office_grant = true
            end
            if state.skills then
                state.skills.tech = GameState.Clamp(GameState.SafeNum(state.skills.tech, 18.0) + 3.0, 0.0, 100.0)
            end
            if state.startup then
                state.startup.pmf = GameState.Clamp(math.max(GameState.SafeNum(state.startup.pmf, 0.0), 10.0), 0.0, 100.0)
            end
        end
        GameState.AddTimeline(state, string.format("以 %d 年【%s】开局，踏入属于这个年代的毕业十字路口。", startYear, arch.name or arch.id), "start")
    end

    -- 2. 双刃剑出身机制落地
    local bgDef = findItemById(ORIGIN_BACKGROUNDS, backgroundId)
    if bgDef ~= nil then
        if backgroundId == "student_loan" then
            if type(state.finance) ~= "table" then
                state.finance = { deposit = 0.0, stock_value = 0.0, stock_cost = 0.0, has_house = false, house_value = 0.0, house_loan = 0.0, student_loan = 0.0 }
            end
            state.finance.student_loan = GameState.SafeNum(bgDef.student_loan, 6000.0)
            mods.skill_growth_mult = GameState.SafeNum(bgDef.skill_growth_mult, 1.35)
            mods.negotiation_composure = true
            state.skills.knowledge = GameState.Clamp(GameState.SafeNum(state.skills.knowledge, 22.0) + 4.0, 0.0, 100.0)
            state.skills.courage = GameState.Clamp(GameState.SafeNum(state.skills.courage, 18.0) + 3.0, 0.0, 100.0)
            GameState.AddTimeline(state, "出身【小镇做题家】：背 ¥6,000 助学贷出发，技能成长 +35%、谈判更具抗压底气。", "start")
        elseif backgroundId == "family_shop" then
            mods.stock_discount = mods.stock_discount + GameState.SafeNum(bgDef.stock_discount, 0.15)
            mods.family_pressure = true
            if state.profile then
                state.profile.locked_graduation_savings = GameState.SafeNum(state.profile.locked_graduation_savings, 14800.0) + GameState.SafeNum(bgDef.savings_bonus, 1800.0)
            end
            state.skills.business = GameState.Clamp(GameState.SafeNum(state.skills.business, 16.0) + 3.0, 0.0, 100.0)
            GameState.AddTimeline(state, "出身【城郊老铺家庭】：进货 -15%、退路金 +¥1,800，但家人盼稳的牵挂也会频频袭来。", "start")
        elseif backgroundId == "tech_geek" then
            state.skills.tech = GameState.Clamp(GameState.SafeNum(state.skills.tech, 18.0) + GameState.SafeNum(bgDef.tech_bonus, 2.0), 0.0, 100.0)
            if state.startup then
                state.startup.pmf = GameState.Clamp(GameState.SafeNum(state.startup.pmf, 0.0) + GameState.SafeNum(bgDef.pmf_bonus, 12.0), 0.0, 100.0)
            end
            local cap = GameState.SafeNum(bgDef.stamina_max, 84.0)
            state.resources.stamina_max = cap
            state.resources.stamina = math.min(GameState.SafeNum(state.resources.stamina, cap), cap)
            mods.overwork_stamina_threshold = GameState.SafeNum(bgDef.overwork_stamina_threshold, 20.0)
            GameState.AddTimeline(state, "出身【极客斜杠】：自带技术 +2 与半成品开源代码 (PMF+12)，但体力上限偏低需防过劳。", "start")
        elseif backgroundId == "drifter" then
            mods.daily_rent = mods.daily_rent + GameState.SafeNum(bgDef.daily_rent, 45.0)
            mods.valuation_mult_add = mods.valuation_mult_add + GameState.SafeNum(bgDef.valuation_mult_add, 0.18)
            mods.price_bonus_mult = mods.price_bonus_mult + GameState.SafeNum(bgDef.price_bonus_mult, 0.18)
            if state.startup then
                state.startup.valuation_mult = GameState.SafeNum(state.startup.valuation_mult, 1.0) + GameState.SafeNum(bgDef.valuation_mult_add, 0.18)
            end
            state.resources.network = GameState.Clamp(GameState.SafeNum(state.resources.network, 22.0) + 6.0, 0.0, 100.0)
            GameState.AddTimeline(state, "出身【跨城漂泊者】：日租开销承压，换来更广人脉与 +18% 客单/估值天花板。", "start")
        end
    end

    -- 3. 城市能级落地
    local cityDef = findItemById(ORIGIN_CITIES, cityTier)
    if cityDef ~= nil then
        if state.profile then
            state.profile.city = cityDef.id
            state.profile.city_name = cityDef.name
            state.profile.city_coef = cityDef.income_mult
        end
        if state.stats then
            state.stats.returned_hometown = (cityDef.id == "county")
        end
        if cityDef.id == "tier1" then
            if ext.city_modifier_applied ~= "tier1" then
                state.resources.network = GameState.Clamp(GameState.SafeNum(state.resources.network, 22.0) + GameState.SafeNum(cityDef.network_bonus, 8.0), 0.0, 100.0)
                ext.city_modifier_applied = "tier1"
            end
            mods.daily_rent = mods.daily_rent + GameState.SafeNum(cityDef.daily_rent_add, 35.0)
            mods.valuation_mult_add = mods.valuation_mult_add + GameState.SafeNum(cityDef.valuation_mult_add, 0.15)
            if state.startup then
                state.startup.valuation_mult = GameState.SafeNum(state.startup.valuation_mult, 1.0) + GameState.SafeNum(cityDef.valuation_mult_add, 0.15)
            end
        elseif cityDef.id == "county" then
            mods.stock_discount = mods.stock_discount + GameState.SafeNum(cityDef.stock_discount_add, 0.08)
            mods.valuation_mult_add = mods.valuation_mult_add + GameState.SafeNum(cityDef.valuation_mult_add, -0.10)
            if state.startup then
                state.startup.valuation_mult = math.max(0.75, GameState.SafeNum(state.startup.valuation_mult, 1.0) + GameState.SafeNum(cityDef.valuation_mult_add, -0.10))
            end
            if ext.city_modifier_applied ~= "county" then
                if state.family_state then
                    state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 74.0) + GameState.SafeNum(cityDef.parents_rel_bonus, 10.0), 0.0, 100.0)
                end
                ext.city_modifier_applied = "county"
            end
            state.resources.mood = GameState.Clamp(GameState.SafeNum(state.resources.mood, 74.0) + 5.0, 0.0, 100.0)
        end
    end

    -- 4. 玩法特质落地（最多 2 个）
    for i = 1, #cleanTraits do
        local tid = cleanTraits[i]
        if tid == "negotiator" then
            state.skills.eloquence = GameState.Clamp(GameState.SafeNum(state.skills.eloquence, 16.0) + 4.0, 0.0, 100.0)
            mods.negotiator = true
        elseif tid == "night_owl" then
            mods.night_efficiency_mult = 1.20
            mods.overwork_damage_mult = 0.50
        elseif tid == "hometown_net" then
            GameState.AdjustNpcRelation(state, "lao_chen", 25.0)
            GameState.AdjustNpcRelation(state, "mei_jie", 25.0)
            LifeDimensionService.SyncPassivePerks(state)
        elseif tid == "frugal_master" then
            mods.stock_discount = mods.stock_discount + 0.12
            mods.opex_discount = 0.12
            mods.contract_insight = true
        end
    end

    -- 非默认开局点亮首条年代手机消息提示
    state.phone_unread = math.max(1, math.floor(GameState.SafeNum(state.phone_unread, 0)))

    local newlyUnlocked = LifeDimensionService.SyncDistrictUnlocks(state)
    return {
        ok = true,
        start_year = startYear,
        archetype = arch,
        background_id = backgroundId,
        city_tier = cityTier,
        traits = cleanTraits,
        modifiers = mods,
        unlocked_districts = newlyUnlocked,
    }
end

--- 日结结算月供、助学贷、跨城房租与过劳健康判定（由 TimeCycleManager.FinishDay 调用）
---@param state table
---@return table lifeTick { mortgage_paid: number, student_loan_paid: number, rent_paid: number, hospitalized: boolean, notes: string[] }
function LifeDimensionService.TickDailyLife(state)
    local out = { mortgage_paid = 0.0, student_loan_paid = 0.0, rent_paid = 0.0, hospitalized = false, notes = {} }
    if type(state) ~= "table" or type(state.resources) ~= "table" then
        return out
    end
    LifeDimensionService.SyncPassivePerks(state)
    local ext = ensureLifeExt(state)

    -- 1. 房产日供结算
    local mortgage = GameState.SafeNum(ext.daily_mortgage, 0.0)
    if mortgage > 0.5 and state.finance and state.finance.has_house and GameState.SafeNum(state.finance.house_loan, 0.0) > 0.5 then
        local due = math.min(mortgage, state.finance.house_loan)
        if state.resources.cash >= due then
            state.resources.cash = state.resources.cash - due
            state.finance.house_loan = math.max(0.0, state.finance.house_loan - due * 0.70)
            out.mortgage_paid = due
            table.insert(out.notes, string.format("房贷日供扣款：-%s", GameState.FormatMoney(due)))
        else
            state.resources.mood = GameState.Clamp(state.resources.mood - 4.0, 0.0, 100.0)
            table.insert(out.notes, string.format("【房贷提醒】现金不足以扣缴今日房贷 %s，已计入宽限期。", GameState.FormatMoney(due)))
        end
    end

    -- 1b. 助学贷每日低息扣还（小镇做题家出身；保留安全底线防止进货死锁）
    local studentLoan = GameState.SafeNum(state.finance and state.finance.student_loan, 0.0)
    if studentLoan > 0.5 then
        local installment = math.min(studentLoan, 150.0)
        local safetyFloor = (state.buildings and (state.buildings.stall_stock or 0) <= 0) and 60.0 or 0.0
        if state.resources.cash >= installment + safetyFloor then
            state.resources.cash = state.resources.cash - installment
            state.finance.student_loan = math.max(0.0, studentLoan - installment)
            out.student_loan_paid = installment
            if state.finance.student_loan <= 0.5 then
                state.finance.student_loan = 0.0
                state.resources.mood = GameState.Clamp(state.resources.mood + 12.0, 0.0, 100.0)
                state.resources.reputation = GameState.Clamp(state.resources.reputation + 8.0, 0.0, 100.0)
                GameState.AddMilestone(state, "student_loan_cleared", "还清全部助学贷款")
                GameState.AddTimeline(state, "还清最后一笔助学贷，彻底轻装上阵！心态 +12、声望 +8。", "life")
                table.insert(out.notes, string.format("【助学贷清零】扣还最后 %s，全部助学贷已还清！心态 +12、声望 +8！", GameState.FormatMoney(installment)))
            else
                table.insert(out.notes, string.format("助学贷日还：-%s（剩余 %s）", GameState.FormatMoney(installment), GameState.FormatMoney(state.finance.student_loan)))
            end
        else
            table.insert(out.notes, "【助学贷宽限】今日流动资金紧张，助学贷免息顺延一日。")
        end
    end

    -- 1c. 跨城漂泊者 / 一线城市无房期间的每日合租房租（买房后自动免除，抠门账房减免 12%）
    local rawRent = GameState.SafeNum(LifeDimensionService.GetOriginModifier(state, "daily_rent", 0.0), 0.0)
    local hasHouse = (type(state.finance) == "table" and state.finance.has_house == true)
    if rawRent > 0.5 and not hasHouse then
        local opexDisc = GameState.Clamp(GameState.SafeNum(LifeDimensionService.GetOriginModifier(state, "opex_discount", 0.0), 0.0), 0.0, 0.30)
        local rent = math.max(1.0, math.floor(rawRent * (1.0 - opexDisc) + 0.5))
        local safetyFloor = (state.buildings and (state.buildings.stall_stock or 0) <= 0) and 60.0 or 0.0
        if state.resources.cash >= rent + safetyFloor then
            state.resources.cash = state.resources.cash - rent
            out.rent_paid = rent
            table.insert(out.notes, string.format("跨城合租房租：-%s（置业买房后免缴）", GameState.FormatMoney(rent)))
        else
            state.resources.mood = GameState.Clamp(state.resources.mood - 3.0, 0.0, 100.0)
            state.phone_unread = math.floor(GameState.SafeNum(state.phone_unread, 0)) + 1
            table.insert(out.notes, string.format("【房租提醒】现金不足以支付今日合租房租 %s，房东发来催租消息。", GameState.FormatMoney(rent)))
        end
    end

    -- 1d. 城郊老铺家庭：家人周期性催稳事件（每 3 天当声望 < 60 触发亲情拉扯并推送手机消息）
    local hasFamilyPressure = (LifeDimensionService.GetOriginModifier(state, "family_pressure", false) == true)
    local nextDayCount = math.floor(GameState.SafeNum(state.stats and state.stats.days_completed, 0)) + 1
    if hasFamilyPressure and (nextDayCount % 3 == 0) and GameState.SafeNum(state.resources.reputation, 0.0) < 60.0 then
        if state.family_state then
            state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 74.0) - 2.0, 0.0, 100.0)
        end
        state.resources.mood = GameState.Clamp(state.resources.mood - 2.0, 0.0, 100.0)
        state.phone_unread = math.floor(GameState.SafeNum(state.phone_unread, 0)) + 1
        table.insert(out.notes, "【家人催稳】家族群里又催你考编或回老铺帮忙（亲情-2、心态-2），可去[消息]回复沟通！")
    end

    -- 2. 过劳健康判定（长期低体力硬撑扣健康，跌破 25 触发急诊住院；铁胃夜猫减半、极客斜杠阈值略敏感）
    local stamina = GameState.SafeNum(state.resources.stamina, 100.0)
    local overworkThreshold = GameState.SafeNum(LifeDimensionService.GetOriginModifier(state, "overwork_stamina_threshold", 15.0), 15.0)
    local overworkDmgMult = GameState.SafeNum(LifeDimensionService.GetOriginModifier(state, "overwork_damage_mult", 1.0), 1.0)
    if stamina <= overworkThreshold then
        ext.low_stamina_streak = math.floor(GameState.SafeNum(ext.low_stamina_streak, 0)) + 1
        if state.stats then
            state.stats.overdraft_days = math.floor(GameState.SafeNum(state.stats.overdraft_days, 0)) + 1
        end
        local dmg = math.max(1.0, math.floor(8.0 * overworkDmgMult + 0.5))
        state.resources.health = GameState.Clamp(state.resources.health - dmg, 0.0, 100.0)
        local owlTag = (overworkDmgMult < 0.99) and "（铁胃夜猫减半）" or ""
        table.insert(out.notes, string.format("【过劳提醒】体力透支收摊，健康 -%d%s，记得在[人生]面板休养回血。", math.floor(dmg), owlTag))
    else
        ext.low_stamina_streak = math.max(0, math.floor(GameState.SafeNum(ext.low_stamina_streak, 0)) - 1)
    end

    if state.resources.health <= 25.0 then
        out.hospitalized = true
        if state.stats then
            state.stats.hospital_count = math.floor(GameState.SafeNum(state.stats.hospital_count, 0)) + 1
        end
        local medFee = math.min(math.max(0.0, state.resources.cash), Economy.Scale(800.0, state.year, "cost"))
        state.resources.cash = state.resources.cash - medFee
        state.resources.health = 55.0
        local hospCount = state.stats and state.stats.hospital_count or 1
        table.insert(out.notes, string.format("【健康红警】过劳触发急诊住院（第 %d 次，医药费 -%s）！再住院将触发过劳结局！", hospCount, GameState.FormatMoney(medFee)))
        GameState.AddTimeline(state, string.format("因长期过劳急诊住院（第 %d 次），花费 %s。", hospCount, GameState.FormatMoney(medFee)), "life")
    end

    return out
end

return LifeDimensionService
