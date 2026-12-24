-- ============================================================================
-- scripts/ui/modals/ContextModal.lua
-- 《如果当年》轻量化模态队列与路由总控（已拆分为独立专职子模块）
-- 路由分工：
--   - StallAndDayModal：确认框 / 纪实米纸日结单 / 任务日志 / 夜市摊位 / 补货条 /
--                       南门时代报号外 / 第一章收束 / 年度报告 / 游戏设置
--   - StartupFinanceModal：钛石板创业驾驶舱 / 三联并排 Term Sheet / 法院查封东山再起
--   - LifeArchiveModal：5 Tab 人生手账 + 杂志风 NPC 人物羁绊志
--   - MetaGalleryModal：记忆殿堂（碎片商店 / 结局与徽章图鉴 / 历局对比）
--   - NarrativeTheaterModal：电影宽银幕叙事剧场（ShowSceneTheater / ShowEraChoice / ShowDialogueModal）
-- 铁律：任何浮层打开必调 inputBridge:SetModalOpen(true)，关闭必恢复 false！
-- ============================================================================

local UI = require("urhox-libs/UI")
local HUDTheme = require("ui.HUDTheme")
local MotionKit = require("ui.MotionKit")
local ModalStack = require("ui.ModalStack")
local StallAndDayModal = require("ui.modals.StallAndDayModal")
local StartupFinanceModal = require("ui.modals.StartupFinanceModal")
local LifeArchiveModal = require("ui.modals.LifeArchiveModal")
local MetaGalleryModal = require("ui.modals.MetaGalleryModal")
local NarrativeTheaterModal = require("ui.modals.NarrativeTheaterModal")
local SynergyDeckModal = require("ui.modals.SynergyDeckModal")

local COLORS = HUDTheme.COLORS

---@class QuestLogItem
---@field quest_id string
---@field type string "main"|"dynamic"|"side"|"upgrade"|"regret"
---@field title string
---@field short_hint string
---@field state string "ACTIVE"|"COMPLETED"|"LOCKED"|"AVAILABLE"|"READY_TO_TURN_IN"
---@field progressText? string
---@field tracked? boolean

---@class ContextModal
---@field root_ SafeAreaView
---@field backdrop_ Panel
---@field slot_ Panel
---@field inputBridge_ InputBridge|nil
---@field isOpen_ boolean
---@field mode_ string|nil
---@field allowEsc_ boolean
---@field dimBackdrop_ boolean
---@field preserveModalLockOnClose_ boolean
---@field queue_ table[]
---@field onNoBackdropChanged_ fun(noBackdropOpen: boolean)|nil
---@field autoCloseTimer_ number
---@field autoCloseLabel_ Label|nil
---@field activeUpdater_ fun(dt: number)|nil
---@field onCloseCb_ fun()|nil
local ContextModal = {}
ContextModal.__index = ContextModal

---@param inputBridge? InputBridge
---@return ContextModal
function ContextModal.New(inputBridge)
    local self = setmetatable({}, ContextModal)
    self:Init(inputBridge)
    return self
end

---@param inputBridge? InputBridge
function ContextModal:Init(inputBridge)
    self.inputBridge_ = inputBridge
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.dimBackdrop_ = true
    self.preserveModalLockOnClose_ = false
    self.queue_ = {}
    self.onNoBackdropChanged_ = nil
    self.autoCloseTimer_ = 0.0
    self.autoCloseLabel_ = nil
    self.activeUpdater_ = nil
    self.onCloseCb_ = nil

    self.slot_ = UI.Panel({
        id = "contextModalSlot",
        width = "100%",
        height = "100%",
        justifyContent = "center",
        alignItems = "center",
        pointerEvents = "box-none",
    })

    self.backdrop_ = UI.Panel({
        id = "contextModalBackdrop",
        width = "100%",
        height = "100%",
        backgroundColor = COLORS.overlayBackdrop,
        pointerEvents = "auto",
        children = { self.slot_ },
    })

    self.root_ = UI.SafeAreaView({
        id = "contextModalRoot",
        edges = "all",
        nativeMenuInset = true,
        position = "absolute",
        left = 0,
        top = 0,
        width = "100%",
        height = "100%",
        visible = false,
        pointerEvents = "box-none",
        children = { self.backdrop_ },
    })
end

---@return SafeAreaView
function ContextModal:GetWidget()
    return self.root_
end

---@return boolean
function ContextModal:IsOpen()
    return self.isOpen_
end

---@return string|nil
function ContextModal:GetMode()
    return self.mode_
end

---@return boolean
function ContextModal:CanCloseByEsc()
    return self.isOpen_ and (self.allowEsc_ ~= false)
end

---@param cb fun(noBackdropOpen: boolean)|nil
function ContextModal:SetOnNoBackdropChanged(cb)
    self.onNoBackdropChanged_ = cb
end

function ContextModal:ClearQueue()
    self.queue_ = {}
end

--- 实际挂载弹窗内容与遮罩状态
---@param mode string
---@param content Widget
---@param cfg table
function ContextModal:ApplyOpen_(mode, content, cfg)
    self.slot_:ClearChildren()
    self.slot_:AddChild(content)

    self.slot_.props.justifyContent = cfg.justifyContent or "center"
    self.slot_.props.alignItems = cfg.alignItems or "center"
    local isEdgeToEdge = (cfg.edgeToEdge == true)
    self.slot_:SetStyle({
        justifyContent = cfg.justifyContent or "center",
        alignItems = cfg.alignItems or "center",
        paddingTop = isEdgeToEdge and 0 or (cfg.paddingTop or 12),
        paddingBottom = isEdgeToEdge and 0 or (cfg.paddingBottom or 12),
        paddingLeft = isEdgeToEdge and 0 or 16,
        paddingRight = isEdgeToEdge and 0 or 16,
    })

    local dim = cfg.dimBackdrop ~= false
    local transparent3D = (cfg.transparent3D == true)
    self.dimBackdrop_ = dim
    self.backdrop_.props.backgroundColor = (dim and (not transparent3D)) and COLORS.overlayBackdrop or COLORS.transparent
    self.backdrop_.props.pointerEvents = (dim or transparent3D) and "auto" or "box-none"

    self.mode_ = mode
    self.onCloseCb_ = cfg.onClose
    self.allowEsc_ = (cfg.allowEsc ~= false)
    self.preserveModalLockOnClose_ = (cfg.preserveModalLockOnClose == true)
    self.autoCloseTimer_ = tonumber(cfg.autoCloseSeconds) or 0.0
    self.autoCloseLabel_ = cfg.autoCloseLabel
    self.activeUpdater_ = cfg.updater
    self.isOpen_ = true
    self.root_:SetVisible(true)

    if cfg.skipEnterAnim ~= true then
        if cfg.enterStyle == "slide_down" then
            MotionKit.EnterSlideDown(content, { duration = 0.26, offsetY = 16 })
        elseif cfg.enterStyle == "slide_up" then
            MotionKit.EnterSlideUp(content, { duration = 0.24, offsetY = 18 })
        else
            MotionKit.EnterModal(content, { duration = 0.24, offsetY = 14 })
        end
    end

    if type(self.onNoBackdropChanged_) == "function" then
        self.onNoBackdropChanged_(not dim)
    end
    local shouldHideHud = (cfg.hideHud ~= nil) and (cfg.hideHud == true) or (dim == true)
    ModalStack.GetDefault():Push("context_modal", {
        hideHud = shouldHideHud,
        lockInput = true,
        allowEsc = self.allowEsc_,
        onClose = function() self:Close(true) end,
    })
    if self.inputBridge_ then
        if type(self.inputBridge_.AcquireModalLock) == "function" then
            self.inputBridge_:AcquireModalLock("context_modal")
        else
            self.inputBridge_:SetModalOpen(true)
        end
    end
end

--- 内部打开并成对管理模态锁（已有弹窗时自动排队，绝不静默丢弃旧回调）
---@param mode string
---@param content Widget
---@param opts? table
function ContextModal:OpenWith_(mode, content, opts)
    local cfg = opts or {}
    if self.isOpen_ then
        if cfg.replace == true then
            local oldCb = self.onCloseCb_
            self:ApplyOpen_(mode, content, cfg)
            if cfg.invokeOldCallback ~= false and type(oldCb) == "function" then
                pcall(oldCb)
            end
            return
        end
        table.insert(self.queue_, {
            mode = mode,
            content = content,
            opts = cfg,
        })
        return
    end
    self:ApplyOpen_(mode, content, cfg)
end

--- 关闭当前浮层，触发回调并按序弹出队列中的下一个浮层
---@param invokeCallback? boolean 默认 true
function ContextModal:Close(invokeCallback)
    if not self.isOpen_ then
        return
    end
    local cb = self.onCloseCb_
    local preserveLock = self.preserveModalLockOnClose_
    self.isOpen_ = false
    self.mode_ = nil
    self.allowEsc_ = true
    self.dimBackdrop_ = true
    self.preserveModalLockOnClose_ = false
    self.autoCloseTimer_ = 0.0
    self.autoCloseLabel_ = nil
    self.activeUpdater_ = nil
    self.onCloseCb_ = nil
    self.slot_:ClearChildren()
    self.root_:SetVisible(false)

    if invokeCallback ~= false and type(cb) == "function" then
        cb()
    end

    if (not self.isOpen_) and #self.queue_ > 0 then
        local nextItem = table.remove(self.queue_, 1)
        self:ApplyOpen_(nextItem.mode, nextItem.content, nextItem.opts)
        return
    end

    if not self.isOpen_ then
        if type(self.onNoBackdropChanged_) == "function" then
            self.onNoBackdropChanged_(false)
        end
        if not preserveLock then
            ModalStack.GetDefault():Pop("context_modal")
            if self.inputBridge_ then
                if type(self.inputBridge_.ReleaseModalLock) == "function" then
                    self.inputBridge_:ReleaseModalLock("context_modal")
                else
                    self.inputBridge_:SetModalOpen(false)
                end
            end
        end
    end
end

-- ============================================================================
-- 0. 通用二次确认弹窗
-- ============================================================================

---@param opts table
function ContextModal:ShowConfirmDialog(opts)
    local cfg = opts or {}
    local card = StallAndDayModal.BuildConfirmDialog(cfg, function(invokeCb)
        self:Close(invokeCb)
    end, function()
        self.preserveModalLockOnClose_ = false
    end)

    self:OpenWith_("confirm_dialog", card, {
        dimBackdrop = true,
        allowEsc = true,
        replace = cfg.replace == true,
        invokeOldCallback = false,
        preserveModalLockOnClose = cfg.preserveModalLockOnCancel == true,
        onClose = cfg.onCancel,
    })
end

-- ============================================================================
-- 1. 纪实米纸经营日结单
-- ============================================================================

---@param summary table
---@param onConfirm? fun()
function ContextModal:ShowDaySettlement(summary, onConfirm)
    local built = StallAndDayModal.BuildDaySettlement(summary, function(invokeCb)
        self:Close(invokeCb)
    end)

    self:OpenWith_("day_settlement", built.widget, {
        dimBackdrop = true,
        onClose = onConfirm,
        autoCloseSeconds = built.autoCloseSeconds,
        autoCloseLabel = built.autoCloseLabel,
    })
end

-- ============================================================================
-- 2. 任务清单
-- ============================================================================

---@param items table[]
---@param onSelectTrack? fun(questId: string)
---@param onClose? fun()
function ContextModal:ShowQuestLog(items, onSelectTrack, onClose)
    local card = StallAndDayModal.BuildQuestLog(items, onSelectTrack, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("quest_log", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

-- ============================================================================
-- 3. 摊位配方 / 补给点选料条
-- ============================================================================

---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowStallMenu(view, callbacks, onClose)
    local card = StallAndDayModal.BuildStallMenu(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("stall_menu", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

---@param packs table[]
---@param cash number
---@param weather string
---@param onPick fun(packId: string)
---@param onClose? fun()
---@param opts? table
function ContextModal:ShowSupplyPicker(packs, cash, weather, onPick, onClose, opts)
    local bar = StallAndDayModal.BuildSupplyPicker(packs, cash, weather, onPick, function(invokeCb)
        self:Close(invokeCb)
    end, opts)
    self:OpenWith_("supply_picker", bar, {
        dimBackdrop = false,
        justifyContent = "flex-end",
        alignItems = "center",
        paddingBottom = 24,
        enterStyle = "slide_up",
        onClose = onClose,
    })
end

-- ============================================================================
-- 4. 跨年时代头条号外报头（顶部贴边呈现，绝不遮挡 3D 广告牌与彩车！）
-- ============================================================================

---@param eraInfo table
---@param onContinue? fun()
function ContextModal:ShowEraBanner(eraInfo, onContinue)
    local banner = StallAndDayModal.BuildEraBanner(eraInfo, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("era_banner", banner, {
        dimBackdrop = false,
        justifyContent = "flex-start",
        alignItems = "center",
        paddingTop = 14,
        enterStyle = "slide_down",
        onClose = onContinue,
    })
end

-- ============================================================================
-- 5. 第一章收束卡 & 跨年年度经营报告
-- ============================================================================

---@param info? table
---@param callbacks? table
function ContextModal:ShowChapter1WrapUp(info, callbacks)
    local cbs = callbacks or {}
    local card = StallAndDayModal.BuildChapter1WrapUp(info, cbs, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("chapter1_wrapup", card, {
        dimBackdrop = true,
        onClose = cbs.onContinueExplore,
    })
end

---@param report table
---@param onChoose? fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowAnnualReport(report, onChoose, onClose)
    local card = StallAndDayModal.BuildAnnualReport(report, onChoose, function(invokeCb)
        self:Close(invokeCb)
    end, onClose)
    self:OpenWith_("annual_report", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

-- ============================================================================
-- 6. 电影宽银幕叙事剧场（ShowSceneTheater / ShowEraChoice / ShowDialogueModal）
-- ============================================================================

--- 新接口：完整宽银幕多拍电影剧情剧场（上 66% 实时 3D 过肩运镜 + 下 34% 宽幅字幕带）
---@param spec table SceneTheaterSpec
---@param onComplete? fun(result: table)
---@param onClose? fun()
function ContextModal:ShowSceneTheater(spec, onComplete, onClose)
    local sp = type(spec) == "table" and spec or {}
    local built = NarrativeTheaterModal.BuildEmbeddedTheater(sp, {
        rootId = "modalNarrativeTheater",
        optionIdPrefix = "theater_choice_",
        twoStepConfirm = false,
        showCloseBtn = (sp.allowClose == true),
        allowSkip = (sp.allowSkip ~= false),
        onBackdropModeChange = function(transparent3D)
            if self.isOpen_ and self.mode_ == "scene_theater" then
                self.backdrop_.props.backgroundColor = transparent3D and COLORS.transparent or COLORS.overlayBackdrop
                self.slot_:SetStyle({
                    paddingTop = transparent3D and 0 or 12,
                    paddingBottom = transparent3D and 0 or 12,
                    paddingLeft = transparent3D and 0 or 16,
                    paddingRight = transparent3D and 0 or 16,
                })
            end
        end,
        onFinishScene = function(result)
            self:Close(false)
            if type(onComplete) == "function" then
                onComplete(result)
            end
        end,
        onClose = function()
            self:Close(true)
        end,
    })

    self:OpenWith_("scene_theater", built.widget, {
        dimBackdrop = true,
        hideHud = true,
        transparent3D = built.isTransparent3D == true,
        edgeToEdge = built.isTransparent3D == true,
        allowEsc = built.allowEsc,
        skipEnterAnim = true,
        updater = built.update,
        onClose = onClose,
    })
end

--- 3 选 1 时代岔路口抉择（单一 onFinishScene 路径防 P1-07 双关队列重入；保留 era_choice_* ID）
---@param choiceCfg table
---@param onPick fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowEraChoice(choiceCfg, onPick, onClose)
    local cfg = choiceCfg or {}
    local opts = (type(cfg.choices) == "table" and #cfg.choices > 0) and cfg.choices
        or (type(cfg.options) == "table" and cfg.options or {})

    local theaterSpec = {
        id = cfg.id or cfg.era_key or "era_choice",
        kind = "era_choice",
        eraYear = cfg.eraYear or cfg.era_year or cfg.year or 2018,
        chapterTag = cfg.chapterTag or cfg.tag or "时代抉择",
        location = cfg.location or "南门十字路口",
        timeTag = cfg.timeTag or "命运分岔点",
        atmosphere = cfg.atmosphere,
        callbackBadges = cfg.callbackBadges,
        title = cfg.title or "人生分岔路",
        choicePrompt = cfg.choicePrompt or cfg.prompt or "",
        beats = type(cfg.beats) == "table" and cfg.beats or {},
        choices = opts,
        fastStoryMode = cfg.fastStoryMode,
    }

    local pickedFired = false
    local built = NarrativeTheaterModal.BuildEmbeddedTheater(theaterSpec, {
        rootId = "modalEraChoice",
        optionIdPrefix = "era_choice_opt_",
        twoStepConfirm = true,
        showCloseBtn = false,
        allowSkip = (#theaterSpec.beats > 0),
        onBackdropModeChange = function(transparent3D)
            if self.isOpen_ and self.mode_ == "era_choice" then
                self.backdrop_.props.backgroundColor = transparent3D and COLORS.transparent or COLORS.overlayBackdrop
                self.slot_:SetStyle({
                    paddingTop = transparent3D and 0 or 12,
                    paddingBottom = transparent3D and 0 or 12,
                    paddingLeft = transparent3D and 0 or 16,
                    paddingRight = transparent3D and 0 or 16,
                })
            end
        end,
        onFinishScene = function(result)
            if pickedFired then
                return
            end
            pickedFired = true
            self:Close(false)
            if type(onPick) == "function" and result and result.choice ~= nil then
                onPick(result.choice)
            end
        end,
        onClose = onClose,
    })

    self:OpenWith_("era_choice", built.widget, {
        dimBackdrop = true,
        hideHud = true,
        transparent3D = built.isTransparent3D == true,
        edgeToEdge = built.isTransparent3D == true,
        allowEsc = false,
        skipEnterAnim = true,
        updater = built.update,
        onClose = function()
            if type(onClose) == "function" then
                onClose()
            end
        end,
    })
end

--- 关键 NPC 对话选项分支（单一 onFinishScene 收口防双关重入；保留 dlg_opt_* 与 modal_btn_close）
---@param spec { id?: string, npcId?: string, portraitKey?: string, speaker?: string, role?: string, mood?: string, text?: string, eraYear?: integer, location?: string, atmosphere?: string, callbackBadges?: table[], options?: table[], beats?: table[] }
---@param onPick fun(opt: table)
---@param onClose? fun()
function ContextModal:ShowDialogueModal(spec, onPick, onClose)
    local sp = spec or {}
    local speaker = HUDTheme.SafeText(sp.speaker or "街区老友")
    local text = HUDTheme.SafeText(sp.text or "")
    local opts = type(sp.options) == "table" and sp.options or {}

    local theaterSpec = {
        id = sp.id or "npc_dialogue",
        kind = "npc_arc",
        eraYear = sp.eraYear or 2015,
        chapterTag = "关键对话",
        location = sp.location or "南门街区",
        timeTag = speaker,
        atmosphere = sp.atmosphere,
        callbackBadges = sp.callbackBadges,
        title = speaker,
        choicePrompt = text,
        beats = type(sp.beats) == "table" and sp.beats or {
            {
                speakerId = sp.npcId,
                portraitKey = sp.portraitKey,
                speakerName = speaker,
                role = sp.role,
                mood = sp.mood or "warm",
                side = "left",
                text = text,
            },
        },
        choices = opts,
        fastStoryMode = (type(sp.beats) ~= "table" or #sp.beats == 0), -- 传统单句对话直出选项，立绘仍在场
    }

    local pickedFired = false
    local built = NarrativeTheaterModal.BuildEmbeddedTheater(theaterSpec, {
        rootId = "modalDialogue",
        optionIdPrefix = "dlg_opt_",
        twoStepConfirm = false,
        showCloseBtn = true,
        allowSkip = true,
        onBackdropModeChange = function(transparent3D)
            if self.isOpen_ and self.mode_ == "dialogue" then
                self.backdrop_.props.backgroundColor = transparent3D and COLORS.transparent or COLORS.overlayBackdrop
                self.slot_:SetStyle({
                    paddingTop = transparent3D and 0 or 12,
                    paddingBottom = transparent3D and 0 or 12,
                    paddingLeft = transparent3D and 0 or 16,
                    paddingRight = transparent3D and 0 or 16,
                })
            end
        end,
        onFinishScene = function(result)
            if pickedFired then
                return
            end
            pickedFired = true
            self:Close(false)
            if type(onPick) == "function" and result and result.choice ~= nil then
                onPick(result.choice)
            end
        end,
        onClose = function()
            self:Close(true)
        end,
    })

    self:OpenWith_("dialogue", built.widget, {
        dimBackdrop = true,
        hideHud = true,
        transparent3D = built.isTransparent3D == true,
        edgeToEdge = built.isTransparent3D == true,
        allowEsc = true,
        skipEnterAnim = true,
        updater = built.update,
        onClose = onClose,
    })
end

-- ============================================================================
-- 7. 创业金融驾驶舱 / Term Sheet / 破产查封东山再起
-- ============================================================================

---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowStartupDashboard(view, callbacks, onClose)
    local card = StartupFinanceModal.BuildStartupDashboard(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("startup_dashboard", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowTermSheetModal(view, callbacks, onClose)
    local card = StartupFinanceModal.BuildTermSheetModal(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("term_sheet", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

---@param view table
---@param callbacks table
---@param onClose? fun()
function ContextModal:ShowBankruptcyModal(view, callbacks, onClose)
    local card = StartupFinanceModal.BuildBankruptcyComebackModal(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("bankruptcy_comeback", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

-- ============================================================================
-- 8. 人生手账与羁绊档案 / 记忆殿堂图鉴 / 设置
-- ============================================================================

---@param view table
---@param callbacks? table
---@param onClose? fun()
function ContextModal:ShowLifePanel(view, callbacks, onClose)
    local card = LifeArchiveModal.BuildLifePanel(view, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("life_panel", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 独立打开「时代风口词条盘 + 灵魂伤疤锁定栏」弹窗
---@param deckView table
---@param callbacks? table
---@param onClose? fun()
function ContextModal:ShowSynergyDeck(deckView, callbacks, onClose)
    local card = SynergyDeckModal.BuildModal(deckView, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("synergy_deck", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

--- 打开里程碑「时代风口 · 三选一」轻肉鸽选卡发牌弹窗
---@param draftData { choices?: table[], deckView?: table, title?: string, subtitle?: string, eraYear?: integer }|table[]
---@param onPick fun(cardId: string, card: table)
---@param onSkip? fun()
function ContextModal:ShowSynergyDraft(draftData, onPick, onSkip)
    local d = type(draftData) == "table" and draftData or {}
    local choices = ((type(d.choices) == "table") and d.choices or d) --[[@as table[] ]]
    local deckView = (type(d.deckView) == "table") and d.deckView or nil
    local opts = {
        title = d.title,
        subtitle = d.subtitle,
        eraYear = d.eraYear,
    }
    local card = SynergyDeckModal.BuildDraftModal(choices, deckView, function(cardId, pickedCard)
        self:Close(false)
        if type(onPick) == "function" then
            onPick(cardId, pickedCard)
        end
    end, function()
        self:Close(false)
        if type(onSkip) == "function" then
            onSkip()
        end
    end, opts)
    self:OpenWith_("synergy_draft", card, {
        dimBackdrop = true,
        onClose = onSkip,
    })
end

---@param data table
---@param callbacks? table
---@param onClose? fun()
function ContextModal:ShowMetaGalleryModal(data, callbacks, onClose)
    local d = data or {}
    local card = MetaGalleryModal.BuildMetaGallery(d, callbacks, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("meta_gallery", card, {
        dimBackdrop = true,
        preserveModalLockOnClose = d.preserveModalLockOnClose == true,
        onClose = onClose,
    })
end

---@param settings table
---@param onChange fun(updated: table)
---@param onClose? fun()
function ContextModal:ShowSettingsModal(settings, onChange, onClose)
    local card = StallAndDayModal.BuildSettingsModal(settings, onChange, function(invokeCb)
        self:Close(invokeCb)
    end)
    self:OpenWith_("settings", card, {
        dimBackdrop = true,
        onClose = onClose,
    })
end

-- ============================================================================
-- 9. 帧更新（驱动剧场打字机/氛围光场 + 可选自动关闭倒计时）
-- ============================================================================

---@param dt number
function ContextModal:Update(dt)
    if not self.isOpen_ then
        return
    end
    if type(self.activeUpdater_) == "function" then
        self.activeUpdater_(dt)
    end
    if self.autoCloseTimer_ > 0.0 then
        self.autoCloseTimer_ = self.autoCloseTimer_ - (dt or 0.0)
        if self.autoCloseTimer_ <= 0.0 then
            self:Close(true)
            return
        end
        if self.autoCloseLabel_ then
            self.autoCloseLabel_:SetText(string.format("收好日结单 · 开启新一天 (%ds)", math.ceil(self.autoCloseTimer_)))
        end
    end
end

return ContextModal
