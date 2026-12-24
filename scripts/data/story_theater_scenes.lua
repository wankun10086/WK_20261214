-- ============================================================================
-- scripts/data/story_theater_scenes.lua
-- 《如果当年》电影级多拍互动剧场剧本总库
-- 包含：
--   1. 2026 深夜加班旧手机倒带 4 拍序幕（兼容 2008 / 2015 / 2020 / 2024 四大毕业轨 + 遗憾专属未发草稿）
--   2. 五幕七大时代抉择多拍互动剧场 + 蝴蝶效应条件台词 + 选项余震（afterBeats）
--   3. 2027 近未来前哨插曲剧场（SCENE_2027_OUTPOST）
--   4. 2035 毕业二十周年廿载重逢 3 拍尾声剧场素材
--   5. 统一重导出 story_npc_arcs 与 story_era_slices
-- 严格遵守：零原生 Emoji，货币统一半角 ¥/元，锁定 #9 portraitKey 与 eraCardKey
-- ============================================================================

local NpcArcs = require("data.story_npc_arcs")
local EraSlices = require("data.story_era_slices")

local M = {}

--- 遗憾 ID 对应的「2026 碎屏旧手机未发出草稿」（动态注入序幕第 2 拍，兼容全毕业轨）
M.regret_drafts = {
    REGRET_01 = "“老周，铁皮车我不推了，怕同学笑话。”",
    REGRET_02 = "“子杰，大厂复试我还是去，怕赔光。”",
    REGRET_03 = "“苏念，毕业饭太吵，我想留你别回老家。”",
    REGRET_04 = "“爸，要是我创业赔欠了债，还抬得起头吗？”",
    REGRET_05 = "“第18版方案又毙了，好想吃碗滚烫热面。”",
    default = "“如果当年没挑最稳的路，现在会怎样？”",
}

--- 四大毕业时代轨对应的 2026 旧手机倒带四拍序幕模板（每拍 <=38 字，零滚屏宽银幕适配）
M.prologues = {
    era_mobile_boom = {
        id = "SCENE_PROLOGUE_2015",
        kind = "prologue",
        eraYear = 2015,
        eraCardKey = "era_card_2015",
        chapterTag = "序幕 · 旧手机倒带",
        location = "写字楼 18 层 → 2015 南门拱门",
        timeTag = "2026.10.24 01:42 → 2015.06.28 20:15",
        atmosphere = "cold_office",
        bgmCue = "rewind_piano",
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2026深夜01:42，18层只剩你。房贷刚扣款，群里又催：“明早重做。”",
                innerThought = "2026残响：三十三岁，存款和胃药一起见底。",
                sfxCue = "office_rain",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "翻胃药碰亮碎屏旧机，弹出未发草稿：\n%s",
                innerThought = "指尖刚碰发送，屏幕年份疯了般一路倒卷！",
                sfxCue = "old_phone_boot",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "冷气声退潮。夏夜热风、铁板滋啦、满减红券与极光咖啡香扑面而来。",
                innerThought = "2026残响：这股焦香油烟，竟比空调房踏实。",
                sfxCue = "night_market_fadein",
            },
            {
                speakerId = "player",
                speakerName = "你（二十二岁）",
                role = "2015 届毕业生",
                mood = "determined",
                side = "center",
                text = "2015夏夜，南门拱门下。老周冲你招手，苏念在影子里回头，你捏紧毕业照。",
                innerThought = "现实算盘：体面值几块钱？这次别再活成社畜。",
                voiceTags = {
                    youth = "去他娘的996，老子重活一回！",
                    calc = "先攒启动金，别光靠热血。",
                    ghost = "记住今晚的焦香，2026买不到。",
                },
            },
        },
        choicePrompt = "旧手机彻底暗了下去，2015 夏夜重回掌心。",
        choices = {
            {
                id = "prologue_begin_brave",
                title = "迈出南门 · 这一世按自己的活法",
                subtitle = "把 2026 的冷光和胃药留在抽屉，今晚先开局",
                consequencePreview = "带着十年记忆碎片，杀回 2015 南门毕业夜",
                riskTag = "重塑当年",
                effects = { mood = 4, skill = { courage = 2 } },
                afterBeats = {},
            },
        },
    },

    era_cash_physical = {
        id = "SCENE_PROLOGUE_2008",
        kind = "prologue",
        eraYear = 2008,
        eraCardKey = "era_card_2008",
        chapterTag = "序幕 · 2008 复古倒带",
        location = "2026 工位 → 2008 南门街角",
        timeTag = "2026.10.24 01:42 → 2008.06.28 19:30",
        atmosphere = "warm_dusk",
        bgmCue = "rewind_piano",
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2026凌晨工位，抽屉里直板按键机泛起绿光。冷雨倒卷，时光拨回2008。",
                innerThought = "2026残响：回到还没有收款码的现钞年代。",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "绿屏短信箱里，躺着那句没发出的怯懦：\n%s",
                innerThought = "现实算盘：金融海啸外贸缩招，唯有现钞不骗人。",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "梧桐影下没有扫码牌，老周数着油墨纸钞，临街老铺租约便宜得吓人。",
            },
            {
                speakerId = "player",
                speakerName = "你（二十二岁）",
                role = "2008 届毕业生",
                mood = "determined",
                side = "center",
                text = "捏紧兜里皱巴巴的现钞，这一世从实业泥土里亲手刨出筹码。",
                innerThought = "少年气：没风口？那就靠手艺砸出第一桶金！",
            },
        },
        choicePrompt = "2008 夏末晚霞铺满红砖街角。",
        choices = {
            {
                id = "prologue_begin_2008",
                title = "走进 2008 · 从现钞与手艺站稳脚跟",
                subtitle = "跨越实业、电商、移动互联直到近未来",
                consequencePreview = "踏入 2008 实业与草根电商前夜",
                riskTag = "实业起盘",
                effects = { mood = 4, skill = { biz = 2 } },
                afterBeats = {},
            },
        },
    },

    era_traffic_resilience = {
        id = "SCENE_PROLOGUE_2020",
        kind = "prologue",
        eraYear = 2020,
        eraCardKey = "era_card_2020",
        chapterTag = "序幕 · 2020 停摆倒带",
        location = "2026 工位 → 2020 空荡南门",
        timeTag = "2026.10.24 01:42 → 2020.06.28 18:45",
        atmosphere = "rain_night",
        bgmCue = "rewind_piano",
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2026凌晨两点，旧机日期倒卷，停在最安静的夏天——2020年6月。",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "备忘录最顶端，还留着当年不敢发的话：\n%s",
                innerThought = "2026残响：连毕业都在屏里办，谁能不慌？",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "细雨打湿空荡南门。苏念戴口罩挥手，老陈拉起保供黄线，接龙声四起。",
            },
            {
                speakerId = "player",
                speakerName = "你（二十二岁）",
                role = "2020 届云毕业生",
                mood = "determined",
                side = "center",
                text = "都说这是最难开局的一年。越是满街关门，活下来的生意才越值钱。",
                innerThought = "现实算盘：寒冬里现金流就是命，绝不能断血。",
            },
        },
        choicePrompt = "细雨中的 2020 南门等你迈出第一步。",
        choices = {
            {
                id = "prologue_begin_2020",
                title = "走进 2020 · 在寒冬里杀出活路",
                subtitle = "从云毕业留念与社区接龙拼出韧性现金流",
                consequencePreview = "踏入 2020 韧性洗牌与社区保供线",
                riskTag = "韧性破局",
                effects = { mood = 4, skill = { courage = 2 } },
                afterBeats = {},
            },
        },
    },

    era_ai_opc = {
        id = "SCENE_PROLOGUE_2024",
        kind = "prologue",
        eraYear = 2024,
        eraCardKey = "era_card_2023",
        chapterTag = "序幕 · 2024 算力倒带",
        location = "2026 工位 → 2024 极光咖啡馆",
        timeTag = "2026.10.24 01:42 → 2024.06.28 19:10",
        atmosphere = "cold_office",
        bgmCue = "rewind_piano",
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2026深夜蓝光一闪，倒回秋招冰冻、开源大模型席卷全网的2024夏。",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "邮箱草稿箱最底端，还躺着那句迷茫：\n%s",
                innerThought = "80封已读不回，大船早就没留舱位。",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "极光咖啡馆里，周子杰摊开两台贴纸电脑，陆志远正发来海外需求单。",
            },
            {
                speakerId = "player",
                speakerName = "你（二十二岁）",
                role = "2024 届 AI 超级个体",
                mood = "determined",
                side = "center",
                text = "既然没人给入场券，就用一人算力加真烟火，自己造一艘快艇。",
                innerThought = "少年气：AI比人便宜百倍？那就让它给我打工！",
            },
        },
        choicePrompt = "2024 算力平权之夜就在眼前。",
        choices = {
            {
                id = "prologue_begin_2024",
                title = "走进 2024 · 启动 AI 超级个体 OPC",
                subtitle = "凭开源智能体与真实烟火走向近未来",
                consequencePreview = "踏入 2024 AI 原生与超级个体轨道",
                riskTag = "算力破局",
                effects = { mood = 4, skill = { tech = 2 } },
                afterBeats = {},
            },
        },
    },
}

--- 七大时代岔路口的多拍互动剧场配置（严格对齐 EraChoiceService.ERA_CHOICES 的 era_key 与 option.id）
M.era_choice_theaters = {
    -- ===================== 1. 2011 实业与草根电商 =====================
    era_2011_ecommerce = {
        id = "SCENE_ERA_2011",
        eraYear = 2011,
        eraCardKey = "era_card_2008",
        chapterTag = "第一幕前传 · 纸箱与砖墙",
        location = "老城批发街 · 傍晚铁门前",
        timeTag = "2011.05.18 18:20 · 橙红晚霞",
        atmosphere = "warm_dusk",
        callbackCandidates = {},
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2011初夏，快递三轮首次堵满后街。房东举着十年租约，老周盯着淘宝仓叹气。",
            },
            {
                speakerId = "lao_zhou",
                speakerName = "老周",
                role = "夜市老摊主",
                portraitKey = "npc_lao_zhou",
                mood = "warm",
                side = "left",
                text = "网购听着神，可看得见的砖墙铺面才稳！现在房租没起飞，签十年躺着笑醒。",
                voiceTags = {
                    youth = "稳什么，先抢第一波网购风口！",
                    calc = "十年低租锁死成本，闭眼都不亏。",
                    ghost = "2015房租翻三倍时，你谢老周。",
                },
            },
            {
                speakerId = "mei_jie",
                speakerName = "梅姐",
                role = "炒粉摊老板娘",
                portraitKey = "npc_mei_jie",
                mood = "determined",
                side = "right",
                text = "单干太费钱！要么老乡合采压进价，要么胆子大点把辣酱装箱发全国——你拍板！",
                innerThought = "现实算盘：第一桶金押哪边，决定十年底盘。",
                voiceTags = {
                    youth = "辣酱发全国，直接杀穿电商！",
                    calc = "老乡合采省12%，先锁死毛利。",
                    ghost = "快递纸箱很快会淹没整条老街。",
                },
            },
        },
        optionMeta = {
            ecom_warehouse = {
                riskTag = "抢跑红利",
                consequencePreview = "线上客流大涨并提前吃进电商经验，但错过实体低租老铺窗口",
                memoryTag = "MEM_2011_ECOM",
                trustDelta = { mei_jie = 6 },
                afterBeats = {
                    {
                        speakerId = "mei_jie",
                        speakerName = "梅姐",
                        role = "炒粉摊老板娘",
                        portraitKey = "npc_mei_jie",
                        mood = "warm",
                        side = "right",
                        text = "好胆色！明儿姐帮你一起熬第一锅真空辣酱，让全中国都尝尝咱们南门味！",
                    },
                },
            },
            physical_corner_shop = {
                riskTag = "稳扎实体",
                consequencePreview = "锁定十年低租临街护城河与高声望，线上扩张节奏偏慢",
                memoryTag = "MEM_2011_OLD_SHOP",
                trustDelta = { lao_zhou = 10 },
                afterBeats = {
                    {
                        speakerId = "lao_zhou",
                        speakerName = "老周",
                        role = "夜市老摊主",
                        portraitKey = "npc_lao_zhou",
                        mood = "warm",
                        side = "left",
                        text = "这招稳！门头灯一挂，风再大也吹不散咱们的老街坊。",
                    },
                },
            },
            folk_partnership = {
                riskTag = "街坊同盟",
                consequencePreview = "进货永久省 12% 并深绑老周梅姐羁绊，未来寒冬多一层依靠",
                memoryTag = "MEM_2011_FOLK_ALLIANCE",
                trustDelta = { lao_zhou = 12, mei_jie = 12 },
                afterBeats = {
                    {
                        speakerId = "lao_zhou",
                        speakerName = "老周",
                        role = "夜市老摊主",
                        portraitKey = "npc_lao_zhou",
                        mood = "warm",
                        side = "left",
                        text = "行！明天凌晨四点批发市场碰头，咱们三条街的货合一块儿砍价！",
                    },
                },
            },
            ng_2011_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "兼具低租实业与电商爆品先手，现金与蓝图双收",
                memoryTag = "MEM_2011_ECOM",
                trustDelta = { lao_zhou = 10, mei_jie = 10 },
                afterBeats = {
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "你凭着多活一世的直觉同时落子两盘棋：前店热气腾腾，后仓胶带飞舞。",
                    },
                },
            },
        },
    },

    -- ===================== 2. 2015 移动支付与极光双创 =====================
    era_2015_mobile = {
        id = "SCENE_ERA_2015",
        eraYear = 2015,
        eraCardKey = "era_card_2015",
        chapterTag = "第一幕 · 热风与冷面",
        location = "极光咖啡馆与南门十字路口",
        timeTag = "2015.07.08 20:30 · 夏夜热风",
        atmosphere = "warm_dusk",
        callbackCandidates = { "MEM_2011_ECOM", "MEM_2011_OLD_SHOP", "MEM_2011_FOLK_ALLIANCE" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2015夏，小摊挂满扫码牌，外卖满20减18。落地窗内，顾明川轻叩桌面。",
            },
            {
                speakerId = "gu_mingchuan",
                speakerName = "顾明川",
                role = "天使投资人",
                portraitKey = "npc_gu_mingchuan",
                mood = "tense",
                side = "left",
                text = "移动支付把客流洗牌了。守铁板慢熬，还是拿流水上我的快车？上车不准减速。",
                innerThought = "现实算盘：听着像画饼，可别家全靠补贴抢地盘。",
                voiceTags = {
                    youth = "上车！二十二岁不赌何时赌？",
                    calc = "快车烧的钱，最后全算你股权。",
                    ghost = "明年补贴一停，一半快车翻沟。",
                },
            },
            {
                speakerId = "zhou_zijie",
                speakerName = "周子杰",
                role = "技术合伙人",
                portraitKey = "npc_zhou_zijie",
                mood = "determined",
                side = "right",
                text = "拿补贴也好、拿天使也罢，别被烧钱带进沟里。没真本事，寒冬一来全玩完。",
                innerThought = "2026残响：热钱滚烫，烫死过一半聪明人。",
                voiceTags = {
                    youth = "兄弟齐心，先干起来再说！",
                    calc = "先拿现金流，比画大饼实在。",
                    ghost = "热钱滚烫，烫死过一半聪明人。",
                },
            },
        },
        optionMeta = {
            qr_full_digital = {
                riskTag = "O2O 提速",
                consequencePreview = "线上客流永久 +25% 抢占移动支付红利，但需警惕后续平台抽成",
                memoryTag = "MEM_2015_QR_WAVE",
                trustDelta = { zhou_zijie = 6 },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "技术合伙人",
                        portraitKey = "npc_zhou_zijie",
                        mood = "warm",
                        side = "right",
                        text = "收到！今晚我就把扫码点单和熟客积分码连起来，别把老客全送给大平台。",
                    },
                },
            },
            aurora_angel_seed = {
                riskTag = "资本加速",
                consequencePreview = "公司资金与 PMF 飙升，提前直面资本增长节奏与顾明川审视",
                memoryTag = "MEM_2015_GAMBLE_TERM",
                trustDelta = { gu_mingchuan = 10, zhou_zijie = -2 },
                afterBeats = {
                    {
                        speakerId = "gu_mingchuan",
                        speakerName = "顾明川",
                        role = "天使投资人",
                        portraitKey = "npc_gu_mingchuan",
                        mood = "warm",
                        side = "left",
                        text = "有魄力。下周一早九点带着核心留存曲线来星云大厦，我给你引荐第一批种子客户。",
                    },
                },
            },
            brand_chain_standard = {
                riskTag = "守正慢火",
                consequencePreview = "沉淀永久客单溢价与蓝图，赢得周子杰与街坊深度信任",
                memoryTag = "MEM_2015_BRAND_CRAFT",
                trustDelta = { zhou_zijie = 10, lao_zhou = 8 },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "技术合伙人",
                        portraitKey = "npc_zhou_zijie",
                        mood = "warm",
                        side = "right",
                        text = "好，不凑补贴热闹，先把产品和口味做成金字招牌，咱们稳扎稳打！",
                    },
                },
            },
            ng_2015_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "躲开烧钱泥潭并同步吃满 O2O 与创投红利",
                memoryTag = "MEM_2015_CLEAN_EQUITY",
                trustDelta = { gu_mingchuan = 10, zhou_zijie = 10 },
                afterBeats = {
                    {
                        speakerId = "gu_mingchuan",
                        speakerName = "顾明川",
                        role = "天使投资人",
                        portraitKey = "npc_gu_mingchuan",
                        mood = "warm",
                        side = "left",
                        text = "你对移动周期的判断老辣得不像二十多岁的人。这轮条件，我按最干净的条款给你签。",
                    },
                },
            },
        },
    },

    -- ===================== 3. 2018 短视频算法与招牌（第二幕核心高潮） =====================
    era_2018_viral = {
        id = "SCENE_ERA_2018",
        eraYear = 2018,
        eraCardKey = "era_card_2018",
        chapterTag = "第二幕 · 算法与招牌",
        location = "南门夜市十字路口 · 霓虹补光灯下",
        timeTag = "2018.08.16 21:55 · 闷热霓虹夜",
        atmosphere = "neon_rush",
        callbackCandidates = { "MEM_2015_LINMO_EGG", "MEM_2015_GAMBLE_TERM", "MEM_2015_CLEAN_EQUITY", "MEM_2011_OLD_SHOP" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "阿柒30秒视频一夜破百万播放。摊前排起两条街长龙，三份邀约同时拍上油腻铁板。",
            },
            {
                speakerId = "a_qi",
                speakerName = "阿柒",
                role = "百万粉探店博主",
                portraitKey = "npc_a_qi",
                mood = "tense",
                side = "right",
                text = "最大MCN要投流搞加盟，条件是对赌加换预制料包。三个月就能套现一大笔。",
                innerThought = "现实算盘：税后快钱烫手，可孵化楼还等着续命。",
                voiceTags = {
                    youth = "三个月套现！先赚第一桶金！",
                    calc = "尊严不能抵税，可砸牌断复购。",
                    ghost = "签完这单，2020差评反噬你。",
                },
            },
            {
                speakerId = "mei_jie",
                speakerName = "梅姐",
                role = "隔壁老摊主",
                portraitKey = "npc_mei_jie",
                mood = "angry",
                side = "left",
                text = "换预制包？东街炸串签完火俩月就被骂倒闭！快钱烫手，砸招牌捡不回来。",
                voiceTags = {
                    youth = "老手艺太慢，风口不等人啊。",
                    calc = "她把分你的辣油端回自己车底。",
                    ghost = "梅姐骂人难听，却从没骗过你。",
                },
            },
            {
                speakerId = "zhou_zijie",
                speakerName = "周子杰",
                role = "技术合伙人",
                portraitKey = "npc_zhou_zijie",
                mood = "tense",
                side = "left",
                text = "我也反对预制料。不过拿今晚爆单曲线去见顾明川，倒能换一笔干净加速钱。",
                innerThought = "2026残响：流量像暴雨，退潮只剩一地泥。",
                voiceTags = {
                    youth = "把街头人气写成BP砸翻创投圈！",
                    calc = "用数据换融资，比卖料包划算。",
                    ghost = "流量像暴雨，退潮只剩一地泥。",
                },
            },
        },
        conditionalBeats = {
            {
                requireFlag = "MEM_2015_GAMBLE_TERM",
                beat = {
                    speakerId = "gu_mingchuan",
                    speakerName = "顾明川（语音留言）",
                    role = "天使投资人",
                    portraitKey = "npc_gu_mingchuan",
                    mood = "tense",
                    side = "right",
                    text = "别忘了当年你签下的对赌钟表还在走。下季度营收增长，必须让我看见数字。",
                },
            },
        },
        optionMeta = {
            mcn_blitz = {
                riskTag = "高现金 / 口碑反噬",
                consequencePreview = "立即变现 +¥15,000 与高流量，但心态承压，2020 将遭遇老街坊翻旧账与差评危机",
                memoryTag = "MEM_2018_MCN_SOLD",
                trustDelta = { mei_jie = -12, a_qi = -8, zhou_zijie = -6 },
                afterBeats = {
                    {
                        speakerId = "mei_jie",
                        speakerName = "梅姐",
                        role = "隔壁老摊主",
                        portraitKey = "npc_mei_jie",
                        mood = "sad",
                        side = "left",
                        text = "……行吧，年轻人想挣快钱姐拦不住。只是铁板少了真焦香，以后别后悔。",
                    },
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "落笔那晚收款音响到天亮。余额暴涨，你却第一次不敢看梅姐和老周的眼。",
                    },
                },
            },
            craft_word_of_mouth = {
                riskTag = "守正慢火 / 永久溢价",
                consequencePreview = "放弃短期快钱，换取永久 +15% 客单溢价与全街区信任，2020 寒冬收获厚重回响",
                memoryTag = "MEM_2018_CRAFT_KEEP",
                trustDelta = { mei_jie = 14, a_qi = 12, lao_zhou = 10 },
                afterBeats = {
                    {
                        speakerId = "a_qi",
                        speakerName = "阿柒",
                        role = "百万粉探店博主",
                        portraitKey = "npc_a_qi",
                        mood = "warm",
                        side = "right",
                        text = "（揉烂合同扔进垃圾桶）我就赌你不签！这回免费拍条《南门不贴牌》！",
                    },
                },
            },
            angel_pitch_fasttrack = {
                riskTag = "双线跃迁 / 资本加压",
                consequencePreview = "把线下人气转化为公司融资筹码（公司 +¥12,000 / PMF+20%），加速向创业主航道跃迁",
                memoryTag = "MEM_2018_PITCH_CAPITAL",
                trustDelta = { gu_mingchuan = 12, zhou_zijie = 8 },
                afterBeats = {
                    {
                        speakerId = "gu_mingchuan",
                        speakerName = "顾明川",
                        role = "星云资本合伙人",
                        portraitKey = "npc_gu_mingchuan",
                        mood = "warm",
                        side = "left",
                        text = "聪明。没被贴牌快钱冲昏头，把街头复购做成了数据资产——这笔增资我批了。",
                    },
                },
            },
            ng_2018_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "避开 MCN 割韭菜陷阱，直建高粘性私域矩阵与孵化楼双核闭环",
                memoryTag = "MEM_2018_CRAFT_KEEP",
                trustDelta = { mei_jie = 10, a_qi = 12, zhou_zijie = 10 },
                afterBeats = {
                    {
                        speakerId = "a_qi",
                        speakerName = "阿柒",
                        role = "百万粉探店博主",
                        portraitKey = "npc_a_qi",
                        mood = "warm",
                        side = "right",
                        text = "老天，你居然提前算到了算法抽水这步棋！私域社群这套打法，我跟着你学定了！",
                    },
                },
            },
        },
    },

    -- ===================== 4. 2020 停摆与微光（第三幕核心高潮） =====================
    era_2020_resilience = {
        id = "SCENE_ERA_2020",
        eraYear = 2020,
        eraCardKey = "era_card_2020",
        chapterTag = "第三幕 · 停摆与微光",
        location = "南门夜市雨棚下 · 空荡的长街",
        timeTag = "2020.03.14 21:30 · 冷雨微光",
        atmosphere = "rain_night",
        callbackCandidates = { "MEM_2015_LINMO_EGG", "MEM_2018_CRAFT_KEEP", "MEM_2018_MCN_SOLD", "MEM_2018_HELP_MEIJIE" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2020春，冷雨砸在卷帘门上。四十天零堂食，隔壁三家老店昨晚刚贴红转让纸。",
            },
            {
                speakerId = "lao_chen",
                speakerName = "老陈",
                role = "街道办保供协调员",
                portraitKey = "npc_lao_chen",
                mood = "determined",
                side = "left",
                text = "我拿工龄替你担保抢下保供名额。外头有人高价收料倒卖，隔壁也在对折甩铺。",
            },
            {
                speakerId = "chen_xiaoman",
                speakerName = "陈小满",
                role = "运营总监",
                portraitKey = "npc_chen_xiaoman",
                mood = "tense",
                side = "right",
                text = "团购群涌进八百户问酱包。做高毛利接龙一周救活现金，平价保供得咬牙硬扛。",
                innerThought = "现实算盘：守义气掏空腰包，发难财毁一辈子。",
                voiceTags = {
                    youth = "抄底对折铺，赌城重启翻倍！",
                    calc = "高毛利接龙救现金，平价掉血。",
                    ghost = "寒冬里留人情，未来能救命。",
                },
            },
        },
        conditionalBeats = {
            {
                requireFlag = "MEM_2018_MCN_SOLD",
                beat = {
                    speakerId = "lao_chen",
                    speakerName = "老陈",
                    role = "街道办保供协调员",
                    portraitKey = "npc_lao_chen",
                    mood = "tense",
                    side = "left",
                    text = "街坊群还在翻你2018换预制料的旧账。今年这一步走稳，才赢回人心。",
                },
            },
            {
                requireFlag = "MEM_2018_CRAFT_KEEP",
                beat = {
                    speakerId = "lao_chen",
                    speakerName = "老陈",
                    role = "街道办保供协调员",
                    portraitKey = "npc_lao_chen",
                    mood = "warm",
                    side = "left",
                    text = "群里全在刷屏点赞！都说2018没被快钱带歪的老板，2020保供肯定信得过！",
                },
            },
        },
        optionMeta = {
            fair_price_supply = {
                riskTag = "义气守望 / 口碑封神",
                consequencePreview = "收益较薄但收获老陈与整条街的终身信任，写入 2030 城市暖闻与终局信件",
                memoryTag = "MEM_2020_FAIR_SUPPLY",
                trustDelta = { lao_chen = 20, chen_xiaoman = 10, su_nian = 8 },
                afterBeats = {
                    {
                        speakerId = "lao_chen",
                        speakerName = "老陈",
                        role = "街道办保供协调员",
                        portraitKey = "npc_lao_chen",
                        mood = "warm",
                        side = "left",
                        text = "痛快！我这就把红袖章和保供灯拉上——今晚南门这口热锅，咱爷俩一起扛到天明！",
                    },
                },
            },
            community_group_buy = {
                riskTag = "高现金回血",
                consequencePreview = "迅速回笼 +¥22,000 现金并跑通永久冷链团购，但少了些街头堂食的面对面温度",
                memoryTag = "MEM_2020_GROUP_BUY",
                trustDelta = { chen_xiaoman = 8, lao_chen = 4 },
                afterBeats = {
                    {
                        speakerId = "chen_xiaoman",
                        speakerName = "陈小满",
                        role = "运营总监",
                        portraitKey = "npc_chen_xiaoman",
                        mood = "determined",
                        side = "right",
                        text = "第一批六百份家庭酱包接龙秒空！老板，咱们这个春天活下来了！",
                    },
                },
            },
            bottom_fish_shop = {
                riskTag = "逆周期豪赌",
                consequencePreview = "以对折长约抄底临街旺铺（Lv3/Lv4 永久半价），赌城市重启后的爆发红利",
                memoryTag = "MEM_2020_BOTTOM_FISH",
                trustDelta = { gu_mingchuan = 12, lao_zhou = 6 },
                afterBeats = {
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "空荡长街上，你接过临街老铺的铜钥匙。全街说你疯了，可你赌城会重启。",
                    },
                },
            },
            ng_2020_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "冷链保供与逆势抄底双线收割，既守口碑又锁黄金地段",
                memoryTag = "MEM_2020_FAIR_SUPPLY",
                trustDelta = { lao_chen = 16, chen_xiaoman = 12 },
                afterBeats = {
                    {
                        speakerId = "lao_chen",
                        speakerName = "老陈",
                        role = "街道办保供协调员",
                        portraitKey = "npc_lao_chen",
                        mood = "warm",
                        side = "left",
                        text = "一分没涨还保住空铺没荒废，老陈活到五十头一回见这么稳的年轻人！",
                    },
                },
            },
        },
    },

    -- ===================== 5. 2023 硅基与肉身（第四幕核心高潮） =====================
    era_2023_ai_wave = {
        id = "SCENE_ERA_2023",
        eraYear = 2023,
        eraCardKey = "era_card_2023",
        chapterTag = "第四幕 · 硅基与肉身",
        location = "灵犀 AI 智创港 · 玻璃会议室",
        timeTag = "2023.06.20 20:15 · 蓝光夜色",
        atmosphere = "cold_office",
        callbackCandidates = { "MEM_2015_NAPKIN_BP", "MEM_2020_KEEP_XIAOMAN", "MEM_2020_CUT_COST", "MEM_2020_FAIR_SUPPLY", "MEM_2023_LU_PARTNER" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2023夏，灵犀AI十秒跑完五人一周的客服排班。玻璃会议室死寂了整整半分钟。",
            },
            {
                speakerId = "gu_mingchuan",
                speakerName = "顾明川",
                role = "资深投资人",
                portraitKey = "npc_gu_mingchuan",
                mood = "tense",
                side = "left",
                text = "转AI一人公司砍冗余人力，利润率下月翻倍。时代换引擎时，心软最贵。",
            },
            {
                speakerId = "zhou_zijie",
                speakerName = "周子杰",
                role = "联合创始人 / CTO",
                portraitKey = "npc_zhou_zijie",
                mood = "angry",
                side = "right",
                text = "小满2020差点贴房租帮咱扛寒冬，模型刚通就踢人？那和星云裁陆志远有啥区别！",
            },
            {
                speakerId = "chen_xiaoman",
                speakerName = "陈小满",
                role = "运营负责人",
                portraitKey = "npc_chen_xiaoman",
                mood = "sad",
                side = "right",
                text = "老板别为难，怎么选我都认。我只想知道，这新世界里还需不需要活人？",
                innerThought = "2026残响：算力平权后，人心也被标了价。",
                voiceTags = {
                    youth = "全员武装AI，一个都不丢下！",
                    calc = "裁掉人力，下月利润立刻翻倍。",
                    ghost = "算力平权后，人心也被标了价。",
                },
            },
        },
        conditionalBeats = {
            {
                requireFlag = "MEM_2020_KEEP_XIAOMAN",
                beat = {
                    speakerId = "chen_xiaoman",
                    speakerName = "陈小满",
                    role = "运营负责人",
                    portraitKey = "npc_chen_xiaoman",
                    mood = "warm",
                    side = "right",
                    text = "我偷偷在夜校啃完了提示词工程——2020您没弃我，今年我绝不拖后腿。",
                },
            },
        },
        optionMeta = {
            opc_pure_ai = {
                riskTag = "极致人效 / 团队疏离",
                consequencePreview = "公司资金与技术壁垒飙升，但周子杰与小满信任受损，未来办公室归于寂静",
                memoryTag = "MEM_2023_AI_COLD",
                trustDelta = { gu_mingchuan = 12, zhou_zijie = -14, chen_xiaoman = -12 },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "联合创始人 / CTO",
                        portraitKey = "npc_zhou_zijie",
                        mood = "sad",
                        side = "right",
                        text = "……行，最合商业逻辑。我帮你跑稳最后一套自动化部署，再想想自己的路。",
                    },
                },
            },
            ai_plus_flagship = {
                riskTag = "虚实共生",
                consequencePreview = "筹集 ¥38,000 冲刺实体旗舰店，以冷算法滋养热烟火",
                memoryTag = "MEM_2023_AI_RETAIL",
                trustDelta = { lao_zhou = 10, mei_jie = 8, zhou_zijie = 6 },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "联合创始人 / CTO",
                        portraitKey = "npc_zhou_zijie",
                        mood = "warm",
                        side = "right",
                        text = "拿 AI 算损耗和备料，把人留给热铁板和老街坊——这方案我举双手赞成！",
                    },
                },
            },
            keep_brotherhood = {
                riskTag = "人机铁军 / 情义无价",
                consequencePreview = "零裁员全员升级 AI 协同，锁定周子杰与陈小满最高命运结局，心态飙升",
                memoryTag = "MEM_2023_AI_HUMAN",
                trustDelta = { zhou_zijie = 20, chen_xiaoman = 22, gu_mingchuan = 4 },
                afterBeats = {
                    {
                        speakerId = "chen_xiaoman",
                        speakerName = "陈小满",
                        role = "品牌增长合伙人",
                        portraitKey = "npc_chen_xiaoman",
                        mood = "warm",
                        side = "right",
                        text = "（红了眼）谢谢老板！咱们这支不散伙的队伍配上AI，肯定比冷脚本走得远！",
                    },
                    {
                        speakerId = "gu_mingchuan",
                        speakerName = "顾明川",
                        role = "资深投资人",
                        portraitKey = "npc_gu_mingchuan",
                        mood = "bitter_smile",
                        side = "left",
                        text = "你们啊，真让人没脾气。好吧，我拭目以待你们这套“有温度的效率”能走多远。",
                    },
                },
            },
            ng_2023_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "全员武装智能体同时反哺旗舰实体，利润与人心双赢",
                memoryTag = "MEM_2023_AI_HUMAN",
                trustDelta = { zhou_zijie = 16, chen_xiaoman = 16, gu_mingchuan = 10 },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "联合创始人 / CTO",
                        portraitKey = "npc_zhou_zijie",
                        mood = "warm",
                        side = "right",
                        text = "既不负队友，又不负账面——你这家伙，永远总能找到第三条路！",
                    },
                },
            },
        },
    },

    -- ===================== 6. 2027 近未来前哨 =====================
    era_2027_nearfuture = {
        id = "SCENE_ERA_2027",
        eraYear = 2027,
        eraCardKey = "era_card_2023",
        chapterTag = "第五幕前哨 · 效率与心跳",
        location = "南门夜市改造区 · 无人机航道下",
        timeTag = "2027.09.12 19:50 · 暮紫微风",
        atmosphere = "future_dawn",
        callbackCandidates = { "MEM_2023_AI_HUMAN", "MEM_2023_AI_COLD", "MEM_2023_LU_PARTNER", "MEM_2020_FAIR_SUPPLY" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "2027秋，无人机掠过南门。满街换上无人熟食柜，老周扶腰把亮铁板递给你。",
            },
            {
                speakerId = "lao_zhou",
                speakerName = "老周",
                role = "退休夜市引路人",
                portraitKey = "npc_lao_zhou",
                mood = "warm",
                side = "left",
                text = "机器刷酱快，可它记不住谁不吃香菜、谁刚失恋要加蛋。这条街留不留热气看你了。",
            },
            {
                speakerId = "lu_zhiyuan",
                speakerName = "陆志远",
                role = "海外渠道合伙人",
                portraitKey = "npc_lu_zhiyuan",
                mood = "determined",
                side = "right",
                text = "海外智能体订阅正爆发，出海三年再造一个量级。留守老街还是奔向全球，你定。",
                innerThought = "2026残响：信号滋啦断了，往后全靠自己。",
                voiceKind = "ghost_dead",
                voiceTags = {
                    youth = "杀向海外，把南门品牌卖全球！",
                    calc = "美元订阅利润，十倍于铁板摊。",
                    ghost = "[信号中断 · 2027 未知海域]",
                    ghost_dead = "[信号中断 · 2027 未知海域]",
                },
            },
        },
        optionMeta = {
            agent_global_saas = {
                riskTag = "全球算力杠杆",
                consequencePreview = "出海订阅营收爆发，迈向顶级财富与科技赛道",
                memoryTag = "MEM_2027_FULL_AUTO",
                trustDelta = { lu_zhiyuan = 12, gu_mingchuan = 10 },
                afterBeats = {
                    {
                        speakerId = "lu_zhiyuan",
                        speakerName = "陆志远",
                        role = "海外渠道合伙人",
                        portraitKey = "npc_lu_zhiyuan",
                        mood = "warm",
                        side = "right",
                        text = "定下了！明早飞新加坡签亚太节点，让全球都用上从南门写出来的产品！",
                    },
                },
            },
            human_warmth_flagship = {
                riskTag = "稀缺人情溢价",
                consequencePreview = "替老周留住南门最后一份手温，成为自动时代的全城治愈地标",
                memoryTag = "MEM_2027_KEEP_FIRE",
                trustDelta = { lao_zhou = 18, su_nian = 10, mei_jie = 10 },
                afterBeats = {
                    {
                        speakerId = "lao_zhou",
                        speakerName = "老周",
                        role = "退休夜市引路人",
                        portraitKey = "npc_lao_zhou",
                        mood = "warm",
                        side = "left",
                        text = "（笑出泪花）好！只要铁板还滋啦响着，南门就不会变成冷冰冰的铁盒子！",
                    },
                },
            },
            community_care_network = {
                riskTag = "长青社区刚需",
                consequencePreview = "把轻科技接入银发与便民网，收获极佳健康与邻里口碑",
                memoryTag = "MEM_2027_COMMUNITY_NET",
                trustDelta = { lao_chen = 16, su_nian = 12 },
                afterBeats = {
                    {
                        speakerId = "lao_chen",
                        speakerName = "老陈",
                        role = "街道荣誉顾问",
                        portraitKey = "npc_lao_chen",
                        mood = "warm",
                        side = "left",
                        text = "不会用智能手机的大爷大妈也能按时吃上热乎饭——这才是科技该干的正经事！",
                    },
                },
            },
            ng_2027_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "海外智能体赚美元利润，反哺南门有温度的实体手艺",
                memoryTag = "MEM_2027_KEEP_FIRE",
                trustDelta = { lao_zhou = 14, lu_zhiyuan = 14 },
                afterBeats = {
                    {
                        speakerId = "lao_zhou",
                        speakerName = "老周",
                        role = "退休夜市引路人",
                        portraitKey = "npc_lao_zhou",
                        mood = "warm",
                        side = "left",
                        text = "外头赚世界的钱，家门口守老街的灯，你这一生没白重来！",
                    },
                },
            },
        },
    },

    -- ===================== 7. 2030 十五载回信（第五幕高潮） =====================
    era_2030_letter = {
        id = "SCENE_ERA_2030",
        eraYear = 2030,
        eraCardKey = "era_card_2035",
        chapterTag = "第五幕 · 还没发生的明天",
        location = "南门纪念碑 · 智慧光弧门廊下",
        timeTag = "2030.06.28 20:15 · 香槟破晓色晚霞",
        atmosphere = "future_dawn",
        callbackCandidates = {
            "MEM_2015_SUNIAN_ARCH",
            "MEM_2015_LINMO_EGG",
            "MEM_2020_SUNIAN_CALL",
            "MEM_2020_MISSED_CALL",
            "MEM_2020_FAIR_SUPPLY",
            "MEM_2023_AI_HUMAN",
            "MEM_2027_KEEP_FIRE",
        },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "一晃多年，南门亮起金色光弧，旧拱门仍留着。苏念夹着泛黄车票冲你笑。",
            },
            {
                speakerId = "su_nian",
                speakerName = "苏念",
                role = "独立设计策展人",
                portraitKey = "npc_su_nian",
                mood = "warm",
                side = "right",
                text = "从走出这扇拱门到现在，风口换了五茬。当年彻夜失眠的坎，回头看竟都成了笑谈。",
            },
            {
                speakerId = "su_nian",
                speakerName = "苏念",
                role = "独立设计策展人",
                portraitKey = "npc_su_nian",
                mood = "determined",
                side = "right",
                text = "再过五年就是2035毕业大聚。趁晚风正好，最后五年你押给什么？",
                innerThought = "2026残响：旧机黑屏了，这次不为谁活。",
                voiceKind = "ghost_dead",
                voiceTags = {
                    youth = "最后五年，再冲一次十城版图！",
                    calc = "收官变现，比虚名踏实得多。",
                    ghost = "[信号中断 · 2027 未知海域]",
                    ghost_dead = "[信号中断 · 2027 未知海域]",
                },
            },
        },
        conditionalBeats = {
            {
                requireFlag = "MEM_2020_SUNIAN_CALL",
                beat = {
                    speakerId = "su_nian",
                    speakerName = "苏念",
                    role = "独立设计策展人",
                    portraitKey = "npc_su_nian",
                    mood = "warm",
                    side = "right",
                    text = "谢谢你2020冷雨夜没按静音。因为那把伞，这十年我从没觉得自己孤单。",
                },
            },
            {
                requireFlag = "MEM_2020_MISSED_CALL",
                beat = {
                    speakerId = "su_nian",
                    speakerName = "苏念",
                    role = "独立设计策展人",
                    portraitKey = "npc_su_nian",
                    mood = "bitter_smile",
                    side = "right",
                    text = "2020那晚咱俩各自淋了雨，但看你走到今天眼里还有火，我真心替你高兴。",
                },
            },
        },
        optionMeta = {
            toast_original_heart = {
                riskTag = "初心释怀",
                consequencePreview = "彻底抚平过往遗憾（遗憾 -15），深化苏念羁绊，温柔迈入 2035",
                memoryTag = "MEM_2030_ORIGINAL_HEART",
                trustDelta = { su_nian = 18 },
                afterBeats = {
                    {
                        speakerId = "su_nian",
                        speakerName = "苏念",
                        role = "独立设计策展人",
                        portraitKey = "npc_su_nian",
                        mood = "warm",
                        side = "right",
                        text = "敬当年那个手心冒汗、却还是迈出南门的你！2035 重逢，不见不散。",
                    },
                },
            },
            mentor_next_gen = {
                riskTag = "薪火相传",
                consequencePreview = "设立南门毕业生微基金，把老周当年借车的善意传给下一代，声望登顶",
                memoryTag = "MEM_2030_MENTOR_FUND",
                trustDelta = { su_nian = 14, lao_zhou = 18 },
                afterBeats = {
                    {
                        speakerId = "su_nian",
                        speakerName = "苏念",
                        role = "独立设计策展人",
                        portraitKey = "npc_su_nian",
                        mood = "warm",
                        side = "right",
                        text = "基金的视觉徽标我来免费画——就画一辆挂着暖黄灯泡的二手铁皮推车，怎么样？",
                    },
                },
            },
            expand_horizon = {
                riskTag = "十城蓝图",
                consequencePreview = "携南门智慧品牌迈向十座新城，冲刺商业版图与资产巅峰",
                memoryTag = "MEM_2030_TEN_CITIES",
                trustDelta = { su_nian = 8, gu_mingchuan = 12 },
                afterBeats = {
                    {
                        speakerId = "su_nian",
                        speakerName = "苏念",
                        role = "独立设计策展人",
                        portraitKey = "npc_su_nian",
                        mood = "determined",
                        side = "right",
                        text = "那等你的第十座城开业时，别忘了给老街坊留第一张请柬！",
                    },
                },
            },
            ng_2030_prophet = {
                riskTag = "二周目先知",
                consequencePreview = "两世记忆交汇，遗憾全面清零，挚友齐聚南门",
                memoryTag = "MEM_2030_ORIGINAL_HEART",
                trustDelta = { su_nian = 22, lao_zhou = 15, zhou_zijie = 15 },
                afterBeats = {
                    {
                        speakerId = "su_nian",
                        speakerName = "苏念",
                        role = "独立设计策展人",
                        portraitKey = "npc_su_nian",
                        mood = "warm",
                        side = "right",
                        text = "我总觉得你像早就把这些年排练过一遍似的……真好，这一次没留遗憾。",
                    },
                },
            },
        },
    },
}

--- 2027 近未来前哨独立插曲剧场（专供 2015 经典轨在 2023->2030 间或 2027 触发）
M.outpost_2027 = {
    id = "SCENE_2027_OUTPOST",
    kind = "main_beat",
    eraYear = 2027,
    eraCardKey = "era_card_2023",
    chapterTag = "幕间插曲 · 2027 近未来前哨",
    location = "南门夜市老转角 · 深夜最后一炉火",
    timeTag = "2027.11.03 22:50 · 初冬微霜",
    atmosphere = "future_dawn",
    callbackCandidates = { "MEM_2015_LINMO_EGG", "MEM_2020_FAIR_SUPPLY", "MEM_2023_AI_HUMAN", "MEM_2023_AI_COLD" },
    beats = {
        {
            speakerId = "narrator",
            speakerName = "旁白",
            isNarration = true,
            text = "2027初冬，九成宵夜归了无人柜。老周擦净铁皮车，抬头看无人机航灯。",
        },
        {
            speakerId = "lao_zhou",
            speakerName = "老周",
            role = "南门引路人",
            portraitKey = "npc_lao_zhou",
            mood = "warm",
            side = "left",
            text = "医生不让久站了。街道问老摊改不改无人售货亭——省人、利润高，你想怎么改？",
            innerThought = "2026残响：没有记忆，这一步第一次无剧透。",
            voiceKind = "ghost_dead",
            voiceTags = {
                youth = "铁板绝不拆，人情比算法稀缺！",
                calc = "无人亭零人工，毛利拉满不香吗？",
                ghost = "[信号中断 · 2027 未知海域]",
                ghost_dead = "[信号中断 · 2027 未知海域]",
            },
        },
    },
    choicePrompt = "面对全自动化浪潮与老周递来的铁铲，你如何回应 2027？",
    choices = {
        {
            id = "outpost_2027_keep_fire",
            title = "接过铁铲：不拆老摊，留住南门最后一口真人铁板",
            subtitle = "用 AI 管供应链，但把面向街坊的那口热铁板留给活人手温",
            consequencePreview = "种下【南门余温】长期记忆，老周与全街区口碑跃升",
            riskTag = "守住人情",
            memoryTag = "MEM_2027_KEEP_FIRE",
            effects = { rep = 14, mood = 14, npc_affinity = { lao_zhou = 20 }, npc_trust = { lao_zhou = 20 } },
            afterBeats = {
                {
                    speakerId = "lao_zhou",
                    speakerName = "老周",
                    role = "南门荣誉顾问",
                    portraitKey = "npc_lao_zhou",
                    mood = "warm",
                    side = "left",
                    text = "哈哈，我就知道你小子舍不得！那这把铁铲归你了，我安心享清福去喽！",
                },
            },
        },
        {
            id = "outpost_2027_full_auto",
            title = "升级智能无人热食亭，把老周的手艺写成精准控温算法",
            subtitle = "让科技延续老味道，同时彻底解放体力与扩张效率",
            consequencePreview = "获得 ¥14,000 现金与技术加成，但老周略感怅然",
            riskTag = "效率革新",
            memoryTag = "MEM_2027_FULL_AUTO",
            effects = { cash = 14000, skill = { tech = 6 }, npc_affinity = { lao_zhou = 4 }, npc_trust = { lao_zhou = 2 } },
            afterBeats = {
                {
                    speakerId = "lao_zhou",
                    speakerName = "老周",
                    role = "退休老掌柜",
                    portraitKey = "npc_lao_zhou",
                    mood = "bitter_smile",
                    side = "left",
                    text = "也对，时代总要往前滚。只要这味道还能让下班晚的孩子吃口热乎的，就中。",
                },
            },
        },
    },
}

--- 2035 毕业重逢：各 NPC 专属重逢致辞（按本局羁绊前三动态登台，兼容全毕业轨）
M.epilogue_2035_npc_lines = {
    su_nian = {
        high = "一晃走到 2035，红砖拱门上的爬山虎换了几茬。幸好回头看时，你一直在伸手能够到的地方。",
        mid = "从当年毕业夏雨走到 2035 晨曦，谢谢你曾是我青春里最亮的风。祝下半场自在滚烫。",
    },
    zhou_zijie = {
        high = "当年咖啡馆那张被油笔划花的纸巾，我还锁在保险柜里！老伙计，这一程咱俩没给当年丢人！",
        mid = "兜兜转转走到 2035，哪怕中途路岔开过，当年在 101 改 Bug 熬出的底气，够我吹一辈子。",
    },
    chen_xiaoman = {
        high = "老板，当年在招聘亭发抖的应届生，今天也能替您撑场子了。谢谢当年没把我当可替换螺丝钉。",
        mid = "一转眼到了 2035，换过几家公司，最怀念的还是当年南门孵化楼 101 那个闷热角落。",
    },
    lu_zhiyuan = {
        high = "当年在星云楼下拿高管架子敲打你，真该自罚三杯！谢谢 2020 那碗热冷面，帮我站直了腰杆。",
        mid = "大厂潮水起起落落，最后能坐回同桌喝酒的老友没几个。敬你，也敬我们熬过来的这些年。",
    },
    gu_mingchuan = {
        high = "我投过两百多个创始人，大多顺风飘、逆风散。唯独你算得清现金流又守得住底线，漂亮。",
        mid = "市场从不讲情怀，但时间会奖励清醒的人。2035 重逢快乐，你交出了一份体面的答卷。",
    },
    lin_mo = {
        high = "新书签名版带给你了，第一章还是写暴雨夜那颗多加的煎蛋。老友，谢谢那晚你留了热锅。",
        mid = "当年加班路过你小摊的年轻人都快步入中年啦。好在每次回南门，闻见焦香心里还是热的。",
    },
    lao_zhou = {
        high = "看看，当年焊了三块补丁的二手铁皮车，愣让你推出条康庄大道！老头子这辈子最得意借车给你。",
        mid = "一眨眼到 2035 喽！记着老周的话，钱挣够花就行，身子骨和热乎饭可别耽误。",
    },
    mei_jie = {
        high = "闺女下月结婚，主桌最靠前的位子早给你留好了！当年最难那晚你伸的手，姐记一辈子。",
        mid = "老街坊如今都过上好日子啦！来，趁热尝尝姐新炖的秘制卤味，不收你钱！",
    },
    lao_chen = {
        high = "当年画在地上的黄线早褪色了，可你 2020 守住的口碑全街坊记到今天。老陈退了，故事交你讲。",
        mid = "风吹雨打一路走到今天，把小摊守成口碑、把公司做得体面，你小子给南门争光了！",
    },
    a_qi = {
        high = "《南门焦香》今晚首映，全片最动人的镜头是你站在铁板后的眼睛。谢谢你让我信真实赢过算法。",
        mid = "短视频都变成全息影像了，翻回 2018 那条探店原片，依然是我拍过最带烟火气的一条。",
    },
}

-- ============================================================================
-- Sprint 2 新增：3 声部脑内微吐槽默认词库（供 EvaluateInnerVoice 兜底与 2027+ 失声态）
-- ============================================================================
M.inner_voice_defaults = {
    ghost_dead_text = "[信号中断 · 2027 未知海域]",
    by_era = {
        [2015] = {
            youth = "二十二岁，输光了也就重头再来！",
            calc = "先算清回本周期，别拿情怀垫账。",
            ghost = "十一年后你会替今晚的怂买单。",
        },
        [2018] = {
            youth = "风口拍脸上，不冲等啥时候？",
            calc = "流量暴涨背后，全标好了违约价。",
            ghost = "别信网红快钱，退潮全是官司。",
        },
        [2020] = {
            youth = "满街关门？那正好轮到我亮招牌！",
            calc = "账上现金不够三个月就别装圣人。",
            ghost = "今年救过谁，往后十年谁救你。",
        },
        [2023] = {
            youth = "一人配AI，直接掀翻大厂桌子！",
            calc = "算力砍成本真香，人心账先放放。",
            ghost = "2026工位，AI替你写满空话。",
        },
        [2027] = {
            youth = "没剧透才刺激，这次自己写结局！",
            calc = "效率溢出后，稀缺的反而值高价。",
            ghost = "[信号中断 · 2027 未知海域]",
        },
    },
}

-- ============================================================================
-- Sprint 2 新增：铁板「以做代说」无声触发剧场（每拍 <=38 字，零说教）
-- ============================================================================
M.deed_scenes = {
    SCENE_DEED_2015_LINMO_EGG = {
        id = "SCENE_DEED_2015_LINMO_EGG",
        kind = "silent_deed",
        deedId = "linmo_free_egg",
        eraYear = 2015,
        eraCardKey = "era_card_2015",
        chapterTag = "铁板无声 · 暴雨夜多打的蛋",
        location = "南门夜市雨棚下 · 凌晨",
        timeTag = "暴雨夜 · 00:24",
        atmosphere = "rain_night",
        callbackCandidates = {},
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "林默余额停在¥11.4。你没吭声，往他¥8原味冷面里多磕了颗煎蛋。",
                innerThought = "现实算盘：成本多一块五，不亏。",
                voiceTags = {
                    youth = "一顿宵夜算啥，老子请得起！",
                    calc = "成本一块五，换个铁杆回头客。",
                    ghost = "当年没人给你多打过那颗蛋。",
                },
            },
            {
                speakerId = "lin_mo",
                speakerName = "林默",
                role = "深夜加班新人",
                portraitKey = "npc_lin_mo",
                mood = "sad",
                side = "right",
                text = "老板，我只点了原味……你打错了，这蛋钱我……",
            },
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "你摆手盖上饭盒按了免单。他低头盯了两秒，把热袋揣进湿衬衫，转身走入暴雨。",
                innerThought = "他把那颗没算钱的蛋，夹进了辞职信里。",
                voiceTags = {
                    youth = "雨夜江湖，点到为止才够帅！",
                    calc = "免单少收八块，口碑值翻十倍。",
                    ghost = "这颗蛋会在2020春天飞回来。",
                },
            },
        },
        choicePrompt = "雨声砸响铁皮棚，你转身继续翻下一张面皮：",
        choices = {
            {
                id = "deed_linmo_egg_ack",
                title = "收好空蛋壳 · 接着出餐",
                subtitle = "不追问、不煽情，滚烫铁板自会记住这一晚",
                consequencePreview = "永久刻录【暴雨夜多打的蛋】，写入终局热敏账单",
                riskTag = "以做代说",
                memoryTag = "MEM_2015_LINMO_EGG",
                unlockSecret = "sec_lin_1",
                effects = { mood = 8, rep = 6, npc_affinity = { lin_mo = 18 }, npc_trust = { lin_mo = 18 } },
                afterBeats = {},
            },
        },
    },

    SCENE_DEED_2020_LU_SPICY = {
        id = "SCENE_DEED_2020_LU_SPICY",
        kind = "silent_deed",
        deedId = "lu_extra_spicy",
        eraYear = 2020,
        eraCardKey = "era_card_2020",
        chapterTag = "铁板无声 · 两勺暴辣酱",
        location = "南门夜市摊前 · 塑料矮凳",
        timeTag = "2020.11.14 23:48 · 寒风",
        atmosphere = "rain_night",
        callbackCandidates = {},
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "穿西装拎纸箱的陆志远要不加辣。你没问裁员，反手刷了两勺梅姐秘制暴辣酱。",
                innerThought = "现实算盘：中年男人崩时，缺个借口。",
                voiceTags = {
                    youth = "让他痛痛快快出把汗！",
                    calc = "给足体面，比廉价安慰值钱。",
                    ghost = "被辣哭，比被裁哭好听多了。",
                },
            },
            {
                speakerId = "lu_zhiyuan",
                speakerName = "陆志远",
                role = "前星云科技总监",
                portraitKey = "npc_lu_zhiyuan",
                mood = "sad",
                side = "left",
                text = "咳……老板你这辣椒下死手了，呛得眼泪直掉。……真他妈辣啊。",
            },
            {
                speakerId = "lu_zhiyuan",
                speakerName = "陆志远",
                role = "前星云科技总监",
                portraitKey = "npc_lu_zhiyuan",
                mood = "warm",
                side = "left",
                text = "对了，箱底有本星云海外客户名录没锈。往后想出海……算老哥一份？",
                innerThought = "2026残响：两勺辣油，换半张出海船票。",
                voiceTags = {
                    youth = "成交！咱俩联手杀穿海外！",
                    calc = "十块成本撬动百万渠道，血赚！",
                    ghost = "两勺辣油，换来最硬出海战友。",
                },
            },
        },
        choicePrompt = "他抹了把脸，把那本磨破边的通讯录推到铁板边：",
        choices = {
            {
                id = "deed_lu_spicy_ack",
                title = "递两张纸巾：陆哥，开春出海见",
                subtitle = "不戳破他的狼狈，直接把他重新拉回牌桌",
                consequencePreview = "永久刻录【两勺暴辣换出海人脉】，解锁陆志远战友线",
                riskTag = "体面留白",
                memoryTag = "MEM_2023_LU_PARTNER",
                unlockSecret = "sec_lu_2",
                effects = { mood = 10, rep = 8, npc_affinity = { lu_zhiyuan = 22 }, npc_trust = { lu_zhiyuan = 22 } },
                afterBeats = {},
            },
        },
    },
}

-- ============================================================================
-- Sprint 2 新增：2021 动态犹大背叛剧场（无法简单憎恨的窒息背叛）
-- ============================================================================
M.judas_2021 = {
    id = "SCENE_2021_JUDAS_BETRAYAL",
    kind = "judas_betrayal",
    eraYear = 2021,
    eraCardKey = "era_card_2020",
    chapterTag = "暗幕 · 2021 查封之夜",
    location = "孵化楼 101 · 贴着封条的铁门前",
    timeTag = "2021.02.18 22:40 · 冻雨",
    atmosphere = "rain_night",
    callbackCandidates = { "MEM_2020_CUT_COST", "MEM_2018_MCN_SOLD" },
    beats = {
        {
            speakerId = "narrator",
            speakerName = "旁白",
            isNarration = true,
            text = "核心私域客户一夜被星云挖穿。查完导出日志，工号最后停在001——陈小满。",
            innerThought = "2026残响：捅最狠一刀的，永远是自己人。",
            voiceTags = {
                youth = "不可能！她当年连简历都攥皱了！",
                calc = "立刻起诉竞业索赔，追回损失！",
                ghost = "查查你2020压了她几个月欠条。",
            },
        },
        {
            speakerId = "chen_xiaoman",
            speakerName = "陈小满",
            role = "运营负责人",
            portraitKey = "npc_chen_xiaoman",
            mood = "sad",
            side = "right",
            text = "老板，是你教我的——“情绪不值钱，活下去最要紧”。名单是我打包卖的。",
        },
        {
            speakerId = "chen_xiaoman",
            speakerName = "陈小满",
            role = "运营负责人",
            portraitKey = "npc_chen_xiaoman",
            mood = "angry",
            side = "right",
            text = "我妈在ICU一天八千，缓薪欠条我等得起她等不起！星云现结十万，我没得选。",
            innerThought = "现实算盘：告她能出气，可封条下谁都输了。",
            voiceTags = {
                youth = "妈的，怎么连恨都恨不痛快！",
                calc = "十万卖掉咱们三年私域，太贵了。",
                ghost = "你种下的缓薪因，今晚结成刀。",
            },
        },
    },
    choicePrompt = "她把退回的十万尾款收据和工牌同时放在桌上，等着你宣判：",
    choices = {
        {
            id = "judas_forgive_pay",
            title = "收下工牌，撤诉：先拿钱去救阿姨，往后两清",
            subtitle = "吞下这口血，承认当年压榨也有你一半账",
            consequencePreview = "损失 ¥8,000 现金，刻下【寒冬裂痕】伤疤，保留一线和解余地",
            riskTag = "吞血两清",
            memoryTag = "MEM_2021_JUDAS_FORGIVE",
            effects = { cash = -8000, mood = -6, rep = 8, npc_affinity = { chen_xiaoman = -8 }, npc_trust = { chen_xiaoman = -12 } },
            afterBeats = {
                {
                    speakerId = "chen_xiaoman",
                    speakerName = "陈小满",
                    role = "前 1 号员工",
                    portraitKey = "npc_chen_xiaoman",
                    mood = "sad",
                    side = "right",
                    text = "（深深鞠了一躬，没敢抬头）这笔债我记一辈子。对不起，老板。",
                },
            },
        },
        {
            id = "judas_cut_ties",
            title = "当场解约走法律程序：私情归私情，背叛必须付代价",
            subtitle = "立住公司规矩与竞业底线，与 1 号员工彻底决裂",
            consequencePreview = "追回赔偿 ¥12,000，与陈小满彻底断交，刻下【冷血追责】伤疤",
            riskTag = "铁面追责",
            memoryTag = "MEM_2021_JUDAS_SUE",
            effects = { company_cash = 12000, mood = -12, rep = -4, npc_affinity = { chen_xiaoman = -40 }, npc_trust = { chen_xiaoman = -45 } },
            afterBeats = {
                {
                    speakerId = "chen_xiaoman",
                    speakerName = "陈小满",
                    role = "前 1 号员工",
                    portraitKey = "npc_chen_xiaoman",
                    mood = "bitter_smile",
                    side = "right",
                    text = "行，传票寄我老家吧。反正你现在，也彻底变成大厂那副模样了。",
                },
            },
        },
    },
}

-- ============================================================================
-- Sprint 2 新增：2030 AI 自动替回当面拆穿核爆剧场
-- ============================================================================
M.ai_exposed_2030 = {
    id = "SCENE_2030_AI_EXPOSED",
    kind = "ai_exposed",
    eraYear = 2030,
    eraCardKey = "era_card_2035",
    chapterTag = "核爆 · 2030 被念出的AI模板",
    location = "南门老馆子 · 深夜靠窗餐桌",
    timeTag = "2030.06.28 21:15 · 闷热夏夜",
    atmosphere = "cold_office",
    callbackCandidates = { "MEM_AI_AUTOREPLY_USED", "MEM_2015_SUNIAN_ARCH" },
    beats = {
        {
            speakerId = "narrator",
            speakerName = "旁白",
            isNarration = true,
            text = "酒过三巡，苏念把手机和阿姨的聊天屏并排推到你面前——两条凌晨回复一字不差。",
            innerThought = "[信号中断 · 2027 未知海域]",
            voiceKind = "ghost_dead",
            voiceTags = {
                youth = "完了，偷懒开的自动托管全露馅了！",
                calc = "省了20%体力，赔掉十年真心。",
                ghost = "[信号中断 · 2027 未知海域]",
                ghost_dead = "[信号中断 · 2027 未知海域]",
            },
        },
        {
            speakerId = "su_nian",
            speakerName = "苏念",
            role = "独立设计策展人",
            portraitKey = "npc_su_nian",
            mood = "bitter_smile",
            side = "right",
            text = "“收到情绪，多喝热水，保持积极。”——连阿姨生病那晚你也发了这句。",
        },
        {
            speakerId = "su_nian",
            speakerName = "苏念",
            role = "独立设计策展人",
            portraitKey = "npc_su_nian",
            mood = "sad",
            side = "right",
            text = "整整三年，我深夜对着空气吐苦水，原来一直都在跟你的 AI 客服谈恋爱。",
            innerThought = "现实算盘：饭桌死寂，这次真算不出台阶了。",
            voiceKind = "ghost_dead",
            voiceTags = {
                youth = "砸了破终端，求她别走！",
                calc = "嘴硬辩解只会死得更快。",
                ghost = "[信号中断 · 2027 未知海域]",
                ghost_dead = "[信号中断 · 2027 未知海域]",
            },
        },
    },
    choicePrompt = "餐桌彻底死寂，两部手机亮着一模一样的冰冷句号：",
    choices = {
        {
            id = "ai_exposed_confess",
            title = "当场关闭永久卸载托管：是我混账，怕麻烦把你们外包了",
            subtitle = "不找借口，亲手砸碎“效率至上”的傲慢",
            consequencePreview = "永久停用 AI 替回，苏念与亲情重创但留住最后一丝尊重",
            riskTag = "痛彻认错",
            memoryTag = "MEM_2030_AI_EXPOSED_CONFESS",
            effects = { mood = -14, parents_rel = -10, npc_affinity = { su_nian = -18 }, npc_trust = { su_nian = -22 } },
            afterBeats = {
                {
                    speakerId = "su_nian",
                    speakerName = "苏念",
                    role = "独立设计策展人",
                    portraitKey = "npc_su_nian",
                    mood = "sad",
                    side = "right",
                    text = "算了，至少今天你没让机器替你道歉。这顿我买单，你回家给阿姨打个真电话吧。",
                },
            },
        },
        {
            id = "ai_exposed_defend",
            title = "硬着头皮辩解：我天天忙到凌晨，开托管也是怕漏回你",
            subtitle = "试图用事业忙碌合理化冰冷外包",
            consequencePreview = "苏念当场离席，亲情与信任跌至冰点，刻入毒舌小票头号罪状",
            riskTag = "死鸭嘴硬",
            memoryTag = "MEM_2030_AI_EXPOSED_DEFEND",
            effects = { mood = -20, parents_rel = -18, npc_affinity = { su_nian = -35 }, npc_trust = { su_nian = -40 } },
            afterBeats = {
                {
                    speakerId = "su_nian",
                    speakerName = "苏念",
                    role = "独立设计策展人",
                    portraitKey = "npc_su_nian",
                    mood = "bitter_smile",
                    side = "right",
                    text = "（起身拎包笑了笑）嗯，祝你和你的效率百年好合。别送了。",
                },
            },
        },
    },
}

-- ============================================================================
-- Sprint 2 新增：四大时代黑天鹅大考（自然承接跨年，彻底告别纪念碑折返跑）
-- ============================================================================
M.black_swans = {
    [2015] = {
        id = "BLACK_SWAN_2015",
        kind = "black_swan",
        eraYear = 2015,
        eraCardKey = "era_card_2015",
        chapterTag = "黑天鹅大考 · 2015 补贴骤停",
        location = "南门夜市摊前 · 骤冷秋夜",
        timeTag = "2015.11.12 21:00 · 补贴停潮",
        atmosphere = "cold_office",
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "平台一夜撤掉满20减18红券。夜市线上单腰斩七成，三家贴牌摊连夜收车。",
                innerThought = "2026残响：靠平台输血的生意，拔管就死。",
                voiceTags = {
                    youth = "正好！把蹭补贴的假摊全洗走！",
                    calc = "断血期降成本，别硬砸投流。",
                    ghost = "靠平台输血的生意，拔管就死。",
                },
            },
            {
                speakerId = "zhou_zijie",
                speakerName = "周子杰",
                role = "技术合伙人",
                portraitKey = "npc_zhou_zijie",
                mood = "tense",
                side = "left",
                text = "平台抽梯子，满街都在哭。咱们砸钱买推荐位，还是把老客拽进自建熟客群？",
            },
        },
        choicePrompt = "红券一夜蒸发，你准备怎么熬过第一场互联网退潮？",
        choices = {
            {
                id = "bs_2015_private_group",
                title = "建南门熟客微讯群：扫码领加蛋券，死锁回头客",
                subtitle = "放弃平台买量，把流量攥回自己手里",
                consequencePreview = "短期少赚快钱，永久筑牢私域复购与老街口碑",
                riskTag = "私域筑底",
                memoryTag = "MEM_BS_2015_PRIVATE",
                effects = { cash = -1500, rep = 14, mood = 6, regulars = 25, npc_trust = { zhou_zijie = 10 } },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "技术合伙人",
                        portraitKey = "npc_zhou_zijie",
                        mood = "warm",
                        side = "left",
                        text = "漂亮！今晚熟客群破三百人，以后平台再抽水也卡不住咱们脖子！",
                    },
                },
            },
            {
                id = "bs_2015_burn_ads",
                title = "咬牙买满平台置顶位：趁对手倒下，一口吞掉全街单量",
                subtitle = "逆势砸钱换短期垄断曝光，赌现金撑到明年",
                consequencePreview = "现金流大起大落（净收 +¥4,500），但压力陡增且依赖平台",
                riskTag = "激进吞量",
                memoryTag = "MEM_BS_2015_ADS",
                effects = { cash = 4500, mood = -8, rep = 4, skill = { courage = 4 } },
                afterBeats = {
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "置顶费烧得心滴血，但你硬是靠狠劲吞下整条街剩余单量，杀进了下个时代。",
                    },
                },
            },
        },
    },

    [2018] = {
        id = "BLACK_SWAN_2018",
        kind = "black_swan",
        eraYear = 2018,
        eraCardKey = "era_card_2018",
        chapterTag = "黑天鹅大考 · 2018 恶意剪辑塌房",
        location = "南门十字路口 · 舆论风暴眼",
        timeTag = "2018.11.04 20:30 · 热搜第 2",
        atmosphere = "neon_rush",
        callbackCandidates = { "MEM_2018_MCN_SOLD", "MEM_2018_CRAFT_KEEP" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "一条断章取义的15秒黑料冲上同城热搜：“南门冷面割韭菜？”门前挤满看客。",
                innerThought = "现实算盘：删帖会越描越黑，沉默直接社死。",
                voiceTags = {
                    youth = "开直播现场熬酱，当面打肿黑子脸！",
                    calc = "花钱找公关压热搜最省心。",
                    ghost = "热搜只活三天，假公关毁三年。",
                },
            },
            {
                speakerId = "a_qi",
                speakerName = "阿柒",
                role = "探店博主",
                portraitKey = "npc_a_qi",
                mood = "angry",
                side = "right",
                text = "竞品买水军剪的！私信全在骂，你拍板：花钱降热搜，还是直接开直播晒后厨？",
            },
        },
        choicePrompt = "十几个镜头正对准你的铁板，你如何接下 2018 舆论黑天鹅？",
        choices = {
            {
                id = "bs_2018_livestream",
                title = "一镜到底直播进货单与现熬辣酱：不好吃当场退双倍！",
                subtitle = "把全网黑料反转成教科书级真实口碑现场",
                consequencePreview = "口碑逆天翻盘（声望 +20），阿柒与街坊力挺到底",
                riskTag = "硬核自证",
                memoryTag = "MEM_BS_2018_TRUTH",
                effects = { cash = 2000, rep = 20, mood = 10, npc_affinity = { a_qi = 14, mei_jie = 10 } },
                afterBeats = {
                    {
                        speakerId = "a_qi",
                        speakerName = "阿柒",
                        role = "探店博主",
                        portraitKey = "npc_a_qi",
                        mood = "warm",
                        side = "right",
                        text = "直播间十万人在线刷“老板太刚了”！黑热搜直接干成咱们免费广告！",
                    },
                },
            },
            {
                id = "bs_2018_pr_bury",
                title = "花 ¥5,000 找公关删帖控评：冷处理熬过三天风头",
                subtitle = "花钱消灾保短期营收，绝不在镜头前赌情绪",
                consequencePreview = "花费 ¥5,000 迅速平息，但老客心生疑虑，刻下【控评】记录",
                riskTag = "花钱消灾",
                memoryTag = "MEM_BS_2018_PR",
                effects = { cash = -5000, rep = -6, mood = -4, npc_trust = { a_qi = -10 } },
                afterBeats = {
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "热搜两小时后凭空消失。排队人群里有人嘀咕：“能删热搜，怕不是心虚吧。”",
                    },
                },
            },
        },
    },

    [2020] = {
        id = "BLACK_SWAN_2020",
        kind = "black_swan",
        eraYear = 2020,
        eraCardKey = "era_card_2020",
        chapterTag = "黑天鹅大考 · 2020 四十天零堂食",
        location = "南门保供黄线口 · 冷雨夜",
        timeTag = "2020.04.22 20:10 · 封控第四十天",
        atmosphere = "rain_night",
        callbackCandidates = { "MEM_2020_FAIR_SUPPLY", "MEM_2020_KEEP_XIAOMAN" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "连续四十天零堂食，冷链卡在高速口。明日发薪现金见底，门外三百户等菜。",
                innerThought = "2026残响：这是整代人最静、最狠的一道坎。",
                voiceTags = {
                    youth = "咬牙扛穿，绝不让老街坊断粮！",
                    calc = "止损裁员保命，别跟账本较劲。",
                    ghost = "这是整代人最静、最狠的一道坎。",
                },
            },
            {
                speakerId = "lao_chen",
                speakerName = "老陈",
                role = "街道保供干事",
                portraitKey = "npc_lao_chen",
                mood = "determined",
                side = "left",
                text = "周边全关了。真扛不住老陈不怪你；但咬牙顶完这十天，整条南门记你一辈子。",
            },
        },
        choicePrompt = "现金垫已见红线，最后十天寒冬你怎么扛？",
        choices = {
            {
                id = "bs_2020_hold_line",
                title = "抵押个人积蓄发足全薪，平价保供一户不落！",
                subtitle = "掏空自己也要守住队伍与街坊最后一口热饭",
                consequencePreview = "个人支出 -¥6,000，全街与团队生死相托，规避背叛暗雷",
                riskTag = "死守底线",
                memoryTag = "MEM_2020_KEEP_XIAOMAN",
                effects = { cash = -6000, rep = 24, mood = 12, npc_affinity = { lao_chen = 18, chen_xiaoman = 18 } },
                afterBeats = {
                    {
                        speakerId = "lao_chen",
                        speakerName = "老陈",
                        role = "街道保供干事",
                        portraitKey = "npc_lao_chen",
                        mood = "warm",
                        side = "left",
                        text = "（敬了个不标准的礼）好样的！明天解封第一缕阳光，南门先照你这块招牌！",
                    },
                },
            },
            {
                id = "bs_2020_cut_bleed",
                title = "全员降薪过冬、保供提价三成：活下去比圣人牌坊重要",
                subtitle = "极度理性止血保公司，但人心裂痕悄然埋下",
                consequencePreview = "保住现金 +¥8,000，但刻下【寒冬压榨】伤疤，2021 危机暗涌",
                riskTag = "断腕保命",
                memoryTag = "MEM_2020_CUT_COST",
                effects = { cash = 8000, rep = -12, mood = -8, npc_trust = { chen_xiaoman = -18, lao_chen = -14 } },
                afterBeats = {
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "账本活下来了。只是那个雨夜之后，员工群里再没人发过一句表情包。",
                    },
                },
            },
        },
    },

    [2023] = {
        id = "BLACK_SWAN_2023",
        kind = "black_swan",
        eraYear = 2023,
        eraCardKey = "era_card_2023",
        chapterTag = "黑天鹅大考 · 2023 AI 席卷退订潮",
        location = "灵犀 AI 智创港 · 警报大屏前",
        timeTag = "2023.10.16 23:20 · 蓝光夜色",
        atmosphere = "cold_office",
        callbackCandidates = { "MEM_2023_AI_HUMAN", "MEM_2023_AI_COLD" },
        beats = {
            {
                speakerId = "narrator",
                speakerName = "旁白",
                isNarration = true,
                text = "开源大模型一夜免费。三年工具被三行提示词平替，一早收到42封企业退订函。",
                innerThought = "2026残响：被时代淘汰时，连告别都很安静。",
                voiceTags = {
                    youth = "套壳的才怕开源，咱们重做深度工作流！",
                    calc = "砍光老产品，直接换皮蹭概念捞一把。",
                    ghost = "被时代淘汰时，连告别都很安静。",
                },
            },
            {
                speakerId = "zhou_zijie",
                speakerName = "周子杰",
                role = "AI 首席架构师",
                portraitKey = "npc_zhou_zijie",
                mood = "tense",
                side = "left",
                text = "底模吃干了工具层。两条路：把实体经验封成行业Agent，或卖课赚快钱。",
            },
        },
        choicePrompt = "42 封退订邮件还在弹红点，你怎么接招 2023 算力洗牌？",
        choices = {
            {
                id = "bs_2023_deep_agent",
                title = "啃硬骨头：把八年实体运营流封装成垂直行业 Agent 出海",
                subtitle = "用大模型学不会的真实泥土经验重筑护城河",
                consequencePreview = "技术与 PMF 爆发，赢得周子杰与陆志远全力押注",
                riskTag = "硬核跃迁",
                memoryTag = "MEM_BS_2023_AGENT",
                effects = { company_cash = 12000, pmf = 14, skill = { tech = 8 }, npc_affinity = { zhou_zijie = 14, lu_zhiyuan = 12 } },
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        role = "AI 首席架构师",
                        portraitKey = "npc_zhou_zijie",
                        mood = "warm",
                        side = "left",
                        text = "对味了！模型再聪明也没在暴雨夜烤过冷面，这套行业流他们抄不走！",
                    },
                },
            },
            {
                id = "bs_2023_sell_course",
                title = "顺手做一套“AI 暴富实战营”卖课回血：先赚现金再说",
                subtitle = "收割全网 AI 焦虑快速变现，但行业口碑重创",
                consequencePreview = "暴赚现金 +¥22,000，但刻下【卖焦虑课】伤疤与圈内嘲讽",
                riskTag = "焦虑变现",
                memoryTag = "MEM_BS_2023_COURSE",
                effects = { cash = 22000, rep = -16, mood = -6, npc_trust = { zhou_zijie = -16 } },
                afterBeats = {
                    {
                        speakerId = "narrator",
                        speakerName = "旁白",
                        isNarration = true,
                        text = "两万块转眼入账。周子杰关掉你的推广海报链接，一整个晚上没再跟你说一句话。",
                    },
                },
            },
        },
    },
}

-- 同步按精确 Scene ID 索引四大黑天鹅，方便按年或按 ID 双路查找
M.black_swans.BLACK_SWAN_2015 = M.black_swans[2015]
M.black_swans.BLACK_SWAN_2018 = M.black_swans[2018]
M.black_swans.BLACK_SWAN_2020 = M.black_swans[2020]
M.black_swans.BLACK_SWAN_2023 = M.black_swans[2023]

-- 统一特殊剧场按 Scene ID 总索引表（供 NarrativeTheaterService / DevTimeConsole 直接检索）
M.special_scenes = {
    SCENE_DEED_2015_LINMO_EGG = M.deed_scenes.SCENE_DEED_2015_LINMO_EGG,
    SCENE_DEED_2020_LU_SPICY = M.deed_scenes.SCENE_DEED_2020_LU_SPICY,
    SCENE_2021_JUDAS_BETRAYAL = M.judas_2021,
    SCENE_2030_AI_EXPOSED = M.ai_exposed_2030,
    BLACK_SWAN_2015 = M.black_swans[2015],
    BLACK_SWAN_2018 = M.black_swans[2018],
    BLACK_SWAN_2020 = M.black_swans[2020],
    BLACK_SWAN_2023 = M.black_swans[2023],
}

-- 统一重导出子模块，方便上层只需 require("data.story_theater_scenes")
M.npc_profiles = NpcArcs.npc_profiles
M.npc_secrets = NpcArcs.npc_secrets
M.npc_arcs = NpcArcs.npc_arcs
M.npc_fates = NpcArcs.npc_fates
M.era_feeds = EraSlices.era_feeds
M.ai_reply_templates = EraSlices.ai_reply_templates
M.viral_customers = EraSlices.viral_customers
M.viral_customer_order = EraSlices.viral_customer_order
M.live_crowd_danmaku = EraSlices.live_crowd_danmaku
M.street_whispers = EraSlices.street_whispers
M.memory_whispers = EraSlices.memory_whispers
M.what_if_templates = EraSlices.what_if_templates
M.letter_fragments = EraSlices.letter_fragments

return M
