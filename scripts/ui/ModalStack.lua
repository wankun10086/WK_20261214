-- ============================================================================
-- scripts/ui/ModalStack.lua
-- 《如果当年》统一弹窗堆栈与背景 HUD / 输入锁协调器（根治 P0-01 互盖与摇杆穿透）
-- 职责：
--   1. 按唯一 ownerId 维护活跃弹窗栈（Push / Pop / ClearAll / HasOpen）
--   2. 自动同步 InputBridge:AcquireModalLock(ownerId) / ReleaseModalLock(ownerId)
--   3. 当任一全屏/半屏模态处于开启态（hideHud ~= false）时，自动调用
--      minimalHud:SetModalHidden(true) 隐藏背景 HUD（杜绝 after_06~12 背景脏漏），
--      所有 hideHud 模态关闭后自动恢复显示
-- ============================================================================

---@class ModalStackEntry
---@field ownerId string
---@field hideHud boolean
---@field hideOverlay boolean
---@field lockInput boolean
---@field allowEsc boolean
---@field priority integer
---@field onClose fun()|nil

---@class ModalStackBindOpts
---@field inputBridge? InputBridge|nil
---@field minimalHud? MinimalHUD|nil
---@field worldOverlay? WorldOverlay|nil
---@field onChange? fun(stack: ModalStack)

---@class ModalStackPushOpts
---@field hideHud? boolean 默认 true（全屏/半屏弹窗自动隐藏背景 HUD）
---@field hideOverlay? boolean 默认跟随 hideHud（自动隐藏 3D 气泡与铁板火候环，杜绝剧场穿帮）
---@field lockInput? boolean 默认 true（自动申请 InputBridge 引用计数锁）
---@field allowEsc? boolean 默认 true
---@field priority? integer 默认 0
---@field onClose? fun()|nil

---@class ModalStack
---@field entries_ ModalStackEntry[]
---@field inputBridge_ InputBridge|nil
---@field minimalHud_ MinimalHUD|nil
---@field worldOverlay_ WorldOverlay|nil
---@field onChange_ fun(stack: ModalStack)|nil
---@field lastHudHidden_ boolean
---@field lastOverlayHidden_ boolean
local ModalStack = {}
ModalStack.__index = ModalStack

---@type ModalStack|nil
local defaultInstance_ = nil

---@param opts? ModalStackBindOpts
---@return ModalStack
function ModalStack.New(opts)
    local self = setmetatable({}, ModalStack)
    self.entries_ = {}
    self.inputBridge_ = nil
    self.minimalHud_ = nil
    self.worldOverlay_ = nil
    self.onChange_ = nil
    self.lastHudHidden_ = false
    self.lastOverlayHidden_ = false
    if type(opts) == "table" then
        self:Bind(opts)
    end
    return self
end

--- 获取全局默认 ModalStack 单例（供全部 UI 浮层与 main.lua 协同使用）
---@return ModalStack
function ModalStack.GetDefault()
    if defaultInstance_ == nil then
        defaultInstance_ = ModalStack.New()
    end
    return defaultInstance_
end

---@param opts? ModalStackBindOpts
function ModalStack.BindServices(opts)
    ModalStack.GetDefault():Bind(opts)
end

---@param opts? ModalStackBindOpts
function ModalStack:Bind(opts)
    if type(opts) ~= "table" then
        return
    end
    if opts.inputBridge ~= nil then
        self.inputBridge_ = opts.inputBridge
    end
    if opts.minimalHud ~= nil then
        self.minimalHud_ = opts.minimalHud
    end
    if opts.worldOverlay ~= nil then
        self.worldOverlay_ = opts.worldOverlay
    end
    if opts.onChange ~= nil then
        self.onChange_ = opts.onChange
    end
    self:SyncServices_()
end

---@private
function ModalStack:SyncServices_()
    local anyHideHud = false
    local anyHideOverlay = false
    for _, entry in ipairs(self.entries_) do
        if entry.hideHud then
            anyHideHud = true
        end
        if entry.hideOverlay then
            anyHideOverlay = true
        end
        if entry.lockInput and self.inputBridge_ ~= nil and type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock(entry.ownerId)
        end
    end

    if self.minimalHud_ ~= nil and type(self.minimalHud_.SetModalHidden) == "function" then
        if anyHideHud ~= self.lastHudHidden_ or anyHideHud then
            self.lastHudHidden_ = anyHideHud
            self.minimalHud_:SetModalHidden(anyHideHud)
        end
    else
        self.lastHudHidden_ = anyHideHud
    end

    if self.worldOverlay_ ~= nil and type(self.worldOverlay_.SetModalHidden) == "function" then
        if anyHideOverlay ~= self.lastOverlayHidden_ or anyHideOverlay then
            self.lastOverlayHidden_ = anyHideOverlay
            self.worldOverlay_:SetModalHidden(anyHideOverlay)
        end
    else
        self.lastOverlayHidden_ = anyHideOverlay
    end

    if type(self.onChange_) == "function" then
        self.onChange_(self)
    end
end

--- 入栈或刷新指定 ownerId 的弹窗记录（幂等不重复堆叠）
---@param ownerId string
---@param opts? ModalStackPushOpts
function ModalStack:Push(ownerId, opts)
    local id = tostring(ownerId or "anonymous")
    local cfg = opts or {}
    local hideHud = cfg.hideHud ~= false
    local hideOverlay = (cfg.hideOverlay ~= nil) and (cfg.hideOverlay == true) or hideHud
    local entry = {
        ownerId = id,
        hideHud = hideHud,
        hideOverlay = hideOverlay,
        lockInput = cfg.lockInput ~= false,
        allowEsc = cfg.allowEsc ~= false,
        priority = math.floor(tonumber(cfg.priority) or 0),
        onClose = cfg.onClose,
    }

    -- 移除同 ownerId 旧记录，移至栈顶
    for i = #self.entries_, 1, -1 do
        if self.entries_[i].ownerId == id then
            table.remove(self.entries_, i)
            break
        end
    end
    table.insert(self.entries_, entry)

    if entry.lockInput and self.inputBridge_ ~= nil then
        if type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock(id)
        elseif type(self.inputBridge_.SetModalOpen) == "function" then
            self.inputBridge_:SetModalOpen(true)
        end
    end

    self:SyncServices_()
end

--- 出栈指定 ownerId，仅在所有同级隐藏需求清空后恢复背景 HUD 与输入锁
---@param ownerId string
function ModalStack:Pop(ownerId)
    local id = tostring(ownerId or "anonymous")
    local removed = false
    for i = #self.entries_, 1, -1 do
        if self.entries_[i].ownerId == id then
            table.remove(self.entries_, i)
            removed = true
            break
        end
    end

    if self.inputBridge_ ~= nil then
        if type(self.inputBridge_.ReleaseModalLock) == "function" then
            self.inputBridge_:ReleaseModalLock(id)
        elseif type(self.inputBridge_.SetModalOpen) == "function" and #self.entries_ == 0 then
            self.inputBridge_:SetModalOpen(false)
        end
    end

    if removed or self.lastHudHidden_ or self.lastOverlayHidden_ then
        self:SyncServices_()
    end
end

--- 清空全部活跃弹窗登记并恢复输入锁、HUD 与 3D 浮层
function ModalStack:ClearAll()
    local oldIds = {}
    for i = 1, #self.entries_ do
        table.insert(oldIds, self.entries_[i].ownerId)
    end
    self.entries_ = {}

    if self.inputBridge_ ~= nil then
        if type(self.inputBridge_.ReleaseModalLock) == "function" then
            for _, id in ipairs(oldIds) do
                self.inputBridge_:ReleaseModalLock(id)
            end
        end
        if type(self.inputBridge_.ClearModalLocks) == "function" then
            self.inputBridge_:ClearModalLocks()
        elseif type(self.inputBridge_.SetModalOpen) == "function" then
            self.inputBridge_:SetModalOpen(false)
        end
    end

    self.lastHudHidden_ = false
    self.lastOverlayHidden_ = false
    if self.minimalHud_ ~= nil and type(self.minimalHud_.SetModalHidden) == "function" then
        self.minimalHud_:SetModalHidden(false)
    end
    if self.worldOverlay_ ~= nil and type(self.worldOverlay_.SetModalHidden) == "function" then
        self.worldOverlay_:SetModalHidden(false)
    end
    if type(self.onChange_) == "function" then
        self.onChange_(self)
    end
end

---@return boolean
function ModalStack:HasOpen()
    return #self.entries_ > 0
end

---@param ownerId string
---@return boolean
function ModalStack:HasOwner(ownerId)
    local id = tostring(ownerId or "")
    for i = 1, #self.entries_ do
        if self.entries_[i].ownerId == id then
            return true
        end
    end
    return false
end

---@return integer
function ModalStack:Count()
    return #self.entries_
end

---@return ModalStackEntry|nil
function ModalStack:GetTop()
    if #self.entries_ == 0 then
        return nil
    end
    return self.entries_[#self.entries_]
end

--- 按 Esc 尝试关闭栈顶可关闭浮层
---@return boolean closed
function ModalStack:CloseTopByEsc()
    local top = self:GetTop()
    if top == nil or top.allowEsc == false then
        return false
    end
    if type(top.onClose) == "function" then
        top.onClose()
        return true
    end
    return false
end

return ModalStack
