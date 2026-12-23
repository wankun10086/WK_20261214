--- L5 Tap 成就安全封装：本地持久化至 SaveManager meta，在线时安全 pcall 上报 sdk:UnlockAchievement，离线绝不报错
--- 纯 Lua 5.4，零 3D/UI 引擎依赖
local GameState = require("core.GameState")
local SaveManager = require("core.SaveManager")

---@class AchievementBridge
local AchievementBridge = {}

local ACHIEVEMENTS = {
    {
        id = "ach_first_night",
        name = "首夜开张",
        desc = "扛过 2015 毕业首夜阵雨考验，正式在南门夜市站稳脚跟。",
    },
    {
        id = "ach_office_101",
        name = "孵化楼 101",
        desc = "租下创业首工位并帮周子杰跑通最小原型 v0.1。",
    },
    {
        id = "ach_first_vc",
        name = "首轮融资",
        desc = "成功向投资人路演并签署天使轮或 A 轮 Term Sheet。",
    },
    {
        id = "ach_opc_2023",
        name = "一人成军",
        desc = "踩中 2023 AI 算力平权浪潮，转型灵犀 AI 一人公司（OPC）。",
    },
    {
        id = "ach_buy_house",
        name = "安家置业",
        desc = "在这座城市购入属于自己的一套房产。",
    },
    {
        id = "ach_blueprint_master",
        name = "蓝图大师",
        desc = "累计解锁 5 个及以上蓝图研发树节点。",
    },
    {
        id = "ach_close_friend",
        name = "生死挚友",
        desc = "与任意一位街区核心伙伴好感度达到 80 及以上。",
    },
    {
        id = "ach_comeback",
        name = "跌倒再起",
        desc = "真实经历公司查封与连带债务低谷，还清债务东山再起。",
    },
    {
        id = "ach_finish_2035",
        name = "廿载春秋",
        desc = "完整走完 2015–2035 二十年平行人生并生成毕业纪念小票。",
    },
    {
        id = "ach_no_regret",
        name = "无憾人生",
        desc = "在 2035 终局弥补当年遗憾并斩获 S 级人生评价。",
    },
}

local ACH_BY_ID = {}
for i = 1, #ACHIEVEMENTS do
    ACH_BY_ID[ACHIEVEMENTS[i].id] = ACHIEVEMENTS[i]
end

---@param achId string
local function reportToSdkSafe(achId)
    pcall(function()
        if sdk ~= nil and type(sdk.UnlockAchievement) == "function" then
            sdk:UnlockAchievement(achId)
        end
    end)
end

--- 解锁指定成就（写入本地 meta 并安全尝试上报 Tap SDK，离线环境绝不报错）
---@param achId string
---@param state? table
---@param opts? { skipMeta?: boolean, skip_meta?: boolean, skip_save_meta?: boolean }
---@return boolean newlyUnlocked, table|nil def
function AchievementBridge.Unlock(achId, state, opts)
    local def = ACH_BY_ID[achId]
    if not def then
        return false, nil
    end
    if type(opts) == "table" and (opts.skipMeta == true or opts.skip_meta == true or opts.skip_save_meta == true) then
        return false, def
    end

    local meta = SaveManager.LoadMeta()
    if type(meta.unlocked_achievements) ~= "table" then
        meta.unlocked_achievements = {}
    end
    if meta.unlocked_achievements[achId] == true then
        return false, def
    end

    meta.unlocked_achievements[achId] = true
    SaveManager.SaveMeta(meta)
    reportToSdkSafe(achId)
    return true, def
end

---@param state table|nil
---@param opts? table
---@param outList table[]
local function checkStateMilestones(state, opts, outList)
    if type(state) ~= "table" then
        return
    end
    local function tryUnlock(id)
        local newly, def = AchievementBridge.Unlock(id, state, opts)
        if newly and def then
            table.insert(outList, def)
        end
    end

    if state.startup then
        local vr = state.startup.vc_round
        if type(vr) == "string" and vr ~= "" and vr ~= "none" then
            tryUnlock("ach_first_vc")
        end
        if state.startup.pivoted_to_opc == true then
            tryUnlock("ach_opc_2023")
        end
    end
    if (state.finance and state.finance.has_house == true) or (state.life_ext and (tonumber(state.life_ext.owned_houses) or 0) >= 1) then
        tryUnlock("ach_buy_house")
    end
    if type(state.blueprints_unlocked) == "table" then
        local cnt = 0
        for _, v in pairs(state.blueprints_unlocked) do
            if v == true then
                cnt = cnt + 1
            end
        end
        if cnt >= 5 then
            tryUnlock("ach_blueprint_master")
        end
    end
    if state.family_state and type(state.family_state.npcs) == "table" then
        for _, npc in pairs(state.family_state.npcs) do
            if type(npc) == "table" and GameState.SafeNum(npc.relation, 0.0) >= 80.0 then
                tryUnlock("ach_close_friend")
                break
            end
        end
    end
end

--- 任务完成成就钩子（由 QuestManager.completeQuest 安全调用）
---@param state table
---@param questId string
---@return table[] newlyUnlocked
function AchievementBridge.OnQuestCompleted(state, questId)
    local unlocked = {}
    local qMap = {
        MQ_06 = "ach_first_night",
        MQ08_04 = "ach_first_night",
        MQ20_05 = "ach_first_night",
        MQ24_01 = "ach_first_night",
        MQ_09 = "ach_office_101",
        MQ_04_01 = "ach_opc_2023",
        SQ_LIFE_BUY_HOME = "ach_buy_house",
    }
    local mapped = qMap[questId]
    if mapped then
        local newly, def = AchievementBridge.Unlock(mapped, state)
        if newly and def then
            table.insert(unlocked, def)
        end
    end
    checkStateMilestones(state, nil, unlocked)
    return unlocked
end

--- 终局成就评估钩子（由 EndingEvaluator.Evaluate 调用，严格遵循 skipMeta）
---@param state table
---@param endingResult table
---@param opts? table
---@return table[] newlyUnlocked
function AchievementBridge.CheckEndingAchievements(state, endingResult, opts)
    local unlocked = {}
    if type(opts) == "table" and (opts.skipMeta == true or opts.skip_meta == true or opts.skip_save_meta == true) then
        return unlocked
    end
    local function tryUnlock(id)
        local newly, def = AchievementBridge.Unlock(id, state, opts)
        if newly and def then
            table.insert(unlocked, def)
        end
    end

    if type(endingResult) == "table" then
        if math.floor(tonumber(endingResult.year) or 2015) >= 2035 then
            tryUnlock("ach_finish_2035")
        end
        if endingResult.ending_id == "comeback" then
            tryUnlock("ach_comeback")
        end
        if endingResult.regret_fulfilled == true and endingResult.grade == "S" then
            tryUnlock("ach_no_regret")
        end
    end
    checkStateMilestones(state, opts, unlocked)
    return unlocked
end

--- 获取全部成就清单与解锁状态（供图鉴弹窗展示）
---@return table[]
function AchievementBridge.GetAllAchievements()
    local meta = SaveManager.LoadMeta()
    local unlockedMap = type(meta.unlocked_achievements) == "table" and meta.unlocked_achievements or {}
    local out = {}
    for i = 1, #ACHIEVEMENTS do
        local a = ACHIEVEMENTS[i]
        table.insert(out, {
            id = a.id,
            name = a.name,
            desc = a.desc,
            unlocked = unlockedMap[a.id] == true,
        })
    end
    return out
end

return AchievementBridge
