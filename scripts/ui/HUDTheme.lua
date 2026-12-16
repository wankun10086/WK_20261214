-- ============================================================================
-- HUDTheme.lua
-- 《如果当年》3D 任务驱动模拟经营 — 半透明深色毛玻璃 HUD 主题与安全文案工具
-- 纪律：
--   - 仅使用引擎内置 Fonts/MiSans-Regular.ttf 与 Fonts/MiSans-Bold.ttf
--   - 零缺字方块：禁止原生 Emoji 与全角货币符，统一半角 ¥ / 元与简洁中文角标
--   - 正文一律 UI.Label { whiteSpace = "normal", flexShrink = 1 }，禁用 RichText / maxLines
-- ============================================================================

local UI = require("urhox-libs/UI")
local DefaultDark = require("urhox-libs/UI/Theme/DefaultDark")

---@class HUDThemeModule
local M = {}

M.FONT_REGULAR = "Fonts/MiSans-Regular.ttf"
M.FONT_BOLD = "Fonts/MiSans-Bold.ttf"

-- 字号常量（单位 pt；UrhoX UI pixel 模式下 1pt ≈ 1.333px，移动端基线正文 >= 11pt）
M.FONT_SIZE = {
    DISPLAY = 19.0,
    HEADLINE = 16.0,
    TITLE = 13.5,
    SUBTITLE = 12.0,
    BODY = 11.0,
    BODY_SMALL = 10.5,
    CAPTION = 9.5,
    TINY = 9.0,
}

-- 核心语义色板（半透明深色毛玻璃 + 高对比暖橙 / 科技蓝 / 收益金绿）
M.COLORS = {
    -- 毛玻璃底色
    glassBg = { 12, 18, 30, 198 },
    glassBgStrong = { 10, 16, 28, 224 },
    glassBgLight = { 22, 32, 48, 178 },
    glassCard = { 16, 24, 38, 212 },
    glassHover = { 30, 44, 66, 224 },
    glassBorder = { 148, 176, 212, 68 },
    glassBorderStrong = { 148, 176, 212, 118 },
    overlayBackdrop = { 6, 10, 18, 148 },

    -- 主强调色（暖橙夜市烟火 & 科技蓝创业）
    warmOrange = { 255, 159, 67, 255 },        -- #FF9F43 暖橙主行动色
    warmOrangeHover = { 255, 180, 102, 255 },
    warmOrangePressed = { 224, 126, 36, 255 },
    warmOrangeSoft = { 255, 159, 67, 46 },
    warmAmber = { 251, 191, 36, 255 },         -- #FBBF24 任务金 / 收益金
    warmAmberSoft = { 251, 191, 36, 44 },

    techBlue = { 56, 189, 248, 255 },          -- #38BDF8 科技蓝（创业 / 办公室）
    techBlueHover = { 104, 208, 252, 255 },
    techBluePressed = { 24, 148, 212, 255 },
    techBlueSoft = { 56, 189, 248, 44 },

    -- 功能语义色
    success = { 52, 211, 153, 255 },           -- #34D399 现金 / 完成 / 交付
    successSoft = { 52, 211, 153, 44 },
    warning = { 250, 204, 21, 255 },           -- #FACC15 提醒 / 倒计时
    warningSoft = { 250, 204, 21, 44 },
    danger = { 248, 113, 113, 255 },           -- #F87171 紧急 / Bug / 扣款
    dangerSoft = { 248, 113, 113, 48 },
    eraPurple = { 167, 139, 250, 255 },        -- #A78BFA 跨年 / 里程碑

    -- 文字色
    text = { 244, 247, 252, 255 },
    textSecondary = { 190, 202, 220, 255 },
    textMuted = { 142, 158, 180, 255 },
    textDark = { 18, 24, 34, 255 },
    textGold = { 255, 224, 122, 255 },
    textCash = { 110, 242, 186, 255 },

    -- 小票结算专用（保留清晰米纸质感与雷达图高对比）
    receiptBg = { 245, 239, 226, 248 },
    receiptText = { 30, 26, 24, 255 },
    receiptSub = { 92, 84, 76, 255 },
    receiptLine = { 172, 160, 142, 255 },
    stampRed = { 216, 62, 68, 255 },

    -- 透明
    transparent = { 0, 0, 0, 0 },
}

-- 兼容 RadarChart.lua 的色板结构
M.PALETTE = {
    BASE = {
        border = { 120, 148, 184, 150 },
        primary = M.COLORS.warmOrange,
        text = M.COLORS.receiptText,
        receiptLine = M.COLORS.receiptLine,
        receiptBg = M.COLORS.receiptBg,
        receiptSub = M.COLORS.receiptSub,
        stampRed = M.COLORS.stampRed,
    },
}

-- 轻量软投影
M.SHADOW = {
    HUD = {
        { x = 0, y = 3, blur = 12, color = { 0, 0, 0, 96 } },
    },
    BUTTON = {
        { x = 0, y = 4, blur = 14, color = { 0, 0, 0, 120 } },
    },
    MODAL = {
        { x = 0, y = 8, blur = 24, color = { 0, 0, 0, 150 } },
    },
    BUBBLE = {
        { x = 0, y = 2, blur = 8, color = { 0, 0, 0, 110 } },
    },
}

-- 扩展 DefaultDark 主题，强制字体切为内置 MiSans（Regular + Bold）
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
        primaryDeep = { 176, 92, 22, 255 },
        primarySoft = M.COLORS.warmOrangeSoft,
        primaryShadow = { 160, 82, 18, 255 },

        secondary = { 42, 62, 88, 230 },
        secondaryHover = { 56, 82, 114, 240 },
        secondaryPressed = { 30, 46, 66, 240 },
        secondaryDeep = { 22, 34, 50, 240 },
        secondaryShadow = { 14, 22, 34, 200 },

        background = { 10, 15, 24, 240 },
        surface = M.COLORS.glassBg,
        surfaceAlt = M.COLORS.glassBgLight,
        surfaceRaised = M.COLORS.glassCard,

        text = M.COLORS.text,
        textSecondary = M.COLORS.textSecondary,
        textMuted = M.COLORS.textMuted,
        textInverse = { 255, 255, 255, 255 },

        border = M.COLORS.glassBorder,
        borderStrong = M.COLORS.glassBorderStrong,
        borderFocus = M.COLORS.techBlue,
        divider = { 148, 176, 212, 48 },

        success = M.COLORS.success,
        successHover = { 80, 226, 170, 255 },
        successPressed = { 34, 172, 122, 255 },
        successShadow = { 24, 130, 92, 255 },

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
            trackBgColor = { 255, 255, 255, 34 },
            fillColor = M.COLORS.warmOrange,
        },
    },
})

-- ============================================================================
-- 安全文本与金额格式化（严禁全角货币符与小数 %d）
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

--- 精确千分位金额格式化（始终输出整数千分位如 ¥14,800，绝不折算万，用于日结单/对账同屏一致）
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

-- ============================================================================
-- 通用毛玻璃控件工厂（零 Emoji、无 RichText、无 maxLines）
-- ============================================================================

--- 安全多行标签（强制 whiteSpace = "normal", flexShrink = 1，不设置 maxLines）
---@param props LabelProps
---@return Label
function M.MultilineLabel(props)
    ---@type table<string, any>
    local p = {}
    for k, v in pairs(props or {}) do
        if k ~= "maxLines" then
            p[k] = v
        end
    end
    p.text = M.SafeText(p.text or "")
    p.whiteSpace = "normal"
    if p.flexShrink == nil then
        p.flexShrink = 1
    end
    p.fontSize = p.fontSize or M.FONT_SIZE.BODY
    p.fontColor = p.fontColor or M.COLORS.text
    p.lineHeight = p.lineHeight or 1.35
    return UI.Label(p --[[@as LabelProps]])
end

--- 单行标题/数值标签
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
    return UI.Label(p --[[@as LabelProps]])
end

--- 半透明深色毛玻璃面板
---@param props PanelProps
---@return Panel
function M.GlassPanel(props)
    ---@type table<string, any>
    local p = {}
    for k, v in pairs(props or {}) do
        p[k] = v
    end
    p.backgroundColor = p.backgroundColor or M.COLORS.glassBg
    p.borderColor = p.borderColor or M.COLORS.glassBorder
    p.borderWidth = p.borderWidth ~= nil and p.borderWidth or 1
    p.borderRadius = p.borderRadius ~= nil and p.borderRadius or 12
    p.backdropBlur = p.backdropBlur ~= nil and p.backdropBlur or 8
    p.boxShadow = p.boxShadow ~= nil and p.boxShadow or M.SHADOW.HUD
    return UI.Panel(p --[[@as PanelProps]])
end

--- 紧凑角标标签（如 "[夜市]" "[主线]" "[Bug]"）
---@param text string
---@param tone? string "orange"|"blue"|"green"|"red"|"amber"|"purple"|"muted"
---@param extraProps? PanelProps
---@return Panel
function M.TagBadge(text, tone, extraProps)
    local bg = M.COLORS.warmOrangeSoft
    local border = M.COLORS.warmOrange
    local fg = M.COLORS.warmOrange

    if tone == "blue" then
        bg = M.COLORS.techBlueSoft
        border = M.COLORS.techBlue
        fg = M.COLORS.techBlue
    elseif tone == "green" then
        bg = M.COLORS.successSoft
        border = M.COLORS.success
        fg = M.COLORS.success
    elseif tone == "red" then
        bg = M.COLORS.dangerSoft
        border = M.COLORS.danger
        fg = M.COLORS.danger
    elseif tone == "amber" then
        bg = M.COLORS.warmAmberSoft
        border = M.COLORS.warmAmber
        fg = M.COLORS.warmAmber
    elseif tone == "purple" then
        bg = { 167, 139, 250, 44 }
        border = M.COLORS.eraPurple
        fg = M.COLORS.eraPurple
    elseif tone == "muted" then
        bg = { 148, 176, 212, 32 }
        border = { 148, 176, 212, 84 }
        fg = M.COLORS.textSecondary
    end

    ---@type table<string, any>
    local p = {
        paddingHorizontal = 7,
        paddingVertical = 2,
        borderRadius = 6,
        backgroundColor = bg,
        borderColor = border,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "none",
        children = {
            M.Text({
                text = text,
                fontSize = M.FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = fg,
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

--- 多行可点击卡片按钮（替代单行 UI.Button，触控高度 >= 48pt）
---@param opts { id?: string, title: string, subtitle?: string, tag?: string, tagTone?: string, badgeRight?: string, selected?: boolean, disabled?: boolean, accent?: "orange"|"blue"|"green"|"amber", onClick?: fun() }
---@return Panel
function M.CardButton(opts)
    local isSelected = opts.selected == true
    local isDisabled = opts.disabled == true
    -- 已选中/已上架态（如已解锁配方）即使不可重复点击，也保持清晰可读高亮，不被禁用灰覆盖
    local dimVisual = isDisabled and (not isSelected)

    local accentColor = M.COLORS.warmOrange
    if opts.accent == "blue" then
        accentColor = M.COLORS.techBlue
    elseif opts.accent == "green" then
        accentColor = M.COLORS.success
    elseif opts.accent == "amber" then
        accentColor = M.COLORS.warmAmber
    end

    local bg = isSelected and { 36, 48, 70, 232 } or M.COLORS.glassBgLight
    local border = isSelected and accentColor or M.COLORS.glassBorder
    if dimVisual then
        bg = { 24, 30, 42, 150 }
        border = { 110, 124, 144, 52 }
    end

    ---@type Widget[]
    local headerChildren = {}
    if opts.tag and opts.tag ~= "" then
        table.insert(headerChildren, M.TagBadge(opts.tag, opts.tagTone or opts.accent or "orange"))
    end
    table.insert(headerChildren, M.MultilineLabel({
        text = opts.title or "",
        fontSize = M.FONT_SIZE.SUBTITLE,
        fontWeight = "bold",
        fontColor = dimVisual and M.COLORS.textMuted or M.COLORS.text,
        flexGrow = 1,
        flexShrink = 1,
    }))
    if opts.badgeRight and opts.badgeRight ~= "" then
        table.insert(headerChildren, M.Text({
            text = opts.badgeRight,
            fontSize = M.FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = dimVisual and M.COLORS.textMuted or accentColor,
        }))
    end

    ---@type Widget[]
    local bodyChildren = {
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 6,
            pointerEvents = "none",
            children = headerChildren,
        }),
    }

    if opts.subtitle and opts.subtitle ~= "" then
        table.insert(bodyChildren, M.MultilineLabel({
            text = opts.subtitle,
            fontSize = M.FONT_SIZE.BODY_SMALL,
            fontColor = dimVisual and M.COLORS.textMuted or M.COLORS.textSecondary,
            width = "100%",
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
        pointerEvents = isDisabled and "none" or "auto",
        onClick = function()
            if not isDisabled and type(opts.onClick) == "function" then
                opts.onClick()
            end
        end,
        children = bodyChildren,
    })
end

return M
