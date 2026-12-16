-- ============================================================================
-- EndingReceiptModal.lua
-- 《如果当年》阶段总结 / 2035 终局平行人生小票弹窗
-- 复用 scripts/ui/RadarChart.lua 展示 6 维能力雷达图与锯齿/虚线小票分隔条
-- 铁律：打开必调 inputBridge:SetModalOpen(true)，关闭必恢复 false！
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local RadarChart = require("ui.RadarChart")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class EndingReceiptModal
---@field root_ SafeAreaView
---@field container_ Panel
---@field inputBridge_ InputBridge|nil
---@field isOpen_ boolean
---@field onCloseCb_ fun()|nil
---@field radarWidget_ RadarChart|nil
---@field radarAnimElapsed_ number
local EndingReceiptModal = {}
EndingReceiptModal.__index = EndingReceiptModal

---@param inputBridge? InputBridge
---@return EndingReceiptModal
function EndingReceiptModal.New(inputBridge)
    local self = setmetatable({}, EndingReceiptModal)
    self:Init(inputBridge)
    return self
end

---@param inputBridge? InputBridge
function EndingReceiptModal:Init(inputBridge)
    self.inputBridge_ = inputBridge
    self.isOpen_ = false
    self.onCloseCb_ = nil
    self.radarWidget_ = nil
    self.radarAnimElapsed_ = 0.0

    self.container_ = UI.Panel({
        id = "endingReceiptContainer",
        width = "100%",
        height = "100%",
        justifyContent = "center",
        alignItems = "center",
        backgroundColor = COLORS.overlayBackdrop,
        pointerEvents = "auto",
    })

    self.root_ = UI.SafeAreaView({
        id = "endingReceiptModalRoot",
        edges = "all",
        nativeMenuInset = true,
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        visible = false,
        pointerEvents = "box-none",
        children = { self.container_ },
    })
end

---@return SafeAreaView
function EndingReceiptModal:GetWidget()
    return self.root_
end

---@return boolean
function EndingReceiptModal:IsOpen()
    return self.isOpen_
end

---@param opts { evaluation?: table, stateSummary?: table, isFinale2035?: boolean, onContinueExplore?: fun(), onRestart?: fun(), onRequestRestart?: fun(proceed: fun()) }
function EndingReceiptModal:Show(opts)
    local cfg = opts or {}
    local eval = cfg.evaluation or {}
    local sum = cfg.stateSummary or {}

    local endingTitle = HUDTheme.SafeText(eval.ending_title or eval.title or "平行人生 · 阶段档案")
    local endingDesc = HUDTheme.SafeText(eval.ending_summary or eval.summary or "你已经在这座 3D 毕业街区迈出了重来人生的关键步伐。")
    local scores = eval.scores or { wealth = 62, happiness = 70, health = 78, family = 65, achievement = 68, regret_free = 72 }
    local netWorth = tonumber(eval.net_worth or sum.netWorth or sum.cash) or 0.0
    local eraYear = math.floor(tonumber(sum.eraYear) or 2018)
    local totalScore = math.floor(tonumber(eval.total_score) or 70)
    local isFinale2035 = (cfg.isFinale2035 == true) or (eraYear >= 2035)
    local gradeStr = type(eval.grade) == "string" and eval.grade ~= "" and eval.grade or nil

    -- 称号标签行
    ---@type Widget[]
    local titleChips = {}
    local titles = type(eval.titles) == "table" and eval.titles or {}
    for i = 1, math.min(4, #titles) do
        local t = titles[i]
        local name = type(t) == "table" and (t.name or t.title or t.id) or tostring(t)
        table.insert(titleChips, HUDTheme.TagBadge("[" .. HUDTheme.SafeText(name) .. "]", i == 1 and "orange" or "blue"))
    end
    if #titleChips == 0 then
        table.insert(titleChips, HUDTheme.TagBadge("[毕业重来人]", "orange"))
    end
    local stamps = type(eval.overlay_stamps) == "table" and eval.overlay_stamps or {}
    for i = 1, math.min(2, #stamps) do
        local stp = stamps[i]
        local stpLabel = type(stp) == "table" and (stp.stamp or stp.title or stp.text or stp.id) or tostring(stp)
        if stpLabel ~= "" then
            table.insert(titleChips, HUDTheme.TagBadge("[" .. HUDTheme.SafeText(stpLabel) .. "]", "green"))
        end
    end

    -- 里程碑摘要行（兼容数组与字典，按 year/day 排序并优先读 m.label）
    ---@type Widget[]
    local milestoneLines = {}
    local rawMilestones = type(sum.milestones) == "table" and sum.milestones or {}
    ---@type any[]
    local msList = {}
    if #rawMilestones > 0 then
        for i = 1, #rawMilestones do
            table.insert(msList, rawMilestones[i])
        end
    else
        for k, v in pairs(rawMilestones) do
            if type(v) == "table" then
                table.insert(msList, v)
            elseif type(v) == "string" and v ~= "" then
                table.insert(msList, { id = tostring(k), label = v })
            end
        end
        table.sort(msList, function(a, b)
            local ya = type(a) == "table" and tonumber(a.year) or 0
            local yb = type(b) == "table" and tonumber(b.year) or 0
            if ya ~= yb then
                return ya < yb
            end
            local da = type(a) == "table" and tonumber(a.day) or 0
            local db = type(b) == "table" and tonumber(b.day) or 0
            if da ~= db then
                return da < db
            end
            local ia = type(a) == "table" and tostring(a.id or a.label or "") or tostring(a)
            local ib = type(b) == "table" and tostring(b.id or b.label or "") or tostring(b)
            return ia < ib
        end)
    end

    local startIdx = math.max(1, #msList - 4)
    local lineIdx = 0
    for i = startIdx, #msList do
        local m = msList[i]
        local rawTxt = type(m) == "table" and (m.label or m.title or m.text or "") or tostring(m)
        if rawTxt ~= "" then
            local displayTxt = HUDTheme.SafeText(rawTxt)
            if type(m) == "table" and type(m.year) == "number" then
                local y = math.floor(m.year)
                local d = type(m.day) == "number" and math.floor(m.day) or nil
                local prefix = d and string.format("%d年·D%d ", y, d) or string.format("%d年 ", y)
                if not string.find(displayTxt, tostring(y), 1, true) then
                    displayTxt = prefix .. displayTxt
                else
                    displayTxt = string.format("[%d·D%d] %s", y, d or 1, displayTxt)
                end
            end
            lineIdx = lineIdx + 1
            table.insert(milestoneLines, HUDTheme.MultilineLabel({
                id = "receipt_milestone_" .. tostring(lineIdx),
                text = "· " .. displayTxt,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptSub,
                width = "100%",
            }))
        end
    end
    if #milestoneLines == 0 then
        table.insert(milestoneLines, HUDTheme.MultilineLabel({
            id = "receipt_milestone_fallback",
            text = "· 2015 毕业南门启程，点亮夜市烟火与孵化楼灯光",
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.receiptSub,
            width = "100%",
        }))
    end

    local radar = RadarChart.CreateRadar({
        id = "ending_radar_chart",
        width = 250,
        height = 200,
        values = scores,
        animProgress = 0.0,
        fillColor = { 255, 159, 67, 92 },
        strokeColor = COLORS.warmOrange,
        gridColor = { 160, 146, 128, 170 },
        labelColor = COLORS.receiptText,
        scoreColor = COLORS.stampRed,
        showScores = true,
    })
    self.radarWidget_ = radar
    self.radarAnimElapsed_ = 0.0

    local leftCol = UI.Panel({
        width = 264,
        alignItems = "center",
        gap = 6,
        children = {
            radar,
            UI.Panel({
                width = "100%",
                paddingHorizontal = 10,
                paddingVertical = 6,
                borderRadius = 8,
                backgroundColor = { 232, 224, 206, 255 },
                borderColor = COLORS.receiptLine,
                borderWidth = 1,
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    HUDTheme.Text({
                        text = "当前总身家",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontColor = COLORS.receiptSub,
                    }),
                    HUDTheme.Text({
                        text = HUDTheme.FormatMoney(netWorth),
                        fontSize = FONT_SIZE.SUBTITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.stampRed,
                    }),
                },
            }),
        },
    })

    local rightCol = UI.Panel({
        flexGrow = 1,
        flexShrink = 1,
        gap = 7,
        children = {
            UI.Panel({
                flexDirection = "row",
                flexWrap = "wrap",
                alignItems = "center",
                gap = 6,
                children = {
                    HUDTheme.TagBadge(string.format("[2015-%d]", eraYear), "orange"),
                    HUDTheme.TagBadge(string.format("[综合 %d分]", totalScore), "green"),
                    gradeStr and HUDTheme.TagBadge(string.format("[%s级人生]", gradeStr), "red") or HUDTheme.TagBadge("[平行时空]", "blue"),
                },
            }),
            HUDTheme.Text({
                text = endingTitle,
                fontSize = FONT_SIZE.HEADLINE,
                fontWeight = "bold",
                fontColor = COLORS.receiptText,
            }),
            HUDTheme.MultilineLabel({
                text = endingDesc,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptSub,
                width = "100%",
            }),
            RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                flexWrap = "wrap",
                gap = 5,
                children = titleChips,
            }),
            UI.Panel({
                width = "100%",
                gap = 3,
                children = milestoneLines,
            }),
        },
    })

    local receiptCard = UI.Panel({
        id = "endingReceiptCard",
        width = 640,
        maxWidth = "94%",
        maxHeight = "92%",
        paddingHorizontal = 20,
        paddingVertical = 16,
        gap = 10,
        borderRadius = 12,
        backgroundColor = COLORS.receiptBg,
        borderColor = COLORS.receiptLine,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    HUDTheme.Text({
                        text = isFinale2035 and "如果当年 · 2035 毕业 20 周年终局档案" or "如果当年 · 平行人生纪念小票",
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.receiptText,
                    }),
                    HUDTheme.Text({
                        text = isFinale2035 and "[2035 · 廿载终局印鉴]" or "[3D 实景归档]",
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = COLORS.stampRed,
                    }),
                },
            }),
            RadarChart.CreateReceiptDivider({ style = "sawtooth", color = COLORS.receiptLine }),
            UI.ScrollView({
                width = "100%",
                flexShrink = 1,
                scrollY = true,
                showScrollbar = true,
                children = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        gap = 16,
                        alignItems = "flex-start",
                        children = { leftCol, rightCol },
                    }),
                },
            }),
            RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                gap = 10,
                children = {
                    UI.Button({
                        id = "receipt_btn_restart",
                        text = isFinale2035 and "重回 2015 开启新周目" or "重回 2015 开新局",
                        variant = "secondary",
                        height = 44,
                        onClick = function()
                            local proceed = function()
                                self:Hide()
                                if type(cfg.onRestart) == "function" then
                                    cfg.onRestart()
                                end
                            end
                            if type(cfg.onRequestRestart) == "function" then
                                cfg.onRequestRestart(proceed)
                            else
                                proceed()
                            end
                        end,
                    }),
                    UI.Button({
                        id = "receipt_btn_continue",
                        text = isFinale2035 and "留在 2035 街区漫游" or "继续 3D 街区漫游",
                        variant = "primary",
                        height = 44,
                        onClick = function()
                            self:Hide()
                            if type(cfg.onContinueExplore) == "function" then
                                cfg.onContinueExplore()
                            end
                        end,
                    }),
                },
            }),
        },
    })

    self.container_:ClearChildren()
    self.container_:AddChild(receiptCard)
    self.isOpen_ = true
    self.onCloseCb_ = cfg.onContinueExplore
    self.root_:SetVisible(true)

    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(true)
    end
end

function EndingReceiptModal:Update(dt)
    if (not self.isOpen_) or self.radarWidget_ == nil then
        return
    end
    local dur = 0.45
    if self.radarAnimElapsed_ < dur then
        self.radarAnimElapsed_ = math.min(dur, self.radarAnimElapsed_ + (tonumber(dt) or 0.0))
        self.radarWidget_:SetAnimProgress(self.radarAnimElapsed_ / dur)
    end
end

function EndingReceiptModal:Hide()
    if not self.isOpen_ then
        return
    end
    self.isOpen_ = false
    self.radarWidget_ = nil
    self.radarAnimElapsed_ = 0.0
    self.container_:ClearChildren()
    self.root_:SetVisible(false)
    if self.inputBridge_ then
        self.inputBridge_:SetModalOpen(false)
    end
end

return EndingReceiptModal
