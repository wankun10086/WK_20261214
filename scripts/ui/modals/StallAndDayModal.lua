-- ============================================================================
-- scripts/ui/modals/StallAndDayModal.lua
-- 《如果当年》经营日结单、任务手账、夜市配方补货、时代特刊报头、阶段收束、年报与设置
-- 核心视觉升级：
--   - BuildDaySettlement：升级为温暖纪实米纸「夜市经营日结单」（锯齿边 + 暖纸纤维）
--   - BuildEraBanner：升级为紧贴顶部的《南门时代报 · XXXX 号外》紧凑报头，绝不遮挡 3D 广告牌
--   - 全面去 "[...]" 方括号、统一温暖胶片暗房视觉，100% 保留所有既有自动化测试 Widget ID
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local RadarChart = require("ui.RadarChart")
local VectorIcons = require("ui.VectorIcons")
local PortraitCatalog = require("ui.PortraitCatalog")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class StallAndDayModal
local StallAndDayModal = {}

---@param tag string
---@param tagTone string
---@param title string
---@param onClose fun()
---@param paper? boolean
---@return Panel
local function buildHeader(tag, tagTone, title, onClose, paper)
    local isPaper = (paper == true)
    return UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        alignItems = "center",
        gap = 8,
        paddingBottom = 8,
        borderBottomWidth = 1,
        borderBottomColor = isPaper and COLORS.receiptLine or COLORS.glassBorder,
        children = {
            HUDTheme.TagBadge(tag, tagTone),
            HUDTheme.Text({
                text = title,
                fontSize = FONT_SIZE.TITLE,
                fontWeight = "bold",
                fontColor = isPaper and COLORS.receiptText or COLORS.textGold,
                flexGrow = 1,
                flexShrink = 1,
            }),
            HUDTheme.CloseButton("modal_btn_close", onClose, { paper = isPaper }),
        },
    })
end

---@param label string
---@param value string
---@param valueColor? RGBAColor
---@param paper? boolean
---@return Panel
local function buildStatRow(label, value, valueColor, paper)
    local isPaper = (paper == true)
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
                fontColor = isPaper and COLORS.receiptSub or COLORS.textSecondary,
            }),
            HUDTheme.Text({
                text = value,
                fontSize = FONT_SIZE.BODY,
                fontWeight = "bold",
                fontColor = valueColor or (isPaper and COLORS.receiptText or COLORS.text),
            }),
        },
    })
end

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

---@param mult number
---@return string
local function formatMultiplierText(mult)
    local tenths = math.floor((tonumber(mult) or 1.0) * 10.0 + 0.5)
    local whole = math.floor(tenths / 10)
    local frac = tenths % 10
    return string.format("%d", whole) .. "." .. string.format("%d倍", frac)
end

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

-- ============================================================================
-- 0. 通用二次确认弹窗 (BuildConfirmDialog)
-- ============================================================================

---@param opts table
---@param closeFn fun(invokeCb?: boolean)
---@param clearPreserveLockFn fun()
---@return Panel
function StallAndDayModal.BuildConfirmDialog(opts, closeFn, clearPreserveLockFn)
    local cfg = opts or {}
    local tagText = HUDTheme.CleanTagText(cfg.tag or "操作确认")
    local tagTone = cfg.tagTone or "red"
    local title = HUDTheme.SafeText(cfg.title or "请确认操作")
    local message = HUDTheme.SafeText(cfg.message or "此操作不可撤销，确定要继续吗？")
    local confirmText = HUDTheme.SafeText(cfg.confirmText or "确认执行")
    local cancelText = HUDTheme.SafeText(cfg.cancelText or "取消")
    local confirmVariant = cfg.confirmVariant or "danger"
    local borderCol = (confirmVariant == "danger") and COLORS.danger or COLORS.warmOrange

    return HUDTheme.GlassPanel({
        id = "modalConfirmDialog",
        width = 450,
        maxWidth = "92%",
        maxHeight = "85%",
        paddingHorizontal = 20,
        paddingVertical = 16,
        gap = 12,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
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
                        fontColor = COLORS.textGold,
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
                            closeFn(true)
                        end,
                    }),
                    UI.Button({
                        id = "confirm_btn_ok",
                        text = confirmText,
                        variant = confirmVariant,
                        height = 44,
                        onClick = function()
                            clearPreserveLockFn()
                            closeFn(false)
                            if type(cfg.onConfirm) == "function" then
                                cfg.onConfirm()
                            end
                        end,
                    }),
                },
            }),
        },
    })
end

-- ============================================================================
-- 1. 纪实米纸夜市日结单 (BuildDaySettlement)
-- ============================================================================

---@param summary table
---@param closeFn fun(invokeCb?: boolean)
---@return { widget: Panel, autoCloseSeconds: number, autoCloseLabel: Label|nil }
function StallAndDayModal.BuildDaySettlement(summary, closeFn)
    local s = summary or {}
    local year = math.floor(tonumber(s.eraYear) or 2015)
    local day = math.floor(tonumber(s.day) or 1)
    local mult = tonumber(s.settlementMult) or 1.0
    local autoSec = (s.autoCloseSeconds ~= nil and tonumber(s.autoCloseSeconds) > 0.0) and tonumber(s.autoCloseSeconds) or 0.0

    local autoLbl = HUDTheme.Text({
        text = autoSec > 0.0 and string.format("收好日结单 · 开启新一天 (%ds)", math.ceil(autoSec)) or "收好日结单 · 开启新一天",
        fontSize = FONT_SIZE.SUBTITLE,
        fontWeight = "bold",
        fontColor = { 255, 248, 240, 255 },
        pointerEvents = "none",
    })

    local liveProfitVal = tonumber(s.liveProfit) or 0.0
    local liveProfitText = HUDTheme.FormatMoneyExact(liveProfitVal, true)
    if type(s.onsiteRevenue) == "number" and type(s.onsiteCogs) == "number" and (s.onsiteRevenue > 0.0 or s.onsiteCogs > 0.0) then
        liveProfitText = string.format("%s（营%s - 本%s）",
            HUDTheme.FormatMoneyExact(liveProfitVal, true),
            HUDTheme.FormatMoneyExact(s.onsiteRevenue),
            HUDTheme.FormatMoneyExact(s.onsiteCogs))
    end
    local helperVal = (s.helperBonus ~= nil) and (tonumber(s.helperBonus) or 0.0) or (tonumber(s.autoIncome) or 0.0)
    local personalTotal = (s.personalCashDelta ~= nil) and (tonumber(s.personalCashDelta) or 0.0) or (tonumber(s.totalNetGain) or 0.0)

    ---@type Widget[]
    local rows = {}

    if type(s.note) == "string" and s.note ~= "" then
        local isCrit = isCriticalSettlementNote(s.note)
        table.insert(rows, UI.Panel({
            id = "day_settlement_note_banner",
            width = "100%",
            marginBottom = 6,
            paddingHorizontal = 11,
            paddingVertical = 8,
            borderRadius = 9,
            backgroundColor = isCrit and { 246, 222, 218, 255 } or { 244, 232, 200, 255 },
            borderColor = isCrit and COLORS.stampRed or COLORS.inkGold,
            borderWidth = 2,
            gap = 4,
            children = {
                HUDTheme.TagBadge(isCrit and "重要警报" or "重要动态", isCrit and "paper_red" or "paper_amber"),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(s.note),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = isCrit and COLORS.stampRed or COLORS.receiptText,
                    width = "100%",
                }),
            },
        }))
    end

    table.insert(rows, buildStatRow("摆摊净利（营收 - 已售成本）", liveProfitText, liveProfitVal >= 0 and COLORS.inkGreen or COLORS.stampRed, true))
    table.insert(rows, buildStatRow("年代经营折算倍率", formatMultiplierText(mult), COLORS.inkGold, true))
    table.insert(rows, buildStatRow("帮工自动经营收益", HUDTheme.FormatMoneyExact(helperVal, true), COLORS.inkBlue, true))
    table.insert(rows, RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }))
    table.insert(rows, buildStatRow("个人现金本日净入账", HUDTheme.FormatMoneyExact(personalTotal, true), personalTotal >= 0 and COLORS.inkGreen or COLORS.stampRed, true))
    table.insert(rows, buildStatRow("当前个人可用现金", HUDTheme.FormatMoneyExact(s.cashAfter or 0), COLORS.receiptText, true))

    if s.officeRented == true or type(s.companyCashDelta) == "number" then
        local compDelta = tonumber(s.companyCashDelta) or 0.0
        table.insert(rows, RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }))
        table.insert(rows, buildStatRow(
            "孵化楼公司账户净流",
            HUDTheme.FormatMoneyExact(compDelta, true),
            compDelta >= 0.0 and COLORS.inkBlue or COLORS.stampRed,
            true
        ))
        if type(s.companyCashAfter) == "number" then
            table.insert(rows, buildStatRow(
                "当前公司账面资金",
                HUDTheme.FormatMoneyExact(s.companyCashAfter),
                COLORS.receiptSub,
                true
            ))
        end
    end

    local card = HUDTheme.PaperPanel({
        id = "modalDaySettlement",
        width = 456,
        maxWidth = "92%",
        maxHeight = "90%",
        overflow = "hidden",
        paddingHorizontal = 20,
        paddingVertical = 15,
        gap = 8,
        borderRadius = 12,
        borderColor = COLORS.receiptLine,
        borderWidth = 2,
        pointerEvents = "auto",
        children = {
            PortraitCatalog.CreatePaperGrainOverlay(0.16),
            buildHeader("经营日结单", "paper_red", string.format("%d 年 · 第 %d 日收支账单", year, day), function()
                closeFn(true)
            end, true),
            RadarChart.CreateReceiptDivider({ style = "sawtooth", color = COLORS.receiptLine }),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({ width = "100%", gap = 3, children = rows }),
                },
            }),
            RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }),
            UI.Panel({
                id = "modal_btn_next_day",
                width = "100%",
                minHeight = 46,
                marginTop = 2,
                borderRadius = 10,
                backgroundGradient = HUDTheme.GRADIENTS.CRIMSON_SEAL,
                borderColor = { 236, 130, 122, 180 },
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "auto",
                onClick = function()
                    closeFn(true)
                end,
                children = { autoLbl },
            }),
        },
    })

    return {
        widget = card,
        autoCloseSeconds = autoSec,
        autoCloseLabel = autoSec > 0.0 and autoLbl or nil,
    }
end

-- ============================================================================
-- 2. 任务清单 (BuildQuestLog)
-- ============================================================================

---@param items table[]
---@param onSelectTrack? fun(questId: string)
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StallAndDayModal.BuildQuestLog(items, onSelectTrack, closeFn)
    ---@type Widget[]
    local listChildren = {}
    local list = type(items) == "table" and items or {}

    for i, q in ipairs(list) do
        local typeTag = "主线"
        local tone = "amber"
        if q.type == "dynamic" then
            typeTag = "限时"
            tone = "red"
        elseif q.type == "side" then
            typeTag = "支线"
            tone = "blue"
        elseif q.type == "upgrade" then
            typeTag = "建造"
            tone = "orange"
        elseif q.type == "regret" then
            typeTag = "心愿"
            tone = "purple"
        end

        local statusBadge = HUDTheme.CleanTagText(q.progressText or "")
        if q.state == "COMPLETED" then
            statusBadge = "已完成"
            tone = "green"
        elseif q.tracked then
            statusBadge = "追踪中 · " .. statusBadge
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
                closeFn(true)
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

    return HUDTheme.GlassPanel({
        id = "modalQuestLog",
        width = 560,
        maxWidth = "94%",
        height = 468,
        maxHeight = "90%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = COLORS.glassBorderStrong,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("任务日志", "amber", "人生任务清单 · 点击切换 3D 导航", function()
                closeFn(true)
            end),
            UI.ScrollView({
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
                        gap = 7,
                        children = listChildren,
                    }),
                },
            }),
        },
    })
end

-- ============================================================================
-- 3. 摊位配方 / 进货面板 (BuildStallMenu & BuildSupplyPicker)
-- ============================================================================

---@param view table
---@param callbacks table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StallAndDayModal.BuildStallMenu(view, callbacks, closeFn)
    local v = view or {}
    local cbs = callbacks or {}

    ---@type Widget[]
    local packCards = {}
    if v.canRescueSupply == true and type(cbs.onClaimRescue) == "function" then
        table.insert(packCards, HUDTheme.CardButton({
            id = "stall_pack_rescue",
            tag = "老周救济",
            tagTone = "amber",
            title = "老周赊账救济包（10 份 · ¥0）",
            subtitle = "现金不足时免费赊 10 份应急，卖完再还老周",
            badgeRight = "¥0 免费领",
            selected = true,
            disabled = false,
            accent = "green",
            onClick = function()
                cbs.onClaimRescue()
                closeFn(true)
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
            tag = (not affordable) and "余额不足" or (pk.recommended and "推荐" or "补货"),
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
                closeFn(true)
            end,
        }))
    end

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
            tag = unlocked and "已上架" or "待解锁",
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
                    closeFn(true)
                end
            end,
        }))
    end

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
                closeFn(true)
            end,
        }))
    end
    if v.canUpgradeLv2 == true and (tonumber(v.level) or 0) == 1 then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv2",
            text = string.format("升 Lv2 霓虹棚 (-%s)", tostring(v.lv2CostText or "¥4,500")),
            variant = "primary",
            height = 44,
            onClick = function()
                if type(cbs.onUpgradeLv2) == "function" then cbs.onUpgradeLv2() end
                closeFn(true)
            end,
        }))
    end
    if v.canUpgradeLv3 == true and (tonumber(v.level) or 0) == 2 then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv3",
            text = string.format("升 Lv3 网红大排档 (-%s)", tostring(v.lv3CostText or "¥1.8万")),
            variant = "primary",
            height = 44,
            onClick = function()
                if type(cbs.onUpgradeLv3) == "function" then cbs.onUpgradeLv3() end
                closeFn(true)
            end,
        }))
    end
    if v.canUpgradeLv4 == true and (tonumber(v.level) or 0) == 3 then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_up_lv4",
            text = string.format("升 Lv4 实体小店 (-%s)", tostring(v.lv4CostText or "¥8万")),
            variant = "primary",
            height = 44,
            onClick = function()
                if type(cbs.onUpgradeLv4) == "function" then cbs.onUpgradeLv4() end
                closeFn(true)
            end,
        }))
    end
    if (v.hasStartupOffice == true or v.bankruptSealed == true) and type(cbs.onOpenStartup) == "function" then
        table.insert(quickActions, UI.Button({
            id = "stall_btn_open_startup",
            text = (v.bankruptSealed == true) and "查封 · 还债翻身" or "创业驾驶舱 · 融资",
            variant = (v.bankruptSealed == true) and "danger" or "secondary",
            height = 44,
            onClick = function()
                closeFn(false)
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
                if type(cbs.onHireHelper) == "function" then cbs.onHireHelper() end
                closeFn(true)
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
                closeFn(false)
                cbs.onOpenSummary()
            end,
        }))
    end

    local summaryLeft = (maxHelpers > 0)
        and string.format("摊位 Lv%d · 库存 %d份 · 帮工 %d/%d", math.floor(tonumber(v.level) or 0), math.floor(tonumber(v.stock) or 0), helperCount, maxHelpers)
        or string.format("摊位 Lv%d · 库存 %d份", math.floor(tonumber(v.level) or 0), math.floor(tonumber(v.stock) or 0))
    local summaryBar = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        flexWrap = "wrap",
        justifyContent = "space-between",
        alignItems = "center",
        gap = 6,
        paddingHorizontal = 12,
        paddingVertical = 8,
        borderRadius = 10,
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
            paddingHorizontal = 11,
            paddingVertical = 7,
            borderRadius = 9,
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
        buildHeader("配方与经营", "orange", "烤冷面摊 · 进货与配方管理", function()
            closeFn(true)
        end),
        summaryBar,
        UI.ScrollView({
            width = "100%",
            flexGrow = 1,
            flexShrink = 1,
            flexBasis = 0,
            minHeight = 0,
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
            flexShrink = 0,
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 8,
            paddingTop = 4,
            borderTopWidth = 1,
            borderTopColor = COLORS.glassBorder,
            children = quickActions,
        }))
    end

    return HUDTheme.GlassPanel({
        id = "modalStallMenu",
        width = 580,
        maxWidth = "94%",
        height = 496,
        maxHeight = "92%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 9,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = COLORS.warmOrange,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = cardChildren,
    })
end

---@param packs table[]
---@param cash number
---@param weather string
---@param onPick fun(packId: string)
---@param closeFn fun(invokeCb?: boolean)
---@param opts? table
---@return Panel
function StallAndDayModal.BuildSupplyPicker(packs, cash, weather, onPick, closeFn, opts)
    local cfg = opts or {}
    ---@type Widget[]
    local btns = {}
    for i, pk in ipairs(packs or {}) do
        local cost = tonumber(pk.cost) or 60
        local qty = math.floor(tonumber(pk.qty) or 20)
        local ok = (tonumber(cash) or 0.0) >= cost
        local bgCol = { 28, 24, 21, 180 }
        local borderCol = { 130, 118, 106, 78 }
        local borderW = 1
        if ok then
            bgCol = pk.recommended and { 54, 36, 18, 236 } or COLORS.glassBgLight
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
            table.insert(btnChildren, HUDTheme.TagBadge("余额不足", "muted"))
        elseif pk.recommended then
            table.insert(btnChildren, HUDTheme.TagBadge("推荐", "orange"))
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
                    closeFn(false)
                    onPick(pk.id)
                end
            end,
            children = btnChildren,
        }))
    end

    ---@type Widget[]
    local barChildren = {
        buildHeader(
            weather == "rain" and "阵雨提醒" or "夜市补给",
            weather == "rain" and "amber" or "green",
            "选择今夜烤冷面备货档位（当前现金 " .. HUDTheme.FormatMoneyExact(cash) .. "）",
            function()
                closeFn(true)
            end
        ),
    }

    if cfg.canRescue == true then
        table.insert(barChildren, HUDTheme.CardButton({
            id = "supply_pick_rescue",
            tag = "老周救济",
            tagTone = "amber",
            title = "老周赊账救济包（10 份 · ¥0）",
            subtitle = "现金不够先从老周这赊 10 份冷面料，赚了钱再还！",
            badgeRight = "¥0 免费领",
            selected = true,
            disabled = false,
            accent = "green",
            onClick = function()
                closeFn(false)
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

    return HUDTheme.GlassPanel({
        id = "modalSupplyPicker",
        width = 560,
        maxWidth = "94%",
        maxHeight = "88%",
        paddingHorizontal = 18,
        paddingVertical = 12,
        gap = 8,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = cfg.canRescue == true and COLORS.warmAmber or COLORS.success,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = barChildren,
    })
end

-- ============================================================================
-- 4. 跨年时代号外报头横幅 (BuildEraBanner)
--    紧贴顶部紧凑呈现《南门时代报 · XXXX 号外》，彻底避免遮挡 3D 广告牌与彩车！
-- ============================================================================

---@param eraInfo table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StallAndDayModal.BuildEraBanner(eraInfo, closeFn)
    local info = eraInfo or {}
    local year = math.floor(tonumber(info.eraYear) or 2018)
    local pal = HUDTheme.GetEraPalette(year)
    local headline = HUDTheme.SafeText(info.headline or "2018 · 30秒上热门 · 彩车满街")
    local subtitle = HUDTheme.SafeText(info.subtitle or "2015 里程碑已刻入南门纪念碑 · 探店博主阿柒携补光灯登场！")

    local chapterTag = "第二章解锁"
    if year >= 2035 then
        chapterTag = "终章开启"
    elseif year >= 2030 then
        chapterTag = "第五章解锁"
    elseif year >= 2023 then
        chapterTag = "第四章解锁"
    elseif year >= 2020 then
        chapterTag = "第三章解锁"
    end

    return HUDTheme.PaperPanel({
        id = "modalEraBanner",
        width = 620,
        maxWidth = "94%",
        overflow = "hidden",
        paddingHorizontal = 18,
        paddingVertical = 10,
        gap = 5,
        borderRadius = 11,
        borderColor = COLORS.receiptLine,
        borderWidth = 2,
        pointerEvents = "auto",
        children = {
            PortraitCatalog.CreatePaperGrainOverlay(0.14),
            -- 报头双红细线
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingBottom = 4,
                borderBottomWidth = 1,
                borderBottomColor = COLORS.receiptLine,
                children = {
                    VectorIcons.Icon("news", { size = 14, color = COLORS.stampRed }),
                    HUDTheme.Text({
                        text = string.format("南门时代报 · %d 特刊号外", year),
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.stampRed,
                    }),
                    HUDTheme.TagBadge(chapterTag, "paper_amber"),
                    HUDTheme.TagBadge(pal.label, "paper_blue"),
                    UI.Spacer(),
                    UI.Panel({
                        id = "era_banner_btn_go",
                        minHeight = 44,
                        paddingHorizontal = 14,
                        borderRadius = 9,
                        backgroundGradient = HUDTheme.GRADIENTS.CRIMSON_SEAL,
                        justifyContent = "center",
                        alignItems = "center",
                        pointerEvents = "auto",
                        onClick = function()
                            closeFn(true)
                        end,
                        children = {
                            HUDTheme.Text({
                                text = string.format("步入 %d 新章", year),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = { 255, 248, 240, 255 },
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
                fontColor = COLORS.receiptText,
            }),
            HUDTheme.MultilineLabel({
                text = subtitle,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptSub,
                width = "100%",
                lineHeight = 1.32,
            }),
        },
    })
end

-- ============================================================================
-- 5. 第一章·2015→2018 阶段完成温暖收束卡 (BuildChapter1WrapUp)
-- ============================================================================

---@param info? table
---@param callbacks? table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StallAndDayModal.BuildChapter1WrapUp(info, callbacks, closeFn)
    local cfg = info or {}
    local cbs = callbacks or {}
    local year = math.floor(tonumber(cfg.eraYear) or 2018)
    local cash = tonumber(cfg.cash) or 0.0
    local rep = math.floor(tonumber(cfg.reputation) or 0)

    local headline = HUDTheme.SafeText(cfg.title or "第一章 · 2015 → 2018 阶段完成")
    local desc = HUDTheme.SafeText(cfg.subtitle
        or "从南门二手铁皮车到孵化楼首个原型，你已经亲手点亮了属于自己的 2018 短视频新街区！你可以立刻打印一张平行人生纪念小票，或继续留在这座街区自由经营、承接突发委托并实现当年心愿。")

    return HUDTheme.GlassPanel({
        id = "modalChapter1WrapUp",
        width = 540,
        maxWidth = "94%",
        maxHeight = "90%",
        paddingHorizontal = 20,
        paddingVertical = 16,
        gap = 10,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = COLORS.warmAmber,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 7,
                children = {
                    HUDTheme.TagBadge("第一章完成", "orange"),
                    HUDTheme.TagBadge("2015 → " .. tostring(year), "purple"),
                    UI.Spacer(),
                    HUDTheme.CloseButton("modal_btn_close", function()
                        closeFn(true)
                    end),
                },
            }),
            PortraitCatalog.CreateEraPostcard(year, {
                height = 72,
                borderRadius = 10,
                overlayChildren = {
                    HUDTheme.Text({
                        text = headline,
                        fontSize = FONT_SIZE.HEADLINE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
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
                            HUDTheme.MultilineLabel({
                                text = desc,
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontColor = COLORS.text,
                                width = "100%",
                                lineHeight = 1.44,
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
                marginTop = 2,
                children = {
                    UI.Button({
                        id = "wrapup_btn_explore",
                        text = "继续自由探索街区",
                        variant = "secondary",
                        height = 44,
                        onClick = function()
                            closeFn(true)
                        end,
                    }),
                    UI.Button({
                        id = "wrapup_btn_receipt",
                        text = "查看平行人生纪念小票",
                        variant = "primary",
                        height = 44,
                        onClick = function()
                            closeFn(false)
                            if type(cbs.onOpenReceipt) == "function" then
                                cbs.onOpenReceipt()
                            end
                        end,
                    }),
                },
            }),
        },
    })
end

-- ============================================================================
-- 6. 跨年年度经营报告 (BuildAnnualReport)
-- ============================================================================

---@param report table
---@param onChoose? fun(opt: table)
---@param closeFn fun(invokeCb?: boolean)
---@param onClose? fun()
---@return Panel
function StallAndDayModal.BuildAnnualReport(report, onChoose, closeFn, onClose)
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
        PortraitCatalog.CreateEraPostcard(toY, {
            minHeight = 98,
            borderRadius = 10,
            overlayChildren = {
                UI.Panel({
                    width = "100%",
                    gap = 3,
                    children = {
                        HUDTheme.TagBadge(string.format("%d → %d 时代纪要", fromY, toY), "amber"),
                        HUDTheme.MultilineLabel({
                            text = headline,
                            fontSize = FONT_SIZE.SUBTITLE,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                            width = "100%",
                        }),
                    },
                }),
            },
        }),
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            gap = 7,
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
    if sc ~= nil and #scOpts > 0 then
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
                tag = "年度抉择",
                tagTone = "blue",
                title = HUDTheme.SafeText(opt.title or opt.label or ("方案 " .. tostring(i))),
                subtitle = HUDTheme.SafeText(opt.desc or opt.subtitle or ""),
                badgeRight = HUDTheme.SafeText(opt.reward_text or "立即执行"),
                accent = "blue",
                onClick = function()
                    closeFn(false)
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

    return HUDTheme.GlassPanel({
        id = "modalAnnualReport",
        width = 580,
        maxWidth = "94%",
        maxHeight = "92%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = COLORS.warmAmber,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("年度报告", "amber", string.format("%d → %d 年度经营报告", fromY, toY), function()
                closeFn(true)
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
                            closeFn(true)
                        end,
                    }),
                },
            }),
        },
    })
end

-- ============================================================================
-- 7. 游戏设置面板 (BuildSettingsModal)
-- ============================================================================

---@param settings table
---@param onChange fun(updated: table)
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StallAndDayModal.BuildSettingsModal(settings, onChange, closeFn)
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

    return HUDTheme.GlassPanel({
        id = "modalSettings",
        width = 490,
        maxWidth = "92%",
        maxHeight = "88%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 12,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = COLORS.techBlue,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("游戏设置", "blue", "音效与视角偏好设置", function()
                closeFn(true)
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
                                gap = 7,
                                paddingHorizontal = 12,
                                paddingVertical = 9,
                                borderRadius = 10,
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
                            UI.Panel({
                                width = "100%",
                                gap = 7,
                                paddingHorizontal = 12,
                                paddingVertical = 9,
                                borderRadius = 10,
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
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 8,
                                paddingHorizontal = 12,
                                paddingVertical = 9,
                                borderRadius = 10,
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
                            closeFn(true)
                        end,
                    }),
                },
            }),
        },
    })
end

return StallAndDayModal
