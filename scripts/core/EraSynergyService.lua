-- ============================================================================
-- scripts/core/EraSynergyService.lua
-- 《如果当年》Sprint 2A：「时代风口词条盘」4–6 格轻肉鸽连乘构筑引擎
-- 核心铁律：商业归肉鸽，道德归伤疤！
--   - 18 枚纯商业/配方/渠道/合伙人词条，支撑三大流派：
--       1) 冷面刺客流 (grill_assassin)
--       2) 补贴杠杆流 (subsidy_leverage)
--       3) 极简一人公司流 (opc_minimalist)
--   - 5 套高辨识度连乘组合（含「烟火流量飞轮 x1.65」，打通夜市口碑/客流 -> 创业 CAC/PMF 实时双向飞轮）
--   - 道德捷径（预制料包 / AI 替回 / 压榨伙伴 / 资本对赌）绝不进入增益词条盘，
--     而是永久铭刻进 state.memory.scars 供红色锁定「灵魂伤疤栏」展示并带来真实反噬。
-- 纯 Lua 5.4，零 3D/UI 引擎依赖，零原生 Emoji，货币统一半角 ¥/元。
-- ============================================================================

local GameState = require("core.GameState")
local MemoryService = require("core.MemoryService")

---@class EraSynergyService
local EraSynergyService = {}

EraSynergyService.MIN_SLOTS = 4
EraSynergyService.MAX_SLOTS = 6

local ARCHETYPE_META = {
    grill_assassin = { label = "冷面刺客流", color = "#F59E0B" },
    subsidy_leverage = { label = "补贴杠杆流", color = "#38BDF8" },
    opc_minimalist = { label = "极简一人公司流", color = "#A78BFA" },
}

---@class SynergyCardDef
---@field id string
---@field name string
---@field archetype "grill_assassin"|"subsidy_leverage"|"opc_minimalist"
---@field category string
---@field unlock_year integer
---@field starter? boolean
---@field tags string[]
---@field desc string
---@field effect_summary string
---@field bonuses table<string, number>

---@type SynergyCardDef[]
local CARDS = {
    -- ==================== 流派 1：冷面刺客流（6 枚） ====================
    {
        id = "syn_cast_iron_heat",
        name = "厚底铸铁旺火",
        archetype = "grill_assassin",
        category = "配方工艺",
        unlock_year = 2015,
        starter = true,
        tags = { "grill", "craft" },
        desc = "老周亲手打磨的厚底铁板，受热匀且焦边酥脆。",
        effect_summary = "客单 +12% · 烤制提速 +8%",
        bonuses = { stall_price_mult = 0.12, cook_speed_mult = 0.08 },
    },
    {
        id = "syn_secret_garlic_sauce",
        name = "秘制蒜蓉甜辣酱",
        archetype = "grill_assassin",
        category = "配方工艺",
        unlock_year = 2015,
        starter = true,
        tags = { "grill", "craft" },
        desc = "十三味香料慢熬收汁，半条南门街都闻得见焦香。",
        effect_summary = "客单 +15% · 暴击加成 +15%",
        bonuses = { stall_price_mult = 0.15, crit_bonus_mult = 0.15 },
    },
    {
        id = "syn_double_egg_show",
        name = "双蛋抛铲手艺",
        archetype = "grill_assassin",
        category = "铁板技法",
        unlock_year = 2015,
        starter = true,
        tags = { "grill", "traffic" },
        desc = "单手打蛋翻铲一气呵成，围观路人自动变成排队客。",
        effect_summary = "暴击加成 +20% · 熟客增速 +15%",
        bonuses = { crit_bonus_mult = 0.20, regulars_gain_mult = 0.15 },
    },
    {
        id = "syn_night_lantern_queue",
        name = "红灯笼排队长龙",
        archetype = "grill_assassin",
        category = "烟火渠道",
        unlock_year = 2018,
        tags = { "grill", "traffic", "flywheel" },
        desc = "夜市排队长龙自带话题度，线上产品获客顺势吃红利。",
        effect_summary = "客流 +18% · 创业 CAC -8%",
        bonuses = { stall_traffic_mult = 0.18, cac_discount_add = 0.08 },
    },
    {
        id = "syn_weixun_vip_group",
        name = "南门熟客微讯群",
        archetype = "grill_assassin",
        category = "私域飞轮",
        unlock_year = 2018,
        tags = { "traffic", "flywheel" },
        desc = "夜市熟客群直接变成创业产品的种子用户冷启动池。",
        effect_summary = "熟客 +25% · 创业 CAC -12% · PMF +10%",
        bonuses = { regulars_gain_mult = 0.25, cac_discount_add = 0.12, pmf_rate_mult = 0.10 },
    },
    {
        id = "syn_flagship_open_kitchen",
        name = "明厨亮灶旗舰台",
        archetype = "grill_assassin",
        category = "实体升级",
        unlock_year = 2020,
        tags = { "grill", "craft", "flywheel" },
        desc = "玻璃幕墙后的滚烫铁板，把信任感沉淀为高客单溢价。",
        effect_summary = "客单 +20% · 公司营收 +12%",
        bonuses = { stall_price_mult = 0.20, office_income_mult = 0.12 },
    },

    -- ==================== 流派 2：补贴杠杆流（6 枚） ====================
    {
        id = "syn_qr_flash_checkout",
        name = "扫码零找零快结",
        archetype = "subsidy_leverage",
        category = "支付渠道",
        unlock_year = 2015,
        starter = true,
        tags = { "subsidy", "traffic" },
        desc = "抢跑移动扫码结算，高峰期省下翻零钱的宝贵秒数。",
        effect_summary = "烤制提速 +12% · 客流 +12%",
        bonuses = { cook_speed_mult = 0.12, stall_traffic_mult = 0.12 },
    },
    {
        id = "syn_delivery_coupon_hack",
        name = "满减补贴组合券",
        archetype = "subsidy_leverage",
        category = "平台渠道",
        unlock_year = 2015,
        starter = true,
        tags = { "subsidy", "traffic" },
        desc = "吃透外卖平台首单满减规则，把补贴转化成复购订单。",
        effect_summary = "客流 +22% · 进货折扣 +6%",
        bonuses = { stall_traffic_mult = 0.22, stock_discount_add = 0.06 },
    },
    {
        id = "syn_short_video_hook",
        name = "三秒焦香镜头钩",
        archetype = "subsidy_leverage",
        category = "内容流量",
        unlock_year = 2018,
        tags = { "subsidy", "traffic", "flywheel" },
        desc = "开篇三秒刷酱滋滋特写，用自然流量压低创业获客价。",
        effect_summary = "客流 +25% · 创业 CAC -15%",
        bonuses = { stall_traffic_mult = 0.25, cac_discount_add = 0.15 },
    },
    {
        id = "syn_angel_pr_radar",
        name = "创投路演数据看板",
        archetype = "subsidy_leverage",
        category = "资本杠杆",
        unlock_year = 2018,
        tags = { "subsidy", "capital" },
        desc = "把夜市真实复购指标做成结构化报表，直接赋能研发营收。",
        effect_summary = "PMF +18% · 公司营收 +18%",
        bonuses = { pmf_rate_mult = 0.18, office_income_mult = 0.18 },
    },
    {
        id = "syn_community_chain_buy",
        name = "社区接龙拼团仓",
        archetype = "subsidy_leverage",
        category = "履约渠道",
        unlock_year = 2020,
        tags = { "subsidy", "supply" },
        desc = "以小区楼栋为单位集单派送，降本增效跑出寒冬现金流。",
        effect_summary = "进货折扣 +12% · 公司营收 +15%",
        bonuses = { stock_discount_add = 0.12, office_income_mult = 0.15 },
    },
    {
        id = "syn_supply_bulk_pact",
        name = "冷链统购阶梯价",
        archetype = "subsidy_leverage",
        category = "供应链",
        unlock_year = 2020,
        tags = { "subsidy", "supply" },
        desc = "和老街坊拼单锁死冷链原材阶梯价，摊薄运营固定开销。",
        effect_summary = "进货折扣 +15% · 日烧钱 -10%",
        bonuses = { stock_discount_add = 0.15, burn_reduction = 0.10 },
    },

    -- ==================== 流派 3：极简一人公司流（6 枚） ====================
    {
        id = "syn_zhou_auto_scripts",
        name = "子杰自动化脚本",
        archetype = "opc_minimalist",
        category = "伙伴加持",
        unlock_year = 2015,
        starter = true,
        tags = { "opc", "tech" },
        desc = "周子杰顺手写的运维与记账脚本，把重复杂务砍掉一半。",
        effect_summary = "PMF +16% · 日烧钱 -8%",
        bonuses = { pmf_rate_mult = 0.16, burn_reduction = 0.08 },
    },
    {
        id = "syn_xiaoman_ops_sop",
        name = "小满极简增长 SOP",
        archetype = "opc_minimalist",
        category = "伙伴加持",
        unlock_year = 2018,
        tags = { "opc", "flywheel" },
        desc = "陈小满整理的一页纸私域转化手册，小团队也能打出高复购。",
        effect_summary = "创业 CAC -14% · 公司营收 +14%",
        bonuses = { cac_discount_add = 0.14, office_income_mult = 0.14 },
    },
    {
        id = "syn_lu_overseas_funnel",
        name = "陆志远出海漏斗",
        archetype = "opc_minimalist",
        category = "伙伴加持",
        unlock_year = 2020,
        tags = { "opc", "global" },
        desc = "借鉴跨境独立站冷启动打法，让小产品直接赚美金订阅。",
        effect_summary = "公司营收 +22% · PMF +12%",
        bonuses = { office_income_mult = 0.22, pmf_rate_mult = 0.12 },
    },
    {
        id = "syn_ai_copilot_workflow",
        name = "AI 副驾智能排班",
        archetype = "opc_minimalist",
        category = "算力工具",
        unlock_year = 2023,
        tags = { "opc", "ai" },
        desc = "让算法算备料、写测试、排工单，把人手留给真正有温度的事。",
        effect_summary = "烤制提速 +15% · PMF +22% · 日烧钱 -15%",
        bonuses = { cook_speed_mult = 0.15, pmf_rate_mult = 0.22, burn_reduction = 0.15 },
    },
    {
        id = "syn_micro_saas_subscription",
        name = "烟火门店轻 SaaS",
        archetype = "opc_minimalist",
        category = "商业闭环",
        unlock_year = 2023,
        tags = { "opc", "ai", "flywheel" },
        desc = "把自家夜市跑通的备料与点单工具打包卖给全国小老板。",
        effect_summary = "公司营收 +28% · 客单 +10%",
        bonuses = { office_income_mult = 0.28, stall_price_mult = 0.10 },
    },
    {
        id = "syn_global_agent_matrix",
        name = "多语种出海矩阵",
        archetype = "opc_minimalist",
        category = "算力工具",
        unlock_year = 2023,
        tags = { "opc", "ai", "global" },
        desc = "极简一人团队驾驭多语种文档与客服流水线，利润率飙升。",
        effect_summary = "公司营收 +32% · 日烧钱 -18%",
        bonuses = { office_income_mult = 0.32, burn_reduction = 0.18 },
    },
}

---@type table<string, SynergyCardDef>
local CARDS_BY_ID = {}
for i = 1, #CARDS do
    CARDS_BY_ID[CARDS[i].id] = CARDS[i]
end

EraSynergyService.CARDS = CARDS

---@param state table|nil
---@return table|nil deck
local function ensureDeck(state)
    if type(state) ~= "table" then
        return nil
    end
    if type(state.synergy_deck) ~= "table" then
        state.synergy_deck = {
            max_slots = EraSynergyService.MIN_SLOTS,
            slots = { false, false, false, false, false, false },
            unlocked_cards = {},
            equipped_map = {},
        }
    end
    local d = state.synergy_deck
    if type(d.slots) ~= "table" then
        d.slots = { false, false, false, false, false, false }
    end
    for i = 1, EraSynergyService.MAX_SLOTS do
        if d.slots[i] == nil then
            d.slots[i] = false
        end
    end
    if type(d.unlocked_cards) ~= "table" then
        d.unlocked_cards = {}
    end
    if type(d.equipped_map) ~= "table" then
        d.equipped_map = {}
    end
    -- 自动解锁开局可用及到达年代门槛的词条
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    for i = 1, #CARDS do
        local c = CARDS[i]
        if c.starter == true or curYear >= c.unlock_year then
            d.unlocked_cards[c.id] = true
        end
    end
    -- 重建 equipped_map 确保与 slots 严格一致
    local cleanMap = {}
    local cap = EraSynergyService.GetSlotCapacity(state)
    d.max_slots = cap
    for i = 1, EraSynergyService.MAX_SLOTS do
        local cid = d.slots[i]
        if type(cid) == "string" and CARDS_BY_ID[cid] ~= nil and i <= cap and cleanMap[cid] == nil then
            cleanMap[cid] = i
        else
            d.slots[i] = false
        end
    end
    d.equipped_map = cleanMap
    return d
end

--- 获取词条静态定义
---@param cardId string
---@return SynergyCardDef|nil
function EraSynergyService.GetCardDef(cardId)
    if type(cardId) ~= "string" then
        return nil
    end
    return CARDS_BY_ID[cardId]
end

--- 获取当前解锁的词条盘槽位数（4 起步，2018/Lv3/租办公室扩至 5 格，2023/Lv4/槽3扩至 6 格）
---@param state table|nil
---@return integer
function EraSynergyService.GetSlotCapacity(state)
    if type(state) ~= "table" then
        return EraSynergyService.MIN_SLOTS
    end
    local year = math.floor(GameState.SafeNum(state.year, 2015))
    local b = type(state.buildings) == "table" and state.buildings or {}
    local stallLv = math.floor(GameState.SafeNum(b.stall_level, 0))
    local officeRented = (b.office_rented == true)
    local officeSlots = type(b.office_slots) == "table" and b.office_slots or {}

    local cap = EraSynergyService.MIN_SLOTS
    if year >= 2018 or stallLv >= 3 or officeRented then
        cap = cap + 1
    end
    if year >= 2023 or stallLv >= 4 or officeSlots[3] == true or officeSlots[4] == true then
        cap = cap + 1
    end
    return math.max(EraSynergyService.MIN_SLOTS, math.min(EraSynergyService.MAX_SLOTS, cap))
end

--- 手动解锁一枚指定词条（例如任务或支线奖励）
---@param state table|nil
---@param cardId string
---@return boolean
function EraSynergyService.UnlockCard(state, cardId)
    local d = ensureDeck(state)
    if d == nil or CARDS_BY_ID[cardId] == nil then
        return false
    end
    d.unlocked_cards[cardId] = true
    return true
end

--- 模拟评估给定槽位数组可触发的连乘组合（供 GetActiveCombos 与 DrawDraftChoices 复用）
---@param slots (string|boolean)[]
---@param maxSlots integer
---@return { id: string, name: string, mult_label: string, mult_value: number, desc: string, badge_color: string, effects: table }[]
local function evaluateCombosForSlots(slots, maxSlots)
    ---@type table<string, integer>
    local archCount = { grill_assassin = 0, subsidy_leverage = 0, opc_minimalist = 0 }
    ---@type table<string, integer>
    local tagCount = {}
    local equippedCount = 0

    for i = 1, maxSlots do
        local cid = slots[i]
        if type(cid) == "string" then
            local def = CARDS_BY_ID[cid]
            if def ~= nil then
                equippedCount = equippedCount + 1
                archCount[def.archetype] = (archCount[def.archetype] or 0) + 1
                for j = 1, #def.tags do
                    local tg = def.tags[j]
                    tagCount[tg] = (tagCount[tg] or 0) + 1
                end
            end
        end
    end

    if equippedCount == 0 then
        return {}
    end

    local combos = {}

    -- 1. 核心跨线大飞轮：「烟火流量飞轮 x1.65」（夜市口碑/熟客 -> 创业 CAC/PMF 实时双向飞轮）
    local hasFlywheel = ((tagCount["flywheel"] or 0) >= 2)
        or ((tagCount["grill"] or 0) >= 1 and (tagCount["traffic"] or 0) >= 1 and ((tagCount["opc"] or 0) >= 1 or (tagCount["capital"] or 0) >= 1))
    if hasFlywheel then
        table.insert(combos, {
            id = "combo_smoke_flywheel",
            name = "烟火流量飞轮",
            mult_label = "x1.65",
            mult_value = 1.65,
            badge_color = "#F59E0B",
            desc = "夜市排队口碑直供创业冷启动：客单/客流连乘 x1.30，创业 CAC 额外 -18%，PMF 与营收 x1.35！",
            effects = {
                stall_price_mult_mul = 1.15,
                stall_traffic_mult_mul = 1.15,
                cac_discount_add = 0.18,
                pmf_rate_mult_mul = 1.35,
                office_income_mult_mul = 1.35,
            },
        })
    end

    -- 2. 流派专精：「冷面刺客暴击流 x1.45」
    if archCount.grill_assassin >= 3 then
        table.insert(combos, {
            id = "combo_grill_assassin",
            name = "冷面刺客流",
            mult_label = "x1.45",
            mult_value = 1.45,
            badge_color = "#FB923C",
            desc = "三件套铁板工艺共振：单份客单与暴击收益连乘 x1.45！",
            effects = {
                stall_price_mult_mul = 1.25,
                crit_bonus_mult_mul = 1.45,
            },
        })
    end

    -- 3. 流派专精：「补贴杠杆滚雪球 x1.40」
    if archCount.subsidy_leverage >= 3 then
        table.insert(combos, {
            id = "combo_subsidy_leverage",
            name = "补贴杠杆流",
            mult_label = "x1.40",
            mult_value = 1.40,
            badge_color = "#38BDF8",
            desc = "平台渠道与供应链联动：客流连乘 x1.40，进货再省 8%！",
            effects = {
                stall_traffic_mult_mul = 1.40,
                stock_discount_add = 0.08,
                office_income_mult_mul = 1.15,
            },
        })
    end

    -- 4. 流派专精：「极简一人公司流 x1.55」
    if archCount.opc_minimalist >= 3 then
        table.insert(combos, {
            id = "combo_opc_minimal",
            name = "极简一人公司流",
            mult_label = "x1.55",
            mult_value = 1.55,
            badge_color = "#A78BFA",
            desc = "极简团队配齐自动化外挂：PMF 与公司产出连乘 x1.55，日烧钱额外 -15%！",
            effects = {
                pmf_rate_mult_mul = 1.35,
                office_income_mult_mul = 1.55,
                burn_reduction = 0.15,
            },
        })
    end

    -- 5. 跨界双核：「烟火 x 代码共振 x1.35」
    if (tagCount.craft or 0) >= 1 and ((tagCount.tech or 0) >= 1 or (tagCount.ai or 0) >= 1) then
        table.insert(combos, {
            id = "combo_dual_engine",
            name = "烟火x代码共振",
            mult_label = "x1.35",
            mult_value = 1.35,
            badge_color = "#34D399",
            desc = "手工火候与数字工具互补：摆摊与公司双向产出连乘 x1.35！",
            effects = {
                stall_price_mult_mul = 1.15,
                office_income_mult_mul = 1.20,
            },
        })
    end

    return combos
end

--- 评估当前已装备词条触发的连乘组合（含「烟火流量飞轮 x1.65」）
---@param state table|nil
---@return { id: string, name: string, mult_label: string, mult_value: number, desc: string, badge_color: string, effects: table }[]
function EraSynergyService.GetActiveCombos(state)
    local d = ensureDeck(state)
    if d == nil then
        return {}
    end
    return evaluateCombosForSlots(d.slots, d.max_slots)
end

--- 计算词条盘全部实时连乘倍率（0 装备时严格返回纯基准 1.0 / 0.0，100% 不干扰既有 Bot 与单测）
---@param state table|nil
---@return table multipliers
function EraSynergyService.ComputeMultipliers(state)
    local out = {
        stall_price_mult = 1.0,
        stall_traffic_mult = 1.0,
        cook_speed_mult = 1.0,
        crit_bonus_mult = 1.0,
        regulars_gain_mult = 1.0,
        stock_discount_add = 0.0,
        cac_discount_add = 0.0,
        pmf_rate_mult = 1.0,
        office_income_mult = 1.0,
        burn_reduction = 0.0,
        flywheel_mult = 1.0,
        headline_combo_label = nil,
        equipped_count = 0,
        active_combos = {},
    }
    if type(state) ~= "table" then
        return out
    end
    local d = ensureDeck(state)
    if d == nil then
        return out
    end

    local equippedCount = 0
    for i = 1, d.max_slots do
        local cid = d.slots[i]
        if type(cid) == "string" then
            local def = CARDS_BY_ID[cid]
            if def ~= nil and type(def.bonuses) == "table" then
                equippedCount = equippedCount + 1
                local b = def.bonuses
                out.stall_price_mult = out.stall_price_mult + GameState.SafeNum(b.stall_price_mult, 0.0)
                out.stall_traffic_mult = out.stall_traffic_mult + GameState.SafeNum(b.stall_traffic_mult, 0.0)
                out.cook_speed_mult = out.cook_speed_mult + GameState.SafeNum(b.cook_speed_mult, 0.0)
                out.crit_bonus_mult = out.crit_bonus_mult + GameState.SafeNum(b.crit_bonus_mult, 0.0)
                out.regulars_gain_mult = out.regulars_gain_mult + GameState.SafeNum(b.regulars_gain_mult, 0.0)
                out.stock_discount_add = out.stock_discount_add + GameState.SafeNum(b.stock_discount_add, 0.0)
                out.cac_discount_add = out.cac_discount_add + GameState.SafeNum(b.cac_discount_add, 0.0)
                out.pmf_rate_mult = out.pmf_rate_mult + GameState.SafeNum(b.pmf_rate_mult, 0.0)
                out.office_income_mult = out.office_income_mult + GameState.SafeNum(b.office_income_mult, 0.0)
                out.burn_reduction = out.burn_reduction + GameState.SafeNum(b.burn_reduction, 0.0)
            end
        end
    end
    out.equipped_count = equippedCount

    local combos = EraSynergyService.GetActiveCombos(state)
    out.active_combos = combos
    ---@type table|nil
    local bestCombo = nil
    for i = 1, #combos do
        local cb = combos[i]
        local eff = cb.effects or {}
        if eff.stall_price_mult_mul then out.stall_price_mult = out.stall_price_mult * eff.stall_price_mult_mul end
        if eff.stall_traffic_mult_mul then out.stall_traffic_mult = out.stall_traffic_mult * eff.stall_traffic_mult_mul end
        if eff.crit_bonus_mult_mul then out.crit_bonus_mult = out.crit_bonus_mult * eff.crit_bonus_mult_mul end
        if eff.pmf_rate_mult_mul then out.pmf_rate_mult = out.pmf_rate_mult * eff.pmf_rate_mult_mul end
        if eff.office_income_mult_mul then out.office_income_mult = out.office_income_mult * eff.office_income_mult_mul end
        if eff.cac_discount_add then out.cac_discount_add = out.cac_discount_add + eff.cac_discount_add end
        if eff.stock_discount_add then out.stock_discount_add = out.stock_discount_add + eff.stock_discount_add end
        if eff.burn_reduction then out.burn_reduction = out.burn_reduction + eff.burn_reduction end
        if bestCombo == nil or cb.mult_value > bestCombo.mult_value then
            bestCombo = cb
        end
    end

    -- 双向烟火飞轮增益：当激活烟火流量飞轮时，夜市熟客度与好评度动态再折算为创业 CAC 折扣
    if bestCombo ~= nil and bestCombo.id == "combo_smoke_flywheel" then
        local regulars = GameState.SafeNum(state.stall and state.stall.regulars, 0.0)
        local shopRep = GameState.SafeNum(state.stall and state.stall.reputation_shop, 50.0)
        local dynamicCacCut = GameState.Clamp((regulars / 100.0) * 0.08 + math.max(0.0, (shopRep - 50.0) / 50.0) * 0.06, 0.0, 0.14)
        out.cac_discount_add = out.cac_discount_add + dynamicCacCut
    end

    -- 商业归肉鸽，道德归伤疤：永久伤疤永不提供爽感乘区，反而产生真实口碑/熟客折损
    if MemoryService.HasScar(state, "SCAR_PREFAB_SHORTCUT") then
        out.regulars_gain_mult = out.regulars_gain_mult * 0.85
    end
    if MemoryService.HasScar(state, "SCAR_SQUEEZE_PARTNER") then
        out.pmf_rate_mult = out.pmf_rate_mult * 0.92
    end

    -- 严格数值护栏（杜绝指数膨胀与 NaN）
    out.stall_price_mult = math.floor(GameState.Clamp(out.stall_price_mult, 0.80, 2.60) * 100.0 + 0.5) / 100.0
    out.stall_traffic_mult = math.floor(GameState.Clamp(out.stall_traffic_mult, 0.80, 2.40) * 100.0 + 0.5) / 100.0
    out.cook_speed_mult = math.floor(GameState.Clamp(out.cook_speed_mult, 0.90, 1.80) * 100.0 + 0.5) / 100.0
    out.crit_bonus_mult = math.floor(GameState.Clamp(out.crit_bonus_mult, 1.00, 2.20) * 100.0 + 0.5) / 100.0
    out.regulars_gain_mult = math.floor(GameState.Clamp(out.regulars_gain_mult, 0.70, 2.00) * 100.0 + 0.5) / 100.0
    out.stock_discount_add = math.floor(GameState.Clamp(out.stock_discount_add, 0.0, 0.25) * 1000.0 + 0.5) / 1000.0
    out.cac_discount_add = math.floor(GameState.Clamp(out.cac_discount_add, 0.0, 0.35) * 1000.0 + 0.5) / 1000.0
    out.pmf_rate_mult = math.floor(GameState.Clamp(out.pmf_rate_mult, 0.85, 2.40) * 100.0 + 0.5) / 100.0
    out.office_income_mult = math.floor(GameState.Clamp(out.office_income_mult, 0.90, 2.50) * 100.0 + 0.5) / 100.0
    out.burn_reduction = math.floor(GameState.Clamp(out.burn_reduction, 0.0, 0.35) * 1000.0 + 0.5) / 1000.0

    if bestCombo ~= nil then
        out.flywheel_mult = bestCombo.mult_value
        out.headline_combo_label = string.format("%s %s", bestCombo.name, bestCombo.mult_label)
    else
        out.flywheel_mult = 1.0
        out.headline_combo_label = nil
    end
    return out
end

--- 装备一枚商业词条至指定槽位（slotIdx 为空时自动选首个空槽；重复装备同一词条则无缝换槽）
---@param state table|nil
---@param cardId string
---@param slotIdx? integer
---@return boolean ok, string msg, table|nil deckView
function EraSynergyService.EquipCard(state, cardId, slotIdx)
    local d = ensureDeck(state)
    if d == nil then
        return false, "游戏状态未初始化。", nil
    end
    local def = CARDS_BY_ID[cardId]
    if def == nil then
        return false, "未找到指定商业词条。", nil
    end
    if d.unlocked_cards[cardId] ~= true then
        return false, string.format("【%s】需推进至 %d 年代解锁。", def.name, math.floor(def.unlock_year)), nil
    end

    local cap = d.max_slots
    local targetSlot = nil
    if type(slotIdx) == "number" then
        local idx = math.floor(slotIdx)
        if idx < 1 or idx > cap then
            return false, string.format("槽位 %d 尚未解锁（当前可用 1-%d 格）。", idx, cap), nil
        end
        targetSlot = idx
    else
        -- 若已装备则无需重复占位
        if type(d.equipped_map[cardId]) == "number" then
            return true, string.format("【%s】已在第 %d 格生效中。", def.name, d.equipped_map[cardId]), EraSynergyService.GetDeckView(state)
        end
        for i = 1, cap do
            if d.slots[i] == false then
                targetSlot = i
                break
            end
        end
        if targetSlot == nil then
            return false, string.format("词条盘 %d/%d 格已满，请先卸下一格或指定替换槽位。", cap, cap), nil
        end
    end

    -- 若此卡已在其他槽位，先清理旧槽位防重复
    local prevSlot = d.equipped_map[cardId]
    if type(prevSlot) == "number" and prevSlot ~= targetSlot then
        d.slots[prevSlot] = false
    end
    local displacedId = d.slots[targetSlot]
    if type(displacedId) == "string" then
        d.equipped_map[displacedId] = nil
    end

    d.slots[targetSlot] = cardId
    d.equipped_map[cardId] = targetSlot

    local view = EraSynergyService.GetDeckView(state)
    local comboNote = (view.multipliers and view.multipliers.headline_combo_label)
        and (" · 触发【" .. view.multipliers.headline_combo_label .. "】")
        or ""
    return true, string.format("已装备【%s】至第 %d 格%s！", def.name, targetSlot, comboNote), view
end

--- 卸下指定槽位的商业词条（灵魂伤疤不可通过此接口卸下）
---@param state table|nil
---@param slotIdx integer
---@return boolean ok, string msg, table|nil deckView
function EraSynergyService.UnequipSlot(state, slotIdx)
    local d = ensureDeck(state)
    if d == nil then
        return false, "游戏状态未初始化。", nil
    end
    local idx = math.floor(GameState.SafeNum(slotIdx, 0))
    if idx < 1 or idx > EraSynergyService.MAX_SLOTS then
        return false, "无效的词条盘槽位。", nil
    end
    local oldId = d.slots[idx]
    if type(oldId) ~= "string" then
        return false, "该槽位当前为空。", nil
    end
    local oldDef = CARDS_BY_ID[oldId]
    d.slots[idx] = false
    d.equipped_map[oldId] = nil
    return true, string.format("已卸下第 %d 格【%s】。", idx, oldDef and oldDef.name or oldId), EraSynergyService.GetDeckView(state)
end

--- 抽取当时代「时代风口三选一」局内肉鸽发牌候选（仅抽未装配词条，并实时测算装配后可激活的新连乘飞轮 previewCombo）
---@param state table|nil
---@param count? integer 默认 3
---@return table[] choices
function EraSynergyService.DrawDraftChoices(state, count)
    local d = ensureDeck(state)
    if d == nil then
        return {}
    end
    local want = math.max(1, math.min(6, math.floor(tonumber(count) or 3)))
    local curYear = math.floor(GameState.SafeNum(state and state.year, 2015))
    local cap = d.max_slots

    -- 统计当前已激活组合，用于比对哪些候选卡装上就能立刻点亮新飞轮
    local curCombos = evaluateCombosForSlots(d.slots, cap)
    local curComboMap = {}
    for i = 1, #curCombos do
        curComboMap[curCombos[i].id] = true
    end

    -- 找首个空槽（若满槽则模拟替换末尾槽位以预览连乘潜力）
    local simSlot = cap
    for i = 1, cap do
        if d.slots[i] == false then
            simSlot = i
            break
        end
    end

    ---@type { score: number, entry: table }[]
    local pool = {}
    for i = 1, #CARDS do
        local c = CARDS[i]
        local isUnlocked = (d.unlocked_cards[c.id] == true) or (curYear >= c.unlock_year)
        local isEquipped = (type(d.equipped_map[c.id]) == "number")
        if isUnlocked and (not isEquipped) then
            -- 模拟装备该词条，检测是否点亮新飞轮组合
            local simSlots = {}
            for s = 1, cap do
                simSlots[s] = d.slots[s]
            end
            simSlots[simSlot] = c.id
            local nextCombos = evaluateCombosForSlots(simSlots, cap)
            ---@type table|nil
            local newCombo = nil
            for j = 1, #nextCombos do
                local cb = nextCombos[j]
                if not curComboMap[cb.id] then
                    if newCombo == nil or cb.mult_value > newCombo.mult_value then
                        newCombo = cb
                    end
                end
            end

            -- 综合权重：点亮新飞轮 (+100) + 当时代高阶卡 (+25) + 确定性微扰保证每次发牌有新鲜感
            local score = 10.0
            if newCombo ~= nil then
                score = score + 100.0 + newCombo.mult_value * 10.0
            end
            if c.unlock_year == curYear or (curYear >= c.unlock_year and c.unlock_year >= curYear - 3) then
                score = score + 25.0
            end
            score = score + (c.unlock_year - 2015) * 1.5
            local jitter = (type(state) == "table" and GameState.Rand(state) * 14.0) or (i * 0.37)
            score = score + jitter

            local archMeta = ARCHETYPE_META[c.archetype] or { label = c.archetype, color = "#F59E0B" }
            local previewText = newCombo and string.format("装配可激活：%s %s!", newCombo.name, newCombo.mult_label) or nil
            table.insert(pool, {
                score = score,
                entry = {
                    id = c.id,
                    card_id = c.id,
                    name = c.name,
                    archetype = c.archetype,
                    archetype_label = archMeta.label,
                    color = archMeta.color,
                    category = c.category,
                    unlock_year = c.unlock_year,
                    desc = c.desc,
                    effect_summary = c.effect_summary,
                    tags = c.tags,
                    bonuses = c.bonuses,
                    previewCombo = previewText,
                    preview_combo = previewText,
                    activates_combo = (newCombo ~= nil),
                    preview_combo_name = newCombo and newCombo.name or nil,
                    preview_combo_mult = newCombo and newCombo.mult_value or nil,
                    preview_combo_color = newCombo and newCombo.badge_color or nil,
                },
            })
        end
    end

    table.sort(pool, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return tostring(a.entry.id) < tostring(b.entry.id)
    end)

    -- 优先选入最高分卡，并尽量保证流派多样性（至少覆盖不同流派供玩家与弹幕取舍）
    ---@type table[]
    local picked = {}
    ---@type table<string, boolean>
    local usedId = {}
    ---@type table<string, boolean>
    local usedArch = {}

    -- 第一轮：各流派优先取最高分（确保流派丰富度）
    for i = 1, #pool do
        if #picked >= want then break end
        ---@type table
        local e = pool[i].entry
        if not usedId[e.id] and (e.activates_combo or not usedArch[e.archetype]) then
            usedId[e.id] = true
            usedArch[e.archetype] = true
            table.insert(picked, e)
        end
    end
    -- 第二轮：若不足 want 张则按分数顺位补齐
    for i = 1, #pool do
        if #picked >= want then break end
        ---@type table
        local e = pool[i].entry
        if not usedId[e.id] then
            usedId[e.id] = true
            table.insert(picked, e)
        end
    end

    return picked
end

--- 获取「时代风口词条盘」完整 UI 视图（含 4–6 格槽位、18 枚词条库、已激活连乘组合、以及底部红色锁定「灵魂伤疤栏」）
---@param state table|nil
---@return table deckView
function EraSynergyService.GetDeckView(state)
    local d = ensureDeck(state)
    local cap = d and d.max_slots or EraSynergyService.MIN_SLOTS
    local slotsOut = {}
    local equippedCount = 0

    for i = 1, EraSynergyService.MAX_SLOTS do
        local cid = (d ~= nil and i <= cap and type(d.slots[i]) == "string") and d.slots[i] or nil
        local cdef = cid and CARDS_BY_ID[cid] or nil
        if cdef ~= nil then
            equippedCount = equippedCount + 1
        end
        local archMeta = cdef and ARCHETYPE_META[cdef.archetype] or nil
        table.insert(slotsOut, {
            index = i,
            unlocked = (i <= cap),
            unlock_hint = (i == 5) and "2018年/Lv3/租办公室解锁" or ((i == 6) and "2023年/Lv4/槽3解锁" or ""),
            card_id = cid,
            card = cdef and {
                id = cdef.id,
                name = cdef.name,
                archetype = cdef.archetype,
                archetype_label = archMeta and archMeta.label or cdef.archetype,
                color = archMeta and archMeta.color or "#F59E0B",
                category = cdef.category,
                effect_summary = cdef.effect_summary,
                desc = cdef.desc,
            } or nil,
        })
    end

    local cardsOut = {}
    for i = 1, #CARDS do
        local c = CARDS[i]
        local archMeta = ARCHETYPE_META[c.archetype] or { label = c.archetype, color = "#F59E0B" }
        local eqSlot = d and d.equipped_map[c.id] or nil
        table.insert(cardsOut, {
            id = c.id,
            name = c.name,
            archetype = c.archetype,
            archetype_label = archMeta.label,
            color = archMeta.color,
            category = c.category,
            unlock_year = c.unlock_year,
            unlocked = (d ~= nil and d.unlocked_cards[c.id] == true),
            equipped = (type(eqSlot) == "number"),
            equipped_slot = eqSlot,
            tags = c.tags,
            desc = c.desc,
            effect_summary = c.effect_summary,
        })
    end

    local mults = EraSynergyService.ComputeMultipliers(state)
    local scars = MemoryService.GetScars(state)
    local summary = mults.headline_combo_label
        and string.format("当前主飞轮：%s（夜市客单 x%.2f · 公司营收 x%.2f · CAC -%.0f%%）",
            mults.headline_combo_label, mults.stall_price_mult, mults.office_income_mult, mults.cac_discount_add * 100.0)
        or string.format("已装配 %d/%d 格（夜市客单 x%.2f · 公司营收 x%.2f）",
            equippedCount, cap, mults.stall_price_mult, mults.office_income_mult)

    return {
        max_slots = cap,
        equipped_count = equippedCount,
        slots = slotsOut,
        cards = cardsOut,
        active_combos = mults.active_combos,
        multipliers = mults,
        scars = scars,
        flywheel_summary = summary,
    }
end

return EraSynergyService
