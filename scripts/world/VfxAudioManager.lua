-- ============================================================================
-- scripts/world/VfxAudioManager.lua
-- 1. CascadeParticleSystem 5 套 3D 特效（铁板炊烟、翻面油花、金币爆发、升级星环、阵雨）
-- 2. 多层次年代音频引擎：
--    - 优先加载 assets/audio/bgm/* 与 assets/audio/sfx/*（.ogg > .mp3 > .wav 自动探测）
--    - 内置升级版多和声 SoundSynth 兜底，无论外部资产或 --nosound 环境均零报错
--    - 4 首年代无缝循环 BGM 平滑淡入淡出（SetEraBgm）、15 秒烟火 Fever 提速增益、
--      3 键烹饪与五声音阶连击音效（PlayCookingSfx）、界面/合同拟物音效（PlayUiSfx）
-- 3. 打击感 Juice：微顿帧（TriggerHitstop / ConsumeHitstop）与镜头震动（TriggerScreenShake）
-- ============================================================================

local GameConfig = require("config.GameConfig")

---@class OneShotPoolSlot
---@field node Node
---@field inst CascadeParticleSystemInstance
---@field disableAt number
---@field ttl number

---@class VfxAudioManagerInstance
---@field scene_ Scene
---@field cameraNode_ Node|nil
---@field templates_ table<string, CascadeParticleSystem|nil>
---@field oneShotPools_ table<string, { slots: OneShotPoolSlot[], cursor: integer }>
---@field prewarmNode_ Node|nil
---@field prewarmInsts_ CascadeParticleSystemInstance[]
---@field prewarmFrames_ integer
---@field playerSmokeNode_ Node|nil
---@field playerSmokeInst_ CascadeParticleSystemInstance|nil
---@field meijieSmokeNode_ Node|nil
---@field meijieSmokeInst_ CascadeParticleSystemInstance|nil
---@field rainAnchorNode_ Node|nil
---@field rainInst_ CascadeParticleSystemInstance|nil
---@field rainActive_ boolean
---@field rainLoop_ SoundPlayerLoop|nil
---@field sizzleLoop_ SoundPlayerLoop|nil
---@field sizzleLoopActive_ boolean
---@field bgmLoop_ SoundPlayerLoop|nil
---@field currentBgmKey_ string|nil
---@field currentEraYear_ integer
---@field feverActive_ boolean
---@field bgmBaseGain_ number
---@field soundReady_ boolean
---@field soundPlayer_ table|nil
---@field registeredSounds_ table<string, boolean>
---@field pendingDwpSpecs_ AudioCueSpec[]
---@field dwpPollTimer_ number
---@field dwpElapsed_ number
---@field hitstopRemaining_ number
---@field shakeIntensity_ number
---@field shakeDuration_ number
---@field shakeRemaining_ number
---@field shakeOffset_ Vector3
---@field shakeHandler_ (fun(intensity: number, sec: number))|nil
---@field elapsed_ number
local VfxAudioManagerInstance = {}
VfxAudioManagerInstance.__index = VfxAudioManagerInstance

local RAIN_ANCHOR_HEIGHT = 6.5
local DEFAULT_BGM_GAIN = 0.42

local PARTICLE_MATERIAL_PATHS = {
    "Effects/Materials/SparkAdd.material",
    "Effects/Materials/SmokeAlpha.material",
    "Effects/Materials/RainStreak.material",
}

local ONESHOT_POOL_SPECS = {
    { key = "GrillSizzle", count = 3, ttl = 1.0 },
    { key = "CoinBurst", count = 3, ttl = 1.2 },
    { key = "BuildUpgrade", count = 2, ttl = 1.5 },
}

-- 音频资源探测顺序：可选覆盖（.ogg / .mp3）优先查 cache:Exists，随包 20 个 .wav 走 DWP 白名单直载
local OPTIONAL_AUDIO_EXTENSIONS = { ".ogg", ".mp3" }

-- 已确认随包发布的 20 个本地 WAV 资产白名单（跳过 cache:Exists 以便 UrhoX DWP 按需下载直接生效）
---@type table<string, boolean>
local BUNDLED_WAV_PATHS = {
    ["audio/bgm/bgm_2015.wav"] = true,
    ["audio/bgm/bgm_2018.wav"] = true,
    ["audio/bgm/bgm_2020.wav"] = true,
    ["audio/bgm/bgm_2023.wav"] = true,
    ["audio/sfx/sfx_griddle_sizzle.wav"] = true,
    ["audio/sfx/sfx_egg_crack.wav"] = true,
    ["audio/sfx/sfx_sauce_brush.wav"] = true,
    ["audio/sfx/sfx_spatula_flip.wav"] = true,
    ["audio/sfx/sfx_combo_1.wav"] = true,
    ["audio/sfx/sfx_combo_2.wav"] = true,
    ["audio/sfx/sfx_combo_3.wav"] = true,
    ["audio/sfx/sfx_combo_4.wav"] = true,
    ["audio/sfx/sfx_combo_5.wav"] = true,
    ["audio/sfx/sfx_pay_chime.wav"] = true,
    ["audio/sfx/sfx_wax_seal.wav"] = true,
    ["audio/sfx/sfx_red_strike.wav"] = true,
    ["audio/sfx/sfx_rain_night.wav"] = true,
    ["audio/sfx/sfx_fever_burst.wav"] = true,
    ["audio/sfx/sfx_era_rewind.wav"] = true,
    ["audio/sfx/sfx_ui_tick.wav"] = true,
}

-- 五声音阶连击兜底频率（C5, D5, E5, G5, C6）
local PENTATONIC_FREQS = { 523.25, 587.33, 659.25, 783.99, 1046.50 }

---@class AudioCueSpec
---@field key string
---@field basePath string
---@field bus string
---@field synth string
---@field max? integer
---@field priority? number
---@field gain? number
---@field pitchJitter? number
---@field gainJitter? number
---@field nearDistance? number
---@field rolloff? number
---@field loop? boolean

---@type AudioCueSpec[]
local AUDIO_CUE_SPECS = {
    -- 4 首分年代循环 BGM
    { key = "bgm_2015", basePath = "audio/bgm/bgm_2015", bus = "Music", synth = "bgm_2015_loop", max = 1, priority = 10, gain = 1.0, pitchJitter = 0.0, gainJitter = 0.0, loop = true },
    { key = "bgm_2018", basePath = "audio/bgm/bgm_2018", bus = "Music", synth = "bgm_2018_loop", max = 1, priority = 10, gain = 1.0, pitchJitter = 0.0, gainJitter = 0.0, loop = true },
    { key = "bgm_2020", basePath = "audio/bgm/bgm_2020", bus = "Music", synth = "bgm_2020_loop", max = 1, priority = 10, gain = 1.0, pitchJitter = 0.0, gainJitter = 0.0, loop = true },
    { key = "bgm_2023", basePath = "audio/bgm/bgm_2023", bus = "Music", synth = "bgm_2023_loop", max = 1, priority = 10, gain = 1.0, pitchJitter = 0.0, gainJitter = 0.0, loop = true },

    -- 烹饪与铁板核心 SFX
    { key = "griddle_sizzle", basePath = "audio/sfx/sfx_griddle_sizzle", bus = "Ambient", synth = "grill_sizzle_loop", max = 2, priority = 4, gain = 0.45, pitchJitter = 0.0, gainJitter = 0.0, nearDistance = 4.5, rolloff = 0.8, loop = true },
    { key = "grill_sizzle", basePath = "audio/sfx/sfx_spatula_flip", bus = "World", synth = "grill_sizzle", max = 3, priority = 5, gain = 0.68, nearDistance = 4.5, rolloff = 0.8 },
    { key = "egg_crack", basePath = "audio/sfx/sfx_egg_crack", bus = "Near", synth = "egg_crack", max = 3, priority = 7, gain = 0.78, pitchJitter = 0.04 },
    { key = "sauce_brush", basePath = "audio/sfx/sfx_sauce_brush", bus = "Near", synth = "sauce_brush", max = 3, priority = 7, gain = 0.72, pitchJitter = 0.05 },
    { key = "spatula_flip", basePath = "audio/sfx/sfx_spatula_flip", bus = "Near", synth = "spatula_flip", max = 3, priority = 8, gain = 0.82, pitchJitter = 0.03 },
    { key = "combo_1", basePath = "audio/sfx/sfx_combo_1", bus = "Near", synth = "combo_1", max = 3, priority = 8, gain = 0.76, pitchJitter = 0.01 },
    { key = "combo_2", basePath = "audio/sfx/sfx_combo_2", bus = "Near", synth = "combo_2", max = 3, priority = 8, gain = 0.78, pitchJitter = 0.01 },
    { key = "combo_3", basePath = "audio/sfx/sfx_combo_3", bus = "Near", synth = "combo_3", max = 3, priority = 9, gain = 0.82, pitchJitter = 0.01 },
    { key = "combo_4", basePath = "audio/sfx/sfx_combo_4", bus = "Near", synth = "combo_4", max = 3, priority = 9, gain = 0.84, pitchJitter = 0.01 },
    { key = "combo_5", basePath = "audio/sfx/sfx_combo_5", bus = "Near", synth = "combo_5", max = 3, priority = 9, gain = 0.88, pitchJitter = 0.01 },

    -- 收款、界面、拟物合同、Fever 与雨夜环境音
    { key = "pay_chime", basePath = "audio/sfx/sfx_pay_chime", bus = "Near", synth = "coin_ding", max = 4, priority = 8, gain = 0.78, pitchJitter = 0.015 },
    { key = "coin_ding", basePath = "audio/sfx/sfx_pay_chime", bus = "Near", synth = "coin_ding", max = 4, priority = 8, gain = 0.76, pitchJitter = 0.015 },
    { key = "wax_seal", basePath = "audio/sfx/sfx_wax_seal", bus = "Near", synth = "wax_seal", max = 2, priority = 9, gain = 0.88, pitchJitter = 0.02 },
    { key = "red_strike", basePath = "audio/sfx/sfx_red_strike", bus = "Near", synth = "red_strike", max = 3, priority = 7, gain = 0.72, pitchJitter = 0.04 },
    { key = "rain_loop", basePath = "audio/sfx/sfx_rain_night", bus = "Ambient", synth = "rain_loop", max = 1, priority = 6, gain = 0.36, pitchJitter = 0.0, gainJitter = 0.0, loop = true },
    { key = "fever_burst", basePath = "audio/sfx/sfx_fever_burst", bus = "Near", synth = "fever_burst", max = 2, priority = 10, gain = 0.90, pitchJitter = 0.0 },
    { key = "era_rewind", basePath = "audio/sfx/sfx_era_rewind", bus = "Near", synth = "era_rewind", max = 1, priority = 10, gain = 0.84, pitchJitter = 0.0 },
    { key = "ui_tick", basePath = "audio/sfx/sfx_ui_tick", bus = "Near", synth = "ui_click", max = 4, priority = 4, gain = 0.50, pitchJitter = 0.03 },
    { key = "ui_click", basePath = "audio/sfx/sfx_ui_tick", bus = "Near", synth = "ui_click", max = 4, priority = 4, gain = 0.48, pitchJitter = 0.03 },
    { key = "build_upgrade", basePath = "audio/sfx/sfx_fever_burst", bus = "Near", synth = "build_upgrade", max = 2, priority = 9, gain = 0.82, pitchJitter = 0.01 },
    { key = "quest_complete", basePath = "audio/sfx/sfx_combo_5", bus = "Near", synth = "quest_complete", max = 2, priority = 9, gain = 0.80, pitchJitter = 0.01 },
}

---@class VfxAudioManager
local VfxAudioManager = {}

---@type boolean
local synthRecipesRegistered_ = false

--- 按 .ogg > .mp3 > .wav 优先顺序加载音频资源：
---   - 可选 .ogg / .mp3 覆盖层先查 cache:Exists 避免缺资源报错
---   - 白名单内随包 20 个 .wav 跳过 cache:Exists 直调 cache:GetResource("Sound", path)，兼容 UrhoX DWP 按需下载
---@param basePathNoExt string
---@return Sound|nil
local function tryLoadSoundAsset(basePathNoExt)
    if cache == nil or type(basePathNoExt) ~= "string" or basePathNoExt == "" then
        return nil
    end
    -- 1. 优先探测可选 .ogg / .mp3 高压缩覆盖文件
    for _, ext in ipairs(OPTIONAL_AUDIO_EXTENSIONS) do
        local fullPath = basePathNoExt .. ext
        local okExists, exists = pcall(function()
            return cache:Exists(fullPath) == true
        end)
        if okExists and exists then
            local okRes, snd = pcall(function()
                return cache:GetResource("Sound", fullPath)
            end)
            if okRes and snd ~= nil then
                return snd --[[@as Sound]]
            end
        end
    end
    -- 2. 加载随包 .wav（白名单跳过 cache:Exists 兼容 DWP loopback_manifest；非白名单仍先查 Exists）
    local wavPath = basePathNoExt .. ".wav"
    if BUNDLED_WAV_PATHS[wavPath] then
        local okRes, snd = pcall(function()
            return cache:GetResource("Sound", wavPath)
        end)
        if okRes and snd ~= nil then
            return snd --[[@as Sound]]
        end
        return nil
    end
    local okExists, exists = pcall(function()
        return cache:Exists(wavPath) == true
    end)
    if okExists and exists then
        local okRes, snd = pcall(function()
            return cache:GetResource("Sound", wavPath)
        end)
        if okRes and snd ~= nil then
            return snd --[[@as Sound]]
        end
    end
    return nil
end

--- 安全定义单条 SoundSynth 兜底配方（避免重复注册报错）
---@param SoundSynth table
---@param name string
---@param def table
local function safeDefineSynth(SoundSynth, name, def)
    local okHas, exists = pcall(SoundSynth.Has, name)
    if okHas and exists then
        return
    end
    pcall(SoundSynth.Define, name, def)
end

--- 注册多和声乐器感 SoundSynth 兜底配方（外部 WAV 缺失时自动无缝兜底）
---@param SoundSynth table
local function registerCustomSynthRecipes(SoundSynth)
    if synthRecipesRegistered_ then
        return
    end
    synthRecipesRegistered_ = true

    -- 1. 铁板滋滋短声 & 连续油声循环
    safeDefineSynth(SoundSynth, "grill_sizzle", {
        sampleRate = 22050,
        variants = 2,
        peak = 0.58,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.36)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.34, 0.14, { highpass = 2300, lowpass = 7800, attack = 0.015 }), 0.0, 0.85)
            out:Mix(T.Grains(ctx.sampleRate, ctx.rng, 0.28, 12, { highpass = 3200, minLength = 0.002, maxLength = 0.006 }), 0.02, 0.45)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "grill_sizzle_loop", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.42,
        loop = true,
        build = function(ctx)
            local T = ctx.toolbox
            return T.NoiseLoop(ctx.sampleRate, 2.2, ctx.rng, function(buf)
                T.Filter(buf, { highpass = 2200, lowpass = 7400 })
            end, 0.35)
        end,
    })

    -- 2. 敲蛋 / 刷酱 / 铁铲翻面
    safeDefineSynth(SoundSynth, "egg_crack", {
        sampleRate = 22050,
        variants = 2,
        peak = 0.72,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.32)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.06, 0.016, { bandpass = 3200, q = 1.8 }), 0.0, 0.95)
            out:Mix(T.Chirp(ctx.sampleRate, 0.075, 420.0, 165.0), 0.05, 0.55)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.22, 0.09, { highpass = 2500, lowpass = 7400 }), 0.08, 0.48)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "sauce_brush", {
        sampleRate = 22050,
        variants = 2,
        peak = 0.68,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.36)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.24, 0.11, { bandpass = 1650, q = 1.2, attack = 0.03 }), 0.0, 0.85)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.22, 0.10, { bandpass = 3000, q = 1.4, attack = 0.03 }), 0.10, 0.60)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "spatula_flip", {
        sampleRate = 22050,
        variants = 2,
        peak = 0.78,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.36)
            out:Mix(T.Modes(ctx.sampleRate, 0.18, {
                { 1680.0, 0.055, 0.65 },
                { 2740.0, 0.042, 0.45 },
                { 4320.0, 0.030, 0.30 },
            }, ctx.rng), 0.0, 0.85)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.24, 0.09, { highpass = 2400, lowpass = 7200, attack = 0.02 }), 0.08, 0.52)
            return out
        end,
    })

    -- 3. 5 阶大调五声音阶连击铃音（C5 - D5 - E5 - G5 - C6）
    for idx, freq in ipairs(PENTATONIC_FREQS) do
        local f = freq
        local lv = idx
        safeDefineSynth(SoundSynth, "combo_" .. tostring(lv), {
            sampleRate = 22050,
            variants = 1,
            peak = 0.76,
            build = function(ctx)
                local T = ctx.toolbox
                local dur = 0.38 + lv * 0.025
                local out = T.Bell(ctx.sampleRate, f, dur)
                if lv >= 4 then
                    out:Mix(T.Bell(ctx.sampleRate, f * 1.5, 0.26), 0.06, 0.40)
                end
                return out
            end,
        })
    end

    -- 4. 暖双音扫码收款叮咚（E5 -> A5 谐波铃声）
    safeDefineSynth(SoundSynth, "coin_ding", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.74,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.48)
            out:Mix(T.Bell(ctx.sampleRate, 659.25, 0.30), 0.0, 0.85)
            out:Mix(T.Bell(ctx.sampleRate, 880.00, 0.35), 0.115, 1.0)
            return out
        end,
    })

    -- 5. 火漆重锤 / 纸面红杠 / 烟火 Fever / 磁带倒带 / 建造 / 任务完成
    safeDefineSynth(SoundSynth, "wax_seal", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.84,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.44)
            out:Mix(T.Thump(ctx.sampleRate, 0.32, 155.0, 44.0, 0.038, 0.11), 0.0, 1.0)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.12, 0.04, { lowpass = 1100 }), 0.01, 0.45)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "red_strike", {
        sampleRate = 22050,
        variants = 2,
        peak = 0.68,
        build = function(ctx)
            local T = ctx.toolbox
            return T.Burst(ctx.sampleRate, ctx.rng, 0.30, 0.13, { bandpass = 2300, q = 1.4, attack = 0.02 })
        end,
    })

    safeDefineSynth(SoundSynth, "fever_burst", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.82,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.72)
            out:Mix(T.Burst(ctx.sampleRate, ctx.rng, 0.60, 0.25, { highpass = 300, lowpass = 2800, attack = 0.08 }), 0.0, 0.35)
            out:Mix(T.Bell(ctx.sampleRate, 523.25, 0.34), 0.0, 0.75)
            out:Mix(T.Bell(ctx.sampleRate, 659.25, 0.34), 0.08, 0.82)
            out:Mix(T.Bell(ctx.sampleRate, 783.99, 0.36), 0.16, 0.90)
            out:Mix(T.Bell(ctx.sampleRate, 1046.50, 0.46), 0.24, 1.0)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "era_rewind", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.74,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.78)
            out:Mix(T.Chirp(ctx.sampleRate, 0.45, 340.0, 1480.0), 0.0, 0.48)
            out:Mix(T.Bell(ctx.sampleRate, 523.25, 0.38), 0.38, 0.72)
            out:Mix(T.Bell(ctx.sampleRate, 659.25, 0.38), 0.40, 0.60)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "build_upgrade", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.76,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.54)
            out:Mix(T.Bell(ctx.sampleRate, 523.25, 0.28), 0.0, 0.75)
            out:Mix(T.Bell(ctx.sampleRate, 659.25, 0.30), 0.11, 0.85)
            out:Mix(T.Bell(ctx.sampleRate, 1046.50, 0.36), 0.22, 1.0)
            return out
        end,
    })

    safeDefineSynth(SoundSynth, "quest_complete", {
        sampleRate = 22050,
        variants = 1,
        peak = 0.74,
        build = function(ctx)
            local T = ctx.toolbox
            local out = AudioBuffer(ctx.sampleRate, 0.48)
            out:Mix(T.Bell(ctx.sampleRate, 783.99, 0.28), 0.0, 0.82)
            out:Mix(T.Bell(ctx.sampleRate, 1046.50, 0.36), 0.12, 1.0)
            return out
        end,
    })

    -- 6. 4 套柔和和弦循环年代 BGM 兜底（仅在外部音频缺失时惰性合成）
    local bgmChords = {
        { name = "bgm_2015_loop", notes = { 60, 64, 67, 72 } },
        { name = "bgm_2018_loop", notes = { 65, 69, 72, 76 } },
        { name = "bgm_2020_loop", notes = { 57, 60, 64, 71 } },
        { name = "bgm_2023_loop", notes = { 62, 65, 69, 72 } },
    }
    for _, spec in ipairs(bgmChords) do
        local s = spec
        safeDefineSynth(SoundSynth, s.name, {
            sampleRate = 22050,
            variants = 1,
            peak = 0.45,
            loop = true,
            build = function(ctx)
                local T = ctx.toolbox
                local sr = ctx.sampleRate
                local loopSec = 4.0
                local out = AudioBuffer(sr, loopSec)
                for idx, midiNote in ipairs(s.notes) do
                    local f = T.LoopFrequency(T.Hz(midiNote), loopSec)
                    out:Mix(T.PadVoice(sr, f, 2.8, 0.5, 1.2, 0.004, ctx.rng), 0.0, 0.22)
                    out:Mix(T.Bell(sr, T.Hz(midiNote + 12), 0.85), (idx - 1) * 0.95, 0.20)
                end
                out:Biquad(BIQUAD_LOWPASS, 1900.0, 0.707)
                return out
            end,
        })
    end
end

--- 根据年份映射 4 首年代 BGM 键名
---@param year integer|nil
---@return string
local function resolveEraBgmKey(year)
    local y = math.floor(tonumber(year) or 2015)
    if y >= 2023 then
        return "bgm_2023"
    elseif y >= 2020 then
        return "bgm_2020"
    elseif y >= 2018 then
        return "bgm_2018"
    end
    return "bgm_2015"
end

--- 安全加载单份 CascadeParticleSystem 模板
---@param path string
---@return CascadeParticleSystem|nil
local function loadParticleTemplate(path)
    if type(path) ~= "string" or path == "" then
        return nil
    end
    local ok, res = pcall(function()
        return cache:GetResource("CascadeParticleSystem", path)
    end)
    if ok and res ~= nil then
        return res --[[@as CascadeParticleSystem]]
    end
    print("[VfxAudioManager] Particle template missing or invalid: " .. path)
    return nil
end

--- 创建 3D 粒子、多层次年代音频与打击感 Juice 管理器
---@param scene Scene
---@param cameraNode? Node
---@return VfxAudioManagerInstance
function VfxAudioManager.Create(scene, cameraNode)
    local self = setmetatable({}, VfxAudioManagerInstance)
    self.scene_ = scene
    self.cameraNode_ = cameraNode
    self.templates_ = {}
    self.oneShotPools_ = {}
    self.prewarmNode_ = nil
    self.prewarmInsts_ = {}
    self.prewarmFrames_ = 0
    self.rainActive_ = false
    self.rainLoop_ = nil
    self.sizzleLoop_ = nil
    self.sizzleLoopActive_ = false
    self.bgmLoop_ = nil
    self.currentBgmKey_ = nil
    self.currentEraYear_ = 2015
    self.feverActive_ = false
    self.bgmBaseGain_ = DEFAULT_BGM_GAIN
    self.soundReady_ = false
    self.soundPlayer_ = nil
    self.registeredSounds_ = {}
    self.pendingDwpSpecs_ = {}
    self.dwpPollTimer_ = 0.0
    self.dwpElapsed_ = 0.0
    self.hitstopRemaining_ = 0.0
    self.shakeIntensity_ = 0.0
    self.shakeDuration_ = 0.0
    self.shakeRemaining_ = 0.0
    self.shakeOffset_ = Vector3.ZERO
    self.shakeHandler_ = nil
    self.elapsed_ = 0.0

    -- 预加载全部 3 份粒子材质与 5 套 CascadeParticle 模板
    for _, matPath in ipairs(PARTICLE_MATERIAL_PATHS) do
        pcall(function()
            cache:GetResource("Material", matPath)
        end)
    end
    for key, path in pairs(GameConfig.EFFECTS) do
        self.templates_[key] = loadParticleTemplate(path)
    end

    -- 阵雨跟随锚点（高度压低至 6.5m，初始化完立刻 SetDeepEnabled(false)，晴天绝不留在 Octree 拦截射线！）
    self.rainAnchorNode_ = scene:CreateChild("RainAnchor")
    self.rainAnchorNode_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.rainAnchorNode_.position = Vector3(-16.0, RAIN_ANCHOR_HEIGHT, 3.0)
    local rainTpl = self.templates_.SummerRain
    if rainTpl ~= nil and CascadeParticle ~= nil then
        local ok, inst = pcall(function()
            return CascadeParticle.SpawnEmitterAttached(
                rainTpl,
                self.rainAnchorNode_,
                Vector3.ZERO,
                Quaternion.IDENTITY,
                Vector3.ONE,
                false,
                CASCADE_POOL_NONE,
                false
            )
        end)
        if ok and inst ~= nil then
            self.rainInst_ = inst
        end
    end
    self.rainAnchorNode_:SetDeepEnabled(false)

    -- 预分配常驻一次性粒子对象池
    for _, spec in ipairs(ONESHOT_POOL_SPECS) do
        local tpl = self.templates_[spec.key]
        local slots = {}
        if tpl ~= nil and CascadeParticle ~= nil then
            for idx = 1, spec.count do
                local n = scene:CreateChild("VfxPool_" .. spec.key .. "_" .. tostring(idx))
                n:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
                n.position = Vector3(0.0, -40.0, 0.0)
                local ok, inst = pcall(function()
                    return CascadeParticle.SpawnEmitterAttached(
                        tpl,
                        n,
                        Vector3.ZERO,
                        Quaternion.IDENTITY,
                        Vector3.ONE,
                        false,
                        CASCADE_POOL_NONE,
                        false
                    )
                end)
                if ok and inst ~= nil then
                    n:SetDeepEnabled(false)
                    table.insert(slots, {
                        node = n,
                        inst = inst,
                        disableAt = 0.0,
                        ttl = spec.ttl,
                    })
                else
                    n:Remove()
                end
            end
        end
        self.oneShotPools_[spec.key] = { slots = slots, cursor = 0 }
    end

    -- 启动阶段视锥内微缩预热全部 5 套粒子 Shader 管线（2 帧后自动移除）
    if CascadeParticle ~= nil then
        local prewarmRoot = scene:CreateChild("VfxShaderPrewarm")
        prewarmRoot:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        prewarmRoot.position = Vector3(-3.8, 0.05, -24.5)
        prewarmRoot.scale = Vector3(0.01, 0.01, 0.01)
        self.prewarmNode_ = prewarmRoot
        for _, key in ipairs({ "GrillSmoke", "GrillSizzle", "CoinBurst", "BuildUpgrade", "SummerRain" }) do
            local tpl = self.templates_[key]
            if tpl ~= nil then
                local ok, inst = pcall(function()
                    return CascadeParticle.SpawnEmitterAttached(
                        tpl,
                        prewarmRoot,
                        Vector3.ZERO,
                        Quaternion.IDENTITY,
                        Vector3.ONE,
                        false,
                        CASCADE_POOL_NONE,
                        true
                    )
                end)
                if ok and inst ~= nil then
                    table.insert(self.prewarmInsts_, inst)
                end
            end
        end
    end

    -- 初始化多层次音频（优先 WAV/OGG/MP3 资产 + SoundSynth 兜底，--nosound 零报错）
    self:_initSound(cameraNode)
    return self
end

---@param cameraNode? Node
function VfxAudioManagerInstance:_initSound(cameraNode)
    local okSynth, SoundSynth = pcall(require, "urhox-libs/Audio/SoundSynth")
    local okPlayer, SoundPlayer = pcall(require, "urhox-libs/Audio/SoundPlayer")
    if not okSynth or not okPlayer or type(SoundSynth) ~= "table" or type(SoundPlayer) ~= "table" then
        return
    end

    registerCustomSynthRecipes(SoundSynth)

    local okInit = pcall(function()
        if cameraNode ~= nil and audio ~= nil then
            local listener = cameraNode:GetOrCreateComponent("SoundListener") --[[@as SoundListener]]
            audio:SetListener(listener)
        end
        if SoundPlayer.IsInitialized() then
            SoundPlayer.Shutdown()
        end
        SoundPlayer.Init({
            scene = self.scene_,
            voices = { World = 10, Near = 10, Ambient = 4, Music = 2 },
        })

        for _, spec in ipairs(AUDIO_CUE_SPECS) do
            local assetSound = tryLoadSoundAsset(spec.basePath)
            local regOpts = {
                bus = spec.bus,
                max = spec.max or 3,
                priority = spec.priority or 5,
                gain = spec.gain or 0.75,
                pitchJitter = spec.pitchJitter,
                gainJitter = spec.gainJitter,
                nearDistance = spec.nearDistance,
                rolloff = spec.rolloff,
            }
            if assetSound ~= nil then
                if spec.loop == true then
                    pcall(function()
                        assetSound:SetLooped(true)
                    end)
                end
                regOpts.sound = assetSound
            else
                regOpts.synth = spec.synth
                if BUNDLED_WAV_PATHS[spec.basePath .. ".wav"] then
                    table.insert(self.pendingDwpSpecs_, spec)
                end
            end
            local okReg = pcall(SoundPlayer.Register, spec.key, regOpts)
            if okReg then
                self.registeredSounds_[spec.key] = true
            end
        end

        -- 静音预热 2D/3D SoundSource 组件（若对应音效走 WAV 则零合成开销）
        pcall(SoundPlayer.Play, "grill_sizzle", { position = Vector3(0.0, -100.0, 0.0), gain = 0.0 })
        pcall(SoundPlayer.Play, "pay_chime", { gain = 0.0 })
    end)

    if okInit then
        self.soundReady_ = true
        self.soundPlayer_ = SoundPlayer
        self:SetEraBgm(self.currentEraYear_)
    end
end

--- 安全播放一次性池化 CascadeParticle 特效
---@param key string
---@param worldPos Vector3
function VfxAudioManagerInstance:_spawnOneShot(key, worldPos)
    local pool = self.oneShotPools_[key]
    if pool ~= nil and #pool.slots > 0 then
        pool.cursor = (pool.cursor % #pool.slots) + 1
        local slot = pool.slots[pool.cursor]
        if slot ~= nil then
            slot.node.position = worldPos
            slot.node:SetDeepEnabled(true)
            pcall(function()
                slot.inst:Activate(true)
            end)
            slot.disableAt = self.elapsed_ + slot.ttl
            return
        end
    end

    local tpl = self.templates_[key]
    if tpl == nil or CascadeParticle == nil then
        return
    end
    pcall(function()
        CascadeParticle.SpawnEmitterAtLocation(
            self.scene_,
            tpl,
            worldPos,
            Quaternion.IDENTITY,
            Vector3.ONE,
            true,
            CASCADE_POOL_AUTO_RELEASE,
            true
        )
    end)
end

--- 安全播放音效（--nosound 与缺失注册键均静默兜底）
---@param name string
---@param opts? table
function VfxAudioManagerInstance:_playSound(name, opts)
    if not self.soundReady_ or self.soundPlayer_ == nil or not self.registeredSounds_[name] then
        return
    end
    pcall(function()
        self.soundPlayer_.Play(name, opts)
    end)
end

--- 切换并平滑淡入淡出分年代循环 BGM（2015 / 2018 / 2020 / 2023+）
---@param year integer|nil
function VfxAudioManagerInstance:SetEraBgm(year)
    local targetYear = math.floor(tonumber(year) or self.currentEraYear_ or 2015)
    self.currentEraYear_ = targetYear
    local bgmKey = resolveEraBgmKey(targetYear)

    if not self.soundReady_ or self.soundPlayer_ == nil or not self.registeredSounds_[bgmKey] then
        return
    end
    if self.currentBgmKey_ == bgmKey and self.bgmLoop_ ~= nil and self.bgmLoop_:IsAlive() then
        return
    end

    local oldLoop = self.bgmLoop_
    if oldLoop ~= nil then
        pcall(function()
            oldLoop:Stop(1.1)
        end)
        self.bgmLoop_ = nil
    end

    local targetGain = self.bgmBaseGain_ * (self.feverActive_ and 1.18 or 1.0)
    local targetPitch = self.feverActive_ and 1.05 or 1.0
    local okLoop, loopHandle = pcall(function()
        return self.soundPlayer_.Loop(bgmKey, {
            bus = "Music",
            gain = targetGain,
            pitch = targetPitch,
            smoothing = 1.6,
            offset = 0.0,
        })
    end)
    if okLoop and type(loopHandle) == "table" then
        self.bgmLoop_ = loopHandle --[[@as SoundPlayerLoop]]
        self.currentBgmKey_ = bgmKey
    end
end

--- 开关 15 秒烟火 Fever 音乐提速与增益脉冲
---@param active boolean
function VfxAudioManagerInstance:SetFeverMode(active)
    local enable = (active == true)
    if self.feverActive_ == enable then
        return
    end
    self.feverActive_ = enable
    if self.bgmLoop_ ~= nil and self.bgmLoop_:IsAlive() then
        pcall(function()
            self.bgmLoop_:SetPitch(enable and 1.05 or 1.0)
            self.bgmLoop_:SetGain(self.bgmBaseGain_ * (enable and 1.18 or 1.0))
        end)
    end
end

--- 开关铁板持续滋滋油声环境循环（站进烹饪圈有客烤制时开启）
---@param active boolean
---@param worldPos? Vector3
function VfxAudioManagerInstance:SetGrillSizzleLoopActive(active, worldPos)
    local enable = (active == true)
    if self.sizzleLoopActive_ == enable then
        if enable and worldPos ~= nil and self.sizzleLoop_ ~= nil and self.sizzleLoop_:IsAlive() then
            pcall(function()
                self.sizzleLoop_:SetPosition(worldPos)
            end)
        end
        return
    end
    self.sizzleLoopActive_ = enable
    if not self.soundReady_ or self.soundPlayer_ == nil then
        return
    end
    if enable then
        if self.sizzleLoop_ == nil and self.registeredSounds_.griddle_sizzle then
            local okLoop, handle = pcall(function()
                return self.soundPlayer_.Loop("griddle_sizzle", {
                    position = worldPos,
                    gain = 0.34,
                    smoothing = 4.0,
                })
            end)
            if okLoop and type(handle) == "table" then
                self.sizzleLoop_ = handle --[[@as SoundPlayerLoop]]
            end
        end
    else
        if self.sizzleLoop_ ~= nil then
            local old = self.sizzleLoop_
            self.sizzleLoop_ = nil
            pcall(function()
                old:Stop(0.28)
            end)
        end
    end
end

--- 播放 3 键烹饪、连击五声音阶与收款专属音效
---@param kind string "topping"|"egg_crack"|"sauce"|"sauce_brush"|"flip"|"spatula_flip"|"sizzle"|"combo"|"fever"|"fever_burst"|"pay"|"pay_chime"
---@param combo? integer 连击数 (1..5+)
---@param worldPos? Vector3
function VfxAudioManagerInstance:PlayCookingSfx(kind, combo, worldPos)
    local k = tostring(kind or "")
    local opts = (worldPos ~= nil) and { position = worldPos } or nil
    if k == "topping" or k == "egg_crack" then
        self:_playSound("egg_crack")
    elseif k == "sauce" or k == "sauce_brush" then
        self:_playSound("sauce_brush")
    elseif k == "flip" or k == "spatula_flip" then
        self:_playSound("spatula_flip")
    elseif k == "sizzle" then
        self:_playSound("grill_sizzle", opts)
    elseif k == "combo" then
        local lv = math.max(1, math.min(5, math.floor(tonumber(combo) or 1)))
        self:_playSound("combo_" .. tostring(lv))
    elseif k == "fever" or k == "fever_burst" then
        self:_playSound("fever_burst")
    elseif k == "pay" or k == "pay_chime" then
        self:_playSound("pay_chime")
    else
        self:_playSound("ui_tick")
    end
end

--- 播放 UI、合同划杠、火漆盖章、跨年倒带等拟物音效
---@param kind string "tick"|"click"|"ui_tick"|"wax_seal"|"red_strike"|"era_rewind"|"pay_chime"|"quest_complete"|"build_upgrade"|"fever_burst"
function VfxAudioManagerInstance:PlayUiSfx(kind)
    local k = tostring(kind or "ui_tick")
    if k == "click" or k == "tick" or k == "ui_tick" then
        self:_playSound("ui_tick")
    elseif k == "wax_seal" then
        self:_playSound("wax_seal")
    elseif k == "red_strike" then
        self:_playSound("red_strike")
    elseif k == "era_rewind" then
        self:_playSound("era_rewind")
    elseif k == "pay_chime" or k == "coin_ding" then
        self:_playSound("pay_chime")
    elseif k == "quest_complete" then
        self:_playSound("quest_complete")
    elseif k == "build_upgrade" then
        self:_playSound("build_upgrade")
    elseif k == "fever_burst" then
        self:_playSound("fever_burst")
    else
        self:_playSound("ui_tick")
    end
end

--- 注册外部镜头震动处理器（如 PlayerController:TriggerScreenShake）
---@param handler (fun(intensity: number, sec: number))|nil
function VfxAudioManagerInstance:SetCameraShakeHandler(handler)
    self.shakeHandler_ = handler
end

--- 触发短促打击微顿帧（推荐 0.045s，自动限制在 [0, 0.12] 秒防卡死）
---@param sec number
function VfxAudioManagerInstance:TriggerHitstop(sec)
    local d = math.max(0.0, math.min(0.12, tonumber(sec) or 0.045))
    if d > self.hitstopRemaining_ then
        self.hitstopRemaining_ = d
    end
end

---@return boolean
function VfxAudioManagerInstance:IsHitstopActive()
    return self.hitstopRemaining_ > 0.0
end

--- 消费一帧顿帧时长并返回有效逻辑 dt（顿帧期保持 8% 极微慢动作防止动画生硬卡帧）
---@param dt number
---@return number effectiveDt
function VfxAudioManagerInstance:ConsumeHitstop(dt)
    local step = math.max(0.0, tonumber(dt) or 0.0)
    if self.hitstopRemaining_ <= 0.0 then
        return step
    end
    self.hitstopRemaining_ = math.max(0.0, self.hitstopRemaining_ - step)
    return step * 0.08
end

--- 触发阻尼镜头微震（默认同步转发至已绑定的相机震动处理器）
---@param intensity number 震幅（推荐 0.04..0.16）
---@param sec number 持续秒数（推荐 0.10..0.28）
function VfxAudioManagerInstance:TriggerScreenShake(intensity, sec)
    local mag = math.max(0.0, math.min(0.28, tonumber(intensity) or 0.06))
    local dur = math.max(0.04, math.min(0.45, tonumber(sec) or 0.14))
    if mag >= self.shakeIntensity_ or self.shakeRemaining_ <= 0.0 then
        self.shakeIntensity_ = mag
        self.shakeDuration_ = dur
        self.shakeRemaining_ = dur
    end
    if type(self.shakeHandler_) == "function" then
        pcall(self.shakeHandler_, mag, dur)
    end
end

---@return Vector3
function VfxAudioManagerInstance:GetScreenShakeOffset()
    return self.shakeOffset_
end

--- 绑定主角烤冷面铁板炊烟挂点
---@param worldPos Vector3
function VfxAudioManagerInstance:AttachPlayerGrillSmoke(worldPos)
    if self.playerSmokeNode_ == nil then
        self.playerSmokeNode_ = self.scene_:CreateChild("PlayerGrillSmoke")
        self.playerSmokeNode_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    end
    self.playerSmokeNode_.position = worldPos
    if self.playerSmokeInst_ == nil and self.templates_.GrillSmoke ~= nil and CascadeParticle ~= nil then
        local ok, inst = pcall(function()
            return CascadeParticle.SpawnEmitterAttached(
                self.templates_.GrillSmoke,
                self.playerSmokeNode_,
                Vector3.ZERO,
                Quaternion.IDENTITY,
                Vector3.ONE,
                false,
                CASCADE_POOL_NONE,
                false
            )
        end)
        if ok and inst ~= nil then
            self.playerSmokeInst_ = inst
        end
        self.playerSmokeNode_:SetDeepEnabled(false)
    end
end

--- 开关主角铁板炊烟
---@param active boolean
function VfxAudioManagerInstance:SetGrillSmokeActive(active)
    local enable = (active == true)
    if self.playerSmokeNode_ ~= nil then
        self.playerSmokeNode_:SetDeepEnabled(enable)
    end
    if self.playerSmokeInst_ == nil then
        return
    end
    pcall(function()
        self.playerSmokeInst_:SetActive(enable)
    end)
end

--- 绑定隔壁梅姐炒粉摊常驻炊烟
---@param worldPos Vector3
function VfxAudioManagerInstance:AttachMeiJieSmoke(worldPos)
    if self.meijieSmokeNode_ == nil then
        self.meijieSmokeNode_ = self.scene_:CreateChild("MeiJieGrillSmoke")
        self.meijieSmokeNode_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    end
    self.meijieSmokeNode_.position = worldPos
    if self.meijieSmokeInst_ == nil and self.templates_.GrillSmoke ~= nil and CascadeParticle ~= nil then
        local ok, inst = pcall(function()
            return CascadeParticle.SpawnEmitterAttached(
                self.templates_.GrillSmoke,
                self.meijieSmokeNode_,
                Vector3.ZERO,
                Quaternion.IDENTITY,
                Vector3.ONE,
                false,
                CASCADE_POOL_NONE,
                true
            )
        end)
        if ok and inst ~= nil then
            self.meijieSmokeInst_ = inst
        end
    end
end

--- 翻面/撒酱油花火花 + 滋滋声
---@param worldPos Vector3
function VfxAudioManagerInstance:PlaySizzle(worldPos)
    self:_spawnOneShot("GrillSizzle", worldPos)
    self:_playSound("grill_sizzle", { position = worldPos })
end

--- 仅触发铁板火花粒子（配合专属烹饪音效避免叠音）
---@param worldPos Vector3
function VfxAudioManagerInstance:SpawnSizzleVfx(worldPos)
    self:_spawnOneShot("GrillSizzle", worldPos)
end

--- 仅触发金币爆发粒子（配合五声音阶/收款音避免叠音）
---@param worldPos Vector3
function VfxAudioManagerInstance:SpawnCoinVfx(worldPos)
    self:_spawnOneShot("CoinBurst", worldPos)
end

--- 出餐/成交金币爆发 + 钱袋/微讯收款叮咚
---@param worldPos Vector3
function VfxAudioManagerInstance:PlayCoinBurst(worldPos)
    self:_spawnOneShot("CoinBurst", worldPos)
    self:_playSound("pay_chime")
end

--- 支摊/升级/建工位星环光效 + 欢快三连音
---@param worldPos Vector3
function VfxAudioManagerInstance:PlayBuildUpgrade(worldPos)
    self:_spawnOneShot("BuildUpgrade", worldPos)
    self:_playSound("build_upgrade")
end

--- 主线/委托任务完成音效
function VfxAudioManagerInstance:PlayQuestComplete()
    self:_playSound("quest_complete")
end

--- UI 轻量点击反馈音
function VfxAudioManagerInstance:PlayUiClick()
    self:_playSound("ui_tick")
end

--- 开关 3D 阵雨雨丝与雨声循环（停雨时彻底 SetDeepEnabled(false) 移除 Octree 包围盒拦截）
---@param active boolean
function VfxAudioManagerInstance:SetRainActive(active)
    local enable = (active == true)
    if self.rainActive_ == enable then
        if not enable and self.rainAnchorNode_ ~= nil and self.rainAnchorNode_.enabled then
            self.rainAnchorNode_:SetDeepEnabled(false)
        end
        return
    end
    self.rainActive_ = enable
    if enable then
        if self.rainAnchorNode_ ~= nil then
            self.rainAnchorNode_:SetDeepEnabled(true)
        end
        if self.rainInst_ ~= nil then
            pcall(function()
                self.rainInst_:SetActive(true, true)
            end)
        end
    else
        if self.rainInst_ ~= nil then
            pcall(function()
                self.rainInst_:SetActive(false)
            end)
        end
        if self.rainAnchorNode_ ~= nil then
            self.rainAnchorNode_:SetDeepEnabled(false)
        end
    end
    if self.soundReady_ and self.soundPlayer_ ~= nil then
        pcall(function()
            if enable then
                if self.rainLoop_ == nil and self.registeredSounds_.rain_loop then
                    self.rainLoop_ = self.soundPlayer_.Loop("rain_loop", { gain = 0.34, smoothing = 2.0 })
                end
            else
                if self.rainLoop_ ~= nil then
                    self.rainLoop_:Stop(0.5)
                    self.rainLoop_ = nil
                end
            end
        end)
    end
end

--- 每帧推进预热清理、顿帧/震屏阻尼、回收一次性特效池并让阵雨紧贴玩家前景
---@param dt number
---@param focusPos Vector3|nil
function VfxAudioManagerInstance:Update(dt, focusPos)
    local step = tonumber(dt) or 0.0
    if step > 0.0 then
        self.elapsed_ = self.elapsed_ + step
    end

    -- 0. 震屏阻尼衰减与顿帧自然回落（即使外部未显式调 ConsumeHitstop 也不永久锁死）
    if self.hitstopRemaining_ > 0.0 and step > 0.0 then
        self.hitstopRemaining_ = math.max(0.0, self.hitstopRemaining_ - step)
    end

    -- 0.5 DWP 音频热升级：按需下载完成后将 SoundSynth 兜底无缝切换为随包真实 WAV 资产
    if self.soundReady_ and self.soundPlayer_ ~= nil and #self.pendingDwpSpecs_ > 0 and step > 0.0 then
        self.dwpElapsed_ = self.dwpElapsed_ + step
        self.dwpPollTimer_ = self.dwpPollTimer_ + step
        if self.dwpPollTimer_ >= 0.25 then
            self.dwpPollTimer_ = 0.0
            local remaining = {}
            local upgradedAny = false
            for _, spec in ipairs(self.pendingDwpSpecs_) do
                local assetSound = tryLoadSoundAsset(spec.basePath)
                if assetSound ~= nil then
                    upgradedAny = true
                    if spec.loop == true then
                        pcall(function()
                            assetSound:SetLooped(true)
                        end)
                    end
                    local okReReg = pcall(self.soundPlayer_.Register, spec.key, {
                        bus = spec.bus,
                        max = spec.max or 3,
                        priority = spec.priority or 5,
                        gain = spec.gain or 0.75,
                        pitchJitter = spec.pitchJitter,
                        gainJitter = spec.gainJitter,
                        nearDistance = spec.nearDistance,
                        rolloff = spec.rolloff,
                        sound = assetSound,
                    })
                    if okReReg then
                        self.registeredSounds_[spec.key] = true
                        -- 若当前正在播放的年代 BGM 完成热下载，立即从兜底无缝切至真实 WAV
                        if spec.key == self.currentBgmKey_ then
                            if self.bgmLoop_ ~= nil then
                                local oldBgm = self.bgmLoop_
                                self.bgmLoop_ = nil
                                pcall(function()
                                    oldBgm:Stop(0.35)
                                end)
                            end
                            local targetGain = self.bgmBaseGain_ * (self.feverActive_ and 1.18 or 1.0)
                            local targetPitch = self.feverActive_ and 1.05 or 1.0
                            local okLoop, loopHandle = pcall(function()
                                return self.soundPlayer_.Loop(spec.key, {
                                    bus = "Music",
                                    gain = targetGain,
                                    pitch = targetPitch,
                                    smoothing = 1.6,
                                    offset = 0.0,
                                })
                            end)
                            if okLoop and type(loopHandle) == "table" then
                                self.bgmLoop_ = loopHandle --[[@as SoundPlayerLoop]]
                            end
                        end
                    end
                else
                    table.insert(remaining, spec)
                end
            end
            self.pendingDwpSpecs_ = remaining
            if upgradedAny and #remaining == 0 then
                print("[VfxAudioManager] All bundled WAV audio assets hot-loaded via DWP")
            elseif self.dwpElapsed_ >= 12.0 then
                self.pendingDwpSpecs_ = {}
            end
        end
    end
    if self.shakeRemaining_ > 0.0 and step > 0.0 then
        self.shakeRemaining_ = math.max(0.0, self.shakeRemaining_ - step)
        local ratio = self.shakeRemaining_ / math.max(0.001, self.shakeDuration_)
        local amp = self.shakeIntensity_ * ratio * ratio
        local t = self.elapsed_ * 46.0
        self.shakeOffset_ = Vector3(
            math.sin(t) * amp,
            math.cos(t * 1.37) * amp * 0.72,
            math.sin(t * 0.83) * amp * 0.35
        )
    else
        self.shakeOffset_ = Vector3.ZERO
    end

    -- 1. 启动视锥内 Shader 预热满 2 帧后彻底移除，绝不残留于 Octree
    if self.prewarmNode_ ~= nil then
        self.prewarmFrames_ = self.prewarmFrames_ + 1
        if self.prewarmFrames_ >= 2 then
            for _, inst in ipairs(self.prewarmInsts_) do
                pcall(function()
                    inst:Deactivate()
                end)
            end
            self.prewarmInsts_ = {}
            self.prewarmNode_:SetDeepEnabled(false)
            self.prewarmNode_:Remove()
            self.prewarmNode_ = nil
        end
    end

    -- 2. 自动休眠播放完毕的一次性池化粒子节点
    for _, pool in pairs(self.oneShotPools_) do
        for _, slot in ipairs(pool.slots) do
            if slot.disableAt > 0.0 and self.elapsed_ >= slot.disableAt then
                slot.disableAt = 0.0
                pcall(function()
                    slot.inst:SetActive(false)
                end)
                slot.node:SetDeepEnabled(false)
            end
        end
    end

    -- 3. 阵雨局部体积紧贴主角与前景相机（y=6.5m，保证近景/探索视角雨丝密集清晰）
    if self.rainActive_ and self.rainAnchorNode_ ~= nil and focusPos ~= nil then
        local ax = focusPos.x
        local az = focusPos.z
        if self.cameraNode_ ~= nil then
            local camPos = self.cameraNode_.position
            local dx = camPos.x - focusPos.x
            local dz = camPos.z - focusPos.z
            local dist = math.sqrt(dx * dx + dz * dz)
            if dist > 0.5 then
                local bias = math.min(1.4, dist * 0.25)
                ax = focusPos.x + (dx / dist) * bias
                az = focusPos.z + (dz / dist) * bias
            end
        end
        self.rainAnchorNode_.position = Vector3(ax, RAIN_ANCHOR_HEIGHT, az)
    end
end

--- 场景退出时清理循环音与粒子引用
function VfxAudioManagerInstance:Shutdown()
    self:SetRainActive(false)
    self:SetGrillSizzleLoopActive(false)
    if self.bgmLoop_ ~= nil then
        local oldBgm = self.bgmLoop_
        self.bgmLoop_ = nil
        pcall(function()
            oldBgm:Stop(0.0)
        end)
    end
    self.currentBgmKey_ = nil
    if self.prewarmNode_ ~= nil then
        self.prewarmNode_:Remove()
        self.prewarmNode_ = nil
    end
    self.prewarmInsts_ = {}
    self.oneShotPools_ = {}
    if self.soundReady_ and self.soundPlayer_ ~= nil then
        pcall(function()
            if type(self.soundPlayer_.Shutdown) == "function" then
                self.soundPlayer_.Shutdown()
            end
        end)
    end
    self.soundReady_ = false
    self.soundPlayer_ = nil
    self.playerSmokeInst_ = nil
    self.meijieSmokeInst_ = nil
    self.rainInst_ = nil
    self.templates_ = {}
end

return VfxAudioManager
