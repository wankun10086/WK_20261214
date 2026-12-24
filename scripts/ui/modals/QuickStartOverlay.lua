-- ============================================================================
-- QuickStartOverlay.lua
-- 《如果当年》电影海报 × 时代毕业车票开场封面与建档浮层
-- 视觉重构：
--   - 左侧 ~62% 全透展示 3D 大学南门实景，叠加极克制电影胶片暗角 + 左上杂志封面级大片主标题
--     《如果当年》（28pt 暖白大字 + 金线 + 年代诗意标语）与左下极简操作徽标
--   - 右侧瘦身为「毕业车票 × 胶片档案」温暖暗房卡：
--     * 年份胶片刻度条（2008 / 2015 / 2020 / 2024 + < / >）+ NanoVG 时代电影明信片预览
--     * 当年遗憾心愿 5 选 1 情感选卡（首屏直达，3 秒入局）
--     * 折叠式「自定义出身 · 城市 · 底牌特质」抽屉（默认一行紧凑摘要胶囊，点开完整展开）
--   - 100% 兼容 quickstart_btn_start / continue / meta / daily / ngplus / quickstart_year_* /
--     quickstart_bg_* / quickstart_city_* / quickstart_trait_* / regret_opt_1..5 全部既有 ID
--   - 根治 #10 孤冒号/孤句号断行与杂色边框冲突
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local VectorIcons = require("ui.VectorIcons")
local PortraitCatalog = require("ui.PortraitCatalog")
local MotionKit = require("ui.MotionKit")
local ModalStack = require("ui.ModalStack")
local RadarChart = require("ui.RadarChart")
local Era2015Data = require("data.era_2015_2035")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

local YEAR_MIN = 2008
local YEAR_MAX = 2024
local LOCKED_MAIN_YEAR = 2015

---@class QuickStartRegretOption
---@field id string
---@field title string
---@field hint string

---@class QuickStartOriginConfig
---@field start_year integer
---@field background_id string
---@field city_tier string
---@field traits string[]

---@class QuickStartOptions
---@field regrets? QuickStartRegretOption[]
---@field hasSave? boolean
---@field saveSummary? string
---@field metaSummary? string
---@field dailySeed? table|nil
---@field canNgPlus? boolean
---@field ngPlusEnabled? boolean
---@field inputBridge? InputBridge
---@field onStartNew? fun(regretId: string, originConfig: QuickStartOriginConfig)
---@field onConfirmStartNew? fun(regretId: string, proceed: fun(), originConfig?: QuickStartOriginConfig)
---@field onContinue? fun()
---@field onOpenMetaGallery? fun()
---@field onStartDaily? fun(seedInfo: table, originConfig?: QuickStartOriginConfig)
---@field onToggleNgPlus? fun(enabled: boolean)

---@class QuickStartOverlay
---@field root_ SafeAreaView
---@field card_ Panel
---@field vignette_ FilmVignette
---@field heroEraTagLabel_ Label
---@field heroSubtitleLabel_ Label
---@field topEraBadgeLabel_ Label
---@field plazaTitleLabel_ Label
---@field yearValueLabel_ Label
---@field yearQuickRow_ Panel
---@field eraPreviewBox_ Panel
---@field customSummaryLabel_ Label
---@field customExpandIcon_ VectorIcon
---@field customDrawerBody_ Panel
---@field customExpanded_ boolean
---@field bgListBox_ Panel
---@field cityRow_ Panel
---@field cityHintLabel_ Label
---@field traitHeaderLabel_ Label
---@field traitListBox_ Panel
---@field regretListBox_ Panel
---@field startBtnLabel_ Label
---@field continueBtn_ Panel
---@field continueSubLabel_ Label
---@field metaSummaryLabel_ Label
---@field dailyBtn_ Panel
---@field dailyBtnLabel_ Label
---@field ngPlusBtn_ Panel
---@field ngPlusBtnLabel_ Label
---@field dailySeed_ table|nil
---@field ngPlusEnabled_ boolean
---@field inputBridge_ InputBridge|nil
---@field regrets_ QuickStartRegretOption[]
---@field selectedRegretId_ string
---@field selectedStartYear_ integer
---@field selectedBackgroundId_ string
---@field selectedCityTier_ string
---@field selectedTraits_ string[]
---@field hasSave_ boolean
---@field isOpen_ boolean
local QuickStartOverlay = {}
QuickStartOverlay.__index = QuickStartOverlay

---@type QuickStartRegretOption[]
local DEFAULT_REGRETS = {
    { id = "REGRET_01", title = "当年没敢推的那辆车", hint = "从二手烤冷面车做到临街实体小店" },
    { id = "REGRET_02", title = "没和室友签完的协议", hint = "与周子杰共建创业基地并跑通盈利" },
    { id = "REGRET_03", title = "雨夜错过送伞的人", hint = "接住苏念递来的伞并准时赴每一次约" },
    { id = "REGRET_04", title = "跌倒后脱下长衫", hint = "历经低谷回夜市还债翻身重启人生" },
    { id = "REGRET_05", title = "为深夜赶路人留一盏灯", hint = "守护深夜熟客林默与夜市烟火灯光" },
}

local FALLBACK_BACKGROUNDS = {
    { id = "student_loan", name = "小镇做题家", tag = "助学贷", tagTone = "blue", pros = "技能成长 +35% · 谈判心态稳", cons = "开局背负 ¥6,000 助学贷款" },
    { id = "family_shop", name = "城郊老铺家庭", tag = "老铺底子", tagTone = "amber", pros = "进货成本 -15% · 退路金 +¥1,800", cons = "家人催稳频发，亲情与自我拉扯" },
    { id = "tech_geek", name = "极客斜杠", tag = "技术宅", tagTone = "purple", pros = "初始技术 +2 · 原型 PMF +12", cons = "体力上限偏低，熬夜更易过劳" },
    { id = "drifter", name = "跨城漂泊者", tag = "漂泊闯荡", tagTone = "orange", pros = "客单与估值天花板 +18%", cons = "每日需承担跨城租房压力" },
}

local FALLBACK_CITIES = {
    { id = "tier1", name = "一线大都市", short = "一线", desc = "高估值与大厂人脉，租房与生活成本同步攀升" },
    { id = "tier2", name = "新一线省会", short = "新一线", desc = "均衡成长曲线，大学城夜市与创业孵化并存" },
    { id = "county", name = "烟火县城", short = "县城", desc = "低成本高亲情起点，实业与熟客复购稳健" },
}

local FALLBACK_TRAITS = {
    { id = "negotiator", name = "嘴替谈判手", tag = "谈判", desc = "谈判解锁隐藏压价/拆穿选项，零损耗划条款" },
    { id = "night_owl", name = "铁胃夜猫", tag = "夜市", desc = "夜市黄金档效率 +20%，熬夜过劳伤害减半" },
    { id = "hometown_net", name = "老乡人脉", tag = "人脉", desc = "老陈/梅姐初始好感 +25，激活老乡渠道加成" },
    { id = "frugal_master", name = "抠门账房", tag = "账房", desc = "进货运营成本 -12%，识破合同霸王条款" },
}

local FALLBACK_YEAR_HEADLINES = {
    [2008] = { headline = "奥运圣火点燃街头，老城实体铺租与房价尚处洼地。", opportunity = "实业铺租洼地 · 现金为王", pressure = "纯现钞交易 · 外贸缩招", archetype = "实业与草根电商前夜" },
    [2009] = { headline = "基建大潮落地，草根网店与快递小哥在城郊巷口穿梭。", opportunity = "内需回暖 · 首批网店红利", pressure = "就业竞争激增 · 渠道分散", archetype = "实业与草根电商前夜" },
    [2010] = { headline = "千团大战席卷高校街区，第一代触屏机悄悄改变消费。", opportunity = "团购地推拉新 · 门店起量", pressure = "低价补贴内卷 · 毛利承压", archetype = "实业与草根电商前夜" },
    [2011] = { headline = "微信语音引爆熟人社交，实业与电商迎来首次分岔。", opportunity = "快递电商起飞 · 社交早期红利", pressure = "实体租金抬头 · 物流磨合", archetype = "实业与草根电商前夜" },
    [2012] = { headline = "智能机全面普及，公众号与外卖 O2O 重塑南门一条街。", opportunity = "移动流量起势 · 线上点单", pressure = "平台抽佣初现 · 节奏加快", archetype = "移动互联网与双创热潮" },
    [2013] = { headline = "4G 牌照落地，大学城创业团队扎堆街角咖啡馆。", opportunity = "移动支付提效 · 轻创门槛低", pressure = "同质项目扎堆 · 获客变贵", archetype = "移动互联网与双创热潮" },
    [2014] = { headline = "打车外卖补贴大战打响，双创热潮与天使资金涌动。", opportunity = "资本高活跃 · 本地生活爆发", pressure = "烧钱换规模诱惑 · 节奏焦虑", archetype = "移动互联网与双创热潮" },
    [2015] = { headline = "大盘冲高翻绿，校门外小吃摊挂起收款码，咖啡馆人人攥着 BP。", opportunity = "扫码普及 · 激进天使轮窗口", pressure = "资本波动 · 对赌条款暗礁", archetype = "移动互联网与双创热潮" },
    [2016] = { headline = "直播元年到来，共享彩车停满街角，楼市热度飙升。", opportunity = "直播带货萌芽 · 消费升级", pressure = "房租急涨 · 概念退潮", archetype = "移动互联网与双创热潮" },
    [2017] = { headline = "竖屏短视频席卷屏幕，三十秒探店就能让小摊排起长队。", opportunity = "内容爆款杠杆 · 素人破圈", pressure = "纯概念融资收紧 · 现金吃紧", archetype = "移动互联网与双创热潮" },
    [2018] = { headline = "下沉电商起势，创投圈第一次集体喊出“资本过冬”。", opportunity = "短视频探店爆单 · 下沉复购", pressure = "融资收紧 · MCN 合同套路", archetype = "流量爆发与韧性洗牌" },
    [2019] = { headline = "直播带货成为现象级风口，线下商铺租金冲上高点。", opportunity = "私域直播变现 · 供应链整合", pressure = "线下房租高企 · 流量变贵", archetype = "流量爆发与韧性洗牌" },
    [2020] = { headline = "线下客流骤冷，社区团购与保供接龙成为街头生命线。", opportunity = "社区保供信任 · 私域高复购", pressure = "客流承压 · 供应链波动", archetype = "流量爆发与韧性洗牌" },
    [2021] = { headline = "行业深度洗牌，新能源与硬科技赛道接棒领跑。", opportunity = "抄底优质铺位 · 实体转型", pressure = "格局剧变 · 扩张风险高", archetype = "流量爆发与韧性洗牌" },
    [2022] = { headline = "降本增效成为关键词，轻资产现金流与熟客粘性弥足珍贵。", opportunity = "极简成本结构 · 稳健副业", pressure = "消费理性 · 外部不确定性", archetype = "流量爆发与韧性洗牌" },
    [2023] = { headline = "生成式 AI 浪潮爆发，一人公司（OPC）改写创业成本结构。", opportunity = "AI 高杠杆 · 超级个体起势", pressure = "资本极度理性 · 算力博弈", archetype = "AI 原生与超级个体" },
    [2024] = { headline = "AI Agent 工具普及，跨境轻出海与烟火消费并行生长。", opportunity = "直开 OPC 与出海 · 极速启动", pressure = "存量竞争 · 需真交付留存", archetype = "AI 原生与超级个体" },
}

local FALLBACK_OPENING_SUMMARIES = {
    era_cash_physical = {
        track_id = "era_cash_physical",
        badge_tone = "amber",
        opening_title = "2008 · 实业与草根电商",
        opening_desc = "老城西区首日开放：拿行情手抄本、现钞支摊，在老街铺面与早期网店之间落子。",
        first_step_hint = "起点：西北广场找老周拿 2008 行情手抄本",
    },
    era_mobile_boom = {
        track_id = "era_mobile_boom",
        badge_tone = "orange",
        opening_title = "2015 · 夜市烤冷面与极光 BP",
        opening_desc = "经典开局：南门借老周铁板车赚第一桶金，直面暴雨急单、极光咖啡馆 BP 与孵化楼 101。",
        first_step_hint = "起点：西北广场找老周借二手铁板推车",
    },
    era_traffic_resilience = {
        track_id = "era_traffic_resilience",
        badge_tone = "green",
        opening_title = "2020 · 云毕业与社区保供",
        opening_desc = "冷清南门找苏念补拍云毕业照，手机拉起社区保供接龙，在夜雨中稳价守住整条街。",
        first_step_hint = "起点：南门拱门找苏念，拉起首批社区保供群",
    },
    era_ai_opc = {
        track_id = "era_ai_opc",
        badge_tone = "blue",
        opening_title = "2024 · AI 超级个体与出海",
        opening_desc = "跳过摆摊，直奔极光咖啡馆与周子杰立项 OPC、打响算力谈判并签下跨境首单。",
        first_step_hint = "起点：极光咖啡馆找周子杰启动 AI 一人公司",
    },
}

local function resolveOpeningSummary(year)
    local y = math.max(YEAR_MIN, math.min(YEAR_MAX, math.floor(tonumber(year) or 2015)))
    local defaultTrack = (y <= 2011 and "era_cash_physical")
        or (y <= 2017 and "era_mobile_boom")
        or (y <= 2022 and "era_traffic_resilience")
        or "era_ai_opc"
    local fb = FALLBACK_OPENING_SUMMARIES[defaultTrack] or FALLBACK_OPENING_SUMMARIES.era_mobile_boom
    local out = {
        track_id = fb.track_id,
        badge_tone = fb.badge_tone,
        opening_title = fb.opening_title,
        opening_desc = fb.opening_desc,
        first_step_hint = fb.first_step_hint,
    }
    local okQm, qm = pcall(require, "core.QuestManager")
    if okQm and type(qm) == "table" and type(qm.GetTrackOpeningSummary) == "function" then
        local okS, sum = pcall(qm.GetTrackOpeningSummary, y)
        if okS and type(sum) == "table" then
            if type(sum.track_id) == "string" and sum.track_id ~= "" then
                out.track_id = sum.track_id
                local mFb = FALLBACK_OPENING_SUMMARIES[sum.track_id]
                if mFb then
                    out.badge_tone = mFb.badge_tone
                end
            end
            if type(sum.opening_title) == "string" and sum.opening_title ~= "" then
                out.opening_title = HUDTheme.CleanTagText(sum.opening_title)
            end
            if type(sum.opening_desc) == "string" and sum.opening_desc ~= "" then
                out.opening_desc = HUDTheme.SafeText(sum.opening_desc)
            end
            if type(sum.first_step_hint) == "string" and sum.first_step_hint ~= "" then
                out.first_step_hint = HUDTheme.SafeText(sum.first_step_hint)
            end
        end
    end
    return out
end

local function resolveYearPreview(year)
    local y = math.max(YEAR_MIN, math.min(YEAR_MAX, math.floor(tonumber(year) or LOCKED_MAIN_YEAR)))
    local fb = FALLBACK_YEAR_HEADLINES[y] or FALLBACK_YEAR_HEADLINES[2015]
    local out = {
        year = y,
        archetype_name = fb.archetype,
        headline = fb.headline,
        opportunity_tag = fb.opportunity,
        pressure_tag = fb.pressure,
    }
    if type(Era2015Data) == "table" and type(Era2015Data.getYearProfile) == "function" then
        local okP, prof = pcall(Era2015Data.getYearProfile, y)
        if okP and type(prof) == "table" then
            if type(prof.archetype_name) == "string" and prof.archetype_name ~= "" then
                out.archetype_name = prof.archetype_name
            end
            if type(prof.headline) == "string" and prof.headline ~= "" then
                out.headline = prof.headline
            end
            if type(prof.opportunity_tag) == "string" and prof.opportunity_tag ~= "" then
                out.opportunity_tag = prof.opportunity_tag
            end
            if type(prof.pressure_tag) == "string" and prof.pressure_tag ~= "" then
                out.pressure_tag = prof.pressure_tag
            end
        end
    end
    return out
end

local function resolveOriginCatalog()
    local bgs = FALLBACK_BACKGROUNDS
    local cities = FALLBACK_CITIES
    local traits = FALLBACK_TRAITS
    local okLife, LifeService = pcall(require, "core.LifeDimensionService")
    if okLife and type(LifeService) == "table" and type(LifeService.GetOriginOptions) == "function" then
        local okOpt, opt = pcall(LifeService.GetOriginOptions)
        if okOpt and type(opt) == "table" then
            if type(opt.backgrounds) == "table" and #opt.backgrounds >= 4 then
                local normalized = {}
                local tones = { student_loan = "blue", family_shop = "amber", tech_geek = "purple", drifter = "orange" }
                for _, b in ipairs(opt.backgrounds) do
                    if type(b) == "table" and type(b.id) == "string" and b.id ~= "balanced" then
                        table.insert(normalized, {
                            id = b.id,
                            name = b.name or b.title or b.id,
                            tag = HUDTheme.CleanTagText(b.badge or b.tag or b.name or "出身"),
                            tagTone = b.tagTone or tones[b.id] or "amber",
                            pros = b.pros or b.bonus_text or b.tagline or b.desc or "",
                            cons = b.cons or b.penalty_text or "",
                        })
                    end
                end
                if #normalized >= 4 then bgs = normalized end
            end
            if type(opt.cities) == "table" and #opt.cities >= 3 then
                local normC = {}
                local shortMap = { tier1 = "一线", tier2 = "新一线", county = "县城" }
                for _, c in ipairs(opt.cities) do
                    if type(c) == "table" and type(c.id) == "string" then
                        table.insert(normC, {
                            id = c.id,
                            name = c.name or c.id,
                            short = c.short or c.short_name or shortMap[c.id] or c.name or c.id,
                            desc = c.tagline or c.desc or c.summary or "",
                        })
                    end
                end
                if #normC >= 3 then cities = normC end
            end
            if type(opt.traits) == "table" and #opt.traits >= 4 then
                local normT = {}
                for _, t in ipairs(opt.traits) do
                    if type(t) == "table" and type(t.id) == "string" then
                        table.insert(normT, {
                            id = t.id,
                            name = t.name or t.title or t.id,
                            tag = HUDTheme.CleanTagText(t.badge or t.tag or "特质"),
                            desc = t.tagline or t.desc or t.summary or "",
                        })
                    end
                end
                if #normT >= 4 then traits = normT end
            end
        end
    end
    return bgs, cities, traits
end

---@param opts? QuickStartOptions
---@return QuickStartOverlay
function QuickStartOverlay.New(opts)
    local self = setmetatable({}, QuickStartOverlay)
    self:Init(opts)
    return self
end

---@param opts? QuickStartOptions
function QuickStartOverlay:Init(opts)
    local cfg = opts or {}
    self.inputBridge_ = cfg.inputBridge
    self.regrets_ = (type(cfg.regrets) == "table" and #cfg.regrets > 0) and cfg.regrets or DEFAULT_REGRETS
    local firstRegret = self.regrets_[1]
    self.selectedRegretId_ = firstRegret and firstRegret.id or "REGRET_01"
    self.selectedStartYear_ = 2015
    self.selectedBackgroundId_ = "balanced"
    self.selectedCityTier_ = "tier2"
    self.selectedTraits_ = {}
    self.customExpanded_ = false
    self.hasSave_ = (cfg.hasSave == true)
    self.onStartNew_ = cfg.onStartNew
    self.onConfirmStartNew_ = cfg.onConfirmStartNew
    self.onContinue_ = cfg.onContinue
    self.onOpenMetaGallery_ = cfg.onOpenMetaGallery
    self.onStartDaily_ = cfg.onStartDaily
    self.onToggleNgPlus_ = cfg.onToggleNgPlus
    self.dailySeed_ = cfg.dailySeed
    self.ngPlusEnabled_ = (cfg.ngPlusEnabled == true)
    self.isOpen_ = false

    -- 1. 左侧无框电影海报主标题区（告别撞压 3D 红砖拱门的厚重黑盒，直接浮于晚霞暗角）
    local vigTok = HUDTheme.GetEraVignetteToken(LOCKED_MAIN_YEAR)
    self.vignette_ = VectorIcons.FilmVignette({
        edgeAlpha = vigTok.edgeAlpha,
        edgeColor = vigTok.edgeColor,
        tintColor = vigTok.tintColor,
        topBand = 128,
        bottomBand = 92,
        accentColor = COLORS.warmOrange,
    })

    self.heroEraTagLabel_ = HUDTheme.Text({
        text = "IF BACK THEN  ·  2015 — 2035",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
        letterSpacing = 2.0,
        textShadow = { offsetX = 0, offsetY = 1, blur = 6, color = { 0, 0, 0, 220 } },
        pointerEvents = "none",
    })
    self.heroSubtitleLabel_ = HUDTheme.Text({
        text = "毕业那晚的风吹过南门，重来一次你想选哪条路？",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        textShadow = { offsetX = 0, offsetY = 2, blur = 8, color = { 0, 0, 0, 235 } },
        pointerEvents = "none",
    })

    local heroTitleBlock = UI.Panel({
        id = "heroPosterTitle",
        position = "absolute",
        left = 26,
        top = 18,
        paddingLeft = 12,
        paddingVertical = 4,
        gap = 4,
        backgroundColor = COLORS.transparent,
        borderLeftWidth = 3,
        borderLeftColor = COLORS.warmOrange,
        pointerEvents = "none",
        children = {
            self.heroEraTagLabel_,
            HUDTheme.Text({
                text = "如果当年",
                fontSize = FONT_SIZE.HERO,
                fontWeight = "bold",
                fontColor = COLORS.text,
                letterSpacing = 6.0,
                textShadow = { offsetX = 0, offsetY = 3, blur = 14, color = { 0, 0, 0, 235 } },
                pointerEvents = "none",
            }),
            self.heroSubtitleLabel_,
        },
    })

    -- 左下角极简场景坐标与轻量操控胶囊（告别丑陋开发期按键说明大黑盒）
    self.plazaTitleLabel_ = HUDTheme.Text({
        text = "2015 · 大学南门毕业广场",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        pointerEvents = "none",
    })
    local plazaWatermark = HUDTheme.GlassPanel({
        id = "plazaTitleBadge",
        position = "absolute",
        left = 24,
        bottom = 18,
        paddingHorizontal = 12,
        paddingVertical = 7,
        gap = 3,
        borderRadius = 11,
        backgroundColor = { 18, 15, 13, 178 },
        borderColor = COLORS.glassBorder,
        pointerEvents = "none",
        children = {
            UI.Panel({
                flexDirection = "row",
                alignItems = "center",
                gap = 6,
                pointerEvents = "none",
                children = {
                    VectorIcons.Icon("travel", { size = 12, color = COLORS.warmOrange }),
                    self.plazaTitleLabel_,
                },
            }),
            HUDTheme.Text({
                id = "plazaTouchGuide",
                text = "WASD / 左摇杆移动 · 右键 / 右屏转视角 · E 交互",
                fontSize = FONT_SIZE.TINY,
                fontColor = COLORS.textSecondary,
                pointerEvents = "none",
            }),
        },
    })

    -- 2. 右侧「时代车票 × 胶片档案」主建档卡
    self.topEraBadgeLabel_ = HUDTheme.Text({
        text = "2015.06",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        letterSpacing = 1.0,
        pointerEvents = "none",
    })
    self.yearValueLabel_ = HUDTheme.Text({
        id = "quickstart_year_label",
        text = "2015 届",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        letterSpacing = 1.0,
        pointerEvents = "none",
    })
    self.yearQuickRow_ = UI.Panel({
        width = "100%",
        flexDirection = "row",
        gap = 5,
    })
    self.eraPreviewBox_ = UI.Panel({
        id = "quickstart_era_preview",
        width = "100%",
        gap = 6,
    })

    -- 折叠式「自定义出身 / 城市 / 特质」摘要条 + 抽屉体
    self.customSummaryLabel_ = HUDTheme.Text({
        text = "标准毕业生 · 新一线 · 0/2 底牌特质",
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.textSecondary,
        flexGrow = 1,
        flexShrink = 1,
        pointerEvents = "none",
    })
    self.customExpandIcon_ = VectorIcons.Icon("chevron_down", { size = 14, color = COLORS.warmAmber })
    self.bgListBox_ = UI.Panel({ width = "100%", gap = 5 })
    self.cityRow_ = UI.Panel({ width = "100%", flexDirection = "row", gap = 5 })
    self.cityHintLabel_ = HUDTheme.MultilineLabel({
        text = "",
        fontSize = FONT_SIZE.TINY,
        fontColor = COLORS.textSecondary,
        width = "100%",
        pointerEvents = "none",
    })
    self.traitHeaderLabel_ = HUDTheme.Text({
        text = "毕业底牌特质（可选 0–2 项 · 已选 0/2）",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.eraPurple,
        pointerEvents = "none",
    })
    self.traitListBox_ = UI.Panel({ width = "100%", gap = 5 })

    self.customDrawerBody_ = UI.Panel({
        id = "quickstart_custom_drawer",
        width = "100%",
        gap = 8,
        paddingTop = 6,
        visible = false,
        children = {
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    HUDTheme.Text({
                        text = "出身处境（4 选 1 双刃剑，再点可切回标准毕业生）",
                        fontSize = FONT_SIZE.TINY,
                        fontWeight = "bold",
                        fontColor = COLORS.techBlue,
                        pointerEvents = "none",
                    }),
                    self.bgListBox_,
                },
            }),
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    HUDTheme.Text({
                        text = "起步城市能级（3 选 1）",
                        fontSize = FONT_SIZE.TINY,
                        fontWeight = "bold",
                        fontColor = COLORS.success,
                        pointerEvents = "none",
                    }),
                    self.cityRow_,
                    self.cityHintLabel_,
                },
            }),
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    self.traitHeaderLabel_,
                    self.traitListBox_,
                },
            }),
        },
    })

    local customToggleBtn = UI.Panel({
        id = "quickstart_btn_toggle_custom",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 11,
        paddingVertical = 7,
        borderRadius = 9,
        backgroundColor = COLORS.glassCard,
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        gap = 7,
        pointerEvents = "auto",
        onClick = function()
            self.customExpanded_ = not self.customExpanded_
            self.customDrawerBody_:SetVisible(self.customExpanded_)
            self.customExpandIcon_:SetName(self.customExpanded_ and "chevron_up" or "chevron_down")
        end,
        children = {
            HUDTheme.TagBadge("人生底牌", "amber"),
            self.customSummaryLabel_,
            self.customExpandIcon_,
        },
    })

    self.regretListBox_ = UI.Panel({ width = "100%", gap = 5 })

    -- 2015 单轴主线信息已合并至顶头票据栏（保留 self.yearValueLabel_ 作为 2015 届主标识）

    -- 底部主/辅行动按钮（100% 保留原有 ID 与 >=44pt 热区）
    self.startBtnLabel_ = HUDTheme.Text({
        text = "回到 2015 毕业那晚",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.textDark,
        letterSpacing = 1.0,
        pointerEvents = "none",
    })
    local startBtn = UI.Panel({
        id = "quickstart_btn_start",
        width = "100%",
        minHeight = 46,
        paddingHorizontal = 14,
        paddingVertical = 9,
        borderRadius = 11,
        backgroundGradient = HUDTheme.GRADIENTS.WARM_CTA,
        borderColor = { 255, 232, 182, 200 },
        borderWidth = 1,
        boxShadow = HUDTheme.SHADOW.BUTTON,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = function()
            local chosen = self.selectedRegretId_
            local originCfg = self:GetOriginConfig()
            local proceed = function()
                self:Hide()
                if type(self.onStartNew_) == "function" then
                    self.onStartNew_(chosen, originCfg)
                end
            end
            if self.hasSave_ and type(self.onConfirmStartNew_) == "function" then
                self.onConfirmStartNew_(chosen, proceed, originCfg)
            else
                proceed()
            end
        end,
        children = { self.startBtnLabel_ },
    })

    self.continueSubLabel_ = HUDTheme.Text({
        text = HUDTheme.SafeText(cfg.saveSummary or "读取上次 3D 街区进度"),
        fontSize = FONT_SIZE.TINY,
        fontColor = COLORS.textSecondary,
        pointerEvents = "none",
    })
    self.continueBtn_ = UI.Panel({
        id = "quickstart_btn_continue",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 12,
        paddingVertical = 5,
        gap = 1,
        borderRadius = 10,
        backgroundColor = { 28, 36, 44, 228 },
        borderColor = { COLORS.techBlue[1], COLORS.techBlue[2], COLORS.techBlue[3], 150 },
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = cfg.hasSave == true,
        pointerEvents = "auto",
        onClick = function()
            self:Hide()
            if type(self.onContinue_) == "function" then
                self.onContinue_()
            end
        end,
        children = {
            HUDTheme.Text({
                text = "继续 3D 人生",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.techBlue,
                pointerEvents = "none",
            }),
            self.continueSubLabel_,
        },
    })

    local dailyTitle = (type(cfg.dailySeed) == "table" and type(cfg.dailySeed.title) == "string")
        and ("每日 · " .. HUDTheme.SafeText(cfg.dailySeed.title))
        or "每日挑战"
    self.dailyBtnLabel_ = HUDTheme.Text({
        text = dailyTitle,
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        pointerEvents = "none",
    })
    self.dailyBtn_ = UI.Panel({
        id = "quickstart_btn_daily",
        flexGrow = 1,
        flexShrink = 1,
        minHeight = 44,
        paddingHorizontal = 8,
        paddingVertical = 6,
        borderRadius = 10,
        backgroundColor = { 42, 32, 18, 224 },
        borderColor = { COLORS.warmAmber[1], COLORS.warmAmber[2], COLORS.warmAmber[3], 140 },
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = type(cfg.dailySeed) == "table",
        pointerEvents = "auto",
        onClick = function()
            if type(self.onStartDaily_) == "function" and type(self.dailySeed_) == "table" then
                local originCfg = self:GetOriginConfig()
                local proceed = function()
                    self:Hide()
                    self.onStartDaily_(self.dailySeed_, originCfg)
                end
                if self.hasSave_ and type(self.onConfirmStartNew_) == "function" then
                    self.onConfirmStartNew_(self.selectedRegretId_, proceed, originCfg)
                else
                    proceed()
                end
            end
        end,
        children = { self.dailyBtnLabel_ },
    })

    self.ngPlusBtnLabel_ = HUDTheme.Text({
        text = self.ngPlusEnabled_ and "已开启 · 二周目先知视角" or "开启二周目 · 先知视角",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = self.ngPlusEnabled_ and COLORS.success or COLORS.textSecondary,
        pointerEvents = "none",
    })
    self.ngPlusBtn_ = UI.Panel({
        id = "quickstart_btn_ngplus",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 10,
        paddingVertical = 6,
        borderRadius = 10,
        backgroundColor = self.ngPlusEnabled_ and { 22, 50, 40, 226 } or COLORS.glassCard,
        borderColor = self.ngPlusEnabled_ and COLORS.success or COLORS.glassBorder,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = cfg.canNgPlus == true,
        pointerEvents = "auto",
        onClick = function()
            self.ngPlusEnabled_ = not self.ngPlusEnabled_
            self.ngPlusBtnLabel_:SetText(self.ngPlusEnabled_ and "已开启 · 二周目先知视角" or "开启二周目 · 先知视角")
            self.ngPlusBtnLabel_.props.fontColor = self.ngPlusEnabled_ and COLORS.success or COLORS.textSecondary
            self.ngPlusBtn_.props.backgroundColor = self.ngPlusEnabled_ and { 22, 50, 40, 226 } or COLORS.glassCard
            self.ngPlusBtn_.props.borderColor = self.ngPlusEnabled_ and COLORS.success or COLORS.glassBorder
            if type(self.onToggleNgPlus_) == "function" then
                self.onToggleNgPlus_(self.ngPlusEnabled_)
            end
        end,
        children = { self.ngPlusBtnLabel_ },
    })

    local metaBtn = UI.Panel({
        id = "quickstart_btn_meta",
        flexGrow = 1,
        flexShrink = 1,
        minHeight = 44,
        paddingHorizontal = 8,
        paddingVertical = 6,
        borderRadius = 10,
        backgroundColor = { 34, 28, 44, 226 },
        borderColor = { COLORS.eraPurple[1], COLORS.eraPurple[2], COLORS.eraPurple[3], 136 },
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = function()
            if type(self.onOpenMetaGallery_) == "function" then
                self.onOpenMetaGallery_()
            end
        end,
        children = {
            HUDTheme.Text({
                text = "记忆殿堂",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.eraPurple,
                pointerEvents = "none",
            }),
        },
    })

    self.metaSummaryLabel_ = HUDTheme.Text({
        id = "quickstart_meta_summary",
        text = HUDTheme.SafeText(cfg.metaSummary or ""),
        fontSize = FONT_SIZE.TINY,
        fontWeight = "bold",
        fontColor = COLORS.textMuted,
        visible = (type(cfg.metaSummary) == "string" and cfg.metaSummary ~= ""),
        pointerEvents = "none",
    })

    local configScrollBody = UI.Panel({
        width = "100%",
        gap = 5,
        paddingRight = 4,
        paddingBottom = 14,
        children = {
            -- 1. 2015 毕业单主轴电影明信片与开篇（合并原冗余双顶栏，为首屏第 1 张心愿卡腾出充裕空间）
            self.eraPreviewBox_,

            -- 2. 当年遗憾心愿（5 选 1，核心情感锚点首屏完整露脸！）
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    HUDTheme.Text({
                        text = "刻录当年心愿（将在南门纪念碑见证）",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.warmAmber,
                        pointerEvents = "none",
                    }),
                    self.regretListBox_,
                },
            }),

            -- 3. 折叠式「自定义出身 · 城市 · 底牌」
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    customToggleBtn,
                    self.customDrawerBody_,
                },
            }),
        },
    })

    local dlcTeaserBadge = UI.Panel({
        id = "quickstart_dlc_badge",
        width = "100%",
        paddingHorizontal = 10,
        paddingVertical = 4,
        borderRadius = 8,
        backgroundColor = { 18, 28, 38, 198 },
        borderColor = { COLORS.techBlue[1], COLORS.techBlue[2], COLORS.techBlue[3], 92 },
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "center",
        gap = 6,
        pointerEvents = "none",
        children = {
            VectorIcons.Icon("sparkle", { size = 12, color = COLORS.techBlue }),
            HUDTheme.Text({
                text = "2024 AI 浪潮篇 · DLC 敬请期待",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.techBlue,
            }),
        },
    })

    -- 右侧温暖暗房派遣车票卡（宽 436px，高 96%，精炼布局让第 1 张心愿卡完整可见）
    self.card_ = HUDTheme.GlassPanel({
        id = "quickStartCard",
        width = 436,
        maxWidth = "94%",
        height = "96%",
        maxHeight = "96%",
        paddingHorizontal = 14,
        paddingVertical = 9,
        gap = 5,
        borderRadius = 15,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = { 242, 169, 73, 108 },
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            -- 票据式一体化顶头（含 2015 届单轴主线标识与 2015.06 — 2035.06）
            UI.Panel({
                width = "100%",
                gap = 3,
                paddingBottom = 2,
                pointerEvents = "none",
                children = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        pointerEvents = "none",
                        children = {
                            UI.Panel({
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    VectorIcons.Icon("sparkle", { size = 13, color = COLORS.warmOrange }),
                                    self.yearValueLabel_,
                                    HUDTheme.Text({
                                        text = "· 毕业启程票根",
                                        fontSize = FONT_SIZE.SUBTITLE,
                                        fontWeight = "bold",
                                        fontColor = COLORS.text,
                                    }),
                                },
                            }),
                            UI.Panel({
                                paddingHorizontal = 7,
                                paddingVertical = 2,
                                borderRadius = 5,
                                backgroundColor = COLORS.warmOrangeSoft,
                                borderColor = { COLORS.warmOrange[1], COLORS.warmOrange[2], COLORS.warmOrange[3], 135 },
                                borderWidth = 1,
                                children = { self.topEraBadgeLabel_ },
                            }),
                        },
                    }),
                    self.metaSummaryLabel_,
                    RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.glassBorderStrong }),
                },
            }),

            -- 中部可滚动建档区
            UI.ScrollView({
                id = "quickstart_scroll",
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                scrollY = true,
                showScrollbar = true,
                children = { configScrollBody },
            }),

            -- 底部固定行动区
            UI.Panel({
                width = "100%",
                gap = 4,
                paddingTop = 4,
                borderTopWidth = 1,
                borderTopColor = COLORS.glassBorder,
                children = {
                    startBtn,
                    self.continueBtn_,
                    self.ngPlusBtn_,
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        gap = 6,
                        children = { self.dailyBtn_, metaBtn },
                    }),
                    dlcTeaserBadge,
                },
            }),
        },
    })

    local layoutBox = UI.Panel({
        width = "100%",
        height = "100%",
        flexDirection = "row",
        justifyContent = "flex-end",
        alignItems = "center",
        paddingRight = 18,
        paddingVertical = 10,
        pointerEvents = "box-none",
        children = { self.vignette_, heroTitleBlock, plazaWatermark, self.card_ },
    })

    self.root_ = UI.SafeAreaView({
        id = "quickStartOverlay",
        edges = "all",
        nativeMenuInset = true,
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        visible = false,
        pointerEvents = "box-none",
        children = { layoutBox },
    })

    self:RebuildAllSections_()
end

function QuickStartOverlay:UpdateCustomSummary_()
    local bgs, cities = resolveOriginCatalog()
    local bgName = "标准毕业生"
    for _, b in ipairs(bgs) do
        if b.id == self.selectedBackgroundId_ then
            bgName = tostring(b.name)
            break
        end
    end
    local cityShort = "新一线"
    for _, c in ipairs(cities) do
        if c.id == self.selectedCityTier_ then
            cityShort = tostring(c.short or c.name)
            break
        end
    end
    self.customSummaryLabel_:SetText(string.format("%s · %s · %d/2 特质", bgName, cityShort, #self.selectedTraits_))
end

---@param year integer
function QuickStartOverlay:SetStartYear_(year)
    local y = math.max(YEAR_MIN, math.min(YEAR_MAX, math.floor(tonumber(year) or 2015)))
    self.selectedStartYear_ = y
    self:RebuildYearSection_()
end

function QuickStartOverlay:RebuildYearSection_()
    local y = self.selectedStartYear_ or LOCKED_MAIN_YEAR
    local pal = HUDTheme.GetEraPalette(y)
    local preview = resolveYearPreview(y)
    local opening = resolveOpeningSummary(y)

    self.vignette_.props.accentColor = pal.accent
    self.card_.props.borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 122 }
    self.heroEraTagLabel_:SetText(string.format("IF BACK THEN  ·  %d — 2035", y))
    self.heroEraTagLabel_.props.fontColor = pal.accent
    self.topEraBadgeLabel_:SetText(string.format("%d.06", y))
    self.topEraBadgeLabel_.props.fontColor = pal.accent
    self.yearValueLabel_:SetText(string.format("%d 届", y))
    self.startBtnLabel_:SetText(string.format("回到 %d 毕业那晚", y))
    self.plazaTitleLabel_:SetText(string.format("%d · 大学南门毕业广场", y))

    self.eraPreviewBox_:ClearChildren()

    -- 时代电影意境明信片（紧凑 74px+ 自适应不压字，让首张心愿卡底部留白从容舒展！）
    local postcard = PortraitCatalog.CreateEraPostcard(y, {
        id = "quickstart_era_postcard",
        minHeight = 74,
        paddingVertical = 6,
        gap = 4,
        borderRadius = 10,
        overlayChildren = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 6,
                pointerEvents = "none",
                children = {
                    HUDTheme.TagBadge(preview.archetype_name, "amber"),
                    HUDTheme.Text({
                        text = pal.label,
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                    }),
                },
            }),
            HUDTheme.MultilineLabel({
                id = "quickstart_era_headline",
                text = HUDTheme.SafeWrapText(preview.headline),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.text,
                width = "100%",
                lineHeight = 1.28,
                pointerEvents = "none",
            }),
        },
    })
    self.eraPreviewBox_:AddChild(postcard)

    -- 清晰分行的红利/阻力 + 第 1 章开篇提示（紧凑排布确保首张心愿卡完整露脸）
    self.eraPreviewBox_:AddChild(UI.Panel({
        id = "quickstart_era_opening",
        width = "100%",
        paddingHorizontal = 10,
        paddingVertical = 5,
        gap = 3,
        borderRadius = 9,
        backgroundColor = COLORS.glassCard,
        borderColor = COLORS.glassBorder,
        borderLeftWidth = 3,
        borderLeftColor = pal.accent,
        pointerEvents = "none",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 6,
                pointerEvents = "none",
                children = {
                    HUDTheme.TagBadge("开篇", opening.badge_tone),
                    HUDTheme.Text({
                        id = "quickstart_era_opening_title",
                        text = HUDTheme.SafeText(opening.opening_title),
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                },
            }),
            HUDTheme.MultilineLabel({
                id = "quickstart_era_opening_desc",
                text = HUDTheme.SafeText(opening.opening_desc),
                fontSize = FONT_SIZE.TINY,
                fontColor = COLORS.textSecondary,
                width = "100%",
                lineHeight = 1.24,
            }),
            UI.Panel({
                width = "100%",
                gap = 1,
                paddingTop = 2,
                borderTopWidth = 1,
                borderTopColor = COLORS.glassBorder,
                children = {
                    HUDTheme.MultilineLabel({
                        text = "红利 · " .. HUDTheme.SafeText(preview.opportunity_tag),
                        fontSize = FONT_SIZE.TINY,
                        fontColor = COLORS.textCash,
                        width = "100%",
                        lineHeight = 1.2,
                    }),
                    HUDTheme.MultilineLabel({
                        text = "阻力 · " .. HUDTheme.SafeText(preview.pressure_tag),
                        fontSize = FONT_SIZE.TINY,
                        fontColor = COLORS.warmAmber,
                        width = "100%",
                        lineHeight = 1.2,
                    }),
                },
            }),
        },
    }))
end

function QuickStartOverlay:RebuildBackgroundSection_()
    local bgs = resolveOriginCatalog()
    self.bgListBox_:ClearChildren()
    for _, bg in ipairs(bgs) do
        local isSel = (self.selectedBackgroundId_ == bg.id)
        local subStr = HUDTheme.SafeText(bg.pros or "")
        if type(bg.cons) == "string" and bg.cons ~= "" then
            subStr = subStr .. "  /  代价 · " .. HUDTheme.SafeText(bg.cons)
        end
        self.bgListBox_:AddChild(HUDTheme.CardButton({
            id = "quickstart_bg_" .. tostring(bg.id),
            tag = isSel and "已选" or tostring(bg.tag or "出身"),
            tagTone = isSel and "blue" or (bg.tagTone or "muted"),
            title = tostring(bg.name),
            subtitle = subStr,
            selected = isSel,
            accent = "blue",
            onClick = function()
                if self.selectedBackgroundId_ == bg.id then
                    self.selectedBackgroundId_ = "balanced"
                else
                    self.selectedBackgroundId_ = bg.id
                end
                self:RebuildBackgroundSection_()
                self:UpdateCustomSummary_()
            end,
        }))
    end
end

function QuickStartOverlay:RebuildCitySection_()
    local _, cities = resolveOriginCatalog()
    self.cityRow_:ClearChildren()
    local activeDesc = ""
    for _, c in ipairs(cities) do
        local isSel = (self.selectedCityTier_ == c.id)
        if isSel then
            activeDesc = tostring(c.name) .. " · " .. tostring(c.desc or "")
        end
        self.cityRow_:AddChild(UI.Panel({
            id = "quickstart_city_" .. tostring(c.id),
            flexGrow = 1,
            flexShrink = 1,
            minHeight = 44,
            paddingHorizontal = 6,
            paddingVertical = 6,
            borderRadius = 8,
            backgroundColor = isSel and { 22, 52, 42, 234 } or COLORS.glassCard,
            borderColor = isSel and COLORS.success or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "auto",
            onClick = function()
                self.selectedCityTier_ = c.id
                self:RebuildCitySection_()
                self:UpdateCustomSummary_()
            end,
            children = {
                HUDTheme.Text({
                    text = tostring(c.short or c.name),
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = isSel and COLORS.textCash or COLORS.textSecondary,
                    pointerEvents = "none",
                }),
            },
        }))
    end
    self.cityHintLabel_:SetText(HUDTheme.SafeText(activeDesc))
end

---@param traitId string
---@return boolean
function QuickStartOverlay:HasTraitSelected_(traitId)
    for _, tid in ipairs(self.selectedTraits_) do
        if tid == traitId then
            return true
        end
    end
    return false
end

---@param traitId string
function QuickStartOverlay:ToggleTrait_(traitId)
    for i, tid in ipairs(self.selectedTraits_) do
        if tid == traitId then
            table.remove(self.selectedTraits_, i)
            self:RebuildTraitSection_()
            self:UpdateCustomSummary_()
            return
        end
    end
    if #self.selectedTraits_ >= 2 then
        table.remove(self.selectedTraits_, 1)
    end
    table.insert(self.selectedTraits_, traitId)
    self:RebuildTraitSection_()
    self:UpdateCustomSummary_()
end

function QuickStartOverlay:RebuildTraitSection_()
    local _, _, traits = resolveOriginCatalog()
    self.traitHeaderLabel_:SetText(string.format("毕业底牌特质（可选 0–2 项 · 已选 %d/2）", #self.selectedTraits_))
    self.traitListBox_:ClearChildren()
    for _, tr in ipairs(traits) do
        local isSel = self:HasTraitSelected_(tr.id)
        self.traitListBox_:AddChild(HUDTheme.CardButton({
            id = "quickstart_trait_" .. tostring(tr.id),
            tag = isSel and "已选" or tostring(tr.tag or "特质"),
            tagTone = isSel and "purple" or "muted",
            title = tostring(tr.name),
            subtitle = HUDTheme.SafeText(tr.desc or ""),
            selected = isSel,
            accent = "purple",
            onClick = function()
                self:ToggleTrait_(tr.id)
            end,
        }))
    end
end

function QuickStartOverlay:RebuildRegretList_()
    self.regretListBox_:ClearChildren()
    for i, item in ipairs(self.regrets_) do
        local isSel = (item.id == self.selectedRegretId_)
        self.regretListBox_:AddChild(HUDTheme.CardButton({
            id = "regret_opt_" .. tostring(i),
            tag = isSel and "已刻录" or string.format("0%d", i),
            tagTone = isSel and "orange" or "muted",
            title = item.title,
            subtitle = item.hint,
            selected = isSel,
            accent = "orange",
            onClick = function()
                self.selectedRegretId_ = item.id
                self:RebuildRegretList_()
            end,
        }))
    end
end

function QuickStartOverlay:RebuildAllSections_()
    self:RebuildYearSection_()
    self:RebuildBackgroundSection_()
    self:RebuildCitySection_()
    self:RebuildTraitSection_()
    self:RebuildRegretList_()
    self:UpdateCustomSummary_()
end

---@return QuickStartOriginConfig
function QuickStartOverlay:GetOriginConfig()
    local traitsCopy = {}
    for _, tid in ipairs(self.selectedTraits_) do
        table.insert(traitsCopy, tid)
    end
    return {
        start_year = self.selectedStartYear_,
        background_id = self.selectedBackgroundId_,
        city_tier = self.selectedCityTier_,
        traits = traitsCopy,
    }
end

---@param cfg? { start_year?: integer, background_id?: string, city_tier?: string, traits?: string[] }
function QuickStartOverlay:SetOriginSelection(cfg)
    if type(cfg) ~= "table" then
        return
    end
    if type(cfg.start_year) == "number" then
        self.selectedStartYear_ = math.max(YEAR_MIN, math.min(YEAR_MAX, math.floor(cfg.start_year)))
    end
    if type(cfg.background_id) == "string" and cfg.background_id ~= "" then
        self.selectedBackgroundId_ = cfg.background_id
    end
    if type(cfg.city_tier) == "string" and cfg.city_tier ~= "" then
        self.selectedCityTier_ = cfg.city_tier
    end
    if type(cfg.traits) == "table" then
        self.selectedTraits_ = {}
        for i = 1, math.min(2, #cfg.traits) do
            if type(cfg.traits[i]) == "string" and cfg.traits[i] ~= "" then
                table.insert(self.selectedTraits_, cfg.traits[i])
            end
        end
    end
    self:RebuildAllSections_()
end

---@return SafeAreaView
function QuickStartOverlay:GetWidget()
    return self.root_
end

---@return boolean
function QuickStartOverlay:IsOpen()
    return self.isOpen_
end

---@param regrets QuickStartRegretOption[]|nil
---@param hasSave? boolean
---@param saveSummary? string
---@param metaSummary? string
---@param extra? { dailySeed?: table|nil, canNgPlus?: boolean, ngPlusEnabled?: boolean }
function QuickStartOverlay:Show(regrets, hasSave, saveSummary, metaSummary, extra)
    if type(regrets) == "table" and #regrets > 0 then
        self.regrets_ = regrets
        local found = false
        for _, r in ipairs(self.regrets_) do
            if r.id == self.selectedRegretId_ then
                found = true
                break
            end
        end
        if not found then
            self.selectedRegretId_ = self.regrets_[1].id
        end
    end
    self:RebuildAllSections_()

    if hasSave ~= nil then
        self.hasSave_ = (hasSave == true)
        self.continueBtn_:SetVisible(self.hasSave_)
    end
    if type(saveSummary) == "string" and saveSummary ~= "" then
        self.continueSubLabel_:SetText(HUDTheme.SafeText(saveSummary))
    end
    if type(metaSummary) == "string" then
        self.metaSummaryLabel_:SetText(HUDTheme.SafeText(metaSummary))
        self.metaSummaryLabel_:SetVisible(metaSummary ~= "")
    end
    if type(extra) == "table" then
        if extra.dailySeed ~= nil then
            self.dailySeed_ = extra.dailySeed
            self.dailyBtnLabel_:SetText("每日 · " .. HUDTheme.SafeText(extra.dailySeed.title or "今日限定"))
            self.dailyBtn_:SetVisible(true)
        end
        if extra.canNgPlus ~= nil then
            self.ngPlusBtn_:SetVisible(extra.canNgPlus == true)
        end
        if extra.ngPlusEnabled ~= nil then
            self.ngPlusEnabled_ = (extra.ngPlusEnabled == true)
            self.ngPlusBtnLabel_:SetText(self.ngPlusEnabled_ and "已开启 · 二周目先知视角" or "开启二周目 · 先知视角")
        end
    end

    self.isOpen_ = true
    self.root_:SetVisible(true)
    MotionKit.EnterModal(self.card_, { offsetY = 14, duration = 0.28 })
    ModalStack.GetDefault():Push("quick_start", {
        hideHud = true,
        hideOverlay = false,
        lockInput = true,
        allowEsc = false,
    })
    if self.inputBridge_ then
        if type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock("quick_start")
        else
            self.inputBridge_:SetModalOpen(true)
        end
    end
end

function QuickStartOverlay:Hide()
    self.isOpen_ = false
    self.root_:SetVisible(false)
    ModalStack.GetDefault():Pop("quick_start")
    if self.inputBridge_ then
        if type(self.inputBridge_.ReleaseModalLock) == "function" then
            self.inputBridge_:ReleaseModalLock("quick_start")
        else
            self.inputBridge_:SetModalOpen(false)
        end
    end
end

return QuickStartOverlay
