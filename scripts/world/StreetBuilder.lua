-- ============================================================================
-- scripts/world/StreetBuilder.lua
-- 构建 60m x 60m 五大分区 3D「毕业街区」：
--   - StaticWorld 静态地面/外立面/剪影 + StaticModelMerger(cellSize=16) 合批
--   - Colliders 分层碰撞体（大墙 CollisionLayerStatic 防穿墙；摊车/设施 CollisionLayerPlatform 避相机抖动）
--   - PlayerUpgrades 持久化玩家升级资产（打 NoStaticMerge）
--   - EraProps 年代演变换装分组（Era_2015_Graduation / Era_2018_ShortVideo），SetDeepEnabled 一帧换装
--   - 关键建筑打 InteractId 节点变量支持 Octree:RaycastSingle 拾取
-- ============================================================================

local PropBuilder = require("urhox-libs/Geometry/PropBuilder")
local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

---@class StreetBuilderInstance
---@field scene_ Scene
---@field staticRoot_ Node
---@field colliderRoot_ Node
---@field upgradesRoot_ Node
---@field eraRoot_ Node
---@field chapterStagesRoot_ Node
---@field chapterStages_ table<integer, Node>
---@field southGateArchNode_ Node|nil
---@field currentChapterBucket_ integer
---@field barriersRoot_ Node
---@field districtLightsRoot_ Node
---@field archBanner2015_ Node|nil
---@field archBanner2018_ Node|nil
---@field archBanners_ table<integer, Node>
---@field ledScreen2015_ Node|nil
---@field ledScreen2018_ Node|nil
---@field ledScreens_ table<integer, Node>
---@field laozhouCartNode_ Node|nil
---@field laozhouCartCollider_ Node|nil
---@field stallLv1Node_ Node|nil
---@field stallLv2Node_ Node|nil
---@field stallLv3Node_ Node|nil
---@field stallLv4Node_ Node|nil
---@field stallCartCollider_ Node|nil
---@field stallLv2ExtCollider_ Node|nil
---@field stallLv3Collider_ Node|nil
---@field stallLv4Collider_ Node|nil
---@field stallCartBox_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
---@field stallLv2Box_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
---@field stallLv3Box_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
---@field stallLv4Box_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
---@field rainAwningNode_ Node|nil
---@field redFlagNode_ Node|nil
---@field cashTiers_ Node[]
---@field officeSlotNodes_ Node[]
---@field officeSlotColliders_ Node[]
---@field officeSlotBoxes_ { center: Vector3, half: Vector3, eject: Vector3 }[]
---@field officeSealNode_ Node|nil
---@field monumentGlowNode_ Node|nil
---@field regretPlaqueNodes_ table<string, Node>
---@field trashNodes_ Node[]
---@field eraGroups_ table<string, Node>
---@field eraVisualGroups_ table<string, Node>
---@field barriers_ table<string, Node>
---@field barrierColliders_ table<string, Node>
---@field districtLights_ table<string, Node>
---@field unlockedDistricts_ { west: boolean, east: boolean, north: boolean }
---@field coreDistrictFocus_ boolean
---@field fastTravelHubNode_ Node|nil
---@field anchors_ table<string, Vector3>
---@field currentEra_ integer
---@field currentArchetype_ string
---@field stallLevel_ integer
local StreetBuilderInstance = {}
StreetBuilderInstance.__index = StreetBuilderInstance

---@class StreetBuilder
local StreetBuilder = {}

---@type table<string, PropBuilderProp>
local outerPropCache_ = {}

--- 按 PropBuilder 所需材质名自动从 MaterialLibrary 绑定（保持合批与低 Draw Call）
---@param prop PropBuilderProp
---@return table<string, Material>
local function resolvePropMaterials(prop)
    local mats = {}
    for _, entry in ipairs(prop.models) do
        for _, name in ipairs(entry.materials) do
            if mats[name] == nil then
                mats[name] = MaterialLibrary.Get(name)
            end
        end
    end
    return mats
end

--- 构建并缓存外扩区/时代道具几何，复用 PropBuilder 合批能力
---@param node Node
---@param cacheKey string
---@param buildFn fun(b: PropBuilder)
---@param grimeSeed? integer
local function buildOuterProp(node, cacheKey, buildFn, grimeSeed)
    local prop = outerPropCache_[cacheKey]
    if prop == nil then
        local b = PropBuilder.new()
        buildFn(b)
        if grimeSeed ~= nil then
            prop = b:Build({ grime = { seed = grimeSeed, strength = 0.45 } })
        else
            prop = b:Build()
        end
        outerPropCache_[cacheKey] = prop
    end
    PropBuilder.Attach(node, prop, resolvePropMaterials(prop))
end

--- 标记节点可被 Octree:RaycastSingle 沿父链拾取
---@param node Node|nil
---@param interactId string
---@param interactKind? string
local function tagInteractable(node, interactId, interactKind)
    if node == nil then
        return
    end
    node:SetVar(StringHash(GameConfig.INTERACT_VAR), Variant(interactId))
    if interactKind ~= nil then
        node:SetVar(StringHash(GameConfig.INTERACT_KIND_VAR), Variant(interactKind))
    end
end

--- 读取布局坐标（优先用 data.world_layout.POINTS，兜底用 GameConfig.DEFAULT_POINTS）
---@param layoutData table|nil
---@param key string
---@return Vector3
local function getPoint(layoutData, key)
    if layoutData and type(layoutData.POINTS) == "table" and layoutData.POINTS[key] ~= nil then
        return GameConfig.ToVector3(layoutData.POINTS[key])
    end
    return GameConfig.ToVector3(GameConfig.DEFAULT_POINTS[key])
end

--- 创建一块平铺 PBR 地面板（采用 BoxGeometry + ScaleUVToMeters 确保所有面纹理比例真实）
---@param parent Node
---@param name string
---@param cx number
---@param cz number
---@param w number
---@param d number
---@param yTop number
---@param matName string
---@param uvMeters? number
local function addGroundSlab(parent, name, cx, cz, w, d, yTop, matName, uvMeters)
    local h = 0.24
    local node = parent:CreateChild(name)
    node.position = Vector3(cx, yTop - h * 0.5, cz)
    local geo = BoxGeometry(w, h, d):ScaleUVToMeters(uvMeters or 2.0)
    local sm = node:CreateComponent("StaticModel") --[[@as StaticModel]]
    sm.model = geo:ToModel()
    sm.material = MaterialLibrary.Get(matName)
    sm.castShadows = false
end

--- 创建一块可切换篇章的地面材质覆盖层（打 NoStaticMerge，置于基础地面之上 2.6cm 零 Z-Fighting、零碰撞）
---@param parent Node
---@param name string
---@param cx number
---@param cz number
---@param w number
---@param d number
---@param yTop number
---@param matName string
---@param uvMeters? number
local function addChapterGroundSlab(parent, name, cx, cz, w, d, yTop, matName, uvMeters)
    local h = 0.016
    local node = parent:CreateChild(name)
    node:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    node.position = Vector3(cx, yTop - h * 0.5, cz)
    local geo = BoxGeometry(w, h, d):ScaleUVToMeters(uvMeters or 2.4)
    local sm = node:CreateComponent("StaticModel") --[[@as StaticModel]]
    sm.model = geo:ToModel()
    sm.material = PropFactory.ResolveChapterMaterial(matName) or MaterialLibrary.Get(matName)
    sm.castShadows = false
end

--- 添加静态物理碰撞盒（layer 区分：大外墙用 CollisionLayerStatic，矮墙/摊车/设施用 CollisionLayerPlatform）
---@param colliderRoot Node
---@param name string
---@param center Vector3
---@param size Vector3
---@param isStaticWall boolean
---@return Node
local function addBoxCollider(colliderRoot, name, center, size, isStaticWall)
    local node = colliderRoot:CreateChild("Col_" .. name)
    node.position = center
    local body = node:CreateComponent("RigidBody") --[[@as RigidBody]]
    if isStaticWall then
        body:SetCollisionLayerAndMask(CollisionLayerStatic, CollisionMaskStatic)
    else
        body:SetCollisionLayerAndMask(CollisionLayerPlatform, CollisionMaskPlatform)
    end
    body.mass = 0.0
    body.friction = 0.85
    local shape = node:CreateComponent("CollisionShape") --[[@as CollisionShape]]
    shape:SetBox(size)
    return node
end

--- 动态开启新碰撞盒前，若主角恰好站在盒体内部，则平滑移至安全紧邻站位防卡进刚体
---@param scene Scene
---@param box { center: Vector3, half: Vector3, eject: Vector3 }|nil
local function ejectPlayerIfInsideBox(scene, box)
    if scene == nil or box == nil then
        return
    end
    local pNode = scene:GetChild("Player")
    if pNode == nil then
        return
    end
    local p = pNode.position
    local pad = 0.38
    if math.abs(p.x - box.center.x) < (box.half.x + pad) and math.abs(p.z - box.center.z) < (box.half.z + pad) then
        local safePos = Vector3(box.eject.x, math.max(0.12, p.y), box.eject.z)
        pNode.position = safePos
        local body = pNode:GetComponent("RigidBody") --[[@as RigidBody|nil]]
        if body ~= nil then
            pcall(function()
                body:SetLinearVelocity(Vector3.ZERO)
                body:SetAngularVelocity(Vector3.ZERO)
                body:ResetForces()
                body:SetPosition(safePos)
                body:ReAddBodyToWorld()
            end)
        end
        local kcc = pNode:GetComponent("KinematicCharacterController") --[[@as KinematicCharacterController|nil]]
        if kcc ~= nil then
            pcall(function()
                kcc:SetWalkDirection(Vector3.ZERO)
                kcc:SetLinearVelocity(Vector3.ZERO)
                kcc:Warp(safePos)
            end)
        end
    end
end

--- 搭建完整 60m x 60m 3D 毕业街区
---@param scene Scene
---@param layoutData? table
---@return StreetBuilderInstance
function StreetBuilder.Build(scene, layoutData)
    MaterialLibrary.Init()

    local self = setmetatable({}, StreetBuilderInstance)
    self.scene_ = scene
    self.staticRoot_ = scene:CreateChild("StaticWorld")
    self.colliderRoot_ = scene:CreateChild("Colliders")
    self.upgradesRoot_ = scene:CreateChild("PlayerUpgrades")
    self.upgradesRoot_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.eraRoot_ = scene:CreateChild("EraProps")
    self.eraRoot_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.chapterStagesRoot_ = scene:CreateChild("ChapterStages")
    self.chapterStagesRoot_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.chapterStages_ = {}
    self.southGateArchNode_ = nil
    self.currentChapterBucket_ = 2015
    self.barriersRoot_ = scene:CreateChild("OuterDistrictBarriers")
    self.barriersRoot_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.districtLightsRoot_ = scene:CreateChild("OuterDistrictLights")
    self.districtLightsRoot_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)

    self.cashTiers_ = {}
    self.officeSlotNodes_ = {}
    self.officeSlotColliders_ = {}
    self.officeSlotBoxes_ = {}
    self.regretPlaqueNodes_ = {}
    self.trashNodes_ = {}
    self.eraGroups_ = {}
    self.eraVisualGroups_ = {}
    self.barriers_ = {}
    self.barrierColliders_ = {}
    self.districtLights_ = {}
    self.unlockedDistricts_ = { west = false, east = false, north = false }
    self.coreDistrictFocus_ = true
    self.fastTravelHubNode_ = nil
    self.anchors_ = {}
    self.currentEra_ = 2015
    self.currentArchetype_ = "era_mobile_boom"
    self.stallLevel_ = 0

    -- 记录全部地标锚点（先并入 layoutData.POINTS 全部键，再补全默认兜底）
    if layoutData and type(layoutData.POINTS) == "table" then
        for key, pt in pairs(layoutData.POINTS) do
            self.anchors_[key] = GameConfig.ToVector3(pt)
        end
    end
    for key, _ in pairs(GameConfig.DEFAULT_POINTS) do
        if self.anchors_[key] == nil then
            self.anchors_[key] = getPoint(layoutData, key)
        end
    end

    -- ========================================================================
    -- 1. 地面分区 PBR 材质区隔 + 主地板碰撞（覆盖有界 ±48m 外扩三区与外围剪影）
    -- ========================================================================
    -- 底层柏油基础大面（覆盖 ±58m 含外扩三区与外围城市剪影底面）
    addGroundSlab(self.staticRoot_, "Ground_BaseAsphalt", 0.0, 0.0, 116.0, 116.0, 0.0, "asphalt", 4.0)

    -- 物理主地面（108m x 108m 托底 ±54m）+ 核心分段边界墙（留出西/东/北三处街口给可开关施工围挡）
    addBoxCollider(self.colliderRoot_, "MainFloor", Vector3(0.0, -0.5, 0.0), Vector3(108.0, 1.0, 108.0), true)
    -- 南边界固定封闭（无南侧外扩区）
    addBoxCollider(self.colliderRoot_, "Bound_South", Vector3(0.0, 4.5, -29.8), Vector3(62.0, 9.0, 1.2), false)
    -- 西边界：在 z ∈ [-14, 14] 留出西口给 Col_Barrier_West
    addBoxCollider(self.colliderRoot_, "Bound_West_South", Vector3(-29.8, 4.5, -22.2), Vector3(1.2, 9.0, 16.4), false)
    addBoxCollider(self.colliderRoot_, "Bound_West_North", Vector3(-29.8, 4.5, 22.2), Vector3(1.2, 9.0, 16.4), false)
    -- 东边界：在 z ∈ [-14, 14] 留出东口给 Col_Barrier_East
    addBoxCollider(self.colliderRoot_, "Bound_East_South", Vector3(29.8, 4.5, -22.2), Vector3(1.2, 9.0, 16.4), false)
    addBoxCollider(self.colliderRoot_, "Bound_East_North", Vector3(29.8, 4.5, 22.2), Vector3(1.2, 9.0, 16.4), false)
    -- 北边界：在 x ∈ [-18, 18] 留出北口给 Col_Barrier_North
    addBoxCollider(self.colliderRoot_, "Bound_North_West", Vector3(-24.2, 4.5, 29.8), Vector3(12.4, 9.0, 1.2), false)
    addBoxCollider(self.colliderRoot_, "Bound_North_East", Vector3(24.2, 4.5, 29.8), Vector3(12.4, 9.0, 1.2), false)

    -- 外扩三区固定外围边界墙（内侧面位于 ±48.2m，相对 ±47.5m 留出 0.35m 胶囊净空，严格有界封口）
    addBoxCollider(self.colliderRoot_, "Bound_OuterW_Far", Vector3(-48.8, 4.5, 0.0), Vector3(1.2, 9.0, 30.0), false)
    addBoxCollider(self.colliderRoot_, "Bound_OuterW_South", Vector3(-39.3, 4.5, -14.6), Vector3(19.8, 9.0, 1.2), false)
    addBoxCollider(self.colliderRoot_, "Bound_OuterW_North", Vector3(-39.3, 4.5, 14.6), Vector3(19.8, 9.0, 1.2), false)

    addBoxCollider(self.colliderRoot_, "Bound_OuterE_Far", Vector3(48.8, 4.5, 0.0), Vector3(1.2, 9.0, 30.0), false)
    addBoxCollider(self.colliderRoot_, "Bound_OuterE_South", Vector3(39.3, 4.5, -14.6), Vector3(19.8, 9.0, 1.2), false)
    addBoxCollider(self.colliderRoot_, "Bound_OuterE_North", Vector3(39.3, 4.5, 14.6), Vector3(19.8, 9.0, 1.2), false)

    addBoxCollider(self.colliderRoot_, "Bound_OuterN_Far", Vector3(0.0, 4.5, 48.8), Vector3(38.0, 9.0, 1.2), false)
    addBoxCollider(self.colliderRoot_, "Bound_OuterN_West", Vector3(-18.6, 4.5, 39.3), Vector3(1.2, 9.0, 19.8), false)
    addBoxCollider(self.colliderRoot_, "Bound_OuterN_East", Vector3(18.6, 4.5, 39.3), Vector3(1.2, 9.0, 19.8), false)

    -- A 区·大学南门毕业广场：石板主轴 + 东西草坪
    addGroundSlab(self.staticRoot_, "ZoneA_StonePlaza", 0.0, -19.5, 24.0, 19.0, 0.015, "stone_paving", 2.2)
    addGroundSlab(self.staticRoot_, "ZoneA_GrassWest", -20.5, -19.5, 17.0, 19.0, 0.012, "grass", 3.0)
    addGroundSlab(self.staticRoot_, "ZoneA_GrassEast", 20.5, -19.5, 17.0, 19.0, 0.012, "grass", 3.0)

    -- B 区·烟火夜市暖砖步道
    addGroundSlab(self.staticRoot_, "ZoneB_NightMarket", -19.5, 3.0, 19.0, 26.0, 0.016, "terracotta", 1.8)

    -- C 区·极光咖啡馆 & 孵化楼人行区
    addGroundSlab(self.staticRoot_, "ZoneC_StartupPlaza", 19.5, 3.0, 19.0, 26.0, 0.016, "sidewalk", 2.0)

    -- D 区·北侧写字楼与自习室广场
    addGroundSlab(self.staticRoot_, "ZoneD_NorthWalk", 0.0, 22.8, 56.0, 12.8, 0.016, "stone_paving_2", 2.2)

    -- E 区·中心十字路口斑马线（暖白标线）
    local stripeGeo = BoxGeometry(0.55, 0.02, 2.8):ToModel()
    local stripeMat = MaterialLibrary.CreateSolidPBR(Color(0.92, 0.90, 0.84, 1.0), 0.72, 0.0)
    for _, sideZ in ipairs({ -4.8, 4.8 }) do
        for sx = -2.6, 2.6, 1.3 do
            local st = self.staticRoot_:CreateChild("ZebraNS")
            st.position = Vector3(sx, 0.018, sideZ)
            local sm = st:CreateComponent("StaticModel") --[[@as StaticModel]]
            sm.model = stripeGeo
            sm.material = stripeMat
            sm.castShadows = false
        end
    end
    local stripeGeoEW = BoxGeometry(2.8, 0.02, 0.55):ToModel()
    for _, sideX in ipairs({ -4.8, 4.8 }) do
        for sz = -2.6, 2.6, 1.3 do
            local st = self.staticRoot_:CreateChild("ZebraEW")
            st.position = Vector3(sideX, 0.018, sz)
            local sm = st:CreateComponent("StaticModel") --[[@as StaticModel]]
            sm.model = stripeGeoEW
            sm.material = stripeMat
            sm.castShadows = false
        end
    end

    -- 夜市黄线合规标线框（呼应老陈提醒）
    local yellowMat = MaterialLibrary.CreateSolidPBR(Color(0.95, 0.78, 0.18, 1.0), 0.65, 0.0)
    local lineN = self.staticRoot_:CreateChild("NightMarketYellowLine")
    lineN.position = Vector3(-16.2, 0.02, 5.5)
    local lineSm = lineN:CreateComponent("StaticModel") --[[@as StaticModel]]
    lineSm.model = BoxGeometry(0.14, 0.015, 20.0):ToModel()
    lineSm.material = yellowMat
    lineSm.castShadows = false

    -- ========================================================================
    -- 2. 五大分区地标建筑与道具
    -- ========================================================================

    -- A 区：大学南门红砖拱门（移出 StaticWorld 归入 ChapterStagesRoot，支持 2018/2020/2023/2030 整门替换、2015/2035 回归！）
    local archPos = self.anchors_.south_gate_arch
    local archNode, b2015, b2018, bannersByEra = PropFactory.CreateSouthGateArch(self.chapterStagesRoot_, archPos)
    self.southGateArchNode_ = archNode
    self.archBanner2015_ = b2015
    self.archBanner2018_ = b2018
    self.archBanners_ = bannersByEra or { [2015] = b2015, [2018] = b2018 }
    tagInteractable(archNode, "landmark:south_gate", "landmark")
    addBoxCollider(self.colliderRoot_, "ArchLeft", Vector3(archPos.x - 4.2, 3.0, archPos.z), Vector3(1.8, 6.0, 1.9), true)
    addBoxCollider(self.colliderRoot_, "ArchRight", Vector3(archPos.x + 4.2, 3.0, archPos.z), Vector3(1.8, 6.0, 1.9), true)
    -- 拱门顶梁与双面横幅静态碰撞盒（净高 4.50m 畅通走人，同时确保回走至拱门下时相机平滑前推防红横幅切头）
    addBoxCollider(self.colliderRoot_, "ArchBeam", Vector3(archPos.x, 5.38, archPos.z), Vector3(11.1, 1.76, 1.85), true)

    local jobBoard = PropFactory.CreateJobBoard(self.staticRoot_, self.anchors_.job_board)
    tagInteractable(jobBoard, "landmark:job_board", "landmark")
    addBoxCollider(self.colliderRoot_, "JobBoard", self.anchors_.job_board + Vector3(0.0, 1.2, 0.0), Vector3(3.6, 2.4, 0.8), false)

    local monumentPos = self.anchors_.monument
    local monumentNode, glowCore, regretPlaques = PropFactory.CreateMonument(self.upgradesRoot_, monumentPos)
    self.monumentGlowNode_ = glowCore
    self.regretPlaqueNodes_ = regretPlaques or {}
    tagInteractable(monumentNode, "LM_A5_monument", "monument")
    addBoxCollider(self.colliderRoot_, "Monument", monumentPos + Vector3(0.0, 1.5, 0.0), Vector3(2.4, 3.0, 2.4), false)

    -- B 区：老陈岗亭、补给点、梅姐炒粉摊、网红墙、老周茶座
    local laochenPos = self.anchors_.laochen_booth
    local laochenBooth = PropFactory.CreateLaoChenBooth(self.staticRoot_, laochenPos)
    tagInteractable(laochenBooth, "landmark:laochen_booth", "landmark")
    addBoxCollider(self.colliderRoot_, "LaoChenBooth", laochenPos + Vector3(0.0, 1.3, 0.0), Vector3(2.5, 2.6, 2.4), false)

    local supplyPos = self.anchors_.supply_point
    local supplyNode = PropFactory.CreateSupplyPoint(self.staticRoot_, supplyPos)
    tagInteractable(supplyNode, "LM_B2_supply", "supply")
    addBoxCollider(self.colliderRoot_, "SupplyBack", supplyPos + Vector3(-1.2, 1.2, 0.0), Vector3(1.6, 2.4, 3.4), false)

    local meijiePos = self.anchors_.meijie_stall
    local meijieNode = PropFactory.CreateMeiJieStall(self.staticRoot_, meijiePos)
    tagInteractable(meijieNode, "npc:mei_jie", "npc")
    addBoxCollider(self.colliderRoot_, "MeiJieStall", meijiePos + Vector3(0.0, 0.9, 0.0), Vector3(1.8, 1.8, 3.0), false)

    local checkinPos = self.anchors_.nightmarket_neon_wall or self.anchors_.checkin_wall
    PropFactory.CreateCheckinWall(self.staticRoot_, checkinPos)
    addBoxCollider(self.colliderRoot_, "CheckinWall", checkinPos + Vector3(0.0, 1.6, 0.0), Vector3(0.55, 3.2, 4.25), true)

    local teaPos = self.anchors_.laozhou_teahouse or self.anchors_.laozhou_tea
    PropFactory.CreateTeaCorner(self.staticRoot_, teaPos)
    -- 老周茶座木桌紧凑碰撞盒（高度 0.84m，防穿桌且留足老周站位 (-10.4, 14.0) 间隙）
    addBoxCollider(self.colliderRoot_, "TeaTable", teaPos + Vector3(0.0, 0.42, 0.0), Vector3(1.18, 0.84, 1.18), false)

    -- C 区：极光咖啡馆 & 无顶矮墙创业孵化楼 101
    local cafePos = self.anchors_.aurora_cafe_main
    local cafeNode = PropFactory.CreateAuroraCafe(self.staticRoot_, cafePos)
    tagInteractable(cafeNode, "LM_C1_patio", "cafe")
    addBoxCollider(self.colliderRoot_, "CafeBuilding", cafePos + Vector3(0.0, 2.1, 0.0), Vector3(7.4, 4.2, 7.0), true)
    -- 咖啡露天吧台紧凑碰撞盒（高度 1.12m 防穿柜且远离露天交互圈 (13.5,-4.0)）
    addBoxCollider(self.colliderRoot_, "CafeBar", cafePos + Vector3(-4.5, 0.56, 0.0), Vector3(1.00, 1.12, 2.65), false)

    local officePos = self.anchors_.incubator_office
    local officeNode, sealNode = PropFactory.CreateIncubatorOffice(self.staticRoot_, officePos)
    self.officeSealNode_ = sealNode
    tagInteractable(officeNode, "landmark:incubator_office", "office")
    -- 孵化楼三面矮墙碰撞（西侧留 3.6m 宽门洞，让玩家畅通走入！）
    addBoxCollider(self.colliderRoot_, "OfficeWallN", officePos + Vector3(0.0, 0.8, 5.72), Vector3(13.6, 1.6, 0.45), false)
    addBoxCollider(self.colliderRoot_, "OfficeWallS", officePos + Vector3(0.0, 0.8, -5.72), Vector3(13.6, 1.6, 0.45), false)
    addBoxCollider(self.colliderRoot_, "OfficeWallE", officePos + Vector3(6.72, 0.8, 0.0), Vector3(0.45, 1.6, 11.6), false)
    addBoxCollider(self.colliderRoot_, "OfficeWallWN", officePos + Vector3(-6.72, 0.8, 3.55), Vector3(0.45, 1.6, 4.4), false)
    addBoxCollider(self.colliderRoot_, "OfficeWallWS", officePos + Vector3(-6.72, 0.8, -4.35), Vector3(0.45, 1.6, 2.8), false)

    -- D 区：星云写字楼北天际线 + 自习室 + 招聘亭 + 房产中介
    local nebulaPos = self.anchors_.nebula_tower
    local nebulaNode = PropFactory.CreateNebulaTower(self.staticRoot_, nebulaPos)
    tagInteractable(nebulaNode, "landmark:nebula_tower", "landmark")
    addBoxCollider(self.colliderRoot_, "NebulaTower", nebulaPos + Vector3(0.0, 7.0, 0.0), Vector3(12.2, 14.0, 8.2), true)

    local studyPos = self.anchors_.study_room
    PropFactory.CreateStudyRoom(self.staticRoot_, studyPos)
    addBoxCollider(self.colliderRoot_, "StudyRoom", studyPos + Vector3(0.0, 2.0, 0.0), Vector3(8.4, 4.0, 5.6), true)

    local kioskPos = self.anchors_.recruit_booth or self.anchors_.job_kiosk
    local kioskNode = PropFactory.CreateJobKiosk(self.staticRoot_, kioskPos)
    tagInteractable(kioskNode, "landmark:recruit_booth", "landmark")
    addBoxCollider(self.colliderRoot_, "JobKiosk", kioskPos + Vector3(0.0, 1.3, 0.0), Vector3(3.4, 2.6, 2.4), false)

    local realtyPos = self.anchors_.realty_shop
    PropFactory.CreateRealtyShop(self.staticRoot_, realtyPos)
    addBoxCollider(self.colliderRoot_, "RealtyShop", realtyPos + Vector3(0.0, 1.8, 0.0), Vector3(6.8, 3.6, 5.0), true)

    -- E 区：双公交站台 + 时代 LED 巨幕 + 街区路灯杆
    PropFactory.CreateBusStop(self.staticRoot_, self.anchors_.bus_stop_west, 0.0)
    addBoxCollider(self.colliderRoot_, "BusStopWest", self.anchors_.bus_stop_west + Vector3(0.0, 0.65, 0.45), Vector3(3.10, 1.30, 0.60), false)
    PropFactory.CreateBusStop(self.staticRoot_, self.anchors_.bus_stop_east, 0.0)
    addBoxCollider(self.colliderRoot_, "BusStopEast", self.anchors_.bus_stop_east + Vector3(0.0, 0.65, 0.45), Vector3(3.10, 1.30, 0.60), false)

    local ledNode, led2015, led2018, screensByEra = PropFactory.CreateEraLedScreen(self.upgradesRoot_, self.anchors_.era_led_screen)
    self.ledScreen2015_ = led2015
    self.ledScreen2018_ = led2018
    self.ledScreens_ = screensByEra or { [2015] = led2015, [2018] = led2018 }
    tagInteractable(ledNode, "landmark:era_led_screen", "landmark")
    addBoxCollider(self.colliderRoot_, "EraLedBase", self.anchors_.era_led_screen + Vector3(0.0, 1.5, 0.0), Vector3(1.6, 3.0, 1.6), false)

    -- 注：行道树、沿街路灯、毕业行李箱、外围天际线与南门地标已迁入 _buildChapterStages()
    -- 使 2015 / 2018 / 2020 / 2023 / 2030 / 2035 六大篇章拥有彻底差异化的 3D 场景与天际线！

    -- ========================================================================
    -- 2.5 有界外扩 3 大差异化街区 + 街口 3D 施工围挡 + 中心快捷通勤站牌
    -- ========================================================================
    self:_buildOuterDistricts()
    self:_buildFastTravelHub()
    self:_buildDistrictBarriersAndLights()

    -- ========================================================================
    -- 3. PlayerUpgrades：玩家可建造/可升级持久化动态节点（NoStaticMerge）
    -- ========================================================================
    self.laozhouCartNode_ = PropFactory.CreateLaoZhouCart(self.upgradesRoot_, self.anchors_.laozhou_cart)
    tagInteractable(self.laozhouCartNode_, "prop_laozhou_cart", "prop")
    self.laozhouCartCollider_ = addBoxCollider(
        self.colliderRoot_,
        "LaoZhouCart",
        self.anchors_.laozhou_cart + Vector3(0.0, 0.55, 0.0),
        Vector3(1.40, 1.10, 0.90),
        false
    )

    local stallPos = self.anchors_.stall_build_pad
    local stallLv1, cashTiers = PropFactory.CreateStallLv1(self.upgradesRoot_, stallPos)
    self.stallLv1Node_ = stallLv1
    self.cashTiers_ = cashTiers
    self.stallLv1Node_:SetDeepEnabled(false)
    tagInteractable(self.stallLv1Node_, "stall_grill_01", "stall")

    -- 主角烤冷面摊车动态碰撞盒（随 SetStallLevel>=1 开关，高度 1.24m 不触发相机抽搐且留足烹饪圈 (-17.8,3.0) 间隙）
    local cartCenter = stallPos + Vector3(-0.04, 0.62, 0.0)
    local cartSize = Vector3(1.24, 1.24, 2.34)
    self.stallCartCollider_ = addBoxCollider(self.colliderRoot_, "PlayerStallLv1", cartCenter, cartSize, false)
    self.stallCartCollider_:SetDeepEnabled(false)
    self.stallCartBox_ = {
        center = cartCenter,
        half = Vector3(cartSize.x * 0.5, cartSize.y * 0.5, cartSize.z * 0.5),
        eject = Vector3(stallPos.x + 1.7, 0.12, stallPos.z),
    }

    self.stallLv2Node_ = PropFactory.CreateStallLv2Upgrade(self.upgradesRoot_, stallPos)
    tagInteractable(self.stallLv2Node_, "stall_grill_01", "stall")

    -- Lv2 帮工副铁板动态碰撞盒（随 SetStallLevel>=2 开关，避开帮工站位 (-18.15, 4.55)）
    local lv2ExtCenter = stallPos + Vector3(0.0, 0.52, 1.72)
    local lv2ExtSize = Vector3(1.00, 1.04, 1.00)
    self.stallLv2ExtCollider_ = addBoxCollider(self.colliderRoot_, "PlayerStallLv2Ext", lv2ExtCenter, lv2ExtSize, false)
    self.stallLv2ExtCollider_:SetDeepEnabled(false)
    self.stallLv2Box_ = {
        center = lv2ExtCenter,
        half = Vector3(lv2ExtSize.x * 0.5, lv2ExtSize.y * 0.5, lv2ExtSize.z * 0.5),
        eject = Vector3(stallPos.x + 1.7, 0.12, stallPos.z),
    }

    self.stallLv3Node_ = PropFactory.CreateStallLv3Patio(self.upgradesRoot_, stallPos)
    tagInteractable(self.stallLv3Node_, "stall_grill_01", "stall")

    local lv3PatioCenter = stallPos + Vector3(0.25, 0.45, -3.10)
    local lv3PatioSize = Vector3(2.85, 0.90, 2.40)
    self.stallLv3Collider_ = addBoxCollider(self.colliderRoot_, "PlayerStallLv3Patio", lv3PatioCenter, lv3PatioSize, false)
    self.stallLv3Collider_:SetDeepEnabled(false)
    self.stallLv3Box_ = {
        center = lv3PatioCenter,
        half = Vector3(lv3PatioSize.x * 0.5, lv3PatioSize.y * 0.5, lv3PatioSize.z * 0.5),
        eject = Vector3(stallPos.x + 2.20, 0.12, stallPos.z - 1.10),
    }

    self.stallLv4Node_ = PropFactory.CreateStallLv4Shop(self.upgradesRoot_, stallPos)
    tagInteractable(self.stallLv4Node_, "stall_grill_01", "stall")

    local lv4BackCenter = stallPos + Vector3(-1.74, 1.50, 0.45)
    local lv4BackSize = Vector3(0.55, 3.00, 4.45)
    self.stallLv4Collider_ = addBoxCollider(self.colliderRoot_, "PlayerStallLv4Back", lv4BackCenter, lv4BackSize, false)
    self.stallLv4Collider_:SetDeepEnabled(false)
    self.stallLv4Box_ = {
        center = lv4BackCenter,
        half = Vector3(lv4BackSize.x * 0.5, lv4BackSize.y * 0.5, lv4BackSize.z * 0.5),
        eject = Vector3(stallPos.x + 1.85, 0.12, stallPos.z),
    }

    self.rainAwningNode_ = PropFactory.CreateTempRainAwning(self.upgradesRoot_, stallPos)
    self.redFlagNode_ = PropFactory.CreateStallRedFlag(self.upgradesRoot_, stallPos)

    -- 孵化楼 101 4 个建造槽道具 + 紧凑动态碰撞盒（随 SetOfficeSlotBuilt 开关，留足走道与拍肩互动间隙）
    local officeInteractIds = { "office_pad_slot1", "office_pad_slot2", "office_pad_slot3", "office_pad_ai_terminal" }
    local officeColSpecs = {
        { offset = Vector3(0.0, 0.50, -0.05), size = Vector3(2.40, 1.00, 1.15), ejectOffset = Vector3(1.90, 0.0, 0.0) },
        { offset = Vector3(0.0, 0.50, 0.0), size = Vector3(2.16, 1.00, 0.88), ejectOffset = Vector3(-1.90, 0.0, 0.0) },
        { offset = Vector3(0.0, 0.65, 0.0), size = Vector3(2.04, 1.30, 0.86), ejectOffset = Vector3(0.0, 0.0, -1.40) },
        { offset = Vector3(0.0, 0.60, 0.0), size = Vector3(1.80, 1.20, 1.20), ejectOffset = Vector3(0.0, 0.0, -1.60) },
    }
    for slotIdx = 1, 4 do
        local sKey = "office_slot_" .. tostring(slotIdx)
        local sPos = self.anchors_[sKey]
        if layoutData and type(layoutData.OFFICE_SLOTS) == "table" and layoutData.OFFICE_SLOTS[slotIdx] ~= nil then
            sPos = GameConfig.ToVector3(layoutData.OFFICE_SLOTS[slotIdx].pos or layoutData.OFFICE_SLOTS[slotIdx])
        end
        local slotNode = PropFactory.CreateOfficeSlotProp(self.upgradesRoot_, slotIdx, sPos)
        local slotInteractId = officeInteractIds[slotIdx] or ("office_pad_slot" .. tostring(slotIdx))
        tagInteractable(slotNode, slotInteractId, "office_slot")
        self.officeSlotNodes_[slotIdx] = slotNode

        local spec = officeColSpecs[slotIdx]
        if spec ~= nil then
            local colCenter = sPos + spec.offset
            local colNode = addBoxCollider(self.colliderRoot_, "OfficeSlot_" .. tostring(slotIdx), colCenter, spec.size, false)
            colNode:SetDeepEnabled(false)
            self.officeSlotColliders_[slotIdx] = colNode
            self.officeSlotBoxes_[slotIdx] = {
                center = colCenter,
                half = Vector3(spec.size.x * 0.5, spec.size.y * 0.5, spec.size.z * 0.5),
                eject = Vector3(sPos.x + spec.ejectOffset.x, 0.12, sPos.z + spec.ejectOffset.z),
            }
        end
    end

    -- SQ_01 夜市 3 处可清理垃圾点（默认隐藏，接支线时点亮）
    local trashCoords = (layoutData and type(layoutData.TRASH_SPOTS_SQ01) == "table" and #layoutData.TRASH_SPOTS_SQ01 > 0)
        and layoutData.TRASH_SPOTS_SQ01
        or {
            { id = "trash_sq01_1", x = -16.0, y = 0.0, z = 5.0 },
            { id = "trash_sq01_2", x = -14.0, y = 0.0, z = 1.0 },
            { id = "trash_sq01_3", x = -16.0, y = 0.0, z = -2.0 },
        }
    for i, tp in ipairs(trashCoords) do
        local tn = PropFactory.CreateTrashSpot(self.upgradesRoot_, GameConfig.ToVector3(tp), i)
        local tid = "trash_sq01_" .. tostring(i)
        if type(tp) == "table" and type(tp.id) == "string" then
            tid = tostring(tp.id)
        end
        tagInteractable(tn, tid, "trash")
        tn:SetDeepEnabled(false)
        self.trashNodes_[i] = tn
    end

    -- ========================================================================
    -- 4. EraProps + ChapterStages：6 大篇章独立 3D 场景舞台与年代演变换装分组
    -- ========================================================================
    self:_buildEraProps()
    self:_buildChapterStages()

    -- ========================================================================
    -- 5. StaticModelMerger 合批 StaticWorld（移动端 cellSize=16 控 Draw Call）
    -- ========================================================================
    pcall(function()
        local merger = self.staticRoot_:CreateComponent("StaticModelMerger") --[[@as StaticModelMerger]]
        merger.cellSize = GameConfig.BUDGET.StaticMergeCellSize
        merger.instanceThreshold = GameConfig.BUDGET.StaticMergeInstanceThreshold
        merger:Merge()
        print(string.format(
            "[StreetBuilder] StaticModelMerger: %d -> %d drawables (skipped=%d)",
            merger.numSourceDrawables,
            merger.numMergedDrawables,
            merger.numSkipped
        ))
    end)

    self:SetEra(2015)
    self:SyncDistrictUnlocks({ west = false, east = false, north = false })
    return self
end

--- 搭建西/东/北三大风格完全差异化的有界外扩街区（全部静态件归入 StaticWorld 参与 StaticModelMerger 合批）
function StreetBuilderInstance:_buildOuterDistricts()
    -- ------------------------------------------------------------------------
    -- 西区（x -48..-30, z -14..14）：老城居民社区 & 售楼中心
    -- 暖黄砖墙居民楼、红底社区便民棚、售楼处玻璃展厅与社区绿地
    -- ------------------------------------------------------------------------
    addGroundSlab(self.staticRoot_, "OuterW_MainLane", -39.0, 0.0, 18.6, 5.4, 0.015, "stone_paving", 2.0)
    addGroundSlab(self.staticRoot_, "OuterW_SouthCourt", -39.0, -8.3, 18.2, 11.2, 0.014, "terracotta", 1.8)
    addGroundSlab(self.staticRoot_, "OuterW_NorthPlaza", -39.0, 8.3, 18.2, 11.2, 0.015, "tile_floor", 2.0)
    addGroundSlab(self.staticRoot_, "OuterW_GrassE", -32.8, 10.8, 5.2, 5.6, 0.022, "grass", 2.5)
    addGroundSlab(self.staticRoot_, "OuterW_GrassW", -45.4, 10.8, 4.8, 5.6, 0.022, "grass", 2.5)

    -- 西区地标 1：社区团购保供驿站（交互点 (-37, 0, -4)，建筑主体在 (-37, 0, -6.5) 留出完整前坪）
    local commNode = self.staticRoot_:CreateChild("OuterW_CommunityShed")
    commNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    commNode.position = Vector3(-37.0, 0.0, -6.5)
    buildOuterProp(commNode, "outer_w_community_shed_v1", function(b)
        b:Add("concrete", ChamferBoxGeometry(5.0, 0.16, 2.6, 0.03):Translate(0.0, 0.08, 0.0))
        for _, sx in ipairs({ -2.2, 2.2 }) do
            for _, sz in ipairs({ -0.95, 0.95 }) do
                b:Add("metal_steel", CylinderGeometry(0.055, 0.06, 2.55, 8):Translate(sx, 1.35, sz))
            end
        end
        -- 醒目红底社区便民斜顶棚 + 暖白招牌额枋
        b:Add("vcol_gloss", ChamferBoxGeometry(5.4, 0.18, 3.1, 0.03):ApplyQuaternion(Quaternion(-8.0, Vector3.RIGHT)):Translate(0.0, 2.72, 0.05), { color = Color(0.84, 0.20, 0.18) })
        b:Add("vcol_matte", ChamferBoxGeometry(4.8, 0.42, 0.14, 0.02):Translate(0.0, 2.48, 1.38), { color = Color(0.96, 0.88, 0.72) })
        b:Add("emissive_warm", ChamferBoxGeometry(4.2, 0.07, 0.08, 0.01):Translate(0.0, 2.24, 1.35), { castShadows = false })
        -- 货架、生鲜菜筐与纸箱
        b:Add("wood", ChamferBoxGeometry(4.2, 0.92, 0.95, 0.02):Translate(0.0, 0.56, -0.35))
        b:Add("cardboard", ChamferBoxGeometry(0.66, 0.46, 0.54, 0.02):Translate(-1.25, 1.24, -0.35))
        b:Add("vcol_gloss", ChamferBoxGeometry(0.62, 0.40, 0.52, 0.02):Translate(-0.35, 1.21, -0.35), { color = Color(0.24, 0.68, 0.36) })
        b:Add("vcol_gloss", ChamferBoxGeometry(0.64, 0.42, 0.52, 0.02):Translate(0.55, 1.22, -0.35), { color = Color(0.94, 0.58, 0.18) })
        b:Add("cardboard", ChamferBoxGeometry(0.64, 0.44, 0.52, 0.02):Translate(1.42, 1.23, -0.35))
    end, 301)
    tagInteractable(commNode, "outer_w_community", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterW_Community", Vector3(-37.0, 1.1, -6.6), Vector3(4.6, 2.2, 1.6), false)

    -- 西区地标 2：城市售楼中心玻璃展厅（交互点 (-39, 0, 7.5)，展厅主体在 (-39, 0, 11.2) 朝南）
    local salesNode = self.staticRoot_:CreateChild("OuterW_SalesCenter")
    salesNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    salesNode.position = Vector3(-39.0, 0.0, 11.2)
    buildOuterProp(salesNode, "outer_w_sales_center_v1", function(b)
        b:Add("marble", ChamferBoxGeometry(8.6, 0.28, 4.6, 0.04):Translate(0.0, 0.14, 0.0))
        b:Add("plaster", ChamferBoxGeometry(7.8, 4.1, 3.8, 0.05):Translate(0.0, 2.25, 0.15))
        b:Add("brick_warm", ChamferBoxGeometry(2.1, 4.2, 4.0, 0.04):Translate(-3.1, 2.30, 0.10))
        -- 大面积售楼展厅透明玻璃幕墙 + 内部暖光沙盘氛围 + 顶部金色檐口
        b:Add("emissive_window_warm", ChamferBoxGeometry(5.2, 2.85, 0.14, 0.02):Translate(0.95, 1.85, -1.78), { castShadows = false })
        b:Add("glass_window", ChamferBoxGeometry(5.4, 2.95, 0.10, 0.02):Translate(0.95, 1.85, -1.86), { castShadows = false })
        for _, mx in ipairs({ -1.70, 0.05, 1.85, 3.60 }) do
            b:Add("metal_brushed", ChamferBoxGeometry(0.14, 3.10, 0.22, 0.02):Translate(mx, 1.88, -1.84))
        end
        b:Add("marble", ChamferBoxGeometry(8.8, 0.34, 5.2, 0.04):Translate(0.0, 4.46, -0.15))
        b:Add("emissive_neon_gold", ChamferBoxGeometry(8.2, 0.12, 0.12, 0.01):Translate(0.0, 4.28, -2.55), { castShadows = false })
        -- 售楼处入口双柱雨棚
        b:Add("metal_steel", CylinderGeometry(0.10, 0.10, 3.4, 10):Translate(-1.4, 1.84, -2.35))
        b:Add("metal_steel", CylinderGeometry(0.10, 0.10, 3.4, 10):Translate(1.4, 1.84, -2.35))
        b:Add("vcol_gloss", ChamferBoxGeometry(3.8, 0.22, 1.4, 0.03):Translate(0.0, 3.52, -2.25), { color = Color(0.76, 0.62, 0.34) })
    end, 307)
    tagInteractable(salesNode, "outer_w_sales", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterW_SalesCenter", Vector3(-39.0, 2.1, 11.4), Vector3(7.8, 4.2, 3.8), true)

    -- 西区社区绿地行道树
    PropFactory.CreateStreetTree(self.staticRoot_, Vector3(-32.8, 0.0, 11.0), 1.05)
    PropFactory.CreateStreetTree(self.staticRoot_, Vector3(-45.2, 0.0, 11.0), 0.98)
    PropFactory.CreateStreetTree(self.staticRoot_, Vector3(-31.8, 0.0, -10.8), 0.95)

    -- 西区地标 3：老城安居落脚处（暖黄砖墙居民楼，交互点 (-44, 0, -8.5)，楼体在 (-46.0, 0, -11.5)）
    local homeNode = self.staticRoot_:CreateChild("OuterW_OldTownHome")
    homeNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    homeNode.position = Vector3(-46.0, 0.0, -11.5)
    buildOuterProp(homeNode, "outer_w_oldtown_home_v1", function(b)
        b:Add("granite", ChamferBoxGeometry(3.8, 0.35, 4.6, 0.03):Translate(0.0, 0.175, 0.0))
        b:Add("brick_warm", ChamferBoxGeometry(3.6, 7.6, 4.2, 0.05):Translate(0.0, 4.05, 0.0))
        b:Add("vcol_matte", ChamferBoxGeometry(3.85, 0.28, 4.45, 0.03):Translate(0.0, 7.98, 0.0), { color = Color(0.84, 0.66, 0.42) })
        -- 3 层复古阳台与暖黄家居窗格
        for floorIdx = 1, 3 do
            local fy = 2.0 + (floorIdx - 1) * 2.15
            b:Add("plaster", ChamferBoxGeometry(0.46, 0.85, 2.6, 0.02):Translate(1.92, fy - 0.15, 0.0))
            b:Add("emissive_window_warm", ChamferBoxGeometry(0.12, 0.92, 1.85, 0.01):Translate(1.82, fy + 0.18, 0.0), { castShadows = false })
            b:Add("emissive_window_warm", ChamferBoxGeometry(1.75, 0.92, 0.12, 0.01):Translate(0.0, fy + 0.18, 2.12), { castShadows = false })
        end
        -- 居民楼单元门小雨棚
        b:Add("vcol_gloss", ChamferBoxGeometry(1.6, 0.14, 1.35, 0.02):Translate(1.25, 2.35, 2.45), { color = Color(0.76, 0.36, 0.22) })
    end, 311)
    tagInteractable(homeNode, "outer_w_home", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterW_HomeBuilding", Vector3(-46.0, 3.8, -11.6), Vector3(3.6, 7.6, 4.2), true)

    -- 西端北侧陪衬暖黄居民楼（完整让出西区主路 OuterW_MainLane z∈[-2.7,+2.7] 与西边界 (-47.5,0) 通行净空）
    local westApt2 = self.staticRoot_:CreateChild("OuterW_ApartmentWest")
    westApt2.position = Vector3(-46.3, 0.0, 6.2)
    buildOuterProp(westApt2, "outer_w_apartment_west_v2", function(b)
        b:Add("brick_warm", ChamferBoxGeometry(3.0, 8.4, 5.0, 0.05):Translate(0.0, 4.2, 0.0))
        b:Add("plaster", ChamferBoxGeometry(3.18, 0.26, 5.2, 0.03):Translate(0.0, 8.5, 0.0))
        for floorIdx = 1, 3 do
            local fy = 2.2 + (floorIdx - 1) * 2.25
            b:Add("plaster", ChamferBoxGeometry(0.42, 0.78, 3.6, 0.02):Translate(1.60, fy - 0.20, 0.0))
            b:Add("emissive_window_warm", ChamferBoxGeometry(0.12, 0.95, 3.0, 0.01):Translate(1.52, fy + 0.15, 0.0), { castShadows = false })
        end
    end, 313)
    addBoxCollider(self.colliderRoot_, "OuterW_ApartmentWest", Vector3(-46.3, 4.2, 6.2), Vector3(3.0, 8.4, 5.0), true)

    -- ------------------------------------------------------------------------
    -- 东区（x 30..48, z -14..14）：滨江创意园 & 跨境直播港
    -- 工业风厂房/直播环形灯架、滨江蓝灯带与集装箱出海港
    -- ------------------------------------------------------------------------
    addGroundSlab(self.staticRoot_, "OuterE_ParkDeck", 39.0, 0.0, 18.6, 28.0, 0.014, "concrete_dark", 2.4)
    addGroundSlab(self.staticRoot_, "OuterE_MainWalk", 39.0, 1.5, 18.6, 5.2, 0.018, "sidewalk", 2.0)
    -- 东界外的滨江水景氛围带（位于 ±48m 可走边界之外，纯视觉无碰撞）
    local riverNode = self.staticRoot_:CreateChild("OuterE_RiversideWater")
    riverNode.position = Vector3(51.2, -0.05, 0.0)
    buildOuterProp(riverNode, "outer_e_riverside_water_v1", function(b)
        b:Add("vcol_gloss", BoxGeometry(5.6, 0.12, 46.0), { color = Color(0.08, 0.24, 0.42), castShadows = false })
        -- 滨江护栏沿 x=47.75（相对 51.2 为 -3.45）
        for rz = -12.0, 12.0, 4.0 do
            b:Add("metal_brushed", CylinderGeometry(0.045, 0.05, 1.05, 8):Translate(-3.45, 0.58, rz))
        end
        b:Add("metal_steel", ChamferBoxGeometry(0.08, 0.08, 25.0, 0.01):Translate(-3.45, 1.08, 0.0))
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.08, 0.07, 24.8, 0.01):Translate(-3.48, 0.20, 0.0), { castShadows = false })
    end)

    -- 东区地标 1：直播电商与实体发货仓（交互点 (37.5, 0, 5.5)，厂房主体在 (37.5, 0, 10.6)）
    local studioNode = self.staticRoot_:CreateChild("OuterE_LiveStudioLoft")
    studioNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    studioNode.position = Vector3(37.5, 0.0, 10.6)
    buildOuterProp(studioNode, "outer_e_live_studio_v1", function(b)
        b:Add("concrete", ChamferBoxGeometry(8.6, 0.24, 5.0, 0.03):Translate(0.0, 0.12, 0.0))
        -- 工业风红砖+钢构厂房主体 + 波纹锯齿钢屋顶
        b:Add("brick_red", ChamferBoxGeometry(8.2, 4.5, 4.6, 0.05):Translate(0.0, 2.45, 0.0))
        b:Add("corrugated", ChamferBoxGeometry(8.5, 0.48, 4.9, 0.04):ApplyQuaternion(Quaternion(7.0, Vector3.RIGHT)):Translate(0.0, 4.92, 0.0))
        for _, sx in ipairs({ -4.15, -1.4, 1.4, 4.15 }) do
            b:Add("metal_worn", ChamferBoxGeometry(0.22, 4.8, 4.8, 0.02):Translate(sx, 2.50, 0.0))
        end
        -- 工业高窗 + 实体发货卷帘门 + 门前纸箱托盘
        b:Add("emissive_window_cool", ChamferBoxGeometry(6.8, 1.05, 0.12, 0.01):Translate(0.0, 3.65, -2.32), { castShadows = false })
        b:Add("metal_brushed", ChamferBoxGeometry(3.2, 2.55, 0.14, 0.02):Translate(-1.6, 1.45, -2.32))
        b:Add("glass_window", ChamferBoxGeometry(3.0, 2.35, 0.12, 0.02):Translate(2.0, 1.50, -2.32), { castShadows = false })
        b:Add("cardboard", ChamferBoxGeometry(0.85, 0.65, 0.72, 0.02):Translate(-3.3, 0.52, -2.75))
        b:Add("cardboard", ChamferBoxGeometry(0.68, 0.56, 0.64, 0.02):Translate(-3.3, 1.10, -2.75))
        -- 醒目直播环形灯桁架（高悬厂房入口上方）
        b:Add("metal_steel", ChamferBoxGeometry(5.6, 0.14, 0.14, 0.01):Translate(0.0, 4.55, -2.85))
        b:Add("emissive_white", TorusGeometry(0.62, 0.065, 10, 24):Translate(1.8, 3.82, -2.85), { castShadows = false })
        b:Add("emissive_neon_orange", ChamferBoxGeometry(5.4, 0.09, 0.10, 0.01):Translate(0.0, 4.72, -2.85), { castShadows = false })
    end, 317)
    tagInteractable(studioNode, "outer_e_studio", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterE_LiveStudio", Vector3(37.5, 2.4, 10.8), Vector3(8.4, 4.8, 4.6), true)
    -- 直播间门前专业补光灯架
    PropFactory.CreateRingLightTripod(self.staticRoot_, Vector3(34.8, 0.0, 7.6), 145.0)

    -- 东区地标 2：陆志远跨境出海路演港（交互点 (43.5, 0, -6.0)，集装箱港群在 (43.8, 0, -10.8)）
    local harborNode = self.staticRoot_:CreateChild("OuterE_CrossBorderHarbor")
    harborNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    harborNode.position = Vector3(43.8, 0.0, -10.8)
    buildOuterProp(harborNode, "outer_e_crossborder_harbor_v1", function(b)
        b:Add("concrete", ChamferBoxGeometry(7.2, 0.24, 4.6, 0.03):Translate(0.0, 0.12, 0.0))
        -- 下层深蓝跨境集装箱 + 上层橙红出海货柜 + 港口龙门钢架
        b:Add("vcol_gloss", ChamferBoxGeometry(6.2, 2.55, 2.55, 0.04):Translate(0.0, 1.50, -0.55), { color = Color(0.14, 0.36, 0.66) })
        b:Add("vcol_gloss", ChamferBoxGeometry(4.4, 2.25, 2.40, 0.04):Translate(0.6, 3.88, -0.55), { color = Color(0.86, 0.36, 0.16) })
        b:Add("corrugated", ChamferBoxGeometry(6.3, 0.12, 2.65, 0.02):Translate(0.0, 2.80, -0.55))
        -- 龙门架立柱与顶部横梁 + 滨江青蓝霓虹灯带
        for _, gx in ipairs({ -3.3, 3.3 }) do
            b:Add("metal_steel", ChamferBoxGeometry(0.28, 5.4, 0.28, 0.02):Translate(gx, 2.85, 1.15))
        end
        b:Add("metal_steel", ChamferBoxGeometry(7.1, 0.32, 0.38, 0.02):Translate(0.0, 5.45, 1.15))
        b:Add("emissive_neon_cyan", ChamferBoxGeometry(6.8, 0.10, 0.10, 0.01):Translate(0.0, 5.18, 1.35), { castShadows = false })
        b:Add("emissive_window_cool", ChamferBoxGeometry(3.4, 1.25, 0.10, 0.01):Translate(0.0, 1.55, 0.78), { castShadows = false })
        -- 路演前伸甲板台阶
        b:Add("wood", ChamferBoxGeometry(5.8, 0.22, 1.65, 0.02):Translate(0.0, 0.22, 1.45))
    end, 331)
    tagInteractable(harborNode, "outer_e_harbor", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterE_Harbor", Vector3(43.8, 2.1, -11.0), Vector3(6.6, 4.2, 4.2), true)

    -- 东区西侧陪衬集装箱咖啡工坊（强化创意园工业层次）
    local containerBox = self.staticRoot_:CreateChild("OuterE_AccentContainer")
    containerBox.position = Vector3(34.5, 0.0, -10.8)
    buildOuterProp(containerBox, "outer_e_accent_container_v1", function(b)
        b:Add("vcol_gloss", ChamferBoxGeometry(4.8, 2.65, 2.4, 0.04):Translate(0.0, 1.325, 0.0), { color = Color(0.18, 0.56, 0.62) })
        b:Add("emissive_neon_orange", ChamferBoxGeometry(4.4, 0.08, 0.08, 0.01):Translate(0.0, 2.52, 1.24), { castShadows = false })
        b:Add("emissive_window_warm", ChamferBoxGeometry(2.6, 1.10, 0.10, 0.01):Translate(0.0, 1.38, 1.22), { castShadows = false })
    end, 337)
    addBoxCollider(self.colliderRoot_, "OuterE_AccentContainer", Vector3(34.5, 1.35, -10.8), Vector3(4.8, 2.7, 2.4), false)

    -- ------------------------------------------------------------------------
    -- 北区（x -18..18, z 30..48）：星云金融广场 & 未来算力地标
    -- 深蓝镜面金融大厦群、创投圆桌平台与青金未来算力塔
    -- ------------------------------------------------------------------------
    addGroundSlab(self.staticRoot_, "OuterN_GranitePlaza", 0.0, 39.0, 36.2, 18.6, 0.015, "granite", 2.2)
    addGroundSlab(self.staticRoot_, "OuterN_MarbleAxis", 0.0, 39.0, 14.0, 18.0, 0.019, "marble", 2.0)
    addGroundSlab(self.staticRoot_, "OuterN_LinkWest", -9.5, 31.2, 5.2, 5.0, 0.017, "stone_paving_2", 2.0)
    addGroundSlab(self.staticRoot_, "OuterN_LinkEast", 8.0, 31.2, 5.2, 5.0, 0.017, "stone_paving_2", 2.0)

    -- 北区地标 1：创投沙龙谈判桌（交互点 (-7.5, 0, 38.5)，高台圆桌在 (-7.5, 0, 41.2)）
    local salonNode = self.staticRoot_:CreateChild("OuterN_VcSalonTable")
    salonNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    salonNode.position = Vector3(-7.5, 0.0, 41.2)
    buildOuterProp(salonNode, "outer_n_vc_salon_v1", function(b)
        b:Add("marble", CylinderGeometry(3.0, 3.2, 0.16, 24):Translate(0.0, 0.08, 0.0))
        b:Add("emissive_neon_gold", TorusGeometry(3.05, 0.045, 8, 28):Translate(0.0, 0.18, 0.0), { castShadows = false })
        -- 创投大理石圆桌 + 4 张高背真皮谈判椅 + 顶部光环廊架
        b:Add("metal_brushed", CylinderGeometry(0.45, 0.60, 0.78, 12):Translate(0.0, 0.48, 0.0))
        b:Add("granite", CylinderGeometry(1.28, 1.24, 0.12, 20):Translate(0.0, 0.90, 0.0))
        b:Add("emissive_neon_cyan", TorusGeometry(0.55, 0.03, 8, 18):Translate(0.0, 0.98, 0.0), { castShadows = false })
        for deg = 0, 270, 90 do
            b:Push(Vector3.ZERO, Quaternion(0.0, deg, 0.0))
            b:Add("leather", ChamferBoxGeometry(0.62, 0.12, 0.56, 0.02):Translate(0.0, 0.52, 1.72))
            b:Add("leather", ChamferBoxGeometry(0.60, 0.68, 0.12, 0.02):Translate(0.0, 0.88, 1.98))
            b:Add("metal_steel", CylinderGeometry(0.05, 0.05, 0.44, 8):Translate(0.0, 0.28, 1.72))
            b:Pop()
        end
        for _, px in ipairs({ -2.5, 2.5 }) do
            b:Add("metal_brushed", CylinderGeometry(0.08, 0.09, 3.45, 10):Translate(px, 1.80, 0.0))
        end
        b:Add("emissive_neon_gold", TorusGeometry(2.50, 0.07, 10, 28):Translate(0.0, 3.55, 0.0), { castShadows = false })
    end, 347)
    tagInteractable(salonNode, "outer_n_salon", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterN_VcSalon", Vector3(-7.5, 0.55, 41.2), Vector3(2.2, 1.1, 2.2), false)

    -- 北区地标 2：未来算力与发布广场（交互点 (8.0, 0, 41.0)，青金算力塔在 (8.0, 0, 44.8)）
    local aiPlazaNode = self.staticRoot_:CreateChild("OuterN_FutureComputeTower")
    aiPlazaNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    aiPlazaNode.position = Vector3(8.0, 0.0, 44.8)
    buildOuterProp(aiPlazaNode, "outer_n_compute_tower_v1", function(b)
        b:Add("granite", CylinderGeometry(2.55, 2.85, 0.34, 8):Translate(0.0, 0.17, 0.0))
        b:Add("metal_brushed", CylinderGeometry(1.45, 1.85, 3.4, 8):Translate(0.0, 2.0, 0.0))
        b:Add("vcol_metal", CylinderGeometry(1.10, 1.40, 4.2, 8):Translate(0.0, 5.7, 0.0), { color = Color(0.14, 0.26, 0.46) })
        b:Add("glass_monument", CylinderGeometry(0.72, 1.02, 2.6, 8):Translate(0.0, 9.0, 0.0), { castShadows = false })
        -- 青金交错算力光环与塔尖全息晶核
        b:Add("emissive_neon_cyan", TorusGeometry(1.95, 0.08, 10, 28):Translate(0.0, 2.2, 0.0), { castShadows = false })
        b:Add("emissive_neon_gold", TorusGeometry(1.65, 0.07, 10, 24):Translate(0.0, 4.8, 0.0), { castShadows = false })
        b:Add("emissive_neon_cyan", TorusGeometry(1.38, 0.07, 10, 24):Translate(0.0, 7.2, 0.0), { castShadows = false })
        b:Add("emissive_neon_gold", OctahedronGeometry(0.58, 0):Translate(0.0, 10.9, 0.0), { castShadows = false })
        -- 4 道竖向算力光纤筋条
        for deg = 0, 270, 90 do
            b:Push(Vector3.ZERO, Quaternion(0.0, deg, 0.0))
            b:Add("emissive_neon_cyan", ChamferBoxGeometry(0.12, 8.2, 0.14, 0.01):Translate(0.0, 4.6, -1.48), { castShadows = false })
            b:Pop()
        end
    end, 353)
    tagInteractable(aiPlazaNode, "outer_n_ai_plaza", "outer_district")
    addBoxCollider(self.colliderRoot_, "OuterN_ComputeTower", Vector3(8.0, 3.2, 44.8), Vector3(3.4, 6.4, 3.4), true)

    -- 北区深蓝镜面金融大厦群（西塔 / 中轴北界外主塔（让出中轴至 z=47.5 畅通）/ 东塔）
    local towers = {
        { name = "OuterN_FinTowerW", key = "fin_tower_w", pos = Vector3(-14.8, 0.0, 44.4), w = 5.2, h = 15.0, d = 5.2 },
        { name = "OuterN_FinTowerC", key = "fin_tower_c", pos = Vector3(0.0, 0.0, 50.6), w = 7.6, h = 14.0, d = 3.6 },
        { name = "OuterN_FinTowerE", key = "fin_tower_e", pos = Vector3(14.8, 0.0, 44.2), w = 5.2, h = 16.4, d = 5.4 },
    }
    for idx, t in ipairs(towers) do
        local tn = self.staticRoot_:CreateChild(t.name)
        tn.position = t.pos
        buildOuterProp(tn, "outer_n_" .. t.key .. "_v1", function(b)
            b:Add("vcol_gloss", ChamferBoxGeometry(t.w, t.h, t.d, 0.08):Translate(0.0, t.h * 0.5, 0.0), { color = Color(0.12, 0.22, 0.40) })
            b:Add("metal_steel", ChamferBoxGeometry(t.w + 0.24, 0.36, t.d + 0.24, 0.04):Translate(0.0, t.h + 0.18, 0.0))
            b:Add("emissive_neon_cyan", ChamferBoxGeometry(t.w + 0.12, 0.14, 0.14, 0.01):Translate(0.0, t.h - 0.35, -t.d * 0.5 - 0.06), { castShadows = false })
            b:Add("emissive_neon_gold", ChamferBoxGeometry(t.w * 0.62, 0.12, 0.14, 0.01):Translate(0.0, t.h + 0.42, -t.d * 0.5 - 0.02), { castShadows = false })
            local floors = math.floor(t.h / 2.8)
            for f = 1, floors do
                local fy = 2.2 + (f - 1) * 2.55
                if fy < t.h - 1.2 then
                    b:Add("emissive_window_cool", ChamferBoxGeometry(t.w * 0.82, 0.95, 0.10, 0.01):Translate(0.0, fy, -t.d * 0.5 - 0.04), { castShadows = false })
                end
            end
        end, 360 + idx * 7)
        addBoxCollider(self.colliderRoot_, t.name, t.pos + Vector3(0.0, t.h * 0.5, 0.0), Vector3(t.w, t.h, t.d), true)
    end
end

--- 在中心十字路口 (4.5, 0, -4.5) 建立快捷通勤站牌（无阻塞碰撞盒，绝不影响既有寻路与 Bot）
function StreetBuilderInstance:_buildFastTravelHub()
    local pos = self.anchors_.fast_travel_hub or Vector3(4.5, 0.0, -4.5)
    local hub = self.upgradesRoot_:CreateChild("FastTravelHub")
    hub:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    hub.position = pos
    hub.rotation = Quaternion(0.0, -45.0, 0.0)
    buildOuterProp(hub, "fast_travel_hub_v1", function(b)
        b:Add("granite", CylinderGeometry(0.36, 0.42, 0.18, 12):Translate(0.0, 0.09, 0.0))
        b:Add("metal_brushed", CylinderGeometry(0.075, 0.085, 2.55, 10):Translate(0.0, 1.42, 0.0))
        -- 三向街区指引翼板（西老城暖橙 / 东滨江亮青 / 北金融鎏金）
        b:Add("vcol_gloss", ChamferBoxGeometry(1.10, 0.24, 0.08, 0.02):Translate(-0.46, 2.28, 0.0), { color = Color(0.92, 0.54, 0.22) })
        b:Add("vcol_gloss", ChamferBoxGeometry(1.10, 0.24, 0.08, 0.02):Translate(0.46, 1.94, 0.0), { color = Color(0.20, 0.72, 0.92) })
        b:Add("vcol_gloss", ChamferBoxGeometry(0.96, 0.24, 0.08, 0.02):ApplyQuaternion(Quaternion(0.0, 90.0, 0.0)):Translate(0.0, 1.60, 0.40), { color = Color(0.92, 0.76, 0.28) })
        -- 顶部青金通勤信标环
        b:Add("emissive_neon_cyan", TorusGeometry(0.26, 0.045, 8, 20):Translate(0.0, 2.74, 0.0), { castShadows = false })
        b:Add("emissive_neon_gold", SphereGeometry(0.13, 10, 8):Translate(0.0, 2.86, 0.0), { castShadows = false })
    end, 379)
    tagInteractable(hub, "fast_travel_hub", "fast_travel")
    self.fastTravelHubNode_ = hub
end

--- 创建单组可动态开关的 3D 施工围挡（黄黑警示板 + 橙色锥筒 + 施工警示灯 + 路牌支架）
---@param parent Node
---@param name string
---@param pos Vector3
---@param yawDeg number
---@param spanCount integer
---@return Node
local function createBarrierVisualGroup(parent, name, pos, yawDeg, spanCount)
    local root = parent:CreateChild(name)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = pos
    root.rotation = Quaternion(0.0, yawDeg, 0.0)
    local count = math.max(1, math.floor(spanCount or 3))
    local cacheKey = "construction_barrier_span_" .. tostring(count)
    buildOuterProp(root, cacheKey, function(b)
        local step = 2.6
        local startX = -((count - 1) * step) * 0.5
        for i = 0, count - 1 do
            local bx = startX + i * step
            -- A 字钢支架
            b:Add("metal_worn", ChamferBoxGeometry(0.10, 1.18, 0.68, 0.01):Translate(bx - 1.05, 0.59, 0.0))
            b:Add("metal_worn", ChamferBoxGeometry(0.10, 1.18, 0.68, 0.01):Translate(bx + 1.05, 0.59, 0.0))
            -- 黄黑交替施工横栏板
            b:Add("vcol_gloss", ChamferBoxGeometry(2.38, 0.34, 0.12, 0.02):Translate(bx, 0.94, 0.0), { color = Color(0.96, 0.76, 0.12) })
            b:Add("vcol_matte", ChamferBoxGeometry(2.38, 0.24, 0.12, 0.02):Translate(bx, 0.54, 0.0), { color = Color(0.16, 0.18, 0.22) })
            for _, sx in ipairs({ -0.82, 0.0, 0.82 }) do
                b:Add("vcol_matte", ChamferBoxGeometry(0.32, 0.36, 0.15, 0.01):Translate(bx + sx, 0.94, 0.0), { color = Color(0.14, 0.15, 0.18) })
            end
            -- 顶部警示黄灯与路锥
            b:Add("emissive_neon_orange", SphereGeometry(0.10, 8, 6):Translate(bx, 1.24, 0.0), { castShadows = false })
            b:Add("vcol_gloss", ConeGeometry(0.20, 0.54, 10):Translate(bx - 0.95, 0.27, 0.40), { color = Color(0.98, 0.42, 0.12) })
        end
        -- 中央立式解锁提示路牌框架
        b:Add("metal_steel", CylinderGeometry(0.05, 0.055, 2.35, 8):Translate(0.0, 1.18, -0.18))
        b:Add("vcol_gloss", ChamferBoxGeometry(1.75, 0.76, 0.12, 0.02):Translate(0.0, 2.08, -0.18), { color = Color(0.18, 0.32, 0.52) })
        b:Add("emissive_neon_gold", ChamferBoxGeometry(1.62, 0.08, 0.15, 0.01):Translate(0.0, 2.48, -0.18), { castShadows = false })
    end, 389)
    return root
end

--- 建立西/东/北三处街口 3D 施工围挡（barriers_）与解锁后点亮的路灯导视组（districtLights_）
function StreetBuilderInstance:_buildDistrictBarriersAndLights()
    -- 1. 西口（x = -29.5）：视觉围挡 + 动态碰撞封口
    local westBarrier = createBarrierVisualGroup(self.barriersRoot_, "Barrier_West", Vector3(-29.5, 0.0, 0.0), 90.0, 4)
    tagInteractable(westBarrier, "barrier_west", "barrier")
    self.barriers_.west = westBarrier
    self.barrierColliders_.west = addBoxCollider(self.colliderRoot_, "Barrier_West", Vector3(-29.8, 4.5, 0.0), Vector3(1.2, 9.0, 28.0), false)

    -- 2. 东口（x = 29.5）：视觉围挡 + 动态碰撞封口
    local eastBarrier = createBarrierVisualGroup(self.barriersRoot_, "Barrier_East", Vector3(29.5, 0.0, 1.5), -90.0, 4)
    tagInteractable(eastBarrier, "barrier_east", "barrier")
    self.barriers_.east = eastBarrier
    self.barrierColliders_.east = addBoxCollider(self.colliderRoot_, "Barrier_East", Vector3(29.8, 4.5, 0.0), Vector3(1.2, 9.0, 28.0), false)

    -- 3. 北口（z = 29.5）：星云写字楼左右双通道围挡 + 动态碰撞封口
    local northBarrier = self.barriersRoot_:CreateChild("Barrier_North")
    northBarrier:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    createBarrierVisualGroup(northBarrier, "Barrier_North_Left", Vector3(-9.5, 0.0, 29.5), 180.0, 3)
    createBarrierVisualGroup(northBarrier, "Barrier_North_Right", Vector3(10.5, 0.0, 29.5), 180.0, 3)
    tagInteractable(northBarrier, "barrier_north", "barrier")
    self.barriers_.north = northBarrier
    self.barrierColliders_.north = addBoxCollider(self.colliderRoot_, "Barrier_North", Vector3(0.0, 4.5, 29.8), Vector3(36.0, 9.0, 1.2), false)

    -- 4. 解锁后点亮的外扩三区路灯与导视牌组（使用 HDR 自发光保持 7 盏点光硬预算不超标）
    local function buildDistrictLightPack(districtKey, gatePos, gateYaw, lampPositions, accentMat, secondaryMat)
        local root = self.districtLightsRoot_:CreateChild("DistrictLights_" .. districtKey)
        root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        -- 街口发光导视拱门（跨度 5.4m，高 3.9m 畅通走人，无碰撞）
        local arch = root:CreateChild("GuideArch_" .. districtKey)
        arch:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        arch.position = gatePos
        arch.rotation = Quaternion(0.0, gateYaw, 0.0)
        buildOuterProp(arch, "outer_guide_arch_" .. districtKey .. "_v1", function(b)
            for _, sx in ipairs({ -2.7, 2.7 }) do
                b:Add("metal_brushed", CylinderGeometry(0.11, 0.13, 3.9, 10):Translate(sx, 1.95, 0.0))
                b:Add(accentMat, SphereGeometry(0.18, 10, 8):Translate(sx, 4.02, 0.0), { castShadows = false })
            end
            b:Add("metal_brushed", ChamferBoxGeometry(5.8, 0.42, 0.28, 0.03):Translate(0.0, 3.78, 0.0))
            b:Add(accentMat, ChamferBoxGeometry(5.5, 0.10, 0.34, 0.01):Translate(0.0, 4.02, 0.0), { castShadows = false })
            b:Add(secondaryMat, ChamferBoxGeometry(4.6, 0.16, 0.32, 0.01):Translate(0.0, 3.68, 0.0), { castShadows = false })
        end)
        -- 区内成排点亮路灯柱
        for idx, lp in ipairs(lampPositions) do
            local lamp = root:CreateChild("OuterLamp_" .. districtKey .. "_" .. tostring(idx))
            lamp:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
            lamp.position = lp
            buildOuterProp(lamp, "outer_lamp_" .. districtKey .. "_v1", function(b)
                b:Add("granite", CylinderGeometry(0.20, 0.24, 0.22, 10):Translate(0.0, 0.11, 0.0))
                b:Add("metal_brushed", CylinderGeometry(0.055, 0.065, 3.65, 8):Translate(0.0, 2.02, 0.0))
                b:Add("metal_steel", ChamferBoxGeometry(0.68, 0.10, 0.18, 0.02):Translate(0.25, 3.84, 0.0))
                b:Add(accentMat, SphereGeometry(0.20, 10, 8):Translate(0.50, 3.70, 0.0), { castShadows = false })
            end)
        end
        root:SetDeepEnabled(false)
        self.districtLights_[districtKey] = root
    end

    buildDistrictLightPack("west", Vector3(-30.6, 0.0, 0.0), 90.0, {
        Vector3(-33.5, 0.0, -3.2),
        Vector3(-33.5, 0.0, 3.4),
        Vector3(-41.5, 0.0, -3.2),
        Vector3(-41.5, 0.0, 3.4),
    }, "emissive_warm", "emissive_neon_gold")

    buildDistrictLightPack("east", Vector3(30.6, 0.0, 1.5), -90.0, {
        Vector3(33.5, 0.0, 4.4),
        Vector3(33.5, 0.0, -2.6),
        Vector3(42.5, 0.0, 4.4),
        Vector3(42.5, 0.0, -2.6),
    }, "emissive_neon_cyan", "emissive_neon_orange")

    buildDistrictLightPack("north", Vector3(-9.5, 0.0, 30.8), 180.0, {
        Vector3(-12.2, 0.0, 34.0),
        Vector3(-2.6, 0.0, 34.0),
        Vector3(4.2, 0.0, 34.0),
        Vector3(12.2, 0.0, 34.0),
    }, "emissive_neon_cyan", "emissive_neon_gold")
    -- 北口东侧通道（星云写字楼东侧）补建对称青金导视拱门
    if self.districtLights_.north ~= nil then
        local northArchE = self.districtLights_.north:CreateChild("GuideArch_north_east")
        northArchE:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        northArchE.position = Vector3(8.0, 0.0, 30.8)
        northArchE.rotation = Quaternion(0.0, 180.0, 0.0)
        buildOuterProp(northArchE, "outer_guide_arch_north_v1", function(b)
            for _, sx in ipairs({ -2.7, 2.7 }) do
                b:Add("metal_brushed", CylinderGeometry(0.11, 0.13, 3.9, 10):Translate(sx, 1.95, 0.0))
                b:Add("emissive_neon_cyan", SphereGeometry(0.18, 10, 8):Translate(sx, 4.02, 0.0), { castShadows = false })
            end
            b:Add("metal_brushed", ChamferBoxGeometry(5.8, 0.42, 0.28, 0.03):Translate(0.0, 3.78, 0.0))
            b:Add("emissive_neon_cyan", ChamferBoxGeometry(5.5, 0.10, 0.34, 0.01):Translate(0.0, 4.02, 0.0), { castShadows = false })
            b:Add("emissive_neon_gold", ChamferBoxGeometry(4.6, 0.16, 0.32, 0.01):Translate(0.0, 3.68, 0.0), { castShadows = false })
        end)
        northArchE:SetDeepEnabled(false)
    end
end

--- 构建 2015 与 2018 年代分组道具（以及 Phase 3 扩展分组占位）
function StreetBuilderInstance:_buildEraProps()
    local g2015 = self.eraRoot_:CreateChild("Era_2015_Graduation")
    g2015:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    PropFactory.CreateWaimaiFlag(g2015, Vector3(-6.2, 0.0, 5.8), 25.0)
    PropFactory.CreateWaimaiFlag(g2015, Vector3(6.2, 0.0, -5.2), -35.0)
    -- 外移至夜市南入口西侧安全边位，远离排队客流与老陈巡逻通道，绝不穿插 NPC
    PropFactory.CreateWaimaiFlag(g2015, Vector3(-15.6, 0.0, -4.0), 180.0)
    self.eraGroups_.Era_2015_Graduation = g2015

    local g2018 = self.eraRoot_:CreateChild("Era_2018_ShortVideo")
    g2018:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    -- 路口五彩共享「彩车」排阵（黄/橙/蓝/青）
    local bikePalette = {
        { key = "yellow", color = Color(0.98, 0.80, 0.14) },
        { key = "orange", color = Color(0.98, 0.44, 0.16) },
        { key = "blue", color = Color(0.18, 0.56, 0.96) },
        { key = "cyan", color = Color(0.16, 0.84, 0.78) },
    }
    for i = 1, 4 do
        local spec = bikePalette[i]
        if spec ~= nil then
            PropFactory.CreateSharedBike(g2018, Vector3(-7.6 + (i - 1) * 0.92, 0.0, 6.4), -18.0, spec.key, spec.color)
            PropFactory.CreateSharedBike(g2018, Vector3(5.6 + (i - 1) * 0.92, 0.0, -7.8), 162.0, spec.key, spec.color)
        end
    end
    -- 摊位前 & 网红墙前手机三脚架补光灯 + 30秒抖抖探店霓虹牌（避开阿柒安全起点 (-22.2, 14.5)）
    PropFactory.CreateRingLightTripod(g2018, Vector3(-16.2, 0.0, 4.6), -110.0)
    PropFactory.CreateRingLightTripod(g2018, Vector3(-23.2, 0.0, 13.5), -45.0)
    PropFactory.AttachSignBoard(g2018, "DouArrow2018", "dou_arrow", 0.88, Vector3(-24.22, 2.08, 14.5), "+X")
    g2018:SetDeepEnabled(false)
    self.eraGroups_.Era_2018_ShortVideo = g2018

    -- Phase 3：2020 韧性年代（社区团购自提点 + 新能源充电桩 + 城市露营天幕）
    local g2020 = self.eraRoot_:CreateChild("Era_2020_Resilience")
    g2020:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    PropFactory.CreateCommunityPickupRack(g2020, Vector3(-15.2, 0.0, -4.0), 180.0)
    PropFactory.CreateCommunityPickupRack(g2020, Vector3(11.6, 0.0, 2.4), -90.0)
    PropFactory.CreateEvChargerBollard(g2020, Vector3(-6.8, 0.0, 6.4), 0.0)
    PropFactory.CreateEvChargerBollard(g2020, Vector3(-5.6, 0.0, 6.4), 0.0)
    PropFactory.CreateEvChargerBollard(g2020, Vector3(6.4, 0.0, 6.4), 180.0)
    PropFactory.CreateCampingCanopy(g2020, Vector3(-18.0, 0.0, -17.8), 22.0)
    g2020:SetDeepEnabled(false)
    self.eraGroups_.Era_2020_Resilience = g2020

    -- Phase 3：2023 AI 纪元与夜市烟火重启（AI 全息立柱 + 夜市霓虹门头 + 探店补光灯）
    local g2023 = self.eraRoot_:CreateChild("Era_2023_AI_Revival")
    g2023:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    PropFactory.CreateAiHoloPylon(g2023, Vector3(7.4, 0.0, 6.4), -35.0)
    PropFactory.CreateAiHoloPylon(g2023, Vector3(-7.2, 0.0, 6.4), 35.0)
    PropFactory.CreateNightMarketRevivalArch(g2023, Vector3(-16.0, 0.0, -5.2), 0.0)
    PropFactory.CreateRingLightTripod(g2023, Vector3(-16.2, 0.0, 4.6), -110.0)
    g2023:SetDeepEnabled(false)
    self.eraGroups_.Era_2023_AI_Revival = g2023

    -- Phase 3：2030 近未来智慧街区（无人机配送坪 + 智慧光弧门廊 + 全息智创柱）
    local g2030 = self.eraRoot_:CreateChild("Era_2030_NearFuture")
    g2030:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    PropFactory.CreateDroneDeliveryPad(g2030, Vector3(-7.4, 0.0, 6.8), 20.0)
    PropFactory.CreateDroneDeliveryPad(g2030, Vector3(7.6, 0.0, -7.2), -25.0)
    PropFactory.CreateFutureEnergyArch(g2030, Vector3(0.0, 0.0, -9.8), 0.0)
    PropFactory.CreateAiHoloPylon(g2030, Vector3(8.2, 0.0, 6.2), -40.0)
    g2030:SetDeepEnabled(false)
    self.eraGroups_.Era_2030_NearFuture = g2030

    -- Phase 3：2035 毕业 20 周年庆典纪念环与广场道旗
    local g2035 = self.eraRoot_:CreateChild("Era_2035_Anniversary")
    g2035:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    PropFactory.CreateAnniversaryCelebration(g2035, self.anchors_.monument)
    g2035:SetDeepEnabled(false)
    self.eraGroups_.Era_2035_Anniversary = g2035

    -- 时代视觉氛围物件组（SyncEraVisuals 按年份与时代基底切换：2008-2011 复古暖金 / 2015-2019 扫码灯牌 / 2020-2022 蓝白保供棚 / 2023+ AI 青蓝算力光柱）
    self:_buildEraVisualAtmosphereGroups()
end

--- 构建 4 组非同质化时代视觉氛围物件（零碰撞体，确保绝不阻挡既有路径与 Bot）
function StreetBuilderInstance:_buildEraVisualAtmosphereGroups()
    -- 1. 2008-2011 实业与草根电商前夜：偏暖复古灯箱 + 红金实业横幅立杆
    local vRetro = self.eraRoot_:CreateChild("EraVisual_2008_Retro")
    vRetro:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local retroSpots = {
        { pos = Vector3(-8.2, 0.0, -4.4), yaw = 35.0 },
        { pos = Vector3(8.6, 0.0, -4.4), yaw = -35.0 },
        { pos = Vector3(-6.2, 0.0, -24.4), yaw = 0.0 },
        { pos = Vector3(6.2, 0.0, -24.4), yaw = 0.0 },
        { pos = Vector3(-34.2, 0.0, -2.6), yaw = 90.0 },
    }
    for idx, sp in ipairs(retroSpots) do
        local box = vRetro:CreateChild("RetroLightbox_" .. tostring(idx))
        box:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        box.position = sp.pos
        box.rotation = Quaternion(0.0, sp.yaw, 0.0)
        buildOuterProp(box, "era_visual_retro_lightbox_v1", function(b)
            b:Add("granite", ChamferBoxGeometry(0.56, 0.18, 0.44, 0.02):Translate(0.0, 0.09, 0.0))
            b:Add("metal_worn", CylinderGeometry(0.045, 0.05, 2.35, 8):Translate(0.0, 1.32, 0.0))
            -- 复古暖金灯箱 + 红底金边实业竖幅
            b:Add("vcol_gloss", ChamferBoxGeometry(0.96, 1.18, 0.22, 0.03):Translate(0.0, 2.02, 0.0), { color = Color(0.76, 0.18, 0.16) })
            b:Add("emissive_warm", ChamferBoxGeometry(0.80, 0.96, 0.25, 0.01):Translate(0.0, 2.02, 0.0), { castShadows = false })
            b:Add("emissive_neon_gold", ChamferBoxGeometry(1.04, 0.08, 0.26, 0.01):Translate(0.0, 2.64, 0.0), { castShadows = false })
        end)
    end
    vRetro:SetDeepEnabled(false)
    self.eraVisualGroups_.retro_2008 = vRetro

    -- 2. 2015-2019 移动支付与双创浪潮：街角发光扫码支付灯牌立柱
    local vQr = self.eraRoot_:CreateChild("EraVisual_2015_Qr")
    vQr:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local qrSpots = {
        { pos = Vector3(-8.2, 0.0, -4.4), yaw = 40.0 },
        { pos = Vector3(8.6, 0.0, -4.4), yaw = -40.0 },
        { pos = Vector3(11.6, 0.0, -1.2), yaw = -75.0 },
    }
    for idx, sp in ipairs(qrSpots) do
        local qr = vQr:CreateChild("QrLightTotem_" .. tostring(idx))
        qr:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        qr.position = sp.pos
        qr.rotation = Quaternion(0.0, sp.yaw, 0.0)
        buildOuterProp(qr, "era_visual_qr_totem_v1", function(b)
            b:Add("metal_brushed", CylinderGeometry(0.24, 0.28, 0.14, 12):Translate(0.0, 0.07, 0.0))
            b:Add("metal_steel", CylinderGeometry(0.04, 0.045, 1.48, 8):Translate(0.0, 0.86, 0.0))
            b:Add("vcol_gloss", ChamferBoxGeometry(0.74, 0.96, 0.12, 0.02):Translate(0.0, 1.92, 0.0), { color = Color(0.14, 0.62, 0.42) })
            b:Add("emissive_green", ChamferBoxGeometry(0.78, 0.06, 0.15, 0.01):Translate(0.0, 2.42, 0.0), { castShadows = false })
            b:Add("emissive_neon_orange", ChamferBoxGeometry(0.78, 0.06, 0.15, 0.01):Translate(0.0, 1.42, 0.0), { castShadows = false })
        end)
        PropFactory.AttachSignBoard(qr, "QrFaceF", "qr_stand", 0.78, Vector3(0.0, 1.92, -0.075), "-Z")
        PropFactory.AttachSignBoard(qr, "QrFaceB", "qr_stand", 0.78, Vector3(0.0, 1.92, 0.075), "+Z")
    end
    vQr:SetDeepEnabled(false)
    self.eraVisualGroups_.qr_2015 = vQr

    -- 3. 2020-2022 韧性年代：便民保供蓝白棚（位于广场草坪外沿与西区，不占主干道）
    local vRes = self.eraRoot_:CreateChild("EraVisual_2020_Resilience")
    vRes:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local tentSpots = {
        { pos = Vector3(15.2, 0.0, -15.8), yaw = -20.0 },
        { pos = Vector3(-22.2, 0.0, -14.2), yaw = 25.0 },
        { pos = Vector3(-34.6, 0.0, 2.8), yaw = 0.0 },
    }
    for idx, sp in ipairs(tentSpots) do
        local tent = vRes:CreateChild("SupplyTent2020_" .. tostring(idx))
        tent:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        tent.position = sp.pos
        tent.rotation = Quaternion(0.0, sp.yaw, 0.0)
        buildOuterProp(tent, "era_visual_supply_tent_2020_v1", function(b)
            for _, sx in ipairs({ -1.35, 1.35 }) do
                for _, sz in ipairs({ -1.15, 1.15 }) do
                    b:Add("metal_steel", CylinderGeometry(0.032, 0.035, 2.25, 8):Translate(sx, 1.125, sz))
                end
            end
            -- 标志性蓝白相间便民保供尖顶棚
            b:Add("tarp_blue", ChamferBoxGeometry(3.05, 0.20, 2.65, 0.03):Translate(0.0, 2.30, 0.0))
            b:Add("plaster", ChamferBoxGeometry(2.85, 0.14, 2.45, 0.02):Translate(0.0, 2.48, 0.0))
            b:Add("tarp_blue", ConeGeometry(1.45, 0.58, 4):ApplyQuaternion(Quaternion(0.0, 45.0, 0.0)):Translate(0.0, 2.82, 0.0))
            b:Add("emissive_window_cool", ChamferBoxGeometry(2.60, 0.06, 0.06, 0.01):Translate(0.0, 2.16, 1.24), { castShadows = false })
            b:Add("wood", ChamferBoxGeometry(1.85, 0.78, 0.72, 0.02):Translate(0.0, 0.39, -0.35))
        end)
    end
    vRes:SetDeepEnabled(false)
    self.eraVisualGroups_.resilience_2020 = vRes

    -- 4. 2023+ AI 纪元：霓虹青蓝 AI 算力光柱阵
    local vAi = self.eraRoot_:CreateChild("EraVisual_2023_Ai")
    vAi:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local pillarSpots = {
        Vector3(-8.4, 0.0, 8.8),
        Vector3(8.6, 0.0, 8.8),
        Vector3(-10.8, 0.0, 19.6),
        Vector3(10.5, 0.0, 34.5),
        Vector3(33.5, 0.0, 3.2),
    }
    for idx, p in ipairs(pillarSpots) do
        local col = vAi:CreateChild("AiComputeBeam_" .. tostring(idx))
        col:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
        col.position = p
        buildOuterProp(col, "era_visual_ai_beam_2023_v1", function(b)
            b:Add("granite", CylinderGeometry(0.46, 0.54, 0.18, 12):Translate(0.0, 0.09, 0.0))
            b:Add("metal_brushed", CylinderGeometry(0.24, 0.30, 0.55, 12):Translate(0.0, 0.44, 0.0))
            b:Add("emissive_neon_cyan", CylinderGeometry(0.14, 0.16, 4.10, 14):Translate(0.0, 2.75, 0.0), { castShadows = false })
            b:Add("emissive_window_cool", TorusGeometry(0.42, 0.045, 8, 20):Translate(0.0, 2.40, 0.0), { castShadows = false })
            b:Add("emissive_neon_cyan", TorusGeometry(0.52, 0.05, 8, 20):Translate(0.0, 4.65, 0.0), { castShadows = false })
            b:Add("emissive_neon_gold", OctahedronGeometry(0.22, 0):Translate(0.0, 5.15, 0.0), { castShadows = false })
        end)
    end
    vAi:SetDeepEnabled(false)
    self.eraVisualGroups_.ai_2023 = vAi
end

--- 构建 6 大篇章完全独立的 3D 舞台组（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
--- 所有节点均打 NoStaticMerge 且零新增阻塞碰撞体，通过 SwitchChapterEnvironment(year) 一帧热切换！
function StreetBuilderInstance:_buildChapterStages()
    local archPos = self.anchors_.south_gate_arch or Vector3(0.0, 0.0, -27.0)
    local monumentPos = self.anchors_.monument or Vector3(-9.5, 0.0, -12.5)

    -- 16 处环绕天际线槽位（原 12 处外圈 + 4 处南门背后远景，无论朝哪个方向看都彻底换天际线！）
    local skylineSpecs = {
        { key = "w1", pos = Vector3(-54.5, 0.0, -10.0), size = Vector3(7.5, 12.0, 13.0), warm = true },
        { key = "w2", pos = Vector3(-54.5, 0.0, 8.0), size = Vector3(7.5, 14.5, 13.0), warm = true },
        { key = "w3", pos = Vector3(-38.0, 0.0, 23.0), size = Vector3(10.0, 13.0, 10.0), warm = true },
        { key = "w4", pos = Vector3(-38.0, 0.0, -23.0), size = Vector3(10.0, 11.5, 10.0), warm = true },
        { key = "e1", pos = Vector3(54.5, 0.0, -10.0), size = Vector3(7.5, 13.5, 13.0), warm = false },
        { key = "e2", pos = Vector3(54.5, 0.0, 8.0), size = Vector3(7.5, 16.0, 13.0), warm = false },
        { key = "e3", pos = Vector3(38.0, 0.0, 24.0), size = Vector3(10.0, 14.0, 10.0), warm = false },
        { key = "e4", pos = Vector3(38.0, 0.0, -23.0), size = Vector3(10.0, 12.5, 10.0), warm = true },
        { key = "n1", pos = Vector3(-26.5, 0.0, 38.5), size = Vector3(11.0, 15.0, 10.0), warm = false },
        { key = "n2", pos = Vector3(26.5, 0.0, 38.5), size = Vector3(11.0, 17.5, 10.0), warm = false },
        { key = "n_far1", pos = Vector3(-14.0, 0.0, 54.5), size = Vector3(12.0, 20.0, 7.5), warm = false },
        { key = "n_far2", pos = Vector3(14.0, 0.0, 54.5), size = Vector3(12.0, 22.0, 7.5), warm = false },
        -- 南门背后 4 栋远景地标楼（位于 z=-38.5..-39.5 墙外，南向展示机位核心视觉背景！）
        { key = "s1", pos = Vector3(-22.0, 0.0, -38.5), size = Vector3(10.5, 13.5, 8.5), warm = true },
        { key = "s2", pos = Vector3(-9.5, 0.0, -39.5), size = Vector3(9.5, 15.0, 8.0), warm = true },
        { key = "s3", pos = Vector3(9.5, 0.0, -39.5), size = Vector3(9.5, 14.5, 8.0), warm = true },
        { key = "s4", pos = Vector3(22.0, 0.0, -38.5), size = Vector3(10.5, 13.0, 8.5), warm = true },
    }

    local lampSpots = {
        { pos = Vector3(-12.5, 0.0, 1.5), yaw = -90.0 },
        { pos = Vector3(-12.5, 0.0, 9.5), yaw = -90.0 },
        { pos = Vector3(10.5, 0.0, -5.5), yaw = 90.0 },
        { pos = Vector3(10.5, 0.0, 8.0), yaw = 90.0 },
        { pos = Vector3(-7.5, 0.0, -16.0), yaw = 90.0 },
        { pos = Vector3(7.5, 0.0, -16.0), yaw = -90.0 },
    }

    -- ========================================================================
    -- 篇章 1：2015《大学城南门烟火夜市》
    -- 保留经典红砖南门、毕业行李箱、绿荫梧桐、暖黄路灯与高空烟火串灯
    -- ========================================================================
    local s2015 = self.chapterStagesRoot_:CreateChild("ChapterStage_2015_CampusNightMarket")
    s2015:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    PropFactory.CreateLuggageCluster(s2015, Vector3(-3.5, 0.0, -22.5), 18.0)
    PropFactory.CreateLuggageCluster(s2015, Vector3(3.5, 0.0, -22.5), -24.0)
    for _, tx in ipairs({ -22.0, -14.0, 14.0, 22.0 }) do
        PropFactory.CreateStreetTree(s2015, Vector3(tx, 0.0, -24.5), 1.05)
    end
    PropFactory.CreateStreetTree(s2015, Vector3(-25.0, 0.0, -14.0), 0.95)
    PropFactory.CreateStreetTree(s2015, Vector3(25.0, 0.0, -14.0), 0.95)
    for _, lp in ipairs(lampSpots) do
        PropFactory.CreateStreetLamp(s2015, lp.pos, lp.yaw)
    end
    PropFactory.CreateNightMarketStringLights(s2015)
    for idx, sk in ipairs(skylineSpecs) do
        if idx >= 13 then
            PropFactory.CreateCampusDormBackdrop(s2015, sk.pos, sk.size, sk.key)
        else
            PropFactory.CreateBackdropBuilding(s2015, sk.pos, sk.size, sk.key, sk.warm)
        end
    end
    self.chapterStages_[2015] = s2015

    -- ========================================================================
    -- 篇章 2：2018《繁华霓虹网红商业步行街》
    -- 隐藏红砖南门！切换双柱潮流霓虹大门、暗色商业地砖+流光灯带、广告灯柱与玻璃快闪旗舰店
    -- ========================================================================
    local s2018 = self.chapterStagesRoot_:CreateChild("ChapterStage_2018_NeonCommercial")
    s2018:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    addChapterGroundSlab(s2018, "Ch2018_GroundAll", 0.0, 0.0, 59.6, 59.6, 0.026, "ch_2018_ground", 2.6)
    addChapterGroundSlab(s2018, "Ch2018_PlazaMain", 0.0, -19.5, 24.0, 19.0, 0.029, "ch_2018_plaza_tile", 2.0)
    addChapterGroundSlab(s2018, "Ch2018_NightLane", -19.5, 3.0, 18.8, 25.8, 0.029, "ch_2018_plaza_tile", 2.0)
    addChapterGroundSlab(s2018, "Ch2018_StartupLane", 19.5, 3.0, 18.8, 25.8, 0.029, "ch_2018_plaza_tile", 2.0)
    local neonGate = PropFactory.CreateNeonCommercialGate(s2018, archPos)
    tagInteractable(neonGate, "landmark:south_gate", "landmark")
    PropFactory.CreateNeonStreetArchAndStrips(s2018)
    -- 8 根潮流霓虹广告灯柱替代旧路灯与校园树
    local neonPylonSpecs = {
        { pos = Vector3(-7.5, 0.0, -16.0), yaw = 90.0, accent = "pink" },
        { pos = Vector3(7.5, 0.0, -16.0), yaw = -90.0, accent = "cyan" },
        { pos = Vector3(-12.8, 0.0, -23.8), yaw = 40.0, accent = "gold" },
        { pos = Vector3(12.8, 0.0, -23.8), yaw = -40.0, accent = "pink" },
        { pos = Vector3(-12.5, 0.0, 1.5), yaw = -90.0, accent = "cyan" },
        { pos = Vector3(-12.5, 0.0, 9.5), yaw = -90.0, accent = "pink" },
        { pos = Vector3(10.5, 0.0, -5.5), yaw = 90.0, accent = "gold" },
        { pos = Vector3(10.5, 0.0, 8.0), yaw = 90.0, accent = "cyan" },
    }
    for _, np in ipairs(neonPylonSpecs) do
        PropFactory.CreateNeonAdPylon(s2018, np.pos, np.yaw, np.accent)
    end
    -- 4 座玻璃幕墙潮流快闪旗舰店（位于非通道广场外沿，零阻塞）
    PropFactory.CreatePopupFlagshipFacade(s2018, Vector3(-20.5, 0.0, -24.5), 18.0)
    PropFactory.CreatePopupFlagshipFacade(s2018, Vector3(20.5, 0.0, -24.5), -18.0)
    PropFactory.CreatePopupFlagshipFacade(s2018, Vector3(24.5, 0.0, -14.2), -90.0)
    PropFactory.CreatePopupFlagshipFacade(s2018, Vector3(-24.8, 0.0, -14.2), 90.0)
    -- 广场入口两侧网红直播环形补光灯架 + 2018 篇章专属网红直播爆单台（零碰撞）
    PropFactory.CreateRingLightTripod(s2018, Vector3(-6.4, 0.0, -22.2), 145.0)
    PropFactory.CreateRingLightTripod(s2018, Vector3(6.4, 0.0, -22.2), -145.0)
    local st2018Pos = self.anchors_.era_station_2018 or Vector3(-6.4, 0.0, -20.5)
    local st2018 = PropFactory.CreateEraStation2018LiveDesk(s2018, st2018Pos, 25.0)
    tagInteractable(st2018, "era_station_2018", "era_station")
    for idx, sk in ipairs(skylineSpecs) do
        local tallSize = Vector3(sk.size.x, sk.size.y * 1.18, sk.size.z)
        PropFactory.CreateNeonCommercialTower(s2018, sk.pos, tallSize, sk.key, idx)
    end
    s2018:SetDeepEnabled(false)
    self.chapterStages_[2018] = s2018

    -- ========================================================================
    -- 篇章 3：2020《细雨老小区保供街角》
    -- 隐藏红砖门与商业街！湿润反光深色沥青、灰白斑驳老楼（零星暖窗）、蓝顶保供帐篷与蔬菜箱堆
    -- ========================================================================
    local s2020 = self.chapterStagesRoot_:CreateChild("ChapterStage_2020_RainySupply")
    s2020:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    addChapterGroundSlab(s2020, "Ch2020_WetAsphaltAll", 0.0, 0.0, 59.6, 59.6, 0.026, "ch_2020_wet_asphalt", 2.8)
    addChapterGroundSlab(s2020, "Ch2020_WetWalkB", -19.5, 3.0, 18.6, 25.6, 0.029, "ch_2020_wet_sidewalk", 2.2)
    addChapterGroundSlab(s2020, "Ch2020_WetWalkC", 19.5, 3.0, 18.6, 25.6, 0.029, "ch_2020_wet_sidewalk", 2.2)
    local cpGate = PropFactory.CreateCheckpointGate(s2020, archPos)
    tagInteractable(cpGate, "landmark:south_gate", "landmark")
    -- 5 顶醒目蓝色/暖橙应急保供帐篷（内挂孤独暖光灯泡，避开 EraVisual 既有位置零重叠）
    PropFactory.CreateEmergencySupplyTent(s2020, Vector3(-16.2, 0.0, -23.4), 12.0, false)
    PropFactory.CreateEmergencySupplyTent(s2020, Vector3(16.2, 0.0, -23.4), -12.0, false)
    PropFactory.CreateEmergencySupplyTent(s2020, Vector3(8.8, 0.0, -13.6), -35.0, true)
    PropFactory.CreateEmergencySupplyTent(s2020, Vector3(-23.5, 0.0, -9.8), 85.0, false)
    PropFactory.CreateEmergencySupplyTent(s2020, Vector3(-8.5, 0.0, 10.2), 145.0, false)
    -- 6 堆整齐码放的红绿社区蔬菜周转箱
    PropFactory.CreateVeggieCrateStack(s2020, Vector3(-12.6, 0.0, -23.6), 15.0)
    PropFactory.CreateVeggieCrateStack(s2020, Vector3(12.6, 0.0, -23.6), -15.0)
    PropFactory.CreateVeggieCrateStack(s2020, Vector3(-6.8, 0.0, -24.0), 8.0)
    PropFactory.CreateVeggieCrateStack(s2020, Vector3(6.8, 0.0, -24.0), -8.0)
    PropFactory.CreateVeggieCrateStack(s2020, Vector3(-22.2, 0.0, -5.2), 90.0)
    PropFactory.CreateVeggieCrateStack(s2020, Vector3(8.8, 0.0, -10.8), -90.0)
    -- 4 组黄黑社区隔离护栏与防疫公告 stand + 2020 篇章专属蓝棚社区保供打包台（零碰撞）
    PropFactory.CreateQuarantineBarrierSet(s2020, Vector3(-10.2, 0.0, -23.5), 10.0)
    PropFactory.CreateQuarantineBarrierSet(s2020, Vector3(10.2, 0.0, -23.5), -10.0)
    PropFactory.CreateQuarantineBarrierSet(s2020, Vector3(-8.4, 0.0, -8.6), 35.0)
    PropFactory.CreateQuarantineBarrierSet(s2020, Vector3(8.4, 0.0, -8.6), -35.0)
    local st2020Pos = self.anchors_.era_station_2020 or Vector3(7.2, 0.0, -13.6)
    local st2020 = PropFactory.CreateEraStation2020SupplyBench(s2020, st2020Pos, -35.0)
    tagInteractable(st2020, "era_station_2020", "era_station")
    -- 老小区路灯
    for _, lp in ipairs(lampSpots) do
        PropFactory.CreateStreetLamp(s2020, lp.pos, lp.yaw)
    end
    -- 近景老小区侧翼灰白居民楼 + 16 栋外圈零星暖窗老居民楼
    PropFactory.CreateOldResidentialFacade(s2020, Vector3(-24.8, 0.0, -22.5), Vector3(6.5, 13.5, 9.0), "near_w", 21)
    PropFactory.CreateOldResidentialFacade(s2020, Vector3(24.8, 0.0, -22.5), Vector3(6.5, 14.0, 9.0), "near_e", 22)
    for idx, sk in ipairs(skylineSpecs) do
        local aptPos = sk.pos
        if idx >= 13 then
            aptPos = Vector3(sk.pos.x, 0.0, sk.pos.z + 2.2)
        end
        PropFactory.CreateOldResidentialFacade(s2020, aptPos, sk.size, sk.key, idx)
    end
    s2020:SetDeepEnabled(false)
    self.chapterStages_[2020] = s2020

    -- ========================================================================
    -- 篇章 4：2023《科技园玻璃幕墙算力中庭》
    -- 暗色镜面科技大理石地面、冰青全息算力矩阵立柱、高空玻璃钢构连廊与玻璃幕墙写字楼
    -- ========================================================================
    local s2023 = self.chapterStagesRoot_:CreateChild("ChapterStage_2023_TechParkAtrium")
    s2023:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    addChapterGroundSlab(s2023, "Ch2023_TechMarbleAll", 0.0, 0.0, 59.6, 59.6, 0.026, "ch_2023_tech_marble", 2.4)
    addChapterGroundSlab(s2023, "Ch2023_TechAxis", 0.0, -5.0, 12.0, 48.0, 0.029, "ch_2023_tech_walk", 2.0)
    addChapterGroundSlab(s2023, "Ch2023_TechEast", 19.5, 3.0, 18.6, 25.6, 0.029, "ch_2023_tech_walk", 2.0)
    -- 冰青地面中庭几何电路导引条（贴地 y=0.034m）
    local gridNode23 = s2023:CreateChild("Ch2023_FloorGridLines")
    gridNode23:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildOuterProp(gridNode23, "ch2023_floor_grid_v1", function(b)
        for _, gx in ipairs({ -5.8, -3.4, 3.4, 5.8 }) do
            b:Add("emissive_neon_cyan", BoxGeometry(0.10, 0.012, 44.0):Translate(gx, 0.034, -5.0), { castShadows = false })
        end
        for _, gz in ipairs({ -22.0, -14.0, -6.0, 6.0, 14.0 }) do
            b:Add("emissive_neon_cyan", BoxGeometry(11.6, 0.012, 0.10):Translate(0.0, 0.034, gz), { castShadows = false })
        end
    end)
    local techGate = PropFactory.CreateTechAtriumGate(s2023, archPos)
    tagInteractable(techGate, "landmark:south_gate", "landmark")
    -- 2 座跨街高空玻璃钢构空中连廊（净空 6.4m+，零地面碰撞，瞬间确立科技园中庭纵深！）
    PropFactory.CreateTechSkybridge(s2023, Vector3(0.0, 0.0, -17.5), 24.0, 6.4)
    PropFactory.CreateTechSkybridge(s2023, Vector3(0.0, 0.0, 10.5), 22.0, 6.6)
    -- 8 根冰青全息算力矩阵立柱
    local matrixSpots = {
        { pos = Vector3(-7.5, 0.0, -16.0), yaw = 0.0 },
        { pos = Vector3(7.5, 0.0, -16.0), yaw = 0.0 },
        { pos = Vector3(-13.5, 0.0, -23.8), yaw = 20.0 },
        { pos = Vector3(13.5, 0.0, -23.8), yaw = -20.0 },
        { pos = Vector3(-12.5, 0.0, 1.5), yaw = 0.0 },
        { pos = Vector3(-12.5, 0.0, 9.5), yaw = 0.0 },
        { pos = Vector3(10.5, 0.0, -5.5), yaw = 0.0 },
        { pos = Vector3(10.5, 0.0, 8.0), yaw = 0.0 },
    }
    for _, mp in ipairs(matrixSpots) do
        PropFactory.CreateComputeMatrixPillar(s2023, mp.pos, mp.yaw)
    end
    -- 2 处极简工业风科技咖啡岛 / 共享办公舱 + 2023 篇章专属灵犀 AI 智能体排单终端（零碰撞）
    PropFactory.CreateMinimalCoffeeIsland(s2023, Vector3(16.8, 0.0, -15.5), -25.0)
    PropFactory.CreateMinimalCoffeeIsland(s2023, Vector3(-22.8, 0.0, -14.2), 28.0)
    local st2023Pos = self.anchors_.era_station_2023 or Vector3(6.2, 0.0, -12.6)
    local st2023 = PropFactory.CreateEraStation2023AiTerminal(s2023, st2023Pos, -30.0)
    tagInteractable(st2023, "era_station_2023", "era_station")
    -- 近景中庭双侧玻璃幕墙大楼 + 16 栋高耸科技园玻璃大厦
    PropFactory.CreateGlassSkyscraperFacade(s2023, Vector3(-24.8, 0.0, -22.5), Vector3(7.0, 17.5, 9.5), "atrium_w")
    PropFactory.CreateGlassSkyscraperFacade(s2023, Vector3(24.8, 0.0, -22.5), Vector3(7.0, 18.5, 9.5), "atrium_e")
    for _, sk in ipairs(skylineSpecs) do
        local tallSize = Vector3(sk.size.x, sk.size.y * 1.32, sk.size.z)
        PropFactory.CreateGlassSkyscraperFacade(s2023, sk.pos, tallSize, sk.key)
    end
    s2023:SetDeepEnabled(false)
    self.chapterStages_[2023] = s2023

    -- ========================================================================
    -- 篇章 5：2030《近未来智慧生态连廊》
    -- 珠光白流线未来建筑、垂直立体绿植柱、低空悬停无人机航道 + 玻璃护栏「2015 老铁车纪念角」
    -- ========================================================================
    local s2030 = self.chapterStagesRoot_:CreateChild("ChapterStage_2030_EcoFuture")
    s2030:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    addChapterGroundSlab(s2030, "Ch2030_FutureGroundAll", 0.0, 0.0, 59.6, 59.6, 0.026, "ch_2030_ground", 2.8)
    addChapterGroundSlab(s2030, "Ch2030_EcoLawnW", -20.5, -19.5, 16.5, 18.5, 0.029, "ch_2030_eco_lawn", 2.5)
    addChapterGroundSlab(s2030, "Ch2030_EcoLawnE", 20.5, -19.5, 16.5, 18.5, 0.029, "ch_2030_eco_lawn", 2.5)
    -- 洁白地面青金智慧导引光槽（贴地 y=0.034m）
    local laneNode30 = s2030:CreateChild("Ch2030_SmartLaneLines")
    laneNode30:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    buildOuterProp(laneNode30, "ch2030_smart_lane_v1", function(b)
        for _, lx in ipairs({ -3.6, 3.6 }) do
            b:Add("emissive_neon_cyan", BoxGeometry(0.12, 0.012, 44.0):Translate(lx, 0.034, -4.5), { castShadows = false })
        end
        b:Add("emissive_neon_gold", TorusGeometry(4.2, 0.055, 6, 36):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):Translate(0.0, 0.036, 0.0), { castShadows = false })
    end)
    local ecoArch = PropFactory.CreateEcoFutureArch(s2030, archPos)
    tagInteractable(ecoArch, "landmark:south_gate", "landmark")
    PropFactory.CreateSkyDroneLane(s2030, 6.85)
    -- 情感点睛核心：玻璃护栏「2015 青春纪念角」+ 2030 篇章专属时光明信片台（零碰撞！）
    PropFactory.CreateMemoryCartEnclosure(s2030, Vector3(6.8, 0.0, -21.6), -26.0)
    local st2030Pos = self.anchors_.era_station_2030 or Vector3(5.4, 0.0, -20.2)
    local st2030 = PropFactory.CreateEraStation2030MemoryKiosk(s2030, st2030Pos, -26.0)
    tagInteractable(st2030, "era_station_2030", "era_station")
    -- 8 根垂直立体绿植生态柱（南广场前排外扩至 ±12.6m，彻底打开纪念角与生态拱门视野走廊！）
    local ecoPillarSpots = {
        Vector3(-12.6, 0.0, -15.2),
        Vector3(12.6, 0.0, -15.2),
        Vector3(-13.5, 0.0, -23.8),
        Vector3(13.5, 0.0, -23.8),
        Vector3(-21.5, 0.0, -23.8),
        Vector3(21.5, 0.0, -23.8),
        Vector3(-12.5, 0.0, 1.5),
        Vector3(10.5, 0.0, -5.5),
    }
    for _, ep in ipairs(ecoPillarSpots) do
        PropFactory.CreateEcoGreenPillar(s2030, ep, 0.0)
    end
    -- 4 座全息智慧导视塔
    PropFactory.CreateHoloWayfinderTower(s2030, Vector3(-16.5, 0.0, -15.5), 25.0)
    PropFactory.CreateHoloWayfinderTower(s2030, Vector3(16.5, 0.0, -13.5), -35.0)
    PropFactory.CreateHoloWayfinderTower(s2030, Vector3(-12.5, 0.0, 9.5), -90.0)
    PropFactory.CreateHoloWayfinderTower(s2030, Vector3(10.5, 0.0, 8.0), 90.0)
    for _, sk in ipairs(skylineSpecs) do
        local tallSize = Vector3(sk.size.x, sk.size.y * 1.24, sk.size.z)
        PropFactory.CreateEcoFutureTower(s2030, sk.pos, tallSize, sk.key)
    end
    s2030:SetDeepEnabled(false)
    self.chapterStages_[2030] = s2030

    -- ========================================================================
    -- 篇章 6：2035《晨曦南门纪念公园》
    -- 圆满闭环！修复焕新的经典红砖南门拱门回归 + 金色秋日银杏与花树林荫道 + 白色大理石时光广场 + 暖木长椅
    -- ========================================================================
    local s2035 = self.chapterStagesRoot_:CreateChild("ChapterStage_2035_SunriseMemorialPark")
    s2035:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    addChapterGroundSlab(s2035, "Ch2035_ParkStoneAll", 0.0, 0.0, 59.6, 59.6, 0.026, "ch_2035_golden_park", 2.4)
    addChapterGroundSlab(s2035, "Ch2035_ParkLawnW", -20.5, -19.5, 17.5, 19.0, 0.029, "ch_2035_park_lawn", 2.8)
    addChapterGroundSlab(s2035, "Ch2035_ParkLawnE", 20.5, -19.5, 17.5, 19.0, 0.029, "ch_2035_park_lawn", 2.8)
    PropFactory.CreateSunriseParkArchDecor(s2035, archPos, monumentPos)
    -- 14 棵秋日金色银杏与淡粉花树构成的晨曦林荫大道
    local parkTrees = {
        { pos = Vector3(-22.0, 0.0, -24.5), s = 1.18, blossom = false },
        { pos = Vector3(-14.5, 0.0, -24.5), s = 1.12, blossom = true },
        { pos = Vector3(-10.2, 0.0, -24.8), s = 1.04, blossom = false },
        { pos = Vector3(10.2, 0.0, -24.8), s = 1.06, blossom = false },
        { pos = Vector3(14.5, 0.0, -24.5), s = 1.14, blossom = true },
        { pos = Vector3(22.0, 0.0, -24.5), s = 1.18, blossom = false },
        { pos = Vector3(-24.8, 0.0, -14.0), s = 1.10, blossom = false },
        { pos = Vector3(24.8, 0.0, -14.0), s = 1.10, blossom = true },
        { pos = Vector3(-11.8, 0.0, -15.6), s = 0.96, blossom = false },
        { pos = Vector3(11.8, 0.0, -15.6), s = 0.98, blossom = false },
        { pos = Vector3(-12.5, 0.0, 1.5), s = 0.95, blossom = true },
        { pos = Vector3(-12.5, 0.0, 9.5), s = 0.95, blossom = false },
        { pos = Vector3(10.5, 0.0, -5.5), s = 0.98, blossom = false },
        { pos = Vector3(10.5, 0.0, 8.0), s = 0.96, blossom = true },
    }
    for _, pt in ipairs(parkTrees) do
        PropFactory.CreateGoldenGinkgoTree(s2035, pt.pos, pt.s, pt.blossom)
    end
    -- 6 张暖木公园长椅 + 低矮晨曦花园灯柱（安全避让所有主干道与周年庆道旗）
    PropFactory.CreateParkWoodBench(s2035, Vector3(-8.4, 0.0, -19.5), 90.0)
    PropFactory.CreateParkWoodBench(s2035, Vector3(8.4, 0.0, -19.5), -90.0)
    PropFactory.CreateParkWoodBench(s2035, Vector3(-16.5, 0.0, -21.2), 20.0)
    PropFactory.CreateParkWoodBench(s2035, Vector3(16.5, 0.0, -21.2), -20.0)
    PropFactory.CreateParkWoodBench(s2035, Vector3(8.4, 0.0, -12.5), -90.0)
    PropFactory.CreateParkWoodBench(s2035, Vector3(14.8, 0.0, -13.5), -140.0)
    for _, sk in ipairs(skylineSpecs) do
        PropFactory.CreateSunriseParkTower(s2035, sk.pos, sk.size, sk.key)
    end
    s2035:SetDeepEnabled(false)
    self.chapterStages_[2035] = s2035
end

--- 独立切换 6 大篇章 3D 环境舞台（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
--- 2015 与 2035 展示经典红砖南门；2018/2020/2023/2030 自动隐藏红砖南门并切入各自专属街区地标、地表与天际线！
---@param year integer|nil
---@return integer activeBucket
function StreetBuilderInstance:SwitchChapterEnvironment(year)
    local y = math.floor(tonumber(year) or 2015)
    local bucket = 2015
    if y >= 2035 then
        bucket = 2035
    elseif y >= 2030 then
        bucket = 2030
    elseif y >= 2023 then
        bucket = 2023
    elseif y >= 2020 then
        bucket = 2020
    elseif y >= 2018 then
        bucket = 2018
    end
    self.currentChapterBucket_ = bucket

    for k, stageNode in pairs(self.chapterStages_) do
        if stageNode ~= nil then
            stageNode:SetDeepEnabled(k == bucket)
        end
    end

    -- 仅 2015（毕业起点）与 2035（廿载重逢）展示经典红砖南门拱门，其余 4 个篇章完整替换为各自专属时代地标！
    local showClassicArch = (bucket == 2015 or bucket == 2035)
    if self.southGateArchNode_ ~= nil then
        self.southGateArchNode_:SetDeepEnabled(showClassicArch)
    end
    if type(self.archBanners_) == "table" then
        for yr, bn in pairs(self.archBanners_) do
            bn:SetDeepEnabled(showClassicArch and (yr == bucket))
        end
    end
    return bucket
end

--- 获取当前激活的 6 大篇章环境年份槽位 (2015 / 2018 / 2020 / 2023 / 2030 / 2035)
---@return integer
function StreetBuilderInstance:GetCurrentChapterBucket()
    return self.currentChapterBucket_ or 2015
end

--- 切换核心 60m×60m 烟火街区聚焦模式（Sprint 2 Kill List：隐藏外扩三区高调发光诱饵拱门，把动线聚回南门核心区，同时保留解锁状态与碰撞）
---@param enabled boolean
function StreetBuilderInstance:SetCoreDistrictFocusMode(enabled)
    self.coreDistrictFocus_ = (enabled ~= false)
    for _, key in ipairs({ "west", "east", "north" }) do
        local lightPack = self.districtLights_[key]
        if lightPack ~= nil then
            lightPack:SetDeepEnabled((self.unlockedDistricts_[key] == true) and (not self.coreDistrictFocus_))
        end
    end
end

--- 动态开关外扩 3 区施工围挡与对应街区路灯导视牌
---@param unlockedTable table|nil { west?: boolean, east?: boolean, north?: boolean }
function StreetBuilderInstance:SyncDistrictUnlocks(unlockedTable)
    local src = type(unlockedTable) == "table" and unlockedTable or {}
    if type(src.world) == "table" and type(src.world.unlocked_districts) == "table" then
        src = src.world.unlocked_districts
    end
    for _, key in ipairs({ "west", "east", "north" }) do
        local isOpen = (src[key] == true)
        self.unlockedDistricts_[key] = isOpen
        local barrier = self.barriers_[key]
        if barrier ~= nil then
            barrier:SetDeepEnabled(not isOpen)
        end
        local col = self.barrierColliders_[key]
        if col ~= nil then
            col:SetDeepEnabled(not isOpen)
        end
        local lightPack = self.districtLights_[key]
        if lightPack ~= nil then
            -- 核心街区聚焦模式下保持外扩三区诱饵灯拱关闭，避免分散玩家离开 60m×60m 南门主舞台
            lightPack:SetDeepEnabled(isOpen and (not self.coreDistrictFocus_))
        end
    end
end

--- 获取当前外扩三区解锁状态副本
---@return { west: boolean, east: boolean, north: boolean }
function StreetBuilderInstance:GetUnlockedDistricts()
    return {
        west = self.unlockedDistricts_.west == true,
        east = self.unlockedDistricts_.east == true,
        north = self.unlockedDistricts_.north == true,
    }
end

--- 内部：根据年份与可选时代基底切换 4 组时代视觉氛围物件
---@param y integer|nil
---@param arch string
function StreetBuilderInstance:_applyEraVisuals(y, arch)
    local activeKey = "qr_2015"
    if y ~= nil then
        if y <= 2011 then
            activeKey = "retro_2008"
        elseif y <= 2019 then
            activeKey = "qr_2015"
        elseif y <= 2022 then
            activeKey = "resilience_2020"
        else
            activeKey = "ai_2023"
        end
    elseif arch == "era_cash_physical" then
        activeKey = "retro_2008"
    elseif arch == "era_traffic_resilience" then
        activeKey = "resilience_2020"
    elseif arch == "era_ai_opc" then
        activeKey = "ai_2023"
    else
        activeKey = "qr_2015"
    end

    for key, grp in pairs(self.eraVisualGroups_) do
        grp:SetDeepEnabled(key == activeKey)
    end

    -- 2008–2011 实业与草根电商前夜不显示 2015 外卖补贴旗
    if self.eraGroups_.Era_2015_Graduation ~= nil then
        local effY = y or self.currentEra_ or 2015
        local show2015Flags = (effY >= 2012 and effY < 2018) and (activeKey ~= "retro_2008")
        self.eraGroups_.Era_2015_Graduation:SetDeepEnabled(show2015Flags)
    end
end

--- 按当前年代与时代基底动态切换街区时代氛围物件（2008-2011 暖金复古 / 2015-2019 扫码灯牌 / 2020-2022 蓝白保供棚 / 2023+ AI 算力光柱）
---@param year integer|nil
---@param archetype? string|nil
function StreetBuilderInstance:SyncEraVisuals(year, archetype)
    local arch = type(archetype) == "string" and archetype or self.currentArchetype_ or ""
    self.currentArchetype_ = arch
    local yNum = tonumber(year)
    if yNum ~= nil then
        local y = math.floor(yNum)
        if y ~= self.currentEra_ then
            self:SetEra(y)
            return
        end
        self:_applyEraVisuals(y, arch)
    else
        self:_applyEraVisuals(nil, arch)
    end
end

--- 一帧切换街区年代实景（2008..2035）
---@param year integer
function StreetBuilderInstance:SetEra(year)
    local y = math.floor(tonumber(year) or 2015)
    self.currentEra_ = y

    local eraBucket = 2015
    if y >= 2035 then
        eraBucket = 2035
    elseif y >= 2030 then
        eraBucket = 2030
    elseif y >= 2023 then
        eraBucket = 2023
    elseif y >= 2020 then
        eraBucket = 2020
    elseif y >= 2018 then
        eraBucket = 2018
    end

    if self.eraGroups_.Era_2015_Graduation ~= nil then
        self.eraGroups_.Era_2015_Graduation:SetDeepEnabled(eraBucket == 2015 and y >= 2012)
    end
    if self.eraGroups_.Era_2018_ShortVideo ~= nil then
        self.eraGroups_.Era_2018_ShortVideo:SetDeepEnabled(eraBucket == 2018)
    end
    if self.eraGroups_.Era_2020_Resilience ~= nil then
        self.eraGroups_.Era_2020_Resilience:SetDeepEnabled(eraBucket == 2020)
    end
    if self.eraGroups_.Era_2023_AI_Revival ~= nil then
        self.eraGroups_.Era_2023_AI_Revival:SetDeepEnabled(eraBucket == 2023)
    end
    if self.eraGroups_.Era_2030_NearFuture ~= nil then
        self.eraGroups_.Era_2030_NearFuture:SetDeepEnabled(eraBucket >= 2030)
    end
    if self.eraGroups_.Era_2035_Anniversary ~= nil then
        self.eraGroups_.Era_2035_Anniversary:SetDeepEnabled(eraBucket >= 2035)
    end

    if type(self.ledScreens_) == "table" then
        for yr, sc in pairs(self.ledScreens_) do
            sc:SetDeepEnabled(yr == eraBucket)
        end
    end

    -- 同步切换 6 大篇章独立 3D 场景舞台（地面、门楼、天际线、灯柱与篇章英雄建筑）
    self:SwitchChapterEnvironment(y)

    self:_applyEraVisuals(y, self.currentArchetype_ or "")
end

--- 显示/隐藏广场老周寄存的二手推车（MQ_02 借走后隐藏并同步开关碰撞盒）
---@param visible boolean
function StreetBuilderInstance:SetLaoZhouCartVisible(visible)
    local show = (visible == true)
    if self.laozhouCartNode_ ~= nil then
        self.laozhouCartNode_:SetDeepEnabled(show)
    end
    if self.laozhouCartCollider_ ~= nil then
        self.laozhouCartCollider_:SetDeepEnabled(show)
    end
end

--- 设置主角烤冷面摊等级（0=空地, 1=Lv1 手推车, 2+=Lv1+Lv2 霓虹防雨棚；同步动态开关摊车碰撞盒）
---@param level integer
function StreetBuilderInstance:SetStallLevel(level)
    local prevLv = self.stallLevel_
    local lv = math.floor(tonumber(level) or 0)
    self.stallLevel_ = lv
    if self.stallLv1Node_ ~= nil then
        self.stallLv1Node_:SetDeepEnabled(lv >= 1)
        -- 若 Lv2 已挂载完整 3D AI 升级摊台，隐藏 Lv1 手推车本体防重叠穿模（保留钱箱节点与红旗独立节点）
        if lv >= 2 and self.stallLv2Node_ ~= nil and self.stallLv2Node_:GetChild("HeroModelMesh", true) ~= nil then
            local lv1Hero = self.stallLv1Node_:GetChild("HeroPropAnchor_StallL1", false)
            if lv1Hero ~= nil then
                lv1Hero:SetDeepEnabled(false)
            end
        end
    end
    if self.stallCartCollider_ ~= nil then
        if lv >= 1 and prevLv < 1 then
            ejectPlayerIfInsideBox(self.scene_, self.stallCartBox_)
        end
        self.stallCartCollider_:SetDeepEnabled(lv >= 1)
    end
    if self.stallLv2Node_ ~= nil then
        self.stallLv2Node_:SetDeepEnabled(lv >= 2)
    end
    if self.stallLv2ExtCollider_ ~= nil then
        if lv >= 2 and prevLv < 2 then
            ejectPlayerIfInsideBox(self.scene_, self.stallLv2Box_)
        end
        self.stallLv2ExtCollider_:SetDeepEnabled(lv >= 2)
    end
    if self.stallLv3Node_ ~= nil then
        self.stallLv3Node_:SetDeepEnabled(lv >= 3)
    end
    if self.stallLv3Collider_ ~= nil then
        if lv >= 3 and prevLv < 3 then
            ejectPlayerIfInsideBox(self.scene_, self.stallLv3Box_)
        end
        self.stallLv3Collider_:SetDeepEnabled(lv >= 3)
    end
    if self.stallLv4Node_ ~= nil then
        self.stallLv4Node_:SetDeepEnabled(lv >= 4)
    end
    if self.stallLv4Collider_ ~= nil then
        if lv >= 4 and prevLv < 4 then
            ejectPlayerIfInsideBox(self.scene_, self.stallLv4Box_)
        end
        self.stallLv4Collider_:SetDeepEnabled(lv >= 4)
    end
    -- Lv2 自带永久防雨棚，关闭临时油布棚防穿模
    if lv >= 2 and self.rainAwningNode_ ~= nil then
        self.rainAwningNode_:SetDeepEnabled(false)
    end
end

--- 显隐玩家摊位「合规示范小红旗」3D 挂件（SQ_01 荣誉奖励）
---@param visible boolean
function StreetBuilderInstance:SetRedFlagVisible(visible)
    if self.redFlagNode_ ~= nil then
        self.redFlagNode_:SetDeepEnabled(visible == true)
    end
end

--- 开关临时手动防雨棚（仅 Lv1 时展示）
---@param on boolean
function StreetBuilderInstance:SetRainAwning(on)
    if self.rainAwningNode_ == nil then
        return
    end
    local show = (on == true) and (self.stallLevel_ == 1)
    self.rainAwningNode_:SetDeepEnabled(show)
end

--- 按累计收益动态增高 3D 收钱箱钞票堆（0..5 档）
---@param amount number
function StreetBuilderInstance:SetCashboxVisual(amount)
    local val = tonumber(amount) or 0.0
    local tiers = 0
    if val >= 200.0 then
        tiers = 5
    elseif val >= 90.0 then
        tiers = 4
    elseif val >= 45.0 then
        tiers = 3
    elseif val >= 18.0 then
        tiers = 2
    elseif val > 0.0 then
        tiers = 1
    end
    for i, node in ipairs(self.cashTiers_) do
        node:SetDeepEnabled(self.stallLevel_ >= 1 and i <= tiers)
    end
end

--- 设置孵化楼 101 办公室建造槽显隐 (slotIdx = 1..4，同步动态开关对应办公桌/设施碰撞盒)
---@param slotIdx integer
---@param built boolean
function StreetBuilderInstance:SetOfficeSlotBuilt(slotIdx, built)
    local show = (built == true)
    local node = self.officeSlotNodes_[slotIdx]
    if node ~= nil then
        node:SetDeepEnabled(show)
    end
    local col = self.officeSlotColliders_[slotIdx]
    if col ~= nil then
        if show and not col.enabled then
            ejectPlayerIfInsideBox(self.scene_, self.officeSlotBoxes_[slotIdx])
        end
        col:SetDeepEnabled(show)
    end
end

--- 设置办公室租用状态（租下默认点亮槽 1 双屏工位与白板）
---@param rented boolean
function StreetBuilderInstance:SetOfficeRented(rented)
    if rented then
        self:SetOfficeSlotBuilt(1, true)
    else
        for i = 1, 4 do
            self:SetOfficeSlotBuilt(i, false)
        end
    end
end

--- 设置破产封条显隐（Phase 2 预留）
---@param sealed boolean
function StreetBuilderInstance:SetOfficeBankruptSeal(sealed)
    if self.officeSealNode_ ~= nil then
        self.officeSealNode_:SetDeepEnabled(sealed == true)
    end
end

--- 按公司成长阶段自动演进孵化楼 101 实景（Sprint 2 Kill List：免去繁琐踩圈放桌子杂务，自动随阶段亮灯/扩建/挂法院红白封条）
---@param state table|nil
function StreetBuilderInstance:SyncOfficeStageVisuals(state)
    if type(state) ~= "table" then
        return
    end
    local bld = state.buildings or {}
    local su = state.startup or {}
    local slots = bld.office_slots or {}
    local rented = (bld.office_rented == true)
    local protoDone = (bld.office_prototype_done == true)
    local sealed = (su.bankrupt_sealed == true)
    local pmf = tonumber(su.pmf) or 0.0
    local yr = math.floor(tonumber(state.year) or 2015)

    local show1 = rented or (slots[1] == true)
    local show2 = (slots[2] == true) or (rented and protoDone and (not sealed) and (pmf >= 35.0 or yr >= 2018))
    local show3 = (slots[3] == true) or (rented and protoDone and (not sealed) and (pmf >= 60.0 or yr >= 2020))
    local show4 = (slots[4] == true) or (su.pivoted_to_opc == true)

    self:SetOfficeSlotBuilt(1, show1)
    self:SetOfficeSlotBuilt(2, show2)
    self:SetOfficeSlotBuilt(3, show3)
    self:SetOfficeSlotBuilt(4, show4)
    self:SetOfficeBankruptSeal(sealed)
end

--- 点亮/关闭平行人生纪念碑顶部光环
---@param lit boolean
function StreetBuilderInstance:SetMonumentLit(lit)
    if self.monumentGlowNode_ ~= nil then
        self.monumentGlowNode_:SetDeepEnabled(lit == true)
    end
end

--- 显隐南门纪念碑上 5 块「当年遗憾」发光铭牌 (REGRET_01..REGRET_05)
---@param regretId string
---@param visible boolean
function StreetBuilderInstance:SetRegretPlaqueVisible(regretId, visible)
    local node = self.regretPlaqueNodes_[tostring(regretId or "")]
    if node ~= nil then
        node:SetDeepEnabled(visible == true)
    end
end

--- 显隐 SQ_01 夜市可清理垃圾点
---@param idx integer
---@param visible boolean
function StreetBuilderInstance:SetTrashSpotVisible(idx, visible)
    local n = self.trashNodes_[idx]
    if n ~= nil then
        n:SetDeepEnabled(visible == true)
    end
end

--- 按 GameState 一键同步整条街区实景状态（读档/截图预设复用）
---@param state table|nil
function StreetBuilderInstance:SyncFromState(state)
    if type(state) ~= "table" then
        return
    end
    local world = state.world or {}
    local bld = state.buildings or {}
    local eraYear = world.era_year or state.year or 2015
    self.currentArchetype_ = type(state.era_archetype) == "string" and state.era_archetype or ""
    self:SetEra(eraYear)
    self:SyncEraVisuals(eraYear, state.era_archetype)
    self:SyncDistrictUnlocks(world.unlocked_districts)

    local stallLv = math.floor(tonumber(bld.stall_level) or 0)
    self:SetStallLevel(stallLv)
    self:SetLaoZhouCartVisible(stallLv == 0 and not (bld.unlocked_props and bld.unlocked_props.Prop_Stall_BuildPad_Lv1))
    self:SetRainAwning(bld.rain_awning_up == true)
    self:SetCashboxVisual(tonumber(bld.stall_cashbox) or 0.0)

    self:SyncOfficeStageVisuals(state)
    self:SetMonumentLit((world.era_year or state.year or 2015) >= 2018)
    self:SetRedFlagVisible(state.stall ~= nil and state.stall.has_red_flag == true and stallLv >= 1)

    local qStates = (state.quests and state.quests.states) or {}
    for _, rid in ipairs({ "REGRET_01", "REGRET_02", "REGRET_03", "REGRET_04", "REGRET_05" }) do
        self:SetRegretPlaqueVisible(rid, qStates[rid] == "COMPLETED")
    end
end

--- 获取命名地标世界坐标
---@param key string
---@return Vector3
function StreetBuilderInstance:GetAnchorPos(key)
    local p = self.anchors_[key]
    if p ~= nil then
        return Vector3(p.x, p.y, p.z)
    end
    return Vector3.ZERO
end

--- 获取主角铁板炊烟精准世界坐标
---@return Vector3
function StreetBuilderInstance:GetGrillWorldPos()
    local base = self:GetAnchorPos("stall_build_pad")
    return Vector3(base.x + 0.05, 1.32, base.z + 0.15)
end

--- 获取梅姐铁锅炊烟精准世界坐标
---@return Vector3
function StreetBuilderInstance:GetMeiJieGrillWorldPos()
    local base = self:GetAnchorPos("meijie_stall")
    return Vector3(base.x + 0.08, 1.24, base.z + 0.15)
end

return StreetBuilder
