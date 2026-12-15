-- ============================================================================
-- scripts/tests/bot_common.lua
-- 《如果当年》3D 真实玩家 Bot 公共基础设施：
--   - 独立 Node + LuaScriptObject 订阅 Update / EndRendering（绝不覆盖 main.lua 全局 Update）
--   - 协程帧驱动：WaitFrames / WaitSeconds / WaitUntil
--   - 真实物理寻路 NavigateTo（仅走 _G.__BOT_API.SteerWorld + KCC + PhysicsWorld，零 Teleport 作弊）
--   - 卡死探测器：连续 1.2s 位移 < 0.35m 记 [BOT_STUCK] + 最近碰撞体扫描 + 左右绕行脱困；
--     多次受阻记 [BOT_BLOCKED] 并自动截现场图
--   - 现场截图 CaptureShot（EndRendering 捕获并 SavePNG 到 bot_audit/shots/）
--   - 全程遥测：步耗时、真实行走距离、卡死清单、发现问题列表、帧尖刺与骨骼预算监测
-- ============================================================================

---@class BotController
---@field name_ string
---@field api_ table
---@field shotsDir_ string
---@field frame_ integer
---@field elapsed_ number
---@field lastDt_ number
---@field lastWallClock_ number
---@field finished_ boolean
---@field co_ thread|nil
---@field eventNode_ Node|nil
---@field pendingShot_ { name: string, path: string, done: boolean, ok: boolean, waitFrames: integer }|nil
---@field metrics_ table[]
---@field checks_ table[]
---@field issues_ table[]
---@field stucks_ table[]
---@field shots_ table[]
---@field spikes_ table[]
---@field maxSkeletonSeen_ integer
---@field totalWalkDist_ number
local BotController = {}
BotController.__index = BotController

local DEFAULT_SHOTS_DIR = "bot_shots"

-- 模块级强引用防止 GC 回收事件节点
---@type Node|nil
local activeEventNode_ = nil

---@param s string
---@return string
local function sanitizeFileName(s)
    local out = tostring(s or "shot"):gsub("[^%w_%-]", "_")
    if out == "" then
        out = "shot"
    end
    return out
end

---@param a { x: number, z: number }
---@param b { x: number, z: number }
---@return number
function BotController.DistXZ(a, b)
    local dx = (a.x or 0.0) - (b.x or 0.0)
    local dz = (a.z or 0.0) - (b.z or 0.0)
    return math.sqrt(dx * dx + dz * dz)
end

---@param name string
---@param opts? { shotsDir?: string }
---@return BotController
function BotController.New(name, opts)
    local self = setmetatable({}, BotController)
    self:_init(name, opts)
    return self
end

---@param name string
---@param opts? { shotsDir?: string }
function BotController:_init(name, opts)
    local cfg = opts or {}
    self.name_ = tostring(name or "bot")
    self.api_ = _G.__BOT_API or {}
    self.shotsDir_ = cfg.shotsDir or DEFAULT_SHOTS_DIR
    self.frame_ = 0
    self.elapsed_ = 0.0
    self.lastDt_ = 0.016
    self.lastWallClock_ = os.clock()
    self.finished_ = false
    self.co_ = nil
    self.eventNode_ = nil
    self.pendingShot_ = nil
    self.metrics_ = {}
    self.checks_ = {}
    self.issues_ = {}
    self.stucks_ = {}
    self.shots_ = {}
    self.spikes_ = {}
    self.maxSkeletonSeen_ = 0
    self.totalWalkDist_ = 0.0
end

--- 带帧号与时间戳的唯一日志输出（避免引擎 90s 重复日志去重吞行）
---@param tag string
---@param msg string
function BotController:Log(tag, msg)
    print(string.format("[%s][f=%d t=%.2fs] %s", tag, self.frame_, self.elapsed_, tostring(msg)))
end

---@return table
function BotController:Snap()
    if type(self.api_.GetSnapshot) == "function" then
        return self.api_.GetSnapshot()
    end
    return {}
end

---@return table
function BotController:Raw()
    if type(self.api_.GetRaw) == "function" then
        return self.api_.GetRaw()
    end
    return {}
end

--- 记录结构化审计问题（不阻断执行，全量收集）
---@param severity string "P0"|"P1"|"P2"|"P3"
---@param code string
---@param detail string
function BotController:RecordIssue(severity, code, detail)
    local rec = {
        frame = self.frame_,
        elapsed = self.elapsed_,
        severity = severity,
        code = code,
        detail = detail,
    }
    table.insert(self.issues_, rec)
    self:Log("BOT_ISSUE", string.format("%s | %s | %s", severity, code, detail))
end

--- 记录单项检查结论（同时上报引擎 V.assert 计数或仅作诊断）
---@param cond boolean
---@param checkId string
---@param detail string
---@param hardAssert? boolean
---@return boolean
function BotController:Check(cond, checkId, detail, hardAssert)
    local pass = (cond == true)
    table.insert(self.checks_, {
        frame = self.frame_,
        elapsed = self.elapsed_,
        id = checkId,
        pass = pass,
        detail = detail,
    })
    self:Log("BOT_CHECK", string.format("%s | %s | %s", pass and "PASS" or "FAIL", checkId, detail))
    if hardAssert and type(_G.V) == "table" and type(_G.V.assert) == "function" then
        _G.V.assert(pass, checkId .. ": " .. detail)
    end
    return pass
end

--- 记录关卡步骤遥测指标
---@param stepId string
---@param data table
function BotController:RecordMetric(stepId, data)
    local rec = {
        step = stepId,
        frame = self.frame_,
        elapsed = self.elapsed_,
        data = data,
    }
    table.insert(self.metrics_, rec)
    local parts = {}
    for k, v in pairs(data or {}) do
        if type(v) == "number" then
            table.insert(parts, tostring(k) .. "=" .. tostring(math.floor(v * 100.0 + 0.5) / 100.0))
        else
            table.insert(parts, tostring(k) .. "=" .. tostring(v))
        end
    end
    table.sort(parts)
    self:Log("BOT_METRIC", stepId .. " | " .. table.concat(parts, " "))
end

--- 扫描主角水平面最近的若干物理碰撞体（用于 [BOT_STUCK]/[BOT_BLOCKED] 精确定位障碍物）
---@param pos { x: number, y?: number, z: number }
---@param topN? integer
---@return { name: string, dist: number, cx: number, cz: number, minX: number, maxX: number, minZ: number, maxZ: number }[]
function BotController:FindNearestColliders(pos, topN)
    local limit = topN or 3
    local raw = self:Raw()
    local scene = raw.scene
    if scene == nil then
        return {}
    end
    local colRoot = (scene --[[@as any]]):GetChild("Colliders", false)
    if colRoot == nil then
        return {}
    end

    local px = pos.x or 0.0
    local pz = pos.z or 0.0
    local list = {}
    local num = colRoot:GetNumChildren(false)
    for i = 0, num - 1 do
        local child = colRoot:GetChild(i)
        if child ~= nil and child.name ~= "Col_MainFloor" then
            local shape = child:GetComponent("CollisionShape") --[[@as CollisionShape|nil]]
            local cp = child.position
            local minX, maxX, minZ, maxZ = cp.x - 0.5, cp.x + 0.5, cp.z - 0.5, cp.z + 0.5
            if shape ~= nil then
                local okBb, bb = pcall(function()
                    return shape.worldBoundingBox
                end)
                if okBb and bb ~= nil then
                    minX = bb.min.x
                    maxX = bb.max.x
                    minZ = bb.min.z
                    maxZ = bb.max.z
                else
                    local sz = shape.size
                    minX = cp.x - sz.x * 0.5
                    maxX = cp.x + sz.x * 0.5
                    minZ = cp.z - sz.z * 0.5
                    maxZ = cp.z + sz.z * 0.5
                end
            end
            -- 点到 XZ 矩形边界的最近距离
            local dx = 0.0
            if px < minX then
                dx = minX - px
            elseif px > maxX then
                dx = px - maxX
            end
            local dz = 0.0
            if pz < minZ then
                dz = minZ - pz
            elseif pz > maxZ then
                dz = pz - maxZ
            end
            local dist = math.sqrt(dx * dx + dz * dz)
            table.insert(list, {
                name = child.name,
                dist = dist,
                cx = cp.x,
                cz = cp.z,
                minX = minX,
                maxX = maxX,
                minZ = minZ,
                maxZ = maxZ,
            })
        end
    end

    table.sort(list, function(a, b)
        return a.dist < b.dist
    end)

    local out = {}
    for i = 1, math.min(limit, #list) do
        table.insert(out, list[i])
    end
    return out
end

--- 格式化最近碰撞体摘要字符串
---@param pos { x: number, y?: number, z: number }
---@return string
function BotController:FormatNearestColliders(pos)
    local cols = self:FindNearestColliders(pos, 3)
    if #cols == 0 then
        return "none"
    end
    local parts = {}
    for _, c in ipairs(cols) do
        local dVal = math.floor((c.dist or 0.0) * 100.0 + 0.5) / 100.0
        local x0 = math.floor((c.minX or 0.0) * 10.0 + 0.5) / 10.0
        local x1 = math.floor((c.maxX or 0.0) * 10.0 + 0.5) / 10.0
        local z0 = math.floor((c.minZ or 0.0) * 10.0 + 0.5) / 10.0
        local z1 = math.floor((c.maxZ or 0.0) * 10.0 + 0.5) / 10.0
        table.insert(parts, tostring(c.name) .. " (d=" .. tostring(dVal) .. "m box=[" .. tostring(x0) .. " to " .. tostring(x1) .. ", " .. tostring(z0) .. " to " .. tostring(z1) .. "])")
    end
    return table.concat(parts, "; ")
end

--- 将 3D 世界坐标投影到当前屏幕物理像素 (px, py)
---@param worldPos Vector3|{ x: number, y: number, z: number }
---@return boolean visible, number px, number py
function BotController:ProjectToScreen(worldPos)
    local raw = self:Raw()
    local player = raw.player
    if player == nil or graphics == nil then
        return false, 0.0, 0.0
    end
    local playerAny = player --[[@as any]]
    local cam = playerAny:GetCamera()
    local camNode = playerAny:GetCameraNode()
    if cam == nil or camNode == nil then
        return false, 0.0, 0.0
    end
    local wp = worldPos --[[@as any]]
    if type(worldPos) == "table" then
        wp = Vector3(worldPos.x or 0.0, worldPos.y or 0.0, worldPos.z or 0.0)
    end
    local toTarget = (wp - camNode.worldPosition) --[[@as Vector3]]
    if toTarget:DotProduct(camNode.worldDirection) <= 0.1 then
        return false, 0.0, 0.0
    end
    local sp = cam:WorldToScreenPoint(wp)
    local w = graphics:GetWidth()
    local h = graphics:GetHeight()
    local px = sp.x * w
    local py = sp.y * h
    local onScreen = (sp.x >= 0.02 and sp.x <= 0.98 and sp.y >= 0.02 and sp.y <= 0.98)
    return onScreen, px, py
end

--- 让出当前帧，在下一帧 Update 恢复协程
---@return number dt
function BotController:YieldFrame()
    local yieldFn = coroutine.yield --[[@as fun(): number]]
    return yieldFn()
end

---@param n integer
function BotController:WaitFrames(n)
    local count = math.max(1, math.floor(n or 1))
    for _ = 1, count do
        self:YieldFrame()
    end
end

---@param sec number
function BotController:WaitSeconds(sec)
    local target = math.max(0.0, tonumber(sec) or 0.0)
    local acc = 0.0
    while acc < target do
        local dt = self:YieldFrame() or 0.016
        acc = acc + dt
    end
end

--- 等待条件满足或超时
---@param condFn fun(snap: table): boolean
---@param timeoutSec number
---@return boolean ok, number elapsed, table snap
function BotController:WaitUntil(condFn, timeoutSec)
    local limit = math.max(0.1, tonumber(timeoutSec) or 10.0)
    local acc = 0.0
    while acc < limit do
        local snap = self:Snap()
        if condFn(snap) then
            return true, acc, snap
        end
        local dt = self:YieldFrame() or 0.016
        acc = acc + dt
    end
    return false, acc, self:Snap()
end

--- 捕获当前渲染帧并保存 PNG（使用沙箱允许的相对路径 bot_shots/<name>.png）
---@param shotName string
---@return boolean ok, string path
function BotController:CaptureShot(shotName)
    local clean = sanitizeFileName(shotName)
    if fileSystem ~= nil and type(fileSystem.CreateDir) == "function" then
        pcall(function()
            fileSystem:CreateDir(self.shotsDir_, true)
        end)
    end
    local relPath = self.shotsDir_ .. "/" .. clean .. ".png"
    self.pendingShot_ = {
        name = clean,
        path = relPath,
        done = false,
        ok = false,
        waitFrames = 1, -- 等 1 帧保证刚修改的 UI/相机完成渲染
    }
    local guard = 0
    while self.pendingShot_ ~= nil and not self.pendingShot_.done and guard < 15 do
        self:YieldFrame()
        guard = guard + 1
    end
    local ok = self.pendingShot_ ~= nil and self.pendingShot_.ok == true
    self.pendingShot_ = nil
    table.insert(self.shots_, {
        name = clean,
        path = relPath,
        ok = ok,
        frame = self.frame_,
        elapsed = self.elapsed_,
    })
    self:Log("BOT_SHOT", string.format("name=%s ok=%s path=%s", clean, tostring(ok), relPath))
    return ok, relPath
end

--- 真实物理跑图导航（纯 SteerWorld 驱动 KCC，支持静态坐标或动态 targetFn 追逐移动 NPC，内置 1.2s 卡死探测与绕行脱困，严禁 Teleport！）
---@param targetPosOrFn { x: number, y?: number, z: number }|(fun(): { x: number, y?: number, z: number }|nil)
---@param opts? table
---@return boolean arrived, table stats
function BotController:NavigateTo(targetPosOrFn, opts)
    local cfg = opts or {}
    local label = cfg.label or "nav"
    local arriveRadius = tonumber(cfg.arriveRadius) or 1.35
    local timeoutSec = tonumber(cfg.timeoutSec) or 28.0
    local faceTarget = (cfg.faceTarget ~= false)
    local untilFn = cfg.untilFn
    local maxStucks = math.floor(tonumber(cfg.maxStucks) or 6)
    local shotOnBlock = (cfg.shotOnBlock ~= false)

    local function resolveTarget(prev)
        local raw = targetPosOrFn --[[@as any]]
        if type(raw) == "function" then
            raw = raw()
        end
        if type(raw) == "table" then
            return { x = tonumber(raw.x or raw[1]) or 0.0, z = tonumber(raw.z or raw[3]) or 0.0 }
        end
        return prev or { x = 0.0, z = 0.0 }
    end

    local target = resolveTarget(nil)
    local tx, tz = target.x, target.z

    local snap0 = self:Snap()
    local pos0 = type(snap0.pos) == "table" and snap0.pos or { x = 0.0, y = 0.0, z = 0.0 }
    local startPos = { x = tonumber(pos0.x) or 0.0, y = tonumber(pos0.y) or 0.0, z = tonumber(pos0.z) or 0.0 }
    local prevPos = { x = startPos.x, z = startPos.z }
    local anchorPos = { x = startPos.x, z = startPos.z }

    local navElapsed = 0.0
    local walkDist = 0.0
    local stuckTimer = 0.0
    local stuckCount = 0
    local detourTimer = 0.0
    local detourAngleDeg = 0.0
    local yawAdjustTimer = 0.0
    local stuckEvents = {}
    local blocked = false
    local arrived = false
    local blockedReason = ""

    local DETOUR_ANGLES = { 90.0, -90.0, 130.0, -130.0, 65.0, -65.0, 160.0, -160.0 }

    while navElapsed < timeoutSec do
        target = resolveTarget(target)
        tx, tz = target.x, target.z
        local snap = self:Snap()
        local rawCur = type(snap.pos) == "table" and snap.pos or { x = 0.0, y = 0.0, z = 0.0 }
        local curPos = {
            x = tonumber(rawCur.x) or 0.0,
            y = tonumber(rawCur.y) or 0.0,
            z = tonumber(rawCur.z) or 0.0,
        }
        local stepMove = BotController.DistXZ(curPos, prevPos)
        walkDist = walkDist + stepMove
        self.totalWalkDist_ = self.totalWalkDist_ + stepMove
        prevPos = { x = curPos.x, z = curPos.z }

        -- 监测穿地/浮空异常
        if curPos.y < -0.15 or curPos.y > 0.70 then
            self:RecordIssue("P1", "PLAYER_Y_ANOMALY", string.format("step=%s pos=(%.2f,%.2f,%.2f)", label, curPos.x, curPos.y, curPos.z))
        end

        local dist = BotController.DistXZ(curPos, target)
        if untilFn ~= nil and untilFn(snap) then
            arrived = true
            break
        end
        if dist <= arriveRadius then
            arrived = true
            break
        end

        -- 若弹窗意外打开导致 VirtualControls 被锁，直接记为阻塞信号而非假移动
        if snap.modals and snap.modals.anyOpen then
            stuckTimer = stuckTimer + self.lastDt_
            if stuckTimer >= 1.2 then
                stuckCount = stuckCount + 1
                local detail = string.format(
                    "label=%s reason=modal_open(%s) pos=(%.2f,%.2f) target=(%.2f,%.2f) dist=%.2fm vcEnabled=%s",
                    label,
                    tostring(snap.modals.contextMode or (snap.modals.quickStart and "quickStart") or (snap.modals.endingModal and "ending")),
                    curPos.x, curPos.z, tx, tz, dist, tostring(snap.vcEnabled)
                )
                self:Log("BOT_STUCK", detail)
                table.insert(stuckEvents, detail)
                table.insert(self.stucks_, { frame = self.frame_, elapsed = self.elapsed_, label = label, detail = detail })
                stuckTimer = 0.0
                if stuckCount >= maxStucks then
                    blocked = true
                    blockedReason = "modal_blocking_movement"
                    break
                end
            end
        else
            local dx = tx - curPos.x
            local dz = tz - curPos.z
            local steerX, steerZ = dx, dz

            if detourTimer > 0.0 then
                detourTimer = detourTimer - self.lastDt_
                local rad = math.rad(detourAngleDeg)
                local cs, sn = math.cos(rad), math.sin(rad)
                steerX = dx * cs - dz * sn
                steerZ = dx * sn + dz * cs
            end

            -- 像真实玩家一样微调镜头朝向行进目标（避免 8 向死区抖动且便于截清目标）
            yawAdjustTimer = yawAdjustTimer + self.lastDt_
            if faceTarget and yawAdjustTimer >= 0.25 and snap.cameraMode ~= "office_build" and snap.cameraMode ~= "era_flyover" and not snap.cameraOverride then
                yawAdjustTimer = 0.0
                local desiredYaw = math.deg(math.atan(dx, dz))
                local diff = ((desiredYaw - snap.cameraYaw + 540.0) % 360.0) - 180.0
                if math.abs(diff) > 12.0 then
                    self.api_.SetCameraYaw(snap.cameraYaw + diff * 0.45)
                end
            end

            local okSteer, steerErr = self.api_.SteerWorld(steerX, steerZ, true)
            if not okSteer then
                self:RecordIssue("P1", "STEER_FAILED", string.format("label=%s err=%s vcEnabled=%s modal=%s", label, tostring(steerErr), tostring(snap.vcEnabled), tostring(snap.modals and snap.modals.anyOpen)))
            end

            -- 1.2s 卡死探测器
            stuckTimer = stuckTimer + self.lastDt_
            if stuckTimer >= 1.2 then
                local disp = BotController.DistXZ(curPos, anchorPos)
                if disp < 0.35 then
                    stuckCount = stuckCount + 1
                    local nearCols = self:FormatNearestColliders(curPos)
                    local detail = string.format(
                        "label=%s #%d pos=(%.2f,%.2f,%.2f) target=(%.2f,%.2f) dist=%.2fm disp1.2s=%.2fm cam=%s near=[%s]",
                        label, stuckCount, curPos.x, curPos.y, curPos.z, tx, tz, dist, disp, tostring(snap.cameraMode), nearCols
                    )
                    self:Log("BOT_STUCK", detail)
                    table.insert(stuckEvents, detail)
                    table.insert(self.stucks_, {
                        frame = self.frame_,
                        elapsed = self.elapsed_,
                        label = label,
                        pos = { x = curPos.x, y = curPos.y, z = curPos.z },
                        target = { x = tx, z = tz },
                        dist = dist,
                        disp = disp,
                        near = nearCols,
                        detail = detail,
                    })

                    if stuckCount >= maxStucks then
                        blocked = true
                        blockedReason = "repeated_stuck_near_" .. nearCols
                        break
                    end

                    -- 触发绕行脱困
                    detourAngleDeg = DETOUR_ANGLES[((stuckCount - 1) % #DETOUR_ANGLES) + 1] or 90.0
                    detourTimer = 1.05 + (stuckCount % 2) * 0.25
                    self:Log("BOT_DETOUR", string.format("label=%s angle=%.0fdeg dur=%.2fs", label, detourAngleDeg, detourTimer))
                end
                anchorPos = { x = curPos.x, z = curPos.z }
                stuckTimer = 0.0
            end
        end

        local dt = self:YieldFrame() or 0.016
        navElapsed = navElapsed + dt
    end

    self.api_.StopMove()
    local endSnap = self:Snap()
    local rawEnd = type(endSnap.pos) == "table" and endSnap.pos or { x = 0.0, y = 0.0, z = 0.0 }
    local endPos = {
        x = tonumber(rawEnd.x) or 0.0,
        y = tonumber(rawEnd.y) or 0.0,
        z = tonumber(rawEnd.z) or 0.0,
    }
    local finalDist = BotController.DistXZ(endPos, target)

    if not arrived then
        blocked = true
        if blockedReason == "" then
            local tLim = math.floor(timeoutSec * 10.0 + 0.5) / 10.0
            local fDist = math.floor(finalDist * 100.0 + 0.5) / 100.0
            blockedReason = "timeout " .. tostring(tLim) .. "s dist=" .. tostring(fDist) .. "m near=" .. self:FormatNearestColliders(endPos)
        end
        local blockMsg = string.format(
            "label=%s pos=(%.2f,%.2f,%.2f) target=(%.2f,%.2f) finalDist=%.2fm stucks=%d reason=%s",
            label, endPos.x, endPos.y, endPos.z, tx, tz, finalDist, stuckCount, blockedReason
        )
        self:Log("BOT_BLOCKED", blockMsg)
        self:RecordIssue("P0", "NAV_BLOCKED_" .. label, blockMsg)
        if shotOnBlock then
            self:CaptureShot("blocked_" .. sanitizeFileName(label))
        end
    end

    return arrived, {
        ok = arrived,
        blocked = blocked,
        blockedReason = blockedReason,
        elapsed = navElapsed,
        walkDist = walkDist,
        stuckCount = stuckCount,
        finalDist = finalDist,
        startPos = startPos,
        endPos = endPos,
        stuckEvents = stuckEvents,
    }
end

--- 按路线依次经过多个中间路点（模拟玩家绕门/过街），仍完全靠真实物理行走
---@param waypoints { x: number, z: number }[]
---@param opts? table
---@return boolean ok, table aggStats
function BotController:FollowWaypoints(waypoints, opts)
    local cfg = opts or {}
    local totalElapsed = 0.0
    local totalWalk = 0.0
    local totalStucks = 0
    local allOk = true
    local lastStats = nil

    for i, wp in ipairs(waypoints) do
        local isLast = (i == #waypoints)
        local ok, st = self:NavigateTo(wp, {
            label = (cfg.label or "route") .. "_wp" .. tostring(i),
            arriveRadius = isLast and (cfg.arriveRadius or 1.35) or (cfg.waypointRadius or 1.6),
            timeoutSec = cfg.timeoutSec or 22.0,
            faceTarget = cfg.faceTarget,
            untilFn = isLast and cfg.untilFn or nil,
            maxStucks = cfg.maxStucks or 5,
            shotOnBlock = cfg.shotOnBlock,
        })
        totalElapsed = totalElapsed + st.elapsed
        totalWalk = totalWalk + st.walkDist
        totalStucks = totalStucks + st.stuckCount
        lastStats = st
        if not ok then
            allOk = false
            break
        end
    end

    return allOk, {
        ok = allOk,
        elapsed = totalElapsed,
        walkDist = totalWalk,
        stuckCount = totalStucks,
        finalDist = lastStats and lastStats.finalDist or 999.0,
    }
end

--- 内部帧回调（挂在独立 LuaScriptObject 上）
---@param dt number
function BotController:_onUpdate(dt)
    if self.finished_ then
        return
    end
    local step = math.max(0.0, tonumber(dt) or 0.016)
    self.frame_ = self.frame_ + 1
    self.elapsed_ = self.elapsed_ + step
    self.lastDt_ = step

    local nowClock = os.clock()
    local wallMs = (nowClock - self.lastWallClock_) * 1000.0
    self.lastWallClock_ = nowClock
    if self.frame_ > 3 and wallMs >= 100.0 then
        table.insert(self.spikes_, { frame = self.frame_, elapsed = self.elapsed_, wallMs = wallMs, dtMs = step * 1000.0 })
        self:Log("BOT_SPIKE", string.format("wall=%.1fms dt=%.1fms", wallMs, step * 1000.0))
    end

    -- 周期性监控骨骼硬预算 (<= 15)
    if self.frame_ % 15 == 0 and type(self.api_.GetSnapshot) == "function" then
        local snap = self.api_.GetSnapshot()
        if type(snap.activeSkeletonCount) == "number" then
            local skelInt = math.floor(snap.activeSkeletonCount)
            if skelInt > self.maxSkeletonSeen_ then
                self.maxSkeletonSeen_ = skelInt
            end
            if skelInt > 15 then
                local sp = type(snap.pos) == "table" and snap.pos or { x = 0.0, z = 0.0 }
                self:RecordIssue("P1", "SKELETON_BUDGET_EXCEEDED", string.format("activeSkeletonCount=%d > 15 at pos=(%.1f,%.1f)", skelInt, tonumber(sp.x) or 0.0, tonumber(sp.z) or 0.0))
            end
        end
    end

    if self.co_ ~= nil and coroutine.status(self.co_) ~= "dead" then
        local ok, err = coroutine.resume(self.co_, step)
        if not ok then
            self:RecordIssue("P0", "BOT_COROUTINE_ERROR", tostring(err))
            self:_finish(false, tostring(err))
        elseif coroutine.status(self.co_) == "dead" then
            self:_finish(true, "completed")
        end
    end
end

--- 内部渲染尾帧截图回调
function BotController:_onEndRendering()
    local shot = self.pendingShot_
    if shot == nil or shot.done then
        return
    end
    if shot.waitFrames > 0 then
        shot.waitFrames = shot.waitFrames - 1
        return
    end
    local okSave = false
    if graphics ~= nil then
        local okCall, res = pcall(function()
            local img = Image:new()
            local taken = graphics:TakeScreenShot(img)
            if not taken then
                return false
            end
            return img:SavePNG(shot.path)
        end)
        okSave = (okCall and res == true)
    end
    shot.ok = okSave
    shot.done = true
end

---@param ok boolean
---@param reason string
function BotController:_finish(ok, reason)
    if self.finished_ then
        return
    end
    self.finished_ = true
    if type(self.api_.StopMove) == "function" then
        self.api_.StopMove()
    end

    local passCount, failCount = 0, 0
    for _, c in ipairs(self.checks_) do
        if c.pass then
            passCount = passCount + 1
        else
            failCount = failCount + 1
        end
    end

    self:Log("BOT_SUMMARY", string.format(
        "bot=%s ok=%s reason=%s frames=%d simTime=%.2fs walkDist=%.1fm checks=%d/%d issues=%d stucks=%d spikes=%d maxSkel=%d shots=%d",
        self.name_, tostring(ok), tostring(reason), self.frame_, self.elapsed_, self.totalWalkDist_,
        passCount, passCount + failCount, #self.issues_, #self.stucks_, #self.spikes_, self.maxSkeletonSeen_, #self.shots_
    ))

    for i, iss in ipairs(self.issues_) do
        self:Log("BOT_ISSUE_LIST", string.format("#%d [%s] %s: %s (f=%d t=%.1fs)", i, iss.severity, iss.code, iss.detail, iss.frame, iss.elapsed))
    end

    if type(_G.V) == "table" and type(_G.V.finish) == "function" then
        _G.V.finish()
    end
end

--- 启动 Bot（在 validate-test 第 1 帧调用，第 2 帧正式接入 Update/EndRendering）
---@param scenarioFn fun(bot: BotController)
---@param maxFrames? integer 安全兜底帧号（提前打印汇总避免超时丢汇总）
function BotController:Start(scenarioFn, maxFrames)
    local V = _G.V
    local selfRef = self

    local function boot()
        selfRef.api_ = _G.__BOT_API or {}
        selfRef.lastWallClock_ = os.clock()
        selfRef.co_ = coroutine.create(function()
            scenarioFn(selfRef)
        end)

        local node = Node()
        activeEventNode_ = node
        selfRef.eventNode_ = node
        local receiver = node:CreateScriptObject("LuaScriptObject") --[[@as any]]
        if receiver ~= nil then
            receiver:SubscribeToEvent("Update", function(_self, _eventType, eventData)
                local ts = eventData["TimeStep"]
                local dt = ts ~= nil and ts:GetFloat() or 0.016
                selfRef:_onUpdate(dt)
            end)
            receiver:SubscribeToEvent("EndRendering", function(_self, _eventType, _eventData)
                selfRef:_onEndRendering()
            end)
        end
        selfRef:Log("BOT_BOOT", "started bot=" .. selfRef.name_)
    end

    if type(V) == "table" and type(V.atFrame) == "function" then
        V.atFrame(2, boot)
        if type(maxFrames) == "number" and maxFrames > 10 then
            V.atFrame(maxFrames - 2, function()
                if not selfRef.finished_ then
                    selfRef:RecordIssue("P1", "BOT_FRAME_BUDGET_HIT", "Reached maxFrames=" .. tostring(maxFrames) .. " before scenario finished")
                    selfRef:_finish(false, "frame_budget_exhausted")
                end
            end)
        end
    else
        boot()
    end
end

return BotController
