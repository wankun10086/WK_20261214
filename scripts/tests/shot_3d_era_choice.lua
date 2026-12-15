-- scripts/tests/shot_3d_era_choice.lua
-- 验收截图：2018 风口 3 选 1 时代抉择浮层 + 底部 [公司·融资] 胶囊
V.atFrame(8, function()
    local ok = _G.__TEST_SETUP_3D_VIEW and _G.__TEST_SETUP_3D_VIEW("era_choice_demo")
    V.assert(ok == true, "era_choice_demo preset loaded")
end)

V.atFrame(115, function()
    local snap = _G.__BOT_API and _G.__BOT_API.GetSnapshot() or {}
    V.assert(snap.modals and snap.modals.contextMode == "era_choice", "EraChoice modal is open")
    local raw = _G.__BOT_API and _G.__BOT_API.GetRaw() or {}
    local p = raw.minimalHud and raw.minimalHud.startupPill_
    V.assert(p ~= nil and p:IsVisible() == true, "[公司] HUD pill is visible")
    local opt1 = raw.uiRoot and raw.uiRoot:FindById("era_choice_opt_1")
    local opt2 = raw.uiRoot and raw.uiRoot:FindById("era_choice_opt_2")
    local opt3 = raw.uiRoot and raw.uiRoot:FindById("era_choice_opt_3")
    V.assert(opt1 ~= nil and opt2 ~= nil and opt3 ~= nil, "All 3 EraChoice option cards exist")
    V.finish()
end)
