-- ============================================================================
-- scripts/world/QuestVisualGuide.lua
-- 3D 空间任务引导：
--   1. 发光建造/交互地面圈（RingGeometry 绕 X 转 +90° 朝上，含内圈进度填充）
--   2. 垂直任务/跨年光柱（半透明敞口圆筒 + 呼吸动画）
--   3. 主角脚底水平 3D 任务导航箭头（距离 > 2.5m 时指向当前追踪目标）
-- 全部节点打 NoStaticMerge 标签且 castShadows = false
-- ============================================================================

local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local okWL_, WorldLayout = pcall(require, "data.world_layout")
if not okWL_ then
    WorldLayout = nil
end

--- 将 Vector3 / 坐标表 / world_layout.POINTS 地标键统一解析为 Vector3
---@param posOrKey Vector3|table|string|nil
---@return Vector3|nil
local function resolveTargetVector(posOrKey)
    if posOrKey == nil then
        return nil
    end
    if type(posOrKey) == "string" then
        if WorldLayout ~= nil and type(WorldLayout.GetPoint) == "function" then
            local pt = WorldLayout.GetPoint(posOrKey)
            if pt ~= nil then
                return GameConfig.ToVector3(pt, 0.0, 0.0, 0.0)
            end
        end
        if GameConfig.DEFAULT_POINTS[posOrKey] ~= nil then
            return GameConfig.ToVector3(GameConfig.DEFAULT_POINTS[posOrKey], 0.0, 0.0, 0.0)
        end
        return nil
    end
    return GameConfig.ToVector3(posOrKey, 0.0, 0.0, 0.0)
end

---@class GuideRingEntry
---@field id string
---@field root Node
---@field outerNode Node
---@field fillNode Node
---@field pillarNode Node|nil
---@field baseScale number
---@field radius number
---@field visible boolean
---@field progress number

---@class QuestVisualGuideInstance
---@field scene_ Scene
---@field root_ Node
---@field rings_ table<string, GuideRingEntry>
---@field mainBeaconNode_ Node
---@field mainBeaconPillarNode_ Node
---@field mainBeaconModel_ StaticModel
---@field mainBeaconRing_ Node
---@field mainBeaconVisible_ boolean
---@field mainBeaconPillarShown_ boolean
---@field arrowRoot_ Node
---@field arrowVisual_ Node
---@field trackedTarget_ Vector3|nil
---@field lastPlayerPos_ Vector3|nil
---@field elapsed_ number
---@field presetMats_ table<string, { ring: Material, fill: Material, pillar: Material }>
local QuestVisualGuideInstance = {}
QuestVisualGuideInstance.__index = QuestVisualGuideInstance

---@class QuestVisualGuide
local QuestVisualGuide = {}

local PRESET_COLORS = {
    gold = { color = Color(1.0, 0.82, 0.24, 1.0), emissive = Vector3(2.8, 1.9, 0.38) },
    cyan = { color = Color(0.28, 0.82, 1.0, 1.0), emissive = Vector3(0.45, 2.2, 3.2) },
    green = { color = Color(0.30, 0.94, 0.50, 1.0), emissive = Vector3(0.42, 2.6, 0.95) },
    urgent = { color = Color(1.0, 0.34, 0.24, 1.0), emissive = Vector3(3.2, 0.65, 0.35) },
    era = { color = Color(0.96, 0.72, 1.0, 1.0), emissive = Vector3(2.6, 1.5, 3.4) },
}

-- 孵化楼 101 围墙与西门洞几何常量（精确对齐 StreetBuilder 矮墙碰撞盒）
local OFFICE_MIN_X = 13.25
local OFFICE_MAX_X = 26.80
local OFFICE_MIN_Z = 4.20
local OFFICE_MAX_Z = 15.80
local OFFICE_DOOR_OUTER = Vector3(12.8, 0.0, 9.0)
local OFFICE_DOOR_INNER = Vector3(14.2, 0.0, 9.0)
local OFFICE_DOOR_EXIT = Vector3(12.2, 0.0, 9.0)
local OFFICE_SW_APPROACH = Vector3(11.2, 0.0, 4.2)
local OFFICE_NW_APPROACH = Vector3(11.2, 0.0, 15.8)

-- 老陈岗亭绕行盒与东侧安全绕行点
local BOOTH_MIN_X = -13.2
local BOOTH_MAX_X = -9.8
local BOOTH_MIN_Z = -8.5
local BOOTH_MAX_Z = -5.5
local BOOTH_DETOUR_EAST = Vector3(-8.5, 0.0, -7.0)
local BOOTH_DETOUR_NE = Vector3(-8.5, 0.0, -4.8)
local BOOTH_DETOUR_SE = Vector3(-8.5, 0.0, -9.2)

-- 外扩 3 区街口走廊与绕行关键包围盒常量（对齐 StreetBuilder 街口与建筑碰撞体）
local OUTER_GATE_EDGE = 29.2
local CAFE_MIN_X = 18.0
local CAFE_MAX_X = 26.0
local CAFE_MIN_Z = -7.8
local CAFE_MAX_Z = -0.2
local SUPPLY_MIN_X = -26.8
local SUPPLY_MAX_X = -24.2
local SUPPLY_MIN_Z = -8.0
local SUPPLY_MAX_Z = -4.0
local STALL_MIN_X = -21.8
local STALL_MAX_X = -17.6
local STALL_MIN_Z = -0.6
local STALL_MAX_Z = 5.6

---@param x number
---@param z number
---@return string "west"|"east"|"north"|"core"
local function classifyGuideRegion(x, z)
    if x < -OUTER_GATE_EDGE then
        return "west"
    elseif x > OUTER_GATE_EDGE then
        return "east"
    elseif z > OUTER_GATE_EDGE then
        return "north"
    end
    return "core"
end

---@param x number
---@param z number
---@return boolean
local function isInsideOfficeXZ(x, z)
    return x >= OFFICE_MIN_X and x <= OFFICE_MAX_X and z >= OFFICE_MIN_Z and z <= OFFICE_MAX_Z
end

--- 2D 水平线段 (ax,az)->(bx,bz) 与轴对齐矩形 [minX..maxX, minZ..maxZ] 相交判定（Slab 算法）
---@param ax number
---@param az number
---@param bx number
---@param bz number
---@param minX number
---@param maxX number
---@param minZ number
---@param maxZ number
---@return boolean
local function segmentIntersectsAABB(ax, az, bx, bz, minX, maxX, minZ, maxZ)
    local tmin = 0.0
    local tmax = 1.0
    local dx = bx - ax
    if math.abs(dx) < 1e-6 then
        if ax < minX or ax > maxX then
            return false
        end
    else
        local inv = 1.0 / dx
        local t1 = (minX - ax) * inv
        local t2 = (maxX - ax) * inv
        if t1 > t2 then
            t1, t2 = t2, t1
        end
        tmin = math.max(tmin, t1)
        tmax = math.min(tmax, t2)
        if tmin > tmax then
            return false
        end
    end

    local dz = bz - az
    if math.abs(dz) < 1e-6 then
        if az < minZ or az > maxZ then
            return false
        end
    else
        local inv = 1.0 / dz
        local t1 = (minZ - az) * inv
        local t2 = (maxZ - az) * inv
        if t1 > t2 then
            t1, t2 = t2, t1
        end
        tmin = math.max(tmin, t1)
        tmax = math.min(tmax, t2)
        if tmin > tmax then
            return false
        end
    end
    return tmax >= 0.0 and tmin <= 1.0
end

--- 创建 3D 任务空间引导系统
---@param scene Scene
---@return QuestVisualGuideInstance
function QuestVisualGuide.Create(scene)
    local self = setmetatable({}, QuestVisualGuideInstance)
    self.scene_ = scene
    self.root_ = scene:CreateChild("QuestVisualGuide")
    self.root_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.rings_ = {}
    self.trackedTarget_ = nil
    self.lastPlayerPos_ = nil
    self.mainBeaconVisible_ = false
    self.mainBeaconPillarShown_ = false
    self.elapsed_ = 0.0
    self.presetMats_ = {}

    for key, spec in pairs(PRESET_COLORS) do
        self.presetMats_[key] = {
            ring = MaterialLibrary.CreateAlphaEmissive(spec.color, 0.80, spec.emissive * 0.85, true),
            fill = MaterialLibrary.CreateAlphaEmissive(spec.color, 0.36, spec.emissive * 0.55, true),
            -- 垂直光柱保持极轻薄半透明（单面、低 alpha、低自发光），绝不遮挡角色、招牌与工位
            pillar = MaterialLibrary.CreateAlphaEmissive(spec.color, 0.08, spec.emissive * 0.12, false),
        }
    end
    self.presetMats_.build = self.presetMats_.cyan

    -- 1. 主追踪任务垂直光柱（默认隐藏；玩家靠近 <3.5m 时自动隐去竖筒仅留地面环）
    self.mainBeaconNode_ = self.root_:CreateChild("MainQuestBeacon")
    self.mainBeaconNode_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)

    local pillarModelNode = self.mainBeaconNode_:CreateChild("PillarMesh")
    pillarModelNode.position = Vector3(0.0, 1.85, 0.0)
    local pillarSm = pillarModelNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    pillarSm.model = CylinderGeometry(0.32, 0.46, 3.6, 20, 1, true):ToModel()
    pillarSm.material = self.presetMats_.gold.pillar
    pillarSm.castShadows = false
    self.mainBeaconPillarNode_ = pillarModelNode
    self.mainBeaconModel_ = pillarSm

    local beaconRingNode = self.mainBeaconNode_:CreateChild("BeaconRing")
    beaconRingNode.position = Vector3(0.0, 0.05, 0.0)
    local beaconRingSm = beaconRingNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    -- RingGeometry 默认在 XY 平面朝 -Z，必须绕 X 转 +90° 朝上贴地
    beaconRingSm.model = RingGeometry(0.65, 0.92, 28):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):ToModel()
    beaconRingSm.material = self.presetMats_.gold.ring
    beaconRingSm.castShadows = false
    self.mainBeaconRing_ = beaconRingNode
    self.mainBeaconNode_:SetDeepEnabled(false)

    -- 2. 主角脚底 3D 任务导航箭头（独立跟随位置，水平指向目标）
    self.arrowRoot_ = self.root_:CreateChild("PlayerQuestArrow")
    self.arrowRoot_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.arrowVisual_ = self.arrowRoot_:CreateChild("ArrowMesh")
    -- ExtrudeGeometry 沿 +Z 挤出；先在 XY 平面画朝 +Y 箭头，再绕 X 转 +90° 贴地指向 +Z
    local contour = {
        Vector2(0.0, 0.56),
        Vector2(0.36, 0.05),
        Vector2(0.15, 0.05),
        Vector2(0.15, -0.34),
        Vector2(-0.15, -0.34),
        Vector2(-0.15, 0.05),
        Vector2(-0.36, 0.05),
    }
    local arrowGeo = ExtrudeGeometry(contour, 0.05):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT))
    local arrowSm = self.arrowVisual_:CreateComponent("StaticModel") --[[@as StaticModel]]
    arrowSm.model = arrowGeo:ToModel()
    arrowSm.material = MaterialLibrary.CreateEmissive(1.0, 0.80, 0.22, 3.4)
    arrowSm.castShadows = false
    self.arrowRoot_:SetDeepEnabled(false)

    return self
end

--- 注册/更新一枚地面发光建造/交互圈
---@param id string
---@param pos Vector3|table
---@param radius number
---@param preset? string "gold"|"cyan"|"green"|"urgent"|"era"
---@param withPillar? boolean
function QuestVisualGuideInstance:RegisterRing(id, pos, radius, preset, withPillar)
    local p = GameConfig.ToVector3(pos, 0.0, 0.0, 0.0)
    local ringY = math.max(0.04, p.y)
    local r = math.max(0.6, tonumber(radius) or 1.4)
    local style = self.presetMats_[preset or "gold"] or self.presetMats_.gold

    local existing = self.rings_[id]
    if existing ~= nil then
        existing.root.position = Vector3(p.x, ringY, p.z)
        return
    end

    local root = self.root_:CreateChild("GuideRing_" .. id)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    root.position = Vector3(p.x, ringY, p.z)

    -- 外圈（RingGeometry 绕 X 转 +90° 朝上）
    local outerNode = root:CreateChild("Outer")
    local outerSm = outerNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    outerSm.model = RingGeometry(r * 0.78, r, 32):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):ToModel()
    outerSm.material = style.ring
    outerSm.castShadows = false

    -- 内圈进度圆盘（缩放 0..1 表现读条进度）
    local fillNode = root:CreateChild("Fill")
    fillNode.position = Vector3(0.0, 0.01, 0.0)
    local fillSm = fillNode:CreateComponent("StaticModel") --[[@as StaticModel]]
    fillSm.model = CircleGeometry(r * 0.76, 28):ApplyQuaternion(Quaternion(90.0, Vector3.RIGHT)):ToModel()
    fillSm.material = style.fill
    fillSm.castShadows = false
    fillNode.scale = Vector3(0.02, 1.0, 0.02)

    local pillarNode = nil
    if withPillar then
        pillarNode = root:CreateChild("Pillar")
        pillarNode.position = Vector3(0.0, 1.9, 0.0)
        local pSm = pillarNode:CreateComponent("StaticModel") --[[@as StaticModel]]
        pSm.model = CylinderGeometry(r * 0.35, r * 0.55, 3.8, 20, 1, true):ToModel()
        pSm.material = style.pillar
        pSm.castShadows = false
    end

    ---@type GuideRingEntry
    local entry = {
        id = id,
        root = root,
        outerNode = outerNode,
        fillNode = fillNode,
        pillarNode = pillarNode,
        baseScale = 1.0,
        radius = r,
        visible = false,
        progress = 0.0,
    }
    root:SetDeepEnabled(false)
    self.rings_[id] = entry
end

--- 显示/隐藏指定地面发光圈
---@param id string
---@param visible boolean
function QuestVisualGuideInstance:SetRingVisible(id, visible)
    local entry = self.rings_[id]
    if entry == nil then
        return
    end
    local show = (visible == true)
    if entry.visible ~= show then
        entry.visible = show
        entry.root:SetDeepEnabled(show)
    end
    if not show then
        entry.progress = 0.0
        entry.fillNode.scale = Vector3(0.02, 1.0, 0.02)
    end
end

--- 设置地面发光圈内圈进度 [0..1]
---@param id string
---@param progress01 number
function QuestVisualGuideInstance:SetRingProgress(id, progress01)
    local entry = self.rings_[id]
    if entry == nil then
        return
    end
    local p = math.max(0.0, math.min(1.0, tonumber(progress01) or 0.0))
    entry.progress = p
    local s = 0.04 + 0.96 * p
    entry.fillNode.scale = Vector3(s, 1.0, s)
end

--- 更新地面发光圈位置
---@param id string
---@param pos Vector3|table
function QuestVisualGuideInstance:SetRingPosition(id, pos)
    local entry = self.rings_[id]
    if entry == nil then
        return
    end
    local p = GameConfig.ToVector3(pos, 0.0, 0.0, 0.0)
    entry.root.position = Vector3(p.x, math.max(0.04, p.y), p.z)
end

--- 移动并显隐主任务垂直光柱（支持 Vector3、坐标表或 world_layout.POINTS 点位键）
---@param pos Vector3|table|string|nil
---@param preset? string
function QuestVisualGuideInstance:SetMainBeacon(pos, preset)
    local p = resolveTargetVector(pos)
    if p == nil then
        if self.mainBeaconVisible_ then
            self.mainBeaconVisible_ = false
            self.mainBeaconPillarShown_ = false
            self.mainBeaconNode_:SetDeepEnabled(false)
        end
        return
    end
    self.mainBeaconNode_.position = Vector3(p.x, math.max(0.0, p.y), p.z)
    local style = self.presetMats_[preset or "gold"] or self.presetMats_.gold
    self.mainBeaconModel_.material = style.pillar
    local ringSm = self.mainBeaconRing_:GetComponent("StaticModel") --[[@as StaticModel|nil]]
    if ringSm ~= nil then
        ringSm.material = style.ring
    end
    if not self.mainBeaconVisible_ then
        self.mainBeaconVisible_ = true
        self.mainBeaconNode_:SetDeepEnabled(true)
    end
    -- 若玩家已在 3.5m 内，立即可见地面环但隐藏竖直柱体防遮挡
    local showPillar = true
    if self.lastPlayerPos_ ~= nil then
        local dx = p.x - self.lastPlayerPos_.x
        local dz = p.z - self.lastPlayerPos_.z
        showPillar = (dx * dx + dz * dz) >= 12.25
    end
    self.mainBeaconPillarShown_ = showPillar
    self.mainBeaconPillarNode_:SetDeepEnabled(showPillar)
end

--- 设置当前追踪任务坐标（驱动脚底 3D 水平箭头，支持外扩区坐标与 POINTS 键名）
---@param targetPos Vector3|table|string|nil
function QuestVisualGuideInstance:SetTrackedTarget(targetPos)
    local resolved = resolveTargetVector(targetPos)
    if resolved == nil then
        self.trackedTarget_ = nil
        self.arrowRoot_:SetDeepEnabled(false)
        return
    end
    self.trackedTarget_ = resolved
end

--- 计算当前脚底 3D 箭头实际应指向的导航中继目标：
---   - 核心区内 100% 保持既有孵化楼西门洞与老陈岗亭东侧绕行逻辑；
---   - 涉及外扩西/东/北三区时，自动经对应开放街口走廊与建筑间隙（咖啡馆/孵化楼间、星云写字楼两侧）绕行引导。
---@param playerPos Vector3|nil
---@return Vector3|nil
function QuestVisualGuideInstance:ResolveGuidedTarget(playerPos)
    local target = self.trackedTarget_
    if target == nil or playerPos == nil then
        return target
    end

    local px, pz = playerPos.x, playerPos.z
    local tx, tz = target.x, target.z
    local playerInOffice = isInsideOfficeXZ(px, pz)
    local targetInOffice = isInsideOfficeXZ(tx, tz)

    -- 0. 跨外扩街区街口绕行引导（核心 <-> 西/东/北三区，以及外扩区互跨）
    local pReg = classifyGuideRegion(px, pz)
    local tReg = classifyGuideRegion(tx, tz)
    if pReg ~= tReg then
        -- 玩家尚在孵化楼 101 室内，先走西门洞出门
        if playerInOffice then
            return OFFICE_DOOR_EXIT
        end

        -- 玩家在外扩区、目标不在同一外扩区：先回对应街口返回核心主街
        if pReg == "west" then
            local exitZ = (pz >= 2.5) and 7.0 or -1.2
            if pz < -8.5 and tz < -8.0 then
                exitZ = -10.5
            end
            return Vector3(-27.2, 0.0, exitZ)
        elseif pReg == "east" then
            local exitZ = (pz < -5.5 and tz < -4.5) and -10.2 or 1.8
            return Vector3(27.2, 0.0, exitZ)
        elseif pReg == "north" then
            local exitX = (px < 0.0) and -9.5 or 7.7
            return Vector3(exitX, 0.0, 27.2)
        end

        -- 玩家在核心区、目标在外扩西区（老城社区）
        if tReg == "west" then
            local gateZ = (tz >= 3.0) and 7.0 or -1.2
            if pz < -12.5 or pz > 12.5 then
                return Vector3(-25.5, 0.0, gateZ)
            end
            if px > -25.5 then
                if segmentIntersectsAABB(px, pz, -27.2, gateZ, BOOTH_MIN_X, BOOTH_MAX_X, BOOTH_MIN_Z, BOOTH_MAX_Z) then
                    return BOOTH_DETOUR_EAST
                end
                if segmentIntersectsAABB(px, pz, -27.2, gateZ, STALL_MIN_X, STALL_MAX_X, STALL_MIN_Z, STALL_MAX_Z)
                    or segmentIntersectsAABB(px, pz, -27.2, gateZ, SUPPLY_MIN_X, SUPPLY_MAX_X, SUPPLY_MIN_Z, SUPPLY_MAX_Z) then
                    return Vector3(-23.0, 0.0, gateZ)
                end
                return Vector3(-27.2, 0.0, gateZ)
            end
            return Vector3(-31.8, 0.0, gateZ)
        end

        -- 玩家在核心区、目标在外扩东区（滨江创意园）
        if tReg == "east" then
            local gateZ = (tz < -3.0 and pz < -7.6) and -10.2 or 1.8
            if px < 11.8 then
                if segmentIntersectsAABB(px, pz, 27.5, gateZ, CAFE_MIN_X, CAFE_MAX_X, CAFE_MIN_Z, CAFE_MAX_Z)
                    or segmentIntersectsAABB(px, pz, 27.5, gateZ, 12.7, 27.2, 3.7, 16.3)
                    or pz < -12.5 or pz > 12.5 then
                    return Vector3(11.8, 0.0, gateZ)
                end
            end
            if px < 26.8 then
                if math.abs(pz - gateZ) > 2.2 then
                    return Vector3(math.max(px, 12.0), 0.0, gateZ)
                end
                return Vector3(27.5, 0.0, gateZ)
            end
            return Vector3(31.8, 0.0, gateZ)
        end

        -- 玩家在核心区、目标在外扩北区（星云金融广场，绕过星云写字楼走左右双大道）
        if tReg == "north" then
            local gateX = (tx < 0.0) and -9.5 or 7.7
            if pz < 18.0 and math.abs(px - gateX) > 2.4 then
                return Vector3(gateX, 0.0, 17.5)
            end
            if pz < 28.5 then
                return Vector3(gateX, 0.0, 31.8)
            end
            return target
        end
    end

    -- 1. 孵化楼 101 进出门洞中继引导（避免直线顶死南/北/东三面矮墙）
    if (not playerInOffice) and targetInOffice then
        if pz < 4.4 and px > 11.6 then
            return OFFICE_SW_APPROACH
        elseif pz > 15.6 and px > 11.6 then
            return OFFICE_NW_APPROACH
        end
        local ddx = px - OFFICE_DOOR_OUTER.x
        local ddz = pz - OFFICE_DOOR_OUTER.z
        if (ddx * ddx + ddz * ddz) < 1.44 and pz >= 7.3 and pz <= 11.1 then
            return OFFICE_DOOR_INNER
        end
        return OFFICE_DOOR_OUTER
    elseif playerInOffice and (not targetInOffice) then
        return OFFICE_DOOR_EXIT
    elseif (not playerInOffice) and (not targetInOffice) then
        if segmentIntersectsAABB(px, pz, tx, tz, 12.7, 27.2, 3.7, 16.3) then
            return (pz < 9.0) and OFFICE_SW_APPROACH or OFFICE_NW_APPROACH
        end
    end

    -- 2. 老陈岗亭 Col_LaoChenBooth [-13.2..-9.8, -8.5..-5.5] 东侧安全绕行中继
    local targetInBooth = (tx >= BOOTH_MIN_X and tx <= BOOTH_MAX_X and tz >= BOOTH_MIN_Z and tz <= BOOTH_MAX_Z)
    if (not targetInBooth) and segmentIntersectsAABB(px, pz, tx, tz, BOOTH_MIN_X, BOOTH_MAX_X, BOOTH_MIN_Z, BOOTH_MAX_Z) then
        local bdx = px - BOOTH_DETOUR_EAST.x
        local bdz = pz - BOOTH_DETOUR_EAST.z
        if (bdx * bdx + bdz * bdz) < 2.25 then
            return (tz > BOOTH_MAX_Z) and BOOTH_DETOUR_NE or BOOTH_DETOUR_SE
        end
        return BOOTH_DETOUR_EAST
    end

    return target
end

--- 每帧更新呼吸缩放与主角脚底导航箭头朝向
---@param dt number
---@param playerPos Vector3|nil
function QuestVisualGuideInstance:Update(dt, playerPos)
    self.elapsed_ = self.elapsed_ + dt
    if playerPos ~= nil then
        self.lastPlayerPos_ = playerPos
    end
    local pulse = 1.0 + math.sin(self.elapsed_ * 3.6) * 0.06
    local pillarHideDistSq = 3.5 * 3.5

    -- 更新可见地面圈的呼吸脉动（靠近 <3.5m 自动隐藏竖直光柱防遮挡）
    for _, entry in pairs(self.rings_) do
        if entry.visible then
            entry.outerNode.scale = Vector3(pulse, 1.0, pulse)
            if entry.pillarNode ~= nil then
                local showRingPillar = true
                if playerPos ~= nil then
                    local rp = entry.root.position
                    local rdx = rp.x - playerPos.x
                    local rdz = rp.z - playerPos.z
                    showRingPillar = (rdx * rdx + rdz * rdz) >= pillarHideDistSq
                end
                if entry.pillarNode.enabled ~= showRingPillar then
                    entry.pillarNode:SetDeepEnabled(showRingPillar)
                end
                if showRingPillar then
                    entry.pillarNode:Rotate(Quaternion(0.0, 35.0 * dt, 0.0))
                end
            end
        end
    end

    -- 主光柱脉动：距玩家 <3.5m 时自动隐去圆柱光柱，仅保留地面光环
    if self.mainBeaconVisible_ then
        self.mainBeaconRing_.scale = Vector3(pulse, 1.0, pulse)
        self.mainBeaconNode_:Rotate(Quaternion(0.0, 28.0 * dt, 0.0))
        if playerPos ~= nil then
            local bp = self.mainBeaconNode_.position
            local bdx = bp.x - playerPos.x
            local bdz = bp.z - playerPos.z
            local shouldShowPillar = (bdx * bdx + bdz * bdz) >= pillarHideDistSq
            if self.mainBeaconPillarShown_ ~= shouldShowPillar then
                self.mainBeaconPillarShown_ = shouldShowPillar
                self.mainBeaconPillarNode_:SetDeepEnabled(shouldShowPillar)
            end
        end
    end

    -- 脚底 3D 任务导航箭头（距最终目标水平距离 > 2.5m 时显示，自动经门洞与岗亭安全中继点指向目标）
    if self.trackedTarget_ ~= nil and playerPos ~= nil then
        local totalDx = self.trackedTarget_.x - playerPos.x
        local totalDz = self.trackedTarget_.z - playerPos.z
        local totalDistSq = totalDx * totalDx + totalDz * totalDz
        if totalDistSq > 6.25 then
            local guided = self:ResolveGuidedTarget(playerPos) or self.trackedTarget_
            local dx = guided.x - playerPos.x
            local dz = guided.z - playerPos.z
            local distSq = dx * dx + dz * dz
            if distSq < 0.01 then
                dx = totalDx
                dz = totalDz
                distSq = totalDistSq
            end
            local dist = math.sqrt(distSq)
            local nx = dx / dist
            local nz = dz / dist
            local bob = 1.08 + math.sin(self.elapsed_ * 5.0) * 0.14
            self.arrowRoot_.position = Vector3(playerPos.x + nx * bob, playerPos.y + 0.10, playerPos.z + nz * bob)
            local yawDeg = math.deg(math.atan(nx, nz))
            self.arrowRoot_.rotation = Quaternion(0.0, yawDeg, 0.0)
            if not self.arrowRoot_.enabled then
                self.arrowRoot_:SetDeepEnabled(true)
            end
        else
            if self.arrowRoot_.enabled then
                self.arrowRoot_:SetDeepEnabled(false)
            end
        end
    elseif self.arrowRoot_.enabled then
        self.arrowRoot_:SetDeepEnabled(false)
    end
end

return QuestVisualGuide
