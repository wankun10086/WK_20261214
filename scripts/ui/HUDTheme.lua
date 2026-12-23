-- ============================================================================
-- HUDTheme.lua
-- 《如果当年》视觉美术设计系统（温暖胶片纪实 × 东方都市霓虹杂志感 × 时代纪念册）
-- 核心原则：
--   - 仅使用引擎内置 Fonts/MiSans-Regular.ttf 与 Fonts/MiSans-Bold.ttf
--   - 零缺字方块：严禁原生 Emoji 与全角货币符，统一半角 ¥ / 元
--   - 告别冷蓝塑料面板：暗房暖炭黑 + 记忆米纸 + 钨丝琥珀金 + 朱砂印章红
--   - 5 档随年代演进的 Era Accent（2008 / 2015 / 2018 / 2023 / 2030+）
--   - 正文一律 UI.Label { whiteSpace = "normal", flexShrink = 1 }，不使用 maxLines
-- ============================================================================

local UI = require("urhox-libs/UI")
local DefaultDark = require("urhox-libs/UI/Theme/DefaultDark")

---@class EraPalette
---@field id string
---@field label string
---@field accent RGBAColor
---@field accentSoft RGBAColor
---@field accentGlow RGBAColor
---@field secondary RGBAColor
---@field secondarySoft RGBAColor
---@field filmTint RGBAColor
---@field paperTint RGBAColor
---@field postcardKey string

---@class HUDThemeModule
local M = {}

M.FONT_REGULAR = "Fonts/MiSans-Regular.ttf"
M.FONT_BOLD = "Fonts/MiSans-Bold.ttf"

-- 杂志级排版字阶（6.1 寸手机横屏人体工学铁律：次要信息 >= 12pt，剧情正文 >= 13.5pt）
M.FONT_SIZE = {
    HERO = 30.0,        -- 开场片名 / 巨幅年代大字
    DISPLAY = 22.0,     -- 剧场幕名 / 终局主标题
    HEADLINE = 17.5,    -- 弹窗标题 / 人物大名
    TITLE = 15.0,       -- 卡片主标题 / 关键金额
    SUBTITLE = 13.5,    -- 选项主标题 / 副标题
    BODY = 13.5,        -- 对话正文 / 信件正文（>= 13.5pt）
    BODY_SMALL = 12.0,  -- 次级说明 / 气泡文案（>= 12pt）
    CAPTION = 12.0,     -- 角标 / 元信息（>= 12pt）
    TINY = 12.0,        -- 时间码 / 胶片编号（>= 12pt，消灭手机蚂蚁字）
}

-- 核心母色板（温暖胶片暗房 + 记忆米纸 + 钨丝琥珀金 + 朱砂红章）
M.COLORS = {
    -- 1. 胶片暗房层（Warm Charcoal Film Darkroom，替代旧冷蓝塑料底）
    glassBg = { 21, 18, 16, 218 },             -- #151210 主暗房底
    glassBgStrong = { 17, 15, 13, 240 },       -- #110F0D 深暗房底（弹窗）
    glassBgLight = { 32, 27, 23, 206 },        -- #201B17 浅暗房卡
    glassCard = { 26, 22, 19, 226 },           -- #1A1613 内容卡片
    glassHover = { 44, 36, 30, 238 },
    glassBorder = { 218, 196, 168, 52 },       -- 暖金微光细线
    glassBorderStrong = { 232, 204, 168, 96 }, -- 暖金清晰描边
    overlayBackdrop = { 10, 8, 7, 168 },       -- 影院深暗遮罩
    letterbox = { 9, 8, 7, 248 },              -- 电影宽银幕黑边

    -- 2. 品牌主强调色（钨丝琥珀金 × 烟火夜市 × 东方霓虹）
    warmOrange = { 242, 169, 73, 255 },        -- #F2A949 钨丝琥珀金（主行动）
    warmOrangeHover = { 252, 188, 102, 255 },
    warmOrangePressed = { 214, 138, 44, 255 },
    warmOrangeSoft = { 242, 169, 73, 42 },
    warmAmber = { 245, 201, 114, 255 },        -- #F5C972 暖金高光
    warmAmberSoft = { 245, 201, 114, 38 },

    techBlue = { 73, 184, 232, 255 },          -- #49B8E8 钛蓝科技（创业/算力）
    techBlueHover = { 112, 206, 245, 255 },
    techBluePressed = { 42, 146, 198, 255 },
    techBlueSoft = { 73, 184, 232, 38 },

    -- 3. 语义功能色
    success = { 59, 209, 154, 255 },           -- #3BD19A 翡翠现金绿
    successSoft = { 59, 209, 154, 38 },
    warning = { 246, 196, 69, 255 },           -- #F6C445 警戒黄
    warningSoft = { 246, 196, 69, 42 },
    danger = { 224, 83, 78, 255 },             -- #E0534E 朱砂警示红
    dangerSoft = { 224, 83, 78, 44 },
    eraPurple = { 174, 142, 238, 255 },        -- #AE8EEE 暮紫里程碑/记忆回响
    eraPurpleSoft = { 174, 142, 238, 40 },
    coral = { 236, 98, 114, 255 },             -- #EC6272 2018 霓虹珊瑚

    -- 4. 文字色阶（高对比护眼暖白体系）
    text = { 248, 243, 235, 255 },             -- #F8F3EB 暖象牙白主文字
    textSecondary = { 205, 194, 180, 255 },    -- #CDC2B4 次级说明文字
    textMuted = { 150, 138, 124, 255 },        -- #968A7C 弱化时间码/注脚
    textDark = { 24, 19, 15, 255 },            -- 深墨字（亮按钮上）
    textGold = { 255, 224, 148, 255 },         -- 鎏金高亮字
    textCash = { 108, 238, 182, 255 },         -- 现金数字翡翠白

    -- 5. 纪实纸媒面（Archival Paper：日结单 / Term Sheet / 合同 / 终局回忆录 / 信纸）
    receiptBg = { 244, 236, 216, 252 },        -- #F4ECD8 温暖记忆米纸
    receiptCard = { 235, 224, 198, 255 },      -- #EBE0C6 纸面次级底块
    receiptCardAlt = { 228, 215, 188, 255 },   -- #E4D7BC 纸面强调底块
    receiptText = { 30, 25, 21, 255 },         -- #1E1915 浓墨正文
    receiptSub = { 94, 82, 70, 255 },          -- #5E5246 铅印次级字
    receiptMuted = { 134, 120, 104, 255 },     -- #867868 纸面注脚
    receiptLine = { 176, 159, 134, 255 },      -- #B09F86 纸面分割线
    receiptLineSoft = { 176, 159, 134, 120 },
    stampRed = { 204, 54, 52, 255 },           -- #CC3634 朱砂印鉴红
    stampRedSoft = { 204, 54, 52, 34 },
    inkBlue = { 34, 86, 136, 255 },            -- #225688 钢笔蓝墨（纸面次级强调）
    inkGreen = { 26, 122, 86, 255 },           -- #1A7A56 纸面正收益墨绿
    inkGold = { 166, 102, 24, 255 },           -- #A66618 纸面暖棕金

    -- 6. 商业路演 Deck 面（StartupFinanceModal 专用钛石板）
    deckBg = { 16, 21, 28, 244 },              -- #10151C 深钛石板
    deckCard = { 24, 32, 42, 232 },
    deckBorder = { 116, 168, 206, 86 },

    -- 透明
    transparent = { 0, 0, 0, 0 },
}

-- 5 档随年代演进的时代氛围色表（2008 → 2035）
---@type table<string, EraPalette>
M.ERA_PALETTES = {
    era_2008 = {
        id = "era_2008",
        label = "纸钞洼地",
        accent = { 204, 142, 64, 255 },
        accentSoft = { 204, 142, 64, 42 },
        accentGlow = { 226, 174, 96, 120 },
        secondary = { 66, 152, 132, 255 },
        secondarySoft = { 66, 152, 132, 40 },
        filmTint = { 26, 21, 16, 226 },
        paperTint = { 242, 231, 206, 252 },
        postcardKey = "era_card_2008",
    },
    era_2015 = {
        id = "era_2015",
        label = "双创夏夜",
        accent = { 242, 169, 73, 255 },
        accentSoft = { 242, 169, 73, 44 },
        accentGlow = { 255, 198, 108, 130 },
        secondary = { 232, 186, 98, 255 },
        secondarySoft = { 232, 186, 98, 38 },
        filmTint = { 22, 18, 15, 224 },
        paperTint = { 244, 236, 216, 252 },
        postcardKey = "era_card_2015",
    },
    era_2018 = {
        id = "era_2018",
        label = "流量微光",
        accent = { 236, 98, 114, 255 },
        accentSoft = { 236, 98, 114, 44 },
        accentGlow = { 250, 132, 148, 130 },
        secondary = { 78, 168, 218, 255 },
        secondarySoft = { 78, 168, 218, 40 },
        filmTint = { 22, 17, 22, 226 },
        paperTint = { 244, 235, 220, 252 },
        postcardKey = "era_card_2018",
    },
    era_2023 = {
        id = "era_2023",
        label = "硅基浪潮",
        accent = { 62, 212, 232, 255 },
        accentSoft = { 62, 212, 232, 42 },
        accentGlow = { 108, 232, 248, 130 },
        secondary = { 156, 184, 214, 255 },
        secondarySoft = { 156, 184, 214, 38 },
        filmTint = { 15, 21, 26, 228 },
        paperTint = { 238, 240, 238, 252 },
        postcardKey = "era_card_2023",
    },
    era_2030 = {
        id = "era_2030",
        label = "破晓晨曦",
        accent = { 245, 201, 123, 255 },
        accentSoft = { 245, 201, 123, 44 },
        accentGlow = { 255, 224, 156, 135 },
        secondary = { 174, 142, 238, 255 },
        secondarySoft = { 174, 142, 238, 42 },
        filmTint = { 21, 18, 26, 226 },
        paperTint = { 246, 239, 222, 252 },
        postcardKey = "era_card_2035",
    },
}

--- 按年份获取对应时代氛围色表（2008→2035 平滑演进）
---@param year number|nil
---@return EraPalette
function M.GetEraPalette(year)
    local y = math.floor(tonumber(year) or 2015)
    if y <= 2011 then
        return M.ERA_PALETTES.era_2008
    elseif y <= 2017 then
        return M.ERA_PALETTES.era_2015
    elseif y <= 2022 then
        local base = M.ERA_PALETTES.era_2018
        if y >= 2020 then
            return {
                id = "era_2020",
                label = "细雨微光",
                accent = { 92, 178, 216, 255 },
                accentSoft = { 92, 178, 216, 44 },
                accentGlow = { 134, 206, 238, 130 },
                secondary = { 242, 169, 73, 255 },
                secondarySoft = { 242, 169, 73, 40 },
                filmTint = { 17, 20, 24, 228 },
                paperTint = { 242, 236, 224, 252 },
                postcardKey = "era_card_2020",
            }
        end
        return base
    elseif y <= 2029 then
        return M.ERA_PALETTES.era_2023
    end
    return M.ERA_PALETTES.era_2030
end

---@class EraVignetteToken
---@field id string
---@field edgeColor RGBAColor
---@field edgeAlpha integer
---@field tintColor RGBAColor
---@field warmGlow RGBAColor
---@field letterboxColor RGBAColor

-- 5 档随年代演进的电影调色暗角 Token（用于 3D 视口与宽银幕过肩剧场统一 2D/3D 色温）
---@type table<string, EraVignetteToken>
M.ERA_VIGNETTE_TOKENS = {
    era_2008 = {
        id = "era_2008",
        edgeColor = { 24, 16, 10, 255 },
        edgeAlpha = 148,
        tintColor = { 204, 142, 64, 24 },
        warmGlow = { 226, 174, 96, 52 },
        letterboxColor = { 12, 9, 7, 244 },
    },
    era_2015 = {
        id = "era_2015",
        edgeColor = { 16, 12, 10, 255 },
        edgeAlpha = 142,
        tintColor = { 242, 169, 73, 22 },
        warmGlow = { 255, 196, 102, 56 },
        letterboxColor = { 10, 8, 7, 246 },
    },
    era_2018 = {
        id = "era_2018",
        edgeColor = { 16, 10, 18, 255 },
        edgeAlpha = 146,
        tintColor = { 236, 98, 114, 24 },
        warmGlow = { 73, 184, 232, 48 },
        letterboxColor = { 10, 8, 12, 246 },
    },
    era_2020 = {
        id = "era_2020",
        edgeColor = { 10, 16, 22, 255 },
        edgeAlpha = 152,
        tintColor = { 92, 178, 216, 24 },
        warmGlow = { 242, 169, 73, 44 },
        letterboxColor = { 8, 11, 15, 246 },
    },
    era_2023 = {
        id = "era_2023",
        edgeColor = { 9, 15, 20, 255 },
        edgeAlpha = 144,
        tintColor = { 62, 212, 232, 22 },
        warmGlow = { 108, 232, 248, 48 },
        letterboxColor = { 7, 11, 15, 246 },
    },
    era_2030 = {
        id = "era_2030",
        edgeColor = { 16, 13, 22, 255 },
        edgeAlpha = 138,
        tintColor = { 245, 201, 123, 24 },
        warmGlow = { 174, 142, 238, 52 },
        letterboxColor = { 10, 8, 14, 244 },
    },
}

--- 按年份获取对应电影调色暗角 Token
---@param year number|nil
---@return EraVignetteToken
function M.GetEraVignetteToken(year)
    local y = math.floor(tonumber(year) or 2015)
    if y <= 2011 then
        return M.ERA_VIGNETTE_TOKENS.era_2008
    elseif y <= 2017 then
        return M.ERA_VIGNETTE_TOKENS.era_2015
    elseif y <= 2019 then
        return M.ERA_VIGNETTE_TOKENS.era_2018
    elseif y <= 2022 then
        return M.ERA_VIGNETTE_TOKENS.era_2020
    elseif y <= 2029 then
        return M.ERA_VIGNETTE_TOKENS.era_2023
    end
    return M.ERA_VIGNETTE_TOKENS.era_2030
end

-- 兼容 RadarChart.lua 的色板结构
M.PALETTE = {
    BASE = {
        border = { 176, 159, 134, 168 },
        primary = M.COLORS.warmOrange,
        text = M.COLORS.receiptText,
        receiptLine = M.COLORS.receiptLine,
        receiptBg = M.COLORS.receiptBg,
        receiptSub = M.COLORS.receiptSub,
        stampRed = M.COLORS.stampRed,
    },
}

-- 精雕多层软投影（含暗房顶边 1px 暖光内高光，消除扁平塑料感）
M.SHADOW = {
    HUD = {
        { x = 0, y = 4, blur = 14, color = { 0, 0, 0, 108 } },
        { x = 0, y = 1, blur = 0, color = { 255, 238, 210, 28 }, inset = true },
    },
    BUTTON = {
        { x = 0, y = 5, blur = 16, color = { 0, 0, 0, 128 } },
        { x = 0, y = 1, blur = 0, color = { 255, 246, 224, 48 }, inset = true },
    },
    MODAL = {
        { x = 0, y = 12, blur = 32, color = { 0, 0, 0, 178 } },
        { x = 0, y = 1, blur = 0, color = { 255, 238, 208, 32 }, inset = true },
    },
    PAPER = {
        { x = 0, y = 14, blur = 34, color = { 0, 0, 0, 168 } },
        { x = 0, y = 1, blur = 0, color = { 255, 252, 244, 140 }, inset = true },
    },
    BUBBLE = {
        { x = 0, y = 3, blur = 10, color = { 0, 0, 0, 124 } },
    },
}

-- 常用暖光/金属渐变预设
M.GRADIENTS = {
    WARM_CTA = {
        type = "linear",
        direction = "to-bottom",
        from = { 252, 186, 92, 255 },
        to = { 224, 138, 42, 255 },
    },
    DARKROOM = {
        type = "linear",
        direction = "to-bottom",
        from = { 30, 25, 22, 238 },
        to = { 17, 14, 12, 246 },
    },
    TECH_DECK = {
        type = "linear",
        direction = "to-bottom",
        from = { 22, 30, 42, 244 },
        to = { 13, 18, 26, 248 },
    },
    PAPER = {
        type = "linear",
        direction = "to-bottom",
        from = { 248, 241, 224, 253 },
        to = { 239, 229, 206, 253 },
    },
    CRIMSON_SEAL = {
        type = "linear",
        direction = "to-bottom",
        from = { 224, 72, 68, 255 },
        to = { 178, 42, 40, 255 },
    },
}

-- 扩展 DefaultDark 主题，强制字体为内置 MiSans（Regular + Bold）
M.theme = UI.Theme.ExtendTheme(DefaultDark, {
    fonts = {
        {
            family = "sans",
            weights = {
                normal = M.FONT_REGULAR,
                bold = M.FONT_BOLD,
            },
        },
    },
    colors = {
        primary = M.COLORS.warmOrange,
        primaryHover = M.COLORS.warmOrangeHover,
        primaryPressed = M.COLORS.warmOrangePressed,
        primaryDeep = { 176, 102, 26, 255 },
        primarySoft = M.COLORS.warmOrangeSoft,
        primaryShadow = { 148, 82, 18, 255 },

        secondary = { 48, 40, 34, 236 },
        secondaryHover = { 66, 55, 46, 242 },
        secondaryPressed = { 34, 28, 24, 242 },
        secondaryDeep = { 26, 22, 18, 242 },
        secondaryShadow = { 16, 13, 10, 210 },

        background = { 15, 13, 11, 244 },
        surface = M.COLORS.glassBg,
        surfaceAlt = M.COLORS.glassBgLight,
        surfaceRaised = M.COLORS.glassCard,

        text = M.COLORS.text,
        textSecondary = M.COLORS.textSecondary,
        textMuted = M.COLORS.textMuted,
        textInverse = { 255, 252, 246, 255 },

        border = M.COLORS.glassBorder,
        borderStrong = M.COLORS.glassBorderStrong,
        borderFocus = M.COLORS.warmOrange,
        divider = { 218, 196, 168, 40 },

        success = M.COLORS.success,
        successHover = { 84, 224, 172, 255 },
        successPressed = { 38, 174, 124, 255 },
        successShadow = { 26, 128, 92, 255 },

        warning = M.COLORS.warning,
        error = M.COLORS.danger,
        danger = M.COLORS.danger,
        overlay = M.COLORS.overlayBackdrop,
    },
    radius = {
        xs = 4,
        sm = 8,
        md = 12,
        lg = 16,
        full = 999,
    },
    components = {
        Button = {
            borderRadius = 10,
            height = 44,
            minHeight = 44,
            fontSize = M.FONT_SIZE.BODY,
            fontWeight = "bold",
            borderWidth = 1,
        },
        Card = {
            borderRadius = 12,
            borderWidth = 1,
            backgroundColor = M.COLORS.glassCard,
            borderColor = M.COLORS.glassBorder,
        },
        ProgressBar = {
            height = 6,
            borderRadius = 999,
            borderWidth = 0,
            trackBgColor = { 255, 244, 228, 30 },
            fillColor = M.COLORS.warmOrange,
        },
    },
})

-- ============================================================================
-- 安全文本、去方括号清洗与金额格式化（严禁全角货币符与小数 %d）
-- ============================================================================

local FULLWIDTH_YEN = "\xEF\xBF\xA5"

--- 清洗文本：统一半角 ¥
---@param s any
---@return string
function M.SafeText(s)
    if s == nil then
        return ""
    end
    local str = tostring(s)
    str = str:gsub(FULLWIDTH_YEN, "¥")
    return str
end

-- 行首禁则标点（避头标点，严禁出现在换行后的行首）
local KINSOKU_NO_START = {
    ["，"] = true, ["。"] = true, ["、"] = true, ["；"] = true, ["："] = true,
    ["！"] = true, ["？"] = true, ["）"] = true, ["》"] = true, ["】"] = true,
    ["」"] = true, ["』"] = true, ["”"] = true, ["’"] = true, ["…"] = true,
    [","] = true, ["."] = true, ["!"] = true, ["?"] = true, [";"] = true,
    [":"] = true, [")"] = true, ["]"] = true, ["%"] = true,
}

local CLOSING_CJK_PUNCT_LIST = {
    "，", "。", "、", "；", "：", "！", "？", "）", "》", "】", "」", "』", "”", "’",
}

-- 拆分字面量避免构建扫描器将模式中的 "." 误判为资源路径
local ASCII_WORD_PAT = "[" .. "%w%%%" .. "." .. "/+-]"

-- 行尾禁则标点（避尾标点，严禁孤悬在行尾）
local KINSOKU_NO_END = {
    ["（"] = true, ["《"] = true, ["【"] = true, ["「"] = true, ["『"] = true,
    ["“"] = true, ["‘"] = true, ["("] = true, ["["] = true,
}

--- CJK 避头尾安全折行与标点清洗（零缺字豆腐块，根治 after_05 行首孤逗号 / s2_06 尾括孤行）
--- - 不传 maxCols：清洗中英混排误用半角逗号/空格（如 "）， " -> "），"），保持自然流式折行且绝不误删 \n
--- - 传入 maxCols（视觉全角列宽，如 14 / 20）：按 UTF-8 字宽强制执行 CJK 避头尾折行输出标准换行符 \n
---@param s any
---@param maxCols? number
---@return string
function M.SafeWrapText(s, maxCols)
    local str = M.SafeText(s)
    if str == "" then
        return ""
    end
    -- 清理中文语境中意外夹带的英文逗号与水平空格（严禁用 %s+ 或 UTF-8 字节字符集，避免误吞 \n 或误匹配 "（"）
    str = str:gsub("）[ \t]*,[ \t]*", "），")
    str = str:gsub("([^%d])[ \t]*,[ \t]*([\228-\233])", "%1，%2")
    for _, punct in ipairs(CLOSING_CJK_PUNCT_LIST) do
        str = str:gsub("[ \t]+" .. punct, punct)
    end

    local limit = tonumber(maxCols)
    if limit == nil or limit < 4 then
        return str
    end

    local paragraphs = {}
    local startIdx = 1
    while true do
        local nl = string.find(str, "\n", startIdx, true)
        if nl then
            table.insert(paragraphs, string.sub(str, startIdx, nl - 1))
            startIdx = nl + 1
        else
            table.insert(paragraphs, string.sub(str, startIdx))
            break
        end
    end

    local outLines = {}
    for _, para in ipairs(paragraphs) do
        if para == "" then
            table.insert(outLines, "")
        else
            -- 将连续 ASCII 词/数字/百分比（如 PMF、KPI、45%）作为不可拆原子块，并把紧随其后的避头标点（如 "），"）直接绑成整体
            ---@type string[]
            local tokens = {}
            ---@type number[]
            local widths = {}
            local pos = 1
            local len = #para
            while pos <= len do
                local b = string.byte(para, pos)
                if b and b < 128 and string.match(string.sub(para, pos, pos), ASCII_WORD_PAT) then
                    local endPos = pos
                    while endPos <= len do
                        local nb = string.byte(para, endPos)
                        if nb and nb < 128 and string.match(string.sub(para, endPos, endPos), ASCII_WORD_PAT) then
                            endPos = endPos + 1
                        else
                            break
                        end
                    end
                    local tok = string.sub(para, pos, endPos - 1)
                    table.insert(tokens, tok)
                    table.insert(widths, #tok * 0.64)
                    pos = endPos
                else
                    local nextPos = utf8.offset(para, 2, pos) or (len + 1)
                    local ch = string.sub(para, pos, nextPos - 1)
                    if KINSOKU_NO_START[ch] and #tokens > 0 and tokens[#tokens] ~= " " then
                        tokens[#tokens] = tokens[#tokens] .. ch
                        widths[#widths] = widths[#widths] + ((#ch == 1) and 0.60 or 1.0)
                    else
                        table.insert(tokens, ch)
                        table.insert(widths, (#ch == 1) and 0.60 or 1.0)
                    end
                    pos = nextPos
                end
            end

            local lineBuf = {}
            local curW = 0.0
            local i = 1
            while i <= #tokens do
                local tok = tokens[i]
                local cw = widths[i] or 1.0
                if curW > 0.0 and (curW + cw) > limit then
                    -- 避尾开引号/左括号随下一字一起下移
                    local carry = nil
                    if #lineBuf > 1 and KINSOKU_NO_END[lineBuf[#lineBuf]] then
                        carry = table.remove(lineBuf)
                    end
                    table.insert(outLines, table.concat(lineBuf))
                    lineBuf = {}
                    curW = 0.0
                    if carry ~= nil then
                        table.insert(lineBuf, carry)
                        curW = (#carry == 1) and 0.60 or 1.0
                    end
                    if tok ~= " " then
                        table.insert(lineBuf, tok)
                        curW = curW + cw
                    end
                    i = i + 1
                else
                    table.insert(lineBuf, tok)
                    curW = curW + cw
                    i = i + 1
                end
            end
            if #lineBuf > 0 then
                table.insert(outLines, table.concat(lineBuf))
            end
        end
    end
    return table.concat(outLines, "\n")
end

--- 去除首尾调试期方括号（例如 "[主线]" -> "主线"，"【已解锁】" -> "已解锁"）
---@param s any
---@return string
function M.CleanTagText(s)
    local str = M.SafeText(s)
    str = str:gsub("^%s*%[", ""):gsub("%]%s*$", "")
    str = str:gsub("^%s*【", ""):gsub("】%s*$", "")
    return str
end

--- 格式化金额（统一半角 ¥，严格整数防 %d 崩溃）
---@param amount number|nil
---@param showPlus? boolean
---@return string
function M.FormatMoney(amount, showPlus)
    local val = tonumber(amount) or 0.0
    local neg = val < 0.0
    local absVal = math.abs(val)
    local prefix = neg and "-¥" or (showPlus and val > 0.0 and "+¥" or "¥")

    if absVal >= 100000000.0 then
        return string.format("%s%.2f亿", prefix, absVal / 100000000.0)
    elseif absVal >= 100000.0 then
        return string.format("%s%.1f万", prefix, absVal / 10000.0)
    end

    local intVal = math.floor(absVal + 0.5)
    local raw = string.format("%d", intVal)
    local formatted = raw
    while true do
        local nextStr, k = formatted:gsub("^(%d+)(%d%d%d)", "%1,%2")
        formatted = nextStr
        if k == 0 then
            break
        end
    end
    return prefix .. formatted
end

--- 精确千分位金额格式化（始终输出整数千分位如 ¥14,800，用于日结单/对账同屏一致）
---@param amount number|nil
---@param showPlus? boolean
---@return string
function M.FormatMoneyExact(amount, showPlus)
    local val = tonumber(amount) or 0.0
    local neg = val < 0.0
    local absVal = math.abs(val)
    local prefix = neg and "-¥" or (showPlus and val > 0.0 and "+¥" or "¥")

    local intVal = math.floor(absVal + 0.5)
    local formatted = string.format("%d", intVal)
    while true do
        local nextStr, k = formatted:gsub("^(%d+)(%d%d%d)", "%1,%2")
        formatted = nextStr
        if k == 0 then
            break
        end
    end
    return prefix .. formatted
end

--- 格式化时间（例如 18.5 -> "18:30"）
---@param hour number|nil
---@return string
function M.FormatClock(hour)
    local hVal = tonumber(hour) or 8.0
    if hVal < 0.0 then hVal = 0.0 end
    local hh = math.floor(hVal) % 24
    local mm = math.floor((hVal - math.floor(hVal)) * 60.0 + 0.001)
    if mm >= 60 then mm = 59 end
    return string.format("%02d:%02d", hh, mm)
end

--- 按语义色调返回色组（支持暗房与纸媒两种模式）
---@param tone? string "orange"|"blue"|"green"|"red"|"amber"|"purple"|"coral"|"muted"|"paper_red"|"paper_amber"|"paper_green"|"paper_blue"
---@return RGBAColor bg, RGBAColor border, RGBAColor fg
function M.ResolveToneColors(tone)
    if tone == "blue" then
        return M.COLORS.techBlueSoft, M.COLORS.techBlue, M.COLORS.techBlue
    elseif tone == "green" then
        return M.COLORS.successSoft, M.COLORS.success, M.COLORS.success
    elseif tone == "red" then
        return M.COLORS.dangerSoft, M.COLORS.danger, M.COLORS.danger
    elseif tone == "amber" then
        return M.COLORS.warmAmberSoft, M.COLORS.warmAmber, M.COLORS.warmAmber
    elseif tone == "purple" then
        return M.COLORS.eraPurpleSoft, M.COLORS.eraPurple, M.COLORS.eraPurple
    elseif tone == "coral" then
        return { 236, 98, 114, 42 }, M.COLORS.coral, M.COLORS.coral
    elseif tone == "muted" then
        return { 218, 196, 168, 22 }, { 218, 196, 168, 72 }, M.COLORS.textSecondary
    elseif tone == "paper_red" then
        return M.COLORS.stampRedSoft, M.COLORS.stampRed, M.COLORS.stampRed
    elseif tone == "paper_amber" then
        return { 196, 128, 36, 32 }, M.COLORS.inkGold, M.COLORS.inkGold
    elseif tone == "paper_green" then
        return { 26, 122, 86, 28 }, M.COLORS.inkGreen, M.COLORS.inkGreen
    elseif tone == "paper_blue" then
        return { 34, 86, 136, 28 }, M.COLORS.inkBlue, M.COLORS.inkBlue
    end
    return M.COLORS.warmOrangeSoft, M.COLORS.warmOrange, M.COLORS.warmOrange
end

-- ============================================================================
-- 通用高质感控件工厂（零 Emoji、无 RichText、无 maxLines、无冗余方括号）
-- ============================================================================

--- 安全多行标签（强制 whiteSpace = "normal", flexShrink = 1，不设置 maxLines）
---@param props LabelProps
---@return Label
function M.MultilineLabel(props)
    ---@type table<string, any>
    local p = {}
    local wrapCols = nil
    for k, v in pairs(props or {}) do
        if k == "wrapCols" then
            wrapCols = v
        elseif k ~= "maxLines" then
            p[k] = v
        end
    end
    p.text = M.SafeWrapText(p.text or "", wrapCols)
    p.whiteSpace = "normal"
    if p.flexShrink == nil then
        p.flexShrink = 1
    end
    p.fontSize = p.fontSize or M.FONT_SIZE.BODY
    p.fontColor = p.fontColor or M.COLORS.text
    p.lineHeight = p.lineHeight or 1.42
    return UI.Label(p --[[@as LabelProps]])
end

--- 单行标题/数值标签（默认 nowrap，避免被挤成竖排单字！）
---@param props LabelProps
---@return Label
function M.Text(props)
    ---@type table<string, any>
    local p = {}
    for k, v in pairs(props or {}) do
        if k ~= "maxLines" then
            p[k] = v
        end
    end
    p.text = M.SafeText(p.text or "")
    p.fontSize = p.fontSize or M.FONT_SIZE.BODY
    p.fontColor = p.fontColor or M.COLORS.text
    if p.whiteSpace == nil then
        p.whiteSpace = "nowrap"
    end
    return UI.Label(p --[[@as LabelProps]])
end

--- 温暖胶片暗房面板（微渐变 + 暖金细边 + 顶边 1px 内高光）
---@param props PanelProps
---@return Panel
function M.GlassPanel(props)
    ---@type table<string, any>
    local p = {}
    for k, v in pairs(props or {}) do
        p[k] = v
    end
    if p.backgroundColor == nil and p.backgroundGradient == nil and p.backgroundImage == nil then
        p.backgroundColor = M.COLORS.glassBg
    end
    p.borderColor = p.borderColor or M.COLORS.glassBorder
    p.borderWidth = p.borderWidth ~= nil and p.borderWidth or 1
    p.borderRadius = p.borderRadius ~= nil and p.borderRadius or 12
    p.backdropBlur = p.backdropBlur ~= nil and p.backdropBlur or 8
    p.boxShadow = p.boxShadow ~= nil and p.boxShadow or M.SHADOW.HUD
    return UI.Panel(p --[[@as PanelProps]])
end

--- 纪实米纸面板（合同 / 票据 / 终局回忆录 / 信笺专用）
---@param props PanelProps
---@return Panel
function M.PaperPanel(props)
    ---@type table<string, any>
    local p = {}
    for k, v in pairs(props or {}) do
        p[k] = v
    end
    if p.backgroundColor == nil and p.backgroundGradient == nil then
        p.backgroundColor = M.COLORS.receiptBg
    end
    p.borderColor = p.borderColor or M.COLORS.receiptLine
    p.borderWidth = p.borderWidth ~= nil and p.borderWidth or 1
    p.borderRadius = p.borderRadius ~= nil and p.borderRadius or 10
    p.boxShadow = p.boxShadow ~= nil and p.boxShadow or M.SHADOW.PAPER
    return UI.Panel(p --[[@as PanelProps]])
end

--- 极简杂志角标（自动去除首尾 "[...]" 调试括号，永不折成竖排）
---@param text string
---@param tone? string
---@param extraProps? PanelProps
---@return Panel
function M.TagBadge(text, tone, extraProps)
    local bg, border, fg = M.ResolveToneColors(tone)
    local clean = M.CleanTagText(text)

    ---@type table<string, any>
    local p = {
        alignSelf = "flex-start",
        paddingHorizontal = 8,
        paddingVertical = 2,
        borderRadius = 5,
        backgroundColor = bg,
        borderColor = border,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        flexShrink = 0,
        pointerEvents = "none",
        children = {
            M.Text({
                text = clean,
                fontSize = M.FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = fg,
                flexShrink = 0,
            }),
        },
    }
    if type(extraProps) == "table" then
        for k, v in pairs(extraProps) do
            p[k] = v
        end
    end
    return UI.Panel(p --[[@as PanelProps]])
end

--- 优雅关闭按钮（圆形/圆角极简 × 胶囊，热区 >= 44pt，告别 "[关闭]"）
---@param id string
---@param onClick fun()
---@param opts? { text?: string, paper?: boolean }
---@return Panel
function M.CloseButton(id, onClick, opts)
    local cfg = opts or {}
    local isPaper = (cfg.paper == true)
    local lblText = cfg.text or "关闭"
    local bg = isPaper and { 226, 214, 190, 240 } or { 44, 37, 32, 228 }
    local bd = isPaper and M.COLORS.receiptLine or M.COLORS.glassBorderStrong
    local fg = isPaper and M.COLORS.receiptSub or M.COLORS.textSecondary

    return UI.Panel({
        id = id,
        minWidth = 58,
        minHeight = 44,
        paddingHorizontal = 12,
        paddingVertical = 6,
        borderRadius = 10,
        backgroundColor = bg,
        borderColor = bd,
        borderWidth = 1,
        flexShrink = 0,
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "auto",
        transition = "backgroundColor 0.16s easeOut, scale 0.14s easeOut",
        onClick = function()
            if type(onClick) == "function" then
                onClick()
            end
        end,
        children = {
            M.Text({
                text = M.CleanTagText(lblText),
                fontSize = M.FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = fg,
                pointerEvents = "none",
            }),
        },
    })
end

--- 高质感大号行动按钮（支持渐变、副标题、>=46pt 热区）
---@param opts { id?: string, text: string, subText?: string, variant?: "primary"|"secondary"|"success"|"danger"|"paper_primary"|"paper_secondary", disabled?: boolean, flexGrow?: number, width?: number|string, onClick?: fun() }
---@return Panel
function M.ActionButton(opts)
    local v = opts.variant or "primary"
    local disabled = opts.disabled == true
    local bg = M.COLORS.warmOrange
    local grad = nil
    local bd = { 255, 224, 168, 180 }
    local fg = M.COLORS.textDark
    local subFg = { 54, 34, 14, 220 }

    if disabled then
        bg = { 38, 33, 29, 176 }
        bd = { 130, 118, 106, 68 }
        fg = M.COLORS.textMuted
        subFg = M.COLORS.textMuted
    elseif v == "primary" then
        grad = M.GRADIENTS.WARM_CTA
        bd = { 255, 228, 174, 196 }
        fg = M.COLORS.textDark
    elseif v == "secondary" then
        bg = { 46, 39, 34, 232 }
        bd = M.COLORS.glassBorderStrong
        fg = M.COLORS.text
        subFg = M.COLORS.textSecondary
    elseif v == "success" then
        bg = { 26, 86, 66, 240 }
        bd = M.COLORS.success
        fg = M.COLORS.textCash
        subFg = M.COLORS.textSecondary
    elseif v == "danger" then
        bg = { 76, 26, 26, 238 }
        bd = M.COLORS.danger
        fg = { 255, 190, 184, 255 }
        subFg = M.COLORS.textSecondary
    elseif v == "paper_primary" then
        grad = M.GRADIENTS.CRIMSON_SEAL
        bd = { 236, 130, 122, 180 }
        fg = { 255, 248, 240, 255 }
        subFg = { 255, 228, 220, 220 }
    elseif v == "paper_secondary" then
        bg = M.COLORS.receiptCard
        bd = M.COLORS.receiptLine
        fg = M.COLORS.receiptText
        subFg = M.COLORS.receiptSub
    end

    ---@type Widget[]
    local kids = {
        M.Text({
            text = M.SafeText(opts.text or ""),
            fontSize = M.FONT_SIZE.SUBTITLE,
            fontWeight = "bold",
            fontColor = fg,
            pointerEvents = "none",
        }),
    }
    if type(opts.subText) == "string" and opts.subText ~= "" then
        table.insert(kids, M.Text({
            text = M.SafeText(opts.subText),
            fontSize = M.FONT_SIZE.CAPTION,
            fontColor = subFg,
            pointerEvents = "none",
        }))
    end

    return UI.Panel({
        id = opts.id,
        flexGrow = opts.flexGrow,
        flexShrink = 1,
        width = opts.width or (opts.flexGrow == nil and "100%" or nil),
        minHeight = 46,
        paddingHorizontal = 14,
        paddingVertical = 8,
        gap = 2,
        borderRadius = 11,
        backgroundColor = grad == nil and bg or nil,
        backgroundGradient = grad,
        borderColor = bd,
        borderWidth = 1,
        boxShadow = disabled and false or M.SHADOW.BUTTON,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = disabled and "none" or "auto",
        transition = "opacity 0.16s easeOut, scale 0.14s easeOut",
        onClick = function()
            if not disabled and type(opts.onClick) == "function" then
                opts.onClick()
            end
        end,
        children = kids,
    })
end

--- 多行可点击杂志风卡片按钮（左侧强调色条 + 清晰层级，触控高度 >= 48pt）
---@param opts { id?: string, title: string, subtitle?: string, tag?: string, tagTone?: string, badgeRight?: string, selected?: boolean, disabled?: boolean, accent?: "orange"|"blue"|"green"|"amber"|"purple"|"red", paper?: boolean, onClick?: fun() }
---@return Panel
function M.CardButton(opts)
    local isSelected = opts.selected == true
    local isDisabled = opts.disabled == true
    local isPaper = opts.paper == true
    local dimVisual = isDisabled and (not isSelected)

    local accentColor = M.COLORS.warmOrange
    if opts.accent == "blue" then
        accentColor = isPaper and M.COLORS.inkBlue or M.COLORS.techBlue
    elseif opts.accent == "green" then
        accentColor = isPaper and M.COLORS.inkGreen or M.COLORS.success
    elseif opts.accent == "amber" then
        accentColor = isPaper and M.COLORS.inkGold or M.COLORS.warmAmber
    elseif opts.accent == "purple" then
        accentColor = M.COLORS.eraPurple
    elseif opts.accent == "red" then
        accentColor = isPaper and M.COLORS.stampRed or M.COLORS.danger
    elseif isPaper then
        accentColor = M.COLORS.inkGold
    end

    local bg = isPaper and M.COLORS.receiptCard or M.COLORS.glassCard
    local border = isPaper and M.COLORS.receiptLine or M.COLORS.glassBorder
    if isSelected then
        bg = isPaper and { 246, 232, 202, 255 } or { 46, 36, 26, 238 }
        border = accentColor
    elseif dimVisual then
        bg = isPaper and { 228, 220, 204, 180 } or { 24, 21, 19, 148 }
        border = isPaper and M.COLORS.receiptLineSoft or { 140, 128, 114, 44 }
    end

    local titleColor = isPaper and (dimVisual and M.COLORS.receiptMuted or M.COLORS.receiptText)
        or (dimVisual and M.COLORS.textMuted or M.COLORS.text)
    local subColor = isPaper and (dimVisual and M.COLORS.receiptMuted or M.COLORS.receiptSub)
        or (dimVisual and M.COLORS.textMuted or M.COLORS.textSecondary)

    ---@type Widget[]
    local headerChildren = {}
    if opts.tag and opts.tag ~= "" then
        local tagTone = opts.tagTone or opts.accent or "orange"
        if isPaper and (tagTone == "orange" or tagTone == "amber") then
            tagTone = "paper_amber"
        elseif isPaper and tagTone == "green" then
            tagTone = "paper_green"
        elseif isPaper and tagTone == "red" then
            tagTone = "paper_red"
        elseif isPaper and tagTone == "blue" then
            tagTone = "paper_blue"
        end
        table.insert(headerChildren, M.TagBadge(opts.tag, tagTone))
    end
    table.insert(headerChildren, M.MultilineLabel({
        text = opts.title or "",
        fontSize = M.FONT_SIZE.SUBTITLE,
        fontWeight = "bold",
        fontColor = titleColor,
        flexGrow = 1,
        flexShrink = 1,
        lineHeight = 1.3,
    }))
    if opts.badgeRight and opts.badgeRight ~= "" then
        table.insert(headerChildren, M.Text({
            text = M.CleanTagText(opts.badgeRight),
            fontSize = M.FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = dimVisual and (isPaper and M.COLORS.receiptMuted or M.COLORS.textMuted) or accentColor,
            flexShrink = 0,
        }))
    end

    ---@type Widget[]
    local bodyChildren = {
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 7,
            pointerEvents = "none",
            children = headerChildren,
        }),
    }

    if opts.subtitle and opts.subtitle ~= "" then
        table.insert(bodyChildren, M.MultilineLabel({
            text = opts.subtitle,
            fontSize = M.FONT_SIZE.BODY_SMALL,
            fontColor = subColor,
            width = "100%",
            lineHeight = 1.36,
            pointerEvents = "none",
        }))
    end

    return UI.Panel({
        id = opts.id,
        width = "100%",
        minHeight = 48,
        paddingHorizontal = 12,
        paddingVertical = 9,
        gap = 4,
        borderRadius = 10,
        backgroundColor = bg,
        borderColor = border,
        borderWidth = isSelected and 2 or 1,
        borderLeftWidth = isSelected and 4 or (dimVisual and 1 or 3),
        borderLeftColor = dimVisual and border or accentColor,
        pointerEvents = isDisabled and "none" or "auto",
        transition = "backgroundColor 0.16s easeOut, borderColor 0.16s easeOut",
        onClick = function()
            if not isDisabled and type(opts.onClick) == "function" then
                opts.onClick()
            end
        end,
        children = bodyChildren,
    })
end

return M
