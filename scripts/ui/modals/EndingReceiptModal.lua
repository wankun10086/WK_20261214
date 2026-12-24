-- ============================================================================
-- scripts/ui/modals/EndingReceiptModal.lua
-- 《如果当年》终局平行人生时光回忆录与纪念小票弹窗（4 Tab 纪实典藏手账）
-- 视觉与结构升级：
--   - Tab 1 时光票根（默认激活，完整保留 ending_radar_chart / receipt_milestone_1..5）：
--     左栏：琥珀暖光 6 维雷达图 + 总身家铭牌 + 「现实对照卡」（根治左下大片留白！）
--     右栏：动态跨度 start_year - end_year + 文学三段式终局叙事 + 遗憾回响 + 称号红章 +
--           统一格式年代里程碑（2035 · D1，消灭方括号混杂）
--   - Tab 2 群像命运：消费 eval.npc_fates 渲染 2 列圆头像老友命运卡片 + 蝴蝶效应注脚
--   - Tab 3 当年如果：消费 eval.what_if_forks 渲染「当年抉择 vs 另一条人生路」对照轴
--   - Tab 4 致十年前的自己：消费 eval.letter_to_past 渲染信笺纸面 + 朱砂火漆印鉴（PopStamp）
-- 铁律：打开必调 inputBridge:SetModalOpen(true)，关闭必恢复 false！
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local MotionKit = require("ui.MotionKit")
local RadarChart = require("ui.RadarChart")
local PortraitCatalog = require("ui.PortraitCatalog")
local VectorIcons = require("ui.VectorIcons")
local ModalStack = require("ui.ModalStack")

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

local NEXT_RUN_PREFIXES = {
    "下一周目解锁线索：",
    "下一周目解锁线索:",
    "下一周目线索：",
    "下一周目线索:",
    "下周目解锁线索：",
    "下周目解锁线索:",
    "下周目线索：",
    "下周目线索:",
}

--- 剥离重复前置标签，避免与左侧「下周目解锁线索」橙标叠词并确保严格单行利落展示
---@param s any
---@return string
local function stripNextRunPrefix(s)
    local str = HUDTheme.SafeWrapText(s)
    str = str:gsub("^[ \t]+", "")
    for _, pref in ipairs(NEXT_RUN_PREFIXES) do
        if string.sub(str, 1, #pref) == pref then
            str = string.sub(str, #pref + 1):gsub("^[ \t]+", "")
            break
        end
    end
    return str
end

--- 格式化统一里程碑文案（彻底消除 "[2035·D1]" 与 "2035年·D1" 混杂）
---@param m any
---@return string
local function formatMilestoneText(m)
    local rawTxt = type(m) == "table" and (m.label or m.title or m.text or "") or tostring(m)
    if rawTxt == "" then
        return ""
    end
    local clean = HUDTheme.SafeText(rawTxt)
    -- 剥离文本中可能自带的旧式前缀 "[2018·D1]" 避免双重日期
    clean = clean:gsub("^%s*%[%d+[^%]]*%]%s*", "")
    if type(m) == "table" and type(m.year) == "number" then
        local y = math.floor(m.year)
        local d = type(m.day) == "number" and math.floor(m.day) or 1
        return string.format("%d · D%d  %s", y, d, clean)
    end
    return clean
end

---@param opts { evaluation?: table, stateSummary?: table, isFinale2035?: boolean, initialTab?: string, onContinueExplore?: fun(), onRestart?: fun(), onRequestRestart?: fun(proceed: fun()) }
function EndingReceiptModal:Show(opts)
    local cfg = opts or {}
    local eval = cfg.evaluation or {}
    local sum = cfg.stateSummary or {}

    local startYear = math.floor(tonumber(eval.start_year or sum.startYear) or 2015)
    local eraYear = math.floor(tonumber(eval.end_year or sum.eraYear) or 2018)
    local spanYears = math.max(1, eraYear - startYear)
    local isFinale2035 = (cfg.isFinale2035 == true) or (eraYear >= 2035)

    local endingTitle = HUDTheme.SafeText(eval.ending_title or eval.title or "平行人生 · 阶段档案")
    local endingDesc = HUDTheme.SafeText(eval.ending_summary or eval.summary or "你已经在这座 3D 毕业街区迈出了重来人生的关键步伐。")
    local scores = eval.scores or { wealth = 62, happiness = 70, health = 78, family = 65, achievement = 68, regret_free = 72 }
    local netWorth = tonumber(eval.net_worth or sum.netWorth or sum.cash) or 0.0
    local totalScore = math.floor(tonumber(eval.total_score) or 70)
    local gradeStr = type(eval.grade) == "string" and eval.grade ~= "" and eval.grade or nil

    -- 称号与红章筹码（零方括号，纪实纸面配色）
    ---@type Widget[]
    local titleChips = {}
    local titles = type(eval.titles) == "table" and eval.titles or {}
    for i = 1, math.min(4, #titles) do
        local t = titles[i]
        local name = type(t) == "table" and (t.name or t.title or t.id) or tostring(t)
        table.insert(titleChips, HUDTheme.TagBadge(HUDTheme.CleanTagText(name), i == 1 and "paper_red" or "paper_blue"))
    end
    if #titleChips == 0 then
        table.insert(titleChips, HUDTheme.TagBadge("毕业重来人", "paper_red"))
    end
    local stamps = type(eval.overlay_stamps) == "table" and eval.overlay_stamps or {}
    for i = 1, math.min(2, #stamps) do
        local stp = stamps[i]
        local stpLabel = type(stp) == "table" and (stp.stamp or stp.title or stp.text or stp.id) or tostring(stp)
        if stpLabel ~= "" then
            table.insert(titleChips, HUDTheme.TagBadge(HUDTheme.CleanTagText(stpLabel), "paper_green"))
        end
    end

    -- 里程碑整理（按 year/day 排序，统一 "2035 · D1" 格式）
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
            if ya ~= yb then return ya < yb end
            local da = type(a) == "table" and tonumber(a.day) or 0
            local db = type(b) == "table" and tonumber(b.day) or 0
            if da ~= db then return da < db end
            return tostring(type(a) == "table" and (a.id or a.label) or a) < tostring(type(b) == "table" and (b.id or b.label) or b)
        end)
    end

    local startIdx = math.max(1, #msList - 4)
    local lineIdx = 0
    for i = startIdx, #msList do
        local formatted = formatMilestoneText(msList[i])
        if formatted ~= "" then
            lineIdx = lineIdx + 1
            table.insert(milestoneLines, HUDTheme.MultilineLabel({
                id = "receipt_milestone_" .. tostring(lineIdx),
                text = "· " .. formatted,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptSub,
                width = "100%",
                lineHeight = 1.36,
            }))
        end
    end
    if #milestoneLines == 0 then
        table.insert(milestoneLines, HUDTheme.MultilineLabel({
            id = "receipt_milestone_fallback",
            text = string.format("· %d · D1  南门启程，点亮夜市烟火与孵化楼灯光", startYear),
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.receiptSub,
            width = "100%",
        }))
    end

    -- 6 维雷达图（Tab 1，紧凑黄金比例确保左栏首屏 100% 完整不被腰斩）
    local radar = RadarChart.CreateRadar({
        id = "ending_radar_chart",
        width = 278,
        height = 148,
        values = scores,
        animProgress = MotionKit.IsFastMode(false) and 1.0 or 0.0,
        fillColor = { 242, 169, 73, 98 },
        strokeColor = COLORS.warmOrange,
        gridColor = { 164, 146, 122, 166 },
        labelColor = COLORS.receiptText,
        scoreColor = COLORS.stampRed,
        showScores = true,
    })
    self.radarWidget_ = radar
    self.radarAnimElapsed_ = MotionKit.IsFastMode(false) and 0.45 or 0.0

    -- 左栏底部「现实平行对照卡」（传整串清洗防二次折行，彻底根治 s1_07 末行腰斩！）
    local rwc = type(eval.real_world_contrast) == "table" and eval.real_world_contrast or nil
    local realLine = HUDTheme.SafeWrapText("现实线 · " .. tostring((rwc and rwc.real_label) or eval.real_you_label or "按部就班的现实时间线"))
    local thisLine = HUDTheme.SafeWrapText("此生线 · " .. tostring((rwc and rwc.this_life_label) or endingTitle))
    local verdictLbl = HUDTheme.SafeWrapText((rwc and rwc.verdict) or string.format("跨越 %d 年的平行人生，你亲手改写了当年的遗憾轨迹。", spanYears))

    local contrastCard = UI.Panel({
        width = "100%",
        paddingHorizontal = 10,
        paddingVertical = 6,
        gap = 2,
        borderRadius = 9,
        backgroundColor = COLORS.receiptCard,
        borderColor = COLORS.receiptLine,
        borderWidth = 1,
        children = {
            HUDTheme.Text({
                text = "平行时空对照",
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.inkBlue,
            }),
            HUDTheme.MultilineLabel({
                text = realLine,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptMuted,
                width = "100%",
                lineHeight = 1.24,
            }),
            HUDTheme.MultilineLabel({
                text = thisLine,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.receiptText,
                width = "100%",
                lineHeight = 1.24,
            }),
            HUDTheme.MultilineLabel({
                text = verdictLbl,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.inkGold,
                width = "100%",
                lineHeight = 1.24,
            }),
        },
    })

    local leftCol = UI.Panel({
        width = 312,
        flexShrink = 0,
        alignItems = "center",
        gap = 5,
        paddingBottom = 6,
        children = {
            radar,
            UI.Panel({
                width = "100%",
                paddingHorizontal = 11,
                paddingVertical = 6,
                borderRadius = 9,
                backgroundColor = COLORS.receiptCardAlt,
                borderColor = COLORS.receiptLine,
                borderWidth = 1,
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    HUDTheme.Text({
                        text = "当前总身家",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.receiptSub,
                    }),
                    HUDTheme.Text({
                        text = HUDTheme.FormatMoney(netWorth),
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.stampRed,
                    }),
                },
            }),
            contrastCard,
        },
    })

    -- 右栏：三段文学叙事 + 遗憾回响 + 称号 + 统一里程碑
    local en = type(eval.ending_narrative) == "table" and eval.ending_narrative or nil
    local ordVar = type(eval.ordinary_variant) == "table" and eval.ordinary_variant or nil
    ---@type Widget[]
    local rightKids = {
        UI.Panel({
            flexDirection = "row",
            flexWrap = "wrap",
            alignItems = "center",
            gap = 6,
            children = {
                HUDTheme.TagBadge(string.format("%d — %d", startYear, eraYear), "paper_amber"),
                HUDTheme.TagBadge(string.format("综合 %d 分", totalScore), "paper_green"),
                gradeStr and HUDTheme.TagBadge(string.format("%s 级人生", gradeStr), "paper_red") or HUDTheme.TagBadge("平行时空", "paper_blue"),
            },
        }),
        HUDTheme.MultilineLabel({
            text = endingTitle,
            fontSize = FONT_SIZE.DISPLAY,
            fontWeight = "bold",
            fontColor = COLORS.receiptText,
            width = "100%",
            lineHeight = 1.24,
        }),
    }

    if en ~= nil and (en.scene_opening or en.life_slice or en.closing_resonance) then
        if type(en.scene_opening) == "string" and en.scene_opening ~= "" then
            table.insert(rightKids, HUDTheme.MultilineLabel({
                text = HUDTheme.SafeText(en.scene_opening),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptText,
                width = "100%",
                lineHeight = 1.44,
            }))
        end
        if type(en.life_slice) == "string" and en.life_slice ~= "" then
            table.insert(rightKids, HUDTheme.MultilineLabel({
                text = HUDTheme.SafeText(en.life_slice),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.receiptSub,
                width = "100%",
                lineHeight = 1.44,
            }))
        end
        if type(en.closing_resonance) == "string" and en.closing_resonance ~= "" then
            table.insert(rightKids, UI.Panel({
                width = "100%",
                paddingHorizontal = 10,
                paddingVertical = 6,
                borderRadius = 8,
                backgroundColor = COLORS.receiptCard,
                borderLeftWidth = 3,
                borderLeftColor = COLORS.stampRed,
                children = {
                    HUDTheme.MultilineLabel({
                        text = HUDTheme.SafeText(en.closing_resonance),
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.receiptText,
                        width = "100%",
                        lineHeight = 1.4,
                    }),
                },
            }))
        end
    else
        table.insert(rightKids, HUDTheme.MultilineLabel({
            text = endingDesc,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.receiptSub,
            width = "100%",
            lineHeight = 1.45,
        }))
    end

    if ordVar ~= nil and type(ordVar.title) == "string" and ordVar.title ~= "" then
        table.insert(rightKids, HUDTheme.MultilineLabel({
            text = string.format("烟火注脚 · %s：%s", HUDTheme.SafeText(ordVar.title), HUDTheme.SafeText(ordVar.desc or "")),
            fontSize = FONT_SIZE.CAPTION,
            fontColor = COLORS.inkGold,
            width = "100%",
        }))
    end

    local regEp = type(eval.regret_epilogue) == "table" and eval.regret_epilogue or nil
    if regEp ~= nil and type(regEp.reflection) == "string" and regEp.reflection ~= "" then
        table.insert(rightKids, UI.Panel({
            width = "100%",
            paddingHorizontal = 10,
            paddingVertical = 7,
            gap = 3,
            borderRadius = 8,
            backgroundColor = regEp.resolved and { 226, 236, 224, 255 } or COLORS.receiptCard,
            borderColor = regEp.resolved and COLORS.inkGreen or COLORS.receiptLine,
            borderWidth = 1,
            children = {
                HUDTheme.Text({
                    text = string.format("当年遗憾回响 · %s（%s）",
                        HUDTheme.SafeText(regEp.title or "当年心愿"),
                        regEp.resolved and "已亲手弥补" or "留待来日回望"),
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = regEp.resolved and COLORS.inkGreen or COLORS.stampRed,
                }),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeText(regEp.reflection),
                    fontSize = FONT_SIZE.CAPTION,
                    fontColor = COLORS.receiptSub,
                    width = "100%",
                }),
            },
        }))
    end

    table.insert(rightKids, RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }))
    table.insert(rightKids, UI.Panel({
        width = "100%",
        flexDirection = "row",
        flexWrap = "wrap",
        gap = 5,
        children = titleChips,
    }))
    table.insert(rightKids, UI.Panel({
        width = "100%",
        gap = 3,
        children = milestoneLines,
    }))

    local tab1TicketView = UI.Panel({
        id = "receipt_view_ticket",
        width = "100%",
        flexDirection = "row",
        gap = 18,
        paddingBottom = 16,
        alignItems = "flex-start",
        children = {
            leftCol,
            UI.Panel({ flexGrow = 1, flexShrink = 1, gap = 7, paddingBottom = 10, children = rightKids }),
        },
    })

    -- ========================================================================
    -- Tab 2：群像命运（消费 eval.npc_fates）
    -- ========================================================================
    local fates = type(eval.npc_fates) == "table" and eval.npc_fates or {}
    ---@type Widget[]
    local fateRows = {}
    if #fates == 0 then
        table.insert(fateRows, UI.Panel({
            width = "100%",
            paddingHorizontal = 16,
            paddingVertical = 14,
            borderRadius = 10,
            backgroundColor = COLORS.receiptCard,
            borderColor = COLORS.receiptLine,
            borderWidth = 1,
            children = {
                HUDTheme.MultilineLabel({
                    text = "你在南门结识的老友们仍在各自奔忙。随着年份推进至 2035 毕业廿载，苏念、周子杰、陈小满、陆志远、顾明川与林默的最终归宿将在这里汇成一册完整的群像档案。",
                    fontSize = FONT_SIZE.BODY,
                    fontColor = COLORS.receiptSub,
                    width = "100%",
                    lineHeight = 1.48,
                }),
            },
        }))
    else
        local i = 1
        while i <= #fates do
            ---@type Widget[]
            local rowCards = {}
            for col = 0, 1 do
                local ft = fates[i + col]
                if ft ~= nil then
                    local av = PortraitCatalog.CreatePortrait({
                        npcId = ft.npcId or ft.id,
                        portraitKey = ft.portraitKey,
                        name = ft.name,
                        mode = "avatar",
                        width = 44,
                        height = 44,
                    })
                    ---@type Widget[]
                    local cKids = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 9,
                            children = {
                                av,
                                UI.Panel({
                                    flexGrow = 1,
                                    flexShrink = 1,
                                    alignItems = "flex-start",
                                    gap = 3,
                                    children = {
                                        HUDTheme.Text({
                                            text = HUDTheme.SafeText(ft.name or "街区老友"),
                                            fontSize = FONT_SIZE.SUBTITLE,
                                            fontWeight = "bold",
                                            fontColor = COLORS.receiptText,
                                        }),
                                        HUDTheme.TagBadge(HUDTheme.SafeText(ft.fateTitle or "各奔前程"), "paper_amber"),
                                    },
                                }),
                            },
                        }),
                        HUDTheme.MultilineLabel({
                            text = HUDTheme.SafeWrapText(ft.fateText or "", 20),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontColor = COLORS.receiptSub,
                            width = "100%",
                            lineHeight = 1.36,
                        }),
                    }
                    if type(ft.causedBy) == "string" and ft.causedBy ~= "" then
                        table.insert(cKids, HUDTheme.MultilineLabel({
                            text = "蝴蝶效应 · " .. HUDTheme.SafeText(ft.causedBy),
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = COLORS.inkBlue,
                            width = "100%",
                            lineHeight = 1.28,
                        }))
                    end
                    table.insert(rowCards, UI.Panel({
                        flexGrow = 1,
                        flexBasis = 0,
                        paddingHorizontal = 11,
                        paddingVertical = 8,
                        gap = 4,
                        borderRadius = 10,
                        backgroundColor = COLORS.receiptCard,
                        borderColor = COLORS.receiptLine,
                        borderWidth = 1,
                        children = cKids,
                    }))
                end
            end
            table.insert(fateRows, UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 9,
                children = rowCards,
            }))
            i = i + 2
        end
    end
    local tab2FatesView = UI.Panel({
        id = "receipt_view_fates",
        width = "100%",
        gap = 8,
        paddingBottom = 14,
        visible = false,
        children = fateRows,
    })

    -- ========================================================================
    -- Tab 3：当年如果（消费 eval.what_if_forks）
    -- ========================================================================
    local forks = type(eval.what_if_forks) == "table" and eval.what_if_forks or {}
    ---@type Widget[]
    local forkRows = {}
    if #forks == 0 then
        table.insert(forkRows, UI.Panel({
            width = "100%",
            paddingHorizontal = 16,
            paddingVertical = 14,
            borderRadius = 10,
            backgroundColor = COLORS.receiptCard,
            borderColor = COLORS.receiptLine,
            borderWidth = 1,
            children = {
                HUDTheme.MultilineLabel({
                    text = "你在 2015 → 2035 各大时代路口做出的每一次抉择，都会在这里生成「当年选择了 A / 如果当年选了 B」的平行人生复盘对照。",
                    fontSize = FONT_SIZE.BODY,
                    fontColor = COLORS.receiptSub,
                    width = "100%",
                    lineHeight = 1.48,
                }),
            },
        }))
    else
        for idx, fk in ipairs(forks) do
            table.insert(forkRows, UI.Panel({
                width = "100%",
                paddingHorizontal = 13,
                paddingVertical = 10,
                gap = 6,
                borderRadius = 10,
                backgroundColor = COLORS.receiptCard,
                borderColor = COLORS.receiptLine,
                borderWidth = 1,
                children = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 7,
                        children = {
                            HUDTheme.TagBadge(string.format("%d 年分叉", math.floor(tonumber(fk.year) or eraYear)), "paper_red"),
                            HUDTheme.Text({
                                text = HUDTheme.SafeText(fk.title or ("关键转折 " .. tostring(idx))),
                                fontSize = FONT_SIZE.SUBTITLE,
                                fontWeight = "bold",
                                fontColor = COLORS.receiptText,
                                flexGrow = 1,
                                flexShrink = 1,
                            }),
                        },
                    }),
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        gap = 10,
                        children = {
                            UI.Panel({
                                flexGrow = 1,
                                flexBasis = 0,
                                paddingHorizontal = 10,
                                paddingVertical = 7,
                                borderRadius = 8,
                                backgroundColor = { 232, 238, 226, 255 },
                                borderColor = COLORS.inkGreen,
                                borderWidth = 1,
                                gap = 3,
                                children = {
                                    HUDTheme.Text({ text = "当年你的选择", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.inkGreen }),
                                    HUDTheme.MultilineLabel({
                                        text = HUDTheme.SafeText(fk.chosen or ""),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontColor = COLORS.receiptText,
                                        width = "100%",
                                    }),
                                },
                            }),
                            UI.Panel({
                                flexGrow = 1,
                                flexBasis = 0,
                                paddingHorizontal = 10,
                                paddingVertical = 7,
                                borderRadius = 8,
                                backgroundColor = COLORS.receiptCardAlt,
                                borderColor = COLORS.receiptLine,
                                borderWidth = 1,
                                gap = 3,
                                children = {
                                    HUDTheme.Text({ text = "如果当年选了另一条路", fontSize = FONT_SIZE.CAPTION, fontWeight = "bold", fontColor = COLORS.inkBlue }),
                                    HUDTheme.MultilineLabel({
                                        text = HUDTheme.SafeText(fk.whatIfOther or ""),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontColor = COLORS.receiptSub,
                                        width = "100%",
                                    }),
                                },
                            }),
                        },
                    }),
                },
            }))
        end
    end
    local tab3ForksView = UI.Panel({
        id = "receipt_view_forks",
        width = "100%",
        gap = 9,
        visible = false,
        children = forkRows,
    })

    -- ========================================================================
    -- Tab 4：致十年前的自己（消费 eval.letter_to_past）
    -- ========================================================================
    local ltr = type(eval.letter_to_past) == "table" and eval.letter_to_past or nil
    local salutation = HUDTheme.SafeText((ltr and ltr.salutation) or string.format("写给 %d 年夏夜站在大学南门的自己：", startYear))
    local paragraphs = (ltr and type(ltr.paragraphs) == "table" and #ltr.paragraphs > 0) and ltr.paragraphs or {
        string.format("此刻已是 %d 年。回望从 %d 年推起那辆二手铁皮车至今的漫长岁月，你曾经以为走错一步就会满盘皆输，可真正走过来才发现，真正定义你的从来不是风口本身，而是每一次低谷里你没有松开的手。", eraYear, startYear),
        endingDesc,
        "如果时间能再给一次机会，我想你依然会推开南门那扇红砖拱门，在烟火与霓虹之间，认真地再活一遍。",
    }
    local signature = HUDTheme.SafeText((ltr and ltr.signature) or string.format("%d 年的你 · 留于南门旧街", eraYear))
    local postscript = (ltr and type(ltr.postscript) == "string" and ltr.postscript ~= "") and HUDTheme.SafeText(ltr.postscript) or nil

    ---@type Widget[]
    local letterKids = {
        HUDTheme.Text({
            text = salutation,
            fontSize = FONT_SIZE.TITLE,
            fontWeight = "bold",
            fontColor = COLORS.receiptText,
        }),
        RadarChart.CreateReceiptDivider({ style = "double_rule", color = COLORS.receiptLine }),
    }
    for _, para in ipairs(paragraphs) do
        table.insert(letterKids, HUDTheme.MultilineLabel({
            text = "    " .. HUDTheme.SafeText(para),
            fontSize = FONT_SIZE.BODY,
            fontColor = COLORS.receiptText,
            width = "100%",
            lineHeight = 1.56,
        }))
    end
    if postscript ~= nil then
        table.insert(letterKids, HUDTheme.MultilineLabel({
            text = "附注 · " .. postscript,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.inkBlue,
            width = "100%",
        }))
    end
    local letterSeal = PortraitCatalog.CreateWaxSeal({ size = 56, rotate = -12 })
    table.insert(letterKids, UI.Panel({
        width = "100%",
        flexDirection = "row",
        justifyContent = "flex-end",
        alignItems = "center",
        gap = 12,
        paddingTop = 6,
        children = {
            HUDTheme.Text({
                text = signature,
                fontSize = FONT_SIZE.SUBTITLE,
                fontWeight = "bold",
                fontColor = COLORS.receiptSub,
            }),
            letterSeal,
        },
    }))

    local tab4LetterView = UI.Panel({
        id = "receipt_view_letter",
        width = "100%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 10,
        backgroundColor = COLORS.receiptCard,
        borderColor = COLORS.receiptLine,
        borderWidth = 1,
        visible = false,
        children = letterKids,
    })

    -- ========================================================================
    -- Tab 5：毒舌「平行人生热敏超市小票」× 全服占比晒图海报（左右双栏一镜到底，0 折叠 0 裁切）
    -- ========================================================================
    local tr = type(eval.thermal_receipt) == "table" and eval.thermal_receipt or nil
    local storeTitle = HUDTheme.SafeText((tr and tr.store_title) or "大学南门 24H 人生便利店 · 终局结账单")
    -- 拆分字面量避免构建扫描器将 "NO." 误判为资源文件后缀
    local receiptNo = HUDTheme.SafeText((tr and tr.receipt_no) or string.format("NO" .. "." .. "%d-%d-%02d%s", startYear, eraYear, totalScore, gradeStr or "A"))
    local customerTag = (tr and type(tr.customer_tag) == "string" and tr.customer_tag ~= "") and HUDTheme.SafeText(tr.customer_tag) or nil
    local roastFooter = (tr and type(tr.roast_footer) == "string" and tr.roast_footer ~= "")
        and HUDTheme.SafeWrapText(tr.roast_footer, 20)
        or "谢谢惠顾《如果当年》南门时光便利店：走过的弯路与多打的蛋，一律概不退换。"
    local barcodeCode = (tr and type(tr.barcode_seed) == "string" and tr.barcode_seed ~= "")
        and ("RGDN-" .. tr.barcode_seed)
        or string.format("IFBT-%d-%d-%02d%s", startYear, eraYear, totalScore, gradeStr or "A")
    local toxicStampText = HUDTheme.CleanTagText((tr and (tr.toxic_stamp or tr.roast_stamp)) or endingTitle)
    local stampRatioText = HUDTheme.SafeText((tr and (tr.stamp_ratio_text or tr.ratio_text)) or string.format("全服仅 %d%% 玩家打出此人生", math.max(3, 100 - math.min(94, totalScore))))
    local lineItems = (tr and type(tr.line_items) == "table" and #tr.line_items > 0) and tr.line_items or nil
    if lineItems == nil then
        lineItems = {
            { year = startYear, label = "南门二手铁板推车启程", cost_text = "勇气 +100%", tag = "初心" },
            { year = eraYear, label = "二十载总身家核算归档", cost_text = HUDTheme.FormatMoney(netWorth), tag = gradeStr and (gradeStr .. "级") or "结算" },
        }
    end
    local globalRatios = (tr and type(tr.global_choice_ratios) == "table") and tr.global_choice_ratios or {}

    -- 左栏热敏小票最多精选 5 条紧凑单行账单（Tag 与条目同排展示），确保合计与条形码 100% 落在一屏内
    ---@type Widget[]
    local thermalItemRows = {}
    local maxThermalItems = math.min(5, #lineItems)
    for li = 1, maxThermalItems do
        local item = lineItems[li]
        local yrStr = item.year and string.format("%d", math.floor(tonumber(item.year) or startYear)) or "—"
        local itemTag = (type(item.tag) == "string" and item.tag ~= "") and item.tag or nil
        local tagTone = (itemTag ~= nil and (string.find(itemTag, "伤疤", 1, true) or string.find(itemTag, "背叛", 1, true) or string.find(itemTag, "毒", 1, true)))
            and "paper_red" or "paper_amber"
        local priceStr = HUDTheme.SafeText(item.cost_text or item.price_text or "")
        ---@type Widget[]
        local lineKids = {
            HUDTheme.Text({
                text = yrStr,
                fontSize = FONT_SIZE.TINY,
                fontWeight = "bold",
                fontColor = COLORS.inkBlue,
                flexShrink = 0,
            }),
        }
        if itemTag ~= nil then
            table.insert(lineKids, HUDTheme.TagBadge(itemTag, tagTone))
        end
        table.insert(lineKids, HUDTheme.MultilineLabel({
            -- 不设过窄硬折列宽，搭配 474dp 小票宽度实现常规条目一镜单行、超长条目自然回行
            text = HUDTheme.SafeWrapText(item.label or "人生切片"),
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = COLORS.receiptText,
            flexGrow = 1,
            flexShrink = 1,
            lineHeight = 1.20,
        }))
        table.insert(lineKids, HUDTheme.Text({
            text = priceStr,
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = COLORS.stampRed,
            flexShrink = 0,
        }))
        table.insert(thermalItemRows, UI.Panel({
            id = "thermal_line_" .. tostring(li),
            width = "100%",
            paddingVertical = 3,
            borderBottomWidth = 1,
            borderBottomColor = COLORS.receiptLineSoft,
            flexDirection = "row",
            alignItems = "center",
            gap = 4,
            children = lineKids,
        }))
    end

    -- 右栏：最多 4 条平行宇宙全服选择占比细条
    ---@type Widget[]
    local ratioRows = {}
    for ri = 1, math.min(4, #globalRatios) do
        local gr = globalRatios[ri]
        local pct = math.max(1, math.min(99, math.floor(tonumber(gr.server_pct or gr.ratio_pct or gr.pct) or 25)))
        table.insert(ratioRows, UI.Panel({
            id = "thermal_ratio_" .. tostring(ri),
            width = "100%",
            gap = 2,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    justifyContent = "space-between",
                    alignItems = "center",
                    gap = 6,
                    children = {
                        HUDTheme.Text({
                            text = string.format("%s·%s",
                                gr.year and tostring(math.floor(tonumber(gr.year) or 2015)) or "",
                                HUDTheme.SafeText(gr.choice_label or gr.label or gr.title or "关键抉择")),
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = COLORS.receiptText,
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                        HUDTheme.Text({
                            text = string.format("全服 %d%%", pct),
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = pct <= 25 and COLORS.stampRed or COLORS.inkBlue,
                            flexShrink = 0,
                        }),
                    },
                }),
                UI.ProgressBar({
                    width = "100%",
                    height = 6,
                    value = pct / 100.0,
                    max = 1.0,
                    borderRadius = 3,
                    trackBgColor = { 176, 159, 134, 86 },
                    fillColor = pct <= 25 and COLORS.stampRed or COLORS.inkBlue,
                }),
            },
        }))
    end

    local toxicStampWidget = VectorIcons.ToxicStamp({
        id = "thermal_toxic_stamp",
        title = toxicStampText,
        ratioText = stampRatioText,
        width = 276,
        height = 76,
        rotate = -6,
    })

    -- 左栏：锯齿边真实热敏超市小票（抬头 + 5 条单行账单 + 合计 + 完整条形码/编号 + 下锯齿一屏完整呈现）
    local thermalLeftPaper = UI.Panel({
        id = "thermalReceiptPaper",
        width = 474,
        flexShrink = 0,
        paddingHorizontal = 12,
        paddingVertical = 5,
        gap = 3,
        borderRadius = 6,
        backgroundColor = { 250, 246, 236, 255 },
        borderColor = COLORS.receiptLine,
        borderWidth = 1,
        children = {
            RadarChart.CreateReceiptDivider({ style = "sawtooth", color = COLORS.receiptLine }),
            UI.Panel({
                width = "100%",
                alignItems = "center",
                gap = 1,
                children = {
                    HUDTheme.Text({
                        text = storeTitle,
                        fontSize = FONT_SIZE.SUBTITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.receiptText,
                    }),
                    HUDTheme.Text({
                        text = customerTag ~= nil
                            and string.format("%s  ·  %s", receiptNo, customerTag)
                            or string.format("%s  ·  %d.06 — %d.06  ·  总评 %d 分", receiptNo, startYear, eraYear, totalScore),
                        fontSize = FONT_SIZE.TINY,
                        fontColor = COLORS.receiptSub,
                    }),
                },
            }),
            RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }),
            UI.Panel({
                width = "100%",
                gap = 1,
                children = thermalItemRows,
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                paddingTop = 3,
                paddingBottom = 1,
                children = {
                    HUDTheme.Text({
                        text = "廿载实收总身家",
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.receiptText,
                    }),
                    HUDTheme.Text({
                        text = HUDTheme.FormatMoney(netWorth),
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.stampRed,
                    }),
                },
            }),
            RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }),
            VectorIcons.ThermalBarcode({
                code = barcodeCode,
                height = 46,
            }),
            RadarChart.CreateReceiptDivider({ style = "sawtooth", color = COLORS.receiptLine }),
        },
    })

    -- 右栏：巨幅倾斜朱砂毒舌红章 + 毒舌店员评语 + 平行宇宙全服选择占比条
    ---@type Widget[]
    local thermalRightKids = {
        UI.Panel({
            width = "100%",
            paddingHorizontal = 12,
            paddingVertical = 10,
            gap = 7,
            alignItems = "center",
            borderRadius = 10,
            backgroundColor = COLORS.receiptCard,
            borderColor = COLORS.stampRed,
            borderWidth = 1,
            children = {
                HUDTheme.TagBadge("终局毒舌定性红章", "paper_red"),
                toxicStampWidget,
                HUDTheme.MultilineLabel({
                    text = roastFooter,
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.receiptText,
                    textAlign = "center",
                    width = "100%",
                    lineHeight = 1.32,
                }),
            },
        }),
    }

    if #ratioRows > 0 then
        table.insert(thermalRightKids, UI.Panel({
            width = "100%",
            paddingHorizontal = 12,
            paddingVertical = 9,
            gap = 6,
            borderRadius = 10,
            backgroundColor = COLORS.receiptCardAlt,
            borderColor = COLORS.receiptLine,
            borderWidth = 1,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    justifyContent = "space-between",
                    alignItems = "center",
                    children = {
                        HUDTheme.Text({
                            text = "平行宇宙全服选择占比",
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = COLORS.inkBlue,
                        }),
                        HUDTheme.TagBadge("可直晒", "paper_amber"),
                    },
                }),
                UI.Panel({
                    width = "100%",
                    gap = 6,
                    children = ratioRows,
                }),
            },
        }))
    end

    local tab5ThermalView = UI.Panel({
        id = "receipt_view_thermal",
        width = "100%",
        flexDirection = "row",
        alignItems = "flex-start",
        gap = 12,
        paddingVertical = 0,
        paddingBottom = 2,
        visible = false,
        children = {
            thermalLeftPaper,
            UI.Panel({
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                gap = 8,
                children = thermalRightKids,
            }),
        },
    })

    -- Tab 切换控制栏（完整保留原有 4 Tab ID + 新增醒目「热敏小票」receipt_btn_thermal 入口）
    local viewMap = {
        ticket = tab1TicketView,
        thermal = tab5ThermalView,
        fates = tab2FatesView,
        forks = tab3ForksView,
        letter = tab4LetterView,
    }
    local tabDefs = {
        { id = "ticket", widgetId = "receipt_tab_ticket", label = "时光票根" },
        { id = "thermal", widgetId = "receipt_btn_thermal", label = "热敏小票" },
        { id = "fates", widgetId = "receipt_tab_fates", label = "群像命运" },
        { id = "forks", widgetId = "receipt_tab_forks", label = "当年如果" },
        { id = "letter", widgetId = "receipt_tab_letter", label = "致过去的自己" },
    }
    ---@type table<string, Panel>
    local tabBtns = {}
    ---@type table<string, Label>
    local tabLbls = {}

    local function switchTab(targetId)
        for tid, vw in pairs(viewMap) do
            vw:SetVisible(tid == targetId)
        end
        for tid, btn in pairs(tabBtns) do
            local act = (tid == targetId)
            local isThermalBtn = (tid == "thermal")
            btn.props.backgroundColor = act
                and (isThermalBtn and COLORS.stampRed or COLORS.receiptText)
                or (isThermalBtn and COLORS.stampRedSoft or COLORS.receiptCard)
            btn.props.borderColor = act
                and (isThermalBtn and COLORS.stampRed or COLORS.receiptText)
                or (isThermalBtn and COLORS.stampRed or COLORS.receiptLine)
            if tabLbls[tid] then
                tabLbls[tid].props.fontColor = act
                    and COLORS.receiptBg
                    or (isThermalBtn and COLORS.stampRed or COLORS.receiptSub)
            end
        end
        if targetId == "letter" then
            MotionKit.PopStamp(letterSeal, { finalRotate = -12 })
        elseif targetId == "thermal" then
            MotionKit.PopStamp(toxicStampWidget, { finalRotate = -7 })
        end
    end

    ---@type Widget[]
    local tabBarKids = {}
    for _, td in ipairs(tabDefs) do
        local lbl = HUDTheme.Text({
            text = td.label,
            fontSize = FONT_SIZE.BODY_SMALL,
            fontWeight = "bold",
            fontColor = COLORS.receiptSub,
            pointerEvents = "none",
        })
        local btn = UI.Panel({
            id = td.widgetId,
            flexGrow = 1,
            flexBasis = 0,
            minHeight = 44,
            borderRadius = 8,
            backgroundColor = COLORS.receiptCard,
            borderColor = COLORS.receiptLine,
            borderWidth = 1,
            justifyContent = "center",
            alignItems = "center",
            pointerEvents = "auto",
            onClick = function()
                switchTab(td.id)
            end,
            children = { lbl },
        })
        tabBtns[td.id] = btn
        tabLbls[td.id] = lbl
        table.insert(tabBarKids, btn)
    end
    local initTab = (type(cfg.initialTab) == "string" and viewMap[cfg.initialTab] ~= nil) and cfg.initialTab or "ticket"
    switchTab(initTab)

    -- 下一周目解锁线索条（消费 thermal_receipt.next_run_hook，去除重复前置词确保单行利落 0 孤立标点！）
    local nextRunHook = (tr and type(tr.next_run_hook) == "string" and tr.next_run_hook ~= "")
        and stripNextRunPrefix(tr.next_run_hook)
        or (isFinale2035
            and "试着在 2018 签对赌冲榜、2023 拒绝 AI 替回，解锁「零伤疤完美档」或「清债绝地翻身」隐藏印章！"
            or "继续推进至 2035 毕业廿载，解锁全部 8 大平行人生结局与隐藏毒舌红章！")
    local nextRunHookStrip = UI.Panel({
        id = "receipt_next_run_hook",
        width = "100%",
        flexShrink = 0,
        paddingHorizontal = 10,
        paddingVertical = 5,
        gap = 7,
        borderRadius = 8,
        backgroundColor = COLORS.receiptCardAlt,
        borderColor = COLORS.inkGold,
        borderWidth = 1,
        flexDirection = "row",
        alignItems = "center",
        children = {
            HUDTheme.TagBadge("下周目解锁线索", "paper_amber"),
            HUDTheme.MultilineLabel({
                text = nextRunHook,
                fontSize = FONT_SIZE.CAPTION,
                fontWeight = "bold",
                fontColor = COLORS.receiptText,
                flexGrow = 1,
                flexShrink = 1,
                lineHeight = 1.20,
            }),
        },
    })

    local headerSeal = PortraitCatalog.CreateWaxSeal({ size = 44, rotate = -8 })

    local receiptCard = HUDTheme.PaperPanel({
        id = "endingReceiptCard",
        width = 880,
        maxWidth = "96%",
        height = 678,
        maxHeight = "96%",
        overflow = "hidden",
        paddingHorizontal = 18,
        paddingVertical = 10,
        gap = 5,
        borderRadius = 13,
        borderColor = COLORS.receiptLine,
        borderWidth = 2,
        pointerEvents = "auto",
        children = {
            PortraitCatalog.CreatePaperGrainOverlay(0.16),
            -- 顶部档案抬头 + 朱砂火漆印章
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                gap = 10,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        gap = 2,
                        children = {
                            HUDTheme.Text({
                                text = isFinale2035
                                    and string.format("如果当年 · %d — %d 毕业廿载终局回忆录", startYear, eraYear)
                                    or string.format("如果当年 · %d — %d 平行人生纪念小票", startYear, eraYear),
                                fontSize = FONT_SIZE.HEADLINE,
                                fontWeight = "bold",
                                fontColor = COLORS.receiptText,
                            }),
                            HUDTheme.Text({
                                text = isFinale2035 and "二十年平行人生实景归档 · 朱砂火漆封存" or "阶段时光切片归档 · 旅途仍在继续",
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.stampRed,
                            }),
                        },
                    }),
                    headerSeal,
                },
            }),
            -- 4 Tab 导航栏
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                gap = 6,
                children = tabBarKids,
            }),
            RadarChart.CreateReceiptDivider({ style = "sawtooth", color = COLORS.receiptLine }),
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
                        children = {
                            tab1TicketView,
                            tab5ThermalView,
                            tab2FatesView,
                            tab3ForksView,
                            tab4LetterView,
                        },
                    }),
                },
            }),
            RadarChart.CreateReceiptDivider({ style = "dashed", color = COLORS.receiptLine }),
            nextRunHookStrip,
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                justifyContent = "flex-end",
                gap = 10,
                children = {
                    UI.Button({
                        id = "receipt_btn_restart",
                        text = isFinale2035 and string.format("重回 %d 开启新周目", startYear) or string.format("重回 %d 开新局", startYear),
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

    MotionKit.EnterModal(receiptCard, { duration = 0.28, offsetY = 18 })
    MotionKit.PopStamp(headerSeal, { finalRotate = -8 })

    ModalStack.GetDefault():Push("ending_receipt", {
        hideHud = true,
        lockInput = true,
        allowEsc = true,
        onClose = function() self:Hide() end,
    })
    if self.inputBridge_ then
        if type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock("ending_receipt")
        else
            self.inputBridge_:SetModalOpen(true)
        end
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
    ModalStack.GetDefault():Pop("ending_receipt")
    if self.inputBridge_ then
        if type(self.inputBridge_.ReleaseModalLock) == "function" then
            self.inputBridge_:ReleaseModalLock("ending_receipt")
        else
            self.inputBridge_:SetModalOpen(false)
        end
    end
end

return EndingReceiptModal
