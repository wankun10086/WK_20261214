-- ============================================================================
-- scripts/ui/modals/NarrativeTheaterModal.lua
-- 《如果当年》电影级宽银幕叙事剧场与时代分岔抉择控件
-- 视觉语言：温暖胶片暗房 × 电影宽银幕黑边 × 480×720 真透明半身立绘 × 蝴蝶效应回响条
-- 支持协议：
--   1. story-lead 共享 SceneTheaterSpec（多拍对话、左右立绘切换、情绪底光、内心独白、
--      逐字打字机、记忆回响徽章、抉择卡片、选后余韵 afterBeats）
--   2. 完美向下兼容 ContextModal:ShowEraChoice（保留 era_choice_opt_1..3 /
--      era_choice_preview_branch / era_choice_btn_confirm 两步确认）
--   3. 完美向下兼容 ContextModal:ShowDialogueModal（保留 dlg_opt_1..N / modal_btn_close）
--   4. Bot / 速通模式（MotionKit.IsFastMode）直达抉择态且打字机瞬出，零阻塞自动化测试
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local MotionKit = require("ui.MotionKit")
local VectorIcons = require("ui.VectorIcons")
local PortraitCatalog = require("ui.PortraitCatalog")
local ModalStack = require("ui.ModalStack")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class NarrativeTheaterModal
---@field root_ SafeAreaView
---@field backdrop_ Panel
---@field slot_ Panel
---@field inputBridge_ InputBridge|nil
---@field isOpen_ boolean
---@field mode_ string|nil
---@field allowEsc_ boolean
---@field onCloseCb_ fun()|nil
---@field activeUpdater_ fun(dt: number)|nil
local NarrativeTheaterModal = {}
NarrativeTheaterModal.__index = NarrativeTheaterModal

---@param inputBridge? InputBridge
---@return NarrativeTheaterModal
function NarrativeTheaterModal.New(inputBridge)
    local self = setmetatable({}, NarrativeTheaterModal)
    self:Init(inputBridge)
    return self
end

---@param inputBridge? InputBridge
function NarrativeTheaterModal:Init(inputBridge)
    self.inputBridge_ = inputBridge
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.onCloseCb_ = nil
    self.activeUpdater_ = nil

    self.slot_ = UI.Panel({
        id = "narrativeTheaterSlot",
        width = "100%",
        height = "100%",
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "box-none",
    })

    self.backdrop_ = UI.Panel({
        id = "narrativeTheaterBackdrop",
        width = "100%",
        height = "100%",
        backgroundColor = COLORS.overlayBackdrop,
        pointerEvents = "auto",
        children = { self.slot_ },
    })

    self.root_ = UI.SafeAreaView({
        id = "narrativeTheaterModalRoot",
        edges = "all",
        nativeMenuInset = true,
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        visible = false,
        pointerEvents = "box-none",
        children = { self.backdrop_ },
    })
end

---@return SafeAreaView
function NarrativeTheaterModal:GetWidget()
    return self.root_
end

---@return boolean
function NarrativeTheaterModal:IsOpen()
    return self.isOpen_
end

---@return string|nil
function NarrativeTheaterModal:GetMode()
    return self.mode_
end

---@return boolean
function NarrativeTheaterModal:CanCloseByEsc()
    return self.isOpen_ and (self.allowEsc_ ~= false)
end

---@param dt number
function NarrativeTheaterModal:Update(dt)
    if self.isOpen_ and type(self.activeUpdater_) == "function" then
        self.activeUpdater_(dt)
    end
end

---@param invokeCb? boolean
function NarrativeTheaterModal:Close(invokeCb)
    if not self.isOpen_ then
        return
    end
    local cb = self.onCloseCb_
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.onCloseCb_ = nil
    self.activeUpdater_ = nil
    self.slot_:ClearChildren()
    self.root_:SetVisible(false)
    ModalStack.GetDefault():Pop("narrative_theater")
    if self.inputBridge_ then
        if type(self.inputBridge_.ReleaseModalLock) == "function" then
            self.inputBridge_:ReleaseModalLock("narrative_theater")
        else
            self.inputBridge_:SetModalOpen(false)
        end
    end
    if invokeCb ~= false and type(cb) == "function" then
        cb()
    end
end

-- ============================================================================
-- 核心可嵌入宽银幕剧场构建器（供独立窗口与 ContextModal 队列共用）
-- ============================================================================

---@param tone any
---@return string
local function normalizeTone(tone)
    local t = tostring(tone or "amber")
    if t == "gold" then
        return "amber"
    end
    return t
end

--- 判断标签是否属于数值剧透（如 "+¥15,000"、"声望+15"、"心态-8"、"PMF+20%"、"永久客单+15%"）
---@param text string
---@return boolean
local function isNumericSpoilerTag(text)
    if type(text) ~= "string" or text == "" then
        return false
    end
    local norm = HUDTheme.SafeText(text)
    if string.find(norm, "[+-]%s*¥?%d") ~= nil then
        return true
    end
    if string.find(norm, "^[+-]?¥%d") ~= nil then
        return true
    end
    return false
end

local VOICE_PREFIXES = {
    "2026残响：",
    "2026残响:",
    "2026记忆幽灵：",
    "2026记忆幽灵:",
    "现实算盘精：",
    "现实算盘精:",
    "现实算盘：",
    "现实算盘:",
    "22岁少年气：",
    "22岁少年气:",
    "少年气：",
    "少年气:",
}

---@param raw string
---@return string
local function stripVoicePrefix(raw)
    local s = tostring(raw or "")
    for _, pref in ipairs(VOICE_PREFIXES) do
        local plen = #pref
        if #s >= plen and string.sub(s, 1, plen) == pref then
            s = string.sub(s, plen + 1)
            break
        end
    end
    -- 仅剥离首部 ASCII 水平空白（不用 %s+ 避免任何多字节误伤）
    s = string.gsub(s, "^[ \t]+", "")
    return s
end

--- 截断单行脑内声音微徽章（按 UTF-8 首字节安全步进，并彻底剔除任何非法残留续字节确保 NanoVG 完整渲染）
---@param raw string
---@param maxChars integer
---@return string
local function clampMicroThought(raw, maxChars)
    local clean = HUDTheme.SafeWrapText(raw)
    local parts = {}
    local count = 0
    local pos = 1
    local len = #clean
    while pos <= len do
        local b = string.byte(clean, pos) or 0
        local charLen = 1
        if b >= 240 then
            charLen = 4
        elseif b >= 224 then
            charLen = 3
        elseif b >= 192 then
            charLen = 2
        elseif b >= 128 then
            -- 显式剔除残留孤立 UTF-8 续字节（不进入输出串，防止 NanoVG 整段拒渲染）
            pos = pos + 1
            charLen = 0
        end
        if charLen > 0 then
            if pos + charLen - 1 > len then
                break
            end
            -- 校验多字节后续字节确为合法 UTF-8 续字节 (128..191)
            local valid = true
            for k = 1, charLen - 1 do
                local cb = string.byte(clean, pos + k) or 0
                if cb < 128 or cb > 191 then
                    valid = false
                    break
                end
            end
            if not valid then
                pos = pos + 1
            else
                count = count + 1
                if count > maxChars then
                    table.insert(parts, "…")
                    break
                end
                table.insert(parts, string.sub(clean, pos, pos + charLen - 1))
                pos = pos + charLen
            end
        end
    end
    return table.concat(parts)
end

--- 解析 3 声部脑内微徽章视觉配色（youth 钨丝琥珀金 / calc 冷静钛青 / ghost 幽微紫 / ghost_dead 雪花灰信号中断）
---@param beat table
---@param eraYear integer
---@return { tag: string, icon: string, bg: RGBAColor, border: RGBAColor, tagColor: RGBAColor, textColor: RGBAColor, fallbackText: string }
local function resolveInnerVoiceStyle(beat, eraYear)
    local rawKind = tostring(beat.voiceKind or beat.innerVoiceKind or beat.voice_kind or "")
    local rawTag = HUDTheme.CleanTagText(beat.voiceSpeakerTag or beat.innerVoiceTag or beat.voiceLabel or "")
    local thought = tostring(beat.innerThought or "")

    if beat.voiceSignalLost == true then
        rawKind = "ghost_dead"
    end
    if rawKind == "" then
        if string.find(thought, "信号中断", 1, true) ~= nil or string.find(rawTag, "中断", 1, true) ~= nil then
            rawKind = "ghost_dead"
        elseif string.find(thought, "2026", 1, true) ~= nil or string.find(rawTag, "幽灵", 1, true) ~= nil or string.find(rawTag, "残响", 1, true) ~= nil then
            rawKind = (eraYear >= 2027) and "ghost_dead" or "ghost"
        elseif string.find(thought, "算盘", 1, true) ~= nil or string.find(rawTag, "算盘", 1, true) ~= nil then
            rawKind = "calc"
        elseif string.find(thought, "少年", 1, true) ~= nil or string.find(rawTag, "少年", 1, true) ~= nil then
            rawKind = "youth"
        end
    end
    if rawKind == "ghost" and eraYear >= 2027 then
        rawKind = "ghost_dead"
    end

    if rawKind == "ghost_dead" then
        return {
            tag = "2026残响 · 信号中断",
            icon = "warning",
            bg = { 30, 32, 36, 236 },
            border = { 138, 144, 154, 186 },
            tagColor = { 178, 184, 194, 245 },
            textColor = { 148, 154, 164, 235 },
            fallbackText = "2027 未知海域 · 记忆信号已失联",
        }
    elseif rawKind == "calc" then
        return {
            tag = rawTag ~= "" and rawTag or "现实算盘精",
            icon = "coin",
            bg = { 16, 30, 42, 236 },
            border = { 73, 184, 232, 186 },
            tagColor = COLORS.techBlue,
            textColor = { 196, 236, 252, 255 },
            fallbackText = "",
        }
    elseif rawKind == "ghost" then
        return {
            tag = rawTag ~= "" and rawTag or "2026记忆幽灵",
            icon = "sparkle",
            bg = { 30, 22, 44, 236 },
            border = { 174, 142, 238, 186 },
            tagColor = COLORS.eraPurple,
            textColor = { 228, 214, 255, 255 },
            fallbackText = "",
        }
    end
    return {
        tag = rawTag ~= "" and rawTag or "22岁少年气",
        icon = "flame",
        bg = { 36, 24, 14, 236 },
        border = { 242, 169, 73, 186 },
        tagColor = COLORS.warmOrange,
        textColor = COLORS.textGold,
        fallbackText = "",
    }
end

---@param spec table SceneTheaterSpec
---@param opts? { rootId?: string, optionIdPrefix?: string, twoStepConfirm?: boolean, showCloseBtn?: boolean, allowSkip?: boolean, onPickChoice?: fun(choice: table, result: table), onFinishScene?: fun(result: table), onClose?: fun(), onBackdropModeChange?: fun(transparent3D: boolean) }
---@return { widget: Panel, update: fun(dt: number), allowEsc: boolean, isTransparent3D: boolean }
function NarrativeTheaterModal.BuildEmbeddedTheater(spec, opts)
    local sp = type(spec) == "table" and spec or {}
    local cfg = opts or {}

    local eraYear = math.floor(tonumber(sp.eraYear) or 2015)
    local pal = HUDTheme.GetEraPalette(eraYear)
    local kind = tostring(sp.kind or "main_beat")
    local fastMode = MotionKit.IsFastMode(sp.fastStoryMode == true)
    local beats = type(sp.beats) == "table" and sp.beats or {}
    local choices = type(sp.choices) == "table" and sp.choices or {}
    local callbackBadges = type(sp.callbackBadges) == "table" and sp.callbackBadges or {}
    local twoStepConfirm = (cfg.twoStepConfirm == true)
    local optPrefix = tostring(cfg.optionIdPrefix or (twoStepConfirm and "era_choice_opt_" or "theater_choice_"))
    local rootId = tostring(cfg.rootId or "modalNarrativeTheater")
    local allowEsc = (cfg.showCloseBtn == true) and (not twoStepConfirm)

    -- 根据年代自动推导默认氛围
    local atm = sp.atmosphere
    if type(atm) ~= "string" or atm == "" then
        if eraYear >= 2030 then
            atm = "future_dawn"
        elseif eraYear >= 2023 then
            atm = "cold_office"
        elseif eraYear >= 2020 then
            atm = "rain_night"
        elseif eraYear >= 2018 then
            atm = "neon_rush"
        else
            atm = "warm_dusk"
        end
    end

    -- 解析初始阶段：若有抉择且处于自动化快进模式，则直接落在抉择界面，确保脚本零额外点击阻塞
    local hasBeats = #beats > 0
    local hasChoices = #choices > 0
    local initialPhase = "beats"
    if (not hasBeats) and hasChoices then
        initialPhase = "choices"
    elseif fastMode and hasChoices then
        initialPhase = "choices"
    end

    local session = {
        phase = initialPhase, -- "beats" | "choices" | "after_beats"
        beatList = beats,
        beatIdx = 1,
        typewriter = nil, ---@type Typewriter|nil
        dialogueLabel = nil, ---@type Label|nil
        continueHintLabel = nil, ---@type Label|nil
        pickedChoice = nil, ---@type table|nil
        selectedIdx = nil, ---@type integer|nil
        leftSpeaker = nil, ---@type table|nil
        rightSpeaker = nil, ---@type table|nil
        centerSpeaker = nil, ---@type table|nil
        completed = false,
    }

    -- 若初始直接跳过前置 beats 进入 choices，先扫描一次 beats 提取主要人物立绘以便抉择舞台依然饱满有角色陪伴
    if initialPhase == "choices" and hasBeats then
        for _, b in ipairs(beats) do
            if type(b) == "table" and b.isNarration ~= true and (b.speakerId or b.portraitKey or b.speakerName) then
                local side = tostring(b.side or "left")
                if side == "right" then
                    session.rightSpeaker = b
                elseif side == "center" then
                    session.centerSpeaker = b
                else
                    session.leftSpeaker = b
                end
            end
        end
    end

    local atmLayer = VectorIcons.EraAtmosphereLayer({ atmosphere = atm })
    local vigTok = HUDTheme.GetEraVignetteToken(eraYear)
    local cinemaVignette = VectorIcons.FilmVignette({
        edgeAlpha = vigTok.edgeAlpha,
        edgeColor = vigTok.edgeColor,
        tintColor = vigTok.tintColor,
        topBand = 78,
        bottomBand = 160,
        accentColor = pal.accent,
        visible = false,
    })
    local theaterPanel = nil ---@type Panel|nil
    local lastTransparent3D = false

    local function applyFrameVisualMode(isTransparent3D)
        lastTransparent3D = isTransparent3D == true
        atmLayer:SetVisible(not lastTransparent3D)
        cinemaVignette:SetVisible(lastTransparent3D)
        if theaterPanel ~= nil then
            if lastTransparent3D then
                theaterPanel.props.backgroundColor = COLORS.transparent
                theaterPanel.props.borderWidth = 0
                theaterPanel.props.borderRadius = 0
                theaterPanel.props.boxShadow = false
                theaterPanel:SetStyle({
                    width = "100%",
                    maxWidth = "100%",
                    height = "100%",
                    maxHeight = "100%",
                })
            else
                theaterPanel.props.backgroundColor = { 16, 14, 13, 246 }
                theaterPanel.props.borderWidth = 1
                theaterPanel.props.borderRadius = 16
                theaterPanel.props.boxShadow = HUDTheme.SHADOW.MODAL
                theaterPanel:SetStyle({
                    width = 860,
                    maxWidth = "96%",
                    height = 626,
                    maxHeight = "95%",
                })
            end
        end
        if type(cfg.onBackdropModeChange) == "function" then
            cfg.onBackdropModeChange(lastTransparent3D)
        end
    end

    local contentSlot = UI.Panel({
        width = "100%",
        flexGrow = 1,
        flexShrink = 1,
        flexBasis = 0,
        minHeight = 0,
        justifyContent = "space-between",
        pointerEvents = "box-none",
    })

    local finishScene = function()
        if session.completed then
            return
        end
        session.completed = true
        local res = {
            sceneId = sp.id,
            kind = kind,
            choice = session.pickedChoice,
            choiceId = session.pickedChoice and session.pickedChoice.id or nil,
        }
        if type(cfg.onFinishScene) == "function" then
            cfg.onFinishScene(res)
        elseif type(cfg.onClose) == "function" then
            cfg.onClose()
        end
    end

    ---@type fun()
    local renderCurrentPhase

    local skipBtnPanel = nil ---@type Panel|nil
    local skipBtnLbl = nil ---@type Label|nil

    local function syncTopSkipButton()
        if skipBtnPanel == nil or skipBtnLbl == nil then
            return
        end
        local showSkip = (cfg.allowSkip ~= false) and (session.phase == "beats" or session.phase == "after_beats")
        skipBtnPanel:SetVisible(showSkip)
        if showSkip then
            skipBtnLbl:SetText((session.phase == "beats" and hasChoices) and "跳过至抉择" or "跳过演出")
        end
    end

    -- 构造顶部电影胶片时间码栏（含章节、地点、年代色点、跳过/关闭）
    local function buildTopFilmBar()
        local chap = HUDTheme.CleanTagText(sp.chapterTag or string.format("%d · 时代剧场", eraYear))
        local locParts = {}
        if type(sp.location) == "string" and sp.location ~= "" then
            table.insert(locParts, HUDTheme.SafeText(sp.location))
        end
        if type(sp.timeTag) == "string" and sp.timeTag ~= "" then
            table.insert(locParts, HUDTheme.SafeText(sp.timeTag))
        end
        local locLine = #locParts > 0 and table.concat(locParts, " · ") or pal.label

        ---@type Widget[]
        local rightBtns = {}
        if cfg.allowSkip ~= false then
            skipBtnLbl = HUDTheme.Text({
                text = (session.phase == "beats" and hasChoices) and "跳过至抉择" or "跳过演出",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.textSecondary,
                pointerEvents = "none",
            })
            skipBtnPanel = UI.Panel({
                id = "theater_btn_skip",
                minHeight = 44,
                minWidth = 76,
                paddingHorizontal = 12,
                borderRadius = 9,
                backgroundColor = { 44, 38, 32, 212 },
                borderColor = COLORS.glassBorderStrong,
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                visible = (session.phase == "beats" or session.phase == "after_beats"),
                pointerEvents = "auto",
                onClick = function()
                    if session.phase == "beats" and hasChoices then
                        -- 补扫未播完的立绘，平滑转入抉择态
                        for i = session.beatIdx, #beats do
                            local b = beats[i]
                            if type(b) == "table" and b.isNarration ~= true and (b.speakerId or b.portraitKey or b.speakerName) then
                                local side = tostring(b.side or "left")
                                if side == "right" then
                                    session.rightSpeaker = b
                                elseif side == "center" then
                                    session.centerSpeaker = b
                                else
                                    session.leftSpeaker = b
                                end
                            end
                        end
                        session.phase = "choices"
                        session.typewriter = nil
                        renderCurrentPhase()
                    else
                        finishScene()
                    end
                end,
                children = { skipBtnLbl },
            })
            table.insert(rightBtns, skipBtnPanel)
        end

        if cfg.showCloseBtn == true then
            table.insert(rightBtns, HUDTheme.CloseButton("modal_btn_close", function()
                if type(cfg.onClose) == "function" then
                    cfg.onClose()
                end
            end, { text = "暂离" }))
        end

        return UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 18,
            paddingVertical = 6,
            backgroundColor = COLORS.letterbox,
            borderBottomWidth = 1,
            borderBottomColor = { pal.accent[1], pal.accent[2], pal.accent[3], 92 },
            flexDirection = "row",
            alignItems = "center",
            justifyContent = "space-between",
            gap = 10,
            children = {
                UI.Panel({
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    flexGrow = 1,
                    flexShrink = 1,
                    pointerEvents = "none",
                    children = {
                        UI.Panel({
                            width = 8,
                            height = 8,
                            borderRadius = 4,
                            backgroundColor = pal.accent,
                            flexShrink = 0,
                        }),
                        HUDTheme.TagBadge(chap, kind == "era_choice" and "purple" or "amber"),
                        HUDTheme.Text({
                            text = locLine,
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontColor = COLORS.textSecondary,
                            flexShrink = 1,
                        }),
                    },
                }),
                UI.Panel({
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    flexShrink = 0,
                    children = rightBtns,
                }),
            },
        })
    end

    -- 构造「蝴蝶效应 · 记忆回响」顶带（当过去的选择触发了当前剧情回调时浮现）
    local function buildCallbackRibbon()
        if #callbackBadges == 0 then
            return nil
        end
        ---@type Widget[]
        local chips = {
            VectorIcons.Icon("sparkle", { size = 13, color = COLORS.warmAmber }),
            HUDTheme.Text({
                text = "记忆回响",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.warmAmber,
            }),
        }
        for i = 1, math.min(3, #callbackBadges) do
            local cb = callbackBadges[i]
            local label = type(cb) == "table" and (cb.tag or cb.label or cb.flagId) or tostring(cb)
            if type(label) == "string" and label ~= "" then
                table.insert(chips, HUDTheme.TagBadge(label, "amber"))
            end
        end
        return UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 18,
            paddingVertical = 5,
            backgroundColor = { 42, 31, 18, 206 },
            borderBottomWidth = 1,
            borderBottomColor = { 245, 201, 114, 72 },
            flexDirection = "row",
            flexWrap = "wrap",
            alignItems = "center",
            gap = 7,
            pointerEvents = "none",
            children = chips,
        })
    end

    -- 渲染单拍对话态（立绘舞台 + 底部暗房逐字台词条 + 内心独白）
    local function renderBeatsView()
        local list = session.beatList
        local beat = list[session.beatIdx]
        if type(beat) ~= "table" then
            if session.phase == "beats" and hasChoices then
                session.phase = "choices"
                renderCurrentPhase()
            else
                finishScene()
            end
            return
        end

        local isNarration = (beat.isNarration == true) or (beat.speakerName == nil and beat.speakerId == nil and beat.portraitKey == nil)
        local activeSide = tostring(beat.side or "left")

        -- 刷新舞台左右/居中立绘记录
        if not isNarration then
            if activeSide == "right" then
                session.rightSpeaker = beat
                session.centerSpeaker = nil
            elseif activeSide == "center" then
                session.centerSpeaker = beat
            else
                session.leftSpeaker = beat
                session.centerSpeaker = nil
            end
        end

        local fullText = HUDTheme.SafeWrapText(beat.text or "")
        local tw = MotionKit.NewTypewriter(fullText, {
            charsPerSec = 38,
            instant = fastMode,
        })
        session.typewriter = tw

        local hasMoreInList = (session.beatIdx < #list)
        local isLastBeforeChoices = (session.phase == "beats") and (not hasMoreInList) and hasChoices
        local doneCueText = isLastBeforeChoices and "进入抉择 ›" or (hasMoreInList and "点击继续 ›" or "收束本幕 ›")

        local dlgLbl = HUDTheme.MultilineLabel({
            id = "theater_dialogue_text",
            text = tw:GetVisibleText(),
            fontSize = FONT_SIZE.BODY,
            fontColor = isNarration and COLORS.textGold or COLORS.text,
            width = "100%",
            lineHeight = 1.48,
            pointerEvents = "none",
        })
        session.dialogueLabel = dlgLbl

        local cueLbl = HUDTheme.Text({
            id = "theater_continue_cue",
            text = tw:IsDone() and doneCueText or "点击瞬出全文",
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = tw:IsDone() and pal.accent or COLORS.textMuted,
            pointerEvents = "none",
        })
        session.continueHintLabel = cueLbl

        -- 1. 舞台半身立绘层：
        --    - 纯旁白/序幕：居中暗房电影定格画幅
        --    - 常规 NPC 剧场：上 66% 全透展示实时 3D 过肩街区 + 2.35:1 电影黑边 + 自然贴边透明立绘微呼吸
        local stageChildren = {}
        local leftWrap, rightWrap, centerWrap = nil, nil, nil
        local noSpeakersOnStage = isNarration and (session.leftSpeaker == nil) and (session.rightSpeaker == nil) and (session.centerSpeaker == nil)
        local useTransparent3D = not noSpeakersOnStage
        applyFrameVisualMode(useTransparent3D)

        if noSpeakersOnStage then
            local styleKey = (kind == "prologue" or atm == "cold_office") and "cold_office_2026" or nil
            local timeStampStr = HUDTheme.SafeText(sp.timeTag or (tostring(eraYear) .. " · 时代纪实"))
            local locStampStr = HUDTheme.SafeText(sp.location or pal.label)
            local cinemaStill = PortraitCatalog.CreateEraPostcard(eraYear, {
                width = "100%",
                height = 258,
                borderRadius = 12,
                sceneStyle = styleKey,
                overlayChildren = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        justifyContent = "space-between",
                        alignItems = "flex-end",
                        gap = 8,
                        children = {
                            UI.Panel({
                                gap = 4,
                                children = {
                                    HUDTheme.TagBadge(kind == "prologue" and "记忆倒带 · 胶片定格" or "时代幕间画面", "amber"),
                                    HUDTheme.Text({
                                        text = locStampStr,
                                        fontSize = FONT_SIZE.TITLE,
                                        fontWeight = "bold",
                                        fontColor = COLORS.text,
                                    }),
                                },
                            }),
                            HUDTheme.Text({
                                text = timeStampStr,
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                        },
                    }),
                },
            })
            table.insert(stageChildren, UI.Panel({
                width = "100%",
                height = "100%",
                paddingHorizontal = 32,
                paddingVertical = 14,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "none",
                children = { cinemaStill },
            }))
        elseif session.centerSpeaker ~= nil and isNarration == false and activeSide == "center" then
            local cs = session.centerSpeaker
            centerWrap = PortraitCatalog.CreatePortrait({
                npcId = cs.speakerId,
                portraitKey = cs.portraitKey,
                name = cs.speakerName,
                role = cs.role,
                eraYear = eraYear,
                tilt = 0,
                mood = cs.mood or "neutral",
                mode = "polaroid",
                width = 218,
                height = 304,
            })
            MotionKit.FocusPortrait(centerWrap, true, fastMode)
            MotionKit.BreathePortrait(centerWrap, { fast = fastMode })
            table.insert(stageChildren, UI.Panel({
                width = "100%",
                height = "100%",
                flexDirection = "row",
                justifyContent = "center",
                alignItems = "flex-end",
                pointerEvents = "none",
                children = { centerWrap },
            }))
        else
            local leftSlotChildren = {}
            if session.leftSpeaker ~= nil then
                local ls = session.leftSpeaker
                local isLeftActive = (not isNarration) and (activeSide == "left")
                leftWrap = PortraitCatalog.CreatePortrait({
                    npcId = ls.speakerId,
                    portraitKey = ls.portraitKey,
                    name = ls.speakerName,
                    role = ls.role,
                    eraYear = eraYear,
                    tilt = -2.4,
                    mood = isLeftActive and (beat.mood or ls.mood) or ls.mood,
                    mode = "polaroid",
                    width = 216,
                    height = 300,
                })
                MotionKit.FocusPortrait(leftWrap, isLeftActive, fastMode)
                if isLeftActive then
                    MotionKit.BreathePortrait(leftWrap, { fast = fastMode })
                end
                table.insert(leftSlotChildren, leftWrap)
            end

            local rightSlotChildren = {}
            if session.rightSpeaker ~= nil then
                local rs = session.rightSpeaker
                local isRightActive = (not isNarration) and (activeSide == "right")
                rightWrap = PortraitCatalog.CreatePortrait({
                    npcId = rs.speakerId,
                    portraitKey = rs.portraitKey,
                    name = rs.speakerName,
                    role = rs.role,
                    eraYear = eraYear,
                    tilt = 2.4,
                    mood = isRightActive and (beat.mood or rs.mood) or rs.mood,
                    mode = "polaroid",
                    width = 216,
                    height = 300,
                })
                MotionKit.FocusPortrait(rightWrap, isRightActive, fastMode)
                if isRightActive then
                    MotionKit.BreathePortrait(rightWrap, { fast = fastMode })
                end
                table.insert(rightSlotChildren, rightWrap)
            end

            table.insert(stageChildren, UI.Panel({
                width = "100%",
                height = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "flex-end",
                paddingHorizontal = 56,
                pointerEvents = "none",
                children = {
                    UI.Panel({
                        width = 224,
                        height = "100%",
                        justifyContent = "flex-end",
                        alignItems = "center",
                        pointerEvents = "none",
                        children = leftSlotChildren,
                    }),
                    UI.Panel({
                        width = 224,
                        height = "100%",
                        justifyContent = "flex-end",
                        alignItems = "center",
                        pointerEvents = "none",
                        children = rightSlotChildren,
                    }),
                },
            }))
        end

        local stagePanel = UI.Panel({
            width = "100%",
            flexGrow = 1,
            flexShrink = 1,
            flexBasis = 0,
            minHeight = 140,
            justifyContent = "flex-end",
            pointerEvents = "none",
            children = stageChildren,
        })

        -- 2. 底部胶片暗房台词条（点击整栏推进或补全打字机）
        local meta = (not isNarration) and PortraitCatalog.GetNpcMeta(beat.portraitKey or beat.speakerId, beat.speakerName) or nil
        local speakerName = isNarration and "时代旁白" or HUDTheme.SafeText(beat.speakerName or (meta and meta.name) or "街区老友")
        local speakerRole = (not isNarration) and HUDTheme.SafeText(beat.role or (meta and meta.role) or "") or ""
        local speakerAccent = isNarration and pal.accent or ((meta and meta.accent) or pal.accent)

        ---@type Widget[]
        local nameRowKids = {
            UI.Panel({
                width = 4,
                height = 16,
                borderRadius = 2,
                backgroundColor = speakerAccent,
                flexShrink = 0,
            }),
            HUDTheme.Text({
                text = speakerName,
                fontSize = FONT_SIZE.TITLE,
                fontWeight = "bold",
                fontColor = isNarration and COLORS.textGold or speakerAccent,
            }),
        }
        if speakerRole ~= "" then
            table.insert(nameRowKids, HUDTheme.Text({
                text = "· " .. speakerRole,
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.textMuted,
            }))
        end
        table.insert(nameRowKids, UI.Spacer())
        table.insert(nameRowKids, HUDTheme.Text({
            text = string.format("%02d / %02d", session.beatIdx, #list),
            fontSize = FONT_SIZE.TINY,
            fontColor = COLORS.textMuted,
        }))

        ---@type Widget[]
        local barChildren = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 7,
                pointerEvents = "none",
                children = nameRowKids,
            }),
            dlgLbl,
        }

        local microThoughtBadge = nil ---@type Widget|nil
        local hasThoughtText = (type(beat.innerThought) == "string" and beat.innerThought ~= "")
        local isGhostDead = (beat.voiceSignalLost == true) or (beat.voiceKind == "ghost_dead") or (beat.innerVoiceKind == "ghost_dead")
        if hasThoughtText or isGhostDead then
            -- 最多 1 枚 <=22 字 3 声部着色脑内微徽章，绝对定位于舞台左下（绝不顶起立绘）
            local vStyle = resolveInnerVoiceStyle(beat, eraYear)
            local rawThought = hasThoughtText and stripVoicePrefix(beat.innerThought) or ""
            local displayThought = (rawThought ~= "") and clampMicroThought(rawThought, 22) or vStyle.fallbackText
            microThoughtBadge = UI.Panel({
                id = "theater_inner_voice_badge",
                position = "absolute",
                left = useTransparent3D and "8%" or 24,
                bottom = 8,
                maxWidth = "66%",
                paddingHorizontal = 11,
                paddingVertical = 5,
                gap = 6,
                borderRadius = 999,
                backgroundColor = vStyle.bg,
                borderColor = vStyle.border,
                borderWidth = 1,
                flexDirection = "row",
                alignItems = "center",
                pointerEvents = "none",
                children = {
                    VectorIcons.Icon(vStyle.icon, { size = 12, color = vStyle.tagColor }),
                    HUDTheme.Text({
                        text = vStyle.tag,
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = vStyle.tagColor,
                        flexShrink = 0,
                    }),
                    HUDTheme.Text({
                        text = displayThought,
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontColor = vStyle.textColor,
                        flexShrink = 1,
                    }),
                },
            })
            stagePanel:AddChild(microThoughtBadge)
        end

        table.insert(barChildren, UI.Panel({
            width = "100%",
            flexDirection = "row",
            justifyContent = "flex-end",
            alignItems = "center",
            paddingTop = 2,
            pointerEvents = "none",
            children = { cueLbl },
        }))

        local advanceAction = function()
            if session.typewriter ~= nil and (not session.typewriter:IsDone()) then
                local full = session.typewriter:Finish()
                if session.dialogueLabel ~= nil then
                    session.dialogueLabel:SetText(full)
                end
                if session.continueHintLabel ~= nil then
                    session.continueHintLabel:SetText(doneCueText)
                    session.continueHintLabel.props.fontColor = pal.accent
                end
                return
            end
            if session.beatIdx < #session.beatList then
                session.beatIdx = session.beatIdx + 1
                renderCurrentPhase()
            elseif session.phase == "beats" and hasChoices then
                session.phase = "choices"
                session.typewriter = nil
                renderCurrentPhase()
            else
                finishScene()
            end
        end

        local dialogueBar = UI.Panel({
            id = "theater_dialogue_bar",
            width = useTransparent3D and "84%" or "100%",
            maxWidth = 960,
            minHeight = 132,
            paddingHorizontal = 24,
            paddingVertical = 14,
            gap = 7,
            borderRadius = 14,
            backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
            borderColor = { speakerAccent[1], speakerAccent[2], speakerAccent[3], 152 },
            borderWidth = 1,
            borderTopWidth = 2,
            borderTopColor = speakerAccent,
            boxShadow = HUDTheme.SHADOW.MODAL,
            pointerEvents = "auto",
            onClick = advanceAction,
            children = barChildren,
        })

        -- 立绘下沿微嵌入台词框上沿 6px，彻底消灭 s1_04 悬空断腰感
        stagePanel.props.marginBottom = useTransparent3D and -6 or 0

        local dialogueWrap = UI.Panel({
            width = "100%",
            flexShrink = 0,
            alignItems = "center",
            paddingHorizontal = useTransparent3D and 16 or 24,
            paddingBottom = 14,
            pointerEvents = "box-none",
            children = { dialogueBar },
        })

        -- 透明 3D 宽银幕下点击上半舞台也可推进对白，不漏点击到 3D
        stagePanel.props.pointerEvents = "auto"
        stagePanel.props.onClick = advanceAction

        MotionKit.EnterSlideUp(dialogueBar, { duration = 0.22, offsetY = 14, fast = fastMode })

        contentSlot:AddChild(stagePanel)
        contentSlot:AddChild(dialogueWrap)
    end

    -- 渲染抉择态（支持两步预览确认 era_choice 与一步直选 dialogue/scene_theater；隐藏数值剧透胶囊汤）
    local function renderChoicesView()
        applyFrameVisualMode(false)
        session.typewriter = nil
        session.dialogueLabel = nil
        session.continueHintLabel = nil

        local lastBeat = #beats > 0 and beats[#beats] or nil
        local featuredSpeaker = session.leftSpeaker or session.rightSpeaker or session.centerSpeaker or lastBeat
        local hasPortrait = type(featuredSpeaker) == "table" and featuredSpeaker.isNarration ~= true
            and (featuredSpeaker.speakerId or featuredSpeaker.portraitKey or featuredSpeaker.speakerName)

        local promptText = HUDTheme.SafeWrapText(sp.choicePrompt or (lastBeat and lastBeat.text) or "这一刻，你决定走向哪一条平行人生？")
        local headlineTitle = HUDTheme.SafeText(sp.title or (kind == "era_choice" and "时代分岔路" or "做出你的回应"))

        -- 顶部情境语境条（慷慨 64×80 胸像替代 48px 小邮票 + 抉择标题 + 引言）
        ---@type Widget[]
        local ctxRowKids = {}
        if hasPortrait then
            table.insert(ctxRowKids, PortraitCatalog.CreatePortrait({
                npcId = featuredSpeaker.speakerId,
                portraitKey = featuredSpeaker.portraitKey,
                name = featuredSpeaker.speakerName,
                mood = featuredSpeaker.mood or "warm",
                mode = "bust",
                width = 64,
                height = 80,
                borderRadius = 10,
            }))
        end
        table.insert(ctxRowKids, UI.Panel({
            flexGrow = 1,
            flexShrink = 1,
            gap = 2,
            pointerEvents = "none",
            children = {
                HUDTheme.Text({
                    text = headlineTitle,
                    fontSize = FONT_SIZE.HEADLINE,
                    fontWeight = "bold",
                    fontColor = COLORS.textGold,
                }),
                HUDTheme.MultilineLabel({
                    text = promptText,
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.text,
                    width = "100%",
                    lineHeight = 1.32,
                }),
            },
        }))

        local contextHeader = UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 13,
            paddingVertical = 7,
            borderRadius = 11,
            backgroundColor = { 28, 23, 20, 224 },
            borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 116 },
            borderWidth = 1,
            flexDirection = "row",
            alignItems = "center",
            gap = 10,
            children = ctxRowKids,
        })

        -- 执行抉择后的流转（若有 afterBeats 且非快进则播余韵，否则直接触发回调结束）
        local commitChoice = function(choice)
            if choice == nil then
                return
            end
            session.pickedChoice = choice
            local res = {
                sceneId = sp.id,
                kind = kind,
                choice = choice,
                choiceId = choice.id,
            }
            if type(cfg.onPickChoice) == "function" then
                cfg.onPickChoice(choice, res)
            end
            local afterList = type(choice.afterBeats) == "table" and choice.afterBeats or nil
            if afterList ~= nil and #afterList > 0 and (not fastMode) then
                session.phase = "after_beats"
                session.beatList = afterList
                session.beatIdx = 1
                renderCurrentPhase()
            else
                finishScene()
            end
        end

        -- 若启用两步确认（era_choice 专用），构造底部预览条 + era_choice_btn_confirm
        local previewTitleLbl = nil
        local previewBranchLbl = nil
        local confirmBtn = nil
        local confirmBtnLbl = nil
        ---@type Panel[]
        local cardPanels = {}
        ---@type Label[]
        local cardBadgeLabels = {}
        ---@type Panel[]
        local cardBadgeBoxes = {}

        if twoStepConfirm then
            previewTitleLbl = HUDTheme.Text({
                text = "点击上方任意一条时代路线查看持久分支影响",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.textSecondary,
                pointerEvents = "none",
            })
            previewBranchLbl = HUDTheme.MultilineLabel({
                id = "era_choice_preview_branch",
                text = "",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.techBlue,
                width = "100%",
                visible = false,
                pointerEvents = "none",
            })
            confirmBtnLbl = HUDTheme.Text({
                text = "请先选择一条路线",
                fontSize = FONT_SIZE.SUBTITLE,
                fontWeight = "bold",
                fontColor = COLORS.textMuted,
                pointerEvents = "none",
            })
            confirmBtn = UI.Panel({
                id = "era_choice_btn_confirm",
                width = "100%",
                minHeight = 46,
                paddingHorizontal = 16,
                paddingVertical = 10,
                borderRadius = 11,
                backgroundColor = { 38, 33, 29, 200 },
                borderColor = COLORS.glassBorder,
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "none",
                onClick = function()
                    if session.selectedIdx ~= nil then
                        commitChoice(choices[session.selectedIdx])
                    end
                end,
                children = { confirmBtnLbl },
            })
        end

        local function selectTwoStep(newIdx)
            session.selectedIdx = newIdx
            for i = 1, #cardPanels do
                local isSel = (i == session.selectedIdx)
                local p = cardPanels[i]
                p.props.backgroundColor = isSel and { 46, 36, 26, 242 } or COLORS.glassCard
                p.props.borderColor = isSel and pal.accent or COLORS.glassBorderStrong
                p.props.borderWidth = isSel and 2 or 1
                p.props.borderLeftWidth = isSel and 4 or 3
                p.props.borderLeftColor = isSel and pal.accent or COLORS.glassBorderStrong
                if cardBadgeLabels[i] then
                    cardBadgeLabels[i]:SetText(isSel and "已选中" or "点击预览")
                    cardBadgeLabels[i].props.fontColor = isSel and pal.accent or COLORS.techBlue
                end
                if cardBadgeBoxes[i] then
                    cardBadgeBoxes[i].props.borderColor = isSel and pal.accent or COLORS.techBlue
                    cardBadgeBoxes[i].props.backgroundColor = isSel and pal.accentSoft or COLORS.techBlueSoft
                end
            end
            local picked = choices[session.selectedIdx]
            if picked ~= nil and previewTitleLbl ~= nil and confirmBtnLbl ~= nil and confirmBtn ~= nil then
                previewTitleLbl:SetText("已选路线：" .. HUDTheme.SafeText(picked.title or picked.label or ""))
                previewTitleLbl.props.fontColor = COLORS.textGold
                local bTag = (type(picked.branch_tag) == "string" and picked.branch_tag ~= "") and picked.branch_tag or picked.memoryTag
                local bDesc = (type(picked.permanent_effect_desc) == "string" and picked.permanent_effect_desc ~= "") and picked.permanent_effect_desc or picked.consequencePreview
                if previewBranchLbl ~= nil then
                    if (type(bTag) == "string" and bTag ~= "") or (type(bDesc) == "string" and bDesc ~= "") then
                        local bText = (type(bTag) == "string" and bTag ~= "")
                            and ("持久分支 · " .. HUDTheme.CleanTagText(bTag) .. "：" .. HUDTheme.SafeText(bDesc or ""))
                            or ("持久影响：" .. HUDTheme.SafeText(bDesc or ""))
                        previewBranchLbl:SetText(bText)
                        previewBranchLbl:SetVisible(true)
                    else
                        previewBranchLbl:SetVisible(false)
                    end
                end
                confirmBtnLbl:SetText("确认此路 · " .. HUDTheme.SafeText(picked.title or picked.label or ""))
                confirmBtnLbl.props.fontColor = COLORS.textDark
                confirmBtn.props.backgroundColor = COLORS.warmOrange
                confirmBtn.props.borderColor = { 255, 224, 168, 220 }
                confirmBtn.props.pointerEvents = "auto"
            end
        end

        -- 构造全部抉择卡片
        ---@type Widget[]
        local choiceCards = {}
        for idx, ch in ipairs(choices) do
            local locked = (ch.locked == true)
            local titleStr = HUDTheme.SafeText(ch.title or ch.label or ("路线 " .. tostring(idx)))
            local subStr = HUDTheme.SafeText(ch.subtitle or ch.desc or "")
            local effectStr = HUDTheme.SafeText(ch.permanent_effect_desc or ch.consequencePreview or "")
            local memTag = ch.branch_tag or ch.memoryTag
            local riskTag = ch.riskTag

            -- 隐藏精确数值剧透胶囊汤，每卡最多展示 2 枚定性倾向/持久分支徽标
            ---@type Widget[]
            local badgeRow = {}
            if type(memTag) == "string" and memTag ~= "" then
                table.insert(badgeRow, HUDTheme.TagBadge("回响 · " .. HUDTheme.CleanTagText(memTag), "purple"))
            end
            if type(riskTag) == "string" and riskTag ~= "" and #badgeRow < 2 then
                local rTone = (string.find(riskTag, "高", 1, true) ~= nil or string.find(riskTag, "险", 1, true) ~= nil) and "red" or "amber"
                table.insert(badgeRow, HUDTheme.TagBadge(riskTag, rTone))
            end
            if type(ch.tags) == "table" and #badgeRow < 2 then
                for _, tg in ipairs(ch.tags) do
                    if #badgeRow >= 2 then
                        break
                    end
                    local txt = type(tg) == "table" and (tg.text or tg.label) or tostring(tg)
                    local tone = type(tg) == "table" and normalizeTone(tg.tone) or "blue"
                    if type(txt) == "string" and txt ~= "" and (not isNumericSpoilerTag(txt)) then
                        table.insert(badgeRow, HUDTheme.TagBadge(txt, tone))
                    end
                end
            end

            local rightStatusText = locked and "暂未解锁" or (twoStepConfirm and "点击预览" or "选择此路")
            local rightBadgeLbl = HUDTheme.Text({
                text = rightStatusText,
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = locked and COLORS.textMuted or (twoStepConfirm and COLORS.techBlue or pal.accent),
                pointerEvents = "none",
            })
            local rightBadgeBox = UI.Panel({
                paddingHorizontal = 8,
                paddingVertical = 2,
                borderRadius = 6,
                backgroundColor = locked and { 150, 138, 124, 24 } or (twoStepConfirm and COLORS.techBlueSoft or pal.accentSoft),
                borderColor = locked and COLORS.textMuted or (twoStepConfirm and COLORS.techBlue or pal.accent),
                borderWidth = 1,
                flexShrink = 0,
                pointerEvents = "none",
                children = { rightBadgeLbl },
            })
            cardBadgeLabels[idx] = rightBadgeLbl
            cardBadgeBoxes[idx] = rightBadgeBox

            ---@type Widget[]
            local cardKids = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 8,
                    pointerEvents = "none",
                    children = {
                        UI.Panel({
                            width = 22,
                            height = 22,
                            borderRadius = 11,
                            backgroundColor = locked and { 60, 54, 48, 160 } or pal.accentSoft,
                            borderColor = locked and COLORS.textMuted or pal.accent,
                            borderWidth = 1,
                            justifyContent = "center",
                            alignItems = "center",
                            flexShrink = 0,
                            children = {
                                HUDTheme.Text({
                                    text = string.format("%d", idx),
                                    fontSize = FONT_SIZE.CAPTION,
                                    fontWeight = "bold",
                                    fontColor = locked and COLORS.textMuted or pal.accent,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = titleStr,
                            fontSize = FONT_SIZE.SUBTITLE,
                            fontWeight = "bold",
                            fontColor = locked and COLORS.textMuted or COLORS.textGold,
                            flexGrow = 1,
                            flexShrink = 1,
                            lineHeight = 1.3,
                        }),
                        rightBadgeBox,
                    },
                }),
            }

            if subStr ~= "" then
                table.insert(cardKids, HUDTheme.MultilineLabel({
                    text = subStr,
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = locked and COLORS.textMuted or COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.38,
                    pointerEvents = "none",
                }))
            end
            if effectStr ~= "" then
                table.insert(cardKids, HUDTheme.MultilineLabel({
                    text = "轨迹线索 · " .. effectStr,
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.techBlue,
                    width = "100%",
                    lineHeight = 1.35,
                    pointerEvents = "none",
                }))
            end
            if #badgeRow > 0 then
                table.insert(cardKids, UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    flexWrap = "wrap",
                    gap = 5,
                    pointerEvents = "none",
                    children = badgeRow,
                }))
            end

            local optPanel = UI.Panel({
                id = optPrefix .. tostring(idx),
                width = "100%",
                minHeight = 50,
                paddingHorizontal = 12,
                paddingVertical = 7,
                gap = 3,
                borderRadius = 10,
                backgroundColor = locked and { 24, 21, 19, 152 } or COLORS.glassCard,
                borderColor = locked and COLORS.glassBorder or COLORS.glassBorderStrong,
                borderWidth = 1,
                borderLeftWidth = 3,
                borderLeftColor = locked and COLORS.glassBorder or pal.accent,
                pointerEvents = locked and "none" or "auto",
                onClick = function()
                    if locked then
                        return
                    end
                    if twoStepConfirm then
                        selectTwoStep(idx)
                    else
                        commitChoice(ch)
                    end
                end,
                children = cardKids,
            })
            cardPanels[idx] = optPanel
            table.insert(choiceCards, optPanel)
        end

        ---@type Widget[]
        local choiceBodyChildren = {
            contextHeader,
            UI.ScrollView({
                id = "theater_choices_scroll",
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        gap = 6,
                        children = choiceCards,
                    }),
                },
            }),
        }

        if twoStepConfirm and previewTitleLbl ~= nil and previewBranchLbl ~= nil and confirmBtn ~= nil then
            table.insert(choiceBodyChildren, UI.Panel({
                width = "100%",
                flexShrink = 0,
                gap = 4,
                paddingTop = 6,
                borderTopWidth = 1,
                borderTopColor = COLORS.glassBorder,
                children = {
                    previewTitleLbl,
                    previewBranchLbl,
                    confirmBtn,
                },
            }))
        end

        local choiceContainer = UI.Panel({
            width = "100%",
            flexGrow = 1,
            flexShrink = 1,
            flexBasis = 0,
            minHeight = 0,
            paddingHorizontal = 20,
            paddingVertical = 9,
            gap = 7,
            children = choiceBodyChildren,
        })

        contentSlot:AddChild(choiceContainer)
    end

    renderCurrentPhase = function()
        syncTopSkipButton()
        contentSlot:ClearChildren()
        if session.phase == "choices" then
            renderChoicesView()
        else
            renderBeatsView()
        end
    end

    -- 组装剧场主面板（透明 3D 过肩电影黑边 / 暗房抉择卡双态自适应）
    ---@type Widget[]
    local frameChildren = {
        atmLayer,
        cinemaVignette,
        buildTopFilmBar(),
    }
    local ribbon = buildCallbackRibbon()
    if ribbon ~= nil then
        table.insert(frameChildren, ribbon)
    end
    table.insert(frameChildren, contentSlot)
    -- 底部 2.35:1 电影暗边
    table.insert(frameChildren, UI.Panel({
        width = "100%",
        height = 12,
        flexShrink = 0,
        backgroundColor = vigTok.letterboxColor,
        borderTopWidth = 1,
        borderTopColor = { pal.accent[1], pal.accent[2], pal.accent[3], 42 },
        pointerEvents = "none",
    }))

    theaterPanel = UI.Panel({
        id = rootId,
        width = 860,
        maxWidth = "96%",
        height = 626,
        maxHeight = "95%",
        borderRadius = 16,
        overflow = "hidden",
        backgroundColor = { 16, 14, 13, 246 },
        borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 136 },
        borderWidth = 1,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = frameChildren,
    })

    renderCurrentPhase()

    if not lastTransparent3D then
        MotionKit.EnterModal(theaterPanel, { duration = 0.24, offsetY = 14, fast = fastMode })
    end

    local updater = function(dt)
        atmLayer:Step(dt)
        if session.typewriter ~= nil and (not session.typewriter:IsDone()) then
            local changed, vis = session.typewriter:Update(dt)
            if changed and session.dialogueLabel ~= nil then
                session.dialogueLabel:SetText(vis)
            end
            if session.typewriter:IsDone() and session.continueHintLabel ~= nil then
                local hasMore = (session.beatIdx < #session.beatList)
                local toChoices = (session.phase == "beats") and (not hasMore) and hasChoices
                session.continueHintLabel:SetText(toChoices and "进入抉择 ›" or (hasMore and "点击继续 ›" or "收束本幕 ›"))
                session.continueHintLabel.props.fontColor = pal.accent
            end
        end
    end

    return {
        widget = theaterPanel,
        update = updater,
        allowEsc = allowEsc,
        isTransparent3D = lastTransparent3D,
    }
end

--- 独立全屏宽银幕剧场入口（支持外部直接调用 NarrativeTheaterModal:ShowScene）
---@param spec table SceneTheaterSpec
---@param onComplete? fun(result: table)
---@param onClose? fun()
function NarrativeTheaterModal:ShowScene(spec, onComplete, onClose)
    local built = NarrativeTheaterModal.BuildEmbeddedTheater(spec, {
        rootId = "modalNarrativeTheater",
        optionIdPrefix = "theater_choice_",
        twoStepConfirm = false,
        showCloseBtn = false,
        allowSkip = true,
        onBackdropModeChange = function(transparent3D)
            self.backdrop_.props.backgroundColor = transparent3D and COLORS.transparent or COLORS.overlayBackdrop
        end,
        onFinishScene = function(result)
            self:Close(false)
            if type(onComplete) == "function" then
                onComplete(result)
            end
        end,
        onClose = function()
            self:Close(true)
        end,
    })

    self.backdrop_.props.backgroundColor = built.isTransparent3D and COLORS.transparent or COLORS.overlayBackdrop
    self.slot_:ClearChildren()
    self.slot_:AddChild(built.widget)
    self.activeUpdater_ = built.update
    self.mode_ = "scene_theater"
    self.allowEsc_ = built.allowEsc
    self.onCloseCb_ = onClose
    self.isOpen_ = true
    self.root_:SetVisible(true)
    ModalStack.GetDefault():Push("narrative_theater", {
        hideHud = true,
        lockInput = true,
        allowEsc = built.allowEsc,
        onClose = function() self:Close(true) end,
    })
    if self.inputBridge_ then
        if type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock("narrative_theater")
        else
            self.inputBridge_:SetModalOpen(true)
        end
    end
end

return NarrativeTheaterModal
