-- ============================================================================
-- scripts/ui/modals/SynergyDeckModal.lua
-- 《如果当年》「时代风口词条盘」4–6 格轻肉鸽连乘构筑界面 + 灵魂伤疤锁定栏
-- 核心设计哲学（商业归肉鸽 · 道德归伤疤）：
--   - 顶部：4–6 格已装备词条槽（点击卸下）+ 已激活连乘飞轮组合徽章（如 烟火流量飞轮 ×1.65）
--   - 中部：三大流派商业词条卡池（冷面刺客 / 补贴杠杆 / 一人公司），支持流派筛选与一键装配
--   - 底部：红色警戒锁定「灵魂伤疤栏」（预制料/AI 替回/压榨伙伴永久烙印，不可卸下）
--   - 同时导出 BuildDeckView（嵌入 LifeArchiveModal 词条盘 Tab）与 BuildModal（独立弹窗）
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local VectorIcons = require("ui.VectorIcons")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class SynergyDeckModal
local SynergyDeckModal = {}

---@class SynergyArchetypeMeta
---@field label string
---@field tone string
---@field color RGBAColor
---@field bg RGBAColor

---@type table<string, SynergyArchetypeMeta>
local ARCHETYPE_META = {
    assassin = {
        label = "冷面刺客",
        tone = "orange",
        color = COLORS.warmOrange,
        bg = { 54, 34, 18, 228 },
    },
    craft = {
        label = "冷面刺客",
        tone = "orange",
        color = COLORS.warmOrange,
        bg = { 54, 34, 18, 228 },
    },
    stall = {
        label = "冷面刺客",
        tone = "orange",
        color = COLORS.warmOrange,
        bg = { 54, 34, 18, 228 },
    },
    subsidy = {
        label = "补贴杠杆",
        tone = "coral",
        color = COLORS.coral,
        bg = { 56, 22, 30, 228 },
    },
    leverage = {
        label = "补贴杠杆",
        tone = "coral",
        color = COLORS.coral,
        bg = { 56, 22, 30, 228 },
    },
    vc = {
        label = "补贴杠杆",
        tone = "coral",
        color = COLORS.coral,
        bg = { 56, 22, 30, 228 },
    },
    opc = {
        label = "一人公司",
        tone = "blue",
        color = COLORS.techBlue,
        bg = { 18, 40, 56, 228 },
    },
    solo = {
        label = "一人公司",
        tone = "blue",
        color = COLORS.techBlue,
        bg = { 18, 40, 56, 228 },
    },
    ai = {
        label = "一人公司",
        tone = "blue",
        color = COLORS.techBlue,
        bg = { 18, 40, 56, 228 },
    },
}

---@param rawKey any
---@return string normalizedGroup, SynergyArchetypeMeta meta
local function resolveArchetype(rawKey)
    local k = string.lower(tostring(rawKey or "grill_assassin"))
    if k == "subsidy_leverage" or k == "subsidy" or k == "leverage" or k == "vc" or k == "traffic"
        or string.find(k, "subsidy", 1, true) ~= nil or string.find(k, "leverage", 1, true) ~= nil then
        return "subsidy", ARCHETYPE_META.subsidy
    elseif k == "opc_minimalist" or k == "opc" or k == "solo" or k == "ai" or k == "tech" or k == "startup"
        or string.find(k, "opc", 1, true) ~= nil then
        return "opc", ARCHETYPE_META.opc
    end
    return "assassin", ARCHETYPE_META.assassin
end

---@param val any
---@return string
local function formatMult(val)
    local num = tonumber(val)
    if num == nil then
        return ""
    end
    return string.format("×%.2f", num)
end

---@param mults table|nil
---@param precomputedSummary? string
---@return string
local function buildMultiplierSummary(mults, precomputedSummary)
    if type(precomputedSummary) == "string" and precomputedSummary ~= "" then
        return HUDTheme.SafeWrapText(precomputedSummary)
    end
    if type(mults) ~= "table" then
        return "装备同流派或跨线商业词条，激活「夜市 ↔ 创业」实时乘法飞轮"
    end
    local parts = {}
    local stallM = tonumber(mults.stall_price_mult or mults.stall_revenue_mult or mults.stall_mult or mults.price_mult)
    if stallM ~= nil and math.abs(stallM - 1.0) >= 0.01 then
        table.insert(parts, string.format("夜市客单 ×%.2f", stallM))
    end
    local trafficM = tonumber(mults.stall_traffic_mult)
    if trafficM ~= nil and math.abs(trafficM - 1.0) >= 0.01 then
        table.insert(parts, string.format("客流 ×%.2f", trafficM))
    end
    local critM = tonumber(mults.crit_bonus_mult or mults.crit_mult)
    if critM ~= nil and math.abs(critM - 1.0) >= 0.01 then
        table.insert(parts, string.format("暴击 ×%.2f", critM))
    end
    local offM = tonumber(mults.office_income_mult or mults.pmf_rate_mult or mults.pmf_mult or mults.startup_revenue_mult or mults.startup_mult)
    if offM ~= nil and math.abs(offM - 1.0) >= 0.01 then
        table.insert(parts, string.format("公司飞轮 ×%.2f", offM))
    end
    local cacD = tonumber(mults.cac_discount_add or mults.cac_discount)
    if cacD ~= nil and cacD > 0.005 then
        table.insert(parts, string.format("获客成本 -%d%%", math.floor(cacD * 100.0 + 0.5)))
    end
    local totalM = tonumber(mults.flywheel_mult or mults.total_mult or mults.combined_mult)
    if totalM ~= nil and math.abs(totalM - 1.0) >= 0.01 then
        table.insert(parts, 1, string.format("飞轮连乘 ×%.2f", totalM))
    end
    if #parts == 0 then
        return "当前倍率 ×1.00 · 装配商业词条构筑你的时代流派飞轮"
    end
    return table.concat(parts, "  ·  ")
end

--- 构造可复用的「时代风口词条盘 + 灵魂伤疤栏」内容主体
---@param deckView table|nil
---@param callbacks? { onEquipCard?: fun(cardId: string, slotIdx?: integer), onUnequipSlot?: fun(slotIdx: integer), onUnlockCard?: fun(cardId: string) }
---@return Panel
function SynergyDeckModal.BuildDeckView(deckView, callbacks)
    local dv = type(deckView) == "table" and deckView or {}
    local cbs = callbacks or {}

    local maxSlots = math.max(4, math.min(6, math.floor(tonumber(dv.max_slots or dv.slot_count) or 4)))
    local rawSlots = type(dv.slots) == "table" and dv.slots or (type(dv.equipped) == "table" and dv.equipped or {})
    local rawCards = type(dv.cards) == "table" and dv.cards or (type(dv.pool) == "table" and dv.pool or {})
    local activeCombos = type(dv.active_combos) == "table" and dv.active_combos
        or (type(dv.combos) == "table" and dv.combos or {})
    local scars = type(dv.scars) == "table" and dv.scars or {}
    local multipliers = type(dv.multipliers) == "table" and dv.multipliers or nil

    -- 建立 cardId -> card 索引与已装备表
    ---@type table<string, table>
    local cardById = {}
    for _, c in ipairs(rawCards) do
        if type(c) == "table" and c.id ~= nil then
            cardById[tostring(c.id)] = c
        end
    end

    ---@type table<string, integer>
    local equippedSlotOf = {}
    ---@type (table|nil)[]
    local slotCards = {}
    local firstEmptySlot = nil ---@type integer|nil
    for idx = 1, maxSlots do
        local entry = rawSlots[idx]
        local cardObj = nil
        if type(entry) == "table" then
            if entry.card ~= nil and type(entry.card) == "table" then
                cardObj = entry.card
            elseif entry.id ~= nil then
                cardObj = entry
            elseif entry.card_id ~= nil then
                cardObj = cardById[tostring(entry.card_id)] or { id = entry.card_id, name = entry.name or tostring(entry.card_id) }
            end
        elseif type(entry) == "string" and entry ~= "" then
            cardObj = cardById[entry] or { id = entry, name = entry }
        end
        slotCards[idx] = cardObj
        if cardObj ~= nil and cardObj.id ~= nil then
            equippedSlotOf[tostring(cardObj.id)] = idx
        elseif firstEmptySlot == nil then
            firstEmptySlot = idx
        end
    end

    -- 1. 顶部：活跃连乘飞轮组合徽章条
    ---@type Widget[]
    local comboChips = {}
    for _, cb in ipairs(activeCombos) do
        local cName = HUDTheme.SafeText(cb.name or cb.title or cb.id or "时代飞轮")
        local cMult = cb.mult_label or cb.mult_text or formatMult(cb.mult_value or cb.mult or cb.multiplier)
        local text = (cMult ~= "" and (cName .. " " .. cMult)) or cName
        table.insert(comboChips, HUDTheme.TagBadge(text, "amber"))
    end
    if #comboChips == 0 then
        table.insert(comboChips, HUDTheme.TagBadge("未激活组合飞轮（装配 2 枚关联词条触发）", "muted"))
    end

    local comboBanner = UI.Panel({
        id = "synergy_combo_banner",
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 7,
        gap = 4,
        borderRadius = 11,
        backgroundColor = { 34, 28, 20, 232 },
        borderColor = #activeCombos > 0 and COLORS.warmOrange or COLORS.glassBorderStrong,
        borderWidth = 1,
        borderLeftWidth = 3,
        borderLeftColor = #activeCombos > 0 and COLORS.warmOrange or COLORS.techBlue,
        children = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "center",
                gap = 6,
                flexWrap = "wrap",
                children = {
                    VectorIcons.Icon("sparkle", { size = 14, color = COLORS.warmAmber }),
                    HUDTheme.Text({
                        text = string.format("时代风口词条盘 · %d 格", maxSlots),
                        fontSize = FONT_SIZE.SUBTITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                    }),
                    UI.Spacer(),
                    HUDTheme.TagBadge("商业归肉鸽 · 道德归伤疤", "purple"),
                },
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                flexWrap = "wrap",
                gap = 6,
                children = comboChips,
            }),
            HUDTheme.MultilineLabel({
                text = buildMultiplierSummary(multipliers, dv.flywheel_summary),
                fontSize = FONT_SIZE.CAPTION,
                fontColor = COLORS.textSecondary,
                width = "100%",
                lineHeight = 1.24,
            }),
        },
    })

    -- 2. 已装备词条槽网格（每行 2–3 格，点击已装槽位可一键卸下）
    local colsPerRow = (maxSlots >= 5) and 3 or 2
    ---@type Widget[]
    local slotRows = {}
    local idx = 1
    while idx <= maxSlots do
        ---@type Widget[]
        local rowKids = {}
        for col = 0, colsPerRow - 1 do
            local sIdx = idx + col
            if sIdx <= maxSlots then
                local sc = slotCards[sIdx]
                if sc ~= nil then
                    local _, aMeta = resolveArchetype(sc.archetype or sc.school or sc.category)
                    local badgeTxt = sc.mult_label or sc.mult_text or sc.badge or formatMult(sc.mult or sc.multiplier) or sc.category or "生效"
                    local slotEffect = (type(sc.effect_summary) == "string" and sc.effect_summary ~= "") and HUDTheme.SafeText(sc.effect_summary) or "点击卸下此槽"
                    table.insert(rowKids, UI.Panel({
                        id = "synergy_slot_" .. tostring(sIdx),
                        flexGrow = 1,
                        flexBasis = 0,
                        minHeight = 62,
                        paddingHorizontal = 9,
                        paddingVertical = 5,
                        gap = 2,
                        borderRadius = 10,
                        backgroundColor = aMeta.bg,
                        borderColor = aMeta.color,
                        borderWidth = 2,
                        pointerEvents = "auto",
                        onClick = function()
                            if type(cbs.onUnequipSlot) == "function" then
                                cbs.onUnequipSlot(sIdx)
                            end
                        end,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                justifyContent = "space-between",
                                gap = 4,
                                pointerEvents = "none",
                                children = {
                                    HUDTheme.TagBadge(aMeta.label, aMeta.tone),
                                    HUDTheme.Text({
                                        text = HUDTheme.SafeText(badgeTxt),
                                        fontSize = FONT_SIZE.CAPTION,
                                        fontWeight = "bold",
                                        fontColor = COLORS.textGold,
                                    }),
                                },
                            }),
                            HUDTheme.Text({
                                text = HUDTheme.SafeText(sc.name or sc.title or sc.id),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.text,
                                pointerEvents = "none",
                            }),
                            HUDTheme.Text({
                                text = slotEffect,
                                fontSize = FONT_SIZE.TINY,
                                fontColor = COLORS.textSecondary,
                                pointerEvents = "none",
                            }),
                        },
                    }))
                else
                    table.insert(rowKids, UI.Panel({
                        id = "synergy_slot_" .. tostring(sIdx),
                        flexGrow = 1,
                        flexBasis = 0,
                        minHeight = 48,
                        paddingHorizontal = 9,
                        paddingVertical = 5,
                        gap = 1,
                        borderRadius = 10,
                        backgroundColor = { 22, 19, 17, 176 },
                        borderColor = COLORS.glassBorder,
                        borderWidth = 1,
                        justifyContent = "center",
                        alignItems = "center",
                        pointerEvents = "none",
                        children = {
                            HUDTheme.Text({
                                text = string.format("+ 空词条槽 0%d", sIdx),
                                fontSize = FONT_SIZE.CAPTION,
                                fontWeight = "bold",
                                fontColor = COLORS.textMuted,
                            }),
                            HUDTheme.Text({
                                text = "点下方词条卡一键装配",
                                fontSize = FONT_SIZE.TINY,
                                fontColor = COLORS.textMuted,
                            }),
                        },
                    }))
                end
            end
        end
        table.insert(slotRows, UI.Panel({
            width = "100%",
            flexDirection = "row",
            gap = 7,
            children = rowKids,
        }))
        idx = idx + colsPerRow
    end

    -- 3. 中部：流派筛选 + 商业词条卡池
    local activeFilter = "all"
    local cardPoolHost = UI.Panel({ width = "100%", gap = 6 })
    ---@type table<string, Panel>
    local filterBtns = {}
    ---@type table<string, Label>
    local filterLbls = {}

    local function renderCardPool(filterKey)
        activeFilter = filterKey
        for k, b in pairs(filterBtns) do
            local act = (k == activeFilter)
            b.props.backgroundColor = act and COLORS.warmOrangeSoft or COLORS.glassCard
            b.props.borderColor = act and COLORS.warmOrange or COLORS.glassBorder
            if filterLbls[k] ~= nil then
                filterLbls[k].props.fontColor = act and COLORS.textGold or COLORS.textSecondary
            end
        end

        cardPoolHost:ClearChildren()
        local shown = 0
        for _, card in ipairs(rawCards) do
            if type(card) == "table" and card.id ~= nil then
                local cid = tostring(card.id)
                local grp, aMeta = resolveArchetype(card.archetype or card.school or card.category)
                if filterKey == "all" or filterKey == grp then
                    shown = shown + 1
                    local eqSlot = equippedSlotOf[cid]
                    local unlocked = (card.unlocked ~= false)
                    local multBadge = card.mult_label or card.mult_text or card.badge or formatMult(card.mult or card.multiplier)
                    local lockedHint = (type(card.unlock_hint) == "string" and card.unlock_hint ~= "") and card.unlock_hint
                        or (type(card.unlock_year) == "number" and string.format("%d年解锁", math.floor(card.unlock_year)) or "未解锁")
                    local rightLabel = eqSlot ~= nil and string.format("槽%d·卸下", eqSlot)
                        or (unlocked and (multBadge ~= "" and (multBadge .. " · 装备") or "一键装备")
                        or HUDTheme.SafeText(lockedHint))
                    local accentKey = (grp == "opc") and "blue" or ((grp == "subsidy") and "red" or "orange")
                    local effSum = (type(card.effect_summary) == "string" and card.effect_summary ~= "") and card.effect_summary or nil
                    local rawDesc = card.desc or card.effect_desc or card.summary or ""
                    local combinedSub = (effSum ~= nil and rawDesc ~= "") and (effSum .. " · " .. rawDesc) or (effSum or rawDesc)

                    cardPoolHost:AddChild(HUDTheme.CardButton({
                        id = "synergy_card_" .. cid,
                        tag = eqSlot ~= nil and "已装配" or aMeta.label,
                        tagTone = eqSlot ~= nil and "green" or aMeta.tone,
                        title = HUDTheme.SafeText(card.name or card.title or cid),
                        subtitle = HUDTheme.SafeWrapText(combinedSub),
                        badgeRight = rightLabel,
                        selected = (eqSlot ~= nil),
                        disabled = (not unlocked) and (type(cbs.onUnlockCard) ~= "function"),
                        accent = eqSlot ~= nil and "green" or accentKey,
                        onClick = function()
                            if not unlocked then
                                if type(cbs.onUnlockCard) == "function" then
                                    cbs.onUnlockCard(cid)
                                end
                                return
                            end
                            if eqSlot ~= nil then
                                if type(cbs.onUnequipSlot) == "function" then
                                    cbs.onUnequipSlot(eqSlot)
                                end
                            elseif type(cbs.onEquipCard) == "function" then
                                cbs.onEquipCard(cid, firstEmptySlot or maxSlots)
                            end
                        end,
                    }))
                end
            end
        end

        if shown == 0 then
            cardPoolHost:AddChild(HUDTheme.MultilineLabel({
                text = "该流派暂无可用词条，推进时代与夜市/创业事件即可陆续解锁新商业词条。",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.textSecondary,
                width = "100%",
            }))
        end
    end

    local filterDefs = {
        { id = "all", label = "全部流派" },
        { id = "assassin", label = "冷面刺客" },
        { id = "subsidy", label = "补贴杠杆" },
        { id = "opc", label = "一人公司" },
    }
    ---@type Widget[]
    local filterBarKids = {}
    for _, fd in ipairs(filterDefs) do
        local lbl = HUDTheme.Text({
            text = fd.label,
            fontSize = FONT_SIZE.CAPTION,
            fontWeight = "bold",
            fontColor = COLORS.textSecondary,
            pointerEvents = "none",
        })
        local btn = UI.Panel({
            id = "synergy_filter_" .. fd.id,
            flexGrow = 1,
            flexBasis = 0,
            minHeight = 44,
            borderRadius = 8,
            backgroundColor = COLORS.glassCard,
            borderColor = COLORS.glassBorder,
            borderWidth = 1,
            justifyContent = "center",
            alignItems = "center",
            pointerEvents = "auto",
            onClick = function()
                renderCardPool(fd.id)
            end,
            children = { lbl },
        })
        filterBtns[fd.id] = btn
        filterLbls[fd.id] = lbl
        table.insert(filterBarKids, btn)
    end
    renderCardPool("all")

    -- 4. 底部：红色锁定「灵魂伤疤栏」（道德捷径不可卸下，视觉强化代价感）
    ---@type Widget[]
    local scarItems = {}
    for si, sc in ipairs(scars) do
        local sTitle = type(sc) == "table" and (sc.label or sc.title or sc.name or sc.id) or tostring(sc)
        local sBaseDesc = type(sc) == "table" and (sc.desc or sc.consequence or sc.text or "这道捷径留下的裂痕，会在未来某晚被重新提起。") or ""
        local sPenalty = (type(sc) == "table" and type(sc.penalty_hint) == "string" and sc.penalty_hint ~= "") and (" · " .. sc.penalty_hint) or ""
        local sDesc = sBaseDesc .. sPenalty
        local sYear = (type(sc) == "table" and type(sc.year) == "number") and string.format("%d 年烙印", math.floor(sc.year)) or "永久烙印"
        table.insert(scarItems, UI.Panel({
            id = "synergy_scar_" .. tostring(si),
            width = "100%",
            paddingHorizontal = 10,
            paddingVertical = 7,
            gap = 3,
            borderRadius = 8,
            backgroundColor = { 58, 18, 22, 224 },
            borderColor = COLORS.danger,
            borderWidth = 1,
            children = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    gap = 6,
                    children = {
                        VectorIcons.Icon("lock", { size = 13, color = COLORS.danger }),
                        HUDTheme.TagBadge(sYear, "red"),
                        HUDTheme.Text({
                            text = HUDTheme.SafeText(sTitle),
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = { 255, 206, 200, 255 },
                            flexGrow = 1,
                            flexShrink = 1,
                        }),
                        HUDTheme.Text({
                            text = "不可卸下",
                            fontSize = FONT_SIZE.TINY,
                            fontWeight = "bold",
                            fontColor = COLORS.danger,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = HUDTheme.SafeWrapText(sDesc),
                    fontSize = FONT_SIZE.CAPTION,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.32,
                }),
            },
        }))
    end

    if #scarItems == 0 then
        table.insert(scarItems, HUDTheme.MultilineLabel({
            text = "暂无道德伤疤 · 底线尚存。商业词条可自由切换，但预制料、压榨伙伴与 AI 替回留下的裂痕将永久锁死在此。",
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.textMuted,
            width = "100%",
            lineHeight = 1.36,
        }))
    end

    local scarsChamber = UI.Panel({
        id = "synergy_scars_box",
        width = "100%",
        overflow = "hidden",
        borderRadius = 11,
        backgroundColor = { 34, 16, 18, 226 },
        borderColor = #scars > 0 and COLORS.danger or { 196, 78, 74, 96 },
        borderWidth = #scars > 0 and 2 or 1,
        children = {
            VectorIcons.HazardRibbon({
                height = 6,
                primaryColor = COLORS.stampRed,
                secondaryColor = { 44, 22, 24, 240 },
            }),
            UI.Panel({
                width = "100%",
                paddingHorizontal = 11,
                paddingVertical = 6,
                gap = 4,
                children = {
                    UI.Panel({
                        width = "100%",
                        flexDirection = "row",
                        alignItems = "center",
                        justifyContent = "space-between",
                        children = {
                            UI.Panel({
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    VectorIcons.Icon("lock", { size = 14, color = COLORS.danger }),
                                    HUDTheme.Text({
                                        text = string.format("灵魂伤疤栏（%d 处永久烙印）", #scars),
                                        fontSize = FONT_SIZE.BODY_SMALL,
                                        fontWeight = "bold",
                                        fontColor = #scars > 0 and COLORS.danger or COLORS.textSecondary,
                                    }),
                                },
                            }),
                            HUDTheme.TagBadge("道德不可逆 · 不可卸下", "red"),
                        },
                    }),
                    UI.Panel({
                        width = "100%",
                        gap = 4,
                        children = scarItems,
                    }),
                },
            }),
        },
    })

    -- 首屏即一眼同框：商业词条飞轮槽 → 红黑警戒「灵魂伤疤栏」→ 流派筛选与下方词条卡池
    return UI.Panel({
        id = "synergy_deck_root",
        width = "100%",
        gap = 7,
        paddingBottom = 8,
        children = {
            comboBanner,
            UI.Panel({ width = "100%", gap = 5, children = slotRows }),
            scarsChamber,
            UI.Panel({ width = "100%", flexDirection = "row", gap = 6, children = filterBarKids }),
            cardPoolHost,
        },
    })
end

--- 构造独立「时代风口词条盘」弹窗（供 ContextModal:ShowSynergyDeck 与 DevTimeConsole 直开）
---@param deckView table|nil
---@param callbacks? table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function SynergyDeckModal.BuildModal(deckView, callbacks, closeFn)
    local dv = type(deckView) == "table" and deckView or {}
    local year = math.floor(tonumber(dv.eraYear or dv.year) or 2015)
    local pal = HUDTheme.GetEraPalette(year)

    return HUDTheme.GlassPanel({
        id = "modalSynergyDeck",
        width = 740,
        maxWidth = "96%",
        height = 636,
        maxHeight = "95%",
        paddingHorizontal = 18,
        paddingVertical = 12,
        gap = 8,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 152 },
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingBottom = 7,
                borderBottomWidth = 1,
                borderBottomColor = COLORS.glassBorder,
                children = {
                    HUDTheme.TagBadge("风口词条盘", "amber"),
                    HUDTheme.Text({
                        text = string.format("%d 年 · 时代商业词条与灵魂伤疤", year),
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                    HUDTheme.CloseButton("modal_btn_close", function()
                        closeFn(true)
                    end),
                },
            }),
            UI.ScrollView({
                id = "synergy_deck_scroll",
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = {
                    SynergyDeckModal.BuildDeckView(dv, callbacks),
                },
            }),
        },
    })
end

--- 格式化飞轮预告文案：在全角/半角冒号后自然分段，避免硬折列宽导致孤立感叹号或二次断行
---@param rawCombo string
---@return string
local function formatPreviewCombo(rawCombo)
    local clean = HUDTheme.SafeWrapText(rawCombo)
    local _, sepEnd = string.find(clean, "：", 1, true)
    if sepEnd == nil then
        _, sepEnd = string.find(clean, ":", 1, true)
    end
    if sepEnd ~= nil and sepEnd < #clean then
        local head = string.sub(clean, 1, sepEnd)
        local tail = string.sub(clean, sepEnd + 1):gsub("^[ \t]+", "")
        if tail ~= "" then
            return head .. "\n" .. tail
        end
    end
    return clean
end

--- 构造里程碑「时代风口 · 三选一」轻肉鸽发牌弹窗（3 张横排流派选卡 + 激活飞轮预览闪标）
---@param choices table[]
---@param deckView table|nil
---@param onPick fun(cardId: string, card: table)
---@param onSkip? fun()
---@param opts? { title?: string, subtitle?: string, eraYear?: integer }
---@return Panel
function SynergyDeckModal.BuildDraftModal(choices, deckView, onPick, onSkip, opts)
    local list = type(choices) == "table" and choices or {}
    local dv = type(deckView) == "table" and deckView or {}
    local cfg = opts or {}
    local year = math.floor(tonumber(cfg.eraYear or dv.eraYear or dv.year) or 2015)
    local pal = HUDTheme.GetEraPalette(year)
    local maxSlots = math.max(4, math.min(6, math.floor(tonumber(dv.max_slots or dv.slot_count) or 4)))
    local eqCount = math.floor(tonumber(dv.equipped_count) or 0)
    local titleStr = HUDTheme.SafeText(cfg.title or string.format("%d 年 · 时代风口词条三选一", year))
    local subStr = HUDTheme.SafeText(cfg.subtitle
        or (dv.flywheel_summary and tostring(dv.flywheel_summary))
        or string.format("当前词条盘 %d/%d 格 · 挑选 1 枚商业词条直接装配并激活时代流派连乘！", eqCount, maxSlots))

    ---@type Widget[]
    local cardCols = {}
    local drawCount = math.min(3, #list)
    for i = 1, drawCount do
        local c = list[i]
        if type(c) == "table" then
            local cid = tostring(c.id or ("draft_" .. tostring(i)))
            local grp, aMeta = resolveArchetype(c.archetype or c.school or c.category)
            local previewCombo = c.previewCombo or c.preview_combo or c.combo_preview
            local hasCombo = (type(previewCombo) == "string" and previewCombo ~= "")
            -- 去掉过窄硬折列宽，交由 NanoVG 按卡片宽度单次自然折行，彻底消灭中文二次断行孤字！
            local effSummary = HUDTheme.SafeWrapText(c.effect_summary or c.effect_desc or c.mult_label or "商业词条增益")
            local descText = HUDTheme.SafeWrapText(c.desc or c.summary or "紧跟当下风口，沉淀可复用的商业杠杆。")
            local accentBorder = hasCombo and COLORS.textGold or aMeta.color

            ---@type Widget[]
            local colKids = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    alignItems = "center",
                    justifyContent = "space-between",
                    gap = 4,
                    children = {
                        HUDTheme.TagBadge(c.archetype_label or aMeta.label, aMeta.tone),
                        HUDTheme.Text({
                            text = HUDTheme.SafeText(c.category or "商业词条"),
                            fontSize = FONT_SIZE.TINY,
                            fontWeight = "bold",
                            fontColor = COLORS.textMuted,
                        }),
                    },
                }),
                HUDTheme.Text({
                    text = HUDTheme.SafeText(c.name or c.title or cid),
                    fontSize = FONT_SIZE.TITLE,
                    fontWeight = "bold",
                    fontColor = COLORS.textGold,
                }),
                UI.Panel({
                    width = "100%",
                    paddingHorizontal = 9,
                    paddingVertical = 7,
                    borderRadius = 8,
                    backgroundColor = { 18, 15, 13, 210 },
                    borderColor = { aMeta.color[1], aMeta.color[2], aMeta.color[3], 130 },
                    borderWidth = 1,
                    children = {
                        HUDTheme.MultilineLabel({
                            text = effSummary,
                            fontSize = FONT_SIZE.BODY_SMALL,
                            fontWeight = "bold",
                            fontColor = COLORS.textCash,
                            width = "100%",
                            lineHeight = 1.28,
                        }),
                    },
                }),
                HUDTheme.MultilineLabel({
                    text = descText,
                    fontSize = FONT_SIZE.CAPTION,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                    lineHeight = 1.34,
                }),
            }

            if hasCombo then
                table.insert(colKids, UI.Panel({
                    id = "synergy_draft_combo_" .. tostring(i),
                    width = "100%",
                    paddingHorizontal = 8,
                    paddingVertical = 6,
                    gap = 5,
                    borderRadius = 8,
                    backgroundColor = { 76, 46, 14, 240 },
                    borderColor = COLORS.textGold,
                    borderWidth = 1,
                    flexDirection = "row",
                    alignItems = "center",
                    children = {
                        VectorIcons.Icon("sparkle", { size = 14, color = COLORS.textGold }),
                        HUDTheme.MultilineLabel({
                            text = formatPreviewCombo(previewCombo),
                            fontSize = FONT_SIZE.CAPTION,
                            fontWeight = "bold",
                            fontColor = COLORS.textGold,
                            flexGrow = 1,
                            flexShrink = 1,
                            lineHeight = 1.24,
                        }),
                    },
                }))
            end

            table.insert(colKids, UI.Spacer())
            table.insert(colKids, UI.Button({
                id = "synergy_draft_pick_" .. tostring(i),
                text = hasCombo and "装上引爆飞轮" or "选入词条盘",
                variant = hasCombo and "primary" or ((grp == "opc") and "secondary" or "primary"),
                width = "100%",
                height = 44,
                onClick = function()
                    if type(onPick) == "function" then
                        onPick(cid, c)
                    end
                end,
            }))

            table.insert(cardCols, UI.Panel({
                id = "synergy_draft_opt_" .. tostring(i),
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 292,
                paddingHorizontal = 12,
                paddingVertical = 11,
                gap = 7,
                borderRadius = 12,
                backgroundColor = aMeta.bg,
                borderColor = accentBorder,
                borderWidth = hasCombo and 2 or 1,
                pointerEvents = "auto",
                onClick = function()
                    if type(onPick) == "function" then
                        onPick(cid, c)
                    end
                end,
                children = colKids,
            }))
        end
    end

    if #cardCols == 0 then
        table.insert(cardCols, HUDTheme.MultilineLabel({
            text = "当前时代可发牌词条已全部集齐，可在手账「时代风口词条盘」中自由换装流派！",
            fontSize = FONT_SIZE.BODY,
            fontColor = COLORS.textSecondary,
            width = "100%",
        }))
    end

    return HUDTheme.GlassPanel({
        id = "modalSynergyDraft",
        width = 856,
        maxWidth = "96%",
        paddingHorizontal = 20,
        paddingVertical = 16,
        gap = 12,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 186 },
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
                    VectorIcons.Icon("sparkle", { size = 16, color = COLORS.textGold }),
                    HUDTheme.TagBadge("风口发牌", "amber"),
                    HUDTheme.Text({
                        text = titleStr,
                        fontSize = FONT_SIZE.HEADLINE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                    HUDTheme.TagBadge(string.format("%d/%d 槽位", eqCount, maxSlots), "blue"),
                },
            }),
            HUDTheme.MultilineLabel({
                text = subStr,
                fontSize = FONT_SIZE.BODY_SMALL,
                fontColor = COLORS.textSecondary,
                width = "100%",
                lineHeight = 1.32,
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "stretch",
                gap = 10,
                children = cardCols,
            }),
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "flex-end",
                alignItems = "center",
                paddingTop = 4,
                children = {
                    UI.Button({
                        id = "synergy_draft_btn_skip",
                        text = "暂不装配 · 稍后挑选",
                        variant = "secondary",
                        height = 44,
                        onClick = function()
                            if type(onSkip) == "function" then
                                onSkip()
                            end
                        end,
                    }),
                },
            }),
        },
    })
end

return SynergyDeckModal
