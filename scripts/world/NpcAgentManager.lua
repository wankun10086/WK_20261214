-- ============================================================================
-- scripts/world/NpcAgentManager.lua
-- 管理 10 位审定 3D NPC + 复用 3D 排队顾客池 + MQ_07 兼职学弟 3D 帮工：
--   - 全部复用 DefaultMale/DefaultMale.prefab + DefaultMale_Normal.fsm（带 Beta 兜底）
--   - 按角色服装主色材质 + PropFactory 特征挂件实现 15m 外一眼辨识
--   - 严守同屏活跃 AnimatedModel <= 15（主角 1 + 活跃命名 NPC <= 6 + 顾客/帮工池 <= 8）
--   - 28m 跨区自动 SetDeepEnabled(false) 休眠；严禁给普通路人挂 KawaiiPhysics！
-- ============================================================================

local GameConfig = require("config.GameConfig")
local MaterialLibrary = require("world.MaterialLibrary")
local PropFactory = require("world.PropFactory")

---@class NamedNpcAgent
---@field id string
---@field name string
---@field node Node
---@field modelNode Node
---@field fsm AnimationStateMachine|nil
---@field accessoryNode Node|nil
---@field accessoryEnabled boolean
---@field homePos Vector3
---@field homeYaw number
---@field altPos Vector3|nil
---@field altYaw number|nil
---@field currentPos Vector3
---@field yaw number
---@field patrolPoints Vector3[]|nil
---@field patrolWaits number[]|nil
---@field patrolEnabled boolean
---@field patrolIndex integer
---@field patrolWait number
---@field patrolSpeed number
---@field patrolPausedForPlayer boolean
---@field patrolResumeTimer number
---@field chapterEnabled boolean
---@field visible boolean
---@field priority integer

---@class CustomerPoolAgent
---@field poolIndex integer
---@field id integer
---@field active boolean
---@field state string "idle"|"approaching"|"waiting"|"leaving"
---@field node Node
---@field fsm AnimationStateMachine|nil
---@field outfitTarget CharacterOutfitTarget
---@field outfitMat Material
---@field bottomMat Material
---@field queueSlot integer
---@field waypoints Vector3[]
---@field wpIndex integer
---@field speed number
---@field order table|nil
---@field patience number
---@field maxPatience number
---@field isLinMo boolean
---@field vipId string|nil
---@field leaveTimer number

---@class NpcAgentManagerInstance
---@field scene_ Scene
---@field root_ Node
---@field namedNpcs_ table<string, NamedNpcAgent>
---@field namedOrder_ string[]
---@field customers_ CustomerPoolAgent[]
---@field queueOccupancy_ (CustomerPoolAgent|nil)[]
---@field queueSlots_ Vector3[]
---@field helperNode_ Node|nil
---@field helperFsm_ AnimationStateMachine|nil
---@field helperActive_ boolean
---@field helperPos_ Vector3
---@field nextCustomerId_ integer
---@field cullTimer_ number
---@field activeSkeletonCount_ integer
---@field eraYear_ integer
---@field elapsed_ number
---@field lastExpiredCount_ integer
---@field lastExpiredOrders_ table[]
---@field lastExpiredLinMo_ boolean
---@field chenHired_ boolean
---@field linMoTopMat_ Material
---@field linMoBottomMat_ Material
---@field luSuitTopMat_ Material
---@field luSuitBottomMat_ Material
local NpcAgentManagerInstance = {}
NpcAgentManagerInstance.__index = NpcAgentManagerInstance

---@class NpcAgentManager
local NpcAgentManager = {}

-- 10 位核心 NPC 安全外移兜底配置（完全对齐 npcs_m0.lua，严禁落入任何实心建筑/家具碰撞盒）
local FALLBACK_NPCS = {
    { id = "lao_zhou", name = "老周", pos = { -12.5, 0.0, -18.0 }, alt_pos = { -10.4, 0.0, 14.0 }, yaw = 115.0, alt_yaw = -90.0, active_by_default = true, outfit_color = { 0.94, 0.78, 0.24 }, accessory = "tea_mug" },
    { id = "lao_chen", name = "老陈", pos = { -9.4, 0.0, -7.0 }, yaw = 180.0, active_by_default = true, outfit_color = { 0.18, 0.36, 0.54 }, accessory = "cap_clipboard", patrol_points = { { -9.4, 0.0, -7.0 }, { -10.2, 0.0, 13.0 } }, patrol_speed = 1.4 },
    { id = "mei_jie", name = "梅姐", pos = { -17.6, 0.0, 10.5 }, yaw = 90.0, active_by_default = true, outfit_color = { 0.85, 0.30, 0.40 }, accessory = "headscarf_spatula" },
    { id = "lin_mo", name = "林默", pos = { 0.0, 0.0, 19.0 }, alt_pos = { -15.0, 0.0, 3.0 }, yaw = 180.0, active_by_default = false, outfit_color = { 0.92, 0.94, 0.96 }, accessory = "laptop_bag" },
    { id = "a_qi", name = "阿柒", pos = { -22.2, 0.0, 14.5 }, yaw = 120.0, active_by_default = false, outfit_color = { 0.98, 0.60, 0.24 }, accessory = "ring_selfie", patrol_points = { { -22.2, 0.0, 14.5 }, { -13.6, 0.0, 4.6 } }, patrol_speed = 2.0 },
    { id = "su_nian", name = "苏念", pos = { -7.5, 0.0, -12.5 }, alt_pos = { -16.5, 0.0, 4.6 }, yaw = 140.0, alt_yaw = -120.0, active_by_default = true, outfit_color = { 0.94, 0.42, 0.84 }, accessory = "umbrella" },
    { id = "zhou_zijie", name = "周子杰", pos = { 13.5, 0.0, -4.0 }, alt_pos = { 16.0, 0.0, 8.5 }, yaw = -90.0, alt_yaw = 180.0, active_by_default = true, outfit_color = { 0.24, 0.50, 0.96 }, accessory = "laptop" },
    { id = "gu_mingchuan", name = "顾明川", pos = { 22.6, 0.0, -8.5 }, yaw = -60.0, active_by_default = true, outfit_color = { 0.42, 0.36, 0.88 }, accessory = "briefcase" },
    { id = "chen_xiaoman", name = "陈小满", pos = { 11.0, 0.0, 17.3 }, alt_pos = { 21.8, 0.0, 8.4 }, yaw = 180.0, alt_yaw = -90.0, active_by_default = false, outfit_color = { 0.16, 0.76, 0.38 }, accessory = "folder" },
    { id = "lu_zhiyuan", name = "陆志远", pos = { 0.0, 0.0, 18.2 }, yaw = 180.0, active_by_default = false, outfit_color = { 0.22, 0.26, 0.34 }, accessory = "silver_case" },
}

local PATROL_PAUSE_DIST_SQ = 3.5 * 3.5
local PATROL_RESUME_DIST_SQ = 4.2 * 4.2
local PATROL_RESUME_HYSTERESIS = 1.5

--- 统一同步命名 NPC 节点与其挂件显隐，杜绝 SetDeepEnabled(true) 递归复活隐藏挂件（如晴夜苏念雨伞）
---@param agent NamedNpcAgent
---@param show boolean
local function applyNpcVisibility(agent, show)
    local vis = (show == true)
    agent.visible = vis
    agent.node:SetDeepEnabled(vis)
    if vis and agent.accessoryNode ~= nil then
        agent.accessoryNode:SetDeepEnabled(agent.accessoryEnabled == true)
    end
end

local CUSTOMER_OUTFITS = {
    { 0.34, 0.62, 0.86 },
    { 0.86, 0.48, 0.34 },
    { 0.36, 0.72, 0.48 },
    { 0.84, 0.72, 0.32 },
    { 0.68, 0.44, 0.82 },
    { 0.82, 0.44, 0.62 },
    { 0.28, 0.68, 0.72 },
}

--- 构建单个轻量人形角色节点（带 FSM + 上下装精准着色 + 缓存材质句柄，零 KawaiiPhysics）
---@param parent Node
---@param nodeName string
---@param r number
---@param g number
---@param b number
---@param bottomMat? Material
---@return Node root, Node modelNode, AnimationStateMachine|nil fsm, CharacterOutfitTarget outfitTarget
local function buildHumanoidNode(parent, nodeName, r, g, b, bottomMat)
    local root = parent:CreateChild(nodeName)
    root:AddTag(GameConfig.NO_STATIC_MERGE_TAG)

    local modelNode = root:CreateChild("ModelNode")
    local loaded = false
    local prefabFile = cache:GetResource("XMLFile", GameConfig.PLAYER.Prefab)
    if prefabFile ~= nil then
        loaded = modelNode:LoadXML(prefabFile:GetRoot())
    end
    if not loaded then
        local adjustNode = modelNode:CreateChild("AdjustNode")
        adjustNode.rotation = Quaternion(180.0, Vector3(0.0, 1.0, 0.0))
        local am = adjustNode:CreateComponent("AnimatedModel") --[[@as AnimatedModel]]
        local mdl = cache:GetResource("Model", GameConfig.PLAYER.FallbackModel)
        if mdl ~= nil then
            am.model = mdl
        end
        am.castShadows = true
    end

    local topMat = MaterialLibrary.GetOutfitMaterial(r, g, b)
    local resolvedBottom = bottomMat or MaterialLibrary.GetBottomOutfitMaterial(r, g, b)
    local outfitTarget = MaterialLibrary.ApplyCharacterOutfit(modelNode, topMat, resolvedBottom)

    ---@type AnimationStateMachine|nil
    local fsm = nil
    local normalFSM = cache:GetResource("JSONFile", GameConfig.PLAYER.NormalFSM)
    if normalFSM ~= nil then
        local fsmComp = modelNode:CreateComponent("AnimationStateMachine") --[[@as AnimationStateMachine]]
        fsmComp:LoadFromJSONFile(normalFSM)
        fsmComp:Start()
        fsmComp:SetBool("isGrounded", true)
        fsmComp:SetFloat("moveSpeed", 0.0)
        fsm = fsmComp
    end

    return root, modelNode, fsm, outfitTarget
end

--- 解析 RGB 颜色表或 hex 字符串
---@param raw any
---@param defR number
---@param defG number
---@param defB number
---@return number, number, number
local function parseColorRGB(raw, defR, defG, defB)
    if type(raw) == "table" then
        local r = tonumber(raw.r or raw[1]) or defR
        local g = tonumber(raw.g or raw[2]) or defG
        local b = tonumber(raw.b or raw[3]) or defB
        if r > 1.0 or g > 1.0 or b > 1.0 then
            r, g, b = r / 255.0, g / 255.0, b / 255.0
        end
        return r, g, b
    end
    return defR, defG, defB
end

--- 创建 NPC 与顾客池管理器
---@param scene Scene
---@param npcsData? table
---@param layoutData? table
---@return NpcAgentManagerInstance
function NpcAgentManager.Create(scene, npcsData, layoutData)
    local self = setmetatable({}, NpcAgentManagerInstance)
    self.scene_ = scene
    self.root_ = scene:CreateChild("NpcAndCrowd")
    self.root_:AddTag(GameConfig.NO_STATIC_MERGE_TAG)
    self.namedNpcs_ = {}
    self.namedOrder_ = {}
    self.customers_ = {}
    self.queueOccupancy_ = {}
    self.queueSlots_ = {}
    self.helperActive_ = false
    self.nextCustomerId_ = 1
    self.cullTimer_ = 0.0
    self.activeSkeletonCount_ = 1
    self.eraYear_ = 2015
    self.elapsed_ = 0.0
    self.lastExpiredCount_ = 0
    self.lastExpiredOrders_ = {}
    self.lastExpiredLinMo_ = false
    self.chenHired_ = false
    self.linMoTopMat_ = MaterialLibrary.GetOutfitMaterial(0.92, 0.94, 0.98)
    self.linMoBottomMat_ = MaterialLibrary.GetOutfitMaterial(0.16, 0.20, 0.28)
    self.luSuitTopMat_ = MaterialLibrary.GetOutfitMaterial(0.16, 0.19, 0.25)
    self.luSuitBottomMat_ = MaterialLibrary.GetOutfitMaterial(0.12, 0.14, 0.18)

    -- 解析队列槽位（最多 5 位排队）
    local rawSlots = (layoutData and type(layoutData.QUEUE_SLOTS) == "table" and #layoutData.QUEUE_SLOTS > 0)
        and layoutData.QUEUE_SLOTS
        or GameConfig.DEFAULT_QUEUE_SLOTS
    for i, sp in ipairs(rawSlots) do
        self.queueSlots_[i] = GameConfig.ToVector3(sp)
        self.queueOccupancy_[i] = nil
    end

    -- 兼职学弟安全站位（位于 Lv2 副铁板东侧操作区，绝不穿立柱或扩展台）
    local rawHelperPos = (layoutData and type(layoutData.POINTS) == "table" and layoutData.POINTS.stall_helper_work_pos ~= nil)
        and GameConfig.ToVector3(layoutData.POINTS.stall_helper_work_pos)
        or GameConfig.ToVector3(GameConfig.DEFAULT_POINTS.stall_helper_work_pos)
    if rawHelperPos.x < -18.35 then
        rawHelperPos = Vector3(-18.15, 0.0, 4.55)
    end
    self.helperPos_ = rawHelperPos

    -- 1. 创建 10 位审定 NPC（按 data.npcs_m0 合并 FALLBACK_NPCS）
    local byIdSource = {}
    if npcsData and type(npcsData.npcs) == "table" then
        for _, item in ipairs(npcsData.npcs) do
            if type(item) == "table" and item.id then
                byIdSource[item.id] = item
            end
        end
    end

    for _, fb in ipairs(FALLBACK_NPCS) do
        local src = byIdSource[fb.id] or {}
        local pos = GameConfig.ToVector3(src.pos or fb.pos)
        local yaw = tonumber(src.yaw) or fb.yaw
        local r, g, b = parseColorRGB(src.outfit_color or fb.outfit_color, 0.5, 0.6, 0.8)
        local accessory = tostring(src.accessory or fb.accessory or "")
        local activeDef = false
        if src.active_by_default ~= nil then
            if src.active_by_default == true then
                activeDef = true
            end
        elseif fb.active_by_default == true then
            activeDef = true
        end

        local node, modelNode, fsm = buildHumanoidNode(self.root_, "NPC_" .. fb.id, r, g, b)
        node.position = pos
        node.rotation = Quaternion(0.0, yaw, 0.0)
        node:SetVar(StringHash(GameConfig.INTERACT_VAR), Variant("npc:" .. fb.id))
        node:SetVar(StringHash(GameConfig.INTERACT_KIND_VAR), Variant("npc"))

        local accNode = PropFactory.CreateNpcAccessory(node, accessory)
        -- 苏念雨伞默认收起，仅雨天救场时展开（持久化记录在 agent.accessoryEnabled 防止休眠唤醒复活）
        local accEnabled = (accNode ~= nil) and (fb.id ~= "su_nian")
        if accNode ~= nil then
            accNode:SetDeepEnabled(accEnabled)
        end

        local rawAltPos = src.alt_pos or fb.alt_pos
        local altPos = rawAltPos ~= nil and GameConfig.ToVector3(rawAltPos) or nil
        local altYaw = tonumber(src.alt_yaw or fb.alt_yaw)

        local patrolPts = nil
        local patrolWaits = nil
        local rawPatrol = src.patrol_points or fb.patrol_points
        if type(rawPatrol) == "table" and #rawPatrol >= 2 then
            patrolPts = {}
            patrolWaits = {}
            for _, pt in ipairs(rawPatrol) do
                table.insert(patrolPts, GameConfig.ToVector3(pt))
                local waitSec = (type(pt) == "table" and tonumber(pt.wait)) or 5.0
                table.insert(patrolWaits, waitSec)
            end
        end
        local patrolSpeed = tonumber(src.patrol_speed or fb.patrol_speed) or 1.4
        local autoPatrol = (patrolPts ~= nil) and (patrolSpeed > 0.01) and (fb.id == "lao_chen" or fb.id == "a_qi")

        ---@type NamedNpcAgent
        local agent = {
            id = fb.id,
            name = tostring(src.name or fb.name),
            node = node,
            modelNode = modelNode,
            fsm = fsm,
            accessoryNode = accNode,
            accessoryEnabled = accEnabled,
            homePos = Vector3(pos.x, pos.y, pos.z),
            homeYaw = yaw,
            altPos = altPos,
            altYaw = altYaw,
            currentPos = Vector3(pos.x, pos.y, pos.z),
            yaw = yaw,
            patrolPoints = patrolPts,
            patrolWaits = patrolWaits,
            patrolEnabled = autoPatrol,
            patrolIndex = 2,
            patrolWait = 0.0,
            patrolSpeed = patrolSpeed,
            patrolPausedForPlayer = false,
            patrolResumeTimer = 0.0,
            chapterEnabled = activeDef,
            visible = activeDef,
            priority = activeDef and 10 or 5,
        }
        applyNpcVisibility(agent, activeDef)
        self.namedNpcs_[fb.id] = agent
        table.insert(self.namedOrder_, fb.id)
    end

    -- 2. 创建兼职 3D 学弟帮工（暖黄上衣+深蓝牛仔裤+黄围裙，默认隐藏，MQ_07 雇佣后现身）
    local hNode, _, hFsm = buildHumanoidNode(
        self.root_,
        "StallHelper_01",
        0.96,
        0.78,
        0.22,
        MaterialLibrary.GetOutfitMaterial(0.18, 0.24, 0.36)
    )
    hNode.position = self.helperPos_
    hNode.rotation = Quaternion(0.0, -90.0, 0.0)
    PropFactory.CreateNpcAccessory(hNode, "apron")
    hNode:SetDeepEnabled(false)
    self.helperNode_ = hNode
    self.helperFsm_ = hFsm

    -- 3. 预分配 7 个可复用 3D 顾客对象池（+1 帮工 = 池上限 8，严守全场景 <=15 骨骼；预缓存材质句柄实现 O(1) 换装）
    local poolCount = math.max(1, GameConfig.BUDGET.MaxCustomerPool - 1)
    for i = 1, poolCount do
        local col = CUSTOMER_OUTFITS[((i - 1) % #CUSTOMER_OUTFITS) + 1] or { 0.45, 0.65, 0.85 }
        local cr, cg, cb = col[1] or 0.45, col[2] or 0.65, col[3] or 0.85
        local cTopMat = MaterialLibrary.GetOutfitMaterial(cr, cg, cb)
        local cBottomMat = MaterialLibrary.GetBottomOutfitMaterial(cr, cg, cb)
        local cNode, _, cFsm, cOutfitTarget = buildHumanoidNode(self.root_, "CustomerPool_" .. tostring(i), cr, cg, cb, cBottomMat)
        cNode.position = Vector3(-6.5, 0.0, -6.5)
        cNode:SetDeepEnabled(false)
        ---@type CustomerPoolAgent
        local cAgent = {
            poolIndex = i,
            id = 0,
            active = false,
            state = "idle",
            node = cNode,
            fsm = cFsm,
            outfitTarget = cOutfitTarget,
            outfitMat = cTopMat,
            bottomMat = cBottomMat,
            queueSlot = 0,
            waypoints = {},
            wpIndex = 1,
            speed = 2.4,
            order = nil,
            patience = 45.0,
            maxPatience = 45.0,
            isLinMo = false,
            leaveTimer = 0.0,
        }
        table.insert(self.customers_, cAgent)
    end

    return self
end

--- 获取命名 NPC 节点
---@param npcId string
---@return Node|nil
function NpcAgentManagerInstance:GetNpcNode(npcId)
    local a = self.namedNpcs_[npcId]
    return a and a.node or nil
end

--- 获取命名 NPC 头顶气泡锚点世界坐标 (Y + 2.15m)
---@param npcId string
---@return Vector3|nil
function NpcAgentManagerInstance:GetNpcHeadWorldPos(npcId)
    local a = self.namedNpcs_[npcId]
    if a == nil or not a.visible then
        return nil
    end
    local p = a.node.position
    return Vector3(p.x, p.y + 2.15, p.z)
end

--- 返回所有当前可见 NPC 的世界锚点表（供 WorldOverlay 投射头顶 !/? 标）
---@return { id: string, name: string, pos: Vector3, headPos: Vector3 }[]
function NpcAgentManagerInstance:GetVisibleNpcAnchors()
    local list = {}
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil and a.visible then
            local p = a.node.position
            table.insert(list, {
                id = a.id,
                name = a.name,
                pos = Vector3(p.x, p.y, p.z),
                headPos = Vector3(p.x, p.y + 2.15, p.z),
            })
        end
    end
    return list
end

--- 移动并朝向某命名 NPC（保留初始 homePos 不被覆盖，便于重置与切回）
---@param npcId string
---@param x number
---@param z number
---@param yaw? number
function NpcAgentManagerInstance:SetNpcPosition(npcId, x, z, yaw)
    local a = self.namedNpcs_[npcId]
    if a == nil then
        return
    end
    a.patrolEnabled = false
    a.patrolPausedForPlayer = false
    a.patrolResumeTimer = 0.0
    a.currentPos = Vector3(x, 0.0, z)
    a.node.position = a.currentPos
    if yaw ~= nil then
        a.yaw = yaw
        a.node.rotation = Quaternion(0.0, yaw, 0.0)
    end
end

--- 开关某命名 NPC 的自动巡逻
---@param npcId string
---@param enabled boolean
function NpcAgentManagerInstance:SetNpcPatrolEnabled(npcId, enabled)
    local a = self.namedNpcs_[npcId]
    if a ~= nil then
        a.patrolEnabled = (enabled == true) and (a.patrolPoints ~= nil and #a.patrolPoints >= 2)
        if not a.patrolEnabled then
            a.patrolPausedForPlayer = false
            a.patrolResumeTimer = 0.0
        end
    end
end

--- 开关某命名 NPC 的章节激活权限
---@param npcId string
---@param enabled boolean
function NpcAgentManagerInstance:SetNpcEnabled(npcId, enabled)
    local a = self.namedNpcs_[npcId]
    if a == nil then
        return
    end
    a.chapterEnabled = (enabled == true)
    applyNpcVisibility(a, a.chapterEnabled)
end

--- 同步年代状态（2018 唤醒探店博主阿柒；回到 2015 重开时彻底禁用并复位阿柒）
---@param year integer
function NpcAgentManagerInstance:SetEra(year)
    self.eraYear_ = math.floor(tonumber(year) or 2015)
    local aqi = self.namedNpcs_.a_qi
    if self.eraYear_ >= 2018 then
        if aqi ~= nil then
            aqi.patrolEnabled = (aqi.patrolPoints ~= nil and #aqi.patrolPoints >= 2)
            aqi.patrolPausedForPlayer = false
            aqi.patrolResumeTimer = 0.0
        end
        self:SetNpcEnabled("a_qi", true)
    else
        self:SetNpcEnabled("a_qi", false)
        if aqi ~= nil then
            aqi.currentPos = Vector3(aqi.homePos.x, aqi.homePos.y, aqi.homePos.z)
            aqi.yaw = aqi.homeYaw
            aqi.node.position = aqi.currentPos
            aqi.node.rotation = Quaternion(0.0, aqi.homeYaw, 0.0)
            aqi.patrolIndex = 2
            aqi.patrolWait = 0.0
            aqi.patrolPausedForPlayer = false
            aqi.patrolResumeTimer = 0.0
            aqi.patrolEnabled = (aqi.patrolPoints ~= nil and #aqi.patrolPoints >= 2)
        end
    end
end

--- MQ_06 雨夜苏念撑透明伞赶到摊位旁提醒；晴天退回纪念碑安全位并持久化收伞
---@param active boolean
function NpcAgentManagerInstance:SetSuNianRainRescue(active)
    local su = self.namedNpcs_.su_nian
    if su == nil then
        return
    end
    if active then
        su.chapterEnabled = true
        su.accessoryEnabled = true
        local rescuePos = su.altPos or Vector3(-16.5, 0.0, 4.6)
        self:SetNpcPosition("su_nian", rescuePos.x, rescuePos.z, su.altYaw or -120.0)
        applyNpcVisibility(su, true)
    else
        su.accessoryEnabled = false
        self:SetNpcPosition("su_nian", su.homePos.x, su.homePos.z, su.homeYaw or 140.0)
        if su.accessoryNode ~= nil then
            su.accessoryNode:SetDeepEnabled(false)
        end
    end
end

--- 老周交车后移至 B 区茶座安全外移位（默认读 npcs_m0.alt_pos = (-10.4, 0, 14.0)）
---@param atTeaCorner boolean
function NpcAgentManagerInstance:SetLaoZhouAtTeaCorner(atTeaCorner)
    local lz = self.namedNpcs_.lao_zhou
    if lz == nil then
        return
    end
    if atTeaCorner then
        local dst = lz.altPos or Vector3(-10.4, 0.0, 14.0)
        self:SetNpcPosition("lao_zhou", dst.x, dst.z, lz.altYaw or -90.0)
    else
        self:SetNpcPosition("lao_zhou", lz.homePos.x, lz.homePos.z, lz.homeYaw or 115.0)
    end
end

--- 周子杰在极光咖啡馆露天座 <-> 孵化楼 101 槽 1 安全位切换（alt_pos = (16.0, 0, 8.5)）
---@param atOffice boolean
function NpcAgentManagerInstance:SetZhouZijieAtOffice(atOffice)
    local zj = self.namedNpcs_.zhou_zijie
    if zj == nil then
        return
    end
    if atOffice then
        local dst = zj.altPos or Vector3(16.0, 0.0, 8.5)
        self:SetNpcPosition("zhou_zijie", dst.x, dst.z, zj.altYaw or 180.0)
    else
        self:SetNpcPosition("zhou_zijie", zj.homePos.x, zj.homePos.z, zj.homeYaw or -90.0)
    end
end

--- 陈小满入职/未入职切换（true=孵化楼槽 2 旁安全位 (21.8,0,8.4)；false=复位回招聘亭外 (11.0,0,17.3)）
---@param hired boolean
function NpcAgentManagerInstance:SetChenXiaomanHired(hired)
    local cm = self.namedNpcs_.chen_xiaoman
    if cm == nil then
        return
    end
    if hired then
        self.chenHired_ = true
        cm.chapterEnabled = true
        local dst = cm.altPos or Vector3(21.8, 0.0, 8.4)
        self:SetNpcPosition("chen_xiaoman", dst.x, dst.z, cm.altYaw or -90.0)
        applyNpcVisibility(cm, true)
    else
        local cur = cm.node.position
        local dx = cur.x - cm.homePos.x
        local dz = cur.z - cm.homePos.z
        local movedAway = self.chenHired_ or (dx * dx + dz * dz > 0.25)
        self.chenHired_ = false
        cm.chapterEnabled = false
        if movedAway then
            self:SetNpcPosition("chen_xiaoman", cm.homePos.x, cm.homePos.z, cm.homeYaw or 180.0)
            applyNpcVisibility(cm, false)
        end
    end
end

--- 开关 MQ_07 兼职 3D 学弟帮工
---@param active boolean
function NpcAgentManagerInstance:SetParttimeHelperActive(active)
    self.helperActive_ = (active == true)
    if self.helperNode_ ~= nil then
        self.helperNode_:SetDeepEnabled(self.helperActive_)
    end
end

---@return Vector3|nil
function NpcAgentManagerInstance:GetHelperHeadWorldPos()
    if not self.helperActive_ or self.helperNode_ == nil then
        return nil
    end
    local p = self.helperNode_.position
    return Vector3(p.x, p.y + 2.1, p.z)
end

--- 从对象池生成 1 位沿街走来排队的 3D 顾客
---@param orderInfo table { sku_id, name, price, is_lin_mo?, patience?, instant_at_slot? }
---@return integer|nil customerId
function NpcAgentManagerInstance:SpawnCustomer(orderInfo)
    -- 查找空闲队列槽位
    local freeSlot = 0
    for s = 1, #self.queueSlots_ do
        if self.queueOccupancy_[s] == nil then
            freeSlot = s
            break
        end
    end
    if freeSlot == 0 then
        return nil
    end

    -- 查找空闲对象池槽位
    ---@type CustomerPoolAgent|nil
    local agent = nil
    for _, c in ipairs(self.customers_) do
        if not c.active then
            agent = c
            break
        end
    end
    if agent == nil then
        return nil
    end

    local cid = self.nextCustomerId_
    self.nextCustomerId_ = self.nextCustomerId_ + 1
    local slotPos = self.queueSlots_[freeSlot]
    if slotPos == nil then
        return nil
    end
    local vipId = (type(orderInfo) == "table" and (orderInfo.vip_id or orderInfo.customer_id)) or nil
    local isLinMo = (orderInfo and orderInfo.is_lin_mo == true) or (vipId == "lin_mo")
    if isLinMo and vipId == nil then
        vipId = "lin_mo"
    end

    agent.id = cid
    agent.active = true
    agent.queueSlot = freeSlot
    agent.order = orderInfo
    agent.maxPatience = tonumber(orderInfo and orderInfo.patience) or 55.0
    agent.patience = agent.maxPatience
    agent.isLinMo = isLinMo
    agent.vipId = vipId
    agent.speed = (isLinMo or vipId ~= nil) and 3.3 or 2.4
    agent.leaveTimer = 0.0

    -- O(1) 使用预缓存槽位切换上衣与下装材质（零递归 GetComponent 遍历）
    if isLinMo then
        MaterialLibrary.SetCachedOutfit(agent.outfitTarget, self.linMoTopMat_, self.linMoBottomMat_)
    elseif vipId == "lu_zhiyuan" then
        MaterialLibrary.SetCachedOutfit(agent.outfitTarget, self.luSuitTopMat_, self.luSuitBottomMat_)
    else
        MaterialLibrary.SetCachedOutfit(agent.outfitTarget, agent.outfitMat, agent.bottomMat)
    end

    if orderInfo and orderInfo.instant_at_slot then
        agent.node.position = Vector3(slotPos.x, 0.0, slotPos.z)
        agent.node.rotation = Quaternion(0.0, -90.0, 0.0)
        agent.state = "waiting"
        agent.waypoints = {}
        agent.wpIndex = 1
    else
        local spawnPt = isLinMo and Vector3(-6.0, 0.0, 3.0) or Vector3(-7.0, 0.0, -5.8)
        agent.node.position = spawnPt
        agent.waypoints = {
            Vector3(-12.2, 0.0, slotPos.z),
            Vector3(slotPos.x, 0.0, slotPos.z),
        }
        agent.wpIndex = 1
        agent.state = "approaching"
    end

    agent.node:SetDeepEnabled(true)
    self.queueOccupancy_[freeSlot] = agent
    return cid
end

--- 获取队首正在等餐的顾客（优先 1 号槽）
---@return { id: integer, node: Node, order: table|nil, patience: number, maxPatience: number, headPos: Vector3, isLinMo: boolean, vipId: string|nil, queueSlot: integer }|nil
function NpcAgentManagerInstance:GetFrontCustomer()
    for s = 1, #self.queueSlots_ do
        local c = self.queueOccupancy_[s]
        if c ~= nil and c.active and c.state == "waiting" then
            local p = c.node.position
            return {
                id = c.id,
                node = c.node,
                order = c.order,
                patience = c.patience,
                maxPatience = c.maxPatience,
                headPos = Vector3(p.x, p.y + 2.18, p.z),
                isLinMo = c.isLinMo,
                vipId = c.vipId,
                queueSlot = c.queueSlot,
            }
        end
    end
    return nil
end

--- 获取所有排队中/接近中的顾客（供 WorldOverlay 投射点单气泡与耐心条）
---@return { id: integer, state: string, order: table|nil, patience: number, maxPatience: number, headPos: Vector3, isLinMo: boolean, vipId: string|nil, queueSlot: integer }[]
function NpcAgentManagerInstance:GetWaitingCustomers()
    local list = {}
    for s = 1, #self.queueSlots_ do
        local c = self.queueOccupancy_[s]
        if c ~= nil and c.active and (c.state == "waiting" or c.state == "approaching") then
            local p = c.node.position
            table.insert(list, {
                id = c.id,
                state = c.state,
                order = c.order,
                patience = c.patience,
                maxPatience = c.maxPatience,
                headPos = Vector3(p.x, p.y + 2.18, p.z),
                isLinMo = c.isLinMo,
                vipId = c.vipId,
                queueSlot = c.queueSlot,
            })
        end
    end
    return list
end

--- 当前排队顾客数量
---@return integer
function NpcAgentManagerInstance:GetActiveCustomerCount()
    local n = 0
    for _, c in ipairs(self.customers_) do
        if c.active and (c.state == "waiting" or c.state == "approaching") then
            n = n + 1
        end
    end
    return n
end

--- 队列前移补位
function NpcAgentManagerInstance:_compactQueue()
    for s = 1, #self.queueSlots_ - 1 do
        if self.queueOccupancy_[s] == nil then
            for k = s + 1, #self.queueSlots_ do
                local nextCust = self.queueOccupancy_[k]
                if nextCust ~= nil and nextCust.active then
                    local slotTarget = self.queueSlots_[s]
                    if slotTarget ~= nil then
                        self.queueOccupancy_[k] = nil
                        self.queueOccupancy_[s] = nextCust
                        nextCust.queueSlot = s
                        nextCust.waypoints = { Vector3(slotTarget.x, 0.0, slotTarget.z) }
                        nextCust.wpIndex = 1
                        nextCust.state = "approaching"
                        break
                    end
                end
            end
        end
    end
end

--- 完成队首顾客出餐，顾客开心离场
---@return table|nil servedOrder, Vector3|nil worldPos
function NpcAgentManagerInstance:CompleteFrontCustomer()
    for s = 1, #self.queueSlots_ do
        local c = self.queueOccupancy_[s]
        if c ~= nil and c.active and c.state == "waiting" then
            local order = c.order
            local pos = Vector3(c.node.position.x, c.node.position.y + 1.4, c.node.position.z)
            self.queueOccupancy_[s] = nil
            c.queueSlot = 0
            c.state = "leaving"
            c.waypoints = { Vector3(-9.5, 0.0, 5.5), Vector3(-6.5, 0.0, -6.5) }
            c.wpIndex = 1
            c.speed = 2.8
            c.leaveTimer = 5.0
            self:_compactQueue()
            return order, pos
        end
    end
    return nil, nil
end

--- 清空全部顾客与林默（日结、读档或重开新局时彻底归零）
function NpcAgentManagerInstance:ClearCustomers()
    for s = 1, #self.queueSlots_ do
        self.queueOccupancy_[s] = nil
    end
    for _, c in ipairs(self.customers_) do
        c.active = false
        c.state = "idle"
        c.vipId = nil
        c.queueSlot = 0
        c.order = nil
        c.isLinMo = false
        c.patience = 45.0
        c.maxPatience = 45.0
        c.leaveTimer = 0.0
        c.waypoints = {}
        c.wpIndex = 1
        c.node:SetDeepEnabled(false)
    end
    self.lastExpiredCount_ = 0
    self.lastExpiredOrders_ = {}
    self.lastExpiredLinMo_ = false
    self.chenHired_ = false
end

--- 当前队列中是否仍有在场/赶来的林默急单顾客
---@return boolean
function NpcAgentManagerInstance:HasActiveLinMo()
    for _, c in ipairs(self.customers_) do
        if c.active and c.isLinMo and (c.state == "waiting" or c.state == "approaching") then
            return true
        end
    end
    return false
end

--- 取出并清空累计的顾客超时离队上报（供 StallGameplay3D:Update 消费复位 linMoActive_）
---@return integer expiredCount, table[] expiredOrders, boolean expiredLinMo
function NpcAgentManagerInstance:ConsumeExpiredInfo()
    local count = self.lastExpiredCount_
    local orders = self.lastExpiredOrders_
    local linMo = self.lastExpiredLinMo_
    self.lastExpiredCount_ = 0
    self.lastExpiredOrders_ = {}
    self.lastExpiredLinMo_ = false
    return count, orders, linMo
end

--- 按 28m 距离与 <=15 骨骼硬上限执行动态跨区休眠
---@param playerPos Vector3|nil
function NpcAgentManagerInstance:_enforceSkeletonBudget(playerPos)
    local sleepDistSq = GameConfig.BUDGET.SleepDistance * GameConfig.BUDGET.SleepDistance
    local activePool = self.helperActive_ and 1 or 0
    for _, c in ipairs(self.customers_) do
        if c.active then
            -- 玩家离开 B 区夜市 > 28m 时隐藏顾客 3D 模型（后台照常结算），保证 C 区办公室双线 <=15 骨骼！
            local cVis = true
            if playerPos ~= nil then
                local dx = c.node.position.x - playerPos.x
                local dz = c.node.position.z - playerPos.z
                if (dx * dx + dz * dz) > sleepDistSq then
                    cVis = false
                end
            end
            c.node:SetDeepEnabled(cVis)
            if cVis then
                activePool = activePool + 1
            end
        end
    end

    if self.helperNode_ ~= nil and self.helperActive_ then
        local hVis = true
        if playerPos ~= nil then
            local dx = self.helperPos_.x - playerPos.x
            local dz = self.helperPos_.z - playerPos.z
            if (dx * dx + dz * dz) > sleepDistSq then
                hVis = false
            end
        end
        self.helperNode_:SetDeepEnabled(hVis)
        if not hVis then
            activePool = activePool - 1
        end
    end

    local remainingForNamed = math.max(0, GameConfig.BUDGET.MaxActiveAnimatedModels - 1 - activePool)
    local maxNamed = math.min(GameConfig.BUDGET.MaxActiveNamedNpcs, remainingForNamed)

    -- 按距玩家距离排序候选命名 NPC
    ---@type { agent: NamedNpcAgent, distSq: number }[]
    local candidates = {}
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil then
            local distSq = 0.0
            if playerPos ~= nil then
                local dx = a.node.position.x - playerPos.x
                local dz = a.node.position.z - playerPos.z
                distSq = dx * dx + dz * dz
            end
            local inRange = (playerPos == nil) or (distSq <= sleepDistSq)
            -- 章节启用或玩家走近 D 区（陈小满/陆志远）时允许唤醒
            local eligible = a.chapterEnabled or ((id == "chen_xiaoman" or id == "lu_zhiyuan") and distSq <= 22.0 * 22.0)
            if eligible and inRange then
                table.insert(candidates, { agent = a, distSq = distSq })
            else
                if a.visible then
                    applyNpcVisibility(a, false)
                end
            end
        end
    end

    table.sort(candidates, function(x, y)
        return x.distSq < y.distSq
    end)

    local shownNamed = 0
    for i, item in ipairs(candidates) do
        local show = (i <= maxNamed)
        if item.agent.visible ~= show then
            applyNpcVisibility(item.agent, show)
        elseif show and item.agent.accessoryNode ~= nil then
            -- 二次兜底同步挂件状态，杜绝任何外部调用意外复活隐藏挂件
            local wantAcc = (item.agent.accessoryEnabled == true)
            if item.agent.accessoryNode.enabled ~= wantAcc then
                item.agent.accessoryNode:SetDeepEnabled(wantAcc)
            end
        end
        if show then
            shownNamed = shownNamed + 1
        end
    end

    self.activeSkeletonCount_ = 1 + activePool + shownNamed
end

--- 每帧更新巡逻 NPC、顾客移动排队耐心与 28m 骨骼预算裁剪
---@param dt number
---@param playerPos Vector3|nil
---@param opts? { pausePatience?: boolean }
---@return integer expiredCount 本帧因耐心耗尽离开的顾客数
---@return table[] expiredOrders 本帧超时离队订单列表 ({ id, isLinMo, order })
---@return boolean expiredLinMo 本帧是否有林默急单超时离队
function NpcAgentManagerInstance:Update(dt, playerPos, opts)
    self.elapsed_ = self.elapsed_ + dt
    local pausePatience = (type(opts) == "table" and opts.pausePatience == true)
    local expiredCount = 0
    ---@type table[]
    local expiredOrders = {}
    local expiredLinMo = false

    -- 1. 巡逻型命名 NPC（老陈沿夜市步道巡逻、2018 阿柒探店巡游；遇玩家 <3.5m 自动停步转身，>4.2m 后滞回 1.5s 续巡）
    for _, id in ipairs(self.namedOrder_) do
        local a = self.namedNpcs_[id]
        if a ~= nil and a.visible and a.patrolEnabled and a.patrolPoints ~= nil and #a.patrolPoints >= 2 then
            local cur = a.node.position
            if playerPos ~= nil then
                local pdx = playerPos.x - cur.x
                local pdz = playerPos.z - cur.z
                local pDistSq = pdx * pdx + pdz * pdz
                if pDistSq < PATROL_PAUSE_DIST_SQ then
                    a.patrolPausedForPlayer = true
                    a.patrolResumeTimer = PATROL_RESUME_HYSTERESIS
                elseif a.patrolPausedForPlayer then
                    if pDistSq > PATROL_RESUME_DIST_SQ then
                        a.patrolResumeTimer = a.patrolResumeTimer - dt
                        if a.patrolResumeTimer <= 0.0 then
                            a.patrolPausedForPlayer = false
                            a.patrolResumeTimer = 0.0
                        end
                    else
                        a.patrolResumeTimer = PATROL_RESUME_HYSTERESIS
                    end
                end
            elseif a.patrolPausedForPlayer then
                a.patrolResumeTimer = a.patrolResumeTimer - dt
                if a.patrolResumeTimer <= 0.0 then
                    a.patrolPausedForPlayer = false
                    a.patrolResumeTimer = 0.0
                end
            end

            if a.patrolPausedForPlayer then
                if a.fsm ~= nil then
                    a.fsm:SetFloat("moveSpeed", 0.0)
                end
                if playerPos ~= nil then
                    local fdx = playerPos.x - cur.x
                    local fdz = playerPos.z - cur.z
                    if (fdx * fdx + fdz * fdz) > 0.001 then
                        local faceYaw = math.deg(math.atan(fdx, fdz))
                        a.yaw = faceYaw
                        a.node.rotation = Quaternion(0.0, faceYaw, 0.0)
                    end
                end
            elseif a.patrolWait > 0.0 then
                a.patrolWait = a.patrolWait - dt
                if a.fsm ~= nil then
                    a.fsm:SetFloat("moveSpeed", 0.0)
                end
            else
                local target = a.patrolPoints[a.patrolIndex]
                if target ~= nil then
                    local dx = target.x - cur.x
                    local dz = target.z - cur.z
                    local dist = math.sqrt(dx * dx + dz * dz)
                    if dist < 0.35 then
                        local waitDur = (a.patrolWaits and a.patrolWaits[a.patrolIndex]) or 5.0
                        a.patrolIndex = (a.patrolIndex % #a.patrolPoints) + 1
                        a.patrolWait = waitDur
                        if a.fsm ~= nil then
                            a.fsm:SetFloat("moveSpeed", 0.0)
                        end
                    else
                        local step = math.min(dist, a.patrolSpeed * dt)
                        local nx = dx / dist
                        local nz = dz / dist
                        local nextPos = Vector3(cur.x + nx * step, 0.0, cur.z + nz * step)
                        a.currentPos = nextPos
                        a.node.position = nextPos
                        a.yaw = math.deg(math.atan(nx, nz))
                        a.node.rotation = Quaternion(0.0, a.yaw, 0.0)
                        if a.fsm ~= nil then
                            a.fsm:SetFloat("moveSpeed", a.patrolSpeed)
                        end
                    end
                end
            end
        end
    end

    -- 2. 顾客池移动与等餐耐心（pausePatience=true 时完全冻结耐心倒计时）
    for _, c in ipairs(self.customers_) do
        if c.active then
            if c.state == "approaching" or c.state == "leaving" then
                local wp = c.waypoints[c.wpIndex]
                if wp ~= nil then
                    local cur = c.node.position
                    local dx = wp.x - cur.x
                    local dz = wp.z - cur.z
                    local dist = math.sqrt(dx * dx + dz * dz)
                    if dist < 0.25 then
                        c.wpIndex = c.wpIndex + 1
                        if c.wpIndex > #c.waypoints then
                            if c.state == "approaching" then
                                c.state = "waiting"
                                c.node.position = Vector3(wp.x, 0.0, wp.z)
                                c.node.rotation = Quaternion(0.0, -90.0, 0.0)
                                if c.fsm ~= nil then
                                    c.fsm:SetFloat("moveSpeed", 0.0)
                                end
                            else
                                c.active = false
                                c.state = "idle"
                                c.isLinMo = false
                                c.order = nil
                                c.node:SetDeepEnabled(false)
                            end
                        end
                    else
                        local step = math.min(dist, c.speed * dt)
                        local nx = dx / dist
                        local nz = dz / dist
                        c.node.position = Vector3(cur.x + nx * step, 0.0, cur.z + nz * step)
                        c.node.rotation = Quaternion(0.0, math.deg(math.atan(nx, nz)), 0.0)
                        if c.fsm ~= nil then
                            c.fsm:SetFloat("moveSpeed", c.speed)
                        end
                    end
                end
                if c.state == "leaving" then
                    c.leaveTimer = c.leaveTimer - dt
                    if c.leaveTimer <= 0.0 then
                        c.active = false
                        c.state = "idle"
                        c.isLinMo = false
                        c.order = nil
                        c.node:SetDeepEnabled(false)
                    end
                end
            elseif c.state == "waiting" then
                if c.fsm ~= nil then
                    c.fsm:SetFloat("moveSpeed", 0.0)
                end
                if not pausePatience then
                    c.patience = c.patience - dt
                    if c.patience <= 0.0 then
                        if c.queueSlot > 0 then
                            self.queueOccupancy_[c.queueSlot] = nil
                        end
                        local wasLinMo = (c.isLinMo == true)
                        local expEntry = {
                            id = c.id,
                            isLinMo = wasLinMo,
                            order = c.order,
                        }
                        table.insert(expiredOrders, expEntry)
                        table.insert(self.lastExpiredOrders_, expEntry)
                        self.lastExpiredCount_ = self.lastExpiredCount_ + 1
                        if wasLinMo then
                            expiredLinMo = true
                            self.lastExpiredLinMo_ = true
                        end
                        c.queueSlot = 0
                        c.isLinMo = false
                        c.order = nil
                        c.state = "leaving"
                        c.waypoints = { Vector3(-7.0, 0.0, -5.8) }
                        c.wpIndex = 1
                        c.leaveTimer = 4.0
                        expiredCount = expiredCount + 1
                        self:_compactQueue()
                    end
                end
            end
        end
    end

    -- 3. 兼职 3D 帮工轻微工作摇摆
    if self.helperActive_ and self.helperNode_ ~= nil then
        local sway = math.sin(self.elapsed_ * 4.5) * 8.0
        self.helperNode_.rotation = Quaternion(0.0, -90.0 + sway, 0.0)
    end

    -- 4. 每 0.25s 校验 28m 休眠与 <=15 活跃骨骼预算
    self.cullTimer_ = self.cullTimer_ + dt
    if self.cullTimer_ >= 0.25 then
        self.cullTimer_ = 0.0
        self:_enforceSkeletonBudget(playerPos)
    end

    return expiredCount, expiredOrders, expiredLinMo
end

--- 立即刷新休眠裁剪（供瞬移/截图预设后立刻生效）
---@param playerPos Vector3|nil
function NpcAgentManagerInstance:RefreshVisibility(playerPos)
    self:_enforceSkeletonBudget(playerPos)
end

--- 获取当前场景活跃骨骼角色数（主角 + 可见命名 NPC + 可见顾客/帮工，始终 <= 15）
---@return integer
function NpcAgentManagerInstance:GetActiveSkeletonCount()
    return self.activeSkeletonCount_
end

return NpcAgentManager
