-- ============================================================================
-- PortraitCatalog.lua
-- 《如果当年》2D 美术资产加载与精工 NanoVG 电影绘景管线
--   - 10 位核心 NPC：加载真透明底 480×720 (2:3) 半身立绘 assets/image/ui/npc_<id>.png
--     * stage 模式：等比 2:3 无框透明悬浮 + 情绪径向底光，双人对话视线齐平
--     * avatar/bust 模式：精准裁切上胸像区（y: 14%–66%），人物面部饱满居中零变形
--   - 6 大年代明信片（2008/2015/2018/2020/2023/2035）：优先读取 image/ui/era_card_*.png，
--     默认由 NanoVG 精绘商业级电影意境插画（红砖拱门/钨丝灯串/霓虹车轨/雨夜微光/算力波纹/破晓连廊）
--   - 质感叠层：优先读取 ui_wax_seal_stamp.png / ui_paper_grain.png，默认 NanoVG 精雕火漆云纹沙漏印鉴与暖纸微纤底纹
-- ============================================================================

local UI = require("urhox-libs/UI")
local ImageCache = require("urhox-libs/UI/Core/ImageCache")
local HUDTheme = require("ui.HUDTheme")

local M = {}

---@class NpcVisualMeta
---@field id string
---@field name string
---@field monogram string
---@field role string
---@field portraitKey string
---@field accent RGBAColor
---@field bgTop RGBAColor
---@field bgBottom RGBAColor

---@type table<string, NpcVisualMeta>
M.NPC_META = {
    su_nian = {
        id = "su_nian",
        name = "苏念",
        monogram = "念",
        role = "同窗 / 独立设计师",
        portraitKey = "npc_su_nian",
        accent = { 244, 162, 184, 255 },
        bgTop = { 56, 36, 48, 232 },
        bgBottom = { 24, 18, 24, 244 },
    },
    zhou_zijie = {
        id = "zhou_zijie",
        name = "周子杰",
        monogram = "杰",
        role = "技术室友 / CTO",
        portraitKey = "npc_zhou_zijie",
        accent = { 73, 184, 232, 255 },
        bgTop = { 24, 44, 66, 232 },
        bgBottom = { 15, 22, 32, 244 },
    },
    chen_xiaoman = {
        id = "chen_xiaoman",
        name = "陈小满",
        monogram = "满",
        role = "1 号员工 / 核心骨干",
        portraitKey = "npc_chen_xiaoman",
        accent = { 74, 212, 152, 255 },
        bgTop = { 24, 52, 42, 232 },
        bgBottom = { 15, 24, 21, 244 },
    },
    lu_zhiyuan = {
        id = "lu_zhiyuan",
        name = "陆志远",
        monogram = "陆",
        role = "星云总监 / 出海战友",
        portraitKey = "npc_lu_zhiyuan",
        accent = { 224, 102, 92, 255 },
        bgTop = { 52, 28, 30, 232 },
        bgBottom = { 22, 16, 18, 244 },
    },
    gu_mingchuan = {
        id = "gu_mingchuan",
        name = "顾明川",
        monogram = "顾",
        role = "天使投资人",
        portraitKey = "npc_gu_mingchuan",
        accent = { 174, 142, 238, 255 },
        bgTop = { 42, 34, 62, 232 },
        bgBottom = { 20, 17, 28, 244 },
    },
    lin_mo = {
        id = "lin_mo",
        name = "林默",
        monogram = "林",
        role = "深夜白衬衫熟客",
        portraitKey = "npc_lin_mo",
        accent = { 136, 198, 242, 255 },
        bgTop = { 28, 40, 56, 232 },
        bgBottom = { 16, 20, 28, 244 },
    },
    lao_zhou = {
        id = "lao_zhou",
        name = "老周",
        monogram = "周",
        role = "夜市老前辈",
        portraitKey = "npc_lao_zhou",
        accent = { 245, 198, 92, 255 },
        bgTop = { 58, 42, 22, 232 },
        bgBottom = { 26, 20, 14, 244 },
    },
    mei_jie = {
        id = "mei_jie",
        name = "梅姐",
        monogram = "梅",
        role = "隔壁铁板老板娘",
        portraitKey = "npc_mei_jie",
        accent = { 236, 114, 116, 255 },
        bgTop = { 62, 30, 32, 232 },
        bgBottom = { 26, 16, 17, 244 },
    },
    lao_chen = {
        id = "lao_chen",
        name = "老陈",
        monogram = "陈",
        role = "街道网格管理员",
        portraitKey = "npc_lao_chen",
        accent = { 232, 152, 74, 255 },
        bgTop = { 34, 44, 58, 232 },
        bgBottom = { 18, 22, 28, 244 },
    },
    a_qi = {
        id = "a_qi",
        name = "阿柒",
        monogram = "柒",
        role = "探店视频拍客",
        portraitKey = "npc_a_qi",
        accent = { 255, 159, 67, 255 },
        bgTop = { 64, 38, 20, 232 },
        bgBottom = { 26, 18, 14, 244 },
    },
}

M.MOOD_COLORS = {
    warm = { 245, 198, 102, 255 },
    tense = { 224, 96, 86, 255 },
    sad = { 104, 166, 220, 255 },
    angry = { 236, 76, 72, 255 },
    determined = { 242, 169, 73, 255 },
    bitter_smile = { 174, 148, 214, 255 },
    neutral = { 218, 196, 168, 180 },
}

-- 已确认随包发布的 10 张 480x720 真透明 NPC 立绘白名单（跳过 cache:Exists 以便 DWP 直接加载与热替换）
---@type table<string, boolean>
local BUNDLED_NPC_KEYS = {
    npc_su_nian = true,
    npc_zhou_zijie = true,
    npc_chen_xiaoman = true,
    npc_lu_zhiyuan = true,
    npc_gu_mingchuan = true,
    npc_lin_mo = true,
    npc_lao_zhou = true,
    npc_mei_jie = true,
    npc_lao_chen = true,
    npc_a_qi = true,
}

-- 可选外部覆盖图白名单（当前为空，走内置 NanoVG 电影明信片/云纹沙漏火漆/手工米纸纹理，零 missing_resources 报错）
---@type table<string, boolean>
local BUNDLED_OVERLAY_KEYS = {}

local prewarmed_ = false

--- 提前触发 10 张透明立绘的 Texture2D 资源预热（兼容 UrhoX DWP 按需下载，消除首帧闪占位）
function M.Prewarm()
    if prewarmed_ then
        return
    end
    prewarmed_ = true
    if cache == nil then
        return
    end
    for key, _ in pairs(BUNDLED_NPC_KEYS) do
        local resPath = "image/ui/" .. key .. ".png"
        pcall(function()
            cache:GetResource("Texture2D", resPath)
        end)
    end
end

---@param resPath string|nil
---@return string|nil
function M.ResolveExistingPath(resPath)
    if type(resPath) ~= "string" or resPath == "" then
        return nil
    end
    local norm = resPath:gsub("^image/ui/", ""):gsub("%.png$", "")
    if BUNDLED_NPC_KEYS[norm] or BUNDLED_OVERLAY_KEYS[norm] then
        return "image/ui/" .. norm .. ".png"
    end
    return nil
end

---@param key string|nil
---@return string|nil
function M.ResolveImageKey(key)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    local norm = key:gsub("^image/ui/", ""):gsub("%.png$", "")
    if BUNDLED_NPC_KEYS[norm] then
        return "image/ui/" .. norm .. ".png"
    end
    if BUNDLED_OVERLAY_KEYS[norm] then
        return "image/ui/" .. norm .. ".png"
    end
    -- 支持按不带 npc_ 前缀的 NPC ID 查找
    if BUNDLED_NPC_KEYS["npc_" .. norm] then
        return "image/ui/npc_" .. norm .. ".png"
    end
    return nil
end

---@param idOrKey string|nil
---@param fallbackName? string
---@return NpcVisualMeta
function M.GetNpcMeta(idOrKey, fallbackName)
    local key = tostring(idOrKey or "")
    if M.NPC_META[key] ~= nil then
        return M.NPC_META[key]
    end
    local stripped = key:gsub("^npc_", "")
    if M.NPC_META[stripped] ~= nil then
        return M.NPC_META[stripped]
    end
    if type(fallbackName) == "string" and fallbackName ~= "" then
        for _, meta in pairs(M.NPC_META) do
            if string.find(fallbackName, meta.name, 1, true) ~= nil then
                return meta
            end
        end
    end
    local dispName = (type(fallbackName) == "string" and fallbackName ~= "") and fallbackName or "街区人物"
    local mono = "人"
    local secondOff = utf8.offset(dispName, 2)
    if secondOff then
        mono = string.sub(dispName, 1, secondOff - 1)
    elseif #dispName > 0 then
        mono = dispName
    end
    return {
        id = stripped ~= "" and stripped or "unknown",
        name = dispName,
        monogram = mono,
        role = "",
        portraitKey = key,
        accent = HUDTheme.COLORS.warmOrange,
        bgTop = { 46, 38, 32, 232 },
        bgBottom = { 22, 18, 16, 244 },
    }
end

---@param year number|nil
---@return string
function M.GetEraCardKey(year)
    local y = math.floor(tonumber(year) or 2015)
    if y <= 2011 then
        return "era_card_2008"
    elseif y <= 2017 then
        return "era_card_2015"
    elseif y <= 2019 then
        return "era_card_2018"
    elseif y <= 2022 then
        return "era_card_2020"
    elseif y <= 2029 then
        return "era_card_2023"
    end
    return "era_card_2035"
end

-- ============================================================================
-- 1. 精准 2:3 透明立绘与上胸像头像渲染控件（零变形 + 情绪背光 + 自动兜底）
-- ============================================================================

---@class PortraitCanvas : Widget
---@overload fun(props?: table): PortraitCanvas
local PortraitCanvas = UI.Widget:Extend("PortraitCanvas")

function PortraitCanvas:Init(props)
    local p = props or {}
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function PortraitCanvas:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 8 or l.h <= 8 then
        return
    end
    local p = self.props
    local mode = tostring(p.mode or "stage") -- "stage" | "bust" | "avatar"
    local accent = p.accent or HUDTheme.COLORS.warmOrange
    local bgTop = p.bgTop or { 46, 38, 32, 224 }
    local bgBot = p.bgBottom or { 20, 17, 15, 242 }
    local rad = tonumber(p.borderRadius) or 12
    local isCircle = (mode == "avatar")
    local cx = l.x + l.w * 0.5
    local cy = l.y + l.h * 0.5

    local imgPath = p.imagePath
    local imgHandle = 0
    if type(imgPath) == "string" and imgPath ~= "" then
        ImageCache.SetContext(nvg)
        imgHandle = ImageCache.Get(imgPath)
    end

    nvgSave(nvg)
    if isCircle then
        local r = math.min(l.w, l.h) * 0.5
        -- 头像柔和底盘
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, l.x, l.y, l.x, l.y + l.h,
            nvgRGBA(bgTop[1], bgTop[2], bgTop[3], bgTop[4] or 236),
            nvgRGBA(bgBot[1], bgBot[2], bgBot[3], bgBot[4] or 248)))
        nvgFill(nvg)

        -- 头像背光
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy, r)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, cx, cy - r * 0.15, 2, r,
            nvgRGBA(accent[1], accent[2], accent[3], 64),
            nvgRGBA(accent[1], accent[2], accent[3], 0)))
        nvgFill(nvg)

        if imgHandle > 0 then
            -- 480x720 透明立绘上胸像聚焦裁剪：头顶 19-25%，脸与肩部落在 y: 15%-66%
            local drawW = l.w * 1.48
            local drawH = drawW * 1.5 -- 严格 2:3 比例绝不拉伸变形
            local ix = cx - drawW * 0.5
            local iy = l.y - drawH * 0.155
            nvgBeginPath(nvg)
            nvgCircle(nvg, cx, cy, r - 0.8)
            nvgFillPaint(nvg, nvgImagePattern(nvg, ix, iy, drawW, drawH, 0.0, imgHandle, 1.0))
            nvgFill(nvg)
        else
            nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
            nvgFontSize(nvg, math.max(12.0, r * 0.88))
            nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
            nvgFillColor(nvg, nvgRGBA(248, 242, 232, 240))
            nvgText(nvg, cx, cy, tostring(p.monogram or "人"))
        end

        -- 精致环形金属描边
        if p.showBorder ~= false then
            nvgBeginPath(nvg)
            nvgCircle(nvg, cx, cy, r - 0.8)
            nvgStrokeColor(nvg, nvgRGBA(accent[1], accent[2], accent[3], 220))
            nvgStrokeWidth(nvg, 1.8)
            nvgStroke(nvg)
        end
        nvgRestore(nvg)
        return
    end

    -- 复古拍立得 / 电影记忆相框立绘（mode == "polaroid"）：彻底融合 2D 精绘立绘与 3D 街区！
    -- 暖象牙微倾相纸画框 + 左上胶片年代编号 + 透明人物微破顶框立体层次 + 底部手写人物签条
    if mode == "polaroid" then
        local eraYr = math.floor(tonumber(p.eraYear) or 2015)
        local caption = HUDTheme.SafeText(p.caption or p.name or "")
        local subCaption = HUDTheme.SafeText(p.subCaption or "")
        local filmStamp = string.format("FILM '%02d  ·  MEMORY", eraYr % 100)

        -- 卡片外框占下方 86%，留出上方 14% 给人物头部自然微破框，营造顶级立体纵深感
        local cardTop = l.y + l.h * 0.13
        local cardX = l.x + 8.0
        local cardW = l.w - 16.0
        local cardH = l.h - (cardTop - l.y) - 4.0
        local padSide = 9.0
        local padTop = 10.0
        local chinH = 38.0
        local photoX = cardX + padSide
        local photoY = cardTop + padTop
        local photoW = cardW - padSide * 2.0
        local photoH = math.max(40.0, cardH - padTop - chinH)

        -- 1. 柔和纸片投影（让记忆相纸自然悬浮在 3D 实景前）
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cardX - 2.0, cardTop + 3.0, cardW + 4.0, cardH + 4.0, 9.0)
        nvgFillPaint(nvg, nvgBoxGradient(nvg, cardX, cardTop + 4.0, cardW, cardH, 8.0, 18.0,
            nvgRGBA(6, 5, 4, 152), nvgRGBA(6, 5, 4, 0)))
        nvgFill(nvg)

        -- 2. 暖象牙手工相纸底板 + 细金描边
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, cardX, cardTop, cardW, cardH, 7.0)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, cardX, cardTop, cardX, cardTop + cardH,
            nvgRGBA(248, 242, 229, 248), nvgRGBA(236, 226, 206, 248)))
        nvgFill(nvg)
        nvgStrokeColor(nvg, nvgRGBA(accent[1], accent[2], accent[3], 150))
        nvgStrokeWidth(nvg, 1.3)
        nvgStroke(nvg)

        -- 3. 暗房取景内窗（情绪底色渐变 + 暖背光，让立绘自带统一电影光色）
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, photoX, photoY, photoW, photoH, 4.0)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, photoX, photoY, photoX, photoY + photoH,
            nvgRGBA(bgTop[1], bgTop[2], bgTop[3], 244),
            nvgRGBA(bgBot[1], bgBot[2], bgBot[3], 252)))
        nvgFill(nvg)

        local haloR = math.min(photoW, photoH) * 0.68
        local haloCx = photoX + photoW * 0.5
        local haloCy = photoY + photoH * 0.44
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, photoX, photoY, photoW, photoH, 4.0)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, haloCx, haloCy, 6.0, haloR,
            nvgRGBA(accent[1], accent[2], accent[3], 86),
            nvgRGBA(accent[1], accent[2], accent[3], 0)))
        nvgFill(nvg)

        -- 胶片暗角内框线 + 左上角微光胶片年代编码
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, photoX + 0.5, photoY + 0.5, photoW - 1.0, photoH - 1.0, 4.0)
        nvgStrokeColor(nvg, nvgRGBA(248, 234, 208, 72))
        nvgStrokeWidth(nvg, 1.0)
        nvgStroke(nvg)

        nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
        nvgFontSize(nvg, UI.Theme.FontSize(10.0))
        nvgTextAlign(nvg, NVG_ALIGN_LEFT | NVG_ALIGN_TOP)
        nvgFillColor(nvg, nvgRGBA(245, 208, 134, 212))
        nvgText(nvg, photoX + 6.0, photoY + 5.0, filmStamp)

        -- 4. 2:3 透明半身立绘（底边严丝合缝落在相窗底边，头顶自然微破顶框！）
        if imgHandle > 0 then
            local drawH = photoH * 1.18
            local drawW = drawH * (2.0 / 3.0)
            if drawW > l.w - 6.0 then
                drawW = l.w - 6.0
                drawH = drawW * 1.5
            end
            local ix = cx - drawW * 0.5
            local iy = (photoY + photoH) - drawH * 0.92
            nvgSave(nvg)
            -- 下方严密裁剪在相窗内（绝不压过底部拍立得白边签条），上方放开允许自然微破框！
            nvgIntersectScissor(nvg, l.x, l.y, l.w, (photoY + photoH) - l.y)
            nvgBeginPath(nvg)
            nvgRect(nvg, ix, iy, drawW, drawH)
            nvgFillPaint(nvg, nvgImagePattern(nvg, ix, iy, drawW, drawH, 0.0, math.floor(imgHandle), 1.0))
            nvgFill(nvg)
            nvgRestore(nvg)
        else
            nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
            nvgFontSize(nvg, math.max(18.0, photoW * 0.34))
            nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
            nvgFillColor(nvg, nvgRGBA(248, 242, 232, 232))
            nvgText(nvg, haloCx, haloCy, tostring(p.monogram or "人"))
        end

        -- 5. 底部拍立得手写风格人物签条 + 年份墨印
        local chinY = photoY + photoH
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, photoX, chinY + 0.5)
        nvgLineTo(nvg, photoX + photoW, chinY + 0.5)
        nvgStrokeColor(nvg, nvgRGBA(168, 148, 122, 128))
        nvgStrokeWidth(nvg, 1.0)
        nvgStroke(nvg)

        nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
        nvgFontSize(nvg, UI.Theme.FontSize(13.5))
        nvgTextAlign(nvg, NVG_ALIGN_LEFT | NVG_ALIGN_MIDDLE)
        nvgFillColor(nvg, nvgRGBA(38, 30, 24, 242))
        nvgText(nvg, photoX + 2.0, chinY + chinH * 0.42, caption ~= "" and caption or tostring(p.monogram or "人物"))

        if subCaption ~= "" then
            nvgFontFace(nvg, UI.Theme.FontFace("sans", "normal"))
            nvgFontSize(nvg, UI.Theme.FontSize(10.5))
            nvgFillColor(nvg, nvgRGBA(118, 98, 78, 224))
            nvgText(nvg, photoX + 2.0, chinY + chinH * 0.78, subCaption)
        end

        nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
        nvgFontSize(nvg, UI.Theme.FontSize(11.0))
        nvgTextAlign(nvg, NVG_ALIGN_RIGHT | NVG_ALIGN_MIDDLE)
        nvgFillColor(nvg, nvgRGBA(186, 48, 42, 220))
        nvgText(nvg, photoX + photoW - 2.0, chinY + chinH * 0.50, string.format("%d", eraYr))

        nvgRestore(nvg)
        return
    end

    -- 剧场无框透明半身立绘（mode == "stage"）或卡片胸像（mode == "bust"）
    if mode == "bust" then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, l.x, l.y, l.w, l.h, rad)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, l.x, l.y, l.x, l.y + l.h,
            nvgRGBA(bgTop[1], bgTop[2], bgTop[3], 224),
            nvgRGBA(bgBot[1], bgBot[2], bgBot[3], 244)))
        nvgFill(nvg)
    end

    -- 人物身后情绪氛围径向背光（衬托透明立绘轮廓）
    local haloR = math.min(l.w, l.h) * (mode == "stage" and 0.62 or 0.56)
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, l.y + l.h * 0.46, haloR)
    nvgFillPaint(nvg, nvgRadialGradient(nvg, cx, l.y + l.h * 0.46, 6, haloR,
        nvgRGBA(accent[1], accent[2], accent[3], mode == "stage" and 74 or 58),
        nvgRGBA(accent[1], accent[2], accent[3], 0)))
    nvgFill(nvg)

    if imgHandle > 0 then
        local drawW, drawH, ix, iy
        if mode == "bust" then
            -- 卡片胸像：适度放大居中裁剪上半身
            drawW = math.max(l.w * 1.14, l.h * 0.78)
            drawH = drawW * 1.5
            ix = cx - drawW * 0.5
            iy = l.y - drawH * 0.13
        else
            -- 剧场舞台：严格 2:3 等比底部对齐，零裁头零压扁
            drawH = l.h
            drawW = drawH * (2.0 / 3.0)
            if drawW > l.w then
                drawW = l.w
                drawH = drawW * 1.5
            end
            ix = cx - drawW * 0.5
            iy = l.y + l.h - drawH
        end

        nvgBeginPath(nvg)
        if mode == "bust" then
            nvgRoundedRect(nvg, l.x, l.y, l.w, l.h, rad)
        else
            nvgRect(nvg, ix, iy, drawW, drawH)
        end
        nvgFillPaint(nvg, nvgImagePattern(nvg, ix, iy, drawW, drawH, 0.0, imgHandle, 1.0))
        nvgFill(nvg)
    else
        -- 缺图兜底：柔和剪影 + 雅致徽字
        nvgIntersectScissor(nvg, l.x, l.y, l.w, l.h)
        local headR = math.min(l.w, l.h) * 0.19
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx, cy - headR * 0.65, headR)
        nvgFillColor(nvg, nvgRGBA(accent[1], accent[2], accent[3], 36))
        nvgFill(nvg)
        nvgBeginPath(nvg)
        nvgEllipse(nvg, cx, l.y + l.h * 0.96, l.w * 0.44, l.h * 0.34)
        nvgFillColor(nvg, nvgRGBA(accent[1], accent[2], accent[3], 28))
        nvgFill(nvg)
        nvgFontFace(nvg, UI.Theme.FontFace("sans", "bold"))
        nvgFontSize(nvg, math.max(16.0, math.min(l.w, l.h) * 0.32))
        nvgTextAlign(nvg, NVG_ALIGN_CENTER | NVG_ALIGN_MIDDLE)
        nvgFillColor(nvg, nvgRGBA(248, 242, 232, 232))
        nvgText(nvg, cx, cy - l.h * 0.04, tostring(p.monogram or "人"))
    end

    if mode == "bust" and p.showBorder ~= false then
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, l.x + 0.5, l.y + 0.5, l.w - 1.0, l.h - 1.0, rad)
        nvgStrokeColor(nvg, nvgRGBA(accent[1], accent[2], accent[3], 180))
        nvgStrokeWidth(nvg, 1.5)
        nvgStroke(nvg)
    end

    nvgRestore(nvg)
end

-- ============================================================================
-- 2. 6 大年代电影意境 NanoVG 精绘明信片控件（同时支持外部 PNG 优先覆盖）
-- ============================================================================

---@class EraPostcardArt : Widget
---@overload fun(props?: table): EraPostcardArt
local EraPostcardArt = UI.Widget:Extend("EraPostcardArt")

function EraPostcardArt:Init(props)
    local p = props or {}
    p.position = "absolute"
    p.left = 0
    p.top = 0
    p.width = "100%"
    p.height = "100%"
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function EraPostcardArt:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 16 or l.h <= 16 then
        return
    end
    local y = math.floor(tonumber(self.props.year) or 2015)
    local x0, y0, w, h = l.x, l.y, l.w, l.h

    nvgSave(nvg)
    nvgIntersectScissor(nvg, x0, y0, w, h)

    -- 优先加载外部定制明信片 PNG（未来若补图自动零代码生效）
    local extPath = self.props.imagePath
    if type(extPath) == "string" and extPath ~= "" then
        ImageCache.SetContext(nvg)
        local hImg = ImageCache.Get(extPath)
        if hImg > 0 then
            nvgBeginPath(nvg)
            nvgRect(nvg, x0, y0, w, h)
            nvgFillPaint(nvg, nvgImagePattern(nvg, x0, y0, w, h, 0.0, hImg, 1.0))
            nvgFill(nvg)
            nvgBeginPath(nvg)
            nvgRect(nvg, x0, y0, w, h)
            nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
                nvgRGBA(14, 12, 10, 32), nvgRGBA(14, 12, 10, 198)))
            nvgFill(nvg)
            nvgRestore(nvg)
            return
        end
    end

    local sceneStyle = tostring(self.props.sceneStyle or "")
    if sceneStyle == "cold_office_2026" then
        -- 2026 写字楼 18 层凌晨 01:42：冷白日光灯 + 落地玻璃幕墙窗格 + 雨夜城市霓虹失焦光斑 + 手机倒带微光
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
            nvgRGBA(11, 18, 28, 255), nvgRGBA(20, 30, 44, 255)))
        nvgFill(nvg)

        -- 窗外远方深夜摩天楼剪影与零星加班亮窗
        for i = 0, 10 do
            local bx = x0 + i * (w / 10.2)
            local bw = w * 0.088
            local bh = h * (0.28 + ((i * 11) % 5) * 0.11)
            nvgBeginPath(nvg)
            nvgRect(nvg, bx, y0 + h - bh, bw, bh)
            nvgFillColor(nvg, nvgRGBA(12, 18, 26, 232))
            nvgFill(nvg)
            -- 零星冷白/暖黄小窗格
            for wy = 1, 4 do
                if ((i + wy) % 3) == 0 then
                    nvgBeginPath(nvg)
                    nvgRect(nvg, bx + bw * 0.22, y0 + h - bh + wy * 14, bw * 0.24, 3.5)
                    nvgFillColor(nvg, (wy % 2 == 0) and nvgRGBA(245, 198, 112, 148) or nvgRGBA(136, 196, 236, 128))
                    nvgFill(nvg)
                end
            end
        end

        -- 远处城市雨夜失焦柔光散景（Bokeh）
        local bokehSpots = {
            { 0.18, 0.56, 26, 73, 184, 232, 48 },
            { 0.34, 0.48, 34, 242, 169, 73, 44 },
            { 0.72, 0.52, 32, 73, 184, 232, 52 },
            { 0.84, 0.62, 22, 236, 98, 114, 42 },
            { 0.50, 0.68, 46, 245, 201, 123, 56 },
        }
        for _, sp in ipairs(bokehSpots) do
            local bx, by, br = x0 + w * sp[1], y0 + h * sp[2], sp[3]
            nvgBeginPath(nvg)
            nvgCircle(nvg, bx, by, br)
            nvgFillPaint(nvg, nvgRadialGradient(nvg, bx, by, 2, br,
                nvgRGBA(sp[4], sp[5], sp[6], sp[7]), nvgRGBA(sp[4], sp[5], sp[6], 0)))
            nvgFill(nvg)
        end

        -- 顶部 18 层冷白孤灯日光灯管反射
        nvgBeginPath(nvg)
        nvgRect(nvg, x0 + w * 0.28, y0 + 12, w * 0.44, 4)
        nvgFillColor(nvg, nvgRGBA(210, 236, 255, 186))
        nvgFill(nvg)
        nvgBeginPath(nvg)
        nvgRect(nvg, x0 + w * 0.16, y0, w * 0.68, h * 0.45)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, x0 + w * 0.50, y0 + 14, 10, w * 0.36,
            nvgRGBA(168, 214, 248, 66), nvgRGBA(168, 214, 248, 0)))
        nvgFill(nvg)

        -- 落地窗深色钢构窗格竖框与横梁
        nvgFillColor(nvg, nvgRGBA(10, 13, 18, 215))
        nvgBeginPath(nvg)
        nvgRect(nvg, x0 + w * 0.25, y0, 4, h)
        nvgRect(nvg, x0 + w * 0.50, y0, 5, h)
        nvgRect(nvg, x0 + w * 0.75, y0, 4, h)
        nvgRect(nvg, x0, y0 + h * 0.74, w, 6)
        nvgFill(nvg)

        -- 玻璃细雨痕
        nvgStrokeColor(nvg, nvgRGBA(184, 224, 252, 48))
        nvgStrokeWidth(nvg, 1.0)
        nvgBeginPath(nvg)
        for i = 1, 22 do
            local rx = x0 + i * (w / 22.5)
            local ry = y0 + ((i * 37) % math.max(16, math.floor(h * 0.72)))
            nvgMoveTo(nvg, rx, ry)
            nvgLineTo(nvg, rx - 5, ry + 18)
        end
        nvgStroke(nvg)

        -- 桌面中央旧手机屏幕倒带金色微光环
        local px, py = x0 + w * 0.50, y0 + h * 0.82
        nvgBeginPath(nvg)
        nvgCircle(nvg, px, py, h * 0.34)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, px, py, 3, h * 0.34,
            nvgRGBA(242, 169, 73, 148), nvgRGBA(242, 169, 73, 0)))
        nvgFill(nvg)
        nvgBeginPath(nvg)
        nvgRoundedRect(nvg, px - 14, py - 22, 28, 44, 5)
        nvgFillColor(nvg, nvgRGBA(26, 22, 20, 236))
        nvgFill(nvg)
        nvgStrokeColor(nvg, nvgRGBA(245, 201, 123, 215))
        nvgStrokeWidth(nvg, 1.5)
        nvgStroke(nvg)
    elseif y <= 2011 then
        -- 2008 复古棕金：夕阳老城红砖、梧桐剪影与远方铁道高架
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
            nvgRGBA(76, 46, 32, 255), nvgRGBA(224, 134, 62, 255)))
        nvgFill(nvg)
        -- 夕阳暖盘
        nvgBeginPath(nvg)
        nvgCircle(nvg, x0 + w * 0.72, y0 + h * 0.38, h * 0.42)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, x0 + w * 0.72, y0 + h * 0.38, 4, h * 0.42,
            nvgRGBA(255, 224, 148, 210), nvgRGBA(255, 160, 72, 0)))
        nvgFill(nvg)
        -- 远方老城天际线与铁道桥拱
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0 + h * 0.62, w, h * 0.38)
        nvgFillColor(nvg, nvgRGBA(32, 22, 18, 226))
        nvgFill(nvg)
        for i = 0, 5 do
            local bx = x0 + i * (w / 5.2)
            local bh = h * (0.20 + ((i * 7) % 3) * 0.08)
            nvgBeginPath(nvg)
            nvgRect(nvg, bx + 4, y0 + h * 0.64 - bh, w * 0.14, bh)
            nvgFillColor(nvg, nvgRGBA(48, 30, 24, 215))
            nvgFill(nvg)
        end
        -- 梧桐树冠剪影与暖窗点
        nvgBeginPath(nvg)
        nvgCircle(nvg, x0 + w * 0.12, y0 + h * 0.22, h * 0.36)
        nvgCircle(nvg, x0 + w * 0.24, y0 + h * 0.12, h * 0.28)
        nvgFillColor(nvg, nvgRGBA(28, 19, 14, 180))
        nvgFill(nvg)
        -- 铁道暖灯串
        for i = 1, 7 do
            nvgBeginPath(nvg)
            nvgCircle(nvg, x0 + w * (0.14 + i * 0.11), y0 + h * 0.60, 2.2)
            nvgFillColor(nvg, nvgRGBA(255, 224, 142, 220))
            nvgFill(nvg)
        end
    elseif y <= 2017 then
        -- 2015 夜市钨丝：大学南门红砖双柱拱门 + 夏夜暖黄灯泡串 + 铁板烟火晕
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
            nvgRGBA(24, 22, 34, 255), nvgRGBA(68, 42, 26, 255)))
        nvgFill(nvg)
        -- 夜市烟火暖光晕
        nvgBeginPath(nvg)
        nvgCircle(nvg, x0 + w * 0.34, y0 + h * 0.56, h * 0.58)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, x0 + w * 0.34, y0 + h * 0.56, 6, h * 0.58,
            nvgRGBA(255, 168, 72, 138), nvgRGBA(255, 168, 72, 0)))
        nvgFill(nvg)
        -- 红砖拱门剪影（右侧）
        local gx = x0 + w * 0.58
        local gw = w * 0.30
        local gy = y0 + h * 0.22
        nvgBeginPath(nvg)
        nvgRect(nvg, gx, gy, gw, h * 0.13)
        nvgRect(nvg, gx + gw * 0.08, gy + h * 0.13, gw * 0.17, h * 0.65)
        nvgRect(nvg, gx + gw * 0.75, gy + h * 0.13, gw * 0.17, h * 0.65)
        nvgFillColor(nvg, nvgRGBA(92, 42, 30, 218))
        nvgFill(nvg)
        -- 门楣暖红灯条
        nvgBeginPath(nvg)
        nvgRect(nvg, gx + gw * 0.22, gy + h * 0.03, gw * 0.56, h * 0.06)
        nvgFillColor(nvg, nvgRGBA(248, 198, 102, 220))
        nvgFill(nvg)
        -- 弧形钨丝灯串
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, x0, y0 + h * 0.18)
        nvgQuadTo(nvg, x0 + w * 0.32, y0 + h * 0.42, x0 + w * 0.66, y0 + h * 0.20)
        nvgStrokeColor(nvg, nvgRGBA(242, 186, 102, 128))
        nvgStrokeWidth(nvg, 1.0)
        nvgStroke(nvg)
        for i = 1, 8 do
            local t = i / 9.0
            local bx = x0 + w * 0.66 * t
            local by = y0 + h * (0.18 + math.sin(t * math.pi) * 0.13)
            nvgBeginPath(nvg)
            nvgCircle(nvg, bx, by, 5.5)
            nvgFillPaint(nvg, nvgRadialGradient(nvg, bx, by, 1, 5.5,
                nvgRGBA(255, 226, 146, 220), nvgRGBA(255, 168, 72, 0)))
            nvgFill(nvg)
            nvgBeginPath(nvg)
            nvgCircle(nvg, bx, by, 1.8)
            nvgFillColor(nvg, nvgRGBA(255, 248, 220, 255))
            nvgFill(nvg)
        end
    elseif y <= 2019 then
        -- 2018 霓虹浪潮：珊瑚红 × 冰青都市夜景 + 流光车轨 + 探店补光灯环
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0 + w, y0 + h,
            nvgRGBA(20, 18, 36, 255), nvgRGBA(58, 22, 42, 255)))
        nvgFill(nvg)
        -- 都市霓虹楼群
        for i = 0, 7 do
            local bx = x0 + i * (w / 7.4)
            local bw = w * 0.11
            local bh = h * (0.36 + ((i * 5) % 4) * 0.12)
            nvgBeginPath(nvg)
            nvgRect(nvg, bx, y0 + h - bh, bw, bh)
            nvgFillColor(nvg, nvgRGBA(18, 16, 28, 224))
            nvgFill(nvg)
            local col = (i % 2 == 0) and nvgRGBA(236, 98, 114, 186) or nvgRGBA(73, 184, 232, 186)
            nvgBeginPath(nvg)
            nvgRect(nvg, bx + bw * 0.2, y0 + h - bh + 5, 2.5, bh * 0.42)
            nvgFillColor(nvg, col)
            nvgFill(nvg)
        end
        -- 探店环形补光灯
        local rx, ry = x0 + w * 0.78, y0 + h * 0.42
        nvgBeginPath(nvg)
        nvgCircle(nvg, rx, ry, h * 0.24)
        nvgStrokeColor(nvg, nvgRGBA(255, 232, 236, 210))
        nvgStrokeWidth(nvg, 2.6)
        nvgStroke(nvg)
        -- 流光车轨曲线
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, x0, y0 + h * 0.86)
        nvgQuadTo(nvg, x0 + w * 0.45, y0 + h * 0.72, x0 + w, y0 + h * 0.80)
        nvgStrokeColor(nvg, nvgRGBA(242, 169, 73, 195))
        nvgStrokeWidth(nvg, 2.0)
        nvgStroke(nvg)
    elseif y <= 2022 then
        -- 2020 细雨微光：深青雨幕、湿润路面倒影与街角一盏明亮温暖保供灯火
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
            nvgRGBA(14, 22, 32, 255), nvgRGBA(24, 38, 50, 255)))
        nvgFill(nvg)
        -- 街角温暖孤灯光晕 + 湿润地面倒影
        local lx, ly = x0 + w * 0.68, y0 + h * 0.48
        nvgBeginPath(nvg)
        nvgCircle(nvg, lx, ly, h * 0.56)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, lx, ly, 4, h * 0.56,
            nvgRGBA(248, 188, 92, 185), nvgRGBA(248, 188, 92, 0)))
        nvgFill(nvg)
        -- 雨棚与暖灯柱
        nvgBeginPath(nvg)
        nvgRect(nvg, lx - w * 0.14, ly - h * 0.08, w * 0.28, h * 0.09)
        nvgFillColor(nvg, nvgRGBA(22, 30, 38, 230))
        nvgFill(nvg)
        nvgBeginPath(nvg)
        nvgEllipse(nvg, lx, y0 + h * 0.84, w * 0.16, h * 0.10)
        nvgFillColor(nvg, nvgRGBA(248, 188, 92, 72))
        nvgFill(nvg)
        -- 细雨斜线
        nvgStrokeColor(nvg, nvgRGBA(168, 214, 242, 74))
        nvgStrokeWidth(nvg, 1.0)
        nvgBeginPath(nvg)
        for i = 1, 14 do
            local rx = x0 + i * (w / 14.5)
            local ry = y0 + ((i * 23) % math.max(12, math.floor(h * 0.65)))
            nvgMoveTo(nvg, rx, ry)
            nvgLineTo(nvg, rx - 6, ry + 18)
        end
        nvgStroke(nvg)
    elseif y <= 2029 then
        -- 2023 算力冰青：玻璃幕墙天际线 + 冰青算力数据波纹 + 窗边暖琥珀灯点
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0 + w, y0 + h,
            nvgRGBA(12, 22, 32, 255), nvgRGBA(20, 56, 72, 255)))
        nvgFill(nvg)
        -- 冰青算力波纹曲线
        for k = 1, 3 do
            nvgBeginPath(nvg)
            nvgMoveTo(nvg, x0, y0 + h * (0.36 + k * 0.13))
            nvgBezierTo(nvg,
                x0 + w * 0.33, y0 + h * (0.14 + k * 0.12),
                x0 + w * 0.66, y0 + h * (0.64 + k * 0.08),
                x0 + w, y0 + h * (0.30 + k * 0.12))
            nvgStrokeColor(nvg, nvgRGBA(62, 212, 232, 130 - k * 24))
            nvgStrokeWidth(nvg, 1.8)
            nvgStroke(nvg)
        end
        -- 科技网格点阵 + 一抹暖咖啡光点
        nvgBeginPath(nvg)
        nvgCircle(nvg, x0 + w * 0.80, y0 + h * 0.44, h * 0.34)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, x0 + w * 0.80, y0 + h * 0.44, 2, h * 0.34,
            nvgRGBA(242, 169, 73, 128), nvgRGBA(242, 169, 73, 0)))
        nvgFill(nvg)
    else
        -- 2035 破晓香槟：金紫晨曦 + 老红砖拱门与轻盈未来弧形玻璃连廊并立
        nvgBeginPath(nvg)
        nvgRect(nvg, x0, y0, w, h)
        nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
            nvgRGBA(56, 42, 82, 255), nvgRGBA(232, 174, 104, 255)))
        nvgFill(nvg)
        -- 破晓朝阳
        nvgBeginPath(nvg)
        nvgCircle(nvg, x0 + w * 0.52, y0 + h * 0.52, h * 0.56)
        nvgFillPaint(nvg, nvgRadialGradient(nvg, x0 + w * 0.52, y0 + h * 0.52, 4, h * 0.56,
            nvgRGBA(255, 238, 192, 210), nvgRGBA(245, 201, 123, 0)))
        nvgFill(nvg)
        -- 未来感轻盈弧形天桥连廊
        nvgBeginPath(nvg)
        nvgMoveTo(nvg, x0, y0 + h * 0.66)
        nvgQuadTo(nvg, x0 + w * 0.5, y0 + h * 0.34, x0 + w, y0 + h * 0.58)
        nvgStrokeColor(nvg, nvgRGBA(255, 246, 230, 175))
        nvgStrokeWidth(nvg, 2.2)
        nvgStroke(nvg)
        -- 经典老拱门剪影重现（致敬初心）
        local gx = x0 + w * 0.64
        local gw = w * 0.24
        nvgBeginPath(nvg)
        nvgRect(nvg, gx, y0 + h * 0.34, gw, h * 0.11)
        nvgRect(nvg, gx + gw * 0.1, y0 + h * 0.45, gw * 0.16, h * 0.55)
        nvgRect(nvg, gx + gw * 0.74, y0 + h * 0.45, gw * 0.16, h * 0.55)
        nvgFillColor(nvg, nvgRGBA(46, 28, 38, 186))
        nvgFill(nvg)
    end

    -- 统一底部电影暗幕渐变，保证上方文字始终极清可读
    nvgBeginPath(nvg)
    nvgRect(nvg, x0, y0, w, h)
    nvgFillPaint(nvg, nvgLinearGradient(nvg, x0, y0, x0, y0 + h,
        nvgRGBA(14, 12, 10, 26), nvgRGBA(14, 12, 10, 206)))
    nvgFill(nvg)

    nvgRestore(nvg)
end

-- ============================================================================
-- 3. 精雕朱砂火漆云纹沙漏印鉴（无文字无乱码）& 暖米纸微纤维纹理叠层
-- ============================================================================

---@class WaxSealSculpt : Widget
---@overload fun(props?: table): WaxSealSculpt
local WaxSealSculpt = UI.Widget:Extend("WaxSealSculpt")

function WaxSealSculpt:Init(props)
    local p = props or {}
    local sz = tonumber(p.size) or 58
    p.width = p.width or sz
    p.height = p.height or sz
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function WaxSealSculpt:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 14 or l.h <= 14 then
        return
    end
    local cx = l.x + l.w * 0.5
    local cy = l.y + l.h * 0.5
    local r = math.min(l.w, l.h) * 0.46
    local col = self.props.color or HUDTheme.COLORS.stampRed

    nvgSave(nvg)
    -- 柔和火漆厚缘底影
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, cy + 1.2, r * 1.04)
    nvgFillPaint(nvg, nvgRadialGradient(nvg, cx, cy, r * 0.55, r * 1.04,
        nvgRGBA(col[1], col[2], col[3], 228), nvgRGBA(126, 24, 24, 238)))
    nvgFill(nvg)

    -- 浮雕内凹高光环 + 云纹珠点环
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, cy, r * 0.84)
    nvgStrokeColor(nvg, nvgRGBA(255, 224, 212, 168))
    nvgStrokeWidth(nvg, 1.3)
    nvgStroke(nvg)

    nvgFillColor(nvg, nvgRGBA(255, 226, 210, 180))
    for i = 0, 11 do
        local a = i * (math.pi / 6.0)
        nvgBeginPath(nvg)
        nvgCircle(nvg, cx + math.cos(a) * r * 0.72, cy + math.sin(a) * r * 0.72, 1.35)
        nvgFill(nvg)
    end

    -- 中央东方沙漏星芒浮雕（象征「如果当年」时光倒流）
    local hr = r * 0.42
    nvgStrokeColor(nvg, nvgRGBA(255, 238, 224, 238))
    nvgStrokeWidth(nvg, 1.6)
    nvgLineJoin(nvg, NVG_ROUND)
    nvgBeginPath(nvg)
    nvgMoveTo(nvg, cx - hr * 0.75, cy - hr)
    nvgLineTo(nvg, cx + hr * 0.75, cy - hr)
    nvgLineTo(nvg, cx, cy)
    nvgLineTo(nvg, cx + hr * 0.75, cy + hr)
    nvgLineTo(nvg, cx - hr * 0.75, cy + hr)
    nvgLineTo(nvg, cx, cy)
    nvgClosePath(nvg)
    nvgStroke(nvg)

    -- 沙漏中心微光星点
    nvgBeginPath(nvg)
    nvgCircle(nvg, cx, cy, 2.2)
    nvgFillColor(nvg, nvgRGBA(255, 242, 224, 248))
    nvgFill(nvg)
    nvgRestore(nvg)
end

---@class ArchivalPaperGrain : Widget
---@overload fun(props?: table): ArchivalPaperGrain
local ArchivalPaperGrain = UI.Widget:Extend("ArchivalPaperGrain")

function ArchivalPaperGrain:Init(props)
    local p = props or {}
    p.position = "absolute"
    p.left = 0
    p.top = 0
    p.width = "100%"
    p.height = "100%"
    p.pointerEvents = "none"
    UI.Widget.Init(self, p)
end

function ArchivalPaperGrain:Render(nvg)
    local l = self:GetAbsoluteLayout()
    if not l or l.w <= 20 or l.h <= 20 then
        return
    end
    nvgSave(nvg)
    nvgIntersectScissor(nvg, l.x, l.y, l.w, l.h)
    -- 柔和四角手工纸微泛黄边缘
    nvgBeginPath(nvg)
    nvgRect(nvg, l.x, l.y, l.w, l.h)
    nvgFillPaint(nvg, nvgBoxGradient(nvg, l.x + 8, l.y + 8, l.w - 16, l.h - 16, 10, 34,
        nvgRGBA(178, 148, 108, 0), nvgRGBA(168, 138, 98, 42)))
    nvgFill(nvg)

    -- 细腻极淡手工纸横纹纤维（零视觉干扰，提升纸媒触感）
    nvgStrokeColor(nvg, nvgRGBA(146, 124, 96, 14))
    nvgStrokeWidth(nvg, 0.8)
    nvgBeginPath(nvg)
    local stepY = 18
    local yy = l.y + 12
    local endY = l.y + l.h - 8
    while yy < endY do
        nvgMoveTo(nvg, l.x + 12, yy)
        nvgLineTo(nvg, l.x + l.w - 12, yy)
        yy = yy + stepY
    end
    nvgStroke(nvg)
    nvgRestore(nvg)
end

-- ============================================================================
-- 公共构造器
-- ============================================================================

--- 创建 NPC 半身立绘 / 拍立得记忆相框 / 卡片胸像 / 圆形头像（480×720 真透明底精准适配）
---@param opts { id?: string, npcId?: string, portraitKey?: string, name?: string, role?: string, caption?: string, eraYear?: integer, tilt?: number, mood?: string, mode?: "stage"|"polaroid"|"bust"|"avatar", width?: number, height?: number, circle?: boolean, borderRadius?: number, showBorder?: boolean }
---@return Panel
function M.CreatePortrait(opts)
    M.Prewarm()
    local cfg = opts or {}
    local meta = M.GetNpcMeta(cfg.portraitKey or cfg.npcId, cfg.name)
    local mode = cfg.mode or (cfg.circle == true and "avatar" or "bust")
    local w = tonumber(cfg.width) or (mode == "avatar" and 48 or ((mode == "stage" or mode == "polaroid") and 210 or 120))
    local h = tonumber(cfg.height) or (mode == "avatar" and w or ((mode == "stage" or mode == "polaroid") and 300 or 150))
    local rad = (mode == "avatar") and math.floor(math.min(w, h) * 0.5) or (tonumber(cfg.borderRadius) or 12)
    local moodCol = M.MOOD_COLORS[tostring(cfg.mood or "neutral")] or meta.accent
    local rimCol = (cfg.mood ~= nil and cfg.mood ~= "" and cfg.mood ~= "neutral") and moodCol or meta.accent

    local imgPath = M.ResolveImageKey(cfg.portraitKey) or M.ResolveImageKey(meta.portraitKey)

    return UI.Panel({
        id = cfg.id,
        width = w,
        height = h,
        rotate = tonumber(cfg.tilt) or 0,
        flexShrink = 0,
        pointerEvents = "none",
        children = {
            PortraitCanvas({
                width = "100%",
                height = "100%",
                mode = mode,
                imagePath = imgPath,
                accent = rimCol,
                bgTop = meta.bgTop,
                bgBottom = meta.bgBottom,
                monogram = meta.monogram,
                name = cfg.name or meta.name,
                caption = cfg.caption or cfg.name or meta.name,
                subCaption = cfg.role or meta.role or "",
                eraYear = cfg.eraYear or 2015,
                borderRadius = rad,
                showBorder = cfg.showBorder ~= false,
            }),
        },
    })
end

--- 创建年代明信片横幅画框（优先外部 PNG，默认 6 大年代 NanoVG 电影绘景）
--- 使用 minHeight + 自适应高度与充足行间距，根治 after_01 明信片标签压字问题
---@param year number|nil
---@param opts? { id?: string, width?: number|string, height?: number|nil, minHeight?: number, gap?: number, paddingVertical?: number, borderRadius?: number, sceneStyle?: string, overlayChildren?: Widget[] }
---@return Panel
function M.CreateEraPostcard(year, opts)
    local cfg = opts or {}
    local pal = HUDTheme.GetEraPalette(year)
    local key = M.GetEraCardKey(year)
    local imgPath = (cfg.sceneStyle == nil) and M.ResolveImageKey(key) or nil
    local minH = tonumber(cfg.minHeight) or tonumber(cfg.height) or 98
    local rad = tonumber(cfg.borderRadius) or 10

    ---@type Widget[]
    local kids = {
        EraPostcardArt({
            year = year or 2015,
            sceneStyle = cfg.sceneStyle,
            imagePath = imgPath,
        }),
    }
    if type(cfg.overlayChildren) == "table" then
        for _, child in ipairs(cfg.overlayChildren) do
            table.insert(kids, child)
        end
    end

    ---@type PanelProps
    local panelProps = {
        id = cfg.id,
        width = cfg.width or "100%",
        minHeight = minH,
        borderRadius = rad,
        overflow = "hidden",
        borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 128 },
        borderWidth = 1,
        justifyContent = "flex-end",
        gap = tonumber(cfg.gap) or 5,
        paddingHorizontal = 12,
        paddingVertical = tonumber(cfg.paddingVertical) or 8,
        pointerEvents = "none",
        children = kids,
    }
    if cfg.height ~= nil and cfg.minHeight == nil then
        -- 若外部显式指定大高度（如序幕 256px 定格画幅），同步保留 height，但至少不低于 minH 防止文字叠压
        if tonumber(cfg.height) and tonumber(cfg.height) >= 120 then
            panelProps.height = tonumber(cfg.height)
        end
    end

    return UI.Panel(panelProps)
end

--- 创建朱砂火漆印章（优先读取 ui_wax_seal_stamp.png，默认 NanoVG 云纹沙漏火漆浮雕）
---@param opts? { id?: string, size?: number, text?: string, rotate?: number }
---@return Panel
function M.CreateWaxSeal(opts)
    local cfg = opts or {}
    local sz = tonumber(cfg.size) or 56
    local imgPath = M.ResolveImageKey("ui_wax_seal_stamp")
    if imgPath ~= nil then
        return UI.Panel({
            id = cfg.id,
            width = sz,
            height = sz,
            rotate = cfg.rotate or -8,
            backgroundImage = imgPath,
            backgroundFit = "contain",
            flexShrink = 0,
            pointerEvents = "none",
        })
    end
    return UI.Panel({
        id = cfg.id,
        width = sz,
        height = sz,
        rotate = cfg.rotate or -8,
        flexShrink = 0,
        pointerEvents = "none",
        children = {
            WaxSealSculpt({
                size = sz,
                color = HUDTheme.COLORS.stampRed,
            }),
        },
    })
end

--- 返回复古手工米纸质感叠层（优先读取 ui_paper_grain.png，默认 NanoVG 细腻暖纸纤维）
---@param opacity? number
---@return Panel
function M.CreatePaperGrainOverlay(opacity)
    local imgPath = M.ResolveImageKey("ui_paper_grain")
    if imgPath ~= nil then
        return UI.Panel({
            position = "absolute",
            left = 0,
            top = 0,
            width = "100%",
            height = "100%",
            backgroundImage = imgPath,
            backgroundFit = "cover",
            backgroundImageOpacity = opacity or 0.18,
            pointerEvents = "none",
        })
    end
    return UI.Panel({
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        pointerEvents = "none",
        children = { ArchivalPaperGrain({}) },
    })
end

return M
