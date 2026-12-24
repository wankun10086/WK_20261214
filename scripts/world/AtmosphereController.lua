-- ============================================================================
-- scripts/world/AtmosphereController.lua
-- 《如果当年》6 大篇章电影级光影、天空、雾效、双方向光（主光+无影补光）与色温系统：
--   - 2015 毕业夏夜（钨丝琥珀 × 暮紫夏空）
--   - 2018 霓虹步行街（珊瑚品红主侧光 × 赛博冰青补光双色撞击）
--   - 2020 雨夜保供街角（深青冷雨近雾 × 中央摊位一点高饱和暖橘孤光）
--   - 2023 算力科技园（凛冽冰青钛银锐影 × 极净写字楼照明）
--   - 2030 近未来生态连廊（暮紫玫瑰金落日 × 梦幻薄雾）
--   - 2035 破晓晨曦纪念公园（低仰角黄金朝阳 × 香槟金晨雾，彻底告别夜色！）
-- 完整兼容 SetTimeOfDay / SetWeather / SetEraLightTint / SetStallBoost / SetOfficeAlert / Update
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
---@field baseRange number
---@field basePos Vector3

---@class ChapterAtmospherePreset
---@field key integer
---@field id string
---@field label string
---@field defaultHour number
---@field forceWet boolean
---@field skyTop Color
---@field skyHorizon Color
---@field groundBottom Color
---@field skyCurve number
---@field sunDiskSize number
---@field sunEnergy number
---@field keyDir Vector3
---@field keyColor Color
---@field keyBrightness number
---@field fillDir Vector3
---@field fillColor Color
---@field fillBrightness number
---@field fogStart number
---@field fogEnd number
---@field fogDensity number
---@field heightFogEnable boolean
---@field heightFogHeight number
---@field heightFogDensity number
---@field heightFogFalloff number
---@field envDiff number
---@field envSpec number
---@field bloomIntensity number
---@field bloomThreshold number
---@field exposure number
---@field vignette number
---@field whiteTemp number
---@field whiteTint number
---@field saturation number
---@field fallbackPreset string
---@field pointStyle table

---@class AtmosphereControllerInstance
---@field scene_ Scene
---@field envNode_ Node
---@field zone_ Zone|nil
---@field capture_ SkyLightCapture|nil
---@field sky_ ProceduralSky|nil
---@field sunNode_ Node|nil
---@field sunLight_ Light|nil
---@field fillNode_ Node|nil
---@field fillLight_ Light|nil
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
---@field currentChapterKey_ integer
---@field chapterPreset_ ChapterAtmospherePreset
---@field eraGrade_ table
---@field elapsed_ number
---@field lightsDirty_ boolean
---@field lightsInitialized_ boolean
---@field lightsRefreshedInUpdate_ boolean
local AtmosphereControllerInstance = {}
AtmosphereControllerInstance.__index = AtmosphereControllerInstance

---@class AtmosphereController
local AtmosphereController = {}

-- 昼夜辅助基线调色板（当昼夜自然流动时与当前篇章氛围协同过渡）
local TOP_DAY = Color(0.24, 0.48, 0.88)
local HOR_DAY = Color(0.72, 0.82, 0.94)
local GND_DAY = Color(0.36, 0.34, 0.30)
local TOP_RAIN = Color(0.08, 0.14, 0.22)
local HOR_RAIN = Color(0.14, 0.24, 0.32)
local SUN_DAY = Color(1.0, 0.95, 0.86)

---@type table<integer, ChapterAtmospherePreset>
local CHAPTER_ATMOSPHERES = {
    -- 2015 毕业夏夜：深暮紫蓝夏空 × 温暖钨丝琥珀主光 × 烟火暖橙点光群
    [2015] = {
        key = 2015,
        id = "era_2015_summer_night",
        label = "2015 毕业夏夜 · 钨丝琥珀",
        defaultHour = 19.6,
        forceWet = false,
        skyTop = Color(0.11, 0.11, 0.30),
        skyHorizon = Color(0.56, 0.31, 0.37),
        groundBottom = Color(0.14, 0.12, 0.16),
        skyCurve = 0.24,
        sunDiskSize = 0.0,
        sunEnergy = 0.0,
        keyDir = Vector3(-0.48, -0.44, 0.56),
        keyColor = Color(1.00, 0.72, 0.40),
        keyBrightness = 1.55,
        fillDir = Vector3(0.62, -0.36, -0.58),
        fillColor = Color(0.44, 0.48, 0.88),
        fillBrightness = 0.64,
        fogStart = 42.0,
        fogEnd = 138.0,
        fogDensity = 0.85,
        heightFogEnable = false,
        heightFogHeight = 2.0,
        heightFogDensity = 0.0,
        heightFogFalloff = 0.12,
        envDiff = 0.95,
        envSpec = 0.92,
        bloomIntensity = 0.58,
        bloomThreshold = 0.98,
        exposure = 0.18,
        vignette = 0.78,
        whiteTemp = 7000.0,
        whiteTint = 0.04,
        saturation = 1.10,
        fallbackPreset = "Dusk",
        pointStyle = {
            stall = Color(1.00, 0.62, 0.24),
            meijie = Color(1.00, 0.54, 0.22),
            cafe = Color(1.00, 0.78, 0.42),
            office = Color(0.68, 0.86, 1.00),
            led = Color(0.98, 0.42, 0.30),
            gate = Color(1.00, 0.78, 0.48),
            north = Color(0.76, 0.84, 1.00),
            stallMult = 1.12,
            otherMult = 1.00,
            stallRangeBoost = 1.0,
        },
    },

    -- 2018 霓虹步行街：深靛紫夜空 × 强珊瑚品红主侧光 × 赛博冰青补光双色撞击！
    [2018] = {
        key = 2018,
        id = "era_2018_neon_street",
        label = "2018 霓虹商街 · 珊瑚粉×赛博青",
        defaultHour = 20.8,
        forceWet = false,
        skyTop = Color(0.08, 0.05, 0.24),
        skyHorizon = Color(0.42, 0.14, 0.44),
        groundBottom = Color(0.11, 0.06, 0.17),
        skyCurve = 0.22,
        sunDiskSize = 0.0,
        sunEnergy = 0.0,
        keyDir = Vector3(-0.74, -0.38, 0.46),
        keyColor = Color(1.00, 0.28, 0.58),
        keyBrightness = 1.88,
        fillDir = Vector3(0.76, -0.34, -0.46),
        fillColor = Color(0.12, 0.88, 1.00),
        fillBrightness = 1.28,
        fogStart = 30.0,
        fogEnd = 110.0,
        fogDensity = 0.90,
        heightFogEnable = true,
        heightFogHeight = 2.2,
        heightFogDensity = 0.26,
        heightFogFalloff = 0.12,
        envDiff = 0.92,
        envSpec = 1.28,
        bloomIntensity = 0.84,
        bloomThreshold = 0.84,
        exposure = 0.24,
        vignette = 0.82,
        whiteTemp = 6400.0,
        whiteTint = 0.22,
        saturation = 1.22,
        fallbackPreset = "Night",
        pointStyle = {
            stall = Color(1.00, 0.24, 0.56),
            meijie = Color(0.14, 0.90, 1.00),
            cafe = Color(1.00, 0.42, 0.68),
            office = Color(0.18, 0.88, 1.00),
            led = Color(1.00, 0.22, 0.58),
            gate = Color(0.22, 0.86, 1.00),
            north = Color(0.88, 0.26, 0.82),
            stallMult = 1.38,
            otherMult = 1.34,
            stallRangeBoost = 1.18,
        },
    },

    -- 2020 雨夜保供街角：清透深青冷雨远雾 × 广场保供帐篷与摊位高饱和暖橘孤光，前景口罩人物与菜箱清晰可辨！
    [2020] = {
        key = 2020,
        id = "era_2020_rainy_corner",
        label = "2020 雨夜保供 · 冷雨孤灯",
        defaultHour = 21.2,
        forceWet = true,
        skyTop = Color(0.05, 0.11, 0.19),
        skyHorizon = Color(0.11, 0.21, 0.31),
        groundBottom = Color(0.06, 0.09, 0.14),
        skyCurve = 0.22,
        sunDiskSize = 0.0,
        sunEnergy = 0.0,
        keyDir = Vector3(0.38, -0.60, -0.54),
        keyColor = Color(0.42, 0.66, 0.88),
        keyBrightness = 1.12,
        fillDir = Vector3(-0.54, -0.42, 0.58),
        fillColor = Color(0.28, 0.48, 0.68),
        fillBrightness = 0.54,
        fogStart = 32.0,
        fogEnd = 108.0,
        fogDensity = 0.78,
        heightFogEnable = true,
        heightFogHeight = 2.0,
        heightFogDensity = 0.10,
        heightFogFalloff = 0.16,
        envDiff = 0.86,
        envSpec = 1.48,
        bloomIntensity = 0.68,
        bloomThreshold = 0.90,
        exposure = 0.18,
        vignette = 0.84,
        whiteTemp = 5350.0,
        whiteTint = -0.08,
        saturation = 1.04,
        fallbackPreset = "Night",
        pointStyle = {
            stall = Color(1.00, 0.48, 0.10),
            meijie = Color(0.98, 0.52, 0.14),
            cafe = Color(0.36, 0.54, 0.72),
            office = Color(0.42, 0.62, 0.80),
            led = Color(1.00, 0.52, 0.12),
            gate = Color(1.00, 0.50, 0.10),
            north = Color(0.32, 0.50, 0.70),
            stallMult = 2.10,
            otherMult = 0.50,
            stallRangeBoost = 1.45,
        },
    },

    -- 2023 科技园玻璃幕墙算力中庭：凛冽冰青钛银锐影 × 极净写字楼冷白照明
    [2023] = {
        key = 2023,
        id = "era_2023_tech_atrium",
        label = "2023 算力中庭 · 冰青钛银",
        defaultHour = 16.4,
        forceWet = false,
        skyTop = Color(0.08, 0.18, 0.34),
        skyHorizon = Color(0.28, 0.54, 0.72),
        groundBottom = Color(0.12, 0.17, 0.24),
        skyCurve = 0.22,
        sunDiskSize = 0.0,
        sunEnergy = 0.0,
        keyDir = Vector3(-0.62, -0.56, 0.44),
        keyColor = Color(0.84, 0.95, 1.00),
        keyBrightness = 2.18,
        fillDir = Vector3(0.58, -0.34, -0.62),
        fillColor = Color(0.26, 0.78, 1.00),
        fillBrightness = 0.88,
        fogStart = 44.0,
        fogEnd = 142.0,
        fogDensity = 0.74,
        heightFogEnable = false,
        heightFogHeight = 2.0,
        heightFogDensity = 0.0,
        heightFogFalloff = 0.12,
        envDiff = 1.02,
        envSpec = 1.34,
        bloomIntensity = 0.54,
        bloomThreshold = 1.00,
        exposure = 0.22,
        vignette = 0.60,
        whiteTemp = 5450.0,
        whiteTint = -0.06,
        saturation = 1.04,
        fallbackPreset = "Daytime",
        pointStyle = {
            stall = Color(0.70, 0.92, 1.00),
            meijie = Color(0.56, 0.86, 1.00),
            cafe = Color(0.86, 0.94, 1.00),
            office = Color(0.32, 0.88, 1.00),
            led = Color(0.22, 0.88, 1.00),
            gate = Color(0.68, 0.90, 1.00),
            north = Color(0.38, 0.84, 1.00),
            stallMult = 1.10,
            otherMult = 1.16,
            stallRangeBoost = 1.08,
        },
    },

    -- 2030 近未来智慧生态连廊：暮紫玫瑰金电影落日 × 柔和紫红空气薄雾 × 科技青点缀
    [2030] = {
        key = 2030,
        id = "era_2030_future_dusk",
        label = "2030 近未来黄昏 · 暮紫玫瑰金",
        defaultHour = 18.1,
        forceWet = false,
        skyTop = Color(0.26, 0.16, 0.44),
        skyHorizon = Color(0.92, 0.48, 0.56),
        groundBottom = Color(0.22, 0.16, 0.26),
        skyCurve = 0.26,
        sunDiskSize = 2.6,
        sunEnergy = 1.55,
        keyDir = Vector3(-0.76, -0.26, 0.46),
        keyColor = Color(1.00, 0.68, 0.54),
        keyBrightness = 2.08,
        fillDir = Vector3(0.66, -0.44, -0.52),
        fillColor = Color(0.52, 0.70, 0.98),
        fillBrightness = 0.92,
        fogStart = 34.0,
        fogEnd = 122.0,
        fogDensity = 0.84,
        heightFogEnable = true,
        heightFogHeight = 2.6,
        heightFogDensity = 0.24,
        heightFogFalloff = 0.10,
        envDiff = 1.04,
        envSpec = 1.12,
        bloomIntensity = 0.72,
        bloomThreshold = 0.92,
        exposure = 0.25,
        vignette = 0.66,
        whiteTemp = 7200.0,
        whiteTint = 0.22,
        saturation = 1.14,
        fallbackPreset = "Dusk",
        pointStyle = {
            stall = Color(1.00, 0.76, 0.36),
            meijie = Color(0.88, 0.54, 0.92),
            cafe = Color(1.00, 0.72, 0.56),
            office = Color(0.42, 0.88, 0.98),
            led = Color(0.44, 0.88, 1.00),
            gate = Color(0.92, 0.56, 0.76),
            north = Color(0.46, 0.82, 0.98),
            stallMult = 1.18,
            otherMult = 1.06,
            stallRangeBoost = 1.06,
        },
    },

    -- 2035 破晓晨曦南门纪念公园：低仰角黄金朝阳逆光 × 香槟金晨雾 × 淡天蓝破晓天穹！
    [2035] = {
        key = 2035,
        id = "era_2035_golden_dawn",
        label = "2035 破晓晨曦 · 黄金日出",
        defaultHour = 7.1,
        forceWet = false,
        skyTop = Color(0.30, 0.60, 0.94),
        skyHorizon = Color(1.00, 0.84, 0.58),
        groundBottom = Color(0.48, 0.40, 0.30),
        skyCurve = 0.30,
        sunDiskSize = 3.6,
        sunEnergy = 2.2,
        keyDir = Vector3(-0.82, -0.28, 0.42),
        keyColor = Color(1.00, 0.86, 0.56),
        keyBrightness = 2.95,
        fillDir = Vector3(0.64, -0.52, -0.48),
        fillColor = Color(0.74, 0.86, 1.00),
        fillBrightness = 1.08,
        fogStart = 36.0,
        fogEnd = 134.0,
        fogDensity = 0.78,
        heightFogEnable = true,
        heightFogHeight = 1.8,
        heightFogDensity = 0.22,
        heightFogFalloff = 0.12,
        envDiff = 1.18,
        envSpec = 1.05,
        bloomIntensity = 0.66,
        bloomThreshold = 0.96,
        exposure = 0.34,
        vignette = 0.42,
        whiteTemp = 7600.0,
        whiteTint = 0.06,
        saturation = 1.12,
        fallbackPreset = "Daytime",
        pointStyle = {
            stall = Color(1.00, 0.84, 0.48),
            meijie = Color(1.00, 0.82, 0.52),
            cafe = Color(1.00, 0.88, 0.62),
            office = Color(0.96, 0.90, 0.76),
            led = Color(1.00, 0.86, 0.52),
            gate = Color(1.00, 0.84, 0.48),
            north = Color(0.94, 0.88, 0.74),
            stallMult = 0.42,
            otherMult = 0.34,
            stallRangeBoost = 1.0,
        },
    },
}

---@param year integer|nil
---@return integer
local function resolveChapterKey(year)
    local y = math.floor(tonumber(year) or 2015)
    if y >= 2035 then
        return 2035
    elseif y >= 2027 then
        return 2030
    elseif y >= 2023 then
        return 2023
    elseif y >= 2020 then
        return 2020
    elseif y >= 2018 then
        return 2018
    end
    return 2015
end

---@param timeOfDay number|string|nil
---@param fallbackHour number
---@return number
local function resolveTargetHour(timeOfDay, fallbackHour)
    if type(timeOfDay) == "number" then
        return timeOfDay % 24.0
    end
    if type(timeOfDay) == "string" then
        local k = string.lower(timeOfDay)
        if k == "dawn" or k == "morning" then
            return 7.1
        elseif k == "day" or k == "noon" or k == "afternoon" then
            return 15.2
        elseif k == "dusk" or k == "sunset" then
            return 18.1
        elseif k == "night" or k == "evening" then
            return 20.8
        end
    end
    return fallbackHour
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
    zone.depthFogStart = 42.0
    zone.depthFogEnd = 138.0
    zone.depthFogDensity = 0.85
    zone.autoExposureEnabled = false
    zone.vignetteEnabled = true
    zone.vignetteIntensity = 0.78
    pcall(function()
        zone.tonemapMode = TONEMAP_MODE_AGX
        zone.tonemapExposure = 0.18
    end)
    pcall(function()
        zone.bloomMode = BLOOM_MODE_UE
        zone.bloomUEIntensity = 0.58
        zone.bloomUEThreshold = 0.98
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
    self.currentHour_ = 19.6
    self.currentWeather_ = "clear"
    self.nightFactor_ = 0.75
    self.stallBoost_ = 1.0
    self.officeAlert_ = false
    self.currentEraYear_ = 2015
    self.currentChapterKey_ = 2015
    self.chapterPreset_ = CHAPTER_ATMOSPHERES[2015]
    self.eraLedColor_ = self.chapterPreset_.pointStyle.led
    self.eraGrade_ = {
        id = self.chapterPreset_.id,
        label = self.chapterPreset_.label,
    }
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

    -- 1. 环境节点：ProceduralSky + SkyLightCapture
    self.envNode_ = scene:CreateChild("Environment")
    local zone = self.envNode_:CreateComponent("Zone") --[[@as Zone]]
    self.zone_ = zone
    configureZoneDefaults(zone)
    zone.envTextureDiffIntensity = 0.95
    zone.envTextureSpecIntensity = 0.92

    -- 主方向光（带 2 级 CSM 阴影）
    local sunNode = scene:CreateChild("SunLight")
    sunNode.direction = self.chapterPreset_.keyDir:Normalized()
    local sunLight = sunNode:CreateComponent("Light") --[[@as Light]]
    configureSunShadows(sunLight)
    self.sunNode_ = sunNode
    self.sunLight_ = sunLight

    -- 电影级双色无影补光/轮廓光（零阴影开销，塑造 2018 粉青对撞 / 2030 紫金 / 2035 天蓝反光）
    local fillNode = scene:CreateChild("EraFillLight")
    fillNode.direction = self.chapterPreset_.fillDir:Normalized()
    local fillLight = fillNode:CreateComponent("Light") --[[@as Light]]
    fillLight.lightType = LIGHT_DIRECTIONAL
    fillLight.castShadows = false
    fillLight.color = self.chapterPreset_.fillColor
    fillLight.brightness = self.chapterPreset_.fillBrightness
    self.fillNode_ = fillNode
    self.fillLight_ = fillLight

    ---@type SkyLightCapture|nil
    local capture = nil
    local okCap, rawCap = pcall(function()
        return self.envNode_:CreateComponent("SkyLightCapture")
    end)
    if okCap and rawCap ~= nil then
        capture = rawCap --[[@as SkyLightCapture]]
        capture.resolution = 64
        capture.timeSliced = true
        capture.minCaptureInterval = 0.35
        self.capture_ = capture
    end

    ---@type ProceduralSky|nil
    local sky = nil
    local okSky, rawSky = pcall(function()
        local skyNode = scene:CreateChild("ProceduralSkyNode")
        local comp = skyNode:CreateComponent("ProceduralSky") --[[@as ProceduralSky]]
        comp.sunLight = sunLight
        comp.skyCurve = 0.24
        comp.sunDiskSize = 1.2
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
            baseRange = range,
            basePos = Vector3(pos.x, pos.y, pos.z),
        }
        table.insert(self.streetLights_, rec)
        self.streetLightsById_[lid] = rec
    end

    self:ApplyEraAtmosphere(2015, 17.5)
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

--- 核心新入口：切换 6 大篇章电影级光影、天空、雾效、双方向光与后期调色
---@param year integer|nil
---@param timeOfDay? number|string
function AtmosphereControllerInstance:ApplyEraAtmosphere(year, timeOfDay)
    local y = math.floor(tonumber(year) or self.currentEraYear_ or 2015)
    local chKey = resolveChapterKey(y)
    local preset = CHAPTER_ATMOSPHERES[chKey] or CHAPTER_ATMOSPHERES[2015]

    self.currentEraYear_ = y
    self.currentChapterKey_ = chKey
    self.chapterPreset_ = preset
    self.eraLedColor_ = preset.pointStyle.led
    self.eraGrade_ = {
        id = preset.id,
        label = preset.label,
    }

    local targetHour = resolveTargetHour(timeOfDay, preset.defaultHour)
    self:_applyAtmosphereNow(targetHour, true, true)
end

--- 内部核心：按当前篇章电影预设 + 昼夜小时 + 天气实时计算全套光影/天空/雾效/后处理
---@param hour number
---@param forceLightRefresh boolean
---@param requestSkyRecapture boolean
function AtmosphereControllerInstance:_applyAtmosphereNow(hour, forceLightRefresh, requestSkyRecapture)
    local h = (tonumber(hour) or self.currentHour_ or 19.6) % 24.0
    local prevNight = self.nightFactor_
    self.currentHour_ = h

    local p = self.chapterPreset_ or CHAPTER_ATMOSPHERES[2015]
    local isRain = (self.currentWeather_ == "rain") or (p.forceWet == true)
    local isMidDay = (h >= 9.5 and h <= 15.8)

    local angle = (h - 6.0) / 12.0 * math.pi
    local sunElev = math.sin(angle)
    local dayWeight = smoothstep(-0.08, 0.34, sunElev)
    local nightFactor = 1.0 - smoothstep(-0.02, 0.25, sunElev)
    if p.key == 2018 or p.key == 2020 then
        nightFactor = math.max(nightFactor, 0.85)
    elseif p.key == 2035 then
        nightFactor = math.min(nightFactor, 0.28)
    elseif isRain then
        nightFactor = math.max(nightFactor, 0.72)
    end
    self.nightFactor_ = nightFactor

    -- 1. 主方向光 & 电影无影补光/轮廓光（强保留每个篇章独一无二的色彩戏剧性！）
    local dayLift = (p.key == 2015 and isMidDay and not isRain) and (dayWeight * 0.42) or 0.0
    if self.sunNode_ ~= nil and self.sunLight_ ~= nil then
        local keyDir = p.keyDir:Normalized()
        if p.key == 2015 and sunElev > 0.28 and not isRain then
            keyDir = Vector3(-math.cos(angle), -math.max(0.28, sunElev), 0.42):Normalized()
        end
        self.sunNode_.direction = keyDir

        local keyCol = p.keyColor
        if dayLift > 0.01 then
            keyCol = keyCol:Lerp(SUN_DAY, dayLift)
        end
        if isRain and p.key ~= 2020 then
            keyCol = keyCol:Lerp(Color(0.54, 0.68, 0.84), 0.42)
        end
        self.sunLight_.color = keyCol

        local rainMult = (isRain and p.key ~= 2020) and 0.68 or 1.0
        local dayBrightBoost = 1.0 + dayLift * 0.75
        self.sunLight_.brightness = p.keyBrightness * dayBrightBoost * rainMult
    end

    if self.fillNode_ ~= nil and self.fillLight_ ~= nil then
        self.fillNode_.direction = p.fillDir:Normalized()
        local fillCol = p.fillColor
        if isRain and p.key ~= 2020 then
            fillCol = fillCol:Lerp(Color(0.38, 0.52, 0.68), 0.35)
        end
        self.fillLight_.color = fillCol
        self.fillLight_.brightness = p.fillBrightness
    end

    -- 2. 天空渐变与雾色（地平线色 == 雾色，彻底消除天际接缝）
    local topCol = p.skyTop
    local horCol = p.skyHorizon
    local gndCol = p.groundBottom
    if dayLift > 0.01 then
        topCol = topCol:Lerp(TOP_DAY, dayLift * 0.65)
        horCol = horCol:Lerp(HOR_DAY, dayLift * 0.55)
        gndCol = gndCol:Lerp(GND_DAY, dayLift * 0.50)
    end
    if isRain and p.key ~= 2020 then
        topCol = topCol:Lerp(TOP_RAIN, 0.55)
        horCol = horCol:Lerp(HOR_RAIN, 0.55)
    end

    if self.sky_ ~= nil then
        self.sky_.skyTopColor = topCol
        self.sky_.skyHorizonColor = horCol
        self.sky_.groundHorizonColor = horCol
        self.sky_.groundBottomColor = gndCol
        self.sky_.skyCurve = p.skyCurve
        self.sky_.sunDiskSize = p.sunDiskSize
        self.sky_.sunEnergy = p.sunEnergy
    end

    if self.useFallbackLightGroup_ then
        local targetPreset = p.fallbackPreset
        if p.key == 2015 and isMidDay and not isRain then
            targetPreset = "Daytime"
        end
        self:_loadFallbackLightGroup(targetPreset)
    end

    -- 3. Zone 雾效、高度雾、UE Bloom、曝光、暗角与电影级色温调色
    if self.zone_ ~= nil then
        local z = self.zone_
        z.fogColor = horCol
        z.depthFogEnable = true
        z.depthFogStart = (isRain and p.key ~= 2020) and math.min(p.fogStart, 28.0) or p.fogStart
        z.depthFogEnd = (isRain and p.key ~= 2020) and math.min(p.fogEnd, 96.0) or p.fogEnd
        z.depthFogDensity = p.fogDensity
        z.envTextureDiffIntensity = p.envDiff
        z.envTextureSpecIntensity = isRain and math.max(p.envSpec, 1.38) or p.envSpec
        z.vignetteEnabled = true
        z.vignetteIntensity = p.vignette

        pcall(function()
            z.heightFogEnable = p.heightFogEnable
            z.heightFogHeight = p.heightFogHeight
            z.heightFogDensity = p.heightFogDensity
            z.heightFogFalloff = p.heightFogFalloff
        end)
        pcall(function()
            z.bloomMode = BLOOM_MODE_UE
            z.bloomUEIntensity = p.bloomIntensity
            z.bloomUEThreshold = p.bloomThreshold
        end)
        pcall(function()
            z.tonemapMode = TONEMAP_MODE_AGX
            z.tonemapExposure = p.exposure
            z.whiteTemp = p.whiteTemp
            z.whiteTint = p.whiteTint
            z.colorSaturation = Vector4(1.0, 1.0, 1.0, p.saturation)
        end)
    end

    if requestSkyRecapture and self.capture_ ~= nil then
        pcall(function()
            self.capture_:RequestCapture()
        end)
    end

    MaterialLibrary.SetRainWetness(isRain)

    local nightDelta = math.abs(self.nightFactor_ - prevNight)
    if forceLightRefresh or not self.lightsInitialized_ then
        self:_refreshStreetLights()
        self.lightsInitialized_ = true
        self.lightsDirty_ = false
        self.lightsRefreshedInUpdate_ = false
    elseif self.lightsRefreshedInUpdate_ and nightDelta <= 0.02 then
        self.lightsDirty_ = true
        self.lightsRefreshedInUpdate_ = false
    elseif nightDelta > 0.0005 or self.lightsDirty_ then
        self:_refreshStreetLights()
        self.lightsDirty_ = false
        self.lightsRefreshedInUpdate_ = false
    end
end

--- 设置游戏内小时（0..24），保留当前篇章电影调性并平滑更新太阳/点光源
---@param hour number
---@param forceLightRefresh? boolean
function AtmosphereControllerInstance:SetTimeOfDay(hour, forceLightRefresh)
    self:_applyAtmosphereNow(hour, forceLightRefresh == true, false)
end

--- 更新 7 盏无影街区点光强度与颜色（按 6 大篇章差异化重染色）
function AtmosphereControllerInstance:_refreshStreetLights()
    local p = self.chapterPreset_ or CHAPTER_ATMOSPHERES[2015]
    local ps = p.pointStyle
    local level = (p.key == 2035) and 0.42 or (0.34 + 0.66 * self.nightFactor_)
    local flicker = 1.0 + math.sin(self.elapsed_ * 7.5) * 0.05 + math.sin(self.elapsed_ * 13.0) * 0.03
    local neonPulse = 1.0 + math.sin(self.elapsed_ * 4.2) * 0.08

    for _, rec in ipairs(self.streetLights_) do
        local col = rec.baseColor
        local mult = level * (ps.otherMult or 1.0)
        local range = rec.baseRange

        if rec.id == "stall_main" or rec.id == "light_player_stall" then
            col = ps.stall or rec.baseColor
            mult = math.max(0.65, level) * self.stallBoost_ * (ps.stallMult or 1.0) * flicker
            range = rec.baseRange * (ps.stallRangeBoost or 1.0)
        elseif rec.id == "meijie_warm" or rec.id == "light_meijie_stall" then
            col = ps.meijie or rec.baseColor
            mult = level * (p.key == 2020 and 0.72 or (ps.otherMult or 1.0)) * flicker
        elseif rec.id == "light_aurora_cafe" then
            col = ps.cafe or rec.baseColor
        elseif rec.id == "era_led" or rec.id == "light_crossroads_led" or rec.eraDriven then
            col = ps.led or self.eraLedColor_
            if p.key == 2018 then
                mult = mult * neonPulse
            elseif p.key == 2020 then
                -- 2020 雨夜中央保供区同步点亮高饱和暖橘孤光！
                mult = 1.65 * flicker
                range = rec.baseRange * 1.32
            end
        elseif rec.id == "light_south_gate" then
            col = ps.gate or rec.baseColor
            if p.key == 2020 then
                -- 2020 雨夜保供帐篷与广场中心点亮高饱和暖橘孤光，在深蓝冷雨中拉出强烈冷暖戏剧反差！
                rec.node.position = Vector3(0.0, 3.8, -20.5)
                mult = 2.65 * flicker
                range = math.max(24.0, rec.baseRange * 1.65)
            else
                rec.node.position = rec.basePos
            end
        elseif rec.id == "light_nebula_north" then
            col = ps.north or rec.baseColor
        elseif rec.id == "office_tech" or rec.id == "light_incubator_office" then
            if self.officeAlert_ then
                local pulse = 0.55 + 0.45 * math.sin(self.elapsed_ * 6.0)
                col = rec.alertColor or Color(1.0, 0.22, 0.20)
                mult = 0.95 + 0.75 * pulse
            else
                col = ps.office or rec.baseColor
                mult = (p.key == 2020) and 0.58 or math.max(1.15, level * (ps.otherMult or 1.0) * 1.35)
            end
        end

        rec.light.color = col
        rec.light.range = range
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
    self:_applyAtmosphereNow(self.currentHour_, true, true)
end

--- 兼容旧接口：根据年份切换 6 大篇章电影光影与色温（保留当前小时或交由 ApplyEraAtmosphere 设定默认时段）
---@param year integer
function AtmosphereControllerInstance:SetEraLightTint(year)
    local y = math.floor(tonumber(year) or 2015)
    local chKey = resolveChapterKey(y)
    local preset = CHAPTER_ATMOSPHERES[chKey] or CHAPTER_ATMOSPHERES[2015]
    self.currentEraYear_ = y
    self.currentChapterKey_ = chKey
    self.chapterPreset_ = preset
    self.eraLedColor_ = preset.pointStyle.led
    self.eraGrade_ = {
        id = preset.id,
        label = preset.label,
    }
    self:_applyAtmosphereNow(self.currentHour_, true, true)
    self.lightsDirty_ = false
end

--- 获取当前生效的年代色温档信息
---@return { year: integer, chapter: integer, id: string, label: string }
function AtmosphereControllerInstance:GetEraColorGrade()
    local p = self.chapterPreset_ or CHAPTER_ATMOSPHERES[2015]
    return {
        year = self.currentEraYear_ or 2015,
        chapter = self.currentChapterKey_ or 2015,
        id = p.id,
        label = p.label,
    }
end

--- 获取当前激活的 6 大篇章键（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
---@return integer
function AtmosphereControllerInstance:GetActiveChapterKey()
    return self.currentChapterKey_ or 2015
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
        self.stallBoost_ = 0.78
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
    if self.lightsDirty_ or self.nightFactor_ > 0.25 or self.officeAlert_ or self.currentChapterKey_ == 2018 then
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
