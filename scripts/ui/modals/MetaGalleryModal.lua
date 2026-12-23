-- ============================================================================
-- scripts/ui/modals/MetaGalleryModal.lua
-- 《如果当年》记忆殿堂（记忆碎片继承商店 × 平行人生结局与徽章图鉴 × 历局对比）
-- 从 ContextModal 拆出，全面升级为温暖胶片纪念册视觉，完整保留所有既有 Widget ID。
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local PortraitCatalog = require("ui.PortraitCatalog")

local COLORS = HUDTheme.COLORS
local FONT_SIZE = HUDTheme.FONT_SIZE

---@class MetaGalleryModal
local MetaGalleryModal = {}

---@param data table
---@param callbacks? { onPurchaseUpgrade?: fun(upgradeId: string) }
---@param closeFn fun(invokeCb?: boolean)
---@return Panel
function MetaGalleryModal.BuildMetaGallery(data, callbacks, closeFn)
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
            btn.props.backgroundColor = isAct and { 58, 42, 82, 236 } or COLORS.glassCard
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
                        tag = bought and "已永久激活" or (canBuy and "可兑换" or "碎片不足"),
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
                    paddingHorizontal = 12,
                    paddingVertical = 8,
                    borderRadius = 10,
                    backgroundColor = COLORS.techBlueSoft,
                    borderColor = COLORS.techBlue,
                    borderWidth = 1,
                    children = {
                        HUDTheme.MultilineLabel({
                            text = "云端最佳记录 · " .. HUDTheme.SafeText(d.cloud_summary),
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
                    text = string.format("Tap 人生徽章成就 · 已达成 %d / %d", unlAch, #achievements),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.success,
                }))
                for _, a in ipairs(achievements) do
                    local u = a.unlocked == true
                    tabHost:AddChild(UI.Panel({
                        width = "100%",
                        paddingHorizontal = 12,
                        paddingVertical = 7,
                        gap = 3,
                        borderRadius = 9,
                        backgroundColor = u and { 22, 46, 38, 218 } or COLORS.glassCard,
                        borderColor = u and COLORS.success or COLORS.glassBorder,
                        borderWidth = 1,
                        borderLeftWidth = 3,
                        borderLeftColor = u and COLORS.success or COLORS.glassBorder,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 7,
                                children = {
                                    HUDTheme.TagBadge(u and "已达成" or "未达成", u and "green" or "muted"),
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
                text = string.format("平行人生结局图鉴 · 已收集 %d / %d", unlockedEnds, #endings),
                fontSize = FONT_SIZE.BODY_SMALL,
                fontWeight = "bold",
                fontColor = COLORS.textGold,
                marginTop = 4,
            }))
            for _, e in ipairs(endings) do
                local unl = e.unlocked == true
                tabHost:AddChild(UI.Panel({
                    width = "100%",
                    paddingHorizontal = 12,
                    paddingVertical = 8,
                    gap = 4,
                    borderRadius = 10,
                    backgroundColor = unl and { 42, 34, 24, 224 } or COLORS.glassCard,
                    borderColor = unl and COLORS.warmAmber or COLORS.glassBorder,
                    borderWidth = 1,
                    borderLeftWidth = 3,
                    borderLeftColor = unl and COLORS.warmOrange or COLORS.glassBorder,
                    children = {
                        UI.Panel({
                            width = "100%",
                            flexDirection = "row",
                            alignItems = "center",
                            gap = 7,
                            children = {
                                HUDTheme.TagBadge(unl and "已解锁" or "未解锁", unl and "amber" or "muted"),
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
                        table.insert(chips, HUDTheme.TagBadge(HUDTheme.SafeText(t.name or t.id), "blue"))
                    else
                        table.insert(chips, HUDTheme.TagBadge("？？？", "muted"))
                    end
                end
                tabHost:AddChild(HUDTheme.Text({
                    text = string.format("人生称号收集 · %d / %d", unlockedTitles, #titles),
                    fontSize = FONT_SIZE.BODY_SMALL,
                    fontWeight = "bold",
                    fontColor = COLORS.techBlue,
                    marginTop = 4,
                }))
                tabHost:AddChild(UI.Panel({
                    width = "100%",
                    flexDirection = "row",
                    flexWrap = "wrap",
                    gap = 6,
                    children = chips,
                }))
            end

        elseif tabId == "history" then
            local hist = type(d.history) == "table" and d.history or {}
            if #hist == 0 then
                tabHost:AddChild(HUDTheme.MultilineLabel({
                    text = "暂无已归档的历局记录。走完 2015 → 2035 人生后，每局净资产、评级与结局将在此形成历局对比。",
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
                        paddingVertical = 9,
                        gap = 4,
                        borderRadius = 10,
                        backgroundColor = COLORS.glassCard,
                        borderColor = COLORS.glassBorderStrong,
                        borderWidth = 1,
                        borderLeftWidth = 3,
                        borderLeftColor = COLORS.eraPurple,
                        children = {
                            UI.Panel({
                                width = "100%",
                                flexDirection = "row",
                                alignItems = "center",
                                gap = 7,
                                children = {
                                    HUDTheme.TagBadge(string.format("第%d局", i), "purple"),
                                    HUDTheme.TagBadge(string.format("%s级 · %d分", tostring(h.grade or "A"), math.floor(tonumber(h.total_score) or 0)), "amber"),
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

    local heroBanner = PortraitCatalog.CreateEraPostcard(2035, {
        height = 64,
        borderRadius = 11,
        overlayChildren = {
            UI.Panel({
                width = "100%",
                flexDirection = "row",
                justifyContent = "space-between",
                alignItems = "center",
                children = {
                    HUDTheme.Text({
                        text = string.format("可用记忆碎片：%d", shards),
                        fontSize = FONT_SIZE.TITLE,
                        fontWeight = "bold",
                        fontColor = COLORS.textGold,
                    }),
                    HUDTheme.Text({
                        text = string.format("累计周目 %d · 历史最高 %d 分", totalRuns, bestScore),
                        fontSize = FONT_SIZE.BODY_SMALL,
                        fontWeight = "bold",
                        fontColor = COLORS.text,
                    }),
                },
            }),
        },
    })

    return HUDTheme.GlassPanel({
        id = "modalMetaGallery",
        width = 640,
        maxWidth = "95%",
        height = 528,
        maxHeight = "92%",
        paddingHorizontal = 18,
        paddingVertical = 14,
        gap = 10,
        borderRadius = 16,
        backgroundGradient = HUDTheme.GRADIENTS.DARKROOM,
        borderColor = COLORS.eraPurple,
        borderWidth = 2,
        boxShadow = HUDTheme.SHADOW.MODAL,
        pointerEvents = "auto",
        children = {
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                alignItems = "center",
                gap = 8,
                paddingBottom = 6,
                borderBottomWidth = 1,
                borderBottomColor = COLORS.glassBorder,
                children = {
                    HUDTheme.TagBadge("记忆殿堂", "purple"),
                    HUDTheme.Text({
                        text = "记忆碎片商店与平行人生图鉴",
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
            heroBanner,
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                gap = 6,
                children = tabBar,
            }),
            UI.ScrollView({
                width = "100%",
                flexGrow = 1,
                flexShrink = 1,
                flexBasis = 0,
                minHeight = 0,
                scrollY = true,
                showScrollbar = true,
                children = { tabHost },
            }),
            UI.Panel({
                width = "100%",
                flexShrink = 0,
                flexDirection = "row",
                justifyContent = "flex-end",
                children = {
                    UI.Button({
                        id = "meta_btn_close",
                        text = "返回",
                        variant = "secondary",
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

return MetaGalleryModal
