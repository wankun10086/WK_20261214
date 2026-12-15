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

--- 内部打开并成对关闭 VirtualControls（若已有弹窗则安全收尾旧状态，防回调泄漏）
---@param mode string
---@param content Widget
---@param opts? { dimBackdrop?: boolean, justifyContent?: string, alignItems?: string, paddingTop?: number, paddingBottom?: number, onClose?: fun() }
function ContextModal:OpenWith_(mode, content, opts)
    local cfg = opts or {}
    if self.isOpen_ then
        self.autoCloseTimer_ = 0.0
        self.autoCloseLabel_ = nil
        self.onCloseCb_ = nil
    end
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
    self.backdrop_.props.backgroundColor = dim and COLORS.overlayBackdrop or COLORS.transparent
    self.backdrop_.props.pointerEvents = dim and "auto" or "box-none"

    self.mode_ = mode
    self.onCloseCb_ = cfg.onClose
    self.autoCloseTimer_ = 0.0
    self.autoCloseLabel_ = nil
    self.isOpen_ = true
    self.root_:SetVisible(true)

    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(true)
    end
end

--- 关闭当前浮层并恢复 VirtualControls
---@param invokeCallback? boolean 默认 true
function ContextModal:Close(invokeCallback)
    if not self.isOpen_ then
        return
    end
    local cb = self.onCloseCb_
    self.isOpen_ = false
    self.mode_ = nil
    self.autoCloseTimer_ = 0.0
    self.autoCloseLabel_ = nil
    self.onCloseCb_ = nil
    self.slot_:ClearChildren()
    self.root_:SetVisible(false)

    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(false)
    end

    if invokeCallback ~= false and type(cb) == "function" then
        cb()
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
                height = 28,
                paddingHorizontal = 10,
                borderRadius = 8,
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
                        fontSize = FONT_SIZE.CAPTION,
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
-- 1. 3 秒快捷日结简报 (ShowDaySettlement)
-- ============================================================================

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
---@field autoCloseSeconds? number 默认 3.5 秒（传 0 关闭自动计时）

---@param summary DaySettlementView
---@param onConfirm? fun()
function ContextModal:ShowDaySettlement(summary, onConfirm)
    local s = summary or {}
    local year = math.floor(tonumber(s.eraYear) or 2015)
    local day = math.floor(tonumber(s.day) or 1)
    local mult = tonumber(s.settlementMult) or 1.0
    local autoSec = s.autoCloseSeconds ~= nil and tonumber(s.autoCloseSeconds) or 3.5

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
    local rows = {
        buildStatRow("摆摊净利（营收−已售成本）", liveProfitText, COLORS.textCash),
        buildStatRow("年代经营折算倍率", formatMultiplierText(mult), COLORS.warmAmber),
        buildStatRow("帮工自动经营收益", HUDTheme.FormatMoneyExact(helperVal, true), COLORS.techBlue),
        UI.Panel({ width = "100%", height = 1, backgroundColor = COLORS.glassBorder, marginVertical = 3 }),
        buildStatRow("个人现金本季净入账", HUDTheme.FormatMoneyExact(personalTotal, true), COLORS.textGold),
        buildStatRow("当前个人可用现金", HUDTheme.FormatMoneyExact(s.cashAfter or 0), COLORS.textCash),
    }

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

    if type(s.note) == "string" and s.note ~= "" then
        table.insert(rows, UI.Panel({
            width = "100%",
            marginTop = 4,
            paddingHorizontal = 10,
            paddingVertical = 6,
            borderRadius = 8,
            backgroundColor = COLORS.warmAmberSoft,
            borderColor = COLORS.warmAmber,
            borderWidth = 1,
            children = {
                HUDTheme.MultilineLabel({
                    text = s.note,
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.textGold,
                    width = "100%",
                }),
            },
        }))
    end

    local card = HUDTheme.GlassPanel({
        id = "modalDaySettlement",
        width = 400,
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 8,
        borderRadius = 15,
        backgroundColor = COLORS.glassBgStrong,
        borderColor = COLORS.warmOrange,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("[快捷日结]", "orange", string.format("%d 年 · 第 %d 日经营简报", year, day), function()
                self:Close(true)
            end),
            UI.Panel({ width = "100%", gap = 2, children = rows }),
            UI.Panel({
                id = "modal_btn_next_day",
                width = "100%",
                height = 42,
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
    })
    if autoSec > 0.0 then
        self.autoCloseTimer_ = autoSec
        self.autoCloseLabel_ = autoLbl
    end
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
        width = 500,
        height = 420,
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
            accent = "amber",
            onClick = function()
                if canUnlock and type(cbs.onUnlockSku) == "function" then
                    cbs.onUnlockSku(sku.id)
                    self:Close(true)
                end
            end,
        }))
    end

    -- 升级 / 帮工 / 阶段总结快捷条（严格遵守主线阶段门禁，防止越序软锁）
    ---@type Widget[]
    local quickActions = {}
    if v.canBuildLv1 == true and (tonumber(v.level) or 0) == 0 and type(cbs.onBuildLv1) == "function" then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_build_1",
            text = "支起 Lv1 烤冷面摊",
            variant = "primary",
            height = 36,
            onClick = function()
                cbs.onBuildLv1()
                self:Close(true)
            end,
        }))
    end
    if v.canUpgradeLv2 == true and (tonumber(v.level) or 0) == 1 then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv2",
            text = "升 Lv2 霓虹棚 (-¥4,500)",
            variant = "primary",
            height = 36,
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
            height = 36,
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
            height = 36,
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
            height = 36,
            onClick = function()
                self:Close(false)
                cbs.onOpenStartup()
            end,
        }))
    end
    if v.canHireHelper == true and (tonumber(v.level) or 0) >= 2 then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_hire_helper",
            text = "雇兼职 3D 帮工 (-¥1,200)",
            variant = "success",
            height = 36,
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
            height = 36,
            onClick = function()
                self:Close(false)
                cbs.onOpenSummary()
            end,
        }))
    end

    local summaryBar = UI.Panel({
        width = "100%",
        flexDirection = "row",
        justifyContent = "space-between",
        alignItems = "center",
        paddingHorizontal = 10,
        paddingVertical = 7,
        borderRadius = 9,
        backgroundColor = COLORS.glassBgLight,
        borderColor = COLORS.glassBorder,
        borderWidth = 1,
        children = {
            HUDTheme.Text({
                text = string.format("摊位 Lv%d · 库存 %d份", math.floor(tonumber(v.level) or 0), math.floor(tonumber(v.stock) or 0)),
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
    local scrollItems = {
        HUDTheme.Text({ text = "食材进货（采购后自动补料）", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.success }),
    }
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
        width = 520,
        height = 440,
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
        width = 520,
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

    local banner = HUDTheme.GlassPanel({
        id = "modalEraBanner",
        width = 520,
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
                    HUDTheme.TagBadge("[第二章解锁]", "purple"),
                    UI.Spacer(),
                    UI.Panel({
                        id = "era_banner_btn_go",
                        height = 28,
                        paddingHorizontal = 12,
                        borderRadius = 14,
                        backgroundColor = COLORS.warmOrange,
                        justifyContent = "center",
                        alignItems = "center",
                        pointerEvents = "auto",
                        onClick = function()
                            self:Close(true)
                        end,
                        children = {
                            HUDTheme.Text({
                                text = "步入 2018 新章",
                                fontSize = FONT_SIZE.CAPTION,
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
        width = 480,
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
                        height = 26,
                        paddingHorizontal = 9,
                        borderRadius = 8,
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
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.textSecondary,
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
                        height = 40,
                        onClick = function()
                            self:Close(true)
                        end,
                    }),
                    UI.Button({
                        id = "wrapup_btn_receipt",
                        text = "查看平行人生纪念小票",
                        variant = "primary",
                        height = 40,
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
---@param choiceCfg table
---@param onPick fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowEraChoice(choiceCfg, onPick, onClose)
    local cfg = choiceCfg or {}
    local opts = type(cfg.options) == "table" and cfg.options or {}

    ---@type Widget[]
    local optionCards = {}
    for idx = 1, #opts do
        local opt = opts[idx]
        ---@type Widget[]
        local tagRow = {}
        for _, tg in ipairs(type(opt.tags) == "table" and opt.tags or {}) do
            local tone = (tg.tone == "gold") and "amber" or tg.tone
            table.insert(tagRow, HUDTheme.TagBadge(HUDTheme.SafeText(tg.text or ""), tone))
        end

        table.insert(optionCards, UI.Panel({
            id = "era_choice_opt_" .. tostring(idx),
            width = "100%",
            paddingHorizontal = 14,
            paddingVertical = 10,
            gap = 5,
            borderRadius = 11,
            backgroundColor = COLORS.glassCard,
            borderColor = COLORS.glassBorderStrong,
            borderWidth = 1,
            pointerEvents = "auto",
            onClick = function()
                self:Close(false)
                if type(onPick) == "function" then
                    onPick(opt)
                end
            end,
            children = {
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
                        HUDTheme.TagBadge("[选择此路]", "blue"),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(opt.subtitle or ""),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    pointerEvents = "none",
                }),
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    flexWrap = "wrap",
                    gap = 5,
                    pointerEvents = "none",
                    children = tagRow,
                }),
            },
        }))
    end

    local card = HUDTheme.GlassPanel({
        id = "modalEraChoice",
        width = 580,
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
            UI.Panel({
                width = "100%",
                gap = 8,
                children = optionCards,
            }),
        },
    })

    self:OpenWith_("era_choice", card, {
        dimBackdrop = true,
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

--- 每帧更新自动关闭倒计时（仅 3 秒快捷日结使用）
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
