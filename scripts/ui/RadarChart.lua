-- ============================================================================
-- RadarChart.lua
-- 《如果当年》纪实美学矢量图表与票据装饰控件（Widget:Render(nvg) 内绘制）：
--   1. RadarChart: 6 维人生雷达图（暖琥珀径向渐变多边形 + 发光圆点 + 弹性展开）
--   2. ReceiptDivider: 纪念票根锯齿边 / 复古虚线 / 杂志双细线分隔条
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")

local PALETTE = HUDTheme.PALETTE
local FONT_SIZE = HUDTheme.FONT_SIZE

local DEFAULT_LABELS = { "财富", "幸福", "健康", "家庭", "成就", "无憾" }
local NAMED_KEYS = { "wealth", "happiness", "health", "family", "achievement", "regret_free" }

-- ============================================================================
-- 1. RadarChart (6 维六边形能力雷达图)
-- ============================================================================

---@class RadarChartProps : WidgetProps
---@field values? number[]|table<string, number> 6 维分值（数组 1..6 或命名表）
---@field labels? string[] 6 个顶点标签（默认 财富/幸福/健康/家庭/成就/无憾）
---@field maxValue? number 满分上限（默认 100）
---@field fillColor? RGBAColor 数据多边形填充色
---@field strokeColor? RGBAColor 数据多边形描边色
---@field gridColor? RGBAColor 网格线颜色
---@field labelColor? RGBAColor 顶点文字颜色
---@field scoreColor? RGBAColor 顶点分值文字颜色
---@field showScores? boolean 是否在标签旁显示数值（默认 true）
---@field rings? integer 同心六边形环数（默认 4）
---@field animProgress? number 展开动画进度 0..1（默认 1.0）

---@class RadarChart : Widget
---@overload fun(props?: RadarChartProps): RadarChart
---@field props RadarChartProps
---@field values_ number[]
---@field labels_ string[]
---@field maxValue_ number
---@field rings_ integer
---@field animProgress_ number
local RadarChart = UI.Widget:Extend("RadarChart")

---@param rawValues table|nil
---@param maxVal number
---@return number[]
local function normalizeValues(rawValues, maxVal)
    local out = { 50.0, 50.0, 50.0, 50.0, 50.0, 50.0 }
    if type(rawValues) ~= "table" then
        return out
    end
    ---@type table<any, any>
    local map = rawValues
    for i = 1, 6 do
        local v = map[i]
        if v == nil then
            v = map[NAMED_KEYS[i]]
        end
        if v == nil and i == 6 then
            v = map["no_regret"] or map["regretFree"]
        end
        local num = tonumber(v)
        if num ~= nil then
            if num < 0.0 then num = 0.0 end
            if num > maxVal then num = maxVal end
            out[i] = num
        end
    end
    return out
end

---@param props? RadarChartProps
function RadarChart:Init(props)
    local p = props or {}
    p.width = p.width or 272
    p.height = p.height or 212
    p.pointerEvents = p.pointerEvents or "none"

    self.maxValue_ = tonumber(p.maxValue) or 100.0
    if self.maxValue_ <= 0.0 then
        self.maxValue_ = 100.0
    end
    self.rings_ = math.max(1, math.floor(tonumber(p.rings) or 4))
    self.labels_ = p.labels or DEFAULT_LABELS
    self.values_ = normalizeValues(p.values, self.maxValue_)
    local initAnim = tonumber(p.animProgress)
    self.animProgress_ = (initAnim ~= nil) and math.max(0.0, math.min(1.0, initAnim)) or 1.0

    UI.Widget.Init(self, p)
end

---@param progress number
---@return RadarChart
function RadarChart:SetAnimProgress(progress)
    local t = tonumber(progress) or 1.0
    if t < 0.0 then t = 0.0 end
    if t > 1.0 then t = 1.0 end
    self.animProgress_ = t
    return self
end

---@param values number[]|table<string, number>
---@return RadarChart
function RadarChart:SetValues(values)
    self.values_ = normalizeValues(values, self.maxValue_)
    return self
end

---@param labels string[]
---@return RadarChart
function RadarChart:SetLabels(labels)
    if type(labels) == "table" and #labels >= 6 then
        self.labels_ = labels
    end
    return self
end

---@param nvg NVGContextWrapper
function RadarChart:Render(nvg)
    local p = self.props
    if p.backgroundColor or p.borderColor then
        self:RenderFullBackground(nvg)
    end

    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 10 or l.h <= 10 then
        return
    end

    local cx = l.x + l.w * 0.5
    local cy = l.y + l.h * 0.5
    local marginX = 64.0
    local marginY = 28.0
    local radius = math.max(22.0, math.min(l.w * 0.5 - marginX, l.h * 0.5 - marginY))

    local gridColor = p.gridColor or PALETTE.BASE.border
    local fillColor = p.fillColor or { 232, 134, 52, 92 }
    local strokeColor = p.strokeColor or { 208, 92, 42, 255 }
    local labelColor = p.labelColor or PALETTE.BASE.text
    local scoreColor = p.scoreColor or HUDTheme.COLORS.stampRed
    local showScores = p.showScores ~= false

    local cosA = {}
    local sinA = {}
    for i = 1, 6 do
        local a = -math.pi * 0.5 + (i - 1) * (math.pi / 3.0)
        cosA[i] = math.cos(a)
        sinA[i] = math.sin(a)
    end

    -- 1. 绘制暖纸感同心六边形底盘与细网格
    for rIdx = self.rings_, 1, -1 do
        local r = radius * (rIdx / self.rings_)
        nvgBeginPath(nvg)
        for i = 1, 6 do
            local px = cx + cosA[i] * r
            local py = cy + sinA[i] * r
            if i == 1 then
                nvgMoveTo(nvg, px, py)
            else
                nvgLineTo(nvg, px, py)
            end
        end
        nvgClosePath(nvg)
        if rIdx % 2 == 0 then
            nvgFillColor(nvg, nvgRGBA(gridColor[1], gridColor[2], gridColor[3], 20))
            nvgFill(nvg)
        end
        local alpha = (rIdx == self.rings_) and 168 or 96
        nvgStrokeColor(nvg, nvgRGBA(gridColor[1], gridColor[2], gridColor[3], alpha))
        nvgStrokeWidth(nvg, rIdx == self.rings_ and 1.5 or 0.9)
        nvgStroke(nvg)
    end

    -- 2. 绘制 6 条柔和径向轴线
    nvgBeginPath(nvg)
    for i = 1, 6 do
        nvgMoveTo(nvg, cx, cy)
        nvgLineTo(nvg, cx + cosA[i] * radius, cy + sinA[i] * radius)
    end
    nvgStrokeColor(nvg, nvgRGBA(gridColor[1], gridColor[2], gridColor[3], 92))
    nvgStrokeWidth(nvg, 0.9)
    nvgStroke(nvg)

    -- 3. 计算数据顶点（easeOutBack 微弹展开动画）
    local ap = self.animProgress_ or 1.0
    local eased
    if ap >= 1.0 then
        eased = 1.0
    else
        local u = 1.0 - ap
        eased = 1.0 - u * u * u
    end

    local ptsX = {}
    local ptsY = {}
    for i = 1, 6 do
        local val = self.values_[i] or 0.0
        local ratio = math.max(0.08, val / self.maxValue_) * eased
        ptsX[i] = cx + cosA[i] * radius * ratio
        ptsY[i] = cy + sinA[i] * radius * ratio
    end

    -- 4. 暖琥珀径向渐变多边形 + 精致实描边
    nvgBeginPath(nvg)
    for i = 1, 6 do
        if i == 1 then
            nvgMoveTo(nvg, ptsX[i], ptsY[i])
        else
            nvgLineTo(nvg, ptsX[i], ptsY[i])
        end
    end
    nvgClosePath(nvg)
    nvgFillPaint(nvg, nvgRadialGradient(nvg, cx, cy, 4.0, radius,
        nvgRGBA(fillColor[1], fillColor[2], fillColor[3], math.min(255, (fillColor[4] or 92) + 42)),
        nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], math.max(24, (fillColor[4] or 92) - 24))))
    nvgFill(nvg)

    nvgStrokeColor(nvg, nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], strokeColor[4] or 255))
    nvgStrokeWidth(nvg, 2.2)
    nvgLineJoin(nvg, NVG_ROUND)
    nvgStroke(nvg)

    -- 5. 发光圆形顶点节点（外柔晕 + 实心核 + 白高光点）
    for i = 1, 6 do
        nvgBeginPath(nvg)
        nvgCircle(nvg, ptsX[i], ptsY[i], 6.5)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, ptsX[i], ptsY[i], 1.5, 6.5,
            nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], 110),
            nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], 0)))
        nvgFill(nvg)

        nvgBeginPath(nvg)
        nvgCircle(nvg, ptsX[i], ptsY[i], 3.2)
        nvgFillColor(nvg, nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], 255))
        nvgFill(nvg)

        nvgBeginPath(nvg)
        nvgCircle(nvg, ptsX[i], ptsY[i], 1.3)
        nvgFillColor(nvg, nvgRGBA(255, 250, 240, 240))
        nvgFill(nvg)
    end

    -- 6. 绘制 6 个顶点标签与分值（全 6 维统一“浓墨标签 + 朱砂分值”分色与充足间距，根治成就与 100 粘连）
    local fontSizePx = UI.Theme.FontSize(FONT_SIZE.BODY_SMALL)
    local scoreSizePx = UI.Theme.FontSize(FONT_SIZE.CAPTION)
    local labelNvg = nvgRGBA(labelColor[1], labelColor[2], labelColor[3], labelColor[4] or 255)
    local scoreNvg = nvgRGBA(scoreColor[1], scoreColor[2], scoreColor[3], scoreColor[4] or 255)

    for i = 1, 6 do
        local name = self.labels_[i] or DEFAULT_LABELS[i]
        local scoreVal = self.values_[i] or 0.0
        local scoreStr = string.format("%d", math.floor(scoreVal + 0.5))

        local lx = cx + cosA[i] * (radius + 13.0)
        local ly = cy + sinA[i] * (radius + 13.0)
        nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))

        if i == 1 or i == 4 then
            local baseY = (i == 1) and (cy - radius - 8.0) or (cy + radius + 8.0)
            local vAlign = (i == 1) and NVG_ALIGN_BOTTOM or NVG_ALIGN_TOP
            if showScores then
                nvgFontSize(nvg, fontSizePx)
                nvgTextAlign(nvg, NVG_ALIGN_RIGHT | vAlign)
                nvgFillColor(nvg, labelNvg)
                nvgText(nvg, cx - 3.0, baseY, name)

                nvgFontSize(nvg, scoreSizePx)
                nvgTextAlign(nvg, NVG_ALIGN_LEFT | vAlign)
                nvgFillColor(nvg, scoreNvg)
                nvgText(nvg, cx + 3.0, baseY, scoreStr)
            else
                nvgFontSize(nvg, fontSizePx)
                nvgTextAlign(nvg, NVG_ALIGN_CENTER | vAlign)
                nvgFillColor(nvg, labelNvg)
                nvgText(nvg, cx, baseY, name)
            end
        else
            local alignFlag = (i == 2 or i == 3)
                and (NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
                or (NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
            nvgTextAlign(nvg, alignFlag)
            if showScores then
                nvgFontSize(nvg, fontSizePx)
                nvgFillColor(nvg, labelNvg)
                nvgText(nvg, lx, ly - 7.5, name)
                nvgFontSize(nvg, scoreSizePx)
                nvgFillColor(nvg, scoreNvg)
                nvgText(nvg, lx, ly + 8.0, scoreStr)
            else
                nvgFontSize(nvg, fontSizePx)
                nvgFillColor(nvg, labelNvg)
                nvgText(nvg, lx, ly, name)
            end
        end
    end
end

-- ============================================================================
-- 2. ReceiptDivider (纪念票根锯齿边 / 复古虚线 / 杂志双线分隔条)
-- ============================================================================

---@class ReceiptDividerProps : WidgetProps
---@field style? string "sawtooth" | "dashed" | "double_rule" | "film_strip" (default: "sawtooth")
---@field toothWidth? number 锯齿宽度（默认 12）
---@field toothHeight? number 锯齿高度（默认 6）
---@field dashWidth? number 虚线段宽（默认 7）
---@field dashGap? number 虚线间隔（默认 5）
---@field color? RGBAColor 颜色
---@field lineColor? RGBAColor 兼容别名

---@class ReceiptDivider : Widget
---@overload fun(props?: ReceiptDividerProps): ReceiptDivider
---@field props ReceiptDividerProps
local ReceiptDivider = UI.Widget:Extend("ReceiptDivider")

---@param props? ReceiptDividerProps
function ReceiptDivider:Init(props)
    local p = props or {}
    p.width = p.width or "100%"
    p.height = p.height or (p.style == "dashed" and 8 or (p.style == "double_rule" and 6 or 10))
    p.pointerEvents = p.pointerEvents or "none"
    UI.Widget.Init(self, p)
end

---@param nvg NVGContextWrapper
function ReceiptDivider:Render(nvg)
    local p = self.props
    if p.backgroundColor then
        self:RenderFullBackground(nvg)
    end

    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 2 or l.h <= 1 then
        return
    end

    local c = p.color or p.lineColor or PALETTE.BASE.receiptLine
    local nvgColor = nvgRGBA(c[1], c[2], c[3], c[4] or 255)

    if p.style == "double_rule" then
        nvgFillColor(nvg, nvgColor)
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x, l.y + 1.0, l.w, 1.5)
        nvgRect(nvg, l.x, l.y + 4.0, l.w, 0.8)
        nvgFill(nvg)
        return
    end

    if p.style == "film_strip" then
        local holeW = 8.0
        local holeH = 5.0
        local gap = 7.0
        local y = l.y + (l.h - holeH) * 0.5
        local x = l.x + 2.0
        local endX = l.x + l.w - 2.0
        nvgFillColor(nvg, nvgColor)
        while x + holeW <= endX do
            nvgBeginPath(nvg)
            nvgRoundedRect(nvg, x, y, holeW, holeH, 1.5)
            nvgFill(nvg)
            x = x + holeW + gap
        end
        return
    end

    if p.style == "dashed" then
        local dashW = tonumber(p.dashWidth) or 7.0
        local dashGap = tonumber(p.dashGap) or 5.0
        local midY = math.floor(l.y + l.h * 0.5)
        local x = l.x
        local endX = l.x + l.w
        nvgFillColor(nvg, nvgColor)
        while x < endX do
            local segW = math.min(dashW, endX - x)
            nvgBeginPath(nvg)
            nvgRect(nvg, x, midY - 0.6, segW, 1.3)
            nvgFill(nvg)
            x = x + dashW + dashGap
        end
        return
    end

    -- 精致锯齿票根边
    local toothW = math.max(6.0, tonumber(p.toothWidth) or 11.0)
    local toothH = math.min(l.h, tonumber(p.toothHeight) or 5.5)
    local baseY = l.y + l.h
    local topY = baseY - toothH
    local x = l.x
    local endX = l.x + l.w

    nvgBeginPath(nvg)
    nvgMoveTo(nvg, x, baseY)
    while x < endX do
        local halfX = math.min(x + toothW * 0.5, endX)
        local nextX = math.min(x + toothW, endX)
        nvgLineTo(nvg, halfX, topY)
        nvgLineTo(nvg, nextX, baseY)
        x = x + toothW
    end
    nvgClosePath(nvg)
    nvgFillColor(nvg, nvgColor)
    nvgFill(nvg)
end

-- ============================================================================
-- 导出模块
-- ============================================================================

local M = {
    RadarChart = RadarChart,
    ReceiptDivider = ReceiptDivider,
    DEFAULT_LABELS = DEFAULT_LABELS,
}

---@param opts? RadarChartProps
---@return RadarChart
function M.CreateRadar(opts)
    return RadarChart(opts)
end

---@param opts? ReceiptDividerProps
---@return ReceiptDivider
function M.CreateReceiptDivider(opts)
    return ReceiptDivider(opts)
end

return M
