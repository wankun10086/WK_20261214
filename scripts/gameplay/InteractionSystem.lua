-- ============================================================================
-- scripts/gameplay/InteractionSystem.lua
-- 3D 场景双通道空间交互控制器：
--   1. 距离触发通道（每 0.1s 扫描主角水平距离，平滑逐帧推进读条）：
--      - auto_cook：站在铁板烹饪圈自动推进烤制，提供右下 [翻面撒酱] 暴击按钮
--      - auto_hold：踩上发光建造/升级/跨年圈持续 1.0s 自动执行，同时支持右下按钮一键确认
--      - prompt：靠近 NPC / 补给点 / 咖啡馆吧台时输出上下文操作给 MinimalHUD
--   2. 射线拾取通道：HandleScreenTap(px, py, camera, octree)
--      沿 result.node 父链查 InteractId，近处直接触发、远处设临时指引并弹地标气泡
-- 不直接依赖具体 UI 控件内部，通过解耦回调/接口驱动 HUD 与 WorldOverlay
-- ============================================================================

local GameConfig = require("config.GameConfig")

local SCAN_INTERVAL = 0.08
local DEFAULT_RADIUS = 2.2
local DEFAULT_HOLD_DURATION = 1.0
local TRIGGER_COOLDOWN = 0.55
local NEAR_TAP_EXTRA_RADIUS = 2.0
local MIN_NEAR_TAP_RADIUS = 4.6
local OFFICE_BUILD_TAP_RADIUS = 15.0
local MAX_RAYCAST_DIST = 100.0

-- 远处点击地标时的简洁说明（严控 <= 20 汉字，零原生 Emoji，金额统一半角 ¥）
local LANDMARK_INFOS = {
    ["landmark:south_gate"] = { title = "大学南门", desc = "2015届毕业起点，青春由此出发。" },
    ["landmark:job_board"] = { title = "就业公告栏", desc = "毕业季招聘与多职业路线告示。" },
    ["landmark:laochen_booth"] = { title = "老陈岗亭", desc = "夜市网格管理岗亭，合规经营有奖。" },
    ["landmark:incubator_office"] = { title = "孵化楼101", desc = "开放式创业空间，踩槽可建工位。" },
    ["landmark:nebula_tower"] = { title = "星云写字楼", desc = "北轴大厂地标，后续开放职场线。" },
    ["landmark:recruit_booth"] = { title = "人才招聘亭", desc = "可招募1号员工陈小满加入团队。" },
    ["landmark:era_led_screen"] = { title = "时代LED大屏", desc = "记录2015至2035街区时代变迁。" },
    ["LM_A5_monument"] = { title = "平行人生碑", desc = "铭刻当年遗憾与跨年里程碑光柱。" },
    ["LM_B2_supply"] = { title = "食材补给点", desc = "采购20/40/60份冷面料并端箱回摊。" },
    ["LM_C1_patio"] = { title = "极光咖啡馆", desc = "约谈室友签纸巾BP与投资人会面。" },
    ["stall_grill_01"] = { title = "烤冷面摊", desc = "站进烹饪圈出餐，翻面可触发暴击。" },
    ["prop_laozhou_cart"] = { title = "老周二手车", desc = "老周借出的第一辆铁板烤冷面车。" },
}

---@class InteractionPointDef
---@field id string
---@field interactId? string 对应 3D 节点上的 InteractId（缺省同 id）
---@field pos? Vector3|table
---@field node? Node
---@field getPos? fun(): Vector3|nil
---@field radius? number
---@field mode "auto_cook"|"auto_hold"|"prompt"
---@field enabled? boolean
---@field priority? integer
---@field actionKind? string "talk"|"cook"|"build"|"upgrade"|"bug"|"supply"|"era"|"interact"
---@field label? string
---@field subLabel? string
---@field getLabel? fun(): string
---@field getSubLabel? fun(): string
---@field getActionKind? fun(): string
---@field holdDuration? number
---@field triggerCooldown? number
---@field goldenMin? number
---@field goldenMax? number
---@field ringId? string
---@field canAutoTrigger? fun(): boolean
---@field onAutoTick? fun(dt: number): number, string|nil, string|nil, number|nil, number|nil
---@field onHoldProgress? fun(progress: number)
---@field onTrigger? fun(source: string)
---@field onLeave? fun()
---@field onFarTap? fun(hitPos: Vector3)
---@field landmarkName? string
---@field landmarkDesc? string

---@class InteractionPointEntry
---@field id string
---@field interactId string
---@field pos Vector3|nil
---@field node Node|nil
---@field getPos (fun(): Vector3|nil)|nil
---@field radius number
---@field mode "auto_cook"|"auto_hold"|"prompt"
---@field enabled boolean
---@field priority integer
---@field actionKind string
---@field label string
---@field subLabel string
---@field getLabel (fun(): string)|nil
---@field getSubLabel (fun(): string)|nil
---@field getActionKind (fun(): string)|nil
---@field holdDuration number
---@field triggerCooldown number|nil
---@field goldenMin number|nil
---@field goldenMax number|nil
---@field ringId string|nil
---@field canAutoTrigger (fun(): boolean)|nil
---@field onAutoTick (fun(dt: number): number, string|nil, string|nil, number|nil, number|nil)|nil
---@field onHoldProgress (fun(progress: number))|nil
---@field onTrigger (fun(source: string))|nil
---@field onLeave (fun())|nil
---@field onFarTap (fun(hitPos: Vector3))|nil
---@field landmarkName string|nil
---@field landmarkDesc string|nil
---@field cooldown number

---@class InteractionContextAction
---@field id string
---@field label string
---@field subLabel string
---@field actionKind string
---@field progress number|nil
---@field goldenMin number|nil
---@field goldenMax number|nil
---@field callback fun()

---@class InteractionSystemCallbacks
---@field onContextChanged? fun(action: InteractionContextAction|nil)
---@field onLandmarkTap? fun(interactId: string, pos: Vector3, title: string, desc: string)
---@field onSetTempTarget? fun(pos: Vector3|nil, title: string|nil)
---@field onPlayClick? fun()

---@class InteractionSystemInstance
---@field points_ table<string, InteractionPointEntry>
---@field order_ string[]
---@field byInteractId_ table<string, string>
---@field guide_ table|nil
---@field callbacks_ InteractionSystemCallbacks
---@field scanTimer_ number
---@field activePointId_ string|nil
---@field activeCookId_ string|nil
---@field holdElapsed_ number
---@field currentProgress_ number|nil
---@field currentContext_ InteractionContextAction|nil
---@field lastContextSig_ string
---@field lastPlayerPos_ Vector3|nil
---@field tempNavTarget_ Vector3|nil
---@field tempNavLabel_ string|nil
---@field tempNavTimer_ number
---@field cameraModeGetter_ (fun(): string)|nil
---@field npcTalkRoutes_ table<string, fun(source?: string)>
local InteractionSystemInstance = {}
InteractionSystemInstance.__index = InteractionSystemInstance

---@class InteractionSystem
local InteractionSystem = {}

--- 将 Vector3 / {x,y,z} / {1,2,3} 转为 Vector3
---@param raw any
---@return Vector3|nil
local function resolveVec3(raw)
    if raw == nil then
        return nil
    end
    if type(raw) == "table" then
        local x = tonumber(raw.x or raw[1]) or 0.0
        local y = tonumber(raw.y or raw[2]) or 0.0
        local z = tonumber(raw.z or raw[3]) or 0.0
        return Vector3(x, y, z)
    end
    local ok, vec = pcall(function()
        return Vector3(raw.x, raw.y, raw.z)
    end)
    if ok then
        return vec
    end
    return nil
end

--- 读取交互点当前世界坐标（优先 getPos > node > 静态 pos）
---@param entry InteractionPointEntry
---@return Vector3|nil
local function getEntryPos(entry)
    if entry.getPos ~= nil then
        local ok, p = pcall(entry.getPos)
        if ok and p ~= nil then
            return resolveVec3(p)
        end
    end
    if entry.node ~= nil then
        local ok, wp = pcall(function()
            return entry.node.worldPosition
        end)
        if ok and wp ~= nil then
            return wp
        end
    end
    return entry.pos
end

--- 水平距离平方
---@param a Vector3
---@param b Vector3
---@return number
local function horizDistSq(a, b)
    local dx = a.x - b.x
    local dz = a.z - b.z
    return dx * dx + dz * dz
end

--- 读取交互点实时文案与动作类型
---@param entry InteractionPointEntry
---@return string label, string subLabel, string actionKind
local function evalPointText(entry)
    local label = entry.label
    if entry.getLabel ~= nil then
        local ok, val = pcall(entry.getLabel)
        if ok and type(val) == "string" and val ~= "" then
            label = val
        end
    end
    local subLabel = entry.subLabel
    if entry.getSubLabel ~= nil then
        local ok, val = pcall(entry.getSubLabel)
        if ok and type(val) == "string" then
            subLabel = val
        end
    end
    local kind = entry.actionKind
    if entry.getActionKind ~= nil then
        local ok, val = pcall(entry.getActionKind)
        if ok and type(val) == "string" and val ~= "" then
            kind = val
        end
    end
    return label, subLabel, kind
end

--- 创建 3D 场景交互系统实例
---@param opts? { guide?: table, callbacks?: InteractionSystemCallbacks, getCameraMode?: fun(): string }
---@return InteractionSystemInstance
function InteractionSystem.Create(opts)
    local cfg = opts or {}
    local self = setmetatable({}, InteractionSystemInstance)
    self.points_ = {}
    self.order_ = {}
    self.byInteractId_ = {}
    self.guide_ = cfg.guide
    self.callbacks_ = cfg.callbacks or {}
    self.cameraModeGetter_ = cfg.getCameraMode
    self.scanTimer_ = SCAN_INTERVAL
    self.activePointId_ = nil
    self.activeCookId_ = nil
    self.holdElapsed_ = 0.0
    self.currentProgress_ = nil
    self.currentContext_ = nil
    self.lastContextSig_ = ""
    self.lastPlayerPos_ = nil
    self.tempNavTarget_ = nil
    self.tempNavLabel_ = nil
    self.tempNavTimer_ = 0.0
    self.npcTalkRoutes_ = {}
    return self
end

--- 规范化 NPC 路由键（统一剥离 "npc:" 前缀）
---@param npcId string
---@return string
local function normalizeNpcRouteId(npcId)
    local raw = tostring(npcId or "")
    if string.sub(raw, 1, 4) == "npc:" then
        return string.sub(raw, 5)
    end
    return raw
end

--- 注册单个 NPC 对话路由处理器
---@param npcId string
---@param handler fun(source?: string)
function InteractionSystemInstance:RegisterNpcTalkHandler(npcId, handler)
    local key = normalizeNpcRouteId(npcId)
    if key ~= "" and type(handler) == "function" then
        self.npcTalkRoutes_[key] = handler
    end
end

--- 批量注册 NPC 对话路由表 { [npcId] = handler }
---@param routeMap table<string, fun(source?: string)>
function InteractionSystemInstance:RegisterNpcTalkRoutes(routeMap)
    if type(routeMap) ~= "table" then
        return
    end
    for npcId, handler in pairs(routeMap) do
        self:RegisterNpcTalkHandler(npcId, handler)
    end
end

--- 注销单个 NPC 对话路由处理器
---@param npcId string
function InteractionSystemInstance:UnregisterNpcTalkHandler(npcId)
    local key = normalizeNpcRouteId(npcId)
    if key ~= "" then
        self.npcTalkRoutes_[key] = nil
    end
end

--- 查询已注册的 NPC 对话路由处理器
---@param npcId string
---@return (fun(source?: string))|nil
function InteractionSystemInstance:GetNpcTalkHandler(npcId)
    local key = normalizeNpcRouteId(npcId)
    if key == "" then
        return nil
    end
    return self.npcTalkRoutes_[key]
end

--- 查询已注册的全部 NPC 路由 ID 列表（升序，便于自检与扩展）
---@return string[]
function InteractionSystemInstance:GetRegisteredNpcIds()
    local ids = {}
    for k, _ in pairs(self.npcTalkRoutes_) do
        table.insert(ids, k)
    end
    table.sort(ids)
    return ids
end

--- 按路由表安全派发 NPC 对话
---@param npcId string
---@param source? string
---@return boolean handled
function InteractionSystemInstance:DispatchNpcTalk(npcId, source)
    local handler = self:GetNpcTalkHandler(npcId)
    if type(handler) ~= "function" then
        return false
    end
    local ok, err = pcall(handler, source)
    if not ok then
        print("[InteractionSystem] DispatchNpcTalk error (" .. tostring(npcId) .. "): " .. tostring(err))
    end
    return ok
end

--- 绑定/更新回调（供 main.lua 挂载 MinimalHUD 与 WorldOverlay）
---@param callbacks InteractionSystemCallbacks
function InteractionSystemInstance:SetCallbacks(callbacks)
    self.callbacks_ = callbacks or {}
end

--- 绑定 QuestVisualGuide（用于自动同步地面圈进度条）
---@param guide table|nil
function InteractionSystemInstance:SetVisualGuide(guide)
    self.guide_ = guide
end

--- 注册或更新一个 3D 交互点
---@param def InteractionPointDef
---@return InteractionPointEntry
function InteractionSystemInstance:RegisterPoint(def)
    local id = tostring(def.id)
    local existing = self.points_[id]
    local interactId = tostring(def.interactId or id)

    ---@type InteractionPointEntry
    local entry = {
        id = id,
        interactId = interactId,
        pos = resolveVec3(def.pos),
        node = def.node,
        getPos = def.getPos,
        radius = math.max(0.6, tonumber(def.radius) or DEFAULT_RADIUS),
        mode = def.mode or "prompt",
        enabled = (def.enabled ~= false),
        priority = math.floor(tonumber(def.priority) or 10),
        actionKind = def.actionKind or "interact",
        label = tostring(def.label or "交互"),
        subLabel = tostring(def.subLabel or ""),
        getLabel = def.getLabel,
        getSubLabel = def.getSubLabel,
        getActionKind = def.getActionKind,
        holdDuration = math.max(0.25, tonumber(def.holdDuration) or DEFAULT_HOLD_DURATION),
        triggerCooldown = def.triggerCooldown ~= nil and math.max(0.0, tonumber(def.triggerCooldown) or 0.0) or nil,
        goldenMin = def.goldenMin ~= nil and tonumber(def.goldenMin) or nil,
        goldenMax = def.goldenMax ~= nil and tonumber(def.goldenMax) or nil,
        ringId = def.ringId,
        canAutoTrigger = def.canAutoTrigger,
        onAutoTick = def.onAutoTick,
        onHoldProgress = def.onHoldProgress,
        onTrigger = def.onTrigger,
        onLeave = def.onLeave,
        onFarTap = def.onFarTap,
        landmarkName = def.landmarkName,
        landmarkDesc = def.landmarkDesc,
        cooldown = 0.0,
    }

    self.points_[id] = entry
    self.byInteractId_[interactId] = id
    if existing == nil then
        table.insert(self.order_, id)
    end
    return entry
end

--- 注销一个 3D 交互点
---@param id string
function InteractionSystemInstance:UnregisterPoint(id)
    local entry = self.points_[id]
    if entry == nil then
        return
    end
    if self.activePointId_ == id then
        self:_leavePoint(entry)
        self.activePointId_ = nil
        self.holdElapsed_ = 0.0
    end
    if self.activeCookId_ == id then
        self.activeCookId_ = nil
    end
    if self.byInteractId_[entry.interactId] == id then
        self.byInteractId_[entry.interactId] = nil
    end
    self.points_[id] = nil
    for i = #self.order_, 1, -1 do
        if self.order_[i] == id then
            table.remove(self.order_, i)
            break
        end
    end
end

--- 启停指定交互点（关闭时自动清空残留进度环）
---@param id string
---@param enabled boolean
function InteractionSystemInstance:SetPointEnabled(id, enabled)
    local entry = self.points_[id]
    if entry == nil then
        return
    end
    local nextVal = (enabled == true)
    if entry.enabled == nextVal then
        return
    end
    entry.enabled = nextVal
    if not nextVal then
        if self.activePointId_ == id then
            self:_leavePoint(entry)
            self.activePointId_ = nil
            self.holdElapsed_ = 0.0
            self:_publishContext(nil)
        end
        if self.activeCookId_ == id then
            self.activeCookId_ = nil
        end
    end
end

--- 更新交互点静态位置
---@param id string
---@param pos Vector3|table
function InteractionSystemInstance:UpdatePointPos(id, pos)
    local entry = self.points_[id]
    if entry ~= nil then
        entry.pos = resolveVec3(pos)
    end
end

--- 获取已注册交互点
---@param id string
---@return InteractionPointEntry|nil
function InteractionSystemInstance:GetPoint(id)
    return self.points_[id]
end

--- 内部：离开交互点时重置地面进度与回调
---@param entry InteractionPointEntry|nil
function InteractionSystemInstance:_leavePoint(entry)
    if entry == nil then
        return
    end
    if entry.ringId ~= nil and self.guide_ ~= nil and self.guide_.SetRingProgress ~= nil then
        self.guide_:SetRingProgress(entry.ringId, 0.0)
    end
    if entry.onLeave ~= nil then
        pcall(entry.onLeave)
    end
end

--- 内部：安全触发交互点
---@param entry InteractionPointEntry
---@param source string "auto_hold"|"button"|"raycast"|"hotkey"
---@return boolean
function InteractionSystemInstance:_fireTrigger(entry, source)
    if entry == nil or not entry.enabled then
        return false
    end
    local customCd = entry.triggerCooldown
    if source == "auto_hold" and entry.cooldown > 0.0 then
        return false
    end
    if customCd ~= nil and customCd > 0.0 and entry.cooldown > 0.0 then
        return false
    end
    entry.cooldown = (customCd ~= nil and customCd > 0.0) and customCd or TRIGGER_COOLDOWN
    if self.callbacks_.onPlayClick ~= nil and source ~= "auto_hold" then
        pcall(self.callbacks_.onPlayClick)
    end
    if entry.onTrigger ~= nil then
        local ok, err = pcall(entry.onTrigger, source)
        if not ok then
            print("[InteractionSystem] onTrigger error (" .. entry.id .. "): " .. tostring(err))
        end
        return ok
    end
    return false
end

--- 内部：发布当前上下文动作（带去重，避免每帧重复刷新 HUD）
---@param action InteractionContextAction|nil
function InteractionSystemInstance:_publishContext(action)
    self.currentContext_ = action
    local sig = ""
    if action ~= nil then
        local progBucket = action.progress ~= nil and math.floor(action.progress * 40.0 + 0.5) or -1
        local gMinBucket = action.goldenMin ~= nil and math.floor(action.goldenMin * 100.0 + 0.5) or -1
        local gMaxBucket = action.goldenMax ~= nil and math.floor(action.goldenMax * 100.0 + 0.5) or -1
        sig = string.format("%s|%s|%s|%s|%d|%d|%d", action.id, action.label, action.subLabel, action.actionKind, progBucket, gMinBucket, gMaxBucket)
    end
    if sig ~= self.lastContextSig_ then
        self.lastContextSig_ = sig
        if self.callbacks_.onContextChanged ~= nil then
            pcall(self.callbacks_.onContextChanged, action)
        end
    end
end

--- 内部：扫描离主角最近且优先级最高的交互点
---@param playerPos Vector3
---@return InteractionPointEntry|nil bestEntry
function InteractionSystemInstance:_scanNearestPoint(playerPos)
    ---@type InteractionPointEntry|nil
    local bestEntry = nil
    local bestScore = -1e9

    for i = 1, #self.order_ do
        local entry = self.points_[self.order_[i]]
        if entry ~= nil and entry.enabled then
            local p = getEntryPos(entry)
            if p ~= nil then
                local distSq = horizDistSq(playerPos, p)
                local rSq = entry.radius * entry.radius
                if distSq <= rSq then
                    -- 优先级占主导，同优先级内越近得分越高
                    local dist = math.sqrt(distSq)
                    local score = entry.priority * 100.0 - dist * 5.0
                    if score > bestScore then
                        bestScore = score
                        bestEntry = entry
                    end
                end
            end
        end
    end
    return bestEntry
end

--- 逻辑帧更新：每 0.1s 扫描距离，每帧平滑推进 auto_hold / auto_cook
---@param dt number
---@param playerPos Vector3|nil
function InteractionSystemInstance:Update(dt, playerPos)
    local step = math.max(0.0, tonumber(dt) or 0.0)
    if playerPos ~= nil then
        self.lastPlayerPos_ = resolveVec3(playerPos)
    end

    -- 1. 递减冷却时间与临时地标导航
    for i = 1, #self.order_ do
        local entry = self.points_[self.order_[i]]
        if entry ~= nil and entry.cooldown > 0.0 then
            entry.cooldown = math.max(0.0, entry.cooldown - step)
        end
    end

    if self.tempNavTarget_ ~= nil then
        self.tempNavTimer_ = self.tempNavTimer_ - step
        local arrived = false
        if self.lastPlayerPos_ ~= nil then
            arrived = horizDistSq(self.lastPlayerPos_, self.tempNavTarget_) <= (3.2 * 3.2)
        end
        if arrived or self.tempNavTimer_ <= 0.0 then
            self:ClearTempNavTarget()
        end
    end

    if self.lastPlayerPos_ == nil then
        self:_publishContext(nil)
        return
    end

    -- 2. 每 0.1s 扫描一次距离，更新当前命中点
    self.scanTimer_ = self.scanTimer_ + step
    if self.scanTimer_ >= SCAN_INTERVAL then
        self.scanTimer_ = 0.0
        local best = self:_scanNearestPoint(self.lastPlayerPos_)
        local nextId = best and best.id or nil
        if nextId ~= self.activePointId_ then
            if self.activePointId_ ~= nil then
                self:_leavePoint(self.points_[self.activePointId_])
            end
            self.activePointId_ = nextId
            self.holdElapsed_ = 0.0
            self.currentProgress_ = nil
        end
    end

    -- 3. 校验当前激活点有效性并按模式推进
    local active = self.activePointId_ and self.points_[self.activePointId_] or nil
    if active == nil or not active.enabled then
        if active ~= nil then
            self:_leavePoint(active)
        end
        self.activePointId_ = nil
        self.holdElapsed_ = 0.0
        self.currentProgress_ = nil
        self:_publishContext(nil)
        return
    end

    local label, subLabel, actionKind = evalPointText(active)
    ---@type number|nil
    local progress = nil
    ---@type number|nil
    local goldenMin = nil
    ---@type number|nil
    local goldenMax = nil

    if active.mode == "auto_hold" then
        local canAuto = true
        if active.canAutoTrigger ~= nil then
            local ok, res = pcall(active.canAutoTrigger)
            canAuto = (ok and res == true)
        end

        if canAuto and active.cooldown <= 0.0 then
            self.holdElapsed_ = self.holdElapsed_ + step
            progress = math.min(1.0, self.holdElapsed_ / active.holdDuration)
            if active.ringId ~= nil and self.guide_ ~= nil and self.guide_.SetRingProgress ~= nil then
                self.guide_:SetRingProgress(active.ringId, progress)
            end
            if active.onHoldProgress ~= nil then
                pcall(active.onHoldProgress, progress)
            end
            if progress >= 1.0 then
                self.holdElapsed_ = 0.0
                if active.ringId ~= nil and self.guide_ ~= nil and self.guide_.SetRingProgress ~= nil then
                    self.guide_:SetRingProgress(active.ringId, 0.0)
                end
                self:_fireTrigger(active, "auto_hold")
                -- 触发后立刻重新扫描一次，避免禁用点残留一帧
                self.scanTimer_ = SCAN_INTERVAL
                local postEntry = self.activePointId_ and self.points_[self.activePointId_] or nil
                if postEntry == nil or not postEntry.enabled then
                    self.activePointId_ = nil
                    self:_publishContext(nil)
                    return
                end
                progress = 0.0
            end
        else
            self.holdElapsed_ = 0.0
            progress = 0.0
            if active.ringId ~= nil and self.guide_ ~= nil and self.guide_.SetRingProgress ~= nil then
                self.guide_:SetRingProgress(active.ringId, 0.0)
            end
        end
    elseif active.mode == "auto_cook" then
        self.activeCookId_ = active.id
        if active.onAutoTick ~= nil then
            local ok, p, dynLabel, dynSub, dynGoldMin, dynGoldMax = pcall(active.onAutoTick, step)
            if ok then
                progress = tonumber(p)
                if type(dynLabel) == "string" and dynLabel ~= "" then
                    label = dynLabel
                end
                if type(dynSub) == "string" then
                    subLabel = dynSub
                end
                goldenMin = tonumber(dynGoldMin)
                goldenMax = tonumber(dynGoldMax)
            end
        else
            goldenMin = active.goldenMin
            goldenMax = active.goldenMax
        end
        if active.ringId ~= nil and self.guide_ ~= nil and self.guide_.SetRingProgress ~= nil then
            self.guide_:SetRingProgress(active.ringId, progress or 0.0)
        end
    end

    self.currentProgress_ = progress

    local capturedEntry = active
    ---@type InteractionContextAction
    local ctxAction = {
        id = capturedEntry.id,
        label = label,
        subLabel = subLabel,
        actionKind = actionKind,
        progress = progress,
        goldenMin = goldenMin,
        goldenMax = goldenMax,
        callback = function()
            if capturedEntry.mode == "auto_hold" then
                self.holdElapsed_ = 0.0
                if capturedEntry.ringId ~= nil and self.guide_ ~= nil and self.guide_.SetRingProgress ~= nil then
                    self.guide_:SetRingProgress(capturedEntry.ringId, 0.0)
                end
            end
            self:_fireTrigger(capturedEntry, "button")
            self.scanTimer_ = SCAN_INTERVAL
        end,
    }
    self:_publishContext(ctxAction)
end

--- 获取当前主交互上下文（供 MinimalHUD 右下大按钮渲染）
---@return InteractionContextAction|nil
function InteractionSystemInstance:GetActiveContext()
    return self.currentContext_
end

--- 主动触发当前激活的上下文按钮（支持键盘快捷键或测试调用）
---@return boolean
function InteractionSystemInstance:TriggerCurrentAction()
    if self.currentContext_ ~= nil and self.currentContext_.callback ~= nil then
        self.currentContext_.callback()
        return true
    end
    return false
end

--- 获取临时地标导航目标（点击远处地标时生效）
---@return Vector3|nil targetPos, string|nil label
function InteractionSystemInstance:GetTempNavTarget()
    return self.tempNavTarget_, self.tempNavLabel_
end

--- 清除临时地标导航目标
function InteractionSystemInstance:ClearTempNavTarget()
    if self.tempNavTarget_ == nil then
        return
    end
    self.tempNavTarget_ = nil
    self.tempNavLabel_ = nil
    self.tempNavTimer_ = 0.0
    if self.callbacks_.onSetTempTarget ~= nil then
        pcall(self.callbacks_.onSetTempTarget, nil, nil)
    end
end

--- 切换存档 / 重开新局时彻底清空运行时活动交互点、蓄力进度、冷却与临时导航
function InteractionSystemInstance:ResetRuntimeState()
    if self.activePointId_ ~= nil then
        self:_leavePoint(self.points_[self.activePointId_])
    end
    self.activePointId_ = nil
    self.activeCookId_ = nil
    self.holdElapsed_ = 0.0
    self.currentProgress_ = nil
    self.scanTimer_ = SCAN_INTERVAL
    for i = 1, #self.order_ do
        local entry = self.points_[self.order_[i]]
        if entry ~= nil then
            entry.cooldown = 0.0
        end
    end
    self:ClearTempNavTarget()
    self.lastContextSig_ = "__reset__"
    self:_publishContext(nil)
end

--- 沿射线命中的节点父链向上查找 InteractId（支持 StaticModelMerger 合批节点）
---@param hitNode Node|nil
---@return string|nil interactId, string|nil interactKind, Node|nil ownerNode
local function findInteractTagInHierarchy(hitNode)
    local varKey = StringHash(GameConfig.INTERACT_VAR)
    local kindKey = StringHash(GameConfig.INTERACT_KIND_VAR)
    local cur = hitNode
    local guard = 0
    while cur ~= nil and guard < 12 do
        guard = guard + 1
        local idVar = cur:GetVar(varKey)
        if idVar ~= nil and not idVar:IsEmpty() then
            local idStr = idVar:GetString()
            if type(idStr) == "string" and idStr ~= "" then
                local kindStr = nil
                local kVar = cur:GetVar(kindKey)
                if kVar ~= nil and not kVar:IsEmpty() then
                    kindStr = kVar:GetString()
                end
                return idStr, kindStr, cur
            end
        end
        cur = cur.parent
    end
    return nil, nil, nil
end

--- 根据射线 InteractId 匹配已注册交互点
---@param interactId string
---@return InteractionPointEntry|nil
function InteractionSystemInstance:_resolvePointByInteractId(interactId)
    local mapped = self.byInteractId_[interactId]
    if mapped ~= nil and self.points_[mapped] ~= nil then
        return self.points_[mapped]
    end
    if self.points_[interactId] ~= nil then
        return self.points_[interactId]
    end
    -- 兼容 "npc:zhou_zijie" <-> "zhou_zijie"
    if string.sub(interactId, 1, 4) == "npc:" then
        local bare = string.sub(interactId, 5)
        if self.points_[bare] ~= nil then
            return self.points_[bare]
        end
    else
        local prefixed = "npc:" .. interactId
        if self.points_[prefixed] ~= nil then
            return self.points_[prefixed]
        end
    end
    return nil
end

--- 判断射线命中是否为粒子特效/雨丝包围盒（需跳过，避免遮挡后方地标建筑与 NPC）
---@param hit RayQueryResult
---@return boolean
local function isParticleHit(hit)
    local node = hit.node
    if node == nil then
        return true
    end
    local nodeName = tostring(node.name or "")
    if nodeName == "CascadeParticle" or nodeName == "RainAnchor"
        or string.find(nodeName, "Particle", 1, true) ~= nil then
        return true
    end
    local drawable = hit.drawable
    if drawable ~= nil then
        local ok, typeName = pcall(function()
            return drawable:GetTypeName()
        end)
        if ok and type(typeName) == "string" and string.find(typeName, "Particle", 1, true) ~= nil then
            return true
        end
    end
    return false
end

--- 屏幕点击 3D 射线拾取通道（由 main.lua 在过滤掉 UI/摇杆点击后调用）
---@param px number 屏幕物理 X 像素
---@param py number 屏幕物理 Y 像素
---@param camera Camera|nil
---@param octree Octree|nil
---@return table|nil tapResult { handled: boolean, mode: "trigger"|"landmark", interactId: string, pointId?: string, pos?: Vector3, title?: string }
function InteractionSystemInstance:HandleScreenTap(px, py, camera, octree)
    if camera == nil or octree == nil or graphics == nil then
        return nil
    end
    local screenW = graphics:GetWidth()
    local screenH = graphics:GetHeight()
    if screenW <= 0 or screenH <= 0 then
        return nil
    end

    local nx = px / screenW
    local ny = py / screenH
    local ray = camera:GetScreenRay(nx, ny)
    local rawHits = octree:Raycast(ray, RAY_TRIANGLE, MAX_RAYCAST_DIST, DRAWABLE_GEOMETRY)
    if type(rawHits) ~= "table" or #rawHits == 0 then
        return nil
    end

    ---@type { hit: RayQueryResult, dist: number }[]
    local sortedHits = {}
    for i = 1, #rawHits do
        local h = rawHits[i]
        if h ~= nil and h.node ~= nil then
            table.insert(sortedHits, {
                hit = h,
                dist = tonumber(h.distance) or MAX_RAYCAST_DIST,
            })
        end
    end
    table.sort(sortedHits, function(a, b)
        return a.dist < b.dist
    end)

    ---@type RayQueryResult|nil
    local result = nil
    ---@type string|nil
    local interactId = nil
    ---@type string|nil
    local interactKind = nil
    ---@type Node|nil
    local ownerNode = nil

    for i = 1, #sortedHits do
        local h = sortedHits[i].hit
        if not isParticleHit(h) then
            local id, kind, owner = findInteractTagInHierarchy(h.node)
            if id ~= nil then
                result = h
                interactId = id
                interactKind = kind
                ownerNode = owner
                break
            end
        end
    end

    if result == nil or interactId == nil then
        return nil
    end

    local hitPos = result.position or (ownerNode and ownerNode.worldPosition) or Vector3.ZERO
    local entry = self:_resolvePointByInteractId(interactId)
    local camMode = (self.cameraModeGetter_ ~= nil) and self.cameraModeGetter_() or "explore"

    -- 1. 命中已启用交互点：近处直接触发（office_build 俯视模式放宽办公室槽位点选半径）
    if entry ~= nil and entry.enabled then
        local entryPos = getEntryPos(entry) or hitPos
        local reachRadius = math.max(MIN_NEAR_TAP_RADIUS, entry.radius + NEAR_TAP_EXTRA_RADIUS)
        if camMode == "office_build" and (interactKind == "office_slot" or entry.actionKind == "build" or entry.actionKind == "bug") then
            reachRadius = OFFICE_BUILD_TAP_RADIUS
        end

        local canTriggerDirect = true
        if self.lastPlayerPos_ ~= nil then
            canTriggerDirect = horizDistSq(self.lastPlayerPos_, entryPos) <= (reachRadius * reachRadius)
        end

        if canTriggerDirect then
            self:_fireTrigger(entry, "raycast")
            self.scanTimer_ = SCAN_INTERVAL
            return {
                handled = true,
                mode = "trigger",
                interactId = interactId,
                pointId = entry.id,
                pos = entryPos,
            }
        end

        -- 距离太远：设为临时指引目标并弹出简洁气泡
        local title = entry.landmarkName or entry.label
        local desc = entry.landmarkDesc or ("点击已设导航：" .. title)
        self.tempNavTarget_ = Vector3(entryPos.x, 0.0, entryPos.z)
        self.tempNavLabel_ = title
        self.tempNavTimer_ = 14.0
        if entry.onFarTap ~= nil then
            pcall(entry.onFarTap, entryPos)
        end
        if self.callbacks_.onSetTempTarget ~= nil then
            pcall(self.callbacks_.onSetTempTarget, self.tempNavTarget_, title)
        end
        if self.callbacks_.onLandmarkTap ~= nil then
            pcall(self.callbacks_.onLandmarkTap, interactId, entryPos, title, desc)
        end
        return {
            handled = true,
            mode = "landmark",
            interactId = interactId,
            pointId = entry.id,
            pos = entryPos,
            title = title,
        }
    end

    -- 2. 命中纯地标建筑（或尚未启用的设施）：设为临时指引点并弹出地标气泡
    local info = LANDMARK_INFOS[interactId]
    local title = (info and info.title) or (ownerNode and ownerNode.name) or "街区地标"
    local desc = (info and info.desc) or "已标记为临时指引点。"
    local navPos = Vector3(hitPos.x, 0.0, hitPos.z)
    self.tempNavTarget_ = navPos
    self.tempNavLabel_ = title
    self.tempNavTimer_ = 12.0

    if self.callbacks_.onSetTempTarget ~= nil then
        pcall(self.callbacks_.onSetTempTarget, navPos, title)
    end
    if self.callbacks_.onLandmarkTap ~= nil then
        pcall(self.callbacks_.onLandmarkTap, interactId, hitPos, title, desc)
    end
    if self.callbacks_.onPlayClick ~= nil then
        pcall(self.callbacks_.onPlayClick)
    end

    return {
        handled = true,
        mode = "landmark",
        interactId = interactId,
        pos = hitPos,
        title = title,
    }
end

return InteractionSystem
