-- ============================================================================
-- VectorIcons.lua
-- 《如果当年》自定义 NanoVG 精绘矢量图标与电影视觉装饰控件
-- 特点：
--   - 全部在 Widget:Render(nvg) 内绘制，绝不新建独立 NanoVG 上下文
--   - 28+ 商业级单色/双色矢量图标，彻底消灭全游戏 "[任务]" "[晴]" 等方括号标签
--   - 内置电影胶片暗角(FilmVignette)、氛围光场(EraAtmosphereLayer)、
--     三色股权分布条(EquityBar)、法院查封斜纹条(HazardRibbon)、
--     气泡尖尾(SpeechTail)、朱砂印鉴矢量纹(WaxSealVector)、红杠划除(ContractStrikeLine)
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")

local M = {}

---@param c RGBAColor|nil
---@param fallback? RGBAColor
---@param alphaOverride? number
---@return NVGcolor
local function toNvg(c, fallback, alphaOverride)
    local col = c or fallback or HUDTheme.COLORS.text
    local a = alphaOverride ~= nil and alphaOverride or (col[4] or 255)
    return nvgRGBA(col[1] or 255, col[2] or 255, col[3] or 255, math.floor(a))
end

-- ============================================================================
-- 1. VectorIcon (28+ 极简线性矢量图标)
-- ============================================================================

---@class VectorIconProps : WidgetProps
---@field name string 图标名
---@field size? number 图标尺寸（默认 16）
---@field color? RGBAColor 线条颜色
---@field strokeWidth? number 线宽（默认 1.6）

---@class VectorIcon : Widget
---@overload fun(props?: VectorIconProps): VectorIcon
---@field props VectorIconProps
local VectorIcon = UI.Widget:Extend("VectorIcon")

---@param props? VectorIconProps
function VectorIcon:Init(props)
    local p = props or {}
    local sz = tonumber(p.size) or 16
    p.width = p.width or sz
    p.height = p.height or sz
    p.flexShrink = p.flexShrink ~= nil and p.flexShrink or 0
    p.pointerEvents = p.pointerEvents or "none"
    UI.Widget.Init(self, p)
end

---@param name string
---@return VectorIcon
function VectorIcon:SetName(name)
    self.props.name = name
    return self
end

---@param color RGBAColor
---@return VectorIcon
function VectorIcon:SetColor(color)
    self.props.color = color
    return self
end

---@param nvg NVGContextWrapper
function VectorIcon:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 2 or l.h <= 2 then
        return
    end
    local name = tostring(self.props.name or "spark")
    local col = toNvg(self.props.color, HUDTheme.COLORS.text)
    local sw = tonumber(self.props.strokeWidth) or 1.6

    local cx = l.x + l.w * 0.5
    local cy = l.y + l.h * 0.5
    local r = math.min(l.w, l.h) * 0.38

    nvgSave(nvg)
    nvgStrokeColor(nvg, col)
    nvgFillColor(nvg, col)
    nvgStrokeWidth(nvg, sw)
    nvgLineCap(nvg, NVG_ROUND)
    nvgLineJoin(nvg, NVG_ROUND)

    if name == "sun" then
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r * 0.52)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        for i = 0, 7 do
            local a = i * math.pi * 0.25
            nvgMoveTo(nvg, cx + math.cos(a) * r * 0.78, cy + math.sin(a) * r * 0.78)
            nvgLineTo(nvg, cx + math.cos(a) * r * 1.12, cy + math.sin(a) * r * 1.12)
        end
        nvgStroke(nvg)
    elseif name == "moon" then
        nvgBeginPath(nvg)
        nvgArc(nvg, cx, cy, r * 0.88, math.pi * 0.25, math.pi * 1.62, NVG_CW)
        nvgArc(nvg, cx + r * 0.38, cy - r * 0.26, r * 0.68, math.pi * 1.38, math.pi * 0.52, NVG_CCW)
        nvgClosePath(nvg)
        nvgStroke(nvg)
    elseif name == "rain" then
        -- 云朵轮廓 + 三道细雨斜线
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.8, cy + r * 0.05)
        nvgArc(nvg, cx - r * 0.35, cy - r * 0.25, r * 0.45, math.pi * 0.8, math.pi * 1.85, NVG_CW)
        nvgArc(nvg, cx + r * 0.35, cy - r * 0.2, r * 0.42, math.pi * 1.3, math.pi * 0.15, NVG_CW)
        nvgLineTo(nvg, cx - r * 0.8, cy + r * 0.05)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        for idx = -1, 1 do
            local rx = cx + idx * r * 0.48
            nvgMoveTo(nvg, rx + 0.8, cy + r * 0.34)
            nvgLineTo(nvg, rx - 1.2, cy + r * 0.92)
        end
        nvgStroke(nvg)
    elseif name == "clock" then
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r * 0.94)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy - r * 0.54)
        nvgLineTo(nvg, cx, cy)
        nvgLineTo(nvg, cx + r * 0.44, cy + r * 0.24)
        nvgStroke(nvg)
    elseif name == "coin" then
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r * 0.92)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.34, cy - r * 0.42)
        nvgLineTo(nvg, cx, cy - r * 0.04)
        nvgLineTo(nvg, cx + r * 0.34, cy - r * 0.42)
        nvgMoveTo(nvg, cx - r * 0.36, cy + r * 0.06)
        nvgLineTo(nvg, cx + r * 0.36, cy + r * 0.06)
        nvgMoveTo(nvg, cx, cy - r * 0.04)
        nvgLineTo(nvg, cx, cy + r * 0.5)
        nvgStroke(nvg)
    elseif name == "bolt" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx + r * 0.12, cy - r * 1.0)
        nvgLineTo(nvg, cx - r * 0.62, cy + r * 0.08)
        nvgLineTo(nvg, cx + r * 0.04, cy + r * 0.08)
        nvgLineTo(nvg, cx - r * 0.14, cy + r * 1.0)
        nvgLineTo(nvg, cx + r * 0.62, cy - r * 0.1)
        nvgLineTo(nvg, cx - r * 0.04, cy - r * 0.1)
        nvgClosePath(nvg)
        nvgFill(nvg)
    elseif name == "star" or name == "sparkle" then
        -- 四角星芒（记忆回响 / 时代节点）
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy - r * 1.05)
        nvgQuadTo(nvg, cx + r * 0.18, cy - r * 0.18, cx + r * 1.05, cy)
        nvgQuadTo(nvg, cx + r * 0.18, cy + r * 0.18, cx, cy + r * 1.05)
        nvgQuadTo(nvg, cx - r * 0.18, cy + r * 0.18, cx - r * 1.05, cy)
        nvgQuadTo(nvg, cx - r * 0.18, cy - r * 0.18, cx, cy - r * 1.05)
        nvgClosePath(nvg)
        nvgFill(nvg)
    elseif name == "quest" or name == "flag" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.58, cy + r * 0.94)
        nvgLineTo(nvg, cx - r * 0.58, cy - r * 0.9)
        nvgLineTo(nvg, cx + r * 0.78, cy - r * 0.52)
        nvgLineTo(nvg, cx - r * 0.58, cy - r * 0.05)
        nvgStroke(nvg)
    elseif name == "stall" or name == "flame" then
        -- 夜市棚顶 + 暖火
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.92, cy - r * 0.25)
        nvgLineTo(nvg, cx - r * 0.66, cy - r * 0.86)
        nvgLineTo(nvg, cx + r * 0.66, cy - r * 0.86)
        nvgLineTo(nvg, cx + r * 0.92, cy - r * 0.25)
        nvgClosePath(nvg)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.66, cy - r * 0.25)
        nvgLineTo(nvg, cx - r * 0.66, cy + r * 0.86)
        nvgLineTo(nvg, cx + r * 0.66, cy + r * 0.86)
        nvgLineTo(nvg, cx + r * 0.66, cy - r * 0.25)
        nvgMoveTo(nvg, cx - r * 0.2, cy + r * 0.86)
        nvgLineTo(nvg, cx - r * 0.2, cy + r * 0.26)
        nvgLineTo(nvg, cx + r * 0.2, cy + r * 0.26)
        nvgLineTo(nvg, cx + r * 0.2, cy + r * 0.86)
        nvgStroke(nvg)
    elseif name == "company" then
        -- 公文包 / 孵化楼
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cx - r * 0.92, cy - r * 0.42, r * 1.84, r * 1.32, 2.2)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.36, cy - r * 0.42)
        nvgLineTo(nvg, cx - r * 0.36, cy - r * 0.82)
        nvgLineTo(nvg, cx + r * 0.36, cy - r * 0.82)
        nvgLineTo(nvg, cx + r * 0.36, cy - r * 0.42)
        nvgMoveTo(nvg, cx - r * 0.92, cy + r * 0.14)
        nvgLineTo(nvg, cx + r * 0.92, cy + r * 0.14)
        nvgStroke(nvg)
    elseif name == "life" or name == "bookmark" then
        -- 人生手账书册
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cx - r * 0.78, cy - r * 0.92, r * 1.56, r * 1.84, 2.0)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.34, cy - r * 0.92)
        nvgLineTo(nvg, cx - r * 0.34, cy + r * 0.92)
        nvgMoveTo(nvg, cx - r * 0.02, cy - r * 0.34)
        nvgLineTo(nvg, cx + r * 0.48, cy - r * 0.34)
        nvgMoveTo(nvg, cx - r * 0.02, cy + r * 0.14)
        nvgLineTo(nvg, cx + r * 0.48, cy + r * 0.14)
        nvgStroke(nvg)
    elseif name == "phone" or name == "mail" then
        -- 时代手机 / 消息气泡
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cx - r * 0.62, cy - r * 0.96, r * 1.24, r * 1.92, 2.6)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy + r * 0.56, r * 0.12)
        nvgFill(nvg)
    elseif name == "travel" then
        -- 定位标 / 街区通勤
        nvgBeginPath(nvg)
        nvgArc(nvg, cx, cy - r * 0.18, r * 0.64, math.pi * 0.92, math.pi * 2.08, NVG_CW)
        nvgLineTo(nvg, cx, cy + r * 0.96)
        nvgClosePath(nvg)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy - r * 0.18, r * 0.22)
        nvgFill(nvg)
    elseif name == "settings" then
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r * 0.44)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        for i = 0, 5 do
            local a = i * math.pi / 3.0
            nvgMoveTo(nvg, cx + math.cos(a) * r * 0.68, cy + math.sin(a) * r * 0.68)
            nvgLineTo(nvg, cx + math.cos(a) * r * 1.02, cy + math.sin(a) * r * 1.02)
        end
        nvgStroke(nvg)
    elseif name == "save" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.84, cy - r * 0.84)
        nvgLineTo(nvg, cx + r * 0.48, cy - r * 0.84)
        nvgLineTo(nvg, cx + r * 0.84, cy - r * 0.48)
        nvgLineTo(nvg, cx + r * 0.84, cy + r * 0.84)
        nvgLineTo(nvg, cx - r * 0.84, cy + r * 0.84)
        nvgClosePath(nvg)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgRect(nvg, cx - r * 0.42, cy - r * 0.84, r * 0.72, r * 0.5)
        nvgRect(nvg, cx - r * 0.48, cy + r * 0.14, r * 0.96, r * 0.7)
        nvgStroke(nvg)
    elseif name == "camera" then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cx - r * 0.94, cy - r * 0.56, r * 1.88, r * 1.32, 2.4)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy + r * 0.1, r * 0.38)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.36, cy - r * 0.56)
        nvgLineTo(nvg, cx - r * 0.2, cy - r * 0.86)
        nvgLineTo(nvg, cx + r * 0.2, cy - r * 0.86)
        nvgLineTo(nvg, cx + r * 0.36, cy - r * 0.56)
        nvgStroke(nvg)
    elseif name == "close" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.65, cy - r * 0.65)
        nvgLineTo(nvg, cx + r * 0.65, cy + r * 0.65)
        nvgMoveTo(nvg, cx + r * 0.65, cy - r * 0.65)
        nvgLineTo(nvg, cx - r * 0.65, cy + r * 0.65)
        nvgStroke(nvg)
    elseif name == "check" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.74, cy + r * 0.04)
        nvgLineTo(nvg, cx - r * 0.16, cy + r * 0.62)
        nvgLineTo(nvg, cx + r * 0.82, cy - r * 0.56)
        nvgStroke(nvg)
    elseif name == "lock" then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cx - r * 0.72, cy - r * 0.1, r * 1.44, r * 1.0, 2.0)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgArc(nvg, cx, cy - r * 0.22, r * 0.44, math.pi, math.pi * 2.0, NVG_CW)
        nvgStroke(nvg)
    elseif name == "heart" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy + r * 0.84)
        nvgBezierTo(nvg, cx - r * 1.15, cy + r * 0.1, cx - r * 0.92, cy - r * 0.95, cx, cy - r * 0.28)
        nvgBezierTo(nvg, cx + r * 0.92, cy - r * 0.95, cx + r * 1.15, cy + r * 0.1, cx, cy + r * 0.84)
        nvgClosePath(nvg)
        nvgStroke(nvg)
    elseif name == "shield" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy - r * 0.96)
        nvgLineTo(nvg, cx + r * 0.82, cy - r * 0.56)
        nvgLineTo(nvg, cx + r * 0.72, cy + r * 0.24)
        nvgQuadTo(nvg, cx + r * 0.4, cy + r * 0.78, cx, cy + r * 1.0)
        nvgQuadTo(nvg, cx - r * 0.4, cy + r * 0.78, cx - r * 0.72, cy + r * 0.24)
        nvgLineTo(nvg, cx - r * 0.82, cy - r * 0.56)
        nvgClosePath(nvg)
        nvgStroke(nvg)
    elseif name == "news" then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cx - r * 0.9, cy - r * 0.78, r * 1.8, r * 1.56, 2.0)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgRect(nvg, cx - r * 0.56, cy - r * 0.44, r * 0.52, r * 0.52)
        nvgMoveTo(nvg, cx + r * 0.16, cy - r * 0.34)
        nvgLineTo(nvg, cx + r * 0.58, cy - r * 0.34)
        nvgMoveTo(nvg, cx + r * 0.16, cy + r * 0.04)
        nvgLineTo(nvg, cx + r * 0.58, cy + r * 0.04)
        nvgMoveTo(nvg, cx - r * 0.56, cy + r * 0.42)
        nvgLineTo(nvg, cx + r * 0.58, cy + r * 0.42)
        nvgStroke(nvg)
    elseif name == "warning" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy - r * 0.94)
        nvgLineTo(nvg, cx + r * 0.92, cy + r * 0.82)
        nvgLineTo(nvg, cx - r * 0.92, cy + r * 0.82)
        nvgClosePath(nvg)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy - r * 0.28)
        nvgLineTo(nvg, cx, cy + r * 0.24)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy + r * 0.54, 1.1)
        nvgFill(nvg)
    elseif name == "pen" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.76, cy + r * 0.76)
        nvgLineTo(nvg, cx - r * 0.46, cy + r * 0.08)
        nvgLineTo(nvg, cx + r * 0.46, cy - r * 0.84)
        nvgLineTo(nvg, cx + r * 0.84, cy - r * 0.46)
        nvgLineTo(nvg, cx - r * 0.08, cy + r * 0.46)
        nvgClosePath(nvg)
        nvgStroke(nvg)
    elseif name == "stamp" then
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r * 0.94)
        nvgStroke(nvg)
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r * 0.64)
        nvgStroke(nvg)
    elseif name == "arrow_left" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx + r * 0.36, cy - r * 0.72)
        nvgLineTo(nvg, cx - r * 0.42, cy)
        nvgLineTo(nvg, cx + r * 0.36, cy + r * 0.72)
        nvgStroke(nvg)
    elseif name == "arrow_right" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.36, cy - r * 0.72)
        nvgLineTo(nvg, cx + r * 0.42, cy)
        nvgLineTo(nvg, cx - r * 0.36, cy + r * 0.72)
        nvgStroke(nvg)
    elseif name == "chevron_down" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.66, cy - r * 0.24)
        nvgLineTo(nvg, cx, cy + r * 0.42)
        nvgLineTo(nvg, cx + r * 0.66, cy - r * 0.24)
        nvgStroke(nvg)
    elseif name == "chevron_up" then
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx - r * 0.66, cy + r * 0.24)
        nvgLineTo(nvg, cx, cy - r * 0.42)
        nvgLineTo(nvg, cx + r * 0.66, cy + r * 0.24)
        nvgStroke(nvg)
    else
        -- 默认优雅菱形点
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, cx, cy - r * 0.75)
        nvgLineTo(nvg, cx + r * 0.75, cy)
        nvgLineTo(nvg, cx, cy + r * 0.75)
        nvgLineTo(nvg, cx - r * 0.75, cy)
        nvgClosePath(nvg)
        nvgFill(nvg)
    end

    nvgRestore(nvg)
end

-- ============================================================================
-- 2. FilmVignette (电影胶片暗角 + 柔和边光，绝不阻挡 3D 广场主体)
-- ============================================================================

---@class FilmVignette : Widget
---@overload fun(props?: table): FilmVignette
local FilmVignette = UI.Widget:Extend("FilmVignette")

function FilmVignette:Init(props)
    local p = props or {}
    p.position = p.position or "absolute"
    p.left = p.left or 0
    p.top = p.top or 0
    p.width = p.width or "100%"
    p.height = p.height or "100%"
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function FilmVignette:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 10 or l.h <= 10 then
        return
    end
    local edgeAlpha = math.floor(tonumber(self.props.edgeAlpha) or 148)
    local topBar = tonumber(self.props.topBand) or 84
    local botBar = tonumber(self.props.bottomBand) or 96
    local edgeCol = self.props.edgeColor or { 12, 10, 9 }

    -- 可选年代调色轻柔边光（统一 2D/3D 色温）
    if type(self.props.tintColor) == "table" then
        local tc = self.props.tintColor
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x, l.y, l.w, l.h)
        nvgFillColor(nvg, nvgRGBA(tc[1] or 242, tc[2] or 169, tc[3] or 73, math.floor(tc[4] or 18)))
        nvgFill(nvg)
    end

    -- 顶部柔和压暗（衬托左上大片片名或电影黑边）
    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y, l.w, topBar)
    nvgFillPaint(nvg, nvgLinearGradient(nvg, l.x, l.y, l.x, l.y + topBar,
        nvgRGBA(edgeCol[1] or 12, edgeCol[2] or 10, edgeCol[3] or 9, edgeAlpha),
        nvgRGBA(edgeCol[1] or 12, edgeCol[2] or 10, edgeCol[3] or 9, 0)))
    nvgFill(nvg)

    -- 底部柔和压暗（衬托左下极简指引或宽银幕字幕带）
    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y + l.h - botBar, l.w, botBar)
    nvgFillPaint(nvg, nvgLinearGradient(nvg, l.x, l.y + l.h, l.x, l.y + l.h - botBar,
        nvgRGBA(edgeCol[1] or 12, edgeCol[2] or 10, edgeCol[3] or 9, edgeAlpha),
        nvgRGBA(edgeCol[1] or 12, edgeCol[2] or 10, edgeCol[3] or 9, 0)))
    nvgFill(nvg)

    -- 可选左侧暖金景框线（默认关闭，交由主标题卡片自带左竖线呈现更利落）
    if self.props.showLeftBar == true then
        local accent = self.props.accentColor or HUDTheme.COLORS.warmOrange
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x + 24, l.y + 22, 3, 46)
        nvgFillColor(nvg, toNvg(accent, HUDTheme.COLORS.warmOrange, 210))
        nvgFill(nvg)
    end
end

-- ============================================================================
-- 3. EraAtmosphereLayer (剧情剧场 NanoVG 氛围底光 + 细雨斜线 / 暖尘光斑)
-- ============================================================================

---@class EraAtmosphereLayer : Widget
---@overload fun(props?: table): EraAtmosphereLayer
local EraAtmosphereLayer = UI.Widget:Extend("EraAtmosphereLayer")

function EraAtmosphereLayer:Init(props)
    local p = props or {}
    p.position = p.position or "absolute"
    p.left = p.left or 0
    p.top = p.top or 0
    p.width = p.width or "100%"
    p.height = p.height or "100%"
    p.pointerEvents = "none"
    self.phase_ = 0.0
    UI.Widget.Init(self, p)
end

function EraAtmosphereLayer:Step(dt)
    self.phase_ = self.phase_ + (tonumber(dt) or 0.0)
end

function EraAtmosphereLayer:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 20 or l.h <= 20 then
        return
    end
    local atm = tostring(self.props.atmosphere or "warm_dusk")
    local glowCol = { 242, 169, 73 }
    local secCol = { 204, 88, 64 }
    local rainMode = false

    if atm == "rain_night" then
        glowCol = { 78, 164, 216 }
        secCol = { 242, 169, 73 }
        rainMode = true
    elseif atm == "neon_rush" then
        glowCol = { 236, 98, 114 }
        secCol = { 73, 184, 232 }
    elseif atm == "cold_office" then
        glowCol = { 96, 146, 198 }
        secCol = { 62, 92, 128 }
    elseif atm == "future_dawn" then
        glowCol = { 245, 201, 123 }
        secCol = { 174, 142, 238 }
    end

    -- 左/右舞台底侧柔和氛围径向光
    local rBig = math.max(l.w, l.h) * 0.46
    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y, l.w, l.h)
    nvgFillPaint(nvg, nvgRadialGradient(nvg, l.x + l.w * 0.24, l.y + l.h * 0.56, 18, rBig,
        nvgRGBA(glowCol[1], glowCol[2], glowCol[3], 54), nvgRGBA(glowCol[1], glowCol[2], glowCol[3], 0)))
    nvgFill(nvg)

    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y, l.w, l.h)
    nvgFillPaint(nvg, nvgRadialGradient(nvg, l.x + l.w * 0.78, l.y + l.h * 0.48, 18, rBig * 0.9,
        nvgRGBA(secCol[1], secCol[2], secCol[3], 42), nvgRGBA(secCol[1], secCol[2], secCol[3], 0)))
    nvgFill(nvg)

    -- 细雨氛围微斜线（rain_night 专属诗意层）
    if rainMode then
        nvgSave(nvg)
        nvgStrokeColor(nvg, nvgRGBA(186, 224, 250, 34))
        nvgStrokeWidth(nvg, 1.0)
        nvgBeginPath(nvg)
        local t = self.phase_ * 260.0
        for i = 1, 18 do
            local sx = l.x + ((i * 89 + math.floor(t * 0.25)) % math.max(100, math.floor(l.w)))
            local sy = l.y + ((i * 137 + math.floor(t)) % math.max(100, math.floor(l.h)))
            nvgMoveTo(nvg, sx, sy)
            nvgLineTo(nvg, sx - 8, sy + 24)
        end
        nvgStroke(nvg)
        nvgRestore(nvg)
    end
end

-- ============================================================================
-- 4. EquityBar (创业驾驶舱 NanoVG 三色股权比例条：我方金 / 周子杰蓝 / 资方紫)
-- ============================================================================

---@class EquityBar : Widget
---@overload fun(props?: table): EquityBar
local EquityBar = UI.Widget:Extend("EquityBar")

function EquityBar:Init(props)
    local p = props or {}
    p.width = p.width or "100%"
    p.height = p.height or 14
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function EquityBar:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 10 or l.h <= 4 then
        return
    end
    local pEq = math.max(0.0, tonumber(self.props.player) or 65.0)
    local cEq = math.max(0.0, tonumber(self.props.partner) or 35.0)
    local iEq = math.max(0.0, tonumber(self.props.investor) or 0.0)
    local sum = math.max(1.0, pEq + cEq + iEq)

    local w1 = l.w * (pEq / sum)
    local w2 = l.w * (cEq / sum)
    local w3 = math.max(0.0, l.w - w1 - w2)
    local rad = math.min(l.h * 0.5, 6.0)

    nvgSave(nvg)
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, l.x, l.y, l.w, l.h, rad)
    nvgFillColor(nvg, nvgRGBA(255, 255, 255, 20))
    nvgFill(nvg)

    nvgIntersectScissor(nvg, l.x, l.y, l.w, l.h)
    if w1 > 0.5 then
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x, l.y, w1, l.h)
        nvgFillColor(nvg, toNvg(HUDTheme.COLORS.warmOrange))
        nvgFill(nvg)
    end
    if w2 > 0.5 then
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x + w1 + 1.5, l.y, math.max(0, w2 - 1.5), l.h)
        nvgFillColor(nvg, toNvg(HUDTheme.COLORS.techBlue))
        nvgFill(nvg)
    end
    if w3 > 0.5 then
        nvgBeginPath(nvg)
        nvgRect(nvg, l.x + w1 + w2 + 1.5, l.y, math.max(0, w3 - 1.5), l.h)
        nvgFillColor(nvg, toNvg(HUDTheme.COLORS.eraPurple))
        nvgFill(nvg)
    end
    nvgRestore(nvg)

    -- 外框柔线
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, l.x + 0.5, l.y + 0.5, l.w - 1, l.h - 1, rad)
    nvgStrokeColor(nvg, nvgRGBA(255, 240, 220, 68))
    nvgStrokeWidth(nvg, 1.0)
    nvgStroke(nvg)
end

-- ============================================================================
-- 5. HazardRibbon (红白法院查封斜纹 / 红警警戒斜纹条)
-- ============================================================================

---@class HazardRibbon : Widget
---@overload fun(props?: table): HazardRibbon
local HazardRibbon = UI.Widget:Extend("HazardRibbon")

function HazardRibbon:Init(props)
    local p = props or {}
    p.width = p.width or "100%"
    p.height = p.height or 10
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function HazardRibbon:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 8 or l.h <= 2 then
        return
    end
    local primary = self.props.primaryColor or HUDTheme.COLORS.stampRed
    local secondary = self.props.secondaryColor or { 246, 238, 224, 245 }
    local stripeW = tonumber(self.props.stripeWidth) or 14

    nvgSave(nvg)
    nvgIntersectScissor(nvg, l.x, l.y, l.w, l.h)
    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y, l.w, l.h)
    nvgFillColor(nvg, toNvg(secondary))
    nvgFill(nvg)

    nvgFillColor(nvg, toNvg(primary))
    local x = l.x - l.h
    local endX = l.x + l.w + l.h
    while x < endX do
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, x, l.y + l.h)
        nvgLineTo(nvg, x + l.h, l.y)
        nvgLineTo(nvg, x + l.h + stripeW, l.y)
        nvgLineTo(nvg, x + stripeW, l.y + l.h)
        nvgClosePath(nvg)
        nvgFill(nvg)
        x = x + stripeW * 2.0
    end
    nvgRestore(nvg)
end

-- ============================================================================
-- 6. SpeechTail (3D 气泡底部小三角指针)
-- ============================================================================

---@class SpeechTail : Widget
---@overload fun(props?: table): SpeechTail
local SpeechTail = UI.Widget:Extend("SpeechTail")

function SpeechTail:Init(props)
    local p = props or {}
    p.width = p.width or 12
    p.height = p.height or 6
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function SpeechTail:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 2 or l.h <= 1 then
        return
    end
    local fill = toNvg(self.props.fillColor --[[@as RGBAColor|nil]], HUDTheme.COLORS.glassBgStrong)
    local stroke = toNvg(self.props.borderColor --[[@as RGBAColor|nil]], HUDTheme.COLORS.glassBorderStrong)
    local cx = l.x + l.w * 0.5

    nvgBeginPath(nvg)
    nvgMoveTo(nvg, l.x + 1, l.y)
    nvgLineTo(nvg, l.x + l.w - 1, l.y)
    nvgLineTo(nvg, cx, l.y + l.h)
    nvgClosePath(nvg)
    nvgFillColor(nvg, fill)
    nvgFill(nvg)

    nvgBeginPath(nvg)
    nvgMoveTo(nvg, l.x + 1, l.y)
    nvgLineTo(nvg, cx, l.y + l.h)
    nvgLineTo(nvg, l.x + l.w - 1, l.y)
    nvgStrokeColor(nvg, stroke)
    nvgStrokeWidth(nvg, 1.0)
    nvgStroke(nvg)
end

-- ============================================================================
-- 7. WaxSealVector (朱砂双圈复古印鉴矢量件，图未就绪时自动兜底或作纸面印章)
-- ============================================================================

---@class WaxSealVector : Widget
---@overload fun(props?: table): WaxSealVector
local WaxSealVector = UI.Widget:Extend("WaxSealVector")

function WaxSealVector:Init(props)
    local p = props or {}
    local sz = tonumber(p.size) or 56
    p.width = p.width or sz
    p.height = p.height or sz
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function WaxSealVector:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 12 or l.h <= 12 then
        return
    end
    local cx = l.x + l.w * 0.5
    local cy = l.y + l.h * 0.5
    local r = math.min(l.w, l.h) * 0.46
    local col = self.props.color or HUDTheme.COLORS.stampRed
    local text = tostring(self.props.text or "当年")

    nvgSave(nvg)
    -- 外淡墨晕
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, cy, r)
    nvgFillColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 28))
    nvgFill(nvg)
    -- 外圈双实线
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, cy, r)
    nvgStrokeColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 232))
    nvgStrokeWidth(nvg, 2.2)
    nvgStroke(nvg)
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, cy, r * 0.82)
    nvgStrokeColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 168))
    nvgStrokeWidth(nvg, 1.0)
    nvgStroke(nvg)
    -- 中央印文
    nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
    nvgFontSize(nvg, math.max(9.0, r * 0.48))
    nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 236))
    nvgText(nvg, cx, cy, text)
    nvgRestore(nvg)
end

-- ============================================================================
-- 8. ContractStrikeLine (合同霸王条款划除后的朱砂手绘双斜红杠，支持 0..1 动画拉线)
-- ============================================================================

---@class ContractStrikeLineProps : WidgetProps
---@field color? RGBAColor
---@field progress? number 0..1 拉线动画进度（默认 1.0）

---@class ContractStrikeLine : Widget
---@overload fun(props?: ContractStrikeLineProps): ContractStrikeLine
---@field props ContractStrikeLineProps
local ContractStrikeLine = UI.Widget:Extend("ContractStrikeLine")

function ContractStrikeLine:Init(props)
    local p = props or {}
    p.position = "absolute"
    p.left = 0
    p.top = 0
    p.width = "100%"
    p.height = "100%"
    p.pointerEvents = "none"
    if p.progress == nil then
        p.progress = 1.0
    end
    UI.Widget.Init(self, p)
end

function ContractStrikeLine:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 10 or l.h <= 6 then
        return
    end
    local prog = math.max(0.0, math.min(1.0, tonumber(self.props.progress) or 1.0))
    if prog <= 0.01 then
        return
    end
    local col = toNvg(self.props.color, HUDTheme.COLORS.stampRed, 228)
    nvgSave(nvg)
    nvgStrokeColor(nvg, col)
    nvgLineCap(nvg, NVG_ROUND)

    -- 第一道主红杠（0.0 -> 0.65）
    local p1 = math.min(1.0, prog / 0.65)
    local x1a, y1a = l.x + 12.0, l.y + l.h * 0.56
    local x1b, y1b = l.x + l.w - 14.0, l.y + l.h * 0.38
    local curX1 = x1a + (x1b - x1a) * p1
    local curY1 = y1a + (y1b - y1a) * p1
    nvgStrokeWidth(nvg, 2.8)
    nvgBeginPath(nvg)
    nvgMoveTo(nvg, x1a, y1a)
    nvgLineTo(nvg, curX1, curY1)
    nvgStroke(nvg)

    -- 第二道回锋双红杠（0.35 -> 1.0）
    if prog > 0.35 then
        local p2 = math.min(1.0, (prog - 0.35) / 0.65)
        local x2a, y2a = l.x + 16.0, l.y + l.h * 0.70
        local x2b, y2b = l.x + l.w - 18.0, l.y + l.h * 0.52
        local curX2 = x2a + (x2b - x2a) * p2
        local curY2 = y2a + (y2b - y2a) * p2
        nvgStrokeWidth(nvg, 2.2)
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, x2a, y2a)
        nvgLineTo(nvg, curX2, curY2)
        nvgStroke(nvg)

        -- 落笔朱砂微飞墨点
        if p2 > 0.85 then
            nvgFillColor(nvg, toNvg(self.props.color, HUDTheme.COLORS.stampRed, 180))
            nvgBeginPath(nvg)
            nvgCircle(nvg, curX2 + 4.0, curY2 - 2.0, 1.8)
            nvgCircle(nvg, curX1 + 3.0, curY1 + 3.0, 1.4)
            nvgFill(nvg)
        end
    end
    nvgRestore(nvg)
end

-- ============================================================================
-- 9. GriddleArcGauge (3D 铁板上方 120° 弧形火候环 + 黄金暴击扇面 + 连击/Fever 光效)
-- ============================================================================

---@class GriddleArcGaugeProps : WidgetProps
---@field progress? number 0..1 当前火候进度
---@field heatZoneMin? number 0..1 黄金暴击起角比例
---@field heatZoneMax? number 0..1 黄金暴击终角比例
---@field stage? string "topping"|"sauce"|"flip"|"idle"
---@field combo? integer 当前连击数
---@field feverTimer? number 烟火 Fever 剩余秒数
---@field feverMax? number 烟火 Fever 总秒数
---@field pulsePhase? number 外部驱动脉冲相位

---@class GriddleArcGauge : Widget
---@overload fun(props?: GriddleArcGaugeProps): GriddleArcGauge
---@field props GriddleArcGaugeProps
local GriddleArcGauge = UI.Widget:Extend("GriddleArcGauge")

---@param props? GriddleArcGaugeProps
function GriddleArcGauge:Init(props)
    local p = props or {}
    p.width = p.width or 178
    p.height = p.height or 106
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

---@param stage string|nil
---@param inHeat boolean
---@param isFever boolean
---@return string
local function resolveGriddleStageText(stage, inHeat, isFever)
    if isFever then
        return inHeat and "烟火暴击!" or "烟火 FEVER"
    end
    if stage == "topping" then
        return "加料 · 蛋肠"
    elseif stage == "sauce" then
        return "刷酱 · 提香"
    elseif stage == "flip" then
        return inHeat and "黄金翻面!" or "铁板升温中"
    end
    return inHeat and "火候正好!" or "滋滋烤制中"
end

---@param nvg NVGContextWrapper
function GriddleArcGauge:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 24 or l.h <= 24 then
        return
    end

    local p = self.props
    local prog = math.max(0.0, math.min(1.0, tonumber(p.progress) or 0.0))
    local zMin = math.max(0.0, math.min(1.0, tonumber(p.heatZoneMin) or 0.62))
    local zMax = math.max(zMin, math.min(1.0, tonumber(p.heatZoneMax) or 0.96))
    local stage = tostring(p.stage or "flip")
    local combo = math.max(0, math.floor(tonumber(p.combo) or 0))
    local feverTimer = math.max(0.0, tonumber(p.feverTimer) or 0.0)
    local feverMax = math.max(0.1, tonumber(p.feverMax) or 15.0)
    local isFever = feverTimer > 0.05
    local inHeat = (prog >= zMin and prog <= zMax)
    local phase = tonumber(p.pulsePhase) or 0.0
    local pulse = 0.5 + 0.5 * math.sin(phase * 8.0)

    -- 120° 向上弓形弧（-150° 到 -30°）
    local startAng = -math.pi * (5.0 / 6.0)
    local sweepAng = math.pi * (2.0 / 3.0)
    local endAng = startAng + sweepAng

    local cx = l.x + l.w * 0.5
    local radius = math.min(l.w * 0.43, l.h * 0.72)
    local cy = l.y + radius + 16.0

    nvgSave(nvg)
    nvgLineCap(nvg, NVG_ROUND)

    -- 1. Fever / 黄金暴击光晕气场
    if isFever or inHeat then
        local auraR = radius + 16.0
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy - radius * 0.45, auraR * 0.78)
        local gCol = isFever and { 255, 118, 52 } or { 255, 206, 78 }
        local gAlpha = math.floor((isFever and 88 or 64) + 36 * pulse)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, cx, cy - radius * 0.45, 6.0, auraR * 0.78,
            nvgRGBA(gCol[1], gCol[2], gCol[3], gAlpha), nvgRGBA(gCol[1], gCol[2], gCol[3], 0)))
        nvgFill(nvg)
    end

    -- 2. 暗房弧形底槽（外暖金细描边 + 深炭底轨）
    nvgBeginPath(nvg)
    nvgArc(nvg, cx, cy, radius, startAng, endAng, NVG_CW)
    nvgStrokeColor(nvg, nvgRGBA(248, 224, 186, 62))
    nvgStrokeWidth(nvg, 15.0)
    nvgStroke(nvg)

    nvgBeginPath(nvg)
    nvgArc(nvg, cx, cy, radius, startAng, endAng, NVG_CW)
    nvgStrokeColor(nvg, nvgRGBA(18, 14, 12, 228))
    nvgStrokeWidth(nvg, 12.2)
    nvgStroke(nvg)

    -- 3. 黄金暴击靶区扇弧
    if zMax > zMin + 0.01 then
        local hzStart = startAng + sweepAng * zMin
        local hzEnd = startAng + sweepAng * zMax
        nvgBeginPath(nvg)
        nvgArc(nvg, cx, cy, radius, hzStart, hzEnd, NVG_CW)
        local hzAlpha = inHeat and math.floor(215 + 40 * pulse) or 156
        nvgStrokeColor(nvg, isFever and nvgRGBA(255, 138, 62, hzAlpha) or nvgRGBA(255, 212, 82, hzAlpha))
        nvgStrokeWidth(nvg, inHeat and 12.0 or 9.6)
        nvgStroke(nvg)
    end

    -- 4. 实时火候进度弧（冷青 -> 暖橙 -> 炽金）
    if prog > 0.005 then
        local progEnd = startAng + sweepAng * prog
        local fillCol
        if isFever then
            fillCol = nvgRGBA(255, 96, 64, 255)
        elseif inHeat then
            fillCol = nvgRGBA(255, 232, 126, 255)
        elseif stage == "topping" then
            fillCol = nvgRGBA(73, 184, 232, 245)
        elseif stage == "sauce" then
            fillCol = nvgRGBA(242, 146, 68, 248)
        else
            fillCol = nvgRGBA(242, 169, 73, 248)
        end
        nvgBeginPath(nvg)
        nvgArc(nvg, cx, cy, radius, startAng, progEnd, NVG_CW)
        nvgStrokeColor(nvg, fillCol)
        nvgStrokeWidth(nvg, 7.2)
        nvgStroke(nvg)

        -- 末端发光火候指针圆珠
        local tipX = cx + math.cos(progEnd) * radius
        local tipY = cy + math.sin(progEnd) * radius
        nvgBeginPath(nvg)
        nvgCircle(nvg, tipX, tipY, inHeat and 6.2 or 4.8)
        nvgFillColor(nvg, inHeat and nvgRGBA(255, 250, 214, 255) or nvgRGBA(255, 218, 142, 250))
        nvgFill(nvg)
        nvgStrokeColor(nvg, nvgRGBA(26, 18, 12, 230))
        nvgStrokeWidth(nvg, 1.5)
        nvgStroke(nvg)
    end

    -- 5. Fever 内圈燃能倒计时细弧
    if isFever then
        local fRatio = math.max(0.0, math.min(1.0, feverTimer / feverMax))
        nvgBeginPath(nvg)
        nvgArc(nvg, cx, cy, radius - 11.5, startAng, startAng + sweepAng * fRatio, NVG_CW)
        nvgStrokeColor(nvg, nvgRGBA(255, 198, 92, 235))
        nvgStrokeWidth(nvg, 3.0)
        nvgStroke(nvg)
    end

    -- 6. 弧心阶段提示 + 连击徽标
    local labelY = cy - radius * 0.42
    local stageTxt = resolveGriddleStageText(stage, inHeat, isFever)
    local pillW = 104.0
    local pillH = 22.0
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, cx - pillW * 0.5, labelY - pillH * 0.5, pillW, pillH, 11.0)
    nvgFillColor(nvg, isFever and nvgRGBA(92, 28, 18, 238) or nvgRGBA(20, 16, 14, 232))
    nvgFill(nvg)
    nvgStrokeColor(nvg, isFever and nvgRGBA(255, 142, 68, 235) or (inHeat and nvgRGBA(255, 224, 112, 240) or nvgRGBA(232, 204, 168, 118)))
    nvgStrokeWidth(nvg, (inHeat or isFever) and 1.6 or 1.0)
    nvgStroke(nvg)

    nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
    nvgFontSize(nvg, UI.Theme.FontSize(HUDTheme.FONT_SIZE.CAPTION))
    nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(nvg, isFever and nvgRGBA(255, 224, 132, 255) or (inHeat and nvgRGBA(255, 234, 146, 255) or nvgRGBA(248, 243, 235, 248)))
    nvgText(nvg, cx, labelY + 0.5, stageTxt)

    if combo >= 1 or isFever then
        local subStr = isFever
            and string.format("连击 x%d · %.0fs", math.max(1, combo), math.ceil(feverTimer))
            or string.format("连击 x%d", combo)
        local subY = labelY + 19.0
        nvgFontSize(nvg, UI.Theme.FontSize(HUDTheme.FONT_SIZE.TINY))
        nvgFillColor(nvg, isFever and nvgRGBA(255, 178, 92, 255) or nvgRGBA(245, 201, 114, 245))
        nvgText(nvg, cx, subY, subStr)
    end

    nvgRestore(nvg)
end

-- ============================================================================
-- 10. ThermalBarcode (热敏超市人生小票底部 NanoVG 仿真条形码)
-- ============================================================================

---@class ThermalBarcodeProps : WidgetProps
---@field code? string 条码编码文本（决定条纹序列）
---@field color? RGBAColor 条码墨色

---@class ThermalBarcode : Widget
---@overload fun(props?: ThermalBarcodeProps): ThermalBarcode
---@field props ThermalBarcodeProps
local ThermalBarcode = UI.Widget:Extend("ThermalBarcode")

---@param props? ThermalBarcodeProps
function ThermalBarcode:Init(props)
    local p = props or {}
    p.width = p.width or "100%"
    p.height = p.height or 50
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

---@param nvg NVGContextWrapper
function ThermalBarcode:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 40 or l.h <= 24 then
        return
    end
    local code = tostring(self.props.code or "2015-2035-IFBT")
    local ink = toNvg(self.props.color, HUDTheme.COLORS.receiptText, 232)
    local barAreaW = math.min(l.w - 24.0, 268.0)
    local startX = l.x + (l.w - barAreaW) * 0.5
    -- 严格分离条纹区与底部编号区（底部预留 18px 独立空白行，彻底杜绝条纹与 RGDN 编号叠字！）
    local textBandH = 18.0
    local barY = l.y + 1.0
    local barH = math.max(12.0, l.h - textBandH - 4.0)

    local seed = 131
    for idx = 1, #code do
        seed = (seed * 31 + (string.byte(code, idx) or 0)) % 9973
    end

    nvgSave(nvg)
    nvgFillColor(nvg, ink)
    local x = startX
    local endX = startX + barAreaW
    local stepIdx = 0
    while x < endX - 2.0 do
        stepIdx = stepIdx + 1
        local h = (seed + stepIdx * 17 + (stepIdx % 5) * 13) % 11
        local bw = (h < 3) and 3.0 or ((h < 7) and 1.8 or 1.1)
        local gap = (h % 3 == 0) and 2.4 or 1.5
        if x + bw <= endX then
            local tall = (stepIdx <= 2 or x + bw >= endX - 6.0) and (barH + 2.5) or barH
            nvgBeginPath(nvg)
            nvgRect(nvg, x, barY, bw, tall)
            nvgFill(nvg)
        end
        x = x + bw + gap
    end

    nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
    nvgFontSize(nvg, UI.Theme.FontSize(HUDTheme.FONT_SIZE.TINY))
    nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_BOTTOM)
    nvgFillColor(nvg, toNvg(self.props.color, HUDTheme.COLORS.receiptSub, 224))
    nvgText(nvg, l.x + l.w * 0.5, l.y + l.h - 1.0, code)
    nvgRestore(nvg)
end

-- ============================================================================
-- 11. ToxicStamp (热敏人生小票倾斜砸印朱砂毒舌大红章)
-- ============================================================================

---@class ToxicStampProps : WidgetProps
---@field title? string 印章主称号（如 "赛博周扒皮"）
---@field ratioText? string 副行全服占比（如 "全服仅 6% 走出"）
---@field color? RGBAColor 印泥色

---@class ToxicStamp : Widget
---@overload fun(props?: ToxicStampProps): ToxicStamp
---@field props ToxicStampProps
local ToxicStamp = UI.Widget:Extend("ToxicStamp")

---@param props? ToxicStampProps
function ToxicStamp:Init(props)
    local p = props or {}
    p.width = p.width or 212
    p.height = p.height or 68
    p.rotate = p.rotate or -8
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

---@param nvg NVGContextWrapper
function ToxicStamp:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 40 or l.h <= 24 then
        return
    end
    local col = self.props.color or HUDTheme.COLORS.stampRed
    local title = HUDTheme.CleanTagText(self.props.title or "人间烟火客")
    local ratio = HUDTheme.SafeText(self.props.ratioText or "平行人生认证")

    nvgSave(nvg)
    -- 外双红框
    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, l.x + 1.5, l.y + 1.5, l.w - 3.0, l.h - 3.0, 8.0)
    nvgFillColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 20))
    nvgFill(nvg)
    nvgStrokeColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 236))
    nvgStrokeWidth(nvg, 2.6)
    nvgStroke(nvg)

    nvgBeginPath(nvg)
    nvgRoundedRect(nvg, l.x + 5.5, l.y + 5.5, l.w - 11.0, l.h - 11.0, 5.0)
    nvgStrokeColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 168))
    nvgStrokeWidth(nvg, 1.1)
    nvgStroke(nvg)

    local cx = l.x + l.w * 0.5
    nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
    nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
    nvgFillColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 242))
    nvgFontSize(nvg, UI.Theme.FontSize(HUDTheme.FONT_SIZE.TITLE))
    nvgText(nvg, cx, l.y + l.h * 0.38, title)

    nvgFontSize(nvg, UI.Theme.FontSize(HUDTheme.FONT_SIZE.CAPTION))
    nvgFillColor(nvg, toNvg(col, HUDTheme.COLORS.stampRed, 212))
    nvgText(nvg, cx, l.y + l.h * 0.72, ratio)
    nvgRestore(nvg)
end

M.VectorIcon = VectorIcon
M.FilmVignette = FilmVignette
M.EraAtmosphereLayer = EraAtmosphereLayer
M.EquityBar = EquityBar
M.HazardRibbon = HazardRibbon
M.SpeechTail = SpeechTail
M.WaxSealVector = WaxSealVector
M.ContractStrikeLine = ContractStrikeLine
M.GriddleArcGauge = GriddleArcGauge
M.ThermalBarcode = ThermalBarcode
M.ToxicStamp = ToxicStamp

---@param name string
---@param opts? { size?: number, color?: RGBAColor, strokeWidth?: number }
---@return VectorIcon
function M.Icon(name, opts)
    local cfg = opts or {}
    return VectorIcon({
        name = name,
        size = cfg.size or 16,
        color = cfg.color or HUDTheme.COLORS.text,
        strokeWidth = cfg.strokeWidth or 1.6,
    })
end

return M
