--- 3D 实时夜市摆摊核心服务：补货三档、单份实时点单抽取、扣库存算毛利与翻面暴击、收钱箱堆高、防雨棚、Lv1->Lv4 升级与兼职 3D 帮工自动结算
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，金额统一半角 ¥/元
local GameState = require("core.GameState")
local Economy = require("core.Economy")
local BlueprintTreeService = require("core.BlueprintTreeService")
local LifeDimensionService = require("core.LifeDimensionService")
local QuestManager = require("core.QuestManager")
local MemoryService = require("core.MemoryService")
local EraSynergyService = require("core.EraSynergyService")

---@param state table|nil
---@param key string
---@return number
local function getEraBranchBonus(state, key)
    if type(state) ~= "table" or type(state.era_branches) ~= "table" then
        return 0.0
    end
    local sum = 0.0
    for _, b in pairs(state.era_branches) do
        if type(b) == "table" and type(b.bonuses) == "table" and type(b.bonuses[key]) == "number" then
            sum = sum + b.bonuses[key]
        end
    end
    return sum
end

---@class StallService
local StallService = {}

StallService.RESCUE_SUPPLY_QTY = 10
StallService.RESCUE_CASH_THRESHOLD = 60.0

local FALLBACK_SUPPLY_PACKS = {
    { id = "pack_light", name = "轻装20份", short_label = "20份 ¥60", qty = 20, cost = 60, unit_cost = 3.0, recommended = false },
    { id = "pack_std", name = "标准40份", short_label = "40份 ¥115", qty = 40, cost = 115, unit_cost = 2.875, recommended = true },
    { id = "pack_full", name = "满载60份", short_label = "60份 ¥165", qty = 60, cost = 165, unit_cost = 2.75, recommended = false },
}

local FALLBACK_SKUS = {
    { id = "sku_plain", name = "原味烤冷面", short_label = "原味", price = 8, cost = 3, weight = 40, blueprint_cost = 0, unlocked_default = true },
    { id = "sku_egg", name = "加蛋烤冷面", short_label = "加蛋", price = 11, cost = 4, weight = 40, blueprint_cost = 0, unlocked_default = true },
    { id = "sku_deluxe", name = "加肠双蛋烤冷面", short_label = "双蛋肠", price = 15, cost = 5, weight = 25, blueprint_cost = 2, unlocked_default = false, unlock_at_level = 2 },
    { id = "sku_secret", name = "梅姐秘制双蛋款", short_label = "秘制款", price = 18, cost = 6, weight = 20, blueprint_cost = 4, unlocked_default = false },
    { id = "sku_signature", name = "招牌拉丝芝士烤冷面", short_label = "芝士招牌", price = 22, cost = 7, weight = 18, blueprint_cost = 5, unlocked_default = false, unlock_at_level = 3 },
}

local FALLBACK_LEVELS = {
    [1] = { level = 1, name = "Lv1 二手铁皮推车", cost = 0, cook_time = 1.8, rain_immune = false, max_helpers = 0, helper_interval = 0.0, prop_name = "Stall_Lv1_Cart" },
    [2] = { level = 2, name = "Lv2 霓虹防雨棚摊", cost = 4500, cook_time = 1.2, rain_immune = true, max_helpers = 1, helper_interval = 4.0, prop_name = "Stall_Lv2_NeonSign" },
    [3] = { level = 3, name = "Lv3 夜市网红大排档", cost = 18000, cook_time = 1.0, rain_immune = true, max_helpers = 2, helper_interval = 2.5, passive_income_per_5s = 12, prop_name = "Stall_Lv3_Patio" },
    [4] = { level = 4, name = "Lv4 临街玻璃门实体小店", cost = 80000, cook_time = 0.8, rain_immune = true, max_helpers = 2, helper_interval = 2.0, passive_income_per_5s = 45, prop_name = "Stall_Lv4_Shop" },
}

---@return table
local function getStallCfg()
    local careers = GameState.GetCareersData()
    if careers and type(careers.stall) == "table" then
        return careers.stall
    end
    return {}
end

---@param level integer
---@return table
local function getLevelCfg(level)
    local cfg = getStallCfg()
    local levels = (type(cfg.levels_3d) == "table") and cfg.levels_3d or FALLBACK_LEVELS
    local lv = math.floor(GameState.Clamp(level, 1, 4))
    return levels[lv] or FALLBACK_LEVELS[lv] or FALLBACK_LEVELS[1]
end

--- 获取补给点三档进货包（P0-05：全线接入 Economy.Scale 跨年代成本缩放 + 出身/城市/特质 stock_discount）
---@param state table
---@return table[]
function StallService.GetSupplyPacks(state)
    local cfg = getStallCfg()
    local src = (type(cfg.supply_packs) == "table" and #cfg.supply_packs > 0) and cfg.supply_packs or FALLBACK_SUPPLY_PACKS
    local cash = state and GameState.SafeNum(state.resources.cash, 0.0) or 0.0
    local year = state and math.floor(GameState.SafeNum(state.year, GameState.START_YEAR)) or GameState.START_YEAR
    local hasDemotionBuff = (state ~= nil and state.debt_and_buffs ~= nil and state.debt_and_buffs.buff_demotion_strike == true)
    local bpDiscount = BlueprintTreeService.GetBonus(state, "stock_discount")
    local branchDiscount = getEraBranchBonus(state, "stock_discount_add")
    local originDiscount = GameState.SafeNum(LifeDimensionService.GetOriginModifier(state, "stock_discount", 0.0), 0.0)
    local synMults = EraSynergyService.ComputeMultipliers(state)
    local synStockDisc = GameState.SafeNum(synMults.stock_discount_add, 0.0)
    local totalDiscount = GameState.Clamp((hasDemotionBuff and 0.10 or 0.0) + bpDiscount + branchDiscount + originDiscount + synStockDisc, 0.0, 0.45)
    local list = {}
    for i = 1, #src do
        local p = src[i]
        local scaledBase = math.max(1.0, Economy.Scale(GameState.SafeNum(p.cost, 60.0), year, "cost"))
        local finalCost = (totalDiscount > 0.001) and math.max(1, math.floor(scaledBase * (1.0 - totalDiscount) + 0.5)) or math.floor(scaledBase + 0.5)
        local discLabel = (totalDiscount > 0.001)
            and string.format("%d份 ¥%d(%.1f折)", math.floor(p.qty), math.floor(finalCost), (1.0 - totalDiscount) * 10.0)
            or string.format("%d份 ¥%d", math.floor(p.qty), math.floor(finalCost))
        table.insert(list, {
            id = p.id,
            name = p.name,
            short_label = discLabel,
            qty = math.floor(p.qty),
            cost = finalCost + 0.0,
            cost_text = GameState.FormatMoney(finalCost),
            recommended = p.recommended == true,
            can_afford = cash >= finalCost,
            desc = p.desc or "",
        })
    end
    return list
end

---@param state table
---@return boolean
local function isUpgradeLv2QuestUnlocked(state)
    return QuestManager.HasCompletedFirstNight(state)
end

--- 判断当前是否触发「老周赊账救济包」资格（P0-03：动态对标当前最低料包价且移除 hasHelper 误拦截，杜绝 Lv2+ 帮工零库存经济死档）
---@param state table
---@return boolean ok, string reason
function StallService.CanUseRescueSupply(state)
    if type(state) ~= "table" or type(state.resources) ~= "table" or type(state.buildings) ~= "table" then
        return false, "状态未初始化。"
    end
    local cash = GameState.SafeNum(state.resources.cash, 0.0)
    local stock = math.floor(GameState.SafeNum(state.buildings.stall_stock, 0))
    local minCost = StallService.RESCUE_CASH_THRESHOLD
    local packs = StallService.GetSupplyPacks(state)
    if type(packs) == "table" and #packs > 0 then
        minCost = GameState.SafeNum(packs[1].cost, minCost)
        for i = 2, #packs do
            local c = GameState.SafeNum(packs[i].cost, minCost)
            if c < minCost then
                minCost = c
            end
        end
    end
    if cash >= minCost then
        return false, "当前现金充足，可直接采购常规冷面料。"
    end
    if stock > 0 then
        return false, "当前仍有剩余冷面料，先出餐回笼资金。"
    end
    return true, string.format("现金不足 %s 且库存归零，可免费领老周赊账救济包（%d份 · ¥0）！", GameState.FormatMoney(minCost), StallService.RESCUE_SUPPLY_QTY)
end

--- 领取「老周赊账救济包」（¥0 免费领 10 份冷面料并端起货箱）
---@param state table
---@return boolean ok, string msg, table|nil detail
function StallService.ClaimRescueSupply(state)
    local canUse, reason = StallService.CanUseRescueSupply(state)
    if not canUse then
        return false, reason, nil
    end
    local qty = StallService.RESCUE_SUPPLY_QTY
    state.buildings.stall_stock = math.floor(GameState.SafeNum(state.buildings.stall_stock, 0)) + qty
    state.world.carrying_box = true
    GameState.AddTimeline(state, string.format("现金告急之际，老周仗义赊账送来 %d 份救济冷面料！", qty), "stall")
    return true, string.format("老周赊账救济：已免费领取 %d 份冷面料（¥0），快回摊位出餐翻身！", qty), {
        pack_id = "pack_rescue",
        qty = qty,
        cost = 0.0,
        stock_after = state.buildings.stall_stock,
    }
end

--- 扣除摆摊动作体力（开启 2023+ AI 自动替回时真实减免 20% 体力消耗，至少省 1 点）
---@param state table
---@param baseCost number
---@return number effectiveCost, number savedAmount
function StallService.ApplyActionStaminaCost(state, baseCost)
    local eff, saved = GameState.CalcEffectiveStaminaCost(state, baseCost)
    if eff > 0.0 and type(state) == "table" and type(state.resources) == "table" then
        state.resources.stamina = GameState.Clamp(
            GameState.SafeNum(state.resources.stamina, 0.0) - eff,
            0.0,
            GameState.SafeNum(state.resources.stamina_max, 100.0)
        )
    end
    return eff, saved
end

--- 在补给点采购冷面食材（扣现金、增库存、激活手端 3D 货箱状态）
---@param state table
---@param packId? string 默认 "pack_light"；支持 "pack_rescue" 走老周救济包
---@return boolean ok, string msg, table|nil detail
function StallService.BuySupply(state, packId)
    if packId == "pack_rescue" then
        return StallService.ClaimRescueSupply(state)
    end
    local packs = StallService.GetSupplyPacks(state)
    local picked = nil
    for i = 1, #packs do
        if packs[i].id == (packId or "pack_light") then
            picked = packs[i]
            break
        end
    end
    picked = picked or packs[1]
    if not picked then
        return false, "未找到食材补给档位。", nil
    end
    if state.resources.cash < picked.cost then
        return false, string.format("现金不足，购买【%s】需要 %s。", picked.name, picked.cost_text), nil
    end

    state.resources.cash = state.resources.cash - picked.cost
    state.buildings.stall_stock = math.floor(GameState.SafeNum(state.buildings.stall_stock, 0)) + picked.qty
    state.buildings.stall_today_cost = GameState.SafeNum(state.buildings.stall_today_cost, 0.0) + picked.cost
    state.world.carrying_box = true

    return true, string.format("已采购 %d 份冷面料（-%s），端回摊位卸货！", picked.qty, picked.cost_text), {
        pack_id = picked.id,
        qty = picked.qty,
        cost = picked.cost,
        stock_after = state.buildings.stall_stock,
    }
end

--- 获取实时烤冷面 SKU 菜单（原味 ¥8 / 加蛋 ¥11 / 加肠双蛋 ¥15 / 秘制 ¥18）
---@param state table
---@return table[]
function StallService.GetSkus(state)
    local cfg = getStallCfg()
    local src = (type(cfg.realtime_skus) == "table" and #cfg.realtime_skus > 0) and cfg.realtime_skus or FALLBACK_SKUS
    local unlockedMap = (state and state.stall and state.stall.unlocked_skus) or {}
    local stallLv = (state and state.buildings and state.buildings.stall_level) or 0
    local list = {}
    for i = 1, #src do
        local s = src[i]
        local unlocked = (s.unlocked_default == true)
            or (unlockedMap[s.id] == true)
            or (s.unlock_at_level ~= nil and stallLv >= s.unlock_at_level)
        table.insert(list, {
            id = s.id,
            name = s.name,
            short_label = s.short_label or s.name,
            price = s.price + 0.0,
            price_text = GameState.FormatMoney(s.price),
            cost = s.cost + 0.0,
            weight = s.weight or 25,
            blueprint_cost = math.floor(GameState.SafeNum(s.blueprint_cost, 0)),
            unlocked = unlocked,
            desc = s.desc or "",
        })
    end
    return list
end

--- 解锁指定实时 SKU（蓝图消耗研发出口；已解锁或 opts.free=true 时不扣蓝图，兼容 SQ_02/Lv2 免费解锁）
---@param state table
---@param skuId string
---@param opts? { free?: boolean }
---@return boolean ok, string msg
function StallService.UnlockSku(state, skuId, opts)
    if type(skuId) ~= "string" or skuId == "" then
        return false, "无效的配方 ID。"
    end
    local skus = StallService.GetSkus(state)
    ---@type table|nil
    local found = nil
    for i = 1, #skus do
        if skus[i].id == skuId then
            found = skus[i]
            break
        end
    end
    if found and found.unlocked then
        state.stall.unlocked_skus[skuId] = true
        return true, string.format("配方【%s】已解锁。", found.name)
    end
    if state.stall.unlocked_skus[skuId] == true then
        return true, "该配方已解锁。"
    end

    local free = (opts ~= nil and opts.free == true)
    local bpCost = (found ~= nil and not free) and math.floor(GameState.SafeNum(found.blueprint_cost, 0)) or 0
    if bpCost > 0 then
        local curBp = math.floor(GameState.SafeNum(state.resources and state.resources.blueprint, 0))
        if curBp < bpCost then
            return false, string.format("蓝图不足，解锁【%s】需要 %d 点蓝图。", found and found.name or skuId, bpCost)
        end
        state.resources.blueprint = curBp - bpCost
        state.stall.unlocked_skus[skuId] = true
        GameState.AddTimeline(state, string.format("消耗 %d 点蓝图研发解锁新品【%s】！", bpCost, found and found.name or skuId), "stall")
        return true, string.format("消耗 %d 点蓝图，已解锁【%s】！", bpCost, found and found.name or skuId)
    end

    state.stall.unlocked_skus[skuId] = true
    return true, string.format("已解锁【%s】！", found and found.name or skuId)
end

--- 抽取一份 3D 排队顾客的实时点单
---@param state table
---@param opts? { force_sku_id?: string, is_rush?: boolean, customer_id?: string }
---@return table order
function StallService.RollCustomerOrder(state, opts)
    opts = opts or {}
    local skus = StallService.GetSkus(state)

    local picked = nil
    if opts.force_sku_id then
        for i = 1, #skus do
            if skus[i].id == opts.force_sku_id then
                picked = skus[i]
                break
            end
        end
    end

    if not picked then
        local pool = {}
        local totalWeight = 0
        for i = 1, #skus do
            if skus[i].unlocked then
                table.insert(pool, skus[i])
                totalWeight = totalWeight + skus[i].weight
            end
        end
        if #pool == 0 then
            picked = skus[1]
        else
            local roll = GameState.Rand(state) * math.max(1, totalWeight)
            local acc = 0
            picked = pool[1]
            for i = 1, #pool do
                acc = acc + pool[i].weight
                if roll <= acc then
                    picked = pool[i]
                    break
                end
            end
        end
    end

    picked = picked or skus[1] or FALLBACK_SKUS[1]
    local pPrice = GameState.SafeNum(picked.price, 8.0)
    local pPriceText = picked.price_text or GameState.FormatMoney(pPrice)
    local pShort = picked.short_label or picked.name or "原味"

    return {
        sku_id = picked.id or "sku_plain",
        name = picked.name or "原味烤冷面",
        short_label = pShort,
        price = pPrice,
        cost = GameState.SafeNum(picked.cost, 3.0),
        price_text = pPriceText,
        bubble_text = string.format("[%s %s]", pShort, pPriceText),
        is_rush = opts.is_rush == true,
        customer_id = opts.customer_id or "customer",
    }
end

--- MQ_04 踩圈原地支起 Lv1 二手烤冷面摊
---@param state table
---@return boolean ok, string msg
function StallService.BuildLv1Cart(state)
    local b = state.buildings
    if b.stall_level >= 1 then
        b.carrying_box = nil
        state.world.carrying_box = false
        return true, "烤冷面摊已支起。"
    end
    b.stall_level = 1
    state.stall.active = true
    state.stall.level = 1
    state.world.carrying_box = false
    GameState.UnlockProp(state, "Stall_Lv1_Cart")
    GameState.AddTimeline(state, "在烟火夜市踩圈支起 Lv1 铁板烤冷面摊，正式开火营业！", "stall")
    return true, "Lv1 铁板烤冷面摊支起成功！铁板升温，准备迎客！"
end

--- 展开/收起临时防雨棚（MQ_06 暴雨应急）
---@param state table
---@param on? boolean
---@return boolean ok, string msg
function StallService.ToggleRainAwning(state, on)
    local nextState = (on ~= false)
    state.buildings.rain_awning_up = nextState
    if nextState then
        GameState.UnlockProp(state, "Stall_RainTarp")
        return true, "防雨棚已稳稳撑起，铁板和收款码安全了！"
    end
    return true, "已收起临时防雨棚。"
end

--- 获取当前烹饪单份耗时（秒）
---@param state table
---@return number seconds
function StallService.GetCookDuration(state)
    local lv = math.max(1, math.floor(GameState.SafeNum(state.buildings.stall_level, 1)))
    local cfg = getLevelCfg(lv)
    local baseSec = GameState.SafeNum(cfg.cook_time, 1.8)
    if state.debt_and_buffs.buff_demotion_strike then
        baseSec = baseSec * 0.70
    end
    local synMults = EraSynergyService.ComputeMultipliers(state)
    local speedMult = GameState.SafeNum(synMults.cook_speed_mult, 1.0)
    if speedMult > 1.001 then
        baseSec = baseSec / speedMult
    end
    if state.resources.stamina <= 0.0 then
        baseSec = baseSec * 1.50
    end
    return math.max(0.5, baseSec)
end

--- 根据收钱箱累计金额返回 3D 钞票堆视觉档位 (1..4)
---@param cashboxAmount number
---@return integer tier
function StallService.GetCashboxTier(cashboxAmount)
    local amt = GameState.SafeNum(cashboxAmount, 0.0)
    if amt >= 300.0 then return 4 end
    if amt >= 120.0 then return 3 end
    if amt >= 40.0 then return 2 end
    return 1
end

--- 执行 1 份实时出餐：扣库存、算毛利与翻面暴击、累加收钱箱与口碑
---@param state table
---@param order? table 若缺省则自动抽取 1 份顾客订单
---@param opts? { is_crit?: boolean, is_helper?: boolean, is_linmo?: boolean }
---@return table serveResult
function StallService.ServeOrder(state, order, opts)
    opts = opts or {}
    local b = state.buildings
    if b.stall_level < 1 then
        return { ok = false, reason = "尚未支起烤冷面摊。" }
    end
    if b.stall_stock < 1 then
        return { ok = false, reason = "冷面食材库存不足，请先去补给点进货！" }
    end

    local ord = order or StallService.RollCustomerOrder(state)
    local cfg = getStallCfg()
    local critRate = GameState.SafeNum(cfg.flip_crit_bonus_rate, 0.30)

    local basePrice = GameState.SafeNum(ord.price, 11.0)
    if state.debt_and_buffs.buff_demotion_strike then
        basePrice = math.floor(basePrice * 1.20 + 0.5)
    end
    if state.stall.has_red_flag then
        basePrice = math.floor(basePrice * 1.15 + 0.5)
    end
    if state.stall.has_viral_buff then
        basePrice = math.floor(basePrice * 1.15 + 0.5)
    end
    local bpPriceAdd = BlueprintTreeService.GetBonus(state, "stall_price_mult") + getEraBranchBonus(state, "stall_price_mult_add")
    if bpPriceAdd > 0.001 then
        basePrice = math.floor(basePrice * (1.0 + bpPriceAdd) + 0.5)
    end
    local synMults = EraSynergyService.ComputeMultipliers(state)
    if synMults.stall_price_mult > 1.001 or synMults.stall_price_mult < 0.999 then
        local scaledPrice = math.floor(basePrice * synMults.stall_price_mult + 0.5)
        basePrice = (scaledPrice >= 1) and scaledPrice or 1
    end

    local isCrit = (opts.is_crit == true)
    local critBonus = isCrit and math.max(2, math.floor(basePrice * critRate * synMults.crit_bonus_mult + 0.5)) or 0
    local curStreak = 0
    local streakBonus = 0
    local streakLabel = nil
    if not opts.is_helper then
        if isCrit then
            curStreak = math.floor(GameState.SafeNum(state.stall.crit_streak, 0)) + 1
            state.stall.crit_streak = curStreak
            state.stall.max_crit_streak = math.max(
                math.floor(GameState.SafeNum(state.stall.max_crit_streak, 0)),
                curStreak
            )
            local streakRate = 0.0
            if curStreak >= 5 then
                streakRate = 0.35
                streakLabel = string.format("%d连夜市神话", curStreak)
            elseif curStreak >= 3 then
                streakRate = 0.20
                streakLabel = string.format("%d连神手", curStreak)
            elseif curStreak >= 2 then
                streakRate = 0.10
                streakLabel = string.format("%d连爆香", curStreak)
            end
            if streakRate > 0.0 then
                streakRate = streakRate + BlueprintTreeService.GetBonus(state, "combo_bonus")
                streakBonus = math.max(1, math.floor(basePrice * streakRate + 0.5))
            end
            if curStreak >= 3 then
                state.resources.reputation = GameState.Clamp(state.resources.reputation + 1.0, 0.0, 100.0)
            end
        else
            state.stall.crit_streak = 0
        end
    end

    local revenue = basePrice + critBonus + streakBonus
    local unitCost = GameState.SafeNum(ord.cost, 3.0)
    local profit = math.max(1.0, revenue - unitCost)

    -- 扣库存、累计已售成本 (COGS)、入账现金与收钱箱
    b.stall_stock = math.max(0, b.stall_stock - 1)
    b.stall_cashbox = b.stall_cashbox + revenue
    b.stall_today_sales = b.stall_today_sales + 1
    b.stall_today_revenue = b.stall_today_revenue + revenue
    b.stall_today_cogs = GameState.SafeNum(b.stall_today_cogs, 0.0) + unitCost
    state.resources.cash = state.resources.cash + revenue

    local staminaCost = 0.0
    local aiStaminaSaved = 0.0
    if not opts.is_helper then
        staminaCost, aiStaminaSaved = StallService.ApplyActionStaminaCost(state, 2.0)
    end

    -- 累计经营与口碑成长
    state.stall.total_served = state.stall.total_served + 1
    state.stall.total_revenue = state.stall.total_revenue + revenue
    state.stall.total_profit = state.stall.total_profit + profit
    if isCrit then
        state.stall.crit_served = state.stall.crit_served + 1
    end
    state.stats.total_served = state.stats.total_served + 1
    if opts.is_linmo or ord.customer_id == "lin_mo" then
        state.stats.linmo_served = state.stats.linmo_served + 1
    end

    local regDelta = (isCrit and 2.5 or 1.2) * GameState.SafeNum(synMults.regulars_gain_mult, 1.0)
    state.stall.regulars = GameState.Clamp(state.stall.regulars + regDelta, 0.0, 100.0)
    state.stall.reputation_shop = GameState.Clamp(state.stall.reputation_shop + (isCrit and 1.2 or 0.6) * GameState.SafeNum(synMults.regulars_gain_mult, 1.0), 0.0, 100.0)
    state.skills.business = GameState.Clamp(state.skills.business + (opts.is_helper and 0.15 or 0.35), 0.0, 100.0)
    if state.stall.regulars >= 50.0 and not state.stall.has_weixun_group then
        state.stall.has_weixun_group = true
        GameState.SetFlag(state, "has_weixun_group", true)
    end

    return {
        ok = true,
        sku_id = ord.sku_id,
        short_label = ord.short_label,
        gross_price = basePrice,
        crit_bonus = critBonus,
        crit_streak = curStreak,
        streak_bonus = streakBonus,
        streak_label = streakLabel,
        synergy_combo_label = synMults.headline_combo_label,
        synergy_mult = synMults.flywheel_mult,
        revenue = revenue,
        revenue_text = GameState.FormatMoney(revenue, { with_sign = true }),
        unit_cost = unitCost,
        profit = profit,
        is_crit = isCrit,
        is_helper = opts.is_helper == true,
        stock_left = b.stall_stock,
        stamina_cost = staminaCost,
        ai_stamina_saved = aiStaminaSaved,
        cashbox_total = b.stall_cashbox,
        cashbox_tier = StallService.GetCashboxTier(b.stall_cashbox),
    }
end

---@param b table|nil
---@return integer
local function getHelperCount(b)
    if type(b) ~= "table" then
        return 0
    end
    local cnt = math.floor(GameState.SafeNum(b.helper_count, 0))
    if cnt <= 0 and b.has_parttime_helper == true then
        cnt = 1
        b.helper_count = 1
    end
    return math.max(0, cnt)
end

--- 获取当前摊位等级允许雇佣的最大帮工人数（Lv1=0, Lv2=1, Lv3=2, Lv4=2）
---@param state table
---@return integer
function StallService.GetMaxHelpers(state)
    local lv = math.floor(GameState.SafeNum(state and state.buildings and state.buildings.stall_level, 0))
    if lv < 1 then
        return 0
    end
    local cfg = getLevelCfg(lv)
    return math.max(0, math.floor(GameState.SafeNum(cfg and cfg.max_helpers, (lv >= 3) and 2 or ((lv >= 2) and 1 or 0))))
end

--- 获取雇佣第 N 名兼职帮工的当前年代价格
---@param state table
---@param nextHelperIdx? integer
---@return number
function StallService.GetHelperCost(state, nextHelperIdx)
    local cfg = getStallCfg()
    local baseFirst = GameState.SafeNum(cfg.parttime_helper_cost, 1200.0)
    local idx = nextHelperIdx and math.floor(nextHelperIdx) or (getHelperCount(state and state.buildings) + 1)
    local baseCost = (idx >= 2) and (baseFirst * 2.0) or baseFirst
    return Economy.Scale(baseCost, state and state.year or 2015, "cost")
end

---@param state table
---@param nextLv integer
---@param cfg table
---@return number
local function getEffectiveUpgradeCost(state, nextLv, cfg)
    local rawBase = GameState.SafeNum(cfg and cfg.cost, 4500.0)
    local baseCost = Economy.Scale(rawBase, state and state.year or 2015, "cost")
    if nextLv >= 3 and state ~= nil and type(state.stall) == "table" then
        local disc = GameState.Clamp(GameState.SafeNum(state.stall.lv3_lv4_discount, 0.0), 0.0, 0.80)
        if disc > 0.0 then
            return math.floor(baseCost * (1.0 - disc) + 0.5) + 0.0
        end
    end
    return baseCost
end

--- 检查能否升级摊位至目标等级 (2 / 3 / 4)
---@param state table
---@param targetLevel? integer 默认当前等级 + 1
---@return boolean ok, string reason, number cost
function StallService.CanUpgradeStall(state, targetLevel)
    local curLv = math.floor(GameState.SafeNum(state.buildings.stall_level, 0))
    local nextLv = targetLevel and math.floor(targetLevel) or (curLv + 1)
    if curLv < 1 then
        return false, "请先踩发光建造圈支起 Lv1 烤冷面摊。", 0.0
    end
    if nextLv <= curLv or nextLv > 4 then
        return false, "已达到当前最高摊位等级或目标等级无效。", 0.0
    end
    if nextLv > curLv + 1 then
        return false, string.format("请先升级至 Lv%d。", curLv + 1), 0.0
    end
    local cfg = getLevelCfg(nextLv)
    local cost = getEffectiveUpgradeCost(state, nextLv, cfg)
    if nextLv >= 2 and not isUpgradeLv2QuestUnlocked(state) then
        return false, "需先完成首夜核心考验后才可升级摊位。", cost
    end
    if state.resources.cash < cost then
        return false, string.format("升级【%s】需要 %s，当前现金不足。", cfg.name, GameState.FormatMoney(cost)), cost
    end
    return true, string.format("可花费 %s 原地升级为【%s】！", GameState.FormatMoney(cost), cfg.name), cost
end

--- 执行摊位原地升级（Lv1->Lv2 霓虹防雨棚 ¥4,500 等）
---@param state table
---@param targetLevel? integer
---@return boolean ok, string msg, integer newLevel
function StallService.UpgradeStall(state, targetLevel)
    local curLv = math.floor(GameState.SafeNum(state.buildings.stall_level, 0))
    local nextLv = targetLevel and math.floor(targetLevel) or (curLv + 1)
    local canUp, reason, cost = StallService.CanUpgradeStall(state, nextLv)
    if not canUp then
        return false, reason, curLv
    end

    local cfg = getLevelCfg(nextLv)
    state.resources.cash = state.resources.cash - cost
    state.buildings.stall_level = nextLv
    state.stall.level = nextLv
    if cfg.rain_immune then
        state.buildings.rain_awning_up = true
    end
    if nextLv >= 2 then
        state.stall.unlocked_skus["sku_deluxe"] = true
    end
    if nextLv >= 3 then
        state.stall.unlocked_skus["sku_signature"] = true
    end
    state.stall.reputation_shop = GameState.Clamp(state.stall.reputation_shop + 8.0, 0.0, 100.0)
    state.resources.reputation = GameState.Clamp(state.resources.reputation + 6.0, 0.0, 100.0)
    state.route.max_scale_ratio = math.max(state.route.max_scale_ratio, nextLv * 0.22)

    GameState.UnlockProp(state, cfg.prop_name)
    GameState.AddMilestone(state, string.format("stall_lv%d", nextLv), "摊位原地升级至 " .. cfg.name)
    GameState.AddTimeline(state, string.format("斥资 %s 原地升级为【%s】！", GameState.FormatMoney(cost), cfg.name), "stall")

    return true, string.format("升级成功！已原地建成【%s】！", cfg.name), nextLv
end

--- 检查能否雇佣兼职 3D 学弟帮工（支持多帮工：Lv2 上限 1 人，Lv3/Lv4 上限 2 人）
---@param state table
---@return boolean ok, string reason, number cost
function StallService.CanHireParttimeHelper(state)
    local curCount = getHelperCount(state.buildings)
    local maxHelpers = StallService.GetMaxHelpers(state)
    local cost = StallService.GetHelperCost(state, curCount + 1)
    if not isUpgradeLv2QuestUnlocked(state) then
        return false, "需先完成首夜核心考验后才可雇佣帮工。", cost
    end
    if state.buildings.stall_level < 2 then
        return false, "需先升级至 Lv2 霓虹防雨棚摊才能雇佣帮工。", cost
    end
    if curCount >= maxHelpers then
        return false, string.format("当前摊位帮工已满（%d/%d），升级更高档摊位可扩充帮工位。", curCount, maxHelpers), cost
    end
    if state.resources.cash < cost then
        return false, string.format("雇佣第 %d 名兼职帮工需要 %s，当前现金不足。", curCount + 1, GameState.FormatMoney(cost)), cost
    end
    return true, string.format("可花费 %s 雇佣第 %d 名兼职 3D 学弟自动烤冷面！", GameState.FormatMoney(cost), curCount + 1), cost
end

--- 执行雇佣兼职 3D 学弟帮工（支持多帮工，双向同步 helper_count 与 has_parttime_helper）
---@param state table
---@return boolean ok, string msg
function StallService.HireParttimeHelper(state)
    local canHire, reason, cost = StallService.CanHireParttimeHelper(state)
    if not canHire then
        return false, reason
    end
    local nextCount = getHelperCount(state.buildings) + 1
    state.resources.cash = state.resources.cash - cost
    state.buildings.helper_count = nextCount
    state.buildings.has_parttime_helper = true
    state.buildings.helper_timer = 0.0
    GameState.UnlockProp(state, nextCount >= 2 and "Stall_Helper_02" or "Stall_Helper_01")
    GameState.AddTimeline(state, string.format("花费 %s 雇佣第 %d 名兼职学弟帮工，铁板位自动出餐提速！", GameState.FormatMoney(cost), nextCount), "stall")
    if nextCount >= 2 then
        return true, string.format("雇佣成功！第 %d 名兼职帮工上岗，双帮工协同出餐效率大幅提升！", nextCount)
    end
    return true, "雇佣成功！3D 学弟已站上副铁板位，每 4 秒自动出餐赚钱！"
end

-- 兼容多帮工统一别名
StallService.CanHireHelper = StallService.CanHireParttimeHelper
StallService.HireHelper = StallService.HireParttimeHelper

--- 驱动 3D 帮工自动出餐计时器（Lv2 4.0s / Lv3 2.5s / Lv4 2.0s，第 2 名帮工提供 1.75x 协同提速）
---@param state table
---@param dt number
---@return table tickOut { served: boolean, out_of_stock: boolean, result: table|nil }
function StallService.TickHelper(state, dt)
    local b = state.buildings
    local helperCount = getHelperCount(b)
    if helperCount < 1 or b.stall_level < 2 then
        return { served = false, out_of_stock = false, result = nil }
    end
    local step = GameState.SafeNum(dt, 0.0)
    if step <= 0.0 then
        return { served = false, out_of_stock = false, result = nil }
    end
    local cfg = getLevelCfg(b.stall_level)
    local interval = math.max(1.5, GameState.SafeNum(cfg.helper_interval, 4.0))
    local speedMult = 1.0 + 0.75 * math.max(0, helperCount - 1)
    b.helper_timer = GameState.SafeNum(b.helper_timer, 0.0) + step * speedMult
    if b.helper_timer < interval then
        return { served = false, out_of_stock = false, result = nil }
    end
    b.helper_timer = b.helper_timer - interval

    if b.stall_stock < 1 then
        return { served = false, out_of_stock = true, result = nil }
    end

    local order = StallService.RollCustomerOrder(state)
    local res = StallService.ServeOrder(state, order, { is_helper = true, is_crit = false })
    if res.ok then
        b.helper_served_today = math.floor(GameState.SafeNum(b.helper_served_today, 0)) + 1
        return { served = true, out_of_stock = false, result = res }
    end
    return { served = false, out_of_stock = true, result = nil }
end

--- Phase 3：驱动 Lv3 大排档 / Lv4 实体小店每 5 秒自动堂食被动入账
---@param state table
---@param dt number
---@return table passiveOut { triggered: boolean, amount: number, amount_text: string, level: integer }
function StallService.TickPassiveIncome(state, dt)
    local b = state.buildings
    local lv = math.floor(GameState.SafeNum(b and b.stall_level, 0))
    if lv < 3 then
        return { triggered = false, amount = 0.0, amount_text = "+¥0", level = lv }
    end
    local cfg = getLevelCfg(lv)
    local basePer5s = GameState.SafeNum(cfg.passive_income_per_5s, (lv >= 4) and 45.0 or 12.0)
    if basePer5s <= 0.0 then
        return { triggered = false, amount = 0.0, amount_text = "+¥0", level = lv }
    end
    local step = GameState.SafeNum(dt, 0.0)
    if step <= 0.0 then
        return { triggered = false, amount = 0.0, amount_text = "+¥0", level = lv }
    end
    b.stall_passive_timer = GameState.SafeNum(b.stall_passive_timer, 0.0) + step
    if b.stall_passive_timer < 5.0 then
        return { triggered = false, amount = 0.0, amount_text = "+¥0", level = lv }
    end
    b.stall_passive_timer = b.stall_passive_timer - 5.0

    local mult = GameState.GetEraMultiplier(state.year, "餐饮")
    local passiveBonusMult = 1.0 + getEraBranchBonus(state, "stall_passive_mult_add") + BlueprintTreeService.GetBonus(state, "stall_price_mult")
    local gain = math.max(1, math.floor(basePer5s * mult * passiveBonusMult + 0.5))
    state.resources.cash = state.resources.cash + gain
    -- 堂食被动收入单独记入 stall_today_passive，不混入 stall_today_revenue，避免日结再乘 (年代倍率 - 1) 双算
    b.stall_today_passive = GameState.SafeNum(b.stall_today_passive, 0.0) + gain
    b.stall_cashbox = GameState.SafeNum(b.stall_cashbox, 0.0) + gain
    state.stall.total_profit = GameState.SafeNum(state.stall.total_profit, 0.0) + gain
    state.stats.total_earned_cash = GameState.SafeNum(state.stats.total_earned_cash, 0.0) + gain

    return {
        triggered = true,
        amount = gain + 0.0,
        amount_text = GameState.FormatMoney(gain, { with_sign = true }),
        level = lv,
    }
end

--- 获取摆摊面板/弹窗汇总视图
---@param state table
---@return table
function StallService.GetView(state)
    LifeDimensionService.SyncPassivePerks(state)
    local b = state.buildings
    local canUp, upReason, upCost = StallService.CanUpgradeStall(state)
    local canUpLv4 = (math.floor(GameState.SafeNum(b.stall_level, 0)) == 3) and (StallService.CanUpgradeStall(state, 4) == true)
    local canHire, hireReason, hireCost = StallService.CanHireParttimeHelper(state)
    local canRescue, rescueReason = StallService.CanUseRescueSupply(state)
    local lvCfg = (b.stall_level >= 1) and getLevelCfg(b.stall_level) or { name = "尚未支摊", passive_income_per_5s = 0.0 }
    local helperCount = getHelperCount(b)
    local maxHelpers = StallService.GetMaxHelpers(state)

    return {
        active = b.stall_level >= 1,
        stall_level = b.stall_level,
        level_name = lvCfg.name,
        stock = b.stall_stock,
        cashbox = b.stall_cashbox,
        cashbox_text = GameState.FormatMoney(b.stall_cashbox),
        cashbox_tier = StallService.GetCashboxTier(b.stall_cashbox),
        today_sales = b.stall_today_sales,
        today_revenue = b.stall_today_revenue,
        today_revenue_text = GameState.FormatMoney(b.stall_today_revenue),
        today_passive = GameState.SafeNum(b.stall_today_passive, 0.0),
        rain_awning_up = b.rain_awning_up,
        has_parttime_helper = helperCount >= 1,
        has_helper = helperCount >= 1,
        helper_count = helperCount,
        max_helpers = maxHelpers,
        cook_duration = StallService.GetCookDuration(state),
        passive_income_per_5s = GameState.SafeNum(lvCfg.passive_income_per_5s, 0.0),
        online_order_mult = GameState.SafeNum(state.stall and state.stall.online_order_mult, 1.0),
        regulars = math.floor(state.stall.regulars + 0.5),
        reputation_shop = math.floor(state.stall.reputation_shop + 0.5),
        has_red_flag = state.stall.has_red_flag == true,
        skus = StallService.GetSkus(state),
        supply_packs = StallService.GetSupplyPacks(state),
        can_use_rescue_supply = canRescue,
        rescue_supply_reason = rescueReason,
        can_upgrade = canUp,
        can_upgrade_lv4 = canUpLv4,
        upgrade_reason = upReason,
        upgrade_cost = upCost,
        upgrade_cost_text = GameState.FormatMoney(upCost),
        next_upgrade_cost = upCost,
        next_upgrade_cost_text = GameState.FormatMoney(upCost),
        can_hire_helper = canHire,
        hire_reason = hireReason,
        hire_cost = hireCost,
        hire_cost_text = GameState.FormatMoney(hireCost),
        next_helper_cost = hireCost,
        next_helper_cost_text = GameState.FormatMoney(hireCost),
    }
end

--- Sprint 2A：「铁板以做代说」无弹窗实操事件沉淀（林默暴雨夜多加一颗蛋免单 / 陆志远被裁夜两勺暴辣 / 当场退回预制料包）
---@param state table
---@param deedId "linmo_free_egg"|"lu_extra_spicy"|"refuse_prefab"|string
---@param opts? { year?: integer, label?: string, priceText?: string, roastNote?: string }
---@return boolean ok, string msg, table|nil detail
function StallService.RecordSilentCookingDeed(state, deedId, opts)
    if type(state) ~= "table" or type(deedId) ~= "string" or deedId == "" then
        return false, "无效的铁板实操记录。", nil
    end
    local curYear = math.floor(GameState.SafeNum(type(opts) == "table" and opts.year or state.year, 2015))
    local deedDefs = {
        linmo_free_egg = {
            memory_flag = "MEM_2015_LINMO_EGG",
            deed_key = "deed_linmo_free_egg",
            npc_id = "lin_mo",
            rel_delta = 14,
            trust_delta = 12,
            rep_delta = 3,
            network_delta = 0,
            shop_rep_delta = 3,
            label = "暴雨夜给余额 ¥11.4 的林默偷偷多打一颗蛋并免单",
            price_text = "¥0 (倒贴成本 ¥4)",
            roast_note = "嘴上喊着小本生意，手比算盘先心软。",
            tag = "善意",
            float_text = "偷偷多打一颗蛋 · 免单!",
            theater_scene_id = "SCENE_DEED_2015_LINMO_EGG",
            timeline = "暴雨夜看着余额仅剩 ¥11.4 的林默，你没多问一句，偷偷多打一颗蛋并挥手免单。",
        },
        lu_extra_spicy = {
            memory_flag = "MEM_2020_LU_SPICY",
            deed_key = "deed_lu_extra_spicy",
            npc_id = "lu_zhiyuan",
            rel_delta = 15,
            trust_delta = 14,
            rep_delta = 2,
            network_delta = 6,
            shop_rep_delta = 2,
            label = "被裁夜给西装陆志远狠刷两勺暴辣酱",
            price_text = "¥15 (附赠纸巾半包)",
            roast_note = "他擦着眼泪嘴硬说辣椒太呛，临走留下出海人脉。",
            tag = "体面",
            float_text = "两勺暴辣 · 体面落泪!",
            theater_scene_id = "SCENE_DEED_2020_LU_SPICY",
            timeline = "被裁那晚陆志远穿着西装蹲在摊前，你默默狠刷两勺暴辣酱，给他留足成年人的体面。",
        },
        refuse_prefab = {
            memory_flag = "MEM_2018_REFUSE_PREFAB",
            extra_flag = "MEM_2018_CRAFT_KEEP",
            deed_key = "deed_refuse_prefab",
            npc_id = "mei_jie",
            rel_delta = 10,
            trust_delta = 10,
            rep_delta = 4,
            network_delta = 0,
            shop_rep_delta = 6,
            label = "铁板前当场退回工业预制料包坚持现烤现刷",
            price_text = "少赚快钱 ¥8,000",
            roast_note = "资本嫌你翻铲慢，街坊却用脚投了十年票。",
            tag = "手艺",
            float_text = "退回预制料 · 守住老味道!",
            theater_scene_id = nil,
            timeline = "当场退回送上门的工业预制料包，守住南门铁板滚烫手温。",
        },
    }

    local def = deedDefs[deedId]
    if def == nil then
        local customLabel = (type(opts) == "table" and opts.label) or deedId
        local customPrice = (type(opts) == "table" and opts.priceText) or "¥0"
        local customRoast = (type(opts) == "table" and opts.roastNote) or "一念之间的铁板抉择。"
        MemoryService.RecordDeed(state, "deed_" .. deedId, {
            year = curYear,
            label = customLabel,
            priceText = customPrice,
            roastNote = customRoast,
            tag = "实绩",
        })
        return true, customLabel, {
            deed_id = deedId,
            already_recorded = false,
            float_text = customLabel,
            theater_scene_id = nil,
        }
    end

    local flagKey = "SILENT_DEED_" .. deedId
    local already = MemoryService.Has(state, flagKey)
    MemoryService.Record(state, def.memory_flag, { year = curYear })
    if type(def.extra_flag) == "string" then
        MemoryService.Record(state, def.extra_flag, { year = curYear })
    end
    GameState.SetFlag(state, flagKey, true)
    MemoryService.RecordDeed(state, def.deed_key, {
        year = curYear,
        label = def.label,
        priceText = def.price_text,
        roastNote = def.roast_note,
        tag = def.tag,
    })

    if not already then
        if type(def.npc_id) == "string" then
            GameState.AdjustNpcRelation(state, def.npc_id, def.rel_delta, def.label)
            GameState.AdjustNpcTrust(state, def.npc_id, def.trust_delta)
        end
        if state.resources then
            state.resources.reputation = GameState.Clamp(GameState.SafeNum(state.resources.reputation, 0.0) + def.rep_delta, 0.0, 100.0)
            if def.network_delta > 0 then
                state.resources.network = GameState.Clamp(GameState.SafeNum(state.resources.network, 0.0) + def.network_delta, 0.0, 100.0)
            end
        end
        if state.stall and def.shop_rep_delta > 0 then
            state.stall.reputation_shop = GameState.Clamp(GameState.SafeNum(state.stall.reputation_shop, 56.0) + def.shop_rep_delta, 0.0, 100.0)
        end
        GameState.AddTimeline(state, def.timeline, "stall")
    end

    return true, def.float_text, {
        deed_id = deedId,
        already_recorded = already,
        memory_flag = def.memory_flag,
        npc_id = def.npc_id,
        float_text = def.float_text,
        theater_scene_id = def.theater_scene_id,
    }
end

return StallService
