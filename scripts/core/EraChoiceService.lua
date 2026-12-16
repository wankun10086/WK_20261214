-- ============================================================================
-- scripts/core/EraChoiceService.lua
-- 时代抉择服务：2018 短视频风口 / 2020 韧性保供与抄底 / 2023 AI 转型 / 2030 十五载回信
-- 纯 Lua 5.4，零 3D/UI 引擎依赖，所有金额仅用半角 ¥
-- ============================================================================

local GameState = require("core.GameState")
local StartupService = require("core.StartupService")

---@class EraChoiceService
local EraChoiceService = {}

---@type table<string, table>
local ERA_CHOICES = {
    era_2018_viral = {
        era_key = "era_2018_viral",
        era_year = 2018,
        tag = "[2018 风口抉择]",
        tag_tone = "orange",
        title = "探店爆单 · 下一步往哪走？",
        prompt = "阿柒的 30 秒探店视频播放破百万，摊前排起长龙！三份完全不同的时代邀约同时摆上桌面：",
        options = {
            {
                id = "mcn_blitz",
                title = "签 MCN 流量对赌",
                subtitle = "立刻变现流量红利，拿快钱但心态紧绷",
                branch_id = "branch_2018_mcn",
                branch_tag = "持久分支：MCN 流量副线",
                permanent_effect_desc = "永久线上客流 +25%，堂食被动收入 +15%",
                branch_bonuses = { online_order_mult_add = 0.25, stall_passive_mult_add = 0.15 },
                tags = {
                    { text = "+¥15,000", tone = "gold" },
                    { text = "声望+15", tone = "blue" },
                    { text = "商业+5", tone = "green" },
                    { text = "心态-8", tone = "red" },
                },
                effects = { cash = 15000, rep = 15, mood = -8, skill = { biz = 5 } },
                milestone_id = "era_2018_mcn",
                milestone_label = "2018 签约 MCN 抢占短视频流量红利",
                timeline = "签下 2018 MCN 流量对赌，账号与摊位现金迅速飙升 (+¥15,000)！",
                notice = "签约 MCN 流量对赌！现金 +¥15,000，声望 +15！",
            },
            {
                id = "craft_word_of_mouth",
                title = "拒签快钱 · 死磕老味道",
                subtitle = "拒绝流水线贴牌，换取街头口碑与永久客单溢价 +15%",
                branch_id = "branch_2018_craft",
                branch_tag = "持久分支：手作老味招牌",
                permanent_effect_desc = "永久摊位售价 +15%，堂食口碑溢价 +10%",
                branch_bonuses = { stall_passive_mult_add = 0.10 },
                tags = {
                    { text = "+¥8,000", tone = "gold" },
                    { text = "永久客单+15%", tone = "orange" },
                    { text = "声望+22", tone = "blue" },
                    { text = "心态+10", tone = "green" },
                },
                effects = { cash = 8000, rep = 22, mood = 10, regulars = 25 },
                special_flag = "viral_buff",
                milestone_id = "era_2018_craft",
                milestone_label = "2018 坚守手工风味获街头永久口碑溢价",
                timeline = "婉拒 MCN 贴牌诱惑，死磕手艺赢得全街区回头客与永久 +15% 溢价！",
                notice = "死磕老味道！获永久摊位售价 +15% 词条，现金 +¥8,000！",
            },
            {
                id = "angel_pitch_fasttrack",
                title = "携爆单数据约见顾明川",
                subtitle = "把线下人气写进商业计划书，助推孵化楼公司起飞",
                branch_id = "branch_2018_pitch",
                branch_tag = "持久分支：资本加速通道",
                permanent_effect_desc = "永久 PMF 研发增速 +15%，办公室营收 +10%",
                branch_bonuses = { pmf_mult_add = 0.15, office_income_mult_add = 0.10 },
                tags = {
                    { text = "+¥10,000", tone = "gold" },
                    { text = "PMF+20%", tone = "blue" },
                    { text = "公司+¥12,000", tone = "green" },
                    { text = "顾明川+15", tone = "orange" },
                },
                effects = { cash = 10000, company_cash = 12000, pmf = 20, npc_affinity = { gu_mingchuan = 15 } },
                milestone_id = "era_2018_pitch",
                milestone_label = "2018 携夜市爆单数据切入创业快车道",
                timeline = "用夜市爆单数据打动顾明川，公司账户增厚 ¥12,000 且 PMF 飙升 +20%！",
                notice = "创业快车道开启！个人 +¥10,000，公司专户 +¥12,000，PMF +20%！",
            },
        },
        ng_plus_option = {
            id = "ng_2018_prophet",
            is_ng_plus = true,
            title = "【先知】私域矩阵 × 轻资产连锁",
            subtitle = "凭二周目记忆避开流量泡沫，直建高粘性私域与孵化楼联动闭环",
            branch_id = "branch_2018_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久线上客流 +30%，办公室营收 +15%，蓝图 +3",
            branch_bonuses = { online_order_mult_add = 0.30, office_income_mult_add = 0.15 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥18,000", tone = "gold" },
                { text = "蓝图+3", tone = "blue" },
                { text = "PMF+18%", tone = "green" },
            },
            effects = { cash = 18000, blueprint = 3, pmf = 18, rep = 18, mood = 8 },
            milestone_id = "era_2018_ng_prophet",
            milestone_label = "2018 二周目先知布局私域与轻资产连锁",
            timeline = "凭二周目先知视野提前卡位私域与轻资产连锁，现金 +¥18,000，蓝图 +3！",
            notice = "【二周目先知】私域矩阵落成！现金 +¥18,000，蓝图 +3，PMF +18%！",
        },
    },
    era_2020_resilience = {
        era_key = "era_2020_resilience",
        era_year = 2020,
        tag = "[2020 韧性大考]",
        tag_tone = "green",
        title = "非常时期 · 守街还是抄底？",
        prompt = "2020 年人流骤变，老陈代表社区过来协调保供，同时街角有退租临街老铺正在甩卖转租：",
        options = {
            {
                id = "fair_price_supply",
                title = "平价暖心社区保供",
                subtitle = "绝不涨价，稳价保供赢得街坊全票好感与声望跃升",
                branch_id = "branch_2020_guardian",
                branch_tag = "持久分支：街坊口碑直供",
                permanent_effect_desc = "永久食材进货 -8%，堂食被动收入 +10%",
                branch_bonuses = { stock_discount_add = 0.08, stall_passive_mult_add = 0.10 },
                tags = {
                    { text = "+¥10,000", tone = "gold" },
                    { text = "声望+25", tone = "blue" },
                    { text = "心态+12", tone = "green" },
                    { text = "老陈+25", tone = "orange" },
                },
                effects = { cash = 10000, rep = 25, mood = 12, npc_affinity = { lao_chen = 25 } },
                milestone_id = "era_2020_guardian",
                milestone_label = "2020 暖心平价保供守护南门社区",
                timeline = "选择平价社区保供，南门居民群刷屏致谢（声望 +25，心态 +12）！",
                notice = "暖心平价保供达成！声望 +25，心态 +12，补贴 +¥10,000！",
            },
            {
                id = "community_group_buy",
                title = "上线高毛利预制社区团购",
                subtitle = "把冷面酱料包做进小区团购群，现金流快速回血",
                branch_id = "branch_2020_groupbuy",
                branch_tag = "持久分支：团购供应链",
                permanent_effect_desc = "永久食材进货 -12%，堂食被动 +25%，线上客流 +15%",
                branch_bonuses = { stock_discount_add = 0.12, stall_passive_mult_add = 0.25, online_order_mult_add = 0.15 },
                tags = {
                    { text = "+¥22,000", tone = "gold" },
                    { text = "声望+10", tone = "blue" },
                    { text = "商业+6", tone = "green" },
                    { text = "老陈+10", tone = "orange" },
                },
                effects = { cash = 22000, rep = 10, skill = { biz = 6 }, npc_affinity = { lao_chen = 10 } },
                milestone_id = "era_2020_groupbuy",
                milestone_label = "2020 跑通社区团购冷链预制赛道",
                timeline = "敏捷上线社区团购预制酱包，单周接龙破千单，现金飙升 +¥22,000！",
                notice = "社区团购爆单！现金 +¥22,000，商业能力 +6！",
            },
            {
                id = "bottom_fish_shop",
                title = "抄底盘下临街退租旺铺",
                subtitle = "拿纾困资金并谈下房东对折长约，Lv3/Lv4 扩店费用永久减半！",
                branch_id = "branch_2020_bottomfish",
                branch_tag = "持久分支：临街旺铺长约",
                permanent_effect_desc = "永久 Lv3/Lv4 扩建半价，堂食被动收入 +20%",
                branch_bonuses = { stall_passive_mult_add = 0.20 },
                tags = {
                    { text = "+¥18,000", tone = "gold" },
                    { text = "Lv3/Lv4半价", tone = "purple" },
                    { text = "声望+15", tone = "blue" },
                },
                effects = { cash = 18000, rep = 15 },
                special_flag = "shop_half_discount",
                milestone_id = "era_2020_bottomfish",
                milestone_label = "2020 逆势抄底签约临街对折旺铺长约",
                timeline = "在寒冬逆势签下临街退租旺铺长约，Lv3 排档与 Lv4 实体店扩建费永久半价！",
                notice = "抄底旺铺签约成功！获 +¥18,000 且 Lv3/Lv4 升级永久半价（¥9千/¥4万）！",
            },
        },
        ng_plus_option = {
            id = "ng_2020_prophet",
            is_ng_plus = true,
            title = "【先知】冷链直供 × 逆周期抄底",
            subtitle = "提前签下退租旺铺长约并打通社区团购冷链，双线稳赚现金流",
            branch_id = "branch_2020_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久 Lv3/Lv4 半价，进货 -12%，堂食被动 +25%",
            branch_bonuses = { stock_discount_add = 0.12, stall_passive_mult_add = 0.25 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥24,000", tone = "gold" },
                { text = "Lv3/Lv4半价", tone = "blue" },
                { text = "老陈+20", tone = "orange" },
            },
            effects = { cash = 24000, rep = 22, mood = 10, npc_affinity = { lao_chen = 20 } },
            special_flag = "shop_half_discount",
            milestone_id = "era_2020_ng_prophet",
            milestone_label = "2020 二周目先知冷链保供与逆势抄底双赢",
            timeline = "凭二周目先知视野提前布防冷链并抄底旺铺，现金 +¥24,000 且扩店永久半价！",
            notice = "【二周目先知】冷链抄底双赢！现金 +¥24,000，Lv3/Lv4 永久半价！",
        },
    },
    era_2023_ai_wave = {
        era_key = "era_2023_ai_wave",
        era_year = 2023,
        tag = "[2023 AI 浪潮]",
        tag_tone = "blue",
        title = "算力平权 · 重构事业版图",
        prompt = "灵犀 AI 全息终端舱在孵化楼 101 点亮！一人也能抵过去十人团队，你打算如何借力 AI 浪潮？",
        options = {
            {
                id = "opc_pure_ai",
                title = "All-in 灵犀 AI 一人公司",
                subtitle = "极致自动化 SaaS 与智能体营收，厚植公司估值与技术壁垒",
                branch_id = "branch_2023_opc_pure",
                branch_tag = "持久分支：极客 AI 引擎",
                permanent_effect_desc = "永久办公室营收 +25%，PMF 研发增速 +20%",
                branch_bonuses = { office_income_mult_add = 0.25, pmf_mult_add = 0.20 },
                tags = {
                    { text = "+¥18,000", tone = "gold" },
                    { text = "公司+¥30,000", tone = "blue" },
                    { text = "技术+10", tone = "green" },
                    { text = "声望+20", tone = "purple" },
                },
                effects = { cash = 18000, company_cash = 30000, skill = { tech = 10 }, rep = 20 },
                milestone_id = "era_2023_opc_pure",
                milestone_label = "2023 All-in 灵犀 AI 一人公司跑通高增长",
                timeline = "All-in 灵犀 AI 一人公司架构，公司账户增资 +¥30,000，技术能力跃升 +10！",
                notice = "灵犀 AI 算力拉满！公司专户 +¥30,000，个人 +¥18,000，技术 +10！",
            },
            {
                id = "ai_plus_flagship",
                title = "AI 智能排班 x 实体旗舰店",
                subtitle = "用 AI 算法驱动供应链反哺实体小店，冲刺临街旗舰店梦想",
                branch_id = "branch_2023_ai_retail",
                branch_tag = "持久分支：智慧零售旗舰",
                permanent_effect_desc = "永久堂食被动 +30%，线上客流 +20%",
                branch_bonuses = { stall_passive_mult_add = 0.30, online_order_mult_add = 0.20 },
                tags = {
                    { text = "+¥38,000", tone = "gold" },
                    { text = "声望+18", tone = "blue" },
                    { text = "商业+6", tone = "green" },
                },
                effects = { cash = 38000, rep = 18, skill = { biz = 6 } },
                milestone_id = "era_2023_ai_retail",
                milestone_label = "2023 AI 供应链赋能实体街区旗舰店",
                timeline = "用 AI 排班预测赋能实体零售，筹得旗舰店专项扩建资金 +¥38,000！",
                notice = "AI x 实体零售启动！专项资金 +¥38,000，回摊位即可冲刺 Lv4 实体旗舰店！",
            },
            {
                id = "keep_brotherhood",
                title = "保留团队 · 全员配 AI 助手",
                subtitle = "不裁一人，把 AI 变成老周、子杰和小满的超级外挂",
                branch_id = "branch_2023_brotherhood",
                branch_tag = "持久分支：人机协同铁军",
                permanent_effect_desc = "永久 PMF/办公室/堂食三线效率各 +15%",
                branch_bonuses = { pmf_mult_add = 0.15, office_income_mult_add = 0.15, stall_passive_mult_add = 0.15 },
                tags = {
                    { text = "+¥15,000", tone = "gold" },
                    { text = "子杰/小满+25", tone = "orange" },
                    { text = "心态+18", tone = "green" },
                    { text = "声望+22", tone = "blue" },
                },
                effects = {
                    cash = 15000,
                    mood = 18,
                    rep = 22,
                    npc_affinity = { zhou_zijie = 25, chen_xiaoman = 25 },
                },
                milestone_id = "era_2023_brotherhood",
                milestone_label = "2023 零裁员全员 AI 升级共渡技术代差",
                timeline = "拒绝用 AI 裁员，为周子杰与陈小满配齐 AI 助手，团队凝聚力拉满！",
                notice = "团队情义无价！周子杰 & 陈小满好感 +25，心态 +18，现金 +¥15,000！",
            },
        },
        ng_plus_option = {
            id = "ng_2023_prophet",
            is_ng_plus = true,
            title = "【先知】AI 全栈引擎 × 实体共生",
            subtitle = "全员配齐 AI 智能体同时反哺旗舰店，实现零内耗双核爆发",
            branch_id = "branch_2023_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久办公室营收 +30%，堂食被动 +30%，PMF +20%",
            branch_bonuses = { office_income_mult_add = 0.30, stall_passive_mult_add = 0.30, pmf_mult_add = 0.20 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥32,000", tone = "gold" },
                { text = "公司+¥30,000", tone = "blue" },
                { text = "子杰/小满+20", tone = "orange" },
            },
            effects = { cash = 32000, company_cash = 30000, rep = 24, skill = { tech = 8, biz = 6 }, npc_affinity = { zhou_zijie = 20, chen_xiaoman = 20 } },
            milestone_id = "era_2023_ng_prophet",
            milestone_label = "2023 二周目先知跑通 AI 与实体双核共振",
            timeline = "凭二周目先知视野打造 AI 与实体双核共振，团队与现金流全面起飞！",
            notice = "【二周目先知】双核共振开启！个人 +¥32,000，公司 +¥30,000！",
        },
    },
    era_2030_letter = {
        era_key = "era_2030_letter",
        era_year = 2030,
        tag = "[2030 十五载回信]",
        tag_tone = "purple",
        title = "回望当年 · 给自己的回信",
        prompt = "近未来无人配送已掠过南门上空，同窗苏念拿出 2015 年那晚留存的旧车票，问你这一世最想写下一句什么：",
        options = {
            {
                id = "toast_original_heart",
                title = "敬 2015 敢推车的自己",
                subtitle = "当年遗憾彻底释怀，心里最后一块大石落地",
                branch_id = "branch_2030_original_heart",
                branch_tag = "持久分支：初心释怀",
                permanent_effect_desc = "遗憾值 -15，永久摊位客单溢价 +10%",
                branch_bonuses = { stall_price_mult_add = 0.10 },
                tags = {
                    { text = "心态+25", tone = "green" },
                    { text = "苏念+25", tone = "orange" },
                    { text = "声望+20", tone = "blue" },
                    { text = "无憾+15", tone = "purple" },
                },
                effects = { mood = 25, rep = 20, npc_affinity = { su_nian = 25 } },
                regret_reduce = 15.0,
                milestone_id = "era_2030_original_heart",
                milestone_label = "2030 与苏念重温初心彻底释怀当年遗憾",
                timeline = "在 2030 南门举杯敬那个 2015 勇敢推车的自己，过往遗憾全面抚平！",
                notice = "敬当年敢推车的自己！心态 +25，苏念好感 +25，遗憾值 -15！",
            },
            {
                id = "mentor_next_gen",
                title = "设立南门毕业创业微基金",
                subtitle = "把当年老周借出的善意递给下一届迷茫的毕业生",
                branch_id = "branch_2030_mentor",
                branch_tag = "持久分支：南门创业导师",
                permanent_effect_desc = "永久办公室营收 +15%，PMF 研发 +10%",
                branch_bonuses = { office_income_mult_add = 0.15, pmf_mult_add = 0.10 },
                tags = {
                    { text = "声望+30", tone = "blue" },
                    { text = "苏念+20", tone = "orange" },
                    { text = "心态+18", tone = "green" },
                    { text = "勇气+10", tone = "purple" },
                },
                effects = { rep = 30, mood = 18, skill = { courage = 10 }, npc_affinity = { su_nian = 20 } },
                milestone_id = "era_2030_mentor",
                milestone_label = "2030 设立南门毕业生创业扶持微基金",
                timeline = "以南门摊车之名设立毕业生创业微基金，声望与勇气达到新高峰！",
                notice = "南门微基金落成！声望 +30，勇气 +10，苏念好感 +20！",
            },
            {
                id = "expand_horizon",
                title = "把街区品牌带向更多城市",
                subtitle = "借近未来智慧连锁把南门烟火开进十座新城",
                branch_id = "branch_2030_horizon",
                branch_tag = "持久分支：十城智慧连锁",
                permanent_effect_desc = "永久堂食被动 +35%，办公室营收 +15%",
                branch_bonuses = { stall_passive_mult_add = 0.35, office_income_mult_add = 0.15 },
                tags = {
                    { text = "+¥25,000", tone = "gold" },
                    { text = "声望+25", tone = "blue" },
                    { text = "商业+8", tone = "green" },
                    { text = "苏念+15", tone = "orange" },
                },
                effects = { cash = 25000, rep = 25, skill = { biz = 8 }, npc_affinity = { su_nian = 15 } },
                milestone_id = "era_2030_horizon",
                milestone_label = "2030 启动多城智慧街区品牌扩张",
                timeline = "开启多城智慧街区品牌授权，个人分红入账 +¥25,000！",
                notice = "多城联动启动！现金 +¥25,000，商业 +8，声望 +25！",
            },
        },
        ng_plus_option = {
            id = "ng_2030_prophet",
            is_ng_plus = true,
            title = "【先知】如果当年 · 步步无憾",
            subtitle = "带着两世记忆与所有老友并肩回望南门，彻底抹平遗憾并惠及后辈",
            branch_id = "branch_2030_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "遗憾值 -25，永久摊位溢价 +15%，办公室营收 +20%",
            branch_bonuses = { stall_price_mult_add = 0.15, office_income_mult_add = 0.20 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "无憾+25", tone = "gold" },
                { text = "声望+30", tone = "blue" },
                { text = "苏念+25", tone = "orange" },
            },
            effects = { cash = 20000, rep = 30, mood = 25, skill = { courage = 10 }, npc_affinity = { su_nian = 25 } },
            regret_reduce = 25.0,
            milestone_id = "era_2030_ng_prophet",
            milestone_label = "2030 二周目先知彻底抚平二十年遗憾",
            timeline = "两世记忆交汇于 2030 南门纪念碑，遗憾值 -25，真正做到步步无憾！",
            notice = "【二周目先知】如果当年，步步无憾！遗憾值 -25，声望 +30！",
        },
    },
}

---@param state table|nil
---@return table<string, string>
local function ensureEraChoicesMap(state)
    if type(state) ~= "table" then
        return {}
    end
    if type(state.stats) ~= "table" then
        state.stats = {}
    end
    if type(state.stats.era_choices) ~= "table" then
        state.stats.era_choices = {}
    end
    return state.stats.era_choices
end

local YEAR_TO_ERA_KEY = {
    [2018] = "era_2018_viral",
    [2020] = "era_2020_resilience",
    [2023] = "era_2023_ai_wave",
    [2030] = "era_2030_letter",
}

--- 获取指定时代抉择配置（二周目 ng_plus=true 时自动追加第 4 个隐藏先知选项）
---@param eraKey string
---@param state? table
---@return table|nil
function EraChoiceService.GetChoiceConfig(eraKey, state)
    local cfg = ERA_CHOICES[eraKey]
    if type(cfg) ~= "table" then
        return nil
    end
    local chosen = nil
    if state ~= nil and state.stats and type(state.stats.era_choices) == "table" then
        chosen = state.stats.era_choices[eraKey]
    end
    local options = cfg.options
    if state ~= nil and state.ng_plus == true and type(cfg.ng_plus_option) == "table" then
        options = {}
        for i = 1, #cfg.options do
            table.insert(options, cfg.options[i])
        end
        table.insert(options, cfg.ng_plus_option)
    end
    return {
        era_key = cfg.era_key,
        era_year = cfg.era_year,
        tag = cfg.tag,
        tag_tone = cfg.tag_tone,
        title = cfg.title,
        prompt = cfg.prompt,
        options = options,
        chosen_option_id = chosen,
    }
end

--- 便捷别名：按年份或 eraKey 获取当前可用选项列表（支持二周目先知第 4 选项）
---@param state table
---@param yearOrKey integer|string
---@return table[]
function EraChoiceService.GetChoices(state, yearOrKey)
    local key = type(yearOrKey) == "number" and YEAR_TO_ERA_KEY[math.floor(yearOrKey)] or tostring(yearOrKey or "")
    local cfg = EraChoiceService.GetChoiceConfig(key, state)
    return (cfg and cfg.options) or {}
end

--- 判断某个时代抉择是否已经完成
---@param state table
---@param eraKey string
---@return boolean
function EraChoiceService.HasChosen(state, eraKey)
    if type(state) ~= "table" or type(state.stats) ~= "table" or type(state.stats.era_choices) ~= "table" then
        return false
    end
    return type(state.stats.era_choices[eraKey]) == "string" and state.stats.era_choices[eraKey] ~= ""
end

--- 统计已完成时代抉择数量
---@param state table
---@return integer
function EraChoiceService.GetChosenCount(state)
    if type(state) ~= "table" or type(state.stats) ~= "table" or type(state.stats.era_choices) ~= "table" then
        return 0
    end
    local n = 0
    for _ in pairs(state.stats.era_choices) do
        n = n + 1
    end
    return n
end

---@param state table
---@param rawEffects table|nil
---@return boolean convertedCompanyCash
local function applyEffectsWithCompanyCashGuard(state, rawEffects)
    if type(rawEffects) ~= "table" then
        return false
    end
    local eff = {}
    for k, v in pairs(rawEffects) do
        eff[k] = v
    end
    local converted = false
    local compCash = GameState.SafeNum(eff.company_cash, 0.0)
    if compCash > 0.0 then
        local su = state.startup
        local hasActiveCompany = (type(su) == "table") and (su.active == true) and (su.bankrupt_sealed ~= true)
        if not hasActiveCompany then
            eff.company_cash = nil
            eff.cash = GameState.SafeNum(eff.cash, 0.0) + compCash
            converted = true
        end
    end
    GameState.ApplyEffects(state, eff)
    return converted
end

--- 查询已激活时代持久分支的指定加成累计值
---@param state table|nil
---@param key string
---@return number
function EraChoiceService.GetBranchBonus(state, key)
    if type(state) ~= "table" or type(state.era_branches) ~= "table" or type(key) ~= "string" then
        return 0.0
    end
    local sum = 0.0
    for _, b in pairs(state.era_branches) do
        if type(b) == "table" and type(b.bonuses) == "table" and type(b.bonuses[key]) == "number" then
            sum = sum + b.bonuses[key]
        end
    end
    return sum
end

--- 应用时代抉择（幂等保护：同一 eraKey 只允许抉择一次；自动写入持久分支并防止无公司时 company_cash 丢失）
---@param state table
---@param eraKey string
---@param optionId string
---@return boolean ok, string msg, table|nil opt
function EraChoiceService.ApplyChoice(state, eraKey, optionId)
    if type(state) ~= "table" then
        return false, "无效的游戏状态。", nil
    end
    local cfg = ERA_CHOICES[eraKey]
    if cfg == nil then
        return false, "未找到时代抉择配置：" .. tostring(eraKey), nil
    end
    local choicesMap = ensureEraChoicesMap(state)
    if type(choicesMap[eraKey]) == "string" and choicesMap[eraKey] ~= "" then
        return false, "该时代抉择已完成，人生不能悔棋重选。", nil
    end

    ---@type table|nil
    local picked = nil
    for i = 1, #cfg.options do
        if cfg.options[i].id == optionId then
            picked = cfg.options[i]
            break
        end
    end
    if picked == nil and state.ng_plus == true and type(cfg.ng_plus_option) == "table" and cfg.ng_plus_option.id == optionId then
        picked = cfg.ng_plus_option
    end
    picked = picked or cfg.options[1]
    if picked == nil then
        return false, "无效的抉择选项。", nil
    end

    choicesMap[eraKey] = picked.id
    local convertedCompanyCash = applyEffectsWithCompanyCashGuard(state, picked.effects)

    -- 记录持久分支并立即生效线上客流乘数等持久字段
    if type(state.era_branches) ~= "table" then
        state.era_branches = {}
    end
    state.era_branches[eraKey] = {
        id = picked.branch_id or picked.id,
        option_id = picked.id,
        tag = picked.branch_tag or picked.title,
        desc = picked.permanent_effect_desc or picked.subtitle or "",
        bonuses = picked.branch_bonuses or {},
        year = cfg.era_year,
    }
    if type(picked.branch_bonuses) == "table" and type(picked.branch_bonuses.online_order_mult_add) == "number" and type(state.stall) == "table" then
        state.stall.online_order_mult = GameState.Clamp(
            GameState.SafeNum(state.stall.online_order_mult, 1.0) + picked.branch_bonuses.online_order_mult_add,
            0.50,
            3.00
        )
    end

    if picked.special_flag == "viral_buff" and type(state.stall) == "table" then
        state.stall.has_viral_buff = true
    elseif picked.special_flag == "shop_half_discount" and type(state.stall) == "table" then
        state.stall.lv3_lv4_discount = 0.50
    end

    if type(picked.regret_reduce) == "number" and state.stats ~= nil then
        state.stats.regret_points = GameState.Clamp(
            GameState.SafeNum(state.stats.regret_points, 0.0) - picked.regret_reduce,
            0.0,
            100.0
        )
    end

    if type(picked.milestone_id) == "string" then
        GameState.AddMilestone(state, picked.milestone_id, picked.milestone_label or picked.title)
    end
    GameState.AddTimeline(state, picked.timeline or picked.title, "era")
    StartupService.RecalculateMetrics(state)

    local finalMsg = picked.notice or picked.title
    if convertedCompanyCash then
        finalMsg = finalMsg .. "（当前无在营公司，公司专项资金已折算入个人现金）"
    end
    return true, finalMsg, picked
end

--- 应用跨年年度报告中的年度小抉择（幂等保护：同一目标年份仅可选择一次）
---@param state table
---@param year integer
---@param optionId string
---@return boolean ok, string msg
function EraChoiceService.ApplyAnnualSmallChoice(state, year, optionId)
    if type(state) ~= "table" then
        return false, "无效的游戏状态。"
    end
    local targetYear = math.floor(GameState.SafeNum(year, state.year or 2018))
    local reports = type(state.annual_reports) == "table" and state.annual_reports or {}
    local targetReport = nil
    for i = #reports, 1, -1 do
        if type(reports[i]) == "table" and math.floor(GameState.SafeNum(reports[i].to_year, 0)) == targetYear then
            targetReport = reports[i]
            break
        end
    end

    local smallChoice = targetReport and targetReport.small_choice or nil
    if smallChoice == nil then
        local era = GameState.GetEraData()
        if era and type(era.getEraMilestoneMeta) == "function" then
            local meta = era.getEraMilestoneMeta(targetYear)
            smallChoice = meta and meta.annual_choice or nil
        end
    end
    if type(smallChoice) ~= "table" or type(smallChoice.options) ~= "table" or #smallChoice.options == 0 then
        return false, "该年度暂无可执行的小抉择。"
    end

    if targetReport and type(targetReport.small_choice_picked) == "string" and targetReport.small_choice_picked ~= "" then
        return false, "该年度小抉择已完成。"
    end

    local picked = nil
    for i = 1, #smallChoice.options do
        if smallChoice.options[i].id == optionId then
            picked = smallChoice.options[i]
            break
        end
    end
    picked = picked or smallChoice.options[1]
    if not picked then
        return false, "无效的年度小抉择选项。"
    end

    local converted = applyEffectsWithCompanyCashGuard(state, picked.effects)
    if targetReport then
        targetReport.small_choice_picked = picked.id
    end
    GameState.AddTimeline(state, string.format("%d年度小抉择：【%s】", targetYear, picked.title or picked.id), "era")
    StartupService.RecalculateMetrics(state)

    local msg = picked.notice or ("已完成年度小抉择：" .. tostring(picked.title or picked.id))
    if converted then
        msg = msg .. "（公司资金已折算入个人现金）"
    end
    return true, msg
end

return EraChoiceService
