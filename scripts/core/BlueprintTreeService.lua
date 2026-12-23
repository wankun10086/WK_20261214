--- M8 蓝图研发树服务（蓝图唯一消耗口：摊位 stall 5 节点 + 办公室 office 5 节点，总消耗 32 蓝图）
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")

---@class BlueprintTreeService
local BlueprintTreeService = {}

---@type table[]
local NODES = {
    -- 摊位研发线（共 16 蓝图）
    {
        id = "bp_stall_crit_window",
        category = "stall",
        name = "精准翻面火候",
        desc = "掌握铁板最佳受热区间，翻面暴击黄金窗口 +8%。",
        cost = 2,
        prereq_id = nil,
        effect_summary = "暴击窗口 +8%",
        bonuses = { crit_window_add = 0.08 },
    },
    {
        id = "bp_stall_bulk_supply",
        category = "stall",
        name = "批发直采议价",
        desc = "与老周批发市场签下直采协议，冷面食材进货享九折。",
        cost = 3,
        prereq_id = "bp_stall_crit_window",
        effect_summary = "进货成本 -10%",
        bonuses = { stock_discount = 0.10 },
    },
    {
        id = "bp_stall_combo_master",
        category = "stall",
        name = "铁板连击手艺",
        desc = "连续完美翻面形成节奏记忆，连击暴击收益额外 +12%。",
        cost = 3,
        prereq_id = "bp_stall_crit_window",
        effect_summary = "连击加成 +12%",
        bonuses = { combo_bonus = 0.12 },
    },
    {
        id = "bp_stall_neon_traffic",
        category = "stall",
        name = "网红灯牌引流",
        desc = "升级霓虹招牌与打卡动线，夜市摊位客流速度 +15%。",
        cost = 4,
        prereq_id = "bp_stall_bulk_supply",
        effect_summary = "口碑客流 +15%",
        bonuses = { traffic_mult = 0.15 },
    },
    {
        id = "bp_stall_flagship_brand",
        category = "stall",
        name = "南门旗舰品牌",
        desc = "打响南门烤冷面招牌，售价与堂食溢价 +15%，客流再 +10%。",
        cost = 4,
        prereq_id = "bp_stall_neon_traffic",
        effect_summary = "品牌溢价 +15% · 客流 +10%",
        bonuses = { stall_price_mult = 0.15, traffic_mult = 0.10 },
    },

    -- 办公室研发线（共 16 蓝图）
    {
        id = "bp_office_pmf_sprint",
        category = "office",
        name = "敏捷迭代看板",
        desc = "梳理需求排期与用户访谈闭环，PMF 研发增速 +20%。",
        cost = 2,
        prereq_id = nil,
        effect_summary = "PMF 研发 +20%",
        bonuses = { pmf_mult = 0.20 },
    },
    {
        id = "bp_office_auto_qa",
        category = "office",
        name = "自动化测试流水线",
        desc = "上线持续集成与回归测试，办公室故障触发间隔延长 30%。",
        cost = 3,
        prereq_id = "bp_office_pmf_sprint",
        effect_summary = "故障率降低 30%",
        bonuses = { bug_interval_mult = 0.30 },
    },
    {
        id = "bp_office_saas_funnel",
        category = "office",
        name = "订阅留存漏斗",
        desc = "打磨付费转化与续费提醒，办公室日结营收 +15%。",
        cost = 3,
        prereq_id = "bp_office_pmf_sprint",
        effect_summary = "办公室营收 +15%",
        bonuses = { office_income_mult = 0.15 },
    },
    {
        id = "bp_office_opc_copilot",
        category = "office",
        name = "AI 协同工作流",
        desc = "接入智能体辅助开发与客服，PMF 研发 +20% 且办公室营收 +20%。",
        cost = 4,
        prereq_id = "bp_office_auto_qa",
        effect_summary = "OPC 效率 +20% · PMF +20%",
        bonuses = { pmf_mult = 0.20, office_income_mult = 0.20 },
    },
    {
        id = "bp_office_moat",
        category = "office",
        name = "核心技术护城河",
        desc = "沉淀专有算法与高粘性生态，办公室营收与估值能力再 +20%。",
        cost = 4,
        prereq_id = "bp_office_saas_funnel",
        effect_summary = "办公室营收 +20%",
        bonuses = { office_income_mult = 0.20 },
    },
}

---@type table<string, table>
local NODES_BY_ID = {}
for i = 1, #NODES do
    NODES_BY_ID[NODES[i].id] = NODES[i]
end

---@param state table|nil
---@return table<string, boolean>
local function ensureUnlockedMap(state)
    if type(state) ~= "table" then
        return {}
    end
    if type(state.blueprints_unlocked) ~= "table" then
        state.blueprints_unlocked = {}
    end
    return state.blueprints_unlocked
end

--- 获取全部蓝图研发节点视图（供人生面板「蓝图研发」Tab 展示）
---@param state table
---@return table[]
function BlueprintTreeService.GetNodes(state)
    local unlockedMap = ensureUnlockedMap(state)
    local curBp = math.floor(GameState.SafeNum(state and state.resources and state.resources.blueprint, 0))
    local out = {}
    for i = 1, #NODES do
        local n = NODES[i]
        local unlocked = unlockedMap[n.id] == true
        local prereqMet = (n.prereq_id == nil) or (unlockedMap[n.prereq_id] == true)
        local prereqDef = n.prereq_id and NODES_BY_ID[n.prereq_id] or nil
        local canUnlock = (not unlocked) and prereqMet and (curBp >= n.cost)
        table.insert(out, {
            id = n.id,
            category = n.category,
            name = n.name,
            desc = n.desc,
            cost = n.cost,
            unlocked = unlocked,
            can_unlock = canUnlock,
            prereq_id = n.prereq_id,
            prereq_name = prereqDef and prereqDef.name or nil,
            effect_summary = n.effect_summary,
        })
    end
    return out
end

--- 解锁指定蓝图研发节点
---@param state table
---@param nodeId string
---@return boolean ok, string msg
function BlueprintTreeService.Unlock(state, nodeId)
    if type(state) ~= "table" or type(state.resources) ~= "table" then
        return false, "状态未初始化。"
    end
    local def = NODES_BY_ID[nodeId]
    if not def then
        return false, "未找到指定蓝图研发节点。"
    end
    local unlockedMap = ensureUnlockedMap(state)
    if unlockedMap[nodeId] == true then
        return false, string.format("【%s】已完成研发。", def.name)
    end
    if def.prereq_id ~= nil and unlockedMap[def.prereq_id] ~= true then
        local pre = NODES_BY_ID[def.prereq_id]
        return false, string.format("需先完成前置研发【%s】。", pre and pre.name or def.prereq_id)
    end
    local curBp = math.floor(GameState.SafeNum(state.resources.blueprint, 0))
    if curBp < def.cost then
        return false, string.format("蓝图不足，研发【%s】需要 %d 点蓝图（当前 %d 点）。", def.name, def.cost, curBp)
    end

    state.resources.blueprint = curBp - def.cost
    unlockedMap[nodeId] = true
    GameState.AddTimeline(state, string.format("消耗 %d 点蓝图完成研发【%s】（%s）！", def.cost, def.name, def.effect_summary), "life")

    if def.category == "office" and state.startup and state.startup.active then
        local okSu, StartupService = pcall(require, "core.StartupService")
        if okSu and type(StartupService) == "table" and type(StartupService.RecalculateMetrics) == "function" then
            StartupService.RecalculateMetrics(state)
        end
    end

    return true, string.format("研发成功！【%s】已生效（%s）。", def.name, def.effect_summary)
end

--- 查询指定加成键的累计蓝图研发收益
--- 支持 key: "crit_window_add", "stock_discount", "traffic_mult", "combo_bonus", "pmf_mult", "office_income_mult", "bug_interval_mult", "stall_price_mult"
---@param state table|nil
---@param key string
---@return number
function BlueprintTreeService.GetBonus(state, key)
    if type(state) ~= "table" or type(state.blueprints_unlocked) ~= "table" or type(key) ~= "string" then
        return 0.0
    end
    local sum = 0.0
    for nodeId, isUnlocked in pairs(state.blueprints_unlocked) do
        if isUnlocked == true then
            local def = NODES_BY_ID[nodeId]
            if def and type(def.bonuses) == "table" and type(def.bonuses[key]) == "number" then
                sum = sum + def.bonuses[key]
            end
        end
    end
    return sum
end

--- 检查当前是否存在可立即解锁的蓝图研发节点（供底栏 [人生] 提示标使用）
---@param state table|nil
---@return boolean
function BlueprintTreeService.HasAvailableUnlock(state)
    if type(state) ~= "table" or type(state.resources) ~= "table" then
        return false
    end
    local curBp = math.floor(GameState.SafeNum(state.resources.blueprint, 0))
    if curBp <= 0 then
        return false
    end
    local unlockedMap = type(state.blueprints_unlocked) == "table" and state.blueprints_unlocked or {}
    for i = 1, #NODES do
        local n = NODES[i]
        if unlockedMap[n.id] ~= true then
            local prereqMet = (n.prereq_id == nil) or (unlockedMap[n.prereq_id] == true)
            if prereqMet and curBp >= n.cost then
                return true
            end
        end
    end
    return false
end

return BlueprintTreeService
