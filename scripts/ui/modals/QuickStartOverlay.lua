-- ============================================================================
-- QuickStartOverlay.lua
-- 3D 大学南门实景多元化开局建档浮层（绝非纯黑卡片墙！）
-- 左侧 ~62% 画面完全透出 3D 大学南门毕业广场、红砖拱门与实时走动人群；
-- 右侧悬浮半透明毛玻璃建档卡片：
--   - 2008–2024 毕业年份微调与快捷时代选择 + 实时时代基底/红利/阻力预览（默认 2015 兼容旧测试）
--   - 双刃剑出身处境 4 选 1（student_loan / family_shop / tech_geek / drifter）
--   - 城市能级 3 选 1（tier1 / tier2 / county）
--   - 毕业底牌特质（最多选 2 个：negotiator / night_owl / hometown_net / frugal_master）
--   - 当年遗憾心愿 5 选 1（全部置于 ScrollView 内，按钮热区 >= 44pt）
--   - 100% 兼容 quickstart_btn_start / continue / meta / daily / ngplus 及所有旧 bot
-- 铁律：打开必调 InputBridge:SetModalOpen(true)，关闭恢复 false！
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

local YEAR_MIN = 2008
local YEAR_MAX = 2024
local QUICK_YEARS = { 2008, 2015, 2020, 2024 }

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
---@field topEraBadgeLabel_ Label
---@field plazaTitleLabel_ Label
---@field yearValueLabel_ Label
---@field yearQuickRow_ Panel
---@field eraPreviewBox_ Panel
---@field bgListBox_ Panel
---@field cityRow_ Panel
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
---@field onStartNew_ fun(regretId: string, originConfig: QuickStartOriginConfig)|nil
---@field onConfirmStartNew_ fun(regretId: string, proceed: fun(), originConfig?: QuickStartOriginConfig)|nil
---@field onContinue_ fun()|nil
---@field onOpenMetaGallery_ fun()|nil
---@field onStartDaily_ fun(seedInfo: table, originConfig?: QuickStartOriginConfig)|nil
---@field onToggleNgPlus_ fun(enabled: boolean)|nil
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
    {
        id = "student_loan",
        name = "小镇做题家",
        tag = "[助学贷]",
        tagTone = "blue",
        pros = "技能成长 +35% · 谈判心态极稳",
        cons = "开局背负 ¥6,000 助学贷款",
    },
    {
        id = "family_shop",
        name = "城郊老铺家庭",
        tag = "[老铺底子]",
        tagTone = "amber",
        pros = "进货成本 -15% · 退路金 +¥1,800",
        cons = "家人催稳频发，亲情与自我拉扯",
    },
    {
        id = "tech_geek",
        name = "极客斜杠",
        tag = "[技术宅]",
        tagTone = "purple",
        pros = "初始技术 +2 · 半成品原型 PMF +12",
        cons = "体力上限偏低，熬夜更易过劳",
    },
    {
        id = "drifter",
        name = "跨城漂泊者",
        tag = "[漂泊闯荡]",
        tagTone = "orange",
        pros = "客单与估值天花板 +18% · 视野开阔",
        cons = "每日需承担跨城租房压力",
    },
}

local FALLBACK_CITIES = {
    { id = "tier1", name = "一线大都市", short = "一线", desc = "高估值与大厂人脉，租房与生活成本同步攀升" },
    { id = "tier2", name = "新一线省会", short = "新一线", desc = "均衡成长曲线，大学城夜市与创业孵化并存" },
    { id = "county", name = "烟火县城", short = "县城", desc = "低成本高亲情起点，实业与下沉熟客复购稳" },
}

local FALLBACK_TRAITS = {
    { id = "negotiator", name = "嘴替谈判手", tag = "[谈判]", desc = "多轮谈判解锁隐藏压价/拆穿选项，零损耗划条款" },
    { id = "night_owl", name = "铁胃夜猫", tag = "[夜市]", desc = "夜市黄金档效率 +20%，熬夜过劳伤害减半" },
    { id = "hometown_net", name = "老乡人脉", tag = "[人脉]", desc = "老陈/梅姐初始好感 +25，群聊激活老乡渠道加成" },
    { id = "frugal_master", name = "抠门账房", tag = "[账房]", desc = "进货运营成本 -12%，一眼识破合同霸王条款" },
}

local FALLBACK_YEAR_HEADLINES = {
    [2008] = { headline = "奥运圣火点燃街头，全球外贸震荡，老城实体铺租与房价尚处洼地。", opportunity = "实业铺租洼地 · 现金为王", pressure = "无扫码支付 · 外贸缩招", archetype = "实业与草根电商前夜" },
    [2009] = { headline = "四万亿基建落地，草根网店与快递小哥开始在城郊巷口穿梭。", opportunity = "内需回暖 · 首批网店红利", pressure = "就业竞争激增 · 渠道分散", archetype = "实业与草根电商前夜" },
    [2010] = { headline = "千团大战席卷高校街区，第一代触屏智能机悄悄改变年轻人消费习惯。", opportunity = "团购地推拉新 · 门店起量", pressure = "低价补贴内卷 · 毛利承压", archetype = "实业与草根电商前夜" },
    [2011] = { headline = "微信语音上线引爆熟人社交，快递单量翻倍，实业与电商迎来首次分岔。", opportunity = "电商快递起飞 · 微信早期红利", pressure = "实体租金抬头 · 物流磨合", archetype = "实业与草根电商前夜" },
    [2012] = { headline = "智能手机全面普及，微信公众号与外卖 O2O 开始重塑南门一条街。", opportunity = "移动流量起势 · 线上点单萌芽", pressure = "平台抽佣初现 · 节奏加快", archetype = "移动互联网与双创热潮" },
    [2013] = { headline = "4G 牌照落地，手游与移动支付加速渗透，大学城创业团队扎堆咖啡馆。", opportunity = "移动支付提效 · 轻创门槛低", pressure = "同质化项目扎堆 · 获客变贵", archetype = "移动互联网与双创热潮" },
    [2014] = { headline = "打车与外卖补贴大战打响，双创热潮席卷全国，天使资金活跃。", opportunity = "资本高活跃 · 本地生活爆发", pressure = "烧钱换规模诱惑 · 节奏焦虑", archetype = "移动互联网与双创热潮" },
    [2015] = { headline = "大盘冲高翻绿，校门外小吃摊挂起收款码，极光咖啡馆人人拿着计划书。", opportunity = "扫码普及 · 激进天使轮窗口", pressure = "资本波动 · 对赌条款暗礁", archetype = "移动互联网与双创热潮" },
    [2016] = { headline = "直播元年到来，街角停满五颜六色的彩车，一二线楼市热度飙升。", opportunity = "直播带货萌芽 · 消费升级", pressure = "楼市与房租急涨 · 概念退潮", archetype = "移动互联网与双创热潮" },
    [2017] = { headline = "竖屏短视频席卷手机屏幕，三十秒探店镜头就能让街头小摊排起长队。", opportunity = "内容爆款杠杆 · 素人破圈", pressure = "纯概念融资收紧 · 现金流吃紧", archetype = "移动互联网与双创热潮" },
    [2018] = { headline = "高息平台出清，下沉电商起势，创投圈第一次集体喊出“资本过冬”。", opportunity = "短视频探店爆单 · 下沉复购", pressure = "融资显著收紧 · MCN 合同套路", archetype = "流量爆发与韧性洗牌" },
    [2019] = { headline = "直播带货成为现象级风口，硬科技升温，线下商铺租金冲上历史高点。", opportunity = "私域直播变现 · 供应链整合", pressure = "线下房租高企 · 流量成本攀升", archetype = "流量爆发与韧性洗牌" },
    [2020] = { headline = "线下客流骤冷，社区团购与保供接龙成为街头韧性的生命线。", opportunity = "社区保供信任 · 私域高复购", pressure = "自然客流承压 · 供应链波动", archetype = "流量爆发与韧性洗牌" },
    [2021] = { headline = "消费与教培行业深度洗牌，新能源与硬科技赛道接棒领跑。", opportunity = "抄底优质铺位 · 实体转型", pressure = "行业格局剧变 · 扩张风险高", archetype = "流量爆发与韧性洗牌" },
    [2022] = { headline = "降本增效成为全行业关键词，轻资产现金流与熟客粘性愈发珍贵。", opportunity = "极简成本结构 · 稳健副业", pressure = "消费趋于理性 · 外部不确定性", archetype = "流量爆发与韧性洗牌" },
    [2023] = { headline = "生成式 AI 浪潮爆发，一人公司（OPC）与算力工具改写创业成本结构。", opportunity = "AI 低成本高杠杆 · 超级个体", pressure = "资本极度理性 · 算力与数据博弈", archetype = "AI 原生与超级个体" },
    [2024] = { headline = "AI Agent 工具全面普及，跨境轻出海与高性价比烟火消费并行生长。", opportunity = "直接开放 OPC/出海 · 极速启动", pressure = "就业存量竞争 · 需真交付留存", archetype = "AI 原生与超级个体" },
}

--- 读取指定年份的时代档案（优先调用 era_2015_2035.getYearProfile，内置 2008-2024 兜底）
---@param year integer
---@return { year: integer, archetype_name: string, headline: string, opportunity_tag: string, pressure_tag: string }
local function resolveYearPreview(year)
    local y = math.max(YEAR_MIN, math.min(YEAR_MAX, math.floor(tonumber(year) or 2015)))
    local fb = FALLBACK_YEAR_HEADLINES[y] or FALLBACK_YEAR_HEADLINES[2015]
    local out = {
        year = y,
        archetype_name = fb.archetype,
        headline = fb.headline,
        opportunity_tag = fb.opportunity,
        pressure_tag = fb.pressure,
    }
    local okEra, eraMod = pcall(require, "data.era_2015_2035")
    if okEra and type(eraMod) == "table" and type(eraMod.getYearProfile) == "function" then
        local okP, prof = pcall(eraMod.getYearProfile, y)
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

--- 读取多元出身/城市/特质定义（优先 LifeDimensionService.GetOriginOptions，自动降级兜底）
---@return table[] backgrounds, table[] cities, table[] traits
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
                        local badgeStr = (type(b.badge) == "string" and b.badge ~= "") and ("[" .. b.badge .. "]") or (b.tag or ("[" .. tostring(b.name or b.id) .. "]"))
                        table.insert(normalized, {
                            id = b.id,
                            name = b.name or b.title or b.id,
                            tag = badgeStr,
                            tagTone = b.tagTone or tones[b.id] or "amber",
                            pros = b.pros or b.bonus_text or b.tagline or b.desc or "",
                            cons = b.cons or b.penalty_text or "",
                        })
                    end
                end
                if #normalized >= 4 then
                    bgs = normalized
                end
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
                if #normC >= 3 then
                    cities = normC
                end
            end
            if type(opt.traits) == "table" and #opt.traits >= 4 then
                local normT = {}
                for _, t in ipairs(opt.traits) do
                    if type(t) == "table" and type(t.id) == "string" then
                        local tTag = (type(t.badge) == "string" and t.badge ~= "") and ("[" .. t.badge .. "]") or (t.tag or "[特质]")
                        table.insert(normT, {
                            id = t.id,
                            name = t.name or t.title or t.id,
                            tag = tTag,
                            desc = t.tagline or t.desc or t.summary or "",
                        })
                    end
                end
                if #normT >= 4 then
                    traits = normT
                end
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
    self.selectedStartYear_ = 2015 -- 默认 2015 保持旧自动化测试 100% 兼容
    self.selectedBackgroundId_ = "balanced" -- 默认标准开局，不破坏旧测试初始 ¥300；点选 4 大出身立即激活双刃剑机制
    self.selectedCityTier_ = "tier2"
    self.selectedTraits_ = {}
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

    self.topEraBadgeLabel_ = HUDTheme.Text({
        text = "[2015.06]",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        pointerEvents = "none",
    })
    local topEraBadge = UI.Panel({
        paddingHorizontal = 7,
        paddingVertical = 2,
        borderRadius = 6,
        backgroundColor = COLORS.warmOrangeSoft,
        borderColor = COLORS.warmOrange,
        borderWidth = 1,
        pointerEvents = "none",
        children = { self.topEraBadgeLabel_ },
    })

    self.yearValueLabel_ = HUDTheme.Text({
        id = "quickstart_year_label",
        text = "2015 届",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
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
        paddingHorizontal = 10,
        paddingVertical = 8,
        gap = 4,
        borderRadius = 10,
        backgroundColor = { 18, 28, 44, 220 },
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
    })

    self.bgListBox_ = UI.Panel({
        width = "100%",
        gap = 5,
    })
    self.cityRow_ = UI.Panel({
        width = "100%",
        flexDirection = "row",
        gap = 5,
    })
    self.cityHintLabel_ = HUDTheme.MultilineLabel({
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.textSecondary,
        width = "100%",
        pointerEvents = "none",
    })
    self.traitHeaderLabel_ = HUDTheme.Text({
        text = "毕业底牌特质（可选 0–2 项，已选 0/2）",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.eraPurple,
        pointerEvents = "none",
    })
    self.traitListBox_ = UI.Panel({
        width = "100%",
        gap = 5,
    })
    self.regretListBox_ = UI.Panel({
        width = "100%",
        gap = 5,
    })

    -- 年份左右微调条（>=44pt 触控热区）
    local yearPrevBtn = UI.Panel({
        id = "quickstart_year_prev",
        minWidth = 46,
        minHeight = 44,
        borderRadius = 9,
        backgroundColor = COLORS.glassBgLight,
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = function()
            self:SetStartYear_(self.selectedStartYear_ - 1)
        end,
        children = {
            HUDTheme.Text({ text = "<", fontSize = FONT_SIZE.TITLE, fontWeight = "bold", fontColor = COLORS.text, pointerEvents = "none" }),
        },
    })
    local yearNextBtn = UI.Panel({
        id = "quickstart_year_next",
        minWidth = 46,
        minHeight = 44,
        borderRadius = 9,
        backgroundColor = COLORS.glassBgLight,
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = function()
            self:SetStartYear_(self.selectedStartYear_ + 1)
        end,
        children = {
            HUDTheme.Text({ text = ">", fontSize = FONT_SIZE.TITLE, fontWeight = "bold", fontColor = COLORS.text, pointerEvents = "none" }),
        },
    })
    local yearStepperRow = UI.Panel({
        width = "100%",
        flexDirection = "row",
        alignItems = "center",
        gap = 6,
        children = {
            yearPrevBtn,
            UI.Panel({
                flexGrow = 1,
                flexShrink = 1,
                minHeight = 44,
                borderRadius = 9,
                backgroundColor = { 28, 38, 58, 224 },
                borderColor = COLORS.warmOrange,
                borderWidth = 1,
                alignItems = "center",
                justifyContent = "center",
                pointerEvents = "none",
                children = { self.yearValueLabel_ },
            }),
            yearNextBtn,
        },
    })

    -- 底部主/辅按钮（全部保留原有 ID 与 >=44pt 热区）
    self.continueSubLabel_ = HUDTheme.Text({
        text = HUDTheme.SafeText(cfg.saveSummary or "读取上次 3D 街区进度"),
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.textSecondary,
        pointerEvents = "none",
    })
    self.continueBtn_ = UI.Panel({
        id = "quickstart_btn_continue",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 12,
        paddingVertical = 6,
        gap = 1,
        borderRadius = 11,
        backgroundColor = { 16, 46, 70, 232 },
        borderColor = COLORS.techBlue,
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
                fontSize = FONT_SIZE.BODY,
                fontWeight = "bold",
                fontColor = COLORS.techBlue,
                pointerEvents = "none",
            }),
            self.continueSubLabel_,
        },
    })

    self.startBtnLabel_ = HUDTheme.Text({
        text = "回到 2015 毕业那晚",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.textDark,
        pointerEvents = "none",
    })
    local startBtn = UI.Panel({
        id = "quickstart_btn_start",
        width = "100%",
        minHeight = 46,
        paddingHorizontal = 14,
        paddingVertical = 9,
        borderRadius = 11,
        backgroundColor = COLORS.warmOrange,
        borderColor = { 255, 224, 160, 200 },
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

    local dailyTitle = (type(cfg.dailySeed) == "table" and type(cfg.dailySeed.title) == "string")
        and ("每日挑战 · " .. HUDTheme.SafeText(cfg.dailySeed.title))
        or "每日人生挑战"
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
        backgroundColor = { 48, 36, 16, 224 },
        borderColor = COLORS.warmAmber,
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
        text = self.ngPlusEnabled_ and "[已开启] 二周目 · 如果当年先知" or "[ ] 开启二周目 · 如果当年先知",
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
        backgroundColor = self.ngPlusEnabled_ and { 22, 54, 46, 224 } or COLORS.glassCard,
        borderColor = self.ngPlusEnabled_ and COLORS.success or COLORS.glassBorder,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = cfg.canNgPlus == true,
        pointerEvents = "auto",
        onClick = function()
            self.ngPlusEnabled_ = not self.ngPlusEnabled_
            self.ngPlusBtnLabel_:SetText(self.ngPlusEnabled_ and "[已开启] 二周目 · 如果当年先知" or "[ ] 开启二周目 · 如果当年先知")
            self.ngPlusBtnLabel_.props.fontColor = self.ngPlusEnabled_ and COLORS.success or COLORS.textSecondary
            self.ngPlusBtn_.props.backgroundColor = self.ngPlusEnabled_ and { 22, 54, 46, 224 } or COLORS.glassCard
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
        backgroundColor = { 34, 28, 56, 224 },
        borderColor = COLORS.eraPurple,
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
                text = "记忆图鉴与商店",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.eraPurple,
                pointerEvents = "none",
            }),
        },
    })

    self.metaSummaryLabel_ = HUDTheme.Text({
        id = "quickstart_meta_summary",
        text = HUDTheme.SafeText(cfg.metaSummary or ""),
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.eraPurple,
        visible = (type(cfg.metaSummary) == "string" and cfg.metaSummary ~= ""),
        pointerEvents = "none",
    })

    -- 可滚动多元化开局配置区（年份 + 时代预览 + 出身 4 选 1 + 城市 3 选 1 + 底牌特质 + 当年遗憾）
    local configScrollBody = UI.Panel({
        width = "100%",
        gap = 9,
        paddingRight = 4,
        children = {
            -- 1. 毕业年份选择（2008–2024）
            UI.Panel({
                width = "100%",
                gap = 5,
                children = {
                    HUDTheme.Text({
                        text = "1. 选择毕业年份（2008–2024，四大非同质化时代基底）",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.warmAmber,
                        pointerEvents = "none",
                    }),
                    yearStepperRow,
                    self.yearQuickRow_,
                    self.eraPreviewBox_,
                },
            }),

            -- 2. 出身处境 4 选 1（双刃剑）
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    HUDTheme.Text({
                        text = "2. 出身处境（4 选 1 双刃剑，再点可切回标准毕业生）",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.techBlue,
                        pointerEvents = "none",
                    }),
                    self.bgListBox_,
                },
            }),

            -- 3. 城市能级 3 选 1
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    HUDTheme.Text({
                        text = "3. 城市能级（3 选 1）",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.success,
                        pointerEvents = "none",
                    }),
                    self.cityRow_,
                    self.cityHintLabel_,
                },
            }),

            -- 4. 毕业底牌特质（最多 2 项）
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    self.traitHeaderLabel_,
                    self.traitListBox_,
                },
            }),

            -- 5. 当年遗憾心愿（5 选 1）
            UI.Panel({
                width = "100%",
                gap = 4,
                children = {
                    HUDTheme.Text({
                        text = "5. 当年遗憾心愿（将刻在南门纪念碑）",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.warmAmber,
                        pointerEvents = "none",
                    }),
                    self.regretListBox_,
                },
            }),
        },
    })

    -- 右侧偏置透明毛玻璃卡（宽度 386px，左侧大面积 3D 毕业广场完整透出）
    self.card_ = HUDTheme.GlassPanel({
        id = "quickStartCard",
        width = 386,
        maxWidth = "94%",
        height = "94%",
        maxHeight = "94%",
        paddingHorizontal = 14,
        paddingVertical = 11,
        gap = 7,
        borderRadius = 16,
        backgroundColor = { 12, 18, 30, 218 },
        borderColor = { 255, 190, 110, 118 },
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            -- 顶部标题
            UI.Panel({
                width = "100%",
                gap = 2,
                pointerEvents = "none",
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        pointerEvents = "none",
                        children = {
                            topEraBadge,
                            HUDTheme.TagBadge("[3D 毕业街区]", "blue"),
                        },
                    }),
                    HUDTheme.Text({
                        text = "如果当年",
                        fontSize = FONT_SIZE.HEADLINE,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                    }),
                    self.metaSummaryLabel_,
                },
            }),

            -- 中部完整可滚多元建档区（flexBasis=0 保证 Yoga 正确滚动！）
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

            -- 底部固定操作区（始终常驻可见，一键直入 3D 街区）
            UI.Panel({
                width = "100%",
                gap = 5,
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
                },
            }),
        },
    })

    -- 左下角轻量场景标题与双端操作引导（PC 键鼠 + 移动触屏）
    self.plazaTitleLabel_ = HUDTheme.Text({
        text = "2015 大学南门 · 毕业广场",
        fontSize = FONT_SIZE.BODY,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
    })
    local plazaWatermark = HUDTheme.GlassPanel({
        id = "plazaTitleBadge",
        position = "absolute",
        left = 18,
        bottom = 18,
        paddingHorizontal = 12,
        paddingVertical = 8,
        gap = 3,
        borderRadius = 11,
        backgroundColor = { 12, 18, 30, 188 },
        borderColor = COLORS.glassBorder,
        pointerEvents = "none",
        children = {
            self.plazaTitleLabel_,
            HUDTheme.Text({
                id = "plazaTouchGuide",
                text = "触屏：左下摇杆移动 · 右半屏滑动转视角 · 右下按钮交互",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.techBlue,
            }),
            HUDTheme.Text({
                id = "plazaPcGuide",
                text = "键鼠：WASD 移动 · 右键拖视角 · E 交互 · Tab 任务 · V 切镜头",
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.textSecondary,
            }),
        },
    })

    -- 外层完全透明，右侧对齐卡片，左侧全透展示实时 3D 广场！
    local layoutBox = UI.Panel({
        width = "100%",
        height = "100%",
        flexDirection = "row",
        justifyContent = "flex-end",
        alignItems = "center",
        paddingRight = 18,
        paddingVertical = 10,
        pointerEvents = "box-none",
        children = { plazaWatermark, self.card_ },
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

---@param year integer
function QuickStartOverlay:SetStartYear_(year)
    local y = math.max(YEAR_MIN, math.min(YEAR_MAX, math.floor(tonumber(year) or 2015)))
    self.selectedStartYear_ = y
    self:RebuildYearSection_()
end

function QuickStartOverlay:RebuildYearSection_()
    local y = self.selectedStartYear_
    local preview = resolveYearPreview(y)
    self.topEraBadgeLabel_:SetText(string.format("[%d.06]", y))
    self.yearValueLabel_:SetText(string.format("%d 届", y))
    self.startBtnLabel_:SetText(string.format("回到 %d 毕业那晚", y))
    self.plazaTitleLabel_:SetText(string.format("%d 大学南门 · 毕业广场", y))

    self.yearQuickRow_:ClearChildren()
    for _, qy in ipairs(QUICK_YEARS) do
        local isSel = (qy == y)
        self.yearQuickRow_:AddChild(UI.Panel({
            id = "quickstart_year_" .. tostring(qy),
            flexGrow = 1,
            flexShrink = 1,
            minHeight = 44,
            borderRadius = 9,
            backgroundColor = isSel and { 54, 36, 16, 236 } or COLORS.glassBgLight,
            borderColor = isSel and COLORS.warmOrange or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "auto",
            onClick = function()
                self:SetStartYear_(qy)
            end,
            children = {
                HUDTheme.Text({
                    text = tostring(qy),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = isSel and COLORS.textGold or COLORS.textSecondary,
                    pointerEvents = "none",
                }),
            },
        }))
    end

    self.eraPreviewBox_:ClearChildren()
    self.eraPreviewBox_:AddChild(UI.Panel({
        width = "100%",
        flexDirection = "row",
        alignItems = "center",
        gap = 6,
        flexWrap = "wrap",
        pointerEvents = "none",
        children = {
            HUDTheme.TagBadge("[" .. HUDTheme.SafeText(preview.archetype_name) .. "]", "orange"),
        },
    }))
    self.eraPreviewBox_:AddChild(HUDTheme.MultilineLabel({
        id = "quickstart_era_headline",
        text = HUDTheme.SafeText(preview.headline),
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.text,
        width = "100%",
        pointerEvents = "none",
    }))
    self.eraPreviewBox_:AddChild(HUDTheme.MultilineLabel({
        text = "红利：" .. HUDTheme.SafeText(preview.opportunity_tag) .. "  |  阻力：" .. HUDTheme.SafeText(preview.pressure_tag),
        fontSize = FONT_SIZE.TINY,
        fontWeight = "bold",
        fontColor = COLORS.techBlue,
        width = "100%",
        pointerEvents = "none",
    }))
end

function QuickStartOverlay:RebuildBackgroundSection_()
    local bgs = resolveOriginCatalog()
    self.bgListBox_:ClearChildren()
    for _, bg in ipairs(bgs) do
        local isSel = (self.selectedBackgroundId_ == bg.id)
        local subStr = HUDTheme.SafeText(bg.pros or "")
        if type(bg.cons) == "string" and bg.cons ~= "" then
            subStr = subStr .. " / 代价：" .. HUDTheme.SafeText(bg.cons)
        end
        self.bgListBox_:AddChild(UI.Panel({
            id = "quickstart_bg_" .. tostring(bg.id),
            width = "100%",
            minHeight = 46,
            paddingHorizontal = 10,
            paddingVertical = 6,
            gap = 2,
            borderRadius = 9,
            backgroundColor = isSel and { 26, 48, 72, 236 } or COLORS.glassBgLight,
            borderColor = isSel and COLORS.techBlue or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            pointerEvents = "auto",
            onClick = function()
                if self.selectedBackgroundId_ == bg.id then
                    self.selectedBackgroundId_ = "balanced"
                else
                    self.selectedBackgroundId_ = bg.id
                end
                self:RebuildBackgroundSection_()
            end,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    pointerEvents = "none",
                    children = {
                        HUDTheme.TagBadge(isSel and "[已选]" or tostring(bg.tag or "[出身]"), isSel and "blue" or (bg.tagTone or "muted")),
                        HUDTheme.Text({
                            text = tostring(bg.name),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = subStr,
                    fontSize = FONT_SIZE.TINY,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.25,
                    pointerEvents = "none",
                }),
            },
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
            activeDesc = tostring(c.name) .. "：" .. tostring(c.desc or "")
        end
        self.cityRow_:AddChild(UI.Panel({
            id = "quickstart_city_" .. tostring(c.id),
            flexGrow = 1,
            flexShrink = 1,
            minHeight = 44,
            paddingHorizontal = 6,
            paddingVertical = 6,
            borderRadius = 9,
            backgroundColor = isSel and { 20, 54, 46, 234 } or COLORS.glassBgLight,
            borderColor = isSel and COLORS.success or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "auto",
            onClick = function()
                self.selectedCityTier_ = c.id
                self:RebuildCitySection_()
            end,
            children = {
                HUDTheme.Text({
                    text = tostring(c.short or c.name),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = isSel and COLORS.success or COLORS.textSecondary,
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
            return
        end
    end
    if #self.selectedTraits_ >= 2 then
        table.remove(self.selectedTraits_, 1)
    end
    table.insert(self.selectedTraits_, traitId)
    self:RebuildTraitSection_()
end

function QuickStartOverlay:RebuildTraitSection_()
    local _, _, traits = resolveOriginCatalog()
    self.traitHeaderLabel_:SetText(string.format("4. 毕业底牌特质（可多选最多 2 个 · 已选 %d/2）", #self.selectedTraits_))
    self.traitListBox_:ClearChildren()
    for _, tr in ipairs(traits) do
        local isSel = self:HasTraitSelected_(tr.id)
        self.traitListBox_:AddChild(UI.Panel({
            id = "quickstart_trait_" .. tostring(tr.id),
            width = "100%",
            minHeight = 44,
            paddingHorizontal = 10,
            paddingVertical = 6,
            gap = 2,
            borderRadius = 9,
            backgroundColor = isSel and { 42, 30, 68, 236 } or COLORS.glassBgLight,
            borderColor = isSel and COLORS.eraPurple or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            pointerEvents = "auto",
            onClick = function()
                self:ToggleTrait_(tr.id)
            end,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    pointerEvents = "none",
                    children = {
                        HUDTheme.TagBadge(isSel and "[已选]" or tostring(tr.tag or "[特质]"), isSel and "purple" or "muted"),
                        HUDTheme.Text({
                            text = tostring(tr.name),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(tr.desc or ""),
                    fontSize = FONT_SIZE.TINY,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.2,
                    pointerEvents = "none",
                }),
            },
        }))
    end
end

function QuickStartOverlay:RebuildRegretList_()
    self.regretListBox_:ClearChildren()
    for i, item in ipairs(self.regrets_) do
        local isSel = (item.id == self.selectedRegretId_)
        local btn = UI.Panel({
            id = "regret_opt_" .. tostring(i),
            width = "100%",
            minHeight = 46,
            paddingHorizontal = 10,
            paddingVertical = 6,
            gap = 2,
            borderRadius = 9,
            backgroundColor = isSel and { 38, 50, 74, 236 } or COLORS.glassBgLight,
            borderColor = isSel and COLORS.warmOrange or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            pointerEvents = "auto",
            onClick = function()
                self.selectedRegretId_ = item.id
                self:RebuildRegretList_()
            end,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    pointerEvents = "none",
                    children = {
                        HUDTheme.TagBadge(isSel and "[已选]" or "[心愿]", isSel and "orange" or "muted"),
                        HUDTheme.Text({
                            text = item.title,
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = item.hint,
                    fontSize = FONT_SIZE.TINY,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.2,
                    pointerEvents = "none",
                }),
            },
        })
        self.regretListBox_:AddChild(btn)
    end
end

function QuickStartOverlay:RebuildAllSections_()
    self:RebuildYearSection_()
    self:RebuildBackgroundSection_()
    self:RebuildCitySection_()
    self:RebuildTraitSection_()
    self:RebuildRegretList_()
end

--- 获取当前勾选的多元化开局配置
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

--- 程序化设置开局配置（供自动化测试或重开还原）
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
            self.dailyBtnLabel_:SetText("每日挑战 · " .. HUDTheme.SafeText(extra.dailySeed.title or "今日限定"))
            self.dailyBtn_:SetVisible(true)
        end
        if extra.canNgPlus ~= nil then
            self.ngPlusBtn_:SetVisible(extra.canNgPlus == true)
        end
        if extra.ngPlusEnabled ~= nil then
            self.ngPlusEnabled_ = (extra.ngPlusEnabled == true)
            self.ngPlusBtnLabel_:SetText(self.ngPlusEnabled_ and "[已开启] 二周目 · 如果当年先知" or "[ ] 开启二周目 · 如果当年先知")
        end
    end

    self.isOpen_ = true
    self.root_:SetVisible(true)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(true)
    end
end

function QuickStartOverlay:Hide()
    self.isOpen_ = false
    self.root_:SetVisible(false)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(false)
    end
end

return QuickStartOverlay
