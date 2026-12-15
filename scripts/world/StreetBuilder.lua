-- ============================================================================
-- scripts/world/StreetBuilder.lua
-- 构建 60m x 60m 五大分区 3D「毕业街区」：
--   - StaticWorld 静态地面/外立面/剪影 + StaticModelMerger(cellSize=16) 合批
--   - Colliders 分层碰撞体（大墙 CollisionLayerStatic 防穿墙；摊车/设施 CollisionLayerPlatform 避相机抖动）
--   - PlayerUpgrades 持久化玩家升级资产（打 NoStaticMerge）
--   - EraProps 年代演变换装分组（Era_2015_Graduation / Era_2018_ShortVideo），SetDeepEnabled 一帧换装
--   - 关键建筑打 InteractId 节点变量支持 Octree:RaycastSingle 拾取
-- ============================================================================

local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

---@class StreetBuilderInstance
---@field scene_ Scene
---@field staticRoot_ Node
---@field colliderRoot_ Node
---@field upgradesRoot_ Node
---@field eraRoot_ Node
---@field archBanner2015_ Node|nil
---@field archBanner2018_ Node|nil
---@field ledScreen2015_ Node|nil
---@field ledScreen2018_ Node|nil
---@field laozhouCartNode_ Node|nil
---@field laozhouCartCollider_ Node|nil
---@field stallLv1Node_ Node|nil
---@field stallLv2Node_ Node|nil
---@field stallLv3Node_ Node|nil
---@field stallCartCollider_ Node|nil
---@field stallLv2ExtCollider_ Node|nil
---@field stallLv3Collider_ Node|nil
---@field stallCartBox_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
---@field stallLv2Box_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
---@field stallLv3Box_ { center: Vector3, half: Vector3, eject: Vector3 }|nil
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
---@field anchors_ table<string, Vector3>
---@field currentEra_ integer
---@field stallLevel_ integer
local StreetBuilderInstance = {}
StreetBuilderInstance.__index = StreetBuilderInstance

---@class StreetBuilder
local StreetBuilder = {}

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
        local kcc = pNode:GetComponent("KinematicCharacterController") --[[@as KinematicCharacterController|nil]]
        if kcc ~= nil then
            pcall(function()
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

    self.cashTiers_ = {}
    self.officeSlotNodes_ = {}
    self.officeSlotColliders_ = {}
    self.officeSlotBoxes_ = {}
    self.regretPlaqueNodes_ = {}
    self.trashNodes_ = {}
    self.eraGroups_ = {}
    self.anchors_ = {}
    self.currentEra_ = 2015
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
    -- 1. 地面分区 PBR 材质区隔 + 主地板碰撞
    -- ========================================================================
    -- 底层柏油基础大面（覆盖 ±44m 含外围剪影底面）
    addGroundSlab(self.staticRoot_, "Ground_BaseAsphalt", 0.0, 0.0, 88.0, 88.0, 0.0, "asphalt", 4.0)

    -- 物理主地面 + 四周边界墙（高 9m 同时阻挡高角度相机穿出地图边界）
    addBoxCollider(self.colliderRoot_, "MainFloor", Vector3(0.0, -0.5, 0.0), Vector3(76.0, 1.0, 76.0), true)
    addBoxCollider(self.colliderRoot_, "Bound_West", Vector3(-29.8, 4.5, 0.0), Vector3(1.2, 9.0, 62.0), false)
    addBoxCollider(self.colliderRoot_, "Bound_East", Vector3(29.8, 4.5, 0.0), Vector3(1.2, 9.0, 62.0), false)
    addBoxCollider(self.colliderRoot_, "Bound_South", Vector3(0.0, 4.5, -29.8), Vector3(62.0, 9.0, 1.2), false)
    addBoxCollider(self.colliderRoot_, "Bound_North", Vector3(0.0, 4.5, 29.8), Vector3(62.0, 9.0, 1.2), false)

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

    -- A 区：大学南门拱门、行李箱、公告栏、纪念碑、行道树
    local archPos = self.anchors_.south_gate_arch
    local archNode, b2015, b2018, bannersByEra = PropFactory.CreateSouthGateArch(self.staticRoot_, archPos)
    self.archBanner2015_ = b2015
    self.archBanner2018_ = b2018
    self.archBanners_ = bannersByEra or { [2015] = b2015, [2018] = b2018 }
    tagInteractable(archNode, "landmark:south_gate", "landmark")
    addBoxCollider(self.colliderRoot_, "ArchLeft", Vector3(archPos.x - 4.2, 3.0, archPos.z), Vector3(1.8, 6.0, 1.9), true)
    addBoxCollider(self.colliderRoot_, "ArchRight", Vector3(archPos.x + 4.2, 3.0, archPos.z), Vector3(1.8, 6.0, 1.9), true)
    -- 拱门顶梁与双面横幅静态碰撞盒（净高 4.50m 畅通走人，同时确保回走至拱门下时相机平滑前推防红横幅切头）
    addBoxCollider(self.colliderRoot_, "ArchBeam", Vector3(archPos.x, 5.38, archPos.z), Vector3(11.1, 1.76, 1.85), true)

    PropFactory.CreateLuggageCluster(self.staticRoot_, Vector3(-3.5, 0.0, -22.5), 18.0)
    PropFactory.CreateLuggageCluster(self.staticRoot_, Vector3(3.5, 0.0, -22.5), -24.0)

    local jobBoard = PropFactory.CreateJobBoard(self.staticRoot_, self.anchors_.job_board)
    tagInteractable(jobBoard, "landmark:job_board", "landmark")
    addBoxCollider(self.colliderRoot_, "JobBoard", self.anchors_.job_board + Vector3(0.0, 1.2, 0.0), Vector3(3.6, 2.4, 0.8), false)

    local monumentPos = self.anchors_.monument
    local monumentNode, glowCore, regretPlaques = PropFactory.CreateMonument(self.upgradesRoot_, monumentPos)
    self.monumentGlowNode_ = glowCore
    self.regretPlaqueNodes_ = regretPlaques or {}
    tagInteractable(monumentNode, "LM_A5_monument", "monument")
    addBoxCollider(self.colliderRoot_, "Monument", monumentPos + Vector3(0.0, 1.5, 0.0), Vector3(2.4, 3.0, 2.4), false)

    -- 广场东西侧校园红砖围栏与行道树
    for _, tx in ipairs({ -22.0, -14.0, 14.0, 22.0 }) do
        PropFactory.CreateStreetTree(self.staticRoot_, Vector3(tx, 0.0, -24.5), 1.05)
    end
    PropFactory.CreateStreetTree(self.staticRoot_, Vector3(-25.0, 0.0, -14.0), 0.95)
    PropFactory.CreateStreetTree(self.staticRoot_, Vector3(25.0, 0.0, -14.0), 0.95)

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

    -- 沿街路灯杆（与 7 盏点光相映衬）
    PropFactory.CreateStreetLamp(self.staticRoot_, Vector3(-12.5, 0.0, 1.5), -90.0)
    PropFactory.CreateStreetLamp(self.staticRoot_, Vector3(-12.5, 0.0, 9.5), -90.0)
    PropFactory.CreateStreetLamp(self.staticRoot_, Vector3(10.5, 0.0, -5.5), 90.0)
    PropFactory.CreateStreetLamp(self.staticRoot_, Vector3(10.5, 0.0, 8.0), 90.0)
    PropFactory.CreateStreetLamp(self.staticRoot_, Vector3(-7.5, 0.0, -16.0), 90.0)
    PropFactory.CreateStreetLamp(self.staticRoot_, Vector3(7.5, 0.0, -16.0), -90.0)

    -- 外围防穿帮城市剪影楼（±35..41m，无碰撞，远雾融合）
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(-36.5, 0.0, -14.0), Vector3(7.5, 11.0, 12.0), "w1", true)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(-36.5, 0.0, 4.0), Vector3(7.5, 14.5, 13.0), "w2", false)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(-36.5, 0.0, 21.0), Vector3(7.5, 12.5, 11.0), "w3", true)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(36.5, 0.0, -12.0), Vector3(7.5, 13.0, 12.0), "e1", true)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(36.5, 0.0, 8.0), Vector3(7.5, 16.0, 14.0), "e2", false)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(36.5, 0.0, 24.0), Vector3(7.5, 12.0, 10.0), "e3", true)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(-24.0, 0.0, 36.5), Vector3(13.0, 15.0, 7.5), "n1", false)
    PropFactory.CreateBackdropBuilding(self.staticRoot_, Vector3(24.0, 0.0, 36.5), Vector3(13.0, 17.5, 7.5), "n2", false)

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
    -- 4. EraProps：2015 / 2018 年代演变换装分组（SetDeepEnabled 一帧切换）
    -- ========================================================================
    self:_buildEraProps()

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
    return self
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
end

--- 一帧切换街区年代实景（2015 / 2018 / 2020 / 2023 / 2030 / 2035）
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
        self.eraGroups_.Era_2015_Graduation:SetDeepEnabled(eraBucket == 2015)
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

    if type(self.archBanners_) == "table" then
        for yr, bn in pairs(self.archBanners_) do
            bn:SetDeepEnabled(yr == eraBucket)
        end
    end
    if type(self.ledScreens_) == "table" then
        for yr, sc in pairs(self.ledScreens_) do
            sc:SetDeepEnabled(yr == eraBucket)
        end
    end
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
    self:SetEra(world.era_year or 2015)

    local stallLv = math.floor(tonumber(bld.stall_level) or 0)
    self:SetStallLevel(stallLv)
    self:SetLaoZhouCartVisible(stallLv == 0 and not (bld.unlocked_props and bld.unlocked_props.Prop_Stall_BuildPad_Lv1))
    self:SetRainAwning(bld.rain_awning_up == true)
    self:SetCashboxVisual(tonumber(bld.stall_cashbox) or 0.0)

    local slots = bld.office_slots or {}
    for i = 1, 4 do
        local isBuilt = (slots[i] == true) or (i == 1 and bld.office_rented == true)
        self:SetOfficeSlotBuilt(i, isBuilt)
    end
    self:SetOfficeBankruptSeal(state.startup ~= nil and state.startup.bankrupt_sealed == true)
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
