-- ============================================================================
-- MinimalHUD.lua
-- 《如果当年》3D 极简 HUD（横屏 16:9 主推 + 竖屏兼容，静态遮挡严格 <= 18.5%）
-- 结构：
--   - 外层全透 UI.SafeAreaView { edges = "all", nativeMenuInset = true, pointerEvents = "box-none" }
--   - 顶部紧凑单行胶囊（年份/日数/时钟、天气角标、半角 ¥ 现金、声望、快捷 [跳黄昏]/[日结]）
--   - 左上极简任务追踪卡（宽 <= 260px：主线标题 + <=20字提示 + 进度 3/5 + 限时委托倒计时条）
--   - 右下上下文大交互按钮（平时隐藏，靠近可交互点时高亮弹出，点击直接触发回调）
--   - 底部边缘 4 个极简小胶囊（[任务] [配方/店] [存档] [视角]），绝不遮挡画面中央 3D 区域
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class MinimalHUDCallbacks
---@field onJumpDusk? fun()
---@field onFinishDay? fun()
---@field onFocusQuest? fun()
---@field onOpenQuests? fun()
---@field onOpenStall? fun()
---@field onOpenStartup? fun()
---@field onOpenLife? fun()
---@field onOpenPhoneFeed? fun()
---@field onOpenTravel? fun()
---@field onOpenSettings? fun()
---@field onSave? fun()
---@field onCycleCamera? fun()
---@field onOpenSummary? fun()

---@class MinimalHUDContextAction
---@field id string
---@field label string
---@field subLabel? string
---@field actionKind? string "talk"|"cook"|"build"|"bug"|"supply"|"era"|"interact"
---@field progress? number|nil 0..1 蓄力/烤制进度
---@field goldenMin? number|nil 0..1 黄金暴击靶区起点
---@field goldenMax? number|nil 0..1 黄金暴击靶区终点
---@field callback? fun()

---@class MinimalHUDStateView
---@field eraYear? integer
---@field day? integer
---@field hour? number
---@field phaseLabel? string
---@field weather? string "clear"|"rain"
---@field weatherLabel? string "晴日"|"晴夜"|"阵雨"
---@field cash? number
---@field reputation? integer
---@field stamina? integer
---@field staminaMax? integer
---@field zoneName? string
---@field cameraModeLabel? string
---@field runwayDays? number|nil
---@field officeRented? boolean
---@field canPitchVc? boolean
---@field canPivotOpc? boolean
---@field bankruptSealed? boolean
---@field personalDebt? number|nil
---@field trackedQuest? { title: string, hint: string, progressText: string, tag?: string, distance?: number|nil, readyEra?: boolean }|nil
---@field eraKpiText? string|nil
---@field hasBlueprintUnlock? boolean
---@field phoneUnreadCount? integer
---@field unlockedDistrictCount? integer
---@field timedCommission? { title: string, remaining: number, total: number }|nil

---@class MinimalHUDNoticeItem
---@field text string
---@field duration number
---@field level string "normal"|"critical"
---@field priority integer
---@field category string|nil
---@field count integer

---@class MinimalHUD
---@field root_ SafeAreaView
---@field container_ Panel
---@field callbacks_ MinimalHUDCallbacks
---@field collapsed_ boolean
---@field visible_ boolean
---@field controlsHidden_ boolean
---@field topBarDisabled_ boolean
---@field isSummaryMode_ boolean
---@field currentAction_ MinimalHUDContextAction|nil
---@field topClockLabel_ Label
---@field topPhaseLabel_ Label
---@field weatherBox_ Panel
---@field weatherLabel_ Label
---@field cashLabel_ Label
---@field repLabel_ Label
---@field staminaBox_ Panel
---@field staminaLabel_ Label
---@field runwayBox_ Panel
---@field runwayPill_ Panel
---@field runwayLabel_ Label
---@field jumpDuskBtn_ Panel
---@field jumpDuskPill_ Panel
---@field jumpDuskLabel_ Label
---@field finishDayBtn_ Panel
---@field noticeBar_ Panel
---@field noticeLabel_ Label
---@field noticeTimer_ number
---@field questCard_ Panel
---@field questTagBox_ Panel
---@field questTagLabel_ Label
---@field questTitleLabel_ Label
---@field questProgLabel_ Label
---@field questBody_ Panel
---@field questHintLabel_ Label
---@field questDistLabel_ Label
---@field questCollapseBtn_ Panel
---@field questCollapseLabel_ Label
---@field timedBox_ Panel
---@field timedTextLabel_ Label
---@field timedBar_ ProgressBar
---@field actionBtn_ Panel
---@field actionTagLabel_ Label
---@field actionMainLabel_ Label
---@field actionSubLabel_ Label
---@field actionProgWrap_ Panel
---@field actionProgBar_ ProgressBar
---@field actionGoldenZone_ Panel
---@field bottomDock_ Panel
---@field camBtnLabel_ Label
---@field lastClockStr_ string
---@field lastCashStr_ string
---@field lastRepStr_ string
---@field lastStaminaStr_ string
---@field lastQuestKey_ string
---@field lastActionKey_ string
---@field lastGoldenKey_ string
---@field inGoldenZone_ boolean
---@field actionBaseAccent_ RGBAColor
---@field actionBaseBorder_ RGBAColor
---@field startupPill_ Panel
---@field startupPillVisual_ Panel
---@field startupPillLabel_ Label
---@field lastStartupPillKey_ string
---@field phonePill_ Panel
---@field phonePillVisual_ Panel
---@field phonePillLabel_ Label
---@field lastPhonePillKey_ string
---@field travelPill_ Panel
---@field travelPillVisual_ Panel
---@field travelPillLabel_ Label
---@field lastTravelPillKey_ string
local MinimalHUD = {}
MinimalHUD.__index = MinimalHUD

--- 动作类型对应的角标与配色
---@param kind string|nil
---@return string tagText, RGBAColor bg, RGBAColor border, RGBAColor accent
local function getActionStyle(kind)
    if kind == "cook" then
        return "[烤制]", { 58, 30, 12, 236 }, COLORS.warmOrange, COLORS.warmOrange
    elseif kind == "bug" or kind == "urgent" then
        return "[排障]", { 64, 20, 26, 236 }, COLORS.danger, COLORS.danger
    elseif kind == "build" or kind == "upgrade" then
        return "[建造]", { 14, 44, 68, 236 }, COLORS.techBlue, COLORS.techBlue
    elseif kind == "supply" then
        return "[进货]", { 16, 54, 40, 236 }, COLORS.success, COLORS.success
    elseif kind == "era" then
        return "[跨年]", { 48, 28, 76, 238 }, COLORS.eraPurple, COLORS.textGold
    elseif kind == "talk" then
        return "[交谈]", { 52, 38, 14, 236 }, COLORS.warmAmber, COLORS.warmAmber
    end
    return "[交互]", { 24, 38, 58, 234 }, COLORS.techBlue, COLORS.text
end

--- 构造顶部紧凑小按钮（外层热区 minHeight >= 44pt，内层可视胶囊保持紧凑）
---@param id string
---@param text string
---@param accentColor RGBAColor
---@param onClick fun()
---@return Panel btn, Label lbl, Panel visualPill
local function buildMiniCapsuleButton(id, text, accentColor, onClick)
    local lbl = HUDTheme.Text({
        text = text,
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = accentColor,
        pointerEvents = "none",
    })
    local visualPill = UI.Panel({
        height = 30,
        paddingHorizontal = 9,
        borderRadius = 15,
        backgroundColor = { 28, 42, 62, 210 },
        borderColor = accentColor,
        borderWidth = 1,
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "none",
        children = { lbl },
    })
    local btn = UI.Panel({
        id = id,
        minHeight = 44,
        paddingVertical = 6,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        pointerEvents = "auto",
        onClick = function()
            onClick()
        end,
        children = { visualPill },
    })
    return btn, lbl, visualPill
end

--- 构造底部边缘小图标胶囊（外层热区 minHeight >= 44pt，可视高度紧凑）
---@param id string
---@param text string
---@param onClick fun()
---@return Panel btn, Label lbl, Panel visualPill
local function buildBottomPill(id, text, onClick)
    local lbl = HUDTheme.Text({
        text = text,
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        pointerEvents = "none",
    })
    local visualPill = UI.Panel({
        height = 36,
        paddingHorizontal = 10,
        borderRadius = 18,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
        backdropBlur = 6,
        boxShadow = HUDTheme.SHADOW.HUD,
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "none",
        children = { lbl },
    })
    local btn = UI.Panel({
        id = id,
        minHeight = 44,
        paddingVertical = 4,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        pointerEvents = "auto",
        onClick = function()
            onClick()
        end,
        children = { visualPill },
    })
    return btn, lbl, visualPill
end

---@param callbacks? MinimalHUDCallbacks
---@return MinimalHUD
function MinimalHUD.New(callbacks)
    local self = setmetatable({}, MinimalHUD)
    self:Init(callbacks)
    return self
end

---@param callbacks? MinimalHUDCallbacks
function MinimalHUD:Init(callbacks)
    self.callbacks_ = callbacks or {}
    self.collapsed_ = false
    self.visible_ = true
    self.controlsHidden_ = false
    self.topBarDisabled_ = false
    self.isSummaryMode_ = false
    self.jumpDuskDisabled_ = false
    self.currentAction_ = nil
    self.noticeTimer_ = 0.0
    self.noticeQueue_ = {}
    self.currentNotice_ = nil
    self.noticeAnimElapsed_ = 1.0
    self.noticeLastTop_ = 58
    self.lastClockStr_ = ""
    self.lastWeatherKey_ = ""
    self.lastCashStr_ = ""
    self.lastCashVal_ = nil
    self.cashDeltaTimer_ = 0.0
    self.cashDeltaLastOffset_ = 0
    self.lastRepStr_ = ""
    self.lastStaminaStr_ = ""
    self.lastQuestKey_ = ""
    self.lastEraKpiStr_ = ""
    self.lastActionKey_ = ""
    self.lastGoldenKey_ = ""
    self.inGoldenZone_ = false
    self.goldenPulsePhase_ = 0.0
    self.actionBaseAccent_ = COLORS.warmOrange
    self.actionBaseBorder_ = COLORS.warmOrange
    self.lastStartupPillKey_ = ""
    self.lastLifePillKey_ = ""
    self.lastPhonePillKey_ = ""
    self.lastTravelPillKey_ = ""

    -- ========================================================================
    -- 1. 顶部信息分层：主行（现金优先 + 跳字 + 时钟 + 固定语义操作钮）+ 二级紧凑状态行
    -- ========================================================================
    self.topClockLabel_ = HUDTheme.Text({
        text = "2015·D1 17:30",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        pointerEvents = "none",
    })
    self.topPhaseLabel_ = HUDTheme.Text({
        text = "黄昏",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        pointerEvents = "none",
    })
    self.weatherLabel_ = HUDTheme.Text({
        text = "[晴]",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.techBlue,
        pointerEvents = "none",
    })
    self.weatherBox_ = UI.Panel({
        paddingHorizontal = 6,
        paddingVertical = 2,
        borderRadius = 6,
        backgroundColor = COLORS.techBlueSoft,
        borderColor = COLORS.techBlue,
        borderWidth = 1,
        pointerEvents = "none",
        children = { self.weatherLabel_ },
    })
    self.cashLabel_ = HUDTheme.Text({
        text = "¥300",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.textCash,
        pointerEvents = "none",
    })
    self.cashDeltaLabel_ = HUDTheme.Text({
        id = "hudCashDelta",
        text = "",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.success,
        visible = false,
        pointerEvents = "none",
    })
    self.repLabel_ = HUDTheme.Text({
        text = "声望 0",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
        pointerEvents = "none",
    })
    self.staminaLabel_ = HUDTheme.Text({
        text = "体力 100/100",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.success,
        pointerEvents = "none",
    })
    self.staminaBox_ = UI.Panel({
        id = "hudStaminaBox",
        paddingHorizontal = 6,
        paddingVertical = 2,
        borderRadius = 6,
        backgroundColor = COLORS.successSoft,
        borderColor = COLORS.success,
        borderWidth = 1,
        pointerEvents = "none",
        children = { self.staminaLabel_ },
    })
    self.runwayLabel_ = HUDTheme.Text({
        text = "跑道 5天",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.success,
        pointerEvents = "none",
    })
    self.runwayPill_ = UI.Panel({
        height = 26,
        paddingHorizontal = 7,
        borderRadius = 8,
        backgroundColor = COLORS.successSoft,
        borderColor = COLORS.success,
        borderWidth = 1,
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "none",
        children = { self.runwayLabel_ },
    })
    self.runwayBox_ = UI.Panel({
        id = "hud_btn_runway",
        minHeight = 44,
        paddingVertical = 6,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        visible = false,
        pointerEvents = "auto",
        onClick = function()
            if self.controlsHidden_ or self.topBarDisabled_ then
                return
            end
            if type(self.callbacks_.onOpenStartup) == "function" then
                self.callbacks_.onOpenStartup()
            end
        end,
        children = { self.runwayPill_ },
    })

    local jumpBtn, jumpLbl, jumpPill = buildMiniCapsuleButton("hud_btn_jump_dusk", "[跳黄昏]", COLORS.warmOrange, function()
        if self.controlsHidden_ or self.topBarDisabled_ then
            return
        end
        if self.jumpDuskDisabled_ then
            self:ShowNotice("当前已进入黄昏/夜晚时段，无需跳黄昏。", 2.0, { category = "jump_dusk" })
            return
        end
        if type(self.callbacks_.onJumpDusk) == "function" then
            self.callbacks_.onJumpDusk()
        end
    end)
    self.jumpDuskBtn_ = jumpBtn
    self.jumpDuskPill_ = jumpPill
    self.jumpDuskLabel_ = jumpLbl

    local dayBtn, _, _ = buildMiniCapsuleButton("hud_btn_finish_day", "[日结]", COLORS.techBlue, function()
        if self.controlsHidden_ or self.topBarDisabled_ then
            return
        end
        if type(self.callbacks_.onFinishDay) == "function" then
            self.callbacks_.onFinishDay()
        end
    end)
    self.finishDayBtn_ = dayBtn

    local topCapsule = HUDTheme.GlassPanel({
        id = "hudTopCapsule",
        minHeight = 44,
        paddingHorizontal = 12,
        borderRadius = 22,
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        pointerEvents = "auto",
        children = {
            self.cashLabel_,
            self.cashDeltaLabel_,
            UI.Panel({
                width = 1,
                height = 16,
                backgroundColor = COLORS.glassBorder,
                pointerEvents = "none",
            }),
            self.topClockLabel_,
            self.topPhaseLabel_,
            self.jumpDuskBtn_,
            self.finishDayBtn_,
        },
    })

    -- 二级紧凑状态行（天气 / 声望 / 体力 / 跑道）
    local topSecondaryRow = HUDTheme.GlassPanel({
        id = "hudTopSecondaryRow",
        paddingHorizontal = 9,
        paddingVertical = 3,
        borderRadius = 12,
        backgroundColor = { 12, 18, 30, 174 },
        flexDirection = "row",
        alignItems = "center",
        gap = 7,
        pointerEvents = "box-none",
        children = {
            self.weatherBox_,
            self.repLabel_,
            self.staminaBox_,
            self.runwayBox_,
        },
    })

    -- 顶部队列通知条（支持普通提示与红金警报强提示，带入场平滑滑入）
    self.noticeLabel_ = HUDTheme.Text({
        text = "",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        maxWidth = 420,
        textAlign = "center",
        pointerEvents = "none",
    })
    self.noticeBar_ = HUDTheme.GlassPanel({
        id = "hudNoticeBar",
        maxWidth = 450,
        overflow = "hidden",
        paddingHorizontal = 14,
        paddingVertical = 6,
        borderRadius = 12,
        borderColor = COLORS.warmAmber,
        backgroundColor = { 26, 22, 14, 226 },
        visible = false,
        pointerEvents = "none",
        children = { self.noticeLabel_ },
    })
    self.noticeWrap_ = UI.Panel({
        id = "hudNoticeWrap",
        position = "absolute",
        top = 58,
        left = 0,
        width = "100%",
        alignItems = "center",
        pointerEvents = "none",
        children = { self.noticeBar_ },
    })

    -- ========================================================================
    -- 2. 左上极简任务追踪卡（宽 <= 252px）
    -- ========================================================================
    self.questTagLabel_ = HUDTheme.Text({
        text = "[主线]",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
        pointerEvents = "none",
    })
    self.questTagBox_ = UI.Panel({
        paddingHorizontal = 5,
        paddingVertical = 1,
        borderRadius = 5,
        backgroundColor = COLORS.warmAmberSoft,
        borderColor = COLORS.warmAmber,
        borderWidth = 1,
        pointerEvents = "none",
        children = { self.questTagLabel_ },
    })
    self.questTitleLabel_ = HUDTheme.Text({
        text = "走出大学南门",
        fontSize = FONT_SIZE.BODY,
        fontWeight = "bold",
        fontColor = COLORS.text,
        flexGrow = 1,
        flexShrink = 1,
        pointerEvents = "none",
    })
    self.questProgLabel_ = HUDTheme.Text({
        text = "0/1",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textCash,
        pointerEvents = "none",
    })
    self.questCollapseLabel_ = HUDTheme.Text({
        text = "-",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.textSecondary,
        pointerEvents = "none",
    })
    local collapseBtn = UI.Panel({
        id = "hud_quest_collapse",
        minWidth = 44,
        minHeight = 44,
        marginRight = -8,
        marginVertical = -10,
        backgroundColor = COLORS.transparent,
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "auto",
        onClick = function()
            if self.controlsHidden_ or self.topBarDisabled_ then
                return
            end
            self.collapsed_ = not self.collapsed_
            self.questBody_:SetVisible(not self.collapsed_)
            self.questCollapseLabel_:SetText(self.collapsed_ and "+" or "-")
        end,
        children = {
            UI.Panel({
                width = 24,
                height = 24,
                borderRadius = 12,
                backgroundColor = { 255, 255, 255, 26 },
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "none",
                children = { self.questCollapseLabel_ },
            }),
        },
    })
    self.questCollapseBtn_ = collapseBtn

    self.questHintLabel_ = HUDTheme.MultilineLabel({
        text = "前往西北广场与老周聊聊",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontColor = COLORS.textSecondary,
        flexGrow = 1,
        flexShrink = 1,
        pointerEvents = "none",
    })
    self.questDistLabel_ = HUDTheme.Text({
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        pointerEvents = "none",
    })

    self.timedTextLabel_ = HUDTheme.Text({
        text = "[限时] 90s",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.danger,
        pointerEvents = "none",
    })
    self.timedBar_ = UI.ProgressBar({
        width = "100%",
        height = 4,
        value = 1.0,
        max = 1.0,
        borderRadius = 2,
        trackBgColor = { 255, 255, 255, 36 },
        fillColor = COLORS.danger,
        pointerEvents = "none",
    })
    self.timedBox_ = UI.Panel({
        width = "100%",
        gap = 3,
        paddingTop = 4,
        borderTopWidth = 1,
        borderTopColor = { 248, 113, 113, 64 },
        visible = false,
        pointerEvents = "none",
        children = { self.timedTextLabel_, self.timedBar_ },
    })

    -- 可选时代 KPI 二级行（预留展示当前时代 KPI / 进度提示）
    self.questKpiLabel_ = HUDTheme.Text({
        id = "hudQuestKpiLabel",
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.eraPurple,
        pointerEvents = "none",
    })
    self.questKpiBox_ = UI.Panel({
        id = "hudQuestKpiBox",
        width = "100%",
        paddingTop = 3,
        borderTopWidth = 1,
        borderTopColor = { 167, 139, 250, 56 },
        visible = false,
        pointerEvents = "none",
        children = { self.questKpiLabel_ },
    })

    self.questBody_ = UI.Panel({
        width = "100%",
        gap = 4,
        pointerEvents = "none",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 6,
                pointerEvents = "none",
                children = { self.questHintLabel_, self.questDistLabel_ },
            }),
            self.questKpiBox_,
            self.timedBox_,
        },
    })

    self.questCard_ = HUDTheme.GlassPanel({
        id = "hudQuestTracker",
        width = 248,
        maxWidth = 256,
        paddingHorizontal = 10,
        paddingVertical = 7,
        gap = 4,
        borderRadius = 11,
        borderColor = { 251, 191, 36, 98 },
        pointerEvents = "auto",
        onClick = function()
            if self.controlsHidden_ or self.topBarDisabled_ then
                return
            end
            if type(self.callbacks_.onFocusQuest) == "function" then
                self.callbacks_.onFocusQuest()
            end
        end,
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 5,
                pointerEvents = "box-none",
                children = {
                    self.questTagBox_,
                    self.questTitleLabel_,
                    self.questProgLabel_,
                    collapseBtn,
                },
            }),
            self.questBody_,
        },
    })

    -- ========================================================================
    -- 3. 右下上下文大交互按钮（平时隐藏，靠近可交互点时高亮弹出）
    -- ========================================================================
    self.actionTagLabel_ = HUDTheme.Text({
        text = "[交互]",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        pointerEvents = "none",
    })
    self.actionMainLabel_ = HUDTheme.Text({
        text = "翻面撒酱",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.text,
        pointerEvents = "none",
    })
    self.actionSubLabel_ = HUDTheme.Text({
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.textSecondary,
        maxWidth = 212,
        textAlign = "center",
        visible = false,
        pointerEvents = "none",
    })
    self.actionProgBar_ = UI.ProgressBar({
        width = "100%",
        height = 5,
        value = 0.0,
        max = 1.0,
        borderRadius = 3,
        trackBgColor = { 255, 255, 255, 42 },
        fillColor = COLORS.warmOrange,
        pointerEvents = "none",
    })
    self.actionGoldenZone_ = UI.Panel({
        id = "hudActionGoldenZone",
        position = "absolute",
        top = 0,
        left = "62%",
        width = "36%",
        height = 7,
        borderRadius = 2,
        backgroundColor = { 255, 215, 64, 125 },
        borderColor = { 255, 238, 140, 245 },
        borderWidth = 1,
        visible = false,
        pointerEvents = "none",
    })
    self.actionProgWrap_ = UI.Panel({
        id = "hudActionProgWrap",
        width = "100%",
        height = 7,
        position = "relative",
        justifyContent = "center",
        visible = false,
        pointerEvents = "none",
        children = { self.actionProgBar_, self.actionGoldenZone_ },
    })

    self.actionBtn_ = UI.Panel({
        id = "hudContextActionBtn",
        position = "absolute",
        right = 16,
        bottom = 72,
        minWidth = 136,
        minHeight = 52,
        maxWidth = 248,
        paddingHorizontal = 14,
        paddingVertical = 9,
        gap = 3,
        borderRadius = 24,
        overflow = "hidden",
        backgroundColor = { 58, 30, 12, 236 },
        borderColor = COLORS.warmOrange,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.BUTTON,
        alignItems = "center",
        justifyContent = "center",
        visible = false,
        pointerEvents = "auto",
        onClick = function()
            self:TriggerContextAction()
        end,
        children = {
            UI.Panel({
                flexDirection = "row",
                alignItems = "center",
                gap = 4,
                pointerEvents = "none",
                children = { self.actionTagLabel_, self.actionMainLabel_ },
            }),
            self.actionSubLabel_,
            self.actionProgWrap_,
        },
    })

    -- ========================================================================
    -- 4. 底部边缘 4 个极简小胶囊（绝不遮挡画面中央 3D 区域）
    -- ========================================================================
    local questPill, _ = buildBottomPill("hud_pill_quests", "[任务]", function()
        if type(self.callbacks_.onOpenQuests) == "function" then
            self.callbacks_.onOpenQuests()
        end
    end)
    local stallPill, _ = buildBottomPill("hud_pill_stall", "[配方/店]", function()
        if type(self.callbacks_.onOpenStall) == "function" then
            self.callbacks_.onOpenStall()
        end
    end)
    local startupPill, startupLbl, startupVisual = buildBottomPill("hud_pill_startup", "[公司]", function()
        if type(self.callbacks_.onOpenStartup) == "function" then
            self.callbacks_.onOpenStartup()
        end
    end)
    startupPill:SetVisible(false)
    self.startupPill_ = startupPill
    self.startupPillVisual_ = startupVisual
    self.startupPillLabel_ = startupLbl
    local lifePill, lifeLbl, lifeVisual = buildBottomPill("hud_btn_life", "[人生]", function()
        if type(self.callbacks_.onOpenLife) == "function" then
            self.callbacks_.onOpenLife()
        end
    end)
    self.lifePill_ = lifePill
    self.lifePillVisual_ = lifeVisual
    self.lifePillLabel_ = lifeLbl
    local phonePill, phoneLbl, phoneVisual = buildBottomPill("hud_btn_phone_feed", "[消息]", function()
        if type(self.callbacks_.onOpenPhoneFeed) == "function" then
            self.callbacks_.onOpenPhoneFeed()
        end
    end)
    self.phonePill_ = phonePill
    self.phonePillVisual_ = phoneVisual
    self.phonePillLabel_ = phoneLbl
    local travelPill, travelLbl, travelVisual = buildBottomPill("hud_btn_travel", "[通勤]", function()
        if type(self.callbacks_.onOpenTravel) == "function" then
            self.callbacks_.onOpenTravel()
        end
    end)
    self.travelPill_ = travelPill
    self.travelPillVisual_ = travelVisual
    self.travelPillLabel_ = travelLbl
    local settingsPill, _ = buildBottomPill("hud_btn_settings", "[设置]", function()
        if type(self.callbacks_.onOpenSettings) == "function" then
            self.callbacks_.onOpenSettings()
        end
    end)
    local savePill, _ = buildBottomPill("hud_pill_save", "[存档]", function()
        if type(self.callbacks_.onSave) == "function" then
            self.callbacks_.onSave()
        end
    end)
    local camPill, camLbl = buildBottomPill("hud_pill_camera", "[视角]", function()
        if type(self.callbacks_.onCycleCamera) == "function" then
            self.callbacks_.onCycleCamera()
        end
    end)
    self.camBtnLabel_ = camLbl

    self.bottomDock_ = UI.Panel({
        id = "hudBottomDock",
        position = "absolute",
        right = 14,
        bottom = 12,
        flexDirection = "row",
        alignItems = "center",
        gap = 5,
        pointerEvents = "box-none",
        children = { questPill, stallPill, startupPill, lifePill, phonePill, travelPill, settingsPill, savePill, camPill },
    })

    -- ========================================================================
    -- 5. 组装全透 SafeAreaView（必开 nativeMenuInset = true 避让 TapTap 胶囊）
    -- ========================================================================
    local topLeftStack = UI.Panel({
        position = "absolute",
        top = 10,
        left = 12,
        gap = 5,
        alignItems = "flex-start",
        pointerEvents = "box-none",
        children = { topCapsule, topSecondaryRow, self.questCard_ },
    })

    self.container_ = UI.Panel({
        id = "minimalHudContainer",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = {
            topLeftStack,
            self.noticeWrap_,
            self.actionBtn_,
            self.bottomDock_,
        },
    })

    self.root_ = UI.SafeAreaView({
        id = "minimalHudSafeArea",
        edges = "all",
        nativeMenuInset = true,
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = { self.container_ },
    })
end

---@return SafeAreaView
function MinimalHUD:GetWidget()
    return self.root_
end

function MinimalHUD:TriggerContextAction()
    local act = self.currentAction_
    if act ~= nil and type(act.callback) == "function" then
        act.callback()
    end
end

---@param visible boolean
function MinimalHUD:SetVisible(visible)
    self.visible_ = visible == true
    self.root_:SetVisible(self.visible_)
end

--- 统一应用顶栏可点击按钮的禁用/隐藏态（防止无遮罩弹窗期间误点顶栏顶掉弹窗）
function MinimalHUD:SyncTopBarInteractive_()
    local blocked = self.controlsHidden_ or self.topBarDisabled_
    local pe = blocked and "none" or "auto"
    if self.jumpDuskBtn_ then
        self.jumpDuskBtn_:SetVisible(not blocked)
        self.jumpDuskBtn_.props.pointerEvents = pe
    end
    if self.finishDayBtn_ then
        self.finishDayBtn_:SetVisible(not blocked)
        self.finishDayBtn_.props.pointerEvents = pe
    end
    if self.runwayBox_ then
        self.runwayBox_.props.pointerEvents = pe
    end
    if self.questCard_ then
        self.questCard_.props.pointerEvents = pe
    end
    if self.questCollapseBtn_ then
        self.questCollapseBtn_.props.pointerEvents = pe
    end
end

--- 显式禁用/恢复顶栏可点按钮（供无遮罩弹窗调用）
---@param disabled boolean
function MinimalHUD:SetTopBarDisabled(disabled)
    local want = disabled == true
    if want == self.topBarDisabled_ then
        return
    end
    self.topBarDisabled_ = want
    self:SyncTopBarInteractive_()
end

--- 模态弹窗 / 过场运镜期间隐藏底层右下上下文交互按钮、底部菜单胶囊并禁用顶栏可点按钮，关闭后自动恢复
---@param hidden boolean
function MinimalHUD:SetControlsHidden(hidden)
    local hide = hidden == true
    if hide == self.controlsHidden_ then
        return
    end
    self.controlsHidden_ = hide
    if hide then
        self.bottomDock_:SetVisible(false)
        self.actionBtn_:SetVisible(false)
    else
        self.bottomDock_:SetVisible(true)
        self.actionBtn_:SetVisible(self.currentAction_ ~= nil)
    end
    self:SyncTopBarInteractive_()
end

---@param text string
---@return boolean
local function isCriticalNoticeText(text)
    local keywords = { "查封", "破产", "对赌", "违约", "红警", "负债", "债务", "清算" }
    for _, kw in ipairs(keywords) do
        if string.find(text, kw, 1, true) ~= nil then
            return true
        end
    end
    return false
end

--- 应用当前正在展示的通知项样式与入场动画
---@param item MinimalHUDNoticeItem
function MinimalHUD:DisplayNoticeItem_(item)
    self.currentNotice_ = item
    local isCrit = (item.level == "critical")
    local disp = item.text
    if item.count > 1 then
        disp = string.format("%s (x%d)", disp, item.count)
    end
    if isCrit and not string.find(disp, "警报", 1, true) then
        disp = "[警报] " .. disp
    end
    self.noticeLabel_:SetText(disp)
    if isCrit then
        self.noticeLabel_.props.fontColor = COLORS.textGold
        self.noticeBar_.props.borderColor = COLORS.danger
        self.noticeBar_.props.borderWidth = 2
        self.noticeBar_.props.backgroundColor = { 62, 16, 20, 242 }
    else
        self.noticeLabel_.props.fontColor = COLORS.textGold
        self.noticeBar_.props.borderColor = COLORS.warmAmber
        self.noticeBar_.props.borderWidth = 1
        self.noticeBar_.props.backgroundColor = { 26, 22, 14, 226 }
    end
    self.noticeTimer_ = item.duration
    self.noticeAnimElapsed_ = 0.0
    self.noticeLastTop_ = 44
    self.noticeWrap_:SetStyle({ top = 44 })
    self.noticeBar_:SetVisible(true)
end

--- 显示顶部通知条（队列化 + 同类合并 + 优先级排序；critical 强提示使用红金样式并插队优先展示）
---@param text string
---@param duration? number
---@param opts? { level?: "normal"|"critical", category?: string, priority?: integer }|string
function MinimalHUD:ShowNotice(text, duration, opts)
    if type(text) ~= "string" or text == "" then
        return
    end
    local safeText = HUDTheme.SafeText(text)
    local cfg = type(opts) == "table" and opts or {}
    local level = (type(opts) == "string" and opts) or cfg.level
    if level == nil then
        level = isCriticalNoticeText(safeText) and "critical" or "normal"
    end
    local isCrit = (level == "critical")
    local dur = tonumber(duration) or (isCrit and 4.2 or 2.8)
    if isCrit and dur < 3.8 then
        dur = 3.8
    end
    local prio = tonumber(cfg.priority) or (isCrit and 10 or 1)
    local cat = cfg.category

    -- 1. 与当前正在显示的通知同类/同文案合并
    if self.currentNotice_ ~= nil then
        local sameText = (self.currentNotice_.text == safeText)
        local sameCat = (cat ~= nil and self.currentNotice_.category == cat and self.currentNotice_.level == level)
        if sameText or sameCat then
            self.currentNotice_.text = safeText
            self.currentNotice_.duration = math.max(self.currentNotice_.duration, dur)
            self.currentNotice_.count = sameText and (self.currentNotice_.count + 1) or 1
            self:DisplayNoticeItem_(self.currentNotice_)
            return
        end
    end

    -- 2. 与队列中已有通知同类/同文案合并
    for _, qItem in ipairs(self.noticeQueue_) do
        local sameText = (qItem.text == safeText)
        local sameCat = (cat ~= nil and qItem.category == cat and qItem.level == level)
        if sameText or sameCat then
            qItem.text = safeText
            qItem.duration = math.max(qItem.duration, dur)
            qItem.priority = math.max(qItem.priority, prio)
            qItem.count = sameText and (qItem.count + 1) or 1
            return
        end
    end

    ---@type MinimalHUDNoticeItem
    local newItem = {
        text = safeText,
        duration = dur,
        level = isCrit and "critical" or "normal",
        priority = prio,
        category = cat,
        count = 1,
    }

    -- 3. 当前无通知直接展示；若新消息为 critical 且当前为普通消息，则立刻抢占展示
    if self.currentNotice_ == nil then
        self:DisplayNoticeItem_(newItem)
        return
    end
    if isCrit and self.currentNotice_.level ~= "critical" then
        self:DisplayNoticeItem_(newItem)
        return
    end

    -- 4. 按优先级插入队列（限制上限 12 防止堆积）
    if #self.noticeQueue_ >= 12 then
        table.remove(self.noticeQueue_, #self.noticeQueue_)
    end
    local inserted = false
    for idx, qItem in ipairs(self.noticeQueue_) do
        if newItem.priority > qItem.priority then
            table.insert(self.noticeQueue_, idx, newItem)
            inserted = true
            break
        end
    end
    if not inserted then
        table.insert(self.noticeQueue_, newItem)
    end
end

--- 每帧更新通知队列滑入与轮播、现金跳字过渡、烤制黄金区脉冲反馈
---@param dt number
function MinimalHUD:Update(dt)
    local step = tonumber(dt) or 0.0
    if step <= 0.0 then
        return
    end

    -- 1. 通知队列计时与入场滑入插值（0.18s easeOutCubic: top 44 -> 58）
    if self.noticeTimer_ > 0.0 then
        if self.noticeAnimElapsed_ < 0.18 then
            self.noticeAnimElapsed_ = math.min(0.18, self.noticeAnimElapsed_ + step)
            local t = self.noticeAnimElapsed_ / 0.18
            local eased = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t)
            local topVal = math.floor(44 + 14 * eased + 0.5)
            if topVal ~= self.noticeLastTop_ then
                self.noticeLastTop_ = topVal
                self.noticeWrap_:SetStyle({ top = topVal })
            end
        end
        self.noticeTimer_ = self.noticeTimer_ - step
        if self.noticeTimer_ <= 0.0 then
            self.noticeTimer_ = 0.0
            self.currentNotice_ = nil
            if #self.noticeQueue_ > 0 then
                local nextItem = table.remove(self.noticeQueue_, 1)
                self:DisplayNoticeItem_(nextItem)
            else
                self.noticeBar_:SetVisible(false)
            end
        end
    end

    -- 2. 现金增减跳字平滑回落与自动隐藏
    if self.cashDeltaTimer_ > 0.0 then
        self.cashDeltaTimer_ = self.cashDeltaTimer_ - step
        if self.cashDeltaTimer_ <= 0.0 then
            self.cashDeltaTimer_ = 0.0
            self.cashDeltaLabel_:SetVisible(false)
        else
            local elapsed = 1.6 - self.cashDeltaTimer_
            local lift = (elapsed < 0.25) and math.floor((elapsed / 0.25) * 4.0 + 0.5)
                or math.floor(math.max(0.0, 4.0 * (1.0 - (elapsed - 0.25) / 0.45)) + 0.5)
            if lift ~= self.cashDeltaLastOffset_ then
                self.cashDeltaLastOffset_ = lift
                self.cashDeltaLabel_:SetStyle({ marginBottom = lift })
            end
        end
    end

    -- 3. 烤制黄金区命中脉冲反馈（柔和呼吸，不阻塞任何点击）
    if self.inGoldenZone_ and self.actionBtn_:IsVisible() then
        self.goldenPulsePhase_ = self.goldenPulsePhase_ + step * 9.0
        local wave = 0.5 + 0.5 * math.sin(self.goldenPulsePhase_)
        local alpha = math.floor(165 + 70 * wave + 0.5)
        self.actionGoldenZone_.props.backgroundColor = { 255, 224, 96, alpha }
    end
end

--- 刷新顶部胶囊与左上任务追踪卡（建议每 0.15s~0.2s 或状态变更时调用）
---@param view MinimalHUDStateView
function MinimalHUD:Refresh(view)
    if type(view) ~= "table" then
        return
    end

    -- 1. 时钟与时段
    local year = math.floor(tonumber(view.eraYear) or 2015)
    local day = math.floor(tonumber(view.day) or 1)
    local clockStr = string.format("%d·D%d %s", year, day, HUDTheme.FormatClock(view.hour or 17.5))
    if clockStr ~= self.lastClockStr_ then
        self.lastClockStr_ = clockStr
        self.topClockLabel_:SetText(clockStr)
    end
    if view.phaseLabel then
        self.topPhaseLabel_:SetText(HUDTheme.SafeText(view.phaseLabel))
    end

    -- 2. 天气角标（脏检查避免每帧改 props）
    local isRain = (view.weather == "rain")
    local wText = isRain and "[阵雨]" or (type(view.weatherLabel) == "string" and view.weatherLabel ~= "" and ("[" .. HUDTheme.SafeText(view.weatherLabel) .. "]") or "[晴]")
    local wKey = (isRain and "R:" or "C:") .. wText
    if wKey ~= self.lastWeatherKey_ then
        self.lastWeatherKey_ = wKey
        self.weatherLabel_:SetText(wText)
        self.weatherLabel_.props.fontColor = isRain and COLORS.warning or COLORS.techBlue
        self.weatherBox_.props.borderColor = isRain and COLORS.warning or COLORS.techBlue
        self.weatherBox_.props.backgroundColor = isRain and COLORS.warningSoft or COLORS.techBlueSoft
    end

    -- 3. 现金（半角 ¥，主行首位 + +/- 跳字反馈）、声望与紧凑体力徽标
    local cashVal = tonumber(view.cash) or 0.0
    if self.lastCashVal_ ~= nil then
        local delta = cashVal - self.lastCashVal_
        if math.abs(delta) >= 0.5 then
            self.cashDeltaLabel_:SetText(HUDTheme.FormatMoney(delta, true))
            self.cashDeltaLabel_.props.fontColor = (delta > 0.0) and COLORS.success or COLORS.danger
            self.cashDeltaLabel_:SetVisible(true)
            self.cashDeltaTimer_ = 1.6
            self.cashDeltaLastOffset_ = 0
            self.cashDeltaLabel_:SetStyle({ marginBottom = 0 })
        end
    end
    self.lastCashVal_ = cashVal
    local cashStr = HUDTheme.FormatMoney(cashVal)
    if cashStr ~= self.lastCashStr_ then
        self.lastCashStr_ = cashStr
        self.cashLabel_:SetText(cashStr)
    end
    local repStr = string.format("声望 %d", math.floor(tonumber(view.reputation) or 0))
    if repStr ~= self.lastRepStr_ then
        self.lastRepStr_ = repStr
        self.repLabel_:SetText(repStr)
    end
    local stam = math.floor(tonumber(view.stamina) or 100)
    local stamMax = math.max(1, math.floor(tonumber(view.staminaMax) or 100))
    local stamStr = string.format("体力 %d/%d", stam, stamMax)
    if stamStr ~= self.lastStaminaStr_ then
        self.lastStaminaStr_ = stamStr
        self.staminaLabel_:SetText(stamStr)
        if stam < 20 then
            self.staminaLabel_.props.fontColor = COLORS.danger
            self.staminaBox_.props.borderColor = COLORS.danger
            self.staminaBox_.props.backgroundColor = COLORS.dangerSoft
        elseif stam < 50 then
            self.staminaLabel_.props.fontColor = COLORS.warning
            self.staminaBox_.props.borderColor = COLORS.warning
            self.staminaBox_.props.backgroundColor = COLORS.warningSoft
        else
            self.staminaLabel_.props.fontColor = COLORS.success
            self.staminaBox_.props.borderColor = COLORS.success
            self.staminaBox_.props.backgroundColor = COLORS.successSoft
        end
    end

    -- 3b. [跳黄昏] 保持固定语义：17:30 后置灰禁用（不再变形为 [小票]，小票已拆至 [人生] 面板）
    local hourNum = tonumber(view.hour) or 17.5
    local duskPassed = (hourNum >= 17.5)
    self.isSummaryMode_ = false
    if duskPassed ~= self.jumpDuskDisabled_ then
        self.jumpDuskDisabled_ = duskPassed
        if duskPassed then
            self.jumpDuskLabel_:SetText("[跳黄昏]")
            self.jumpDuskLabel_.props.fontColor = COLORS.textMuted
            self.jumpDuskPill_.props.borderColor = COLORS.glassBorder
            self.jumpDuskPill_.props.backgroundColor = { 24, 32, 46, 140 }
        else
            self.jumpDuskLabel_:SetText("[跳黄昏]")
            self.jumpDuskLabel_.props.fontColor = COLORS.warmOrange
            self.jumpDuskPill_.props.borderColor = COLORS.warmOrange
            self.jumpDuskPill_.props.backgroundColor = { 28, 42, 62, 210 }
        end
    end

    -- 4. 创业跑道或查封负债（可点击打开创业驾驶舱 / 破产还债翻身面板）
    if view.bankruptSealed == true then
        local debt = tonumber(view.personalDebt) or 0.0
        if debt > 0.5 then
            self.runwayLabel_:SetText("查封 债" .. HUDTheme.FormatMoneyExact(debt))
            self.runwayLabel_.props.fontColor = COLORS.danger
            self.runwayPill_.props.borderColor = COLORS.danger
            self.runwayPill_.props.backgroundColor = COLORS.dangerSoft
        else
            self.runwayLabel_:SetText("已查封·可重启")
            self.runwayLabel_.props.fontColor = COLORS.warning
            self.runwayPill_.props.borderColor = COLORS.warning
            self.runwayPill_.props.backgroundColor = COLORS.warningSoft
        end
        self.runwayBox_:SetVisible(true)
    elseif type(view.runwayDays) == "number" then
        local daysInt = math.floor(view.runwayDays + 0.5)
        local low = view.runwayDays <= 2.0
        self.runwayLabel_:SetText(low and string.format("红警 %d天", daysInt) or string.format("跑道 %d天", daysInt))
        self.runwayLabel_.props.fontColor = low and COLORS.danger or COLORS.success
        self.runwayPill_.props.borderColor = low and COLORS.danger or COLORS.success
        self.runwayPill_.props.backgroundColor = low and COLORS.dangerSoft or COLORS.successSoft
        self.runwayBox_:SetVisible(true)
    else
        self.runwayBox_:SetVisible(false)
    end

    -- 4b. 底部 [公司] 快捷入口胶囊（租下孵化楼后显示，随红警/融资/OPC 动态高亮）
    if self.startupPill_ ~= nil then
        local showCompanyPill = (view.officeRented == true) or (view.bankruptSealed == true)
        self.startupPill_:SetVisible(showCompanyPill)
        if showCompanyPill then
            local lowRunway = (type(view.runwayDays) == "number" and view.runwayDays <= 2.0)
            local lblText = "[公司]"
            local fg = COLORS.techBlue
            local bd = COLORS.techBlue
            if view.bankruptSealed == true or lowRunway then
                lblText = "[公司!]"
                fg = COLORS.danger
                bd = COLORS.danger
            elseif view.canPitchVc == true or view.canPivotOpc == true then
                lblText = "[公司·融资]"
                fg = COLORS.textGold
                bd = COLORS.warmAmber
            end
            if lblText ~= self.lastStartupPillKey_ then
                self.lastStartupPillKey_ = lblText
                self.startupPillLabel_:SetText(lblText)
                self.startupPillLabel_.props.fontColor = fg
                self.startupPillVisual_.props.borderColor = bd
            end
        end
    end

    -- 4c. 底部 [人生] 蓝图可研轻量提示
    if self.lifePill_ ~= nil then
        local hasBp = (view.hasBlueprintUnlock == true)
        local lifeKey = hasBp and "bp_ready" or "normal"
        if lifeKey ~= self.lastLifePillKey_ then
            self.lastLifePillKey_ = lifeKey
            if hasBp then
                self.lifePillLabel_:SetText("[人生·可研]")
                self.lifePillLabel_.props.fontColor = COLORS.textGold
                self.lifePillVisual_.props.borderColor = COLORS.warmAmber
            else
                self.lifePillLabel_:SetText("[人生]")
                self.lifePillLabel_.props.fontColor = COLORS.text
                self.lifePillVisual_.props.borderColor = COLORS.glassBorderStrong
            end
        end
    end

    -- 4d. 底部 [消息] 时代群聊/谈判未读高亮提示
    if self.phonePill_ ~= nil then
        local unread = math.floor(tonumber(view.phoneUnreadCount) or 0)
        local phoneKey = (unread > 0) and "unread" or "normal"
        if phoneKey ~= self.lastPhonePillKey_ then
            self.lastPhonePillKey_ = phoneKey
            if unread > 0 then
                self.phonePillLabel_:SetText("[消息·新]")
                self.phonePillLabel_.props.fontColor = COLORS.textGold
                self.phonePillVisual_.props.borderColor = COLORS.warmOrange
                self.phonePillVisual_.props.backgroundColor = { 54, 34, 16, 232 }
            else
                self.phonePillLabel_:SetText("[消息]")
                self.phonePillLabel_.props.fontColor = COLORS.text
                self.phonePillVisual_.props.borderColor = COLORS.glassBorderStrong
                self.phonePillVisual_.props.backgroundColor = COLORS.glassBgStrong
            end
        end
    end

    -- 4e. 底部 [通勤] 外扩街区解锁状态提示
    if self.travelPill_ ~= nil then
        local uCnt = math.floor(tonumber(view.unlockedDistrictCount) or 0)
        local travelKey = (uCnt > 0) and "unlocked" or "core"
        if travelKey ~= self.lastTravelPillKey_ then
            self.lastTravelPillKey_ = travelKey
            if uCnt > 0 then
                self.travelPillLabel_.props.fontColor = COLORS.techBlue
                self.travelPillVisual_.props.borderColor = COLORS.techBlue
            else
                self.travelPillLabel_.props.fontColor = COLORS.text
                self.travelPillVisual_.props.borderColor = COLORS.glassBorderStrong
            end
        end
    end

    -- 5. 相机模式文字
    if view.cameraModeLabel and view.cameraModeLabel ~= "" then
        self.camBtnLabel_:SetText(HUDTheme.SafeText("[视角:" .. view.cameraModeLabel .. "]"))
    end

    -- 6. 左上任务追踪卡
    local q = view.trackedQuest
    if q then
        self.questCard_:SetVisible(true)
        local distStr = ""
        if type(q.distance) == "number" and q.distance >= 2.0 then
            distStr = string.format("%dm", math.floor(q.distance + 0.5))
        end
        local tagText = HUDTheme.SafeText(q.tag or (q.readyEra and "[跨年]" or "[主线]"))
        local qKey = tagText .. "|" .. tostring(q.title) .. "|" .. tostring(q.hint) .. "|" .. tostring(q.progressText) .. "|" .. distStr
        if qKey ~= self.lastQuestKey_ then
            self.lastQuestKey_ = qKey
            self.questTagLabel_:SetText(tagText)
            self.questTitleLabel_:SetText(HUDTheme.SafeText(q.title or ""))
            self.questHintLabel_:SetText(HUDTheme.SafeText(q.hint or ""))
            self.questProgLabel_:SetText(HUDTheme.SafeText(q.progressText or ""))
            self.questDistLabel_:SetText(distStr)
            if q.readyEra then
                self.questTagBox_.props.borderColor = COLORS.eraPurple
                self.questTagLabel_.props.fontColor = COLORS.textGold
                self.questCard_.props.borderColor = COLORS.eraPurple
            else
                self.questTagBox_.props.borderColor = COLORS.warmAmber
                self.questTagLabel_.props.fontColor = COLORS.warmAmber
                self.questCard_.props.borderColor = { 251, 191, 36, 98 }
            end
        end
    else
        self.questCard_:SetVisible(false)
    end

    -- 6b. 左上任务卡可选时代 KPI 二级行
    local kpiText = (type(view.eraKpiText) == "string" and view.eraKpiText ~= "") and HUDTheme.SafeText(view.eraKpiText) or ""
    if kpiText ~= self.lastEraKpiStr_ then
        self.lastEraKpiStr_ = kpiText
        if kpiText ~= "" then
            self.questKpiLabel_:SetText(kpiText)
            self.questKpiBox_:SetVisible(true)
        else
            self.questKpiBox_:SetVisible(false)
        end
    end

    -- 7. 限时委托紧迫倒计时条
    local tc = view.timedCommission
    if tc and type(tc.remaining) == "number" and tc.remaining > 0.0 then
        local total = math.max(1.0, tonumber(tc.total) or 90.0)
        local ratio = math.max(0.0, math.min(1.0, tc.remaining / total))
        self.timedBox_:SetVisible(true)
        self.timedTextLabel_:SetText(string.format("[限时] %s · %ds", HUDTheme.SafeText(tc.title or "突发委托"), math.floor(tc.remaining + 0.5)))
        self.timedBar_.props.value = ratio
    else
        self.timedBox_:SetVisible(false)
    end
end

--- 更新右下上下文大交互按钮（传 nil 则收起隐藏）
---@param action MinimalHUDContextAction|nil
function MinimalHUD:SetContextAction(action)
    self.currentAction_ = action
    if not action then
        if self.lastActionKey_ ~= "" then
            self.lastActionKey_ = ""
            self.lastGoldenKey_ = ""
            self.inGoldenZone_ = false
            self.actionGoldenZone_:SetVisible(false)
            self.actionProgWrap_:SetVisible(false)
            self.actionBtn_:SetVisible(false)
        end
        return
    end

    local tag, bg, border, accent = getActionStyle(action.actionKind)
    local mainText = HUDTheme.SafeText(action.label or "交互")
    local subText = HUDTheme.SafeText(action.subLabel or "")
    local hasProg = type(action.progress) == "number"
    local progVal = hasProg and math.max(0.0, math.min(1.0, action.progress or 0.0)) or 0.0
    local hasGolden = hasProg
        and type(action.goldenMin) == "number"
        and type(action.goldenMax) == "number"
        and action.goldenMax > action.goldenMin
    local gMin = hasGolden and math.max(0.0, math.min(1.0, action.goldenMin or 0.62)) or 0.0
    local gMax = hasGolden and math.max(gMin, math.min(1.0, action.goldenMax or 0.98)) or 0.0

    local key = tostring(action.id) .. "|" .. tag .. "|" .. mainText .. "|" .. subText .. "|" .. (hasProg and "1" or "0") .. "|" .. (hasGolden and "G" or "N")
    if key ~= self.lastActionKey_ then
        self.lastActionKey_ = key
        self.inGoldenZone_ = false
        self.actionBaseAccent_ = accent
        self.actionBaseBorder_ = border
        self.actionBtn_.props.backgroundColor = bg
        self.actionBtn_.props.borderColor = border
        self.actionTagLabel_.props.fontColor = accent
        self.actionTagLabel_:SetText(tag)
        self.actionMainLabel_:SetText(mainText)
        if subText ~= "" then
            self.actionSubLabel_:SetText(subText)
            self.actionSubLabel_:SetVisible(true)
        else
            self.actionSubLabel_:SetVisible(false)
        end
        self.actionProgBar_.props.fillColor = accent
        self.actionProgWrap_:SetVisible(hasProg)
        self.actionGoldenZone_:SetVisible(hasGolden)
        self.actionBtn_:SetVisible(not self.controlsHidden_)
    end

    if hasGolden then
        local gMinPct = math.floor(gMin * 100.0 + 0.5)
        local gWidthPct = math.max(2, math.floor((gMax - gMin) * 100.0 + 0.5))
        local gKey = tostring(gMinPct) .. "|" .. tostring(gWidthPct)
        if gKey ~= self.lastGoldenKey_ then
            self.lastGoldenKey_ = gKey
            self.actionGoldenZone_:SetStyle({
                left = tostring(gMinPct) .. "%",
                width = tostring(gWidthPct) .. "%",
            })
        end
        local inGolden = (progVal >= gMin and progVal <= gMax)
        if inGolden ~= self.inGoldenZone_ then
            self.inGoldenZone_ = inGolden
            if inGolden then
                self.actionProgBar_.props.fillColor = COLORS.textGold
                self.actionBtn_.props.borderColor = COLORS.textGold
                self.actionGoldenZone_.props.backgroundColor = { 255, 224, 96, 185 }
            else
                self.actionProgBar_.props.fillColor = self.actionBaseAccent_
                self.actionBtn_.props.borderColor = self.actionBaseBorder_
                self.actionGoldenZone_.props.backgroundColor = { 255, 215, 64, 125 }
            end
        end
    end

    if hasProg then
        self.actionProgBar_.props.value = progVal
    end
end

return MinimalHUD
