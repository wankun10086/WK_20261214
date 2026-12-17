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
local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

---@class PlayerControllerInstance
---@field scene_ Scene
---@field node_ Node
---@field modelNode_ Node
---@field carryBoxNode_ Node
---@field body_ RigidBody
---@field kcc_ KinematicCharacterController
---@field character_ CharacterComponent
---@field stateMachine_ AnimationStateMachine|nil
---@field tpCamera_ ThirdPersonCameraInstance
---@field cameraMode_ string
---@field cameraYaw_ number
---@field cameraPitch_ number
---@field targetPitch_ number
---@field manualPitchTimer_ number
---@field flyoverActive_ boolean
---@field flyoverElapsed_ number
---@field flyoverDuration_ number
---@field flyoverOnFinish_ fun()|nil
---@field flyoverCenter_ Vector3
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
    self.manualPitchTimer_ = 0.0
    self.flyoverActive_ = false
    self.flyoverElapsed_ = 0.0
    self.flyoverDuration_ = 4.0
    self.flyoverOnFinish_ = nil
    self.flyoverCenter_ = Vector3(0.0, 1.0, 0.0)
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

    -- 赋予主角青春天蓝夹克 + 深靛蓝长裤（精准替换上衣与下装槽位，彻底去除 #30 球衣并保留肤色/发型/鞋履）
    MaterialLibrary.ApplyCharacterOutfit(
        modelNode,
        MaterialLibrary.GetOutfitMaterial(0.22, 0.56, 0.88),
        MaterialLibrary.GetOutfitMaterial(0.15, 0.22, 0.35)
    )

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
    if self.flyoverActive_ then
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

--- 增量旋转视角（触屏划屏 / 鼠标右键拖动）
---@param deltaYaw number
---@param deltaPitch number
function PlayerControllerInstance:AddCameraLook(deltaYaw, deltaPitch)
    if self.flyoverActive_ or self.cameraOverride_ then
        return
    end
    local preset = GameConfig.CAMERA_MODES[self.cameraMode_] or GameConfig.CAMERA_MODES.explore
    self.cameraYaw_ = self.cameraYaw_ + (deltaYaw or 0.0)
    if deltaPitch ~= nil and math.abs(deltaPitch) > 0.01 then
        self.cameraPitch_ = Clamp(self.cameraPitch_ + deltaPitch, preset.minPitch, preset.maxPitch)
        self.targetPitch_ = self.cameraPitch_
        self.manualPitchTimer_ = 2.0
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
        self.targetPitch_ = preset.defaultPitch
        self.manualPitchTimer_ = 0.0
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

--- 解除自定义静态机位，回归 ThirdPersonCamera 跟随
function PlayerControllerInstance:ClearCustomCameraShot()
    self.cameraOverride_ = false
end

--- 逻辑帧更新（Update 中调用）
---@param dt number
function PlayerControllerInstance:Update(dt)
    if self.flyoverActive_ then
        self:_zeroMovement()
    end

    if self.manualPitchTimer_ > 0.0 then
        self.manualPitchTimer_ = math.max(0.0, self.manualPitchTimer_ - dt)
    else
        local lerpT = math.min(1.0, dt * 5.0)
        self.cameraPitch_ = self.cameraPitch_ + (self.targetPitch_ - self.cameraPitch_) * lerpT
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

    self.tpCamera_:Update(dt, self.node_, self.cameraYaw_, self.cameraPitch_)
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
