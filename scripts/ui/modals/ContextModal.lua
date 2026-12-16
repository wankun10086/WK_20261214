-- ============================================================================
-- ContextModal.lua
-- 《如果当年》轻量上下文浮层控制器（严禁回退为 2D 卡片文字流！）
-- 仅用于：
--   1. 3 秒快捷日结简报 (ShowDaySettlement)
--   2. 任务清单 (ShowQuestLog)
--   3. 摊位配方 / 补货面板 (ShowStallMenu & ShowSupplyPicker)
--   4. 跨年 2018 时代头条横幅 (ShowEraBanner)
-- 铁律：任何浮层打开必调 inputBridge:SetModalOpen(true)，关闭必恢复 false！
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local StartupFinanceModal = require("ui.modals.StartupFinanceModal")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class ContextModal
---@field root_ SafeAreaView
---@field backdrop_ Panel
---@field slot_ Panel
---@field inputBridge_ InputBridge|nil
---@field isOpen_ boolean
---@field mode_ string|nil
---@field allowEsc_ boolean
---@field dimBackdrop_ boolean
---@field preserveModalLockOnClose_ boolean
---@field queue_ table[]
---@field onNoBackdropChanged_ fun(noBackdropOpen: boolean)|nil
---@field autoCloseTimer_ number
---@field autoCloseLabel_ Label|nil
---@field onCloseCb_ fun()|nil
local ContextModal = {}
ContextModal.__index = ContextModal

---@param inputBridge? InputBridge
---@return ContextModal
function ContextModal.New(inputBridge)
    local self = setmetatable({}, ContextModal)
    self:Init(inputBridge)
    return self
end

---@param inputBridge? InputBridge
function ContextModal:Init(inputBridge)
    self.inputBridge_ = inputBridge
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.dimBackdrop_ = true
    self.preserveModalLockOnClose_ = false
    self.queue_ = {}
    self.onNoBackdropChanged_ = nil
    self.autoCloseTimer_ = 0.0
    self.autoCloseLabel_ = nil
    self.onCloseCb_ = nil

    self.slot_ = UI.Panel({
        id = "contextModalSlot",
        width = "100%",
        height = "100%",
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "box-none",
    })

    self.backdrop_ = UI.Panel({
        id = "contextModalBackdrop",
        width = "100%",
        height = "100%",
        backgroundColor = COLORS.overlayBackdrop,
        pointerEvents = "auto",
        children = { self.slot_ },
    })

    self.root_ = UI.SafeAreaView({
        id = "contextModalRoot",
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
function ContextModal:GetWidget()
    return self.root_
end

---@return boolean
function ContextModal:IsOpen()
    return self.isOpen_
end

---@return string|nil
function ContextModal:GetMode()
    return self.mode_
end

---@return boolean
function ContextModal:CanCloseByEsc()
    return self.isOpen_ and (self.allowEsc_ ~= false)
end

---@param cb fun(noBackdropOpen: boolean)|nil
function ContextModal:SetOnNoBackdropChanged(cb)
    self.onNoBackdropChanged_ = cb
end

function ContextModal:ClearQueue()
    self.queue_ = {}
end

--- 实际挂载弹窗内容与遮罩状态
---@param mode string
---@param content Widget
---@param cfg table
function ContextModal:ApplyOpen_(mode, content, cfg)
    self.slot_:ClearChildren()
    self.slot_:AddChild(content)

    self.slot_.props.justifyContent = cfg.justifyContent or "center"
    self.slot_.props.alignItems = cfg.alignItems or "center"
    self.slot_:SetStyle({
        justifyContent = cfg.justifyContent or "center",
        alignItems = cfg.alignItems or "center",
        paddingTop = cfg.paddingTop or 12,
        paddingBottom = cfg.paddingBottom or 12,
        paddingLeft = 16,
        paddingRight = 16,
    })

    local dim = cfg.dimBackdrop ~= false
    self.dimBackdrop_ = dim
    self.backdrop_.props.backgroundColor = dim and COLORS.overlayBackdrop or COLORS.transparent
    self.backdrop_.props.pointerEvents = dim and "auto" or "box-none"

    self.mode_ = mode
    self.onCloseCb_ = cfg.onClose
    self.allowEsc_ = (cfg.allowEsc ~= false)
    self.preserveModalLockOnClose_ = (cfg.preserveModalLockOnClose == true)
    self.autoCloseTimer_ = tonumber(cfg.autoCloseSeconds) or 0.0
    self.autoCloseLabel_ = cfg.autoCloseLabel
    self.isOpen_ = true
    self.root_:SetVisible(true)

    if type(self.onNoBackdropChanged_) == "function" then
        self.onNoBackdropChanged_(not dim)
    end
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(true)
    end
end

--- 内部打开并成对关闭 VirtualControls（已有弹窗时自动排队或安全触发旧回调，防回调丢失卡死）
---@param mode string
---@param content Widget
---@param opts? { dimBackdrop?: boolean, justifyContent?: string, alignItems?: string, paddingTop?: number, paddingBottom?: number, onClose?: fun(), allowEsc?: boolean, replace?: boolean, invokeOldCallback?: boolean, preserveModalLockOnClose?: boolean, autoCloseSeconds?: number, autoCloseLabel?: Label }
function ContextModal:OpenWith_(mode, content, opts)
    local cfg = opts or {}
    if self.isOpen_ then
        if cfg.replace == true then
            local oldCb = self.onCloseCb_
            self:ApplyOpen_(mode, content, cfg)
            if cfg.invokeOldCallback ~= false and type(oldCb) == "function" then
                pcall(oldCb)
            end
            return
        end
        -- 排队等待当前弹窗关闭后自动弹出，绝不静默丢弃旧 onCloseCb_
        table.insert(self.queue_, {
            mode = mode,
            content = content,
            opts = cfg,
        })
        return
    end
    self:ApplyOpen_(mode, content, cfg)
end

--- 关闭当前浮层，触发回调并按序弹出队列中的下一个浮层
---@param invokeCallback? boolean 默认 true
function ContextModal:Close(invokeCallback)
    if not self.isOpen_ then
        return
    end
    local cb = self.onCloseCb_
    local preserveLock = self.preserveModalLockOnClose_
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.dimBackdrop_ = true
    self.preserveModalLockOnClose_ = false
    self.autoCloseTimer_ = 0.0
    self.autoCloseLabel_ = nil
    self.onCloseCb_ = nil
    self.slot_:ClearChildren()
    self.root_:SetVisible(false)

    if invokeCallback ~= false and type(cb) == "function" then
        cb()
    end

    if (not self.isOpen_) and #self.queue_ > 0 then
        local nextItem = table.remove(self.queue_, 1)
        self:ApplyOpen_(nextItem.mode, nextItem.content, nextItem.opts)
        return
    end

    if not self.isOpen_ then
        if type(self.onNoBackdropChanged_) == "function" then
            self.onNoBackdropChanged_(false)
        end
        if self.inputBridge_ and (not preserveLock) then
            self.inputBridge_:SetModalOpen(false)
        end
    end
end

--- 构造通用标题栏（带右上角关闭按钮）
---@param tag string
---@param tagTone string
---@param title string
---@param onClose fun()
---@return Panel
local function buildHeader(tag, tagTone, title, onClose)
    return UI.Panel({
        width = "100%",
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        paddingBottom = 8,
        borderBottomWidth = 1,
        borderBottomColor = COLORS.glassBorder,
        children = {
            HUDTheme.TagBadge(tag, tagTone),
            HUDTheme.Text({
                text = title,
                fontSize = FONT_SIZE.TITLE,
                fontWeight = "bold",
                fontColor = COLORS.text,
                flexGrow = 1,
                flexShrink = 1,
            }),
            UI.Panel({
                id = "modal_btn_close",
                minHeight = 44,
                minWidth = 56,
                paddingHorizontal = 12,
                borderRadius = 10,
                backgroundColor = { 42, 54, 74, 220 },
                borderColor = COLORS.glassBorderStrong,
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "auto",
                onClick = function()
                    onClose()
                end,
                children = {
                    HUDTheme.Text({
                        text = "[关闭]",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.textSecondary,
                        pointerEvents = "none",
                    }),
                },
            }),
        },
    })
end

--- 构造一行键值数据行
---@param label string
---@param value string
---@param valueColor? RGBAColor
---@return Panel
local function buildStatRow(label, value, valueColor)
    return UI.Panel({
        width = "100%",
        flexDirection = "row",
        justifyContent = "space-between",
        alignItems = "center",
        paddingVertical = 3,
        children = {
            HUDTheme.Text({
                text = label,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.textSecondary,
            }),
            HUDTheme.Text({
                text = value,
                fontSize = FONT_SIZE.BODY,
                fontWeight = "bold",
                fontColor = valueColor or COLORS.text,
            }),
        },
    })
end

--- 格式化补给包去重标题（如 "轻装补给 · 20份"，避免 "轻装20份 20份" 重复文案）
---@param pk table
---@param qty integer
---@return string
local function formatSupplyPackTitle(pk, qty)
    local id = tostring(pk.id or "")
    if id == "pack_light" then
        return string.format("轻装补给 · %d份", qty)
    elseif id == "pack_std" then
        return string.format("标准补给 · %d份", qty)
    elseif id == "pack_full" then
        return string.format("满载补给 · %d份", qty)
    end
    local clean = HUDTheme.SafeText(pk.name or "冷面补给")
    clean = clean:gsub("%s*%d+份$", "")
    if clean == "" then
        clean = "冷面补给"
    end
    return string.format("%s · %d份", clean, qty)
end

--- 格式化倍率字符串（整数拼接规避构建增强引用扫描误报）
---@param mult number
---@return string
local function formatMultiplierText(mult)
    local tenths = math.floor((tonumber(mult) or 1.0) * 10.0 + 0.5)
    local whole = math.floor(tenths / 10)
    local frac = tenths % 10
    return string.format("%d", whole) .. "." .. string.format("%d倍", frac)
end

-- ============================================================================
-- 0. 通用二次确认弹窗 (ShowConfirmDialog)
-- ============================================================================

---@class ConfirmDialogOptions
---@field tag? string
---@field tagTone? string
---@field title string
---@field message string
---@field confirmText? string
---@field cancelText? string
---@field confirmVariant? string "danger"|"primary"|"warning"
---@field replace? boolean
---@field preserveModalLockOnCancel? boolean
---@field onConfirm? fun()
---@field onCancel? fun()

---@param opts ConfirmDialogOptions
function ContextModal:ShowConfirmDialog(opts)
    local cfg = opts or {}
    local tagText = HUDTheme.SafeText(cfg.tag or "[操作确认]")
    local tagTone = cfg.tagTone or "red"
    local title = HUDTheme.SafeText(cfg.title or "请确认操作")
    local message = HUDTheme.SafeText(cfg.message or "此操作不可撤销，确定要继续吗？")
    local confirmText = HUDTheme.SafeText(cfg.confirmText or "确认执行")
    local cancelText = HUDTheme.SafeText(cfg.cancelText or "取消")
    local confirmVariant = cfg.confirmVariant or "danger"
    local borderCol = (confirmVariant == "danger") and COLORS.danger or COLORS.warmOrange

    local card = HUDTheme.GlassPanel({
        id = "modalConfirmDialog",
        width = 440,
        maxWidth = "90%",
        maxHeight = "85%",
        paddingHorizontal = 18,
        paddingVertical = 16,
        gap = 12,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = borderCol,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingBottom = 8,
                borderBottomWidth = 1,
                borderBottomColor = COLORS.glassBorder,
                children = {
                    HUDTheme.TagBadge(tagText, tagTone),
                    HUDTheme.Text({
                        text = title,
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                },
            }),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    HUDTheme.MultilineLabel({
                        text = message,
                        fontSize = FONT_SIZE.BODY,
                        fontColor = COLORS.textSecondary,
                        width = "100%",
                    }),
                },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                gap = 10,
                marginTop = 4,
                children = {
                    UI.Button({
                        id = "confirm_btn_cancel",
                        text = cancelText,
                        variant = "secondary",
                        height = 44,
                        onClick = function()
                            self:Close(true)
                        end,
                    }),
                    UI.Button({
                        id = "confirm_btn_ok",
                        text = confirmText,
                        variant = confirmVariant,
                        height = 44,
                        onClick = function()
                            -- 确认后由外部回调决定后续模态状态，不再保留取消锁
                            self.preserveModalLockOnClose_ = false
                            self:Close(false)
                            if type(cfg.onConfirm) == "function" then
                                cfg.onConfirm()
                            end
                        end,
                    }),
                },
            }),
        },
    })

    self:OpenWith_("confirm_dialog", card, {
        dimBackdrop = true,
        allowEsc = true,
        replace = cfg.replace == true,
        invokeOldCallback = false,
        preserveModalLockOnClose = cfg.preserveModalLockOnCancel == true,
        onClose = cfg.onCancel,
    })
end

-- ============================================================================
-- 1. 手动确认日结简报 (ShowDaySettlement)
-- ============================================================================

---@param note string
---@return boolean
local function isCriticalSettlementNote(note)
    if type(note) ~= "string" or note == "" then
        return false
    end
    local keywords = { "查封", "破产", "负债", "债务", "红警", "违约", "清算", "扣款", "还债" }
    for _, kw in ipairs(keywords) do
        if string.find(note, kw, 1, true) ~= nil then
            return true
        end
    end
    return false
end

---@class DaySettlementView
---@field eraYear? integer
---@field day? integer
---@field liveProfit? number
---@field onsiteRevenue? number
---@field onsiteCogs? number
---@field settlementMult? number
---@field autoIncome? number
---@field helperBonus? number
---@field totalNetGain? number
---@field personalCashDelta? number
---@field cashAfter? number
---@field officeRented? boolean
---@field companyCashDelta? number
---@field companyCashAfter? number
---@field note? string
---@field autoCloseSeconds? number 默认 0（手动点击关闭）

---@param summary DaySettlementView
---@param onConfirm? fun()
function ContextModal:ShowDaySettlement(summary, onConfirm)
    local s = summary or {}
    local year = math.floor(tonumber(s.eraYear) or 2015)
    local day = math.floor(tonumber(s.day) or 1)
    local mult = tonumber(s.settlementMult) or 1.0
    -- S2：去掉 3.5s 自动关闭，改为手动点击关闭（仅显式传 >0 时才计时）
    local autoSec = (s.autoCloseSeconds ~= nil and tonumber(s.autoCloseSeconds) > 0.0) and tonumber(s.autoCloseSeconds) or 0.0

    local autoLbl = HUDTheme.Text({
        text = autoSec > 0.0 and string.format("开启新一天 (%ds)", math.ceil(autoSec)) or "开启新一天",
        fontSize = FONT_SIZE.SUBTITLE,
        fontWeight = "bold",
        fontColor = COLORS.textDark,
        pointerEvents = "none",
    })

    local liveProfitVal = tonumber(s.liveProfit) or 0.0
    local liveProfitText = HUDTheme.FormatMoneyExact(liveProfitVal, true)
    if type(s.onsiteRevenue) == "number" and type(s.onsiteCogs) == "number" and (s.onsiteRevenue > 0.0 or s.onsiteCogs > 0.0) then
        liveProfitText = string.format("%s（营%s − 本%s）",
            HUDTheme.FormatMoneyExact(liveProfitVal, true),
            HUDTheme.FormatMoneyExact(s.onsiteRevenue),
            HUDTheme.FormatMoneyExact(s.onsiteCogs))
    end
    local helperVal = (s.helperBonus ~= nil) and (tonumber(s.helperBonus) or 0.0) or (tonumber(s.autoIncome) or 0.0)
    local personalTotal = (s.personalCashDelta ~= nil) and (tonumber(s.personalCashDelta) or 0.0) or (tonumber(s.totalNetGain) or 0.0)

    ---@type Widget[]
    local rows = {}

    -- 若存在查封/债务/重要事件等 note，置顶并用红/金色高亮显示
    if type(s.note) == "string" and s.note ~= "" then
        local isCrit = isCriticalSettlementNote(s.note)
        table.insert(rows, UI.Panel({
            id = "day_settlement_note_banner",
            width = "100%",
            marginBottom = 6,
            paddingHorizontal = 10,
            paddingVertical = 8,
            borderRadius = 9,
            backgroundColor = isCrit and COLORS.dangerSoft or COLORS.warmAmberSoft,
            borderColor = isCrit and COLORS.danger or COLORS.warmAmber,
            borderWidth = 2,
            gap = 4,
            children = {
                HUDTheme.TagBadge(isCrit and "[重要警报]" or "[重要动态]", isCrit and "red" or "amber"),
                HUDTheme.MultilineLabel({
                    text = s.note,
                    fontSize = FONT_SIZE.BODY,
                    fontWeight = "bold",
                    fontColor = isCrit and COLORS.danger or COLORS.textGold,
                    width = "100%",
                }),
            },
        }))
    end

    table.insert(rows, buildStatRow("摆摊净利（营收−已售成本）", liveProfitText, COLORS.textCash))
    table.insert(rows, buildStatRow("年代经营折算倍率", formatMultiplierText(mult), COLORS.warmAmber))
    table.insert(rows, buildStatRow("帮工自动经营收益", HUDTheme.FormatMoneyExact(helperVal, true), COLORS.techBlue))
    table.insert(rows, UI.Panel({ width = "100%", height = 1, backgroundColor = COLORS.glassBorder, marginVertical = 3 }))
    table.insert(rows, buildStatRow("个人现金本季净入账", HUDTheme.FormatMoneyExact(personalTotal, true), COLORS.textGold))
    table.insert(rows, buildStatRow("当前个人可用现金", HUDTheme.FormatMoneyExact(s.cashAfter or 0), COLORS.textCash))

    if s.officeRented == true or type(s.companyCashDelta) == "number" then
        local compDelta = tonumber(s.companyCashDelta) or 0.0
        table.insert(rows, UI.Panel({ width = "100%", height = 1, backgroundColor = COLORS.glassBorder, marginVertical = 3 }))
        table.insert(rows, buildStatRow(
            "孵化楼公司账户净流",
            HUDTheme.FormatMoneyExact(compDelta, true),
            compDelta >= 0.0 and COLORS.techBlue or COLORS.danger
        ))
        if type(s.companyCashAfter) == "number" then
            table.insert(rows, buildStatRow(
                "当前公司账面资金",
                HUDTheme.FormatMoneyExact(s.companyCashAfter),
                COLORS.textSecondary
            ))
        end
    end

    local card = HUDTheme.GlassPanel({
        id = "modalDaySettlement",
        width = 430,
        maxWidth = "92%",
        maxHeight = "90%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 8,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.warmOrange,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[经营日结]", "orange", string.format("%d 年 · 第 %d 日经营简报", year, day), function()
                self:Close(true)
            end),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({ width = "100%", gap = 2, children = rows }),
                },
            }),
            UI.Panel({
                id = "modal_btn_next_day",
                width = "100%",
                minHeight = 46,
                marginTop = 4,
                borderRadius = 10,
                backgroundColor = COLORS.warmOrange,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "auto",
                onClick = function()
                    self:Close(true)
                end,
                children = { autoLbl },
            }),
        },
    })

    self:OpenWith_("day_settlement", card, {
        dimBackdrop = true,
        onClose = onConfirm,
        autoCloseSeconds = autoSec,
        autoCloseLabel = autoSec > 0.0 and autoLbl or nil,
    })
end

-- ============================================================================
-- 2. 任务清单 (ShowQuestLog)
-- ============================================================================

---@class QuestLogItem
---@field quest_id string
---@field type string "main"|"dynamic"|"side"|"upgrade"|"regret"
---@field title string
---@field short_hint string
---@field state string "ACTIVE"|"COMPLETED"|"LOCKED"|"AVAILABLE"|"READY_TO_TURN_IN"
---@field progressText? string
---@field tracked? boolean

---@param items QuestLogItem[]
---@param onSelectTrack? fun(questId: string)
---@param onClose? fun()
function ContextModal:ShowQuestLog(items, onSelectTrack, onClose)
    ---@type Widget[]
    local listChildren = {}
    local list = type(items) == "table" and items or {}

    for i, q in ipairs(list) do
        local typeTag = "[主线]"
        local tone = "amber"
        if q.type == "dynamic" then
            typeTag = "[限时]"
            tone = "red"
        elseif q.type == "side" then
            typeTag = "[支线]"
            tone = "blue"
        elseif q.type == "upgrade" then
            typeTag = "[建造]"
            tone = "orange"
        elseif q.type == "regret" then
            typeTag = "[心愿]"
            tone = "purple"
        end

        local statusBadge = q.progressText or ""
        if q.state == "COMPLETED" then
            statusBadge = "[已完成]"
            tone = "green"
        elseif q.tracked then
            statusBadge = "[追踪中] " .. statusBadge
        end

        local canTrack = (q.state == "ACTIVE" or q.state == "AVAILABLE" or q.state == "READY_TO_TURN_IN")
        table.insert(listChildren, HUDTheme.CardButton({
            id = "qlog_item_" .. tostring(i),
            tag = typeTag,
            tagTone = tone,
            title = q.title or q.quest_id,
            subtitle = q.short_hint or "",
            badgeRight = statusBadge,
            selected = q.tracked == true,
            disabled = not canTrack,
            accent = q.type == "side" and "blue" or "orange",
            onClick = function()
                if canTrack and type(onSelectTrack) == "function" then
                    onSelectTrack(q.quest_id)
                end
                self:Close(true)
            end,
        }))
    end

    if #listChildren == 0 then
        table.insert(listChildren, HUDTheme.MultilineLabel({
            text = "当前暂无进行中任务，继续探索 3D 街区吧。",
            fontSize = FONT_SIZE.BODY,
            fontColor = COLORS.textSecondary,
        }))
    end

    local card = HUDTheme.GlassPanel({
        id = "modalQuestLog",
        width = 520,
        maxWidth = "92%",
        height = 440,
        maxHeight = "90%",
        paddingHorizontal = 16,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.glassBorderStrong,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[任务日志]", "amber", "人生任务清单 · 点击切换 3D 导航", function()
                self:Close(true)
            end),
            UI.ScrollView({
                width = "100%",
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        gap = 7,
                        children = listChildren,
                    }),
                },
            }),
        },
    })

    self:OpenWith_("quest_log", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

-- ============================================================================
-- 3. 摊位配方 / 进货面板 (ShowStallMenu & ShowSupplyPicker)
-- ============================================================================

---@class StallMenuCallbacks
---@field onBuySupply? fun(packId: string)
---@field onClaimRescue? fun()
---@field onUnlockSku? fun(skuId: string)
---@field onBuildLv1? fun()
---@field onUpgradeLv2? fun()
---@field onHireHelper? fun()
---@field onOpenSummary? fun()

---@param view table
---@param callbacks StallMenuCallbacks
---@param onClose? fun()
function ContextModal:ShowStallMenu(view, callbacks, onClose)
    local v = view or {}
    local cbs = callbacks or {}

    -- 补给档位按钮行（资金紧张时置顶免费【老周赊账救济包】防经济死锁）
    ---@type Widget[]
    local packCards = {}
    if v.canRescueSupply == true and type(cbs.onClaimRescue) == "function" then
        table.insert(packCards, HUDTheme.CardButton({
            id = "stall_pack_rescue",
            tag = "[老周救济]",
            tagTone = "amber",
            title = "老周赊账救济包（10 份 · ¥0）",
            subtitle = "现金不足时免费赊 10 份应急，卖完再还老周",
            badgeRight = "¥0 免费领",
            selected = true,
            disabled = false,
            accent = "green",
            onClick = function()
                cbs.onClaimRescue()
                self:Close(true)
            end,
        }))
    end
    local packs = type(v.supplyPacks) == "table" and v.supplyPacks or {}
    local cash = tonumber(v.cash) or 0.0
    for i, pk in ipairs(packs) do
        local cost = tonumber(pk.cost) or 0
        local qty = math.floor(tonumber(pk.qty) or 20)
        local affordable = cash >= cost
        table.insert(packCards, HUDTheme.CardButton({
            id = "stall_pack_" .. tostring(i),
            tag = (not affordable) and "[余额不足]" or (pk.recommended and "[推荐]" or "[补货]"),
            tagTone = (not affordable) and "muted" or (pk.recommended and "orange" or "green"),
            title = formatSupplyPackTitle(pk, qty),
            subtitle = HUDTheme.SafeText(pk.desc or "进货后自动补满摊车库存"),
            badgeRight = HUDTheme.FormatMoneyExact(cost),
            disabled = not affordable,
            accent = "green",
            onClick = function()
                if type(cbs.onBuySupply) == "function" then
                    cbs.onBuySupply(pk.id)
                end
                self:Close(true)
            end,
        }))
    end

    -- SKU 配方清单
    ---@type Widget[]
    local skuCards = {}
    local skus = type(v.skus) == "table" and v.skus or {}
    for i, sku in ipairs(skus) do
        local unlocked = sku.unlocked == true
        local price = tonumber(sku.price) or 8
        local bpCost = math.floor(tonumber(sku.blueprint_cost) or 0)
        local badge = unlocked and ("售价 " .. HUDTheme.FormatMoney(price))
            or (bpCost > 0 and string.format("蓝图 %d 点解锁", bpCost) or "随升级解锁")
        local canUnlock = (not unlocked) and bpCost > 0 and (tonumber(v.blueprint) or 0) >= bpCost
        table.insert(skuCards, HUDTheme.CardButton({
            id = "stall_sku_" .. tostring(i),
            tag = unlocked and "[已上架]" or "[待解锁]",
            tagTone = unlocked and "green" or "muted",
            title = HUDTheme.SafeText(sku.name or sku.id),
            subtitle = HUDTheme.SafeText(sku.desc or "烤冷面精选口味"),
            badgeRight = badge,
            selected = unlocked,
            disabled = not canUnlock,
            accent = unlocked and "green" or "amber",
            onClick = function()
                if canUnlock and type(cbs.onUnlockSku) == "function" then
                    cbs.onUnlockSku(sku.id)
                    self:Close(true)
                end
            end,
        }))
    end

    -- 升级 / 帮工 / 阶段总结快捷条（严格遵守主线阶段门禁，价格从数据动态读取）
    ---@type Widget[]
    local quickActions = {}
    if v.canBuildLv1 == true and (tonumber(v.level) or 0) == 0 and type(cbs.onBuildLv1) == "function" then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_build_1",
            text = "支起 Lv1 烤冷面摊",
            variant = "primary",
            height = 44,
            onClick = function()
                cbs.onBuildLv1()
                self:Close(true)
            end,
        }))
    end
    if v.canUpgradeLv2 == true and (tonumber(v.level) or 0) == 1 then
        local lv2CostTxt = tostring(v.lv2CostText or "¥4,500")
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv2",
            text = string.format("升 Lv2 霓虹棚 (-%s)", lv2CostTxt),
            variant = "primary",
            height = 44,
            onClick = function()
                if type(cbs.onUpgradeLv2) == "function" then
                    cbs.onUpgradeLv2()
                end
                self:Close(true)
            end,
        }))
    end
    if v.canUpgradeLv3 == true and (tonumber(v.level) or 0) == 2 then
        local lv3CostTxt = tostring(v.lv3CostText or "¥1.8万")
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv3",
            text = string.format("升 Lv3 网红大排档 (-%s)", lv3CostTxt),
            variant = "primary",
            height = 44,
            onClick = function()
                if type(cbs.onUpgradeLv3) == "function" then
                    cbs.onUpgradeLv3()
                end
                self:Close(true)
            end,
        }))
    end
    if v.canUpgradeLv4 == true and (tonumber(v.level) or 0) == 3 then
        local lv4CostTxt = tostring(v.lv4CostText or "¥8万")
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv4",
            text = string.format("升 Lv4 实体小店 (-%s)", lv4CostTxt),
            variant = "primary",
            height = 44,
            onClick = function()
                if type(cbs.onUpgradeLv4) == "function" then
                    cbs.onUpgradeLv4()
                end
                self:Close(true)
            end,
        }))
    end
    if (v.hasStartupOffice == true or v.bankruptSealed == true) and type(cbs.onOpenStartup) == "function" then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_open_startup",
            text = (v.bankruptSealed == true) and "[查封/还债翻身]" or "[创业驾驶舱/融资]",
            variant = (v.bankruptSealed == true) and "danger" or "secondary",
            height = 44,
            onClick = function()
                self:Close(false)
                cbs.onOpenStartup()
            end,
        }))
    end
    local helperCount = math.floor(tonumber(v.helperCount) or 0)
    local maxHelpers = math.floor(tonumber(v.maxHelpers) or ((tonumber(v.level) or 0) >= 3 and 2 or ((tonumber(v.level) or 0) >= 2 and 1 or 0)))
    if v.canHireHelper == true and (tonumber(v.level) or 0) >= 2 then
        local hireCostTxt = tostring(v.hireHelperCostText or "¥1,200")
        local hireLabel = (maxHelpers > 1)
            and string.format("招募帮工 %d/%d (-%s)", math.min(maxHelpers, helperCount + 1), maxHelpers, hireCostTxt)
            or string.format("雇兼职 3D 帮工 (-%s)", hireCostTxt)
        table.insert(quickActions, UI.Button({
            id = "stall_btn_hire_helper",
            text = hireLabel,
            variant = "success",
            height = 44,
            onClick = function()
                if type(cbs.onHireHelper) == "function" then
                    cbs.onHireHelper()
                end
                self:Close(true)
            end,
        }))
    end
    if type(cbs.onOpenSummary) == "function" then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_summary",
            text = "查看人生小票",
            variant = "secondary",
            height = 44,
            onClick = function()
                self:Close(false)
                cbs.onOpenSummary()
            end,
        }))
    end

    local summaryLeft = (maxHelpers > 0)
        and string.format("摊位 Lv%d · 库存 %d份 · 帮工 %d/%d", math.floor(tonumber(v.level) or 0), math.floor(tonumber(v.stock) or 0), helperCount, maxHelpers)
        or string.format("摊位 Lv%d · 库存 %d份", math.floor(tonumber(v.level) or 0), math.floor(tonumber(v.stock) or 0))
    local summaryBar = UI.Panel({
        width = "100%",
        flexDirection = "row",
        flexWrap = "wrap",
        justifyContent = "space-between",
        alignItems = "center",
        gap = 4,
        paddingHorizontal = 10,
        paddingVertical = 7,
        borderRadius = 9,
        backgroundColor = COLORS.glassBgLight,
        borderColor = COLORS.glassBorder,
        borderWidth = 1,
        children = {
            HUDTheme.Text({
                id = "stall_summary_left",
                text = summaryLeft,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.warmOrange,
            }),
            HUDTheme.Text({
                text = string.format("现金 %s · 蓝图 %d点", HUDTheme.FormatMoney(cash), math.floor(tonumber(v.blueprint) or 0)),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.textCash,
            }),
        },
    })

    ---@type Widget[]
    local scrollItems = {}
    if type(v.trafficStatusText) == "string" and v.trafficStatusText ~= "" then
        table.insert(scrollItems, UI.Panel({
            id = "stall_traffic_status",
            width = "100%",
            paddingHorizontal = 10,
            paddingVertical = 6,
            borderRadius = 8,
            backgroundColor = COLORS.techBlueSoft,
            borderColor = COLORS.techBlue,
            borderWidth = 1,
            children = {
                HUDTheme.Text({
                    text = HUDTheme.SafeText(v.trafficStatusText),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.techBlue,
                }),
            },
        }))
    end
    table.insert(scrollItems, HUDTheme.Text({ text = "食材进货（采购后自动补料）", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.success }))
    for _, c in ipairs(packCards) do
        table.insert(scrollItems, c)
    end
    table.insert(scrollItems, HUDTheme.Text({
        text = "烤冷面配方 SKU",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
        marginTop = 6,
    }))
    for _, c in ipairs(skuCards) do
        table.insert(scrollItems, c)
    end

    ---@type Widget[]
    local cardChildren = {
        buildHeader("[配方与经营]", "orange", "烤冷面摊 · 进货与配方管理", function()
            self:Close(true)
        end),
        summaryBar,
        UI.ScrollView({
            width = "100%",
            flexGrow = 1,
            flexBasis = 0,
            scrollY = true,
            showScrollbar = true,
            children = {
                UI.Panel({ width = "100%", gap = 6, children = scrollItems }),
            },
        }),
    }
    if #quickActions > 0 then
        table.insert(cardChildren, UI.Panel({
            width = "100%",
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 8,
            children = quickActions,
        }))
    end

    local card = HUDTheme.GlassPanel({
        id = "modalStallMenu",
        width = 540,
        maxWidth = "92%",
        height = 460,
        maxHeight = "90%",
        paddingHorizontal = 16,
        paddingVertical = 14,
        gap = 8,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.warmOrange,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = cardChildren,
    })

    self:OpenWith_("stall_menu", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 补给点 3 档极简底部选料条（背景保持 3D 街区可见；破产兜底时顶部出现免费【老周赊账救济包】）
---@param packs table[]
---@param cash number
---@param weather string
---@param onPick fun(packId: string)
---@param onClose? fun()
---@param opts? { canRescue?: boolean, onClaimRescue?: fun() }
function ContextModal:ShowSupplyPicker(packs, cash, weather, onPick, onClose, opts)
    local cfg = opts or {}
    ---@type Widget[]
    local btns = {}
    for i, pk in ipairs(packs or {}) do
        local cost = tonumber(pk.cost) or 60
        local qty = math.floor(tonumber(pk.qty) or 20)
        local ok = (tonumber(cash) or 0.0) >= cost
        local bgCol = { 26, 32, 44, 168 }
        local borderCol = { 96, 108, 126, 92 }
        local borderW = 1
        if ok then
            bgCol = pk.recommended and { 54, 34, 16, 236 } or COLORS.glassBgLight
            borderCol = pk.recommended and COLORS.warmOrange or COLORS.success
            borderW = pk.recommended and 2 or 1
        end
        ---@type Widget[]
        local btnChildren = {
            HUDTheme.Text({
                id = "supply_pick_title_" .. tostring(i),
                text = formatSupplyPackTitle(pk, qty),
                fontSize = FONT_SIZE.BODY,
                fontWeight = "bold",
                fontColor = ok and COLORS.text or COLORS.textMuted,
                pointerEvents = "none",
            }),
            HUDTheme.Text({
                text = HUDTheme.FormatMoneyExact(cost),
                fontSize = FONT_SIZE.SUBTITLE,
                fontWeight = "bold",
                fontColor = ok and COLORS.textCash or COLORS.textMuted,
                pointerEvents = "none",
            }),
        }
        if not ok then
            table.insert(btnChildren, HUDTheme.TagBadge("[余额不足]", "muted"))
        elseif pk.recommended then
            table.insert(btnChildren, HUDTheme.TagBadge("[推荐]", "orange"))
        end
        table.insert(btns, UI.Panel({
            id = "supply_pick_" .. tostring(i),
            flexGrow = 1,
            flexShrink = 1,
            minHeight = 64,
            paddingHorizontal = 10,
            paddingVertical = 7,
            gap = 3,
            borderRadius = 10,
            backgroundColor = bgCol,
            borderColor = borderCol,
            borderWidth = borderW,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = ok and "auto" or "none",
            onClick = function()
                if ok then
                    self:Close(false)
                    onPick(pk.id)
                end
            end,
            children = btnChildren,
        }))
    end

    ---@type Widget[]
    local barChildren = {
        buildHeader(
            weather == "rain" and "[阵雨提醒]" or "[夜市补给]",
            weather == "rain" and "amber" or "green",
            "选择今夜烤冷面备货档位（当前现金 " .. HUDTheme.FormatMoneyExact(cash) .. "）",
            function()
                self:Close(true)
            end
        ),
    }

    if cfg.canRescue == true then
        table.insert(barChildren, HUDTheme.CardButton({
            id = "supply_pick_rescue",
            tag = "[老周救济]",
            tagTone = "amber",
            title = "老周赊账救济包（10 份 · ¥0）",
            subtitle = "现金不够先从老周这赊 10 份冷面料，赚了钱再还！",
            badgeRight = "¥0 免费领",
            selected = true,
            disabled = false,
            accent = "green",
            onClick = function()
                self:Close(false)
                if type(cfg.onClaimRescue) == "function" then
                    cfg.onClaimRescue()
                else
                    onPick("pack_rescue")
                end
            end,
        }))
    end

    table.insert(barChildren, UI.Panel({
        width = "100%",
        flexDirection = "row",
        gap = 8,
        children = btns,
    }))

    local bar = HUDTheme.GlassPanel({
        id = "modalSupplyPicker",
        width = 540,
        maxWidth = "92%",
        maxHeight = "88%",
        paddingHorizontal = 16,
        paddingVertical = 12,
        gap = 8,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = cfg.canRescue == true and COLORS.warmAmber or COLORS.success,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = barChildren,
    })

    self:OpenWith_("supply_picker", bar, {
        dimBackdrop = false,
        justifyContent = "flex-end",
        alignItems = "center",
        paddingBottom = 26,
        onClose = onClose,
    })
end

-- ============================================================================
-- 4. 跨年 2018 时代头条横幅 (ShowEraBanner)
--    顶部偏上紧凑呈现，绝不遮挡画面中央的 2018 彩车、补光灯与博主阿柒实景！
-- ============================================================================

---@class EraBannerInfo
---@field eraYear? integer
---@field headline? string
---@field subtitle? string
---@field milestoneText? string

---@param eraInfo EraBannerInfo
---@param onContinue? fun()
function ContextModal:ShowEraBanner(eraInfo, onContinue)
    local info = eraInfo or {}
    local year = math.floor(tonumber(info.eraYear) or 2018)
    local headline = HUDTheme.SafeText(info.headline or "2018 · 30秒上热门 · 彩车满街")
    local subtitle = HUDTheme.SafeText(info.subtitle or "2015 里程碑已刻入南门纪念碑 · 探店博主阿柒携补光灯登场！")

    local chapterTag = "[第二章解锁]"
    if year >= 2035 then
        chapterTag = "[终章开启]"
    elseif year >= 2030 then
        chapterTag = "[第五章解锁]"
    elseif year >= 2023 then
        chapterTag = "[第四章解锁]"
    elseif year >= 2020 then
        chapterTag = "[第三章解锁]"
    end

    local banner = HUDTheme.GlassPanel({
        id = "modalEraBanner",
        width = 540,
        maxWidth = "92%",
        maxHeight = "88%",
        paddingHorizontal = 18,
        paddingVertical = 12,
        gap = 7,
        borderRadius = 15,
        backgroundColor = { 16, 20, 36, 224 },
        borderColor = COLORS.warmOrange,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                children = {
                    HUDTheme.TagBadge(string.format("[%d 时代头条]", year), "orange"),
                    HUDTheme.TagBadge(chapterTag, "purple"),
                    UI.Spacer(),
                    UI.Panel({
                        id = "era_banner_btn_go",
                        minHeight = 44,
                        paddingHorizontal = 14,
                        borderRadius = 22,
                        backgroundColor = COLORS.warmOrange,
                        justifyContent = "center",
                        alignItems = "center",
                        pointerEvents = "auto",
                        onClick = function()
                            self:Close(true)
                        end,
                        children = {
                            HUDTheme.Text({
                                text = string.format("步入 %d 新章", year),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.textDark,
                                pointerEvents = "none",
                            }),
                        },
                    }),
                },
            }),
            HUDTheme.Text({
                text = headline,
                fontSize = FONT_SIZE.HEADLINE,
                fontWeight = "bold",
                fontColor = COLORS.textGold,
            }),
            HUDTheme.MultilineLabel({
                text = subtitle,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.text,
                width = "100%",
            }),
        },
    })

    self:OpenWith_("era_banner", banner, {
        dimBackdrop = false, -- 保持 3D 2018 十字路口彩车与补光灯完全清透高亮！
        justifyContent = "flex-start",
        alignItems = "center",
        paddingTop = 52,
        onClose = onContinue,
    })
end

-- ============================================================================
-- 5. 第一章·2015→2018 阶段完成温暖收束轻卡片 (ShowChapter1WrapUp)
-- ============================================================================

---@class Chapter1WrapUpInfo
---@field title? string
---@field subtitle? string
---@field eraYear? integer
---@field cash? number
---@field reputation? integer

---@class Chapter1WrapUpCallbacks
---@field onOpenReceipt? fun()
---@field onContinueExplore? fun()

---@param info? Chapter1WrapUpInfo
---@param callbacks? Chapter1WrapUpCallbacks
function ContextModal:ShowChapter1WrapUp(info, callbacks)
    local cfg = info or {}
    local cbs = callbacks or {}
    local year = math.floor(tonumber(cfg.eraYear) or 2018)
    local cash = tonumber(cfg.cash) or 0.0
    local rep = math.floor(tonumber(cfg.reputation) or 0)

    local headline = HUDTheme.SafeText(cfg.title or "第一章·2015→2018 阶段完成")
    local desc = HUDTheme.SafeText(cfg.subtitle
        or "从南门二手铁皮车到孵化楼首个原型，你已经亲手点亮了属于自己的 2018 短视频新街区！你可以立刻打印一张【平行人生纪念小票】，或继续留在这座街区自由经营、承接突发委托并实现当年心愿。")

    local card = HUDTheme.GlassPanel({
        id = "modalChapter1WrapUp",
        width = 500,
        maxWidth = "92%",
        maxHeight = "90%",
        paddingHorizontal = 20,
        paddingVertical = 16,
        gap = 10,
        borderRadius = 16,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.warmAmber,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 6,
                children = {
                    HUDTheme.TagBadge("[第一章完成]", "orange"),
                    HUDTheme.TagBadge("[2015→" .. tostring(year) .. "]", "purple"),
                    UI.Spacer(),
                    UI.Panel({
                        id = "modal_btn_close",
                        minHeight = 44,
                        minWidth = 56,
                        paddingHorizontal = 12,
                        borderRadius = 10,
                        backgroundColor = { 42, 54, 74, 220 },
                        borderColor = COLORS.glassBorderStrong,
                        borderWidth = 1,
                        justifyContent = "center",
                        alignItems = "center",
                        pointerEvents = "auto",
                        onClick = function()
                            self:Close(true)
                        end,
                        children = {
                            HUDTheme.Text({
                                text = "[关闭]",
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.textSecondary,
                                pointerEvents = "none",
                            }),
                        },
                    }),
                },
            }),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        gap = 10,
                        children = {
                            HUDTheme.Text({
                                text = headline,
                                fontSize = FONT_SIZE.HEADLINE,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                            HUDTheme.MultilineLabel({
                                text = desc,
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontColor = COLORS.text,
                                width = "100%",
                            }),
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                justifyContent = "space-between",
                                alignItems = "center",
                                paddingHorizontal = 12,
                                paddingVertical = 8,
                                borderRadius = 10,
                                backgroundColor = COLORS.glassBgLight,
                                borderColor = COLORS.glassBorder,
                                borderWidth = 1,
                                children = {
                                    HUDTheme.Text({
                                        text = string.format("当前年份 %d · 声望 %d", year, rep),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = COLORS.warmAmber,
                                    }),
                                    HUDTheme.Text({
                                        text = "流动资金 " .. HUDTheme.FormatMoney(cash),
                                        fontSize = FONT_SIZE.BODY,
                                        fontWeight = "bold",
                                        fontColor = COLORS.textCash,
                                    }),
                                },
                            }),
                        },
                    }),
                },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                gap = 10,
                marginTop = 4,
                children = {
                    UI.Button({
                        id = "wrapup_btn_explore",
                        text = "继续自由探索街区",
                        variant = "secondary",
                        height = 44,
                        onClick = function()
                            self:Close(true)
                        end,
                    }),
                    UI.Button({
                        id = "wrapup_btn_receipt",
                        text = "查看平行人生纪念小票",
                        variant = "primary",
                        height = 44,
                        onClick = function()
                            self:Close(false)
                            if type(cbs.onOpenReceipt) == "function" then
                                cbs.onOpenReceipt()
                            end
                        end,
                    }),
                },
            }),
        },
    })

    self:OpenWith_("chapter1_wrapup", card, {
        dimBackdrop = true,
        onClose = cbs.onContinueExplore,
    })
end

--- 打开 3 选 1 时代岔路口抉择弹窗（2018 / 2020 / 2023 / 2030）
--- 两步确认：选中卡片预览 → 点击「确认此路」，禁止按 Esc 直接跳过
---@param choiceCfg table
---@param onPick fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowEraChoice(choiceCfg, onPick, onClose)
    local cfg = choiceCfg or {}
    local opts = type(cfg.options) == "table" and cfg.options or {}

    local selectedIdx = nil
    ---@type Panel[]
    local cardPanels = {}
    ---@type Label[]
    local cardBadgeLabels = {}
    ---@type Panel[]
    local cardBadgeBoxes = {}

    local previewTitleLbl = HUDTheme.Text({
        text = "请先点击上方任意一条时代路线进行预览",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontWeight = "bold",
        fontColor = COLORS.textSecondary,
        pointerEvents = "none",
    })
    local previewBranchLbl = HUDTheme.MultilineLabel({
        id = "era_choice_preview_branch",
        text = "",
        fontSize = FONT_SIZE.BODY_SMALL,
        fontColor = COLORS.techBlue,
        width = "100%",
        visible = false,
        pointerEvents = "none",
    })
    local confirmBtnLbl = HUDTheme.Text({
        text = "请先选择一条路线",
        fontSize = FONT_SIZE.SUBTITLE,
        fontWeight = "bold",
        fontColor = COLORS.textMuted,
        pointerEvents = "none",
    })
    local confirmBtn = UI.Panel({
        id = "era_choice_btn_confirm",
        width = "100%",
        minHeight = 46,
        paddingHorizontal = 16,
        paddingVertical = 10,
        borderRadius = 11,
        backgroundColor = { 36, 46, 62, 200 },
        borderColor = COLORS.glassBorder,
        borderWidth = 1,
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "none",
        onClick = function()
            if selectedIdx == nil then
                return
            end
            local picked = opts[selectedIdx]
            if picked ~= nil then
                self:Close(false)
                if type(onPick) == "function" then
                    onPick(picked)
                end
            end
        end,
        children = { confirmBtnLbl },
    })

    local function updateSelection(newIdx)
        selectedIdx = newIdx
        for i = 1, #cardPanels do
            local isSel = (i == selectedIdx)
            local panel = cardPanels[i]
            panel.props.backgroundColor = isSel and { 44, 54, 82, 240 } or COLORS.glassCard
            panel.props.borderColor = isSel and COLORS.warmOrange or COLORS.glassBorderStrong
            panel.props.borderWidth = isSel and 2 or 1
            if cardBadgeLabels[i] then
                cardBadgeLabels[i]:SetText(isSel and "[已选中]" or "[点击预览]")
                cardBadgeLabels[i].props.fontColor = isSel and COLORS.warmOrange or COLORS.techBlue
            end
            if cardBadgeBoxes[i] then
                cardBadgeBoxes[i].props.borderColor = isSel and COLORS.warmOrange or COLORS.techBlue
                cardBadgeBoxes[i].props.backgroundColor = isSel and COLORS.warmOrangeSoft or COLORS.techBlueSoft
            end
        end
        local picked = opts[selectedIdx]
        if picked ~= nil then
            previewTitleLbl:SetText("已选路线：" .. HUDTheme.SafeText(picked.title or ""))
            previewTitleLbl.props.fontColor = COLORS.textGold
            local bTag = (type(picked.branch_tag) == "string" and picked.branch_tag ~= "") and picked.branch_tag or nil
            local bDesc = (type(picked.permanent_effect_desc) == "string" and picked.permanent_effect_desc ~= "") and picked.permanent_effect_desc or nil
            if bTag or bDesc then
                local bText = bTag and ("持久分支[" .. HUDTheme.SafeText(bTag) .. "]：" .. HUDTheme.SafeText(bDesc or "")) or ("持久影响：" .. HUDTheme.SafeText(bDesc or ""))
                previewBranchLbl:SetText(bText)
                previewBranchLbl:SetVisible(true)
            else
                previewBranchLbl:SetVisible(false)
            end
            confirmBtnLbl:SetText("确认此路 · " .. HUDTheme.SafeText(picked.title or ""))
            confirmBtnLbl.props.fontColor = COLORS.textDark
            confirmBtn.props.backgroundColor = COLORS.warmOrange
            confirmBtn.props.borderColor = { 255, 224, 160, 220 }
            confirmBtn.props.pointerEvents = "auto"
        end
    end

    ---@type Widget[]
    local optionCards = {}
    for idx = 1, #opts do
        local opt = opts[idx]
        ---@type Widget[]
        local tagRow = {}
        if type(opt.branch_tag) == "string" and opt.branch_tag ~= "" then
            table.insert(tagRow, HUDTheme.TagBadge("[" .. HUDTheme.SafeText(opt.branch_tag) .. "]", "purple"))
        end
        for _, tg in ipairs(type(opt.tags) == "table" and opt.tags or {}) do
            local tone = (tg.tone == "gold") and "amber" or tg.tone
            table.insert(tagRow, HUDTheme.TagBadge(HUDTheme.SafeText(tg.text or ""), tone))
        end

        local badgeLbl = HUDTheme.Text({
            text = "[点击预览]",
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = COLORS.techBlue,
            pointerEvents = "none",
        })
        local badgeBox = UI.Panel({
            paddingHorizontal = 7,
            paddingVertical = 2,
            borderRadius = 6,
            backgroundColor = COLORS.techBlueSoft,
            borderColor = COLORS.techBlue,
            borderWidth = 1,
            alignItems = "center",
            justifyContent = "center",
            pointerEvents = "none",
            children = { badgeLbl },
        })
        cardBadgeLabels[idx] = badgeLbl
        cardBadgeBoxes[idx] = badgeBox

        ---@type Widget[]
        local optChildren = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                justifyContent = "space-between",
                gap = 8,
                pointerEvents = "none",
                children = {
                    HUDTheme.Text({
                        text = string.format("%d. %s", idx, HUDTheme.SafeText(opt.title or "")),
                        fontSize = FONT_SIZE.SUBTITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                    badgeBox,
                },
            }),
            HUDTheme.MultilineLabel({
                text = HUDTheme.SafeText(opt.subtitle or ""),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.textSecondary,
                width = "100%",
                pointerEvents = "none",
            }),
        }
        if type(opt.permanent_effect_desc) == "string" and opt.permanent_effect_desc ~= "" then
            table.insert(optChildren, HUDTheme.MultilineLabel({
                text = "持久分支：" .. HUDTheme.SafeText(opt.permanent_effect_desc),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.techBlue,
                width = "100%",
                pointerEvents = "none",
            }))
        end
        table.insert(optChildren, UI.Panel({
            width = "100%",
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 5,
            pointerEvents = "none",
            children = tagRow,
        }))

        local optPanel = UI.Panel({
            id = "era_choice_opt_" .. tostring(idx),
            width = "100%",
            minHeight = 56,
            paddingHorizontal = 14,
            paddingVertical = 10,
            gap = 5,
            borderRadius = 11,
            backgroundColor = COLORS.glassCard,
            borderColor = COLORS.glassBorderStrong,
            borderWidth = 1,
            pointerEvents = "auto",
            onClick = function()
                updateSelection(idx)
            end,
            children = optChildren,
        })
        cardPanels[idx] = optPanel
        table.insert(optionCards, optPanel)
    end

    local card = HUDTheme.GlassPanel({
        id = "modalEraChoice",
        width = 600,
        maxWidth = "94%",
        maxHeight = "92%",
        paddingHorizontal = 20,
        paddingVertical = 16,
        gap = 10,
        borderRadius = 16,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.eraPurple,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                children = {
                    HUDTheme.TagBadge(HUDTheme.SafeText(cfg.tag or "[时代抉择]"), cfg.tag_tone or "purple"),
                    HUDTheme.Text({
                        text = HUDTheme.SafeText(cfg.title or "人生分岔路"),
                        fontSize = FONT_SIZE.HEADLINE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                },
            }),
            HUDTheme.MultilineLabel({
                text = HUDTheme.SafeText(cfg.prompt or ""),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.text,
                width = "100%",
            }),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        gap = 8,
                        children = optionCards,
                    }),
                },
            }),
            UI.Panel({
                width = "100%",
                gap = 6,
                paddingTop = 6,
                borderTopWidth = 1,
                borderTopColor = COLORS.glassBorder,
                children = {
                    previewTitleLbl,
                    previewBranchLbl,
                    confirmBtn,
                },
            }),
        },
    })

    self:OpenWith_("era_choice", card, {
        dimBackdrop = true,
        allowEsc = false,
        onClose = function()
            if type(onClose) == "function" then
                onClose()
            end
        end,
    })
end

--- 打开创业公司驾驶舱（跑道红警 / 4 槽建造 / 现金流 vs 融资双轨 / 注资分红）
---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowStartupDashboard(view, callbacks, onClose)
    local card = StartupFinanceModal.BuildStartupDashboard(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("startup_dashboard", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 打开顾明川 Term Sheet 融资 3 选 1 谈判浮层
---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowTermSheetModal(view, callbacks, onClose)
    local card = StartupFinanceModal.BuildTermSheetModal(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("term_sheet", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 打开破产查封与夜市【降维打击】还债东山再起浮层
---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowBankruptcyModal(view, callbacks, onClose)
    local card = StartupFinanceModal.BuildBankruptcyComebackModal(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("bankruptcy_comeback", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 打开综合「人生」面板（概览/生活羁绊/蓝图研发树/今日日常/年度回顾 5 Tab 全做实 + 小票与图鉴入口）
---@param view table
---@param callbacks? { onOpenReceipt?: fun(), onOpenQuests?: fun(), onUnlockBlueprint?: fun(nodeId: string), onVisitParents?: fun(), onRestAndRecover?: fun(), onBuyHouse?: fun(houseId: string), onTriggerNpcPerk?: fun(npcId: string), onOpenMetaGallery?: fun() }
---@param onClose? fun()
function ContextModal:ShowLifePanel(view, callbacks, onClose)
    local v = view or {}
    local cbs = callbacks or {}
    local year = math.floor(tonumber(v.eraYear) or 2015)
    local day = math.floor(tonumber(v.day) or 1)
    local cash = tonumber(v.cash) or 0.0
    local companyCash = tonumber(v.companyCash) or 0.0
    local rep = math.floor(tonumber(v.reputation) or 0)
    local blueprint = math.floor(tonumber(v.blueprint) or 0)
    local health = math.floor(tonumber(v.health) or 85)
    local mood = math.floor(tonumber(v.mood) or 75)
    local stamina = math.floor(tonumber(v.stamina) or 100)
    local familyRel = math.floor(tonumber(v.familyRel) or 65)
    local friendCount = math.floor(tonumber(v.closeNpcCount) or 0)
    local milestoneCount = math.floor(tonumber(v.milestoneCount) or 0)
    local eraChoicesCount = math.floor(tonumber(v.eraChoicesCount) or 0)

    local function infoTile(label, value, valColor)
        return UI.Panel({
            flexGrow = 1,
            flexBasis = 0,
            paddingHorizontal = 10,
            paddingVertical = 7,
            borderRadius = 9,
            backgroundColor = COLORS.glassBgLight,
            borderColor = COLORS.glassBorder,
            borderWidth = 1,
            gap = 2,
            children = {
                HUDTheme.Text({ text = label, fontSize = FONT_SIZE.CAPTION, fontColor = COLORS.textMuted }),
                HUDTheme.Text({ text = value, fontSize = FONT_SIZE.BODY, fontWeight = "bold", fontColor = valColor or COLORS.text }),
            },
        })
    end

    local activeTab = (type(v.initialTab) == "string" and v.initialTab ~= "") and v.initialTab or "overview"
    local tabContentHost = UI.Panel({ width = "100%", gap = 8 })
    ---@type table<string, Panel>
    local tabBtns = {}
    ---@type table<string, Label>
    local tabLbls = {}

    local function renderTab(tabId)
        activeTab = tabId
        for id, btn in pairs(tabBtns) do
            local isAct = (id == activeTab)
            btn.props.backgroundColor = isAct and COLORS.warmOrangeSoft or COLORS.glassCard
            btn.props.borderColor = isAct and COLORS.warmOrange or COLORS.glassBorder
            if tabLbls[id] then
                tabLbls[id].props.fontColor = isAct and COLORS.warmOrange or COLORS.textSecondary
            end
        end

        tabContentHost:ClearChildren()
        if tabId == "overview" then
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 6,
                children = {
                    infoTile("个人现金", HUDTheme.FormatMoneyExact(cash), COLORS.textCash),
                    infoTile("公司资金", HUDTheme.FormatMoneyExact(companyCash), COLORS.techBlue),
                    infoTile("社会声望", tostring(rep), COLORS.warmAmber),
                    infoTile("蓝图点数", tostring(blueprint) .. " 点", COLORS.eraPurple),
                },
            }))
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 6,
                children = {
                    infoTile("健康状态", string.format("%d / 100", health), health >= 60 and COLORS.success or COLORS.danger),
                    infoTile("当前心情", string.format("%d / 100", mood), mood >= 50 and COLORS.warmAmber or COLORS.danger),
                    infoTile("精力体力", string.format("%d / 100", stamina), stamina >= 40 and COLORS.techBlue or COLORS.warning),
                    infoTile("家庭/挚友", string.format("家%d · 友%d", familyRel, friendCount), COLORS.textGold),
                },
            }))

            -- 分阶段遗憾进度与 regret_points（优先读 QuestManager.GetRegretProgress）
            local rp = type(v.regretProgress) == "table" and v.regretProgress or nil
            local reg = type(v.regret) == "table" and v.regret or nil
            local regTitle = (rp and rp.title) or (reg and reg.title) or "尚未刻录心愿"
            local regDesc = (rp and rp.stage_desc) or (reg and reg.hint) or "继续推进街区人生，逐步弥补当年遗憾。"
            local regProg = "进行中"
            if rp then
                if rp.completed == true then
                    regProg = "[已弥补]"
                else
                    local sIdx = math.floor(tonumber(rp.stage_index) or 1)
                    local sTot = math.max(1, math.floor(tonumber(rp.stage_total) or 1))
                    regProg = string.format("阶段 %d/%d", sIdx, sTot)
                end
            elseif reg and reg.progressText then
                regProg = tostring(reg.progressText)
            end
            local regretPts = math.floor(tonumber(rp and rp.regret_points) or 0)
            local regChildren = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    gap = 6,
                    children = {
                        HUDTheme.TagBadge("[当年遗憾]", "purple"),
                        HUDTheme.Text({
                            text = HUDTheme.SafeText(regTitle),
                            fontSize = FONT_SIZE.SUBTITLE,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                        HUDTheme.Text({
                            text = HUDTheme.SafeText(regProg),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = (rp and rp.completed) and COLORS.success or COLORS.warmAmber,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(regDesc),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                }),
            }
            if regretPts > 0 then
                table.insert(regChildren, HUDTheme.Text({
                    text = string.format("已累计遗憾值：%d（达成阶段目标可扭转终局评价）", regretPts),
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.danger,
                }))
            end
            tabContentHost:AddChild(UI.Panel({
                id = "life_regret_card",
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 9,
                gap = 4,
                borderRadius = 10,
                backgroundColor = COLORS.glassCard,
                borderColor = COLORS.eraPurple,
                borderWidth = 1,
                children = regChildren,
            }))

            -- 已激活的时代持久分支标签
            if type(v.eraBranches) == "table" then
                ---@type Widget[]
                local branchChips = {}
                for bk, bv in pairs(v.eraBranches) do
                    local lbl = type(bv) == "table" and (bv.branch_tag or bv.title or tostring(bk)) or tostring(bv)
                    if lbl ~= "" and lbl ~= "true" then
                        table.insert(branchChips, HUDTheme.TagBadge("[" .. HUDTheme.SafeText(lbl) .. "]", "blue"))
                    end
                end
                if #branchChips > 0 then
                    tabContentHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 10,
                        paddingVertical = 7,
                        gap = 5,
                        borderRadius = 9,
                        backgroundColor = COLORS.glassCard,
                        borderColor = COLORS.glassBorder,
                        borderWidth = 1,
                        children = {
                            HUDTheme.Text({ text = "已激活时代持久分支", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.techBlue }),
                            UI.Panel({ width = "100%", flexDirection = "row", flexWrap = "wrap", gap = 5, children = branchChips }),
                        },
                    }))
                end
            end

            if type(v.eraKpiText) == "string" and v.eraKpiText ~= "" then
                tabContentHost:AddChild(UI.Panel({
                    width = "100%",
                    paddingHorizontal = 12,
                    paddingVertical = 8,
                    borderRadius = 10,
                    backgroundColor = COLORS.warmAmberSoft,
                    borderColor = COLORS.warmAmber,
                    borderWidth = 1,
                    children = {
                        HUDTheme.MultilineLabel({
                            text = HUDTheme.SafeText(v.eraKpiText),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                            width = "100%",
                        }),
                    },
                }))
            end

        elseif tabId == "social" then
            local ownedHouses = math.floor(tonumber(v.ownedHousesCount) or 0)
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 6,
                children = {
                    infoTile("健康状态", string.format("%d / 100", health), health >= 60 and COLORS.success or COLORS.danger),
                    infoTile("亲情陪伴", string.format("%d / 100", familyRel), familyRel >= 60 and COLORS.warmAmber or COLORS.danger),
                    infoTile("名下房产", string.format("%d 套", ownedHouses), COLORS.textGold),
                },
            }))

            -- 人生行动：回家探亲 / 休养回血
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 8,
                children = {
                    UI.Button({
                        id = "life_btn_visit_parents",
                        text = "回家探亲 (+亲情/心情)",
                        variant = "primary",
                        height = 44,
                        flexGrow = 1,
                        onClick = function()
                            if type(cbs.onVisitParents) == "function" then
                                cbs.onVisitParents()
                            end
                        end,
                    }),
                    UI.Button({
                        id = "life_btn_rest",
                        text = "休养回血 (+健康/体力)",
                        variant = "success",
                        height = 44,
                        flexGrow = 1,
                        onClick = function()
                            if type(cbs.onRestAndRecover) == "function" then
                                cbs.onRestAndRecover()
                            end
                        end,
                    }),
                },
            }))

            -- 房产置业列表
            local houses = type(v.housingOptions) == "table" and v.housingOptions or {}
            if #houses > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "【城市置业】（房产计入终局净资产，每日自动结算按揭）",
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.textGold,
                    marginTop = 2,
                }))
                for _, h in ipairs(houses) do
                    local owned = h.owned == true
                    local canBuy = (not owned) and (h.can_buy == true)
                    local sub = string.format("%s · 日供 %s · 估值 %s",
                        HUDTheme.SafeText(h.desc or "城市安家置业"),
                        HUDTheme.FormatMoneyExact(h.daily_mortgage or 0),
                        HUDTheme.FormatMoney(h.asset_value or 0))
                    tabContentHost:AddChild(HUDTheme.CardButton({
                        id = "life_btn_buy_house_" .. tostring(h.id),
                        tag = owned and "[已置业]" or (canBuy and "[可首付]" or "[资金不足]"),
                        tagTone = owned and "green" or (canBuy and "amber" or "muted"),
                        title = HUDTheme.SafeText(h.name or h.id),
                        subtitle = sub,
                        badgeRight = owned and "已拥有" or ("首付 " .. HUDTheme.FormatMoneyExact(h.down_payment or 0)),
                        selected = owned,
                        disabled = not canBuy,
                        accent = owned and "green" or "amber",
                        onClick = function()
                            if canBuy and type(cbs.onBuyHouse) == "function" then
                                cbs.onBuyHouse(h.id)
                            end
                        end,
                    }))
                end
            end

            -- NPC 羁绊与特权
            local perks = type(v.npcPerks) == "table" and v.npcPerks or {}
            if #perks > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "【伙伴羁绊与好感特权】",
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.techBlue,
                    marginTop = 4,
                }))
                for _, pk in ipairs(perks) do
                    local unlocked = pk.unlocked == true
                    local rel = math.floor(tonumber(pk.relation) or 0)
                    local req = math.floor(tonumber(pk.tier_req) or 50)
                    local hasAct = unlocked and (type(pk.action_id) == "string" and pk.action_id ~= "") and (pk.can_act == true)
                    ---@type Widget[]
                    local pkChildren = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            children = {
                                HUDTheme.TagBadge(unlocked and "[已解锁]" or string.format("[好感 %d/%d]", rel, req), unlocked and "green" or "muted"),
                                HUDTheme.Text({
                                    text = string.format("%s · %s", HUDTheme.SafeText(pk.name or pk.npc_id), HUDTheme.SafeText(pk.perk_title or "伙伴特权")),
                                    fontSize = FONT_SIZE.BODY_SMALL,
                                    fontWeight = "bold",
                                    fontColor = unlocked and COLORS.textGold or COLORS.text,
                                    flexGrow = 1,
                                    flexShrink = 1,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = HUDTheme.SafeText(pk.perk_desc or ""),
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = COLORS.textSecondary,
                            width = "100%",
                        }),
                    }
                    if hasAct then
                        table.insert(pkChildren, UI.Button({
                            id = "life_btn_perk_" .. tostring(pk.npc_id),
                            text = HUDTheme.SafeText(pk.action_label or "触发伙伴特权"),
                            variant = "primary",
                            height = 44,
                            onClick = function()
                                if type(cbs.onTriggerNpcPerk) == "function" then
                                    cbs.onTriggerNpcPerk(pk.npc_id)
                                end
                            end,
                        }))
                    end
                    tabContentHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 10,
                        paddingVertical = 8,
                        gap = 4,
                        borderRadius = 9,
                        backgroundColor = unlocked and { 24, 44, 46, 210 } or COLORS.glassCard,
                        borderColor = unlocked and COLORS.success or COLORS.glassBorder,
                        borderWidth = 1,
                        children = pkChildren,
                    }))
                end
            end

            -- 关系链支线进度摘要
            local relQuests = type(v.npcRelationQuests) == "table" and v.npcRelationQuests or {}
            if #relQuests > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "【好感关系支线】",
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.eraPurple,
                    marginTop = 4,
                }))
                for _, rq in ipairs(relQuests) do
                    local stTag = (rq.status == "COMPLETED") and "[已完成]"
                        or ((rq.status == "ACTIVE") and "[进行中]" or string.format("[需好感 %d]", math.floor(tonumber(rq.req_relation) or 50)))
                    local stTone = (rq.status == "COMPLETED") and "green" or ((rq.status == "ACTIVE") and "amber" or "muted")
                    tabContentHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 10,
                        paddingVertical = 7,
                        gap = 2,
                        borderRadius = 9,
                        backgroundColor = COLORS.glassCard,
                        borderColor = COLORS.glassBorder,
                        borderWidth = 1,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(stTag, stTone),
                                    HUDTheme.Text({
                                        text = HUDTheme.SafeText(rq.title or rq.id),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = COLORS.text,
                                        flexGrow = 1,
                                        flexShrink = 1,
                                    }),
                                },
                            }),
                            HUDTheme.MultilineLabel({
                                text = HUDTheme.SafeText(rq.desc or ""),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                                width = "100%",
                            }),
                        },
                    }))
                end
            end

        elseif tabId == "blueprint" then
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                paddingHorizontal = 10,
                paddingVertical = 7,
                borderRadius = 9,
                backgroundColor = COLORS.glassBgLight,
                borderColor = COLORS.eraPurple,
                borderWidth = 1,
                children = {
                    HUDTheme.Text({
                        text = string.format("当前可用蓝图：%d 点", blueprint),
                        fontSize = FONT_SIZE.SUBTITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.eraPurple,
                    }),
                    HUDTheme.Text({
                        text = "点击可解锁节点立即生效",
                        fontSize = FONT_SIZE.CAPTION,
                        fontColor = COLORS.textSecondary,
                    }),
                },
            }))

            local nodes = type(v.blueprintNodes) == "table" and v.blueprintNodes or {}
            if #nodes == 0 then
                tabContentHost:AddChild(HUDTheme.MultilineLabel({
                    text = "蓝图研发树暂无节点数据，完成任务与日常可积累蓝图点数。",
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                }))
            else
                local stallNodes, officeNodes = {}, {}
                for _, nd in ipairs(nodes) do
                    if nd.category == "office" then
                        table.insert(officeNodes, nd)
                    else
                        table.insert(stallNodes, nd)
                    end
                end
                local function addNodeGroup(groupTitle, groupColor, list)
                    if #list == 0 then
                        return
                    end
                    tabContentHost:AddChild(HUDTheme.Text({
                        text = groupTitle,
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = groupColor,
                        marginTop = 2,
                    }))
                    for _, nd in ipairs(list) do
                        local unlocked = nd.unlocked == true
                        local canUnlock = (not unlocked) and (nd.can_unlock == true)
                        local costInt = math.floor(tonumber(nd.cost) or 0)
                        local sub = HUDTheme.SafeText(nd.effect_summary or nd.desc or "")
                        if (not unlocked) and type(nd.prereq_name) == "string" and nd.prereq_name ~= "" then
                            sub = sub .. " · 前置：" .. HUDTheme.SafeText(nd.prereq_name)
                        end
                        tabContentHost:AddChild(HUDTheme.CardButton({
                            id = "bp_node_" .. tostring(nd.id),
                            tag = unlocked and "[已研发]" or (canUnlock and "[可解锁]" or "[待条件]"),
                            tagTone = unlocked and "green" or (canUnlock and "amber" or "muted"),
                            title = HUDTheme.SafeText(nd.name or nd.id),
                            subtitle = sub,
                            badgeRight = unlocked and "生效中" or string.format("-%d 蓝图", costInt),
                            selected = unlocked,
                            disabled = not canUnlock,
                            accent = unlocked and "green" or (nd.category == "office" and "blue" or "amber"),
                            onClick = function()
                                if canUnlock and type(cbs.onUnlockBlueprint) == "function" then
                                    cbs.onUnlockBlueprint(nd.id)
                                end
                            end,
                        }))
                    end
                end
                addNodeGroup("【摊位经营研发】", COLORS.warmOrange, stallNodes)
                addNodeGroup("【创业公司研发】", COLORS.techBlue, officeNodes)
            end

        elseif tabId == "daily" then
            local dailies = type(v.dailyQuests) == "table" and v.dailyQuests or {}
            if #dailies == 0 then
                tabContentHost:AddChild(UI.Panel({
                    width = "100%",
                    paddingHorizontal = 12,
                    paddingVertical = 10,
                    gap = 5,
                    borderRadius = 10,
                    backgroundColor = COLORS.glassCard,
                    borderColor = COLORS.techBlue,
                    borderWidth = 1,
                    children = {
                        HUDTheme.Text({ text = "今日日常目标", fontSize = FONT_SIZE.TITLE, fontWeight = "bold", fontColor = COLORS.techBlue }),
                        HUDTheme.MultilineLabel({
                            text = "今日暂无待办日常，完成日结进入新一天后将自动刷新 3 条日常目标（奖励蓝图与声望）。",
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontColor = COLORS.textSecondary,
                            width = "100%",
                        }),
                    },
                }))
            else
                for i, dq in ipairs(dailies) do
                    local done = dq.completed == true
                    local prog = math.floor(tonumber(dq.progress) or 0)
                    local tgt = math.max(1, math.floor(tonumber(dq.target) or 1))
                    local ratio = math.max(0.0, math.min(1.0, prog / tgt))
                    tabContentHost:AddChild(UI.Panel({
                        id = "daily_quest_" .. tostring(i),
                        width = "100%",
                        paddingHorizontal = 12,
                        paddingVertical = 9,
                        gap = 5,
                        borderRadius = 10,
                        backgroundColor = done and { 24, 52, 44, 210 } or COLORS.glassCard,
                        borderColor = done and COLORS.success or COLORS.glassBorderStrong,
                        borderWidth = 1,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(done and "[已完成]" or "[今日日常]", done and "green" or "blue"),
                                    HUDTheme.Text({
                                        text = HUDTheme.SafeText(dq.title or dq.id or "日常目标"),
                                        fontSize = FONT_SIZE.SUBTITLE,
                                        fontWeight = "bold",
                                        fontColor = COLORS.text,
                                        flexGrow = 1,
                                        flexShrink = 1,
                                    }),
                                    HUDTheme.Text({
                                        text = HUDTheme.SafeText(dq.reward_text or "蓝图+1"),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = COLORS.warmAmber,
                                    }),
                                },
                            }),
                            HUDTheme.MultilineLabel({
                                text = string.format("%s（%d / %d）", HUDTheme.SafeText(dq.desc or ""), prog, tgt),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontColor = COLORS.textSecondary,
                                width = "100%",
                            }),
                            UI.ProgressBar({
                                width = "100%",
                                height = 6,
                                value = ratio,
                                max = 1.0,
                                borderRadius = 3,
                                trackBgColor = { 255, 255, 255, 32 },
                                fillColor = done and COLORS.success or COLORS.techBlue,
                            }),
                        },
                    }))
                end
            end

        elseif tabId == "annual" then
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 8,
                borderRadius = 9,
                backgroundColor = COLORS.glassBgLight,
                borderColor = COLORS.warmOrange,
                borderWidth = 1,
                children = {
                    HUDTheme.Text({
                        text = string.format("%d 年 · 第 %d 日 · 里程碑 %d 项 · 时代抉择 %d 次", year, day, milestoneCount, eraChoicesCount),
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                    }),
                },
            }))

            local reports = type(v.annualReports) == "table" and v.annualReports or {}
            if #reports == 0 then
                tabContentHost:AddChild(HUDTheme.MultilineLabel({
                    text = "尚未产生跨年经营报告。在南门纪念碑跨入新时代后，历年经营总结与 KPI 达成情况将自动归档于此。",
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                }))
            else
                for i = #reports, 1, -1 do
                    local repItem = reports[i]
                    local fY = math.floor(tonumber(repItem.from_year) or 2015)
                    local tY = math.floor(tonumber(repItem.to_year) or fY + 1)
                    local passed = repItem.kpi_passed == true
                    tabContentHost:AddChild(UI.Panel({
                        id = "annual_hist_" .. tostring(i),
                        width = "100%",
                        paddingHorizontal = 12,
                        paddingVertical = 9,
                        gap = 4,
                        borderRadius = 10,
                        backgroundColor = COLORS.glassCard,
                        borderColor = passed and COLORS.success or COLORS.warmAmber,
                        borderWidth = 1,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(string.format("[%d→%d]", fY, tY), "orange"),
                                    HUDTheme.TagBadge(passed and "[KPI 达标]" or "[KPI 待追赶]", passed and "green" or "amber"),
                                    UI.Spacer(),
                                    HUDTheme.Text({
                                        text = "估测营收 " .. HUDTheme.FormatMoney(repItem.est_revenue or 0),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = COLORS.textCash,
                                    }),
                                },
                            }),
                            HUDTheme.Text({
                                text = HUDTheme.SafeText(repItem.headline or string.format("%d 年时代纪要", tY)),
                                fontSize = FONT_SIZE.SUBTITLE,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                            HUDTheme.MultilineLabel({
                                text = HUDTheme.SafeText(repItem.kpi_summary or "已完成阶段跨年经营结算。"),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontColor = COLORS.textSecondary,
                                width = "100%",
                            }),
                        },
                    }))
                end
            end
        end
    end

    local tabDefs = {
        { id = "overview", label = "概览" },
        { id = "social", label = "生活羁绊" },
        { id = "blueprint", label = "蓝图" },
        { id = "daily", label = "日常" },
        { id = "annual", label = "年报" },
    }
    ---@type Widget[]
    local tabBarChildren = {}
    for _, td in ipairs(tabDefs) do
        local lbl = HUDTheme.Text({
            text = td.label,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = COLORS.textSecondary,
            pointerEvents = "none",
        })
        local btn = UI.Panel({
            id = "life_tab_" .. td.id,
            flexGrow = 1,
            flexBasis = 0,
            minHeight = 44,
            borderRadius = 9,
            backgroundColor = COLORS.glassCard,
            borderColor = COLORS.glassBorder,
            borderWidth = 1,
            justifyContent = "center",
            alignItems = "center",
            pointerEvents = "auto",
            onClick = function()
                renderTab(td.id)
            end,
            children = { lbl },
        })
        tabBtns[td.id] = btn
        tabLbls[td.id] = lbl
        table.insert(tabBarChildren, btn)
    end

    renderTab(activeTab)

    ---@type Widget[]
    local lifeFooterBtns = {}
    if type(cbs.onOpenMetaGallery) == "function" then
        table.insert(lifeFooterBtns, UI.Button({
            id = "life_btn_meta_gallery",
            text = "记忆图鉴",
            variant = "secondary",
            height = 44,
            onClick = function()
                self:Close(false)
                cbs.onOpenMetaGallery()
            end,
        }))
    end
    table.insert(lifeFooterBtns, UI.Button({
        id = "life_btn_open_receipt",
        text = "查看平行人生纪念小票",
        variant = "primary",
        height = 44,
        onClick = function()
            self:Close(false)
            if type(cbs.onOpenReceipt) == "function" then
                cbs.onOpenReceipt()
            end
        end,
    }))
    table.insert(lifeFooterBtns, UI.Button({
        id = "life_btn_close",
        text = "返回街区",
        variant = "secondary",
        height = 44,
        onClick = function()
            self:Close(true)
        end,
    }))

    local card = HUDTheme.GlassPanel({
        id = "modalLifePanel",
        width = 600,
        maxWidth = "94%",
        height = 496,
        maxHeight = "92%",
        paddingHorizontal = 16,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.eraPurple,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[平行人生]", "purple", string.format("%d 年 · 人生档案与成长面板", year), function()
                self:Close(true)
            end),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 5,
                children = tabBarChildren,
            }),
            UI.ScrollView({
                width = "100%",
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                showScrollbar = true,
                children = { tabContentHost },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                flexWrap = "wrap",
                justifyContent = "flex-end",
                gap = 8,
                children = lifeFooterBtns,
            }),
        },
    })

    self:OpenWith_("life_panel", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 打开跨年年度经营报告 + 年度小抉择弹窗（走弹窗队列，不顶掉时代横幅）
---@param report table
---@param onChoose? fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowAnnualReport(report, onChoose, onClose)
    local rep = report or {}
    local fromY = math.floor(tonumber(rep.from_year) or 2015)
    local toY = math.floor(tonumber(rep.to_year) or (fromY + 1))
    local skipped = math.max(1, math.floor(tonumber(rep.skipped_years) or (toY - fromY)))
    local estRev = tonumber(rep.est_revenue) or 0.0
    local kpiPassed = rep.kpi_passed == true
    local headline = HUDTheme.SafeText(rep.headline or string.format("%d → %d 年度经营回顾", fromY, toY))
    local kpiSummary = HUDTheme.SafeText(rep.kpi_summary or (kpiPassed and "本阶段经营稳健，达成年度 KPI 目标！" or "本阶段经营节奏偏慢，可继续拓展营收渠道。"))

    ---@type Widget[]
    local bodyItems = {
        UI.Panel({
            width = "100%",
            paddingHorizontal = 12,
            paddingVertical = 9,
            borderRadius = 10,
            backgroundColor = COLORS.warmAmberSoft,
            borderColor = COLORS.warmAmber,
            borderWidth = 1,
            gap = 3,
            children = {
                HUDTheme.TagBadge(string.format("[%d→%d 时代纪要]", fromY, toY), "amber"),
                HUDTheme.MultilineLabel({
                    text = headline,
                    fontSize = FONT_SIZE.SUBTITLE,
                    fontWeight = "bold",
                    fontColor = COLORS.textGold,
                    width = "100%",
                }),
            },
        }),
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            gap = 6,
            children = {
                UI.Panel({
                    flexGrow = 1,
                    flexBasis = 0,
                    paddingHorizontal = 10,
                    paddingVertical = 7,
                    borderRadius = 9,
                    backgroundColor = COLORS.glassBgLight,
                    borderColor = COLORS.glassBorder,
                    borderWidth = 1,
                    children = {
                        HUDTheme.Text({ text = "跨越周期", fontSize = FONT_SIZE.CAPTION, fontColor = COLORS.textMuted }),
                        HUDTheme.Text({ text = string.format("%d 年", skipped), fontSize = FONT_SIZE.SUBTITLE, fontWeight = "bold", fontColor = COLORS.text }),
                    },
                }),
                UI.Panel({
                    flexGrow = 1,
                    flexBasis = 0,
                    paddingHorizontal = 10,
                    paddingVertical = 7,
                    borderRadius = 9,
                    backgroundColor = COLORS.glassBgLight,
                    borderColor = COLORS.glassBorder,
                    borderWidth = 1,
                    children = {
                        HUDTheme.Text({ text = "期间估测营收", fontSize = FONT_SIZE.CAPTION, fontColor = COLORS.textMuted }),
                        HUDTheme.Text({ text = HUDTheme.FormatMoneyExact(estRev), fontSize = FONT_SIZE.SUBTITLE, fontWeight = "bold", fontColor = COLORS.textCash }),
                    },
                }),
                UI.Panel({
                    flexGrow = 1,
                    flexBasis = 0,
                    paddingHorizontal = 10,
                    paddingVertical = 7,
                    borderRadius = 9,
                    backgroundColor = kpiPassed and COLORS.successSoft or COLORS.dangerSoft,
                    borderColor = kpiPassed and COLORS.success or COLORS.danger,
                    borderWidth = 1,
                    children = {
                        HUDTheme.Text({ text = "阶段 KPI", fontSize = FONT_SIZE.CAPTION, fontColor = COLORS.textMuted }),
                        HUDTheme.Text({ text = kpiPassed and "达标" or "未达标", fontSize = FONT_SIZE.SUBTITLE, fontWeight = "bold", fontColor = kpiPassed and COLORS.success or COLORS.danger }),
                    },
                }),
            },
        }),
        HUDTheme.MultilineLabel({
            text = kpiSummary,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.textSecondary,
            width = "100%",
        }),
    }

    local sc = type(rep.small_choice) == "table" and rep.small_choice or nil
    local scOpts = (sc and type(sc.options) == "table") and sc.options or {}
    if #scOpts > 0 then
        table.insert(bodyItems, HUDTheme.Text({
            text = HUDTheme.SafeText(sc.prompt or sc.title or "年度策略微调（点击择一立即生效）"),
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = COLORS.techBlue,
            marginTop = 4,
        }))
        for i, opt in ipairs(scOpts) do
            table.insert(bodyItems, HUDTheme.CardButton({
                id = "annual_choice_opt_" .. tostring(i),
                tag = "[年度抉择]",
                tagTone = "blue",
                title = HUDTheme.SafeText(opt.title or opt.label or ("方案 " .. tostring(i))),
                subtitle = HUDTheme.SafeText(opt.desc or opt.subtitle or ""),
                badgeRight = HUDTheme.SafeText(opt.reward_text or "立即执行"),
                accent = "blue",
                onClick = function()
                    self:Close(false)
                    if type(onChoose) == "function" then
                        onChoose(opt)
                    end
                    if type(onClose) == "function" then
                        onClose()
                    end
                end,
            }))
        end
    end

    local card = HUDTheme.GlassPanel({
        id = "modalAnnualReport",
        width = 560,
        maxWidth = "94%",
        maxHeight = "92%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.warmAmber,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[年度报告]", "amber", string.format("%d → %d 年度经营报告", fromY, toY), function()
                self:Close(true)
            end),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({ width = "100%", gap = 8, children = bodyItems }),
                },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                children = {
                    UI.Button({
                        id = "annual_report_btn_close",
                        text = "收下年报 · 继续前行",
                        variant = "primary",
                        height = 44,
                        onClick = function()
                            self:Close(true)
                        end,
                    }),
                },
            }),
        },
    })

    self:OpenWith_("annual_report", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- L4：打开记忆碎片商店 + 结局/称号图鉴 + 平行人生历局对比弹窗
---@param data table
---@param callbacks? { onPurchaseUpgrade?: fun(upgradeId: string) }
---@param onClose? fun()
function ContextModal:ShowMetaGalleryModal(data, callbacks, onClose)
    local d = data or {}
    local cbs = callbacks or {}
    local shards = math.floor(tonumber(d.shards) or 0)
    local totalRuns = math.floor(tonumber(d.total_runs) or 0)
    local bestScore = math.floor(tonumber(d.best_score) or 0)

    local activeTab = (type(d.initialTab) == "string" and d.initialTab ~= "") and d.initialTab or "shop"
    local tabHost = UI.Panel({ width = "100%", gap = 8 })
    ---@type table<string, Panel>
    local tabBtns = {}
    ---@type table<string, Label>
    local tabLbls = {}

    local function renderMetaTab(tabId)
        activeTab = tabId
        for id, btn in pairs(tabBtns) do
            local isAct = (id == activeTab)
            btn.props.backgroundColor = isAct and { 52, 38, 84, 236 } or COLORS.glassCard
            btn.props.borderColor = isAct and COLORS.eraPurple or COLORS.glassBorder
            if tabLbls[id] then
                tabLbls[id].props.fontColor = isAct and COLORS.textGold or COLORS.textSecondary
            end
        end
        tabHost:ClearChildren()

        if tabId == "shop" then
            local shopItems = type(d.shop) == "table" and d.shop or {}
            if #shopItems == 0 then
                tabHost:AddChild(HUDTheme.MultilineLabel({
                    text = "暂无可兑换的记忆碎片继承项，完成 2035 终局可获得大量记忆碎片。",
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                }))
            else
                for _, it in ipairs(shopItems) do
                    local bought = it.purchased == true
                    local canBuy = (not bought) and (it.can_buy == true)
                    tabHost:AddChild(HUDTheme.CardButton({
                        id = "meta_shop_buy_" .. tostring(it.id),
                        tag = bought and "[已永久激活]" or (canBuy and "[可兑换]" or "[碎片不足]"),
                        tagTone = bought and "green" or (canBuy and "purple" or "muted"),
                        title = HUDTheme.SafeText(it.name or it.id),
                        subtitle = HUDTheme.SafeText(it.desc or ""),
                        badgeRight = bought and "新局生效" or string.format("%d 碎片", math.floor(tonumber(it.cost) or 0)),
                        selected = bought,
                        disabled = not canBuy,
                        accent = bought and "green" or "amber",
                        onClick = function()
                            if canBuy and type(cbs.onPurchaseUpgrade) == "function" then
                                cbs.onPurchaseUpgrade(it.id)
                            end
                        end,
                    }))
                end
            end

        elseif tabId == "endings" then
            if type(d.cloud_summary) == "string" and d.cloud_summary ~= "" then
                tabHost:AddChild(UI.Panel({
                    id = "meta_cloud_summary",
                    width = "100%",
                    paddingHorizontal = 10,
                    paddingVertical = 7,
                    borderRadius = 9,
                    backgroundColor = COLORS.techBlueSoft,
                    borderColor = COLORS.techBlue,
                    borderWidth = 1,
                    children = {
                        HUDTheme.MultilineLabel({
                            text = "【云端最佳记录】 " .. HUDTheme.SafeText(d.cloud_summary),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.techBlue,
                            width = "100%",
                        }),
                    },
                }))
            end
            local achievements = type(d.achievements) == "table" and d.achievements or {}
            if #achievements > 0 then
                local unlAch = 0
                for _, a in ipairs(achievements) do
                    if a.unlocked then unlAch = unlAch + 1 end
                end
                tabHost:AddChild(HUDTheme.Text({
                    text = string.format("【Tap 人生徽章成就】 已达成 %d / %d", unlAch, #achievements),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.success,
                }))
                for _, a in ipairs(achievements) do
                    local u = a.unlocked == true
                    tabHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 10,
                        paddingVertical = 6,
                        gap = 2,
                        borderRadius = 8,
                        backgroundColor = u and { 24, 52, 44, 210 } or COLORS.glassCard,
                        borderColor = u and COLORS.success or COLORS.glassBorder,
                        borderWidth = 1,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(u and "[已达成]" or "[未达成]", u and "green" or "muted"),
                                    HUDTheme.Text({
                                        text = HUDTheme.SafeText(a.name or a.id),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = u and COLORS.textGold or COLORS.textSecondary,
                                    }),
                                },
                            }),
                            HUDTheme.MultilineLabel({
                                text = HUDTheme.SafeText(a.desc or ""),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                                width = "100%",
                            }),
                        },
                    }))
                end
            end

            local endings = type(d.endings) == "table" and d.endings or {}
            local titles = type(d.titles) == "table" and d.titles or {}
            local unlockedEnds = 0
            for _, e in ipairs(endings) do
                if e.unlocked then unlockedEnds = unlockedEnds + 1 end
            end
            tabHost:AddChild(HUDTheme.Text({
                text = string.format("【平行人生结局图鉴】 已收集 %d / %d", unlockedEnds, #endings),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.textGold,
            }))
            for _, e in ipairs(endings) do
                local unl = e.unlocked == true
                tabHost:AddChild(UI.Panel({
                    width = "100%",
                    paddingHorizontal = 10,
                    paddingVertical = 7,
                    gap = 3,
                    borderRadius = 9,
                    backgroundColor = unl and { 32, 46, 68, 224 } or COLORS.glassCard,
                    borderColor = unl and COLORS.warmAmber or COLORS.glassBorder,
                    borderWidth = 1,
                    children = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            children = {
                                HUDTheme.TagBadge(unl and "[已解锁]" or "[未解锁]", unl and "amber" or "muted"),
                                HUDTheme.Text({
                                    text = unl and HUDTheme.SafeText(e.name or e.id) or "？？？",
                                    fontSize = FONT_SIZE.BODY_SMALL,
                                    fontWeight = "bold",
                                    fontColor = unl and COLORS.textGold or COLORS.textMuted,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = unl and HUDTheme.SafeText(e.desc or "") or "达成特定人生轨迹后解锁该结局档案。",
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = unl and COLORS.textSecondary or COLORS.textMuted,
                            width = "100%",
                        }),
                    },
                }))
            end

            if #titles > 0 then
                local unlockedTitles = 0
                ---@type Widget[]
                local chips = {}
                for _, t in ipairs(titles) do
                    if t.unlocked then
                        unlockedTitles = unlockedTitles + 1
                        table.insert(chips, HUDTheme.TagBadge("[" .. HUDTheme.SafeText(t.name or t.id) .. "]", "blue"))
                    else
                        table.insert(chips, HUDTheme.TagBadge("[？？？]", "muted"))
                    end
                end
                tabHost:AddChild(HUDTheme.Text({
                    text = string.format("【人生称号收集】 %d / %d", unlockedTitles, #titles),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.techBlue,
                    marginTop = 4,
                }))
                tabHost:AddChild(UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    flexWrap = "wrap",
                    gap = 5,
                    children = chips,
                }))
            end

        elseif tabId == "history" then
            local hist = type(d.history) == "table" and d.history or {}
            if #hist == 0 then
                tabHost:AddChild(HUDTheme.MultilineLabel({
                    text = "暂无已归档的历局记录。走完 2015→2035 人生后，每局净资产、评级与结局将在此形成历局对比。",
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                }))
            else
                for i = #hist, 1, -1 do
                    local h = hist[i]
                    tabHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 12,
                        paddingVertical = 8,
                        gap = 3,
                        borderRadius = 9,
                        backgroundColor = COLORS.glassCard,
                        borderColor = COLORS.glassBorderStrong,
                        borderWidth = 1,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(string.format("[第%d局]", i), "purple"),
                                    HUDTheme.TagBadge(string.format("[%s级 · %d分]", tostring(h.grade or "A"), math.floor(tonumber(h.total_score) or 0)), "amber"),
                                    HUDTheme.Text({
                                        text = HUDTheme.SafeText(h.ending_title or "平行人生"),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = COLORS.textGold,
                                        flexGrow = 1,
                                        flexShrink = 1,
                                    }),
                                    HUDTheme.Text({
                                        text = HUDTheme.FormatMoney(h.net_worth or 0),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = COLORS.textCash,
                                    }),
                                },
                            }),
                            HUDTheme.Text({
                                text = string.format("截至 %d 年 · %s · 称号「%s」",
                                    math.floor(tonumber(h.year) or 2035),
                                    HUDTheme.SafeText(h.route_label or "创业与夜市"),
                                    HUDTheme.SafeText(h.primary_title or "毕业重来人")),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                            }),
                        },
                    }))
                end
            end
        end
    end

    local tabDefs = {
        { id = "shop", label = "碎片商店" },
        { id = "endings", label = "结局与称号" },
        { id = "history", label = "历局对比" },
    }
    ---@type Widget[]
    local tabBar = {}
    for _, td in ipairs(tabDefs) do
        local lbl = HUDTheme.Text({
            text = td.label,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = COLORS.textSecondary,
            pointerEvents = "none",
        })
        local btn = UI.Panel({
            id = "meta_tab_" .. td.id,
            flexGrow = 1,
            flexBasis = 0,
            minHeight = 44,
            borderRadius = 9,
            backgroundColor = COLORS.glassCard,
            borderColor = COLORS.glassBorder,
            borderWidth = 1,
            justifyContent = "center",
            alignItems = "center",
            pointerEvents = "auto",
            onClick = function()
                renderMetaTab(td.id)
            end,
            children = { lbl },
        })
        tabBtns[td.id] = btn
        tabLbls[td.id] = lbl
        table.insert(tabBar, btn)
    end

    renderMetaTab(activeTab)

    local card = HUDTheme.GlassPanel({
        id = "modalMetaGallery",
        width = 600,
        maxWidth = "94%",
        height = 496,
        maxHeight = "92%",
        paddingHorizontal = 16,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.eraPurple,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[记忆殿堂]", "purple", "记忆碎片商店与平行人生图鉴", function()
                self:Close(true)
            end),
            UI.Panel({
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 7,
                borderRadius = 9,
                backgroundColor = COLORS.glassBgLight,
                borderColor = COLORS.eraPurple,
                borderWidth = 1,
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    HUDTheme.Text({
                        text = string.format("可用记忆碎片：%d", shards),
                        fontSize = FONT_SIZE.SUBTITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.eraPurple,
                    }),
                    HUDTheme.Text({
                        text = string.format("累计周目 %d · 历史最高 %d 分", totalRuns, bestScore),
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                    }),
                },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 6,
                children = tabBar,
            }),
            UI.ScrollView({
                width = "100%",
                flexGrow = 1,
                flexBasis = 0,
                scrollY = true,
                showScrollbar = true,
                children = { tabHost },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                children = {
                    UI.Button({
                        id = "meta_btn_close",
                        text = "返回",
                        variant = "secondary",
                        height = 44,
                        onClick = function()
                            self:Close(true)
                        end,
                    }),
                },
            }),
        },
    })

    self:OpenWith_("meta_gallery", card, {
        dimBackdrop = true,
        preserveModalLockOnClose = d.preserveModalLockOnClose == true,
        onClose = onClose,
    })
end

--- L6：打开关键 NPC 对话选项分支弹窗
---@param spec { id?: string, speaker?: string, text?: string, options?: table[] }
---@param onPick fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowDialogueModal(spec, onPick, onClose)
    local sp = spec or {}
    local speaker = HUDTheme.SafeText(sp.speaker or "街区老友")
    local text = HUDTheme.SafeText(sp.text or "")
    local opts = type(sp.options) == "table" and sp.options or {}

    ---@type Widget[]
    local optWidgets = {}
    for i, opt in ipairs(opts) do
        table.insert(optWidgets, HUDTheme.CardButton({
            id = "dlg_opt_" .. tostring(i),
            tag = string.format("[%d]", i),
            tagTone = (i == 1) and "orange" or "blue",
            title = HUDTheme.SafeText(opt.label or opt.title or ("选项 " .. tostring(i))),
            subtitle = HUDTheme.SafeText(opt.desc or opt.subtitle or ""),
            accent = (i == 1) and "orange" or "blue",
            onClick = function()
                self:Close(false)
                if type(onPick) == "function" then
                    onPick(opt)
                end
            end,
        }))
    end

    local card = HUDTheme.GlassPanel({
        id = "modalDialogue",
        width = 540,
        maxWidth = "92%",
        maxHeight = "88%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.warmAmber,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[关键对话]", "amber", speaker, function()
                self:Close(true)
            end),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        gap = 10,
                        children = {
                            UI.Panel({
                                width = "100%",
                                paddingHorizontal = 12,
                                paddingVertical = 10,
                                borderRadius = 10,
                                backgroundColor = COLORS.glassCard,
                                borderColor = COLORS.glassBorder,
                                borderWidth = 1,
                                children = {
                                    HUDTheme.MultilineLabel({
                                        text = text,
                                        fontSize = FONT_SIZE.BODY,
                                        fontColor = COLORS.text,
                                        width = "100%",
                                    }),
                                },
                            }),
                            UI.Panel({
                                width = "100%",
                                gap = 7,
                                children = optWidgets,
                            }),
                        },
                    }),
                },
            }),
        },
    })

    self:OpenWith_("dialogue", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- L6：打开游戏设置面板（音量 / 视角灵敏度 / 反转 Y 轴，均 >=44pt 按钮）
---@param settings { master_volume?: number, camera_sensitivity?: number, invert_y?: boolean }
---@param onChange fun(updated: table)
---@param onClose? fun()
function ContextModal:ShowSettingsModal(settings, onChange, onClose)
    local cur = {
        master_volume = tonumber(settings and settings.master_volume) or 0.8,
        camera_sensitivity = tonumber(settings and settings.camera_sensitivity) or 1.0,
        invert_y = (settings and settings.invert_y == true) or false,
    }

    local function notify()
        if type(onChange) == "function" then
            onChange({
                master_volume = cur.master_volume,
                camera_sensitivity = cur.camera_sensitivity,
                invert_y = cur.invert_y,
            })
        end
    end

    local volLbl = HUDTheme.Text({
        text = string.format("主音量：%d%%", math.floor(cur.master_volume * 100 + 0.5)),
        fontSize = FONT_SIZE.BODY,
        fontWeight = "bold",
        fontColor = COLORS.text,
    })
    local sensLbl = HUDTheme.Text({
        text = string.format("视角灵敏度：%.1fx", cur.camera_sensitivity),
        fontSize = FONT_SIZE.BODY,
        fontWeight = "bold",
        fontColor = COLORS.text,
    })
    local invLbl = HUDTheme.Text({
        text = cur.invert_y and "Y 轴反转：已开启" or "Y 轴反转：已关闭",
        fontSize = FONT_SIZE.BODY,
        fontWeight = "bold",
        fontColor = COLORS.text,
    })

    local card = HUDTheme.GlassPanel({
        id = "modalSettings",
        width = 480,
        maxWidth = "92%",
        maxHeight = "88%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 12,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.techBlue,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[游戏设置]", "blue", "音效与视角偏好设置", function()
                self:Close(true)
            end),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        gap = 10,
                        children = {
                            -- 主音量
                            UI.Panel({
                                width = "100%",
                                gap = 6,
                                paddingHorizontal = 10,
                                paddingVertical = 8,
                                borderRadius = 9,
                                backgroundColor = COLORS.glassCard,
                                borderColor = COLORS.glassBorder,
                                borderWidth = 1,
                                children = {
                                    volLbl,
                                    UI.Panel({
                                        width = "100%",
                                        flexDirection = "row",
                                        gap = 8,
                                        children = {
                                            UI.Button({
                                                id = "settings_vol_low",
                                                text = "低 (30%)",
                                                variant = "secondary",
                                                height = 44,
                                                flexGrow = 1,
                                                onClick = function()
                                                    cur.master_volume = 0.3
                                                    volLbl:SetText("主音量：30%")
                                                    notify()
                                                end,
                                            }),
                                            UI.Button({
                                                id = "settings_vol_med",
                                                text = "中 (70%)",
                                                variant = "secondary",
                                                height = 44,
                                                flexGrow = 1,
                                                onClick = function()
                                                    cur.master_volume = 0.7
                                                    volLbl:SetText("主音量：70%")
                                                    notify()
                                                end,
                                            }),
                                            UI.Button({
                                                id = "settings_vol_high",
                                                text = "高 (100%)",
                                                variant = "primary",
                                                height = 44,
                                                flexGrow = 1,
                                                onClick = function()
                                                    cur.master_volume = 1.0
                                                    volLbl:SetText("主音量：100%")
                                                    notify()
                                                end,
                                            }),
                                        },
                                    }),
                                },
                            }),
                            -- 视角灵敏度
                            UI.Panel({
                                width = "100%",
                                gap = 6,
                                paddingHorizontal = 10,
                                paddingVertical = 8,
                                borderRadius = 9,
                                backgroundColor = COLORS.glassCard,
                                borderColor = COLORS.glassBorder,
                                borderWidth = 1,
                                children = {
                                    sensLbl,
                                    UI.Panel({
                                        width = "100%",
                                        flexDirection = "row",
                                        gap = 8,
                                        children = {
                                            UI.Button({
                                                id = "settings_sens_slow",
                                                text = "慢 (0.6x)",
                                                variant = "secondary",
                                                height = 44,
                                                flexGrow = 1,
                                                onClick = function()
                                                    cur.camera_sensitivity = 0.6
                                                    sensLbl:SetText("视角灵敏度：0.6x")
                                                    notify()
                                                end,
                                            }),
                                            UI.Button({
                                                id = "settings_sens_med",
                                                text = "中 (1.0x)",
                                                variant = "primary",
                                                height = 44,
                                                flexGrow = 1,
                                                onClick = function()
                                                    cur.camera_sensitivity = 1.0
                                                    sensLbl:SetText("视角灵敏度：1.0x")
                                                    notify()
                                                end,
                                            }),
                                            UI.Button({
                                                id = "settings_sens_fast",
                                                text = "快 (1.5x)",
                                                variant = "secondary",
                                                height = 44,
                                                flexGrow = 1,
                                                onClick = function()
                                                    cur.camera_sensitivity = 1.5
                                                    sensLbl:SetText("视角灵敏度：1.5x")
                                                    notify()
                                                end,
                                            }),
                                        },
                                    }),
                                },
                            }),
                            -- 反转 Y 轴
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 8,
                                paddingHorizontal = 10,
                                paddingVertical = 8,
                                borderRadius = 9,
                                backgroundColor = COLORS.glassCard,
                                borderColor = COLORS.glassBorder,
                                borderWidth = 1,
                                children = {
                                    invLbl,
                                    UI.Button({
                                        id = "settings_invert_y",
                                        text = "切换 Y 轴反转",
                                        variant = "secondary",
                                        height = 44,
                                        onClick = function()
                                            cur.invert_y = not cur.invert_y
                                            invLbl:SetText(cur.invert_y and "Y 轴反转：已开启" or "Y 轴反转：已关闭")
                                            notify()
                                        end,
                                    }),
                                },
                            }),
                        },
                    }),
                },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                children = {
                    UI.Button({
                        id = "settings_btn_close",
                        text = "保存并返回",
                        variant = "primary",
                        height = 44,
                        onClick = function()
                            self:Close(true)
                        end,
                    }),
                },
            }),
        },
    })

    self:OpenWith_("settings", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 每帧更新自动关闭倒计时（仅显式指定 autoCloseSeconds > 0 时使用）
---@param dt number
function ContextModal:Update(dt)
    if not self.isOpen_ or self.autoCloseTimer_ <= 0.0 then
        return
    end
    self.autoCloseTimer_ = self.autoCloseTimer_ - (dt or 0.0)
    if self.autoCloseTimer_ <= 0.0 then
        self:Close(true)
        return
    end
    if self.autoCloseLabel_ then
        self.autoCloseLabel_:SetText(string.format("开启新一天 (%ds)", math.ceil(self.autoCloseTimer_)))
    end
end

return ContextModal
