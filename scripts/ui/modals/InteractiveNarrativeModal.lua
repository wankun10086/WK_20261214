-- ============================================================================
-- scripts/ui/modals/InteractiveNarrativeModal.lua
-- 《如果当年》独立高交互文字叙事双载体 + 快捷通勤浮层控制器
-- （独立模块化，严禁往 ContextModal 堆叠代码）
-- 载体 A：ShowNegotiation(scenario, state, onComplete, onClose)
--         线索追问 × 多轮筹码拉扯谈判 + 合同划霸王条款盖章
-- 载体 B：ShowPhoneFeed(feed, state, onComplete, onClose)
--         随年代换皮肤的手机群聊 / 舆情互动屏（点击回复实时追加消息流，不消失）
-- 辅助：ShowFastTravelPanel(opts, onTeleport, onClose)
--       核心内环 + 西/东/北 3 个外扩街区一键通勤与解锁条件提示
-- 铁律：打开必调 InputBridge:SetModalOpen(true)，关闭必恢复 false！
--       全按钮触控热区 >= 44pt，零原生 Emoji，货币统一半角 ¥。
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local Narratives = require("data.interactive_narratives")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class InteractiveNarrativeModal
---@field root_ SafeAreaView
---@field backdrop_ Panel
---@field slot_ Panel
---@field inputBridge_ InputBridge|nil
---@field isOpen_ boolean
---@field mode_ string|nil
---@field allowEsc_ boolean
---@field onCloseCb_ fun()|nil
---@field activeScroll_ ScrollView|nil
---@field pendingScrollFrames_ integer
local InteractiveNarrativeModal = {}
InteractiveNarrativeModal.__index = InteractiveNarrativeModal

---@param inputBridge? InputBridge
---@return InteractiveNarrativeModal
function InteractiveNarrativeModal.New(inputBridge)
    local self = setmetatable({}, InteractiveNarrativeModal)
    self:Init(inputBridge)
    return self
end

---@param inputBridge? InputBridge
function InteractiveNarrativeModal:Init(inputBridge)
    self.inputBridge_ = inputBridge
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.onCloseCb_ = nil
    self.activeScroll_ = nil
    self.pendingScrollFrames_ = 0

    self.slot_ = UI.Panel({
        id = "interactiveNarrativeSlot",
        width = "100%",
        height = "100%",
        justifyContent = "center",
        alignItems = "center",
        paddingHorizontal = 16,
        paddingVertical = 12,
        pointerEvents = "box-none",
    })

    self.backdrop_ = UI.Panel({
        id = "interactiveNarrativeBackdrop",
        width = "100%",
        height = "100%",
        backgroundColor = COLORS.overlayBackdrop,
        pointerEvents = "auto",
        children = { self.slot_ },
    })

    self.root_ = UI.SafeAreaView({
        id = "interactiveNarrativeModalRoot",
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
function InteractiveNarrativeModal:GetWidget()
    return self.root_
end

---@return boolean
function InteractiveNarrativeModal:IsOpen()
    return self.isOpen_
end

---@return string|nil
function InteractiveNarrativeModal:GetMode()
    return self.mode_
end

---@return boolean
function InteractiveNarrativeModal:CanCloseByEsc()
    return self.isOpen_ and (self.allowEsc_ ~= false)
end

---@param dt number
function InteractiveNarrativeModal:Update(dt)
    local _ = dt
    if self.pendingScrollFrames_ > 0 then
        self.pendingScrollFrames_ = self.pendingScrollFrames_ - 1
        if self.activeScroll_ ~= nil and type(self.activeScroll_.ScrollToBottom) == "function" then
            pcall(function()
                self.activeScroll_:ScrollToBottom()
            end)
        end
    end
end

---@param invokeCb? boolean
function InteractiveNarrativeModal:Close(invokeCb)
    if not self.isOpen_ then
        return
    end
    local cb = self.onCloseCb_
    self.isOpen_ = false
    self.mode_ = nil
    self.onCloseCb_ = nil
    self.activeScroll_ = nil
    self.pendingScrollFrames_ = 0
    self.slot_:ClearChildren()
    self.root_:SetVisible(false)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(false)
    end
    if invokeCb ~= false and type(cb) == "function" then
        cb()
    end
end

---@param mode string
---@param content Widget
---@param onClose? fun()
function InteractiveNarrativeModal:OpenContent_(mode, content, onClose)
    self.slot_:ClearChildren()
    self.slot_:AddChild(content)
    self.mode_ = mode
    self.onCloseCb_ = onClose
    self.allowEsc_ = true
    self.isOpen_ = true
    self.root_:SetVisible(true)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(true)
    end
end

--- 构造通用顶部关闭小钮（>=44pt 热区）
---@param id string
---@param onClick fun()
---@param text? string
---@return Panel
local function buildHeaderCloseBtn(id, onClick, text)
    return UI.Panel({
        id = id,
        minWidth = 64,
        minHeight = 44,
        paddingHorizontal = 10,
        paddingVertical = 6,
        borderRadius = 10,
        backgroundColor = { 34, 46, 68, 224 },
        borderColor = COLORS.glassBorderStrong,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = onClick,
        children = {
            HUDTheme.Text({
                text = text or "关闭",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.textSecondary,
                pointerEvents = "none",
            }),
        },
    })
end

--- 构造通用主/次操作按钮（>=46pt 热区）
---@param opts { id: string, text: string, subText?: string, bg: RGBAColor, border: RGBAColor, fg: RGBAColor, flexGrow?: number, onClick: fun() }
---@return Panel
local function buildActionButton(opts)
    ---@type Widget[]
    local kids = {
        HUDTheme.Text({
            text = opts.text,
            fontSize = FONT_SIZE.SUBTITLE,
            fontWeight = "bold",
            fontColor = opts.fg,
            pointerEvents = "none",
        }),
    }
    if type(opts.subText) == "string" and opts.subText ~= "" then
        table.insert(kids, HUDTheme.Text({
            text = opts.subText,
            fontSize = FONT_SIZE.CAPTION,
            fontColor = opts.fg,
            pointerEvents = "none",
        }))
    end
    return UI.Panel({
        id = opts.id,
        flexGrow = opts.flexGrow,
        flexShrink = 1,
        width = opts.flexGrow == nil and "100%" or nil,
        minHeight = 46,
        paddingHorizontal = 14,
        paddingVertical = 8,
        gap = 2,
        borderRadius = 11,
        backgroundColor = opts.bg,
        borderColor = opts.border,
        borderWidth = 1,
        alignItems = "center",
        justifyContent = "center",
        pointerEvents = "auto",
        onClick = opts.onClick,
        children = kids,
    })
end

-- ============================================================================
-- 载体 A：线索追问 × 多轮筹码拉扯谈判 + 合同划条款盖章
-- ============================================================================

---@param scenario table
---@param state table|nil
---@param onComplete? fun(result: table)
---@param onClose? fun()
function InteractiveNarrativeModal:ShowNegotiation(scenario, state, onComplete, onClose)
    if type(scenario) ~= "table" then
        return
    end

    local totalRounds = type(scenario.rounds) == "table" and #scenario.rounds or 2
    local session = {
        roundIdx = 1, -- 1..totalRounds 为多轮拉扯，totalRounds+1 为终局合同划条款盖章，totalRounds+2 为盖章凭证结果
        sincerity = math.max(0, math.min(100, math.floor(tonumber(scenario.init_sincerity) or 50))),
        pressure = math.max(0, math.min(100, math.floor(tonumber(scenario.init_pressure) or 20))),
        termsText = tostring(scenario.init_terms or "待定条款"),
        lastReplyMood = nil,
        lastReplyQuote = nil,
        cluesFound = {}, -- { [clueId] = true }
        struckClauses = {}, -- { [clauseId] = true }
        chosenIds = {},
        resultData = nil,
    }

    -- 动态内容槽（每轮、每次查证线索、每次划条款即时原地刷新，流畅不闪烁）
    local cardRoot = HUDTheme.GlassPanel({
        id = "negotiationModalCard",
        width = 580,
        maxWidth = "96%",
        height = "92%",
        maxHeight = "94%",
        overflow = "hidden",
        paddingHorizontal = 16,
        paddingVertical = 12,
        gap = 8,
        borderRadius = 16,
        backgroundColor = { 12, 18, 30, 240 },
        borderColor = { 255, 190, 110, 130 },
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
    })

    ---@type fun()
    local renderNegotiation

    local function finalizeNegotiation(actionKind)
        local struckList = {}
        local bonusCash = 0.0
        local bonusCompanyCash = 0.0
        local bonusRep = 0.0
        local bonusMood = 0.0
        local bonusOnlineMult = 0.0
        local clearGuarantee = false
        local perkFlags = {}
        local repPenalty = 0.0

        local clauses = type(scenario.strike_clauses) == "table" and scenario.strike_clauses or {}
        for _, cl in ipairs(clauses) do
            if session.struckClauses[cl.id] == true then
                table.insert(struckList, cl.id)
                local matchedFree = Narratives.FindMatchingTrait(state, cl.free_traits)
                if matchedFree == nil then
                    if type(cl.pressure_req) == "number" and session.pressure < cl.pressure_req then
                        repPenalty = repPenalty + (tonumber(cl.rep_cost_if_low) or 0.0)
                    end
                    if type(cl.sincerity_req) == "number" and session.sincerity < cl.sincerity_req then
                        session.sincerity = math.max(0, session.sincerity - math.floor(tonumber(cl.sincerity_cost_if_low) or 10))
                    end
                end
                bonusCash = bonusCash + (tonumber(cl.bonus_cash) or 0.0)
                bonusCompanyCash = bonusCompanyCash + (tonumber(cl.bonus_company_cash) or 0.0)
                bonusRep = bonusRep + (tonumber(cl.bonus_rep) or 0.0)
                bonusMood = bonusMood + (tonumber(cl.bonus_mood) or 0.0)
                bonusOnlineMult = bonusOnlineMult + (tonumber(cl.bonus_online_mult) or 0.0)
                if cl.clear_personal_guarantee == true then
                    clearGuarantee = true
                end
                if type(cl.perk_flag) == "string" and cl.perk_flag ~= "" then
                    table.insert(perkFlags, cl.perk_flag)
                end
            end
        end

        local outcomes = scenario.outcomes or {}
        local pickedOutcome = nil
        local outcomeKey = "deal_standard"
        if actionKind == "walk_away" then
            outcomeKey = "walk_away"
            pickedOutcome = outcomes.walk_away or outcomes.deal_standard
        else
            local combinedScore = session.sincerity + session.pressure + (#struckList * 12)
            if combinedScore >= 120 or (session.pressure >= 65 and session.sincerity >= 50) then
                outcomeKey = "deal_best"
                pickedOutcome = outcomes.deal_best or outcomes.deal_standard
            else
                outcomeKey = "deal_standard"
                pickedOutcome = outcomes.deal_standard or outcomes.deal_best
            end
        end

        local baseEff = (type(pickedOutcome) == "table" and type(pickedOutcome.effects) == "table") and pickedOutcome.effects or {}
        local mergedEff = {}
        for k, v in pairs(baseEff) do
            mergedEff[k] = v
        end
        if actionKind ~= "walk_away" then
            mergedEff.cash = (tonumber(mergedEff.cash) or 0.0) + bonusCash
            mergedEff.company_cash = (tonumber(mergedEff.company_cash) or 0.0) + bonusCompanyCash
            mergedEff.reputation = (tonumber(mergedEff.reputation) or 0.0) + bonusRep - repPenalty
            mergedEff.mood = (tonumber(mergedEff.mood) or 0.0) + bonusMood
            mergedEff.online_mult_delta = (tonumber(mergedEff.online_mult_delta) or 0.0) + bonusOnlineMult
            if clearGuarantee then
                mergedEff.clear_personal_guarantee = true
            end
            if #perkFlags > 0 then
                mergedEff.perk_flags = perkFlags
            end
        end

        local summaryStr, floatStr = Narratives.ApplyNarrativeEffects(state, scenario.id, mergedEff, {
            choice_id = outcomeKey,
            struck_clauses = struckList,
        })

        session.resultData = {
            scenarioId = scenario.id,
            action = actionKind,
            outcomeKey = outcomeKey,
            title = (pickedOutcome and pickedOutcome.title) or "谈判落幕",
            summary = (pickedOutcome and pickedOutcome.summary) or "",
            deltaText = summaryStr,
            floatText = floatStr,
            struckClauses = struckList,
            sincerity = session.sincerity,
            pressure = session.pressure,
        }
        session.roundIdx = totalRounds + 2
        if type(onComplete) == "function" then
            onComplete(session.resultData)
        end
        renderNegotiation()
    end

    renderNegotiation = function()
        cardRoot:ClearChildren()

        local phaseLabel = ""
        if session.roundIdx <= totalRounds then
            local rd = scenario.rounds[session.roundIdx]
            phaseLabel = (rd and rd.round_label) or string.format("第 %d/%d 轮 · 筹码拉扯", session.roundIdx, totalRounds + 1)
        elseif session.roundIdx == totalRounds + 1 then
            phaseLabel = string.format("第 %d/%d 轮 · 划掉霸王条款并盖章", totalRounds + 1, totalRounds + 1)
        else
            phaseLabel = "协议落定 · 3D 街区实时生效"
        end

        -- 1. 顶部标题与关闭按钮
        local headerRow = UI.Panel({
            width = "100%",
            flexShrink = 0,
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            children = {
                UI.Panel({
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 3,
                    pointerEvents = "none",
                    children = {
                        UI.Panel({
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            flexWrap = "wrap",
                            children = {
                                HUDTheme.TagBadge(scenario.era_tag or "[博弈谈判]", "orange"),
                                HUDTheme.TagBadge("[" .. phaseLabel .. "]", session.roundIdx > totalRounds and "green" or "purple"),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = tostring(scenario.title or "关键商业谈判"),
                            fontSize = FONT_SIZE.HEADLINE,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            width = "100%",
                        }),
                        HUDTheme.Text({
                            text = string.format("对手：%s（%s） · %s",
                                tostring(scenario.opponent_name or "谈判方"),
                                tostring(scenario.opponent_role or ""),
                                tostring(scenario.district_tag or "")),
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = COLORS.textSecondary,
                        }),
                    },
                }),
                buildHeaderCloseBtn("narrative_btn_close", function()
                    self:Close(true)
                end, "暂离"),
            },
        })
        cardRoot:AddChild(headerRow)

        -- 2. 顶部可视化双筹码条（成交诚意 / 底线压力）+ 当前条件摘要
        local sincerityColor = (session.sincerity >= 60) and COLORS.success or ((session.sincerity >= 35) and COLORS.warmAmber or COLORS.danger)
        local pressureColor = (session.pressure >= 55) and COLORS.warmOrange or COLORS.eraPurple

        local meterStrip = UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 12,
            paddingVertical = 8,
            gap = 5,
            borderRadius = 11,
            backgroundColor = { 18, 28, 44, 224 },
            borderColor = COLORS.glassBorderStrong,
            borderWidth = 1,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    gap = 12,
                    children = {
                        UI.Panel({
                            flexGrow = 1,
                            flexShrink = 1,
                            gap = 3,
                            children = {
                                UI.Panel({
                                    width = "100%",
                                    flexDirection = "row",
                                    justifyContent = "space-between",
                                    children = {
                                        HUDTheme.Text({ text = "对方成交诚意", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = sincerityColor }),
                                        HUDTheme.Text({ text = string.format("%d%%", session.sincerity), fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = sincerityColor }),
                                    },
                                }),
                                UI.ProgressBar({
                                    id = "neg_sincerity_bar",
                                    width = "100%",
                                    height = 7,
                                    value = session.sincerity / 100.0,
                                    max = 1.0,
                                    borderRadius = 4,
                                    trackBgColor = { 255, 255, 255, 32 },
                                    fillColor = sincerityColor,
                                }),
                            },
                        }),
                        UI.Panel({
                            flexGrow = 1,
                            flexShrink = 1,
                            gap = 3,
                            children = {
                                UI.Panel({
                                    width = "100%",
                                    flexDirection = "row",
                                    justifyContent = "space-between",
                                    children = {
                                        HUDTheme.Text({ text = "底线施压筹码", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = pressureColor }),
                                        HUDTheme.Text({ text = string.format("%d%%", session.pressure), fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = pressureColor }),
                                    },
                                }),
                                UI.ProgressBar({
                                    id = "neg_pressure_bar",
                                    width = "100%",
                                    height = 7,
                                    value = session.pressure / 100.0,
                                    max = 1.0,
                                    borderRadius = 4,
                                    trackBgColor = { 255, 255, 255, 32 },
                                    fillColor = pressureColor,
                                }),
                            },
                        }),
                    },
                }),
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    paddingTop = 4,
                    borderTopWidth = 1,
                    borderTopColor = { 148, 176, 212, 46 },
                    children = {
                        HUDTheme.TagBadge("[当前条件]", "blue"),
                        HUDTheme.MultilineLabel({
                            id = "neg_terms_summary",
                            text = session.termsText,
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                    },
                }),
            },
        })
        cardRoot:AddChild(meterStrip)

        -- 3. 中部可滚动交互区（确保小屏/长文案零裁切）
        local bodyCol = UI.Panel({
            width = "100%",
            gap = 8,
        })

        -- 3A. 若已进入结果凭证态
        if session.roundIdx >= totalRounds + 2 and type(session.resultData) == "table" then
            local res = session.resultData
            local isWalk = (res.action == "walk_away")
            bodyCol:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 14,
                paddingVertical = 12,
                gap = 7,
                borderRadius = 12,
                backgroundColor = isWalk and { 46, 30, 26, 232 } or { 18, 48, 40, 234 },
                borderColor = isWalk and COLORS.warmOrange or COLORS.success,
                borderWidth = 2,
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        children = {
                            HUDTheme.TagBadge(isWalk and "[掀桌离席]" or "[已盖章生效]", isWalk and "orange" or "green"),
                            HUDTheme.TagBadge(string.format("[已划霸王条 %d 项]", #res.struckClauses), "purple"),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = res.title,
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        width = "100%",
                    }),
                    HUDTheme.MultilineLabel({
                        text = res.summary,
                        fontSize = FONT_SIZE.BODY,
                        fontColor = COLORS.text,
                        width = "100%",
                    }),
                    UI.Panel({
                        width = "100%",
                        paddingHorizontal = 10,
                        paddingVertical = 7,
                        borderRadius = 8,
                        backgroundColor = { 10, 16, 28, 210 },
                        borderColor = COLORS.warmAmber,
                        borderWidth = 1,
                        children = {
                            HUDTheme.MultilineLabel({
                                id = "neg_result_delta",
                                text = "实效结算：" .. HUDTheme.SafeText(res.deltaText),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.textCash,
                                width = "100%",
                            }),
                        },
                    }),
                },
            }))

            local scroll = UI.ScrollView({
                id = "neg_result_scroll",
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = { bodyCol },
            })
            cardRoot:AddChild(scroll)

            cardRoot:AddChild(buildActionButton({
                id = "neg_btn_finish",
                text = "收起合同 · 回到 3D 街区",
                bg = COLORS.warmOrange,
                border = { 255, 224, 160, 220 },
                fg = COLORS.textDark,
                onClick = function()
                    self:Close(true)
                end,
            }))
            return
        end

        -- 3B. 对方变脸实时反馈 + 当前轮对话气泡
        if session.lastReplyQuote ~= nil then
            bodyCol:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 8,
                gap = 4,
                borderRadius = 10,
                backgroundColor = { 42, 30, 18, 216 },
                borderColor = COLORS.warmAmber,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        children = {
                            HUDTheme.TagBadge("[对手变脸]", "amber"),
                            HUDTheme.Text({
                                text = tostring(session.lastReplyMood or "神色微变"),
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.warmAmber,
                            }),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = "「" .. tostring(session.lastReplyQuote) .. "」",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontColor = COLORS.text,
                        width = "100%",
                    }),
                },
            }))
        end

        if session.roundIdx <= totalRounds then
            local rd = scenario.rounds[session.roundIdx]
            bodyCol:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 10,
                gap = 5,
                borderRadius = 11,
                backgroundColor = { 22, 32, 48, 224 },
                borderColor = COLORS.glassBorderStrong,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        children = {
                            HUDTheme.TagBadge("[" .. tostring(scenario.opponent_name or "对手") .. "]", scenario.opponent_tone or "amber"),
                            HUDTheme.Text({
                                text = tostring(rd.opponent_mood or "步步紧逼"),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                            }),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = tostring(rd.opponent_quote or ""),
                        fontSize = FONT_SIZE.BODY,
                        fontColor = COLORS.text,
                        width = "100%",
                    }),
                },
            }))
        end

        -- 3C. 正文埋设的可点击线索按钮区（第 1~2 轮可随时点击查证拆穿真相！）
        local clues = type(scenario.clues) == "table" and scenario.clues or {}
        if #clues > 0 and session.roundIdx <= totalRounds then
            local clueSection = UI.Panel({
                width = "100%",
                gap = 5,
                children = {
                    HUDTheme.Text({
                        text = "正文埋藏线索（点击可现场查证破绽，动态解锁隐藏破局选项）：",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.techBlue,
                    }),
                },
            })

            local clueBtnRow = UI.Panel({
                width = "100%",
                flexDirection = "row",
                flexWrap = "wrap",
                gap = 6,
            })

            for ci, cl in ipairs(clues) do
                local isRevealed = (session.cluesFound[cl.id] == true)
                local clueBtn = UI.Panel({
                    id = "neg_clue_" .. tostring(ci),
                    minHeight = 44,
                    paddingHorizontal = 12,
                    paddingVertical = 8,
                    borderRadius = 10,
                    backgroundColor = isRevealed and { 22, 58, 48, 226 } or { 54, 34, 14, 232 },
                    borderColor = isRevealed and COLORS.success or COLORS.warmOrange,
                    borderWidth = isRevealed and 1 or 2,
                    alignItems = "center",
                    justifyContent = "center",
                    pointerEvents = "auto",
                    onClick = function()
                        if not session.cluesFound[cl.id] then
                            session.cluesFound[cl.id] = true
                            local matchedTrait = Narratives.FindMatchingTrait(state, cl.trait_ids)
                            local pBoost = (tonumber(cl.pressure_delta) or 18) + (matchedTrait and 8 or 0)
                            local sDelta = tonumber(cl.sincerity_delta) or 0
                            session.pressure = math.max(0, math.min(100, session.pressure + math.floor(pBoost)))
                            session.sincerity = math.max(0, math.min(100, session.sincerity + math.floor(sDelta)))
                            renderNegotiation()
                        end
                    end,
                    children = {
                        HUDTheme.Text({
                            text = isRevealed and ("[已查证] " .. tostring(cl.label)) or ("点击查证 " .. tostring(cl.label)),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = isRevealed and COLORS.success or COLORS.textGold,
                            pointerEvents = "none",
                        }),
                    },
                })
                clueBtnRow:AddChild(clueBtn)
            end
            clueSection:AddChild(clueBtnRow)

            -- 展开已查证的真相卡片（若有 negotiator / frugal_master 等匹配特质，高亮标出破绽！）
            for _, cl in ipairs(clues) do
                if session.cluesFound[cl.id] == true then
                    local matchedTrait = Narratives.FindMatchingTrait(state, cl.trait_ids)
                    local traitName = matchedTrait and (Narratives.TRAIT_LABELS[matchedTrait] or matchedTrait) or nil
                    ---@type Widget[]
                    local revKids = {
                        UI.Panel({
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            flexWrap = "wrap",
                            children = {
                                HUDTheme.TagBadge("[真相拆穿]", "green"),
                                HUDTheme.Text({
                                    text = tostring(cl.reveal_title or "隐藏信息曝光"),
                                    fontSize = FONT_SIZE.BODY_SMALL,
                                    fontWeight = "bold",
                                    fontColor = COLORS.textGold,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = tostring(cl.reveal_text or ""),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontColor = COLORS.text,
                            width = "100%",
                        }),
                    }
                    if traitName ~= nil and type(cl.trait_spot) == "string" and cl.trait_spot ~= "" then
                        table.insert(revKids, UI.Panel({
                            width = "100%",
                            paddingHorizontal = 8,
                            paddingVertical = 5,
                            borderRadius = 7,
                            backgroundColor = { 58, 36, 14, 220 },
                            borderColor = COLORS.warmAmber,
                            borderWidth = 1,
                            children = {
                                HUDTheme.MultilineLabel({
                                    text = string.format("[特质破绽识破 · %s] %s（施压筹码额外 +8）", traitName, cl.trait_spot),
                                    fontSize = FONT_SIZE.CAPTION,
                                    fontWeight = "bold",
                                    fontColor = COLORS.textGold,
                                    width = "100%",
                                }),
                            },
                        }))
                    end
                    clueSection:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 11,
                        paddingVertical = 8,
                        gap = 4,
                        borderRadius = 9,
                        backgroundColor = { 16, 40, 38, 224 },
                        borderColor = COLORS.success,
                        borderWidth = 1,
                        children = revKids,
                    }))
                end
            end

            bodyCol:AddChild(clueSection)
        end

        -- 3D. 第 1~2 轮选项区 OR 第 3 轮划掉霸王条款盖章区
        if session.roundIdx <= totalRounds then
            local rd = scenario.rounds[session.roundIdx]
            local optsList = (rd and type(rd.options) == "table") and rd.options or {}
            bodyCol:AddChild(HUDTheme.Text({
                text = "选择本轮博弈策略（对方将实时变脸并调整条件）：",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.warmAmber,
            }))

            for oi, opt in ipairs(optsList) do
                local lockedByClue = (type(opt.requires_clue) == "string" and opt.requires_clue ~= "" and session.cluesFound[opt.requires_clue] ~= true)
                local matchedTrait = Narratives.FindMatchingTrait(state, opt.trait_ids)
                local traitBonusLabel = matchedTrait and ("特质联动 · " .. (Narratives.TRAIT_LABELS[matchedTrait] or matchedTrait)) or nil

                local titleStr = lockedByClue and ("[未解锁] " .. tostring(opt.title)) or tostring(opt.title)
                local subStr = lockedByClue and tostring(opt.lock_hint or "先点击上方线索查证破绽即可解锁此破局方案") or tostring(opt.desc or "")
                if (not lockedByClue) and traitBonusLabel ~= nil then
                    subStr = subStr .. " [" .. traitBonusLabel .. "：施压与诚意额外增强]"
                end

                local btn = HUDTheme.CardButton({
                    id = "neg_opt_" .. tostring(oi),
                    tag = lockedByClue and "[线索锁定]" or (traitBonusLabel and "[特质破局]" or (opt.tag or "[策略]")),
                    tagTone = lockedByClue and "muted" or (traitBonusLabel and "purple" or (opt.tag_tone or "blue")),
                    title = titleStr,
                    subtitle = subStr,
                    badgeRight = lockedByClue and "待查证" or "出牌",
                    accent = lockedByClue and "blue" or (opt.tag_tone == "orange" and "orange" or "green"),
                    disabled = lockedByClue,
                    onClick = function()
                        if lockedByClue then
                            return
                        end
                        local bonusS = matchedTrait and 6 or 0
                        local bonusP = matchedTrait and 6 or 0
                        session.sincerity = math.max(0, math.min(100, session.sincerity + math.floor((tonumber(opt.sincerity_delta) or 0) + bonusS)))
                        session.pressure = math.max(0, math.min(100, session.pressure + math.floor((tonumber(opt.pressure_delta) or 0) + bonusP)))
                        if type(opt.terms_after) == "string" and opt.terms_after ~= "" then
                            session.termsText = opt.terms_after
                        end
                        session.lastReplyMood = opt.reply_mood
                        session.lastReplyQuote = opt.reply_quote
                        table.insert(session.chosenIds, opt.id)
                        session.roundIdx = session.roundIdx + 1
                        renderNegotiation()
                    end,
                })
                bodyCol:AddChild(btn)
            end
        else
            -- 终局第 3 轮：纸面合同「划掉霸王条款」微操作开关 + 落笔盖章 / 掀桌离席
            local clauses = type(scenario.strike_clauses) == "table" and scenario.strike_clauses or {}
            local struckCount = 0
            for _, cl in ipairs(clauses) do
                if session.struckClauses[cl.id] == true then
                    struckCount = struckCount + 1
                end
            end
            local combined = session.sincerity + session.pressure + struckCount * 12
            local gradeText = (combined >= 120) and "碾压级好约（高回报 + 安全底线）"
                or ((combined >= 80) and "稳妥成交（风险可控）" or "偏紧成交（建议划掉霸王条款）")

            local contractBox = UI.Panel({
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 10,
                gap = 7,
                borderRadius = 11,
                backgroundColor = { 34, 30, 24, 232 },
                borderColor = COLORS.warmAmber,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        gap = 6,
                        children = {
                            HUDTheme.TagBadge("[终局合同审签 · 划掉霸王条款]", "amber"),
                            HUDTheme.Text({
                                text = "预期评级：" .. gradeText,
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = "点击下方红色霸王条款即可挥笔划除（消耗施压筹码/声望，拥有对应特质可零损耗强行划掉！）：",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontColor = COLORS.textSecondary,
                        width = "100%",
                    }),
                },
            })

            for ci, cl in ipairs(clauses) do
                local isStruck = (session.struckClauses[cl.id] == true)
                local freeTrait = Narratives.FindMatchingTrait(state, cl.free_traits)
                local freeLabel = freeTrait and ("特质免费划除：" .. (Narratives.TRAIT_LABELS[freeTrait] or freeTrait)) or nil
                local reqMet = (freeTrait ~= nil)
                    or (type(cl.pressure_req) == "number" and session.pressure >= cl.pressure_req)
                    or (type(cl.sincerity_req) == "number" and session.sincerity >= cl.sincerity_req)

                local costDisplay = freeLabel or (reqMet and "当前筹码达标 · 可无损划除！" or tostring(cl.cost_hint or "消耗少量筹码划除"))
                local clauseBtn = UI.Panel({
                    id = "neg_clause_" .. tostring(ci),
                    width = "100%",
                    minHeight = 52,
                    paddingHorizontal = 11,
                    paddingVertical = 8,
                    gap = 4,
                    borderRadius = 9,
                    backgroundColor = isStruck and { 20, 52, 42, 234 } or { 58, 22, 26, 226 },
                    borderColor = isStruck and COLORS.success or COLORS.danger,
                    borderWidth = 2,
                    pointerEvents = "auto",
                    onClick = function()
                        session.struckClauses[cl.id] = not isStruck
                        renderNegotiation()
                    end,
                    children = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            pointerEvents = "none",
                            children = {
                                HUDTheme.TagBadge(isStruck and "[已划除]" or "[霸王条]", isStruck and "green" or "red"),
                                HUDTheme.MultilineLabel({
                                    text = isStruck and ("【已划掉】" .. tostring(cl.title)) or tostring(cl.title),
                                    fontSize = FONT_SIZE.BODY_SMALL,
                                    fontWeight = "bold",
                                    fontColor = isStruck and COLORS.success or COLORS.text,
                                    flexGrow = 1,
                                    flexShrink = 1,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = isStruck and ("安全收益：" .. tostring(cl.benefit_text or "")) or ("操作说明：" .. costDisplay .. " -> " .. tostring(cl.benefit_text or "")),
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = isStruck and COLORS.textCash or COLORS.textSecondary,
                            width = "100%",
                            pointerEvents = "none",
                        }),
                    },
                })
                contractBox:AddChild(clauseBtn)
            end

            bodyCol:AddChild(contractBox)
        end

        local scroll = UI.ScrollView({
            id = "neg_body_scroll",
            width = "100%",
            flexGrow = 1,
            flexShrink = 1,
            flexBasis = 0,
            minHeight = 0,
            scrollY = true,
            showScrollbar = true,
            children = { bodyCol },
        })
        cardRoot:AddChild(scroll)

        -- 4. 终局落笔盖章 / 掀桌离席底部操作行
        if session.roundIdx == totalRounds + 1 then
            local footerRow = UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                gap = 8,
                children = {
                    buildActionButton({
                        id = "neg_btn_stamp",
                        text = "落笔盖章成交",
                        subText = "按当前条款与划除项生效",
                        bg = COLORS.warmOrange,
                        border = { 255, 224, 160, 220 },
                        fg = COLORS.textDark,
                        flexGrow = 2,
                        onClick = function()
                            finalizeNegotiation("stamp")
                        end,
                    }),
                    buildActionButton({
                        id = "neg_btn_walkaway",
                        text = "掀桌离席",
                        subText = "保全底线与本金",
                        bg = { 46, 26, 30, 232 },
                        border = COLORS.danger,
                        fg = COLORS.danger,
                        flexGrow = 1,
                        onClick = function()
                            finalizeNegotiation("walk_away")
                        end,
                    }),
                },
            })
            cardRoot:AddChild(footerRow)
        end
    end

    renderNegotiation()
    self:OpenContent_("negotiation", cardRoot, onClose)
end

-- ============================================================================
-- 载体 B：随年代换皮肤的手机群聊 / 舆情互动屏
-- ============================================================================

---@param feed table
---@param state table|nil
---@param onComplete? fun(result: table)
---@param onClose? fun()
function InteractiveNarrativeModal:ShowPhoneFeed(feed, state, onComplete, onClose)
    if type(feed) ~= "table" then
        return
    end

    -- 优先使用 feed 指定 skin，否则按当前年份或 era_2015_2035.getYearProfile 的 social_skin 自动换皮！
    local year = math.floor(tonumber(state and state.year) or 2015)
    local skinKey = feed.skin
    if type(skinKey) ~= "string" or skinKey == "" then
        local okEra, eraMod = pcall(require, "data.era_2015_2035")
        if okEra and type(eraMod) == "table" and type(eraMod.getYearProfile) == "function" then
            local okP, prof = pcall(eraMod.getYearProfile, year)
            if okP and type(prof) == "table" and type(prof.social_skin) == "string" then
                skinKey = prof.social_skin
            end
        end
    end
    local skin = Narratives.GetSkinMeta(skinKey or year)

    local replied = false
    local pendingNegId = nil

    -- 消息流容器（支持点击后实时末尾追加玩家回复与群友刷屏反馈！）
    local messagesList = UI.Panel({
        id = "phone_feed_messages",
        width = "100%",
        gap = 7,
        paddingRight = 4,
    })

    ---@param msg { sender: string, avatar_tag?: string, avatar_tone?: string, time?: string, text: string }
    ---@param isSelf boolean
    ---@param widgetId? string
    ---@return Panel
    local function buildChatBubble(msg, isSelf, widgetId)
        local bg = isSelf and skin.self_bubble_bg or skin.other_bubble_bg
        local border = isSelf and skin.header_border or COLORS.glassBorder
        return UI.Panel({
            id = widgetId,
            width = "100%",
            alignItems = isSelf and "flex-end" or "flex-start",
            children = {
                UI.Panel({
                    width = isSelf and "88%" or "94%",
                    paddingHorizontal = 11,
                    paddingVertical = 8,
                    gap = 4,
                    borderRadius = 11,
                    backgroundColor = bg,
                    borderColor = border,
                    borderWidth = 1,
                    children = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            children = {
                                HUDTheme.TagBadge(msg.avatar_tag or (isSelf and "[你]" or "[群友]"), msg.avatar_tone or (isSelf and "orange" or skin.badge_tone)),
                                HUDTheme.Text({
                                    text = tostring(msg.sender or (isSelf and "你" or "群友")),
                                    fontSize = FONT_SIZE.CAPTION,
                                    fontWeight = "bold",
                                    fontColor = isSelf and COLORS.textGold or skin.accent,
                                    flexGrow = 1,
                                    flexShrink = 1,
                                }),
                                HUDTheme.Text({
                                    text = tostring(msg.time or "刚刚"),
                                    fontSize = FONT_SIZE.TINY,
                                    fontColor = COLORS.textMuted,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = tostring(msg.text or ""),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontColor = COLORS.text,
                            width = "100%",
                        }),
                    },
                }),
            },
        })
    end

    -- 填充初始 3 条年代群聊消息
    local initMsgs = type(feed.messages) == "table" and feed.messages or {}
    for i, m in ipairs(initMsgs) do
        messagesList:AddChild(buildChatBubble(m, false, "phone_msg_init_" .. tostring(i)))
    end

    -- 底部互动区（回复前展示 3 个策略按钮；回复后切换为实时影响摘要 + [收起手机] + 可选衔接谈判！）
    local footerArea = UI.Panel({
        id = "phone_footer_area",
        width = "100%",
        gap = 6,
    })

    -- 将消息流与底部回复抽屉统一置于单一弹性 ScrollView 内，任何分辨率下零容器溢出告警！
    local phoneScrollContent = UI.Panel({
        id = "phone_scroll_content",
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 10,
        gap = 9,
        children = {
            messagesList,
            footerArea,
        },
    })

    local feedScroll = UI.ScrollView({
        id = "phone_feed_scroll",
        width = "100%",
        flexGrow = 1,
        flexShrink = 1,
        flexBasis = 0,
        minHeight = 0,
        scrollY = true,
        showScrollbar = true,
        children = { phoneScrollContent },
    })
    self.activeScroll_ = feedScroll

    local replies = type(feed.replies) == "table" and feed.replies or {}

    local function handlePickReply(rep)
        if replied then
            return
        end
        replied = true
        pendingNegId = rep.unlock_negotiation_id

        -- 1. 立即在消息流末尾追加你的回复气泡
        messagesList:AddChild(buildChatBubble({
            sender = "你",
            avatar_tag = rep.style_tag or "[你]",
            avatar_tone = rep.style_tone or "orange",
            time = "刚刚",
            text = tostring(rep.player_text or rep.label or ""),
        }, true, "phone_msg_player"))

        -- 2. 立即追加群友 / 网友的刷屏反馈气泡（不再点完就消失！）
        local reacts = type(rep.reactions) == "table" and rep.reactions or {}
        for ri, rMsg in ipairs(reacts) do
            messagesList:AddChild(buildChatBubble({
                sender = rMsg.sender,
                avatar_tag = rMsg.avatar_tag,
                avatar_tone = rMsg.avatar_tone or skin.badge_tone,
                time = "刚刚",
                text = rMsg.text,
            }, false, "phone_msg_react_" .. tostring(ri)))
        end

        -- 3. 计算特质额外加成并真实写入 GameState
        local hasBonusTrait = (type(rep.req_trait) == "string" and rep.req_trait ~= "" and Narratives.PlayerHasTraitOrBg(state, rep.req_trait))
        local mergedEff = {}
        for k, v in pairs(rep.effects or {}) do
            mergedEff[k] = v
        end
        if hasBonusTrait then
            mergedEff.cash = (tonumber(mergedEff.cash) or 0.0) + 450.0
            mergedEff.reputation = (tonumber(mergedEff.reputation) or 0.0) + 6.0
        end

        local deltaText, floatText = Narratives.ApplyNarrativeEffects(state, feed.id, mergedEff, {
            choice_id = rep.id,
            trait_bonus = hasBonusTrait,
        })

        -- 4. 在消息流底部追加结果结算条，并滚到底部
        local outcomeLine = tostring(rep.outcome_summary or "")
        if hasBonusTrait and type(rep.trait_bonus_text) == "string" and rep.trait_bonus_text ~= "" then
            outcomeLine = outcomeLine .. " " .. rep.trait_bonus_text
        end
        messagesList:AddChild(UI.Panel({
            id = "phone_outcome_banner",
            width = "100%",
            paddingHorizontal = 11,
            paddingVertical = 8,
            gap = 3,
            borderRadius = 10,
            backgroundColor = { 18, 48, 40, 232 },
            borderColor = COLORS.success,
            borderWidth = 1,
            children = {
                HUDTheme.Text({
                    text = "[街区舆情已生效] " .. HUDTheme.SafeText(deltaText),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.textCash,
                }),
                HUDTheme.MultilineLabel({
                    text = outcomeLine,
                    fontSize = FONT_SIZE.CAPTION,
                    fontColor = COLORS.text,
                    width = "100%",
                }),
            },
        }))

        -- 通知外部刷新 HUD 与 3D 街区飘字
        local resultPayload = {
            feedId = feed.id,
            replyId = rep.id,
            deltaText = deltaText,
            floatText = floatText,
            unlockNegotiationId = pendingNegId,
        }
        if type(onComplete) == "function" then
            onComplete(resultPayload)
        end

        -- 5. 替换底部按钮区为 [收起手机]（及可选衔接谈判按钮）
        footerArea:ClearChildren()
        local btnRow = UI.Panel({
            width = "100%",
            flexDirection = "row",
            gap = 8,
        })
        if type(pendingNegId) == "string" and pendingNegId ~= "" then
            local nextScenario = Narratives.GetNegotiationById(pendingNegId)
            if nextScenario ~= nil then
                btnRow:AddChild(buildActionButton({
                    id = "phone_btn_open_negotiation",
                    text = "赴约拆解条款",
                    subText = "进入多轮谈判",
                    bg = { 46, 32, 72, 236 },
                    border = COLORS.eraPurple,
                    fg = COLORS.textGold,
                    flexGrow = 1,
                    onClick = function()
                        self:ShowNegotiation(nextScenario, state, onComplete, onClose)
                    end,
                }))
            end
        end
        btnRow:AddChild(buildActionButton({
            id = "phone_btn_close",
            text = "收起手机 · 回到 3D 街区",
            bg = skin.header_bg,
            border = skin.header_border,
            fg = COLORS.text,
            flexGrow = 1,
            onClick = function()
                self:Close(true)
            end,
        }))
        footerArea:AddChild(btnRow)

        -- 安排 2 帧自动滚到底部，确保刚刷出的群友回复完整呈现
        self.pendingScrollFrames_ = 2
    end

    footerArea:AddChild(HUDTheme.Text({
        text = "挑选你的发言语气（回复后实时刷出群友反响）：",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = skin.accent,
    }))

    for ri, rep in ipairs(replies) do
        local hasBonus = (type(rep.req_trait) == "string" and rep.req_trait ~= "" and Narratives.PlayerHasTraitOrBg(state, rep.req_trait))
        local subHint = hasBonus and tostring(rep.trait_bonus_text or "[特质联动加成已激活]") or ("拟回复：「" .. tostring(rep.player_text or "") .. "」")
        local rBtn = HUDTheme.CardButton({
            id = "phone_reply_" .. tostring(ri),
            tag = rep.style_tag or "[回复]",
            tagTone = hasBonus and "amber" or (rep.style_tone or "blue"),
            title = tostring(rep.label or "发送消息"),
            subtitle = subHint,
            badgeRight = hasBonus and "特质+" or "发送",
            accent = hasBonus and "amber" or (rep.style_tone == "orange" and "orange" or "blue"),
            onClick = function()
                handlePickReply(rep)
            end,
        })
        footerArea:AddChild(rBtn)
    end

    -- 手机外观整机卡片（随年代 social_skin 彻底换头栏配色与语境；显式 height 确保内部 ScrollView 零溢出）
    local phoneCard = UI.Panel({
        id = "phoneFeedCard",
        width = 500,
        maxWidth = "96%",
        height = "92%",
        maxHeight = "94%",
        borderRadius = 20,
        overflow = "hidden",
        backgroundColor = { 12, 18, 28, 244 },
        borderColor = skin.header_border,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            -- 年代专属手机顶栏（2008 复古天蓝 / 2015 深绿微讯 / 2018-2022 暖橙红热搜 / 2023+ 青蓝赛博）
            UI.Panel({
                id = "phoneFeedHeader",
                width = "100%",
                flexShrink = 0,
                paddingHorizontal = 14,
                paddingVertical = 8,
                gap = 3,
                backgroundColor = skin.header_bg,
                borderBottomWidth = 1,
                borderBottomColor = skin.header_border,
                children = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        children = {
                            HUDTheme.Text({
                                text = string.format("%d年 · %s", year, skin.status_bar),
                                fontSize = FONT_SIZE.TINY,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                            }),
                            HUDTheme.TagBadge(skin.app_name, skin.badge_tone),
                        },
                    }),
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 8,
                        children = {
                            UI.Panel({
                                flexGrow = 1,
                                flexShrink = 1,
                                gap = 2,
                                pointerEvents = "none",
                                children = {
                                    HUDTheme.Text({
                                        text = tostring(feed.channel_title or "时代群聊"),
                                        fontSize = FONT_SIZE.TITLE,
                                        fontWeight = "bold",
                                        fontColor = COLORS.text,
                                    }),
                                    HUDTheme.Text({
                                        text = tostring(feed.channel_subtitle or ""),
                                        fontSize = FONT_SIZE.CAPTION,
                                        fontColor = COLORS.textSecondary,
                                    }),
                                },
                            }),
                            buildHeaderCloseBtn("narrative_btn_close", function()
                                self:Close(true)
                            end, "收起"),
                        },
                    }),
                },
            }),

            -- 统一可滚聊天主体 + 回复抽屉
            feedScroll,
        },
    })

    self:OpenContent_("phone_feed", phoneCard, onClose)
end

-- ============================================================================
-- 快捷通勤与外扩 3 区解锁状态面板（MinimalHUD [通勤] / fast_travel_hub 触发）
-- ============================================================================

---@param opts { year?: integer, districts?: table, coreSpots?: table[] }
---@param onTeleport fun(dest: table)
---@param onClose? fun()
function InteractiveNarrativeModal:ShowFastTravelPanel(opts, onTeleport, onClose)
    local cfg = opts or {}
    local year = math.floor(tonumber(cfg.year) or 2015)
    local districts = type(cfg.districts) == "table" and cfg.districts or {}

    local coreSpots = type(cfg.coreSpots) == "table" and cfg.coreSpots or {
        { id = "plaza", btnId = "travel_btn_plaza", name = "大学南门广场", desc = "起点红砖拱门 · 平行人生纪念碑", x = 0.0, z = -17.5, yaw = 0.0 },
        { id = "nightmarket", btnId = "travel_btn_nightmarket", name = "烟火夜市一条街", desc = "烤冷面摊位 · 补给点 · 梅姐与老陈", x = -15.5, z = 1.5, yaw = -90.0 },
        { id = "startup", btnId = "travel_btn_startup", name = "极光咖啡馆 & 孵化楼", desc = "周子杰 · 顾明川 · 101 办公室", x = 11.2, z = -1.5, yaw = 90.0 },
    }

    local outerOrder = {
        {
            key = "west",
            btnId = "travel_btn_west",
            fallbackName = "西区 · 老城居民社区 & 售楼中心",
            fallbackDesc = "保供驿站谈判 · 售楼处防涨租博弈 · 老城安居休养",
            fallbackReq = "摊位升至 Lv2 或进入 2018 年（2008–2011 实业开局首日开放）",
            x = -33.5,
            z = 0.0,
            yaw = -90.0,
        },
        {
            key = "east",
            btnId = "travel_btn_east",
            fallbackName = "东区 · 滨江创意园 & 跨境直播港",
            fallbackDesc = "直播电商发货仓 · MCN 分成博弈 · 陆志远出海路演港",
            fallbackReq = "租下孵化楼 101 办公室或进入 2018 年解锁",
            x = 33.5,
            z = 0.0,
            yaw = 90.0,
        },
        {
            key = "north",
            btnId = "travel_btn_north",
            fallbackName = "北区 · 星云金融广场 & 未来算力地标",
            fallbackDesc = "创投沙龙对赌拆解 · AI 算力数据主权谈判 · 未来发布广场",
            fallbackReq = "进入 2020 年或完成融资 / 转型 AI OPC 解锁",
            x = 0.0,
            z = 34.0,
            yaw = 0.0,
        },
    }

    local bodyCol = UI.Panel({
        width = "100%",
        gap = 8,
    })

    -- 外扩 3 区列表
    bodyCol:AddChild(HUDTheme.Text({
        text = "外扩特色街区（固定有界 100m×100m，解锁后自动撤除施工围挡）：",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.warmAmber,
    }))

    for _, item in ipairs(outerOrder) do
        local st = districts[item.key]
        local unlocked = (type(st) == "table" and st.unlocked == true)
        local dName = (type(st) == "table" and type(st.name) == "string" and st.name ~= "") and st.name or item.fallbackName
        local reqText = (type(st) == "table" and type(st.req_text) == "string" and st.req_text ~= "") and st.req_text or item.fallbackReq
        local sub = unlocked and item.fallbackDesc or ("解锁条件：" .. reqText)

        bodyCol:AddChild(HUDTheme.CardButton({
            id = item.btnId,
            tag = unlocked and "[已开放]" or "[围挡未解]",
            tagTone = unlocked and "green" or "muted",
            title = dName,
            subtitle = sub,
            badgeRight = unlocked and "一键前往" or "未解锁",
            accent = unlocked and "green" or "blue",
            disabled = not unlocked,
            onClick = function()
                if not unlocked then
                    return
                end
                self:Close(false)
                if type(onTeleport) == "function" then
                    onTeleport({
                        id = item.key,
                        name = dName,
                        x = item.x,
                        z = item.z,
                        yaw = item.yaw,
                    })
                end
            end,
        }))
    end

    -- 核心内环快捷站
    bodyCol:AddChild(HUDTheme.Text({
        text = "核心内环快捷通勤（免重复跑图，随时直达）：",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.techBlue,
    }))

    local coreRow = UI.Panel({
        width = "100%",
        gap = 6,
    })
    for _, sp in ipairs(coreSpots) do
        coreRow:AddChild(HUDTheme.CardButton({
            id = sp.btnId,
            tag = "[内环]",
            tagTone = "blue",
            title = sp.name,
            subtitle = sp.desc,
            badgeRight = "前往",
            accent = "blue",
            onClick = function()
                self:Close(false)
                if type(onTeleport) == "function" then
                    onTeleport(sp)
                end
            end,
        }))
    end
    bodyCol:AddChild(coreRow)

    local card = HUDTheme.GlassPanel({
        id = "fastTravelModalCard",
        width = 520,
        maxWidth = "95%",
        height = "90%",
        maxHeight = "94%",
        overflow = "hidden",
        paddingHorizontal = 16,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 16,
        backgroundColor = { 12, 18, 30, 240 },
        borderColor = COLORS.techBlue,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        gap = 2,
                        pointerEvents = "none",
                        children = {
                            HUDTheme.TagBadge(string.format("[%d年 · 街区通勤站牌]", year), "blue"),
                            HUDTheme.Text({
                                text = "快捷通勤与外扩街区总览",
                                fontSize = FONT_SIZE.HEADLINE,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                            }),
                        },
                    }),
                    buildHeaderCloseBtn("travel_btn_close", function()
                        self:Close(true)
                    end, "关闭"),
                },
            }),
            UI.ScrollView({
                id = "fast_travel_scroll",
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = { bodyCol },
            }),
        },
    })

    self:OpenContent_("fast_travel", card, onClose)
end

return InteractiveNarrativeModal
