-- ============================================================================
-- scripts/world/PlayerController.lua
-- 3D 主角控制器与 5 模式平滑切镜相机：
--   - 严格按序创建四件套：RigidBody -> CollisionShape(Capsule) -> KinematicCharacterController -> CharacterComponent
--   - DefaultMale/DefaultMale.prefab + DefaultMale_Normal.fsm（带 Beta.mdl 兜底）
--   - ThirdPersonCamera 5 模式平滑切镜 (explore / stall_work / office_build / dialogue / era_flyover)
--   - 相机碰撞层仅检测 CollisionLayerStatic（排除摊车/路灯/NPC 防止镜头抖动）
--   - 支持手端 3D 食材货箱 SetCarryingBox(bool)、安全瞬移 Teleport(x, z, yaw) 与跨年 4s 俯瞰运镜
-- ============================================================================

require("urhox-libs.Camera.ThirdPersonCamera")
local PropBuilder = require("urhox-libs/Geometry/PropBuilder")
local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

---@class PlayerControllerInstance
---@field scene_ Scene
---@field node_ Node
---@field modelNode_ Node
---@field outfitRoot_ Node|nil
---@field outfitVariants_ table<string, Node>
---@field rainUmbrellaNode_ Node|nil
---@field outfitTarget_ CharacterOutfitTarget|nil
---@field hairSlots_ { model: AnimatedModel, index: integer }[]
---@field shoeSlots_ { model: AnimatedModel, index: integer }[]
---@field currentEraOutfitKey_ string
---@field carryBoxNode_ Node
---@field spatulaRoot_ Node|nil
---@field spatulaFlipTimer_ number
---@field spatulaFlipDuration_ number
---@field spatulaFeverPunch_ boolean
---@field body_ RigidBody
---@field kcc_ KinematicCharacterController
---@field character_ CharacterComponent
---@field stateMachine_ AnimationStateMachine|nil
---@field tpCamera_ ThirdPersonCameraInstance
---@field cameraMode_ string
---@field cameraYaw_ number
---@field cameraPitch_ number
---@field targetPitch_ number
---@field exploreManualPitch_ number|nil
---@field flyoverActive_ boolean
---@field flyoverElapsed_ number
---@field flyoverDuration_ number
---@field flyoverOnFinish_ fun()|nil
---@field flyoverCenter_ Vector3
---@field theaterActive_ boolean
---@field theaterPrevMode_ string
---@field theaterTargetPos_ Vector3
---@field theaterDesiredPos_ Vector3
---@field theaterDesiredLook_ Vector3
---@field theaterCurrentPos_ Vector3
---@field theaterCurrentLook_ Vector3
---@field theaterElapsed_ number
---@field shakeIntensity_ number
---@field shakeDuration_ number
---@field shakeRemaining_ number
---@field shakeClock_ number
---@field cameraOverride_ boolean
---@field carryingBox_ boolean
---@field moveInputX_ number
---@field moveInputZ_ number
---@field teleportSettlePos_ Vector3|nil
---@field teleportSettleFrames_ integer
---@field unlockedDistricts_ { west: boolean, east: boolean, north: boolean }
local PlayerControllerInstance = {}
PlayerControllerInstance.__index = PlayerControllerInstance

-- 外扩 3 区严格有界放行走廊参数（绝不超过 ±47.5，核心未解锁时完全维持原 -28.4..28.4）
local OUTER_WEST_MIN_X = -47.5
local OUTER_EAST_MAX_X = 47.5
local OUTER_EW_MIN_Z = -13.5
local OUTER_EW_MAX_Z = 13.5
local OUTER_NORTH_MAX_Z = 47.5
local OUTER_NORTH_MIN_X = -17.5
local OUTER_NORTH_MAX_X = 17.5

---@class PlayerController
local PlayerController = {}

---@type table<string, PropBuilderProp>
local playerOutfitPropCache_ = {}

---@param prop PropBuilderProp
---@return table<string, Material>
local function resolvePlayerStyleMaterials(prop)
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

---@param parent Node
---@param cacheKey string
---@param buildFn fun(b: PropBuilder)
---@return Node
local function attachPlayerOutfitMesh(parent, cacheKey, buildFn)
    local holder = parent:CreateChild("PlayerOutfit_" .. cacheKey)
    holder:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    local prop = playerOutfitPropCache_[cacheKey]
    if prop == nil then
        local b = PropBuilder.new()
        buildFn(b)
        prop = b:Build()
        playerOutfitPropCache_[cacheKey] = prop
    end
    PropBuilder.Attach(holder, prop, resolvePlayerStyleMaterials(prop))
    return holder
end

---@param node Node|nil
---@param out AnimatedModel[]
local function collectPlayerAnimatedModels(node, out)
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
            collectPlayerAnimatedModels(child, out)
        end
    end
end

---@param b PropBuilder
---@param apronCol Color
---@param trimCol Color
local function addPlayerTailoredApron(b, apronCol, trimCol)
    -- 贴胸薄布围兜 + 挂颈细带
    b:Add("vcol_matte", ChamferBoxGeometry(0.24, 0.26, 0.020, 0.007):Translate(0.0, 0.99, 0.118), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.020, 0.14, 0.014, 0.004):Translate(-0.082, 1.17, 0.105), { color = trimCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.020, 0.14, 0.014, 0.004):Translate(0.082, 1.17, 0.105), { color = trimCol })
    -- 环腰细系带 + 前片微倾下摆与两侧翼（背部清爽露原衣裤，零短裤穿模）
    b:Add("vcol_matte", CylinderGeometry(0.212, 0.212, 0.028, 16):Scale(1.04, 1.0, 0.86):Translate(0.0, 0.85, 0.0), { color = trimCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.27, 0.34, 0.022, 0.008):ApplyQuaternion(Quaternion(-6.0, Vector3.RIGHT)):Translate(0.0, 0.69, 0.132), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.11, 0.33, 0.020, 0.007):ApplyQuaternion(Quaternion(0.0, -44.0, 0.0)):Translate(-0.152, 0.69, 0.095), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.11, 0.33, 0.020, 0.007):ApplyQuaternion(Quaternion(0.0, 44.0, 0.0)):Translate(0.152, 0.69, 0.095), { color = apronCol })
    b:Add("vcol_matte", ChamferBoxGeometry(0.16, 0.11, 0.016, 0.005):Translate(0.0, 0.72, 0.146), { color = trimCol })
end

-- 主角 5 套跨年代成长装束配置（2015 毕业烟火围裙装 -> 2018 潮酷深蓝夹克 -> 2020 防风外套口罩 -> 2023 利落极简西装 -> 2030/2035 沉稳长风衣）
local PLAYER_ERA_OUTFITS = {
    era_2015 = {
        top = { 0.24, 0.56, 0.86 },
        bottom = { 0.16, 0.22, 0.34 },
        hair = { 0.11, 0.10, 0.12 },
        shoes = { 0.88, 0.88, 0.90 },
    },
    era_2018 = {
        top = { 0.14, 0.30, 0.62 },
        bottom = { 0.15, 0.17, 0.22 },
        hair = { 0.12, 0.11, 0.13 },
        shoes = { 0.92, 0.92, 0.94 },
    },
    era_2020 = {
        top = { 0.28, 0.38, 0.36 },
        bottom = { 0.16, 0.18, 0.20 },
        hair = { 0.11, 0.11, 0.13 },
        shoes = { 0.20, 0.20, 0.22 },
    },
    era_2023 = {
        top = { 0.20, 0.23, 0.28 },
        bottom = { 0.14, 0.16, 0.20 },
        hair = { 0.11, 0.11, 0.12 },
        shoes = { 0.12, 0.12, 0.14 },
    },
    era_2030 = {
        top = { 0.58, 0.50, 0.42 },
        bottom = { 0.18, 0.17, 0.19 },
        hair = { 0.16, 0.16, 0.18 },
        shoes = { 0.18, 0.14, 0.12 },
    },
}

--- 创建主角 3D 角色与 5 模式第三人称相机
---@param scene Scene
---@param spawnPos? Vector3|table
---@param spawnYaw? number
---@return PlayerControllerInstance
function PlayerController.Create(scene, spawnPos, spawnYaw)
    local self = setmetatable({}, PlayerControllerInstance)
    self.scene_ = scene
    self.cameraMode_ = "explore"
    self.cameraYaw_ = tonumber(spawnYaw) or 0.0
    self.cameraPitch_ = GameConfig.CAMERA_MODES.explore.defaultPitch
    self.targetPitch_ = self.cameraPitch_
    self.exploreManualPitch_ = nil
    self.flyoverActive_ = false
    self.flyoverElapsed_ = 0.0
    self.flyoverDuration_ = 4.0
    self.flyoverOnFinish_ = nil
    self.flyoverCenter_ = Vector3(0.0, 1.0, 0.0)
    self.theaterActive_ = false
    self.theaterPrevMode_ = "explore"
    self.theaterTargetPos_ = Vector3.ZERO
    self.theaterDesiredPos_ = Vector3.ZERO
    self.theaterDesiredLook_ = Vector3.ZERO
    self.theaterCurrentPos_ = Vector3.ZERO
    self.theaterCurrentLook_ = Vector3.ZERO
    self.theaterElapsed_ = 0.0
    self.shakeIntensity_ = 0.0
    self.shakeDuration_ = 0.0
    self.shakeRemaining_ = 0.0
    self.shakeClock_ = 0.0
    self.spatulaRoot_ = nil
    self.spatulaFlipTimer_ = 0.0
    self.spatulaFlipDuration_ = 0.28
    self.spatulaFeverPunch_ = false
    self.cameraOverride_ = false
    self.carryingBox_ = false
    self.moveInputX_ = 0.0
    self.moveInputZ_ = 0.0
    self.teleportSettlePos_ = nil
    self.teleportSettleFrames_ = 0
    self.unlockedDistricts_ = { west = false, east = false, north = false }

    local p = GameConfig.ToVector3(spawnPos or GameConfig.DEFAULT_POINTS.player_spawn, 0.0, 0.2, -17.5)
    local startPos = Vector3(p.x, math.max(0.15, p.y), p.z)

    local objectNode = scene:CreateChild("Player")
    objectNode:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    objectNode.position = startPos
    objectNode.rotation = Quaternion(0.0, self.cameraYaw_, 0.0)
    self.node_ = objectNode

    -- 1. 模型节点：优先 DefaultMale 预制体，失败自动回退 BetaLowpoly
    local modelNode = objectNode:CreateChild("ModelNode")
    self.modelNode_ = modelNode
    local prefabLoaded = false
    local prefabFile = cache:GetResource("XMLFile", GameConfig.PLAYER.Prefab)
    if prefabFile ~= nil then
        prefabLoaded = modelNode:LoadXML(prefabFile:GetRoot())
    end
    if not prefabLoaded then
        local adjustNode = modelNode:CreateChild("AdjustNode")
        adjustNode.rotation = Quaternion(180.0, Vector3(0.0, 1.0, 0.0))
        local animModel = adjustNode:CreateComponent("AnimatedModel") --[[@as AnimatedModel]]
        local mdl = cache:GetResource("Model", GameConfig.PLAYER.FallbackModel)
        if mdl ~= nil then
            animModel.model = mdl
            for i, matPath in ipairs(GameConfig.PLAYER.FallbackMaterials) do
                local m = cache:GetResource("Material", matPath)
                if m ~= nil then
                    animModel:SetMaterial(i - 1, m)
                end
            end
        end
        animModel.castShadows = true
    end

    -- 赋予主角青春天蓝夹克 + 深靛蓝长裤（缓存全部材质槽位以便 ApplyEraOutfit O(1) 换装）
    self.outfitTarget_ = MaterialLibrary.ApplyCharacterOutfit(
        modelNode,
        MaterialLibrary.GetOutfitMaterial(0.24, 0.56, 0.86),
        MaterialLibrary.GetOutfitMaterial(0.16, 0.22, 0.34)
    )
    self.hairSlots_ = {}
    self.shoeSlots_ = {}
    self.currentEraOutfitKey_ = ""
    ---@type AnimatedModel[]
    local pModels = {}
    collectPlayerAnimatedModels(modelNode, pModels)
    for _, am in ipairs(pModels) do
        local numGeoms = 0
        local okN, rawN = pcall(function() return am:GetNumGeometries() end)
        if okN and type(rawN) == "number" then
            numGeoms = math.floor(rawN)
        end
        for idx = 0, numGeoms - 1 do
            local matName = ""
            pcall(function()
                local curMat = am:GetMaterial(idx)
                if curMat ~= nil then
                    matName = string.lower(tostring(curMat:GetName() or ""))
                end
            end)
            if string.find(matName, "hair", 1, true) ~= nil
                or string.find(matName, "dtbkkdskblvrseorzzugb2rt", 1, true) ~= nil
                or string.find(matName, "hbd52dlrsmyzdbo4bfvfqqbv", 1, true) ~= nil then
                table.insert(self.hairSlots_, { model = am, index = idx })
            elseif string.find(matName, "shoe", 1, true) ~= nil
                or string.find(matName, "dqcdocetwuqvenmxug7gzpl3", 1, true) ~= nil
                or string.find(matName, "gqhbqufcbcb_wxjak0v1hvzu", 1, true) ~= nil then
                table.insert(self.shoeSlots_, { model = am, index = idx })
            end
        end
    end

    -- 1b. 主角 5 篇章差异化 3D 换装挂载点（全部 NoStaticMerge，零碰撞体积干扰）
    local outfitRoot = objectNode:CreateChild("PlayerEraOutfitRoot")
    outfitRoot:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.outfitRoot_ = outfitRoot
    self.outfitVariants_ = {}

    -- 2015：毕业休闲装 + 贴身烟火卡其摊主围裙（零下肢穿模）
    self.outfitVariants_.era_2015 = attachPlayerOutfitMesh(outfitRoot, "p_2015_casual_apron", function(b)
        addPlayerTailoredApron(b, Color(0.84, 0.64, 0.34), Color(0.66, 0.46, 0.22))
    end)

    -- 2018：创业深蓝潮酷夹克（撞色白领边 + 贴身开放门襟 + 橙色罗纹下摆）
    self.outfitVariants_.era_2018 = attachPlayerOutfitMesh(outfitRoot, "p_2018_bomber", function(b)
        local navy = Color(0.12, 0.26, 0.56)
        b:Add("vcol_matte", CylinderGeometry(0.132, 0.150, 0.078, 12):Translate(0.0, 1.24, 0.0), { color = Color(0.92, 0.94, 0.98) })
        b:Add("vcol_matte", ChamferBoxGeometry(0.43, 0.07, 0.23, 0.022):Translate(0.0, 1.21, 0.0), { color = navy })
        b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.38, 0.028, 0.010):Translate(-0.12, 1.01, 0.114), { color = navy })
        b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.38, 0.028, 0.010):Translate(0.12, 1.01, 0.114), { color = navy })
        b:Add("vcol_matte", CylinderGeometry(0.214, 0.216, 0.052, 14):Scale(1.05, 1.0, 0.85):Translate(0.0, 0.81, 0.0), { color = Color(0.90, 0.54, 0.20) })
    end)

    -- 2020：实用橄榄灰防风外套 + 立体兜帽领 + 贴合白色防护口罩
    self.outfitVariants_.era_2020 = attachPlayerOutfitMesh(outfitRoot, "p_2020_windbreaker", function(b)
        local olive = Color(0.26, 0.36, 0.34)
        b:Add("vcol_matte", SphereGeometry(0.145, 12, 8):Scale(1.32, 0.58, 0.88):Translate(0.0, 1.24, -0.14), { color = olive })
        b:Add("vcol_matte", CylinderGeometry(0.142, 0.160, 0.088, 12):Translate(0.0, 1.25, 0.01), { color = olive })
        b:Add("vcol_matte", ChamferBoxGeometry(0.41, 0.42, 0.045, 0.018):Translate(0.0, 1.00, -0.118), { color = olive })
        b:Add("vcol_matte", ChamferBoxGeometry(0.105, 0.105, 0.022, 0.006):Translate(-0.11, 0.92, 0.128), { color = Color(0.20, 0.28, 0.26) })
        b:Add("vcol_matte", ChamferBoxGeometry(0.105, 0.105, 0.022, 0.006):Translate(0.11, 0.92, 0.128), { color = Color(0.20, 0.28, 0.26) })
        -- 2020 贴面白色防护口罩
        b:Add("vcol_matte", ChamferBoxGeometry(0.185, 0.088, 0.028, 0.012):Translate(0.0, 1.355, 0.185), { color = Color(0.95, 0.97, 0.99) })
    end)

    -- 2023：利落极简炭灰西装外套 + 白内搭 + 贴身西装下摆
    self.outfitVariants_.era_2023 = attachPlayerOutfitMesh(outfitRoot, "p_2023_minimal_blazer", function(b)
        local slate = Color(0.19, 0.22, 0.27)
        b:Add("vcol_matte", ChamferBoxGeometry(0.44, 0.075, 0.23, 0.022):Translate(0.0, 1.22, 0.0), { color = slate })
        b:Add("vcol_matte", ChamferBoxGeometry(0.14, 0.30, 0.024, 0.008):Translate(0.0, 1.06, 0.115), { color = Color(0.94, 0.95, 0.97) })
        b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.42, 0.028, 0.010):Translate(-0.12, 0.99, 0.116), { color = slate })
        b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.42, 0.028, 0.010):Translate(0.12, 0.99, 0.116), { color = slate })
        b:Add("vcol_matte", CylinderGeometry(0.222, 0.238, 0.26, 16):Scale(1.06, 1.0, 0.88):Translate(0.0, 0.72, -0.005), { color = slate })
    end)

    -- 2030 / 2035：沉稳暖驼灰长风衣（宽松包覆过膝修长下摆 + 针织内搭 + 腰带）
    self.outfitVariants_.era_2030 = attachPlayerOutfitMesh(outfitRoot, "p_2030_trench", function(b)
        local trench = Color(0.58, 0.50, 0.42)
        local belt = Color(0.32, 0.26, 0.22)
        b:Add("vcol_matte", ChamferBoxGeometry(0.44, 0.075, 0.23, 0.022):Translate(0.0, 1.22, 0.0), { color = trench })
        b:Add("vcol_matte", ChamferBoxGeometry(0.13, 0.28, 0.024, 0.008):Translate(0.0, 1.08, 0.114), { color = Color(0.22, 0.24, 0.28) })
        b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.38, 0.028, 0.010):Translate(-0.12, 1.00, 0.116), { color = trench })
        b:Add("vcol_matte", ChamferBoxGeometry(0.115, 0.38, 0.028, 0.010):Translate(0.12, 1.00, 0.116), { color = trench })
        b:Add("vcol_matte", CylinderGeometry(0.232, 0.234, 0.048, 16):Scale(1.06, 1.0, 0.90):Translate(0.0, 0.85, 0.0), { color = belt })
        b:Add("vcol_matte", CylinderGeometry(0.232, 0.305, 0.52, 16):Scale(1.06, 1.0, 0.90):Translate(0.0, 0.56, -0.005), { color = trench })
    end)

    -- 2020 细雨保供夜通用透明雨伞挂件（复用 PropFactory 现有雨伞资产，零新增资源）
    self.rainUmbrellaNode_ = PropFactory.CreateNpcAccessory(objectNode, "umbrella")
    if self.rainUmbrellaNode_ ~= nil then
        self.rainUmbrellaNode_:SetDeepEnabled(false)
    end

    self:ApplyEraOutfit(2015)

    -- 2. AnimationStateMachine（独占 Pose Provider，不额外调 AnimationController:Play）
    local fsm = modelNode:CreateComponent("AnimationStateMachine") --[[@as AnimationStateMachine]]
    local normalFSM = cache:GetResource("JSONFile", GameConfig.PLAYER.NormalFSM)
    if normalFSM ~= nil then
        fsm:LoadFromJSONFile(normalFSM)
        fsm:Start()
        self.stateMachine_ = fsm
    else
        print("[PlayerController] Warning: Normal FSM missing: " .. GameConfig.PLAYER.NormalFSM)
    end

    -- 3. 手端 3D 食材货箱锚点（MQ_03 采购后开启）
    local carryAnchor = objectNode:CreateChild("CarryBoxAnchor")
    carryAnchor.position = Vector3(0.0, 1.04, 0.48)
    self.carryBoxNode_ = PropFactory.CreateCarryBox(carryAnchor)
    self.carryBoxNode_:SetDeepEnabled(false)

    -- 3b. 右手程序化铁板烤冷面小铁铲（站进烹饪圈时自动显现，翻面/加料触发程序化翻转弹跳）
    local spatulaRoot = objectNode:CreateChild("CookingSpatula")
    spatulaRoot:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    spatulaRoot.position = Vector3(0.32, 1.02, 0.42)
    local handleNode = spatulaRoot:CreateChild("SpatulaHandle")
    handleNode.position = Vector3(0.0, 0.0, 0.0)
    local handleSm = handleNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    handleSm.model = BoxGeometry(0.036, 0.036, 0.16):ToModel()
    handleSm.material = MaterialLibrary.Get("wood")
    handleSm.castShadows = false
    local bladeNode = spatulaRoot:CreateChild("SpatulaBlade")
    bladeNode.position = Vector3(0.0, -0.008, 0.16)
    local bladeSm = bladeNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    bladeSm.model = BoxGeometry(0.11, 0.012, 0.18):ToModel()
    bladeSm.material = MaterialLibrary.Get("metal_brushed")
    bladeSm.castShadows = false
    spatulaRoot:SetDeepEnabled(false)
    self.spatulaRoot_ = spatulaRoot

    -- 4. 严格四件套：RigidBody -> CollisionShape(Capsule) -> KinematicCharacterController -> CharacterComponent
    local body = objectNode:CreateComponent("RigidBody") --[[@as RigidBody]]
    body:SetCollisionLayerAndMask(CollisionLayerCharacter, CollisionMaskCharacter)
    body:SetMass(1.0)
    body:SetLinearFactor(Vector3.ZERO)
    body:SetAngularFactor(Vector3.ZERO)
    body:SetCollisionEventMode(COLLISION_ALWAYS)
    self.body_ = body

    local shape = objectNode:CreateComponent("CollisionShape") --[[@as CollisionShape]]
    shape:SetCapsule(GameConfig.PLAYER.Radius * 2.0, GameConfig.PLAYER.Height, Vector3(0.0, 0.86, 0.0))

    local kcc = objectNode:CreateComponent("KinematicCharacterController") --[[@as KinematicCharacterController]]
    kcc:SetCollisionLayerAndMask(CollisionLayerKinematic, CollisionMaskKinematic)
    kcc:SetStepHeight(GameConfig.PLAYER.StepHeight)
    kcc:SetJumpSpeed(GameConfig.PLAYER.JumpSpeed)
    self.kcc_ = kcc

    local character = objectNode:CreateComponent("CharacterComponent") --[[@as CharacterComponent]]
    character:SetRunSpeed(GameConfig.PLAYER.RunSpeed)
    character:SetWalkSpeed(GameConfig.PLAYER.WalkSpeed)
    character:SetAirControlFactor(GameConfig.PLAYER.AirControlFactor)
    character:SetEnableWalkMode(GameConfig.PLAYER.EnableWalkMode)
    character.autoRotateToMoveDir = true
    character.rotationSpeed = GameConfig.PLAYER.RotationSpeed
    character.controls.yaw = self.cameraYaw_
    character.controls.pitch = self.cameraPitch_
    self.character_ = character

    -- 5. ThirdPersonCamera 5 模式平滑切镜（覆盖 Static + Platform，阻挡大墙/拱门横梁/孵化楼矮墙/边界围墙/纪念碑/岗亭，
    --    同时排除 Character/Kinematic 避免 NPC 与低矮摊车触发镜头抽搐）
    local camModes = {}
    for modeName, preset in pairs(GameConfig.CAMERA_MODES) do
        camModes[modeName] = {
            distance = preset.distance,
            offset = Vector3(preset.offset.x, preset.offset.y, preset.offset.z),
            fov = preset.fov,
        }
    end
    self.tpCamera_ = ThirdPersonCamera.Create(scene, {
        modes = camModes,
        initialMode = "explore",
        transitionSpeed = GameConfig.CAMERA_TRANSITION_SPEED,
        collisionMask = CollisionLayerStatic | CollisionLayerPlatform,
        minDistance = 1.6,
        nearClip = GameConfig.CAMERA_NEAR_CLIP,
        farClip = GameConfig.CAMERA_FAR_CLIP,
    })

    if renderer ~= nil then
        renderer:SetViewport(0, Viewport:new(scene, self.tpCamera_:GetCamera()))
    end

    return self
end

--- 强制清零主角移动控制位与 KCC 水平速度（跨年运镜/锁操控时调用）
function PlayerControllerInstance:_zeroMovement()
    self.moveInputX_ = 0.0
    self.moveInputZ_ = 0.0
    if self.character_ ~= nil then
        local controls = self.character_.controls
        controls:Set(CTRL_FORWARD, false)
        controls:Set(CTRL_BACK, false)
        controls:Set(CTRL_LEFT, false)
        controls:Set(CTRL_RIGHT, false)
        controls:Set(CTRL_JUMP, false)
        controls:Set(CTRL_RUN, false)
    end
    if self.kcc_ ~= nil then
        pcall(function()
            self.kcc_:SetWalkDirection(Vector3.ZERO)
            local vel = self.kcc_:GetLinearVelocity()
            self.kcc_:SetLinearVelocity(Vector3(0.0, math.min(0.0, vel.y), 0.0))
        end)
    end
end

--- 设置 2D 摇杆/移动输入 (moveX ∈ [-1,1] 左右, moveZ ∈ [-1,1] 前后)
--- 由 InputBridge 统一喂入，绝不在此重复读 KEY_W/A/S/D
---@param moveX number
---@param moveZ number
---@param isRunning? boolean
function PlayerControllerInstance:SetMoveInput(moveX, moveZ, isRunning)
    if self.flyoverActive_ or self.theaterActive_ then
        self:_zeroMovement()
        return
    end

    self.moveInputX_ = moveX or 0.0
    self.moveInputZ_ = moveZ or 0.0
    if math.abs(self.moveInputX_) > 0.12 or math.abs(self.moveInputZ_) > 0.12 then
        self.teleportSettleFrames_ = 0
        self.teleportSettlePos_ = nil
    end

    local controls = self.character_.controls
    local dead = 0.12
    controls:Set(CTRL_RIGHT, self.moveInputX_ > dead)
    controls:Set(CTRL_LEFT, self.moveInputX_ < -dead)
    controls:Set(CTRL_FORWARD, self.moveInputZ_ > dead)
    controls:Set(CTRL_BACK, self.moveInputZ_ < -dead)
    if isRunning ~= nil then
        controls:Set(CTRL_RUN, isRunning == true)
    end
end

--- 增量旋转视角（触屏划屏 / 鼠标右键拖动；P2-02 修复：永久尊重玩家手动俯仰角，不再 2 秒强行回弹）
---@param deltaYaw number
---@param deltaPitch number
function PlayerControllerInstance:AddCameraLook(deltaYaw, deltaPitch)
    if self.flyoverActive_ or self.cameraOverride_ or self.theaterActive_ then
        return
    end
    local preset = GameConfig.CAMERA_MODES[self.cameraMode_] or GameConfig.CAMERA_MODES.explore
    self.cameraYaw_ = self.cameraYaw_ + (deltaYaw or 0.0)
    if deltaPitch ~= nil and math.abs(deltaPitch) > 0.01 then
        self.cameraPitch_ = Clamp(self.cameraPitch_ + deltaPitch, preset.minPitch, preset.maxPitch)
        self.targetPitch_ = self.cameraPitch_
        if self.cameraMode_ == "explore" then
            self.exploreManualPitch_ = self.cameraPitch_
        end
    end
    self.character_.controls.yaw = self.cameraYaw_
    self.character_.controls.pitch = self.cameraPitch_
end

--- 平滑切换相机模式 ("explore" | "stall_work" | "office_build" | "dialogue" | "era_flyover")
---@param modeName string
function PlayerControllerInstance:SetCameraMode(modeName)
    local preset = GameConfig.CAMERA_MODES[modeName]
    if preset == nil then
        return
    end
    self.cameraOverride_ = false
    if self.cameraMode_ ~= modeName then
        self.cameraMode_ = modeName
        self.tpCamera_:SetMode(modeName)
        if modeName == "explore" and self.exploreManualPitch_ ~= nil then
            self.targetPitch_ = Clamp(self.exploreManualPitch_, preset.minPitch, preset.maxPitch)
        else
            self.targetPitch_ = preset.defaultPitch
        end
    end
end

--- 获取当前相机模式
---@return string
function PlayerControllerInstance:GetCameraMode()
    return self.cameraMode_
end

--- 循环切换常用游玩视角（底部 HUD [视角] 快捷按钮）
---@return string newMode
function PlayerControllerInstance:CycleCameraMode()
    local nextMode = "explore"
    if self.cameraMode_ == "explore" then
        nextMode = "office_build"
    elseif self.cameraMode_ == "office_build" then
        nextMode = "stall_work"
    else
        nextMode = "explore"
    end
    self:SetCameraMode(nextMode)
    return nextMode
end

--- 启动跨年 4 秒 3D 俯瞰环绕运镜（MQ_10 2015->2018；期间彻底锁死主角移动与 KCC 水平速度）
---@param duration? number
---@param center? Vector3
---@param onFinish? fun()
function PlayerControllerInstance:StartEraFlyover(duration, center, onFinish)
    self.flyoverActive_ = true
    self.flyoverElapsed_ = 0.0
    self.flyoverDuration_ = math.max(1.0, tonumber(duration) or 4.0)
    self.flyoverCenter_ = center or Vector3(0.0, 1.5, 0.0)
    self.flyoverOnFinish_ = onFinish
    self.cameraOverride_ = false
    self:_zeroMovement()
    self:SetCameraMode("era_flyover")
end

--- 是否处于跨年 3D 俯瞰运镜中（供 main.lua 联动锁定 UI 与输入）
---@return boolean
function PlayerControllerInstance:IsFlyoverActive()
    return self.flyoverActive_ == true
end

--- 设置是否双手端起 3D 食材箱
---@param carrying boolean
function PlayerControllerInstance:SetCarryingBox(carrying)
    self.carryingBox_ = (carrying == true)
    if self.carryBoxNode_ ~= nil then
        self.carryBoxNode_:SetDeepEnabled(self.carryingBox_)
    end
end

---@return boolean
function PlayerControllerInstance:IsCarryingBox()
    return self.carryingBox_
end

--- 设置已解锁的外扩街区权限（默认全 false 时与原核心 -29..29 边界 100% 一致）
---@param unlocked table|nil { west?: boolean, east?: boolean, north?: boolean }
function PlayerControllerInstance:SetUnlockedDistricts(unlocked)
    local src = type(unlocked) == "table" and unlocked or {}
    if type(src.world) == "table" and type(src.world.unlocked_districts) == "table" then
        src = src.world.unlocked_districts
    end
    self.unlockedDistricts_ = {
        west = (src.west == true),
        east = (src.east == true),
        north = (src.north == true),
    }
end

--- 获取当前外扩街区放行权限副本
---@return { west: boolean, east: boolean, north: boolean }
function PlayerControllerInstance:GetUnlockedDistricts()
    local u = self.unlockedDistricts_ or {}
    return {
        west = (u.west == true),
        east = (u.east == true),
        north = (u.north == true),
    }
end

--- 按核心区 + 已解锁外扩走廊的并集，计算最近合法平面坐标与越界偏差（严格有界 ≤ ±47.5）
---@param x number
---@param z number
---@return number clampedX, number clampedZ, number maxAxisOverflow
function PlayerControllerInstance:_clampPlayableXZ(x, z)
    local px = tonumber(x) or 0.0
    local pz = tonumber(z) or 0.0
    local b = GameConfig.PLAYER.WorldClamp
    local u = self.unlockedDistricts_ or {}

    -- 核心内环基础矩形
    local bestX = Clamp(px, b.minX, b.maxX)
    local bestZ = Clamp(pz, b.minZ, b.maxZ)
    local dx0 = px - bestX
    local dz0 = pz - bestZ
    local bestDistSq = dx0 * dx0 + dz0 * dz0
    local bestOverflow = math.max(math.abs(dx0), math.abs(dz0))

    -- 快速路径：全未解锁或已处于核心矩形内部
    if (not u.west and not u.east and not u.north) or bestDistSq <= 0.0 then
        return bestX, bestZ, bestOverflow
    end

    local function testWing(minX, maxX, minZ, maxZ)
        local qx = Clamp(px, minX, maxX)
        local qz = Clamp(pz, minZ, maxZ)
        local dx = px - qx
        local dz = pz - qz
        local dSq = dx * dx + dz * dz
        if dSq < bestDistSq then
            bestDistSq = dSq
            bestX = qx
            bestZ = qz
            bestOverflow = math.max(math.abs(dx), math.abs(dz))
        end
    end

    if u.west then
        testWing(OUTER_WEST_MIN_X, b.minX, OUTER_EW_MIN_Z, OUTER_EW_MAX_Z)
    end
    if u.east then
        testWing(b.maxX, OUTER_EAST_MAX_X, OUTER_EW_MIN_Z, OUTER_EW_MAX_Z)
    end
    if u.north then
        testWing(OUTER_NORTH_MIN_X, OUTER_NORTH_MAX_X, b.maxZ, OUTER_NORTH_MAX_Z)
    end

    -- 绝对有界兜底：无论如何绝不超过 ±47.5
    bestX = Clamp(bestX, OUTER_WEST_MIN_X, OUTER_EAST_MAX_X)
    bestZ = Clamp(bestZ, b.minZ, OUTER_NORTH_MAX_Z)
    return bestX, bestZ, bestOverflow
end

--- 内部：同步复位 Node、RigidBody 与 KCC 物理位置、速度与接触状态
---@param targetPos Vector3
---@param yaw? number
function PlayerControllerInstance:_applyTeleportTransform(targetPos, yaw)
    local targetRot = (yaw ~= nil) and Quaternion(0.0, yaw, 0.0) or nil
    self.node_.position = targetPos
    if targetRot ~= nil then
        self.cameraYaw_ = yaw
        self.node_.rotation = targetRot
        self.character_.controls.yaw = yaw
    end

    -- 同步复位 RigidBody 位置、速度、外力与 broadphase 接触对，避免贴墙/碰撞状态下被物理步拉回旧位
    if self.body_ ~= nil then
        pcall(function()
            self.body_:SetLinearVelocity(Vector3.ZERO)
            self.body_:SetAngularVelocity(Vector3.ZERO)
            self.body_:ResetForces()
            self.body_:SetPosition(targetPos)
            if targetRot ~= nil then
                self.body_:SetRotation(targetRot)
            end
            self.body_:ReAddBodyToWorld()
        end)
    end

    if self.kcc_ ~= nil then
        pcall(function()
            self.kcc_:SetWalkDirection(Vector3.ZERO)
            self.kcc_:SetLinearVelocity(Vector3.ZERO)
            self.kcc_:SetAngularVelocity(Vector3.ZERO)
            self.kcc_:Warp(targetPos)
        end)
    end
end

--- 安全瞬移主角（同步更新 Node、RigidBody 与 KCC 物理位置并清零速度/外力，按已解锁外扩街区做有界夹紧）
---@param x number
---@param z number
---@param yaw? number
function PlayerControllerInstance:Teleport(x, z, yaw)
    local cx, cz = self:_clampPlayableXZ(x, z)
    local targetPos = Vector3(cx, 0.12, cz)
    self:_applyTeleportTransform(targetPos, yaw)
    -- 瞬移后 3 帧内若因残留物理接触回弹 >1.5m 且无新移动输入，自动补正到目标位
    self.teleportSettlePos_ = targetPos
    self.teleportSettleFrames_ = 3
end

--- 快捷通勤瞬移（供中心十字路口快捷通勤站牌与 HUD [通勤] 使用：立即清空速度/碰撞残留并有界瞬移）
---@param x number
---@param z number
---@param yaw? number
function PlayerControllerInstance:TeleportTo(x, z, yaw)
    self:_zeroMovement()
    self:Teleport(x, z, yaw)
end

--- 让主角与相机朝向某水平点（用于对话特写或截图构图）
---@param x number
---@param z number
function PlayerControllerInstance:LookAtPoint(x, z)
    local p = self.node_.position
    local dx = x - p.x
    local dz = z - p.z
    if dx * dx + dz * dz < 0.001 then
        return
    end
    local yawDeg = math.deg(math.atan(dx, dz))
    self.node_.rotation = Quaternion(0.0, yawDeg, 0.0)
end

--- 直接设置镜头角度（供 QA 截图预设脚本精确定位构图，不破坏后续操控）
---@param yaw number
---@param pitch number
function PlayerControllerInstance:SetCameraAngles(yaw, pitch)
    self.cameraOverride_ = false
    self.cameraYaw_ = yaw
    self.cameraPitch_ = pitch
    self.targetPitch_ = pitch
    self.character_.controls.yaw = yaw
    self.character_.controls.pitch = pitch
end

--- 临时锁定自定义相机机位与注视点（用于开场展示/多角度 QA 验收截图）
---@param camPos Vector3
---@param lookTarget Vector3
---@param fov? number
function PlayerControllerInstance:SetCustomCameraShot(camPos, lookTarget, fov)
    self.cameraOverride_ = true
    local camNode = self.tpCamera_:GetNode()
    camNode.position = camPos
    camNode:LookAt(lookTarget)
    if fov ~= nil then
        self.tpCamera_:GetCamera().fov = fov
    end
end

--- 内部：检测候选过肩机位到目标区间及左右视锥边线是否被大墙/纪念碑石墩遮挡
---@param camPos Vector3
---@param lookPt Vector3
---@param rightVec Vector3
---@return number hitPenalty 0=完全通透，越大表示遮挡越近越重
function PlayerControllerInstance:_scoreTheaterShotObstruction(camPos, lookPt, rightVec)
    if self.scene_ == nil then
        return 0.0
    end
    ---@type PhysicsWorld|nil
    local pw = self.scene_:GetComponent("PhysicsWorld") --[[@as PhysicsWorld|nil]]
    if pw == nil then
        return 0.0
    end
    local mask = CollisionLayerStatic + CollisionLayerPlatform
    local penalty = 0.0
    -- 1. 双向射线检测：中心视线 + 左右 1/3 宽银幕视锥边线（彻底揪出贴镜纪念碑石柱挡屏！）
    local probes = {
        { a = lookPt, b = camPos, weight = 10.0 },
        { a = camPos, b = lookPt + rightVec * 1.15, weight = 6.0 },
        { a = camPos, b = lookPt - rightVec * 1.15, weight = 4.0 },
        { a = camPos + rightVec * 0.65, b = lookPt + rightVec * 1.35, weight = 7.0 },
        { a = camPos - rightVec * 0.65, b = lookPt - rightVec * 1.35, weight = 5.0 },
    }
    local rayFn = pw.RaycastSingle
    if type(rayFn) ~= "function" then
        return penalty
    end
    for i = 1, #probes do
        local pr = probes[i]
        local diff = pr.b - pr.a
        local len = diff:Length()
        if len > 0.15 then
            local okRay, res = pcall(function()
                return rayFn(pw, Ray(pr.a, diff / len), len, mask)
            end)
            if okRay and res ~= nil and res.body ~= nil then
                local hitNode = res.body:GetNode()
                local hitName = hitNode ~= nil and tostring(hitNode.name or "") or ""
                -- 忽略玩家自身与地面，严抓建筑/纪念碑石柱/挡墙
                if hitName ~= "Player" and hitName ~= "Col_MainFloor" then
                    local closeness = math.max(0.25, 1.0 - (tonumber(res.distance) or len) / math.max(len, 0.2))
                    penalty = penalty + pr.weight * (1.0 + closeness)
                end
            end
        end
    end
    -- 2. 额外距南门纪念碑中心 (-9.5, -12.5) 贴镜安全距离惩罚，杜绝近距灰石块抢占右 1/3 屏幕
    local mdx = camPos.x - (-9.5)
    local mdz = camPos.z - (-12.5)
    local monDist = math.sqrt(mdx * mdx + mdz * mdz)
    if monDist < 3.4 then
        penalty = penalty + (3.4 - monDist) * 8.0
    end
    return penalty
end

--- 计算过肩电影剧场机位（适配上 66% 3D 透出 + 下 34% 宽银幕字幕带；自动避开纪念碑石墩与墙体遮挡）
---@param targetPos Vector3|table|nil
function PlayerControllerInstance:_computeTheaterShot(targetPos)
    local pPos = self.node_.position
    local tPos
    if targetPos ~= nil then
        tPos = GameConfig.ToVector3(targetPos, pPos.x, 0.0, pPos.z + 2.4)
    else
        local yawRad = math.rad(self.node_.worldRotation:YawAngle())
        tPos = Vector3(pPos.x + math.sin(yawRad) * 2.4, pPos.y, pPos.z + math.cos(yawRad) * 2.4)
    end
    self.theaterTargetPos_ = tPos

    local dx = tPos.x - pPos.x
    local dz = tPos.z - pPos.z
    local dist = math.sqrt(dx * dx + dz * dz)
    local fx, fz
    if dist > 0.15 then
        fx = dx / dist
        fz = dz / dist
        self:LookAtPoint(tPos.x, tPos.z)
    else
        local yawRad = math.rad(self.cameraYaw_)
        fx = math.sin(yawRad)
        fz = math.cos(yawRad)
    end
    -- 左手 Y-Up 右向量 = (fz, 0, -fx)
    local rx = fz
    local rz = -fx
    local rightVec = Vector3(rx, 0.0, rz)

    local midX = pPos.x * 0.25 + tPos.x * 0.75
    local midZ = pPos.z * 0.25 + tPos.z * 0.75
    local baseLook = Vector3(midX, math.max(pPos.y, tPos.y) + 1.20, midZ)

    -- 依次评估 4 组电影过肩候选取景（右肩标准 -> 左肩避障 -> 紧凑左肩微偏开阔侧 -> 紧凑右肩），优先选 0 遮挡机位
    local candidates = {
        {
            pos = Vector3(pPos.x - fx * 2.30 + rx * 1.02, pPos.y + 1.72, pPos.z - fz * 2.30 + rz * 1.02),
            look = baseLook,
        },
        {
            pos = Vector3(pPos.x - fx * 2.15 - rx * 1.15, pPos.y + 1.74, pPos.z - fz * 2.15 - rz * 1.15),
            look = Vector3(midX - rx * 0.32, baseLook.y, midZ - rz * 0.32),
        },
        {
            pos = Vector3(pPos.x - fx * 1.72 - rx * 1.38, pPos.y + 1.74, pPos.z - fz * 1.72 - rz * 1.38),
            look = Vector3(midX - rx * 0.56, baseLook.y + 0.04, midZ - rz * 0.56),
        },
        {
            pos = Vector3(pPos.x - fx * 1.72 + rx * 1.28, pPos.y + 1.74, pPos.z - fz * 1.72 + rz * 1.28),
            look = Vector3(midX + rx * 0.42, baseLook.y + 0.04, midZ + rz * 0.42),
        },
    }

    local best = candidates[1]
    local bestScore = 1e9
    for i = 1, #candidates do
        local c = candidates[i]
        local sc = self:_scoreTheaterShotObstruction(c.pos, c.look, rightVec)
        if sc < bestScore then
            bestScore = sc
            best = c
            if sc <= 0.01 then
                break
            end
        end
    end

    self.theaterDesiredPos_ = best.pos
    self.theaterDesiredLook_ = best.look
end

--- 进入宽银幕过肩电影剧场运镜（平滑推进特写，并清零角色移动）
---@param targetPos? Vector3|table|nil 对话对象世界坐标（缺省取主角前方 2.4m）
---@param snap? boolean true 时立刻到位（用于跨区瞬间切镜或验收截屏）
function PlayerControllerInstance:EnterTheaterCamera(targetPos, snap)
    if self.flyoverActive_ then
        return
    end
    if not self.theaterActive_ then
        self.theaterPrevMode_ = self.cameraMode_
        local camNode = self.tpCamera_:GetNode()
        self.theaterCurrentPos_ = Vector3(camNode.position.x, camNode.position.y, camNode.position.z)
        local p = self.node_.position
        self.theaterCurrentLook_ = Vector3(p.x, p.y + 1.35, p.z)
        self.theaterElapsed_ = 0.0
    end
    self.theaterActive_ = true
    self.cameraOverride_ = false
    self:_zeroMovement()
    self:_computeTheaterShot(targetPos)
    if snap == true then
        self.theaterCurrentPos_ = Vector3(self.theaterDesiredPos_.x, self.theaterDesiredPos_.y, self.theaterDesiredPos_.z)
        self.theaterCurrentLook_ = Vector3(self.theaterDesiredLook_.x, self.theaterDesiredLook_.y, self.theaterDesiredLook_.z)
        local camNode = self.tpCamera_:GetNode()
        camNode.position = self.theaterCurrentPos_
        camNode:LookAt(self.theaterCurrentLook_)
        self.tpCamera_:GetCamera().fov = 40.0
    end
end

--- 剧场演出中途切换镜头注视目标（平滑摆镜到下一位说话角色）
---@param targetPos Vector3|table|nil
function PlayerControllerInstance:UpdateTheaterTarget(targetPos)
    if not self.theaterActive_ then
        return
    end
    self:_computeTheaterShot(targetPos)
end

--- 退出电影剧场运镜，平滑回归原游玩相机模式
function PlayerControllerInstance:ExitTheaterCamera()
    if not self.theaterActive_ then
        return
    end
    self.theaterActive_ = false
    local restoreMode = self.theaterPrevMode_ or "explore"
    local preset = GameConfig.CAMERA_MODES[restoreMode] or GameConfig.CAMERA_MODES.explore
    self.tpCamera_:GetCamera().fov = preset.fov
    self:SetCameraMode(restoreMode)
end

---@return boolean
function PlayerControllerInstance:IsTheaterCameraActive()
    return self.theaterActive_ == true
end

--- 触发阻尼镜头微震（完美翻面/连击/火漆盖章/烟火 Fever）
---@param intensity number 震幅（推荐 0.05..0.16）
---@param duration? number 持续秒数（推荐 0.10..0.28）
function PlayerControllerInstance:TriggerScreenShake(intensity, duration)
    local mag = math.max(0.0, math.min(0.28, tonumber(intensity) or 0.06))
    local dur = math.max(0.04, math.min(0.45, tonumber(duration) or 0.14))
    if mag >= self.shakeIntensity_ or self.shakeRemaining_ <= 0.0 then
        self.shakeIntensity_ = mag
        self.shakeDuration_ = dur
        self.shakeRemaining_ = dur
    end
end

--- 赛道 C：主角随 6 大篇章成长自动换装（2015 烟火围裙装 -> 2018 深蓝潮酷夹克 -> 2020 防风外套口罩 -> 2023 利落极简西装 -> 2030/2035 沉稳长风衣）
---@param year integer
function PlayerControllerInstance:ApplyEraOutfit(year)
    local yr = math.floor(tonumber(year) or 2015)
    local key = "era_2015"
    if yr >= 2030 then
        key = "era_2030"
    elseif yr >= 2023 then
        key = "era_2023"
    elseif yr >= 2020 then
        key = "era_2020"
    elseif yr >= 2018 then
        key = "era_2018"
    end
    self.currentEraOutfitKey_ = key

    local cfg = PLAYER_ERA_OUTFITS[key] or PLAYER_ERA_OUTFITS.era_2015
    local topMat = MaterialLibrary.GetOutfitMaterial(cfg.top[1], cfg.top[2], cfg.top[3])
    local botMat = MaterialLibrary.GetOutfitMaterial(cfg.bottom[1], cfg.bottom[2], cfg.bottom[3])
    local hairMat = MaterialLibrary.GetOutfitMaterial(cfg.hair[1], cfg.hair[2], cfg.hair[3])
    local shoeMat = MaterialLibrary.GetOutfitMaterial(cfg.shoes[1], cfg.shoes[2], cfg.shoes[3])

    if self.outfitTarget_ ~= nil then
        MaterialLibrary.SetCachedOutfit(self.outfitTarget_, topMat, botMat)
    end
    for _, slot in ipairs(self.hairSlots_ or {}) do
        pcall(function() slot.model:SetMaterial(slot.index, hairMat) end)
    end
    for _, slot in ipairs(self.shoeSlots_ or {}) do
        pcall(function() slot.model:SetMaterial(slot.index, shoeMat) end)
    end
    if type(self.outfitVariants_) == "table" then
        for k, node in pairs(self.outfitVariants_) do
            node:SetDeepEnabled(k == key)
        end
    end
    -- 2020 细雨保供篇章为主角自动撑起透明雨伞（不遮脸且雨夜零干站淋雨穿帮）
    if self.rainUmbrellaNode_ ~= nil then
        self.rainUmbrellaNode_:SetDeepEnabled(key == "era_2020")
    end
end

--- 开关主角右手程序化烤冷面铁铲可见性
---@param visible boolean
function PlayerControllerInstance:SetSpatulaVisible(visible)
    if self.spatulaRoot_ ~= nil then
        self.spatulaRoot_:SetDeepEnabled(visible == true)
    end
end

--- 触发主角翻面/加料/刷酱时的铁铲翻转程序化弹跳插值
---@param isFever? boolean
function PlayerControllerInstance:TriggerSpatulaFlip(isFever)
    if self.spatulaRoot_ ~= nil and not self.spatulaRoot_.enabled then
        self.spatulaRoot_:SetDeepEnabled(true)
    end
    self.spatulaFlipDuration_ = isFever and 0.22 or 0.28
    self.spatulaFlipTimer_ = self.spatulaFlipDuration_
    self.spatulaFeverPunch_ = (isFever == true)
end

--- 解除自定义静态机位，回归 ThirdPersonCamera 跟随
function PlayerControllerInstance:ClearCustomCameraShot()
    self.cameraOverride_ = false
    self.theaterActive_ = false
end

--- 逻辑帧更新（Update 中调用）
---@param dt number
function PlayerControllerInstance:Update(dt)
    if self.flyoverActive_ or self.theaterActive_ then
        self:_zeroMovement()
    end

    local lerpT = math.min(1.0, dt * 6.0)
    if math.abs(self.targetPitch_ - self.cameraPitch_) > 0.01 then
        self.cameraPitch_ = self.cameraPitch_ + (self.targetPitch_ - self.cameraPitch_) * lerpT
    end

    -- 推进铁铲翻转与微幅身体弹跳动画
    if self.spatulaFlipTimer_ > 0.0 then
        self.spatulaFlipTimer_ = math.max(0.0, self.spatulaFlipTimer_ - dt)
        local p = 1.0 - (self.spatulaFlipTimer_ / math.max(0.01, self.spatulaFlipDuration_))
        local arc = math.sin(p * math.pi)
        if self.spatulaRoot_ ~= nil then
            local lift = arc * (self.spatulaFeverPunch_ and 0.22 or 0.14)
            local pitchAngle = -arc * (self.spatulaFeverPunch_ and 88.0 or 62.0)
            local rollAngle = math.sin(p * math.pi * 2.0) * 28.0
            self.spatulaRoot_.position = Vector3(0.32, 1.02 + lift, 0.42 + arc * 0.10)
            self.spatulaRoot_.rotation = Quaternion(pitchAngle, 0.0, rollAngle)
        end
        if self.modelNode_ ~= nil then
            local hop = arc * (self.spatulaFeverPunch_ and 0.08 or 0.04)
            self.modelNode_.position = Vector3(0.0, hop, 0.0)
            if self.outfitRoot_ ~= nil then
                self.outfitRoot_.position = Vector3(0.0, hop, 0.0)
            end
        end
    else
        if self.spatulaRoot_ ~= nil then
            self.spatulaRoot_.position = Vector3(0.32, 1.02, 0.42)
            self.spatulaRoot_.rotation = Quaternion.IDENTITY
        end
        if self.modelNode_ ~= nil and self.modelNode_.position.y > 0.001 then
            self.modelNode_.position = Vector3.ZERO
        end
        if self.outfitRoot_ ~= nil and self.outfitRoot_.position.y > 0.001 then
            self.outfitRoot_.position = Vector3.ZERO
        end
    end

    self.character_.controls.yaw = self.cameraYaw_
    self.character_.controls.pitch = self.cameraPitch_

    -- 瞬移防回弹守卫：若物理步在无新移动输入时将角色拉回旧碰撞区（水平偏离 >1.5m），自动补正
    if self.teleportSettleFrames_ > 0 and self.teleportSettlePos_ ~= nil then
        self.teleportSettleFrames_ = self.teleportSettleFrames_ - 1
        local curPos = self.node_.position
        local dx = curPos.x - self.teleportSettlePos_.x
        local dz = curPos.z - self.teleportSettlePos_.z
        if (dx * dx + dz * dz) > 2.25 then
            self:_applyTeleportTransform(self.teleportSettlePos_, nil)
        end
        if self.teleportSettleFrames_ <= 0 then
            self.teleportSettlePos_ = nil
        end
    end

    -- 防止极端物理情况下越出核心/已解锁外扩有界安全边界（绝对不超过 ±47.5）或掉落 y < -0.6
    local pos = self.node_.position
    local cx, cz, overflow = self:_clampPlayableXZ(pos.x, pos.z)
    local outOfHardCap = (pos.x < OUTER_WEST_MIN_X - 0.6)
        or (pos.x > OUTER_EAST_MAX_X + 0.6)
        or (pos.z > OUTER_NORTH_MAX_Z + 0.6)
    if pos.y < -0.6 or overflow > 1.0 or outOfHardCap then
        self:Teleport(cx, cz)
    end
end

--- 后更新（PostUpdate 中调用：驱动 FSM 动画参数 + 更新 ThirdPersonCamera）
---@param dt number
function PlayerControllerInstance:PostUpdate(dt)
    -- 1. 驱动 AnimationStateMachine 参数
    if self.stateMachine_ ~= nil then
        local moveSpeed = self.character_:GetMoveSpeed()
        local isGrounded = self.character_:IsOnGround()
        local isJumping = self.character_:IsJumping()
        if self.character_:IsJumpStarted() then
            self.stateMachine_:SetTrigger("jump")
        end
        local effectiveGrounded = isGrounded and not isJumping
        self.stateMachine_:SetFloat("moveSpeed", moveSpeed)
        self.stateMachine_:SetBool("isGrounded", effectiveGrounded)
    end

    -- 2. 更新相机
    if self.cameraOverride_ then
        return
    end

    if self.flyoverActive_ then
        self:_zeroMovement()
        self.flyoverElapsed_ = self.flyoverElapsed_ + dt
        local t = math.min(1.0, self.flyoverElapsed_ / self.flyoverDuration_)
        local angleRad = math.rad(-140.0 + t * 220.0)
        local radius = 21.0 - t * 3.0
        local camPos = Vector3(
            self.flyoverCenter_.x + math.sin(angleRad) * radius,
            13.5 - t * 2.5,
            self.flyoverCenter_.z + math.cos(angleRad) * radius
        )
        local camNode = self.tpCamera_:GetNode()
        camNode.position = camPos
        camNode:LookAt(self.flyoverCenter_)
        self.tpCamera_:GetCamera().fov = 50.0
        if t >= 1.0 then
            self.flyoverActive_ = false
            self:_zeroMovement()
            self:SetCameraMode("explore")
            local cb = self.flyoverOnFinish_
            self.flyoverOnFinish_ = nil
            if type(cb) == "function" then
                cb()
            end
        end
        return
    end

    if self.theaterActive_ then
        self:_zeroMovement()
        self.theaterElapsed_ = self.theaterElapsed_ + dt
        local smooth = math.min(1.0, dt * 6.5)
        self.theaterCurrentPos_ = self.theaterCurrentPos_:Lerp(self.theaterDesiredPos_, smooth)
        self.theaterCurrentLook_ = self.theaterCurrentLook_:Lerp(self.theaterDesiredLook_, smooth)
        -- 极轻手持呼吸感，提升宽银幕实景剧场电影质感
        local swayX = math.sin(self.theaterElapsed_ * 1.15) * 0.032
        local swayY = math.cos(self.theaterElapsed_ * 0.85) * 0.018
        local camNode = self.tpCamera_:GetNode()
        camNode.position = Vector3(
            self.theaterCurrentPos_.x + swayX,
            self.theaterCurrentPos_.y + swayY,
            self.theaterCurrentPos_.z
        )
        camNode:LookAt(self.theaterCurrentLook_)
        local cam = self.tpCamera_:GetCamera()
        cam.fov = cam.fov + (40.0 - cam.fov) * smooth
        return
    end

    self.tpCamera_:Update(dt, self.node_, self.cameraYaw_, self.cameraPitch_)

    -- 阻尼微震叠乘在 ThirdPersonCamera 之后，绝不与碰撞回拉冲突
    if self.shakeRemaining_ > 0.0 then
        self.shakeClock_ = self.shakeClock_ + dt
        self.shakeRemaining_ = math.max(0.0, self.shakeRemaining_ - dt)
        local ratio = self.shakeRemaining_ / math.max(0.001, self.shakeDuration_)
        local amp = self.shakeIntensity_ * ratio * ratio
        local t = self.shakeClock_ * 52.0
        local camNode = self.tpCamera_:GetNode()
        local cp = camNode.position
        camNode.position = Vector3(
            cp.x + math.sin(t) * amp,
            cp.y + math.cos(t * 1.43) * amp * 0.72,
            cp.z + math.sin(t * 0.89) * amp * 0.35
        )
    end
end

---@return Vector3
function PlayerControllerInstance:GetPosition()
    return self.node_.position
end

---@return number
function PlayerControllerInstance:GetYaw()
    return self.node_.worldRotation:YawAngle()
end

---@return Camera
function PlayerControllerInstance:GetCamera()
    return self.tpCamera_:GetCamera()
end

---@return Node
function PlayerControllerInstance:GetCameraNode()
    return self.tpCamera_:GetNode()
end

---@return Node
function PlayerControllerInstance:GetNode()
    return self.node_
end

---@return CharacterComponent
function PlayerControllerInstance:GetCharacter()
    return self.character_
end

---@return Controls
function PlayerControllerInstance:GetControls()
    return self.character_.controls
end

return PlayerController
