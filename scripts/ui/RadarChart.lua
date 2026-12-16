-- ============================================================================
-- RadarChart.lua
-- 《如果当年》自定义像素风矢量控件（仅在 Widget:Render(nvg) 中绘制，不新建独立上下文）：
--   1. RadarChart: 6 维能力六边形雷达图（财富 / 幸福 / 健康 / 家庭 / 成就 / 无憾）
--   2. ReceiptDivider: 像素小票锯齿边 / 虚线分隔控件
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

--- 将数组或命名表统一规整为 6 个 0..maxValue 的数值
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
    p.width = p.width or 280
    p.height = p.height or 220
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

--- 更新雷达图展开动画进度（0..1）
---@param progress number
---@return RadarChart
function RadarChart:SetAnimProgress(progress)
    local t = tonumber(progress) or 1.0
    if t < 0.0 then t = 0.0 end
    if t > 1.0 then t = 1.0 end
    self.animProgress_ = t
    return self
end

--- 动态更新 6 维雷达数据
---@param values number[]|table<string, number>
---@return RadarChart
function RadarChart:SetValues(values)
    self.values_ = normalizeValues(values, self.maxValue_)
    return self
end

--- 动态更新 6 维标签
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
    local marginX = 52.0
    local marginY = 30.0
    local radius = math.max(24.0, math.min(l.w * 0.5 - marginX, l.h * 0.5 - marginY))

    local gridColor = p.gridColor or PALETTE.BASE.border
    local fillColor = p.fillColor or { 33, 189, 174, 88 }
    local strokeColor = p.strokeColor or PALETTE.BASE.primary
    local labelColor = p.labelColor or PALETTE.BASE.text
    local scoreColor = p.scoreColor or strokeColor
    local showScores = p.showScores ~= false

    local angles = {}
    local cosA = {}
    local sinA = {}
    for i = 1, 6 do
        local a = -math.pi * 0.5 + (i - 1) * (math.pi / 3.0)
        angles[i] = a
        cosA[i] = math.cos(a)
        sinA[i] = math.sin(a)
    end

    -- 1. 绘制同心六边形网格
    local gridNvg = nvgRGBA(gridColor[1], gridColor[2], gridColor[3], gridColor[4] or 180)
    for rIdx = 1, self.rings_ do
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
        nvgStrokeColor(nvg, gridNvg)
        nvgStrokeWidth(nvg, rIdx == self.rings_ and 2.0 or 1.0)
        nvgStroke(nvg)
    end

    -- 2. 绘制 6 条径向轴线
    nvgBeginPath(nvg)
    for i = 1, 6 do
        nvgMoveTo(nvg, cx, cy)
        nvgLineTo(nvg, cx + cosA[i] * radius, cy + sinA[i] * radius)
    end
    nvgStrokeColor(nvg, gridNvg)
    nvgStrokeWidth(nvg, 1.0)
    nvgStroke(nvg)

    -- 3. 计算数据顶点并绘制填充与硬描边（叠加 easeOutCubic 展开动画）
    local ap = self.animProgress_ or 1.0
    local eased = 1.0 - (1.0 - ap) * (1.0 - ap) * (1.0 - ap)
    local ptsX = {}
    local ptsY = {}
    for i = 1, 6 do
        local val = self.values_[i] or 0.0
        local ratio = (val / self.maxValue_) * eased
        ptsX[i] = cx + cosA[i] * radius * ratio
        ptsY[i] = cy + sinA[i] * radius * ratio
    end

    nvgBeginPath(nvg)
    for i = 1, 6 do
        if i == 1 then
            nvgMoveTo(nvg, ptsX[i], ptsY[i])
        else
            nvgLineTo(nvg, ptsX[i], ptsY[i])
        end
    end
    nvgClosePath(nvg)
    nvgFillColor(nvg, nvgRGBA(fillColor[1], fillColor[2], fillColor[3], fillColor[4] or 96))
    nvgFill(nvg)
    nvgStrokeColor(nvg, nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], strokeColor[4] or 255))
    nvgStrokeWidth(nvg, 2.0)
    nvgStroke(nvg)

    -- 4. 像素方块顶点标记（4x4 直角点）
    local dotColor = nvgRGBA(strokeColor[1], strokeColor[2], strokeColor[3], strokeColor[4] or 255)
    for i = 1, 6 do
        nvgBeginPath(nvg)
        nvgRect(nvg, ptsX[i] - 2.5, ptsY[i] - 2.5, 5.0, 5.0)
        nvgFillColor(nvg, dotColor)
        nvgFill(nvg)
    end

    -- 5. 绘制 6 个顶点标签与分值
    local fontSizePx = UI.Theme.FontSize(FONT_SIZE.BODY_SMALL)
    nvgFontFace(nvg, UI.Theme.FontFace("sans", "normal"))
    nvgFontSize(nvg, fontSizePx)

    local labelNvg = nvgRGBA(labelColor[1], labelColor[2], labelColor[3], labelColor[4] or 255)
    local scoreNvg = nvgRGBA(scoreColor[1], scoreColor[2], scoreColor[3], scoreColor[4] or 255)
    local labelRadius = radius + 14.0

    for i = 1, 6 do
        local lx = cx + cosA[i] * labelRadius
        local ly = cy + sinA[i] * labelRadius
        local name = self.labels_[i] or DEFAULT_LABELS[i]
        local scoreVal = self.values_[i] or 0.0
        local scoreStr = string.format("%d", math.floor(scoreVal + 0.5))

        local alignFlag = NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE
        if i == 1 then
            alignFlag = NVG_ALIGN_CENTER | NVG_ALIGN_BOTTOM
            ly = cy - radius - 6.0
        elseif i == 4 then
            alignFlag = NVG_ALIGN_CENTER | NVG_ALIGN_TOP
            ly = cy + radius + 6.0
        elseif i == 2 or i == 3 then
            alignFlag = NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE
            lx = cx + cosA[i] * (radius + 10.0)
        else
            alignFlag = NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE
            lx = cx + cosA[i] * (radius + 10.0)
        end

        nvgTextAlign(nvg, alignFlag)
        if showScores then
            nvgFillColor(nvg, labelNvg)
            nvgText(nvg, lx, ly, name .. " " .. scoreStr)
        else
            nvgFillColor(nvg, scoreNvg)
            nvgText(nvg, lx, ly, name)
        end
    end
end

-- ============================================================================
-- 2. ReceiptDivider (像素小票锯齿边 / 虚线分隔条)
-- ============================================================================

---@class ReceiptDividerProps : WidgetProps
---@field style? string "sawtooth" | "dashed" (default: "sawtooth")
---@field toothWidth? number 锯齿宽度（默认 12）
---@field toothHeight? number 锯齿高度（默认 6）
---@field dashWidth? number 虚线段宽（默认 8）
---@field dashGap? number 虚线间隔（默认 6）
---@field color? RGBAColor 锯齿或虚线填充色
---@field lineColor? RGBAColor 兼容别名

---@class ReceiptDivider : Widget
---@overload fun(props?: ReceiptDividerProps): ReceiptDivider
---@field props ReceiptDividerProps
local ReceiptDivider = UI.Widget:Extend("ReceiptDivider")

---@param props? ReceiptDividerProps
function ReceiptDivider:Init(props)
    local p = props or {}
    p.width = p.width or "100%"
    p.height = p.height or (p.style == "dashed" and 10 or 12)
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

    if p.style == "dashed" then
        local dashW = tonumber(p.dashWidth) or 8.0
        local dashGap = tonumber(p.dashGap) or 6.0
        local midY = math.floor(l.y + l.h * 0.5)
        local x = l.x
        local endX = l.x + l.w
        nvgFillColor(nvg, nvgColor)
        while x < endX do
            local segW = math.min(dashW, endX - x)
            nvgBeginPath(nvg)
            nvgRect(nvg, x, midY - 1.0, segW, 2.0)
            nvgFill(nvg)
            x = x + dashW + dashGap
        end
        return
    end

    -- 默认像素锯齿（三角形锯齿排列）
    local toothW = math.max(6.0, tonumber(p.toothWidth) or 12.0)
    local toothH = math.min(l.h, tonumber(p.toothHeight) or 6.0)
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

--- 便捷构造 6 维雷达图
---@param opts? RadarChartProps
---@return RadarChart
function M.CreateRadar(opts)
    return RadarChart(opts)
end

--- 便捷构造像素小票锯齿/虚线分隔条
---@param opts? ReceiptDividerProps
---@return ReceiptDivider
function M.CreateReceiptDivider(opts)
    return ReceiptDivider(opts)
end

return M
