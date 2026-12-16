-- ============================================================================
-- QuickStartOverlay.lua
-- 3D 大学南门实景开局建档浮层（绝非纯黑卡片墙！）
-- 左侧 ~68% 画面完全透出 2015 大学南门毕业广场、红砖拱门与实时走动人群；
-- 右侧悬浮半透明毛玻璃建档卡片：选 1 个「当年遗憾」心愿 + 【回到 2015 毕业那晚】
-- + 如有存档则显示【继续 3D 人生】，点击 1 秒立刻进入 3D 奔跑！
-- 铁律：打开必调 InputBridge:SetModalOpen(true)，关闭恢复 false！
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class QuickStartRegretOption
---@field id string
---@field title string
---@field hint string

---@class QuickStartOptions
---@field regrets? QuickStartRegretOption[]
---@field hasSave? boolean
---@field saveSummary? string
---@field metaSummary? string
---@field dailySeed? table|nil
---@field canNgPlus? boolean
---@field ngPlusEnabled? boolean
---@field inputBridge? InputBridge
---@field onStartNew? fun(regretId: string)
---@field onConfirmStartNew? fun(regretId: string, proceed: fun())
---@field onContinue? fun()
---@field onOpenMetaGallery? fun()
---@field onStartDaily? fun(seedInfo: table)
---@field onToggleNgPlus? fun(enabled: boolean)

---@class QuickStartOverlay
---@field root_ SafeAreaView
---@field card_ Panel
---@field regretListBox_ Panel
---@field continueBtn_ Panel
---@field continueSubLabel_ Label
---@field metaSummaryLabel_ Label
---@field dailyBtn_ Panel
---@field dailyBtnLabel_ Label
---@field ngPlusBtn_ Panel
---@field ngPlusBtnLabel_ Label
---@field dailySeed_ table|nil
---@field ngPlusEnabled_ boolean
---@field inputBridge_ InputBridge|nil
---@field regrets_ QuickStartRegretOption[]
---@field selectedRegretId_ string
---@field hasSave_ boolean
---@field onStartNew_ fun(regretId: string)|nil
---@field onConfirmStartNew_ fun(regretId: string, proceed: fun())|nil
---@field onContinue_ fun()|nil
---@field onOpenMetaGallery_ fun()|nil
---@field onStartDaily_ fun(seedInfo: table)|nil
---@field onToggleNgPlus_ fun(enabled: boolean)|nil
---@field isOpen_ boolean
local QuickStartOverlay = {}
QuickStartOverlay.__index = QuickStartOverlay

---@type QuickStartRegretOption[]
local DEFAULT_REGRETS = {
    { id = "REGRET_01", title = "当年没敢推的那辆车", hint = "从二手烤冷面车做到临街实体小店" },
    { id = "REGRET_02", title = "没和室友签完的协议", hint = "与周子杰共建创业基地并跑通盈利" },
    { id = "REGRET_03", title = "雨夜错过送伞的人", hint = "接住苏念递来的伞并准时赴每一次约" },
    { id = "REGRET_04", title = "跌倒后脱下长衫", hint = "历经低谷回夜市还债翻身重启人生" },
    { id = "REGRET_05", title = "为深夜赶路人留一盏灯", hint = "守护深夜熟客林默与夜市烟火灯光" },
}

---@param opts? QuickStartOptions
---@return QuickStartOverlay
function QuickStartOverlay.New(opts)
    local self = setmetatable({}, QuickStartOverlay)
    self:Init(opts)
    return self
end

---@param opts? QuickStartOptions
function QuickStartOverlay:Init(opts)
    local cfg = opts or {}
    self.inputBridge_ = cfg.inputBridge
    self.regrets_ = (type(cfg.regrets) == "table" and #cfg.regrets > 0) and cfg.regrets or DEFAULT_REGRETS
    local firstRegret = self.regrets_[1]
    self.selectedRegretId_ = firstRegret and firstRegret.id or "REGRET_01"
    self.hasSave_ = (cfg.hasSave == true)
    self.onStartNew_ = cfg.onStartNew
    self.onConfirmStartNew_ = cfg.onConfirmStartNew
    self.onContinue_ = cfg.onContinue
    self.onOpenMetaGallery_ = cfg.onOpenMetaGallery
    self.onStartDaily_ = cfg.onStartDaily
    self.onToggleNgPlus_ = cfg.onToggleNgPlus
    self.dailySeed_ = cfg.dailySeed
    self.ngPlusEnabled_ = (cfg.ngPlusEnabled == true)
    self.isOpen_ = false

    self.regretListBox_ = UI.Panel({
        width = "100%",
        gap = 5,
    })

    self.continueSubLabel_ = HUDTheme.Text({
        text = HUDTheme.SafeText(cfg.saveSummary or "读取上次 3D 街区进度"),
        fontSize = FONT_SIZE.BODY_SMALL,
        fontColor = COLORS.textSecondary,
        pointerEvents = "none",
    })

    self.continueBtn_ = UI.Panel({
        id = "quickstart_btn_continue",
        width = "100%",
        minHeight = 46,
        paddingHorizontal = 14,
        paddingVertical = 8,
        gap = 2,
        borderRadius = 11,
        backgroundColor = { 16, 46, 70, 232 },
        borderColor = COLORS.techBlue,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = cfg.hasSave == true,
        pointerEvents = "auto",
        onClick = function()
            self:Hide()
            if type(self.onContinue_) == "function" then
                self.onContinue_()
            end
        end,
        children = {
            HUDTheme.Text({
                text = "继续 3D 人生",
                fontSize = FONT_SIZE.SUBTITLE,
                fontWeight = "bold",
                fontColor = COLORS.techBlue,
                pointerEvents = "none",
            }),
            self.continueSubLabel_,
        },
    })

    local startBtn = UI.Panel({
        id = "quickstart_btn_start",
        width = "100%",
        minHeight = 48,
        paddingHorizontal = 14,
        paddingVertical = 10,
        borderRadius = 11,
        backgroundColor = COLORS.warmOrange,
        borderColor = { 255, 224, 160, 200 },
        borderWidth = 1,
        boxShadow = HUDTheme.SHADOW.BUTTON,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = function()
            local chosen = self.selectedRegretId_
            local proceed = function()
                self:Hide()
                if type(self.onStartNew_) == "function" then
                    self.onStartNew_(chosen)
                end
            end
            if self.hasSave_ and type(self.onConfirmStartNew_) == "function" then
                self.onConfirmStartNew_(chosen, proceed)
            else
                proceed()
            end
        end,
        children = {
            HUDTheme.Text({
                text = "回到 2015 毕业那晚",
                fontSize = FONT_SIZE.TITLE,
                fontWeight = "bold",
                fontColor = COLORS.textDark,
                pointerEvents = "none",
            }),
        },
    })

    local dailyTitle = (type(cfg.dailySeed) == "table" and type(cfg.dailySeed.title) == "string")
        and ("每日人生挑战 · " .. HUDTheme.SafeText(cfg.dailySeed.title))
        or "每日人生挑战"
    self.dailyBtnLabel_ = HUDTheme.Text({
        text = dailyTitle,
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.textGold,
        pointerEvents = "none",
    })
    self.dailyBtn_ = UI.Panel({
        id = "quickstart_btn_daily",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 12,
        paddingVertical = 7,
        borderRadius = 11,
        backgroundColor = { 48, 36, 16, 224 },
        borderColor = COLORS.warmAmber,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = type(cfg.dailySeed) == "table",
        pointerEvents = "auto",
        onClick = function()
            if type(self.onStartDaily_) == "function" and type(self.dailySeed_) == "table" then
                local proceed = function()
                    self:Hide()
                    self.onStartDaily_(self.dailySeed_)
                end
                if self.hasSave_ and type(self.onConfirmStartNew_) == "function" then
                    self.onConfirmStartNew_(self.selectedRegretId_, proceed)
                else
                    proceed()
                end
            end
        end,
        children = { self.dailyBtnLabel_ },
    })

    self.ngPlusBtnLabel_ = HUDTheme.Text({
        text = self.ngPlusEnabled_ and "[已开启] 二周目 · 如果当年先知" or "[ ] 开启二周目 · 如果当年先知",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = self.ngPlusEnabled_ and COLORS.success or COLORS.textSecondary,
        pointerEvents = "none",
    })
    self.ngPlusBtn_ = UI.Panel({
        id = "quickstart_btn_ngplus",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 12,
        paddingVertical = 7,
        borderRadius = 10,
        backgroundColor = self.ngPlusEnabled_ and { 22, 54, 46, 224 } or COLORS.glassCard,
        borderColor = self.ngPlusEnabled_ and COLORS.success or COLORS.glassBorder,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        visible = cfg.canNgPlus == true,
        pointerEvents = "auto",
        onClick = function()
            self.ngPlusEnabled_ = not self.ngPlusEnabled_
            self.ngPlusBtnLabel_:SetText(self.ngPlusEnabled_ and "[已开启] 二周目 · 如果当年先知" or "[ ] 开启二周目 · 如果当年先知")
            self.ngPlusBtnLabel_.props.fontColor = self.ngPlusEnabled_ and COLORS.success or COLORS.textSecondary
            self.ngPlusBtn_.props.backgroundColor = self.ngPlusEnabled_ and { 22, 54, 46, 224 } or COLORS.glassCard
            self.ngPlusBtn_.props.borderColor = self.ngPlusEnabled_ and COLORS.success or COLORS.glassBorder
            if type(self.onToggleNgPlus_) == "function" then
                self.onToggleNgPlus_(self.ngPlusEnabled_)
            end
        end,
        children = { self.ngPlusBtnLabel_ },
    })

    local metaBtn = UI.Panel({
        id = "quickstart_btn_meta",
        width = "100%",
        minHeight = 44,
        paddingHorizontal = 14,
        paddingVertical = 8,
        borderRadius = 11,
        backgroundColor = { 34, 28, 56, 224 },
        borderColor = COLORS.eraPurple,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = function()
            if type(self.onOpenMetaGallery_) == "function" then
                self.onOpenMetaGallery_()
            end
        end,
        children = {
            HUDTheme.Text({
                text = "记忆图鉴与碎片商店",
                fontSize = FONT_SIZE.BODY,
                fontWeight = "bold",
                fontColor = COLORS.eraPurple,
                pointerEvents = "none",
            }),
        },
    })

    self.metaSummaryLabel_ = HUDTheme.Text({
        id = "quickstart_meta_summary",
        text = HUDTheme.SafeText(cfg.metaSummary or ""),
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.eraPurple,
        visible = (type(cfg.metaSummary) == "string" and cfg.metaSummary ~= ""),
        pointerEvents = "none",
    })

    -- 右侧偏置透明毛玻璃卡（宽度 <= 348px，将左侧大面积 3D 毕业广场完整让出）
    self.card_ = HUDTheme.GlassPanel({
        id = "quickStartCard",
        width = 342,
        maxHeight = "94%",
        paddingHorizontal = 14,
        paddingVertical = 12,
        gap = 8,
        borderRadius = 16,
        backgroundColor = { 12, 18, 30, 212 },
        borderColor = { 255, 190, 110, 110 },
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            -- 顶部标题
            UI.Panel({
                width = "100%",
                gap = 3,
                pointerEvents = "none",
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        pointerEvents = "none",
                        children = {
                            HUDTheme.TagBadge("[2015.06]", "orange"),
                            HUDTheme.TagBadge("[3D 毕业街区]", "blue"),
                        },
                    }),
                    HUDTheme.Text({
                        text = "如果当年",
                        fontSize = FONT_SIZE.DISPLAY,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                    }),
                    HUDTheme.MultilineLabel({
                        text = "重回毕业第一晚：摆摊、创业、亲手走出 20 年平行人生",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontColor = COLORS.textSecondary,
                        width = "100%",
                    }),
                    self.metaSummaryLabel_,
                },
            }),

            -- 选 1 个「当年遗憾」心愿（5 项完整呈现，零腰斩裁切）
            UI.Panel({
                width = "100%",
                gap = 4,
                flexShrink = 1,
                children = {
                    HUDTheme.Text({
                        text = "选 1 个「当年遗憾」心愿（将刻在南门纪念碑）",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.warmAmber,
                        pointerEvents = "none",
                    }),
                    UI.ScrollView({
                        width = "100%",
                        maxHeight = 290,
                        flexShrink = 1,
                        scrollY = true,
                        showScrollbar = false,
                        children = { self.regretListBox_ },
                    }),
                },
            }),

            -- 底部操作按钮
            UI.Panel({
                width = "100%",
                gap = 6,
                children = { startBtn, self.continueBtn_, self.dailyBtn_, self.ngPlusBtn_, metaBtn },
            }),
        },
    })

    -- 左下角轻量场景标题与双端操作引导（PC 键鼠 + 移动触屏）
    local plazaWatermark = HUDTheme.GlassPanel({
        id = "plazaTitleBadge",
        position = "absolute",
        left = 18,
        bottom = 18,
        paddingHorizontal = 12,
        paddingVertical = 8,
        gap = 3,
        borderRadius = 11,
        backgroundColor = { 12, 18, 30, 188 },
        borderColor = COLORS.glassBorder,
        pointerEvents = "none",
        children = {
            HUDTheme.Text({
                text = "2015 大学南门 · 毕业广场",
                fontSize = FONT_SIZE.BODY,
                fontWeight = "bold",
                fontColor = COLORS.textGold,
            }),
            HUDTheme.Text({
                id = "plazaTouchGuide",
                text = "触屏：左下摇杆移动 · 右半屏滑动转视角 · 右下按钮交互",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.techBlue,
            }),
            HUDTheme.Text({
                id = "plazaPcGuide",
                text = "键鼠：WASD 移动 · 右键拖视角 · E 交互 · Tab 任务 · V 切镜头",
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.textSecondary,
            }),
        },
    })

    -- 外层完全透明，右侧对齐卡片，左侧全透展示实时 3D 广场！
    local layoutBox = UI.Panel({
        width = "100%",
        height = "100%",
        flexDirection = "row",
        justifyContent = "flex-end",
        alignItems = "center",
        paddingRight = 20,
        paddingVertical = 12,
        pointerEvents = "box-none",
        children = { plazaWatermark, self.card_ },
    })

    self.root_ = UI.SafeAreaView({
        id = "quickStartOverlay",
        edges = "all",
        nativeMenuInset = true,
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        visible = false,
        pointerEvents = "box-none",
        children = { layoutBox },
    })

    self:RebuildRegretList_()
end

function QuickStartOverlay:RebuildRegretList_()
    self.regretListBox_:ClearChildren()
    for i, item in ipairs(self.regrets_) do
        local isSel = (item.id == self.selectedRegretId_)
        local btn = UI.Panel({
            id = "regret_opt_" .. tostring(i),
            width = "100%",
            minHeight = 48,
            paddingHorizontal = 10,
            paddingVertical = 6,
            gap = 2,
            borderRadius = 9,
            backgroundColor = isSel and { 38, 50, 74, 236 } or COLORS.glassBgLight,
            borderColor = isSel and COLORS.warmOrange or COLORS.glassBorder,
            borderWidth = isSel and 2 or 1,
            pointerEvents = "auto",
            onClick = function()
                self.selectedRegretId_ = item.id
                self:RebuildRegretList_()
            end,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    pointerEvents = "none",
                    children = {
                        HUDTheme.TagBadge(isSel and "[已选]" or "[心愿]", isSel and "orange" or "muted"),
                        HUDTheme.Text({
                            text = item.title,
                            fontSize = FONT_SIZE.BODY,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = item.hint,
                    fontSize = FONT_SIZE.CAPTION,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.25,
                    pointerEvents = "none",
                }),
            },
        })
        self.regretListBox_:AddChild(btn)
    end
end

---@return SafeAreaView
function QuickStartOverlay:GetWidget()
    return self.root_
end

---@return boolean
function QuickStartOverlay:IsOpen()
    return self.isOpen_
end

---@param regrets QuickStartRegretOption[]|nil
---@param hasSave? boolean
---@param saveSummary? string
---@param metaSummary? string
---@param extra? { dailySeed?: table|nil, canNgPlus?: boolean, ngPlusEnabled?: boolean }
function QuickStartOverlay:Show(regrets, hasSave, saveSummary, metaSummary, extra)
    if type(regrets) == "table" and #regrets > 0 then
        self.regrets_ = regrets
        local found = false
        for _, r in ipairs(self.regrets_) do
            if r.id == self.selectedRegretId_ then
                found = true
                break
            end
        end
        if not found then
            self.selectedRegretId_ = self.regrets_[1].id
        end
        self:RebuildRegretList_()
    end
    if hasSave ~= nil then
        self.hasSave_ = (hasSave == true)
        self.continueBtn_:SetVisible(self.hasSave_)
    end
    if type(saveSummary) == "string" and saveSummary ~= "" then
        self.continueSubLabel_:SetText(HUDTheme.SafeText(saveSummary))
    end
    if type(metaSummary) == "string" then
        self.metaSummaryLabel_:SetText(HUDTheme.SafeText(metaSummary))
        self.metaSummaryLabel_:SetVisible(metaSummary ~= "")
    end
    if type(extra) == "table" then
        if extra.dailySeed ~= nil then
            self.dailySeed_ = extra.dailySeed
            self.dailyBtnLabel_:SetText("每日人生挑战 · " .. HUDTheme.SafeText(extra.dailySeed.title or "今日限定"))
            self.dailyBtn_:SetVisible(true)
        end
        if extra.canNgPlus ~= nil then
            self.ngPlusBtn_:SetVisible(extra.canNgPlus == true)
        end
        if extra.ngPlusEnabled ~= nil then
            self.ngPlusEnabled_ = (extra.ngPlusEnabled == true)
            self.ngPlusBtnLabel_:SetText(self.ngPlusEnabled_ and "[已开启] 二周目 · 如果当年先知" or "[ ] 开启二周目 · 如果当年先知")
        end
    end

    self.isOpen_ = true
    self.root_:SetVisible(true)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(true)
    end
end

function QuickStartOverlay:Hide()
    self.isOpen_ = false
    self.root_:SetVisible(false)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(false)
    end
end

return QuickStartOverlay
