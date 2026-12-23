-- scripts/tests/shot_3d_era_choice.lua
-- 验收截图：2018 风口 3 选 1 时代抉择浮层 + 底部 [公司·融资] 胶囊
---@type any
local V = rawget(_G, "V")
if type(V) ~= "table" or type(V.atFrame) ~= "function" then
    return
end

V.atFrame(8, function()
    local setupFn = rawget(_G, "__TEST_SETUP_3D_VIEW")
    local ok = type(setupFn) == "function" and setupFn("era_choice_demo")
    V.assert(ok == true, "era_choice_demo preset loaded")
end)

V.atFrame(115, function()
    ---@type any
    local api = rawget(_G, "__BOT_API")
    ---@type any
    local snap = (type(api) == "table" and type(api.GetSnapshot) == "function") and api.GetSnapshot() or {}
    V.assert(snap.modals and snap.modals.contextMode == "era_choice", "EraChoice modal is open")
    ---@type any
    local raw = (type(api) == "table" and type(api.GetRaw) == "function") and api.GetRaw() or {}
    ---@type any
    local p = raw.minimalHud and raw.minimalHud.startupPill_
    V.assert(p ~= nil and type(p.IsVisible) == "function" and p:IsVisible() == true, "[公司] HUD pill is visible")
    local opt1 = raw.uiRoot and raw.uiRoot:FindById("era_choice_opt_1")
    local opt2 = raw.uiRoot and raw.uiRoot:FindById("era_choice_opt_2")
    local opt3 = raw.uiRoot and raw.uiRoot:FindById("era_choice_opt_3")
    V.assert(opt1 ~= nil and opt2 ~= nil and opt3 ~= nil, "All 3 EraChoice option cards exist")
    V.finish()
end)
