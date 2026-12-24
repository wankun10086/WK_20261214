-- ============================================================================
-- scripts/world/MaterialLibrary.lua
-- 三层零白模 PBR 材质与运行时中文招牌图集管理：
--   层一：引擎内置 35+ 预制 PBR 材质库 (uuid://)
--   层二：TextureBaker GPU 实时烘焙 PBR 材质 (SetMaxSize=512, 移动端关 detile)
--   层三：VertexColorPBR (PropBuilder 顶点色+污渍) + HDR 自发光 + DecalAtlas 中文招牌合批
-- ============================================================================

local GameConfig = require("config.GameConfig")

---@class CharacterOutfitSlot
---@field model AnimatedModel
---@field index integer

---@class CharacterOutfitTarget
---@field topSlots CharacterOutfitSlot[]
---@field bottomSlots CharacterOutfitSlot[]

---@class MaterialLibraryModule
local MaterialLibrary = {}

---@type table<string, Material>
local cacheMap_ = {}
---@type boolean
local initialized_ = false
---@type boolean
local outfitSlotLogged_ = false
---@type DecalAtlas|nil
local decalAtlas_ = nil
---@type Material|nil
local decalSharedMat_ = nil
---@type boolean
local decalReady_ = false
---@type table|nil
local textureBaker_ = nil
---@type boolean
local bakerAvailable_ = false
---@type boolean
local rainWet_ = false
---@type table<string, { dryRoughness: number }>
local wetGroundSpecs_ = {
    stone_paving = { dryRoughness = 0.78 },
    stone_paving_2 = { dryRoughness = 0.80 },
    sidewalk = { dryRoughness = 0.82 },
    terracotta = { dryRoughness = 0.76 },
}

--- 安全加载 TextureBaker
---@return table|nil
local function loadTextureBaker()
    if textureBaker_ ~= nil then
        return textureBaker_
    end
    local ok, mod = pcall(require, "urhox-libs/Rendering/TextureBaker")
    if ok and type(mod) == "table" and type(mod.CreateMaterial) == "function" then
        textureBaker_ = mod
        bakerAvailable_ = true
        pcall(function()
            if type(mod.SetMaxSize) == "function" then
                mod.SetMaxSize(GameConfig.BUDGET.TextureBakerMaxSize)
            end
        end)
        return mod
    end
    bakerAvailable_ = false
    return nil
end

--- 创建基础不透明纯色 PBR 材质（使用唯一合法无贴图 Technique）
---@param color Color
---@param roughness? number
---@param metallic? number
---@param emissive? Vector3|Color
---@return Material
function MaterialLibrary.CreateSolidPBR(color, roughness, metallic, emissive)
    local mat = Material:new()
    ---@type Technique|nil
    local tech = cache:GetResource("Technique", "Techniques/PBR/PBRNoTexture.xml")
    if tech ~= nil then
        mat:SetTechnique(0, tech)
    end
    mat:SetShaderParameter("MatDiffColor", Variant(color))
    mat:SetShaderParameter("MatSpecColor", Variant(Color(0.5, 0.5, 0.5, 1.0)))
    mat:SetShaderParameter("Roughness", Variant(roughness or 0.65))
    mat:SetShaderParameter("Metallic", Variant(metallic or 0.0))
    if emissive ~= nil then
        mat:SetShaderParameter("MatEmissiveColor", Variant(emissive))
    end
    return mat
end

--- 创建半透明发光 PBR 材质（用于发光建造圈、光柱、玻璃窗等）
---@param color Color
---@param alpha number
---@param emissive? Vector3|Color
---@param doubleSided? boolean
---@return Material
function MaterialLibrary.CreateAlphaEmissive(color, alpha, emissive, doubleSided)
    local mat = Material:new()
    ---@type Technique|nil
    local tech = cache:GetResource("Technique", "Techniques/PBR/PBRNoTextureAlpha.xml")
    if tech ~= nil then
        mat:SetTechnique(0, tech)
    end
    mat:SetShaderParameter("MatDiffColor", Variant(Color(color.r, color.g, color.b, alpha or 0.45)))
    mat:SetShaderParameter("MatSpecColor", Variant(Color(0.25, 0.25, 0.25, 1.0)))
    mat:SetShaderParameter("Roughness", Variant(0.25))
    mat:SetShaderParameter("Metallic", Variant(0.0))
    if emissive ~= nil then
        mat:SetShaderParameter("MatEmissiveColor", Variant(emissive))
    end
    if doubleSided then
        mat.cullMode = CULL_NONE
    end
    return mat
end

--- 创建 HDR 自发光霓虹/灯罩材质（配合 Zone UE Bloom 发光）
---@param r number
---@param g number
---@param b number
---@param intensity? number
---@return Material
function MaterialLibrary.CreateEmissive(r, g, b, intensity)
    local boost = intensity or 3.5
    local mat = MaterialLibrary.CreateSolidPBR(
        Color(math.min(1.0, r), math.min(1.0, g), math.min(1.0, b), 1.0),
        0.2,
        0.0,
        Vector3(r * boost, g * boost, b * boost)
    )
    return mat
end

--- 创建支持 PropBuilder 顶点色与污渍的 PBR SurfaceShader 材质（仅用于带顶点色网格！）
---@param baseColor Color
---@param roughness number
---@param metallic number
---@param emissive? Vector3
---@return Material
local function createVertexColorPBR(baseColor, roughness, metallic, emissive)
    local mat = Material:new()
    local ok = false
    pcall(function()
        ok = mat:SetSurfaceShader("Shaders/BLGL/VertexColorPBR.shader")
    end)
    if ok then
        mat:SetShaderParameter("base_color", Variant(baseColor))
        mat:SetShaderParameter("roughness_value", Variant(roughness))
        mat:SetShaderParameter("metallic_value", Variant(metallic))
        if emissive then
            mat:SetShaderParameter("emissive_color", Variant(emissive))
        else
            mat:SetShaderParameter("emissive_color", Variant(Vector3(0.0, 0.0, 0.0)))
        end
        return mat
    end
    return MaterialLibrary.CreateSolidPBR(baseColor, roughness, metallic, emissive)
end

--- 安全加载内置 uuid:// PBR 材质，失败回退程序化 PBR
---@param uuid string
---@param fallbackColor Color
---@param roughness? number
---@param metallic? number
---@param cloneLocal? boolean
---@return Material
local function loadBuiltinPBR(uuid, fallbackColor, roughness, metallic, cloneLocal)
    if type(uuid) == "string" and uuid ~= "" then
        local ok, res = pcall(function()
            return cache:GetResource("Material", uuid)
        end)
        if ok and res ~= nil then
            local mat = res --[[@as Material]]
            if cloneLocal then
                local okClone, cloned = pcall(function()
                    return mat:Clone()
                end)
                if okClone and cloned ~= nil then
                    return cloned --[[@as Material]]
                end
            end
            return mat
        end
    end
    return MaterialLibrary.CreateSolidPBR(fallbackColor, roughness or 0.72, metallic or 0.0)
end

--- 安全调用 TextureBaker.CreateMaterial（统一关 detile 适配移动端）
---@param presetName string
---@param opts? table
---@param fallbackColor Color
---@param fallbackRough? number
---@param fallbackMetal? number
---@return Material
local function loadBakedPBR(presetName, opts, fallbackColor, fallbackRough, fallbackMetal)
    local baker = loadTextureBaker()
    if baker ~= nil then
        local merged = {}
        if type(opts) == "table" then
            for k, v in pairs(opts) do
                merged[k] = v
            end
        end
        merged.detile = false
        local ok, mat = pcall(baker.CreateMaterial, presetName, merged)
        if ok and mat ~= nil then
            return mat --[[@as Material]]
        end
    end
    if opts and opts.vertexColor then
        return createVertexColorPBR(fallbackColor, fallbackRough or 0.7, fallbackMetal or 0.0)
    end
    return MaterialLibrary.CreateSolidPBR(fallbackColor, fallbackRough or 0.7, fallbackMetal or 0.0)
end

--- 内部辅助：用 NanoVG 画带外框的招牌背景
---@param vg NVGContextWrapper
---@param w integer
---@param h integer
---@param bg NVGcolor
---@param border NVGcolor
---@param radius? number
local function drawSignCard(vg, w, h, bg, border, radius)
    local r = radius or 8
    nvgBeginPath(vg)
    nvgRoundedRect(vg, 4, 4, w - 8, h - 8, r)
    nvgFillColor(vg, bg)
    nvgFill(vg)
    nvgStrokeWidth(vg, 4)
    nvgStrokeColor(vg, border)
    nvgStroke(vg)
end

--- 构建 2048x2048 单批次运行时中文招牌图集 (DecalAtlas)
local function buildDecalAtlas()
    local okReq, DecalAtlas = pcall(require, "urhox-libs/Rendering/DecalAtlas")
    if not okReq or type(DecalAtlas) ~= "table" then
        print("[MaterialLibrary] DecalAtlas unavailable, using solid fallback")
        decalReady_ = false
        return
    end

    local okNew, rawAtlas = pcall(DecalAtlas.new, {
        size = GameConfig.BUDGET.DecalAtlasSize,
        fonts = {
            regular = "Fonts/MiSans-Regular.ttf",
            bold = "Fonts/MiSans-Bold.ttf",
        },
    })
    if not okNew or rawAtlas == nil then
        print("[MaterialLibrary] DecalAtlas.new failed")
        decalReady_ = false
        return
    end
    local atlas = rawAtlas --[[@as DecalAtlas]]

    local T = DecalAtlas.Text

    -- 1. 时代 LED 大屏 (2015 / 2018)
    atlas:Add("era_screen_2015", 304, 152, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(135, 32, 28, 255), nvgRGBA(255, 206, 86, 255), 10)
        T(vg, "2015 · 毕业季", w * 0.5, 42, { size = 34, color = nvgRGBA(255, 224, 118, 255), maxWidth = w - 28 })
        T(vg, "扫码出摊 / 满20减18", w * 0.5, 92, { size = 30, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 24 })
        T(vg, "大学城夜市 · 极光创业沙龙", w * 0.5, 130, { size = 20, font = "regular", color = nvgRGBA(255, 220, 200, 255), maxWidth = w - 24 })
    end, { roughness = 0.25 })

    atlas:Add("era_screen_2018", 304, 152, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(44, 24, 78, 255), nvgRGBA(255, 159, 67, 255), 10)
        T(vg, "2018 · 短视频元年", w * 0.5, 42, { size = 32, color = nvgRGBA(255, 184, 77, 255), maxWidth = w - 28 })
        T(vg, "30秒上热门 · 爆单满街", w * 0.5, 92, { size = 29, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 24 })
        T(vg, "抖抖探店打卡 · 新风口开启", w * 0.5, 130, { size = 20, font = "regular", color = nvgRGBA(140, 228, 255, 255), maxWidth = w - 24 })
    end, { roughness = 0.25 })

    -- 2. 大学南门拱门横幅 (2015 / 2018)
    atlas:Add("arch_2015", 340, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(178, 34, 34, 255), nvgRGBA(255, 215, 92, 255), 6)
        T(vg, "2015届毕业快乐 · 青春不散场", w * 0.5, h * 0.5, { size = 30, color = nvgRGBA(255, 234, 140, 255), maxWidth = w - 24 })
    end, { roughness = 0.7 })

    atlas:Add("arch_2018", 340, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(36, 98, 178, 255), nvgRGBA(130, 224, 255, 255), 6)
        T(vg, "校友返校季 · 奔赴新风口", w * 0.5, h * 0.5, { size = 30, color = nvgRGBA(245, 250, 255, 255), maxWidth = w - 24 })
    end, { roughness = 0.7 })

    -- 3. 夜市招牌与扫码牌
    atlas:Add("stall_lv1_sign", 240, 84, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(248, 214, 122, 255), nvgRGBA(192, 52, 36, 255), 8)
        T(vg, "老铁烤冷面", w * 0.5, 32, { size = 32, color = nvgRGBA(168, 28, 24, 255), maxWidth = w - 20 })
        T(vg, "原味¥8 · 加蛋¥11 · 满配¥15", w * 0.5, 64, { size = 18, font = "regular", color = nvgRGBA(58, 34, 24, 255), maxWidth = w - 16 })
    end, { roughness = 0.5 })

    atlas:Add("stall_lv2_neon", 288, 92, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(32, 18, 54, 255), nvgRGBA(255, 118, 72, 255), 10)
        T(vg, "老铁烤冷面 · 夜市王牌", w * 0.5, 36, { size = 30, color = nvgRGBA(255, 224, 102, 255), maxWidth = w - 20 })
        T(vg, "秘制双酱 · 扫码即走", w * 0.5, 70, { size = 20, color = nvgRGBA(102, 240, 232, 255), maxWidth = w - 20 })
    end, { roughness = 0.25 })

    atlas:Add("qr_stand", 112, 144, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(248, 250, 248, 255), nvgRGBA(34, 178, 98, 255), 8)
        nvgBeginPath(vg)
        nvgRect(vg, 16, 16, 80, 68)
        nvgFillColor(vg, nvgRGBA(24, 32, 38, 255))
        nvgFill(vg)
        nvgBeginPath(vg)
        nvgRect(vg, 24, 24, 20, 20)
        nvgRect(vg, 68, 24, 20, 20)
        nvgRect(vg, 24, 56, 20, 20)
        nvgRect(vg, 52, 46, 26, 26)
        nvgFillColor(vg, nvgRGBA(244, 248, 244, 255))
        nvgFill(vg)
        T(vg, "扫码付款", w * 0.5, 104, { size = 20, color = nvgRGBA(22, 142, 76, 255), maxWidth = w - 14 })
        T(vg, "钱袋/微讯", w * 0.5, 126, { size = 16, font = "regular", color = nvgRGBA(46, 98, 180, 255), maxWidth = w - 14 })
    end, { roughness = 0.4 })

    atlas:Add("meijie_sign", 240, 84, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(196, 52, 86, 255), nvgRGBA(255, 224, 140, 255), 8)
        T(vg, "梅姐十年铁板炒粉", w * 0.5, 34, { size = 26, color = nvgRGBA(255, 246, 214, 255), maxWidth = w - 18 })
        T(vg, "老味道 · 锅气足", w * 0.5, 64, { size = 18, font = "regular", color = nvgRGBA(255, 210, 170, 255), maxWidth = w - 18 })
    end, { roughness = 0.55 })

    atlas:Add("laochen_sign", 208, 76, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(36, 76, 134, 255), nvgRGBA(240, 246, 255, 255), 6)
        T(vg, "夜市网格服务亭", w * 0.5, 28, { size = 24, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 16 })
        T(vg, "规范经营 · 便民疏导", w * 0.5, 56, { size = 16, font = "regular", color = nvgRGBA(190, 222, 255, 255), maxWidth = w - 16 })
    end, { roughness = 0.5 })

    atlas:Add("supply_sign", 224, 80, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(218, 114, 42, 255), nvgRGBA(255, 240, 200, 255), 6)
        T(vg, "冷面食材批发点", w * 0.5, 30, { size = 26, color = nvgRGBA(255, 252, 240, 255), maxWidth = w - 16 })
        T(vg, "20份¥60 · 新鲜直供", w * 0.5, 58, { size = 18, font = "regular", color = nvgRGBA(255, 236, 184, 255), maxWidth = w - 16 })
    end, { roughness = 0.55 })

    -- 4. 极光咖啡馆 / 孵化楼 / 写字楼 / 自习室 / 公告栏 / 白板
    atlas:Add("cafe_sign", 272, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(58, 38, 26, 255), nvgRGBA(240, 194, 112, 255), 8)
        T(vg, "极光咖啡馆", w * 0.5, 34, { size = 32, color = nvgRGBA(252, 218, 146, 255), maxWidth = w - 20 })
        T(vg, "AURORA · 创业沙龙", w * 0.5, 66, { size = 18, font = "regular", color = nvgRGBA(228, 206, 178, 255), maxWidth = w - 20 })
    end, { roughness = 0.4 })

    atlas:Add("office_sign", 272, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(24, 52, 96, 255), nvgRGBA(92, 198, 255, 255), 8)
        T(vg, "创客孵化楼 101", w * 0.5, 34, { size = 30, color = nvgRGBA(238, 248, 255, 255), maxWidth = w - 20 })
        T(vg, "开放式工位 · 首月¥8000", w * 0.5, 66, { size = 18, font = "regular", color = nvgRGBA(130, 220, 255, 255), maxWidth = w - 20 })
    end, { roughness = 0.35 })

    atlas:Add("nebula_sign", 272, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(28, 36, 52, 255), nvgRGBA(104, 178, 255, 255), 6)
        T(vg, "星云科技大厦", w * 0.5, 34, { size = 32, color = nvgRGBA(220, 238, 255, 255), maxWidth = w - 20 })
        T(vg, "NEBULA TECH", w * 0.5, 66, { size = 18, spacing = 3, color = nvgRGBA(118, 194, 255, 255), maxWidth = w - 20 })
    end, { roughness = 0.3 })

    atlas:Add("study_sign", 208, 76, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(32, 88, 68, 255), nvgRGBA(224, 240, 212, 255), 6)
        T(vg, "静心考公自习室", w * 0.5, 28, { size = 24, color = nvgRGBA(244, 252, 238, 255), maxWidth = w - 16 })
        T(vg, "24H 刷题备考", w * 0.5, 56, { size = 16, font = "regular", color = nvgRGBA(190, 236, 206, 255), maxWidth = w - 16 })
    end, { roughness = 0.55 })

    atlas:Add("job_board", 224, 124, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(168, 124, 78, 255), nvgRGBA(88, 56, 32, 255), 6)
        nvgBeginPath(vg)
        nvgRect(vg, 16, 46, 58, 60)
        nvgFillColor(vg, nvgRGBA(252, 246, 218, 255))
        nvgFill(vg)
        nvgBeginPath(vg)
        nvgRect(vg, 84, 46, 58, 60)
        nvgFillColor(vg, nvgRGBA(222, 242, 255, 255))
        nvgFill(vg)
        nvgBeginPath(vg)
        nvgRect(vg, 152, 46, 56, 60)
        nvgFillColor(vg, nvgRGBA(255, 228, 216, 255))
        nvgFill(vg)
        T(vg, "2015 毕业招工/创业榜", w * 0.5, 24, { size = 20, color = nvgRGBA(255, 246, 224, 255), maxWidth = w - 18 })
        T(vg, "夜市", 45, 76, { size = 18, color = nvgRGBA(140, 48, 28, 255) })
        T(vg, "创业", 113, 76, { size = 18, color = nvgRGBA(28, 78, 156, 255) })
        T(vg, "招贤", 180, 76, { size = 18, color = nvgRGBA(156, 42, 62, 255) })
    end, { roughness = 0.7 })

    atlas:Add("whiteboard_notes", 224, 124, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(244, 248, 252, 255), nvgRGBA(92, 112, 138, 255), 6)
        T(vg, "微光工具 v0.1 排期", w * 0.5, 24, { size = 20, color = nvgRGBA(30, 52, 86, 255), maxWidth = w - 18 })
        nvgBeginPath(vg)
        nvgRect(vg, 18, 44, 56, 56)
        nvgFillColor(vg, nvgRGBA(255, 232, 118, 255))
        nvgFill(vg)
        nvgBeginPath(vg)
        nvgRect(vg, 84, 44, 56, 56)
        nvgFillColor(vg, nvgRGBA(144, 232, 186, 255))
        nvgFill(vg)
        nvgBeginPath(vg)
        nvgRect(vg, 150, 44, 56, 56)
        nvgFillColor(vg, nvgRGBA(255, 178, 168, 255))
        nvgFill(vg)
        T(vg, "原型", 46, 72, { size = 16, color = nvgRGBA(52, 42, 20, 255) })
        T(vg, "上线", 112, 72, { size = 16, color = nvgRGBA(20, 68, 44, 255) })
        T(vg, "Bug!", 178, 72, { size = 16, color = nvgRGBA(120, 26, 26, 255) })
    end, { roughness = 0.45 })

    -- 5. 时代小标牌 / 纪念碑 / 封条 / 打卡牌
    atlas:Add("waimai_flag", 144, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(224, 54, 46, 255), nvgRGBA(255, 224, 96, 255), 6)
        T(vg, "满20减18", w * 0.5, 32, { size = 26, color = nvgRGBA(255, 236, 112, 255), maxWidth = w - 12 })
        T(vg, "美食团外卖", w * 0.5, 64, { size = 18, font = "regular", color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 12 })
    end, { roughness = 0.65 })

    atlas:Add("dou_arrow", 208, 80, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(36, 20, 56, 255), nvgRGBA(255, 110, 160, 255), 8)
        T(vg, "30秒抖抖探店", w * 0.5, 28, { size = 24, color = nvgRGBA(255, 214, 96, 255), maxWidth = w - 16 })
        T(vg, "打卡人气王 >>>", w * 0.5, 56, { size = 18, color = nvgRGBA(96, 240, 248, 255), maxWidth = w - 16 })
    end, { roughness = 0.3 })

    atlas:Add("monument_plaque", 208, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(44, 48, 60, 255), nvgRGBA(232, 196, 108, 255), 6)
        T(vg, "平行人生纪念碑", w * 0.5, 32, { size = 24, color = nvgRGBA(250, 222, 138, 255), maxWidth = w - 16 })
        T(vg, "2015 毕业那年", w * 0.5, 62, { size = 18, font = "regular", color = nvgRGBA(220, 226, 238, 255), maxWidth = w - 16 })
    end, { roughness = 0.35, metallic = 0.3 })

    atlas:Add("bankrupt_seal", 208, 72, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(250, 244, 242, 255), nvgRGBA(210, 38, 44, 255), 4)
        T(vg, "暂封待盘", w * 0.5, h * 0.5, { size = 34, color = nvgRGBA(210, 32, 38, 255), maxWidth = w - 20 })
    end, { roughness = 0.75 })

    -- 6. 街区建筑临街橱窗与公交站牌（消除纯白空窗块，强化中文市井标识）
    atlas:Add("bus_stop_sign", 224, 112, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(22, 46, 84, 255), nvgRGBA(120, 192, 255, 255), 8)
        nvgBeginPath(vg)
        nvgRect(vg, 12, 12, w - 24, 34)
        nvgFillColor(vg, nvgRGBA(36, 98, 178, 255))
        nvgFill(vg)
        T(vg, "大学城南门站", w * 0.5, 29, { size = 24, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 28 })
        T(vg, "108路 · 大学城夜市专线", w * 0.5, 66, { size = 18, color = nvgRGBA(255, 224, 118, 255), maxWidth = w - 22 })
        T(vg, "南门 — 夜市 — 孵化楼 — 末班23:30", w * 0.5, 92, { size = 14, font = "regular", color = nvgRGBA(198, 226, 255, 255), maxWidth = w - 20 })
    end, { roughness = 0.35 })

    atlas:Add("kiosk_recruit_sign", 208, 96, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(28, 72, 128, 255), nvgRGBA(255, 206, 86, 255), 8)
        T(vg, "大学生兼职招聘亭", w * 0.5, 32, { size = 24, color = nvgRGBA(255, 236, 138, 255), maxWidth = w - 18 })
        T(vg, "日结兼职 · 实习内推", w * 0.5, 62, { size = 18, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 18 })
        T(vg, "现场面试 · 扫码登记", w * 0.5, 82, { size = 14, font = "regular", color = nvgRGBA(182, 224, 255, 255), maxWidth = w - 18 })
    end, { roughness = 0.45 })

    atlas:Add("study_window_poster", 224, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(36, 92, 72, 255), nvgRGBA(218, 240, 208, 255), 6)
        T(vg, "沉浸自习 · 静心上岸", w * 0.5, 32, { size = 24, color = nvgRGBA(250, 252, 242, 255), maxWidth = w - 18 })
        T(vg, "独立台灯 · 高速WiFi · 24H开放", w * 0.5, 64, { size = 16, font = "regular", color = nvgRGBA(196, 238, 212, 255), maxWidth = w - 18 })
    end, { roughness = 0.5 })

    atlas:Add("realty_sign", 224, 84, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(34, 46, 72, 255), nvgRGBA(244, 198, 92, 255), 6)
        T(vg, "安居房产中介", w * 0.5, 30, { size = 28, color = nvgRGBA(255, 224, 124, 255), maxWidth = w - 18 })
        T(vg, "学区租房 · 商铺转让 · 拎包入住", w * 0.5, 62, { size = 16, font = "regular", color = nvgRGBA(232, 238, 248, 255), maxWidth = w - 18 })
    end, { roughness = 0.4 })

    -- 7. Phase 3 多年代 LED 大屏 (2020 / 2023 / 2030 / 2035)
    atlas:Add("era_screen_2020", 304, 152, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(20, 62, 68, 255), nvgRGBA(102, 224, 152, 255), 10)
        T(vg, "2020 · 韧性年代", w * 0.5, 42, { size = 34, color = nvgRGBA(134, 246, 178, 255), maxWidth = w - 28 })
        T(vg, "社区团购 · 暖心保供", w * 0.5, 92, { size = 30, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 24 })
        T(vg, "烟火不熄 · 城市露营与新能源", w * 0.5, 130, { size = 20, font = "regular", color = nvgRGBA(184, 244, 226, 255), maxWidth = w - 24 })
    end, { roughness = 0.25 })

    atlas:Add("era_screen_2023", 304, 152, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(36, 26, 76, 255), nvgRGBA(72, 224, 255, 255), 10)
        T(vg, "2023 · AI 纪元", w * 0.5, 42, { size = 34, color = nvgRGBA(104, 236, 255, 255), maxWidth = w - 28 })
        T(vg, "一人公司 · 算力平权", w * 0.5, 92, { size = 30, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 24 })
        T(vg, "灵犀智能体 · 街头烟火重启", w * 0.5, 130, { size = 20, font = "regular", color = nvgRGBA(218, 198, 255, 255), maxWidth = w - 24 })
    end, { roughness = 0.25 })

    atlas:Add("era_screen_2030", 304, 152, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(16, 42, 82, 255), nvgRGBA(92, 236, 255, 255), 10)
        T(vg, "2030 · 近未来", w * 0.5, 42, { size = 34, color = nvgRGBA(118, 244, 255, 255), maxWidth = w - 28 })
        T(vg, "无人机配送 · 智慧街区", w * 0.5, 92, { size = 30, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 24 })
        T(vg, "十五载征程 · 明日已来", w * 0.5, 130, { size = 20, font = "regular", color = nvgRGBA(174, 228, 255, 255), maxWidth = w - 24 })
    end, { roughness = 0.25 })

    atlas:Add("era_screen_2035", 304, 152, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(136, 28, 34, 255), nvgRGBA(255, 214, 92, 255), 10)
        T(vg, "2035 · 廿载重逢", w * 0.5, 42, { size = 34, color = nvgRGBA(255, 228, 120, 255), maxWidth = w - 28 })
        T(vg, "2015届毕业二十周年", w * 0.5, 92, { size = 29, color = nvgRGBA(255, 255, 255, 255), maxWidth = w - 24 })
        T(vg, "平行人生档案 · 致敬滚烫岁月", w * 0.5, 130, { size = 20, font = "regular", color = nvgRGBA(255, 232, 186, 255), maxWidth = w - 24 })
    end, { roughness = 0.25 })

    -- 8. Phase 3 南门拱门横幅 (2020 / 2023 / 2030 / 2035)
    atlas:Add("arch_2020", 340, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(24, 112, 92, 255), nvgRGBA(146, 236, 198, 255), 6)
        T(vg, "2020守望相助 · 烟火微光长明", w * 0.5, h * 0.5, { size = 28, color = nvgRGBA(250, 252, 240, 255), maxWidth = w - 24 })
    end, { roughness = 0.7 })

    atlas:Add("arch_2023", 340, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(28, 56, 128, 255), nvgRGBA(88, 226, 255, 255), 6)
        T(vg, "2023AI新纪元 · 一人成军再出发", w * 0.5, h * 0.5, { size = 28, color = nvgRGBA(228, 248, 255, 255), maxWidth = w - 24 })
    end, { roughness = 0.7 })

    atlas:Add("arch_2030", 340, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(36, 74, 132, 255), nvgRGBA(178, 228, 255, 255), 6)
        T(vg, "2030智慧校园 · 拥抱近未来", w * 0.5, h * 0.5, { size = 30, color = nvgRGBA(246, 252, 255, 255), maxWidth = w - 24 })
    end, { roughness = 0.7 })

    atlas:Add("arch_2035", 340, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(168, 28, 36, 255), nvgRGBA(255, 218, 96, 255), 6)
        T(vg, "热烈欢迎2015届校友毕业20周年返校", w * 0.5, h * 0.5, { size = 24, color = nvgRGBA(255, 238, 152, 255), maxWidth = w - 24 })
    end, { roughness = 0.7 })

    -- 9. Phase 3 Lv4 实体小店 & 年代场景招牌
    atlas:Add("stall_lv4_shop", 304, 96, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(92, 54, 32, 255), nvgRGBA(255, 210, 96, 255), 10)
        T(vg, "老铁烤冷面 · 实体旗舰店", w * 0.5, 36, { size = 28, color = nvgRGBA(255, 228, 126, 255), maxWidth = w - 20 })
        T(vg, "十年老味 · 堂食外带 · 招牌芝士", w * 0.5, 70, { size = 18, font = "regular", color = nvgRGBA(255, 244, 218, 255), maxWidth = w - 20 })
    end, { roughness = 0.28 })

    atlas:Add("community_pickup_sign", 220, 88, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(244, 250, 246, 255), nvgRGBA(36, 168, 112, 255), 8)
        T(vg, "社区团购自提点", w * 0.5, 32, { size = 25, color = nvgRGBA(22, 126, 82, 255), maxWidth = w - 18 })
        T(vg, "邻里保供 · 安心无接触", w * 0.5, 64, { size = 17, font = "regular", color = nvgRGBA(58, 96, 82, 255), maxWidth = w - 18 })
    end, { roughness = 0.45 })

    atlas:Add("ai_hub_sign", 240, 120, function(vg, w, h)
        drawSignCard(vg, w, h, nvgRGBA(16, 24, 48, 255), nvgRGBA(72, 232, 255, 255), 10)
        T(vg, "灵犀 AI 智创港", w * 0.5, 42, { size = 28, color = nvgRGBA(112, 240, 255, 255), maxWidth = w - 18 })
        T(vg, "OPC 一人公司孵化基地", w * 0.5, 86, { size = 18, font = "regular", color = nvgRGBA(218, 232, 255, 255), maxWidth = w - 18 })
    end, { roughness = 0.25 })

    local okBake, bakeRes = pcall(function()
        return atlas:Bake()
    end)
    if okBake and bakeRes ~= false then
        local okMat, sharedMat = pcall(function()
            return atlas:CreateSharedMaterial()
        end)
        if okMat and sharedMat ~= nil then
            decalAtlas_ = atlas
            decalSharedMat_ = sharedMat --[[@as Material]]
            decalReady_ = true
            print(string.format("[MaterialLibrary] DecalAtlas %dx%d baked with shared material", GameConfig.BUDGET.DecalAtlasSize, GameConfig.BUDGET.DecalAtlasSize))
            return
        end
    end
    local errMsg = ""
    pcall(function()
        if type(atlas.GetError) == "function" then
            errMsg = tostring(atlas:GetError() or "")
        end
    end)
    print("[MaterialLibrary] DecalAtlas bake fallback: " .. errMsg)
    decalAtlas_ = atlas
    decalReady_ = false
end

--- 初始化全街区共享 PBR 材质库
function MaterialLibrary.Init()
    if initialized_ then
        return
    end
    initialized_ = true
    cacheMap_ = {}

    local B = GameConfig.BUILTIN_MATERIALS

    -- 层一：地面与大面建筑内置 PBR 预制材质 (uuid://)
    -- 地面材质做本地 Clone 以便雨天安全调节湿润反光，不污染全局资源缓存
    cacheMap_.stone_paving = loadBuiltinPBR(B.StonePaving01, Color(0.68, 0.67, 0.64, 1.0), 0.78, 0.0, true)
    cacheMap_.stone_paving_2 = loadBuiltinPBR(B.StonePaving02, Color(0.60, 0.61, 0.63, 1.0), 0.80, 0.0, true)
    cacheMap_.sidewalk = loadBuiltinPBR(B.UrbanSidewalk01, Color(0.58, 0.58, 0.60, 1.0), 0.82, 0.0, true)
    cacheMap_.terracotta = loadBuiltinPBR(B.TerracottaFloor01, Color(0.64, 0.38, 0.28, 1.0), 0.76, 0.0, true)
    cacheMap_.tile_floor = loadBuiltinPBR(B.BlockFlooring01, Color(0.75, 0.73, 0.68, 1.0), 0.55, 0.0)
    cacheMap_.grass = loadBuiltinPBR(B.Grass01, Color(0.24, 0.46, 0.22, 1.0), 0.90, 0.0)
    cacheMap_.brick_red = loadBuiltinPBR(B.BrickWall01, Color(0.58, 0.26, 0.20, 1.0), 0.82, 0.0)
    cacheMap_.brick_warm = loadBuiltinPBR(B.BrickWall02, Color(0.62, 0.34, 0.24, 1.0), 0.80, 0.0)
    cacheMap_.concrete = loadBuiltinPBR(B.Concrete01, Color(0.56, 0.57, 0.59, 1.0), 0.84, 0.0)
    cacheMap_.concrete_dark = loadBuiltinPBR(B.Concrete02, Color(0.38, 0.40, 0.44, 1.0), 0.84, 0.0)
    cacheMap_.plaster = loadBuiltinPBR(B.Plaster01, Color(0.86, 0.85, 0.82, 1.0), 0.74, 0.0)
    cacheMap_.granite = loadBuiltinPBR(B.Granite01, Color(0.42, 0.44, 0.48, 1.0), 0.48, 0.0)
    cacheMap_.marble = loadBuiltinPBR(B.Marble01, Color(0.86, 0.86, 0.88, 1.0), 0.28, 0.0)
    cacheMap_.metal_steel = loadBuiltinPBR(B.Metal01, Color(0.78, 0.80, 0.84, 1.0), 0.24, 0.90)
    cacheMap_.metal_brushed = loadBuiltinPBR(B.Metal02, Color(0.62, 0.65, 0.70, 1.0), 0.40, 0.88)
    cacheMap_.metal_worn = loadBuiltinPBR(B.Metal03, Color(0.48, 0.38, 0.32, 1.0), 0.65, 0.72)
    cacheMap_.wood = loadBuiltinPBR(B.Wood01, Color(0.54, 0.35, 0.20, 1.0), 0.68, 0.0)
    cacheMap_.wood_fence = loadBuiltinPBR(B.WoodenFence01, Color(0.46, 0.30, 0.18, 1.0), 0.75, 0.0)
    cacheMap_.wood_parquet = loadBuiltinPBR(B.WoodParquet01, Color(0.60, 0.40, 0.24, 1.0), 0.58, 0.0)
    cacheMap_.leather = loadBuiltinPBR(B.Leather01, Color(0.34, 0.20, 0.14, 1.0), 0.56, 0.0)
    cacheMap_.fabric_navy = loadBuiltinPBR(B.NavyChino01, Color(0.18, 0.26, 0.42, 1.0), 0.86, 0.0)
    cacheMap_.glass = loadBuiltinPBR(B.Glass01, Color(0.55, 0.78, 0.90, 0.45), 0.08, 0.1)
    cacheMap_.rubber = loadBuiltinPBR(B.Rubber01, Color(0.16, 0.17, 0.19, 1.0), 0.86, 0.0)

    -- 层二：TextureBaker GPU 实时烘焙 PBR（街区道路、篷布、纸箱、带顶点色油漆）
    cacheMap_.asphalt = loadBakedPBR("asphalt", { uvMeters = 4 }, Color(0.18, 0.19, 0.22, 1.0), 0.88, 0.0)
    cacheMap_.tarp_blue = loadBakedPBR("tarp", { color = Color(0.16, 0.36, 0.72, 1.0), macro = false }, Color(0.16, 0.36, 0.72, 1.0), 0.72, 0.0)
    cacheMap_.tarp_orange = loadBakedPBR("tarp", { color = Color(0.86, 0.38, 0.16, 1.0), macro = false }, Color(0.86, 0.38, 0.16, 1.0), 0.72, 0.0)
    cacheMap_.cardboard = loadBakedPBR("cardboard", { macro = false }, Color(0.62, 0.48, 0.31, 1.0), 0.86, 0.0)
    cacheMap_.corrugated = loadBakedPBR("corrugated_roof", { macro = false }, Color(0.54, 0.58, 0.64, 1.0), 0.52, 0.65)
    cacheMap_.paint_prop = loadBakedPBR("paint_white", { vertexColor = true, macro = false }, Color(0.92, 0.92, 0.92, 1.0), 0.55, 0.05)

    -- 层三：PropBuilder 顶点色 PBR 材质（读取 COLOR.rgb 与 ApplyGrime 污渍）
    cacheMap_.vcol_matte = createVertexColorPBR(Color(1.0, 1.0, 1.0, 1.0), 0.74, 0.0)
    cacheMap_.vcol_wood = createVertexColorPBR(Color(1.0, 1.0, 1.0, 1.0), 0.68, 0.0)
    cacheMap_.vcol_metal = createVertexColorPBR(Color(1.0, 1.0, 1.0, 1.0), 0.30, 0.85)
    cacheMap_.vcol_gloss = createVertexColorPBR(Color(1.0, 1.0, 1.0, 1.0), 0.22, 0.12)

    -- 半透明玻璃与高光窗
    cacheMap_.glass_window = MaterialLibrary.CreateAlphaEmissive(Color(0.52, 0.78, 0.94, 1.0), 0.42, Vector3(0.15, 0.28, 0.42), true)
    cacheMap_.glass_monument = MaterialLibrary.CreateAlphaEmissive(Color(0.70, 0.88, 1.0, 1.0), 0.58, Vector3(0.45, 0.65, 0.95), true)

    -- HDR 自发光材质（灯罩、炭火、霓虹边框、屏幕、建筑窗格）
    cacheMap_.emissive_warm = MaterialLibrary.CreateEmissive(1.0, 0.78, 0.42, 4.2)
    cacheMap_.emissive_charcoal = MaterialLibrary.CreateEmissive(1.0, 0.34, 0.08, 4.6)
    cacheMap_.emissive_neon_orange = MaterialLibrary.CreateEmissive(1.0, 0.52, 0.18, 4.8)
    cacheMap_.emissive_neon_pink = MaterialLibrary.CreateEmissive(0.98, 0.32, 0.56, 4.6)
    cacheMap_.emissive_neon_cyan = MaterialLibrary.CreateEmissive(0.24, 0.88, 1.0, 4.6)
    cacheMap_.emissive_neon_gold = MaterialLibrary.CreateEmissive(1.0, 0.84, 0.26, 4.4)
    cacheMap_.emissive_screen_blue = MaterialLibrary.CreateEmissive(0.38, 0.72, 1.0, 2.2)
    cacheMap_.emissive_window_warm = MaterialLibrary.CreateEmissive(0.96, 0.78, 0.48, 1.15)
    cacheMap_.emissive_window_cool = MaterialLibrary.CreateEmissive(0.54, 0.76, 0.94, 1.05)
    cacheMap_.emissive_green = MaterialLibrary.CreateEmissive(0.28, 0.96, 0.52, 3.6)
    cacheMap_.emissive_red = MaterialLibrary.CreateEmissive(1.0, 0.24, 0.22, 4.2)
    cacheMap_.emissive_white = MaterialLibrary.CreateEmissive(1.0, 0.96, 0.90, 4.5)

    -- ========================================================================
    -- 层四：6 大篇章专属 PBR 材质体系（2015 烟火 / 2018 霓虹 / 2020 雨夜 /
    --       2023 算力科技 / 2030 生态未来 / 2035 晨曦纪念公园）
    -- ========================================================================

    -- 2015 经典青灰砖道（独立克隆，带微暖旧石板质感）
    local g2015 = loadBuiltinPBR(B.StonePaving01, Color(0.62, 0.61, 0.58, 1.0), 0.78, 0.0, true)
    pcall(function()
        g2015:SetShaderParameter("MatDiffColor", Variant(Color(0.86, 0.83, 0.78, 1.0)))
    end)
    cacheMap_.era_ground_2015 = g2015

    -- 2018 霓虹步行街反光暗砖（深靛炭灰 + 低粗糙高反射，倒映粉青霓虹）
    local g2018 = loadBuiltinPBR(B.Granite01, Color(0.16, 0.14, 0.24, 1.0), 0.22, 0.16, true)
    pcall(function()
        g2018:SetShaderParameter("MatDiffColor", Variant(Color(0.24, 0.20, 0.34, 1.0)))
        g2018:SetShaderParameter("Roughness", Variant(0.22))
        g2018:SetShaderParameter("roughness_scale", Variant(0.32))
        g2018:SetShaderParameter("Metallic", Variant(0.14))
    end)
    cacheMap_.era_ground_2018 = g2018

    -- 2020 湿润深黑反光柏油路面（常驻高镜面雨湿光泽，衬托中央保供暖光）
    local wetAsphalt = loadBakedPBR("asphalt", { uvMeters = 4 }, Color(0.11, 0.14, 0.18, 1.0), 0.18, 0.08)
    pcall(function()
        wetAsphalt:SetShaderParameter("roughness_scale", Variant(0.22))
        wetAsphalt:SetShaderParameter("Roughness", Variant(0.18))
        wetAsphalt:SetShaderParameter("tint_color", Variant(Color(0.56, 0.64, 0.74, 1.0)))
        wetAsphalt:SetShaderParameter("MatDiffColor", Variant(Color(0.14, 0.17, 0.22, 1.0)))
    end)
    cacheMap_.wet_asphalt = wetAsphalt
    cacheMap_.era_ground_2020 = wetAsphalt

    -- 2023 科技园抛光深灰科技大理石（锐利低粗糙反射 + 钛银质感）
    local techMarble = loadBuiltinPBR(B.Marble01, Color(0.22, 0.27, 0.34, 1.0), 0.16, 0.14, true)
    pcall(function()
        techMarble:SetShaderParameter("MatDiffColor", Variant(Color(0.30, 0.36, 0.44, 1.0)))
        techMarble:SetShaderParameter("Roughness", Variant(0.16))
        techMarble:SetShaderParameter("roughness_scale", Variant(0.28))
        techMarble:SetShaderParameter("Metallic", Variant(0.14))
    end)
    cacheMap_.tech_marble_dark = techMarble
    cacheMap_.era_ground_2023 = techMarble

    -- 2030 近未来浅色生态复合石道（柔和珍珠米白 + 丝滑低糙光泽）
    local g2030 = loadBuiltinPBR(B.Marble01, Color(0.84, 0.86, 0.90, 1.0), 0.28, 0.06, true)
    pcall(function()
        g2030:SetShaderParameter("MatDiffColor", Variant(Color(0.88, 0.86, 0.92, 1.0)))
        g2030:SetShaderParameter("Roughness", Variant(0.28))
    end)
    cacheMap_.era_ground_2030 = g2030

    -- 2035 晨曦纪念公园暖阳砂岩石道（香槟金暖调铺装）
    local goldenPark = loadBuiltinPBR(B.StonePaving01, Color(0.88, 0.76, 0.56, 1.0), 0.56, 0.0, true)
    pcall(function()
        goldenPark:SetShaderParameter("MatDiffColor", Variant(Color(0.98, 0.86, 0.66, 1.0)))
        goldenPark:SetShaderParameter("Roughness", Variant(0.56))
    end)
    cacheMap_.golden_park_stone = goldenPark
    cacheMap_.era_ground_2035 = goldenPark

    -- 科技落地玻璃幕墙（2023 算力中庭 / 2018 网红玻璃快闪店）
    local techGlass = MaterialLibrary.CreateAlphaEmissive(
        Color(0.26, 0.54, 0.76, 1.0),
        0.54,
        Vector3(0.10, 0.28, 0.42),
        true
    )
    pcall(function()
        techGlass:SetShaderParameter("Roughness", Variant(0.06))
        techGlass:SetShaderParameter("Metallic", Variant(0.28))
    end)
    cacheMap_.tech_glass = techGlass

    -- 2023 钛银拉丝金属构件
    cacheMap_.tech_titanium = MaterialLibrary.CreateSolidPBR(Color(0.70, 0.76, 0.84, 1.0), 0.26, 0.88)

    -- 2030 浅色曲面陶瓷白未来建筑与生态绿植墙
    cacheMap_.future_white = MaterialLibrary.CreateSolidPBR(Color(0.92, 0.94, 0.98, 1.0), 0.22, 0.08)
    cacheMap_.future_eco_green = MaterialLibrary.CreateSolidPBR(Color(0.26, 0.64, 0.46, 1.0), 0.62, 0.0)

    -- 2020 细雨老小区专属材质（应急蓝顶帐篷 / 蔬果红绿周转箱 / 黄黑围栏 / 居民楼灰白墙）
    cacheMap_.tent_blue_2020 = MaterialLibrary.CreateSolidPBR(Color(0.12, 0.36, 0.78, 1.0), 0.54, 0.02)
    cacheMap_.crate_red_2020 = MaterialLibrary.CreateSolidPBR(Color(0.76, 0.20, 0.18, 1.0), 0.48, 0.0)
    cacheMap_.crate_green_2020 = MaterialLibrary.CreateSolidPBR(Color(0.18, 0.56, 0.28, 1.0), 0.50, 0.0)
    cacheMap_.hazard_yellow_2020 = MaterialLibrary.CreateSolidPBR(Color(0.94, 0.74, 0.14, 1.0), 0.42, 0.05)
    cacheMap_.residential_grey_2020 = loadBuiltinPBR(B.Concrete02, Color(0.46, 0.49, 0.53, 1.0), 0.84, 0.0, true)

    -- 2035 纪念公园金秋银杏 / 淡粉花树 / 大理石时光纪念碑 / 暖木长椅
    cacheMap_.ginkgo_gold = MaterialLibrary.CreateSolidPBR(Color(0.96, 0.74, 0.18, 1.0), 0.66, 0.0, Vector3(0.24, 0.16, 0.02))
    cacheMap_.blossom_pink = MaterialLibrary.CreateSolidPBR(Color(0.98, 0.72, 0.78, 1.0), 0.64, 0.0, Vector3(0.20, 0.10, 0.12))
    cacheMap_.monument_marble_2035 = loadBuiltinPBR(B.Marble01, Color(0.94, 0.90, 0.82, 1.0), 0.22, 0.04, true)
    cacheMap_.warm_bench_wood_2035 = loadBuiltinPBR(B.Wood01, Color(0.68, 0.44, 0.24, 1.0), 0.52, 0.0, true)

    -- 霓虹 HDR 自发光色库（供 GetNeonEmissiveMaterial 直接调用，配合 UE Bloom 拉满层次）
    cacheMap_.neon_magenta = MaterialLibrary.CreateEmissive(1.00, 0.18, 0.58, 5.2)
    cacheMap_.neon_coral = MaterialLibrary.CreateEmissive(1.00, 0.36, 0.46, 4.9)
    cacheMap_.neon_cyan = MaterialLibrary.CreateEmissive(0.12, 0.90, 1.00, 5.2)
    cacheMap_.neon_amber = MaterialLibrary.CreateEmissive(1.00, 0.60, 0.16, 4.8)
    cacheMap_.neon_purple = MaterialLibrary.CreateEmissive(0.72, 0.34, 1.00, 4.9)
    cacheMap_.neon_gold = MaterialLibrary.CreateEmissive(1.00, 0.84, 0.28, 4.6)
    cacheMap_.neon_mint = MaterialLibrary.CreateEmissive(0.22, 0.98, 0.68, 4.6)

    -- 烘焙中文招牌图集
    buildDecalAtlas()
    if decalReady_ and decalSharedMat_ ~= nil then
        cacheMap_.decal = decalSharedMat_
    else
        cacheMap_.decal = MaterialLibrary.CreateSolidPBR(Color(0.92, 0.86, 0.72, 1.0), 0.55, 0.0)
    end

    print("[MaterialLibrary] Initialized (baker=" .. tostring(bakerAvailable_) .. ", decal=" .. tostring(decalReady_) .. ")")
end

--- 按名获取共享材质（永不返回 nil）
---@param name string
---@return Material
function MaterialLibrary.Get(name)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    local mat = cacheMap_[name]
    if mat ~= nil then
        return mat
    end
    return cacheMap_.vcol_matte or MaterialLibrary.CreateSolidPBR(Color(0.75, 0.75, 0.75, 1.0), 0.7, 0.0)
end

--- 将年份归一到 6 大独立 3D 篇章键（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
---@param year integer|nil
---@return integer
local function resolveChapterEraKey(year)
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

--- 获取 6 大篇章专属主地面 PBR 材质（2015 砖道 / 2018 霓虹反光暗砖 / 2020 湿润反光黑柏油 / 2023 抛光科技大理石 / 2030 浅色生态石道 / 2035 暖阳砂岩石道）
---@param year integer|nil
---@return Material
function MaterialLibrary.GetEraGroundMaterial(year)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    local era = resolveChapterEraKey(year)
    return MaterialLibrary.Get("era_ground_" .. tostring(era))
end

--- 获取高亮度 HDR 霓虹/全息自发光材质
---@param colorKey? string "pink"|"magenta"|"coral"|"cyan"|"ice"|"amber"|"orange"|"gold"|"purple"|"violet"|"green"|"mint"|"red"|"white"
---@return Material
function MaterialLibrary.GetNeonEmissiveMaterial(colorKey)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    local k = string.lower(tostring(colorKey or "cyan"))
    if k == "pink" or k == "magenta" then
        return MaterialLibrary.Get("neon_magenta")
    elseif k == "coral" then
        return MaterialLibrary.Get("neon_coral")
    elseif k == "cyan" or k == "ice" or k == "blue" then
        return MaterialLibrary.Get("neon_cyan")
    elseif k == "amber" or k == "orange" or k == "warm" then
        return MaterialLibrary.Get("neon_amber")
    elseif k == "gold" or k == "yellow" then
        return MaterialLibrary.Get("neon_gold")
    elseif k == "purple" or k == "violet" then
        return MaterialLibrary.Get("neon_purple")
    elseif k == "green" or k == "mint" then
        return MaterialLibrary.Get("neon_mint")
    elseif k == "red" then
        return MaterialLibrary.Get("emissive_red")
    elseif k == "white" then
        return MaterialLibrary.Get("emissive_white")
    end
    return MaterialLibrary.Get("neon_cyan")
end

--- 获取 2020 雨夜湿润深黑反光柏油路面材质
---@return Material
function MaterialLibrary.GetWetAsphaltMaterial()
    if not initialized_ then
        MaterialLibrary.Init()
    end
    return MaterialLibrary.Get("wet_asphalt")
end

--- 获取 2023 算力中庭 / 2018 快闪店深色科技落地玻璃幕墙材质
---@return Material
function MaterialLibrary.GetTechGlassMaterial()
    if not initialized_ then
        MaterialLibrary.Init()
    end
    return MaterialLibrary.Get("tech_glass")
end

--- 获取 2030 近未来浅色曲面生态建筑陶瓷白材质
---@return Material
function MaterialLibrary.GetFutureWhiteMaterial()
    if not initialized_ then
        MaterialLibrary.Init()
    end
    return MaterialLibrary.Get("future_white")
end

--- 获取 2035 晨曦南门纪念公园暖阳砂岩石道材质
---@return Material
function MaterialLibrary.GetGoldenParkMaterial()
    if not initialized_ then
        MaterialLibrary.Init()
    end
    return MaterialLibrary.Get("golden_park_stone")
end

--- 获取各篇章建筑装饰主材质
---@param year integer|nil
---@return Material
function MaterialLibrary.GetEraAccentMaterial(year)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    local era = resolveChapterEraKey(year)
    if era == 2018 then
        return MaterialLibrary.Get("neon_magenta")
    elseif era == 2020 then
        return MaterialLibrary.Get("tent_blue_2020")
    elseif era == 2023 then
        return MaterialLibrary.Get("tech_titanium")
    elseif era == 2030 then
        return MaterialLibrary.Get("future_eco_green")
    elseif era == 2035 then
        return MaterialLibrary.Get("monument_marble_2035")
    end
    return MaterialLibrary.Get("brick_red")
end

--- 一键获取当前篇章的整套材质色板（供 StreetBuilder / PropFactory 批量建景）
---@param year integer|nil
---@return { era: integer, ground: Material, sidewalk: Material, wall: Material, trim: Material, glass: Material, emissivePrimary: Material, emissiveSecondary: Material, foliage: Material }
function MaterialLibrary.GetChapterMaterials(year)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    local era = resolveChapterEraKey(year)
    if era == 2018 then
        return {
            era = 2018,
            ground = MaterialLibrary.Get("era_ground_2018"),
            sidewalk = MaterialLibrary.Get("granite"),
            wall = MaterialLibrary.Get("concrete_dark"),
            trim = MaterialLibrary.Get("metal_steel"),
            glass = MaterialLibrary.Get("tech_glass"),
            emissivePrimary = MaterialLibrary.Get("neon_magenta"),
            emissiveSecondary = MaterialLibrary.Get("neon_cyan"),
            foliage = MaterialLibrary.Get("grass"),
        }
    elseif era == 2020 then
        return {
            era = 2020,
            ground = MaterialLibrary.Get("wet_asphalt"),
            sidewalk = MaterialLibrary.Get("concrete_dark"),
            wall = MaterialLibrary.Get("residential_grey_2020"),
            trim = MaterialLibrary.Get("tent_blue_2020"),
            glass = MaterialLibrary.Get("glass_window"),
            emissivePrimary = MaterialLibrary.Get("neon_amber"),
            emissiveSecondary = MaterialLibrary.Get("emissive_window_warm"),
            foliage = MaterialLibrary.Get("crate_green_2020"),
        }
    elseif era == 2023 then
        return {
            era = 2023,
            ground = MaterialLibrary.Get("tech_marble_dark"),
            sidewalk = MaterialLibrary.Get("granite"),
            wall = MaterialLibrary.Get("tech_titanium"),
            trim = MaterialLibrary.Get("metal_steel"),
            glass = MaterialLibrary.Get("tech_glass"),
            emissivePrimary = MaterialLibrary.Get("neon_cyan"),
            emissiveSecondary = MaterialLibrary.Get("emissive_white"),
            foliage = MaterialLibrary.Get("future_eco_green"),
        }
    elseif era == 2030 then
        return {
            era = 2030,
            ground = MaterialLibrary.Get("era_ground_2030"),
            sidewalk = MaterialLibrary.Get("marble"),
            wall = MaterialLibrary.Get("future_white"),
            trim = MaterialLibrary.Get("tech_titanium"),
            glass = MaterialLibrary.Get("tech_glass"),
            emissivePrimary = MaterialLibrary.Get("neon_purple"),
            emissiveSecondary = MaterialLibrary.Get("neon_cyan"),
            foliage = MaterialLibrary.Get("future_eco_green"),
        }
    elseif era == 2035 then
        return {
            era = 2035,
            ground = MaterialLibrary.Get("golden_park_stone"),
            sidewalk = MaterialLibrary.Get("terracotta"),
            wall = MaterialLibrary.Get("brick_warm"),
            trim = MaterialLibrary.Get("monument_marble_2035"),
            glass = MaterialLibrary.Get("glass_monument"),
            emissivePrimary = MaterialLibrary.Get("neon_gold"),
            emissiveSecondary = MaterialLibrary.Get("emissive_warm"),
            foliage = MaterialLibrary.Get("ginkgo_gold"),
        }
    end
    return {
        era = 2015,
        ground = MaterialLibrary.Get("era_ground_2015"),
        sidewalk = MaterialLibrary.Get("sidewalk"),
        wall = MaterialLibrary.Get("brick_red"),
        trim = MaterialLibrary.Get("wood"),
        glass = MaterialLibrary.Get("glass_window"),
        emissivePrimary = MaterialLibrary.Get("emissive_warm"),
        emissiveSecondary = MaterialLibrary.Get("neon_amber"),
        foliage = MaterialLibrary.Get("grass"),
    }
end

--- 构造角色差异化服装 PBR 材质（缓存同色）
---@param r number
---@param g number
---@param b number
---@return Material
function MaterialLibrary.GetOutfitMaterial(r, g, b)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    local key = string.format("outfit_%d_%d_%d", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
    local existing = cacheMap_[key]
    if existing ~= nil then
        return existing
    end
    local mat = MaterialLibrary.CreateSolidPBR(Color(r, g, b, 1.0), 0.78, 0.02)
    cacheMap_[key] = mat
    return mat
end

--- 按上衣主色自动生成协调深色下装/长裤 PBR 材质（避免全员白衣亮色撞色，缓存复用）
---@param r number
---@param g number
---@param b number
---@return Material
function MaterialLibrary.GetBottomOutfitMaterial(r, g, b)
    local lum = 0.299 * r + 0.587 * g + 0.114 * b
    if lum > 0.74 then
        -- 浅白/浅灰衬衫配深炭蓝西裤
        return MaterialLibrary.GetOutfitMaterial(0.16, 0.20, 0.28)
    elseif lum < 0.30 then
        -- 深色西装/夹克配更深定制长裤
        return MaterialLibrary.GetOutfitMaterial(0.13, 0.15, 0.20)
    elseif r > b + 0.15 then
        -- 暖色上衣（红/橙/黄/粉）配经典深靛蓝牛仔裤
        return MaterialLibrary.GetOutfitMaterial(0.16, 0.22, 0.34)
    elseif b > r + 0.12 then
        -- 蓝/紫上衣配深炭灰休闲长裤，上下分层清晰
        return MaterialLibrary.GetOutfitMaterial(0.21, 0.22, 0.26)
    elseif g > r + 0.10 and g > b + 0.08 then
        -- 绿系上衣配深藏青裤装
        return MaterialLibrary.GetOutfitMaterial(0.17, 0.21, 0.29)
    end
    return MaterialLibrary.GetOutfitMaterial(0.18, 0.23, 0.32)
end

-- DefaultMale / official-res 材质 UUID 与部位识别清单（绝不覆盖皮肤/面部/头发/鞋子）
local PROTECTED_PART_TOKENS = {
    "hh0zsc1qobquysvkh6ehil5m", -- engine-res DefaultMale_Body.xml
    "efk7gsiingtyzhjme_yrwer1", -- engine-res DefaultMale_Face.xml
    "dtbkkdskblvrseorzzugb2rt", -- engine-res DefaultMale_Hair.xml
    "dqcdocetwuqvenmxug7gzpl3", -- engine-res DefaultMale_Shoes.xml
    "cxttcs34r1_vg7wg1elr38cn", -- official-res DefaultMale_Base_Body.xml
    "e4gryxpnmugd-2u7wawfqebl", -- official-res DefaultMale_Base_Face.xml
    "hbd52dlrsmyzdbo4bfvfqqbv", -- official-res DefaultMale_Base_Hair.xml
    "gqhbqufcbcb_wxjak0v1hvzu", -- official-res DefaultMale_Base_Shoes.xml
    "_body", "body.", "body_", "skin", "face", "head", "eye", "hair", "shoe", "foot", "betajoints",
}

local TOP_PART_TOKENS = {
    "aaykmcnoopynas3ojngxofii", -- engine-res DefaultMale_Top.xml（#30 球衣上衣槽位）
    "gbrsmuidst48v3cxkkrdcygu", -- official-res DefaultMale_Base_Top.xml
    "betabody", "_top", "top.", "top_", "/top", "shirt", "jersey", "jacket", "coat", "torso", "hoodie",
}

local BOTTOM_PART_TOKENS = {
    "ayfcotv-z3cd6e-53sto2chn", -- engine-res DefaultMale_Bottom.xml（短裤/长裤槽位）
    "bqf4wwjbvjy4tszh53ezlkum", -- official-res DefaultMale_Base_Bottom.xml
    "_bottom", "bottom.", "bottom_", "/bottom", "pant", "short", "trouser", "jean", "skirt",
}

---@param text string
---@param tokens string[]
---@return boolean
local function containsAnyToken(text, tokens)
    if text == "" then
        return false
    end
    for _, tok in ipairs(tokens) do
        if string.find(text, tok, 1, true) ~= nil then
            return true
        end
    end
    return false
end

---@param node Node|nil
---@param out AnimatedModel[]
local function collectAnimatedModels(node, out)
    if node == nil then
        return
    end
    local am = node:GetComponent("AnimatedModel", false) --[[@as AnimatedModel|nil]]
    if am ~= nil then
        table.insert(out, am)
    end
    local count = node:GetNumChildren(false)
    for i = 0, count - 1 do
        local child = node:GetChild(i)
        if child ~= nil then
            collectAnimatedModels(child, out)
        end
    end
end

---@param matName string
---@param texName string
---@param nodeName string
---@return string "top"|"bottom"|"protected"|"unknown"
local function classifyOutfitSlot(matName, texName, nodeName)
    local combined = matName .. "|" .. texName .. "|" .. nodeName
    if string.find(combined, "betabody", 1, true) ~= nil then
        return "top"
    end
    if containsAnyToken(combined, PROTECTED_PART_TOKENS) then
        return "protected"
    end
    if nodeName == "top" or containsAnyToken(combined, TOP_PART_TOKENS) then
        return "top"
    end
    if nodeName == "bottom" or containsAnyToken(combined, BOTTOM_PART_TOKENS) then
        return "bottom"
    end
    return "unknown"
end

--- 精准替换角色上衣（Top）与下装（Bottom）材质槽位，保留皮肤/面部/头发/鞋子；
--- 返回缓存槽位句柄供对象池 O(1) 切换服装（零递归 GetComponent 遍历）
---@param modelNode Node|nil
---@param topMat Material
---@param bottomMat? Material
---@return CharacterOutfitTarget
function MaterialLibrary.ApplyCharacterOutfit(modelNode, topMat, bottomMat)
    ---@type CharacterOutfitTarget
    local target = {
        topSlots = {},
        bottomSlots = {},
    }
    if modelNode == nil or topMat == nil then
        return target
    end

    ---@type AnimatedModel[]
    local models = {}
    collectAnimatedModels(modelNode, models)

    ---@type string[]
    local debugParts = {}

    for _, am in ipairs(models) do
        am.castShadows = true
        local ownerNode = am:GetNode()
        local nodeName = ownerNode and string.lower(tostring(ownerNode:GetName() or "")) or ""
        local numGeoms = 1
        local okNum, rawNum = pcall(function()
            return am:GetNumGeometries()
        end)
        if okNum and type(rawNum) == "number" and rawNum >= 1 then
            numGeoms = math.floor(rawNum)
        end

        for idx = 0, numGeoms - 1 do
            local matName = ""
            local texName = ""
            pcall(function()
                local curMat = am:GetMaterial(idx)
                if curMat ~= nil then
                    matName = string.lower(tostring(curMat:GetName() or ""))
                    local diffTex = curMat:GetTexture(TU_DIFFUSE)
                    if diffTex ~= nil then
                        texName = string.lower(tostring(diffTex:GetName() or ""))
                    end
                end
            end)

            local kind = classifyOutfitSlot(matName, texName, nodeName)
            if not outfitSlotLogged_ then
                table.insert(debugParts, string.format("[%d:%s|%s->%s]", idx, nodeName, matName, kind))
            end
            if kind == "top" then
                table.insert(target.topSlots, { model = am, index = idx })
            elseif kind == "bottom" then
                table.insert(target.bottomSlots, { model = am, index = idx })
            end
        end
    end

    -- 兜底：若未来资源改名导致未能识别任何上衣槽位，回退写入首个非受保护几何槽位
    if #target.topSlots == 0 and #models > 0 then
        local firstAm = models[1]
        if firstAm ~= nil then
            table.insert(target.topSlots, { model = firstAm, index = 0 })
        end
    end

    if not outfitSlotLogged_ and #debugParts > 0 then
        outfitSlotLogged_ = true
        print("[MaterialLibrary] Character outfit slots: " .. table.concat(debugParts, " "))
    end

    MaterialLibrary.SetCachedOutfit(target, topMat, bottomMat)
    return target
end

--- O(1) 复用已缓存槽位切换角色上衣与下装材质（零场景树遍历）
---@param target CharacterOutfitTarget|nil
---@param topMat Material|nil
---@param bottomMat? Material|nil
function MaterialLibrary.SetCachedOutfit(target, topMat, bottomMat)
    if target == nil then
        return
    end
    if topMat ~= nil then
        for _, slot in ipairs(target.topSlots) do
            pcall(function()
                slot.model:SetMaterial(slot.index, topMat)
            end)
        end
    end
    if bottomMat ~= nil then
        for _, slot in ipairs(target.bottomSlots) do
            pcall(function()
                slot.model:SetMaterial(slot.index, bottomMat)
            end)
        end
    end
end

--- 构造已映射共享 UV 的招牌网格（未就绪时回退等比平面）
---@param entryName string
---@param heightMeters number
---@return ProceduralGeometry
function MaterialLibrary.MakeDecalPlane(entryName, heightMeters)
    if not initialized_ then
        MaterialLibrary.Init()
    end
    if decalAtlas_ ~= nil and decalReady_ then
        local ok, geo = pcall(function()
            local plane = decalAtlas_:Plane(entryName, heightMeters)
            return decalAtlas_:MapUV(plane, entryName)
        end)
        if ok and geo ~= nil then
            return geo --[[@as ProceduralGeometry]]
        end
    end
    local w = heightMeters * 2.4
    return PlaneGeometry(w, heightMeters)
end

--- 获取 DecalAtlas 共享材质
---@return Material
function MaterialLibrary.GetDecalMaterial()
    return MaterialLibrary.Get("decal")
end

--- 是否具备有效 DecalAtlas
---@return boolean
function MaterialLibrary.IsDecalReady()
    return decalReady_
end

--- 切换雨天地面湿润反光（降低地面粗糙度、微压暗柏油漫反射，增强阵雨湿滑氛围）
---@param isWet boolean
function MaterialLibrary.SetRainWetness(isWet)
    if not initialized_ then
        return
    end
    local wet = (isWet == true)
    if rainWet_ == wet then
        return
    end
    rainWet_ = wet

    local asphalt = cacheMap_.asphalt
    if asphalt ~= nil then
        pcall(function()
            asphalt:SetShaderParameter("roughness_scale", Variant(wet and 0.30 or 1.0))
            asphalt:SetShaderParameter("tint_color", Variant(wet and Color(0.76, 0.80, 0.88, 1.0) or Color(1.0, 1.0, 1.0, 1.0)))
            asphalt:SetShaderParameter("Roughness", Variant(wet and 0.28 or 0.88))
        end)
    end

    for key, spec in pairs(wetGroundSpecs_) do
        local mat = cacheMap_[key]
        if mat ~= nil then
            pcall(function()
                mat:SetShaderParameter("Roughness", Variant(wet and 0.30 or spec.dryRoughness))
                mat:SetShaderParameter("roughness_scale", Variant(wet and 0.38 or 1.0))
            end)
        end
    end
end

--- 清理缓存（Stop 时调用）
function MaterialLibrary.Shutdown()
    cacheMap_ = {}
    decalAtlas_ = nil
    decalSharedMat_ = nil
    decalReady_ = false
    rainWet_ = false
    outfitSlotLogged_ = false
    initialized_ = false
end

return MaterialLibrary
