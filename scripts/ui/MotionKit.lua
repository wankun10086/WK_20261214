-- ============================================================================
-- MotionKit.lua
-- 《如果当年》统一 UI 动效与电影演出工具库
-- 特点：
--   - 深度复用 urhox-libs/UI 内置 Widget:Animate + transition（零额外全局事件订阅）
--   - 内置 UTF-8 安全的中文逐字打字机控制器（标点停顿 / 点击一键补全 / Bot 速通瞬出）
--   - 提供弹窗入场、错峰浮现、朱砂红章砸印（PopStamp）、柔和呼吸动效
-- ============================================================================

---@class MotionKit
local M = {}

--- 判断当前是否处于自动化 Bot / 验证截图快速模式
--- 自动测试环境下过场打字机瞬间完结，不阻塞脚本点击断言
---@param explicitFast? boolean
---@return boolean
function M.IsFastMode(explicitFast)
    if explicitFast == true then
        return true
    end
    if _G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true then
        return true
    end
    return false
end

---@param x number
---@param lo number
---@param hi number
---@return number
function M.Clamp(x, lo, hi)
    if x < lo then return lo end
    if x > hi then return hi end
    return x
end

---@param t number
---@return number
function M.EaseOutCubic(t)
    local u = 1.0 - M.Clamp(t, 0.0, 1.0)
    return 1.0 - u * u * u
end

---@param t number
---@return number
function M.EaseOutBack(t)
    local c1 = 1.70158
    local c3 = c1 + 1.0
    local u = M.Clamp(t, 0.0, 1.0) - 1.0
    return 1.0 + c3 * u * u * u + c1 * u * u
end

--- 电影质感弹窗入场（微升 + 微弹 + 渐显，Bot 模式静默跳过）
---@param widget Widget|nil
---@param opts? { duration?: number, offsetY?: number, fast?: boolean }
function M.EnterModal(widget, opts)
    if widget == nil or type(widget.Animate) ~= "function" then
        return
    end
    local cfg = opts or {}
    if M.IsFastMode(cfg.fast) then
        widget.props.opacity = 1.0
        widget.props.scale = 1.0
        widget.props.translateY = 0
        return
    end
    local dur = tonumber(cfg.duration) or 0.26
    local dy = tonumber(cfg.offsetY) or 16
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { opacity = 0.0, translateY = dy, scale = 0.96 },
                [1] = { opacity = 1.0, translateY = 0, scale = 1.0 },
            },
            duration = dur,
            easing = "easeOutCubic",
            fillMode = "forwards",
        })
    end)
end

--- 顶部横幅 / 报头平滑滑入
---@param widget Widget|nil
---@param opts? { duration?: number, offsetY?: number, fast?: boolean }
function M.EnterSlideDown(widget, opts)
    if widget == nil or type(widget.Animate) ~= "function" then
        return
    end
    local cfg = opts or {}
    if M.IsFastMode(cfg.fast) then
        widget.props.opacity = 1.0
        widget.props.translateY = 0
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { opacity = 0.0, translateY = -(tonumber(cfg.offsetY) or 18) },
                [1] = { opacity = 1.0, translateY = 0 },
            },
            duration = tonumber(cfg.duration) or 0.28,
            easing = "easeOutCubic",
            fillMode = "forwards",
        })
    end)
end

--- 底部台词栏 / 卡片轻升入场
---@param widget Widget|nil
---@param opts? { duration?: number, offsetY?: number, fast?: boolean }
function M.EnterSlideUp(widget, opts)
    if widget == nil or type(widget.Animate) ~= "function" then
        return
    end
    local cfg = opts or {}
    if M.IsFastMode(cfg.fast) then
        widget.props.opacity = 1.0
        widget.props.translateY = 0
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { opacity = 0.0, translateY = tonumber(cfg.offsetY) or 22 },
                [1] = { opacity = 1.0, translateY = 0 },
            },
            duration = tonumber(cfg.duration) or 0.24,
            easing = "easeOutCubic",
            fillMode = "forwards",
        })
    end)
end

--- 右侧手机轻抽屉滑入动效（由右向左滑出，透出左侧 3D 夜市）
---@param widget Widget|nil
---@param opts? { duration?: number, offsetX?: number, fast?: boolean }
function M.EnterSlideLeft(widget, opts)
    if widget == nil or type(widget.Animate) ~= "function" then
        return
    end
    local cfg = opts or {}
    if M.IsFastMode(cfg.fast) then
        widget.props.opacity = 1.0
        widget.props.translateX = 0
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { opacity = 0.0, translateX = tonumber(cfg.offsetX) or 42 },
                [1] = { opacity = 1.0, translateX = 0 },
            },
            duration = tonumber(cfg.duration) or 0.24,
            easing = "easeOutCubic",
            fillMode = "forwards",
        })
    end)
end

--- 朱砂红章 / 终局印鉴「砸印弹簧」动效
---@param widget Widget|nil
---@param opts? { fast?: boolean, finalRotate?: number }
function M.PopStamp(widget, opts)
    if widget == nil or type(widget.Animate) ~= "function" then
        return
    end
    local cfg = opts or {}
    local rotEnd = tonumber(cfg.finalRotate) or -8
    if M.IsFastMode(cfg.fast) then
        widget.props.opacity = 1.0
        widget.props.scale = 1.0
        widget.props.rotate = rotEnd
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { opacity = 0.0, scale = 1.85, rotate = rotEnd - 12 },
                [0.55] = { opacity = 1.0, scale = 0.92, rotate = rotEnd + 2 },
                [1] = { opacity = 1.0, scale = 1.0, rotate = rotEnd },
            },
            duration = 0.36,
            easing = "easeOutBack",
            fillMode = "forwards",
        })
    end)
end

--- 立绘说话态高亮 / 退场柔化过渡
---@param widget Widget|nil
---@param active boolean
---@param fast? boolean
function M.FocusPortrait(widget, active, fast)
    if widget == nil then
        return
    end
    local targetScale = active and 1.03 or 0.94
    local targetOpacity = active and 1.0 or 0.56
    local targetY = active and -4 or 6
    if M.IsFastMode(fast) or type(widget.Animate) ~= "function" then
        widget.props.scale = targetScale
        widget.props.opacity = targetOpacity
        widget.props.translateY = targetY
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = {
                    scale = tonumber(widget.props.scale) or 1.0,
                    opacity = tonumber(widget.props.opacity) or 0.85,
                    translateY = tonumber(widget.props.translateY) or 0,
                },
                [1] = {
                    scale = targetScale,
                    opacity = targetOpacity,
                    translateY = targetY,
                },
            },
            duration = 0.22,
            easing = "easeOutCubic",
            fillMode = "forwards",
        })
    end)
end

--- 柔和呼吸提示（用于红点 / 可触发个人剧场标签 / 黄金靶区）
---@param widget Widget|nil
---@param minOpacity? number
---@param maxOpacity? number
---@param duration? number
function M.PulseSubtle(widget, minOpacity, maxOpacity, duration)
    if widget == nil or type(widget.Animate) ~= "function" or M.IsFastMode(false) then
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { opacity = minOpacity or 0.72, scale = 0.98 },
                [0.5] = { opacity = maxOpacity or 1.0, scale = 1.03 },
                [1] = { opacity = minOpacity or 0.72, scale = 0.98 },
            },
            duration = duration or 1.6,
            easing = "easeInOut",
            loop = true,
        })
    end)
end

--- 单图立绘生命感微呼吸动效（零额外贴图赋予 10 位角色鲜活呼吸与微浮感）
---@param widget Widget|nil
---@param opts? { amplitudeY?: number, maxScale?: number, duration?: number, fast?: boolean }
function M.BreathePortrait(widget, opts)
    if widget == nil or type(widget.Animate) ~= "function" then
        return
    end
    local cfg = opts or {}
    if M.IsFastMode(cfg.fast) then
        widget.props.scale = 1.0
        widget.props.translateY = 0
        return
    end
    local dy = tonumber(cfg.amplitudeY) or 2.8
    local sc = tonumber(cfg.maxScale) or 1.016
    local dur = tonumber(cfg.duration) or 3.1
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { scale = 1.0, translateY = 0 },
                [0.5] = { scale = sc, translateY = -dy },
                [1] = { scale = 1.0, translateY = 0 },
            },
            duration = dur,
            easing = "easeInOut",
            loop = true,
        })
    end)
end

--- 角色开口瞬态轻弹（短促强调谁在说话，配合微呼吸不突兀）
---@param widget Widget|nil
---@param fast? boolean
function M.SpeakBounce(widget, fast)
    if widget == nil or type(widget.Animate) ~= "function" or M.IsFastMode(fast) then
        return
    end
    pcall(function()
        widget:Animate({
            keyframes = {
                [0] = { scale = 0.985, translateY = 3 },
                [0.45] = { scale = 1.028, translateY = -5 },
                [1] = { scale = 1.0, translateY = 0 },
            },
            duration = 0.22,
            easing = "easeOutCubic",
            fillMode = "forwards",
        })
    end)
end

--- 金额/评分滚动计数插值辅助
---@param fromVal number
---@param toVal number
---@param elapsed number
---@param duration number
---@return number
function M.InterpolateNumber(fromVal, toVal, elapsed, duration)
    local dur = math.max(0.001, tonumber(duration) or 0.35)
    local t = M.EaseOutCubic((tonumber(elapsed) or 0.0) / dur)
    return (tonumber(fromVal) or 0.0) + ((tonumber(toVal) or 0.0) - (tonumber(fromVal) or 0.0)) * t
end

-- ============================================================================
-- UTF-8 安全中文逐字打字机控制器（由宿主模态 Update(dt) 驱动，零全局订阅）
-- ============================================================================

---@class Typewriter
---@field fullText_ string
---@field charBounds_ integer[] 每个 UTF-8 字符的字节结束位置
---@field shownCount_ integer
---@field charTimer_ number
---@field charsPerSec_ number
---@field done_ boolean
local Typewriter = {}
Typewriter.__index = Typewriter

--- 预切分 UTF-8 字节边界（Lua 5.4 原生 utf8 库，零乱码半字）
---@param str string
---@return integer[]
local function buildUtf8Bounds(str)
    local bounds = {}
    local len = #str
    if len == 0 then
        return bounds
    end
    local pos = 1
    while pos <= len do
        local nextPos = utf8.offset(str, 2, pos)
        if nextPos == nil then
            table.insert(bounds, len)
            break
        end
        table.insert(bounds, nextPos - 1)
        pos = nextPos
    end
    return bounds
end

---@param text string
---@param opts? { charsPerSec?: number, instant?: boolean }
---@return Typewriter
function M.NewTypewriter(text, opts)
    local cfg = opts or {}
    local str = tostring(text or "")
    local bounds = buildUtf8Bounds(str)
    local instant = (cfg.instant == true) or M.IsFastMode(false) or (#bounds == 0)
    local self = setmetatable({
        fullText_ = str,
        charBounds_ = bounds,
        shownCount_ = instant and #bounds or 0,
        charTimer_ = 0.0,
        charsPerSec_ = math.max(8.0, tonumber(cfg.charsPerSec) or 34.0),
        done_ = instant,
    }, Typewriter)
    return self
end

---@return boolean
function Typewriter:IsDone()
    return self.done_
end

---@return string
function Typewriter:GetVisibleText()
    if self.done_ then
        return self.fullText_
    end
    if self.shownCount_ <= 0 then
        return ""
    end
    local byteEnd = self.charBounds_[self.shownCount_]
    if not byteEnd then
        return self.fullText_
    end
    return string.sub(self.fullText_, 1, byteEnd)
end

--- 立即补全整段文案（玩家点击任意区域加速时调用）
---@return string
function Typewriter:Finish()
    self.shownCount_ = #self.charBounds_
    self.done_ = true
    return self.fullText_
end

--- 每帧推进；返回 (changed: boolean, visibleText: string)
---@param dt number
---@return boolean changed, string text
function Typewriter:Update(dt)
    if self.done_ then
        return false, self.fullText_
    end
    local step = tonumber(dt) or 0.0
    if step <= 0.0 then
        return false, self:GetVisibleText()
    end
    self.charTimer_ = self.charTimer_ + step * self.charsPerSec_
    local advance = math.floor(self.charTimer_)
    if advance <= 0 then
        return false, self:GetVisibleText()
    end
    self.charTimer_ = self.charTimer_ - advance
    local total = #self.charBounds_
    local nextCount = math.min(total, self.shownCount_ + advance)
    if nextCount ~= self.shownCount_ then
        self.shownCount_ = nextCount
        if self.shownCount_ >= total then
            self.done_ = true
        end
        return true, self:GetVisibleText()
    end
    return false, self:GetVisibleText()
end

return M
