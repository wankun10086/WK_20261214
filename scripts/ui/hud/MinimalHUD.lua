-- ============================================================================
-- MinimalHUD.lua
-- 《如果当年》影院级极简 HUD（温暖胶片暗房 × 5 档年代氛围动态演进，静态遮挡 <= 15%）
-- 视觉与体验升级：
--   - 彻底消灭 "[任务]" "[跳黄昏]" "[晴夜]" 等方括号调试腔，换装 VectorIcons 矢量图标
--   - 随年代（2008/2015/2018/2020/2023/2030+）动态渲染顶条时代色竖标与细氛围描边
--   - 顶部中右新增「时代快讯跑马灯」PushBreakingNews(text, eraTag)，4 秒柔和滑入淡出
--   - 底部右栏分组瘦身：4 枚核心主胶囊（消息/人生/摊位·公司/通勤）+ 右端一体化细工具组
--   - 根治 #10 P1 实锤 Bug：任务进度（如 2/62）置于 flexShrink=0 nowrap 胶囊永不竖排；
--     优化任务卡宽度与单行标题收缩策略，消除单字孤行断行！
-- 零回归契约：
--   - 100% 保留全部既有 Widget ID（minimalHudSafeArea / hudQuestTracker / hud_quest_collapse /
--     hudContextActionBtn / hudActionGoldenZone / hud_btn_jump_dusk / hud_btn_finish_day /
--     hud_btn_runway / hud_pill_* / hud_btn_life / hud_btn_phone_feed / hud_btn_travel / hud_btn_settings）
--   - 100% 保留 __BOT_API.GetSnapshot 读取字段与关键字（staminaLabel_ 含 "体力"，jumpDuskLabel_ 含 "跳黄昏"）
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local VectorIcons = require("ui.VectorIcons")
local ModalStack = require("ui.ModalStack")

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
---@field onOpenSynergy? fun()
---@field onOpenPhoneFeed? fun()
---@field onOpenTravel? fun()
---@field onOpenSettings? fun()
---@field onSave? fun()
---@field onCycleCamera? fun()
---@field onOpenSummary? fun()
---@field onCookAction? fun(actionKind: string)

---@class MinimalHUDCookVipPrompt
---@field npcId? string
---@field actionKind? string "topping"|"sauce"|"flip"
---@field label? string 按键特供高亮文案（如 "多加一颗蛋·免单" / "狠刷两勺暴辣酱"）
---@field subLabel? string 上方轻提示文案（与 StallGameplay3D 对齐）
---@field hint? string 上方轻提示文案（兼容别名）
---@field deedId? string

---@class MinimalHUDCookBarState
---@field visible? boolean
---@field stage? string "topping"|"sauce"|"flip"|"idle"
---@field progress? number
---@field heatZoneMin? number
---@field heatZoneMax? number
---@field inGolden? boolean
---@field combo? integer
---@field feverTimer? number
---@field feverMax? number
---@field subLabel? string
---@field synergyLabel? string 当前生效词条飞轮微标签（如 "烟火流量飞轮 x1.65"）
---@field vipPrompt? MinimalHUDCookVipPrompt|nil
---@field onCookAction? fun(actionKind: string)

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
---@field trackedQuest? { title: string, hint: string, progressText: string, tag?: string, distance?: number|nil, readyEra?: boolean, objectiveType?: string, targetPos?: { x?: number, z?: number }|nil, isOuterTarget?: boolean }|nil
---@field eraKpiText? string|nil
---@field hasBlueprintUnlock? boolean
---@field phoneUnreadCount? integer
---@field phoneQuestHighlight? boolean
---@field travelQuestHighlight? boolean
---@field unlockedDistrictCount? integer
---@field timedCommission? { title: string, remaining: number, total: number }|nil
---@field synergyMult? number
---@field synergyEmptySlots? integer
---@field synergyComboName? string|nil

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
---@field modalHidden_ boolean
---@field controlsHidden_ boolean
---@field topBarDisabled_ boolean
---@field isSummaryMode_ boolean
---@field jumpDuskDisabled_ boolean
---@field clockMenuOpen_ boolean
---@field moreMenuOpen_ boolean
---@field currentAction_ MinimalHUDContextAction|nil
---@field currentCookBar_ MinimalHUDCookBarState|nil
---@field currentEraYear_ integer
---@field topLeftStack_ Panel
---@field clockDrawer_ Panel
---@field moreDrawer_ Panel
---@field moreBtn_ Panel
---@field moreDot_ Panel
---@field cookBarWrap_ Panel
---@field cookVipBanner_ Panel
---@field cookVipLabel_ Label
---@field cookVipPulsePhase_ number
---@field cookVipTargetKind_ string|nil
---@field cookFeverWrap_ Panel
---@field cookFeverLabel_ Label
---@field cookFeverBar_ ProgressBar
---@field cookBtnTopping_ Panel
---@field cookBtnSauce_ Panel
---@field cookBtnFlip_ Panel
---@field cookLblTopping_ Label
---@field cookLblSauce_ Label
---@field cookLblFlip_ Label
---@field eraStripe_ Panel
---@field topCapsule_ Panel
---@field topClockLabel_ Label
---@field topPhaseLabel_ Label
---@field weatherIcon_ VectorIcon
---@field weatherBox_ Panel
---@field weatherLabel_ Label
---@field cashLabel_ Label
---@field cashDeltaLabel_ Label
---@field repLabel_ Label
---@field staminaBox_ Panel
---@field staminaLabel_ Label
---@field runwayBox_ Panel
---@field runwayPill_ Panel
---@field runwayLabel_ Label
---@field synergyBtn_ Panel
---@field synergyPill_ Panel
---@field synergyLabel_ Label
---@field synergyDot_ Panel
---@field synergyHasEmpty_ boolean
---@field synergyPulsePhase_ number
---@field lastSynergyPillKey_ string
---@field jumpDuskBtn_ Panel
---@field jumpDuskPill_ Panel
---@field jumpDuskLabel_ Label
---@field finishDayBtn_ Panel
---@field noticeBar_ Panel
---@field noticeLabel_ Label
---@field noticeWrap_ Panel
---@field noticeTimer_ number
---@field currentNotice_ MinimalHUDNoticeItem|nil
---@field noticeQueue_ MinimalHUDNoticeItem[]
---@field actionBaseAccent_ RGBAColor
---@field actionBaseBorder_ RGBAColor
---@field tickerBox_ Panel
---@field tickerTagLabel_ Label
---@field tickerTextLabel_ Label
---@field tickerTimer_ number
---@field questCard_ Panel
---@field questTagBox_ Panel
---@field questTagLabel_ Label
---@field questTitleLabel_ Label
---@field questProgBox_ Panel
---@field questProgLabel_ Label
---@field questBody_ Panel
---@field questHintLabel_ Label
---@field questDistLabel_ Label
---@field questCollapseBtn_ Panel
---@field questCollapseLabel_ Label
---@field questKpiLabel_ Label
---@field questKpiBox_ Panel
---@field timedBox_ Panel
---@field timedTextLabel_ Label
---@field timedBar_ ProgressBar
---@field actionBtn_ Panel
---@field actionIcon_ VectorIcon
---@field actionTagLabel_ Label
---@field actionMainLabel_ Label
---@field actionSubLabel_ Label
---@field actionProgWrap_ Panel
---@field actionProgBar_ ProgressBar
---@field actionGoldenZone_ Panel
---@field bottomDock_ Panel
---@field camBtnLabel_ Label
---@field startupPill_ Panel
---@field startupPillVisual_ Panel
---@field startupPillLabel_ Label
---@field lifePill_ Panel
---@field lifePillVisual_ Panel
---@field lifePillLabel_ Label
---@field phonePill_ Panel
---@field phonePillVisual_ Panel
---@field phonePillLabel_ Label
---@field phoneDot_ Panel
---@field travelPill_ Panel
---@field travelPillVisual_ Panel
---@field travelPillLabel_ Label
local MinimalHUD = {}
MinimalHUD.__index = MinimalHUD

--- 动作类型对应的简洁中文标签、矢量图标与电影感配色（无方括号）
---@param kind string|nil
---@return string tagText, string iconName, RGBAColor bg, RGBAColor border, RGBAColor accent
local function getActionStyle(kind)
    if kind == "cook" then
        return "烤制", "flame", { 56, 30, 14, 240 }, COLORS.warmOrange, COLORS.warmOrange
    elseif kind == "bug" or kind == "urgent" then
        return "排障", "warning", { 66, 20, 22, 242 }, COLORS.danger, COLORS.danger
    elseif kind == "build" or kind == "upgrade" then
        return "建造", "company", { 16, 42, 58, 240 }, COLORS.techBlue, COLORS.techBlue
    elseif kind == "supply" then
        return "进货", "stall", { 16, 48, 36, 240 }, COLORS.success, COLORS.success
    elseif kind == "era" then
        return "跨年", "sparkle", { 46, 28, 66, 242 }, COLORS.eraPurple, COLORS.textGold
    elseif kind == "talk" then
        return "交谈", "mail", { 52, 36, 16, 240 }, COLORS.warmAmber, COLORS.warmAmber
    end
    return "交互", "spark", { 30, 25, 22, 238 }, COLORS.warmOrange, COLORS.textGold
end

--- 构造顶部极简胶囊按钮（外层热区 >= 44pt，内层精致图标+无括号中文）
---@param id string
---@param iconName string
---@param text string
---@param accentColor RGBAColor
---@param onClick fun()
---@return Panel btn, Label lbl, Panel visualPill, VectorIcon icon
local function buildTopActionPill(id, iconName, text, accentColor, onClick)
    local ic = VectorIcons.Icon(iconName, { size = 12, color = accentColor, strokeWidth = 1.6 })
    local lbl = HUDTheme.Text({
        text = text,
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = accentColor,
        flexShrink = 0,
        pointerEvents = "none",
    })
    local visualPill = UI.Panel({
        height = 28,
        paddingHorizontal = 9,
        gap = 4,
        borderRadius = 14,
        backgroundColor = { 38, 31, 26, 218 },
        borderColor = { accentColor[1], accentColor[2], accentColor[3], 150 },
        borderWidth = 1,
        flexDirection = "row",
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "none",
        children = { ic, lbl },
    })
    local btn = UI.Panel({
        id = id,
        minHeight = 44,
        paddingVertical = 6,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        flexShrink = 0,
        pointerEvents = "auto",
        onClick = onClick,
        children = { visualPill },
    })
    return btn, lbl, visualPill, ic
end

--- 构造底部 3+1 核心拇指主胶囊（高度 >= 52dp，适合 6.1 寸手机横屏盲点不误触）
---@param id string
---@param iconName string
---@param text string
---@param accentColor RGBAColor
---@param onClick fun()
---@return Panel btn, Label lbl, Panel visualPill, VectorIcon ic, Panel badgeDot
local function buildPrimaryDockPill(id, iconName, text, accentColor, onClick)
    local ic = VectorIcons.Icon(iconName, { size = 16, color = accentColor, strokeWidth = 1.8 })
    local lbl = HUDTheme.Text({
        text = text,
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        flexShrink = 0,
        pointerEvents = "none",
    })
    local dot = UI.Panel({
        width = 8,
        height = 8,
        borderRadius = 4,
        backgroundColor = COLORS.danger,
        visible = false,
        flexShrink = 0,
        pointerEvents = "none",
    })
    local visualPill = UI.Panel({
        minWidth = 76,
        height = 46,
        paddingHorizontal = 13,
        gap = 6,
        borderRadius = 23,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
        backdropBlur = 6,
        boxShadow = HUDTheme.SHADOW.HUD,
        flexDirection = "row",
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "none",
        children = { ic, lbl, dot },
    })
    local btn = UI.Panel({
        id = id,
        minHeight = 52,
        paddingVertical = 3,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        flexShrink = 0,
        pointerEvents = "auto",
        onClick = onClick,
        children = { visualPill },
    })
    return btn, lbl, visualPill, ic, dot
end

--- 构造「更多/齿轮」展开收纳项（>= 46dp 触控高度，保持子节点 visible=true 兼容自动化直点）
---@param id string
---@param iconName string
---@param text string
---@param accentColor? RGBAColor
---@param onClick fun()
---@return Panel btn, Label lbl, Panel visualRow
local function buildDrawerToolRow(id, iconName, text, accentColor, onClick)
    local icColor = accentColor or COLORS.textSecondary
    local ic = VectorIcons.Icon(iconName, { size = 15, color = icColor, strokeWidth = 1.7 })
    local lbl = HUDTheme.Text({
        text = text,
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        flexGrow = 1,
        flexShrink = 0,
        pointerEvents = "none",
    })
    local visualRow = UI.Panel({
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 12,
        paddingVertical = 8,
        gap = 8,
        borderRadius = 10,
        backgroundColor = COLORS.glassCard,
        borderColor = COLORS.glassBorder,
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        pointerEvents = "none",
        children = { ic, lbl },
    })
    local btn = UI.Panel({
        id = id,
        width = "100%",
        minHeight = 46,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        flexShrink = 0,
        pointerEvents = "auto",
        onClick = onClick,
        children = { visualRow },
    })
    return btn, lbl, visualRow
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
    self.modalHidden_ = false
    self.controlsHidden_ = false
    self.topBarDisabled_ = false
    self.isSummaryMode_ = false
    self.jumpDuskDisabled_ = false
    self.clockMenuOpen_ = false
    self.moreMenuOpen_ = false
    self.currentAction_ = nil
    self.currentCookBar_ = nil
    self.cookVipPulsePhase_ = 0.0
    self.cookVipTargetKind_ = nil
    self.currentEraYear_ = 2015
    self.noticeTimer_ = 0.0
    self.noticeQueue_ = {}
    self.currentNotice_ = nil
    self.noticeAnimElapsed_ = 1.0
    self.noticeLastTop_ = 56
    self.tickerTimer_ = 0.0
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

    local initPal = HUDTheme.GetEraPalette(2015)

    -- ========================================================================
    -- 1. 顶部胶片状态主条（时代色竖标 + 现金 + 时钟 + 跳黄昏/日结）+ 紧凑副态行
    -- ========================================================================
    self.eraStripe_ = UI.Panel({
        width = 3,
        height = 20,
        borderRadius = 2,
        backgroundColor = initPal.accent,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.cashLabel_ = HUDTheme.Text({
        text = "¥300",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.textCash,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.cashDeltaLabel_ = HUDTheme.Text({
        id = "hudCashDelta",
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.success,
        visible = false,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.topClockLabel_ = HUDTheme.Text({
        text = "2015 · D1 17:30",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.topPhaseLabel_ = HUDTheme.Text({
        text = "黄昏",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = initPal.accent,
        flexShrink = 0,
        pointerEvents = "none",
    })

    local jumpBtn, jumpLbl, jumpPill, jumpIc = buildTopActionPill("hud_btn_jump_dusk", "moon", "跳黄昏", COLORS.warmOrange, function()
        if self.controlsHidden_ or self.topBarDisabled_ or self.modalHidden_ then
            return
        end
        self.clockMenuOpen_ = false
        self.clockDrawer_:SetVisible(false)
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
    self.jumpDuskIcon_ = jumpIc

    local dayBtn = buildTopActionPill("hud_btn_finish_day", "clock", "日结", COLORS.warmAmber, function()
        if self.controlsHidden_ or self.topBarDisabled_ or self.modalHidden_ then
            return
        end
        self.clockMenuOpen_ = false
        self.clockDrawer_:SetVisible(false)
        if type(self.callbacks_.onFinishDay) == "function" then
            self.callbacks_.onFinishDay()
        end
    end)
    self.finishDayBtn_ = dayBtn

    -- 顶部时钟轻浮层：收纳跳黄昏与日结（告别顶条开发感重框，同时 100% 保留原有 Widget ID 与 Bot 直点）
    self.clockDrawer_ = HUDTheme.GlassPanel({
        id = "hudClockDrawer",
        paddingHorizontal = 8,
        paddingVertical = 4,
        borderRadius = 14,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.glassBorderStrong,
        flexDirection = "row",
        alignItems = "center",
        gap = 6,
        visible = false,
        pointerEvents = "auto",
        children = {
            self.jumpDuskBtn_,
            self.finishDayBtn_,
        },
    })

    local clockTogglePill = UI.Panel({
        id = "hud_btn_clock_menu",
        minHeight = 40,
        paddingHorizontal = 6,
        flexDirection = "row",
        alignItems = "center",
        gap = 5,
        borderRadius = 12,
        backgroundColor = COLORS.transparent,
        pointerEvents = "auto",
        onClick = function()
            if self.controlsHidden_ or self.topBarDisabled_ or self.modalHidden_ then
                return
            end
            self.clockMenuOpen_ = not self.clockMenuOpen_
            self.clockDrawer_:SetVisible(self.clockMenuOpen_)
        end,
        children = {
            self.topClockLabel_,
            self.topPhaseLabel_,
            VectorIcons.Icon("chevron_down", { size = 12, color = COLORS.textSecondary }),
        },
    })

    self.topCapsule_ = HUDTheme.GlassPanel({
        id = "hudTopCapsule",
        minHeight = 44,
        paddingHorizontal = 12,
        borderRadius = 22,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = { initPal.accent[1], initPal.accent[2], initPal.accent[3], 92 },
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        pointerEvents = "auto",
        children = {
            self.eraStripe_,
            self.cashLabel_,
            self.cashDeltaLabel_,
            UI.Panel({
                width = 1,
                height = 16,
                backgroundColor = COLORS.glassBorder,
                flexShrink = 0,
                pointerEvents = "none",
            }),
            clockTogglePill,
        },
    })

    -- 二级紧凑状态行（天气矢量图标 / 声望 / 体力[保留关键字] / 跑道红警）
    self.weatherIcon_ = VectorIcons.Icon("sun", { size = 12, color = COLORS.warmAmber })
    self.weatherLabel_ = HUDTheme.Text({
        text = "晴日",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.weatherBox_ = UI.Panel({
        paddingHorizontal = 7,
        paddingVertical = 2,
        gap = 4,
        borderRadius = 999,
        backgroundColor = COLORS.warmAmberSoft,
        borderColor = { COLORS.warmAmber[1], COLORS.warmAmber[2], COLORS.warmAmber[3], 112 },
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        flexShrink = 0,
        pointerEvents = "none",
        children = { self.weatherIcon_, self.weatherLabel_ },
    })

    self.repLabel_ = HUDTheme.Text({
        text = "声望 0",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        flexShrink = 0,
        pointerEvents = "none",
    })

    self.staminaLabel_ = HUDTheme.Text({
        text = "体力 100/100",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.success,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.staminaBox_ = UI.Panel({
        id = "hudStaminaBox",
        paddingHorizontal = 7,
        paddingVertical = 2,
        gap = 3,
        borderRadius = 999,
        backgroundColor = COLORS.successSoft,
        borderColor = { COLORS.success[1], COLORS.success[2], COLORS.success[3], 118 },
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        flexShrink = 0,
        pointerEvents = "none",
        children = {
            VectorIcons.Icon("bolt", { size = 11, color = COLORS.success }),
            self.staminaLabel_,
        },
    })

    self.runwayLabel_ = HUDTheme.Text({
        text = "跑道 5天",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.success,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.runwayPill_ = UI.Panel({
        height = 24,
        paddingHorizontal = 8,
        borderRadius = 12,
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
        marginVertical = -10,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        visible = false,
        flexShrink = 0,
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

    -- 一级轻量化「时代风口词条盘」直达胶囊（hud_btn_synergy：空槽亮琥珀呼吸点、飞轮激活亮金色倍率）
    self.synergyHasEmpty_ = false
    self.synergyPulsePhase_ = 0.0
    self.lastSynergyPillKey_ = ""
    self.synergyLabel_ = HUDTheme.Text({
        id = "hudSynergyLabel",
        text = "词条 x1.00",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.synergyDot_ = UI.Panel({
        id = "hudSynergyDot",
        width = 7,
        height = 7,
        borderRadius = 999,
        backgroundColor = COLORS.warmAmber,
        visible = false,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.synergyPill_ = UI.Panel({
        height = 24,
        paddingHorizontal = 8,
        gap = 4,
        borderRadius = 12,
        backgroundColor = { 44, 32, 16, 224 },
        borderColor = { COLORS.warmAmber[1], COLORS.warmAmber[2], COLORS.warmAmber[3], 150 },
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "none",
        children = {
            VectorIcons.Icon("sparkle", { size = 11, color = COLORS.warmAmber }),
            self.synergyLabel_,
            self.synergyDot_,
        },
    })
    self.synergyBtn_ = UI.Panel({
        id = "hud_btn_synergy",
        minHeight = 44,
        marginVertical = -10,
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.transparent,
        flexShrink = 0,
        pointerEvents = "auto",
        onClick = function()
            if self.controlsHidden_ or self.topBarDisabled_ or self.modalHidden_ then
                return
            end
            self:CloseDrawers_()
            if type(self.callbacks_.onOpenSynergy) == "function" then
                self.callbacks_.onOpenSynergy()
            elseif type(self.callbacks_.onOpenLife) == "function" then
                self.callbacks_.onOpenLife()
            end
        end,
        children = { self.synergyPill_ },
    })

    local topSecondaryRow = HUDTheme.GlassPanel({
        id = "hudTopSecondaryRow",
        paddingHorizontal = 9,
        paddingVertical = 4,
        borderRadius = 13,
        backgroundColor = { 21, 18, 16, 186 },
        borderColor = COLORS.glassBorder,
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        pointerEvents = "box-none",
        children = {
            self.weatherBox_,
            UI.Panel({
                flexDirection = "row",
                alignItems = "center",
                gap = 3,
                flexShrink = 0,
                pointerEvents = "none",
                children = {
                    VectorIcons.Icon("star", { size = 11, color = COLORS.warmAmber }),
                    self.repLabel_,
                },
            }),
            self.staminaBox_,
            self.synergyBtn_,
            self.runwayBox_,
        },
    })

    -- ========================================================================
    -- 2. 顶部通知条 & 顶右自动淡出「时代快讯跑马灯」
    -- ========================================================================
    self.noticeLabel_ = HUDTheme.Text({
        text = "",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        maxWidth = 440,
        textAlign = "center",
        pointerEvents = "none",
    })
    self.noticeBar_ = HUDTheme.GlassPanel({
        id = "hudNoticeBar",
        maxWidth = 470,
        overflow = "hidden",
        paddingHorizontal = 14,
        paddingVertical = 7,
        borderRadius = 14,
        borderColor = COLORS.warmAmber,
        backgroundColor = { 34, 24, 15, 236 },
        visible = false,
        pointerEvents = "none",
        children = { self.noticeLabel_ },
    })
    self.noticeWrap_ = UI.Panel({
        id = "hudNoticeWrap",
        position = "absolute",
        top = 56,
        left = 0,
        width = "100%",
        alignItems = "center",
        pointerEvents = "none",
        children = { self.noticeBar_ },
    })

    self.tickerTagLabel_ = HUDTheme.Text({
        text = "时代快讯",
        fontSize = FONT_SIZE.TINY,
        fontWeight = "bold",
        fontColor = COLORS.textDark,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.tickerTextLabel_ = HUDTheme.MultilineLabel({
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.text,
        flexGrow = 1,
        flexShrink = 1,
        lineHeight = 1.28,
        pointerEvents = "none",
    })
    self.tickerBox_ = HUDTheme.GlassPanel({
        id = "hudBreakingTicker",
        position = "absolute",
        top = 12,
        right = 14,
        width = 304,
        maxWidth = "34%",
        paddingHorizontal = 10,
        paddingVertical = 7,
        gap = 6,
        borderRadius = 11,
        backgroundColor = { 24, 20, 17, 224 },
        borderColor = { 242, 169, 73, 130 },
        borderLeftWidth = 3,
        borderLeftColor = COLORS.warmOrange,
        flexDirection = "row",
        alignItems = "center",
        visible = false,
        pointerEvents = "none",
        children = {
            UI.Panel({
                paddingHorizontal = 6,
                paddingVertical = 2,
                borderRadius = 4,
                backgroundColor = COLORS.warmOrange,
                flexShrink = 0,
                pointerEvents = "none",
                children = { self.tickerTagLabel_ },
            }),
            self.tickerTextLabel_,
        },
    })

    -- ========================================================================
    -- 3. 左上极简任务追踪卡（彻底根治 2/62 竖排四行 & 单字孤行断行！）
    -- ========================================================================
    self.questTagLabel_ = HUDTheme.Text({
        text = "主线",
        fontSize = FONT_SIZE.TINY,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.questTagBox_ = UI.Panel({
        paddingHorizontal = 6,
        paddingVertical = 2,
        borderRadius = 4,
        backgroundColor = COLORS.warmAmberSoft,
        borderColor = { COLORS.warmAmber[1], COLORS.warmAmber[2], COLORS.warmAmber[3], 130 },
        borderWidth = 1,
        flexShrink = 0,
        pointerEvents = "none",
        children = { self.questTagLabel_ },
    })
    self.questTitleLabel_ = HUDTheme.Text({
        text = "走出大学南门",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.text,
        whiteSpace = "nowrap",
        minFontSize = 9.0,
        flexGrow = 1,
        flexShrink = 1,
        pointerEvents = "none",
    })
    -- 硬修复 #10 P1 Bug：进度数字置于 flexShrink=0 nowrap 胶囊内，2/62 永不被压成 4 行竖排！
    self.questProgLabel_ = HUDTheme.Text({
        text = "0/1",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textCash,
        whiteSpace = "nowrap",
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.questProgBox_ = UI.Panel({
        paddingHorizontal = 6,
        paddingVertical = 1,
        borderRadius = 999,
        backgroundColor = { 59, 209, 154, 28 },
        borderColor = { 59, 209, 154, 96 },
        borderWidth = 1,
        flexShrink = 0,
        pointerEvents = "none",
        children = { self.questProgLabel_ },
    })

    self.questCollapseLabel_ = HUDTheme.Text({
        text = "-",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textSecondary,
        pointerEvents = "none",
    })
    local collapseBtn = UI.Panel({
        id = "hud_quest_collapse",
        minWidth = 36,
        minHeight = 44,
        marginRight = -8,
        marginVertical = -12,
        backgroundColor = COLORS.transparent,
        flexShrink = 0,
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
                width = 22,
                height = 22,
                borderRadius = 11,
                backgroundColor = { 255, 244, 228, 22 },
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
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.textSecondary,
        lineHeight = 1.35,
        flexGrow = 1,
        flexShrink = 1,
        pointerEvents = "none",
    })
    self.questDistLabel_ = HUDTheme.Text({
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        whiteSpace = "nowrap",
        flexShrink = 0,
        pointerEvents = "none",
    })

    self.timedTextLabel_ = HUDTheme.Text({
        text = "限时委托 · 90s",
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
        trackBgColor = { 255, 255, 255, 32 },
        fillColor = COLORS.danger,
        pointerEvents = "none",
    })
    self.timedBox_ = UI.Panel({
        width = "100%",
        gap = 3,
        paddingTop = 5,
        borderTopWidth = 1,
        borderTopColor = { 224, 83, 78, 64 },
        visible = false,
        pointerEvents = "none",
        children = { self.timedTextLabel_, self.timedBar_ },
    })

    self.questKpiLabel_ = HUDTheme.MultilineLabel({
        id = "hudQuestKpiLabel",
        text = "",
        fontSize = FONT_SIZE.TINY,
        fontWeight = "bold",
        fontColor = COLORS.eraPurple,
        lineHeight = 1.3,
        pointerEvents = "none",
    })
    self.questKpiBox_ = UI.Panel({
        id = "hudQuestKpiBox",
        width = "100%",
        paddingTop = 4,
        borderTopWidth = 1,
        borderTopColor = { 174, 142, 238, 52 },
        visible = false,
        pointerEvents = "none",
        children = { self.questKpiLabel_ },
    })

    self.questBody_ = UI.Panel({
        width = "100%",
        gap = 5,
        pointerEvents = "none",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                pointerEvents = "none",
                children = { self.questHintLabel_, self.questDistLabel_ },
            }),
            self.questKpiBox_,
            self.timedBox_,
        },
    })

    -- 适度加宽至 316px（兼容 >=12pt 手机清晰字阶，消除单字孤行）
    self.questCard_ = HUDTheme.GlassPanel({
        id = "hudQuestTracker",
        width = 316,
        maxWidth = 332,
        paddingHorizontal = 12,
        paddingVertical = 9,
        gap = 5,
        borderRadius = 11,
        backgroundColor = { 21, 18, 16, 208 },
        borderColor = COLORS.glassBorder,
        borderLeftWidth = 3,
        borderLeftColor = COLORS.warmAmber,
        pointerEvents = "auto",
        onClick = function()
            if self.controlsHidden_ or self.topBarDisabled_ or self.modalHidden_ then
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
                gap = 6,
                pointerEvents = "box-none",
                children = {
                    self.questTagBox_,
                    self.questTitleLabel_,
                    self.questProgBox_,
                    collapseBtn,
                },
            }),
            self.questBody_,
        },
    })

    -- ========================================================================
    -- 4. 右下上下文大交互按钮（保留兼容单键与 Bot）+ 全新 3 键铁板手艺条 + 15s Fever 条
    -- ========================================================================
    self.actionIcon_ = VectorIcons.Icon("flame", { size = 15, color = COLORS.warmOrange })
    self.actionTagLabel_ = HUDTheme.Text({
        text = "烤制",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmOrange,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.actionMainLabel_ = HUDTheme.Text({
        text = "翻面撒酱",
        fontSize = FONT_SIZE.TITLE,
        fontWeight = "bold",
        fontColor = COLORS.text,
        flexShrink = 0,
        pointerEvents = "none",
    })
    self.actionSubLabel_ = HUDTheme.Text({
        text = "",
        fontSize = FONT_SIZE.CAPTION,
        fontColor = COLORS.textSecondary,
        maxWidth = 220,
        textAlign = "center",
        visible = false,
        pointerEvents = "none",
    })
    self.actionProgBar_ = UI.ProgressBar({
        width = "100%",
        height = 6,
        value = 0.0,
        max = 1.0,
        borderRadius = 3,
        trackBgColor = { 255, 244, 224, 38 },
        fillColor = COLORS.warmOrange,
        pointerEvents = "none",
    })
    self.actionGoldenZone_ = UI.Panel({
        id = "hudActionGoldenZone",
        position = "absolute",
        top = 0,
        left = "62%",
        width = "36%",
        height = 8,
        borderRadius = 3,
        backgroundColor = { 255, 215, 76, 132 },
        borderColor = { 255, 242, 168, 245 },
        borderWidth = 1,
        visible = false,
        pointerEvents = "none",
    })
    self.actionProgWrap_ = UI.Panel({
        id = "hudActionProgWrap",
        width = "100%",
        height = 8,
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
        bottom = 78,
        minWidth = 156,
        minHeight = 56,
        maxWidth = 268,
        paddingHorizontal = 16,
        paddingVertical = 9,
        gap = 4,
        borderRadius = 18,
        overflow = "hidden",
        backgroundColor = { 56, 30, 14, 240 },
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
                gap = 6,
                pointerEvents = "none",
                children = {
                    self.actionIcon_,
                    self.actionTagLabel_,
                    UI.Panel({ width = 1, height = 12, backgroundColor = COLORS.glassBorderStrong, pointerEvents = "none" }),
                    self.actionMainLabel_,
                },
            }),
            self.actionSubLabel_,
            self.actionProgWrap_,
        },
    })

    -- 全新 3 键铁板手艺操作条（加料/蛋肠 · 刷酱/辣 · 翻面出餐 + 15s 烟火 Fever 燃能条）
    local function buildCookCraftBtn(id, iconName, text, accentCol, actionKind)
        local lbl = HUDTheme.Text({
            text = text,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = COLORS.text,
            flexShrink = 0,
            pointerEvents = "none",
        })
        local btn = UI.Panel({
            id = id,
            minWidth = 96,
            minHeight = 52,
            paddingHorizontal = 12,
            paddingVertical = 8,
            gap = 5,
            borderRadius = 14,
            backgroundColor = COLORS.glassBgStrong,
            borderColor = accentCol,
            borderWidth = 1,
            boxShadow = HUDTheme.SHADOW.BUTTON,
            flexDirection = "row",
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "auto",
            onClick = function()
                self:TriggerCookAction(actionKind)
            end,
            children = {
                VectorIcons.Icon(iconName, { size = 15, color = accentCol, strokeWidth = 1.8 }),
                lbl,
            },
        })
        return btn, lbl
    end

    local btnTop, lblTop = buildCookCraftBtn("hud_cook_btn_topping", "sparkle", "加料/蛋肠", COLORS.techBlue, "topping")
    local btnSauce, lblSauce = buildCookCraftBtn("hud_cook_btn_sauce", "flame", "刷酱/辣", COLORS.coral, "sauce")
    local btnFlip, lblFlip = buildCookCraftBtn("hud_cook_btn_flip", "bolt", "翻面出餐", COLORS.warmOrange, "flip")
    self.cookBtnTopping_ = btnTop
    self.cookLblTopping_ = lblTop
    self.cookBtnSauce_ = btnSauce
    self.cookLblSauce_ = lblSauce
    self.cookBtnFlip_ = btnFlip
    self.cookLblFlip_ = lblFlip

    self.cookFeverLabel_ = HUDTheme.Text({
        id = "hudCookFeverLabel",
        text = "烟火燃能 · 连击 3 次引爆 15s FEVER",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        pointerEvents = "none",
    })
    self.cookFeverBar_ = UI.ProgressBar({
        id = "hudCookFeverBar",
        width = "100%",
        height = 6,
        value = 0.0,
        max = 1.0,
        borderRadius = 3,
        trackBgColor = { 255, 240, 210, 36 },
        fillColor = COLORS.warmOrange,
        pointerEvents = "none",
    })
    self.cookFeverWrap_ = HUDTheme.GlassPanel({
        id = "hudCookFeverWrap",
        width = "100%",
        paddingHorizontal = 11,
        paddingVertical = 6,
        gap = 4,
        borderRadius = 11,
        backgroundColor = { 46, 24, 16, 232 },
        borderColor = COLORS.warmOrange,
        borderWidth = 1,
        pointerEvents = "none",
        children = {
            self.cookFeverLabel_,
            self.cookFeverBar_,
        },
    })

    self.cookVipLabel_ = HUDTheme.Text({
        id = "hudCookVipLabel",
        text = "以做代说 · 铁板特供契机",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        pointerEvents = "none",
    })
    self.cookVipBanner_ = HUDTheme.GlassPanel({
        id = "hudCookVipBanner",
        paddingHorizontal = 12,
        paddingVertical = 5,
        gap = 6,
        borderRadius = 999,
        backgroundColor = { 74, 42, 14, 244 },
        borderColor = COLORS.textGold,
        borderWidth = 2,
        flexDirection = "row",
        alignItems = "center",
        visible = false,
        pointerEvents = "none",
        children = {
            VectorIcons.Icon("sparkle", { size = 13, color = COLORS.textGold }),
            self.cookVipLabel_,
        },
    })

    self.cookBarWrap_ = UI.Panel({
        id = "hudCookCraftBar",
        position = "absolute",
        right = 16,
        bottom = 78,
        gap = 6,
        alignItems = "flex-end",
        visible = false,
        pointerEvents = "box-none",
        children = {
            self.cookVipBanner_,
            self.cookFeverWrap_,
            UI.Panel({
                flexDirection = "row",
                alignItems = "center",
                gap = 7,
                pointerEvents = "box-none",
                children = {
                    self.cookBtnTopping_,
                    self.cookBtnSauce_,
                    self.cookBtnFlip_,
                },
            }),
        },
    })

    -- ========================================================================
    -- 5. 底部右栏：3+1 拇指极简 HUD（3 大主钮 >=52dp：消息 / 手账 / 经营[+公司] + 1 更多齿轮抽屉）
    --    100% 保留全部既有 Widget ID 与子节点 visible=true，确保手机盲点爽快且 Bot 零回归！
    -- ========================================================================
    local phonePill, phoneLbl, phoneVisual, phoneIc, phoneDot = buildPrimaryDockPill("hud_btn_phone_feed", "phone", "消息", COLORS.warmOrange, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenPhoneFeed) == "function" then
            self.callbacks_.onOpenPhoneFeed()
        end
    end)
    self.phonePill_ = phonePill
    self.phonePillVisual_ = phoneVisual
    self.phonePillLabel_ = phoneLbl
    self.phoneIcon_ = phoneIc
    self.phoneDot_ = phoneDot

    local lifePill, lifeLbl, lifeVisual, lifeIc = buildPrimaryDockPill("hud_btn_life", "life", "手账", COLORS.warmAmber, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenLife) == "function" then
            self.callbacks_.onOpenLife()
        end
    end)
    self.lifePill_ = lifePill
    self.lifePillVisual_ = lifeVisual
    self.lifePillLabel_ = lifeLbl
    self.lifeIcon_ = lifeIc

    local stallPill = buildPrimaryDockPill("hud_pill_stall", "stall", "经营", COLORS.success, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenStall) == "function" then
            self.callbacks_.onOpenStall()
        end
    end)

    local startupPill, startupLbl, startupVisual = buildPrimaryDockPill("hud_pill_startup", "company", "公司", COLORS.techBlue, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenStartup) == "function" then
            self.callbacks_.onOpenStartup()
        end
    end)
    startupPill:SetVisible(false)
    self.startupPill_ = startupPill
    self.startupPillVisual_ = startupVisual
    self.startupPillLabel_ = startupLbl

    -- 「更多 / 齿轮」展开收纳项（通勤 / 任务 / 视角 / 存档 / 设置）
    local travelBtn, travelLbl, travelVisual = buildDrawerToolRow("hud_btn_travel", "travel", "通勤", COLORS.techBlue, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenTravel) == "function" then
            self.callbacks_.onOpenTravel()
        end
    end)
    self.travelPill_ = travelBtn
    self.travelPillVisual_ = travelVisual
    self.travelPillLabel_ = travelLbl

    local questToolBtn = buildDrawerToolRow("hud_pill_quests", "quest", "任务", COLORS.warmAmber, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenQuests) == "function" then
            self.callbacks_.onOpenQuests()
        end
    end)
    local camToolBtn, camLbl = buildDrawerToolRow("hud_pill_camera", "camera", "逛街", COLORS.textSecondary, function()
        if type(self.callbacks_.onCycleCamera) == "function" then
            self.callbacks_.onCycleCamera()
        end
    end)
    self.camBtnLabel_ = camLbl
    local saveToolBtn = buildDrawerToolRow("hud_pill_save", "save", "存档", COLORS.success, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onSave) == "function" then
            self.callbacks_.onSave()
        end
    end)
    local settingsToolBtn = buildDrawerToolRow("hud_btn_settings", "settings", "设置", COLORS.textSecondary, function()
        self:CloseDrawers_()
        if type(self.callbacks_.onOpenSettings) == "function" then
            self.callbacks_.onOpenSettings()
        end
    end)

    self.moreDrawer_ = HUDTheme.GlassPanel({
        id = "hudMoreDrawer",
        position = "absolute",
        right = 14,
        bottom = 72,
        width = 168,
        paddingHorizontal = 8,
        paddingVertical = 8,
        gap = 5,
        borderRadius = 14,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.glassBorderStrong,
        boxShadow = HUDTheme.SHADOW.MODAL,
        visible = false,
        pointerEvents = "auto",
        children = {
            travelBtn,
            questToolBtn,
            camToolBtn,
            saveToolBtn,
            settingsToolBtn,
        },
    })

    local moreBtn, _, _, _, moreDot = buildPrimaryDockPill("hud_btn_more", "settings", "更多", COLORS.textSecondary, function()
        if self.controlsHidden_ or self.modalHidden_ then
            return
        end
        self.moreMenuOpen_ = not self.moreMenuOpen_
        self.moreDrawer_:SetVisible(self.moreMenuOpen_)
    end)
    self.moreBtn_ = moreBtn
    self.moreDot_ = moreDot

    self.bottomDock_ = UI.Panel({
        id = "hudBottomDock",
        position = "absolute",
        right = 14,
        bottom = 12,
        flexDirection = "row",
        alignItems = "center",
        gap = 7,
        pointerEvents = "box-none",
        children = {
            phonePill,
            lifePill,
            stallPill,
            startupPill,
            moreBtn,
        },
    })

    -- ========================================================================
    -- 6. 组装全透 SafeAreaView（nativeMenuInset = true 避让 TapTap 胶囊）
    -- ========================================================================
    self.topLeftStack_ = UI.Panel({
        id = "hudTopLeftStack",
        position = "absolute",
        top = 10,
        left = 12,
        gap = 5,
        alignItems = "flex-start",
        pointerEvents = "box-none",
        children = { self.topCapsule_, self.clockDrawer_, topSecondaryRow, self.questCard_ },
    })

    self.container_ = UI.Panel({
        id = "minimalHudContainer",
        width = "100%",
        height = "100%",
        pointerEvents = "box-none",
        children = {
            self.topLeftStack_,
            self.tickerBox_,
            self.noticeWrap_,
            self.actionBtn_,
            self.cookBarWrap_,
            self.moreDrawer_,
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

    ModalStack.GetDefault():Bind({ minimalHud = self })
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

--- 动态切换年代主题色彩（2008 / 2015 / 2018 / 2020 / 2023 / 2030+）
---@param year number
function MinimalHUD:SetEraYear(year)
    local y = math.floor(tonumber(year) or 2015)
    if y == self.currentEraYear_ then
        return
    end
    self.currentEraYear_ = y
    local pal = HUDTheme.GetEraPalette(y)
    self.eraStripe_.props.backgroundColor = pal.accent
    self.topPhaseLabel_.props.fontColor = pal.accent
    self.topCapsule_.props.borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 102 }
end

--- 更新顶栏一级「词条」直达胶囊状态（空槽亮琥珀呼吸点，激活飞轮高亮金色倍率）
---@param mult number|nil 当前综合/飞轮倍率（如 1.00 / 1.65）
---@param emptySlots integer|nil 当前未装配空槽数量
---@param comboName? string|nil 当前已激活主飞轮组合名
function MinimalHUD:SetSynergyPillState(mult, emptySlots, comboName)
    local mVal = tonumber(mult) or 1.0
    local emptyCnt = math.max(0, math.floor(tonumber(emptySlots) or 0))
    local hasCombo = (type(comboName) == "string" and comboName ~= "") or (mVal >= 1.05)
    local key = string.format("%" .. ".2f|%d|%s", mVal, emptyCnt, hasCombo and "C" or "N")
    self.synergyHasEmpty_ = (emptyCnt > 0)
    self.synergyDot_:SetVisible(self.synergyHasEmpty_)
    if key == self.lastSynergyPillKey_ then
        return
    end
    self.lastSynergyPillKey_ = key
    if hasCombo then
        self.synergyLabel_:SetText(string.format("词条 x%" .. ".2f", mVal))
        self.synergyLabel_.props.fontColor = COLORS.textGold
        self.synergyPill_.props.backgroundColor = { 76, 46, 14, 240 }
        self.synergyPill_.props.borderColor = COLORS.textGold
    elseif emptyCnt > 0 then
        self.synergyLabel_:SetText(string.format("词条·空%d", emptyCnt))
        self.synergyLabel_.props.fontColor = COLORS.warmAmber
        self.synergyPill_.props.backgroundColor = { 48, 34, 16, 232 }
        self.synergyPill_.props.borderColor = COLORS.warmAmber
    else
        self.synergyLabel_:SetText(string.format("词条 x%" .. ".2f", mVal))
        self.synergyLabel_.props.fontColor = COLORS.textSecondary
        self.synergyPill_.props.backgroundColor = { 34, 28, 22, 212 }
        self.synergyPill_.props.borderColor = COLORS.glassBorderStrong
    end
end

--- 更新手机未读数红点状态（可供外部服务直接调用）
---@param count integer
function MinimalHUD:SetUnreadFeedCount(count)
    local n = math.max(0, math.floor(tonumber(count) or 0))
    if self.phoneDot_ then
        self.phoneDot_:SetVisible(n > 0)
    end
end

--- 顶部右侧推送一条自动淡出的「时代快讯 / 街头传闻」跑马灯（低打扰、不抢焦点）
---@param text string
---@param eraTag? string
---@param duration? number
function MinimalHUD:PushBreakingNews(text, eraTag, duration)
    if type(text) ~= "string" or text == "" then
        return
    end
    self.tickerTagLabel_:SetText(HUDTheme.CleanTagText(eraTag or "时代快讯"))
    self.tickerTextLabel_:SetText(HUDTheme.SafeText(text))
    self.tickerTimer_ = tonumber(duration) or 4.5
    self.tickerBox_:SetVisible(true)
end

function MinimalHUD:CloseDrawers_()
    if self.clockMenuOpen_ then
        self.clockMenuOpen_ = false
        self.clockDrawer_:SetVisible(false)
    end
    if self.moreMenuOpen_ then
        self.moreMenuOpen_ = false
        self.moreDrawer_:SetVisible(false)
    end
end

---@param actionKind string
function MinimalHUD:TriggerCookAction(actionKind)
    if self.controlsHidden_ or self.modalHidden_ then
        return
    end
    local st = self.currentCookBar_
    if st ~= nil and type(st.onCookAction) == "function" then
        st.onCookAction(actionKind)
        return
    end
    if type(self.callbacks_.onCookAction) == "function" then
        self.callbacks_.onCookAction(actionKind)
        return
    end
    self:TriggerContextAction()
end

--- 更新 3 键铁板手艺条与 15s 烟火 Fever 燃能条（与 hudContextActionBtn 协同）
---@param state MinimalHUDCookBarState|nil
function MinimalHUD:SetCookBarState(state)
    if type(state) ~= "table" or state.visible ~= true then
        self.currentCookBar_ = nil
        self.cookVipTargetKind_ = nil
        if self.cookVipBanner_ ~= nil then
            self.cookVipBanner_:SetVisible(false)
        end
        if self.cookBarWrap_ ~= nil then
            self.cookBarWrap_:SetVisible(false)
        end
        if self.actionBtn_ ~= nil and self.currentAction_ ~= nil and (not self.controlsHidden_) and (not self.modalHidden_) then
            self.actionBtn_:SetVisible(true)
        end
        return
    end

    self.currentCookBar_ = state
    local showBar = (not self.controlsHidden_) and (not self.modalHidden_)
    self.cookBarWrap_:SetVisible(showBar)
    -- 3 键手艺条显示时让位，避免与旧单键按钮在右下角重叠
    if showBar and self.actionBtn_ ~= nil then
        self.actionBtn_:SetVisible(false)
    end

    local stage = tostring(state.stage or "flip")
    local combo = math.max(0, math.floor(tonumber(state.combo) or 0))
    local feverTimer = math.max(0.0, tonumber(state.feverTimer) or 0.0)
    local feverMax = math.max(0.1, tonumber(state.feverMax) or 15.0)
    local isFever = feverTimer > 0.05
    local inGolden = state.inGolden == true
    local vip = type(state.vipPrompt) == "table" and state.vipPrompt or nil
    local vipKind = (vip ~= nil) and tostring(vip.actionKind or "") or ""
    local vipLabel = (vip ~= nil and type(vip.label) == "string" and vip.label ~= "") and HUDTheme.SafeText(vip.label) or nil

    -- VIP「以做代说」铁板特供高亮（如林默暴雨夜「多加一颗蛋·免单」/ 陆志远被裁夜「狠刷两勺暴辣酱」）
    self.cookLblTopping_:SetText((vipKind == "topping" and vipLabel) or "加料/蛋肠")
    self.cookLblSauce_:SetText((vipKind == "sauce" and vipLabel) or "刷酱/辣")
    self.cookLblFlip_:SetText((vipKind == "flip" and vipLabel) or "翻面出餐")

    if vip ~= nil and vipKind ~= "" then
        self.cookVipTargetKind_ = vipKind
        local defaultHint = (vipKind == "topping")
            and "暴雨夜熟客契机 · 点「加料」无声改写命运"
            or ((vipKind == "sauce") and "深夜老友契机 · 点「刷酱」狠加暴辣递台阶" or "特殊熟客在摊前 · 铁板手艺即剧情抉择")
        self.cookVipLabel_:SetText(HUDTheme.SafeText(vip.subLabel or vip.hint or vipLabel or defaultHint))
        self.cookVipBanner_:SetVisible(true)
    else
        self.cookVipTargetKind_ = nil
        self.cookVipBanner_:SetVisible(false)
    end

    local function styleCookKey(btn, lbl, active, isVipKey, accentCol, activeBg)
        if isVipKey then
            btn.props.backgroundColor = { 92, 50, 14, 250 }
            btn.props.borderColor = COLORS.textGold
            btn.props.borderWidth = 2
            lbl.props.fontColor = COLORS.textGold
        else
            btn.props.backgroundColor = active and activeBg or COLORS.glassBgStrong
            btn.props.borderColor = active and accentCol or COLORS.glassBorder
            btn.props.borderWidth = active and 2 or 1
            lbl.props.fontColor = active and COLORS.textGold or COLORS.textSecondary
        end
    end

    styleCookKey(self.cookBtnTopping_, self.cookLblTopping_, stage == "topping", vipKind == "topping", COLORS.techBlue, { 20, 48, 66, 242 })
    styleCookKey(self.cookBtnSauce_, self.cookLblSauce_, stage == "sauce", vipKind == "sauce", COLORS.coral, { 68, 24, 30, 242 })
    styleCookKey(self.cookBtnFlip_, self.cookLblFlip_, stage == "flip" or inGolden or isFever, vipKind == "flip",
        inGolden and COLORS.textGold or COLORS.warmOrange,
        inGolden and { 88, 48, 16, 248 } or { 62, 34, 16, 242 })

    local synTag = (type(state.synergyLabel) == "string" and state.synergyLabel ~= "")
        and (" · " .. HUDTheme.SafeText(state.synergyLabel))
        or ""
    if isFever then
        local ratio = math.max(0.0, math.min(1.0, feverTimer / feverMax))
        self.cookFeverLabel_:SetText(string.format("烟火 FEVER 爆发中 · %.1fs · x%d%s", feverTimer, math.max(1, combo), synTag))
        self.cookFeverBar_.props.fillColor = COLORS.coral
        if type(self.cookFeverBar_.SetValue) == "function" then
            self.cookFeverBar_:SetValue(ratio)
        else
            self.cookFeverBar_.props.value = ratio
        end
        self.cookFeverWrap_.props.borderColor = COLORS.coral
    else
        local ratio = math.max(0.0, math.min(1.0, combo / 3.0))
        local remain = math.max(1, 3 - combo)
        self.cookFeverLabel_:SetText(combo > 0
            and string.format("烟火燃能 · 连击 x%d（再连 %d 次引爆 FEVER）%s", combo, remain, synTag)
            or ("铁板手艺 · 加料 → 刷酱 → 黄金区翻面" .. synTag))
        self.cookFeverBar_.props.fillColor = COLORS.warmOrange
        if type(self.cookFeverBar_.SetValue) == "function" then
            self.cookFeverBar_:SetValue(ratio)
        else
            self.cookFeverBar_.props.value = ratio
        end
        self.cookFeverWrap_.props.borderColor = COLORS.warmOrange
    end
end

--- 全屏/半屏模态开启时自动隐藏全部背景 HUD（根治 after_06~12 背景脏漏，由 ModalStack 驱动）
---@param hidden boolean
function MinimalHUD:SetModalHidden(hidden)
    local hide = hidden == true
    if hide == self.modalHidden_ then
        return
    end
    self.modalHidden_ = hide
    if hide then
        self:CloseDrawers_()
        self.topLeftStack_:SetVisible(false)
        self.bottomDock_:SetVisible(false)
        self.actionBtn_:SetVisible(false)
        self.cookBarWrap_:SetVisible(false)
        self.tickerBox_:SetVisible(false)
    else
        self.topLeftStack_:SetVisible(true)
        if not self.controlsHidden_ then
            self.bottomDock_:SetVisible(true)
            local hasCookBar = self.currentCookBar_ ~= nil and self.currentCookBar_.visible == true
            self.cookBarWrap_:SetVisible(hasCookBar)
            self.actionBtn_:SetVisible((not hasCookBar) and (self.currentAction_ ~= nil))
            if self.tickerTimer_ > 0.0 then
                self.tickerBox_:SetVisible(true)
            end
        end
    end
    self:SyncTopBarInteractive_()
end

function MinimalHUD:SyncTopBarInteractive_()
    local blocked = self.controlsHidden_ or self.topBarDisabled_ or self.modalHidden_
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

---@param disabled boolean
function MinimalHUD:SetTopBarDisabled(disabled)
    local want = disabled == true
    if want == self.topBarDisabled_ then
        return
    end
    self.topBarDisabled_ = want
    if want then
        self:CloseDrawers_()
    end
    self:SyncTopBarInteractive_()
end

---@param hidden boolean
function MinimalHUD:SetControlsHidden(hidden)
    local hide = hidden == true
    if hide == self.controlsHidden_ then
        return
    end
    self.controlsHidden_ = hide
    if hide then
        self:CloseDrawers_()
        self.bottomDock_:SetVisible(false)
        self.actionBtn_:SetVisible(false)
        self.cookBarWrap_:SetVisible(false)
        self.tickerBox_:SetVisible(false)
    elseif not self.modalHidden_ then
        self.bottomDock_:SetVisible(true)
        local hasCookBar = self.currentCookBar_ ~= nil and self.currentCookBar_.visible == true
        self.cookBarWrap_:SetVisible(hasCookBar)
        self.actionBtn_:SetVisible((not hasCookBar) and (self.currentAction_ ~= nil))
        if self.tickerTimer_ > 0.0 then
            self.tickerBox_:SetVisible(true)
        end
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

---@param item MinimalHUDNoticeItem
function MinimalHUD:DisplayNoticeItem_(item)
    self.currentNotice_ = item
    local isCrit = (item.level == "critical")
    local disp = item.text
    if item.count > 1 then
        disp = string.format("%s (x%d)", disp, item.count)
    end
    if isCrit and not string.find(disp, "警报", 1, true) then
        disp = "警报 · " .. disp
    end
    self.noticeLabel_:SetText(disp)
    if isCrit then
        self.noticeLabel_.props.fontColor = COLORS.textGold
        self.noticeBar_.props.borderColor = COLORS.danger
        self.noticeBar_.props.borderWidth = 2
        self.noticeBar_.props.backgroundColor = { 66, 18, 20, 244 }
    else
        self.noticeLabel_.props.fontColor = COLORS.textGold
        self.noticeBar_.props.borderColor = COLORS.warmAmber
        self.noticeBar_.props.borderWidth = 1
        self.noticeBar_.props.backgroundColor = { 34, 24, 15, 236 }
    end
    self.noticeTimer_ = item.duration
    self.noticeAnimElapsed_ = 0.0
    self.noticeLastTop_ = 44
    self.noticeWrap_:SetStyle({ top = 44 })
    self.noticeBar_:SetVisible(true)
end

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
    local prio = math.floor(tonumber(cfg.priority) or (isCrit and 10 or 1))
    local cat = cfg.category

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

    if self.currentNotice_ == nil then
        self:DisplayNoticeItem_(newItem)
        return
    end
    if isCrit and self.currentNotice_.level ~= "critical" then
        self:DisplayNoticeItem_(newItem)
        return
    end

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

---@param dt number
function MinimalHUD:Update(dt)
    local step = tonumber(dt) or 0.0
    if step <= 0.0 then
        return
    end

    -- 1. 顶部通知条滑入与轮播
    if self.noticeTimer_ > 0.0 then
        if self.noticeAnimElapsed_ < 0.18 then
            self.noticeAnimElapsed_ = math.min(0.18, self.noticeAnimElapsed_ + step)
            local t = self.noticeAnimElapsed_ / 0.18
            local eased = 1.0 - (1.0 - t) * (1.0 - t) * (1.0 - t)
            local topVal = math.floor(44 + 12 * eased + 0.5)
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

    -- 2. 时代快讯跑马灯自动淡出
    if self.tickerTimer_ > 0.0 then
        self.tickerTimer_ = self.tickerTimer_ - step
        if self.tickerTimer_ <= 0.0 then
            self.tickerTimer_ = 0.0
            self.tickerBox_:SetVisible(false)
        end
    end

    -- 3. 现金跳字弹性回落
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

    -- 4. 黄金暴击靶区柔和呼吸脉冲 + VIP 特供按键金色脉冲边框
    if self.inGoldenZone_ and self.actionBtn_:IsVisible() then
        self.goldenPulsePhase_ = self.goldenPulsePhase_ + step * 9.0
        local wave = 0.5 + 0.5 * math.sin(self.goldenPulsePhase_)
        local alpha = math.floor(170 + 70 * wave + 0.5)
        self.actionGoldenZone_.props.backgroundColor = { 255, 224, 96, alpha }
    end
    if self.cookVipTargetKind_ ~= nil and self.cookBarWrap_:IsVisible() then
        self.cookVipPulsePhase_ = self.cookVipPulsePhase_ + step * 7.5
        local wave = 0.5 + 0.5 * math.sin(self.cookVipPulsePhase_)
        local glowA = math.floor(175 + 80 * wave + 0.5)
        local targetBtn = (self.cookVipTargetKind_ == "topping") and self.cookBtnTopping_
            or ((self.cookVipTargetKind_ == "sauce") and self.cookBtnSauce_ or self.cookBtnFlip_)
        if targetBtn ~= nil then
            targetBtn.props.borderColor = { 255, 224, 122, glowA }
        end
        if self.cookVipBanner_ ~= nil then
            self.cookVipBanner_.props.borderColor = { 255, 224, 122, glowA }
        end
    end
    if self.synergyHasEmpty_ and self.synergyDot_ ~= nil and self.synergyDot_:IsVisible() then
        self.synergyPulsePhase_ = self.synergyPulsePhase_ + step * 5.2
        local w = 0.5 + 0.5 * math.sin(self.synergyPulsePhase_)
        self.synergyDot_.props.backgroundColor = { 255, 206, 84, math.floor(135 + 120 * w + 0.5) }
    end
end

---@param view MinimalHUDStateView
function MinimalHUD:Refresh(view)
    if type(view) ~= "table" then
        return
    end

    if view.synergyMult ~= nil or view.synergyEmptySlots ~= nil or view.synergyComboName ~= nil then
        self:SetSynergyPillState(view.synergyMult, view.synergyEmptySlots, view.synergyComboName)
    end

    -- 1. 年代氛围色同步 + 时钟与时段
    local year = math.floor(tonumber(view.eraYear) or 2015)
    self:SetEraYear(year)
    local day = math.floor(tonumber(view.day) or 1)
    local clockStr = string.format("%d · D%d %s", year, day, HUDTheme.FormatClock(view.hour or 17.5))
    if clockStr ~= self.lastClockStr_ then
        self.lastClockStr_ = clockStr
        self.topClockLabel_:SetText(clockStr)
    end
    if view.phaseLabel then
        self.topPhaseLabel_:SetText(HUDTheme.CleanTagText(view.phaseLabel))
    end

    -- 2. 天气图标 + 无括号简洁词
    local isRain = (view.weather == "rain")
    local rawWLabel = (type(view.weatherLabel) == "string" and view.weatherLabel ~= "")
        and HUDTheme.CleanTagText(view.weatherLabel)
        or (isRain and "阵雨" or "晴")
    local isNight = string.find(rawWLabel, "夜", 1, true) ~= nil
    local wKey = (isRain and "R:" or (isNight and "N:" or "D:")) .. rawWLabel
    if wKey ~= self.lastWeatherKey_ then
        self.lastWeatherKey_ = wKey
        self.weatherLabel_:SetText(rawWLabel)
        local wCol = isRain and COLORS.warning or (isNight and COLORS.techBlue or COLORS.warmAmber)
        local wBg = isRain and COLORS.warningSoft or (isNight and COLORS.techBlueSoft or COLORS.warmAmberSoft)
        self.weatherIcon_:SetName(isRain and "rain" or (isNight and "moon" or "sun"))
        self.weatherIcon_:SetColor(wCol)
        self.weatherLabel_.props.fontColor = wCol
        self.weatherBox_.props.borderColor = { wCol[1], wCol[2], wCol[3], 120 }
        self.weatherBox_.props.backgroundColor = wBg
    end

    -- 3. 现金、声望与体力（严格保留 "体力" 关键字供自动化断言）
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
        local sc = stam < 20 and COLORS.danger or (stam < 50 and COLORS.warning or COLORS.success)
        local sb = stam < 20 and COLORS.dangerSoft or (stam < 50 and COLORS.warningSoft or COLORS.successSoft)
        self.staminaLabel_.props.fontColor = sc
        self.staminaBox_.props.borderColor = { sc[1], sc[2], sc[3], 125 }
        self.staminaBox_.props.backgroundColor = sb
    end

    -- 3b. 跳黄昏按钮保持固定语义（保留 "跳黄昏" 关键字，无方括号）
    local hourNum = tonumber(view.hour) or 17.5
    local duskPassed = (hourNum >= 17.5)
    self.isSummaryMode_ = false
    if duskPassed ~= self.jumpDuskDisabled_ then
        self.jumpDuskDisabled_ = duskPassed
        self.jumpDuskLabel_:SetText("跳黄昏")
        if duskPassed then
            self.jumpDuskLabel_.props.fontColor = COLORS.textMuted
            self.jumpDuskIcon_:SetColor(COLORS.textMuted)
            self.jumpDuskPill_.props.borderColor = COLORS.glassBorder
            self.jumpDuskPill_.props.backgroundColor = { 30, 26, 23, 150 }
        else
            self.jumpDuskLabel_.props.fontColor = COLORS.warmOrange
            self.jumpDuskIcon_:SetColor(COLORS.warmOrange)
            self.jumpDuskPill_.props.borderColor = { COLORS.warmOrange[1], COLORS.warmOrange[2], COLORS.warmOrange[3], 160 }
            self.jumpDuskPill_.props.backgroundColor = { 46, 33, 22, 224 }
        end
    end

    -- 4. 创业跑道 / 查封负债
    if view.bankruptSealed == true then
        local debt = tonumber(view.personalDebt) or 0.0
        if debt > 0.5 then
            self.runwayLabel_:SetText("查封 债" .. HUDTheme.FormatMoneyExact(debt))
            self.runwayLabel_.props.fontColor = COLORS.danger
            self.runwayPill_.props.borderColor = COLORS.danger
            self.runwayPill_.props.backgroundColor = COLORS.dangerSoft
        else
            self.runwayLabel_:SetText("查封 · 可重启")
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

    -- 4b. 底部公司入口动态高亮（无方括号）
    if self.startupPill_ ~= nil then
        local showCompanyPill = (view.officeRented == true) or (view.bankruptSealed == true)
        self.startupPill_:SetVisible(showCompanyPill)
        if showCompanyPill then
            local lowRunway = (type(view.runwayDays) == "number" and view.runwayDays <= 2.0)
            local lblText = "公司"
            local fg = COLORS.techBlue
            local bd = COLORS.techBlue
            if view.bankruptSealed == true or lowRunway then
                lblText = "公司!"
                fg = COLORS.danger
                bd = COLORS.danger
            elseif view.canPitchVc == true or view.canPivotOpc == true then
                lblText = "融资"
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

    -- 4c. 底部手账/人生蓝图可研提示
    if self.lifePill_ ~= nil then
        local hasBp = (view.hasBlueprintUnlock == true)
        local lifeKey = hasBp and "bp_ready" or "normal"
        if lifeKey ~= self.lastLifePillKey_ then
            self.lastLifePillKey_ = lifeKey
            if hasBp then
                self.lifePillLabel_:SetText("手账·研")
                self.lifePillLabel_.props.fontColor = COLORS.textGold
                self.lifePillVisual_.props.borderColor = COLORS.warmAmber
            else
                self.lifePillLabel_:SetText("手账")
                self.lifePillLabel_.props.fontColor = COLORS.text
                self.lifePillVisual_.props.borderColor = COLORS.glassBorderStrong
            end
        end
    end

    local q = view.trackedQuest
    local isPhoneQuest = (view.phoneQuestHighlight == true)
        or (type(q) == "table" and q.objectiveType == "phone_feed")
    local isOuterQuest = (view.travelQuestHighlight == true)
    if not isOuterQuest and type(q) == "table" then
        if q.isOuterTarget == true then
            isOuterQuest = true
        elseif type(q.targetPos) == "table" then
            local tx = math.abs(tonumber(q.targetPos.x) or 0.0)
            local tz = tonumber(q.targetPos.z) or 0.0
            if tx > 29.0 or tz > 29.0 then
                isOuterQuest = true
            end
        end
    end

    -- 4d. 底部消息入口（红点 + 暖金主线高亮，无方括号）
    if self.phonePill_ ~= nil then
        local unread = math.floor(tonumber(view.phoneUnreadCount) or 0)
        self.phoneDot_:SetVisible(unread > 0 or isPhoneQuest)
        local phoneKey = isPhoneQuest and "mainline" or ((unread > 0) and "unread" or "normal")
        if phoneKey ~= self.lastPhonePillKey_ then
            self.lastPhonePillKey_ = phoneKey
            if isPhoneQuest then
                self.phonePillLabel_:SetText("消息·主线")
                self.phonePillLabel_.props.fontColor = COLORS.textGold
                self.phonePillVisual_.props.borderColor = COLORS.warmOrange
                self.phonePillVisual_.props.borderWidth = 2
                self.phonePillVisual_.props.backgroundColor = { 66, 38, 16, 240 }
            elseif unread > 0 then
                self.phonePillLabel_:SetText("消息·新")
                self.phonePillLabel_.props.fontColor = COLORS.textGold
                self.phonePillVisual_.props.borderColor = COLORS.warmOrange
                self.phonePillVisual_.props.borderWidth = 1
                self.phonePillVisual_.props.backgroundColor = { 48, 30, 16, 232 }
            else
                self.phonePillLabel_:SetText("消息")
                self.phonePillLabel_.props.fontColor = COLORS.text
                self.phonePillVisual_.props.borderColor = COLORS.glassBorderStrong
                self.phonePillVisual_.props.borderWidth = 1
                self.phonePillVisual_.props.backgroundColor = COLORS.glassBgStrong
            end
        end
    end

    -- 4e. 更多抽屉内通勤入口 + 更多红点高亮
    if self.moreDot_ ~= nil then
        self.moreDot_:SetVisible(isOuterQuest)
    end
    if self.travelPill_ ~= nil then
        local uCnt = math.floor(tonumber(view.unlockedDistrictCount) or 0)
        local travelKey = isOuterQuest and "outer_target" or ((uCnt > 0) and "unlocked" or "core")
        if travelKey ~= self.lastTravelPillKey_ then
            self.lastTravelPillKey_ = travelKey
            if isOuterQuest then
                self.travelPillLabel_:SetText("通勤·直达")
                self.travelPillLabel_.props.fontColor = COLORS.textGold
                self.travelPillVisual_.props.borderColor = COLORS.warmOrange
                self.travelPillVisual_.props.borderWidth = 2
                self.travelPillVisual_.props.backgroundColor = { 56, 34, 16, 238 }
            elseif uCnt > 0 then
                self.travelPillLabel_:SetText("通勤")
                self.travelPillLabel_.props.fontColor = COLORS.techBlue
                self.travelPillVisual_.props.borderColor = { COLORS.techBlue[1], COLORS.techBlue[2], COLORS.techBlue[3], 160 }
                self.travelPillVisual_.props.borderWidth = 1
                self.travelPillVisual_.props.backgroundColor = COLORS.glassCard
            else
                self.travelPillLabel_:SetText("通勤")
                self.travelPillLabel_.props.fontColor = COLORS.text
                self.travelPillVisual_.props.borderColor = COLORS.glassBorder
                self.travelPillVisual_.props.borderWidth = 1
                self.travelPillVisual_.props.backgroundColor = COLORS.glassCard
            end
        end
    end

    -- 5. 相机模式文字（紧凑极简无括号）
    if view.cameraModeLabel and view.cameraModeLabel ~= "" then
        self.camBtnLabel_:SetText(HUDTheme.CleanTagText(view.cameraModeLabel))
    end

    -- 6. 左上任务追踪卡（干净无方括号 + 进度永不竖排）
    if q then
        self.questCard_:SetVisible(true)
        local distStr = ""
        if (not isPhoneQuest) and type(q.distance) == "number" and q.distance >= 2.0 then
            distStr = string.format("%dm", math.floor(q.distance + 0.5))
        end
        local tagText = HUDTheme.CleanTagText(q.tag or (q.readyEra and "跨年" or "主线"))
        local hintText = HUDTheme.SafeText(q.hint or "")
        if isPhoneQuest then
            if string.find(hintText, "消息", 1, true) == nil then
                hintText = (hintText ~= "" and (hintText .. " · ") or "") .. "点底栏「消息」推进"
            end
        elseif isOuterQuest then
            if string.find(hintText, "通勤", 1, true) == nil then
                hintText = (hintText ~= "" and (hintText .. " · ") or "") .. "可点底栏「通勤」直达"
            end
        end
        local progStr = HUDTheme.SafeText(q.progressText or "")
        local qKey = tagText .. "|" .. tostring(q.title) .. "|" .. hintText .. "|" .. progStr .. "|" .. distStr
            .. "|" .. (isPhoneQuest and "P" or (isOuterQuest and "O" or "N"))
        if qKey ~= self.lastQuestKey_ then
            self.lastQuestKey_ = qKey
            self.questTagLabel_:SetText(tagText)
            self.questTitleLabel_:SetText(HUDTheme.SafeText(q.title or ""))
            self.questHintLabel_:SetText(hintText)
            self.questProgLabel_:SetText(progStr)
            self.questProgBox_:SetVisible(progStr ~= "")
            self.questDistLabel_:SetText(distStr)
            if q.readyEra then
                self.questTagBox_.props.borderColor = COLORS.eraPurple
                self.questTagBox_.props.backgroundColor = COLORS.eraPurpleSoft
                self.questTagLabel_.props.fontColor = COLORS.textGold
                self.questCard_.props.borderLeftColor = COLORS.eraPurple
            elseif isPhoneQuest then
                self.questTagBox_.props.borderColor = COLORS.warmOrange
                self.questTagBox_.props.backgroundColor = COLORS.warmOrangeSoft
                self.questTagLabel_.props.fontColor = COLORS.textGold
                self.questCard_.props.borderLeftColor = COLORS.warmOrange
            else
                self.questTagBox_.props.borderColor = { COLORS.warmAmber[1], COLORS.warmAmber[2], COLORS.warmAmber[3], 130 }
                self.questTagBox_.props.backgroundColor = COLORS.warmAmberSoft
                self.questTagLabel_.props.fontColor = COLORS.warmAmber
                self.questCard_.props.borderLeftColor = COLORS.warmAmber
            end
        end
    else
        self.questCard_:SetVisible(false)
    end

    -- 6b. 时代 KPI 二级行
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

    -- 7. 限时委托倒计时条
    local tc = view.timedCommission
    if tc and type(tc.remaining) == "number" and tc.remaining > 0.0 then
        local total = math.max(1.0, tonumber(tc.total) or 90.0)
        local ratio = math.max(0.0, math.min(1.0, tc.remaining / total))
        self.timedBox_:SetVisible(true)
        self.timedTextLabel_:SetText(string.format("限时 · %s · %ds", HUDTheme.SafeText(tc.title or "突发委托"), math.floor(tc.remaining + 0.5)))
        self.timedBar_.props.value = ratio
    else
        self.timedBox_:SetVisible(false)
    end
end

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

    local tag, iconName, bg, border, accent = getActionStyle(action.actionKind)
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
        self.actionIcon_:SetName(iconName)
        self.actionIcon_:SetColor(accent)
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
        local hasCookBar = self.currentCookBar_ ~= nil and self.currentCookBar_.visible == true
        self.actionBtn_:SetVisible((not self.controlsHidden_) and (not self.modalHidden_) and (not hasCookBar))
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
                self.actionGoldenZone_.props.backgroundColor = { 255, 224, 96, 195 }
            else
                self.actionProgBar_.props.fillColor = self.actionBaseAccent_
                self.actionBtn_.props.borderColor = self.actionBaseBorder_
                self.actionGoldenZone_.props.backgroundColor = { 255, 215, 76, 132 }
            end
        end
    end

    if hasProg then
        self.actionProgBar_.props.value = progVal
    end
end

return MinimalHUD
