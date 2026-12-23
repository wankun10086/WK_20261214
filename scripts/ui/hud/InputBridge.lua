-- ============================================================================
-- InputBridge.lua
-- 封装 urhox-libs/UI/VirtualControls（动态左摇杆 + 自动 WASD + 右侧划屏转视角）
-- 铁律：
--   1. 严禁再手动读取 input:GetKeyDown(KEY_W/A/S/D) 叠加摇杆输入
--   2. 任何弹窗/建档浮层打开时，必须成对调用：
--        VirtualControls.SetVisible(false)
--        VirtualControls.SetEnabled(false)
--      关闭后恢复（防止 VirtualControls renderOrder=999999 吞掉 UI 999990 点击）
--   3. 桌面端鼠标左键短点经 UI.FindWidgetAt 与 VirtualControls.IsTouchOccupied 过滤后
--      转发给 3D 射线拾取；右键拖拽或自由拖动旋转相机视角
-- ============================================================================

local UI = require("urhox-libs/UI")
local ModalStack = require("ui.ModalStack")
require("urhox-libs.UI.VirtualControls")

---@class InputBridgeCallbacks
---@field onLook? fun(deltaYaw: number, deltaPitch: number)
---@field onScreenTap? fun(px: number, py: number)
---@field onInteractKey? fun()
---@field onCameraCycleKey? fun()
---@field onQuestPanelKey? fun()
---@field onEscapeKey? fun()
---@field onModalOpenChanged? fun(isOpen: boolean)

---@class InputBridge
---@field initialized_ boolean
---@field modalOpen_ boolean
---@field modalLocks_ table<string, boolean>
---@field joystick_ VirtualJoystick|nil
---@field touchLook_ table|nil
---@field callbacks_ InputBridgeCallbacks
---@field dragActive_ boolean
---@field leftDownPos_ { x: number, y: number }|nil
---@field leftDownTime_ number
---@field elapsed_ number
---@field lookSensitivity_ number
---@field lastTouchScreenX_ number|nil
---@field lastTouchScreenY_ number|nil
---@field uiIgnoredTouches_ table<integer, boolean>
local InputBridge = {}
InputBridge.__index = InputBridge

--- 判断屏幕物理坐标是否落在 urhox-libs/UI 交互控件上
---@param px number 屏幕物理像素 X
---@param py number 屏幕物理像素 Y
---@return boolean
function InputBridge.IsOverUI(px, py)
    local scale = UI.GetScale()
    if type(scale) ~= "number" or scale <= 0.0 then
        scale = 1.0
    end
    local widget = UI.FindWidgetAt(px / scale, py / scale)
    return widget ~= nil
end

---@param callbacks? InputBridgeCallbacks
---@return InputBridge
function InputBridge.New(callbacks)
    local self = setmetatable({}, InputBridge)
    self:Init(callbacks)
    return self
end

---@param callbacks? InputBridgeCallbacks
function InputBridge:Init(callbacks)
    self.initialized_ = false
    self.modalOpen_ = false
    self.modalLocks_ = {}
    self.joystick_ = nil
    self.touchLook_ = nil
    self.callbacks_ = callbacks or {}
    self.dragActive_ = false
    self.leftDownPos_ = nil
    self.leftDownTime_ = 0.0
    self.elapsed_ = 0.0
    self.lookSensitivity_ = 0.22
    self.lastTouchScreenX_ = nil
    self.lastTouchScreenY_ = nil
    self.uiIgnoredTouches_ = {}
    ModalStack.GetDefault():Bind({ inputBridge = self })
end

--- 初始化 VirtualControls（必须在 Start 中调用，严禁在 NanoVGRender 中调用）
---@param controls? Controls 角色 Controls 对象（CharacterComponent.controls）
function InputBridge:Setup(controls)
    if self.initialized_ then
        if controls then
            VirtualControls.SetControls(controls)
        end
        return
    end

    VirtualControls.Initialize(1920, 1080)

    -- 动态左摇杆：PC 自动绑定 WASD（严禁再手写 GetKeyDown(KEY_W/A/S/D)）
    self.joystick_ = VirtualControls.CreateJoystick({
        position = Vector2(210, -200),
        alignment = { HA_LEFT, VA_BOTTOM },
        baseRadius = 86,
        knobRadius = 34,
        moveRadius = 56,
        deadZone = 0.14,
        isPressCenter = true,
        isReleaseReset = true,
        pressRegionRadius = 220,
        opacity = 0.42,
        activeOpacity = 0.82,
        keyBinding = "WASD",
        showKeyHints = false,
        alwaysShow = false, -- 桌面端隐藏摇杆图标，WASD 仍自动生效；移动端动态浮现
    })

    if controls then
        VirtualControls.SetControls(controls)
    end

    -- 右侧划屏旋转视角 + 短点击转发 3D 拾取（严格按触控点坐标过滤 urhox-libs/UI，绝不穿透 HUD 按钮或误读鼠标坐标）
    self.touchLook_ = VirtualControls.CreateTouchLookArea({
        regionPreset = "right_half",
        sensitivity = 0.16,
        invertY = false,
        tapMaxDistance = 12,
        tapMaxDuration = 280,
        on_look = function(deltaYaw, deltaPitch)
            if self.modalOpen_ then
                return
            end
            if type(self.callbacks_.onLook) == "function" then
                self.callbacks_.onLook(deltaYaw, deltaPitch)
            end
        end,
        on_tap = function()
            if self.modalOpen_ then
                return
            end
            if type(self.callbacks_.onScreenTap) == "function" then
                local tx = self.lastTouchScreenX_
                local ty = self.lastTouchScreenY_
                if (tx == nil or ty == nil) and self.touchLook_ ~= nil then
                    tx, ty = VirtualControls.DesignToScreen(self.touchLook_.lastX or 0.0, self.touchLook_.lastY or 0.0)
                end
                if tx ~= nil and ty ~= nil and not InputBridge.IsOverUI(tx, ty) then
                    self.callbacks_.onScreenTap(tx, ty)
                end
            end
        end,
    })

    if self.touchLook_ ~= nil then
        local tl = self.touchLook_ --[[@as table]]
        local origBegin = tl.handleTouchBegin
        local origMove = tl.handleTouchMove
        local origEnd = tl.handleTouchEnd

        tl.handleTouchBegin = function(area, touchId, x, y)
            if self.modalOpen_ then
                return false
            end
            if self.uiIgnoredTouches_[touchId] then
                return false
            end
            if InputBridge.IsOverUI(x, y) then
                self.uiIgnoredTouches_[touchId] = true
                return false
            end
            local accepted = origBegin(area, touchId, x, y)
            if accepted then
                self.lastTouchScreenX_ = x
                self.lastTouchScreenY_ = y
            end
            return accepted
        end

        tl.handleTouchMove = function(area, touchId, x, y)
            if area.touchId == touchId then
                self.lastTouchScreenX_ = x
                self.lastTouchScreenY_ = y
            end
            return origMove(area, touchId, x, y)
        end

        tl.handleTouchEnd = function(area, touchId)
            self.uiIgnoredTouches_[touchId] = nil
            local handled = origEnd(area, touchId)
            if handled then
                self.lastTouchScreenX_ = nil
                self.lastTouchScreenY_ = nil
            end
            return handled
        end
    end

    self.initialized_ = true
    -- 如果 Setup 前已标记弹窗打开，立刻同步关闭 VirtualControls
    if self.modalOpen_ then
        VirtualControls.SetVisible(false)
        VirtualControls.SetEnabled(false)
    end
end

--- 绑定或更换受控角色的 Controls
---@param controls Controls|nil
function InputBridge:BindControls(controls)
    if self.initialized_ then
        VirtualControls.SetControls(controls --[[@as any]])
    end
end

--- 更新回调表
---@param callbacks InputBridgeCallbacks
function InputBridge:SetCallbacks(callbacks)
    self.callbacks_ = callbacks or {}
end

--- 内部同步引用计数模态锁到 VirtualControls（防多套弹窗抢锁导致 999999 摇杆穿透）
---@private
function InputBridge:SyncModalLock_()
    local locked = next(self.modalLocks_) ~= nil
    if locked == self.modalOpen_ then
        return
    end
    self.modalOpen_ = locked
    self.dragActive_ = false
    self.leftDownPos_ = nil
    self.lastTouchScreenX_ = nil
    self.lastTouchScreenY_ = nil
    self.uiIgnoredTouches_ = {}
    if self.initialized_ then
        if locked then
            VirtualControls.SetVisible(false)
            VirtualControls.SetEnabled(false)
        else
            VirtualControls.SetVisible(true)
            VirtualControls.SetEnabled(true)
        end
    end
    if type(self.callbacks_.onModalOpenChanged) == "function" then
        self.callbacks_.onModalOpenChanged(locked)
    end
end

--- 按 ownerId 申请引用计数模态锁（P0-01 根治多弹窗互盖解锁穿透）
---@param ownerId? string
function InputBridge:AcquireModalLock(ownerId)
    local key = tostring(ownerId or "legacy")
    self.modalLocks_[key] = true
    self:SyncModalLock_()
end

--- 按 ownerId 释放引用计数模态锁；仅在全部持有者释放后才恢复 VirtualControls
---@param ownerId? string
function InputBridge:ReleaseModalLock(ownerId)
    local key = tostring(ownerId or "legacy")
    self.modalLocks_[key] = nil
    self:SyncModalLock_()
end

--- 清空全部模态锁（用于硬重开/读档复位）
function InputBridge:ClearModalLocks()
    self.modalLocks_ = {}
    self:SyncModalLock_()
end

---@return boolean
function InputBridge:IsModalLocked()
    return self.modalOpen_ == true
end

--- 兼容旧接口：映射至 "legacy" 持有者，保留既有调用方零回归
---@param isOpen boolean
function InputBridge:SetModalOpen(isOpen)
    if isOpen == true then
        self:AcquireModalLock("legacy")
    else
        self:ReleaseModalLock("legacy")
    end
end

---@return boolean
function InputBridge:IsModalOpen()
    return self.modalOpen_ == true
end

--- 读取虚拟摇杆 3D 平面移动方向（x, z），自动含死区与 WASD 映射
---@return number x, number z
function InputBridge:GetMovement()
    if self.modalOpen_ or not self.joystick_ then
        return 0.0, 0.0
    end
    local mx, mz = self.joystick_:getMovement(true)
    return mx or 0.0, mz or 0.0
end

--- 每帧更新（由 main.lua 唯一 HandleUpdate 驱动，不额外订阅全局事件）
---@param dt number
function InputBridge:Update(dt)
    self.elapsed_ = self.elapsed_ + (dt or 0.0)

    -- 清理已抬起的 UI 拦截触控点，避免后续复用 touchId 被误屏蔽
    if next(self.uiIgnoredTouches_) ~= nil and input ~= nil then
        local activeIds = {}
        local numTouches = input.numTouches or 0
        for i = 0, numTouches - 1 do
            local touch = input:GetTouch(i)
            if touch ~= nil then
                activeIds[touch.touchID] = true
            end
        end
        for tid in pairs(self.uiIgnoredTouches_) do
            if not activeIds[tid] then
                self.uiIgnoredTouches_[tid] = nil
            end
        end
    end

    -- 弹窗打开时仍允许 Tab（关闭任务日志）与 Esc（关闭顶层可关闭弹窗）
    if input:GetKeyPress(KEY_TAB) then
        if type(self.callbacks_.onQuestPanelKey) == "function" then
            self.callbacks_.onQuestPanelKey()
        end
    end
    if input:GetKeyPress(KEY_ESCAPE) then
        if type(self.callbacks_.onEscapeKey) == "function" then
            self.callbacks_.onEscapeKey()
        end
    end

    if self.modalOpen_ then
        return
    end

    -- 快捷键（绝不读取 KEY_W/A/S/D！）
    if input:GetKeyPress(KEY_E) or input:GetKeyPress(KEY_SPACE) then
        if type(self.callbacks_.onInteractKey) == "function" then
            self.callbacks_.onInteractKey()
        end
    end
    if input:GetKeyPress(KEY_V) then
        if type(self.callbacks_.onCameraCycleKey) == "function" then
            self.callbacks_.onCameraCycleKey()
        end
    end

    -- PC 桌面鼠标：右键按住拖拽旋转视角
    if not VirtualControls.IsMobile() then
        local rDown = input:GetMouseButtonDown(MOUSEB_RIGHT)
        if rDown then
            local mpos = input:GetMousePosition()
            if not self.dragActive_ then
                if mpos and not InputBridge.IsOverUI(mpos.x, mpos.y) then
                    self.dragActive_ = true
                end
            end
            if self.dragActive_ then
                local dx = input.mouseMoveX or 0
                local dy = input.mouseMoveY or 0
                if (dx ~= 0 or dy ~= 0) and type(self.callbacks_.onLook) == "function" then
                    self.callbacks_.onLook(dx * self.lookSensitivity_, dy * self.lookSensitivity_)
                end
            end
        else
            self.dragActive_ = false
        end

        -- PC 左键短点：先用 UI.FindWidgetAt 与 IsTouchOccupied 过滤，再转发 3D 射线拾取
        if input:GetMouseButtonPress(MOUSEB_LEFT) then
            local mpos = input:GetMousePosition()
            if mpos and not InputBridge.IsOverUI(mpos.x, mpos.y) and not VirtualControls.IsTouchOccupied(-1) then
                self.leftDownPos_ = { x = mpos.x, y = mpos.y }
                self.leftDownTime_ = self.elapsed_
            else
                self.leftDownPos_ = nil
            end
        elseif input:GetMouseButtonRelease(MOUSEB_LEFT) and self.leftDownPos_ then
            local mpos = input:GetMousePosition()
            local startPos = self.leftDownPos_
            self.leftDownPos_ = nil
            if mpos and (self.elapsed_ - self.leftDownTime_) <= 0.35 then
                local distSq = (mpos.x - startPos.x) * (mpos.x - startPos.x)
                    + (mpos.y - startPos.y) * (mpos.y - startPos.y)
                if distSq <= 144 and not InputBridge.IsOverUI(mpos.x, mpos.y) then
                    if type(self.callbacks_.onScreenTap) == "function" then
                        self.callbacks_.onScreenTap(mpos.x, mpos.y)
                    end
                end
            end
        end
    end
end

--- 退出时清理 VirtualControls
function InputBridge:Shutdown()
    if self.initialized_ then
        pcall(function()
            VirtualControls.SetControls(nil --[[@as any]])
            VirtualControls.Clear()
            VirtualControls.Shutdown()
        end)
        self.initialized_ = false
        self.joystick_ = nil
        self.touchLook_ = nil
    end
end

return InputBridge
