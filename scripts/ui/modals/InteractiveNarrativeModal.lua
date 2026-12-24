-- ============================================================================
-- scripts/ui/modals/InteractiveNarrativeModal.lua
-- 《如果当年》独立高交互文字叙事双载体 + 时代口袋 + 快捷通勤浮层控制器
-- 视觉升级：
--   - 载体 A ShowNegotiation：对手 480×720 动态情绪胸像 + 线索档案卡 +
--     第 3 轮纪实米纸合同（朱砂双斜红杠划除霸王条款）+ 结案火漆砸印（PopStamp）
--   - 载体 B ShowPhoneFeed & ShowEraPocket：随年代演进的「时代口袋」手机框 +
--     人物圆头像群聊气泡 + 可选「时代热搜 / 朋友圈 / 私信」时代切片 Tab（含因你而变徽章）
--   - 辅助 ShowFastTravelPanel：城市暖暗房街区通勤站牌
-- 铁律：打开必调 InputBridge:SetModalOpen(true)，关闭必恢复 false！
--       全按钮触控热区 >= 44pt，零原生 Emoji，货币统一半角 ¥。
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local MotionKit = require("ui.MotionKit")
local VectorIcons = require("ui.VectorIcons")
local PortraitCatalog = require("ui.PortraitCatalog")
local ModalStack = require("ui.ModalStack")
local Narratives = require("data.interactive_narratives")
local Era2015Data = require("data.era_2015_2035")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class StrikeAnimEntry
---@field widget ContractStrikeLine
---@field elapsed number
---@field duration number

---@class InteractiveNarrativeModal
---@field root_ SafeAreaView
---@field backdrop_ Panel
---@field slot_ Panel
---@field inputBridge_ InputBridge|nil
---@field isOpen_ boolean
---@field mode_ string|nil
---@field allowEsc_ boolean
---@field onCloseCb_ fun()|nil
---@field onPlayUiSfx_ fun(kind: string)|nil
---@field onToggleAiReply_ fun(enabled: boolean)|nil
---@field activeScroll_ ScrollView|nil
---@field pendingScrollFrames_ integer
---@field activeStrikeAnims_ StrikeAnimEntry[]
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
    self.onPlayUiSfx_ = nil
    self.onToggleAiReply_ = nil
    self.activeScroll_ = nil
    self.pendingScrollFrames_ = 0
    self.activeStrikeAnims_ = {}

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

---@param fn fun(kind: string)|nil
function InteractiveNarrativeModal:SetUiSfxCallback(fn)
    self.onPlayUiSfx_ = fn
end

---@param fn fun(enabled: boolean)|nil
function InteractiveNarrativeModal:SetAiReplyToggleCallback(fn)
    self.onToggleAiReply_ = fn
end

---@param kind string
function InteractiveNarrativeModal:PlayUiSfx_(kind)
    if type(self.onPlayUiSfx_) == "function" then
        pcall(self.onPlayUiSfx_, kind)
    end
end

---@param dt number
function InteractiveNarrativeModal:Update(dt)
    local step = tonumber(dt) or 0.0
    if self.pendingScrollFrames_ > 0 then
        self.pendingScrollFrames_ = self.pendingScrollFrames_ - 1
        if self.activeScroll_ ~= nil and type(self.activeScroll_.ScrollToBottom) == "function" then
            pcall(function()
                self.activeScroll_:ScrollToBottom()
            end)
        end
    end
    if #self.activeStrikeAnims_ > 0 and step > 0.0 then
        for i = #self.activeStrikeAnims_, 1, -1 do
            local anim = self.activeStrikeAnims_[i]
            anim.elapsed = anim.elapsed + step
            local t = math.min(1.0, anim.elapsed / math.max(0.05, anim.duration))
            anim.widget.props.progress = MotionKit.EaseOutCubic(t)
            if t >= 1.0 then
                anim.widget.props.progress = 1.0
                table.remove(self.activeStrikeAnims_, i)
            end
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
    self.activeStrikeAnims_ = {}
    self.slot_:ClearChildren()
    self.root_:SetVisible(false)
    ModalStack.GetDefault():Pop("interactive_narrative")
    if self.inputBridge_ then
        if type(self.inputBridge_.ReleaseModalLock) == "function" then
            self.inputBridge_:ReleaseModalLock("interactive_narrative")
        else
            self.inputBridge_:SetModalOpen(false)
        end
    end
    if invokeCb ~= false and type(cb) == "function" then
        cb()
    end
end

---@param mode string
---@param content Widget
---@param onClose? fun()
---@param layoutOpts? { alignRight?: boolean, backdropAlpha?: integer }
function InteractiveNarrativeModal:OpenContent_(mode, content, onClose, layoutOpts)
    local lcfg = layoutOpts or {}
    local alignRight = (lcfg.alignRight == true)
    self.slot_:ClearChildren()
    self.slot_:SetStyle({
        justifyContent = "center",
        alignItems = alignRight and "flex-end" or "center",
        paddingLeft = 16,
        paddingRight = alignRight and 18 or 16,
        paddingTop = 12,
        paddingBottom = 12,
    })
    local bgAlpha = tonumber(lcfg.backdropAlpha) or (alignRight and 104 or (COLORS.overlayBackdrop[4] or 168))
    self.backdrop_.props.backgroundColor = { 10, 8, 7, math.floor(bgAlpha) }

    self.slot_:AddChild(content)
    self.mode_ = mode
    self.onCloseCb_ = onClose
    self.allowEsc_ = true
    self.isOpen_ = true
    self.root_:SetVisible(true)
    if alignRight then
        MotionKit.EnterSlideLeft(content, { duration = 0.24, offsetX = 40 })
    else
        MotionKit.EnterModal(content, { duration = 0.24, offsetY = 14 })
    end
    ModalStack.GetDefault():Push("interactive_narrative", {
        hideHud = true,
        hideOverlay = true,
        lockInput = true,
        allowEsc = true,
        onClose = function() self:Close(true) end,
    })
    if self.inputBridge_ then
        if type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock("interactive_narrative")
        else
            self.inputBridge_:SetModalOpen(true)
        end
    end
end

--- 推导谈判对手当前立绘情绪色
---@param sincerity number
---@param pressure number
---@return string
local function resolveNegotiationMood(sincerity, pressure)
    if pressure >= 68 and sincerity < 40 then
        return "angry"
    elseif pressure >= 58 then
        return "tense"
    elseif sincerity >= 68 then
        return "warm"
    elseif sincerity <= 32 then
        return "bitter_smile"
    end
    return "determined"
end

-- ============================================================================
-- 载体 A：线索追问 × 多轮筹码拉扯谈判 + 纪实米纸合同划霸王条款盖章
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
        roundIdx = 1, -- 1..totalRounds 拉扯，totalRounds+1 纸面合同划条款盖章，totalRounds+2 盖章凭证
        sincerity = math.max(0, math.min(100, math.floor(tonumber(scenario.init_sincerity) or 50))),
        pressure = math.max(0, math.min(100, math.floor(tonumber(scenario.init_pressure) or 20))),
        termsText = HUDTheme.SafeText(scenario.init_terms or "待定条款"),
        lastReplyMood = nil,
        lastReplyQuote = nil,
        cluesFound = {},
        struckClauses = {},
        lastStruckId = nil,
        chosenIds = {},
        resultData = nil,
    }

    local cardRoot = HUDTheme.GlassPanel({
        id = "negotiationModalCard",
        width = 640,
        maxWidth = "96%",
        height = "92%",
        maxHeight = "94%",
        overflow = "hidden",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 9,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = { 242, 169, 73, 136 },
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
            phaseLabel = string.format("第 %d/%d 轮 · 纸面合同划条款盖章", totalRounds + 1, totalRounds + 1)
        else
            phaseLabel = "协议落定 · 街区即时生效"
        end

        local liveMood = resolveNegotiationMood(session.sincerity, session.pressure)
        local opponentPortrait = PortraitCatalog.CreatePortrait({
            npcId = scenario.opponent_id,
            portraitKey = scenario.portraitKey or scenario.opponent_portrait,
            name = scenario.opponent_name,
            mood = liveMood,
            mode = "bust",
            width = 66,
            height = 84,
            borderRadius = 10,
        })

        -- 1. 顶部对手胸像 + 标题与暂离钮
        local headerRow = UI.Panel({
            width = "100%",
            flexShrink = 0,
            flexDirection = "row",
            alignItems = "center",
            gap = 12,
            children = {
                opponentPortrait,
                UI.Panel({
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 4,
                    pointerEvents = "none",
                    children = {
                        UI.Panel({
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            flexWrap = "wrap",
                            children = {
                                HUDTheme.TagBadge(scenario.era_tag or "博弈谈判", "orange"),
                                HUDTheme.TagBadge(phaseLabel, session.roundIdx > totalRounds and "green" or "purple"),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = HUDTheme.SafeText(scenario.title or "关键商业谈判"),
                            fontSize = FONT_SIZE.HEADLINE,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                            width = "100%",
                            lineHeight = 1.25,
                        }),
                        HUDTheme.Text({
                            text = string.format("对手：%s（%s） · %s",
                                HUDTheme.SafeText(scenario.opponent_name or "谈判方"),
                                HUDTheme.SafeText(scenario.opponent_role or ""),
                                HUDTheme.SafeText(scenario.district_tag or "")),
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = COLORS.textSecondary,
                        }),
                    },
                }),
                HUDTheme.CloseButton("narrative_btn_close", function()
                    self:Close(true)
                end, { text = "暂离" }),
            },
        })
        cardRoot:AddChild(headerRow)

        -- 2. 双筹码进度条 + 当前条件摘要
        local sincerityColor = (session.sincerity >= 60) and COLORS.success or ((session.sincerity >= 35) and COLORS.warmAmber or COLORS.danger)
        local pressureColor = (session.pressure >= 55) and COLORS.warmOrange or COLORS.eraPurple

        local meterStrip = UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 12,
            paddingVertical = 9,
            gap = 6,
            borderRadius = 11,
            backgroundColor = COLORS.glassCard,
            borderColor = COLORS.glassBorderStrong,
            borderWidth = 1,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    gap = 14,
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
                                    trackBgColor = { 255, 244, 228, 28 },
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
                                    trackBgColor = { 255, 244, 228, 28 },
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
                    gap = 7,
                    paddingTop = 5,
                    borderTopWidth = 1,
                    borderTopColor = COLORS.glassBorder,
                    children = {
                        HUDTheme.TagBadge("当前条件", "blue"),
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

        -- 3. 中部可滚内容槽
        local bodyCol = UI.Panel({
            width = "100%",
            gap = 9,
        })

        -- 3A. 结案盖章结果凭证（纪实米纸 + 火漆砸印 PopStamp）
        if session.roundIdx >= totalRounds + 2 and type(session.resultData) == "table" then
            local res = session.resultData
            local isWalk = (res.action == "walk_away")
            local waxSeal = PortraitCatalog.CreateWaxSeal({
                size = 64,
                rotate = -10,
            })
            MotionKit.PopStamp(waxSeal, { finalRotate = -10 })

            local certPaper = HUDTheme.PaperPanel({
                width = "100%",
                overflow = "hidden",
                paddingHorizontal = 16,
                paddingVertical = 14,
                gap = 8,
                borderRadius = 12,
                borderColor = isWalk and COLORS.stampRed or COLORS.receiptLine,
                borderWidth = 2,
                children = {
                    PortraitCatalog.CreatePaperGrainOverlay(0.16),
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "flex-start",
                        justifyContent = "space-between",
                        gap = 10,
                        children = {
                            UI.Panel({
                                flexGrow = 1,
                                flexShrink = 1,
                                gap = 6,
                                children = {
                                    UI.Panel({
                                        flexDirection = "row",
                                        alignItems = "center",
                                        gap = 6,
                                        flexWrap = "wrap",
                                        children = {
                                            HUDTheme.TagBadge(isWalk and "掀桌离席" or "协议生效", isWalk and "paper_red" or "paper_green"),
                                            HUDTheme.TagBadge(string.format("划除霸王条 %d 项", #res.struckClauses), "paper_amber"),
                                        },
                                    }),
                                    HUDTheme.MultilineLabel({
                                        text = HUDTheme.SafeText(res.title),
                                        fontSize = FONT_SIZE.HEADLINE,
                                        fontWeight = "bold",
                                        fontColor = COLORS.receiptText,
                                        width = "100%",
                                    }),
                                },
                            }),
                            waxSeal,
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = HUDTheme.SafeText(res.summary),
                        fontSize = FONT_SIZE.BODY,
                        fontColor = COLORS.receiptSub,
                        width = "100%",
                        lineHeight = 1.45,
                    }),
                    UI.Panel({
                        width = "100%",
                        paddingHorizontal = 12,
                        paddingVertical = 8,
                        borderRadius = 8,
                        backgroundColor = COLORS.receiptCard,
                        borderColor = COLORS.receiptLine,
                        borderWidth = 1,
                        children = {
                            HUDTheme.MultilineLabel({
                                id = "neg_result_delta",
                                text = "实效结算：" .. HUDTheme.SafeText(res.deltaText),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = isWalk and COLORS.stampRed or COLORS.inkGreen,
                                width = "100%",
                            }),
                        },
                    }),
                },
            })
            bodyCol:AddChild(certPaper)

            cardRoot:AddChild(UI.ScrollView({
                id = "neg_result_scroll",
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = { bodyCol },
            }))

            cardRoot:AddChild(HUDTheme.ActionButton({
                id = "neg_btn_finish",
                text = "收起合同 · 回到 3D 街区",
                variant = "primary",
                onClick = function()
                    self:Close(true)
                end,
            }))
            return
        end

        -- 3B-0. 老友临行锦囊（消费 story-lead 增量字段 ally_npc_id / ally_tip）
        if session.roundIdx <= totalRounds and type(scenario.ally_tip) == "string" and scenario.ally_tip ~= "" then
            local allyAvatar = PortraitCatalog.CreatePortrait({
                npcId = scenario.ally_npc_id,
                name = "老友叮嘱",
                mode = "avatar",
                width = 34,
                height = 34,
            })
            bodyCol:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 11,
                paddingVertical = 7,
                borderRadius = 10,
                backgroundColor = { 34, 28, 20, 212 },
                borderColor = { 245, 201, 114, 92 },
                borderWidth = 1,
                flexDirection = "row",
                alignItems = "center",
                gap = 9,
                children = {
                    allyAvatar,
                    HUDTheme.MultilineLabel({
                        text = HUDTheme.SafeText(scenario.ally_tip),
                        fontSize = FONT_SIZE.CAPTION,
                        fontColor = COLORS.textGold,
                        flexGrow = 1,
                        flexShrink = 1,
                        lineHeight = 1.36,
                    }),
                },
            }))
        end

        -- 3B. 对方变脸实时反馈 + 当前轮对话气泡
        if session.lastReplyQuote ~= nil then
            bodyCol:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 12,
                paddingVertical = 9,
                gap = 4,
                borderRadius = 10,
                backgroundColor = { 46, 33, 20, 224 },
                borderColor = COLORS.warmAmber,
                borderWidth = 1,
                borderLeftWidth = 3,
                borderLeftColor = COLORS.warmOrange,
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        children = {
                            HUDTheme.TagBadge("对手变脸", "amber"),
                            HUDTheme.Text({
                                text = HUDTheme.SafeText(session.lastReplyMood or "神色微变"),
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.warmAmber,
                            }),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = "「" .. HUDTheme.SafeText(session.lastReplyQuote) .. "」",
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
                paddingHorizontal = 13,
                paddingVertical = 10,
                gap = 5,
                borderRadius = 11,
                backgroundColor = COLORS.glassCard,
                borderColor = COLORS.glassBorderStrong,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 7,
                        children = {
                            HUDTheme.TagBadge(scenario.opponent_name or "对手", scenario.opponent_tone or "amber"),
                            HUDTheme.Text({
                                text = HUDTheme.SafeText(rd.opponent_mood or "步步紧逼"),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = COLORS.textSecondary,
                            }),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = HUDTheme.SafeText(rd.opponent_quote or ""),
                        fontSize = FONT_SIZE.BODY,
                        fontColor = COLORS.text,
                        width = "100%",
                        lineHeight = 1.44,
                    }),
                },
            }))
        end

        -- 3C. 现场查证线索贴纸区
        local clues = type(scenario.clues) == "table" and scenario.clues or {}
        if #clues > 0 and session.roundIdx <= totalRounds then
            local clueSection = UI.Panel({
                width = "100%",
                gap = 6,
                children = {
                    UI.Panel({
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 5,
                        children = {
                            VectorIcons.Icon("sparkle", { size = 13, color = COLORS.techBlue }),
                            HUDTheme.Text({
                                text = "现场可查证破绽（查证后可解锁隐藏破局策略）",
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.techBlue,
                            }),
                        },
                    }),
                },
            })

            local clueBtnRow = UI.Panel({
                width = "100%",
                flexDirection = "row",
                flexWrap = "wrap",
                gap = 7,
            })

            for ci, cl in ipairs(clues) do
                local isRevealed = (session.cluesFound[cl.id] == true)
                local clueBtn = UI.Panel({
                    id = "neg_clue_" .. tostring(ci),
                    minHeight = 44,
                    paddingHorizontal = 12,
                    paddingVertical = 8,
                    gap = 6,
                    borderRadius = 10,
                    backgroundColor = isRevealed and { 22, 54, 44, 226 } or { 54, 36, 18, 232 },
                    borderColor = isRevealed and COLORS.success or COLORS.warmOrange,
                    borderWidth = isRevealed and 1 or 2,
                    flexDirection = "row",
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
                        VectorIcons.Icon(isRevealed and "check" or "sparkle", {
                            size = 13,
                            color = isRevealed and COLORS.success or COLORS.warmAmber,
                        }),
                        HUDTheme.Text({
                            text = isRevealed and ("已查证 · " .. HUDTheme.SafeText(cl.label)) or ("查证 " .. HUDTheme.SafeText(cl.label)),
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
                                HUDTheme.TagBadge("真相拆穿", "green"),
                                HUDTheme.Text({
                                    text = HUDTheme.SafeText(cl.reveal_title or "隐藏信息曝光"),
                                    fontSize = FONT_SIZE.BODY_SMALL,
                                    fontWeight = "bold",
                                    fontColor = COLORS.textGold,
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = HUDTheme.SafeText(cl.reveal_text or ""),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontColor = COLORS.text,
                            width = "100%",
                        }),
                    }
                    if traitName ~= nil and type(cl.trait_spot) == "string" and cl.trait_spot ~= "" then
                        table.insert(revKids, UI.Panel({
                            width = "100%",
                            paddingHorizontal = 9,
                            paddingVertical = 5,
                            borderRadius = 7,
                            backgroundColor = { 56, 38, 16, 224 },
                            borderColor = COLORS.warmAmber,
                            borderWidth = 1,
                            children = {
                                HUDTheme.MultilineLabel({
                                    text = string.format("特质识破 · %s：%s（施压筹码 +8）", traitName, HUDTheme.SafeText(cl.trait_spot)),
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
                        paddingHorizontal = 12,
                        paddingVertical = 8,
                        gap = 4,
                        borderRadius = 9,
                        backgroundColor = { 18, 42, 36, 224 },
                        borderColor = COLORS.success,
                        borderWidth = 1,
                        children = revKids,
                    }))
                end
            end

            bodyCol:AddChild(clueSection)
        end

        -- 3D. 第 1~2 轮筹码出牌 OR 第 3 轮纪实米纸合同划霸王条款
        if session.roundIdx <= totalRounds then
            local rd = scenario.rounds[session.roundIdx]
            local optsList = (rd and type(rd.options) == "table") and rd.options or {}
            bodyCol:AddChild(HUDTheme.Text({
                text = "选择本轮博弈策略（对手将即时变脸并重写条件）",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.warmAmber,
            }))

            for oi, opt in ipairs(optsList) do
                local lockedByClue = (type(opt.requires_clue) == "string" and opt.requires_clue ~= "" and session.cluesFound[opt.requires_clue] ~= true)
                local matchedTrait = Narratives.FindMatchingTrait(state, opt.trait_ids)
                local traitBonusLabel = matchedTrait and ("特质联动 · " .. (Narratives.TRAIT_LABELS[matchedTrait] or matchedTrait)) or nil

                local titleStr = lockedByClue and ("待查证 · " .. HUDTheme.SafeText(opt.title)) or HUDTheme.SafeText(opt.title)
                local subStr = lockedByClue and HUDTheme.SafeText(opt.lock_hint or "先查证上方破绽即可解锁此破局方案") or HUDTheme.SafeText(opt.desc or "")
                if (not lockedByClue) and traitBonusLabel ~= nil then
                    subStr = subStr .. "（" .. traitBonusLabel .. "：筹码额外增强）"
                end

                bodyCol:AddChild(HUDTheme.CardButton({
                    id = "neg_opt_" .. tostring(oi),
                    tag = lockedByClue and "线索锁定" or (traitBonusLabel and "特质破局" or (opt.tag or "策略")),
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
                            session.termsText = HUDTheme.SafeText(opt.terms_after)
                        end
                        session.lastReplyMood = opt.reply_mood
                        session.lastReplyQuote = opt.reply_quote
                        table.insert(session.chosenIds, opt.id)
                        session.roundIdx = session.roundIdx + 1
                        renderNegotiation()
                    end,
                }))
            end
        else
            -- 第 3 轮：正式纪实米纸合同审签（点击挥笔划除霸王条款，叠加朱砂手绘双斜红杠！）
            local clauses = type(scenario.strike_clauses) == "table" and scenario.strike_clauses or {}
            local struckCount = 0
            for _, cl in ipairs(clauses) do
                if session.struckClauses[cl.id] == true then
                    struckCount = struckCount + 1
                end
            end
            local combined = session.sincerity + session.pressure + struckCount * 12
            local gradeText = (combined >= 120) and "极佳条款（高回报 + 零后患）"
                or ((combined >= 80) and "稳妥成交（风险可控）" or "条款偏苛（建议划除霸王项）")

            local contractPaper = HUDTheme.PaperPanel({
                width = "100%",
                overflow = "hidden",
                paddingHorizontal = 14,
                paddingVertical = 12,
                gap = 8,
                borderRadius = 12,
                borderColor = COLORS.receiptLine,
                borderWidth = 2,
                children = {
                    PortraitCatalog.CreatePaperGrainOverlay(0.15),
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        gap = 6,
                        children = {
                            HUDTheme.TagBadge("合同终审 · 挥笔划除霸王条款", "paper_red"),
                            HUDTheme.Text({
                                text = gradeText,
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.inkGold,
                            }),
                        },
                    }),
                    HUDTheme.MultilineLabel({
                        text = "点击下方红色苛刻条款即可挥笔划除（筹码达标或触发特质可零损耗划除）：",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontColor = COLORS.receiptSub,
                        width = "100%",
                    }),
                },
            })

            for ci, cl in ipairs(clauses) do
                local isStruck = (session.struckClauses[cl.id] == true)
                local freeTrait = Narratives.FindMatchingTrait(state, cl.free_traits)
                local freeLabel = freeTrait and ("特质免损划除：" .. (Narratives.TRAIT_LABELS[freeTrait] or freeTrait)) or nil
                local reqMet = (freeTrait ~= nil)
                    or (type(cl.pressure_req) == "number" and session.pressure >= cl.pressure_req)
                    or (type(cl.sincerity_req) == "number" and session.sincerity >= cl.sincerity_req)

                local costDisplay = freeLabel or (reqMet and "当前筹码达标 · 可无损划除" or HUDTheme.SafeText(cl.cost_hint or "消耗少量筹码划除"))

                ---@type Widget[]
                local titleRowKids = {
                    HUDTheme.TagBadge(isStruck and "已划除" or "霸王条", isStruck and "paper_green" or "paper_red"),
                    HUDTheme.MultilineLabel({
                        text = isStruck and ("已划掉 · " .. HUDTheme.SafeWrapText(cl.title, 22)) or HUDTheme.SafeWrapText(cl.title, 24),
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = isStruck and COLORS.receiptMuted or COLORS.receiptText,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                }
                if isStruck then
                    local isJustStruck = (session.lastStruckId == cl.id) and (not MotionKit.IsFastMode(false))
                    local strikeWidget = VectorIcons.ContractStrikeLine({
                        color = COLORS.stampRed,
                        progress = isJustStruck and 0.02 or 1.0,
                    })
                    -- 朱砂红杠精准挂载在霸王条款标题行内，绝不误划下方绿色「安全收益」文字！
                    table.insert(titleRowKids, strikeWidget)
                    if isJustStruck then
                        table.insert(self.activeStrikeAnims_, {
                            widget = strikeWidget,
                            elapsed = 0.0,
                            duration = 0.25,
                        })
                    end
                end

                local benefitRaw = isStruck
                    and ("安全收益：" .. tostring(cl.benefit_text or ""))
                    or (costDisplay .. " -> " .. tostring(cl.benefit_text or ""))
                ---@type Widget[]
                local clKids = {
                    UI.Panel({
                        width = "100%",
                        paddingRight = isStruck and 86 or 0,
                        paddingVertical = 2,
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 6,
                        pointerEvents = "none",
                        children = titleRowKids,
                    }),
                    UI.Panel({
                        width = "100%",
                        paddingRight = isStruck and 86 or 0,
                        pointerEvents = "none",
                        children = {
                            HUDTheme.MultilineLabel({
                                -- 传入 28 列避头尾折行，彻底根治末尾孤立 "!" 换行
                                text = HUDTheme.SafeWrapText(benefitRaw, 28),
                                fontSize = FONT_SIZE.CAPTION,
                                fontColor = isStruck and COLORS.inkGreen or COLORS.receiptSub,
                                width = "100%",
                                pointerEvents = "none",
                            }),
                        },
                    }),
                }
                if isStruck then
                    local isJustStruck = (session.lastStruckId == cl.id) and (not MotionKit.IsFastMode(false))
                    local miniSeal = UI.Panel({
                        position = "absolute",
                        right = 10,
                        top = 6,
                        paddingHorizontal = 7,
                        paddingVertical = 2,
                        borderRadius = 5,
                        rotate = -10,
                        backgroundColor = COLORS.stampRedSoft,
                        borderColor = COLORS.stampRed,
                        borderWidth = 1,
                        pointerEvents = "none",
                        children = {
                            HUDTheme.Text({
                                text = "已划除",
                                fontSize = FONT_SIZE.TINY,
                                fontWeight = "bold",
                                fontColor = COLORS.stampRed,
                            }),
                        },
                    })
                    if isJustStruck then
                        MotionKit.PopStamp(miniSeal, { finalRotate = -10 })
                    end
                    table.insert(clKids, miniSeal)
                end

                contractPaper:AddChild(UI.Panel({
                    id = "neg_clause_" .. tostring(ci),
                    width = "100%",
                    minHeight = 56,
                    paddingHorizontal = 12,
                    paddingVertical = 9,
                    gap = 4,
                    borderRadius = 9,
                    backgroundColor = isStruck and { 226, 232, 218, 255 } or { 250, 234, 224, 255 },
                    borderColor = isStruck and COLORS.inkGreen or COLORS.stampRed,
                    borderWidth = isStruck and 1 or 2,
                    pointerEvents = "auto",
                    onClick = function()
                        local nextVal = not isStruck
                        session.struckClauses[cl.id] = nextVal
                        session.lastStruckId = nextVal and cl.id or nil
                        if nextVal then
                            if type(scenario.onStrikeSfx) == "function" then
                                pcall(scenario.onStrikeSfx, cl.id)
                            else
                                self:PlayUiSfx_("red_strike")
                            end
                        else
                            self:PlayUiSfx_("ui_tick")
                        end
                        renderNegotiation()
                    end,
                    children = clKids,
                }))
            end
            session.lastStruckId = nil

            bodyCol:AddChild(contractPaper)
        end

        cardRoot:AddChild(UI.ScrollView({
            id = "neg_body_scroll",
            width = "100%",
            flexGrow = 1,
            flexShrink = 1,
            flexBasis = 0,
            minHeight = 0,
            scrollY = true,
            showScrollbar = true,
            children = { bodyCol },
        }))

        -- 4. 第 3 轮底部签字盖章 / 掀桌离席行
        if session.roundIdx == totalRounds + 1 then
            cardRoot:AddChild(UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                gap = 8,
                children = {
                    HUDTheme.ActionButton({
                        id = "neg_btn_stamp",
                        text = "落笔盖章成交",
                        subText = "按当前条款与划除项生效",
                        variant = "primary",
                        flexGrow = 2,
                        onClick = function()
                            self:PlayUiSfx_("wax_seal")
                            finalizeNegotiation("stamp")
                        end,
                    }),
                    HUDTheme.ActionButton({
                        id = "neg_btn_walkaway",
                        text = "掀桌离席",
                        subText = "保全底线与本金",
                        variant = "danger",
                        flexGrow = 1,
                        onClick = function()
                            finalizeNegotiation("walk_away")
                        end,
                    }),
                },
            }))
        end
    end

    renderNegotiation()
    self:OpenContent_("negotiation", cardRoot, onClose)
end

-- ============================================================================
-- 载体 B：随年代换皮的「时代口袋」手机（群聊互动 + 时代切片热搜/朋友圈/私信）
-- ============================================================================

--- 构造单条时代切片动态卡片（支持 story-lead EraSliceFeedItem 协议）
---@param item table
---@param onReplySlice? fun(item: table, opt: table)
---@return Panel
local function buildEraSliceCard(item, onReplySlice)
    local kindLabel = "时代动态"
    local kindTone = "amber"
    if item.kind == "news" then
        kindLabel = "时代热搜"
        kindTone = "red"
    elseif item.kind == "moments" then
        kindLabel = "朋友圈"
        kindTone = "green"
    elseif item.kind == "sms" then
        kindLabel = "私信短信"
        kindTone = "blue"
    elseif item.kind == "street_whisper" then
        kindLabel = "街巷传闻"
        kindTone = "purple"
    elseif item.kind == "group_chat" then
        kindLabel = "群聊速递"
        kindTone = "orange"
    end

    ---@type Widget[]
    local tagRow = {
        HUDTheme.TagBadge(kindLabel, kindTone),
    }
    if type(item.callbackFlag) == "string" and item.callbackFlag ~= "" then
        table.insert(tagRow, HUDTheme.TagBadge("因你而变", "amber"))
    end
    table.insert(tagRow, UI.Spacer())
    table.insert(tagRow, HUDTheme.Text({
        text = HUDTheme.SafeText(item.timestamp or (item.eraYear and (tostring(item.eraYear) .. "年") or "刚刚")),
        fontSize = FONT_SIZE.TINY,
        fontColor = COLORS.textMuted,
    }))

    local avatar = PortraitCatalog.CreatePortrait({
        npcId = item.authorId,
        name = item.authorName or "街区消息",
        mode = "avatar",
        width = 34,
        height = 34,
    })

    ---@type Widget[]
    local kids = {
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 6,
            children = tagRow,
        }),
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 8,
            children = {
                avatar,
                UI.Panel({
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 2,
                    children = {
                        HUDTheme.Text({
                            text = HUDTheme.SafeText(item.authorName or "南门时代报"),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                        }),
                        HUDTheme.MultilineLabel({
                            text = HUDTheme.SafeText(item.title or ""),
                            fontSize = FONT_SIZE.SUBTITLE,
                            fontWeight = "bold",
                            fontColor = COLORS.text,
                            width = "100%",
                            visible = (type(item.title) == "string" and item.title ~= ""),
                        }),
                    },
                }),
            },
        }),
        HUDTheme.MultilineLabel({
            text = HUDTheme.SafeText(item.content or ""),
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.textSecondary,
            width = "100%",
            lineHeight = 1.42,
        }),
    }

    -- 附带评论区
    local comments = type(item.comments) == "table" and item.comments or {}
    if #comments > 0 then
        ---@type Widget[]
        local cmtRows = {}
        for _, cm in ipairs(comments) do
            table.insert(cmtRows, HUDTheme.MultilineLabel({
                text = string.format("%s：%s", HUDTheme.SafeText(cm.author or "网友"), HUDTheme.SafeText(cm.text or "")),
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.textSecondary,
                width = "100%",
            }))
        end
        table.insert(kids, UI.Panel({
            width = "100%",
            paddingHorizontal = 10,
            paddingVertical = 6,
            gap = 3,
            borderRadius = 8,
            backgroundColor = { 18, 15, 13, 180 },
            borderColor = COLORS.glassBorder,
            borderWidth = 1,
            children = cmtRows,
        }))
    end

    -- 可选轻回复按钮
    local replyOpts = type(item.replyOptions) == "table" and item.replyOptions or {}
    if #replyOpts > 0 and item.replied ~= true then
        local repHost = UI.Panel({
            width = "100%",
            flexDirection = "row",
            flexWrap = "wrap",
            gap = 6,
            paddingTop = 2,
        })
        for idx, ro in ipairs(replyOpts) do
            repHost:AddChild(UI.Panel({
                id = "slice_reply_" .. tostring(item.id or "x") .. "_" .. tostring(idx),
                minHeight = 44,
                paddingHorizontal = 11,
                paddingVertical = 6,
                borderRadius = 8,
                backgroundColor = COLORS.warmOrangeSoft,
                borderColor = COLORS.warmOrange,
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "auto",
                onClick = function()
                    item.replied = true
                    repHost:ClearChildren()
                    repHost:AddChild(HUDTheme.TagBadge("已回复 · " .. HUDTheme.SafeText(ro.label or ""), "green"))
                    if type(onReplySlice) == "function" then
                        onReplySlice(item, ro)
                    end
                end,
                children = {
                    HUDTheme.Text({
                        text = HUDTheme.SafeText(ro.label or "回复"),
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        pointerEvents = "none",
                    }),
                },
            }))
        end
        table.insert(kids, repHost)
    end

    return UI.Panel({
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 10,
        gap = 6,
        borderRadius = 11,
        backgroundColor = COLORS.glassCard,
        borderColor = (type(item.callbackFlag) == "string" and item.callbackFlag ~= "") and COLORS.warmAmber or COLORS.glassBorderStrong,
        borderWidth = 1,
        children = kids,
    })
end

--- 4 年代统一单骨架右滑手机顶栏配色与信号 Token（2015 4G 暖绿微讯 → 2018 4G+ 珊瑚热搜 → 2020 社区接龙橙 → 2023+ 5G 冰青 AI 终端）
---@param year integer
---@return { signalText: string, appBadge: string, badgeTone: string, headerBg: RGBAColor, borderCol: RGBAColor, accent: RGBAColor, isAiEra: boolean }
local function resolveEraPhoneChrome(year)
    if year >= 2023 then
        return {
            signalText = string.format("%d · 5G · 灵犀 AI 终端", year),
            appBadge = "AI 终端",
            badgeTone = "blue",
            headerBg = { 12, 32, 42, 246 },
            borderCol = { 62, 212, 232, 196 },
            accent = { 62, 212, 232, 255 },
            isAiEra = true,
        }
    elseif year >= 2020 then
        return {
            signalText = string.format("%d · 4G+ · 社区保供接龙", year),
            appBadge = "社区接龙",
            badgeTone = "orange",
            headerBg = { 48, 26, 16, 246 },
            borderCol = { 242, 152, 68, 186 },
            accent = { 242, 169, 73, 255 },
            isAiEra = false,
        }
    elseif year >= 2018 then
        return {
            signalText = string.format("%d · 4G+ · 同城热搜榜", year),
            appBadge = "热搜现场",
            badgeTone = "coral",
            headerBg = { 46, 18, 28, 246 },
            borderCol = { 236, 98, 114, 186 },
            accent = { 236, 98, 114, 255 },
            isAiEra = false,
        }
    end
    return {
        signalText = string.format("%d · 4G · 微讯 6.2", year),
        appBadge = "微讯群聊",
        badgeTone = "green",
        headerBg = { 18, 38, 30, 246 },
        borderCol = { 59, 209, 154, 176 },
        accent = { 59, 209, 154, 255 },
        isAiEra = false,
    }
end

--- 构造 2023+ 极具诱惑力的「AI 自动替回深夜消息」开关条（phone_toggle_ai_reply）
---@param state table|nil
---@param onToggle fun(enabled: boolean)|nil
---@param sfxFn fun(kind: string)
---@return Panel
local function buildAiAutoReplyToggleBar(state, onToggle, sfxFn)
    local aiData = (type(state) == "table" and type(state.ai_reply) == "table") and state.ai_reply or nil
    local isOn = (aiData ~= nil and aiData.enabled == true)
    local sentCnt = (aiData ~= nil) and math.floor(tonumber(aiData.count) or 0) or 0

    local statusPillLbl = HUDTheme.Text({
        text = isOn and "已开启" or "未开启",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = isOn and { 12, 24, 30, 255 } or COLORS.textSecondary,
        pointerEvents = "none",
    })
    local statusPill = UI.Panel({
        paddingHorizontal = 9,
        paddingVertical = 4,
        borderRadius = 999,
        backgroundColor = isOn and { 62, 212, 232, 255 } or { 36, 44, 52, 230 },
        borderColor = isOn and { 142, 240, 252, 255 } or COLORS.glassBorderStrong,
        borderWidth = 1,
        flexShrink = 0,
        pointerEvents = "none",
        children = { statusPillLbl },
    })
    local subLbl = HUDTheme.MultilineLabel({
        text = isOn
            and (sentCnt > 0
                and string.format("省 20%% 体力消耗 · 已自动秒回 %d 条亲友来信", sentCnt)
                or "开启省 20% 体力消耗 · 亲友消息自动秒回")
            or "开启省 20% 体力消耗 · 亲友消息自动秒回",
        fontSize = FONT_SIZE.CAPTION,
        fontColor = isOn and { 148, 236, 248, 255 } or COLORS.textSecondary,
        width = "100%",
        lineHeight = 1.24,
        pointerEvents = "none",
    })
    local glowBar = nil ---@type Panel|nil
    glowBar = UI.Panel({
        id = "phone_toggle_ai_reply",
        width = "100%",
        minHeight = 52,
        paddingHorizontal = 11,
        paddingVertical = 7,
        gap = 8,
        borderRadius = 11,
        backgroundColor = isOn and { 14, 44, 56, 242 } or { 20, 28, 36, 224 },
        borderColor = isOn and { 62, 212, 232, 245 } or { 62, 212, 232, 108 },
        borderWidth = isOn and 2 or 1,
        flexDirection = "row",
        alignItems = "center",
        pointerEvents = "auto",
        onClick = function()
            isOn = not isOn
            sfxFn("ui_tick")
            if type(onToggle) == "function" then
                onToggle(isOn)
            elseif type(state) == "table" then
                if type(state.ai_reply) ~= "table" then
                    state.ai_reply = { enabled = isOn, count = 0, targets = {}, samples = {} }
                else
                    state.ai_reply.enabled = isOn
                end
            end
            statusPillLbl:SetText(isOn and "已开启" or "未开启")
            statusPillLbl.props.fontColor = isOn and { 12, 24, 30, 255 } or COLORS.textSecondary
            statusPill.props.backgroundColor = isOn and { 62, 212, 232, 255 } or { 36, 44, 52, 230 }
            statusPill.props.borderColor = isOn and { 142, 240, 252, 255 } or COLORS.glassBorderStrong
            subLbl:SetText(isOn
                and (sentCnt > 0
                    and string.format("省 20%% 体力消耗 · 已自动秒回 %d 条亲友来信", sentCnt)
                    or "开启省 20% 体力消耗 · 亲友消息自动秒回")
                or "开启省 20% 体力消耗 · 亲友消息自动秒回")
            subLbl.props.fontColor = isOn and { 148, 236, 248, 255 } or COLORS.textSecondary
            if glowBar ~= nil then
                glowBar.props.backgroundColor = isOn and { 14, 44, 56, 242 } or { 20, 28, 36, 224 }
                glowBar.props.borderColor = isOn and { 62, 212, 232, 245 } or { 62, 212, 232, 108 }
                glowBar.props.borderWidth = isOn and 2 or 1
                if isOn then
                    MotionKit.PulseSubtle(glowBar, 0.88, 1.0, 2.0)
                end
            end
        end,
        children = {
            VectorIcons.Icon("bolt", { size = 16, color = { 62, 212, 232, 255 } }),
            UI.Panel({
                flexGrow = 1,
                flexShrink = 1,
                gap = 2,
                pointerEvents = "none",
                children = {
                    HUDTheme.Text({
                        text = "AI 自动替回深夜消息",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = { 188, 246, 255, 255 },
                    }),
                    subLbl,
                },
            }),
            statusPill,
        },
    })
    if isOn then
        MotionKit.PulseSubtle(glowBar, 0.88, 1.0, 2.0)
    end
    return glowBar
end

---@param feed table
---@param state table|nil
---@param onComplete? fun(result: table)
---@param onClose? fun()
function InteractiveNarrativeModal:ShowPhoneFeed(feed, state, onComplete, onClose)
    if type(feed) ~= "table" then
        return
    end

    local year = math.floor(tonumber(state and state.year) or tonumber(feed.eraYear) or 2015)
    local chrome = resolveEraPhoneChrome(year)
    local skinKey = feed.skin
    if type(skinKey) ~= "string" or skinKey == "" then
        if type(Era2015Data) == "table" and type(Era2015Data.getYearProfile) == "function" then
            local okP, prof = pcall(Era2015Data.getYearProfile, year)
            if okP and type(prof) == "table" and type(prof.social_skin) == "string" then
                skinKey = prof.social_skin
            end
        end
    end
    local skin = Narratives.GetSkinMeta(skinKey or year)

    local replied = false
    local pendingNegId = nil
    local sliceItems = type(feed.sliceItems) == "table" and feed.sliceItems or {}
    local hasSlices = #sliceItems > 0

    local messagesList = UI.Panel({
        id = "phone_feed_messages",
        width = "100%",
        gap = 8,
        paddingRight = 4,
    })

    ---@param msg { sender: string, sender_id?: string, avatar_tag?: string, avatar_tone?: string, time?: string, text: string }
    ---@param isSelf boolean
    ---@param widgetId? string
    ---@return Panel
    local function buildChatBubble(msg, isSelf, widgetId)
        local bg = isSelf and skin.self_bubble_bg or skin.other_bubble_bg
        local border = isSelf and skin.header_border or COLORS.glassBorder
        local senderName = HUDTheme.SafeText(msg.sender or (isSelf and "你" or "群友"))

        local bubbleCard = UI.Panel({
            flexGrow = isSelf and 0 or 1,
            flexShrink = 1,
            width = isSelf and "86%" or nil,
            paddingHorizontal = 12,
            paddingVertical = 8,
            gap = 4,
            borderRadius = 12,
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
                        HUDTheme.TagBadge(msg.avatar_tag or (isSelf and "你" or "群友"), msg.avatar_tone or (isSelf and "orange" or skin.badge_tone)),
                        HUDTheme.Text({
                            text = senderName,
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = isSelf and COLORS.textGold or skin.accent,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                        HUDTheme.Text({
                            text = HUDTheme.SafeText(msg.time or "刚刚"),
                            fontSize = FONT_SIZE.TINY,
                            fontColor = COLORS.textMuted,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(msg.text or ""),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.text,
                    width = "100%",
                    lineHeight = 1.4,
                }),
            },
        })

        if isSelf then
            return UI.Panel({
                id = widgetId,
                width = "100%",
                alignItems = "flex-end",
                children = { bubbleCard },
            })
        end

        local npcAvatar = PortraitCatalog.CreatePortrait({
            npcId = msg.sender_id,
            name = senderName,
            mode = "avatar",
            width = 32,
            height = 32,
        })
        return UI.Panel({
            id = widgetId,
            width = "100%",
            flexDirection = "row",
            alignItems = "flex-start",
            gap = 8,
            children = { npcAvatar, bubbleCard },
        })
    end

    local initMsgs = type(feed.messages) == "table" and feed.messages or {}
    for i, m in ipairs(initMsgs) do
        messagesList:AddChild(buildChatBubble(m, false, "phone_msg_init_" .. tostring(i)))
    end

    local footerArea = UI.Panel({
        id = "phone_footer_area",
        width = "100%",
        gap = 6,
    })

    local chatTabContent = UI.Panel({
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

    local sliceTabContent = UI.Panel({
        id = "phone_slice_content",
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 10,
        gap = 8,
        visible = false,
    })
    for _, si in ipairs(sliceItems) do
        sliceTabContent:AddChild(buildEraSliceCard(si, feed.onReplySlice))
    end

    local scrollWrap = UI.Panel({
        width = "100%",
        children = { chatTabContent, sliceTabContent },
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
        children = { scrollWrap },
    })
    self.activeScroll_ = feedScroll

    local replies = type(feed.replies) == "table" and feed.replies or {}

    local function handlePickReply(rep)
        if replied then
            return
        end
        replied = true
        pendingNegId = rep.unlock_negotiation_id

        messagesList:AddChild(buildChatBubble({
            sender = "你",
            avatar_tag = rep.style_tag or "你",
            avatar_tone = rep.style_tone or "orange",
            time = "刚刚",
            text = tostring(rep.player_text or rep.label or ""),
        }, true, "phone_msg_player"))

        local reacts = type(rep.reactions) == "table" and rep.reactions or {}
        for ri, rMsg in ipairs(reacts) do
            messagesList:AddChild(buildChatBubble({
                sender = rMsg.sender,
                sender_id = rMsg.sender_id,
                avatar_tag = rMsg.avatar_tag,
                avatar_tone = rMsg.avatar_tone or skin.badge_tone,
                time = "刚刚",
                text = rMsg.text,
            }, false, "phone_msg_react_" .. tostring(ri)))
        end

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

        local outcomeLine = HUDTheme.SafeText(rep.outcome_summary or "")
        if hasBonusTrait and type(rep.trait_bonus_text) == "string" and rep.trait_bonus_text ~= "" then
            outcomeLine = outcomeLine .. " " .. HUDTheme.SafeText(rep.trait_bonus_text)
        end
        messagesList:AddChild(UI.Panel({
            id = "phone_outcome_banner",
            width = "100%",
            paddingHorizontal = 12,
            paddingVertical = 9,
            gap = 4,
            borderRadius = 10,
            backgroundColor = { 20, 48, 40, 232 },
            borderColor = COLORS.success,
            borderWidth = 1,
            children = {
                HUDTheme.Text({
                    text = "街区舆情已生效 · " .. HUDTheme.SafeText(deltaText),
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

        if type(onComplete) == "function" then
            onComplete({
                feedId = feed.id,
                replyId = rep.id,
                deltaText = deltaText,
                floatText = floatText,
                unlockNegotiationId = pendingNegId,
            })
        end

        footerArea:ClearChildren()
        local btnRow = UI.Panel({
            width = "100%",
            flexDirection = "row",
            gap = 8,
        })
        if type(pendingNegId) == "string" and pendingNegId ~= "" then
            local nextScenario = Narratives.GetNegotiationById(pendingNegId)
            if nextScenario ~= nil then
                btnRow:AddChild(HUDTheme.ActionButton({
                    id = "phone_btn_open_negotiation",
                    text = "赴约拆解条款",
                    subText = "进入多轮谈判",
                    variant = "primary",
                    flexGrow = 1,
                    onClick = function()
                        self:ShowNegotiation(nextScenario, state, onComplete, onClose)
                    end,
                }))
            end
        end
        btnRow:AddChild(HUDTheme.ActionButton({
            id = "phone_btn_close",
            text = "收起手机 · 回到 3D 街区",
            variant = "secondary",
            flexGrow = 1,
            onClick = function()
                self:Close(true)
            end,
        }))
        footerArea:AddChild(btnRow)

        self.pendingScrollFrames_ = 2
    end

    if #replies > 0 then
        footerArea:AddChild(HUDTheme.Text({
            text = "挑选你的发言语气（发送后实时刷出群友反响）",
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = skin.accent,
        }))
        for ri, rep in ipairs(replies) do
            local hasBonus = (type(rep.req_trait) == "string" and rep.req_trait ~= "" and Narratives.PlayerHasTraitOrBg(state, rep.req_trait))
            local subHint = hasBonus and HUDTheme.SafeText(rep.trait_bonus_text or "特质联动加成已激活")
                or ("拟回复：「" .. HUDTheme.SafeText(rep.player_text or "") .. "」")
            footerArea:AddChild(HUDTheme.CardButton({
                id = "phone_reply_" .. tostring(ri),
                tag = rep.style_tag or "回复",
                tagTone = hasBonus and "amber" or (rep.style_tone or "blue"),
                title = HUDTheme.SafeText(rep.label or "发送消息"),
                subtitle = subHint,
                badgeRight = hasBonus and "特质+" or "发送",
                accent = hasBonus and "amber" or (rep.style_tone == "orange" and "orange" or "blue"),
                onClick = function()
                    handlePickReply(rep)
                end,
            }))
        end
    else
        footerArea:AddChild(HUDTheme.ActionButton({
            id = "phone_btn_close",
            text = "收起手机 · 回到 3D 街区",
            variant = "secondary",
            onClick = function()
                self:Close(true)
            end,
        }))
    end

    -- 可选顶部「时代口袋」Tab 切换栏（单骨架右滑手机 + 分年代顶栏信号/色系 Token）
    ---@type Widget[]
    local phoneChildren = {
        -- 手机顶部状态栏 + 渠道头栏
        UI.Panel({
            id = "phoneFeedHeader",
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 13,
            paddingVertical = 8,
            gap = 4,
            backgroundColor = chrome.headerBg,
            borderBottomWidth = 1,
            borderBottomColor = chrome.borderCol,
            children = {
                -- 精致听筒胶囊条
                UI.Panel({
                    width = "100%",
                    alignItems = "center",
                    paddingBottom = 2,
                    pointerEvents = "none",
                    children = {
                        UI.Panel({
                            width = 44,
                            height = 4,
                            borderRadius = 2,
                            backgroundColor = { 255, 255, 255, 68 },
                        }),
                    },
                }),
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    children = {
                        HUDTheme.Text({
                            text = chrome.signalText,
                            fontSize = FONT_SIZE.TINY,
                            fontWeight = "bold",
                            fontColor = chrome.accent,
                        }),
                        HUDTheme.TagBadge(chrome.appBadge, chrome.badgeTone),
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
                                    text = HUDTheme.SafeText(feed.channel_title or "时代群聊"),
                                    fontSize = FONT_SIZE.SUBTITLE,
                                    fontWeight = "bold",
                                    fontColor = COLORS.text,
                                }),
                                HUDTheme.Text({
                                    text = HUDTheme.SafeText(feed.channel_subtitle or ""),
                                    fontSize = FONT_SIZE.CAPTION,
                                    fontColor = COLORS.textSecondary,
                                }),
                            },
                        }),
                        HUDTheme.CloseButton("narrative_btn_close", function()
                            self:Close(true)
                        end, { text = "收起" }),
                    },
                }),
            },
        }),
    }

    if chrome.isAiEra or feed.showAiToggle == true then
        table.insert(phoneChildren, UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 10,
            paddingTop = 7,
            children = {
                buildAiAutoReplyToggleBar(state, feed.onToggleAiReply or self.onToggleAiReply_, function(k) self:PlayUiSfx_(k) end),
            },
        }))
    end

    if hasSlices then
        local chatTabLbl = HUDTheme.Text({ text = "当前群聊", fontSize = FONT_SIZE.BODY_SMALL, fontWeight = "bold", fontColor = COLORS.textGold, pointerEvents = "none" })
        local sliceTabLbl = HUDTheme.Text({ text = string.format("时代热搜 (%d)", #sliceItems), fontSize = FONT_SIZE.BODY_SMALL, fontWeight = "bold", fontColor = COLORS.textSecondary, pointerEvents = "none" })
        local chatTabBtn ---@type Panel|nil
        local sliceTabBtn ---@type Panel|nil
        local function switchPhoneTab(which)
            local isChat = (which == "chat")
            chatTabContent:SetVisible(isChat)
            sliceTabContent:SetVisible(not isChat)
            if chatTabBtn ~= nil then
                chatTabBtn.props.backgroundColor = isChat and COLORS.warmOrangeSoft or COLORS.glassCard
                chatTabBtn.props.borderColor = isChat and COLORS.warmOrange or COLORS.glassBorder
            end
            chatTabLbl.props.fontColor = isChat and COLORS.textGold or COLORS.textSecondary
            if sliceTabBtn ~= nil then
                sliceTabBtn.props.backgroundColor = (not isChat) and COLORS.warmOrangeSoft or COLORS.glassCard
                sliceTabBtn.props.borderColor = (not isChat) and COLORS.warmOrange or COLORS.glassBorder
            end
            sliceTabLbl.props.fontColor = (not isChat) and COLORS.textGold or COLORS.textSecondary
        end
        chatTabBtn = UI.Panel({
            id = "phone_tab_chat",
            flexGrow = 1,
            flexBasis = 0,
            minHeight = 44,
            borderRadius = 9,
            backgroundColor = COLORS.warmOrangeSoft,
            borderColor = COLORS.warmOrange,
            borderWidth = 1,
            justifyContent = "center",
            alignItems = "center",
            pointerEvents = "auto",
            onClick = function() switchPhoneTab("chat") end,
            children = { chatTabLbl },
        })
        sliceTabBtn = UI.Panel({
            id = "phone_tab_slices",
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
            onClick = function() switchPhoneTab("slices") end,
            children = { sliceTabLbl },
        })
        table.insert(phoneChildren, UI.Panel({
            width = "100%",
            flexShrink = 0,
            flexDirection = "row",
            gap = 6,
            paddingHorizontal = 12,
            paddingTop = 8,
            children = { chatTabBtn, sliceTabBtn },
        }))
    end

    table.insert(phoneChildren, feedScroll)
    -- 底部手机手势导航横条
    table.insert(phoneChildren, UI.Panel({
        width = "100%",
        flexShrink = 0,
        alignItems = "center",
        paddingVertical = 5,
        pointerEvents = "none",
        children = {
            UI.Panel({
                width = 84,
                height = 4,
                borderRadius = 2,
                backgroundColor = { 255, 255, 255, 52 },
            }),
        },
    }))

    local phoneCard = UI.Panel({
        id = "phoneFeedCard",
        width = 352,
        maxWidth = "92%",
        height = "94%",
        maxHeight = "95%",
        borderRadius = 26,
        overflow = "hidden",
        backgroundColor = { 16, 14, 13, 246 },
        borderColor = chrome.borderCol,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = phoneChildren,
    })

    self:OpenContent_("phone_feed", phoneCard, onClose, { alignRight = true, backdropAlpha = 104 })
end

--- 单骨架右滑年代手机「时代口袋」（宽 348dp 右滑抽屉 + 左侧透出微暗 3D 夜市 + 2023+ AI 自动替回开关）
---@param payload { eraYear?: integer, title?: string, subtitle?: string, items?: table[], showAiToggle?: boolean, onToggleAiReply?: fun(enabled: boolean), onReplySlice?: fun(item: table, opt: table) }
---@param state table|nil
---@param onClose? fun()
function InteractiveNarrativeModal:ShowEraPocket(payload, state, onClose)
    local p = payload or {}
    local year = math.floor(tonumber(p.eraYear) or tonumber(state and state.year) or 2015)
    local chrome = resolveEraPhoneChrome(year)
    local items = type(p.items) == "table" and p.items or {}

    local listHost = UI.Panel({
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 10,
        gap = 8,
    })

    local activeFilter = "all"
    ---@type table<string, Panel>
    local filterBtns = {}
    ---@type table<string, Label>
    local filterLbls = {}

    local function renderList(filterKey)
        activeFilter = filterKey
        for k, b in pairs(filterBtns) do
            local act = (k == activeFilter)
            b.props.backgroundColor = act and COLORS.warmOrangeSoft or COLORS.glassCard
            b.props.borderColor = act and COLORS.warmOrange or COLORS.glassBorder
            if filterLbls[k] then
                filterLbls[k].props.fontColor = act and COLORS.textGold or COLORS.textSecondary
            end
        end
        listHost:ClearChildren()
        local shown = 0
        for _, it in ipairs(items) do
            local match = (filterKey == "all")
                or (filterKey == "news" and (it.kind == "news" or it.kind == "street_whisper"))
                or (filterKey == "social" and (it.kind == "moments" or it.kind == "group_chat" or it.kind == "sms"))
            if match then
                shown = shown + 1
                listHost:AddChild(buildEraSliceCard(it, p.onReplySlice))
            end
        end
        if shown == 0 then
            listHost:AddChild(HUDTheme.MultilineLabel({
                text = "这一年风平浪静，街区暂未刷出新的时代切片动态。",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.textSecondary,
                width = "100%",
            }))
        end
    end

    local filterDefs = {
        { id = "all", label = "全部动态" },
        { id = "news", label = "时代热搜" },
        { id = "social", label = "朋友圈与私信" },
    }
    ---@type Widget[]
    local tabBar = {}
    for _, fd in ipairs(filterDefs) do
        local lbl = HUDTheme.Text({ text = fd.label, fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.textSecondary, pointerEvents = "none" })
        local btn = UI.Panel({
            id = "pocket_tab_" .. fd.id,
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
            onClick = function() renderList(fd.id) end,
            children = { lbl },
        })
        filterBtns[fd.id] = btn
        filterLbls[fd.id] = lbl
        table.insert(tabBar, btn)
    end
    renderList("all")

    ---@type Widget[]
    local pocketKids = {
        UI.Panel({
            id = "phoneFeedHeader",
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 13,
            paddingVertical = 8,
            gap = 4,
            backgroundColor = chrome.headerBg,
            borderBottomWidth = 1,
            borderBottomColor = chrome.borderCol,
            children = {
                UI.Panel({
                    width = "100%",
                    alignItems = "center",
                    paddingBottom = 2,
                    pointerEvents = "none",
                    children = {
                        UI.Panel({
                            width = 44,
                            height = 4,
                            borderRadius = 2,
                            backgroundColor = { 255, 255, 255, 68 },
                        }),
                    },
                }),
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    children = {
                        HUDTheme.Text({
                            text = chrome.signalText,
                            fontSize = FONT_SIZE.TINY,
                            fontWeight = "bold",
                            fontColor = chrome.accent,
                        }),
                        HUDTheme.TagBadge(chrome.appBadge, chrome.badgeTone),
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
                                    text = HUDTheme.SafeText(p.title or string.format("%d · 时代口袋", year)),
                                    fontSize = FONT_SIZE.SUBTITLE,
                                    fontWeight = "bold",
                                    fontColor = COLORS.text,
                                }),
                                HUDTheme.Text({
                                    text = HUDTheme.SafeText(p.subtitle or "热搜头条 · 朋友圈 · 私人来信"),
                                    fontSize = FONT_SIZE.CAPTION,
                                    fontColor = COLORS.textSecondary,
                                }),
                            },
                        }),
                        HUDTheme.CloseButton("narrative_btn_close", function()
                            self:Close(true)
                        end, { text = "收起" }),
                    },
                }),
            },
        }),
    }

    if chrome.isAiEra or p.showAiToggle == true then
        table.insert(pocketKids, UI.Panel({
            width = "100%",
            flexShrink = 0,
            paddingHorizontal = 10,
            paddingTop = 7,
            children = {
                buildAiAutoReplyToggleBar(state, p.onToggleAiReply or self.onToggleAiReply_, function(k) self:PlayUiSfx_(k) end),
            },
        }))
    end

    table.insert(pocketKids, UI.Panel({
        width = "100%",
        flexShrink = 0,
        flexDirection = "row",
        gap = 5,
        paddingHorizontal = 10,
        paddingTop = 7,
        children = tabBar,
    }))
    table.insert(pocketKids, UI.ScrollView({
        id = "phone_feed_scroll",
        width = "100%",
        flexGrow = 1,
        flexShrink = 1,
        flexBasis = 0,
        minHeight = 0,
        scrollY = true,
        showScrollbar = true,
        children = { listHost },
    }))
    table.insert(pocketKids, UI.Panel({
        width = "100%",
        flexShrink = 0,
        paddingHorizontal = 10,
        paddingBottom = 8,
        paddingTop = 4,
        children = {
            HUDTheme.ActionButton({
                id = "phone_btn_close",
                text = "收起手机 · 回到街区",
                variant = "secondary",
                onClick = function()
                    self:Close(true)
                end,
            }),
        },
    }))

    local pocketCard = UI.Panel({
        id = "phoneFeedCard",
        width = 348,
        maxWidth = "92%",
        height = "94%",
        maxHeight = "95%",
        borderRadius = 26,
        overflow = "hidden",
        backgroundColor = { 16, 14, 13, 246 },
        borderColor = chrome.borderCol,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = pocketKids,
    })

    self:OpenContent_("phone_feed", pocketCard, onClose, { alignRight = true, backdropAlpha = 104 })
end

-- ============================================================================
-- 快捷通勤与外扩 3 区解锁状态面板（街区暖暗房通勤站牌）
-- ============================================================================

---@param opts { year?: integer, districts?: table, coreSpots?: table[] }
---@param onTeleport fun(dest: table)
---@param onClose? fun()
function InteractiveNarrativeModal:ShowFastTravelPanel(opts, onTeleport, onClose)
    local cfg = opts or {}
    local year = math.floor(tonumber(cfg.year) or 2015)
    local pal = HUDTheme.GetEraPalette(year)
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

    bodyCol:AddChild(UI.Panel({
        flexDirection = "row",
        alignItems = "center",
        gap = 5,
        children = {
            VectorIcons.Icon("travel", { size = 14, color = pal.accent }),
            HUDTheme.Text({
                text = "外扩特色街区（解锁后自动撤除 3D 施工围挡）",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = pal.accent,
            }),
        },
    }))

    for _, item in ipairs(outerOrder) do
        local st = districts[item.key]
        local unlocked = (type(st) == "table" and st.unlocked == true)
        local dName = (type(st) == "table" and type(st.name) == "string" and st.name ~= "") and st.name or item.fallbackName
        local reqText = (type(st) == "table" and type(st.req_text) == "string" and st.req_text ~= "") and st.req_text or item.fallbackReq
        local sub = unlocked and item.fallbackDesc or ("解锁条件：" .. reqText)

        bodyCol:AddChild(HUDTheme.CardButton({
            id = item.btnId,
            tag = unlocked and "已开放" or "围挡未解",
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

    bodyCol:AddChild(HUDTheme.Text({
        text = "核心内环快捷通勤（随时直达，免重复跑图）",
        fontSize = FONT_SIZE.CAPTION,
        fontWeight = "bold",
        fontColor = COLORS.techBlue,
        marginTop = 4,
    }))

    local coreRow = UI.Panel({
        width = "100%",
        gap = 6,
    })
    for _, sp in ipairs(coreSpots) do
        coreRow:AddChild(HUDTheme.CardButton({
            id = sp.btnId,
            tag = "内环",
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
        width = 540,
        maxWidth = "95%",
        height = "90%",
        maxHeight = "94%",
        overflow = "hidden",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 136 },
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                alignItems = "center",
                gap = 10,
                paddingBottom = 8,
                borderBottomWidth = 1,
                borderBottomColor = COLORS.glassBorder,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        gap = 3,
                        pointerEvents = "none",
                        children = {
                            HUDTheme.TagBadge(string.format("%d 年 · 街区通勤站牌", year), "blue"),
                            HUDTheme.Text({
                                text = "快捷通勤与外扩街区总览",
                                fontSize = FONT_SIZE.HEADLINE,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                        },
                    }),
                    HUDTheme.CloseButton("travel_btn_close", function()
                        self:Close(true)
                    end),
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
