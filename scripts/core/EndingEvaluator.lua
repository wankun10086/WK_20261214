--- 6 维平行人生评估（财富/幸福/健康/家庭/成就/无憾）、8 种结局优先级判定、
--- 20 称号、4 种平凡人生变体、3 枚印章与完整《如果当年》时光纪念册（EndingMemoirPayload）生成
--- 纯 Lua 5.4，零 3D/UI 引擎依赖，零原生 Emoji，货币统一半角 ¥/元
local GameState = require("core.GameState")
local SaveManager = require("core.SaveManager")
local MemoryService = require("core.MemoryService")
local NarrativeTheaterService = require("core.NarrativeTheaterService")
local EraSynergyService = require("core.EraSynergyService")
local StoryData = require("data.story_theater_scenes")

---@class EndingEvaluator
local EndingEvaluator = {}

--- 判断是否真实经历了创业负债/查封并清偿债务后东山再起（主动无债清算或未融资不计入 comeback）
---@param state table
---@return boolean
local function hasRealComeback(state)
    local db = state and state.debt_and_buffs
    local su = state and state.startup
    if type(db) ~= "table" then
        return false
    end
    local hadRealDebt = GameState.SafeNum(db.debt_initial, 0.0) > 0.5
        and GameState.SafeNum(db.debt_paid, 0.0) > 0.5
    local debtCleared = (db.debt_cleared == true) and (GameState.SafeNum(db.personal_debt, 0.0) <= 1.0)
    local stoodBackUp = (type(su) ~= "table") or (su.bankrupt_sealed ~= true)
    return (db.was_bankrupt == true) and hadRealDebt and debtCleared and stoodBackUp
end

--- 检查开局选定的「当年遗憾」是否已弥补
---@param state table
---@param netWorth number
---@return boolean
function EndingEvaluator.CheckRegretFulfilled(state, netWorth)
    local r = state.profile and state.profile.regret
    if type(r) ~= "table" then
        return false
    end
    if r.fulfilled == true then
        return true
    end
    if state.quests and state.quests.states and state.quests.states[r.id] == "COMPLETED" then
        r.fulfilled = true
        return true
    end

    local ct = r.condition_type or "stall_master"
    local target = GameState.SafeNum(r.target_value, 1.0)
    local ok = false

    if ct == "stall_master" or ct == "biz_level" then
        local reqLv = math.max(3, math.floor(target))
        ok = (state.buildings.stall_level >= reqLv) or (GameState.SafeNum(state.stall and state.stall.total_served, 0) >= 80)
    elseif ct == "startup_partner" then
        local zhou = state.family_state and state.family_state.npcs and state.family_state.npcs.zhou_zijie
        local zhouRel = zhou and GameState.SafeNum(zhou.relation, 0.0) or 0.0
        ok = state.buildings.office_rented and state.buildings.office_prototype_done
            and (GameState.SafeNum(state.startup and state.startup.pmf, 0.0) >= 75.0
                or (state.startup and state.startup.pivoted_to_opc == true)
                or zhouRel >= 85.0)
    elseif ct == "npc_su_nian" then
        local sn = state.family_state.npcs.su_nian
        ok = (sn ~= nil and sn.relation >= target) or MemoryService.Has(state, "MEM_2030_SUNIAN_STAY")
    elseif ct == "comeback_clear" then
        ok = hasRealComeback(state)
    elseif ct == "npc_lin_mo" then
        ok = (state.stats.linmo_served >= target)
            or (state.family_state.npcs.lin_mo and state.family_state.npcs.lin_mo.relation >= 70.0)
            or MemoryService.Has(state, "MEM_2015_LINMO_EGG")
    elseif ct == "owned_houses" then
        ok = state.finance.has_house == true
    elseif ct == "net_worth" then
        ok = (netWorth >= target) and (state.debt_and_buffs.personal_debt <= 1.0)
    else
        ok = (state.buildings.stall_level >= 3)
    end

    r.fulfilled = (ok == true)
    -- 同步回填心愿任务状态，避免 HUD 心愿进度与终局纪念册“已弥补”结论不一致
    if r.fulfilled and type(r.id) == "string" and r.id ~= ""
        and type(state.quests) == "table" and type(state.quests.states) == "table"
        and state.quests.states[r.id] ~= nil and state.quests.states[r.id] ~= "COMPLETED" then
        state.quests.states[r.id] = "COMPLETED"
    end
    return ok == true
end

--- 评估可解锁称号列表
---@param state table
---@param scores table
---@param netWorth number
---@return table[]
function EndingEvaluator.EvaluateTitles(state, scores, netWorth)
    local npcsData = GameState.GetNpcsData()
    local byId = (npcsData and type(npcsData.titles_by_id) == "table") and npcsData.titles_by_id or {}
    local earned = {}

    local function addIf(cond, tid, fallbackName)
        if cond then
            local def = byId[tid]
            table.insert(earned, {
                id = tid,
                name = (def and def.name) or fallbackName,
                desc = (def and def.desc) or "",
            })
        end
    end

    local npcs = state.family_state.npcs or {}
    local linMoRel = npcs.lin_mo and npcs.lin_mo.relation or 0.0
    local zhouRel = npcs.zhou_zijie and npcs.zhou_zijie.relation or 0.0
    local chenRel = npcs.chen_xiaoman and npcs.chen_xiaoman.relation or 0.0
    local suRel = npcs.su_nian and npcs.su_nian.relation or 0.0

    addIf(hasRealComeback(state) and scores.wealth >= 60, "comeback_king", "跌倒过的人")
    addIf(state.debt_and_buffs.buff_demotion_strike == true or (state.debt_and_buffs.was_bankrupt == true and GameState.SafeNum(state.debt_and_buffs.debt_initial, 0.0) > 0.5), "take_off_gown", "脱下长衫")
    addIf(state.startup.pivoted_to_opc == true, "opc_pioneer", "一人成军")
    addIf(state.buildings.stall_level >= 2 and state.stall.unlocked_skus["sku_secret"] == true, "sauce_master", "一勺酱打天下")
    addIf(scores.wealth >= 85, "era_surfer", "时代弄潮儿")
    addIf(linMoRel >= 60 or state.stats.linmo_served >= 5 or MemoryService.Has(state, "MEM_2015_LINMO_EGG"), "midnight_diner", "深夜食堂")
    addIf(MemoryService.Has(state, "MEM_2020_FAIR_SUPPLY") or MemoryService.Has(state, "MEM_2020_KEEP_XIAOMAN"), "winter_survivor", "扛过冬天的人")
    addIf(state.stall.total_served >= 20, "ten_year_shop", "十年一店")
    addIf(zhouRel >= 65 and chenRel >= 55, "loyal_partner", "同舟共济")
    addIf((not state.debt_and_buffs.was_bankrupt) and state.startup.vc_round == "none" and netWorth >= 1000000, "self_made", "自力更生")
    addIf(state.startup.vc_round == "series_a", "capital_rider", "资本博弈手")
    addIf(suRel >= 70 or MemoryService.Has(state, "MEM_2030_SUNIAN_STAY"), "long_term_love", "雨夜撑伞人")
    addIf(scores.health >= 85, "health_champ", "跑完全马的同龄人")
    addIf(state.skills.courage >= 50, "brave_leap", "孤勇者")
    addIf(#earned == 0 or state.quests.completed_count >= 5, "ordinary_hero", "烟火普通人")

    return earned
end

--- 为平凡结局匹配 4 种温情变体（正式接线 npcs_m0.endings.ordinary.variants）
---@param state table
---@param scores table
---@param endingDef table|nil
---@return table|nil
local function resolveOrdinaryVariant(state, scores, endingDef)
    local variants = (type(endingDef) == "table" and type(endingDef.variants) == "table") and endingDef.variants or nil
    if variants == nil then
        return nil
    end
    local key = "family"
    if (state.debt_and_buffs and GameState.SafeNum(state.debt_and_buffs.personal_debt, 0.0) > 1.0)
        or (state.debt_and_buffs and state.debt_and_buffs.was_bankrupt == true) then
        key = "debt"
    elseif scores.health >= 82 and scores.health >= scores.family then
        key = "health"
    elseif scores.family >= 68 then
        key = "family"
    else
        key = "civil"
    end
    local v = variants[key] or variants.family or variants.civil
    if type(v) ~= "table" then
        return nil
    end
    return {
        id = key,
        title = v.subtitle or "烟火普通人",
        subtitle = v.subtitle or "烟火普通人",
        summary = v.summary or "",
        epilogue_line = v.epilogue_line or "",
    }
end

--- 统一展开终局文学文本中的年份与跨度占位符
---@param raw any
---@param startYear integer
---@param endYear integer
---@param span integer
---@return string
local function expandYearTokens(raw, startYear, endYear, span)
    local s = tostring(raw or "")
    s = s:gsub("{start_year}", tostring(startYear))
    s = s:gsub("{end_year}", tostring(endYear))
    s = s:gsub("{span}", tostring(span))
    return s
end

--- 构建三段式电影文学结局正文（ending_narrative）
---@param state table
---@param endingId string
---@param endingDef table|nil
---@param ordinaryVar table|nil
---@param startYear integer
---@param endYear integer
---@param netWorth number
---@param routeLabel string
---@return { scene_opening: string, life_slice: string, closing_resonance: string }
local function buildEndingNarrative(state, endingId, endingDef, ordinaryVar, startYear, endYear, netWorth, routeLabel)
    local span = math.max(1, endYear - startYear)
    if type(endingDef) == "table" and type(endingDef.narrative) == "table" then
        local n = endingDef.narrative
        local rawOpen = n.scene_opening or ""
        local rawSlice = (ordinaryVar and ordinaryVar.summary ~= "" and ordinaryVar.summary)
            or n.life_slice
            or (endingDef.summary or "")
        local rawClose = (ordinaryVar and ordinaryVar.epilogue_line ~= "" and ordinaryVar.epilogue_line)
            or n.closing_resonance
            or (endingDef.epilogue_line or "")
        return {
            scene_opening = expandYearTokens(rawOpen, startYear, endYear, span),
            life_slice = expandYearTokens(rawSlice, startYear, endYear, span),
            closing_resonance = expandYearTokens(rawClose, startYear, endYear, span),
        }
    end

    local openLine = string.format(
        "%d 年夏天走出南门红砖拱门时，风里还飘着廉价烤肠与打印店油墨的味道。一晃 %d 年过去，%d 年的清晨光影落在同一块石阶上，一切喧嚣终于沉静下来。",
        startYear,
        span,
        endYear
    )
    local midLine = (ordinaryVar and ordinaryVar.summary ~= "" and ordinaryVar.summary)
        or (endingDef and endingDef.summary)
        or string.format("这一世你以【%s】立身，积攒下 %s 身家，在时代的浪头间走出了属于自己的步伐。", routeLabel, GameState.FormatMoney(netWorth))
    local closeLine = (ordinaryVar and ordinaryVar.epilogue_line ~= "" and ordinaryVar.epilogue_line)
        or (endingDef and endingDef.epilogue_line)
        or "走出夜市回望灯火，这一世每一步都算数。"

    if endingId == "wealthy" then
        closeLine = string.format("从 %d 到 %d，你把当年手心那点微薄筹码滚成 %s 的底气。风停之后，你终于买下了余生的从容。", startYear, endYear, GameState.FormatMoney(netWorth))
    end
    return {
        scene_opening = expandYearTokens(openLine, startYear, endYear, span),
        life_slice = expandYearTokens(midLine, startYear, endYear, span),
        closing_resonance = expandYearTokens(closeLine, startYear, endYear, span),
    }
end

--- 构建「当年如果 · 关键分叉点复盘」（3-5 条，覆盖真实时代抉择 + 记忆锚点补足）
---@param state table
---@param startYear integer
---@return table[]
local function buildWhatIfForks(state, startYear)
    local forks = {}
    local templates = StoryData.what_if_templates or {}
    local eraChoices = (state.stats and type(state.stats.era_choices) == "table") and state.stats.era_choices or {}
    local orderedKeys = {
        { key = "era_2011_ecommerce", year = 2011 },
        { key = "era_2015_mobile", year = 2015 },
        { key = "era_2018_viral", year = 2018 },
        { key = "era_2020_resilience", year = 2020 },
        { key = "era_2023_ai_wave", year = 2023 },
        { key = "era_2027_nearfuture", year = 2027 },
        { key = "era_2030_letter", year = 2030 },
    }

    for i = 1, #orderedKeys do
        local ek = orderedKeys[i]
        local pickedOptId = eraChoices[ek.key]
        local tpl = templates[ek.key]
        if type(pickedOptId) == "string" and pickedOptId ~= "" and type(tpl) == "table" and type(tpl.options) == "table" then
            local optTpl = tpl.options[pickedOptId]
            if optTpl == nil then
                -- 二周目先知选项匹配兜底
                for _, v in pairs(tpl.options) do
                    optTpl = v
                    break
                end
            end
            if type(optTpl) == "table" then
                table.insert(forks, {
                    year = ek.year,
                    choiceId = ek.key,
                    title = tpl.title or string.format("%d 年关键抉择", ek.year),
                    chosen = optTpl.chosen,
                    gained = optTpl.gained,
                    lost = optTpl.lost,
                    whatIfOther = optTpl.whatIfOther,
                })
            end
        end
    end

    -- 补充关键人物/融资/记忆分叉（特别是第一章小票预览或关键人物抉择）
    if #forks < 5 and MemoryService.Has(state, "MEM_2020_SUNIAN_CALL") then
        table.insert(forks, {
            year = 2020,
            choiceId = "ARC_SUNIAN_ACT2",
            title = "2020 · 凌晨地铁口的雨夜来电",
            chosen = "合上救命报表，撑伞奔赴地铁口接苏念",
            gained = "留住了彼此十年并肩的底气与无憾情感线",
            lost = "通宵补表的体力与次日一笔短期回款",
            whatIfOther = "如果那一晚你按了静音继续改报表，第二天账面会多出几千块，但那把雨伞和那个人，也许就真的停在了 2020 年春天。",
        })
    elseif #forks < 5 and MemoryService.Has(state, "MEM_2020_MISSED_CALL") then
        table.insert(forks, {
            year = 2020,
            choiceId = "ARC_SUNIAN_ACT2",
            title = "2020 · 凌晨地铁口的雨夜来电",
            chosen = "咬牙熬夜赶完救命报表，错过了她的电话",
            gained = "稳住了次日团队现金与项目回款",
            lost = "和苏念之间从此隔起了一层客气而漫长的静默",
            whatIfOther = "如果那一晚你狠心合上电脑冲进雨里，报表或许会迟交半天，可往后十五年身边多出的一盏灯，千金难买。",
        })
    end

    if #forks < 5 and MemoryService.Has(state, "MEM_2015_GAMBLE_TERM") then
        table.insert(forks, {
            year = startYear,
            choiceId = "TERM_SHEET_FORK",
            title = string.format("%d · 资本支票与控制权博弈", startYear),
            chosen = "接下带对赌压力的天使投资支票",
            gained = "更早拿到扩张弹药与大厂级背书",
            lost = "股权稀释与随时悬在头顶的业绩倒计时",
            whatIfOther = "如果当年拒绝了带对赌的快钱、只靠夜市现金流慢慢滚雪球，你会穷上两年，却永远不必看投资人脸色做决定。",
        })
    elseif #forks < 5 and (state.buildings and state.buildings.office_rented) then
        table.insert(forks, {
            year = startYear,
            choiceId = "NAPKIN_BP_FORK",
            title = string.format("%d · 极光咖啡馆纸巾计划书", startYear),
            chosen = "签下纸巾 BP，与周子杰租下孵化楼 101 开启双线创业",
            gained = "跳出单纯出卖体力的天花板，拥有了跨时代产品船票",
            lost = "安稳准点下班的清闲与早期现金流安全垫",
            whatIfOther = "如果当年只守着夜市小推车不进孵化楼，你照样能攒下体面存款，只是 2023 年 AI 浪潮袭来时，你或许只能站在窗外观望。",
        })
    end

    if #forks < 3 then
        table.insert(forks, {
            year = startYear,
            choiceId = "OPENING_FORK",
            title = string.format("%d · 毕业当晚的第一步", startYear),
            chosen = "走出南门红砖拱门，亲手推起属于自己的摊车与事业",
            gained = "把命运的方向盘第一次攥回了自己掌心",
            lost = "按部就班领死工资的省心与一眼望到头的安稳",
            whatIfOther = "如果当年像现实里那样转身去挤早高峰地铁，你或许会避开许多失眠夜，但也永远不会遇见南门灯火下这群过命的老友。",
        })
    end

    local trimmed = {}
    for i = 1, math.min(5, #forks) do
        table.insert(trimmed, forks[i])
    end
    return trimmed
end

--- 动态组装「致十年前自己的一封信」（根据真实年份、结局、记忆锚点、挚友与遗憾拼接）
---@param state table
---@param startYear integer
---@param endYear integer
---@param endingId string
---@param regretFulfilled boolean
---@param npcFates table[]
---@param realLabel string
---@return { salutation: string, paragraphs: string[], signature: string, postscript: string }
local function composeLetterToPast(state, startYear, endYear, endingId, regretFulfilled, npcFates, realLabel)
    local frag = StoryData.letter_fragments or {}
    local openings = frag.openings or {}
    local salutation = openings[startYear] or string.format("写给 %d 年夏天站在南门红砖拱门下、手心全是汗的你：", startYear)

    local span = math.max(1, endYear - startYear)
    local paragraphs = {}
    local endRef = (frag.ending_reflections and frag.ending_reflections[endingId])
        or string.format("这 %d 年风大浪急，你摔过跤、也咬牙扛过关。如今尘埃落定，我想告诉你：你没给当年 %d 的自己丢人。", span, startYear)
    endRef = expandYearTokens(endRef, startYear, endYear, span)
    table.insert(paragraphs, endRef)

    -- 挑选最多 2 条本局真实触发的核心蝴蝶效应记忆段落
    local memParas = frag.memory_paragraphs or {}
    local priorityFlags = {
        "MEM_2020_SUNIAN_CALL",
        "MEM_2020_MISSED_CALL",
        "MEM_2015_LINMO_EGG",
        "MEM_2020_FAIR_SUPPLY",
        "MEM_2020_KEEP_XIAOMAN",
        "MEM_2018_CRAFT_KEEP",
        "MEM_2018_MCN_SOLD",
        "MEM_2023_LU_PARTNER",
        "MEM_2023_AI_HUMAN",
        "MEM_2027_KEEP_FIRE",
    }
    local addedMem = 0
    for i = 1, #priorityFlags do
        local fid = priorityFlags[i]
        if MemoryService.Has(state, fid) and type(memParas[fid]) == "string" then
            table.insert(paragraphs, memParas[fid])
            addedMem = addedMem + 1
            if addedMem >= 2 then
                break
            end
        end
    end

    -- 加入最深羁绊故人与现实对照组回望段
    local topNpc = type(npcFates) == "table" and npcFates[1] or nil
    if topNpc ~= nil then
        table.insert(paragraphs, string.format(
            "对了，如果你现在遇见%s，替我多说一句谢谢。后来我们才明白，穿越 %d 年风浪真正托住我们的，从来不是某个神秘风口，而是这些肯在黑夜里递来一把伞的人。相比现实里「%s」那条按部就班的旧路，这一世我们活得滚烫许多。",
            tostring(topNpc.name or "那位老友"),
            math.max(1, endYear - startYear),
            tostring(realLabel or "按部就班的轨迹")
        ))
    else
        table.insert(paragraphs, string.format(
            "相比现实世界里「%s」那条小心翼翼的旧轨道，这一次我们跌跌撞撞却真切地为自己活过一场。别怕未来，你比自己以为的更有韧性。",
            tostring(realLabel or "按部就班的轨迹")
        ))
    end

    local postscripts = frag.postscripts or {}
    local ps = regretFulfilled
        and (postscripts.fulfilled or "P.S. 当年那件遗憾，这一次我们亲手补上了。")
        or (postscripts.unfulfilled or "P.S. 没能按原计划走完的路，换一种方式也开出了花。")

    return {
        salutation = salutation,
        paragraphs = paragraphs,
        signature = string.format("%d 年清晨的你", endYear),
        postscript = ps,
    }
end

--- Sprint 2A：构建毒舌「平行人生热敏超市小票」数据（结合玩家真实 deed / AI 替回 / 伤疤 / 时代抉择与全服占比）
---@param state table
---@param ctx? { startYear?: integer, endYear?: integer, netWorth?: number, primaryTitle?: string, grade?: string, endingId?: string }
---@return table thermalReceipt
function EndingEvaluator.BuildThermalReceipt(state, ctx)
    local c = type(ctx) == "table" and ctx or {}
    local startYear = math.floor(GameState.SafeNum(c.startYear or (state and state.start_year), 2015))
    local endYear = math.floor(GameState.SafeNum(c.endYear or (state and state.year), 2035))
    local netWorth = GameState.SafeNum(c.netWorth, type(state) == "table" and GameState.GetNetWorth(state) or 0.0)
    local primaryTitle = tostring(c.primaryTitle or "烟火普通人")
    local grade = tostring(c.grade or "A")

    local deeds = MemoryService.GetReceiptDeeds(state)
    local scars = MemoryService.GetScars(state)
    local aiState = (type(state) == "table" and type(state.ai_reply) == "table") and state.ai_reply or {}
    local aiCount = math.floor(GameState.SafeNum(aiState.count, 0))
    local judas = (type(state) == "table" and type(state.judas_state) == "table") and state.judas_state or {}
    local su = (type(state) == "table" and type(state.startup) == "table") and state.startup or {}
    local stall = (type(state) == "table" and type(state.stall) == "table") and state.stall or {}
    local db = (type(state) == "table" and type(state.debt_and_buffs) == "table") and state.debt_and_buffs or {}
    local synMults = EraSynergyService.ComputeMultipliers(state)

    local lineItems = {}
    local function pushItem(yr, label, costText, tag)
        if #lineItems >= 8 then return end
        table.insert(lineItems, {
            year = math.floor(GameState.SafeNum(yr, startYear)),
            label = tostring(label),
            cost_text = tostring(costText),
            tag = tostring(tag or "实绩"),
        })
    end

    -- 1. 优先打印玩家真实做出的铁板以做代说 / AI 替回 / 犹大 / 黑天鹅 / 时代抉择实录
    for i = 1, #deeds do
        local d = deeds[i]
        pushItem(d.year, d.label, d.price_text or "¥0", d.tag or "实绩")
    end

    -- 2. 自动补全关键经营与人生骚操作明细，确保每张小票至少 5 行鲜活账单
    local totalServed = math.floor(GameState.SafeNum(stall.total_served, 0))
    local critServed = math.floor(GameState.SafeNum(stall.crit_served, 0))
    if totalServed > 0 then
        pushItem(startYear, string.format("南门铁板手烤冷面 x%d 份（焦香暴击 %d 次）", totalServed, critServed),
            GameState.FormatMoney(GameState.SafeNum(stall.total_revenue, 0.0), { with_sign = true }), "烟火")
    end
    if synMults.headline_combo_label ~= nil then
        local whole = math.floor(synMults.flywheel_mult)
        local frac = math.floor((synMults.flywheel_mult - whole) * 100.0 + 0.5)
        pushItem(endYear, "词条盘连乘构筑：" .. synMults.headline_combo_label,
            string.format("×%d.%02d", whole, frac), "构筑")
    end
    if math.floor(GameState.SafeNum(su.bankrupt_count, 0)) > 0 then
        pushItem(math.min(endYear, startYear + 5),
            db.debt_cleared and "孵化楼挂封条后清债杀回牌桌" or "孵化楼挂红白封条体验清盘",
            db.debt_cleared and "债务清零" or GameState.FormatMoney(GameState.SafeNum(db.personal_debt, 0.0)), "逆袭")
    end
    if su.pivoted_to_opc == true then
        pushItem(2023, "启动灵犀 AI 一人公司 (OPC)", GameState.FormatMoney(GameState.SafeNum(su.valuation, 0.0)), "算力")
    end
    if #lineItems < 5 then
        pushItem(startYear, string.format("%d 毕业首夜走出南门红砖拱门", startYear), "勇气无价", "启程")
    end
    if #lineItems < 5 then
        pushItem(endYear, string.format("%d 年终局身家盘点（%s级）", endYear, grade), GameState.FormatMoney(netWorth), "结账")
    end

    -- 3. 毒舌大红章与全服稀有度（严格根据真实行为与伤疤动态判定；同步核查 SCAR_AI_COLD_REPLY 杜绝 AI 敷衍却误盖守夜人！）
    local toxicStamp = "烟火气守夜人"
    local stampRatioText = "全服 18% 走出的烟火气守夜人"
    local stampColor = "#D97706"
    local roastFooter = "谢谢惠顾《如果当年》南门时光便利店：走过的弯路与多打的蛋，一律概不退换。"
    local hasAiReplySin = (aiCount >= 1) or MemoryService.HasScar(state, "SCAR_AI_COLD_REPLY")
    local judasSued = (judas.choice_id == "judas_sue")
        or (judas.choice_id == "judas_cut_ties")
        or MemoryService.Has(state, "MEM_2021_JUDAS_SUE")

    if hasAiReplySin and netWorth >= 400000 then
        toxicStamp = "赛博周扒皮"
        stampRatioText = "全服仅 6% 走出的赛博周扒皮"
        stampColor = "#DC2626"
        roastFooter = "账上钞票堆成山，回消息全靠 API——资本听了鼓掌，饭桌听了沉默。"
    elseif hasAiReplySin then
        toxicStamp = "AI 替回感情敷衍家"
        stampRatioText = "全服仅 9% 的 AI 替回感情敷衍家"
        stampColor = "#DC2626"
        roastFooter = "为了省 20% 体力把亲友交给机器人，2030 年那顿饭够你脚趾抠出三室一厅。"
    elseif MemoryService.HasScar(state, "SCAR_SQUEEZE_PARTNER") and judasSued then
        toxicStamp = "铁血条款机器"
        stampRatioText = "全服仅 7% 的铁血条款机器"
        stampColor = "#B91C1C"
        roastFooter = "每一条合同都滴水不漏，就是办公室冬天稍微有点费暖气。"
    elseif MemoryService.HasScar(state, "SCAR_PREFAB_SHORTCUT") then
        toxicStamp = "预制流量老油条"
        stampRatioText = "全服仅 11% 的预制流量老油条"
        stampColor = "#EA580C"
        roastFooter = "虽然赚了流量快钱，但老街坊咬第一口就知道你换了酱。"
    elseif math.floor(GameState.SafeNum(su.bankrupt_count, 0)) >= 1 and db.debt_cleared == true then
        toxicStamp = "清债杀回牌桌狠人"
        stampRatioText = "全服仅 8% 的清债杀回牌桌狠人"
        stampColor = "#0F766E"
        roastFooter = "别人挂一次封条就躺平，你脱下长衫烤冷面把债一分一分全还清。"
    elseif MemoryService.Has(state, "MEM_2015_LINMO_EGG") and #scars == 0 then
        toxicStamp = "嘴硬心软老铁板"
        stampRatioText = "全服仅 12% 的嘴硬心软老铁板"
        stampColor = "#D97706"
        roastFooter = "嘴上说在商言商，暴雨夜比谁都先多磕一颗蛋——这一世体面满分。"
    elseif su.pivoted_to_opc == true and netWorth >= 500000 then
        toxicStamp = "极简一人印钞机"
        stampRatioText = "全服仅 10% 的极简一人印钞机"
        stampColor = "#7C3AED"
        roastFooter = "别人招五十人内耗开会，你一台终端配铁板活成了全服最爽打工人反面教材。"
    end

    -- 4. 关键岔路口全服占比对照（严格对齐 EraChoiceService 全部真实 optionId，兼容旧别名与二周目先知选项）
    local eraMap = (type(state) == "table" and type(state.stats) == "table" and type(state.stats.era_choices) == "table")
        and state.stats.era_choices
        or {}
    local ratioCatalog = {
        {
            era_key = "era_2018_viral",
            year = 2018,
            title = "2018 短视频浪潮",
            options = {
                craft_word_of_mouth = { label = "拒签快钱守住手艺", pct = 38 },
                mcn_blitz = { label = "签 MCN 预制冲量", pct = 24 },
                angel_pitch_fasttrack = { label = "拿数据切资本快轨", pct = 38 },
                pitch_capital_fast = { label = "拿数据切资本快轨", pct = 38 },
                ng_2018_prophet = { label = "先知私域轻资产闭环", pct = 11 },
            },
            default_label = "稳步经营熬过流量潮",
            default_pct = 42,
        },
        {
            era_key = "era_2020_resilience",
            year = 2020,
            title = "2020 停摆寒冬",
            options = {
                fair_price_supply = { label = "平价保供守住街坊", pct = 41 },
                community_group_buy = { label = "转型社区接龙保供", pct = 34 },
                bottom_fish_shop = { label = "逆势抄底临街旺铺", pct = 25 },
                cut_cost = { label = "缓薪紧缩硬保现金", pct = 19 },
                ng_2020_prophet = { label = "先知冷链逆势抄底", pct = 10 },
            },
            default_label = "守住铁板微光等天亮",
            default_pct = 36,
        },
        {
            era_key = "era_2023_ai_wave",
            year = 2023,
            title = "2023 AI 浪潮",
            options = {
                ai_plus_flagship = { label = "算法反哺街区旗舰", pct = 41 },
                opc_pure_ai = { label = "极致无人化一人公司", pct = 22 },
                opc_all_in = { label = "极致无人化一人公司", pct = 22 },
                keep_brotherhood = { label = "全员配外挂不裁一人", pct = 37 },
                human_ai_team = { label = "全员配外挂不裁一人", pct = 37 },
                ng_2023_prophet = { label = "先知 AI 实体双核", pct = 12 },
            },
            default_label = "人机共生顺势换挡",
            default_pct = 37,
        },
        {
            era_key = "era_2030_letter",
            year = 2030,
            title = "2030 重逢回信",
            options = {
                toast_original_heart = { label = "敬当年敢出发的自己", pct = 44 },
                mentor_next_gen = { label = "设立南门毕业微基金", pct = 31 },
                expand_horizon = { label = "把烟火带向十座新城", pct = 25 },
                expand_ten_cities = { label = "把烟火带向十座新城", pct = 25 },
                ng_2030_prophet = { label = "两世无憾携手南门", pct = 14 },
            },
            default_label = "和过去的自己握手言和",
            default_pct = 44,
        },
    }

    local globalRatios = {}
    for i = 1, #ratioCatalog do
        local rc = ratioCatalog[i]
        local pickedId = eraMap[rc.era_key]
        local matched = (type(pickedId) == "string") and rc.options[pickedId] or nil
        table.insert(globalRatios, {
            year = rc.year,
            title = rc.title,
            choice_label = matched and matched.label or rc.default_label,
            server_pct = matched and matched.pct or rc.default_pct,
        })
    end

    -- 5. 下一周目解锁线索（针对本局缺憾给出重开钩子，驱动多结局与二周目探索）
    local nextRunHook = "下一周目线索：开启二周目【先知】路线或挑战 2008 / 2020 / 2024 平行毕业年，收集全套 8 大结局！"
    if #scars > 0 then
        nextRunHook = "下一周目线索：拒绝一切捷径伤疤 + 暴雨夜多打一颗蛋，解锁【全无疤体面完美档】与隐藏红章！"
    elseif math.floor(GameState.SafeNum(su.bankrupt_count, 0)) == 0 then
        nextRunHook = "下一周目线索：尝试高估值连带对赌体验查封，再凭夜市降维打击清债，解锁【清债杀回牌桌狠人】！"
    elseif not (su.pivoted_to_opc == true and netWorth >= 500000) then
        nextRunHook = "下一周目线索：2023 切入灵犀 AI 一人公司 (OPC) 并冲刺身家 ¥50万+，解锁【极简一人印钞机】红章！"
    end

    local seedHash = math.abs(math.floor(netWorth) + totalServed * 17 + #deeds * 31 + #scars * 97 + startYear) % 9000 + 1000
    return {
        receipt_no = string.format("RGDN-%d-%04d", endYear, seedHash),
        store_title = string.format("南门时光便利店 (%d-%d 终局小票)", startYear, endYear),
        customer_tag = string.format("顾客：%s · %s级", primaryTitle, grade),
        line_items = lineItems,
        subtotal_text = GameState.FormatMoney(netWorth),
        scar_count = #scars,
        scars = scars,
        toxic_stamp = toxicStamp,
        stamp_ratio_text = stampRatioText,
        stamp_color = stampColor,
        roast_footer = roastFooter,
        next_run_hook = nextRunHook,
        global_choice_ratios = globalRatios,
        barcode_seed = string.format("%d%04d%02d%02d", endYear, seedHash, #lineItems, #scars),
    }
end

--- 评估当前/终局 6 维得分、评级、8 种结局、平凡变体、3 枚印章与完整时光纪念册（EndingMemoirPayload）
---@param state table
---@param opts? { force_overwork?: boolean, skip_save_meta?: boolean, mark_finished?: boolean }
---@return table endingResult
function EndingEvaluator.Evaluate(state, opts)
    opts = opts or {}
    GameState.EnsureNarrativeState(state)
    local startYear = math.floor(GameState.SafeNum(state.start_year, GameState.START_YEAR))
    local endYear = math.floor(GameState.SafeNum(state.year, GameState.END_YEAR))
    local netWorth = GameState.GetNetWorth(state)
    local avgSalary = GameState.GetLocalAvgSalary(state)

    for i = 1, #state.profile.wishes do
        local w = state.profile.wishes[i]
        if w.id == "wish_house" and state.finance.has_house then
            w.done = true
        elseif w.id == "wish_business" and (state.buildings.stall_level >= 2 or state.buildings.office_prototype_done) then
            w.done = true
        elseif w.id == "wish_health_family" and (state.resources.health >= 70.0 and state.family_state.parents_rel >= 70.0) then
            w.done = true
        end
    end

    local wishesDone = 0
    local wishesUndone = 0
    for i = 1, #state.profile.wishes do
        if state.profile.wishes[i].done then
            wishesDone = wishesDone + 1
        else
            wishesUndone = wishesUndone + 1
        end
    end

    local regretFulfilled = EndingEvaluator.CheckRegretFulfilled(state, netWorth)

    -- 1. 6 维归一化得分 (0..100)
    local salaryRatio = math.max(0.0, netWorth / math.max(20000.0, avgSalary))
    local wealthScore = GameState.Clamp(100.0 * (math.log(1.0 + salaryRatio * 4.0, 10) / math.log(201.0, 10)), 0.0, 100.0)

    local avgMood = (state.stats.mood_weight_total > 0.0)
        and (state.stats.mood_weighted_sum / state.stats.mood_weight_total)
        or state.resources.mood
    local happinessScore = GameState.Clamp(avgMood + wishesDone * 5.0, 0.0, 100.0)

    local avgHealth = (state.stats.health_samples > 0)
        and (state.stats.health_sum / state.stats.health_samples)
        or state.resources.health
    local healthScore = GameState.Clamp(state.resources.health * 0.6 + avgHealth * 0.4 - state.stats.overdraft_days * 1.5, 0.0, 100.0)

    local parentsRel = state.family_state.parents_rel
    local suRel = (state.family_state.npcs.su_nian and state.family_state.npcs.su_nian.relation) or 50.0
    local familyScore = GameState.Clamp(parentsRel * 0.5 + suRel * 0.5, 0.0, 100.0)

    local milestoneCount = 0
    for _ in pairs(state.stats.milestones) do
        milestoneCount = milestoneCount + 1
    end
    local scaleRatio = state.route.max_scale_ratio
    if state.buildings.stall_level >= 2 then scaleRatio = math.max(scaleRatio, 0.55) end
    if state.buildings.office_prototype_done then scaleRatio = math.max(scaleRatio, 0.72) end
    if state.startup.pivoted_to_opc then scaleRatio = math.max(scaleRatio, 0.90) end
    local achievementScore = GameState.Clamp(scaleRatio * 68.0 + milestoneCount * 4.0 + state.resources.reputation * 0.25, 0.0, 100.0)

    local regretPoints = GameState.Clamp(state.stats.regret_points + wishesUndone * 6.0 + (regretFulfilled and 0.0 or 12.0), 0.0, 100.0)
    local regretFreeScore = GameState.Clamp(100.0 - regretPoints, 0.0, 100.0)

    local scores = {
        wealth = math.floor(wealthScore + 0.5),
        happiness = math.floor(happinessScore + 0.5),
        health = math.floor(healthScore + 0.5),
        family = math.floor(familyScore + 0.5),
        achievement = math.floor(achievementScore + 0.5),
        regret = math.floor(regretPoints + 0.5),
        regret_free = math.floor(regretFreeScore + 0.5),
    }

    -- 2. 按人生观权重算总分与 S-D 评级
    local lv = GameState.GetLifeViewWeights(state.profile.life_view)
    local weighted = scores.wealth * lv.wealth
        + scores.happiness * lv.happiness
        + scores.health * lv.health
        + scores.family * lv.family
        + scores.achievement * lv.achievement
    local rawTotal = weighted - scores.regret * 0.25 + wishesDone * 4.0 + (regretFulfilled and 10.0 or 0.0)
    local totalScore = math.floor(GameState.Clamp(rawTotal, 0.0, 100.0) + 0.5)

    local grade = "D"
    if totalScore >= 85 then
        grade = "S"
    elseif totalScore >= 70 then
        grade = "A"
    elseif totalScore >= 55 then
        grade = "B"
    elseif totalScore >= 40 then
        grade = "C"
    end

    -- 3. 8 种结局严格优先级判定
    local endingId = "ordinary"
    local isOverwork = (opts.force_overwork == true)
        or (state.stats.hospital_count >= 2)
        or (GameState.SafeNum(state.resources and state.resources.health, 80.0) <= 15.0)
    local isComeback = hasRealComeback(state) and (scores.wealth >= 60)
    local isLonelyPeak = (scores.wealth >= 80 or scores.achievement >= 80) and (scores.happiness <= 30 or scores.family <= 30)
    local isFame = (scores.achievement >= 85) and (state.resources.reputation >= 70.0)
    local isWealthy = (scores.wealth >= 90)
    local isHometown = ((state.profile.city == "county") or state.stats.returned_hometown or (parentsRel >= 85.0)) and (scores.family >= 70)
    local isSimpleJoy = (scores.happiness >= 75) and (scores.family >= 70) and (scores.wealth >= 40)

    if isOverwork then
        endingId = "overwork"
    elseif isComeback then
        endingId = "comeback"
    elseif isLonelyPeak then
        endingId = "lonely_peak"
    elseif isFame then
        endingId = "fame"
    elseif isWealthy then
        endingId = "wealthy"
    elseif isHometown then
        endingId = "hometown"
    elseif isSimpleJoy then
        endingId = "simple_joy"
    else
        endingId = "ordinary"
    end

    local npcsData = GameState.GetNpcsData()
    local endingDef = (npcsData and type(npcsData.endings_by_id) == "table") and npcsData.endings_by_id[endingId] or nil
    local ordinaryVar = (endingId == "ordinary") and resolveOrdinaryVariant(state, scores, endingDef) or nil

    local endingTypeName = (endingDef and endingDef.type_name) or "平凡人生"
    local endingTitle = (ordinaryVar and ("普通人 · " .. ordinaryVar.subtitle))
        or (endingDef and endingDef.title)
        or "普通人"
    local endingSummary = (ordinaryVar and ordinaryVar.summary ~= "" and ordinaryVar.summary)
        or (endingDef and endingDef.summary)
        or "风雨起落间，你亲手走出了属于自己的街区与人生。"
    local epilogueLine = (ordinaryVar and ordinaryVar.epilogue_line ~= "" and ordinaryVar.epilogue_line)
        or (endingDef and endingDef.epilogue_line)
        or "走出夜市回望灯火，这一世每一步都算数。"

    -- 4. 叠加印章标签（完整激活 fulfilled / butterfly / same_path 三枚印章）
    local stampsDef = (npcsData and type(npcsData.overlay_stamps) == "table") and npcsData.overlay_stamps or {}
    local overlayStamps = {}
    if regretFulfilled then
        table.insert(overlayStamps, stampsDef.fulfilled or { id = "fulfilled", stamp = "已弥补", title = "平行合影", color = "#EF4444", text = "这一次，你走了当年没敢走的那条路。" })
    end
    local firedCallbacks = MemoryService.GetFiredCallbacks(state)
    local hasDeepBond = (#firedCallbacks > 0)
    if not hasDeepBond then
        for _, npc in pairs(state.family_state.npcs) do
            if npc.relation >= 75.0 then
                hasDeepBond = true
                break
            end
        end
    end
    if hasDeepBond then
        table.insert(overlayStamps, stampsDef.butterfly or { id = "butterfly", stamp = "蝴蝶", title = "改写他人命运", color = "#FFD93D", text = "你伸出过一次手，老友的轨迹也从此改变。" })
    end
    local tookSameSafePath = (not regretFulfilled) and (endingId == "ordinary" or endingId == "simple_joy" or endingId == "hometown")
    if tookSameSafePath then
        table.insert(overlayStamps, stampsDef.same_path or { id = "same_path", stamp = "原来如此", title = "和解之章", color = "#3B82F6", text = "重来一次你依然做了相似的选择。原来当年的你，在那一刻已经尽力了。" })
    end

    local earnedTitles = EndingEvaluator.EvaluateTitles(state, scores, netWorth)
    local primaryTitle = (#earnedTitles > 0) and earnedTitles[1].name or "烟火普通人"
    local routeLabel = (state.buildings.stall_level >= 1 and state.buildings.office_rented)
        and "夜市摆摊 x 创业双核"
        or (state.buildings.office_rented and "孵化楼创业" or "烟火夜市摆摊")

    local tpl = (npcsData and type(npcsData.receipt_template) == "table") and npcsData.receipt_template or {}
    local realLabel = (state.profile.real_you and state.profile.real_you.label) or "进私企按部就班打工"
    local thisLifeLabel = string.format("%s · %s（%s）", routeLabel, endingTitle, GameState.FormatMoney(netWorth))
    local contrastVerdict = regretFulfilled
        and "这一次你跳出了旧剧本的惯性，亲手证明当年那个不敢伸手的自己，其实配得上更宽广的人生。"
        or "即便走了另一条路，你也终于读懂了当年为什么会犹豫——和过去的自己和解，同样是一种赢法。"

    local npcFates = NarrativeTheaterService.EvaluateNpcFates(state, 6)
    local whatIfForks = buildWhatIfForks(state, startYear)
    local endingNarrative = buildEndingNarrative(state, endingId, endingDef, ordinaryVar, startYear, endYear, netWorth, routeLabel)
    local letterToPast = composeLetterToPast(state, startYear, endYear, endingId, regretFulfilled, npcFates, realLabel)

    local baseShards = math.max(5, math.floor(totalScore / 10) + (regretFulfilled and 5 or 0))
    local regretTitle = (state.profile.regret and state.profile.regret.title) or ""
    local regretNote = regretFulfilled
        and (state.profile.regret and state.profile.regret.fulfilled_text or "这一次，你弥补了当年的遗憾。")
        or (state.profile.regret and state.profile.regret.unfulfilled_text or "这一世走了另一条路，同样算数。")

    local result = {
        ending_id = endingId,
        ending_type = endingTypeName,
        ending_title = endingTitle,
        badge_color = (endingDef and endingDef.badge_color) or "#3B82F6",
        mood_tag = (endingDef and endingDef.mood_tag) or "回望",
        summary = endingSummary,
        epilogue = epilogueLine,
        grade = grade,
        total_score = totalScore,
        life_view = lv.id,
        life_view_name = lv.name,
        start_year = startYear,
        end_year = endYear,
        year = endYear,
        net_worth = math.floor(netWorth + 0.5),
        net_worth_text = GameState.FormatMoney(netWorth),
        owned_houses = math.floor(GameState.SafeNum(state.life_ext and state.life_ext.owned_houses, (state.finance and state.finance.has_house) and 1 or 0)),
        house_net_worth = (state.finance and state.finance.has_house)
            and math.floor(math.max(0.0, GameState.SafeNum(state.finance.house_value, 0.0) - GameState.SafeNum(state.finance.house_loan, 0.0)) + 0.5)
            or 0,
        route_label = routeLabel,
        scores = scores,
        radar_labels = tpl.radar_labels or { "财富", "幸福", "健康", "家庭", "成就", "无憾" },
        regret_title = regretTitle,
        regret_fulfilled = regretFulfilled,
        regret_points = math.floor(GameState.SafeNum(state.stats.regret_points, 0.0) + 0.5),
        regret_review = regretFulfilled
            and string.format("当年遗憾「%s」已圆满弥补（累计遗憾值 %d）。", regretTitle, math.floor(GameState.SafeNum(state.stats.regret_points, 0.0) + 0.5))
            or string.format("当年遗憾「%s」暂未完全圆梦（累计遗憾值 %d）。", regretTitle, math.floor(GameState.SafeNum(state.stats.regret_points, 0.0) + 0.5)),
        regret_note = regretNote,
        real_you_label = realLabel,
        this_life_summary = string.format(
            "%d→%d 年，你走出了【%s】，净资产 %s，评级 %s（%d分），称号「%s」。",
            startYear,
            endYear,
            routeLabel,
            GameState.FormatMoney(netWorth),
            grade,
            totalScore,
            primaryTitle
        ),
        overlay_stamps = overlayStamps,
        titles = earnedTitles,
        primary_title = primaryTitle,
        closing_main = tpl.unified_closing_main or "人生没有标准答案，走过的路都算数。",
        closing_sub = tpl.unified_closing_sub or "现在是 2026 年。真实的你，还有很多个「那一年」。",
        key_timeline = {},
        base_memory_shards = baseShards,
        memory_shards_gained = baseShards,

        -- ==================== 新增 #5 EndingMemoirPayload 增量扩展字段 ====================
        ending_narrative = endingNarrative,
        ordinary_variant = ordinaryVar,
        real_world_contrast = {
            real_label = "现实里的你：" .. realLabel,
            this_life_label = "这一世的你：" .. thisLifeLabel,
            verdict = contrastVerdict,
        },
        regret_epilogue = {
            id = (state.profile.regret and state.profile.regret.id) or "REGRET_01",
            title = regretTitle,
            resolved = regretFulfilled,
            reflection = regretNote,
        },
        npc_fates = npcFates,
        what_if_forks = whatIfForks,
        letter_to_past = letterToPast,
        memory_echoes = firedCallbacks,
        -- ==================== Sprint 2A 毒舌热敏超市小票数据引擎 ====================
        thermal_receipt = EndingEvaluator.BuildThermalReceipt(state, {
            startYear = startYear,
            endYear = endYear,
            netWorth = netWorth,
            primaryTitle = primaryTitle,
            grade = grade,
            endingId = endingId,
        }),
    }

    local tl = state.stats.timeline
    local step = math.max(1, math.floor(#tl / 6))
    for i = 1, #tl, step do
        table.insert(result.key_timeline, tl[i])
        if #result.key_timeline >= 6 then
            break
        end
    end

    if opts.mark_finished == true then
        state.finished = true
        state.ending_result = result
    end

    if not (opts.skip_save_meta or opts.skipMeta) then
        -- P1-08：按 state.meta_recorded 严格幂等保护，防止同局多次打开 2035 终局反复刷取记忆碎片与 total_runs
        if state.meta_recorded ~= true then
            local meta, gained = SaveManager.RecordRunSummary(result)
            state.meta_recorded = true
            state.meta_shards_recorded = gained
            result.memory_shards_gained = gained
            result.total_memory_shards = meta.memory_shards
            result.history_count = #meta.history
            SaveManager.SyncSummaryToCloud(result, meta)
            local okAch, newlyUnlocked = pcall(function()
                local AchievementBridge = require("core.AchievementBridge")
                return AchievementBridge.CheckEndingAchievements(state, result, opts)
            end)
            if okAch and type(newlyUnlocked) == "table" then
                result.newly_unlocked_achievements = newlyUnlocked
            end
        else
            local meta = SaveManager.LoadMeta()
            result.memory_shards_gained = math.floor(GameState.SafeNum(state.meta_shards_recorded, baseShards))
            result.total_memory_shards = meta.memory_shards
            result.history_count = #meta.history
        end
    end

    return result
end

-- 兼容旧别名
EndingEvaluator.EvaluateEnding = EndingEvaluator.Evaluate

return EndingEvaluator
