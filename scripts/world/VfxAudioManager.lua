-- ============================================================================
-- scripts/world/VfxAudioManager.lua
-- CascadeParticleSystem 5 套 3D 特效（铁板炊烟、翻面油花、金币爆发、升级星环、阵雨）
-- + SoundSynth/SoundPlayer 零资产合成烟火音效（滋滋声、钱袋/微讯收款叮咚、升级、雨声）
-- 全部安全判空与对象池回收，杜绝 [CascadeParticle] 与无音频设备报错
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
---@field rainLoop_ table|nil
---@field soundReady_ boolean
---@field soundPlayer_ table|nil
---@field elapsed_ number
local VfxAudioManagerInstance = {}
VfxAudioManagerInstance.__index = VfxAudioManagerInstance

local RAIN_ANCHOR_HEIGHT = 6.5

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

---@class VfxAudioManager
local VfxAudioManager = {}

---@type boolean
local synthRecipesRegistered_ = false

--- 注册零资产自定义合成音效配方
---@param SoundSynth table
local function registerCustomSynthRecipes(SoundSynth)
    if synthRecipesRegistered_ then
        return
    end
    synthRecipesRegistered_ = true

    -- 1. 铁板烤冷面滋滋声（高频带通滤波噪声 + 柔和起止）
    pcall(function()
        SoundSynth.Define("grill_sizzle", {
            sampleRate = 32000,
            variants = 2,
            peak = 0.55,
            build = function(ctx)
                local T = ctx.toolbox
                return T.Burst(ctx.sampleRate, ctx.rng, 0.34, 0.14, {
                    highpass = 2400,
                    lowpass = 8200,
                    attack = 0.02,
                })
            end,
        })
    end)

    -- 2. 钱袋/微讯扫码收款双音“叮咚”
    pcall(function()
        SoundSynth.Define("coin_ding", {
            sampleRate = 32000,
            variants = 2,
            peak = 0.65,
            build = function(ctx)
                local T = ctx.toolbox
                local rate = ctx.sampleRate
                local dur = 0.36
                local out = AudioBuffer(rate, dur)
                local tone1 = T.Chirp(rate, 0.14, 1318.5, 1318.5)
                local tone2 = T.Chirp(rate, 0.22, 1760.0, 1760.0)
                out:Mix(tone1, 0.0, 0.8)
                out:Mix(tone2, 0.11, 1.0)
                return out
            end,
        })
    end)

    -- 3. 踩圈建造/升级欢快三连音
    pcall(function()
        SoundSynth.Define("build_upgrade", {
            sampleRate = 32000,
            variants = 1,
            peak = 0.7,
            build = function(ctx)
                local T = ctx.toolbox
                local rate = ctx.sampleRate
                local out = AudioBuffer(rate, 0.48)
                out:Mix(T.Chirp(rate, 0.14, 523.25, 587.33), 0.0, 0.75)
                out:Mix(T.Chirp(rate, 0.16, 659.25, 783.99), 0.11, 0.85)
                out:Mix(T.Chirp(rate, 0.24, 1046.5, 1046.5), 0.22, 1.0)
                return out
            end,
        })
    end)

    -- 4. 任务完成确认音
    pcall(function()
        SoundSynth.Define("quest_complete", {
            sampleRate = 32000,
            variants = 1,
            peak = 0.68,
            build = function(ctx)
                local T = ctx.toolbox
                local rate = ctx.sampleRate
                local out = AudioBuffer(rate, 0.40)
                out:Mix(T.Chirp(rate, 0.14, 783.99, 783.99), 0.0, 0.8)
                out:Mix(T.Chirp(rate, 0.24, 1174.66, 1318.5), 0.12, 1.0)
                return out
            end,
        })
    end)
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

--- 创建 3D 粒子与合成音效管理器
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
    self.soundReady_ = false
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

    -- 预分配常驻一次性粒子对象池（绕过 15s 空闲回收，消除 MQ_05 首次出餐并发实例化卡顿；闲置时关闭节点不占 Octree）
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

    -- 启动阶段视锥内微缩预热全部 5 套粒子 Shader 管线（2 帧后自动移除，彻底根除首次出餐 936ms 同步编译大卡顿）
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

    -- 初始化零资产程序化音频（含 rain_loop 全量预合成 + 静音 2D/3D 声道预热）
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
        SoundPlayer.Init({
            scene = self.scene_,
            voices = { World = 10, Near = 8, Ambient = 4 },
        })
        SoundPlayer.Register("grill_sizzle", { bus = "World", max = 3, priority = 5, nearDistance = 4.0, rolloff = 0.8, gain = 0.65 })
        SoundPlayer.Register("coin_ding", { bus = "Near", max = 4, priority = 8, gain = 0.75 })
        SoundPlayer.Register("build_upgrade", { bus = "Near", max = 2, priority = 9, gain = 0.85 })
        SoundPlayer.Register("quest_complete", { bus = "Near", max = 2, priority = 9, gain = 0.8 })
        SoundPlayer.Register("ui_click", { bus = "Near", max = 3, priority = 4, gain = 0.45 })
        SoundPlayer.Register("rain_loop", { bus = "Ambient", gain = 0.35 })
        -- 同步预构建全部合成音效（含全部变体与 rain_loop 立体声循环），彻底消除运行期出餐与阵雨卡顿
        local synthSpecs = {
            { name = "grill_sizzle", variants = 2 },
            { name = "coin_ding", variants = 2 },
            { name = "build_upgrade", variants = 1 },
            { name = "quest_complete", variants = 1 },
            { name = "ui_click", variants = 1 },
            { name = "rain_loop", variants = 1 },
        }
        for _, spec in ipairs(synthSpecs) do
            for v = 1, spec.variants do
                pcall(SoundSynth.Get, spec.name, v)
            end
        end
        -- 静音预热 2D/3D SoundSource 组件，消除首次 PlaySizzle + PlayCoinBurst 同步组件分配尖刺
        pcall(SoundPlayer.Play, "grill_sizzle", { position = Vector3(0.0, -100.0, 0.0), gain = 0.0 })
        pcall(SoundPlayer.Play, "coin_ding", { gain = 0.0 })
    end)

    if okInit then
        self.soundReady_ = true
        self.soundPlayer_ = SoundPlayer
    end
end

--- 安全播放一次性池化 CascadeParticle 特效（优先复用预热常驻环形池，零运行期分配）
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

--- 安全播放合成音效
---@param name string
---@param opts? table
function VfxAudioManagerInstance:_playSound(name, opts)
    if not self.soundReady_ or self.soundPlayer_ == nil then
        return
    end
    pcall(function()
        self.soundPlayer_.Play(name, opts)
    end)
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

--- 出餐/成交金币爆发 + 钱袋/微讯收款叮咚
---@param worldPos Vector3
function VfxAudioManagerInstance:PlayCoinBurst(worldPos)
    self:_spawnOneShot("CoinBurst", worldPos)
    self:_playSound("coin_ding")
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
    self:_playSound("ui_click")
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
                if self.rainLoop_ == nil then
                    self.rainLoop_ = self.soundPlayer_.Loop("rain_loop", { gain = 0.32 })
                end
            else
                if self.rainLoop_ ~= nil then
                    self.rainLoop_:Stop(0.4)
                    self.rainLoop_ = nil
                end
            end
        end)
    end
end

--- 每帧推进预热清理、回收一次性特效池并让阵雨局部发射盒紧贴玩家/相机前景（y=6.5m）
---@param dt number
---@param focusPos Vector3|nil
function VfxAudioManagerInstance:Update(dt, focusPos)
    local step = tonumber(dt) or 0.0
    if step > 0.0 then
        self.elapsed_ = self.elapsed_ + step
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

    -- 3. 阵雨局部体积紧贴主角与前景相机（y=6.5m，radius=7.5m，保证近景/探索视角雨丝密集清晰）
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
    self.playerSmokeInst_ = nil
    self.meijieSmokeInst_ = nil
    self.rainInst_ = nil
    self.templates_ = {}
end

return VfxAudioManager
