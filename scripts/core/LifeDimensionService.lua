---@class LifeDimensionService
--- L1 NPC 好感特权数值落地 + L2 人生维度（买房置业/回家探亲/休养回血/开局设定修正/过劳与月供日结）
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，金额统一半角 ¥
local GameState = require("core.GameState")
local Economy = require("core.Economy")

local LifeDimensionService = {}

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
            name = name,
            relation = math.floor(rel + 0.5),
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

    if p.city == "tier1" then
        res.network = GameState.Clamp(GameState.SafeNum(res.network, 22.0) + 5.0, 0.0, 100.0)
    elseif p.city == "county" then
        if state.family_state then
            state.family_state.parents_rel = GameState.Clamp(GameState.SafeNum(state.family_state.parents_rel, 74.0) + 8.0, 0.0, 100.0)
        end
        if state.stats then
            state.stats.returned_hometown = true
        end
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

--- 日结结算月供与过劳健康判定（由 TimeCycleManager.FinishDay 调用）
---@param state table
---@return table lifeTick { mortgage_paid: number, hospitalized: boolean, notes: string[] }
function LifeDimensionService.TickDailyLife(state)
    local out = { mortgage_paid = 0.0, hospitalized = false, notes = {} }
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

    -- 2. 过劳健康判定（长期低体力硬撑扣健康，跌破 25 触发急诊住院）
    local stamina = GameState.SafeNum(state.resources.stamina, 100.0)
    if stamina <= 15.0 then
        ext.low_stamina_streak = math.floor(GameState.SafeNum(ext.low_stamina_streak, 0)) + 1
        if state.stats then
            state.stats.overdraft_days = math.floor(GameState.SafeNum(state.stats.overdraft_days, 0)) + 1
        end
        state.resources.health = GameState.Clamp(state.resources.health - 8.0, 0.0, 100.0)
        table.insert(out.notes, "【过劳提醒】体力透支收摊，健康 -8，记得在[人生]面板休养回血。")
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
