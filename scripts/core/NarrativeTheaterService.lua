-- ============================================================================
-- scripts/core/NarrativeTheaterService.lua
-- 《如果当年》统一叙事剧场与时代切片服务
-- 职责：
--   - 构建所有符合 #5 SceneTheaterSpec 协议的多拍剧场：
--     序幕（2026 旧手机倒带）、时代岔路口、NPC 个人多幕线、2027 前哨插曲、2035 廿载重逢
--   - 提供「时代口袋」多维信息流（朋友圈 / 私人短信 / 时代热搜）与回复持久化
--   - 提供 10 位 NPC 杂志档案视图（NpcDossierView：好感/信任双轨、秘密解锁、待演剧场、命运征兆）
--   - 提供分年代与蝴蝶效应街头环境闲聊池 & HUD 时代快讯跑马灯
--   - 零回归兼容 Bot 自动化模式（_G.V ~= nil / __BOT_ACTIVE / fastStoryMode）
-- 纯 Lua 5.4，零 3D/UI 引擎依赖，零原生 Emoji，货币统一半角 ¥/元。
-- ============================================================================

local GameState = require("core.GameState")
local MemoryService = require("core.MemoryService")
local StoryData = require("data.story_theater_scenes")
local InteractiveData = require("data.interactive_narratives")

---@class NarrativeTheaterService
local NarrativeTheaterService = {}

---@param src any
---@return any
local function deepCopy(src)
    if type(src) ~= "table" then
        return src
    end
    local out = {}
    for k, v in pairs(src) do
        out[k] = deepCopy(v)
    end
    return out
end

---@param str string
---@param maxChars integer
---@return string
local function clampUtf8Text(str, maxChars)
    if type(str) ~= "string" then
        return ""
    end
    local ok, total = pcall(function() return utf8.len(str) end)
    if not ok or type(total) ~= "number" or total <= maxChars then
        return str
    end
    local okOff, bytePos = pcall(function() return utf8.offset(str, maxChars + 1) end)
    if okOff and type(bytePos) == "number" and bytePos > 1 then
        return string.sub(str, 1, bytePos - 1)
    end
    return str
end

--- 安全按 ID 从 StoryData 的多处扩展目录检索 Sprint 2 剧场定义（兼容 story-writer 任意分组命名）
---@param sceneId string
---@return table|nil
local function findStorySceneById(sceneId)
    if type(StoryData) ~= "table" or type(sceneId) ~= "string" or sceneId == "" then
        return nil
    end
    if type(StoryData[sceneId]) == "table" then
        return StoryData[sceneId]
    end
    local buckets = {
        "sprint2_scenes",
        "special_scenes",
        "black_swans",
        "deed_scenes",
        "event_theaters",
        "era_choice_theaters",
    }
    for i = 1, #buckets do
        local sub = StoryData[buckets[i]]
        if type(sub) == "table" and type(sub[sceneId]) == "table" then
            return sub[sceneId]
        end
    end
    return nil
end

local VOICE_SPEAKER_TAGS = {
    youth = "22岁少年气",
    calc = "现实算盘精",
    ghost = "2026记忆幽灵",
    ghost_dead = "2026残响 · 信号中断",
}

local DEFAULT_AI_REPLY_TEMPLATES = {
    "收到你的情绪，建议多喝热水、保持积极心态，明天会更好。",
    "已了解你的近况，请保持规律作息，祝一切顺利。",
    "感谢分享，我这边正在推进项目，有空一定联系，照顾好自己。",
    "你的想法很有价值，先放宽心，晚点我再仔细看。",
}

--- Sprint 2A：3 声部脑内被动检定（基于 7 维技能选出最多 1 枚 <=18 字微吐槽；state.year >= 2027 时 2026 记忆幽灵强制降频为信号中断静默态）
---@param state table|nil
---@param beat table|nil
---@param opts? { eraYear?: integer }
---@return { voiceKind: string, speakerTag: string, text: string, signalLost: boolean }|nil
function NarrativeTheaterService.EvaluateInnerVoice(state, beat, opts)
    if type(beat) ~= "table" then
        return nil
    end
    local voiceTags = type(beat.voiceTags) == "table" and beat.voiceTags or nil
    local rawThought = (type(beat.innerThought) == "string" and beat.innerThought ~= "") and beat.innerThought or nil
    local explicitKind = (type(beat.voiceKind) == "string" and beat.voiceKind ~= "") and beat.voiceKind or nil

    if voiceTags == nil and rawThought == nil and explicitKind == nil then
        return nil
    end

    local stateYear = math.floor(GameState.SafeNum(type(state) == "table" and state.year, 2015))
    local beatYear = math.floor(GameState.SafeNum(
        (type(opts) == "table" and opts.eraYear) or beat.eraYear,
        stateYear
    ))
    local effectiveYear = math.max(stateYear, beatYear)

    local sk = (type(state) == "table" and type(state.skills) == "table") and state.skills or {}
    local res = (type(state) == "table" and type(state.resources) == "table") and state.resources or {}
    local courage = GameState.SafeNum(sk.courage, 18.0)
    local creativity = GameState.SafeNum(sk.creativity, 16.0)
    local business = GameState.SafeNum(sk.business, 16.0)
    local tech = GameState.SafeNum(sk.tech, 18.0)
    local eloquence = GameState.SafeNum(sk.eloquence, 16.0)
    local knowledge = GameState.SafeNum(sk.knowledge, 22.0)
    local staminaSk = GameState.SafeNum(sk.stamina, 26.0)
    local reputation = GameState.SafeNum(res.reputation, 12.0)

    local scores = {
        youth = courage * 0.55 + creativity * 0.45,
        calc = business * 0.42 + tech * 0.33 + eloquence * 0.25,
        ghost = knowledge * 0.50 + staminaSk * 0.20 + reputation * 0.30,
    }

    local chosenKind = explicitKind
    if chosenKind == nil then
        local candidates = {}
        if voiceTags ~= nil then
            if type(voiceTags.youth) == "string" and voiceTags.youth ~= "" then table.insert(candidates, "youth") end
            if type(voiceTags.calc) == "string" and voiceTags.calc ~= "" then table.insert(candidates, "calc") end
            if type(voiceTags.ghost) == "string" and voiceTags.ghost ~= "" then table.insert(candidates, "ghost") end
            if type(voiceTags.ghost_dead) == "string" and voiceTags.ghost_dead ~= "" and effectiveYear >= 2027 then
                chosenKind = "ghost_dead"
            end
        end
        if chosenKind == nil then
            if #candidates == 0 then
                candidates = { "ghost", "calc", "youth" }
            end
            local bestK = candidates[1]
            local bestS = -1.0
            for i = 1, #candidates do
                local k = candidates[i]
                local sc = scores[k] or 0.0
                if sc > bestS then
                    bestS = sc
                    bestK = k
                end
            end
            chosenKind = bestK
        end
    end

    -- 2027+ 硬规则：进入 2027 未知海域后，2026 记忆幽灵必然失声为信号中断静默态
    if effectiveYear >= 2027 and (chosenKind == "ghost" or chosenKind == "ghost_dead") then
        local deadText = "[信号中断 · 2027 未知海域]"
        if voiceTags ~= nil and type(voiceTags.ghost_dead) == "string" and voiceTags.ghost_dead ~= "" then
            deadText = clampUtf8Text(voiceTags.ghost_dead, 22)
        end
        return {
            voiceKind = "ghost_dead",
            speakerTag = VOICE_SPEAKER_TAGS.ghost_dead,
            text = deadText,
            signalLost = true,
        }
    end

    if chosenKind ~= "youth" and chosenKind ~= "calc" and chosenKind ~= "ghost" then
        chosenKind = "youth"
    end

    local chosenText = (voiceTags ~= nil and type(voiceTags[chosenKind]) == "string" and voiceTags[chosenKind] ~= "")
        and voiceTags[chosenKind]
        or rawThought
        or ((chosenKind == "youth") and "管他呢，先干了再说！"
            or ((chosenKind == "calc") and "先算现金流，再谈情怀。" or "这幕我好像在哪里见过。"))

    return {
        voiceKind = chosenKind,
        speakerTag = VOICE_SPEAKER_TAGS[chosenKind] or VOICE_SPEAKER_TAGS.youth,
        text = clampUtf8Text(chosenText, 18),
        signalLost = false,
    }
end

--- 自动为整场剧场节拍注入 3 声部脑内被动检定结果（供 NarrativeTheaterModal 直接按 voiceKind 着色）
---@param state table|nil
---@param spec table|nil
---@return table|nil
local function enrichTheaterVoices(state, spec)
    if type(spec) ~= "table" or type(spec.beats) ~= "table" then
        return spec
    end
    local eraYear = math.floor(GameState.SafeNum(spec.eraYear, type(state) == "table" and state.year or 2015))
    for i = 1, #spec.beats do
        local b = spec.beats[i]
        if type(b) == "table" then
            local iv = NarrativeTheaterService.EvaluateInnerVoice(state, b, { eraYear = eraYear })
            if iv ~= nil then
                b.voiceKind = iv.voiceKind
                b.voiceSpeakerTag = iv.speakerTag
                b.voiceSignalLost = iv.signalLost
                if type(b.voiceTags) == "table" or iv.signalLost then
                    b.innerThought = iv.text
                end
            end
        end
    end
    return spec
end

--- 判断是否处于自动化测试/快速叙事模式（供 UI 跳过序幕与多拍直达抉择层）
---@param state? table
---@return boolean
function NarrativeTheaterService.IsFastStoryMode(state)
    if _G.V ~= nil or _G.__BOT_ACTIVE == true or _G.__BOT_RUNNING == true then
        return true
    end
    if type(state) == "table" and state.fastStoryMode == true then
        return true
    end
    return false
end

--- 按年份推导年代明信片资源键（锁定 #9 资产名）
---@param year integer|nil
---@return string
function NarrativeTheaterService.GetEraCardKey(year)
    local y = math.floor(GameState.SafeNum(year, 2015))
    if y <= 2011 then
        return "era_card_2008"
    elseif y <= 2017 then
        return "era_card_2015"
    elseif y <= 2019 then
        return "era_card_2018"
    elseif y <= 2022 then
        return "era_card_2020"
    elseif y <= 2029 then
        return "era_card_2023"
    end
    return "era_card_2035"
end

--- 按年份推导时代手机皮肤键
---@param year integer|nil
---@return string
function NarrativeTheaterService.GetEraSkin(year)
    local y = math.floor(GameState.SafeNum(year, 2015))
    if y <= 2011 then
        return "qq_bbs_2008"
    elseif y <= 2017 then
        return "wechat_2015"
    elseif y <= 2019 then
        return "douyin_2018"
    elseif y <= 2022 then
        return "groupbuy_2020"
    end
    return "ai_circle_2024"
end

--- 构建开场 2026 旧手机倒带 4 拍电影感序幕（支持 2008/2015/2020/2024 轨与遗憾专属草稿）
---@param state table|nil
---@return table SceneTheaterSpec
function NarrativeTheaterService.BuildPrologueScene(state)
    local track = GameState.ResolveStoryTrack(state)
    local tpl = StoryData.prologues[track] or StoryData.prologues.era_mobile_boom
    local spec = deepCopy(tpl)

    local regretId = (type(state) == "table" and state.profile and state.profile.regret and state.profile.regret.id) or "REGRET_01"
    local draftLine = StoryData.regret_drafts[regretId] or StoryData.regret_drafts.default
    if type(spec.beats) == "table" and type(spec.beats[2]) == "table" and type(spec.beats[2].text) == "string" then
        if string.find(spec.beats[2].text, "%%s") then
            spec.beats[2].text = string.format(spec.beats[2].text, draftLine)
        end
    end

    local startYear = math.floor(GameState.SafeNum(type(state) == "table" and state.start_year, spec.eraYear or 2015))
    spec.eraYear = startYear
    spec.eraCardKey = NarrativeTheaterService.GetEraCardKey(startYear)
    spec.callbackBadges = {}
    spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
    return enrichTheaterVoices(state, spec) or spec
end

--- 构建七大时代岔路口的多拍互动剧场（保留 100% 原 EraChoice 选项 ID 与数值逻辑）
---@param state table|nil
---@param eraKey string
---@param rawChoiceCfg? table
---@return table|nil SceneTheaterSpec
function NarrativeTheaterService.BuildEraChoiceScene(state, eraKey, rawChoiceCfg)
    local cfg = rawChoiceCfg
    if type(cfg) ~= "table" then
        local ok, EraChoiceService = pcall(require, "core.EraChoiceService")
        if ok and type(EraChoiceService) == "table" and type(EraChoiceService.GetChoiceConfig) == "function" then
            cfg = EraChoiceService.GetChoiceConfig(eraKey, state)
        end
    end
    if type(cfg) ~= "table" then
        return nil
    end

    local theaterDef = StoryData.era_choice_theaters[eraKey]
    local eraYear = math.floor(GameState.SafeNum(cfg.era_year, (theaterDef and theaterDef.eraYear) or 2018))
    local beats = {}
    local callbackBadges = {}

    if type(theaterDef) == "table" then
        if type(theaterDef.beats) == "table" then
            for i = 1, #theaterDef.beats do
                table.insert(beats, deepCopy(theaterDef.beats[i]))
            end
        end
        if type(theaterDef.callbackCandidates) == "table" then
            -- P1-06：构造预览阶段仅只读匹配徽章（markFired=false），真正结算时再落盘防中途强退写脏回响次数
            callbackBadges = MemoryService.CollectCallbacks(state, theaterDef.callbackCandidates, {
                markFired = false,
                contextTag = eraKey,
            })
        end
        if type(theaterDef.conditionalBeats) == "table" then
            for i = 1, #theaterDef.conditionalBeats do
                local cb = theaterDef.conditionalBeats[i]
                if type(cb) == "table" and type(cb.requireFlag) == "string" and MemoryService.Has(state, cb.requireFlag) and type(cb.beat) == "table" then
                    table.insert(beats, deepCopy(cb.beat))
                end
            end
        end
    else
        table.insert(beats, {
            speakerId = "narrator",
            speakerName = "时代旁白",
            isNarration = true,
            text = cfg.prompt or cfg.title or "时代的十字路口就在眼前。",
        })
    end

    local optMetaMap = (type(theaterDef) == "table" and type(theaterDef.optionMeta) == "table") and theaterDef.optionMeta or {}
    local choices = {}
    local srcOpts = type(cfg.options) == "table" and cfg.options or {}
    for i = 1, #srcOpts do
        local src = srcOpts[i]
        local item = deepCopy(src)
        local meta = optMetaMap[src.id]
        if type(meta) == "table" then
            item.riskTag = item.riskTag or meta.riskTag
            item.consequencePreview = item.consequencePreview or meta.consequencePreview
            item.memoryTag = item.memoryTag or meta.memoryTag
            item.trustDelta = item.trustDelta or deepCopy(meta.trustDelta)
            item.afterBeats = item.afterBeats or deepCopy(meta.afterBeats)
        end
        item.consequencePreview = item.consequencePreview or item.permanent_effect_desc or item.subtitle or ""
        item.riskTag = item.riskTag or item.branch_tag or "时代抉择"
        table.insert(choices, item)
    end

    local specOut = {
        id = (theaterDef and theaterDef.id) or ("SCENE_" .. tostring(eraKey)),
        era_key = eraKey,
        kind = "era_choice",
        eraYear = eraYear,
        eraCardKey = (theaterDef and theaterDef.eraCardKey) or NarrativeTheaterService.GetEraCardKey(eraYear),
        chapterTag = (theaterDef and theaterDef.chapterTag) or (cfg.tag or string.format("%d 时代岔路", eraYear)),
        title = cfg.title or "时代十字路口",
        location = (theaterDef and theaterDef.location) or "南门毕业街区",
        timeTag = (theaterDef and theaterDef.timeTag) or string.format("%d 年 · 关键节点", eraYear),
        atmosphere = (theaterDef and theaterDef.atmosphere) or "warm_dusk",
        callbackBadges = callbackBadges,
        beats = beats,
        choicePrompt = cfg.prompt or cfg.title or "请做出你的选择：",
        choices = choices,
        options = choices, -- 兼容旧 EraChoice 字段名
        chosen_option_id = cfg.chosen_option_id,
        fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
    }
    return enrichTheaterVoices(state, specOut)
end

--- 查询某位 NPC 当前满足条件且尚未演出的下一幕个人剧场 ID
---@param state table|nil
---@param npcId string
---@return string|nil sceneId, table|nil arcDef
function NarrativeTheaterService.GetPendingNpcArcSceneId(state, npcId)
    if type(state) ~= "table" or type(npcId) ~= "string" then
        return nil, nil
    end
    local arcs = StoryData.npc_arcs[npcId]
    if type(arcs) ~= "table" or #arcs == 0 then
        return nil, nil
    end
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local npcObj = state.family_state and state.family_state.npcs and state.family_state.npcs[npcId]
    local rel = GameState.SafeNum(npcObj and npcObj.relation, 0.0)

    for i = 1, #arcs do
        local arc = arcs[i]
        if type(arc) == "table" and not MemoryService.HasPlayedScene(state, arc.id) then
            local reqY = math.floor(GameState.SafeNum(arc.minYear, 2008))
            local reqRel = GameState.SafeNum(arc.minRelation, 0.0)
            if curYear >= reqY and rel >= reqRel then
                return arc.id, arc
            end
        end
    end
    return nil, nil
end

--- 构建指定 NPC 的个人多幕剧场（可传 act 序号、精确 sceneId，或省略自动取下一幕待演剧场）
---@param state table|nil
---@param npcId string
---@param actOrSceneId? integer|string
---@return table|nil SceneTheaterSpec
function NarrativeTheaterService.BuildNpcArcScene(state, npcId, actOrSceneId)
    local arcs = StoryData.npc_arcs[npcId]
    if type(arcs) ~= "table" or #arcs == 0 then
        return nil
    end

    local target = nil
    if type(actOrSceneId) == "string" and actOrSceneId ~= "" then
        for i = 1, #arcs do
            if arcs[i].id == actOrSceneId then
                target = arcs[i]
                break
            end
        end
    elseif type(actOrSceneId) == "number" then
        local wantAct = math.floor(actOrSceneId)
        for i = 1, #arcs do
            if arcs[i].act == wantAct then
                target = arcs[i]
                break
            end
        end
        target = target or arcs[wantAct]
    else
        local _, pending = NarrativeTheaterService.GetPendingNpcArcSceneId(state, npcId)
        target = pending or arcs[1]
    end
    if type(target) ~= "table" then
        return nil
    end

    local spec = deepCopy(target)
    spec.kind = "npc_arc"
    spec.callbackCandidates = deepCopy(target.callbackCandidates)
    spec.callbackBadges = MemoryService.CollectCallbacks(state, target.callbackCandidates, {
        markFired = false,
        contextTag = target.id,
    })
    spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
    return enrichTheaterVoices(state, spec)
end

--- 构建 2027 近未来前哨独立插曲剧场
---@param state table|nil
---@return table SceneTheaterSpec
function NarrativeTheaterService.BuildOutpost2027Scene(state)
    local tpl = StoryData.outpost_2027
    local spec = deepCopy(tpl)
    spec.callbackCandidates = deepCopy(tpl.callbackCandidates)
    spec.callbackBadges = MemoryService.CollectCallbacks(state, tpl.callbackCandidates, {
        markFired = false,
        contextTag = tpl.id,
    })
    spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
    return enrichTheaterVoices(state, spec) or spec
end

--- 构建 2035 毕业二十周年「廿载重逢」3 拍动态尾声剧场
---@param state table|nil
---@return table SceneTheaterSpec
function NarrativeTheaterService.BuildEpilogue2035Scene(state)
    local startYear = math.floor(GameState.SafeNum(type(state) == "table" and state.start_year, 2015))
    local span = math.max(1, 2035 - startYear)
    local npcsMap = (type(state) == "table" and state.family_state and state.family_state.npcs) or {}

    -- 按好感 + 信任综合分筛选本局最深羁绊的前 3 位故人登台
    ---@type { id: string, name: string, role: string, relation: number, trust: number, score: number }[]
    local ranked = {}
    for npcId, npc in pairs(npcsMap) do
        if type(npc) == "table" and StoryData.epilogue_2035_npc_lines[npcId] ~= nil then
            local rel = GameState.SafeNum(npc.relation, 30.0)
            local trust = GameState.GetNpcTrust(state, npcId)
            table.insert(ranked, {
                id = npcId,
                name = npc.name or npcId,
                role = npc.role or "街区故人",
                relation = rel,
                trust = trust,
                score = rel * 0.65 + trust * 0.35,
            })
        end
    end
    table.sort(ranked, function(a, b)
        if a.score ~= b.score then
            return a.score > b.score
        end
        return a.id < b.id
    end)

    local epilogueCandidates = {
        "MEM_2015_LINMO_EGG",
        "MEM_2015_SUNIAN_ARCH",
        "MEM_2018_CRAFT_KEEP",
        "MEM_2020_FAIR_SUPPLY",
        "MEM_2020_KEEP_XIAOMAN",
        "MEM_2020_SUNIAN_CALL",
        "MEM_2023_LU_PARTNER",
        "MEM_2023_AI_HUMAN",
        "MEM_2027_KEEP_FIRE",
        "MEM_2030_MENTOR_FUND",
    }
    local callbackBadges = MemoryService.CollectCallbacks(state, epilogueCandidates, {
        markFired = false,
        contextTag = "SCENE_EPILOGUE_2035",
    })

    local beats = {
        {
            speakerId = "narrator",
            speakerName = "旁白",
            isNarration = true,
            text = string.format(
                "2035 年 6 月 28 日清晨，香槟金色的破晓霞光漫过南门红砖拱门。距离 %d 年那个攥紧旧车票的夏夜，已经过去了整整 %d 年。广场纪念碑亮起温润金环，当年一起熬过风浪的老面孔，正陆续穿过晨光向你走来。",
                startYear,
                span
            ),
            innerThought = string.format("你下意识摸了摸裤袋。那部 %d 年的碎屏旧手机早已完成它的使命，而这一次，你终于不再害怕醒来。", startYear),
        },
    }

    local guestCount = math.min(3, #ranked)
    for i = 1, guestCount do
        local g = ranked[i]
        if type(g) == "table" then
            local lineDef = StoryData.epilogue_2035_npc_lines[g.id]
            if type(lineDef) == "table" then
                local prof = StoryData.npc_profiles[g.id]
                local textLine = (g.relation >= 68 and lineDef.high) or lineDef.mid
                table.insert(beats, {
                    speakerId = g.id,
                    speakerName = g.name,
                    role = NarrativeTheaterService.GetNpcDynamicRole(g.id, 2035),
                    portraitKey = (prof and prof.portraitKey) or ("npc_" .. tostring(g.id)),
                    mood = "warm",
                    side = (i % 2 == 1) and "left" or "right",
                    text = textLine,
                })
            end
        end
    end

    local echoNote = ""
    if #callbackBadges > 0 then
        echoNote = string.format("风里仿佛又浮现出当年的一幕幕——%s。原来每一步微小的选择，都在岁月深处发出了回响。", callbackBadges[1].label)
    else
        echoNote = "风吹过崭新的玻璃幕墙与古老的红砖拱门，这一世的冷暖荣辱，此刻全部落定成诗。"
    end
    table.insert(beats, {
        speakerId = "narrator",
        speakerName = "旁白",
        isNarration = true,
        text = echoNote .. "南门纪念碑的时光打印机发出轻响，属于你的平行人生纪念册，正在缓缓展开。",
    })

    return {
        id = "SCENE_EPILOGUE_2035",
        kind = "epilogue",
        eraYear = 2035,
        eraCardKey = "era_card_2035",
        chapterTag = "终幕 · 重逢于晨曦",
        title = string.format("%d → 2035 · 重逢于晨曦", startYear),
        location = "大学城南门纪念碑广场",
        timeTag = "2035.06.28 07:45 · 破晓香槟霞光",
        atmosphere = "future_dawn",
        callbackCandidates = epilogueCandidates,
        callbackBadges = callbackBadges,
        beats = beats,
        choicePrompt = string.format("%d 年风雨落幕，翻开你的平行人生时光纪念册：", span),
        choices = {
            {
                id = "epilogue_open_memoir",
                title = "展开《如果当年》时光纪念册",
                subtitle = "查看终局评定、群像命运录、当年如果复盘与致当年自己的一封信",
                consequencePreview = "进入 2035 四页时光纪念册结算",
                riskTag = "终章归档",
                effects = {},
                afterBeats = {},
            },
        },
        fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
    }
end

--- 通用剧场结算（用于序幕 / NPC 个人线 / 2027 插曲 / 2035 尾声；时代抉择走 EraChoiceService.ApplyChoice）
---@param state table|nil
---@param sceneSpec table|string
---@param pickedChoiceId? string
---@return { ok: boolean, msg: string, afterBeats: table[], memoryFlag: string|nil, unlockedSecret: string|nil }
function NarrativeTheaterService.CompleteScene(state, sceneSpec, pickedChoiceId)
    local out = { ok = false, msg = "", afterBeats = {}, memoryFlag = nil, unlockedSecret = nil }
    if type(state) ~= "table" then
        return out
    end
    GameState.EnsureNarrativeState(state)

    local spec = type(sceneSpec) == "table" and sceneSpec or nil
    local sceneId = (spec and spec.id) or (type(sceneSpec) == "string" and sceneSpec) or nil
    if type(sceneId) ~= "string" or sceneId == "" then
        return out
    end

    -- 若是时代抉择剧场，直接委托给 EraChoiceService.ApplyChoice 保证幂等与全部数值逻辑统一
    if spec and spec.kind == "era_choice" and type(spec.era_key) == "string" then
        local okReq, EraChoiceService = pcall(require, "core.EraChoiceService")
        if okReq and type(EraChoiceService) == "table" then
            local okApp, msgApp, picked = EraChoiceService.ApplyChoice(state, spec.era_key, pickedChoiceId or "")
            out.ok = okApp == true
            out.msg = msgApp or ""
            if type(spec.choices) == "table" then
                for i = 1, #spec.choices do
                    if spec.choices[i].id == (picked and picked.id or pickedChoiceId) then
                        out.afterBeats = spec.choices[i].afterBeats or {}
                        out.memoryFlag = spec.choices[i].memoryTag
                        break
                    end
                end
            end
            MemoryService.MarkScenePlayed(state, sceneId, picked and picked.id or pickedChoiceId)
            return out
        end
    end

    local alreadyPlayed = MemoryService.HasPlayedScene(state, sceneId)
    local pickedChoice = nil
    if spec and type(spec.choices) == "table" then
        for i = 1, #spec.choices do
            if spec.choices[i].id == pickedChoiceId then
                pickedChoice = spec.choices[i]
                break
            end
        end
        pickedChoice = pickedChoice or spec.choices[1]
    end

    if not alreadyPlayed and spec ~= nil then
        -- P1-06：剧场真正结算时才正式记入记忆回响次数
        if type(spec.callbackCandidates) == "table" and #spec.callbackCandidates > 0 then
            MemoryService.CollectCallbacks(state, spec.callbackCandidates, {
                markFired = true,
                contextTag = sceneId,
            })
        end
    end

    if (not alreadyPlayed) and type(pickedChoice) == "table" then
        if type(pickedChoice.effects) == "table" then
            GameState.ApplyEffects(state, pickedChoice.effects)
        end
        if type(pickedChoice.trustDelta) == "table" then
            for nid, d in pairs(pickedChoice.trustDelta) do
                GameState.AdjustNpcTrust(state, nid, d)
            end
        end
        if type(pickedChoice.memoryTag) == "string" and pickedChoice.memoryTag ~= "" then
            MemoryService.Record(state, pickedChoice.memoryTag, { year = state.year })
            out.memoryFlag = pickedChoice.memoryTag
        end
        if type(pickedChoice.unlockSecret) == "string" and pickedChoice.unlockSecret ~= "" then
            local npcId = spec and spec.npcId or ""
            MemoryService.UnlockSecret(state, npcId, pickedChoice.unlockSecret)
            out.unlockedSecret = pickedChoice.unlockSecret
        end
        if type(pickedChoice.scarId) == "string" and pickedChoice.scarId ~= "" then
            MemoryService.AddScar(state, pickedChoice.scarId, { year = state.year, source = sceneId })
        end
        if type(pickedChoice.deed) == "table" then
            local d = pickedChoice.deed
            MemoryService.RecordDeed(state, d.id or ("deed_" .. sceneId .. "_" .. tostring(pickedChoice.id)), {
                year = math.floor(GameState.SafeNum(d.year, state.year or 2015)),
                label = d.label or pickedChoice.title,
                priceText = d.priceText or d.price_text or "¥0",
                roastNote = d.roastNote or d.roast_note or "",
                scarId = d.scarId or pickedChoice.scarId,
                tag = d.tag,
            })
        end
        if sceneId == "SCENE_2030_AI_EXPOSED" and type(state.ai_reply) == "table" then
            state.ai_reply.exposed_2030 = true
            MemoryService.Record(state, "MEM_2030_AI_EXPOSED", { year = state.year })
            MemoryService.RecordDeed(state, "deed_2030_ai_exposed", {
                year = math.floor(GameState.SafeNum(state.year, 2030)),
                label = "2030 重逢桌上被当面背出 AI 模板安慰",
                priceText = "沉默 180 秒",
                roastNote = "省下的 20% 体力，最后全都成了饭桌上的冷场。",
                scarId = "SCAR_AI_COLD_REPLY",
                tag = "伤疤",
            })
        elseif sceneId == "SCENE_2021_JUDAS_BETRAYAL" and type(state.judas_state) == "table" then
            state.judas_state.triggered = true
            state.judas_state.resolved = true
            state.judas_state.choice_id = pickedChoice.id
            state.judas_state.trigger_year = math.floor(GameState.SafeNum(state.year, 2021))
            local isForgive = (pickedChoice.id == "judas_forgive")
                or (pickedChoice.id == "judas_forgive_pay")
                or (pickedChoice.memoryTag == "MEM_2021_JUDAS_FORGIVE")
            MemoryService.Record(state, isForgive and "MEM_2021_JUDAS_FORGIVE" or "MEM_2021_JUDAS_SUE", { year = state.year })
            MemoryService.RecordDeed(state, "deed_2021_judas", {
                year = math.floor(GameState.SafeNum(state.year, 2021)),
                label = isForgive and "2021 医院走廊撕掉起诉陈小满的律师函" or "2021 按竞业合同起诉救母泄密的陈小满",
                priceText = isForgive and "自吞损失 ¥18,000" or "追回违约金 ¥12,000",
                roastNote = isForgive and "账本破了个洞，但人没变成铁块。" or "赢了官司和条款，工位再也没人敢交心。",
                scarId = (not isForgive) and "SCAR_SQUEEZE_PARTNER" or nil,
                tag = isForgive and "心软" or "伤疤",
            })
        elseif spec and spec.kind == "black_swan" then
            local bsYear = tostring(math.floor(GameState.SafeNum(spec.blackSwanYear or spec.eraYear, state.year or 2015)))
            state.black_swan_done[bsYear] = {
                id = sceneId,
                choice_id = pickedChoice.id,
                year = math.floor(GameState.SafeNum(state.year, 2015)),
            }
            local bsScarId = pickedChoice.scarId
            local isCutBleed2020 = (pickedChoice.memoryTag == "MEM_2020_CUT_COST")
                or (pickedChoice.id == "bs_2020_cut_bleed")
                or (pickedChoice.id == "bs2020_cut_salary")
            if isCutBleed2020 then
                bsScarId = bsScarId or "SCAR_SQUEEZE_PARTNER"
                if type(state.judas_state) == "table" then
                    state.judas_state.risk_score = math.floor(GameState.SafeNum(state.judas_state.risk_score, 0)) + 60
                end
            elseif pickedChoice.memoryTag == "MEM_2020_KEEP_XIAOMAN" or pickedChoice.id == "bs_2020_hold_line" then
                if type(state.judas_state) == "table" then
                    state.judas_state.risk_score = math.max(0, math.floor(GameState.SafeNum(state.judas_state.risk_score, 0)) - 25)
                end
            end
            MemoryService.RecordDeed(state, "deed_bs_" .. bsYear, {
                year = math.floor(GameState.SafeNum(spec.eraYear, state.year or 2015)),
                label = string.format("%s：%s", tostring(spec.title or "时代黑天鹅"), tostring(pickedChoice.title or "")),
                priceText = pickedChoice.priceText or "大考硬扛",
                roastNote = pickedChoice.roastNote or "黑天鹅落地那晚，没人能置身事外。",
                scarId = bsScarId,
                tag = bsScarId and "伤疤" or "大考",
            })
        end
        local tlTitle = (spec and (spec.chapterTag or spec.title)) or sceneId
        if spec and spec.kind == "npc_arc" then
            GameState.AddTimeline(state, string.format("%s：%s", tlTitle, pickedChoice.title or ""), "bond")
        elseif spec and spec.id == "SCENE_2027_OUTPOST" then
            GameState.AddTimeline(state, string.format("2027 前哨抉择：%s", pickedChoice.title or ""), "era")
        elseif spec and (spec.kind == "black_swan" or sceneId == "SCENE_2021_JUDAS_BETRAYAL" or sceneId == "SCENE_2030_AI_EXPOSED") then
            GameState.AddTimeline(state, string.format("%s：%s", tlTitle, pickedChoice.title or ""), "era")
        end
    end

    MemoryService.MarkScenePlayed(state, sceneId, pickedChoice and pickedChoice.id or "done")
    state.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(state)
    out.ok = true
    out.msg = (pickedChoice and pickedChoice.title) or "剧情已归档"
    out.afterBeats = (pickedChoice and pickedChoice.afterBeats) or {}
    return out
end

--- 按年份解析 NPC 当前动态身份标签
---@param npcId string
---@param year integer|nil
---@return string
function NarrativeTheaterService.GetNpcDynamicRole(npcId, year)
    local y = math.floor(GameState.SafeNum(year, 2015))
    local prof = StoryData.npc_profiles[npcId]
    if type(prof) == "table" and type(prof.era_roles) == "table" then
        ---@type string|nil
        local matched = nil
        for i = 1, #prof.era_roles do
            local r = prof.era_roles[i]
            if y >= math.floor(GameState.SafeNum(r.min_year, 2008)) and type(r.role) == "string" then
                matched = r.role
            end
        end
        if matched ~= nil then
            return matched
        end
    end
    local npcsData = GameState.GetNpcsData()
    local def = npcsData and type(npcsData.npcs_by_id) == "table" and npcsData.npcs_by_id[npcId] or nil
    return (def and def.role) or "街区故人"
end

--- 构建 10 位 NPC 的杂志档案与羁绊视图（严格对齐 #5 NpcDossierView 协议）
---@param state table|nil
---@return table[] NpcDossierView[]
function NarrativeTheaterService.BuildNpcDossiers(state)
    local out = {}
    if type(state) ~= "table" then
        return out
    end
    GameState.EnsureNarrativeState(state)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local npcsData = GameState.GetNpcsData()
    local npcsDefList = (npcsData and type(npcsData.npcs) == "table") and npcsData.npcs or {}
    local npcsState = (state.family_state and type(state.family_state.npcs) == "table") and state.family_state.npcs or {}

    local function tierLabelFor(rel, trust)
        local score = rel * 0.6 + trust * 0.4
        if score >= 82 then return "生死相托" end
        if score >= 68 then return "知心挚友" end
        if score >= 52 then return "并肩熟人" end
        if score >= 36 then return "点头之交" end
        return "初识微澜"
    end

    for i = 1, #npcsDefList do
        local def = npcsDefList[i]
        local nid = def.id
        local stNpc = npcsState[nid] or {}
        local rel = math.floor(GameState.SafeNum(stNpc.relation, def.initial_relation or 30.0) + 0.5)
        local trust = math.floor(GameState.GetNpcTrust(state, nid) + 0.5)
        local prof = StoryData.npc_profiles[nid] or {}

        local stance = prof.stance_default or def.tagline or ""
        if rel >= 70 and trust >= 65 and type(prof.stance_high) == "string" then
            stance = prof.stance_high
        elseif (rel <= 35 or trust <= 42) and type(prof.stance_low) == "string" then
            stance = prof.stance_low
        end

        -- 同步并输出人物秘密列表
        local secretsOut = {}
        local secretDefs = StoryData.npc_secrets[nid] or {}
        for j = 1, #secretDefs do
            local sd = secretDefs[j]
            local unlocked = MemoryService.HasSecret(state, sd.id)
            if not unlocked then
                local okYear = (sd.min_year == nil) or (curYear >= sd.min_year)
                local okRel = (sd.min_relation == nil) or (rel >= sd.min_relation)
                local okTrust = (sd.min_trust == nil) or (trust >= sd.min_trust)
                local okFlag = (type(sd.require_flag) == "string") and MemoryService.Has(state, sd.require_flag)
                if okFlag or (okYear and okRel and okTrust and (sd.min_relation ~= nil or sd.min_trust ~= nil or sd.min_year ~= nil)) then
                    MemoryService.UnlockSecret(state, nid, sd.id)
                    unlocked = true
                end
            end
            table.insert(secretsOut, {
                id = sd.id,
                unlocked = unlocked,
                title = unlocked and sd.title or "未解锁的心事",
                text = unlocked and sd.text or (sd.unlock_hint or "加深羁绊或经历关键节点后解锁"),
                unlockHint = sd.unlock_hint or "",
            })
        end

        local pendingArcId, pendingArcDef = NarrativeTheaterService.GetPendingNpcArcSceneId(state, nid)

        -- 命运征兆预警
        local fateHint = "你们的故事仍在书写，每一次抉择都会改变 TA 的 2035。"
        if nid == "zhou_zijie" and trust < 55 then
            fateHint = "若继续为增长牺牲产品底线，你们的合伙关系恐生裂痕。"
        elseif nid == "su_nian" and MemoryService.Has(state, "MEM_2020_MISSED_CALL") then
            fateHint = "2020 那个被静音的雨夜成了横在两人之间的沉默，2030 或许是最后一次机会。"
        elseif nid == "chen_xiaoman" and MemoryService.Has(state, "MEM_2020_KEEP_XIAOMAN") then
            fateHint = "她已把你当成值得托付后背的引路人，终将成为你的左膀右臂。"
        elseif nid == "lu_zhiyuan" and MemoryService.Has(state, "MEM_2023_LU_PARTNER") then
            fateHint = "脱下大厂长衫后的他，正准备替你打开一条通向海外的航线。"
        elseif rel >= 75 and trust >= 70 then
            fateHint = "深厚羁绊已落定，2035 南门晨曦中 TA 必定与你并肩。"
        end

        table.insert(out, {
            id = nid,
            name = def.name or nid,
            fullName = def.full_name or def.name or nid,
            portraitKey = prof.portraitKey or def.portraitKey or ("npc_" .. nid),
            avatarCode = def.avatar_code or "",
            avatarColor = def.avatar_color or "#F2A949",
            currentRole = NarrativeTheaterService.GetNpcDynamicRole(nid, curYear),
            relation = rel,
            trust = trust,
            tierLabel = tierLabelFor(rel, trust),
            stanceSummary = stance,
            quote = def.quote or "",
            status = stNpc.status or "",
            met = stNpc.met == true or rel >= 40,
            secrets = secretsOut,
            pendingArcSceneId = pendingArcId,
            pendingArcTitle = pendingArcDef and pendingArcDef.chapterTag or nil,
            fateHint = fateHint,
        })
    end

    table.sort(out, function(a, b)
        local ap = (a.pendingArcSceneId ~= nil) and 1 or 0
        local bp = (b.pendingArcSceneId ~= nil) and 1 or 0
        if ap ~= bp then
            return ap > bp
        end
        if a.relation ~= b.relation then
            return a.relation > b.relation
        end
        return a.id < b.id
    end)

    return out
end

--- 评估全部 10 位 NPC 的 2035 终局命运（供 EndingEvaluator 与终局群像命运录消费）
---@param state table|nil
---@param maxCount? integer 默认返回前 6 位最具代表性/高羁绊故人（传 10 返回全量）
---@return table[]
function NarrativeTheaterService.EvaluateNpcFates(state, maxCount)
    local out = {}
    if type(state) ~= "table" then
        return out
    end
    GameState.EnsureNarrativeState(state)
    local npcsData = GameState.GetNpcsData()
    local byId = (npcsData and type(npcsData.npcs_by_id) == "table") and npcsData.npcs_by_id or {}
    local npcsState = (state.family_state and type(state.family_state.npcs) == "table") and state.family_state.npcs or {}

    local hasFn = function(fid)
        return MemoryService.Has(state, fid)
    end

    for npcId, branches in pairs(StoryData.npc_fates) do
        local stNpc = npcsState[npcId] or {}
        local def = byId[npcId] or {}
        local prof = StoryData.npc_profiles[npcId] or {}
        local rel = GameState.SafeNum(stNpc.relation, def.initial_relation or 30.0)
        local trust = GameState.GetNpcTrust(state, npcId)
        local ctx = { rel = rel, trust = trust, has = hasFn, state = state }

        local chosenBranch = branches[#branches]
        for i = 1, #branches do
            local br = branches[i]
            if type(br.cond) == "function" then
                local ok, matched = pcall(br.cond, ctx)
                if ok and matched == true then
                    chosenBranch = br
                    break
                end
            end
        end
        local branchData = type(chosenBranch) == "table" and chosenBranch or {} --[[@as table]]

        -- 优先排序权重：有核心情感羁绊或直接受玩家记忆标记改写命运者排前面
        local weight = rel * 0.6 + trust * 0.4
        if npcId == "su_nian" or npcId == "zhou_zijie" or npcId == "chen_xiaoman" or npcId == "lu_zhiyuan" then
            weight = weight + 8.0
        end

        table.insert(out, {
            npcId = npcId,
            name = def.name or stNpc.name or npcId,
            portraitKey = prof.portraitKey or ("npc_" .. npcId),
            role2035 = branchData.role2035 or NarrativeTheaterService.GetNpcDynamicRole(npcId, 2035),
            fateTitle = branchData.fateTitle or "时代同行者",
            fateText = branchData.fateText or "",
            causedBy = branchData.causedBy or "并肩走过的街头灯火",
            relation = math.floor(rel + 0.5),
            trust = math.floor(trust + 0.5),
            _weight = weight,
        })
    end

    table.sort(out, function(a, b)
        if a._weight ~= b._weight then
            return a._weight > b._weight
        end
        return a.npcId < b.npcId
    end)

    local limit = math.floor(GameState.SafeNum(maxCount, 6))
    local trimmed = {}
    for i = 1, math.min(limit, #out) do
        out[i]._weight = nil
        table.insert(trimmed, out[i])
    end
    return trimmed
end

--- 构建「时代口袋」时代切片信息流（朋友圈 / 私人短信 / 时代热搜），对齐 #5 EraSliceFeedItem
---@param state table|nil
---@param opts? { kind?: string }
---@return { items: table[], unread_count: integer, by_kind: { news: table[], moments: table[], sms: table[] } }
function NarrativeTheaterService.BuildEraSliceFeed(state, opts)
    local empty = { items = {}, unread_count = 0, by_kind = { news = {}, moments = {}, sms = {} } }
    if type(state) ~= "table" then
        return empty
    end
    GameState.EnsureNarrativeState(state)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local startYear = math.floor(GameState.SafeNum(state.start_year, 2015))
    local feedSt = state.era_feed_state
    local filterKind = type(opts) == "table" and opts.kind or nil

    local items = {}
    local byKind = { news = {}, moments = {}, sms = {} }
    local unreadCount = 0

    for i = 1, #StoryData.era_feeds do
        local raw = StoryData.era_feeds[i] --[[@as table]]
        local minY = math.floor(GameState.SafeNum(raw.eraYear, 2015))
        local maxY = math.floor(GameState.SafeNum(raw.maxYear, 2035))
        local reqFlagOk = (type(raw.requireFlag) ~= "string") or MemoryService.Has(state, raw.requireFlag)
        local forbidFlagOk = (type(raw.forbidFlag) ~= "string") or (not MemoryService.Has(state, raw.forbidFlag))
        -- P1-06：修复过期年份过滤死代码，当条目声明 maxYear 时严格按 curYear <= maxY 裁剪过期信息流
        local yearVisible = (curYear >= minY) and (curYear <= maxY)
        -- 避免 2015 开局被 2008 复古短信刷屏（除非玩家从 2008-2014 开局或触发了对应记忆）
        if minY < startYear and type(raw.requireFlag) ~= "string" then
            yearVisible = false
        end

        if yearVisible and reqFlagOk and forbidFlagOk then
            local item = deepCopy(raw)
            local isRead = feedSt.read_ids[item.id] == true
            local repliedInfo = feedSt.replied_ids[item.id]
            item.isUnread = not isRead
            item.isReplied = repliedInfo ~= nil
            item.repliedId = type(repliedInfo) == "table" and repliedInfo.reply_id or nil
            item.repliedText = type(repliedInfo) == "table" and repliedInfo.text or nil
            item.comments = type(item.comments) == "table" and item.comments or {}
            if type(item.repliedText) == "string" and item.repliedText ~= "" then
                table.insert(item.comments, { author = "我", text = item.repliedText })
            end
            item.eraSkin = item.eraSkin or NarrativeTheaterService.GetEraSkin(item.eraYear)

            if item.isUnread then
                unreadCount = unreadCount + 1
            end
            if byKind[item.kind] ~= nil then
                table.insert(byKind[item.kind], item)
            end
            if filterKind == nil or filterKind == "all" or item.kind == filterKind then
                table.insert(items, item)
            end
        end
    end

    -- 同时注入当年 era_2015_2035.lua 的实时时代头条与坊间传闻（彻底激活原本闲置的 headline/rumor）
    local yrInfo = GameState.GetYearInfo(curYear)
    if type(yrInfo) == "table" and type(yrInfo.headline) == "string" and yrInfo.headline ~= "" then
        local liveId = "LIVE_ERA_NEWS_" .. tostring(curYear)
        local isRead = feedSt.read_ids[liveId] == true
        local rumorPart = (type(yrInfo.rumor) == "string" and yrInfo.rumor ~= "")
            and ("\n街坊传闻：" .. yrInfo.rumor)
            or ""
        local chapterTag = (type(yrInfo.chapter_short) == "string" and yrInfo.chapter_short ~= "")
            and yrInfo.chapter_short
            or ((type(yrInfo.chapter) == "string" and yrInfo.chapter ~= "") and yrInfo.chapter or "时代风向")
        local liveNews = {
            id = liveId,
            kind = "news",
            eraYear = curYear,
            eraSkin = NarrativeTheaterService.GetEraSkin(curYear),
            timestamp = string.format("%d 年 · 当季号外", curYear),
            authorId = "news_desk",
            authorName = "南门时代报 · 当季头条",
            title = string.format("%d 时代观察 · %s", curYear, chapterTag),
            content = (yrInfo.headline or "") .. rumorPart,
            isUnread = not isRead,
            isReplied = false,
            comments = {},
        }
        if liveNews.isUnread then
            unreadCount = unreadCount + 1
        end
        table.insert(byKind.news, 1, liveNews)
        if filterKind == nil or filterKind == "all" or filterKind == "news" then
            table.insert(items, 1, liveNews)
        end
    end

    local function sortFeed(list)
        table.sort(list, function(a, b)
            local au = a.isUnread and 1 or 0
            local bu = b.isUnread and 1 or 0
            if au ~= bu then return au > bu end
            if a.eraYear ~= b.eraYear then return a.eraYear > b.eraYear end
            local ac = (type(a.callbackFlag) == "string" and a.callbackFlag ~= "") and 1 or 0
            local bc = (type(b.callbackFlag) == "string" and b.callbackFlag ~= "") and 1 or 0
            if ac ~= bc then return ac > bc end
            return tostring(a.id) < tostring(b.id)
        end)
    end
    sortFeed(items)
    sortFeed(byKind.news)
    sortFeed(byKind.moments)
    sortFeed(byKind.sms)

    return {
        items = items,
        unread_count = unreadCount,
        by_kind = byKind,
    }
end

--- 快速查询当前未读时代切片数（含手机群聊未读叠加兼容）
---@param state table|nil
---@return integer
function NarrativeTheaterService.GetUnreadFeedCount(state)
    if type(state) ~= "table" then
        return 0
    end
    local sliceFeed = NarrativeTheaterService.BuildEraSliceFeed(state)
    local legacyUnread = 0
    if type(InteractiveData) == "table" and type(InteractiveData.CountUnreadFeeds) == "function" then
        legacyUnread = math.floor(GameState.SafeNum(InteractiveData.CountUnreadFeeds(state), 0))
    end
    return math.max(legacyUnread, sliceFeed.unread_count)
end

--- 标记单条或全部当前可见时代切片为已读
---@param state table|nil
---@param itemId? string
function NarrativeTheaterService.MarkFeedRead(state, itemId)
    if type(state) ~= "table" then
        return
    end
    GameState.EnsureNarrativeState(state)
    if type(itemId) == "string" and itemId ~= "" then
        state.era_feed_state.read_ids[itemId] = true
    else
        local feed = NarrativeTheaterService.BuildEraSliceFeed(state)
        for i = 1, #feed.items do
            state.era_feed_state.read_ids[feed.items[i].id] = true
        end
    end
    state.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(state)
end

--- 回复/评论时代切片动态（应用好感/信任/亲情/现金效果并持久化防重复刷奖励）
---@param state table|nil
---@param itemId string
---@param replyId string
---@return { ok: boolean, msg: string, replyText: string|nil }
function NarrativeTheaterService.ReplyToFeedItem(state, itemId, replyId)
    if type(state) ~= "table" or type(itemId) ~= "string" then
        return { ok = false, msg = "无效的动态条目", replyText = nil }
    end
    GameState.EnsureNarrativeState(state)
    local feedSt = state.era_feed_state
    if feedSt.replied_ids[itemId] ~= nil then
        return { ok = false, msg = "你已经回复过这条消息了。", replyText = feedSt.replied_ids[itemId].text }
    end

    ---@type table|nil
    local targetItem = nil
    for i = 1, #StoryData.era_feeds do
        local candidate = StoryData.era_feeds[i] --[[@as table]]
        if candidate.id == itemId then
            targetItem = candidate
            break
        end
    end
    if targetItem == nil or type(targetItem.replyOptions) ~= "table" then
        return { ok = false, msg = "该动态不支持回复。", replyText = nil }
    end

    ---@type table|nil
    local picked = nil
    for i = 1, #targetItem.replyOptions do
        local opt = targetItem.replyOptions[i] --[[@as table]]
        if opt.id == replyId then
            picked = opt
            break
        end
    end
    picked = picked or (targetItem.replyOptions[1] --[[@as table|nil]])
    if picked == nil then
        return { ok = false, msg = "未找到对应回复选项。", replyText = nil }
    end

    if type(picked.effects) == "table" then
        GameState.ApplyEffects(state, picked.effects)
    end
    if type(picked.memoryFlag) == "string" and picked.memoryFlag ~= "" then
        MemoryService.Record(state, picked.memoryFlag, { year = state.year })
    end
    local replyText = picked.replyText or picked.label or "收到！"
    feedSt.replied_ids[itemId] = {
        reply_id = picked.id,
        text = replyText,
        year = math.floor(GameState.SafeNum(state.year, 2015)),
    }
    feedSt.read_ids[itemId] = true
    state.phone_unread = NarrativeTheaterService.GetUnreadFeedCount(state)
    return {
        ok = true,
        msg = "回复已发出",
        replyText = replyText,
    }
end

--- 获取 3D 街头路人/顾客环境闲聊（随年代演进 + 35% 概率混入蝴蝶效应口碑台词）
---@param state table|nil
---@param opts? { forceMemory?: boolean }
---@return string whisperText, boolean isMemoryCallback
function NarrativeTheaterService.GetAmbientStreetWhisper(state, opts)
    local year = math.floor(GameState.SafeNum(type(state) == "table" and state.year, 2015))
    local memPool = {}
    if type(state) == "table" then
        for fid, text in pairs(StoryData.memory_whispers) do
            if MemoryService.Has(state, fid) then
                table.insert(memPool, text)
            end
        end
    end
    table.sort(memPool)

    local wantMem = (type(opts) == "table" and opts.forceMemory == true)
    if #memPool > 0 then
        local roll = (type(state) == "table") and GameState.Rand(state) or 0.5
        if wantMem or roll < 0.35 then
            local idx = (type(state) == "table") and GameState.RandInt(state, 1, #memPool) or 1
            return memPool[idx], true
        end
    end

    -- 匹配不大于当前年份的最近年代闲聊池
    local bucketYear = 2015
    local bestDiff = 999
    for yKey in pairs(StoryData.street_whispers) do
        if yKey <= year and (year - yKey) < bestDiff then
            bestDiff = year - yKey
            bucketYear = yKey
        end
    end
    local pool = StoryData.street_whispers[bucketYear] or StoryData.street_whispers[2015]
    if type(pool) ~= "table" or #pool == 0 then
        return "今晚南门烟火真暖和。", false
    end
    local idx = (type(state) == "table") and GameState.RandInt(state, 1, #pool) or 1
    return tostring(pool[idx] or "今晚南门烟火真暖和。"), false
end

--- 获取一条适合 HUD 顶部跑马灯推送的「时代快讯」（优先蝴蝶效应定制新闻，其次当年头条与坊间传闻）
---@param state table|nil
---@param opts? { markPushed?: boolean }
---@return { id: string, eraYear: integer, text: string, isCallback: boolean, callbackFlag: string|nil }|nil
function NarrativeTheaterService.GetBreakingNewsTicker(state, opts)
    if type(state) ~= "table" then
        return nil
    end
    GameState.EnsureNarrativeState(state)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local pushed = state.era_feed_state.pushed_news
    local markPushed = not (type(opts) == "table" and opts.markPushed == false)

    -- 1. 优先找一条尚未推送的蝴蝶效应定制新闻
    local feed = NarrativeTheaterService.BuildEraSliceFeed(state, { kind = "news" })
    for i = 1, #feed.items do
        local it = feed.items[i]
        if type(it.callbackFlag) == "string" and it.callbackFlag ~= "" and not pushed[it.id] then
            if markPushed then pushed[it.id] = true end
            return {
                id = it.id,
                eraYear = it.eraYear,
                text = it.title,
                isCallback = true,
                callbackFlag = it.callbackFlag,
            }
        end
    end

    -- 2. 次选当年时代头条或传闻
    local yrInfo = GameState.GetYearInfo(curYear)
    local headId = "TICKER_HEAD_" .. tostring(curYear)
    if type(yrInfo) == "table" and type(yrInfo.headline) == "string" and yrInfo.headline ~= "" and not pushed[headId] then
        if markPushed then pushed[headId] = true end
        return {
            id = headId,
            eraYear = curYear,
            text = string.format("%d 快讯 · %s", curYear, yrInfo.headline),
            isCallback = false,
            callbackFlag = nil,
        }
    end
    local rumorId = "TICKER_RUMOR_" .. tostring(curYear)
    if type(yrInfo) == "table" and type(yrInfo.rumor) == "string" and yrInfo.rumor ~= "" and not pushed[rumorId] then
        if markPushed then pushed[rumorId] = true end
        return {
            id = rumorId,
            eraYear = curYear,
            text = string.format("街头风声 · %s", yrInfo.rumor),
            isCallback = false,
            callbackFlag = nil,
        }
    end
    return nil
end

--- Sprint 2A：查询 2023+「AI 自动替回深夜消息」当前开关与记录视图
---@param state table|nil
---@return table aiView
function NarrativeTheaterService.GetAiAutoReplyState(state)
    if type(state) ~= "table" then
        return { available = false, enabled = false, count = 0, targets = {}, samples = {}, exposed_2030 = false, stamina_save_pct = 20 }
    end
    GameState.EnsureNarrativeState(state)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local ai = state.ai_reply
    return {
        available = (curYear >= 2023),
        enabled = (ai.enabled == true),
        count = math.floor(GameState.SafeNum(ai.count, 0)),
        targets = deepCopy(ai.targets),
        samples = deepCopy(ai.samples),
        exposed_2030 = (ai.exposed_2030 == true),
        stamina_save_pct = 20,
    }
end

--- Sprint 2A：切换 2023+「AI 自动替回消息」开关（开启可省 20% 体力，但将埋下 2030 当面拆穿核爆引信）
---@param state table|nil
---@param enabled boolean
---@return boolean ok, string msg, table aiView
function NarrativeTheaterService.ToggleAiAutoReply(state, enabled)
    if type(state) ~= "table" then
        return false, "游戏状态未初始化。", NarrativeTheaterService.GetAiAutoReplyState(nil)
    end
    GameState.EnsureNarrativeState(state)
    local wantOn = (enabled == true)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    if wantOn and curYear < 2023 then
        return false, "需进入 2023 年 AI 浪潮后才可启用「AI 自动替回」。", NarrativeTheaterService.GetAiAutoReplyState(state)
    end
    state.ai_reply.enabled = wantOn
    local msg = wantOn
        and "已开启 AI 自动替回：托管深夜消息可省 20% 体力（你真的不亲自回吗？）"
        or "已关闭 AI 自动替回，重新亲手打字回复亲友消息。"
    return true, msg, NarrativeTheaterService.GetAiAutoReplyState(state)
end

--- Sprint 2A：执行一次 AI 自动替回记录（省体力但永久刻下 SCAR_AI_COLD_REPLY 伤疤并攒齐 2030 拆穿铁证）
---@param state table|nil
---@param targetId? string
---@return boolean triggered, table|nil entry
function NarrativeTheaterService.TriggerAiAutoReplyTick(state, targetId)
    if type(state) ~= "table" then
        return false, nil
    end
    GameState.EnsureNarrativeState(state)
    local ai = state.ai_reply
    if ai.enabled ~= true then
        return false, nil
    end
    local curYear = math.floor(GameState.SafeNum(state.year, 2023))
    local defaultTargets = { "su_nian", "family_mom", "chen_xiaoman", "zhou_zijie" }
    local nextIdx = math.floor(GameState.SafeNum(ai.count, 0)) + 1
    local tgt = (type(targetId) == "string" and targetId ~= "")
        and targetId
        or defaultTargets[((nextIdx - 1) % #defaultTargets) + 1]
    local sdAny = StoryData --[[@as any]]
    local tplMap = (type(sdAny) == "table" and type(sdAny.ai_reply_templates) == "table") and sdAny.ai_reply_templates or nil
    local pool = nil
    if type(tplMap) == "table" then
        local mapKey = (tgt == "parents" or tgt == "mother") and "family_mom" or tgt
        if type(tplMap[mapKey]) == "table" and #tplMap[mapKey] > 0 then
            pool = tplMap[mapKey]
        elseif type(tplMap.default) == "table" and #tplMap.default > 0 then
            pool = tplMap.default
        end
    end
    if type(pool) ~= "table" or #pool == 0 then
        pool = (type(sdAny) == "table" and type(sdAny.ai_reply_samples) == "table" and #sdAny.ai_reply_samples > 0)
            and sdAny.ai_reply_samples
            or DEFAULT_AI_REPLY_TEMPLATES
    end
    local rawSample = pool[((nextIdx - 1) % #pool) + 1]
    local sampleText = (type(rawSample) == "table" and (rawSample.text or rawSample.reply)) or tostring(rawSample)

    ai.count = nextIdx
    ai.targets[tgt] = (math.floor(GameState.SafeNum(ai.targets[tgt], 0)) + 1)
    if #ai.samples < 12 then
        table.insert(ai.samples, {
            year = curYear,
            target_id = tgt,
            text = sampleText,
        })
    end

    -- 诱人甜头：每次托管替回省下体力；真实代价：不可卸下的灵魂伤疤 + 毒舌小票铁证 + 点亮 2023+ AI 露馅切片
    if type(state.resources) == "table" then
        state.resources.stamina = GameState.Clamp(
            GameState.SafeNum(state.resources.stamina, 80.0) + 4.0,
            0.0,
            GameState.SafeNum(state.resources.stamina_max, 100.0)
        )
    end
    if tgt == "su_nian" or tgt == "chen_xiaoman" or tgt == "zhou_zijie" then
        GameState.AdjustNpcTrust(state, tgt, -2.0)
    end
    MemoryService.Record(state, "MEM_AI_AUTOREPLY_USED", { year = curYear })
    MemoryService.AddScar(state, "SCAR_AI_COLD_REPLY", { year = curYear, source = "ai_auto_reply" })
    MemoryService.RecordDeed(state, "deed_ai_auto_reply", {
        year = curYear,
        label = string.format("开启 AI 替回向亲友群发模板安慰 %d 次", ai.count),
        priceText = "省体力 20% / 信任碎裂",
        roastNote = "别人深夜倾诉，你用 API 礼貌祝对方多喝热水。",
        scarId = "SCAR_AI_COLD_REPLY",
        tag = "伤疤",
    })
    return true, {
        count = ai.count,
        year = curYear,
        target_id = tgt,
        text = sampleText,
    }
end

--- Sprint 2A：判断是否应触发 2030「AI 替回当面拆穿」核爆剧场
---@param state table|nil
---@return boolean
function NarrativeTheaterService.ShouldTriggerAiExposed2030(state)
    if type(state) ~= "table" then
        return false
    end
    GameState.EnsureNarrativeState(state)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local ai = state.ai_reply
    if curYear < 2030 then
        return false
    end
    if ai.exposed_2030 == true or MemoryService.HasPlayedScene(state, "SCENE_2030_AI_EXPOSED") then
        return false
    end
    return (math.floor(GameState.SafeNum(ai.count, 0)) >= 1)
        or (ai.enabled == true)
        or MemoryService.HasScar(state, "SCAR_AI_COLD_REPLY")
end

--- Sprint 2A：构建 2030「AI 替回当面拆穿」重逢核爆剧场
---@param state table|nil
---@param opts? { force?: boolean }
---@return table SceneTheaterSpec
function NarrativeTheaterService.BuildAiExposed2030Scene(state, opts)
    local ai = (type(state) == "table" and type(state.ai_reply) == "table") and state.ai_reply or { count = 0, samples = {} }
    local replyCount = math.max(1, math.floor(GameState.SafeNum(ai.count, 0)))
    local quoted = (type(ai.samples) == "table" and type(ai.samples[1]) == "table" and ai.samples[1].text)
        or DEFAULT_AI_REPLY_TEMPLATES[1]

    local authored = findStorySceneById("SCENE_2030_AI_EXPOSED")
    if type(authored) == "table" then
        local spec = deepCopy(authored)
        spec.id = spec.id or "SCENE_2030_AI_EXPOSED"
        spec.kind = spec.kind or "event"
        spec.eraYear = math.floor(GameState.SafeNum(spec.eraYear, 2030))
        spec.eraCardKey = spec.eraCardKey or NarrativeTheaterService.GetEraCardKey(2030)
        spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
        return enrichTheaterVoices(state, spec) or spec
    end

    local spec = {
        id = "SCENE_2030_AI_EXPOSED",
        kind = "event",
        npcId = "su_nian",
        eraYear = 2030,
        eraCardKey = NarrativeTheaterService.GetEraCardKey(2030),
        chapterTag = "2030 · 当面拆穿",
        title = "饭桌上的模板安慰",
        location = "南门旧街重逢小馆",
        timeTag = "2030 年夏夜 · 静默餐桌",
        atmosphere = "cold_rain",
        callbackCandidates = { "MEM_2015_SUNIAN_ARCH", "MEM_2020_SUNIAN_CALL" },
        callbackBadges = MemoryService.CollectCallbacks(state, { "MEM_2015_SUNIAN_ARCH", "MEM_2020_SUNIAN_CALL" }, {
            markFired = false,
            contextTag = "SCENE_2030_AI_EXPOSED",
        }),
        beats = {
            {
                speakerId = "su_nian",
                speakerName = "苏念",
                role = NarrativeTheaterService.GetNpcDynamicRole("su_nian", 2030),
                portraitKey = "npc_su_nian",
                mood = "cold",
                side = "right",
                text = "这几年我深夜给你发过 " .. tostring(replyCount) .. " 次长消息，你每次都在三秒内秒回。",
                voiceTags = {
                    youth = "完蛋，她是不是发现了？",
                    calc = "糟糕，当时忘了关自动托管。",
                    ghost = "这段记忆我没见过。",
                },
            },
            {
                speakerId = "su_nian",
                speakerName = "苏念",
                role = NarrativeTheaterService.GetNpcDynamicRole("su_nian", 2030),
                portraitKey = "npc_su_nian",
                mood = "sad",
                side = "right",
                text = "她一字不差背出来：“" .. clampUtf8Text(quoted, 24) .. "”",
                voiceTags = {
                    youth = "心脏骤停，恨不得钻地缝。",
                    calc = "省下 20% 体力，输光整桌人。",
                    ghost = "信号中断。",
                },
            },
            {
                speakerId = "su_nian",
                speakerName = "苏念",
                role = NarrativeTheaterService.GetNpcDynamicRole("su_nian", 2030),
                portraitKey = "npc_su_nian",
                mood = "sad",
                side = "right",
                text = "阿姨住院那晚你回我的也是这句。我连你是不是本人，都要猜了。",
                voiceKind = "ghost",
            },
        },
        choicePrompt = "餐桌彻底安静下来，苏念把手机反扣在桌面上：",
        choices = {
            {
                id = "ai_exposed_apologize",
                title = "当面删掉自动替回，坦白认错",
                subtitle = "不找借口，承认自己贪图省力伤了最亲近的人",
                riskTag = "迟来坦白",
                consequencePreview = "关闭 AI 替回 · 留住微弱修复可能",
                effects = { mood = -8, rep = -4 },
                trustDelta = { su_nian = -10 },
                afterBeats = {
                    {
                        speakerId = "su_nian",
                        speakerName = "苏念",
                        portraitKey = "npc_su_nian",
                        mood = "calm",
                        side = "right",
                        text = "以后太忙就别回。比起假装温柔的机器，我宁愿你真说一句没空。",
                    },
                },
            },
            {
                id = "ai_exposed_defend",
                title = "辩称这是效率时代不得已的工具",
                subtitle = "坚持商业高强度运转下只能托管琐碎沟通",
                riskTag = "冰冷理性",
                consequencePreview = "苏念信任暴跌 · 永久隔阂",
                effects = { mood = -4 },
                trustDelta = { su_nian = -24 },
                afterBeats = {
                    {
                        speakerId = "su_nian",
                        speakerName = "苏念",
                        portraitKey = "npc_su_nian",
                        mood = "cold",
                        side = "right",
                        text = "祝你的效率系统永远不宕机。这顿饭我买单，先走了。",
                    },
                },
            },
        },
        fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
    }
    if type(opts) == "table" and opts.force == true then
        spec.forced_preview = true
    end
    return enrichTheaterVoices(state, spec) or spec
end

--- Sprint 2A：判定是否应触发 2021「动态犹大背叛」（2020 苛待伙伴/缓薪伤疤或低信任吃紧时引爆，厚待伙伴则免疫）
---@param state table|nil
---@return boolean
function NarrativeTheaterService.ShouldTriggerJudas2021(state)
    if type(state) ~= "table" then
        return false
    end
    GameState.EnsureNarrativeState(state)
    local curYear = math.floor(GameState.SafeNum(state.year, 2015))
    local js = state.judas_state
    if curYear < 2020 or curYear > 2025 then
        return false
    end
    if js.triggered == true or MemoryService.HasPlayedScene(state, "SCENE_2021_JUDAS_BETRAYAL") then
        return false
    end
    local hasSqueezeScar = MemoryService.HasScar(state, "SCAR_SQUEEZE_PARTNER") or MemoryService.Has(state, "MEM_2020_CUT_COST")
    local keptXiaoman = MemoryService.Has(state, "MEM_2020_KEEP_XIAOMAN")
    local xmTrust = GameState.GetNpcTrust(state, "chen_xiaoman")
    local xmNpc = state.family_state and state.family_state.npcs and state.family_state.npcs["chen_xiaoman"]
    local xmRel = GameState.SafeNum(xmNpc and xmNpc.relation, 50.0)
    local riskScore = math.floor(GameState.SafeNum(js.risk_score, 0))
    local tightOffice = (state.buildings and state.buildings.office_rented == true)
        and (state.startup and state.startup.runway_alert == true)

    -- 若 2020 曾撕掉缓薪条力挺小满且无苛待伤疤、信任稳固，则彻底免疫背叛
    if keptXiaoman and (not hasSqueezeScar) and xmTrust >= 65.0 and riskScore < 45 then
        return false
    end
    return hasSqueezeScar
        or riskScore >= 45
        or (xmTrust < 52.0 and xmRel < 50.0)
        or (tightOffice and not keptXiaoman)
end

--- Sprint 2A：构建 2021「动态犹大背叛」剧场（陈小满含泪卖名单救 ICU 母亲）
---@param state table|nil
---@param opts? { force?: boolean }
---@return table SceneTheaterSpec
function NarrativeTheaterService.BuildJudas2021Scene(state, opts)
    local authored = findStorySceneById("SCENE_2021_JUDAS_BETRAYAL")
    if type(authored) == "table" then
        local spec = deepCopy(authored)
        spec.id = spec.id or "SCENE_2021_JUDAS_BETRAYAL"
        spec.kind = spec.kind or "event"
        spec.eraYear = math.floor(GameState.SafeNum(spec.eraYear, 2021))
        spec.eraCardKey = spec.eraCardKey or NarrativeTheaterService.GetEraCardKey(2021)
        spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
        return enrichTheaterVoices(state, spec) or spec
    end

    local spec = {
        id = "SCENE_2021_JUDAS_BETRAYAL",
        kind = "event",
        npcId = "chen_xiaoman",
        eraYear = 2021,
        eraCardKey = NarrativeTheaterService.GetEraCardKey(2021),
        chapterTag = "2021 · 寒冬裂痕",
        title = "ICU 门外的客户名单",
        location = "孵化楼 101 深夜工位",
        timeTag = "2021 年深冬 · 凌晨一点",
        atmosphere = "cold_rain",
        callbackCandidates = { "MEM_2020_CUT_COST", "MEM_2020_FAIR_SUPPLY" },
        callbackBadges = MemoryService.CollectCallbacks(state, { "MEM_2020_CUT_COST", "MEM_2020_FAIR_SUPPLY" }, {
            markFired = false,
            contextTag = "SCENE_2021_JUDAS_BETRAYAL",
        }),
        beats = {
            {
                speakerId = "zhou_zijie",
                speakerName = "周子杰",
                role = NarrativeTheaterService.GetNpcDynamicRole("zhou_zijie", 2021),
                portraitKey = "npc_zhou_zijie",
                mood = "shock",
                side = "left",
                text = "后台日志查到了。上个月流失的大客户名单，是从小满工号导出去的。",
                voiceTags = {
                    youth = "不可能！小满怎么会背叛我们？",
                    calc = "先锁权限，再核对损失金额。",
                    ghost = "寒冬里没有绝对的坏人。",
                },
            },
            {
                speakerId = "chen_xiaoman",
                speakerName = "陈小满",
                role = NarrativeTheaterService.GetNpcDynamicRole("chen_xiaoman", 2021),
                portraitKey = "npc_chen_xiaoman",
                mood = "sad",
                side = "right",
                text = "我妈进 ICU 催缴八万押金，缓薪条压了四个月，我实在借不到钱了。",
                voiceTags = {
                    youth = "喉咙发紧，连骂都骂不出口。",
                    calc = "公司也在悬崖边，两头都是命。",
                    ghost = "去年的缓薪条终究反弹了。",
                },
            },
            {
                speakerId = "chen_xiaoman",
                speakerName = "陈小满",
                role = NarrativeTheaterService.GetNpcDynamicRole("chen_xiaoman", 2021),
                portraitKey = "npc_chen_xiaoman",
                mood = "sad",
                side = "right",
                text = "这是辞职信和欠条。你要报警起诉我，我现在就去签字，绝不求情。",
                voiceTags = {
                    youth = "人命关天，先救阿姨吧。",
                    calc = "不立规矩，明天谁都能泄密。",
                    ghost = "这道题怎么选都会留疤。",
                },
            },
        },
        choicePrompt = "桌上放着法务起诉函与 ICU 催费单，你的决定是：",
        choices = {
            {
                id = "judas_forgive",
                title = "撕掉律师函，先凑钱救阿姨",
                subtitle = "自扛泄密损失，让小满离职去陪母亲度过难关",
                riskTag = "留住人心",
                consequencePreview = "自吞损失 · 声望与小满羁绊逆转",
                effects = { cash = -6000, rep = 10, mood = 4 },
                trustDelta = { chen_xiaoman = 22, zhou_zijie = 6 },
                memoryTag = "MEM_2021_JUDAS_FORGIVE",
                afterBeats = {
                    {
                        speakerId = "chen_xiaoman",
                        speakerName = "陈小满",
                        portraitKey = "npc_chen_xiaoman",
                        mood = "sad",
                        side = "right",
                        text = "她死死咬住嘴唇没哭出声，只把那张欠条折得方方正正收进口袋。",
                    },
                },
            },
            {
                id = "judas_sue",
                title = "按商业合同起诉止损",
                subtitle = "维护公司契约红线，追回部分竞业违约赔付",
                riskTag = "铁血止损",
                consequencePreview = "回笼资金 · 团队信任骤降并刻下伤疤",
                effects = { company_cash = 12000, rep = -6, mood = -8 },
                trustDelta = { chen_xiaoman = -35, zhou_zijie = -12 },
                memoryTag = "MEM_2021_JUDAS_SUE",
                scarId = "SCAR_SQUEEZE_PARTNER",
                afterBeats = {
                    {
                        speakerId = "zhou_zijie",
                        speakerName = "周子杰",
                        portraitKey = "npc_zhou_zijie",
                        mood = "cold",
                        side = "left",
                        text = "条款上你全对。只是今晚之后，这间办公室好像冷了不少。",
                    },
                },
            },
        },
        fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
    }
    if type(opts) == "table" and opts.force == true then
        spec.forced_preview = true
    end
    return enrichTheaterVoices(state, spec) or spec
end

---@param eraYear integer|nil
---@return integer bucketYear
local function normalizeBlackSwanYear(eraYear)
    local y = math.floor(GameState.SafeNum(eraYear, 2015))
    if y <= 2017 then return 2015 end
    if y <= 2019 then return 2018 end
    if y <= 2022 then return 2020 end
    return 2023
end

--- 查询某时代黑天鹅大考是否已完成
---@param state table|nil
---@param eraYear integer
---@return boolean
function NarrativeTheaterService.HasDoneBlackSwan(state, eraYear)
    if type(state) ~= "table" or type(state.black_swan_done) ~= "table" then
        return false
    end
    local bucket = tostring(normalizeBlackSwanYear(eraYear))
    return state.black_swan_done[bucket] ~= nil
end

--- Sprint 2A：构建四大时代黑天鹅大考剧场（2015 补贴骤停 / 2018 剪辑塌房 / 2020 零堂食保供 / 2023 AI 迭代席卷）
---@param state table|nil
---@param eraYear integer
---@return table SceneTheaterSpec
function NarrativeTheaterService.BuildBlackSwanScene(state, eraYear)
    local bucket = normalizeBlackSwanYear(eraYear)
    local sceneId = "BLACK_SWAN_" .. tostring(bucket)
    local authored = findStorySceneById(sceneId)
    if type(authored) == "table" then
        local spec = deepCopy(authored)
        spec.id = spec.id or sceneId
        spec.kind = "black_swan"
        spec.eraYear = bucket
        spec.blackSwanYear = bucket
        spec.eraCardKey = spec.eraCardKey or NarrativeTheaterService.GetEraCardKey(bucket)
        spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
        return enrichTheaterVoices(state, spec) or spec
    end

    local fallbacks = {
        [2015] = {
            title = "2015 黑天鹅 · 补贴一夜清零",
            chapterTag = "2015 · 黑天鹅大考",
            location = "南门夜市与平台账单",
            timeTag = "2015 年深秋 · 满减退潮",
            npcId = "lao_zhou",
            beats = {
                {
                    speakerId = "lao_zhou",
                    speakerName = "老周",
                    portraitKey = "npc_lao_zhou",
                    mood = "serious",
                    side = "left",
                    text = "外卖平台今早把首单补贴砍光了，抽成涨到两成，半条街的摊主都在发愁。",
                    voiceTags = { youth = "不怕，咱们靠回头客吃饭！", calc = "算清楚毛利再决定留哪条渠。", ghost = "烧钱补贴从来只管半年。" },
                },
                {
                    speakerId = "mei_jie",
                    speakerName = "梅姐",
                    portraitKey = "npc_mei_jie",
                    mood = "warn",
                    side = "right",
                    text = "隔壁已经偷偷换便宜淀粉面皮降成本了，你打算硬扛还是跟着换料？",
                },
            },
            choices = {
                {
                    id = "bs2015_keep_quality",
                    title = "死守现烤品质，转做熟客微讯群复购",
                    subtitle = "短期少赚抽成钱，换来铁打回头客",
                    riskTag = "稳健口碑",
                    priceText = "少赚 ¥600 / 口碑 +8",
                    roastNote = "没向平台低头，倒先把熟客群盘活了。",
                    effects = { cash = -300, regulars = 10, rep = 8 },
                },
                {
                    id = "bs2015_cheap_cut",
                    title = "降配面皮酱料对冲平台抽成",
                    subtitle = "立刻保住单份毛利，但老客嘴刁瞒不住",
                    riskTag = "短期快钱",
                    priceText = "+¥1,800 (口碑暗伤)",
                    roastNote = "账面多出千把块，熟客群里少了半数冒泡。",
                    scarId = "SCAR_PREFAB_SHORTCUT",
                    effects = { cash = 1800, regulars = -8, rep = -6 },
                },
            },
        },
        [2018] = {
            title = "2018 黑天鹅 · 恶意剪辑塌房",
            chapterTag = "2018 · 黑天鹅大考",
            location = "南门夜市镜头前",
            timeTag = "2018 年夏夜 · 热搜风暴",
            npcId = "a_qi",
            beats = {
                {
                    speakerId = "a_qi",
                    speakerName = "阿柒",
                    portraitKey = "npc_a_qi",
                    mood = "shock",
                    side = "right",
                    text = "糟了！竞品找水军把你拒签那天掐头去尾剪成“摆架子宰客”，点赞破十万了！",
                    voiceTags = { youth = "开直播一镜到底把真相摊开！", calc = "黄金四小时内必须反转叙事。", ghost = "互联网记忆短，但别怂。" },
                },
                {
                    speakerId = "a_qi",
                    speakerName = "阿柒",
                    portraitKey = "npc_a_qi",
                    mood = "serious",
                    side = "right",
                    text = "MCN 说花钱撤热搜顺便签贴牌，或者今晚咱们架起三脚架公开后厨直播！",
                },
            },
            choices = {
                {
                    id = "bs2018_open_live",
                    title = "架机位一镜到底直播亮后厨账本",
                    subtitle = "用最笨也最硬的透明打法直面质疑",
                    riskTag = "硬核翻盘",
                    priceText = "全网真香 · 声望 +14",
                    roastNote = "黑粉来找茬，结果看饿了顺手下了两单。",
                    effects = { rep = 14, regulars = 12, stamina = -12 },
                },
                {
                    id = "bs2018_pay_mcn",
                    title = "花钱公关删帖并签短期预制贴牌",
                    subtitle = "迅速平息风波并回血，但交出品质底线",
                    riskTag = "流量妥协",
                    priceText = "+¥4,500 (留预制伤疤)",
                    roastNote = "热搜是撤了，铁板却多了一股流水线味。",
                    scarId = "SCAR_PREFAB_SHORTCUT",
                    effects = { cash = 4500, rep = -8 },
                },
            },
        },
        [2020] = {
            title = "2020 黑天鹅 · 四十天零堂食",
            chapterTag = "2020 · 黑天鹅大考",
            location = "空荡荡的南门雨夜",
            timeTag = "2020 年春 · 封控静默",
            npcId = "lao_chen",
            beats = {
                {
                    speakerId = "lao_chen",
                    speakerName = "老陈",
                    portraitKey = "npc_lao_chen",
                    mood = "serious",
                    side = "left",
                    text = "街区连续四十天零堂食，商户群天天有人转让。社区急缺平价热食保供点。",
                    voiceTags = { youth = "再难也不能趁火打劫！", calc = "把房租和人工现金流重新排表。", ghost = "熬过这关的人，后面都硬气。" },
                },
                {
                    speakerId = "chen_xiaoman",
                    speakerName = "陈小满",
                    portraitKey = "npc_chen_xiaoman",
                    mood = "sad",
                    side = "right",
                    text = "账上现金只够撑两个月。要不要停发伙伴工资保公司，还是咱们咬牙平价接龙？",
                },
            },
            choices = {
                {
                    id = "bs2020_fair_supply",
                    title = "咬牙平价社区保供，一分不欠伙伴工资",
                    subtitle = "硬扛现金流压力，换整条街与伙伴的生死信任",
                    riskTag = "同舟共济",
                    priceText = "硬扛 ¥3,000 / 信任满格",
                    roastNote = "账上差点见底，老街坊却记了你整整十年。",
                    memoryTag = "MEM_2020_FAIR_SUPPLY",
                    effects = { cash = -3000, rep = 16, regulars = 14 },
                    trustDelta = { chen_xiaoman = 14, lao_chen = 14 },
                },
                {
                    id = "bs2020_squeeze_freeze",
                    title = "全员降薪缓发并上调保供单价自救",
                    subtitle = "优先保住公司余额，但埋下内部裂痕引信",
                    riskTag = "冷酷断腕",
                    priceText = "+¥5,000 (犹大风险激增)",
                    roastNote = "保住了现金流，却把最信任你的人逼进墙角。",
                    scarId = "SCAR_SQUEEZE_PARTNER",
                    memoryTag = "MEM_2020_CUT_COST",
                    effects = { cash = 5000, rep = -12 },
                    trustDelta = { chen_xiaoman = -18, lao_chen = -10 },
                },
            },
        },
        [2023] = {
            title = "2023 黑天鹅 · 生成式 AI 席卷",
            chapterTag = "2023 · 黑天鹅大考",
            location = "孵化楼 101 与南门街口",
            timeTag = "2023 年春 · 算力海啸",
            npcId = "zhou_zijie",
            beats = {
                {
                    speakerId = "zhou_zijie",
                    speakerName = "周子杰",
                    portraitKey = "npc_zhou_zijie",
                    mood = "shock",
                    side = "left",
                    text = "一夜之间竞品全换上大模型客服和自动代码生成，咱们原本半个月的活被压成两天。",
                    voiceTags = { youth = "太酷了，全员升级外挂一起冲！", calc = "要么用 AI 降本，要么被降维淘汰。", ghost = "这波浪比 2015 猛十倍。" },
                },
                {
                    speakerId = "gu_mingchuan",
                    speakerName = "顾明川",
                    portraitKey = "npc_gu_mingchuan",
                    mood = "calm",
                    side = "right",
                    text = "算力重构了一切估值逻辑。你可以给伙伴配外挂，也可以干脆裁成极致一人公司。",
                },
            },
            choices = {
                {
                    id = "bs2023_copilot_team",
                    title = "全员配齐 AI 副驾，人机共生升维",
                    subtitle = "用工具放大老搭档创造力，守住滚烫团队魂",
                    riskTag = "人机共生",
                    priceText = "PMF +15 / 信任 +12",
                    roastNote = "让 AI 干杂活，把滚烫的决策留给活人。",
                    memoryTag = "MEM_2023_AI_HUMAN",
                    effects = { pmf = 15, rep = 10, tech = 6 },
                    trustDelta = { zhou_zijie = 12, chen_xiaoman = 10 },
                },
                {
                    id = "bs2023_cold_auto",
                    title = "全线无人化托管，极限压缩人力与情感成本",
                    subtitle = "利润与效率拉满，但连深夜消息都交给机器",
                    riskTag = "极致算力",
                    priceText = "+¥12,000 / 冰冷高效",
                    roastNote = "利润表美得像艺术品，工位安静得像机房。",
                    memoryTag = "MEM_2023_AI_COLD",
                    effects = { cash = 12000, pmf = 10, tech = 8 },
                    trustDelta = { zhou_zijie = -8, su_nian = -6 },
                },
            },
        },
    }

    local fb = fallbacks[bucket] or fallbacks[2015]
    local spec = {
        id = sceneId,
        kind = "black_swan",
        npcId = fb.npcId,
        eraYear = bucket,
        blackSwanYear = bucket,
        eraCardKey = NarrativeTheaterService.GetEraCardKey(bucket),
        chapterTag = fb.chapterTag,
        title = fb.title,
        location = fb.location,
        timeTag = fb.timeTag,
        atmosphere = (bucket == 2020) and "cold_rain" or "warm_dusk",
        callbackBadges = {},
        beats = fb.beats,
        choicePrompt = "黑天鹅已然落地，做出你的破局抉择：",
        choices = fb.choices,
        fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
    }
    return enrichTheaterVoices(state, spec) or spec
end

--- Sprint 2A：构建铁板「以做代说」极简触发剧场（SCENE_DEED_2015_LINMO_EGG / SCENE_DEED_2020_LU_SPICY）
---@param state table|nil
---@param deedId "linmo_free_egg"|"lu_extra_spicy"|string
---@return table|nil SceneTheaterSpec
function NarrativeTheaterService.BuildSilentDeedScene(state, deedId)
    local idMap = {
        linmo_free_egg = "SCENE_DEED_2015_LINMO_EGG",
        lu_extra_spicy = "SCENE_DEED_2020_LU_SPICY",
    }
    local sceneId = idMap[deedId] or deedId
    local authored = findStorySceneById(sceneId)
    if type(authored) == "table" then
        local spec = deepCopy(authored)
        spec.id = spec.id or sceneId
        spec.kind = spec.kind or "event"
        spec.eraYear = math.floor(GameState.SafeNum(spec.eraYear, type(state) == "table" and state.year or 2015))
        spec.eraCardKey = spec.eraCardKey or NarrativeTheaterService.GetEraCardKey(spec.eraYear)
        spec.fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state)
        return enrichTheaterVoices(state, spec) or spec
    end

    if sceneId == "SCENE_DEED_2015_LINMO_EGG" then
        local spec = {
            id = "SCENE_DEED_2015_LINMO_EGG",
            kind = "event",
            npcId = "lin_mo",
            eraYear = 2015,
            eraCardKey = NarrativeTheaterService.GetEraCardKey(2015),
            chapterTag = "2015 · 以做代说",
            title = "暴雨夜多打的那颗蛋",
            location = "南门夜市铁板摊前",
            timeTag = "2015 年暴雨夜 · 22:40",
            atmosphere = "cold_rain",
            callbackBadges = {},
            beats = {
                {
                    speakerId = "lin_mo",
                    speakerName = "林默",
                    portraitKey = "npc_lin_mo",
                    mood = "sad",
                    side = "right",
                    text = "老板，我只要原味不加蛋……手机余额就剩十一块四了。",
                    voiceTags = { youth = "多磕一颗蛋又不会破产！", calc = "成本四块，但今晚值回一辈子。", ghost = "这孩子后来救过很多人。" },
                },
                {
                    speakerId = "lin_mo",
                    speakerName = "林默",
                    portraitKey = "npc_lin_mo",
                    mood = "warm",
                    side = "right",
                    text = "你没说话，顺手多打一颗双黄蛋递过去挥挥手。他低头猛咬一口，雨声盖住了抽泣。",
                },
            },
            choicePrompt = "林默红着眼眶把塑料袋抱在怀里：",
            choices = {
                {
                    id = "deed_linmo_ack",
                    title = "挥挥铁铲：趁热吃，明早还接着干",
                    subtitle = "不点破他的狼狈，留足成年人的体面",
                    riskTag = "烟火微光",
                    effects = { mood = 6, rep = 4 },
                    trustDelta = { lin_mo = 8 },
                },
            },
            fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
        }
        return enrichTheaterVoices(state, spec) or spec
    elseif sceneId == "SCENE_DEED_2020_LU_SPICY" then
        local spec = {
            id = "SCENE_DEED_2020_LU_SPICY",
            kind = "event",
            npcId = "lu_zhiyuan",
            eraYear = 2020,
            eraCardKey = NarrativeTheaterService.GetEraCardKey(2020),
            chapterTag = "2020 · 以做代说",
            title = "两勺暴辣的体面",
            location = "南门夜市铁板摊前",
            timeTag = "2020 年深夜 · 街灯下",
            atmosphere = "warm_dusk",
            callbackBadges = {},
            beats = {
                {
                    speakerId = "lu_zhiyuan",
                    speakerName = "陆志远",
                    portraitKey = "npc_lu_zhiyuan",
                    mood = "sad",
                    side = "right",
                    text = "刚办完 35 岁优化离职，西装还没脱。你二话不说狠刷了两勺暴辣酱递过去。",
                    voiceTags = { youth = "辣出眼泪，就没人看出你在哭！", calc = "留住这份人情，未来是大助力。", ghost = "体面从来不是靠嘴安慰的。" },
                },
                {
                    speakerId = "lu_zhiyuan",
                    speakerName = "陆志远",
                    portraitKey = "npc_lu_zhiyuan",
                    mood = "warm",
                    side = "right",
                    text = "他一边猛擦眼泪一边嘴硬：“老板你这辣椒太呛。”临走把海外渠道名片压在碗底。",
                },
            },
            choicePrompt = "陆志远抹干眼角站起身：",
            choices = {
                {
                    id = "deed_lu_ack",
                    title = "收下名片：下次再来，头碗算我的",
                    subtitle = "大厂长衫脱下了，江湖义气留住了",
                    riskTag = "江湖体面",
                    effects = { network = 6, mood = 4 },
                    trustDelta = { lu_zhiyuan = 10 },
                },
            },
            fastStoryMode = NarrativeTheaterService.IsFastStoryMode(state),
        }
        return enrichTheaterVoices(state, spec) or spec
    end
    return nil
end

return NarrativeTheaterService
