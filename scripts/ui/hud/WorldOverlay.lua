-- ============================================================================
-- WorldOverlay.lua
-- 池化 3D 世界坐标投影浮层（零 GC、零重排、PostUpdate 紧跟相机更新消除 1 帧漂移）
-- 硬预算：
--   - 预分配池化节点总数 <= 24：
--       * 任务标池 (! / ? / 急)     <= 8
--       * NPC / 顾客 / 员工气泡池   <= 8（支持可选耐心条/烤制进度条）
--       * 收益飘字池 (+¥15 / 暴击)  <= 8
--   - 全屏 pointerEvents = "box-none"，全部池化子节点 position = "absolute", left = 0, top = 0
--   - 投影公式：先判 toTarget:DotProduct(cameraForward) > 0.2 且 dist <= 28.0
--     再 camera:WorldToScreenPoint(worldPos) 后 ÷ UI.GetScale()
--   - 仅更新 translateX / translateY（差值 < 0.5px 跳过防抖，不触发 Yoga 全树重排）
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

local MARKER_POOL_SIZE = 8
local BUBBLE_POOL_SIZE = 8
local FLOAT_POOL_SIZE = 8
local MAX_PROJECT_DIST = 28.0
local MIN_FORWARD_DOT = 0.2
local MOVE_EPSILON = 0.5

---@class MarkerSlot
---@field key string|nil
---@field active boolean
---@field shown boolean
---@field worldPos Vector3
---@field yOffset number
---@field kind string
---@field symbol string
---@field lastX number
---@field lastY number
---@field bobPhase number
---@field widget Panel
---@field label Label

---@class BubbleSlot
---@field key string|nil
---@field active boolean
---@field shown boolean
---@field worldPos Vector3
---@field yOffset number
---@field ttl number|nil
---@field lastX number
---@field lastY number
---@field lastText string
---@field lastTag string
---@field lastTone string
---@field lastProgress number|nil
---@field widget Panel
---@field tagBox Panel
---@field tagLabel Label
---@field textLabel Label
---@field progressBar ProgressBar

---@class FloatSlot
---@field active boolean
---@field shown boolean
---@field worldPos Vector3
---@field age number
---@field duration number
---@field riseHeight number
---@field static boolean
---@field lastX number
---@field lastY number
---@field widget Panel
---@field label Label

---@class WorldOverlay
---@field root_ Panel
---@field markers_ MarkerSlot[]
---@field bubbles_ BubbleSlot[]
---@field floaters_ FloatSlot[]
---@field elapsed_ number
---@field enabled_ boolean
local WorldOverlay = {}
WorldOverlay.__index = WorldOverlay

--- 将 Vector3 或 {x,y,z} / {1,2,3} 转为 Vector3
---@param pos any
---@param yOffset? number
---@return Vector3|nil
local function toVector3(pos, yOffset)
    if pos == nil then
        return nil
    end
    local addY = tonumber(yOffset) or 0.0
    if type(pos) == "table" then
        local x = tonumber(pos.x or pos[1]) or 0.0
        local y = (tonumber(pos.y or pos[2]) or 0.0) + addY
        local z = tonumber(pos.z or pos[3]) or 0.0
        return Vector3(x, y, z)
    end
    -- UrhoX Vector3 userdata
    local ok, vec = pcall(function()
        return Vector3(pos.x, pos.y + addY, pos.z)
    end)
    if ok then
        return vec
    end
    return nil
end

--- 解析任务标样式
---@param kind string
---@return RGBAColor bg, RGBAColor border, RGBAColor fg, string defaultSymbol
local function getMarkerStyle(kind)
    if kind == "turnin" then
        return { 16, 62, 46, 232 }, COLORS.success, COLORS.success, "?"
    elseif kind == "side" or kind == "side_avail" then
        return { 16, 48, 72, 232 }, COLORS.techBlue, COLORS.techBlue, "!"
    elseif kind == "urgent" or kind == "bug" then
        return { 76, 22, 28, 238 }, COLORS.danger, COLORS.danger, "急"
    elseif kind == "era" or kind == "star" then
        return { 54, 34, 86, 236 }, COLORS.eraPurple, COLORS.textGold, "★"
    end
    -- 默认主线可接：暖金感叹号
    return { 72, 44, 14, 236 }, COLORS.warmAmber, COLORS.warmAmber, "!"
end

--- 解析气泡色调
---@param tone string
---@return RGBAColor border, RGBAColor tagBg, RGBAColor tagFg, RGBAColor barColor
local function getBubbleTone(tone)
    if tone == "red" or tone == "bug" or tone == "urgent" then
        return COLORS.danger, COLORS.dangerSoft, COLORS.danger, COLORS.danger
    elseif tone == "blue" or tone == "startup" then
        return COLORS.techBlue, COLORS.techBlueSoft, COLORS.techBlue, COLORS.techBlue
    elseif tone == "green" or tone == "success" then
        return COLORS.success, COLORS.successSoft, COLORS.success, COLORS.success
    elseif tone == "amber" or tone == "gold" then
        return COLORS.warmAmber, COLORS.warmAmberSoft, COLORS.warmAmber, COLORS.warmAmber
    elseif tone == "orange" or tone == "stall" then
        return COLORS.warmOrange, COLORS.warmOrangeSoft, COLORS.warmOrange, COLORS.warmOrange
    end
    return COLORS.glassBorderStrong, { 148, 176, 212, 36 }, COLORS.textSecondary, COLORS.warmOrange
end

--- 解析飘字色调
---@param tone string
---@return RGBAColor bg, RGBAColor border, RGBAColor fg
local function getFloatTone(tone)
    if tone == "green" or tone == "cash" or tone == "success" then
        return { 14, 52, 38, 228 }, COLORS.success, COLORS.textCash
    elseif tone == "red" or tone == "cost" or tone == "danger" then
        return { 68, 22, 26, 228 }, COLORS.danger, COLORS.danger
    elseif tone == "blue" or tone == "tech" then
        return { 16, 44, 68, 228 }, COLORS.techBlue, COLORS.techBlue
    elseif tone == "orange" or tone == "crit" then
        return { 74, 38, 12, 236 }, COLORS.warmOrange, COLORS.textGold
    end
    -- 默认暖金收益飘字（如 +¥15）
    return { 62, 42, 12, 232 }, COLORS.warmAmber, COLORS.textGold
end

--- 将 3D 世界坐标投影到 urhox-libs/UI 基准像素
---@param camera Camera
---@param cameraNode Node
---@param worldPos Vector3
---@param uiScale number
---@param screenW number
---@param screenH number
---@return boolean visible, number uiX, number uiY
local function projectToUI(camera, cameraNode, worldPos, uiScale, screenW, screenH)
    local camPos = cameraNode.worldPosition
    local toTarget = worldPos - camPos
    local dist = toTarget:Length()
    if dist < 0.15 or dist > MAX_PROJECT_DIST then
        return false, 0.0, 0.0
    end
    local forwardDot = toTarget:DotProduct(cameraNode.worldDirection)
    if forwardDot <= MIN_FORWARD_DOT then
        return false, 0.0, 0.0
    end
    local sp = camera:WorldToScreenPoint(worldPos)
    if sp.x < -0.08 or sp.x > 1.08 or sp.y < -0.08 or sp.y > 1.08 then
        return false, 0.0, 0.0
    end
    local uiX = (sp.x * screenW) / uiScale
    local uiY = (sp.y * screenH) / uiScale
    return true, uiX, uiY
end

--- 直接写 translateX/translateY（零 Yoga 重排）并做 0.5px 防抖
---@param slot { widget: Panel, lastX: number, lastY: number }
---@param uiX number
---@param uiY number
---@param estW number
---@param estH number
local function applyProjectedTransform(slot, uiX, uiY, estW, estH)
    local cw, ch = slot.widget:GetComputedSize()
    local w = (type(cw) == "number" and cw > 1.0) and cw or estW
    local h = (type(ch) == "number" and ch > 1.0) and ch or estH
    local tx = uiX - w * 0.5
    local ty = uiY - h
    if math.abs(tx - slot.lastX) >= MOVE_EPSILON or math.abs(ty - slot.lastY) >= MOVE_EPSILON then
        slot.widget.props.translateX = tx
        slot.widget.props.translateY = ty
        slot.lastX = tx
        slot.lastY = ty
    end
end

---@return WorldOverlay
function WorldOverlay.New()
    local self = setmetatable({}, WorldOverlay)
    self:Init()
    return self
end

function WorldOverlay:Init()
    self.markers_ = {}
    self.bubbles_ = {}
    self.floaters_ = {}
    self.elapsed_ = 0.0
    self.enabled_ = true

    ---@type Widget[]
    local children = {}

    -- 1. 预分配 8 个任务标 (! / ? / 急)
    for i = 1, MARKER_POOL_SIZE do
        local lbl = HUDTheme.Text({
            text = "!",
            fontSize = FONT_SIZE.TITLE,
            fontWeight = "bold",
            fontColor = COLORS.warmAmber,
            textAlign = "center",
            pointerEvents = "none",
        })
        local box = UI.Panel({
            id = "wo_marker_" .. tostring(i),
            position = "absolute",
            left = 0,
            top = 0,
            minWidth = 28,
            height = 28,
            paddingHorizontal = 7,
            borderRadius = 14,
            backgroundColor = { 72, 44, 14, 236 },
            borderColor = COLORS.warmAmber,
            borderWidth = 2,
            justifyContent = "center",
            alignItems = "center",
            boxShadow = HUDTheme.SHADOW.BUBBLE,
            visible = false,
            pointerEvents = "none",
            children = { lbl },
        })
        table.insert(children, box)
        self.markers_[i] = {
            key = nil,
            active = false,
            shown = false,
            worldPos = Vector3(0, 0, 0),
            yOffset = 2.35,
            kind = "main_avail",
            symbol = "!",
            lastX = -9999.0,
            lastY = -9999.0,
            bobPhase = i * 0.85,
            widget = box,
            label = lbl,
        }
    end

    -- 2. 预分配 8 个 NPC / 顾客 / 员工气泡（含可选细进度条）
    for i = 1, BUBBLE_POOL_SIZE do
        local tagLabel = HUDTheme.Text({
            text = "",
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = COLORS.warmOrange,
            pointerEvents = "none",
        })
        local tagBox = UI.Panel({
            paddingHorizontal = 5,
            paddingVertical = 1,
            borderRadius = 5,
            backgroundColor = COLORS.warmOrangeSoft,
            alignItems = "center",
            justifyContent = "center",
            flexShrink = 0,
            visible = false,
            pointerEvents = "none",
            children = { tagLabel },
        })
        -- 允许长台词在 maxWidth 内优雅折行，避免撑出气泡框外
        local textLabel = HUDTheme.Text({
            text = "",
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = COLORS.text,
            whiteSpace = "normal",
            flexShrink = 1,
            maxWidth = 220,
            pointerEvents = "none",
        })
        local progressBar = UI.ProgressBar({
            width = "100%",
            height = 4,
            value = 1.0,
            max = 1.0,
            borderRadius = 2,
            trackBgColor = { 255, 255, 255, 40 },
            fillColor = COLORS.success,
            visible = false,
            pointerEvents = "none",
        })
        local box = UI.Panel({
            id = "wo_bubble_" .. tostring(i),
            position = "absolute",
            left = 0,
            top = 0,
            maxWidth = 300,
            paddingHorizontal = 9,
            paddingVertical = 5,
            gap = 4,
            borderRadius = 9,
            backgroundColor = COLORS.glassBgStrong,
            borderColor = COLORS.glassBorderStrong,
            borderWidth = 1,
            boxShadow = HUDTheme.SHADOW.BUBBLE,
            visible = false,
            pointerEvents = "none",
            children = {
                UI.Panel({
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 5,
                    pointerEvents = "none",
                    children = { tagBox, textLabel },
                }),
                progressBar,
            },
        })
        table.insert(children, box)
        self.bubbles_[i] = {
            key = nil,
            active = false,
            shown = false,
            worldPos = Vector3(0, 0, 0),
            yOffset = 2.1,
            ttl = nil,
            lastX = -9999.0,
            lastY = -9999.0,
            lastText = "",
            lastTag = "",
            lastTone = "neutral",
            lastProgress = nil,
            widget = box,
            tagBox = tagBox,
            tagLabel = tagLabel,
            textLabel = textLabel,
            progressBar = progressBar,
        }
    end

    -- 3. 预分配 8 个收益飘字 (+¥15 / 暴击 / 里程碑)
    for i = 1, FLOAT_POOL_SIZE do
        local lbl = HUDTheme.Text({
            text = "+¥15",
            fontSize = FONT_SIZE.SUBTITLE,
            fontWeight = "bold",
            fontColor = COLORS.textGold,
            pointerEvents = "none",
        })
        local box = UI.Panel({
            id = "wo_float_" .. tostring(i),
            position = "absolute",
            left = 0,
            top = 0,
            paddingHorizontal = 8,
            paddingVertical = 3,
            borderRadius = 10,
            backgroundColor = { 62, 42, 12, 232 },
            borderColor = COLORS.warmAmber,
            borderWidth = 1,
            boxShadow = HUDTheme.SHADOW.BUBBLE,
            visible = false,
            pointerEvents = "none",
            children = { lbl },
        })
        table.insert(children, box)
        self.floaters_[i] = {
            active = false,
            shown = false,
            worldPos = Vector3(0, 0, 0),
            age = 0.0,
            duration = 1.2,
            riseHeight = 1.25,
            static = false,
            lastX = -9999.0,
            lastY = -9999.0,
            widget = box,
            label = lbl,
        }
    end

    -- 4. 预分配 1 个屏外/远距离（>28m）方向指示胶囊（零重排）
    self.offscreenLabel_ = HUDTheme.Text({
        id = "wo_offscreen_label",
        text = "> 目标 30m",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        pointerEvents = "none",
    })
    self.offscreenBox_ = UI.Panel({
        id = "wo_offscreen_indicator",
        position = "absolute",
        left = 0,
        top = 0,
        paddingHorizontal = 10,
        paddingVertical = 5,
        borderRadius = 12,
        backgroundColor = { 24, 30, 48, 228 },
        borderColor = COLORS.warmOrange,
        borderWidth = 1,
        boxShadow = HUDTheme.SHADOW.BUBBLE,
        visible = false,
        pointerEvents = "none",
        children = { self.offscreenLabel_ },
    })
    table.insert(children, self.offscreenBox_)
    self.navTargetPos_ = nil
    self.navTargetLabel_ = ""
    self.offscreenShown_ = false
    self.offscreenLastX_ = -9999.0
    self.offscreenLastY_ = -9999.0
    self.offscreenLastText_ = ""

    self.root_ = UI.Panel({
        id = "worldOverlayLayer",
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = children,
    })
end

---@return Panel
function WorldOverlay:GetWidget()
    return self.root_
end

---@param visible boolean
function WorldOverlay:SetVisible(visible)
    self.enabled_ = visible == true
    if not self.enabled_ then
        for _, m in ipairs(self.markers_) do
            if m.shown then
                m.shown = false
                m.widget:SetVisible(false)
            end
        end
        for _, b in ipairs(self.bubbles_) do
            if b.shown then
                b.shown = false
                b.widget:SetVisible(false)
            end
        end
        for _, f in ipairs(self.floaters_) do
            if f.shown then
                f.shown = false
                f.widget:SetVisible(false)
            end
        end
        if self.offscreenShown_ and self.offscreenBox_ ~= nil then
            self.offscreenShown_ = false
            self.offscreenBox_:SetVisible(false)
        end
    end
end

--- 设置当前追踪目标（目标在屏外或距离 >28m 时自动在屏幕边缘显示方向与米数）
---@param worldPos Vector3|nil
---@param label? string
function WorldOverlay:SetTrackedNavTarget(worldPos, label)
    if worldPos == nil then
        self.navTargetPos_ = nil
        self.navTargetLabel_ = ""
        if self.offscreenShown_ and self.offscreenBox_ ~= nil then
            self.offscreenShown_ = false
            self.offscreenBox_:SetVisible(false)
        end
        return
    end
    self.navTargetPos_ = Vector3(worldPos.x or 0.0, worldPos.y or 0.0, worldPos.z or 0.0)
    self.navTargetLabel_ = type(label) == "string" and HUDTheme.SafeText(label) or "目标"
end

--- 设置或更新一个世界任务标 (! / ? / 急)
---@param key string
---@param opts { pos: Vector3|table, kind?: string, symbol?: string, yOffset?: number }
function WorldOverlay:SetMarker(key, opts)
    if type(key) ~= "string" or type(opts) ~= "table" then
        return
    end
    local vec = toVector3(opts.pos, 0.0)
    if not vec then
        return
    end

    ---@type MarkerSlot|nil
    local slot = nil
    for _, m in ipairs(self.markers_) do
        if m.active and m.key == key then
            slot = m
            break
        end
    end
    if not slot then
        for _, m in ipairs(self.markers_) do
            if not m.active then
                slot = m
                break
            end
        end
    end
    if not slot then
        return
    end

    local kind = opts.kind or "main_avail"
    local bg, border, fg, defSym = getMarkerStyle(kind)
    local sym = HUDTheme.SafeText(opts.symbol or defSym)

    slot.key = key
    slot.active = true
    slot.worldPos = vec
    slot.yOffset = tonumber(opts.yOffset) or 2.45
    if slot.kind ~= kind or slot.symbol ~= sym then
        slot.kind = kind
        slot.symbol = sym
        slot.widget.props.backgroundColor = bg
        slot.widget.props.borderColor = border
        slot.label.props.fontColor = fg
        slot.label:SetText(sym)
    end
end

---@param key string
function WorldOverlay:RemoveMarker(key)
    for _, m in ipairs(self.markers_) do
        if m.active and m.key == key then
            m.active = false
            m.key = nil
            if m.shown then
                m.shown = false
                m.widget:SetVisible(false)
            end
            return
        end
    end
end

function WorldOverlay:ClearMarkers()
    for _, m in ipairs(self.markers_) do
        m.active = false
        m.key = nil
        m.lastX = -9999.0
        m.lastY = -9999.0
        if m.shown then
            m.shown = false
            m.widget:SetVisible(false)
        end
    end
end

--- 设置或更新一个世界气泡（NPC短台词 / 顾客点单+耐心条 / 员工Bug气泡 / 烤制进度）
---@param key string
---@param opts { pos: Vector3|table, text: string, tag?: string, tone?: string, progress?: number|nil, duration?: number|nil, yOffset?: number }
function WorldOverlay:SetBubble(key, opts)
    if type(key) ~= "string" or type(opts) ~= "table" then
        return
    end
    local vec = toVector3(opts.pos, 0.0)
    if not vec then
        return
    end

    ---@type BubbleSlot|nil
    local slot = nil
    for _, b in ipairs(self.bubbles_) do
        if b.active and b.key == key then
            slot = b
            break
        end
    end
    if not slot then
        for _, b in ipairs(self.bubbles_) do
            if not b.active then
                slot = b
                break
            end
        end
    end
    if not slot then
        -- 若池满，优先复用一个有 ttl 的临时闲聊气泡
        for _, b in ipairs(self.bubbles_) do
            if b.ttl ~= nil then
                slot = b
                break
            end
        end
    end
    if not slot then
        return
    end

    local text = HUDTheme.SafeText(opts.text or "")
    local tag = HUDTheme.SafeText(opts.tag or "")
    local tone = opts.tone or "neutral"
    local border, tagBg, tagFg, barColor = getBubbleTone(tone)

    slot.key = key
    slot.active = true
    slot.worldPos = vec
    slot.yOffset = tonumber(opts.yOffset) or 2.15
    slot.ttl = opts.duration and tonumber(opts.duration) or nil

    if slot.lastTone ~= tone then
        slot.lastTone = tone
        slot.widget.props.borderColor = border
        slot.tagBox.props.backgroundColor = tagBg
        slot.tagLabel.props.fontColor = tagFg
        slot.progressBar.props.fillColor = barColor
    end

    if slot.lastTag ~= tag then
        slot.lastTag = tag
        if tag ~= "" then
            slot.tagLabel:SetText(tag)
            slot.tagBox:SetVisible(true)
        else
            slot.tagBox:SetVisible(false)
        end
    end

    if slot.lastText ~= text then
        slot.lastText = text
        slot.textLabel:SetText(text)
    end

    local prog = opts.progress
    if type(prog) == "number" then
        local clamped = math.max(0.0, math.min(1.0, prog))
        if slot.lastProgress == nil then
            slot.progressBar:SetVisible(true)
        end
        if slot.lastProgress == nil or math.abs(clamped - slot.lastProgress) >= 0.015 then
            slot.lastProgress = clamped
            slot.progressBar.props.value = clamped
            -- 耐心条低阈值自动切红橙警示
            if tone == "stall" or tone == "orange" then
                if clamped < 0.3 then
                    slot.progressBar.props.fillColor = COLORS.danger
                elseif clamped < 0.55 then
                    slot.progressBar.props.fillColor = COLORS.warmAmber
                else
                    slot.progressBar.props.fillColor = COLORS.success
                end
            end
        end
    else
        if slot.lastProgress ~= nil then
            slot.lastProgress = nil
            slot.progressBar:SetVisible(false)
        end
    end
end

---@param key string
function WorldOverlay:RemoveBubble(key)
    for _, b in ipairs(self.bubbles_) do
        if b.active and b.key == key then
            b.active = false
            b.key = nil
            b.ttl = nil
            if b.shown then
                b.shown = false
                b.widget:SetVisible(false)
            end
            return
        end
    end
end

function WorldOverlay:ClearBubbles()
    for _, b in ipairs(self.bubbles_) do
        b.active = false
        b.key = nil
        b.ttl = nil
        b.lastX = -9999.0
        b.lastY = -9999.0
        if b.lastProgress ~= nil then
            b.lastProgress = nil
            b.progressBar:SetVisible(false)
        end
        if b.shown then
            b.shown = false
            b.widget:SetVisible(false)
        end
    end
end

--- 生成一条世界收益飘字（如 "+¥15" / "焦香暴击 +¥2"）
--- 默认 yOffset = 0.0；仅当传入地面坐标 (pos.y < 0.35) 时才自动补 +1.85m，杜绝双重加高飞天
---@param pos Vector3|table
---@param text string
---@param tone? string "gold"|"green"|"orange"|"blue"|"red"
---@param duration? number 默认 1.25 秒
---@param staticHold? boolean 截图预设可置 true 使其稳定悬停不消失
---@param yOffset? number 可选额外高度偏移
function WorldOverlay:SpawnFloatText(pos, text, tone, duration, staticHold, yOffset)
    local baseVec = toVector3(pos, 0.0)
    if not baseVec then
        return
    end
    local addY = tonumber(yOffset)
    if addY == nil then
        addY = (baseVec.y < 0.35) and 1.85 or 0.0
    end
    local vec = Vector3(baseVec.x, baseVec.y + addY, baseVec.z)

    ---@type FloatSlot|nil
    local slot = nil
    local oldestSlot = self.floaters_[1]
    local oldestAge = -1.0
    for _, f in ipairs(self.floaters_) do
        if not f.active then
            slot = f
            break
        end
        if f.age > oldestAge then
            oldestAge = f.age
            oldestSlot = f
        end
    end
    if not slot then
        slot = oldestSlot
    end
    if not slot then
        return
    end

    local bg, border, fg = getFloatTone(tone or "gold")
    slot.active = true
    slot.worldPos = vec
    slot.age = 0.0
    slot.duration = tonumber(duration) or 1.25
    slot.riseHeight = staticHold and 0.35 or 1.25
    slot.static = staticHold == true
    slot.lastX = -9999.0
    slot.lastY = -9999.0

    slot.widget.props.backgroundColor = bg
    slot.widget.props.borderColor = border
    slot.widget.props.opacity = 1.0
    slot.label.props.fontColor = fg
    slot.label:SetText(HUDTheme.SafeText(text))
end

function WorldOverlay:ClearFloatTexts()
    for _, f in ipairs(self.floaters_) do
        f.active = false
        f.static = false
        f.lastX = -9999.0
        f.lastY = -9999.0
        if f.shown then
            f.shown = false
            f.widget:SetVisible(false)
        end
    end
end

function WorldOverlay:ClearAll()
    self:ClearMarkers()
    self:ClearBubbles()
    self:ClearFloatTexts()
end

--- 必须在 HandlePostUpdate 中、紧跟 ThirdPersonCamera:Update 之后调用！
---@param dt number
---@param camera Camera|nil
---@param cameraNode Node|nil
function WorldOverlay:PostUpdate(dt, camera, cameraNode)
    local step = tonumber(dt) or 0.0
    self.elapsed_ = self.elapsed_ + step

    if not self.enabled_ or not camera or not cameraNode then
        return
    end

    local uiScale = UI.GetScale()
    if type(uiScale) ~= "number" or uiScale <= 0.0 then
        uiScale = 1.0
    end
    local screenW = graphics:GetWidth()
    local screenH = graphics:GetHeight()
    if screenW <= 0 or screenH <= 0 then
        return
    end

    -- 1. 更新任务标池
    for _, m in ipairs(self.markers_) do
        if m.active then
            local bobY = math.sin(self.elapsed_ * 4.2 + m.bobPhase) * 0.14
            local projPos = Vector3(m.worldPos.x, m.worldPos.y + m.yOffset + bobY, m.worldPos.z)
            local vis, uiX, uiY = projectToUI(camera, cameraNode, projPos, uiScale, screenW, screenH)
            if vis then
                if not m.shown then
                    m.shown = true
                    m.widget:SetVisible(true)
                end
                applyProjectedTransform(m, uiX, uiY, 28.0, 28.0)
            elseif m.shown then
                m.shown = false
                m.widget:SetVisible(false)
            end
        end
    end

    -- 2. 更新气泡池（含 ttl 自动归还 + 屏幕边界夹紧防裁切 + 垂直防重叠推开）
    local uiScreenW = screenW / uiScale
    local uiScreenH = screenH / uiScale
    local camPos = cameraNode.worldPosition

    ---@type { slot: BubbleSlot, tx: number, ty: number, w: number, h: number, prio: integer, distSq: number }[]
    local visibleBubbles = {}

    for _, b in ipairs(self.bubbles_) do
        if b.active then
            if b.ttl ~= nil then
                b.ttl = b.ttl - step
                if b.ttl <= 0.0 then
                    b.active = false
                    b.key = nil
                    b.ttl = nil
                    if b.shown then
                        b.shown = false
                        b.widget:SetVisible(false)
                    end
                end
            end
            if b.active then
                local projPos = Vector3(b.worldPos.x, b.worldPos.y + b.yOffset, b.worldPos.z)
                local vis, uiX, uiY = projectToUI(camera, cameraNode, projPos, uiScale, screenW, screenH)
                if vis then
                    if not b.shown then
                        b.shown = true
                        b.widget:SetVisible(true)
                    end
                    local cw, ch = b.widget:GetComputedSize()
                    local w = (type(cw) == "number" and cw > 1.0) and cw or 136.0
                    local h = (type(ch) == "number" and ch > 1.0) and ch or 34.0
                    local marginX = 12.0
                    local maxTx = math.max(marginX, uiScreenW - w - marginX)
                    local tx = math.max(marginX, math.min(maxTx, uiX - w * 0.5))
                    local minTy = 64.0
                    local maxTy = math.max(minTy, uiScreenH - h - 18.0)
                    local ty = math.max(minTy, math.min(maxTy, uiY - h))
                    -- 避让左上角顶栏 + 任务追踪卡矩形区域（x < 276, y < 212）
                    if tx < 276.0 and ty < 212.0 then
                        ty = math.min(maxTy, 214.0)
                    end

                    local keyStr = tostring(b.key or "")
                    local prio = 1
                    if string.find(keyStr, "office_bug", 1, true) ~= nil
                        or string.find(keyStr, "npc_", 1, true) ~= nil
                        or string.find(keyStr, "aqi", 1, true) ~= nil
                        or string.find(keyStr, "lin_mo", 1, true) ~= nil
                        or string.find(keyStr, "tap_", 1, true) ~= nil then
                        prio = 2
                    end
                    local dVec = projPos - camPos
                    local distSq = dVec:LengthSquared()

                    table.insert(visibleBubbles, {
                        slot = b,
                        tx = tx,
                        ty = ty,
                        w = w,
                        h = h,
                        prio = prio,
                        distSq = distSq,
                    })
                elseif b.shown then
                    b.shown = false
                    b.widget:SetVisible(false)
                end
            end
        end
    end

    if #visibleBubbles > 1 then
        table.sort(visibleBubbles, function(a, b)
            if a.prio ~= b.prio then
                return a.prio > b.prio
            end
            return a.distSq < b.distSq
        end)
        for i = 2, #visibleBubbles do
            local cur = visibleBubbles[i]
            local minTy = 54.0
            local maxTy = math.max(minTy, uiScreenH - cur.h - 18.0)
            for _ = 1, 2 do
                local adjusted = false
                for j = 1, i - 1 do
                    local other = visibleBubbles[j]
                    if other ~= nil then
                        local overlapX = (cur.tx < other.tx + other.w + 6.0) and (cur.tx + cur.w + 6.0 > other.tx)
                        local overlapY = (cur.ty < other.ty + other.h + 4.0) and (cur.ty + cur.h + 4.0 > other.ty)
                        if overlapX and overlapY then
                            local upY = other.ty - cur.h - 5.0
                            if upY >= minTy then
                                cur.ty = upY
                            else
                                cur.ty = math.min(maxTy, other.ty + other.h + 5.0)
                            end
                            adjusted = true
                        end
                    end
                end
                if not adjusted then
                    break
                end
            end
        end
    end

    for _, item in ipairs(visibleBubbles) do
        local s = item.slot
        if math.abs(item.tx - s.lastX) >= MOVE_EPSILON or math.abs(item.ty - s.lastY) >= MOVE_EPSILON then
            s.widget.props.translateX = item.tx
            s.widget.props.translateY = item.ty
            s.lastX = item.tx
            s.lastY = item.ty
        end
    end

    -- 3. 更新收益飘字池
    for _, f in ipairs(self.floaters_) do
        if f.active then
            if not f.static then
                f.age = f.age + step
            end
            if not f.static and f.age >= f.duration then
                f.active = false
                if f.shown then
                    f.shown = false
                    f.widget:SetVisible(false)
                end
            else
                local ratio = f.static and 0.35 or math.min(1.0, f.age / math.max(0.05, f.duration))
                local riseY = ratio * f.riseHeight
                local projPos = Vector3(f.worldPos.x, f.worldPos.y + riseY, f.worldPos.z)
                local vis, uiX, uiY = projectToUI(camera, cameraNode, projPos, uiScale, screenW, screenH)
                if vis then
                    if not f.shown then
                        f.shown = true
                        f.widget:SetVisible(true)
                    end
                    if not f.static and ratio > 0.65 then
                        f.widget.props.opacity = math.max(0.0, (1.0 - ratio) / 0.35)
                    else
                        f.widget.props.opacity = 1.0
                    end
                    applyProjectedTransform(f, uiX, uiY, 68.0, 26.0)
                elseif f.shown then
                    f.shown = false
                    f.widget:SetVisible(false)
                end
            end
        end
    end

    -- 4. 更新屏外/远距离（>28m）方向指示器
    if self.navTargetPos_ ~= nil and self.offscreenBox_ ~= nil then
        local tPos = self.navTargetPos_
        local dx = tPos.x - camPos.x
        local dz = tPos.z - camPos.z
        local dist = math.sqrt(dx * dx + dz * dz)
        local projPos = Vector3(tPos.x, (tPos.y or 0.0) + 1.8, tPos.z)
        local vis, uiX, uiY = projectToUI(camera, cameraNode, projPos, uiScale, screenW, screenH)
        local onScreen = vis and uiX >= 24.0 and uiX <= (uiScreenW - 24.0) and uiY >= 60.0 and uiY <= (uiScreenH - 60.0)
        if (not onScreen) or dist > 28.0 then
            local toTarget = Vector3(dx, 0.0, dz)
            local camFwd = cameraNode.worldDirection
            local camRight = cameraNode.worldRight
            local rx = camRight.x * toTarget.x + camRight.z * toTarget.z
            local fy = camFwd.x * toTarget.x + camFwd.z * toTarget.z
            local len = math.sqrt(rx * rx + fy * fy)
            if len > 0.001 then
                rx = rx / len
                fy = fy / len
            end
            local cx = uiScreenW * 0.5
            local cy = uiScreenH * 0.5
            local edgePadX = 68.0
            local edgeTop = 96.0
            local edgeBottom = 86.0
            local halfW = math.max(60.0, cx - edgePadX)
            local halfH = math.max(60.0, (uiScreenH - edgeTop - edgeBottom) * 0.5)
            local scale = 1.0 / math.max(math.abs(rx) / halfW, math.abs(fy) / halfH, 0.001)
            local ex = math.max(18.0, math.min(uiScreenW - 136.0, cx + rx * scale - 54.0))
            local ey = math.max(edgeTop, math.min(uiScreenH - edgeBottom, cy - fy * scale - 14.0))
            if ex < 276.0 and ey < 212.0 then
                ey = 214.0
            end
            local arrow = ">"
            if math.abs(rx) >= math.abs(fy) then
                arrow = (rx >= 0.0) and ">" or "<"
            else
                arrow = (fy >= 0.0) and "^" or "v"
            end
            local txt = string.format("%s %s %dm", arrow, (self.navTargetLabel_ ~= "" and self.navTargetLabel_ or "目标"), math.floor(dist + 0.5))
            if txt ~= self.offscreenLastText_ then
                self.offscreenLastText_ = txt
                self.offscreenLabel_:SetText(txt)
            end
            if not self.offscreenShown_ then
                self.offscreenShown_ = true
                self.offscreenBox_:SetVisible(true)
            end
            if math.abs(ex - self.offscreenLastX_) >= MOVE_EPSILON or math.abs(ey - self.offscreenLastY_) >= MOVE_EPSILON then
                self.offscreenBox_.props.translateX = ex
                self.offscreenBox_.props.translateY = ey
                self.offscreenLastX_ = ex
                self.offscreenLastY_ = ey
            end
        elseif self.offscreenShown_ then
            self.offscreenShown_ = false
            self.offscreenBox_:SetVisible(false)
        end
    end
end

return WorldOverlay
