-- ============================================================================
-- scripts/data/interactive_narratives.lua
-- 《如果当年》高交互文字叙事双载体剧本库（纯 Lua 5.4，零引擎/UI 依赖）
-- 载体 A：线索追问 × 多轮筹码拉扯谈判 + 合同划条款盖章（6 套不重样剧本）
-- 载体 B：随年代换皮肤的手机群聊 / 舆情互动屏（10 组年代 + 出身专属剧本）
-- 铁律：零原生 Emoji，货币统一半角 ¥，每项交互真实改写 GameState 并回馈 3D 街区
-- ============================================================================

local M = {}

---@class NarrativeSkinMeta
---@field skin_id string
---@field app_name string
---@field status_bar string
---@field channel_prefix string
---@field header_bg RGBAColor
---@field header_border RGBAColor
---@field accent RGBAColor
---@field self_bubble_bg RGBAColor
---@field other_bubble_bg RGBAColor
---@field badge_tone string

---@type table<string, NarrativeSkinMeta>
M.PHONE_SKINS = {
    qq_bbs_2008 = {
        skin_id = "qq_bbs_2008",
        app_name = "[校内论坛 / QQ 毕业群]",
        status_bar = "2G · 直板机 · QQ2008",
        channel_prefix = "[BBS/QQ]",
        header_bg = { 24, 92, 164, 246 },
        header_border = { 112, 198, 255, 220 },
        accent = { 96, 202, 255, 255 },
        self_bubble_bg = { 26, 74, 128, 232 },
        other_bubble_bg = { 20, 32, 50, 226 },
        badge_tone = "blue",
    },
    wechat_2015 = {
        skin_id = "wechat_2015",
        app_name = "[南门创业微信群]",
        status_bar = "4G · 微讯 6.2 · 语音已连",
        channel_prefix = "[微信群]",
        header_bg = { 18, 86, 56, 246 },
        header_border = { 74, 222, 128, 210 },
        accent = { 74, 222, 128, 255 },
        self_bubble_bg = { 22, 92, 58, 234 },
        other_bubble_bg = { 22, 34, 46, 226 },
        badge_tone = "green",
    },
    groupbuy_2020 = {
        skin_id = "groupbuy_2020",
        app_name = "[短视频热评 / 社区保供接龙群]",
        status_bar = "4G+ · 同城热榜 · 接龙中",
        channel_prefix = "[热评/接龙]",
        header_bg = { 142, 48, 24, 246 },
        header_border = { 255, 159, 67, 220 },
        accent = { 255, 159, 67, 255 },
        self_bubble_bg = { 112, 48, 24, 234 },
        other_bubble_bg = { 30, 26, 36, 226 },
        badge_tone = "orange",
    },
    ai_circle_2024 = {
        skin_id = "ai_circle_2024",
        app_name = "[AI 超级个体圈 / 行业动态]",
        status_bar = "5G · OPC Agent 实时推流",
        channel_prefix = "[AI圈]",
        header_bg = { 16, 62, 96, 246 },
        header_border = { 56, 228, 248, 225 },
        accent = { 56, 228, 248, 255 },
        self_bubble_bg = { 18, 76, 108, 236 },
        other_bubble_bg = { 16, 28, 44, 230 },
        badge_tone = "blue",
    },
}

--- 按 skinId 或年份获取对应手机界面皮肤
---@param skinOrYear string|number|nil
---@return NarrativeSkinMeta
function M.GetSkinMeta(skinOrYear)
    if type(skinOrYear) == "string" and M.PHONE_SKINS[skinOrYear] ~= nil then
        return M.PHONE_SKINS[skinOrYear]
    end
    local y = math.floor(tonumber(skinOrYear) or 2015)
    if y <= 2011 then
        return M.PHONE_SKINS.qq_bbs_2008
    elseif y <= 2017 then
        return M.PHONE_SKINS.wechat_2015
    elseif y <= 2022 then
        return M.PHONE_SKINS.groupbuy_2020
    end
    return M.PHONE_SKINS.ai_circle_2024
end

--- 判断玩家是否持有指定特质或出身
---@param state table|nil
---@param key string|nil
---@return boolean
function M.PlayerHasTraitOrBg(state, key)
    if type(state) ~= "table" or type(key) ~= "string" or key == "" then
        return false
    end
    local okLife, LifeService = pcall(require, "core.LifeDimensionService")
    if okLife and type(LifeService) == "table" and type(LifeService.HasTrait) == "function" then
        local okH, has = pcall(LifeService.HasTrait, state, key)
        if okH and has == true then
            return true
        end
    end
    local op = state.origin_profile
    if type(op) == "table" then
        if op.background_id == key or op.city_tier == key then
            return true
        end
        if type(op.traits) == "table" then
            for _, t in ipairs(op.traits) do
                if t == key then
                    return true
                end
            end
        end
    end
    return false
end

--- 判断玩家是否具有识破合同/谈判破绽的任一特质
---@param state table|nil
---@param traitList string[]|nil
---@return string|nil matchedTraitId
function M.FindMatchingTrait(state, traitList)
    if type(traitList) ~= "table" then
        return nil
    end
    for _, tid in ipairs(traitList) do
        if M.PlayerHasTraitOrBg(state, tid) then
            return tid
        end
    end
    return nil
end

M.TRAIT_LABELS = {
    negotiator = "嘴替谈判手",
    frugal_master = "抠门账房",
    night_owl = "铁胃夜猫",
    hometown_net = "老乡人脉",
    student_loan = "小镇做题家",
    family_shop = "城郊老铺家庭",
    tech_geek = "极客斜杠",
    drifter = "跨城漂泊者",
}

-- ============================================================================
-- 载体 A：6 套核心群像内部真实利益博弈谈判 + 合同划条款盖章剧本
-- 彻底废除一次性盗脸反派，全部回归 10 位核心熟人（真实 portraitKey），每个人都有站得住脚的难处
-- ============================================================================

---@type table[]
M.NEGOTIATIONS = {
    -- 1. 2008 实业铺面与民间合伙博弈（老周：替下岗老兄弟垫债周转的无奈转铺）
    {
        id = "neg_2008_shop_partner",
        era_tag = "[2008·实业铺面]",
        district_tag = "老城西街 · 二手铺面转让",
        title = "老街临街铺面转让与老周垫债博弈",
        opponent_name = "老周",
        opponent_role = "夜市老江湖 / 替老友兜底的二房东",
        opponent_tone = "amber",
        portraitKey = "npc_lao_zhou",
        ally_npc_id = "mei_jie",
        ally_tip = "梅姐拉住你低声提醒：老周替下岗老兄弟垫了铺面债，才硬着头皮按市价转。先查清西街旧改红线，别伤感情也别吃暗亏。",
        memory_on_win = "MEM_2011_OLD_SHOP",
        init_sincerity = 50,
        init_pressure = 22,
        init_terms = "转让费 ¥4,500 · 押三付一 · 老仓库配货 · 拆迁不退",
        clues = {
            {
                id = "clue_demolition",
                label = "[核实：老街拆迁传闻]",
                reveal_title = "后巷市政规划红线曝光",
                reveal_text = "你看电表时抄下街道旧改编号：18 个月内西街极可能拓宽。老周不是要坑你，是急着回笼垫给老友的转让款，不敢提拆迁风险。",
                trait_ids = { "frugal_master", "hometown_net" },
                trait_spot = "合同压根没写【市政拆迁按剩余租期退转让费与装修残值】，这风险绝不能全让你一个人背！",
                sincerity_delta = -3,
                pressure_delta = 26,
                unlock_option_id = "opt_r1_demolition",
            },
            {
                id = "clue_cash_account",
                label = "[追问：现金流水底账]",
                reveal_title = "老友留下的旧账本掺水 40%",
                reveal_text = "你翻开老周接手的老进货单，发现煤气罐与面粉采购量只够前任吹嘘流水的一半——连老周自己都被前任糊弄了！",
                trait_ids = { "negotiator", "frugal_master" },
                trait_spot = "你当场指着三页连号旧收据点破虚账，老周长叹一声，脸色顿时挂不住了。",
                sincerity_delta = 2,
                pressure_delta = 22,
                unlock_option_id = "opt_r2_ledger",
            },
        },
        rounds = {
            {
                round_label = "第 1 轮 · 亮底试探",
                opponent_mood = "闷头抽烟 · 硬撑着市价底线",
                opponent_quote = "娃，别怪老周谈钱伤感情。这铺子是我替下岗老哥们垫了四千五押金兜下来的，你现在照原价接，货架电表全归你，我少一分都没法跟家里交代。",
                options = {
                    {
                        id = "opt_r1_demolition",
                        requires_clue = "clue_demolition",
                        lock_hint = "需先点击正文 [核实：老街拆迁传闻] 解锁破局选项",
                        tag = "[线索破局]",
                        tag_tone = "orange",
                        title = "亮出西街旧改编号，砍半转让费并写死拆迁共担",
                        desc = "摊明 18 个月拆迁风险：转让费先付一半，剩下一半若没拆迁满一年再补齐，两边都不白亏。",
                        sincerity_delta = 10,
                        pressure_delta = 30,
                        terms_after = "转让费腰斩至 ¥2,200 · 押一付一 · 加写拆迁退费",
                        reply_mood = "掐灭烟头 · 沉默片刻点点头",
                        reply_quote = "唉，连街道红线你都摸清了……算我老周没脸瞒你。按你说的办，先收 ¥2,200，真拆迁咱按月折退，绝不坑自家晚辈！",
                    },
                    {
                        id = "opt_r1_hometown",
                        trait_ids = { "hometown_net", "family_shop" },
                        tag = "[人脉背书]",
                        tag_tone = "green",
                        title = "拉梅姐作保改分期接盘，替老周保住老兄弟体面",
                        desc = "不硬压老周，用老街熟人信用换低押金试租一季，盈利后按月补差。",
                        sincerity_delta = 22,
                        pressure_delta = 10,
                        terms_after = "转让费 ¥3,000 · 押一付一 · 免首月水电押金",
                        reply_mood = "眉梢松开 · 倒上热茶",
                        reply_quote = "有梅姐作保我信得过你！转让费我自掏腰包垫千五，算你 ¥3,000，押金只压一个月。",
                    },
                    {
                        id = "opt_r1_polite",
                        tag = "[稳妥试探]",
                        tag_tone = "blue",
                        title = "核对线路老化改造费，商量让价 15%",
                        desc = "指出旧线路需自费重排，合理压减前期一次性支出。",
                        sincerity_delta = 10,
                        pressure_delta = 12,
                        terms_after = "转让费 ¥3,800 · 押二付一 · 货架附赠",
                        reply_mood = "挠挠头 · 勉强松口",
                        reply_quote = "电线确实老化了，转让费少收你七百算 ¥3,800。但进货你先走我老战友的批发仓，算帮他清尾货。",
                    },
                },
            },
            {
                round_label = "第 2 轮 · 筹码拉扯",
                opponent_mood = "面露难色 · 咬住老战友供货",
                opponent_quote = "转让费我都让了，但前任还欠着老战友批发仓两千块货款。头半年冷面料和碗筷得从他那儿拿，贵一成算替他抹平尾账，行不？",
                options = {
                    {
                        id = "opt_r2_ledger",
                        requires_clue = "clue_cash_account",
                        lock_hint = "需先点击正文 [追问：现金流水底账] 解锁破局选项",
                        tag = "[拆穿底账]",
                        tag_tone = "orange",
                        title = "摊开进货单拆穿前任假账，拒绝替烂账买单",
                        desc = "把三页虚报流水摊在桌前：老周你也被前任坑了，背这一成溢价我三个月就得关门！",
                        sincerity_delta = 12,
                        pressure_delta = 28,
                        terms_after = "取消捆绑进货 · 房租锁定 2 年不涨 · 可划霸王条款",
                        reply_mood = "一拍大腿 · 恍然大悟",
                        reply_quote = "好家伙，连我都被那小子糊弄了！幸亏你眼毒。进货全由你自己挑，房租我也给你锁两年，不合理的条款自己划！",
                    },
                    {
                        id = "opt_r2_negotiator",
                        trait_ids = { "negotiator", "student_loan" },
                        tag = "[特质反杀]",
                        tag_tone = "purple",
                        title = "改签走量阶梯平价约：月销破 500 份免溢价并现结",
                        desc = "帮老周战友走量回现钱，但绝不接受虚高进价。",
                        sincerity_delta = 20,
                        pressure_delta = 18,
                        terms_after = "平价拿货 + 销量返点 · 双方皆大欢喜",
                        reply_mood = "拍案叫好 · 眼神发亮",
                        reply_quote = "这法子两全其美！现结走量他肯定乐意，按市场平价给你供，一分冤枉钱不让你多花！",
                    },
                    {
                        id = "opt_r2_concede",
                        tag = "[折中让步]",
                        tag_tone = "blue",
                        title = "同意首月帮清一批尾货，次月起自由比价",
                        desc = "给足老周面子，同时把长期采购权握回手里。",
                        sincerity_delta = 14,
                        pressure_delta = 6,
                        terms_after = "首月试用老仓 · 次月自由采购",
                        reply_mood = "点头认可 · 掏出红印泥",
                        reply_quote = "痛快，讲义气！来，最后看看这份纸面协议，没意见咱就按手印。",
                    },
                },
            },
        },
        strike_clauses = {
            {
                id = "clause_no_refund",
                title = "【条款四】市政拆迁或提前收铺时，转让费与装修残值概不退还",
                cost_hint = "需压力 >= 50 或 [抠门账房] 免费划除（否则声望 -4）",
                free_traits = { "frugal_master" },
                pressure_req = 50,
                rep_cost_if_low = 4,
                benefit_text = "锁定拆迁按月退款底线，额外留存 ¥1,200 风险备付金",
                bonus_cash = 1200,
                bonus_rep = 6,
                perk_flag = "shop_2008_safe_lease",
            },
            {
                id = "clause_supply_lock",
                title = "【条款七】租期内必须向指定仓库采购耗材，违约扣全额押金",
                cost_hint = "需诚意 >= 55 或 [嘴替谈判手] 免费划除（否则诚意 -12）",
                free_traits = { "negotiator" },
                sincerity_req = 55,
                sincerity_cost_if_low = 12,
                benefit_text = "彻底解绑渠道抽成，进货口碑提升 +8、心态 +6",
                bonus_rep = 8,
                bonus_mood = 6,
                perk_flag = "shop_2008_free_supply",
            },
        },
        outcomes = {
            deal_best = {
                title = "【铁腕好约】老街旺铺低价落袋，老周服气竖拇指！",
                summary = "你靠拆迁红线与进货底账把主动权死死握在手里，连老周都佩服你既懂账本又留人情，主动介绍老街坊捧场。",
                effects = {
                    cash = 1800,
                    reputation = 14,
                    mood = 10,
                    online_mult_delta = 0.08,
                    npc_id = "lao_zhou",
                    npc_rel = 10,
                    world_float = "铺面博弈大胜 +¥1,800",
                    flag = "neg_2008_shop_done",
                },
            },
            deal_standard = {
                title = "【稳妥签字】红印泥落定，实业根基稳稳扎下",
                summary = "你和老周各让一步签下协议。既没让老江湖难堪，也提前拿下了实业起盘的第一张入场券。",
                effects = {
                    cash = 900,
                    reputation = 8,
                    mood = 5,
                    npc_id = "lao_zhou",
                    npc_rel = 6,
                    world_float = "签下老街铺面 +¥900",
                    flag = "neg_2008_shop_done",
                },
            },
            walk_away = {
                title = "【清醒离席】拒绝糊涂账，保住全部本金",
                summary = "你合上账本起身告辞，老周叹了口气没拦你——后来他逢人便夸，这娃不被交情冲昏头，能成大事。",
                effects = {
                    cash = 400,
                    reputation = 10,
                    mood = 8,
                    world_float = "识破隐患守住本金",
                    flag = "neg_2008_shop_walked",
                },
            },
        },
    },

    -- 2. 2015 极光咖啡馆对赌条款拆解（顾明川：冷静压价与回购红线）
    {
        id = "neg_2015_cafe_termsheet",
        era_tag = "[2015·创投对赌]",
        district_tag = "极光咖啡馆 / 创投沙龙谈判桌",
        title = "天使轮 Term Sheet 对赌条款拆解战",
        opponent_name = "顾明川",
        opponent_role = "星云资本合伙人 / 冷静的资本刻度尺",
        opponent_tone = "blue",
        portraitKey = "npc_gu_mingchuan",
        ally_npc_id = "zhou_zijie",
        ally_tip = "周子杰发来红字提醒：翻到附录第 9 页！顾明川人不错，但基金风控绝不会替你兜连带回购。",
        memory_on_win = "MEM_2015_CLEAN_EQUITY",
        init_sincerity = 52,
        init_pressure = 20,
        init_terms = "天使注资 ¥25,000 · 占股 20% · 附带个人连带回购",
        clues = {
            {
                id = "clue_repurchase",
                label = "[查证：连带回购条款]",
                reveal_title = "附录第 9 页暗藏无限连带责任",
                reveal_text = "装订线附注写死：两年未达 5 倍营收对赌，创始人须以个人名下资产按年化 12% 复利无限连带回购！",
                trait_ids = { "frugal_master", "negotiator" },
                trait_spot = "破绽锁定：签下这条，公司倒了，你下半辈子都得替资本还债！",
                sincerity_delta = -3,
                pressure_delta = 28,
                unlock_option_id = "opt_ts_cap_liability",
            },
            {
                id = "clue_valuation_comp",
                label = "[追问：同赛道近期估值]",
                reveal_title = "隔壁南门竞品刚按 1.5 倍交割",
                reveal_text = "创投群刚刷屏：同城纯概念 PPT 项目昨天拿了 1.5 倍估值，而你手里握着真金白银的日结流水！",
                trait_ids = { "negotiator", "tech_geek" },
                trait_spot = "你把真实复购流水与代码原型推到顾明川眼前，他指尖敲桌的节奏停了。",
                sincerity_delta = 6,
                pressure_delta = 22,
                unlock_option_id = "opt_ts_benchmark",
            },
        },
        rounds = {
            {
                round_label = "第 1 轮 · 审阅 TS 暗礁",
                opponent_mood = "慢条斯理品冷萃 · 递过钢笔",
                opponent_quote = "资本窗口不等人。这是星云标准模板，签完本周打款——别在法务细枝末节上耗掉增长窗口。",
                options = {
                    {
                        id = "opt_ts_cap_liability",
                        requires_clue = "clue_repurchase",
                        lock_hint = "需先点击正文 [查证：连带回购条款] 解锁破局选项",
                        tag = "[拆解霸王条]",
                        tag_tone = "orange",
                        title = "红笔圈出附录第 9 页：坚决砍掉个人无限连带责任",
                        desc = "冷静回应顾明川：风险共担可以，拿个人下半辈子替对赌兜底，绝对免谈。",
                        sincerity_delta = 12,
                        pressure_delta = 30,
                        terms_after = "注资 ¥28,000 · 占股 16% · 同意限定有限责任",
                        reply_mood = "放下咖啡杯 · 眼神骤然认真",
                        reply_quote = "有意思。过去三个月签这模板的创始人，十个有九个没翻附录。既然懂行，我向投委会申请改成仅限股权兜底。",
                    },
                    {
                        id = "opt_ts_tech_demo",
                        trait_ids = { "tech_geek", "student_loan" },
                        tag = "[硬核亮剑]",
                        tag_tone = "blue",
                        title = "当场演示订单模型与夜市现金流底盘",
                        desc = "用真实单位经济模型证明不烧补贴也能活，反客为主拿回定价权。",
                        sincerity_delta = 22,
                        pressure_delta = 14,
                        terms_after = "注资 ¥30,000 · 占股 17% · 附带投后渠道支持",
                        reply_mood = "频频点头 · 露出赞许笑容",
                        reply_quote = "不画大饼、真能跑通现金流的团队太稀缺了！估值上调一档，条件继续聊。",
                    },
                    {
                        id = "opt_ts_safe",
                        tag = "[温和磋商]",
                        tag_tone = "green",
                        title = "请求放宽对赌考核期，换取更稳健执行节奏",
                        desc = "先保融资落袋，把考核周期拉长减缓短期失血。",
                        sincerity_delta = 12,
                        pressure_delta = 10,
                        terms_after = "注资 ¥25,000 · 占股 19% · 考核期放宽",
                        reply_mood = "微笑颔首 · 保持节奏",
                        reply_quote = "考核期放宽一季没问题，但反稀释保护条款我们基金必须保留。",
                    },
                },
            },
            {
                round_label = "第 2 轮 · 估值与控制权拉扯",
                opponent_mood = "指尖轻叩桌面 · 试探你的底线",
                opponent_quote = "额度我提到三万，但要加一票否决权和全棘轮反稀释——市场转冷时，我得对 LP 交代。",
                options = {
                    {
                        id = "opt_ts_benchmark",
                        requires_clue = "clue_valuation_comp",
                        lock_hint = "需先点击正文 [追问：同赛道近期估值] 解锁破局选项",
                        tag = "[估值反杀]",
                        tag_tone = "orange",
                        title = "甩出同城交割对标价，坚持加权反稀释 + 零否决干扰",
                        desc = "有真实流水的项目绝不接受恐慌折价，用市场竞价倒逼顾明川松口。",
                        sincerity_delta = 10,
                        pressure_delta = 28,
                        terms_after = "注资 ¥35,000 · 占股 14% · 加权反稀释 · 保留控制权",
                        reply_mood = "轻叹一声 · 改用钢笔批注",
                        reply_quote = "你比我预想的狠得多。按加权平均走，经营权全归你，附件霸王条你自己划。",
                    },
                    {
                        id = "opt_ts_negotiator",
                        trait_ids = { "negotiator", "frugal_master" },
                        tag = "[特质控场]",
                        tag_tone = "purple",
                        title = "拆分分期交割里程碑，用业绩换回全部控制权",
                        desc = "先拿首笔启动金，达标再释放余额，把机构顾虑折成低稀释筹码。",
                        sincerity_delta = 18,
                        pressure_delta = 18,
                        terms_after = "分期注资 ¥32,000 · 占股 15% · 无个人担保",
                        reply_mood = "眉梢舒展 · 递回修订版",
                        reply_quote = "既护住你的控股权，又给了我向投委会交代的抓手，这单我签得服气。",
                    },
                    {
                        id = "opt_ts_accept_light",
                        tag = "[快速交割]",
                        tag_tone = "blue",
                        title = "接受财报知情权，要求本周内完成打款",
                        desc = "优先确保弹药到账，抢占街区与产品迭代先机。",
                        sincerity_delta = 14,
                        pressure_delta = 6,
                        terms_after = "快速注资 ¥26,000 · 季度财报知情权",
                        reply_mood = "爽快收笔 · 准备落章",
                        reply_quote = "痛快，最欣赏执行力强的创始人。确认完附件，咱们就盖章。",
                    },
                },
            },
        },
        strike_clauses = {
            {
                id = "clause_personal_guarantee",
                title = "【附件 A】若触发对赌失败，创始人须以个人名下资产承担无限连带回购",
                cost_hint = "需压力 >= 52 或 [抠门账房]/[嘴替谈判手] 免费划除（否则声望 -6）",
                free_traits = { "frugal_master", "negotiator" },
                pressure_req = 52,
                rep_cost_if_low = 6,
                benefit_text = "彻底豁免个人无限连带风险！同步解除状态内个人连带担保隐患",
                clear_personal_guarantee = true,
                bonus_rep = 10,
                perk_flag = "ts_no_personal_guarantee",
            },
            {
                id = "clause_anti_dilution",
                title = "【附件 C】后续融资估值下调时触发全棘轮反稀释，创始人无偿补股",
                cost_hint = "需诚意 >= 58 或 [嘴替谈判手] 免费划除（否则诚意 -14）",
                free_traits = { "negotiator" },
                sincerity_req = 58,
                sincerity_cost_if_low = 14,
                benefit_text = "守住股权安全垫，额外获得创投圈尊重与 ¥5,000 公司过桥补贴",
                bonus_company_cash = 5000,
                bonus_rep = 8,
                perk_flag = "ts_weighted_antidilution",
            },
        },
        outcomes = {
            deal_best = {
                title = "【教科书级 TS】零连带高估值落章，顾明川刮目相看！",
                summary = "你拆掉了创投潮里最致命的对赌暗礁，既拿真金白银，又赢得顾明川的长期尊重。",
                effects = {
                    cash = 3000,
                    company_cash = 25000,
                    reputation = 16,
                    mood = 10,
                    npc_id = "gu_mingchuan",
                    npc_rel = 18,
                    clear_personal_guarantee = true,
                    world_float = "TS博弈大胜 +¥2.5万公司金",
                    flag = "neg_2015_ts_done",
                },
            },
            deal_standard = {
                title = "【顺利落章】天使资金到位，创业航道正式拉满",
                summary = "协议签署落定，顾明川承诺引荐产业资源。纸巾草图终于变成写着你名字的正式协议。",
                effects = {
                    cash = 1500,
                    company_cash = 16000,
                    reputation = 10,
                    mood = 6,
                    npc_id = "gu_mingchuan",
                    npc_rel = 10,
                    world_float = "签妥创投协议 +¥1.6万",
                    flag = "neg_2015_ts_done",
                },
            },
            walk_away = {
                title = "【婉拒热钱】坚持自造血现金流，不向霸王条低头",
                summary = "你合上合同致谢起身。顾明川目送你离开，在笔记本写下：这创始人懂底线，值得盯紧。",
                effects = {
                    cash = 1200,
                    reputation = 12,
                    mood = 10,
                    npc_id = "gu_mingchuan",
                    npc_rel = 6,
                    world_float = "坚守底线 · 声望+12",
                    flag = "neg_2015_ts_walked",
                },
            },
        },
    },

    -- 3. 2018 MCN 分成拉锯战（阿柒：背着 50 万违约金对赌、红着眼推来合同的兄弟）
    {
        id = "neg_2018_mcn_split",
        era_tag = "[2018·流量分成]",
        district_tag = "滨江创意园 · 直播电商发货仓",
        title = "背负 50 万对赌的阿柒 · MCN 独家签约拉锯战",
        opponent_name = "阿柒",
        opponent_role = "百万粉探店博主 / 被 MCN 对赌绑架的搭档",
        opponent_tone = "orange",
        portraitKey = "npc_a_qi",
        ally_npc_id = "mei_jie",
        ally_tip = "梅姐叹气提醒你：阿柒自己签了 50 万 MCN 违约金对赌，才硬着头皮来劝你签独家。守住账号主权，拉他一起脱坑！",
        memory_on_win = "MEM_2018_CRAFT_KEEP",
        init_sincerity = 46,
        init_pressure = 24,
        init_terms = "机构抽成 40% · 账号归属机构 · 五年独家排他",
        clues = {
            {
                id = "clue_account_owner",
                label = "[查证：账号实名归属]",
                reveal_title = "百万粉账号竟要过户给机构主体",
                reveal_text = "第 6 条小字写明：签约后门店官号必须过户至星火 MCN，一旦解约粉丝归零——阿柒递合同时手指一直在桌沿发抖。",
                trait_ids = { "frugal_master", "negotiator" },
                trait_spot = "破绽一眼锁定：机构不仅要吞你实体店的号，还要把阿柒绑成替他们拉人头的工具！",
                sincerity_delta = -2,
                pressure_delta = 28,
                unlock_option_id = "opt_mcn_keep_ip",
            },
            {
                id = "clue_traffic_buy",
                label = "[追问：保底流量注水成本]",
                reveal_title = "“百万曝光保底”暗扣高溢价投流费",
                reveal_text = "结算口径竟要先把虚高信息流投流费从你货款里全额扣净，再对剩利四六分成——阿柒不敢看你的眼睛，低声吐了实情。",
                trait_ids = { "negotiator", "drifter" },
                trait_spot = "你按计算器拉出 ROI 账单：按这算法，单子越爆，你和阿柒贴给机构的钱越多！",
                sincerity_delta = 0,
                pressure_delta = 24,
                unlock_option_id = "opt_mcn_roi_split",
            },
        },
        rounds = {
            {
                round_label = "第 1 轮 · 兄弟摊牌与流量话术",
                opponent_mood = "眼眶发红 · 声音干涩地念着机构话术",
                opponent_quote = "老板，别逼我绕弯子……我去年签了星火 50 万违约金对赌，本月完不成商户指标我家房子都要赔进去。这份四六分成和账号托管，算哥们求你签了吧。",
                options = {
                    {
                        id = "opt_mcn_keep_ip",
                        requires_clue = "clue_account_owner",
                        lock_hint = "需先点击正文 [查证：账号实名归属] 解锁破局选项",
                        tag = "[守住 IP]",
                        tag_tone = "orange",
                        title = "拍停合同：账号绝不过户，改签单场商务代理拉你脱坑",
                        desc = "拆穿机构吞号套路：我帮你冲本月流水完成考核，但账号主体 100% 自有，绝不签卖身契。",
                        sincerity_delta = 14,
                        pressure_delta = 28,
                        terms_after = "账号 100% 自有 · 分成降至 20% · 按实销核销结算",
                        reply_mood = "长长吐出一口气 · 眼神重新聚焦",
                        reply_quote = "我就知道骗不过你……行，有你这份实销流水顶上，我能跟机构改成纯商务代理，抽成压到 20%，至少保住你账号！",
                    },
                    {
                        id = "opt_mcn_aqi_ally",
                        trait_ids = { "hometown_net", "night_owl" },
                        tag = "[圈层借力]",
                        tag_tone = "green",
                        title = "拉老街坊做“素人真实探店矩阵”，帮阿柒反谈筹码",
                        desc = "把南门真实烟火做成不可替代的私域内容源，反过来拿捏 MCN 商务。",
                        sincerity_delta = 22,
                        pressure_delta = 14,
                        terms_after = "分成 22% · 联合阿柒打造同城矩阵 · 账号自有",
                        reply_mood = "鼻子一酸 · 猛拍桌子",
                        reply_quote = "谢了兄弟！有全街老摊主撑腰，星火那边压根不敢卡我！抽成压到 22%，账号你留死！",
                    },
                    {
                        id = "opt_mcn_test",
                        tag = "[小步试水]",
                        tag_tone = "blue",
                        title = "先签 30 天单品测试约替你顶 KPI，期满再看",
                        desc = "不赌五年未来，先帮阿柒扛过本月对赌死线再从长计议。",
                        sincerity_delta = 12,
                        pressure_delta = 10,
                        terms_after = "30 天试合作 · 抽成 28% · 期满双向选择",
                        reply_mood = "感激点头 · 压低嗓音提醒",
                        reply_quote = "够意思了！不过后头投流费和剪辑费的结算顺序，机构还留了个大坑，你一定盯紧。",
                    },
                },
            },
            {
                round_label = "第 2 轮 · 结算口径拉锯",
                opponent_mood = "翻开后台对账表 · 替机构转达底线",
                opponent_quote = "机构法务刚回语音：分成可以松，但投流费必须先从毛营收里优先扣完再分账，而且得加一条五年排他违约金。",
                options = {
                    {
                        id = "opt_mcn_roi_split",
                        requires_clue = "clue_traffic_buy",
                        lock_hint = "需先点击正文 [追问：保底流量注水成本] 解锁破局选项",
                        tag = "[ROI 硬控]",
                        tag_tone = "orange",
                        title = "把投流 ROI 账单拍上桌：低于 1:3.5 投流费由机构自担！",
                        desc = "拒绝为注水播放买单，按实际到店核销分佣，帮阿柒把话硬气顶回机构。",
                        sincerity_delta = 14,
                        pressure_delta = 28,
                        terms_after = "纯净核销分佣 15% · ROI 兜底 · 流量自然放大",
                        reply_mood = "破涕为笑 · 立刻转述法务",
                        reply_quote = "绝了！法务被你这套 ROI 账单怼得哑口无言，同意按真实核销 15% 走！违约和排他条你直接划掉！",
                    },
                    {
                        id = "opt_mcn_negotiator",
                        trait_ids = { "negotiator", "drifter" },
                        tag = "[特质控盘]",
                        tag_tone = "purple",
                        title = "改签“自播 0 抽成 + 达人增量分佣”双轨协议",
                        desc = "自家直播间零抽成，只对外部达人带来的增量单付佣金。",
                        sincerity_delta = 18,
                        pressure_delta = 18,
                        terms_after = "自播 0 抽成 · 外部达人增量分佣 18%",
                        reply_mood = "挑眉赞叹 · 迅速改稿",
                        reply_quote = "权责清清楚楚，星火挑不出毛病，我也把违约金雷摘了！来确认最后两条。",
                    },
                    {
                        id = "opt_mcn_mild",
                        tag = "[平摊风险]",
                        tag_tone = "blue",
                        title = "投流成本双方对半摊，封顶每月 ¥1,500",
                        desc = "锁死投入上限防止失控扣款，和平帮阿柒过关。",
                        sincerity_delta = 14,
                        pressure_delta = 8,
                        terms_after = "投流封顶共担 · 核销分成 22%",
                        reply_mood = "松了口气 · 递来电子签",
                        reply_quote = "设个封顶咱俩都踏实，最后两条霸王附件处理完就落章！",
                    },
                },
            },
        },
        strike_clauses = {
            {
                id = "clause_exclusive_5yr",
                title = "【条款五】五年全平台独家排他，期间不得自行开启直播带货或接其他探店",
                cost_hint = "需压力 >= 50 或 [嘴替谈判手] 免费划除（否则声望 -5）",
                free_traits = { "negotiator" },
                pressure_req = 50,
                rep_cost_if_low = 5,
                benefit_text = "保留全平台自主经营权，线上订单流量乘数额外 +0.12！",
                bonus_online_mult = 0.12,
                bonus_rep = 8,
                perk_flag = "mcn_non_exclusive",
            },
            {
                id = "clause_liquidated_damages",
                title = "【条款九】乙方单方提前终止合作须赔付 20 万元违约金",
                cost_hint = "需诚意 >= 54 或 [抠门账房] 免费划除（否则诚意 -12）",
                free_traits = { "frugal_master" },
                sincerity_req = 54,
                sincerity_cost_if_low = 12,
                benefit_text = "彻底拆掉天价违约雷区，提前锁定 ¥2,400 首波爆单预付款！",
                bonus_cash = 2400,
                bonus_mood = 6,
                perk_flag = "mcn_zero_trap",
            },
        },
        outcomes = {
            deal_best = {
                title = "【兄弟双赢】守住 IP 主权，也拉阿柒走出对赌泥潭！",
                summary = "你把卖身契谈成了轻分佣爆款合作，短视频当晚冲进同城前十，阿柒攒够赎身钱彻底告别坑人机构！",
                effects = {
                    cash = 4200,
                    reputation = 18,
                    mood = 10,
                    online_mult_delta = 0.16,
                    npc_id = "a_qi",
                    npc_rel = 15,
                    world_float = "MCN谈判完胜 +¥4,200",
                    flag = "neg_2018_mcn_done",
                },
            },
            deal_standard = {
                title = "【借风起势】顺利上线短视频联名，客流显著攀升",
                summary = "虽然分出了部分佣金，但你守住了门店主权，也帮阿柒渡过了最凶险的对赌考核。",
                effects = {
                    cash = 2200,
                    reputation = 12,
                    mood = 6,
                    online_mult_delta = 0.10,
                    npc_id = "a_qi",
                    npc_rel = 10,
                    world_float = "短视频联名爆单 +¥2,200",
                    flag = "neg_2018_mcn_done",
                },
            },
            walk_away = {
                title = "【宁折不弯】拒绝被机构捆绑，转身自建真实小号",
                summary = "你礼貌拒签，只拍拍阿柒的肩说“欠的违约金我借你一半，别再替烂合同卖命”。网友最吃不演戏的实诚劲！",
                effects = {
                    cash = 1000,
                    reputation = 14,
                    mood = 9,
                    online_mult_delta = 0.08,
                    world_float = "自建真实IP · 口碑+14",
                    flag = "neg_2018_mcn_walked",
                },
            },
        },
    },

    -- 4. 2020 社区保供供应链定价谈判（老陈：顶着街道死指标与财政压账的无奈拉扯）
    {
        id = "neg_2020_supply_pricing",
        era_tag = "[2020·保供定价]",
        district_tag = "老城社区 · 团购保供驿站",
        title = "街道保供指标压顶 · 与老陈的冷链账期博弈",
        opponent_name = "老陈",
        opponent_role = "街道办保供干事 / 夹在指标与街坊间的老管事",
        opponent_tone = "green",
        portraitKey = "npc_lao_chen",
        ally_npc_id = "mei_jie",
        ally_tip = "梅姐递来热姜茶：街道办压了死指标要平价保供、财政又压 60 天账，老陈急得嘴起泡，得帮他找出两头都能活的解法。",
        memory_on_win = "MEM_2020_FAIR_SUPPLY",
        init_sincerity = 50,
        init_pressure = 22,
        init_terms = "冷链费上浮 30% · 财政压 60 天账 · 损耗全由驿站担",
        clues = {
            {
                id = "clue_payment_60d",
                label = "[追问：账期60天与损耗承担]",
                reveal_title = "60 天财政回款 + 腐损转嫁会拖垮小本现金流",
                reveal_text = "街道标准合同写着补贴 60 天后拨付，车厢温控腐损全算驿站担责——老陈不是要坑你，是模板改不动，怕你扛不住断链。",
                trait_ids = { "frugal_master", "student_loan" },
                trait_spot = "账本破绽立现：平价保供本来没利润，吃下 60 天押账与腐损，半个月驿站就得倒！",
                sincerity_delta = -2,
                pressure_delta = 26,
                unlock_option_id = "opt_sup_loss_cap",
            },
            {
                id = "clue_return_empty",
                label = "[核实：返程空车回城路线]",
                reveal_title = "街道调度车队每天清晨空车回城经过西口",
                reveal_text = "你跟卸货师傅聊了两句，发现保供专车每天给大商超送完早市，早上 8:20 刚好空车顺路过南门西口！",
                trait_ids = { "hometown_net", "negotiator" },
                trait_spot = "抓住顺风回程运力！能直接帮老陈砍掉三成冷链空驶费，街道和驿站双赢！",
                sincerity_delta = 8,
                pressure_delta = 24,
                unlock_option_id = "opt_sup_backhaul",
            },
        },
        rounds = {
            {
                round_label = "第 1 轮 · 指标与现金流的拉扯",
                opponent_mood = "戴着口罩揉眉心 · 桌上摊满红头通知",
                opponent_quote = "小子，别嫌老陈公事公办。上头下了死命令，南门三个小区绝不能断菜，但财政拨款得走 60 天流程、车队运费涨了三成，我拿工龄签的责，这摊子你扛得住不？",
                options = {
                    {
                        id = "opt_sup_loss_cap",
                        requires_clue = "clue_payment_60d",
                        lock_hint = "需先点击正文 [追问：账期60天与损耗承担] 解锁破局选项",
                        tag = "[底线反击]",
                        tag_tone = "orange",
                        title = "改居民团购现结周转，温度仪划线：腐损超 3% 车队赔",
                        desc = "用小区接龙现款跳过 60 天财政押账，同时把车厢温控损耗边界写进补充单。",
                        sincerity_delta = 14,
                        pressure_delta = 28,
                        terms_after = "跳过 60 天押账 · 居民现结周转 · 腐损超 3% 车队担责",
                        reply_mood = "摘下老花镜 · 语气瞬间松快",
                        reply_quote = "居民接龙现结、不走财政慢账？你这脑子转得比我快！行，温度记录仪对表我也替你压车队签！",
                    },
                    {
                        id = "opt_sup_community_trust",
                        trait_ids = { "hometown_net", "night_owl" },
                        tag = "[平价道义]",
                        tag_tone = "green",
                        title = "凭街道保供绿牌压缩卡口排队，用时效换车队降价",
                        desc = "帮老陈把绿牌通行效率折算成运费让利，保住平价底线。",
                        sincerity_delta = 22,
                        pressure_delta = 14,
                        terms_after = "运费压回 +5% · 绿牌优先通行",
                        reply_mood = "眼角舒展 · 连连点头",
                        reply_quote = "绿牌省两小时排队比啥都值！我这就给调度站打电话，把溢价压回五个点！",
                    },
                    {
                        id = "opt_sup_standard",
                        tag = "[分批试运]",
                        tag_tone = "blue",
                        title = "先按单趟现结试跑三车，跑顺再签月度保供单",
                        desc = "不一次压死现金，先用三趟履约磨合节奏。",
                        sincerity_delta = 12,
                        pressure_delta = 10,
                        terms_after = "单趟现结 · 运费上浮 18% · 试运三趟",
                        reply_mood = "低头看调度表 · 勉强点头",
                        reply_quote = "行，先试三趟。可临时管控加急调车的加价条，车队那边我暂时压不下来。",
                    },
                },
            },
            {
                round_label = "第 2 轮 · 顺风冷链与应急条款",
                opponent_mood = "指着辖区地图 · 盘算往返运费",
                opponent_quote = "早班车确实紧，如果你非要上午九点前到西口，车队喊着空驶亏本，平价运费真压不动。",
                options = {
                    {
                        id = "opt_sup_backhaul",
                        requires_clue = "clue_return_empty",
                        lock_hint = "需先点击正文 [核实：返程空车回城路线] 解锁破局选项",
                        tag = "[回程拼车破局]",
                        tag_tone = "orange",
                        title = "对接 8:20 返程空车顺风冷链，运费直降 25%！",
                        desc = "把卸货窗口卡在车队回城顺风点，车不白跑、街道省预算、居民吃平价菜！",
                        sincerity_delta = 22,
                        pressure_delta = 24,
                        terms_after = "回程顺风冷链平价 -15% · 每日 8:20 准点保供",
                        reply_mood = "一拍桌面 · 哈哈大笑",
                        reply_quote = "连返程空车时间你都摸透了！老陈干了二十年街道工作，头回见这么会算双赢账的！苛刻条款你随便划！",
                    },
                    {
                        id = "opt_sup_negotiator",
                        trait_ids = { "negotiator", "frugal_master" },
                        tag = "[特质集采]",
                        tag_tone = "purple",
                        title = "联动隔壁三小区拼满整车，直接砍掉零担溢价",
                        desc = "把碎单合整车，把每斤菜的冷链成本打到地板价。",
                        sincerity_delta = 18,
                        pressure_delta = 18,
                        terms_after = "整车集采平价 · 社区口碑大涨",
                        reply_mood = "竖起大拇指 · 爽快改价",
                        reply_quote = "三小区拼整车最省心！按批发底价走，把最后两条苛刻附件处理完咱就签。",
                    },
                    {
                        id = "opt_sup_hold",
                        tag = "[稳价承诺]",
                        tag_tone = "blue",
                        title = "接受小幅油补，但写死绝不临时断供",
                        desc = "特殊时期不断菜不断面，稳住整条街的人心。",
                        sincerity_delta = 14,
                        pressure_delta = 8,
                        terms_after = "小幅油补 · 保供不断链",
                        reply_mood = "郑重点头 · 递上红头文件",
                        reply_quote = "放心，只要落了章，刮风下雨老陈替你盯死西口不断链。",
                    },
                },
            },
        },
        strike_clauses = {
            {
                id = "clause_spoilage_shift",
                title = "【条款三】冷链途中发生温控偏差或腐损，全部损失由社区驿站承担",
                cost_hint = "需压力 >= 50 或 [抠门账房] 免费划除（否则声望 -4）",
                free_traits = { "frugal_master" },
                pressure_req = 50,
                rep_cost_if_low = 4,
                benefit_text = "守住生鲜品控底线，社区好评拉满 +10、保供结余 +¥1,800",
                bonus_cash = 1800,
                bonus_rep = 10,
                perk_flag = "supply_2020_quality_guard",
            },
            {
                id = "clause_surge_surcharge",
                title = "【条款六】突发管控期间车队有权单方临时加价 35%",
                cost_hint = "需诚意 >= 58 或 [嘴替谈判手]/[老乡人脉] 免费划除（否则诚意 -12）",
                free_traits = { "negotiator", "hometown_net" },
                sincerity_req = 58,
                sincerity_cost_if_low = 12,
                benefit_text = "锁死平价承诺，全小区居民记住你的雪中送炭（老陈好感 +12、心态 +8）",
                bonus_rep = 10,
                bonus_mood = 8,
                perk_flag = "supply_2020_price_lock",
            },
        },
        outcomes = {
            deal_best = {
                title = "【平价保供英雄】顺风冷链准点入城，老陈眼眶发红！",
                summary = "你没发一分难财，反而用精明调度替老陈保住了考核、替街坊保住了菜篮子，全区挂起示范保供牌！",
                effects = {
                    cash = 3600,
                    reputation = 20,
                    mood = 12,
                    online_mult_delta = 0.14,
                    npc_id = "lao_chen",
                    npc_rel = 16,
                    world_float = "平价保供大捷 · 声望+20",
                    flag = "neg_2020_supply_done",
                },
            },
            deal_standard = {
                title = "【稳健履约】冷链车准时停靠西口，社区补给不断档",
                summary = "协议稳妥落地。利润虽薄，但在 2020 攒下的整条街信任，比任何投流都值钱。",
                effects = {
                    cash = 2000,
                    reputation = 14,
                    mood = 8,
                    online_mult_delta = 0.08,
                    npc_id = "lao_chen",
                    npc_rel = 10,
                    world_float = "保供协议落成 +¥2,000",
                    flag = "neg_2020_supply_done",
                },
            },
            walk_away = {
                title = "【拒绝硬扛坏账】改用城郊农户直采拼车，宁慢不宰客",
                summary = "你没接财政压账单，连夜联络城郊老乡小货车自建短途直采。老陈嘴上嘀咕，背地替你开了绿灯。",
                effects = {
                    cash = 1100,
                    reputation = 15,
                    mood = 10,
                    npc_id = "lao_chen",
                    npc_rel = 8,
                    world_float = "良心平价直采 · 声望+15",
                    flag = "neg_2020_supply_walked",
                },
            },
        },
    },

    -- 5. 2023 AI 算力与股权拉扯（周子杰：父亲住院急需过桥款、私签算力换股草案的至暗撕裂）
    {
        id = "neg_2023_ai_compute",
        era_tag = "[2023·AI 算力]",
        district_tag = "孵化楼 101 · 深夜算力会议室",
        title = "至暗时刻 · 与周子杰的算力换股与数据主权撕裂战",
        opponent_name = "周子杰",
        opponent_role = "联合创始人 CTO / 被家庭手术费逼到墙角的搭档",
        opponent_tone = "blue",
        portraitKey = "npc_zhou_zijie",
        ally_npc_id = "lu_zhiyuan",
        ally_tip = "陆志远压低声音：子杰父亲昨晚进了心脏外科，他急着套一笔算力返现过桥，才动了拿 4% 股权和数据换折扣的念头。别骂他，先拆穿云商的坑！",
        memory_on_win = "MEM_2023_AI_HUMAN",
        init_sincerity = 48,
        init_pressure = 22,
        init_terms = "算力年包 ¥12,000 · 让渡 4% 认股权 · 默认数据回流",
        clues = {
            {
                id = "clue_gpu_queue",
                label = "[查证：闲时卡池与抢占SLA]",
                reveal_title = "云商给子杰的“独享卡”实为可抢占尾卡",
                reveal_text = "你点开压测附录：云商忽悠焦头烂额的周子杰拿 4% 股权换的竟是可抢占低优队列，晚高峰并发一涨就会 503 崩服！",
                trait_ids = { "tech_geek", "frugal_master" },
                trait_spot = "技术直觉瞬间命中：云商趁子杰家里出事，拿垃圾尾卡骗走咱们 4% 股权！",
                sincerity_delta = 2,
                pressure_delta = 30,
                unlock_option_id = "opt_ai_sla_credit",
            },
            {
                id = "clue_data_train",
                label = "[追问：业务数据二次训练授权]",
                reveal_title = "第 14 条暗藏客户工作流回流训练权",
                reveal_text = "协议第 14 条允许云商把咱们八年打磨的垂直业务样本喂给底模——签了这条，咱们亲手把护城河拱手让人！",
                trait_ids = { "negotiator", "tech_geek" },
                trait_spot = "你红笔圈死第 14 条推到子杰面前：你当年撕 Offer 守的底线，今天真要亲手埋了？",
                sincerity_delta = 0,
                pressure_delta = 26,
                unlock_option_id = "opt_ai_zero_retention",
            },
        },
        rounds = {
            {
                round_label = "第 1 轮 · 深夜摊牌算力换股",
                opponent_mood = "眼底布满血丝 · 攥紧医院缴费单",
                opponent_quote = "别跟我讲架构洁癖了！账上跑道只剩两个月，我爸昨晚刚进手术室，云商肯拿 4% 认股权抵一半算力费还能立马返现过桥——这次听我一回，行不行？",
                options = {
                    {
                        id = "opt_ai_sla_credit",
                        requires_clue = "clue_gpu_queue",
                        lock_hint = "需先点击正文 [查证：闲时卡池与抢占SLA] 解锁破局选项",
                        tag = "[技术拆穿]",
                        tag_tone = "orange",
                        title = "甩出尾卡日志叫醒子杰：手术费我私人垫，云商必须 6 折签 SLA！",
                        desc = "先解决他父亲急钱，再拿着可抢占队列铁证跟子杰一起反杀云商压到 6 折按量。",
                        sincerity_delta = 16,
                        pressure_delta = 30,
                        terms_after = "纯现金按量 6 折 · 零股权置换 · 写入 99.9% SLA",
                        reply_mood = "死死盯着压测日志 · 声音发颤",
                        reply_quote = "……操，我急疯了连附录都没细看，差点把咱俩八年心血卖给抢占尾卡！手术费算我借你的，明天咱俩联手把云商按 6 折按量签下来！",
                    },
                    {
                        id = "opt_ai_hybrid",
                        trait_ids = { "tech_geek", "frugal_master" },
                        tag = "[架构降本]",
                        tag_tone = "blue",
                        title = "拿开源小模型混合路由砍掉七成算力费，腾出现金救急",
                        desc = "常规任务跑本地量化模型，复杂推理走按量 API，不卖股权照样挤出过桥钱。",
                        sincerity_delta = 20,
                        pressure_delta = 20,
                        terms_after = "混合路由降本七成 · 阶梯按量 7 折",
                        reply_mood = "捂住脸长叹 · 冷静下来",
                        reply_quote = "混合路由确实能立省七成 Token……对不起，昨晚在医院门口我脑子全乱了。按你说的来。",
                    },
                    {
                        id = "opt_ai_trial",
                        tag = "[轻量试跑]",
                        tag_tone = "green",
                        title = "先改月付按需券缓住现金流，不急着签年框卖股",
                        desc = "先保住现金跑道与体面，等海外回款再从容扩算力。",
                        sincerity_delta = 14,
                        pressure_delta = 10,
                        terms_after = "月付按需券 · 暂缓股权让渡",
                        reply_mood = "红着眼点头 · 翻到后页",
                        reply_quote = "好，先按月撑过去。可云商那边死咬着要加数据回流优化条，你怎么看？",
                    },
                },
            },
            {
                round_label = "第 2 轮 · 数据主权与底线重铸",
                opponent_mood = "低头摩挲茶杯 · 声音沙哑",
                opponent_quote = "云商说脱敏数据回流是行业惯例，不勾选就不给开发者折扣。你说……为了活过今年，咱们能不能睁一只眼闭一只眼？",
                options = {
                    {
                        id = "opt_ai_zero_retention",
                        requires_clue = "clue_data_train",
                        lock_hint = "需先点击正文 [追问：业务数据二次训练授权] 解锁破局选项",
                        tag = "[数据主权]",
                        tag_tone = "orange",
                        title = "寸步不让：必须零留存隔离，陆志远出海大单全靠合规背书！",
                        desc = "告诉子杰：没有零数据留存，海外企业客户一单都不会签——守住底线反而是最赚钱的路！",
                        sincerity_delta = 18,
                        pressure_delta = 26,
                        terms_after = "零数据留存隔离 + 出海合规白标 + 算力补贴",
                        reply_mood = "猛地抬头 · 眼底重燃极客光",
                        reply_quote = "对啊！陆哥那边海外客户卡死 GDPR 零留存！差点因小失大。走，我现在就改回强隔离条款去硬刚云商！",
                    },
                    {
                        id = "opt_ai_negotiator",
                        trait_ids = { "negotiator", "drifter" },
                        tag = "[特质反客为主]",
                        tag_tone = "purple",
                        title = "拿咱俩的实战案例换云商生态免费额度，股权数据两不卖",
                        desc = "把咱们从冤大头买家变成云商发布会标杆案例，空手套算力券。",
                        sincerity_delta = 20,
                        pressure_delta = 16,
                        terms_after = "生态标杆免费算力券 · 股权数据 100% 完整保留",
                        reply_mood = "破涕为笑 · 拍你肩膀",
                        reply_quote = "还是你贼！我去讲一期架构实战，白嫖一季度算力补贴，连老爸手术费都有着落了！",
                    },
                    {
                        id = "opt_ai_safe_cut",
                        tag = "[稳健切割]",
                        tag_tone = "blue",
                        title = "关闭敏感字段上报，只买标准公有云隔离接口",
                        desc = "不贪便宜折扣，保住干净的产品护城河。",
                        sincerity_delta = 12,
                        pressure_delta = 8,
                        terms_after = "标准隐私隔离接口 · 按月实结",
                        reply_mood = "点头致歉 · 调出终版合同",
                        reply_quote = "行，听你的。最后这两条卖身条款，咱俩一块儿划了。",
                    },
                },
            },
        },
        strike_clauses = {
            {
                id = "clause_data_harvest",
                title = "【条款十四】默认授权云平台采集业务提示词与客户样本用于底模训练",
                cost_hint = "需压力 >= 52 或 [极客斜杠]/[嘴替谈判手] 免费划除（否则声望 -5）",
                free_traits = { "tech_geek", "negotiator" },
                pressure_req = 52,
                rep_cost_if_low = 5,
                benefit_text = "锁死零数据留存主权！海外企业客户信任度飙升，公司资金 +¥12,000",
                bonus_company_cash = 12000,
                bonus_rep = 12,
                perk_flag = "ai_zero_data_retention",
            },
            {
                id = "clause_equity_warrant",
                title = "【条款十九】云商保留以算力抵扣 4% 优先股认股权证之权利",
                cost_hint = "需诚意 >= 56 或 [抠门账房] 免费划除（否则诚意 -12）",
                free_traits = { "frugal_master" },
                sincerity_req = 56,
                sincerity_cost_if_low = 12,
                benefit_text = "守住 100% 超级个体股权！获批开发者生态现金补贴 +¥4,500",
                bonus_cash = 4500,
                bonus_mood = 8,
                perk_flag = "ai_100pct_equity_kept",
            },
        },
        outcomes = {
            deal_best = {
                title = "【并肩过坎】拆掉云商暗坑，也保住了老搭档的脊梁！",
                summary = "你既没拿道德居高临下指责周子杰，又靠硬核技术拆穿尾卡与数据陷阱，兄弟俩连夜跑通低成本出海架构！",
                effects = {
                    cash = 5500,
                    company_cash = 18000,
                    reputation = 20,
                    mood = 12,
                    npc_id = "zhou_zijie",
                    npc_rel = 16,
                    world_float = "算力破局 +¥1.8万公司金",
                    flag = "neg_2023_ai_done",
                },
            },
            deal_standard = {
                title = "【合规上线】按需算力稳定接入，搭档重归同频",
                summary = "你避开了股权稀释与数据泄露隐患，一人公司与小团队轻盈运转起来。",
                effects = {
                    cash = 2800,
                    company_cash = 9000,
                    reputation = 12,
                    mood = 8,
                    npc_id = "zhou_zijie",
                    npc_rel = 10,
                    world_float = "算力合约落地 +¥9,000",
                    flag = "neg_2023_ai_done",
                },
            },
            walk_away = {
                title = "【开源自立】连夜部署自建小模型集群，彻底摆脱云商绑架",
                summary = "你和周子杰把云商合同扔进碎纸机，熬两夜用开源量化模型跑出惊人性价比，开发者圈一片叫好！",
                effects = {
                    cash = 1800,
                    reputation = 16,
                    mood = 10,
                    npc_id = "zhou_zijie",
                    npc_rel = 12,
                    world_float = "开源自建突围 · 声望+16",
                    flag = "neg_2023_ai_walked",
                },
            },
        },
    },

    -- 6. 临街商铺联营与涨租博弈（梅姐：平台高抽成逼到墙角，不得不重谈联营分摊与转供电）
    {
        id = "neg_housing_rent_battle",
        era_tag = "[置业·联营涨租]",
        district_tag = "老城西区 · 临街联营商铺",
        title = "平台抽成压顶 · 与梅姐的临街铺联营与电费拉锯",
        opponent_name = "梅姐",
        opponent_role = "临街联营合租掌柜 / 被抽成与物业逼紧的老姐",
        opponent_tone = "amber",
        portraitKey = "npc_mei_jie",
        ally_npc_id = "lao_zhou",
        ally_tip = "老周摇着蒲扇点拨你：梅姐闺女读研花钱紧、外卖又涨了抽成，物业还转供电加价，她只能提分摊。查清空铺率和直供电法规，带她一起反杀物业！",
        init_sincerity = 48,
        init_pressure = 20,
        init_terms = "联营分摊拟涨 25% · 物业转供电加价 35% · 逐年递增 10%",
        clues = {
            {
                id = "clue_vacancy_rate",
                label = "[核实：隔壁三间空置率]",
                reveal_title = "整条街空了三间铺子无人接盘",
                reveal_text = "你拍下隔壁三间贴满招租红纸的卷闸门：物业诈唬梅姐说整街抢租，其实今年新签不到去年一半！",
                trait_ids = { "negotiator", "frugal_master" },
                trait_spot = "识破物业饥饿营销！他们比你们更怕退租，梅姐根本没必要乖乖吞下 25% 涨租！",
                sincerity_delta = 4,
                pressure_delta = 30,
                unlock_option_id = "opt_rent_vacancy",
            },
            {
                id = "clue_hidden_fee",
                label = "[查证：物业转供电与递增条]",
                reveal_title = "小字暗藏 10% 年递增 + 1.5 倍转供电黑账",
                reveal_text = "你替梅姐一算账：大头根本不是房租，是物业违规代收的 1.5 倍商业转供电和每年 10% 自动递增，三年白丢好几万！",
                trait_ids = { "frugal_master", "drifter" },
                trait_spot = "跨城租房练出的毒眼：打掉物业转供电黑账，梅姐跟你都能少交一万多冤枉钱！",
                sincerity_delta = 4,
                pressure_delta = 24,
                unlock_option_id = "opt_rent_utility",
            },
        },
        rounds = {
            {
                round_label = "第 1 轮 · 戳破涨租假象",
                opponent_mood = "围裙还没摘 · 攥着一沓涨价通知单",
                opponent_quote = "弟，不是姐不念旧情。物业说地铁一响整街都在涨，下季续约要加 25%，外卖抽成又扒一层皮，咱俩联营这间临街铺，下月分摊我也只能跟着往上调。",
                options = {
                    {
                        id = "opt_rent_vacancy",
                        requires_clue = "clue_vacancy_rate",
                        lock_hint = "需先点击正文 [核实：隔壁三间空置率] 解锁破局选项",
                        tag = "[联合反杀]",
                        tag_tone = "orange",
                        title = "甩出三间空铺照片：姐别被物业诈了，咱俩联手拒涨！",
                        desc = "直接摊明整街空置率，带着梅姐去物业办公室拍桌：敢涨一分，两家下周一起搬走！",
                        sincerity_delta = 16,
                        pressure_delta = 32,
                        terms_after = "续租零涨价 · 联营分摊不变 · 省下 ¥3,000 现金",
                        reply_mood = "拍腿笑出声 · 瞬间挺直腰杆",
                        reply_quote = "好家伙，物业那个老滑头天天拿排队抢租吓唬我！走，姐跟你去拍桌子，今年一分不涨，联营还按老价走！",
                    },
                    {
                        id = "opt_rent_family_angle",
                        trait_ids = { "family_shop", "hometown_net" },
                        tag = "[长约换折]",
                        tag_tone = "green",
                        title = "帮梅姐上私域套餐砍外卖抽成，联名签三年冻涨长约",
                        desc = "用你跑通的私域复购替梅姐省出 22% 平台抽成，从根上缓解她的现金焦虑。",
                        sincerity_delta = 24,
                        pressure_delta = 14,
                        terms_after = "三年冻涨长约 · 私域引流分红 +¥2,000",
                        reply_mood = "眼眶发热 · 塞给你一碗热汤",
                        reply_quote = "外头都在算计怎么多扒一层皮，就你还惦记着帮姐省抽成！长约姐签了，租金分摊一毛不涨！",
                    },
                    {
                        id = "opt_rent_soft",
                        tag = "[温和商议]",
                        tag_tone = "blue",
                        title = "把涨幅压到 5% 以内，按季稳妥分摊",
                        desc = "体谅梅姐难处但守住自己现金安全线。",
                        sincerity_delta = 12,
                        pressure_delta = 10,
                        terms_after = "涨幅压至 5% · 季付免额外杂费",
                        reply_mood = "微微叹气 · 递来水电单",
                        reply_quote = "涨五个点姐能喘口气，可最坑人的是物业附件里的转供电和年递增，你看咋办？",
                    },
                },
            },
            {
                round_label = "第 2 轮 · 拆解转供电黑账",
                opponent_mood = "指着厚厚一叠电费单 · 又气又急",
                opponent_quote = "主租约咱稳住了，可物业硬说商业电费必须按 1.5 倍转供收损耗费，还塞了个每年 10% 固定递增，姐实在吵不过他们法务。",
                options = {
                    {
                        id = "opt_rent_utility",
                        requires_clue = "clue_hidden_fee",
                        lock_hint = "需先点击正文 [查证：物业转供电与递增条] 解锁破局选项",
                        tag = "[法规拆坑]",
                        tag_tone = "orange",
                        title = "引用电网直供明文规定：逼物业改直供表、废掉年递增！",
                        desc = "替梅姐起草投诉函拍到物业桌上：转供电违规加价一查一个准，当场迫使物业服软。",
                        sincerity_delta = 18,
                        pressure_delta = 28,
                        terms_after = "电网直缴电费 · 取消年递增 · 两家共省冤枉钱",
                        reply_mood = "喜笑颜开 · 连竖大拇指",
                        reply_quote = "还得是念过书的脑子硬！物业一听政务热线腿都软了，明天就改直供表，递增条咱当场划了！",
                    },
                    {
                        id = "opt_rent_negotiator",
                        trait_ids = { "negotiator", "drifter" },
                        tag = "[特质施压]",
                        tag_tone = "purple",
                        title = "要求物业把免租装修期折成现金返还，平摊抵扣电费",
                        desc = "用多年租房商铺谈判经验，把虚头巴脑的优惠全换成真金白银。",
                        sincerity_delta = 18,
                        pressure_delta = 18,
                        terms_after = "折现返还 ¥2,200 · 租金平稳锁死",
                        reply_mood = "啧啧称奇 · 推来终版协议",
                        reply_quote = "跟内行搭档太省心了，折现的钱咱俩对半分，最后两条坑人附件快划掉！",
                    },
                    {
                        id = "opt_rent_ok",
                        tag = "[锁定期限]",
                        tag_tone = "blue",
                        title = "争取前两年豁免递增，水电按实测封顶分摊",
                        desc = "把风险锁在可控区间，安稳把联营铺做大。",
                        sincerity_delta = 14,
                        pressure_delta = 8,
                        terms_after = "两年免递增 · 水电封顶",
                        reply_mood = "松了口气 · 拿出印泥",
                        reply_quote = "稳妥！咱姐弟俩把最后两项确认完，明天照常红火出摊。",
                    },
                },
            },
        },
        strike_clauses = {
            {
                id = "clause_annual_hike",
                title = "【附件一】次年起租金每年固定自动递增 10%",
                cost_hint = "需压力 >= 50 或 [抠门账房]/[嘴替谈判手] 免费划除（否则声望 -4）",
                free_traits = { "frugal_master", "negotiator" },
                pressure_req = 50,
                rep_cost_if_low = 4,
                benefit_text = "锁死未来三年平价房租，省下现金流 +¥2,000、心态 +8",
                bonus_cash = 2000,
                bonus_mood = 8,
                perk_flag = "rent_locked_flat",
            },
            {
                id = "clause_utility_markup",
                title = "【附件四】商业水电由物业代收并加收 35% 线损与服务费",
                cost_hint = "需诚意 >= 55 或 [跨城漂泊者]/[抠门账房] 免费划除（否则诚意 -12）",
                free_traits = { "drifter", "frugal_master" },
                sincerity_req = 55,
                sincerity_cost_if_low = 12,
                benefit_text = "争取到电网直供表 + 老城安家首付抵扣券（现金 +¥1,500、声望 +8）",
                bonus_cash = 1500,
                bonus_rep = 8,
                perk_flag = "utility_direct_meter",
            },
        },
        outcomes = {
            deal_best = {
                title = "【姐弟反杀】涨租与转供电双双粉碎，全街商户来取经！",
                summary = "你没和梅姐撕破脸，反而拿着空置率与直供电法规带她一起反杀黑心物业，老城商户纷纷拍手叫好！",
                effects = {
                    cash = 3200,
                    reputation = 14,
                    mood = 12,
                    parents_rel = 6,
                    npc_id = "mei_jie",
                    npc_rel = 14,
                    world_float = "防涨租大捷 +¥3,200",
                    flag = "neg_housing_rent_done",
                },
            },
            deal_standard = {
                title = "【稳稳落脚】联营条款干净利落，在老城扎稳根",
                summary = "租金稳住，梅姐也松了口气。随时能在 [人生] 面板或老城拿下属于自己的第一套房！",
                effects = {
                    cash = 1600,
                    reputation = 8,
                    mood = 8,
                    npc_id = "mei_jie",
                    npc_rel = 8,
                    world_float = "续租稳价 +¥1,600",
                    flag = "neg_housing_rent_done",
                },
            },
            walk_away = {
                title = "【清醒分灶】好聚好散不伤交情，各自留足退路",
                summary = "你干脆退出联营省下风险，三天后梅姐反而发消息说物业怕全搬空主动降了价——手里有退路，才有议价权！",
                effects = {
                    cash = 800,
                    reputation = 10,
                    mood = 10,
                    world_float = "清醒止损 · 心态+10",
                    flag = "neg_housing_rent_walked",
                },
            },
        },
    },
}

-- ============================================================================
-- 载体 B：10 组随年代差异化 + 出身专属的手机群聊 / 舆情互动剧本
-- ============================================================================

---@type table[]
M.PHONE_FEEDS = {
    -- 1. 2008 校内论坛 / QQ 毕业群
    {
        id = "feed_2008_qq_grad",
        year_min = 2008,
        year_max = 2010,
        skin = "qq_bbs_2008",
        channel_title = "08届毕业不散场 (48人在线)",
        channel_subtitle = "QQ 群消息 · 奥运倒计时与毕业去向热议",
        messages = {
            {
                sender = "班长·王磊",
                avatar_tag = "[班长]",
                avatar_tone = "blue",
                time = "21:14",
                text = "刚看新闻，外贸单子今年缩了不少，校招几个大厂都临时缩编。大家档案都迁哪儿了？有没有打算先留南门这边过渡的？",
            },
            {
                sender = "老周·南门",
                avatar_tag = "[老周]",
                avatar_tone = "amber",
                time = "21:16",
                text = "别光在网上发愁！实体铺租今年还没起飞，老城西街夜市烟火旺得很，脚踏实地卖手艺比空等 offer 稳当。",
            },
            {
                sender = "室友·周子杰",
                avatar_tag = "[子杰]",
                avatar_tone = "green",
                time = "21:18",
                text = "我刚在宿舍把淘宝店页面挂上去了，虽然还没几个人网购，但总觉得网上卖东西以后会成气候！@你 毕业第一晚怎么盘算？",
            },
        },
        replies = {
            {
                id = "rep_2008_cash",
                style_tag = "[实业现金]",
                style_tone = "orange",
                label = "硬核回应：先抓夜市现金流，现金在手心里不慌！",
                player_text = "行情越晃越要抓现金流！我先从南门实业小摊干起，每天现钱落袋，攒够第一桶金再去西街拿铺面。",
                reactions = {
                    { sender = "老周·南门", avatar_tag = "[老周]", avatar_tone = "amber", text = "说得在理！明天来找我拿二手铁板车，押金我给你免一半！" },
                    { sender = "班长·王磊", avatar_tag = "[班长]", avatar_tone = "blue", text = "牛啊！明晚全寝室去给你捧场，每人点两份加双蛋！" },
                },
                effects = { cash = 350, reputation = 8, mood = 6, npc_id = "lao_zhou", npc_rel = 8, world_float = "QQ群热议 · 口碑+8" },
                outcome_summary = "老同学纷纷预约捧场，老周赞你务实！现金 +¥350、声望 +8、老周好感 +8。",
                unlock_negotiation_id = "neg_2008_shop_partner",
            },
            {
                id = "rep_2008_ecomm",
                style_tag = "[网店探路]",
                style_tone = "blue",
                label = "前瞻押注：白天摆实业，晚上帮子杰测早期电商发货！",
                player_text = "线下赚快钱，线上囤经验！子杰你那网店别丢，回头我把南门爆款打包发快递，咱们两边同时试水。",
                reactions = {
                    { sender = "室友·周子杰", avatar_tag = "[子杰]", avatar_tone = "green", text = "太懂我了！我就差一个真懂供货和算账的合伙人，明天碰个头！" },
                    { sender = "同届·林晴", avatar_tag = "[同届]", avatar_tone = "purple", text = "你们要是上架我先下单当第一个好评买家！" },
                },
                effects = { reputation = 10, mood = 8, online_mult_delta = 0.08, npc_id = "zhou_zijie", npc_rel = 10, world_float = "早期电商萌芽 · 客流+8%" },
                outcome_summary = "提前点燃草根电商火种！声望 +10、线上客流 +0.08、周子杰好感 +10。",
            },
            {
                id = "rep_2008_hometown",
                style_tag = "[老乡互助]",
                style_tone = "green",
                label = "温暖拉群：把留城同学和老乡资源汇总成互助帖！",
                player_text = "刚毕业谁都不容易，我建个校内互助帖，租房信息、批发渠道、兼职机会大家互通有无，抱团熬过今年！",
                req_trait = "hometown_net",
                trait_bonus_text = "[老乡人脉加成] 额外获赠老乡批发价补贴 +¥400",
                reactions = {
                    { sender = "梅姐·老街", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "好孩子热心肠！你们同学来进货报我名字，统统按老客价！" },
                    { sender = "班长·王磊", avatar_tag = "[班长]", avatar_tone = "blue", text = "帖子已置顶加精！全年级都在转发你的互助表！" },
                },
                effects = { cash = 200, reputation = 12, mood = 10, npc_id = "mei_jie", npc_rel = 10, world_float = "校内精华帖 · 声望+12" },
                outcome_summary = "互助帖冲上校内热帖！声望 +12、心态 +10、梅姐好感 +10。",
            },
        },
    },

    -- 2. 2011 校内/QQ 移动前夜与电商爆发
    {
        id = "feed_2011_ecommerce",
        year_min = 2011,
        year_max = 2014,
        skin = "qq_bbs_2008",
        channel_title = "草根掌柜交流群 (112人)",
        channel_subtitle = "QQ 群消息 · 团购大战与第一代智能手机普及",
        messages = {
            {
                sender = "快递点·阿强",
                avatar_tag = "[快递]",
                avatar_tone = "orange",
                time = "22:05",
                text = "今年双十一差点把我小三轮压散架！以前一天收二十件，昨晚整整拉了三百单，连南门大叔大妈都开始装微信发语音了！",
            },
            {
                sender = "老城商铺·梅姐",
                avatar_tag = "[梅姐]",
                avatar_tone = "amber",
                time = "22:07",
                text = "团购网站地推天天来敲门，让我把 12 块的烤冷面打折到 6 块 9 冲销量，我都拿不准这是拉新还是白赔本。",
            },
            {
                sender = "室友·周子杰",
                avatar_tag = "[子杰]",
                avatar_tone = "green",
                time = "22:09",
                text = "千团大战都在烧补贴，咱们千万别盲目陪跑！@你 你看这波移动互联网前夜咱们该怎么切？",
            },
        },
        replies = {
            {
                id = "rep_2011_combo",
                style_tag = "[精明团购]",
                style_tone = "orange",
                label = "硬核算账：只上高毛利双人套餐做团购引流，绝不亏本甩单！",
                player_text = "单品打折肯定亏，咱们上“双蛋冷面+酸梅汤”双人引流套餐，借团购平台补贴白赚一批新客加好友！",
                req_trait = "frugal_master",
                trait_bonus_text = "[抠门账房加成] 套餐毛利拉满，额外进账 +¥600",
                reactions = {
                    { sender = "老城商铺·梅姐", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "哎哟这算盘打得太精了！我就照你这法子改菜单，再也不被地推忽悠了！" },
                    { sender = "快递点·阿强", avatar_tag = "[快递]", avatar_tone = "orange", text = "高！刚刷到你家团购券上架半小时就卖空 50 份！" },
                },
                effects = { cash = 800, reputation = 10, online_mult_delta = 0.08, world_float = "团购引流爆单 +¥800" },
                outcome_summary = "精明搭售白赚平台补贴！现金 +¥800、声望 +10、客流乘数 +0.08。",
            },
            {
                id = "rep_2011_wechat",
                style_tag = "[抢占移动]",
                style_tone = "blue",
                label = "抢先布局：在摊头挂出微信预订号，提前攒第一批移动熟客！",
                player_text = "别光靠平台导流，谁拿手机扫一下加好友，晚上不用排队直接来取！把流量握在自己手里。",
                reactions = {
                    { sender = "室友·周子杰", avatar_tag = "[子杰]", avatar_tone = "green", text = "绝了，这就是最早的移动端直连！我今晚就给你写个预约接单小页面！" },
                    { sender = "同届·苏念", avatar_tag = "[苏念]", avatar_tone = "purple", text = "我已经发朋友圈帮你们安利啦，好多同学问怎么加好友点单！" },
                },
                effects = { reputation = 12, mood = 8, online_mult_delta = 0.12, npc_id = "su_nian", npc_rel = 10, world_float = "移动端预订引爆 +12%" },
                outcome_summary = "抢占移动社交先机！声望 +12、线上客流 +0.12、苏念好感 +10。",
            },
            {
                id = "rep_2011_quality",
                style_tag = "[口碑护城河]",
                style_tone = "green",
                label = "晒出食材：发实拍图文承诺不降配料，用真诚打赢低价战！",
                player_text = "补贴迟早会停，口味不能塌！我刚拍了新鲜冷面和自熬酱料放群相册，货真价实欢迎街坊监督。",
                reactions = {
                    { sender = "老陈·网格", avatar_tag = "[老陈]", avatar_tone = "green", text = "就该这样！不搞虚假低价套路，明天夜市合规红榜给你加分！" },
                    { sender = "老城商铺·梅姐", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "真材实料走得最远，咱们老街招牌不能砸！" },
                },
                effects = { reputation = 14, mood = 8, npc_id = "lao_chen", npc_rel = 10, world_float = "真材实料好评 · 声望+14" },
                outcome_summary = "口碑护城河立竿见影！声望 +14、心态 +8、老陈好感 +10。",
            },
        },
    },

    -- 3. 2015 南门创业微信群
    {
        id = "feed_2015_wechat_startup",
        year_min = 2015,
        year_max = 2017,
        skin = "wechat_2015",
        channel_title = "南门创业咖啡微信群 (86)",
        channel_subtitle = "微信群 · 极光咖啡馆夜聊与双创热潮",
        messages = {
            {
                sender = "周子杰",
                avatar_tag = "[子杰]",
                avatar_tone = "blue",
                time = "21:40",
                text = "刚从极光咖啡馆出来，邻桌三拨人全在聊 O2O 颠覆传统餐饮，有人连铁板都没摸过就敢要两百万天使轮……",
            },
            {
                sender = "顾明川·星澜资本",
                avatar_tag = "[明川]",
                avatar_tone = "purple",
                time = "21:42",
                text = "PPT 造梦的泡沫很快会破，我反而更好奇真正把一碗面、一家店做出复购数据的实干团队。南门这边谁有真实日结数据？",
            },
            {
                sender = "林默",
                avatar_tag = "[林默]",
                avatar_tone = "green",
                time = "21:44",
                text = "我作证！前天大雨夜全街收摊，就 @你 家顶着雨棚给我留着热烤冷面，连扫码出餐速度都比连锁店快。",
            },
        },
        replies = {
            {
                id = "rep_2015_data",
                style_tag = "[硬核晒料]",
                style_tone = "blue",
                label = "直接甩出真实复购与毛利表，邀顾明川极光咖啡馆面谈！",
                player_text = "不画虚的：我们单日毛利 58%、熟客复购 42%，账本和原型都在手。顾总有空来极光咖啡馆，咱们按真实数据谈！",
                req_trait = "negotiator",
                trait_bonus_text = "[嘴替谈判手加成] 气场拉满，直接赢得顾明川深度约谈！",
                reactions = {
                    { sender = "顾明川·星澜资本", avatar_tag = "[明川]", avatar_tone = "purple", text = "难得见到报得出真实毛利和复购的年轻人！位置我留好了，随时来拆条款。" },
                    { sender = "周子杰", avatar_tag = "[子杰]", avatar_tone = "blue", text = "漂亮！我把代码原型打包好了，咱们这回腰杆挺直去谈！" },
                },
                effects = { reputation = 12, company_cash = 3000, npc_id = "gu_mingchuan", npc_rel = 12, world_float = "投资人青睐 · 声望+12" },
                outcome_summary = "真实经营数据震动创业群！声望 +12、公司意向金 +¥3,000、顾明川好感 +12。",
                unlock_negotiation_id = "neg_2015_cafe_termsheet",
            },
            {
                id = "rep_2015_warm",
                style_tag = "[烟火共鸣]",
                style_tone = "orange",
                label = "致谢林默与街坊：发一张铁板热气实拍，送出 20 份扫码加蛋券！",
                player_text = "谢林默捧场！搞创业也好摆摊也好，先对得起深夜饿肚子的赶路人。群里截屏今晚来摊上，免费加一颗溏心蛋！",
                reactions = {
                    { sender = "林默", avatar_tag = "[林默]", avatar_tone = "green", text = "刚下班正在路上，马上到！顺便帮你把点单小程序缓存 bug 优化了。" },
                    { sender = "苏念", avatar_tag = "[苏念]", avatar_tone = "amber", text = "真好，还是南门熟悉的那盏灯！帮我留一份少辣多醋呀。" },
                },
                effects = { cash = 450, reputation = 14, mood = 10, online_mult_delta = 0.08, npc_id = "lin_mo", npc_rel = 12, world_float = "群发福利爆单 +¥450" },
                outcome_summary = "一张热气腾腾的铁板照刷屏朋友圈！现金 +¥450、声望 +14、林默好感 +12。",
            },
            {
                id = "rep_2015_meme",
                style_tag = "[玩梗引流]",
                style_tone = "purple",
                label = "自嘲玩梗：“别人靠 BP 融资，我靠刷甜面酱融资！”",
                player_text = "什么叫高频刚需？半夜十一点写完代码闻到烤冷面香才是真刚需！欢迎各位 CEO 来我摊上边撸串边聊估值！",
                reactions = {
                    { sender = "周子杰", avatar_tag = "[子杰]", avatar_tone = "blue", text = "哈哈哈哈全群都在转发你这句！隔壁孵化楼好几个团队说下楼团建！" },
                    { sender = "顾明川·星澜资本", avatar_tag = "[明川]", avatar_tone = "purple", text = "幽默且清醒，这波免费公关比砸五万广告管用。" },
                },
                effects = { cash = 600, reputation = 12, mood = 9, world_float = "玩梗出圈 +¥600" },
                outcome_summary = "金句在创业圈疯传，孵化楼团建客流涌来！现金 +¥600、声望 +12、心态 +9。",
            },
        },
    },

    -- 4. 2018 短视频热评区
    {
        id = "feed_2018_viral_comment",
        year_min = 2018,
        year_max = 2019,
        skin = "groupbuy_2020",
        channel_title = "同城热榜 · #南门烤冷面爆单# 热评区",
        channel_subtitle = "短视频评论区 · 播放 48.6万 · 点赞 3.2万",
        messages = {
            {
                sender = "探店博主·阿柒",
                avatar_tag = "[阿柒]",
                avatar_tone = "orange",
                time = "18分钟前",
                text = "家人们谁懂啊！三年前的毕业生在大学南门把冷面摊做成了霓虹打卡点，这焦香翻面手速我拍三条直接冲上同城榜三！",
            },
            {
                sender = "热评网友·键盘侠老K",
                avatar_tag = "[质疑]",
                avatar_tone = "red",
                time = "12分钟前",
                text = "呵呵，又是花钱买探店脚本吧？排队全请的托儿？坐等涨价割韭菜，这种网红摊撑不过三个月！",
            },
            {
                sender = "同城吃货·小圆",
                avatar_tag = "[熟客]",
                avatar_tone = "green",
                time = "5分钟前",
                text = "楼上别张口就来！我从 2015 年他推二手车吃到现在，从来没偷工减料。老板快出来回一句，别让黑评带偏了！",
            },
        },
        replies = {
            {
                id = "rep_2018_transparent",
                style_tag = "[硬核晒料]",
                style_tone = "orange",
                label = "置顶晒出当日进货票据与原价菜单，邀质疑网友免单试吃！",
                player_text = "谢各位监督！没花一分钱买通稿，今天进货单和三年未涨的原味价目表直接置顶！质疑的哥们今晚来摊前我请客，不好吃当场退双倍！",
                reactions = {
                    { sender = "同城吃货·小圆", avatar_tag = "[熟客]", avatar_tone = "green", text = "哇老板太刚太敞亮了！这条回应直接被顶到 1.2 万赞！" },
                    { sender = "探店博主·阿柒", avatar_tag = "[阿柒]", avatar_tone = "orange", text = "绝杀！这波真实回应比原视频播放还猛，滨江直播仓那边 MCN 都来找你谈合作了！" },
                },
                effects = { cash = 1200, reputation = 18, online_mult_delta = 0.14, npc_id = "a_qi", npc_rel = 12, world_float = "置顶反杀热搜 +¥1,200" },
                outcome_summary = "硬核晒票据逆转热评，播放冲破百万！现金 +¥1,200、声望 +18、线上客流 +0.14。",
                unlock_negotiation_id = "neg_2018_mcn_split",
            },
            {
                id = "rep_2018_meme",
                style_tag = "[玩梗接招]",
                style_tone = "purple",
                label = "高情商幽默接梗：“托儿请不起，冷面管够，欢迎带尺来量厚度！”",
                player_text = "请托儿那预算我还不如多进两箱鸡蛋呢！今晚来排队的兄弟报暗号“键盘侠推荐”，免费多刷一勺秘制蒜蓉辣酱！",
                req_trait = "negotiator",
                trait_bonus_text = "[嘴替谈判手加成] 评论区全员玩梗打卡，声望额外 +8！",
                reactions = {
                    { sender = "热评网友·键盘侠老K", avatar_tag = "[质疑]", avatar_tone = "blue", text = "行吧，冲你这句不玻璃心，明晚下班我真去尝尝，不好吃我还来评！" },
                    { sender = "路人·熬夜冠军", avatar_tag = "[网友]", avatar_tone = "amber", text = "哈哈哈哈已笑疯，今晚就去对暗号蹭蒜蓉辣酱！" },
                },
                effects = { cash = 950, reputation = 16, mood = 10, online_mult_delta = 0.12, world_float = "暗号打卡刷屏 · 声望+16" },
                outcome_summary = "高情商化黑为粉，全城跑来对暗号打卡！现金 +¥950、声望 +16、心态 +10。",
            },
            {
                id = "rep_2018_steady",
                style_tag = "[稳扎稳打]",
                style_tone = "green",
                label = "理性限流提醒：呼吁大家错峰到店，绝不因爆红降低出餐品质！",
                player_text = "感谢阿柒和老街坊！小摊人手有限，大家千万别大老远白排队，可以先小窗预约错峰取餐，每一份我都照旧慢火煎焦香。",
                reactions = {
                    { sender = "同城吃货·小圆", avatar_tag = "[熟客]", avatar_tone = "green", text = "劝退排队的老板才是真良心！好感度直接拉满！" },
                    { sender = "老陈·网格", avatar_tag = "[老陈]", avatar_tone = "green", text = "有序错峰不堵路口，街道办都点名表扬你这格局！" },
                },
                effects = { reputation = 15, mood = 10, npc_id = "lao_chen", npc_rel = 10, world_float = "良心错峰获赞 · 声望+15" },
                outcome_summary = "反其道劝退盲目排队赢得满屏好感！声望 +15、心态 +10、老陈好感 +10。",
            },
        },
    },

    -- 5. 2020 社区保供接龙群
    {
        id = "feed_2020_groupbuy",
        year_min = 2020,
        year_max = 2022,
        skin = "groupbuy_2020",
        channel_title = "老城西区保供互助接龙群 (218)",
        channel_subtitle = "社区接龙 · 今日保供蔬菜与熟食包调度",
        messages = {
            {
                sender = "老陈·网格长",
                avatar_tag = "[老陈]",
                avatar_tone = "green",
                time = "09:12",
                text = "各位邻居别慌！西口便民保供棚已经搭好，3 号楼有几位独居老人不会手机抢菜，哪家商户今天能搭手匀出 20 份平价热食？",
            },
            {
                sender = "3号楼·张阿姨",
                avatar_tag = "[街坊]",
                avatar_tone = "amber",
                time = "09:14",
                text = "外面生鲜都涨翻倍了，孩子还在外地回不来，能按平时价买到热乎饭菜我们就谢天谢地了！",
            },
            {
                sender = "梅姐·老街",
                avatar_tag = "[梅姐]",
                avatar_tone = "orange",
                time = "09:15",
                text = "我这边存货紧，但可以匀两袋面粉出来！@你 咱们合伙把今天老城西区的保供接龙顶上吧？",
            },
        },
        replies = {
            {
                id = "rep_2020_relay",
                style_tag = "[暖心接龙]",
                style_tone = "orange",
                label = "立刻发起平价接龙：承诺原价不涨一分，3 号楼独居老人免费送！",
                player_text = "#接龙 1. 我先认领 30 份平价保供热食套餐，原价不涨！3 号楼 5 位独居老人的饭算我请，中午 12 点前准时放西口驿站！",
                reactions = {
                    { sender = "3号楼·张阿姨", avatar_tag = "[街坊]", avatar_tone = "amber", text = "眼眶都湿了！好孩子以后生意一定红火一辈子，全楼邻居都记着你的恩！" },
                    { sender = "老陈·网格长", avatar_tag = "[老陈]", avatar_tone = "green", text = "已为你开具社区保供绿色通行证，西区冷链车队下午过来，你去把平价运费也谈下来！" },
                },
                effects = { cash = 800, reputation = 22, mood = 14, online_mult_delta = 0.14, npc_id = "lao_chen", npc_rel = 15, world_float = "社区保供接龙 · 声望+22" },
                outcome_summary = "全群刷屏点赞，解锁长期社区私域复购！现金 +¥800、声望 +22、心态 +14。",
                unlock_negotiation_id = "neg_2020_supply_pricing",
            },
            {
                id = "rep_2020_group_pool",
                style_tag = "[精算集采]",
                style_tone = "blue",
                label = "组织百户拼单直采，透明公示进价+1元打包费！",
                player_text = "我来做透明账本团长：满 100 户直接叫城郊冷链平价发车，进价全公开，每单只收 ¥1 包装配送费，既不赔本也能把价格打下来！",
                req_trait = "frugal_master",
                trait_bonus_text = "[抠门账房加成] 透明集采零损耗，额外结余补贴 +¥900！",
                reactions = {
                    { sender = "梅姐·老街", avatar_tag = "[梅姐]", avatar_tone = "orange", text = "有你管账我最放心！十分钟就接满 120 户了！" },
                    { sender = "5号楼·李大哥", avatar_tag = "[街坊]", avatar_tone = "blue", text = "透明账本看得心里踏实，以后买菜点餐都认准你家驿站！" },
                },
                effects = { cash = 1500, reputation = 18, mood = 10, online_mult_delta = 0.12, world_float = "百户透明集采 +¥1,500" },
                outcome_summary = "透明账本迅速拉满百户拼单！现金 +¥1,500、声望 +18、线上复购 +0.12。",
            },
            {
                id = "rep_2020_night_shift",
                style_tag = "[深夜热餐]",
                style_tone = "green",
                label = "专攻夜间值守人员热食补给，错峰出餐保体力！",
                player_text = "白天我留给商超配菜，晚上十点后我专给执勤卡口、快递骑手和加班邻居留一炉热烤冷面，不让大家吃冷盒饭。",
                req_trait = "night_owl",
                trait_bonus_text = "[铁胃夜猫加成] 熬夜出餐不损体力，口碑额外爆发！",
                reactions = {
                    { sender = "快递骑手·小赵", avatar_tag = "[骑手]", avatar_tone = "amber", text = "太感动了老板！我们跑夜班的兄弟全把你家定位收藏了！" },
                    { sender = "老陈·网格长", avatar_tag = "[老陈]", avatar_tone = "green", text = "深夜这盏灯比啥都暖人，辛苦你了！" },
                },
                effects = { cash = 1100, reputation = 18, mood = 12, world_float = "深夜保供暖心 +¥1,100" },
                outcome_summary = "骑手与执勤群口口相传，夜间订单稳定飙升！现金 +¥1,100、声望 +18、心态 +12。",
            },
        },
    },

    -- 6. 2023 AI 超级个体圈
    {
        id = "feed_2023_ai_opc",
        year_min = 2023,
        year_max = 2023,
        skin = "ai_circle_2024",
        channel_title = "AI 超级个体实战圈 · 晚间动态",
        channel_subtitle = "OPC 社区 · 一人公司 + 智能体出海热议",
        messages = {
            {
                sender = "陆志远·出海顾问",
                avatar_tag = "[志远]",
                avatar_tone = "blue",
                time = "23:10",
                text = "2023 年资本不再给百人草台班子撒钱，但昨天硅谷一个 1 人 AI 工具刚做到月入 4 万美金。懂实体痛点 + 会用 Agent 提效的超级个体正在起飞！",
            },
            {
                sender = "周子杰",
                avatar_tag = "[子杰]",
                avatar_tone = "green",
                time = "23:12",
                text = "刚用大模型把咱们的门店排班、进货预测和英文落地页一夜跑通了！以前要养五个人的活，现在一台算力终端就搞定。",
            },
            {
                sender = "顾明川·智算基金",
                avatar_tag = "[明川]",
                avatar_tone = "purple",
                time = "23:15",
                text = "听说南门这边要把街头餐饮经验做成 AI SaaS？星云广场明天有算力闭门会，带子杰来谈算力包。",
            },
        },
        replies = {
            {
                id = "rep_2023_ship",
                style_tag = "[极速发布]",
                style_tone = "blue",
                label = "晒出一人公司真实 MRR 与开源工作流，直接约战算力谈判！",
                player_text = "与其天天转发大模型新闻，不如直接晒交付：我们的轻量餐饮+私域 AI 助手已跑通 38 家付费小店！明天星云广场见，算力别拿闲时卡糊弄我。",
                req_trait = "tech_geek",
                trait_bonus_text = "[极客斜杠加成] 帖子冲上开发者热榜，海外付费试单直接涌入！",
                reactions = {
                    { sender = "陆志远·出海顾问", avatar_tag = "[志远]", avatar_tone = "blue", text = "漂亮！我就爱看拿真实付费用户说话的独立开发者，海外分销渠道我立刻给你接上！" },
                    { sender = "顾明川·智算基金", avatar_tag = "[明川]", avatar_tone = "purple", text = "行家说话直白，明天留好正席，咱们真刀真枪把算力和股权谈清楚。" },
                },
                effects = { cash = 2200, company_cash = 6000, reputation = 18, npc_id = "lu_zhiyuan", npc_rel = 12, world_float = "OPC出海爆火 +¥6,000公司金" },
                outcome_summary = "实战帖在 AI 圈刷屏！现金 +¥2,200、公司资金 +¥6,000、声望 +18。",
                unlock_negotiation_id = "neg_2023_ai_compute",
            },
            {
                id = "rep_2023_offline_ai",
                style_tag = "[实体赋能]",
                style_tone = "orange",
                label = "分享心得：“AI 不是取代烟火气，而是让小店老板少熬夜多陪家人！”",
                player_text = "再强的模型也烤不出铁板焦香味，但 AI 帮我把备货损耗砍了一半、省下两小时对账时间。科技落地，就该服务普通手艺人！",
                reactions = {
                    { sender = "梅姐·老街", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "你给我装的那个语音记账小工具太好使了，我这岁数动动嘴就能对清每天赚多少！" },
                    { sender = "苏念", avatar_tag = "[苏念]", avatar_tone = "purple", text = "看到你既没丢掉温度又走在时代前面，真的很为你骄傲。" },
                },
                effects = { cash = 1600, reputation = 16, mood = 12, online_mult_delta = 0.12, npc_id = "su_nian", npc_rel = 10, world_float = "温度科技获赞 · 声望+16" },
                outcome_summary = "真实有温度的观点引发全圈转发！现金 +¥1,600、声望 +16、心态 +12。",
            },
            {
                id = "rep_2023_lean",
                style_tag = "[极简降本]",
                style_tone = "green",
                label = "算清 Token 成本账：坚持轻资产高毛利，绝不盲目堆 GPU！",
                player_text = "别被算力焦虑割韭菜！我们小团队先做垂直场景微调，把单次调用成本压到几厘钱，每一分营收都是纯利润。",
                req_trait = "frugal_master",
                trait_bonus_text = "[抠门账房加成] 降本增效立竿见影，公司账面节余 +¥4,500！",
                reactions = {
                    { sender = "周子杰", avatar_tag = "[子杰]", avatar_tone = "green", text = "赞成！少花冤枉钱就是多留半年跑道，咱们稳扎稳打！" },
                    { sender = "陆志远·出海顾问", avatar_tag = "[志远]", avatar_tone = "blue", text = "2023 年活得最滋润的，就是你们这种零负债高毛利的精悍团队。" },
                },
                effects = { cash = 1200, company_cash = 4000, reputation = 14, mood = 8, world_float = "极简高毛利 +¥4,000公司金" },
                outcome_summary = "精算架构赢得圈内一致认可！现金 +¥1,200、公司资金 +¥4,000、声望 +14。",
            },
        },
    },

    -- 7. 2024 AI 毕业开局 / 超级个体出海动态
    {
        id = "feed_2024_ai_grad",
        year_min = 2024,
        year_max = 2029,
        skin = "ai_circle_2024",
        channel_title = "2024 毕业超级个体 & 跨境出海圈",
        channel_subtitle = "Agent 动态 · 理性就业与一人全球化切口",
        messages = {
            {
                sender = "同届·阿辰",
                avatar_tag = "[同届]",
                avatar_tone = "blue",
                time = "20:08",
                text = "投了八十份简历才换来两场面试，2024 届真是把地狱难度拉满了……但看到有人用 AI 工具做跨境小众商品，一个人也能月入过万。",
            },
            {
                sender = "陆志远·出海港",
                avatar_tag = "[志远]",
                avatar_tone = "amber",
                time = "20:10",
                text = "别再用十年前的卷简历思路硬撞墙了！滨江出海港这周刚开了轻资产跨境工位，带真实产品或服务来，哪怕只有一个人也能接全球单。",
            },
            {
                sender = "老周·南门",
                avatar_tag = "[老周]",
                avatar_tone = "green",
                time = "20:12",
                text = "不管哪一年毕业，先让自己手里的现金流转起来最重要！南门烟火摊和 AI 工作室不冲突，白天写 Agent 晚上守炉火照样风光！",
            },
        },
        replies = {
            {
                id = "rep_2024_global",
                style_tag = "[一人出海]",
                style_tone = "blue",
                label = "硬核立 Flag：线上做 AI 轻产品收美金，线下扎根街区稳底盘！",
                player_text = "不做单一路径的赌徒：我用 AI 工具跑通海外细分需求，同时把南门实体店做成现金流锚点，进可攻退可守！",
                reactions = {
                    { sender = "陆志远·出海港", avatar_tag = "[志远]", avatar_tone = "amber", text = "这才是 2024 届最清醒的生存模型！东区出海港给你留了免租演示台！" },
                    { sender = "同届·阿辰", avatar_tag = "[同届]", avatar_tone = "blue", text = "听完瞬间不焦虑了！哥们带我一起研究下跨境小工具吧！" },
                },
                effects = { cash = 1800, company_cash = 5000, reputation = 16, mood = 12, npc_id = "lu_zhiyuan", npc_rel = 12, world_float = "双轨出海启动 +¥5,000" },
                outcome_summary = "清醒的双轨模型赢得满屏共鸣！现金 +¥1,800、公司资金 +¥5,000、声望 +16。",
            },
            {
                id = "rep_2024_community",
                style_tag = "[实战分享]",
                style_tone = "orange",
                label = "开源自己的求生工具箱，帮迷茫同届一起找第一笔正现金流！",
                player_text = "别光emo，我把自己整理的摆摊成本表 + AI 自动获客脚本全公开在圈里了。每个人都能先赚到属于自己的第一笔 ¥1,000！",
                reactions = {
                    { sender = "同届·阿辰", avatar_tag = "[同届]", avatar_tone = "blue", text = "收藏转发破三千了！你简直是 2024 届的赛博点灯人！" },
                    { sender = "老周·南门", avatar_tag = "[老周]", avatar_tone = "green", text = "好样的！自己撑伞还能顺手拉别人一把，福气在后头！" },
                },
                effects = { cash = 1200, reputation = 20, mood = 12, online_mult_delta = 0.12, world_float = "开源工具箱刷屏 · 声望+20" },
                outcome_summary = "开源工具箱引爆口碑，带来大量自然咨询单！现金 +¥1,200、声望 +20、客流 +0.12。",
            },
            {
                id = "rep_2024_chill",
                style_tag = "[反内卷]",
                style_tone = "green",
                label = "松弛宣言：先把睡眠、健康和烟火气保住，慢就是快！",
                player_text = "越是变化快的年份越不能把自己熬废。我先按自己节奏经营好一间小店、跑稳一套工作流，身体和心态才是最大的复利。",
                reactions = {
                    { sender = "苏念", avatar_tag = "[苏念]", avatar_tone = "purple", text = "特别赞成！别忘了常去西区老城散步休养，慢慢走反而走得最远。" },
                    { sender = "老周·南门", avatar_tag = "[老周]", avatar_tone = "green", text = "活明白了！健康活着赚钱，比啥风口都强。" },
                },
                effects = { cash = 800, reputation = 12, mood = 16, health = 10, world_float = "反内卷护航 · 健康+10" },
                outcome_summary = "拒绝精神内耗，状态全面回暖！现金 +¥800、心态 +16、健康 +10。",
            },
        },
    },

    -- 8. 2030 近未来重逢动态
    {
        id = "feed_2030_future_reunion",
        year_min = 2030,
        year_max = 2035,
        skin = "ai_circle_2024",
        channel_title = "南门故人重逢群 · 2030 纪事",
        channel_subtitle = "全息通讯 · 从青涩毕业到从容掌舵",
        messages = {
            {
                sender = "苏念",
                avatar_tag = "[苏念]",
                avatar_tone = "purple",
                time = "19:50",
                text = "刚才路过大学南门，当年的红砖拱门还在，只是街道两旁多了无人配送车和全息灯幕。翻出毕业那晚的旧合影，突然好感慨。",
            },
            {
                sender = "周子杰",
                avatar_tag = "[子杰]",
                avatar_tone = "blue",
                time = "19:52",
                text = "回头看当年在极光咖啡馆熬夜改方案、在孵化楼抢修 Bug 的日子，哪一关没踩过坑？好在咱们谁都没认输。",
            },
            {
                sender = "老周·南门",
                avatar_tag = "[老周]",
                avatar_tone = "amber",
                time = "19:55",
                text = "我退休啦！但老街那辆铁板车还留着给年轻毕业生当纪念。@你 走到 2030 年，最想对当年刚迈出校门的自己说句啥？",
            },
        },
        replies = {
            {
                id = "rep_2030_mentorship",
                style_tag = "[薪火相传]",
                style_tone = "orange",
                label = "设立“南门首车基金”：资助今年刚毕业的年轻人迈出第一步！",
                player_text = "我想对当年的自己说：谢谢你没放弃！也想在南门设个免息启动小基金，让每个犹豫的毕业生都有辆属于自己的“第一辆车”。",
                reactions = {
                    { sender = "老周·南门", avatar_tag = "[老周]", avatar_tone = "amber", text = "老头子看得眼热！这才是咱们南门最体面的传承！" },
                    { sender = "苏念", avatar_tag = "[苏念]", avatar_tone = "purple", text = "我也认捐一份！纪念碑前的新一代毕业生一定会记住这束光。" },
                },
                effects = { reputation = 25, mood = 18, npc_id = "su_nian", npc_rel = 15, world_float = "南门首车基金 · 声望+25" },
                outcome_summary = "薪火相传写入南门纪念碑！声望 +25、心态 +18、苏念好感 +15。",
            },
            {
                id = "rep_2030_toast",
                style_tag = "[老友重聚]",
                style_tone = "blue",
                label = "发起今夜老街烤冷面重聚局：无论成败，所有人我请客！",
                player_text = "别光在全息屏里感慨了！今晚八点南门老地方，铁板我还亲自掌勺，老周、子杰、苏念、梅姐、林默一个都不许缺席！",
                reactions = {
                    { sender = "周子杰", avatar_tag = "[子杰]", avatar_tone = "blue", text = "立刻打无人车过来！我带两箱精酿，今夜不谈 KPI 只谈青春！" },
                    { sender = "林默", avatar_tag = "[林默]", avatar_tone = "green", text = "一定到！我还是点双蛋多醋，谢谢你那年雨夜给我留的灯。" },
                },
                effects = { cash = 3000, reputation = 18, mood = 20, parents_rel = 10, world_float = "老街故人重聚 · 心态+20" },
                outcome_summary = "老友齐聚重燃烟火，街区客流与祝福齐飞！现金 +¥3,000、声望 +18、心态 +20。",
            },
            {
                id = "rep_2030_next",
                style_tag = "[再赴山海]",
                style_tone = "green",
                label = "致敬未来：晒出新十年蓝图，人生下半场才刚刚开篇！",
                player_text = "当年以为毕业那年是最难的，走过来才发现每一次风浪都在托举我们。2030 不是终点，下一个十年咱们继续折腾！",
                reactions = {
                    { sender = "陆志远·出海港", avatar_tag = "[志远]", avatar_tone = "blue", text = "霸气！新十年的海外版图，咱们并肩再开一局！" },
                    { sender = "苏念", avatar_tag = "[苏念]", avatar_tone = "purple", text = "少年心气从未老去，祝我们 2035 碑前再相逢！" },
                },
                effects = { company_cash = 15000, reputation = 20, mood = 16, world_float = "新十年启航 +¥1.5万公司金" },
                outcome_summary = "格局全开赢得伙伴力挺！公司资金 +¥15,000、声望 +20、心态 +16。",
            },
        },
    },

    -- 9. 出身专属事件：家人催稳家族群聊（family_shop / student_loan 优先，亦可通用触发）
    {
        id = "feed_origin_family_pressure",
        year_min = 2008,
        year_max = 2035,
        origin_backgrounds = { "family_shop", "student_loan" },
        skin = nil, -- 动态跟随当前年份皮肤！
        channel_title = "相亲相爱一家人 (9)",
        channel_subtitle = "家族群 · 父母与亲戚关切你的“稳妥出路”",
        messages = {
            {
                sender = "妈妈",
                avatar_tag = "[妈妈]",
                avatar_tone = "amber",
                time = "19:22",
                text = "刚听你二姨说，隔壁表哥考上县城事业编了，朝九晚五还包食堂。你在外头摆摊创业又累又没底，家里铺子和关系都给你留着呢，要不别折腾了？",
            },
            {
                sender = "二姨",
                avatar_tag = "[二姨]",
                avatar_tone = "orange",
                time = "19:24",
                text = "[转发链接：稳定工作才是年轻人最好的退路] 孩子听劝，外面风大浪急，平平安安领死工资多省心呀。",
            },
            {
                sender = "爸爸",
                avatar_tag = "[爸爸]",
                avatar_tone = "blue",
                time = "19:26",
                text = "你妈也是心疼你熬夜吃苦。你要真有自己的盘算，就给家里亮个实底，别让我们整天悬着心。",
            },
        },
        replies = {
            {
                id = "rep_fam_proof",
                style_tag = "[晒账安亲]",
                style_tone = "green",
                label = "发一张清晰日结流水与给爸妈转的过节红包，用成绩说话！",
                player_text = "爸妈放心！这是我这周实打实的流水账单，绝不是瞎折腾。顺手给二老买了水果礼盒，周末有空我回老城陪你们吃饭！",
                reactions = {
                    { sender = "爸爸", avatar_tag = "[爸爸]", avatar_tone = "blue", text = "哟，账目清清爽爽比我当年开老铺还利落！行，爸支持你干，缺周转随时开口！" },
                    { sender = "妈妈", avatar_tag = "[妈妈]", avatar_tone = "amber", text = "只要别熬坏身子就行！水果别乱花钱，妈明天给你炖汤带去！" },
                },
                effects = { cash = 600, parents_rel = 14, mood = 10, reputation = 6, world_float = "父母放心支持 · 亲情+14" },
                outcome_summary = "用实绩化解家人担忧，爸爸还悄悄转了支持金！现金 +¥600、亲情 +14、心态 +10。",
            },
            {
                id = "rep_fam_firm",
                style_tag = "[坚定自我]",
                style_tone = "orange",
                label = "温和而坚定：感谢二姨关心，但我想亲手试试这辈子不留遗憾！",
                player_text = "谢谢二姨操心，表哥的路适合他，但毕业那晚我就发过誓要靠自己闯出一条路。给我一年时间，干不成我认账，干成了我带全家享福！",
                req_trait = "student_loan",
                trait_bonus_text = "[小镇做题家加成] 逆风抗压心态拉满，斗志与声望双涨！",
                reactions = {
                    { sender = "爸爸", avatar_tag = "[爸爸]", avatar_tone = "blue", text = "有骨气！年轻人就得敢拼这一回，家里永远是你的后盾。" },
                    { sender = "二姨", avatar_tag = "[二姨]", avatar_tone = "orange", text = "行行行，孩子有主见是好事，等你店做大了二姨去捧场！" },
                },
                effects = { reputation = 12, mood = 14, parents_rel = 6, world_float = "守住本心 · 心态+14" },
                outcome_summary = "有礼有节立住边界，赢得全家尊重！声望 +12、心态 +14、亲情 +6。",
            },
            {
                id = "rep_fam_leverage",
                style_tag = "[整合家业]",
                style_tone = "blue",
                label = "巧借老铺经验：向爸妈请教进货议价窍门，把催稳变成助攻！",
                player_text = "爸，我正缺个懂货的老行家参谋呢！咱城郊老铺干了二十年，进货渠道和看人眼光您最毒，教教我怎么防房东和供应商坑！",
                req_trait = "family_shop",
                trait_bonus_text = "[城郊老铺加成] 爸爸倾囊相授进货老渠道，直接省出 ¥1,000！",
                reactions = {
                    { sender = "爸爸", avatar_tag = "[爸爸]", avatar_tone = "blue", text = "哈哈算你问对人了！我这就把几个二十年老批发商电话推给你，报我名号直接拿底价！" },
                    { sender = "妈妈", avatar_tag = "[妈妈]", avatar_tone = "amber", text = "你爸乐得合不拢嘴，终于觉得自己手艺有人接班了！" },
                },
                effects = { cash = 800, parents_rel = 16, mood = 10, world_float = "老铺渠道助攻 +¥800" },
                outcome_summary = "化压力为助力，爸妈成了你的最强军师！现金 +¥800、亲情 +16、心态 +10。",
            },
        },
    },

    -- 10. 房东微信涨租消息（跨城漂泊者 / 全年代通用，直连售楼处/房东博弈谈判！）
    {
        id = "feed_landlord_rent_hike",
        year_min = 2008,
        year_max = 2035,
        origin_backgrounds = { "drifter" },
        skin = nil, -- 动态跟随当前年份皮肤！
        channel_title = "老城联营商铺 · 梅姐 (私聊)",
        channel_subtitle = "租约到期提醒 · 物业突发涨租通知",
        messages = {
            {
                sender = "梅姐",
                avatar_tag = "[梅姐]",
                avatar_tone = "red",
                time = "22:31",
                text = "弟，咱俩联营这间临街铺下周到期，物业说地铁一响整片都在涨，下季续约要加 25%，还逼着签 1.5 倍转供电。",
            },
            {
                sender = "梅姐",
                avatar_tag = "[梅姐]",
                avatar_tone = "red",
                time = "22:32",
                text = "外卖抽成又扒一层皮，闺女读研花钱紧，要是谈不下来，下月分摊姐也真扛不住了。",
            },
            {
                sender = "室友·周子杰",
                avatar_tag = "[提示]",
                avatar_tone = "blue",
                time = "22:34",
                text = "（小窗私信）别急着答应涨租！我刚路过西区，隔壁空了三间铺子根本租不出去，物业纯属诈梅姐！明天去铺里跟她联手反杀！",
            },
        },
        replies = {
            {
                id = "rep_rent_confront",
                style_tag = "[硬气约谈]",
                style_tone = "orange",
                label = "晒出隔壁三间空铺照片，约梅姐明天联手去物业拍桌！",
                player_text = "梅姐别慌，我刚拍了隔壁三间招租空铺，租金比咱还低一成！明天我去铺里找你，咱俩联手跟物业算清这笔账，涨 25% 门都没有。",
                reactions = {
                    { sender = "梅姐", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "好家伙，物业那个老滑头纯拿我当冤大头！明天你一早过来，姐跟你一起拍桌子！" },
                    { sender = "室友·周子杰", avatar_tag = "[子杰]", avatar_tone = "blue", text = "干得漂亮！拿着空置率照片和直供电规定，把霸王条全划了！" },
                },
                effects = { cash = 400, reputation = 10, mood = 10, world_float = "击破涨租诈唬 · 心态+10" },
                outcome_summary = "用空置率铁证稳住梅姐，解锁老城联营谈判局！现金 +¥400、声望 +10、心态 +10。",
                unlock_negotiation_id = "neg_housing_rent_battle",
            },
            {
                id = "rep_rent_save_buy",
                style_tag = "[攒钱置业]",
                style_tone = "blue",
                label = "先稳住过渡期，顺势盘算攒首付买自己的铺与房！",
                player_text = "梅姐别上火，这季度咱先压个小幅过渡，顺便把老城小户型盯紧——迟早把交物业的钱变成自己的月供！",
                reactions = {
                    { sender = "梅姐", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "说得在理！有自己产权才不受二房东窝囊气，加油弟！" },
                    { sender = "老周·南门", avatar_tag = "[老周]", avatar_tone = "green", text = "对头！手里有套自己的小窝，在这个城市才算真正扎根。" },
                },
                effects = { cash = 300, reputation = 8, mood = 12, world_float = "立志安家 · 心态+12" },
                outcome_summary = "稳住过渡期并点亮安家斗志！现金 +¥300、声望 +8、心态 +12。",
            },
            {
                id = "rep_rent_hometown",
                style_tag = "[以退为进]",
                style_tone = "green",
                label = "亮出老乡备选铺位，让梅姐放话搬走直接吓怂物业！",
                player_text = "梅姐直接跟物业摊牌：老乡那边空着一间临街铺租金还便宜三百，敢涨价咱俩明晚就搬设备！",
                req_trait = "hometown_net",
                trait_bonus_text = "[老乡人脉加成] 物业当场认怂免涨租，净省 ¥600！",
                reactions = {
                    { sender = "梅姐", avatar_tag = "[梅姐]", avatar_tone = "amber", text = "哈哈哈哈物业听完立马改口说老租客免涨了！弟你这招太解气！" },
                    { sender = "室友·周子杰", avatar_tag = "[子杰]", avatar_tone = "blue", text = "笑死，三句话省出一整个月水电费，真有你的！" },
                },
                effects = { cash = 650, reputation = 10, mood = 12, world_float = "以退为进免涨租 +¥650" },
                outcome_summary = "以退为进秒杀涨租威胁！净省现金 +¥650、声望 +10、心态 +12。",
            },
        },
    },
}

-- ============================================================================
-- 查询与选剧工具函数
-- ============================================================================

---@param id string
---@return table|nil
function M.GetNegotiationById(id)
    for _, sc in ipairs(M.NEGOTIATIONS) do
        if sc.id == id then
            return sc
        end
    end
    return nil
end

---@param id string
---@return table|nil
function M.GetPhoneFeedById(id)
    for _, fd in ipairs(M.PHONE_FEEDS) do
        if fd.id == id then
            return fd
        end
    end
    return nil
end

---@param state table|nil
---@return table<string, any>
local function getHistoryTable(state)
    if type(state) ~= "table" then
        return {}
    end
    if type(state.narrative_history) ~= "table" then
        state.narrative_history = {}
    end
    return state.narrative_history
end

--- 判断剧本是否已体验过
---@param state table|nil
---@param narrativeId string
---@return boolean
function M.IsCompleted(state, narrativeId)
    if type(state) ~= "table" or type(state.narrative_history) ~= "table" then
        return false
    end
    return state.narrative_history[narrativeId] ~= nil
end

--- 判断某手机群聊是否适合当前玩家年代与出身
---@param feed table
---@param state table|nil
---@return integer score 0 表示不匹配当前年代/出身，越大优先级越高
local function scoreFeedForState(feed, state)
    local year = math.floor(tonumber(state and state.year) or 2015)
    local yMin = tonumber(feed.year_min) or 2008
    local yMax = tonumber(feed.year_max) or 2035
    if year < yMin or year > yMax then
        return 0
    end
    local score = 10
    -- 年代精准区间优先（区间越窄越贴合当前年份）
    if (yMax - yMin) <= 3 then
        score = score + 18
    elseif (yMax - yMin) <= 6 then
        score = score + 10
    end
    -- 出身专属事件加成
    if type(feed.origin_backgrounds) == "table" and #feed.origin_backgrounds > 0 then
        local matched = false
        for _, bg in ipairs(feed.origin_backgrounds) do
            if M.PlayerHasTraitOrBg(state, bg) then
                matched = true
                break
            end
        end
        if matched then
            score = score + 22
        else
            -- 非该出身时仅作为后备通用群聊，降低优先级
            score = score - 4
        end
    end
    return score
end

--- 统计当前年代/出身下未读的手机群聊条数（用于 HUD [消息·新] 高亮）
---@param state table|nil
---@return integer
function M.CountUnreadFeeds(state)
    local count = 0
    for _, fd in ipairs(M.PHONE_FEEDS) do
        local sc = scoreFeedForState(fd, state)
        if sc >= 14 and not M.IsCompleted(state, fd.id) then
            count = count + 1
        end
    end
    return count
end

--- 挑选当前最契合的手机群聊（优先未读 + 贴合年代/出身，永不返回 nil）
---@param state table|nil
---@return table|nil
function M.PickBestPhoneFeed(state)
    local bestUnread = nil
    local bestUnreadScore = -1
    local bestAny = M.PHONE_FEEDS[1]
    local bestAnyScore = -1

    for _, fd in ipairs(M.PHONE_FEEDS) do
        local sc = scoreFeedForState(fd, state)
        if sc > 0 then
            if sc > bestAnyScore then
                bestAnyScore = sc
                bestAny = fd
            end
            if (not M.IsCompleted(state, fd.id)) and sc > bestUnreadScore then
                bestUnreadScore = sc
                bestUnread = fd
            end
        end
    end
    return bestUnread or bestAny
end

--- 根据外扩区交互点 ID 或当前年代匹配最合适的谈判剧本
---@param pointId string|nil
---@param state table|nil
---@return table|nil
function M.PickNegotiationForContext(pointId, state)
    local year = math.floor(tonumber(state and state.year) or 2015)
    if pointId == "outer_w_community" then
        if year <= 2011 and not M.IsCompleted(state, "neg_2008_shop_partner") then
            return M.GetNegotiationById("neg_2008_shop_partner") or M.NEGOTIATIONS[1]
        end
        return M.GetNegotiationById("neg_2020_supply_pricing") or M.NEGOTIATIONS[4]
    elseif pointId == "outer_w_sales" then
        return M.GetNegotiationById("neg_housing_rent_battle") or M.NEGOTIATIONS[6]
    elseif pointId == "outer_e_studio" then
        if year <= 2011 and not M.IsCompleted(state, "neg_2008_shop_partner") then
            return M.GetNegotiationById("neg_2008_shop_partner") or M.NEGOTIATIONS[1]
        end
        return M.GetNegotiationById("neg_2018_mcn_split") or M.NEGOTIATIONS[3]
    elseif pointId == "outer_e_harbor" then
        if year >= 2023 then
            return M.GetNegotiationById("neg_2023_ai_compute") or M.NEGOTIATIONS[5]
        elseif year >= 2018 then
            return M.GetNegotiationById("neg_2018_mcn_split") or M.NEGOTIATIONS[3]
        end
        return M.GetNegotiationById("neg_2015_cafe_termsheet") or M.NEGOTIATIONS[2]
    elseif pointId == "outer_n_salon" then
        return M.GetNegotiationById("neg_2015_cafe_termsheet") or M.NEGOTIATIONS[2]
    elseif pointId == "outer_n_ai_plaza" then
        return M.GetNegotiationById("neg_2023_ai_compute") or M.NEGOTIATIONS[5]
    end

    -- 按年份兜底挑选
    if year <= 2011 then
        return M.NEGOTIATIONS[1]
    elseif year <= 2017 then
        return M.NEGOTIATIONS[2]
    elseif year <= 2019 then
        return M.NEGOTIATIONS[3]
    elseif year <= 2022 then
        return M.NEGOTIATIONS[4]
    end
    return M.NEGOTIATIONS[5]
end

--- 将叙事交互结果真实落地到 GameState，并返回可读变动摘要
---@param state table|nil
---@param narrativeId string
---@param effects table|nil
---@param extra? { choice_id?: string, struck_clauses?: string[], trait_bonus?: boolean }
---@return string summaryText, string floatText
function M.ApplyNarrativeEffects(state, narrativeId, effects, extra)
    if type(state) ~= "table" then
        return "", ""
    end
    local hist = getHistoryTable(state)
    local alreadyDone = (hist[narrativeId] ~= nil)
    local eff = type(effects) == "table" and effects or {}
    local parts = {}

    -- 防同一剧本无限刷钱：首次完整生效，重复重温给予 25% 轻奖励（保底声望/心态）
    local mult = alreadyDone and 0.25 or 1.0

    local res = state.resources
    if type(res) == "table" then
        local cashDelta = (tonumber(eff.cash) or 0.0) * mult
        if math.abs(cashDelta) >= 1.0 then
            local rounded = math.floor(cashDelta + 0.5)
            res.cash = math.max(0.0, (tonumber(res.cash) or 0.0) + rounded)
            table.insert(parts, string.format("现金 %s¥%d", rounded >= 0 and "+" or "-", math.abs(rounded)))
        end
        local repDelta = math.floor((tonumber(eff.reputation) or 0.0) * mult + 0.5)
        if repDelta ~= 0 then
            res.reputation = math.max(0.0, (tonumber(res.reputation) or 0.0) + repDelta)
            table.insert(parts, string.format("声望 %+d", repDelta))
        end
        local moodDelta = math.floor((tonumber(eff.mood) or 0.0) * mult + 0.5)
        if moodDelta ~= 0 then
            res.mood = math.max(0.0, math.min(100.0, (tonumber(res.mood) or 70.0) + moodDelta))
            table.insert(parts, string.format("心态 %+d", moodDelta))
        end
        local healthDelta = math.floor((tonumber(eff.health) or 0.0) * mult + 0.5)
        if healthDelta ~= 0 then
            res.health = math.max(0.0, math.min(100.0, (tonumber(res.health) or 85.0) + healthDelta))
            table.insert(parts, string.format("健康 %+d", healthDelta))
        end
        local parentsDelta = math.floor((tonumber(eff.parents_rel) or 0.0) * mult + 0.5)
        if parentsDelta ~= 0 then
            res.parents_rel = math.max(0.0, math.min(100.0, (tonumber(res.parents_rel) or 70.0) + parentsDelta))
            if type(state.family_state) == "table" then
                state.family_state.parents_rel = math.max(0.0, math.min(100.0, (tonumber(state.family_state.parents_rel) or 70.0) + parentsDelta))
            end
            table.insert(parts, string.format("亲情 %+d", parentsDelta))
        end
    end

    -- 公司资金（若已开公司进专户，未开公司按 35% 折入个人启动备付金）
    local compDelta = (tonumber(eff.company_cash) or 0.0) * mult
    if compDelta >= 1.0 then
        local su = state.startup
        if type(su) == "table" and state.buildings and state.buildings.office_rented == true and not su.bankrupt_sealed then
            local cRound = math.floor(compDelta + 0.5)
            su.company_cash = (tonumber(su.company_cash) or 0.0) + cRound
            table.insert(parts, string.format("公司资金 +¥%d", cRound))
        elseif type(res) == "table" then
            local pRound = math.floor(compDelta * 0.35 + 0.5)
            res.cash = (tonumber(res.cash) or 0.0) + pRound
            table.insert(parts, string.format("备付金 +¥%d", pRound))
        end
    end

    -- 清除个人连带担保风险
    if eff.clear_personal_guarantee == true and type(state.startup) == "table" then
        state.startup.has_personal_guarantee = false
        table.insert(parts, "已豁免个人连带担保")
    end

    -- 线上客流乘数加成
    local multDelta = (tonumber(eff.online_mult_delta) or 0.0) * mult
    if multDelta > 0.001 and type(state.stall) == "table" then
        local cur = tonumber(state.stall.online_order_mult) or 1.0
        state.stall.online_order_mult = math.min(3.0, cur + multDelta)
        table.insert(parts, string.format("线上客流 +%d%%", math.floor(multDelta * 100.0 + 0.5)))
    end

    -- NPC 好感变化
    if type(eff.npc_id) == "string" and eff.npc_id ~= "" and type(eff.npc_rel) == "number" then
        local rDelta = math.floor(eff.npc_rel * mult + 0.5)
        if rDelta ~= 0 and type(state.family_state) == "table" and type(state.family_state.npcs) == "table" then
            local npc = state.family_state.npcs[eff.npc_id]
            if type(npc) == "table" then
                npc.relation = math.max(0.0, math.min(100.0, (tonumber(npc.relation) or 20.0) + rDelta))
                table.insert(parts, string.format("%s好感 %+d", tostring(npc.name or eff.npc_id), rDelta))
            end
        end
    end

    -- 标记风险/特权旗标（统一经由 MemoryService + GameState 双向同步，根治多表分裂）
    local okMem, MemoryService = pcall(require, "core.MemoryService")
    local okGs, GameState = pcall(require, "core.GameState")
    if type(state.flags) ~= "table" then
        state.flags = {}
    end
    local function syncFlag(fk)
        if type(fk) ~= "string" or fk == "" then
            return
        end
        state.flags[fk] = true
        if okMem and type(MemoryService) == "table" and type(MemoryService.Record) == "function" then
            MemoryService.Record(state, fk, { year = state.year })
        elseif okGs and type(GameState) == "table" and type(GameState.SetFlag) == "function" then
            GameState.SetFlag(state, fk, true)
        end
    end
    if type(eff.flag) == "string" and eff.flag ~= "" then
        syncFlag(eff.flag)
    end
    if type(eff.memory_flag) == "string" and eff.memory_flag ~= "" then
        syncFlag(eff.memory_flag)
    end
    if type(eff.perk_flags) == "table" then
        for _, pf in ipairs(eff.perk_flags) do
            syncFlag(pf)
        end
    end
    -- 若谈判胜出且剧本配置了蝴蝶效应记忆锚点，同步沉淀到长期记忆库
    if type(extra) == "table" and extra.choice_id ~= "walk_away" then
        local negDef = M.GetNegotiationById(narrativeId)
        if type(negDef) == "table" and type(negDef.memory_on_win) == "string" and negDef.memory_on_win ~= "" then
            syncFlag(negDef.memory_on_win)
        end
        if type(negDef) == "table" and type(negDef.ally_npc_id) == "string" and okGs and type(GameState) == "table" and type(GameState.AdjustNpcTrust) == "function" then
            GameState.AdjustNpcTrust(state, negDef.ally_npc_id, 6.0)
        end
    end

    -- 写入叙事记录并刷新未读计数
    hist[narrativeId] = {
        year = math.floor(tonumber(state.year) or 2015),
        day = math.floor(tonumber(state.world and state.world.day) or 1),
        choice_id = extra and extra.choice_id or "done",
        struck_clauses = extra and extra.struck_clauses or nil,
        count = (type(hist[narrativeId]) == "table" and (tonumber(hist[narrativeId].count) or 0) or 0) + 1,
    }
    local okNts, NarrativeTheaterService = pcall(require, "core.NarrativeTheaterService")
    if okNts and type(NarrativeTheaterService) == "table" and type(NarrativeTheaterService.GetUnreadFeedCount) == "function" then
        state.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(state)
    else
        state.phone_unread = M.CountUnreadFeeds(state)
    end

    local summary = (#parts > 0) and table.concat(parts, " · ") or "局势已记录入平行人生档案"
    if alreadyDone then
        summary = summary .. "（重温轻激励）"
    end
    local floatText = (type(eff.world_float) == "string" and eff.world_float ~= "") and eff.world_float or summary
    return summary, tostring(floatText)
end

return M
