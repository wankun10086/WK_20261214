-- ============================================================================
-- scripts/core/EraChoiceService.lua
-- 时代抉择服务：2018 短视频风口 / 2020 韧性保供与抄底 / 2023 AI 转型 / 2030 十五载回信
-- 纯 Lua 5.4，零 3D/UI 引擎依赖，所有金额仅用半角 ¥
-- ============================================================================

local GameState = require("core.GameState")
local StartupService = require("core.StartupService")
local LifeDimensionService = require("core.LifeDimensionService")
local MemoryService = require("core.MemoryService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local StoryData = require("data.story_theater_scenes")

---@class EraChoiceService
local EraChoiceService = {}

---@type table<string, table>
local ERA_CHOICES = {
    era_2011_ecommerce = {
        era_key = "era_2011_ecommerce",
        era_year = 2011,
        tag = "[2011 实业与电商岔路]",
        tag_tone = "orange",
        title = "实业铺面还是草根电商？",
        prompt = "2011 年快递三通一达铺开全国，团购网站打得火热，趁着租金尚在洼地，你决定把第一桶现金押在哪条路？",
        options = {
            {
                id = "ecom_warehouse",
                title = "租城郊民房发淘宝冷面酱包",
                subtitle = "抢跑草根电商红利，用纸箱胶带把街头味道发往全国",
                branch_id = "branch_2011_ecom",
                branch_tag = "持久分支：早期电商直发",
                permanent_effect_desc = "永久线上客流 +22%，食材进货成本 -6%",
                branch_bonuses = { online_order_mult_add = 0.22, stock_discount_add = 0.06 },
                synergies = {
                    { trait = "frugal_master", label = "抠门账房：包材降本 +¥2,000", effects = { cash = 2000, skill = { biz = 3 } } },
                    { background = "drifter", label = "跨城漂泊者：跨省渠道 +¥2,800", effects = { cash = 2800, network = 5 } },
                },
                tags = {
                    { text = "+¥8,000", tone = "gold" },
                    { text = "线上客流+22%", tone = "blue" },
                    { text = "商业+5", tone = "green" },
                },
                effects = { cash = 8000, rep = 12, skill = { biz = 5 } },
                milestone_id = "era_2011_ecom",
                milestone_label = "2011 切入早期淘宝草根电商赛道",
                timeline = "租下城郊民房打包冷面酱包发往全国，跑通早期电商现金流 (+¥8,000)！",
                notice = "草根电商起盘！现金 +¥8,000，永久线上客流 +22%！",
            },
            {
                id = "physical_corner_shop",
                title = "趁洼地长租校门实体老铺",
                subtitle = "用实打实的十年低租长约筑牢线下烟火护城河",
                branch_id = "branch_2011_physical",
                branch_tag = "持久分支：洼地实体老铺",
                permanent_effect_desc = "永久堂食被动 +20%，摊位客单溢价 +8%",
                branch_bonuses = { stall_passive_mult_add = 0.20, stall_price_mult_add = 0.08 },
                synergies = {
                    { background = "family_shop", label = "城郊老铺家庭：老主顾背书 +¥2,400/亲情+8", effects = { cash = 2400, rep = 8 } },
                    { trait = "night_owl", label = "铁胃夜猫：夜宵翻台 +¥2,000", effects = { cash = 2000, mood = 6 } },
                },
                tags = {
                    { text = "+¥5,000", tone = "gold" },
                    { text = "堂食被动+20%", tone = "orange" },
                    { text = "声望+16", tone = "blue" },
                },
                effects = { cash = 5000, rep = 16, mood = 8, regulars = 18 },
                milestone_id = "era_2011_physical",
                milestone_label = "2011 趁租金洼地签下实体老铺长约",
                timeline = "趁实体租金洼地签下临街十年长约，街头熟客与堂食口碑大幅抬升！",
                notice = "洼地老铺长约落定！现金 +¥5,000，堂食被动 +20%！",
            },
            {
                id = "folk_partnership",
                title = "民间老乡合伙统购供应链",
                subtitle = "拉上老周、梅姐共建批发货源池，先把成本压到全街最低",
                branch_id = "branch_2011_folk",
                branch_tag = "持久分支：老乡供应链联盟",
                permanent_effect_desc = "永久食材进货 -12%，声望与人脉双升",
                branch_bonuses = { stock_discount_add = 0.12 },
                synergies = {
                    { trait = "hometown_net", label = "老乡人脉：联采分红 +¥2,600/老陈+10", effects = { cash = 2600, npc_affinity = { lao_chen = 10 } } },
                    { trait = "negotiator", label = "嘴替谈判手：再压批发价 +¥2,500", effects = { cash = 2500, rep = 5 } },
                },
                tags = {
                    { text = "+¥10,000", tone = "gold" },
                    { text = "进货-12%", tone = "green" },
                    { text = "老周/梅姐+15", tone = "orange" },
                },
                effects = { cash = 10000, rep = 10, npc_affinity = { lao_zhou = 15, mei_jie = 15 } },
                milestone_id = "era_2011_folk",
                milestone_label = "2011 组建民间老乡食材供应链联盟",
                timeline = "联合老周与梅姐搭建老乡统购货源池，现金 +¥10,000 且进货永久 -12%！",
                notice = "民间供应链联盟成立！现金 +¥10,000，永久进货 -12%！",
            },
        },
        ng_plus_option = {
            id = "ng_2011_prophet",
            is_ng_plus = true,
            title = "【先知】电商爆品 × 实体低租双锁",
            subtitle = "凭先知记忆同步双线卡位，但连轴高强度操盘会明显透支健康与精力",
            branch_id = "branch_2011_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久线上客流 +25%，进货 -12%，堂食被动 +20%（代价：健康 -8 / 心态 -4）",
            branch_bonuses = { online_order_mult_add = 0.25, stock_discount_add = 0.12, stall_passive_mult_add = 0.20 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥14,000", tone = "gold" },
                { text = "蓝图+3", tone = "blue" },
                { text = "健康-8 · 心态-4", tone = "red" },
            },
            effects = { cash = 14000, blueprint = 3, rep = 18, health = -8, mood = -4 },
            milestone_id = "era_2011_ng_prophet",
            milestone_label = "2011 二周目先知电商与实业双丰收",
            timeline = "凭二周目先知视野同步卡位早期电商与实体低租（透支健康 -8），现金 +¥14,000！",
            notice = "【二周目先知】实业电商双锁完成！现金 +¥14,000，蓝图 +3（健康 -8 / 心态 -4）！",
        },
    },
    era_2015_mobile = {
        era_key = "era_2015_mobile",
        era_year = 2015,
        tag = "[2015 移动支付浪潮]",
        tag_tone = "blue",
        title = "扫码革命 · 摊位与资本共振",
        prompt = "2015 年扫码支付席卷大街小巷，极光咖啡馆天使投资人云集，从早年一路拼过来的你准备如何乘风跃迁？",
        options = {
            {
                id = "qr_full_digital",
                title = "全面接入扫码点单与外卖补贴",
                subtitle = "抢吃第一波 O2O 平台补贴，把实业熟客沉淀进手机端",
                branch_id = "branch_2015_qr",
                branch_tag = "持久分支：扫码 O2O 先锋",
                permanent_effect_desc = "永久线上客流 +25%，商业 +4",
                branch_bonuses = { online_order_mult_add = 0.25 },
                synergies = {
                    { trait = "night_owl", label = "铁胃夜猫：夜宵外卖爆单 +¥2,400", effects = { cash = 2400, rep = 6 } },
                    { background = "student_loan", label = "小镇做题家：补贴回款减负 ¥1,500", effects = { student_loan = -1500, skill = { biz = 3 } } },
                },
                tags = {
                    { text = "+¥11,000", tone = "gold" },
                    { text = "线上客流+25%", tone = "blue" },
                    { text = "声望+15", tone = "green" },
                },
                effects = { cash = 11000, rep = 15, skill = { biz = 4 } },
                milestone_id = "era_2015_qr",
                milestone_label = "2015 全面接入移动扫码与 O2O 浪潮",
                timeline = "第一时间接入扫码点单与外卖补贴，营收跃升 +¥11,000！",
                notice = "扫码 O2O 升级完成！现金 +¥11,000，永久线上客流 +25%！",
            },
            {
                id = "aurora_angel_seed",
                title = "携实业数据赴极光咖啡馆路演",
                subtitle = "用扎实的多年流水打动天使资本，助推孵化楼软件产品起飞",
                branch_id = "branch_2015_angel",
                branch_tag = "持久分支：极光双创快轨",
                permanent_effect_desc = "永久 PMF 研发 +18%，办公室营收 +12%",
                branch_bonuses = { pmf_mult_add = 0.18, office_income_mult_add = 0.12 },
                synergies = {
                    { background = "tech_geek", label = "极客斜杠：代码演示加分 PMF+10", effects = { pmf = 10, skill = { tech = 4 } } },
                    { trait = "negotiator", label = "嘴替谈判手：估值抬高 +¥3,500", effects = { company_cash = 3500, rep = 6 } },
                },
                tags = {
                    { text = "+¥6,000", tone = "gold" },
                    { text = "公司+¥15,000", tone = "blue" },
                    { text = "PMF+16%", tone = "green" },
                },
                effects = { cash = 6000, company_cash = 15000, pmf = 16, npc_affinity = { gu_mingchuan = 15 } },
                milestone_id = "era_2015_angel",
                milestone_label = "2015 携实业流水切入极光天使赛道",
                timeline = "携多年真实流水登上极光路演桌，公司专户获 +¥15,000 且 PMF +16%！",
                notice = "极光双创快轨开启！个人 +¥6,000，公司 +¥15,000，PMF +16%！",
            },
            {
                id = "brand_chain_standard",
                title = "沉淀标准配方打造街区金字招牌",
                subtitle = "不被补贴战带偏节奏，稳步夯实客单溢价与多店标准",
                branch_id = "branch_2015_brand",
                branch_tag = "持久分支：标准连锁雏形",
                permanent_effect_desc = "永久摊位客单 +12%，堂食被动 +12%",
                branch_bonuses = { stall_price_mult_add = 0.12, stall_passive_mult_add = 0.12 },
                synergies = {
                    { background = "family_shop", label = "城郊老铺家庭：祖传工艺标准化 +¥2,500", effects = { cash = 2500, blueprint = 2 } },
                    { trait = "frugal_master", label = "抠门账房：标准化降损耗 +¥2,200", effects = { cash = 2200, mood = 6 } },
                },
                tags = {
                    { text = "+¥9,000", tone = "gold" },
                    { text = "蓝图+3", tone = "blue" },
                    { text = "声望+20", tone = "orange" },
                },
                effects = { cash = 9000, rep = 20, blueprint = 3, mood = 8 },
                milestone_id = "era_2015_brand",
                milestone_label = "2015 沉淀街头小吃标准化品牌体系",
                timeline = "在补贴混战中守住品质标准，蓝图 +3、声望 +20 且获永久客单溢价！",
                notice = "品牌标准化达成！现金 +¥9,000，蓝图 +3，永久客单 +12%！",
            },
        },
        ng_plus_option = {
            id = "ng_2015_prophet",
            is_ng_plus = true,
            title = "【先知】移动支付 × 天使双核收割",
            subtitle = "吃满 O2O 补贴并直切天使双核，但高压多线程操盘将损耗健康与心态",
            branch_id = "branch_2015_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久线上客流 +25%，PMF +18%，客单溢价 +10%（代价：健康 -8 / 心态 -5）",
            branch_bonuses = { online_order_mult_add = 0.25, pmf_mult_add = 0.18, stall_price_mult_add = 0.10 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥16,000", tone = "gold" },
                { text = "蓝图+3", tone = "blue" },
                { text = "健康-8 · 心态-5", tone = "red" },
            },
            effects = { cash = 16000, company_cash = 12000, blueprint = 3, pmf = 15, rep = 18, health = -8, mood = -5 },
            milestone_id = "era_2015_ng_prophet",
            milestone_label = "2015 二周目先知移动与创投双核共振",
            timeline = "凭二周目先知视野吃透 2015 移动支付红利（高压操盘健康 -8），个人与公司双线跃升！",
            notice = "【二周目先知】2015 双核共振！个人 +¥16,000，蓝图 +3（健康 -8 / 心态 -5）！",
        },
    },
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
                synergies = {
                    { trait = "negotiator", label = "嘴替谈判手：砍掉苛刻对赌 +¥3,000/心态+6", effects = { cash = 3000, mood = 6 } },
                    { background = "drifter", label = "跨城漂泊者：跨城流量放大 +¥3,200", effects = { cash = 3200, network = 5 } },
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
                synergies = {
                    { background = "family_shop", label = "城郊老铺家庭：老味道共鸣 +¥2,400", effects = { cash = 2400, rep = 6 } },
                    { trait = "night_owl", label = "铁胃夜猫：深夜回头客 +¥2,200", effects = { cash = 2200, regulars = 10 } },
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
                synergies = {
                    { background = "tech_geek", label = "极客斜杠：技术壁垒加分 PMF+8", effects = { pmf = 8, skill = { tech = 4 } } },
                    { background = "student_loan", label = "小镇做题家：抗压路演成功 勇气+6", effects = { skill = { courage = 6 }, student_loan = -1500 } },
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
            subtitle = "凭二周目记忆提前抢跑私域矩阵，但极致控盘会透支健康与当夜体力",
            branch_id = "branch_2018_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久线上客流 +30%，办公室营收 +15%，蓝图 +3（代价：健康 -8 / 心态 -6）",
            branch_bonuses = { online_order_mult_add = 0.30, office_income_mult_add = 0.15 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥18,000", tone = "gold" },
                { text = "蓝图+3", tone = "blue" },
                { text = "健康-8 · 心态-6", tone = "red" },
            },
            effects = { cash = 18000, blueprint = 3, pmf = 18, rep = 18, health = -8, mood = -6 },
            milestone_id = "era_2018_ng_prophet",
            milestone_label = "2018 二周目先知布局私域与轻资产连锁",
            timeline = "凭二周目先知视野提前卡位私域与轻资产连锁（连续熬夜健康 -8），现金 +¥18,000！",
            notice = "【二周目先知】私域矩阵落成！现金 +¥18,000，蓝图 +3（健康 -8 / 心态 -6）！",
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
                synergies = {
                    { trait = "hometown_net", label = "老乡人脉：社区热心接龙 声望+10", effects = { rep = 10, cash = 2000 } },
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
                synergies = {
                    { trait = "frugal_master", label = "抠门账房：再省半年押金 +¥3,000", effects = { cash = 3000, skill = { biz = 4 } } },
                    { trait = "negotiator", label = "嘴替谈判手：谈下免租期 +¥3,200", effects = { cash = 3200, rep = 5 } },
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
            subtitle = "寒冬里同时押注冷链保供与抄底旺铺，收益丰厚但身心承受高压透支",
            branch_id = "branch_2020_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久 Lv3/Lv4 半价，进货 -12%，堂食被动 +25%（代价：健康 -10 / 心态 -6）",
            branch_bonuses = { stock_discount_add = 0.12, stall_passive_mult_add = 0.25 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥24,000", tone = "gold" },
                { text = "Lv3/Lv4半价", tone = "blue" },
                { text = "健康-10 · 心态-6", tone = "red" },
            },
            effects = { cash = 24000, rep = 22, health = -10, mood = -6, npc_affinity = { lao_chen = 20 } },
            special_flag = "shop_half_discount",
            milestone_id = "era_2020_ng_prophet",
            milestone_label = "2020 二周目先知冷链保供与逆势抄底双赢",
            timeline = "凭二周目先知视野逆势抄底旺铺并打通冷链（超负荷抗压健康 -10），扩店永久半价！",
            notice = "【二周目先知】冷链抄底双赢！现金 +¥24,000，Lv3/Lv4 半价（健康 -10 / 心态 -6）！",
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
                synergies = {
                    { background = "tech_geek", label = "极客斜杠：开源底座起飞 PMF+10/技术+5", effects = { pmf = 10, skill = { tech = 5 } } },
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
            subtitle = "提前抢跑全栈 AI 架构与实体双核爆发，但超载改命显著损耗健康与精力",
            branch_id = "branch_2023_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久办公室营收 +30%，堂食被动 +30%，PMF +20%（代价：健康 -10 / 心态 -6）",
            branch_bonuses = { office_income_mult_add = 0.30, stall_passive_mult_add = 0.30, pmf_mult_add = 0.20 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥32,000", tone = "gold" },
                { text = "公司+¥30,000", tone = "blue" },
                { text = "健康-10 · 心态-6", tone = "red" },
            },
            effects = { cash = 32000, company_cash = 30000, rep = 24, health = -10, mood = -6, skill = { tech = 8, biz = 6 }, npc_affinity = { zhou_zijie = 20, chen_xiaoman = 20 } },
            milestone_id = "era_2023_ng_prophet",
            milestone_label = "2023 二周目先知跑通 AI 与实体双核共振",
            timeline = "凭二周目先知视野打造 AI 与实体双核共振（超负荷研发健康 -10），双线全面起飞！",
            notice = "【二周目先知】双核共振开启！个人 +¥32,000，公司 +¥30,000（健康 -10 / 心态 -6）！",
        },
    },
    era_2027_nearfuture = {
        era_key = "era_2027_nearfuture",
        era_year = 2027,
        tag = "[2027 近未来前哨]",
        tag_tone = "purple",
        title = "智能体常态化 · 效率还是温度？",
        prompt = "2027 年家用服务机器人与多语言 AI 智能体进入寻常街巷，作为站在新周期前沿的创业者，你准备如何定义下一个十年？",
        options = {
            {
                id = "agent_global_saas",
                title = "部署多语言智能体出海矩阵",
                subtitle = "一人调动十路智能体收割海外订阅，把 AI 杠杆推至极致",
                branch_id = "branch_2027_global_agent",
                branch_tag = "持久分支：全球智能体矩阵",
                permanent_effect_desc = "永久办公室营收 +25%，PMF 研发 +15%",
                branch_bonuses = { office_income_mult_add = 0.25, pmf_mult_add = 0.15 },
                synergies = {
                    { background = "tech_geek", label = "极客斜杠：自研微调模型 +¥6,000/技术+5", effects = { company_cash = 6000, skill = { tech = 5 } } },
                    { background = "drifter", label = "跨城漂泊者：跨境渠道爆发 +¥5,000", effects = { cash = 5000, network = 8 } },
                },
                tags = {
                    { text = "+¥16,000", tone = "gold" },
                    { text = "公司+¥28,000", tone = "blue" },
                    { text = "技术+8", tone = "green" },
                },
                effects = { cash = 16000, company_cash = 28000, skill = { tech = 8 }, rep = 18 },
                milestone_id = "era_2027_global_agent",
                milestone_label = "2027 跑通多语言 AI 智能体跨境订阅",
                timeline = "部署多语言 AI 智能体出海矩阵，个人 +¥16,000、公司 +¥28,000！",
                notice = "全球智能体出海启航！个人 +¥16,000，公司 +¥28,000，技术 +8！",
            },
            {
                id = "human_warmth_flagship",
                title = "打造真人手作烟火体验馆",
                subtitle = "自动化越泛滥，亲手翻面与面对面温度越成为稀缺溢价",
                branch_id = "branch_2027_human_warmth",
                branch_tag = "持久分支：真人烟火溢价",
                permanent_effect_desc = "永久摊位客单 +15%，堂食被动 +20%",
                branch_bonuses = { stall_price_mult_add = 0.15, stall_passive_mult_add = 0.20 },
                synergies = {
                    { trait = "night_owl", label = "铁胃夜猫：深夜主理人招牌 +¥4,000", effects = { cash = 4000, mood = 8 } },
                    { background = "family_shop", label = "城郊老铺家庭：手艺传承故事 声望+10", effects = { rep = 10, cash = 3000 } },
                },
                tags = {
                    { text = "+¥22,000", tone = "gold" },
                    { text = "声望+24", tone = "blue" },
                    { text = "心态+14", tone = "green" },
                },
                effects = { cash = 22000, rep = 24, mood = 14, regulars = 20 },
                milestone_id = "era_2027_human_warmth",
                milestone_label = "2027 在自动时代凭真人手作赢得稀缺溢价",
                timeline = "逆势打造真人手作烟火体验馆，赢得全城打卡与永久客单 +15%！",
                notice = "真人烟火馆爆红！现金 +¥22,000，永久客单 +15%！",
            },
            {
                id = "community_care_network",
                title = "布局老城社区银发与便民站",
                subtitle = "把轻科技接入社区陪伴与便民餐饮，构筑穿越周期的刚需网",
                branch_id = "branch_2027_community",
                branch_tag = "持久分支：社区便民刚需网",
                permanent_effect_desc = "永久进货 -10%，堂食被动 +18%",
                branch_bonuses = { stock_discount_add = 0.10, stall_passive_mult_add = 0.18 },
                synergies = {
                    { trait = "hometown_net", label = "老乡人脉：社区口碑爆棚 +¥3,500/声望+10", effects = { cash = 3500, rep = 10 } },
                    { trait = "frugal_master", label = "抠门账房：精益运营分红 +¥4,000", effects = { cash = 4000, skill = { biz = 4 } } },
                },
                tags = {
                    { text = "+¥14,000", tone = "gold" },
                    { text = "健康+10", tone = "green" },
                    { text = "老陈/苏念+15", tone = "orange" },
                },
                effects = { cash = 14000, health = 10, mood = 12, rep = 20, npc_affinity = { lao_chen = 15, su_nian = 15 } },
                milestone_id = "era_2027_community",
                milestone_label = "2027 搭建老城社区智慧便民服务站",
                timeline = "深耕老城社区银发与便民刚需网，健康、口碑与稳定现金流三丰收！",
                notice = "社区便民网落成！现金 +¥14,000，健康 +10，老陈/苏念 +15！",
            },
        },
        ng_plus_option = {
            id = "ng_2027_prophet",
            is_ng_plus = true,
            title = "【先知】智能体出海 × 社区烟火双翼",
            subtitle = "双线押注跨境订阅与线下据点，利润丰厚但需要承受高强度劳损",
            branch_id = "branch_2027_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "永久办公室营收 +25%，摊位客单 +15%，进货 -10%（代价：健康 -9 / 心态 -4）",
            branch_bonuses = { office_income_mult_add = 0.25, stall_price_mult_add = 0.15, stock_discount_add = 0.10 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "+¥28,000", tone = "gold" },
                { text = "公司+¥28,000", tone = "blue" },
                { text = "健康-9 · 心态-4", tone = "red" },
            },
            effects = { cash = 28000, company_cash = 28000, rep = 25, health = -9, mood = -4, skill = { tech = 6, biz = 6 } },
            milestone_id = "era_2027_ng_prophet",
            milestone_label = "2027 二周目先知跑通出海与烟火双翼模式",
            timeline = "凭二周目先知视野同步布局全球智能体与社区烟火（双线操劳健康 -9），双翼齐飞！",
            notice = "【二周目先知】双翼共振！个人 +¥28,000，公司 +¥28,000（健康 -9 / 心态 -4）！",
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
            subtitle = "带着两世记忆奔波圆梦并设校友基金，抹平遗憾但透支半生健康",
            branch_id = "branch_2030_ng_prophet",
            branch_tag = "二周目先知",
            permanent_effect_desc = "遗憾值 -25，永久摊位溢价 +15%，办公室营收 +20%（代价：健康 -10 / 心态 -4）",
            branch_bonuses = { stall_price_mult_add = 0.15, office_income_mult_add = 0.20 },
            tags = {
                { text = "二周目先知", tone = "purple" },
                { text = "无憾+25", tone = "gold" },
                { text = "声望+30", tone = "blue" },
                { text = "健康-10 · 心态-4", tone = "red" },
            },
            effects = { cash = 10000, rep = 30, mood = -4, health = -10, skill = { courage = 10 }, npc_affinity = { su_nian = 25 } },
            regret_reduce = 25.0,
            milestone_id = "era_2030_ng_prophet",
            milestone_label = "2030 二周目先知彻底抚平二十年遗憾",
            timeline = "两世记忆交汇于 2030 南门纪念碑（两世奔波健康 -10），遗憾值 -25，步步无憾！",
            notice = "【二周目先知】如果当年，步步无憾！遗憾值 -25，声望 +30（健康 -10 / 心态 -4）！",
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
    [2011] = "era_2011_ecommerce",
    [2015] = "era_2015_mobile",
    [2018] = "era_2018_viral",
    [2020] = "era_2020_resilience",
    [2023] = "era_2023_ai_wave",
    [2027] = "era_2027_nearfuture",
    [2030] = "era_2030_letter",
}

--- 收集指定抉择选项对当前玩家出身/特质命中的额外联动加成（2015 默认 balanced + 无特质时返回空列表）
---@param state table|nil
---@param opt table|nil
---@return table[] matchedSynergies
local function collectMatchedSynergies(state, opt)
    local matched = {}
    if type(state) ~= "table" or type(opt) ~= "table" or type(opt.synergies) ~= "table" then
        return matched
    end
    local op = type(state.origin_profile) == "table" and state.origin_profile or nil
    local bgId = (op and type(op.background_id) == "string") and op.background_id or "balanced"
    for i = 1, #opt.synergies do
        local syn = opt.synergies[i]
        if type(syn) == "table" then
            local hitTrait = (type(syn.trait) == "string")
                and (type(LifeDimensionService.HasTrait) == "function")
                and LifeDimensionService.HasTrait(state, syn.trait)
            local hitBg = (type(syn.background) == "string") and (bgId == syn.background)
            if hitTrait or hitBg then
                table.insert(matched, syn)
            end
        end
    end
    return matched
end

--- 获取指定时代抉择配置（二周目 ng_plus=true 时自动追加第 4 个隐藏先知选项；命中特质/出身时动态追加加成徽标）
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
    local rawList = {}
    for i = 1, #cfg.options do
        table.insert(rawList, cfg.options[i])
    end
    if state ~= nil and state.ng_plus == true and type(cfg.ng_plus_option) == "table" then
        table.insert(rawList, cfg.ng_plus_option)
    end

    -- 浅拷贝选项并动态注入命中的特质/出身联动标签（绝不污染静态配置表）
    local options = {}
    for i = 1, #rawList do
        local srcOpt = rawList[i]
        if type(srcOpt) == "table" then
            local syns = collectMatchedSynergies(state, srcOpt)
            if #syns > 0 then
                local optCopy = {}
                for k, v in pairs(srcOpt) do
                    optCopy[k] = v
                end
                local tagsCopy = {}
                if type(srcOpt.tags) == "table" then
                    for j = 1, #srcOpt.tags do
                        table.insert(tagsCopy, srcOpt.tags[j])
                    end
                end
                local labels = {}
                for j = 1, #syns do
                    table.insert(labels, syns[j].label)
                    table.insert(tagsCopy, { text = syns[j].label, tone = "purple" })
                end
                optCopy.tags = tagsCopy
                optCopy.synergy_tag = table.concat(labels, "；")
                table.insert(options, optCopy)
            else
                table.insert(options, srcOpt)
            end
        end
    end
    local rawCfg = {
        era_key = cfg.era_key,
        era_year = cfg.era_year,
        tag = cfg.tag,
        tag_tone = cfg.tag_tone,
        title = cfg.title,
        prompt = cfg.prompt,
        options = options,
        chosen_option_id = chosen,
    }
    -- P1-05：2030 回信文案动态适配玩家真实开局年份 start_year（消除 2008/2020/2024 轨“2015 十五载”时间穿帮）
    if eraKey == "era_2030_letter" then
        local sy = math.floor(GameState.SafeNum(state and state.start_year, 2015))
        local span = math.max(1, 2030 - sy)
        if sy ~= 2015 then
            rawCfg.tag = string.format("[2030 %d年回信]", span)
            rawCfg.prompt = string.format("近未来无人配送已掠过南门上空，同窗苏念拿出 %d 年那晚留存的旧车票，问你这一世最想写下一句什么：", sy)
            for i = 1, #rawCfg.options do
                local o = rawCfg.options[i]
                if type(o) == "table" and o.id == "toast_original_heart" then
                    local oCopy = {}
                    for k, v in pairs(o) do oCopy[k] = v end
                    oCopy.title = string.format("敬 %d 敢出发的自己", sy)
                    rawCfg.options[i] = oCopy
                end
            end
        end
    end
    -- 增量注入多拍互动剧场字段（100% 保留原有字段，供 NarrativeTheaterModal / ShowEraChoice 直接消费）
    local theater = NarrativeTheaterService.BuildEraChoiceScene(state, eraKey, rawCfg)
    if type(theater) == "table" then
        rawCfg.theater = theater
        rawCfg.id = theater.id
        rawCfg.kind = "era_choice"
        rawCfg.eraYear = theater.eraYear
        rawCfg.eraCardKey = theater.eraCardKey
        rawCfg.chapterTag = theater.chapterTag
        rawCfg.location = theater.location
        rawCfg.timeTag = theater.timeTag
        rawCfg.atmosphere = theater.atmosphere
        rawCfg.callbackBadges = theater.callbackBadges
        rawCfg.beats = theater.beats
        rawCfg.choicePrompt = theater.choicePrompt
        rawCfg.choices = theater.choices
        rawCfg.options = theater.choices
        rawCfg.fastStoryMode = theater.fastStoryMode
    end
    return rawCfg
end

--- 显式构建时代岔路口的多拍剧场协议对象（SceneTheaterSpec）
---@param state table|nil
---@param eraKey string
---@return table|nil
function EraChoiceService.BuildTheaterScene(state, eraKey)
    local cfg = EraChoiceService.GetChoiceConfig(eraKey, state)
    return (type(cfg) == "table" and cfg.theater) or cfg
end

--- 便捷别名：按年份或 eraKey 获取当前可用选项列表（支持二周目先知第 4 选项）
---@param state table
---@param yearOrKey integer|string
---@return table[]
function EraChoiceService.GetChoices(state, yearOrKey)
    local key = nil
    if type(yearOrKey) == "number" then
        key = YEAR_TO_ERA_KEY[math.floor(yearOrKey)]
    elseif type(yearOrKey) == "string" then
        key = yearOrKey
    end
    if type(key) ~= "string" or key == "" then
        return {}
    end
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
    if picked == nil then
        if optionId == nil or optionId == "" then
            picked = cfg.options[1]
        else
            return false, "无效的抉择选项：" .. tostring(optionId), nil
        end
    end
    if picked == nil then
        return false, "无效的抉择选项。", nil
    end

    choicesMap[eraKey] = picked.id
    local convertedCompanyCash = applyEffectsWithCompanyCashGuard(state, picked.effects)

    -- 兑现命中的特质/出身联动加成
    local matchedSyns = collectMatchedSynergies(state, picked)
    local synergyNotes = {}
    for i = 1, #matchedSyns do
        local syn = matchedSyns[i]
        if type(syn.effects) == "table" then
            local convSyn = applyEffectsWithCompanyCashGuard(state, syn.effects)
            if convSyn then
                convertedCompanyCash = true
            end
        end
        if type(syn.label) == "string" and syn.label ~= "" then
            table.insert(synergyNotes, syn.label)
        end
    end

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
    -- 记录蝴蝶效应记忆标记、真实触发的回响次数与 NPC 原则信任度变化，确保 3/5/10 年后产生回响
    local theaterDef = type(StoryData.era_choice_theaters) == "table" and StoryData.era_choice_theaters[eraKey] or nil
    if type(theaterDef) == "table" and type(theaterDef.callbackCandidates) == "table" then
        MemoryService.CollectCallbacks(state, theaterDef.callbackCandidates, {
            markFired = true,
            contextTag = eraKey,
        })
    end
    local optMeta = (type(theaterDef) == "table" and type(theaterDef.optionMeta) == "table") and theaterDef.optionMeta[picked.id] or nil
    if type(optMeta) == "table" then
        if type(optMeta.memoryTag) == "string" and optMeta.memoryTag ~= "" then
            MemoryService.Record(state, optMeta.memoryTag, { year = cfg.era_year })
        end
        if type(optMeta.trustDelta) == "table" then
            for nid, delta in pairs(optMeta.trustDelta) do
                GameState.AdjustNpcTrust(state, nid, delta)
            end
        end
    end
    -- Sprint 2A：道德捷径写入不可卸下的永久伤疤，且所有时代抉择记入毒舌账单供 2035 热敏小票打印
    local memTag = type(optMeta) == "table" and optMeta.memoryTag or nil
    local scarIdForChoice = nil
    local choiceRoast = "当年的岔路口，一落子就再也没回头。"
    if picked.id == "mcn_blitz" or memTag == "MEM_2018_MCN_SOLD" then
        scarIdForChoice = "SCAR_PREFAB_SHORTCUT"
        choiceRoast = "嘴上说着流量变现，铁板偷偷换成了工业预制包。"
    elseif memTag == "MEM_2020_CUT_COST" or picked.id == "cut_cost" then
        scarIdForChoice = "SCAR_SQUEEZE_PARTNER"
        choiceRoast = "收下小满的缓薪条保住账面，也悄悄拧松了信任螺丝。"
        if type(state.judas_state) == "table" then
            state.judas_state.risk_score = math.floor(GameState.SafeNum(state.judas_state.risk_score, 0)) + 60
        end
    elseif picked.id == "fair_price_supply" then
        choiceRoast = "寒冬里守住平价黄线，全街坊记你这份热乎情。"
        if type(state.judas_state) == "table" then
            state.judas_state.risk_score = math.max(0, math.floor(GameState.SafeNum(state.judas_state.risk_score, 0)) - 15)
        end
    elseif picked.id == "community_group_buy" then
        choiceRoast = "高毛利接龙救活了账面，但连轴赶单让团队暗暗吃紧。"
        if type(state.judas_state) == "table" then
            state.judas_state.risk_score = math.floor(GameState.SafeNum(state.judas_state.risk_score, 0)) + 25
        end
    elseif memTag == "MEM_2023_AI_COLD" then
        choiceRoast = "效率拉满到极致，工位安静得像机房。"
    elseif picked.id == "craft_word_of_mouth" or memTag == "MEM_2018_CRAFT_KEEP" then
        choiceRoast = "拒绝流量快钱，死磕手工焦香。"
    elseif picked.id == "bottom_fish_shop" or memTag == "MEM_2020_BOTTOM_FISH" then
        choiceRoast = "别人撤退你抄底，全靠一颗大心脏。"
        if type(state.judas_state) == "table" then
            state.judas_state.risk_score = math.floor(GameState.SafeNum(state.judas_state.risk_score, 0)) + 30
        end
    end
    MemoryService.RecordDeed(state, "deed_era_" .. tostring(eraKey), {
        year = math.floor(GameState.SafeNum(cfg.era_year, state.year or 2018)),
        label = string.format("%d抉择：%s", math.floor(GameState.SafeNum(cfg.era_year, 2018)), tostring(picked.title or picked.id)),
        priceText = picked.branch_tag or "时代落子",
        roastNote = choiceRoast,
        scarId = scarIdForChoice,
        tag = scarIdForChoice and "伤疤" or "时代",
    })
    if type(theaterDef) == "table" and type(theaterDef.id) == "string" then
        MemoryService.MarkScenePlayed(state, theaterDef.id, picked.id)
    end
    state.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(state)

    local timelineLine = picked.timeline or picked.title
    if eraKey == "era_2030_letter" and picked.id == "toast_original_heart" then
        local sy = math.floor(GameState.SafeNum(state.start_year, 2015))
        if sy ~= 2015 then
            timelineLine = string.format("在 2030 南门举杯敬那个 %d 勇敢迈出第一步的自己，过往遗憾全面抚平！", sy)
        end
    end
    GameState.AddTimeline(state, timelineLine, "era")
    StartupService.RecalculateMetrics(state)

    local finalMsg = picked.notice or picked.title
    if #synergyNotes > 0 then
        finalMsg = finalMsg .. "【" .. table.concat(synergyNotes, "；") .. "】"
    end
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

    if type(state.stats) ~= "table" then
        state.stats = {}
    end
    if type(state.stats.annual_choices_picked) ~= "table" then
        state.stats.annual_choices_picked = {}
    end
    local yearKey = tostring(targetYear)
    if (type(state.stats.annual_choices_picked[yearKey]) == "string" and state.stats.annual_choices_picked[yearKey] ~= "")
        or (targetReport and type(targetReport.small_choice_picked) == "string" and targetReport.small_choice_picked ~= "") then
        return false, "该年度小抉择已完成。"
    end

    local picked = nil
    for i = 1, #smallChoice.options do
        if smallChoice.options[i].id == optionId then
            picked = smallChoice.options[i]
            break
        end
    end
    if picked == nil then
        if optionId == nil or optionId == "" then
            picked = smallChoice.options[1]
        else
            return false, "无效的年度小抉择选项。"
        end
    end

    local converted = applyEffectsWithCompanyCashGuard(state, picked.effects)
    state.stats.annual_choices_picked[yearKey] = picked.id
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
