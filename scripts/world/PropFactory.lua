-- ============================================================================
-- scripts/world/PropFactory.lua
-- 使用 PropBuilder + ChamferBoxGeometry + PBR 材质 + DecalAtlas 中文招牌
-- 拼装富有烟火气与层次感的 3D 建筑/摊车/工位/年代道具，拒绝纯色白模！
-- 同时为 4 件未来 AI 英雄道具预留 HeroPropAnchor_* 无缝热替换锚点
-- ============================================================================

local PropBuilder = require("urhox-libs/Geometry/PropBuilder")
local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")

---@class PropFactoryModule
local PropFactory = {}

---@type table<string, PropBuilderProp>
local propCache_ = {}
---@type table<string, Material>
local chapterMatCache_ = {}

--- 安全调用 Track B (MaterialLibrary) 6 大篇章扩展 PBR 材质接口；未落地或返回空时平滑回退到高质感 PBR 材质
---@param name string
---@return Material|nil
function PropFactory.ResolveChapterMaterial(name)
    if type(name) ~= "string" or string.sub(name, 1, 3) ~= "ch_" then
        return nil
    end
    local cached = chapterMatCache_[name]
    if cached ~= nil then
        return cached
    end

    local ml = MaterialLibrary --[[@as any]]
    local mat = nil
    local function tryCall(fn, ...)
        if type(fn) == "function" then
            local ok, res = pcall(fn, ...)
            if ok and res ~= nil then
                return res --[[@as Material]]
            end
        end
        return nil
    end
    local function getChapterField(year, field)
        local pack = tryCall(ml.GetChapterMaterials, year)
        if type(pack) == "table" and pack[field] ~= nil then
            return pack[field] --[[@as Material]]
        end
        return nil
    end
    local function tryNamedBuiltin(mlKey)
        -- 仅当 MaterialLibrary.GetChapterMaterials 存在（表示 Track B 扩展键已落地）时直取专属键
        if type(ml.GetChapterMaterials) == "function" then
            return tryCall(ml.Get, mlKey)
        end
        return nil
    end

    -- 2015 / 2018 / 2020 / 2023 / 2030 / 2035 篇章主地面材质优先走 Track B GetEraGroundMaterial / GetChapterMaterials
    if name == "ch_2018_ground" then
        mat = tryCall(ml.GetEraGroundMaterial, 2018)
            or MaterialLibrary.CreateSolidPBR(Color(0.15, 0.14, 0.21, 1.0), 0.34, 0.08)
    elseif name == "ch_2018_plaza_tile" then
        mat = getChapterField(2018, "sidewalk")
            or MaterialLibrary.CreateSolidPBR(Color(0.20, 0.18, 0.27, 1.0), 0.28, 0.10)
    elseif name == "ch_2018_neon_pink" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "pink")
            or tryCall(ml.GetNeonEmissiveMaterial, "magenta")
            or MaterialLibrary.CreateEmissive(1.0, 0.24, 0.56, 4.8)
    elseif name == "ch_2018_neon_cyan" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "cyan")
            or MaterialLibrary.CreateEmissive(0.18, 0.92, 1.0, 4.8)
    elseif name == "ch_2018_neon_gold" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "gold")
            or MaterialLibrary.CreateEmissive(1.0, 0.78, 0.22, 4.6)
    elseif name == "ch_2018_neon_coral" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "coral")
            or MaterialLibrary.CreateEmissive(1.0, 0.40, 0.24, 4.6)
    elseif name == "ch_2018_dark_chrome" then
        mat = getChapterField(2018, "wall")
            or MaterialLibrary.CreateSolidPBR(Color(0.12, 0.13, 0.18, 1.0), 0.22, 0.84)
    elseif name == "ch_2018_glass_popup" then
        mat = getChapterField(2018, "glass")
            or MaterialLibrary.CreateAlphaEmissive(Color(0.32, 0.78, 0.96, 1.0), 0.44, Vector3(0.16, 0.34, 0.52), true)

    -- 2020 细雨老小区保供街角材质
    elseif name == "ch_2020_wet_asphalt" then
        mat = tryCall(ml.GetWetAsphaltMaterial)
            or tryCall(ml.GetEraGroundMaterial, 2020)
            or MaterialLibrary.CreateSolidPBR(Color(0.13, 0.15, 0.18, 1.0), 0.18, 0.06)
    elseif name == "ch_2020_wet_sidewalk" then
        mat = getChapterField(2020, "sidewalk")
            or MaterialLibrary.CreateSolidPBR(Color(0.24, 0.26, 0.29, 1.0), 0.22, 0.04)
    elseif name == "ch_2020_old_concrete" then
        mat = tryNamedBuiltin("residential_grey_2020")
            or getChapterField(2020, "wall")
            or MaterialLibrary.CreateSolidPBR(Color(0.62, 0.63, 0.61, 1.0), 0.88, 0.0)
    elseif name == "ch_2020_old_plaster" then
        mat = MaterialLibrary.CreateSolidPBR(Color(0.74, 0.74, 0.71, 1.0), 0.86, 0.0)
    elseif name == "ch_2020_dark_window" then
        mat = MaterialLibrary.CreateSolidPBR(Color(0.14, 0.16, 0.20, 1.0), 0.22, 0.08)
    elseif name == "ch_2020_lonely_window" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "amber")
            or MaterialLibrary.CreateEmissive(1.0, 0.68, 0.30, 2.3)
    elseif name == "ch_2020_tent_blue" then
        mat = tryNamedBuiltin("tent_blue_2020")
            or MaterialLibrary.CreateSolidPBR(Color(0.12, 0.38, 0.76, 1.0), 0.62, 0.02)
    elseif name == "ch_2020_tent_orange" then
        mat = MaterialLibrary.CreateSolidPBR(Color(0.92, 0.46, 0.14, 1.0), 0.64, 0.02)
    elseif name == "ch_2020_hazard_yellow" then
        mat = tryNamedBuiltin("hazard_yellow_2020")
            or MaterialLibrary.CreateSolidPBR(Color(0.96, 0.78, 0.10, 1.0), 0.48, 0.02)
    elseif name == "ch_2020_hazard_black" then
        mat = MaterialLibrary.CreateSolidPBR(Color(0.12, 0.13, 0.15, 1.0), 0.52, 0.04)
    elseif name == "ch_2020_crate_red" then
        mat = tryNamedBuiltin("crate_red_2020")
            or MaterialLibrary.CreateSolidPBR(Color(0.84, 0.20, 0.18, 1.0), 0.56, 0.0)
    elseif name == "ch_2020_crate_green" then
        mat = tryNamedBuiltin("crate_green_2020")
            or MaterialLibrary.CreateSolidPBR(Color(0.18, 0.64, 0.32, 1.0), 0.56, 0.0)

    -- 2023 科技园玻璃幕墙算力中庭材质
    elseif name == "ch_2023_tech_marble" then
        mat = tryNamedBuiltin("tech_marble_dark")
            or tryCall(ml.GetEraGroundMaterial, 2023)
            or MaterialLibrary.CreateSolidPBR(Color(0.14, 0.17, 0.22, 1.0), 0.16, 0.14)
    elseif name == "ch_2023_tech_walk" then
        mat = getChapterField(2023, "sidewalk")
            or MaterialLibrary.CreateSolidPBR(Color(0.20, 0.24, 0.30, 1.0), 0.22, 0.12)
    elseif name == "ch_2023_tech_glass" then
        mat = tryCall(ml.GetTechGlassMaterial)
            or MaterialLibrary.CreateSolidPBR(Color(0.14, 0.24, 0.36, 1.0), 0.10, 0.42, Vector3(0.05, 0.14, 0.24))
    elseif name == "ch_2023_atrium_glass" then
        mat = MaterialLibrary.CreateAlphaEmissive(Color(0.26, 0.72, 0.94, 1.0), 0.38, Vector3(0.12, 0.42, 0.62), true)
    elseif name == "ch_2023_titanium" then
        mat = tryNamedBuiltin("tech_titanium")
            or MaterialLibrary.CreateSolidPBR(Color(0.28, 0.32, 0.38, 1.0), 0.26, 0.88)
    elseif name == "ch_2023_ice_cyan" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "ice")
            or tryCall(ml.GetNeonEmissiveMaterial, "cyan")
            or MaterialLibrary.CreateEmissive(0.24, 0.94, 1.0, 4.8)

    -- 2030 近未来智慧生态连廊材质
    elseif name == "ch_2030_future_white" then
        mat = tryCall(ml.GetFutureWhiteMaterial)
            or MaterialLibrary.CreateSolidPBR(Color(0.92, 0.94, 0.97, 1.0), 0.24, 0.08)
    elseif name == "ch_2030_ground" then
        mat = tryCall(ml.GetEraGroundMaterial, 2030)
            or tryCall(ml.GetFutureWhiteMaterial)
            or MaterialLibrary.CreateSolidPBR(Color(0.84, 0.87, 0.90, 1.0), 0.28, 0.06)
    elseif name == "ch_2030_champagne" then
        mat = getChapterField(2030, "trim")
            or MaterialLibrary.CreateSolidPBR(Color(0.82, 0.76, 0.64, 1.0), 0.30, 0.48)
    elseif name == "ch_2030_eco_leaf" then
        mat = tryNamedBuiltin("future_eco_green")
            or getChapterField(2030, "foliage")
            or MaterialLibrary.CreateSolidPBR(Color(0.18, 0.62, 0.34, 1.0), 0.72, 0.0)
    elseif name == "ch_2030_eco_lawn" then
        mat = tryNamedBuiltin("future_eco_green")
            or MaterialLibrary.CreateSolidPBR(Color(0.22, 0.58, 0.32, 1.0), 0.82, 0.0)
    elseif name == "ch_2030_glass_rail" then
        mat = MaterialLibrary.CreateAlphaEmissive(Color(0.72, 0.92, 1.0, 1.0), 0.34, Vector3(0.18, 0.34, 0.46), true)
    elseif name == "ch_2030_drone_lane" then
        mat = MaterialLibrary.CreateAlphaEmissive(Color(0.32, 0.90, 1.0, 1.0), 0.36, Vector3(0.28, 0.88, 1.05), true)
    elseif name == "ch_2030_holo_gold" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "gold")
            or MaterialLibrary.CreateEmissive(1.0, 0.84, 0.42, 3.8)

    -- 2035 晨曦南门纪念公园材质
    elseif name == "ch_2035_golden_park" then
        mat = tryCall(ml.GetGoldenParkMaterial)
            or tryCall(ml.GetEraGroundMaterial, 2035)
            or MaterialLibrary.CreateSolidPBR(Color(0.84, 0.78, 0.66, 1.0), 0.56, 0.02)
    elseif name == "ch_2035_park_lawn" then
        mat = MaterialLibrary.CreateSolidPBR(Color(0.32, 0.56, 0.26, 1.0), 0.86, 0.0)
    elseif name == "ch_2035_time_marble" then
        mat = tryNamedBuiltin("monument_marble_2035")
            or MaterialLibrary.CreateSolidPBR(Color(0.93, 0.91, 0.87, 1.0), 0.26, 0.04)
    elseif name == "ch_2035_ginkgo_gold" then
        mat = tryNamedBuiltin("ginkgo_gold")
            or MaterialLibrary.CreateSolidPBR(Color(0.95, 0.74, 0.16, 1.0), 0.70, 0.0, Vector3(0.16, 0.10, 0.01))
    elseif name == "ch_2035_ginkgo_amber" then
        mat = MaterialLibrary.CreateSolidPBR(Color(0.90, 0.56, 0.14, 1.0), 0.72, 0.0, Vector3(0.14, 0.06, 0.01))
    elseif name == "ch_2035_blossom_pink" then
        mat = tryNamedBuiltin("blossom_pink")
            or MaterialLibrary.CreateSolidPBR(Color(0.96, 0.72, 0.78, 1.0), 0.74, 0.0, Vector3(0.14, 0.07, 0.09))
    elseif name == "ch_2035_bench_wood" then
        mat = tryNamedBuiltin("warm_bench_wood_2035")
            or MaterialLibrary.CreateSolidPBR(Color(0.62, 0.40, 0.22, 1.0), 0.58, 0.0)
    elseif name == "ch_2035_sunrise_gold" then
        mat = tryCall(ml.GetNeonEmissiveMaterial, "gold")
            or MaterialLibrary.CreateEmissive(1.0, 0.82, 0.36, 3.6)
    end

    if mat ~= nil then
        chapterMatCache_[name] = mat
    end
    return mat
end

--- 根据目标朝向旋转 DecalAtlas 平面（原生朝 -Z）
---@param geo ProceduralGeometry
---@param faceDir string "-Z" | "+Z" | "+X" | "-X" | "+Y"
---@return ProceduralGeometry
local function orientDecal(geo, faceDir)
    if faceDir == "+Z" then
        return geo:ApplyQuaternion(Quaternion(180.0, Vector3.UP))
    elseif faceDir == "+X" then
        return geo:ApplyQuaternion(Quaternion(Vector3(0.0, 0.0, -1.0), Vector3(1.0, 0.0, 0.0)))
    elseif faceDir == "-X" then
        return geo:ApplyQuaternion(Quaternion(Vector3(0.0, 0.0, -1.0), Vector3(-1.0, 0.0, 0.0)))
    elseif faceDir == "+Y" then
        return geo:ApplyQuaternion(Quaternion(Vector3(0.0, 0.0, -1.0), Vector3(0.0, 1.0, 0.0)))
    end
    return geo
end

--- 组装材质绑定表（按 PropBuilderProp 需要的名字自动从 MaterialLibrary 取，支持 6 篇章 ch_* 扩展材质）
---@param prop PropBuilderProp
---@return table<string, Material>
local function resolveMaterials(prop)
    local mats = {}
    for _, entry in ipairs(prop.models) do
        for _, name in ipairs(entry.materials) do
            if mats[name] == nil then
                mats[name] = PropFactory.ResolveChapterMaterial(name) or MaterialLibrary.Get(name)
            end
        end
    end
    return mats
end

--- 按缓存键构建并挂载 PropBuilder 道具
---@param node Node
---@param cacheKey string
---@param buildFn fun(b: PropBuilder)
---@param grimeSeed? integer
local function buildAndAttach(node, cacheKey, buildFn, grimeSeed)
    local prop = propCache_[cacheKey]
    if prop == nil then
        local b = PropBuilder.new()
        buildFn(b)
        if grimeSeed ~= nil then
            prop = b:Build({ grime = { seed = grimeSeed, strength = 0.55 } })
        else
            prop = b:Build()
        end
        propCache_[cacheKey] = prop
    end
    PropBuilder.Attach(node, prop, resolveMaterials(prop))
end

--- 尝试为 AI 英雄道具槽挂载 assets/model/ 模型并按包围盒贴地归一化；未生成时返回 false 走精致 PropBuilder 版
---@param parent Node
---@param slotKey string
---@return Node anchor, boolean loadedExternal
local function createHeroAnchor(parent, slotKey)
    local cfg = GameConfig.HERO_PROP_SLOTS[slotKey]
    local anchorName = cfg and cfg.anchorName or ("HeroPropAnchor_" .. slotKey)
    local anchor = parent:CreateChild(anchorName)
    anchor:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local resolvedPath = nil
    if cfg ~= nil and type(cfg.modelPath) == "string" and cfg.modelPath ~= "" then
        resolvedPath = cfg.modelPath
    end
    if resolvedPath ~= nil and cache:Exists(resolvedPath) then
        local mdl = cache:GetResource("Model", resolvedPath) --[[@as Model]]
        if mdl ~= nil then
            local bbox = mdl:GetBoundingBox()
            local sz = bbox.size
            local ctr = bbox.center
            local s = (cfg and cfg.scale) or 1.0
            if cfg and type(cfg.targetMaxHoriz) == "number" and cfg.targetMaxHoriz > 0 then
                local horiz = math.max(sz.x, sz.z, 0.01)
                s = cfg.targetMaxHoriz / horiz
            elseif cfg and type(cfg.targetHeight) == "number" and cfg.targetHeight > 0 then
                s = cfg.targetHeight / math.max(sz.y, 0.01)
            end

            local meshNode = anchor:CreateChild("HeroModelMesh")
            meshNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
            meshNode.scale = Vector3(s, s, s)
            local yOff = (cfg and cfg.yOffset) or 0.0
            meshNode.position = Vector3(-ctr.x * s, -bbox.min.y * s + yOff, -ctr.z * s)
            local yaw = (cfg and cfg.yawOffset) or 0.0
            anchor.rotation = Quaternion(yaw, Vector3.UP)

            local sm = meshNode:CreateComponent("StaticModel") --[[@as StaticModel]]
            sm.model = mdl
            if cfg and type(cfg.materialPath) == "string" and cfg.materialPath ~= "" and cache:Exists(cfg.materialPath) then
                local mat = cache:GetResource("Material", cfg.materialPath) --[[@as Material]]
                if mat ~= nil then
                    sm:SetMaterial(mat)
                end
            end
            sm.castShadows = true

            print(string.format(
                "[HeroProp:%s] raw=(%.3f,%.3f,%.3f) minY=%.3f scale=%.3f final=(%.2f,%.2f,%.2f) yaw=%.0f",
                slotKey, sz.x, sz.y, sz.z, bbox.min.y, s, sz.x * s, sz.y * s, sz.z * s, yaw
            ))
            return anchor, true
        end
    end
    return anchor, false
end

--- 在节点上单独挂一块可切换的 DecalAtlas 标牌
---@param parent Node
---@param name string
---@param decalEntry string
---@param heightMeters number
---@param localPos Vector3
---@param faceDir string
---@return Node
function PropFactory.AttachSignBoard(parent, name, decalEntry, heightMeters, localPos, faceDir)
    local signNode = parent:CreateChild(name)
    signNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    signNode.position = localPos
    local geo = orientDecal(MaterialLibrary.MakeDecalPlane(decalEntry, heightMeters), faceDir)
    local sm = signNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    sm.model = geo:ToModel()
    sm.material = MaterialLibrary.GetDecalMaterial()
    sm.castShadows = false
    return signNode
end

-- ============================================================================
-- A 区：大学南门拱门、毕业行李箱、老周推车、公告栏、纪念碑、行道树与路灯
-- ============================================================================

--- 2015 届大学南门红砖拱门（返回主节点、2015/2018 节点及全部年代双面横幅映射表）
---@param parent Node
---@param pos Vector3
---@return Node root, Node banner2015, Node banner2018, table<integer, Node> bannersByEra
function PropFactory.CreateSouthGateArch(parent, pos)
    local root = parent:CreateChild("SouthGateArch")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "south_gate_arch_v1", function(b)
        -- 左右主红砖柱 + 石质基座与柱顶帽
        for _, sx in ipairs({ -4.2, 4.2 }) do
            b:Add("granite", ChamferBoxGeometry(1.75, 0.75, 1.85, 0.04):Translate(sx, 0.375, 0.0))
            b:Add("brick_red", ChamferBoxGeometry(1.38, 5.1, 1.48, 0.04):Translate(sx, 3.25, 0.0))
            b:Add("granite", ChamferBoxGeometry(1.70, 0.36, 1.78, 0.03):Translate(sx, 5.95, 0.0))
            b:Add("emissive_warm", SphereGeometry(0.24, 10, 8):Translate(sx, 6.38, 0.0), { castShadows = false })
        end
        -- 顶部大门横梁与红砖檐口
        b:Add("brick_red", ChamferBoxGeometry(10.6, 1.15, 1.45, 0.04):Translate(0.0, 5.35, 0.0))
        b:Add("granite", ChamferBoxGeometry(11.1, 0.28, 1.72, 0.03):Translate(0.0, 6.06, 0.0))
        -- 底部暖黄灯带
        b:Add("emissive_warm", ChamferBoxGeometry(7.2, 0.08, 0.14, 0.01):Translate(0.0, 4.74, 0.0), { castShadows = false })
    end, 11)

    local bannersByEra = {}
    for _, yr in ipairs({ 2015, 2018, 2020, 2023, 2030, 2035 }) do
        local bn = root:CreateChild("ArchBanner_" .. tostring(yr))
        bn:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        local decalKey = "arch_" .. tostring(yr)
        PropFactory.AttachSignBoard(bn, "Front", decalKey, 1.15, Vector3(0.0, 5.35, 0.75), "+Z")
        PropFactory.AttachSignBoard(bn, "Back", decalKey, 1.15, Vector3(0.0, 5.35, -0.75), "-Z")
        bn:SetDeepEnabled(yr == 2015)
        bannersByEra[yr] = bn
    end

    return root, bannersByEra[2015], bannersByEra[2018], bannersByEra
end

--- 毕业行李箱与书箱堆
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateLuggageCluster(parent, pos, yaw)
    local node = parent:CreateChild("LuggageCluster")
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    node.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(node, "luggage_cluster_v1", function(b)
        b:Add("vcol_gloss", ChamferBoxGeometry(0.55, 0.80, 0.30, 0.04):Translate(-0.35, 0.40, 0.0), { color = Color(0.22, 0.46, 0.78) })
        b:Add("metal_steel", CylinderGeometry(0.02, 0.02, 0.35, 8):Translate(-0.45, 0.96, -0.05))
        b:Add("metal_steel", CylinderGeometry(0.02, 0.02, 0.35, 8):Translate(-0.25, 0.96, -0.05))
        b:Add("vcol_gloss", ChamferBoxGeometry(0.48, 0.66, 0.28, 0.04):ApplyQuaternion(Quaternion(0.0, 22.0, 0.0)):Translate(0.32, 0.33, 0.14), { color = Color(0.84, 0.34, 0.28) })
        b:Add("cardboard", ChamferBoxGeometry(0.62, 0.46, 0.50, 0.02):Translate(0.06, 0.23, -0.42))
    end, 19)
    return node
end

--- 老周二手寄存推车（A 区开局可借走）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateLaoZhouCart(parent, pos)
    local node = parent:CreateChild("LaoZhouCart")
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    node.rotation = Quaternion(0.0, 25.0, 0.0)
    buildAndAttach(node, "laozhou_cart_v1", function(b)
        -- 车架 + 四个车轮 + 木板台面 + 推手 + 小煤气罐
        b:Add("metal_worn", ChamferBoxGeometry(1.55, 0.68, 0.88, 0.03):Translate(0.0, 0.64, 0.0))
        b:Add("wood", ChamferBoxGeometry(1.66, 0.08, 0.96, 0.02):Translate(0.0, 1.02, 0.0))
        b:Add("metal_steel", ChamferBoxGeometry(0.82, 0.06, 0.60, 0.01):Translate(0.12, 1.09, 0.0))
        b:Add("vcol_matte", CylinderGeometry(0.18, 0.18, 0.52, 12):Translate(-0.48, 0.46, 0.0), { color = Color(0.24, 0.56, 0.80) })
        -- 推把
        b:Add("metal_steel", CylinderGeometry(0.025, 0.025, 0.72, 8):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(-0.92, 1.04, 0.0))
        -- 双大轮 + 双小轮
        local bigWheel = CylinderGeometry(0.28, 0.28, 0.10, 16):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT))
        b:Add("rubber", bigWheel:Clone():Translate(0.35, 0.28, 0.48))
        b:Add("rubber", bigWheel:Clone():Translate(0.35, 0.28, -0.48))
        local smallWheel = CylinderGeometry(0.14, 0.14, 0.08, 12):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT))
        b:Add("rubber", smallWheel:Clone():Translate(-0.58, 0.14, 0.36))
        b:Add("rubber", smallWheel:Clone():Translate(-0.58, 0.14, -0.36))
    end, 23)
    return node
end

--- 毕业生就业公告栏
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateJobBoard(parent, pos)
    local node = parent:CreateChild("JobBoard")
    node.position = pos
    buildAndAttach(node, "job_board_v1", function(b)
        b:Add("wood", ChamferBoxGeometry(0.16, 2.5, 0.16, 0.02):Translate(-1.65, 1.25, 0.0))
        b:Add("wood", ChamferBoxGeometry(0.16, 2.5, 0.16, 0.02):Translate(1.65, 1.25, 0.0))
        b:Add("wood", ChamferBoxGeometry(3.6, 1.7, 0.18, 0.03):Translate(0.0, 1.72, 0.0))
        b:Add("brick_warm", ChamferBoxGeometry(3.85, 0.22, 0.65, 0.03):Translate(0.0, 2.62, 0.0))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("job_board", 1.48), "-Z"):Translate(0.0, 1.72, -0.10), { castShadows = false })
    end, 31)
    return node
end

--- A 区平行人生 3D 纪念碑（返回根节点、可点亮发光核心节点及 5 块遗憾发光铭牌表）
---@param parent Node
---@param pos Vector3
---@return Node root, Node glowCore, table<string, Node> regretPlaques
function PropFactory.CreateMonument(parent, pos)
    local root = parent:CreateChild("LifeMonument")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "life_monument_v1", function(b)
        b:Add("granite", ChamferBoxGeometry(3.2, 0.30, 3.2, 0.04):Translate(0.0, 0.15, 0.0))
        b:Add("granite", ChamferBoxGeometry(2.3, 0.36, 2.3, 0.04):Translate(0.0, 0.48, 0.0))
        b:Add("marble", ChamferBoxGeometry(1.15, 3.35, 1.15, 0.06):Translate(0.0, 2.32, 0.0))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("monument_plaque", 0.72), "-Z"):Translate(0.0, 1.45, -0.59), { castShadows = false })
    end, 41)

    local glowCore = root:CreateChild("MonumentGlowCore")
    glowCore:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local ringSm = glowCore:CreateComponent("StaticModel") --[[@as StaticModel]]
    ringSm.model = TorusGeometry(0.88, 0.09, 12, 28):ToModel()
    ringSm.material = MaterialLibrary.Get("emissive_neon_gold")
    ringSm.castShadows = false
    glowCore.position = Vector3(0.0, 4.18, 0.0)
    glowCore:SetDeepEnabled(false)

    -- 5 块「当年遗憾」发光铭牌挂件（分别对应 REGRET_01..05，达成心愿时点亮）
    ---@type table<string, Node>
    local regretPlaques = {}
    local plaqueSpecs = {
        { id = "REGRET_01", pos = Vector3(0.0, 2.48, -0.60), yaw = 0.0, mat = "emissive_neon_gold" },
        { id = "REGRET_02", pos = Vector3(0.60, 2.48, 0.0), yaw = -90.0, mat = "emissive_neon_cyan" },
        { id = "REGRET_03", pos = Vector3(0.0, 2.48, 0.60), yaw = 180.0, mat = "emissive_neon_pink" },
        { id = "REGRET_04", pos = Vector3(-0.60, 2.48, 0.0), yaw = 90.0, mat = "emissive_neon_orange" },
        { id = "REGRET_05", pos = Vector3(0.0, 3.24, -0.60), yaw = 0.0, mat = "emissive_green" },
    }
    for _, spec in ipairs(plaqueSpecs) do
        local pNode = root:CreateChild("Monument_Plaque_" .. spec.id)
        pNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        pNode.position = spec.pos
        pNode.rotation = Quaternion(0.0, spec.yaw, 0.0)
        buildAndAttach(pNode, "monument_regret_plaque_" .. spec.id, function(b)
            b:Add("metal_brushed", ChamferBoxGeometry(0.76, 0.44, 0.07, 0.015))
            b:Add(spec.mat, ChamferBoxGeometry(0.64, 0.30, 0.04, 0.008):Translate(0.0, 0.0, -0.03), { castShadows = false })
            b:Add(spec.mat, OctahedronGeometry(0.08, 0):Translate(0.0, 0.28, -0.02), { castShadows = false })
        end)
        pNode:SetDeepEnabled(false)
        regretPlaques[spec.id] = pNode
    end

    return root, glowCore, regretPlaques
end

--- 风格化双层行道树
---@param parent Node
---@param pos Vector3
---@param scale? number
---@return Node
function PropFactory.CreateStreetTree(parent, pos, scale)
    local node = parent:CreateChild("StreetTree")
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    local s = scale or 1.0
    node.scale = Vector3(s, s, s)
    buildAndAttach(node, "street_tree_v1", function(b)
        b:Add("granite", ChamferBoxGeometry(1.15, 0.22, 1.15, 0.03):Translate(0.0, 0.11, 0.0))
        b:Add("wood", CylinderGeometry(0.14, 0.22, 2.3, 8):Translate(0.0, 1.25, 0.0))
        b:Add("vcol_matte", IcosahedronGeometry(1.22, 1):Translate(0.0, 2.75, 0.0), { color = Color(0.22, 0.54, 0.26) })
        b:Add("vcol_matte", IcosahedronGeometry(0.88, 1):Translate(0.35, 3.52, -0.18), { color = Color(0.30, 0.66, 0.30) })
    end, 53)
    return node
end

--- 夜市/街区铸铁路灯杆（含自发光灯罩，castShadows=false 防遮挡自光）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateStreetLamp(parent, pos, yaw)
    local node = parent:CreateChild("StreetLamp")
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    node.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(node, "street_lamp_v1", function(b)
        b:Add("metal_brushed", CylinderGeometry(0.14, 0.20, 0.5, 8):Translate(0.0, 0.25, 0.0))
        b:Add("metal_brushed", CylinderGeometry(0.06, 0.09, 4.1, 8):Translate(0.0, 2.50, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(0.10, 0.10, 1.05, 0.02):Translate(0.0, 4.48, 0.45))
        b:Add("emissive_warm", SphereGeometry(0.22, 10, 8):Translate(0.0, 4.30, 0.90), { castShadows = false })
    end)
    return node
end

-- ============================================================================
-- B 区：主角烤冷面摊（Lv1 / Lv2 霓虹升级 / 临时防雨棚 / 动态钱箱）+ 梅姐 + 老陈 + 补给点
-- ============================================================================

--- 主角 Lv1 烤冷面手推车摊位（面朝 +X 东侧排队客流，含动态堆高钱箱节点）
---@param parent Node
---@param pos Vector3
---@return Node root, Node[] cashTiers
function PropFactory.CreateStallLv1(parent, pos)
    local root = parent:CreateChild("Stall_Lv1_Cart")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos

    local anchor, loadedHero = createHeroAnchor(root, "StallL1")
    if not loadedHero then
        buildAndAttach(anchor, "stall_lv1_cart_v1", function(b)
            -- 红白暖漆车身 + 车轮
            b:Add("paint_prop", ChamferBoxGeometry(1.18, 0.86, 2.35, 0.04):Translate(0.0, 0.62, 0.0), { color = Color(0.86, 0.28, 0.22) })
            b:Add("paint_prop", ChamferBoxGeometry(1.22, 0.24, 2.38, 0.02):Translate(0.0, 0.96, 0.0), { color = Color(0.96, 0.92, 0.82) })
            local wGeo = CylinderGeometry(0.26, 0.26, 0.11, 16):ApplyQuaternion(Quaternion(90.0, Vector3.FORWARD))
            b:Add("rubber", wGeo:Clone():Translate(-0.56, 0.26, 0.78))
            b:Add("rubber", wGeo:Clone():Translate(-0.56, 0.26, -0.78))
            b:Add("rubber", wGeo:Clone():Translate(0.56, 0.26, 0.78))
            b:Add("rubber", wGeo:Clone():Translate(0.56, 0.26, -0.78))

            -- 不锈钢操作台 + 大号铁板 + 炭火暖橙炉膛
            b:Add("metal_steel", ChamferBoxGeometry(1.30, 0.08, 2.48, 0.02):Translate(0.0, 1.12, 0.0))
            b:Add("metal_brushed", ChamferBoxGeometry(0.84, 0.07, 1.32, 0.01):Translate(0.05, 1.20, 0.15))
            b:Add("emissive_charcoal", ChamferBoxGeometry(0.76, 0.04, 1.18, 0.01):Translate(0.05, 1.17, 0.15), { castShadows = false })
            -- 铁板上的冷面片与荷包蛋装饰
            b:Add("vcol_matte", ChamferBoxGeometry(0.28, 0.03, 0.34, 0.01):Translate(0.04, 1.25, 0.35), { color = Color(0.94, 0.78, 0.44) })
            b:Add("vcol_matte", CylinderGeometry(0.08, 0.08, 0.03, 10):Translate(0.04, 1.27, 0.35), { color = Color(0.98, 0.76, 0.16) })

            -- 调料瓶（甜面酱/蒜蓉辣酱/孜然）与蛋托
            b:Add("vcol_gloss", CylinderGeometry(0.05, 0.055, 0.24, 10):Translate(-0.26, 1.28, -0.68), { color = Color(0.86, 0.20, 0.16) })
            b:Add("vcol_gloss", CylinderGeometry(0.05, 0.055, 0.24, 10):Translate(-0.26, 1.28, -0.84), { color = Color(0.96, 0.72, 0.18) })
            b:Add("vcol_gloss", CylinderGeometry(0.05, 0.055, 0.24, 10):Translate(-0.26, 1.28, -1.00), { color = Color(0.32, 0.62, 0.34) })
            b:Add("cardboard", ChamferBoxGeometry(0.46, 0.38, 0.48, 0.02):Translate(-0.92, 0.19, -0.65))

            -- 简易灯杆 + 暖黄白炽灯 + 朝 +X 的 Lv1 招牌（顶高 y=2.74m 严守在 3.25m 防雨棚之下不穿顶）
            b:Add("metal_steel", CylinderGeometry(0.03, 0.03, 1.44, 8):Translate(-0.46, 1.82, 1.05))
            b:Add("metal_steel", CylinderGeometry(0.03, 0.03, 1.44, 8):Translate(-0.46, 1.82, -1.05))
            b:Add("wood", ChamferBoxGeometry(0.12, 0.62, 2.20, 0.02):Translate(-0.46, 2.43, 0.0))
            b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("stall_lv1_sign", 0.58), "+X"):Translate(-0.39, 2.43, 0.0), { castShadows = false })
            b:Add("emissive_warm", SphereGeometry(0.13, 10, 8):Translate(0.16, 2.34, 0.0), { castShadows = false })

            -- 2015 绿色扫码收款立牌（摆在台面右前方）
            b:Add("vcol_matte", ChamferBoxGeometry(0.06, 0.46, 0.34, 0.01):Translate(0.46, 1.38, -0.82), { color = Color(0.16, 0.68, 0.38) })
            b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("qr_stand", 0.42), "+X"):Translate(0.50, 1.39, -0.82), { castShadows = false })

            -- 收钱木箱底座（+Z 端）
            b:Add("wood", ChamferBoxGeometry(0.38, 0.16, 0.46, 0.02):Translate(0.32, 1.24, 0.92))
        end, 61)
    end

    -- 5 档肉眼可见堆高的钞票层（供 SetCashboxVisual 控制显隐）
    ---@type Node[]
    local cashTiers = {}
    local billGeo = ChamferBoxGeometry(0.28, 0.06, 0.36, 0.01):ToModel()
    local billMat = MaterialLibrary.CreateSolidPBR(Color(0.92, 0.36, 0.40, 1.0), 0.62, 0.0, Vector3(0.18, 0.08, 0.04))
    local cashX = loadedHero and 0.28 or 0.32
    local cashBaseY = loadedHero and 1.12 or 1.30
    local cashZ = loadedHero and 0.80 or 0.92
    for i = 1, 5 do
        local tierNode = root:CreateChild("CashStack_" .. tostring(i))
        tierNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        tierNode.position = Vector3(cashX, cashBaseY + (i - 1) * 0.065, cashZ)
        local sm = tierNode:CreateComponent("StaticModel") --[[@as StaticModel]]
        sm.model = billGeo
        sm.material = billMat
        sm.castShadows = false
        tierNode:SetDeepEnabled(false)
        table.insert(cashTiers, tierNode)
    end

    return root, cashTiers
end

--- SQ_01 老陈颁发的「合规示范小红旗」3D 挂件（插在摊位东南前角，不挡烹饪与招牌）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateStallRedFlag(parent, pos)
    local root = parent:CreateChild("Prop_Stall_RedFlag")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "prop_stall_red_flag_v1", function(b)
        b:Add("metal_steel", CylinderGeometry(0.02, 0.024, 0.96, 8):Translate(0.58, 1.60, -1.10))
        b:Add("emissive_neon_gold", SphereGeometry(0.048, 10, 8):Translate(0.58, 2.10, -1.10), { castShadows = false })
        b:Add("vcol_gloss", ChamferBoxGeometry(0.035, 0.36, 0.48, 0.006):Translate(0.58, 1.86, -1.34), { color = Color(0.92, 0.14, 0.14) })
        b:Add("emissive_neon_gold", ChamferBoxGeometry(0.052, 0.10, 0.10, 0.005):ApplyQuaternion(Quaternion(45.0, Vector3.RIGHT)):Translate(0.58, 1.88, -1.34), { castShadows = false })
        b:Add("emissive_neon_gold", ChamferBoxGeometry(0.042, 0.028, 0.48, 0.003):Translate(0.58, 1.68, -1.34), { castShadows = false })
    end)
    root:SetDeepEnabled(false)
    return root
end

--- 主角 Lv2 霓虹防雨棚加强升级件（净高 >= 3.35m，立柱与东檐收窄避开主角与帮工，招牌居棚顶外上方不穿顶）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateStallLv2Upgrade(parent, pos)
    local root = parent:CreateChild("Stall_Lv2_Neon")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos

    local anchor, loadedHero = createHeroAnchor(root, "StallL2")
    if not loadedHero then
        buildAndAttach(anchor, "stall_lv2_neon_v2", function(b)
            -- 4 根加固镀锌立柱（前柱收至 x=+0.88、Z 跨度 [-1.75,+2.35]，彻底避开主角烹饪圈与帮工站位）
            for _, z in ipairs({ -1.75, 2.35 }) do
                b:Add("metal_steel", CylinderGeometry(0.052, 0.058, 3.56, 8):Translate(-1.30, 1.78, z))
                b:Add("metal_steel", CylinderGeometry(0.052, 0.058, 3.42, 8):Translate(0.88, 1.71, z))
            end
            -- 高净空防雨波纹顶棚（下沿净高 >= 3.37m，东沿止于 x=+1.10 不压帮工与俯视角视野）
            b:Add("tarp_blue", ChamferBoxGeometry(2.50, 0.14, 4.40, 0.03):ApplyQuaternion(Quaternion(-3.5, Vector3.FORWARD)):Translate(-0.15, 3.52, 0.30))
            b:Add("tarp_orange", ChamferBoxGeometry(0.14, 0.20, 4.40, 0.02):Translate(1.10, 3.35, 0.30))

            -- 巨幅 HDR 霓虹灯牌框 + 中文王牌招牌（严格立于棚顶外上方 y∈[3.69,4.67]，绝不穿顶与遮挡帮工）
            b:Add("metal_brushed", ChamferBoxGeometry(0.22, 0.98, 3.30, 0.03):Translate(1.04, 4.18, 0.25))
            b:Add("emissive_neon_orange", ChamferBoxGeometry(0.08, 0.08, 3.38, 0.01):Translate(1.16, 4.69, 0.25), { castShadows = false })
            b:Add("emissive_neon_pink", ChamferBoxGeometry(0.08, 0.08, 3.38, 0.01):Translate(1.16, 3.67, 0.25), { castShadows = false })
            b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.08, 1.06, 0.08, 0.01):Translate(1.16, 4.18, -1.41), { castShadows = false })
            b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.08, 1.06, 0.08, 0.01):Translate(1.16, 4.18, 1.91), { castShadows = false })
            b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("stall_lv2_neon", 0.90), "+X"):Translate(1.17, 4.18, 0.25), { castShadows = false })

            -- 棚檐 5 颗暖黄夜市彩灯泡（抬高至 y=3.18m 远高于人头）
            for i = -2, 2 do
                b:Add("emissive_warm", SphereGeometry(0.085, 8, 6):Translate(1.04, 3.18, 0.30 + i * 0.85), { castShadows = false })
            end

            -- 副铁板帮工扩展台（+Z 侧，给兼职学弟使用，紧贴主车北侧留足东侧操作走道）
            b:Add("metal_steel", ChamferBoxGeometry(0.96, 0.96, 0.96, 0.03):Translate(0.0, 0.48, 1.72))
            b:Add("emissive_charcoal", ChamferBoxGeometry(0.62, 0.04, 0.66, 0.01):Translate(0.0, 0.99, 1.72), { castShadows = false })
            b:Add("cardboard", ChamferBoxGeometry(0.54, 0.44, 0.54, 0.02):Translate(-0.98, 0.22, 1.72))
            b:Add("cardboard", ChamferBoxGeometry(0.46, 0.38, 0.46, 0.02):Translate(-0.96, 0.62, 1.70))
        end, 67)
    end
    root:SetDeepEnabled(false)
    return root
end

--- 主角 Lv3 夜市网红大排档露天餐座扩展件（南侧 z∈[-4.4,-1.8] 独立木地台+折叠桌椅+冰柜+网红灯串+侧立霓虹牌）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateStallLv3Patio(parent, pos)
    local root = parent:CreateChild("Stall_Lv3_Patio")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "stall_lv3_patio_v1", function(b)
        -- 温暖木质露天就餐地台（避开主摊与 -17.8 烹饪圈）
        b:Add("wood", ChamferBoxGeometry(3.10, 0.05, 2.65, 0.01):Translate(0.25, 0.025, -3.10))

        -- 2 张夜市折叠方桌 + 4 把红蓝塑料圆凳
        local tables = {
            { x = -0.42, z = -2.55 },
            { x = 0.88, z = -3.60 },
        }
        for idx, t in ipairs(tables) do
            b:Add("wood", ChamferBoxGeometry(0.92, 0.05, 0.84, 0.01):Translate(t.x, 0.72, t.z))
            b:Add("metal_steel", CylinderGeometry(0.025, 0.028, 0.68, 8):Translate(t.x - 0.36, 0.36, t.z - 0.32))
            b:Add("metal_steel", CylinderGeometry(0.025, 0.028, 0.68, 8):Translate(t.x + 0.36, 0.36, t.z - 0.32))
            b:Add("metal_steel", CylinderGeometry(0.025, 0.028, 0.68, 8):Translate(t.x - 0.36, 0.36, t.z + 0.32))
            b:Add("metal_steel", CylinderGeometry(0.025, 0.028, 0.68, 8):Translate(t.x + 0.36, 0.36, t.z + 0.32))
            -- 桌上暖色纸巾盒与串串碗
            b:Add("vcol_matte", ChamferBoxGeometry(0.16, 0.10, 0.12, 0.01):Translate(t.x + 0.12, 0.80, t.z), { color = Color(0.96, 0.86, 0.54) })
            local stoolCol = (idx == 1) and Color(0.86, 0.22, 0.20) or Color(0.22, 0.54, 0.86)
            b:Add("vcol_gloss", CylinderGeometry(0.19, 0.21, 0.44, 10):Translate(t.x - 0.68, 0.24, t.z), { color = stoolCol })
            b:Add("vcol_gloss", CylinderGeometry(0.19, 0.21, 0.44, 10):Translate(t.x + 0.68, 0.24, t.z), { color = stoolCol })
        end

        -- 冰饮冰柜 + 霓虹冷饮灯箱
        b:Add("vcol_gloss", ChamferBoxGeometry(0.68, 0.86, 0.96, 0.03):Translate(-0.92, 0.48, -3.86), { color = Color(0.88, 0.24, 0.22) })
        b:Add("metal_brushed", ChamferBoxGeometry(0.70, 0.08, 0.98, 0.01):Translate(-0.92, 0.92, -3.86))
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.06, 0.14, 0.82, 0.01):Translate(-0.56, 0.72, -3.86), { castShadows = false })

        -- 3 根 L 型周界镀锌灯柱 + 正交暖色网红串灯架（灯柱分居招牌左右两端，绝不挡招牌视线）
        b:Add("metal_steel", CylinderGeometry(0.045, 0.052, 3.35, 8):Translate(-1.15, 1.675, -1.85))
        b:Add("metal_steel", CylinderGeometry(0.045, 0.052, 3.35, 8):Translate(-1.15, 1.675, -4.25))
        b:Add("metal_steel", CylinderGeometry(0.045, 0.052, 3.35, 8):Translate(1.55, 1.675, -4.25))
        -- 西侧横梁沿 Z 轴贯通 (-1.15, 3.26, -1.85..-4.25)
        b:Add("metal_steel", CylinderGeometry(0.02, 0.02, 2.40, 6):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(-1.15, 3.26, -3.05))
        for idxW, wz in ipairs({ -2.15, -2.95, -3.75 }) do
            local wMat = (idxW % 2 == 1) and "emissive_neon_orange" or "emissive_warm"
            b:Add(wMat, SphereGeometry(0.085, 8, 6):Translate(-1.10, 3.18, wz), { castShadows = false })
        end
        -- 南侧横梁沿 X 轴贯通 (-1.15..+1.55, 3.26, -4.25)
        b:Add("metal_steel", CylinderGeometry(0.02, 0.02, 2.70, 6):ApplyQuaternion(Quaternion(90.0, Vector3.FORWARD)):Translate(0.20, 3.26, -4.25))
        for idxS, sx in ipairs({ -0.85, -0.32, 0.20, 0.72, 1.25 }) do
            local sMat = (idxS % 3 == 0) and "emissive_neon_pink" or ((idxS % 2 == 1) and "emissive_neon_orange" or "emissive_warm")
            b:Add(sMat, SphereGeometry(0.085, 8, 6):Translate(sx, 3.18, -4.25), { castShadows = false })
        end

        -- 侧立高架霓虹招牌（贴于 -X 侧边缘，面朝 +X 广场不与 Lv2 棚顶穿模）
        b:Add("metal_brushed", ChamferBoxGeometry(0.14, 0.72, 2.25, 0.02):Translate(-1.18, 2.38, -2.95))
        b:Add("emissive_neon_orange", ChamferBoxGeometry(0.05, 0.06, 2.30, 0.01):Translate(-1.10, 2.75, -2.95), { castShadows = false })
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.05, 0.06, 2.30, 0.01):Translate(-1.10, 2.01, -2.95), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("stall_lv2_neon", 0.66), "+X"):Translate(-1.09, 2.38, -2.95), { castShadows = false })
    end, 73)
    root:SetDeepEnabled(false)
    return root
end

--- 主角 Lv4 临街玻璃门实体小店（Phase 3：暖砖门头+落地玻璃橱窗+灯笼+高亮金边旗舰招牌，严格避开烹饪圈/帮工位/Lv3餐座）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateStallLv4Shop(parent, pos)
    local root = parent:CreateChild("Stall_Lv4_Shop")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "stall_lv4_shop_v1", function(b)
        -- 西侧店铺室内底座地坪 + 红砖后墙 (x=-1.68, z∈[-1.65,+2.60])
        b:Add("wood_parquet", ChamferBoxGeometry(1.75, 0.032, 4.45, 0.008):Translate(-1.02, 0.016, 0.45))
        b:Add("brick_warm", ChamferBoxGeometry(0.32, 3.62, 4.45, 0.03):Translate(-1.74, 1.81, 0.45))
        -- 暖光落地橱窗背屏（+X 侧店堂内景亮窗 + 木格窗框）
        b:Add("emissive_window_warm", ChamferBoxGeometry(0.08, 2.35, 3.65, 0.01):Translate(-1.54, 1.56, 0.45), { castShadows = false })
        b:Add("glass_window", ChamferBoxGeometry(0.05, 2.40, 3.72, 0.01):Translate(-1.46, 1.56, 0.45), { castShadows = false })
        b:Add("wood", ChamferBoxGeometry(0.14, 0.14, 3.85, 0.02):Translate(-1.46, 2.78, 0.45))
        b:Add("wood", ChamferBoxGeometry(0.14, 0.28, 3.85, 0.02):Translate(-1.46, 0.24, 0.45))
        for _, mz in ipairs({ -1.38, -0.46, 0.45, 1.36, 2.28 }) do
            b:Add("wood", ChamferBoxGeometry(0.14, 2.58, 0.14, 0.015):Translate(-1.46, 1.52, mz))
        end

        -- 南北侧暖砖/胡桃木门框侧翼（严格收至 x≤+0.80，不挡主厨与帮工站位）
        for _, sz in ipairs({ -1.68, 2.58 }) do
            b:Add("brick_warm", ChamferBoxGeometry(2.58, 3.55, 0.24, 0.03):Translate(-0.56, 1.775, sz))
            b:Add("wood", ChamferBoxGeometry(0.22, 3.62, 0.30, 0.02):Translate(0.76, 1.81, sz))
        end

        -- 旗舰店二层门头坡屋檐 + 金边木横梁（净高 y=3.32..4.45m，稳立在 StallL2 3.1m 之上零穿模）
        b:Add("wood", ChamferBoxGeometry(2.96, 0.24, 4.70, 0.03):Translate(-0.44, 3.42, 0.45))
        b:Add("corrugated", ChamferBoxGeometry(3.22, 0.24, 4.86, 0.04):ApplyQuaternion(Quaternion(-8.0, Vector3.FORWARD)):Translate(-0.46, 3.68, 0.45))
        b:Add("metal_brushed", ChamferBoxGeometry(0.20, 0.96, 3.60, 0.03):Translate(0.84, 4.02, 0.45))
        b:Add("emissive_neon_gold", ChamferBoxGeometry(0.08, 0.07, 3.66, 0.01):Translate(0.95, 4.52, 0.45), { castShadows = false })
        b:Add("emissive_neon_gold", ChamferBoxGeometry(0.08, 0.07, 3.66, 0.01):Translate(0.95, 3.52, 0.45), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("stall_lv4_shop", 0.88), "+X"):Translate(0.96, 4.02, 0.45), { castShadows = false })

        -- 门头两侧暖红金边大灯笼
        for _, lz in ipairs({ -1.52, 2.42 }) do
            b:Add("metal_steel", CylinderGeometry(0.025, 0.025, 0.36, 8):Translate(0.84, 3.22, lz))
            b:Add("emissive_neon_orange", SphereGeometry(0.22, 10, 8):Translate(0.84, 2.94, lz), { castShadows = false })
            b:Add("emissive_neon_gold", CylinderGeometry(0.14, 0.14, 0.06, 10):Translate(0.84, 3.15, lz), { castShadows = false })
        end
    end, 77)
    root:SetDeepEnabled(false)
    return root
end

--- 临时手动撑起的防雨油布棚（MQ_06 暴雨撑棚专用，顶棚净高 >= 3.34m 绝不切主角且不与 Lv1 招牌穿顶）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateTempRainAwning(parent, pos)
    local root = parent:CreateChild("Stall_TempRainAwning")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "temp_rain_awning_v2", function(b)
        for _, z in ipairs({ -1.55, 1.55 }) do
            b:Add("metal_worn", CylinderGeometry(0.04, 0.04, 3.52, 8):Translate(-1.15, 1.76, z))
            b:Add("metal_worn", CylinderGeometry(0.04, 0.04, 3.36, 8):Translate(0.95, 1.68, z))
        end
        b:Add("tarp_blue", ChamferBoxGeometry(2.55, 0.08, 3.45, 0.02):ApplyQuaternion(Quaternion(-3.5, Vector3.FORWARD)):Translate(-0.08, 3.46, 0.0))
        b:Add("tarp_orange", ChamferBoxGeometry(0.14, 0.16, 3.45, 0.01):Translate(1.16, 3.33, 0.0))
    end, 71)
    root:SetDeepEnabled(false)
    return root
end

--- 隔壁梅姐十年铁板炒粉摊
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateMeiJieStall(parent, pos)
    local root = parent:CreateChild("MeiJieStall")
    root.position = pos
    buildAndAttach(root, "meijie_stall_v1", function(b)
        b:Add("paint_prop", ChamferBoxGeometry(1.32, 0.96, 2.65, 0.04):Translate(0.0, 0.50, 0.0), { color = Color(0.76, 0.22, 0.34) })
        b:Add("metal_steel", ChamferBoxGeometry(1.42, 0.08, 2.75, 0.02):Translate(0.0, 1.02, 0.0))
        b:Add("emissive_charcoal", CylinderGeometry(0.38, 0.34, 0.08, 14):Translate(0.08, 1.10, 0.15), { castShadows = false })
        for _, z in ipairs({ -1.25, 1.25 }) do
            b:Add("metal_brushed", CylinderGeometry(0.045, 0.045, 2.8, 8):Translate(-0.62, 1.40, z))
            b:Add("metal_brushed", CylinderGeometry(0.045, 0.045, 2.8, 8):Translate(0.68, 1.40, z))
        end
        b:Add("tarp_orange", ChamferBoxGeometry(2.15, 0.14, 3.15, 0.02):Translate(0.05, 2.82, 0.0))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("meijie_sign", 0.68), "+X"):Translate(0.84, 2.42, 0.0), { castShadows = false })
        -- 两盏红灯笼 + 两张塑料圆凳
        b:Add("emissive_neon_pink", SphereGeometry(0.20, 10, 8):Translate(0.95, 2.38, -1.18), { castShadows = false })
        b:Add("emissive_neon_pink", SphereGeometry(0.20, 10, 8):Translate(0.95, 2.38, 1.18), { castShadows = false })
        b:Add("vcol_gloss", CylinderGeometry(0.18, 0.22, 0.44, 10):Translate(1.52, 0.22, -0.55), { color = Color(0.86, 0.26, 0.22) })
        b:Add("vcol_gloss", CylinderGeometry(0.18, 0.22, 0.44, 10):Translate(1.52, 0.22, 0.55), { color = Color(0.22, 0.48, 0.82) })
    end, 79)
    return root
end

--- 老陈夜市网格服务岗亭
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateLaoChenBooth(parent, pos)
    local root = parent:CreateChild("LaoChenBooth")
    root.position = pos
    buildAndAttach(root, "laochen_booth_v2", function(b)
        b:Add("paint_prop", ChamferBoxGeometry(2.35, 1.15, 2.25, 0.04):Translate(0.0, 0.575, 0.0), { color = Color(0.20, 0.38, 0.64) })
        b:Add("paint_prop", ChamferBoxGeometry(2.35, 0.42, 2.25, 0.03):Translate(0.0, 2.35, 0.0), { color = Color(0.92, 0.94, 0.97) })
        -- 四角窗柱 + 深色钢窗框/中梃与前方服务台板（避免纯白空窗块）
        for _, sx in ipairs({ -1.08, 1.08 }) do
            for _, sz in ipairs({ -1.04, 1.04 }) do
                b:Add("metal_brushed", ChamferBoxGeometry(0.14, 1.12, 0.14, 0.02):Translate(sx, 1.65, sz))
            end
        end
        b:Add("emissive_window_cool", ChamferBoxGeometry(2.02, 0.90, 1.92, 0.02):Translate(0.0, 1.66, 0.0), { castShadows = false })
        b:Add("metal_brushed", ChamferBoxGeometry(2.26, 0.08, 2.16, 0.01):Translate(0.0, 1.18, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(2.26, 0.08, 2.16, 0.01):Translate(0.0, 2.12, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(0.07, 0.94, 0.07, 0.01):Translate(0.0, 1.66, -1.01))
        b:Add("metal_brushed", ChamferBoxGeometry(0.07, 0.94, 0.07, 0.01):Translate(0.0, 1.66, 1.01))
        b:Add("metal_brushed", ChamferBoxGeometry(0.07, 0.94, 0.07, 0.01):Translate(-1.05, 1.66, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(0.07, 0.94, 0.07, 0.01):Translate(1.05, 1.66, 0.0))
        b:Add("metal_steel", ChamferBoxGeometry(1.50, 0.07, 0.28, 0.01):Translate(0.0, 1.14, -1.16))
        b:Add("corrugated", ChamferBoxGeometry(2.78, 0.18, 2.68, 0.03):Translate(0.0, 2.68, 0.0))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("laochen_sign", 0.56), "-Z"):Translate(0.0, 2.38, -1.16), { castShadows = false })
    end, 83)
    return root
end

--- 食材补给批发点（压薄底板顶面 y=0.022m 让绿色补给光环完整浮现 + 纸箱堆 + 冷藏箱 + 遮雨棚）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateSupplyPoint(parent, pos)
    local root = parent:CreateChild("SupplyPoint")
    root.position = pos
    buildAndAttach(root, "supply_point_v2", function(b)
        b:Add("concrete", ChamferBoxGeometry(4.2, 0.022, 3.6, 0.004):Translate(0.0, 0.011, 0.0))
        for _, x in ipairs({ -1.8, 1.8 }) do
            for _, z in ipairs({ -1.5, 1.5 }) do
                b:Add("metal_worn", CylinderGeometry(0.055, 0.055, 2.68, 8):Translate(x, 1.36, z))
            end
        end
        b:Add("corrugated", ChamferBoxGeometry(4.3, 0.16, 3.7, 0.03):Translate(0.0, 2.72, 0.0))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("supply_sign", 0.62), "+X"):Translate(1.92, 2.32, 0.0), { castShadows = false })
        -- 堆叠纸箱与蓝色冷链保温箱（严密落座于 y=0.022m 水泥地坪）
        b:Add("cardboard", ChamferBoxGeometry(0.85, 0.65, 0.75, 0.02):Translate(-0.85, 0.35, -0.55))
        b:Add("cardboard", ChamferBoxGeometry(0.75, 0.58, 0.68, 0.02):Translate(-0.82, 0.96, -0.52))
        b:Add("cardboard", ChamferBoxGeometry(0.82, 0.62, 0.72, 0.02):Translate(-0.78, 0.33, 0.45))
        b:Add("vcol_gloss", ChamferBoxGeometry(1.15, 0.72, 0.76, 0.04):Translate(0.55, 0.38, 0.65), { color = Color(0.18, 0.54, 0.88) })
        b:Add("vcol_gloss", ChamferBoxGeometry(1.18, 0.10, 0.78, 0.02):Translate(0.55, 0.79, 0.65), { color = Color(0.94, 0.96, 0.98) })
    end, 89)
    return root
end

--- 网红打卡墙 & 老周茶座
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateCheckinWall(parent, pos)
    local root = parent:CreateChild("CheckinWall")
    root.position = pos
    buildAndAttach(root, "checkin_wall_v1", function(b)
        b:Add("brick_warm", ChamferBoxGeometry(0.45, 3.2, 4.2, 0.04):Translate(0.0, 1.60, 0.0))
        b:Add("emissive_neon_pink", ChamferBoxGeometry(0.08, 0.10, 3.6, 0.01):Translate(0.26, 2.85, 0.0), { castShadows = false })
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.08, 0.10, 3.6, 0.01):Translate(0.26, 1.25, 0.0), { castShadows = false })
    end, 97)
    return root
end

---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateTeaCorner(parent, pos)
    local root = parent:CreateChild("LaoZhouTeaCorner")
    root.position = pos
    buildAndAttach(root, "tea_corner_v1", function(b)
        b:Add("wood", ChamferBoxGeometry(1.15, 0.08, 1.15, 0.02):Translate(0.0, 0.74, 0.0))
        for _, sx in ipairs({ -0.46, 0.46 }) do
            for _, sz in ipairs({ -0.46, 0.46 }) do
                b:Add("wood", ChamferBoxGeometry(0.08, 0.72, 0.08, 0.01):Translate(sx, 0.36, sz))
            end
        end
        b:Add("vcol_gloss", CylinderGeometry(0.10, 0.12, 0.18, 10):Translate(0.12, 0.87, 0.05), { color = Color(0.92, 0.88, 0.80) })
        b:Add("wood", ChamferBoxGeometry(0.42, 0.42, 0.42, 0.02):Translate(-0.85, 0.21, 0.0))
        b:Add("wood", ChamferBoxGeometry(0.42, 0.42, 0.42, 0.02):Translate(0.85, 0.21, 0.0))
    end, 101)
    return root
end

-- ============================================================================
-- C 区：极光咖啡馆 & 无顶矮墙开放式 3D 孵化楼 101（含 4 槽工位道具）
-- ============================================================================

--- 极光咖啡馆主体 + 露天木甲板遮阳伞 + 投资人雅座（面朝 -X 十字路口）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateAuroraCafe(parent, pos)
    local root = parent:CreateChild("AuroraCafe")
    root.position = pos

    buildAndAttach(root, "aurora_cafe_shell_v1", function(b)
        -- 咖啡馆主体建筑（木梁 + 红砖 + 暖光大玻璃窗）
        b:Add("brick_warm", ChamferBoxGeometry(7.2, 4.1, 6.8, 0.05):Translate(0.0, 2.05, 0.0))
        b:Add("wood", ChamferBoxGeometry(7.6, 0.36, 7.2, 0.04):Translate(0.0, 4.24, 0.0))
        b:Add("emissive_window_warm", ChamferBoxGeometry(0.12, 2.35, 4.8, 0.02):Translate(-3.62, 1.72, 0.0), { castShadows = false })
        b:Add("wood", ChamferBoxGeometry(0.18, 2.60, 0.18, 0.02):Translate(-3.64, 1.72, -1.6))
        b:Add("wood", ChamferBoxGeometry(0.18, 2.60, 0.18, 0.02):Translate(-3.64, 1.72, 1.6))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("cafe_sign", 0.92), "-X"):Translate(-3.66, 3.45, 0.0), { castShadows = false })
        b:Add("emissive_warm", ChamferBoxGeometry(0.10, 0.08, 4.4, 0.01):Translate(-3.68, 2.94, 0.0), { castShadows = false })

        -- 露天木甲板（压薄至顶面 y=0.024m，避免脚底陷地与埋没地面光环）+ 两组露天遮阳伞与咖啡圆桌
        b:Add("wood_parquet", ChamferBoxGeometry(5.6, 0.024, 6.8, 0.004):Translate(-6.6, 0.012, 0.0))
        for _, tz in ipairs({ -1.75, 1.75 }) do
            b:Add("wood", CylinderGeometry(0.58, 0.58, 0.07, 16):Translate(-7.4, 0.78, tz))
            b:Add("metal_brushed", CylinderGeometry(0.05, 0.06, 2.65, 10):Translate(-7.4, 1.32, tz))
            b:Add("vcol_matte", ConeGeometry(1.38, 0.45, 10):Translate(-7.4, 2.68, tz), { color = Color(0.92, 0.84, 0.70) })
            b:Add("wood", ChamferBoxGeometry(0.45, 0.45, 0.45, 0.02):Translate(-6.45, 0.24, tz))
            b:Add("wood", ChamferBoxGeometry(0.45, 0.45, 0.45, 0.02):Translate(-8.35, 0.24, tz))
        end

        -- 投资人露天雅座（皮质卡座靠南墙外 z=-4.2，木茶几外移至 z=-5.35 彻底脱离红砖墙）
        b:Add("leather", ChamferBoxGeometry(2.0, 0.85, 0.92, 0.05):Translate(2.4, 0.44, -4.2))
        b:Add("wood", ChamferBoxGeometry(1.5, 0.62, 0.78, 0.03):Translate(2.4, 0.32, -5.35))
    end, 107)

    -- 咖啡露天吧台（AI 英雄道具热替换锚点 HeroPropAnchor_CafeBar）
    local barAnchor, loadedBar = createHeroAnchor(root, "CafeBar")
    barAnchor.position = Vector3(-4.5, 0.024, 0.0)
    if not loadedBar then
        buildAndAttach(barAnchor, "aurora_cafe_bar_v1", function(b)
            b:Add("wood", ChamferBoxGeometry(0.92, 1.02, 2.65, 0.03):Translate(0.0, 0.51, 0.0))
            b:Add("marble", ChamferBoxGeometry(1.02, 0.08, 2.75, 0.02):Translate(0.0, 1.05, 0.0))
            b:Add("metal_steel", ChamferBoxGeometry(0.44, 0.42, 0.56, 0.02):Translate(0.0, 1.30, -0.55))
            b:Add("emissive_warm", SphereGeometry(0.08, 8, 6):Translate(0.0, 1.48, 0.55), { castShadows = false })
        end, 109)
    end

    return root
end

--- 无顶矮墙开放式 3D 创业孵化办公室 101（绝不遮挡 45° office_build 俯视镜头！）
---@param parent Node
---@param pos Vector3
---@return Node root, Node sealNode
function PropFactory.CreateIncubatorOffice(parent, pos)
    local root = parent:CreateChild("IncubatorOffice101")
    root.position = pos
    buildAndAttach(root, "incubator_office_v1", function(b)
        -- 压薄工业水泥底边 + 明快木地板办公地坪（总顶面 y=0.028m，确保 y=0.04m 建造圈完整浮现且鞋底桌腿零陷地）
        b:Add("concrete", ChamferBoxGeometry(13.6, 0.018, 11.6, 0.003):Translate(0.0, 0.009, 0.0))
        b:Add("wood_parquet", ChamferBoxGeometry(11.8, 0.010, 9.8, 0.002):Translate(0.1, 0.023, 0.0))

        -- 无顶矮墙（北/东/南三面高 1.45m；西面中间留 3.6m 宽入口）
        b:Add("plaster", ChamferBoxGeometry(13.6, 1.45, 0.28, 0.03):Translate(0.0, 0.74, 5.72))
        b:Add("plaster", ChamferBoxGeometry(13.6, 1.45, 0.28, 0.03):Translate(0.0, 0.74, -5.72))
        b:Add("plaster", ChamferBoxGeometry(0.28, 1.45, 11.6, 0.03):Translate(6.72, 0.74, 0.0))
        -- 西侧矮墙南北两段（入口在 z = -1.0 附近，对应世界坐标 (+13, +9)）
        b:Add("plaster", ChamferBoxGeometry(0.28, 1.45, 4.4, 0.03):Translate(-6.72, 0.74, 3.55))
        b:Add("plaster", ChamferBoxGeometry(0.28, 1.45, 2.8, 0.03):Translate(-6.72, 0.74, -4.35))

        -- 入口门头框架 + 科技蓝发光条 + 中文门牌
        b:Add("metal_brushed", ChamferBoxGeometry(0.32, 3.3, 0.24, 0.02):Translate(-6.72, 1.72, -2.85))
        b:Add("metal_brushed", ChamferBoxGeometry(0.32, 3.3, 0.24, 0.02):Translate(-6.72, 1.72, 1.25))
        b:Add("metal_brushed", ChamferBoxGeometry(0.42, 0.96, 4.5, 0.03):Translate(-6.72, 3.35, -0.80))
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.08, 0.08, 4.55, 0.01):Translate(-6.94, 3.85, -0.80), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("office_sign", 0.84), "-X"):Translate(-6.95, 3.35, -0.80), { castShadows = false })
    end, 113)

    -- 破产封条预留节点（Phase 2 使用，Phase 1 默认隐藏）
    local sealNode = PropFactory.AttachSignBoard(
        root,
        "Office_BankruptcySeal",
        "bankrupt_seal",
        0.78,
        Vector3(-6.96, 1.85, -0.80),
        "-X"
    )
    sealNode:SetDeepEnabled(false)

    return root, sealNode
end

--- 孵化楼 101 内部 4 槽建造道具（槽1 双屏创始工位+白板，槽2 运营咖啡角，槽3 服务器机柜，槽4 AI全息终端）
---@param parent Node
---@param slotIndex integer 1..4
---@param pos Vector3
---@return Node
function PropFactory.CreateOfficeSlotProp(parent, slotIndex, pos)
    local root = parent:CreateChild("Office_SlotProp_" .. tostring(slotIndex))
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos

    if slotIndex == 1 then
        local anchor, loadedHero = createHeroAnchor(root, "OfficeDesk")
        if not loadedHero then
            buildAndAttach(anchor, "office_slot_1_desk_v1", function(b)
                -- 双人创始办公木桌 + 双发光显示器 + 键盘 + 两把工学椅
                b:Add("wood", ChamferBoxGeometry(2.6, 0.08, 1.25, 0.02):Translate(0.0, 0.78, 0.0))
                for _, sx in ipairs({ -1.15, 1.15 }) do
                    for _, sz in ipairs({ -0.52, 0.52 }) do
                        b:Add("metal_brushed", ChamferBoxGeometry(0.08, 0.74, 0.08, 0.01):Translate(sx, 0.37, sz))
                    end
                end
                -- 双屏显示器
                for _, mx in ipairs({ -0.62, 0.62 }) do
                    b:Add("metal_brushed", ChamferBoxGeometry(0.72, 0.44, 0.06, 0.01):Translate(mx, 1.16, 0.12))
                    b:Add("emissive_screen_blue", ChamferBoxGeometry(0.66, 0.38, 0.02, 0.005):Translate(mx, 1.16, 0.08), { castShadows = false })
                    b:Add("metal_brushed", ChamferBoxGeometry(0.10, 0.18, 0.12, 0.01):Translate(mx, 0.89, 0.14))
                    -- 办公椅
                    b:Add("leather", ChamferBoxGeometry(0.52, 0.10, 0.50, 0.02):Translate(mx, 0.46, -0.78))
                    b:Add("leather", ChamferBoxGeometry(0.50, 0.56, 0.10, 0.02):Translate(mx, 0.78, -1.00))
                    b:Add("metal_steel", CylinderGeometry(0.04, 0.04, 0.42, 8):Translate(mx, 0.22, -0.78))
                end
            end, 127)
        end
        -- 立式便签白板（北移至 z=+1.65，给站位 (16.0, 8.5) 的周子杰留出零穿模操作间，AI 工位也保留此贴士白板）
        buildAndAttach(root, "office_slot_1_whiteboard_v1", function(b)
            b:Add("metal_steel", ChamferBoxGeometry(0.08, 1.85, 0.08, 0.01):Translate(-1.05, 0.92, 1.65))
            b:Add("metal_steel", ChamferBoxGeometry(0.08, 1.85, 0.08, 0.01):Translate(1.05, 0.92, 1.65))
            b:Add("plaster", ChamferBoxGeometry(2.15, 1.20, 0.08, 0.02):Translate(0.0, 1.38, 1.65))
            b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("whiteboard_notes", 1.12), "-Z"):Translate(0.0, 1.38, 1.60), { castShadows = false })
        end, 129)
    elseif slotIndex == 2 then
        buildAndAttach(root, "office_slot_2_coffee_v1", function(b)
            b:Add("wood", ChamferBoxGeometry(2.2, 0.86, 0.90, 0.03):Translate(0.0, 0.43, 0.0))
            b:Add("marble", ChamferBoxGeometry(2.28, 0.08, 0.96, 0.02):Translate(0.0, 0.90, 0.0))
            b:Add("metal_steel", ChamferBoxGeometry(0.48, 0.46, 0.48, 0.02):Translate(-0.45, 1.16, 0.0))
            b:Add("emissive_warm", SphereGeometry(0.08, 8, 6):Translate(-0.45, 1.44, 0.0), { castShadows = false })
            -- 绿植盆栽
            b:Add("terracotta", CylinderGeometry(0.24, 0.18, 0.44, 10):Translate(0.95, 0.22, 0.0))
            b:Add("vcol_matte", IcosahedronGeometry(0.45, 1):Translate(0.95, 0.78, 0.0), { color = Color(0.22, 0.62, 0.30) })
        end, 131)
    elseif slotIndex == 3 then
        buildAndAttach(root, "office_slot_3_server_v1", function(b)
            for _, ox in ipairs({ -0.58, 0.58 }) do
                b:Add("metal_brushed", ChamferBoxGeometry(0.92, 2.05, 0.88, 0.03):Translate(ox, 1.025, 0.0))
                b:Add("emissive_green", ChamferBoxGeometry(0.62, 0.06, 0.04, 0.005):Translate(ox, 1.65, -0.46), { castShadows = false })
                b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.62, 0.06, 0.04, 0.005):Translate(ox, 1.35, -0.46), { castShadows = false })
                b:Add("emissive_green", ChamferBoxGeometry(0.62, 0.06, 0.04, 0.005):Translate(ox, 1.05, -0.46), { castShadows = false })
            end
        end, 137)
    else
        buildAndAttach(root, "office_slot_4_ai_v1", function(b)
            b:Add("metal_brushed", CylinderGeometry(1.15, 1.28, 0.24, 18):Translate(0.0, 0.12, 0.0))
            b:Add("metal_steel", ChamferBoxGeometry(1.65, 0.92, 0.92, 0.04):Translate(0.0, 0.70, 0.0))
            b:Add("emissive_neon_cyan", TorusGeometry(0.82, 0.06, 10, 24):Translate(0.0, 1.72, 0.0), { castShadows = false })
            b:Add("emissive_neon_pink", OctahedronGeometry(0.32, 0):Translate(0.0, 1.72, 0.0), { castShadows = false })
        end, 139)
    end

    root:SetDeepEnabled(false)
    return root
end

-- ============================================================================
-- D 区：星云写字楼北天际线、自习室、招聘亭、房产中介
-- ============================================================================

---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateNebulaTower(parent, pos)
    local root = parent:CreateChild("NebulaTower")
    root.position = pos
    buildAndAttach(root, "nebula_tower_v2", function(b)
        b:Add("marble", ChamferBoxGeometry(12.8, 0.45, 8.8, 0.04):Translate(0.0, 0.225, 0.0))
        -- 较明快的浅灰立面，确保夜间在月光与环境漫反射下仍轮廓清晰不死黑
        b:Add("concrete", ChamferBoxGeometry(11.6, 13.8, 7.6, 0.08):Translate(0.0, 7.1, 0.0))
        -- 4 层发光蓝白玻璃窗带 + 5 根深色金属幕墙竖梃（现代写字楼立体幕墙层次）
        for floorIdx = 1, 4 do
            local fy = 2.6 + (floorIdx - 1) * 2.75
            b:Add("emissive_window_cool", ChamferBoxGeometry(10.2, 1.45, 0.14, 0.02):Translate(0.0, fy, -3.82), { castShadows = false })
            b:Add("metal_brushed", ChamferBoxGeometry(11.8, 0.22, 7.8, 0.02):Translate(0.0, fy - 0.85, 0.0))
        end
        for _, mx in ipairs({ -4.2, -2.1, 0.0, 2.1, 4.2 }) do
            b:Add("metal_brushed", ChamferBoxGeometry(0.16, 10.6, 0.18, 0.02):Translate(mx, 6.72, -3.88))
        end
        -- 入口雨棚 + 巨型星云科技楼牌
        b:Add("metal_steel", ChamferBoxGeometry(5.2, 0.24, 2.2, 0.03):Translate(0.0, 3.6, -4.6))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("nebula_sign", 1.25), "-Z"):Translate(0.0, 13.2, -3.86), { castShadows = false })
    end, 149)
    return root
end

---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateStudyRoom(parent, pos)
    local root = parent:CreateChild("StudyRoom")
    root.position = pos
    buildAndAttach(root, "study_room_v2", function(b)
        b:Add("plaster", ChamferBoxGeometry(8.2, 3.8, 5.4, 0.05):Translate(0.0, 1.9, 0.0))
        b:Add("wood", ChamferBoxGeometry(8.6, 0.34, 5.8, 0.04):Translate(0.0, 3.96, 0.0))
        -- 暖光橱窗 + 深木色窗框/中梃 + 临街中文自习海报（消除纯白大块）
        b:Add("emissive_window_warm", ChamferBoxGeometry(6.4, 1.85, 0.12, 0.02):Translate(0.0, 1.75, -2.72), { castShadows = false })
        b:Add("wood", ChamferBoxGeometry(6.64, 0.12, 0.18, 0.02):Translate(0.0, 2.70, -2.74))
        b:Add("wood", ChamferBoxGeometry(6.64, 0.14, 0.22, 0.02):Translate(0.0, 0.80, -2.76))
        b:Add("wood", ChamferBoxGeometry(6.50, 0.08, 0.16, 0.01):Translate(0.0, 2.22, -2.75))
        for _, mx in ipairs({ -3.24, -1.08, 1.08, 3.24 }) do
            b:Add("wood", ChamferBoxGeometry(0.12, 1.98, 0.18, 0.02):Translate(mx, 1.75, -2.74))
        end
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("study_window_poster", 0.72), "-Z"):Translate(-1.60, 1.56, -2.81), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("study_sign", 0.78), "-Z"):Translate(0.0, 3.25, -2.74), { castShadows = false })
    end, 151)
    return root
end

---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateJobKiosk(parent, pos)
    local root = parent:CreateChild("JobKiosk")
    root.position = pos
    buildAndAttach(root, "job_kiosk_v2", function(b)
        b:Add("paint_prop", ChamferBoxGeometry(3.2, 2.5, 2.2, 0.04):Translate(0.0, 1.25, 0.0), { color = Color(0.24, 0.56, 0.82) })
        -- 招聘窗口 + 深色钢窗框/竖梃/服务窗台 + 屋顶中文招工招牌
        b:Add("emissive_window_warm", ChamferBoxGeometry(2.4, 1.1, 0.12, 0.02):Translate(0.0, 1.55, -1.12), { castShadows = false })
        b:Add("metal_brushed", ChamferBoxGeometry(2.56, 0.09, 0.16, 0.01):Translate(0.0, 2.12, -1.14))
        b:Add("metal_brushed", ChamferBoxGeometry(2.56, 0.10, 0.28, 0.01):Translate(0.0, 0.99, -1.20))
        b:Add("metal_brushed", ChamferBoxGeometry(2.44, 0.06, 0.15, 0.01):Translate(0.0, 1.74, -1.14))
        for _, mx in ipairs({ -1.22, -0.42, 0.42, 1.22 }) do
            b:Add("metal_brushed", ChamferBoxGeometry(0.09, 1.18, 0.16, 0.01):Translate(mx, 1.55, -1.14))
        end
        b:Add("metal_steel", ChamferBoxGeometry(3.5, 0.22, 2.6, 0.03):Translate(0.0, 2.60, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(2.35, 0.82, 0.16, 0.02):Translate(0.0, 3.06, -1.08))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("kiosk_recruit_sign", 0.72), "-Z"):Translate(0.0, 3.06, -1.18), { castShadows = false })
    end, 157)
    return root
end

---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateRealtyShop(parent, pos)
    local root = parent:CreateChild("RealtyShop")
    root.position = pos
    buildAndAttach(root, "realty_shop_v2", function(b)
        b:Add("concrete", ChamferBoxGeometry(6.6, 3.6, 4.8, 0.05):Translate(0.0, 1.8, 0.0))
        -- 临街暖光橱窗 + 深色金属窗框/竖梃/横梁 + 门店中文灯箱招牌
        b:Add("emissive_window_warm", ChamferBoxGeometry(5.2, 2.0, 0.12, 0.02):Translate(0.0, 1.45, -2.42), { castShadows = false })
        b:Add("metal_brushed", ChamferBoxGeometry(5.44, 0.12, 0.18, 0.02):Translate(0.0, 2.48, -2.44))
        b:Add("metal_brushed", ChamferBoxGeometry(5.44, 0.12, 0.20, 0.02):Translate(0.0, 0.44, -2.45))
        b:Add("metal_brushed", ChamferBoxGeometry(5.28, 0.08, 0.16, 0.01):Translate(0.0, 1.96, -2.44))
        for _, mx in ipairs({ -2.64, -0.88, 0.88, 2.64 }) do
            b:Add("metal_brushed", ChamferBoxGeometry(0.12, 2.08, 0.18, 0.02):Translate(mx, 1.46, -2.44))
        end
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("realty_sign", 0.80), "-Z"):Translate(0.0, 2.94, -2.46), { castShadows = false })
        b:Add("emissive_neon_gold", ChamferBoxGeometry(5.6, 0.10, 0.12, 0.01):Translate(0.0, 3.44, -2.44), { castShadows = false })
    end, 163)
    return root
end

-- ============================================================================
-- E 区：公交站台、时代 LED 大屏、年代演变换装道具（2015 / 2018）与手持货箱
-- ============================================================================

---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateBusStop(parent, pos, yaw)
    local root = parent:CreateChild("BusStop")
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "bus_stop_v2", function(b)
        b:Add("metal_brushed", CylinderGeometry(0.07, 0.07, 2.7, 8):Translate(-1.8, 1.35, 0.6))
        b:Add("metal_brushed", CylinderGeometry(0.07, 0.07, 2.7, 8):Translate(1.8, 1.35, 0.6))
        b:Add("metal_brushed", ChamferBoxGeometry(4.2, 0.16, 1.65, 0.03):Translate(0.0, 2.72, 0.1))
        -- 站牌灯箱背板 + 深色金属框 + 双面中文路线站牌贴图（消除刺眼纯白灯箱）
        b:Add("emissive_window_cool", ChamferBoxGeometry(3.4, 1.75, 0.08, 0.02):Translate(0.0, 1.52, 0.62), { castShadows = false })
        b:Add("metal_brushed", ChamferBoxGeometry(3.56, 0.10, 0.14, 0.01):Translate(0.0, 2.42, 0.62))
        b:Add("metal_brushed", ChamferBoxGeometry(3.56, 0.10, 0.14, 0.01):Translate(0.0, 0.62, 0.62))
        b:Add("metal_brushed", ChamferBoxGeometry(0.10, 1.88, 0.14, 0.01):Translate(-1.73, 1.52, 0.62))
        b:Add("metal_brushed", ChamferBoxGeometry(0.10, 1.88, 0.14, 0.01):Translate(1.73, 1.52, 0.62))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("bus_stop_sign", 1.38), "-Z"):Translate(0.0, 1.52, 0.56), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("bus_stop_sign", 1.38), "+Z"):Translate(0.0, 1.52, 0.68), { castShadows = false })
        b:Add("wood", ChamferBoxGeometry(2.4, 0.12, 0.45, 0.02):Translate(0.0, 0.48, 0.25))
    end, 167)
    return root
end

--- 十字路口时代 LED 大屏（朝西南 +45° 面向广场与夜市；返回可切 2015..2035 画面节点表）
---@param parent Node
---@param pos Vector3
---@return Node root, Node screen2015, Node screen2018, table<integer, Node> screensByEra
function PropFactory.CreateEraLedScreen(parent, pos)
    local root = parent:CreateChild("EraLedScreen")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    -- 原生 -Z 朝正南，绕 Y 轴 +45° 朝西南 (-0.707, 0, -0.707) 正对南门广场与夜市
    root.rotation = Quaternion(0.0, 45.0, 0.0)
    buildAndAttach(root, "era_led_screen_frame_v1", function(b)
        b:Add("granite", ChamferBoxGeometry(1.5, 0.5, 1.5, 0.04):Translate(0.0, 0.25, 0.0))
        b:Add("metal_brushed", CylinderGeometry(0.32, 0.38, 4.2, 12):Translate(0.0, 2.3, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(5.2, 2.85, 0.46, 0.05):Translate(0.0, 5.55, 0.0))
        b:Add("emissive_neon_orange", ChamferBoxGeometry(5.36, 0.10, 0.52, 0.01):Translate(0.0, 7.02, 0.0), { castShadows = false })
        b:Add("emissive_neon_orange", ChamferBoxGeometry(5.36, 0.10, 0.52, 0.01):Translate(0.0, 4.08, 0.0), { castShadows = false })
    end, 173)

    local screensByEra = {}
    for _, yr in ipairs({ 2015, 2018, 2020, 2023, 2030, 2035 }) do
        local sc = PropFactory.AttachSignBoard(root, "LedPanel_" .. tostring(yr), "era_screen_" .. tostring(yr), 2.48, Vector3(0.0, 5.55, -0.25), "-Z")
        sc:SetDeepEnabled(yr == 2015)
        screensByEra[yr] = sc
    end

    return root, screensByEra[2015], screensByEra[2018], screensByEra
end

--- 2020 社区团购暖心自提货架（Phase 3 韧性年代道具）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateCommunityPickupRack(parent, pos, yaw)
    local root = parent:CreateChild("CommunityPickupRack2020")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "community_pickup_rack_v1", function(b)
        b:Add("metal_steel", ChamferBoxGeometry(2.10, 0.06, 0.88, 0.01):Translate(0.0, 0.03, 0.0))
        for _, sx in ipairs({ -0.95, 0.95 }) do
            for _, sz in ipairs({ -0.36, 0.36 }) do
                b:Add("metal_brushed", CylinderGeometry(0.032, 0.036, 2.05, 8):Translate(sx, 1.02, sz))
            end
        end
        for _, ly in ipairs({ 0.48, 1.08, 1.68 }) do
            b:Add("wood", ChamferBoxGeometry(2.04, 0.05, 0.82, 0.01):Translate(0.0, ly, 0.0))
        end
        -- 生鲜纸箱与暖绿保供袋
        b:Add("cardboard", ChamferBoxGeometry(0.56, 0.38, 0.56, 0.02):Translate(-0.56, 0.69, 0.0))
        b:Add("vcol_gloss", ChamferBoxGeometry(0.52, 0.36, 0.52, 0.02):Translate(0.06, 0.68, 0.0), { color = Color(0.24, 0.72, 0.44) })
        b:Add("cardboard", ChamferBoxGeometry(0.54, 0.36, 0.52, 0.02):Translate(0.62, 1.28, 0.0))
        b:Add("vcol_gloss", ChamferBoxGeometry(0.58, 0.34, 0.50, 0.02):Translate(-0.42, 1.27, 0.0), { color = Color(0.96, 0.66, 0.24) })
        -- 顶部团购标识牌
        b:Add("tarp_blue", ChamferBoxGeometry(2.26, 0.14, 1.06, 0.02):Translate(0.0, 2.08, 0.0))
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("community_pickup_sign", 0.64), "+Z"):Translate(0.0, 2.38, 0.42), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("community_pickup_sign", 0.64), "-Z"):Translate(0.0, 2.38, -0.42), { castShadows = false })
    end, 181)
    return root
end

--- 2020 街角新能源汽车充电桩（Phase 3 韧性年代道具）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateEvChargerBollard(parent, pos, yaw)
    local root = parent:CreateChild("EvChargerBollard2020")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ev_charger_v1", function(b)
        b:Add("granite", ChamferBoxGeometry(0.56, 0.10, 0.50, 0.02):Translate(0.0, 0.05, 0.0))
        b:Add("plaster", ChamferBoxGeometry(0.36, 1.48, 0.24, 0.03):Translate(0.0, 0.84, 0.0))
        b:Add("emissive_green", ChamferBoxGeometry(0.24, 0.38, 0.03, 0.005):Translate(0.0, 1.22, -0.13), { castShadows = false })
        b:Add("emissive_green", ChamferBoxGeometry(0.38, 0.06, 0.26, 0.01):Translate(0.0, 1.56, 0.0), { castShadows = false })
        b:Add("rubber", CylinderGeometry(0.02, 0.02, 0.64, 8):Translate(0.22, 0.92, -0.02))
    end, 191)
    return root
end

--- 2020-2022 城市微露营天幕与蛋卷桌（Phase 3 韧性年代广场休闲区）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateCampingCanopy(parent, pos, yaw)
    local root = parent:CreateChild("CampingCanopy2020")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "camping_canopy_v1", function(b)
        for _, sx in ipairs({ -1.35, 1.35 }) do
            for _, sz in ipairs({ -1.10, 1.10 }) do
                b:Add("metal_steel", CylinderGeometry(0.028, 0.032, 2.15, 8):Translate(sx, 1.075, sz))
            end
        end
        b:Add("vcol_matte", ChamferBoxGeometry(3.15, 0.07, 2.65, 0.02):ApplyQuaternion(Quaternion(6.0, Vector3.FORWARD)):Translate(0.0, 2.22, 0.0), { color = Color(0.92, 0.86, 0.72) })
        -- 露营蛋卷桌 + 两把折椅 + 暖光露营灯
        b:Add("wood", ChamferBoxGeometry(1.12, 0.05, 0.68, 0.01):Translate(0.0, 0.56, 0.0))
        b:Add("metal_steel", ChamferBoxGeometry(0.98, 0.52, 0.54, 0.01):Translate(0.0, 0.28, 0.0))
        b:Add("emissive_warm", SphereGeometry(0.11, 8, 6):Translate(0.0, 0.72, 0.0), { castShadows = false })
        for _, cx in ipairs({ -0.82, 0.82 }) do
            b:Add("fabric_navy", ChamferBoxGeometry(0.46, 0.08, 0.46, 0.01):Translate(cx, 0.36, 0.0))
            b:Add("fabric_navy", ChamferBoxGeometry(0.10, 0.52, 0.46, 0.01):Translate(cx * 1.24, 0.62, 0.0))
        end
    end, 193)
    return root
end

--- 2023 AI 纪元全息智慧立柱（Phase 3 AI 重启纪元视觉标志）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateAiHoloPylon(parent, pos, yaw)
    local root = parent:CreateChild("AiHoloPylon2023")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ai_holo_pylon_v1", function(b)
        b:Add("granite", CylinderGeometry(0.68, 0.78, 0.22, 12):Translate(0.0, 0.11, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(0.76, 2.55, 0.44, 0.03):Translate(0.0, 1.48, 0.0))
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.82, 0.08, 0.50, 0.01):Translate(0.0, 2.78, 0.0), { castShadows = false })
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.82, 0.08, 0.50, 0.01):Translate(0.0, 0.34, 0.0), { castShadows = false })
        b:Add("emissive_neon_pink", OctahedronGeometry(0.28, 0):Translate(0.0, 3.22, 0.0), { castShadows = false })
        b:Add("emissive_neon_cyan", TorusGeometry(0.46, 0.04, 8, 20):Translate(0.0, 3.22, 0.0), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("ai_hub_sign", 0.72), "-Z"):Translate(0.0, 1.88, -0.24), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("ai_hub_sign", 0.72), "+Z"):Translate(0.0, 1.88, 0.24), { castShadows = false })
    end, 197)
    return root
end

--- 2023 夜市烟火重启霓虹门头（净宽 4.2m、净高 3.3m，畅通走人）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateNightMarketRevivalArch(parent, pos, yaw)
    local root = parent:CreateChild("NightMarketRevivalArch2023")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "night_market_revival_arch_v1", function(b)
        for _, sx in ipairs({ -2.15, 2.15 }) do
            b:Add("granite", ChamferBoxGeometry(0.46, 0.28, 0.46, 0.02):Translate(sx, 0.14, 0.0))
            b:Add("metal_brushed", CylinderGeometry(0.09, 0.10, 3.45, 10):Translate(sx, 1.86, 0.0))
            b:Add("emissive_neon_orange", SphereGeometry(0.16, 8, 6):Translate(sx, 3.32, 0.0), { castShadows = false })
        end
        b:Add("metal_brushed", ChamferBoxGeometry(4.75, 0.42, 0.34, 0.03):Translate(0.0, 3.55, 0.0))
        b:Add("emissive_neon_orange", ChamferBoxGeometry(4.80, 0.07, 0.38, 0.01):Translate(0.0, 3.78, 0.0), { castShadows = false })
        b:Add("emissive_neon_pink", ChamferBoxGeometry(4.80, 0.07, 0.38, 0.01):Translate(0.0, 3.32, 0.0), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("stall_lv2_neon", 0.58), "-Z"):Translate(0.0, 3.55, -0.19), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("stall_lv2_neon", 0.58), "+Z"):Translate(0.0, 3.55, 0.19), { castShadows = false })
    end, 199)
    return root
end

--- 2030 近未来无人机配送起降坪与悬停快递无人机
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateDroneDeliveryPad(parent, pos, yaw)
    local root = parent:CreateChild("DroneDeliveryPad2030")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "drone_delivery_pad_v1", function(b)
        b:Add("metal_brushed", CylinderGeometry(1.15, 1.28, 0.12, 8):Translate(0.0, 0.06, 0.0))
        b:Add("emissive_neon_cyan", TorusGeometry(0.92, 0.045, 8, 24):Translate(0.0, 0.14, 0.0), { castShadows = false })
        -- 悬停白色四旋翼配送无人机 + 快递箱
        b:Add("plaster", ChamferBoxGeometry(0.68, 0.14, 0.48, 0.02):Translate(0.0, 2.45, 0.0))
        b:Add("cardboard", ChamferBoxGeometry(0.40, 0.28, 0.36, 0.02):Translate(0.0, 2.18, 0.0))
        b:Add("emissive_neon_cyan", SphereGeometry(0.07, 8, 6):Translate(0.0, 2.45, -0.26), { castShadows = false })
        for _, ax in ipairs({ -0.46, 0.46 }) do
            for _, az in ipairs({ -0.36, 0.36 }) do
                b:Add("metal_steel", CylinderGeometry(0.025, 0.025, 0.12, 8):Translate(ax, 2.52, az))
                b:Add("emissive_neon_cyan", CylinderGeometry(0.24, 0.24, 0.02, 12):Translate(ax, 2.60, az), { castShadows = false })
            end
        end
    end, 211)
    return root
end

--- 2030 近未来智慧街区光弧门廊（净宽 6.8m，畅通大道）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateFutureEnergyArch(parent, pos, yaw)
    local root = parent:CreateChild("FutureEnergyArch2030")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "future_energy_arch_v1", function(b)
        for _, sx in ipairs({ -3.45, 3.45 }) do
            b:Add("metal_brushed", ChamferBoxGeometry(0.54, 4.10, 0.54, 0.04):Translate(sx, 2.05, 0.0))
            b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.12, 3.45, 0.12, 0.01):Translate(sx * 0.90, 2.05, 0.0), { castShadows = false })
        end
        b:Add("metal_brushed", ChamferBoxGeometry(7.50, 0.46, 0.58, 0.04):Translate(0.0, 4.28, 0.0))
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(6.85, 0.10, 0.62, 0.01):Translate(0.0, 4.02, 0.0), { castShadows = false })
    end, 223)
    return root
end

--- 2035 毕业二十周年纪念碑金色光环与广场庆典道旗
---@param parent Node
---@param monumentPos Vector3
---@return Node
function PropFactory.CreateAnniversaryCelebration(parent, monumentPos)
    local root = parent:CreateChild("AnniversaryCelebration2035")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = Vector3.ZERO
    buildAndAttach(root, "anniversary_celebration_2035_v1", function(b)
        local mx = monumentPos.x
        local mz = monumentPos.z
        b:Add("emissive_neon_gold", TorusGeometry(1.22, 0.08, 10, 28):Translate(mx, 4.55, mz), { castShadows = false })
        b:Add("emissive_neon_gold", OctahedronGeometry(0.32, 0):Translate(mx, 5.18, mz), { castShadows = false })
        -- A 区毕业石板广场两侧 4 根 20 周年庆典金红灯柱道旗
        for _, fx in ipairs({ -5.2, 5.2 }) do
            for _, fz in ipairs({ -16.5, -21.5 }) do
                b:Add("granite", CylinderGeometry(0.20, 0.24, 0.20, 10):Translate(fx, 0.10, fz))
                b:Add("metal_steel", CylinderGeometry(0.036, 0.04, 3.50, 8):Translate(fx, 1.85, fz))
                b:Add("vcol_gloss", ChamferBoxGeometry(0.08, 1.15, 0.52, 0.01):Translate(fx, 2.75, fz), { color = Color(0.86, 0.16, 0.20) })
                b:Add("emissive_neon_gold", SphereGeometry(0.12, 8, 6):Translate(fx, 3.68, fz), { castShadows = false })
            end
        end
    end, 227)
    return root
end

--- 2015 外卖满减红旗杆
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateWaimaiFlag(parent, pos, yaw)
    local root = parent:CreateChild("WaimaiFlag2015")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "waimai_flag_v1", function(b)
        b:Add("granite", CylinderGeometry(0.22, 0.26, 0.18, 10):Translate(0.0, 0.09, 0.0))
        b:Add("metal_steel", CylinderGeometry(0.035, 0.035, 3.1, 8):Translate(0.0, 1.65, 0.0))
        b:Add("vcol_matte", ChamferBoxGeometry(1.38, 0.86, 0.06, 0.01):Translate(0.72, 2.55, 0.0), { color = Color(0.88, 0.22, 0.18) })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("waimai_flag", 0.82), "-Z"):Translate(0.72, 2.55, -0.04), { castShadows = false })
        b:Add("decal", orientDecal(MaterialLibrary.MakeDecalPlane("waimai_flag", 0.82), "+Z"):Translate(0.72, 2.55, 0.04), { castShadows = false })
    end)
    return root
end

--- 2018 五彩共享「彩车」（单辆，通过颜色区分黄/橙/蓝/青）
---@param parent Node
---@param pos Vector3
---@param yaw number
---@param colorKey string
---@param color Color
---@return Node
function PropFactory.CreateSharedBike(parent, pos, yaw, colorKey, color)
    local root = parent:CreateChild("SharedBike_" .. colorKey)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw, 0.0)
    buildAndAttach(root, "shared_bike_" .. colorKey, function(b)
        local wheel = TorusGeometry(0.32, 0.045, 8, 16):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT))
        b:Add("rubber", wheel:Clone():Translate(-0.52, 0.36, 0.0))
        b:Add("rubber", wheel:Clone():Translate(0.52, 0.36, 0.0))
        b:Add("vcol_gloss", ChamferBoxGeometry(1.06, 0.09, 0.08, 0.01):ApplyQuaternion(Quaternion(16.0, Vector3.FORWARD)):Translate(0.0, 0.66, 0.0), { color = color })
        b:Add("vcol_gloss", CylinderGeometry(0.035, 0.035, 0.68, 8):Translate(-0.44, 0.72, 0.0), { color = color })
        b:Add("vcol_gloss", CylinderGeometry(0.035, 0.035, 0.56, 8):Translate(0.38, 0.62, 0.0), { color = color })
        -- 车把 + 车筐 + 车座
        b:Add("metal_steel", CylinderGeometry(0.025, 0.025, 0.54, 8):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(-0.46, 1.06, 0.0))
        b:Add("vcol_gloss", ChamferBoxGeometry(0.30, 0.22, 0.34, 0.02):Translate(-0.62, 0.94, 0.0), { color = color })
        b:Add("rubber", ChamferBoxGeometry(0.24, 0.07, 0.16, 0.02):Translate(0.38, 0.92, 0.0))
    end)
    return root
end

--- 2018 手机三脚架与 HDR 发光环形补光灯
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateRingLightTripod(parent, pos, yaw)
    local root = parent:CreateChild("RingLightTripod2018")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ring_light_tripod_v1", function(b)
        b:Add("metal_brushed", CylinderGeometry(0.03, 0.04, 1.65, 8):Translate(0.0, 0.92, 0.0))
        for deg = 0, 240, 120 do
            b:Push(Vector3(0.0, 0.42, 0.0), Quaternion(0.0, deg, 0.0))
            b:Add("metal_brushed", CylinderGeometry(0.02, 0.02, 0.72, 6):ApplyQuaternion(Quaternion(32.0, Vector3.RIGHT)):Translate(0.0, -0.14, 0.22))
            b:Pop()
        end
        b:Add("emissive_white", TorusGeometry(0.26, 0.04, 10, 20):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 1.96, 0.0), { castShadows = false })
        b:Add("metal_brushed", ChamferBoxGeometry(0.10, 0.18, 0.03, 0.005):Translate(0.0, 1.96, 0.02))
    end)
    return root
end

--- 主角双手端着的 3D 食材保温箱（MQ_03 采购后可见）
---@param parent Node
---@return Node
function PropFactory.CreateCarryBox(parent)
    local node = parent:CreateChild("PlayerCarryBox")
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildAndAttach(node, "player_carry_box_v1", function(b)
        b:Add("cardboard", ChamferBoxGeometry(0.46, 0.34, 0.36, 0.02))
        b:Add("vcol_gloss", ChamferBoxGeometry(0.48, 0.06, 0.38, 0.01):Translate(0.0, 0.16, 0.0), { color = Color(0.92, 0.42, 0.16) })
    end)
    return node
end

--- 支线 SQ_01 可清理的夜市小垃圾袋
---@param parent Node
---@param pos Vector3
---@param idx integer
---@return Node
function PropFactory.CreateTrashSpot(parent, pos, idx)
    local node = parent:CreateChild("TrashSpot_" .. tostring(idx))
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    buildAndAttach(node, "trash_spot_v1", function(b)
        b:Add("vcol_matte", SphereGeometry(0.22, 8, 6):Scale(1.1, 0.75, 1.0):Translate(0.0, 0.16, 0.0), { color = Color(0.22, 0.26, 0.34) })
        b:Add("vcol_matte", ChamferBoxGeometry(0.26, 0.16, 0.20, 0.01):Translate(0.22, 0.08, 0.10), { color = Color(0.92, 0.86, 0.72) })
    end)
    return node
end

--- 外围城市防穿帮剪影楼体
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@param warmWindows boolean
---@return Node
function PropFactory.CreateBackdropBuilding(parent, pos, size, cacheKey, warmWindows)
    local node = parent:CreateChild("Backdrop_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    local winMat = warmWindows and "emissive_window_warm" or "emissive_window_cool"
    buildAndAttach(node, "backdrop_" .. cacheKey, function(b)
        -- 蓝灰偏亮城市立面，夜间与暖/冷窗格形成柔和剪影对比，避免死黑墙面
        b:Add("vcol_matte", ChamferBoxGeometry(size.x, size.y, size.z, 0.06):Translate(0.0, size.y * 0.5, 0.0), { color = Color(0.46, 0.50, 0.58) })
        local rows = math.max(2, math.min(5, math.floor(size.y / 3.2)))
        for r = 1, rows do
            local wy = 2.0 + (r - 1) * 2.8
            if wy < size.y - 1.2 then
                b:Add(winMat, ChamferBoxGeometry(size.x * 0.74, 0.75, size.z + 0.08, 0.01):Translate(0.0, wy, 0.0), { castShadows = false })
            end
        end
    end)
    return node
end

--- 创建 NPC 辨识特征小挂件（挂在 NPC 节点下，15m 外一眼分辨！）
---@param parent Node
---@param accessory string
---@return Node|nil
function PropFactory.CreateNpcAccessory(parent, accessory)
    local acc = tostring(accessory or "")
    if acc == "" then
        return nil
    end
    local node = parent:CreateChild("NpcAcc_" .. acc)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)

    if acc == "tea_mug" or acc == "enamel_mug" then
        buildAndAttach(node, "acc_tea_mug", function(b)
            b:Add("vcol_gloss", CylinderGeometry(0.07, 0.07, 0.13, 10):Translate(0.32, 1.05, 0.24), { color = Color(0.95, 0.95, 0.92) })
        end)
    elseif acc == "cap_clipboard" or acc == "patrol_cap_clipboard" then
        buildAndAttach(node, "acc_cap_clipboard", function(b)
            b:Add("vcol_matte", CylinderGeometry(0.18, 0.19, 0.10, 12):Translate(0.0, 1.82, 0.02), { color = Color(0.16, 0.34, 0.58) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.24, 0.04, 0.18, 0.01):Translate(0.0, 1.78, 0.16), { color = Color(0.16, 0.34, 0.58) })
            b:Add("wood", ChamferBoxGeometry(0.24, 0.30, 0.03, 0.005):Translate(0.30, 1.12, 0.26))
        end)
    elseif acc == "headscarf_spatula" or acc == "apron_spatula" then
        buildAndAttach(node, "acc_headscarf_spatula", function(b)
            b:Add("vcol_matte", SphereGeometry(0.17, 10, 8):Scale(1.05, 0.72, 1.05):Translate(0.0, 1.84, -0.02), { color = Color(0.96, 0.96, 0.96) })
            b:Add("vcol_matte", ChamferBoxGeometry(0.38, 0.52, 0.06, 0.01):Translate(0.0, 0.92, 0.19), { color = Color(0.86, 0.26, 0.36) })
            b:Add("metal_steel", ChamferBoxGeometry(0.12, 0.02, 0.34, 0.005):Translate(0.32, 1.08, 0.28))
        end)
    elseif acc == "laptop_bag" then
        buildAndAttach(node, "acc_laptop_bag", function(b)
            b:Add("rubber", ChamferBoxGeometry(0.16, 0.34, 0.42, 0.02):Translate(-0.34, 0.88, -0.04))
        end)
    elseif acc == "ring_selfie" or acc == "selfie_ring_light" then
        buildAndAttach(node, "acc_ring_selfie", function(b)
            b:Add("metal_steel", CylinderGeometry(0.018, 0.018, 0.65, 8):Translate(0.34, 1.38, 0.38))
            b:Add("emissive_white", TorusGeometry(0.16, 0.025, 8, 16):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.34, 1.80, 0.42), { castShadows = false })
        end)
    elseif acc == "umbrella" or acc == "clear_umbrella" then
        buildAndAttach(node, "acc_umbrella_v2", function(b)
            -- 加粗深色握把与直伞杆（下探至手部 y=0.84m，上连伞盖顶帽，消除半空悬浮圆盘感）
            b:Add("rubber", CylinderGeometry(0.036, 0.036, 0.24, 10):Translate(0.26, 0.96, 0.16))
            b:Add("rubber", CylinderGeometry(0.024, 0.024, 1.34, 10):Translate(0.26, 1.70, 0.16))
            b:Add("metal_brushed", CylinderGeometry(0.045, 0.045, 0.08, 10):Translate(0.26, 2.09, 0.16))
            b:Add("metal_steel", CylinderGeometry(0.018, 0.028, 0.14, 8):Translate(0.26, 2.41, 0.16))
            -- 4 根深色内撑伞骨紧贴伞檐内侧，让透明雨伞轮廓一目了然
            for deg = 0, 135, 45 do
                b:Push(Vector3(0.26, 2.11, 0.16), Quaternion(0.0, deg, 0.0))
                b:Add("metal_brushed", ChamferBoxGeometry(1.24, 0.022, 0.022, 0.004))
                b:Pop()
            end
            b:Add("glass_window", ConeGeometry(0.68, 0.30, 14):Translate(0.26, 2.24, 0.16), { castShadows = false })
        end)
    elseif acc == "laptop" or acc == "glasses_laptop" then
        buildAndAttach(node, "acc_laptop", function(b)
            b:Add("metal_steel", ChamferBoxGeometry(0.34, 0.03, 0.24, 0.005):Translate(0.0, 1.06, 0.34))
            b:Add("emissive_screen_blue", ChamferBoxGeometry(0.32, 0.22, 0.02, 0.005):ApplyQuaternion(Quaternion(-18.0, Vector3.RIGHT)):Translate(0.0, 1.18, 0.46), { castShadows = false })
        end)
    elseif acc == "briefcase" or acc == "coffee_cup_briefcase" then
        buildAndAttach(node, "acc_briefcase", function(b)
            b:Add("leather", ChamferBoxGeometry(0.12, 0.32, 0.44, 0.02):Translate(0.36, 0.64, 0.06))
            b:Add("vcol_gloss", CylinderGeometry(0.05, 0.04, 0.12, 8):Translate(-0.28, 1.08, 0.24), { color = Color(0.92, 0.88, 0.80) })
        end)
    elseif acc == "folder" or acc == "folder_badge" then
        buildAndAttach(node, "acc_folder", function(b)
            b:Add("vcol_gloss", ChamferBoxGeometry(0.26, 0.34, 0.05, 0.008):Translate(0.28, 1.12, 0.22), { color = Color(0.20, 0.58, 0.94) })
        end)
    elseif acc == "silver_case" or acc == "trench_briefcase" then
        buildAndAttach(node, "acc_silver_case", function(b)
            b:Add("metal_steel", ChamferBoxGeometry(0.14, 0.34, 0.44, 0.02):Translate(-0.36, 0.66, 0.04))
        end)
    else
        buildAndAttach(node, "acc_apron_tag", function(b)
            b:Add("vcol_matte", ChamferBoxGeometry(0.38, 0.48, 0.06, 0.01):Translate(0.0, 0.95, 0.20), { color = Color(0.96, 0.78, 0.22) })
        end)
    end

    return node
end

-- ============================================================================
-- 6 大篇章独立 3D 环境英雄地标、天际线与氛围道具（全部打 NoStaticMerge，零阻塞碰撞）
-- ============================================================================

--- [2015] 夜市与南门广场高空暖黄串灯花环（y = 5.1m，零地面干扰）
---@param parent Node
---@return Node
function PropFactory.CreateNightMarketStringLights(parent)
    local root = parent:CreateChild("Ch2015_NightMarketStringLights")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildAndAttach(root, "ch2015_string_lights_v1", function(b)
        -- 夜市上空 4 道斜拉暖光串灯（x=-23..-12）
        for _, sz in ipairs({ -3.0, 2.0, 7.0, 12.0 }) do
            b:Add("metal_worn", ChamferBoxGeometry(11.4, 0.04, 0.04, 0.005):Translate(-17.5, 5.15, sz), { castShadows = false })
            for bx = -22.2, -12.8, 1.55 do
                local sag = 0.26 * (1.0 - math.abs(bx + 17.5) / 5.5)
                local matKey = (math.floor(math.abs(bx * 2.0 + sz)) % 3 == 0) and "emissive_neon_orange" or "emissive_warm"
                b:Add(matKey, SphereGeometry(0.14, 8, 6):Translate(bx, 5.02 - sag, sz), { castShadows = false })
            end
        end
        -- 南门广场两侧路灯间 2 道校园迎新灯串（x=-7.5..7.5, z=-16 / -21）
        for _, pz in ipairs({ -16.0, -21.0 }) do
            b:Add("metal_worn", ChamferBoxGeometry(15.2, 0.04, 0.04, 0.005):Translate(0.0, 5.18, pz), { castShadows = false })
            for bx = -6.6, 6.6, 1.65 do
                local sag = 0.30 * (1.0 - math.abs(bx) / 7.5)
                b:Add("emissive_warm", SphereGeometry(0.13, 8, 6):Translate(bx, 5.04 - sag, pz), { castShadows = false })
            end
        end
    end)
    return root
end

--- [2015] 大学城红砖暖灯校园宿舍/教学楼远景剪影
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@return Node
function PropFactory.CreateCampusDormBackdrop(parent, pos, size, cacheKey)
    local node = parent:CreateChild("Ch2015_Dorm_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    buildAndAttach(node, "ch2015_dorm_" .. cacheKey, function(b)
        b:Add("brick_warm", ChamferBoxGeometry(size.x, size.y, size.z, 0.06):Translate(0.0, size.y * 0.5, 0.0))
        b:Add("plaster", ChamferBoxGeometry(size.x + 0.24, 0.42, size.z + 0.24, 0.04):Translate(0.0, size.y + 0.20, 0.0))
        local rows = math.max(2, math.min(5, math.floor(size.y / 3.0)))
        for r = 1, rows do
            local wy = 2.0 + (r - 1) * 2.65
            if wy < size.y - 1.1 then
                b:Add("emissive_window_warm", ChamferBoxGeometry(size.x * 0.72, 0.72, size.z + 0.10, 0.01):Translate(0.0, wy, 0.0), { castShadows = false })
            end
        end
    end, 401)
    return node
end

--- [2018] 繁华霓虹网红商业步行街大门（直接替换红砖南门，立柱严守 x=±4.2m、顶梁净高 >= 4.7m 完美兼容碰撞）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateNeonCommercialGate(parent, pos)
    local root = parent:CreateChild("Ch2018_NeonCommercialGate")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "ch2018_neon_gate_v1", function(b)
        -- 左右深色镀铬霓虹双塔门柱
        for _, sx in ipairs({ -4.2, 4.2 }) do
            b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(1.70, 6.80, 1.75, 0.06):Translate(sx, 3.40, 0.0))
            b:Add("ch_2018_neon_pink", ChamferBoxGeometry(0.18, 6.10, 1.86, 0.02):Translate(sx * 0.81, 3.45, 0.0), { castShadows = false })
            b:Add("ch_2018_neon_cyan", ChamferBoxGeometry(0.18, 6.10, 1.86, 0.02):Translate(sx * 1.19, 3.45, 0.0), { castShadows = false })
            -- 侧挂发光霓虹圆环
            b:Add("ch_2018_neon_gold", TorusGeometry(0.68, 0.075, 10, 24):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(sx, 7.35, 0.0), { castShadows = false })
        end
        -- 跨街巨型双层流光商业霓虹横廊（底部 y >= 4.82m，绝不压头）
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(11.4, 1.55, 1.55, 0.06):Translate(0.0, 5.65, 0.0))
        b:Add("ch_2018_neon_pink", ChamferBoxGeometry(11.6, 0.22, 1.70, 0.02):Translate(0.0, 6.52, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_cyan", ChamferBoxGeometry(11.6, 0.20, 1.70, 0.02):Translate(0.0, 4.86, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_coral", ChamferBoxGeometry(8.6, 0.86, 1.66, 0.03):Translate(0.0, 5.68, 0.0), { castShadows = false })
        -- 顶部悬空网红霓虹装饰冠与流光环
        b:Add("ch_2018_neon_cyan", TorusGeometry(1.35, 0.09, 10, 28):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 7.65, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_pink", TorusGeometry(0.90, 0.07, 10, 24):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 7.65, 0.0), { castShadows = false })
    end, 409)
    PropFactory.AttachSignBoard(root, "NeonGateBannerF", "era_screen_2018", 1.32, Vector3(0.0, 5.68, 0.88), "+Z")
    PropFactory.AttachSignBoard(root, "NeonGateBannerB", "era_screen_2018", 1.32, Vector3(0.0, 5.68, -0.88), "-Z")
    return root
end

--- [2018] 巨型霓虹潮流广告灯柱（替代旧校园路灯）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@param accentKey? string
---@return Node
function PropFactory.CreateNeonAdPylon(parent, pos, yaw, accentKey)
    local ak = accentKey or "pink"
    local root = parent:CreateChild("Ch2018_NeonPylon_" .. ak)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    local primaryMat = (ak == "cyan") and "ch_2018_neon_cyan"
        or ((ak == "gold") and "ch_2018_neon_gold" or "ch_2018_neon_pink")
    local secondaryMat = (ak == "cyan") and "ch_2018_neon_pink" or "ch_2018_neon_cyan"
    buildAndAttach(root, "ch2018_neon_pylon_" .. ak .. "_v1", function(b)
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(0.86, 0.28, 0.86, 0.03):Translate(0.0, 0.14, 0.0))
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(0.56, 4.95, 0.56, 0.04):Translate(0.0, 2.72, 0.0))
        -- 竖向主发光潮流灯箱与双侧霓虹光刃
        b:Add(primaryMat, ChamferBoxGeometry(0.64, 3.55, 0.36, 0.02):Translate(0.0, 3.05, 0.0), { castShadows = false })
        b:Add(secondaryMat, ChamferBoxGeometry(0.14, 4.35, 0.68, 0.01):Translate(0.0, 2.85, 0.0), { castShadows = false })
        -- 悬臂霓虹招牌框
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(1.18, 0.88, 0.14, 0.02):Translate(0.76, 4.18, 0.0))
        b:Add(secondaryMat, ChamferBoxGeometry(1.06, 0.72, 0.18, 0.01):Translate(0.76, 4.18, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_gold", TorusGeometry(0.46, 0.055, 8, 20):Translate(0.0, 5.42, 0.0), { castShadows = false })
    end, 419)
    return root
end

--- [2018] 网红玻璃快闪旗舰店立面（无碰撞装饰壳，置于非通道广场外沿）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreatePopupFlagshipFacade(parent, pos, yaw)
    local root = parent:CreateChild("Ch2018_PopupFlagship")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2018_popup_flagship_v1", function(b)
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(5.8, 0.24, 3.2, 0.03):Translate(0.0, 0.12, 0.0))
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(5.4, 3.9, 2.8, 0.05):Translate(0.0, 2.18, 0.0))
        -- 落地玻璃橱窗 + 内部潮流暖白陈列墙
        b:Add("ch_2018_glass_popup", ChamferBoxGeometry(4.6, 2.85, 2.94, 0.02):Translate(0.0, 1.95, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_pink", ChamferBoxGeometry(5.75, 0.16, 3.15, 0.02):Translate(0.0, 4.18, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_cyan", ChamferBoxGeometry(5.65, 0.12, 3.05, 0.02):Translate(0.0, 3.65, 0.0), { castShadows = false })
        -- 屋顶悬浮巨大发光潮流灯牌
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(4.4, 1.15, 0.26, 0.03):Translate(0.0, 5.05, 1.25))
        b:Add("ch_2018_neon_gold", ChamferBoxGeometry(4.1, 0.88, 0.30, 0.02):Translate(0.0, 5.05, 1.25), { castShadows = false })
    end, 421)
    return root
end

--- [2018] 步行街高空霓虹光廊 + 地面流光霓虹导引灯带 + 商业楼顶霓虹冠（零地面阻挡）
---@param parent Node
---@return Node
function PropFactory.CreateNeonStreetArchAndStrips(parent)
    local root = parent:CreateChild("Ch2018_NeonBoulevardAccents")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildAndAttach(root, "ch2018_boulevard_accents_v1", function(b)
        -- 主步行街 3 道高空跨街霓虹光肋（y = 5.45m）
        for idx, az in ipairs({ -19.5, -12.0, 11.5 }) do
            local ribMat = (idx % 2 == 1) and "ch_2018_neon_cyan" or "ch_2018_neon_pink"
            local subMat = (idx % 2 == 1) and "ch_2018_neon_pink" or "ch_2018_neon_gold"
            b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(10.6, 0.26, 0.28, 0.03):Translate(0.0, 5.60, az), { castShadows = false })
            b:Add(ribMat, ChamferBoxGeometry(10.2, 0.14, 0.36, 0.01):Translate(0.0, 5.42, az), { castShadows = false })
            b:Add(subMat, TorusGeometry(0.76, 0.06, 8, 22):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 6.22, az), { castShadows = false })
        end
        -- 地面霓虹流光步行道边线（y = 0.034m，贴地纯视觉）
        for _, lx in ipairs({ -4.2, 4.2 }) do
            b:Add("ch_2018_neon_cyan", BoxGeometry(0.18, 0.014, 38.0):Translate(lx, 0.034, -5.0), { castShadows = false })
        end
        for _, lz in ipairs({ -4.2, 4.2 }) do
            b:Add("ch_2018_neon_pink", BoxGeometry(44.0, 0.014, 0.18):Translate(0.0, 0.034, lz), { castShadows = false })
        end
        -- 十字路口中央霓虹流光圆环（y = 0.036m，水平平铺）
        b:Add("ch_2018_neon_gold", TorusGeometry(3.85, 0.06, 6, 36):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 0.036, 0.0), { castShadows = false })
        -- 既有核心建筑（极光咖啡馆/自习室/房产中介）屋顶霓虹商业灯带冠
        b:Add("ch_2018_neon_pink", ChamferBoxGeometry(10.2, 0.20, 7.2, 0.02):Translate(22.0, 4.38, -4.0), { castShadows = false })
        b:Add("ch_2018_neon_cyan", ChamferBoxGeometry(9.2, 0.20, 6.2, 0.02):Translate(-17.0, 4.18, 23.0), { castShadows = false })
        b:Add("ch_2018_neon_gold", ChamferBoxGeometry(7.2, 0.20, 5.2, 0.02):Translate(19.0, 3.85, 23.5), { castShadows = false })
    end)
    return root
end

--- [2018] 繁华霓虹商业高楼天际线
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@param variant integer
---@return Node
function PropFactory.CreateNeonCommercialTower(parent, pos, size, cacheKey, variant)
    local node = parent:CreateChild("Ch2018_NeonTower_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    local neonA = (variant % 3 == 0) and "ch_2018_neon_pink" or ((variant % 3 == 1) and "ch_2018_neon_cyan" or "ch_2018_neon_gold")
    local neonB = (variant % 3 == 0) and "ch_2018_neon_cyan" or "ch_2018_neon_pink"
    buildAndAttach(node, "ch2018_neon_tower_" .. cacheKey, function(b)
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(size.x, size.y, size.z, 0.08):Translate(0.0, size.y * 0.5, 0.0))
        b:Add(neonA, ChamferBoxGeometry(size.x + 0.18, 0.24, size.z + 0.18, 0.02):Translate(0.0, size.y - 0.30, 0.0), { castShadows = false })
        b:Add(neonB, ChamferBoxGeometry(0.22, size.y * 0.82, size.z + 0.14, 0.02):Translate(size.x * 0.34, size.y * 0.50, 0.0), { castShadows = false })
        b:Add(neonA, ChamferBoxGeometry(size.x * 0.62, 1.65, size.z + 0.16, 0.03):Translate(-size.x * 0.10, size.y * 0.66, 0.0), { castShadows = false })
        local rows = math.max(2, math.min(5, math.floor(size.y / 3.4)))
        for r = 1, rows do
            local wy = 2.2 + (r - 1) * 3.0
            if wy < size.y - 1.6 then
                b:Add("emissive_window_cool", ChamferBoxGeometry(size.x * 0.72, 0.52, size.z + 0.08, 0.01):Translate(0.0, wy, 0.0), { castShadows = false })
            end
        end
    end)
    return node
end

--- [2020] 老小区管控卡口大门（替换红砖拱门，立柱对齐 x=±4.2m、顶梁高 >= 4.7m，零路径阻挡）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateCheckpointGate(parent, pos)
    local root = parent:CreateChild("Ch2020_CheckpointGate")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "ch2020_checkpoint_gate_v1", function(b)
        -- 斑驳灰白水泥老小区双门柱 + 顶部防雨金属架
        for _, sx in ipairs({ -4.2, 4.2 }) do
            b:Add("ch_2020_old_concrete", ChamferBoxGeometry(1.65, 5.20, 1.68, 0.04):Translate(sx, 2.60, 0.0))
            b:Add("ch_2020_old_plaster", ChamferBoxGeometry(1.82, 0.34, 1.84, 0.03):Translate(sx, 5.36, 0.0))
            -- 柱身醒目黄黑警示带
            b:Add("ch_2020_hazard_yellow", ChamferBoxGeometry(1.72, 0.42, 1.74, 0.01):Translate(sx, 1.35, 0.0))
            b:Add("ch_2020_hazard_black", ChamferBoxGeometry(1.74, 0.16, 1.76, 0.01):Translate(sx, 1.35, 0.0))
            -- 顶部暖橙警示灯
            b:Add("emissive_neon_orange", SphereGeometry(0.20, 10, 8):Translate(sx, 5.74, 0.0), { castShadows = false })
        end
        -- 跨街社区管控与暖心保供横梁（y = 4.95..5.65m）
        b:Add("ch_2020_old_concrete", ChamferBoxGeometry(10.4, 0.92, 1.10, 0.03):Translate(0.0, 5.20, 0.0))
        b:Add("ch_2020_hazard_yellow", ChamferBoxGeometry(10.5, 0.18, 1.18, 0.01):Translate(0.0, 4.76, 0.0))
        -- 横梁下垂挂防雨暖光照明条
        b:Add("emissive_warm", ChamferBoxGeometry(7.2, 0.08, 0.16, 0.01):Translate(0.0, 4.66, 0.0), { castShadows = false })
        -- 门柱外侧黄黑隔离水马/防撞栏（仅在 |x| >= 5.5m 绝不占中轴通道）
        for _, side in ipairs({ -1.0, 1.0 }) do
            b:Add("ch_2020_hazard_yellow", ChamferBoxGeometry(2.6, 0.82, 0.45, 0.03):Translate(side * 6.6, 0.41, 0.25))
            b:Add("ch_2020_hazard_black", ChamferBoxGeometry(0.45, 0.84, 0.48, 0.01):Translate(side * 6.0, 0.41, 0.25))
            b:Add("ch_2020_hazard_black", ChamferBoxGeometry(0.45, 0.84, 0.48, 0.01):Translate(side * 7.2, 0.41, 0.25))
            b:Add("ch_2020_tent_orange", ConeGeometry(0.22, 0.62, 10):Translate(side * 5.2, 0.31, 0.85))
        end
    end, 431)
    PropFactory.AttachSignBoard(root, "CheckpointSignF", "arch_2020", 0.98, Vector3(0.0, 5.20, 0.60), "+Z")
    PropFactory.AttachSignBoard(root, "CheckpointSignB", "arch_2020", 0.98, Vector3(0.0, 5.20, -0.60), "-Z")
    return root
end

--- [2020] 标志性蓝色顶棚应急社区保供帐篷（内挂孤独暖橙工作灯泡 + 折叠桌 + 矿泉水箱）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@param isOrangeRoof? boolean
---@return Node
function PropFactory.CreateEmergencySupplyTent(parent, pos, yaw, isOrangeRoof)
    local tag = isOrangeRoof and "orange" or "blue"
    local root = parent:CreateChild("Ch2020_SupplyTent_" .. tag)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    local roofMat = isOrangeRoof and "ch_2020_tent_orange" or "ch_2020_tent_blue"
    buildAndAttach(root, "ch2020_supply_tent_" .. tag .. "_v1", function(b)
        for _, sx in ipairs({ -1.75, 1.75 }) do
            for _, sz in ipairs({ -1.45, 1.45 }) do
                b:Add("metal_steel", CylinderGeometry(0.036, 0.04, 2.38, 8):Translate(sx, 1.19, sz))
            end
        end
        -- 醒目蓝顶 / 暖橙顶防雨尖棚 + 白色檐边
        b:Add(roofMat, ChamferBoxGeometry(3.85, 0.34, 3.25, 0.03):Translate(0.0, 2.42, 0.0))
        b:Add(roofMat, ConeGeometry(2.15, 0.95, 4):ApplyQuaternion(Quaternion(0.0, 45.0, 0.0)):Translate(0.0, 3.04, 0.0))
        b:Add("ch_2020_old_plaster", ChamferBoxGeometry(3.88, 0.14, 3.28, 0.01):Translate(0.0, 2.24, 0.0))
        -- 帐篷内悬垂的温暖工作灯（细雨夜最戳心的微光）
        b:Add("metal_worn", CylinderGeometry(0.015, 0.015, 0.45, 6):Translate(0.0, 2.22, 0.0))
        b:Add("emissive_warm", SphereGeometry(0.16, 10, 8):Translate(0.0, 1.98, 0.0), { castShadows = false })
        -- 折叠物资桌 + 应急物资纸箱
        b:Add("wood", ChamferBoxGeometry(2.45, 0.08, 0.92, 0.02):Translate(0.0, 0.80, -0.35))
        b:Add("metal_steel", ChamferBoxGeometry(2.25, 0.76, 0.78, 0.02):Translate(0.0, 0.38, -0.35))
        b:Add("cardboard", ChamferBoxGeometry(0.58, 0.44, 0.48, 0.02):Translate(-0.72, 1.06, -0.35))
        b:Add("ch_2020_crate_green", ChamferBoxGeometry(0.62, 0.34, 0.48, 0.02):Translate(0.10, 1.01, -0.35))
        b:Add("ch_2020_crate_red", ChamferBoxGeometry(0.58, 0.34, 0.48, 0.02):Translate(0.82, 1.01, -0.35))
    end, 439)
    PropFactory.AttachSignBoard(root, "TentSign", "community_pickup_sign", 0.56, Vector3(0.0, 2.40, 1.66), "+Z")
    return root
end

--- [2020] 整齐码放的红绿社区蔬菜周转箱栈板堆
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateVeggieCrateStack(parent, pos, yaw)
    local root = parent:CreateChild("Ch2020_VeggieCrateStack")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2020_veggie_crates_v1", function(b)
        -- 木质防潮地垫栈板
        b:Add("wood", ChamferBoxGeometry(1.75, 0.14, 1.35, 0.02):Translate(0.0, 0.07, 0.0))
        -- 下层 4 只红绿塑料蔬菜筐
        b:Add("ch_2020_crate_green", ChamferBoxGeometry(0.72, 0.38, 0.54, 0.02):Translate(-0.42, 0.34, -0.32))
        b:Add("ch_2020_crate_red", ChamferBoxGeometry(0.72, 0.38, 0.54, 0.02):Translate(0.42, 0.34, -0.32))
        b:Add("ch_2020_crate_red", ChamferBoxGeometry(0.72, 0.38, 0.54, 0.02):Translate(-0.42, 0.34, 0.32))
        b:Add("ch_2020_crate_green", ChamferBoxGeometry(0.72, 0.38, 0.54, 0.02):Translate(0.42, 0.34, 0.32))
        -- 上层 3 只堆叠周转箱与封箱胶带纸箱
        b:Add("ch_2020_crate_red", ChamferBoxGeometry(0.70, 0.36, 0.52, 0.02):Translate(-0.40, 0.72, -0.28))
        b:Add("ch_2020_crate_green", ChamferBoxGeometry(0.70, 0.36, 0.52, 0.02):Translate(0.42, 0.72, -0.26))
        b:Add("cardboard", ChamferBoxGeometry(0.66, 0.44, 0.52, 0.02):Translate(0.02, 0.76, 0.30))
        b:Add("ch_2020_crate_green", ChamferBoxGeometry(0.68, 0.34, 0.50, 0.02):Translate(-0.38, 1.08, -0.26))
    end, 443)
    return root
end

--- [2020] 黄黑社区隔离围栏 + 橙色锥筒 + 防疫通知展板
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateQuarantineBarrierSet(parent, pos, yaw)
    local root = parent:CreateChild("Ch2020_QuarantineBarrier")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2020_quarantine_barrier_v1", function(b)
        b:Add("metal_worn", ChamferBoxGeometry(0.08, 1.05, 0.48, 0.01):Translate(-1.10, 0.52, 0.0))
        b:Add("metal_worn", ChamferBoxGeometry(0.08, 1.05, 0.48, 0.01):Translate(1.10, 0.52, 0.0))
        b:Add("ch_2020_hazard_yellow", ChamferBoxGeometry(2.45, 0.32, 0.10, 0.02):Translate(0.0, 0.84, 0.0))
        b:Add("ch_2020_hazard_black", ChamferBoxGeometry(0.36, 0.34, 0.13, 0.01):Translate(-0.72, 0.84, 0.0))
        b:Add("ch_2020_hazard_black", ChamferBoxGeometry(0.36, 0.34, 0.13, 0.01):Translate(0.0, 0.84, 0.0))
        b:Add("ch_2020_hazard_black", ChamferBoxGeometry(0.36, 0.34, 0.13, 0.01):Translate(0.72, 0.84, 0.0))
        -- 左侧社区立式通知板 + 右侧橙色路锥
        b:Add("metal_steel", CylinderGeometry(0.035, 0.04, 1.85, 8):Translate(-1.45, 0.92, 0.0))
        b:Add("ch_2020_old_plaster", ChamferBoxGeometry(0.92, 0.72, 0.08, 0.02):Translate(-1.45, 1.62, 0.0))
        b:Add("ch_2020_crate_red", ChamferBoxGeometry(0.86, 0.16, 0.10, 0.01):Translate(-1.45, 1.90, 0.0))
        b:Add("ch_2020_tent_orange", ConeGeometry(0.20, 0.56, 10):Translate(1.42, 0.28, 0.18))
    end, 449)
    return root
end

--- [2020] 斑驳灰白老旧居民楼（零星几扇温暖微光窗户，绝大多数窗户熄灯，克制寂静氛围）
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@param litSeed integer
---@return Node
function PropFactory.CreateOldResidentialFacade(parent, pos, size, cacheKey, litSeed)
    local node = parent:CreateChild("Ch2020_OldApt_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    buildAndAttach(node, "ch2020_old_apt_" .. cacheKey, function(b)
        local wallMat = (litSeed % 2 == 0) and "ch_2020_old_plaster" or "ch_2020_old_concrete"
        b:Add(wallMat, ChamferBoxGeometry(size.x, size.y, size.z, 0.05):Translate(0.0, size.y * 0.5, 0.0))
        -- 斑驳深灰勒脚 + 屋顶女儿墙与水箱轮廓
        b:Add("concrete_dark", ChamferBoxGeometry(size.x + 0.14, 1.25, size.z + 0.14, 0.03):Translate(0.0, 0.62, 0.0))
        b:Add("concrete_dark", ChamferBoxGeometry(size.x + 0.16, 0.34, size.z + 0.16, 0.03):Translate(0.0, size.y + 0.17, 0.0))
        b:Add("ch_2020_old_concrete", ChamferBoxGeometry(size.x * 0.26, 1.35, size.z * 0.26, 0.03):Translate(-size.x * 0.22, size.y + 0.85, 0.0))
        -- 6 层格栅窗户：每栋仅零星 2-3 扇暖窗亮着，其余全部冷暗窗，强烈烘托 2020 细雨寂静感
        local rows = math.max(3, math.min(6, math.floor(size.y / 2.4)))
        local cols = 3
        for r = 1, rows do
            local wy = 2.0 + (r - 1) * 2.25
            if wy < size.y - 1.0 then
                for c = 1, cols do
                    local wx = ((c - 2) * size.x * 0.26)
                    local hVal = (r * 7 + c * 13 + litSeed * 5) % 11
                    local isWarm = (hVal == 2 or hVal == 8)
                    local wMat = isWarm and "ch_2020_lonely_window" or "ch_2020_dark_window"
                    b:Add(wMat, ChamferBoxGeometry(size.x * 0.18, 0.96, size.z + 0.10, 0.01):Translate(wx, wy, 0.0), { castShadows = false })
                end
            end
        end
    end, 457 + litSeed)
    return node
end

--- [2023] 科技园玻璃幕墙算力中庭大门（替换红砖拱门，立柱对齐 x=±4.2m、净高 >= 4.8m）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateTechAtriumGate(parent, pos)
    local root = parent:CreateChild("Ch2023_TechAtriumGate")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "ch2023_tech_gate_v1", function(b)
        for _, sx in ipairs({ -4.2, 4.2 }) do
            b:Add("ch_2023_titanium", ChamferBoxGeometry(1.68, 7.20, 1.72, 0.04):Translate(sx, 3.60, 0.0))
            b:Add("ch_2023_tech_glass", ChamferBoxGeometry(1.32, 6.60, 1.82, 0.02):Translate(sx, 3.60, 0.0))
            b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(0.12, 6.80, 1.88, 0.01):Translate(sx * 0.80, 3.60, 0.0), { castShadows = false })
            b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(0.12, 6.80, 1.88, 0.01):Translate(sx * 1.20, 3.60, 0.0), { castShadows = false })
        end
        -- 几何玻璃钢构悬挑门廊（底部 y >= 4.85m）
        b:Add("ch_2023_titanium", ChamferBoxGeometry(11.8, 1.35, 1.85, 0.04):Translate(0.0, 5.70, 0.0))
        b:Add("ch_2023_atrium_glass", ChamferBoxGeometry(12.2, 0.55, 2.40, 0.02):Translate(0.0, 6.65, 0.0), { castShadows = false })
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(11.9, 0.14, 1.92, 0.01):Translate(0.0, 4.96, 0.0), { castShadows = false })
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(11.9, 0.12, 1.92, 0.01):Translate(0.0, 6.38, 0.0), { castShadows = false })
    end, 461)
    PropFactory.AttachSignBoard(root, "TechGateSignF", "ai_hub_sign", 1.28, Vector3(0.0, 5.70, 0.98), "+Z")
    PropFactory.AttachSignBoard(root, "TechGateSignB", "ai_hub_sign", 1.28, Vector3(0.0, 5.70, -0.98), "-Z")
    return root
end

--- [2023] 冰青全息算力矩阵立柱（替代传统路灯，内部冰青核芯 + 玻璃外壳 + 悬浮算力环）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateComputeMatrixPillar(parent, pos, yaw)
    local root = parent:CreateChild("Ch2023_ComputeMatrixPillar")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2023_compute_matrix_v1", function(b)
        b:Add("ch_2023_titanium", ChamferBoxGeometry(1.05, 0.30, 1.05, 0.03):Translate(0.0, 0.15, 0.0))
        -- 钛灰服务器骨架 + 半透玻璃外壳
        b:Add("ch_2023_titanium", ChamferBoxGeometry(0.72, 4.45, 0.72, 0.03):Translate(0.0, 2.52, 0.0))
        b:Add("ch_2023_atrium_glass", ChamferBoxGeometry(0.86, 4.20, 0.86, 0.02):Translate(0.0, 2.55, 0.0), { castShadows = false })
        -- 5 层冰青算力发光切片 + 2 道悬浮全息数据环
        for i = 1, 5 do
            local cy = 0.95 + (i - 1) * 0.76
            b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(0.78, 0.14, 0.78, 0.01):Translate(0.0, cy, 0.0), { castShadows = false })
        end
        b:Add("ch_2023_ice_cyan", TorusGeometry(0.68, 0.045, 8, 24):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 4.88, 0.0), { castShadows = false })
        b:Add("emissive_window_cool", OctahedronGeometry(0.24, 0):Translate(0.0, 5.32, 0.0), { castShadows = false })
    end, 467)
    return root
end

--- [2023] 科技园高空玻璃钢构空中连廊（y >= 6.2m，跨越主轴绝不遮挡视角或碰撞）
---@param parent Node
---@param pos Vector3
---@param spanX number
---@param heightY number
---@return Node
function PropFactory.CreateTechSkybridge(parent, pos, spanX, heightY)
    local span = math.max(12.0, tonumber(spanX) or 22.0)
    local hY = tonumber(heightY) or 6.6
    local root = parent:CreateChild("Ch2023_TechSkybridge")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    local key = string.format("ch2023_skybridge_%d_%d", math.floor(span), math.floor(hY * 10))
    buildAndAttach(root, key, function(b)
        -- 钢构底梁与顶盖
        b:Add("ch_2023_titanium", ChamferBoxGeometry(span, 0.42, 3.10, 0.04):Translate(0.0, hY, 0.0))
        b:Add("ch_2023_titanium", ChamferBoxGeometry(span, 0.34, 3.25, 0.04):Translate(0.0, hY + 2.55, 0.0))
        -- 两侧通透蓝青玻璃连廊幕墙 + 冰青底边灯刃
        b:Add("ch_2023_atrium_glass", ChamferBoxGeometry(span - 0.6, 2.15, 0.14, 0.01):Translate(0.0, hY + 1.28, 1.48), { castShadows = false })
        b:Add("ch_2023_atrium_glass", ChamferBoxGeometry(span - 0.6, 2.15, 0.14, 0.01):Translate(0.0, hY + 1.28, -1.48), { castShadows = false })
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(span, 0.12, 0.14, 0.01):Translate(0.0, hY - 0.24, 1.50), { castShadows = false })
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(span, 0.12, 0.14, 0.01):Translate(0.0, hY - 0.24, -1.50), { castShadows = false })
        -- 两侧落地落地撑柱（严格落在 ±span*0.48 外侧非行走区）
        for _, sx in ipairs({ -span * 0.46, span * 0.46 }) do
            b:Add("ch_2023_titanium", ChamferBoxGeometry(0.95, hY, 1.15, 0.04):Translate(sx, hY * 0.5, 0.0))
            b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(0.12, hY - 0.8, 1.22, 0.01):Translate(sx, hY * 0.5, 0.0), { castShadows = false })
        end
    end, 479)
    return root
end

--- [2023] 极简工业风科技咖啡岛与多屏共享办公舱
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateMinimalCoffeeIsland(parent, pos, yaw)
    local root = parent:CreateChild("Ch2023_MinimalCoffeeIsland")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2023_coffee_island_v1", function(b)
        b:Add("ch_2023_tech_marble", ChamferBoxGeometry(3.8, 0.16, 2.2, 0.03):Translate(0.0, 0.08, 0.0))
        b:Add("ch_2023_titanium", ChamferBoxGeometry(2.8, 0.96, 1.05, 0.03):Translate(0.0, 0.64, 0.0))
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(2.86, 0.06, 1.10, 0.01):Translate(0.0, 1.12, 0.0), { castShadows = false })
        -- 工业意式咖啡机 + 三联冰青代码屏
        b:Add("metal_steel", ChamferBoxGeometry(0.68, 0.46, 0.44, 0.02):Translate(-0.85, 1.38, 0.0))
        for idx, mx in ipairs({ 0.05, 0.56, 1.04 }) do
            b:Add("ch_2023_titanium", ChamferBoxGeometry(0.46, 0.34, 0.05, 0.01):Translate(mx, 1.42, 0.06 - (idx == 2 and 0.04 or 0.0)))
            b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(0.42, 0.28, 0.02, 0.005):Translate(mx, 1.42, 0.09 - (idx == 2 and 0.04 or 0.0)), { castShadows = false })
        end
        -- 悬挑极简冷白照明框架
        for _, px in ipairs({ -1.65, 1.65 }) do
            b:Add("ch_2023_titanium", CylinderGeometry(0.055, 0.06, 2.85, 10):Translate(px, 1.52, -0.82))
        end
        b:Add("ch_2023_titanium", ChamferBoxGeometry(3.6, 0.18, 1.55, 0.03):Translate(0.0, 2.95, -0.22))
        b:Add("emissive_white", ChamferBoxGeometry(3.1, 0.06, 0.18, 0.01):Translate(0.0, 2.84, 0.12), { castShadows = false })
    end, 487)
    return root
end

--- [2023] 科技园高耸暗色玻璃幕墙写字楼群
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@return Node
function PropFactory.CreateGlassSkyscraperFacade(parent, pos, size, cacheKey)
    local node = parent:CreateChild("Ch2023_TechSkyscraper_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    buildAndAttach(node, "ch2023_tech_skyscraper_" .. cacheKey, function(b)
        b:Add("ch_2023_tech_glass", ChamferBoxGeometry(size.x, size.y, size.z, 0.06):Translate(0.0, size.y * 0.5, 0.0))
        -- 钛灰金属竖梃与顶部停机坪/算力冠
        b:Add("ch_2023_titanium", ChamferBoxGeometry(size.x + 0.28, 0.45, size.z + 0.28, 0.04):Translate(0.0, size.y + 0.22, 0.0))
        for _, mx in ipairs({ -size.x * 0.46, 0.0, size.x * 0.46 }) do
            b:Add("ch_2023_titanium", ChamferBoxGeometry(0.24, size.y, size.z + 0.18, 0.02):Translate(mx, size.y * 0.5, 0.0))
        end
        -- 冰青横贯灯带
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(size.x + 0.20, 0.16, size.z + 0.20, 0.01):Translate(0.0, size.y - 0.35, 0.0), { castShadows = false })
        local rows = math.max(3, math.min(6, math.floor(size.y / 3.2)))
        for r = 1, rows do
            local wy = 2.4 + (r - 1) * 2.95
            if wy < size.y - 1.5 then
                b:Add("emissive_window_cool", ChamferBoxGeometry(size.x * 0.84, 0.22, size.z + 0.10, 0.01):Translate(0.0, wy, 0.0), { castShadows = false })
            end
        end
    end)
    return node
end

--- [2030] 近未来浅色流线智慧生态拱门（替换红砖拱门，立柱对齐 x=±4.2m、顶弧净高 >= 4.9m）
---@param parent Node
---@param pos Vector3
---@return Node
function PropFactory.CreateEcoFutureArch(parent, pos)
    local root = parent:CreateChild("Ch2030_EcoFutureArch")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    buildAndAttach(root, "ch2030_eco_arch_v1", function(b)
        -- 珠光白流线双柱 + 底部立体绿植花槽
        for _, sx in ipairs({ -4.2, 4.2 }) do
            b:Add("ch_2030_future_white", CylinderGeometry(0.72, 0.92, 5.5, 16):Translate(sx, 2.75, 0.0))
            b:Add("ch_2030_eco_leaf", CylinderGeometry(0.84, 0.88, 0.72, 14):Translate(sx, 0.85, 0.0))
            b:Add("ch_2030_eco_leaf", IcosahedronGeometry(0.74, 1):Translate(sx * 1.08, 2.25, 0.0))
            b:Add("ch_2030_holo_gold", TorusGeometry(0.86, 0.06, 8, 24):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(sx, 4.35, 0.0), { castShadows = false })
        end
        -- 顶部宽弧流线白翼冠 + 青金光能流带
        b:Add("ch_2030_future_white", ChamferBoxGeometry(11.6, 1.05, 1.95, 0.35):Translate(0.0, 5.75, 0.0))
        b:Add("ch_2030_champagne", ChamferBoxGeometry(10.2, 0.22, 2.10, 0.06):Translate(0.0, 6.32, 0.0))
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(10.6, 0.14, 2.06, 0.02):Translate(0.0, 5.18, 0.0), { castShadows = false })
        -- 拱顶立体空中花园绿植带
        for _, gx in ipairs({ -3.2, -1.6, 0.0, 1.6, 3.2 }) do
            b:Add("ch_2030_eco_leaf", SphereGeometry(0.55, 10, 8):Scale(1.35, 0.65, 1.0):Translate(gx, 6.62, 0.0))
        end
    end, 491)
    PropFactory.AttachSignBoard(root, "EcoArchSignF", "arch_2030", 0.96, Vector3(0.0, 5.75, 1.02), "+Z")
    PropFactory.AttachSignBoard(root, "EcoArchSignB", "arch_2030", 0.96, Vector3(0.0, 5.75, -1.02), "-Z")
    return root
end

--- [2030] 垂直立体绿植生态柱（白色流线立柱 + 螺旋生态花坛 + 青金氛围环）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateEcoGreenPillar(parent, pos, yaw)
    local root = parent:CreateChild("Ch2030_EcoGreenPillar")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2030_eco_pillar_v1", function(b)
        b:Add("ch_2030_future_white", CylinderGeometry(0.62, 0.76, 0.36, 16):Translate(0.0, 0.18, 0.0))
        b:Add("ch_2030_future_white", CylinderGeometry(0.36, 0.44, 4.45, 14):Translate(0.0, 2.52, 0.0))
        -- 3 层水平环绕绿植生态托盘 + 郁郁葱葱垂吊叶冠
        for i = 1, 3 do
            local ly = 1.15 + (i - 1) * 1.18
            local rad = 0.66 - (i - 1) * 0.06
            b:Add("ch_2030_champagne", CylinderGeometry(rad, rad * 0.86, 0.22, 14):Translate(0.0, ly, 0.0))
            b:Add("ch_2030_eco_leaf", TorusGeometry(rad * 0.82, 0.22, 8, 16):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, ly + 0.18, 0.0))
        end
        -- 顶冠白伞与水平柔光环
        b:Add("ch_2030_future_white", CylinderGeometry(1.15, 0.38, 0.28, 16):Translate(0.0, 4.86, 0.0))
        b:Add("ch_2030_holo_gold", TorusGeometry(1.06, 0.055, 8, 24):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 4.72, 0.0), { castShadows = false })
        b:Add("ch_2023_ice_cyan", TorusGeometry(0.54, 0.04, 8, 20):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 4.45, 0.0), { castShadows = false })
    end, 499)
    return root
end

--- [2030] 低空无人机智慧物流航道 + 悬停配送无人机群（y = 6.8m 高空，零地面碰撞）
---@param parent Node
---@param heightY? number
---@return Node
function PropFactory.CreateSkyDroneLane(parent, heightY)
    local hY = tonumber(heightY) or 6.9
    local root = parent:CreateChild("Ch2030_SkyDroneLane")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildAndAttach(root, "ch2030_sky_drone_lane_v1", function(b)
        -- 纵横双条半透发光低空航道光轨
        for _, rx in ipairs({ -1.35, 1.35 }) do
            b:Add("ch_2030_drone_lane", BoxGeometry(0.16, 0.08, 46.0):Translate(rx, hY, -2.0), { castShadows = false })
        end
        for _, rz in ipairs({ -1.35, 1.35 }) do
            b:Add("ch_2030_drone_lane", BoxGeometry(44.0, 0.08, 0.16):Translate(0.0, hY + 0.55, rz), { castShadows = false })
        end
        -- 6 架沿航道悬停的洁白四旋翼物流无人机（附发光货舱 + 柔和引导光环）
        local drones = {
            Vector3(-0.6, hY + 0.18, -19.5),
            Vector3(0.8, hY + 0.26, -12.5),
            Vector3(-0.7, hY + 0.22, -2.5),
            Vector3(0.6, hY + 0.20, 8.5),
            Vector3(-12.5, hY + 0.72, 0.5),
            Vector3(12.8, hY + 0.76, -0.5),
        }
        for _, dp in ipairs(drones) do
            b:Add("ch_2030_future_white", ChamferBoxGeometry(0.92, 0.24, 0.92, 0.08):Translate(dp.x, dp.y, dp.z), { castShadows = false })
            b:Add("ch_2030_holo_gold", ChamferBoxGeometry(0.52, 0.32, 0.52, 0.04):Translate(dp.x, dp.y - 0.28, dp.z), { castShadows = false })
            for _, rx in ipairs({ -0.58, 0.58 }) do
                for _, rz in ipairs({ -0.58, 0.58 }) do
                    b:Add("ch_2023_ice_cyan", TorusGeometry(0.24, 0.03, 6, 14):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(dp.x + rx, dp.y + 0.12, dp.z + rz), { castShadows = false })
                end
            end
        end
    end)
    return root
end

--- [2030] 全息智慧路标导视塔
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateHoloWayfinderTower(parent, pos, yaw)
    local root = parent:CreateChild("Ch2030_HoloWayfinder")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2030_holo_wayfinder_v1", function(b)
        b:Add("ch_2030_future_white", CylinderGeometry(0.45, 0.58, 0.24, 16):Translate(0.0, 0.12, 0.0))
        b:Add("ch_2030_future_white", ChamferBoxGeometry(0.28, 2.85, 0.62, 0.08):Translate(0.0, 1.62, 0.0))
        b:Add("ch_2030_drone_lane", ChamferBoxGeometry(0.08, 1.55, 1.15, 0.02):Translate(0.0, 2.35, 0.0), { castShadows = false })
        b:Add("ch_2030_holo_gold", TorusGeometry(0.52, 0.04, 8, 20):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 3.35, 0.0), { castShadows = false })
        b:Add("ch_2023_ice_cyan", OctahedronGeometry(0.20, 0):Translate(0.0, 3.72, 0.0), { castShadows = false })
    end, 503)
    return root
end

--- [2030] 玻璃护栏「2015 青春纪念角」——在未来洁白连廊里温柔珍藏那辆生锈的 2015 老铁板烤冷面推车
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateMemoryCartEnclosure(parent, pos, yaw)
    local root = parent:CreateChild("Ch2030_MemoryCartCorner")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or -25.0, 0.0)
    buildAndAttach(root, "ch2030_memory_cart_corner_v1", function(b)
        -- 洁白圆形博物馆展台 + 水平暖金纪念地环
        b:Add("ch_2030_future_white", CylinderGeometry(2.35, 2.55, 0.24, 24):Translate(0.0, 0.12, 0.0))
        b:Add("ch_2030_holo_gold", TorusGeometry(2.38, 0.045, 8, 32):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 0.26, 0.0), { castShadows = false })
        -- 4 面透明博物馆玻璃护栏 + 金属立柱
        for deg = 0, 270, 90 do
            b:Push(Vector3.ZERO, Quaternion(0.0, deg, 0.0))
            b:Add("metal_steel", CylinderGeometry(0.035, 0.04, 1.05, 8):Translate(-1.42, 0.74, 1.42))
            b:Add("ch_2030_glass_rail", ChamferBoxGeometry(2.70, 0.86, 0.06, 0.01):Translate(0.0, 0.72, 1.42), { castShadows = false })
            b:Add("ch_2030_champagne", ChamferBoxGeometry(2.78, 0.06, 0.09, 0.01):Translate(0.0, 1.18, 1.42))
            b:Pop()
        end
        -- 展台正中：饱经岁月风霜的 2015 老铁板推车（斑驳锈铁 + 木台面 + 温情暖黄旧灯泡）
        b:Add("metal_worn", ChamferBoxGeometry(1.48, 0.68, 0.86, 0.03):Translate(0.0, 0.82, 0.0))
        b:Add("wood", ChamferBoxGeometry(1.58, 0.08, 0.94, 0.02):Translate(0.0, 1.20, 0.0))
        b:Add("metal_brushed", ChamferBoxGeometry(0.78, 0.06, 0.56, 0.01):Translate(0.10, 1.26, 0.0))
        local wheel = CylinderGeometry(0.24, 0.24, 0.10, 14):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT))
        b:Add("rubber", wheel:Clone():Translate(0.38, 0.48, 0.46))
        b:Add("rubber", wheel:Clone():Translate(0.38, 0.48, -0.46))
        b:Add("rubber", wheel:Clone():Translate(-0.46, 0.48, 0.46))
        b:Add("rubber", wheel:Clone():Translate(-0.46, 0.48, -0.46))
        -- 老铁灯杆 + 记忆暖光球
        b:Add("metal_worn", CylinderGeometry(0.028, 0.03, 1.35, 8):Translate(-0.56, 1.88, -0.34))
        b:Add("emissive_warm", SphereGeometry(0.15, 10, 8):Translate(-0.20, 2.48, 0.0), { castShadows = false })
    end, 509)
    PropFactory.AttachSignBoard(root, "MemoryPlaque", "monument_plaque", 0.52, Vector3(0.0, 0.82, 1.50), "+Z")
    return root
end

--- [2030] 浅色流线近未来生态高楼天际线
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@return Node
function PropFactory.CreateEcoFutureTower(parent, pos, size, cacheKey)
    local node = parent:CreateChild("Ch2030_EcoTower_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    buildAndAttach(node, "ch2030_eco_tower_" .. cacheKey, function(b)
        b:Add("ch_2030_future_white", ChamferBoxGeometry(size.x, size.y, size.z, 0.45):Translate(0.0, size.y * 0.5, 0.0))
        b:Add("ch_2030_champagne", ChamferBoxGeometry(size.x + 0.26, 0.36, size.z + 0.26, 0.12):Translate(0.0, size.y - 0.18, 0.0))
        b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(size.x + 0.14, 0.14, size.z + 0.14, 0.02):Translate(0.0, size.y - 0.72, 0.0), { castShadows = false })
        -- 2 层空中生态绿植露台
        for _, ratio in ipairs({ 0.38, 0.70 }) do
            local ty = size.y * ratio
            b:Add("ch_2030_eco_leaf", ChamferBoxGeometry(size.x + 0.34, 0.65, size.z + 0.34, 0.14):Translate(0.0, ty, 0.0))
        end
    end)
    return node
end

--- [2035] 晨曦纪念公园秋日金色银杏树 / 淡粉花树
---@param parent Node
---@param pos Vector3
---@param scale? number
---@param isBlossom? boolean
---@return Node
function PropFactory.CreateGoldenGinkgoTree(parent, pos, scale, isBlossom)
    local kind = isBlossom and "blossom" or "ginkgo"
    local node = parent:CreateChild("Ch2035_ParkTree_" .. kind)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    local s = scale or 1.0
    node.scale = Vector3(s, s, s)
    local matMain = isBlossom and "ch_2035_blossom_pink" or "ch_2035_ginkgo_gold"
    local matSub = isBlossom and "ch_2035_ginkgo_gold" or "ch_2035_ginkgo_amber"
    buildAndAttach(node, "ch2035_park_tree_" .. kind .. "_v1", function(b)
        b:Add("ch_2035_time_marble", CylinderGeometry(0.68, 0.74, 0.24, 12):Translate(0.0, 0.12, 0.0))
        b:Add("wood", CylinderGeometry(0.15, 0.24, 2.55, 8):Translate(0.0, 1.38, 0.0))
        b:Add(matMain, IcosahedronGeometry(1.42, 1):Translate(0.0, 3.05, 0.0))
        b:Add(matSub, IcosahedronGeometry(1.06, 1):Translate(0.55, 3.72, -0.25))
        b:Add(matMain, IcosahedronGeometry(0.95, 1):Translate(-0.58, 3.45, 0.32))
    end, 521)
    return node
end

--- [2035] 纪念公园暖木长椅 + 晨曦低矮草坪暖光柱灯
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateParkWoodBench(parent, pos, yaw)
    local root = parent:CreateChild("Ch2035_ParkBench")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 0.0, 0.0)
    buildAndAttach(root, "ch2035_park_bench_v1", function(b)
        -- 铸铁椅腿与扶手
        for _, lx in ipairs({ -0.82, 0.82 }) do
            b:Add("metal_brushed", ChamferBoxGeometry(0.10, 0.48, 0.56, 0.01):Translate(lx, 0.24, 0.0))
            b:Add("metal_brushed", ChamferBoxGeometry(0.10, 0.56, 0.10, 0.01):Translate(lx, 0.74, -0.24))
        end
        -- 暖木座板与靠背条
        b:Add("ch_2035_bench_wood", ChamferBoxGeometry(1.92, 0.08, 0.52, 0.02):Translate(0.0, 0.48, 0.04))
        b:Add("ch_2035_bench_wood", ChamferBoxGeometry(1.92, 0.34, 0.08, 0.02):ApplyQuaternion(Quaternion(-10.0, Vector3.RIGHT)):Translate(0.0, 0.84, -0.24))
        -- 旁侧晨曦暖光花园矮柱灯
        b:Add("ch_2035_time_marble", CylinderGeometry(0.14, 0.16, 0.88, 10):Translate(1.36, 0.44, 0.0))
        b:Add("ch_2035_sunrise_gold", SphereGeometry(0.15, 10, 8):Translate(1.36, 0.98, 0.0), { castShadows = false })
    end, 523)
    return root
end

--- [2035] 晨曦南门二十周年庆典花环装饰 + 白色大理石时光同心圆地雕
---@param parent Node
---@param archPos Vector3
---@param monumentPos Vector3
---@return Node
function PropFactory.CreateSunriseParkArchDecor(parent, archPos, monumentPos)
    local root = parent:CreateChild("Ch2035_SunriseParkDecor")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildAndAttach(root, "ch2035_sunrise_decor_v1", function(b)
        -- 回归的红砖南门上方点缀金色二十周年庆典晨曦光环与两侧花坛
        b:Add("ch_2035_sunrise_gold", TorusGeometry(1.12, 0.09, 10, 28):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(archPos.x, 7.15, archPos.z), { castShadows = false })
        for _, fx in ipairs({ -6.4, 6.4 }) do
            b:Add("ch_2035_time_marble", ChamferBoxGeometry(2.4, 0.42, 1.5, 0.04):Translate(archPos.x + fx, 0.21, archPos.z + 0.35))
            b:Add("ch_2035_ginkgo_gold", SphereGeometry(0.58, 10, 8):Scale(1.6, 0.65, 1.0):Translate(archPos.x + fx, 0.62, archPos.z + 0.35))
            b:Add("ch_2035_blossom_pink", SphereGeometry(0.38, 10, 8):Translate(archPos.x + fx * 0.96, 0.86, archPos.z + 0.55))
        end
        -- 纪念碑四周白色大理石水平同心时光广场地环（y = 0.036m，贴地纯视觉）
        b:Add("ch_2035_time_marble", CylinderGeometry(5.6, 5.8, 0.025, 32):Translate(monumentPos.x, 0.032, monumentPos.z), { castShadows = false })
        b:Add("ch_2035_sunrise_gold", TorusGeometry(4.2, 0.07, 6, 36):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(monumentPos.x, 0.044, monumentPos.z), { castShadows = false })
        b:Add("ch_2035_sunrise_gold", TorusGeometry(5.5, 0.07, 6, 40):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(monumentPos.x, 0.044, monumentPos.z), { castShadows = false })
        -- 南门中轴晨曦时光大道金色镶边
        for _, bx in ipairs({ -3.8, 3.8 }) do
            b:Add("ch_2035_sunrise_gold", BoxGeometry(0.14, 0.012, 18.0):Translate(bx, 0.036, -18.5), { castShadows = false })
        end
    end, 541)
    return root
end

--- [2035] 晨曦阳光暖金纪念公园远景天际线
---@param parent Node
---@param pos Vector3
---@param size Vector3
---@param cacheKey string
---@return Node
function PropFactory.CreateSunriseParkTower(parent, pos, size, cacheKey)
    local node = parent:CreateChild("Ch2035_SunriseTower_" .. cacheKey)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = pos
    buildAndAttach(node, "ch2035_sunrise_tower_" .. cacheKey, function(b)
        b:Add("ch_2035_time_marble", ChamferBoxGeometry(size.x, size.y, size.z, 0.08):Translate(0.0, size.y * 0.5, 0.0))
        b:Add("ch_2035_bench_wood", ChamferBoxGeometry(size.x + 0.24, 0.42, size.z + 0.24, 0.04):Translate(0.0, size.y + 0.20, 0.0))
        b:Add("ch_2035_sunrise_gold", ChamferBoxGeometry(size.x + 0.14, 0.14, size.z + 0.14, 0.01):Translate(0.0, size.y - 0.32, 0.0), { castShadows = false })
        local rows = math.max(2, math.min(5, math.floor(size.y / 3.2)))
        for r = 1, rows do
            local wy = 2.2 + (r - 1) * 2.85
            if wy < size.y - 1.2 then
                b:Add("emissive_window_warm", ChamferBoxGeometry(size.x * 0.72, 0.68, size.z + 0.08, 0.01):Translate(0.0, wy, 0.0), { castShadows = false })
            end
        end
    end)
    return node
end

--- [2018] 篇章专属互动台：网红直播爆单台（零碰撞，直通直播爆单与 MCN 对赌条款博弈）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateEraStation2018LiveDesk(parent, pos, yaw)
    local root = parent:CreateChild("EraStation_2018_LiveDesk")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or 25.0, 0.0)
    buildAndAttach(root, "era_station_2018_live_desk_v1", function(b)
        b:Add("ch_2018_dark_chrome", ChamferBoxGeometry(1.65, 0.92, 0.78, 0.04):Translate(0.0, 0.46, 0.0))
        b:Add("ch_2018_neon_pink", ChamferBoxGeometry(1.70, 0.08, 0.84, 0.02):Translate(0.0, 0.94, 0.0), { castShadows = false })
        b:Add("ch_2018_neon_cyan", ChamferBoxGeometry(1.50, 0.06, 0.06, 0.01):Translate(0.0, 0.22, 0.40), { castShadows = false })
        -- 桌面双直播补光环 + 手机夹 + 话筒
        b:Add("metal_steel", CylinderGeometry(0.025, 0.03, 0.95, 8):Translate(-0.46, 1.42, -0.14))
        b:Add("emissive_white", TorusGeometry(0.24, 0.035, 8, 20):Translate(-0.46, 1.98, -0.14), { castShadows = false })
        b:Add("metal_steel", CylinderGeometry(0.025, 0.03, 0.85, 8):Translate(0.46, 1.38, -0.14))
        b:Add("ch_2018_neon_pink", TorusGeometry(0.20, 0.03, 8, 18):Translate(0.46, 1.88, -0.14), { castShadows = false })
        b:Add("ch_2018_neon_gold", OctahedronGeometry(0.16, 0):Translate(0.0, 1.48, 0.0), { castShadows = false })
    end, 551)
    return root
end

--- [2020] 篇章专属互动台：蓝棚社区保供蔬菜打包台（零碰撞，一键保供打包并召唤陆志远）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateEraStation2020SupplyBench(parent, pos, yaw)
    local root = parent:CreateChild("EraStation_2020_SupplyBench")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or -35.0, 0.0)
    buildAndAttach(root, "era_station_2020_supply_bench_v1", function(b)
        b:Add("wood", ChamferBoxGeometry(1.88, 0.10, 0.88, 0.02):Translate(0.0, 0.82, 0.0))
        for _, lx in ipairs({ -0.82, 0.82 }) do
            for _, lz in ipairs({ -0.34, 0.34 }) do
                b:Add("metal_steel", CylinderGeometry(0.03, 0.03, 0.80, 8):Translate(lx, 0.40, lz))
            end
        end
        b:Add("ch_2020_crate_green", ChamferBoxGeometry(0.56, 0.32, 0.46, 0.02):Translate(-0.54, 1.03, 0.0))
        b:Add("ch_2020_crate_red", ChamferBoxGeometry(0.56, 0.32, 0.46, 0.02):Translate(0.08, 1.03, 0.0))
        b:Add("cardboard", ChamferBoxGeometry(0.48, 0.38, 0.44, 0.02):Translate(0.66, 1.06, 0.0))
        -- 悬垂暖橘保供小灯架
        b:Add("metal_worn", CylinderGeometry(0.025, 0.028, 1.55, 8):Translate(-0.82, 1.58, -0.36))
        b:Add("emissive_warm", SphereGeometry(0.15, 10, 8):Translate(-0.42, 2.26, -0.10), { castShadows = false })
    end, 557)
    return root
end

--- [2023] 篇章专属互动台：灵犀 AI 智能体算力排单终端（零碰撞，算力批处理与 2023 体力压力联动）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateEraStation2023AiTerminal(parent, pos, yaw)
    local root = parent:CreateChild("EraStation_2023_AiTerminal")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or -30.0, 0.0)
    buildAndAttach(root, "era_station_2023_ai_terminal_v1", function(b)
        b:Add("ch_2023_titanium", CylinderGeometry(0.42, 0.56, 0.16, 14):Translate(0.0, 0.08, 0.0))
        b:Add("ch_2023_titanium", ChamferBoxGeometry(0.46, 1.08, 0.42, 0.03):Translate(0.0, 0.68, 0.0))
        b:Add("ch_2023_titanium", ChamferBoxGeometry(1.52, 0.10, 0.72, 0.03):Translate(0.0, 1.24, 0.05))
        -- 三联悬浮冰青算力全息屏
        for idx, sx in ipairs({ -0.48, 0.0, 0.48 }) do
            local ang = (idx == 1) and 16.0 or ((idx == 3) and -16.0 or 0.0)
            b:Add("ch_2023_ice_cyan", ChamferBoxGeometry(0.42, 0.34, 0.04, 0.01):ApplyQuaternion(Quaternion(0.0, ang, 0.0)):Translate(sx, 1.54, -0.08), { castShadows = false })
        end
        b:Add("ch_2023_ice_cyan", TorusGeometry(0.38, 0.035, 8, 20):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 1.98, 0.0), { castShadows = false })
    end, 563)
    return root
end

--- [2030] 篇章专属互动台：玻璃纪念角时光明信片台（零碰撞，驻足重温 2015 青春铁皮车）
---@param parent Node
---@param pos Vector3
---@param yaw? number
---@return Node
function PropFactory.CreateEraStation2030MemoryKiosk(parent, pos, yaw)
    local root = parent:CreateChild("EraStation_2030_MemoryKiosk")
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yaw or -26.0, 0.0)
    buildAndAttach(root, "era_station_2030_memory_kiosk_v1", function(b)
        b:Add("ch_2030_future_white", CylinderGeometry(0.40, 0.50, 0.16, 16):Translate(0.0, 0.08, 0.0))
        b:Add("ch_2030_future_white", CylinderGeometry(0.18, 0.24, 1.12, 14):Translate(0.0, 0.70, 0.0))
        b:Add("ch_2030_champagne", ChamferBoxGeometry(0.88, 0.08, 0.56, 0.02):ApplyQuaternion(Quaternion(-24.0, Vector3.RIGHT)):Translate(0.0, 1.30, 0.04))
        b:Add("ch_2030_holo_gold", ChamferBoxGeometry(0.74, 0.04, 0.44, 0.01):ApplyQuaternion(Quaternion(-24.0, Vector3.RIGHT)):Translate(0.0, 1.35, 0.06), { castShadows = false })
        b:Add("ch_2023_ice_cyan", TorusGeometry(0.32, 0.03, 8, 20):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 1.72, 0.0), { castShadows = false })
        b:Add("ch_2030_holo_gold", OctahedronGeometry(0.14, 0):Translate(0.0, 1.88, 0.0), { castShadows = false })
    end, 569)
    return root
end

function PropFactory.ClearCache()
    propCache_ = {}
    chapterMatCache_ = {}
end

return PropFactory
