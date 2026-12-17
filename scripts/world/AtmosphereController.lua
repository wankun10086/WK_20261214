-- ============================================================================
-- scripts/world/AtmosphereController.lua
-- 3D 日夜光照、ProceduralSky + SkyLightCapture（无支持回退 LightGroup）、
-- AGX 色调映射 + UE Bloom + 7 盏独立挂载在 Scene/StreetLights 的无影点光源
-- ============================================================================

local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")

---@class StreetLightRecord
---@field id string
---@field node Node
---@field light Light
---@field baseColor Color
---@field alertColor Color|nil
---@field eraDriven boolean
---@field baseBrightness number

---@class AtmosphereControllerInstance
---@field scene_ Scene
---@field envNode_ Node
---@field zone_ Zone|nil
---@field capture_ SkyLightCapture|nil
---@field sky_ ProceduralSky|nil
---@field sunNode_ Node|nil
---@field sunLight_ Light|nil
---@field streetLightsRoot_ Node
---@field streetLights_ StreetLightRecord[]
---@field streetLightsById_ table<string, StreetLightRecord>
---@field useFallbackLightGroup_ boolean
---@field currentFallbackPreset_ string
---@field currentHour_ number
---@field currentWeather_ string
---@field nightFactor_ number
---@field stallBoost_ number
---@field officeAlert_ boolean
---@field eraLedColor_ Color
---@field currentEraYear_ integer
---@field eraGrade_ table
---@field elapsed_ number
---@field lightsDirty_ boolean
---@field lightsInitialized_ boolean
---@field lightsRefreshedInUpdate_ boolean
local AtmosphereControllerInstance = {}
AtmosphereControllerInstance.__index = AtmosphereControllerInstance

---@class AtmosphereController
local AtmosphereController = {}

-- 天空与太阳调色板（ProceduralSky 使用 sRGB 色值）
local TOP_DAY = Color(0.24, 0.46, 0.86)
local TOP_DUSK = Color(0.22, 0.27, 0.56)
local TOP_NIGHT = Color(0.11, 0.16, 0.30)
local TOP_RAIN = Color(0.16, 0.21, 0.32)

local HOR_DAY = Color(0.68, 0.78, 0.92)
local HOR_DUSK = Color(0.98, 0.54, 0.28)
local HOR_NIGHT = Color(0.22, 0.28, 0.44)
local HOR_RAIN = Color(0.24, 0.30, 0.40)

local GND_DAY = Color(0.34, 0.32, 0.30)
local GND_NIGHT = Color(0.16, 0.18, 0.25)

local SUN_DAY = Color(1.0, 0.95, 0.86)
local SUN_DUSK = Color(1.0, 0.58, 0.30)
local MOON_COLOR = Color(0.58, 0.72, 1.0)

-- 四大年代光照色温微调档（温和叠乘/插值，绝不破坏昼夜与阵雨平滑过渡）
local ERA_COLOR_GRADES = {
    retro_gold = {
        id = "retro_gold",
        label = "怀旧胶片暖金",
        sunTint = Color(1.00, 0.88, 0.64),
        sunStrength = 0.22,
        moonTint = Color(0.76, 0.78, 0.88),
        moonStrength = 0.18,
        skyTint = Color(0.94, 0.80, 0.56),
        skyStrength = 0.14,
        horTint = Color(1.00, 0.76, 0.48),
        horStrength = 0.18,
    },
    vibrant_orange = {
        id = "vibrant_orange",
        label = "鲜活夜市暖橙",
        sunTint = Color(1.00, 0.86, 0.70),
        sunStrength = 0.10,
        moonTint = Color(0.62, 0.73, 0.96),
        moonStrength = 0.08,
        skyTint = Color(0.98, 0.74, 0.50),
        skyStrength = 0.07,
        horTint = Color(1.00, 0.66, 0.40),
        horStrength = 0.12,
    },
    resilient_bluegrey = {
        id = "resilient_bluegrey",
        label = "清冷韧性蓝灰",
        sunTint = Color(0.82, 0.89, 0.96),
        sunStrength = 0.22,
        moonTint = Color(0.52, 0.66, 0.84),
        moonStrength = 0.22,
        skyTint = Color(0.46, 0.58, 0.72),
        skyStrength = 0.18,
        horTint = Color(0.56, 0.66, 0.78),
        horStrength = 0.20,
    },
    cyber_cyan = {
        id = "cyber_cyan",
        label = "赛博青蓝",
        sunTint = Color(0.76, 0.94, 1.00),
        sunStrength = 0.18,
        moonTint = Color(0.38, 0.78, 1.00),
        moonStrength = 0.24,
        skyTint = Color(0.24, 0.66, 0.96),
        skyStrength = 0.16,
        horTint = Color(0.32, 0.76, 0.98),
        horStrength = 0.18,
    },
}

---@param year integer
---@return table
local function resolveEraGrade(year)
    local y = math.floor(tonumber(year) or 2015)
    if y <= 2011 then
        return ERA_COLOR_GRADES.retro_gold
    elseif y <= 2019 then
        return ERA_COLOR_GRADES.vibrant_orange
    elseif y <= 2022 then
        return ERA_COLOR_GRADES.resilient_bluegrey
    else
        return ERA_COLOR_GRADES.cyber_cyan
    end
end

---@param e0 number
---@param e1 number
---@param x number
---@return number
local function smoothstep(e0, e1, x)
    local t = math.max(0.0, math.min(1.0, (x - e0) / (e1 - e0)))
    return t * t * (3.0 - 2.0 * t)
end

---@param zone Zone|nil
local function configureZoneDefaults(zone)
    if zone == nil then
        return
    end
    zone.boundingBox = BoundingBox(Vector3(-1000.0, -1000.0, -1000.0), Vector3(1000.0, 1000.0, 1000.0))
    zone.depthFogEnable = true
    zone.depthFogStart = 48.0
    zone.depthFogEnd = 148.0
    zone.depthFogDensity = 0.85
    zone.autoExposureEnabled = false
    zone.vignetteEnabled = true
    zone.vignetteIntensity = 0.85
    pcall(function()
        zone.tonemapMode = TONEMAP_MODE_AGX
        zone.tonemapExposure = 0.15
    end)
    pcall(function()
        zone.bloomMode = BLOOM_MODE_UE
        zone.bloomUEIntensity = 0.50
        zone.bloomUEThreshold = 1.05
    end)
end

---@param sun Light|nil
local function configureSunShadows(sun)
    if sun == nil then
        return
    end
    sun.lightType = LIGHT_DIRECTIONAL
    sun.castShadows = true
    -- 严格按移动端 2 级 CSM 设计
    sun.shadowCascade = CascadeParameters(14.0, 52.0, 0.0, 0.0, 0.8)
    sun.shadowBias = BiasParameters(0.00025, 0.5)
    pcall(function()
        sun.temporalShadows = true
        sun.temporalShadowIntervals = Vector4(1.0, 2.0, 2.0, 2.0)
    end)
end

--- 创建大气与光照控制器
---@param scene Scene
---@param layoutData? table
---@return AtmosphereControllerInstance
function AtmosphereController.Create(scene, layoutData)
    local self = setmetatable({}, AtmosphereControllerInstance)
    self.scene_ = scene
    self.useFallbackLightGroup_ = false
    self.currentFallbackPreset_ = ""
    self.currentHour_ = 17.5
    self.currentWeather_ = "clear"
    self.nightFactor_ = 0.6
    self.stallBoost_ = 1.0
    self.officeAlert_ = false
    self.eraLedColor_ = Color(0.96, 0.42, 0.34)
    self.currentEraYear_ = 2015
    self.eraGrade_ = resolveEraGrade(2015)
    self.elapsed_ = 0.0
    self.lightsDirty_ = true
    self.lightsInitialized_ = false
    self.lightsRefreshedInUpdate_ = false
    self.streetLights_ = {}
    self.streetLightsById_ = {}

    -- 全局阴影贴图预算（1024，移动端 PCF 默认 4）
    if renderer ~= nil then
        pcall(function()
            renderer.shadowMapSize = GameConfig.BUDGET.ShadowMapSize
        end)
    end

    -- 1. 环境节点：先尝试 ProceduralSky + SkyLightCapture
    self.envNode_ = scene:CreateChild("Environment")
    local zone = self.envNode_:CreateComponent("Zone") --[[@as Zone]]
    self.zone_ = zone
    configureZoneDefaults(zone)
    zone.envTextureDiffIntensity = 0.85
    zone.envTextureSpecIntensity = 0.85

    local sunNode = scene:CreateChild("SunLight")
    sunNode.direction = Vector3(-0.5, -0.6, 0.45)
    local sunLight = sunNode:CreateComponent("Light") --[[@as Light]]
    configureSunShadows(sunLight)
    self.sunNode_ = sunNode
    self.sunLight_ = sunLight

    ---@type SkyLightCapture|nil
    local capture = nil
    local okCap, rawCap = pcall(function()
        return self.envNode_:CreateComponent("SkyLightCapture")
    end)
    if okCap and rawCap ~= nil then
        capture = rawCap --[[@as SkyLightCapture]]
        capture.resolution = 64
        capture.timeSliced = true
        capture.minCaptureInterval = 0.5
        self.capture_ = capture
    end

    ---@type ProceduralSky|nil
    local sky = nil
    local okSky, rawSky = pcall(function()
        local skyNode = scene:CreateChild("ProceduralSkyNode")
        local comp = skyNode:CreateComponent("ProceduralSky") --[[@as ProceduralSky]]
        comp.sunLight = sunLight
        comp.skyCurve = 0.22
        comp.sunDiskSize = 1.0
        return comp
    end)
    if okSky and rawSky ~= nil then
        sky = rawSky --[[@as ProceduralSky]]
    end
    self.sky_ = sky

    -- 不支持 SkyLightCapture 时自动回退到 LightGroup 预设（保留独立 StreetLights！）
    if capture == nil or not capture:IsSupported() then
        self.useFallbackLightGroup_ = true
        self:_loadFallbackLightGroup("Dusk")
    end

    -- 2. 7 盏无影街区局部点光：必须独立挂载在 Scene/StreetLights 下，绝不放进 LightGroup！
    self.streetLightsRoot_ = scene:CreateChild("StreetLights")
    local lightDefs = (layoutData and type(layoutData.STREET_LIGHTS) == "table" and #layoutData.STREET_LIGHTS > 0)
        and layoutData.STREET_LIGHTS
        or GameConfig.DEFAULT_STREET_LIGHTS

    local count = math.min(#lightDefs, GameConfig.BUDGET.MaxPointLights)
    for i = 1, count do
        local def = lightDefs[i]
        local lid = tostring(def.id or ("street_light_" .. tostring(i)))
        local pos = GameConfig.ToVector3(def.pos or def, def.x, def.y or 3.8, def.z)
        local colTbl = def.color
        local r = tonumber((colTbl and (colTbl.r or colTbl[1])) or def.r) or 1.0
        local g = tonumber((colTbl and (colTbl.g or colTbl[2])) or def.g) or 0.75
        local b = tonumber((colTbl and (colTbl.b or colTbl[3])) or def.b) or 0.45
        local range = tonumber(def.range) or 13.0
        if lid == "office_tech" or lid == "light_incubator_office" then
            range = math.max(range, 16.5)
        end
        local rawBright = tonumber(def.brightness) or 4.5
        local brightness = (rawBright < 3.4) and (rawBright * 1.65) or rawBright
        local alertCol = nil
        if type(def.alert_color) == "table" then
            alertCol = Color(
                tonumber(def.alert_color.r or def.alert_color[1]) or 1.0,
                tonumber(def.alert_color.g or def.alert_color[2]) or 0.24,
                tonumber(def.alert_color.b or def.alert_color[3]) or 0.20
            )
        end

        local lNode = self.streetLightsRoot_:CreateChild("PtLight_" .. lid)
        lNode.position = pos
        local pt = lNode:CreateComponent("Light") --[[@as Light]]
        pt.lightType = LIGHT_POINT
        pt.color = Color(r, g, b)
        pt.range = range
        pt.brightness = brightness
        pt.castShadows = false

        ---@type StreetLightRecord
        local rec = {
            id = lid,
            node = lNode,
            light = pt,
            baseColor = Color(r, g, b),
            alertColor = alertCol,
            eraDriven = (def.era_color_driven == true),
            baseBrightness = brightness,
        }
        table.insert(self.streetLights_, rec)
        self.streetLightsById_[lid] = rec
    end

    self:SetTimeOfDay(self.currentHour_, true)
    return self
end

--- 回退路径：加载 LightGroup 预设并重新取回 Zone/Light 引用
---@param presetName string "Daytime" | "Dusk" | "Night"
function AtmosphereControllerInstance:_loadFallbackLightGroup(presetName)
    if self.currentFallbackPreset_ == presetName then
        return
    end
    local path = "LightGroup/" .. presetName .. ".xml"
    local xmlFile = cache:GetResource("XMLFile", path)
    if xmlFile == nil then
        return
    end
    self.envNode_:LoadXML(xmlFile:GetRoot())
    self.currentFallbackPreset_ = presetName
    self.zone_ = self.envNode_:GetComponent("Zone", true) --[[@as Zone|nil]]
    configureZoneDefaults(self.zone_)

    -- 避免与自建 SunLight 双重方向光，关闭预设里的方向光，统一由 self.sunLight_ 控制
    local presetLight = self.envNode_:GetComponent("Light", true) --[[@as Light|nil]]
    if presetLight ~= nil then
        presetLight.enabled = false
    end
end

--- 设置游戏内小时（0..24），驱动天空、太阳/月光、雾效与街区点光源
---@param hour number
---@param forceLightRefresh? boolean
function AtmosphereControllerInstance:SetTimeOfDay(hour, forceLightRefresh)
    local h = (tonumber(hour) or 17.5) % 24.0
    local prevNight = self.nightFactor_
    self.currentHour_ = h

    local isRain = (self.currentWeather_ == "rain")
    local angle = (h - 6.0) / 12.0 * math.pi
    local sunElev = math.sin(angle) -- -1..1

    local dayWeight = smoothstep(-0.08, 0.32, sunElev)
    local duskWeight = math.exp(-((sunElev - 0.04) / 0.16) ^ 2)
    local nightFactor = 1.0 - smoothstep(-0.02, 0.25, sunElev)
    if isRain then
        nightFactor = math.max(nightFactor, 0.72)
    end
    self.nightFactor_ = nightFactor

    -- 太阳/月亮方向光（叠合当前年代色温微调，不破坏昼夜平滑过渡）
    local grade = self.eraGrade_ or ERA_COLOR_GRADES.vibrant_orange
    local rainGradeAtten = isRain and 0.65 or 1.0
    if self.sunNode_ ~= nil and self.sunLight_ ~= nil then
        if sunElev > -0.04 then
            local dir = Vector3(-math.cos(angle), -math.max(0.18, sunElev), 0.42):Normalized()
            self.sunNode_.direction = dir
            local sunCol = SUN_DUSK:Lerp(SUN_DAY, smoothstep(0.0, 0.45, sunElev))
            sunCol = sunCol:Lerp(grade.sunTint, grade.sunStrength * rainGradeAtten)
            if isRain then
                sunCol = sunCol:Lerp(Color(0.65, 0.72, 0.85), 0.55)
            end
            self.sunLight_.color = sunCol
            local rainMult = isRain and 0.45 or 1.0
            self.sunLight_.brightness = (0.75 + 2.45 * dayWeight) * rainMult
        else
            -- 夜间柔月光（托亮建筑与角色暗面，杜绝死黑墙面）
            self.sunNode_.direction = Vector3(0.45, -0.68, -0.55):Normalized()
            self.sunLight_.color = MOON_COLOR:Lerp(grade.moonTint, grade.moonStrength * rainGradeAtten)
            self.sunLight_.brightness = isRain and 0.88 or 1.18
        end
    end

    -- 天空与雾色（确保雾色与地平线一致，无色差接缝；按年代色温做温和润色）
    local topCol = TOP_NIGHT:Lerp(TOP_DAY, dayWeight):Lerp(TOP_DUSK, duskWeight * 0.55)
    local horCol = HOR_NIGHT:Lerp(HOR_DAY, dayWeight):Lerp(HOR_DUSK, duskWeight * 0.82)
    local gndCol = GND_NIGHT:Lerp(GND_DAY, dayWeight)
    topCol = topCol:Lerp(grade.skyTint, grade.skyStrength * rainGradeAtten)
    horCol = horCol:Lerp(grade.horTint, grade.horStrength * rainGradeAtten)
    if isRain then
        topCol = topCol:Lerp(TOP_RAIN, 0.65)
        horCol = horCol:Lerp(HOR_RAIN, 0.65)
    end

    if self.sky_ ~= nil then
        self.sky_.skyTopColor = topCol
        self.sky_.skyHorizonColor = horCol
        self.sky_.groundHorizonColor = horCol
        self.sky_.groundBottomColor = gndCol
    end

    if self.useFallbackLightGroup_ then
        local targetPreset = "Daytime"
        if h >= 19.2 or h < 5.5 then
            targetPreset = "Night"
        elseif h >= 16.5 or h < 7.2 then
            targetPreset = "Dusk"
        end
        if isRain and targetPreset == "Daytime" then
            targetPreset = "Dusk"
        end
        self:_loadFallbackLightGroup(targetPreset)
    end

    if self.zone_ ~= nil then
        self.zone_.fogColor = horCol
        self.zone_.depthFogStart = isRain and 36.0 or 48.0
        self.zone_.depthFogEnd = isRain and 115.0 or 148.0
        -- 夜间适度抬高环境漫反射，保证写字楼、孵化楼与非光源区角色明快可读（含 LightGroup 回退路径）
        self.zone_.envTextureDiffIntensity = math.max(self.zone_.envTextureDiffIntensity, 0.94 + 0.18 * dayWeight)
        local targetSpec = isRain and (1.32 + 0.16 * dayWeight) or (0.90 + 0.18 * dayWeight)
        self.zone_.envTextureSpecIntensity = isRain and targetSpec or math.max(0.90, targetSpec)
    end

    MaterialLibrary.SetRainWetness(isRain)
    local nightDelta = math.abs(self.nightFactor_ - prevNight)
    if forceLightRefresh or not self.lightsInitialized_ then
        self:_refreshStreetLights()
        self.lightsInitialized_ = true
        self.lightsDirty_ = false
        self.lightsRefreshedInUpdate_ = false
    elseif self.lightsRefreshedInUpdate_ and nightDelta <= 0.02 then
        -- 同帧 Update 已刷新过 7 盏点光，标记脏位留待下帧 Update 统一刷新，消除每帧双刷
        self.lightsDirty_ = true
        self.lightsRefreshedInUpdate_ = false
    elseif nightDelta > 0.0005 or self.lightsDirty_ then
        self:_refreshStreetLights()
        self.lightsDirty_ = false
        self.lightsRefreshedInUpdate_ = false
    end
end

--- 更新 7 盏无影街区点光强度与颜色
function AtmosphereControllerInstance:_refreshStreetLights()
    -- 白天保留极低辅助暖光（0.18），黄昏/夜晚拉满至 1.0
    local level = 0.18 + 0.82 * self.nightFactor_
    local flicker = 1.0 + math.sin(self.elapsed_ * 7.5) * 0.05 + math.sin(self.elapsed_ * 13.0) * 0.03

    for _, rec in ipairs(self.streetLights_) do
        local col = rec.baseColor
        local mult = level

        if rec.id == "stall_main" or rec.id == "light_player_stall" then
            mult = mult * self.stallBoost_ * flicker
        elseif rec.id == "meijie_warm" or rec.id == "light_meijie_stall" then
            mult = mult * flicker
        elseif rec.id == "era_led" or rec.id == "light_crossroads_led" or rec.eraDriven then
            col = self.eraLedColor_
        elseif rec.id == "office_tech" or rec.id == "light_incubator_office" then
            if self.officeAlert_ then
                local pulse = 0.55 + 0.45 * math.sin(self.elapsed_ * 6.0)
                col = rec.alertColor or Color(1.0, 0.22, 0.20)
                mult = 0.95 + 0.75 * pulse
            else
                -- 孵化办公室开放顶棚室内全天候保持明快通透照明
                mult = math.max(1.25, level * 1.48)
            end
        end

        rec.light.color = col
        rec.light.brightness = rec.baseBrightness * mult
    end
end

--- 设置天气 ("clear" | "rain")
---@param weather string
function AtmosphereControllerInstance:SetWeather(weather)
    local w = (weather == "rain") and "rain" or "clear"
    if self.currentWeather_ == w then
        return
    end
    self.currentWeather_ = w
    self:SetTimeOfDay(self.currentHour_, true)
end

--- 根据年代切换十字路口大屏溢光主色与全街区光照色温（2008-2011 暖金 / 2015-2019 暖橙 / 2020-2022 蓝灰 / 2023+ 赛博青蓝）
---@param year integer
function AtmosphereControllerInstance:SetEraLightTint(year)
    local y = math.floor(tonumber(year) or 2015)
    self.currentEraYear_ = y
    self.eraGrade_ = resolveEraGrade(y)
    if y >= 2030 then
        self.eraLedColor_ = Color(0.24, 0.76, 1.0)
    elseif y >= 2023 then
        self.eraLedColor_ = Color(0.32, 0.78, 1.0)
    elseif y >= 2020 then
        self.eraLedColor_ = Color(0.42, 0.66, 0.88)
    elseif y >= 2018 then
        self.eraLedColor_ = Color(1.0, 0.62, 0.24)
    elseif y >= 2012 then
        self.eraLedColor_ = Color(0.96, 0.40, 0.30)
    else
        self.eraLedColor_ = Color(1.00, 0.74, 0.32)
    end
    self:SetTimeOfDay(self.currentHour_, true)
    self.lightsDirty_ = false
end

--- 获取当前生效的年代色温档信息
---@return { year: integer, id: string, label: string }
function AtmosphereControllerInstance:GetEraColorGrade()
    local g = self.eraGrade_ or ERA_COLOR_GRADES.vibrant_orange
    return {
        year = self.currentEraYear_ or 2015,
        id = g.id,
        label = g.label,
    }
end

--- 摊位升级（Lv2 霓虹灯牌）增强主角摊位暖光焦点
---@param level integer
function AtmosphereControllerInstance:SetStallBoost(level)
    local lv = math.floor(tonumber(level) or 0)
    if lv >= 2 then
        self.stallBoost_ = 1.38
    elseif lv >= 1 then
        self.stallBoost_ = 1.08
    else
        self.stallBoost_ = 0.75
    end
    self:_refreshStreetLights()
    self.lightsDirty_ = false
end

--- 创业办公室现金跑道红警灯光脉冲
---@param isAlert boolean
function AtmosphereControllerInstance:SetOfficeAlert(isAlert)
    self.officeAlert_ = (isAlert == true)
    self:_refreshStreetLights()
    self.lightsDirty_ = false
end

--- 每帧微幅炭火摇曳与警示灯脉冲（全帧去重：与 SetTimeOfDay 协同确保单帧至多刷新 1 次点光）
---@param dt number
function AtmosphereControllerInstance:Update(dt)
    self.elapsed_ = self.elapsed_ + dt
    self.lightsRefreshedInUpdate_ = false
    if self.lightsDirty_ or self.nightFactor_ > 0.25 or self.officeAlert_ then
        self:_refreshStreetLights()
        self.lightsDirty_ = false
        self.lightsRefreshedInUpdate_ = true
    end
end

--- 获取当前小时与夜间系数
---@return number, number
function AtmosphereControllerInstance:GetState()
    return self.currentHour_, self.nightFactor_
end

return AtmosphereController
