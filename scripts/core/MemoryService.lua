-- ============================================================================
-- scripts/core/MemoryService.lua
-- 《如果当年》统一记忆标记与蝴蝶效应回调引擎
-- 职责：
--   1. 收口 state.memory.flags / state.events.flags / state.flags / state.quests.flags，
--      根治历史多套 flag 表分裂问题，100% 兼容旧档与旧任务系统；
--   2. 维护 20+ 核心长期记忆锚点目录（年份/标签/摘要/关联 NPC/分类）；
--   3. 在 3 年、5 年、10 年后的多拍剧场、手机动态、街头闲聊与终局回忆录中触发「记忆回响」，
--      并持久化记录 callbacks_fired 供终局复盘展示；
--   4. 统一管理 NPC 人物秘密解锁与已演出剧场状态。
-- 纯 Lua 5.4，零 3D/UI 引擎依赖，零原生 Emoji，货币统一半角 ¥/元。
-- ============================================================================

local GameState = require("core.GameState")

---@class MemoryService
local MemoryService = {}

---@class MemoryCatalogEntry
---@field id string
---@field era_tag string
---@field label string
---@field summary string
---@field category string "bond"|"business"|"principle"|"era"|"regret"
---@field npc_id? string
---@field impact_hint? string

---@type table<string, MemoryCatalogEntry>
local MEMORY_CATALOG = {
    -- ==================== 2008-2011 早期实业锚点 ====================
    MEM_2011_ECOM = {
        id = "MEM_2011_ECOM",
        era_tag = "2011 · 草根电商",
        label = "胶带封箱的第一批酱包",
        summary = "你在城郊民房打包发出了第一批淘宝冷面酱包，提前踩进电商大潮。",
        category = "business",
        impact_hint = "早年电商履约底子，会在 2018 与 2020 两次替你兜底线上现金流。",
    },
    MEM_2011_OLD_SHOP = {
        id = "MEM_2011_OLD_SHOP",
        era_tag = "2011 · 洼地老铺",
        label = "十年低租临街老约",
        summary = "趁房租洼地签下南门临街老铺长约，把烟火根系扎进街头。",
        category = "business",
        npc_id = "lao_zhou",
        impact_hint = "十年低租老约让全街区都把你当成了南门地标。",
    },
    MEM_2011_FOLK_ALLIANCE = {
        id = "MEM_2011_FOLK_ALLIANCE",
        era_tag = "2011 · 老乡统购",
        label = "铁板街坊供应链盟约",
        summary = "拉上老周与梅姐合采货源，用义气把整条街的进货成本压到最低。",
        category = "bond",
        npc_id = "mei_jie",
        impact_hint = "当年一起拼货的情分，会在 2020 寒冬化作整条街的守望相助。",
    },

    -- ==================== 2015 毕业起步锚点 ====================
    MEM_2015_LINMO_EGG = {
        id = "MEM_2015_LINMO_EGG",
        era_tag = "2015 · 暴雨夜",
        label = "暴雨夜多加的那个鸡蛋",
        summary = "你在毕业首夜暴雨里给崩溃的白衬衫新人林默多加了颗煎蛋，留了一盏暖灯。",
        category = "bond",
        npc_id = "lin_mo",
        impact_hint = "那晚十块钱的善意，会在几年后的寒冬里化作意想不到的回旋镖。",
    },
    MEM_2015_NAPKIN_BP = {
        id = "MEM_2015_NAPKIN_BP",
        era_tag = "2015 · 极光咖啡馆",
        label = "咖啡渍纸巾上的约定",
        summary = "你与周子杰在极光咖啡馆签下纸巾商业计划书，他当晚撕掉了大厂入职信。",
        category = "bond",
        npc_id = "zhou_zijie",
        impact_hint = "那张发黄的纸巾，决定着你们未来十年是生死搭档还是分道扬镳。",
    },
    MEM_2015_SUNIAN_ARCH = {
        id = "MEM_2015_SUNIAN_ARCH",
        era_tag = "2015 · 南门红砖拱门",
        label = "红砖拱门下的毕业合影",
        summary = "毕业夏夜你在南门红砖拱门下停住脚步，替苏念留下了那张没缺席的合照。",
        category = "bond",
        npc_id = "su_nian",
        impact_hint = "她把那张照片一直夹在画册最前页，等了你整整十五年。",
    },
    MEM_2015_GAMBLE_TERM = {
        id = "MEM_2015_GAMBLE_TERM",
        era_tag = "2015 · 资本对赌",
        label = "签下连带回购对赌协议",
        summary = "你接下了资本递来的快钱支票，也在纸背签下了沉重的业绩对赌与控制权让渡。",
        category = "principle",
        npc_id = "gu_mingchuan",
        impact_hint = "对赌钟表开始倒计时，2018 与 2023 的每次增长焦灼都会被它放大。",
    },
    MEM_2015_CLEAN_EQUITY = {
        id = "MEM_2015_CLEAN_EQUITY",
        era_tag = "2015 · 守住底线",
        label = "拒绝霸王对赌守住主导权",
        summary = "面对资方苛刻的连带回购条款，你宁可慢一点，也要把方向盘攥在自己和周子杰手里。",
        category = "principle",
        npc_id = "zhou_zijie",
        impact_hint = "顾明川反而因此高看你一眼，周子杰也从此彻底托付信任。",
    },
    MEM_2015_QR_WAVE = {
        id = "MEM_2015_QR_WAVE",
        era_tag = "2015 · 扫码革命",
        label = "抢跑移动扫码与外卖补贴",
        summary = "你第一时间把铁板小摊接入二维码点单，吃到了移动支付的第一口红利。",
        category = "era",
    },
    MEM_2015_BRAND_CRAFT = {
        id = "MEM_2015_BRAND_CRAFT",
        era_tag = "2015 · 标准口碑",
        label = "不被补贴战带偏的手作标准",
        summary = "在满屏满减红券里，你把每一勺秘制酱的比例写进小本子，死守品质。",
        category = "principle",
    },

    -- ==================== 2018 短视频浪潮锚点 ====================
    MEM_2018_MCN_SOLD = {
        id = "MEM_2018_MCN_SOLD",
        era_tag = "2018 · 流量对赌",
        label = "签下 MCN 流量快钱与贴牌",
        summary = "阿柒的视频爆红后，你签下 MCN 流量对赌并改用工业预制料冲产能，账面暴涨却引来老客叹息。",
        category = "principle",
        npc_id = "a_qi",
        impact_hint = "2020 困难时期，老街坊和评论区会重新翻出这段“网红冷面变味”的旧账。",
    },
    MEM_2018_CRAFT_KEEP = {
        id = "MEM_2018_CRAFT_KEEP",
        era_tag = "2018 · 拒签快钱",
        label = "拒签贴牌守住铁板老味道",
        summary = "面对 MCN 递来的快钱合同，你坚持现烤现刷酱。虽然错失暴富窗口，却赢得整条街的体面。",
        category = "principle",
        npc_id = "mei_jie",
        impact_hint = "这份克制会在 2020 社区保供和 2027 自动化浪潮中，成为最稀缺的信任资产。",
    },
    MEM_2018_PITCH_CAPITAL = {
        id = "MEM_2018_PITCH_CAPITAL",
        era_tag = "2018 · 资本快轨",
        label = "携夜市爆单数据切入资本快轨",
        summary = "你把街头最真实的复购曲线摆上顾明川的会议桌，正式开启双线狂奔。",
        category = "business",
        npc_id = "gu_mingchuan",
    },
    MEM_2018_HELP_MEIJIE = {
        id = "MEM_2018_HELP_MEIJIE",
        era_tag = "2018 · 夜市义气",
        label = "垫付梅姐女儿的学费缺口",
        summary = "平台抽成暴涨那晚，梅姐攥着凑不齐的学费单手抖，你二话没说转了账。",
        category = "bond",
        npc_id = "mei_jie",
        impact_hint = "梅姐嘴上骂你傻，五年后她开起连锁店时，最好的沿街角留给了你。",
    },
    MEM_2018_REFUSE_MEIJIE = {
        id = "MEM_2018_REFUSE_MEIJIE",
        era_tag = "2018 · 自保优先",
        label = "咬牙守紧自己的现金流",
        summary = "你自己账上也紧绷，没敢借出那笔学费周转金。那之后梅姐的笑声少了几分热络。",
        category = "principle",
        npc_id = "mei_jie",
    },

    -- ==================== 2020 停摆与微光锚点 ====================
    MEM_2020_FAIR_SUPPLY = {
        id = "MEM_2020_FAIR_SUPPLY",
        era_tag = "2020 · 烟火微光",
        label = "绝不涨价的南门保供黄线",
        summary = "人流归零、食材紧缺的春天，你咬牙保平价、不裁陈小满，老陈替你在雨里拉起了保供灯。",
        category = "principle",
        npc_id = "lao_chen",
        impact_hint = "那盏雨夜不涨价的灯，会在 2023 与 2030 的新闻和老友口中被反复提起。",
    },
    MEM_2020_KEEP_XIAOMAN = {
        id = "MEM_2020_KEEP_XIAOMAN",
        era_tag = "2020 · 同舟共济",
        label = "撕掉陈小满的缓薪申请条",
        summary = "陈小满冻红着手递来缓薪条时，你当场撕掉说“工资一分不少发，我来扛”。",
        category = "bond",
        npc_id = "chen_xiaoman",
        impact_hint = "从那天起，陈小满不再只是 1 号员工，而是替你守住后背的合伙人。",
    },
    MEM_2020_CUT_COST = {
        id = "MEM_2020_CUT_COST",
        era_tag = "2020 · 寒冬断腕",
        label = "接受缓薪与紧缩保公司活下去",
        summary = "为了保住公司两个月的现金跑道，你含泪收下了小满的缓薪条并砍掉所有非必要开支。",
        category = "business",
        npc_id = "chen_xiaoman",
        impact_hint = "公司活下来了，但工位之间从此多了一层客气而沉默的距离。",
    },
    MEM_2020_GROUP_BUY = {
        id = "MEM_2020_GROUP_BUY",
        era_tag = "2020 · 社区接龙",
        label = "转型高毛利社区预制团购",
        summary = "你迅速将冷面酱料包做进小区团购群，用灵活身段跑出寒冬里的现金流奇迹。",
        category = "business",
        npc_id = "lao_chen",
    },
    MEM_2020_BOTTOM_FISH = {
        id = "MEM_2020_BOTTOM_FISH",
        era_tag = "2020 · 逆势抄底",
        label = "寒冬里接盘退租临街旺铺",
        summary = "满街都在转让贴条时，你反向押注谈下对折长约，赌城市终会重新亮灯。",
        category = "business",
    },
    MEM_2020_SUNIAN_CALL = {
        id = "MEM_2020_SUNIAN_CALL",
        era_tag = "2020 · 深夜来电",
        label = "放下报表接起苏念的深夜电话",
        summary = "最焦头烂额的那晚，你没按静音，而是冒雨走到空荡的地铁口陪她坐了一小时。",
        category = "bond",
        npc_id = "su_nian",
        impact_hint = "那晚地铁口没说完的话，在 2030 年终于等来了答案。",
    },
    MEM_2020_MISSED_CALL = {
        id = "MEM_2020_MISSED_CALL",
        era_tag = "2020 · 静音会议",
        label = "为改救命方案错过苏念的来电",
        summary = "屏幕亮起又暗下三次，你忙完回拨已是凌晨两点，只剩一句“没事，你早点睡”。",
        category = "regret",
        npc_id = "su_nian",
        impact_hint = "有些错过不像争吵那样剧烈，只是从那一晚起，两人不再同频。",
    },

    -- ==================== 2023 AI 浪潮与肉身锚点 ====================
    MEM_2023_AI_COLD = {
        id = "MEM_2023_AI_COLD",
        era_tag = "2023 · 极致算力",
        label = "All-in 无人化 AI 一人公司",
        summary = "你选择把效率和利润推向极致，用智能体接管大部分流程，一人抵十人。",
        category = "business",
        npc_id = "zhou_zijie",
        impact_hint = "账面漂亮得惊人，但周子杰和小满偶尔会问：这还是当年那个团队吗？",
    },
    MEM_2023_AI_HUMAN = {
        id = "MEM_2023_AI_HUMAN",
        era_tag = "2023 · 人机共生",
        label = "不裁一人 · 全员配齐 AI 外挂",
        summary = "你拒绝拿 AI 当裁员的借口，而是带着周子杰和陈小满一起驾驭新工具，把技术变成队友的翅膀。",
        category = "principle",
        npc_id = "chen_xiaoman",
        impact_hint = "这支没散伙的铁军，在近未来浪潮里爆发出最稳固的创造力。",
    },
    MEM_2023_AI_RETAIL = {
        id = "MEM_2023_AI_RETAIL",
        era_tag = "2023 · 智慧实体",
        label = "用算法反哺街区旗舰烟火",
        summary = "你让 AI 算排班、算损耗、算备料，却把面向顾客的最后三分钟留给滚烫的铁板。",
        category = "business",
    },
    MEM_2023_LU_PARTNER = {
        id = "MEM_2023_LU_PARTNER",
        era_tag = "2023 · 脱下长衫",
        label = "拉低谷中的陆志远入伙出海",
        summary = "昔日星云总监陆志远被 35 岁优化后蹲在你的摊位吃冷面，你没嘲笑他，反而递去一份出海合伙协议。",
        category = "bond",
        npc_id = "lu_zhiyuan",
        impact_hint = "滴水之恩换来半生战友，他用多年海外渠道替你打开了新大陆。",
    },

    -- ==================== 2027-2030 近未来与初心锚点 ====================
    MEM_2027_KEEP_FIRE = {
        id = "MEM_2027_KEEP_FIRE",
        era_tag = "2027 · 南门余温",
        label = "替老周留住街角最后一盏真人烟火",
        summary = "在无人机和无人售货柜铺满大街的 2027 年，你接过老周磨亮的铁铲，留住了南门最后一份手温。",
        category = "principle",
        npc_id = "lao_zhou",
        impact_hint = "2035 纪念碑前，老街坊最先认出的不是你的头衔，而是那盏没熄的灯。",
    },
    MEM_2027_FULL_AUTO = {
        id = "MEM_2027_FULL_AUTO",
        era_tag = "2027 · 智能矩阵",
        label = "押注全球多语言智能体矩阵",
        summary = "你彻底交棒给高度自动化的智能体商业网络，用最低人力撬动全球市场。",
        category = "business",
        npc_id = "gu_mingchuan",
    },
    MEM_2027_COMMUNITY_NET = {
        id = "MEM_2027_COMMUNITY_NET",
        era_tag = "2027 · 社区守望",
        label = "把轻科技做成老城银发便民网",
        summary = "你把 AI 排班和社区点餐接进老城居民区，让不习惯扫码的老人也能吃上热饭。",
        category = "principle",
        npc_id = "lao_chen",
    },
    MEM_2030_ORIGINAL_HEART = {
        id = "MEM_2030_ORIGINAL_HEART",
        era_tag = "2030 · 初心释怀",
        label = "敬当年敢推车的自己",
        summary = "十五年后站在南门光弧下，你终于与当年那个怯懦又倔强的自己握手言和。",
        category = "regret",
        npc_id = "su_nian",
    },
    MEM_2030_MENTOR_FUND = {
        id = "MEM_2030_MENTOR_FUND",
        era_tag = "2030 · 薪火相传",
        label = "以铁皮车之名设立南门毕业微基金",
        summary = "你把当年老周借你推车的善意放大百倍，替下一代迷茫的毕业生托起第一张桌子。",
        category = "principle",
        npc_id = "lao_zhou",
    },
    MEM_2030_TEN_CITIES = {
        id = "MEM_2030_TEN_CITIES",
        era_tag = "2030 · 走出南门",
        label = "把南门烟火带向十座新城",
        summary = "你选择把这段街区创业故事做成可复制的城市品牌，去往更大的版图。",
        category = "business",
    },
    MEM_2030_SUNIAN_STAY = {
        id = "MEM_2030_SUNIAN_STAY",
        era_tag = "2030 · 最终邀约",
        label = "握紧苏念的手，不再让明天等太久",
        summary = "面对她手里那张去往另一座城市的机票，你第一次没有说“等忙完这阵”，而是说“我跟你一起”。",
        category = "bond",
        npc_id = "su_nian",
    },
    -- ==================== Sprint 2A 铁板以做代说 / 动态犹大 / AI 拆穿锚点 ====================
    MEM_2018_REFUSE_PREFAB = {
        id = "MEM_2018_REFUSE_PREFAB",
        era_tag = "2018 · 守住火候",
        label = "铁板前当场退回工业预制料包",
        summary = "面对贴牌快钱，你把一箱预制酱退回货车，守住了南门街坊认准的那口焦香。",
        category = "principle",
        npc_id = "mei_jie",
    },
    MEM_2020_LU_SPICY = {
        id = "MEM_2020_LU_SPICY",
        era_tag = "2020 · 体面落泪",
        label = "被裁夜给西装陆志远狠刷两勺暴辣酱",
        summary = "他穿着没来得及脱的西装蹲在铁板前，擦着眼泪嘴硬说辣椒太呛，临走留下出海人脉。",
        category = "bond",
        npc_id = "lu_zhiyuan",
    },
    MEM_2021_JUDAS_FORGIVE = {
        id = "MEM_2021_JUDAS_FORGIVE",
        era_tag = "2021 · 撕掉律师函",
        label = "对含泪卖名单救母的陈小满手下留情",
        summary = "你在医院走廊撕掉起诉书，只说一句先救阿姨。那一夜你亏了账本，却没输掉人心。",
        category = "bond",
        npc_id = "chen_xiaoman",
    },
    MEM_2021_JUDAS_SUE = {
        id = "MEM_2021_JUDAS_SUE",
        era_tag = "2021 · 铁血止损",
        label = "按商业合同起诉违约泄密的陈小满",
        summary = "你选择按竞业协议追责止损，公司保住了底线，工位却从此再没人敢和你说真话。",
        category = "principle",
        npc_id = "chen_xiaoman",
    },
    MEM_2030_AI_EXPOSED = {
        id = "MEM_2030_AI_EXPOSED",
        era_tag = "2030 · 当面拆穿",
        label = "重逢饭桌上被逐字背出 AI 替回模板",
        summary = "你以为省下了 20% 体力，直到对方在餐桌对面一字不差背出“收到你的情绪，建议多喝热水”。",
        category = "regret",
        npc_id = "su_nian",
    },
}

--- 不可卸下的永久「灵魂伤疤」目录（商业归肉鸽，道德归伤疤）
---@type table<string, { id: string, label: string, desc: string, penalty_hint: string }>
local SCAR_CATALOG = {
    SCAR_PREFAB_SHORTCUT = {
        id = "SCAR_PREFAB_SHORTCUT",
        label = "预制料包快钱伤疤",
        desc = "为冲流量换用工业预制酱，熟客复购增速永久 -15%，老街坊的叹息再也抹不掉。",
        penalty_hint = "熟客增速 -15% · 口碑回旋镖",
    },
    SCAR_SQUEEZE_PARTNER = {
        id = "SCAR_SQUEEZE_PARTNER",
        label = "寒冬苛待伙伴伤疤",
        desc = "危机中把压力转嫁给并肩队友，研发士气永久 -8%，工位间的信任裂痕悄然蔓延。",
        penalty_hint = "研发提速 -8% · 团队信任暗雷",
    },
    SCAR_AI_COLD_REPLY = {
        id = "SCAR_AI_COLD_REPLY",
        label = "AI 模板托管温情伤疤",
        desc = "冰冷的自动敷衍已悄悄留档，最亲近的人总有一天会察觉字里行间的温度差，迟早要面对面算这笔账。",
        penalty_hint = "信任暗裂 · 账迟早要算",
    },
    SCAR_GAMBLE_SOUL = {
        id = "SCAR_GAMBLE_SOUL",
        label = "连带对赌红印伤疤",
        desc = "在个人无限连带条款上按下红指印，资本时钟时刻悬在头顶。",
        penalty_hint = "破产触发个人连带债务",
    },
}

---@type table<string, string>
local SCAR_ALIASES = {
    scar_prefab = "SCAR_PREFAB_SHORTCUT",
    scar_prefab_shortcut = "SCAR_PREFAB_SHORTCUT",
    scar_squeeze_team = "SCAR_SQUEEZE_PARTNER",
    scar_squeeze_partner = "SCAR_SQUEEZE_PARTNER",
    scar_ai_reply = "SCAR_AI_COLD_REPLY",
    scar_ai_cold_reply = "SCAR_AI_COLD_REPLY",
    scar_gamble = "SCAR_GAMBLE_SOUL",
    scar_gamble_soul = "SCAR_GAMBLE_SOUL",
}

---@type table<string, integer>
local SCAR_MIN_YEAR = {
    SCAR_PREFAB_SHORTCUT = 2018,
    SCAR_SQUEEZE_PARTNER = 2020,
    SCAR_AI_COLD_REPLY = 2023,
    SCAR_GAMBLE_SOUL = 2015,
}

---@param rawId string
---@return string
local function normalizeScarId(rawId)
    return SCAR_ALIASES[rawId] or rawId
end

---@param canonId string
---@param rawYear number|nil
---@param fallbackYear number|nil
---@return integer
local function clampScarYear(canonId, rawYear, fallbackYear)
    local minY = SCAR_MIN_YEAR[canonId] or 2008
    local baseY = math.floor(GameState.SafeNum(rawYear, fallbackYear or 2015))
    return math.max(minY, baseY)
end

--- 确保记忆存储结构存在且已与旧 flag 表对齐
---@param state table|nil
---@return table|nil memoryStore
function MemoryService.Ensure(state)
    if type(state) ~= "table" then
        return nil
    end
    GameState.EnsureNarrativeState(state)
    return state.memory
end

--- 获取目录中某条记忆锚点的静态元数据
---@param flagId string
---@return MemoryCatalogEntry|nil
function MemoryService.GetCatalogDef(flagId)
    if type(flagId) ~= "string" then
        return nil
    end
    return MEMORY_CATALOG[flagId]
end

--- 写入记忆标记（同时双向同步 events.flags / memory.flags / flags，并写入结构化记录）
---@param state table|nil
---@param flagId string
---@param opts? { year?: integer, era_tag?: string, label?: string, summary?: string, category?: string, npc_id?: string, value?: any }
---@return table|nil record
function MemoryService.Record(state, flagId, opts)
    if type(state) ~= "table" or type(flagId) ~= "string" or flagId == "" then
        return nil
    end
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return nil
    end
    local cfg = opts or {}
    local val = (cfg.value == nil) and true or cfg.value
    GameState.SetFlag(state, flagId, val)
    if type(state.quests) == "table" and type(state.quests.flags) == "table" then
        state.quests.flags[flagId] = val
    end

    if val == false then
        return nil
    end

    local cat = MEMORY_CATALOG[flagId]
    local year = math.floor(GameState.SafeNum(cfg.year, state.year or 2015))
    local day = math.floor(GameState.SafeNum(state.world and state.world.day, 1))
    local existing = nil
    for i = 1, #mem.records do
        if mem.records[i].flag_id == flagId then
            existing = mem.records[i]
            break
        end
    end
    if type(existing) == "table" then
        if type(cfg.summary) == "string" and cfg.summary ~= "" then
            existing.summary = cfg.summary
        end
        return existing
    end

    local rec = {
        flag_id = flagId,
        year = year,
        day = day,
        era_tag = cfg.era_tag or (cat and cat.era_tag) or string.format("%d 年记忆", year),
        label = cfg.label or (cat and cat.label) or flagId,
        summary = cfg.summary or (cat and cat.summary) or "",
        category = cfg.category or (cat and cat.category) or "era",
        npc_id = cfg.npc_id or (cat and cat.npc_id) or nil,
        callback_count = 0,
    }
    table.insert(mem.records, rec)
    return rec
end

--- 兼容别名：按 (state, flagId, value, opts) 方式写入标记
---@param state table|nil
---@param flagId string
---@param value? any
---@param opts? table
---@return table|nil
function MemoryService.RecordFlag(state, flagId, value, opts)
    local merged = {}
    if type(opts) == "table" then
        for k, v in pairs(opts) do
            merged[k] = v
        end
    end
    merged.value = (value == nil) and true or value
    return MemoryService.Record(state, flagId, merged)
end

--- 查询记忆/事件标记是否存在（兼容 memory.flags / events.flags / flags / quests.flags）
---@param state table|nil
---@param flagId string
---@return boolean
function MemoryService.Has(state, flagId)
    if type(state) ~= "table" then
        return false
    end
    return GameState.HasFlag(state, flagId)
end

--- 读取标记原始值
---@param state table|nil
---@param flagId string
---@return any
function MemoryService.GetValue(state, flagId)
    if type(state) ~= "table" or type(flagId) ~= "string" or flagId == "" then
        return nil
    end
    if type(state.memory) == "table" and type(state.memory.flags) == "table" and state.memory.flags[flagId] ~= nil then
        return state.memory.flags[flagId]
    end
    if type(state.events) == "table" and type(state.events.flags) == "table" and state.events.flags[flagId] ~= nil then
        return state.events.flags[flagId]
    end
    if type(state.flags) == "table" and state.flags[flagId] ~= nil then
        return state.flags[flagId]
    end
    if type(state.quests) == "table" and type(state.quests.flags) == "table" and state.quests.flags[flagId] ~= nil then
        return state.quests.flags[flagId]
    end
    return nil
end

--- 查询某条记忆的结构化记录
---@param state table|nil
---@param flagId string
---@return table|nil
function MemoryService.GetRecord(state, flagId)
    if type(state) ~= "table" or type(flagId) ~= "string" then
        return nil
    end
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return nil
    end
    for i = 1, #mem.records do
        if mem.records[i].flag_id == flagId then
            return mem.records[i]
        end
    end
    if MemoryService.Has(state, flagId) then
        local cat = MEMORY_CATALOG[flagId]
        return {
            flag_id = flagId,
            year = math.floor(GameState.SafeNum(state.start_year, 2015)),
            era_tag = (cat and cat.era_tag) or "过往记忆",
            label = (cat and cat.label) or flagId,
            summary = (cat and cat.summary) or "",
            category = (cat and cat.category) or "era",
            npc_id = cat and cat.npc_id or nil,
            callback_count = 0,
        }
    end
    return nil
end

--- 按时间顺序返回玩家本局所有结构化记忆记录
---@param state table|nil
---@return table[]
function MemoryService.GetAllRecords(state)
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return {}
    end
    local out = {}
    for i = 1, #mem.records do
        table.insert(out, mem.records[i])
    end
    return out
end

--- 检查候选记忆清单，返回命中的「记忆回响」徽章列表并累计回调次数
---@param state table|nil
---@param candidateFlagIds string[]|nil
---@param opts? { markFired?: boolean, contextTag?: string }
---@return { flagId: string, tag: string, label: string, summary: string, year: integer }[]
function MemoryService.CollectCallbacks(state, candidateFlagIds, opts)
    local badges = {}
    if type(state) ~= "table" or type(candidateFlagIds) ~= "table" then
        return badges
    end
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return badges
    end
    local markFired = not (type(opts) == "table" and opts.markFired == false)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local seen = {}

    for i = 1, #candidateFlagIds do
        local fid = candidateFlagIds[i]
        if type(fid) == "string" and fid ~= "" and not seen[fid] and MemoryService.Has(state, fid) then
            seen[fid] = true
            local rec = MemoryService.GetRecord(state, fid)
            local cat = MEMORY_CATALOG[fid]
            local recYear = math.floor(GameState.SafeNum(rec and rec.year, state.start_year or 2015))
            local label = (rec and rec.label) or (cat and cat.label) or fid
            local summary = (rec and rec.summary) or (cat and cat.summary) or ""
            local tag = string.format("%d 记忆回响：%s", recYear, label)
            table.insert(badges, {
                flagId = fid,
                tag = tag,
                label = label,
                summary = summary,
                year = recYear,
            })
            if markFired then
                local prev = mem.callbacks_fired[fid]
                local nextCount = (type(prev) == "table" and math.floor(GameState.SafeNum(prev.count, 0)) or 0) + 1
                mem.callbacks_fired[fid] = {
                    flag_id = fid,
                    label = label,
                    origin_year = recYear,
                    last_echo_year = curYear,
                    count = nextCount,
                    context = (type(opts) == "table" and opts.contextTag) or nil,
                }
                for j = 1, #mem.records do
                    if mem.records[j].flag_id == fid then
                        mem.records[j].callback_count = nextCount
                        break
                    end
                end
            end
        end
    end
    return badges
end

--- 获取本局已产生蝴蝶效应回响的记忆列表（供终局回忆录展示）
---@param state table|nil
---@return { flag_id: string, label: string, origin_year: integer, last_echo_year: integer, count: integer, summary: string }[]
function MemoryService.GetFiredCallbacks(state)
    if type(state) ~= "table" then
        return {}
    end
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return {}
    end
    local out = {}
    for fid, info in pairs(mem.callbacks_fired) do
        if type(info) == "table" then
            local cat = MEMORY_CATALOG[fid]
            table.insert(out, {
                flag_id = fid,
                label = info.label or (cat and cat.label) or fid,
                origin_year = math.floor(GameState.SafeNum(info.origin_year, state.start_year or 2015)),
                last_echo_year = math.floor(GameState.SafeNum(info.last_echo_year, state.year or 2035)),
                count = math.floor(GameState.SafeNum(info.count, 1)),
                summary = (cat and cat.summary) or "",
            })
        end
    end
    table.sort(out, function(a, b)
        if a.origin_year ~= b.origin_year then
            return a.origin_year < b.origin_year
        end
        return a.flag_id < b.flag_id
    end)
    return out
end

--- 解锁 NPC 人物秘密条目
---@param state table|nil
---@param npcId string
---@param secretId string
---@return boolean newlyUnlocked
function MemoryService.UnlockSecret(state, npcId, secretId)
    if type(state) ~= "table" or type(secretId) ~= "string" or secretId == "" then
        return false
    end
    GameState.EnsureNarrativeState(state)
    if state.unlocked_secrets[secretId] ~= nil then
        return false
    end
    state.unlocked_secrets[secretId] = {
        npc_id = npcId or "",
        year = math.floor(GameState.SafeNum(state.year, 2015)),
        day = math.floor(GameState.SafeNum(state.world and state.world.day, 1)),
    }
    return true
end

---@param state table|nil
---@param secretId string
---@return boolean
function MemoryService.HasSecret(state, secretId)
    if type(state) ~= "table" or type(secretId) ~= "string" or secretId == "" then
        return false
    end
    return type(state.unlocked_secrets) == "table" and state.unlocked_secrets[secretId] ~= nil
end

--- 记录某场多拍剧场已演出
---@param state table|nil
---@param sceneId string
---@param choiceId? string
function MemoryService.MarkScenePlayed(state, sceneId, choiceId)
    if type(state) ~= "table" or type(sceneId) ~= "string" or sceneId == "" then
        return
    end
    GameState.EnsureNarrativeState(state)
    state.played_scenes[sceneId] = {
        year = math.floor(GameState.SafeNum(state.year, 2015)),
        day = math.floor(GameState.SafeNum(state.world and state.world.day, 1)),
        choice_id = choiceId or "done",
    }
end

---@param state table|nil
---@param sceneId string
---@return boolean
function MemoryService.HasPlayedScene(state, sceneId)
    if type(state) ~= "table" or type(sceneId) ~= "string" or sceneId == "" then
        return false
    end
    return type(state.played_scenes) == "table" and state.played_scenes[sceneId] ~= nil
end

--- 铭刻一道不可卸下的永久「灵魂伤疤」（商业归肉鸽，道德归伤疤）
---@param state table|nil
---@param scarId string
---@param opts? { year?: integer, label?: string, desc?: string, source?: string, penalty_hint?: string }
---@return table|nil scarRecord
function MemoryService.AddScar(state, scarId, opts)
    if type(state) ~= "table" or type(scarId) ~= "string" or scarId == "" then
        return nil
    end
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return nil
    end
    if type(mem.scars) ~= "table" then
        mem.scars = {}
    end
    local canonId = normalizeScarId(scarId)
    GameState.SetFlag(state, canonId, true)
    if canonId ~= scarId then
        GameState.SetFlag(state, scarId, true)
    end
    for _, v in pairs(mem.scars) do
        if type(v) == "table" and normalizeScarId(tostring(v.id or "")) == canonId then
            return v
        end
    end
    local def = SCAR_CATALOG[canonId]
    local cfg = type(opts) == "table" and opts or {}
    local scar = {
        id = canonId,
        year = clampScarYear(canonId, cfg.year, state.year),
        label = cfg.label or (def and def.label) or canonId,
        desc = cfg.desc or (def and def.desc) or "一道无法从记忆里抹去的捷径烙印。",
        penalty_hint = cfg.penalty_hint or (def and def.penalty_hint) or "永久锁定 · 不可卸下",
        source = cfg.source or "choice",
        locked = true,
    }
    table.insert(mem.scars, scar)
    return scar
end

--- 查询是否带有指定灵魂伤疤（兼容数组记录与外部 map 布尔写法如 scars["scar_ai_reply"] = true）
---@param state table|nil
---@param scarId string
---@return boolean
function MemoryService.HasScar(state, scarId)
    if type(state) ~= "table" or type(scarId) ~= "string" or scarId == "" then
        return false
    end
    local canonId = normalizeScarId(scarId)
    local mem = state.memory
    if type(mem) == "table" and type(mem.scars) == "table" then
        for k, v in pairs(mem.scars) do
            if type(v) == "table" and normalizeScarId(tostring(v.id or "")) == canonId then
                return true
            elseif v == true and type(k) == "string" and normalizeScarId(k) == canonId then
                return true
            end
        end
    end
    return GameState.HasFlag(state, canonId) or GameState.HasFlag(state, scarId)
end

--- 获取玩家全部不可卸下「灵魂伤疤」列表（兼容数组与外部字符串键布尔写法并自动按规范 ID 去重）
---@param state table|nil
---@return table[]
function MemoryService.GetScars(state)
    local mem = MemoryService.Ensure(state)
    if mem == nil or type(mem.scars) ~= "table" then
        return {}
    end
    local seen = {}
    local out = {}
    local curYear = math.floor(GameState.SafeNum(type(state) == "table" and state.year, 2015))
    for k, v in pairs(mem.scars) do
        if type(v) == "table" and type(v.id) == "string" then
            local cid = normalizeScarId(v.id)
            if not seen[cid] then
                seen[cid] = true
                local def = SCAR_CATALOG[cid]
                table.insert(out, {
                    id = cid,
                    year = clampScarYear(cid, v.year, curYear),
                    label = v.label or (def and def.label) or cid,
                    desc = v.desc or (def and def.desc) or "",
                    penalty_hint = v.penalty_hint or (def and def.penalty_hint) or "永久锁定",
                    source = v.source or "",
                    locked = true,
                })
            end
        elseif v == true and type(k) == "string" then
            local cid = normalizeScarId(k)
            if not seen[cid] then
                seen[cid] = true
                local def = SCAR_CATALOG[cid]
                table.insert(out, {
                    id = cid,
                    year = clampScarYear(cid, curYear, curYear),
                    label = (def and def.label) or cid,
                    desc = (def and def.desc) or "一道无法从记忆里抹去的捷径烙印。",
                    penalty_hint = (def and def.penalty_hint) or "永久锁定 · 不可卸下",
                    source = k,
                    locked = true,
                })
            end
        end
    end
    table.sort(out, function(a, b)
        if a.year ~= b.year then return a.year < b.year end
        return tostring(a.id) < tostring(b.id)
    end)
    return out
end

--- 记录「以做代说」或关键实操账单条目（写入 state.memory.receipt_deeds 供终局毒舌热敏小票打印）
---@param state table|nil
---@param deedId string
---@param opts? { year?: integer, label?: string, priceText?: string, price_text?: string, roastNote?: string, roast_note?: string, scarId?: string, scar_id?: string, tag?: string }
---@return table|nil deedRecord
function MemoryService.RecordDeed(state, deedId, opts)
    if type(state) ~= "table" or type(deedId) ~= "string" or deedId == "" then
        return nil
    end
    local mem = MemoryService.Ensure(state)
    if mem == nil then
        return nil
    end
    if type(mem.receipt_deeds) ~= "table" then
        mem.receipt_deeds = {}
    end
    local cfg = type(opts) == "table" and opts or {}
    local year = math.floor(GameState.SafeNum(cfg.year, state.year or 2015))
    local label = tostring(cfg.label or deedId)
    local priceText = tostring(cfg.priceText or cfg.price_text or "¥0")
    local roastNote = tostring(cfg.roastNote or cfg.roast_note or "")
    local scarId = cfg.scarId or cfg.scar_id
    local tag = tostring(cfg.tag or (type(scarId) == "string" and scarId ~= "" and "伤疤" or "实绩"))

    if type(scarId) == "string" and scarId ~= "" then
        MemoryService.AddScar(state, scarId, { year = year, source = deedId })
    end

    for i = 1, #mem.receipt_deeds do
        local existing = mem.receipt_deeds[i]
        if type(existing) == "table" and existing.id == deedId then
            existing.year = year
            existing.label = label
            existing.price_text = priceText
            existing.roast_note = roastNote
            existing.tag = tag
            if type(scarId) == "string" and scarId ~= "" then
                existing.scar_id = scarId
            end
            return existing
        end
    end

    local deed = {
        id = deedId,
        year = year,
        label = label,
        price_text = priceText,
        roast_note = roastNote,
        scar_id = (type(scarId) == "string" and scarId ~= "") and scarId or nil,
        tag = tag,
    }
    table.insert(mem.receipt_deeds, deed)
    return deed
end

--- 获取本局全部已记录的账单实绩条目
---@param state table|nil
---@return table[]
function MemoryService.GetReceiptDeeds(state)
    local mem = MemoryService.Ensure(state)
    if mem == nil or type(mem.receipt_deeds) ~= "table" then
        return {}
    end
    local out = {}
    for i = 1, #mem.receipt_deeds do
        if type(mem.receipt_deeds[i]) == "table" then
            table.insert(out, mem.receipt_deeds[i])
        end
    end
    return out
end

return MemoryService
