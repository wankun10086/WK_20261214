-- ============================================================================
-- scripts/ui/modals/StartupFinanceModal.lua
-- 《如果当年》商业路演与创业治理弹窗（钛石板 Deck × 纪实米纸 Term Sheet 三联列）
--   1. BuildStartupDashboard：钛石板驾驶舱 + NanoVG 三色股权分布条 + 跑道红警斜纹带
--   2. BuildTermSheetModal：880×520 宽幅三联并排纪实米纸条款书（根治 3 卡纵向裁切，
--      含顾明川头像 + 朱砂连带担保警示章 + 签署按钮完整同屏可见）
--   3. BuildBankruptcyComebackModal：红白法院查封斜纹带 + 还债进度条 + 降维打击翻身卡
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local VectorIcons = require("ui.VectorIcons")
local PortraitCatalog = require("ui.PortraitCatalog")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class StartupFinanceModal
local StartupFinanceModal = {}

---@param tag string
---@param tagTone string
---@param title string
---@param closeId string
---@param onClose fun()
---@param leadingWidget? Widget
---@return Panel
local function buildHeader(tag, tagTone, title, closeId, onClose, leadingWidget)
    ---@type Widget[]
    local kids = {}
    if leadingWidget ~= nil then
        table.insert(kids, leadingWidget)
    end
    table.insert(kids, UI.Panel({
        flexGrow = 1,
        flexShrink = 1,
        alignItems = "flex-start",
        gap = 3,
        pointerEvents = "none",
        children = {
            HUDTheme.TagBadge(tag, tagTone),
            HUDTheme.Text({
                text = title,
                fontSize = FONT_SIZE.TITLE,
                fontWeight = "bold",
                fontColor = COLORS.textGold,
            }),
        },
    }))
    table.insert(kids, HUDTheme.CloseButton(closeId, onClose))
    return UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        alignItems = "center",
        gap = 10,
        paddingBottom = 8,
        borderBottomWidth = 1,
        borderBottomColor = COLORS.deckBorder,
        children = kids,
    })
end

---@param label string
---@param value string
---@param valueColor? RGBAColor
---@return Panel
local function metricTile(label, value, valueColor)
    return UI.Panel({
        flexGrow = 1,
        flexBasis = 0,
        paddingHorizontal = 10,
        paddingVertical = 7,
        borderRadius = 9,
        backgroundColor = COLORS.deckCard,
        borderColor = COLORS.deckBorder,
        borderWidth = 1,
        gap = 2,
        children = {
            HUDTheme.Text({ text = label, fontSize = FONT_SIZE.TINY, fontColor = COLORS.textMuted }),
            HUDTheme.Text({ text = value, fontSize = FONT_SIZE.BODY_SMALL, fontWeight = "bold", fontColor = valueColor or COLORS.text }),
        },
    })
end

--- 1. 创业公司驾驶舱（跑道红警/4槽位扩张/现金流派vs融资派/三色股权分布条/注资分红）
---@param view table
---@param callbacks table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StartupFinanceModal.BuildStartupDashboard(view, callbacks, closeFn)
    local cbs = callbacks or {}
    local v = view or {}

    local runwayLow = v.runway_alert == true
    local runwayStr = string.format("%.1f天", tonumber(v.runway_days) or 0.0)
    local eqPlayer = tonumber(v.equity_player) or 65.0
    local eqPartner = tonumber(v.equity_partner) or 35.0
    local eqInvestor = tonumber(v.equity_investor) or 0.0

    local metricsRow1 = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        gap = 7,
        children = {
            metricTile("公司专户资金", v.company_cash_text or "¥0", runwayLow and COLORS.danger or COLORS.textCash),
            metricTile("日均烧钱", HUDTheme.FormatMoneyExact(v.daily_burn or 0), COLORS.warmOrange),
            metricTile(runwayLow and "跑道红警" or "现金跑道", runwayStr, runwayLow and COLORS.danger or COLORS.success),
        },
    })

    local healthColor = (v.unit_health == "green") and COLORS.success
        or ((v.unit_health == "red") and COLORS.danger or COLORS.warning)
    local metricsRow2 = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        gap = 7,
        children = {
            metricTile("公司估值", v.valuation_text or "¥0", COLORS.textGold),
            metricTile(
                string.format("PMF %d%%", math.floor(tonumber(v.pmf) or 0)),
                string.format("LTV/CAC %.2fx", tonumber(v.ltv_cac_ratio) or 1.5),
                healthColor
            ),
            metricTile("个人可用现金", tostring(v.personal_cash_text or "¥0"), COLORS.techBlue),
        },
    })

    -- NanoVG 三色股权分布条
    local equityStrip = UI.Panel({
        width = "100%",
        flexShrink = 0,
        paddingHorizontal = 10,
        paddingVertical = 7,
        gap = 5,
        borderRadius = 9,
        backgroundColor = COLORS.deckCard,
        borderColor = COLORS.deckBorder,
        borderWidth = 1,
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    HUDTheme.Text({ text = "股权结构分布", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.textSecondary }),
                    HUDTheme.Text({
                        text = string.format("我方 %.0f%% · 周子杰 %.0f%% · 资方 %.0f%%", eqPlayer, eqPartner, eqInvestor),
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                    }),
                },
            }),
            VectorIcons.EquityBar({
                height = 10,
                player = eqPlayer,
                partner = eqPartner,
                investor = eqInvestor,
            }),
        },
    })

    -- 模式切换行
    local vcRound = v.vc_round
    local hasVcRound = (v.vc_locked == true) or (v.can_switch_to_bootstrap == false) or (type(vcRound) == "string" and vcRound ~= "" and vcRound ~= "none")
    local opcTag = (v.pivoted_to_opc == true) and " · OPC 一人公司运转中" or ""
    local modeSubChildren = {
        HUDTheme.Text({
            text = string.format("当前路线：%s%s", HUDTheme.CleanTagText(v.mode_label or "现金流派"), opcTag),
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = (v.pivoted_to_opc == true) and COLORS.techBlue or COLORS.text,
        }),
    }
    if hasVcRound then
        table.insert(modeSubChildren, HUDTheme.Text({
            id = "su_vc_lock_hint",
            text = "融资后已锁定股权扩张模式",
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = COLORS.warning,
        }))
    end
    local modeRow = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        flexWrap = "wrap",
        alignItems = "center",
        gap = 6,
        paddingHorizontal = 10,
        paddingVertical = 7,
        borderRadius = 9,
        backgroundColor = COLORS.deckCard,
        borderColor = (v.pivoted_to_opc == true) and COLORS.techBlue or COLORS.deckBorder,
        borderWidth = 1,
        children = {
            UI.Panel({
                flexGrow = 1,
                flexShrink = 1,
                gap = 2,
                children = modeSubChildren,
            }),
            UI.Button({
                id = "su_btn_mode_bootstrap",
                text = hasVcRound and "现金流派(已锁)" or "现金流派",
                variant = (v.mode == "bootstrap" and not hasVcRound) and "success" or "secondary",
                disabled = hasVcRound,
                height = 44,
                onClick = function()
                    if hasVcRound then
                        return
                    end
                    closeFn(false)
                    if type(cbs.onSwitchMode) == "function" then
                        cbs.onSwitchMode("bootstrap")
                    end
                end,
            }),
            UI.Button({
                id = "su_btn_mode_vc",
                text = "融资扩张派",
                variant = (v.mode == "vc") and "primary" or "secondary",
                height = 44,
                onClick = function()
                    closeFn(false)
                    if type(cbs.onSwitchMode) == "function" then
                        cbs.onSwitchMode("vc")
                    end
                end,
            }),
        },
    })

    ---@type Widget[]
    local scrollList = {}
    if v.can_pivot_opc == true and (not v.pivoted_to_opc) then
        table.insert(scrollList, UI.Panel({
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            paddingHorizontal = 11,
            paddingVertical = 8,
            borderRadius = 10,
            backgroundColor = COLORS.techBlueSoft,
            borderColor = COLORS.techBlue,
            borderWidth = 1,
            children = {
                UI.Panel({
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 2,
                    children = {
                        HUDTheme.Text({
                            text = "2023 AI 风口 · 灵犀 AI 一人公司 (OPC)",
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.techBlue,
                        }),
                        HUDTheme.MultilineLabel({
                            text = "算力平权时代到来！一键点亮槽 4 全息终端，大幅削减固定人力开支。",
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = COLORS.textSecondary,
                            width = "100%",
                        }),
                    },
                }),
                UI.Button({
                    id = "su_btn_pivot_opc",
                    text = "一键转型 OPC",
                    variant = "primary",
                    height = 44,
                    onClick = function()
                        if type(cbs.onPivotToOPC) == "function" then
                            cbs.onPivotToOPC()
                        end
                        closeFn(true)
                    end,
                }),
            },
        }))
    end

    if runwayLow then
        table.insert(scrollList, UI.Panel({
            width = "100%",
            overflow = "hidden",
            borderRadius = 9,
            backgroundColor = COLORS.dangerSoft,
            borderColor = COLORS.danger,
            borderWidth = 1,
            children = {
                VectorIcons.HazardRibbon({ height = 7 }),
                UI.Panel({
                    width = "100%",
                    paddingHorizontal = 10,
                    paddingVertical = 7,
                    children = {
                        HUDTheme.MultilineLabel({
                            text = "现金跑道红警：公司余额仅够支撑 2 天以内！请立即个人注资或找顾明川签署融资 Term Sheet，否则日结耗尽将触发查封清盘。",
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = COLORS.danger,
                            width = "100%",
                        }),
                    },
                }),
            },
        }))
    end

    local kpiText = nil
    local kpiBreached = false
    if type(v.vc_kpi_summary) == "string" and v.vc_kpi_summary ~= "" then
        kpiText = v.vc_kpi_summary
        kpiBreached = (string.find(kpiText, "违约", 1, true) ~= nil) or (string.find(kpiText, "未达标", 1, true) ~= nil)
    elseif type(v.vc_kpi_summary) == "table" then
        local ks = v.vc_kpi_summary
        kpiBreached = (ks.breached == true) or (ks.failed == true)
        if type(ks.text) == "string" and ks.text ~= "" then
            kpiText = ks.text
        elseif type(ks.target_pmf) == "number" and ks.target_pmf > 0 then
            local dl = ks.deadline_year and string.format(" · 截止 %d 年", math.floor(tonumber(ks.deadline_year) or 2020)) or ""
            local curPmf = math.floor(tonumber(v.pmf) or 0)
            kpiText = string.format("融资对赌 KPI：PMF %d%% / 目标 %d%%%s", curPmf, math.floor(ks.target_pmf), dl)
        end
    end
    if kpiText ~= nil and kpiText ~= "" then
        table.insert(scrollList, UI.Panel({
            id = "su_vc_kpi_card",
            width = "100%",
            paddingHorizontal = 10,
            paddingVertical = 7,
            borderRadius = 9,
            backgroundColor = kpiBreached and COLORS.dangerSoft or COLORS.warmAmberSoft,
            borderColor = kpiBreached and COLORS.danger or COLORS.warmAmber,
            borderWidth = 1,
            children = {
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(kpiText),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = kpiBreached and COLORS.danger or COLORS.textGold,
                    width = "100%",
                }),
            },
        }))
    end

    -- 孵化楼 101 四槽建设列表
    local slots = v.slots_status or {}
    for idx = 1, 4 do
        local st = slots[idx]
        if st ~= nil then
            local statusText = st.built and "已建成 · 运转中" or HUDTheme.SafeText(st.reason)
            table.insert(scrollList, UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingHorizontal = 10,
                paddingVertical = 7,
                borderRadius = 9,
                backgroundColor = COLORS.deckCard,
                borderColor = st.built and COLORS.success or COLORS.deckBorder,
                borderWidth = 1,
                borderLeftWidth = 3,
                borderLeftColor = st.built and COLORS.success or COLORS.techBlue,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        gap = 2,
                        children = {
                            HUDTheme.Text({
                                text = string.format("槽位 %d · %s", idx, HUDTheme.SafeText(st.name)),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                            }),
                            HUDTheme.MultilineLabel({
                                text = statusText,
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = st.built and COLORS.success or COLORS.textMuted,
                                width = "100%",
                            }),
                        },
                    }),
                    UI.Button({
                        id = "su_btn_build_slot_" .. tostring(idx),
                        text = st.built and "已建成" or ("建造 " .. tostring(st.cost_text)),
                        variant = st.built and "secondary" or (st.can_build and "primary" or "secondary"),
                        disabled = (st.built == true) or (not st.can_build),
                        height = 44,
                        onClick = function()
                            if (not st.built) and st.can_build and type(cbs.onBuildSlot) == "function" then
                                cbs.onBuildSlot(idx)
                                closeFn(true)
                            end
                        end,
                    }),
                },
            }))
        end
    end

    -- 核心团队与招聘区块
    local empPanel = type(v.employee_panel) == "table" and v.employee_panel or nil
    if empPanel ~= nil then
        local hiredList = type(empPanel.hired) == "table" and empPanel.hired or {}
        local candList = type(empPanel.candidates) == "table" and empPanel.candidates or {}
        local maxSlots = math.floor(tonumber(empPanel.max_slots) or 3)
        local dailyPayroll = tonumber(empPanel.daily_payroll) or 0.0

        table.insert(scrollList, UI.Panel({
            id = "su_emp_header",
            width = "100%",
            marginTop = 4,
            paddingHorizontal = 10,
            paddingVertical = 6,
            borderRadius = 8,
            backgroundColor = COLORS.deckCard,
            borderColor = COLORS.techBlue,
            borderWidth = 1,
            flexDirection = "row",
            justifyContent = "space-between",
            alignItems = "center",
            children = {
                HUDTheme.Text({
                    text = string.format("核心团队与招聘 · %d / %d 人", #hiredList, maxSlots),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.techBlue,
                }),
                HUDTheme.Text({
                    text = "日薪总支出 " .. HUDTheme.FormatMoneyExact(dailyPayroll),
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.warmOrange,
                }),
            },
        }))

        for _, emp in ipairs(hiredList) do
            table.insert(scrollList, UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingHorizontal = 10,
                paddingVertical = 7,
                borderRadius = 9,
                backgroundColor = COLORS.deckCard,
                borderColor = COLORS.success,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        gap = 2,
                        children = {
                            HUDTheme.Text({
                                text = string.format("%s · %s", HUDTheme.SafeText(emp.name or emp.id), HUDTheme.SafeText(emp.role or "核心成员")),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                            }),
                            HUDTheme.Text({
                                text = string.format("技能 %d · 忠诚 %d%% · 日薪 %s",
                                    math.floor(tonumber(emp.skill) or 1),
                                    math.floor(tonumber(emp.loyalty) or 80),
                                    HUDTheme.FormatMoneyExact(emp.daily_salary or 0)),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                            }),
                        },
                    }),
                    UI.Button({
                        id = "su_btn_fire_" .. tostring(emp.id),
                        text = "裁员",
                        variant = "danger",
                        height = 44,
                        onClick = function()
                            closeFn(false)
                            if type(cbs.onFireEmployee) == "function" then
                                cbs.onFireEmployee(emp.id)
                            end
                        end,
                    }),
                },
            }))
        end

        local canHireMore = (#hiredList < maxSlots)
        for _, cand in ipairs(candList) do
            local hireCost = tonumber(cand.hire_cost) or 0.0
            local canHireThis
            if cand.can_hire ~= nil then
                canHireThis = (cand.can_hire == true)
            else
                local totalFunds = (tonumber(v.company_cash) or 0.0) + (tonumber(v.personal_cash) or 0.0)
                canHireThis = canHireMore and (totalFunds >= hireCost)
            end
            table.insert(scrollList, UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingHorizontal = 10,
                paddingVertical = 7,
                borderRadius = 9,
                backgroundColor = COLORS.deckCard,
                borderColor = COLORS.deckBorder,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        gap = 2,
                        children = {
                            HUDTheme.Text({
                                text = string.format("%s · %s（技能 %d）", HUDTheme.SafeText(cand.name or cand.id), HUDTheme.SafeText(cand.role or "候选人"), math.floor(tonumber(cand.skill) or 1)),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                            HUDTheme.MultilineLabel({
                                text = string.format("%s · 日薪 %s", HUDTheme.SafeText(cand.desc or "加速产品研发与营收"), HUDTheme.FormatMoneyExact(cand.daily_salary or 0)),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                                width = "100%",
                            }),
                        },
                    }),
                    UI.Button({
                        id = "su_btn_hire_" .. tostring(cand.id),
                        text = "招募 " .. HUDTheme.FormatMoneyExact(hireCost),
                        variant = canHireThis and "primary" or "secondary",
                        disabled = not canHireThis,
                        height = 44,
                        onClick = function()
                            if canHireThis then
                                closeFn(false)
                                if type(cbs.onHireEmployee) == "function" then
                                    cbs.onHireEmployee(cand.id)
                                end
                            end
                        end,
                    }),
                },
            }))
        end
    end

    local footerActions = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        flexWrap = "wrap",
        gap = 7,
        paddingTop = 4,
        borderTopWidth = 1,
        borderTopColor = COLORS.deckBorder,
        children = {
            UI.Button({
                id = "su_btn_inject_3k",
                text = "注资 +¥3,000",
                variant = "success",
                disabled = (tonumber(v.personal_cash) or 0) < 3000,
                height = 44,
                onClick = function()
                    if type(cbs.onInjectCash) == "function" then
                        cbs.onInjectCash(3000)
                    end
                    closeFn(true)
                end,
            }),
            UI.Button({
                id = "su_btn_dividend_3k",
                text = "分红 +¥3,000",
                variant = "secondary",
                disabled = not v.can_withdraw_dividend,
                height = 44,
                onClick = function()
                    if v.can_withdraw_dividend and type(cbs.onWithdrawDividend) == "function" then
                        cbs.onWithdrawDividend(3000)
                    end
                    closeFn(true)
                end,
            }),
            UI.Button({
                id = "su_btn_open_termsheet",
                text = "路演融资 Term Sheet",
                variant = v.can_pitch_vc and "primary" or "secondary",
                height = 44,
                onClick = function()
                    closeFn(false)
                    if type(cbs.onOpenTermSheet) == "function" then
                        cbs.onOpenTermSheet()
                    end
                end,
            }),
            UI.Button({
                id = "su_btn_trigger_bankrupt",
                text = "清算关停",
                variant = "danger",
                height = 44,
                onClick = function()
                    closeFn(false)
                    if type(cbs.onTriggerBankruptcy) == "function" then
                        cbs.onTriggerBankruptcy()
                    end
                end,
            }),
        },
    })

    return HUDTheme.GlassPanel({
        id = "modalStartupDashboard",
        width = 620,
        maxWidth = "95%",
        height = 528,
        maxHeight = "92%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 8,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.TECH_DECK,
        borderColor = runwayLow and COLORS.danger or COLORS.techBlue,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("孵化楼 101", runwayLow and "red" or "blue", tostring(v.company_name or "微光效率工具") .. " · 公司驾驶舱", "su_btn_close", function()
                closeFn(true)
            end),
            metricsRow1,
            metricsRow2,
            equityStrip,
            modeRow,
            UI.ScrollView({
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({ width = "100%", gap = 6, children = scrollList }),
                },
            }),
            footerActions,
        },
    })
end

--- 2. 顾明川 Term Sheet 融资 3 选 1（880×520 宽幅三联并排纪实米纸条款书，彻底消除第 3 张卡片底部裁切！）
---@param view table
---@param callbacks table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StartupFinanceModal.BuildTermSheetModal(view, callbacks, closeFn)
    local cbs = callbacks or {}
    local v = view or {}
    local sheets = v.term_sheets or {}
    local roundTitle = (sheets[1] and sheets[1].round_name) or "天使轮融资"
    local eligible = v.can_pitch_vc == true

    local guAvatar = PortraitCatalog.CreatePortrait({
        npcId = "gu_mingchuan",
        name = "顾明川",
        mode = "avatar",
        width = 44,
        height = 44,
    })

    local statusBanner = UI.Panel({
        width = "100%",
        flexShrink = 0,
        paddingHorizontal = 12,
        paddingVertical = 5,
        borderRadius = 9,
        backgroundColor = eligible and COLORS.techBlueSoft or COLORS.warningSoft,
        borderColor = eligible and COLORS.techBlue or COLORS.warning,
        borderWidth = 1,
        children = {
            HUDTheme.MultilineLabel({
                text = eligible
                    and string.format("当前 PMF %d%% · 我方股权 %.1f%%。资金直入公司专户，请逐条细读各方案的估值、对赌考核与 §3.2 退出责任条款。", math.floor(tonumber(v.pmf) or 0), tonumber(v.equity_player) or 65.0)
                    or HUDTheme.SafeWrapText(v.pitch_vc_reason or "暂未达到本轮路演条件。"),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = eligible and COLORS.text or COLORS.warning,
                width = "100%",
                lineHeight = 1.25,
            }),
        },
    })

    ---@type Widget[]
    local offerCols = {}
    if #sheets == 0 then
        table.insert(offerCols, HUDTheme.MultilineLabel({
            text = "本阶段天使轮与 A 轮融资已全部完成，无需继续稀释股权。",
            fontSize = FONT_SIZE.BODY,
            fontColor = COLORS.textSecondary,
            width = "100%",
        }))
    else
        for i = 1, #sheets do
            local off = sheets[i]
            local isRisk = (off.has_personal_guarantee == true)
            local amountText = tostring(off.amount_text or HUDTheme.FormatMoney(off.amount or 0))
            local cacPct = math.floor(((tonumber(off.cac_discount) or 0.0) * 100.0) + 0.5)
            local dilutionValStr = string.format("出让股权 %.0f%% · 估值 %.2fx", tonumber(off.dilution) or 15.0, tonumber(off.valuation_mult) or 1.0)
            local cacStr = (cacPct > 0) and string.format("获客成本直降 %d%%", cacPct) or "获客折扣 0%（纯现金注资）"

            local kpiLine = nil
            if type(off.kpi_desc) == "string" and off.kpi_desc ~= "" then
                kpiLine = off.kpi_desc
            elseif type(off.kpi_text) == "string" and off.kpi_text ~= "" then
                kpiLine = off.kpi_text
            elseif type(off.kpi_target_pmf) == "number" and off.kpi_target_pmf > 0 then
                local dlStr = (type(off.kpi_deadline_year) == "number" and off.kpi_deadline_year > 0)
                    and string.format("（截止 %d 年）", math.floor(off.kpi_deadline_year))
                    or ""
                kpiLine = string.format("对赌考核：PMF 达 %d%%%s", math.floor(off.kpi_target_pmf), dlStr)
            end

            -- 去除贴脸红绿明牌剧透：三份投资意向书采用统一纪实纸面印刷体与 §3.2 法务条款，让玩家真实细读博弈
            ---@type Widget[]
            local paperKids = {
                PortraitCatalog.CreatePaperGrainOverlay(0.14),
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    gap = 4,
                    children = {
                        HUDTheme.TagBadge(string.format("条款书 TS-0%d", i), "paper_blue"),
                        HUDTheme.TagBadge("正式草案", "paper_amber"),
                    },
                }),
                HUDTheme.Text({
                    text = HUDTheme.SafeText(off.investor_name or ("机构 " .. tostring(i))),
                    fontSize = FONT_SIZE.TITLE,
                    fontWeight = "bold",
                    fontColor = COLORS.receiptText,
                }),
                -- 融资大号金额区（统一中性纪实墨色印刷，不再用红绿明牌提示优劣）
                UI.Panel({
                    width = "100%",
                    paddingHorizontal = 9,
                    paddingVertical = 5,
                    borderRadius = 8,
                    backgroundColor = COLORS.receiptCard,
                    borderColor = COLORS.receiptLine,
                    borderWidth = 1,
                    gap = 1,
                    children = {
                        HUDTheme.Text({
                            text = "§1.1 注资金额 " .. HUDTheme.SafeText(amountText),
                            fontSize = FONT_SIZE.SUBTITLE,
                            fontWeight = "bold",
                            fontColor = COLORS.receiptText,
                        }),
                        HUDTheme.Text({
                            text = "§1.2 " .. dilutionValStr,
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = COLORS.inkBlue,
                        }),
                        HUDTheme.Text({
                            text = "§2.1 " .. cacStr,
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = COLORS.receiptSub,
                        }),
                    },
                }),
                -- §3.2 核心退出与回购责任条款（低调墨色铅印，需细读识别个人连带担保暗礁）
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeWrapText(isRisk
                        and "§3.2 退出责任：若未达成考核或清算，创始人须承担个人连带回购担保责任。"
                        or "§3.2 退出责任：以公司实缴资产为限承担有限责任，不追索创始人个人财产。", 14),
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.receiptText,
                    width = "100%",
                    lineHeight = 1.26,
                }),
            }

            if kpiLine ~= nil then
                table.insert(paperKids, HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeWrapText("§3.1 " .. kpiLine, 14),
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.inkGold,
                    width = "100%",
                    lineHeight = 1.24,
                }))
            end

            if type(off.desc) == "string" and off.desc ~= "" then
                table.insert(paperKids, HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeWrapText(off.desc, 14),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.receiptSub,
                    width = "100%",
                    lineHeight = 1.26,
                }))
            end

            table.insert(paperKids, UI.Spacer())
            table.insert(paperKids, UI.Button({
                id = "ts_btn_accept_" .. tostring(off.id),
                text = "落笔签字盖章",
                variant = "primary",
                disabled = not eligible,
                width = "100%",
                height = 44,
                onClick = function()
                    if eligible and type(cbs.onAcceptSheet) == "function" then
                        cbs.onAcceptSheet(off.id)
                        closeFn(true)
                    end
                end,
            }))

            table.insert(offerCols, HUDTheme.PaperPanel({
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minWidth = 220,
                overflow = "hidden",
                paddingHorizontal = 11,
                paddingVertical = 8,
                gap = 4,
                borderRadius = 11,
                borderColor = COLORS.receiptLine,
                borderWidth = 1,
                children = paperKids,
            }))
        end
    end

    local tsVcRound = v.vc_round
    local tsHasVcRound = (v.vc_locked == true) or (v.can_switch_to_bootstrap == false) or (type(tsVcRound) == "string" and tsVcRound ~= "" and tsVcRound ~= "none")
    local footer = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        justifyContent = "space-between",
        alignItems = "center",
        gap = 8,
        paddingTop = 4,
        borderTopWidth = 1,
        borderTopColor = COLORS.deckBorder,
        children = {
            UI.Button({
                id = "ts_btn_reject_bootstrap",
                text = tsHasVcRound and "融资后已锁定股权模式" or "婉拒融资 · 坚持自力更生现金流派",
                variant = "secondary",
                disabled = tsHasVcRound,
                height = 44,
                flexGrow = 1,
                onClick = function()
                    if tsHasVcRound then
                        return
                    end
                    if type(cbs.onRejectToBootstrap) == "function" then
                        cbs.onRejectToBootstrap()
                    end
                    closeFn(true)
                end,
            }),
        },
    })

    return HUDTheme.GlassPanel({
        id = "modalTermSheet",
        width = 960,
        maxWidth = "96%",
        height = 640,
        maxHeight = "96%",
        paddingHorizontal = 16,
        paddingVertical = 10,
        gap = 6,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.TECH_DECK,
        borderColor = COLORS.warmAmber,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            buildHeader("Term Sheet 投资条款书", "amber", "顾明川 · " .. roundTitle .. "三方条款对比", "ts_btn_close", function()
                closeFn(true)
            end, guAvatar),
            statusBanner,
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
                        flexDirection = "row",
                        alignItems = "stretch",
                        gap = 10,
                        children = offerCols,
                    }),
                },
            }),
            footer,
        },
    })
end

--- 3. 破产查封与夜市【降维打击】还债翻身弹窗（顶部法院红白斜纹封条 + 清债进度条）
---@param view table
---@param callbacks table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function StartupFinanceModal.BuildBankruptcyComebackModal(view, callbacks, closeFn)
    local cbs = callbacks or {}
    local v = view or {}
    local debt = tonumber(v.personal_debt) or 0.0
    local initDebt = math.max(debt, tonumber(v.debt_initial) or 0.0)
    local paid = tonumber(v.debt_paid) or 0.0
    local hasDebt = debt > 0.5
    local paidRatio = (initDebt > 1.0) and math.max(0.0, math.min(1.0, paid / initDebt)) or 1.0

    local sealCard = UI.Panel({
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 10,
        borderRadius = 10,
        backgroundColor = hasDebt and COLORS.dangerSoft or COLORS.successSoft,
        borderColor = hasDebt and COLORS.danger or COLORS.success,
        borderWidth = 1,
        gap = 6,
        children = {
            HUDTheme.Text({
                text = hasDebt
                    and string.format("孵化楼 101 已查封 · 个人连带担保待还：%s", HUDTheme.FormatMoneyExact(debt))
                    or "孵化楼 101 封条待撕 · 个人连带债务已清零",
                fontSize = FONT_SIZE.SUBTITLE,
                fontWeight = "bold",
                fontColor = hasDebt and COLORS.danger or COLORS.success,
            }),
            UI.ProgressBar({
                width = "100%",
                height = 7,
                value = paidRatio,
                max = 1.0,
                borderRadius = 4,
                trackBgColor = { 255, 255, 255, 28 },
                fillColor = hasDebt and COLORS.warmOrange or COLORS.success,
            }),
            HUDTheme.MultilineLabel({
                text = hasDebt
                    and string.format("初始债务 %s · 已累计偿还 %s（%.0f%%）。每晚夜市日结自动以 40%% 净利抵债，也可在此手动提前还清。",
                        HUDTheme.FormatMoneyExact(initDebt), HUDTheme.FormatMoneyExact(paid), paidRatio * 100.0)
                    or "未签个人连带担保或已完成全部清偿！花 ¥8,000 押金即可当场撕掉封条东山再起。",
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.text,
                width = "100%",
            }),
        },
    })

    local buffDaysLeft = math.floor(tonumber(v.buff_demotion_days_left) or 0)
    local buffActive = (v.buff_demotion_strike == true)
    local buffTitle = buffActive
        and (buffDaysLeft > 0
            and string.format("降维打击 Buff 生效中（剩余 %d 天）", buffDaysLeft)
            or "降维打击 Buff 已激活（脱下长衫重回烟火夜市）")
        or "降维打击 Buff 已结束（按常态夜市经营）"
    local buffCard = UI.Panel({
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 9,
        borderRadius = 10,
        backgroundColor = buffActive and COLORS.warmAmberSoft or COLORS.glassCard,
        borderColor = buffActive and COLORS.warmAmber or COLORS.glassBorder,
        borderWidth = 1,
        gap = 4,
        children = {
            HUDTheme.Text({
                text = buffTitle,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = buffActive and COLORS.textGold or COLORS.textSecondary,
            }),
            HUDTheme.MultilineLabel({
                text = "铁板烤制提速 30% · 烤冷面售价加成 +20% · 补给点进货直享 9 折优惠（清债或重启后自动结束）。",
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.textSecondary,
                width = "100%",
            }),
        },
    })

    local cashInfo = UI.Panel({
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 8,
        borderRadius = 9,
        backgroundColor = COLORS.glassCard,
        borderColor = COLORS.glassBorder,
        borderWidth = 1,
        flexDirection = "row",
        justifyContent = "space-between",
        alignItems = "center",
        children = {
            HUDTheme.Text({ text = "当前个人可用现金", fontSize = FONT_SIZE.BODY_SMALL, fontColor = COLORS.textSecondary }),
            HUDTheme.Text({ text = tostring(v.personal_cash_text or "¥0"), fontSize = FONT_SIZE.TITLE, fontWeight = "bold", fontColor = COLORS.textCash }),
        },
    })

    local canPay5k = hasDebt and ((tonumber(v.personal_cash) or 0) >= 1)
    local canPayAll = hasDebt and ((tonumber(v.personal_cash) or 0) >= debt)
    local btnRow = UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        flexWrap = "wrap",
        gap = 8,
        children = {
            UI.Button({
                id = "bk_btn_repay_5k",
                text = "偿还 ¥5,000",
                variant = "secondary",
                disabled = not canPay5k,
                height = 44,
                onClick = function()
                    if canPay5k and type(cbs.onRepayDebt) == "function" then
                        cbs.onRepayDebt(5000)
                    end
                    closeFn(true)
                end,
            }),
            UI.Button({
                id = "bk_btn_repay_all",
                text = hasDebt and ("全额还清 " .. HUDTheme.FormatMoneyExact(debt)) or "债务已清零",
                variant = canPayAll and "primary" or "secondary",
                disabled = not canPayAll,
                height = 44,
                onClick = function()
                    if canPayAll and type(cbs.onRepayDebt) == "function" then
                        cbs.onRepayDebt(debt)
                    end
                    closeFn(true)
                end,
            }),
            UI.Button({
                id = "bk_btn_reopen_office",
                text = "撕掉封条 · 重启创业 (-¥8,000)",
                variant = (v.can_reopen == true) and "success" or "secondary",
                disabled = (v.can_reopen ~= true),
                height = 44,
                flexGrow = 1,
                onClick = function()
                    if v.can_reopen == true and type(cbs.onReopenOffice) == "function" then
                        cbs.onReopenOffice()
                        closeFn(true)
                    end
                end,
            }),
        },
    })

    return HUDTheme.GlassPanel({
        id = "modalBankruptcyComeback",
        width = 560,
        maxWidth = "94%",
        maxHeight = "90%",
        overflow = "hidden",
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = hasDebt and COLORS.danger or COLORS.success,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            VectorIcons.HazardRibbon({ height = 11 }),
            UI.Panel({
                width = "100%",
                flexShrink = 1,
                paddingHorizontal = 18,
                paddingVertical = 14,
                gap = 10,
                children = {
                    buildHeader("查封与翻身", hasDebt and "red" or "green", "破产清盘 · 夜市还债东山再起", "bk_btn_close", function()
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
                                gap = 9,
                                children = { sealCard, buffCard, cashInfo },
                            }),
                        },
                    }),
                    btnRow,
                },
            }),
        },
    })
end

return StartupFinanceModal
