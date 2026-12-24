-- ============================================================================
-- scripts/ui/modals/LifeArchiveModal.lua
-- 《如果当年》人生手账与人物羁绊档案（5 Tab 全做实 + 杂志风 NPC 人物志）
-- 支持：
--   - story-lead NpcDossierView 协议（v.npcDossiers：圆形透明立绘头像、动态时代身份、
--     好感/信任双进度条、立场摘要、秘密解锁条目、命运线索、脉冲「触发专属剧场」钮）
--   - 100% 兼容既有 v.npcPerks / v.npcRelationQuests 与所有既有 Widget ID
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local MotionKit = require("ui.MotionKit")
local VectorIcons = require("ui.VectorIcons")
local PortraitCatalog = require("ui.PortraitCatalog")
local SynergyDeckModal = require("ui.modals.SynergyDeckModal")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class LifeArchiveModal
local LifeArchiveModal = {}

---@param label string
---@param value string
---@param valColor? RGBAColor
---@return Panel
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

--- 构造杂志级 NPC 人物志卡片（消费 story-lead NpcDossierView）
---@param d table
---@param cbs table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
local function buildNpcDossierCard(d, cbs, closeFn)
    local npcId = tostring(d.id or d.npcId or "unknown")
    local name = HUDTheme.SafeText(d.name or npcId)
    local role = HUDTheme.SafeText(d.currentRole or d.role or "街区熟人")
    local tier = HUDTheme.CleanTagText(d.tierLabel or "相识")
    local rel = math.max(0, math.min(100, math.floor(tonumber(d.relation) or 0)))
    local trust = math.max(0, math.min(100, math.floor(tonumber(d.trust) or rel)))
    local hasArc = (type(d.pendingArcSceneId) == "string" and d.pendingArcSceneId ~= "")

    local avatar = PortraitCatalog.CreatePortrait({
        npcId = npcId,
        portraitKey = d.portraitKey,
        name = name,
        mode = "avatar",
        width = 48,
        height = 48,
    })

    ---@type Widget[]
    local bodyKids = {
        UI.Panel({
            width = "100%",
            flexDirection = "row",
            alignItems = "center",
            gap = 10,
            children = {
                avatar,
                UI.Panel({
                    flexGrow = 1,
                    flexShrink = 1,
                    gap = 4,
                    children = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            flexWrap = "wrap",
                            children = {
                                HUDTheme.Text({
                                    text = name,
                                    fontSize = FONT_SIZE.TITLE,
                                    fontWeight = "bold",
                                    fontColor = COLORS.textGold,
                                }),
                                HUDTheme.TagBadge(tier, rel >= 70 and "amber" or "blue"),
                                HUDTheme.Text({
                                    text = role,
                                    fontSize = FONT_SIZE.CAPTION,
                                    fontColor = COLORS.textSecondary,
                                    flexShrink = 1,
                                }),
                            },
                        }),
                        -- 好感 × 信任双进度条
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            gap = 10,
                            children = {
                                UI.Panel({
                                    flexGrow = 1,
                                    flexBasis = 0,
                                    gap = 2,
                                    children = {
                                        UI.Panel({
                                            width = "100%",
                                            flexDirection = "row",
                                            justifyContent = "space-between",
                                            children = {
                                                HUDTheme.Text({ text = "好感", fontSize = FONT_SIZE.TINY, fontColor = COLORS.warmAmber }),
                                                HUDTheme.Text({ text = tostring(rel), fontSize = FONT_SIZE.TINY, fontWeight = "bold", fontColor = COLORS.warmAmber }),
                                            },
                                        }),
                                        UI.ProgressBar({
                                            width = "100%",
                                            height = 5,
                                            value = rel / 100.0,
                                            max = 1.0,
                                            borderRadius = 3,
                                            trackBgColor = { 255, 244, 228, 26 },
                                            fillColor = COLORS.warmOrange,
                                        }),
                                    },
                                }),
                                UI.Panel({
                                    flexGrow = 1,
                                    flexBasis = 0,
                                    gap = 2,
                                    children = {
                                        UI.Panel({
                                            width = "100%",
                                            flexDirection = "row",
                                            justifyContent = "space-between",
                                            children = {
                                                HUDTheme.Text({ text = "信任", fontSize = FONT_SIZE.TINY, fontColor = COLORS.techBlue }),
                                                HUDTheme.Text({ text = tostring(trust), fontSize = FONT_SIZE.TINY, fontWeight = "bold", fontColor = COLORS.techBlue }),
                                            },
                                        }),
                                        UI.ProgressBar({
                                            width = "100%",
                                            height = 5,
                                            value = trust / 100.0,
                                            max = 1.0,
                                            borderRadius = 3,
                                            trackBgColor = { 255, 244, 228, 26 },
                                            fillColor = COLORS.techBlue,
                                        }),
                                    },
                                }),
                            },
                        }),
                    },
                }),
            },
        }),
    }

    if type(d.stanceSummary) == "string" and d.stanceSummary ~= "" then
        table.insert(bodyKids, HUDTheme.MultilineLabel({
            text = "「" .. HUDTheme.SafeText(d.stanceSummary) .. "」",
            fontSize = FONT_SIZE.BODY_SMALL,
            fontColor = COLORS.text,
            width = "100%",
            lineHeight = 1.38,
        }))
    end

    -- 人物心事与秘密碎片
    local secrets = type(d.secrets) == "table" and d.secrets or {}
    if #secrets > 0 then
        ---@type Widget[]
        local secRows = {}
        for _, sc in ipairs(secrets) do
            local unl = sc.unlocked == true
            table.insert(secRows, UI.Panel({
                width = "100%",
                flexDirection = "row",
                alignItems = "flex-start",
                gap = 6,
                children = {
                    VectorIcons.Icon(unl and "sparkle" or "lock", {
                        size = 12,
                        color = unl and COLORS.warmAmber or COLORS.textMuted,
                    }),
                    HUDTheme.MultilineLabel({
                        text = unl
                            and (HUDTheme.SafeText(sc.title or "记忆碎片") .. "：" .. HUDTheme.SafeText(sc.text or ""))
                            or (HUDTheme.SafeText(sc.title or "未揭晓心事") .. "（继续同行与倾听即可解锁）"),
                        fontSize = FONT_SIZE.CAPTION,
                        fontColor = unl and COLORS.textSecondary or COLORS.textMuted,
                        flexGrow = 1,
                        flexShrink = 1,
                    }),
                },
            }))
        end
        table.insert(bodyKids, UI.Panel({
            width = "100%",
            paddingHorizontal = 10,
            paddingVertical = 5,
            gap = 3,
            borderRadius = 8,
            backgroundColor = { 20, 17, 15, 196 },
            borderColor = COLORS.glassBorder,
            borderWidth = 1,
            children = secRows,
        }))
    end

    if type(d.fateHint) == "string" and d.fateHint ~= "" then
        table.insert(bodyKids, HUDTheme.MultilineLabel({
            text = "命运走向 · " .. HUDTheme.SafeText(d.fateHint),
            fontSize = FONT_SIZE.CAPTION,
            fontColor = COLORS.eraPurple,
            width = "100%",
        }))
    end

    if hasArc and type(cbs.onTriggerNpcArc) == "function" then
        local arcBtn = HUDTheme.ActionButton({
            id = "life_btn_arc_" .. npcId,
            text = "触发专属人物剧场 · " .. name,
            variant = "primary",
            onClick = function()
                closeFn(false)
                cbs.onTriggerNpcArc(npcId, d.pendingArcSceneId)
            end,
        })
        MotionKit.PulseSubtle(arcBtn, 0.88, 1.0, 1.8)
        table.insert(bodyKids, arcBtn)
    end

    return UI.Panel({
        id = "npc_dossier_" .. npcId,
        width = "100%",
        paddingHorizontal = 12,
        paddingVertical = 8,
        gap = 5,
        borderRadius = 11,
        backgroundColor = hasArc and { 42, 32, 22, 232 } or COLORS.glassCard,
        borderColor = hasArc and COLORS.warmOrange or COLORS.glassBorderStrong,
        borderWidth = hasArc and 2 or 1,
        children = bodyKids,
    })
end

--- 构建「人生手账与羁绊档案」5 Tab 面板
---@param view table
---@param callbacks? table
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function LifeArchiveModal.BuildLifePanel(view, callbacks, closeFn)
    local v = view or {}
    local cbs = callbacks or {}
    local year = math.floor(tonumber(v.eraYear) or 2015)
    local day = math.floor(tonumber(v.day) or 1)
    local pal = HUDTheme.GetEraPalette(year)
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
            btn.props.backgroundColor = isAct and pal.accentSoft or COLORS.glassCard
            btn.props.borderColor = isAct and pal.accent or COLORS.glassBorder
            if tabLbls[id] then
                tabLbls[id].props.fontColor = isAct and pal.accent or COLORS.textSecondary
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
                    infoTile("亲情/挚友", string.format("家%d · 友%d", familyRel, friendCount), COLORS.textGold),
                },
            }))

            -- 分阶段遗憾进度卡片
            local rp = type(v.regretProgress) == "table" and v.regretProgress or nil
            local reg = type(v.regret) == "table" and v.regret or nil
            local regTitle = (rp and rp.title) or (reg and reg.title) or "尚未刻录心愿"
            local regDesc = (rp and rp.stage_desc) or (reg and reg.hint) or "继续推进街区人生，逐步弥补当年遗憾。"
            local regProg = "进行中"
            if rp then
                if rp.completed == true then
                    regProg = "已弥补"
                else
                    local sIdx = math.floor(tonumber(rp.stage_index) or 1)
                    local sTot = math.max(1, math.floor(tonumber(rp.stage_total) or 1))
                    regProg = string.format("阶段 %d/%d", sIdx, sTot)
                end
            elseif reg and reg.progressText then
                regProg = HUDTheme.CleanTagText(reg.progressText)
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
                        HUDTheme.TagBadge("当年遗憾", "purple"),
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
                paddingVertical = 10,
                gap = 5,
                borderRadius = 10,
                backgroundColor = COLORS.glassCard,
                borderColor = COLORS.eraPurple,
                borderWidth = 1,
                borderLeftWidth = 3,
                borderLeftColor = COLORS.eraPurple,
                children = regChildren,
            }))

            if type(v.eraBranches) == "table" then
                ---@type Widget[]
                local branchChips = {}
                for bk, bv in pairs(v.eraBranches) do
                    local lbl = type(bv) == "table" and (bv.branch_tag or bv.title or tostring(bk)) or tostring(bv)
                    if lbl ~= "" and lbl ~= "true" then
                        table.insert(branchChips, HUDTheme.TagBadge(HUDTheme.SafeText(lbl), "blue"))
                    end
                end
                if #branchChips > 0 then
                    tabContentHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 11,
                        paddingVertical = 8,
                        gap = 5,
                        borderRadius = 10,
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
            -- 紧凑单行身心状态 + 探亲/休养快捷栏（给下方 NPC 人物志留出充裕一屏空间）
            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                paddingHorizontal = 10,
                paddingVertical = 6,
                borderRadius = 10,
                backgroundColor = COLORS.glassBgLight,
                borderColor = COLORS.glassBorder,
                borderWidth = 1,
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                children = {
                    UI.Panel({
                        flexGrow = 1,
                        flexShrink = 1,
                        flexDirection = "row",
                        alignItems = "center",
                        gap = 10,
                        flexWrap = "wrap",
                        children = {
                            HUDTheme.Text({
                                text = string.format("健康 %d", health),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = health >= 60 and COLORS.success or COLORS.danger,
                            }),
                            HUDTheme.Text({
                                text = string.format("亲情 %d", familyRel),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = familyRel >= 60 and COLORS.warmAmber or COLORS.danger,
                            }),
                            HUDTheme.Text({
                                text = string.format("房产 %d套", ownedHouses),
                                fontSize = FONT_SIZE.BODY_SMALL,
                                fontWeight = "bold",
                                fontColor = COLORS.textGold,
                            }),
                        },
                    }),
                    UI.Button({
                        id = "life_btn_visit_parents",
                        text = "探亲 +亲情",
                        variant = "primary",
                        height = 44,
                        onClick = function()
                            if type(cbs.onVisitParents) == "function" then
                                cbs.onVisitParents()
                            end
                        end,
                    }),
                    UI.Button({
                        id = "life_btn_rest",
                        text = "休养 +健康",
                        variant = "success",
                        height = 44,
                        onClick = function()
                            if type(cbs.onRestAndRecover) == "function" then
                                cbs.onRestAndRecover()
                            end
                        end,
                    }),
                },
            }))

            -- 优先展示 story-lead 杂志风 NPC 人物志（NpcDossierView[]）
            local dossiers = type(v.npcDossiers) == "table" and v.npcDossiers or {}
            if #dossiers > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "人物羁绊志 · 同行者档案与专属剧场",
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.warmAmber,
                    marginTop = 2,
                }))
                for _, d in ipairs(dossiers) do
                    tabContentHost:AddChild(buildNpcDossierCard(d, cbs, closeFn))
                end
            end

            -- 房产置业列表
            local houses = type(v.housingOptions) == "table" and v.housingOptions or {}
            if #houses > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "城市置业 · 房产计入终局净资产并自动结算按揭",
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.textGold,
                    marginTop = 3,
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
                        tag = owned and "已置业" or (canBuy and "可首付" or "资金不足"),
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

            -- 伙伴好感特权（全量配圆头像升级呈现，保留所有 life_btn_perk_* ID）
            local perks = type(v.npcPerks) == "table" and v.npcPerks or {}
            if #perks > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "伙伴羁绊与好感特权",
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
                    local avatar = PortraitCatalog.CreatePortrait({
                        npcId = pk.npc_id,
                        name = pk.name,
                        mode = "avatar",
                        width = 42,
                        height = 42,
                    })
                    ---@type Widget[]
                    local pkRight = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 6,
                            flexWrap = "wrap",
                            children = {
                                HUDTheme.TagBadge(unlocked and "已解锁" or string.format("好感 %d/%d", rel, req), unlocked and "green" or "muted"),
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
                    ---@type Widget[]
                    local cardKids = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 10,
                            children = {
                                avatar,
                                UI.Panel({ flexGrow = 1, flexShrink = 1, gap = 3, children = pkRight }),
                            },
                        }),
                    }
                    if hasAct then
                        table.insert(cardKids, UI.Button({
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
                        paddingHorizontal = 11,
                        paddingVertical = 8,
                        gap = 6,
                        borderRadius = 10,
                        backgroundColor = unlocked and { 22, 42, 38, 218 } or COLORS.glassCard,
                        borderColor = unlocked and COLORS.success or COLORS.glassBorder,
                        borderWidth = 1,
                        children = cardKids,
                    }))
                end
            end

            -- 关系链支线进度摘要
            local relQuests = type(v.npcRelationQuests) == "table" and v.npcRelationQuests or {}
            if #relQuests > 0 then
                tabContentHost:AddChild(HUDTheme.Text({
                    text = "好感关系支线",
                    fontSize = FONT_SIZE.CAPTION,
                    fontWeight = "bold",
                    fontColor = COLORS.eraPurple,
                    marginTop = 4,
                }))
                for _, rq in ipairs(relQuests) do
                    local stTag = (rq.status == "COMPLETED") and "已完成"
                        or ((rq.status == "ACTIVE") and "进行中" or string.format("需好感 %d", math.floor(tonumber(rq.req_relation) or 50)))
                    local stTone = (rq.status == "COMPLETED") and "green" or ((rq.status == "ACTIVE") and "amber" or "muted")
                    tabContentHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 11,
                        paddingVertical = 8,
                        gap = 3,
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
            -- 二级切换：「时代风口词条盘」|「经营蓝图树」（复活 BlueprintTreeService 科技树消化蓝图点，同时 100% 保留 life_tab_blueprint 与 bp_node_* 节点）
            local deckData = type(v.synergyDeck) == "table" and v.synergyDeck or {
                max_slots = 4,
                slots = {},
                cards = {},
                scars = type(v.scars) == "table" and v.scars or {},
            }
            if deckData.scars == nil and type(v.scars) == "table" then
                deckData.scars = v.scars
            end

            local synergyView = SynergyDeckModal.BuildDeckView(deckData, {
                onEquipCard = cbs.onEquipSynergyCard or cbs.onEquipCard,
                onUnequipSlot = cbs.onUnequipSynergySlot or cbs.onUnequipSlot,
                onUnlockCard = cbs.onUnlockSynergyCard or cbs.onUnlockCard,
            })

            local nodes = type(v.blueprintNodes) == "table" and v.blueprintNodes or {}
            local bpKids = {
                UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    justifyContent = "space-between",
                    alignItems = "center",
                    paddingHorizontal = 11,
                    paddingVertical = 8,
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
                            text = "点击可解锁节点永久生效",
                            fontSize = FONT_SIZE.CAPTION,
                            fontColor = COLORS.textSecondary,
                        }),
                    },
                }),
            }
            if #nodes > 0 then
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
                    table.insert(bpKids, HUDTheme.Text({
                        text = groupTitle,
                        fontSize = FONT_SIZE.CAPTION,
                        fontWeight = "bold",
                        fontColor = groupColor,
                        marginTop = 3,
                    }))
                    for _, nd in ipairs(list) do
                        local unlocked = nd.unlocked == true
                        local canUnlock = (not unlocked) and (nd.can_unlock == true)
                        local costInt = math.floor(tonumber(nd.cost) or 0)
                        local sub = HUDTheme.SafeText(nd.effect_summary or nd.desc or "")
                        if (not unlocked) and type(nd.prereq_name) == "string" and nd.prereq_name ~= "" then
                            sub = sub .. " · 前置：" .. HUDTheme.SafeText(nd.prereq_name)
                        end
                        table.insert(bpKids, HUDTheme.CardButton({
                            id = "bp_node_" .. tostring(nd.id),
                            tag = unlocked and "已研发" or (canUnlock and "可解锁" or "待条件"),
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
                addNodeGroup("摊位经营研发", COLORS.warmOrange, stallNodes)
                addNodeGroup("创业公司研发", COLORS.techBlue, officeNodes)
            else
                table.insert(bpKids, HUDTheme.MultilineLabel({
                    text = "完成每日日常与主线里程碑即可获得蓝图点，解锁后永久强化夜市摊位与创业公司。",
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontColor = COLORS.textSecondary,
                    width = "100%",
                }))
            end

            local defaultSub = (v.initialBlueprintSubTab == "tree" or (v.synergyDeck == nil and #nodes > 0)) and "tree" or "synergy"
            local synergyWrap = UI.Panel({
                id = "life_subview_synergy",
                width = "100%",
                visible = (defaultSub == "synergy"),
                children = { synergyView },
            })
            local bpTreeWrap = UI.Panel({
                id = "life_subview_blueprint_tree",
                width = "100%",
                gap = 6,
                visible = (defaultSub == "tree"),
                children = bpKids,
            })

            local lblSyn = HUDTheme.Text({
                text = "时代风口词条盘",
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = defaultSub == "synergy" and COLORS.textGold or COLORS.textSecondary,
                pointerEvents = "none",
            })
            local lblTree = HUDTheme.Text({
                text = string.format("经营蓝图树（%d点）", blueprint),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = defaultSub == "tree" and COLORS.eraPurple or COLORS.textSecondary,
                pointerEvents = "none",
            })
            local btnSyn = nil ---@type Panel|nil
            local btnTree = nil ---@type Panel|nil

            local function setSubTab(subKey)
                local isSyn = (subKey == "synergy")
                synergyWrap:SetVisible(isSyn)
                bpTreeWrap:SetVisible(not isSyn)
                if btnSyn ~= nil then
                    btnSyn.props.backgroundColor = isSyn and COLORS.warmOrangeSoft or COLORS.glassCard
                    btnSyn.props.borderColor = isSyn and COLORS.warmOrange or COLORS.glassBorder
                end
                if btnTree ~= nil then
                    btnTree.props.backgroundColor = (not isSyn) and COLORS.eraPurpleSoft or COLORS.glassCard
                    btnTree.props.borderColor = (not isSyn) and COLORS.eraPurple or COLORS.glassBorder
                end
                lblSyn.props.fontColor = isSyn and COLORS.textGold or COLORS.textSecondary
                lblTree.props.fontColor = (not isSyn) and COLORS.eraPurple or COLORS.textSecondary
            end

            btnSyn = UI.Panel({
                id = "life_subtab_synergy",
                flexGrow = 1,
                flexBasis = 0,
                minHeight = 44,
                borderRadius = 9,
                backgroundColor = defaultSub == "synergy" and COLORS.warmOrangeSoft or COLORS.glassCard,
                borderColor = defaultSub == "synergy" and COLORS.warmOrange or COLORS.glassBorder,
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "auto",
                onClick = function() setSubTab("synergy") end,
                children = { lblSyn },
            })
            btnTree = UI.Panel({
                id = "life_subtab_blueprint",
                flexGrow = 1,
                flexBasis = 0,
                minHeight = 44,
                borderRadius = 9,
                backgroundColor = defaultSub == "tree" and COLORS.eraPurpleSoft or COLORS.glassCard,
                borderColor = defaultSub == "tree" and COLORS.eraPurple or COLORS.glassBorder,
                borderWidth = 1,
                justifyContent = "center",
                alignItems = "center",
                pointerEvents = "auto",
                onClick = function() setSubTab("tree") end,
                children = { lblTree },
            })

            tabContentHost:AddChild(UI.Panel({
                width = "100%",
                flexDirection = "row",
                gap = 7,
                children = { btnSyn, btnTree },
            }))
            tabContentHost:AddChild(synergyWrap)
            tabContentHost:AddChild(bpTreeWrap)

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
                        backgroundColor = done and { 22, 46, 38, 218 } or COLORS.glassCard,
                        borderColor = done and COLORS.success or COLORS.glassBorderStrong,
                        borderWidth = 1,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(done and "已完成" or "今日日常", done and "green" or "blue"),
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
                                trackBgColor = { 255, 244, 228, 28 },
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
                borderColor = pal.accent,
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
                        borderLeftWidth = 3,
                        borderLeftColor = passed and COLORS.success or COLORS.warmOrange,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 6,
                                children = {
                                    HUDTheme.TagBadge(string.format("%d→%d", fY, tY), "orange"),
                                    HUDTheme.TagBadge(passed and "KPI 达标" or "KPI 待追赶", passed and "green" or "amber"),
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
        { id = "social", label = "人物羁绊" },
        { id = "blueprint", label = "词条盘" },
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
                closeFn(false)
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
            closeFn(false)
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
            closeFn(true)
        end,
    }))

    return HUDTheme.GlassPanel({
        id = "modalLifePanel",
        width = 690,
        maxWidth = "95%",
        height = 608,
        maxHeight = "94%",
        paddingHorizontal = 18,
        paddingVertical = 12,
        gap = 8,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = { pal.accent[1], pal.accent[2], pal.accent[3], 140 },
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
                    HUDTheme.TagBadge("人生手账", "purple"),
                    HUDTheme.Text({
                        text = string.format("%d 年 · 人生档案与人物羁绊", year),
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
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                gap = 6,
                children = tabBarChildren,
            }),
            UI.ScrollView({
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = { tabContentHost },
            }),
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                flexWrap = "wrap",
                justifyContent = "flex-end",
                gap = 8,
                paddingTop = 4,
                borderTopWidth = 1,
                borderTopColor = COLORS.glassBorder,
                children = lifeFooterBtns,
            }),
        },
    })
end

return LifeArchiveModal
